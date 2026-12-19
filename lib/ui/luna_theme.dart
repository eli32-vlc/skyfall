import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

/// Violet-tinted surfaces, ink text, violet for actions and selection.
class LunaColors {
  static const seed = Color(0xFF5B34D6);
  static const bg = Color(0xFFF5F2FA);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFEAE5F4);
  static const border = Color(0xFFDAD3EA);
  static const text = Color(0xFF1A1724);
  static const muted = Color(0xFF524D63);
  static const subtle = Color(0xFF6A657C);
  static const accent = seed;
  static const green = Color(0xFF17703A);
  static const greenTint = Color(0xFFDDEEDD);
  static const red = Color(0xFFB3261E);
}

const _display = 'Fraunces';
const _body = 'DM Sans';

/// Screen titles and state headlines.
const lunaDisplay = TextStyle(
  fontFamily: _display,
  fontSize: 30,
  height: 1.15,
  letterSpacing: -0.4,
  color: LunaColors.text,
  fontVariations: [
    FontVariation('wght', 560),
    FontVariation('opsz', 72),
    FontVariation('SOFT', 0),
  ],
);

/// Measurements and counts that should align across rows.
const lunaFigures = [FontFeature.tabularFigures()];

ThemeData buildLunaTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: LunaColors.seed,
        brightness: Brightness.light,
        surface: LunaColors.bg,
      ).copyWith(
        primary: LunaColors.seed,
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFEDE7FD),
        onPrimaryContainer: const Color(0xFF2E1687),
        secondaryContainer: LunaColors.surfaceAlt,
        onSecondaryContainer: LunaColors.text,
        surface: LunaColors.bg,
        onSurface: LunaColors.text,
        onSurfaceVariant: LunaColors.muted,
        surfaceContainerLowest: LunaColors.surface,
        surfaceContainerLow: LunaColors.surface,
        surfaceContainer: LunaColors.surfaceAlt,
        surfaceContainerHigh: LunaColors.surfaceAlt,
        surfaceContainerHighest: LunaColors.surfaceAlt,
        outline: LunaColors.subtle,
        outlineVariant: LunaColors.border,
        error: LunaColors.red,
      );

  const buttonText = TextStyle(
    fontFamily: _body,
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );
  final heading = lunaDisplay.copyWith(fontSize: 22, letterSpacing: -0.2);
  const label = TextStyle(
    fontSize: 17,
    height: 1.35,
    fontWeight: FontWeight.w600,
    color: LunaColors.text,
  );
  const detail = TextStyle(fontSize: 16, height: 1.45, color: LunaColors.muted);
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
  );
  return ThemeData(
    useMaterial3: true,
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const FaIcon(FontAwesomeIcons.arrowLeft),
    ),
    fontFamily: _body,
    textTheme: TextTheme(
      headlineMedium: lunaDisplay,
      titleLarge: heading,
      titleMedium: label,
      bodyLarge: const TextStyle(
        fontSize: 17,
        height: 1.45,
        color: LunaColors.text,
      ),
      bodyMedium: detail,
      bodySmall: detail,
      labelLarge: buttonText,
      labelMedium: buttonText,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: LunaColors.seed,
      selectionColor: Color(0x405B34D6),
      selectionHandleColor: LunaColors.seed,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: LunaColors.text,
      titleTextStyle: TextStyle(
        fontFamily: _body,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: LunaColors.text,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: _body,
        fontSize: 16,
        color: LunaColors.muted,
        height: 1.45,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: LunaColors.text,
        minimumSize: const Size(48, 48),
        textStyle: buttonText,
        shape: buttonShape,
      ),
    ),
    chipTheme: const ChipThemeData(labelStyle: buttonText),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        textStyle: const WidgetStatePropertyAll(buttonText),
        shape: WidgetStatePropertyAll(buttonShape),
        side: const WidgetStatePropertyAll(
          BorderSide(color: LunaColors.border),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? LunaColors.surface
              : LunaColors.text,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? LunaColors.text
              : LunaColors.surface,
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? LunaColors.surface
            : LunaColors.subtle,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? LunaColors.seed
            : LunaColors.surfaceAlt,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? LunaColors.seed
            : LunaColors.subtle,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: LunaColors.surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: LunaColors.border,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: LunaColors.surface,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: LunaColors.text,
      contentTextStyle: const TextStyle(
        fontFamily: _body,
        fontSize: 16,
        color: LunaColors.surface,
      ),
      shape: buttonShape,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: LunaColors.seed,
      linearTrackColor: LunaColors.surfaceAlt,
    ),
    brightness: Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: LunaColors.bg,
    appBarTheme: AppBarTheme(
      backgroundColor: LunaColors.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 20,
      titleTextStyle: lunaDisplay.copyWith(fontSize: 28),
    ),
    cardTheme: CardThemeData(
      color: LunaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: LunaColors.seed,
        foregroundColor: LunaColors.surface,
        minimumSize: const Size(48, 52),
        shape: buttonShape,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: LunaColors.text,
        minimumSize: const Size(48, 52),
        shape: buttonShape,
        side: const BorderSide(color: LunaColors.border, width: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: buttonText,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: LunaColors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: LunaColors.seed,
      height: 80,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? LunaColors.surface
              : LunaColors.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontFamily: _body,
          fontSize: 16,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? LunaColors.text : LunaColors.muted,
        );
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: LunaColors.bg,
      indicatorColor: LunaColors.text,
      selectedIconTheme: const IconThemeData(color: LunaColors.surface),
      unselectedIconTheme: const IconThemeData(color: LunaColors.muted),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: LunaColors.bg,
      labelStyle: const TextStyle(
        fontFamily: _body,
        fontSize: 17,
        color: LunaColors.muted,
      ),
      floatingLabelStyle: const TextStyle(
        fontFamily: _body,
        fontSize: 20,
        color: LunaColors.text,
      ),
      hintStyle: const TextStyle(
        fontFamily: _body,
        fontSize: 17,
        color: LunaColors.subtle,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: LunaColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: LunaColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: LunaColors.seed, width: 2),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: LunaColors.border,
      thickness: 1,
      space: 1,
    ),
  );
}
