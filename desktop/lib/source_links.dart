import 'language.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openStudySource(BuildContext context, String url) async {
  bool opened;
  try {
    opened =
        await const MethodChannel('cicadax/workspace')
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
