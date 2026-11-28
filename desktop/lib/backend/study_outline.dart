import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'document_outline.dart';

abstract interface class StudyLibrary {
  Map<String, StudyOutline> get files;
  Future<void> refresh();
  Future<void> hydrate(StudyOutline doc);
}

/// Source line ranges refer to the original Markdown, including fenced blocks.
class StudyOutline {
  StudyOutline(this.path, this.library, this.revision, this.rows);
  final String path, library, revision;
  final List<Map<String, dynamic>> rows;
  List<String>? lines;

  String get root => rows.first['id'];
  String get fileRoot => studyFileRoot(library, path);
  int get startLine => rows.first['start'] as int;
  int get endLine => rows.last['end'] as int;

  /// A selected section keeps its original node IDs, anchors and source lines.
  Iterable<StudyOutline> sections(Set<String> titles) sync* {
    var section = <Map<String, dynamic>>[];
    for (final row in rows.skip(1)) {
      if (row['parent'] == root) {
        if (section.isNotEmpty) {
          yield StudyOutline(path, library, revision, section);
        }
        section = [];
        if (row['board'] == true && titles.contains(row['title'])) {
          section.add(Map.of(row)..remove('parent'));
        }
      } else if (section.isNotEmpty) {
        section.add(row);
      }
    }
    if (section.isNotEmpty) {
      yield StudyOutline(path, library, revision, section);
    }
  }

  Uri uri(String anchor) => Uri(
    scheme: 'cicadax-study',
    host: library,
    pathSegments: path.split('/'),
    fragment: anchor.isEmpty ? null : anchor,
  );
  final _bodies = <String, String>{};
  String? body(Map<String, dynamic> row) {
    final source = lines;
    if (source == null) return null;
    return _bodies.putIfAbsent(
      row['id'] as String,
      () => source
          .sublist(
            (row['start'] as int) - startLine,
            (row['end'] as int) - startLine,
          )
          .join('\n')
          .trim(),
    );
  }

  Map<String, dynamic> toJson() => {
    'path': path,
    'library': library,
    'revision': revision,
    'rows': rows,
  };
  factory StudyOutline.fromJson(Map<String, dynamic> json) => StudyOutline(
    json['path'],
    json['library'],
    json['revision'],
    (json['rows'] as List).cast<Map<String, dynamic>>(),
  );
}

String studyDigest(String text) => sha256.convert(utf8.encode(text)).toString();

String studyFileRoot(String library, String path) =>
    'personal/$library/${Uri.encodeComponent(path)}';

StudyOutline outlineStudy(String library, String path, String source) {
  final lines = const LineSplitter().convert(source);
  final root = studyFileRoot(library, path);
  final rows = <Map<String, dynamic>>[
    {
      'id': root,
      'title': path
          .split('/')
          .last
          .replaceFirst(RegExp(r'\.md$', caseSensitive: false), ''),
      'start': 0,
      'anchor': '',
      'board': true,
    },
  ];
  final headings = <(int, String)>[], items = <(int, String)>[];
  final anchors = <String>{}, occurrences = <String, int>{};
  final deepBranches = <String>{};
  final heading = RegExp(r'^ {0,3}(#{1,6})\s+(.+?)\s*#*\s*$');
  final bullet = RegExp(r'^(\s*)(?:[-*+]|\d+[.)])\s+(.+)$');
  final fences = RegExp(r'^\s*(`{3,}|~{3,})');
  String? fence, topic;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i], marker = fences.firstMatch(line)?[1];
    if (marker != null) {
      if (fence == null) {
        fence = marker;
      } else if (marker.startsWith(fence) && line.trim() == marker) {
        fence = null;
      }
      continue;
    }
    if (fence != null) continue;
    final h = heading.firstMatch(line), b = bullet.firstMatch(line);
    if (h == null && b == null) continue;
    late String parent, title;
    var anchor = '', level = 0;
    if (h != null) {
      level = h[1]!.length;
      title = h[2]!;
      final slug = title
          .toLowerCase()
          .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}_\- ]', unicode: true), '')
          .replaceAll(' ', '-');
      anchor = slug;
      for (var n = 1; !anchors.add(anchor); n++) {
        anchor = '$slug-$n';
      }
      items.clear();
      while (headings.isNotEmpty && headings.last.$1 >= level) {
        headings.removeLast();
      }
      parent = headings.lastOrNull?.$2 ?? root;
      if (level <= 2) topic = null;
      if (level == 1 &&
          rows.length == 1 &&
          headings.isEmpty &&
          lines.take(i).every((s) => s.trim().isEmpty)) {
        rows.first.addAll({'title': title, 'anchor': anchor});
        headings.add((level, root));
        continue;
      }
    } else {
      title = b![2]!;
      level = b[1]!.replaceAll('\t', '    ').length;
      while (items.isNotEmpty && items.last.$1 >= level) {
        items.removeLast();
      }
      parent = items.lastOrNull?.$2 ?? headings.lastOrNull?.$2 ?? root;
    }
    rows.last['end'] = i;
    final key = studyDigest(
      '$parent\n${h != null ? 'heading' : 'item'}\n$title',
    ).substring(0, 20);
    final occurrence = occurrences.update(key, (n) => n + 1, ifAbsent: () => 1);
    final id = '$root/$key-$occurrence';
    rows.add({
      'id': id,
      'parent': parent,
      'title': title,
      'start': i,
      'anchor': anchor,
    });
    if (h != null) {
      headings.add((level, id));
      if (level == 2) topic = id;
    } else {
      items.add((level, id));
      if (topic != null && items.length >= 3) deepBranches.add(topic);
    }
  }
  rows.last['end'] = lines.length;
  for (final row in rows) {
    if (deepBranches.contains(row['id'])) row['board'] = true;
    final body = lines
        .sublist(row['start'] as int, row['end'] as int)
        .join('\n');
    if (body.contains(']')) {
      final links = {
        for (final section in documentSections(path, body))
          ...section.links.keys,
      };
      if (links.isNotEmpty) row['links'] = links.toList();
    }
  }
  return StudyOutline(path, library, studyDigest(source), rows);
}
