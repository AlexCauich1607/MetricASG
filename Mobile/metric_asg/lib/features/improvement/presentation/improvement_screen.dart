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
import '../../analysis/data/analysis_repository.dart';
import '../../analysis/models/analysis_models.dart';
import '../../analysis/models/evaluation_result.dart';
import '../data/improvement_repository.dart';
import '../models/improvement_models.dart';
import 'recommendations_tab.dart';

enum ImprovementInitialTab { recommendations, plan }

class ImprovementScreen extends ConsumerStatefulWidget {
  const ImprovementScreen({
    super.key,
    this.initialTab = ImprovementInitialTab.recommendations,
    this.initialEvaluationId,
  });

  final ImprovementInitialTab initialTab;
  final int? initialEvaluationId;

  @override
  ConsumerState<ImprovementScreen> createState() => _ImprovementScreenState();
}

class _ImprovementOpScope {
  const _ImprovementOpScope({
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

  bool matchesPlanEvaluation(
    ProviderContainer container,
    int? currentEvalId,
    int currentEvalRevision,
  ) {
    return matchesSessionAndCompany(container) &&
        currentEvalId == evaluationId &&
        currentEvalRevision == evaluationRevision;
  }
}

class _ImprovementScreenState extends ConsumerState<ImprovementScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _searchController = TextEditingController();
  int? _selectedEvaluationId;
  int? _pendingRouteEvaluationId;
  int? _lastCompanyId;
  int? _lastContextRevision;
  int? _lastPlanEvaluationId;
  int _planEvaluationRevision = 0;
  ImprovementStatus? _statusFilter;
  String _searchQuery = '';
  int? _updatingActionId;
  Object? _updatingActionToken;
  Object? _openingActionDialogToken;
  Object? _openingEvalSelectorToken;
  Object? _openingLinkedActionToken;

  bool get _openingActionDialog => _openingActionDialogToken != null;

  _ImprovementOpScope _captureScope(
    ProviderContainer container,
    int evaluationId,
  ) {
    final auth = container.read(authStateProvider);
    final company = container.read(companyContextProvider);
    return _ImprovementOpScope(
      isAuthenticated: auth.isAuthenticated,
      userId: auth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
      companyId: company.selectedCompanyId,
      contextRevision: company.contextRevision,
      evaluationId: evaluationId,
      evaluationRevision: _planEvaluationRevision,
    );
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.index,
    );
    _pendingRouteEvaluationId = widget.initialEvaluationId;
  }

  @override
  void didUpdateWidget(covariant ImprovementScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab) {
      _tabController.animateTo(widget.initialTab.index);
    }
    if (widget.initialEvaluationId != oldWidget.initialEvaluationId &&
        widget.initialEvaluationId != null) {
      _pendingRouteEvaluationId = widget.initialEvaluationId;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _statusFilter = null;
    });
  }

  void _openPlanForEvaluation(int evaluationId) {
    if (!mounted) return;
    setState(() => _selectedEvaluationId = evaluationId);
    _tabController.animateTo(1);
  }

  Future<void> _openLinkedActionFromRecommendation(
    int evaluationId,
    AiRecommendationItem item,
  ) async {
    if (_openingLinkedActionToken != null) return;
    final targetActionId = item.improvementActionId;
    if (targetActionId == null || targetActionId <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'La acción de mejora vinculada ya no está disponible.',
            ),
          ),
        );
      }
      return;
    }

    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container, evaluationId);
    final opToken = Object();
    _openingLinkedActionToken = opToken;

    try {
      final bundle = await container.read(
        improvementPlanBundleProvider(evaluationId).future,
      );
      if (!mounted ||
          !scope.matchesSessionAndCompany(container) ||
          _planEvaluationRevision != scope.evaluationRevision ||
          !identical(_openingLinkedActionToken, opToken)) {
        return;
      }

      final linkedAction =
          bundle?.actions.where((a) {
            return a.id == targetActionId &&
                a.evaluationId == evaluationId &&
                a.aiRecommendationId == item.id;
          }).firstOrNull;

      if (linkedAction == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No fue posible localizar la acción vinculada en esta evaluación.',
            ),
          ),
        );
        return;
      }

      final currentCompany = container.read(companyContextProvider);
      final canManage =
          currentCompany.selectedRole?.canManageImprovementActions ?? false;
      setState(() {
        _selectedEvaluationId = evaluationId;
        if (_lastPlanEvaluationId != evaluationId) {
          _lastPlanEvaluationId = evaluationId;
          _planEvaluationRevision++;
        }
      });
      _tabController.animateTo(1);
      await _showActionDetailDialog(evaluationId, linkedAction, canManage);
    } on ApiException catch (e) {
      if (!mounted ||
          !scope.matchesSessionAndCompany(container) ||
          _planEvaluationRevision != scope.evaluationRevision ||
          !identical(_openingLinkedActionToken, opToken)) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted ||
          !scope.matchesSessionAndCompany(container) ||
          _planEvaluationRevision != scope.evaluationRevision ||
          !identical(_openingLinkedActionToken, opToken)) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No fue posible abrir la acción de mejora vinculada.'),
        ),
      );
    } finally {
      if (identical(_openingLinkedActionToken, opToken)) {
        _openingLinkedActionToken = null;
      }
    }
  }

  Future<void> _showEvaluationSelectorDialog(
    List<HistoryEvaluationItem> evaluations,
    int activeEvalId,
  ) async {
    if (_openingEvalSelectorToken != null) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container, activeEvalId);
    final opToken = Object();
    _openingEvalSelectorToken = opToken;
    try {
      final selected = await showAppFormDialog<int>(
        context: context,
        barrierDismissible: true,
        onRouteDisposed: () {
          if (identical(_openingEvalSelectorToken, opToken)) {
            _openingEvalSelectorToken = null;
          }
        },
        builder:
            (dialogContext) => AppFormDialog(
              title: 'Cambiar evaluación',
              subtitle:
                  'Selecciona la evaluación completada cuyo plan de mejora deseas consultar.',
              icon: Icons.assignment_outlined,
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < evaluations.length; i++) ...[
                    if (i > 0) const SizedBox(height: AsgSpacing.sm),
                    _EvaluationOptionTile(
                      evaluation: evaluations[i],
                      selected: evaluations[i].evaluationId == activeEvalId,
                      onTap:
                          () => popOwnedModalRouteSafely<int>(
                            dialogContext,
                            result: evaluations[i].evaluationId,
                          ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => popOwnedModalRouteSafely<int>(dialogContext),
                  child: const Text('Cerrar'),
                ),
              ],
            ),
      );

      if (mounted &&
          selected != null &&
          selected != activeEvalId &&
          scope.matchesPlanEvaluation(
            container,
            _lastPlanEvaluationId,
            _planEvaluationRevision,
          )) {
        setState(() => _selectedEvaluationId = selected);
      }
    } finally {
      if (identical(_openingEvalSelectorToken, opToken)) {
        _openingEvalSelectorToken = null;
      }
    }
  }

  Future<void> _updateStatus(
    int evaluationId,
    ImprovementAction action,
    ImprovementStatus nextStatus,
  ) async {
    if (_updatingActionToken != null) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container, evaluationId);
    final opToken = Object();

    setState(() {
      _updatingActionId = action.id;
      _updatingActionToken = opToken;
    });
    try {
      await container
          .read(improvementRepositoryProvider)
          .updateActionStatus(
            evaluationId: evaluationId,
            actionId: action.id,
            status: nextStatus,
          );
      if (!scope.matchesSessionAndCompany(container)) {
        return;
      }
      final canManageNow =
          container
              .read(companyContextProvider)
              .selectedRole
              ?.canManageImprovementActions ??
          false;
      if (canManageNow) {
        container.invalidate(improvementPlanBundleProvider(evaluationId));
      }
    } on ApiException catch (e) {
      if (!mounted ||
          !scope.matchesPlanEvaluation(
            container,
            _lastPlanEvaluationId,
            _planEvaluationRevision,
          )) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (identical(_updatingActionToken, opToken)) {
        _updatingActionToken = null;
        _updatingActionId = null;
        if (mounted) {
          setState(() {});
        }
      }
    }
  }

  Future<void> _showCreateActionDialog(int evaluationId) async {
    if (_openingActionDialog) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container, evaluationId);
    final opToken = Object();
    _openingActionDialogToken = opToken;
    try {
      final created = await showAppFormDialog<bool>(
        context: context,
        onRouteDisposed: () {
          if (identical(_openingActionDialogToken, opToken)) {
            _openingActionDialogToken = null;
          }
        },
        builder: (_) => ImprovementActionFormDialog(evaluationId: evaluationId),
      );

      if (created == true) {
        try {
          if (scope.matchesSessionAndCompany(container) &&
              (container
                      .read(companyContextProvider)
                      .selectedRole
                      ?.canManageImprovementActions ??
                  false)) {
            container.invalidate(improvementPlanBundleProvider(evaluationId));
          }
        } on StateError {
          // Contenedor liberado externamente.
        }
      }
    } finally {
      if (identical(_openingActionDialogToken, opToken)) {
        _openingActionDialogToken = null;
      }
    }
  }

  Future<void> _showEditActionDialog(
    int evaluationId,
    ImprovementAction action,
  ) async {
    if (_openingActionDialog) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container, evaluationId);
    final opToken = Object();
    _openingActionDialogToken = opToken;
    try {
      final updated = await showAppFormDialog<bool>(
        context: context,
        onRouteDisposed: () {
          if (identical(_openingActionDialogToken, opToken)) {
            _openingActionDialogToken = null;
          }
        },
        builder:
            (_) => ImprovementActionFormDialog(
              evaluationId: evaluationId,
              initialAction: action,
            ),
      );

      if (updated == true) {
        try {
          if (scope.matchesSessionAndCompany(container) &&
              (container
                      .read(companyContextProvider)
                      .selectedRole
                      ?.canManageImprovementActions ??
                  false)) {
            container.invalidate(improvementPlanBundleProvider(evaluationId));
          }
        } on StateError {
          // Contenedor liberado externamente.
        }
      }
    } finally {
      if (identical(_openingActionDialogToken, opToken)) {
        _openingActionDialogToken = null;
      }
    }
  }

  Future<void> _showActionDetailDialog(
    int evaluationId,
    ImprovementAction action,
    bool canManage,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container, evaluationId);
    String indicatorLabel = 'Sin indicador asociado';
    String? indicatorQuestionDetail;
    if (action.indicatorId != null) {
      EvaluationResult? result;
      try {
        result = await container.read(
          evaluationResultByIdProvider(evaluationId).future,
        );
      } catch (_) {
        result = null;
      }
      if (!mounted ||
          !scope.matchesPlanEvaluation(
            container,
            _lastPlanEvaluationId,
            _planEvaluationRevision,
          )) {
        return;
      }
      final indicator = _findIndicatorById(result, action.indicatorId!);
      if (indicator != null) {
        final title = indicator.title?.trim();
        final question = indicator.question?.trim();
        final hasTitle = title != null && title.isNotEmpty;
        final hasQuestion = question != null && question.isNotEmpty;
        indicatorLabel =
            hasTitle
                ? title
                : (hasQuestion ? question : 'Indicador #${action.indicatorId}');
        if (hasTitle && hasQuestion && title != question) {
          indicatorQuestionDetail = question;
        }
      } else {
        indicatorLabel = 'Indicador #${action.indicatorId}';
      }
    }

    final (priorityBg, priorityFg) = switch (action.priority) {
      ImprovementPriority.high => (AsgColors.errorSurface, AsgColors.error),
      ImprovementPriority.medium => (
        AsgColors.warningSurface,
        AsgColors.warning,
      ),
      ImprovementPriority.low => (AsgColors.successSurface, AsgColors.success),
    };
    final statusIcon = switch (action.status) {
      ImprovementStatus.pending => Icons.schedule_rounded,
      ImprovementStatus.inProgress => Icons.autorenew_rounded,
      ImprovementStatus.completed => Icons.check_circle_outline_rounded,
      ImprovementStatus.cancelled => Icons.cancel_outlined,
    };

    await showAppFormDialog<void>(
      context: context,
      barrierDismissible: true,
      builder:
          (dialogContext) => AppFormDialog(
            title: 'Detalles de la acción',
            subtitle: 'Plan de mejora ASG',
            icon: Icons.assignment_outlined,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: AsgSpacing.sm,
                  runSpacing: AsgSpacing.xs,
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
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            statusIcon,
                            size: 14,
                            color: action.status.foregroundColor,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              action.status.label,
                              style: TextStyle(
                                color: action.status.foregroundColor,
                                fontSize: AsgTypography.metadataSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: priorityBg,
                        borderRadius: BorderRadius.circular(AsgRadii.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.flag_outlined,
                            size: 14,
                            color: priorityFg,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Prioridad ${action.priority.label.toLowerCase()}',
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
                  ],
                ),
                const SizedBox(height: AsgSpacing.md),
                Text(
                  action.title,
                  style: const TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: AsgTypography.sectionSize,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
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
                      Row(
                        children: [
                          Icon(
                            action.aiRecommendationId != null
                                ? Icons.auto_awesome_rounded
                                : Icons.person_outline_rounded,
                            size: 16,
                            color: AsgColors.brandPrimary,
                          ),
                          const SizedBox(width: AsgSpacing.sm),
                          const Expanded(
                            child: Text(
                              'Procedencia de la acción',
                              style: TextStyle(
                                color: AsgColors.brandPrimary,
                                fontSize: AsgTypography.bodySecondarySize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AsgSpacing.xs),
                      if (action.aiRecommendationId != null) ...[
                        Text(
                          'Recomendación IA #${action.aiRecommendationId}',
                          style: const TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: AsgTypography.bodySecondarySize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Propuesta incorporada al plan mediante revisión y aceptación humana.',
                          style: TextStyle(
                            color: AsgColors.textSecondary,
                            fontSize: AsgTypography.bodySecondarySize,
                            height: 1.4,
                          ),
                        ),
                      ] else
                        const Text(
                          'Sin recomendación IA asociada.',
                          style: TextStyle(
                            color: AsgColors.textSecondary,
                            fontSize: AsgTypography.bodySecondarySize,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AsgSpacing.md),
                _DetailBlock(
                  label: 'Descripción de la acción',
                  value: action.description,
                ),
                Container(
                  padding: const EdgeInsets.all(AsgSpacing.md),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F7FA),
                    borderRadius: BorderRadius.circular(AsgRadii.sm),
                    border: Border.all(color: const Color(0xFFE7ECF2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.shield_outlined,
                            size: 16,
                            color: AsgColors.iconMuted,
                          ),
                          SizedBox(width: AsgSpacing.sm),
                          Expanded(
                            child: Text(
                              'Brecha identificada',
                              style: TextStyle(
                                color: AsgColors.brandPrimary,
                                fontSize: AsgTypography.bodySecondarySize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AsgSpacing.xs),
                      Text(
                        action.gapDescription,
                        style: const TextStyle(
                          color: AsgColors.textPrimary,
                          fontSize: AsgTypography.bodySecondarySize,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AsgSpacing.md),
                _DetailBlock(label: 'Responsable', value: action.responsible),
                _DetailBlock(
                  label: 'Fecha objetivo',
                  value: DateFormat('dd/MM/yyyy').format(action.targetDate),
                ),
                _DetailBlock(
                  label: 'Indicador asociado',
                  value: indicatorLabel,
                  secondaryValue: indicatorQuestionDetail,
                ),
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
    if (_lastCompanyId != companyId ||
        _lastContextRevision != companyState.contextRevision) {
      if (_lastCompanyId != null) {
        _pendingRouteEvaluationId = null;
      }
      _lastCompanyId = companyId;
      _lastContextRevision = companyState.contextRevision;
      _selectedEvaluationId = null;
      _lastPlanEvaluationId = null;
      _planEvaluationRevision++;
      _updatingActionId = null;
      _updatingActionToken = null;
      _openingActionDialogToken = null;
      _openingEvalSelectorToken = null;
      _openingLinkedActionToken = null;
      _statusFilter = null;
      _searchQuery = '';
      _searchController.clear();
    }

    final evaluationsAsync = ref.watch(completedEvaluationsForPlanProvider);
    final canManage =
        companyState.selectedRole?.canManageImprovementActions ?? false;
    final evaluations = evaluationsAsync.valueOrNull ?? const [];
    if (_pendingRouteEvaluationId != null && evaluationsAsync.hasValue) {
      final candidate = _pendingRouteEvaluationId!;
      _pendingRouteEvaluationId = null;
      if (evaluations.any((e) => e.evaluationId == candidate)) {
        _selectedEvaluationId = candidate;
      } else {
        _selectedEvaluationId = null;
      }
    }
    final resolvedEvalId =
        evaluations.isEmpty
            ? null
            : (evaluations.any((e) => e.evaluationId == _selectedEvaluationId)
                ? _selectedEvaluationId!
                : evaluations.first.evaluationId);
    if (_lastPlanEvaluationId != resolvedEvalId) {
      _lastPlanEvaluationId = resolvedEvalId;
      _planEvaluationRevision++;
      _updatingActionId = null;
      _updatingActionToken = null;
      _openingActionDialogToken = null;
      _openingEvalSelectorToken = null;
      _openingLinkedActionToken = null;
    }

    return Scaffold(
      appBar: const AsgAppBar(),
      body: AsgPageCanvas(
        child: SafeArea(
          child:
              companyId == null
                  ? const SingleChildScrollView(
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
                        () => const SingleChildScrollView(
                          padding: EdgeInsets.all(AsgSpacing.lg),
                          child: AsgSkeletonList(itemCount: 3),
                        ),
                    error:
                        (err, _) => SingleChildScrollView(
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
                        return const SingleChildScrollView(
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
                      final recommendationsEvalId =
                          widget.initialEvaluationId == null
                              ? null
                              : (evaluations.any(
                                    (e) =>
                                        e.evaluationId ==
                                        widget.initialEvaluationId,
                                  )
                                  ? widget.initialEvaluationId
                                  : evaluations.first.evaluationId);

                      return Column(
                        children: [
                          Material(
                            color: AsgColors.surfaceDefault,
                            child: TabBar(
                              controller: _tabController,
                              isScrollable: true,
                              tabAlignment: TabAlignment.start,
                              labelColor: AsgColors.brandPrimary,
                              unselectedLabelColor: AsgColors.textMuted,
                              indicatorColor: AsgColors.brandPrimary,
                              tabs: const [
                                Tab(text: 'Recomendaciones'),
                                Tab(text: 'Plan de mejora'),
                              ],
                            ),
                          ),
                          Expanded(
                            child: TabBarView(
                              controller: _tabController,
                              children: [
                                RecommendationsTab(
                                  evaluationId: recommendationsEvalId,
                                  canManage: canManage,
                                  onOpenPlan: _openPlanForEvaluation,
                                  onOpenLinkedAction:
                                      _openLinkedActionFromRecommendation,
                                ),
                                _buildPlanTab(
                                  activeEvalId,
                                  canManage,
                                  evaluations,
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

  Widget _buildPlanTab(
    int activeEvalId,
    bool canManage,
    List<HistoryEvaluationItem> evaluations,
  ) {
    final bundleAsync = ref.watch(improvementPlanBundleProvider(activeEvalId));

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(completedEvaluationsForPlanProvider);
        ref.invalidate(improvementPlanBundleProvider(activeEvalId));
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
              _PlanInstitutionalHeader(
                evaluationId: activeEvalId,
                onChangeEvaluation:
                    () => _showEvaluationSelectorDialog(
                      evaluations,
                      activeEvalId,
                    ),
              ),
              const SizedBox(height: AsgSpacing.lg),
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
                            a.description.toLowerCase().contains(query) ||
                            a.gapDescription.toLowerCase().contains(query) ||
                            a.responsible.toLowerCase().contains(query);
                      }).toList();
                  final hasActiveFilters =
                      _searchQuery.trim().isNotEmpty || _statusFilter != null;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ProgressCard(progress: bundle.progress),
                      const SizedBox(height: AsgSpacing.xl),
                      AsgSectionHeader(
                        title: 'Acciones de mejora',
                        subtitle:
                            'Gestiona las acciones registradas para esta evaluación.',
                        trailing:
                            canManage
                                ? FilledButton.icon(
                                  onPressed:
                                      () =>
                                          _showCreateActionDialog(activeEvalId),
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  label: const Text('Nueva acción'),
                                )
                                : null,
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      if (bundle.actions.isNotEmpty) ...[
                        _FiltersCard(
                          searchController: _searchController,
                          searchQuery: _searchQuery,
                          statusFilter: _statusFilter,
                          hasActiveFilters: hasActiveFilters,
                          onSearchChanged:
                              (v) => setState(() => _searchQuery = v),
                          onStatusChanged:
                              (v) => setState(() => _statusFilter = v),
                          onClearFilters: _clearFilters,
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        Text(
                          'Mostrando ${filtered.length} de ${bundle.actions.length} acciones',
                          style: const TextStyle(
                            color: AsgColors.textMuted,
                            fontSize: AsgTypography.bodySecondarySize,
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.md),
                      ],
                      if (bundle.actions.isEmpty)
                        const AsgUiState(
                          type: AsgUiStateType.empty,
                          title: 'No hay acciones de mejora registradas.',
                          message:
                              'Las acciones que registres para esta evaluación aparecerán aquí.',
                        )
                      else if (filtered.isEmpty)
                        AsgUiState(
                          type: AsgUiStateType.empty,
                          title: 'No se encontraron acciones',
                          message:
                              'Prueba con otros términos o cambia el estado seleccionado.',
                          actionLabel: 'Limpiar filtros',
                          onAction: _clearFilters,
                        )
                      else
                        _ActionCardsList(
                          actions: filtered,
                          canManage: canManage,
                          updatingActionId: _updatingActionId,
                          onStatusChange:
                              (action, nextStatus) => _updateStatus(
                                activeEvalId,
                                action,
                                nextStatus,
                              ),
                          onOpenDetail:
                              (action) => _showActionDetailDialog(
                                activeEvalId,
                                action,
                                canManage,
                              ),
                          onEdit:
                              (action) =>
                                  _showEditActionDialog(activeEvalId, action),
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

class _DetailBlock extends StatelessWidget {
  const _DetailBlock({
    required this.label,
    required this.value,
    this.secondaryValue,
  });

  final String label;
  final String value;
  final String? secondaryValue;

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
          if (secondaryValue != null && secondaryValue!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              secondaryValue!,
              style: const TextStyle(
                color: AsgColors.textMuted,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanInstitutionalHeader extends StatelessWidget {
  const _PlanInstitutionalHeader({
    required this.evaluationId,
    required this.onChangeEvaluation,
  });

  final int evaluationId;
  final VoidCallback onChangeEvaluation;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AsgPageHeader(
          eyebrow: 'Mejora continua',
          eyebrowIcon: Icons.assignment_turned_in_outlined,
          title: 'Plan de mejora ASG',
          subtitle:
              'Gestiona las acciones de mejora de tu empresa y da seguimiento a su cumplimiento.',
        ),
        const SizedBox(height: AsgSpacing.md),
        Wrap(
          spacing: AsgSpacing.lg,
          runSpacing: AsgSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.assessment_outlined,
                  size: 18,
                  color: AsgColors.textMuted,
                ),
                const SizedBox(width: AsgSpacing.sm),
                Flexible(
                  child: Text(
                    'Evaluación #$evaluationId',
                    style: const TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: AsgTypography.bodySecondarySize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            InkWell(
              borderRadius: BorderRadius.circular(AsgRadii.sm),
              onTap: onChangeEvaluation,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: const Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AsgSpacing.xs,
                    vertical: AsgSpacing.xs,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Cambiar evaluación',
                          style: TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: AsgTypography.bodySecondarySize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(width: AsgSpacing.xs),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: AsgColors.brandPrimary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _EvaluationOptionTile extends StatelessWidget {
  const _EvaluationOptionTile({
    required this.evaluation,
    required this.selected,
    required this.onTap,
  });

  final HistoryEvaluationItem evaluation;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final score = evaluation.globalScore;
    final scoreLabel =
        isValidAsgScore(score) ? '${score!.toStringAsFixed(1)}/10' : 'N/D';
    final dateLabel = DateFormat('dd/MM/yyyy').format(evaluation.date);

    return Material(
      color: selected ? AsgColors.surfaceBlue : AsgColors.surfaceDefault,
      borderRadius: BorderRadius.circular(AsgRadii.sm),
      child: InkWell(
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AsgInteraction.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AsgSpacing.md,
            vertical: AsgSpacing.md,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AsgRadii.sm),
            border: Border.all(
              color: selected ? AsgColors.brandPrimary : AsgColors.borderSubtle,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? AsgColors.brandPrimary : AsgColors.iconMuted,
                size: 20,
              ),
              const SizedBox(width: AsgSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Evaluación #${evaluation.evaluationId}',
                      style: const TextStyle(
                        color: AsgColors.brandPrimary,
                        fontSize: AsgTypography.bodySecondarySize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$dateLabel · $scoreLabel',
                      style: const TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: AsgTypography.metadataSize,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.progress});

  final ImprovementProgress progress;

  String _formatPercentage(double value) {
    final clamped = value.isFinite ? value.clamp(0.0, 100.0) : 0.0;
    if ((clamped - clamped.roundToDouble()).abs() < 0.005) {
      return '${clamped.round()}%';
    }
    final formatted = clamped
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    return '$formatted%';
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final progressValue =
        progress.progressPercentage.isFinite
            ? (progress.progressPercentage / 100).clamp(0.0, 1.0)
            : 0.0;

    final kpiCards = [
      _ProgressKpiData(
        label: 'Total',
        value: progress.total,
        icon: Icons.checklist_rounded,
        backgroundColor: AsgColors.surfaceBlue,
        borderColor: AsgColors.borderBlueSubtle,
        foregroundColor: AsgColors.brandPrimary,
      ),
      _ProgressKpiData(
        label: 'Pendientes',
        value: progress.pending,
        icon: Icons.schedule_rounded,
        backgroundColor: const Color(0xFFF5F7FA),
        borderColor: AsgColors.divider,
        foregroundColor: AsgColors.textMuted,
      ),
      _ProgressKpiData(
        label: 'En progreso',
        value: progress.inProgress,
        icon: Icons.autorenew_rounded,
        backgroundColor: AsgColors.surfaceTintBlue,
        borderColor: const Color(0xFFDBE8F8),
        foregroundColor: const Color(0xFF1769BE),
      ),
      _ProgressKpiData(
        label: 'Completadas',
        value: progress.completed,
        icon: Icons.check_circle_outline_rounded,
        backgroundColor: AsgColors.successSurface,
        borderColor: AsgColors.eyebrowBorder,
        foregroundColor: AsgColors.actionSuccess,
      ),
      _ProgressKpiData(
        label: 'Canceladas',
        value: progress.cancelled,
        icon: Icons.cancel_outlined,
        backgroundColor: const Color(0xFFF5F7FA),
        borderColor: AsgColors.divider,
        foregroundColor: AsgColors.textMuted,
      ),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AsgIconTile(
                  icon: Icons.trending_up_rounded,
                  color: AsgColors.brandPrimary,
                  backgroundColor: AsgColors.surfaceBlue,
                ),
                const SizedBox(width: AsgSpacing.md),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Progreso del plan de mejora',
                        style: AsgTypography.section,
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Consulta el estado de las acciones registradas en esta evaluación.',
                        style: AsgTypography.bodySecondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.lg),
            LayoutBuilder(
              builder: (context, constraints) {
                final maxWidth = constraints.maxWidth;
                if (maxWidth >= 640 && textScale <= 1.15) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < kpiCards.length; i++) ...[
                        if (i > 0) const SizedBox(width: AsgSpacing.sm),
                        Expanded(child: _ProgressKpiCard(data: kpiCards[i])),
                      ],
                    ],
                  );
                }

                if (maxWidth < 280 || (maxWidth < 340 && textScale >= 1.8)) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < kpiCards.length; i++) ...[
                        if (i > 0) const SizedBox(height: AsgSpacing.sm),
                        _ProgressKpiCard(data: kpiCards[i]),
                      ],
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ProgressKpiCard(data: kpiCards[0]),
                    const SizedBox(height: AsgSpacing.sm),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _ProgressKpiCard(data: kpiCards[1])),
                        const SizedBox(width: AsgSpacing.sm),
                        Expanded(child: _ProgressKpiCard(data: kpiCards[2])),
                      ],
                    ),
                    const SizedBox(height: AsgSpacing.sm),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _ProgressKpiCard(data: kpiCards[3])),
                        const SizedBox(width: AsgSpacing.sm),
                        Expanded(child: _ProgressKpiCard(data: kpiCards[4])),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AsgSpacing.lg),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AsgSpacing.md,
              runSpacing: AsgSpacing.xs,
              children: [
                const Text(
                  'Avance de acciones activas',
                  style: TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: AsgTypography.bodySecondarySize,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _formatPercentage(progress.progressPercentage),
                  style: const TextStyle(
                    color: AsgColors.actionSuccess,
                    fontSize: AsgTypography.sectionSize,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(AsgRadii.pill),
              child: LinearProgressIndicator(
                value: progressValue,
                minHeight: 10,
                backgroundColor: AsgColors.divider,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  AsgColors.actionSuccess,
                ),
              ),
            ),
            const SizedBox(height: AsgSpacing.sm),
            const Text(
              'El porcentaje se calcula excluyendo las acciones canceladas.',
              style: TextStyle(
                color: AsgColors.textMuted,
                fontSize: AsgTypography.metadataSize,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressKpiData {
  const _ProgressKpiData({
    required this.label,
    required this.value,
    required this.icon,
    required this.backgroundColor,
    required this.borderColor,
    required this.foregroundColor,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;
}

class _ProgressKpiCard extends StatelessWidget {
  const _ProgressKpiCard({required this.data});

  final _ProgressKpiData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AsgSpacing.md),
      decoration: BoxDecoration(
        color: data.backgroundColor,
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        border: Border.all(color: data.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(data.icon, size: 20, color: data.foregroundColor),
          const SizedBox(height: AsgSpacing.xs),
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

class _FiltersCard extends StatelessWidget {
  const _FiltersCard({
    required this.searchController,
    required this.searchQuery,
    required this.statusFilter,
    required this.hasActiveFilters,
    required this.onSearchChanged,
    required this.onStatusChanged,
    required this.onClearFilters,
  });

  final TextEditingController searchController;
  final String searchQuery;
  final ImprovementStatus? statusFilter;
  final bool hasActiveFilters;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<ImprovementStatus?> onStatusChanged;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    final searchField = AsgTextField(
      label: 'Buscar acciones',
      hintText: 'Título, descripción o responsable...',
      controller: searchController,
      onChanged: onSearchChanged,
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon:
          searchQuery.isNotEmpty
              ? IconButton(
                tooltip: 'Limpiar búsqueda',
                onPressed: () {
                  searchController.clear();
                  onSearchChanged('');
                },
                icon: const Icon(Icons.close_rounded),
              )
              : null,
    );

    final statusField = AsgSelectField<ImprovementStatus?>(
      compact: true,
      label: 'Estado',
      value: statusFilter,
      onChanged: onStatusChanged,
      items: [
        const DropdownMenuItem<ImprovementStatus?>(
          value: null,
          child: Text('Todos los estados'),
        ),
        ...ImprovementStatus.values.map(
          (st) => DropdownMenuItem<ImprovementStatus?>(
            value: st,
            child: Text(st.label),
          ),
        ),
      ],
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AsgSpacing.sm,
              runSpacing: AsgSpacing.xs,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AsgIconTile(
                      icon: Icons.tune_rounded,
                      containerSize: 36,
                      iconSize: 18,
                      color: AsgColors.brandPrimary,
                      backgroundColor: AsgColors.surfaceTintBlue,
                    ),
                    SizedBox(width: AsgSpacing.sm),
                    Flexible(
                      child: Text(
                        'Filtrar acciones',
                        style: TextStyle(
                          color: AsgColors.brandPrimary,
                          fontSize: AsgTypography.bodyPrimarySize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                TextButton.icon(
                  onPressed: hasActiveFilters ? onClearFilters : null,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Limpiar filtros'),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.md),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 560 && textScale <= 1.3) {
                  final unifiedMinHeight =
                      textScale <= 1.15 ? 56.0 : 56.0 * textScale;
                  final unifiedSearch = Theme(
                    data: Theme.of(context).copyWith(
                      inputDecorationTheme: Theme.of(
                        context,
                      ).inputDecorationTheme.copyWith(
                        constraints: BoxConstraints(
                          minHeight: unifiedMinHeight,
                        ),
                      ),
                    ),
                    child: searchField,
                  );
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: unifiedSearch),
                      const SizedBox(width: AsgSpacing.md),
                      Expanded(flex: 1, child: statusField),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    searchField,
                    const SizedBox(height: AsgSpacing.md),
                    statusField,
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionCardsList extends StatelessWidget {
  const _ActionCardsList({
    required this.actions,
    required this.canManage,
    required this.updatingActionId,
    required this.onStatusChange,
    required this.onOpenDetail,
    required this.onEdit,
  });

  final List<ImprovementAction> actions;
  final bool canManage;
  final int? updatingActionId;
  final void Function(ImprovementAction action, ImprovementStatus status)
  onStatusChange;
  final ValueChanged<ImprovementAction> onOpenDetail;
  final ValueChanged<ImprovementAction> onEdit;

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
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(height: AsgSpacing.md),
                _ActionCard(
                  key: ValueKey<int>(actions[i].id),
                  action: actions[i],
                  canManage: canManage,
                  updating: updatingActionId == actions[i].id,
                  onStatusChange:
                      (nextStatus) => onStatusChange(actions[i], nextStatus),
                  onOpenDetail: () => onOpenDetail(actions[i]),
                  onEdit: () => onEdit(actions[i]),
                ),
              ],
            ],
          );
        }

        final rows = <Widget>[];
        final cardWidth = (constraints.maxWidth - AsgSpacing.md) / 2;
        final stackCardMeta = cardWidth < 270 || textScale >= 1.6;
        for (var i = 0; i < actions.length; i += 2) {
          if (i > 0) {
            rows.add(const SizedBox(height: AsgSpacing.md));
          }
          final first = actions[i];
          final second = i + 1 < actions.length ? actions[i + 1] : null;
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _ActionCard(
                      key: ValueKey<int>(first.id),
                      action: first,
                      canManage: canManage,
                      updating: updatingActionId == first.id,
                      stretchHeight: true,
                      stackMeta: stackCardMeta,
                      onStatusChange:
                          (nextStatus) => onStatusChange(first, nextStatus),
                      onOpenDetail: () => onOpenDetail(first),
                      onEdit: () => onEdit(first),
                    ),
                  ),
                  const SizedBox(width: AsgSpacing.md),
                  Expanded(
                    child:
                        second != null
                            ? _ActionCard(
                              key: ValueKey<int>(second.id),
                              action: second,
                              canManage: canManage,
                              updating: updatingActionId == second.id,
                              stretchHeight: true,
                              stackMeta: stackCardMeta,
                              onStatusChange:
                                  (nextStatus) =>
                                      onStatusChange(second, nextStatus),
                              onOpenDetail: () => onOpenDetail(second),
                              onEdit: () => onEdit(second),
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

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    super.key,
    required this.action,
    required this.canManage,
    required this.updating,
    this.stretchHeight = false,
    this.stackMeta,
    required this.onStatusChange,
    required this.onOpenDetail,
    required this.onEdit,
  });

  final ImprovementAction action;
  final bool canManage;
  final bool updating;
  final bool stretchHeight;
  final bool? stackMeta;
  final ValueChanged<ImprovementStatus> onStatusChange;
  final VoidCallback onOpenDetail;
  final VoidCallback onEdit;

  Color _statusAccentColor(ImprovementStatus status) => switch (status) {
    ImprovementStatus.pending => const Color(0xFFB77914),
    ImprovementStatus.inProgress => const Color(0xFF1769BE),
    ImprovementStatus.completed => AsgColors.brandAccent,
    ImprovementStatus.cancelled => const Color(0xFF64748B),
  };

  IconData _statusIcon(ImprovementStatus status) => switch (status) {
    ImprovementStatus.pending => Icons.schedule_rounded,
    ImprovementStatus.inProgress => Icons.autorenew_rounded,
    ImprovementStatus.completed => Icons.check_circle_outline_rounded,
    ImprovementStatus.cancelled => Icons.cancel_outlined,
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
    final (priorityBg, priorityFg) = _priorityColors(action.priority);
    final accentColor = _statusAccentColor(action.status);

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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: action.status.backgroundColor,
                        borderRadius: BorderRadius.circular(AsgRadii.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _statusIcon(action.status),
                            size: 14,
                            color: action.status.foregroundColor,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              action.status.label,
                              style: TextStyle(
                                color: action.status.foregroundColor,
                                fontSize: AsgTypography.metadataSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (canManage) ...[
                    const SizedBox(width: AsgSpacing.sm),
                    PopupMenuButton<String>(
                      enabled: !updating,
                      tooltip: 'Opciones de ${action.title}',
                      icon: const Icon(
                        Icons.more_vert_rounded,
                        color: AsgColors.iconMuted,
                      ),
                      onSelected: (value) {
                        if (value == 'edit') {
                          onEdit();
                          return;
                        }
                        if (value.startsWith('status:')) {
                          final rawStatus = value.substring('status:'.length);
                          final nextStatus = ImprovementStatus.fromApi(
                            rawStatus,
                          );
                          if (nextStatus != action.status) {
                            onStatusChange(nextStatus);
                          }
                        }
                      },
                      itemBuilder: (context) {
                        return [
                          const PopupMenuItem<String>(
                            value: 'edit',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.edit_outlined,
                                  size: 18,
                                  color: AsgColors.brandPrimary,
                                ),
                                SizedBox(width: AsgSpacing.sm),
                                Text('Editar acción'),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          const PopupMenuItem<String>(
                            enabled: false,
                            height: 32,
                            child: Text(
                              'Actualizar estado',
                              style: TextStyle(
                                color: AsgColors.textMuted,
                                fontSize: AsgTypography.metadataSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          ...ImprovementStatus.values.map((st) {
                            final isCurrent = st == action.status;
                            return PopupMenuItem<String>(
                              value: 'status:${st.apiValue}',
                              enabled: !isCurrent,
                              child: Row(
                                children: [
                                  Icon(
                                    isCurrent
                                        ? Icons.check_rounded
                                        : _statusIcon(st),
                                    size: 16,
                                    color:
                                        isCurrent
                                            ? AsgColors.brandPrimary
                                            : AsgColors.iconMuted,
                                  ),
                                  const SizedBox(width: AsgSpacing.sm),
                                  Text(st.label),
                                ],
                              ),
                            );
                          }),
                        ];
                      },
                    ),
                  ],
                ],
              ),
              if (action.aiRecommendationId != null) ...[
                const SizedBox(height: AsgSpacing.sm),
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 15,
                      color: Color(0xFF345B8C),
                    ),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Originada mediante IA',
                        style: TextStyle(
                          color: Color(0xFF345B8C),
                          fontSize: AsgTypography.metadataSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AsgSpacing.sm),
              Text(
                action.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: AsgTypography.sectionSize,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: AsgSpacing.xs),
              Text(
                action.description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: AsgTypography.bodySecondarySize,
                  height: 1.45,
                ),
              ),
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
                    _ActionDetailItem(
                      icon: Icons.person_outline_rounded,
                      label: 'Responsable',
                      valueWidget: Text(
                        action.responsible,
                        style: const TextStyle(
                          color: AsgColors.brandPrimary,
                          fontSize: AsgTypography.bodySecondarySize,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: AsgSpacing.md),
                      child: Divider(height: 1, color: AsgColors.divider),
                    ),
                    Builder(
                      builder: (context) {
                        final textScale =
                            MediaQuery.textScalerOf(context).scale(14) / 14;
                        final shouldStackMeta =
                            stackMeta ??
                            (MediaQuery.sizeOf(context).width < 340 ||
                                textScale >= 1.6);
                        final dateItem = _ActionDetailItem(
                          icon: Icons.calendar_today_outlined,
                          label: 'Fecha objetivo',
                          valueWidget: Text(
                            DateFormat('dd/MM/yyyy').format(action.targetDate),
                            style: const TextStyle(
                              color: AsgColors.brandPrimary,
                              fontSize: AsgTypography.bodySecondarySize,
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                            ),
                          ),
                        );
                        final priorityItem = _ActionDetailItem(
                          icon: Icons.flag_outlined,
                          label: 'Prioridad',
                          valueWidget: Container(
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
                              action.priority.label,
                              style: TextStyle(
                                color: priorityFg,
                                fontSize: AsgTypography.metadataSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        );

                        if (shouldStackMeta) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              dateItem,
                              const SizedBox(height: AsgSpacing.md),
                              priorityItem,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: dateItem),
                            const SizedBox(width: AsgSpacing.md),
                            Expanded(child: priorityItem),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (stretchHeight) const Spacer(),
              const SizedBox(height: AsgSpacing.md),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AsgColors.surfaceBlue,
                    foregroundColor: AsgColors.brandPrimary,
                    iconColor: AsgColors.brandPrimary,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AsgRadii.sm),
                    ),
                  ),
                  onPressed: onOpenDetail,
                  icon: const Icon(
                    Icons.visibility_outlined,
                    size: 18,
                    color: AsgColors.brandPrimary,
                  ),
                  label: const Text('Ver detalles'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionDetailItem extends StatelessWidget {
  const _ActionDetailItem({
    required this.icon,
    required this.label,
    required this.valueWidget,
  });

  final IconData icon;
  final String label;
  final Widget valueWidget;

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
                  color: AsgColors.textMuted,
                  fontSize: AsgTypography.metadataSize,
                ),
              ),
              const SizedBox(height: 2),
              valueWidget,
            ],
          ),
        ),
      ],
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

class _IndicatorOption {
  const _IndicatorOption({required this.id, required this.label});

  final int id;
  final String label;
}

ResultIndicator? _findIndicatorById(EvaluationResult? result, int indicatorId) {
  if (result == null) return null;
  for (final ambit in result.ambits) {
    for (final comp in ambit.components) {
      for (final ind in comp.indicators) {
        if (ind.indicatorId == indicatorId) {
          return ind;
        }
      }
    }
    for (final ind in ambit.unassignedIndicators) {
      if (ind.indicatorId == indicatorId) {
        return ind;
      }
    }
  }
  return null;
}

String _resolveIndicatorLabel(ResultIndicator indicator) {
  final title = indicator.title?.trim();
  if (title != null && title.isNotEmpty) return title;
  final question = indicator.question?.trim();
  if (question != null && question.isNotEmpty) return question;
  return 'Indicador #${indicator.indicatorId}';
}

List<_IndicatorOption> _collectIndicatorOptions(EvaluationResult? result) {
  if (result == null) return const [];
  final options = <_IndicatorOption>[];
  final seen = <int>{};
  for (final ambit in result.ambits) {
    for (final comp in ambit.components) {
      for (final ind in comp.indicators) {
        if (seen.add(ind.indicatorId)) {
          options.add(
            _IndicatorOption(
              id: ind.indicatorId,
              label: '${ambit.ambitName} · ${_resolveIndicatorLabel(ind)}',
            ),
          );
        }
      }
    }
    for (final ind in ambit.unassignedIndicators) {
      if (seen.add(ind.indicatorId)) {
        options.add(
          _IndicatorOption(
            id: ind.indicatorId,
            label: '${ambit.ambitName} · ${_resolveIndicatorLabel(ind)}',
          ),
        );
      }
    }
  }
  return options;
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
  int? _indicatorId;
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
    _indicatorId = initial?.indicatorId;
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
    final title = _titleCtrl.text.trim();
    final gap = _gapCtrl.text.trim();
    final desc = _descCtrl.text.trim();
    final resp = _respCtrl.text.trim();
    if (title.isEmpty || gap.isEmpty || desc.isEmpty || resp.isEmpty) {
      setState(() {
        _errorMsg = 'Completa todos los campos obligatorios.';
      });
      return;
    }
    if (title.length > 255) {
      setState(() {
        _errorMsg = 'El título no debe exceder 255 caracteres.';
      });
      return;
    }
    if (gap.length > 2000 || desc.length > 2000) {
      setState(() {
        _errorMsg =
            'La brecha y la acción propuesta no deben exceder 2000 caracteres.';
      });
      return;
    }
    if (resp.length > 150) {
      setState(() {
        _errorMsg = 'El responsable no debe exceder 150 caracteres.';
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
        final initialIndicatorId = widget.initialAction!.indicatorId;
        final indicatorChanged = _indicatorId != initialIndicatorId;
        await repo.updateAction(
          evaluationId: widget.evaluationId,
          actionId: widget.initialAction!.id,
          title: title,
          gapDescription: gap,
          description: desc,
          priority: _priority,
          responsible: resp,
          targetDate: _targetDate,
          status: _status,
          indicatorId: indicatorChanged ? _indicatorId : null,
          clearIndicator: indicatorChanged && _indicatorId == null,
        );
      } else {
        await repo.createAction(
          evaluationId: widget.evaluationId,
          title: title,
          gapDescription: gap,
          description: desc,
          priority: _priority,
          responsible: resp,
          targetDate: _targetDate,
          indicatorId: _indicatorId,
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
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final evalResultAsync = ref.watch(
      evaluationResultByIdProvider(widget.evaluationId),
    );
    final indicatorOptions = _collectIndicatorOptions(
      evalResultAsync.valueOrNull,
    );
    final hasSelectedOption =
        _indicatorId == null ||
        indicatorOptions.any((opt) => opt.id == _indicatorId);

    final submitLabel =
        isModalSubmitting
            ? 'Guardando...'
            : (isModalDeferredCompletion
                ? 'Guardado'
                : (widget.isEditing ? 'Guardar cambios' : 'Crear'));

    final priorityField = AsgSelectField<ImprovementPriority>(
      compact: true,
      label: 'Prioridad',
      labelIcon: Icons.flag_outlined,
      requiredField: true,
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
                if (v != null) {
                  setState(() => _priority = v);
                }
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
      title:
          widget.isEditing
              ? 'Editar acción de mejora'
              : 'Nueva acción de mejora',
      subtitle:
          widget.isEditing
              ? 'Actualiza la información y el seguimiento de esta acción.'
              : 'Define una acción para fortalecer el desempeño de tu empresa.',
      icon: widget.isEditing ? Icons.edit_note_rounded : Icons.add_task_rounded,
      busy: shouldBlockModalDismissal,
      errorMessage: _errorMsg,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AsgTextField(
            label: 'Título de la acción',
            labelIcon: Icons.title_rounded,
            requiredField: true,
            controller: _titleCtrl,
            enabled: !locked,
            hintText: 'Ej. Optimización energética',
          ),
          const SizedBox(height: AsgSpacing.md),
          AsgTextField(
            label: 'Brecha identificada',
            labelIcon: Icons.shield_outlined,
            requiredField: true,
            controller: _gapCtrl,
            enabled: !locked,
            maxLines: 3,
            minLines: 2,
            hintText:
                'Describe la situación o área de oportunidad identificada...',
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
            hintText:
                'Describe la acción que se implementará para atender la brecha...',
          ),
          const SizedBox(height: AsgSpacing.md),
          AsgSelectField<int?>(
            compact: true,
            label: 'Indicador asociado (opcional)',
            labelIcon: Icons.link_rounded,
            value: _indicatorId,
            enabled: !locked,
            menuMaxHeight: 360,
            selectedItemBuilder:
                (context) => [
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'Sin indicador asociado',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_indicatorId != null && !hasSelectedOption)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'Indicador #$_indicatorId',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ...indicatorOptions.map(
                    (opt) => Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        opt.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: AsgSpacing.xs),
                  child: Text(
                    'Sin indicador asociado',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (_indicatorId != null && !hasSelectedOption)
                DropdownMenuItem<int?>(
                  value: _indicatorId,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AsgSpacing.xs,
                    ),
                    child: Text(
                      'Indicador #$_indicatorId',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ...indicatorOptions.map(
                (opt) => DropdownMenuItem<int?>(
                  value: opt.id,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AsgSpacing.xs,
                    ),
                    child: Text(
                      opt.label,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
            onChanged: locked ? null : (v) => setState(() => _indicatorId = v),
          ),
          const SizedBox(height: AsgSpacing.md),
          AsgTextField(
            label: 'Responsable',
            labelIcon: Icons.person_outline_rounded,
            requiredField: true,
            controller: _respCtrl,
            enabled: !locked,
            hintText: 'Persona o departamento responsable',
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
          if (widget.isEditing) ...[
            const SizedBox(height: AsgSpacing.md),
            AsgSelectField<ImprovementStatus>(
              compact: true,
              label: 'Estado',
              labelIcon: Icons.sync_alt_rounded,
              value: _status,
              enabled: !locked,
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
