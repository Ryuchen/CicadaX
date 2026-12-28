part of 'study_hub.dart';

class _InquiryView extends StatefulWidget {
  const _InquiryView({
    required this.hub,
    required this.question,
    required this.split,
    required this.leave,
  });
  final StudyHub hub;
  final Inquiry question;
  final bool split;
  final VoidCallback leave;
  @override
  State<_InquiryView> createState() => _InquiryViewState();
}

class _InquiryViewState extends State<_InquiryView> {
  StudyPosition? get place =>
      store.position?.question == q.id ? store.position : null;
  void showTab(
    InquiryTab next, [
    ClaimRevision? revision,
    ClaimSource? source,
  ]) {
    setState(
      () => session.remember(
        StudyPosition(
          question: q.id,
          revision: revision?.id,
          excerpt: revision?.locationOf(source),
          tab: next,
        ),
      ),
    );
  }

  void openRevision(ClaimRevision r) {
    if (r.question == q.id) {
      showTab(InquiryTab.history, r);
    } else {
      session.remember(
        StudyPosition(
          question: r.question,
          revision: r.id,
          tab: InquiryTab.history,
        ),
      );
      session.refreshViews();
    }
  }

  void openSource(
    ClaimRevision r,
    ClaimSource s,
    ClaimSource? current,
    String? id,
  ) {
    final target = session.engine.knowledge.courses
        .where((l) => l.id == s.lesson)
        .firstOrNull;
    final reading =
        target != null &&
        current != null &&
        id?.startsWith('lesson/${target.id}/passage/') == true;
    if (reading) store.lastLesson = target.id;
    session.remember(
      StudyPosition(
        question: q.id,
        revision: r.id,
        excerpt: r.locationOf(s),
        tab: place?.inquiry(journal).tab ?? InquiryTab.evidence,
        lesson: reading ? target.id : null,
        section: reading ? StudyPosition.sectionKey(current.passage) : null,
      ),
    );
    if (reading) {
      widget.hub.openLesson(target);
    } else if (id != null) {
      widget.hub.locate(id);
    }
  }

  bool saving = false;
  StudyController get session => widget.hub.session;
  StudyStore get store => session.store;
  ResearchJournal get journal => store.journal;
  Inquiry get q => widget.question;
  DeskColors get colors => context.desk;
  String get discussionId => 'wiki|inquiry|${q.id}';

  Future<void> commit(ResearchJournal next) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final before = q;
      final ok = await commitJournal(
        context,
        session,
        next,
        inquiry: before.id,
      );
      if (ok &&
          mounted &&
          session.activeInquiry == before.id &&
          next.questions[before.id]?.archived != before.archived) {
        session.activeInquiry = before.id;
        session.refreshViews();
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool?> confirmChange(
    String title,
    String warning,
    String excerpt,
    String action,
  ) => showDialog<bool>(
    context: context,
    builder: (ctx) => DeskDialog(
      title: Text(title),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(warning),
          const SizedBox(height: 12),
          deskCopyableText(excerpt, style: ctx.desk.help),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr.cancel)),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: ctx.desk.errorInk,
            foregroundColor: ctx.desk.paper,
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );

  Future<void> remove(ClaimRevision claim, ClaimSource source) async {
    final ok = await confirmChange(
      tr.hubRemoveExcerpt,
      tr.hubRemoveWarning,
      source.passage.text,
      tr.hubRemoveAction,
    );
    if (ok == true && mounted) {
      await commit(journal.removeExcerpt(claim.claim, source.excerptKey));
    }
  }

  Future<void> withdraw(ClaimRevision r) async {
    final ok = await confirmChange(
      tr.confirmWithdraw,
      tr.withdrawHelp,
      r.text,
      tr.claimWithdraw,
    );
    if (ok != true || !mounted) return;
    final now = DateTime.now().toUtc();
    await commit(
      journal.update(
        inquiry: q.edit(),
        revision: ClaimRevision(
          id: journalId(),
          claim: r.claim,
          question: q.id,
          previous: r.id,
          created: now,
          text: r.text,
          scope: r.scope,
          withdrawn: true,
          discussion: r.discussion,
          turn: r.turn,
          sources: r.sources,
        ),
      ),
    );
  }

  Future<void> addEvidence(ClaimRevision revision) async {
    final index = session.engine.knowledge;
    final selected = await showDialog<ClaimSource>(
      context: context,
      builder: (ctx) {
        var search = '';
        return StatefulBuilder(
          builder: (ctx, refresh) {
            final entries = <ClaimSource>[];
            for (final l in index.documents) {
              for (final (i, p) in l.sections.indexed) {
                if (p.text.trim().isEmpty ||
                    !'${l.title} ${p.title} ${p.text}'.toLowerCase().contains(
                      search,
                    )) {
                  continue;
                }
                entries.add(
                  ClaimSource(
                    Passage(p.title, p.text, p.url, p.origin ?? l.title),
                    lesson: l.id,
                    node: l.isResearch
                        ? 'study/${l.id}/passage/$i'
                        : 'lesson/${l.id}/passage/$i',
                    kind: store.webClips[l.id]?.kind,
                  ),
                );
              }
            }
            return DeskDialog(
              title: Text(tr.hubSelectText),
              width: 600,
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(hintText: tr.searchKnowledge),
                    onChanged: (v) =>
                        refresh(() => search = v.trim().toLowerCase()),
                  ),
                  SizedBox(
                    height: 300,
                    child: ListView.builder(
                      itemCount: entries.length,
                      itemBuilder: (_, i) {
                        final s = entries[i], p = s.passage;
                        return ListTile(
                          title: Text(
                            [?p.origin, p.title].join(' · '),
                            style: colors.itemTitle,
                          ),
                          subtitle: Text(
                            p.text,
                            style: colors.help,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => Navigator.pop(ctx, s),
                        );
                      },
                    ),
                  ),
                  if (entries.isEmpty) Text(tr.hubNoMatch, style: colors.help),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr.cancel),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted || selected == null) return;
    await editResearch(
      context,
      session,
      inquiry: q,
      revision: revision,
      sources: [selected],
    );
  }

  Future<void> challenge(ClaimRevision r, ClaimSource? source) async {
    final focus = source?.snapshot;
    final changed = source != null && review(source).needsReview;
    final lesson = Lesson.evidence(EvidenceStudy(discussionId, q.title, []));
    final node = 'claim/${r.id}';
    final graph = session.graph(discussionId);
    bool sameContext(String? id, Passage? evidence) =>
        id == node &&
        (source == null
            ? evidence == null
            : challengeSource(r, evidence) == source);
    bool matches(StudyTurn turn) => sameContext(turn.nodeId, turn.evidence);
    final previous = graph.turns.values.where(matches).lastOrNull;
    // Older versions could append a challenge to an unrelated revision.
    final parent = previous != null && graph.path(previous.id).every(matches)
        ? previous.id
        : null;
    // First questions share a null parent even when they refer to different sources.
    final pending = session.workingRequest;
    final waitingHere =
        pending != null &&
        pending.lesson == discussionId &&
        sameContext(pending.node, pending.focus);
    if (graph.cursor != parent || pending?.lesson == discussionId) {
      session.select(
        discussionId,
        waitingHere ? pending.parent : parent,
        followPending: waitingHere,
      );
    }
    final prompt = source == null ? tr.claimAskWithoutSource : tr.claimAsk;
    await showStudyTutor(
      context,
      session: session,
      lesson: lesson,
      focus: focus,
      draft: parent == null && !waitingHere ? '$prompt\n${r.text}' : null,
      title: changed ? tr.claimChallengeSnapshot : tr.claimChallenge,
      hint: changed ? tr.claimEarlierHint : tr.claimQuestionHint,
      node: node,
      openMap: () => showTab(InquiryTab.discussion),
      openResearch: () => showTab(InquiryTab.claims),
    );
  }

  Widget action(String label, IconData icon, VoidCallback tap) =>
      TextButton.icon(
        onPressed: saving ? null : tap,
        icon: Icon(icon, size: 16),
        label: Text(label),
      );

  SourceReview review(ClaimSource s) => SourceReview.check(
    s,
    session.engine.knowledge,
    store,
    widget.hub.canvas.currentState?.graph,
  );

  Widget sourceView(
    ClaimRevision r,
    ClaimSource s, {
    required bool historical,
    required bool selected,
  }) {
    final check = review(s), latest = check.current;
    final status = switch (check.status) {
      SourceStatus.same =>
        check.excerptOnly
            ? tr.claimExcerptMatch
            : s.kind == null
            ? tr.claimMatch
            : tr.hubClipSame,
      SourceStatus.unavailable => tr.journalUnavailable,
      SourceStatus.changed => tr.claimChanged,
      SourceStatus.version => tr.claimVersion,
      SourceStatus.moved => tr.claimMoved,
    };
    final key = check.key(r);
    final reviewable = !historical && !q.archived && check.needsReview;
    final prompt = reviewable && q.shouldReview(key, DateTime.now());
    final label = [
      evidenceLabel(s.use),
      ?evidenceOrigin(s),
      s.passage.title,
      ?s.documentVersion,
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (selected) Text(tr.hubReadingMark, style: colors.caption),
          Text(
            label.join(' · '),
            style: colors.label.copyWith(color: colors.readingColor),
          ),
          if (s.reason.isNotEmpty) Text(s.reason, style: colors.prose),
          const SizedBox(height: 8),
          Text('${tr.claimSnapshot} · $status', style: colors.help),
          deskCopyableText(s.passage.text, style: colors.prose),
          if (check.needsReview && latest != null) ...[
            const SizedBox(height: 12),
            Text(
              [
                tr.claimNow,
                latest.passage.title,
                ?latest.documentVersion,
              ].join(' · '),
              style: colors.label,
            ),
            deskCopyableText(latest.passage.text, style: colors.prose),
          ],
          Wrap(
            spacing: 6,
            children: [
              if (s.sourceNode case final id?
                  when widget.hub.canvas.currentState?.needsBody(id) == true)
                action(
                  widget.hub.canvas.currentState!.bodyFailed(id)
                      ? tr.retry
                      : tr.hubCheckNow,
                  Icons.compare_arrows,
                  () => widget.hub.canvas.currentState?.hydrate(id),
                ),
              if (check.status != SourceStatus.unavailable &&
                  (latest?.node != null || s.node != null))
                action(
                  tr.claimOpenSource,
                  Icons.my_location,
                  () => openSource(r, s, latest, latest?.node ?? s.node),
                ),
              if (s.passage.url case final url?)
                action(
                  tr.openOriginal,
                  Icons.open_in_new_outlined,
                  () => openStudySource(context, url),
                ),
              if (!historical && !q.archived)
                action(
                  check.needsReview
                      ? tr.claimChallengeSnapshot
                      : tr.claimChallenge,
                  Icons.forum_outlined,
                  () => challenge(r, s),
                ),
              if (historical)
                action(tr.hubRemoveExcerpt, Icons.link_off, () => remove(r, s)),
            ],
          ),
          if (reviewable)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                if (latest != null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.edit_note, size: 16),
                    label: Text(tr.claimUpdate),
                    onPressed: saving
                        ? null
                        : () => editResearch(
                            context,
                            session,
                            inquiry: q,
                            revision: r,
                            restore: r.withSources([
                              for (final item in r.sources)
                                item == s ? latest : item,
                            ]),
                          ),
                  ),
                if (prompt) ...[
                  action(
                    tr.hubSnooze,
                    Icons.snooze,
                    () => commit(
                      journal.update(
                        inquiry: q.edit(
                          dismiss: key,
                          until: reviewDay(DateTime.now(), 1),
                        ),
                      ),
                    ),
                  ),
                  action(
                    tr.claimIgnore,
                    Icons.visibility_off_outlined,
                    () => commit(journal.update(inquiry: q.edit(dismiss: key))),
                  ),
                ] else ...[
                  Text(switch (q.dismissed[key]) {
                    final day? => '${tr.practiceReviewDate} · $day',
                    null => tr.hubVersionIgnored,
                  }, style: colors.help),
                  action(
                    tr.hubResumeReview,
                    Icons.undo,
                    () => commit(
                      journal.update(inquiry: q.edit(restoreReview: key)),
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget claimView(ClaimRevision r, ClaimRevision? head, InquiryTab tab) {
    final history = tab == InquiryTab.history,
        evidence = tab == InquiryTab.evidence;
    final previous = journal.revisions[r.previous];
    final selected = place?.revision == r.id ? place?.source(journal) : null;
    final changed = r.sources.any((s) {
      final item = review(s);
      return item.needsReview && q.shouldReview(item.key(r), DateTime.now());
    });
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            [
              if (history && head != null)
                head.id == r.id ? tr.hubNewestRevision : tr.hubEarlierRevision,
              r.created.toLocal().toString().substring(0, 16),
              if (r.withdrawn)
                tr.claimWithdrawn
              else if (r.sources.isEmpty)
                tr.claimNoEvidence
              else
                tr.hubEvidenceCount(r.sources.length),
              if (r.externallyEdited) tr.claimEdited,
              if (r.previous != null && previous == null)
                tr.claimMissingRevision,
              if (!history && changed) tr.claimReview,
            ].join(' · '),
            style: colors.caption,
          ),
          const SizedBox(height: 6),
          deskCopyableText(r.text, style: colors.itemTitle),
          if (r.scope.isNotEmpty)
            deskCopyableText(
              '${tr.claimScope} · ${r.scope}',
              style: colors.prose,
            ),
          if (r.reason.isNotEmpty)
            deskCopyableText(
              '${tr.claimReason} · ${r.reason}',
              style: colors.help,
            ),
          if (r.attempt != null)
            if (journal.attempts[r.attempt] case final a?)
              Align(
                alignment: Alignment.centerLeft,
                child: action(
                  tr.practiceHistory,
                  Icons.fact_check_outlined,
                  () => practice(
                    context,
                    session,
                    a.lesson,
                    inquiry: a.question,
                    inspect: a,
                    openRevision: openRevision,
                  ),
                ),
              )
            else
              Text(tr.practiceMissing, style: colors.help),
          if (history && previous != null)
            deskCopyableText(
              '${tr.claimPrior} · ${previous.text}',
              style: colors.help,
            ),
          if (!history && !evidence)
            for (final (i, s) in r.sources.indexed)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => showTab(InquiryTab.evidence, r, s),
                  icon: Icon(
                    Icons.format_quote,
                    size: 16,
                    color: colors.readingColor,
                  ),
                  label: Text(
                    '[${i + 1}] ${evidenceLabel(s.use)} · ${s.passage.title}',
                    style: colors.label.copyWith(color: colors.readingColor),
                  ),
                ),
              ),
          if (history || evidence)
            for (final s in [
              ...r.sources.where((s) => s == selected),
              ...r.sources.where((s) => s != selected),
            ])
              sourceView(r, s, historical: history, selected: s == selected),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              if (!q.archived && !history && !r.withdrawn) ...[
                if (!evidence)
                  action(
                    tr.claimRevision,
                    Icons.edit_outlined,
                    () =>
                        editResearch(context, session, inquiry: q, revision: r),
                  ),
                action(tr.hubPickTitle, Icons.add_link, () => addEvidence(r)),
                if (r.sources.isEmpty || !evidence)
                  action(
                    tr.claimChallenge,
                    Icons.forum_outlined,
                    () => challenge(r, r.sources.firstOrNull),
                  ),
                if (!evidence)
                  action(tr.claimWithdraw, Icons.undo, () => withdraw(r)),
              ],
              if (head != null &&
                  !q.archived &&
                  (history && head != r || r.withdrawn))
                action(
                  tr.claimRestore,
                  Icons.restore,
                  () => editResearch(
                    context,
                    session,
                    inquiry: q,
                    revision: head,
                    restore: r,
                  ),
                ),
              if (history)
                action(
                  tr.hubInVault,
                  Icons.open_in_new,
                  () => widget.hub.openVault('claim/${r.id}'),
                ),
            ],
          ),
          const Divider(height: 24),
        ],
      ),
    );
  }

  List<Widget> discussions(List<ClaimRevision> history) {
    final refs = <(String, int)>{
      if (store.graphs[discussionId] case final graph?)
        for (final thread in graph.threads)
          for (final turn in thread) (discussionId, turn.id),
      for (final r in history) ...[
        if (r.discussion != null && r.turn != null) (r.discussion!, r.turn!),
        for (final s in r.sources)
          if (s.lesson != null && s.turn != null) (s.lesson!, s.turn!),
      ],
    };
    return [
      if (refs.isEmpty) Text(tr.claimNoDiscussion, style: colors.help),
      for (final (lesson, id) in refs)
        if (store.graphs[lesson]?.turns[id] case final t?)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    t.branchLabel,
                    if (lesson != discussionId)
                      ?session.lessonFor(lesson)?.title,
                  ].join(' · '),
                  style: colors.caption,
                ),
                Text(t.question, style: colors.itemTitle),
              ],
            ),
            subtitle: Text(
              t.reply.text,
              style: colors.help,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => widget.hub.openTurn(lesson, id),
          )
        else
          Text(tr.claimRemoved, style: colors.help),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tab = place?.inquiry(journal).tab ?? InquiryTab.claims;
    final all = journal.history(q.id);
    final current = journal.current(q.id);
    final heads = {for (final r in current) r.claim: r};
    final visible = tab == InquiryTab.history ? all : current;
    final target = visible.where((r) => r.id == place?.revision).firstOrNull;
    final focus =
        target != null &&
        visible.length > 1 &&
        (tab == InquiryTab.history || tab == InquiryTab.evidence);
    final course = session.engine.knowledge.courses
        .where((l) => l.id == q.lesson)
        .firstOrNull;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 816),
        child: ListView(
          key: PageStorageKey((
            session,
            q.id,
            tab,
            place?.revision,
            place?.excerpt,
          )),
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  children: [
                    if (session.navigation.origin case final from?)
                      action(from.label, Icons.arrow_back, () {
                        session.navigation.origin = null;
                        widget.hub.navigate(from);
                      }),
                    action(
                      widget.split ? tr.hubViewList : tr.inquiryList,
                      widget.split
                          ? Icons.close_fullscreen
                          : session.navigation.origin == null
                          ? Icons.arrow_back
                          : Icons.list,
                      widget.leave,
                    ),
                  ],
                ),
                if (!q.archived)
                  FilledButton.icon(
                    onPressed: saving
                        ? null
                        : () => editResearch(context, session, inquiry: q),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(tr.claimNew),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            deskCopyableText(q.title, style: colors.sectionTitle),
            if (q.goal.isNotEmpty)
              Text('${tr.inquiryGoal} · ${q.goal}', style: colors.prose),
            if (q.goal.isNotEmpty)
              Text(goalStatus(journal, q), style: colors.help),
            if (q.gap.isNotEmpty)
              Text('${tr.inquiryGap} · ${q.gap}', style: colors.prose),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                if (!q.archived)
                  action(
                    tr.editInquiry,
                    Icons.edit_outlined,
                    () => editResearch(
                      context,
                      session,
                      questionOnly: true,
                      inquiry: q,
                    ),
                  ),
                if (course != null)
                  action(tr.openLesson, Icons.menu_book_outlined, () {
                    session.remember(
                      StudyPosition(
                        question: q.id,
                        tab: tab,
                        lesson: course.id,
                      ),
                      persist: false,
                    );
                    widget.hub.openLesson(course);
                  }),
                if (!q.archived && practiceLessons.contains(q.lesson))
                  action(
                    goalScenario(q)?.title ?? tr.practiceStart,
                    Icons.fact_check_outlined,
                    () => practice(
                      context,
                      session,
                      q.lesson!,
                      inquiry: q.id,
                      task: q.goalTask,
                      openRevision: openRevision,
                    ),
                  ),
                action(
                  tr.hubInVault,
                  Icons.open_in_new,
                  () => widget.hub.openVault('question/${q.id}'),
                ),
                action(
                  q.archived ? tr.inquiryRestore : tr.inquiryArchive,
                  q.archived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                  () => commit(
                    journal.update(inquiry: q.edit(archived: !q.archived)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            DeskTabs<InquiryTab>(
              value: tab,
              labels: {
                InquiryTab.claims: tr.claimLatest,
                InquiryTab.evidence: tr.claimEvidence,
                InquiryTab.discussion: tr.claimDiscussion,
                InquiryTab.history: tr.claimHistory,
              },
              onChanged: (v) => showTab(v),
            ),
            const SizedBox(height: 12),
            if (tab == InquiryTab.discussion)
              ...discussions(all)
            else ...[
              if (tab == InquiryTab.evidence) ...[
                Text(tr.claimCaution, style: colors.help),
                if (widget.hub.canvas.currentState case final map?
                    when map.cachedWeeks.isNotEmpty &&
                        all.any(
                          (r) => r.sources.any(
                            (s) => s.lesson?.startsWith('wiki|') == true,
                          ),
                        ))
                  Text(
                    '${tr.hubCachedScope} · ${map.indexedWeeks}/${map.cachedWeeks.length}',
                    style: colors.help,
                  ),
                if (widget.hub.canvas.currentState?.archiveUnavailable == true)
                  Text(tr.hubArchiveGap, style: colors.help),
              ],
              if (all.isEmpty) Text(tr.claimNoClaims, style: colors.help),
              if (all.any((r) => !heads.containsKey(r.claim))) ...[
                Text(
                  tr.journalBroken,
                  style: colors.help.copyWith(color: colors.errorInk),
                ),
                for (final id in {
                  for (final r in all) ...[
                    if (r.previous != null &&
                        !journal.revisions.containsKey(r.previous))
                      r.previous!,
                    ?journal.missingHeads[r.claim],
                  ],
                })
                  deskCopyableText(
                    '${tr.claimMissingRevision} · $id',
                    style: colors.help,
                  ),
              ],
              if (place?.revision != null &&
                      journal.revisions[place?.revision] == null ||
                  place?.excerpt != null && place?.source(journal) == null)
                Text(tr.hubMarkRemoved, style: colors.help),
              if (focus) ...[
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(tr.hubCurrentVersion, style: colors.label),
                    action(
                      tab == InquiryTab.history
                          ? tr.hubShowAllRevisions
                          : tr.hubShowAllClaims,
                      Icons.list,
                      () => showTab(tab),
                    ),
                  ],
                ),
                claimView(target, heads[target.claim], tab),
              ] else
                for (final r in visible) claimView(r, heads[r.claim], tab),
            ],
          ],
        ),
      ),
    );
  }
}
