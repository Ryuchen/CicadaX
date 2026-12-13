import 'package:material_ui/material_ui.dart';

import '../visuals.dart';

ThemeData deskTheme() {
  OutlineInputBorder fieldBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'MiSans',
    colorScheme: workbenchColors,
    scaffoldBackgroundColor: canvasSurface,
    canvasColor: paper,
    dividerColor: line,
    cardTheme: const CardThemeData(
      shape: deskFrame,
      elevation: 0,
      color: paper,
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: const BorderSide(color: line),
      backgroundColor: paper.withValues(alpha: .77),
      selectedColor: selectedSurface,
      labelStyle: const TextStyle(
        color: ink,
        fontFamily: 'MiSans',
        fontSize: 13,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        side: const BorderSide(color: line),
        foregroundColor: actionColor,
      ),
    ),
    iconTheme: const IconThemeData(color: muted, size: 19),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: actionColor,
      selectionColor: actionColor.withValues(alpha: .28),
      selectionHandleColor: actionColor,
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: 1),
    appBarTheme: const AppBarThemeData(
      centerTitle: false,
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
      border: fieldBorder(controlOutline),
      enabledBorder: fieldBorder(controlOutline),
      focusedBorder: fieldBorder(actionColor, 2),
      errorBorder: fieldBorder(errorInk),
      focusedErrorBorder: fieldBorder(errorInk, 2),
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
        shape: const WidgetStatePropertyAll(StadiumBorder()),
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
        color: raisedSurface,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(12),
      ),
      textStyle: const TextStyle(color: ink, fontSize: 12),
    ),
  );
}
