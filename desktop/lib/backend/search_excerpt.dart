import 'dart:math' as math;

/// Literal, case-insensitive terms. The query is never interpreted as a regex.
RegExp? searchTerms(String query) {
  final words =
      query
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toSet()
          .toList()
        ..sort((a, b) => b.length.compareTo(a.length));
  if (words.isEmpty) return null;
  return RegExp(
    words.map(RegExp.escape).join('|'),
    caseSensitive: false,
    unicode: true,
  );
}

/// Returns a bounded reading preview. Prefer the actual phrase, including when
/// it occurs late in a Markdown section. Full evidence is kept separately.
String searchExcerpt(String source, String query, RegExp? terms) {
  if (source.isEmpty) return '';
  const limit = 160;
  final phrase = query.trim();
  final exact = phrase.isEmpty
      ? null
      : RegExp(
          RegExp.escape(phrase),
          caseSensitive: false,
          unicode: true,
        ).firstMatch(source);
  final match = exact ?? terms?.firstMatch(source);
  final anchor = match?.start ?? 0;
  final lineStart = anchor == 0 ? 0 : source.lastIndexOf('\n', anchor - 1) + 1;
  final newline = match == null ? -1 : source.indexOf('\n', match.end);
  final lineEnd = newline < 0 ? source.length : newline;
  var start = math.max(lineStart, math.min(anchor - 30, lineEnd - limit));
  var end = math.min(start + limit, lineEnd);
  // Avoid splitting UTF-16 surrogate pairs at the edges of a preview.
  if (start > 0 && (source.codeUnitAt(start) & 0xfc00) == 0xdc00) start--;
  if (end < source.length && (source.codeUnitAt(end) & 0xfc00) == 0xdc00) end++;
  final preview = source
      .substring(start, end)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (preview.isEmpty) return '';
  return '${start > lineStart ? '…' : ''}$preview${end < lineEnd ? '…' : ''}';
}
