import 'package:flutter/foundation.dart' show kIsWeb;

import 'browser/platform_stub.dart'
    if (dart.library.js_interop) 'browser/platform.dart'
    as browser;
import 'language.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openStudySource(BuildContext context, String url) async {
  bool opened;
  try {
    opened = kIsWeb
        ? browser.openSource(url)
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
