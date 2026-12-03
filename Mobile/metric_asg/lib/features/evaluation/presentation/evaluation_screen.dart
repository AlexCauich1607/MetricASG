import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../evidence/data/camera_recovery_coordinator.dart';
import '../../evidence/presentation/indicator_evidences_panel.dart';
import 'evaluation_controller.dart';

class EvaluationScreen extends ConsumerStatefulWidget {
  const EvaluationScreen({super.key});

  @override
  ConsumerState<EvaluationScreen> createState() => _EvaluationScreenState();
}

class _EvaluationScreenState extends ConsumerState<EvaluationScreen>
    with WidgetsBindingObserver {
  bool _cameraRecoveryAttempted = false;
  final GlobalKey _questionRegionKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(evaluationControllerProvider.notifier).onAppResumed();
    }
  }

  Future<void> _maybeRecoverPendingCameraCapture() async {
    if (_cameraRecoveryAttempted) return;
    _cameraRecoveryAttempted = true;
    final outcome = await ref
        .read(cameraRecoveryCoordinatorProvider)
        .recoverInEvaluation(
          controller: ref.read(evaluationControllerProvider.notifier),
          currentState: ref.read(evaluationControllerProvider),
        );
    if (!mounted || outcome?.message == null) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(outcome!.message!)));
  }

  Future<void> _handleBackAttempt(
    BuildContext context,
    WidgetRef ref,
    EvaluationState state,
  ) async {
    if (state.submitting || state.evidenceOperationPending) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Espera a que finalice la operación en curso antes de salir.',
          ),
        ),
      );
      return;
    }

    if (!state.requiresExitConfirmation) {
      if (context.mounted) {
        context.pop();
      }
      return;
    }

    final shouldLeave = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Cambios pendientes'),
            content: const Text(
              'Hay respuestas que todavía no se han guardado en el servidor. ¿Deseas abandonar la evaluación?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Seguir aquí'),
              ),
              OutlinedButton(
                onPressed: () async {
                  Navigator.of(context).pop(false);
                  await ref
                      .read(evaluationControllerProvider.notifier)
                      .flushSaveDraft();
                },
                child: const Text('Guardar ahora'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Salir'),
              ),
            ],
          ),
    );

    if (shouldLeave == true && context.mounted) {
      context.pop();
    }
  }

  (int, int)? _findFirstUnanswered(EvaluationState state) {
    final structure = state.structure;
    if (structure == null) return null;
    for (var aIdx = 0; aIdx < structure.ambits.length; aIdx++) {
      final ambit = structure.ambits[aIdx];
      for (var qIdx = 0; qIdx < ambit.indicators.length; qIdx++) {
        if (!state.responses.containsKey(ambit.indicators[qIdx].id)) {
          return (aIdx, qIdx);
        }
      }
    }
    return null;
  }

  Future<void> _showQuestionNavigatorSheet(
    BuildContext context,
    EvaluationState state,
  ) async {
    final structure = state.structure;
    if (structure == null) return;
    final firstUnanswered = _findFirstUnanswered(state);
    final pendingCount = state.totalQuestions - state.answeredCount;
    final controller = ref.read(evaluationControllerProvider.notifier);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AsgColors.surfaceDefault,
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder: (context, scrollController) {
            return SafeArea(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(
                  AsgSpacing.lg,
                  0,
                  AsgSpacing.lg,
                  AsgSpacing.lg,
                ),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AsgIconTile(icon: Icons.list_alt_rounded),
                      const SizedBox(width: AsgSpacing.md),
                      Expanded(
                        child: AsgSectionHeader(
                          title: 'Indicadores del autodiagnóstico',
                          subtitle:
                              pendingCount == 0
                                  ? 'Todos los indicadores tienen respuesta seleccionada.'
                                  : '$pendingCount indicador(es) pendiente(s) por responder.',
                          trailing: _EvaluationStatusBadge(
                            icon: Icons.checklist_rounded,
                            label:
                                '${state.answeredCount}/${state.totalQuestions}',
                            foregroundColor: AsgColors.brandPrimary,
                            backgroundColor: AsgColors.surfaceBlue,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (firstUnanswered != null) ...[
                    const SizedBox(height: AsgSpacing.md),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(
                          0,
                          AsgInteraction.minTouchTarget,
                        ),
                      ),
                      onPressed: () {
                        controller.goToQuestion(
                          firstUnanswered.$1,
                          firstUnanswered.$2,
                        );
                        Navigator.of(sheetContext).pop();
                      },
                      icon: const Icon(Icons.bolt_rounded, size: 18),
                      label: const Text('Ir a primera pregunta pendiente'),
                    ),
                  ],
                  const SizedBox(height: AsgSpacing.md),
                  for (
                    var aIdx = 0;
                    aIdx < structure.ambits.length;
                    aIdx++
                  ) ...[
                    Builder(
                      builder: (context) {
                        final ambit = structure.ambits[aIdx];
                        final ambitColor = parseAsgColor(ambit.color);
                        final componentsById = {
                          for (final c in ambit.components) c.id: c.name,
                        };
                        return Padding(
                          padding: const EdgeInsets.only(bottom: AsgSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 13,
                                    backgroundColor: ambitColor.withValues(
                                      alpha: 0.16,
                                    ),
                                    child: Text(
                                      ambit.letter,
                                      style: TextStyle(
                                        color: darkenAsgColor(ambitColor),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AsgSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      ambit.name,
                                      style: AsgTypography.bodyPrimary.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AsgSpacing.sm),
                              ...List.generate(ambit.indicators.length, (qIdx) {
                                final ind = ambit.indicators[qIdx];
                                final isCurrent =
                                    aIdx == state.ambitIndex &&
                                    qIdx == state.questionIndex;
                                final isAnswered = state.responses.containsKey(
                                  ind.id,
                                );
                                final isSaved =
                                    state.savedResponses[ind.id] ==
                                    state.responses[ind.id];
                                final compName =
                                    ind.componentId != null
                                        ? componentsById[ind.componentId]
                                        : null;

                                return Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AsgSpacing.xs,
                                  ),
                                  child: Material(
                                    color:
                                        isCurrent
                                            ? AsgColors.surfaceBlue
                                            : AsgColors.surfaceMuted,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        AsgRadii.sm,
                                      ),
                                      side: BorderSide(
                                        color:
                                            isCurrent
                                                ? AsgColors.brandPrimary
                                                : AsgColors.borderSubtle,
                                        width: isCurrent ? 1.5 : 1,
                                      ),
                                    ),
                                    child: ListTile(
                                      minVerticalPadding: AsgSpacing.sm,
                                      onTap: () {
                                        controller.goToQuestion(aIdx, qIdx);
                                        Navigator.of(sheetContext).pop();
                                      },
                                      leading: Icon(
                                        isAnswered
                                            ? (isSaved
                                                ? Icons.check_circle_rounded
                                                : Icons.schedule_rounded)
                                            : Icons
                                                .radio_button_unchecked_rounded,
                                        size: 20,
                                        color:
                                            isAnswered
                                                ? (isSaved
                                                    ? AsgColors.success
                                                    : AsgColors.warning)
                                                : AsgColors.textMuted,
                                      ),
                                      title: Text(
                                        ind.title?.isNotEmpty == true
                                            ? ind.title!
                                            : ind.question,
                                        style: AsgTypography.bodySecondary
                                            .copyWith(
                                              color: AsgColors.textPrimary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      subtitle:
                                          compName != null
                                              ? Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 2,
                                                ),
                                                child: Text(
                                                  compName,
                                                  style: AsgTypography.metadata,
                                                ),
                                              )
                                              : null,
                                    ),
                                  ),
                                );
                              }),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _confirmAndSubmit(
    BuildContext context,
    WidgetRef ref,
    EvaluationState state,
  ) async {
    if (state.answeredCount != state.totalQuestions) {
      final structure = state.structure;
      final firstPending = _findFirstUnanswered(state);
      final missingTotal = state.totalQuestions - state.answeredCount;
      final missingByAmbit = <String>[
        if (structure != null)
          for (final ambit in structure.ambits)
            if (ambit.indicators.any((i) => !state.responses.containsKey(i.id)))
              '${ambit.letter} · ${ambit.name}: ${ambit.indicators.where((i) => !state.responses.containsKey(i.id)).length} pendiente(s)',
      ];

      await showDialog<void>(
        context: context,
        builder:
            (dialogContext) => AppFormDialog(
              title: 'Autodiagnóstico incompleto',
              subtitle:
                  'Responde todos los indicadores antes de enviar tu evaluación oficial.',
              icon: Icons.pending_actions_rounded,
              iconColor: AsgColors.warning,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Faltan $missingTotal de ${state.totalQuestions} indicadores por responder:',
                    style: const TextStyle(
                      color: AsgColors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: AsgSpacing.sm),
                  ...missingByAmbit.map(
                    (line) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.circle,
                            size: 6,
                            color: AsgColors.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              line,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cerrar'),
                ),
                if (firstPending != null)
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(dialogContext).pop();
                      ref
                          .read(evaluationControllerProvider.notifier)
                          .goToQuestion(firstPending.$1, firstPending.$2);
                    },
                    icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: const Text('Ir a pregunta pendiente'),
                  ),
              ],
            ),
      );
      return;
    }

    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Finalizar autodiagnóstico',
      message:
          'Una vez enviada, la evaluación pasará a estado completado, calculará la puntuación oficial ASG en el servidor y cerrará el periodo editable. ¿Deseas continuar?',
      confirmLabel: 'Finalizar evaluación',
      cancelLabel: 'Seguir revisando',
      icon: Icons.verified_outlined,
      iconColor: AsgColors.actionSuccess,
    );

    if (!confirmed) return;

    final result =
        await ref.read(evaluationControllerProvider.notifier).submit();
    if (result != null && context.mounted) {
      ref.invalidate(dashboardProvider);
      context.go('/analysis');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<EvaluationState>(evaluationControllerProvider, (previous, next) {
      if (!_cameraRecoveryAttempted &&
          !next.loading &&
          next.loadErrorMessage == null &&
          next.structure != null) {
        Future.microtask(_maybeRecoverPendingCameraCapture);
      }
    });

    final state = ref.watch(evaluationControllerProvider);
    final companyContext = ref.watch(companyContextProvider);
    final role = companyContext.selectedRole;
    final companyName = companyContext.selectedMembership?.companyName;
    final canEditRole = role?.canEditDraft ?? false;
    final canSubmitRole = role?.canSubmitEvaluation ?? false;

    if (!_cameraRecoveryAttempted &&
        !state.loading &&
        state.loadErrorMessage == null &&
        state.structure != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _maybeRecoverPendingCameraCapture();
        }
      });
    }

    return LayoutBuilder(
      builder: (context, screenConstraints) {
        final effectiveScreenWidth =
            screenConstraints.hasBoundedWidth
                ? screenConstraints.maxWidth
                : MediaQuery.sizeOf(context).width;
        final horizontalPadding =
            effectiveScreenWidth < AsgBreakpoints.compactMax
                ? AsgSpacing.lg
                : AsgSpacing.xl;
        final maxAutosaveChipWidth = math.max(
          120.0,
          effectiveScreenWidth - 140.0,
        );

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) {
              _handleBackAttempt(context, ref, state);
            }
          },
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Autodiagnóstico ASG'),
              leading: IconButton(
                tooltip: 'Volver',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => _handleBackAttempt(context, ref, state),
              ),
              actions: [
                if (!state.loading && state.structure != null)
                  IconButton(
                    tooltip: 'Índice de preguntas y pendientes',
                    onPressed:
                        state.evidenceOperationPending || state.submitting
                            ? null
                            : () => _showQuestionNavigatorSheet(context, state),
                    icon: const Icon(Icons.list_alt_rounded),
                  ),
                _AutosaveChip(
                  status: state.autosaveStatus,
                  maxWidth: maxAutosaveChipWidth,
                  onRetry:
                      () =>
                          ref
                              .read(evaluationControllerProvider.notifier)
                              .retrySaveDraft(),
                ),
                const SizedBox(width: AsgSpacing.sm),
              ],
            ),
            body: AsgPageCanvas(
              maxWidth: 1120,
              child: SafeArea(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: AsgSpacing.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AsgPageHeader(
                        eyebrow: 'Evaluación empresarial',
                        eyebrowIcon: Icons.fact_check_outlined,
                        title: 'Autodiagnóstico',
                        subtitle:
                            'Responde los indicadores correspondientes a tu evaluación ASG.',
                        trailing:
                            companyName != null && companyName.isNotEmpty
                                ? _EvaluationStatusBadge(
                                  icon: Icons.apartment_rounded,
                                  label: companyName,
                                  foregroundColor: AsgColors.brandPrimary,
                                  backgroundColor: AsgColors.surfaceBlue,
                                )
                                : null,
                      ),
                      const SizedBox(height: AsgSpacing.lg),
                      if (state.loading)
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AsgUiState(
                              type: AsgUiStateType.loading,
                              title: 'Cargando evaluación...',
                            ),
                            SizedBox(height: AsgSpacing.md),
                            AsgSkeletonList(itemCount: 3),
                          ],
                        )
                      else if (state.loadErrorMessage != null)
                        AsgUiState(
                          type: AsgUiStateType.error,
                          title: 'Evaluación no disponible',
                          message: state.loadErrorMessage,
                          actionLabel:
                              state.companyContextInvalidated
                                  ? 'Volver al inicio'
                                  : 'Reintentar',
                          onAction: () {
                            if (state.companyContextInvalidated) {
                              context.go('/home');
                            } else {
                              ref
                                  .read(evaluationControllerProvider.notifier)
                                  .load();
                            }
                          },
                        )
                      else
                        _EvaluationBody(
                          state: state,
                          questionRegionKey: _questionRegionKey,
                          canEditRole: canEditRole,
                          canSubmitRole: canSubmitRole,
                          onSubmit:
                              () => _confirmAndSubmit(context, ref, state),
                          onOpenNavigator:
                              () => _showQuestionNavigatorSheet(context, state),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EvaluationBody extends ConsumerWidget {
  const _EvaluationBody({
    required this.state,
    required this.questionRegionKey,
    required this.canEditRole,
    required this.canSubmitRole,
    required this.onSubmit,
    required this.onOpenNavigator,
  });

  final EvaluationState state;
  final GlobalKey questionRegionKey;
  final bool canEditRole;
  final bool canSubmitRole;
  final VoidCallback onSubmit;
  final VoidCallback onOpenNavigator;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final structure = state.structure;
    final ambit = state.currentAmbit;
    final indicator = state.currentIndicator;
    final component = state.currentComponent;

    if (structure == null || ambit == null || indicator == null) {
      return const AsgUiState(
        type: AsgUiStateType.empty,
        title: 'Sin indicadores configurados',
        message: 'La metodología activa no contiene preguntas disponibles.',
      );
    }

    final total = state.totalQuestions;
    final progress = total > 0 ? state.answeredCount / total : 0.0;
    final ambitColor = parseAsgColor(ambit.color);
    final ambitDarkColor = darkenAsgColor(ambitColor);
    final selectedAnswerBackground = compositeOver(
      ambitColor.withValues(alpha: 0.10),
      AsgColors.surfaceDefault,
    );
    final selectedAnswerAccent = resolveAccessibleForegroundColor(
      preferred: ambitDarkColor,
      background: selectedAnswerBackground,
      minContrast: 3.0,
      baseCanvas: AsgColors.surfaceDefault,
    );
    final selectedAnswerTextColor = resolveAccessibleForegroundColor(
      preferred: AsgColors.textPrimary,
      background: selectedAnswerBackground,
      minContrast: 4.5,
      baseCanvas: AsgColors.surfaceDefault,
    );
    final selectedAnswerId = state.responses[indicator.id];
    final controller = ref.read(evaluationControllerProvider.notifier);

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        const minContextWidth = 320.0;
        const minQuestionWidth = 540.0;
        const contextFlex = 4;
        const questionFlex = 7;
        const totalFlex = contextFlex + questionFlex;
        const columnGap = AsgSpacing.lg;
        final minTwoRegionWidth =
            math.max(
              minContextWidth * totalFlex / contextFlex,
              minQuestionWidth * totalFlex / questionFlex,
            ) +
            columnGap;
        final twoRegions =
            textScale < 1.8 && constraints.maxWidth >= minTwoRegionWidth;
        final cardPadding =
            constraints.maxWidth < AsgBreakpoints.compactMax
                ? AsgSpacing.lg
                : AsgSpacing.xl;

        final progressCard = Container(
          key: const ValueKey('evaluation_progress_card'),
          decoration: buildAsgCardDecoration(),
          padding: EdgeInsets.all(cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AsgSpacing.sm,
                runSpacing: AsgSpacing.xs,
                children: [
                  Text(
                    'Pregunta ${state.currentQuestionNumber} de $total',
                    style: AsgTypography.bodyPrimary.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Wrap(
                    spacing: AsgSpacing.xs,
                    runSpacing: AsgSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${state.answeredCount}/$total respondidas',
                        style: AsgTypography.metadata.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (state.savedCount != state.answeredCount)
                        Text(
                          '(${state.savedCount} guardadas)',
                          style: AsgTypography.metadata.copyWith(
                            color: AsgColors.warning,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AsgSpacing.sm),
              ClipRRect(
                borderRadius: BorderRadius.circular(AsgRadii.pill),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: AsgColors.trackBackground,
                  valueColor: AlwaysStoppedAnimation<Color>(ambitColor),
                ),
              ),
              const SizedBox(height: AsgSpacing.md),
              Wrap(
                spacing: AsgSpacing.sm,
                runSpacing: AsgSpacing.sm,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.list_alt_rounded, size: 16),
                    label: const Text('Índice'),
                    onPressed:
                        state.evidenceOperationPending || state.submitting
                            ? null
                            : onOpenNavigator,
                  ),
                  ...List.generate(structure.ambits.length, (i) {
                    final item = structure.ambits[i];
                    final selected = i == state.ambitIndex;
                    final color = parseAsgColor(item.color);
                    return ChoiceChip(
                      avatar: Icon(
                        resolveAsgAmbitIcon(
                          letter: item.letter,
                          name: item.name,
                        ),
                        size: 16,
                        color:
                            selected
                                ? darkenAsgColor(color)
                                : AsgColors.iconMuted,
                      ),
                      label: Text('${item.letter} · ${item.name}'),
                      selected: selected,
                      selectedColor: color.withValues(alpha: 0.16),
                      onSelected:
                          state.evidenceOperationPending || state.submitting
                              ? null
                              : (_) => controller.goToAmbit(i),
                    );
                  }),
                ],
              ),
            ],
          ),
        );

        final questionAndNavRegion = KeyedSubtree(
          key: questionRegionKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.autosaveStatus == AutosaveStatus.error &&
                  state.autosaveErrorMessage != null) ...[
                Container(
                  key: const ValueKey('evaluation_autosave_error_banner'),
                  padding: const EdgeInsets.all(AsgSpacing.md),
                  decoration: BoxDecoration(
                    color: AsgColors.errorSurface,
                    borderRadius: BorderRadius.circular(AsgRadii.card),
                    border: Border.all(
                      color: AsgColors.error.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AsgSpacing.sm,
                    runSpacing: AsgSpacing.xs,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: AsgColors.error,
                          ),
                          const SizedBox(width: AsgSpacing.sm),
                          Flexible(
                            child: Text(
                              state.autosaveErrorMessage!,
                              style: AsgTypography.bodySecondary.copyWith(
                                color: AsgColors.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(
                            0,
                            AsgInteraction.minTouchTarget,
                          ),
                        ),
                        onPressed: controller.retrySaveDraft,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AsgSpacing.md),
              ],
              Container(
                key: const ValueKey('evaluation_question_card'),
                decoration: buildAsgCardDecoration(),
                padding: EdgeInsets.all(cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AsgSpacing.sm,
                      runSpacing: AsgSpacing.xs,
                      children: [
                        _EvaluationStatusBadge(
                          icon: resolveAsgAmbitIcon(
                            letter: ambit.letter,
                            name: ambit.name,
                          ),
                          label: '${ambit.letter} · ${ambit.name}',
                          foregroundColor: ambitDarkColor,
                          backgroundColor: ambitColor.withValues(alpha: 0.14),
                        ),
                        _EvaluationStatusBadge(
                          icon: Icons.tag_rounded,
                          label:
                              'Indicador ${state.currentQuestionNumber}/$total',
                          foregroundColor: AsgColors.brandPrimary,
                          backgroundColor: AsgColors.surfaceBlue,
                        ),
                      ],
                    ),
                    if (component != null) ...[
                      const SizedBox(height: AsgSpacing.sm),
                      Text(
                        component.name,
                        style: AsgTypography.bodySecondary.copyWith(
                          color: ambitDarkColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    if (indicator.title != null &&
                        indicator.title!.isNotEmpty) ...[
                      const SizedBox(height: AsgSpacing.sm),
                      Text(indicator.title!, style: AsgTypography.section),
                    ],
                    const SizedBox(height: AsgSpacing.sm),
                    Text(
                      indicator.question,
                      style: AsgTypography.bodyPrimary.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                      ),
                    ),
                    const Divider(
                      height: AsgSpacing.xl,
                      thickness: 1,
                      color: AsgColors.divider,
                    ),
                    ...indicator.answers.map((answer) {
                      final isSelected = selectedAnswerId == answer.id;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
                        child: Semantics(
                          button: true,
                          selected: isSelected,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: AsgInteraction.minTouchTarget,
                            ),
                            child: Material(
                              color:
                                  isSelected
                                      ? selectedAnswerBackground
                                      : AsgColors.surfaceMuted,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AsgRadii.card,
                                ),
                                side: BorderSide(
                                  color:
                                      isSelected
                                          ? selectedAnswerAccent
                                          : AsgColors.borderSubtle,
                                  width: isSelected ? 2 : 1,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(
                                  AsgRadii.card,
                                ),
                                onTap:
                                    !canEditRole ||
                                            state.evidenceOperationPending
                                        ? null
                                        : () => controller.selectAnswer(
                                          indicator.id,
                                          answer.id,
                                        ),
                                child: Padding(
                                  padding: const EdgeInsets.all(AsgSpacing.lg),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        isSelected
                                            ? Icons.radio_button_checked_rounded
                                            : Icons
                                                .radio_button_unchecked_rounded,
                                        color:
                                            isSelected
                                                ? selectedAnswerAccent
                                                : AsgColors.textMuted,
                                      ),
                                      const SizedBox(width: AsgSpacing.md),
                                      Expanded(
                                        child: Text(
                                          answer.text,
                                          style: AsgTypography.bodyPrimary
                                              .copyWith(
                                                color:
                                                    isSelected
                                                        ? selectedAnswerTextColor
                                                        : AsgColors.textPrimary,
                                                fontWeight:
                                                    isSelected
                                                        ? FontWeight.w600
                                                        : FontWeight.w400,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                    if (state.submitErrorMessage != null) ...[
                      const SizedBox(height: AsgSpacing.md),
                      Container(
                        padding: const EdgeInsets.all(AsgSpacing.md),
                        decoration: BoxDecoration(
                          color: AsgColors.errorSurface,
                          borderRadius: BorderRadius.circular(AsgRadii.sm),
                        ),
                        child: Text(
                          state.submitErrorMessage!,
                          style: AsgTypography.bodySecondary.copyWith(
                            color: AsgColors.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AsgSpacing.md),
              IndicatorEvidencesPanel(
                evaluationId: state.evaluationId,
                indicatorId: indicator.id,
                ambitIndex: state.ambitIndex,
                questionIndex: state.questionIndex,
                canEdit: state.canEditEvidenceFor(
                  indicator.id,
                  canEditRole: canEditRole,
                ),
                onOperationPendingChanged:
                    controller.setEvidenceOperationPending,
              ),
              const SizedBox(height: AsgSpacing.md),
              _EvaluationNavigationBar(
                state: state,
                canSubmitRole: canSubmitRole,
                controller: controller,
                onSubmit: onSubmit,
              ),
            ],
          ),
        );

        if (twoRegions) {
          return Row(
            key: const ValueKey('evaluation_two_region_layout'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: contextFlex, child: progressCard),
              const SizedBox(width: columnGap),
              Expanded(flex: questionFlex, child: questionAndNavRegion),
            ],
          );
        }

        return Column(
          key: const ValueKey('evaluation_single_column_layout'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            progressCard,
            const SizedBox(height: AsgSpacing.lg),
            questionAndNavRegion,
          ],
        );
      },
    );
  }
}

class _EvaluationNavigationBar extends StatelessWidget {
  const _EvaluationNavigationBar({
    required this.state,
    required this.canSubmitRole,
    required this.controller,
    required this.onSubmit,
  });

  final EvaluationState state;
  final bool canSubmitRole;
  final EvaluationController controller;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final prevButton = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, AsgInteraction.minTouchTarget),
      ),
      onPressed:
          state.hasPrevious &&
                  !state.evidenceOperationPending &&
                  !state.submitting
              ? controller.previousQuestion
              : null,
      icon: const Icon(Icons.arrow_back_rounded, size: 18),
      label: const Text('Anterior'),
    );

    final Widget primaryButton;
    if (state.hasNext) {
      primaryButton = FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, AsgInteraction.minTouchTarget),
        ),
        onPressed:
            !state.evidenceOperationPending && !state.submitting
                ? controller.nextQuestion
                : null,
        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
        label: const Text('Siguiente'),
      );
    } else if (canSubmitRole) {
      primaryButton = FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, AsgInteraction.minTouchTarget),
        ),
        onPressed:
            !state.submitting &&
                    !state.evidenceOperationPending &&
                    state.autosaveStatus != AutosaveStatus.error
                ? onSubmit
                : null,
        icon:
            state.submitting
                ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AsgColors.textInverse,
                  ),
                )
                : const Icon(Icons.check_circle_outline_rounded, size: 18),
        label: Text(state.submitting ? 'Enviando...' : 'Finalizar'),
      );
    } else {
      primaryButton = OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, AsgInteraction.minTouchTarget),
        ),
        onPressed: controller.flushSaveDraft,
        child: const Text('Guardar borrador'),
      );
    }

    return Container(
      key: const ValueKey('evaluation_navigation_bar'),
      decoration: buildAsgCardDecoration(),
      padding: const EdgeInsets.all(AsgSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final stackButtons = constraints.maxWidth < 340 || textScale >= 1.8;
          if (stackButtons) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                primaryButton,
                const SizedBox(height: AsgSpacing.sm),
                prevButton,
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: prevButton),
              const SizedBox(width: AsgSpacing.md),
              Expanded(child: primaryButton),
            ],
          );
        },
      ),
    );
  }
}

class _EvaluationStatusBadge extends StatelessWidget {
  const _EvaluationStatusBadge({
    required this.icon,
    required this.label,
    required this.foregroundColor,
    required this.backgroundColor,
  });

  final IconData icon;
  final String label;
  final Color foregroundColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AsgSpacing.sm,
        vertical: AsgSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AsgRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foregroundColor),
          const SizedBox(width: AsgSpacing.xs),
          Flexible(
            child: Text(
              label,
              style: AsgTypography.metadata.copyWith(
                color: foregroundColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AutosaveChip extends StatelessWidget {
  const _AutosaveChip({
    required this.status,
    required this.onRetry,
    this.maxWidth,
  });

  final AutosaveStatus status;
  final VoidCallback onRetry;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final (String label, Color color, IconData icon) = switch (status) {
      AutosaveStatus.idle => (
        'Sin cambios',
        AsgColors.textMuted,
        Icons.cloud_queue_rounded,
      ),
      AutosaveStatus.pending => (
        'Pendiente',
        AsgColors.warning,
        Icons.schedule_rounded,
      ),
      AutosaveStatus.saving => (
        'Guardando...',
        AsgColors.brandPrimary,
        Icons.sync_rounded,
      ),
      AutosaveStatus.saved => (
        'Guardado',
        AsgColors.success,
        Icons.cloud_done_outlined,
      ),
      AutosaveStatus.error => (
        'Error',
        AsgColors.error,
        Icons.cloud_off_rounded,
      ),
    };

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AsgRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth ?? double.infinity),
      child: InkWell(
        borderRadius: BorderRadius.circular(AsgRadii.pill),
        onTap: status == AutosaveStatus.error ? onRetry : null,
        child:
            status == AutosaveStatus.error
                ? ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: AsgInteraction.minTouchTarget,
                    minHeight: AsgInteraction.minTouchTarget,
                  ),
                  child: Center(widthFactor: 1, child: pill),
                )
                : pill,
      ),
    );
  }
}
