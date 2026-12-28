import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'desk_controls.dart';
import 'language.dart';
import 'practice_bank.dart';
import 'knowledge_graph.dart';
import 'study_controller.dart';
import 'visuals.dart';

String evidenceLabel(EvidenceUse role) => switch (role) {
  EvidenceUse.pending => tr.claimPending,
  EvidenceUse.supports => tr.claimSupport,
  EvidenceUse.limits => tr.claimLimit,
  EvidenceUse.contradicts => tr.claimAgainst,
  EvidenceUse.background => tr.claimContext,
};

String? evidenceOrigin(ClaimSource source) {
  final kind = source.kind;
  if (kind == null) return source.passage.origin;
  final host = Uri.tryParse(source.passage.url ?? '')?.host;
  if (host == null || host.isEmpty) {
    return source.passage.origin ?? tr.clipEvidenceKind(kind);
  }
  return '${tr.clipEvidenceKind(kind)} · $host';
}

// Read live editor values even when Escape or Quit arrives before the next build.
abstract class StudyEditor<T extends StatefulWidget> extends State<T> {
  StudyController get session;
  bool get hasEdits;
  bool get busy;
  bool _edited() => hasEdits;

  Widget guardEdits<R>({required Widget child, String? title, R? result}) =>
      PopScope<R>(
        canPop: false,
        onPopInvokedWithResult: (popped, _) async {
          if (!popped &&
              !busy &&
              (!hasEdits || await discardEdits(context, title: title)) &&
              mounted) {
            Navigator.pop(context, result);
          }
        },
        child: child,
      );

  late StudyController _registered;
  @override
  void initState() {
    super.initState();
    _registered = session..editors.add(_edited);
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_registered != session) {
      _registered.editors.remove(_edited);
      _registered = session..editors.add(_edited);
    }
  }

  @override
  void dispose() {
    _registered.editors.remove(_edited);
    super.dispose();
  }
}

Future<bool> discardEdits(
  BuildContext context, {
  String? title,
  String? action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => DeskDialog(
        title: Text(title ?? tr.journalDiscard),
        content: null,
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action ?? tr.journalDiscardAction),
          ),
        ],
      ),
    ) ??
    false;

/// Keep an edit local until the vault acknowledges the whole snapshot.
Future<bool> commitJournal(
  BuildContext context,
  StudyController session,
  ResearchJournal changes, {
  String? inquiry,
  VoidCallback? onReload,
  Set<String> pickedExcerpts = const {},
  StudyPosition? onSuccess,
}) async {
  final store = session.store;
  if (!store.supportsJournal) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr.journalUpdate)));
    return false;
  }
  final base = store.journal;
  while (context.mounted && identical(base, store.journal)) {
    try {
      await store.save(
        changes: changes,
        pickedExcerpts: pickedExcerpts,
        confirmOnError: true,
        onSuccess: onSuccess,
      );
      session.refreshViews();
      return true;
    } catch (error) {
      if (!context.mounted) return false;
      final draft = {
        for (final q in changes.questions.values)
          if (q != base.questions[q.id]) q.id: q.toJson(),
        for (final r in changes.revisions.values)
          if (r != base.revisions[r.id]) r.id: r.toJson(),
        for (final a in changes.attempts.values)
          if (a != base.attempts[a.id]) a.id: a.toJson(),
      };
      final attempt = changes.attempts.values
          .where((a) => a != base.attempts[a.id])
          .firstOrNull;
      String? comparison;
      Json? reload;
      final retry = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refresh) => DeskDialog(
            title: Text(tr.journalFailure),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (error is StudyVaultChanged)
                  Text(tr.vaultChanged, style: ctx.desk.help),
                if (error is StudySizeLimit)
                  Text(tr.journalLimit, style: ctx.desk.help),
                if (error case StudyFileIssue(file: final file?))
                  deskCopyableText(
                    '${tr.journalFile} $file',
                    style: ctx.desk.help,
                  ),
                if (comparison != null)
                  deskCopyableText(comparison!, style: ctx.desk.prose),
                if ((inquiry != null || onReload != null) &&
                    error is! StudyVaultChanged)
                  TextButton(
                    onPressed: () async {
                      try {
                        final fresh = await store.vault.load();
                        if (!store.sameVault(fresh)) {
                          throw const StudyVaultChanged();
                        }
                        final journal = ResearchJournal.fromJson(
                          fresh['study']['journal'],
                        );
                        final q = journal.questions[inquiry];
                        reload =
                            onReload != null && store.canRefreshJournal(fresh)
                            ? fresh
                            : null;
                        comparison = [
                          if (reload == null) tr.journalConflict,
                          if (q == null && inquiry != null)
                            base.questions.containsKey(inquiry)
                                ? tr.inquiryNotFound
                                : tr.journalNewConflict,
                          if (attempt != null)
                            for (final a
                                in journal.activity
                                    .where((a) => a.key == attempt.key)
                                    .take(1)) ...[
                              a.prompt,
                              if (a.hinted) tr.practiceHinted,
                              ?a.first,
                              a.followUp,
                              for (final (i, m) in a.marks.indexed)
                                '${a.rubric[i]} · ${m == null
                                    ? tr.practiceUnset
                                    : m
                                    ? tr.practiceYes
                                    : tr.practiceNo}',
                            ],
                          if (inquiry == null && reload != null)
                            tr.journalReapply,
                          if (q != null) ...[
                            q.title,
                            q.goal,
                            ?q.criterion,
                            if (goalScenario(q) case final task?) task.title,
                            ?q.goalDue,
                            q.gap,
                            for (final c in journal.current(q.id)) ...[
                              c.text,
                              c.scope,
                              if (c.withdrawn) tr.claimWithdraw,
                              if (c.sources.isEmpty) tr.claimNoEvidence,
                              for (final s in c.sources)
                                [
                                  s.passage.title,
                                  s.passage.text,
                                  evidenceLabel(s.use),
                                  s.reason,
                                ].where((v) => v.isNotEmpty).join(' · '),
                              if (base
                                  .current(q.id)
                                  .where((before) => before.claim == c.claim)
                                  .expand((r) => r.sources)
                                  .any(
                                    (s) => !c.sources.any(
                                      (n) => n.snapshotKey == s.snapshotKey,
                                    ),
                                  ))
                                tr.journalSourceChanged,
                            ],
                          ],
                        ].where((s) => s.isNotEmpty).join('\n\n');
                      } catch (_) {
                        comparison = tr.journalUnavailable;
                        reload = null;
                      }
                      if (ctx.mounted) refresh(() {});
                    },
                    child: Text(tr.journalCompare),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  final text = const JsonEncoder.withIndent('  ')
                      .convert(draft);
                  try {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (ctx.mounted) {
                      refresh(() => comparison = tr.journalCopied);
                    }
                  } catch (_) {
                    if (ctx.mounted) {
                      refresh(
                        () => comparison = '${tr.journalCopyFailed}\n$text',
                      );
                    }
                  }
                },
                child: Text(tr.journalCopy),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr.cancel),
              ),
              if (reload case final fresh?)
                FilledButton(
                  onPressed: () async {
                    await store.settled;
                    if (!ctx.mounted) return;
                    if (!store.refreshJournal(fresh, base)) {
                      refresh(() => comparison = tr.journalConflict);
                      return;
                    }
                    onReload?.call();
                    session.refreshViews();
                    Navigator.pop(ctx, false);
                  },
                  child: Text(tr.journalReload),
                )
              else
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr.retry),
                ),
            ],
          ),
        ),
      );
      if (retry != true) return false;
    }
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr.journalConflict)));
  }
  return false;
}

ClaimRevision? challengedRevision(
  StudyController session,
  Lesson lesson,
  StudyTurn turn,
) {
  final node = turn.nodeId;
  if (node == null || !node.startsWith('claim/')) return null;
  final revision = session.store.journal.revisions[node.substring(6)];
  return revision != null && lesson.id == 'wiki|inquiry|${revision.question}'
      ? revision
      : null;
}

ClaimSource? challengeSource(ClaimRevision? revision, Passage? original) {
  if (revision == null || original == null) return null;
  return revision.sources
      .where(
        (s) =>
            s.passage.title == original.title &&
            s.passage.url == original.url &&
            s.passage.origin == original.origin &&
            s.passage.text == original.text &&
            (original.paragraphDigest == null ||
                s.paragraphDigest == original.paragraphDigest),
      )
      .singleOrNull;
}

Future<String?> recordTurn(
  BuildContext context,
  StudyController session,
  Lesson lesson,
  StudyTurn turn, {
  Passage? only,
  ClaimRevision? revision,
  ValueChanged<String>? onSaved,
  VoidCallback? openSaved,
}) {
  final challenged = challengedRevision(session, lesson, turn);
  ClaimSource snapshot(Passage p) {
    final excerpt = turn.selectedExcerpt(p);
    final original = excerpt == null ? null : turn.evidence;
    if (challengeSource(challenged, original) case final source?) {
      return source.describe(EvidenceUse.pending, '', p.text);
    }
    // Search results in the same reply may belong to different courses.
    final match = original != null
        ? lesson
        : session.engine.knowledge.documents
              .where(
                (l) =>
                    (l.title == p.origin ||
                        l.id == lesson.id && p.origin == null) &&
                    l.sections.any(
                      (s) =>
                          s.title == p.title &&
                          s.url == p.url &&
                          s.text.contains(p.text),
                    ),
              )
              .singleOrNull;
    final pos = match?.sectionIndex(p);
    final node = original == null ? null : turn.nodeId;
    return ClaimSource(
      excerpt ?? p,
      lesson: match?.id,
      node:
          match != null &&
              !match.isResearch &&
              pos != null &&
              (node == null || node.startsWith('lesson/${match.id}/turn/'))
          ? 'lesson/${match.id}/passage/$pos'
          : node,
      turn: match?.id == lesson.id ? turn.id : null,
      kind: session.store.webClips[match?.id]?.kind,
      originalDigest: original != null
          ? original.paragraphDigest ?? contentDigest(original.text)
          : null,
    );
  }

  final question = lesson.id.startsWith('wiki|inquiry|')
      ? session.store.journal.questions[lesson.id.split('|').last]
      : null;
  return editResearch(
    context,
    session,
    inquiry: question?.archived == false ? question : null,
    revision: revision,
    suggestion: turn.question,
    onSaved: onSaved,
    openSaved: openSaved,
    discussion: lesson.id,
    turn: turn.id,
    lesson: lesson.isResearch ? null : lesson.id,
    sources: [
      if (revision == null)
        for (final p in turn.reply.passages)
          if ((only == null || p == only) && p.text.trim().isNotEmpty)
            snapshot(p),
    ],
  );
}

Future<String?> recordNode(
  BuildContext context,
  StudyController session,
  KnowledgeNode node, {
  required VoidCallback openSaved,
}) {
  final lesson = node.lesson;
  final turn = session.store.graphs[lesson?.id]?.turns[node.turn];
  if (turn != null && lesson != null) {
    return recordTurn(
      context,
      session,
      lesson,
      turn,
      openSaved: openSaved,
      only: node.sourceIndex == null
          ? null
          : turn.reply.passages[node.sourceIndex!],
    );
  }
  final passages = node.kind == NodeKind.paper && lesson != null
      ? lesson.sections
      : node.evidence.take(1);
  return editResearch(
    context,
    session,
    lesson: lesson != null && !lesson.isResearch ? lesson.id : null,
    openSaved: openSaved,
    sources: [
      for (final p in passages)
        if (p.text.trim().isNotEmpty)
          ClaimSource(
            p,
            lesson: node.evidenceId,
            node: node.id,
            kind: node.clip?.kind,
          ),
    ],
  );
}

Future<String?> editResearch(
  BuildContext context,
  StudyController session, {
  Inquiry? inquiry,
  ClaimRevision? revision,
  ClaimRevision? restore,
  PracticeAttempt? attempt,
  List<ClaimSource> sources = const [],
  String suggestion = '',
  String? discussion,
  int? turn,
  String text = '',
  bool questionOnly = false,
  String? lesson,
  bool goal = false,
  ValueChanged<String>? onSaved,
  VoidCallback? openSaved,
}) async {
  if (!session.store.supportsJournal) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr.journalUpdate)));
    return null;
  }
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => _JournalEditor(
      session: session,
      inquiry: inquiry,
      revision: revision,
      restore: restore,
      attempt: attempt,
      sources: sources,
      suggestion: suggestion,
      discussion: discussion,
      turn: turn,
      text: text,
      questionOnly: questionOnly,
      lesson: lesson,
      goal: goal,
    ),
  );
  if (context.mounted && result != null) {
    if (onSaved != null) {
      onSaved(result);
      return result;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: Duration(seconds: openSaved == null ? 2 : 5),
          content: Text(tr.journalSaved),
          action: openSaved == null
              ? null
              : SnackBarAction(
                  label: tr.openSavedClaim,
                  onPressed: () {
                    if (!context.mounted ||
                        !session.store.journal.questions.containsKey(result)) {
                      return;
                    }
                    session.remember(StudyPosition(question: result));
                    openSaved();
                  },
                ),
        ),
      );
  }
  return result;
}

class _JournalEditor extends StatefulWidget {
  const _JournalEditor({
    required this.session,
    required this.inquiry,
    required this.revision,
    required this.restore,
    required this.attempt,
    required this.sources,
    required this.suggestion,
    required this.discussion,
    required this.turn,
    required this.text,
    required this.questionOnly,
    required this.lesson,
    required this.goal,
  });
  final StudyController session;
  final Inquiry? inquiry;
  final ClaimRevision? revision, restore;
  final PracticeAttempt? attempt;
  final String suggestion, text;
  final String? lesson, discussion;
  final int? turn;
  final List<ClaimSource> sources;
  final bool questionOnly, goal;
  @override
  State<_JournalEditor> createState() => _JournalEditorState();
}

class _JournalEditorState extends StudyEditor<_JournalEditor> {
  @override
  StudyController get session => widget.session;
  @override
  bool get hasEdits => edited || drafts.isNotEmpty;
  final form = GlobalKey<FormState>();
  final drafts =
      <
        (String?, String?),
        ({
          Inquiry? question,
          ClaimRevision? parent,
          ResearchJournal base,
          Map<TextEditingController, TextEditingValue> fields,
          List<ClaimSource> sources,
          List<ClaimSource> originals,
          List<String> notes,
          String? notice,
          String lesson,
          String task,
          String revisionId,
          DateTime? submitted,
          bool details,
          bool saveAs,
        })
      >{};
  String? savedQuestion;
  bool edited = false;
  List<TextEditingController> get fields => [
    title,
    goal,
    gap,
    claim,
    scope,
    reason,
    criterion,
    due,
  ];
  late ResearchJournal journal = widget.session.store.journal;
  String? notice;
  String questionId = journalId();
  String revisionId = journalId();
  DateTime? submittedAt;
  bool saveAs = false;
  final localEvidence = <String>[];
  late final Inquiry? turnQuestion =
      widget.inquiry == null && widget.discussion != null && widget.turn != null
      ? journal.questions.values
            .where(
              (q) =>
                  !q.archived &&
                  q.title == widget.suggestion.trim() &&
                  journal
                      .current(q.id)
                      .any(
                        (r) =>
                            !r.withdrawn &&
                            r.discussion == widget.discussion &&
                            r.turn == widget.turn,
                      ),
            )
            .singleOrNull
      : null;
  late Inquiry? selected = widget.inquiry ?? turnQuestion;
  late ClaimRevision? parent = widget.revision;
  late String lesson = selected?.lesson ?? widget.lesson ?? '';
  late final title = TextEditingController(
    text: selected?.title ?? widget.suggestion,
  );
  late final goal = TextEditingController(text: selected?.goal);
  late final gap = TextEditingController(text: selected?.gap);
  late final criterion = TextEditingController(text: selected?.criterion);
  late final due = TextEditingController(text: selected?.goalDue);
  late String task = selected?.goalTask ?? '';
  final dueFocus = FocusNode();
  late final claim = TextEditingController(
    text: widget.restore?.text ?? parent?.text ?? widget.text,
  );
  late final scope = TextEditingController(
    text: widget.restore?.scope ?? parent?.scope,
  );
  final reason = TextEditingController();
  late final sources = initialSources(widget.restore ?? parent);

  List<ClaimSource> initialSources(ClaimRevision? revision) {
    // Older reader notes may omit the course name or position. Never rewrite their keys.
    Record snapshot(ClaimSource s) {
      final p = s.passage;
      final course = session.engine.knowledge.courses
          .where((l) => l.id == s.lesson)
          .singleOrNull;
      final index = course?.sectionIndex(p);
      final node =
          s.node ??
          (index == null ? null : 'lesson/${s.lesson}/passage/$index');
      return (
        s.lesson,
        node,
        p.origin ?? course?.title,
        p.title,
        p.url,
        p.text,
        s.kind,
        s.paragraphDigest,
      );
    }

    final items = <ClaimSource>[...?revision?.sources];
    final seen = items.map(snapshot).toSet();
    for (final s in widget.sources) {
      if (!seen.add(snapshot(s)) &&
          s.use == EvidenceUse.pending &&
          s.reason.isEmpty) {
        continue;
      }
      items.add(s);
    }
    return items;
  }

  late final sourceKeys = [
    for (final s in sources) (key: UniqueKey(), original: s),
  ];
  @override
  bool busy = false;
  late bool details = widget.questionOnly || parent != null;
  final titleFocus = FocusNode(),
      claimFocus = FocusNode(),
      goalFocus = FocusNode();

  @override
  void dispose() {
    drafts.clear();
    for (final c in fields) {
      c.dispose();
    }
    titleFocus.dispose();
    claimFocus.dispose();
    goalFocus.dispose();
    dueFocus.dispose();
    super.dispose();
  }

  void markDirty() {
    if (!edited) setState(() => edited = true);
  }

  // A draft belongs to one destination and exists only while the editor is open.
  void choose(Inquiry? question, ClaimRevision? revision) {
    form.currentState?.clearError();
    if (edited) {
      drafts[(selected?.id, parent?.claim)] = (
        question: selected,
        parent: parent,
        base: journal,
        fields: {for (final c in fields) c: c.value},
        sources: List.of(sources),
        originals: [for (final item in sourceKeys) item.original],
        notes: List.of(localEvidence),
        notice: notice,
        lesson: lesson,
        task: task,
        revisionId: revisionId,
        submitted: submittedAt,
        details: details,
        saveAs: saveAs,
      );
    }
    final draft = drafts.remove((question?.id, revision?.claim));
    selected = question;
    parent = revision;
    sources.clear();
    sourceKeys.clear();
    localEvidence.clear();
    if (draft != null) {
      selected = draft.question;
      parent = draft.parent;
      lesson = draft.lesson;
      task = draft.task;
      details = draft.details;
      saveAs = draft.saveAs;
      notice = draft.notice;
      submittedAt = draft.submitted;
      revisionId = draft.revisionId;
      for (final e in draft.fields.entries) {
        e.key.value = e.value;
      }
      sources.addAll(draft.sources);
      sourceKeys.addAll([
        for (final s in draft.originals) (key: UniqueKey(), original: s),
      ]);
      localEvidence.addAll(draft.notes);
      edited = true;
      if (!identical(draft.base, journal)) reload();
      return;
    }
    revisionId = journalId();
    submittedAt = null;
    saveAs = false;
    notice = null;
    title.text = question?.title ?? widget.suggestion;
    criterion.text = question?.criterion ?? '';
    due.text = question?.goalDue ?? '';
    task = question?.goalTask ?? '';
    gap.text = question?.gap ?? '';
    goal.text = question?.goal ?? '';
    lesson = question?.lesson ?? widget.lesson ?? '';
    claim.text = revision?.text ?? widget.text;
    scope.text = revision?.scope ?? '';
    reason.clear();
    sources.addAll(initialSources(revision));
    sourceKeys.addAll([
      for (final s in sources) (key: UniqueKey(), original: s),
    ]);
    details = revision != null;
    edited = false;
  }

  void mergeEvidence(ClaimRevision old, ClaimRevision? head) {
    final merged = <ClaimSource>[];
    final local = {
      for (final (i, s) in sources.indexed)
        sourceKeys[i].original.snapshotKey: s,
    };
    final prior = {for (final s in old.sources) s.snapshotKey: s};
    final remote = head?.sources ?? const <ClaimSource>[];
    void keepNote(ClaimSource s) {
      if (!localEvidence.contains(tr.journalSourceChanged)) {
        localEvidence.add(tr.journalSourceChanged);
      }
      if (s.reason.isNotEmpty || s.use != EvidenceUse.pending) {
        localEvidence.add(
          [tr.journalLocalEvidence, evidenceLabel(s.use), s.reason].join(' · '),
        );
      }
    }

    for (final fresh in remote) {
      final before =
          prior[fresh.snapshotKey] ??
          prior.values
              .where(
                (s) =>
                    s.paragraphDigest == fresh.paragraphDigest &&
                    fresh.isExcerptOf(s),
              )
              .singleOrNull;
      if (before == null) {
        merged.add(fresh);
        continue;
      }
      final draft = local.remove(before.snapshotKey);
      if (draft == null) continue; // This form explicitly unlinked it.
      if (contentDigest(draft) == contentDigest(before)) {
        merged.add(fresh);
        continue;
      }
      final changeUse = draft.use != before.use && draft.use != fresh.use;
      final changeReason =
          draft.reason != before.reason && draft.reason != fresh.reason;
      final shorter = draft.excerptKey != before.excerptKey;
      final keepText = shorter && draft.isExcerptOf(fresh);
      if (changeUse && fresh.use != before.use ||
          changeReason && fresh.reason != before.reason ||
          shorter && !keepText) {
        keepNote(draft);
      }
      merged.add(
        fresh.describe(
          changeUse && fresh.use == before.use ? draft.use : fresh.use,
          changeReason && fresh.reason == before.reason
              ? draft.reason
              : fresh.reason,
          keepText ? draft.passage.text : fresh.passage.text,
        ),
      );
    }
    for (final entry in local.entries) {
      if (head == null ||
          prior.containsKey(entry.key) ||
          widget.restore != null) {
        keepNote(entry.value);
      } else {
        merged.add(entry.value);
      }
    }
    sources
      ..clear()
      ..addAll(merged);
    sourceKeys
      ..clear()
      ..addAll([for (final s in sources) (key: UniqueKey(), original: s)]);
  }

  void reload() {
    if (!mounted) return;
    journal = widget.session.store.journal;
    submittedAt = null;
    final prior = selected;
    final fresh = journal.questions[prior?.id ?? questionId];
    final removed = prior != null && fresh == null || fresh?.archived == true;
    if (fresh != null && !removed) {
      if (title.text == prior?.title) title.text = fresh.title;
      if (goal.text == prior?.goal) goal.text = fresh.goal;
      if (gap.text == prior?.gap) gap.text = fresh.gap;
      if (criterion.text == (prior?.criterion ?? '')) {
        criterion.text = fresh.criterion ?? '';
      }
      if (due.text == (prior?.goalDue ?? '')) due.text = fresh.goalDue ?? '';
      if (task == (prior?.goalTask ?? '')) task = fresh.goalTask ?? '';
      if (lesson == (prior?.lesson ?? '')) lesson = fresh.lesson ?? '';
      if (practiceTasks[lesson]?.contains(task) != true) task = '';
    }
    if (removed) questionId = journalId();
    selected = removed ? null : fresh;
    final saved = journal.revisions[revisionId];
    if (saved != null) revisionId = journalId();
    final old = saved ?? parent;
    if (old != null) {
      parent = selected == null
          ? null
          : journal
                .current(selected!.id)
                .where((r) => r.claim == old.claim && !r.withdrawn)
                .singleOrNull;
      if (parent case final head?) {
        if (claim.text == old.text) claim.text = head.text;
        if (scope.text == old.scope) scope.text = head.scope;
      }
      mergeEvidence(old, parent);
    }
    saveAs = removed || old != null && parent == null;
    notice = removed
        ? tr.journalAnother
        : saveAs
        ? tr.journalNewClaim
        : tr.journalReapply;
    edited = true;
  }

  void preview(String target) {
    final prior = parent;
    final contextLines = [
      if (target.isNotEmpty) '${tr.inquiryTitle} · $target',
      if (selected == null) ...[
        if (session.lessonFor(lesson) case final course? when lesson.isNotEmpty)
          '${tr.inquiryCourse} · ${course.title}',
        if (goal.text.trim().isNotEmpty)
          '${tr.inquiryGoal} · ${goal.text.trim()}',
        if (criterion.text.trim().isNotEmpty)
          '${tr.goalCriterion} · ${criterion.text.trim()}',
        for (final scenario in scenarios(lesson))
          if (scenario.id == task) '${tr.goalTask} · ${scenario.title}',
        if (due.text.trim().isNotEmpty)
          '${tr.goalReviewOn} · ${due.text.trim()}',
      ],
    ];
    String details(
      String text,
      String scope,
      String why,
      List<ClaimSource> items,
    ) => [
      text.trim(),
      if (scope.trim().isNotEmpty) '${tr.claimScope} · ${scope.trim()}',
      if (why.trim().isNotEmpty) '${tr.claimReason} · ${why.trim()}',
      for (final s in items)
        '${evidenceLabel(s.use)} · ${s.passage.title}\n${s.passage.text}\n${s.reason}',
    ].where((item) => item.isNotEmpty).join('\n\n');
    showDialog<void>(
      context: context,
      builder: (ctx) => DeskDialog(
        width: 600,
        title: Text(tr.claimPreview),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (contextLines.isNotEmpty) ...[
              Text(contextLines.join('\n'), style: ctx.desk.help),
              const SizedBox(height: 16),
            ],
            if (prior != null) ...[
              Text(tr.claimBefore, style: ctx.desk.label),
              deskCopyableText(
                details(prior.text, prior.scope, prior.reason, prior.sources),
                style: ctx.desk.help,
              ),
              const Divider(height: 24),
            ],
            Text(tr.claimAfter, style: ctx.desk.label),
            deskCopyableText(
              details(claim.text, scope.text, reason.text, sources),
              style: ctx.desk.prose,
            ),
            if (gap.text.isNotEmpty)
              Text('${tr.inquiryGap} · ${gap.text}', style: ctx.desk.help),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.close),
          ),
        ],
      ),
    );
  }

  bool get hasPlan =>
      task.isNotEmpty ||
      due.text.trim().isNotEmpty ||
      criterion.text.trim().isNotEmpty;
  bool get invalidDate =>
      due.text.trim().isNotEmpty && !validReviewDay(due.text.trim());

  Future<void> save() async {
    if (busy) return;
    if (!details &&
        selected == null &&
        hasPlan &&
        (goal.text.trim().isEmpty || invalidDate)) {
      setState(() => details = true);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || busy) return;
    }
    final errors = form.currentState!.validateGranularly();
    if (errors.isNotEmpty) {
      final source = errors.first.context
          .findAncestorStateOfType<_SourceFieldState>();
      final first =
          (selected == null || widget.questionOnly) && title.text.trim().isEmpty
          ? titleFocus
          : !widget.questionOnly && claim.text.trim().isEmpty
          ? claimFocus
          : source?.excerptFocus ??
                ((widget.goal || hasPlan) && goal.text.trim().isEmpty
                    ? goalFocus
                    : dueFocus);
      first.requestFocus();
      return;
    }
    if (!identical(journal, widget.session.store.journal)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.journalConflict)));
      return;
    }
    setState(() => busy = true);
    if (widget.attempt case final a?
        when journal.attempts[a.id]?.fingerprint != a.fingerprint ||
            journal.attempts[a.id]?.reviewed != true) {
      setState(() {
        busy = false;
        notice = tr.practiceConflict;
      });
      return;
    }
    final now = submittedAt ??= DateTime.now().toUtc();
    final q =
        selected?.edit(
          changedAt: now,
          title: widget.questionOnly ? title.text.trim() : null,
          lesson: widget.questionOnly ? lesson : null,
          goalTask: task,
          goalDue: due.text.trim(),
          criterion:
              hasPlan ||
                  selected?.criterion != null ||
                  selected?.goalTask != null ||
                  selected?.goalDue != null
              ? criterion.text.trim()
              : null,
          goal: goal.text.trim(),
          gap: gap.text.trim(),
        ) ??
        Inquiry(
          id: questionId,
          goalTask: task.isEmpty ? null : task,
          goalDue: due.text.trim().isEmpty ? null : due.text.trim(),
          criterion: hasPlan ? criterion.text.trim() : null,
          title: title.text.trim(),
          goal: goal.text.trim(),
          gap: gap.text.trim(),
          updated: now,
          lesson: lesson.isEmpty ? null : lesson,
        );
    final id = revisionId;
    final rev = widget.questionOnly
        ? null
        : ClaimRevision(
            id: id,
            question: q.id,
            claim: parent?.claim ?? id,
            previous: parent?.id,
            attempt: widget.attempt?.id,
            discussion: widget.discussion ?? parent?.discussion,
            turn: widget.turn ?? parent?.turn,
            created: now,
            text: claim.text.trim(),
            scope: scope.text.trim(),
            sources: List.unmodifiable(sources),
            reason: reason.text.trim(),
          );
    if (parent case final prior?
        when rev != null &&
            !prior.withdrawn &&
            prior.text == rev.text &&
            prior.scope == rev.scope &&
            rev.reason.isEmpty &&
            prior.discussion == rev.discussion &&
            prior.turn == rev.turn &&
            selected?.gap == q.gap &&
            selected?.goal == q.goal &&
            contentDigest(prior.sources) == contentDigest(rev.sources)) {
      setState(() {
        busy = false;
        notice = tr.claimUnchanged;
      });
      claimFocus.requestFocus();
      return;
    }
    final location = widget.session.store.position;
    final keepTab =
        location != null &&
        location.question == q.id &&
        location.lesson == null;
    final ok = await commitJournal(
      context,
      widget.session,
      journal.update(inquiry: q, revision: rev),
      inquiry: q.id,
      onReload: reload,
      onSuccess: keepTab && (rev == null || location.tab == InquiryTab.history)
          ? location.inquiry(journal)
          : StudyPosition(
              question: q.id,
              revision: rev?.id,
              tab: keepTab && location.tab == InquiryTab.evidence
                  ? InquiryTab.evidence
                  : InquiryTab.claims,
            ),
      pickedExcerpts: {
        if (parent != null)
          for (final s in sources)
            if (widget.sources.any(s.isExcerptOf) ||
                (widget.restore?.sources.any(s.isExcerptOf) ?? false))
              s.excerptKey,
      },
    );
    if (!mounted) return;
    if (ok) {
      widget.session.activeInquiry = q.id;
      if (drafts.isEmpty) {
        Navigator.pop(context, q.id);
        return;
      }
      setState(() {
        savedQuestion = q.id;
        if (q.id == questionId) questionId = journalId();
        busy = false;
        edited = false;
        journal = widget.session.store.journal;
        final next = drafts.values.last;
        choose(next.question, next.parent);
        notice = [
          tr.journalNext,
          if (notice != tr.journalReapply) ?notice,
        ].join(' ');
      });
    } else {
      setState(() => busy = false);
    }
  }

  Widget field(
    String label,
    TextEditingController controller, {
    FocusNode? focus,
    String? hint,
    bool required = false,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DeskField(
      label,
      child: TextFormField(
        controller: controller,
        focusNode: focus,
        autofocus:
            focus ==
            (widget.questionOnly ||
                    selected == null && widget.suggestion.trim().isEmpty
                ? titleFocus
                : claimFocus),
        style: context.desk.prose,
        minLines: lines,
        maxLines: lines > 1 ? 8 : 2,
        decoration: InputDecoration(hintText: hint, hintMaxLines: 2),
        validator: (s) =>
            (required || controller == goal && hasPlan) &&
                (s == null || s.trim().isEmpty)
            ? tr.journalRequired
            : controller == due && invalidDate
            ? tr.goalDateError
            : null,
        onChanged: (_) {
          if (controller == goal || controller == title) {
            setState(() => edited = true);
          } else {
            markDirty();
          }
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final questions = journal.recent.where(
      (q) =>
          !q.archived &&
          (widget.attempt == null || q.lesson == widget.attempt?.lesson),
    );
    final labels = <String, String>{};
    final titles = <String, int>{};
    for (final q in questions) {
      titles.update(q.title, (n) => n + 1, ifAbsent: () => 1);
    }
    for (final q in questions) {
      if (titles[q.title] == 1) {
        labels[q.id] = q.title;
      } else {
        final summary = journal
            .current(q.id)
            .where((r) => !r.withdrawn)
            .firstOrNull
            ?.text;
        labels[q.id] =
            '#${labels.length + 1} · ${summary ?? q.goal} · ${q.title}';
      }
    }
    final claims = selected == null
        ? <ClaimRevision>[]
        : journal.current(selected!.id).where((c) => !c.withdrawn).toList();
    final c = context.desk;
    final question = widget.questionOnly;
    return guardEdits<String>(
      title: drafts.isNotEmpty ? tr.journalDiscardAll : null,
      result: savedQuestion,
      child: DeskDialog(
        key: ValueKey((selected?.id, parent?.claim)),
        width: 600,
        title: Text(
          question
              ? (selected == null ? tr.newInquiry : tr.editInquiry)
              : (parent == null ? tr.claimNew : tr.claimRevision),
        ),
        content: AbsorbPointer(
          absorbing: busy,
          child: Form(
            key: form,
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    [
                      notice ?? tr.journalDraft,
                      if (drafts.isNotEmpty) tr.journalPending,
                    ].join(' '),
                    style: c.help,
                  ),
                ),
                if (widget.attempt case final a?) ...[
                  Text(tr.practiceHistory, style: c.label),
                  deskCopyableText(
                    [
                      a.prompt,
                      '${tr.practiceFirst} · ${a.first}',
                      if (a.followUp.isNotEmpty)
                        '${tr.practiceReflect} · ${a.followUp}',
                      for (final (i, mark) in a.marks.indexed)
                        if (mark != true) '${tr.practiceNo} · ${a.rubric[i]}',
                    ].join('\n'),
                    style: c.help,
                  ),
                  const SizedBox(height: 16),
                ],
                for (final line in localEvidence)
                  deskCopyableText(line, style: c.help),
                if (!question &&
                    widget.inquiry == null &&
                    questions.isNotEmpty) ...[
                  DeskField(
                    tr.inquiryChoose,
                    help:
                        selected != null &&
                            selected?.id == turnQuestion?.id &&
                            parent == null
                        ? tr.journalSameTurn
                        : selected == null &&
                              titles.containsKey(title.text.trim())
                        ? tr.journalSameTitle
                        : null,
                    child: DeskSelect<String>(
                      label: tr.inquiryChoose,
                      value: selected?.id ?? '',
                      options: {'': tr.newInquiry, ...labels},
                      onChanged: (id) {
                        final target = journal.questions[id];
                        if (selected == target) return;
                        final draft = drafts.values
                            .where((d) => d.question?.id == target?.id)
                            .lastOrNull;
                        setState(() => choose(target, draft?.parent));
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (question || selected == null)
                  field(
                    tr.inquiryTitle,
                    title,
                    focus: titleFocus,
                    hint: tr.inquiryExample,
                    required: true,
                  )
                else ...[
                  if (widget.inquiry != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(selected!.title, style: c.itemTitle),
                    ),
                  if (claims.isNotEmpty && widget.inquiry == null) ...[
                    DeskField(
                      tr.claimSelect,
                      child: DeskSelect<String>(
                        value: parent?.id ?? '',
                        label: tr.claimSelect,
                        options: {
                          '': tr.claimAnother,
                          for (final v in claims) v.id: v.text,
                        },
                        onChanged: (id) {
                          if (id == (parent?.id ?? '')) return;
                          setState(
                            () => choose(selected, journal.revisions[id]),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ],
                if (!question) ...[
                  if (parent != null) ...[
                    Text(tr.claimPrior, style: c.label),
                    deskCopyableText(parent!.text, style: c.help),
                    const SizedBox(height: 12),
                  ],
                  field(
                    tr.claimText,
                    claim,
                    focus: claimFocus,
                    hint: tr.claimHint,
                    required: true,
                    lines: 3,
                  ),
                  if (sources.isEmpty)
                    Text(tr.claimNoEvidence, style: c.help)
                  else ...[
                    Text(tr.claimCaution, style: c.help),
                    for (final (i, source) in sources.indexed)
                      _SourceField(
                        key: sourceKeys[i].key,
                        original: sourceKeys[i].original,
                        source: source,
                        onChange: (s) {
                          markDirty();
                          sources[i] = s;
                        },
                        remove: () => setState(() {
                          edited = true;
                          sources.removeAt(i);
                          sourceKeys.removeAt(i);
                        }),
                      ),
                  ],
                  if (parent == null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: Icon(
                          details ? Icons.expand_less : Icons.expand_more,
                        ),
                        onPressed: () => setState(() => details = !details),
                        label: Text(tr.claimDetails),
                      ),
                    ),
                  if (details) field(tr.claimScope, scope),
                  if (parent != null) field(tr.claimReason, reason),
                ],
                if (details) ...[
                  field(tr.inquiryGap, gap),
                  if (question || selected == null)
                    field(
                      tr.inquiryGoal,
                      goal,
                      focus: goalFocus,
                      required: widget.goal,
                      hint: tr.inquiryGoalExample,
                    ),
                  if (question || selected == null)
                    DeskField(
                      tr.inquiryCourse,
                      child: DeskSelect<String>(
                        value: lesson,
                        label: tr.inquiryCourse,
                        options: {
                          '': tr.inquiryNoCourse,
                          for (final l
                              in widget.session.engine.knowledge.courses)
                            l.id: l.title,
                        },
                        onChanged: (v) => setState(() {
                          if (v != lesson) task = '';
                          lesson = v;
                          edited = true;
                        }),
                      ),
                    ),
                  if ((question || selected == null) &&
                      (widget.goal ||
                          goal.text.trim().isNotEmpty ||
                          hasPlan)) ...[
                    const SizedBox(height: 16),
                    field(
                      tr.goalCriterion,
                      criterion,
                      hint: tr.goalCriterionExample,
                      lines: 2,
                    ),
                    if (practiceLessons.contains(lesson)) ...[
                      DeskField(
                        tr.goalTask,
                        child: DeskSelect<String>(
                          label: tr.goalTask,
                          value: task,
                          options: {
                            '': tr.goalAny,
                            for (final s in scenarios(lesson)) s.id: s.title,
                          },
                          onChanged: (v) => setState(() {
                            task = v;
                            edited = true;
                          }),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    field(tr.goalDue, due, focus: dueFocus, hint: 'YYYY-MM-DD'),
                  ],
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (!question)
            TextButton(
              onPressed: busy
                  ? null
                  : () => preview(labels[selected?.id] ?? title.text.trim()),
              child: Text(tr.claimPreview),
            ),
          TextButton(
            onPressed: busy ? null : () => Navigator.maybePop(context),
            child: Text(tr.cancel),
          ),
          FilledButton(
            onPressed: busy ? null : save,
            child: Text(
              busy
                  ? tr.journalSaving
                  : saveAs
                  ? tr.journalSaveAs
                  : question
                  ? tr.journalSave
                  : parent == null
                  ? tr.claimSave
                  : tr.claimChange,
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceField extends StatefulWidget {
  const _SourceField({
    super.key,
    required this.source,
    required this.original,
    required this.onChange,
    required this.remove,
  });
  final ClaimSource source, original;
  final ValueChanged<ClaimSource> onChange;
  final VoidCallback remove;
  @override
  State<_SourceField> createState() => _SourceFieldState();
}

class _SourceFieldState extends State<_SourceField> {
  ClaimSource get original => widget.original;
  final excerptFocus = FocusNode();
  late final excerpt = TextEditingController(text: widget.source.passage.text);
  late final reason = TextEditingController(text: widget.source.reason);
  late EvidenceUse use = widget.source.use;
  @override
  void dispose() {
    excerptFocus.dispose();
    excerpt.dispose();
    reason.dispose();
    super.dispose();
  }

  void change() => widget.onChange(
    original.describe(use, reason.text.trim(), excerpt.text.trim()),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                [?evidenceOrigin(original), original.passage.title].join(' · '),
                style: context.desk.itemTitle.copyWith(
                  color: context.desk.readingColor,
                ),
              ),
            ),
            deskIconButton(
              tooltip: tr.claimRemove,
              onPressed: widget.remove,
              icon: const Icon(Icons.link_off, size: 16),
            ),
          ],
        ),
        DeskField(
          tr.claimSourceText,
          child: TextFormField(
            controller: excerpt,
            focusNode: excerptFocus,
            style: context.desk.value,
            minLines: 2,
            maxLines: 4,
            validator: (s) =>
                s == null ||
                    s.trim().isEmpty ||
                    !original.passage.text.contains(s.trim())
                ? tr.claimExact
                : null,
            onChanged: (_) => change(),
          ),
        ),
        const SizedBox(height: 8),
        DeskField(
          tr.claimUse,
          child: DeskSelect<EvidenceUse>(
            label: tr.claimUse,
            value: use,
            options: {
              for (final role in EvidenceUse.values) role: evidenceLabel(role),
            },
            onChanged: (v) {
              setState(() => use = v);
              change();
            },
          ),
        ),
        const SizedBox(height: 8),
        DeskField(
          tr.claimExplain,
          child: TextFormField(
            controller: reason,
            maxLines: 2,
            minLines: 1,
            style: context.desk.value,
            onChanged: (_) => change(),
          ),
        ),
      ],
    ),
  );
}
