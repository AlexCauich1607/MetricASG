import 'package:flutter/material.dart';

import '../../../app/theme/asg_tokens.dart';

/// Encabezado institucional compartido por las pantallas de autenticación.
class AuthBrandHeader extends StatelessWidget {
  const AuthBrandHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.logoHeight = 52,
  });

  final String title;
  final String subtitle;
  final double logoHeight;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Image.asset(
            'assets/images/logo.png',
            height: logoHeight,
            semanticLabel: 'Logotipo MetricASG',
            errorBuilder:
                (_, __, ___) => Icon(
                  Icons.eco_rounded,
                  size: logoHeight - 4,
                  color: AsgColors.brandPrimary,
                ),
          ),
        ),
        const SizedBox(height: AsgSpacing.sm),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AsgColors.brandPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: AsgSpacing.xs),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AsgColors.textMuted,
            fontSize: 14,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

/// Banner institucional accesible para errores o advertencias de autenticación.
class AuthFeedbackBanner extends StatelessWidget {
  const AuthFeedbackBanner({
    super.key,
    required this.message,
    this.isWarning = false,
  });

  final String message;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final fg = isWarning ? AsgColors.warning : AsgColors.error;
    final bg = isWarning ? AsgColors.warningSurface : AsgColors.errorSurface;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          border: Border.all(color: fg.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isWarning
                  ? Icons.settings_suggest_outlined
                  : Icons.error_outline_rounded,
              color: fg,
              size: 20,
            ),
            const SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
