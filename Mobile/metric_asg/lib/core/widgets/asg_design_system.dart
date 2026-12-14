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
      final hitSize = math.max(containerSize, AsgInteraction.minTouchTarget);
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
    this.labelIcon,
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
  final IconData? labelIcon;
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
          child: _AsgExternalFieldLabel(label: displayLabel, icon: labelIcon),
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
              fillColor: enabled ? null : AsgColors.surfaceMuted,
            ),
          ),
        ),
      ],
    );
  }
}

/// Selector institucional genérico con etiqueta externa persistente, soporte
/// para valores nulos, opciones largas, tipografía ampliada y objetivo táctil
/// mínimo de 48 dp.
class AsgSelectField<T> extends StatelessWidget {
  final bool compact;
  const AsgSelectField({
    this.compact = false,
    super.key,
    required this.label,
    required this.items,
    this.value,
    this.onChanged,
    this.labelIcon,
    this.requiredField = false,
    this.hintText,
    this.helperText,
    this.errorText,
    this.prefixIcon,
    this.focusNode,
    this.enabled = true,
    this.validator,
    this.autovalidateMode,
    this.selectedItemBuilder,
    this.menuMaxHeight,
  });

  final String label;
  final List<DropdownMenuItem<T>> items;
  final T? value;
  final ValueChanged<T?>? onChanged;
  final IconData? labelIcon;
  final bool requiredField;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final Widget? prefixIcon;
  final FocusNode? focusNode;
  final bool enabled;
  final FormFieldValidator<T>? validator;
  final AutovalidateMode? autovalidateMode;
  final DropdownButtonBuilder? selectedItemBuilder;
  final double? menuMaxHeight;

  @override
  Widget build(BuildContext context) {
    final effectiveEnabled = enabled && onChanged != null;
    final displayLabel = requiredField ? '$label *' : label;
    final accessibleLabel = requiredField ? '$label, obligatorio' : label;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final verticalPadding = textScale <= 1.25 ? AsgSpacing.xs : AsgSpacing.md;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: _AsgExternalFieldLabel(label: displayLabel, icon: labelIcon),
        ),
        const SizedBox(height: AsgSpacing.sm),
        Semantics(
          label: accessibleLabel,
          enabled: effectiveEnabled,
          child: DropdownButtonFormField<T>(
            value: value,
            items: items,
            selectedItemBuilder: selectedItemBuilder,
            onChanged: effectiveEnabled ? onChanged : null,
            focusNode: focusNode,
            validator: validator,
            autovalidateMode: autovalidateMode,
            isExpanded: true,
            isDense: false,
            itemHeight: null,
            menuMaxHeight: menuMaxHeight,
            dropdownColor: AsgColors.surfaceDefault,
            borderRadius: BorderRadius.circular(AsgRadii.sm),
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              color:
                  effectiveEnabled
                      ? AsgColors.iconMuted
                      : AsgColors.placeholder,
            ),
            style: TextStyle(
              color:
                  effectiveEnabled
                      ? AsgColors.textPrimary
                      : AsgColors.textMuted,
              fontSize: AsgTypography.bodyPrimarySize,
              fontWeight: FontWeight.w400,
              height: 1.4,
            ),
            hint:
                hintText != null
                    ? Text(
                      hintText!,
                      style: const TextStyle(
                        color: AsgColors.placeholder,
                        fontSize: AsgTypography.bodySecondarySize,
                      ),
                    )
                    : null,
            decoration: InputDecoration(
              enabled: effectiveEnabled,
              contentPadding:
                  compact
                      ? EdgeInsets.symmetric(
                        horizontal: AsgSpacing.lg,
                        vertical: verticalPadding,
                      )
                      : null,
              helperText: helperText,
              helperMaxLines: 3,
              errorText: errorText,
              errorMaxLines: 3,
              prefixIcon: prefixIcon,
              fillColor:
                  effectiveEnabled
                      ? AsgColors.surfaceDefault
                      : AsgColors.surfaceMuted,
              constraints: const BoxConstraints(
                minHeight: AsgInteraction.minTouchTarget,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AsgExternalFieldLabel extends StatelessWidget {
  const _AsgExternalFieldLabel({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: const TextStyle(
        color: AsgColors.textPrimary,
        fontSize: AsgTypography.bodySecondarySize,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
    );
    if (icon == null) {
      return text;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: AsgColors.iconMuted),
        ),
        const SizedBox(width: AsgSpacing.sm),
        Expanded(child: text),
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

/// Resuelve el icono semántico institucional de un ámbito ASG a partir de los
/// campos reales del modelo ([letter] y [name]), sin depender de IDs fijos.
IconData resolveAsgAmbitIcon({String? letter, String? name}) {
  switch ((letter ?? '').trim().toUpperCase()) {
    case 'A':
    case 'E':
      return Icons.park_outlined;
    case 'S':
      return Icons.groups_outlined;
    case 'G':
      return Icons.account_balance_outlined;
  }

  final normalizedName = (name ?? '').trim().toLowerCase();
  if (normalizedName.contains('ambient') ||
      normalizedName.contains('ecolog') ||
      normalizedName.contains('entorno')) {
    return Icons.park_outlined;
  }
  if (normalizedName.contains('social') ||
      normalizedName.contains('person') ||
      normalizedName.contains('comunidad')) {
    return Icons.groups_outlined;
  }
  if (normalizedName.contains('gobern') ||
      normalizedName.contains('gobierno') ||
      normalizedName.contains('ética') ||
      normalizedName.contains('etica')) {
    return Icons.account_balance_outlined;
  }
  return Icons.bar_chart_rounded;
}

/// Valida en capa de presentación si una puntuación oficial ASG es finita y
/// se encuentra comprendida dentro del rango oficial `[0.0, 10.0]`.
bool isValidAsgScore(double? score) {
  return score != null && score.isFinite && score >= 0.0 && score <= 10.0;
}

/// Colores efectivos resueltos para [AsgMaturityBadge] sobre su superficie real.
class AsgMaturityBadgePalette {
  const AsgMaturityBadgePalette({
    required this.effectiveSurface,
    required this.fillColor,
    required this.borderColor,
    required this.textColor,
    required this.dotColor,
  });

  final Color effectiveSurface;
  final Color fillColor;
  final Color borderColor;
  final Color textColor;
  final Color dotColor;
}

/// Calcula los colores de primer plano y superficie de [AsgMaturityBadge]
/// asegurando contraste >= 4.5:1 para texto normal y >= 3:1 para el indicador
/// gráfico sin alterar el dato metodológico recibido del servidor.
///
/// En la variante oscura (`onDarkBackground: true`), compone explícitamente
/// una superficie opaca (`fillColor.a == 1.0`) para garantizar contraste
/// determinista e invariante sobre el gradiente institucional de
/// [AsgGlobalHeroCard] (`#00245D` a `#123D73`).
AsgMaturityBadgePalette resolveAsgMaturityBadgePalette({
  required String? colorHex,
  required bool onDarkBackground,
  Color? surfaceColor,
}) {
  final baseCanvas =
      surfaceColor ??
      (onDarkBackground ? AsgColors.brandPrimary : AsgColors.surfaceDefault);
  final rawAccent = parseAsgColor(colorHex, fallback: AsgColors.placeholder);
  final opaqueAccent = compositeOver(rawAccent, baseCanvas);

  final Color fillColor;
  final Color effectiveSurface;
  if (onDarkBackground) {
    final tinted = opaqueAccent.withValues(alpha: 0.16);
    final lifted = Colors.white.withValues(alpha: 0.12);
    final blendedOverlay = Color.alphaBlend(tinted, lifted);
    fillColor = compositeOver(blendedOverlay, baseCanvas);
    effectiveSurface = fillColor;
  } else {
    fillColor = opaqueAccent.withValues(alpha: 0.09);
    effectiveSurface = compositeOver(fillColor, baseCanvas);
  }

  final preferredText =
      onDarkBackground
          ? Color.lerp(opaqueAccent, AsgColors.textInverse, 0.80) ??
              AsgColors.textInverse
          : opaqueAccent;

  final textColor = resolveAccessibleForegroundColor(
    preferred: preferredText,
    background: effectiveSurface,
    minContrast: 4.5,
    darkFallback: AsgColors.textPrimary,
    lightFallback: AsgColors.textInverse,
    baseCanvas: effectiveSurface,
  );

  final dotColor = resolveAccessibleForegroundColor(
    preferred: opaqueAccent,
    background: effectiveSurface,
    minContrast: 3.0,
    darkFallback: AsgColors.textPrimary,
    lightFallback: AsgColors.textInverse,
    baseCanvas: effectiveSurface,
  );

  final borderColor =
      onDarkBackground
          ? dotColor.withValues(alpha: 0.45)
          : opaqueAccent.withValues(alpha: 0.24);

  return AsgMaturityBadgePalette(
    effectiveSurface: effectiveSurface,
    fillColor: fillColor,
    borderColor: borderColor,
    textColor: textColor,
    dotColor: dotColor,
  );
}

/// Pill dinámico de nivel de madurez (`BUG-MOB-004`): utiliza `maturity_color`
/// separado del color del ámbito con contraste verificado sobre la superficie
/// efectiva y soporte multilínea para etiquetas largas.
class AsgMaturityBadge extends StatelessWidget {
  const AsgMaturityBadge({
    super.key,
    required this.label,
    this.colorHex,
    this.onDarkBackground = false,
    this.surfaceColor,
  });

  final String label;
  final String? colorHex;
  final bool onDarkBackground;
  final Color? surfaceColor;

  @override
  Widget build(BuildContext context) {
    final palette = resolveAsgMaturityBadgePalette(
      colorHex: colorHex,
      onDarkBackground: onDarkBackground,
      surfaceColor: surfaceColor,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: palette.fillColor,
        borderRadius: BorderRadius.circular(AsgRadii.pill),
        border: Border.all(color: palette.borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: palette.dotColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: TextStyle(
                color: palette.textColor,
                fontSize: AsgTypography.metadataSize,
                fontWeight: FontWeight.w700,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Indicador circular institucional de puntuación global (/10).
///
/// En su configuración por defecto conserva la presentación numérica interior
/// para compatibilidad con pantallas existentes. Use [AsgScoreGauge.brand] para
/// la composición institucional del Dashboard con isotipo central y puntuación
/// principal fuera del anillo.
class AsgScoreGauge extends StatelessWidget {
  const AsgScoreGauge({
    super.key,
    required this.score,
    this.size = 92,
    this.progressColor = AsgColors.gaugeAccent,
    this.trackColor = const Color(0x38FFFFFF),
    this.textColor = AsgColors.textInverse,
    this.strokeWidth,
    this.centerWidget,
    this.showScoreText = true,
    this.decorative = false,
  });

  /// Variante institucional del Dashboard con anillo de progreso y el isotipo
  /// original (`assets/images/logo_white.png`) tintado en acento institucional.
  factory AsgScoreGauge.brand({
    Key? key,
    required double score,
    double size = 104,
    Color progressColor = AsgColors.gaugeAccent,
    Color trackColor = const Color(0x26FFFFFF),
    Color brandTintColor = AsgColors.gaugeAccent,
    double? strokeWidth,
    bool decorative = true,
  }) {
    return AsgScoreGauge(
      key: key,
      score: score,
      size: size,
      progressColor: progressColor,
      trackColor: trackColor,
      strokeWidth: strokeWidth ?? math.max(6.0, size * 0.065),
      showScoreText: false,
      decorative: decorative,
      centerWidget: Image.asset(
        'assets/images/logo_white.png',
        width: size * 0.46,
        height: size * 0.46,
        fit: BoxFit.contain,
        color: brandTintColor,
        colorBlendMode: BlendMode.srcIn,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  final double score;
  final double size;
  final Color progressColor;
  final Color trackColor;
  final Color textColor;
  final double? strokeWidth;
  final Widget? centerWidget;
  final bool showScoreText;
  final bool decorative;

  @override
  Widget build(BuildContext context) {
    final hasValidScore = isValidAsgScore(score);
    final normalized = hasValidScore ? (score / 10.0) : 0.0;

    Widget buildGauge({required double effectiveSize, required Widget inner}) {
      final resolvedStrokeWidth = strokeWidth ?? (effectiveSize * 0.1);
      final paintedGauge = SizedBox(
        width: effectiveSize,
        height: effectiveSize,
        child: CustomPaint(
          painter: AsgScoreGaugePainter(
            progress: normalized,
            progressColor: progressColor,
            trackColor: trackColor,
            strokeWidth: resolvedStrokeWidth,
            showTrack: hasValidScore,
          ),
          child: Center(child: inner),
        ),
      );

      if (decorative) {
        return ExcludeSemantics(child: paintedGauge);
      }

      final semanticLabel =
          hasValidScore
              ? 'Puntuación ${score.toStringAsFixed(1)} de 10'
              : 'Puntuación no disponible';
      return Semantics(
        label: semanticLabel,
        excludeSemantics: true,
        child: paintedGauge,
      );
    }

    if (centerWidget != null || !showScoreText) {
      return buildGauge(
        effectiveSize: size,
        inner:
            hasValidScore
                ? (centerWidget ?? const SizedBox.shrink())
                : const SizedBox.shrink(),
      );
    }

    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final rawEffectiveSize = textScale > 1.05 ? size * textScale : size;
        final effectiveSize =
            constraints.hasBoundedWidth
                ? math.min(rawEffectiveSize, constraints.maxWidth)
                : rawEffectiveSize;
        final scoreText = hasValidScore ? score.toStringAsFixed(1) : 'N/D';
        final innerChild = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              scoreText,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: textColor,
                fontSize: size * 0.27,
                fontWeight: FontWeight.w800,
                height: 1.0,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (hasValidScore) ...[
              const SizedBox(height: 2),
              Text(
                '/ 10',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textColor.withValues(alpha: 0.78),
                  fontSize: size * 0.13,
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                ),
              ),
            ],
          ],
        );
        return buildGauge(effectiveSize: effectiveSize, inner: innerChild);
      },
    );
  }
}

/// Pintor del indicador circular de [AsgScoreGauge].
@visibleForTesting
class AsgScoreGaugePainter extends CustomPainter {
  const AsgScoreGaugePainter({
    required this.progress,
    required this.progressColor,
    required this.trackColor,
    required this.strokeWidth,
    this.showTrack = true,
  });

  final double progress;
  final Color progressColor;
  final Color trackColor;
  final double strokeWidth;
  final bool showTrack;

  @override
  void paint(Canvas canvas, Size size) {
    if (!showTrack) {
      return;
    }

    final center = size.center(Offset.zero);
    final radius = math.max(
      0.0,
      (math.min(size.width, size.height) - strokeWidth) / 2,
    );

    final trackPaint =
        Paint()
          ..color = trackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0 && radius > 0) {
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
  bool shouldRepaint(covariant AsgScoreGaugePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.progressColor != progressColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.showTrack != showTrack;
  }
}

/// Variantes de presentación para [AsgGlobalHeroCard].
enum AsgGlobalHeroVariant { standard, dashboard }

/// Tarjeta hero institucional compartida por Inicio y Análisis ASG.
class AsgGlobalHeroCard extends StatelessWidget {
  const AsgGlobalHeroCard({
    super.key,
    required this.result,
    this.periodLabel,
    this.trailingAction,
    this.variant = AsgGlobalHeroVariant.standard,
    this.title = 'Desempeño global ASG',
    this.maxWidthHint,
    this.footerContent,
  });

  final EvaluationResult result;
  final String? periodLabel;
  final Widget? trailingAction;
  final AsgGlobalHeroVariant variant;
  final String title;
  final double? maxWidthHint;
  final Widget? footerContent;

  @override
  Widget build(BuildContext context) {
    if (variant == AsgGlobalHeroVariant.dashboard) {
      return _buildDashboardVariant(context);
    }
    return _buildStandardVariant(context);
  }

  Widget _buildDashboardVariant(BuildContext context) {
    final globalScore = result.globalScore;
    final hasValidScore = globalScore != null && isValidAsgScore(globalScore);
    final formattedScore =
        hasValidScore ? globalScore.toStringAsFixed(1) : 'N/D';
    final maturityLabel =
        result.globalMaturityLevel.trim().isNotEmpty
            ? result.globalMaturityLevel
            : 'No disponible';
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    Widget buildBody(double maxWidth) {
      final isCompactCard = maxWidth < 330;
      final gaugeSize = isCompactCard ? 88.0 : 104.0;
      final stackGauge = maxWidth < 250 || (textScale > 1.6 && maxWidth < 360);
      final scoreFontSize = isCompactCard ? 40.0 : 44.0;

      final scoreBlock = Semantics(
        label:
            hasValidScore
                ? 'Puntuación global $formattedScore de 10'
                : 'Puntuación global no disponible',
        excludeSemantics: true,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: AsgSpacing.xs,
          runSpacing: 2,
          children: [
            Text(
              formattedScore,
              style: TextStyle(
                color: AsgColors.textInverse,
                fontSize: scoreFontSize,
                fontWeight: FontWeight.w700,
                height: 1.05,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (hasValidScore)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text(
                  '/10',
                  style: TextStyle(
                    color: AsgColors.surfaceBlueSoft,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    height: 1.1,
                  ),
                ),
              ),
          ],
        ),
      );

      final infoColumn = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AsgColors.surfaceBlueSoft,
              fontSize: AsgTypography.bodySecondarySize,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: AsgSpacing.sm),
          scoreBlock,
          const SizedBox(height: AsgSpacing.sm),
          if (footerContent != null)
            footerContent!
          else ...[
            const Text(
              'Nivel de madurez',
              style: TextStyle(
                color: AsgColors.surfaceBlueSoft,
                fontSize: AsgTypography.metadataSize,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            AsgMaturityBadge(
              label: maturityLabel,
              colorHex: result.globalMaturityColor,
              onDarkBackground: true,
            ),
          ],
          if (periodLabel != null && periodLabel!.isNotEmpty) ...[
            const SizedBox(height: AsgSpacing.sm),
            Text(
              periodLabel!,
              style: const TextStyle(
                color: AsgColors.surfaceBlueSoft,
                fontSize: AsgTypography.metadataSize,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (result.methodologyVersion != null &&
              result.methodologyVersion!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Metodología ${result.methodologyVersion}',
              style: TextStyle(
                color: AsgColors.surfaceBlueSoft.withValues(alpha: 0.85),
                fontSize: AsgTypography.metadataSize,
              ),
            ),
          ],
        ],
      );

      final Widget mainSection;
      if (globalScore == null || !isValidAsgScore(globalScore)) {
        mainSection = infoColumn;
      } else {
        final gauge = AsgScoreGauge.brand(
          score: globalScore,
          size: gaugeSize,
          decorative: true,
        );

        mainSection =
            stackGauge
                ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    infoColumn,
                    const SizedBox(height: AsgSpacing.md),
                    Center(child: gauge),
                  ],
                )
                : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: infoColumn),
                    const SizedBox(width: AsgSpacing.md),
                    gauge,
                  ],
                );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        mainAxisSize: MainAxisSize.min,
        children: [
          mainSection,
          if (trailingAction != null) ...[
            const SizedBox(height: AsgSpacing.md),
            Divider(color: Colors.white.withValues(alpha: 0.20), height: 1),
            const SizedBox(height: AsgSpacing.md),
            trailingAction!,
          ],
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      decoration: BoxDecoration(
        gradient: AsgGradients.heroCard,
        borderRadius: BorderRadius.circular(AsgRadii.card),
        boxShadow: [
          BoxShadow(
            color: AsgColors.brandPrimary.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child:
          maxWidthHint != null
              ? buildBody(maxWidthHint!)
              : LayoutBuilder(
                builder:
                    (context, constraints) => buildBody(constraints.maxWidth),
              ),
    );
  }

  Widget _buildStandardVariant(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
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
          final isCompactCard = constraints.maxWidth < 340;
          final baseGaugeSize = isCompactCard ? 76.0 : 94.0;
          final estimatedGaugeWidth =
              textScale > 1.05 ? baseGaugeSize * textScale : baseGaugeSize;
          final isVeryNarrow =
              constraints.maxWidth < math.max(235.0, estimatedGaugeWidth + 165);
          final badgeBlock = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Image.asset(
                    'assets/images/logo_white.png',
                    height: 20,
                    excludeFromSemantics: true,
                    errorBuilder:
                        (_, __, ___) => const Icon(
                          Icons.eco_rounded,
                          color: AsgColors.gaugeAccent,
                          size: 20,
                        ),
                  ),
                  const SizedBox(width: AsgSpacing.sm),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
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

          final globalScore = result.globalScore;
          final gauge = AsgScoreGauge(
            score:
                (globalScore != null && isValidAsgScore(globalScore))
                    ? globalScore
                    : double.nan,
            size: baseGaugeSize,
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

/// Tarjeta KPI de ámbito ASG con iconografía semántica, puntuación en azul
/// institucional, barra de ámbito y `AsgMaturityBadge` independiente.
///
/// Cuando [expandVerticalDistribution] es `true` (composición horizontal
/// `fourCardRow` con altura compartida junto al hero global), distribuye el
/// espacio vertical disponible de forma equilibrada entre encabezado, bloque
/// cuantitativo (puntuación y barra) y madurez sin emplear `Spacer`, `Expanded`
/// ni alturas fijas.
class AsgAmbitMetricCard extends StatelessWidget {
  const AsgAmbitMetricCard({
    super.key,
    required this.ambit,
    this.feedbackSummary,
    this.onTap,
    this.expandVerticalDistribution = false,
    this.footerContent,
  });

  final ResultAmbit ambit;
  final String? feedbackSummary;
  final VoidCallback? onTap;
  final bool expandVerticalDistribution;
  final Widget? footerContent;

  @override
  Widget build(BuildContext context) {
    final ambitColor = parseAsgColor(ambit.color);
    final ambitIcon = resolveAsgAmbitIcon(
      letter: ambit.letter,
      name: ambit.ambitName,
    );
    final ambitScore = ambit.score;
    final hasValidScore = ambitScore != null && isValidAsgScore(ambitScore);
    final formattedScore =
        hasValidScore ? ambitScore.toStringAsFixed(1) : 'N/D';
    final ratio = hasValidScore ? (ambitScore / 10.0) : 0.0;
    final maturityLabel =
        ambit.maturityLevel.trim().isNotEmpty
            ? ambit.maturityLevel
            : 'No disponible';

    final headerSection = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        AsgIconTile(
          icon: ambitIcon,
          color: ambitColor,
          containerSize: 40,
          iconSize: 20,
        ),
        const SizedBox(width: AsgSpacing.md),
        Expanded(
          child: Text(
            ambit.ambitName,
            softWrap: true,
            style: const TextStyle(
              color: AsgColors.textPrimary,
              fontSize: AsgTypography.bodyPrimarySize,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
        ),
      ],
    );

    final scoreWidget = Semantics(
      label:
          hasValidScore
              ? 'Puntuación $formattedScore de 10'
              : 'Puntuación no disponible',
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: formattedScore,
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 28,
                fontWeight: FontWeight.w700,
                height: 1.1,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            if (hasValidScore)
              const TextSpan(
                text: ' /10',
                style: TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: AsgTypography.bodySecondarySize,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    );

    final progressBar =
        hasValidScore
            ? ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AsgRadii.pill),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 6,
                  backgroundColor: AsgColors.trackBackground,
                  valueColor: AlwaysStoppedAnimation<Color>(ambitColor),
                ),
              ),
            )
            : null;

    final maturitySection =
        footerContent ??
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Nivel de madurez',
              style: TextStyle(
                color: AsgColors.textMuted,
                fontSize: AsgTypography.metadataSize,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            AsgMaturityBadge(
              label: maturityLabel,
              colorHex: ambit.maturityColor,
            ),
            if (feedbackSummary != null && feedbackSummary!.isNotEmpty) ...[
              const SizedBox(height: AsgSpacing.md),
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
        );

    final cardContent = Padding(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      child:
          expandVerticalDistribution
              ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                mainAxisSize: MainAxisSize.max,
                children: [
                  headerSection,
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AsgSpacing.md,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        scoreWidget,
                        if (progressBar != null) ...[
                          const SizedBox(height: AsgSpacing.lg),
                          progressBar,
                        ],
                      ],
                    ),
                  ),
                  maturitySection,
                ],
              )
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  headerSection,
                  const SizedBox(height: AsgSpacing.md),
                  scoreWidget,
                  if (progressBar != null) ...[
                    const SizedBox(height: AsgSpacing.md),
                    progressBar,
                  ],
                  const SizedBox(height: AsgSpacing.md),
                  maturitySection,
                ],
              ),
    );

    return Card(
      child:
          onTap != null
              ? InkWell(
                borderRadius: BorderRadius.circular(AsgRadii.card),
                onTap: onTap,
                child: cardContent,
              )
              : cardContent,
    );
  }
}

/// Contenedor estándar para gráficas institucionales.
class AsgChartCard extends StatelessWidget {
  const AsgChartCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.legend,
    required this.chart,
    this.footer,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? legend;
  final Widget chart;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: AsgColors.brandPrimary,
                          fontSize: AsgTypography.sectionSize,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(subtitle!, style: AsgTypography.bodySecondary),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: AsgSpacing.md),
                  trailing!,
                ],
              ],
            ),
            if (legend != null) ...[
              const SizedBox(height: AsgSpacing.sm),
              legend!,
            ],
            const SizedBox(height: AsgSpacing.md),
            chart,
            if (footer != null) ...[
              const SizedBox(height: AsgSpacing.md),
              footer!,
            ],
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
