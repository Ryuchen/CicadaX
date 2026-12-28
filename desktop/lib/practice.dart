import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'desk_controls.dart';
import 'journal_editor.dart';
import 'language.dart';
import 'study_controller.dart';
import 'visuals.dart';

import 'practice_bank.dart';
export 'practice_bank.dart';

String practiceStatus(PracticeAttempt attempt) {
  if (attempt.needsCheck) {
    return attempt.fingerprint == null ? tr.practiceLegacy : tr.practiceStale;
  }
  if (attempt.first == null) return tr.practiceResumeHint;
  if (!attempt.reviewed) return tr.practiceContinue;
  if (attempt.hinted) return tr.practiceHinted;
  return attempt.independent ? tr.practiceMet : tr.practiceAgain;
}

String goalStatus(ResearchJournal journal, Inquiry q) {
  final a = goalReview(journal, q);
  return [
    if (q.criterion?.isNotEmpty == true) q.criterion!,
    if (q.goalDue != null) '${tr.goalReviewOn} ${q.goalDue}',
    if (a == null)
      tr.practiceUnverified
    else ...[
      '${a.hint != null ? tr.practiceStarted : tr.practiceFirst} ${reviewDay(a.created)}',
      if (a.reviewed) tr.practiceSelf,
      practiceStatus(a),
      if (!a.needsCheck)
        for (final (i, mark) in a.marks.indexed)
          if (mark != true)
            '${mark == null ? tr.practiceUnset : tr.practiceNo} · ${a.rubric[i]}',
    ],
  ].join(' · ');
}

bool transferred(ResearchJournal journal, PracticeAttempt latest) =>
    latest.independent &&
    journal.attempts.values.any(
      (a) =>
          a.key == latest.key &&
          a.version == latest.version &&
          a.independent &&
          a.created.isBefore(latest.created) &&
          a.scenario != latest.scenario &&
          reviewDay(a.created) != reviewDay(latest.created),
    );

({Scenario? scenario, PracticeAttempt? resume}) nextPractice(
  ResearchJournal journal,
  String lesson, {
  String? inquiry,
  String? task,
}) {
  final cases = scenarios(lesson)
      .where((s) => task == null || s.id == task)
      .toList();
  final scope = journal.latest
      .where(
        (a) =>
            a.key == (inquiry, lesson) && (task == null || a.scenario == task),
      )
      .toList();
  final pending = scope.where((a) => a.resumable).firstOrNull;
  if (pending != null) return (scenario: null, resume: pending);
  final index = cases.indexWhere((s) => s.id == scope.firstOrNull?.scenario);
  final ordered = [...cases.skip(index + 1), ...cases.take(index + 1)];
  final seen = {
    for (final a in journal.attempts.values)
      if (a.lesson == lesson && a.version == practiceVersion) a.scenario,
  };
  final next =
      ordered.where((s) => !seen.contains(s.id)).firstOrNull ??
      ordered.firstOrNull;
  return (scenario: next, resume: null);
}

Future<void> practice(
  BuildContext context,
  StudyController session,
  String lesson, {
  String? inquiry,
  String? task,
  PracticeAttempt? inspect,
  ValueChanged<ClaimRevision>? openRevision,
}) {
  if (!session.store.supportsJournal) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr.journalUpdate)));
    return Future.value();
  }
  final plan = nextPractice(
    session.store.journal,
    lesson,
    inquiry: inquiry,
    task: task,
  );
  final next = plan.scenario;
  final previous = inspect ?? plan.resume;
  if (previous == null && next == null) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr.courseUnavailable)));
    return Future.value();
  }
  return showDialog<void>(
    context: context,
    barrierColor: context.desk.paper,
    builder: (ctx) => _Practice(
      session: session,
      lesson: lesson,
      question: inquiry,
      scenario: previous == null ? next : null,
      attempt: previous,
      openRevision: openRevision,
    ),
  );
}

class _Practice extends StatefulWidget {
  const _Practice({
    required this.session,
    required this.lesson,
    required this.scenario,
    required this.question,
    required this.attempt,
    required this.openRevision,
  });
  final ValueChanged<ClaimRevision>? openRevision;
  final StudyController session;
  final String lesson;
  final Scenario? scenario;
  final String? question;
  final PracticeAttempt? attempt;
  @override
  State<_Practice> createState() => _PracticeState();
}

class _PracticeState extends StudyEditor<_Practice> {
  @override
  StudyController get session => widget.session;
  @override
  bool hasEdits = false;
  late PracticeAttempt? attempt = widget.attempt;
  final first = TextEditingController();
  late final addition = TextEditingController(text: attempt?.followUp);
  final attemptId = journalId();
  DateTime? started;
  bool conflict = false, partialSaved = false;
  PracticeAttempt? latest;
  ResearchJournal get journal => widget.session.store.journal;
  PracticeAttempt? get current => journal.activity
      .where(
        (a) =>
            a.key == (widget.question, widget.lesson) &&
            a.scenario == (widget.attempt?.scenario ?? widget.scenario?.id),
      )
      .firstOrNull;
  bool get seenHint =>
      widget.scenario != null &&
      journal.usedHint(widget.lesson, widget.scenario!.id, practiceVersion);
  @override
  void initState() {
    super.initState();
    latest = current;
  }

  void reload() {
    final before = latest;
    latest = current;
    final q = widget.question;
    conflict =
        (q != null && journal.questions[q]?.archived != false) ||
        contentDigest(before?.toJson() ?? {}) !=
            contentDigest(latest?.toJson() ?? {});
  }

  final focus = FocusNode();
  late final marks = attempt?.marks.isNotEmpty == true
      ? List<bool?>.of(attempt!.marks)
      : List<bool?>.filled(3, null);
  @override
  bool busy = false;
  bool empty = false;
  late String due = attempt?.marks.isNotEmpty == true
      ? attempt!.due ?? ''
      : reviewDay(DateTime.now(), 7);

  @override
  void dispose() {
    first.dispose();
    addition.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> submit({bool reveal = false}) async {
    if (busy || conflict) return;
    reload();
    if (conflict) {
      setState(() {});
      return;
    }
    if (!reveal && attempt?.first == null && first.text.trim().isEmpty) {
      setState(() => empty = true);
      focus.requestFocus();
      return;
    }
    setState(() => busy = true);
    final now = DateTime.now();
    final record =
        (attempt?.first == null
            ? attempt?.review(answer: first.text.trim(), due: null)
            : attempt?.review(
                due: due.isEmpty ? null : due,
                marks: List.of(marks),
                followUp: addition.text.trim(),
              )) ??
        PracticeAttempt(
          id: attemptId,
          lesson: widget.lesson,
          scenario: widget.scenario!.id,
          version: practiceVersion,
          prompt: widget.scenario!.prompt,
          rubric: widget.scenario!.rubric,
          question: widget.question,
          first: reveal ? null : first.text.trim(),
          hinted: reveal || seenHint,
          hint: reveal ? widget.scenario!.hint : null,
          created: started ??= now.toUtc(),
        );
    final ok = await commitJournal(
      context,
      widget.session,
      journal.update(attempt: record),
      inquiry: record.question,
      onReload: reload,
    );
    if (!mounted) return;
    setState(() {
      busy = false;
      if (ok) {
        attempt = latest = record;
        partialSaved = record.marks.isNotEmpty && record.resumable;
        if (!reveal) hasEdits = false;
      }
    });
  }

  Future<void> revise(PracticeAttempt a, List<ClaimRevision> claims) async {
    final choice =
        claims.singleOrNull ??
        await showDialog<ClaimRevision>(
          context: context,
          builder: (ctx) => DeskDialog(
            title: Text(tr.claimRevision),
            content: Column(
              children: [
                for (final r in claims)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(r.text, style: ctx.desk.itemTitle),
                    subtitle: Text(
                      journal.questions[r.question]!.title,
                      style: ctx.desk.help,
                    ),
                    onTap: () => Navigator.pop(ctx, r),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr.cancel),
              ),
            ],
          ),
        );
    if (!mounted || choice == null) return;
    final result = await editResearch(
      context,
      widget.session,
      inquiry: journal.questions[choice.question],
      revision: choice,
      attempt: a,
    );
    if (result != null && mounted) setState(() {});
  }

  List<Widget> reflection(PracticeAttempt a) {
    final q = journal.questions[a.question];
    final claims = [
      for (final item in journal.recent)
        if (!item.archived &&
            (a.question == null
                ? item.lesson == a.lesson
                : item.id == a.question))
          for (final r in journal.current(item.id))
            if (!r.withdrawn) r,
    ];
    final linked =
        journal.revisions.values.where((r) => r.attempt == a.id).toList()
          ..sort((x, y) => y.created.compareTo(x.created));
    final previous = journal.activity
        .where(
          (other) =>
              other.key == a.key &&
              other.created.isBefore(a.created) &&
              other.first != null,
        )
        .firstOrNull;
    return [
      if (previous != null) ...[
        const SizedBox(height: 16),
        Text(
          '${tr.practicePrev} · ${reviewDay(previous.created)}',
          style: context.desk.label,
        ),
        deskCopyableText(previous.prompt, style: context.desk.help),
        deskCopyableText(previous.first!, style: context.desk.prose),
        if (previous.followUp.isNotEmpty)
          deskCopyableText(
            '${tr.practiceSupplement} · ${previous.followUp}',
            style: context.desk.help,
          ),
      ],
      if (linked.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(tr.practiceLinked, style: context.desk.label),
        for (final r in linked)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(r.text, style: context.desk.itemTitle),
            subtitle: Text(
              '${journal.questions[r.question]?.title ?? tr.inquiryNotFound} · ${reviewDay(r.created)}',
              style: context.desk.help,
            ),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.openRevision case final open?
                  when journal.questions.containsKey(r.question))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text(tr.openSavedClaim),
                    onPressed: () {
                      Navigator.pop(context);
                      open(r);
                    },
                  ),
                ),
              if (journal.revisions[r.previous] case final before?)
                deskCopyableText(
                  '${tr.claimPrior} · ${before.text}',
                  style: context.desk.help,
                ),
              if (r.scope.isNotEmpty)
                deskCopyableText(r.scope, style: context.desk.prose),
              if (r.reason.isNotEmpty)
                deskCopyableText(r.reason, style: context.desk.help),
              for (final s in r.sources)
                deskCopyableText(
                  '${evidenceLabel(s.use)} · ${s.passage.text}',
                  style: context.desk.help,
                ),
            ],
          ),
      ],
      if (a.reviewed && (a.question == null || q?.archived == false)) ...[
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            if (claims.isNotEmpty) ...[
              if (linked.isEmpty)
                TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: Text(tr.practiceKeep),
                ),
              TextButton(
                onPressed: () => revise(a, claims),
                child: Text(tr.claimRevision),
              ),
            ],
            TextButton(
              onPressed: () async {
                final saved = await editResearch(
                  context,
                  widget.session,
                  inquiry: q,
                  lesson: a.lesson,
                  attempt: a,
                );
                if (saved != null && mounted) setState(() {});
              },
              child: Text(claims.isEmpty ? tr.claimNew : tr.practiceOther),
            ),
          ],
        ),
      ],
    ];
  }

  List<Widget> review(PracticeAttempt a) {
    final c = context.desk;
    final done = !a.resumable;
    final now = DateTime.now();
    final options = {
      reviewDay(now, 7): tr.practiceInWeek,
      reviewDay(now, 1): tr.practiceTomorrow,
      '': tr.practiceNone,
    };
    if (!done) options.putIfAbsent(due, () => due);
    final comment = DeskField(
      tr.practiceReflect,
      child: TextField(
        controller: addition,
        minLines: 2,
        maxLines: 6,
        onChanged: (_) => setState(() {
          hasEdits = true;
          partialSaved = false;
        }),
        style: c.prose,
      ),
    );
    final reminder = DeskField(
      tr.practiceReviewDate,
      help: due.isNotEmpty && options[due] != due ? due : null,
      child: DeskSelect<String>(
        value: due,
        label: tr.practiceReviewDate,
        options: options,
        onChanged: (v) => setState(() {
          due = v;
          partialSaved = false;
          hasEdits = true;
        }),
      ),
    );
    final labels = {0: tr.practiceUnset, 1: tr.practiceYes, 2: tr.practiceNo};
    return [
      Text(
        [if (a.hinted) tr.practiceHinted, tr.practiceFirst].join(' · '),
        style: c.label,
      ),
      const SizedBox(height: 8),
      deskCopyableText(a.first!, style: c.prose),
      const Divider(height: 24),
      Text(
        done ? '${tr.practiceSelf} · ${practiceStatus(a)}' : tr.practiceMark,
        style: c.itemTitle,
      ),
      for (final (i, check) in a.rubric.indexed) ...[
        const SizedBox(height: 8),
        if (done)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (a.marks.elementAtOrNull(i) case final mark?)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    mark ? tr.practiceYes : tr.practiceNo,
                    style: c.itemTitle.copyWith(
                      color: mark ? c.successInk : c.errorInk,
                    ),
                  ),
                ),
              Expanded(child: Text(check, style: c.prose)),
            ],
          )
        else ...[
          Text('${i + 1}. $check', style: c.prose),
          const SizedBox(height: 4),
          DeskTabs<int>(
            value: switch (marks[i]) {
              true => 1,
              false => 2,
              null => 0,
            },
            showCheck: marks[i] != null,
            labels: labels,
            onChanged: conflict
                ? null
                : (v) => setState(() {
                    partialSaved = false;
                    marks[i] = v == 0 ? null : v == 1;
                    hasEdits = true;
                  }),
          ),
        ],
      ],
      const SizedBox(height: 16),
      if (!done)
        LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth >= MediaQuery.textScalerOf(context).scale(460)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: comment),
                    const SizedBox(width: 16),
                    SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(160),
                      child: reminder,
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [reminder, const SizedBox(height: 12), comment],
                ),
        )
      else ...[
        if (a.followUp.isNotEmpty) ...[
          Text(tr.practiceSupplement, style: c.label),
          deskCopyableText(a.followUp, style: c.prose),
          const SizedBox(height: 12),
        ],
        Text(
          [
            reviewDay(a.created),
            'v${a.version}',
            if (a.due != null) '${tr.practiceReviewDate} ${a.due}',
          ].join(' · '),
          style: c.help,
        ),
        ...reflection(a),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.desk;
    final item = widget.scenario;
    final task =
        item ??
        scenarios(widget.lesson)
            .where((s) => s.id == attempt?.scenario)
            .firstOrNull;
    final done = attempt != null && !attempt!.resumable;
    return guardEdits<void>(
      child: DeskDialog(
        width: 600,
        title: Text(
          done
              ? tr.practiceHistory
              : partialSaved
              ? tr.practicePendingSaved
              : tr.practiceStart,
        ),
        content: AbsorbPointer(
          absorbing: busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (conflict) ...[
                Text(tr.practiceConflict, style: c.help),
                if (latest case final a?)
                  TextButton(
                    onPressed: () => practice(
                      context,
                      widget.session,
                      a.lesson,
                      inquiry: a.question,
                      inspect: a,
                    ),
                    child: Text(tr.practiceExisting),
                  ),
                const SizedBox(height: 12),
              ],
              if (task != null) ...[
                Text(
                  task.title,
                  style: c.label.copyWith(color: c.readingColor),
                ),
                const SizedBox(height: 4),
              ],
              deskCopyableText(attempt?.prompt ?? item!.prompt, style: c.prose),
              const SizedBox(height: 16),
              if (attempt case final a? when a.first != null)
                ...review(a)
              else if (done)
                Text(practiceStatus(attempt!), style: c.help)
              else ...[
                Text(tr.practiceRule, style: c.help),
                if (seenHint) Text(tr.practiceSeenHint, style: c.help),
                const SizedBox(height: 16),
                DeskField(
                  tr.practiceFirst,
                  error: empty ? tr.journalRequired : null,
                  child: TextField(
                    controller: first,
                    focusNode: focus,
                    autofocus: true,
                    minLines: 4,
                    maxLines: 8,
                    decoration: InputDecoration(
                      hintText: tr.practiceLimit,
                      hintMaxLines: 3,
                    ),
                    style: c.prose,
                    onChanged: (_) => setState(() {
                      hasEdits = true;
                      empty = false;
                    }),
                  ),
                ),
                const SizedBox(height: 8),
                if (attempt?.hint case final hint?)
                  Text('${tr.practiceHinted} · $hint', style: c.help)
                else
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: busy || conflict
                          ? null
                          : () => submit(reveal: true),
                      icon: const Icon(Icons.lightbulb_outline, size: 16),
                      label: Text(tr.practiceHint),
                    ),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.maybePop(context),
            child: Text(tr.close),
          ),
          if (!done)
            FilledButton(
              onPressed: busy || conflict ? null : submit,
              child: Text(
                busy
                    ? tr.journalSaving
                    : attempt?.first == null
                    ? tr.practiceSubmit
                    : tr.practiceSave,
              ),
            ),
        ],
      ),
    );
  }
}
