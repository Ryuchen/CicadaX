import 'document_text.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'backend/topic_week.dart';
import 'backend/weekly_research.dart';
import 'backend/workbench.dart';
import 'language.dart';
import 'source_links.dart';
import 'visuals.dart';

class TopicResearchPage extends StatefulWidget {
  const TopicResearchPage({
    super.key,
    required this.track,
    this.initialWeek,
    required this.topic,
    this.directory,
    this.weeklySource,
    required this.indexReport,
    required this.lessons,
    required this.readLesson,
    required this.related,
    required this.discuss,
  });
  final String track, topic;
  final String? initialWeek;
  final Directory? directory;
  final WeeklySource? weeklySource;
  final ValueChanged<WeeklyReport> indexReport;
  final List<Lesson> lessons;
  final ValueChanged<Lesson> readLesson;
  final VoidCallback related;
  final Future<void> Function(EvidenceStudy) discuss;
  @override
  State<TopicResearchPage> createState() => _TopicResearchPageState();
}

class _TopicResearchPageState extends State<TopicResearchPage> {
  late final shelf = widget.weeklySource ?? ResearchShelf(widget.directory!);
  List<String> weeks = [];
  String? selected, error;
  TopicWeek? current, previous;
  bool loading = true, cached = false, onlyNew = false, discussing = false;
  bool get hasBaseline => previous != null;
  bool isNew(TopicPaper p) =>
      hasBaseline &&
      !previous!.papers.any((old) => old.publication == p.publication);

  @override
  void initState() {
    super.initState();
    load(widget.initialWeek);
  }

  @override
  void dispose() {
    shelf.close();
    super.dispose();
  }

  Future<(WeeklyReport, bool)> fetch(String week) async {
    try {
      return (await shelf.report(week, online: true), false);
    } catch (_) {
      return (await shelf.report(week, online: false), true);
    }
  }

  Future<void> load([String? choice]) async {
    setState(() {
      loading = true;
      error = null;
      onlyNew = false;
      if (choice != selected || choice == null) {
        current = null;
        previous = null;
      }
      if (choice != null) selected = choice;
    });
    try {
      if (weeks.isEmpty || choice == null) {
        var available = await shelf.cachedWeeks();
        try {
          available = {...available, ...await shelf.weeks()}.toList();
        } catch (_) {
          /* Use local index. */
        }
        if (!mounted) return;
        weeks = available..sort((a, b) => b.compareTo(a));
      }
      if (weeks.isEmpty) throw const FormatException('Empty week index');
      final week =
          choice ?? (weeks.contains(selected) ? selected! : weeks.first);
      setState(() => selected = week);
      final (report, local) = await fetch(week);
      if (!mounted) return;
      final topic = TopicWeek.read(report, widget.track, widget.topic);
      widget.indexReport(report);
      setState(() {
        current = topic;
        previous = null;
        cached = local;
      });
      final priorWeek = precedingWeek(week);
      if (topic != null && weeks.contains(priorWeek)) {
        try {
          final (prior, _) = await fetch(priorWeek);
          if (mounted) {
            setState(
              () =>
                  previous = TopicWeek.read(prior, widget.track, widget.topic),
            );
          }
        } catch (_) {
          /* Without a baseline, show this week's holdings without marking them new. */
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = selected == null
              ? tr.archiveFailed
              : tr.weekUnavailable(selected!),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> ask(TopicWeek week, TopicPaper p) async {
    if (discussing) return;
    setState(() => discussing = true);
    try {
      await widget.discuss(week.study(p));
    } finally {
      if (mounted) setState(() => discussing = false);
    }
  }

  Widget social(TopicWeek? data) {
    final scope = widget.track == 'Security for AI'
        ? '(LLM OR agentic)'
        : '(cybersecurity OR "security operations") (AI OR ML)';
    final query = data?.xQuery ?? '$scope "${widget.topic}"';
    final url = Uri.https('x.com', '/search', {
      'q': '$query -filter:retweets',
      'f': 'live',
    }).toString();
    final status = data?.xStatus;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        Text(tr.xSignals, style: heading(22)),
        TextButton.icon(
          onPressed: () => openStudySource(context, url),
          icon: const Icon(Icons.north_east),
          label: Text(tr.xLive),
        ),
        if (status != 'ok' || data!.postIds.isEmpty)
          Text(switch (status) {
            'ok' => tr.xEmpty,
            'not_configured' => tr.xUnconfigured,
            'rate_limited' => tr.xRateLimited,
            null => tr.xNotArchived,
            _ => tr.xUnavailable,
          }, style: const TextStyle(color: muted)),
        if (status == 'ok')
          for (final id in data!.postIds)
            TextButton(
              onPressed: () =>
                  openStudySource(context, 'https://x.com/i/web/status/$id'),
              child: Text('X · $id'),
            ),
      ],
    );
  }

  Widget report(TopicWeek data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(data.question, style: heading(23)),
      const SizedBox(height: 14),
      Text(tr.topicSummary, style: heading(20)),
      const SizedBox(height: 6),
      DocumentText(data.summary ?? tr.noTopicSummary),
      if (data.model != null)
        Text(data.model!, style: const TextStyle(color: muted)),
      if (data.citedIds.isNotEmpty)
        Wrap(
          children: [
            for (final p in data.papers.where(
              (p) => data.citedIds.contains(p.id),
            ))
              TextButton(
                onPressed: () => openStudySource(context, p.url),
                child: Text(p.id),
              ),
          ],
        ),
      const Divider(height: 28),
      Text(tr.topicEvidence, style: heading(22)),
      if (!loading && !hasBaseline)
        Text(tr.noTopicBaseline, style: const TextStyle(color: muted)),
      if (hasBaseline)
        FilterChip(
          label: Text(tr.onlyNewPapers),
          selected: onlyNew,
          onSelected: (v) => setState(() => onlyNew = v),
        ),
      if (data.papers.isEmpty || (onlyNew && !data.papers.any(isNew)))
        Text(onlyNew ? tr.noNewPapers : tr.noTopicPapers),
      for (final p in data.papers.where((p) => !onlyNew || isNew(p))) ...[
        const SizedBox(height: 18),
        if (isNew(p))
          Text(
            tr.newToTopic,
            style: const TextStyle(color: teal, fontWeight: FontWeight.bold),
          ),
        if (hasBaseline &&
            !isNew(p) &&
            !previous!.papers.any((old) => old.id == p.id))
          Text(tr.paperRevision, style: const TextStyle(color: teal)),
        Text(p.title, style: heading(20)),
        Text(
          '${switch (p.role) {
            'method' => tr.methodLabel,
            'finding' => tr.finding,
            'limitation' => tr.limitation,
            _ => tr.sourceObservation,
          }} · ${p.id} · ${p.paragraph == 0 ? tr.abstractLabel : "${p.section} · ${tr.paragraph(p.paragraph)}"}',
          style: const TextStyle(color: muted),
        ),
        const SizedBox(height: 6),
        DocumentText(p.excerpt, baseUrl: p.url),
        Wrap(
          children: [
            TextButton.icon(
              onPressed: () => openStudySource(context, p.url),
              icon: const Icon(Icons.north_east, size: 16),
              label: Text(tr.openOriginal),
            ),
            TextButton.icon(
              onPressed: discussing ? null : () => ask(data, p),
              icon: const Icon(Icons.forum_outlined, size: 16),
              label: Text(kIsWeb ? tr.askAgent : tr.discussEvidence),
            ),
          ],
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.topic),
      actions: [
        IconButton(
          onPressed: loading ? null : () => load(),
          tooltip: tr.latestWeek,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              widget.track,
              style: const TextStyle(color: teal, fontWeight: FontWeight.bold),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(tr.weeklyResearch, style: heading(24)),
                const SizedBox(width: 16),
                if (selected != null && weeks.contains(selected))
                  DropdownButton<String>(
                    value: selected,
                    items: [
                      for (final w in weeks)
                        DropdownMenuItem(value: w, child: Text(w)),
                    ],
                    onChanged: loading
                        ? null
                        : (w) {
                            if (w != null) load(w);
                          },
                  ),
              ],
            ),
            if (loading) const LinearProgressIndicator(),
            if (error != null) DeskNotice(error!),
            if (cached && current != null)
              Text(tr.showingCache(selected!, selected!)),
            const SizedBox(height: 16),
            if (current != null)
              report(current!)
            else if (!loading && error == null)
              DeskNotice(tr.noTopicWeek),
            social(current),
            const Divider(height: 32),
            Text(tr.courseReader, style: heading(22)),
            for (final l in widget.lessons)
              ListTile(
                title: Text(l.title),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.readLesson(l),
              ),
            TextButton(
              onPressed: widget.related,
              child: Text(tr.relatedPassages),
            ),
          ],
        ),
      ),
    ),
  );
}
