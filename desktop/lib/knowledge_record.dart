part of 'knowledge_graph.dart';

enum RecordSource {
  localMarkdown,
  repository,
  study,
  webSource,
  weekly,
  curriculum,
  collection,
}

enum NodeRelation { parent, incoming, contains, reference, personal }

typedef CardRelation = ({String id, String title, NodeRelation relation});
typedef CardEvidence = ({KnowledgeNode node, Passage passage});

/// An on-demand view of the same sources and node identities as the canvas.
class KnowledgeRecord {
  KnowledgeRecord(this.graph, this.node, this.personalLinks);
  final KnowledgeGraph graph;
  final KnowledgeNode node;
  final Map<String, Set<String>> personalLinks;

  late final lineage = graph
      .path(node.id)
      .map((id) => graph.nodes[id]!)
      .toList();
  late final lesson = lineage.reversed
      .map((n) => n.lesson)
      .nonNulls
      .firstOrNull;
  late final week = lineage.reversed.map((n) => n.week).nonNulls.firstOrNull;
  late final topic = lineage.reversed.map((n) => n.topic).nonNulls.firstOrNull;
  String? get path =>
      graph.personalDocs[node.id]?.path ?? graph.documentPaths[node.id];
  String? get revision =>
      graph.personalDocs[node.id]?.revision ?? graph.documentRevisions[path];
  String? get url => node.url ?? node.focus?.url;
  RecordSource get source {
    if (node.clip != null) return RecordSource.webSource;
    if (graph.personalDocs.containsKey(node.id)) {
      return RecordSource.localMarkdown;
    }
    if (path != null || node.id.startsWith('reference/')) {
      return RecordSource.repository;
    }
    if (node.kind == NodeKind.personal ||
        node.id.contains('/turn/') ||
        node.id.startsWith('study/')) {
      return RecordSource.study;
    }
    if (week != null ||
        node.id.startsWith('case/') ||
        node.id.startsWith('x/')) {
      return RecordSource.weekly;
    }
    if (lesson != null || node.id.startsWith('lesson/')) {
      return RecordSource.curriculum;
    }
    return RecordSource.collection;
  }

  List<CardRelation> get relations => _relations().toList();
  Iterable<CardRelation> _relations() sync* {
    final owner = graph.owners[node.id];
    final personal = {
      ...?personalLinks[node.id],
      for (final e in personalLinks.entries)
        if (e.value.contains(node.id)) e.key,
    };
    for (final (type, ids) in [
      (NodeRelation.parent, [?owner]),
      (
        NodeRelation.contains,
        node.children.where((id) => graph.owners[id] == node.id),
      ),
      (
        NodeRelation.reference,
        node.children.where((id) => graph.owners[id] != node.id),
      ),
      (
        NodeRelation.incoming,
        (graph.incoming[node.id] ?? <String>{}).where((id) => id != owner),
      ),
      (NodeRelation.personal, personal),
    ]) {
      for (final id in ids) {
        if (id == node.id) continue;
        yield (
          id: id,
          title: graph.nodes[id]?.label ?? id.split('/').last,
          relation: type,
        );
      }
    }
  }

  late final evidence = excerpts.toList();
  Iterable<CardEvidence> get excerpts sync* {
    final parts = <(KnowledgeNode, Passage)>[];
    final sourcedChildren = node.children
        .map((id) => graph.nodes[id])
        .nonNulls
        .where((n) => graph.owners[n.id] == node.id && n.focus != null);
    final docRoot = path != null && node.id == 'doc/$path';
    // On paper and document roots, the authored child passages carry the precise
    // source. The root body also contains those passages concatenated together.
    if (!docRoot && node.kind != NodeKind.paper) {
      final p =
          node.focus ??
          (node.body.isEmpty ? null : Passage(node.label, node.body, node.url));
      if (p != null) parts.add((node, p));
    }
    if (docRoot ||
        node.kind == NodeKind.paper ||
        node.kind == NodeKind.lesson ||
        node.turn != null ||
        node.id.startsWith('study/')) {
      for (final child in sourcedChildren) {
        parts.add((child, child.focus!));
      }
    }
    if (parts.isEmpty) {
      for (final p in node.evidence) {
        parts.add((node, p));
      }
    }
    for (final (origin, p) in parts) {
      for (final excerpt in _excerpts(p.text)) {
        yield (
          node: origin,
          passage: Passage(
            p.title,
            excerpt,
            p.url ?? origin.url,
            p.origin ?? origin.lesson?.title ?? origin.label,
          ),
        );
      }
    }
  }

  // Keep literal Markdown, including blank lines inside fenced diagrams and code.
  // Each excerpt is an exact slice of the original passage.
  static Iterable<String> _excerpts(String text) sync* {
    final fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
    final lines = RegExp(r'[^\r\n]*(?:\r\n|\r|\n|$)').allMatches(text);
    String? marker;
    int? start;
    var end = 0;
    for (final line in lines) {
      final raw = line[0]!;
      if (raw.isEmpty) break;
      final content = raw.replaceFirst(RegExp(r'[\r\n]+$'), '');
      if (marker == null && content.trim().isEmpty) {
        if (start != null) yield text.substring(start, end);
        start = null;
        continue;
      }
      start ??= line.start;
      end = line.start + content.length;
      final match = fence.firstMatch(content);
      if (match != null) {
        final run = match[1]!;
        if (marker == null) {
          marker = run;
        } else if (run.startsWith(marker) && match[2]!.trim().isEmpty) {
          marker = null;
        }
      }
    }
    if (start != null && end > start) yield text.substring(start, end);
  }
}
