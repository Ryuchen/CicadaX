import 'dart:convert';

import '../backend/repository_docs.dart';
import '../backend/document_outline.dart';
import '../backend/study_outline.dart';
import '../backend/weekly_research.dart';
import '../backend/workbench.dart';
import '../backend/study_vault.dart';
import 'platform.dart';

class _BrowserVault implements StudyVault {
  @override
  Future<Json> load() async =>
      bindStudyVault(jsonDecode(await data('vault/study')) as Json);
  @override
  Future<Json> save(Json study, String revision) => vaultPost(
    study.containsKey('journal') ? 'vault/study/journal' : 'vault/study',
    {'study': study, 'revision': revision},
  );
  @override
  Future<Json> migrate(Json legacy, String source) => vaultPost(
    'vault/migrate',
    {'study': legacy, 'source': source},
  ).then(bindStudyVault);
}

class BrowserStudyStore extends StudyStore {
  BrowserStudyStore() : super(null, _BrowserVault());

  int _savesInFlight = 0;
  bool unsaved = false, conflict = false;
  Json? legacyRecovery;
  bool get writing => _savesInFlight > 0;

  @override
  Future<void> save({
    ResearchJournal? changes,
    CourseNoteEdit? note,
    String? removeHandoff,
    Set<String> pickedExcerpts = const {},
    bool confirmOnError = false,
    StudyPosition? onSuccess,
  }) async {
    _savesInFlight++;
    try {
      await super.save(
        changes: changes,
        note: note,
        removeHandoff: removeHandoff,
        pickedExcerpts: pickedExcerpts,
        confirmOnError: confirmOnError,
        onSuccess: onSuccess,
      );
      unsaved = false;
      conflict = false;
    } catch (error) {
      // Form edits stay in the editor until committed.
      if (changes != null || note != null || removeHandoff != null) rethrow;
      unsaved = true;
      conflict = error is VaultHttpError && error.conflict;
      rethrow;
    } finally {
      _savesInFlight--;
    }
  }

  @override
  Future<void> load() async {
    final old = readPreference('study'), drafts = legacyCoachPreferences();
    final contextText = readPreference('deskContext');
    final context = _legacyContext(contextText);
    if (old == null && drafts.isEmpty && context['focus'] == null) {
      return reloadVault();
    }
    final legacy = jsonDecode(old ?? '{"version":2}') as Json;
    if (drafts.isNotEmpty) {
      legacy['coach'] = {
        ...?legacy['coach'] as Json?,
        for (final entry in drafts.entries)
          entry.key.substring(6): jsonDecode(entry.value),
      };
    }
    if (context['focus'] != null) legacy['deskFocus'] = context['focus'];
    try {
      await loadLegacy(legacy, 'browser');
    } on VaultHttpError catch (error) {
      if (!error.conflict) rethrow;
      legacyRecovery = legacy;
      return reloadVault();
    }
    legacyRecovery = null;
    if (old != null) removePreferenceIfEqual('study', old);
    for (final entry in drafts.entries) {
      removePreferenceIfEqual(entry.key, entry.value);
    }
    if (contextText != null &&
        context.containsKey('focus') &&
        readPreference('deskContext') == contextText) {
      context.remove('focus');
      writePreference('deskContext', jsonEncode(context));
    }
  }

  static Json _legacyContext(String? text) {
    try {
      final value = jsonDecode(text ?? '{}');
      if (value is Json) return value;
    } on FormatException {
      // Navigation preferences can be recreated without touching legacy data.
    }
    return {};
  }

  @override
  Future<void> reloadVault() async {
    await super.reloadVault();
    unsaved = false;
    conflict = false;
  }
}

class BrowserVault {
  Future<String> name() async =>
      (jsonDecode(await data('vault/info')) as Json)['name'] as String;

  Future<String?> uri([String? node]) async =>
      (jsonDecode(
            await data('vault/note', node == null ? null : {'node': node}),
          ) as Json)['uri']
          as String?;

  Future<void> sync() async {
    await vaultPost('vault/sync', {});
  }
}

class BrowserWeeks implements WeeklySource {
  @override
  Future<List<String>> cachedWeeks() async =>
      List<String>.from(jsonDecode(await data('weeks')));

  @override
  Future<List<String>> weeks() async =>
      List<String>.from(jsonDecode(await data('weeks', {'online': 'true'})));
  @override
  Future<WeeklyReport> report(String week, {required bool online}) async =>
      WeeklyReport(
        week,
        jsonDecode(await data('report', {'week': week, 'online': '$online'})),
      );
  Future<String?> excerpt(CaseEvidence item) async {
    try {
      return jsonDecode(
        await data('case-excerpt', {
          'week': item.report.week,
          'stamp': item.report.stamp,
          'paper': item.paperId,
          'method': item.method,
        }),
      ) as String?;
    } catch (_) {
      return null;
    }
  }

  @override
  void close() {}
}

class BrowserDocs implements LazyDocumentSource {
  @override
  final files = <String, RepositoryDoc>{};
  final _manifest = <String, RepositoryDoc>{}, _lru = <String>[];
  final _pending = <String, Future<void>>{};
  @override
  Future<void> restore() async {}
  @override
  Future<void> refresh() async {
    final docs = jsonDecode(await data('doc-index')) as Json;
    _manifest.clear();
    for (final e in docs.entries) {
      final row = e.value;
      final outline = RepositoryDoc.outline(e.key, row['sha'], [
        for (final s in row['sections']) DocSection.fromOutline(s),
      ]);
      _manifest[e.key] = outline;
      if (files[e.key]?.sha != outline.sha) files[e.key] = outline;
    }
    files.removeWhere((path, _) => !_manifest.containsKey(path));
    _lru.removeWhere((path) => files[path]?.loaded != true);
  }

  @override
  Future<void> hydrate(String path) async {
    final entry = files[path];
    if (entry == null) return;
    if (entry.loaded) {
      _lru
        ..remove(path)
        ..add(path);
      return;
    }
    await (_pending[path] ??= _load(path, entry).whenComplete(() {
      _pending.remove(path);
    }));
  }

  Future<void> _load(String path, RepositoryDoc entry) async {
    final row = jsonDecode(await data('document', {'path': path}));
    if (files[path]?.sha != entry.sha) return;
    final doc = RepositoryDoc(path, row['sha'], row['text']);
    if (doc.sha != entry.sha) {
      _manifest[path] = RepositoryDoc.outline(path, doc.sha, [
        for (final s in doc.sections) DocSection.fromOutline(s.outline),
      ]);
    }
    files[path] = doc;
    _lru
      ..remove(path)
      ..add(path);
    while (_lru.length > 12) {
      final old = _lru.removeAt(0);
      files[old] = _manifest[old]!;
    }
  }

  @override
  Future<Map<String, String>> searchSections(String term) async {
    final rows = jsonDecode(
      await data('doc-search', {'q': term, 'preview': '1'}),
    ) as List;
    return {
      for (final row in rows)
        if (row case {'id': final String id, 'excerpt': final String text})
          id: text
        else if (row is String)
          row: '',
    };
  }

  @override
  void close() {}
}

class BrowserStudyLibrary implements SearchableStudyLibrary {
  @override
  final files = <String, StudyOutline>{};
  final loading = <String, Future<void>>{};
  @override
  Future<void> refresh() async {
    final rows = jsonDecode(await data('study-canvases')) as List;
    final next = <String, StudyOutline>{};
    for (final row in rows) {
      final outline = StudyOutline.fromJson(row);
      final old = files[outline.root];
      next[outline.root] =
          old != null &&
              old.revision == outline.revision &&
              old.path == outline.path &&
              old.vaultPath == outline.vaultPath &&
              jsonEncode(old.rows) == jsonEncode(outline.rows)
          ? old
          : outline;
    }
    files
      ..clear()
      ..addAll(next);
  }

  @override
  Future<Map<String, String>> search(String board, String query) async =>
      Map<String, String>.from(
        jsonDecode(await data('study-search', {'board': board, 'q': query}))
            as Map,
      );

  @override
  Future<void> hydrate(StudyOutline doc) async {
    if (doc.lines != null) return;
    await (loading[doc.root] ??= _read(doc).whenComplete(() {
      loading.remove(doc.root);
    }));
  }

  Future<void> _read(StudyOutline doc) async {
    final row = jsonDecode(
      await data('study-file', {
        'library': doc.library,
        'path': doc.path,
        'root': doc.root,
      }),
    );
    if (row['revision'] != doc.revision) {
      throw const FormatException('Study file changed');
    }
    doc.lines = const LineSplitter().convert(row['text'] as String);
  }
}
