import 'package:flutter/material.dart';

import 'asg_tokens.dart';

/// Escala tipográfica institucional Material 3 basada en fuentes nativas del
/// sistema para mantener compatibilidad Android y escalado accesible.
TextTheme buildAsgTextTheme() {
  return const TextTheme(
    displaySmall: AsgTypography.featuredScore,
    headlineLarge: AsgTypography.titleLarge,
    headlineMedium: AsgTypography.titleCompact,
    headlineSmall: TextStyle(
      color: AsgColors.brandPrimary,
      fontSize: 20,
      fontWeight: FontWeight.w700,
      height: 1.25,
    ),
    titleLarge: AsgTypography.section,
    titleMedium: TextStyle(
      color: AsgColors.textPrimary,
      fontSize: AsgTypography.sectionSize,
      fontWeight: FontWeight.w600,
      height: 1.35,
    ),
    titleSmall: TextStyle(
      color: AsgColors.textPrimary,
      fontSize: AsgTypography.bodySecondarySize,
      fontWeight: FontWeight.w600,
      height: 1.4,
    ),
    bodyLarge: AsgTypography.bodyPrimary,
    bodyMedium: AsgTypography.bodySecondary,
    bodySmall: AsgTypography.metadata,
    labelLarge: TextStyle(
      color: AsgColors.brandPrimary,
      fontSize: AsgTypography.bodyPrimarySize,
      fontWeight: FontWeight.w600,
      height: 1.3,
    ),
    labelMedium: TextStyle(
      color: AsgColors.textPrimary,
      fontSize: AsgTypography.bodySecondarySize,
      fontWeight: FontWeight.w500,
      height: 1.35,
    ),
    labelSmall: AsgTypography.metadata,
  );
}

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

  final textTheme = buildAsgTextTheme();

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    textTheme: textTheme,
    scaffoldBackgroundColor: AsgColors.surfaceMuted,
    appBarTheme: const AppBarTheme(
      backgroundColor: AsgColors.surfaceDefault,
      foregroundColor: AsgColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: AsgBreakpoints.headerBaseHeight,
      titleTextStyle: TextStyle(
        color: AsgColors.brandPrimary,
        fontSize: AsgTypography.sectionSize,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: AsgColors.surfaceDefault,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x14000000),
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AsgRadii.card),
        side: const BorderSide(color: AsgColors.borderSubtle),
      ),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AsgColors.surfaceDefault,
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
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        borderSide: const BorderSide(color: AsgColors.formBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        borderSide: const BorderSide(
          color: AsgColors.focus,
          width: AsgInteraction.focusRingWidth,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        borderSide: const BorderSide(color: AsgColors.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        borderSide: const BorderSide(
          color: AsgColors.error,
          width: AsgInteraction.focusRingWidth,
        ),
      ),
      labelStyle: const TextStyle(
        color: AsgColors.textPrimary,
        fontSize: AsgTypography.bodySecondarySize,
        fontWeight: FontWeight.w500,
      ),
      hintStyle: const TextStyle(
        color: AsgColors.placeholder,
        fontSize: AsgTypography.bodySecondarySize,
      ),
      helperStyle: const TextStyle(
        color: AsgColors.textMuted,
        fontSize: AsgTypography.metadataSize,
      ),
      errorStyle: const TextStyle(
        color: AsgColors.error,
        fontSize: AsgTypography.metadataSize,
        fontWeight: FontWeight.w500,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AsgColors.brandPrimary,
        foregroundColor: AsgColors.textInverse,
        disabledBackgroundColor: AsgColors.brandPrimary.withValues(alpha: 0.45),
        disabledForegroundColor: AsgColors.textInverse,
        minimumSize: const Size(
          AsgInteraction.minTouchTarget,
          AsgInteraction.minTouchTarget,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AsgRadii.sm),
        ),
        textStyle: const TextStyle(
          fontSize: AsgTypography.bodyPrimarySize,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AsgColors.brandPrimary,
        side: const BorderSide(color: AsgColors.brandPrimary),
        minimumSize: const Size(
          AsgInteraction.minTouchTarget,
          AsgInteraction.minTouchTarget,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AsgRadii.sm),
        ),
        textStyle: const TextStyle(
          fontSize: AsgTypography.bodySecondarySize,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AsgColors.brandPrimary,
        minimumSize: const Size(
          AsgInteraction.minTouchTarget,
          AsgInteraction.minTouchTarget,
        ),
        textStyle: const TextStyle(
          fontSize: AsgTypography.bodySecondarySize,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(
          AsgInteraction.minTouchTarget,
          AsgInteraction.minTouchTarget,
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AsgColors.surfaceDefault,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AsgColors.surfaceBlue,
      height: AsgBreakpoints.navBarBaseHeight,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: AsgTypography.metadataSize,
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
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: AsgColors.surfaceDefault,
      indicatorColor: AsgColors.surfaceBlue,
      useIndicator: true,
      minWidth: AsgBreakpoints.navRailCompactWidth,
      minExtendedWidth: AsgBreakpoints.navRailExtendedWidth,
      selectedIconTheme: IconThemeData(color: AsgColors.brandPrimary),
      unselectedIconTheme: IconThemeData(color: AsgColors.textMuted),
      selectedLabelTextStyle: TextStyle(
        color: AsgColors.brandPrimary,
        fontSize: AsgTypography.metadataSize,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: TextStyle(
        color: AsgColors.textMuted,
        fontSize: AsgTypography.metadataSize,
        fontWeight: FontWeight.w500,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AsgColors.surfaceDefault,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x14000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AsgRadii.dialog),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AsgColors.divider,
      thickness: 1,
      space: 1,
    ),
  );
}
