import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../visuals.dart';

enum WindowSide { left, center, right }

class WindowLayout {
  Offset? position;
  Size? size;
  bool folded = false;
  void restore(Object? json) {
    if (json is! Map) return;
    if (json['position'] case [final num x, final num y]
        when x.isFinite && y.isFinite) {
      position = Offset(x.toDouble(), y.toDouble());
    }
    if (json['size'] case [final num w, final num h]
        when w.isFinite && h.isFinite && w > 0 && h > 0) {
      size = Size(w.toDouble(), h.toDouble());
    }
    folded = json['folded'] == true;
  }

  Map<String, Object> toJson() => {
    'folded': folded,
    if (position case final p?) 'position': [p.dx, p.dy],
    if (size case final s?) 'size': [s.width, s.height],
  };
}

class FloatingWindow extends StatefulWidget {
  const FloatingWindow({
    super.key,
    required this.title,
    required this.size,
    required this.viewport,
    required this.side,
    required this.raise,
    required this.close,
    required this.child,
    this.headerAction,
    this.maxWidth = double.infinity,
    required this.layout,
    required this.persist,
  });
  final String title;
  final Size size, viewport;
  final double maxWidth;
  final WindowSide side;
  final VoidCallback raise, close, persist;
  final WindowLayout layout;
  final Widget child;
  final Widget? headerAction;
  @override
  State<FloatingWindow> createState() => _FloatingWindowState();
}

class _FloatingWindowState extends State<FloatingWindow> {
  Offset pointer = Offset.zero;
  Rect start = Rect.zero;
  static const header = 52.0;
  void change(VoidCallback update) {
    setState(update);
    widget.persist();
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout, v = widget.viewport;
    final maxW = math.max(1.0, math.min(widget.maxWidth, v.width - 16)),
        maxH = math.max(header, v.height - 16);
    final minW = math.min(254.0, maxW), minH = math.min(285.0, maxH);
    final wanted = layout.size ?? widget.size;
    final size = Size(
      wanted.width.clamp(minW, maxW),
      wanted.height.clamp(minH, maxH),
    );
    final h = layout.folded ? header : size.height;
    final foldLabel = layout.folded ? tr.unfoldWindow : tr.foldWindow;
    Offset clamp(Offset p) => Offset(
      p.dx.clamp(8, math.max(8, v.width - size.width - 8)),
      p.dy.clamp(8, math.max(8, v.height - h - 8)),
    );
    Offset dock(WindowSide side) => clamp(
      Offset(
        switch (side) {
          WindowSide.left => 12,
          WindowSide.center => (v.width - size.width) / 2,
          WindowSide.right => v.width - size.width - 12,
        },
        switch (side) {
          WindowSide.left => 12,
          WindowSide.center => v.height - size.height - 12,
          WindowSide.right => 12,
        },
      ),
    );
    final pos = clamp(layout.position ?? dock(widget.side));
    void fold() => change(() {
      layout.position = pos;
      layout.folded = !layout.folded;
    });
    void resize(Size desired) {
      final newSize = Size(
        desired.width.clamp(minW, maxW),
        desired.height.clamp(minH, maxH),
      );
      change(() {
        layout.size = newSize;
        layout.position = Offset(
          pos.dx.clamp(8, math.max(8, v.width - newSize.width - 8)),
          pos.dy.clamp(8, math.max(8, v.height - newSize.height - 8)),
        );
      });
    }

    void begin(DragStartDetails d) {
      pointer = d.globalPosition;
      start = pos & size;
    }

    void drag(DragUpdateDetails d) => change(
      () => layout.position = clamp(start.topLeft + d.globalPosition - pointer),
    );
    Widget corner({required bool left, required bool top}) {
      final visible = !left && !top;
      return Positioned(
        left: left ? 1 : null,
        right: left ? null : 1,
        top: top ? 1 : null,
        bottom: top ? null : 1,
        width: visible ? 23 : 13,
        height: visible ? 23 : 13,
        child: MouseRegion(
          cursor: left == top
              ? SystemMouseCursors.resizeUpLeftDownRight
              : SystemMouseCursors.resizeUpRightDownLeft,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: begin,
            onPanUpdate: (d) {
              final delta = d.globalPosition - pointer;
              final w = (start.width + (left ? -delta.dx : delta.dx)).clamp(
                minW,
                math.max(
                  minW,
                  math.min(
                    maxW,
                    left ? start.right - 8 : v.width - 8 - start.left,
                  ),
                ),
              );
              final h = (start.height + (top ? -delta.dy : delta.dy)).clamp(
                minH,
                math.max(
                  minH,
                  top ? start.bottom - 8 : v.height - 8 - start.top,
                ),
              );
              change(() {
                layout.size = Size(w.toDouble(), h.toDouble());
                layout.position = Offset(
                  left ? start.right - w : start.left,
                  top ? start.bottom - h : start.top,
                );
              });
            },
            child: visible
                ? Tooltip(
                    message: tr.resizeWindow,
                    child: Icon(
                      Icons.signal_cellular_alt,
                      size: 19,
                      color: context.desk.muted,
                    ),
                  )
                : null,
          ),
        ),
      );
    }

    final shortcuts = <ShortcutActivator, VoidCallback>{
      for (final e in {
        LogicalKeyboardKey.arrowLeft: const Offset(-16, 0),
        LogicalKeyboardKey.arrowRight: const Offset(16, 0),
        LogicalKeyboardKey.arrowUp: const Offset(0, -16),
        LogicalKeyboardKey.arrowDown: const Offset(0, 16),
      }.entries) ...{
        SingleActivator(e.key): () =>
            change(() => layout.position = clamp(pos + e.value)),
        SingleActivator(e.key, shift: true): () =>
            resize(Size(size.width + e.value.dx, size.height + e.value.dy)),
      },
    };
    final tint = switch (widget.side) {
      WindowSide.left => context.desk.muted,
      WindowSide.right => context.desk.readingColor,
      WindowSide.center => context.desk.actionColor,
    };
    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: size.width,
      height: h,
      child: Listener(
        onPointerDown: (_) => widget.raise(),
        child: Material(
          shape: context.desk.deskFrame,
          color: context.desk.panel,
          clipBehavior: Clip.antiAlias,
          elevation: 4,
          shadowColor: const Color(0x38000000),
          surfaceTintColor: Colors.transparent,
          child: Stack(
            children: [
              Positioned(
                top: header,
                left: 2,
                right: 2,
                height: size.height - header - 2,
                child: Visibility(
                  visible: !layout.folded,
                  maintainState: true,
                  child: widget.child,
                ),
              ),
              Positioned(
                top: 1,
                left: 2,
                right: 2,
                height: header - 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.desk.panel,
                    border: Border(
                      bottom: BorderSide(color: context.desk.line),
                    ),
                  ),
                  child: Row(
                    children: [
                      CallbackShortcuts(
                        bindings: shortcuts,
                        child: GestureDetector(
                          onPanStart: begin,
                          onPanUpdate: drag,
                          child: PopupMenuButton<WindowSide>(
                            tooltip: tr.windowGrip,
                            icon: Icon(
                              Icons.drag_indicator,
                              size: 18,
                              color: tint,
                            ),
                            onSelected: (s) =>
                                change(() => layout.position = dock(s)),
                            itemBuilder: (_) => [
                              for (final s in WindowSide.values)
                                PopupMenuItem(
                                  height: 32,
                                  value: s,
                                  child: Text(switch (s) {
                                    WindowSide.left => tr.dockLeft,
                                    WindowSide.right => tr.dockRight,
                                    WindowSide.center => tr.dockCenter,
                                  }),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanStart: begin,
                            onPanUpdate: drag,
                            onDoubleTap: fold,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Tooltip(
                                message: widget.title,
                                excludeFromSemantics: true,
                                child: Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.desk.sectionTitle,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      ?widget.headerAction,
                      Tooltip(
                        message: foldLabel,
                        excludeFromSemantics: true,
                        child: IconButton(
                          onPressed: fold,
                          icon: Icon(
                            layout.folded ? Icons.expand_more : Icons.remove,
                            semanticLabel: foldLabel,
                            size: 18,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: tr.close,
                        onPressed: widget.close,
                        icon: const Icon(Icons.close, size: 17),
                      ),
                    ],
                  ),
                ),
              ),
              if (!layout.folded)
                for (final left in [false, true])
                  for (final top in [false, true]) corner(left: left, top: top),
            ],
          ),
        ),
      ),
    );
  }
}
