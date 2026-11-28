import 'package:material_ui/material_ui.dart';

const ink = Color(0xff183838);
const ocean = Color(0xff113f43);
const teal = Color(0xff09645f);
const paper = Color(0xfffcfcf8);
const muted = Color(0xff506763);
const line = Color(0xffd6e1da);
const frost = Color(0xffedf4ee);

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
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
    decoration: BoxDecoration(
      color: ocean,
      borderRadius: BorderRadius.circular(10),
    ),
    child: CustomPaint(
      painter: _Grid(),
      child: Row(
        children: [
          for (int i = 0; i < labels.length; i++) ...[
            if (i > 0)
              const Expanded(
                child: Row(
                  children: [
                    Expanded(child: Divider(color: Color(0xff80b5a9))),
                    Icon(
                      Icons.chevron_right,
                      size: 14,
                      color: Color(0xffa9d9ca),
                    ),
                  ],
                ),
              ),
            Expanded(
              flex: 3,
              child: Column(
                children: [
                  Container(
                    height: 40,
                    width: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xff83b7a9)),
                      borderRadius: BorderRadius.circular(8),
                      color: const Color(0xff1c5052),
                    ),
                    child: Icon(
                      [
                        Icons.layers_outlined,
                        Icons.tune,
                        Icons.fact_check_outlined,
                      ][i],
                      color: const Color(0xffd2f0d9),
                      size: 22,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _Grid extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xff326063);
    for (double x = 1; x < size.width; x += 12) {
      for (double y = 1; y < size.height; y += 12) {
        canvas.drawCircle(Offset(x, y), 0.65, p);
      }
    }
  }

  @override
  bool shouldRepaint(_Grid old) => false;
}

TextStyle heading(double size) => TextStyle(
  fontFamily: 'Georgia',
  fontSize: size,
  color: ink,
  height: 1.13,
  letterSpacing: -0.7,
);
const prose = TextStyle(fontSize: 16, height: 1.58, color: ink);
