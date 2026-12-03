// Loopback-only data bridge for the Flutter development server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:cicadax/backend/document_outline.dart';
import 'package:cicadax/backend/search_excerpt.dart';
import 'package:cicadax/backend/duckduckgo_search.dart';
import 'package:cicadax/backend/study_outline.dart';

import 'package:cicadax/backend/paper_excerpt.dart';

const webOrigin = 'http://127.0.0.1:8417';
const archive = 'https://raw.githubusercontent.com/wiki/Ryuchen/CicadaX';
final weekId = RegExp(r'^\d{4}-W(?:0[1-9]|[1-4]\d|5[0-3])$');
final desktop = File.fromUri(Platform.script).parent.parent;
final repo = desktop.parent;
final cache = Directory('${desktop.path}/.dart_tool/cicadax-weekly');
final installed = Directory(
  '${Platform.environment['HOME']}/Library/Containers/io.github.ryuchen.cicadax/Data/Library/Application Support/CicadaX/weekly-research',
);

Future<String> readBody(Stream<List<int>> stream, int limit) async {
  final bytes = <int>[];
  await for (final chunk in stream.timeout(const Duration(seconds: 30))) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('Payload too large');
    }
    bytes.addAll(chunk);
  }
  return utf8.decode(bytes);
}

Future<String> cached(String name) async {
  for (final dir in [cache, installed]) {
    try {
      return await File('${dir.path}/$name').readAsString();
    } on FileSystemException {
      continue;
    }
  }
  throw const HttpException('No cached archive');
}

Future<String> weekly(String? week, bool online) async {
  if (week != null && !weekId.hasMatch(week)) {
    throw const FormatException('Invalid week');
  }
  final name = week == null ? 'weeks.json' : '$week.json';
  if (!online) return cached(name);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final url = week == null
        ? '$archive/AgentHarm-Weekly.md'
        : '$archive/weekly-data/AgentHarm-Weekly-$week.json';
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close().timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      throw HttpException('Archive HTTP ${res.statusCode}');
    }
    var text = await readBody(res, 12 << 20);
    if (week == null) {
      final list =
          RegExp(
                r'\[(\d{4}-W\d\d)\]\(https://github\.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly-\1\)',
              )
              .allMatches(text)
              .map((m) => m[1]!)
              .where(weekId.hasMatch)
              .toSet()
              .toList()
            ..sort((a, b) => b.compareTo(a));
      if (list.isEmpty) throw const FormatException('Empty index');
      text = jsonEncode(list);
    } else if (jsonDecode(text)['schema_version'] != 2) {
      throw const FormatException('Unknown archive');
    }
    await writeCache(name, text);
    return text;
  } finally {
    client.close(force: true);
  }
}

Future<void> writeCache(String name, String text) async {
  await cache.create(recursive: true);
  final tmp = await cache.createTemp('incoming-');
  try {
    await (await File('${tmp.path}/data').writeAsString(text))
        .rename('${cache.path}/$name');
  } finally {
    await tmp.delete(recursive: true);
  }
}

Future<String?> caseExcerpt(Map<String, String> query) async {
  final week = query['week'] ?? '';
  final report = jsonDecode(await weekly(week, false));
  if (report['generated_at'] != query['stamp']) return null;
  final paper = query['paper'] ?? '';
  final record = report['skills']?[query['method']]?['evidence']?[paper];
  if (record == null) return null;
  final digest = record['passage_sha256'];
  if (digest is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
    return null;
  }
  final signal = record['signal'] as String;
  final file = quoteCacheName(digest, signal);
  try {
    return await cached(file);
  } on HttpException {
    // Older reports store a paragraph fingerprint and the matching phrase.
  }
  final uri = Uri.parse(paperUrl(record['source'], paper)).removeFragment();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return null;
    final quote = verifiedPaperExcerpt(
      await readBody(response, 12 << 20),
      record['paragraph'],
      digest,
      signal,
    );
    if (quote != null) await writeCache(file, quote);
    return quote;
  } finally {
    client.close(force: true);
  }
}

class IndexedDocument {
  IndexedDocument(this.stat, this.sha, this.text, this.sections);
  final FileStat stat;
  final String sha, text;
  final List<DocSection> sections;
}

final library = <String, IndexedDocument>{};
Future<void>? indexing;
Future<void> indexDocuments() =>
    indexing ??= refreshDocuments().whenComplete(() => indexing = null);
Future<void> refreshDocuments() async {
  final result = await Process.run('git', [
    'ls-files',
    '-z',
    '--',
    '*.md',
  ], workingDirectory: repo.path);
  if (result.exitCode != 0) {
    throw const FileSystemException('Cannot read repository');
  }
  final next = <String, IndexedDocument>{};
  final tracked = (result.stdout as String)
      .split('\x00')
      .where((p) => p.endsWith('.md'))
      .toSet();
  final queue = tracked
      .where(
        (p) =>
            p == 'README.md' ||
            p == 'desktop/README.md' ||
            p.startsWith('docs/') ||
            p.startsWith('desktop/docs/'),
      )
      .toList();
  final seen = queue.toSet();
  for (var i = 0; i < queue.length; i++) {
    final path = queue[i];
    final file = File('${repo.path}/$path');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      continue;
    }
    final stat = await file.stat(), old = library[path];
    if (old != null &&
        old.stat.modified == stat.modified &&
        old.stat.size == stat.size) {
      next[path] = old;
    } else {
      final bytes = await file.readAsBytes(), text = utf8.decode(bytes);
      final sha = sha1.convert([
        ...ascii.encode('blob ${bytes.length}\x00'),
        ...bytes,
      ]).toString();
      next[path] = IndexedDocument(
        stat,
        sha,
        text,
        documentSections(path, text),
      );
    }
    final base = Uri(path: '/$path');
    for (final section in next[path]!.sections) {
      for (final href in section.links.keys) {
        final url = base.resolve(href);
        if (url.hasScheme || url.hasAuthority) continue;
        final target = url.pathSegments
            .join('/')
            .replaceFirst(RegExp(r'/$'), '');
        final file = tracked.contains(target) ? target : '$target/README.md';
        if (tracked.contains(file) && seen.add(file)) queue.add(file);
      }
    }
  }
  library
    ..clear()
    ..addAll(next);
}

final personalFiles = <String, ({File file, StudyOutline outline})>{};

Future<String> studyIndex() async {
  var path = Platform.environment['CICADAX_STUDY_DIR']?.trim();
  final config = File('${desktop.path}/.cicadax-study-dir');
  if ((path == null || path.isEmpty) && await config.exists()) {
    path = (await config.readAsString()).trim();
  }
  if (path == null || path.isEmpty) {
    personalFiles.clear();
    return '[]';
  }
  final base = await Directory(path).resolveSymbolicLinks(),
      library = studyDigest(base).substring(0, 20);
  final rulesFile = File('$base/.cicadax-canvases.json');
  final rules = <String, Set<String>>{};
  if (await rulesFile.exists()) {
    final config =
        jsonDecode(await rulesFile.readAsString()) as Map<String, dynamic>;
    for (final entry in config.entries) {
      rules[entry.key] = Set<String>.from(entry.value as List);
    }
  }
  final next = <String, ({File file, StudyOutline outline})>{};
  Future<void> visit(Directory dir) async {
    await for (final entry in dir.list(followLinks: false)) {
      final relative = entry.path.substring(base.length + 1);
      if (relative.split('/').last.startsWith('.')) continue;
      if (entry is Directory) {
        await visit(entry);
      } else if (entry is File && relative.toLowerCase().endsWith('.md')) {
        final titles = rules[relative];
        if (titles?.isEmpty == true ||
            await entry.resolveSymbolicLinks() != entry.path) {
          continue;
        }
        final outline = outlineStudy(
          library,
          relative,
          await entry.readAsString(),
        );
        for (final board
            in titles == null ? [outline] : outline.sections(titles)) {
          next[board.root] = (file: entry, outline: board);
        }
      }
    }
  }

  await visit(Directory(base));
  personalFiles
    ..clear()
    ..addAll(next);
  return jsonEncode([
    for (final item
        in next.values.toList()..sort((a, b) {
          final pathOrder = a.outline.path.compareTo(b.outline.path);
          return pathOrder == 0
              ? a.outline.startLine.compareTo(b.outline.startLine)
              : pathOrder;
        }))
      item.outline.toJson(),
  ]);
}

Future<String> studyFile(Uri uri) async {
  final path = uri.queryParameters['path'],
      library = uri.queryParameters['library'];
  if (path == null || library == null) {
    throw const FormatException('Unknown study file');
  }
  final item =
      personalFiles[uri.queryParameters['root'] ??
          studyFileRoot(library, path)];
  if (item == null ||
      item.outline.library != library ||
      item.outline.path != path ||
      await item.file.resolveSymbolicLinks() != item.file.path) {
    throw const FormatException('Unknown study file');
  }
  final text = await item.file.readAsString();
  final doc = item.outline;
  if (studyDigest(text) != doc.revision) {
    throw const FormatException('Study index is stale');
  }
  final body = doc.root == doc.fileRoot
      ? text
      : '${const LineSplitter().convert(text).sublist(doc.startLine, doc.endLine).join('\n')}\n';
  return jsonEncode({'revision': doc.revision, 'text': body});
}

Future<String> documents(Uri uri) async {
  if (library.isEmpty || uri.path == '/doc-index' || uri.path == '/docs') {
    await indexDocuments();
  }
  switch (uri.path) {
    case '/document':
      final d = library[uri.queryParameters['path']];
      if (d == null) throw const FormatException('Unknown document');
      return jsonEncode({'sha': d.sha, 'text': d.text});
    case '/doc-search':
      final term = (uri.queryParameters['q'] ?? '').trim().toLowerCase();
      if (term.isEmpty || term.length > 512) return '[]';
      final previews = uri.queryParameters['preview'] == '1';
      final terms = previews ? searchTerms(term) : null;
      return jsonEncode(
        library.entries
            .expand(
              (e) => e.value.sections
                  .where(
                    (s) =>
                        s.title.toLowerCase().contains(term) ||
                        s.text.toLowerCase().contains(term),
                  )
                  .map((s) {
                    final id = 'doc/${e.key}/${s.key}';
                    return previews
                        ? {
                            'id': id,
                            'excerpt': searchExcerpt(s.text, term, terms),
                          }
                        : id;
                  }),
            )
            .take(30)
            .toList(),
      );
    default:
      return jsonEncode({
        for (final e in library.entries)
          e.key: {
            'sha': e.value.sha,
            if (uri.path == '/docs')
              'text': e.value.text
            else
              'sections': [for (final s in e.value.sections) s.outline],
          },
      });
  }
}

Future<void> model(HttpRequest req) async {
  final data = jsonDecode(await readBody(req, 64 << 10)) as Map;
  final uri = Uri.parse(data['base'] as String), op = data['operation'];
  if (!uri.hasAuthority ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !['models', 'chat/completions'].contains(op) ||
      !(uri.scheme == 'https' ||
          (uri.scheme == 'http' &&
              ['localhost', '127.0.0.1', '::1'].contains(uri.host)))) {
    throw const FormatException('Invalid endpoint');
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final upstream = await client.openUrl(
      op == 'models' ? 'GET' : 'POST',
      uri.replace(path: '${uri.path.replaceFirst(RegExp(r'/+$'), '')}/$op'),
    );
    upstream.followRedirects = false;
    if (data['key'] case final String key when key.isNotEmpty) {
      if (key.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
        throw const FormatException('Invalid credential');
      }
      upstream.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
    }
    if (op != 'models') {
      upstream.headers.contentType = ContentType.json;
      upstream.add(utf8.encode(jsonEncode(data['body'])));
    }
    final answer = await upstream.close().timeout(const Duration(seconds: 75));
    req.response.statusCode = answer.statusCode;
    if (answer.statusCode == 200) {
      req.response.write(await readBody(answer, 2 << 20));
    }
  } finally {
    client.close(force: true);
  }
}

Future<void> handle(HttpRequest req) async {
  final res = req.response;
  try {
    final origin = req.headers.value('origin');
    if (req.headers.value('host') != '127.0.0.1:8418' || origin != webOrigin) {
      res.statusCode = 403;
      return;
    }
    res.headers.set('Access-Control-Allow-Origin', webOrigin);
    res.headers.set('Cache-Control', 'no-store');
    res.headers.set('Vary', 'Origin');
    if (req.method == 'OPTIONS') {
      res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
      res.headers.set(
        'Access-Control-Allow-Headers',
        'Content-Type, X-CicadaX',
      );
      res.statusCode = 204;
      return;
    }
    if (req.headers.value('X-CicadaX') != 'workspace') {
      res.statusCode = 403;
      return;
    }
    res.headers.contentType = ContentType.json;
    if (req.method == 'POST' && req.uri.path == '/model') {
      await model(req);
      return;
    }
    if (req.method != 'GET') {
      res.statusCode = 405;
      return;
    }
    final online = req.uri.queryParameters['online'] == 'true';
    switch (req.uri.path) {
      case '/catalog':
        res.write(await File('${repo.path}/docs/learn/en.json').readAsString());
      case '/docs':
      case '/doc-index':
      case '/document':
      case '/doc-search':
        res.write(await documents(req.uri));
      case '/study-canvases':
        res.write(await studyIndex());
      case '/study-file':
        res.write(await studyFile(req.uri));
      case '/web-search':
        res.write(
          jsonEncode(
            await searchDuckDuckGo(req.uri.queryParameters['q'] ?? ''),
          ),
        );
      case '/weeks':
        res.write(await weekly(null, online));
      case '/case-excerpt':
        res.write(jsonEncode(await caseExcerpt(req.uri.queryParameters)));
      case '/report':
        res.write(await weekly(req.uri.queryParameters['week'] ?? '', online));
      default:
        res.statusCode = 404;
    }
  } on FormatException {
    res.statusCode = 400;
  } catch (_) {
    res.statusCode = 502;
  } finally {
    await res.close();
  }
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8418);
  stdout.writeln('CicadaX data service on 127.0.0.1:8418');
  server.listen(handle);
}
