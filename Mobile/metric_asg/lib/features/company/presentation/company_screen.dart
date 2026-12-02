import 'dart:async';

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

  Future<void> _acceptInvitation() async {
    final token = _inviteController.text.trim();
    if (token.isEmpty || _acceptingInvite) return;

    setState(() {
      _acceptingInvite = true;
      _inviteError = null;
    });

    try {
      final companyId = await ref
          .read(companyRepositoryProvider)
          .acceptInvitation(token);
      _inviteController.clear();
      await ref
          .read(companyContextProvider.notifier)
          .loadMemberships(preferredCompanyId: companyId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invitación aceptada correctamente.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _inviteError = e.message;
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
    if (_isCompanyDialogBusy) return;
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

    return Scaffold(
      appBar: const AsgAppBar(),
      body: AsgPageCanvas(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async {
              await ref.read(companyContextProvider.notifier).loadMemberships();
              ref.invalidate(selectedCompanyDetailProvider);
              ref.invalidate(companyMembersProvider);
            },
            child: ListView(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              children: [
                AsgPageHeader(
                  icon: Icons.apartment_rounded,
                  title: 'Empresa',
                  subtitle:
                      'Gestiona tu contexto empresarial, sector, tamaño e integrantes.',
                  trailing:
                      canAddCompanyContext &&
                              companyState.memberships.isNotEmpty
                          ? Wrap(
                            spacing: AsgSpacing.sm,
                            runSpacing: AsgSpacing.sm,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _showCreateCompanyDialog,
                                icon: const Icon(
                                  Icons.add_business_outlined,
                                  size: 18,
                                ),
                                label: const Text('Crear empresa'),
                              ),
                              OutlinedButton.icon(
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
                    onCreateCompany: _showCreateCompanyDialog,
                  )
                else if (membership == null)
                  AsgUiState(
                    type: AsgUiStateType.empty,
                    title: 'Selecciona una empresa',
                    message:
                        'Elige una organización para consultar su información.',
                    actionLabel: 'Seleccionar empresa',
                    onAction: () => showCompanySelectorSheet(context),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 780;
                      final detailCard = Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AsgSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: AsgColors.surfaceBlue,
                                      borderRadius: BorderRadius.circular(
                                        AsgRadii.sm,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.apartment_rounded,
                                      color: AsgColors.brandPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: AsgSpacing.md),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          membership.companyName,
                                          style: const TextStyle(
                                            color: AsgColors.textPrimary,
                                            fontSize: 17,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Rol: ${membership.role.label}',
                                          style: const TextStyle(
                                            color: AsgColors.brandPrimary,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AsgSpacing.md),
                              detailAsync.when(
                                loading: () => const LinearProgressIndicator(),
                                error:
                                    (err, _) => Text(
                                      err.toString(),
                                      style: const TextStyle(
                                        color: AsgColors.error,
                                      ),
                                    ),
                                data: (detail) {
                                  if (detail == null) {
                                    return const SizedBox.shrink();
                                  }
                                  final nextDate =
                                      detail.nextEvaluation != null
                                          ? DateFormat(
                                            'dd/MM/yyyy',
                                          ).format(detail.nextEvaluation!)
                                          : 'Disponible inmediatamente';
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _CompanyDetailRow(
                                        label: 'Sector',
                                        value: _resolveCatalogLabel(
                                          sectors,
                                          detail.sectorId,
                                          'Sector',
                                        ),
                                      ),
                                      _CompanyDetailRow(
                                        label: 'Tamaño',
                                        value: _resolveCatalogLabel(
                                          sizes,
                                          detail.sizeId,
                                          'Tamaño',
                                        ),
                                      ),
                                      _CompanyDetailRow(
                                        label: 'Estado',
                                        value:
                                            detail.active
                                                ? 'Activa'
                                                : 'Inactiva',
                                      ),
                                      _CompanyDetailRow(
                                        label: 'Ciclo semestral',
                                        value:
                                            detail.biannualEvaluation
                                                ? 'Activo'
                                                : 'Primera evaluación pendiente',
                                      ),
                                      _CompanyDetailRow(
                                        label: 'Próxima evaluación',
                                        value: nextDate,
                                      ),
                                    ],
                                  );
                                },
                              ),
                              if (companyState.memberships.length > 1) ...[
                                const SizedBox(height: AsgSpacing.md),
                                OutlinedButton.icon(
                                  onPressed:
                                      companyState.lockedByEvaluation
                                          ? null
                                          : () =>
                                              showCompanySelectorSheet(context),
                                  icon: const Icon(Icons.swap_horiz_rounded),
                                  label: const Text('Cambiar de empresa'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );

                      final membersCard = Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AsgSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Integrantes',
                                style: TextStyle(
                                  color: AsgColors.brandPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: AsgSpacing.md),
                              membersAsync.when(
                                loading:
                                    () => const Padding(
                                      padding: EdgeInsets.all(AsgSpacing.md),
                                      child: Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                    ),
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
                                    return const Text(
                                      'No hay integrantes registrados.',
                                      style: TextStyle(
                                        color: AsgColors.textMuted,
                                      ),
                                    );
                                  }
                                  return Column(
                                    children:
                                        members
                                            .map(
                                              (member) => Container(
                                                margin: const EdgeInsets.only(
                                                  bottom: AsgSpacing.sm,
                                                ),
                                                padding: const EdgeInsets.all(
                                                  AsgSpacing.md,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: AsgColors.surfaceMuted,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        AsgRadii.sm,
                                                      ),
                                                  border: Border.all(
                                                    color:
                                                        AsgColors.borderSubtle,
                                                  ),
                                                ),
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    CircleAvatar(
                                                      backgroundColor:
                                                          AsgColors.surfaceBlue,
                                                      child: Text(
                                                        member
                                                                .displayName
                                                                .isNotEmpty
                                                            ? member
                                                                .displayName[0]
                                                                .toUpperCase()
                                                            : 'M',
                                                        style: const TextStyle(
                                                          color:
                                                              AsgColors
                                                                  .brandPrimary,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(
                                                      width: AsgSpacing.md,
                                                    ),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            member.displayName,
                                                            style: const TextStyle(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              fontSize: 14,
                                                              color:
                                                                  AsgColors
                                                                      .textPrimary,
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            height: 2,
                                                          ),
                                                          Text(
                                                            member.email,
                                                            style: const TextStyle(
                                                              color:
                                                                  AsgColors
                                                                      .textMuted,
                                                              fontSize: 12,
                                                            ),
                                                          ),
                                                          if (member.position !=
                                                                  null &&
                                                              member.position!
                                                                  .trim()
                                                                  .isNotEmpty) ...[
                                                            const SizedBox(
                                                              height: 2,
                                                            ),
                                                            Text(
                                                              member.position!,
                                                              style: const TextStyle(
                                                                color:
                                                                    AsgColors
                                                                        .textSecondary,
                                                                fontSize: 12,
                                                              ),
                                                            ),
                                                          ],
                                                          const SizedBox(
                                                            height: 6,
                                                          ),
                                                          Wrap(
                                                            spacing: 6,
                                                            runSpacing: 4,
                                                            children: [
                                                              Container(
                                                                padding:
                                                                    const EdgeInsets.symmetric(
                                                                      horizontal:
                                                                          8,
                                                                      vertical:
                                                                          3,
                                                                    ),
                                                                decoration: BoxDecoration(
                                                                  color:
                                                                      AsgColors
                                                                          .surfaceBlue,
                                                                  borderRadius:
                                                                      BorderRadius.circular(
                                                                        AsgRadii
                                                                            .pill,
                                                                      ),
                                                                ),
                                                                child: Text(
                                                                  member
                                                                      .role
                                                                      .label,
                                                                  style: const TextStyle(
                                                                    color:
                                                                        AsgColors
                                                                            .brandPrimary,
                                                                    fontSize:
                                                                        11,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w700,
                                                                  ),
                                                                ),
                                                              ),
                                                              Container(
                                                                padding:
                                                                    const EdgeInsets.symmetric(
                                                                      horizontal:
                                                                          8,
                                                                      vertical:
                                                                          3,
                                                                    ),
                                                                decoration: BoxDecoration(
                                                                  color:
                                                                      member.status ==
                                                                              'ACTIVE'
                                                                          ? AsgColors
                                                                              .successSurface
                                                                          : AsgColors
                                                                              .trackBackground,
                                                                  borderRadius:
                                                                      BorderRadius.circular(
                                                                        AsgRadii
                                                                            .pill,
                                                                      ),
                                                                ),
                                                                child: Text(
                                                                  member.status ==
                                                                          'ACTIVE'
                                                                      ? 'Activo'
                                                                      : 'Inactivo',
                                                                  style: TextStyle(
                                                                    color:
                                                                        member.status ==
                                                                                'ACTIVE'
                                                                            ? AsgColors.success
                                                                            : AsgColors.textMuted,
                                                                    fontSize:
                                                                        11,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w700,
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            )
                                            .toList(),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      );

                      if (wide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: detailCard),
                            const SizedBox(width: AsgSpacing.lg),
                            Expanded(flex: 6, child: membersCard),
                          ],
                        );
                      }

                      return Column(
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
            ),
          ),
        ),
      ),
    );
  }
}

class _CompanyDetailRow extends StatelessWidget {
  const _CompanyDetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AsgSpacing.xs),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(color: AsgColors.textMuted, fontSize: 13),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: AsgColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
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
  final VoidCallback onCreateCompany;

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
          onPressed: onCreateCompany,
          icon: const Icon(Icons.add_business_rounded),
          label: const Text('Crear una empresa'),
        ),
        const SizedBox(height: AsgSpacing.lg),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Aceptar invitación',
                  style: TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AsgSpacing.sm),
                TextField(
                  controller: inviteController,
                  enabled: !acceptingInvite,
                  decoration: const InputDecoration(
                    labelText: 'Token de invitación',
                    hintText: 'Introduce tu token',
                  ),
                ),
                if (inviteError != null) ...[
                  const SizedBox(height: AsgSpacing.sm),
                  Text(
                    inviteError!,
                    style: const TextStyle(
                      color: AsgColors.error,
                      fontSize: 13,
                    ),
                  ),
                ],
                const SizedBox(height: AsgSpacing.md),
                OutlinedButton(
                  onPressed: acceptingInvite ? null : onAcceptInvite,
                  child: Text(
                    acceptingInvite
                        ? 'Aceptando invitación...'
                        : 'Aceptar invitación',
                  ),
                ),
              ],
            ),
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
