import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'obsidian_vault.dart';
import 'paper_excerpt.dart' show paperUrl;

const _stateRoot = '.cicadax/sources';
const _catalogState = '$_stateRoot/catalog.json';
const _documentState = '$_stateRoot/documents.json';
const _weekIndex = '$_stateRoot/weeks.json';
const _wiki = 'https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly';
const _git = 'https://github.com/Ryuchen/CicadaX/blob/main';
final _weekId = RegExp(r'^\d{4}-W(?:0[1-9]|[1-4]\d|5[0-3])$');
final _documentPath = RegExp(
  r'^(?!/)[^\\:\x00-\x1f]+\.md$',
  caseSensitive: false,
);
const _noteRef = r'$note';
const _fieldRef = r'$field';

typedef _Json = Map<String, dynamic>;

/// The source manifests hold record identities, field paths and machine metadata.
/// Every indexed passage and other authored body is read from Markdown.
class VaultSources {
  VaultSources(this.vault);
  final VaultFiles vault;

  Future<void> importCatalog(String json) async {
    final catalog = jsonDecode(json);
    if (catalog is! List || catalog.isEmpty) {
      throw const FormatException('Invalid course catalog');
    }
    final notes = <_Draft>[];
    final ids = <String>{};
    final outline = <_Json>[];
    for (final raw in catalog) {
      final lesson = _map(raw);
      final id = _identifier(lesson['id']);
      if (!ids.add(id) ||
          lesson['title'] is! String ||
          lesson['flow'] is! List ||
          (lesson['flow'] as List).length != 3 ||
          lesson['sections'] is! List ||
          (lesson['sections'] as List).isEmpty ||
          lesson['options'] is! List ||
          lesson['correct'] is! int ||
          (lesson['correct'] as int) < 0 ||
          (lesson['correct'] as int) >= (lesson['options'] as List).length) {
        throw const FormatException('Invalid lesson');
      }
      final path = 'Curriculum/$id.md';
      final draft = _Draft(
        'lesson/$id',
        path,
        'course',
        lesson['title'],
        '$_git/docs/learn/en.json',
        labels: {'track': lesson['track']},
      );
      draft.project(lesson);
      notes.add(draft);
      outline.add(draft.reference);
    }
    return vault.locked(() => _publish(_catalogState, notes, outline));
  }

  Future<String> catalog() => vault.locked(() async {
    final state = await _state(_catalogState);
    return jsonEncode(await _hydrate(state, state['outline']) ?? []);
  });

  Future<void> importDocuments(Map<String, String> docs) async {
    final notes = <_Draft>[];
    final paths = <String, _Json>{};
    for (final entry in docs.entries) {
      final path = entry.key;
      if (!_documentPath.hasMatch(path) ||
          path.split('/').any((part) => part.isEmpty || part.startsWith('.'))) {
        throw const FormatException('Invalid repository document path');
      }
      final name = path.split('/').last;
      final draft = _Draft(
        'doc/$path',
        'Library/$path',
        'documentation',
        name.substring(0, name.length - 3),
        Uri.parse('$_git/').resolveUri(Uri(path: path)).toString(),
      );
      draft.body = entry.value;
      notes.add(draft);
      paths[path] = draft.reference;
    }
    return vault.locked(() => _publish(_documentState, notes, paths));
  }

  Future<Map<String, String>> documents() => vault.locked(() async {
    final state = await _state(_documentState);
    final records = _map(state['notes']);
    final notes = _VaultNotes(vault);
    final result = <String, String>{};
    for (final entry in _map(state['outline']).entries) {
      final record = _map(records[entry.value[_noteRef]]);
      final file = await notes.find(record);
      if (file != null) result[entry.key] = file.note.body;
    }
    return result;
  });

  Future<void> importReport(String week, String json) async {
    _checkWeek(week);
    final report = _map(jsonDecode(json));
    if (report['schema_version'] != 2 || report['generated_at'] is! String) {
      throw const FormatException('Unsupported weekly snapshot');
    }
    final stamp = report['generated_at'] as String;
    DateTime.parse(stamp);
    final release = _ReportDrafts(week, stamp, report);
    return vault.locked(() async {
      final index = await _state(_weekIndex);
      final versions = _versions(index[week]);
      final statePath = _reportState(week, stamp);
      final previous = await _state(statePath);
      final fingerprint = _digest(json);
      if (previous['input'] != fingerprint) {
        await _publish(
          statePath,
          release.notes,
          release.overview.reference,
          extra: {
            'input': fingerprint,
            'stamp': stamp,
            'caseEvidence': release.caseEvidence,
            'nodeNotes': release.nodeNotes,
          },
          previous: previous,
        );
      }
      if (!versions.contains(stamp)) {
        versions.add(stamp);
        versions.sort((a, b) => DateTime.parse(b).compareTo(DateTime.parse(a)));
        index[week] = versions;
        await vault.writeText(_weekIndex, jsonEncode(index));
      }
    });
  }

  Future<List<String>> weeks() => vault.locked(() async {
    final index = await _state(_weekIndex);
    final notes = _VaultNotes(vault);
    final result = <String>[];
    for (final entry in index.entries) {
      final current = _versions(entry.value).firstOrNull;
      if (current == null || !_weekId.hasMatch(entry.key)) continue;
      final state = await _state(_reportState(entry.key, current));
      final row = _map(_map(state['notes'])[_map(state['outline'])[_noteRef]]);
      if (await notes.find(row) != null) result.add(entry.key);
    }
    return result..sort((a, b) => b.compareTo(a));
  });

  Future<String?> report(String week) => vault.locked(() async {
    _checkWeek(week);
    final current = _versions((await _state(_weekIndex))[week]).firstOrNull;
    return current == null ? null : _readReport(week, current);
  });

  Future<String?> reportAtRevision(String week, String stamp) =>
      vault.locked(() async {
        _checkWeek(week);
        DateTime.parse(stamp);
        return _readReport(week, stamp);
      });

  Future<String?> _readReport(String week, String stamp) async {
    final state = await _state(_reportState(week, stamp));
    final result = await _hydrate(state, state['outline']);
    if (result == null) return null;
    final report = _map(result);
    final papers = _map(report['papers']);
    final skills = _map(report['skills']);
    final coverage = _map(report['coverage']);
    for (final value in skills.values) {
      _map(value['evidence']).removeWhere((id, _) => !papers.containsKey(id));
    }
    for (final value in coverage.values) {
      _list(value['papers']).removeWhere((id) => !papers.containsKey(id));
    }
    for (final (_, _, value) in _topics(report['knowledge_topics'])) {
      _map(value['evidence']).removeWhere((id, _) => !papers.containsKey(id));
    }
    for (final row in _list(report['cases'])) {
      _list(row['skills']).removeWhere((id) => !skills.containsKey(id));
      _list(row['topics']).removeWhere((id) => !coverage.containsKey(id));
    }
    return jsonEncode(report);
  }

  Future<String?> notePath(String nodeId) => vault.locked(() async {
    if (nodeId.startsWith('lesson/')) {
      final state = await _state(_catalogState);
      return _findNode(state, nodeId.split('/').take(2).join('/'));
    }
    if (nodeId.startsWith('doc/')) {
      final state = await _state(_documentState);
      final matches =
          _map(state['notes']).keys
              .where((id) => nodeId == id || nodeId.startsWith('$id/'))
              .toList()
            ..sort((a, b) => b.length.compareTo(a.length));
      final id = matches.firstOrNull;
      return id == null ? null : _findNode(state, id);
    }
    if (nodeId.startsWith('case/wiki|')) {
      final fields = nodeId.split('|');
      if (fields.length < 8 || !_weekId.hasMatch(fields[1])) return null;
      final state = await _state(_reportState(fields[1], fields[2]));
      final target = _map(_map(state['caseEvidence'])[nodeId]);
      if (target.isEmpty) return null;
      final notes = _VaultNotes(vault);
      final records = _map(state['notes']);
      for (final id in [target['question'], target['paper']]) {
        if (await notes.find(_map(records[id])) == null) return null;
      }
      return (await notes.find(_map(records[target['note']])))?.path;
    }
    if (!nodeId.startsWith('week/')) return null;
    final segments = nodeId.split('/');
    if (segments.length < 2 || !_weekId.hasMatch(segments[1])) return null;
    final week = segments[1];
    final current = _versions((await _state(_weekIndex))[week]).firstOrNull;
    if (current == null) return null;
    final state = await _state(_reportState(week, current));
    final aliases = _map(state['nodeNotes']);
    for (var n = segments.length; n >= 2; n--) {
      final id = segments.take(n).join('/');
      if (aliases[id] case final String original) {
        return _findNode(state, original);
      }
    }
    return null;
  });

  Future<String?> _findNode(_Json state, String id) async {
    final row = _map(_map(state['notes'])[id]);
    final note = await _VaultNotes(vault).find(row);
    return note?.path;
  }

  Future<_Json> _state(String path) async {
    final text = await vault.readText(path);
    return text == null ? {} : _map(jsonDecode(text));
  }

  Future<dynamic> _hydrate(_Json state, dynamic outline) async {
    if (outline == null) return null;
    final notes = _VaultNotes(vault);
    final records = _map(state['notes']);
    final opened = <String, _LocatedNote?>{};
    Future<dynamic> read(
      dynamic value, [
      _LocatedNote? file,
      _Json? record,
    ]) async {
      if (value is List) {
        final output = <dynamic>[];
        for (final item in value) {
          final part = await read(item, file, record);
          if (!identical(part, _missing)) output.add(part);
        }
        return output;
      }
      if (value is! Map<String, dynamic>) return value;
      if (value[_noteRef] case final String identity) {
        final manifest = _map(records[identity]);
        if (!opened.containsKey(identity)) {
          opened[identity] = await notes.find(manifest);
        }
        final owned = opened[identity];
        return owned == null
            ? _missing
            : read(manifest['shape'], owned, manifest);
      }
      if (value[_fieldRef] case final String key) {
        if (file == null) throw const FormatException('Unbound source field');
        return file.fields[key] ?? '';
      }
      final data = <String, dynamic>{};
      for (final entry in value.entries) {
        final item = await read(entry.value, file, record);
        if (!identical(item, _missing)) data[entry.key] = item;
      }
      if (value.containsKey('passage_sha256') &&
          ['excerpt', 'signal', 'section', 'acceptance'].any((name) {
            final marker = value[name];
            if (marker is! Map<String, dynamic>) return false;
            final expected = _map(record?['proofs'])[marker[_fieldRef]];
            return expected is String &&
                expected != _digest(data[name] as String);
          })) {
        data
          ..remove('passage_sha256')
          ..['vault_edited'] = true;
      }
      return data;
    }

    final result = await read(outline);
    return identical(result, _missing) ? null : result;
  }

  Future<void> _publish(
    String statePath,
    List<_Draft> drafts,
    dynamic outline, {
    _Json extra = const {},
    _Json? previous,
  }) async {
    previous ??= await _state(statePath);
    final oldState = jsonEncode(previous);
    final records = _map(previous['notes']);
    final notes = _VaultNotes(vault);
    for (final draft in drafts) {
      final wasKnown = records.containsKey(draft.id);
      final old = _map(records[draft.id]);
      final current = await notes.find(wasKnown ? old : draft.identity);
      final content = draft.encode();
      final digest = _digest(content);

      if (!wasKnown && current == null) {
        if (await vault.readText(draft.path) != null) {
          throw VaultConflict('Another note occupies ${draft.path}');
        }
        await vault.writeText(draft.path, content);
      } else if (current != null &&
          current.digest != digest &&
          current.digest == old['written']) {
        final lastRead = await vault.readText(current.path);
        if (lastRead == null || _digest(lastRead) != current.digest) {
          throw VaultConflict(
            'Source note changed while synchronizing ${current.path}',
          );
        }
        await vault.writeText(current.path, content);
      }
      final manual =
          current != null &&
          current.digest != digest &&
          current.digest != old['written'];
      if (manual) {
        // Keep the earlier field bindings and fingerprints with an edited note.
        // Incoming versions have their own documents and cannot replace this draft.
        records[draft.id] = {
          ...draft.manifest(digest, current.path),
          ...old,
          'path': current.path,
        };
      } else {
        records[draft.id] = draft.manifest(
          digest,
          current?.path ?? old['path'] ?? draft.path,
        );
      }
    }
    final state = jsonEncode({...extra, 'outline': outline, 'notes': records});
    if (state != oldState) await vault.writeText(statePath, state);
  }
}

final _missing = Object();

_Json _map(dynamic value) {
  if (value == null) return <String, dynamic>{};
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid source object');
  }
  return value;
}

List<dynamic> _list(dynamic value) {
  if (value == null) return <dynamic>[];
  if (value is! List) throw const FormatException('Invalid source list');
  return value;
}

List<String> _versions(dynamic value) => _list(value).cast<String>().toList();
String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

void _checkWeek(String week) {
  if (!_weekId.hasMatch(week)) throw const FormatException('Invalid ISO week');
}

String _identifier(dynamic value) {
  if (value is! String ||
      !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]*$').hasMatch(value)) {
    throw const FormatException('Invalid source identifier');
  }
  return value;
}

String _reportState(String week, String stamp) =>
    '$_stateRoot/$week/${_digest(stamp)}.json';

Iterable<(String, String, _Json)> _topics(dynamic input) sync* {
  for (final track in _map(input).entries) {
    for (final topic in _map(track.value).entries) {
      yield (track.key, topic.key, _map(topic.value));
    }
  }
}

class _LocatedNote {
  _LocatedNote(this.path, this.note, this.digest);
  final String path;
  final VaultNote note;
  final String digest;
  late final fields = {
    if (RegExp(r'^# ([^\r\n]+)', multiLine: true).firstMatch(note.body)
        case final heading?)
      'heading': heading[1]!,
    for (final match in _fields.allMatches(note.body)) match[1]!: match[2]!,
  };
  static final _fields = RegExp(
    r'<!-- cicadax:([0-9a-f]+) -->\r?\n([\s\S]*?)\r?\n<!-- /cicadax:\1 -->',
  );
}

class _VaultNotes {
  _VaultNotes(this.vault);
  final VaultFiles vault;
  Map<String, _LocatedNote>? _renamed;

  Future<_LocatedNote?> _open(String path) async {
    final raw = await vault.readText(path);
    if (raw == null) return null;
    try {
      return _LocatedNote(path, VaultNote.parse(raw), _digest(raw));
    } on FormatException {
      return null;
    }
  }

  Future<_LocatedNote?> find(_Json record) async {
    final id = record['id'], path = record['path'];
    if (id is! String || path is! String) return null;
    final direct = await _open(path);
    if (direct?.note.properties['cicadax_id'] == id) return direct;
    if (_renamed == null) {
      final found = <String, _LocatedNote>{};
      final duplicates = <String>{};
      for (final candidate in await vault.markdown()) {
        final file = await _open(candidate);
        if (file?.note.properties['cicadax_id'] case final String identity) {
          if (found.containsKey(identity)) duplicates.add(identity);
          found[identity] = file!;
        }
      }
      for (final id in duplicates) {
        found.remove(id);
      }
      _renamed = found;
    }
    return _renamed![id];
  }
}

class _Draft {
  _Draft(
    this.id,
    this.path,
    this.kind,
    this.title,
    this.source, {
    this.labels = const {},
  });

  final String id, path, kind, title, source;
  final _Json labels;
  final fields = <String, (String, String)>{};
  final links = <String, String>{};
  final proofs = <String, String>{};
  dynamic shape;
  String? body;

  String get storageId =>
      labels['generated_at'] == null ? id : "$id|${labels['generated_at']}";
  _Json get identity => {'id': storageId, 'path': path};
  _Json get reference => {_noteRef: id};

  _Json manifest(String digest, String location) => {
    'id': storageId,
    'path': location,
    'written': digest,
    'shape': shape,
    if (proofs.isNotEmpty) 'proofs': proofs,
  };

  void link(_Draft target, [String? label]) =>
      links[target.path] = label ?? target.title;

  static const _textNames = {
    'title': 'Title',
    'name': 'Name',
    'lead': 'Overview',
    'flow': 'Learning flow',
    'text': 'Original text',
    'scenario': 'Scenario',
    'question': 'Question',
    'options': 'Answer options',
    'reason': 'Explanation',
    'acceptance': 'Acceptance criteria',
    'signal': 'Evidence signal',
    'excerpt': 'Source excerpt',
    'section': 'Source section',
    'query': 'Research query',
    'discovery': 'Discovery note',
    'reference': 'Reference',
    'concept': 'Concept',
    'warnings': 'Warnings',
  };
  static const _evidenceFields = {'excerpt', 'signal', 'section', 'acceptance'};

  void project(dynamic value) {
    dynamic visit(
      dynamic node,
      List<Object> trail, {
      bool prose = false,
      bool proof = false,
    }) {
      if (node is List) {
        return [
          for (final (i, item) in node.indexed)
            visit(item, [...trail, i], prose: prose),
        ];
      }
      if (node is Map<String, dynamic>) {
        return {
          for (final entry in node.entries)
            entry.key: visit(
              entry.value,
              [...trail, entry.key],
              prose: _textNames.containsKey(entry.key),
              proof:
                  node.containsKey('passage_sha256') &&
                  _evidenceFields.contains(entry.key),
            ),
        };
      }
      if (node is! String || !prose) return node;
      if (trail.length == 1 &&
          (trail.single == 'title' || trail.single == 'name') &&
          node == _line(this.title)) {
        return {_fieldRef: 'heading'};
      }
      final last = trail.last;
      final name = last is int ? trail[trail.length - 2] : last;
      final title = _textNames[name] ?? name.toString();
      final details = trail.take(
        last is int ? trail.length - 2 : trail.length - 1,
      );
      final scope = [
        for (final part in details)
          if (part is int) '${part + 1}' else part.toString(),
        if (last is int) '${last + 1}',
      ];
      final label = scope.isEmpty ? title : '${scope.join(' · ')} · $title';
      var key = _digest(jsonEncode(trail)).substring(0, 20);
      while (fields.containsKey(key) ||
          node.contains('<!-- /cicadax:$key -->')) {
        key = _digest(key).substring(0, 20);
      }
      fields[key] = (label, node);
      if (proof) proofs[key] = _digest(node);
      return {_fieldRef: key};
    }

    shape = visit(value, []);
  }

  String encode() {
    final markdown =
        body ??
        [
          '# ${_line(title)}',
          '[Original source]($source)',
          if (links.isNotEmpty)
            '## Related notes\n\n${links.entries.map((entry) {
              final target = entry.key.substring(0, entry.key.length - 3);
              return '- [[$target|${_alias(entry.value)}]]';
            }).join('\n')}',
          for (final entry in fields.entries)
            '## ${_line(entry.value.$1)}\n\n'
                '<!-- cicadax:${entry.key} -->\n${entry.value.$2}\n<!-- /cicadax:${entry.key} -->',
        ].join('\n\n');
    return VaultNote({
      'cicadax_id': storageId,
      'cicadax_kind': kind,
      'title': _line(title),
      'aliases': [_line(title)],
      'source': source,
      ...labels,
    }, markdown).encode();
  }

  static String _line(String value) =>
      value.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

  static String _alias(String value) =>
      _line(value).replaceAll(RegExp(r'[\[\]|]'), ' ');
}

class _ReportDrafts {
  _ReportDrafts(this.week, this.stamp, _Json input) {
    final path = 'Research/$week/${_digest(stamp).substring(0, 12)}';
    final wiki = '$_wiki-$week';
    final weekNode = 'week/$week';
    overview = _note(
      weekNode,
      '$path/Overview.md',
      'weekly research',
      week,
      wiki,
    );

    final papers = <String, _Draft>{};
    final methods = <String, _Draft>{};
    final evidence = <String, Map<String, _Draft>>{};
    final paperData = _map(input['papers']);
    final methodData = _map(input['skills']);
    final coverage = _map(input['coverage']);
    final topics = <String, _Json>{};
    final cases = <_Json>[];

    for (final entry in paperData.entries) {
      final paper = _identifier(entry.key);
      final row = _map(entry.value);
      final url = paperUrl(row['url'] as String, paper);
      for (final core in _map(row['core']).values) {
        paperUrl(_map(core)['source'] as String, paper);
      }
      final note = _note(
        '$weekNode/paper/$paper',
        '$path/Papers/$paper.md',
        'paper',
        row['title'] as String,
        url,
        {'paper': paper},
      );
      note.project(row);
      papers[paper] = note;
      overview.link(note);
    }

    for (final entry in methodData.entries) {
      final method = _identifier(entry.key);
      final row = _map(entry.value);
      final name = row['name'] as String;
      final card = _note(
        '$weekNode/methods/$method',
        '$path/Methods/$method.md',
        'evaluation method',
        name,
        wiki,
        {'method': method},
      );
      final records = <String, _Draft>{};
      for (final entry in _map(row['evidence']).entries) {
        final paper = _identifier(entry.key);
        final paperNote = papers[paper];
        if (paperNote == null) {
          throw const FormatException('Unknown cited paper');
        }
        final data = _map(entry.value);
        final source = paperUrl(data['source'] as String, paper);
        final detail = _note(
          '${card.id}/$paper',
          '$path/Evidence/$method/$paper.md',
          'paper evidence',
          '$name · $paper',
          source,
          {
            'paper': paper,
            'method': method,
            if (data['paragraph'] case final int number) 'paragraph': number,
            if (data['passage_sha256'] case final String digest)
              'upstream_passage_sha256': digest,
          },
        );
        detail.project(data);
        detail.link(paperNote, 'Paper · ${paperNote.title}');
        detail.link(card, 'Method · $name');
        card.link(detail, 'Evidence · $paper');
        records[paper] = detail;
      }
      card.project({...row, 'evidence': _refs(records)});
      methods[method] = card;
      evidence[method] = records;
      overview.link(card);
    }
    nodeNotes['$weekNode/methods'] = weekNode;

    for (final (direction, topic, row) in _topics(input['knowledge_topics'])) {
      final id = '$weekNode/$direction/$topic';
      final key = _digest(id).substring(0, 10);
      final label = topic
          .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N} -]', unicode: true), ' ')
          .trim();
      final note = _note(
        id,
        '$path/Topics/$label-$key.md',
        'research topic',
        topic,
        wiki,
        {'direction': direction},
      );
      note.project(row);
      for (final cited in _map(row['evidence']).keys) {
        if (papers[cited] case final paper?) note.link(paper);
      }
      for (final lesson in _list(row['lessons'])) {
        final id = _identifier(lesson);
        note.links['Curriculum/$id.md'] = id;
      }
      (topics[direction] ??= {})[topic] = note.reference;
      overview.link(note);

      for (final paper in _map(row['evidence']).keys) {
        nodeNotes['$id/$paper'] = note.id;
      }
    }

    final questions = <String>{};
    for (final value in _list(input['cases'])) {
      final row = _map(value);
      final track = _identifier(row['split']);
      final family = row['family'].toString();
      final question = _identifier(row['id']);
      if (!{'validation', 'test_public'}.contains(track) ||
          !RegExp(r'^\d+-\d+$').hasMatch(question) ||
          !RegExp(r'^\d+$').hasMatch(family) ||
          !questions.add('$track/$question')) {
        throw const FormatException('Invalid weekly question');
      }
      final id = '$weekNode/cases/$track/$family/$question';
      final note = _note(
        id,
        '$path/Questions/$track/$question.md',
        'question evidence index',
        '$track · $question',
        wiki,
        {'split': track, 'question_id': question, 'family': family},
      );
      note.project(row);
      note.link(overview, 'Week $week');
      for (final method in _list(row['skills'])) {
        final card = methods[method];
        if (card == null) {
          throw const FormatException('Unknown evaluation method');
        }
        note.link(card, 'Method · ${card.title}');
        final skill = _map(methodData[method]);
        final topics = _list(skill['topics']);
        final supported = {
          for (final topic in _list(row['topics']))
            if (topics.contains(topic))
              ..._list(_map(coverage[topic])['papers']),
        };
        for (final (paper, draft) in evidence[method]!.entries.map(
          (e) => (e.key, e.value),
        )) {
          if (!supported.contains(paper)) continue;
          final source = _map(_map(skill['evidence'])[paper]);
          final fingerprint = source['passage_sha256'] ?? source['source'];
          final key = [
            'case/wiki',
            week,
            stamp,
            track,
            question,
            method,
            paper,
            fingerprint,
          ].join('|');
          final editedKey = [
            'case/wiki',
            week,
            stamp,
            track,
            question,
            method,
            paper,
            source['source'],
          ].join('|');
          final destination = {
            'note': draft.id,
            'question': note.id,
            'paper': papers[paper]!.id,
          };
          caseEvidence[key] = destination;
          caseEvidence[editedKey] = destination;
          note.link(draft, 'Evidence · ${card.title} · $paper');
          note.link(papers[paper]!, 'Paper · ${papers[paper]!.title}');
        }
      }
      cases.add(note.reference);
      overview.link(note, 'Question · $track · $question');
    }
    nodeNotes['$weekNode/cases'] = weekNode;

    overview.project({
      ...input,
      'papers': _refs(papers),
      'skills': _refs(methods),
      if (input.containsKey('knowledge_topics')) 'knowledge_topics': topics,
      'cases': cases,
    });
  }

  final String week, stamp;
  late final _Draft overview;
  final notes = <_Draft>[];
  final caseEvidence = <String, Map<String, String>>{};
  final nodeNotes = <String, String>{};

  _Draft _note(
    String id,
    String path,
    String kind,
    String title,
    String source, [
    _Json labels = const {},
  ]) {
    final draft = _Draft(
      id,
      path,
      kind,
      title,
      source,
      labels: {'week': week, 'generated_at': stamp, ...labels},
    );
    notes.add(draft);
    nodeNotes[id] = id;
    return draft;
  }

  static _Json _refs(Map<String, _Draft> notes) => {
    for (final entry in notes.entries) entry.key: entry.value.reference,
  };
}
