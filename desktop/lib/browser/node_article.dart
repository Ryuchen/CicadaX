import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../backend/workbench.dart';
import '../knowledge_graph.dart';
import '../language.dart';
import '../visuals.dart';
import 'document_text.dart';

/// The reader presents source text. The graph retains the literal Markdown
/// for citations, copying and Agent handoff.
class NodeArticle extends StatelessWidget {
  const NodeArticle({
    super.key,
    required this.node,
    required this.parent,
    required this.personal,
    required this.reading,
    required this.neighbors,
    required this.locate,
  });
  final KnowledgeNode node;
  final KnowledgeNode? parent;
  final bool personal;
  final Passage? reading;
  final List<KnowledgeNode> neighbors;
  final ValueChanged<String> locate;

  static final headingMarker = RegExp(r'^ {0,3}#{1,6}\s+(.+?)\s*#*\s*$');
  static final itemMarker = RegExp(r'^\s*(?:[-+*]|\d+[.)])\s+(.+)$');

  @override
  Widget build(BuildContext context) {
    var title = node.label, body = node.body;
    final end = body.indexOf('\n');
    final first = end < 0 ? body : body.substring(0, end);
    final item = personal ? itemMarker.firstMatch(first) : null;
    final startsWithTitle = headingMarker.firstMatch(first)?[1] == title;
    if (item != null && item[1] == title) {
      final remainder = end < 0 ? '' : body.substring(end + 1);
      if (parent != null && (neighbors.isEmpty || title.runes.length > 56)) {
        title = parent!.label;
        body = [item[1]!, if (remainder.isNotEmpty) remainder].join('\n\n');
      } else {
        body = remainder;
      }
    } else if (body == title) {
      body = '';
    }
    final excerpt = node.body.isEmpty && reading?.text.isNotEmpty == true
        ? reading
        : null;
    final passages = node.kind == NodeKind.paper ? node.lesson?.sections : null;
    final hasPassages = passages?.isNotEmpty == true;
    return LayoutBuilder(
      builder: (_, box) {
        final inset = math.max(
          box.maxWidth < 340 ? 12.0 : 24.0,
          (box.maxWidth - 720) / 2,
        );
        return ListView(
          padding: EdgeInsets.fromLTRB(inset, 18, inset, 24),
          children: [
            if (!startsWithTitle)
              if (personal)
                DocumentText('## $title', baseUrl: node.url)
              else
                SelectableText(title, style: context.desk.sectionTitle),
            if (node.citationCaption case final caption?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(caption, style: context.desk.help),
              ),
            if (node.author case final author?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(author, style: context.desk.help),
              ),
            if (node.clip case final clip?) ...[
              const SizedBox(height: 8),
              Text(
                tr.clipEvidenceKind(clip.kind),
                style: context.desk.itemTitle.copyWith(
                  color: context.desk.readingColor,
                ),
              ),
              Text(
                '${Uri.parse(node.url!).host} · ${MaterialLocalizations.of(context).formatCompactDate(clip.capturedAt.toLocal())}',
                style: context.desk.help,
              ),
              if (clip.query.isNotEmpty)
                Text(tr.clipQueryDetail(clip.query), style: context.desk.help),
            ],
            if (node.focus?.origin case final String origin
                when node.isWebEvidence && node.clip == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  origin,
                  style: context.desk.help.copyWith(
                    color: context.desk.readingColor,
                  ),
                ),
              ),
            if (hasPassages)
              for (final passage in passages!) ...[
                const SizedBox(height: 24),
                Text(passage.title, style: context.desk.sectionTitle),
                const SizedBox(height: 8),
                DocumentText(passage.text, baseUrl: passage.url ?? node.url),
              ]
            else if (body.isNotEmpty) ...[
              if (!startsWithTitle) const SizedBox(height: 16),
              if (node.isWebEvidence)
                SelectableText(body, style: context.desk.prose)
              else
                DocumentText(body, baseUrl: node.url),
            ] else if (excerpt != null) ...[
              const SizedBox(height: 24),
              Text(tr.originalExcerpt, style: context.desk.sectionTitle),
              if (excerpt.title != title)
                Text(excerpt.title, style: context.desk.help),
              const SizedBox(height: 8),
              DocumentText(excerpt.text, baseUrl: excerpt.url ?? node.url),
            ],
            if (neighbors.isNotEmpty) ...[
              const SizedBox(height: 24),
              Divider(color: context.desk.line, height: 1),
              ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                tilePadding: EdgeInsets.zero,
                initiallyExpanded:
                    (body.isEmpty || startsWithTitle && end < 0) &&
                    excerpt == null &&
                    !hasPassages,
                title: Text(
                  '${tr.cardRelated} · ${neighbors.length}',
                  style: context.desk.sectionTitle,
                ),
                children: [
                  for (final child in neighbors)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(child.label),
                      trailing: const Icon(Icons.chevron_right, size: 16),
                      onTap: () => locate(child.id),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
