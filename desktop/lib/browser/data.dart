import 'dart:convert';

import '../backend/repository_docs.dart';
import '../backend/document_outline.dart';
import '../backend/study_outline.dart';
import '../backend/weekly_research.dart';
import '../backend/workbench.dart';
import 'platform.dart';

class BrowserStudyStore extends StudyStore {
  BrowserStudyStore() : super.memory();
  @override
  Future<void> load() async {
    final raw = readPreference('study');
    if (raw != null) restore(jsonDecode(raw));
  }

  @override
  Future<void> save() async => writePreference('study', jsonEncode(snapshot()));
}

class BrowserWeeks implements WeeklySource {
  @override
  Future<List<String>> cachedWeeks() async {
    try {
      return List<String>.from(jsonDecode(await data('weeks')));
    } catch (_) {
      return [];
    }
  }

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

class BrowserStudyLibrary implements StudyLibrary {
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
      next[outline.root] = old?.revision == outline.revision ? old! : outline;
    }
    files
      ..clear()
      ..addAll(next);
  }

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
