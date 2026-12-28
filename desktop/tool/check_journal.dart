import 'dart:convert';
import 'dart:io';

import 'package:cicadax/backend/model_endpoint.dart';
import 'package:cicadax/backend/obsidian_vault.dart';
import 'package:cicadax/backend/passage.dart';
import 'package:cicadax/backend/research_journal.dart';
import 'package:cicadax/backend/study_vault.dart';
import 'package:cicadax/backend/vault_workspace.dart';

import 'web_backend.dart' as web;

void check(bool ok, String step) {
  if (!ok) throw StateError(step);
}

ResearchJournal sample(int count) {
  final now = DateTime.utc(2026, 12, 27);
  final questions = <String, Inquiry>{};
  final revisions = <String, ClaimRevision>{};
  final attempts = <String, PracticeAttempt>{};
  for (var i = 1; i <= count; i++) {
    questions['q$i'] = Inquiry(
      id: 'q$i',
      title: 'Which report version $i?',
      updated: now,
      lesson: 'boundary',
    );
    revisions['r$i'] = ClaimRevision(
      id: 'r$i',
      claim: 'r$i',
      question: 'q$i',
      created: now,
      text: 'Missing a matching receipt $i',
      sources: [
        ClaimSource(
          Passage('Report $i', "Request $i · ${'word ' * 80}"),
          use: EvidenceUse.supports,
        ),
      ],
    );
    attempts['a$i'] = PracticeAttempt(
      id: 'a$i',
      lesson: 'boundary',
      scenario: 'read',
      question: 'q$i',
      version: 1,
      prompt: 'What happened?',
      rubric: const ['Action', 'Receipt', 'Scope'],
      first: 'Check the receipt',
      hinted: false,
      created: now,
    );
  }
  return ResearchJournal(
    questions: questions,
    revisions: revisions,
    attempts: attempts,
  );
}

Future<void> probe(Directory root, int count) async {
  final files = VaultFiles(Directory('${root.path}/$count'));
  await files.initialize();
  await files.writeText('.cicadax/import-v1', '1\n');
  final workspace = VaultWorkspace(files);
  await workspace.initialize();
  final vault = workspace.learning;
  final empty = await vault.load();
  final initial = sample(count);
  await vault.save({
    ...empty['study'] as Json,
    'journal': initial.toJson(),
  }, empty['revision']);
  final watch = Stopwatch()..start();
  final loaded = await VaultWorkspace(files).learning.load();
  final read = watch.elapsedMilliseconds;
  watch.reset();
  final note = await vault.notePath('claim/r$count');
  check(note?.contains('/Claims/') == true, 'locate $count');
  final locate = watch.elapsedMilliseconds;
  final next = initial.update(
    inquiry: initial.questions['q1']!.edit(gap: 'operation ID'),
  );
  final submitted = {
    'revision': loaded['revision'],
    'study': {...loaded['study'] as Json, 'journal': next.toJson()},
  };
  final bytes = utf8.encode(jsonEncode(submitted)).length;
  watch.reset();
  final saved = await vault.save(
    submitted['study'] as Json,
    submitted['revision'] as String,
  );
  final save = watch.elapsedMilliseconds;
  check(
    saved['study']['journal']['questions']['q1']['gap'] == 'operation ID',
    'write',
  );
  stdout.writeln(
    jsonEncode({
      'records': 3 * count,
      'loadMs': read,
      'locateMs': locate,
      'saveMs': save,
      'bodyBytes': bytes,
      'processPeakBytes': ProcessInfo.maxRss,
    }),
  );
  if (count == 100) await checkBridge(workspace, saved);
}

Future<void> checkBridge(VaultWorkspace workspace, Json current) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final client = HttpClient();
  server.listen(web.Bridge(workspace).handle);
  Future<void> request(
    int expected, {
    String path = '/vault/study',
    String origin = web.webOrigin,
    String host = web.bridgeHost,
    String? marker = 'workspace',
    String? vaultId,
    Object? body,
    String? affectedFile,
    String? expectedBody,
  }) async {
    final r = await client.openUrl(
      body == null ? 'GET' : 'POST',
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    r.headers.set('Host', host);
    r.headers.set('Origin', origin);
    if (marker != null) r.headers.set('X-CicadaX', marker);
    if (vaultId != null) r.headers.set(vaultHeader, vaultId);
    if (body != null) {
      r.headers.contentType = ContentType.json;
      if (body is String) {
        r.headers.chunkedTransferEncoding = true;
        r.write(body);
      } else {
        r.add(utf8.encode(jsonEncode(body)));
      }
    }
    final res = await r.close();
    final text = await utf8.decoder.bind(res).join();
    if (affectedFile != null) {
      final error = jsonDecode(text) as Json;
      check(
        error.length == 2 &&
            error['file'] == affectedFile &&
            error['error'] == 'invalid_study_file',
        'only the expected relative path and error code',
      );
    }
    check(
      res.statusCode == expected,
      '$path expected $expected got ${res.statusCode}',
    );
    if (expectedBody != null) check(text.trim() == expectedBody, '$path body');
  }

  const path = '/vault/study/journal';
  try {
    await request(200);
    await request(403, origin: 'http://localhost:8417');
    await request(403, host: 'localhost:8418');
    await request(403, marker: null);
    await request(200, vaultId: revisionVault(current['revision']));
    await request(412, vaultId: 'different-vault');
    await request(412, path: path, body: current, vaultId: 'different-vault');
    await request(
      412,
      path: '/vault/sync',
      body: {},
      vaultId: 'different-vault',
    );
    final older = {
      ...current,
      'study': {...current['study'] as Json}..remove('journal'),
    };
    await request(409, body: older);
    await request(400, body: older, path: path);
    await request(400, body: current);
    await request(413, path: path, body: ' ' * (web.studyPayloadLimit + 1));
    await request(200, path: path, body: current);
    final after = await workspace.learning.load();
    check(
      after['revision'] == current['revision'],
      'rejected requests wrote to disk',
    );
    final note = (await workspace.learning.notePath('claim/r1'))!;
    final original = (await workspace.files.readText(note))!;
    await workspace.files.writeText(
      note,
      original.replaceFirst('\nMissing a matching receipt 1\n', '\n\n'),
    );
    await request(400, affectedFile: note);
    await workspace.files.writeText(note, original);
    await request(200);
    if (Platform.environment['CICADAX_CHECK_SLOW_MODEL'] == '1') {
      check(
        modelTimeout(
              Uri.parse('https://provider.example/v1'),
              listing: false,
            ).inSeconds ==
            75,
        'remote deadline',
      );
      final model = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      model.listen((req) async {
        await req.drain<void>();
        final seconds = int.parse(req.uri.pathSegments.first);
        req.response.bufferOutput = false;
        req.response.write(' ');
        await req.response.flush();
        await Future<void>.delayed(Duration(seconds: seconds));
        req.response.write('{"ready":true}');
        await req.response.close();
      });
      try {
        await Future.wait([
          for (final delay in [32, 77, 156, 182])
            request(
              delay < 180 ? 200 : 504,
              path: '/model',
              body: {
                'base': 'http://127.0.0.1:${model.port}/$delay',
                'operation': 'chat/completions',
                'body': {'stream': false},
              },
              expectedBody: delay < 180
                  ? '{"ready":true}'
                  : '{"error":"model_timeout"}',
            ),
        ]);
        stdout.writeln(
          'Early headers, 32/77/156 s local replies, 180 s local timeout and 75 s remote deadline passed',
        );
      } finally {
        await model.close(force: true);
      }
    }
    stdout.writeln(
      'Loopback, vault switch, old client, oversized body, file diagnostics and identical retry passed',
    );
  } finally {
    client.close(force: true);
    await server.close(force: true);
  }
}

Future<void> main() async {
  final root = await Directory.systemTemp.createTemp('cicadax-journal-check-');
  try {
    for (final count in [10, 100]) {
      await probe(root, count);
    }
  } finally {
    await root.delete(recursive: true);
  }
}
