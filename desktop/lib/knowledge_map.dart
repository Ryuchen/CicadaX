import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/weekly_research.dart';
import 'backend/repository_docs.dart';
import 'backend/workbench.dart';
import 'knowledge_graph.dart';
import 'language.dart';
import 'source_links.dart';
import 'visuals.dart';

class KnowledgeMap extends StatefulWidget {
  const KnowledgeMap({
    super.key,
    required this.index,
    required this.store,
    required this.save,
    required this.open,
    required this.busy,
    required this.initialQuery,
    this.initialNode,
    required this.openTopic,
    required this.openTurn,
  });
  final KnowledgeIndex index;
  final StudyStore store;
  final Future<void> Function() save;
  final Future<void> Function(Lesson, [Passage?]) open;
  final void Function(String, String, [String?]) openTopic;
  final void Function(Lesson, int) openTurn;
  final String initialQuery;
  final String? initialNode;
  final bool busy;
  @override
  State<KnowledgeMap> createState() => _KnowledgeMapState();
}

const cardSize = Size(205, 72);

class _KnowledgeMapState extends State<KnowledgeMap> {
  late final shelf = ResearchShelf(
    Directory('${widget.store.directory.path}/weekly-research'),
  );
  late final docs = RepositoryDocs(
    Directory('${widget.store.directory.path}/repository-docs'),
  );
  bool docError = false, loadingDocs = false;
  final weeks = <String>{},
      reports = <String, WeeklyReport>{},
      pending = <String>{};
  late KnowledgeGraph graph;
  late final search = TextEditingController(text: widget.initialQuery);
  late String query = widget.initialQuery;
  String? selected, notice, retryWeek, linkFrom;
  Offset center = Offset.zero, anchor = Offset.zero;
  double zoom = .8, startZoom = 1;
  Size viewport = Size.zero;
  bool initialFit = true, searchFocused = false, researchOnly = false;
  (KnowledgeGraph, String, bool)? lastSearch;
  List<KnowledgeNode> results = [];
  Timer? saveTimer;
  Set<String> get expanded => widget.store.canvasExpanded;

  @override
  void initState() {
    super.initState();
    final c = widget.store.canvasCamera;
    if (c != null) {
      center = Offset(c.$1, c.$2);
      zoom = c.$3.clamp(.18, 2.4);
      initialFit = false;
    }
    rebuild();
    if (widget.initialNode case final id?) {
      reveal(id);
      expanded.add(id);
    }
    loadWeeks();
    loadDocs();
  }

  @override
  void didUpdateWidget(KnowledgeMap old) {
    super.didUpdateWidget(old);
    rebuild();
  }

  @override
  void dispose() {
    if (saveTimer?.isActive == true) {
      saveTimer!.cancel();
      unawaited(widget.save());
    }
    shelf.close();
    docs.close();
    search.dispose();
    super.dispose();
  }

  void rebuild() {
    graph = KnowledgeGraph(
      widget.index,
      widget.store,
      weeks,
      reports.values,
      docs.files,
    );
  }

  Future<void> loadDocs() async {
    if (loadingDocs) return;
    loadingDocs = true;
    try {
      if (docs.files.isEmpty) {
        await docs.restore();
      }
      if (!mounted) return;
      setState(rebuild);
      await docs.refresh();
      if (mounted) {
        setState(() {
          docError = false;
          rebuild();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          docError = true;
          rebuild();
        });
      }
    } finally {
      loadingDocs = false;
    }
  }

  Future<void> loadWeeks() async {
    final cached = await shelf.cachedWeeks();
    if (!mounted) return;
    setState(() {
      weeks.addAll(cached);
      rebuild();
    });
    if (cached.isNotEmpty) {
      final latest = (cached.toList()..sort()).last;
      try {
        final report = await shelf.report(latest, online: false);
        if (!mounted) return;
        setState(() {
          reports[latest] = report;
          report.indexPapers(widget.index);
          rebuild();
        });
      } catch (_) {
        /* Remote lookup follows. */
      }
    }
    if (!mounted) return;
    try {
      final remote = await shelf.weeks();
      if (!mounted) return;
      setState(() {
        weeks.addAll(remote);
        rebuild();
      });
      if (remote.isNotEmpty) await loadWeek(remote.first);
    } catch (_) {
      if (mounted) {
        setState(() {
          retryWeek = null;
          notice = tr.canvasArchiveUnavailable;
        });
      }
    }
    for (final week in weeks.toList()) {
      if (!mounted) return;
      if (expanded.contains('week/$week') && !reports.containsKey(week)) {
        await loadWeek(week);
      }
    }
  }

  Future<void> loadWeek(String week) async {
    if (!pending.add(week)) return;
    setState(() {});
    try {
      WeeklyReport r;
      try {
        r = await shelf.report(week, online: true);
      } catch (_) {
        r = await shelf.report(week, online: false);
      }
      if (mounted) {
        setState(() {
          reports[week] = r;
          r.indexPapers(widget.index);
          notice = null;
          rebuild();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          retryWeek = week;
          notice = tr.weekUnavailable(week);
        });
      }
    } finally {
      if (mounted) setState(() => pending.remove(week));
    }
  }

  Iterable<String> children(String id) sync* {
    final node = graph.nodes[id]!;
    yield* node.children;
    for (final target in widget.store.canvasLinks[id] ?? const <String>{}) {
      if (graph.nodes.containsKey(target) && !node.children.contains(target)) {
        yield target;
      }
    }
  }

  void toggleLink(String target) {
    final from = linkFrom!;
    setState(() {
      linkFrom = null;
      if (from == target) return;
      final links = widget.store.canvasLinks.putIfAbsent(from, () => {});
      if (!links.remove(target)) links.add(target);
      if (links.isEmpty) widget.store.canvasLinks.remove(from);
      expanded.add(from);
      reveal(target);
    });
    remember();
  }

  Map<String, Offset> layout() {
    // Lay out a spanning tree, then draw all additional relationships over it.
    // Count leaves first so sibling subtrees occupy disjoint vertical bands.
    final queue = ['root'], seen = {'root'}, tree = <String, List<String>>{};
    for (var i = 0; i < queue.length; i++) {
      final parent = queue[i];
      tree[parent] = [
        if (expanded.contains(parent))
          for (final id in children(parent))
            if (seen.add(id)) id,
      ];
      queue.addAll(tree[parent]!);
    }
    final span = <String, int>{};
    for (final id in queue.reversed) {
      span[id] = math.max(
        1,
        tree[id]!.fold(0, (int total, c) => total + span[c]!),
      );
    }
    final roots = tree['root']!;
    final result = <String, Offset>{'root': Offset.zero};
    for (final side in [-1, 1]) {
      final branch = [
        for (final (i, id) in roots.indexed)
          if ((i.isEven ? -1 : 1) == side) id,
      ];
      var top = -branch.fold(0, (int total, id) => total + span[id]!) / 2;
      final work = <(String, int, double)>[];
      for (final id in branch) {
        work.add((id, 1, top));
        top += span[id]!;
      }
      for (var i = 0; i < work.length; i++) {
        final (id, depth, y) = work[i];
        result[id] = Offset(side * depth * 265.0, (y + span[id]! / 2) * 88);
        var cursor = y;
        for (final c in tree[id]!) {
          work.add((c, depth + 1, cursor));
          cursor += span[c]!;
        }
      }
    }
    for (final id in result.keys.toList()) {
      if (widget.store.canvasPositions[id] case (final x, final y)) {
        result[id] = Offset(x, y);
      }
    }
    return result;
  }

  void remember() {
    widget.store.canvasCamera = (center.dx, center.dy, zoom);
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 350), widget.save);
  }

  void fit(Iterable<Offset> points) {
    Rect? bounds;
    for (final p in points) {
      final r = Rect.fromCenter(
        center: p,
        width: cardSize.width,
        height: cardSize.height,
      );
      bounds = bounds == null ? r : bounds.expandToInclude(r);
    }
    if (bounds == null || viewport.isEmpty) return;
    center = bounds.center;
    zoom = math
        .min(
          (viewport.width - 40) / bounds.width,
          (viewport.height - 42) / bounds.height,
        )
        .clamp(.18, 1.15);
  }

  void reveal(String id) {
    final path = graph.path(id);
    if (path.isEmpty) return;
    expanded.addAll(path.take(path.length - 1));
    selected = id;
    center = layout()[id]!;
    zoom = .95;
    initialFit = false;
  }

  Future<void> inspect(KnowledgeNode n) async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(n.label),
        content: n.body.isEmpty
            ? null
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: SelectableText(n.body, style: prose),
              ),
        actions: [
          if (n.url != null)
            TextButton(
              onPressed: () => openStudySource(ctx, n.url!),
              child: Text(tr.openOriginal),
            ),
          if (n.topic != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'topic'),
              child: Text(tr.weeklyResearch),
            ),
          if (n.turn != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'turn'),
              child: Text(tr.openAnswer),
            )
          else if (n.lesson != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'open'),
              child: Text(n.lesson!.isResearch ? tr.discussion : tr.openLesson),
            ),
          if (n.focus != null)
            FilledButton(
              onPressed: widget.busy ? null : () => Navigator.pop(ctx, 'ask'),
              child: Text(tr.discussPassage),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr.close),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'topic') widget.openTopic(n.topic!.$1, n.topic!.$2, n.week);
    if (action == 'turn') widget.openTurn(n.lesson!, n.turn!);
    if (action == 'open' || action == 'ask') {
      await widget.open(n.lesson!, action == 'ask' ? n.focus : null);
    }
  }

  void tap(KnowledgeNode n) {
    if (linkFrom != null) {
      toggleLink(n.id);
      return;
    }
    final related = children(n.id).toList();
    if (related.isEmpty && n.id == 'docs') {
      loadDocs();
      return;
    }
    if (related.isEmpty && n.id == 'weeks') {
      loadWeeks();
      return;
    }

    if (n.week != null &&
        n.kind == NodeKind.archive &&
        !reports.containsKey(n.week)) {
      unawaited(loadWeek(n.week!));
      setState(() {
        expanded.add(n.id);
        selected = n.id;
      });
      remember();
      return;
    }
    if (related.isEmpty) {
      setState(() => selected = n.id);
      inspect(n);
      return;
    }
    setState(() {
      selected = n.id;
      if (!expanded.remove(n.id)) {
        expanded.add(n.id);
        final positions = layout();
        final first = positions[related.first]!;
        // Keep the active branch readable, including when it has hundreds of sources.
        final parent = positions[n.id]!;
        center = related.length > 6
            ? first
            : Offset.lerp(parent, positions[related.last]!, .5)!;
        if (related.length <= 6) {
          fit([parent, ...related.map((id) => positions[id]!)]);
        }
      }
    });
    remember();
  }

  IconData icon(NodeKind kind) => switch (kind) {
    NodeKind.hub || NodeKind.track => Icons.hub_outlined,
    NodeKind.topic => Icons.account_tree_outlined,
    NodeKind.lesson => Icons.menu_book_outlined,
    NodeKind.passage => Icons.format_quote,
    NodeKind.paper => Icons.description_outlined,
    NodeKind.summary => Icons.auto_stories_outlined,
    NodeKind.social => Icons.public,
    NodeKind.personal => Icons.bookmarks_outlined,
    NodeKind.archive => Icons.folder_open,
  };

  Widget card(KnowledgeNode n, Offset pos) {
    final rect = Rect.fromCenter(
      center: (pos - center) * zoom + viewport.center(Offset.zero),
      width: cardSize.width * zoom,
      height: cardSize.height * zoom,
    );
    final hasLinks = children(n.id).isNotEmpty;
    final dark = n.kind == NodeKind.hub || n.kind == NodeKind.track;
    final inkColor = dark ? Colors.white : ink;
    final details =
        n.body.isNotEmpty ||
        n.lesson != null ||
        n.topic != null ||
        n.url != null;
    return Positioned.fromRect(
      key: ValueKey(n.id),
      rect: rect,
      child: FittedBox(
        child: SizedBox.fromSize(
          size: cardSize,
          child: Material(
            color: dark
                ? ocean
                : (n.kind == NodeKind.summary || n.kind == NodeKind.topic
                      ? frost
                      : paper),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: selected == n.id ? teal : line,
                width: selected == n.id ? 2 : 1,
              ),
            ),
            child: InkWell(
              onTap: () => tap(n),
              borderRadius: BorderRadius.circular(10),
              child: Row(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => setState(() => selected = n.id),
                    onPanUpdate: (d) {
                      final old = widget.store.canvasPositions[n.id];
                      final next =
                          (old == null ? pos : Offset(old.$1, old.$2)) +
                          d.delta;
                      setState(
                        () => widget.store.canvasPositions[n.id] = (
                          next.dx,
                          next.dy,
                        ),
                      );
                    },
                    onPanEnd: (_) => remember(),
                    child: Tooltip(
                      message: tr.moveCard,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          icon(n.kind),
                          color: dark ? Colors.white : teal,
                          size: 21,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      n.label,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: inkColor,
                      ),
                    ),
                  ),
                  if (details && hasLinks)
                    IconButton(
                      tooltip: tr.canvasDetails,
                      onPressed: () => inspect(n),
                      icon: Icon(Icons.info_outline, size: 16, color: inkColor),
                    ),
                  if (hasLinks)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(
                        expanded.contains(n.id) ? Icons.remove : Icons.add,
                        size: 14,
                        color: inkColor,
                      ),
                    )
                  else
                    const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget board() {
    final pos = layout();
    return LayoutBuilder(
      builder: (ctx, box) {
        viewport = box.biggest;
        if (initialFit) {
          fit(pos.values);
          initialFit = false;
        }
        final visible = Rect.fromCenter(
          center: center,
          width: viewport.width / zoom + cardSize.width,
          height: viewport.height / zoom + cardSize.height,
        );
        return ClipRect(
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) {
                GestureBinding.instance.pointerSignalResolver.register(e, (_) {
                  final pointer =
                      e.localPosition - viewport.center(Offset.zero);
                  final before = center + pointer / zoom;
                  setState(() {
                    zoom = (zoom * math.exp(-e.scrollDelta.dy * .002)).clamp(
                      .18,
                      2.4,
                    );
                    center = before - pointer / zoom;
                  });
                  remember();
                });
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (d) {
                anchor =
                    center +
                    (d.localFocalPoint - viewport.center(Offset.zero)) / zoom;
                startZoom = zoom;
              },
              onScaleUpdate: (d) => setState(() {
                zoom = (startZoom * d.scale).clamp(.18, 2.4);
                center =
                    anchor -
                    (d.localFocalPoint - viewport.center(Offset.zero)) / zoom;
              }),
              onScaleEnd: (_) => remember(),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: _CanvasLines(
                      graph,
                      pos,
                      expanded,
                      center,
                      zoom,
                      widget.store.canvasLinks,
                    ),
                  ),
                  for (final entry in pos.entries)
                    if (visible.contains(entry.value))
                      card(graph.nodes[entry.key]!, entry.value),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<KnowledgeNode> find(String term) {
    if (term.isEmpty) return [];
    final key = (graph, term, researchOnly);
    if (key == lastSearch) return results;
    final candidates = graph.nodes.values.where(
      (n) =>
          !researchOnly ||
          n.id.startsWith('week/') ||
          n.id.startsWith('case/') ||
          n.id.startsWith('x/') ||
          n.lesson?.isResearch == true,
    );
    final found = <String, KnowledgeNode>{};
    for (final n in candidates) {
      if (n.label.toLowerCase() == term) found[n.id] = n;
    }
    final sources = widget.index.search(
      term,
      limit: 15,
      researchOnly: researchOnly,
    );
    final passages = {
      for (final n in candidates)
        if (n.focus != null) (n.lesson!.id, n.focus!.text): n,
    };
    for (final hit in sources) {
      final n = passages[(hit.lesson.id, hit.passage.text)];
      if (n != null) found[n.id] = n;
    }
    for (final n in candidates) {
      if (n.label.toLowerCase().contains(term) ||
          n.id.toLowerCase().contains(term) ||
          n.body.toLowerCase().contains(term)) {
        found[n.id] = n;
      }
      if (found.length >= 30) break;
    }
    lastSearch = key;
    return results = found.values.take(30).toList();
  }

  @override
  Widget build(BuildContext context) {
    final term = query.trim().toLowerCase(), hits = find(term);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: search,
                  onTap: () => setState(() => searchFocused = true),
                  onChanged: (v) => setState(() {
                    query = v;
                    searchFocused = true;
                  }),
                  decoration: InputDecoration(
                    labelText: tr.searchKnowledge,
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: term.isEmpty
                        ? null
                        : IconButton(
                            tooltip: tr.clearSearch,
                            onPressed: () => setState(() {
                              search.clear();
                              query = '';
                            }),
                            icon: const Icon(Icons.close),
                          ),
                  ),
                ),
              ),
              IconButton(
                tooltip: tr.canvasLink,
                isSelected: linkFrom != null,
                onPressed: selected == null
                    ? null
                    : () => setState(
                        () => linkFrom = linkFrom == null ? selected : null,
                      ),
                icon: const Icon(Icons.add_link),
              ),
              IconButton(
                tooltip: tr.canvasZoomOut,
                onPressed: () => setState(() {
                  zoom = (zoom / 1.25).clamp(.18, 2.4);
                  remember();
                }),
                icon: const Icon(Icons.zoom_out),
              ),
              IconButton(
                tooltip: tr.canvasZoomIn,
                onPressed: () => setState(() {
                  zoom = (zoom * 1.25).clamp(.18, 2.4);
                  remember();
                }),
                icon: const Icon(Icons.zoom_in),
              ),
              IconButton(
                tooltip: tr.canvasHome,
                onPressed: () => setState(() {
                  expanded
                    ..clear()
                    ..addAll(StudyStore.canvasOverview);
                  selected = null;
                  linkFrom = null;
                  fit(layout().values);
                  remember();
                }),
                icon: const Icon(Icons.hub_outlined),
              ),
              IconButton(
                tooltip: tr.canvasFit,
                onPressed: () => setState(() {
                  fit(layout().values);
                  remember();
                }),
                icon: const Icon(Icons.fit_screen),
              ),
            ],
          ),
        ),
        if (docError)
          TextButton(
            onPressed: loadDocs,
            child: Text(tr.canvasDocsUnavailable),
          ),
        if (notice != null)
          TextButton(
            onPressed: retryWeek == null
                ? loadWeeks
                : () => loadWeek(retryWeek!),
            child: Text(notice!),
          ),
        if (pending.isNotEmpty) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: board()),
              if (term.isNotEmpty &&
                  (searchFocused || widget.initialQuery == query))
                Positioned(
                  top: 0,
                  left: 12,
                  right: 12,
                  child: Material(
                    elevation: 3,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 190),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilterChip(
                              label: Text(tr.researchOnly),
                              selected: researchOnly,
                              onSelected: (v) =>
                                  setState(() => researchOnly = v),
                            ),
                          ),
                          if (hits.isEmpty)
                            ListTile(title: Text(tr.noKnowledgeEvidence)),
                          for (final n in hits)
                            ListTile(
                              dense: true,
                              leading: Icon(icon(n.kind)),
                              title: Text(
                                n.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => setState(() {
                                if (linkFrom == null) {
                                  reveal(n.id);
                                } else {
                                  toggleLink(n.id);
                                }
                                search.clear();
                                query = '';
                                searchFocused = false;
                                remember();
                              }),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              linkFrom != null ? tr.canvasLinkHint : tr.canvasHint,
              style: const TextStyle(color: muted, fontSize: 12),
            ),
          ),
        ),
      ],
    );
  }
}

class _CanvasLines extends CustomPainter {
  _CanvasLines(
    this.graph,
    this.positions,
    this.expanded,
    this.center,
    this.zoom,
    this.links,
  );
  final KnowledgeGraph graph;
  final Map<String, Offset> positions;
  final Set<String> expanded;
  final Map<String, Set<String>> links;
  final Offset center;
  final double zoom;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(const Color(0xfff4f5ef), BlendMode.src);
    final origin = size.center(Offset.zero) - center * zoom,
        step = math.max(16.0, 28 * zoom);
    final dots = Paint()..color = const Color(0xffc6d2c8);
    for (double x = origin.dx % step; x < size.width; x += step) {
      for (double y = origin.dy % step; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1, dots);
      }
    }
    final pen = Paint()
      ..color = const Color(0xff809e91)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    void edge(Offset from, Offset to, {bool personal = false}) {
      final dir = from.dx <= to.dx ? 1 : -1;
      final a = origin + (from + Offset(dir * cardSize.width / 2, 0)) * zoom;
      final b = origin + (to - Offset(dir * cardSize.width / 2, 0)) * zoom;
      if (!Rect.fromPoints(a, b).inflate(4).overlaps(Offset.zero & size)) {
        return;
      }
      final mid = (a.dx + b.dx) / 2;
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
      if (!personal) {
        canvas.drawPath(path, pen);
        return;
      }
      final stroke = Paint()
        ..color = const Color(0xff916735)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      for (final metric in path.computeMetrics()) {
        for (double start = 0; start < metric.length; start += 11) {
          canvas.drawPath(
            metric.extractPath(start, math.min(start + 6, metric.length)),
            stroke,
          );
        }
      }
    }

    for (final parent in expanded) {
      final from = positions[parent];
      if (from == null) continue;
      for (final id in graph.nodes[parent]!.children) {
        final to = positions[id];
        if (to != null) edge(from, to);
      }
    }
    for (final e in links.entries) {
      final from = positions[e.key];
      if (from == null) continue;
      for (final id in e.value) {
        final to = positions[id];
        if (to != null) edge(from, to, personal: true);
      }
    }
  }

  @override
  bool shouldRepaint(_CanvasLines old) => true;
}
