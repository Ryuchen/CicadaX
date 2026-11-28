// Loopback-only data bridge for the Flutter development server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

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
    await cache.create(recursive: true);
    final tmp = await cache.createTemp('incoming-');
    try {
      await (await File('${tmp.path}/data').writeAsString(text))
          .rename('${cache.path}/$name');
    } finally {
      await tmp.delete(recursive: true);
    }
    return text;
  } finally {
    client.close(force: true);
  }
}

Future<String> documents() async {
  final result = await Process.run('git', [
    'ls-files',
    '-z',
    '--',
    'docs',
  ], workingDirectory: repo.path);
  if (result.exitCode != 0) {
    throw const FileSystemException('Cannot read repository');
  }
  final docs = <String, Object>{};
  for (final path
      in (result.stdout as String)
          .split('\x00')
          .where((p) => p.endsWith('.md'))) {
    final f = File('${repo.path}/$path');
    if (await FileSystemEntity.type(f.path, followLinks: false) !=
        FileSystemEntityType.file) {
      continue;
    }
    final bytes = await f.readAsBytes();
    docs[path] = {
      'sha': sha1.convert([
        ...ascii.encode('blob ${bytes.length}\x00'),
        ...bytes,
      ]).toString(),
      'text': utf8.decode(bytes),
    };
  }
  return jsonEncode(docs);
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
        res.write(await documents());
      case '/weeks':
        res.write(await weekly(null, online));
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
