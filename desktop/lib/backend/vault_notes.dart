import 'dart:convert';
import 'dart:io';

import 'obsidian_vault.dart';
import 'search_excerpt.dart';
import 'study_outline.dart';

class VaultNotes implements SearchableStudyLibrary {
  VaultNotes(this.vault);
  final VaultFiles vault;

  static const _managed = {'curriculum', 'library', 'research', 'learner'};
  static const _legacyLibrary = 'cicadax_legacy_library';
  static const _legacyPath = 'cicadax_legacy_path';
  static const _legacyRoot = 'cicadax_legacy_root';
  static const _legacyTitle = 'cicadax_legacy_title';
  static const _legacyAnchor = 'cicadax_legacy_anchor';
  static const _legacyLeadingHeading = 'cicadax_legacy_leading_heading';

  @override
  final files = <String, StudyOutline>{};
  final _byPath = <String, StudyOutline>{};
  final _notePaths = <String, String>{};
  Future<void>? _refreshing;

  @override
  Future<void> refresh() => _refreshing ??= _readIndex().whenComplete(() {
    _refreshing = null;
  });

  Future<void> _readIndex() async {
    final next = <String, StudyOutline>{}, byPath = <String, StudyOutline>{};
    final notePaths = <String, String>{};
    for (final path in await vault.markdown()) {
      final lower = path.toLowerCase();
      if (!_safeMarkdownPath(path) ||
          lower == 'cicadax home.md' ||
          _managed.contains(lower.split('/').first)) {
        continue;
      }
      final raw = await vault.readText(path);
      if (raw == null) continue;
      final digest = studyDigest(raw);
      final cached = _byPath[path];
      final doc = cached?.revision == digest
          ? cached!
          : _outline(path, raw, digest);
      if (next.containsKey(doc.root)) {
        throw const FormatException('Duplicate legacy note identity');
      }
      byPath[path] = next[doc.root] = doc;
      for (final row in doc.rows) {
        notePaths[row['id'] as String] = path;
      }
    }
    for (final (target, updated) in [
      (files, next),
      (_byPath, byPath),
      (_notePaths, notePaths),
    ]) {
      // Publish only after every note has been indexed.
      target
        ..clear()
        ..addAll(updated);
    }
  }

  static StudyOutline _outline(String path, String raw, String digest) {
    final note = _parse(raw);
    final legacyLibrary = note.properties[_legacyLibrary];
    final legacyPath = note.properties[_legacyPath];
    if (legacyLibrary is String &&
        RegExp(r'^[a-f0-9]{20}$').hasMatch(legacyLibrary) &&
        legacyPath is String &&
        _safeMarkdownPath(legacyPath)) {
      final original = studyFileRoot(legacyLibrary, legacyPath);
      final root = note.properties[_legacyRoot];
      final anchor = note.properties[_legacyAnchor];
      final title = note.properties[_legacyTitle];
      final section =
          root is String &&
              title is String &&
              anchor is String &&
              RegExp('^${RegExp.escape(original)}/[a-f0-9]{20}-[1-9][0-9]*\$')
                  .hasMatch(root)
          ? (id: root, title: title, anchor: anchor)
          : null;
      return outlineStudy(
        legacyLibrary,
        legacyPath,
        note.body,
        vaultPath: path,
        digest: digest,
        importedSection: section,
        leadingHeading: note.properties[_legacyLeadingHeading] != false,
      );
    }
    return outlineStudy(
      'obsidian',
      path,
      note.body,
      vaultPath: path,
      digest: digest,
    );
  }

  @override
  Future<void> hydrate(StudyOutline doc) async {
    final path = doc.vaultPath;
    final raw = path == null ? null : await vault.readText(path);
    if (raw == null || studyDigest(raw) != doc.revision) {
      throw const FormatException(
        'Study note changed. Refresh the vault index.',
      );
    }
    doc.lines = const LineSplitter().convert(_parse(raw).body);
  }

  @override
  Future<Map<String, String>> search(String board, String query) async {
    final term = query.trim();
    if (term.isEmpty || term.length > 512) return {};
    final doc = files[board];
    if (doc == null) return {};
    // Search the current file while keeping the serialized index lightweight.
    final raw = await vault.readText(doc.vaultPath!);
    if (raw == null || studyDigest(raw) != doc.revision) {
      throw const FormatException(
        'Study note changed. Refresh the vault index.',
      );
    }
    final lines = const LineSplitter().convert(_parse(raw).body);
    final terms = searchTerms(term), lower = term.toLowerCase();
    final matches = <String, String>{};
    for (final row in doc.rows) {
      final text = lines
          .sublist(row['start'] as int, row['end'] as int)
          .join('\n');
      if ((row['title'] as String).toLowerCase().contains(lower) ||
          text.toLowerCase().contains(lower)) {
        matches[row['id'] as String] = searchExcerpt(text, term, terms);
        if (matches.length == 30) break;
      }
    }
    return matches;
  }

  Future<String?> notePath(String nodeId) async {
    if (!nodeId.startsWith('personal/')) return null;
    await refresh();
    return _notePaths[nodeId];
  }

  /// Copy only material published by the old board filter. Progress is recorded
  /// per note so restarting an import preserves files already edited or deleted.
  Future<void> importLegacy(Directory source) async {
    final base = await source.resolveSymbolicLinks();
    final vaultRoot = await vault.root.resolveSymbolicLinks();
    if (base == vaultRoot ||
        base.startsWith('$vaultRoot/') ||
        vaultRoot.startsWith('$base/')) {
      throw const VaultConflict(
        'The original study folder must be outside the Obsidian vault.',
      );
    }
    final library = studyDigest(base).substring(0, 20);
    final journal = '.cicadax/notes/legacy-$library.json';
    await vault.locked(() async {
      final rawJournal = await vault.readText(journal);
      final progress = rawJournal == null
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(rawJournal) as Map);
      if (progress['complete'] == true) return;
      final recorded = Set<String>.from(progress['boards'] ?? const []);
      Future<void> record({bool complete = false}) => vault.writeText(
        journal,
        '${jsonEncode({'complete': complete, 'boards': recorded.toList()})}\n',
      );
      final rules = await _legacyRules(base);
      await for (final entry in Directory(
        base,
      ).list(recursive: true, followLinks: false)) {
        final relative = entry.path
            .substring(base.length + 1)
            .replaceAll(Platform.pathSeparator, '/');
        if (entry is! File ||
            !_safeMarkdownPath(relative) ||
            await entry.resolveSymbolicLinks() != entry.path) {
          continue;
        }
        final titles = rules[relative];
        if (titles?.isEmpty == true) continue;
        final source = await entry.readAsString();
        final note = _parse(source);
        final outline = outlineStudy(library, relative, source);
        final lines = const LineSplitter().convert(source);
        for (final board
            in titles == null ? [outline] : outline.sections(titles)) {
          if (recorded.contains(board.root)) continue;
          final full = board.root == outline.root;
          final content = full
              ? note.body
              : '${lines.sublist(board.startLine, board.endLine).join('\n')}\n';
          final properties = <String, dynamic>{
            if (full) ...note.properties,
            _legacyLibrary: library,
            _legacyPath: relative,
            _legacyRoot: board.root,
            _legacyTitle: board.rows.first['title'],
            _legacyAnchor: board.rows.first['anchor'],
            _legacyLeadingHeading: full && board.rows.first['anchor'] != '',
          };
          final filename = full
              ? relative
              : '${relative.substring(0, relative.length - 3)} - ${board.root.split('/').last}.md';
          final destination = 'Imported notes/$library/$filename';
          final existing = await vault.readText(destination);
          if (existing == null) {
            await vault.writeText(
              destination,
              VaultNote(properties, content).encode(),
            );
          } else if (VaultNote.parse(existing).properties[_legacyRoot] !=
              board.root) {
            throw const VaultConflict(
              'An imported note path is already occupied.',
            );
          }
          recorded.add(board.root);
          await record();
        }
      }
      await record(complete: true);
    });
    await refresh();
  }

  static Future<Map<String, Set<String>>> _legacyRules(String base) async {
    final config = File('$base/.cicadax-canvases.json');
    final type = await FileSystemEntity.type(config.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return {};
    if (type != FileSystemEntityType.file ||
        await config.resolveSymbolicLinks() != config.path) {
      throw const FormatException('Invalid legacy canvas filter');
    }
    final data =
        jsonDecode(await config.readAsString()) as Map<String, dynamic>;
    return {
      for (final entry in data.entries)
        entry.key: Set<String>.from(entry.value as List),
    };
  }

  static VaultNote _parse(String raw) {
    try {
      return VaultNote.parse(raw);
    } on FormatException {
      // A note may have unfinished properties while Obsidian is writing it.
      // Keep that text visible without preventing other notes from loading.
      return VaultNote({}, raw);
    } on JsonUnsupportedObjectError {
      return VaultNote({}, raw);
    }
  }

  static bool _safeMarkdownPath(String path) =>
      path.toLowerCase().endsWith('.md') &&
      !path.contains(RegExp(r'[\\\x00-\x1f\x7f]')) &&
      path.split('/').every((part) => part.isNotEmpty && !part.startsWith('.'));
}
