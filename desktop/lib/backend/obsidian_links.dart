import 'package:markdown/markdown.dart' as md;

final _wikiPattern = RegExp(r'!?\[\[([^\[\]\r\n]+)\]\]');

/// The renderer and index use the same local-only reference format.
class ObsidianLinkSyntax extends md.InlineSyntax {
  ObsidianLinkSyntax() : super(_wikiPattern.pattern);

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final link = ObsidianLink.parse(match[1]!);
    if (link == null) return false;
    parser.addNode(
      md.Element.text('a', link.label)..attributes['href'] = link.href,
    );
    return true;
  }
}

class ObsidianLink {
  const ObsidianLink._(this.target, this.label);
  final String target, label;
  String get href => Uri(
    scheme: 'cicadax-wikilink',
    queryParameters: {'ref': target},
  ).toString();

  static ObsidianLink? parse(String content) {
    final pipe = content.indexOf('|');
    final target = (pipe == -1 ? content : content.substring(0, pipe)).trim();
    final alias = pipe == -1 ? '' : content.substring(pipe + 1).trim();
    if (target.isEmpty || target.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      return null;
    }
    return ObsidianLink._(target, alias.isEmpty ? target : alias);
  }

  static Uri? locate(Uri source, Uri reference) {
    if (source.scheme != 'cicadax-study' ||
        reference.scheme != 'cicadax-wikilink' ||
        reference.hasAuthority ||
        reference.hasFragment) {
      return null;
    }
    final target = reference.queryParameters['ref'];
    if (target == null || reference.path.isNotEmpty) return null;
    return Uri(
      scheme: 'cicadax-wikilink',
      queryParameters: {'from': source.toString(), 'target': target},
    );
  }
}

/// Native plain-text reading preserves formatting and exposes the same links.
Iterable<({int start, int end, String label, Uri target})> plainStudyLinks(
  String source,
  Uri note,
) sync* {
  final fencePattern = RegExp(r'^\s*(`{3,}|~{3,})');
  // Obsidian also supports inline Markdown links with encoded spaces or
  // angle-bracket destinations. The web reader delegates these to Markdown.
  const markdownLink = r'\[([^\[\]\r\n]+)\]\(<?([^<>\r\n()]+)>?\)';
  final tokens = RegExp('`+|${_wikiPattern.pattern}|$markdownLink');
  String? fence;
  var offset = 0;
  var inlineTicks = 0;
  for (final line in source.split('\n')) {
    final marker = fencePattern.firstMatch(line)?.group(1);
    if (marker != null && fence == null) {
      fence = marker;
      inlineTicks = 0;
    } else if (fence != null) {
      if (marker != null && marker.startsWith(fence) && line.trim() == marker) {
        fence = null;
      }
    } else {
      for (final match in tokens.allMatches(line)) {
        var escapes = 0;
        for (var i = match.start - 1; i >= 0 && line.codeUnitAt(i) == 92; i--) {
          escapes++;
        }
        if (escapes.isOdd) continue;
        if (match[0]!.startsWith('`')) {
          final ticks = match.end - match.start;
          if (inlineTicks == 0) {
            // An unmatched backtick is a literal, including at the end of a note.
            final closing = RegExp('(?<!`)`{$ticks}(?!`)');
            if (closing.hasMatch(source.substring(offset + match.end))) {
              inlineTicks = ticks;
            }
          } else if (inlineTicks == ticks) {
            inlineTicks = 0;
          }
          continue;
        }
        if (inlineTicks > 0) continue;
        final wiki = match[1];
        late String label;
        Uri? target;
        if (wiki != null) {
          final link = ObsidianLink.parse(wiki);
          if (link == null) continue;
          label = link.label;
          target = ObsidianLink.locate(note, Uri.parse(link.href));
        } else {
          if (match.start > 0 && line[match.start - 1] == '!') continue;
          label = match[2]!;
          final href = Uri.tryParse(match[3]!);
          if (href == null || href.hasScheme || href.hasAuthority) continue;
          target = note.resolveUri(href);
        }
        if (target != null) {
          yield (
            start: offset + match.start,
            end: offset + match.end,
            label: label,
            target: target,
          );
        }
      }
    }
    offset += line.length + 1;
  }
}
