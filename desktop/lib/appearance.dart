import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'browser/platform_stub.dart'
    if (dart.library.js_interop) 'browser/platform.dart'
    as browser;
import 'language.dart';
import 'backend/desktop_workspace.dart';
import 'visuals.dart';

final appearance = ValueNotifier(ThemeMode.system);
const _channel = MethodChannel('cicadax/workspace');

Future<File> _desktopPreference() async =>
    File('${await DesktopWorkspace.storage()}/appearance');

Future<void> restoreAppearance() async {
  final name = kIsWeb
      ? browser.readPreference('appearance')
      : Platform.isMacOS
      ? await _channel.invokeMethod<String>('appearance')
      : await _readDesktopPreference();
  appearance.value =
      ThemeMode.values.where((mode) => mode.name == name).firstOrNull ??
      ThemeMode.system;
}

Future<String?> _readDesktopPreference() async {
  final file = await _desktopPreference();
  return await file.exists() ? file.readAsString() : null;
}

Future<void> _change(BuildContext context, ThemeMode value) async {
  appearance.value = value;
  try {
    if (kIsWeb) {
      browser.setDocumentAppearance(value.name);
      browser.writePreference('appearance', value.name);
    } else if (!Platform.isMacOS) {
      await (await _desktopPreference()).writeAsString(value.name, flush: true);
    } else {
      await _channel.invokeMethod<String>('appearance', value.name);
    }
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr.storageFailed)));
    }
  }
}

class AppearanceSwitch extends StatelessWidget {
  const AppearanceSwitch({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: appearance,
    builder: (context, mode, _) {
      final c = context.desk;
      final items = {
        ThemeMode.light: (Icons.light_mode_outlined, tr.lightMode),
        ThemeMode.dark: (Icons.dark_mode_outlined, tr.darkMode),
        ThemeMode.system: (Icons.desktop_windows_outlined, tr.systemMode),
      };
      if (compact) {
        return deskIconButton(
          tooltip: '${tr.deskAppearance} · ${items[mode]!.$2}',
          onPressed: () => _change(context, switch (mode) {
            ThemeMode.light => ThemeMode.dark,
            ThemeMode.dark => ThemeMode.system,
            ThemeMode.system => ThemeMode.light,
          }),
          icon: Icon(items[mode]!.$1),
        );
      }
      return DecoratedBox(
        decoration: BoxDecoration(
          color: c.isDark ? c.frost : c.raisedSurface,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in items.entries)
                Semantics(
                  selected: entry.key == mode,
                  child: deskIconButton(
                    tooltip: entry.value.$2,
                    icon: Icon(entry.value.$1, size: 15),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(26, 26),
                      fixedSize: const Size(26, 26),
                      backgroundColor: mode == entry.key
                          ? c.tab
                          : Colors.transparent,
                      foregroundColor: mode == entry.key ? c.ink : c.muted,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () => _change(context, entry.key),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
