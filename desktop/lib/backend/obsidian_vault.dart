import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

import 'study_vault.dart';

class VaultConflict implements Exception, StudyFileIssue {
  const VaultConflict([
    this.message = 'The vault changed. Reload before saving.',
    this.file,
  ]);
  final String message;
  @override
  final String? file;
  @override
  String toString() => message;
}

/// Obsidian's UTF-8 Markdown body and editable YAML properties.
class VaultNote {
  VaultNote(this.properties, this.body);
  final Map<String, dynamic> properties;
  final String body;

  factory VaultNote.parse(String text) {
    final opening = RegExp(r'^\uFEFF?---[ \t]*\r?\n').firstMatch(text);
    if (opening == null) return VaultNote({}, text);
    final close = RegExp(
      r'^---[ \t]*\r?$(?:\n)?',
      multiLine: true,
    ).firstMatch(text.substring(opening.end));
    if (close == null) {
      throw const FormatException('Unclosed Markdown properties');
    }
    final dynamic yaml;
    try {
      yaml = loadYaml(text.substring(opening.end, opening.end + close.start));
    } on YamlException {
      throw const FormatException('Invalid Markdown properties');
    }
    if (yaml != null && yaml is! Map) {
      throw const FormatException('Expected a Markdown property mapping');
    }
    return VaultNote(
      yaml == null
          ? {}
          : Map<String, dynamic>.from(jsonDecode(jsonEncode(yaml)) as Map),
      text.substring(opening.end + close.end),
    );
  }

  String encode() {
    if (properties.isEmpty) return body;
    final header = StringBuffer('---\n');
    for (final entry in properties.entries) {
      final key = RegExp(r'^[A-Za-z_][A-Za-z0-9_-]*$').hasMatch(entry.key)
          ? entry.key
          : jsonEncode(entry.key);
      header.writeln('$key: ${jsonEncode(entry.value)}');
    }
    return '$header---\n$body';
  }
}

/// Access is confined to this vault. Obsidian owns its configuration directory.
class VaultFiles {
  VaultFiles(Directory directory) : root = directory.absolute;
  final Directory root;
  static final _locks = <String, Future<void>>{};
  static final _zoneLock = Object();

  Future<void> initialize() async {
    final type = await FileSystemEntity.type(root.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      await root.create(recursive: true);
    }
    if (await FileSystemEntity.type(root.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException('The vault must be a directory');
    }
    for (final name in ['.obsidian', '.cicadax']) {
      final dir = Directory('${root.path}/$name');
      final type = await FileSystemEntity.type(dir.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        await dir.create();
      } else if (type != FileSystemEntityType.directory) {
        throw const FileSystemException(
          'Invalid vault configuration directory',
        );
      }
    }
  }

  List<String> _parts(String relative) {
    final parts = relative.split('/');
    if (Platform.isWindows &&
        parts.any(
          (part) =>
              part.contains(':') ||
              part.endsWith('.') ||
              part.endsWith(' ') ||
              {'.obsidian', '.git'}.contains(part.toLowerCase()) ||
              RegExp(
                r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
                caseSensitive: false,
              ).hasMatch(part),
        )) {
      throw const FormatException('Invalid Windows vault path');
    }
    if (relative.contains(RegExp(r'[\\\x00-\x1f]')) ||
        parts.any((p) => p.isEmpty || p == '.' || p == '..') ||
        parts.any((p) => p == '.obsidian' || p == '.git') ||
        RegExp(r'^[a-zA-Z]:').hasMatch(parts.first)) {
      throw const FormatException('Invalid vault path');
    }
    return parts;
  }

  Future<String> _target(String relative, {bool parents = false}) async {
    final parts = _parts(relative);
    var current = root.path;
    if (await FileSystemEntity.type(current, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException('The vault folder is unavailable');
    }
    for (var i = 0; i < parts.length; i++) {
      current = '$current${Platform.pathSeparator}${parts[i]}';
      final type = await FileSystemEntity.type(current, followLinks: false);
      if (type == FileSystemEntityType.link) {
        throw const FileSystemException(
          'Symbolic links cannot be used for vault storage',
        );
      }
      if (i < parts.length - 1) {
        if (type == FileSystemEntityType.notFound && parents) {
          await Directory(current).create();
        } else if (type != FileSystemEntityType.directory &&
            type != FileSystemEntityType.notFound) {
          throw const FileSystemException('Invalid vault directory');
        }
      }
    }
    return current;
  }

  Future<String?> readText(String relative) async {
    final file = File(await _target(relative));
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  Future<void> writeText(
    String relative,
    String text, {
    ({String? text})? expected,
  }) async {
    final file = File(await _target(relative, parents: true));
    final tmp = await file.parent.createTemp('.cicadax-write-');
    try {
      final staged = File('${tmp.path}/note');
      await staged.writeAsString(text, flush: true);
      // External editors do not hold our lock. Recheck after flushing the staging file.
      if (expected != null && await readText(relative) != expected.text) {
        throw VaultConflict('Learner note changed: $relative', relative);
      }
      await staged.rename(file.path);
    } finally {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    }
  }

  Future<List<String>> markdown([String subdir = '']) async {
    final folder = subdir.isEmpty ? root : Directory(await _target(subdir));
    if (await FileSystemEntity.type(folder.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return [];
    }
    final found = <String>[];
    Future<void> visit(Directory parent, String prefix) async {
      await for (final item in parent.list(followLinks: false)) {
        final name = item.uri.pathSegments.where((p) => p.isNotEmpty).last;
        if (name.startsWith('.') || item is Link) continue;
        final path = prefix.isEmpty ? name : '$prefix/$name';
        if (item is Directory) {
          await visit(item, path);
        } else if (item is File && name.toLowerCase().endsWith('.md')) {
          found.add(path);
        }
      }
    }

    await visit(folder, subdir);
    return found..sort();
  }

  Future<void> trash(String relative, {String? expected}) async {
    final file = File(await _target(relative));
    if (!await file.exists()) return;
    final dest = await _target(
      '.trash/CicadaX-${DateTime.now().microsecondsSinceEpoch}/$relative',
      parents: true,
    );
    if (expected != null && await readText(relative) != expected) {
      throw VaultConflict('Learner note changed: $relative', relative);
    }
    await file.rename(dest);
  }

  Future<T> locked<T>(Future<T> Function() work) async {
    final key = await root.resolveSymbolicLinks();
    if (Zone.current[_zoneLock] == key) return work();
    final previous = _locks[key];
    final turn = Completer<void>();
    _locks[key] = turn.future;
    try {
      if (previous != null) await previous;
      final file = File(await _target('.cicadax/vault.lock', parents: true));
      final handle = await file.open(mode: FileMode.append);
      try {
        await handle.lock(FileLock.blockingExclusive);
        return await runZoned(work, zoneValues: {_zoneLock: key});
      } finally {
        await handle.close();
      }
    } finally {
      turn.complete();
      if (identical(_locks[key], turn.future)) _locks.remove(key);
    }
  }

  Future<Uri> openUri(String relative) async {
    final file = File(await _target(relative));
    if (!await file.exists()) throw const FormatException('Unknown vault note');
    return Uri.parse('obsidian://open?path=${Uri.encodeComponent(file.path)}');
  }
}
