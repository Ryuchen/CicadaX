import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Two independently traced outlines keep cards legible at any canvas zoom.
class PaperEdge extends ShapeBorder {
  const PaperEdge({this.color = const Color(0xff675748), this.width = 1.2});
  final Color color;
  final double width;
  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(width + 1);
  @override
  ShapeBorder scale(double t) => PaperEdge(color: color, width: width * t);
  Path outline(Rect r) {
    final x = r.left, y = r.top, w = r.width, h = r.height;
    return Path()
      ..moveTo(x + 4, y + 1.8)
      ..quadraticBezierTo(x + w * .48, y - .6, x + w - 4, y + 1)
      ..quadraticBezierTo(r.right, y + 1, r.right - 1, y + 5)
      ..lineTo(r.right - 1.8, r.bottom - 3)
      ..quadraticBezierTo(x + w * .65, r.bottom + 1, x + 3, r.bottom - 1)
      ..lineTo(x + 1, y + h * .55)
      ..lineTo(x + 2, y + 4)
      ..close();
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => outline(rect);
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      outline(rect.deflate(width));
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    canvas.drawPath(outline(rect.deflate(1)), pen);
    pen
      ..color = color.withValues(alpha: .45)
      ..strokeWidth = .65;
    canvas.drawPath(outline(rect.deflate(2.8)), pen);
  }
}

/// A repeating tile of deterministic fibres on ruled notebook paper.
void paintNotebook(Canvas c, Size s, Offset origin, double zoom) {
  final bounds = Offset.zero & s;
  c.drawRect(
    bounds,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xfffaf4df), Color(0xfff2e7cc), Color(0xffede0be)],
      ).createShader(bounds),
  );
  final spacing = math.max(14.0, 29 * zoom),
      rule = Paint()
        ..color = const Color(0x354f9295)
        ..strokeWidth = .9;
  for (double y = origin.dy % spacing; y < s.height; y += spacing) {
    c.drawLine(Offset(0, y), Offset(s.width, y + .4), rule);
  }
  final margin = Paint()
    ..color = const Color(0x559e4b3a)
    ..strokeWidth = 1.1;
  for (
    double x = (origin.dx + 47 * zoom) % (spacing * 26);
    x < s.width;
    x += spacing * 26
  ) {
    c.drawLine(Offset(x, 0), Offset(x - 1, s.height), margin);
    c.drawLine(Offset(x + 3, 0), Offset(x + 2, s.height), margin);
  }
  final fibre = Paint()
    ..color = const Color(0x22726346)
    ..strokeWidth = .8;
  for (double x = origin.dx % 57 - 57; x < s.width; x += 57) {
    for (double y = origin.dy % 43 - 43; y < s.height; y += 43) {
      final p = Offset(x + 8, y + 20);
      c.drawLine(p, p + const Offset(2.6, -.7), fibre);
      c.drawCircle(Offset(x + 39, y + 8), .68, fibre);
    }
  }
}
