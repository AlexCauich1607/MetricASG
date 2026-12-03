import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/asg_app_bar.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../data/improvement_repository.dart';
import '../models/improvement_models.dart';
import 'recommendations_tab.dart';

class ImprovementScreen extends ConsumerStatefulWidget {
  const ImprovementScreen({super.key});

  @override
  ConsumerState<ImprovementScreen> createState() => _ImprovementScreenState();
}

class _ImprovementScreenState extends ConsumerState<ImprovementScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _searchController = TextEditingController();
  int? _selectedEvaluationId;
  int? _lastCompanyId;
  ImprovementStatus? _statusFilter;
  String _searchQuery = '';
  int? _updatingActionId;
  bool _openingActionDialog = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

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
    if (_openingActionDialog) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final initialAuth = container.read(authStateProvider);
    final initialCompany = container.read(companyContextProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
      companyId: initialCompany.selectedCompanyId,
    );
    _openingActionDialog = true;
    try {
      final created = await showAppFormDialog<bool>(
        context: context,
        onRouteDisposed: () => _openingActionDialog = false,
        builder: (_) => ImprovementActionFormDialog(evaluationId: evaluationId),
      );

      if (created == true) {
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
            container.invalidate(improvementPlanBundleProvider(evaluationId));
          }
        } on StateError {
          // Contenedor liberado externamente.
        }
      }
    } finally {
      _openingActionDialog = false;
    }
  }

  Future<void> _showEditActionDialog(
    int evaluationId,
    ImprovementAction action,
  ) async {
    if (_openingActionDialog) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final initialAuth = container.read(authStateProvider);
    final initialCompany = container.read(companyContextProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
      companyId: initialCompany.selectedCompanyId,
    );
    _openingActionDialog = true;
    try {
      final updated = await showAppFormDialog<bool>(
        context: context,
        onRouteDisposed: () => _openingActionDialog = false,
        builder:
            (_) => ImprovementActionFormDialog(
              evaluationId: evaluationId,
              initialAction: action,
            ),
      );

      if (updated == true) {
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
            container.invalidate(improvementPlanBundleProvider(evaluationId));
          }
        } on StateError {
          // Contenedor liberado externamente.
        }
      }
    } finally {
      _openingActionDialog = false;
    }
  }

  Future<void> _showActionDetailDialog(
    int evaluationId,
    ImprovementAction action,
    bool canManage,
  ) async {
    await showAppFormDialog<void>(
      context: context,
      barrierDismissible: true,
      builder:
          (dialogContext) => AppFormDialog(
            title: action.title,
            subtitle:
                'Meta: ${DateFormat('dd/MM/yyyy').format(action.targetDate)} · Prioridad ${action.priority.label}',
            icon: Icons.assignment_turned_in_outlined,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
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
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: AsgSpacing.md),
                _DetailBlock(
                  label: 'Brecha identificada',
                  value: action.gapDescription,
                ),
                _DetailBlock(label: 'Descripción', value: action.description),
                _DetailBlock(label: 'Responsable', value: action.responsible),
                _DetailBlock(
                  label: 'Última actualización',
                  value: DateFormat(
                    'dd/MM/yyyy HH:mm',
                  ).format(action.updatedAt.toLocal()),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => popOwnedModalRouteSafely<void>(dialogContext),
                child: const Text('Cerrar'),
              ),
              if (canManage)
                FilledButton.icon(
                  onPressed: () {
                    popOwnedModalRouteSafely<void>(dialogContext);
                    _showEditActionDialog(evaluationId, action);
                  },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Editar acción'),
                ),
            ],
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final companyState = ref.watch(companyContextProvider);
    final companyId = companyState.selectedCompanyId;
    if (_lastCompanyId != companyId) {
      _lastCompanyId = companyId;
      _selectedEvaluationId = null;
      _statusFilter = null;
      _searchQuery = '';
      _searchController.clear();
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
      body: AsgPageCanvas(
        child: SafeArea(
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
                        () => const Padding(
                          padding: EdgeInsets.all(AsgSpacing.lg),
                          child: AsgSkeletonList(itemCount: 3),
                        ),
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

                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AsgSpacing.lg,
                              AsgSpacing.md,
                              AsgSpacing.lg,
                              AsgSpacing.sm,
                            ),
                            child: DropdownButtonFormField<int>(
                              value: activeEvalId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Evaluación asociada',
                              ),
                              items:
                                  evaluations.map((ev) {
                                    final score = ev.globalScore;
                                    final scoreLabel =
                                        (score != null &&
                                                score.isFinite &&
                                                score >= 0.0 &&
                                                score <= 10.0)
                                            ? '${score.toStringAsFixed(1)}/10'
                                            : 'N/D';
                                    return DropdownMenuItem<int>(
                                      value: ev.evaluationId,
                                      child: Text(
                                        'Evaluación #${ev.evaluationId} · ${DateFormat('dd/MM/yyyy').format(ev.date)} ($scoreLabel)',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }).toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _selectedEvaluationId = val);
                                }
                              },
                            ),
                          ),
                          Material(
                            color: AsgColors.surfaceDefault,
                            child: TabBar(
                              controller: _tabController,
                              labelColor: AsgColors.brandPrimary,
                              unselectedLabelColor: AsgColors.textMuted,
                              indicatorColor: AsgColors.brandPrimary,
                              tabs: const [
                                Tab(text: 'Plan de mejora'),
                                Tab(text: 'Recomendaciones'),
                              ],
                            ),
                          ),
                          Expanded(
                            child: TabBarView(
                              controller: _tabController,
                              children: [
                                _buildPlanTab(activeEvalId, canManage),
                                RecommendationsTab(
                                  evaluationId: activeEvalId,
                                  canManage: canManage,
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
        ),
      ),
    );
  }

  Widget _buildPlanTab(int activeEvalId, bool canManage) {
    final bundleAsync = ref.watch(improvementPlanBundleProvider(activeEvalId));

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(completedEvaluationsForPlanProvider);
        ref.invalidate(improvementPlanBundleProvider(activeEvalId));
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AsgSpacing.lg,
          AsgSpacing.lg,
          AsgSpacing.lg,
          96,
        ),
        children: [
          bundleAsync.when(
            loading: () => const AsgSkeletonList(itemCount: 3),
            error:
                (err, _) => AsgUiState(
                  type: AsgUiStateType.error,
                  title: 'No se pudo cargar el plan de mejora',
                  message: err.toString(),
                  actionLabel: 'Reintentar',
                  onAction:
                      () => ref.invalidate(
                        improvementPlanBundleProvider(activeEvalId),
                      ),
                ),
            data: (bundle) {
              if (bundle == null) {
                return const SizedBox.shrink();
              }

              final query = _searchQuery.trim().toLowerCase();
              final filtered =
                  bundle.actions.where((a) {
                    final matchesStatus =
                        _statusFilter == null || a.status == _statusFilter;
                    if (!matchesStatus) return false;
                    if (query.isEmpty) return true;
                    return a.title.toLowerCase().contains(query) ||
                        a.gapDescription.toLowerCase().contains(query) ||
                        a.responsible.toLowerCase().contains(query);
                  }).toList();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ProgressCard(progress: bundle.progress),
                  const SizedBox(height: AsgSpacing.md),
                  TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      labelText: 'Buscar acción, brecha o responsable',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon:
                          _searchQuery.isNotEmpty
                              ? IconButton(
                                tooltip: 'Limpiar búsqueda',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                                icon: const Icon(Icons.close_rounded),
                              )
                              : null,
                    ),
                  ),
                  const SizedBox(height: AsgSpacing.sm),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: AsgSpacing.sm),
                          child: FilterChip(
                            label: Text('Todas (${bundle.actions.length})'),
                            selected: _statusFilter == null,
                            onSelected:
                                (_) => setState(() => _statusFilter = null),
                          ),
                        ),
                        ...ImprovementStatus.values.map((st) {
                          final count =
                              bundle.actions
                                  .where((a) => a.status == st)
                                  .length;
                          return Padding(
                            padding: const EdgeInsets.only(
                              right: AsgSpacing.sm,
                            ),
                            child: FilterChip(
                              label: Text('${st.label} ($count)'),
                              selected: _statusFilter == st,
                              onSelected:
                                  (_) => setState(() => _statusFilter = st),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: AsgSpacing.md),
                  if (filtered.isEmpty)
                    const AsgUiState(
                      type: AsgUiStateType.empty,
                      title: 'Sin acciones para mostrar',
                      message:
                          'No hay acciones registradas que coincidan con los filtros actuales.',
                    )
                  else
                    ...filtered.map(
                      (action) => Padding(
                        padding: const EdgeInsets.only(bottom: AsgSpacing.md),
                        child: _ActionCard(
                          action: action,
                          canManage: canManage,
                          updating: _updatingActionId == action.id,
                          onStatusChange:
                              (nextStatus) => _updateStatus(
                                activeEvalId,
                                action,
                                nextStatus,
                              ),
                          onOpenDetail:
                              () => _showActionDetailDialog(
                                activeEvalId,
                                action,
                                canManage,
                              ),
                          onEdit:
                              () => _showEditActionDialog(activeEvalId, action),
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
  }
}

class _DetailBlock extends StatelessWidget {
  const _DetailBlock({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AsgColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: AsgColors.textPrimary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
        ],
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
    required this.onOpenDetail,
    required this.onEdit,
  });

  final ImprovementAction action;
  final bool canManage;
  final bool updating;
  final ValueChanged<ImprovementStatus> onStatusChange;
  final VoidCallback onOpenDetail;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(AsgRadii.card),
        onTap: onOpenDetail,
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
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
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
              const SizedBox(height: AsgSpacing.sm),
              Wrap(
                spacing: AsgSpacing.sm,
                runSpacing: AsgSpacing.xs,
                children: [
                  TextButton.icon(
                    onPressed: onOpenDetail,
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: const Text('Detalle'),
                  ),
                  if (canManage)
                    TextButton.icon(
                      onPressed: updating ? null : onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Editar'),
                    ),
                ],
              ),
              if (canManage) ...[
                const SizedBox(height: AsgSpacing.sm),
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
      ),
    );
  }
}

class ImprovementActionFormDialog extends ConsumerStatefulWidget {
  const ImprovementActionFormDialog({
    super.key,
    required this.evaluationId,
    this.initialAction,
  });

  final int evaluationId;
  final ImprovementAction? initialAction;

  bool get isEditing => initialAction != null;

  @override
  ConsumerState<ImprovementActionFormDialog> createState() =>
      _ImprovementActionFormDialogState();
}

void _reconcileImprovementPlanAfterRouteRemoval(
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
    container.invalidate(improvementPlanBundleProvider(evaluationId));
  } on StateError {
    // Contenedor liberado externamente; omitir invalidación.
  }
}

class _ImprovementActionFormDialogState
    extends ConsumerState<ImprovementActionFormDialog>
    with AsgModalRouteLifecycleMixin<ImprovementActionFormDialog, bool> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _gapCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _respCtrl;
  late ImprovementPriority _priority;
  late ImprovementStatus _status;
  late DateTime _targetDate;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialAction;
    _titleCtrl = TextEditingController(text: initial?.title ?? '');
    _gapCtrl = TextEditingController(text: initial?.gapDescription ?? '');
    _descCtrl = TextEditingController(text: initial?.description ?? '');
    _respCtrl = TextEditingController(text: initial?.responsible ?? '');
    _priority = initial?.priority ?? ImprovementPriority.medium;
    _status = initial?.status ?? ImprovementStatus.pending;
    _targetDate =
        initial?.targetDate ?? DateTime.now().add(const Duration(days: 30));
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _gapCtrl.dispose();
    _descCtrl.dispose();
    _respCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!canStartModalWrite) return;
    if (_titleCtrl.text.trim().isEmpty ||
        _gapCtrl.text.trim().isEmpty ||
        _descCtrl.text.trim().isEmpty ||
        _respCtrl.text.trim().isEmpty) {
      setState(() {
        _errorMsg = 'Completa todos los campos obligatorios.';
      });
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
      _errorMsg = null;
    });

    try {
      final repo = ref.read(improvementRepositoryProvider);
      if (widget.isEditing) {
        await repo.updateAction(
          evaluationId: widget.evaluationId,
          actionId: widget.initialAction!.id,
          title: _titleCtrl.text,
          gapDescription: _gapCtrl.text,
          description: _descCtrl.text,
          priority: _priority,
          responsible: _respCtrl.text,
          targetDate: _targetDate,
          status: _status,
        );
      } else {
        await repo.createAction(
          evaluationId: widget.evaluationId,
          title: _titleCtrl.text,
          gapDescription: _gapCtrl.text,
          description: _descCtrl.text,
          priority: _priority,
          responsible: _respCtrl.text,
          targetDate: _targetDate,
        );
      }
      final status = completeOwnedModalRoute(
        true,
        onRouteUnavailable:
            (_) => _reconcileImprovementPlanAfterRouteRemoval(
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
        _errorMsg = e.message;
      });
    } catch (_) {
      markModalWriteRecoverableError();
      if (!mounted) return;
      setState(() {
        _errorMsg = 'No fue posible guardar la acción de mejora.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = isModalInteractionLocked;
    final submitLabel =
        isModalSubmitting
            ? 'Guardando...'
            : (isModalDeferredCompletion
                ? 'Guardado'
                : (widget.isEditing ? 'Guardar cambios' : 'Crear'));

    return AppFormDialog(
      title:
          widget.isEditing
              ? 'Editar acción de mejora'
              : 'Nueva acción de mejora',
      icon: widget.isEditing ? Icons.edit_note_rounded : Icons.add_task_rounded,
      busy: shouldBlockModalDismissal,
      errorMessage: _errorMsg,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _titleCtrl,
            enabled: !locked,
            decoration: const InputDecoration(labelText: 'Título *'),
          ),
          const SizedBox(height: AsgSpacing.sm),
          TextField(
            controller: _gapCtrl,
            enabled: !locked,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Brecha identificada *',
            ),
          ),
          const SizedBox(height: AsgSpacing.sm),
          TextField(
            controller: _descCtrl,
            enabled: !locked,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Descripción *'),
          ),
          const SizedBox(height: AsgSpacing.sm),
          TextField(
            controller: _respCtrl,
            enabled: !locked,
            decoration: const InputDecoration(labelText: 'Responsable *'),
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
                      if (v != null) {
                        setState(() => _priority = v);
                      }
                    },
          ),
          if (widget.isEditing) ...[
            const SizedBox(height: AsgSpacing.sm),
            DropdownButtonFormField<ImprovementStatus>(
              value: _status,
              decoration: const InputDecoration(labelText: 'Estado'),
              items:
                  ImprovementStatus.values
                      .map(
                        (s) => DropdownMenuItem(value: s, child: Text(s.label)),
                      )
                      .toList(),
              onChanged:
                  locked
                      ? null
                      : (v) {
                        if (v != null) {
                          setState(() => _status = v);
                        }
                      },
            ),
          ],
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
