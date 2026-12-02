import 'package:flutter/material.dart';

/// Tokens oficiales del sistema de diseño MetricASG (extraídos de `_tokens.scss`,
/// `_components.scss`, `_analysis.scss`, `_action-modal.scss` y `seed.py`).
class AsgColors {
  const AsgColors._();

  // Identidad institucional
  static const Color brandPrimary = Color(0xFF00245D);
  static const Color brandPrimaryHover = Color(0xFF003580);
  static const Color brandNavyLight = Color(0xFF123D73);
  static const Color brandAccent = Color(0xFF5D9732);
  static const Color actionSuccess = Color(0xFF467326);
  static const Color gaugeAccent = Color(0xFFA6D47D);

  // Tipografía
  static const Color textPrimary = Color(0xFF13243D);
  static const Color textSecondary = Color(0xFF3A4B5C);
  static const Color textMuted = Color(0xFF595959);
  static const Color textInverse = Color(0xFFFFFFFF);
  static const Color placeholder = Color(0xFF64748B);

  // Superficies y bordes
  static const Color surfaceDefault = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF4F7F3);
  static const Color surfaceBlue = Color(0xFFE0ECF7);
  static const Color surfaceBlueSoft = Color(0xFFD8E6F7);
  static const Color inputMuted = Color(0xFFECEFE6);
  static const Color borderSubtle = Color(0xFFD9E1E8);
  static const Color borderInput = Color(0xFF8695A8);
  static const Color formBorder = Color(0xFFD8E1EA);
  static const Color divider = Color(0xFFE2E8F0);
  static const Color trackBackground = Color(0xFFE9EDF1);

  // Superficies y acentos institucionales complementarios (Angular SCSS)
  static const Color eyebrowSurface = Color(0xFFE6EFDE);
  static const Color eyebrowBorder = Color(0xFFD3E3C5);
  static const Color surfaceTintBlue = Color(0xFFF5F8FC);
  static const Color borderBlueSubtle = Color(0xFFD9E5F1);
  static const Color modalHeaderSurface = Color(0xFFF5F8FC);
  static const Color modalFooterSurface = Color(0xFFF8FAFC);
  static const Color iconMuted = Color(0xFF526E8E);
  static const Color focus = Color(0xFF1565C0);
  static const Color backdropScrim = Color(0x7A0F172A);

  // Acentos del lienzo radial institucional
  static const Color canvasTopLeftRadial = Color(0x1F5D9732);
  static const Color canvasBottomRightRadial = Color(0x24150675);

  // Estados semánticos
  static const Color error = Color(0xFFB42318);
  static const Color errorSurface = Color(0xFFFCEAE8);
  static const Color success = Color(0xFF26723E);
  static const Color successSurface = Color(0xFFEAF3E3);
  static const Color warning = Color(0xFF805B18);
  static const Color warningSurface = Color(0xFFFFF3DC);
  static const Color warningBorder = Color(0xFFEFDFBA);

  // Fallbacks de ámbitos ASG (respaldados por seed.py; independientes de madurez)
  static const Color ambitEnvironmental = Color(0xFF37AB48);
  static const Color ambitSocial = Color(0xFF1565C0);
  static const Color ambitGovernance = Color(0xFF4527A0);
}

class AsgSpacing {
  const AsgSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
  static const double huge = 64;
}

class AsgRadii {
  const AsgRadii._();

  static const double sm = 8;
  static const double md = 10;
  static const double card = 12;
  static const double dialog = 16;
  static const double pill = 9999;
}

/// Tokens institucionales de interacción, enfoque y accesibilidad táctil.
class AsgInteraction {
  const AsgInteraction._();

  static const double focusRingWidth = 2;
  static const double minTouchTarget = 48;
}

class AsgShadows {
  const AsgShadows._();

  static const List<BoxShadow> card = [
    BoxShadow(color: Color(0x0F000000), offset: Offset(0, 2), blurRadius: 6),
  ];

  static const List<BoxShadow> dialog = [
    BoxShadow(color: Color(0x14000000), offset: Offset(0, 4), blurRadius: 16),
  ];

  /// Alias compatible con consumidores no migrados; usar
  /// [AsgInteraction.focusRingWidth].
  static const double focusRingWidth = AsgInteraction.focusRingWidth;

  /// Alias compatible con consumidores no migrados; usar
  /// [AsgInteraction.minTouchTarget].
  static const double minTouchTarget = AsgInteraction.minTouchTarget;
}

/// Escala tipográfica institucional alineada con Angular y escalado nativo.
class AsgTypography {
  const AsgTypography._();

  static const double featuredScoreSize = 44;
  static const double titleLargeSize = 32;
  static const double titleCompactSize = 24;
  static const double sectionSize = 18;
  static const double bodyPrimarySize = 16;
  static const double bodySecondarySize = 14;
  static const double metadataSize = 12;

  static const TextStyle featuredScore = TextStyle(
    color: AsgColors.brandPrimary,
    fontSize: featuredScoreSize,
    fontWeight: FontWeight.w700,
    height: 1.0,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle titleLarge = TextStyle(
    color: AsgColors.brandPrimary,
    fontSize: titleLargeSize,
    fontWeight: FontWeight.w700,
    height: 1.2,
    letterSpacing: -0.3,
  );

  static const TextStyle titleCompact = TextStyle(
    color: AsgColors.brandPrimary,
    fontSize: titleCompactSize,
    fontWeight: FontWeight.w700,
    height: 1.25,
    letterSpacing: -0.2,
  );

  static const TextStyle section = TextStyle(
    color: AsgColors.brandPrimary,
    fontSize: sectionSize,
    fontWeight: FontWeight.w700,
    height: 1.3,
  );

  static const TextStyle bodyPrimary = TextStyle(
    color: AsgColors.textPrimary,
    fontSize: bodyPrimarySize,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );

  static const TextStyle bodySecondary = TextStyle(
    color: AsgColors.textMuted,
    fontSize: bodySecondarySize,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  static const TextStyle metadata = TextStyle(
    color: AsgColors.textMuted,
    fontSize: metadataSize,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );
}

/// Categorías adaptativas M12 por ancho efectivo disponible (en dp lógicos).
enum AsgScreenSize { compact, medium, expanded, large }

/// Breakpoints del sistema de diseño MetricASG Mobile.
///
/// Conserva [mediumMax] (`900`) e [isExpanded] (`>= 900`) para compatibilidad
/// retroactiva con consumidores previos en la ventana `840–899 dp`. Los nuevos
/// módulos adaptativos a partir de M12.05 deben usar [classify], [expandedMin]
/// (`840`) o [isInstitutionalExpanded].
class AsgBreakpoints {
  const AsgBreakpoints._();

  static const double compactMax = 600;
  static const double expandedMin = 840;

  /// Límite histórico previo a M12 (`900 dp`), conservado por compatibilidad
  /// hasta completar la migración de pantallas en M12.05.
  static const double mediumMax = 900;

  /// Límite institucional M12 entre `medium` y `expanded` (`840 dp`).
  static const double institutionalMediumMax = expandedMin;
  static const double largeMin = 1200;
  static const double railMin = expandedMin;

  static const double maxContentWidth = 1140;
  static const double maxAnalyticalWidth = 1280;
  static const double maxCompanyWidth = 1120;
  static const double maxEvaluationWidth = 960;

  // Dimensiones orientativas del shell adaptativo M12.05
  static const double headerBaseHeight = 64;
  static const double navBarBaseHeight = 64;
  static const double navRailCompactWidth = 80;
  static const double navRailExtendedWidth = 200;
  static const double companySelectorMaxWidth = 280;

  static AsgScreenSize classify(double width) {
    if (width < compactMax) {
      return AsgScreenSize.compact;
    }
    if (width < expandedMin) {
      return AsgScreenSize.medium;
    }
    if (width < largeMin) {
      return AsgScreenSize.expanded;
    }
    return AsgScreenSize.large;
  }

  static bool isCompact(double width) => width < compactMax;
  static bool isMedium(double width) =>
      width >= compactMax && width < expandedMin;

  /// Conserva el umbral legado `>= 900` para evitar cambios de comportamiento
  /// entre `840` y `899 dp` mientras se migran las pantallas en M12.05.
  static bool isExpanded(double width) => width >= mediumMax;

  /// Indica si el ancho pertenece al rango institucional `expanded` o `large`
  /// (`>= 840 dp`).
  static bool isInstitutionalExpanded(double width) => width >= expandedMin;

  static bool isLarge(double width) => width >= largeMin;

  static double horizontalPaddingFor(double width) {
    return switch (classify(width)) {
      AsgScreenSize.compact => AsgSpacing.lg,
      AsgScreenSize.medium => AsgSpacing.xl,
      AsgScreenSize.expanded => AsgSpacing.xl,
      AsgScreenSize.large => AsgSpacing.xxl,
    };
  }

  static double gapFor(double width) {
    return switch (classify(width)) {
      AsgScreenSize.compact => AsgSpacing.md,
      AsgScreenSize.medium => AsgSpacing.lg,
      AsgScreenSize.expanded => AsgSpacing.lg,
      AsgScreenSize.large => AsgSpacing.xl,
    };
  }
}

class AsgGradients {
  const AsgGradients._();

  static const LinearGradient heroCard = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AsgColors.brandPrimary, AsgColors.brandNavyLight],
  );

  /// Gradiente lineal de respaldo; el fondo principal de [AsgPageCanvas]
  /// reproduce ambos radiales institucionales directamente sobre `#F4F7F3`.
  static const LinearGradient pageCanvas = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFEEF5EA), AsgColors.surfaceMuted, Color(0xFFE8EEF7)],
    stops: [0.0, 0.55, 1.0],
  );
}

/// Oscurece proporcionalmente un color mezclándolo hacia [AsgColors.textPrimary].
///
/// Conservado por compatibilidad retroactiva; no garantiza por sí solo un
/// ratio mínimo de contraste sobre cualquier fondo. Use
/// [resolveAccessibleForegroundColor] cuando se requiera contraste objetivo.
Color darkenAsgColor(Color base, [double amount = 0.45]) {
  return Color.lerp(base, AsgColors.textPrimary, amount) ??
      AsgColors.textPrimary;
}

/// Compone un color (posiblemente semitransparente) sobre [background] para
/// obtener su color opaco efectivo en pantalla.
Color compositeOver(
  Color foreground,
  Color background, {
  Color baseCanvas = AsgColors.surfaceDefault,
}) {
  final opaqueBackground =
      background.a < 1.0
          ? Color.alphaBlend(background, baseCanvas)
          : background;
  return foreground.a < 1.0
      ? Color.alphaBlend(foreground, opaqueBackground)
      : foreground;
}

/// Calcula el ratio de contraste relativo WCAG entre [foreground] y
/// [background], resolviendo transparencias sobre [baseCanvas].
double calculateContrastRatio(
  Color foreground,
  Color background, {
  Color baseCanvas = AsgColors.surfaceDefault,
}) {
  final effectiveBackground = compositeOver(background, baseCanvas);
  final effectiveForeground = compositeOver(
    foreground,
    effectiveBackground,
    baseCanvas: baseCanvas,
  );
  final foregroundLuminance = effectiveForeground.computeLuminance();
  final backgroundLuminance = effectiveBackground.computeLuminance();
  final lighter =
      foregroundLuminance >= backgroundLuminance
          ? foregroundLuminance
          : backgroundLuminance;
  final darker =
      foregroundLuminance >= backgroundLuminance
          ? backgroundLuminance
          : foregroundLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}

/// Resuelve un color de primer plano accesible respecto a [background]
/// conservando el matiz de [preferred] cuando ya cumple [minContrast] o
/// adaptando únicamente su renderizado hacia [darkFallback] / [lightFallback]
/// hasta alcanzar el ratio mínimo objetivo.
///
/// Lanza [ArgumentError] si [minContrast] está fuera del rango WCAG `1.0..21.0`.
/// Un ratio solicitado puede ser matemáticamente inalcanzable sobre ciertos
/// fondos intermedios en sRGB (por ejemplo, `>= 7.0:1` sobre un gris medio tiene
/// un techo teórico cercano a `5.2:1`); cuando ningún candidato ni extremo
/// (`Colors.black` / `Colors.white`) alcanza [minContrast], retorna el candidato
/// de máximo contraste disponible sobre [background].
Color resolveAccessibleForegroundColor({
  required Color preferred,
  required Color background,
  double minContrast = 4.5,
  Color darkFallback = AsgColors.textPrimary,
  Color lightFallback = AsgColors.textInverse,
  Color baseCanvas = AsgColors.surfaceDefault,
}) {
  if (minContrast.isNaN || minContrast < 1.0 || minContrast > 21.0) {
    throw ArgumentError.value(
      minContrast,
      'minContrast',
      'El ratio de contraste WCAG válido debe estar entre 1.0 y 21.0.',
    );
  }

  final effectiveBackground = compositeOver(background, baseCanvas);
  final effectivePreferred = compositeOver(
    preferred,
    effectiveBackground,
    baseCanvas: baseCanvas,
  );
  if (calculateContrastRatio(effectivePreferred, effectiveBackground) >=
      minContrast) {
    return effectivePreferred;
  }

  final candidates = <Color>[
    darkFallback,
    lightFallback,
    Colors.black,
    Colors.white,
  ];

  // Prioriza fallbacks institucionales si alcanzan el objetivo; si es imposible,
  // selecciona el candidato con mayor contraste alcanzable sobre el fondo real.
  Color? targetPole;
  Color bestOverall = darkFallback;
  var bestOverallContrast = -1.0;

  for (var i = 0; i < candidates.length; i++) {
    final candidate = candidates[i];
    final contrast = calculateContrastRatio(candidate, effectiveBackground);
    if (contrast > bestOverallContrast) {
      bestOverallContrast = contrast;
      bestOverall = candidate;
    }
    if (i < 2 && contrast >= minContrast) {
      if (targetPole == null ||
          contrast > calculateContrastRatio(targetPole, effectiveBackground)) {
        targetPole = candidate;
      }
    }
  }

  if (targetPole == null) {
    if (bestOverallContrast >= minContrast) {
      targetPole = bestOverall;
    } else {
      return bestOverall;
    }
  }

  var low = 0.0;
  var high = 1.0;
  for (var i = 0; i < 16; i++) {
    final mid = (low + high) / 2;
    final candidate = Color.lerp(effectivePreferred, targetPole, mid)!;
    if (calculateContrastRatio(candidate, effectiveBackground) >= minContrast) {
      high = mid;
    } else {
      low = mid;
    }
  }

  return Color.lerp(effectivePreferred, targetPole, high) ?? targetPole;
}

/// Convierte un color hexadecimal `#RGB`, `#RRGGBB` o `#RRGGBBAA` de la API a [Color].
Color parseAsgColor(String? hex, {Color fallback = AsgColors.brandPrimary}) {
  if (hex == null) {
    return fallback;
  }
  final cleaned = hex.trim().replaceFirst('#', '');
  if (cleaned.length == 3) {
    final expanded = cleaned.split('').map((c) => '$c$c').join();
    final value = int.tryParse('FF$expanded', radix: 16);
    return value != null ? Color(value) : fallback;
  }
  if (cleaned.length == 6) {
    final value = int.tryParse('FF$cleaned', radix: 16);
    return value != null ? Color(value) : fallback;
  }
  if (cleaned.length == 8) {
    // CSS #RRGGBBAA -> Flutter AARRGGBB
    final rrggbb = cleaned.substring(0, 6);
    final aa = cleaned.substring(6, 8);
    final value = int.tryParse('$aa$rrggbb', radix: 16);
    return value != null ? Color(value) : fallback;
  }
  return fallback;
}
