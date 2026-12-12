import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'obsidian_vault.dart';
import 'study_vault.dart';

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
    if (current.revision != revision) throw VaultConflict();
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

  Future<_Snapshot> _read() async {
    final stateText = await vault.readText(_state);
    final state = stateText == null
        ? <String, dynamic>{}
        : _record(jsonDecode(stateText));
    final study = _normalize(_record(state['study']));
    final documents = <String, _Document>{};
    final paths = await vault.markdown('Learner');
    paths.sort();
    for (final path in paths) {
      final text = await vault.readText(path);
      if (text == null) continue;
      final doc = _Document.read(path, text);
      if (doc == null) continue;
      if (documents.containsKey(doc.identity)) {
        throw VaultConflict('Duplicate learner note identity in $path');
      }
      documents[doc.identity] = doc;
    }

    final graphs = _record(study['graphs']);
    final notes = <String, dynamic>{};
    final coach = <String, dynamic>{};
    final clips = <String, dynamic>{};
    final evidence = <_Record>[];
    final handoffs = <_Record>[];
    var completed = <String>[];
    _Record? deskFocus;
    for (final doc in documents.values) {
      final data = doc.data;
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
      final ids = <int>{};
      for (final turn in turns) {
        final id = turn['id'] as int;
        final parent = turn['parent'];
        if (!ids.contains(parent)) turn['parent'] = null;
        ids.add(id);
        final context = turn['contextTurns'];
        if (context is List) {
          turn['contextTurns'] = context
              .where((value) => value != id && ids.contains(value))
              .toList();
        }
      }
      if (!ids.contains(graph['cursor'])) graph['cursor'] = null;
      _record(graph['positions'])
          .removeWhere((key, _) => !ids.contains(int.tryParse(key)));
    }
    for (final handoff in handoffs) {
      final graph = _record(graphs[handoff['lesson']]);
      final turns = graph['turns'] as List? ?? const [];
      if (handoff['parent'] != null &&
          !turns.any((turn) => turn['id'] == handoff['parent'])) {
        handoff['parent'] = null;
      }
    }
    study.addAll({
      'version': 2,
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
      revision,
      documents,
      _record(state['migrations']),
      stateText,
    );
  }

  Future<_Record> _write(
    _Snapshot current,
    _Record input,
    _Record migrations,
  ) async {
    final study = _normalize(input);
    final next = _documents(study, current.documents);
    for (final doc in next.values) {
      final old = current.documents[doc.identity];
      if (old != null) doc.path = old.path;
    }
    final changes = <_Record>[];
    for (final doc in next.values) {
      final old = current.documents[doc.identity];
      if (old != null &&
          _same(old.data, doc.data) &&
          doc.linksMatch(next, old)) {
        continue;
      }
      final before = await vault.readText(doc.path);
      if (before != old?.text) {
        throw VaultConflict('Learner note changed: ${doc.path}');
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
    final state = jsonEncode({'study': study, 'migrations': migrations});
    if (current.stateText == null
        ? next.isNotEmpty || migrations.isNotEmpty || _hasWorkspaceState(study)
        : !_same(jsonDecode(state), jsonDecode(current.stateText!))) {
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
    return (await _read()).result;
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
      if (after == null) {
        await vault.trash(path);
      } else {
        await vault.writeText(path, after);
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
    );
  }
}

class _Snapshot {
  _Snapshot(
    this.study,
    this.revision,
    this.documents,
    this.migrations,
    this.stateText,
  );
  final _Record study, migrations;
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
  if (_same(current, legacy)) return current;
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
        if (rows.containsKey(key) && !_same(rows[key], row)) {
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

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.entries.every(
          (entry) =>
              b.containsKey(entry.key) && _same(entry.value, b[entry.key]),
        );
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        a.indexed.every((entry) => _same(entry.$2, b[entry.$1]));
  }
  return a == b;
}

bool _hasWorkspaceState(_Record study) => study.entries.any(
  (entry) =>
      entry.key != 'version' &&
      entry.value != null &&
      entry.value != '' &&
      (entry.value is! Map || (entry.value as Map).isNotEmpty) &&
      (entry.value is! List || (entry.value as List).isNotEmpty),
);
