import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../models/analysis_models.dart';
import '../models/evaluation_result.dart';

class AnalysisAmbitCharts extends StatelessWidget {
  const AnalysisAmbitCharts({super.key, required this.ambits});

  final List<ResultAmbit> ambits;

  @override
  Widget build(BuildContext context) {
    if (ambits.isEmpty) return const SizedBox.shrink();

    final barCard = AsgChartCard(
      title: 'Puntuación por ámbito',
      subtitle: 'Desempeño oficial en escala 0 a 10 puntos.',
      legend: Wrap(
        spacing: AsgSpacing.md,
        runSpacing: 4,
        children:
            ambits
                .map(
                  (a) => _LegendChip(
                    color: parseAsgColor(a.color),
                    label: '${a.letter} · ${a.ambitName}',
                  ),
                )
                .toList(),
      ),
      chart: SizedBox(
        height: 190,
        child: BarChart(
          BarChartData(
            minY: 0,
            maxY: 10,
            gridData: FlGridData(
              show: true,
              horizontalInterval: 2,
              drawVerticalLine: false,
              getDrawingHorizontalLine:
                  (_) => const FlLine(
                    color: AsgColors.borderSubtle,
                    strokeWidth: 1,
                  ),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 28,
                  interval: 2,
                  getTitlesWidget:
                      (v, _) => Text(
                        v.toInt().toString(),
                        style: const TextStyle(
                          color: AsgColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 32,
                  getTitlesWidget: (v, _) {
                    final i = v.toInt();
                    if (i < 0 || i >= ambits.length) {
                      return const SizedBox.shrink();
                    }
                    final item = ambits[i];
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        item.letter,
                        style: TextStyle(
                          color: darkenAsgColor(parseAsgColor(item.color)),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            barGroups: List.generate(ambits.length, (i) {
              final item = ambits[i];
              return BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: item.score.clamp(0, 10),
                    color: parseAsgColor(item.color),
                    width: 28,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(6),
                    ),
                    backDrawRodData: BackgroundBarChartRodData(
                      show: true,
                      toY: 10,
                      color: AsgColors.trackBackground,
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );

    if (ambits.length < 3) return barCard;

    final radarCard = AsgChartCard(
      title: 'Balance dimensional ASG',
      subtitle: 'Equilibrio relativo entre los ámbitos evaluados.',
      chart: SizedBox(
        height: 220,
        child: RadarChart(
          RadarChartData(
            radarBackgroundColor: Colors.transparent,
            borderData: FlBorderData(show: false),
            radarBorderData: const BorderSide(color: AsgColors.borderSubtle),
            gridBorderData: const BorderSide(
              color: AsgColors.borderSubtle,
              width: 1,
            ),
            tickBorderData: const BorderSide(
              color: AsgColors.borderSubtle,
              width: 1,
            ),
            tickCount: 5,
            ticksTextStyle: const TextStyle(
              color: AsgColors.textMuted,
              fontSize: 10,
            ),
            titlePositionPercentageOffset: 0.18,
            titleTextStyle: const TextStyle(
              color: AsgColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
            getTitle: (index, _) {
              final item = ambits[index];
              return RadarChartTitle(
                text: '${item.letter} (${item.score.toStringAsFixed(1)})',
              );
            },
            dataSets: [
              RadarDataSet(
                fillColor: AsgColors.brandPrimary.withValues(alpha: 0.16),
                borderColor: AsgColors.brandPrimary,
                borderWidth: 2.5,
                entryRadius: 3.5,
                dataEntries:
                    ambits
                        .map((a) => RadarEntry(value: a.score.clamp(0, 10)))
                        .toList(),
              ),
            ],
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 760) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: barCard),
              const SizedBox(width: AsgSpacing.md),
              Expanded(child: radarCard),
            ],
          );
        }
        return Column(
          children: [barCard, const SizedBox(height: AsgSpacing.md), radarCard],
        );
      },
    );
  }
}

class HistoryEvolutionChartCard extends StatelessWidget {
  const HistoryEvolutionChartCard({
    super.key,
    required this.chronologicalItems,
  });

  final List<HistoryEvaluationItem> chronologicalItems;

  @override
  Widget build(BuildContext context) {
    if (chronologicalItems.isEmpty) return const SizedBox.shrink();

    final spots = List.generate(
      chronologicalItems.length,
      (i) =>
          FlSpot(i.toDouble(), chronologicalItems[i].globalScore.clamp(0, 10)),
    );

    return AsgChartCard(
      title: 'Tendencia histórica global',
      subtitle: 'Puntuación global por fecha de evaluación completada.',
      chart: SizedBox(
        height: 210,
        child: LineChart(
          LineChartData(
            minY: 0,
            maxY: 10,
            gridData: FlGridData(
              show: true,
              horizontalInterval: 2,
              drawVerticalLine: false,
              getDrawingHorizontalLine:
                  (_) => const FlLine(
                    color: AsgColors.borderSubtle,
                    strokeWidth: 1,
                  ),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 28,
                  interval: 2,
                  getTitlesWidget:
                      (v, _) => Text(
                        v.toInt().toString(),
                        style: const TextStyle(
                          color: AsgColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 30,
                  interval: 1,
                  getTitlesWidget: (v, _) {
                    final idx = v.toInt();
                    if (idx < 0 || idx >= chronologicalItems.length) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        DateFormat(
                          'dd/MM',
                        ).format(chronologicalItems[idx].date),
                        style: const TextStyle(
                          color: AsgColors.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: false,
                color: AsgColors.brandPrimary,
                barWidth: 3,
                dotData: const FlDotData(show: true),
                belowBarData: BarAreaData(
                  show: true,
                  color: AsgColors.brandPrimary.withValues(alpha: 0.1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BenchmarkComparisonChartCard extends StatelessWidget {
  const BenchmarkComparisonChartCard({
    super.key,
    required this.benchmark,
    required this.companyResult,
  });

  final BenchmarkResult benchmark;
  final EvaluationResult? companyResult;

  @override
  Widget build(BuildContext context) {
    final companyScoresById = {
      for (final a in companyResult?.ambits ?? const <ResultAmbit>[])
        a.ambitId: a.score,
    };

    return AsgChartCard(
      title: 'Mi empresa vs grupo comparable',
      subtitle: 'Comparación directa por ámbito frente al promedio sectorial.',
      legend: Wrap(
        spacing: AsgSpacing.md,
        runSpacing: 4,
        children: const [
          _LegendChip(color: AsgColors.brandPrimary, label: 'Mi empresa'),
          _LegendChip(color: AsgColors.brandAccent, label: 'Promedio grupo'),
        ],
      ),
      chart: SizedBox(
        height: 210,
        child: BarChart(
          BarChartData(
            minY: 0,
            maxY: 10,
            gridData: FlGridData(
              show: true,
              horizontalInterval: 2,
              drawVerticalLine: false,
              getDrawingHorizontalLine:
                  (_) => const FlLine(
                    color: AsgColors.borderSubtle,
                    strokeWidth: 1,
                  ),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 28,
                  interval: 2,
                  getTitlesWidget:
                      (v, _) => Text(
                        v.toInt().toString(),
                        style: const TextStyle(
                          color: AsgColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 30,
                  getTitlesWidget: (v, _) {
                    final idx = v.toInt();
                    if (idx < 0 || idx >= benchmark.ambits.length) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        benchmark.ambits[idx].letter,
                        style: const TextStyle(
                          color: AsgColors.brandPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            barGroups: List.generate(benchmark.ambits.length, (i) {
              final item = benchmark.ambits[i];
              final ownScore = companyScoresById[item.ambitId];
              return BarChartGroupData(
                x: i,
                barsSpace: 6,
                barRods: [
                  if (ownScore != null)
                    BarChartRodData(
                      toY: ownScore.clamp(0, 10),
                      color: AsgColors.brandPrimary,
                      width: 14,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(4),
                      ),
                    ),
                  BarChartRodData(
                    toY: item.average.clamp(0, 10),
                    color: AsgColors.brandAccent,
                    width: 14,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(4),
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            color: AsgColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
