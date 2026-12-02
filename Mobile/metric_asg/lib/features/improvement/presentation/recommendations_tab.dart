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
import '../data/improvement_repository.dart';
import '../models/improvement_models.dart';

class RecommendationsTab extends ConsumerStatefulWidget {
  const RecommendationsTab({
    super.key,
    required this.evaluationId,
    required this.canManage,
  });

  final int evaluationId;
  final bool canManage;

  @override
  ConsumerState<RecommendationsTab> createState() => _RecommendationsTabState();
}

class _RecommendationsTabState extends ConsumerState<RecommendationsTab> {
  bool _generating = false;
  bool _openingAcceptDialog = false;
  int? _reviewingId;
  String? _actionMessage;

  Future<void> _generate() async {
    if (_generating) return;
    setState(() {
      _generating = true;
      _actionMessage = null;
    });
    try {
      await ref
          .read(improvementRepositoryProvider)
          .generateAiRecommendations(widget.evaluationId);
      if (!mounted) return;
      ref.invalidate(aiRecommendationsProvider(widget.evaluationId));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _actionMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () =>
            _actionMessage =
                'Las recomendaciones por IA no están disponibles en este momento.',
      );
    } finally {
      if (mounted) {
        setState(() => _generating = false);
      }
    }
  }

  Future<void> _acceptRecommendation(AiRecommendationItem item) async {
    if (_reviewingId != null || _openingAcceptDialog) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final initialAuth = container.read(authStateProvider);
    final initialCompany = container.read(companyContextProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
      companyId: initialCompany.selectedCompanyId,
    );
    _openingAcceptDialog = true;
    try {
      final accepted = await showAppFormDialog<bool>(
        context: context,
        onRouteDisposed: () => _openingAcceptDialog = false,
        builder:
            (_) => _AcceptAiRecommendationDialog(
              evaluationId: widget.evaluationId,
              recommendation: item,
            ),
      );
      if (accepted == true) {
        try {
          final currentAuth = container.read(authStateProvider);
          final currentAuthGen =
              container.read(apiClientProvider).authGeneration;
          final currentCompany = container.read(companyContextProvider);
          if (scope.matchesSessionAndCompany(
            isAuthenticated: currentAuth.isAuthenticated,
            userId: currentAuth.user?.id,
            authGeneration: currentAuthGen,
            companyId: currentCompany.selectedCompanyId,
          )) {
            container.invalidate(
              aiRecommendationsProvider(widget.evaluationId),
            );
            container.invalidate(
              improvementPlanBundleProvider(widget.evaluationId),
            );
            if (mounted) {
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
      _openingAcceptDialog = false;
    }
  }

  Future<void> _rejectRecommendation(AiRecommendationItem item) async {
    if (_reviewingId != null) return;
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Descartar recomendación',
      message:
          '¿Deseas rechazar "${item.title}"? No se añadirá al plan de mejora.',
      confirmLabel: 'Rechazar',
      destructive: true,
      icon: Icons.cancel_outlined,
    );
    if (!confirmed) return;

    setState(() {
      _reviewingId = item.id;
      _actionMessage = null;
    });
    try {
      await ref
          .read(improvementRepositoryProvider)
          .reviewAiRecommendation(
            evaluationId: widget.evaluationId,
            recommendationId: item.id,
            decision: 'REJECT',
          );
      if (!mounted) return;
      ref.invalidate(aiRecommendationsProvider(widget.evaluationId));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _actionMessage = e.message);
    } finally {
      if (mounted) {
        setState(() => _reviewingId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final aiAsync = ref.watch(aiRecommendationsProvider(widget.evaluationId));
    final resultAsync = ref.watch(
      evaluationResultByIdProvider(widget.evaluationId),
    );

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(aiRecommendationsProvider(widget.evaluationId));
        ref.invalidate(evaluationResultByIdProvider(widget.evaluationId));
      },
      child: ListView(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        children: [
          AsgSectionHeader(
            title: 'Recomendaciones estratégicas (IA)',
            subtitle:
                'Propuestas generadas a partir de tus brechas evaluadas para integrarlas al plan.',
            trailing:
                widget.canManage
                    ? FilledButton.icon(
                      onPressed: _generating ? null : _generate,
                      icon:
                          _generating
                              ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AsgColors.textInverse,
                                ),
                              )
                              : const Icon(
                                Icons.auto_awesome_rounded,
                                size: 18,
                              ),
                      label: Text(_generating ? 'Generando...' : 'Generar IA'),
                    )
                    : null,
          ),
          if (_actionMessage != null) ...[
            const SizedBox(height: AsgSpacing.sm),
            Text(
              _actionMessage!,
              style: const TextStyle(
                color: AsgColors.error,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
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
                    type: AsgUiStateType.info,
                    title: 'Recomendaciones IA no disponibles',
                    message: err.toString(),
                    actionLabel: 'Reintentar',
                    onAction:
                        () => ref.invalidate(
                          aiRecommendationsProvider(widget.evaluationId),
                        ),
                  ),
              data: (items) {
                if (items.isEmpty) {
                  return const AsgUiState(
                    type: AsgUiStateType.empty,
                    icon: Icons.auto_awesome_outlined,
                    title: 'Sin recomendaciones generadas',
                    message:
                        'Presiona "Generar IA" para obtener sugerencias de mejora basadas en esta evaluación.',
                  );
                }

                return Column(
                  children:
                      items
                          .map(
                            (item) => Padding(
                              padding: const EdgeInsets.only(
                                bottom: AsgSpacing.md,
                              ),
                              child: _AiRecommendationCard(
                                item: item,
                                busy: _reviewingId == item.id,
                                onAccept: () => _acceptRecommendation(item),
                                onReject: () => _rejectRecommendation(item),
                              ),
                            ),
                          )
                          .toList(),
                );
              },
            ),
          const SizedBox(height: AsgSpacing.lg),
          const AsgSectionHeader(
            title: 'Retroalimentación por ámbito',
            subtitle: 'Orientaciones convencionales de la metodología oficial.',
          ),
          const SizedBox(height: AsgSpacing.sm),
          resultAsync.when(
            loading: () => const LinearProgressIndicator(),
            error:
                (_, __) => const Text(
                  'No fue posible cargar la retroalimentación convencional.',
                  style: TextStyle(color: AsgColors.textMuted),
                ),
            data: (result) {
              if (result == null) {
                return const SizedBox.shrink();
              }
              return Column(
                children:
                    result.ambits
                        .where(
                          (a) =>
                              a.feedback != null &&
                              a.feedback!.trim().isNotEmpty,
                        )
                        .map(
                          (ambit) => Padding(
                            padding: const EdgeInsets.only(
                              bottom: AsgSpacing.md,
                            ),
                            child: AsgAmbitMetricCard(
                              ambit: ambit,
                              feedbackSummary: ambit.feedback,
                            ),
                          ),
                        )
                        .toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AiRecommendationCard extends StatelessWidget {
  const _AiRecommendationCard({
    required this.item,
    required this.busy,
    required this.onAccept,
    required this.onReject,
  });

  final AiRecommendationItem item;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final (Color badgeColor, Color badgeBg) = switch (item.status) {
      AiRecommendationStatus.pending => (
        AsgColors.warning,
        AsgColors.warningSurface,
      ),
      AiRecommendationStatus.accepted => (
        AsgColors.success,
        AsgColors.successSurface,
      ),
      AiRecommendationStatus.rejected => (
        AsgColors.textMuted,
        AsgColors.trackBackground,
      ),
    };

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
                    item.title,
                    style: const TextStyle(
                      color: AsgColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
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
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(AsgRadii.pill),
                  ),
                  child: Text(
                    item.status.label,
                    style: TextStyle(
                      color: badgeColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Brecha: ${item.gapDescription}',
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.description,
              style: const TextStyle(
                color: AsgColors.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            if (item.justification != null &&
                item.justification!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.justification!,
                style: const TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ],
            const SizedBox(height: AsgSpacing.sm),
            Text(
              'Prioridad sugerida: ${item.priority.label}',
              style: const TextStyle(
                color: AsgColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (item.status == AiRecommendationStatus.pending) ...[
              const SizedBox(height: AsgSpacing.md),
              Wrap(
                spacing: AsgSpacing.sm,
                runSpacing: AsgSpacing.sm,
                children: [
                  FilledButton.icon(
                    onPressed: busy ? null : onAccept,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Aceptar y agregar al plan'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AsgColors.error,
                      side: const BorderSide(color: AsgColors.error),
                    ),
                    onPressed: busy ? null : onReject,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Rechazar'),
                  ),
                ],
              ),
            ],
          ],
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

    return AppFormDialog(
      title: 'Integrar al plan de mejora',
      subtitle: widget.recommendation.title,
      icon: Icons.playlist_add_check_rounded,
      busy: shouldBlockModalDismissal,
      errorMessage: _error,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _respCtrl,
            enabled: !locked,
            decoration: const InputDecoration(labelText: 'Responsable *'),
          ),
          const SizedBox(height: AsgSpacing.sm),
          TextField(
            controller: _descCtrl,
            enabled: !locked,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Descripción *'),
          ),
          const SizedBox(height: AsgSpacing.sm),
          DropdownButtonFormField<ImprovementPriority>(
            value: _priority,
            decoration: const InputDecoration(labelText: 'Prioridad'),
            items:
                ImprovementPriority.values
                    .map(
                      (p) => DropdownMenuItem(value: p, child: Text(p.label)),
                    )
                    .toList(),
            onChanged:
                locked
                    ? null
                    : (v) {
                      if (v != null) setState(() => _priority = v);
                    },
          ),
          const SizedBox(height: AsgSpacing.sm),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Fecha objetivo'),
            subtitle: Text(DateFormat('dd/MM/yyyy').format(_targetDate)),
            trailing: const Icon(Icons.calendar_today_outlined),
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
