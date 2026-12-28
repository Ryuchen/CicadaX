import 'language.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show mapEquals, setEquals;

import 'backend/workbench.dart';
import 'visuals.dart';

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
      final y = firstChild ? parent!.dy : 24.0 + nextLane++ * 110;
      locations[t.id] = Offset(parent == null ? 24 : parent.dx + 224, y);
    }
    for (final node in nodes) {
      final saved = graph.positions[node.id];
      if (saved != null) locations[node.id] = Offset(saved.$1, saved.$2);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.lesson.title, style: context.desk.itemTitle),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () => widget.open(null),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(tr.newThread),
                  ),
                  if (nodes.isNotEmpty || focused)
                    FilterChip(
                      label: Text(tr.currentPath),
                      selected: focused,
                      onSelected: graph.cursor == null
                          ? null
                          : (v) => setState(() {
                              focused = v;
                              camera.value = Matrix4.identity();
                            }),
                    ),
                  if (graph.turns.isNotEmpty)
                    deskIconButton(
                      tooltip: tr.restoreLayout,
                      icon: const Icon(Icons.center_focus_strong, size: 17),
                      onPressed: () {
                        setState(() {
                          graph.positions.clear();
                          camera.value = Matrix4.identity();
                        });
                        widget.save();
                      },
                    ),
                  if (graph.turns.isNotEmpty)
                    deskIconButton(
                      tooltip: tr.clearLesson,
                      icon: const Icon(Icons.delete_outline, size: 17),
                      onPressed: widget.clear,
                    ),
                ],
              ),
            ],
          ),
        ),
        Divider(height: 1, color: context.desk.line),
        Expanded(
          child: nodes.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(tr.emptyMap, style: context.desk.prose),
                  ),
                )
              : LayoutBuilder(
                  builder: (ctx, box) {
                    final w = math.max(
                      box.maxWidth,
                      locations.values.map((p) => p.dx).reduce(math.max) + 218,
                    );
                    final h = math.max(
                      box.maxHeight,
                      locations.values.map((p) => p.dy).reduce(math.max) + 110,
                    );
                    return ClipRect(
                      child: InteractiveViewer(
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
                                    context.desk,
                                  ),
                                ),
                              ),
                              for (final t in nodes)
                                Positioned(
                                  left: locations[t.id]!.dx,
                                  top: locations[t.id]!.dy,
                                  width: 192,
                                  height: 82,
                                  child: Material(
                                    color: t.id == graph.cursor
                                        ? context.desk.selectedSurface
                                        : context.desk.frost,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: BorderSide(
                                        color: lineage.contains(t.id)
                                            ? context.desk.actionColor
                                            : context.desk.line,
                                      ),
                                    ),
                                    child: InkWell(
                                      onTap: () => widget.open(t.id),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    [
                                                      tr.turn(t.id),
                                                      ?t.reply.agent,
                                                    ].join(' · '),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: context.desk.caption,
                                                  ),
                                                ),
                                                GestureDetector(
                                                  behavior:
                                                      HitTestBehavior.opaque,
                                                  onPanUpdate: (d) {
                                                    final saved =
                                                        graph.positions[t.id];
                                                    final last = saved == null
                                                        ? locations[t.id]!
                                                        : Offset(
                                                            saved.$1,
                                                            saved.$2,
                                                          );
                                                    final local =
                                                        last + d.delta;
                                                    setState(
                                                      () =>
                                                          graph.positions[t
                                                              .id] = (
                                                            math.max(
                                                              0,
                                                              local.dx,
                                                            ),
                                                            math.max(
                                                              0,
                                                              local.dy,
                                                            ),
                                                          ),
                                                    );
                                                  },
                                                  onPanEnd: (_) =>
                                                      widget.save(),
                                                  child: Tooltip(
                                                    message: tr.moveCard,
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 4,
                                                          ),
                                                      child: Icon(
                                                        Icons.drag_indicator,
                                                        size: 16,
                                                        color:
                                                            context.desk.muted,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                if (t.pinned)
                                                  Icon(
                                                    Icons.bookmark,
                                                    size: 13,
                                                    color: t.id == graph.cursor
                                                        ? context
                                                              .desk
                                                              .actionColor
                                                        : context
                                                              .desk
                                                              .readingColor,
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Flexible(
                                              child: Text(
                                                t.question,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: context.desk.itemTitle,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _Connections extends CustomPainter {
  _Connections(this.positions, this.nodes, this.lineage, this.colors);
  final DeskColors colors;
  final Set<int> lineage;
  final Map<int, Offset> positions;
  final List<StudyTurn> nodes;
  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = colors.gridDot.withValues(alpha: .62);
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
      ..color = colors.graphLine
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.25;
    for (final node in nodes) {
      final a = positions[node.parent], b = positions[node.id]!;
      if (a == null) continue;
      final x = a.dx + 192,
          y = a.dy + 41,
          end = b.dy + 41,
          mid = (x + b.dx) / 2;
      final active = lineage.contains(node.id);
      p
        ..color = active ? colors.actionColor : colors.graphLine
        ..strokeWidth = active ? 2 : 1.25;
      final curve = Path()
        ..moveTo(x, y)
        ..cubicTo(mid, y, mid, end, b.dx, end);
      if (active) {
        canvas.drawPath(
          curve,
          Paint()
            ..color = colors.actionColor.withValues(alpha: .13)
            ..strokeWidth = 8
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round,
        );
      }
      canvas.drawPath(curve, p);
      final port = Paint()..color = p.color;
      for (final point in [Offset(x, y), Offset(b.dx, end)]) {
        canvas.drawCircle(point, 4, port);
        canvas.drawCircle(point, 2, Paint()..color = colors.paper);
      }
    }
  }

  @override
  bool shouldRepaint(_Connections old) =>
      colors != old.colors ||
      !mapEquals(positions, old.positions) ||
      !setEquals(lineage, old.lineage) ||
      nodes.length != old.nodes.length ||
      nodes.indexed.any(
        (pair) =>
            pair.$2.parent != old.nodes[pair.$1].parent ||
            pair.$2.id != old.nodes[pair.$1].id,
      );
}
