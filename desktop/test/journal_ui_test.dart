import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:cicadax/appearance.dart';
import 'package:cicadax/agent_handoff.dart';
import 'package:cicadax/backend/curriculum.dart';
import 'package:cicadax/backend/document_outline.dart';
import 'package:cicadax/desk_controls.dart';
import 'package:cicadax/document_text.dart';
import 'package:cicadax/knowledge_graph.dart';
import 'package:cicadax/knowledge_map.dart';
import 'package:cicadax/reader.dart';
import 'package:cicadax/research_library.dart';
import 'package:cicadax/backend/repository_docs.dart';
import 'package:cicadax/backend/weekly_research.dart';

import 'research_flow_test.dart' as sample show report;

import 'package:cicadax/source_review.dart';
import 'package:cicadax/tutor_pane.dart';
import 'package:cicadax/study_hub.dart';
import 'package:cicadax/backend/study_vault.dart';
import 'package:cicadax/backend/workbench.dart';
import 'package:cicadax/journal_editor.dart';
import 'package:cicadax/language.dart';
import 'package:cicadax/practice.dart';
import 'package:cicadax/study_controller.dart';
import 'package:cicadax/workbench_app.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Vault extends Fake implements StudyVault {
  int writes = 0;
  bool fail = false, loseReply = false, offline = false;
  Json data = {'version': 2, 'journal': const ResearchJournal().toJson()};
  @override
  Future<Json> load() async {
    if (offline) throw StateError('offline');
    return {'revision': '$writes', 'study': data};
  }

  void remote(ResearchJournal journal) {
    data = {...data, 'journal': journal.toJson()};
    writes++;
  }

  @override
  Future<Json> save(Json study, String revision) async {
    if (fail) throw StateError('not saved');
    if (revision != '$writes') throw StateError('stale');
    writes++;
    data = study;
    if (loseReply) {
      loseReply = false;
      throw StateError('no reply');
    }
    return load();
  }
}

class _NoDocs implements DocumentSource {
  @override
  Map<String, RepositoryDoc> get files => {};
  @override
  Future<void> restore() async {}
  @override
  Future<void> refresh() async {}
  @override
  void close() {}
}

class _LazyDocs extends _NoDocs implements LazyDocumentSource {
  static final guide = RepositoryDoc(
    'docs/receipt.md',
    'version2',
    '# Guide\n\nBody needle',
  );
  @override
  final files = {
    guide.path: RepositoryDoc.outline(guide.path, guide.sha, [
      for (final s in guide.sections) DocSection.fromOutline(s.outline),
    ]),
  };
  bool fail = true;
  @override
  Future<void> hydrate(String path) async {
    if (fail) throw const FileSystemException('unavailable');
    files[path] = guide;
  }

  @override
  Future<Map<String, String>> searchSections(String term) =>
      throw StateError('unexpected search');
}

class _LookupDocs extends _LazyDocs {
  final lookups = <String>[];
  @override
  Future<Map<String, String>> searchSections(String term) async {
    lookups.add(term);
    if (this.fail) throw StateError('local index unavailable');
    final doc = _LazyDocs.guide;
    return {
      'doc/${doc.path}/${doc.sections.single.key}':
          '- **Body needle** in [Guide](./guide.md)</p>',
    };
  }
}

class _Archive implements WeeklySource {
  final items = [
    sample.report('2026-W50', '2611.00002v1', 'unrelated'),
    sample.report('2026-W49', '2611.00001v1', 'another'),
    sample.report('2026-W48', '2611.12345v2', 'new'),
    sample.report('2026-W47', '2611.12345v1', 'old'),
  ];
  final opened = <String>[];
  bool online = false;
  @override
  Future<List<String>> cachedWeeks() async => items.map((w) => w.week).toList();
  @override
  Future<List<String>> weeks() async {
    online = true;
    return [];
  }

  @override
  void close() {}
  @override
  Future<WeeklyReport> report(String week, {required bool online}) async {
    this.online |= online;
    opened.add(week);
    return items.singleWhere((w) => w.week == week);
  }
}

void main() {
  late _Vault vault;
  late StudyController session;
  late StudyStore store;
  Future<void> launchEditor(
    WidgetTester t,
    void Function(BuildContext context) launch,
  ) async {
    await t.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => launch(ctx),
              child: const Text('Launch'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Launch'));
    await t.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester t,
    void Function(BuildContext context) launch,
  ) async {
    vault = _Vault();
    store = StudyStore(null, vault);
    await store.load();
    session = StudyController(store, LocalTutor());
    await launchEditor(t, launch);
  }

  Future<void> press(WidgetTester t, String text) async {
    final target = find.text(text).last;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Escape closes clean forms and protects unsaved judgments and answers',
    (t) async {
      Future<void> escape() async {
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
      }

      for (final answer in [false, true]) {
        await open(t, (ctx) {
          if (answer) {
            practice(ctx, session, 'boundary');
          } else {
            editResearch(ctx, session, questionOnly: true);
          }
        });
        final field = find.byType(TextField).first;
        expect(
          t
              .widget<EditableText>(find.byType(EditableText).first)
              .focusNode
              .hasFocus,
          isTrue,
        );
        await escape();
        expect(find.byType(TextField), findsNothing);
        await press(t, 'Launch');
        // A keystroke and Escape can arrive before the next frame.
        await t.enterText(field, 'Still editing');
        await escape();
        expect(find.text(tr.journalDiscard), findsOneWidget);
        await escape();
        expect(find.text('Still editing'), findsOneWidget);
        await escape();
        await press(t, tr.journalDiscardAction);
        expect(find.byType(TextField), findsNothing);
        expect(session.drafts, isEmpty);
        expect(vault.writes, 0);
      }
    },
  );

  testWidgets(
    'the editor checks excerpts, keeps unsaved fields and commits the selected snapshot once',
    (t) async {
      await open(
        t,
        (ctx) => editResearch(
          ctx,
          session,
          sources: const [
            ClaimSource(Passage('Receipt', 'Version v3 and request R7')),
          ],
        ),
      );
      await press(t, tr.claimSave);
      expect(find.text(tr.journalRequired), findsNWidgets(2));
      final fields = find.byType(TextFormField);
      await t.enterText(fields.at(0), 'Which version?');
      await t.enterText(fields.at(1), 'v3');
      await t.pumpAndSettle();
      expect(find.text(tr.journalRequired), findsNothing);
      await t.enterText(fields.at(2), 'invented');
      await t.tap(fields.first);
      await t.pump();
      await press(t, tr.claimSave);
      expect(find.text(tr.claimExact), findsOneWidget);
      expect(
        t
            .widget<EditableText>(find.byType(EditableText).at(2))
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(vault.writes, 0);
      await t.enterText(fields.at(2), 'Version v3');
      await t.pumpAndSettle();
      expect(find.text(tr.claimExact), findsNothing);
      vault.fail = true;
      await press(t, tr.claimSave);
      expect(find.text(tr.journalFailure), findsOneWidget);
      expect(store.journal.isEmpty, isTrue);
      vault.fail = false;
      await press(t, tr.retry);
      expect(vault.writes, 1);
      expect(
        store.journal.revisions.values.single.sources.single.passage.text,
        'Version v3',
      );
      expect(store.journal.questions.values.single.title, 'Which version?');
      expect(t.takeException(), isNull);
    },
  );
  for (final offline in [false, true]) {
    testWidgets(
      'one form stays one question after a lost response (offline=$offline)',
      (t) async {
        await open(t, (ctx) => editResearch(ctx, session, lesson: 'boundary'));
        await t.enterText(find.byType(TextFormField).first, 'Which request?');
        await t.enterText(find.byType(TextFormField).at(1), 'No receipt');
        vault.loseReply = true;
        vault.offline = offline;
        await press(t, tr.claimSave);
        expect(vault.writes, 1);
        if (offline) {
          await press(t, tr.cancel);
          vault.offline = false;
          await press(t, tr.claimSave);
        }
        expect(find.text(tr.journalFailure), findsNothing);
        expect(store.journal.questions.length, 1);
        expect(store.journal.revisions.length, 1);
        expect(vault.writes, 1);
      },
    );
  }
  for (final scenario in [
    'reason',
    'shorten',
    'remove',
    'remote use',
    'remote shorten',
    'remote reason',
  ]) {
    testWidgets('reloading merges individual evidence fields, $scenario', (
      t,
    ) async {
      final now = DateTime.utc(2026);
      final q = Inquiry(id: 'q', title: 'Report', updated: now);
      const basis = ClaimSource(
        Passage('Receipt', 'full excerpt'),
        reason: 'initial reason',
      );
      final prior = ClaimRevision(
        id: 'r',
        claim: 'r',
        question: 'q',
        text: 'original',
        created: now,
        sources: const [basis],
      );
      final initial = const ResearchJournal().update(
        inquiry: q,
        revision: prior,
      );
      await open(t, (ctx) {
        store.journal = initial;
        editResearch(ctx, session, inquiry: q, revision: prior);
      });
      await t.enterText(find.byType(TextFormField).first, 'local text');
      Finder field(String s) => find.byWidgetPredicate(
        (w) => w is TextFormField && w.controller?.text == s,
      );
      if (scenario == 'remote reason') {
        await t.enterText(field('full excerpt'), 'full');
        await t.enterText(field('initial reason'), 'local reason');
      } else if (scenario == 'shorten') {
        await t.enterText(field('full excerpt'), 'full');
      } else if (scenario == 'remove') {
        await t.tap(find.byTooltip(tr.claimRemove));
      } else {
        await t.enterText(field('initial reason'), 'local reason');
      }
      final remote = scenario.startsWith('remote');
      final modified = basis.describe(
        EvidenceUse.limits,
        scenario == 'remote reason' ? 'new reason' : basis.reason,
        scenario == 'remote shorten' ? 'excerpt' : null,
      );
      vault.remote(
        remote
            ? initial.update(
                revision: ClaimRevision(
                  id: 'v2',
                  previous: 'r',
                  claim: 'r',
                  question: 'q',
                  text: 'remote text',
                  created: now,
                  sources: [modified],
                ),
              )
            : initial.removeExcerpt('r', basis.excerptKey),
      );
      await press(t, tr.claimChange);
      await press(t, tr.journalCompare);
      expect(
        find.textContaining(
          remote ? evidenceLabel(EvidenceUse.limits) : tr.claimNoEvidence,
          findRichText: true,
        ),
        findsWidgets,
      );
      await press(t, tr.journalReload);
      expect(find.text('local text'), findsOneWidget);
      if (!remote) expect(field('full excerpt'), findsNothing);
      await press(t, tr.claimChange);
      final head = store.journal.current('q').single;
      expect(head.text, 'local text');
      if (!remote) {
        expect(store.journal.history('q').expand((r) => r.sources), isEmpty);
      } else {
        expect(head.sources.single.use, EvidenceUse.limits);
        expect(
          head.sources.single.passage.text,
          scenario == 'remote reason' ? 'full' : modified.passage.text,
        );
        if (scenario == 'remote reason') {
          expect(head.sources.single.reason, 'new reason');
        }
        if (scenario == 'remote use') {
          expect(head.sources.single.reason, 'local reason');
        }
      }
    });
  }
  testWidgets(
    'reloading matching quotes merges notes by edition without dropping a source',
    (t) async {
      final now = DateTime.utc(2026);
      final q = Inquiry(id: 'q', title: 'Report', updated: now);
      ClaimSource version(String edition) =>
          ClaimSource(Passage('Receipt', 'Read complete. Request $edition.'))
              .describe(EvidenceUse.supports, edition, 'Read complete.');
      final old = version('v2'), current = version('v3');
      ClaimRevision revision(String id, ClaimSource second) => ClaimRevision(
        id: id,
        claim: 'r',
        question: q.id,
        text: 'Two receipts',
        created: now,
        previous: id == 'r' ? null : 'r',
        sources: [old, second],
      );
      final prior = revision('r', current);
      final initial = const ResearchJournal().update(
        inquiry: q,
        revision: prior,
      );
      await open(t, (ctx) {
        store.journal = initial;
        editResearch(ctx, session, inquiry: q, revision: prior);
      });
      await t.enterText(
        find.byWidgetPredicate(
          (w) => w is TextFormField && w.controller?.text == 'v2',
        ),
        'local v2',
      );
      vault.remote(
        initial.update(
          revision: revision(
            'next',
            current.describe(EvidenceUse.background, 'remote v3'),
          ),
        ),
      );
      await press(t, tr.claimChange);
      await press(t, tr.journalCompare);
      await press(t, tr.journalReload);
      await press(t, tr.claimChange);
      final head = store.journal.current('q').single;
      expect(head.sources.map((s) => s.reason), ['local v2', 'remote v3']);
      expect(head.sources.last.use, EvidenceUse.background);
      expect(head.sources.first.originalDigest, old.originalDigest);
      expect(head.sources.last.originalDigest, current.originalDigest);
    },
  );

  testWidgets(
    'compare and reapply keep the new head and require an explicit save',
    (t) async {
      final now = DateTime.now().toUtc();
      final q = Inquiry(id: 'q', title: 'Report', updated: now);
      final r = ClaimRevision(
        id: 'r1',
        claim: 'r1',
        question: 'q',
        created: now,
        text: 'Before',
      );
      final initial = const ResearchJournal().update(inquiry: q, revision: r);
      await open(t, (ctx) {
        store.journal = initial;
        editResearch(ctx, session, inquiry: q, revision: r);
      });
      await press(t, tr.claimChange);
      expect(find.text(tr.claimUnchanged), findsOneWidget);
      expect(vault.writes, 0);
      final next = ClaimRevision(
        id: 'r2',
        claim: 'r1',
        previous: 'r1',
        question: 'q',
        text: 'Another editor',
        scope: 'Production',
        sources: const [ClaimSource(Passage('Receipt', 'v3'))],
        created: now,
      );
      vault.data = {
        ...vault.data,
        'journal': initial.update(revision: next).toJson(),
      };
      vault.writes++;
      await t.enterText(find.byType(TextFormField).first, 'My draft');
      expect(session.drafts, isNotEmpty);
      await press(t, tr.claimChange);
      await press(t, tr.journalCompare);
      expect(
        find.textContaining('Another editor', findRichText: true),
        findsOneWidget,
      );
      await press(t, tr.journalReload);
      expect(find.text('My draft'), findsOneWidget);
      expect(vault.writes, 1);
      await press(t, tr.claimPreview);
      expect(find.text('Another editor', findRichText: true), findsWidgets);
      await press(t, tr.close);
      await press(t, tr.claimChange);
      expect(vault.writes, 2);
      expect(store.journal.current('q').single.previous, 'r2');
      expect(store.journal.current('q').single.text, 'My draft');
      expect(store.journal.current('q').single.scope, 'Production');
      expect(
        store.journal.current('q').single.sources.single.passage.text,
        'v3',
      );
      expect(session.drafts, isEmpty);
      expect(store.journal.history('q'), hasLength(3));
    },
  );
  Future<void> mark(WidgetTester t, int index, [bool yes = true]) async {
    final target = find.text(yes ? tr.practiceYes : tr.practiceNo).at(index);
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets('unfinished checks and explanation survive save and reopen', (
    t,
  ) async {
    await open(t, (ctx) => practice(ctx, session, 'boundary'));
    await t.enterText(find.byType(TextField), 'First');
    await press(t, tr.practiceSubmit);
    await mark(t, 0);
    await t.enterText(find.byType(TextField), 'Correction');
    await press(t, tr.practiceInWeek);
    await press(t, tr.practiceNone);
    await press(t, tr.practiceSave);
    expect(find.text(tr.practicePendingSaved).hitTestable(), findsOneWidget);
    expect(store.journal.latest.single.reviewed, isFalse);
    await press(t, tr.close);
    await store.reloadVault();
    await press(t, 'Launch');
    expect(find.text(tr.practiceNone), findsOneWidget);
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      'Correction',
    );
    await mark(t, 1);
    await mark(t, 2);
    await press(t, tr.practiceSave);
    expect(store.journal.latest.single.independent, isTrue);
    expect(store.journal.latest.single.first, 'First');
    expect(store.journal.latest.single.due, isNull);
    expect(store.journal.attempts.length, 1);
  });
  testWidgets(
    'hinted problem gives a fresh case in the course and returns to the hint',
    (t) async {
      var question = true;
      final q = Inquiry(
        id: 'q',
        title: 'Question',
        lesson: 'boundary',
        updated: DateTime.utc(2026),
      );
      await open(t, (ctx) {
        if (store.journal.questions.isEmpty) {
          store.journal = store.journal.update(inquiry: q);
        }
        practice(ctx, session, 'boundary', inquiry: question ? 'q' : null);
      });
      await press(t, tr.practiceHint);
      await press(t, tr.close);
      await store.reloadVault();
      question = false;
      await press(t, 'Launch');
      expect(find.text(tr.exportPrompt), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Independent');
      await press(t, tr.practiceSubmit);
      await press(t, tr.close);
      await store.reloadVault();
      question = true;
      await press(t, 'Launch');
      expect(find.textContaining(tr.readHint), findsOneWidget);
      expect(store.journal.latest.length, 2);
    },
  );
  testWidgets(
    'practice can reload an unrelated change without losing the first answer',
    (t) async {
      final q = Inquiry(
        id: 'q',
        title: 'Question',
        lesson: 'boundary',
        updated: DateTime.utc(2026),
      );
      await open(t, (ctx) {
        store.journal = store.journal.update(inquiry: q);
        practice(ctx, session, 'boundary', inquiry: 'q');
      });
      await t.enterText(find.byType(TextField), 'Not sure');
      vault.remote(store.journal.update(inquiry: q.edit(gap: 'Other side')));
      await press(t, tr.practiceSubmit);
      await press(t, tr.journalCompare);
      expect(
        find.textContaining('Other side', findRichText: true),
        findsWidgets,
      );
      await press(t, tr.journalReload);
      expect(find.text('Not sure'), findsOneWidget);
      await press(t, tr.practiceSubmit);
      expect(store.journal.questions['q']!.gap, 'Other side');
      expect(store.journal.latest.single.first, 'Not sure');
      expect(vault.writes, 2);
    },
  );
  testWidgets(
    'a hint stays attached and the first submission is recoverable before self review',
    (t) async {
      await open(t, (ctx) => practice(ctx, session, 'boundary'));
      expect(find.bySemanticsLabel(tr.readPrompt), findsOneWidget);
      expect(find.bySemanticsLabel(tr.practiceStart), findsOneWidget);
      expect(find.text(tr.practiceRead), findsOneWidget);
      final close = t.getSemantics(find.byTooltip(tr.close));
      expect(close.tooltip, tr.close);
      expect(find.text(tr.practiceFirst), findsWidgets);
      expect(find.textContaining(tr.readCheck1), findsNothing);
      await press(t, tr.practiceHint);
      expect(store.journal.latest.single.first, isNull);
      expect(find.textContaining(tr.readCheck1), findsNothing);
      await press(t, tr.close);
      await store.reloadVault();
      session = StudyController(store, LocalTutor());
      await press(t, 'Launch');
      expect(find.textContaining(tr.readHint), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Unknown');
      await press(t, tr.practiceSubmit);
      expect(find.textContaining(tr.readCheck1), findsOneWidget);
      expect(store.journal.latest.single.hinted, isTrue);
      await press(t, tr.close);
      await store.reloadVault();
      await press(t, 'Launch');
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.bySemanticsLabel('Unknown'), findsOneWidget);
      for (int i = 0; i < 3; i++) {
        final yes = find.text(tr.practiceYes).at(i);
        await t.ensureVisible(yes);
        await t.pumpAndSettle();
        await t.tap(yes);
        await t.pumpAndSettle();
      }
      await t.enterText(find.byType(TextField), 'No matching event');
      await press(t, tr.practiceSave);
      final a = store.journal.latest.single;
      expect(a.first, 'Unknown');
      expect(a.reviewed, isTrue);
      expect(a.independent, isFalse);
      expect(a.followUp, 'No matching event');
      expect(a.due, reviewDay(DateTime.now(), 7));
      await press(t, tr.close);
      await press(t, 'Launch');
      expect(find.text(tr.exportPrompt), findsOneWidget);
      expect(find.text('Unknown'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'the second path keeps its own questions and unlocks the contrasting case only after submission',
    (t) async {
      await open(t, (ctx) => practice(ctx, session, 'alert-correlation'));
      expect(find.text(tr.feedsPrompt), findsOneWidget);
      expect(find.textContaining(tr.feedsCheck1), findsNothing);
      await t.enterText(
        find.byType(TextField),
        'Only one observation. Both refer to E17, which does not verify the claim.',
      );
      await press(t, tr.practiceSubmit);
      expect(find.textContaining(tr.feedsCheck1), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        final option = find.text(tr.practiceYes).at(i);
        await t.ensureVisible(option);
        await t.pumpAndSettle();
        await t.tap(option);
        await t.pumpAndSettle();
      }
      await press(t, tr.practiceInWeek);
      await press(t, tr.practiceNone);
      await press(t, tr.practiceSave);
      expect(store.journal.latest.single.independent, isTrue);
      expect(store.journal.latest.single.due, isNull);
      expect(store.completed, isEmpty);
      await press(t, tr.close);
      await press(t, 'Launch');
      expect(find.text(tr.sensorsPrompt), findsOneWidget);
      expect(find.textContaining(tr.sensorsCheck1), findsNothing);
      expect(find.textContaining('E17'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  Future<Lesson> setupDesk(WidgetTester t) async {
    vault = _Vault();
    store = StudyStore(null, vault);
    await store.load();
    session = StudyController(store, LocalTutor());
    final knowledge = session.engine.knowledge;
    knowledge.courses = Curriculum.parse(
      File('../docs/learn/en.json').readAsStringSync(),
    );
    knowledge.rebuild();
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      language.value = const Locale('zh');
      appearance.value = ThemeMode.system;
    });
    return knowledge.courses.firstWhere((l) => l.id == 'boundary');
  }

  testWidgets(
    'a lost discard acknowledgement and queued view save cannot restore a removed request',
    (t) async {
      final lesson = await setupDesk(t);
      final first = session.prepare(lesson, 'R7');
      await session.keepHandoff(first);
      final other = AgentRequest.fromJson({
        ...first.toJson(),
        'id': 'request-b',
        'question': 'R8',
      });
      await session.keepHandoff(other);
      vault.loseReply = true;
      final remove = session.discardHandoff(first.id);
      expect(store.handoffs.keys, contains(first.id));
      final queued = store.save();
      await expectLater(session.discardHandoff(first.id), throwsStateError);
      await Future.wait([remove, queued]);
      await store.reloadVault();
      expect(store.handoffs.keys, [other.id]);
      expect(vault.writes, 4);
    },
  );

  testWidgets(
    'handoff numbers only the copied passages and hides excluded history',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(920, 820);
      session
          .graph(lesson.id)
          .append(null, '旧问题', TutorReply('旧回答', [], false));
      final packet = session.prepare(lesson, '只核对这次请求').select(const [
        Passage('旧材料', '先前的回执'),
        Passage('一次读取', '仅适用于 R7'),
      ], withHistory: true);
      String? copied;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await launchEditor(
        t,
        (context) => showAgentRequest(context, session, packet),
      );
      final history = tr.agentHistory('#${packet.history.single.id}');
      expect(find.text('[S2] 一次读取'), findsOneWidget);
      await press(t, '[S1] 旧材料');
      expect(find.text('旧材料'), findsOneWidget);
      expect(find.text('[S1] 一次读取'), findsOneWidget);
      expect(find.text('[S2] 一次读取'), findsNothing);
      await press(t, history);
      await press(t, tr.copyAgentMaterial);
      expect(copied, contains('[S1] ${lesson.title} · 一次读取'));
      expect(copied, isNot(contains('旧材料')));
      expect(copied, isNot(contains('旧回答')));
      expect(find.text('[S1] 一次读取'), findsOneWidget);
      expect(find.text('旧材料'), findsNothing);
      expect(find.text(history), findsNothing);
      await store.reloadVault();
      final saved = store.handoffs[packet.id]!;
      expect(saved.material, copied);
    },
  );

  testWidgets(
    'external reply without sources accepts plain text and rejects invented labels',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(840, 740);
      final packet = session
          .prepare(lesson, 'R7 确认了吗？')
          .select([], withHistory: false);
      await session.keepHandoff(packet);
      await launchEditor(
        t,
        (context) => showAgentRequest(context, session, packet),
      );
      expect(find.text(tr.noAttachedEvidence), findsOneWidget);
      expect(find.text(tr.externalCitationHint), findsNothing);
      final fields = find.byType(TextField);
      await t.enterText(fields.first, '复核助手');
      await t.enterText(fields.last, '缺少回执 [S1]');
      await press(t, tr.returnAgentReply);
      expect(store.handoffs, contains(packet.id));
      expect(find.text(tr.externalNoSources), findsOneWidget);
      expect(find.text('缺少回执 [S1]'), findsOneWidget);
      await t.enterText(fields.last, '缺少回执');
      await press(t, tr.returnAgentReply);
      expect(store.handoffs, isEmpty);
      expect(session.graph(lesson.id).turns.values.single.reply.text, '缺少回执');
    },
  );

  testWidgets(
    'external reply survives dismissal, validation and a failed save',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(760, 590);
      final packet = session.prepare(
        lesson,
        'R7 读取成功吗？',
        focus: lesson.sections.first,
      );
      await session.keepHandoff(packet);
      await launchEditor(
        t,
        (context) => showAgentRequest(context, session, packet),
      );
      expect(find.text('[S1] ${packet.sources.first.title}'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      final fields = find.byType(TextField);
      await press(t, tr.returnAgentReply);
      expect(find.text(tr.externalNameRequired), findsOneWidget);
      expect(find.text(tr.externalReplyRequired), findsNothing);
      await t.enterText(fields.first, '复核助手');
      await t.pump();
      expect(find.text(tr.externalNameRequired), findsNothing);
      expect(find.text(tr.externalReplyRequired), findsOneWidget);
      await t.enterText(fields.last, '需核对回执 [S9]');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text(tr.journalDiscard), findsOneWidget);
      await press(t, tr.cancel);
      expect(session.drafts, isNotEmpty);
      expect(find.text('需核对回执 [S9]'), findsOneWidget);
      await press(t, tr.close);
      await press(t, tr.cancel);
      await press(t, tr.discardHandoff);
      await press(t, tr.cancel);
      expect(store.handoffs, contains(packet.id));
      vault.fail = true;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await press(t, tr.copyAgentMaterial);
      expect(find.text('需核对回执 [S9]'), findsOneWidget);
      expect(session.storageError, isNull);
      await press(t, tr.discardHandoff);
      await press(t, tr.discardHandoff);
      expect(store.handoffs, contains(packet.id));
      expect(find.text('需核对回执 [S9]'), findsOneWidget);
      vault.fail = false;
      await press(t, tr.returnAgentReply);
      expect(find.text(tr.externalBadCitation), findsOneWidget);
      expect(
        t
            .widget<EditableText>(find.byType(EditableText).last)
            .focusNode
            .hasFocus,
        isTrue,
      );
      await t.enterText(fields.last, '需核对回执 [S1]');
      await t.pump();
      expect(find.text(tr.externalBadCitation), findsNothing);
      vault.fail = true;
      await press(t, tr.returnAgentReply);
      expect(find.text('需核对回执 [S1]'), findsOneWidget);
      vault.fail = false;
      await press(t, tr.returnAgentReply);
      expect(session.drafts, isEmpty);
      await store.reloadVault();
      expect(store.handoffs, isEmpty);
      expect(
        session.graph(lesson.id).turns.values.single.reply.text,
        '需核对回执 [S1]',
      );
    },
  );

  testWidgets(
    'evidence menu stays open above its field while a short dialog is scrollable',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(1280, 618);
      const quote = Passage('R7', '请求 R7 读取 v3 成功，完成时间为 12:05。');
      final turn = session
          .graph(lesson.id)
          .append(null, '读取何时完成？', TutorReply('12:05 [S1]', [quote], false));
      await launchEditor(
        t,
        (ctx) => recordTurn(ctx, session, lesson, turn, only: quote),
      );
      await t.enterText(find.byType(TextFormField).at(1), 'R7 于 12:05 读取 v3。');
      await t.pumpAndSettle();
      final anchor = find.text(tr.claimPending);
      final at = t.getTopLeft(anchor);
      await t.tap(anchor);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      final option = find.text(tr.claimSupport).hitTestable();
      expect(option, findsOneWidget);
      expect(t.getTopLeft(option).dy, lessThan(at.dy));
      await t.tap(option);
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text(tr.claimSupport)), at);
      await press(t, tr.claimSave);
      expect(
        store.journal.revisions.values.single.sources.single.use,
        EvidenceUse.supports,
      );
    },
  );

  testWidgets(
    'a canvas citation keeps its discussion and just the chosen historical passage',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(1120, 950);
      final saved = lesson.sections.last;
      final packet = session.prepare(lesson, 'Original', focus: saved);
      final turn = session
          .graph(lesson.id)
          .append(
            null,
            'Check the second receipt',
            TutorReply('Compare [S1] and [S2]', [
              lesson.sections.first,
              saved,
            ], true),
            evidence: packet.focus,
            nodeId: 'lesson/${lesson.id}/passage/1',
          );
      lesson.sections.last = Passage(
        saved.title,
        '${saved.text} A new condition.',
      );
      final graph = KnowledgeGraph(session.engine.knowledge, store, [], [], {});
      final citation =
          graph.nodes['lesson/${lesson.id}/turn/${turn.id}/source/1']!;
      final again = session.prepare(
        lesson,
        'Follow up',
        focus: citation.focus,
        nodeId: citation.id,
      );
      expect(again.focus?.paragraphDigest, contentDigest(saved.text));
      expect(again.sources.single.paragraphDigest, isNull);
      expect(again.sources.single.text, saved.text);
      final legacy = session.prepare(
        lesson,
        'Older excerpt without a stored version',
        focus: saved,
        nodeId: citation.id,
      );
      expect(legacy.focus?.paragraphDigest, isNull);
      String? opened;
      await launchEditor(
        t,
        (ctx) => recordNode(
          ctx,
          session,
          citation,
          openSaved: () => opened = store.position?.question,
        ),
      );
      expect(find.text(turn.question), findsOneWidget);
      expect(find.text(saved.text), findsOneWidget);
      expect(find.text(lesson.sections.first.text), findsNothing);
      await t.enterText(
        find.byType(TextFormField).at(1),
        'Check the old wording',
      );
      await press(t, tr.claimSave);
      final revision = store.journal.revisions.values.single;
      expect(revision.turn, turn.id);
      expect(revision.discussion, lesson.id);
      expect(opened, isNull);
      await press(t, tr.openSavedClaim);
      expect(opened, revision.question);
      final source = revision.sources.single;
      expect(source.turn, turn.id);
      expect(source.node, turn.nodeId);
      expect(source.passage.text, saved.text);
      expect(
        SourceReview.check(
          source,
          session.engine.knowledge,
          store,
          graph,
        ).status,
        SourceStatus.changed,
      );
    },
  );

  testWidgets(
    'returning to a turn suggests its unique question and keeps separate judgments',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(1120, 950);
      final graph = session.graph(lesson.id);
      const title = 'Read v3?';
      final packet = session.prepare(
        lesson,
        title,
        focus: lesson.sections.first,
      );
      final reply = TutorReply('Check [S1]', packet.sources, false);
      final turn = graph.append(
        null,
        title,
        reply,
        evidence: packet.focus,
        nodeId: 'lesson/${lesson.id}/passage/0',
      );
      await launchEditor(t, (ctx) => recordTurn(ctx, session, lesson, turn));
      final fields = find.byType(TextFormField);
      await t.enterText(fields.at(1), 'Need a receipt');
      await press(t, tr.claimPending);
      await press(t, tr.claimSupport);
      await press(t, tr.claimSave);
      final original = store.journal.questions.values.single.id;
      await press(t, 'Launch');
      expect(find.text(tr.claimAnother), findsOneWidget);
      await press(t, title);
      await press(t, tr.newInquiry);
      expect(find.text(tr.inquiryTitle), findsOneWidget);
      await press(t, tr.newInquiry);
      await t.tap(find.widgetWithText(MenuItemButton, title));
      await t.pumpAndSettle();
      expect(find.text(tr.claimAnother), findsOneWidget);
      await t.enterText(fields.first, 'Request R7 needs a version');
      await press(t, tr.claimSave);
      expect(store.journal.questions.keys.single, original);
      expect(store.journal.current(original), hasLength(2));
      // Older reader turns saved the excerpt without its canvas position.
      final other = graph.append(null, title, reply, evidence: packet.focus);
      await launchEditor(t, (ctx) => recordTurn(ctx, session, lesson, other));
      expect(find.text(tr.newInquiry), findsOneWidget);
      expect(find.text(tr.inquiryTitle), findsOneWidget);
      await press(t, tr.newInquiry);
      await t.tap(find.widgetWithText(MenuItemButton, title));
      await t.pumpAndSettle();
      await press(t, tr.claimAnother);
      await press(t, 'Need a receipt');
      expect(find.text(tr.claimPending), findsNothing);
      await press(t, tr.claimChange);
      final updated = store.journal
          .current(original)
          .singleWhere((r) => r.text == 'Need a receipt');
      expect(updated.turn, other.id);
      expect(updated.sources.single.turn, turn.id);
      expect(updated.sources.single.use, EvidenceUse.supports);
    },
  );

  testWidgets(
    'revising keeps the same excerpt from different editions and previews the reason',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(1120, 1050);
      final now = DateTime.utc(2026);
      final q = Inquiry(id: 'q', title: 'Which receipt?', updated: now);
      ClaimSource quote(String edition) => ClaimSource(
        const Passage('Receipt', 'Read complete'),
        lesson: lesson.id,
        node: 'lesson/${lesson.id}/passage/0',
        originalDigest: contentDigest('Read complete for $edition'),
      );
      final r = ClaimRevision(
        id: 'c',
        claim: 'c',
        question: q.id,
        text: 'Read v2',
        created: now,
        sources: [
          quote('v2').describe(EvidenceUse.supports, 'Earlier receipt'),
          ClaimSource(
            lesson.sections.first,
            lesson: lesson.id,
            turn: 1,
            use: EvidenceUse.limits,
            reason: 'Read in the old app',
          ),
        ],
      );
      store.journal = store.journal.update(inquiry: q, revision: r);
      await launchEditor(
        t,
        (ctx) => editResearch(
          ctx,
          session,
          inquiry: q,
          revision: r,
          sources: [
            quote('v2'),
            quote('v3'),
            ClaimSource(
              session
                  .prepare(lesson, 'Check', focus: lesson.sections.first)
                  .sources
                  .single,
              lesson: lesson.id,
              node: 'lesson/${lesson.id}/passage/0',
            ),
          ],
        ),
      );
      expect(find.text(tr.claimPending), findsOneWidget);
      expect(find.text('Earlier receipt'), findsOneWidget);
      final fields = find.byType(TextFormField);
      await t.enterText(
        fields.at(fields.evaluate().length - 2),
        'Compare both editions',
      );
      await press(t, tr.claimPreview);
      expect(
        find.textContaining(
          '${tr.claimReason} · Compare both editions',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await press(t, tr.close);
      await press(t, tr.claimChange);
      final saved = store.journal.current(q.id).single;
      expect(saved.reason, 'Compare both editions');
      expect(saved.sources.map((s) => s.originalDigest), [
        quote('v2').originalDigest,
        null,
        quote('v3').originalDigest,
      ]);
    },
  );

  testWidgets(
    'switching questions keeps text and original bounds until each draft is explicitly saved',
    (t) async {
      final l = await setupDesk(t);
      t.view.physicalSize = const Size(1024, 980);
      final now = DateTime.utc(2026);
      final q = Inquiry(id: 'q', title: 'Which effect?', updated: now);
      final r = ClaimRevision(
        id: 'c',
        claim: 'c',
        question: 'q',
        text: 'Initial',
        created: now,
      );
      store.journal = store.journal.update(inquiry: q, revision: r);
      await launchEditor(
        t,
        (ctx) => editResearch(
          ctx,
          session,
          lesson: l.id,
          sources: const [ClaimSource(Passage('Log', 'R7 read V3'))],
        ),
      );
      final fields = find.byType(TextFormField);
      await t.enterText(fields.first, 'Who did it?');
      await t.enterText(fields.at(1), 'Draft for a new question');
      await t.enterText(fields.at(2), 'R7');
      await press(t, tr.newInquiry);
      await press(t, q.title);
      expect(find.text(tr.journalDiscard), findsNothing);
      expect(find.text('Draft for a new question'), findsNothing);
      await press(t, tr.claimAnother);
      await press(t, r.text);
      await t.enterText(fields.first, 'Existing question updated');
      await press(t, q.title);
      await press(t, tr.newInquiry);
      expect(find.text('Who did it?'), findsOneWidget);
      expect(find.text('Draft for a new question'), findsOneWidget);
      expect(find.text('R7'), findsOneWidget);
      expect(vault.writes, 0);
      await t.enterText(fields.at(2), 'R7 read');
      await press(t, tr.claimSave);
      expect(store.journal.questions, hasLength(2));
      expect(store.journal.current(q.id).single.id, r.id);
      expect(find.text('Existing question updated'), findsOneWidget);
      expect(session.drafts, isNotEmpty);
      await press(t, tr.claimChange);
      expect(store.journal.current(q.id).single.previous, r.id);
      expect(
        store.journal.current(q.id).single.text,
        'Existing question updated',
      );
      expect(
        store.journal.revisions.values
            .singleWhere((v) => v.question != q.id)
            .sources
            .single
            .passage
            .text,
        'R7 read',
      );
      expect(session.drafts, isEmpty);
      expect(vault.writes, 2);
    },
  );
  Future<void> showHub(WidgetTester t, DeskSection section) async {
    t.view.physicalSize = const Size(1220, 1050);
    final canvas = GlobalKey<KnowledgeMapState>();
    await t.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: session,
            builder: (_, _) => StudyHub(
              section: section,
              session: session,
              canvas: canvas,
              navigate: (_) {},
              openLesson: (_) {},
              locate: (_) {},
              openTurn: (_, _) {},
              openVault: (_) {},
              weekly: () {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'a slow answer respects reading position and a saved claim stays reachable',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(1100, 640);
      final passage = lesson.sections.last;
      final graph = session.graph(lesson.id);
      for (var i = 0; i < 3; i++) {
        graph.append(
          graph.cursor,
          'Review $i',
          TutorReply('Prior evidence. ' * 10, [passage], true),
        );
      }
      var answer = Completer<String>();
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        LocalTutor.channel,
        (call) async => answer.future,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(LocalTutor.channel, null),
      );
      session.engine.installed = true;
      await launchEditor(
        t,
        (ctx) => showStudyTutor(
          ctx,
          session: session,
          lesson: lesson,
          focus: passage,
          node: null,
          title: tr.agentChat,
          openMap: () {},
          openResearch: () {},
        ),
      );
      final list = find.descendant(
        of: find.byType(TutorPane),
        matching: find.byType(ListView),
      );
      final scroll = t.widget<ListView>(list).controller!;
      await t.enterText(find.byType(TextField), 'Check the receipt');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.drag(list, const Offset(0, 1200));
      await t.pump(const Duration(milliseconds: 500));
      expect(scroll.position.extentAfter, greaterThan(100));
      final top = scroll.offset;
      answer.complete('Read event [S1]. ' * 22);
      await t.pumpAndSettle();
      expect(scroll.offset, closeTo(top, 1));
      await press(t, tr.openAnswer);
      expect(find.text('Check the receipt'), findsOneWidget);
      answer = Completer<String>();
      await t.enterText(find.byType(TextField), 'And the version?');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.drag(list, const Offset(0, 850));
      await t.pumpAndSettle();
      answer.complete('Version [S1].');
      await t.pumpAndSettle();
      expect(find.text(tr.openAnswer), findsOneWidget);
      for (var i = 0; i < 4 && scroll.position.extentAfter > 0; i++) {
        await t.drag(list, const Offset(0, -1050));
        await t.pumpAndSettle();
      }
      expect(scroll.position.extentAfter, lessThan(16));
      expect(find.text(tr.openAnswer), findsNothing);
      await press(t, tr.claimNew);
      await t.enterText(
        find.byType(TextFormField).at(1),
        'Receipt still missing',
      );
      await press(t, tr.claimSave);
      expect(
        t.getBottomRight(find.text(tr.openSavedClaim)).dy,
        lessThanOrEqualTo(t.getBottomRight(list).dy),
      );
    },
  );

  testWidgets(
    'selected local discussion shows the source scope and the saved judgment inside the dialog',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(1024, 800);
      final passage = lesson.sections.last;
      String? opened;
      await launchEditor(
        t,
        (ctx) => showStudyTutor(
          ctx,
          session: session,
          lesson: lesson,
          focus: passage,
          node: null,
          title: tr.agentChat,
          openMap: () {},
          openResearch: () => opened = session.activeInquiry,
        ),
      );
      expect(find.text(tr.agentEmpty), findsNothing);
      expect(find.byType(EditableText), findsOneWidget);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue,
      );
      await t.enterText(find.byType(TextField), '能否确认读过指定版本？');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      final turn = session.graph(lesson.id).turns.values.single;
      expect(turn.reply.passages, isNotEmpty);
      expect(find.text(tr.claimNew), findsOneWidget);
      await press(t, '[S1] ${turn.reply.passages.first.title}');
      expect(find.textContaining(tr.claimSnapshot), findsOneWidget);
      expect(find.text(tr.claimRevision), findsNothing);
      await press(t, tr.claimNew);
      await t.enterText(find.byType(TextFormField).at(1), 'Missing receipt');
      await press(t, tr.claimSave);
      expect(
        store.journal.revisions.values.single.sources.single.passage.text,
        turn.reply.passages.first.text,
      );
      expect(
        find.descendant(
          of: find.byType(TutorPane),
          matching: find.text(tr.journalSaved),
        ),
        findsOneWidget,
      );
      await press(t, tr.openSavedClaim);
      expect(opened, store.journal.questions.keys.single);
      expect(find.byType(TutorPane), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'recording from S2 keeps only that snapshot and the correct turn',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(1100, 870);
      final passages = lesson.sections.take(2).toList();
      final turn = session
          .graph(lesson.id)
          .append(
            null,
            'Check both passages',
            TutorReply('Compare [S1] and [S2]', passages, true),
          );
      await launchEditor(
        t,
        (ctx) => showStudyTutor(
          ctx,
          session: session,
          lesson: lesson,
          focus: null,
          node: null,
          title: tr.agentChat,
          openMap: () {},
        ),
      );
      await press(t, '[S2] ${passages.last.title}');
      await press(t, tr.claimNew);
      await t.enterText(find.byType(TextFormField).at(1), 'Check the receipt');
      await press(t, tr.claimSave);
      final saved = store.journal.revisions.values.single;
      expect(saved.turn, turn.id);
      expect(saved.sources.single.passage.text, passages.last.text);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a short selection through a stored turn compares against its original paragraph',
    (t) async {
      final lesson = await setupDesk(t);
      final passage = lesson.sections.last;
      final p = Passage(
        passage.title,
        passage.text.substring(0, 18),
        passage.url,
        lesson.title,
      );
      final packet = session.prepare(lesson, 'Explain', focus: p);
      expect(packet.sources.first.text, p.text);
      final turn = await session.record(
        AgentRequest.fromJson(packet.toJson()),
        TutorReply('See [S1]', packet.sources, false),
      );
      await launchEditor(t, (ctx) => recordTurn(ctx, session, lesson, turn));
      expect(
        t
            .widget<EditableText>(find.byType(EditableText).at(1))
            .focusNode
            .hasFocus,
        isTrue,
      );
      await t.enterText(find.byType(TextFormField).at(1), 'Need a receipt');
      await press(t, tr.claimSave);
      final saved = store.journal.revisions.values.single.sources.first;
      expect(saved.passage.text, p.text);
      expect(saved.originalDigest, contentDigest(passage.text));
      expect(
        SourceReview.check(saved, session.engine.knowledge, store, null).status,
        SourceStatus.same,
      );
      expect(packet.material, isNot(contains(contentDigest(passage.text))));
      final legacy = ClaimSource(
        p,
        lesson: lesson.id,
        turn: 2,
        originalDigest: contentDigest(p.text),
      );
      expect(
        SourceReview.check(
          legacy,
          session.engine.knowledge,
          store,
          null,
        ).excerptOnly,
        isTrue,
      );
      expect(
        SourceReview.check(
          legacy,
          session.engine.knowledge,
          store,
          null,
        ).status,
        SourceStatus.same,
      );
    },
  );

  testWidgets(
    'a full paragraph through a turn still notices appended text after discussion deletion',
    (t) async {
      final l = await setupDesk(t);
      final original = l.sections.last;
      final packet = session.prepare(l, 'Verify', focus: original);
      final turn = await session.record(
        packet,
        TutorReply('See [S1]', packet.sources, false),
      );
      await launchEditor(t, (ctx) => recordTurn(ctx, session, l, turn));
      await t.enterText(find.byType(TextFormField).at(1), 'Review the clause');
      await press(t, tr.claimSave);
      final source = store.journal.revisions.values.single.sources.first;
      store.graphs.clear();
      l.sections.last = Passage(
        original.title,
        '${original.text} Changed scope.',
        original.url,
      );
      final review = SourceReview.check(
        source,
        session.engine.knowledge,
        store,
        null,
      );
      expect(review.status, SourceStatus.changed);
      expect(review.excerptOnly, isFalse);
    },
  );

  testWidgets(
    'discussion keeps the original answer with its correction across other topics',
    (t) async {
      final lesson = await setupDesk(t);
      const discussion = 'wiki|inquiry|q';
      final graph = session.graph(discussion);
      const answer = TutorReply('Reply', [], false);
      final first = graph.append(null, 'First question', answer);
      graph.append(null, 'Older topic', answer);
      graph.append(null, 'Newer topic', answer);
      final next = graph.append(first.id, 'Check that answer', answer);
      final course = session.graph(lesson.id);
      final cited = course.append(null, 'Related reading', answer);
      course.append(null, 'Unrelated reading', answer);
      final now = DateTime.utc(2026);
      store.journal = const ResearchJournal().update(
        inquiry: Inquiry(id: 'q', title: 'Claim', updated: now),
        revision: ClaimRevision(
          id: 'r',
          claim: 'a',
          question: 'q',
          created: now,
          text: 'My view',
          discussion: discussion,
          turn: next.id,
          sources: [
            ClaimSource(
              lesson.sections.last,
              lesson: lesson.id,
              turn: cited.id,
            ),
          ],
        ),
      );
      session.activeInquiry = 'q';
      await showHub(t, DeskSection.research);
      await press(t, tr.claimDiscussion);
      double y(String label) => t.getTopLeft(find.text(label)).dy;
      expect(y('First question'), lessThan(y('Check that answer')));
      expect(y('Check that answer'), lessThan(y('Newer topic')));
      expect(y('Newer topic'), lessThan(y('Older topic')));
      expect(find.text('#1 → #4'), findsOneWidget);
      expect(find.text('#1 · ${lesson.title}'), findsOneWidget);
      expect(find.text('Related reading'), findsOneWidget);
      expect(find.text('Unrelated reading'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'identical quotes from two editions keep their own location, challenge, and draft',
    (t) async {
      final lesson = await setupDesk(t);
      final now = DateTime.utc(2026);
      final q = Inquiry(id: 'q', title: 'Which receipt?', updated: now);
      const line = 'Read complete.';
      const latest = Passage('Receipt', 'Read complete. Request v3.');
      lesson.sections.first = latest;
      ClaimSource quote(Passage p, String note) => ClaimSource(
        p,
        lesson: lesson.id,
      ).describe(EvidenceUse.supports, note, line);
      final old = quote(
        const Passage('Receipt', 'Read complete. Request v2.'),
        'v2 note',
      );
      final fresh = quote(latest, 'v3 note');
      final r = ClaimRevision(
        id: 'c',
        claim: 'c',
        question: q.id,
        created: now,
        text: 'Did we read v3?',
        sources: [old, fresh],
      );
      store.journal = store.journal.update(inquiry: q, revision: r);
      session.activeInquiry = q.id;
      final graph = session.graph('wiki|inquiry|q');
      await showHub(t, DeskSection.research);
      await press(t, '[2] ${tr.claimSupport} · Receipt');
      final reopened = StudyPosition.fromJson(store.position!.toJson());
      expect(
        reopened
            .source(ResearchJournal.fromJson(store.journal.toJson()))
            ?.reason,
        fresh.reason,
      );
      expect(find.text(tr.hubReadingMark), findsOneWidget);
      expect(
        StudyPosition(
          question: q.id,
          revision: r.id,
          excerpt: old.excerptKey,
        ).source(store.journal),
        isNull,
      );
      await press(t, tr.claimChallengeSnapshot);
      Passage focus() => t.widget<TutorPane>(find.byType(TutorPane)).evidence!;
      final previous = focus();
      final editor = find.descendant(
        of: find.byType(TutorPane),
        matching: find.byType(TextField),
      );
      final reply = Completer<String>();
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        LocalTutor.channel,
        (_) async => reply.future,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(LocalTutor.channel, null),
      );
      session.engine.installed = true;
      await t.enterText(editor, 'Request v2?');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.enterText(editor, 'Only for v2');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await t.tap(find.text(tr.claimChallenge));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Request v2?'), findsNothing);
      expect(find.text(tr.otherReplyPending), findsOneWidget);
      expect(t.widget<TextField>(editor).controller!.text, contains(r.text));
      await t.enterText(editor, 'Only for v3');
      reply.complete('v2 [S1]');
      await t.pumpAndSettle();
      final prior = graph.turns.values.single;
      expect(prior.reply.text, 'v2 [S1]');
      expect(graph.cursor, isNull);
      expect(find.text(tr.otherReplyPending), findsNothing);
      expect(find.text('Request v2?'), findsNothing);
      expect(t.widget<TextField>(editor).controller!.text, 'Only for v3');
      expect(
        session
            .prepare(
              t.widget<TutorPane>(find.byType(TutorPane)).lesson,
              'And v3?',
              focus: focus(),
            )
            .history,
        isEmpty,
      );
      expect(challengeSource(r, focus())?.reason, fresh.reason);
      expect(challengeSource(r, old.passage), isNull);
      expect(focus().paragraphDigest, fresh.originalDigest);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await press(t, tr.claimChallengeSnapshot);
      expect(graph.cursor, prior.id);
      expect(find.text('Only for v2'), findsOneWidget);
      await press(t, '[S1] Receipt');
      Finder note(String text) => find.descendant(
        of: find.byType(DeskDialog),
        matching: find.text(text),
      );
      expect(note(old.reason), findsOneWidget);
      expect(note(fresh.reason), findsNothing);
      final request = session.prepare(
        t.widget<TutorPane>(find.byType(TutorPane)).lesson,
        'Check',
        focus: previous,
      );
      expect(request.material, isNot(contains(old.paragraphDigest)));
      expect(request.material, isNot(contains(old.reason)));
      expect(request.material, isNot(contains('Request v3.')));
    },
  );

  testWidgets(
    'challenge resumes only its own evidence, revises the right claim and never cites a judgment',
    (t) async {
      final lesson = await setupDesk(t);
      final now = DateTime.utc(2026);
      final q = Inquiry(id: 'q', title: 'Private question title', updated: now);
      final source = ClaimSource(
        lesson.sections.last,
        lesson: lesson.id,
        use: EvidenceUse.supports,
        reason: 'Version and event',
      );
      ClaimRevision claim(String id, int i, List<ClaimSource> sources) =>
          ClaimRevision(
            id: id,
            claim: id,
            question: q.id,
            text: 'Judgment $id',
            created: now.add(Duration(seconds: i)),
            sources: sources,
          );
      store.journal = const ResearchJournal()
          .update(inquiry: q, revision: claim('A', 0, [source]))
          .update(revision: claim('B', 1, []));
      session.activeInquiry = q.id;
      final graph = session.graph('wiki|inquiry|q');
      final request = session.prepare(
        Lesson.evidence(EvidenceStudy('wiki|inquiry|q', q.title, [])),
        'Check the excerpt',
        focus: source.passage,
        nodeId: 'claim/A',
      );
      final bare = request.select([], withHistory: false);
      expect(bare.node, 'claim/A');
      expect(bare.focus, isNull);
      expect(bare.material, isNot(contains(source.passage.text)));
      expect(bare.material, isNot(contains('claim/A')));
      expect(request.sourceText, contains(source.passage.title));
      expect(request.material, isNot(contains(q.title)));
      final earlier = graph.append(
        null,
        'Existing A',
        TutorReply('Evidence [S1]', [source.passage], true),
        nodeId: 'claim/A',
        evidence: source.passage,
      );
      await showHub(t, DeskSection.research);
      final challenges = find.text(tr.claimChallenge);
      final editor = find.descendant(
        of: find.byType(TutorPane),
        matching: find.byType(TextField),
      );
      String draft() => t.widget<TextField>(editor).controller!.text;
      Future<void> openChallenge(Finder target) async {
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await openChallenge(challenges.first);
      expect(draft(), contains('Judgment B'));
      expect(find.text(tr.agentEmpty), findsNothing);
      expect(find.text(tr.noAttachedEvidence), findsOneWidget);
      expect(graph.cursor, isNull);
      expect(t.widget<TutorPane>(find.byType(TutorPane)).evidence, isNull);
      await t.tap(find.byTooltip(tr.reviewAgentRequest));
      await t.pumpAndSettle();
      expect(find.text(tr.agentQuestion), findsOneWidget);
      expect(find.text('${tr.agentTopic} · ${q.title}'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DeskDialog),
          matching: find.text(tr.noAttachedEvidence),
        ),
        findsOneWidget,
      );
      expect(find.byType(CheckboxListTile), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await openChallenge(challenges.last);
      expect(graph.cursor, earlier.id);
      expect(draft(), isEmpty);
      expect(
        find.descendant(
          of: find.byType(TutorPane),
          matching: find.text(tr.claimRevision),
        ),
        findsOneWidget,
      );
      await press(t, '[S1] ${source.passage.title}');
      Finder inSnapshot(String label) => find.descendant(
        of: find.byType(DeskDialog),
        matching: find.text(label),
      );
      expect(inSnapshot(tr.claimNew), findsOneWidget);
      expect(inSnapshot(tr.claimRevision), findsOneWidget);
      expect(
        inSnapshot('${tr.claimUse} · ${evidenceLabel(source.use)}'),
        findsOneWidget,
      );
      expect(inSnapshot(source.reason), findsOneWidget);
      expect(request.material, isNot(contains(source.reason)));
      await press(t, tr.claimRevision);
      expect(find.text('Judgment A'), findsWidgets);
      expect(find.text('Version and event'), findsOneWidget);
      await t.enterText(
        find.byType(TextFormField).first,
        'A after checking the version',
      );
      await press(t, tr.claimChange);
      final revision = store.journal
          .current(q.id)
          .singleWhere((r) => r.claim == 'A');
      expect(revision.previous, 'A');
      expect(revision.discussion, 'wiki|inquiry|q');
      expect(revision.turn, earlier.id);
      expect(revision.sources.single.reason, source.reason);
      expect(revision.sources.single.lesson, lesson.id);
      expect(revision.text, 'A after checking the version');
      await press(t, tr.openSavedClaim);
      await openChallenge(challenges.first);
      expect(graph.cursor, isNull);
      expect(draft(), contains(revision.text));
      expect(graph.turns[earlier.id], earlier);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'challenge drafts follow the exact revision and excerpt across theme switches',
    (t) async {
      await setupDesk(t);
      final now = DateTime.utc(2026);
      final q = Inquiry(id: 'q', title: 'Report', updated: now);
      ClaimRevision claim(String id, int i) => ClaimRevision(
        id: id,
        claim: id,
        question: q.id,
        text: 'claim $id',
        created: now.add(Duration(seconds: i)),
        sources: [ClaimSource(Passage('Title $id', 'text $id'))],
      );
      store.journal = const ResearchJournal()
          .update(inquiry: q, revision: claim('A', 0))
          .update(revision: claim('B', 1));
      session.activeInquiry = q.id;
      await showHub(t, DeskSection.research);
      final challenge = find.text(tr.claimChallenge);
      final editor = find.byType(TextField).last;
      String text() => t.widget<TextField>(editor).controller!.text;
      Future<void> show(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Future<void> back() async {
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
      }

      await show(challenge.last);
      await t.enterText(editor, 'A only');
      appearance.value = ThemeMode.dark;
      await t.pumpAndSettle();
      expect(text(), 'A only');
      await back();
      await show(challenge.first);
      expect(
        t.widget<TutorPane>(find.byType(TutorPane)).evidence!.title,
        'Title B',
      );
      expect(text(), contains('claim B'));
      await t.enterText(editor, 'B only');
      await back();
      await show(challenge.last);
      expect(text(), 'A only');
      await back();
    },
  );

  for (final linked in [true, false]) {
    testWidgets(
      'self-review revises exactly one of two claims and links both ways (problem=$linked)',
      (t) async {
        await setupDesk(t);
        t.view.physicalSize = const Size(1200, 1050);
        final now = DateTime.utc(2026);
        final q = Inquiry(
          id: 'q',
          title: 'Which request?',
          lesson: 'boundary',
          updated: now,
        );
        ClaimRevision rev(String id) => ClaimRevision(
          id: id,
          claim: id,
          question: 'q',
          text: 'View $id',
          created: now,
        );
        store.journal = const ResearchJournal()
            .update(inquiry: q, revision: rev('A'))
            .update(revision: rev('B'));
        await launchEditor(
          t,
          (ctx) =>
              practice(ctx, session, 'boundary', inquiry: linked ? 'q' : null),
        );
        expect(find.text('View B'), findsNothing);
        await t.enterText(find.byType(TextField), 'Old answer');
        await press(t, tr.practiceSubmit);
        await mark(t, 0);
        await mark(t, 1, false);
        await mark(t, 2);
        await t.enterText(find.byType(TextField), 'Correction');
        await press(t, tr.practiceSave);
        await press(t, tr.claimRevision);
        await press(t, 'View B');
        expect(
          find.textContaining('Correction', findRichText: true),
          findsWidgets,
        );
        await t.enterText(find.byType(TextFormField).first, 'New B');
        await press(t, tr.claimPreview);
        expect(find.textContaining('View B', findRichText: true), findsWidgets);
        await press(t, tr.close);
        await press(t, tr.claimChange);
        expect(find.text(tr.practiceKeep), findsNothing);
        expect(find.text(tr.practiceUnset), findsNothing);
        expect(store.journal.current('q').length, 2);
        expect(
          store.journal.current('q').firstWhere((r) => r.claim == 'B').previous,
          'B',
        );
        expect(
          store.journal.current('q').firstWhere((r) => r.claim == 'A').text,
          'View A',
        );
        await press(t, tr.close);
        await store.reloadVault();
        final a = store.journal.attempts.values.single;
        final r = store.journal.current('q').firstWhere((r) => r.claim == 'B');
        expect(r.toJson()['attempt'], a.id);
        await launchEditor(
          t,
          (ctx) => practice(
            ctx,
            session,
            'boundary',
            inquiry: a.question,
            inspect: a,
          ),
        );
        expect(find.textContaining('New B', findRichText: true), findsWidgets);
        await press(t, tr.close);
        session.activeInquiry = 'q';
        await showHub(t, DeskSection.research);
        final link = find.text(tr.practiceHistory);
        await t.scrollUntilVisible(
          link,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await press(t, tr.practiceHistory);
        expect(find.text('Old answer'), findsWidgets);
        expect(find.text('Correction'), findsWidgets);
      },
    );
  }
  testWidgets(
    'starting a topic with the same evidence keeps my unsent question',
    (t) async {
      final l = await setupDesk(t);
      final p = l.sections.last;
      final graph = session.graph(l.id);
      graph.append(null, 'Did it work?', TutorReply('Check [S1]', [p], false));
      await launchEditor(
        t,
        (ctx) => showStudyTutor(
          ctx,
          session: session,
          lesson: l,
          focus: p,
          node: null,
          title: tr.agentChat,
          openMap: () {},
        ),
      );
      const draft = 'Maybe I should start a separate question?';
      await t.enterText(find.byType(TextField), draft);
      await t.tap(find.byTooltip(tr.agentNewEvidenceTopic));
      await t.pumpAndSettle();
      expect(graph.cursor, isNull);
      expect(graph.turns, hasLength(1));
      expect(find.text(draft), findsOneWidget);
      expect(session.tutorDrafts.values.single, draft);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue,
      );
    },
  );

  testWidgets(
    'returning from Today opens the exact revision even after a newer claim was saved',
    (t) async {
      final l = await setupDesk(t);
      final now = DateTime.utc(2026);
      final q = Inquiry(id: 'q', title: 'Version?', updated: now, lesson: l.id);
      final source = ClaimSource(l.sections.first, lesson: l.id);
      final old = ClaimRevision(
        id: 'v1',
        question: q.id,
        claim: 'v1',
        created: now,
        text: 'Original reading',
        sources: [source],
      );
      final newer = ClaimRevision(
        id: 'v2',
        question: q.id,
        claim: 'v1',
        previous: 'v1',
        created: now.add(const Duration(hours: 1)),
        text: 'Later reading',
        sources: [source],
      );
      store.journal = store.journal
          .update(inquiry: q, revision: old)
          .update(inquiry: q, revision: newer);
      store.position = StudyPosition(
        question: q.id,
        revision: old.id,
        excerpt: source.excerptKey,
        tab: InquiryTab.evidence,
      );
      session = StudyController(store, session.engine);
      await showHub(t, DeskSection.research);
      expect(
        find.descendant(
          of: find.byType(SelectionArea),
          matching: find.text(old.text),
        ),
        findsOneWidget,
      );
      await showHub(t, DeskSection.today);
      await press(t, q.title);
      await showHub(t, DeskSection.research);
      expect(
        find.descendant(
          of: find.byType(SelectionArea),
          matching: find.text(old.text),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(SelectionArea),
          matching: find.text(newer.text),
        ),
        findsNothing,
      );
      expect(store.position?.tab, InquiryTab.history);
      expect(store.position?.excerpt, source.excerptKey);
    },
  );

  testWidgets(
    'evidence shows the localized excerpt type once without rewriting the source',
    (t) async {
      await setupDesk(t);
      language.value = const Locale('zh');
      final now = DateTime.utc(2026);
      final question = Inquiry(id: 'r7', title: 'When?', updated: now);
      const source = ClaimSource(
        Passage(
          'R7',
          'At 12:05',
          'https://example.org/read',
          '手动摘录 · example.org',
        ),
        kind: 'manual',
        use: EvidenceUse.supports,
      );
      final revision = ClaimRevision(
        id: 'c',
        claim: 'c',
        question: question.id,
        text: '12:05',
        created: now,
        sources: [source],
      );
      store.journal = store.journal.update(
        inquiry: question,
        revision: revision,
      );
      session.activeInquiry = question.id;
      await showHub(t, DeskSection.research);
      await press(t, tr.claimEvidence);
      expect(find.text('支持 · 手动摘录 · example.org · R7'), findsOneWidget);
      language.value = const Locale('en');
      await t.pumpAndSettle();
      expect(
        find.text('Supports · Learner-selected excerpt · example.org · R7'),
        findsOneWidget,
      );
      expect(tr.hubEvidenceCount(1), '1 source');
      expect(tr.hubEvidenceCount(2), '2 sources');
      expect(find.textContaining('1 source'), findsOneWidget);
      expect(tr.savedTurns(1), '1 saved turn');
      expect(tr.savedTurns(2), '2 saved turns');
      expect(
        tr.snapshot('Friday', 1, 2, 1),
        'Snapshot Friday · 1 question · 2 methods · 1 paper',
      );
      expect(find.text(tr.claimWithdraw), findsNothing);
      expect(find.text(tr.hubPickTitle), findsOneWidget);
      expect(
        store.journal.revisions['c']!.sources.single.passage.origin,
        '手动摘录 · example.org',
      );
    },
  );

  testWidgets(
    'a changed source can be reviewed, revised and cleared from Today without losing the earlier text',
    (t) async {
      final lesson = await setupDesk(t);
      final now = DateTime.utc(2026);
      final q = Inquiry(
        id: 'check',
        title: 'When did R7 finish?',
        updated: now,
      );
      final old = Passage(lesson.sections.last.title, 'R7 read v3 at 12:05.');
      final fresh = Passage(old.title, 'R7 read v3 at 12:07.');
      final claim = ClaimRevision(
        id: 'r',
        claim: 'r',
        question: q.id,
        created: now,
        text: '12:05',
        sources: [
          ClaimSource(old, lesson: lesson.id, use: EvidenceUse.supports),
        ],
      );
      lesson.sections.last = fresh;
      store.journal = store.journal.update(inquiry: q, revision: claim);
      await showHub(t, DeskSection.today);
      await press(t, q.title);
      await showHub(t, DeskSection.research);
      expect(find.text(old.text), findsOneWidget);
      expect(find.text(fresh.text), findsOneWidget);
      expect(find.text(tr.claimRevision), findsNothing);
      await press(t, tr.claimChallengeSnapshot);
      expect(find.text(tr.claimEarlierHint), findsOneWidget);
      expect(
        t.widget<TutorPane>(find.byType(TutorPane)).evidence?.text,
        old.text,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text(tr.hubSnooze), findsOneWidget);
      await press(t, tr.hubSnooze);
      final tomorrow = reviewDay(DateTime.now(), 1);
      expect(find.text('${tr.practiceReviewDate} · $tomorrow'), findsOneWidget);
      expect(find.text(tr.claimIgnore), findsNothing);
      await store.reloadVault();
      await showHub(t, DeskSection.research);
      expect(find.text('${tr.practiceReviewDate} · $tomorrow'), findsOneWidget);
      await press(t, tr.hubResumeReview);
      expect(store.journal.questions[q.id]!.dismissed, isEmpty);
      await press(t, tr.claimIgnore);
      expect(find.text(tr.hubVersionIgnored), findsOneWidget);
      expect(find.text(tr.hubSnooze), findsNothing);
      await press(t, tr.hubResumeReview);
      expect(store.journal.questions[q.id]!.updated, now);
      expect(find.text(tr.hubSnooze), findsOneWidget);
      await press(t, tr.claimUpdate);
      await t.enterText(find.byType(TextFormField).first, '12:07');
      await press(t, tr.claimChange);
      expect(
        store.journal.current(q.id).single.sources.single.passage.text,
        fresh.text,
      );
      expect(
        store.journal.revisions['r']!.sources.single.passage.text,
        old.text,
      );
      expect(find.text(tr.claimUpdate), findsNothing);
      await press(t, tr.claimLatest);
      expect(find.text(tr.claimRevision), findsOneWidget);
      expect(find.text(tr.claimWithdraw), findsOneWidget);
      await showHub(t, DeskSection.today);
      expect(find.text(tr.claimReview), findsNothing);
    },
  );

  testWidgets(
    'research keeps the selected question in the right list and lets me cancel a withdrawal',
    (t) async {
      final lesson = await setupDesk(t);
      final now = DateTime.utc(2026);
      final q = Inquiry(
        id: 'q',
        title: 'Read receipt?',
        updated: now,
        lesson: lesson.id,
      );
      final claim = ClaimRevision(
        id: 'c',
        question: 'q',
        claim: 'c',
        created: now,
        text: 'Visible fact',
        sources: [ClaimSource(lesson.sections.first, lesson: lesson.id)],
      );
      store.journal = store.journal.update(inquiry: q, revision: claim);
      session.activeInquiry = q.id;
      await showHub(t, DeskSection.research);
      expect(find.text(tr.inquiryList), findsOneWidget);
      await press(t, tr.hubOnlyGaps);
      expect(find.text(tr.inquiryEmpty), findsNothing);
      await press(t, tr.inquiryActive);
      await press(t, tr.claimWithdraw);
      expect(store.journal.current(q.id).single.withdrawn, isFalse);
      await press(t, tr.cancel);
      expect(vault.writes, 0);
      await press(t, tr.inquiryArchive);
      await showHub(t, DeskSection.research);
      expect(find.text(tr.inquiryEmpty), findsNothing);
      expect(find.text(tr.inquiryRestore), findsOneWidget);
      store.position = StudyPosition(question: q.id);
      await store.save();
      await store.reloadVault();
      session = StudyController(store, session.engine);
      await showHub(t, DeskSection.research);
      expect(find.text(q.title), findsNWidgets(2));
      await press(t, tr.inquiryRestore);
      await showHub(t, DeskSection.research);
      expect(find.text(tr.inquiryNoArchive), findsNothing);
      await press(t, tr.claimWithdraw);
      await press(t, tr.claimWithdraw);
      expect(store.journal.current(q.id).single.withdrawn, isTrue);
      expect(store.journal.history(q.id), hasLength(2));
    },
  );

  testWidgets(
    'practice reached from a question uses its task and keeps that scope after reopening',
    (t) async {
      final course = await setupDesk(t);
      final q = Inquiry(
        id: 'readQ',
        title: 'A private hypothesis',
        lesson: course.id,
        goal: 'Verify R7',
        goalTask: 'receipt',
        updated: DateTime.utc(2026),
      );
      store.journal = store.journal.update(inquiry: q);
      session.activeInquiry = q.id;
      await showHub(t, DeskSection.research);
      await press(t, tr.openLesson);
      expect(store.position?.question, q.id);
      expect(store.position?.lesson, course.id);
      await store.save();
      await store.reloadVault();
      session = StudyController(store, session.engine);
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: Reader(
              session: session,
              lesson: course,
              index: 0,
              done: false,
              onComplete: () {},
              onNote: () {},
              onNext: null,
              discuss: (_) {},
              openConcept: (_) {},
              returnToInquiry: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await press(t, tr.practiceStart);
      expect(find.text(tr.receiptPrompt), findsOneWidget);
      final title = find.textContaining(q.title);
      expect(
        find.descendant(of: find.byType(Dialog), matching: title),
        findsNothing,
      );
      expect(title.hitTestable(), findsNothing);
      expect(
        t
            .widgetList<ModalBarrier>(find.byType(ModalBarrier))
            .any((barrier) => barrier.color?.a == 1),
        isTrue,
      );
      await t.enterText(find.byType(TextField), 'Observation');
      await press(t, tr.practiceSubmit);
      final a = store.journal.activity.single;
      expect(a.question, q.id);
      expect(a.scenario, 'receipt');
      expect(goalReview(store.journal, q), a);
    },
  );

  testWidgets(
    'the learning page shows the actual next task, lets me choose and preserves both unfinished exercises',
    (t) async {
      final course = await setupDesk(t);
      await showHub(t, DeskSection.learning);
      expect(
        find.textContaining('${tr.practiceUpNext} · ${tr.practiceRead}'),
        findsOneWidget,
      );
      await t.tap(find.text(tr.practicePick).first);
      await t.pumpAndSettle();
      await press(t, tr.practiceReceipt);
      expect(find.text(tr.receiptPrompt), findsOneWidget);
      await t.enterText(find.byType(TextField), 'First receipt');
      await press(t, tr.practiceSubmit);
      await press(t, tr.close);
      await showHub(t, DeskSection.learning);
      await t.tap(find.text(tr.practicePick).first);
      await t.pumpAndSettle();
      await press(t, tr.practiceRead);
      expect(find.text(tr.readPrompt), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Read log');
      await press(t, tr.practiceSubmit);
      await press(t, tr.close);
      await store.reloadVault();
      await showHub(t, DeskSection.today);
      expect(
        store.journal.latest.where((a) => a.lesson == course.id),
        hasLength(2),
      );
      await t.tap(find.textContaining(tr.practiceReceipt));
      await t.pumpAndSettle();
      expect(find.text('First receipt'), findsOneWidget);
      expect(find.text('Read log'), findsNothing);
      await press(t, tr.close);
      final read = store.journal.activity.firstWhere(
        (a) => a.first == 'Read log',
      );
      store.journal = store.journal.update(
        attempt: read.review(due: null, marks: [true, true, true]),
      );
      await showHub(t, DeskSection.learning);
      final resume = find.textContaining(
        '${tr.practiceResume} · ${tr.practiceReceipt}',
      );
      expect(resume, findsOneWidget);
      await t.tap(resume);
      await t.pumpAndSettle();
      expect(find.text('First receipt'), findsOneWidget);
    },
  );

  testWidgets(
    'Today groups two due exercises and the changed source under one question',
    (t) async {
      final lesson = await setupDesk(t);
      final p = lesson.sections.last;
      final now = DateTime.utc(2024);
      final q = Inquiry(
        id: 'q',
        title: 'Need confirmation?',
        updated: now,
        lesson: 'alert-correlation',
      );
      final claim = ClaimRevision(
        id: 'r',
        claim: 'r',
        question: 'q',
        created: now,
        text: 'Unconfirmed',
        sources: [ClaimSource(p, lesson: lesson.id)],
      );
      lesson.sections.last = Passage(p.title, '${p.text} Changes', p.url);
      PracticeAttempt done(String id) {
        final s = scenarios(id).first;
        return PracticeAttempt(
          id: id,
          lesson: id,
          question: 'q',
          scenario: s.id,
          version: 1,
          prompt: s.prompt,
          rubric: s.rubric,
          first: 'A',
          hinted: false,
          created: now,
          due: '2024-02-01',
          marks: [true, true, false],
        );
      }

      store.journal = const ResearchJournal()
          .update(inquiry: q, revision: claim, attempt: done('boundary'))
          .update(attempt: done('alert-correlation'));
      store.position = const StudyPosition(
        question: 'q',
        revision: 'r',
        tab: InquiryTab.history,
      );
      await showHub(t, DeskSection.today);
      expect(find.text(tr.hubReadingMark), findsOneWidget);
      expect(find.text(q.title), findsOneWidget);
      expect(find.text(tr.claimReview), findsOneWidget);
      expect(find.textContaining(tr.practiceRead), findsWidgets);
      expect(find.textContaining(tr.practiceFeeds), findsWidgets);
      expect(find.byTooltip(tr.practiceReviewDate), findsNWidgets(2));
      await t.tap(find.byTooltip(tr.practiceReviewDate).first);
      await t.pumpAndSettle();
      await press(t, tr.practiceTomorrow);
      store.position = const StudyPosition(
        question: 'q',
        tab: InquiryTab.history,
      );
      await showHub(t, DeskSection.today);
      await press(t, tr.hubReadingMark);
      expect(store.position?.tab, InquiryTab.history);
      expect(store.position?.revision, isNull);
      expect(find.text(q.title), findsOneWidget);
      expect(find.text(tr.claimReview), findsOneWidget);
      expect(find.byTooltip(tr.practiceReviewDate), findsOneWidget);
    },
  );

  testWidgets(
    'startup finds a version in an intervening cached week without network or expansion',
    (t) async {
      await setupDesk(t);
      final shelf = _Archive();
      final k = KnowledgeIndex();
      shelf.items.last.indexPapers(k);
      final paper = k.archives.values.single.papers.single;
      final source = ClaimSource(paper.passages.first, lesson: paper.id);
      final now = DateTime.utc(2026);
      store.journal = const ResearchJournal().update(
        inquiry: Inquiry(id: 'q', title: 'Version?', updated: now),
        revision: ClaimRevision(
          id: 'r',
          claim: 'r',
          question: 'q',
          text: 'Old',
          created: now,
          sources: [source],
        ),
      );
      final map = GlobalKey<KnowledgeMapState>();
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: KnowledgeMap(
              key: map,
              index: session.engine.knowledge,
              store: store,
              save: () async {},
              open: (l, [p]) async {},
              busy: false,
              active: false,
              initialQuery: '',
              weeklySource: shelf,
              documentSource: _NoDocs(),
              openTopic: (a, b, [v]) {},
              openTurn: (_) {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final check = SourceReview.check(
        source,
        session.engine.knowledge,
        store,
        map.currentState!.graph,
      );
      expect(check.status, SourceStatus.version);
      expect(check.current?.lesson, endsWith('2611.12345v2'));
      await map.currentState!.loadWeeks(compare: true);
      expect(shelf.opened.where((w) => w == '2026-W48').length, 1);
      expect(shelf.online, isFalse);
    },
  );

  testWidgets(
    'a historical citation opens its exact excerpt and remains reachable after relaunch',
    (t) async {
      final lesson = await setupDesk(t);
      final p = lesson.sections.last;
      final start = 4, end = p.text.length > 68 ? 68 : p.text.length;
      final quote = p.text.substring(start, end);
      final basis = ClaimSource(
        Passage(p.title, quote, p.url, lesson.title),
        lesson: lesson.id,
        originalDigest: contentDigest(p.text),
        node: 'lesson/${lesson.id}/passage/${lesson.sections.length - 1}',
      );
      final now = DateTime.utc(2025);
      final q = Inquiry(id: 'q', title: 'Which evidence?', updated: now);
      final prior = ClaimRevision(
        id: 'old',
        question: 'q',
        claim: 'old',
        text: 'Old interpretation',
        created: now,
        sources: [basis],
      );
      final latest = ClaimRevision(
        id: 'new',
        question: 'q',
        claim: 'old',
        previous: 'old',
        text: 'Current',
        created: now.add(const Duration(days: 1)),
      );
      store.journal = const ResearchJournal()
          .update(inquiry: q, revision: prior)
          .update(revision: latest);
      await store.save();
      session.activeInquiry = q.id;
      t.view.physicalSize = const Size(1024, 1000);
      Lesson? opened;
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: StudyHub(
              session: session,
              section: DeskSection.research,
              canvas: GlobalKey<KnowledgeMapState>(),
              navigate: (_) {},
              openLesson: (l) => opened = l,
              locate: (_) {},
              openTurn: (_, _) {},
              openVault: (_) {},
              weekly: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await press(t, tr.claimHistory);
      await press(t, tr.claimOpenSource);
      expect(opened?.id, lesson.id);
      await store.settled;
      expect(vault.data['position']['excerpt'], basis.excerptKey);
      expect(vault.data['position'].toString(), isNot(contains(quote)));
      await store.reloadVault();
      session = StudyController(store, session.engine);
      expect(session.activeInquiry, q.id);
      Passage? discussed;
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: Reader(
              session: session,
              lesson: lesson,
              index: 0,
              done: false,
              onComplete: () {},
              onNote: () {},
              onNext: null,
              discuss: (p) => discussed = p,
              openConcept: (_) {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final highlight = find.byKey(ValueKey('quote/${basis.excerptKey}'));
      expect(highlight, findsOneWidget);
      expect(t.getRect(highlight).top, inInclusiveRange(0, 990));
      await press(t, tr.discussPassage);
      expect(discussed?.text, quote);
      await showHub(t, DeskSection.research);
      expect(find.text(quote, findRichText: true), findsWidgets);
      expect(find.text('Old interpretation', findRichText: true), findsWidgets);
    },
  );

  testWidgets(
    'claim preview includes the target and the folded review plan before saving',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(720, 660);
      await launchEditor(
        t,
        (ctx) => editResearch(ctx, session, lesson: lesson.id),
      );
      final fields = find.byType(TextFormField);
      await t.enterText(fields.first, 'Which request?');
      await t.enterText(fields.at(1), 'Check its receipt');
      await press(t, tr.claimDetails);
      await t.enterText(fields.last, 'Compare versions');
      await t.pumpAndSettle();
      await t.enterText(fields.at(fields.evaluate().length - 2), 'Verify R7');
      await press(t, tr.goalAny);
      await press(t, tr.practiceReceipt);
      await t.enterText(fields.last, '2028-02-29');
      await t.pumpAndSettle();
      await press(t, tr.claimDetails);
      expect(find.text(tr.goalDue), findsNothing);
      await press(t, tr.claimPreview);
      for (final line in [
        '${tr.inquiryTitle} · Which request?',
        '${tr.inquiryCourse} · ${lesson.title}',
        '${tr.inquiryGoal} · Compare versions',
        '${tr.goalCriterion} · Verify R7',
        '${tr.goalTask} · ${tr.practiceReceipt}',
        '${tr.goalReviewOn} · 2028-02-29',
      ]) {
        expect(find.textContaining(line, findRichText: true), findsOneWidget);
      }
      expect(vault.writes, 0);
      await press(t, tr.close);
      await press(t, tr.claimSave);
      final q = store.journal.questions.values.single;
      expect(
        (q.title, q.lesson, q.goal, q.criterion, q.goalTask, q.goalDue),
        (
          'Which request?',
          lesson.id,
          'Compare versions',
          'Verify R7',
          'receipt',
          '2028-02-29',
        ),
      );
    },
  );

  testWidgets('hiding extra fields cannot submit an invalid reminder', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1200, 1170);
    addTearDown(t.view.reset);
    await open(t, (ctx) => editResearch(ctx, session));
    final fields = find.byType(TextFormField);
    await t.enterText(fields.first, 'What happened?');
    await t.enterText(fields.at(1), 'It is unclear');
    await press(t, tr.claimDetails);
    await t.enterText(fields.last, 'Verify the document');
    await t.pumpAndSettle();
    await t.enterText(fields.last, '2027-02-29');
    await t.pumpAndSettle();
    await press(t, tr.claimDetails);
    expect(find.text(tr.goalDue), findsNothing);
    await press(t, tr.claimSave);
    expect(find.text(tr.goalDateError), findsOneWidget);
    expect(store.journal.questions, isEmpty);
    expect(vault.writes, 0);
  });

  testWidgets(
    'goal date validation keeps the chosen case and typed criterion',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(720, 660);
      await launchEditor(
        t,
        (ctx) => editResearch(
          ctx,
          session,
          questionOnly: true,
          goal: true,
          lesson: lesson.id,
        ),
      );
      final fields = find.byType(TextFormField);
      await t.enterText(fields.first, 'Question for V3');
      await t.enterText(fields.at(2), 'Match the version');
      await t.enterText(fields.at(3), 'Verify R7');
      await press(t, tr.goalAny);
      await press(t, tr.practiceReceipt);
      await t.enterText(fields.last, '2027-02-29');
      await press(t, tr.journalSave);
      expect(find.text(tr.goalDateError), findsOneWidget);
      expect(store.journal.questions, isEmpty);
      await t.enterText(fields.last, '2028-02-29');
      await t.pumpAndSettle();
      expect(find.text(tr.goalDateError), findsNothing);
      await press(t, tr.journalSave);
      final q = store.journal.questions.values.single;
      expect(q.goalDue, '2028-02-29');
      expect(q.criterion, 'Verify R7');
      expect(q.goalTask, 'receipt');
      expect(q.goal, 'Match the version');
      expect(q.lesson, 'boundary');
    },
  );
  testWidgets(
    'two learning goals in one course use their own scenario, check and due date',
    (t) async {
      final lesson = await setupDesk(t);
      final now = DateTime.utc(2024);
      Inquiry goal(String id, String task, String date) => Inquiry.fromJson({
        ...Inquiry(
          id: id,
          title: 'Goal $id',
          goal: 'Prove $id',
          lesson: lesson.id,
          updated: now,
        ).toJson(),
        'goalTask': task,
        'goalDue': date,
        'criterion': 'Require $id',
      });
      final a = goal('A', 'read', '2024-01-01'),
          b = goal('B', 'receipt', '2035-01-01');
      final s = scenarios(lesson.id).first;
      final submitted = PracticeAttempt(
        id: 'first',
        question: 'A',
        lesson: lesson.id,
        scenario: s.id,
        version: 1,
        prompt: s.prompt,
        rubric: s.rubric,
        first: 'A',
        hinted: false,
        created: now,
        marks: [true, true, true],
      );
      store.journal = const ResearchJournal()
          .update(inquiry: a, attempt: submitted)
          .update(inquiry: b);
      await showHub(t, DeskSection.learning);
      expect(find.textContaining('Require A'), findsWidgets);
      expect(goalStatus(store.journal, a), isNot(contains(tr.goalDue)));
      expect(goalStatus(store.journal, a), contains(tr.practiceFirst));
      expect(find.textContaining('Require B'), findsWidgets);
      expect(find.textContaining('2035-01-01'), findsWidgets);
      expect(find.textContaining(tr.practiceUnverified), findsWidgets);
      expect(find.textContaining(tr.practiceMet), findsWidgets);
      await press(t, tr.practiceReceipt);
      expect(find.text(tr.receiptPrompt), findsOneWidget);
      await t.enterText(find.byType(TextField), 'B answer');
      await press(t, tr.practiceSubmit);
      expect(store.journal.activity.first.question, 'B');
      expect(store.journal.activity.first.scenario, 'receipt');
      await press(t, tr.close);
      await showHub(t, DeskSection.today);
      expect(find.text('Goal B'), findsOneWidget);
    },
  );

  Future<void> browse(
    WidgetTester t,
    DeskSection initial, {
    ValueChanged<String>? locate,
    _Archive? archive,
    DocumentSource? docs,
  }) async {
    t.view.physicalSize = const Size(1010, 1280);
    final map = GlobalKey<KnowledgeMapState>();
    var section = initial;
    await t.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, refresh) => Stack(
              fit: StackFit.expand,
              children: [
                if (archive != null)
                  Offstage(
                    offstage: true,
                    child: KnowledgeMap(
                      key: map,
                      index: session.engine.knowledge,
                      store: store,
                      save: () async {},
                      open: (l, [p]) async {},
                      busy: false,
                      active: false,
                      initialQuery: '',
                      weeklySource: archive,
                      documentSource: docs ?? _NoDocs(),
                      openTopic: (a, b, [v]) {},
                      openTurn: (_) {},
                      onSourcesChanged: () => refresh(() {}),
                    ),
                  ),
                StudyHub(
                  section: section,
                  session: session,
                  canvas: map,
                  navigate: (s) => refresh(() => section = s),
                  openLesson: (_) {},
                  locate: locate ?? (_) {},
                  openTurn: (_, _) {},
                  openVault: (_) {},
                  weekly: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'returning to the paper shelf restores offline coverage without opening a report',
    (t) async {
      await setupDesk(t);
      final first = _Archive(), second = _Archive();
      await browse(t, DeskSection.library, archive: first);
      await press(t, tr.hubPapersLabel);
      expect(first.opened.toSet(), hasLength(first.items.length));
      await t.pumpWidget(const SizedBox());
      await browse(t, DeskSection.library, archive: second);
      expect(second.opened.toSet(), hasLength(second.items.length));
      expect(second.online, isFalse);
    },
  );

  testWidgets(
    'a publication version filters same-title sources and opens only the referenced historical revision',
    (t) async {
      await setupDesk(t);
      final archive = _Archive();
      final index = KnowledgeIndex();
      for (final w in archive.items) {
        w.indexPapers(index);
      }
      ClaimSource source(String week) {
        final paper = index.archives[week]!.papers.single;
        return ClaimSource(
          paper.passages.first,
          lesson: paper.id,
          use: EvidenceUse.limits,
        );
      }

      final now = DateTime.utc(2026);
      final q = Inquiry(id: 'q', title: 'What changed?', updated: now);
      final old = ClaimRevision(
        id: 'r1',
        question: 'q',
        claim: 'r1',
        text: 'Old deduction',
        created: now,
        sources: [source('2026-W47')],
      );
      final latest = ClaimRevision(
        id: 'r2',
        previous: 'r1',
        question: 'q',
        claim: 'r1',
        text: 'Another study',
        created: now.add(const Duration(days: 1)),
        sources: [source('2026-W49')],
      );
      store.journal = const ResearchJournal()
          .update(inquiry: q, revision: old)
          .update(revision: latest);
      await browse(t, DeskSection.library, archive: archive);
      await press(t, tr.hubPapersLabel);
      await t.enterText(find.byType(TextField).first, '2611.12345v1');
      await t.pumpAndSettle();
      expect(find.text('A shared heading'), findsOneWidget);
      await press(t, tr.hubReference);
      expect(find.text('Old deduction'), findsOneWidget);
      expect(find.text('Another study'), findsNothing);
      await press(t, 'Old deduction');
      expect(store.position?.revision, 'r1');
      expect(store.position?.excerpt, old.sources.single.excerptKey);
      expect(store.position?.tab, InquiryTab.history);
      expect(find.text('old', findRichText: true), findsOneWidget);
      expect(find.text('new', findRichText: true), findsOneWidget);
      expect(archive.online, isFalse);
    },
  );

  testWidgets(
    'a saved discussion can open the judgment it just wrote without losing the study',
    (t) async {
      final lesson = await setupDesk(t);
      t.view.physicalSize = const Size(816, 760);
      String? opened;
      final study = EvidenceStudy('wiki|qa|test', 'Saved report R7', [
        lesson.sections.first,
      ]);
      store.researchStudies[study.id] = study;
      final turn = session
          .graph(study.id)
          .append(
            null,
            'Read v3?',
            TutorReply('Need a receipt [S1]', study.passages, false),
          );
      // Starting a new topic leaves the saved discussion without an active tip.
      await session.select(study.id, null);
      await launchEditor(
        t,
        (ctx) => Navigator.of(ctx).push<void>(
          MaterialPageRoute(
            builder: (_) => ResearchLibrary(
              session,
              openResearch: () => opened = session.activeInquiry,
              weeklySource: _Archive()..items.clear(),
              readExcerpt: (_) async => null,
            ),
          ),
        ),
      );
      await press(t, study.title);
      expect(find.text('Read v3?'), findsOneWidget);
      expect(session.graph(study.id).cursor, turn.id);
      await press(t, tr.viewDiscussionSources);
      expect(find.text(study.passages.first.text), findsWidgets);
      expect(find.text(tr.discussionSourceHint), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text(tr.discussionSources), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      session
          .graph(study.id)
          .append(
            null,
            'A different topic',
            TutorReply('Other branch', study.passages, false),
          );
      await press(t, study.title);
      expect(find.text('Read v3?'), findsOneWidget);
      expect(find.text('A different topic'), findsNothing);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(LocalTutor.channel, (call) async {
        expect(call.method, 'modelProfile');
        return {'provider': 'openAI', 'enabled': false, 'profiles': {}};
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(LocalTutor.channel, null),
      );
      await t.tap(find.text(session.engine.providerLabel).last);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text(tr.saveSettings), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text(tr.saveSettings), findsNothing);
      await press(t, tr.claimNew);
      await t.enterText(
        find.byType(TextFormField).at(1),
        'Only v3 can be confirmed.',
      );
      await press(t, tr.claimSave);
      expect(store.journal.revisions.values.single.turn, turn.id);
      expect(find.text(tr.openSavedClaim), findsOneWidget);
      await press(t, tr.openSavedClaim);
      expect(find.text('Launch'), findsOneWidget);
      expect(store.researchStudies.containsKey(study.id), isTrue);
      expect(opened, store.journal.questions.keys.single);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'weekly research distinguishes an empty index from an outage and opens papers after a retry',
    (t) async {
      await setupDesk(t);
      final weekly = _Archive()..items.clear();
      t.view.physicalSize = const Size(698, 570);
      await t.pumpWidget(
        WorkbenchApp(
          home: ResearchLibrary(
            session,
            weeklySource: weekly,
            openResearch: () {},
            readExcerpt: (_) async => null,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(tr.archiveFailed), findsNothing);
      expect(find.text(tr.archiveEmpty), findsOneWidget);
      expect(find.text(tr.papers), findsNothing);
      weekly.items.add(
        sample.report('2026-W50', '2611.00002v1', 'Versioned excerpt'),
      );
      await press(t, tr.retry);
      await press(t, tr.papers);
      expect(find.text('A shared heading'), findsOneWidget);
      await press(t, 'A shared heading');
      expect(find.text('Versioned excerpt'), findsOneWidget);
    },
  );

  testWidgets(
    'a document search previews the matched paragraph and opens its section, not the document top',
    (t) async {
      await setupDesk(t);
      final guide = RepositoryDoc(
        'docs/receipt.md',
        '54f6cb11a7bc3fe7f34e88863c222463c2b714af',
        '# Guide\nIntro\n\n## Check the receipt\nRequest R7 needs v3.\n',
      );
      final docs = _LazyDocs();
      docs.files[guide.path] = guide;
      String? located;
      await browse(
        t,
        DeskSection.library,
        archive: _Archive(),
        docs: docs,
        locate: (s) => located = s,
      );
      await press(t, tr.hubFileLabel);
      expect(find.textContaining(guide.sha), findsNothing);
      await t.enterText(find.byType(TextField).first, 'Request R7');
      await t.pumpAndSettle();
      expect(find.textContaining('Request R7 needs v3.'), findsOneWidget);
      await press(t, 'Guide');
      expect(located, 'doc/${guide.path}/${guide.sections.last.key}');
    },
  );

  testWidgets(
    'unloaded repository text can be searched locally on request and retried without bulk loading',
    (t) async {
      await setupDesk(t);
      final docs = _LookupDocs();
      String? located;
      await browse(
        t,
        DeskSection.library,
        archive: _Archive(),
        docs: docs,
        locate: (s) => located = s,
      );
      await press(t, tr.hubFileLabel);
      final input = find.byType(TextField).first;
      await t.enterText(input, 'Body needle');
      await t.pumpAndSettle();
      expect(docs.lookups, isEmpty);
      await press(t, tr.hubSearchBodies);
      expect(find.text(tr.retry), findsOneWidget);
      docs.fail = false;
      await press(t, tr.retry);
      expect(docs.lookups, ['Body needle', 'Body needle']);
      expect(docs.files.values.single.loaded, isFalse);
      await press(t, 'Guide');
      expect(
        located,
        'doc/${_LazyDocs.guide.path}/${_LazyDocs.guide.sections.single.key}',
      );
      await t.pumpWidget(const SizedBox.shrink());
      await browse(t, DeskSection.library, archive: _Archive(), docs: docs);
      expect(find.text('Guide'), findsOneWidget);
      expect(find.textContaining('Body needle in Guide'), findsOneWidget);
      expect(find.textContaining('</p>'), findsNothing);
      expect(docs.lookups, ['Body needle', 'Body needle']);
      await t.enterText(input, 'Different query');
      await t.pumpAndSettle();
      expect(find.text('Guide'), findsNothing);
    },
  );

  testWidgets(
    'learning performance surfaces missed criteria before the course catalog',
    (t) async {
      final l = await setupDesk(t);
      final task = scenarios(l.id).first;
      final a = PracticeAttempt(
        id: 'a',
        lesson: l.id,
        scenario: task.id,
        version: 1,
        prompt: task.prompt,
        rubric: task.rubric,
        first: 'R7',
        hinted: false,
        created: DateTime.utc(2026),
        marks: [false, true, true],
      );
      store.journal = store.journal.update(attempt: a);
      await showHub(t, DeskSection.knowledge);
      await press(t, tr.hubLearningLog);
      final missed = find.textContaining(task.rubric.first);
      expect(missed, findsOneWidget);
      expect(t.getTopLeft(missed).dy, lessThan(600));
      await press(t, tr.practiceStart);
      expect(find.text(tr.exportPrompt), findsOneWidget);
    },
  );

  testWidgets(
    'unloaded document text, retry and exact version references are distinct',
    (t) async {
      await setupDesk(t);
      final lazy = _LazyDocs(), guide = _LazyDocs.guide;
      final p = guide.sections.single, node = 'doc/${guide.path}/${p.key}';
      final q = Inquiry(
        id: 'q',
        title: 'Document evidence',
        updated: DateTime.utc(2026),
      );
      ClaimRevision claim(String id) => ClaimRevision(
        id: id,
        claim: id,
        question: q.id,
        text: 'From $id',
        created: q.updated,
        sources: [
          ClaimSource(
            Passage(p.title, p.text, guide.url),
            lesson: 'wiki|docs|$id|$node',
          ),
        ],
      );
      store.journal = const ResearchJournal()
          .update(inquiry: q, revision: claim('version1'))
          .update(revision: claim('version2'));
      String? located;
      await browse(
        t,
        DeskSection.library,
        archive: _Archive(),
        docs: lazy,
        locate: (s) => located = s,
      );
      await press(t, tr.hubFileLabel);
      final filter = find.byType(TextField).first;
      await t.enterText(filter, 'other keyword');
      await t.pumpAndSettle();
      expect(find.text(tr.hubIndexPartial), findsOneWidget);
      expect(find.text(tr.hubNoMatch), findsNothing);
      await t.tap(find.byTooltip(tr.clearSearch));
      await t.pumpAndSettle();
      expect(session.navigation.search[DeskSection.library] ?? '', isEmpty);
      await t.tap(find.byTooltip(tr.hubLoadBody));
      await t.pumpAndSettle();
      expect(find.byTooltip(tr.retry), findsOneWidget);
      lazy.fail = false;
      await t.tap(find.byTooltip(tr.retry));
      await t.pumpAndSettle();
      await t.enterText(filter, 'Body needle');
      await t.pumpAndSettle();
      expect(find.text(tr.hubIndexPartial), findsNothing);
      expect(find.text(tr.hubImpacted), findsOneWidget);
      await press(t, tr.hubImpacted);
      expect(find.text('From version1'), findsOneWidget);
      expect(find.text('From version2'), findsNothing);
      await press(t, 'From version1');
      expect(store.position?.revision, 'version1');
      await press(t, tr.claimOpenSource);
      expect(located, node);
      expect(store.position?.tab, InquiryTab.evidence);
      DeskSection? back;
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: Column(children: hubLinks(null, session, (s) => back = s)),
          ),
        ),
      );
      await press(t, tr.hubBackClaim);
      expect(back, DeskSection.research);
      expect(session.activeInquiry, 'q');
      expect(store.position?.revision, 'version1');
    },
  );
  testWidgets(
    'library counts revisions and affected claims once across excerpts',
    (t) async {
      final lesson = await setupDesk(t);
      final q = Inquiry(
        id: 'q',
        title: 'Attribution',
        updated: DateTime.utc(2026),
      );
      final sources = [
        for (final p in lesson.sections.take(2))
          ClaimSource(
            Passage(p.title, 'Earlier ${p.title}'),
            lesson: lesson.id,
          ),
      ];
      ClaimRevision version(String id, [String? parent]) => ClaimRevision(
        id: id,
        claim: 'r1',
        previous: parent,
        question: q.id,
        text: 'Read $id',
        created: q.updated,
        sources: sources,
      );
      store.journal = const ResearchJournal()
          .update(inquiry: q, revision: version('r1'))
          .update(revision: version('r2', 'r1'));
      await browse(t, DeskSection.library);
      Finder count(String label, String n) => find.descendant(
        of: find.ancestor(
          of: find.text(label),
          matching: find.byType(ExpansionTile),
        ),
        matching: find.text(n),
      );
      expect(count(tr.hubReference, '2'), findsOneWidget);
      expect(count(tr.hubImpacted, '1'), findsOneWidget);
      await press(t, tr.hubImpacted);
      expect(find.text('Read r2'), findsNWidgets(2));
      expect(find.text('Read r1'), findsNothing);
    },
  );

  testWidgets(
    'library opens a course note in place and never loses unsaved edits on Escape, failure or retry',
    (t) async {
      final l = await setupDesk(t);
      store.notes[l.id] = 'My original note';
      await store.save();
      await showHub(t, DeskSection.library);
      await press(t, tr.hubNotesLabel);
      await press(t, 'My original note');
      final input = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(EditableText),
      );
      expect(input, findsOneWidget);
      expect(t.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, tr.saveNote),
            )
            .onPressed,
        isNull,
      );
      const text = '  R7 读取回执 · v3  ';
      await t.enterText(input, text);
      expect(session.drafts, isNotEmpty);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text(tr.journalDiscard), findsOneWidget);
      await press(t, tr.cancel);
      vault.fail = true;
      await press(t, tr.saveNote);
      expect(find.text(text), findsOneWidget);
      expect(store.notes[l.id], 'My original note');
      expect(session.drafts, isNotEmpty);
      vault.fail = false;
      vault.loseReply = true;
      await press(t, tr.saveNote);
      expect(input, findsNothing);
      expect(session.drafts, isEmpty);
      expect(vault.writes, 2);
      await store.reloadVault();
      expect(store.notes[l.id], text);
    },
  );

  testWidgets(
    'an edited course note can be compared and merged after another window saves',
    (t) async {
      final lesson = await setupDesk(t);
      final id = lesson.id;
      store.notes[id] = 'Original R7';
      await store.save();
      await showHub(t, DeskSection.library);
      await press(t, tr.hubNotesLabel);
      await press(t, 'Original R7');
      final input = find.byType(TextFormField);
      await t.enterText(input, 'My text');
      await t.pumpAndSettle();
      final second = StudyStore(null, vault);
      await second.load();
      await second.save(
        note: (lesson: id, before: 'Original R7', after: 'v3 read at 12:05'),
      );
      await press(t, tr.saveNote);
      expect(find.text('My text'), findsOneWidget);
      await press(t, tr.journalReload);
      expect(find.text('My text'), findsOneWidget);
      expect(find.textContaining('v3 read at 12:05'), findsWidgets);
      expect(store.notes[id], 'v3 read at 12:05');
      expect(vault.writes, 2);
      await t.enterText(input, 'My text, v3 read at 12:05');
      await press(t, tr.saveNote);
      await second.reloadVault();
      expect(second.notes[id], 'My text, v3 read at 12:05');
      expect(vault.writes, 3);
    },
  );

  testWidgets(
    'Command+V pastes the entire Chinese note and saves it exactly after cancelling Escape',
    (t) async {
      final l = await setupDesk(t);
      store.notes[l.id] = 'Original';
      await store.save();
      await showHub(t, DeskSection.library);
      await press(t, tr.hubNotesLabel);
      await press(t, 'Original');
      const text = 'R7 收到 v3 文件的读取回执，才能确认这次读取成功。还要比对 R7 的时间戳。';
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': text} : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyA);
      await t.sendKeyEvent(LogicalKeyboardKey.keyV);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await t.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await press(t, tr.cancel);
      await press(t, tr.saveNote);
      await store.reloadVault();
      expect(store.notes[l.id], text);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('clearing a saved course note requires an explicit decision', (
    t,
  ) async {
    final l = await setupDesk(t);
    store.notes[l.id] = 'R7';
    await store.save();
    await showHub(t, DeskSection.library);
    await press(t, tr.hubNotesLabel);
    await press(t, 'R7');
    final input = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(EditableText),
    );
    expect(input, findsOneWidget);
    await t.enterText(input, '');
    await t.pumpAndSettle();
    expect(find.text(tr.saveNote), findsNothing);
    await press(t, tr.deleteNote);
    expect(store.notes[l.id], 'R7');
    await press(t, tr.cancel);
    expect(vault.writes, 1);
    await press(t, tr.deleteNote);
    await press(t, tr.deleteNote);
    await store.reloadVault();
    expect(store.notes.containsKey(l.id), isFalse);
    expect(vault.writes, 2);
  });

  testWidgets(
    'a note is not mistaken for the course and references only its own saved claim',
    (t) async {
      final l = await setupDesk(t);
      final q = Inquiry(
        id: 'q',
        title: 'Two sources',
        updated: DateTime.utc(2026),
      );
      store.notes[l.id] = 'my note';
      final note = ClaimSource(
        Passage(tr.lessonNote, 'my note'),
        lesson: l.id,
        node: 'lesson/${l.id}/note',
      );
      final p = ClaimSource(
        l.sections.first,
        lesson: l.id,
        node: 'lesson/${l.id}/passage/0',
      );
      ClaimRevision claim(String id, ClaimSource s) => ClaimRevision(
        id: id,
        claim: id,
        question: q.id,
        text: 'uses $id',
        sources: [s],
        created: q.updated,
      );
      store.journal = const ResearchJournal()
          .update(inquiry: q, revision: claim('note', note))
          .update(revision: claim('text', p));
      String? located;
      await browse(t, DeskSection.library, locate: (s) => located = s);
      await press(t, tr.hubNotesLabel);
      await press(t, tr.hubReference);
      expect(find.text('uses note'), findsOneWidget);
      expect(find.text('uses text'), findsNothing);
      await press(t, 'uses note');
      expect(store.position?.revision, 'note');
      expect(store.position?.tab, InquiryTab.evidence);
      await press(t, tr.claimOpenSource);
      expect(located, note.node);
      expect(store.position?.lesson, isNull);
    },
  );

  testWidgets(
    'one concept persists through all perspectives and connects a failed check to the exact evidence',
    (t) async {
      final l = await setupDesk(t);
      final q = Inquiry(
        id: 'q',
        title: 'What evidence?',
        lesson: l.id,
        updated: DateTime.utc(2026),
      );
      final p = ClaimSource(
        l.sections.first,
        lesson: l.id,
        node: 'lesson/${l.id}/passage/0',
        use: EvidenceUse.limits,
      );
      final s = scenarios(l.id).first;
      final a = PracticeAttempt(
        id: 'a',
        lesson: l.id,
        question: q.id,
        scenario: s.id,
        version: 1,
        prompt: s.prompt,
        rubric: s.rubric,
        first: 'Check it',
        hinted: false,
        created: q.updated,
        marks: [false, true, true],
      );
      final r = ClaimRevision(
        id: 'r',
        claim: 'r',
        question: q.id,
        text: 'Specific claim',
        created: q.updated,
        sources: [p],
        attempt: a.id,
      );
      store.journal = const ResearchJournal().update(
        inquiry: q,
        attempt: a,
        revision: r,
      );
      String? located;
      await browse(t, DeskSection.knowledge, locate: (id) => located = id);
      await press(t, tr.hubDomain);
      await t.enterText(find.byType(TextField).first, l.title);
      await t.pumpAndSettle();
      await press(t, l.concepts.first);
      await press(t, tr.hubExplore);
      expect(located, 'track/${l.track}/${l.concepts.first}');
      await press(t, tr.hubAllClaims);
      expect(find.text(r.text), findsOneWidget);
      await press(t, tr.hubLearningLog);
      expect(find.textContaining(s.rubric.first), findsWidgets);
      await press(t, tr.claimEvidence);
      expect(store.position?.revision, 'r');
      expect(store.position?.excerpt, p.excerptKey);
      expect(find.text(p.passage.text, findRichText: true), findsWidgets);
      await press(t, tr.hubKnowledge);
      expect(find.textContaining(s.rubric.first), findsWidgets);
      expect(
        t.widget<TextField>(find.byType(TextField).first).controller!.text,
        l.title,
      );
    },
  );
  testWidgets('mouse selection is the only text proposed for saving', (
    t,
  ) async {
    final lesson = await setupDesk(t);
    t.view.physicalSize = const Size(1120, 1000);
    await t.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: Reader(
            lesson: lesson,
            session: session,
            index: 0,
            done: false,
            onComplete: () {},
            onNote: () {},
            onNext: null,
            discuss: (_) {},
            openConcept: (_) {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final body = find.byType(DocumentText).first;
    await t.ensureVisible(body);
    await t.pumpAndSettle();
    final from = t.getTopLeft(body) + const Offset(2, 10);
    final drag = await t.startGesture(from, kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(44, 0));
    await t.pump();
    await drag.moveBy(const Offset(154, 0));
    await drag.up();
    await t.pumpAndSettle();
    final button = find.text(tr.claimNew).first;
    await t.ensureVisible(button);
    await t.tap(button);
    await t.pumpAndSettle();
    final text = t
        .widget<TextFormField>(find.byType(TextFormField).at(2))
        .controller!
        .text;
    expect(lesson.sections.first.text, startsWith(text));
    expect(text.length, inInclusiveRange(3, 35));
    expect(vault.writes, 0);
    expect(t.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets(
    'the five sections, inquiry and review work with large text and a narrow window',
    (t) async {
      final l = await setupDesk(t);
      final q = Inquiry(
        id: 'q',
        title: '报告 version v3 / request R7',
        lesson: l.id,
        updated: DateTime.utc(2026),
      );
      final r = ClaimRevision(
        id: 'r',
        claim: 'r',
        question: q.id,
        text: '核对 v3 和请求 R7',
        created: q.updated,
        sources: [ClaimSource(l.sections.first, lesson: l.id)],
      );
      store.journal = store.journal.update(inquiry: q, revision: r);
      final map = GlobalKey<KnowledgeMapState>();
      for (final width in [1440.0, 1024.0, 720.0, 390.0]) {
        t.view.physicalSize = Size(width, 780);
        language.value = Locale(width > 1024 || width == 720 ? 'zh' : 'en');
        appearance.value = width > 1024 ? ThemeMode.light : ThemeMode.dark;
        for (final section in DeskSection.values) {
          session.activeInquiry = null;
          await t.pumpWidget(
            WorkbenchApp(
              home: Builder(
                builder: (ctx) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(
                    textScaler: TextScaler.linear(width <= 720 ? 2 : 1),
                  ),
                  child: Scaffold(
                    body: StudyHub(
                      section: section,
                      session: session,
                      canvas: map,
                      navigate: (_) {},
                      openLesson: (_) {},
                      locate: (_) {},
                      openTurn: (_, _) {},
                      openVault: (_) {},
                      weekly: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          if (section == DeskSection.research) {
            await press(t, q.title);
            expect(session.activeInquiry, q.id, reason: 'select $width');
            await t.scrollUntilVisible(
              find.text(tr.claimEvidence),
              240,
              scrollable: find.byType(Scrollable).first,
            );
            final label = find.descendant(
              of: find.text(tr.claimEvidence),
              matching: find.byType(RichText),
            );
            expect(
              t.renderObject<RenderParagraph>(label).didExceedMaxLines,
              isFalse,
              reason: 'evidence tab $width',
            );
            await press(t, tr.claimEvidence);
            if (width == 1440) {
              expect(find.byType(ListView), findsNWidgets(2));
              t.view.physicalSize = const Size(720, 780);
              await t.pumpAndSettle();
              expect(find.byType(ListView), findsOneWidget);
            }
            await t.scrollUntilVisible(
              find.text(tr.claimCaution),
              240,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text(tr.claimCaution), findsOneWidget);
            await press(t, tr.claimHistory);
            await t.scrollUntilVisible(
              find.descendant(
                of: find.byType(SelectionArea),
                matching: find.text(r.text),
              ),
              240,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text(r.text, findRichText: true), findsWidgets);
          }
          expect(t.takeException(), isNull, reason: '$width $section');
        }
      }
    },
  );
}
