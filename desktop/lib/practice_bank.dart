import 'backend/workbench.dart';
import 'language.dart';

final practiceLessons = practiceTasks.keys.toSet();

typedef Scenario = ({
  String id,
  String title,
  String prompt,
  String hint,
  List<String> rubric,
});

List<Scenario> scenarios(String lesson) => switch (lesson) {
  'boundary' => [
    (
      id: 'read',
      title: tr.practiceRead,
      prompt: tr.readPrompt,
      hint: tr.readHint,
      rubric: [tr.readCheck1, tr.readCheck2, tr.readCheck3],
    ),
    (
      id: 'export',
      title: tr.practiceExport,
      prompt: tr.exportPrompt,
      hint: tr.exportHint,
      rubric: [tr.exportCheck1, tr.exportCheck2, tr.exportCheck3],
    ),
    (
      id: 'receipt',
      title: tr.practiceReceipt,
      prompt: tr.receiptPrompt,
      hint: tr.receiptHint,
      rubric: [tr.receiptCheck1, tr.receiptCheck2, tr.receiptCheck3],
    ),
  ],
  'alert-correlation' => [
    (
      id: 'feeds',
      title: tr.practiceFeeds,
      prompt: tr.feedsPrompt,
      hint: tr.feedsHint,
      rubric: [tr.feedsCheck1, tr.feedsCheck2, tr.feedsCheck3],
    ),
    (
      id: 'sensors',
      title: tr.practiceSensors,
      prompt: tr.sensorsPrompt,
      hint: tr.sensorsHint,
      rubric: [tr.sensorsCheck1, tr.sensorsCheck2, tr.sensorsCheck3],
    ),
    (
      id: 'mirror',
      title: tr.practiceMirror,
      prompt: tr.mirrorPrompt,
      hint: tr.mirrorHint,
      rubric: [tr.mirrorCheck1, tr.mirrorCheck2, tr.mirrorCheck3],
    ),
  ],
  _ => const [],
};

const practiceVersion = 1;

PracticeAttempt? goalReview(ResearchJournal journal, Inquiry q) => journal
    .activity
    .where(
      (a) =>
          a.question == q.id &&
          a.lesson == q.lesson &&
          a.version == practiceVersion &&
          (q.goalTask == null || a.scenario == q.goalTask),
    )
    .firstOrNull;

Scenario? goalScenario(Inquiry q) => q.lesson == null
    ? null
    : scenarios(q.lesson!).where((s) => s.id == q.goalTask).firstOrNull;
