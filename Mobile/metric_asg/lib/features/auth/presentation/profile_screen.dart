import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/session/session_store.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../data/auth_repository.dart';
import '../models/auth_models.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _showEditProfileDialog(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final nameCtrl = TextEditingController(text: profile.name ?? '');
    final lastnameCtrl = TextEditingController(text: profile.lastname ?? '');
    final positionCtrl = TextEditingController(text: profile.position ?? '');
    final phoneCtrl = TextEditingController(text: profile.phone ?? '');
    String? errorMsg;
    var saving = false;

    final updated = await showDialog<UserProfile>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: const Text('Editar perfil'),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: nameCtrl,
                          enabled: !saving,
                          decoration: const InputDecoration(
                            labelText: 'Nombre *',
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        TextField(
                          controller: lastnameCtrl,
                          enabled: !saving,
                          decoration: const InputDecoration(
                            labelText: 'Apellidos *',
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        TextField(
                          controller: positionCtrl,
                          enabled: !saving,
                          decoration: const InputDecoration(labelText: 'Cargo'),
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        TextField(
                          controller: phoneCtrl,
                          enabled: !saving,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Teléfono',
                          ),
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
                          saving ? null : () => Navigator.of(context).pop(),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed:
                          saving
                              ? null
                              : () async {
                                if (nameCtrl.text.trim().length < 2 ||
                                    lastnameCtrl.text.trim().length < 2) {
                                  setDialogState(() {
                                    errorMsg =
                                        'Nombre y apellidos son obligatorios.';
                                  });
                                  return;
                                }
                                setDialogState(() {
                                  saving = true;
                                  errorMsg = null;
                                });
                                try {
                                  final res = await ref
                                      .read(authRepositoryProvider)
                                      .updateProfile(
                                        name: nameCtrl.text,
                                        lastname: lastnameCtrl.text,
                                        position:
                                            positionCtrl.text.trim().isEmpty
                                                ? null
                                                : positionCtrl.text,
                                        phone:
                                            phoneCtrl.text.trim().isEmpty
                                                ? null
                                                : phoneCtrl.text,
                                      );
                                  if (context.mounted) {
                                    Navigator.of(context).pop(res);
                                  }
                                } on ApiException catch (e) {
                                  setDialogState(() {
                                    saving = false;
                                    errorMsg = e.message;
                                  });
                                }
                              },
                      child: Text(saving ? 'Guardando...' : 'Guardar'),
                    ),
                  ],
                ),
          ),
    );

    nameCtrl.dispose();
    lastnameCtrl.dispose();
    positionCtrl.dispose();
    phoneCtrl.dispose();

    if (updated != null) {
      await ref
          .read(authStateProvider.notifier)
          .updateUserSummary(
            StoredUserSummary(
              id: updated.id,
              name: updated.name ?? updated.email,
              email: updated.email,
              role: updated.role,
              profilePhoto: updated.profilePhoto,
            ),
          );
      ref.invalidate(userProfileProvider);
    }
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final companyState = ref.read(companyContextProvider);
    if (companyState.lockedByEvaluation) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sal de la evaluación activa antes de cerrar sesión.'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Cerrar sesión'),
            content: const Text(
              'Se cerrará tu sesión actual y se limpiarán los datos locales.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Cerrar sesión'),
              ),
            ],
          ),
    );

    if (confirmed == true) {
      await ref.read(authStateProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authStateProvider);
    final companyState = ref.watch(companyContextProvider);
    final profileAsync = ref.watch(userProfileProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Mi perfil')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(userProfileProvider.future),
          child: ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              profileAsync.when(
                loading:
                    () => _ProfileHeaderCard(
                      name: authState.user?.name ?? 'Usuario',
                      email: authState.user?.email ?? '',
                      roleLabel: companyState.selectedRole?.label,
                      companyName: companyState.selectedMembership?.companyName,
                    ),
                error:
                    (error, _) => Column(
                      children: [
                        _ProfileHeaderCard(
                          name: authState.user?.name ?? 'Usuario',
                          email: authState.user?.email ?? '',
                          roleLabel: companyState.selectedRole?.label,
                          companyName:
                              companyState.selectedMembership?.companyName,
                        ),
                        const SizedBox(height: AsgSpacing.md),
                        AsgUiState(
                          type: AsgUiStateType.error,
                          title: 'No pudimos actualizar tu perfil',
                          message: error.toString(),
                          actionLabel: 'Reintentar',
                          onAction: () => ref.invalidate(userProfileProvider),
                        ),
                      ],
                    ),
                data:
                    (profile) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ProfileHeaderCard(
                          name: profile.fullName,
                          email: profile.email,
                          roleLabel: companyState.selectedRole?.label,
                          companyName:
                              companyState.selectedMembership?.companyName,
                        ),
                        const SizedBox(height: AsgSpacing.md),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(AsgSpacing.lg),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Información de cuenta',
                                  style: TextStyle(
                                    color: AsgColors.brandPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: AsgSpacing.md),
                                _InfoRow(label: 'Correo', value: profile.email),
                                if (profile.position != null &&
                                    profile.position!.isNotEmpty)
                                  _InfoRow(
                                    label: 'Cargo',
                                    value: profile.position!,
                                  ),
                                if (profile.phone != null &&
                                    profile.phone!.isNotEmpty)
                                  _InfoRow(
                                    label: 'Teléfono',
                                    value: profile.phone!,
                                  ),
                                _InfoRow(
                                  label: 'Estado de cuenta',
                                  value: profile.active ? 'Activa' : 'Inactiva',
                                ),
                                const SizedBox(height: AsgSpacing.md),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed:
                                        () => _showEditProfileDialog(
                                          context,
                                          ref,
                                          profile,
                                        ),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Editar perfil'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
              ),
              const SizedBox(height: AsgSpacing.xl),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AsgColors.error,
                  side: const BorderSide(color: AsgColors.error),
                ),
                onPressed: () => _confirmLogout(context, ref),
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Cerrar sesión'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileHeaderCard extends StatelessWidget {
  const _ProfileHeaderCard({
    required this.name,
    required this.email,
    this.companyName,
    this.roleLabel,
  });

  final String name;
  final String email;
  final String? companyName;
  final String? roleLabel;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Row(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: AsgColors.brandPrimary,
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : 'U',
                style: const TextStyle(
                  color: AsgColors.textInverse,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: AsgSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      color: AsgColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (email.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      email,
                      style: const TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  if (companyName != null && roleLabel != null) ...[
                    const SizedBox(height: AsgSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AsgSpacing.sm,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AsgColors.surfaceBlue,
                        borderRadius: BorderRadius.circular(AsgRadii.sm),
                      ),
                      child: Text(
                        '$companyName · $roleLabel',
                        style: const TextStyle(
                          color: AsgColors.brandPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: const TextStyle(
                color: AsgColors.textMuted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: AsgColors.textPrimary,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
