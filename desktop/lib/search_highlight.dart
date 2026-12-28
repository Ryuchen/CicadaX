import 'package:material_ui/material_ui.dart';

/// Preserve the source's wording and case, including when selecting text.
TextSpan searchHighlight(
  String text,
  RegExp? terms,
  Color accent,
  TextStyle style,
) {
  if (terms == null) return TextSpan(text: text, style: style);
  final spans = <InlineSpan>[];
  var end = 0;
  for (final m in terms.allMatches(text)) {
    if (m.start > end) spans.add(TextSpan(text: text.substring(end, m.start)));
    spans.add(
      TextSpan(
        text: m[0],
        style: TextStyle(
          color: accent,
          backgroundColor: accent.withValues(alpha: .12),
          fontFamily: 'MiSans-Semibold',
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    end = m.end;
  }
  if (end < text.length) spans.add(TextSpan(text: text.substring(end)));
  return TextSpan(style: style, children: spans);
}
