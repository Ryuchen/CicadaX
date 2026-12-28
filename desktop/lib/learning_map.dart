import 'language.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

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
                                    context.desk.graphLine,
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
                                        color: t.id == graph.cursor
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
                                                    final local =
                                                        locations[t.id]! +
                                                        d.delta /
                                                            camera.value
                                                                .getMaxScaleOnAxis();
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
  _Connections(this.positions, this.nodes, this.stroke);
  final Color stroke;
  final Map<int, Offset> positions;
  final List<StudyTurn> nodes;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = stroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final node in nodes) {
      final a = positions[node.parent], b = positions[node.id]!;
      if (a == null) continue;
      final x = a.dx + 192,
          y = a.dy + 41,
          end = b.dy + 41,
          mid = (x + b.dx) / 2;
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..cubicTo(mid, y, mid, end, b.dx, end),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_Connections old) => true;
}
