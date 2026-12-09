import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'document_outline.dart';
import 'obsidian_vault.dart';
import 'paper_excerpt.dart';
import 'vault_learning.dart';
import 'vault_notes.dart';
import 'vault_sources.dart';

const _repo = 'Ryuchen/CicadaX';
const _archive = 'https://raw.githubusercontent.com/wiki/$_repo';
const _home = 'CicadaX Home.md';
const _weeksNote = 'Research/Weeks.md';
final _weekId = RegExp(r'^\d{4}-W(?:0[1-9]|[1-4]\d|5[0-3])$');
final _quoteName = RegExp(r'^quote-[a-f0-9]{64}-[a-f0-9]{64}\.txt$');

/// Shared by the loopback bridge and the native client. Network and old
/// application directories are import sources. Reads return the Vault edition.
class VaultWorkspace {
  VaultWorkspace(
    this.files, {
    this.repository,
    this.legacyApp,
    this.weeklyCaches = const [],
    this.legacyStudy,
  }) : sources = VaultSources(files),
       learning = VaultLearning(files),
       notes = VaultNotes(files);

  final VaultFiles files;
  final VaultSources sources;
  final VaultLearning learning;
  final VaultNotes notes;
  final Directory? repository, legacyApp, legacyStudy;
  final List<Directory> weeklyCaches;
  Future<void>? _ready, _sync;

  Future<void> initialize() =>
      _ready ??= _bootstrap().onError((Object error, StackTrace stack) {
        _ready = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<void> _bootstrap() async {
    await files.initialize();
    await files.locked(() async {
      const completed = '.cicadax/import-v1';
      final first = await files.readText(completed) == null;
      if (first) {
        final repo = repository;
        final legacy = legacyApp;
        if (repo != null) {
          await _localSources(repo);
        } else {
          final oldCourse = legacy == null
              ? null
              : await _legacyText(legacy, 'curriculum/course-en.json');
          if (oldCourse != null) {
            await sources.importCatalog(oldCourse);
          }
          final oldDocs = legacy == null
              ? null
              : await _legacyText(
                  legacy,
                  'repository-docs/repository-docs.json',
                );
          if (oldDocs != null) {
            final catalog = jsonDecode(oldDocs) as Map;
            await sources.importDocuments({
              for (final entry in catalog.entries)
                if (_publishedDoc(entry.key as String))
                  entry.key as String: entry.value['text'] as String,
            });
          }
          if (oldCourse == null || oldDocs == null) {
            try {
              await _remoteSources();
            } on IOException {
              if (oldCourse == null) rethrow;
            } on TimeoutException {
              if (oldCourse == null) rethrow;
            }
          }
        }
      }
      final legacy = legacyApp;
      final archives = <String>{
        for (final dir in weeklyCaches) dir.absolute.path,
        if (legacy != null) '${legacy.path}/weekly-research',
      };
      for (final path in archives) {
        final directory = Directory(path);
        final marker =
            '.cicadax/imports/weekly-${_hash(directory.absolute.path)}';
        if (await directory.exists() && await files.readText(marker) == null) {
          await _importArchive(directory);
          await files.writeText(marker, '1\n');
        }
      }
      if (legacy != null) {
        final marker = '.cicadax/imports/macos-${_hash(legacy.absolute.path)}';
        if (await files.readText(marker) == null) {
          final oldStudy = await _legacyText(legacy, 'study.json');
          if (oldStudy != null) {
            await learning.migrate(
              jsonDecode(oldStudy) as Map<String, dynamic>,
              'macos',
            );
            await files.writeText(marker, '1\n');
          }
        }
      }
      if (first) {
        await _createHome();
        await files.writeText(completed, '1\n');
      }
      await _writeWeeksNote();
      final previous = legacyStudy;
      if (previous != null && await previous.exists()) {
        await notes.importLegacy(previous);
      }
    });
  }

  Future<String> catalog() async {
    await initialize();
    return sources.catalog();
  }

  Future<Map<String, String>> documents() async {
    await initialize();
    return sources.documents();
  }

  Future<List<String>> weeks({required bool online}) async {
    await initialize();
    if (!online) return sources.weeks();
    final known = {...await sources.weeks(), ...await _publishedWeeks()};
    return known.toList()..sort((a, b) => b.compareTo(a));
  }

  Future<String> report(String week, {required bool online}) async {
    if (!_weekId.hasMatch(week)) throw const FormatException('Invalid week');
    await initialize();
    if (online) await _importWeek(week);
    final text = await sources.report(week);
    if (text == null) {
      throw const FormatException(
        'This weekly report is unavailable in the vault',
      );
    }
    return text;
  }

  Future<void> _importWeek(String week) async {
    final text = await _fetch(
      Uri.parse('$_archive/weekly-data/AgentHarm-Weekly-$week.json'),
      12 << 20,
    );
    await sources.importReport(week, text);
    await _writeWeeksNote();
  }

  Future<List<String>> _publishedWeeks() async {
    final index = await _fetch(
      Uri.parse('$_archive/AgentHarm-Weekly.md'),
      2 << 20,
    );
    final weeks =
        RegExp(
              r'\[(\d{4}-W\d\d)\]\(https://github\.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly-\1\)',
            )
            .allMatches(index)
            .map((m) => m[1]!)
            .where(_weekId.hasMatch)
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    if (weeks.isEmpty) throw const FormatException('Empty Wiki archive index');
    return weeks;
  }

  Future<void> syncSources() =>
      _sync ??= _syncSources().whenComplete(() => _sync = null);
  Future<void> _syncSources() async {
    await initialize();
    if (repository case final Directory repo) {
      await _localSources(repo);
    } else {
      await _remoteSources();
    }
    final published = await _publishedWeeks();
    final available = (await sources.weeks()).toSet();
    for (final week in published) {
      if (week == published.first || !available.contains(week)) {
        await _importWeek(week);
      }
    }
  }

  Future<void> _importArchive(Directory dir) async {
    if (!await dir.exists()) return;
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File) continue;
      final name = file.uri.pathSegments.last;
      if (name.endsWith('.json')) {
        final week = name.substring(0, name.length - 5);
        if (_weekId.hasMatch(week)) {
          await sources.importReport(week, await file.readAsString());
        }
      } else if (_quoteName.hasMatch(name)) {
        await _saveQuote(name, (await file.readAsString()).trim());
      }
    }
  }

  String _quotePath(String name) =>
      'Research/Excerpts/${name.substring(0, name.length - 4)}.md';

  Future<void> _saveQuote(String name, String quote, {String? source}) async {
    if (quote.isEmpty) return;
    await files.locked(() async {
      final path = _quotePath(name);
      final fingerprint =
          '.cicadax/excerpts/${name.substring(0, name.length - 4)}.sha256';
      if (await files.readText(fingerprint) != null) return;
      final note = VaultNote({
        'cicadax_kind': 'verified excerpt',
        'source': ?source,
      }, '$quote\n');
      final existing = await files.readText(path);
      if (existing == null) {
        await files.writeText(path, note.encode());
      } else if (VaultNote.parse(existing).body.trim() != quote) {
        return;
      }
      await files.writeText(
        fingerprint,
        sha256.convert(utf8.encode(quote)).toString(),
      );
    });
  }

  Future<String?> excerpt({
    required String week,
    required String stamp,
    required String method,
    required String paper,
  }) async {
    await initialize();
    final version = await sources.reportAtRevision(week, stamp);
    if (version == null) return null;
    final entry = jsonDecode(version)['skills']?[method]?['evidence']?[paper];
    if (entry is! Map || entry['vault_edited'] == true) return null;
    final digest = entry['passage_sha256'], signal = entry['signal'];
    if (digest is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        signal is! String) {
      return null;
    }
    final name = quoteCacheName(digest, signal);
    final fingerprint = await files.readText(
      '.cicadax/excerpts/${name.substring(0, name.length - 4)}.sha256',
    );
    if (fingerprint != null) {
      final stored = await files.readText(_quotePath(name));
      if (stored == null) return null;
      final quote = VaultNote.parse(stored).body.trim();
      return sha256.convert(utf8.encode(quote)).toString() == fingerprint
          ? quote
          : null;
    }
    final url = Uri.parse(paperUrl(entry['source'] as String, paper))
        .removeFragment();
    final quote = verifiedPaperExcerpt(
      await _fetch(url, 12 << 20),
      entry['paragraph'] as int,
      digest,
      signal,
    );
    if (quote != null) await _saveQuote(name, quote, source: url.toString());
    return quote;
  }

  Future<Uri?> noteUri(String? node) async {
    await initialize();
    if (node == null || node.isEmpty || node == 'root') {
      if (await files.readText(_home) == null) return null;
      return files.openUri(_home);
    }
    String? path;
    if (node.startsWith('personal/')) path = await notes.notePath(node);
    if (path == null &&
        (node.contains('/turn/') ||
            node.contains('/passage/') ||
            node.endsWith('/note') ||
            node.startsWith('study/') ||
            node.startsWith('practice/'))) {
      path = await learning.notePath(node);
    }
    path ??= await sources.notePath(node);
    path ??= await learning.notePath(node);
    return path == null ? null : files.openUri(path);
  }

  Future<void> _createHome() async {
    if (await files.readText(_home) != null) return;
    final lessons = jsonDecode(await sources.catalog()) as List;
    final lines = <String>['# 禅知 CicadaX', '', '## 课程', ''];
    for (final lesson in lessons) {
      final path = await sources.notePath('lesson/${lesson['id']}');
      if (path != null) {
        lines.add('- ${_link(path, lesson['title'] as String)}');
      }
    }
    lines.addAll([
      '',
      '## 研究与学习',
      '',
      '- ${_link(_weeksNote, '按周浏览论文、评估方法和题号证据')}',
    ]);
    final readme = await sources.notePath('doc/README.md');
    if (readme != null) lines.add('- ${_link(readme, '项目指南')}');
    lines.addAll([
      '',
      '在库中创建 Markdown 笔记，可以在禅知的画布切换器中打开。课程笔记、导师练习和问答分支保存在 Learner 文件夹。',
      '',
    ]);
    await files.writeText(_home, lines.join('\n'));
  }

  Future<void> _writeWeeksNote() => files.locked(() async {
    const marker = '.cicadax/weeks-note.sha256';
    final last = await files.readText(marker);
    final old = await files.readText(_weeksNote);
    if (old == null && last != null || old != null && _hash(old) != last) {
      return;
    }
    final lines = <String>['# 每周研究', '', '从周报进入论文、评估方法和题号，再从证据卡打开论文原文。', ''];
    for (final week in await sources.weeks()) {
      final path = await sources.notePath('week/$week');
      if (path != null) lines.add('- ${_link(path, week)}');
    }
    final text = '${lines.join('\n')}\n';
    if (old == text) return;
    await files.writeText(_weeksNote, text);
    await files.writeText(marker, _hash(text));
  });

  static String _hash(String text) =>
      sha256.convert(utf8.encode(text)).toString();
  static String _link(String path, String title) =>
      '[[${path.substring(0, path.length - 3)}|${title.replaceAll(RegExp(r'[\[\]|]'), ' ')}]]';

  static bool _publishedDoc(String path) =>
      path.endsWith('.md') &&
      !path.contains('\\') &&
      !path.split('/').any((part) => part.isEmpty || part.startsWith('.')) &&
      (path == 'README.md' ||
          path == 'desktop/README.md' ||
          path.startsWith('docs/') ||
          path.startsWith('desktop/docs/'));

  /// Walk the tracked documentation closure. Untracked local Markdown is never
  /// repository source material.
  Future<void> _localSources(Directory dir) async {
    await sources.importCatalog(
      await File('${dir.path}/docs/learn/en.json').readAsString(),
    );
    final tree = await Process.run('git', [
      'ls-files',
      '-z',
      '--',
      '*.md',
    ], workingDirectory: dir.path);
    if (tree.exitCode != 0) {
      throw const FileSystemException('Cannot read tracked documentation');
    }
    final tracked = (tree.stdout as String)
        .split('\x00')
        .where((p) => p.endsWith('.md'))
        .toSet();
    final documents = <String, String>{};
    final paths = tracked.where(_publishedDoc).toList();
    final seen = paths.toSet();
    final base = await dir.resolveSymbolicLinks();
    for (var i = 0; i < paths.length; i++) {
      final path = paths[i];
      final file = File('$base/$path');
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await file.resolveSymbolicLinks() != file.path) {
        continue;
      }
      final source = documents[path] = await file.readAsString();
      final origin = Uri(path: '/$path');
      for (final section in documentSections(path, source)) {
        for (final href in section.links.keys) {
          final url = origin.resolve(href);
          if (url.hasScheme || url.hasAuthority) continue;
          final relative = url.pathSegments
              .join('/')
              .replaceFirst(RegExp(r'/$'), '');
          final target = tracked.contains(relative)
              ? relative
              : '$relative/README.md';
          if (tracked.contains(target) && seen.add(target)) paths.add(target);
        }
      }
    }
    await sources.importDocuments(documents);
  }

  Future<void> _remoteSources() async {
    final tree = jsonDecode(
      await _fetch(
        Uri.https('api.github.com', '/repos/$_repo/git/trees/main', {
          'recursive': '1',
        }),
        8 << 20,
      ),
    ) as Map;
    if (tree['truncated'] != false || tree['tree'] is! List) {
      throw const FormatException('Incomplete documentation tree');
    }
    final blobs = <String, String>{
      for (final entry in tree['tree'])
        if (entry['type'] == 'blob' && _publishedDoc(entry['path']))
          entry['path'] as String: entry['sha'] as String,
    };
    if (blobs.isEmpty) throw const FormatException('Empty documentation tree');
    final paths = blobs.keys.toList();
    final course = await _remoteFile('main', 'docs/learn/en.json');
    final docs = <String, String>{};
    for (var i = 0; i < paths.length; i += 4) {
      await Future.wait(
        paths.skip(i).take(4).map((p) async {
          final source = await _remoteFile('main', p);
          final bytes = utf8.encode(source);
          if (sha1.convert([
                ...ascii.encode('blob ${bytes.length}\x00'),
                ...bytes,
              ]).toString() !=
              blobs[p]) {
            throw const FormatException('GitHub document changed during sync');
          }
          docs[p] = source;
        }),
      );
    }
    await sources.importCatalog(course);
    await sources.importDocuments(docs);
  }

  Future<String> _remoteFile(String version, String path) => _fetch(
    Uri.https('raw.githubusercontent.com', '/$_repo/$version/$path'),
    2 << 20,
  );

  static Future<String?> _legacyText(Directory root, String name) async {
    final file = File('${root.path}/$name');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    return file.readAsString();
  }

  static Future<String> _fetch(Uri uri, int limit) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'CicadaX';
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 12));
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      if (response.statusCode != 200) {
        throw HttpException('Public source HTTP ${response.statusCode}');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        if (bytes.length + chunk.length > limit) {
          throw const FormatException('Public source exceeds size limit');
        }
        bytes.add(chunk);
      }
      return utf8.decode(bytes.takeBytes());
    } finally {
      client.close(force: true);
    }
  }
}
