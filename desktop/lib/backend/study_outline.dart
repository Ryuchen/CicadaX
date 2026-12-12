import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'document_outline.dart';

abstract interface class StudyLibrary {
  Map<String, StudyOutline> get files;
  Future<void> refresh();
  Future<void> hydrate(StudyOutline doc);
}

abstract interface class SearchableStudyLibrary implements StudyLibrary {
  Future<Map<String, String>> search(String board, String query);
}

/// Source line ranges refer to the original Markdown, including fenced blocks.
class StudyOutline {
  StudyOutline(
    this.path,
    this.library,
    this.revision,
    this.rows, {
    this.vaultPath,
  });
  final String path, library, revision;
  final String? vaultPath;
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
          yield StudyOutline(
            path,
            library,
            revision,
            section,
            vaultPath: vaultPath,
          );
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
      yield StudyOutline(
        path,
        library,
        revision,
        section,
        vaultPath: vaultPath,
      );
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
    if (vaultPath != null) 'vaultPath': vaultPath,
  };
  factory StudyOutline.fromJson(Map<String, dynamic> json) => StudyOutline(
    json['path'],
    json['library'],
    json['revision'],
    (json['rows'] as List).cast<Map<String, dynamic>>(),
    vaultPath: json['vaultPath'] as String?,
  );
}

String studyDigest(String text) => sha256.convert(utf8.encode(text)).toString();

String studyFileRoot(String library, String path) =>
    'personal/$library/${Uri.encodeComponent(path)}';

StudyOutline outlineStudy(
  String library,
  String path,
  String source, {
  String? vaultPath,
  String? digest,
  bool leadingHeading = true,
  ({String id, String title, String anchor})? importedSection,
}) {
  final lines = const LineSplitter().convert(source);
  final fileRoot = studyFileRoot(library, path);
  final root = importedSection?.id ?? fileRoot;
  final rows = <Map<String, dynamic>>[
    {
      'id': root,
      'title':
          importedSection?.title ??
          path
              .split('/')
              .last
              .replaceFirst(RegExp(r'\.md$', caseSensitive: false), ''),
      'start': 0,
      'anchor': importedSection?.anchor ?? '',
      'board': true,
    },
  ];
  final headings = <(int, String)>[], items = <(int, String)>[];
  final anchors = <String>{}, occurrences = <String, int>{};
  final deepBranches = <String>{};
  final heading = RegExp(r'^ {0,3}(#{1,6})\s+(.+?)\s*#*\s*$');
  final bullet = RegExp(r'^(\s*)(?:[-*+]|\d+[.)])\s+(.+)$');
  final fences = RegExp(r'^\s*(`{3,}|~{3,})');
  final blockPattern = RegExp(r'(?:^|\s)\^([A-Za-z0-9-]+)\s*$');
  void noteBlock(String text) {
    if (blockPattern.firstMatch(text)?.group(1) case final id?) {
      final anchors =
          rows.last.putIfAbsent('blocks', () => <String>[]) as List<String>;
      anchors.add(id);
    }
  }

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
    if (h == null && b == null) {
      noteBlock(line);
      continue;
    }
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
      if ((leadingHeading && level == 1 || importedSection != null) &&
          rows.length == 1 &&
          headings.isEmpty &&
          lines.take(i).every((s) => s.trim().isEmpty)) {
        rows.first.addAll({
          'title': title,
          'anchor': importedSection?.anchor ?? anchor,
        });
        noteBlock(line);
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
    final id = '$fileRoot/$key-$occurrence';
    rows.add({
      'id': id,
      'parent': parent,
      'title': title,
      'start': i,
      'anchor': anchor,
    });
    noteBlock(line);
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
    if (deepBranches.contains(row['id']) && importedSection == null) {
      row['board'] = true;
    }
    final body = lines
        .sublist(row['start'] as int, row['end'] as int)
        .join('\n');
    if (body.contains(']')) {
      final links = {
        for (final section in documentSections(
          path,
          body,
          obsidian: vaultPath != null,
        ))
          ...section.links.keys,
      };
      if (links.isNotEmpty) row['links'] = links.toList();
    }
  }
  return StudyOutline(
    path,
    library,
    digest ?? studyDigest(source),
    rows,
    vaultPath: vaultPath,
  );
}

/// Resolve links against visible note outlines so hidden and ambiguous paths
/// never turn into file-system reads.
class StudyWikiLinks {
  StudyWikiLinks(Iterable<StudyOutline> notes, {this.managedTarget}) {
    for (final doc in notes) {
      if (doc.vaultPath case final path?) {
        (_vaultPaths[path] ??= []).add(doc);
        final paths = _libraries.putIfAbsent(doc.library, () => {});
        (paths[doc.path] ??= []).add(doc);
      }
    }
  }

  final String? Function(String path, String heading)? managedTarget;
  final _vaultPaths = <String, List<StudyOutline>>{};
  final _libraries = <String, Map<String, List<StudyOutline>>>{};

  String? resolve(Uri source, String target) {
    if (source.scheme != 'cicadax-study') return null;
    final current = _libraries[source.host]?[source.pathSegments.join('/')];
    if (current == null) return null;
    final split = target.indexOf('#');
    final file = (split < 0 ? target : target.substring(0, split)).trim();
    final heading = split < 0 ? '' : target.substring(split + 1).trim();
    final name = file.isEmpty ? '' : _markdownName(file);
    if (name == null) return null;
    final linked = name.isEmpty ? current : _find(current, name);
    if (linked == null) {
      if (!name.contains('/')) return null;
      final relative = name.startsWith('./') || name.startsWith('../');
      final path = _relative(relative ? current.first.vaultPath! : '', name);
      return path == null ? null : managedTarget?.call(path, heading);
    }
    if (heading.isEmpty) return linked.length == 1 ? linked.single.root : null;
    final rows = linked.expand((doc) => doc.rows);
    if (heading.startsWith('^')) {
      return _single(
        rows.where(
          (row) =>
              (row['blocks'] as List? ?? []).contains(heading.substring(1)),
        ),
      );
    }
    // Literal headings take priority over generated anchors. Duplicate titles
    // only resolve when an explicit generated anchor is unambiguous.
    final titles = rows.where(
      (row) =>
          (row['anchor'] as String).isNotEmpty &&
          (row['title'] as String).toLowerCase() == heading.toLowerCase(),
    );
    if (titles.isNotEmpty) return _single(titles);
    return _single(rows.where((row) => row['anchor'] == heading.toLowerCase()));
  }

  static String? _markdownName(String file) {
    if (file.contains(RegExp(r'[:\\\x00-\x1f\x7f]'))) return null;
    return file.toLowerCase().endsWith('.md') ? file : '$file.md';
  }

  List<StudyOutline>? _find(List<StudyOutline> current, String name) {
    final first = current.first;
    final absolute = name.startsWith('/');
    final explicitRelative = name.startsWith('./') || name.startsWith('../');
    // Imported notes also know the historical paths referenced by their text.
    final sameLibrary = _libraries[first.library]!;
    final original = _relative(first.path, name);
    final actual = _relative(first.vaultPath!, name);
    if (explicitRelative) {
      return sameLibrary[original] ?? _vaultPaths[actual];
    }
    final rooted = _relative('', name);
    if (absolute) return _vaultPaths[rooted];
    if (name.contains('/')) {
      return sameLibrary[rooted] ??
          _vaultPaths[rooted] ??
          sameLibrary[original] ??
          _vaultPaths[actual];
    }
    final nearby = sameLibrary[original] ?? _vaultPaths[actual];
    if (nearby != null) return nearby;
    final matches = {
      for (final group in _vaultPaths.entries)
        if (group.key.split('/').last.toLowerCase() == name.toLowerCase())
          group.key: group.value,
    };
    final historical = sameLibrary.entries.where(
      (entry) => entry.key.split('/').last.toLowerCase() == name.toLowerCase(),
    );
    for (final group in historical) {
      for (final doc in group.value) {
        matches[doc.vaultPath!] = group.value;
      }
    }
    return matches.values.toSet().length == 1 ? matches.values.first : null;
  }

  static String? _single(Iterable<Map<String, dynamic>> rows) {
    final ids = rows.map((row) => row['id'] as String).toSet();
    return ids.length == 1 ? ids.single : null;
  }

  static String? _relative(String from, String to) {
    final parts = from.isEmpty || to.startsWith('/')
        ? <String>[]
        : (from.split('/')..removeLast());
    for (final part in to.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isEmpty) return null;
        parts.removeLast();
      } else {
        if (part.startsWith('.')) return null;
        parts.add(part);
      }
    }
    return parts.join('/');
  }
}
