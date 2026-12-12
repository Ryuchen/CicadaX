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
          box.maxWidth < 340 ? 14.0 : 22.0,
          (box.maxWidth - 690) / 2,
        );
        return ListView(
          padding: EdgeInsets.fromLTRB(inset, 18, inset, 24),
          children: [
            if (!startsWithTitle)
              if (personal)
                DocumentText('## $title', baseUrl: node.url)
              else
                SelectableText(title, style: readingHeading(22)),
            if (node.author case final author?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(author, style: const TextStyle(color: muted)),
              ),
            if (node.clip case final clip?) ...[
              const SizedBox(height: 10),
              Text(
                tr.clipEvidenceKind(clip.kind),
                style: const TextStyle(
                  color: readingColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '${Uri.parse(node.url!).host} · ${MaterialLocalizations.of(context).formatCompactDate(clip.capturedAt.toLocal())}',
                style: const TextStyle(color: muted, fontSize: 13),
              ),
              if (clip.query.isNotEmpty)
                Text(
                  tr.clipQueryDetail(clip.query),
                  style: const TextStyle(color: muted, fontSize: 13),
                ),
            ],
            if (node.focus?.origin case final String origin
                when node.isWebEvidence && node.clip == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  origin,
                  style: const TextStyle(color: readingColor),
                ),
              ),
            if (hasPassages)
              for (final passage in passages!) ...[
                const SizedBox(height: 20),
                Text(passage.title, style: readingHeading(16)),
                const SizedBox(height: 6),
                DocumentText(passage.text, baseUrl: passage.url ?? node.url),
              ]
            else if (body.isNotEmpty) ...[
              if (!startsWithTitle) const SizedBox(height: 16),
              if (node.isWebEvidence)
                SelectableText(body, style: prose)
              else
                DocumentText(body, baseUrl: node.url),
            ] else if (excerpt != null) ...[
              const SizedBox(height: 18),
              Text(tr.originalExcerpt, style: readingHeading(16)),
              if (excerpt.title != title)
                Text(
                  excerpt.title,
                  style: const TextStyle(color: muted, height: 1.5),
                ),
              const SizedBox(height: 8),
              DocumentText(excerpt.text, baseUrl: excerpt.url ?? node.url),
            ],
            if (neighbors.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Divider(color: line, height: 1),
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
                  style: readingHeading(16),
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
