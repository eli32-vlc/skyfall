import 'package:flutter/material.dart';

class LunaColors {
  static const seed = Color(0xFF225DD9);
  static const bg = Color(0xFFF5F6FA);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFEDF1FA);
  static const border = Color(0xFFE1E5EF);
  static const text = Color(0xFF141922);
  static const muted = Color(0xFF525E72);
  static const subtle = Color(0xFF68758A);
  static const accent = seed;
  static const green = Color(0xFF15803D);
  static const red = Color(0xFFDC2626);
}

ThemeData buildLunaTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: LunaColors.seed,
        brightness: Brightness.light,
        surface: LunaColors.bg,
      ).copyWith(
        primary: LunaColors.seed,
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFE5EEFF),
        onPrimaryContainer: const Color(0xFF173F8C),
        secondaryContainer: const Color(0xFFE6EEFF),
        onSecondaryContainer: const Color(0xFF173F8C),
        surface: LunaColors.bg,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: Colors.white,
        surfaceContainer: LunaColors.surfaceAlt,
        surfaceContainerHigh: const Color(0xFFEBEEF4),
        outlineVariant: LunaColors.border,
      );

  const buttonText = TextStyle(
    fontFamily: 'DM Sans',
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );
  const heading = TextStyle(
    fontSize: 21,
    height: 1.25,
    fontWeight: FontWeight.w700,
    color: LunaColors.text,
  );
  const label = TextStyle(
    fontSize: 17,
    height: 1.35,
    fontWeight: FontWeight.w600,
    color: LunaColors.text,
  );
  const detail = TextStyle(fontSize: 16, height: 1.45, color: LunaColors.muted);
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'DM Sans',
    textTheme: const TextTheme(
      titleLarge: heading,
      titleMedium: label,
      bodyLarge: TextStyle(fontSize: 17, height: 1.45, color: LunaColors.text),
      bodyMedium: detail,
      bodySmall: detail,
      labelLarge: buttonText,
      labelMedium: buttonText,
    ),
    listTileTheme: const ListTileThemeData(
      titleTextStyle: TextStyle(
        fontFamily: 'DM Sans',
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: LunaColors.text,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'DM Sans',
        fontSize: 16,
        color: LunaColors.muted,
        height: 1.45,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: buttonText),
    ),
    chipTheme: const ChipThemeData(labelStyle: buttonText),
    segmentedButtonTheme: const SegmentedButtonThemeData(
      style: ButtonStyle(textStyle: WidgetStatePropertyAll(buttonText)),
    ),
    brightness: Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: LunaColors.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: LunaColors.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: LunaColors.text,
        fontFamily: 'DM Sans',
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: LunaColors.border, width: 1),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: const BorderSide(color: LunaColors.border),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: buttonText,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      height: 80,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontFamily: 'DM Sans',
          fontSize: 16,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? LunaColors.text : LunaColors.muted,
        );
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: LunaColors.bg,
      labelStyle: const TextStyle(
        fontFamily: 'DM Sans',
        fontSize: 17,
        color: LunaColors.muted,
      ),
      floatingLabelStyle: const TextStyle(
        fontFamily: 'DM Sans',
        fontSize: 20,
        color: LunaColors.accent,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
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
        borderSide: const BorderSide(color: LunaColors.seed, width: 1.5),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: LunaColors.border,
      thickness: 1,
      space: 1,
    ),
  );
}
