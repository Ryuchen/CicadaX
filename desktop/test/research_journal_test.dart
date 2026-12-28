import 'dart:convert';
import 'dart:io';

import 'package:cicadax/backend/obsidian_vault.dart';
import 'package:cicadax/backend/vault_learning.dart';
import 'package:cicadax/backend/workbench.dart';
import 'package:flutter_test/flutter_test.dart';

class _InterruptedFiles extends VaultFiles {
  _InterruptedFiles(super.directory);
  String? failOn;
  Future<void> Function()? afterFlush;
  Future<void> Function()? beforeReplace;
  @override
  Future<void> writeText(
    String relative,
    String text, {
    ({String? text})? expected,
  }) async {
    if (failOn != null && relative.startsWith(failOn!)) {
      failOn = null;
      throw const FileSystemException('Interrupted write');
    }
    if (relative.startsWith('Learner/')) {
      final action = beforeReplace;
      beforeReplace = null;
      await action?.call();
    }
    await super.writeText(relative, text, expected: expected);
    if (relative == '.cicadax/learning/pending.json' && text == '[]') {
      final action = afterFlush;
      afterFlush = null;
      await action?.call();
    }
  }
}

void main() {
  late _InterruptedFiles files;
  late VaultLearning vault;
  late StudyStore store;
  final time = DateTime.utc(2026, 12, 27);
  final question = Inquiry(
    id: 'q1',
    title: 'Did the read happen?',
    updated: time,
    lesson: 'boundary',
    goal: '核对结果',
  );
  final first = ClaimRevision(
    id: 'c1',
    claim: 'c1',
    question: 'q1',
    text: 'Need a read event',
    created: time,
    sources: const [
      ClaimSource(
        Passage('Check the effect', 'v3'),
        turn: 1,
        lesson: 'boundary',
        use: EvidenceUse.supports,
      ),
    ],
  );
  final initial = const ResearchJournal().update(
    inquiry: question,
    revision: first,
  );
  final attempt = PracticeAttempt(
    id: 'a1',
    lesson: 'boundary',
    scenario: 'read',
    version: 1,
    prompt: 'Read?',
    rubric: const ['what', 'how', 'why'],
    first: 'Unknown',
    hinted: false,
    created: time,
    question: 'q1',
  );

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('cicadax-journal-');
    addTearDown(() => dir.delete(recursive: true));
    files = _InterruptedFiles(dir);
    await files.initialize();
    vault = VaultLearning(files);
    store = StudyStore(dir, vault);
    await store.load();
  });

  test('course notes survive queued view writes, preserve Markdown, and reject stale drafts', () async {
    const body = '  R7 版本 v3  \n  Indented  ';
    const edit = (lesson: 'boundary', before: null, after: body);
    final save = store.save(note: edit);
    expect(store.notes, isEmpty);
    final view = store.save();
    await Future.wait([save, view]);
    await store.reloadVault();
    expect(store.notes['boundary'], body);
    await expectLater(store.save(note: edit), throwsStateError);
    final second = StudyStore(null, vault);
    await second.load();
    await second.save(
      note: (lesson: 'boundary', before: body, after: 'External changes'),
    );
    await expectLater(
      store.save(note: (lesson: 'boundary', before: body, after: null)),
      throwsA(isA<VaultConflict>()),
    );
    expect(await store.reloadCourseNote('boundary'), isTrue);
    expect(store.notes['boundary'], 'External changes');
    final remove = store.save(
      note: (lesson: 'boundary', before: 'External changes', after: null),
    );
    final next = store.save();
    await Future.wait([remove, next]);
    await store.reloadVault();
    expect(store.notes, isEmpty);
    expect(await second.reloadCourseNote('boundary'), isTrue);
    expect(second.notes, isEmpty);
  });

  test(
    'reading a note cannot rebase unrelated changes made in another window',
    () async {
      final other = StudyStore(null, vault);
      await other.load();
      await other.save(
        note: (lesson: 'boundary', before: null, after: 'External'),
      );
      await other.save(changes: initial);
      expect(await store.reloadCourseNote('boundary'), isFalse);
      expect(store.notes, isEmpty);
      expect(store.journal.questions, isEmpty);
      await expectLater(store.save(), throwsA(isA<VaultConflict>()));
      await other.reloadVault();
      expect(other.notes['boundary'], 'External');
      expect(other.journal.questions, contains('q1'));
    },
  );

  test('a draft from another vault cannot be saved even with identical starting contents', () async {
    final root = await Directory.systemTemp.createTemp('cicadax-second-');
    addTearDown(() => root.delete(recursive: true));
    final other = VaultLearning(VaultFiles(root));
    await other.vault.initialize();
    final a = await vault.load(), b = await other.load();
    expect(a['study'], b['study']);
    await expectLater(
      other.save(
        store.snapshot()..['journal'] = initial.toJson(),
        a['revision'],
      ),
      throwsA(isA<VaultConflict>()),
    );
    expect((await other.load())['study'], b['study']);
    expect(store.canRefreshJournal(b), isFalse);
  });

  test('new vault opens Today, existing canvas and explicit preference survive reload', () async {
    expect(store.launchToday, isTrue);
    final previous = store.snapshot()
      ..remove('launchToday')
      ..remove('journal');
    await vault.save(previous, (await vault.load())['revision']);
    await store.reloadVault();
    expect(store.launchToday, isFalse);
    store.launchToday = true;
    await store.save();
    await store.reloadVault();
    expect(store.launchToday, isTrue);
  });

  test(
    'clearing a discussion cannot silently relink an older source',
    () async {
      final graph = store.graphs['boundary'] = StudyGraph();
      const reply = TutorReply('One', [], false);
      graph.append(null, 'Before', reply);
      await store.save(changes: initial);
      graph.clear();
      await store.save();
      await store.reloadVault();
      final next = store.graphs['boundary']!.append(null, 'After', reply);
      expect(next.id, 2);
      expect(store.journal.current('q1').single.sources.single.turn, 1);
      expect(store.graphs['boundary']?.turns[1], isNull);
    },
  );

  test('old completion, branches and handoffs survive edits and a queued camera save', () async {
    store.completed.add('boundary');
    store.notes['boundary'] = 'legacy';
    final graph = store.graphs['boundary'] = StudyGraph();
    for (final n in [null, 1, 1]) {
      graph.append(
        n,
        'Read v3?',
        const TutorReply('Check [S1]', [Passage('Source', 'v3')], false),
      );
    }
    store.handoffs['p'] = AgentRequest(
      id: 'p',
      lesson: 'boundary',
      title: 'Read',
      question: 'Next?',
      parent: 1,
      node: null,
      focus: null,
      sources: [],
      history: [],
      instruction: 'cite',
    );
    final old = store.snapshot()..remove('journal');
    await vault.save(old, (await vault.load())['revision']);
    await store.reloadVault();
    expect(store.journal.isEmpty, isTrue);
    final write = store.save(changes: initial);
    store.viewFor('root').camera = (8, 4, 1);
    await Future.wait([write, store.save()]);
    await store.reloadVault();
    expect(store.journal.toJson(), initial.toJson());
    expect(store.completed, contains('boundary'));
    expect(store.handoffs['p']?.parent, 1);
    expect(store.viewFor('root').camera, (8.0, 4.0, 1.0));
    expect(store.graphs['boundary']?.path(3).map((t) => t.id), [1, 3]);
    expect(store.notes['boundary'], 'legacy');
    expect(
      await files.readText('.cicadax/learning/state.json'),
      isNot(contains('Need a read event')),
    );
    expect(
      await files.readText((await vault.notePath('claim/c1'))!),
      contains('[[Learner/Questions/'),
    );
  });

  test('incomplete snapshots cannot erase existing optional records', () async {
    store.coach['boundary'] = {'claim': 'do not lose'};
    store.deskFocus = const Passage('Receipt', 'v3');
    await store.save();
    final saved = await vault.load();
    for (final key in ['coach', 'deskFocus']) {
      await expectLater(
        vault.save(store.snapshot()..remove(key), saved['revision']),
        throwsA(isA<VaultConflict>()),
      );
    }
    expect((await vault.load())['revision'], saved['revision']);
    store.deskFocus = null;
    store.coach.clear();
    await store.save();
    await store.reloadVault();
    expect(store.deskFocus, isNull);
    expect(store.coach, isEmpty);
  });

  test('reject missing collections, replacement of history, invalid references and stale writes', () async {
    final second = StudyStore(null, vault);
    await second.load();
    await store.save(changes: initial);
    await expectLater(second.save(), throwsA(isA<VaultConflict>()));
    final response = await vault.load();
    final data = store.snapshot()..remove('journal');
    await expectLater(
      vault.save(data, response['revision']),
      throwsA(isA<VaultConflict>()),
    );
    await expectLater(
      store.save(changes: const ResearchJournal()),
      throwsA(isA<VaultConflict>()),
    );
    final wrong = ClaimRevision(
      id: 'r2',
      question: 'q1',
      claim: 'c1',
      previous: 'no',
      text: 'wrong',
      created: time,
    );
    await expectLater(
      store.save(changes: initial.update(revision: wrong)),
      throwsFormatException,
    );
    final overwritten = ClaimRevision(
      id: 'c1',
      question: 'q1',
      claim: 'c1',
      text: 'new',
      created: time,
    );
    await expectLater(
      store.save(changes: initial.update(revision: overwritten)),
      throwsA(isA<VaultConflict>()),
    );
    expect(store.journal.toJson(), initial.toJson());
    final revised = ClaimRevision(
      id: 'r2',
      question: 'q1',
      claim: 'c1',
      previous: 'c1',
      text: 'Check version too',
      created: time.add(const Duration(days: 1)),
    );
    await store.save(changes: initial.update(revision: revised));
    await second.reloadVault();
    expect(second.journal.current('q1').single.id, 'r2');
    expect(second.journal.history('q1').map((r) => r.id), ['r2', 'c1']);
    expect(second.journal.revisions['c1']!.sources.single.passage.text, 'v3');
  });

  test(
    'stale client cannot replay a removed excerpt as a fresh revision',
    () async {
      await store.save(changes: initial);
      final second = StudyStore(null, vault);
      await second.load();
      await second.save(
        changes: second.journal.removeExcerpt(
          'c1',
          first.sources.single.excerptKey,
        ),
      );
      final next = ClaimRevision(
        id: 'v2',
        claim: 'c1',
        previous: 'c1',
        question: 'q1',
        text: 'new',
        created: time,
        sources: [
          first.sources.single.describe(EvidenceUse.limits, 'changed reason'),
        ],
      );
      await expectLater(
        store.save(changes: initial.update(revision: next)),
        throwsA(isA<VaultConflict>()),
      );
      expect(store.refreshJournal(await vault.load(), store.journal), true);
      await expectLater(
        store.save(changes: store.journal.update(revision: next)),
        throwsA(isA<VaultConflict>()),
      );
      await second.reloadVault();
      expect(second.journal.history('q1').expand((r) => r.sources), isEmpty);
      await store.save(
        changes: store.journal.update(revision: next),
        pickedExcerpts: {next.sources.single.excerptKey},
      );
      await second.reloadVault();
      expect(
        second.journal.current('q1').single.sources.single.passage.text,
        'v3',
      );
      expect(second.journal.revisions['c1']!.sources, isEmpty);
    },
  );

  test(
    'an edit during file staging survives replacement and has a recovery copy',
    () async {
      await store.save(changes: initial);
      final path = (await vault.notePath('question/q1'))!;
      final file = File('${files.root.path}/$path');
      final raw = await file.readAsString();
      files.beforeReplace = () =>
          file.writeAsString(raw.replaceFirst('核对结果', '外部编辑'));
      final local = initial.update(inquiry: question.edit(goal: '本地编辑'));
      await expectLater(
        store.save(changes: local),
        throwsA(
          isA<VaultConflict>().having(
            (e) => e.file,
            'backup',
            contains('conflict-'),
          ),
        ),
      );
      await store.reloadVault();
      expect(store.journal.questions['q1']!.goal, '外部编辑');
    },
  );

  for (final target in ['note', 'question', 'delete', 'rename']) {
    test(
      'external $target before acknowledgement blocks queued snapshots',
      () async {
        store.notes['boundary'] = 'original note';
        await store.save(changes: initial);
        final isNote = target == 'note';
        final path = (await vault.notePath(
          isNote ? 'lesson/boundary/note' : 'question/q1',
        ))!;
        final file = File('${files.root.path}/$path');
        final original = await file.readAsString();
        files.afterFlush = () async {
          if (target == 'delete') {
            await file.delete();
          } else if (target == 'rename') {
            await file.rename('${files.root.path}/Learner/Questions/moved.md');
          } else {
            await file.writeAsString(
              original.replaceFirst(
                '\n${isNote ? 'original note' : question.title}',
                '\nexternal edit',
              ),
            );
          }
        };
        store.lastLesson = 'boundary';
        final firstWrite = store.save();
        store.launchToday = !store.launchToday;
        final queued = store.save();
        await Future.wait([
          expectLater(firstWrite, throwsA(isA<VaultConflict>())),
          expectLater(queued, throwsA(isA<VaultConflict>())),
        ]);
        expect(files.afterFlush, isNull);
        await store.reloadVault();
        if (target == 'rename') {
          expect(await vault.notePath('question/q1'), endsWith('moved.md'));
        } else {
          expect(
            isNote
                ? store.notes['boundary']
                : store.journal.questions['q1']?.title,
            target == 'delete' ? null : 'external edit',
          );
        }
      },
    );
  }

  for (final deleted in ['c1', 'c2', 'c3']) {
    test(
      'missing revision $deleted cannot turn a withdrawn claim back into a live one',
      () async {
        ClaimRevision next(
          String id,
          String previous, {
          bool withdrawn = false,
        }) => ClaimRevision(
          id: id,
          claim: first.claim,
          question: 'q1',
          previous: previous,
          text: 'new text',
          created: time,
          withdrawn: withdrawn,
        );
        await store.save(changes: initial);
        await store.save(
          changes: store.journal.update(revision: next('c2', 'c1')),
        );
        await store.save(
          changes: store.journal.update(
            revision: next('c3', 'c2', withdrawn: true),
          ),
        );
        if (deleted == 'c2') {
          // File sort order must not decide which end of a split chain is current.
          final firstPath = (await vault.notePath('claim/c1'))!;
          await File('${files.root.path}/$firstPath')
              .rename('${files.root.path}/Learner/Claims/zz-oldest.md');
          await store.reloadVault();
        }
        final path = (await vault.notePath('claim/$deleted'))!;
        final deletedFile = File('${files.root.path}/$path');
        final backup = await deletedFile.readAsString();
        await deletedFile.delete();
        await store.reloadVault();
        expect(store.journal.current('q1'), isEmpty);
        expect(store.journal.history('q1'), hasLength(2));
        await expectLater(
          store.save(changes: store.journal.update(revision: next('c4', 'c1'))),
          throwsA(isA<VaultConflict>()),
        );
        await store.save(
          changes: store.journal.update(
            inquiry: question.edit(gap: 'independent edit'),
          ),
        );
        await store.reloadVault();
        expect(store.journal.questions['q1']!.gap, 'independent edit');
        expect(await files.readText(path), isNull);
        expect(store.journal.current('q1'), isEmpty);
        await deletedFile.writeAsString(backup);
        if (deleted == 'c2') {
          final lastPath = (await vault.notePath('claim/c3'))!;
          final last = File('${files.root.path}/$lastPath');
          final withdrawn = await last.readAsString();
          await last.delete();
          await store.reloadVault();
          expect(store.journal.current('q1'), isEmpty);
          await last.writeAsString(withdrawn);
        }
        await store.reloadVault();
        expect(store.journal.current('q1').single.withdrawn, isTrue);
      },
    );
  }

  test('Obsidian rename, edit and delete remain authoritative', () async {
    await store.save(changes: initial);
    final path = (await vault.notePath('question/q1'))!;
    final renamed = File('${files.root.path}/Learner/Questions/renamed.md');
    await File('${files.root.path}/$path').rename(renamed.path);
    await renamed.writeAsString(
      '${(await renamed.readAsString()).replaceFirst('\n核对结果\n', '\n验证读取\n')}\nOutside',
    );
    final claimPath = (await vault.notePath('claim/c1'))!;
    final source = (await files.readText(claimPath))!
        .replaceFirst('Need a read event\n', 'Edited claim\n');
    await files.writeText(claimPath, source);
    await expectLater(store.save(), throwsA(isA<VaultConflict>()));
    await store.reloadVault();
    final loaded = store.journal.questions['q1']!;
    expect(loaded.goal, '验证读取');
    expect(store.journal.revisions['c1']!.externallyEdited, isTrue);
    await store.save(
      changes: store.journal.update(inquiry: loaded.edit(archived: true)),
    );
    expect(await renamed.readAsString(), endsWith('Outside'));
    expect(await files.readText(path), isNull);
    await renamed.delete();
    await store.reloadVault();
    expect(store.journal.questions, isEmpty);
    await store.save();
    expect(await renamed.exists(), isFalse);
    expect(await files.readText(claimPath), contains('Edited claim'));
  });

  test(
    'interrupted write is replayed once, a second external edit is preserved',
    () async {
      files.failOn = 'Learner/Claims/';
      await expectLater(
        store.save(changes: initial),
        throwsA(isA<FileSystemException>()),
      );
      expect(store.journal.isEmpty, isTrue);
      await store.reloadVault();
      expect(store.journal.toJson(), initial.toJson());
      expect(await files.readText('.cicadax/learning/pending.json'), '[]');
      final pending = [
        {'path': 'Learner/foo.md', 'before': null, 'after': 'committed'},
      ];
      await files.writeText(
        '.cicadax/learning/pending.json',
        jsonEncode(pending),
      );
      await files.writeText('Learner/foo.md', 'mine');
      await expectLater(store.reloadVault(), throwsA(isA<VaultConflict>()));
      expect(await files.readText('Learner/foo.md'), 'mine');
      final copy = Directory('${files.root.path}/.cicadax/learning')
          .listSync()
          .whereType<File>()
          .singleWhere((file) => file.path.contains('conflict-'));
      expect(jsonDecode(await copy.readAsString()), pending);
      expect(await files.readText('.cicadax/learning/pending.json'), '[]');
    },
  );

  test(
    'lost reply is safe to retry and duplicate identity blocks writes',
    () async {
      final before = await vault.load();
      final value = store.snapshot()..['journal'] = initial.toJson();
      final saved = await vault.save(value, before['revision']);
      final repeated = await vault.save(value, before['revision']);
      expect(repeated['revision'], saved['revision']);
      expect((await files.markdown('Learner/Claims')).length, 1);
      final claim = await files.readText((await vault.notePath('claim/c1'))!);
      await files.writeText('Learner/copy.md', claim!);
      await expectLater(vault.load(), throwsA(isA<VaultConflict>()));
    },
  );

  test('incomplete self review can be finished after restart', () async {
    final blank = attempt.review(
      due: null,
      marks: [true, null, null],
      followUp: 'check',
    );
    await store.save(changes: initial.update(attempt: blank));
    await store.reloadVault();
    final loaded = store.journal.latest.single;
    expect(loaded.reviewed, isFalse);
    expect(loaded.independent, isFalse);
    await store.save(
      changes: store.journal.update(
        attempt: loaded.review(due: null, marks: [true, true, true]),
      ),
    );
    await store.reloadVault();
    expect(store.journal.latest.single.independent, isTrue);
    expect(store.journal.latest.single.first, 'Unknown');
  });
  for (final field in ['Unknown', 'what', 'Read?']) {
    test(
      'editing $field in Markdown invalidates the result but changing the date does not',
      () async {
        final graded = attempt.review(
          due: '2026-12-27',
          marks: [true, true, true],
        );
        await store.save(changes: initial.update(attempt: graded));
        final path = (await vault.notePath('attempt/a1'))!;
        final file = File('${files.root.path}/$path');
        final raw = await file.readAsString();
        final shifted = raw.replaceFirst(
          'cicadax_data_due: "2026-12-27"',
          'cicadax_data_due: "2026-12-28"',
        );
        expect(shifted, isNot(raw));
        await file.writeAsString(shifted);
        await store.reloadVault();
        expect(store.journal.latest.single.independent, isTrue);
        final changed = shifted.replaceFirst('\n$field\n', '\nUpdated\n');
        expect(changed, isNot(shifted));
        await file.writeAsString(changed);
        await store.reloadVault();
        expect(store.journal.latest.single.independent, isFalse);
        expect(store.journal.latest.single.marks, [true, true, true]);
        await store.save(
          changes: store.journal.update(inquiry: question.edit(gap: 'check')),
        );
        await store.reloadVault();
        expect(store.journal.latest.single.independent, isFalse);
      },
    );
  }
  test(
    'a hint blocks an unassisted duplicate across entry points and restart',
    () async {
      final help = PracticeAttempt(
        id: 'hint',
        lesson: attempt.lesson,
        question: 'q1',
        scenario: 'read',
        version: 1,
        prompt: attempt.prompt,
        rubric: attempt.rubric,
        first: null,
        hinted: true,
        hint: 'look',
        created: time,
      );
      await store.save(changes: initial.update(attempt: help));
      await store.reloadVault();
      final duplicate = PracticeAttempt(
        id: 'trial',
        lesson: attempt.lesson,
        scenario: 'read',
        version: 1,
        prompt: attempt.prompt,
        rubric: attempt.rubric,
        first: 'Answer',
        hinted: false,
        created: time.add(const Duration(seconds: 1)),
      );
      await expectLater(
        store.save(changes: store.journal.update(attempt: duplicate)),
        throwsA(isA<VaultConflict>()),
      );
    },
  );

  test('only the matching reviewed attempt can be linked to a revision and followed in Markdown', () async {
    final graded = attempt.review(due: null, marks: [true, true, false]);
    await store.save(changes: initial.update(attempt: graded));
    final r = ClaimRevision(
      id: 'rev',
      claim: 'c1',
      previous: 'c1',
      question: 'q1',
      text: 'new answer',
      attempt: 'a1',
      created: time,
      sources: first.sources,
    );
    final invalid = ClaimRevision(
      id: 'wrong',
      claim: 'wrong',
      question: 'q2',
      attempt: 'a1',
      text: 'other claim',
      created: time,
    );
    await expectLater(
      store.save(
        changes: store.journal.update(
          revision: invalid,
          inquiry: Inquiry(id: 'q2', title: 'Other', updated: time),
        ),
      ),
      throwsA(isA<VaultConflict>()),
    );
    await store.save(changes: store.journal.update(revision: r));
    await store.reloadVault();
    expect(store.journal.current('q1').single.attempt, 'a1');
    final note = await files.readText((await vault.notePath('claim/rev'))!);
    expect(note, contains('Practice review'));
    await store.save(
      changes: store.journal.removeExcerpt(
        'c1',
        first.sources.single.excerptKey,
      ),
    );
    await store.reloadVault();
    expect(store.journal.current('q1').single.attempt, 'a1');
    expect(store.journal.current('q1').single.externallyEdited, isFalse);
  });

  test('scoped goals round-trip in Markdown, validate real calendar dates and stay independent', () async {
    Inquiry goal(String id, String task, String date) => Inquiry.fromJson({
      ...question.toJson(),
      'id': id,
      'goalTask': task,
      'goalDue': date,
      'criterion': 'Require a receipt',
    });
    final a = goal('q1', 'read', '2028-02-29'),
        b = goal('q2', 'export', '2027-03-01');
    expect(a.toJson()['goalTask'], 'read');
    expect(() => goal('bad', 'read', '2027-02-29'), throwsFormatException);
    final goals = initial.update(inquiry: a).update(inquiry: b);
    await store.save(changes: goals);
    final path = (await vault.notePath('question/q1'))!;
    final md = await files.readText(path);
    expect(md, contains('\nRequire a receipt\n'));
    final file = File('${files.root.path}/$path');
    await file.writeAsString(md!.replaceFirst('2028-02-29', '2028-03-01'));
    await store.reloadVault();
    expect(store.journal.questions['q1']!.toJson()['goalDue'], '2028-03-01');
    expect(store.journal.questions['q2']!.toJson(), b.toJson());
    final snapshot = await vault.load();
    final stale = {
      ...store.snapshot(),
      'journal': initial
          .update(
            inquiry: Inquiry(id: 'q2', title: 'Other', updated: time),
          )
          .toJson(),
    };
    await expectLater(
      vault.save(stale, snapshot['revision']),
      throwsA(isA<VaultConflict>()),
    );
    expect(question.toJson().containsKey('goalTask'), isFalse);
  });
  test('a stale client cannot silently drop a saved location and redaction never stores a copy', () async {
    await store.save(changes: initial);
    final data = await vault.load();
    await vault.save({
      ...store.snapshot(),
      'position': {
        'question': 'q1',
        'revision': 'c1',
        'excerpt': first.sources.single.excerptKey,
        'tab': 'history',
      },
    }, data['revision']);
    await store.reloadVault();
    final latest = await vault.load();
    final legacy = {...store.snapshot()}..remove('position');
    await expectLater(
      vault.save(legacy, latest['revision']),
      throwsA(isA<VaultConflict>()),
    );
    await store.save(
      changes: store.journal.removeExcerpt(
        'c1',
        first.sources.single.excerptKey,
      ),
    );
    await store.reloadVault();
    expect(store.position?.source(store.journal), isNull);
    final state = await files.readText('.cicadax/learning/state.json');
    expect(state, isNot(contains('"v3"')));
  });

  test('a later self review does not change the first answer, hint or course progress', () async {
    await store.save(changes: initial.update(attempt: attempt));
    await store.reloadVault();
    expect(store.journal.latest.single.reviewed, isFalse);
    final graded = attempt.review(
      due: reviewDay(DateTime(2026, 12, 27), 7),
      marks: [true, true, true],
      followUp: 'Since there is no receipt',
    );
    await store.save(changes: store.journal.update(attempt: graded));
    await store.reloadVault();
    final result = store.journal.latest.single;
    expect(result.independent, isTrue);
    expect(result.due, '2027-01-03');
    expect(result.first, 'Unknown');
    expect(store.completed, isEmpty);
    final altered = graded.review(due: null, marks: [false, true, true]);
    await expectLater(
      store.save(changes: store.journal.update(attempt: altered)),
      throwsA(isA<VaultConflict>()),
    );
    await store.save(
      changes: store.journal.update(attempt: graded.review(due: null)),
    );
    await store.reloadVault();
    expect(store.journal.latest.single.due, isNull);
  });

  test(
    'explicit redaction removes only this excerpt in all versions of one claim',
    () async {
      final both = first.withSources([
        ...first.sources,
        const ClaimSource(
          Passage('Other record', 'Keep'),
          reason: 'Other receipt',
        ),
      ]);
      final another = ClaimRevision(
        id: 'c2',
        claim: 'c2',
        question: 'q1',
        created: time,
        text: 'Unrelated claim',
        sources: first.sources,
      );
      await store.save(
        changes: initial.update(revision: both).update(revision: another),
      );
      final latest = ClaimRevision(
        id: 'r2',
        claim: 'c1',
        previous: 'c1',
        question: 'q1',
        created: time,
        text: 'Another day',
        sources: both.sources,
      );
      await store.save(changes: store.journal.update(revision: latest));
      final path = (await vault.notePath('claim/c1'))!;
      await files.writeText(
        path,
        '${await files.readText(path)}\nOutside record',
      );
      await store.reloadVault();
      final unapproved = store.journal.update(revision: latest.withSources([]));
      await expectLater(
        store.save(changes: unapproved),
        throwsA(isA<VaultConflict>()),
      );
      final changed = store.journal.removeExcerpt(
        'c1',
        first.sources.single.excerptKey,
      );
      await store.save(changes: changed);
      await store.reloadVault();
      for (final id in ['c1', 'r2']) {
        final r = store.journal.revisions[id]!;
        expect(r.sources.single.reason, 'Other receipt');
        expect(r.sources.single.passage.text, 'Keep');
        expect(r.externallyEdited, isFalse);
        final body = (await files.readText(
          (await vault.notePath('claim/$id'))!,
        ))!;
        expect(body, isNot(contains('v3')));
        expect(body, isNot(contains('Check the effect')));
      }
      expect(await files.readText(path), endsWith('Outside record'));
      expect(store.journal.revisions['c2']!.sources.single.passage.text, 'v3');
    },
  );

  test('reports the file for missing fields and ambiguous revisions', () async {
    await store.save(changes: initial);
    final path = (await vault.notePath('claim/c1'))!;
    final raw = (await files.readText(path))!;
    final invalid = throwsA(
      isA<FormatException>().having((e) => e.message, 'path', contains(path)),
    );
    await files.writeText(
      path,
      raw.replaceFirst('\nNeed a read event\n', '\n\n'),
    );
    await expectLater(vault.load(), invalid);
    await files.writeText(
      path,
      raw.replaceFirst(
        'cicadax_data_claim:',
        'cicadax_data_previous: c1\ncicadax_data_claim:',
      ),
    );
    await expectLater(vault.load(), invalid);
    await files.writeText(path, raw);
    await store.reloadVault();
    expect(store.journal.questions.length, 1);
  });

  test(
    'review schedules remain distinct after switching a goal to another lesson',
    () {
      final q = question.edit(lesson: 'alert-correlation');
      final changed = PracticeAttempt.fromJson({
        ...attempt.toJson(),
        'id': 'a2',
        'lesson': q.lesson,
      });
      final next = initial
          .update(attempt: attempt)
          .update(inquiry: q, attempt: changed);
      expect(
        next.latest.map((a) => a.lesson),
        unorderedEquals(['boundary', 'alert-correlation']),
      );
      expect(q.edit(lesson: '').lesson, isNull);
      expect(
        () => PracticeAttempt.fromJson({...attempt.toJson(), 'version': 0}),
        throwsFormatException,
      );
    },
  );

  test(
    'a hint is shared across clients before the first answer is submitted',
    () async {
      final open = PracticeAttempt(
        id: attempt.id,
        question: attempt.question,
        lesson: attempt.lesson,
        scenario: attempt.scenario,
        version: attempt.version,
        prompt: attempt.prompt,
        rubric: attempt.rubric,
        created: time,
        first: null,
        hinted: true,
        hint: 'Check the resource',
      );
      await store.save(changes: initial.update(attempt: open));
      final other = StudyStore(null, vault);
      await other.load();
      final pending = other.journal.latest.single;
      expect(pending.first, isNull);
      expect(pending.hint, 'Check the resource');
      await expectLater(
        other.save(changes: other.journal.update(attempt: attempt)),
        throwsA(isA<VaultConflict>()),
      );
      await other.save(
        changes: other.journal.update(
          attempt: pending.review(due: null, answer: 'Need a receipt'),
        ),
      );
      await store.reloadVault();
      expect(store.journal.attempts.length, 1);
      final answered = store.journal.latest.single;
      expect(answered.first, 'Need a receipt');
      expect(answered.hinted, isTrue);
      expect(
        answered.review(due: null, marks: [true, true, true]).independent,
        isFalse,
      );
    },
  );
}
