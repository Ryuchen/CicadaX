import 'dart:ui';

enum DeskPanel { history, agent, content, settings }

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

/// Owns the existing "windows" preference. An empty order means the user
/// deliberately closed all panels, while a missing order uses the defaults.
class DeskLayout {
  final _stack = <DeskPanel>[];
  Iterable<DeskPanel> get stack => _stack;
  final layouts = {for (final p in DeskPanel.values) p: WindowLayout()};
  bool pinsOnly = false;
  bool showHistory = false;

  void restore(Map state) {
    pinsOnly = state['historyNotebook'] == true;
    showHistory = state['historyTab'] == true;
    final frames = state['frames'];
    for (final panel in DeskPanel.values) {
      layouts[panel] = WindowLayout()
        ..restore(frames is Map ? frames[panel.name] : null);
    }
    _stack.clear();
    if (state['order'] case final List order) {
      for (final name in order) {
        final panel = DeskPanel.values.where((p) => p.name == name).firstOrNull;
        if (panel != null && !_stack.contains(panel)) _stack.add(panel);
      }
    } else {
      _stack.addAll([DeskPanel.history, DeskPanel.content]);
    }
  }

  Map<String, Object> toJson() => {
    'order': [for (final p in _stack) p.name],
    'historyTab': showHistory,
    'historyNotebook': pinsOnly,
    'frames': {for (final e in layouts.entries) e.key.name: e.value.toJson()},
  };

  bool raise(DeskPanel panel, {bool expand = false}) {
    final frame = layouts[panel]!;
    if (_stack.lastOrNull == panel && (!expand || !frame.folded)) return false;
    _stack.remove(panel);
    _stack.add(panel);
    if (expand) frame.folded = false;
    return true;
  }

  bool close(DeskPanel panel) => _stack.remove(panel);

  bool toggle(DeskPanel panel) =>
      _stack.lastOrNull == panel && !layouts[panel]!.folded
      ? close(panel)
      : raise(panel, expand: true);
}
