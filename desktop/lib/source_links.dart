import 'dart:io';

import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'browser/platform_stub.dart'
    if (dart.library.js_interop) 'browser/platform.dart'
    as browser;
import 'language.dart';
import 'browser/document_navigation.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openStudySource(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (kIsWeb &&
      uri != null &&
      DocumentNavigation.openSavedSource(context, uri)) {
    return;
  }
  if (uri?.scheme == 'cicadax-study' &&
      DocumentNavigation.follow(context, uri!)) {
    return;
  }
  bool opened;
  try {
    opened = kIsWeb
        ? browser.openSource(url)
        : !Platform.isMacOS
        ? uri != null &&
              uri.scheme == 'https' &&
              {'github.com', 'arxiv.org', 'x.com'}.contains(uri.host) &&
              uri.userInfo.isEmpty &&
              !uri.hasPort &&
              await launchUrl(uri, mode: LaunchMode.externalApplication)
        : await const MethodChannel('cicadax/workspace')
                  .invokeMethod<bool>('openSource', url) ??
              false;
  } on PlatformException {
    opened = false;
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr.sourceFailed)));
  }
}
