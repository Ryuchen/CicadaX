import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'obsidian_vault.dart';
import 'study_vault.dart';
import 'research_journal.dart';

part 'vault_learning_record.dart';

typedef _Record = Map<String, dynamic>;

const _base = '.cicadax/learning';
const _state = '$_base/state.json';
const _journal = '$_base/pending.json';

_Record _record(Object? value) =>
    (value as Map?)?.cast<String, dynamic>() ?? {};
String _hash(String text) => sha256.convert(utf8.encode(text)).toString();
String? _digest(String? text) => text == null ? null : _hash(text);

/// Editable Markdown is authoritative for learner content. The hidden state
/// holds display preferences and IDs needed to reconstruct the client model.
class VaultLearning implements StudyVault {
  VaultLearning(this.vault);

  final VaultFiles vault;
  // Empty vaults and backup copies can have identical study contents.
  late final String vaultId = _hash(vault.root.path).substring(0, 32);

  @override
  Future<Map<String, dynamic>> load() => vault.locked(() async {
    await _recover();
    return (await _read()).result;
  });

  @override
  Future<Map<String, dynamic>> save(
    Map<String, dynamic> study,
    String revision,
  ) => vault.locked(() async {
    await _recover();
    final current = await _read();
    if (revisionVault(revision) != vaultId) throw const VaultConflict();
    if (current.revision != revision) {
      // The reply may have been lost after the complete snapshot was saved.
      if (sameSubmission(current.study, study)) return current.result;
      throw VaultConflict();
    }
    for (final key in [
      'notes',
      'position',
      'webClips',
      'coach',
      'deskFocus',
      'completed',
      'graphs',
      'handoffs',
      'researchStudies',
    ]) {
      final existing = current.study[key];
      if ((!study.containsKey(key) ||
              (key != 'deskFocus' && study[key] == null)) &&
          (existing is List && existing.isNotEmpty ||
              existing is Map && existing.isNotEmpty)) {
        throw const VaultConflict('Incomplete study snapshot');
      }
    }
    return _write(current, study, current.migrations);
  });

  Future<String?> notePath(String nodeId) => vault.locked(() async {
    await _recover();
    return _nodeDocument((await _read()).documents, nodeId)?.path;
  });

  @override
  Future<Map<String, dynamic>> migrate(
    Map<String, dynamic> legacy,
    String source,
  ) => vault.locked(() async {
    if (source != 'browser' && source != 'macos') {
      throw const FormatException('Unknown legacy study source');
    }
    await _recover();
    final current = await _read();
    final original = jsonEncode(legacy);
    final checksum = _hash(original);
    if (current.migrations[source] == checksum) return current.result;
    final backup = '$_base/legacy-$source-$checksum.json';
    if (await vault.readText(backup) == null) {
      await vault.writeText(backup, original);
    }
    if (current.migrations.containsKey(source)) {
      throw VaultConflict(
        'The $source migration was already applied. The newer legacy snapshot is backed up in $backup.',
      );
    }
    final merged = _merge(_normalize(current.study), _normalize(legacy), '');
    return _write(current, _record(merged), {
      ...current.migrations,
      source: checksum,
    });
  });

  Future<_Snapshot> _read([Iterable<_Document> previous = const []]) async {
    final stateText = await vault.readText(_state);
    final state = stateText == null
        ? <String, dynamic>{}
        : _record(jsonDecode(stateText));
    final study = _normalize(_record(state['study']));
    final documents = <String, _Document>{};
    final prior = {
      for (final doc in previous)
        if (_journalKinds.containsKey(doc.kind)) doc.path: doc,
    };
    final paths = await vault.markdown('Learner');
    // Read a bounded batch in parallel, then process in stable path order.
    const batch = 12;
    for (var start = 0; start < paths.length; start += batch) {
      final texts = await Future.wait(
        paths.skip(start).take(batch).map(vault.readText),
      );
      for (final (offset, text) in texts.indexed) {
        if (text == null) continue;
        final path = paths[start + offset];
        final old = prior[path];
        final doc = old?.text == text ? old : _readNote(path, text);
        if (doc == null) continue;
        if (documents.containsKey(doc.identity)) {
          throw VaultConflict('Duplicate learner note identity in $path', path);
        }
        if (_journalKinds.containsKey(doc.kind) && doc.group.isNotEmpty) {
          throw InvalidStudyFile(path);
        }
        documents[doc.identity] = doc;
      }
    }

    final graphs = _record(study['graphs']);
    final notes = <String, dynamic>{};
    final coach = <String, dynamic>{};
    final clips = <String, dynamic>{};
    final evidence = <_Record>[];
    final handoffs = <_Record>[];
    final journal = const ResearchJournal().toJson();
    var completed = <String>[];
    _Record? deskFocus;
    for (final doc in documents.values) {
      final data = doc.data;
      final collection = _journalKinds[doc.kind];
      if (collection != null) {
        (journal[collection] as _Record)[doc.id] = data;
        continue;
      }
      switch (doc.kind) {
        case 'note':
          notes[doc.id] = data['text'];
        case 'turn':
          final graph = _record(
            graphs.putIfAbsent(doc.group, () => <String, dynamic>{}),
          );
          final turns = graph.putIfAbsent('turns', () => <_Record>[]) as List;
          turns.add(data);
        case 'evidence':
          evidence.add(_record(data['study']));
          if (data['clip'] != null) clips[doc.id] = data['clip'];
        case 'handoff':
          handoffs.add(data);
        case 'practice':
          coach[doc.id] = data;
        case 'progress':
          completed = List<String>.from(data['completed']);
        case 'selection':
          deskFocus = data;
      }
    }
    for (final graph in graphs.values.map(_record)) {
      final turns = graph.putIfAbsent('turns', () => <_Record>[]) as List;
      turns.sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
      final ids = {for (final turn in turns) turn['id'] as int};
      if (!ids.contains(graph['cursor'])) graph['cursor'] = null;
      _record(graph['positions'])
          .removeWhere((key, _) => !ids.contains(int.tryParse(key)));
    }
    final revisions = _record(journal['revisions']);
    _checkParents(revisions, documents);
    // No surviving file points forward to a deleted last revision.
    final claims = {for (final r in revisions.values) r['claim']};
    final recorded = _record(state['claimHeads']);
    final missing = {
      for (final e in recorded.entries)
        if (claims.contains(e.key) && revisions[e.value]?['claim'] != e.key)
          e.key: e.value,
    };
    if (missing.isNotEmpty) journal['missingHeads'] = missing;
    study.addAll({
      'version': 2,
      'journal': journal,
      'completed': completed,
      'deskFocus': deskFocus,
      'graphs': graphs,
      'notes': notes,
      'coach': coach,
      'researchStudies': evidence,
      'webClips': clips,
      'handoffs': handoffs,
    });
    final revision = _hash(
      jsonEncode([
        _digest(stateText),
        for (final doc in documents.values) [doc.path, _hash(doc.text)],
      ]),
    );
    return _Snapshot(
      study,
      '$vaultId.$revision',
      documents,
      _record(state['migrations']),
      recorded,
      stateText,
    );
  }

  Future<_Record> _write(
    _Snapshot current,
    _Record input,
    _Record migrations,
  ) async {
    final study = _normalize(input);
    if (study.containsKey('position')) {
      final place = StudyPosition.fromJson(_record(study['position']));
      if (!sameJson(place.toJson(), study['position'])) {
        throw const FormatException('Invalid reading position');
      }
    }
    final remove = study.remove('removeExcerpt');
    final picked = study.remove('pickedExcerpts');
    if (picked != null &&
        (picked is! List ||
            picked.any((key) => key is! String) ||
            remove != null)) {
      throw const FormatException('Invalid excerpt selection');
    }
    final Set<String> detached;
    if (remove == null) {
      detached = _checkJournal(
        current.study['journal'],
        study['journal'],
        picked == null ? const {} : Set<String>.from(picked),
      );
    } else {
      if (remove is! _Record ||
          remove['claim'] is! String ||
          remove['key'] is! String) {
        throw const FormatException('Invalid removal');
      }
      final journal = ResearchJournal.fromJson(current.study['journal']);
      detached = journal.detachedClaims;
      final redacted = journal.removeExcerpt(remove['claim'], remove['key']);
      if (!sameJson(study['journal'], redacted.toJson())) {
        throw const VaultConflict('Excerpt does not match');
      }
    }
    final revisions = _record(study['journal']?['revisions']);
    final parents = {for (final r in revisions.values) r['previous']};
    // A split chain can have several apparent tips. Preserve the last known one.
    final heads = <String, dynamic>{
      for (final r in revisions.values)
        if (!parents.contains(r['id']) && !detached.contains(r['claim']))
          r['claim'] as String: r['id'],
      for (final e in current.claimHeads.entries)
        if (detached.contains(e.key)) e.key: e.value,
    };
    final next = _documents(study, current.documents);
    for (final doc in next.values) {
      final old = current.documents[doc.identity];
      if (old != null) doc.path = old.path;
    }
    final changes = <_Record>[];
    for (final doc in next.values) {
      final old = current.documents[doc.identity];
      if (old != null &&
          sameJson(old.data, doc.data) &&
          doc.linksMatch(next, old)) {
        continue;
      }
      final before = await vault.readText(doc.path);
      if (before != old?.text) {
        throw VaultConflict('Learner note changed: ${doc.path}', doc.path);
      }
      changes.add({
        'path': doc.path,
        'before': _digest(before),
        'after': doc.encode(next, old),
      });
    }
    for (final doc in current.documents.values) {
      if (!next.containsKey(doc.identity)) {
        changes.add({
          'path': doc.path,
          'before': _hash(doc.text),
          'after': null,
        });
      }
    }
    final state = jsonEncode({
      'study': study,
      'migrations': migrations,
      if (heads.isNotEmpty) 'claimHeads': heads,
    });
    if (current.stateText == null
        ? next.isNotEmpty || migrations.isNotEmpty || _hasWorkspaceState(study)
        : !sameJson(jsonDecode(state), jsonDecode(current.stateText!))) {
      changes.add({
        'path': _state,
        'before': _digest(current.stateText),
        'after': state,
      });
    }
    if (changes.isNotEmpty) {
      await vault.writeText(_journal, jsonEncode(changes));
      await _recover();
    }
    // Never acknowledge an external change as our own queued snapshot.
    final written = await _read(current.documents.values);
    final expected = <String, String?>{
      _state: current.stateText,
      for (final doc in current.documents.values) doc.path: doc.text,
      for (final change in changes)
        change['path'] as String: change['after'] as String?,
    };
    final actual = <String, String?>{
      _state: written.stateText,
      for (final doc in written.documents.values) doc.path: doc.text,
    };
    for (final path in {...expected.keys, ...actual.keys}) {
      if (expected[path] != actual[path]) {
        throw VaultConflict('Vault changed during save: $path', path);
      }
    }
    return written.result;
  }

  Future<void> _recover() async {
    final pending = await vault.readText(_journal);
    if (pending == null || pending == '[]') return;
    final entries = (jsonDecode(pending) as List).map(_record).toList();
    // Check the whole batch before resuming so an external edit is preserved.
    for (final entry in entries) {
      final path = entry['path'] as String;
      if (path != _state &&
          (!path.startsWith('Learner/') || !path.endsWith('.md'))) {
        throw const FormatException('Invalid learner transaction path');
      }
      final current = await vault.readText(path);
      final after = entry['after'] as String?;
      if (current != after && _digest(current) != entry['before']) {
        await _preserveConflict(pending, path);
      }
    }
    for (final entry in entries) {
      final path = entry['path'] as String;
      final current = await vault.readText(path);
      final after = entry['after'] as String?;
      if (current == after) continue;
      if (_digest(current) != entry['before']) {
        await _preserveConflict(pending, path);
      }
      try {
        if (after == null) {
          await vault.trash(path, expected: current);
        } else {
          await vault.writeText(path, after, expected: (text: current));
        }
      } on VaultConflict {
        await _preserveConflict(pending, path);
      }
    }
    await vault.writeText(_journal, '[]');
  }

  Future<Never> _preserveConflict(String pending, String path) async {
    final backup = '$_base/conflict-${_hash(pending)}.json';
    await vault.writeText(backup, pending);
    await vault.writeText(_journal, '[]');
    throw VaultConflict(
      'An edit to $path interrupted a save. The pending changes are backed up in $backup.',
      backup,
    );
  }
}

class _Snapshot {
  _Snapshot(
    this.study,
    this.revision,
    this.documents,
    this.migrations,
    this.claimHeads,
    this.stateText,
  );
  final _Record study, migrations, claimHeads;
  final String revision;
  final Map<String, _Document> documents;
  final String? stateText;

  _Record get result => {'revision': revision, 'study': study};
}

_Record _normalize(_Record original) {
  final study = _record(jsonDecode(jsonEncode(original)));
  if (![1, 2].contains(study['version'] ?? 1)) {
    throw const FormatException('Unsupported study version');
  }
  study['version'] = 2;
  return study;
}

Object? _merge(Object? current, Object? legacy, String path) {
  if (current == null ||
      current is Map && current.isEmpty ||
      current is List && current.isEmpty) {
    return legacy;
  }
  if (legacy == null ||
      legacy is Map && legacy.isEmpty ||
      legacy is List && legacy.isEmpty) {
    return current;
  }
  if (sameJson(current, legacy)) return current;
  if (current is Map && legacy is Map) {
    final result = <String, dynamic>{...current.cast<String, dynamic>()};
    for (final entry in legacy.entries) {
      final key = entry.key as String;
      result[key] = _merge(result[key], entry.value, '$path/$key');
    }
    return result;
  }
  if (current is List && legacy is List) {
    if (path == '/completed' || path.startsWith('/canvas/links/')) {
      return {...current, ...legacy}.toList();
    }
    final id =
        path.endsWith('/turns') ||
        path == '/researchStudies' ||
        path == '/handoffs';
    if (id) {
      final rows = <Object?, dynamic>{
        for (final row in current) row['id']: row,
      };
      for (final row in legacy) {
        final key = row['id'];
        if (rows.containsKey(key) && !sameJson(rows[key], row)) {
          throw VaultConflict(
            'Legacy records overlap at $path. The original source is backed up.',
          );
        }
        rows[key] = row;
      }
      final merged = rows.values.toList();
      if (path.endsWith('/turns')) {
        merged.sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
      }
      return merged;
    }
  }
  if (path.startsWith('/graphs/') &&
      path.endsWith('/nextId') &&
      current is int &&
      legacy is int) {
    return current > legacy ? current : legacy;
  }
  if (path == '/activeBoard' ||
      path == '/lastLesson' ||
      path.startsWith('/position') ||
      path == '/externalAgentName' ||
      path.startsWith('/studyCanvasViews/') ||
      path.startsWith('/canvas/') ||
      path.startsWith('/graphs/') &&
          (path.endsWith('/cursor') || path.contains('/positions/'))) {
    return current;
  }
  throw VaultConflict(
    'Legacy records disagree at $path. The original source is backed up.',
  );
}

const _journalKinds = {
  'question': 'questions',
  'claim': 'revisions',
  'attempt': 'attempts',
};

_Document? _readNote(String path, String text) {
  try {
    final doc = _Document.read(path, text);
    if (doc != null && _journalKinds.containsKey(doc.kind)) {
      final canonical = switch (doc.kind) {
        'claim' => ClaimRevision.fromJson(doc.data).toJson(),
        'question' => Inquiry.fromJson(doc.data).toJson(),
        _ => PracticeAttempt.fromJson(doc.data).toJson(),
      };
      if (!sameJson(canonical, doc.data)) {
        throw const FormatException('Unsupported fields');
      }
    }
    return doc;
  } on FormatException {
    throw InvalidStudyFile(path);
  } on TypeError {
    throw InvalidStudyFile(path);
  } on ArgumentError {
    throw InvalidStudyFile(path);
  }
}

// A deleted predecessor is recoverable. An ambiguous or cyclic history is not.
void _checkParents(_Record revisions, Map<String, _Document> docs) {
  final visited = <String>{};
  final children = <String>{};
  for (final id in revisions.keys) {
    var cursor = id;
    final path = <String>{};
    while (!visited.contains(cursor)) {
      final r = _record(revisions[cursor]);
      final parent = r['previous'] as String?;
      final prior = revisions[parent];
      if (!path.add(cursor) ||
          (parent == null) != (r['claim'] == cursor) ||
          parent != null && !children.add(parent) ||
          prior != null &&
              (prior['claim'] != r['claim'] ||
                  prior['question'] != r['question'])) {
        throw InvalidStudyFile(docs[_identity('claim', cursor)]!.path);
      }
      if (prior == null || parent == null) break;
      cursor = parent;
    }
    visited.addAll(path);
  }
}

Set<String> _checkJournal(_Record previous, Object? value, Set<String> picked) {
  final before = ResearchJournal.fromJson(previous);
  if (value == null && before.isEmpty) return const {};
  if (value is! _Record) throw const VaultConflict('Update the study client');
  final next = ResearchJournal.fromJson(value);
  if (!sameJson(before.missingHeads, next.missingHeads)) {
    throw const VaultConflict('Incomplete revision history');
  }
  if (!sameJson(next.toJson(), value)) {
    throw const FormatException('Noncanonical journal snapshot');
  }
  for (final key in _journalKinds.values) {
    if (!_record(value[key]).keys
        .toSet()
        .containsAll(_record(previous[key]).keys)) {
      throw const VaultConflict('Incomplete journal snapshot');
    }
  }
  for (final q in before.questions.values) {
    final saved = next.questions[q.id]!;
    if ((q.criterion != null || q.goalTask != null || q.goalDue != null) &&
        saved.criterion == null &&
        saved.goalTask == null &&
        saved.goalDue == null) {
      throw const VaultConflict(
        'Update the study client before changing this goal',
      );
    }
  }
  final detached = before.detachedClaims;
  for (final r in next.revisions.values) {
    final old = before.revisions[r.id];
    if (old != null) {
      if (!sameJson(old.toJson(), r.toJson())) {
        throw const VaultConflict('Existing revision changed');
      }
      continue;
    }
    if (detached.contains(r.claim)) {
      throw const VaultConflict(
        'Restore the missing revision before continuing this claim',
      );
    }
    final parent = before.revisions[r.previous];
    if (r.attempt case final id?) {
      final a = before.attempts[id];
      final q = next.questions[r.question];
      if (a == null ||
          !a.reviewed ||
          q == null ||
          q.archived ||
          (a.question != null
              ? a.question != r.question
              : a.lesson != q.lesson)) {
        throw const VaultConflict(
          'Review the original practice before linking',
        );
      }
    }
    if (parent != null &&
        r.sources.any(
          (s) =>
              !parent.sources.any(s.isExcerptOf) &&
              !picked.contains(s.excerptKey),
        )) {
      throw const VaultConflict('Choose new excerpts explicitly');
    }
    if (!next.questions.containsKey(r.question) ||
        r.externallyEdited ||
        (r.previous == null
            ? r.claim != r.id
            : parent == null ||
                  parent.claim != r.claim ||
                  parent.question != r.question ||
                  next.revisions.values
                          .where((v) => v.previous == parent.id)
                          .length !=
                      1)) {
      throw const FormatException('Invalid claim ancestry');
    }
  }
  for (final a in next.attempts.values) {
    final old = before.attempts[a.id];
    if (old == null) {
      if (a.fingerprint == null ||
          a.needsCheck ||
          !a.hinted && next.usedHint(a.lesson, a.scenario, a.version)) {
        throw const VaultConflict('Practice record needs review');
      }
      if (a.question != null && next.questions[a.question]?.archived != false) {
        throw const FormatException('Unknown practice question');
      }
    } else if (sameJson(old.toJson(), a.toJson())) {
      continue;
    } else if (old.needsCheck ||
        !sameJson(
          old
              .review(
                due: a.due,
                answer: a.first,
                marks: old.reviewed || old.first == null ? old.marks : a.marks,
                followUp: old.reviewed || old.first == null
                    ? old.followUp
                    : a.followUp,
              )
              .toJson(),
          a.toJson(),
        )) {
      throw const VaultConflict('Cannot replace a submitted answer');
    }
  }
  return detached;
}

Map<String, _Document> _documents(
  _Record study,
  Map<String, _Document> previous,
) {
  final docs = <String, _Document>{};
  void add(String kind, String id, String group, String title, _Record data) {
    final doc = _Document(kind, id, group, title, data);
    if (docs.containsKey(doc.identity)) {
      throw const FormatException('Duplicate learner identity');
    }
    docs[doc.identity] = doc;
  }

  final journal = _record(study.remove('journal'));
  for (final kind in _journalKinds.entries) {
    for (final row in _record(journal[kind.value]).entries) {
      final data = _record(row.value);
      add(kind.key, row.key, '', _title(kind.key, row.key, data), data);
    }
  }
  for (final entry in _record(study.remove('notes')).entries) {
    add('note', entry.key, '', entry.key, {'text': entry.value});
  }
  final focus = _record(study.remove('deskFocus'));
  if (focus.isNotEmpty) {
    add('selection', 'desk', '', 'Selected evidence', focus);
  }
  final completed = study.remove('completed') as List? ?? const [];
  if (completed.isNotEmpty ||
      previous.containsKey(_identity('progress', 'courses'))) {
    add('progress', 'courses', '', 'Course progress', {'completed': completed});
  }
  final graphs = _record(study['graphs']);
  for (final graph in graphs.entries) {
    final layout = _record(graph.value);
    var nextId = layout['nextId'] as int? ?? 1;
    for (final turn in layout.remove('turns') as List? ?? const []) {
      final data = _record(turn);
      final id = data['id'] as int;
      if (id >= nextId) nextId = id + 1;
      add('turn', '$id', graph.key, data['question'] as String, data);
    }
    layout['nextId'] = nextId;
  }
  final clips = _record(study.remove('webClips'));
  for (final row in study.remove('researchStudies') as List? ?? const []) {
    final data = _record(row);
    final id = data['id'] as String;
    add('evidence', id, '', '${data['title']}', {
      'study': data,
      if (clips[id] != null) 'clip': clips[id],
    });
  }
  for (final row in study.remove('handoffs') as List? ?? const []) {
    final data = _record(row);
    add('handoff', data['id'] as String, '', '${data['question']}', data);
  }
  for (final entry in _record(study.remove('coach')).entries) {
    add('practice', entry.key, '', entry.key, _record(entry.value));
  }
  return docs;
}

bool _hasWorkspaceState(_Record study) => study.entries.any(
  (entry) =>
      entry.key != 'version' &&
      entry.value != null &&
      entry.value != '' &&
      (entry.value is! Map || (entry.value as Map).isNotEmpty) &&
      (entry.value is! List || (entry.value as List).isNotEmpty),
);
