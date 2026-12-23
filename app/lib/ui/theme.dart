import 'package:flutter/material.dart';

const kFont = 'CrimsonText';

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final paper = dark ? const Color(0xFF1B1713) : const Color(0xFFF6F0E1);
  final surface = dark ? const Color(0xFF26201A) : const Color(0xFFFBF7EC);
  final ink = dark ? const Color(0xFFE9E0CC) : const Color(0xFF2A2018);
  final accent = dark ? const Color(0xFFD9A066) : const Color(0xFF7A2E26);
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF7A2E26), brightness: b).copyWith(
    primary: accent,
    onPrimary: dark ? const Color(0xFF1B1713) : const Color(0xFFFFFBF2),
    surface: paper,
    onSurface: ink,
    surfaceContainerLowest: surface,
    surfaceContainerLow: surface,
    surfaceContainer: surface,
    surfaceContainerHigh: dark ? const Color(0xFF2E271F) : const Color(0xFFF1EAD6),
    outlineVariant: dark ? const Color(0xFF4A4036) : const Color(0xFFD9CFB6),
    secondary: dark ? const Color(0xFFB9A98C) : const Color(0xFF6B5B45),
  );
  // localize() donne des tailles de police au textTheme (sinon fontSizeFactor échoue).
  final base = ThemeData.localize(ThemeData(brightness: b, colorScheme: scheme, useMaterial3: true, fontFamily: kFont), Typography.englishLike2021);
  final text = base.textTheme.apply(fontFamily: kFont, bodyColor: ink, displayColor: ink, fontSizeFactor: 1.12);
  return base.copyWith(
    scaffoldBackgroundColor: paper,
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: paper,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: ink),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: scheme.outlineVariant)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      indicatorColor: accent.withValues(alpha: 0.18),
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        minimumSize: const Size(64, 48),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        minimumSize: const Size(64, 48),
      ),
    ),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
  );
}
