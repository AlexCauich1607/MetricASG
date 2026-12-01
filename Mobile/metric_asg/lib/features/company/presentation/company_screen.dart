import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/asg_app_bar.dart';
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
    final repo = ref.read(companyRepositoryProvider);
    List<CompanyCatalogOption> sectors = const [];
    List<CompanyCatalogOption> sizes = const [];
    try {
      final results = await Future.wait([repo.listSectors(), repo.listSizes()]);
      sectors = results[0];
      sizes = results[1];
    } catch (_) {
      // Los campos sector y tamaño son opcionales en el endpoint.
    }

    if (!mounted) return;

    final nameController = TextEditingController();
    int? selectedSectorId;
    int? selectedSizeId;
    String? dialogError;
    bool creating = false;

    final createdCompanyId = await showDialog<int>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Crear empresa'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      enabled: !creating,
                      decoration: const InputDecoration(
                        labelText: 'Nombre de la empresa *',
                      ),
                    ),
                    if (sectors.isNotEmpty) ...[
                      const SizedBox(height: AsgSpacing.md),
                      DropdownButtonFormField<int?>(
                        value: selectedSectorId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Sector'),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Opcional'),
                          ),
                          ...sectors.map(
                            (s) => DropdownMenuItem<int?>(
                              value: s.id,
                              child: Text(
                                s.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged:
                            creating
                                ? null
                                : (v) =>
                                    setDialogState(() => selectedSectorId = v),
                      ),
                    ],
                    if (sizes.isNotEmpty) ...[
                      const SizedBox(height: AsgSpacing.md),
                      DropdownButtonFormField<int?>(
                        value: selectedSizeId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Tamaño'),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Opcional'),
                          ),
                          ...sizes.map(
                            (s) => DropdownMenuItem<int?>(
                              value: s.id,
                              child: Text(
                                s.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged:
                            creating
                                ? null
                                : (v) =>
                                    setDialogState(() => selectedSizeId = v),
                      ),
                    ],
                    if (dialogError != null) ...[
                      const SizedBox(height: AsgSpacing.md),
                      Text(
                        dialogError!,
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
                      creating ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed:
                      creating
                          ? null
                          : () async {
                            final name = nameController.text.trim();
                            if (name.isEmpty) {
                              setDialogState(() {
                                dialogError = 'El nombre es obligatorio.';
                              });
                              return;
                            }
                            setDialogState(() {
                              creating = true;
                              dialogError = null;
                            });
                            try {
                              final id = await repo.createCompany(
                                name: name,
                                sectorId: selectedSectorId,
                                sizeId: selectedSizeId,
                              );
                              if (context.mounted) {
                                Navigator.of(context).pop(id);
                              }
                            } on ApiException catch (e) {
                              setDialogState(() {
                                creating = false;
                                dialogError = e.message;
                              });
                            }
                          },
                  child: Text(creating ? 'Creando...' : 'Crear'),
                ),
              ],
            );
          },
        );
      },
    );

    nameController.dispose();

    if (createdCompanyId != null) {
      await ref
          .read(companyContextProvider.notifier)
          .loadMemberships(preferredCompanyId: createdCompanyId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final companyState = ref.watch(companyContextProvider);
    final membership = companyState.selectedMembership;
    final detailAsync = ref.watch(selectedCompanyDetailProvider);
    final membersAsync = ref.watch(companyMembersProvider);

    return Scaffold(
      appBar: const AsgAppBar(),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(companyContextProvider.notifier).loadMemberships();
            ref.invalidate(selectedCompanyDetailProvider);
            ref.invalidate(companyMembersProvider);
          },
          child: ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              const Text(
                'Empresa',
                style: TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AsgSpacing.xs),
              const Text(
                'Consulta el contexto empresarial activo, tu rol e integrantes.',
                style: TextStyle(color: AsgColors.textMuted, fontSize: 14),
              ),
              const SizedBox(height: AsgSpacing.lg),
              if (companyState.loading)
                const AsgUiState(
                  type: AsgUiStateType.loading,
                  title: 'Cargando empresas...',
                )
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
              else ...[
                Card(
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    membership.companyName,
                                    style: const TextStyle(
                                      color: AsgColors.textPrimary,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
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
                                style: const TextStyle(color: AsgColors.error),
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
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _CompanyDetailRow(
                                  label: 'Estado',
                                  value: detail.active ? 'Activa' : 'Inactiva',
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
                                    : () => showCompanySelectorSheet(context),
                            icon: const Icon(Icons.swap_horiz_rounded),
                            label: const Text('Cambiar de empresa'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AsgSpacing.lg),
                Card(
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
                            fontWeight: FontWeight.w700,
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
                                title: 'No se pudieron cargar los integrantes',
                                message: err.toString(),
                                actionLabel: 'Reintentar',
                                onAction:
                                    () =>
                                        ref.invalidate(companyMembersProvider),
                              ),
                          data: (members) {
                            if (members.isEmpty) {
                              return const Text(
                                'No hay integrantes registrados.',
                                style: TextStyle(color: AsgColors.textMuted),
                              );
                            }
                            return Column(
                              children:
                                  members
                                      .map(
                                        (member) => ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          leading: CircleAvatar(
                                            backgroundColor:
                                                AsgColors.surfaceBlue,
                                            child: Text(
                                              member.displayName.isNotEmpty
                                                  ? member.displayName[0]
                                                      .toUpperCase()
                                                  : 'M',
                                              style: const TextStyle(
                                                color: AsgColors.brandPrimary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          title: Text(
                                            member.displayName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 14,
                                            ),
                                          ),
                                          subtitle: Text(
                                            '${member.role.label} · ${member.status == 'ACTIVE' ? 'Activo' : 'Inactivo'}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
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
                ),
              ],
            ],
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
