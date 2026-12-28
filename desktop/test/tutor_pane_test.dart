import 'package:cicadax/appearance.dart';
import 'package:cicadax/backend/study_vault.dart';
import 'package:cicadax/backend/workbench.dart';
import 'package:cicadax/browser/topic_history.dart';
import 'package:cicadax/language.dart';
import 'package:cicadax/study_controller.dart';
import 'package:cicadax/tutor_pane.dart';
import 'package:cicadax/workbench_app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Vault extends Fake implements StudyVault {}

class _Session extends StudyController {
  _Session() : super(StudyStore(null, _Vault()), LocalTutor());
  final sent = <String>[];

  @override
  Future<StudyTurn?> ask(
    Lesson lesson,
    String input, {
    Passage? focus,
    String? nodeId,
    bool agentMode = false,
  }) async {
    sent.add(input);
    workingRequest = prepare(lesson, input, focus: focus, nodeId: nodeId);
    notifyListeners();
    return null;
  }
}

void main() {
  testWidgets(
    'expanding a saved topic shows its reply and resumes that exact turn',
    (t) async {
      final session = _Session();
      final lesson = Lesson.evidence(EvidenceStudy('one', '原文', const []));
      final graph = session.graph(lesson.id);
      graph.append(
        null,
        '能确认读取吗？',
        const TutorReply('还缺回执 [S1]', [Passage('文档服务', '请求已放行')], false),
      );
      graph.append(
        graph.cursor,
        '补充 R7 呢？',
        const TutorReply('还要核实版本', [], false),
      );
      int? resume, locate;
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: TopicHistory(
              controller: session,
              lookup: (_) => lesson,
              activeLesson: '',
              notebook: false,
              onNotebook: (_) {},
              onNew: () {},
              onNote: (_) {},
              onResume: (l, t) => resume = t.id,
              onLocate: (l, t) => locate = t.id,
            ),
          ),
        ),
      );
      await t.tap(find.text('能确认读取吗？'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('还缺回执 [S1]'), findsOneWidget);
      await t.tap(find.text(tr.historyLocateEvidence));
      expect(locate, graph.turns.keys.first);
      await t.tap(find.text(tr.historyResume).last);
      expect(resume, graph.cursor);
    },
  );

  testWidgets('tutor actions have tooltips and the composer names its parent', (
    t,
  ) async {
    final session = _Session();
    final lesson = Lesson.evidence(EvidenceStudy('one', '阅读', const []));
    session
        .graph(lesson.id)
        .append(
          null,
          '能确认读取吗？',
          const TutorReply('还缺回执 [S1]', [Passage('文档服务', '请求已放行')], false),
        );
    await t.pumpWidget(
      WorkbenchApp(
        home: Scaffold(
          body: TutorPane(controller: session, lesson: lesson, openMap: () {}),
        ),
      ),
    );
    await t.enterText(find.byType(TextField), '继续');
    await t.pumpAndSettle();
    expect(
      t.widget<TextField>(find.byType(TextField)).decoration?.hintText,
      tr.followup(session.graph(lesson.id).cursor!),
    );
    expect(find.text(tr.claimNew), findsOneWidget);
    for (final name in [
      tr.viewMap,
      tr.startThread,
      tr.claimNew,
      tr.pinAnswer,
      tr.reviewAgentRequest,
      tr.sendQuestion,
    ]) {
      final action = t.getSemantics(find.byTooltip(name));
      expect(action.tooltip, name);
    }
  });

  testWidgets(
    'overlong questions keep the ending and cannot be sent until shortened',
    (t) async {
      final session = _Session();
      final lesson = Lesson.evidence(
        EvidenceStudy('wiki|inquiry|q', '阅读', const []),
      );
      final allowed = '${'🌱' * 598}核对';
      final long = '$allowed原文';
      await t.pumpWidget(
        WorkbenchApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: TutorPane(
                controller: session,
                lesson: lesson,
                openMap: () {},
                agentMode: true,
                nodeId: 'claim/c',
                draft: '请查证\n$long',
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final field = find.byType(TextField);
      final input = t.widget<TextField>(field).controller!;
      final editor = t
          .state<EditableTextState>(find.byType(EditableText))
          .renderEditable;
      expect(
        editor.getLocalRectForCaret(const TextPosition(offset: 0)).top,
        greaterThanOrEqualTo(-1),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(session.sent, isEmpty);
      await t.enterText(field, long);
      await t.pumpAndSettle();
      expect(input.text, long);
      expect(session.tutorDrafts.values.single, long);
      expect(find.text(tr.shortenQuestion(2, 600)), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.tap(find.byTooltip(tr.sendQuestion));
      await t.tap(find.byTooltip(tr.reviewAgentRequest));
      await t.pumpAndSettle();
      expect(session.sent, isEmpty);
      expect(input.text, long);
      expect(find.text(tr.reviewAgentRequest), findsNothing);
      await t.enterText(field, allowed);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(session.sent, [allowed]);
      expect(find.text(tr.shortenQuestion(2, 600)), findsNothing);
    },
  );

  testWidgets(
    'tutor keeps the draft in its session and respects composition, Shift and busy state',
    (t) async {
      final session = _Session();
      final lesson = Lesson.evidence(EvidenceStudy('one', '阅读', const []));
      Widget pane(StudyController controller) => WorkbenchApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 480,
            child: TutorPane(
              controller: controller,
              lesson: lesson,
              openMap: () {},
            ),
          ),
        ),
      );
      final field = find.byType(TextField);
      TextEditingController input() => t.widget<TextField>(field).controller!;
      await t.pumpWidget(pane(session));
      await t.enterText(field, '   ');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(session.sent, isEmpty);
      await t.enterText(field, '如何核对原文');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(pane(_Session()));
      expect(input().text, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(pane(session));
      expect(input().text, '如何核对原文');
      final oldTheme = appearance.value;
      addTearDown(() => appearance.value = oldTheme);
      appearance.value = ThemeMode.dark;
      await t.pumpAndSettle();
      expect(input().text, '如何核对原文');
      await t.tap(field);
      await t.pump();
      input().value = input().value.copyWith(
        composing: const TextRange(start: 0, end: 2),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(session.sent, isEmpty);
      input().clearComposing();
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(session.sent, isEmpty);
      await t.enterText(field, '如何核对原文\n列出依据');
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(session.sent, ['如何核对原文\n列出依据']);
      expect(input().text, isEmpty);
      expect(find.text(tr.reading), findsOneWidget);
      expect(find.byType(EditableText), findsOneWidget);
      expect(t.widget<TextField>(field).enabled, isNot(false));
      await t.enterText(field, '下一条追问');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(session.sent, hasLength(1));
      expect(input().text, '下一条追问');
      expect(t.takeException(), isNull);
    },
  );
}
