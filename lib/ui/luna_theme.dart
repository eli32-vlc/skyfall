import 'package:flutter/material.dart';

class LunaColors {
  static const seed = Color(0xFF0F766E);
  static const bg = Color(0xFFF4F7F6);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFE9F0EE);
  static const border = Color(0xFFDDE6E3);
  static const text = Color(0xFF171D1B);
  static const muted = Color(0xFF566360);
  static const subtle = Color(0xFF7D8B88);
  static const accent = Color(0xFF0F766E);
  static const green = Color(0xFF15803D);
  static const red = Color(0xFFDC2626);
}

ThemeData buildLunaTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: LunaColors.seed,
    brightness: Brightness.light,
    surface: LunaColors.bg,
  ).copyWith(
    primary: LunaColors.seed,
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFD9F0EB),
    onPrimaryContainer: const Color(0xFF0B3D38),
    secondaryContainer: const Color(0xFFE4EFEC),
    onSecondaryContainer: const Color(0xFF163530),
    surface: LunaColors.bg,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Colors.white,
    surfaceContainer: const Color(0xFFEDF2F0),
    surfaceContainerHigh: const Color(0xFFE5ECE9),
    outlineVariant: LunaColors.border,
  );

  return ThemeData(
    useMaterial3: true,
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
        fontSize: 22,
        fontWeight: FontWeight.w600,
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
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        side: const BorderSide(color: LunaColors.border),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      height: 70,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? LunaColors.text : LunaColors.muted,
        );
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFFF6F9F8),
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
