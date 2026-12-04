import 'package:flutter/material.dart';

import '../../../../app/theme/asg_tokens.dart';
import '../../../../core/widgets/asg_design_system.dart';
import '../../../analysis/models/evaluation_result.dart';

/// Gráfica horizontal institucional de desempeño por ámbito ASG (escala fija 0–10)
/// con alternativa tabular accesible desplegable equivalente a Angular.
class DashboardPerformanceChartCard extends StatefulWidget {
  const DashboardPerformanceChartCard({
    super.key,
    required this.ambits,
    this.title = 'Perfil de desempeño ASG',
    this.subtitle = 'Puntuación obtenida por ámbito en una escala de 0 a 10.',
  });

  final List<ResultAmbit> ambits;
  final String title;
  final String subtitle;

  @override
  State<DashboardPerformanceChartCard> createState() =>
      _DashboardPerformanceChartCardState();
}

class _DashboardPerformanceChartCardState
    extends State<DashboardPerformanceChartCard> {
  static const List<int> _scaleTicks = [0, 2, 4, 6, 8, 10];
  bool _showDataTable = false;

  @override
  Widget build(BuildContext context) {
    if (widget.ambits.isEmpty) {
      return const SizedBox.shrink();
    }

    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return AsgChartCard(
      title: widget.title,
      subtitle: widget.subtitle,
      trailing: const AsgIconTile(
        icon: Icons.bar_chart_rounded,
        color: AsgColors.brandPrimary,
        backgroundColor: AsgColors.surfaceBlue,
        containerSize: 44,
        iconSize: 22,
      ),
      chart: LayoutBuilder(
        builder: (context, constraints) {
          final useSideLabels =
              constraints.maxWidth >= 420 && textScale <= 1.45;
          final hasAnyValidScore = widget.ambits.any(
            (ambit) => isValidAsgScore(ambit.score),
          );
          const labelColumnWidth = 116.0;
          const valueColumnWidth = 48.0;
          const columnGap = AsgSpacing.md;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              ...widget.ambits.map(
                (ambit) => Padding(
                  padding: const EdgeInsets.only(bottom: AsgSpacing.md),
                  child: _AmbitHorizontalBarRow(
                    ambit: ambit,
                    useSideLabels: useSideLabels,
                    labelColumnWidth: labelColumnWidth,
                    valueColumnWidth: valueColumnWidth,
                    columnGap: columnGap,
                  ),
                ),
              ),
              if (hasAnyValidScore)
                Padding(
                  padding: EdgeInsets.only(
                    left: useSideLabels ? labelColumnWidth + columnGap : 0,
                    right: useSideLabels ? valueColumnWidth + columnGap : 0,
                  ),
                  child: const _FixedScaleAxis(ticks: _scaleTicks),
                ),
            ],
          );
        },
      ),
      footer: _AccessibleChartDataAlternative(
        ambits: widget.ambits,
        expanded: _showDataTable,
        onToggle: () => setState(() => _showDataTable = !_showDataTable),
      ),
    );
  }
}

class _AmbitHorizontalBarRow extends StatelessWidget {
  const _AmbitHorizontalBarRow({
    required this.ambit,
    required this.useSideLabels,
    required this.labelColumnWidth,
    required this.valueColumnWidth,
    required this.columnGap,
  });

  final ResultAmbit ambit;
  final bool useSideLabels;
  final double labelColumnWidth;
  final double valueColumnWidth;
  final double columnGap;

  @override
  Widget build(BuildContext context) {
    final ambitScore = ambit.score;
    final hasValidScore = ambitScore != null && isValidAsgScore(ambitScore);
    final ratio = hasValidScore ? (ambitScore / 10.0) : 0.0;
    final formattedScore =
        hasValidScore ? ambitScore.toStringAsFixed(1) : 'N/D';
    final barColor = parseAsgColor(ambit.color);
    final semanticSummary =
        hasValidScore
            ? '${ambit.ambitName}: $formattedScore de 10'
            : '${ambit.ambitName}: puntuación no disponible';

    final Widget barTrack =
        hasValidScore
            ? SizedBox(
              height: useSideLabels ? 26 : 20,
              child: CustomPaint(
                painter: const _HorizontalScaleGridPainter(divisions: 5),
                child: Container(
                  decoration: BoxDecoration(
                    color: AsgColors.trackBackground.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  alignment: Alignment.centerLeft,
                  child:
                      ratio > 0
                          ? FractionallySizedBox(
                            key: ValueKey(
                              'dashboard_chart_bar_${ambit.ambitId}',
                            ),
                            widthFactor: ratio,
                            heightFactor: 1.0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: barColor,
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(4),
                                  right: Radius.circular(7),
                                ),
                              ),
                            ),
                          )
                          : SizedBox.shrink(
                            key: ValueKey(
                              'dashboard_chart_bar_${ambit.ambitId}',
                            ),
                          ),
                ),
              ),
            )
            : Container(
              key: ValueKey('dashboard_chart_invalid_${ambit.ambitId}'),
              padding: const EdgeInsets.symmetric(
                horizontal: AsgSpacing.sm,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: AsgColors.surfaceMuted,
                borderRadius: BorderRadius.circular(AsgRadii.sm),
                border: Border.all(color: AsgColors.borderSubtle),
              ),
              child: const Text(
                'Puntuación no disponible',
                softWrap: true,
                style: TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: AsgTypography.metadataSize,
                  fontWeight: FontWeight.w500,
                ),
              ),
            );

    if (useSideLabels) {
      return Semantics(
        label: semanticSummary,
        excludeSemantics: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: labelColumnWidth,
              child: Text(
                ambit.ambitName,
                softWrap: true,
                style: const TextStyle(
                  color: AsgColors.textPrimary,
                  fontSize: AsgTypography.bodySecondarySize,
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                ),
              ),
            ),
            SizedBox(width: columnGap),
            Expanded(child: barTrack),
            SizedBox(width: columnGap),
            SizedBox(
              width: valueColumnWidth,
              child: Text(
                formattedScore,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: AsgTypography.bodySecondarySize,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Semantics(
      label: semanticSummary,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  ambit.ambitName,
                  softWrap: true,
                  style: const TextStyle(
                    color: AsgColors.textPrimary,
                    fontSize: AsgTypography.bodySecondarySize,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(width: AsgSpacing.sm),
              Text(
                formattedScore,
                style: const TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: AsgTypography.bodySecondarySize,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          barTrack,
        ],
      ),
    );
  }
}

class _HorizontalScaleGridPainter extends CustomPainter {
  const _HorizontalScaleGridPainter({required this.divisions});

  final int divisions;

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = AsgColors.divider
          ..strokeWidth = 1;

    for (var i = 0; i <= divisions; i++) {
      final dx = size.width * (i / divisions);
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HorizontalScaleGridPainter oldDelegate) =>
      oldDelegate.divisions != divisions;
}

class _FixedScaleAxis extends StatelessWidget {
  const _FixedScaleAxis({required this.ticks});

  final List<int> ticks;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children:
            ticks
                .map(
                  (tick) => Text(
                    '$tick',
                    style: const TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: AsgTypography.metadataSize,
                      fontWeight: FontWeight.w500,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                )
                .toList(),
      ),
    );
  }
}

class _AccessibleChartDataAlternative extends StatelessWidget {
  const _AccessibleChartDataAlternative({
    required this.ambits,
    required this.expanded,
    required this.onToggle,
  });

  final List<ResultAmbit> ambits;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final toggleLabel =
        expanded
            ? 'Ocultar datos de la gráfica'
            : 'Consultar datos de la gráfica';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1),
        const SizedBox(height: AsgSpacing.md),
        Semantics(
          button: true,
          expanded: expanded,
          label: toggleLabel,
          child: Material(
            color: expanded ? AsgColors.surfaceBlue : AsgColors.surfaceTintBlue,
            borderRadius: BorderRadius.circular(AsgRadii.sm),
            child: InkWell(
              borderRadius: BorderRadius.circular(AsgRadii.sm),
              onTap: onToggle,
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: AsgShadows.minTouchTarget,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AsgSpacing.md,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AsgRadii.sm),
                  border: Border.all(color: AsgColors.borderBlueSubtle),
                ),
                child: Row(
                  children: [
                    const ExcludeSemantics(
                      child: AsgIconTile(
                        icon: Icons.table_chart_outlined,
                        color: AsgColors.brandPrimary,
                        backgroundColor: AsgColors.surfaceBlue,
                        surfaceColor: AsgColors.surfaceTintBlue,
                        containerSize: 32,
                        iconSize: 16,
                      ),
                    ),
                    const SizedBox(width: AsgSpacing.sm),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Text(
                          toggleLabel,
                          softWrap: true,
                          style: const TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: AsgTypography.bodySecondarySize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AsgSpacing.sm),
                    ExcludeSemantics(
                      child: Icon(
                        expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: AsgColors.brandPrimary,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: AsgSpacing.md),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AsgRadii.sm),
              border: Border.all(color: AsgColors.divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AsgSpacing.md,
                    vertical: 10,
                  ),
                  decoration: const BoxDecoration(
                    color: AsgColors.surfaceTintBlue,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(AsgRadii.sm - 1),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          'Ámbito',
                          style: TextStyle(
                            color: AsgColors.textMuted,
                            fontSize: AsgTypography.bodySecondarySize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          'Puntuación',
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: AsgColors.textMuted,
                            fontSize: AsgTypography.bodySecondarySize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                for (var i = 0; i < ambits.length; i++) ...[
                  Builder(
                    builder: (context) {
                      final score = ambits[i].score;
                      final hasValid = score != null && isValidAsgScore(score);
                      final scoreText =
                          hasValid ? '${score.toStringAsFixed(1)} / 10' : 'N/D';
                      final semanticScore =
                          hasValid
                              ? '${ambits[i].ambitName}: ${score.toStringAsFixed(1)} de 10'
                              : '${ambits[i].ambitName}: puntuación no disponible';
                      return Semantics(
                        label: semanticScore,
                        excludeSemantics: true,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AsgSpacing.md,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            border:
                                i == ambits.length - 1
                                    ? null
                                    : const Border(
                                      bottom: BorderSide(
                                        color: AsgColors.divider,
                                      ),
                                    ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: Text(
                                  ambits[i].ambitName,
                                  softWrap: true,
                                  style: const TextStyle(
                                    color: AsgColors.brandPrimary,
                                    fontSize: AsgTypography.bodySecondarySize,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AsgSpacing.sm),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  scoreText,
                                  textAlign: TextAlign.end,
                                  style: const TextStyle(
                                    color: AsgColors.brandPrimary,
                                    fontSize: AsgTypography.bodySecondarySize,
                                    fontWeight: FontWeight.w500,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
