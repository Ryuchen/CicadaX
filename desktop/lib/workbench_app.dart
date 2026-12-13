import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_l10n;
import 'package:material_ui/material_ui.dart';

import 'browser/desk_theme.dart';
import 'l10n/generated/strings.dart';
import 'language.dart';
import 'visuals.dart';

class WorkbenchApp extends StatelessWidget {
  const WorkbenchApp({super.key, required this.home});
  final Widget home;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Locale>(
    valueListenable: language,
    builder: (_, locale, _) => MaterialApp(
      locale: locale,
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
      theme: kIsWeb
          ? webDeskTheme()
          : ThemeData(
              useMaterial3: true,
              fontFamily: 'MiSans',
              colorScheme: workbenchColors,
              scaffoldBackgroundColor: paper,
              dividerColor: line,
              cardTheme: const CardThemeData(
                shape: deskFrame,
                elevation: 0,
                color: paper,
              ),
              dialogTheme: const DialogThemeData(
                shape: deskFrame,
                backgroundColor: paper,
                surfaceTintColor: Colors.transparent,
              ),
              popupMenuTheme: const PopupMenuThemeData(
                shape: deskFrame,
                color: paper,
                elevation: 4,
              ),
              tooltipTheme: TooltipThemeData(
                decoration: BoxDecoration(
                  color: ink,
                  borderRadius: BorderRadius.circular(7),
                ),
                textStyle: const TextStyle(
                  color: paper,
                  fontSize: 12,
                  fontFamily: 'MiSans',
                ),
              ),
              filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  backgroundColor: brandWisteria,
                  foregroundColor: brandInk,
                ),
              ),
              appBarTheme: const AppBarThemeData(
                centerTitle: false,
                backgroundColor: paper,
                foregroundColor: ink,
                scrolledUnderElevation: 0,
                shape: Border(bottom: BorderSide(color: line)),
                titleTextStyle: TextStyle(
                  color: ink,
                  fontSize: 21,
                  fontWeight: FontWeight.w600,
                ),
              ),
              inputDecorationTheme: InputDecorationThemeData(
                filled: true,
                fillColor: frost,
                helperMaxLines: 3,
                labelStyle: const TextStyle(color: muted),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: controlOutline),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: actionColor, width: 2),
                ),
              ),
            ),
      home: home,
    ),
  );
}
