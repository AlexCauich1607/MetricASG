import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../evidence/presentation/indicator_evidences_panel.dart';
import 'evaluation_controller.dart';

class EvaluationScreen extends ConsumerWidget {
  const EvaluationScreen({super.key});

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

  Future<void> _confirmAndSubmit(
    BuildContext context,
    WidgetRef ref,
    EvaluationState state,
  ) async {
    if (state.answeredCount != state.totalQuestions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Responde todos los indicadores antes de finalizar.'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Finalizar autodiagnóstico'),
            content: const Text(
              'Una vez enviada, la evaluación pasará a estado completado y calculará la puntuación oficial en el servidor. ¿Deseas continuar?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Finalizar'),
              ),
            ],
          ),
    );

    if (confirmed != true) return;

    final result =
        await ref.read(evaluationControllerProvider.notifier).submit();
    if (result != null && context.mounted) {
      ref.invalidate(dashboardProvider);
      context.go('/analysis');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(evaluationControllerProvider);
    final role = ref.watch(companyContextProvider).selectedRole;
    final canEditRole = role?.canEditDraft ?? false;
    final canSubmitRole = role?.canSubmitEvaluation ?? false;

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
        body: SafeArea(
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
  });

  final EvaluationState state;
  final bool canEditRole;
  final bool canSubmitRole;
  final VoidCallback onSubmit;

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
                  Text(
                    '${state.answeredCount}/$total respondidas',
                    style: const TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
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
                  children: List.generate(structure.ambits.length, (i) {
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
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (answer.maturityName != null &&
                                        answer.maturityName!.isNotEmpty) ...[
                                      Text(
                                        answer.maturityName!,
                                        style: TextStyle(
                                          color:
                                              isSelected
                                                  ? AsgColors.brandPrimary
                                                  : AsgColors.textMuted,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                    ],
                                    Text(
                                      answer.text,
                                      style: const TextStyle(
                                        color: AsgColors.textPrimary,
                                        fontSize: 14,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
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
