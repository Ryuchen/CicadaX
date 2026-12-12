import 'dart:convert';

import 'package:markdown/markdown.dart' as md;

import 'obsidian_links.dart';

/// The index and the reader use the same parser, including duplicate headings.
class DocSection {
  DocSection(this.title, this.key, this.anchor, this.text, this.links);
  final String title, key, anchor, text;
  final Map<String, String> links;
  Map<String, Object> get outline => {
    'title': title,
    'key': key,
    'anchor': anchor,
    'links': links,
  };

  DocSection.fromOutline(Map<String, dynamic> row)
    : title = row['title'],
      key = row['key'],
      anchor = row['anchor'],
      text = '',
      links = Map<String, String>.from(row['links']);
}

List<DocSection> documentSections(
  String path,
  String text, {
  bool obsidian = false,
}) {
  final heading = RegExp(r'^ {0,3}#{1,6}\s+(.+?)\s*#*\s*$');
  final fences = RegExp(r'^ {0,3}(`{3,}|~{3,})');
  final markdown = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
    inlineSyntaxes: [if (obsidian) ObsidianLinkSyntax()],
  );
  // Definitions can occur in a different section from their reference.
  if (RegExp(r'^ {0,3}\[[^\]]+\]:', multiLine: true).hasMatch(text)) {
    markdown.parse(text);
  }
  final sections = <DocSection>[], lines = <String>[];
  final counts = <String, int>{}, anchors = <String>{};
  Map<String, String> relativeLinks(String body) {
    final result = <String, String>{};
    void visit(md.Node node) {
      if (node is! md.Element) return;
      final href = node.attributes['href'] ?? node.attributes['src'];
      if (href != null) {
        final u = Uri.tryParse(href);
        if (u != null &&
            !u.hasAuthority &&
            (!u.hasScheme || obsidian && u.scheme == 'cicadax-wikilink')) {
          result[href] = node.attributes['alt'] ?? node.textContent;
        }
      }
      for (final child in node.children ?? const <md.Node>[]) {
        visit(child);
      }
    }

    for (final node in markdown.parse(body)) {
      visit(node);
    }
    return result;
  }

  String? name, fence;
  void finish() {
    final body = lines.join('\n').trim();
    if (name == null && body.isEmpty) return;
    final title = name ?? path.split('/').last;
    final slug = markdown
        .parseInline(title)
        .map((n) => n.textContent)
        .join()
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}_\- ]', unicode: true), '')
        .replaceAll(' ', '-');
    var anchor = slug;
    for (int n = 1; !anchors.add(anchor); n++) {
      anchor = '$slug-$n';
    }
    final encoded = Uri.encodeComponent(title);
    // Preserve IDs of existing nonempty sections even when an empty heading precedes them.
    final key = body.isEmpty
        ? 'heading/$anchor'
        : '$encoded/${counts.update(title, (n) => n + 1, ifAbsent: () => 1)}';
    sections.add(DocSection(title, key, anchor, body, relativeLinks(body)));
    lines.clear();
  }

  for (final line in const LineSplitter().convert(text)) {
    final marker = fences.firstMatch(line)?.group(1);
    if (marker != null) {
      if (fence == null) {
        fence = marker;
      } else if (marker.startsWith(fence) && line.trim() == marker) {
        fence = null;
      }
    } else if (fence == null) {
      final match = heading.firstMatch(line);
      if (match != null) {
        finish();
        name = match[1];
        continue;
      }
    }
    lines.add(line);
  }
  finish();
  return sections.isEmpty
      ? [DocSection(path, 'heading', '', '', {})]
      : sections;
}
