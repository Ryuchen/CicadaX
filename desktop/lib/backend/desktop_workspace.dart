import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// The Apple host owns sandbox bookmarks. Other desktop runners use a
/// user-selected folder and keep only its path in application support.
class DesktopWorkspace {
  static const channel = MethodChannel('cicadax/workspace');

  static Future<String> storage() async {
    if (Platform.isMacOS) {
      final path = await channel.invokeMethod<String>('storage');
      if (path == null) throw PlatformException(code: 'storage');
      return path;
    }
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return directory.path;
  }

  static Future<String?> vault(
    String path, {
    required bool choose,
    required String message,
    required String prompt,
  }) async {
    if (Platform.isMacOS) {
      return channel.invokeMethod<String>(
        choose ? 'chooseVault' : 'vaultPath',
        choose ? {'message': message, 'prompt': prompt} : null,
      );
    }
    final saved = File('$path/vault-path');
    final previous = await saved.exists() ? await saved.readAsString() : null;
    final available =
        previous != null &&
        previous.isNotEmpty &&
        await FileSystemEntity.type(previous, followLinks: false) ==
            FileSystemEntityType.directory;
    if (!choose) return available ? previous : null;
    final selected = await getDirectoryPath(
      initialDirectory: available ? previous : null,
      confirmButtonText: prompt,
    );
    if (selected == null) return available ? previous : null;
    final root = await Directory(selected).resolveSymbolicLinks();
    await saved.writeAsString(root, flush: true);
    return root;
  }

  static Future<bool> openNote(Uri? uri) async {
    if (Platform.isMacOS) {
      return await channel.invokeMethod<bool>(
            'openObsidian',
            uri?.toString(),
          ) ??
          false;
    }
    if (uri == null || uri.scheme != 'obsidian' || uri.host != 'open') {
      return false;
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
