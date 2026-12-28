import 'package:material_ui/material_ui.dart';

import '../document_text.dart';
import '../knowledge_graph.dart';
import '../language.dart';
import '../source_links.dart';
import '../visuals.dart';

class KnowledgeCard extends StatefulWidget {
  const KnowledgeCard({
    super.key,
    required this.graph,
    required this.node,
    required this.links,
    required this.onLocate,
    required this.onAsk,
  });

  final KnowledgeGraph graph;
  final KnowledgeNode node;
  final Map<String, Set<String>> links;
  final ValueChanged<String> onLocate;
  final ValueChanged<CardEvidence> onAsk;

  @override
  State<KnowledgeCard> createState() => _KnowledgeCardState();
}

class _KnowledgeCardState extends State<KnowledgeCard> {
  late KnowledgeRecord record;

  @override
  void initState() {
    super.initState();
    record = KnowledgeRecord(widget.graph, widget.node, widget.links);
  }

  @override
  void didUpdateWidget(KnowledgeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.graph != oldWidget.graph ||
        widget.node != oldWidget.node ||
        widget.links != oldWidget.links) {
      record = KnowledgeRecord(widget.graph, widget.node, widget.links);
    }
  }

  Widget field(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.desk.label),
        const SizedBox(height: 8),
        SelectableText(value, style: context.desk.value),
      ],
    ),
  );

  Widget source() => ListView(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
    children: [
      if (record.source == RecordSource.localMarkdown)
        DocumentText('## ${record.node.label}', baseUrl: record.url)
      else
        SelectableText(record.node.label, style: context.desk.sectionTitle),
      const SizedBox(height: 8),
      Text(
        '${tr.cardOrigin(record.source.name)} · ${tr.cardKind(record.node.kind.name)}',
        style: context.desk.itemTitle.copyWith(
          color: context.desk.readingColor,
        ),
      ),
      if (record.url case final url?)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => openStudySource(context, url),
            icon: const Icon(Icons.open_in_new, size: 15),
            label: Text(tr.openOriginal),
          ),
        ),
      if (record.node.clip case final clip?) ...[
        field(tr.cardSource, tr.clipEvidenceKind(clip.kind)),
        field(
          tr.clipCaptureDate,
          MaterialLocalizations.of(context)
              .formatMediumDate(clip.capturedAt.toLocal()),
        ),
        if (clip.query.isNotEmpty) field(tr.webResearchQuery, clip.query),
      ],
      if (record.path case final path?)
        field(tr.cardFile, path)
      else if (record.source == RecordSource.curriculum)
        field(tr.cardFile, 'docs/learn/en.json'),
      if (record.node.author case final author?)
        field(tr.externalAgentName, author),
      if (record.week case final week?) field(tr.cardWeek, week),
      if (record.topic case final topic?) field(tr.cardTopic, topic.$2),
      field(tr.cardPath, record.lineage.map((n) => n.label).join(' › ')),
      const SizedBox(height: 18),
      Divider(height: 1, color: context.desk.line),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        title: Text(tr.sourceIdentifiers, style: context.desk.itemTitle),
        children: [
          if (record.revision case final sha?)
            field(
              record.source == RecordSource.localMarkdown
                  ? 'SHA-256'
                  : tr.cardVersion,
              sha,
            ),
          field(tr.cardId, record.node.id),
          const SizedBox(height: 12),
        ],
      ),
    ],
  );

  Widget empty(String text) => Padding(
    padding: const EdgeInsets.all(18),
    child: Text(text, style: context.desk.help),
  );

  Widget related() {
    final items = record.relations;
    if (items.isEmpty) return empty(tr.cardNoRelated);
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: items.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final item = items[i];
        return ListTile(
          title: Text(item.title),
          subtitle: Text(tr.cardRelation(item.relation.name)),
          trailing: Icon(
            Icons.my_location,
            size: 16,
            color: context.desk.actionColor,
          ),
          onTap: () => widget.onLocate(item.id),
        );
      },
    );
  }

  Widget evidence() {
    final items = record.evidence;
    if (items.isEmpty) return empty(tr.cardNoEvidence);
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        final e = items[i];
        return DecoratedBox(
          decoration: BoxDecoration(
            color: context.desk.paper,
            border: Border.all(color: context.desk.line),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.passage.title,
                  style: context.desk.itemTitle.copyWith(
                    color: context.desk.readingColor,
                  ),
                ),
                const SizedBox(height: 8),
                if (e.node.isWebEvidence)
                  SelectableText(e.passage.text, style: context.desk.prose)
                else
                  DocumentText(e.passage.text, baseUrl: e.passage.url),
                const Divider(height: 20),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: () => widget.onAsk(e),
                      icon: const Icon(Icons.forum_outlined, size: 16),
                      label: Text(tr.cardAsk),
                    ),
                    if (e.passage.url case final url?)
                      IconButton(
                        tooltip: tr.openOriginal,
                        onPressed: () => openStudySource(context, url),
                        icon: const Icon(Icons.open_in_new, size: 16),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      children: [
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: context.desk.frost,
            borderRadius: BorderRadius.circular(7),
          ),
          child: TabBar(
            indicator: BoxDecoration(
              color: context.desk.tab,
              borderRadius: BorderRadius.circular(5),
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            dividerHeight: 0,
            labelColor: context.desk.ink,
            unselectedLabelColor: context.desk.secondary,
            labelStyle: context.desk.label,
            unselectedLabelStyle: context.desk.label,
            labelPadding: const EdgeInsets.symmetric(horizontal: 2),
            tabs: [
              for (final text in [
                tr.cardSource,
                tr.cardRelated,
                tr.cardEvidence,
              ])
                Tab(
                  height: 26,
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            children: [
              Builder(builder: (_) => source()),
              Builder(builder: (_) => related()),
              Builder(builder: (_) => evidence()),
            ],
          ),
        ),
      ],
    ),
  );
}
