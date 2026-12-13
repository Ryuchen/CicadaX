import 'language.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show mapEquals, setEquals;

import 'backend/workbench.dart';
import 'visuals.dart';
import 'design/glass_surface.dart';

const _node = Size(192, 88);
const _gap = Offset(44, 26);

class LearningMap extends StatefulWidget {
  const LearningMap({
    super.key,
    required this.lesson,
    required this.graph,
    required this.open,
    required this.save,
    required this.clear,
  });
  final VoidCallback save;
  final VoidCallback? clear;
  final Lesson lesson;
  final StudyGraph graph;
  final ValueChanged<int?> open;
  @override
  State<LearningMap> createState() => _LearningMapState();
}

class _LearningMapState extends State<LearningMap> {
  final camera = TransformationController();
  bool focused = false;
  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final graph = widget.graph;
    final lineage = graph.path(graph.cursor).map((t) => t.id).toSet();
    final nodes = graph.turns.values
        .where(
          (t) => !focused || graph.cursor == null || lineage.contains(t.id),
        )
        .toList();
    final locations = <int, Offset>{};
    final parents = <int>{};
    var nextLane = 0;
    for (final t in nodes) {
      final parent = locations[t.parent];
      final firstChild = t.parent != null && parents.add(t.parent!);
      final y = firstChild
          ? parent!.dy
          : 24.0 + nextLane++ * (_node.height + _gap.dy);
      locations[t.id] = Offset(
        parent == null ? 24 : parent.dx + _node.width + _gap.dx,
        y,
      );
    }
    for (final node in nodes) {
      final saved = graph.positions[node.id];
      if (saved != null) locations[node.id] = Offset(saved.$1, saved.$2);
    }
    return GlassBackdrop(
      dark: workbenchColors.brightness == Brightness.dark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _toolbar(),
          Expanded(
            child: nodes.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(tr.emptyMap, style: prose),
                    ),
                  )
                : LayoutBuilder(
                    builder: (ctx, box) {
                      final w = math.max(
                        box.maxWidth,
                        locations.values.map((p) => p.dx).reduce(math.max) +
                            _node.width +
                            24,
                      );
                      final h = math.max(
                        box.maxHeight,
                        locations.values.map((p) => p.dy).reduce(math.max) +
                            _node.height +
                            24,
                      );
                      return InteractiveViewer(
                        transformationController: camera,
                        constrained: false,
                        minScale: .3,
                        maxScale: 2.5,
                        boundaryMargin: const EdgeInsets.all(64),
                        child: SizedBox(
                          width: w,
                          height: h,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _Connections(
                                    locations,
                                    nodes,
                                    lineage,
                                  ),
                                ),
                              ),
                              for (final t in nodes)
                                Positioned.fromRect(
                                  rect: locations[t.id]! & _node,
                                  child: _turn(
                                    t,
                                    locations[t.id]!,
                                    lineage.contains(t.id),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _toolbar() {
    final graph = widget.graph;
    return Padding(
      padding: const EdgeInsets.fromLTRB(21, 19, 18, 0),
      child: Wrap(
        spacing: 18,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr.learningMap,
                style: heading(26).copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                widget.lesson.title,
                style: const TextStyle(color: muted, fontSize: 13),
              ),
            ],
          ),
          GlassSurface(
            base: paper,
            accent: actionColor,
            radius: 26,
            padding: const EdgeInsets.all(5),
            child: Wrap(
              spacing: 3,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => widget.open(null),
                  icon: const Icon(Icons.add, size: 17),
                  label: Text(tr.newThread),
                ),
                if (graph.turns.isNotEmpty || focused)
                  Semantics(
                    selected: focused,
                    child: TextButton.icon(
                      onPressed: graph.cursor == null
                          ? null
                          : () => setState(() {
                              focused = !focused;
                              camera.value = Matrix4.identity();
                            }),
                      style: TextButton.styleFrom(
                        backgroundColor: focused ? selectedSurface : null,
                        foregroundColor: focused ? actionColor : ink,
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          fontFamily: 'MiSans',
                        ),
                      ),
                      icon: Icon(
                        focused ? Icons.check : Icons.route_outlined,
                        size: 16,
                      ),
                      label: Text(tr.currentPath),
                    ),
                  ),
                if (graph.turns.isNotEmpty) ...[
                  IconButton(
                    tooltip: tr.restoreLayout,
                    icon: const Icon(Icons.center_focus_strong, size: 18),
                    onPressed: () {
                      setState(() {
                        graph.positions.clear();
                        camera.value = Matrix4.identity();
                      });
                      widget.save();
                    },
                  ),
                  IconButton(
                    tooltip: tr.clearLesson,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: widget.clear,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _turn(StudyTurn turn, Offset position, bool onPath) {
    final graph = widget.graph;
    final active = turn.id == graph.cursor;
    final solid = MediaQuery.highContrastOf(context);
    final fg = active ? Colors.white : ink;
    final secondary = active
        ? Colors.white
        : onPath
        ? actionColor
        : muted;
    const corners = BorderRadius.all(Radius.circular(17));
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 190);
    return Semantics(
      selected: active,
      button: true,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: corners,
          border: Border.all(
            color: solid
                ? ink
                : active
                ? const Color(0xffcfccff)
                : onPath
                ? actionColor.withValues(alpha: .55)
                : Colors.white.withValues(alpha: .67),
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: active
                ? const [Color(0xff7354df), Color(0xff4930ae)]
                : [paper, paper.withValues(alpha: solid ? 1 : .76)],
          ),
          boxShadow: solid
              ? null
              : [
                  BoxShadow(
                    color: (active ? const Color(0xff4d35c1) : brandInk)
                        .withValues(alpha: active ? .24 : .09),
                    blurRadius: active ? 20 : 12,
                    offset: Offset(0, active ? 8 : 4),
                  ),
                ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => widget.open(turn.id),
            borderRadius: corners,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 7, 9, 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        turn.parent == null
                            ? Icons.hub_outlined
                            : Icons.subdirectory_arrow_right_rounded,
                        size: 15,
                        color: secondary,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          [tr.turn(turn.id), ?turn.reply.agent].join(' · '),
                          style: TextStyle(
                            color: secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (turn.pinned)
                        Icon(
                          Icons.bookmark,
                          size: 14,
                          color: active ? fg : readingColor,
                        ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (d) {
                          final saved = graph.positions[turn.id];
                          final last = saved == null
                              ? position
                              : Offset(saved.$1, saved.$2);
                          final point = last + d.delta;
                          setState(
                            () => graph.positions[turn.id] = (
                              math.max(0, point.dx),
                              math.max(0, point.dy),
                            ),
                          );
                        },
                        onPanEnd: (_) => widget.save(),
                        child: Tooltip(
                          message: tr.moveCard,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.grab,
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: Icon(
                                Icons.drag_indicator,
                                size: 16,
                                color: secondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Text(
                        turn.question,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.32,
                          color: fg,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Connections extends CustomPainter {
  _Connections(this.positions, this.nodes, this.lineage);
  final Set<int> lineage;
  final Map<int, Offset> positions;
  final List<StudyTurn> nodes;
  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = gridDot.withValues(alpha: .62);
    final visible = canvas.getLocalClipBounds().intersect(Offset.zero & size);
    for (
      double x = (visible.left / 22).floor() * 22.0;
      x < visible.right;
      x += 22
    ) {
      for (
        double y = (visible.top / 22).floor() * 22.0;
        y < visible.bottom;
        y += 22
      ) {
        canvas.drawCircle(Offset(x, y), .8, dot);
      }
    }
    final p = Paint()
      ..color = graphLine
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.25;
    for (final node in nodes) {
      final a = positions[node.parent], b = positions[node.id]!;
      if (a == null) continue;
      final x = a.dx + _node.width,
          y = a.dy + _node.height / 2,
          end = b.dy + _node.height / 2,
          mid = (x + b.dx) / 2;
      final active = lineage.contains(node.id);
      p
        ..color = active ? actionColor : graphLine
        ..strokeWidth = active ? 2 : 1.25;
      final curve = Path()
        ..moveTo(x, y)
        ..cubicTo(mid, y, mid, end, b.dx, end);
      if (active) {
        canvas.drawPath(
          curve,
          Paint()
            ..color = actionColor.withValues(alpha: .13)
            ..strokeWidth = 8
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round,
        );
      }
      canvas.drawPath(curve, p);
      final port = Paint()..color = p.color;
      for (final point in [Offset(x, y), Offset(b.dx, end)]) {
        canvas.drawCircle(point, 4, port);
        canvas.drawCircle(point, 2, Paint()..color = paper);
      }
    }
  }

  @override
  bool shouldRepaint(_Connections old) =>
      !mapEquals(positions, old.positions) ||
      !setEquals(lineage, old.lineage) ||
      nodes.length != old.nodes.length ||
      nodes.indexed.any(
        (pair) =>
            pair.$2.parent != old.nodes[pair.$1].parent ||
            pair.$2.id != old.nodes[pair.$1].id,
      );
}
