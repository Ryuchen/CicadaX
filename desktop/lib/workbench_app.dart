import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_l10n;
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'desk_theme.dart';
import 'l10n/generated/strings.dart';
import 'language.dart';
import 'visuals.dart';

class WorkbenchApp extends StatelessWidget {
  const WorkbenchApp({super.key, required this.home});
  final Widget home;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([language, appearance]),
    builder: (_, _) => MaterialApp(
      locale: language.value,
      supportedLocales: Strings.supportedLocales,
      localizationsDelegates: [
        Strings.delegate,
        // flutter_markdown_plus uses Flutter’s built-in Material widgets.
        // ignore: deprecated_member_use
        if (kIsWeb) flutter_l10n.GlobalMaterialLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      title: tr.appName,
      debugShowCheckedModeBanner: false,
      theme: deskTheme(DeskColors.light),
      darkTheme: deskTheme(DeskColors.dark),
      themeMode: appearance.value,
      themeAnimationDuration: const Duration(milliseconds: 150),
      home: home,
    ),
  );
}
