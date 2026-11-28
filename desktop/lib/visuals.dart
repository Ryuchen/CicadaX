import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

const ink = kIsWeb ? Color(0xff3a322c) : Color(0xff183838);
const ocean = kIsWeb ? Color(0xff374a43) : Color(0xff113f43);
const teal = kIsWeb ? Color(0xff365f54) : Color(0xff09645f);
const paper = kIsWeb ? Color(0xfffffaea) : Color(0xfffcfcf8);
const muted = kIsWeb ? Color(0xff655d50) : Color(0xff506763);
const line = kIsWeb ? Color(0xffcabda6) : Color(0xffd6e1da);
const frost = kIsWeb ? Color(0xfff6efd9) : Color(0xffedf4ee);

class WingMark extends StatelessWidget {
  const WingMark({
    super.key,
    this.size = 32,
    this.color = const Color(0xffbcead0),
  });
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _Wing(color));
}

class _Wing extends CustomPainter {
  _Wing(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 40, size.height / 40);
    final pen = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final mirrored in [false, true]) {
      canvas.save();
      if (mirrored) {
        canvas.translate(40, 0);
        canvas.scale(-1, 1);
      }
      canvas.drawPath(
        Path()
          ..moveTo(19, 13)
          ..quadraticBezierTo(12, 5, 3, 5)
          ..quadraticBezierTo(3, 22, 16, 28)
          ..lineTo(19, 13)
          ..close(),
        pen,
      );
      canvas.drawPath(
        Path()
          ..moveTo(4, 7)
          ..lineTo(16, 22)
          ..lineTo(18, 14),
        pen,
      );
      canvas.restore();
    }
    canvas.drawLine(
      const Offset(20, 11),
      const Offset(20, 33),
      pen..strokeWidth = 2.8,
    );
    canvas.drawCircle(const Offset(20, 10), 2.6, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Wing old) => old.color != color;
}

class FlowFigure extends StatelessWidget {
  const FlowFigure(this.labels, {super.key});
  final List<String> labels;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
    decoration: BoxDecoration(
      color: ocean,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        for (final (i, label) in labels.indexed) ...[
          if (i > 0)
            const ExcludeSemantics(
              child: Icon(
                Icons.chevron_right,
                size: 17,
                color: Color(0xff94c3b4),
              ),
            ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  [
                    Icons.layers_outlined,
                    Icons.tune,
                    Icons.fact_check_outlined,
                  ][i],
                  size: 22,
                  color: const Color(0xffbfe7d4),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

enum NoticeTone { information, success, error }

class DeskNotice extends StatelessWidget {
  const DeskNotice(
    this.message, {
    super.key,
    this.tone = NoticeTone.information,
  });
  final String message;
  final NoticeTone tone;
  @override
  Widget build(BuildContext context) {
    final (icon, foreground, background) = switch (tone) {
      NoticeTone.information => (Icons.info_outline, muted, frost),
      NoticeTone.success => (
        Icons.check_circle_outline,
        teal,
        const Color(0xffe6f3e9),
      ),
      NoticeTone.error => (
        Icons.error_outline,
        const Color(0xff873b29),
        const Color(0xffffeee6),
      ),
    };
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: foreground,
                    height: 1.4,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle heading(double size) => TextStyle(
  fontFamily: kIsWeb ? 'MiSans' : 'Georgia',
  fontSize: size,
  color: ink,
  height: 1.13,
  letterSpacing: -0.7,
);
TextStyle readingHeading(double size) =>
    heading(size)
        .copyWith(fontWeight: FontWeight.w600, letterSpacing: 0, height: 1.32);

const prose = TextStyle(fontSize: 16, height: 1.58, color: ink);
