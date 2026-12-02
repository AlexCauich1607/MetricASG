import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/asg_app_bar.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../../../core/widgets/company_selector_sheet.dart';
import '../../analysis/models/evaluation_result.dart';
import '../data/dashboard_repository.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userName = ref.watch(authStateProvider).user?.name;
    final companyState = ref.watch(companyContextProvider);
    final dashboardAsync = ref.watch(dashboardProvider);

    return Scaffold(
      appBar: const AsgAppBar(),
      body: AsgPageCanvas(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async {
              await ref.read(companyContextProvider.notifier).loadMemberships();
              ref.invalidate(dashboardProvider);
            },
            child: ListView(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              children: [
                AsgPageHeader(
                  title:
                      userName != null && userName.isNotEmpty
                          ? '¡Bienvenido, $userName!'
                          : '¡Bienvenido a MetricASG!',
                  subtitle:
                      'Consulta y da seguimiento al desempeño ASG de tus organizaciones.',
                ),
                const SizedBox(height: AsgSpacing.lg),
                if (companyState.loading)
                  const AsgSkeletonList(itemCount: 3)
                else if (companyState.errorMessage != null)
                  AsgUiState(
                    type: AsgUiStateType.error,
                    title: 'No se pudieron cargar tus empresas',
                    message: companyState.errorMessage,
                    actionLabel: 'Reintentar',
                    onAction:
                        () =>
                            ref
                                .read(companyContextProvider.notifier)
                                .loadMemberships(),
                  )
                else if (companyState.memberships.isEmpty)
                  AsgUiState(
                    type: AsgUiStateType.info,
                    icon: Icons.apartment_rounded,
                    title: 'Aún no perteneces a una empresa',
                    message:
                        'Configura una organización o acepta una invitación desde la pestaña Empresa.',
                    actionLabel: 'Ir a Empresa',
                    onAction: () => context.go('/company'),
                  )
                else if (companyState.selectedMembership == null)
                  AsgUiState(
                    type: AsgUiStateType.empty,
                    title: 'Selecciona una empresa',
                    message:
                        'Elige una empresa para consultar su desempeño ASG.',
                    actionLabel: 'Seleccionar',
                    onAction: () => showCompanySelectorSheet(context),
                  )
                else
                  dashboardAsync.when(
                    loading: () => const AsgSkeletonList(itemCount: 3),
                    error:
                        (error, _) => AsgUiState(
                          type: AsgUiStateType.error,
                          title: 'No se pudieron cargar los resultados',
                          message: error.toString(),
                          actionLabel: 'Reintentar',
                          onAction: () => ref.invalidate(dashboardProvider),
                        ),
                    data: (data) {
                      if (data == null) {
                        return const SizedBox.shrink();
                      }
                      return _DashboardContent(data: data);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({required this.data});

  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final result = data.latestResult;
    final nextDate = data.companyDetail?.nextEvaluation;
    final formattedNextDate =
        nextDate != null ? DateFormat('dd/MM/yyyy').format(nextDate) : null;

    final evaluationCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AsgColors.surfaceBlue,
                    borderRadius: BorderRadius.circular(AsgRadii.sm),
                  ),
                  child: const Icon(
                    Icons.fact_check_outlined,
                    color: AsgColors.brandPrimary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: AsgSpacing.sm),
                const Expanded(
                  child: Text(
                    'Autodiagnóstico ASG',
                    style: TextStyle(
                      color: AsgColors.brandPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.sm),
            Text(
              'Empresa activa: ${data.companyName} · ${data.role.label}',
              style: const TextStyle(
                color: AsgColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (formattedNextDate != null) ...[
              const SizedBox(height: 4),
              Text(
                'Próximo ciclo programado: $formattedNextDate',
                style: const TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: 13,
                ),
              ),
            ],
            if (data.availability.unavailableReason != null) ...[
              const SizedBox(height: AsgSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AsgSpacing.sm),
                decoration: BoxDecoration(
                  color: AsgColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AsgRadii.sm),
                ),
                child: Text(
                  data.availability.unavailableReason!,
                  style: const TextStyle(
                    color: AsgColors.textMuted,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AsgSpacing.md),
            FilledButton.icon(
              onPressed:
                  data.availability.canStart
                      ? () => context.push('/evaluation')
                      : null,
              icon: Icon(
                data.availability.canStart
                    ? Icons.assignment_outlined
                    : Icons.lock_clock_outlined,
              ),
              label: Text(data.availability.actionLabel),
            ),
          ],
        ),
      ),
    );

    if (result == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AsgUiState(
            type: AsgUiStateType.empty,
            icon: Icons.assessment_outlined,
            title: 'Aún no hay evaluaciones completadas',
            message:
                'Realiza tu primer autodiagnóstico ASG para visualizar puntuaciones y nivel de madurez.',
          ),
          const SizedBox(height: AsgSpacing.md),
          evaluationCard,
        ],
      );
    }

    final periodLabel = 'Periodo: ${formatEvaluationPeriod(result.date)}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 780;
        final heroCard = AsgGlobalHeroCard(
          result: result,
          periodLabel: periodLabel,
          trailingAction: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AsgColors.textInverse,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.45)),
              minimumSize: const Size(0, 40),
            ),
            onPressed: () => context.go('/analysis'),
            icon: const Icon(Icons.analytics_outlined, size: 18),
            label: const Text('Ver análisis completo'),
          ),
        );

        final ambitSection = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AsgSectionHeader(
              title: 'Desempeño por ámbito',
              subtitle:
                  'Puntuación oficial sobre 10 y nivel de madurez por dimensión.',
              trailing: TextButton(
                onPressed: () => context.go('/analysis'),
                child: const Text('Ver análisis'),
              ),
            ),
            const SizedBox(height: AsgSpacing.sm),
            _ResponsiveAmbitGrid(ambits: result.ambits),
          ],
        );

        final barChartCard = _AmbitBarComparisonCard(ambits: result.ambits);

        if (wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: heroCard),
                  const SizedBox(width: AsgSpacing.lg),
                  Expanded(flex: 5, child: evaluationCard),
                ],
              ),
              const SizedBox(height: AsgSpacing.lg),
              ambitSection,
              const SizedBox(height: AsgSpacing.lg),
              barChartCard,
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heroCard,
            const SizedBox(height: AsgSpacing.lg),
            ambitSection,
            const SizedBox(height: AsgSpacing.md),
            barChartCard,
            const SizedBox(height: AsgSpacing.md),
            evaluationCard,
          ],
        );
      },
    );
  }
}

class _ResponsiveAmbitGrid extends StatelessWidget {
  const _ResponsiveAmbitGrid({required this.ambits});

  final List<ResultAmbit> ambits;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth >= 820
                ? 3
                : (constraints.maxWidth >= 560 ? 2 : 1);
        if (columns == 1) {
          return Column(
            children:
                ambits
                    .map(
                      (ambit) => Padding(
                        padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
                        child: AsgAmbitMetricCard(ambit: ambit),
                      ),
                    )
                    .toList(),
          );
        }

        const spacing = AsgSpacing.md;
        final itemWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children:
              ambits
                  .map(
                    (ambit) => SizedBox(
                      width: itemWidth,
                      child: AsgAmbitMetricCard(ambit: ambit),
                    ),
                  )
                  .toList(),
        );
      },
    );
  }
}

class _AmbitBarComparisonCard extends StatelessWidget {
  const _AmbitBarComparisonCard({required this.ambits});

  final List<ResultAmbit> ambits;

  @override
  Widget build(BuildContext context) {
    if (ambits.isEmpty) return const SizedBox.shrink();

    return AsgChartCard(
      title: 'Comparativa rápida por ámbito',
      subtitle: 'Distribución actual sobre escala máxima de 10 puntos.',
      chart: SizedBox(
        height: 190,
        child: BarChart(
          BarChartData(
            maxY: 10,
            minY: 0,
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
                      (value, meta) => Text(
                        value.toInt().toString(),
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
                  getTitlesWidget: (value, meta) {
                    final idx = value.toInt();
                    if (idx < 0 || idx >= ambits.length) {
                      return const SizedBox.shrink();
                    }
                    final item = ambits[idx];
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
            barGroups: List.generate(ambits.length, (index) {
              final item = ambits[index];
              final color = parseAsgColor(item.color);
              return BarChartGroupData(
                x: index,
                barRods: [
                  BarChartRodData(
                    toY: item.score.clamp(0, 10),
                    color: color,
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
  }
}
