import 'package:flutter/material.dart';

import 'asg_tokens.dart';

/// Tema Material 3 institucional de MetricASG.
ThemeData buildAsgTheme() {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: AsgColors.brandPrimary,
    brightness: Brightness.light,
    primary: AsgColors.brandPrimary,
    onPrimary: AsgColors.textInverse,
    secondary: AsgColors.actionSuccess,
    onSecondary: AsgColors.textInverse,
    error: AsgColors.error,
    onError: AsgColors.textInverse,
    surface: AsgColors.surfaceDefault,
    onSurface: AsgColors.textPrimary,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AsgColors.surfaceMuted,
    appBarTheme: const AppBarTheme(
      backgroundColor: AsgColors.surfaceDefault,
      foregroundColor: AsgColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 1,
      surfaceTintColor: AsgColors.surfaceDefault,
      titleTextStyle: TextStyle(
        color: AsgColors.brandPrimary,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: AsgColors.surfaceDefault,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AsgRadii.card),
        side: const BorderSide(color: AsgColors.borderSubtle),
      ),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AsgColors.surfaceMuted,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AsgSpacing.lg,
        vertical: AsgSpacing.md,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        borderSide: const BorderSide(color: AsgColors.borderInput),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        borderSide: const BorderSide(color: AsgColors.borderInput),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        borderSide: const BorderSide(color: AsgColors.brandPrimary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        borderSide: const BorderSide(color: AsgColors.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        borderSide: const BorderSide(color: AsgColors.error, width: 2),
      ),
      labelStyle: const TextStyle(color: AsgColors.textPrimary, fontSize: 14),
      hintStyle: const TextStyle(color: AsgColors.textMuted, fontSize: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AsgColors.brandPrimary,
        foregroundColor: AsgColors.textInverse,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AsgRadii.sm),
        ),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AsgColors.brandPrimary,
        side: const BorderSide(color: AsgColors.brandPrimary),
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AsgRadii.sm),
        ),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AsgColors.brandPrimary,
        minimumSize: const Size(44, 44),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AsgColors.surfaceDefault,
      indicatorColor: AsgColors.surfaceBlue,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? AsgColors.brandPrimary : AsgColors.textMuted,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          color: selected ? AsgColors.brandPrimary : AsgColors.textMuted,
        );
      }),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AsgColors.surfaceDefault,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AsgRadii.dialog),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AsgColors.borderSubtle,
      thickness: 1,
      space: 1,
    ),
  );
}
