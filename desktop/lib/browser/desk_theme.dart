import 'package:material_ui/material_ui.dart';

import '../visuals.dart';

ThemeData webDeskTheme() {
  const scheme = ColorScheme.dark(
    primary: teal,
    onPrimary: deskAccentInk,
    primaryContainer: Color(0xff302a49),
    onPrimaryContainer: ink,
    secondary: deskBlue,
    onSecondary: deskAccentInk,
    secondaryContainer: deskRaised,
    onSecondaryContainer: ink,
    tertiary: deskMint,
    error: deskDanger,
    onError: deskAccentInk,
    surface: paper,
    onSurface: ink,
    onSurfaceVariant: muted,
    surfaceContainerLowest: deskPage,
    surfaceContainerLow: paper,
    surfaceContainer: frost,
    surfaceContainerHigh: deskRaised,
    surfaceContainerHighest: Color(0xff30313c),
    outline: deskLineStrong,
    outlineVariant: line,
    surfaceTint: Colors.transparent,
  );
  OutlineInputBorder fieldBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'MiSans',
    colorScheme: scheme,
    scaffoldBackgroundColor: deskPage,
    canvasColor: paper,
    dividerColor: line,
    iconTheme: const IconThemeData(color: muted, size: 19),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: teal,
      selectionColor: Color(0x60b7a4ff),
      selectionHandleColor: teal,
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: 1),
    appBarTheme: const AppBarThemeData(
      backgroundColor: paper,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: frost,
      helperMaxLines: 3,
      hintStyle: const TextStyle(color: muted),
      labelStyle: const TextStyle(color: muted),
      prefixIconColor: muted,
      suffixIconColor: muted,
      border: fieldBorder(deskLineStrong),
      enabledBorder: fieldBorder(deskLineStrong),
      focusedBorder: fieldBorder(teal, 1.5),
      errorBorder: fieldBorder(deskDanger),
      focusedErrorBorder: fieldBorder(deskDanger, 1.5),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: frost,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: deskFrame,
      textStyle: TextStyle(color: ink, fontSize: 14),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: paper,
      surfaceTintColor: Colors.transparent,
      shape: deskFrame,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(40, 37)),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamily: 'MiSans',
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    ),
    listTileTheme: const ListTileThemeData(iconColor: muted, textColor: ink),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: deskRaised,
        border: Border.all(color: deskLineStrong),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(color: ink, fontSize: 12),
    ),
  );
}
