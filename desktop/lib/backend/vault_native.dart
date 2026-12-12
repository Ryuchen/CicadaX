import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'repository_docs.dart';
import 'vault_workspace.dart';
import 'weekly_research.dart';
import 'workbench.dart';

/// Native widget adapters share the same source vault as the local Web service.
class NativeVaultDocs implements DocumentSource {
  NativeVaultDocs(this.workspace);
  final VaultWorkspace workspace;
  @override
  final files = <String, RepositoryDoc>{};

  @override
  Future<void> restore() async {}

  @override
  Future<void> refresh() async {
    final contents = await workspace.documents();
    files
      ..clear()
      ..addEntries(
        contents.entries.map((entry) {
          final bytes = utf8.encode(entry.value);
          final revision = sha1.convert([
            ...ascii.encode('blob ${bytes.length}\x00'),
            ...bytes,
          ]).toString();
          return MapEntry(
            entry.key,
            RepositoryDoc(entry.key, revision, entry.value),
          );
        }),
      );
  }

  @override
  void close() {}
}

class NativeVaultWeeks implements WeeklySource {
  NativeVaultWeeks(this.workspace);
  final VaultWorkspace workspace;

  @override
  Future<List<String>> cachedWeeks() => workspace.weeks(online: false);

  @override
  Future<List<String>> weeks() => workspace.weeks(online: true);

  @override
  Future<WeeklyReport> report(String week, {required bool online}) async =>
      WeeklyReport(
        week,
        jsonDecode(await workspace.report(week, online: online)) as Json,
      );

  @override
  void close() {}
}
