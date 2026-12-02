import 'package:flutter/material.dart';

/// Tokens oficiales del sistema de diseño MetricASG (extraídos de `_tokens.scss` y `seed.py`).
class AsgColors {
  const AsgColors._();

  static const Color brandPrimary = Color(0xFF00245D);
  static const Color brandPrimaryHover = Color(0xFF003580);
  static const Color brandNavyLight = Color(0xFF123D73);
  static const Color brandAccent = Color(0xFF5D9732);
  static const Color actionSuccess = Color(0xFF467326);
  static const Color gaugeAccent = Color(0xFFA6D47D);

  static const Color textPrimary = Color(0xFF13243D);
  static const Color textSecondary = Color(0xFF3A4B5C);
  static const Color textMuted = Color(0xFF595959);
  static const Color textInverse = Color(0xFFFFFFFF);

  static const Color surfaceDefault = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF4F7F3);
  static const Color surfaceBlue = Color(0xFFE0ECF7);
  static const Color surfaceBlueSoft = Color(0xFFD8E6F7);
  static const Color inputMuted = Color(0xFFECEFE6);
  static const Color borderSubtle = Color(0xFFD9E1E8);
  static const Color borderInput = Color(0xFF8695A8);
  static const Color trackBackground = Color(0xFFE9EDF1);

  // Estados semánticos (WCAG AA)
  static const Color error = Color(0xFFB42318);
  static const Color errorSurface = Color(0xFFFCEAE8);
  static const Color success = Color(0xFF26723E);
  static const Color successSurface = Color(0xFFEAF3E3);
  static const Color warning = Color(0xFF805B18);
  static const Color warningSurface = Color(0xFFFFF3DC);

  // Fallbacks de ámbitos ASG (respaldados por seed.py)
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
}

class AsgRadii {
  const AsgRadii._();

  static const double sm = 8;
  static const double md = 10;
  static const double card = 12;
  static const double dialog = 16;
  static const double pill = 9999;
}

class AsgBreakpoints {
  const AsgBreakpoints._();

  static const double compactMax = 600;
  static const double mediumMax = 900;
  static const double railMin = 840;
  static const double maxContentWidth = 1140;

  static bool isCompact(double width) => width < compactMax;
  static bool isExpanded(double width) => width >= mediumMax;
}

class AsgGradients {
  const AsgGradients._();

  static const LinearGradient heroCard = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AsgColors.brandPrimary, AsgColors.brandNavyLight],
  );

  static const LinearGradient pageCanvas = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFEEF5EA), AsgColors.surfaceMuted, Color(0xFFE8EEF7)],
    stops: [0.0, 0.55, 1.0],
  );
}

/// Oscurece un color de ámbito o madurez para garantizar contraste legible
/// sobre fondos suaves (WCAG AA).
Color darkenAsgColor(Color base, [double amount = 0.45]) {
  return Color.lerp(base, AsgColors.textPrimary, amount) ??
      AsgColors.textPrimary;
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
