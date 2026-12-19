import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../../analysis/data/analysis_repository.dart';
import '../../analysis/models/evaluation_result.dart';
import '../data/improvement_repository.dart';
import '../models/improvement_models.dart';

class RecommendationsTab extends ConsumerStatefulWidget {
  const RecommendationsTab({
    super.key,
    this.evaluationId,
    required this.canManage,
    this.onOpenPlan,
    this.onOpenLinkedAction,
  });

  final int? evaluationId;
  final bool canManage;
  final ValueChanged<int>? onOpenPlan;
  final Future<void> Function(int evaluationId, AiRecommendationItem item)?
  onOpenLinkedAction;

  @override
  ConsumerState<RecommendationsTab> createState() => _RecommendationsTabState();
}

class _RecOpScope {
  const _RecOpScope({
    required this.isAuthenticated,
    required this.userId,
    required this.authGeneration,
    required this.companyId,
    required this.contextRevision,
    required this.evaluationId,
    required this.evaluationRevision,
  });

  final bool isAuthenticated;
  final int? userId;
  final int authGeneration;
  final int? companyId;
  final int contextRevision;
  final int evaluationId;
  final int evaluationRevision;

  bool matchesSessionAndCompany(ProviderContainer container) {
    final auth = container.read(authStateProvider);
    final company = container.read(companyContextProvider);
    final authGen = container.read(apiClientProvider).authGeneration;
    return auth.isAuthenticated == isAuthenticated &&
        auth.user?.id == userId &&
        authGen == authGeneration &&
        company.selectedCompanyId == companyId &&
        company.contextRevision == contextRevision;
  }

  bool matchesFullContext(
    ProviderContainer container,
    int? currentEvalId,
    int currentEvalRevision,
  ) {
    return matchesSessionAndCompany(container) &&
        currentEvalId == evaluationId &&
        currentEvalRevision == evaluationRevision;
  }
}

class _RecommendationsTabState extends ConsumerState<RecommendationsTab> {
  Object? _generatingToken;
  Object? _openingAcceptDialogToken;
  Object? _confirmingRejectToken;
  Object? _reviewingToken;
  int? _reviewingId;
  Object? _navigatingActionToken;
  int? _navigatingActionId;
  String? _actionMessage;
  int? _lastCompanyId;
  int? _lastContextRevision;
  int? _lastEvaluationId;
  int _evaluationRevision = 0;

  bool get _generating => _generatingToken != null;
  bool get _openingAcceptDialog => _openingAcceptDialogToken != null;

  _RecOpScope _captureScope(ProviderContainer container, int evaluationId) {
    final auth = container.read(authStateProvider);
    final company = container.read(companyContextProvider);
    return _RecOpScope(
      isAuthenticated: auth.isAuthenticated,
      userId: auth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
      companyId: company.selectedCompanyId,
      contextRevision: company.contextRevision,
      evaluationId: evaluationId,
      evaluationRevision: _evaluationRevision,
    );
  }

  Future<void> _generate(int evaluationId) async {
    if (_generating || !widget.canManage) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container, evaluationId);
    final opToken = Object();
    setState(() {
      _generatingToken = opToken;
      _actionMessage = null;
    });
    try {
      await container
          .read(improvementRepositoryProvider)
          .generateAiRecommendations(evaluationId);
      if (!scope.matchesSessionAndCompany(container)) return;
      final canManageNow =
          container
              .read(companyContextProvider)
              .selectedRole
              ?.canManageImprovementActions ??
          false;
      if (canManageNow) {
        container.invalidate(aiRecommendationsProvider(evaluationId));
      }
    } on ApiException catch (e) {
      if (!mounted ||
          !scope.matchesFullContext(
            container,
            _lastEvaluationId,
            _evaluationRevision,
          )) {
        return;
      }
      setState(() => _actionMessage = e.message);
    } catch (_) {
      if (!mounted ||
          !scope.matchesFullContext(
            container,
            _lastEvaluationId,
            _evaluationRevision,
          )) {
        return;
      }
      setState(
        () =>
            _actionMessage =
                'Las recomendaciones por IA no están disponibles en este momento.',
      );
    } finally {
      if (identical(_generatingToken, opToken)) {
        _generatingToken = null;
        if (mounted) {
          setState(() {});
        }
      }
    }
  }

  Future<void> _acceptRecommendation(
    int evaluationId,
    AiRecommendationItem item,
  ) async {
    if (_reviewingId != null ||
        _confirmingRejectToken != null ||
        _openingAcceptDialog ||
        !widget.canManage) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container, evaluationId);
    final opToken = Object();
    _openingAcceptDialogToken = opToken;
    try {
      final accepted = await showAppFormDialog<bool>(
        context: context,
        onRouteDisposed: () {
          if (identical(_openingAcceptDialogToken, opToken)) {
            _openingAcceptDialogToken = null;
          }
        },
        builder:
            (_) => _AcceptAiRecommendationDialog(
              evaluationId: evaluationId,
              recommendation: item,
            ),
      );
      if (accepted == true) {
        try {
          if (scope.matchesSessionAndCompany(container) &&
              (container
                      .read(companyContextProvider)
                      .selectedRole
                      ?.canManageImprovementActions ??
                  false)) {
            container.invalidate(aiRecommendationsProvider(evaluationId));
            container.invalidate(improvementPlanBundleProvider(evaluationId));
            if (mounted &&
                scope.matchesFullContext(
                  container,
                  _lastEvaluationId,
                  _evaluationRevision,
                )) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Recomendación aceptada e integrada al plan de mejora.',
                  ),
                ),
              );
            }
          }
        } on StateError {
          // Contenedor liberado externamente.
        }
      }
    } finally {
      if (identical(_openingAcceptDialogToken, opToken)) {
        _openingAcceptDialogToken = null;
      }
    }
  }

  Future<void> _rejectRecommendation(
    int evaluationId,
    AiRecommendationItem item,
  ) async {
    if (_confirmingRejectToken != null ||
        _reviewingId != null ||
        _openingAcceptDialog ||
        !widget.canManage) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container, evaluationId);
    final confirmToken = Object();
    _confirmingRejectToken = confirmToken;
    bool confirmed = false;
    try {
      confirmed = await showAppConfirmDialog(
        context,
        title: 'Descartar recomendación',
        message:
            '¿Deseas rechazar "${item.title}"? No se añadirá al plan de mejora.',
        confirmLabel: 'Rechazar',
        destructive: true,
        icon: Icons.cancel_outlined,
      );
    } finally {
      if (!identical(_confirmingRejectToken, confirmToken)) {
        confirmed = false;
      } else {
        _confirmingRejectToken = null;
      }
    }
    if (!confirmed ||
        !mounted ||
        !scope.matchesFullContext(
          container,
          _lastEvaluationId,
          _evaluationRevision,
        ) ||
        !(container
                .read(companyContextProvider)
                .selectedRole
                ?.canManageImprovementActions ??
            false) ||
        _reviewingToken != null) {
      return;
    }

    final reviewToken = Object();
    setState(() {
      _reviewingToken = reviewToken;
      _reviewingId = item.id;
      _actionMessage = null;
    });
    try {
      await container
          .read(improvementRepositoryProvider)
          .reviewAiRecommendation(
            evaluationId: evaluationId,
            recommendationId: item.id,
            decision: 'REJECT',
          );
      if (!scope.matchesSessionAndCompany(container)) return;
      final canManageNow =
          container
              .read(companyContextProvider)
              .selectedRole
              ?.canManageImprovementActions ??
          false;
      if (canManageNow) {
        container.invalidate(aiRecommendationsProvider(evaluationId));
      }
    } on ApiException catch (e) {
      if (!mounted ||
          !scope.matchesFullContext(
            container,
            _lastEvaluationId,
            _evaluationRevision,
          )) {
        return;
      }
      setState(() => _actionMessage = e.message);
    } finally {
      if (identical(_reviewingToken, reviewToken)) {
        _reviewingToken = null;
        _reviewingId = null;
        if (mounted) {
          setState(() {});
        }
      }
    }
  }

  Future<void> _openLinkedAction(
    int evaluationId,
    AiRecommendationItem item,
  ) async {
    final handler = widget.onOpenLinkedAction;
    if (_navigatingActionToken != null || handler == null) return;
    final opToken = Object();
    setState(() {
      _navigatingActionToken = opToken;
      _navigatingActionId = item.id;
    });
    try {
      await handler(evaluationId, item);
    } finally {
      if (identical(_navigatingActionToken, opToken)) {
        _navigatingActionToken = null;
        _navigatingActionId = null;
        if (mounted) {
          setState(() {});
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final (companyId, contextRevision) = ref.watch(
      companyContextProvider.select(
        (s) => (s.selectedCompanyId, s.contextRevision),
      ),
    );
    if (_lastCompanyId != companyId ||
        _lastContextRevision != contextRevision) {
      _lastCompanyId = companyId;
      _lastContextRevision = contextRevision;
      _lastEvaluationId = null;
      _evaluationRevision++;
      _generatingToken = null;
      _openingAcceptDialogToken = null;
      _confirmingRejectToken = null;
      _reviewingToken = null;
      _reviewingId = null;
      _navigatingActionToken = null;
      _navigatingActionId = null;
      _actionMessage = null;
    }

    final fixedEvalId = widget.evaluationId;
    final resultAsync =
        fixedEvalId != null
            ? ref.watch(evaluationResultByIdProvider(fixedEvalId))
            : ref.watch(latestAnalysisResultProvider);
    final resolvedEvalId = fixedEvalId ?? resultAsync.valueOrNull?.evaluationId;
    if (_lastEvaluationId != resolvedEvalId) {
      _lastEvaluationId = resolvedEvalId;
      _evaluationRevision++;
      _generatingToken = null;
      _openingAcceptDialogToken = null;
      _confirmingRejectToken = null;
      _reviewingToken = null;
      _reviewingId = null;
      _navigatingActionToken = null;
      _navigatingActionId = null;
      _actionMessage = null;
    }

    return RefreshIndicator(
      onRefresh: () async {
        if (fixedEvalId != null) {
          ref.invalidate(evaluationResultByIdProvider(fixedEvalId));
        } else {
          ref.invalidate(latestAnalysisResultProvider);
        }
        if (resolvedEvalId != null) {
          ref.invalidate(aiRecommendationsProvider(resolvedEvalId));
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isTablet = constraints.maxWidth >= AsgBreakpoints.compactMax;
          final horizontalPadding = isTablet ? AsgSpacing.xl : AsgSpacing.lg;

          return ListView(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              AsgSpacing.lg,
              horizontalPadding,
              AsgSpacing.xxl,
            ),
            children: [
              _RecommendationsHeader(
                evaluationDate: resultAsync.valueOrNull?.date,
              ),
              const SizedBox(height: AsgSpacing.lg),
              resultAsync.when(
                loading: () => const AsgSkeletonList(itemCount: 3),
                error:
                    (err, _) => AsgUiState(
                      type: AsgUiStateType.error,
                      title: 'No se pudieron cargar las recomendaciones',
                      message: err.toString(),
                      actionLabel: 'Reintentar',
                      onAction:
                          () =>
                              fixedEvalId != null
                                  ? ref.invalidate(
                                    evaluationResultByIdProvider(fixedEvalId),
                                  )
                                  : ref.invalidate(
                                    latestAnalysisResultProvider,
                                  ),
                    ),
                data: (result) {
                  if (result == null && fixedEvalId == null) {
                    return const AsgUiState(
                      type: AsgUiStateType.empty,
                      title: 'Sin evaluaciones completadas',
                      message:
                          'Completa una evaluación ASG para consultar recomendaciones.',
                    );
                  }

                  final evaluationId = result?.evaluationId ?? fixedEvalId!;
                  final aiAsync = ref.watch(
                    aiRecommendationsProvider(evaluationId),
                  );
                  final ambits = result?.ambits ?? const <ResultAmbit>[];

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (result != null && ambits.isEmpty)
                        const AsgUiState(
                          type: AsgUiStateType.empty,
                          title: 'No hay recomendaciones por ámbito',
                          message:
                              'La evaluación no contiene recomendaciones detalladas disponibles.',
                        )
                      else if (ambits.isNotEmpty)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < ambits.length; i++) ...[
                              if (i > 0) const SizedBox(height: AsgSpacing.md),
                              _MethodologicalAmbitCard(
                                key: ValueKey<String>(
                                  'rec_ambit_${ambits[i].ambitId}_${ambits[i].ambitName}',
                                ),
                                ambit: ambits[i],
                              ),
                            ],
                          ],
                        ),
                      const SizedBox(height: AsgSpacing.xl),
                      _AiHeaderCard(
                        canManage: widget.canManage,
                        generating: _generating,
                        onGenerate: () => _generate(evaluationId),
                      ),
                      if (_actionMessage != null) ...[
                        const SizedBox(height: AsgSpacing.md),
                        _InlineNoticeBanner(
                          message: _actionMessage!,
                          icon: Icons.error_outline_rounded,
                          backgroundColor: AsgColors.errorSurface,
                          borderColor: const Color(0xFFF1CCCC),
                          foregroundColor: AsgColors.error,
                        ),
                      ],
                      const SizedBox(height: AsgSpacing.md),
                      if (!widget.canManage)
                        const AsgUiState(
                          type: AsgUiStateType.info,
                          title: 'Acceso restringido',
                          message:
                              'Las recomendaciones IA requieren rol Responsable ASG o Administrador.',
                        )
                      else
                        aiAsync.when(
                          loading: () => const AsgSkeletonList(itemCount: 2),
                          error:
                              (err, _) => AsgUiState(
                                type: AsgUiStateType.error,
                                title:
                                    'No pudimos consultar las recomendaciones IA.',
                                message:
                                    'Las recomendaciones convencionales siguen estando disponibles.',
                                actionLabel: 'Reintentar consulta',
                                onAction:
                                    () => ref.invalidate(
                                      aiRecommendationsProvider(evaluationId),
                                    ),
                              ),
                          data: (items) {
                            if (items.isEmpty) {
                              return const AsgUiState(
                                type: AsgUiStateType.empty,
                                icon: Icons.auto_awesome_outlined,
                                title:
                                    'Aún no hay recomendaciones IA para esta evaluación.',
                                message:
                                    'Utiliza el botón "Generar recomendaciones IA" para obtener propuestas de mejora personalizadas.',
                              );
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _AiSummaryGrid(items: items),
                                const SizedBox(height: AsgSpacing.md),
                                _AiRecommendationsGrid(
                                  items: items,
                                  reviewingId: _reviewingId,
                                  navigatingActionId: _navigatingActionId,
                                  onAccept:
                                      (item) => _acceptRecommendation(
                                        evaluationId,
                                        item,
                                      ),
                                  onReject:
                                      (item) => _rejectRecommendation(
                                        evaluationId,
                                        item,
                                      ),
                                  onOpenAction:
                                      (item) =>
                                          _openLinkedAction(evaluationId, item),
                                ),
                              ],
                            );
                          },
                        ),
                      const SizedBox(height: AsgSpacing.xl),
                      if (widget.onOpenPlan != null)
                        _BottomPlanCtaCard(
                          onOpenPlan: () => widget.onOpenPlan!(evaluationId),
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RecommendationsHeader extends StatelessWidget {
  const _RecommendationsHeader({required this.evaluationDate});

  final DateTime? evaluationDate;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AsgPageHeader(
          eyebrow: 'Mejora continua',
          eyebrowIcon: Icons.lightbulb_outline_rounded,
          title: 'Recomendaciones ASG',
          subtitle:
              'Identifica las oportunidades de mejora de tu última evaluación y fortalece el desempeño de tu empresa.',
        ),
        if (evaluationDate != null) ...[
          const SizedBox(height: AsgSpacing.md),
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 16,
                color: AsgColors.textMuted,
              ),
              const SizedBox(width: AsgSpacing.sm),
              Flexible(
                child: Text(
                  'Última evaluación: ${DateFormat('dd/MM/yyyy').format(evaluationDate!)}',
                  style: const TextStyle(
                    color: AsgColors.textMuted,
                    fontSize: AsgTypography.bodySecondarySize,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _MethodologicalAmbitCard extends StatelessWidget {
  const _MethodologicalAmbitCard({super.key, required this.ambit});

  final ResultAmbit ambit;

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
    final feedbackText = ambit.feedback?.trim();
    final hasFeedback = feedbackText != null && feedbackText.isNotEmpty;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    final identityBlock = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AsgIconTile(
          icon: ambitIcon,
          color: ambitColor,
          containerSize: 40,
          iconSize: 20,
        ),
        const SizedBox(width: AsgSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ambit.ambitName,
                softWrap: true,
                style: const TextStyle(
                  color: AsgColors.textPrimary,
                  fontSize: AsgTypography.bodyPrimarySize,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 6),
              AsgMaturityBadge(
                label: maturityLabel,
                colorHex: ambit.maturityColor,
              ),
            ],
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
                fontSize: 24,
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

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final stackScore =
                    constraints.maxWidth < 270 || textScale >= 1.65;
                if (stackScore) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      identityBlock,
                      const SizedBox(height: AsgSpacing.sm),
                      scoreWidget,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: identityBlock),
                    const SizedBox(width: AsgSpacing.md),
                    scoreWidget,
                  ],
                );
              },
            ),
            if (hasValidScore) ...[
              const SizedBox(height: AsgSpacing.md),
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AsgRadii.pill),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                    backgroundColor: AsgColors.trackBackground,
                    valueColor: AlwaysStoppedAnimation<Color>(ambitColor),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AsgSpacing.md),
            Container(
              padding: const EdgeInsets.all(AsgSpacing.md),
              decoration: BoxDecoration(
                color: AsgColors.surfaceTintBlue,
                borderRadius: BorderRadius.circular(AsgRadii.sm),
                border: Border.all(color: AsgColors.borderBlueSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Recomendaciones del ámbito',
                    style: TextStyle(
                      color: AsgColors.brandPrimary,
                      fontSize: AsgTypography.metadataSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AsgSpacing.xs),
                  Text(
                    hasFeedback
                        ? feedbackText
                        : 'Sin retroalimentación metodológica registrada para este ámbito.',
                    style: TextStyle(
                      color:
                          hasFeedback
                              ? AsgColors.textPrimary
                              : AsgColors.textMuted,
                      fontSize: AsgTypography.bodySecondarySize,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiHeaderCard extends StatelessWidget {
  const _AiHeaderCard({
    required this.canManage,
    required this.generating,
    required this.onGenerate,
  });

  final bool canManage;
  final bool generating;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    final headerIdentity = const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AsgIconTile(
          icon: Icons.auto_awesome_rounded,
          color: AsgColors.brandPrimary,
          backgroundColor: AsgColors.surfaceBlue,
        ),
        SizedBox(width: AsgSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'INTELIGENCIA ARTIFICIAL',
                style: TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: AsgTypography.metadataSize,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Recomendaciones generadas con IA',
                style: AsgTypography.section,
              ),
              SizedBox(height: 4),
              Text(
                'Propuestas de mejora basadas en tu evaluación ASG. Requieren revisión humana antes de incorporarse al plan.',
                style: AsgTypography.bodySecondary,
              ),
            ],
          ),
        ),
      ],
    );

    final generateButton =
        canManage
            ? FilledButton.icon(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: AsgSpacing.lg,
                  vertical: AsgSpacing.sm,
                ),
                minimumSize: const Size(
                  AsgInteraction.minTouchTarget,
                  AsgInteraction.minTouchTarget,
                ),
              ),
              onPressed: generating ? null : onGenerate,
              icon:
                  generating
                      ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AsgColors.textInverse,
                        ),
                      )
                      : const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(
                generating ? 'Generando...' : 'Generar recomendaciones IA',
                textAlign: TextAlign.center,
                softWrap: true,
              ),
            )
            : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth >= 640 && textScale <= 1.3;
            if (horizontal && generateButton != null) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: headerIdentity),
                  const SizedBox(width: AsgSpacing.md),
                  generateButton,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                headerIdentity,
                if (generateButton != null) ...[
                  const SizedBox(height: AsgSpacing.md),
                  generateButton,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AiSummaryGrid extends StatelessWidget {
  const _AiSummaryGrid({required this.items});

  final List<AiRecommendationItem> items;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final total = items.length;
    final pending =
        items.where((e) => e.status == AiRecommendationStatus.pending).length;
    final accepted =
        items.where((e) => e.status == AiRecommendationStatus.accepted).length;
    final rejected =
        items.where((e) => e.status == AiRecommendationStatus.rejected).length;

    final cards = [
      _AiSummaryKpiData(
        label: 'Total',
        value: total,
        backgroundColor: AsgColors.surfaceBlue,
        borderColor: AsgColors.borderBlueSubtle,
        foregroundColor: AsgColors.brandPrimary,
      ),
      _AiSummaryKpiData(
        label: 'Pendientes',
        value: pending,
        backgroundColor: AsgColors.warningSurface,
        borderColor: AsgColors.warningBorder,
        foregroundColor: AsgColors.warning,
      ),
      _AiSummaryKpiData(
        label: 'Aceptadas',
        value: accepted,
        backgroundColor: AsgColors.successSurface,
        borderColor: AsgColors.eyebrowBorder,
        foregroundColor: AsgColors.actionSuccess,
      ),
      _AiSummaryKpiData(
        label: 'Rechazadas',
        value: rejected,
        backgroundColor: const Color(0xFFF5F7FA),
        borderColor: AsgColors.divider,
        foregroundColor: AsgColors.textMuted,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        if (maxWidth >= 600 && textScale <= 1.25) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: AsgSpacing.sm),
                Expanded(child: _AiSummaryKpiCard(data: cards[i])),
              ],
            ],
          );
        }

        if (maxWidth < 280 || (maxWidth < 340 && textScale >= 1.8)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: AsgSpacing.sm),
                _AiSummaryKpiCard(data: cards[i]),
              ],
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _AiSummaryKpiCard(data: cards[0])),
                const SizedBox(width: AsgSpacing.sm),
                Expanded(child: _AiSummaryKpiCard(data: cards[1])),
              ],
            ),
            const SizedBox(height: AsgSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _AiSummaryKpiCard(data: cards[2])),
                const SizedBox(width: AsgSpacing.sm),
                Expanded(child: _AiSummaryKpiCard(data: cards[3])),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _AiSummaryKpiData {
  const _AiSummaryKpiData({
    required this.label,
    required this.value,
    required this.backgroundColor,
    required this.borderColor,
    required this.foregroundColor,
  });

  final String label;
  final int value;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;
}

class _AiSummaryKpiCard extends StatelessWidget {
  const _AiSummaryKpiCard({required this.data});

  final _AiSummaryKpiData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AsgSpacing.md),
      decoration: BoxDecoration(
        color: data.backgroundColor,
        borderRadius: BorderRadius.circular(AsgRadii.card),
        border: Border.all(color: data.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            data.label,
            style: TextStyle(
              color: data.foregroundColor,
              fontSize: AsgTypography.bodySecondarySize,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AsgSpacing.xs),
          Text(
            '${data.value}',
            style: TextStyle(
              color: data.foregroundColor,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              height: 1.15,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _AiRecommendationsGrid extends StatelessWidget {
  const _AiRecommendationsGrid({
    required this.items,
    required this.reviewingId,
    required this.navigatingActionId,
    required this.onAccept,
    required this.onReject,
    required this.onOpenAction,
  });

  final List<AiRecommendationItem> items;
  final int? reviewingId;
  final int? navigatingActionId;
  final ValueChanged<AiRecommendationItem> onAccept;
  final ValueChanged<AiRecommendationItem> onReject;
  final ValueChanged<AiRecommendationItem> onOpenAction;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoColumns = constraints.maxWidth >= 680 && textScale <= 1.4;
        if (!useTwoColumns) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(height: AsgSpacing.md),
                _AiRecommendationCard(
                  key: ValueKey<int>(items[i].id),
                  item: items[i],
                  busy:
                      reviewingId == items[i].id ||
                      navigatingActionId == items[i].id,
                  stackActions: constraints.maxWidth < 380 || textScale >= 1.3,
                  onAccept: () => onAccept(items[i]),
                  onReject: () => onReject(items[i]),
                  onOpenAction: () => onOpenAction(items[i]),
                ),
              ],
            ],
          );
        }

        final rows = <Widget>[];
        final cardWidth = (constraints.maxWidth - AsgSpacing.md) / 2;
        final stackCardActions = cardWidth < 340 || textScale >= 1.25;
        for (var i = 0; i < items.length; i += 2) {
          if (i > 0) {
            rows.add(const SizedBox(height: AsgSpacing.md));
          }
          final first = items[i];
          final second = i + 1 < items.length ? items[i + 1] : null;
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _AiRecommendationCard(
                      key: ValueKey<int>(first.id),
                      item: first,
                      busy:
                          reviewingId == first.id ||
                          navigatingActionId == first.id,
                      stretchHeight: true,
                      stackActions: stackCardActions,
                      onAccept: () => onAccept(first),
                      onReject: () => onReject(first),
                      onOpenAction: () => onOpenAction(first),
                    ),
                  ),
                  const SizedBox(width: AsgSpacing.md),
                  Expanded(
                    child:
                        second != null
                            ? _AiRecommendationCard(
                              key: ValueKey<int>(second.id),
                              item: second,
                              busy:
                                  reviewingId == second.id ||
                                  navigatingActionId == second.id,
                              stretchHeight: true,
                              stackActions: stackCardActions,
                              onAccept: () => onAccept(second),
                              onReject: () => onReject(second),
                              onOpenAction: () => onOpenAction(second),
                            )
                            : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

class _AiRecommendationCard extends StatelessWidget {
  const _AiRecommendationCard({
    super.key,
    required this.item,
    required this.busy,
    this.stretchHeight = false,
    this.stackActions = false,
    required this.onAccept,
    required this.onReject,
    required this.onOpenAction,
  });

  final AiRecommendationItem item;
  final bool busy;
  final bool stretchHeight;
  final bool stackActions;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onOpenAction;

  (String label, IconData icon, Color accent, Color bg, Color fg) _statusStyle(
    AiRecommendationStatus status,
  ) => switch (status) {
    AiRecommendationStatus.pending => (
      'Pendiente de revisión',
      Icons.schedule_rounded,
      const Color(0xFFB77914),
      AsgColors.warningSurface,
      AsgColors.warning,
    ),
    AiRecommendationStatus.accepted => (
      'Aceptada',
      Icons.check_circle_outline_rounded,
      AsgColors.brandAccent,
      AsgColors.successSurface,
      AsgColors.success,
    ),
    AiRecommendationStatus.rejected => (
      'Rechazada',
      Icons.cancel_outlined,
      const Color(0xFF64748B),
      AsgColors.trackBackground,
      AsgColors.textMuted,
    ),
  };

  (Color bg, Color fg) _priorityColors(
    ImprovementPriority priority,
  ) => switch (priority) {
    ImprovementPriority.high => (AsgColors.errorSurface, AsgColors.error),
    ImprovementPriority.medium => (AsgColors.warningSurface, AsgColors.warning),
    ImprovementPriority.low => (AsgColors.successSurface, AsgColors.success),
  };

  @override
  Widget build(BuildContext context) {
    final (
      statusLabel,
      statusIcon,
      accentColor,
      statusBg,
      statusFg,
    ) = _statusStyle(item.status);
    final (priorityBg, priorityFg) = _priorityColors(item.priority);

    return Container(
      decoration: buildAsgCardDecoration(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AsgRadii.card),
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: accentColor, width: 4)),
          ),
          padding: const EdgeInsets.all(AsgSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: stretchHeight ? MainAxisSize.max : MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AsgSpacing.sm,
                  runSpacing: AsgSpacing.xs,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(AsgRadii.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(statusIcon, size: 14, color: statusFg),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              statusLabel,
                              style: TextStyle(
                                color: statusFg,
                                fontSize: AsgTypography.metadataSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 15,
                          color: AsgColors.brandPrimary,
                        ),
                        SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Propuesta IA',
                            style: TextStyle(
                              color: AsgColors.brandPrimary,
                              fontSize: AsgTypography.metadataSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AsgSpacing.sm),
              Text(
                item.title,
                style: const TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: AsgTypography.sectionSize,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              if (item.indicatorId != null) ...[
                const SizedBox(height: AsgSpacing.xs),
                Row(
                  children: [
                    const Icon(
                      Icons.link_rounded,
                      size: 16,
                      color: AsgColors.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Indicador asociado: ${item.indicatorId}',
                        style: const TextStyle(
                          color: AsgColors.textMuted,
                          fontSize: AsgTypography.metadataSize,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AsgSpacing.md),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AsgSpacing.md),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F7FA),
                  borderRadius: BorderRadius.circular(AsgRadii.sm),
                  border: Border.all(color: const Color(0xFFE7ECF2)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AsgSpacing.sm,
                        runSpacing: AsgSpacing.xs,
                        children: [
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.flag_outlined,
                                size: 16,
                                color: AsgColors.iconMuted,
                              ),
                              SizedBox(width: AsgSpacing.sm),
                              Flexible(
                                child: Text(
                                  'Prioridad',
                                  style: TextStyle(
                                    color: AsgColors.brandPrimary,
                                    fontSize: AsgTypography.bodySecondarySize,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: priorityBg,
                              borderRadius: BorderRadius.circular(
                                AsgRadii.pill,
                              ),
                            ),
                            child: Text(
                              item.priority.label,
                              style: TextStyle(
                                color: priorityFg,
                                fontSize: AsgTypography.metadataSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: AsgSpacing.md),
                      child: Divider(height: 1, color: AsgColors.divider),
                    ),
                    _AiDetailSection(
                      icon: Icons.track_changes_outlined,
                      label: 'Brecha identificada',
                      value: item.gapDescription,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AsgSpacing.md),
              _AiDetailSection(
                icon: Icons.checklist_rounded,
                label: 'Propuesta de mejora',
                value: item.description,
              ),
              if (item.justification != null &&
                  item.justification!.trim().isNotEmpty) ...[
                const SizedBox(height: AsgSpacing.md),
                _AiDetailSection(
                  icon: Icons.lightbulb_outline_rounded,
                  label: 'Justificación',
                  value: item.justification!.trim(),
                ),
              ],
              if (stretchHeight) const Spacer(),
              const SizedBox(height: AsgSpacing.md),
              if (item.status == AiRecommendationStatus.pending)
                _buildPendingActions()
              else if (item.status == AiRecommendationStatus.accepted)
                _buildAcceptedFooter()
              else
                const _InlineNoticeBanner(
                  message: 'Rechazada. No incorporada al plan de mejora.',
                  icon: Icons.cancel_outlined,
                  backgroundColor: Color(0xFFF1F5F9),
                  borderColor: AsgColors.divider,
                  foregroundColor: Color(0xFF526174),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPendingActions() {
    final rejectBtn = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: AsgColors.error,
        side: const BorderSide(color: AsgColors.error),
        minimumSize: const Size.fromHeight(44),
      ),
      onPressed: busy ? null : onReject,
      icon: const Icon(Icons.close_rounded, size: 18),
      label: const Text('Rechazar'),
    );

    final acceptBtn = FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
      onPressed: busy ? null : onAccept,
      icon: const Icon(Icons.check_rounded, size: 18),
      label: const Text('Aceptar propuesta'),
    );

    if (stackActions) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [rejectBtn, const SizedBox(height: AsgSpacing.sm), acceptBtn],
      );
    }

    return Row(
      children: [
        Expanded(flex: 3, child: rejectBtn),
        const SizedBox(width: AsgSpacing.sm),
        Expanded(flex: 4, child: acceptBtn),
      ],
    );
  }

  Widget _buildAcceptedFooter() {
    final hasLinkedAction =
        item.improvementActionId != null && item.improvementActionId! > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _InlineNoticeBanner(
          message: 'Incorporada al plan de mejora.',
          icon: Icons.check_circle_outline_rounded,
          backgroundColor: AsgColors.successSurface,
          borderColor: AsgColors.eyebrowBorder,
          foregroundColor: AsgColors.actionSuccess,
        ),
        if (hasLinkedAction) ...[
          const SizedBox(height: AsgSpacing.sm),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
            ),
            onPressed: busy ? null : onOpenAction,
            icon: const Icon(Icons.arrow_forward_rounded, size: 18),
            label: const Text('Ver acción de mejora'),
          ),
        ],
      ],
    );
  }
}

class _AiDetailSection extends StatelessWidget {
  const _AiDetailSection({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: AsgColors.iconMuted),
        ),
        const SizedBox(width: AsgSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: AsgTypography.bodySecondarySize,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  color: AsgColors.textPrimary,
                  fontSize: AsgTypography.bodySecondarySize,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InlineNoticeBanner extends StatelessWidget {
  const _InlineNoticeBanner({
    required this.message,
    required this.icon,
    required this.backgroundColor,
    required this.borderColor,
    required this.foregroundColor,
  });

  final String message;
  final IconData icon;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AsgSpacing.md),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: foregroundColor),
          const SizedBox(width: AsgSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: foregroundColor,
                fontSize: AsgTypography.bodySecondarySize,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomPlanCtaCard extends StatelessWidget {
  const _BottomPlanCtaCard({required this.onOpenPlan});

  final VoidCallback onOpenPlan;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    const identity = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AsgIconTile(
          icon: Icons.assignment_turned_in_outlined,
          color: AsgColors.brandPrimary,
          backgroundColor: AsgColors.surfaceBlue,
        ),
        SizedBox(width: AsgSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Convierte las recomendaciones en acciones',
                style: AsgTypography.section,
              ),
              SizedBox(height: 4),
              Text(
                'Organiza las acciones de mejora, establece responsables y da seguimiento al cumplimiento de tus acciones.',
                style: AsgTypography.bodySecondary,
              ),
            ],
          ),
        ),
      ],
    );

    final ctaButton = FilledButton.icon(
      onPressed: onOpenPlan,
      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
      label: const Text('Consultar plan de mejora'),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth >= 640 && textScale <= 1.3;
            if (horizontal) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Expanded(child: identity),
                  const SizedBox(width: AsgSpacing.md),
                  ctaButton,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                identity,
                const SizedBox(height: AsgSpacing.md),
                ctaButton,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AcceptAiRecommendationDialog extends ConsumerStatefulWidget {
  const _AcceptAiRecommendationDialog({
    required this.evaluationId,
    required this.recommendation,
  });

  final int evaluationId;
  final AiRecommendationItem recommendation;

  @override
  ConsumerState<_AcceptAiRecommendationDialog> createState() =>
      _AcceptAiRecommendationDialogState();
}

void _reconcileAiRecommendationAfterRouteRemoval(
  ProviderContainer container,
  AsgModalOperationScope scope,
  int evaluationId,
) {
  try {
    final currentAuth = container.read(authStateProvider);
    final currentAuthGen = container.read(apiClientProvider).authGeneration;
    final currentCompany = container.read(companyContextProvider);
    if (!scope.matchesSessionAndCompany(
      isAuthenticated: currentAuth.isAuthenticated,
      userId: currentAuth.user?.id,
      authGeneration: currentAuthGen,
      companyId: currentCompany.selectedCompanyId,
    )) {
      return;
    }
    container.invalidate(aiRecommendationsProvider(evaluationId));
    container.invalidate(improvementPlanBundleProvider(evaluationId));
  } on StateError {
    // Contenedor liberado externamente; omitir invalidación.
  }
}

class _AcceptAiRecommendationDialogState
    extends ConsumerState<_AcceptAiRecommendationDialog>
    with AsgModalRouteLifecycleMixin<_AcceptAiRecommendationDialog, bool> {
  late final TextEditingController _descCtrl;
  final _respCtrl = TextEditingController();
  late ImprovementPriority _priority;
  DateTime _targetDate = DateTime.now().add(const Duration(days: 30));
  String? _error;

  @override
  void initState() {
    super.initState();
    _descCtrl = TextEditingController(text: widget.recommendation.description);
    _priority = widget.recommendation.priority;
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _respCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!canStartModalWrite) return;
    if (_descCtrl.text.trim().isEmpty || _respCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Descripción y responsable son obligatorios.');
      return;
    }

    final container = ProviderScope.containerOf(context, listen: false);
    final initialAuth = container.read(authStateProvider);
    final initialCompany = container.read(companyContextProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
      companyId: initialCompany.selectedCompanyId,
    );

    if (!beginModalWrite()) return;
    setState(() {
      _error = null;
    });

    try {
      await ref
          .read(improvementRepositoryProvider)
          .reviewAiRecommendation(
            evaluationId: widget.evaluationId,
            recommendationId: widget.recommendation.id,
            decision: 'ACCEPT',
            description: _descCtrl.text,
            priority: _priority,
            responsible: _respCtrl.text,
            targetDate: _targetDate,
          );
      final status = completeOwnedModalRoute(
        true,
        onRouteUnavailable:
            (_) => _reconcileAiRecommendationAfterRouteRemoval(
              container,
              scope,
              widget.evaluationId,
            ),
      );
      if (status == AsgModalRouteCompletionStatus.deferredUntilCurrent &&
          mounted) {
        setState(() {});
      }
    } on ApiException catch (e) {
      markModalWriteRecoverableError();
      if (!mounted) return;
      setState(() {
        _error = e.message;
      });
    } catch (_) {
      markModalWriteRecoverableError();
      if (!mounted) return;
      setState(() {
        _error = 'No fue posible aceptar la recomendación.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = isModalInteractionLocked;
    final submitLabel =
        isModalSubmitting
            ? 'Guardando...'
            : (isModalDeferredCompletion ? 'Agregada' : 'Agregar al plan');

    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final priorityField = AsgSelectField<ImprovementPriority>(
      compact: true,
      label: 'Prioridad sugerida',
      labelIcon: Icons.flag_outlined,
      value: _priority,
      enabled: !locked,
      items:
          ImprovementPriority.values
              .map((p) => DropdownMenuItem(value: p, child: Text(p.label)))
              .toList(),
      onChanged:
          locked
              ? null
              : (v) {
                if (v != null) setState(() => _priority = v);
              },
    );

    final targetDateField = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Row(
          children: [
            Icon(
              Icons.calendar_today_outlined,
              size: 16,
              color: AsgColors.iconMuted,
            ),
            SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Text(
                'Fecha objetivo *',
                style: TextStyle(
                  color: AsgColors.textPrimary,
                  fontSize: AsgTypography.bodySecondarySize,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AsgSpacing.sm),
        InkWell(
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          onTap:
              locked
                  ? null
                  : () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _targetDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                    );
                    if (picked != null && mounted) {
                      setState(() => _targetDate = picked);
                    }
                  },
          child: InputDecorator(
            decoration: InputDecoration(
              enabled: !locked,
              fillColor:
                  locked ? AsgColors.surfaceMuted : AsgColors.surfaceDefault,
              suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
              constraints: const BoxConstraints(
                minHeight: AsgInteraction.minTouchTarget,
              ),
            ),
            child: Text(
              DateFormat('dd/MM/yyyy').format(_targetDate),
              style: TextStyle(
                color: locked ? AsgColors.textMuted : AsgColors.textPrimary,
                fontSize: AsgTypography.bodyPrimarySize,
              ),
            ),
          ),
        ),
      ],
    );

    return AppFormDialog(
      title: 'Integrar al plan de mejora',
      subtitle: widget.recommendation.title,
      icon: Icons.playlist_add_check_rounded,
      busy: shouldBlockModalDismissal,
      errorMessage: _error,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AsgTextField(
            label: 'Responsable',
            labelIcon: Icons.person_outline_rounded,
            requiredField: true,
            controller: _respCtrl,
            enabled: !locked,
            hintText: 'Persona o departamento responsable',
          ),
          const SizedBox(height: AsgSpacing.md),
          AsgTextField(
            label: 'Acción propuesta',
            labelIcon: Icons.checklist_rounded,
            requiredField: true,
            controller: _descCtrl,
            enabled: !locked,
            maxLines: 3,
            minLines: 2,
          ),
          const SizedBox(height: AsgSpacing.md),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 460 && textScale <= 1.3) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: priorityField),
                    const SizedBox(width: AsgSpacing.md),
                    Expanded(child: targetDateField),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  priorityField,
                  const SizedBox(height: AsgSpacing.md),
                  targetDateField,
                ],
              );
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: locked ? null : () => cancelOwnedModalRoute(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: locked ? null : _submit,
          child: Text(submitLabel),
        ),
      ],
    );
  }
}
