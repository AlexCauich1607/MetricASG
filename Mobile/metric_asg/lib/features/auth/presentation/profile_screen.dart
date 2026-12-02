import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/session/session_store.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../../evidence/data/camera_capture_service.dart';
import '../data/auth_repository.dart';
import '../models/auth_models.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _showEditProfileDialog(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final authNotifier = container.read(authStateProvider.notifier);
    final initialAuth = container.read(authStateProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );
    final updated = await showAppFormDialog<UserProfile>(
      context: context,
      builder: (_) => _EditProfileDialog(profile: profile),
    );

    if (updated != null) {
      try {
        final currentAuth = container.read(authStateProvider);
        final currentAuthGen = container.read(apiClientProvider).authGeneration;
        if (scope.matchesSession(
              isAuthenticated: currentAuth.isAuthenticated,
              userId: currentAuth.user?.id,
              authGeneration: currentAuthGen,
            ) &&
            updated.id == scope.userId) {
          await authNotifier.updateUserSummary(
            StoredUserSummary(
              id: updated.id,
              name: updated.name ?? updated.email,
              email: updated.email,
              role: updated.role,
              profilePhoto: updated.profilePhoto,
            ),
          );
          container.invalidate(userProfileProvider);
        }
      } on StateError {
        // Contenedor liberado antes de completar la reconciliación.
      }
    }
  }

  Future<void> _showChangePasswordDialog(BuildContext context) async {
    final changed = await showAppFormDialog<bool>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );
    if (changed == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Contraseña actualizada correctamente.')),
      );
    }
  }

  Future<void> _updatePhoto(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final file = await ref
        .read(imagePickerGatewayProvider)
        .pickImage(
          source: ImageSource.gallery,
          imageQuality: 80,
          maxWidth: 512,
          maxHeight: 512,
        );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final lower = file.name.toLowerCase();
    final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
    final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';

    try {
      final updated = await ref
          .read(authRepositoryProvider)
          .updateProfile(
            name: profile.name ?? '',
            lastname: profile.lastname ?? '',
            profilePhoto: dataUri,
          );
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
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _removePhoto(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    try {
      final updated = await ref
          .read(authRepositoryProvider)
          .updateProfile(
            name: profile.name ?? '',
            lastname: profile.lastname ?? '',
            profilePhoto: '',
          );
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
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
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

    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Cerrar sesión',
      message: 'Se cerrará tu sesión actual y se limpiarán los datos locales.',
      confirmLabel: 'Cerrar sesión',
      cancelLabel: 'Cancelar',
      icon: Icons.logout_rounded,
      destructive: true,
    );

    if (confirmed) {
      await ref.read(authStateProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authStateProvider);
    final companyState = ref.watch(companyContextProvider);
    final profileAsync = ref.watch(userProfileProvider);

    return Scaffold(
      appBar: const AsgAppBarTitle(),
      body: AsgPageCanvas(
        maxWidth: 760,
        child: SafeArea(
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
                        photoData: authState.user?.profilePhoto,
                        roleLabel: companyState.selectedRole?.label,
                        companyName:
                            companyState.selectedMembership?.companyName,
                      ),
                  error:
                      (error, _) => Column(
                        children: [
                          _ProfileHeaderCard(
                            name: authState.user?.name ?? 'Usuario',
                            email: authState.user?.email ?? '',
                            photoData: authState.user?.profilePhoto,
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
                            photoData: profile.profilePhoto,
                            roleLabel: companyState.selectedRole?.label,
                            companyName:
                                companyState.selectedMembership?.companyName,
                          ),
                          const SizedBox(height: AsgSpacing.sm),
                          Wrap(
                            spacing: AsgSpacing.sm,
                            runSpacing: AsgSpacing.xs,
                            children: [
                              TextButton.icon(
                                onPressed:
                                    () => _updatePhoto(context, ref, profile),
                                icon: const Icon(
                                  Icons.photo_camera_outlined,
                                  size: 18,
                                ),
                                label: const Text('Cambiar foto'),
                              ),
                              if (profile.profilePhoto != null &&
                                  profile.profilePhoto!.isNotEmpty)
                                TextButton.icon(
                                  onPressed:
                                      () => _removePhoto(context, ref, profile),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Quitar foto'),
                                ),
                            ],
                          ),
                          const SizedBox(height: AsgSpacing.md),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(AsgSpacing.lg),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Información personal y contacto',
                                    style: TextStyle(
                                      color: AsgColors.brandPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: AsgSpacing.md),
                                  _InfoRow(
                                    label: 'Nombre',
                                    value: profile.fullName,
                                  ),
                                  _InfoRow(
                                    label: 'Correo',
                                    value: profile.email,
                                  ),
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
                                    value:
                                        profile.active ? 'Activa' : 'Inactiva',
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
                          const SizedBox(height: AsgSpacing.md),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(AsgSpacing.lg),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const Text(
                                    'Seguridad de la cuenta',
                                    style: TextStyle(
                                      color: AsgColors.brandPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: AsgSpacing.xs),
                                  const Text(
                                    'Actualiza periódicamente tu contraseña para proteger tu organización.',
                                    style: TextStyle(
                                      color: AsgColors.textMuted,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: AsgSpacing.md),
                                  OutlinedButton.icon(
                                    onPressed:
                                        () =>
                                            _showChangePasswordDialog(context),
                                    icon: const Icon(Icons.lock_reset_rounded),
                                    label: const Text('Cambiar contraseña'),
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
      ),
    );
  }
}

class AsgAppBarTitle extends StatelessWidget implements PreferredSizeWidget {
  const AsgAppBarTitle({super.key});

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(title: const Text('Mi perfil'));
  }
}

Uint8List? _decodeProfilePhoto(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final comma = raw.indexOf(',');
    final payload = comma >= 0 ? raw.substring(comma + 1) : raw;
    return base64Decode(payload);
  } catch (_) {
    return null;
  }
}

class _ProfileHeaderCard extends StatelessWidget {
  const _ProfileHeaderCard({
    required this.name,
    required this.email,
    this.photoData,
    this.companyName,
    this.roleLabel,
  });

  final String name;
  final String email;
  final String? photoData;
  final String? companyName;
  final String? roleLabel;

  @override
  Widget build(BuildContext context) {
    final photoBytes = _decodeProfilePhoto(photoData);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Row(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: AsgColors.brandPrimary,
              backgroundImage:
                  photoBytes != null ? MemoryImage(photoBytes) : null,
              child:
                  photoBytes == null
                      ? Text(
                        name.isNotEmpty ? name[0].toUpperCase() : 'U',
                        style: const TextStyle(
                          color: AsgColors.textInverse,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                      : null,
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
                          fontWeight: FontWeight.w700,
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

class _EditProfileDialog extends ConsumerStatefulWidget {
  const _EditProfileDialog({required this.profile});

  final UserProfile profile;

  @override
  ConsumerState<_EditProfileDialog> createState() => _EditProfileDialogState();
}

void _reconcileProfileAfterRouteRemoval(
  ProviderContainer container,
  AsgModalOperationScope scope,
  UserProfile updated,
) {
  try {
    final currentAuth = container.read(authStateProvider);
    final currentAuthGen = container.read(apiClientProvider).authGeneration;
    if (!scope.matchesSession(
          isAuthenticated: currentAuth.isAuthenticated,
          userId: currentAuth.user?.id,
          authGeneration: currentAuthGen,
        ) ||
        updated.id != scope.userId) {
      return;
    }
    unawaited(
      container
          .read(authStateProvider.notifier)
          .updateUserSummary(
            StoredUserSummary(
              id: updated.id,
              name: updated.name ?? updated.email,
              email: updated.email,
              role: updated.role,
              profilePhoto: updated.profilePhoto,
            ),
          ),
    );
    container.invalidate(userProfileProvider);
  } on StateError {
    // Contenedor liberado externamente; omitir reconciliación.
  }
}

class _EditProfileDialogState extends ConsumerState<_EditProfileDialog>
    with AsgModalRouteLifecycleMixin<_EditProfileDialog, UserProfile> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _lastnameCtrl;
  late final TextEditingController _positionCtrl;
  late final TextEditingController _phoneCtrl;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.profile.name ?? '');
    _lastnameCtrl = TextEditingController(text: widget.profile.lastname ?? '');
    _positionCtrl = TextEditingController(text: widget.profile.position ?? '');
    _phoneCtrl = TextEditingController(text: widget.profile.phone ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _lastnameCtrl.dispose();
    _positionCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!canStartModalWrite) return;
    if (_nameCtrl.text.trim().length < 2 ||
        _lastnameCtrl.text.trim().length < 2) {
      setState(() {
        _errorMsg = 'Nombre y apellidos son obligatorios.';
      });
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
    setState(() {
      _errorMsg = null;
    });

    try {
      final res = await ref
          .read(authRepositoryProvider)
          .updateProfile(
            name: _nameCtrl.text,
            lastname: _lastnameCtrl.text,
            position:
                _positionCtrl.text.trim().isEmpty ? null : _positionCtrl.text,
            phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text,
          );
      final status = completeOwnedModalRoute(
        res,
        onRouteUnavailable:
            (updated) =>
                _reconcileProfileAfterRouteRemoval(container, scope, updated),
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
        _errorMsg = 'No pudimos actualizar tu perfil. Intenta nuevamente.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = isModalInteractionLocked;
    final submitLabel =
        isModalSubmitting
            ? 'Guardando...'
            : (isModalDeferredCompletion ? 'Guardado' : 'Guardar');

    return AppFormDialog(
      title: 'Editar perfil',
      icon: Icons.person_outline_rounded,
      busy: shouldBlockModalDismissal,
      errorMessage: _errorMsg,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            enabled: !locked,
            decoration: const InputDecoration(labelText: 'Nombre *'),
          ),
          const SizedBox(height: AsgSpacing.sm),
          TextField(
            controller: _lastnameCtrl,
            enabled: !locked,
            decoration: const InputDecoration(labelText: 'Apellidos *'),
          ),
          const SizedBox(height: AsgSpacing.sm),
          TextField(
            controller: _positionCtrl,
            enabled: !locked,
            decoration: const InputDecoration(labelText: 'Cargo'),
          ),
          const SizedBox(height: AsgSpacing.sm),
          TextField(
            controller: _phoneCtrl,
            enabled: !locked,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Teléfono'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: locked ? null : () => cancelOwnedModalRoute(),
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

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog>
    with AsgModalRouteLifecycleMixin<_ChangePasswordDialog, bool> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!canStartModalWrite) return;
    final current = _currentCtrl.text;
    final next = _newCtrl.text;
    if (current.isEmpty) {
      setState(() => _error = 'Ingresa tu contraseña actual.');
      return;
    }
    if (next.length < 8 ||
        next.length > 72 ||
        !RegExp(r'[A-Z]').hasMatch(next) ||
        !RegExp(r'[a-z]').hasMatch(next) ||
        !RegExp(r'[0-9]').hasMatch(next) ||
        !RegExp(r'[^A-Za-z0-9]').hasMatch(next)) {
      setState(
        () =>
            _error =
                'La nueva contraseña debe tener 8-72 caracteres con mayúscula, minúscula, número y símbolo.',
      );
      return;
    }
    if (next != _confirmCtrl.text) {
      setState(() => _error = 'Las contraseñas nuevas no coinciden.');
      return;
    }

    if (!beginModalWrite()) return;
    setState(() {
      _error = null;
    });

    try {
      await ref
          .read(authRepositoryProvider)
          .changePassword(currentPassword: current, newPassword: next);
      final status = completeOwnedModalRoute(true);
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
        _error = 'No fue posible actualizar la contraseña.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = isModalInteractionLocked;
    final submitLabel =
        isModalSubmitting
            ? 'Actualizando...'
            : (isModalDeferredCompletion ? 'Actualizada' : 'Actualizar');

    return AppFormDialog(
      title: 'Cambiar contraseña',
      icon: Icons.lock_outline_rounded,
      busy: shouldBlockModalDismissal,
      errorMessage: _error,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _currentCtrl,
            enabled: !locked,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Contraseña actual *'),
          ),
          const SizedBox(height: AsgSpacing.sm),
          TextField(
            controller: _newCtrl,
            enabled: !locked,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Nueva contraseña *'),
          ),
          const SizedBox(height: AsgSpacing.sm),
          TextField(
            controller: _confirmCtrl,
            enabled: !locked,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Confirmar contraseña *',
            ),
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
