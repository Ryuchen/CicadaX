import 'dart:convert';

import '../backend/repository_docs.dart';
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
  @override
  void close() {}
}

class BrowserDocs implements DocumentSource {
  @override
  final files = <String, RepositoryDoc>{};
  @override
  Future<void> restore() async {}
  @override
  Future<void> refresh() async {
    final docs = jsonDecode(await data('docs')) as Json;
    files.clear();
    for (final e in docs.entries) {
      files[e.key] = RepositoryDoc(e.key, e.value['sha'], e.value['text']);
    }
  }

  @override
  void close() {}
}
