import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'weekly_research.dart';
import 'workbench.dart';

/// Fetch tracked Markdown by blob revision. Keep the last readable copy offline.
abstract interface class DocumentSource {
  Map<String, RepositoryDoc> get files;
  Future<void> restore();
  Future<void> refresh();
  void close();
}

class RepositoryDocs implements DocumentSource {
  RepositoryDocs(Directory directory) : shelf = ResearchShelf(directory) {
    shelf.client.userAgent = 'CicadaX desktop';
  }

  final ResearchShelf shelf;
  bool closed = false;
  @override
  void close() {
    closed = true;
    shelf.close();
  }

  @override
  final files = <String, RepositoryDoc>{};
  static const repo = 'Ryuchen/CicadaX';
  static const cache = 'repository-docs.json';
  static bool valid(String path) =>
      path.startsWith('docs/') &&
      path.endsWith('.md') &&
      !path.split('/').any((s) => s == '..' || s.isEmpty);

  @override
  Future<void> restore() async {
    try {
      final json = jsonDecode(
        await File('${shelf.directory.path}/$cache').readAsString(),
      ) as Json;
      for (final e in json.entries) {
        if (valid(e.key)) {
          files[e.key] = RepositoryDoc(e.key, e.value['sha'], e.value['text']);
        }
      }
    } on FileSystemException {
      // First launch.
    } on FormatException {
      // Replace damaged cache with the GitHub copy.
    }
  }

  @override
  Future<void> refresh() async {
    final tree = jsonDecode(
      await shelf.readUrl(
        'https://api.github.com/repos/$repo/git/trees/main?recursive=1',
        8 << 20,
      ),
    ) as Json;
    if (tree['truncated'] != false) {
      throw const FormatException('Incomplete Git tree');
    }
    final paths = {
      for (final item in tree['tree'])
        if (item['type'] == 'blob' && valid(item['path']))
          item['path'] as String: item['sha'] as String,
    };
    if (paths.isEmpty) {
      throw const FormatException('Empty documentation catalog');
    }
    final changed = paths.entries
        .where((e) => files[e.key]?.sha != e.value)
        .toList();
    var failed = false;
    for (var i = 0; i < changed.length; i += 4) {
      if (closed) return;
      await Future.wait(
        changed.skip(i).take(4).map((e) async {
          try {
            final url = Uri.https(
              'raw.githubusercontent.com',
              '/$repo/main/${e.key}',
            );
            final source = await shelf.readUrl(url.toString(), 2 << 20);
            final bytes = utf8.encode(source);
            final blob = sha1.convert([
              ...ascii.encode('blob ${bytes.length}\x00'),
              ...bytes,
            ]).toString();
            if (blob != e.value) {
              throw const FormatException('Document changed during download');
            }
            files[e.key] = RepositoryDoc(e.key, e.value, source);
          } on Exception {
            failed = true;
          }
        }),
      );
    }
    if (closed) return;
    final removed = files.keys.any((p) => !paths.containsKey(p));
    files.removeWhere((p, _) => !paths.containsKey(p));
    if (changed.isNotEmpty || removed) {
      await shelf.cache(
        cache,
        jsonEncode({
          for (final d in files.values) d.path: {'sha': d.sha, 'text': d.text},
        }),
      );
    }
    if (failed) throw const HttpException('Some documents are unavailable');
  }
}

class RepositoryDoc {
  RepositoryDoc(this.path, this.sha, this.text);
  final String path, sha, text;
  String get url => Uri.https(
    'github.com',
    '/${RepositoryDocs.repo}/blob/main/$path',
  ).toString();
  late final List<Passage> sections = _sections();
  String get title => sections.first.title;

  List<Passage> _sections() {
    final headings = RegExp(r'^ {0,3}#{1,6}\s+(.+?)\s*#*\s*$');
    final fences = RegExp(r'^ {0,3}(`{3,}|~{3,})');
    String? fence;
    final parts = <Passage>[], body = <String>[];
    String? heading;
    void finish() {
      if (heading != null || body.any((line) => line.trim().isNotEmpty)) {
        parts.add(
          Passage(heading ?? path.split('/').last, body.join('\n').trim(), url),
        );
      }
      body.clear();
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
        final match = headings.firstMatch(line);
        if (match != null) {
          finish();
          heading = match.group(1);
          continue;
        }
      }
      body.add(line);
    }
    finish();
    return parts.isEmpty ? [Passage(path, '', url)] : parts;
  }
}
