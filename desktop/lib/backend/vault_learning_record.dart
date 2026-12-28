part of 'vault_learning.dart';

const _kindProperty = 'cicadax_kind';
const _idProperty = 'cicadax_id';
const _groupProperty = 'cicadax_lesson';
const _structureProperty = 'cicadax_structure';
const _fieldProperty = 'cicadax_fields';
const _linksProperty = 'cicadax_links';
const _versionProperty = 'cicadax_version';

const _folders = {
  'question': 'Questions',
  'claim': 'Claims',
  'attempt': 'Attempts',
  'note': 'Notes',
  'turn': 'Conversations',
  'evidence': 'Evidence',
  'handoff': 'Handoffs',
  'practice': 'Practice',
  'progress': 'Notes',
  'selection': 'Evidence',
};

String _identity(String kind, String id, [String group = '']) =>
    jsonEncode([kind, group, id]);

String _filename(String text) {
  final clean = text
      .replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*#^\[\]]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(RegExp(r'^\.+|[. ]+$'), '');
  return clean.isEmpty
      ? 'Untitled'
      : String.fromCharCodes(clean.runes.take(42));
}

class _Field {
  const _Field(this.path, this.label, [this.source]);
  final List<Object> path;
  final String label;
  final String? source;
}

class _Document {
  _Document(this.kind, this.id, this.group, this.title, this.data) : text = '' {
    final shortId = _hash(identity).substring(0, 20);
    final folder = _folders[kind]!;
    final name = _filename(title);
    final groupFolder = group.isEmpty
        ? ''
        : '${_filename(group)}-${_hash(group).substring(0, 12)}/';
    path = 'Learner/$folder/$groupFolder$name-$shortId.md';
  }

  final String kind, id, group, title;
  final _Record data;
  final String text;
  late String path;
  VaultNote? source;

  _Document._parsed(
    this.kind,
    this.id,
    this.group,
    this.title,
    this.data,
    this.path,
    this.text,
    this.source,
  );

  String get identity => _identity(kind, id, group);

  List<_Field> fields() {
    final fields = <_Field>[];
    void add(List<Object> path, String label, [String? source]) {
      final value = _get(data, path);
      if (value is String) fields.add(_Field(path, label, source));
    }

    void passage(List<Object> path, String label) {
      final item = _record(_get(data, path));
      if (item.isEmpty) return;
      final title = (item['title'] as String?)
          ?.replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      add(
        [...path, 'text'],
        title == null || title.isEmpty ? label : '$label · $title',
        _sourceLink(item['url']),
      );
    }

    void passages(List<Object> path) {
      final rows = _get(data, path) as List? ?? const [];
      for (var index = 0; index < rows.length; index++) {
        passage([...path, index], 'Source [S${index + 1}]');
      }
    }

    switch (kind) {
      case 'question':
        add(['title'], 'Research question');
        add(['goal'], 'Learning goal');
        add(['criterion'], 'How I will check the goal');
        add(['gap'], 'Missing evidence');
      case 'claim':
        add(['text'], 'My judgment');
        add(['scope'], 'Applies when');
        add(['reason'], 'Revision note');
        final sources = data['sources'] as List;
        for (final (i, source) in sources.indexed) {
          passage([
            'sources',
            i,
            'passage',
          ], 'Source ${i + 1} · ${source['use']}');
          add(['sources', i, 'reason'], 'How this bears on the judgment');
        }
      case 'attempt':
        add(['prompt'], 'Scenario');
        add(['hint'], 'Hint used');
        add(['first'], 'First answer');
        add(['followUp'], 'After review');
        for (final (i, _) in (data['rubric'] as List).indexed) {
          add(['rubric', i], 'Check ${i + 1}');
        }
      case 'turn':
        add(['question'], 'Question');
        add(['answer'], 'Answer');
        passage(['evidence'], 'Selected evidence');
        passages(['passages']);
      case 'evidence':
        passages(['study', 'passages']);
        add(['clip', 'query'], 'Search query');
      case 'handoff':
        add(['question'], 'Question');
        add(['instruction'], 'Instructions');
        passage(['focus'], 'Selected evidence');
        passages(['sources']);
        final history = data['history'] as List? ?? const [];
        for (var index = 0; index < history.length; index++) {
          add(['history', index, 'question'], 'Earlier question ${index + 1}');
          add(['history', index, 'answer'], 'Earlier answer ${index + 1}');
        }
      case 'practice':
        add(['claim'], 'My assessment');
        add(['quote'], 'Supporting quotation');
      case 'selection':
        passage(const [], 'Selected evidence');
    }
    return fields;
  }

  String _fieldKey(_Field field) =>
      _hash(jsonEncode([identity, field.path])).substring(0, 24);

  String _fieldStart(String key) => '<!-- cicadax:$key:start -->';
  String _fieldEnd(String key) => '<!-- cicadax:$key:end -->';

  String? _parentLink(Map<String, _Document> docs) {
    final parent = data['parent'];
    if (parent is! int) return null;
    final lesson = kind == 'turn' ? group : data['lesson'] as String? ?? '';
    return docs[_identity('turn', '$parent', lesson)]?.path;
  }

  List<String> _links(Map<String, _Document> docs) {
    final result = <String>[];
    if (kind == 'claim' || kind == 'attempt') {
      final question = data['question'];
      if (question is String) {
        final parent = docs[_identity('question', question)];
        if (parent != null) result.add(_wiki(parent.path, 'Research question'));
      }
      if (data['attempt'] case final String id) {
        final attempt = docs[_identity('attempt', id)];
        if (attempt != null) result.add(_wiki(attempt.path, 'Practice review'));
      }
      final discussion = data['discussion'];
      if (discussion is String && data['turn'] is int) {
        final turn = docs[_identity('turn', '${data['turn']}', discussion)];
        if (turn != null) result.add(_wiki(turn.path, 'Original discussion'));
      }
      final previous = data['previous'];
      if (previous is String) {
        final revision = docs[_identity('claim', previous)];
        if (revision != null) {
          result.add(_wiki(revision.path, 'Previous revision'));
        }
      }
    }
    if (_parentLink(docs) case final path?) {
      result.add(_wiki(path, 'Parent turn'));
    }
    final evidenceId = kind == 'turn' ? group : data['lesson'] as String?;
    final evidence = evidenceId == null
        ? null
        : docs[_identity('evidence', evidenceId)];
    if (evidence != null) {
      result.add(_wiki(evidence.path, 'Source in this vault'));
    }
    final node = kind == 'practice' ? id : data['node'] as String?;
    final related = node == null ? null : _nodeDocument(docs, node);
    if (related != null && related.identity != identity) {
      result.add(_wiki(related.path, 'Related note'));
    }
    return result;
  }

  bool linksMatch(Map<String, _Document> docs, _Document old) => sameJson(
    _links(docs),
    old.source?.properties[_linksProperty] ?? const [],
  );

  String encode(Map<String, _Document> docs, _Document? old) {
    final metadata = _record(jsonDecode(jsonEncode(data)));
    final content = fields();
    if (_journalKinds.containsKey(kind)) {
      metadata.remove('id');
    } else if (kind == 'evidence') {
      final study = _record(metadata['study']);
      study.remove('title');
      study.remove('id');
    } else if (kind == 'turn' || kind == 'handoff') {
      metadata.remove('id');
    }
    final properties =
        <String, dynamic>{
            ...?old?.source?.properties,
            _versionProperty: 1,
            _kindProperty: kind,
            _idProperty: id,
            _groupProperty: group,
            'title': _displayTitle(old),
          }
          ..remove(_structureProperty)
          ..remove(_fieldProperty)
          ..remove(_linksProperty);
    for (final key in _topProperties[kind] ?? const <String>{}) {
      properties.remove('cicadax_data_$key');
    }
    final links = _links(docs);
    if (links.isNotEmpty) properties[_linksProperty] = links;

    if (kind == 'note') {
      return VaultNote(properties, data['text'] as String).encode();
    }
    if (kind == 'progress') {
      properties['completed'] = metadata['completed'];
      return VaultNote(properties, old?.source?.body ?? '').encode();
    }

    // Keep editable Properties flat. For nested study records (passage IDs,
    // citation origins, and context references), store only their structure.
    for (final (name, value) in metadata.entries.toList().map(
      (entry) => (entry.key, entry.value),
    )) {
      if (_isEditableProperty(name, value, content)) {
        properties['cicadax_data_$name'] = value;
        metadata.remove(name);
      }
    }
    for (final field in content) {
      _put(metadata, field.path, null);
    }
    properties[_structureProperty] = jsonEncode(metadata);
    properties[_fieldProperty] = [
      for (final field in content) jsonEncode(field.path),
    ];

    var body = old?.source?.body ?? '';
    final oldHeadings = <String, String>{
      if (old != null)
        for (final field in old.fields())
          old._fieldKey(field): _fieldHeading(field),
    };
    for (final field in content) {
      final key = _fieldKey(field);
      final start = _fieldStart(key);
      final end = _fieldEnd(key);
      final value = _get(data, field.path) as String;
      if (value.contains(start) || value.contains(end)) {
        throw const FormatException(
          'Learner text contains its reserved field marker',
        );
      }
      final existing = _bounds(body, key);
      final block = '$start\n$value\n$end';
      if (existing == null) {
        final space = body.isEmpty ? '' : '\n\n';
        body += '$space${_fieldHeading(field)}$block';
      } else {
        final heading = oldHeadings[key];
        final startAt = existing.$1 - (heading?.length ?? 0);
        if (kind == 'claim' &&
            heading != null &&
            startAt >= 0 &&
            body.startsWith(heading, startAt)) {
          body = body.replaceRange(
            startAt,
            existing.$4,
            '${_fieldHeading(field)}$block',
          );
        } else {
          body = body.replaceRange(existing.$1, existing.$4, block);
        }
      }
    }
    if (old != null) {
      final keep = {for (final field in content) _fieldKey(field)};
      for (final field in old.fields()) {
        final key = old._fieldKey(field);
        if (keep.contains(key)) continue;
        final bounds = _bounds(body, key);
        if (bounds == null) continue;
        final heading = _fieldHeading(field);
        final candidate = bounds.$1 - heading.length;
        final start = candidate >= 0 && body.startsWith(heading, candidate)
            ? candidate
            : bounds.$1;
        body = body.replaceRange(start, bounds.$4, '');
      }
    }
    return VaultNote(properties, body).encode();
  }

  String _displayTitle(_Document? old) {
    final natural = _title(kind, id, old?.data ?? data);
    return old == null || old.title == natural ? title : old.title;
  }

  (int start, int contentStart, int contentEnd, int end)? _bounds(
    String body,
    String key,
  ) {
    final start = RegExp('${RegExp.escape(_fieldStart(key))}\r?\n')
        .firstMatch(body);
    if (start == null) return null;
    final end = RegExp('\r?\n${RegExp.escape(_fieldEnd(key))}')
        .matchAsPrefix(body, start.end);
    final close =
        end ??
        RegExp('\r?\n${RegExp.escape(_fieldEnd(key))}')
            .allMatches(body, start.end)
            .firstOrNull;
    if (close == null) throw FormatException('Unclosed learner field in $path');
    return (start.start, start.end, close.start, close.end);
  }

  static _Document? read(String path, String text) {
    // Limit detection to Properties so code samples in ordinary notes are safe.
    final normalized = text.replaceAll('\r\n', '\n');
    final opening = RegExp(r'^\uFEFF?---[ \t]*\n').firstMatch(normalized);
    if (opening == null) return null;
    final header = normalized.substring(opening.end);
    final close = RegExp(r'^---[ \t]*$', multiLine: true).firstMatch(header);
    if (close == null ||
        !RegExp(
          r'^cicadax_kind\s*:',
          multiLine: true,
        ).hasMatch(header.substring(0, close.start))) {
      return null;
    }
    final note = VaultNote.parse(text);
    final type = note.properties[_kindProperty];
    if (type is! String || !_folders.containsKey(type)) return null;
    final id = note.properties[_idProperty],
        group = note.properties[_groupProperty];
    final title = note.properties['title'];
    if (note.properties[_versionProperty] != 1 ||
        id is! String ||
        id.isEmpty ||
        group is! String ||
        title is! String) {
      throw FormatException('Invalid learner Properties in $path');
    }

    final metadata = type == 'note' || type == 'progress'
        ? <String, dynamic>{}
        : _record(jsonDecode(note.properties[_structureProperty] as String));
    final result = _Document._parsed(
      type,
      id,
      group,
      title,
      metadata,
      path,
      text,
      note,
    );
    if (type == 'note') {
      metadata['text'] = note.body;
    } else if (type == 'progress') {
      final ids = note.properties['completed'];
      metadata['completed'] = ids == null
          ? <String>[]
          : List<String>.from(ids as List);
    } else {
      for (final key in _topProperties[type] ?? const <String>{}) {
        final value = note.properties['cicadax_data_$key'];
        if (value != null) metadata[key] = value;
      }
      final rows = note.properties[_fieldProperty] as List? ?? const [];
      for (final raw in rows) {
        final location = (jsonDecode(raw as String) as List).cast<Object>();
        final key = result._fieldKey(_Field(location, ''));
        final bounds = result._bounds(note.body, key);
        if (bounds == null) {
          throw FormatException('Missing learner field in $path');
        }
        _put(metadata, location, note.body.substring(bounds.$2, bounds.$3));
      }
      if (_journalKinds.containsKey(type)) {
        metadata['id'] = id;
      } else if (type == 'turn') {
        metadata['id'] = int.parse(id);
      } else if (type == 'evidence') {
        _record(metadata['study']).addAll({'id': id, 'title': title});
      } else if (type == 'handoff') {
        metadata['id'] = id;
      }
    }
    return result;
  }

  bool _isEditableProperty(String key, Object? value, List<_Field> fields) =>
      (_topProperties[kind]?.contains(key) ?? false) &&
      (value is String || value is bool || value is int) &&
      !fields.any((field) => field.path.length == 1 && field.path.first == key);
}

const _topProperties = <String, Set<String>>{
  'question': {'updated', 'archived', 'lesson', 'goalTask', 'goalDue'},
  'claim': {'created', 'withdrawn', 'question', 'claim', 'previous'},
  'attempt': {'created', 'hinted', 'question', 'lesson', 'scenario', 'due'},
  'turn': {'parent', 'node', 'pinned', 'agent', 'generated', 'imported'},
  'practice': {'version', 'step', 'checked', 'choice', 'page', 'adviceId'},
  'handoff': {'lesson', 'title', 'parent', 'node'},
};

String _title(String kind, String id, _Record data) => switch (kind) {
  'question' => data['title'] as String,
  'claim' => _filename(data['text'] as String),
  'attempt' => _filename(data['prompt'] as String),
  'turn' || 'handoff' => data['question'] as String,
  'evidence' => _record(data['study'])['title'] as String,
  'progress' => 'Course progress',
  _ => id,
};

String? _sourceLink(Object? value) {
  if (value is! String || RegExp(r'[<>\s]').hasMatch(value)) return null;
  final uri = Uri.tryParse(value);
  return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? value
      : null;
}

String _fieldHeading(_Field field) =>
    '## ${field.label}\n\n'
    '${field.source == null ? '' : '[Open original](<${field.source}>)\n\n'}';

String _wiki(String path, String alias) =>
    '[[${path.replaceFirst(RegExp(r'\.md$'), '')}|$alias]]';

Object? _get(Object? value, List<Object> path) {
  for (final key in path) {
    value = switch ((value, key)) {
      (final Map target, final String field) => target[field],
      (final List target, final int index)
          when index >= 0 && index < target.length =>
        target[index],
      _ => null,
    };
  }
  return value;
}

void _put(_Record value, List<Object> path, Object? replacement) {
  if (path.isEmpty) throw const FormatException('Empty learner field path');
  final target = _get(value, path.take(path.length - 1).toList());
  switch ((target, path.last)) {
    case (final Map map, final String key) when map.containsKey(key):
      map[key] = replacement;
    case (final List list, final int index)
        when index >= 0 && index < list.length:
      list[index] = replacement;
    default:
      throw const FormatException('Invalid learner field path');
  }
}

_Document? _nodeDocument(Map<String, _Document> docs, String node) {
  final journal = RegExp(r'^(question|claim|attempt)/([a-zA-Z0-9_-]+)$')
      .firstMatch(node);
  if (journal != null) return docs[_identity(journal[1]!, journal[2]!)];
  final practice = docs[_identity('practice', node)];
  final turn = RegExp(r'^((?:lesson|study)/.+?)/turn/([0-9]+)(?:/|$)')
      .firstMatch(node);
  if (turn != null) {
    final group = turn[1]!.substring(turn[1]!.indexOf('/') + 1);
    return docs[_identity('turn', turn[2]!, group)] ?? practice;
  }
  if (node.startsWith('lesson/') && node.endsWith('/note')) {
    return docs[_identity('note', node.substring(7, node.length - 5))] ??
        practice;
  }
  if (node.startsWith('study/')) {
    final target = node.substring(6);
    final exact = docs[_identity('evidence', target)];
    if (exact != null) return exact;
    final index = target.lastIndexOf('/passage/');
    if (index >= 0) {
      return docs[_identity('evidence', target.substring(0, index))] ??
          practice;
    }
  }
  return practice;
}
