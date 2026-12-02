import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/asg_tokens.dart';
import '../../features/analysis/models/evaluation_result.dart';

/// Fondo institucional sobre `#F4F7F3` con dos gradientes radiales
/// equivalentes a Angular (`#5D9732` al 12% en esquina superior izquierda y
/// `#150675` al 14% en esquina inferior derecha) y ancho máximo centrado.
class AsgPageCanvas extends StatelessWidget {
  const AsgPageCanvas({
    super.key,
    required this.child,
    this.maxWidth = AsgBreakpoints.maxContentWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: _AsgCanvasBackdropPainter()),
            ),
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        ),
      ],
    );
  }
}

class _AsgCanvasBackdropPainter extends CustomPainter {
  const _AsgCanvasBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;
    canvas.drawRect(fullRect, Paint()..color = AsgColors.surfaceMuted);

    if (size.isEmpty) return;

    // Aproxima CSS: radial-gradient(ellipse at 0% 0%, rgb(93 151 50 / 12%), transparent 50%)
    final topLeftRadius = math.max(size.width, size.height) * 0.55;
    final topLeftRect = Rect.fromCircle(
      center: Offset.zero,
      radius: topLeftRadius,
    );
    final topLeftShader = const RadialGradient(
      center: Alignment.center,
      radius: 1.0,
      colors: [AsgColors.canvasTopLeftRadial, Color(0x005D9732)],
      stops: [0.0, 1.0],
    ).createShader(topLeftRect);
    canvas.drawRect(fullRect, Paint()..shader = topLeftShader);

    // Aproxima CSS: radial-gradient(ellipse at 100% 100%, rgba(21, 6, 117, 0.14), transparent 75%)
    final bottomRightRadius = math.max(size.width, size.height) * 0.78;
    final bottomRightRect = Rect.fromCircle(
      center: Offset(size.width, size.height),
      radius: bottomRightRadius,
    );
    final bottomRightShader = const RadialGradient(
      center: Alignment.center,
      radius: 1.0,
      colors: [AsgColors.canvasBottomRightRadial, Color(0x00150675)],
      stops: [0.0, 1.0],
    ).createShader(bottomRightRect);
    canvas.drawRect(fullRect, Paint()..shader = bottomRightShader);
  }

  @override
  bool shouldRepaint(covariant _AsgCanvasBackdropPainter oldDelegate) => false;
}

/// Superficie estándar institucional para contenedores tipo tarjeta.
BoxDecoration buildAsgCardDecoration({
  Color color = AsgColors.surfaceDefault,
  Color borderColor = AsgColors.borderSubtle,
  double radius = AsgRadii.card,
  bool elevated = true,
}) {
  return BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: borderColor),
    boxShadow: elevated ? AsgShadows.card : null,
  );
}

/// Contenedor reutilizable para iconos institucionales sobre superficies suaves.
///
/// Cuando es interactivo ([onTap] != null), exige siempre un [semanticLabel]
/// no vacío tras `trim()`, validado en compilación/instanciación mediante
/// [AsgIconTile.interactive] y en ejecución tanto en debug como en release.
class AsgIconTile extends StatelessWidget {
  const AsgIconTile({
    super.key,
    required this.icon,
    this.color = AsgColors.brandPrimary,
    this.backgroundColor,
    this.surfaceColor = AsgColors.surfaceDefault,
    this.minContrast = 4.5,
    this.containerSize = 44,
    this.iconSize = 22,
    this.borderRadius = AsgRadii.sm,
    this.semanticLabel,
    this.onTap,
  }) : assert(
         onTap == null || (semanticLabel != null && semanticLabel != ''),
         'AsgIconTile interactivo requiere un semanticLabel no vacío.',
       );

  /// Constructor explícito para controles interactivos de icono.
  ///
  /// Garantiza en debug y release que el nombre accesible no sea vacío ni
  /// compuesto únicamente por espacios.
  AsgIconTile.interactive({
    super.key,
    required this.icon,
    required String this.semanticLabel,
    required VoidCallback this.onTap,
    this.color = AsgColors.brandPrimary,
    this.backgroundColor,
    this.surfaceColor = AsgColors.surfaceDefault,
    this.minContrast = 4.5,
    this.containerSize = 44,
    this.iconSize = 22,
    this.borderRadius = AsgRadii.sm,
  }) {
    _validateInteractiveLabel(semanticLabel);
  }

  static void _validateInteractiveLabel(String? label) {
    if (label == null || label.trim().isEmpty) {
      throw ArgumentError.value(
        label,
        'semanticLabel',
        'Todo AsgIconTile interactivo requiere un nombre accesible no vacío.',
      );
    }
  }

  final IconData icon;
  final Color color;
  final Color? backgroundColor;
  final Color surfaceColor;
  final double minContrast;
  final double containerSize;
  final double iconSize;
  final double borderRadius;
  final String? semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final resolvedBackground = backgroundColor ?? color.withValues(alpha: 0.12);
    final effectiveSurface = compositeOver(resolvedBackground, surfaceColor);
    final resolvedIconColor = resolveAccessibleForegroundColor(
      preferred: color,
      background: effectiveSurface,
      minContrast: minContrast,
      baseCanvas: surfaceColor,
    );
    final cleanLabel = semanticLabel?.trim();
    final hasLabel = cleanLabel != null && cleanLabel.isNotEmpty;

    final visualTile = Container(
      width: containerSize,
      height: containerSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: resolvedBackground,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(icon, color: resolvedIconColor, size: iconSize),
    );

    if (onTap != null) {
      _validateInteractiveLabel(semanticLabel);
      final hitSize = math.max(containerSize, AsgShadows.minTouchTarget);
      return Semantics(
        button: true,
        enabled: true,
        label: cleanLabel,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          heightFactor: 1,
          child: SizedBox(
            width: hitSize,
            height: hitSize,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(borderRadius),
                onTap: onTap,
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: ExcludeSemantics(child: visualTile),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (hasLabel) {
      return Semantics(
        label: cleanLabel,
        excludeSemantics: true,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          heightFactor: 1,
          child: visualTile,
        ),
      );
    }

    return ExcludeSemantics(
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: visualTile,
      ),
    );
  }
}

/// Campo de texto institucional reutilizable con etiqueta externa persistente,
/// indicador de obligatoriedad, ayuda y validadores accesibles.
class AsgTextField extends StatelessWidget {
  const AsgTextField({
    super.key,
    required this.label,
    this.controller,
    this.focusNode,
    this.initialValue,
    this.requiredField = false,
    this.hintText,
    this.helperText,
    this.errorText,
    this.prefixIcon,
    this.suffixIcon,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.obscureText = false,
    this.enabled = true,
    this.readOnly = false,
    this.maxLines = 1,
    this.minLines,
    this.validator,
    this.onChanged,
    this.onFieldSubmitted,
  });

  final String label;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? initialValue;
  final bool requiredField;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final bool obscureText;
  final bool enabled;
  final bool readOnly;
  final int maxLines;
  final int? minLines;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;

  @override
  Widget build(BuildContext context) {
    final displayLabel = requiredField ? '$label *' : label;
    final accessibleLabel = requiredField ? '$label, obligatorio' : label;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Text(
            displayLabel,
            style: const TextStyle(
              color: AsgColors.textPrimary,
              fontSize: AsgTypography.bodySecondarySize,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: AsgSpacing.sm),
        Semantics(
          label: accessibleLabel,
          child: TextFormField(
            controller: controller,
            focusNode: focusNode,
            initialValue: controller == null ? initialValue : null,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            textCapitalization: textCapitalization,
            autofillHints: autofillHints,
            obscureText: obscureText,
            enabled: enabled,
            readOnly: readOnly,
            maxLines: maxLines,
            minLines: minLines,
            validator: validator,
            onChanged: onChanged,
            onFieldSubmitted: onFieldSubmitted,
            decoration: InputDecoration(
              hintText: hintText,
              helperText: helperText,
              errorText: errorText,
              prefixIcon: prefixIcon,
              suffixIcon: suffixIcon,
            ),
          ),
        ),
      ],
    );
  }
}

/// Encabezado institucional adaptable por pantalla.
class AsgPageHeader extends StatelessWidget {
  const AsgPageHeader({
    super.key,
    required this.title,
    this.eyebrow,
    this.eyebrowIcon,
    this.subtitle,
    this.icon,
    this.trailing,
  });

  final String title;
  final String? eyebrow;
  final IconData? eyebrowIcon;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          AsgIconTile(icon: icon!),
          const SizedBox(width: AsgSpacing.md),
        ],
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final titleStyle =
                  constraints.maxWidth >= AsgBreakpoints.compactMax
                      ? AsgTypography.titleLarge
                      : AsgTypography.titleCompact;

              return Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AsgSpacing.md,
                runSpacing: AsgSpacing.sm,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (eyebrow != null && eyebrow!.trim().isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AsgSpacing.md,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AsgColors.eyebrowSurface,
                            borderRadius: BorderRadius.circular(AsgRadii.sm),
                            border: Border.all(color: AsgColors.eyebrowBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (eyebrowIcon != null) ...[
                                Icon(
                                  eyebrowIcon,
                                  size: 14,
                                  color: AsgColors.actionSuccess,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Flexible(
                                child: Text(
                                  eyebrow!.toUpperCase(),
                                  style: const TextStyle(
                                    color: AsgColors.actionSuccess,
                                    fontSize: AsgTypography.metadataSize,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.md),
                      ],
                      Text(title, style: titleStyle),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: AsgSpacing.xs),
                        Text(subtitle!, style: AsgTypography.bodySecondary),
                      ],
                    ],
                  ),
                  if (trailing != null) trailing!,
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Título de sección con jerarquía institucional y acciones adaptativas.
class AsgSectionHeader extends StatelessWidget {
  const AsgSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final hasBoundedWidth = constraints.hasBoundedWidth;
        final content = Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AsgSpacing.md,
          runSpacing: AsgSpacing.xs,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: AsgTypography.section),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: AsgTypography.bodySecondary),
                ],
              ],
            ),
            if (trailing != null) trailing!,
          ],
        );

        if (!hasBoundedWidth) return content;
        return SizedBox(width: constraints.maxWidth, child: content);
      },
    );
  }
}

/// Pill dinámico de nivel de madurez (`BUG-MOB-004`): utiliza `maturity_color`
/// separado del color del ámbito para mantener contraste y coherencia con la Web.
class AsgMaturityBadge extends StatelessWidget {
  const AsgMaturityBadge({
    super.key,
    required this.label,
    this.colorHex,
    this.onDarkBackground = false,
  });

  final String label;
  final String? colorHex;
  final bool onDarkBackground;

  @override
  Widget build(BuildContext context) {
    final baseColor = parseAsgColor(
      colorHex,
      fallback: AsgColors.actionSuccess,
    );
    final fillColor =
        onDarkBackground
            ? Colors.white.withValues(alpha: 0.14)
            : baseColor.withValues(alpha: 0.09);
    final borderColor =
        onDarkBackground
            ? baseColor.withValues(alpha: 0.7)
            : baseColor.withValues(alpha: 0.24);
    final textColor =
        onDarkBackground ? AsgColors.textInverse : darkenAsgColor(baseColor);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(AsgRadii.pill),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: baseColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: textColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Indicador circular institucional de puntuación global (/10).
class AsgScoreGauge extends StatelessWidget {
  const AsgScoreGauge({
    super.key,
    required this.score,
    this.size = 92,
    this.progressColor = AsgColors.gaugeAccent,
    this.trackColor = const Color(0x38FFFFFF),
    this.textColor = AsgColors.textInverse,
  });

  final double score;
  final double size;
  final Color progressColor;
  final Color trackColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final normalized = (score / 10).clamp(0.0, 1.0);
    return Semantics(
      label: 'Puntuación ${score.toStringAsFixed(1)} de 10',
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ScoreGaugePainter(
            progress: normalized,
            progressColor: progressColor,
            trackColor: trackColor,
            strokeWidth: size * 0.1,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  score.toStringAsFixed(1),
                  style: TextStyle(
                    color: textColor,
                    fontSize: size * 0.27,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '/ 10',
                  style: TextStyle(
                    color: textColor.withValues(alpha: 0.78),
                    fontSize: size * 0.13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScoreGaugePainter extends CustomPainter {
  const _ScoreGaugePainter({
    required this.progress,
    required this.progressColor,
    required this.trackColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color progressColor;
  final Color trackColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final trackPaint =
        Paint()
          ..color = trackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0) {
      final arcPaint =
          Paint()
            ..color = progressColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth
            ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScoreGaugePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.progressColor != progressColor ||
        oldDelegate.trackColor != trackColor;
  }
}

/// Tarjeta hero institucional compartida por Inicio y Análisis ASG.
class AsgGlobalHeroCard extends StatelessWidget {
  const AsgGlobalHeroCard({
    super.key,
    required this.result,
    this.periodLabel,
    this.trailingAction,
  });

  final EvaluationResult result;
  final String? periodLabel;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      decoration: BoxDecoration(
        gradient: AsgGradients.heroCard,
        borderRadius: BorderRadius.circular(AsgRadii.dialog),
        boxShadow: [
          BoxShadow(
            color: AsgColors.brandPrimary.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isVeryNarrow = constraints.maxWidth < 235;
          final isCompactCard = constraints.maxWidth < 340;
          final badgeBlock = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Image.asset(
                    'assets/images/logo_white.png',
                    height: 20,
                    errorBuilder:
                        (_, __, ___) => const Icon(
                          Icons.eco_rounded,
                          color: AsgColors.gaugeAccent,
                          size: 20,
                        ),
                  ),
                  const SizedBox(width: AsgSpacing.sm),
                  const Expanded(
                    child: Text(
                      'Desempeño global ASG',
                      style: TextStyle(
                        color: AsgColors.surfaceBlueSoft,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AsgSpacing.sm),
              AsgMaturityBadge(
                label: 'Madurez: ${result.globalMaturityLevel}',
                colorHex: result.globalMaturityColor,
                onDarkBackground: true,
              ),
              if (periodLabel != null && periodLabel!.isNotEmpty) ...[
                const SizedBox(height: AsgSpacing.sm),
                Text(
                  periodLabel!,
                  style: const TextStyle(
                    color: AsgColors.surfaceBlueSoft,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (result.methodologyVersion != null &&
                  result.methodologyVersion!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  'Metodología ${result.methodologyVersion}',
                  style: TextStyle(
                    color: AsgColors.surfaceBlueSoft.withValues(alpha: 0.8),
                    fontSize: 11.5,
                  ),
                ),
              ],
              if (trailingAction != null) ...[
                const SizedBox(height: AsgSpacing.md),
                trailingAction!,
              ],
            ],
          );

          final gauge = AsgScoreGauge(
            score: result.globalScore,
            size: isCompactCard ? 76 : 94,
          );

          if (isVeryNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                badgeBlock,
                const SizedBox(height: AsgSpacing.md),
                Center(child: gauge),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: badgeBlock),
              const SizedBox(width: AsgSpacing.md),
              gauge,
            ],
          );
        },
      ),
    );
  }
}

/// Tarjeta KPI de ámbito ASG con color de ámbito separado de `AsgMaturityBadge`.
class AsgAmbitMetricCard extends StatelessWidget {
  const AsgAmbitMetricCard({
    super.key,
    required this.ambit,
    this.feedbackSummary,
    this.onTap,
  });

  final ResultAmbit ambit;
  final String? feedbackSummary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ambitColor = parseAsgColor(ambit.color);
    final ambitInk = darkenAsgColor(ambitColor, 0.35);
    final ratio = (ambit.score / 10).clamp(0.0, 1.0);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(AsgRadii.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: ambitColor.withValues(alpha: 0.14),
                    child: Text(
                      ambit.letter,
                      style: TextStyle(
                        color: ambitInk,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: AsgSpacing.sm),
                  Expanded(
                    child: Text(
                      ambit.ambitName,
                      style: const TextStyle(
                        color: AsgColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: AsgSpacing.sm),
                  RichText(
                    text: TextSpan(
                      children: [
                        TextSpan(
                          text: ambit.score.toStringAsFixed(1),
                          style: TextStyle(
                            color: ambitInk,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const TextSpan(
                          text: '/10',
                          style: TextStyle(
                            color: AsgColors.textMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AsgSpacing.sm),
              ClipRRect(
                borderRadius: BorderRadius.circular(AsgRadii.pill),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 8,
                  backgroundColor: AsgColors.trackBackground,
                  valueColor: AlwaysStoppedAnimation<Color>(ambitColor),
                ),
              ),
              const SizedBox(height: AsgSpacing.sm),
              AsgMaturityBadge(
                label: ambit.maturityLevel,
                colorHex: ambit.maturityColor,
              ),
              if (feedbackSummary != null && feedbackSummary!.isNotEmpty) ...[
                const SizedBox(height: AsgSpacing.sm),
                Text(
                  feedbackSummary!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AsgColors.textSecondary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Contenedor estándar para gráficas institucionales.
class AsgChartCard extends StatelessWidget {
  const AsgChartCard({
    super.key,
    required this.title,
    this.subtitle,
    this.legend,
    required this.chart,
  });

  final String title;
  final String? subtitle;
  final Widget? legend;
  final Widget chart;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                subtitle!,
                style: const TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: 12.5,
                ),
              ),
            ],
            if (legend != null) ...[
              const SizedBox(height: AsgSpacing.sm),
              legend!,
            ],
            const SizedBox(height: AsgSpacing.md),
            chart,
          ],
        ),
      ),
    );
  }
}

/// Placeholder liviano para estados de carga sin bloquear la interfaz.
class AsgSkeletonList extends StatelessWidget {
  const AsgSkeletonList({super.key, this.itemCount = 3});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(
        itemCount,
        (index) => Padding(
          padding: const EdgeInsets.only(bottom: AsgSpacing.md),
          child: Container(
            height: index == 0 ? 124 : 88,
            decoration: BoxDecoration(
              color: AsgColors.surfaceDefault,
              borderRadius: BorderRadius.circular(AsgRadii.card),
              border: Border.all(color: AsgColors.borderSubtle),
            ),
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 150,
                  height: 14,
                  decoration: BoxDecoration(
                    color: AsgColors.trackBackground,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  height: 10,
                  decoration: BoxDecoration(
                    color: AsgColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
