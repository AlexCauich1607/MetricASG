import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/asg_app_bar.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../data/improvement_repository.dart';
import '../models/improvement_models.dart';

class ImprovementScreen extends ConsumerStatefulWidget {
  const ImprovementScreen({super.key});

  @override
  ConsumerState<ImprovementScreen> createState() => _ImprovementScreenState();
}

class _ImprovementScreenState extends ConsumerState<ImprovementScreen> {
  int? _selectedEvaluationId;
  int? _lastCompanyId;
  ImprovementStatus? _statusFilter;
  int? _updatingActionId;

  Future<void> _updateStatus(
    int evaluationId,
    ImprovementAction action,
    ImprovementStatus nextStatus,
  ) async {
    if (_updatingActionId != null) return;
    setState(() => _updatingActionId = action.id);
    try {
      await ref
          .read(improvementRepositoryProvider)
          .updateActionStatus(
            evaluationId: evaluationId,
            actionId: action.id,
            status: nextStatus,
          );
      if (!mounted) return;
      ref.invalidate(improvementPlanBundleProvider(evaluationId));
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) {
        setState(() => _updatingActionId = null);
      }
    }
  }

  Future<void> _showCreateActionDialog(int evaluationId) async {
    final titleCtrl = TextEditingController();
    final gapCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final respCtrl = TextEditingController();
    var priority = ImprovementPriority.medium;
    var targetDate = DateTime.now().add(const Duration(days: 30));
    String? errorMsg;
    var saving = false;

    final created = await showDialog<bool>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: const Text('Nueva acción de mejora'),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: titleCtrl,
                          enabled: !saving,
                          decoration: const InputDecoration(
                            labelText: 'Título *',
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        TextField(
                          controller: gapCtrl,
                          enabled: !saving,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Brecha identificada *',
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        TextField(
                          controller: descCtrl,
                          enabled: !saving,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Descripción *',
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        TextField(
                          controller: respCtrl,
                          enabled: !saving,
                          decoration: const InputDecoration(
                            labelText: 'Responsable *',
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        DropdownButtonFormField<ImprovementPriority>(
                          value: priority,
                          decoration: const InputDecoration(
                            labelText: 'Prioridad',
                          ),
                          items:
                              ImprovementPriority.values
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p,
                                      child: Text(p.label),
                                    ),
                                  )
                                  .toList(),
                          onChanged:
                              saving
                                  ? null
                                  : (v) {
                                    if (v != null) {
                                      setDialogState(() => priority = v);
                                    }
                                  },
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Fecha objetivo'),
                          subtitle: Text(
                            DateFormat('dd/MM/yyyy').format(targetDate),
                          ),
                          trailing: const Icon(Icons.calendar_today_outlined),
                          onTap:
                              saving
                                  ? null
                                  : () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: targetDate,
                                      firstDate: DateTime(2020),
                                      lastDate: DateTime(2035),
                                    );
                                    if (picked != null) {
                                      setDialogState(() => targetDate = picked);
                                    }
                                  },
                        ),
                        if (errorMsg != null) ...[
                          const SizedBox(height: AsgSpacing.sm),
                          Text(
                            errorMsg!,
                            style: const TextStyle(
                              color: AsgColors.error,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed:
                          saving
                              ? null
                              : () => Navigator.of(context).pop(false),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed:
                          saving
                              ? null
                              : () async {
                                if (titleCtrl.text.trim().isEmpty ||
                                    gapCtrl.text.trim().isEmpty ||
                                    descCtrl.text.trim().isEmpty ||
                                    respCtrl.text.trim().isEmpty) {
                                  setDialogState(() {
                                    errorMsg =
                                        'Completa todos los campos obligatorios.';
                                  });
                                  return;
                                }
                                setDialogState(() {
                                  saving = true;
                                  errorMsg = null;
                                });
                                try {
                                  await ref
                                      .read(improvementRepositoryProvider)
                                      .createAction(
                                        evaluationId: evaluationId,
                                        title: titleCtrl.text,
                                        gapDescription: gapCtrl.text,
                                        description: descCtrl.text,
                                        priority: priority,
                                        responsible: respCtrl.text,
                                        targetDate: targetDate,
                                      );
                                  if (context.mounted) {
                                    Navigator.of(context).pop(true);
                                  }
                                } on ApiException catch (e) {
                                  setDialogState(() {
                                    saving = false;
                                    errorMsg = e.message;
                                  });
                                }
                              },
                      child: Text(saving ? 'Guardando...' : 'Crear'),
                    ),
                  ],
                ),
          ),
    );

    titleCtrl.dispose();
    gapCtrl.dispose();
    descCtrl.dispose();
    respCtrl.dispose();

    if (created == true) {
      ref.invalidate(improvementPlanBundleProvider(evaluationId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final companyState = ref.watch(companyContextProvider);
    final companyId = companyState.selectedCompanyId;
    if (_lastCompanyId != companyId) {
      _lastCompanyId = companyId;
      _selectedEvaluationId = null;
      _statusFilter = null;
    }

    final evaluationsAsync = ref.watch(completedEvaluationsForPlanProvider);
    final canManage =
        companyState.selectedRole?.canManageImprovementActions ?? false;
    final evaluations = evaluationsAsync.valueOrNull ?? const [];
    final resolvedEvalId =
        evaluations.isEmpty
            ? null
            : (evaluations.any((e) => e.evaluationId == _selectedEvaluationId)
                ? _selectedEvaluationId!
                : evaluations.first.evaluationId);

    return Scaffold(
      appBar: const AsgAppBar(),
      floatingActionButton:
          canManage && resolvedEvalId != null
              ? FloatingActionButton.extended(
                backgroundColor: AsgColors.brandPrimary,
                foregroundColor: AsgColors.textInverse,
                onPressed: () => _showCreateActionDialog(resolvedEvalId),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Nueva acción'),
              )
              : null,
      body: SafeArea(
        child:
            companyId == null
                ? const Padding(
                  padding: EdgeInsets.all(AsgSpacing.lg),
                  child: AsgUiState(
                    type: AsgUiStateType.empty,
                    title: 'Selecciona una empresa',
                    message:
                        'Elige una empresa para consultar su plan de mejora.',
                  ),
                )
                : evaluationsAsync.when(
                  loading:
                      () => const Center(child: CircularProgressIndicator()),
                  error:
                      (err, _) => Padding(
                        padding: const EdgeInsets.all(AsgSpacing.lg),
                        child: AsgUiState(
                          type: AsgUiStateType.error,
                          title: 'Error al consultar evaluaciones',
                          message: err.toString(),
                          actionLabel: 'Reintentar',
                          onAction:
                              () => ref.invalidate(
                                completedEvaluationsForPlanProvider,
                              ),
                        ),
                      ),
                  data: (evaluations) {
                    if (evaluations.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(AsgSpacing.lg),
                        child: AsgUiState(
                          type: AsgUiStateType.empty,
                          title: 'Sin evaluaciones completadas',
                          message:
                              'Los planes de mejora se vinculan a una evaluación ASG completada.',
                        ),
                      );
                    }

                    final activeEvalId = resolvedEvalId!;

                    final bundleAsync = ref.watch(
                      improvementPlanBundleProvider(activeEvalId),
                    );

                    return RefreshIndicator(
                      onRefresh: () async {
                        ref.invalidate(completedEvaluationsForPlanProvider);
                        ref.invalidate(
                          improvementPlanBundleProvider(activeEvalId),
                        );
                      },
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(
                          AsgSpacing.lg,
                          AsgSpacing.lg,
                          AsgSpacing.lg,
                          88,
                        ),
                        children: [
                          const Text(
                            'Plan de mejora',
                            style: TextStyle(
                              color: AsgColors.brandPrimary,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: AsgSpacing.md),
                          DropdownButtonFormField<int>(
                            value: activeEvalId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Evaluación asociada',
                            ),
                            items:
                                evaluations
                                    .map(
                                      (ev) => DropdownMenuItem<int>(
                                        value: ev.evaluationId,
                                        child: Text(
                                          'Evaluación #${ev.evaluationId} · ${DateFormat('dd/MM/yyyy').format(ev.date)} (${ev.globalScore.toStringAsFixed(1)}/10)',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _selectedEvaluationId = val);
                              }
                            },
                          ),
                          const SizedBox(height: AsgSpacing.md),
                          bundleAsync.when(
                            loading:
                                () => const AsgUiState(
                                  type: AsgUiStateType.loading,
                                  title: 'Cargando acciones de mejora...',
                                ),
                            error:
                                (err, _) => AsgUiState(
                                  type: AsgUiStateType.error,
                                  title: 'No se pudo cargar el plan de mejora',
                                  message: err.toString(),
                                  actionLabel: 'Reintentar',
                                  onAction:
                                      () => ref.invalidate(
                                        improvementPlanBundleProvider(
                                          activeEvalId,
                                        ),
                                      ),
                                ),
                            data: (bundle) {
                              if (bundle == null) {
                                return const SizedBox.shrink();
                              }
                              final filtered =
                                  _statusFilter == null
                                      ? bundle.actions
                                      : bundle.actions
                                          .where(
                                            (a) => a.status == _statusFilter,
                                          )
                                          .toList();

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _ProgressCard(progress: bundle.progress),
                                  const SizedBox(height: AsgSpacing.md),
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: AsgSpacing.sm,
                                          ),
                                          child: FilterChip(
                                            label: const Text('Todas'),
                                            selected: _statusFilter == null,
                                            onSelected:
                                                (_) => setState(
                                                  () => _statusFilter = null,
                                                ),
                                          ),
                                        ),
                                        ...ImprovementStatus.values.map(
                                          (st) => Padding(
                                            padding: const EdgeInsets.only(
                                              right: AsgSpacing.sm,
                                            ),
                                            child: FilterChip(
                                              label: Text(st.label),
                                              selected: _statusFilter == st,
                                              onSelected:
                                                  (_) => setState(
                                                    () => _statusFilter = st,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: AsgSpacing.md),
                                  if (filtered.isEmpty)
                                    const AsgUiState(
                                      type: AsgUiStateType.empty,
                                      title: 'Sin acciones para mostrar',
                                      message:
                                          'No hay acciones registradas con el filtro actual.',
                                    )
                                  else
                                    ...filtered.map(
                                      (action) => Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: AsgSpacing.md,
                                        ),
                                        child: _ActionCard(
                                          action: action,
                                          canManage: canManage,
                                          updating:
                                              _updatingActionId == action.id,
                                          onStatusChange:
                                              (nextStatus) => _updateStatus(
                                                activeEvalId,
                                                action,
                                                nextStatus,
                                              ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.progress});

  final ImprovementProgress progress;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Avance del plan',
                  style: TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${progress.progressPercentage.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(AsgRadii.pill),
              child: LinearProgressIndicator(
                value: (progress.progressPercentage / 100).clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: AsgColors.trackBackground,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  AsgColors.actionSuccess,
                ),
              ),
            ),
            const SizedBox(height: AsgSpacing.sm),
            Wrap(
              spacing: AsgSpacing.md,
              runSpacing: 4,
              children: [
                Text(
                  'Total: ${progress.total}',
                  style: const TextStyle(fontSize: 12),
                ),
                Text(
                  'Pendientes: ${progress.pending}',
                  style: const TextStyle(fontSize: 12),
                ),
                Text(
                  'En progreso: ${progress.inProgress}',
                  style: const TextStyle(fontSize: 12),
                ),
                Text(
                  'Completadas: ${progress.completed}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.action,
    required this.canManage,
    required this.updating,
    required this.onStatusChange,
  });

  final ImprovementAction action;
  final bool canManage;
  final bool updating;
  final ValueChanged<ImprovementStatus> onStatusChange;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    action.title,
                    style: const TextStyle(
                      color: AsgColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AsgSpacing.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: action.status.backgroundColor,
                    borderRadius: BorderRadius.circular(AsgRadii.pill),
                  ),
                  child: Text(
                    action.status.label,
                    style: TextStyle(
                      color: action.status.foregroundColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              action.description,
              style: const TextStyle(
                color: AsgColors.textMuted,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: AsgSpacing.sm),
            Wrap(
              spacing: AsgSpacing.md,
              runSpacing: 4,
              children: [
                Text(
                  'Prioridad: ${action.priority.label}',
                  style: const TextStyle(
                    color: AsgColors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Responsable: ${action.responsible}',
                  style: const TextStyle(
                    color: AsgColors.textPrimary,
                    fontSize: 12,
                  ),
                ),
                Text(
                  'Meta: ${DateFormat('dd/MM/yyyy').format(action.targetDate)}',
                  style: const TextStyle(
                    color: AsgColors.textPrimary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            if (canManage) ...[
              const SizedBox(height: AsgSpacing.md),
              DropdownButtonFormField<ImprovementStatus>(
                value: action.status,
                decoration: const InputDecoration(
                  labelText: 'Actualizar estado',
                  isDense: true,
                ),
                items:
                    ImprovementStatus.values
                        .map(
                          (st) => DropdownMenuItem(
                            value: st,
                            child: Text(st.label),
                          ),
                        )
                        .toList(),
                onChanged:
                    updating
                        ? null
                        : (next) {
                          if (next != null && next != action.status) {
                            onStatusChange(next);
                          }
                        },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
