import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/weekly_research.dart';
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
import 'desk_controls.dart';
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
    this.active = true,
    this.revision,
    required this.weeklySource,
    required this.documentSource,
    this.studyLibrary,
    this.inspectNode,
    this.recordClaim,
    this.onSourcesChanged,
    this.windows,
    this.trailingInset = 0,
    this.openInObsidian,

    required this.openTopic,
    required this.openTurn,
  });
  final StudyLibrary? studyLibrary;
  final WeeklySource weeklySource;
  final DocumentSource documentSource;
  final void Function(KnowledgeNode, List<KnowledgeNode>)? inspectNode;
  final ValueChanged<KnowledgeNode>? recordClaim;
  final Widget? windows;
  final double trailingInset;
  final Future<void> Function(String)? openInObsidian;
  final VoidCallback? onSourcesChanged;
  final KnowledgeIndex index;
  final StudyStore store;
  final Future<void> Function() save;
  final Future<void> Function(Lesson, [Passage?]) open;
  final void Function(String, String, [String?]) openTopic;
  final ValueChanged<KnowledgeNode> openTurn;
  final String initialQuery;
  final String? initialNode;
  final int? revision;

  final bool busy, active;
  @override
  KnowledgeMapState createState() => KnowledgeMapState();
}

const cardSize = Size(CanvasView.cardWidth, CanvasView.cardHeight);

class KnowledgeMapState extends State<KnowledgeMap> {
  late final shelf = widget.weeklySource;
  late final docs = widget.documentSource;
  Iterable<StudyOutline> get personalFiles =>
      widget.studyLibrary?.files.values ?? const [];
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

  Widget boardSelector(double width) => DeskSelect<String>(
    width: width,
    label: tr.switchCanvas,
    value: boardId,
    options: {
      'root': tr.overviewCanvas,
      ...graph.boards,
      '@refresh': tr.reloadStudyFiles,
    },
    onChanged: (id) => id == '@refresh' ? refreshBoards() : switchBoard(id),
  );

  final weeks = <String>{},
      reports = <String, WeeklyReport>{},
      pending = <String>{};
  late KnowledgeGraph graph;
  String? _coveredFrom;
  Set<String> cachedWeeks = {};
  bool archiveUnavailable = false;
  int get indexedWeeks => cachedWeeks.where(reports.containsKey).length;
  Map<String, ClaimRevision>? _scanned;
  String? _firstReference;
  String? get firstReference {
    final revisions = widget.store.journal.revisions;
    if (!identical(_scanned, revisions)) {
      _scanned = revisions;
      _firstReference = null;
      for (final r in revisions.values) {
        for (final s in r.sources) {
          if (s.lesson?.startsWith('wiki|') != true) {
            continue;
          }
          final week = queryWeek(s.lesson!);
          if (week != null &&
              (_firstReference == null ||
                  week.compareTo(_firstReference!) < 0)) {
            _firstReference = week;
          }
        }
      }
    }
    return _firstReference;
  }

  late final search = TextEditingController(text: widget.initialQuery);
  final searchFocus = FocusNode();
  late String query = widget.initialQuery;
  String? selected, notice, retryWeek, linkFrom;
  Offset center = Offset.zero, anchor = Offset.zero;
  double zoom = .8, startZoom = 1;
  Size viewport = Size.zero;
  bool initialFit = true, researchOnly = false;
  late bool searchFocused = widget.initialQuery.isNotEmpty;
  (KnowledgeGraph, String, bool)? lastSearch;
  List<KnowledgeNode> results = [];
  Timer? saveTimer, searchTimer;
  Map<String, String> remoteHits = {};
  bool searchingDocs = false;
  String remoteTerm = '';
  int readRequest = 0, _vaultReadGeneration = 0;
  bool dismissSearch() {
    if (!searchFocused || query.isEmpty) return false;
    searchFocus.unfocus();
    setState(() => searchFocused = false);
    return true;
  }

  void focusSearch() {
    searchFocus.requestFocus();
    setState(() => searchFocused = true);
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
      cachedWeeks.clear();
      archiveUnavailable = false;
      _coveredFrom = null;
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

  Future<void> loadSearchWeek(String term, {bool online = false}) async {
    if (weeks.isEmpty) return;
    final week = queryWeek(term) ?? (weeks.toList()..sort()).last;
    if (weeks.contains(week) && !reports.containsKey(week)) {
      await loadWeek(week, online: online);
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
        if (mounted && widget.active) inspect(graph.nodes[selected!]!);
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
    if (firstReference case final week?
        when _coveredFrom == null || week.compareTo(_coveredFrom!) < 0) {
      unawaited(loadWeeks());
    }
    if (oldWidget.initialQuery != widget.initialQuery) {
      query = widget.initialQuery;
      search.text = query;
      searchFocused = query.isNotEmpty;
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
    searchFocus.dispose();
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

  Future<void> loadWeeks({bool online = false, bool compare = false}) async {
    final generation = _vaultReadGeneration;
    final earliest = firstReference;
    _coveredFrom = earliest;
    try {
      final cached = await shelf.cachedWeeks();
      if (!mounted || generation != _vaultReadGeneration) return;
      cachedWeeks = cached.toSet();
      final latest = (cached.toList()..sort()).lastOrNull;
      final requested = queryWeek(query);
      final loaded = <WeeklyReport>[];
      String? failed;
      for (final week in cachedWeeks) {
        final relevant = earliest != null && week.compareTo(earliest) >= 0;
        if (reports.containsKey(week) ||
            !(compare ||
                relevant ||
                expanded.contains('week/$week') ||
                week == requested ||
                week == latest && (!lazy || query.isNotEmpty))) {
          continue;
        }
        try {
          loaded.add(await shelf.report(week, online: false));
        } on Exception {
          failed = week;
        }
        if (!mounted || generation != _vaultReadGeneration) return;
      }
      setState(() {
        archiveUnavailable = failed != null;
        if (failed != null) {
          retryWeek = failed;
          notice = tr.canvasArchiveUnavailable;
        } else if (notice == tr.canvasArchiveUnavailable) {
          notice = retryWeek = null;
        }
        final added = weeks.length;
        weeks.addAll(cachedWeeks);
        for (final report in loaded) {
          if (reports.containsKey(report.week)) continue;
          report.indexPapers(widget.index, rebuild: false);
          reports[report.week] = report;
        }
        if (loaded.isNotEmpty) widget.index.rebuild();
        if (loaded.isNotEmpty || added != weeks.length) rebuild();
      });
      widget.onSourcesChanged?.call();
      if (!online) return;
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
        await loadSearchWeek(query, online: true);
      }
      if (remote.isNotEmpty && !lazy) {
        await loadWeek(remote.first, online: true);
      }
    } catch (_) {
      if (mounted && generation == _vaultReadGeneration) {
        setState(() {
          retryWeek = null;
          archiveUnavailable = true;
          notice = tr.canvasArchiveUnavailable;
        });
        widget.onSourcesChanged?.call();
      }
    }
    if (!online) return;
    for (final week in weeks.toList()) {
      if (!mounted || generation != _vaultReadGeneration) return;
      if (expanded.contains('week/$week') && !reports.containsKey(week)) {
        await loadWeek(week, online: true);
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
      if (cachedWeeks.isNotEmpty && indexedWeeks == cachedWeeks.length) {
        archiveUnavailable = false;
      }
      notice = null;
      rebuild();
    });
    widget.onSourcesChanged?.call();
  }

  final loadingWeeks = <String, Future<void>>{};
  Future<void> loadWeek(String week, {bool online = false}) {
    final generation = _vaultReadGeneration;
    return loadingWeeks.putIfAbsent(
      week,
      () => _loadWeek(week, generation, online).whenComplete(() {
        if (generation == _vaultReadGeneration) loadingWeeks.remove(week);
      }),
    );
  }

  Future<void> _loadWeek(String week, int generation, bool online) async {
    if (!pending.add(week)) return;
    setState(() {});
    try {
      WeeklyReport r;
      try {
        r = await shelf.report(week, online: online);
      } catch (_) {
        if (!online) rethrow;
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
        child: DeskDialog(
          width: 600,
          title: Text([node.label, ?node.citationCaption].join('\n')),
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
            if (widget.recordClaim != null &&
                (node.evidence.isNotEmpty || node.turn != null))
              TextButton(
                onPressed: () => widget.recordClaim!(node),
                child: Text(tr.claimNew),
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
            if (node.focus != null && node.turn == null)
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
    if (action == 'turn') widget.openTurn(node);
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
      loadWeek(n.week!, online: true);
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
      loadWeeks(online: true);
      return;
    }

    if (n.week != null &&
        n.kind == NodeKind.archive &&
        !reports.containsKey(n.week)) {
      unawaited(loadWeek(n.week!, online: true));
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
    r'^\s*(?:#{1,6}\s+|>\s*|[-+*]\s+|\d+[.)]\s+)|\*\*|__|`|</?p(?:\s[^>]*)?>|<br\s*/?>',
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
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 4, 8, 4),
            child: Icon(
              icon(n.kind),
              size: (16 / zoom).clamp(18, 30),
              color: color,
            ),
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
              size: (15 / zoom).clamp(16, 26),
              color: color,
            ),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: context.desk.caption.copyWith(
                color: color,
                fontSize: (12 / zoom).clamp(12, 21),
                fontFeatures: const [FontFeature.tabularFigures()],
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
    final excerpt = compact ? '' : preview(n, related);
    final c = context.desk;
    final hub = n.kind == NodeKind.hub;
    final selectedCard = selected == n.id;
    final inkColor = hub ? Colors.white : c.ink;
    final secondary = hub ? const Color(0xffcae7dc) : c.muted;
    final accent = hub
        ? brandCeladon
        : selectedCard
        ? c.actionColor
        : c.readingColor;
    final surface = switch (n.kind) {
      NodeKind.hub => brandInk,
      NodeKind.track => c.evidenceSurface,
      _ => c.panel,
    };
    final details =
        n.body.isNotEmpty ||
        n.lesson != null ||
        n.topic != null ||
        n.url != null;
    final detailsButton = details && hasLinks
        ? deskIconButton(
            tooltip: tr.canvasDetails,
            onPressed: () => inspect(n),
            constraints: const BoxConstraints.tightFor(width: 32, height: 28),
            padding: EdgeInsets.zero,
            icon: Icon(
              Icons.info_outline,
              size: (14 / zoom).clamp(16, 24),
              color: secondary,
            ),
          )
        : null;
    return Positioned.fromRect(
      key: ValueKey(n.id),
      rect: rect,
      child: FittedBox(
        child: SizedBox.fromSize(
          size: cardSize,
          child: Material(
            color: surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular((7 / zoom).clamp(6, 16)),
              side: BorderSide(
                color: selectedCard
                    ? (hub ? brandCeladon : c.actionColor)
                    : hub
                    ? brandInk
                    : c.controlOutline,
                width: (selectedCard ? 2 : 1) / zoom,
              ),
            ),
            child: InkWell(
              onTap: () => selectCard(n),
              borderRadius: BorderRadius.circular((7 / zoom).clamp(6, 16)),
              hoverColor: accent.withValues(alpha: .08),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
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
                            style: c.help.copyWith(
                              fontSize: compact
                                  ? (13 / zoom).clamp(13, 21)
                                  : null,
                              color: secondary,
                            ),
                          ),
                        ),
                        ?detailsButton,
                        if (hasLinks) expandButton(n, related.length, inkColor),
                      ],
                    ),
                    const SizedBox(height: 4),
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
                                style: c.itemTitle.copyWith(
                                  fontSize: compact
                                      ? (14 / zoom).clamp(20, 28)
                                      : null,
                                  color: inkColor,
                                ),
                              ),
                            ),
                            if (excerpt.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                excerpt,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: c.help.copyWith(color: secondary),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (!compact)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              cardSource(n),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: c.help.copyWith(color: secondary),
                            ),
                          ),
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
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() {});
          });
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
                      visibleEdges(visible),
                      pos,
                      center,
                      zoom,
                      context.desk,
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
    final accent = node.isWebEvidence
        ? context.desk.readingColor
        : context.desk.actionColor;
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
                      searchHighlight(
                        title,
                        terms,
                        accent,
                        context.desk.itemTitle,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      searchHighlight(
                        metadata,
                        terms,
                        accent,
                        context.desk.help,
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
                          context.desk.prose,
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
      elevation: 4,
      color: context.desk.panel,
      shape: context.desk.deskFrame,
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
                      style: context.desk.caption,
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

  Widget canvasTools() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      deskIconButton(
        tooltip: tr.canvasLink,
        isSelected: linkFrom != null,
        onPressed: selected == null
            ? null
            : () =>
                  setState(() => linkFrom = linkFrom == null ? selected : null),
        icon: const Icon(Icons.add_link),
      ),
      deskIconButton(
        tooltip: tr.canvasZoomOut,
        onPressed: () => setState(() {
          zoom = (zoom / 1.25).clamp(.18, 2.4);
          remember();
        }),
        icon: const Icon(Icons.remove),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48),
        child: Text(
          '${(zoom * 100).round()}%',
          softWrap: false,
          textAlign: TextAlign.center,
          style: context.desk.caption.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      deskIconButton(
        tooltip: tr.canvasZoomIn,
        onPressed: () => setState(() {
          zoom = (zoom * 1.25).clamp(.18, 2.4);
          remember();
        }),
        icon: const Icon(Icons.add),
      ),
      deskIconButton(
        tooltip: tr.canvasHome,
        onPressed: () => setState(() {
          cachedLayout = null;
          expanded
            ..clear()
            ..addAll(boardId == 'root' ? StudyStore.canvasOverview : [boardId]);
          selected = null;
          linkFrom = null;
          fit(layout().values);
          remember();
        }),
        icon: const Icon(Icons.hub_outlined),
      ),
      deskIconButton(
        tooltip: tr.canvasFit,
        onPressed: () => setState(() {
          fit(layout().values);
          remember();
        }),
        icon: const Icon(Icons.fit_screen_outlined),
      ),
    ],
  );

  Widget searchField(String term, List<KnowledgeNode> hits) => TextField(
    controller: search,
    focusNode: searchFocus,
    onTap: focusSearch,
    onChanged: (v) => setState(() {
      query = v;
      searchDocuments(v);
      searchFocused = true;
    }),
    onSubmitted: (_) {
      if (hits.isNotEmpty) chooseSearchResult(hits.first);
    },
    decoration: InputDecoration(
      hintText: tr.searchKnowledge,
      prefixIcon: const Icon(Icons.search, size: 16),
      suffixIcon: term.isEmpty
          ? null
          : deskIconButton(
              tooltip: tr.clearSearch,
              onPressed: () => setState(() {
                search.clear();
                query = '';
                searchDocuments('');
              }),
              icon: const Icon(Icons.close),
            ),
    ),
  );

  Widget canvasStatus() {
    final label = linkFrom != null ? tr.canvasLinkHint : tr.canvasHint;
    final path = graph.path(selected ?? boardId).where(onBoard);
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.desk.line)),
      ),
      child: Row(
        children: [
          if (linkFrom != null || path.isEmpty)
            Expanded(
              child: Text(
                label,
                style: context.desk.help,
                overflow: TextOverflow.ellipsis,
              ),
            )
          else ...[
            Expanded(
              child: Row(
                children: [
                  for (final (index, id)
                      in path.skip(math.max(0, path.length - 3)).indexed) ...[
                    if (index > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          Icons.chevron_right,
                          size: 14,
                          color: context.desk.muted,
                        ),
                      ),
                    Flexible(
                      child: InkWell(
                        onTap: () => setState(() {
                          reveal(id);
                          remember();
                        }),
                        child: Text(
                          plainText(graph.nodes[id]!.label),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.desk.help.copyWith(
                            color: id == selected
                                ? context.desk.secondary
                                : context.desk.muted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          Tooltip(
            message: label,
            child: Icon(
              Icons.info_outline,
              size: 15,
              color: context.desk.muted,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final term = query.trim().toLowerCase(), hits = find(term);
    final showing = searchFocused && term.isNotEmpty;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            focusSearch,
        if (showing)
          const SingleActivator(LogicalKeyboardKey.escape): dismissSearch,
      },
      child: Column(
        children: [
          LayoutBuilder(
            builder: (ctx, box) {
              final narrow =
                  box.maxWidth < (widget.studyLibrary == null ? 470 : 640);
              final fields = Row(
                children: [
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: TapRegion(
                        groupId: searchFocus,
                        onTapOutside: showing ? (_) => dismissSearch() : null,
                        child: searchField(term, hits),
                      ),
                    ),
                  ),
                  if (widget.studyLibrary != null) ...[
                    const SizedBox(width: 8),
                    boardSelector(
                      narrow ? math.min(132, box.maxWidth * .4) : 168,
                    ),
                  ],
                ],
              );
              return Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: narrow ? 8 : 16,
                  vertical: 10,
                ),
                child: narrow
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          fields,
                          const SizedBox(height: 4),
                          canvasTools(),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: fields),
                          const SizedBox(width: 12),
                          canvasTools(),
                        ],
                      ),
              );
            },
          ),
          const Divider(),
          if (docError)
            TextButton(
              onPressed: loadDocs,
              child: Text(tr.canvasDocsUnavailable),
            ),
          if (notice != null)
            TextButton(
              onPressed: retryWeek == null
                  ? () => loadWeeks(online: true)
                  : () => loadWeek(retryWeek!, online: true),
              child: Text(notice!),
            ),
          if (pending.isNotEmpty) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(right: widget.trailingInset, child: board()),
                if (widget.windows != null)
                  Positioned.fill(child: widget.windows!),
                if (showing)
                  Positioned(
                    top: 4,
                    left: 8,
                    right: 8,
                    bottom: 4,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: TapRegion(
                          groupId: searchFocus,
                          child: searchChoices(term, hits),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          canvasStatus(),
        ],
      ),
    );
  }
}

class _CanvasLines extends CustomPainter {
  _CanvasLines(this.edges, this.positions, this.center, this.zoom, this.colors);
  final DeskColors colors;
  final Set<(Offset, Offset, bool)> edges;
  final Map<String, Offset> positions;
  final Offset center;
  final double zoom;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(colors.canvasSurface, BlendMode.src);
    final origin = size.center(Offset.zero) - center * zoom,
        step = math.max(16.0, 24 * zoom);
    final dots = Paint()..color = colors.gridDot;
    for (double x = origin.dx % step; x < size.width; x += step) {
      for (double y = origin.dy % step; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), .85, dots);
      }
    }
    final pen = Paint()
      ..color = colors.graphLine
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
      final port = Paint()
        ..color = personal ? colors.readingColor : colors.graphLine;
      canvas.drawCircle(a, 2.4, port);
      canvas.drawCircle(b, 2.4, port);
      if (!personal) {
        canvas.drawPath(path, pen);
        return;
      }
      final stroke = Paint()
        ..color = colors.readingColor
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
      colors != old.colors ||
      positions != old.positions ||
      center != old.center ||
      zoom != old.zoom;
}
