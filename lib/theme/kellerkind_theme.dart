import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

export 'tokens.dart';

/// No rounded corners anywhere.
const _square = RoundedRectangleBorder(borderRadius: BorderRadius.zero);
const _hairline = BorderSide(color: KkColors.line, width: KkLine.hair);

/// The app-wide light theme. Material widgets keep working, but every shape
/// is square, every surface flat (no elevation shadows) and borders are
/// hairlines.
ThemeData kellerkindTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: KkColors.ink,
    onPrimary: KkColors.surface,
    secondary: KkColors.accent,
    onSecondary: KkColors.onAccent,
    tertiary: KkColors.accent,
    onTertiary: KkColors.onAccent,
    error: KkColors.danger,
    onError: KkColors.surface,
    errorContainer: Color(0xFFFBE3E4),
    onErrorContainer: KkColors.danger,
    surface: KkColors.surface,
    onSurface: KkColors.ink,
    onSurfaceVariant: KkColors.inkMuted,
    surfaceContainerLowest: KkColors.surface,
    surfaceContainerLow: KkColors.surface,
    surfaceContainer: KkColors.surface,
    surfaceContainerHigh: KkColors.sunken,
    surfaceContainerHighest: KkColors.sunken,
    outline: KkColors.ink,
    outlineVariant: KkColors.line,
    shadow: Color(0x00000000),
    surfaceTint: Color(0x00000000),
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: KkType.family,
    scaffoldBackgroundColor: KkColors.paper,
    splashFactory: NoSplash.splashFactory,
    visualDensity: VisualDensity.standard,
  );

  final buttonPadding = WidgetStateProperty.all(
    const EdgeInsets.symmetric(horizontal: KkSpace.l, vertical: KkSpace.m),
  );
  final buttonShape = WidgetStateProperty.all<OutlinedBorder>(_square);
  final buttonText = WidgetStateProperty.all(
    const TextStyle(
      fontFamily: KkType.family,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
    ),
  );

  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      titleLarge: KkType.title,
      titleMedium: KkType.title.copyWith(fontSize: 16),
      bodyMedium: KkType.body,
      labelSmall: KkType.label,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: KkColors.surface,
      foregroundColor: KkColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: KkType.title,
      shape: Border(bottom: _hairline),
    ),
    cardTheme: const CardThemeData(
      color: KkColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(side: _hairline),
    ),
    dividerTheme: const DividerThemeData(
      color: KkColors.line,
      thickness: KkLine.hair,
      space: KkLine.hair,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        padding: buttonPadding,
        textStyle: buttonText,
        elevation: WidgetStateProperty.all(0),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        padding: buttonPadding,
        textStyle: buttonText,
        elevation: WidgetStateProperty.all(0),
        backgroundColor: WidgetStateProperty.all(KkColors.surface),
        foregroundColor: WidgetStateProperty.all(KkColors.ink),
        side: WidgetStateProperty.all(_hairline),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        padding: buttonPadding,
        textStyle: buttonText,
        foregroundColor: WidgetStateProperty.all(KkColors.ink),
        side: WidgetStateProperty.all(
          const BorderSide(color: KkColors.ink, width: KkLine.hair),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        padding: buttonPadding,
        textStyle: buttonText,
        foregroundColor: WidgetStateProperty.all(KkColors.ink),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(shape: buttonShape),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: KkColors.surface,
      isDense: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: _hairline,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: _hairline,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: KkColors.ink, width: KkLine.strong),
      ),
      labelStyle: TextStyle(color: KkColors.inkMuted),
    ),
    // Selected chips are filled with ink, so their label and checkmark
    // must switch to white; a fixed ink label would vanish.
    chipTheme: ChipThemeData(
      shape: const RoundedRectangleBorder(side: _hairline),
      side: WidgetStateBorderSide.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? const BorderSide(color: KkColors.ink)
            : _hairline,
      ),
      color: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? KkColors.sunken
            : s.contains(WidgetState.selected)
            ? KkColors.ink
            : KkColors.surface,
      ),
      backgroundColor: KkColors.surface,
      selectedColor: KkColors.ink,
      secondarySelectedColor: KkColors.ink,
      // RawChip resolves only the label *colour* by state.
      labelStyle: TextStyle(
        fontFamily: KkType.family,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? KkColors.inkFaint
              : s.contains(WidgetState.selected)
              ? KkColors.surface
              : KkColors.ink,
        ),
      ),
      secondaryLabelStyle: const TextStyle(
        fontFamily: KkType.family,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: KkColors.surface,
      ),
      checkmarkColor: KkColors.surface,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? KkColors.ink
              : KkColors.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? KkColors.surface
              : KkColors.ink,
        ),
        iconColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? KkColors.surface
              : KkColors.ink,
        ),
        side: WidgetStateProperty.all(_hairline),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: KkColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: KkColors.ink, width: KkLine.hair),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: KkColors.ink,
      behavior: SnackBarBehavior.floating,
      shape: _square,
      elevation: 0,
    ),
    listTileTheme: const ListTileThemeData(shape: _square),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: KkColors.accent,
      linearTrackColor: KkColors.sunken,
      linearMinHeight: 4,
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: KkColors.ink,
      inactiveTrackColor: KkColors.line,
      thumbColor: KkColors.ink,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(KkColors.surface),
      trackColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? KkColors.ink : KkColors.inkFaint,
      ),
      trackOutlineColor: WidgetStateProperty.all(const Color(0x00000000)),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(color: KkColors.ink),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: KkColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(side: _hairline),
    ),
  );
}
