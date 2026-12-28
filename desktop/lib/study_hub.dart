import 'package:material_ui/material_ui.dart';

import 'backend/repository_docs.dart';
import 'backend/search_excerpt.dart';
import 'backend/weekly_research.dart';
import 'backend/workbench.dart';
import 'course_note.dart';
import 'desk_controls.dart';
import 'desk_sidebar.dart';
import 'journal_editor.dart';
import 'knowledge_map.dart';
import 'language.dart';
import 'practice.dart';
import 'source_links.dart';
import 'source_review.dart';
import 'study_controller.dart';
import 'study_navigation.dart';
export 'study_navigation.dart' show DeskSection;
import 'tutor_pane.dart';
import 'visuals.dart';

part 'inquiry_view.dart';

List<Widget> hubLinks(
  DeskSection? selected,
  StudyController session,
  ValueChanged<DeskSection> open,
) => [
  if (session.store.position case final p?
      when selected == null &&
          p.lesson == null &&
          p.excerpt != null &&
          session.store.journal.questions.containsKey(p.question))
    DeskLink(
      icon: Icons.arrow_back,
      label: tr.hubBackClaim,
      onTap: () {
        session.activeInquiry = p.question;
        open(DeskSection.research);
      },
    ),
  for (final section in DeskSection.values)
    DeskLink(
      icon: section.icon,
      label: section.label,
      active: selected == section,
      onTap: () => open(section),
    ),
];

class StudyHub extends StatefulWidget {
  const StudyHub({
    super.key,
    required this.section,
    required this.session,
    required this.canvas,
    required this.navigate,
    required this.openLesson,
    required this.locate,
    required this.openTurn,
    required this.openVault,
    required this.weekly,
  });
  final DeskSection section;
  final StudyController session;
  final GlobalKey<KnowledgeMapState> canvas;
  final ValueChanged<DeskSection> navigate;
  final ValueChanged<Lesson> openLesson;
  final ValueChanged<String> locate, openVault;
  final void Function(String, int) openTurn;
  final VoidCallback weekly;
  @override
  State<StudyHub> createState() => _StudyHubState();
}

typedef _Reference = ({
  ClaimRevision revision,
  ClaimSource source,
  bool history,
});

class _StudyHubState extends State<StudyHub> {
  StudyController get session => widget.session;
  StudyStore get store => session.store;
  ResearchJournal get journal => store.journal;
  List<Lesson> get courses => session.engine.knowledge.courses;
  KnowledgeMapState? get map => widget.canvas.currentState;
  DeskColors get colors => context.desk;
  StudyNavigation get nav => session.navigation;
  StudyShelf get shelf => nav.shelf;
  InquiryListMode get mode => nav.mode;
  Perspective get perspective => nav.perspective;
  String get role => nav.role;
  bool allDue = false, allRecent = false, allPractice = false;
  final filters = <DeskSection, TextEditingController>{};
  TextEditingController get query => filters.putIfAbsent(
    widget.section,
    () => TextEditingController(text: nav.search[widget.section]),
  );

  @override
  void initState() {
    super.initState();
    restorePapers();
  }

  @override
  void didUpdateWidget(StudyHub oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section ||
        oldWidget.canvas != widget.canvas) {
      restorePapers();
    }
  }

  void restorePapers() {
    if (widget.section != DeskSection.library || shelf != StudyShelf.papers) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.section == DeskSection.library &&
          shelf == StudyShelf.papers) {
        map?.loadWeeks(compare: true);
      }
    });
  }

  @override
  void dispose() {
    for (final c in filters.values) {
      c.dispose();
    }
    super.dispose();
  }

  void openQuestion(
    String? id, {
    InquiryTab? tab,
    ClaimRevision? revision,
    ClaimSource? source,
  }) {
    final saved = store.position;
    setState(() {
      session.activeInquiry = id;
      if (id != null) {
        session.remember(
          tab == null && revision == null && saved?.question == id
              ? saved!.inquiry(journal)
              : StudyPosition(
                  question: id,
                  tab: tab ?? InquiryTab.claims,
                  revision: revision?.id,
                  excerpt: revision?.locationOf(source),
                ),
        );
      }
    });
    if (widget.section != DeskSection.research) {
      nav.origin = widget.section;
      if (nav.mode == InquiryListMode.gaps) nav.mode = InquiryListMode.active;
      widget.navigate(DeskSection.research);
    }
  }

  Future<void> create({bool goal = false}) async {
    final id = await editResearch(
      context,
      session,
      questionOnly: true,
      goal: goal,
      lesson: goal ? store.lastLesson ?? courses.firstOrNull?.id : null,
    );
    if (mounted && id != null) openQuestion(id);
  }

  Widget heading(String title, {Widget? action}) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        Text(title, style: colors.sectionTitle),
        ?action,
      ],
    ),
  );

  Widget row(
    IconData icon,
    String title,
    VoidCallback onTap, {
    String? detail,
    Widget? trailing,
    bool source = false,
    bool selected = false,
  }) => Material(
    color: selected ? colors.selectedSurface : colors.paper,
    child: InkWell(
      onTap: onTap,
      hoverColor: selected ? Colors.transparent : colors.frost,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.line)),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 17,
              color: selected
                  ? colors.actionColor
                  : source
                  ? colors.readingColor
                  : colors.secondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: selected
                        ? colors.itemTitle.copyWith(color: colors.actionColor)
                        : colors.itemTitle,
                  ),
                  if (detail != null && detail.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      detail,
                      style: colors.help,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing ??
                Icon(Icons.chevron_right, size: 16, color: colors.muted),
          ],
        ),
      ),
    ),
  );

  Widget button(IconData icon, String label, VoidCallback onTap) =>
      TextButton.icon(
        icon: Icon(icon, size: 16),
        label: Text(label),
        onPressed: onTap,
      );

  Widget newQuestion({bool goal = false}) => FilledButton.icon(
    onPressed: () => create(goal: goal),
    icon: const Icon(Icons.add, size: 16),
    label: Text(goal ? tr.hubStartGoal : tr.newInquiry),
  );

  Widget filter() => TextField(
    controller: query,
    style: colors.value,
    onChanged: (value) => setState(() {
      nav.search[widget.section] = value;
      if (widget.section == DeskSection.library) nav.clearDocumentSearch();
    }),
    decoration: InputDecoration(
      hintText: switch (widget.section) {
        DeskSection.library => tr.hubSearchShelf,
        DeskSection.knowledge => tr.hubFilterArea,
        _ => tr.hubFind,
      },
      prefixIcon: const Icon(Icons.search, size: 17),
      suffixIcon: query.text.isEmpty
          ? null
          : deskIconButton(
              tooltip: tr.clearSearch,
              onPressed: () => setState(() {
                query.clear();
                if (widget.section == DeskSection.library) {
                  nav.clearDocumentSearch();
                }
                nav.search.remove(widget.section);
              }),
              icon: const Icon(Icons.close, size: 16),
            ),
    ),
  );
  bool matches(String s) =>
      s.toLowerCase().contains(query.text.trim().toLowerCase());
  bool related(Inquiry q, ClaimRevision c) =>
      matches(q.title) ||
      matches(c.text) ||
      matches(c.scope) ||
      c.sources.any((s) => matches(s.passage.title) || matches(s.passage.text));
  Widget questionRow(Inquiry q) {
    final claims = journal.current(q.id).where((c) => !c.withdrawn);
    return row(
      q.archived ? Icons.inventory_2_outlined : Icons.help_outline,
      q.title,
      () => openQuestion(q.id),
      selected:
          widget.section == DeskSection.research &&
          q.id == session.activeInquiry,
      detail: [
        if (q.goal.isNotEmpty) q.goal,
        if (claims.isNotEmpty) claims.first.text,
        if (q.gap.isNotEmpty)
          '${tr.inquiryGap} · ${q.gap}'
        else if (claims.isEmpty || claims.every((c) => c.sources.isEmpty))
          tr.claimNoEvidence,
      ].join('\n'),
    );
  }

  void openRevision(ClaimRevision r) =>
      openQuestion(r.question, revision: r, tab: InquiryTab.history);

  Widget attemptRow(
    PracticeAttempt a, {
    bool resume = false,
    bool grouped = false,
  }) {
    final title =
        (grouped ? null : journal.questions[a.question]?.title) ??
        courses.where((l) => l.id == a.lesson).firstOrNull?.title ??
        a.lesson;
    final canContinue = resume && practiceLessons.contains(a.lesson);
    final canSchedule = a.reviewed && journal.latest.contains(a);
    return row(
      Icons.fact_check_outlined,
      title,
      () => practice(
        context,
        session,
        a.lesson,
        inquiry: a.question,
        inspect: canContinue && !a.resumable ? null : a,
        openRevision: openRevision,
      ),
      detail: [
        [
          for (final task in scenarios(
            a.lesson,
          ).where((s) => s.id == a.scenario))
            task.title,
          reviewDay(a.created),
          if (a.reviewed) tr.practiceSelf,
          practiceStatus(a),
        ].join(' · '),
        if (canSchedule && a.due != null) '${tr.practiceReviewDate} ${a.due}',
        if (transferred(journal, a)) tr.practiceTwo,
        if (a.reviewed)
          for (final (i, mark) in a.marks.indexed)
            if (mark != true) '${tr.practiceNo} · ${a.rubric[i]}',
      ].join('\n'),
      trailing: canSchedule
          ? PopupMenuButton<int>(
              tooltip: tr.practiceReviewDate,
              icon: const Icon(Icons.more_horiz, size: 18),
              itemBuilder: (_) => [
                PopupMenuItem(value: 1, child: Text(tr.practiceTomorrow)),
                PopupMenuItem(value: 7, child: Text(tr.practiceInWeek)),
                if (a.due != null)
                  PopupMenuItem(value: 0, child: Text(tr.practiceNone)),
              ],
              onSelected: (days) => commitJournal(
                context,
                session,
                journal.update(
                  attempt: a.review(
                    due: days == 0 ? null : reviewDay(DateTime.now(), days),
                  ),
                ),
                inquiry: a.question,
              ),
            )
          : null,
    );
  }

  List<Widget> today() {
    final now = DateTime.now();
    final course = courses.where((l) => l.id == store.lastLesson).firstOrNull;
    final first = course ?? courses.firstOrNull;
    final recent = journal.recent.where((q) => !q.archived).toList();
    final due =
        journal.latest
            .where(
              (a) =>
                  !a.reviewed ||
                  a.due != null && a.due!.compareTo(reviewDay(now)) <= 0,
            )
            .toList()
          ..sort((a, b) => (a.due ?? '').compareTo(b.due ?? ''));
    final scheduled =
        <({String? question, String? lesson}), List<PracticeAttempt>>{};
    for (final a in due) {
      final key = (
        question: a.question,
        lesson: a.question == null ? a.lesson : null,
      );
      (scheduled[key] ??= []).add(a);
    }
    final goalDue = <String>{};
    for (final q in recent) {
      final day = q.goalDue;
      if (q.goal.isEmpty || day == null || day.compareTo(reviewDay(now)) > 0) {
        continue;
      }
      final checked = goalReview(journal, q);
      if (checked != null &&
          checked.reviewed &&
          reviewDay(checked.created).compareTo(day) >= 0) {
        continue;
      }
      goalDue.add(q.id);
      scheduled.putIfAbsent((question: q.id, lesson: null), () => []);
    }
    final changes = <String, (ClaimRevision, ClaimSource)>{};
    for (final q in recent) {
      for (final c in journal.current(q.id).where((r) => !r.withdrawn)) {
        final changed = c.sources.where((s) {
          final check = SourceReview.check(
            s,
            session.engine.knowledge,
            store,
            map?.graph,
          );
          return check.needsReview && q.shouldReview(check.key(c), now);
        }).firstOrNull;
        if (changed != null) {
          changes[q.id] = (c, changed);
          scheduled.putIfAbsent((question: q.id, lesson: null), () => []);
          break;
        }
      }
    }
    final groups = scheduled.entries.toList();
    bool changed(String? id) => changes.containsKey(id);
    groups.sort((a, b) {
      final x = changed(a.key.question), y = changed(b.key.question);
      if (x != y) return x ? -1 : 1;
      return (a.value.firstOrNull?.due ?? '').compareTo(
        b.value.firstOrNull?.due ?? '',
      );
    });
    final resume = recent
        .where((q) => !scheduled.containsKey((question: q.id, lesson: null)))
        .toList();
    final place = store.position;
    final lastQ = journal.questions[place?.question];
    final lastR = journal.revisions[place?.revision];
    if (lastQ != null && resume.remove(lastQ)) resume.insert(0, lastQ);
    final reading = place?.lesson != null && place?.lesson == first?.id;
    return [
      heading(
        course == null && recent.isEmpty ? tr.hubGetStarted : tr.hubContinue,
        action: resume.length > 2
            ? TextButton(
                onPressed: () => setState(() => allRecent = !allRecent),
                child: Text(allRecent ? tr.searchLessExcerpt : tr.hubSeeAll),
              )
            : null,
      ),
      if (lastQ != null && resume.firstOrNull == lastQ && !reading)
        row(
          Icons.history,
          lastQ.title,
          () => openQuestion(lastQ.id),
          detail: [
            tr.hubReadingMark,
            ?lastR?.text,
            ?place?.source(journal)?.passage.text,
          ].join(' · '),
        ),
      if (first != null)
        row(
          Icons.menu_book_outlined,
          first.title,
          () => widget.openLesson(first),
          detail: reading && place?.section != null
              ? [
                  tr.hubReadingMark,
                  ?first.sections
                      .where(
                        (p) => StudyPosition.sectionKey(p) == place!.section,
                      )
                      .singleOrNull
                      ?.title,
                  ?place?.source(journal)?.passage.text,
                ].join(' · ')
              : course == null && first.id == 'boundary'
              ? tr.hubStartHint
              : first.lead,
          trailing: Icon(
            Icons.arrow_forward,
            size: 18,
            color: colors.actionColor,
          ),
        ),
      for (final q in resume.take(allRecent ? resume.length : 2))
        if (q != lastQ || reading) questionRow(q),
      if (recent.isEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: button(Icons.add, tr.hubStartInquiry, create),
        ),
      if (map?.archiveUnavailable == true)
        Text(tr.hubArchiveGap, style: colors.help),
      if (groups.isNotEmpty) ...[
        heading(
          changes.isEmpty && goalDue.isEmpty
              ? tr.practiceDue
              : tr.hubPendingActions,
          action: groups.length > 3
              ? TextButton(
                  onPressed: () => setState(() => allDue = !allDue),
                  child: Text(allDue ? tr.searchLessExcerpt : tr.hubSeeAll),
                )
              : null,
        ),
        if (changes.isNotEmpty) Text(tr.hubOnlySaved, style: colors.help),
        for (final group in groups.take(allDue ? groups.length : 3))
          if (journal.questions[group.key.question] case final q?)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row(
                  changed(q.id)
                      ? Icons.difference_outlined
                      : Icons.help_outline,
                  q.title,
                  () {
                    final pair = changes[q.id];
                    if (pair == null) {
                      openQuestion(q.id);
                    } else {
                      openQuestion(
                        q.id,
                        tab: InquiryTab.evidence,
                        revision: pair.$1,
                        source: pair.$2,
                      );
                    }
                  },
                  detail: changed(q.id)
                      ? tr.claimReview
                      : goalDue.contains(q.id)
                      ? tr.goalDueNow
                      : tr.practiceDue,
                  source: changed(q.id),
                ),
                if (lastQ == q && !reading && changed(q.id))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: button(
                      Icons.history,
                      tr.hubReadingMark,
                      () => openQuestion(q.id),
                    ),
                  ),
                if (goalDue.contains(q.id))
                  Padding(
                    padding: const EdgeInsets.only(left: 28),
                    child: goalDetail(q),
                  ),
                for (final a in group.value)
                  Padding(
                    padding: const EdgeInsets.only(left: 28),
                    child: attemptRow(a, resume: true, grouped: true),
                  ),
              ],
            )
          else
            for (final a in group.value) attemptRow(a, resume: true),
      ],
      heading(tr.hubQuickActions),
      Wrap(
        spacing: 12,
        children: [
          button(Icons.hub_outlined, tr.hubExplore, () => widget.locate('')),
          button(Icons.newspaper_outlined, tr.weeklyResearch, widget.weekly),
          button(
            Icons.school_outlined,
            tr.hubLearningChecks,
            () => widget.navigate(DeskSection.learning),
          ),
        ],
      ),
      const SizedBox(height: 24),
      Row(
        children: [
          Expanded(child: Text(tr.hubReadingHome, style: colors.label)),
          SizedBox(
            width: 36,
            height: 32,
            child: FittedBox(
              child: Switch(
                value: store.launchToday,
                onChanged: (v) {
                  setState(() => store.launchToday = v);
                  session.save();
                },
              ),
            ),
          ),
        ],
      ),
    ];
  }

  Widget goalDetail(Inquiry q) {
    final lesson = q.lesson, task = goalScenario(q);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(goalStatus(journal, q), style: colors.help),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            if (practiceLessons.contains(lesson))
              button(
                Icons.fact_check_outlined,
                task?.title ?? tr.practiceStart,
                () => practice(
                  context,
                  session,
                  lesson!,
                  inquiry: q.id,
                  task: task?.id,
                  openRevision: openRevision,
                ),
              )
            else if (courses.where((l) => l.id == lesson).firstOrNull
                case final l?)
              button(
                Icons.menu_book_outlined,
                tr.openLesson,
                () => widget.openLesson(l),
              ),
            if (q.goalDue != null || task == null)
              button(
                Icons.event_outlined,
                tr.goalPlan,
                () => editResearch(
                  context,
                  session,
                  questionOnly: true,
                  inquiry: q,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget practiceRow(Lesson lesson) {
    final items = scenarios(lesson.id);
    final plan = nextPractice(journal, lesson.id);
    final compact = MediaQuery.textScalerOf(context).scale(14) > 20;
    final task =
        plan.scenario ??
        items.where((s) => s.id == plan.resume?.scenario).firstOrNull;
    void start([String? task]) => practice(
      context,
      session,
      lesson.id,
      task: task,
      openRevision: openRevision,
    );
    return row(
      Icons.fact_check_outlined,
      lesson.title,
      () => start(),
      detail: [
        plan.resume == null ? tr.practiceUpNext : tr.practiceResume,
        if (task != null) task.title,
      ].join(' · '),
      trailing: PopupMenuButton<String>(
        tooltip: tr.practicePick,
        icon: compact ? const Icon(Icons.playlist_add_check) : null,
        onSelected: start,
        itemBuilder: (_) => [
          for (final item in items)
            PopupMenuItem(value: item.id, child: Text(item.title)),
        ],
        child: compact
            ? null
            : Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr.practicePick,
                      style: colors.label.copyWith(color: colors.actionColor),
                    ),
                    const Icon(Icons.expand_more, size: 16),
                  ],
                ),
              ),
      ),
    );
  }

  List<Widget> learning() {
    final goals = journal.recent.where((q) => !q.archived && q.goal.isNotEmpty);
    return [
      heading(tr.hubGoals, action: newQuestion(goal: true)),
      if (goals.isEmpty) Text(tr.hubGoalHint, style: colors.help),
      for (final q in goals) ...[
        row(
          Icons.flag_outlined,
          q.title,
          () => openQuestion(q.id),
          detail: [q.goal, if (q.gap.isNotEmpty) q.gap].join(' · '),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 32, top: 8),
          child: goalDetail(q),
        ),
      ],
      heading(tr.hubLearningChecks),
      Text(tr.practiceGuide, style: colors.help),
      for (final l in courses.where((l) => practiceLessons.contains(l.id)))
        practiceRow(l),
      if (journal.attempts.isNotEmpty) ...[
        heading(tr.practiceHistory),
        for (final a in journal.activity) ...[
          attemptRow(a),
          ...practiceLinks(a),
        ],
      ],
      heading(tr.hubCourses),
      for (final track in courses.map((l) => l.track).toSet()) ...[
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(track, style: colors.label),
        ),
        for (final l in courses.where((item) => item.track == track))
          courseRow(l),
      ],
    ];
  }

  Widget courseRow(Lesson l) {
    final done = store.completed.contains(l.id);
    final last = journal.activity.where((a) => a.lesson == l.id).firstOrNull;
    return row(
      done ? Icons.check_circle_outline : Icons.menu_book_outlined,
      l.title,
      () => widget.openLesson(l),
      detail: [
        done ? tr.hubCourseDone : tr.hubCourseUnread,
        if (last?.reviewed == true) tr.practiceSelf,
        if (last != null)
          practiceStatus(last)
        else if (practiceLessons.contains(l.id))
          tr.practiceUnverified,
      ].join(' · '),
    );
  }

  List<Widget> research() {
    final results = journal.recent.where((q) {
      if (q.archived != (mode == InquiryListMode.archived)) return false;
      final current = journal.current(q.id).where((c) => !c.withdrawn);
      if (mode == InquiryListMode.gaps &&
          q.gap.isEmpty &&
          current.isNotEmpty &&
          current.every((c) => c.sources.isNotEmpty)) {
        return false;
      }
      return matches(q.title) ||
          matches(q.goal) ||
          matches(q.gap) ||
          current.any((c) => related(q, c));
    }).toList();
    return [
      heading(tr.inquiryList, action: newQuestion()),
      filter(),
      const SizedBox(height: 12),
      DeskTabs<InquiryListMode>(
        value: mode,
        labels: {
          InquiryListMode.active: tr.inquiryActive,
          InquiryListMode.gaps: tr.hubOnlyGaps,
          InquiryListMode.archived: tr.inquiryArchived,
        },
        onChanged: (v) => setState(() => nav.mode = v),
      ),
      if (results.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            query.text.isNotEmpty
                ? tr.hubNoMatch
                : switch (mode) {
                    InquiryListMode.archived => tr.inquiryNoArchive,
                    InquiryListMode.gaps => tr.hubNoGaps,
                    InquiryListMode.active =>
                      journal.questions.isEmpty
                          ? tr.inquiryEmpty
                          : tr.hubNoActive,
                  },
            style: colors.help,
          ),
        ),
      for (final q in results) questionRow(q),
      if (journal.revisions.values.any(
        (c) => !journal.questions.containsKey(c.question),
      )) ...[
        heading(tr.hubOrphans),
        for (final c in journal.revisions.values.where(
          (c) => !journal.questions.containsKey(c.question),
        ))
          row(
            Icons.link_off,
            c.text,
            () => widget.openVault('claim/${c.id}'),
            detail: tr.inquiryNotFound,
          ),
      ],
    ];
  }

  void openClaim(ClaimRevision r, [ClaimSource? source]) {
    final historical = r.withdrawn || !journal.current(r.question).contains(r);
    openQuestion(
      r.question,
      revision: r,
      source: source,
      tab: historical
          ? InquiryTab.history
          : source == null
          ? InquiryTab.claims
          : InquiryTab.evidence,
    );
  }

  Iterable<Widget> practiceLinks(PracticeAttempt a) sync* {
    final revisions = journal.revisions.values.where(
      (r) => r.attempt == a.id && journal.questions.containsKey(r.question),
    );
    for (final r in revisions) {
      yield Align(
        alignment: Alignment.centerLeft,
        child: button(
          Icons.format_quote,
          r.sources.isEmpty ? tr.claimText : tr.claimEvidence,
          () => openClaim(r, r.sources.firstOrNull),
        ),
      );
    }
    if (revisions.isEmpty && journal.questions.containsKey(a.question)) {
      yield Align(
        alignment: Alignment.centerLeft,
        child: button(
          Icons.format_quote,
          tr.hubExerciseBasis,
          () => openQuestion(a.question, tab: InquiryTab.evidence),
        ),
      );
    }
  }

  List<Widget> knowledge() {
    final concepts = <(String, String), List<Lesson>>{};
    for (final l in courses) {
      for (final name in l.concepts) {
        (concepts[(l.track, name)] ??= []).add(l);
      }
    }
    final concept = concepts.entries
        .where((e) => 'track/${e.key.$1}/${e.key.$2}' == nav.focus)
        .firstOrNull;
    final course = courses
        .where((l) => 'lesson/${l.id}' == nav.focus)
        .firstOrNull;
    final scope = course != null ? [course] : concept?.value ?? courses;
    final ids = scope.map((l) => l.id).toSet();
    final focus = course?.title ?? concept?.key.$2;
    bool relevant(Lesson l) =>
        matches('${l.title} ${l.track} ${l.concepts.join(" ")}');
    final filtered = scope.where(relevant).map((l) => l.id).toSet();
    bool linked(ClaimSource s, Set<String> lessons) =>
        lessons.contains(s.lesson) ||
        lessons.contains(s.node?.split('/').elementAtOrNull(1)) &&
            s.node!.startsWith('lesson/');
    void select(String? node) => setState(() => nav.focus = node);
    final controls = <Widget>[
      heading(
        tr.hubRelations,
        action: button(
          Icons.hub_outlined,
          tr.hubExplore,
          () => widget.locate(focus == null ? '' : nav.focus!),
        ),
      ),
      if (focus != null)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${tr.hubFocus} · $focus', style: colors.itemTitle),
            deskIconButton(
              tooltip: tr.hubClearFocus,
              icon: const Icon(Icons.close),
              onPressed: () => select(null),
            ),
          ],
        ),
      DeskTabs<Perspective>(
        value: perspective,
        labels: {
          Perspective.claims: tr.hubAllClaims,
          Perspective.concepts: tr.hubDomain,
          Perspective.practice: tr.hubLearningLog,
        },
        onChanged: (v) => setState(() => nav.perspective = v),
      ),
      const SizedBox(height: 12),
      filter(),
      const SizedBox(height: 12),
    ];
    if (perspective == Perspective.concepts) {
      final visible = concepts.entries.where(
        (e) =>
            e.value.any((l) => ids.contains(l.id) && relevant(l)) &&
            (concept == null || e.key == concept.key),
      );
      return [
        ...controls,
        Text(tr.hubRelatedOnly, style: colors.help),
        if (visible.isEmpty && filtered.isEmpty)
          Text(tr.hubNoMatch, style: colors.help),
        for (final e in visible)
          row(
            Icons.hub_outlined,
            e.key.$2,
            () => select('track/${e.key.$1}/${e.key.$2}'),
            selected: e.key == concept?.key,
            detail: [e.key.$1, ...e.value.map((l) => l.title)].join(' · '),
          ),
        if (focus != null || filtered.isNotEmpty) ...[
          heading(tr.hubCourses),
          for (final l in scope.where(relevant))
            row(
              Icons.menu_book_outlined,
              l.title,
              () => select('lesson/${l.id}'),
              selected: l.id == course?.id,
              detail: l.concepts.join(' · '),
              trailing: deskIconButton(
                tooltip: tr.openLesson,
                icon: const Icon(Icons.open_in_new),
                onPressed: () => widget.openLesson(l),
              ),
            ),
        ],
      ];
    }
    if (perspective == Perspective.practice) {
      final attempts = journal.activity
          .where(
            (a) =>
                ids.contains(a.lesson) &&
                (filtered.contains(a.lesson) ||
                    matches([a.prompt, ...a.rubric, a.first].join(' '))),
          )
          .toList();
      return [
        ...controls,
        if (filtered.isEmpty && attempts.isEmpty)
          Text(tr.hubNoMatch, style: colors.help),
        if (attempts.isNotEmpty) ...[
          heading(
            allPractice ? tr.practiceHistory : tr.hubRecentPractice,
            action: attempts.length > 3
                ? TextButton(
                    onPressed: () => setState(() => allPractice = !allPractice),
                    child: Text(
                      allPractice ? tr.hubLessPractice : tr.hubAllPractice,
                    ),
                  )
                : null,
          ),
          for (final a in allPractice ? attempts : attempts.take(3)) ...[
            attemptRow(a),
            ...practiceLinks(a),
          ],
          if (filtered.isNotEmpty) heading(tr.hubCourses),
        ],
        for (final l in scope.where(relevant)) ...[
          courseRow(l),
          if (practiceLessons.contains(l.id))
            Align(
              alignment: Alignment.centerLeft,
              child: button(
                Icons.fact_check_outlined,
                tr.practiceStart,
                () => practice(
                  context,
                  session,
                  l.id,
                  openRevision: openRevision,
                ),
              ),
            ),
        ],
      ];
    }
    final entries = [
      for (final q in journal.recent)
        for (final c in journal.current(q.id))
          if (!c.withdrawn &&
              (focus == null ||
                  ids.contains(q.lesson) ||
                  c.sources.any((s) => linked(s, ids))) &&
              (related(q, c) ||
                  filtered.contains(q.lesson) ||
                  c.sources.any((s) => linked(s, filtered))) &&
              (role.isEmpty || c.sources.any((s) => s.use.name == role)))
            (q, c),
    ];
    return [
      ...controls,
      Align(
        alignment: Alignment.centerLeft,
        child: DeskSelect<String>(
          width: 210,
          value: role,
          label: tr.claimUse,
          options: {
            '': tr.hubAllUses,
            for (final r in EvidenceUse.values) r.name: evidenceLabel(r),
          },
          onChanged: (v) => setState(() => nav.role = v),
        ),
      ),
      if (entries.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(
            journal.revisions.isEmpty ? tr.inquiryEmpty : tr.hubNoMatch,
            style: colors.help,
          ),
        ),
      for (final (q, c) in entries)
        row(
          Icons.account_tree_outlined,
          c.text,
          () => openClaim(
            c,
            c.sources
                .where((s) => role.isEmpty || s.use.name == role)
                .firstOrNull,
          ),
          detail: [
            q.title,
            if (c.sources.isEmpty) tr.claimNoEvidence,
            for (final s in c.sources)
              '${evidenceLabel(s.use)} ← ${s.passage.title}',
          ].join('\n'),
          source: true,
        ),
    ];
  }

  ({StudyShelf shelf, String key}) area(ClaimSource s) {
    final node = s.sourceNode ?? '';
    final lesson = s.lesson;
    if (node.endsWith('/note') && node.startsWith('lesson/')) {
      return (shelf: StudyShelf.notes, key: node);
    }
    if (map?.graph.personalDocs[node] case final doc?) {
      return (shelf: StudyShelf.documents, key: doc.root);
    }
    if (node.startsWith('doc/') || lesson?.startsWith('wiki|docs|') == true) {
      final path = map?.graph.documentPaths[node];
      final version = s.documentVersion;
      return (
        shelf: StudyShelf.documents,
        key: path == null || version == null ? node : 'doc/$path@$version',
      );
    }
    if (lesson != null && !lesson.startsWith('wiki|') ||
        node.startsWith('lesson/')) {
      return (
        shelf: StudyShelf.courses,
        key: 'lesson/${lesson ?? node.split('/')[1]}',
      );
    }
    if (lesson != null && lesson.startsWith('wiki|')) {
      final parts = lesson.split('|');
      if (parts.length >= 5 && queryWeek(parts[1]) == parts[1]) {
        final pid = parts[3] == 'paper' ? parts[4] : parts.elementAtOrNull(6);
        if (pid != null) {
          return (
            shelf: StudyShelf.papers,
            key: 'wiki|${parts[1]}|${parts[2]}|paper|$pid',
          );
        }
      }
      return (shelf: StudyShelf.papers, key: lesson);
    }
    return (
      shelf: node.startsWith('week/')
          ? StudyShelf.papers
          : StudyShelf.documents,
      key: node,
    );
  }

  Future<void> searchBodies(LazyDocumentSource source, String term) async {
    final current = session, scope = current.navigation;
    final request = ++scope.documentRequest;
    setState(() => scope.documentSearch = const AsyncSnapshot.waiting());
    AsyncSnapshot<Map<String, String>> result;
    try {
      final hits = await source.searchSections(term);
      result = AsyncSnapshot.withData(ConnectionState.done, hits);
    } catch (error, stack) {
      result = AsyncSnapshot.withError(ConnectionState.done, error, stack);
    }
    if (request != scope.documentRequest) return;
    scope.documentSearch = result;
    if (mounted) {
      setState(() {});
    } else {
      current.refreshViews();
    }
  }

  List<Widget> library() {
    final items = <Widget>[];
    final current = map;
    final direct = <String, List<_Reference>>{},
        impacted = <String, List<_Reference>>{};
    final term = query.text.trim();
    for (final question in journal.recent) {
      final heads = journal.current(question.id);
      for (final r in journal.history(question.id)) {
        for (final s in r.sources) {
          final origin = area(s);
          if (origin.shelf != shelf) continue;
          final entry = (
            revision: r,
            source: s,
            history: !heads.contains(r) || r.withdrawn,
          );
          (direct[origin.key] ??= []).add(entry);
          if (entry.history || question.archived) continue;
          final change = SourceReview.check(
            s,
            session.engine.knowledge,
            store,
            current?.graph,
          );
          if (change.needsReview && change.current != null) {
            final target = area(change.current!).key;
            (impacted[target] ??= []).add(entry);
          }
        }
      }
    }
    final rendered = <String>{};
    void add(String id, Widget tile) {
      if (!rendered.add(id)) return;
      items.add(tile);
      if (direct.remove(id) case final links?) items.add(references(id, links));
      if (impacted.remove(id) case final links?) {
        items.add(references(id, links, impact: true));
      }
    }

    final hits = nav.documentSearch.data;
    final failed = nav.documentSearch.hasError;
    final waiting =
        nav.documentSearch.connectionState == ConnectionState.waiting;
    bool partial = false, unreadRepo = false;
    switch (shelf) {
      case StudyShelf.courses:
        for (final l in courses) {
          if (matches('${l.title} ${l.lead} ${l.concepts.join(' ')}') ||
              l.sections.any((p) => matches('${p.title} ${p.text}'))) {
            add('lesson/${l.id}', courseRow(l));
          }
        }
      case StudyShelf.documents:
        if (current != null) {
          void document(
            String id,
            String node,
            String title,
            String detail,
            bool loaded,
          ) {
            final failed = current.bodyFailed(node);
            add(
              id,
              row(
                Icons.description_outlined,
                title,
                () => widget.locate(node),
                detail: failed ? '$detail · ${tr.hubBodyFailed}' : detail,
                trailing: loaded
                    ? null
                    : deskIconButton(
                        tooltip: failed ? tr.retry : tr.hubLoadBody,
                        icon: Icon(
                          failed ? Icons.refresh : Icons.download_outlined,
                        ),
                        onPressed: () async {
                          await current.hydrate(node);
                          if (mounted) setState(() {});
                        },
                      ),
              ),
            );
          }

          for (final doc in current.personalFiles) {
            partial |= doc.lines == null;
            final section = term.isEmpty
                ? null
                : doc.rows
                      .where(
                        (r) =>
                            matches(r['title']) || matches(doc.body(r) ?? ''),
                      )
                      .firstOrNull;
            if (section == null && !matches(doc.path)) continue;
            final excerpt = section == null
                ? ''
                : searchExcerpt(doc.body(section) ?? '', term, null);
            document(
              doc.root,
              section?['id'] ?? doc.root,
              doc.path,
              [
                tr.hubPersonal,
                if (section != null) section['title'],
                if (excerpt.isNotEmpty) current.plainText(excerpt),
              ].join(' · '),
              doc.lines != null,
            );
          }
          for (final doc in current.docs.files.values) {
            unreadRepo |= !doc.loaded;
            final root = 'doc/${doc.path}';
            final section = term.isEmpty
                ? null
                : doc.sections
                      .where(
                        (s) =>
                            matches(s.title) ||
                            matches(s.text) ||
                            !doc.loaded &&
                                hits?.containsKey('$root/${s.key}') == true,
                      )
                      .firstOrNull;
            if (section == null &&
                !matches('${doc.title} ${doc.path}') &&
                !matches(doc.text)) {
              continue;
            }
            final target = section == null ? root : '$root/${section.key}';
            final excerpt = section == null
                ? ''
                : doc.loaded
                ? searchExcerpt(section.text, term, null)
                : hits?[target] ?? '';
            document(
              '$root@${doc.sha}',
              target,
              doc.title,
              [
                if (section != null && section.title != doc.title)
                  section.title,
                if (excerpt.isNotEmpty && matches(excerpt))
                  current.plainText(excerpt),
                if (doc.path != doc.title) doc.path,
              ].join(' · '),
              doc.loaded,
            );
          }
          partial |= unreadRepo && hits == null;
        }
      case StudyShelf.papers:
        items.add(
          row(Icons.newspaper_outlined, tr.weeklyResearch, widget.weekly),
        );
        if (current != null) weeklyPapers(current, items, add);
        for (final study in store.researchStudies.values) {
          if (study.passages.isEmpty ||
              !matches(study.title) &&
                  !study.passages.any((p) => matches('${p.title} ${p.text}'))) {
            continue;
          }
          final clip = store.webClips[study.id];
          add(
            study.id,
            row(
              Icons.book_outlined,
              study.title,
              () => widget.locate('study/${study.id}'),
              detail: clip == null
                  ? tr.paperEvidence
                  : [
                      tr.clipEvidenceKind(clip.kind),
                      ?Uri.tryParse(study.passages.first.url ?? '')?.host,
                      reviewDay(clip.capturedAt),
                    ].join(' · '),
              source: true,
            ),
          );
        }
      case StudyShelf.notes:
        for (final entry in store.notes.entries) {
          final title =
              courses.where((l) => l.id == entry.key).firstOrNull?.title ??
              entry.key;
          if (!matches('$title ${entry.value}')) continue;
          final node = 'lesson/${entry.key}/note';
          add(
            node,
            row(
              Icons.edit_note,
              title,
              () => editCourseNote(context, session, entry.key),
              detail: entry.value,
              trailing: deskIconButton(
                tooltip: tr.noteOnCanvas,
                onPressed: () => widget.locate(node),
                icon: const Icon(Icons.hub_outlined, size: 16),
              ),
            ),
          );
        }
    }
    final saved = <Widget>[];
    for (final e in direct.entries) {
      final found = e.value
          .where(
            (v) => matches(
              [
                e.key,
                v.source.passage.title,
                v.source.passage.origin,
                v.source.passage.text,
                v.revision.text,
                journal.questions[v.revision.question]?.title,
              ].join(' '),
            ),
          )
          .toList();
      if (found.isEmpty) continue;
      final p = found.first.source.passage;
      saved.add(
        Text([?p.origin, p.title].join(' · '), style: colors.itemTitle),
      );
      saved.add(references(e.key, found));
    }
    return [
      heading(tr.deskCollections),
      Text(switch (shelf) {
        StudyShelf.courses => tr.hubIndexCourses,
        StudyShelf.documents => tr.hubIndexFiles,
        StudyShelf.papers => tr.hubIndexReports,
        StudyShelf.notes => tr.hubIndexNotes,
      }, style: colors.help),
      const SizedBox(height: 12),
      filter(),
      const SizedBox(height: 12),
      DeskTabs<StudyShelf>(
        value: shelf,
        labels: {
          StudyShelf.courses: tr.hubCourseLabel,
          StudyShelf.documents: tr.hubFileLabel,
          StudyShelf.papers: tr.hubPapersLabel,
          StudyShelf.notes: tr.hubNotesLabel,
        },
        onChanged: (v) {
          setState(() => nav.shelf = v);
          if (v == StudyShelf.papers) map?.loadWeeks(compare: true);
        },
      ),
      if (shelf == StudyShelf.documents && current?.loadingDocs == true)
        Text(tr.hubLoadingSources, style: colors.help),
      if (shelf == StudyShelf.documents && current?.docError == true)
        TextButton(onPressed: current?.loadDocs, child: Text(tr.retry)),
      if (partial)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(tr.hubIndexPartial, style: colors.help),
        ),
      if (current?.docs case final LazyDocumentSource source
          when shelf == StudyShelf.documents && unreadRepo && term.isNotEmpty)
        if (waiting)
          Text(tr.hubSearching, style: colors.help)
        else if (hits != null)
          Text(
            hits.length >= 30 ? tr.hubDocLimit : tr.hubDocScope,
            style: colors.help,
          )
        else if (term.length > 512)
          Text(tr.hubSearchShorter, style: colors.help)
        else
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (failed)
                Text(
                  tr.hubBodySearchFailed,
                  style: colors.help.copyWith(color: colors.errorInk),
                ),
              button(
                failed ? Icons.refresh : Icons.search,
                failed ? tr.retry : tr.hubSearchBodies,
                () => searchBodies(source, term),
              ),
            ],
          ),
      if (rendered.isEmpty &&
          saved.isEmpty &&
          !partial &&
          (shelf != StudyShelf.papers || current?.archiveUnavailable != true) &&
          (shelf != StudyShelf.documents ||
              current?.loadingDocs != true && current?.docError != true))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(
            term.isEmpty ? tr.hubNoSources : tr.hubNoMatch,
            style: colors.help,
          ),
        ),
      ...items,
      if (saved.isNotEmpty) ...[heading(tr.hubOldReferences), ...saved],
    ];
  }

  Widget references(String id, List<_Reference> links, {bool impact = false}) =>
      ExpansionTile(
        key: PageStorageKey((session, id, impact)),
        tilePadding: const EdgeInsets.only(left: 32, right: 4),
        childrenPadding: const EdgeInsets.only(left: 32),
        title: Wrap(
          spacing: 8,
          children: [
            Text(
              impact ? tr.hubImpacted : tr.hubReference,
              style: colors.label,
            ),
            Text(
              '${links.map((link) => link.revision.id).toSet().length}',
              style: colors.caption,
            ),
          ],
        ),
        children: [
          for (final link in links)
            row(
              Icons.format_quote,
              link.revision.text,
              () => openClaim(link.revision, link.source),
              detail: [
                if (link.history) tr.claimHistory,
                reviewDay(link.revision.created),
                journal.questions[link.revision.question]!.title,
                evidenceLabel(link.source.use),
                link.source.passage.title,
                ?link.source.documentVersion,
              ].join(' · '),
              source: true,
            ),
        ],
      );

  void weeklyPapers(
    KnowledgeMapState current,
    List<Widget> items,
    void Function(String, Widget) add,
  ) {
    final weeks = current.reports.keys.toList()..sort((a, b) => b.compareTo(a));
    if (current.cachedWeeks.isNotEmpty) {
      items.add(
        Text(
          '${tr.hubCachedScope} · ${current.indexedWeeks}/${current.cachedWeeks.length}',
          style: colors.help,
        ),
      );
    }
    if (current.archiveUnavailable) {
      items.add(Text(tr.hubArchiveGap, style: colors.help));
      items.add(
        Align(
          alignment: Alignment.centerLeft,
          child: button(
            Icons.refresh,
            tr.retry,
            () => current.loadWeeks(compare: true),
          ),
        ),
      );
    }
    if (weeks.isEmpty) return;
    final selected = weeks.contains(nav.week) ? nav.week! : weeks.first;
    final searching = query.text.trim().isNotEmpty;
    if (!searching) {
      items.add(
        DeskSelect<String>(
          width: 210,
          value: selected,
          label: tr.weeklyResearch,
          options: {for (final w in weeks) w: w},
          onChanged: (w) => setState(() => nav.week = w),
        ),
      );
    }
    String publication(String id) => id.replaceFirst(RegExp(r'v[0-9]+$'), '');
    for (final (i, w) in weeks.indexed) {
      if (!searching && selected != w) continue;
      final report = current.reports[w]!;
      final prior = current.reports[weeks.elementAtOrNull(i + 1)];
      final papers = report.papers.entries.where(
        (e) =>
            matches('$w ${e.key} ${e.value['title']}') ||
            (e.value['core'] as Json).values.any(
              (n) => matches(n['excerpt'] ?? ''),
            ),
      );
      if (searching && papers.isEmpty) continue;
      items.add(
        heading(
          w,
          action: button(
            Icons.open_in_new,
            tr.hubOpenReport,
            () => openStudySource(context, '$wikiRoot-$w'),
          ),
        ),
      );
      items.add(
        Text(
          prior == null
              ? tr.hubSourceUnavailable
              : '${tr.hubPreviousWeek} · ${prior.week}',
          style: colors.help,
        ),
      );
      final previous = prior?.papers.keys.map(publication).toSet() ?? {};
      for (final p in papers) {
        add(
          'wiki|$w|${report.stamp}|paper|${p.key}',
          row(
            Icons.article_outlined,
            p.value['title'],
            () => widget.locate('week/$w/paper/${p.key}'),
            detail: [
              p.key,
              if (prior != null)
                if (!previous.contains(publication(p.key)))
                  tr.hubAdded
                else if (!prior.papers.containsKey(p.key))
                  tr.hubNewVersion
                else if (contentDigest(prior.papers[p.key]['core']) !=
                    contentDigest(p.value['core']))
                  tr.claimChanged,
            ].join(' · '),
            source: true,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = journal.questions[session.activeInquiry];
    if (widget.section == DeskSection.research && q != null) {
      return LayoutBuilder(
        builder: (context, box) {
          final split =
              box.maxWidth >= 1040 &&
              MediaQuery.textScalerOf(context).scale(14) <= 20;
          final detail = _InquiryView(
            hub: widget,
            question: q,
            split: split,
            leave: () => setState(() {
              nav.origin = null;
              session.activeInquiry = null;
            }),
          );
          return Row(
            children: [
              if (split) ...[
                SizedBox(width: 308, child: panel(research())),
                VerticalDivider(width: 1, thickness: 1, color: colors.line),
              ],
              Expanded(key: ValueKey(q.id), child: detail),
            ],
          );
        },
      );
    }
    return switch (widget.section) {
      DeskSection.today => panel(today()),
      DeskSection.learning => panel(learning()),
      DeskSection.research => panel(research()),
      DeskSection.knowledge => panel(knowledge()),
      DeskSection.library => panel(library()),
    };
  }

  Widget panel(List<Widget> items) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 816),
      child: ListView.builder(
        key: PageStorageKey((
          session,
          widget.section,
          widget.section == DeskSection.knowledge
              ? perspective.name
              : shelf.name,
        )),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
        itemCount: items.length,
        itemBuilder: (_, i) => items[i],
      ),
    ),
  );
}
