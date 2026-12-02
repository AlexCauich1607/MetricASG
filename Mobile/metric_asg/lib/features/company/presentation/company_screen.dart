import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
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
  String? _inviteError;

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

  Future<void> _showCreateCompanyDialog() async {
    final createdCompanyId = await showDialog<int>(
      context: context,
      builder: (_) => const CreateCompanyDialog(),
    );

    if (createdCompanyId != null && mounted) {
      await ref
          .read(companyContextProvider.notifier)
          .loadMemberships(preferredCompanyId: createdCompanyId);
    }
  }

  Future<void> _showAcceptInvitationDialog() async {
    final joinedCompanyId = await showDialog<int>(
      context: context,
      builder: (_) => const AcceptInvitationDialog(),
    );

    if (joinedCompanyId != null && mounted) {
      await ref
          .read(companyContextProvider.notifier)
          .loadMemberships(preferredCompanyId: joinedCompanyId);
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
  const CreateCompanyDialog({super.key});

  @override
  ConsumerState<CreateCompanyDialog> createState() =>
      _CreateCompanyDialogState();
}

class _CreateCompanyDialogState extends ConsumerState<CreateCompanyDialog> {
  final _nameController = TextEditingController();
  List<CompanyCatalogOption> _sectors = const [];
  List<CompanyCatalogOption> _sizes = const [];
  bool _loadingCatalogs = true;
  int? _selectedSectorId;
  int? _selectedSizeId;
  String? _dialogError;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _loadCatalogs();
  }

  @override
  void dispose() {
    _nameController.dispose();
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
    if (_creating) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _dialogError = 'El nombre es obligatorio.';
      });
      return;
    }

    setState(() {
      _creating = true;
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
      if (mounted) {
        Navigator.of(context).pop(id);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _dialogError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _dialogError = 'No fue posible crear la empresa.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Crear empresa',
      icon: Icons.add_business_outlined,
      errorMessage: _dialogError,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            enabled: !_creating,
            decoration: const InputDecoration(
              labelText: 'Nombre de la empresa *',
            ),
          ),
          if (_loadingCatalogs) ...[
            const SizedBox(height: AsgSpacing.md),
            const LinearProgressIndicator(minHeight: 2),
          ],
          if (_sectors.isNotEmpty) ...[
            const SizedBox(height: AsgSpacing.md),
            DropdownButtonFormField<int?>(
              value: _selectedSectorId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Sector'),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Opcional'),
                ),
                ..._sectors.map(
                  (s) => DropdownMenuItem<int?>(
                    value: s.id,
                    child: Text(s.name, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
              onChanged:
                  _creating
                      ? null
                      : (v) => setState(() => _selectedSectorId = v),
            ),
          ],
          if (_sizes.isNotEmpty) ...[
            const SizedBox(height: AsgSpacing.md),
            DropdownButtonFormField<int?>(
              value: _selectedSizeId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Tamaño'),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Opcional'),
                ),
                ..._sizes.map(
                  (s) => DropdownMenuItem<int?>(
                    value: s.id,
                    child: Text(s.name, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
              onChanged:
                  _creating ? null : (v) => setState(() => _selectedSizeId = v),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _creating ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _creating ? null : _submit,
          child: Text(_creating ? 'Creando...' : 'Crear'),
        ),
      ],
    );
  }
}

class AcceptInvitationDialog extends ConsumerStatefulWidget {
  const AcceptInvitationDialog({super.key});

  @override
  ConsumerState<AcceptInvitationDialog> createState() =>
      _AcceptInvitationDialogState();
}

class _AcceptInvitationDialogState
    extends ConsumerState<AcceptInvitationDialog> {
  final _tokenController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final token = _tokenController.text.trim();
    if (token.isEmpty) {
      setState(() => _error = 'Ingresa el código o token de invitación.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final companyId = await ref
          .read(companyRepositoryProvider)
          .acceptInvitation(token);
      if (mounted) {
        Navigator.of(context).pop(companyId);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'No fue posible aceptar la invitación.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFormDialog(
      title: 'Ingresar invitación',
      subtitle:
          'Pega el token enviado por el administrador de la organización.',
      icon: Icons.mark_email_read_outlined,
      errorMessage: _error,
      content: TextField(
        controller: _tokenController,
        enabled: !_submitting,
        decoration: const InputDecoration(
          labelText: 'Token de invitación *',
          hintText: 'Ej. inv_xxxxxxxx',
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: Text(_submitting ? 'Aceptando...' : 'Aceptar invitación'),
        ),
      ],
    );
  }
}
