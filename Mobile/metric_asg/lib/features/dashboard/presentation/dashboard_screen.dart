import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/asg_app_bar.dart';
import '../../../core/widgets/asg_company_context_card.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../../../core/widgets/company_selector_sheet.dart';
import '../../analysis/models/evaluation_result.dart';
import '../../company/presentation/company_screen.dart';
import '../data/dashboard_repository.dart';
import 'widgets/dashboard_performance_chart_card.dart';
import 'widgets/dashboard_schedule_card.dart';
import 'widgets/dashboard_state_views.dart';

/// Modos de composición responsive para el bloque KPI del Dashboard.
enum DashboardKpiLayoutMode {
  /// Hero global y 3 ámbitos alineados en una sola fila (4 tarjetas).
  fourCardRow,

  /// Hero global de ancho completo seguido de 3 ámbitos en una sola fila.
  heroAboveThreeAmbitsRow,

  /// Hero global y tarjetas de ámbito apilados verticalmente (1 columna),
  /// evitando filas huérfanas 2+1 para los tres ámbitos habituales.
  stackedSingleColumn,
}

/// Pesos flex oficiales para la fila de cuatro tarjetas del Dashboard
/// (`165 : 100 : 100 : 100`, suma `465`).
const int kDashboardHeroFlex = 165;
const int kDashboardAmbitFlex = 100;
const int kDashboardFourCardTotalFlex =
    kDashboardHeroFlex + (3 * kDashboardAmbitFlex);

/// Configuración de layout adaptativo calculada para el contenido del Dashboard.
class DashboardLayoutConfig {
  const DashboardLayoutConfig({
    required this.screenSize,
    required this.horizontalPadding,
    required this.gap,
    required this.contentWidth,
    required this.fourCardHeroWidth,
    required this.fourCardAmbitWidth,
    required this.kpiMode,
    required this.sideBySideInsights,
  });

  final AsgScreenSize screenSize;
  final double horizontalPadding;
  final double gap;
  final double contentWidth;
  final double fourCardHeroWidth;
  final double fourCardAmbitWidth;
  final DashboardKpiLayoutMode kpiMode;
  final bool sideBySideInsights;
}

/// Resuelve la composición responsive del Dashboard a partir de las
/// restricciones reales de ancho útil, clasificación [AsgBreakpoints.classify]
/// y escala tipográfica activa.
///
/// La distribución de cuatro tarjetas (`165:100:100:100`) se activa únicamente
/// cuando tanto el ancho resultante del hero como el de cada ámbito cumplen
/// individualmente su mínimo ajustado por escala tipográfica.
DashboardLayoutConfig resolveDashboardLayoutConfig({
  required double availableWidth,
  required double textScale,
  required int ambitCount,
}) {
  final screenSize = AsgBreakpoints.classify(availableWidth);
  final horizontalPadding = AsgBreakpoints.horizontalPaddingFor(availableWidth);
  final gap = AsgBreakpoints.gapFor(availableWidth);
  final contentWidth = math.max(0.0, availableWidth - (horizontalPadding * 2));

  final scaleWeight = math.max(1.0, textScale * 0.85);
  final minAmbitWidth = 180.0 * scaleWeight;
  final minHeroWidth = 300.0 * scaleWeight;

  final availableForFourCards = math.max(0.0, contentWidth - (3 * gap));
  final fourCardHeroWidth =
      availableForFourCards *
      (kDashboardHeroFlex / kDashboardFourCardTotalFlex);
  final fourCardAmbitWidth =
      availableForFourCards *
      (kDashboardAmbitFlex / kDashboardFourCardTotalFlex);

  final availableForThreeAmbits = math.max(0.0, contentWidth - (2 * gap));
  final threeAmbitWidth = availableForThreeAmbits / 3;

  final isExpandedOrLarge =
      screenSize == AsgScreenSize.expanded || screenSize == AsgScreenSize.large;

  final DashboardKpiLayoutMode kpiMode;
  if (isExpandedOrLarge &&
      ambitCount == 3 &&
      textScale <= 1.35 &&
      fourCardHeroWidth >= minHeroWidth &&
      fourCardAmbitWidth >= minAmbitWidth) {
    kpiMode = DashboardKpiLayoutMode.fourCardRow;
  } else if (screenSize != AsgScreenSize.compact &&
      ambitCount == 3 &&
      threeAmbitWidth >= minAmbitWidth) {
    kpiMode = DashboardKpiLayoutMode.heroAboveThreeAmbitsRow;
  } else {
    kpiMode = DashboardKpiLayoutMode.stackedSingleColumn;
  }

  final sideBySideInsights = contentWidth >= 760 && textScale <= 1.5;

  return DashboardLayoutConfig(
    screenSize: screenSize,
    horizontalPadding: horizontalPadding,
    gap: gap,
    contentWidth: contentWidth,
    fourCardHeroWidth: fourCardHeroWidth,
    fourCardAmbitWidth: fourCardAmbitWidth,
    kpiMode: kpiMode,
    sideBySideInsights: sideBySideInsights,
  );
}

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  Future<void> _openCreateCompany(BuildContext context, WidgetRef ref) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final companyNotifier = container.read(companyContextProvider.notifier);
    final initialAuth = container.read(authStateProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );
    final createdCompanyId = await showAppFormDialog<int>(
      context: context,
      builder: (_) => const CreateCompanyDialog(),
    );
    if (createdCompanyId != null) {
      try {
        final currentAuth = container.read(authStateProvider);
        final currentAuthGen = container.read(apiClientProvider).authGeneration;
        if (scope.matchesSession(
          isAuthenticated: currentAuth.isAuthenticated,
          userId: currentAuth.user?.id,
          authGeneration: currentAuthGen,
        )) {
          await companyNotifier.loadMemberships(
            preferredCompanyId: createdCompanyId,
          );
        }
      } on StateError {
        // Contenedor liberado antes de finalizar la reconciliación.
      }
    }
  }

  Future<void> _openAcceptInvitation(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final companyNotifier = container.read(companyContextProvider.notifier);
    final initialAuth = container.read(authStateProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );
    final joinedCompanyId = await showAppFormDialog<int>(
      context: context,
      builder: (_) => const AcceptInvitationDialog(),
    );
    if (joinedCompanyId != null) {
      try {
        final currentAuth = container.read(authStateProvider);
        final currentAuthGen = container.read(apiClientProvider).authGeneration;
        if (scope.matchesSession(
          isAuthenticated: currentAuth.isAuthenticated,
          userId: currentAuth.user?.id,
          authGeneration: currentAuthGen,
        )) {
          await companyNotifier.loadMemberships(
            preferredCompanyId: joinedCompanyId,
          );
        }
      } on StateError {
        // Contenedor liberado antes de finalizar la reconciliación.
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawUserName = ref.watch(authStateProvider).user?.name.trim();
    final welcomeTitle =
        rawUserName != null && rawUserName.isNotEmpty
            ? '¡Bienvenido, $rawUserName!'
            : '¡Bienvenido a MetricASG!';
    final companyState = ref.watch(companyContextProvider);
    final dashboardAsync = ref.watch(dashboardProvider);
    final selectedMembership = companyState.selectedMembership;

    final evaluatedPeriod = dashboardAsync.maybeWhen(
      data:
          (data) =>
              data?.latestResult != null
                  ? formatEvaluationPeriod(data!.latestResult!.date)
                  : null,
      orElse: () => null,
    );

    return Scaffold(
      appBar: const AsgAppBar(),
      body: AsgPageCanvas(
        maxWidth: AsgBreakpoints.maxAnalyticalWidth,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final availableWidth =
                  constraints.hasBoundedWidth
                      ? constraints.maxWidth
                      : MediaQuery.sizeOf(context).width;
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final ambitCount = dashboardAsync.maybeWhen(
                data: (data) => data?.latestResult?.ambits.length ?? 3,
                orElse: () => 3,
              );
              final layout = resolveDashboardLayoutConfig(
                availableWidth: availableWidth,
                textScale: textScale,
                ambitCount: ambitCount,
              );

              return RefreshIndicator(
                onRefresh: () async {
                  await ref
                      .read(companyContextProvider.notifier)
                      .loadMemberships();
                  ref.invalidate(dashboardProvider);
                },
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.symmetric(
                    horizontal: layout.horizontalPadding,
                    vertical: AsgSpacing.xl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AsgPageHeader(
                        eyebrow: 'Resumen de sostenibilidad',
                        eyebrowIcon: Icons.public_rounded,
                        title: welcomeTitle,
                        subtitle:
                            'Consulta y da seguimiento al desempeño ASG de tus organizaciones.',
                      ),
                      SizedBox(height: layout.gap),
                      if (!companyState.loading &&
                          companyState.errorMessage == null &&
                          selectedMembership != null) ...[
                        AsgCompanyContextCard(
                          companyName: selectedMembership.companyName,
                          evaluatedPeriod: evaluatedPeriod,
                        ),
                        SizedBox(height: layout.gap),
                      ],
                      if (companyState.loading)
                        const DashboardSkeleton(
                          variant: DashboardSkeletonVariant.context,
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
                        DashboardNoCompaniesView(
                          disabled: companyState.lockedByEvaluation,
                          onCreateCompany:
                              () => _openCreateCompany(context, ref),
                          onAcceptInvitation:
                              () => _openAcceptInvitation(context, ref),
                        )
                      else if (selectedMembership == null)
                        AsgUiState(
                          type: AsgUiStateType.empty,
                          title: 'Selecciona una empresa',
                          message:
                              'Utiliza el selector de empresas de la barra de navegación para consultar su información ASG.',
                          actionLabel: 'Seleccionar',
                          onAction: () => showCompanySelectorSheet(context),
                        )
                      else
                        dashboardAsync.when(
                          loading:
                              () => const DashboardSkeleton(
                                variant: DashboardSkeletonVariant.results,
                              ),
                          error:
                              (error, _) => AsgUiState(
                                type: AsgUiStateType.error,
                                title: 'No se pudieron cargar los resultados',
                                message: error.toString(),
                                actionLabel: 'Reintentar',
                                onAction:
                                    () => ref.invalidate(dashboardProvider),
                              ),
                          data: (data) {
                            if (data == null) {
                              return const SizedBox.shrink();
                            }
                            return _DashboardContent(
                              data: data,
                              layout: layout,
                              onGoToResults: () => context.go('/analysis'),
                              onStartEvaluation:
                                  () => context.push('/evaluation'),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({
    required this.data,
    required this.layout,
    required this.onGoToResults,
    required this.onStartEvaluation,
  });

  final DashboardData data;
  final DashboardLayoutConfig layout;
  final VoidCallback onGoToResults;
  final VoidCallback onStartEvaluation;

  @override
  Widget build(BuildContext context) {
    final result = data.latestResult;
    if (result == null) {
      return DashboardNoResultsView(
        companyDetail: data.companyDetail,
        role: data.role,
        availability: data.availability,
        onStartEvaluation: onStartEvaluation,
      );
    }

    final heroAction = OutlinedButton(
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.08),
        foregroundColor: AsgColors.textInverse,
        iconColor: AsgColors.textInverse,
        side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
        minimumSize: const Size(double.infinity, AsgInteraction.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AsgSpacing.md,
          vertical: AsgSpacing.md,
        ),
      ),
      onPressed: onGoToResults,
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text('Consultar resultados')),
          SizedBox(width: AsgSpacing.sm),
          Icon(
            Icons.arrow_forward_rounded,
            size: 18,
            color: AsgColors.textInverse,
          ),
        ],
      ),
    );

    final heroCard = AsgGlobalHeroCard(
      result: result,
      variant: AsgGlobalHeroVariant.dashboard,
      trailingAction: heroAction,
    );

    final chartCard = DashboardPerformanceChartCard(ambits: result.ambits);
    final scheduleCard = DashboardScheduleCard(
      companyDetail: data.companyDetail,
      role: data.role,
      availability: data.availability,
      onStartEvaluation: onStartEvaluation,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AsgSectionHeader(
          title: 'Desempeño ASG',
          subtitle: 'Indicadores de la última evaluación.',
        ),
        const SizedBox(height: AsgSpacing.md),
        _DashboardKpiSection(
          heroCard: heroCard,
          result: result,
          heroAction: heroAction,
          ambits: result.ambits,
          mode: layout.kpiMode,
          gap: layout.gap,
        ),
        SizedBox(height: layout.gap),
        if (layout.sideBySideInsights)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 60, child: chartCard),
              SizedBox(width: layout.gap),
              Expanded(flex: 40, child: scheduleCard),
            ],
          )
        else ...[
          chartCard,
          SizedBox(height: layout.gap),
          scheduleCard,
        ],
      ],
    );
  }
}

class _DashboardKpiSection extends StatelessWidget {
  const _DashboardKpiSection({
    required this.heroCard,
    required this.result,
    required this.heroAction,
    required this.ambits,
    required this.mode,
    required this.gap,
  });

  final Widget heroCard;
  final EvaluationResult result;
  final Widget heroAction;
  final List<ResultAmbit> ambits;
  final DashboardKpiLayoutMode mode;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (mode == DashboardKpiLayoutMode.fourCardRow && ambits.length == 3) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final availableCardsWidth = math.max(
            0.0,
            constraints.maxWidth - (gap * 3),
          );
          final heroOuterWidth =
              availableCardsWidth *
              (kDashboardHeroFlex / kDashboardFourCardTotalFlex);
          final heroInnerWidth = math.max(
            0.0,
            heroOuterWidth - (AsgSpacing.lg * 2),
          );
          final sizedHero = AsgGlobalHeroCard(
            result: result,
            variant: AsgGlobalHeroVariant.dashboard,
            trailingAction: heroAction,
            maxWidthHint: heroInnerWidth,
          );
          return IntrinsicHeight(
            key: const ValueKey('dashboard_kpi_four_row'),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: kDashboardHeroFlex, child: sizedHero),
                for (final ambit in ambits) ...[
                  SizedBox(width: gap),
                  Expanded(
                    flex: kDashboardAmbitFlex,
                    child: AsgAmbitMetricCard(
                      ambit: ambit,
                      expandVerticalDistribution: true,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    if (mode == DashboardKpiLayoutMode.heroAboveThreeAmbitsRow &&
        ambits.length == 3) {
      return Column(
        key: const ValueKey('dashboard_kpi_hero_above_three'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heroCard,
          SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < ambits.length; i++) ...[
                  if (i > 0) SizedBox(width: gap),
                  Expanded(child: AsgAmbitMetricCard(ambit: ambits[i])),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      key: const ValueKey('dashboard_kpi_stacked'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heroCard,
        for (final ambit in ambits) ...[
          SizedBox(height: gap),
          AsgAmbitMetricCard(ambit: ambit),
        ],
      ],
    );
  }
}
