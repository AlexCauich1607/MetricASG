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
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AsgSpacing.lg,
                  0,
                  AsgSpacing.lg,
                  AsgSpacing.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Indicadores del autodiagnóstico',
                            style: TextStyle(
                              color: AsgColors.brandPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '${state.answeredCount}/${state.totalQuestions}',
                          style: const TextStyle(
                            color: AsgColors.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      pendingCount == 0
                          ? 'Todos los indicadores tienen respuesta seleccionada.'
                          : '$pendingCount indicador(es) pendiente(s) por responder.',
                      style: const TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: 13,
                      ),
                    ),
                    if (firstUnanswered != null) ...[
                      const SizedBox(height: AsgSpacing.md),
                      FilledButton.icon(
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
                    Expanded(
                      child: ListView.builder(
                        controller: scrollController,
                        itemCount: structure.ambits.length,
                        itemBuilder: (context, aIdx) {
                          final ambit = structure.ambits[aIdx];
                          final ambitColor = parseAsgColor(ambit.color);
                          final componentsById = {
                            for (final c in ambit.components) c.id: c.name,
                          };
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: AsgSpacing.md,
                            ),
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
                                        style: const TextStyle(
                                          color: AsgColors.textPrimary,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AsgSpacing.sm),
                                ...List.generate(ambit.indicators.length, (
                                  qIdx,
                                ) {
                                  final ind = ambit.indicators[qIdx];
                                  final isCurrent =
                                      aIdx == state.ambitIndex &&
                                      qIdx == state.questionIndex;
                                  final isAnswered = state.responses
                                      .containsKey(ind.id);
                                  final isSaved =
                                      state.savedResponses[ind.id] ==
                                      state.responses[ind.id];
                                  final compName =
                                      ind.componentId != null
                                          ? componentsById[ind.componentId]
                                          : null;

                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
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
                                        dense: true,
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
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        subtitle:
                                            compName != null
                                                ? Text(
                                                  compName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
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
                    ),
                  ],
                ),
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
    final role = ref.watch(companyContextProvider).selectedRole;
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
          maxWidth: 960,
          child: SafeArea(
            child:
                state.loading
                    ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(AsgSpacing.lg),
                        child: AsgUiState(
                          type: AsgUiStateType.loading,
                          title: 'Cargando evaluación...',
                        ),
                      ),
                    )
                    : state.loadErrorMessage != null
                    ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AsgSpacing.lg),
                        child: AsgUiState(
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
                        ),
                      ),
                    )
                    : _EvaluationBody(
                      state: state,
                      canEditRole: canEditRole,
                      canSubmitRole: canSubmitRole,
                      onSubmit: () => _confirmAndSubmit(context, ref, state),
                      onOpenNavigator:
                          () => _showQuestionNavigatorSheet(context, state),
                    ),
          ),
        ),
      ),
    );
  }
}

class _EvaluationBody extends ConsumerWidget {
  const _EvaluationBody({
    required this.state,
    required this.canEditRole,
    required this.canSubmitRole,
    required this.onSubmit,
    required this.onOpenNavigator,
  });

  final EvaluationState state;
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
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(AsgSpacing.lg),
          child: AsgUiState(
            type: AsgUiStateType.empty,
            title: 'Sin indicadores configurados',
            message: 'La metodología activa no contiene preguntas disponibles.',
          ),
        ),
      );
    }

    final total = state.totalQuestions;
    final progress = total > 0 ? state.answeredCount / total : 0.0;
    final ambitColor = parseAsgColor(ambit.color);
    final selectedAnswerId = state.responses[indicator.id];
    final controller = ref.read(evaluationControllerProvider.notifier);

    return Column(
      children: [
        Container(
          color: AsgColors.surfaceDefault,
          padding: const EdgeInsets.fromLTRB(
            AsgSpacing.lg,
            AsgSpacing.sm,
            AsgSpacing.lg,
            AsgSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AsgSpacing.sm,
                runSpacing: 2,
                children: [
                  Text(
                    'Pregunta ${state.currentQuestionNumber} de $total',
                    style: const TextStyle(
                      color: AsgColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${state.answeredCount}/$total respondidas',
                        style: const TextStyle(
                          color: AsgColors.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (state.savedCount != state.answeredCount)
                        Text(
                          '(${state.savedCount} guardadas)',
                          style: const TextStyle(
                            color: AsgColors.warning,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(AsgRadii.pill),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: AsgColors.trackBackground,
                  valueColor: AlwaysStoppedAnimation<Color>(ambitColor),
                ),
              ),
              const SizedBox(height: AsgSpacing.sm),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.list_alt_rounded, size: 16),
                      label: const Text('Índice'),
                      onPressed:
                          state.evidenceOperationPending
                              ? null
                              : onOpenNavigator,
                    ),
                    const SizedBox(width: AsgSpacing.sm),
                    ...List.generate(structure.ambits.length, (i) {
                      final item = structure.ambits[i];
                      final selected = i == state.ambitIndex;
                      final color = parseAsgColor(item.color);
                      return Padding(
                        padding: const EdgeInsets.only(right: AsgSpacing.sm),
                        child: ChoiceChip(
                          label: Text('${item.letter} · ${item.name}'),
                          selected: selected,
                          selectedColor: color.withValues(alpha: 0.16),
                          onSelected:
                              state.evidenceOperationPending
                                  ? null
                                  : (_) => controller.goToAmbit(i),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              if (state.autosaveStatus == AutosaveStatus.error &&
                  state.autosaveErrorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(AsgSpacing.md),
                  decoration: BoxDecoration(
                    color: AsgColors.errorSurface,
                    borderRadius: BorderRadius.circular(AsgRadii.sm),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: AsgColors.error),
                      const SizedBox(width: AsgSpacing.sm),
                      Expanded(
                        child: Text(
                          state.autosaveErrorMessage!,
                          style: const TextStyle(
                            color: AsgColors.error,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: controller.retrySaveDraft,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AsgSpacing.md),
              ],
              if (component != null) ...[
                Text(
                  component.name,
                  style: TextStyle(
                    color: ambitColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AsgSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (indicator.title != null &&
                          indicator.title!.isNotEmpty) ...[
                        Text(
                          indicator.title!,
                          style: const TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                      ],
                      Text(
                        indicator.question,
                        style: const TextStyle(
                          color: AsgColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AsgSpacing.md),
              ...indicator.answers.map((answer) {
                final isSelected = selectedAnswerId == answer.id;
                return Padding(
                  padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
                  child: Semantics(
                    button: true,
                    selected: isSelected,
                    child: Material(
                      color:
                          isSelected
                              ? AsgColors.surfaceBlue
                              : AsgColors.surfaceDefault,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AsgRadii.card),
                        side: BorderSide(
                          color:
                              isSelected
                                  ? AsgColors.brandPrimary
                                  : AsgColors.borderSubtle,
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AsgRadii.card),
                        onTap:
                            !canEditRole || state.evidenceOperationPending
                                ? null
                                : () => controller.selectAnswer(
                                  indicator.id,
                                  answer.id,
                                ),
                        child: Padding(
                          padding: const EdgeInsets.all(AsgSpacing.lg),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                isSelected
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                color:
                                    isSelected
                                        ? AsgColors.brandPrimary
                                        : AsgColors.textMuted,
                              ),
                              const SizedBox(width: AsgSpacing.md),
                              Expanded(
                                child: Text(
                                  answer.text,
                                  style: const TextStyle(
                                    color: AsgColors.textPrimary,
                                    fontSize: 14,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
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
              if (state.submitErrorMessage != null) ...[
                const SizedBox(height: AsgSpacing.md),
                Text(
                  state.submitErrorMessage!,
                  style: const TextStyle(
                    color: AsgColors.error,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
        Container(
          color: AsgColors.surfaceDefault,
          padding: const EdgeInsets.all(AsgSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      state.hasPrevious &&
                              !state.evidenceOperationPending &&
                              !state.submitting
                          ? controller.previousQuestion
                          : null,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Anterior'),
                ),
              ),
              const SizedBox(width: AsgSpacing.md),
              if (state.hasNext)
                Expanded(
                  child: FilledButton.icon(
                    onPressed:
                        !state.evidenceOperationPending && !state.submitting
                            ? controller.nextQuestion
                            : null,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: const Text('Siguiente'),
                  ),
                )
              else if (canSubmitRole)
                Expanded(
                  child: FilledButton.icon(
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
                            : const Icon(
                              Icons.check_circle_outline_rounded,
                              size: 18,
                            ),
                    label: Text(state.submitting ? 'Enviando...' : 'Finalizar'),
                  ),
                )
              else
                Expanded(
                  child: OutlinedButton(
                    onPressed: controller.flushSaveDraft,
                    child: const Text('Guardar borrador'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AutosaveChip extends StatelessWidget {
  const _AutosaveChip({required this.status, required this.onRetry});

  final AutosaveStatus status;
  final VoidCallback onRetry;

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

    return InkWell(
      borderRadius: BorderRadius.circular(AsgRadii.pill),
      onTap: status == AutosaveStatus.error ? onRetry : null,
      child: Container(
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
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
