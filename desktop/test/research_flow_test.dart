import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cicadax/backend/curriculum.dart';
import 'package:cicadax/backend/model_api.dart';
import 'package:cicadax/backend/obsidian_vault.dart';
import 'package:cicadax/backend/vault_learning.dart';
import 'package:cicadax/backend/weekly_research.dart';
import 'package:cicadax/backend/workbench.dart';
import 'package:cicadax/knowledge_graph.dart';
import 'package:cicadax/language.dart';
import 'package:cicadax/practice.dart';
import 'package:cicadax/source_review.dart';
import 'package:cicadax/study_controller.dart';
import 'package:flutter/services.dart' show MethodCall;
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

class _Loopback extends HttpOverrides {}

WeeklyReport report(String week, String id, String body) {
  final note = <String, dynamic>{
    'source': 'https://arxiv.org/abs/$id',
    'excerpt': body,
    'section': 'Abstract',
    'paragraph': 0,
    'role': 'method',
  };
  return WeeklyReport(week, {
    'schema_version': 2,
    'generated_at': '2026-12-01T00:00:00Z',
    'papers': {
      id: {
        'title': 'A shared heading',
        'url': note['source'],
        'core': {'method': note},
      },
    },
    'skills': <String, dynamic>{},
    'cases': [],
    'knowledge_topics': {
      'Security for AI': {
        'Access control': {
          'question': 'Where is the receipt?',
          'evidence': {id: note},
        },
      },
    },
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late StudyStore store;
  late StudyController session;
  late KnowledgeIndex index;
  late Lesson lesson;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cicadax-flow-');
    addTearDown(() => dir.delete(recursive: true));
    final files = VaultFiles(dir);
    await files.initialize();
    store = StudyStore(dir, VaultLearning(files));
    await store.load();
    session = StudyController(store, LocalTutor());
    index = session.engine.knowledge;
    index.courses = Curriculum.parse(
      await File('../docs/learn/en.json').readAsString(),
    );
    index.rebuild();
    lesson = index.courses.firstWhere((l) => l.id == 'boundary');
  });
  test(
    'agent without a selection cannot include a matching private clipping',
    () async {
      final clip = EvidenceStudy('wiki|web|local', 'Private notes', const [
        Passage('Visitor record', 'Zirconsearch alpha'),
      ]);
      index.saved[clip.id] = clip;
      index.rebuild();
      final blank = Lesson.evidence(
        EvidenceStudy('wiki|workspace', 'Workspace', []),
      );
      expect(index.search('Zirconsearch').first.lesson.id, clip.id);
      expect(session.prepare(blank, 'Zirconsearch').sources, isEmpty);
      expect(session.prepare(lesson, 'Zirconsearch').sources, isEmpty);
      expect(
        session
            .prepare(blank, 'Zirconsearch', focus: clip.passages.single)
            .sources
            .single
            .text,
        'Zirconsearch alpha',
      );
      await session.ask(blank, 'Zirconsearch', agentMode: true);
      expect(
        session.graph(blank.id).turns.values.single.reply.passages.single.text,
        'Zirconsearch alpha',
      );
    },
  );
  test(
    'only the same course and unique passage can resolve a saved excerpt',
    () {
      final p = lesson.sections.last;
      final s = ClaimSource(
        p,
        lesson: lesson.id,
        node: 'lesson/boundary/passage/${lesson.sections.length - 1}',
      ).describe(EvidenceUse.supports, 'why', p.text.substring(0, 15));
      SourceReview check() => SourceReview.check(s, index, store, null);
      expect(check().status, SourceStatus.same);
      lesson.sections.insert(0, const Passage('Intro', 'new text'));
      expect(check().status, SourceStatus.moved);
      lesson.sections.last = Passage(p.title, '${p.text} New text');
      expect(check().status, SourceStatus.changed);
      expect(s.passage.text, p.text.substring(0, 15));
      lesson.sections.add(p);
      expect(check().status, SourceStatus.unavailable);
      index.courses.remove(lesson);
      expect(check().needsReview, isFalse);
    },
  );
  test('a new weekly version links only to the same paper and topic, snooze is per change', () {
    const oldId = '2611.12345v1';
    final older = report('2026-W47', oldId, 'old');
    final other = report(
      '2026-W48',
      '2611.54321v3',
      'same paper title, different identity',
    );
    final newer = report('2026-W49', '2611.12345v2', 'new');
    final reports = [older, other];
    for (final r in reports) {
      r.indexPapers(index);
    }
    KnowledgeGraph graph() =>
        KnowledgeGraph(index, store, reports.map((r) => r.week), reports, {});
    const node = 'week/2026-W47/Security for AI/Access control/$oldId';
    final original = graph().nodes[node]!;
    final saved = ClaimSource(
      original.focus!,
      lesson: original.lesson!.id,
      node: node,
    );
    final paper = index.archives[older.week]!.papers.single;
    final whole = ClaimSource(paper.passages.first, lesson: paper.id);
    SourceReview check(ClaimSource s) =>
        SourceReview.check(s, index, store, graph());
    expect(check(saved).status, SourceStatus.same);
    expect(check(whole).status, SourceStatus.same);
    reports.add(newer);
    newer.indexPapers(index);
    expect(check(saved).status, SourceStatus.version);
    expect(check(saved).current?.passage.text, 'new');
    expect(check(whole).status, SourceStatus.version);
    final now = DateTime(2026, 12, 31, 23);
    final claim = ClaimRevision(
      id: 'r',
      question: 'q',
      claim: 'r',
      text: 'Mine',
      created: now,
      sources: [saved],
    );
    final key = check(saved).key(claim);
    final q = Inquiry(
      id: 'q',
      title: 'Question',
      updated: now,
    ).edit(dismiss: key, until: reviewDay(now, 1));
    newer.indexPapers(index);
    expect(q.shouldReview(check(saved).key(claim), now), isFalse);
    expect(q.shouldReview(key, DateTime(2027, 1, 1)), isTrue);
    expect(
      q.edit(dismiss: key).shouldReview(key, DateTime(2027, 1, 2)),
      isFalse,
    );
    final resumed = q.edit(dismiss: 'other').edit(restoreReview: key);
    expect(resumed.shouldReview(key, now), isTrue);
    expect(resumed.shouldReview('other', now), isFalse);
    expect(resumed.updated, q.updated);
    expect(q.shouldReview(key, now), isFalse);
    expect(saved.passage.text, 'old');
  });
  test('a language switch keeps earlier instructions out of the new system prompt', () async {
    final previous = language.value;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() {
      language.value = previous;
      messenger.setMockMethodCallHandler(LocalTutor.channel, null);
    });
    language.value = const Locale('zh');
    final g = session.graph(lesson.id);
    g.append(null, '用两句中文回答', const TutorReply('已放行', [], false));
    language.value = const Locale('en');
    final packet = session.prepare(
      lesson,
      'Is the outcome known?',
      focus: const Passage('结果', '未提供回执'),
    );
    expect(packet.instruction, contains('English'));
    expect(packet.instruction, isNot(contains('用两句中文回答')));
    expect(packet.messages.map((m) => m['role']), ['system', 'user']);
    expect(packet.messages.last['content'], contains('Q: "用两句中文回答"'));
    expect(packet.messages.last['content'], endsWith(packet.question));
    final fresh = packet.select(packet.sources, withHistory: false);
    expect(fresh.material, isNot(contains('用两句中文回答')));
    expect(fresh.material, isNot(contains('已放行')));
    late MethodCall native;
    messenger.setMockMethodCallHandler(LocalTutor.channel, (call) async {
      native = call;
      return 'Unknown [S1]';
    });
    session.engine.installed = true;
    // The native prompt must still match the packet reviewed before the switch.
    language.value = const Locale('zh');
    final turn = await session.answer(lesson, packet);
    expect(native.method, 'askTutor');
    expect(native.arguments, {
      'instruction': packet.messages.first['content'],
      'history': packet.historyText,
      'question': packet.question,
      'sources': packet.sourceText,
    });
    expect(turn?.reply.text, 'Unknown [S1]');
  });
  test(
    'a detached discussion keeps the missing parent ID and can be reconnected',
    () async {
      for (final q in ['parent', 'child']) {
        final p = session.prepare(lesson, q);
        await session.record(p, TutorReply('answer', p.sources, false));
      }
      final path = (await (store.vault as VaultLearning).notePath(
        'lesson/${lesson.id}/turn/1',
      ))!;
      final f = File('${dir.path}/$path');
      final content = await f.readAsString();
      await f.delete();
      await store.reloadVault();
      expect(session.graph(lesson.id).turns[2]?.parent, 1);
      expect(session.graph(lesson.id).path(2).map((t) => t.id), [2]);
      await store.save();
      await f.writeAsString(content);
      await store.reloadVault();
      expect(session.graph(lesson.id).path(2).map((t) => t.id), [1, 2]);
    },
  );

  test(
    'deleting a parent keeps a handoff pending on its original branch',
    () async {
      final first = session.prepare(
        lesson,
        'read?',
        focus: lesson.sections.first,
      );
      await session.record(first, TutorReply('limited', first.sources, true));
      final req = session.prepare(
        lesson,
        'which event?',
        focus: lesson.sections.last,
      );
      await session.keepHandoff(req);
      final vault = store.vault as VaultLearning;
      final path = (await vault.notePath('lesson/${lesson.id}/turn/1'))!;
      final parent = File('${dir.path}/$path');
      final body = await parent.readAsString();
      await parent.delete();
      await store.reloadVault();
      final pending = store.handoffs[req.id]!;
      expect(pending.parent, 1);
      expect(
        await session.importReply(pending, 'Reviewer', 'a receipt [S1]'),
        isNull,
      );
      expect(store.handoffs, contains(req.id));
      await store.save();
      await parent.writeAsString(body);
      await store.reloadVault();
      final turn = await session.importReply(
        pending,
        'Reviewer',
        'a receipt [S1]',
      );
      expect(turn?.parent, 1);
      expect(store.handoffs, isEmpty);
    },
  );

  test('outstanding handoffs retain their branch, agent, context and exact original quotation', () async {
    final graph = session.graph(lesson.id);
    const p = Passage('Report', 'Only this text');
    const reply = TutorReply('Check [S1]', [p], false);
    graph.append(null, 'Common', reply);
    final request = session.prepare(lesson, 'Follow up?', focus: p);
    await session.keepHandoff(request);
    graph.append(1, 'Other branch', reply);
    session.graph('elsewhere').append(null, 'Other question', reply);
    await session.save();
    await store.reloadVault();
    expect(
      await session.importReply(request, 'Reviewer', 'Wrong [S2]'),
      isNull,
    );
    expect(store.handoffs, contains(request.id));
    final imported = await session.importReply(
      request,
      'Reviewer',
      'Unsupported conclusion [S1]',
    );
    expect(imported!.reply.imported, isTrue);
    expect(imported.reply.agent, 'Reviewer');
    expect(imported.reply.passages.single.text, p.text);
    expect(imported.parent, 1);
    expect(imported.contextTurns, [1]);
    expect(store.graphs[lesson.id]?.cursor, 2);
    expect(
      await session.importReply(request, 'Reviewer', 'Again [S1]'),
      isNull,
    );
    expect(store.journal.isEmpty, isTrue);
    expect(validSourceLabels('Guess [S1]', 0), isFalse);
    expect(validSourceLabels('No evidence', 0), isTrue);
  });
  test('retry keeps only the approved context of the failed turn', () async {
    final g = session.graph(lesson.id);
    const reply = TutorReply('Earlier', [], true);
    g.append(null, 'Other topic', reply);
    g.append(g.cursor, 'Excluded question', reply);
    final question = session.prepare(lesson, tr.mainIdea);
    final selected = question.select([
      question.sources.last,
    ], withHistory: false);
    final failed = await session.record(
      selected,
      TutorReply(tr.apiTimeout, selected.sources, false, failed: true),
    );
    final retry = session.retryRequest(lesson, failed);
    expect(retry.parent, failed.id);
    expect(retry.question, selected.question);
    expect(retry.messages, selected.messages);
    expect(retry.history, isEmpty);
    expect(retry.sources.single.text, question.sources.last.text);
    expect(retry.focus, isNull);
    expect(retry.node, isNull);
  });
  test('stopping a pending model request keeps its question but no late answer or automatic retry', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final started = Completer<void>(), finish = Completer<void>();
    var calls = 0;
    server.listen((r) async {
      await r.drain<void>();
      calls++;
      started.complete();
      await finish.future;
      r.response.write(
        '{"choices":[{"message":{"content":"Late answer [S1]"}}]}',
      );
      await r.response.close();
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      LocalTutor.channel,
      (call) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(LocalTutor.channel, null),
    );
    session.engine.profile = ModelProfile(
      provider: ApiProvider.custom,
      enabled: true,
      model: 'local',
      base: 'http://127.0.0.1:${server.port}/v1',
    );
    await HttpOverrides.runWithHttpOverrides(() async {
      final pending = session.ask(
        lesson,
        'Read it?',
        focus: lesson.sections.last,
        agentMode: true,
      );
      await started.future.timeout(const Duration(seconds: 5));
      session.stopWaiting();
      session.stopWaiting();
      final ended = await pending.timeout(const Duration(seconds: 3));
      expect(ended!.reply.failed, isTrue);
      expect(ended.reply.text, tr.stoppedWaiting);
      expect(session.workingLesson, isNull);
      finish.complete();
      await store.load();
      final only = session.graph(lesson.id).turns.values.single;
      expect(only.question, 'Read it?');
      expect(only.reply.text, tr.stoppedWaiting);
      expect(session.prepare(lesson, 'Next').history, isEmpty);
      expect(calls, 1);
    }, _Loopback());
  });
  test('network requests include only selected excerpts and two branch turns, failures are explicit', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Json>[];
    final auth = <String?>[];
    server.listen((r) async {
      auth.add(r.headers.value(HttpHeaders.authorizationHeader));
      requests.add(jsonDecode(await utf8.decoder.bind(r).join()) as Json);
      r.response.headers.contentType = ContentType.json;
      if (r.uri.path == '/slow/chat/completions') {
        r.response.statusCode = HttpStatus.gatewayTimeout;
        r.response.write('{"error":"model_timeout"}');
        await r.response.close();
        return;
      }
      r.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {
                'content': requests.length == 1
                    ? 'Incorrect claim [S1]'
                    : 'Bad reference [S3]',
              },
            },
          ],
        }),
      );
      await r.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    if (Platform.isMacOS) {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(LocalTutor.channel, (call) async {
        expect(call.method, 'keyForModelBase');
        return call.arguments['base'] == '$base/a' &&
                call.arguments['provider'] == 'custom'
            ? 'example-only'
            : null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(LocalTutor.channel, null),
      );
    } else {
      final settings = await ModelSettings.save(
        provider: ApiProvider.custom,
        enabled: true,
        base: '$base/a',
        model: 'local-fixture',
        newKey: 'example-only',
      );
      addTearDown(() => ModelSettings.forget(ApiProvider.custom));
      expect(settings.active.hasKey, isTrue);
      expect((await ModelSettings.read()).active.base, '$base/a');
    }
    final g = session.graph(lesson.id);
    const reply = TutorReply('Answer', [], false);
    g.append(null, 'Do not send old context', reply);
    g.append(1, 'Select second', reply);
    g.append(2, 'Select third', reply);
    g.append(1, 'Unselected branch', reply);
    store.notes['private'] = 'Unselected note';
    final packet = session.prepare(
      lesson,
      'Discuss',
      focus: Passage('Report', '🌱' * 2100),
    );
    expect(packet.sources.single.text.runes.length, 2000);
    final full = lesson.sections.last;
    final selected = full.text.substring(0, 17);
    final quote = session.prepare(
      lesson,
      'Explain',
      focus: Passage(full.title, selected, full.url),
    );
    expect(quote.focus?.paragraphDigest, contentDigest(full.text));
    expect(
      quote.node,
      'lesson/${lesson.id}/passage/${lesson.sections.length - 1}',
    );
    expect(quote.sources.single.paragraphDigest, isNull);
    expect(quote.sourceText.split('\n')[1], selected);
    final two = session.prepare(lesson, tr.mainIdea);
    expect(two.sources, hasLength(2));
    expect(two.history.map((t) => t.id), [2, 3]);
    await HttpOverrides.runWithHttpOverrides(() async {
      for (final path in ['a', 'b', 'slow']) {
        session.engine.profile = ModelProfile(
          provider: ApiProvider.custom,
          enabled: true,
          model: 'local-fixture',
          base: '$base/$path',
        );
        final answer = await session.answer(
          lesson,
          path == 'a' ? quote : packet,
        );
        expect(answer!.reply.failed, path != 'a');
        expect(answer.reply.generated, path == 'a');
        if (path == 'b') expect(answer.reply.text, tr.replyCitationError);
        if (path == 'slow') expect(answer.reply.text, tr.apiTimeout);
      }
    }, _Loopback());
    expect(auth, ['Bearer example-only', null, null]);
    expect(requests, hasLength(3));
    final received = jsonEncode(requests.first['messages']);
    expect(received, contains(selected));
    expect(received, isNot(contains(full.text.substring(0, 18))));
    expect(received, isNot(contains(contentDigest(full.text))));
    for (final (i, r) in requests.indexed) {
      expect(r['messages'], i == 0 ? quote.messages : packet.messages);
      expect(r, isNot(contains('tools')));
      final body = jsonEncode(r);
      for (final text in ['Do not send', 'Unselected', 'example-only']) {
        expect(body, isNot(contains(text)));
      }
    }
    expect(store.journal.isEmpty, isTrue);
  });
  test('independence requires a second earlier day, a different scenario and the same version', () {
    final first = PracticeAttempt(
      id: 'first',
      lesson: lesson.id,
      scenario: 'read',
      version: 1,
      prompt: 'Read?',
      rubric: const ['a', 'b', 'c'],
      first: 'Yes',
      hinted: false,
      created: DateTime(2026, 12, 31, 23),
      marks: const [true, true, true],
    );
    final journal = store.journal.update(attempt: first);
    PracticeAttempt next(Json changes) => PracticeAttempt(
      id: 'next',
      lesson: first.lesson,
      scenario: changes['scenario'] ?? 'export',
      prompt: first.prompt,
      rubric: first.rubric,
      first: first.first,
      created: changes['created'] == null
          ? DateTime(2027, 1, 1)
          : DateTime.parse(changes['created']),
      version: changes['version'] ?? 1,
      hinted: changes['hinted'] ?? false,
      marks: changes['marks'] ?? first.marks,
    );
    expect(transferred(journal, next({})), isTrue);
    expect(
      transferred(
        journal,
        next({'created': first.created.toUtc().toIso8601String()}),
      ),
      isFalse,
    );
    expect(transferred(journal, next({'scenario': 'read'})), isFalse);
    expect(transferred(journal, next({'version': 2})), isFalse);
    expect(transferred(journal, next({'hinted': true})), isFalse);
    expect(
      transferred(
        journal,
        next({
          'marks': [true, null, true],
        }),
      ),
      isFalse,
    );
    expect(transferred(journal.update(attempt: next({})), first), isFalse);
    expect(
      scenarios('alert-correlation').map((s) => s.id).toSet(),
      hasLength(3),
    );
  });
}
