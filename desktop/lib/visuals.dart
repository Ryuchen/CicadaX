import 'package:material_ui/material_ui.dart';

const brandInk = Color(0xff103b33);
const brandCeladon = Color(0xffabebce);

Widget deskIconButton({
  required String tooltip,
  required Widget icon,
  required VoidCallback? onPressed,
  ButtonStyle? style,
  bool? isSelected,
  BoxConstraints? constraints,
  EdgeInsetsGeometry? padding,
  bool filled = false,
}) {
  final button = filled ? IconButton.filled : IconButton.new;
  return button(
    tooltip: tooltip,
    icon: icon,
    onPressed: onPressed,
    style: style,
    isSelected: isSelected,
    constraints: constraints,
    padding: padding,
  );
}

extension DeskContext on BuildContext {
  DeskColors get desk => Theme.brightnessOf(this) == Brightness.dark
      ? DeskColors.dark
      : DeskColors.light;
}

class DeskColors {
  const DeskColors._(this.isDark);
  static const light = DeskColors._(false);
  static const dark = DeskColors._(true);
  final bool isDark;

  Color get hover => isDark ? const Color(0xff2c2d34) : const Color(0xffeeeff2);
  Color get focus => isDark ? const Color(0xffa7acff) : const Color(0xff5054bd);
  Color get fieldLine =>
      isDark ? const Color(0xff868996) : const Color(0xff808490);
  Color get disabledText =>
      isDark ? const Color(0xffb0b2be) : const Color(0xff5b606d);
  Color get disabledBg =>
      isDark ? const Color(0xff303137) : const Color(0xffedeef2);
  Color get primaryHover =>
      isDark ? const Color(0xff6064cd) : const Color(0xff454aae);
  Color get primaryDown =>
      isDark ? const Color(0xff4b50ba) : const Color(0xff393e9c);
  Color get infoInk =>
      isDark ? const Color(0xff98c5ff) : const Color(0xff24559f);
  Color get infoSurface =>
      isDark ? const Color(0xff1e324e) : const Color(0xffecf4ff);
  Color get successInk =>
      isDark ? const Color(0xff7ed9b5) : const Color(0xff12694e);
  Color get successSurface =>
      isDark ? const Color(0xff17362d) : const Color(0xffeaf7f0);
  Color get sidebar =>
      isDark ? const Color(0xff121316) : const Color(0xfff8f9fb);
  Color get paper => isDark ? const Color(0xff18191c) : Colors.white;
  Color get panel => isDark ? const Color(0xff25262b) : Colors.white;
  Color get canvasSurface =>
      isDark ? const Color(0xff18191c) : const Color(0xfff8f9fb);
  Color get frost => isDark ? const Color(0xff222328) : const Color(0xfff5f6f8);
  Color get raisedSurface =>
      isDark ? const Color(0xff303137) : const Color(0xffe7e8ee);
  Color get tab => isDark ? const Color(0xff36373e) : Colors.white;
  Color get ink => isDark ? const Color(0xffe9e9ed) : const Color(0xff202128);
  Color get secondary =>
      isDark ? const Color(0xffc7c8d0) : const Color(0xff474b55);
  Color get muted => isDark ? const Color(0xffa0a2ae) : const Color(0xff646874);
  Color get line => isDark ? const Color(0xff303137) : const Color(0xffe5e7eb);
  Color get controlOutline =>
      isDark ? const Color(0xff41434b) : const Color(0xffd4d7de);
  Color get graphLine =>
      isDark ? const Color(0xff878c99) : const Color(0xff7c8190);
  Color get gridDot =>
      isDark ? const Color(0xff33343a) : const Color(0xffd9dce3);
  Color get primary =>
      isDark ? const Color(0xff5e62cc) : const Color(0xff5054bd);
  Color get actionColor =>
      isDark ? const Color(0xffb7baff) : const Color(0xff494db1);
  Color get selectedSurface =>
      isDark ? const Color(0xff303457) : const Color(0xffecedff);
  Color get readingColor =>
      isDark ? const Color(0xff92dabe) : const Color(0xff19644f);
  Color get evidenceSurface =>
      isDark ? const Color(0xff1e332e) : const Color(0xffeff8f4);
  Color get errorInk =>
      isDark ? const Color(0xffff99a3) : const Color(0xffa9253b);
  Color get errorSurface =>
      isDark ? const Color(0xff43272c) : const Color(0xfffff0f2);
  Color get diagramSurface =>
      isDark ? const Color(0xff222328) : const Color(0xfff5f6f8);

  RoundedRectangleBorder get deskFrame => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(10),
    side: BorderSide(color: line),
  );

  TextStyle _type(double size, double height, FontWeight weight, Color color) =>
      TextStyle(
        fontFamily: switch (weight) {
          FontWeight.w600 => 'MiSans-Semibold',
          FontWeight.w500 => 'MiSans-Medium',
          _ => 'MiSans',
        },
        fontSize: size,
        height: height / size,
        fontWeight: weight,
        color: color,
      );
  TextStyle get pageTitle => _type(18, 26, FontWeight.w600, ink);
  TextStyle get sectionTitle => _type(16, 24, FontWeight.w600, ink);
  TextStyle get itemTitle => _type(14, 22, FontWeight.w500, ink);
  TextStyle get prose => _type(14, 22, FontWeight.w400, ink);
  TextStyle get label => _type(13, 20, FontWeight.w500, secondary);
  TextStyle get value => _type(13, 20, FontWeight.w400, ink);
  TextStyle get code => value.copyWith(
    fontFamily: 'monospace',
    fontFamilyFallback: const ['MiSans'],
  );
  TextStyle get help => _type(13, 20, FontWeight.w400, muted);
  TextStyle get caption => _type(12, 18, FontWeight.w400, muted);

  ColorScheme get scheme => ColorScheme(
    brightness: isDark ? Brightness.dark : Brightness.light,
    primary: primary,
    onPrimary: Colors.white,
    primaryContainer: selectedSurface,
    onPrimaryContainer: actionColor,
    secondary: readingColor,
    onSecondary: paper,
    secondaryContainer: raisedSurface,
    onSecondaryContainer: ink,
    tertiary: readingColor,
    onTertiary: paper,
    tertiaryContainer: evidenceSurface,
    onTertiaryContainer: readingColor,
    error: errorInk,
    onError: paper,
    errorContainer: errorSurface,
    onErrorContainer: errorInk,
    surface: paper,
    onSurface: ink,
    onSurfaceVariant: secondary,
    surfaceContainerLowest: canvasSurface,
    surfaceContainerLow: paper,
    surfaceContainer: frost,
    surfaceContainerHigh: panel,
    surfaceContainerHighest: raisedSurface,
    outline: controlOutline,
    outlineVariant: line,
    inverseSurface: ink,
    onInverseSurface: paper,
    inversePrimary: (isDark ? light : dark).actionColor,
    surfaceTint: Colors.transparent,
  );
}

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
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    decoration: BoxDecoration(
      color: context.desk.diagramSurface,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        for (final (i, label) in labels.indexed) ...[
          if (i > 0)
            ExcludeSemantics(
              child: Icon(
                Icons.chevron_right,
                size: 17,
                color: context.desk.muted,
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
                  size: 18,
                  color: context.desk.readingColor,
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: context.desk.label,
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
      NoticeTone.information => (
        Icons.info_outline,
        context.desk.infoInk,
        context.desk.infoSurface,
      ),
      NoticeTone.success => (
        Icons.check_circle_outline,
        context.desk.successInk,
        context.desk.successSurface,
      ),
      NoticeTone.error => (
        Icons.error_outline,
        context.desk.errorInk,
        context.desk.errorSurface,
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 16, color: foreground),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: context.desk.help.copyWith(color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
