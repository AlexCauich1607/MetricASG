import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/asg_app_bar.dart';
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
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(companyContextProvider.notifier).loadMemberships();
            ref.invalidate(dashboardProvider);
          },
          child: ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              Text(
                userName != null && userName.isNotEmpty
                    ? '¡Bienvenido, $userName!'
                    : '¡Bienvenido a MetricASG!',
                style: const TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AsgSpacing.xs),
              const Text(
                'Consulta y da seguimiento al desempeño ASG de tus organizaciones.',
                style: TextStyle(color: AsgColors.textMuted, fontSize: 14),
              ),
              const SizedBox(height: AsgSpacing.lg),
              if (companyState.loading)
                const AsgUiState(
                  type: AsgUiStateType.loading,
                  title: 'Consultando tus empresas...',
                )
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
                  message: 'Elige una empresa para consultar su desempeño ASG.',
                  actionLabel: 'Seleccionar',
                  onAction: () => showCompanySelectorSheet(context),
                )
              else
                dashboardAsync.when(
                  loading:
                      () => const AsgUiState(
                        type: AsgUiStateType.loading,
                        title: 'Cargando desempeño ASG...',
                      ),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.business_rounded,
                      color: AsgColors.brandPrimary,
                      size: 20,
                    ),
                    const SizedBox(width: AsgSpacing.sm),
                    Expanded(
                      child: Text(
                        data.companyName,
                        style: const TextStyle(
                          color: AsgColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Rol: ${data.role.label}',
                  style: const TextStyle(
                    color: AsgColors.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (result != null) ...[
                  const SizedBox(height: AsgSpacing.sm),
                  Row(
                    children: [
                      const Icon(
                        Icons.date_range_rounded,
                        size: 16,
                        color: AsgColors.brandPrimary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Periodo: ${formatEvaluationPeriod(result.date)}',
                          style: const TextStyle(
                            color: AsgColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AsgSpacing.md),
        if (result == null)
          const AsgUiState(
            type: AsgUiStateType.empty,
            icon: Icons.assessment_outlined,
            title: 'Aún no hay evaluaciones completadas',
            message:
                'Realiza tu primer autodiagnóstico ASG para visualizar puntuaciones y nivel de madurez.',
          )
        else ...[
          _GlobalScoreCard(result: result),
          const SizedBox(height: AsgSpacing.md),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Desempeño por ámbito',
                          style: TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => context.go('/analysis'),
                        child: const Text('Ver análisis'),
                      ),
                    ],
                  ),
                  const SizedBox(height: AsgSpacing.sm),
                  ...result.ambits.map(
                    (ambit) => Padding(
                      padding: const EdgeInsets.only(bottom: AsgSpacing.md),
                      child: _AmbitScoreRow(ambit: ambit),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: AsgSpacing.md),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Autodiagnóstico ASG',
                  style: TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AsgSpacing.xs),
                if (formattedNextDate != null)
                  Text(
                    'Próximo ciclo programado: $formattedNextDate',
                    style: const TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: 13,
                    ),
                  ),
                if (data.availability.unavailableReason != null) ...[
                  const SizedBox(height: AsgSpacing.sm),
                  Text(
                    data.availability.unavailableReason!,
                    style: const TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: 13,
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
        ),
      ],
    );
  }
}

class _GlobalScoreCard extends StatelessWidget {
  const _GlobalScoreCard({required this.result});

  final EvaluationResult result;

  @override
  Widget build(BuildContext context) {
    final maturityColor = parseAsgColor(
      result.globalMaturityColor,
      fallback: AsgColors.actionSuccess,
    );

    return Container(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      decoration: BoxDecoration(
        color: AsgColors.brandPrimary,
        borderRadius: BorderRadius.circular(AsgRadii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Puntuación global ASG',
            style: TextStyle(
              color: AsgColors.surfaceBlue,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AsgSpacing.sm),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AsgSpacing.md,
            runSpacing: AsgSpacing.sm,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      result.globalScore.toStringAsFixed(1),
                      style: const TextStyle(
                        color: AsgColors.textInverse,
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        height: 1,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Text(
                      '/ 10',
                      style: TextStyle(
                        color: AsgColors.surfaceBlue,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (result.globalMaturityLevel.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AsgSpacing.md,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AsgColors.surfaceDefault,
                    borderRadius: BorderRadius.circular(AsgRadii.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: maturityColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          result.globalMaturityLevel,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AsgColors.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AmbitScoreRow extends StatelessWidget {
  const _AmbitScoreRow({required this.ambit});

  final ResultAmbit ambit;

  @override
  Widget build(BuildContext context) {
    final ambitColor = parseAsgColor(
      ambit.color,
      fallback: AsgColors.brandPrimary,
    );
    final normalized = (ambit.score / 10).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ambitColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(AsgRadii.sm),
              ),
              child: Text(
                ambit.letter,
                style: TextStyle(
                  color: ambitColor,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ambit.ambitName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AsgColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (ambit.maturityLevel.isNotEmpty)
                    Text(
                      ambit.maturityLevel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: AsgSpacing.sm),
            Text(
              '${ambit.score.toStringAsFixed(1)}/10',
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(AsgRadii.pill),
          child: LinearProgressIndicator(
            value: normalized,
            minHeight: 8,
            backgroundColor: AsgColors.trackBackground,
            valueColor: AlwaysStoppedAnimation<Color>(ambitColor),
          ),
        ),
      ],
    );
  }
}
