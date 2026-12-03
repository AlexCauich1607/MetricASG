import 'dart:async';
import 'dart:math' as math;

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
import '../../../core/widgets/company_selector_sheet.dart';
import '../data/company_repository.dart';
import '../models/company_models.dart';

class CompanyScreen extends ConsumerStatefulWidget {
  const CompanyScreen({super.key});

  @override
  ConsumerState<CompanyScreen> createState() => _CompanyScreenState();
}

class _CompanyScreenState extends ConsumerState<CompanyScreen> {
  final _inviteController = TextEditingController();
  bool _acceptingInvite = false;
  int _companyDialogSeq = 0;
  int? _activeCompanyDialogOpId;
  bool _childWritePending = false;
  bool _hostReloadPending = false;
  bool _childRouteDisposed = false;
  String? _inviteError;

  bool get _isCompanyDialogBusy => _activeCompanyDialogOpId != null;

  @override
  void dispose() {
    _inviteController.dispose();
    super.dispose();
  }

  bool _matchesCapturedSession(
    ProviderContainer container,
    AsgModalOperationScope scope,
  ) {
    try {
      final currentAuth = container.read(authStateProvider);
      final currentAuthGen = container.read(apiClientProvider).authGeneration;
      return scope.matchesSession(
        isAuthenticated: currentAuth.isAuthenticated,
        userId: currentAuth.user?.id,
        authGeneration: currentAuthGen,
      );
    } on StateError {
      return false;
    }
  }

  Future<void> _acceptInvitation() async {
    final token = _inviteController.text.trim();
    if (token.isEmpty || _acceptingInvite || _isCompanyDialogBusy) return;

    final container = ProviderScope.containerOf(context, listen: false);
    final companyRepo = container.read(companyRepositoryProvider);
    final companyNotifier = container.read(companyContextProvider.notifier);
    final initialAuth = container.read(authStateProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );

    setState(() {
      _acceptingInvite = true;
      _inviteError = null;
    });

    try {
      final companyId = await companyRepo.acceptInvitation(token);
      if (!_matchesCapturedSession(container, scope)) return;
      if (mounted) {
        _inviteController.clear();
      }
      try {
        await companyNotifier.loadMemberships(preferredCompanyId: companyId);
        if (!_matchesCapturedSession(container, scope)) return;
        final reloadError = container.read(companyContextProvider).errorMessage;
        if (reloadError == null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Invitación aceptada correctamente.')),
          );
        }
      } on StateError {
        // Contenedor liberado antes de finalizar la reconciliación.
      }
    } on ApiException catch (e) {
      if (!mounted || !_matchesCapturedSession(container, scope)) return;
      setState(() {
        _inviteError = e.message;
      });
    } catch (_) {
      if (!mounted || !_matchesCapturedSession(container, scope)) return;
      setState(() {
        _inviteError = 'No fue posible aceptar la invitación.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _acceptingInvite = false;
        });
      }
    }
  }

  Future<void> _showCreateCompanyDialog() {
    return _openCompanyDialogFlow(
      ({
        required onWriteStarted,
        required onWriteFailed,
        required onReconcileFinished,
      }) => CreateCompanyDialog(
        onWriteStarted: onWriteStarted,
        onWriteFailed: onWriteFailed,
        onReconcileFinished: onReconcileFinished,
      ),
    );
  }

  Future<void> _showAcceptInvitationDialog() {
    return _openCompanyDialogFlow(
      ({
        required onWriteStarted,
        required onWriteFailed,
        required onReconcileFinished,
      }) => AcceptInvitationDialog(
        onWriteStarted: onWriteStarted,
        onWriteFailed: onWriteFailed,
        onReconcileFinished: onReconcileFinished,
      ),
    );
  }

  Future<void> _openCompanyDialogFlow(
    Widget Function({
      required VoidCallback onWriteStarted,
      required VoidCallback onWriteFailed,
      required VoidCallback onReconcileFinished,
    })
    dialogBuilder,
  ) async {
    if (_isCompanyDialogBusy || _acceptingInvite) return;
    final opId = ++_companyDialogSeq;
    final container = ProviderScope.containerOf(context, listen: false);
    final companyNotifier = container.read(companyContextProvider.notifier);
    final initialAuth = container.read(authStateProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );

    _activeCompanyDialogOpId = opId;
    _childWritePending = false;
    _hostReloadPending = false;
    _childRouteDisposed = false;

    try {
      final targetCompanyId = await showAppFormDialog<int>(
        context: context,
        onRouteDisposed: () {
          if (opId != _activeCompanyDialogOpId) return;
          _childRouteDisposed = true;
          if (!_childWritePending && !_hostReloadPending) {
            _activeCompanyDialogOpId = null;
          }
        },
        builder:
            (_) => dialogBuilder(
              onWriteStarted: () {
                if (opId != _activeCompanyDialogOpId) return;
                _childWritePending = true;
              },
              onWriteFailed: () {
                if (opId != _activeCompanyDialogOpId) return;
                _childWritePending = false;
                if (_childRouteDisposed && !_hostReloadPending) {
                  _activeCompanyDialogOpId = null;
                }
              },
              onReconcileFinished: () {
                if (opId != _activeCompanyDialogOpId) return;
                _childWritePending = false;
                _hostReloadPending = false;
                _activeCompanyDialogOpId = null;
              },
            ),
      );

      if (opId != _activeCompanyDialogOpId) return;
      // El diálogo cerró normalmente: la escritura remota ya finalizó y ahora
      // el anfitrión mantiene el bloqueo durante la recarga normal.
      _childWritePending = false;
      if (targetCompanyId != null) {
        try {
          final currentAuth = container.read(authStateProvider);
          final currentAuthGen =
              container.read(apiClientProvider).authGeneration;
          if (scope.matchesSession(
            isAuthenticated: currentAuth.isAuthenticated,
            userId: currentAuth.user?.id,
            authGeneration: currentAuthGen,
          )) {
            _hostReloadPending = true;
            await companyNotifier.loadMemberships(
              preferredCompanyId: targetCompanyId,
            );
          }
        } on StateError {
          // Contenedor liberado antes de finalizar la reconciliación.
        } finally {
          if (opId == _activeCompanyDialogOpId) {
            _hostReloadPending = false;
          }
        }
      }
    } finally {
      if (opId == _activeCompanyDialogOpId &&
          !_childWritePending &&
          !_hostReloadPending) {
        _activeCompanyDialogOpId = null;
      }
    }
  }

  String _resolveCatalogLabel(
    List<CompanyCatalogOption>? catalog,
    int? id,
    String prefix,
  ) {
    if (id == null) return 'Sin especificar';
    if (catalog != null) {
      for (final item in catalog) {
        if (item.id == id) return item.name;
      }
    }
    return '$prefix #$id';
  }

  @override
  Widget build(BuildContext context) {
    final companyState = ref.watch(companyContextProvider);
    final membership = companyState.selectedMembership;
    final detailAsync = ref.watch(selectedCompanyDetailProvider);
    final membersAsync = ref.watch(companyMembersProvider);
    final sectors = ref.watch(companySectorsProvider).valueOrNull;
    final sizes = ref.watch(companySizesProvider).valueOrNull;
    final canAddCompanyContext =
        !companyState.loading && !companyState.lockedByEvaluation;
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final horizontalPadding =
        viewportWidth < AsgBreakpoints.compactMax
            ? AsgSpacing.lg
            : AsgSpacing.xl;

    return Scaffold(
      appBar: const AsgAppBar(),
      body: AsgPageCanvas(
        maxWidth: 1120,
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async {
              await ref.read(companyContextProvider.notifier).loadMemberships();
              ref.invalidate(selectedCompanyDetailProvider);
              ref.invalidate(companyMembersProvider);
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: AsgSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AsgPageHeader(
                    eyebrow: 'Gestión empresarial',
                    eyebrowIcon: Icons.apartment_rounded,
                    title: 'Empresa',
                    subtitle:
                        'Consulta la información y los integrantes de la empresa seleccionada.',
                    trailing:
                        canAddCompanyContext &&
                                companyState.memberships.isNotEmpty
                            ? Wrap(
                              spacing: AsgSpacing.sm,
                              runSpacing: AsgSpacing.sm,
                              children: [
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(
                                      0,
                                      AsgInteraction.minTouchTarget,
                                    ),
                                  ),
                                  onPressed: _showCreateCompanyDialog,
                                  icon: const Icon(
                                    Icons.add_business_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Crear empresa'),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(
                                      0,
                                      AsgInteraction.minTouchTarget,
                                    ),
                                  ),
                                  onPressed: _showAcceptInvitationDialog,
                                  icon: const Icon(
                                    Icons.mark_email_read_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Ingresar invitación'),
                                ),
                              ],
                            )
                            : null,
                  ),
                  const SizedBox(height: AsgSpacing.lg),
                  if (companyState.loading)
                    const AsgSkeletonList(itemCount: 3)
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
                    _NoCompaniesOnboarding(
                      inviteController: _inviteController,
                      acceptingInvite: _acceptingInvite,
                      inviteError: _inviteError,
                      onAcceptInvite: _acceptInvitation,
                      onCreateCompany:
                          _acceptingInvite ? null : _showCreateCompanyDialog,
                    )
                  else if (membership == null)
                    AsgUiState(
                      type: AsgUiStateType.empty,
                      icon: Icons.apartment_rounded,
                      title: 'Selecciona una empresa',
                      message:
                          'Selecciona una empresa o crea una nueva para continuar.',
                      actionLabel: 'Seleccionar empresa',
                      onAction: () => showCompanySelectorSheet(context),
                    )
                  else ...[
                    if (companyState.lockedByEvaluation) ...[
                      const _CompanyEvaluationLockBanner(),
                      const SizedBox(height: AsgSpacing.lg),
                    ],
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final textScale = MediaQuery.textScalerOf(
                          context,
                        ).scale(1.0);
                        const minDetailWidth = 360.0;
                        const minMembersWidth = 420.0;
                        const detailFlex = 5;
                        const membersFlex = 6;
                        const totalFlex = detailFlex + membersFlex;
                        const columnGap = AsgSpacing.lg;
                        final minTwoColumnWidth =
                            math.max(
                              minDetailWidth * totalFlex / detailFlex,
                              minMembersWidth * totalFlex / membersFlex,
                            ) +
                            columnGap;
                        final twoColumns =
                            textScale < 1.8 &&
                            constraints.maxWidth >= minTwoColumnWidth;
                        final cardPadding =
                            constraints.maxWidth < AsgBreakpoints.compactMax
                                ? AsgSpacing.lg
                                : AsgSpacing.xl;

                        final detailCard = Container(
                          key: const ValueKey('company_general_info_card'),
                          decoration: buildAsgCardDecoration(),
                          padding: EdgeInsets.all(cardPadding),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const AsgIconTile(
                                    icon: Icons.apartment_rounded,
                                  ),
                                  const SizedBox(width: AsgSpacing.md),
                                  const Expanded(
                                    child: AsgSectionHeader(
                                      title: 'Información general',
                                      subtitle:
                                          'Datos de la empresa seleccionada.',
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(
                                height: AsgSpacing.xl,
                                thickness: 1,
                                color: AsgColors.divider,
                              ),
                              _CompanyDetailRow(
                                icon: Icons.business_outlined,
                                label: 'Nombre de la empresa',
                                value:
                                    detailAsync.valueOrNull?.name ??
                                    membership.companyName,
                              ),
                              _CompanyDetailRow(
                                icon: Icons.badge_outlined,
                                label: 'Rol empresarial',
                                value: membership.role.label,
                              ),
                              detailAsync.when(
                                loading:
                                    () => const Padding(
                                      padding: EdgeInsets.only(
                                        top: AsgSpacing.xs,
                                      ),
                                      child: AsgSkeletonList(itemCount: 3),
                                    ),
                                error:
                                    (err, _) => AsgUiState(
                                      type: AsgUiStateType.error,
                                      title: 'No pudimos cargar la información',
                                      message: err.toString(),
                                      actionLabel: 'Reintentar',
                                      onAction:
                                          () => ref.invalidate(
                                            selectedCompanyDetailProvider,
                                          ),
                                    ),
                                data: (detail) {
                                  if (detail == null) {
                                    return const AsgUiState(
                                      type: AsgUiStateType.info,
                                      title: 'Información no disponible',
                                      message:
                                          'No hay información empresarial disponible.',
                                    );
                                  }
                                  final nextDate =
                                      detail.nextEvaluation != null
                                          ? DateFormat(
                                            'dd/MM/yyyy',
                                          ).format(detail.nextEvaluation!)
                                          : 'Disponible inmediatamente';
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _CompanyDetailRow(
                                        icon: Icons.work_outline_rounded,
                                        label: 'Sector económico',
                                        value: _resolveCatalogLabel(
                                          sectors,
                                          detail.sectorId,
                                          'Sector',
                                        ),
                                      ),
                                      _CompanyDetailRow(
                                        icon: Icons.groups_2_outlined,
                                        label: 'Tamaño de la empresa',
                                        value: _resolveCatalogLabel(
                                          sizes,
                                          detail.sizeId,
                                          'Tamaño',
                                        ),
                                      ),
                                      _CompanyDetailRow(
                                        icon: Icons.verified_outlined,
                                        label: 'Estado de la empresa',
                                        valueWidget: _CompanyStatusChip(
                                          icon:
                                              detail.active
                                                  ? Icons.check_circle_outline
                                                  : Icons.pause_circle_outline,
                                          label:
                                              detail.active
                                                  ? 'Activa'
                                                  : 'Inactiva',
                                          foregroundColor:
                                              detail.active
                                                  ? AsgColors.success
                                                  : AsgColors.textMuted,
                                          backgroundColor:
                                              detail.active
                                                  ? AsgColors.successSurface
                                                  : AsgColors.trackBackground,
                                        ),
                                      ),
                                      _CompanyDetailRow(
                                        icon: Icons.event_repeat_outlined,
                                        label: 'Ciclo semestral',
                                        value:
                                            detail.biannualEvaluation
                                                ? 'Activo'
                                                : 'Primera evaluación pendiente',
                                      ),
                                      _CompanyDetailRow(
                                        icon: Icons.calendar_today_outlined,
                                        label: 'Próxima evaluación',
                                        value: nextDate,
                                        showDivider: false,
                                      ),
                                    ],
                                  );
                                },
                              ),
                              if (companyState.memberships.length > 1) ...[
                                const SizedBox(height: AsgSpacing.lg),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(
                                        0,
                                        AsgInteraction.minTouchTarget,
                                      ),
                                    ),
                                    onPressed:
                                        companyState.lockedByEvaluation
                                            ? null
                                            : () => showCompanySelectorSheet(
                                              context,
                                            ),
                                    icon: const Icon(Icons.swap_horiz_rounded),
                                    label: const Text('Cambiar de empresa'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );

                        final membersCount = membersAsync.valueOrNull?.length;
                        final membersCard = Container(
                          key: const ValueKey('company_members_card'),
                          decoration: buildAsgCardDecoration(),
                          padding: EdgeInsets.all(cardPadding),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const AsgIconTile(
                                    icon: Icons.groups_outlined,
                                  ),
                                  const SizedBox(width: AsgSpacing.md),
                                  Expanded(
                                    child: AsgSectionHeader(
                                      title: 'Integrantes',
                                      subtitle:
                                          'Personas vinculadas a la empresa seleccionada.',
                                      trailing:
                                          membersCount != null
                                              ? _CompanyStatusChip(
                                                icon: Icons.people_outline,
                                                label:
                                                    '$membersCount ${membersCount == 1 ? 'integrante' : 'integrantes'}',
                                                foregroundColor:
                                                    AsgColors.brandPrimary,
                                                backgroundColor:
                                                    AsgColors.surfaceBlue,
                                              )
                                              : null,
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(
                                height: AsgSpacing.xl,
                                thickness: 1,
                                color: AsgColors.divider,
                              ),
                              membersAsync.when(
                                loading:
                                    () => const AsgSkeletonList(itemCount: 3),
                                error:
                                    (err, _) => AsgUiState(
                                      type: AsgUiStateType.error,
                                      title:
                                          'No se pudieron cargar los integrantes',
                                      message: err.toString(),
                                      actionLabel: 'Reintentar',
                                      onAction:
                                          () => ref.invalidate(
                                            companyMembersProvider,
                                          ),
                                    ),
                                data: (members) {
                                  if (members.isEmpty) {
                                    return const AsgUiState(
                                      type: AsgUiStateType.empty,
                                      icon: Icons.group_off_outlined,
                                      title: 'Sin integrantes registrados',
                                      message:
                                          'No hay integrantes registrados en esta empresa.',
                                    );
                                  }
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (
                                        var i = 0;
                                        i < members.length;
                                        i++
                                      ) ...[
                                        _CompanyMemberTile(member: members[i]),
                                        if (i < members.length - 1)
                                          const SizedBox(height: AsgSpacing.sm),
                                      ],
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                        );

                        if (twoColumns) {
                          return Row(
                            key: const ValueKey('company_two_column_layout'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 5, child: detailCard),
                              const SizedBox(width: AsgSpacing.lg),
                              Expanded(flex: 6, child: membersCard),
                            ],
                          );
                        }

                        return Column(
                          key: const ValueKey('company_single_column_layout'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            detailCard,
                            const SizedBox(height: AsgSpacing.lg),
                            membersCard,
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompanyEvaluationLockBanner extends StatelessWidget {
  const _CompanyEvaluationLockBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('company_evaluation_lock_banner'),
      padding: const EdgeInsets.all(AsgSpacing.md),
      decoration: BoxDecoration(
        color: AsgColors.warningSurface,
        borderRadius: BorderRadius.circular(AsgRadii.card),
        border: Border.all(color: AsgColors.warningBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.lock_outline_rounded,
            size: 20,
            color: AsgColors.warning,
          ),
          const SizedBox(width: AsgSpacing.sm),
          Expanded(
            child: Text(
              'Evaluación en curso: el cambio o creación de empresas está bloqueado mientras tengas un autodiagnóstico activo.',
              style: AsgTypography.bodySecondary.copyWith(
                color: AsgColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompanyStatusChip extends StatelessWidget {
  const _CompanyStatusChip({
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

class _CompanyMemberTile extends StatelessWidget {
  const _CompanyMemberTile({required this.member});

  final CompanyMember member;

  @override
  Widget build(BuildContext context) {
    final isActive = member.status == 'ACTIVE';
    final initial =
        member.displayName.trim().isNotEmpty
            ? member.displayName.trim()[0].toUpperCase()
            : 'M';

    return Container(
      padding: const EdgeInsets.all(AsgSpacing.md),
      decoration: BoxDecoration(
        color: AsgColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        border: Border.all(color: AsgColors.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            backgroundColor: AsgColors.surfaceBlue,
            child: Text(
              initial,
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: AsgSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  member.displayName,
                  style: AsgTypography.bodyPrimary.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(member.email, style: AsgTypography.metadata),
                if (member.position != null &&
                    member.position!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(member.position!, style: AsgTypography.bodySecondary),
                ],
                const SizedBox(height: AsgSpacing.sm),
                Wrap(
                  spacing: AsgSpacing.xs,
                  runSpacing: AsgSpacing.xs,
                  children: [
                    _CompanyStatusChip(
                      icon: Icons.badge_outlined,
                      label: member.role.label,
                      foregroundColor: AsgColors.brandPrimary,
                      backgroundColor: AsgColors.surfaceBlue,
                    ),
                    _CompanyStatusChip(
                      icon:
                          isActive
                              ? Icons.check_circle_outline
                              : Icons.pause_circle_outline,
                      label: isActive ? 'Activo' : 'Inactivo',
                      foregroundColor:
                          isActive ? AsgColors.success : AsgColors.textMuted,
                      backgroundColor:
                          isActive
                              ? AsgColors.successSurface
                              : AsgColors.trackBackground,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompanyDetailRow extends StatelessWidget {
  const _CompanyDetailRow({
    required this.icon,
    required this.label,
    this.value,
    this.valueWidget,
    this.showDivider = true,
  }) : assert(value != null || valueWidget != null);

  final IconData icon;
  final String label;
  final String? value;
  final Widget? valueWidget;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final stackVertical =
                constraints.maxWidth < 340 || textScale >= 1.5;
            final labelRow = Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(icon, size: 16, color: AsgColors.iconMuted),
                ),
                const SizedBox(width: AsgSpacing.sm),
                Flexible(
                  child: Text(label, style: AsgTypography.bodySecondary),
                ),
              ],
            );

            final resolvedValue =
                valueWidget ??
                Text(
                  value!,
                  textAlign: stackVertical ? TextAlign.start : TextAlign.end,
                  style: AsgTypography.bodyPrimary.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                );

            if (stackVertical) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  labelRow,
                  const SizedBox(height: AsgSpacing.xs),
                  Padding(
                    padding: const EdgeInsets.only(left: 24),
                    child: resolvedValue,
                  ),
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: labelRow),
                const SizedBox(width: AsgSpacing.md),
                Expanded(
                  flex: 5,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: resolvedValue,
                  ),
                ),
              ],
            );
          },
        ),
        if (showDivider)
          const Divider(
            height: AsgSpacing.lg,
            thickness: 1,
            color: AsgColors.divider,
          ),
      ],
    );
  }
}

class _NoCompaniesOnboarding extends StatelessWidget {
  const _NoCompaniesOnboarding({
    required this.inviteController,
    required this.acceptingInvite,
    required this.inviteError,
    required this.onAcceptInvite,
    required this.onCreateCompany,
  });

  final TextEditingController inviteController;
  final bool acceptingInvite;
  final String? inviteError;
  final VoidCallback onAcceptInvite;
  final VoidCallback? onCreateCompany;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AsgUiState(
          type: AsgUiStateType.info,
          icon: Icons.business_center_outlined,
          title: 'Configura tu primera empresa',
          message:
              'Crea una nueva organización o acepta un token de invitación para comenzar.',
        ),
        const SizedBox(height: AsgSpacing.md),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, AsgInteraction.minTouchTarget),
          ),
          onPressed: onCreateCompany,
          icon: const Icon(Icons.add_business_rounded),
          label: const Text('Crear una empresa'),
        ),
        const SizedBox(height: AsgSpacing.lg),
        Container(
          decoration: buildAsgCardDecoration(),
          padding: const EdgeInsets.all(AsgSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AsgIconTile(icon: Icons.mark_email_read_outlined),
                  const SizedBox(width: AsgSpacing.md),
                  const Expanded(
                    child: AsgSectionHeader(
                      title: 'Aceptar invitación',
                      subtitle:
                          'Incorpórate a una empresa existente con tu token.',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AsgSpacing.md),
              AsgTextField(
                label: 'Token de invitación',
                labelIcon: Icons.vpn_key_outlined,
                controller: inviteController,
                enabled: !acceptingInvite,
                hintText: 'Introduce tu token',
                errorText: inviteError,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => onAcceptInvite(),
              ),
              const SizedBox(height: AsgSpacing.md),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, AsgInteraction.minTouchTarget),
                ),
                onPressed: acceptingInvite ? null : onAcceptInvite,
                icon:
                    acceptingInvite
                        ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : const Icon(Icons.check_circle_outline, size: 18),
                label: Text(
                  acceptingInvite
                      ? 'Aceptando invitación...'
                      : 'Aceptar invitación',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class CreateCompanyDialog extends ConsumerStatefulWidget {
  const CreateCompanyDialog({
    super.key,
    this.onWriteStarted,
    this.onWriteFailed,
    this.onWriteSucceeded,
    this.onReconcileFinished,
  });

  final VoidCallback? onWriteStarted;
  final VoidCallback? onWriteFailed;
  final ValueChanged<int>? onWriteSucceeded;
  final VoidCallback? onReconcileFinished;

  @override
  ConsumerState<CreateCompanyDialog> createState() =>
      _CreateCompanyDialogState();
}

void _reconcileCompanyContextAfterRouteRemoval(
  ProviderContainer container,
  AsgModalOperationScope scope,
  int companyId, {
  VoidCallback? onReconcileFinished,
}) {
  unawaited(
    _reconcileCompanyContextAfterRouteRemovalAsync(
      container,
      scope,
      companyId,
      onReconcileFinished: onReconcileFinished,
    ),
  );
}

Future<void> _reconcileCompanyContextAfterRouteRemovalAsync(
  ProviderContainer container,
  AsgModalOperationScope scope,
  int companyId, {
  VoidCallback? onReconcileFinished,
}) async {
  try {
    final currentAuth = container.read(authStateProvider);
    final currentAuthGen = container.read(apiClientProvider).authGeneration;
    if (!scope.matchesSession(
      isAuthenticated: currentAuth.isAuthenticated,
      userId: currentAuth.user?.id,
      authGeneration: currentAuthGen,
    )) {
      return;
    }
    await container
        .read(companyContextProvider.notifier)
        .loadMemberships(preferredCompanyId: companyId);
  } on StateError {
    // Contenedor liberado externamente; no aplicar reconciliación huérfana.
  } finally {
    onReconcileFinished?.call();
  }
}

class _CreateCompanyDialogState extends ConsumerState<CreateCompanyDialog>
    with AsgModalRouteLifecycleMixin<CreateCompanyDialog, int> {
  final _nameController = TextEditingController();
  final _nameFocusNode = FocusNode();
  List<CompanyCatalogOption> _sectors = const [];
  List<CompanyCatalogOption> _sizes = const [];
  bool _loadingCatalogs = true;
  int? _selectedSectorId;
  int? _selectedSizeId;
  String? _dialogError;

  @override
  void initState() {
    super.initState();
    _loadCatalogs();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadCatalogs() async {
    final repo = ref.read(companyRepositoryProvider);
    try {
      final results = await Future.wait([repo.listSectors(), repo.listSizes()]);
      if (!mounted) return;
      setState(() {
        _sectors = results[0];
        _sizes = results[1];
        _loadingCatalogs = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingCatalogs = false;
      });
    }
  }

  Future<void> _submit() async {
    if (!canStartModalWrite) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _dialogError = 'El nombre es obligatorio.';
      });
      _nameFocusNode.requestFocus();
      return;
    }

    final container = ProviderScope.containerOf(context, listen: false);
    final initialAuth = container.read(authStateProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );

    if (!beginModalWrite()) return;
    widget.onWriteStarted?.call();
    setState(() {
      _dialogError = null;
    });

    try {
      final id = await ref
          .read(companyRepositoryProvider)
          .createCompany(
            name: name,
            sectorId: _selectedSectorId,
            sizeId: _selectedSizeId,
          );
      widget.onWriteSucceeded?.call(id);
      final status = completeOwnedModalRoute(
        id,
        onRouteUnavailable:
            (createdId) => _reconcileCompanyContextAfterRouteRemoval(
              container,
              scope,
              createdId,
              onReconcileFinished: widget.onReconcileFinished,
            ),
      );
      if (status == AsgModalRouteCompletionStatus.deferredUntilCurrent &&
          mounted) {
        setState(() {});
      }
    } on ApiException catch (e) {
      markModalWriteRecoverableError();
      widget.onWriteFailed?.call();
      if (!mounted) return;
      setState(() {
        _dialogError = e.message;
      });
    } catch (_) {
      markModalWriteRecoverableError();
      widget.onWriteFailed?.call();
      if (!mounted) return;
      setState(() {
        _dialogError = 'No fue posible crear la empresa.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = isModalInteractionLocked;
    final submitting = isModalSubmitting;
    final primaryLabel =
        submitting
            ? 'Guardando...'
            : (isModalDeferredCompletion ? 'Empresa creada' : 'Crear empresa');

    return AppFormDialog(
      title: 'Crear empresa',
      subtitle:
          'Registra una empresa para gestionar sus evaluaciones ASG. Serás su administrador empresarial.',
      icon: Icons.add_business_outlined,
      showCloseButton: true,
      onClose: locked ? null : () => cancelOwnedModalRoute(),
      busy: shouldBlockModalDismissal,
      errorMessage: _dialogError,
      footerLeading: const Text(
        '* Campos obligatorios',
        style: AsgTypography.metadata,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AsgTextField(
            label: 'Nombre de la empresa',
            labelIcon: Icons.apartment_outlined,
            requiredField: true,
            controller: _nameController,
            focusNode: _nameFocusNode,
            enabled: !locked,
            hintText: 'Nombre de la empresa',
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
          ),
          if (_loadingCatalogs) ...[
            const SizedBox(height: AsgSpacing.md),
            Semantics(
              liveRegion: true,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Cargando sectores y tamaños empresariales...',
                    style: AsgTypography.metadata,
                  ),
                  SizedBox(height: AsgSpacing.xs),
                  LinearProgressIndicator(minHeight: 2),
                ],
              ),
            ),
          ],
          if (_sectors.isNotEmpty) ...[
            const SizedBox(height: AsgSpacing.lg),
            AsgSelectField<int?>(
              label: 'Sector económico',
              labelIcon: Icons.account_tree_outlined,
              value: _selectedSectorId,
              enabled: !locked,
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Sin especificar'),
                ),
                ..._sectors.map(
                  (s) =>
                      DropdownMenuItem<int?>(value: s.id, child: Text(s.name)),
                ),
              ],
              onChanged:
                  locked ? null : (v) => setState(() => _selectedSectorId = v),
            ),
          ],
          if (_sizes.isNotEmpty) ...[
            const SizedBox(height: AsgSpacing.lg),
            AsgSelectField<int?>(
              label: 'Tamaño de la empresa',
              labelIcon: Icons.bar_chart_rounded,
              value: _selectedSizeId,
              enabled: !locked,
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Sin especificar'),
                ),
                ..._sizes.map(
                  (s) =>
                      DropdownMenuItem<int?>(value: s.id, child: Text(s.name)),
                ),
              ],
              onChanged:
                  locked ? null : (v) => setState(() => _selectedSizeId = v),
            ),
          ],
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: locked ? null : () => cancelOwnedModalRoute(),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: locked ? null : _submit,
          icon:
              submitting
                  ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AsgColors.textInverse,
                    ),
                  )
                  : const Icon(Icons.check_rounded, size: 18),
          label: Text(primaryLabel),
        ),
      ],
    );
  }
}

class AcceptInvitationDialog extends ConsumerStatefulWidget {
  const AcceptInvitationDialog({
    super.key,
    this.onWriteStarted,
    this.onWriteFailed,
    this.onWriteSucceeded,
    this.onReconcileFinished,
  });

  final VoidCallback? onWriteStarted;
  final VoidCallback? onWriteFailed;
  final ValueChanged<int>? onWriteSucceeded;
  final VoidCallback? onReconcileFinished;

  @override
  ConsumerState<AcceptInvitationDialog> createState() =>
      _AcceptInvitationDialogState();
}

class _AcceptInvitationDialogState extends ConsumerState<AcceptInvitationDialog>
    with AsgModalRouteLifecycleMixin<AcceptInvitationDialog, int> {
  final _tokenController = TextEditingController();
  final _tokenFocusNode = FocusNode();
  String? _error;

  @override
  void dispose() {
    _tokenController.dispose();
    _tokenFocusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!canStartModalWrite) return;
    final token = _tokenController.text.trim();
    if (token.isEmpty) {
      setState(() => _error = 'Ingresa el código o token de invitación.');
      _tokenFocusNode.requestFocus();
      return;
    }

    final container = ProviderScope.containerOf(context, listen: false);
    final initialAuth = container.read(authStateProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );

    if (!beginModalWrite()) return;
    widget.onWriteStarted?.call();
    setState(() {
      _error = null;
    });

    try {
      final companyId = await ref
          .read(companyRepositoryProvider)
          .acceptInvitation(token);
      widget.onWriteSucceeded?.call(companyId);
      final status = completeOwnedModalRoute(
        companyId,
        onRouteUnavailable:
            (joinedId) => _reconcileCompanyContextAfterRouteRemoval(
              container,
              scope,
              joinedId,
              onReconcileFinished: widget.onReconcileFinished,
            ),
      );
      if (status == AsgModalRouteCompletionStatus.deferredUntilCurrent &&
          mounted) {
        setState(() {});
      }
    } on ApiException catch (e) {
      markModalWriteRecoverableError();
      widget.onWriteFailed?.call();
      if (!mounted) return;
      setState(() {
        _error = e.message;
      });
    } catch (_) {
      markModalWriteRecoverableError();
      widget.onWriteFailed?.call();
      if (!mounted) return;
      setState(() {
        _error = 'No fue posible aceptar la invitación.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = isModalInteractionLocked;
    final submitting = isModalSubmitting;
    final primaryLabel =
        submitting
            ? 'Procesando...'
            : (isModalDeferredCompletion
                ? 'Invitación aceptada'
                : 'Aceptar invitación');

    return AppFormDialog(
      title: 'Introducir invitación',
      subtitle: 'Incorpórate a una empresa mediante tu token de invitación.',
      icon: Icons.confirmation_number_outlined,
      showCloseButton: true,
      onClose: locked ? null : () => cancelOwnedModalRoute(),
      busy: shouldBlockModalDismissal,
      errorMessage: _error,
      footerLeading: const Text(
        '* Campos obligatorios',
        style: AsgTypography.metadata,
      ),
      content: AsgTextField(
        label: 'Token de invitación',
        labelIcon: Icons.vpn_key_outlined,
        requiredField: true,
        controller: _tokenController,
        focusNode: _tokenFocusNode,
        enabled: !locked,
        hintText: 'Introduce tu token',
        helperText:
            'Utiliza el token que recibiste en tu invitación empresarial.',
        textInputAction: TextInputAction.done,
        onFieldSubmitted: (_) => _submit(),
      ),
      actions: [
        OutlinedButton(
          onPressed: locked ? null : () => cancelOwnedModalRoute(),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: locked ? null : _submit,
          icon:
              submitting
                  ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AsgColors.textInverse,
                    ),
                  )
                  : const Icon(Icons.check_rounded, size: 18),
          label: Text(primaryLabel),
        ),
      ],
    );
  }
}
