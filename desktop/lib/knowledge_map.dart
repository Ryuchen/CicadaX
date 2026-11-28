import 'package:material_ui/material_ui.dart';

import 'backend/workbench.dart';
import 'language.dart';
import 'source_links.dart';
import 'visuals.dart';

class KnowledgeMap extends StatefulWidget {
  const KnowledgeMap({
    super.key,
    required this.index,
    required this.open,
    required this.busy,
    required this.initialQuery,
    required this.research,
  });
  final KnowledgeIndex index;
  final String initialQuery;
  final Future<void> Function(Lesson, [Passage?]) open;
  final VoidCallback research;
  final bool busy;
  @override
  State<KnowledgeMap> createState() => _KnowledgeMapState();
}

class _KnowledgeMapState extends State<KnowledgeMap> {
  late final search = TextEditingController(text: widget.initialQuery);
  late String query = widget.initialQuery;
  bool researchOnly = false;

  void findConcept(String concept) {
    setState(() {
      query = concept;
      search.text = concept;
      researchOnly = false;
    });
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> inspect(KnowledgeHit hit) async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(hit.passage.title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(hit.lesson.title, style: const TextStyle(color: muted)),
              const SizedBox(height: 12),
              SelectableText(hit.passage.text, style: prose),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.close),
          ),
          if (hit.passage.url != null)
            TextButton(
              onPressed: () => openStudySource(ctx, hit.passage.url!),
              child: Text(tr.openOriginal),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'open'),
            child: Text(hit.lesson.isResearch ? tr.discussion : tr.openLesson),
          ),
          FilledButton(
            onPressed: widget.busy ? null : () => Navigator.pop(ctx, 'ask'),
            child: Text(tr.discussPassage),
          ),
        ],
      ),
    );
    if (action != null && mounted) {
      await widget.open(hit.lesson, action == 'ask' ? hit.passage : null);
    }
  }

  Widget leaf(Lesson lesson) => ListTile(
    leading: Icon(
      lesson.isResearch ? Icons.article_outlined : Icons.menu_book_outlined,
      color: teal,
    ),
    title: Text(lesson.title),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => widget.open(lesson),
  );

  Widget branch(
    String label,
    IconData icon,
    List<Widget> children,
    String key,
  ) => ExpansionTile(
    key: PageStorageKey(key),
    leading: Icon(icon, color: teal),
    title: Text(label),
    childrenPadding: const EdgeInsets.only(left: 16),
    children: [
      for (final (i, child) in children.indexed)
        Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: i == children.length - 1 ? null : 0,
              height: i == children.length - 1 ? 25 : null,
              child: const VerticalDivider(width: 1, thickness: 1, color: line),
            ),
            const Positioned(
              left: 0,
              top: 24,
              width: 12,
              child: Divider(height: 1, thickness: 1, color: line),
            ),
            Padding(padding: const EdgeInsets.only(left: 12), child: child),
          ],
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final index = widget.index;
    final tracks = <String, Map<String, List<Lesson>>>{};
    for (final lesson in index.courses) {
      final groups = tracks.putIfAbsent(lesson.track, () => {});
      for (final concept
          in lesson.concepts.isEmpty ? [tr.courseReader] : lesson.concepts) {
        groups.putIfAbsent(concept, () => []).add(lesson);
      }
    }
    final research = index.documents.where((l) => l.isResearch);
    final hits = query.isEmpty
        ? <KnowledgeHit>[]
        : index.search(query, researchOnly: researchOnly);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
      children: [
        Text(tr.knowledgeMap, style: heading(34)),
        const SizedBox(height: 8),
        Text(
          tr.knowledgeIntro,
          style: const TextStyle(color: muted, height: 1.5),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: search,
          onChanged: (v) => setState(() => query = v.trim()),
          decoration: InputDecoration(
            labelText: tr.searchKnowledge,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: tr.clearSearch,
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      search.clear();
                      query = '';
                    }),
                  ),
          ),
        ),
        const SizedBox(height: 16),
        if (query.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              selected: researchOnly,
              label: Text(tr.researchOnly),
              onSelected: (v) => setState(() => researchOnly = v),
            ),
          ),
        if (query.isEmpty) ...[
          for (final track in tracks.entries)
            branch(track.key, Icons.hub_outlined, [
              for (final concept in track.value.entries)
                branch(concept.key, Icons.account_tree_outlined, [
                  ...concept.value.map(leaf),
                  if (concept.value.first.concepts.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.manage_search_outlined),
                      title: Text(tr.relatedPassages),
                      onTap: () => findConcept(concept.key),
                    ),
                ], '${track.key}/${concept.key}'),
            ], track.key),
          branch(
            [
              tr.weeklyResearch,
              if (index.archiveStamp != null)
                index.archiveStamp!.split('|').first,
            ].join(' · '),
            Icons.library_books_outlined,
            [
              ListTile(
                leading: const Icon(Icons.date_range),
                title: Text(tr.browseWeeks),
                onTap: widget.research,
              ),
              for (final study in research) leaf(study),
            ],
            'weekly',
          ),
        ] else if (hits.isEmpty)
          DeskNotice(tr.noKnowledgeEvidence)
        else
          for (final hit in hits)
            ListTile(
              title: Text(hit.passage.title),
              subtitle: Text(
                '${hit.lesson.title}\n${hit.passage.text}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => inspect(hit),
            ),
      ],
    );
  }
}
