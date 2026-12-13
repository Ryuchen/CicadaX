import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/weekly_research.dart';
import 'design/glass_surface.dart';
import 'backend/repository_docs.dart';
import 'backend/search_excerpt.dart';
import 'backend/workbench.dart';
import 'backend/study_outline.dart';
import 'browser/document_navigation.dart';
import 'document_text.dart';
import 'knowledge_graph.dart';
import 'language.dart';
import 'search_highlight.dart';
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
    this.revision,
    required this.weeklySource,
    required this.documentSource,
    this.studyLibrary,
    this.inspectNode,
    this.onSourcesChanged,
    this.topBar,
    this.openInObsidian,

    required this.openTopic,
    required this.openTurn,
  });
  final StudyLibrary? studyLibrary;
  final WeeklySource weeklySource;
  final DocumentSource documentSource;
  final void Function(KnowledgeNode, List<KnowledgeNode>)? inspectNode;
  final Widget? topBar;
  final Future<void> Function(String)? openInObsidian;
  final VoidCallback? onSourcesChanged;
  final KnowledgeIndex index;
  final StudyStore store;
  final Future<void> Function() save;
  final Future<void> Function(Lesson, [Passage?]) open;
  final void Function(String, String, [String?]) openTopic;
  final void Function(Lesson, int) openTurn;
  final String initialQuery;
  final String? initialNode;
  final int? revision;

  final bool busy;
  @override
  KnowledgeMapState createState() => KnowledgeMapState();
}

const cardSize = Size(CanvasView.cardWidth, CanvasView.cardHeight);

class KnowledgeMapState extends State<KnowledgeMap> {
  late final shelf = widget.weeklySource;
  late final docs = widget.documentSource;
  bool docError = false, loadingDocs = false;
  String boardId = 'root';
  CanvasView get view => widget.store.viewFor(boardId);
  Set<String> boardNodes = {};
  bool onBoard(String id) => boardId == 'root'
      ? graph.personalBoard(id) == null
      : boardNodes.contains(id);

  void boardScope() {
    boardNodes = {};
    if (boardId == 'root') return;
    final todo = [boardId];
    while (todo.isNotEmpty) {
      final id = todo.removeLast();
      if (boardNodes.add(id)) {
        todo.addAll(
          graph.nodes[id]!.children.where((c) => graph.owners[c] == id),
        );
      }
    }
  }

  void restoreView() {
    selected = graph.nodes.containsKey(view.selected) && onBoard(view.selected!)
        ? view.selected
        : boardId;
    final c = view.camera;
    center = c == null ? Offset.zero : Offset(c.$1, c.$2);
    zoom = c?.$3.clamp(.18, 2.4) ?? 1;
    initialFit = c == null;
    cachedLayout = null;
    lastSearch = null;
  }

  void switchBoard(String id, {bool inspectSelection = true}) {
    if (boardId == id || id != 'root' && !graph.boards.containsKey(id)) return;
    setState(() {
      view.selected = selected;
      view.camera = (center.dx, center.dy, zoom);
      boardId = id;
      widget.store.activeBoard = id;
      boardScope();
      readRequest++;
      searchTimer?.cancel();
      query = '';
      search.clear();
      searchFocused = false;
      updateSearchLayer();
      researchOnly = false;
      remoteHits = {};
      searchingDocs = false;
      remoteTerm = '';
      linkFrom = null;
      restoreView();
    });
    unawaited(widget.save());
    if (inspectSelection) inspect(graph.nodes[selected!]!);
  }

  Future<void> refreshBoards() async {
    try {
      await widget.studyLibrary!.refresh();
      if (!mounted) return;
      setState(() {
        final files = widget.studyLibrary!.files.values;
        if (boardId != 'root' &&
            !files.any(
              (d) =>
                  d.rows.any((r) => r['id'] == boardId && r['board'] == true),
            )) {
          boardId = 'root';
          widget.store.activeBoard = boardId;
        }
        rebuild();
        restoreView();
      });
      inspect(graph.nodes[selected!]!);
      unawaited(widget.save());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr.studyDirectoryError)));
      }
    }
  }

  Widget boardSelector({bool compact = false}) => PopupMenuButton<String>(
    tooltip: compact
        ? '${tr.switchCanvas} · ${graph.boards[boardId] ?? tr.overviewCanvas}'
        : tr.switchCanvas,
    onSelected: (id) => id == '@refresh' ? refreshBoards() : switchBoard(id),
    itemBuilder: (_) => [
      for (final e in {'root': tr.overviewCanvas, ...graph.boards}.entries)
        CheckedPopupMenuItem(
          value: e.key,
          checked: e.key == boardId,
          child: Text(e.value),
        ),
      const PopupMenuDivider(),
      PopupMenuItem(value: '@refresh', child: Text(tr.reloadStudyFiles)),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.account_tree_outlined, size: 18),
          if (!compact) const SizedBox(width: 6),
          if (!compact)
            Flexible(
              child: Text(
                graph.boards[boardId] ?? tr.overviewCanvas,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (!compact) const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    ),
  );
  final weeks = <String>{},
      reports = <String, WeeklyReport>{},
      pending = <String>{};
  late KnowledgeGraph graph;
  late final search = TextEditingController(text: widget.initialQuery);
  final searchLayer = OverlayPortalController();
  late String query = widget.initialQuery;
  String? selected, notice, retryWeek, linkFrom;
  Offset center = Offset.zero, anchor = Offset.zero;
  double zoom = .8, startZoom = 1;
  Size viewport = Size.zero;
  bool initialFit = true, searchFocused = false, researchOnly = false;
  (KnowledgeGraph, String, bool)? lastSearch;
  List<KnowledgeNode> results = [];
  Timer? saveTimer, searchTimer;
  Map<String, String> remoteHits = {};
  bool searchingDocs = false;
  String remoteTerm = '';
  int readRequest = 0, _vaultReadGeneration = 0;
  bool dismissSearch() {
    if (!searchFocused || query.isEmpty) return false;
    searchLayer.hide();
    setState(() => searchFocused = false);
    return true;
  }

  void updateSearchLayer() {
    if (widget.topBar == null) return;
    if (searchFocused && query.trim().isNotEmpty) {
      if (!searchLayer.isShowing) searchLayer.show();
    } else {
      searchLayer.hide();
    }
  }

  bool get lazy => docs is LazyDocumentSource;
  final loadingBodies = <String, Future<void>>{};
  final failedBodies = <String>{};
  Future<void> hydrate(String id) async {
    final personal = graph.personalDocs[id];
    if (personal != null) {
      if (personal.lines != null) return;
      try {
        await widget.studyLibrary!.hydrate(personal);
        if (!mounted) return;
        setState(() {
          failedBodies.remove(personal.root);
          rebuild();
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => failedBodies.add(personal.root));
      }
      widget.onSourcesChanged?.call();
      return;
    }
    final source = docs, path = graph.documentPaths[id];
    if (source is! LazyDocumentSource || path == null) return;
    if (source.files[path]?.loaded == true) {
      await source.hydrate(path); // Touch the resident body in the LRU.
      return;
    }
    await (loadingBodies[path] ??= _hydrate(source, path).whenComplete(() {
      loadingBodies.remove(path);
    }));
  }

  Future<void> _hydrate(LazyDocumentSource source, String path) async {
    try {
      await source.hydrate(path);
      if (!mounted) return;
      failedBodies.remove(path);
      setState(() {
        lastSearch = null;
        if (!graph.updateDocumentBodies(source.files, path)) rebuild();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => failedBodies.add(path));
    }
    widget.onSourcesChanged?.call();
  }

  bool needsBody(String id) => graph.personalDocs.containsKey(id)
      ? graph.personalDocs[id]!.lines == null
      : docs.files[graph.documentPaths[id]]?.loaded == false;
  Future<void> retryBody(String id) =>
      graph.personalDocs.containsKey(id) ? refreshBoards() : hydrate(id);

  bool bodyFailed(String id) => failedBodies.contains(
    graph.personalDocs[id]?.root ?? graph.documentPaths[id],
  );

  void searchDocuments(String value) {
    searchTimer?.cancel();
    remoteHits = {};
    remoteTerm = '';
    lastSearch = null;
    final term = value.trim().toLowerCase(), source = docs, board = boardId;
    final library = widget.studyLibrary;
    searchingDocs =
        term.isNotEmpty &&
        (board == 'root'
            ? source is LazyDocumentSource
            : library is SearchableStudyLibrary);
    if (term.isEmpty) return;
    searchTimer = Timer(const Duration(milliseconds: 180), () async {
      if (board == 'root') unawaited(loadSearchWeek(term));
      if (!mounted || boardId != board || query.trim().toLowerCase() != term) {
        return;
      }
      Map<String, String> hits = {};
      try {
        if (board == 'root' && source is LazyDocumentSource) {
          hits = await source.searchSections(term);
        } else if (board != 'root' && library is SearchableStudyLibrary) {
          hits = await library.search(board, term);
        }
      } catch (_) {
        // Titles and any loaded excerpts remain searchable locally.
      }
      if (!mounted || boardId != board || query.trim().toLowerCase() != term) {
        return;
      }
      setState(() {
        remoteHits = hits;
        remoteTerm = term;
        lastSearch = null;
        searchingDocs = false;
      });
    });
  }

  Future<void> flushPendingVaultSave() async {
    if (saveTimer?.isActive != true) return;
    saveTimer!.cancel();
    await widget.save();
  }

  void restoreVault() {
    searchTimer?.cancel();
    setState(() {
      readRequest++;
      _vaultReadGeneration++;
      remoteHits = {};
      remoteTerm = '';
      lastSearch = null;
      pending.clear();
      loadingWeeks.clear();
      reports.clear();
      weeks.clear();
      failedBodies.clear();
      boardId = 'root';
      rebuild();
      final board = widget.store.activeBoard;
      if (graph.boards.containsKey(board)) {
        boardId = board;
        boardScope();
      }
      restoreView();
      searchDocuments(query);
    });
    unawaited(loadWeeks());
  }

  Future<void> loadSearchWeek(String term) async {
    if (weeks.isEmpty) return;
    final week = queryWeek(term) ?? (weeks.toList()..sort()).last;
    if (weeks.contains(week) && !reports.containsKey(week)) {
      await loadWeek(week);
    }
  }

  Set<String> get expanded => view.expanded;

  @override
  void initState() {
    super.initState();
    rebuild();
    final saved = widget.store.activeBoard;
    if (graph.boards.containsKey(saved)) {
      boardId = saved;
      boardScope();
    }
    restoreView();
    final removedBoard =
        saved.startsWith('personal/') &&
        boardId == 'root' &&
        widget.studyLibrary?.files.isNotEmpty == true;
    if (removedBoard) widget.store.activeBoard = boardId;
    if (boardId != 'root' || removedBoard) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) inspect(graph.nodes[selected!]!);
      });
    }
    if (widget.initialNode case final id?) {
      reveal(id);
      expanded.add(id);
    }
    loadWeeks();
    loadDocs();
  }

  @override
  void didUpdateWidget(KnowledgeMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialQuery != widget.initialQuery) {
      query = widget.initialQuery;
      search.text = query;
    }
    if (widget.revision == null ||
        widget.revision != oldWidget.revision ||
        oldWidget.initialQuery != widget.initialQuery ||
        graphLanguage != language.value.languageCode) {
      rebuild();
    }
    if (widget.initialNode case final id? when id != oldWidget.initialNode) {
      reveal(id);
      if (graph.nodes.containsKey(id)) expanded.add(id);
    }
  }

  @override
  void dispose() {
    if (saveTimer?.isActive == true) {
      saveTimer!.cancel();
      unawaited(widget.save());
    }
    shelf.close();
    docs.close();
    searchTimer?.cancel();
    search.dispose();
    super.dispose();
  }

  String graphLanguage = "";
  void rebuild() {
    cachedLayout = null;
    graphLanguage = language.value.languageCode;
    graph = KnowledgeGraph(
      widget.index,
      widget.store,
      weeks,
      reports.values,
      docs.files,
    );
    graph.addStudyCanvases(widget.studyLibrary?.files.values ?? []);
    graph.addWebClips(widget.store);
    boardScope();
  }

  Future<void> loadDocs() async {
    if (loadingDocs) return;
    loadingDocs = true;
    try {
      if (docs.files.isEmpty) {
        await docs.restore();
      }
      if (!mounted) return;
      if (docs.files.isNotEmpty) setState(rebuild);
      await docs.refresh();
      if (mounted) {
        setState(() {
          docError = false;
          rebuild();
          widget.onSourcesChanged?.call();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          docError = true;
          rebuild();
          widget.onSourcesChanged?.call();
        });
      }
    } finally {
      loadingDocs = false;
    }
  }

  Future<void> loadWeeks() async {
    final generation = _vaultReadGeneration;
    final cached = await shelf.cachedWeeks();
    if (!mounted || generation != _vaultReadGeneration) return;
    if (cached.any((w) => !weeks.contains(w))) {
      setState(() {
        weeks.addAll(cached);
        rebuild();
      });
    }
    if (cached.isNotEmpty && query.isNotEmpty) unawaited(loadSearchWeek(query));
    if (cached.isNotEmpty && !lazy) {
      final latest = (cached.toList()..sort()).last;
      try {
        final report = await shelf.report(latest, online: false);
        if (!mounted || generation != _vaultReadGeneration) return;
        useReport(report);
      } catch (_) {
        /* Remote lookup follows. */
      }
    }
    if (!mounted || generation != _vaultReadGeneration) return;
    try {
      final remote = await shelf.weeks();
      if (!mounted || generation != _vaultReadGeneration) return;
      if (remote.any((w) => !weeks.contains(w))) {
        setState(() {
          weeks.addAll(remote);
          rebuild();
        });
        widget.onSourcesChanged?.call();
      }
      if (weeks.isNotEmpty &&
          (query.isNotEmpty || lazy && graph.nodes[selected]?.topic != null)) {
        await loadSearchWeek(query);
      }
      if (remote.isNotEmpty && !lazy) await loadWeek(remote.first);
    } catch (_) {
      if (mounted && generation == _vaultReadGeneration) {
        setState(() {
          retryWeek = null;
          notice = tr.canvasArchiveUnavailable;
        });
      }
    }
    for (final week in weeks.toList()) {
      if (!mounted || generation != _vaultReadGeneration) return;
      if (expanded.contains('week/$week') && !reports.containsKey(week)) {
        await loadWeek(week);
      }
    }
  }

  void useReport(WeeklyReport report) {
    if (!mounted) return;
    final current = reports[report.week];
    // A cached or slower request must not replace a newer weekly snapshot.
    if (current != null &&
        DateTime.parse(current.stamp).isAfter(DateTime.parse(report.stamp))) {
      return;
    }
    report.indexPapers(widget.index);
    if (current != null && current.stamp == report.stamp) {
      final previous = DateTime.tryParse(
        current.data['social_generated_at'] ?? '',
      );
      final updated = DateTime.tryParse(
        report.data['social_generated_at'] ?? '',
      );
      if (updated == null || previous != null && !updated.isAfter(previous)) {
        return;
      }
    }
    setState(() {
      weeks.add(report.week);
      reports[report.week] = report;
      notice = null;
      rebuild();
    });
    widget.onSourcesChanged?.call();
  }

  final loadingWeeks = <String, Future<void>>{};
  Future<void> loadWeek(String week) {
    final generation = _vaultReadGeneration;
    return loadingWeeks.putIfAbsent(
      week,
      () => _loadWeek(week, generation).whenComplete(() {
        if (generation == _vaultReadGeneration) loadingWeeks.remove(week);
      }),
    );
  }

  Future<void> _loadWeek(String week, int generation) async {
    if (!pending.add(week)) return;
    setState(() {});
    try {
      WeeklyReport r;
      try {
        r = await shelf.report(week, online: true);
      } catch (_) {
        r = await shelf.report(week, online: false);
      }
      if (mounted && generation == _vaultReadGeneration) useReport(r);
    } catch (_) {
      if (mounted && generation == _vaultReadGeneration) {
        setState(() {
          retryWeek = week;
          notice = tr.weekUnavailable(week);
        });
      }
    } finally {
      if (mounted && generation == _vaultReadGeneration) {
        setState(() => pending.remove(week));
      }
    }
  }

  Iterable<String> children(String id) => relatedIds(id).where(onBoard);

  Iterable<String> relatedIds(String id) sync* {
    final node = graph.nodes[id]!;
    yield* node.children;
    for (final target in widget.store.canvasLinks[id] ?? const <String>{}) {
      if (graph.nodes.containsKey(target) && !node.children.contains(target)) {
        yield target;
      }
    }
  }

  void toggleLink(String target) {
    cachedLayout = null;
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
    widget.onSourcesChanged?.call();
    remember();
  }

  Map<String, Offset>? cachedLayout;
  final edgeCells = <(int, int), List<(Offset, Offset, bool)>>{};
  final longEdges = <(Offset, Offset, bool)>[];
  Set<(Offset, Offset, bool)> visibleEdges(Rect r) {
    final edges = longEdges.toSet();
    for (int x = (r.left / 768).floor(); x <= (r.right / 768).floor(); x++) {
      for (int y = (r.top / 768).floor(); y <= (r.bottom / 768).floor(); y++) {
        if (edgeCells[(x, y)] case final bucket?) edges.addAll(bucket);
      }
    }
    return edges;
  }

  final regions = <(int, int), List<String>>{};
  Iterable<String> visibleNodes(Rect r) sync* {
    for (int x = (r.left / 768).floor(); x <= (r.right / 768).floor(); x++) {
      for (int y = (r.top / 768).floor(); y <= (r.bottom / 768).floor(); y++) {
        for (final id in regions[(x, y)] ?? const <String>[]) {
          if (r.contains(cachedLayout![id]!)) yield id;
        }
      }
    }
  }

  Map<String, Offset> layout() {
    if (cachedLayout != null) return cachedLayout!;
    // Lay out a spanning tree, then draw all additional relationships over it.
    // Count leaves first so sibling subtrees occupy disjoint vertical bands.
    final queue = [boardId], seen = {boardId}, tree = <String, List<String>>{};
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
    final roots = tree[boardId]!;
    final result = <String, Offset>{boardId: Offset.zero};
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
        result[id] = Offset(
          side * depth * CanvasView.columnPitch,
          (y + span[id]! / 2) * CanvasView.rowPitch,
        );
        var cursor = y;
        for (final c in tree[id]!) {
          work.add((c, depth + 1, cursor));
          cursor += span[c]!;
        }
      }
    }
    for (final id in result.keys.toList()) {
      if (view.positions[id] case (final x, final y)) {
        result[id] = Offset(x, y);
      }
    }
    regions.clear();
    for (final e in result.entries) {
      final p = e.value;
      (regions[((p.dx / 768).floor(), (p.dy / 768).floor())] ??= []).add(e.key);
    }
    edgeCells.clear();
    longEdges.clear();
    void indexEdge(String from, String to, bool personal) {
      final a = result[from], b = result[to];
      if (a == null || b == null) return;
      final bounds = Rect.fromPoints(a, b);
      final x1 = (bounds.left / 768).floor(),
          x2 = (bounds.right / 768).floor(),
          y1 = (bounds.top / 768).floor(),
          y2 = (bounds.bottom / 768).floor();
      final edge = (a, b, personal);
      if ((x2 - x1 + 1) * (y2 - y1 + 1) > 64) {
        longEdges.add(edge);
        return;
      }
      for (var x = x1; x <= x2; x++) {
        for (var y = y1; y <= y2; y++) {
          (edgeCells[(x, y)] ??= []).add(edge);
        }
      }
    }

    for (final id in expanded) {
      if (!result.containsKey(id)) continue;
      for (final child in graph.nodes[id]!.children) {
        indexEdge(id, child, false);
      }
    }
    for (final e in widget.store.canvasLinks.entries) {
      for (final child in e.value) {
        indexEdge(e.key, child, true);
      }
    }
    return cachedLayout = result;
  }

  void remember() {
    view.selected = selected;
    view.camera = (center.dx, center.dy, zoom);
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
    final topInset = widget.topBar == null
        ? 0.0
        : math.min(125.0, viewport.height * .20);
    center = bounds.center;
    zoom = math
        .min(
          (viewport.width - 40) / bounds.width,
          (viewport.height - 42 - topInset) / bounds.height,
        )
        .clamp(.18, 1.15);
    center -= Offset(0, topInset / (2 * zoom));
  }

  void reveal(String id) {
    final path = graph.path(id);
    if (path.isEmpty) return;
    cachedLayout = null;
    expanded.addAll(path.take(path.length - 1));
    selected = id;
    center = layout()[id]!;
    zoom = .95;
    initialFit = false;
  }

  Future<void> inspect(KnowledgeNode n) async {
    if (widget.inspectNode != null) {
      final serial = ++readRequest;
      view.selected = n.id;
      unawaited(widget.save());
      widget.inspectNode!(n, relatedTo(n.id));
      await hydrate(n.id);
      if (!mounted || serial != readRequest) return;
      if (lazy && n.topic != null && n.week == null && weeks.isNotEmpty) {
        final latest = (weeks.toList()..sort()).last;
        if (!reports.containsKey(latest)) await loadWeek(latest);
      }
      return;
    }
    final serial = ++readRequest;
    await hydrate(n.id);
    if (!mounted || serial != readRequest) return;
    final node = graph.nodes[n.id] ?? n;
    String? linked;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => DocumentNavigation(
        locate: (uri) {
          linked = graph.documentTarget(uri);
          if (linked == null) return false;
          Navigator.pop(ctx, 'follow');
          return true;
        },
        child: AlertDialog(
          scrollable: true,
          title: Text(node.label),
          content: node.body.isEmpty
              ? null
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: DocumentText(node.body, baseUrl: node.url),
                ),
          actions: [
            if (widget.openInObsidian case final open?)
              TextButton(
                onPressed: () => open(node.id),
                child: Text(tr.vaultOpenNote),
              ),
            if (node.url != null && !node.url!.startsWith('cicadax-study:'))
              TextButton(
                onPressed: () => openStudySource(ctx, node.url!),
                child: Text(tr.openOriginal),
              ),
            if (node.topic != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'topic'),
                child: Text(tr.weeklyResearch),
              ),
            if (node.turn != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'turn'),
                child: Text(tr.openAnswer),
              )
            else if (node.lesson != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'open'),
                child: Text(
                  node.lesson!.isResearch ? tr.discussion : tr.openLesson,
                ),
              ),
            if (node.focus != null)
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
      ),
    );
    if (!mounted) return;
    if (action == 'follow' && linked != null) {
      locate(linked!, inspectTarget: true);
    }
    if (action == 'topic') {
      widget.openTopic(node.topic!.$1, node.topic!.$2, node.week);
    }
    if (action == 'turn') widget.openTurn(node.lesson!, node.turn!);
    if (action == 'open' || action == 'ask') {
      await widget.open(node.lesson!, action == 'ask' ? node.focus : null);
    }
  }

  List<KnowledgeNode> relatedTo(String id) => graph.nodes.containsKey(id)
      ? [for (final c in relatedIds(id)) graph.nodes[c]!]
      : [];

  void selectCard(KnowledgeNode n) {
    if (widget.inspectNode == null || linkFrom != null) {
      tap(n);
      return;
    }
    setState(() => selected = n.id);
    inspect(n);
    if (n.kind == NodeKind.archive &&
        n.week != null &&
        !reports.containsKey(n.week)) {
      loadWeek(n.week!);
    }
  }

  void locate(String id, {bool inspectTarget = false}) {
    if (!graph.nodes.containsKey(id)) return;
    if (!onBoard(id)) {
      switchBoard(graph.personalBoard(id) ?? 'root', inspectSelection: false);
    }
    setState(() {
      linkFrom = null;
      reveal(id);
    });
    remember();
    final node = graph.nodes[id]!;
    if (inspectTarget) {
      unawaited(inspect(node));
    } else {
      selectCard(node);
    }
  }

  void tap(KnowledgeNode n) {
    cachedLayout = null;
    if (linkFrom != null) {
      toggleLink(n.id);
      return;
    }
    final related = children(n.id).toList();
    if (related.isNotEmpty && widget.inspectNode != null) inspect(n);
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
    NodeKind.webSource => Icons.travel_explore,
    NodeKind.personal => Icons.bookmarks_outlined,
    NodeKind.archive => Icons.folder_open,
  };

  // Bound the work per visible card. Drawing a preview must never hydrate a file.
  static final _markup = RegExp(
    r'^\s*(?:#{1,6}\s+|>\s*|[-+*]\s+|\d+[.)]\s+)|\*\*|__|`',
    multiLine: true,
  );
  static final _separator = RegExp(r'^[-*_\s]+$');
  static final _link = RegExp(r'!?\[([^\]]+)\]\([^)]*\)');
  String plainText(String value) => value
      .replaceAllMapped(_link, (m) => m[1]!)
      .replaceAll(_markup, '')
      .trim();

  String preview(KnowledgeNode n, List<String> related) {
    final item = n.caseEvidence;
    final raw = item != null
        ? (item.record['excerpt'] as String? ?? item.criterion)
        : n.body.isNotEmpty
        ? n.body
        : n.focus?.text ?? '';
    final title = plainText(n.label);
    for (final line
        in raw.substring(0, math.min(raw.length, 900)).split('\n')) {
      final text = plainText(line);
      if (text.isNotEmpty &&
          text != title &&
          !line.trimLeft().startsWith('```') &&
          !_separator.hasMatch(text)) {
        return text;
      }
    }
    return related
        .take(2)
        .map((id) => plainText(graph.nodes[id]!.label))
        .join(' · ');
  }

  String cardSource(KnowledgeNode n) {
    if (n.isWebEvidence && n.url != null) return Uri.parse(n.url!).host;
    final item = n.caseEvidence;
    if (item != null) {
      return '${item.report.week} · ${splitName(item.row['split'])} ${item.row['id']} · ${item.locator}';
    }
    if (n.id == 'root' || n.kind == NodeKind.track) {
      final courses = widget.index.courses;
      final count = n.id == 'root'
          ? courses.length
          : courses.where((l) => l.track == n.label).length;
      return tr.canvasCourseCount(count);
    }
    final record = KnowledgeRecord(graph, n, widget.store.canvasLinks);
    final file = record.path;
    if (file != null) return file.split('/').last;
    return record.week ??
        n.author ??
        n.lesson?.track ??
        n.topic?.$1 ??
        tr.cardOrigin(record.source.name);
  }

  Widget moveHandle(KnowledgeNode n, Offset pos, Color color) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => setState(() => selected = n.id),
        onPanUpdate: (d) {
          final old = view.positions[n.id];
          final next = (old == null ? pos : Offset(old.$1, old.$2)) + d.delta;
          cachedLayout = null;
          setState(() => view.positions[n.id] = (next.dx, next.dy));
        },
        onPanEnd: (_) => remember(),
        child: Tooltip(
          message: tr.moveCard,
          child: widget.topBar == null
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(0, 5, 8, 5),
                  child: Icon(icon(n.kind), size: 18, color: color),
                )
              : Container(
                  width: 38,
                  height: 38,
                  margin: const EdgeInsets.only(right: 9),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon(n.kind), size: 21, color: color),
                ),
        ),
      );

  Widget expandButton(KnowledgeNode n, int count, Color color) => Tooltip(
    message: expanded.contains(n.id)
        ? tr.collapseConnections
        : tr.expandConnections,
    child: InkWell(
      onTap: () => tap(n),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              expanded.contains(n.id) ? Icons.remove : Icons.add,
              size: 16,
              color: color,
            ),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget card(KnowledgeNode n, Offset pos) {
    final rect = Rect.fromCenter(
      center: (pos - center) * zoom + viewport.center(Offset.zero),
      width: cardSize.width * zoom,
      height: cardSize.height * zoom,
    );
    final related = children(n.id).toList();
    final hasLinks = related.isNotEmpty;
    final compact = zoom < .68;
    final excerpt = zoom < .4 ? '' : preview(n, related);
    final webDesk = widget.topBar != null;
    final hub = n.kind == NodeKind.hub;
    final nativeTrack = !webDesk && n.kind == NodeKind.track;
    final inkColor = hub
        ? brandInk
        : nativeTrack
        ? brandRice
        : ink;
    final secondary = hub
        ? mutedOnRice
        : nativeTrack
        ? mutedOnPine
        : muted;
    final accent = switch (n.kind) {
      NodeKind.hub => brandInk,
      NodeKind.track => brandCeladon,
      NodeKind.archive || NodeKind.personal => muted,
      _ => readingColor,
    };
    final surface = switch (n.kind) {
      NodeKind.hub => brandCeladon,
      NodeKind.track => webDesk ? frost : brandInk,
      NodeKind.summary || NodeKind.topic when !webDesk => frost,
      _ => paper,
    };
    final details =
        n.body.isNotEmpty ||
        n.lesson != null ||
        n.topic != null ||
        n.url != null;
    final detailsButton = details && hasLinks
        ? IconButton(
            tooltip: tr.canvasDetails,
            onPressed: () => inspect(n),
            constraints: const BoxConstraints.tightFor(width: 32, height: 28),
            padding: EdgeInsets.zero,
            icon: Icon(Icons.info_outline, size: 16, color: inkColor),
          )
        : null;
    return Positioned.fromRect(
      key: ValueKey(n.id),
      rect: rect,
      child: FittedBox(
        child: SizedBox.fromSize(
          size: cardSize,
          child: Material(
            elevation: selected == n.id ? 4 : 1,
            surfaceTintColor: Colors.transparent,
            shadowColor: const Color(0x44000000),
            color: surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: selected == n.id
                    ? (hub
                          ? wisteriaOnRice
                          : nativeTrack
                          ? brandWisteria
                          : actionColor)
                    : line,
                width: selected == n.id ? 2 : 1,
              ),
            ),
            child: InkWell(
              onTap: () => selectCard(n),
              borderRadius: BorderRadius.circular(12),
              hoverColor: accent.withValues(alpha: .08),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        moveHandle(n, pos, accent),
                        Expanded(
                          child: Text(
                            graph.personalDocs[n.id]?.root == n.id
                                ? tr.cardOrigin('localMarkdown')
                                : tr.cardKind(n.kind.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: secondary),
                          ),
                        ),
                        if (webDesk && detailsButton != null) detailsButton,
                        if (hasLinks) expandButton(n, related.length, inkColor),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Expanded(
                      child: Align(
                        alignment: compact
                            ? Alignment.centerLeft
                            : Alignment.topLeft,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Flexible(
                              child: Text(
                                plainText(n.label),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'MiSans',
                                  fontSize: compact ? 23 : 17,
                                  height: 1.2,
                                  fontWeight: webDesk
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: inkColor,
                                ),
                              ),
                            ),
                            if (excerpt.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                excerpt,
                                maxLines: compact ? 1 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: compact ? 15 : 13,
                                  height: 1.3,
                                  color: secondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (!compact || !webDesk && detailsButton != null)
                      Row(
                        children: [
                          Expanded(
                            child: compact
                                ? const SizedBox.shrink()
                                : Text(
                                    cardSource(n),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: secondary,
                                      fontSize: 12,
                                    ),
                                  ),
                          ),
                          if (!webDesk && detailsButton != null) detailsButton,
                        ],
                      ),
                  ],
                ),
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
                  RepaintBoundary(
                    child: GlassBackdrop(
                      dark: workbenchColors.brightness == Brightness.dark,
                      child: ColoredBox(
                        color: canvasSurface.withValues(
                          alpha: MediaQuery.highContrastOf(context) ? 1 : .72,
                        ),
                      ),
                    ),
                  ),
                  CustomPaint(
                    painter: _CanvasLines(
                      visibleEdges(visible),
                      pos,
                      center,
                      zoom,
                    ),
                  ),
                  for (final id in visibleNodes(visible))
                    card(graph.nodes[id]!, pos[id]!),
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
    bool matches(KnowledgeNode n) =>
        n.label.toLowerCase().contains(term) ||
        n.body.toLowerCase().contains(term) ||
        n.clip != null &&
            (n.clip!.query.toLowerCase().contains(term) ||
                n.url!.toLowerCase().contains(term));
    if (boardId != 'root') {
      lastSearch = key;
      return results = [for (final id in boardNodes) graph.nodes[id]!]
          .where(
            (node) =>
                matches(node) ||
                remoteTerm == term && remoteHits.containsKey(node.id),
          )
          .take(30)
          .toList();
    }
    final candidates = graph.nodes.values
        .where((n) => onBoard(n.id))
        .where(
          (n) =>
              !researchOnly ||
              n.id.startsWith('week/') ||
              n.id.startsWith('case/') ||
              n.id.startsWith('x/') ||
              n.lesson?.isResearch == true,
        );
    final found = <String, KnowledgeNode>{};
    for (final n in candidates) {
      if (n.label.toLowerCase() == term ||
          n.clip?.query.toLowerCase() == term) {
        found[n.id] = n;
      }
    }
    final sources = widget.index.search(
      term,
      limit: 15,
      researchOnly: researchOnly,
    );
    final passages = <(String, String), KnowledgeNode>{};
    for (final n in candidates) {
      if (n.lesson != null && n.focus != null) {
        // Authored material is inserted before discussion snapshots in the graph.
        passages.putIfAbsent((n.lesson!.id, n.focus!.text), () => n);
      }
    }
    for (final hit in sources) {
      final n =
          graph.nodes['case/${hit.lesson.id}'] ??
          passages[(hit.lesson.id, hit.passage.text)];
      if (n != null) found[n.id] = n;
    }
    if (KnowledgeIndex.isWeeklyCaseQuery(term)) {
      lastSearch = key;
      return results = found.values.toList();
    }
    for (final n in candidates) {
      if (matches(n) || n.id.toLowerCase().contains(term)) {
        found[n.id] = n;
      }
      if (found.length >= 30) break;
    }
    if (!researchOnly && remoteTerm == term) {
      for (final id in remoteHits.keys) {
        if (graph.nodes[id] case final node?) found[id] = node;
      }
    }
    lastSearch = key;
    return results = found.values.take(30).toList();
  }

  void chooseSearchResult(KnowledgeNode node) => setState(() {
    if (linkFrom == null) {
      reveal(node.id);
      if (widget.inspectNode != null) inspect(node);
    } else {
      toggleLink(node.id);
    }
    search.clear();
    query = '';
    searchFocused = false;
    updateSearchLayer();
    remember();
  });

  Widget searchRow(KnowledgeNode node, String term, RegExp? terms) {
    final title = plainText(node.label);
    final lesson = node.lesson;
    final source =
        graph.documentPaths[node.id] ??
        (node.kind == NodeKind.passage &&
                lesson != null &&
                !lesson.isResearch &&
                lesson.title != title
            ? lesson.title
            : cardSource(node));
    final raw =
        node.caseEvidence?.record['excerpt'] as String? ??
        node.focus?.text ??
        (node.body.isNotEmpty ? node.body : lesson?.lead ?? '');
    final remote = remoteTerm == term ? remoteHits[node.id] : null;
    final snippet = plainText(
      remote != null && remote.isNotEmpty
          ? remote
          : searchExcerpt(raw, term, terms),
    );
    final accent = node.isWebEvidence ? readingColor : actionColor;
    final metadata = [
      tr.cardKind(node.kind.name),
      if (source.isNotEmpty && source != title) source,
    ].join(' · ');
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => chooseSearchResult(node),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon(node.kind), size: 17, color: accent),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      searchHighlight(title, terms, accent, readingHeading(14)),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text.rich(
                      searchHighlight(
                        metadata,
                        terms,
                        accent,
                        const TextStyle(
                          fontSize: 12,
                          color: muted,
                          height: 1.35,
                        ),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (snippet.isNotEmpty && snippet != title) ...[
                      const SizedBox(height: 4),
                      Text.rich(
                        searchHighlight(
                          snippet,
                          terms,
                          accent,
                          const TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: ink,
                          ),
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget searchChoices(String term, List<KnowledgeNode> hits) {
    final terms = searchTerms(term);
    final loading =
        hits.isEmpty && (pending.isNotEmpty || searchingDocs && !researchOnly);
    return Material(
      elevation: widget.topBar == null ? 3 : 9,
      color: widget.topBar == null ? null : frost,
      shape: widget.topBar == null ? null : deskFrame,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.min(390.0, MediaQuery.sizeOf(context).height * .52),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      loading
                          ? tr.searchReadingIndex
                          : tr.searchResultsShown(hits.length),
                      style: const TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                  Flexible(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FilterChip(
                        label: Text(tr.researchOnly),
                        selected: researchOnly,
                        onSelected: (value) =>
                            setState(() => researchOnly = value),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (loading)
              const LinearProgressIndicator(minHeight: 2)
            else if (hits.isEmpty)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(tr.noKnowledgeEvidence),
              )
            else
              Flexible(
                child: ListView.separated(
                  key: ValueKey((term, researchOnly)),
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: hits.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 42, endIndent: 12),
                  itemBuilder: (_, i) => searchRow(hits[i], term, terms),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final term = query.trim().toLowerCase(), hits = find(term);
    final tools = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: search,
                  onTap: () => setState(() {
                    searchFocused = true;
                    updateSearchLayer();
                  }),
                  onChanged: (v) => setState(() {
                    query = v;
                    searchDocuments(v);
                    searchFocused = true;
                    updateSearchLayer();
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
                              updateSearchLayer();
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
                  cachedLayout = null;
                  expanded
                    ..clear()
                    ..addAll(
                      boardId == 'root' ? StudyStore.canvasOverview : [boardId],
                    );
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
      ],
    );
    final choices =
        (term.isNotEmpty && (searchFocused || widget.initialQuery == query))
        ? searchChoices(term, hits)
        : null;
    final floating = widget.topBar;
    if (floating != null) {
      return LayoutBuilder(
        builder: (ctx, box) => Stack(
          children: [
            Positioned.fill(child: board()),
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: Align(
                alignment: Alignment.topLeft,
                child: Material(
                  elevation: 0,
                  color: Colors.transparent,
                  shape: deskFrame,
                  surfaceTintColor: Colors.transparent,
                  child: GlassSurface(
                    base: paper,
                    accent: readingColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 3,
                    ),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        floating,
                        if (widget.studyLibrary != null)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: box.maxWidth < 660 ? 124 : 190,
                            ),
                            child: boardSelector(compact: box.maxWidth < 550),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 72,
              left: 12,
              width: math.min(480.0, box.maxWidth - 24),
              child: OverlayPortal.overlayChildLayoutBuilder(
                controller: searchLayer,
                overlayChildBuilder: (_, info) {
                  if (choices == null) return const SizedBox.shrink();
                  final transform = info.childPaintTransform.clone()
                    ..translateByDouble(0, info.childSize.height + 5, 0, 1);
                  return Transform(
                    transform: transform,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: info.childSize.width,
                        child: TapRegion(groupId: searchLayer, child: choices),
                      ),
                    ),
                  );
                },
                child: TapRegion(
                  groupId: searchLayer,
                  onTapOutside: choices == null ? null : (_) => dismissSearch(),
                  child: Material(
                    elevation: 3,
                    color: paper,
                    shape: deskFrame,
                    surfaceTintColor: Colors.transparent,
                    child: tools,
                  ),
                ),
              ),
            ),
            if (linkFrom != null)
              Positioned(
                left: 12,
                bottom: 12,
                child: Material(child: Text(tr.canvasLinkHint)),
              ),
          ],
        ),
      );
    }
    return Column(
      children: [
        if (widget.studyLibrary != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: boardSelector(),
          ),
        tools,
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: board()),
              if (choices != null)
                Positioned(top: 0, left: 12, right: 12, child: choices),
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
  _CanvasLines(this.edges, this.positions, this.center, this.zoom);
  final Set<(Offset, Offset, bool)> edges;
  final Map<String, Offset> positions;
  final Offset center;
  final double zoom;
  @override
  void paint(Canvas canvas, Size size) {
    final origin = size.center(Offset.zero) - center * zoom,
        step = math.max(16.0, 28 * zoom);
    final dots = Paint()..color = gridDot.withValues(alpha: .72);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.7, -.9),
          radius: 1.45,
          colors: [
            readingColor.withValues(alpha: .07),
            readingColor.withValues(alpha: 0),
          ],
        ).createShader(Offset.zero & size),
    );
    for (double x = origin.dx % step; x < size.width; x += step) {
      for (double y = origin.dy % step; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1, dots);
      }
    }
    final pen = Paint()
      ..color = graphLine
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.25;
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
      final port = Paint()..color = personal ? readingColor : graphLine;
      canvas.drawCircle(a, 2.4, port);
      canvas.drawCircle(b, 2.4, port);
      if (!personal) {
        canvas.drawPath(path, pen);
        return;
      }
      final stroke = Paint()
        ..color = readingColor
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

    for (final (a, b, personal) in edges) {
      edge(a, b, personal: personal);
    }
  }

  @override
  bool shouldRepaint(_CanvasLines old) =>
      positions != old.positions || center != old.center || zoom != old.zoom;
}
