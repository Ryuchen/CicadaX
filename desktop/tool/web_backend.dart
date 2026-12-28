// Loopback-only data bridge for the Flutter development server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cicadax/backend/document_outline.dart';
import 'package:cicadax/backend/duckduckgo_search.dart';
import 'package:cicadax/backend/model_endpoint.dart';
import 'package:cicadax/backend/obsidian_vault.dart';
import 'package:cicadax/backend/search_excerpt.dart';
import 'package:cicadax/backend/study_outline.dart';
import 'package:cicadax/backend/study_vault.dart';
import 'package:cicadax/backend/vault_workspace.dart';
import 'package:crypto/crypto.dart';

const webOrigin = 'http://127.0.0.1:8417';
const bridgeHost = '127.0.0.1:8418';
const studyPayloadLimit = 16 << 20;
final _weekId = RegExp(r'^\d{4}-W(?:0[1-9]|[1-4]\d|5[0-3])$');

Future<String> readBody(
  Stream<List<int>> stream,
  int limit, {
  bool finishRequest = false,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final bytes = BytesBuilder();
  final elapsed = Stopwatch()..start();
  var exceeded = false;
  await for (final chunk in stream.timeout(timeout)) {
    if (elapsed.elapsed > timeout) {
      throw TimeoutException('Reading request body');
    }
    if (exceeded || chunk.length > limit - bytes.length) {
      if (!finishRequest) throw const FormatException('Payload too large');
      // A chunked HTTP upload must finish before this server can send an error.
      // Discard the remainder without keeping any bytes beyond the limit.
      exceeded = true;
    } else {
      bytes.add(chunk);
    }
  }
  if (exceeded) throw const StudySizeLimit();
  return utf8.decode(bytes.takeBytes());
}

Future<Map<String, dynamic>> _requestObject(
  HttpRequest req,
  int limit, {
  bool emptyAllowed = false,
}) async {
  if (req.contentLength > limit) {
    throw const StudySizeLimit();
  }
  final text = await readBody(req, limit, finishRequest: true);
  if (emptyAllowed && text.isEmpty) return {};
  if (req.headers.contentType?.mimeType != 'application/json') {
    throw const FormatException('Expected application/json');
  }
  final value = jsonDecode(text);
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object');
  }
  return value;
}

class IndexedDocument {
  IndexedDocument(this.sha, this.text, this.sections);
  final String sha, text;
  final List<DocSection> sections;
}

class Bridge {
  Bridge(this.workspace);
  final VaultWorkspace workspace;
  final _documents = <String, IndexedDocument>{};

  Future<String> documents(Uri uri) async {
    final notes = await workspace.documents();
    final next = <String, IndexedDocument>{};
    for (final entry in notes.entries) {
      final path = entry.key, text = entry.value, previous = _documents[path];
      if (previous != null && previous.text == text) {
        next[path] = previous;
      } else {
        final bytes = utf8.encode(text);
        final digest = sha1.convert([
          ...ascii.encode('blob ${bytes.length}\x00'),
          ...bytes,
        ]).toString();
        next[path] = IndexedDocument(
          digest,
          text,
          documentSections(path, text),
        );
      }
    }
    _documents
      ..clear()
      ..addAll(next);
    switch (uri.path) {
      case '/document':
        final doc = next[uri.queryParameters['path']];
        if (doc == null) throw const FormatException('Unknown document');
        return jsonEncode({'sha': doc.sha, 'text': doc.text});
      case '/doc-search':
        final term = (uri.queryParameters['q'] ?? '').trim().toLowerCase();
        if (term.isEmpty || term.length > 512) return '[]';
        final previews = uri.queryParameters['preview'] == '1';
        final terms = previews ? searchTerms(term) : null;
        return jsonEncode([
          ...next.entries
              .expand(
                (entry) => entry.value.sections
                    .where(
                      (section) =>
                          section.title.toLowerCase().contains(term) ||
                          section.text.toLowerCase().contains(term),
                    )
                    .map((section) {
                      final id = 'doc/${entry.key}/${section.key}';
                      return previews
                          ? {
                              'id': id,
                              'excerpt': searchExcerpt(
                                section.text,
                                term,
                                terms,
                              ),
                            }
                          : id;
                    }),
              )
              .take(30),
        ]);
      default:
        return jsonEncode({
          for (final entry in next.entries)
            entry.key: {
              'sha': entry.value.sha,
              if (uri.path == '/docs')
                'text': entry.value.text
              else
                'sections': [
                  for (final section in entry.value.sections) section.outline,
                ],
            },
        });
    }
  }

  Future<String> studyIndex() async {
    await workspace.notes.refresh();
    final notes = workspace.notes.files.values.toList()
      ..sort((a, b) {
        final order = a.path.compareTo(b.path);
        return order == 0 ? a.startLine.compareTo(b.startLine) : order;
      });
    return jsonEncode([for (final note in notes) note.toJson()]);
  }

  Future<String> studyFile(Uri uri) async {
    final query = uri.queryParameters;
    final path = query['path'], library = query['library'];
    if (path == null || library == null) {
      throw const FormatException('Unknown study file');
    }
    final note =
        workspace.notes.files[query['root'] ?? studyFileRoot(library, path)];
    if (note == null || note.library != library || note.path != path) {
      throw const FormatException('Unknown study file');
    }
    try {
      await workspace.notes.hydrate(note);
    } on FormatException {
      throw const VaultConflict();
    }
    return jsonEncode({
      'revision': note.revision,
      'text': note.lines!.join('\n'),
    });
  }

  Future<void> handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.headers.value('host') != bridgeHost ||
          req.headers.value('origin') != webOrigin) {
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      res.headers.set('Access-Control-Allow-Origin', webOrigin);
      res.headers.set('Cache-Control', 'no-store');
      res.headers.set('Vary', 'Origin');
      if (req.method == 'OPTIONS') {
        res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
        res.headers.set(
          'Access-Control-Allow-Headers',
          'Content-Type, X-CicadaX, $vaultHeader',
        );
        res.statusCode = HttpStatus.noContent;
        return;
      }
      if (req.headers.value('X-CicadaX') != 'workspace') {
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      res.headers.contentType = ContentType.json;
      final bound = req.headers.value(vaultHeader);
      if (bound != null && bound != workspace.learning.vaultId) {
        res.statusCode = HttpStatus.preconditionFailed;
        res.write(jsonEncode({'error': 'vault_changed'}));
        return;
      }
      if (req.method == 'POST' && req.uri.path == '/model') {
        await model(req);
        return;
      }
      if (req.method != 'GET' && req.method != 'POST') {
        res.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      final query = req.uri.queryParameters;
      final online = query['online'] == 'true';
      final week = query['week'] ?? '';
      // Requests share one initialization. Binding and web research can start
      // while the vault imports local sources.
      if (!(req.method == 'GET' && req.uri.path == '/web-search')) {
        await workspace.initialize();
      }
      switch ((req.method, req.uri.path)) {
        case ('GET', '/catalog'):
          res.write(await workspace.catalog());
        case ('GET', '/docs' || '/document' || '/doc-index' || '/doc-search'):
          res.write(await documents(req.uri));
        case ('GET', '/study-canvases'):
          res.write(await studyIndex());
        case ('GET', '/study-file'):
          res.write(await studyFile(req.uri));
        case ('GET', '/study-search'):
          final board = query['board'], term = query['q'] ?? '';
          if (board == null || !board.startsWith('personal/')) {
            throw const FormatException('Invalid study board');
          }
          try {
            res.write(jsonEncode(await workspace.notes.search(board, term)));
          } on FormatException {
            throw const VaultConflict();
          }
        case ('GET', '/web-search'):
          res.write(jsonEncode(await searchDuckDuckGo(query['q'] ?? '')));
        case ('GET', '/weeks'):
          res.write(jsonEncode(await workspace.weeks(online: online)));
        case ('GET', '/case-excerpt'):
          if (!_weekId.hasMatch(week)) {
            throw const FormatException('Invalid week');
          }
          res.write(
            jsonEncode(
              await workspace.excerpt(
                week: week,
                stamp: query['stamp'] ?? '',
                method: query['method'] ?? '',
                paper: query['paper'] ?? '',
              ),
            ),
          );
        case ('GET', '/report'):
          if (!_weekId.hasMatch(week)) {
            throw const FormatException('Invalid week');
          }
          res.write(await workspace.report(week, online: online));
        case ('GET', '/vault/study'):
          res.write(jsonEncode(await workspace.learning.load()));
        case ('POST', '/vault/study' || '/vault/study/journal'):
          final body = await _requestObject(req, studyPayloadLimit);
          final revision = body['revision'], study = body['study'];
          if (revision is! String ||
              revision.isEmpty ||
              revision.length > 128 ||
              study is! Map<String, dynamic>) {
            throw const FormatException('Invalid study snapshot');
          }
          if (req.uri.path.endsWith('/journal') !=
              study.containsKey('journal')) {
            throw const FormatException('Incompatible study client');
          }
          res.write(jsonEncode(await workspace.learning.save(study, revision)));
        case ('POST', '/vault/migrate'):
          final body = await _requestObject(req, studyPayloadLimit);
          final study = body['study'];
          if (body['source'] != 'browser' || study is! Map<String, dynamic>) {
            throw const FormatException('Invalid browser migration');
          }
          res.write(
            jsonEncode(await workspace.learning.migrate(study, 'browser')),
          );
        case ('GET', '/vault/info'):
          final name = workspace.files.root.uri.pathSegments.lastWhere(
            (segment) => segment.isNotEmpty,
          );
          res.write(jsonEncode({'name': name}));
        case ('GET', '/vault/note'):
          final node = query['node'];
          final target = await workspace.noteUri(
            node == null || node.isEmpty ? null : node,
          );
          res.write(jsonEncode({'uri': target?.toString()}));
        case ('POST', '/vault/sync'):
          await _requestObject(req, 1024, emptyAllowed: true);
          await workspace.syncSources();
          res.write(jsonEncode({'ok': true}));
        default:
          res.statusCode = HttpStatus.notFound;
      }
    } on VaultConflict catch (error) {
      res.statusCode = HttpStatus.conflict;
      res.write(jsonEncode({'error': 'vault_conflict', 'file': ?error.file}));
    } on StudySizeLimit {
      res.statusCode = HttpStatus.requestEntityTooLarge;
      res.write(jsonEncode({'error': 'size_limit'}));
    } on InvalidStudyFile catch (error) {
      res.statusCode = HttpStatus.badRequest;
      res.write(
        jsonEncode({'error': 'invalid_study_file', 'file': error.file}),
      );
    } on FormatException {
      res.statusCode = HttpStatus.badRequest;
      res.write(jsonEncode({'error': 'invalid_request'}));
    } catch (_) {
      res.statusCode = HttpStatus.badGateway;
      res.write(jsonEncode({'error': 'vault_unavailable'}));
    } finally {
      await res.close();
    }
  }
}

Future<void> main() async {
  final desktop = File.fromUri(Platform.script).parent.parent;
  final home = Platform.environment['HOME'];
  final configured = Platform.environment['CICADAX_OBSIDIAN_VAULT']?.trim();
  if ((configured == null || configured.isEmpty) && home == null) {
    throw StateError(
      'Set CICADAX_OBSIDIAN_VAULT to the local vault directory.',
    );
  }
  final vault = Directory(
    configured == null || configured.isEmpty
        ? '$home/Documents/禅知 CicadaX'
        : configured,
  );
  final legacyApp = home == null
      ? null
      : Directory(
          '$home/Library/Containers/io.github.ryuchen.cicadax/Data/Library/Application Support/CicadaX',
        );
  var oldPath = Platform.environment['CICADAX_STUDY_DIR']?.trim();
  if (oldPath == null || oldPath.isEmpty) {
    final config = File('${desktop.path}/.cicadax-study-dir');
    if (await config.exists()) oldPath = (await config.readAsString()).trim();
  }
  final oldStudy = oldPath == null || oldPath.isEmpty
      ? null
      : Directory(oldPath);
  final workspace = VaultWorkspace(
    VaultFiles(vault),
    repository: desktop.parent,
    legacyApp: legacyApp,
    weeklyCaches: [
      Directory('${desktop.path}/.dart_tool/cicadax-weekly'),
      if (legacyApp != null) Directory('${legacyApp.path}/weekly-research'),
    ],
    legacyStudy: oldStudy != null && await oldStudy.exists() ? oldStudy : null,
  );
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8418);
  final ready = workspace.initialize();
  unawaited(
    ready.catchError((Object _) {
      stderr.writeln('CicadaX could not initialize the Obsidian vault.');
    }),
  );
  final bridge = Bridge(workspace);
  server.listen(bridge.handle);
  stdout.writeln('CicadaX data service on $bridgeHost');
}

Future<void> model(HttpRequest req) async {
  final data = jsonDecode(await readBody(req, 64 << 10)) as Map;
  final uri = Uri.parse(data['base'] as String), op = data['operation'];
  if (!validModelEndpoint(uri) ||
      !['models', 'chat/completions'].contains(op)) {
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
    // Some providers flush headers before inference. Share one deadline across both phases.
    final timeout = modelTimeout(uri, listing: op == 'models');
    final elapsed = Stopwatch()..start();
    final answer = await upstream.close().timeout(timeout);
    req.response.statusCode = answer.statusCode;
    if (answer.statusCode == 200) {
      final remaining = timeout - elapsed.elapsed;
      final body = await readBody(
        answer,
        2 << 20,
        timeout: remaining,
      ).timeout(remaining);
      req.response.write(body);
    }
  } on TimeoutException {
    req.response.statusCode = HttpStatus.gatewayTimeout;
    req.response.write(jsonEncode({'error': 'model_timeout'}));
  } finally {
    client.close(force: true);
  }
}
