import 'package:material_ui/material_ui.dart';

import 'visuals.dart';

ThemeData deskTheme(DeskColors c) {
  const radius = BorderRadius.all(Radius.circular(6));
  const shape = RoundedRectangleBorder(borderRadius: radius);
  const size = WidgetStatePropertyAll(Size(32, 32));
  const transparent = Colors.transparent;
  OutlineInputBorder field(Color stroke, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: stroke, width: width),
      );

  WidgetStateProperty<BorderSide?> outline(Color normal) =>
      WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(color: c.focus, width: 2)
            : BorderSide(color: normal),
      );

  final base = ButtonStyle(
    animationDuration: const Duration(milliseconds: 150),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    ),
    minimumSize: size,
    shape: const WidgetStatePropertyAll(shape),
    textStyle: WidgetStatePropertyAll(c.label),
    iconSize: const WidgetStatePropertyAll(16),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    side: outline(transparent),
  );
  final secondary = base.copyWith(
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.disabled) ? c.disabledText : c.secondary,
    ),
    side: outline(c.controlOutline),
  );
  final label = c.label;
  final small = c.caption;
  final body = c.prose;
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'MiSans',
    colorScheme: c.scheme,
    scaffoldBackgroundColor: c.paper,
    canvasColor: c.paper,
    cardColor: c.panel,
    dividerColor: c.line,
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: c.secondary, size: 16),
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    splashFactory: NoSplash.splashFactory,
    hoverColor: c.hover,
    focusColor: c.selectedSurface,
    textTheme: TextTheme(
      headlineSmall: c.pageTitle,
      titleLarge: c.pageTitle,
      titleMedium: c.sectionTitle,
      titleSmall: c.itemTitle,
      bodyLarge: c.value,
      bodyMedium: body,
      bodySmall: c.help,
      labelLarge: label,
      labelMedium: label,
      labelSmall: small,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.actionColor,
      selectionColor: c.actionColor.withValues(alpha: .22),
      selectionHandleColor: c.actionColor,
    ),
    appBarTheme: AppBarThemeData(
      backgroundColor: c.paper,
      foregroundColor: c.ink,
      centerTitle: false,
      scrolledUnderElevation: 0,
      surfaceTintColor: transparent,
      toolbarHeight: 56,
      shape: Border(bottom: BorderSide(color: c.line)),
      titleTextStyle: c.pageTitle,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.paper,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      helperMaxLines: 3,
      errorMaxLines: 3,
      helperStyle: c.help,
      hintStyle: c.help,
      labelStyle: label,
      errorStyle: c.help.copyWith(color: c.errorInk),
      prefixIconColor: c.muted,
      suffixIconColor: c.muted,
      border: field(c.fieldLine),
      disabledBorder: field(c.line),
      enabledBorder: field(c.fieldLine),
      focusedBorder: field(c.focus, 2),
      errorBorder: field(c.errorInk),
      focusedErrorBorder: field(c.errorInk, 2),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.copyWith(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? c.disabledText
              : c.actionColor,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: base.copyWith(
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.disabledText;
          if (states.contains(WidgetState.selected)) return c.actionColor;
          return c.secondary;
        }),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(style: secondary),
    filledButtonTheme: FilledButtonThemeData(
      style: base.copyWith(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? c.disabledText
              : Colors.white,
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.disabledBg;
          if (states.contains(WidgetState.pressed)) return c.primaryDown;
          if (states.contains(WidgetState.hovered)) return c.primaryHover;
          return c.primary;
        }),
        elevation: const WidgetStatePropertyAll(0),
        overlayColor: const WidgetStatePropertyAll(transparent),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: shape,
      backgroundColor: c.paper,
      selectedColor: c.selectedSurface,
      side: BorderSide(color: c.line),
      checkmarkColor: c.actionColor,
      labelStyle: label,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
      iconTheme: IconThemeData(color: c.secondary, size: 15),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.panel,
      surfaceTintColor: transparent,
      elevation: 4,
      menuPadding: const EdgeInsets.all(4),
      shape: c.deskFrame,
      textStyle: c.value,
      labelTextStyle: WidgetStatePropertyAll(c.value),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        elevation: const WidgetStatePropertyAll(4),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
        backgroundColor: WidgetStatePropertyAll(c.panel),
        surfaceTintColor: const WidgetStatePropertyAll(transparent),
        shape: WidgetStatePropertyAll(c.deskFrame),
        side: WidgetStatePropertyAll(BorderSide(color: c.line)),
      ),
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: base.copyWith(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 8),
        ),
        textStyle: WidgetStatePropertyAll(c.value),
        foregroundColor: WidgetStatePropertyAll(c.ink),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.panel,
      surfaceTintColor: transparent,
      elevation: 5,
      shape: c.deskFrame,
      titleTextStyle: c.sectionTitle,
      contentTextStyle: body,
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.muted,
      textColor: c.ink,
      titleTextStyle: c.itemTitle,
      subtitleTextStyle: c.help,
      dense: false,
      minLeadingWidth: 16,
      horizontalTitleGap: 8,
      minTileHeight: 36,
      minVerticalPadding: 6,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      shape: shape,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.primary,
      linearTrackColor: c.raisedSurface,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.panel,
        border: Border.all(color: c.controlOutline),
        borderRadius: radius,
      ),
      textStyle: c.value,
      waitDuration: const Duration(milliseconds: 450),
    ),
  );
}
