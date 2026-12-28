import 'language.dart';

import 'package:material_ui/material_ui.dart';

import 'backend/weekly_research.dart';
import 'backend/workbench.dart';
import 'learning_map.dart';
import 'source_links.dart';
import 'study_controller.dart';
import 'tutor_pane.dart';
import 'settings_page.dart';
import 'desk_controls.dart';
import 'visuals.dart';

class ResearchLibrary extends StatefulWidget {
  const ResearchLibrary(
    this.session, {
    super.key,
    required this.weeklySource,
    required this.openResearch,
    required this.readExcerpt,
  });
  final StudyController session;
  final WeeklySource weeklySource;
  final VoidCallback openResearch;
  final Future<String?> Function(CaseEvidence) readExcerpt;
  @override
  State<ResearchLibrary> createState() => _ResearchLibraryState();
}

class _ResearchLibraryState extends State<ResearchLibrary> {
  WeeklySource get shelf => widget.weeklySource;
  WeeklyReport? report;
  List<String> weeks = [];
  String tab = 'Questions', split = 'validation', query = '', notice = '';
  String? questionId;
  bool loading = true, retrieving = false;
  final search = TextEditingController();
  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    shelf.close();
    search.dispose();
    super.dispose();
  }

  Future<void> refresh([String? selected]) async {
    setState(() {
      loading = true;
      notice = '';
    });
    try {
      final cached = await shelf.cachedWeeks();
      final available = {...weeks, ...cached};
      if (report == null) {
        for (final week in cached) {
          try {
            final local = await shelf.report(week, online: false);
            if (!mounted) return;
            setState(() {
              weeks = cached;
              report = local;
              local.indexPapers(widget.session.engine.knowledge);
            });
            break;
          } catch (_) {
            continue;
          }
        }
      }
      bool indexFresh = false;
      if (selected == null) {
        try {
          available.addAll(await shelf.weeks());
          indexFresh = true;
        } catch (_) {
          /* Keep the local index. */
        }
      }
      if (!mounted) return;
      final sorted = available.toList()..sort((a, b) => b.compareTo(a));
      setState(() => weeks = sorted);
      if (sorted.isEmpty) {
        setState(
          () => notice = indexFresh ? tr.archiveEmpty : tr.archiveFailed,
        );
        return;
      }
      final week = selected ?? sorted.first;
      try {
        final local = await shelf.report(week, online: false);
        if (!mounted) return;
        setState(() {
          report = local;
          local.indexPapers(widget.session.engine.knowledge);
        });
      } catch (_) {
        /* Week may only exist in the remote archive. */
      }
      try {
        final remote = await shelf.report(week, online: true);
        if (!mounted) return;
        setState(() {
          report = remote;
          remote.indexPapers(widget.session.engine.knowledge);
          notice = (selected == null && !indexFresh)
              ? tr.indexUnavailable
              : tr.synced;
        });
      } catch (_) {
        if (!mounted) return;
        setState(
          () => notice = report == null
              ? tr.weekUnavailable(week)
              : tr.showingCache(week, report!.week),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => notice = tr.archiveFailed);
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> discuss(CaseEvidence evidence) async {
    if (retrieving) return;
    setState(() => retrieving = true);
    String? excerpt;
    try {
      excerpt = await widget
          .readExcerpt(evidence)
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      /* The archived locator remains available. */
    }
    if (!mounted) return;
    final study = evidence.study(excerpt);
    final stored = widget.session.store.researchStudies;
    if (excerpt != null || !stored.containsKey(study.id)) {
      stored[study.id] = study;
      widget.session.engine.knowledge.rebuild();
    }
    await widget.session.save();
    if (!mounted) return;
    setState(() => retrieving = false);
    await openResearchDiscussion(
      context,
      widget.session,
      stored[study.id]!,
      openResearch: widget.openResearch,
    );
    if (mounted) setState(() {});
  }

  Widget questions(WeeklyReport r) {
    final rows = r.cases
        .where(
          (c) => c['split'] == split && (c['id'] as String).contains(query),
        )
        .toList();
    final chosen =
        rows.where((c) => c['id'] == questionId).firstOrNull ??
        rows.where((c) => c['id'] == query).firstOrNull ??
        rows.firstOrNull;
    final items = chosen == null ? <CaseEvidence>[] : r.evidence(chosen);
    final groups = <(String, String), List<CaseEvidence>>{};
    for (final item in items) {
      groups.putIfAbsent((item.method, item.criterion), () => []).add(item);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DeskSelect<String>(
              value: split,
              width: 146,
              options: {
                for (final s in ['validation', 'test_public']) s: splitName(s),
              },
              onChanged: (s) => setState(() {
                split = s;
                questionId = null;
              }),
            ),
            SizedBox(
              width: 210,
              child: TextField(
                controller: search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 16),
                  hintText: '${tr.findId} · ${tr.exampleId}',
                ),
                onChanged: (v) => setState(() {
                  query = v.trim();
                  questionId = null;
                }),
              ),
            ),
            if (chosen != null)
              DeskSelect<String>(
                value: chosen['id'],
                width: 160,
                options: {
                  for (final c in rows) c['id']: tr.caseNumber(c['id']),
                },
                onChanged: (v) => setState(() => questionId = v),
              ),
          ],
        ),
        const SizedBox(height: 18),
        if (chosen == null)
          Text(tr.noQuestion)
        else ...[
          Text(
            "${splitName(chosen['split'])} / ${chosen['id']}",
            style: context.desk.pageTitle,
          ),
          Text(
            tr.caseTotals(
              items.map((i) => i.method).toSet().length,
              items.map((i) => i.paperId).toSet().length,
            ),
          ),
          for (final group in groups.values) ...[
            const SizedBox(height: 24),
            Text(
              group.first.name,
              style: context.desk.sectionTitle.copyWith(
                color: context.desk.readingColor,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              group.first.criterion,
              style: context.desk.prose.copyWith(color: context.desk.secondary),
            ),
            Divider(height: 20, color: context.desk.line),
            for (final item in group)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.paper['title'], style: context.desk.sectionTitle),
                    const SizedBox(height: 5),
                    SelectableText(
                      tr.citation(
                        item.paperId,
                        item.locator,
                        item.record['signal'],
                      ),
                      style: context.desk.help,
                    ),
                    Wrap(
                      spacing: 10,
                      children: [
                        TextButton.icon(
                          onPressed: () => openStudySource(context, item.url),
                          icon: const Icon(Icons.north_east, size: 15),
                          label: Text(tr.paperEvidence),
                        ),
                        TextButton.icon(
                          onPressed: retrieving ? null : () => discuss(item),
                          icon: const Icon(Icons.call_split, size: 15),
                          label: Text(tr.discussEvidence),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = report;
    final localizations = MaterialLocalizations.of(context);
    final instant = r == null ? null : DateTime.parse(r.stamp).toLocal();
    final date = instant == null
        ? ''
        : '${localizations.formatMediumDate(instant)} ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(instant))} ${instant.timeZoneName}';
    final inset = ((MediaQuery.sizeOf(context).width - 920) / 2).clamp(
      24.0,
      double.infinity,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(tr.weeklyResearch),
        actions: [
          deskIconButton(
            tooltip: tr.latestWeek,
            onPressed: loading ? null : refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (loading || retrieving)
            const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(inset, 22, inset, 32),
              children: [
                if (r != null) ...[
                  Wrap(
                    spacing: 18,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DeskSelect<String>(
                        value: r.week,
                        width: 152,
                        label: tr.weeklyResearch,
                        options: {for (final w in weeks) w: w},
                        onChanged: loading ? null : (w) => refresh(w),
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            openStudySource(context, '$wikiRoot-${r.week}'),
                        icon: const Icon(Icons.north_east, size: 16),
                        label: Text(tr.weeklyChanges),
                      ),
                    ],
                  ),
                  Text(
                    tr.snapshot(
                      date,
                      r.cases.length,
                      r.skills.length,
                      r.papers.length,
                    ),
                    style: context.desk.caption,
                  ),
                  if ((r.data['warnings'] as List? ?? []).isNotEmpty)
                    Text(tr.coverageWarning),
                ],
                if (notice.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: DeskNotice(
                            notice,
                            tone: r == null && notice != tr.archiveEmpty
                                ? NoticeTone.error
                                : NoticeTone.information,
                          ),
                        ),
                        if (r == null) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: loading ? null : refresh,
                            child: Text(tr.retry),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (retrieving) Text(tr.digestCheck),
                const SizedBox(height: 16),
                if (r != null) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: chinese ? 400 : 580,
                      ),
                      child: DeskTabs<String>(
                        value: tab,
                        labels: {
                          'Questions': tr.questions,
                          'Methods': tr.methods,
                          'Papers': tr.papers,
                          'Saved discussions': tr.savedDiscussions,
                        },
                        onChanged: (value) => setState(() => tab = value),
                      ),
                    ),
                  ),
                  const Divider(height: 26),
                ],
                if (tab == 'Questions' && r != null) questions(r),
                if (tab == 'Methods' && r != null)
                  for (final e in r.skills.entries)
                    ExpansionTile(
                      title: Text(e.value['name']),
                      subtitle: Text(e.value['acceptance']),
                      children: [
                        for (final record
                            in (e.value['evidence'] as Json).entries)
                          ListTile(
                            title: Text(r.papers[record.key]['title']),
                            subtitle: Text(
                              "${record.key} · ${record.value['signal']}",
                            ),
                            trailing: const Icon(Icons.north_east),
                            onTap: () => openStudySource(
                              context,
                              record.value['source'],
                            ),
                          ),
                      ],
                    ),
                if (tab == 'Papers' && r != null)
                  for (final e in r.papers.entries)
                    ExpansionTile(
                      title: Text(e.value['title']),
                      subtitle: Text(e.key),
                      children: [
                        ListTile(
                          title: Text(tr.openVersion),
                          trailing: const Icon(Icons.north_east),
                          onTap: () => openStudySource(context, e.value['url']),
                        ),
                        for (final note in (e.value['core'] as Json).entries)
                          ListTile(
                            title: Text(
                              {
                                    'method': tr.methodLabel,
                                    'finding': tr.finding,
                                    'question': tr.researchQuestion,
                                    'limitation': tr.limitation,
                                    'limitations': tr.limitation,
                                  }[note.key] ??
                                  note.key,
                            ),
                            subtitle: Text(note.value['excerpt']),
                            trailing: const Icon(Icons.north_east),
                            onTap: () =>
                                openStudySource(context, note.value['source']),
                          ),
                      ],
                    ),
                if (r == null
                    ? widget.session.store.researchStudies.isNotEmpty
                    : tab == 'Saved discussions') ...[
                  if (r == null)
                    Text(tr.savedDiscussions, style: context.desk.sectionTitle),
                  if (widget.session.store.researchStudies.isEmpty)
                    Text(tr.emptyDiscussions),
                  for (final study
                      in widget.session.store.researchStudies.values
                          .toList()
                          .reversed)
                    ListTile(
                      title: Text(study.title),
                      subtitle: Text(
                        tr.savedTurns(
                          widget.session.graph(study.id).turns.length,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final session = widget.session;
                        final graph = session.graph(study.id);
                        if (graph.cursor == null &&
                            graph.turns.isNotEmpty &&
                            session.workingLesson != study.id) {
                          session.select(study.id, graph.turns.keys.last);
                        }
                        await openResearchDiscussion(
                          context,
                          widget.session,
                          study,
                          openResearch: widget.openResearch,
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> openResearchDiscussion(
  BuildContext context,
  StudyController session,
  EvidenceStudy study, {
  required VoidCallback openResearch,
  Passage? evidence,
}) => Navigator.of(context).push<void>(
  deskRoute(
    builder: (_) => _Discussion(session, study, evidence, openResearch),
  ),
);

class _Discussion extends StatefulWidget {
  const _Discussion(this.session, this.study, this.evidence, this.openResearch);
  final VoidCallback openResearch;
  final Passage? evidence;
  final StudyController session;
  final EvidenceStudy study;
  @override
  State<_Discussion> createState() => _DiscussionState();
}

class _DiscussionState extends State<_Discussion> {
  bool map = false;
  bool resumed = false;
  @override
  Widget build(BuildContext context) {
    final study = widget.study,
        session = widget.session,
        lesson = Lesson.evidence(study);
    void showSources() {
      showDialog<void>(
        context: context,
        builder: (ctx) => DeskDialog(
          title: Text(tr.discussionSources),
          width: 580,
          content: SizedBox(
            width: 540,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (session.graph(study.id).turns.isNotEmpty)
                  Text(tr.discussionSourceHint, style: ctx.desk.help),
                for (final p in study.passages)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p.title),
                    subtitle: deskCopyableText(p.text, style: ctx.desk.prose),
                    trailing: p.url == null
                        ? null
                        : deskIconButton(
                            tooltip: tr.openOriginal,
                            icon: const Icon(Icons.north_east),
                            onPressed: () => openStudySource(context, p.url!),
                          ),
                  ),
              ],
            ),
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

    const book = Icon(Icons.menu_book_outlined, size: 16);
    return Scaffold(
      appBar: AppBar(
        title: Tooltip(message: study.title, child: Text(study.title)),
        actions: [
          if (MediaQuery.sizeOf(context).width >= 680 &&
              MediaQuery.textScalerOf(context).scale(13) < 20)
            TextButton.icon(
              onPressed: showSources,
              icon: book,
              label: Text(tr.viewDiscussionSources),
            )
          else
            deskIconButton(
              onPressed: showSources,
              icon: book,
              tooltip: tr.viewDiscussionSources,
            ),
        ],
      ),
      body: Center(
        child: SizedBox(
          width: map ? double.infinity : 752,
          child: ListenableBuilder(
            listenable: session,
            builder: (_, _) {
              final graph = session.graph(study.id);
              final previous = graph.turns[graph.cursor]?.evidence;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (session.storageError != null)
                    TextButton(
                      onPressed: session.save,
                      child: Text(session.storageError!),
                    ),
                  Expanded(
                    child: map
                        ? LearningMap(
                            lesson: lesson,
                            graph: graph,
                            open: (id) {
                              session.select(study.id, id);
                              setState(() {
                                map = false;
                                resumed = true;
                              });
                            },
                            save: session.save,
                            clear: null,
                          )
                        : TutorPane(
                            lesson: lesson,
                            evidence:
                                (resumed ? previous : widget.evidence) ??
                                previous ??
                                study.passages.firstOrNull,
                            onSettings: () async {
                              await Navigator.of(context).push<void>(
                                deskRoute(
                                  builder: (_) =>
                                      SettingsPage(session: session),
                                ),
                              );
                              if (mounted) session.refreshViews();
                            },
                            controller: session,
                            openResearch: () {
                              Navigator.of(context)
                                  .popUntil((route) => route.isFirst);
                              widget.openResearch();
                            },
                            openMap: () => setState(() => map = true),
                          ),
                  ),
                  if (map)
                    TextButton(
                      onPressed: () => setState(() => map = false),
                      child: Text(tr.returnTutor),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
