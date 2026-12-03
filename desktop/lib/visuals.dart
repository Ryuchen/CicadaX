import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

const brandInk = Color(0xff13251f), brandCeladon = Color(0xffa8dfc3);
const brandRice = Color(0xfff4f0e8), brandWisteria = Color(0xffb7a4ff);

// The Web desk and the native reader share brand colors across their themes.
const deskPage = Color(0xff07080d), deskRaised = Color(0xff252632);
const deskBlue = Color(0xff7db4ff), deskMint = brandCeladon;
const deskAmber = Color(0xffffb26b), deskDanger = Color(0xffff7d8c);
const deskAccentInk = Color(0xff0b0c12), deskLineStrong = Color(0x29ffffff);
const ink = kIsWeb ? brandRice : Color(0xff183838);
const ocean = kIsWeb ? Color(0xff0f0f10) : Color(0xff113f43);
const teal = kIsWeb ? brandWisteria : Color(0xff09645f);
const paper = kIsWeb ? Color(0xff13141c) : Color(0xfffcfcf8);
const muted = kIsWeb ? Color(0xffafadb0) : Color(0xff506763);
const line = kIsWeb ? Color(0x14ffffff) : Color(0xffd6e1da);
const frost = kIsWeb ? Color(0xff1a1b25) : Color(0xffedf4ee);
const deskFrame = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(20)),
  side: BorderSide(color: line),
);

class WingMark extends StatelessWidget {
  const WingMark({super.key, this.size = 32, this.color = brandCeladon});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/brand/cicada-mark.png',
    width: size,
    height: size,
    color: color,
    colorBlendMode: BlendMode.srcIn,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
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
                color: kIsWeb ? muted : Color(0xff94c3b4),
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
                  color: kIsWeb ? deskBlue : const Color(0xffbfe7d4),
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
        kIsWeb ? deskMint : teal,
        kIsWeb ? const Color(0xff19332c) : const Color(0xffe6f3e9),
      ),
      NoticeTone.error => (
        Icons.error_outline,
        kIsWeb ? deskDanger : const Color(0xff873b29),
        kIsWeb ? const Color(0xff35232d) : const Color(0xffffeee6),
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
  fontFamily: 'MiSans',
  fontSize: size,
  color: ink,
  height: 1.13,
  letterSpacing: -0.7,
);
TextStyle readingHeading(double size) =>
    heading(size)
        .copyWith(fontWeight: FontWeight.w600, letterSpacing: 0, height: 1.32);

const prose = TextStyle(fontSize: 16, height: 1.58, color: ink);
