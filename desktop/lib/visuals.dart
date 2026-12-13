import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

const brandInk = Color(0xff13251f), brandCeladon = Color(0xffa8dfc3);
const brandRice = Color(0xfff8f9fc), brandWisteria = Color(0xffb7a4ff);

// The Web canvas is pine ink. The native reader uses a cool, near-white page.
const canvasSurface = kIsWeb ? brandInk : brandRice;
const paper = kIsWeb ? Color(0xff1c3028) : brandRice;
const frost = kIsWeb ? Color(0xff263c32) : Color(0xffe9eef6);
const raisedSurface = kIsWeb ? Color(0xff31483d) : Color(0xffdce5f1);
const diagramSurface = Color(0xff0f2019);
const ink = kIsWeb ? brandRice : brandInk;
const mutedOnPine = Color(0xffbacabd), mutedOnRice = Color(0xff4d5a70);
const muted = kIsWeb ? mutedOnPine : mutedOnRice;
const line = kIsWeb ? Color(0xff394f43) : Color(0xffd3dce8);
const gridDot = kIsWeb ? Color(0xff304639) : Color(0xff97a8c0);
const graphLine = kIsWeb ? Color(0xff597364) : Color(0xff73829b);
const controlOutline = kIsWeb ? Color(0xff7e9989) : Color(0xff73829b);

// Pastel accents take a deeper tone when used as text on a light surface.
const wisteriaOnRice = Color(0xff5743c5);
const actionColor = kIsWeb ? brandWisteria : wisteriaOnRice;
const readingColor = kIsWeb ? brandCeladon : Color(0xff176957);
const selectedOnPine = Color(0xff383743);
const selectedSurface = kIsWeb ? selectedOnPine : Color(0xffe8e5ff);
const evidenceSurface = kIsWeb ? Color(0xff284535) : Color(0xffdcf6ef);
const errorInk = kIsWeb ? Color(0xfff1ab9f) : Color(0xff893e34);
const errorSurface = kIsWeb ? Color(0xff442c29) : Color(0xfffae4dc);

const workbenchColors = ColorScheme(
  brightness: kIsWeb ? Brightness.dark : Brightness.light,
  primary: actionColor,
  onPrimary: kIsWeb ? brandInk : brandRice,
  primaryContainer: selectedSurface,
  onPrimaryContainer: actionColor,
  secondary: readingColor,
  onSecondary: kIsWeb ? brandInk : brandRice,
  secondaryContainer: selectedSurface,
  onSecondaryContainer: actionColor,
  tertiary: readingColor,
  onTertiary: kIsWeb ? brandInk : brandRice,
  tertiaryContainer: evidenceSurface,
  onTertiaryContainer: readingColor,
  error: errorInk,
  onError: kIsWeb ? brandInk : brandRice,
  errorContainer: errorSurface,
  onErrorContainer: errorInk,
  surface: paper,
  onSurface: ink,
  onSurfaceVariant: muted,
  surfaceContainerLowest: canvasSurface,
  surfaceContainerLow: paper,
  surfaceContainer: frost,
  surfaceContainerHigh: raisedSurface,
  surfaceContainerHighest: raisedSurface,
  outline: controlOutline,
  outlineVariant: line,
  inverseSurface: ink,
  onInverseSurface: canvasSurface,
  inversePrimary: kIsWeb ? wisteriaOnRice : brandWisteria,
  surfaceTint: Colors.transparent,
);
const deskFrame = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(18)),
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
      color: diagramSurface,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        for (final (i, label) in labels.indexed) ...[
          if (i > 0)
            const ExcludeSemantics(
              child: Icon(Icons.chevron_right, size: 17, color: mutedOnPine),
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
                  color: brandCeladon,
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: brandRice,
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
        readingColor,
        evidenceSurface,
      ),
      NoticeTone.error => (Icons.error_outline, errorInk, errorSurface),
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
