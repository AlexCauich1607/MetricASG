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

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _photoBusy = false;
  bool _logoutBusy = false;

  AsgModalOperationScope _captureScope(ProviderContainer container) {
    final auth = container.read(authStateProvider);
    return AsgModalOperationScope(
      isAuthenticated: auth.isAuthenticated,
      userId: auth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );
  }

  bool _matchesScope(
    ProviderContainer container,
    AsgModalOperationScope scope,
  ) {
    final auth = container.read(authStateProvider);
    return scope.matchesSession(
      isAuthenticated: auth.isAuthenticated,
      userId: auth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );
  }

  Future<void> _reconcileProfile(
    ProviderContainer container,
    AsgModalOperationScope scope,
    UserProfile updated,
  ) async {
    try {
      if (!_matchesScope(container, scope) || updated.id != scope.userId) {
        return;
      }
      await container
          .read(authStateProvider.notifier)
          .updateUserSummary(
            StoredUserSummary(
              id: updated.id,
              name: updated.name ?? updated.email,
              email: updated.email,
              role: updated.role,
              profilePhoto: updated.profilePhoto,
            ),
            expectedUserId: scope.userId,
            expectedAuthGeneration: scope.authGeneration,
          );
      if (!_matchesScope(container, scope) || updated.id != scope.userId) {
        return;
      }
      container.invalidate(userProfileProvider);
    } on StateError {
      // Contenedor liberado antes de completar la reconciliación.
    }
  }

  Future<void> _showEditPersonalDialog(UserProfile profile) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container);
    final updated = await showAppFormDialog<UserProfile>(
      context: context,
      builder: (_) => _EditPersonalInfoDialog(profile: profile),
    );
    if (updated != null) {
      await _reconcileProfile(container, scope, updated);
    }
  }

  Future<void> _showEditContactDialog(UserProfile profile) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container);
    final updated = await showAppFormDialog<UserProfile>(
      context: context,
      builder: (_) => _EditContactInfoDialog(profile: profile),
    );
    if (updated != null) {
      await _reconcileProfile(container, scope, updated);
    }
  }

  Future<void> _showChangePasswordDialog() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container);
    final changed = await showAppFormDialog<bool>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );
    if (changed == true && mounted && _matchesScope(container, scope)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Contraseña actualizada correctamente.')),
      );
    }
  }

  Future<void> _updatePhoto() async {
    if (_photoBusy) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container);

    setState(() => _photoBusy = true);
    try {
      final file = await container
          .read(imagePickerGatewayProvider)
          .pickImage(
            source: ImageSource.gallery,
            imageQuality: 80,
            maxWidth: 512,
            maxHeight: 512,
          );
      if (file == null || !_matchesScope(container, scope)) return;

      final bytes = await file.readAsBytes();
      if (!_matchesScope(container, scope)) return;

      final lower = file.name.toLowerCase();
      final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
      final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';

      final updated = await container
          .read(authRepositoryProvider)
          .updateProfile(profilePhoto: dataUri);
      await _reconcileProfile(container, scope, updated);
    } on ApiException catch (e) {
      if (mounted && _matchesScope(container, scope)) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) {
        setState(() => _photoBusy = false);
      }
    }
  }

  Future<void> _removePhoto() async {
    if (_photoBusy) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container);

    setState(() => _photoBusy = true);
    try {
      final updated = await container
          .read(authRepositoryProvider)
          .updateProfile(profilePhoto: '');
      await _reconcileProfile(container, scope, updated);
    } on ApiException catch (e) {
      if (mounted && _matchesScope(container, scope)) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) {
        setState(() => _photoBusy = false);
      }
    }
  }

  Future<void> _confirmLogout() async {
    if (_logoutBusy) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container);
    final companyState = container.read(companyContextProvider);
    if (companyState.lockedByEvaluation) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sal de la evaluación activa antes de cerrar sesión.'),
        ),
      );
      return;
    }

    _logoutBusy = true;
    try {
      final confirmed = await showAppConfirmDialog(
        context,
        title: 'Cerrar sesión',
        message:
            'Se cerrará tu sesión actual y se limpiarán los datos locales.',
        confirmLabel: 'Cerrar sesión',
        cancelLabel: 'Cancelar',
        icon: Icons.logout_rounded,
        destructive: true,
      );

      if (!confirmed || !mounted || !_matchesScope(container, scope)) {
        return;
      }
      if (container.read(companyContextProvider).lockedByEvaluation) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Sal de la evaluación activa antes de cerrar sesión.',
            ),
          ),
        );
        return;
      }
      await container.read(authStateProvider.notifier).logout();
    } finally {
      _logoutBusy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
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
                const AsgPageHeader(
                  eyebrow: 'Preferencias de la cuenta',
                  title: 'Mi cuenta',
                  subtitle: 'Gestiona tu información personal y seguridad.',
                ),
                const SizedBox(height: AsgSpacing.lg),
                profileAsync.when(
                  loading:
                      () => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _ProfileIdentityCard(
                            name: authState.user?.name ?? 'Usuario',
                            email: authState.user?.email ?? '',
                            photoData: authState.user?.profilePhoto,
                            roleLabel: companyState.selectedRole?.label,
                            companyName:
                                companyState.selectedMembership?.companyName,
                          ),
                          const SizedBox(height: AsgSpacing.md),
                          const AsgSkeletonList(itemCount: 2),
                        ],
                      ),
                  error:
                      (error, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _ProfileIdentityCard(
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
                  data: (profile) {
                    final hasPhoto =
                        profile.profilePhoto != null &&
                        profile.profilePhoto!.isNotEmpty;
                    final positionText = profile.position?.trim() ?? '';
                    final phoneText = profile.phone?.trim() ?? '';
                    final personalSummary =
                        positionText.isNotEmpty
                            ? '${profile.fullName} · $positionText'
                            : profile.fullName;
                    final contactPhoneText =
                        phoneText.isNotEmpty
                            ? phoneText
                            : 'Sin teléfono registrado';

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ProfileIdentityCard(
                          name: profile.fullName,
                          email: profile.email,
                          position:
                              positionText.isNotEmpty ? positionText : null,
                          photoData: profile.profilePhoto,
                          roleLabel: companyState.selectedRole?.label,
                          companyName:
                              companyState.selectedMembership?.companyName,
                          photoBusy: _photoBusy,
                          onEditPhoto: _updatePhoto,
                          onRemovePhoto: hasPhoto ? _removePhoto : null,
                        ),
                        const SizedBox(height: AsgSpacing.lg),
                        const AsgSectionHeader(
                          title: 'Preferencias de la cuenta',
                        ),
                        const SizedBox(height: AsgSpacing.sm),
                        Card(
                          child: Column(
                            children: [
                              _AccountPreferenceRow(
                                icon: Icons.person_outline_rounded,
                                title: 'Información personal',
                                subtitle: personalSummary,
                                actionLabel: 'Editar',
                                onTap: () => _showEditPersonalDialog(profile),
                              ),
                              const Divider(
                                height: 1,
                                color: AsgColors.borderSubtle,
                              ),
                              _AccountPreferenceRow(
                                icon: Icons.email_outlined,
                                title: 'Información de contacto',
                                subtitle: '${profile.email}\n$contactPhoneText',
                                actionLabel: 'Editar',
                                onTap: () => _showEditContactDialog(profile),
                              ),
                              const Divider(
                                height: 1,
                                color: AsgColors.borderSubtle,
                              ),
                              _AccountPreferenceRow(
                                icon: Icons.shield_outlined,
                                title: 'Seguridad de la cuenta',
                                subtitle: 'Contraseña de acceso',
                                actionLabel: 'Cambiar',
                                onTap: _showChangePasswordDialog,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AsgSpacing.md),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AsgSpacing.lg,
                              vertical: AsgSpacing.md,
                            ),
                            child: Row(
                              children: [
                                const AsgIconTile(
                                  icon: Icons.verified_user_outlined,
                                  containerSize: 40,
                                  iconSize: 20,
                                ),
                                const SizedBox(width: AsgSpacing.md),
                                const Expanded(
                                  child: Text(
                                    'Estado de cuenta',
                                    style: TextStyle(
                                      color: AsgColors.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AsgSpacing.md,
                                    vertical: AsgSpacing.xs,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        profile.active
                                            ? AsgColors.successSurface
                                            : AsgColors.warningSurface,
                                    borderRadius: BorderRadius.circular(
                                      AsgRadii.pill,
                                    ),
                                  ),
                                  child: Text(
                                    profile.active ? 'Activa' : 'Inactiva',
                                    style: TextStyle(
                                      color:
                                          profile.active
                                              ? AsgColors.success
                                              : AsgColors.warning,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AsgSpacing.xl),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AsgColors.error,
                    side: const BorderSide(color: AsgColors.error),
                  ),
                  onPressed: _confirmLogout,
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
    return AppBar(title: const Text('Configuración de cuenta'));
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

class _ProfileIdentityCard extends StatelessWidget {
  const _ProfileIdentityCard({
    required this.name,
    required this.email,
    this.position,
    this.photoData,
    this.companyName,
    this.roleLabel,
    this.photoBusy = false,
    this.onEditPhoto,
    this.onRemovePhoto,
  });

  final String name;
  final String email;
  final String? position;
  final String? photoData;
  final String? companyName;
  final String? roleLabel;
  final bool photoBusy;
  final VoidCallback? onEditPhoto;
  final VoidCallback? onRemovePhoto;

  @override
  Widget build(BuildContext context) {
    final photoBytes = _decodeProfilePhoto(photoData);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 32,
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
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (position != null && position!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          position!,
                          style: const TextStyle(
                            color: AsgColors.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ] else if (email.isNotEmpty) ...[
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
            if (onEditPhoto != null || onRemovePhoto != null) ...[
              const SizedBox(height: AsgSpacing.md),
              const Divider(height: 1, color: AsgColors.borderSubtle),
              const SizedBox(height: AsgSpacing.sm),
              Wrap(
                spacing: AsgSpacing.sm,
                runSpacing: AsgSpacing.xs,
                children: [
                  if (onEditPhoto != null)
                    TextButton.icon(
                      onPressed: photoBusy ? null : onEditPhoto,
                      icon:
                          photoBusy
                              ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                              : const Icon(
                                Icons.photo_camera_outlined,
                                size: 18,
                              ),
                      label: const Text('Editar fotografía'),
                    ),
                  if (onRemovePhoto != null)
                    TextButton.icon(
                      onPressed: photoBusy ? null : onRemovePhoto,
                      style: TextButton.styleFrom(
                        foregroundColor: AsgColors.error,
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Quitar foto'),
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

class _AccountPreferenceRow extends StatelessWidget {
  const _AccountPreferenceRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AsgIconTile(icon: icon, containerSize: 42, iconSize: 20),
            const SizedBox(width: AsgSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AsgColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AsgSpacing.sm),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  actionLabel,
                  style: const TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AsgColors.brandPrimary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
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
            expectedUserId: scope.userId,
            expectedAuthGeneration: scope.authGeneration,
          ),
    );
    container.invalidate(userProfileProvider);
  } on StateError {
    // Contenedor liberado externamente; omitir reconciliación.
  }
}

class _EditPersonalInfoDialog extends ConsumerStatefulWidget {
  const _EditPersonalInfoDialog({required this.profile});

  final UserProfile profile;

  @override
  ConsumerState<_EditPersonalInfoDialog> createState() =>
      _EditPersonalInfoDialogState();
}

class _EditPersonalInfoDialogState
    extends ConsumerState<_EditPersonalInfoDialog>
    with AsgModalRouteLifecycleMixin<_EditPersonalInfoDialog, UserProfile> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _lastnameCtrl;
  late final TextEditingController _positionCtrl;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.profile.name ?? '');
    _lastnameCtrl = TextEditingController(text: widget.profile.lastname ?? '');
    _positionCtrl = TextEditingController(text: widget.profile.position ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _lastnameCtrl.dispose();
    _positionCtrl.dispose();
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

    final trimmedPosition = _positionCtrl.text.trim();
    final hadPosition = (widget.profile.position ?? '').trim().isNotEmpty;
    final clearPosition = trimmedPosition.isEmpty && hadPosition;

    try {
      final res = await ref
          .read(authRepositoryProvider)
          .updateProfile(
            name: _nameCtrl.text,
            lastname: _lastnameCtrl.text,
            position: trimmedPosition.isNotEmpty ? trimmedPosition : null,
            clearPosition: clearPosition,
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
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final submitLabel =
        isModalSubmitting
            ? 'Guardando...'
            : (isModalDeferredCompletion ? 'Guardado' : 'Guardar cambios');

    final nameField = AsgTextField(
      label: 'Nombre',
      labelIcon: Icons.person_outline_rounded,
      requiredField: true,
      controller: _nameCtrl,
      enabled: !locked,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
    );

    final lastnameField = AsgTextField(
      label: 'Apellidos',
      labelIcon: Icons.person_outline_rounded,
      requiredField: true,
      controller: _lastnameCtrl,
      enabled: !locked,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
    );

    return AppFormDialog(
      title: 'Información personal',
      subtitle: 'Actualiza la información de tu cuenta.',
      icon: Icons.person_outline_rounded,
      busy: shouldBlockModalDismissal,
      errorMessage: _errorMsg,
      content: LayoutBuilder(
        builder: (context, constraints) {
          final twoColumns = constraints.maxWidth >= 420 && textScale <= 1.5;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (twoColumns)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: nameField),
                    const SizedBox(width: AsgSpacing.md),
                    Expanded(child: lastnameField),
                  ],
                )
              else ...[
                nameField,
                const SizedBox(height: AsgSpacing.md),
                lastnameField,
              ],
              const SizedBox(height: AsgSpacing.md),
              AsgTextField(
                label: 'Puesto',
                labelIcon: Icons.work_outline_rounded,
                controller: _positionCtrl,
                enabled: !locked,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
          );
        },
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

class _EditContactInfoDialog extends ConsumerStatefulWidget {
  const _EditContactInfoDialog({required this.profile});

  final UserProfile profile;

  @override
  ConsumerState<_EditContactInfoDialog> createState() =>
      _EditContactInfoDialogState();
}

class _EditContactInfoDialogState extends ConsumerState<_EditContactInfoDialog>
    with AsgModalRouteLifecycleMixin<_EditContactInfoDialog, UserProfile> {
  late final TextEditingController _phoneCtrl;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _phoneCtrl = TextEditingController(text: widget.profile.phone ?? '');
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!canStartModalWrite) return;
    final trimmedPhone = _phoneCtrl.text.trim();
    if (trimmedPhone.isNotEmpty &&
        !RegExp(r'^\+?[0-9\s\-()]{10,15}$').hasMatch(trimmedPhone)) {
      setState(() {
        _errorMsg = 'Ingresa un teléfono válido (10 a 15 dígitos).';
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

    final hadPhone = (widget.profile.phone ?? '').trim().isNotEmpty;
    final clearPhone = trimmedPhone.isEmpty && hadPhone;

    try {
      final res = await ref
          .read(authRepositoryProvider)
          .updateProfile(
            phone: trimmedPhone.isNotEmpty ? trimmedPhone : null,
            clearPhone: clearPhone,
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
        _errorMsg = 'No pudimos actualizar tu contacto. Intenta nuevamente.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = isModalInteractionLocked;
    final submitLabel =
        isModalSubmitting
            ? 'Guardando...'
            : (isModalDeferredCompletion ? 'Guardado' : 'Guardar cambios');

    return AppFormDialog(
      title: 'Información de contacto',
      subtitle: 'Gestiona tus datos de contacto.',
      icon: Icons.contact_mail_outlined,
      busy: shouldBlockModalDismissal,
      errorMessage: _errorMsg,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AsgTextField(
            label: 'Correo electrónico',
            labelIcon: Icons.email_outlined,
            initialValue: widget.profile.email,
            readOnly: true,
            enabled: false,
            helperText: 'El correo electrónico registrado es de solo lectura.',
          ),
          const SizedBox(height: AsgSpacing.md),
          AsgTextField(
            label: 'Teléfono',
            labelIcon: Icons.phone_outlined,
            controller: _phoneCtrl,
            enabled: !locked,
            keyboardType: TextInputType.phone,
            hintText: '+529991112233',
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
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
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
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
    final nextCodePoints = next.runes.length;
    if (nextCodePoints < 8 ||
        nextCodePoints > 72 ||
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
            : (isModalDeferredCompletion
                ? 'Actualizada'
                : 'Cambiar contraseña');

    return AppFormDialog(
      title: 'Seguridad de la cuenta',
      subtitle: 'Actualiza la contraseña de acceso.',
      icon: Icons.shield_outlined,
      busy: shouldBlockModalDismissal,
      errorMessage: _error,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AsgTextField(
            label: 'Contraseña actual',
            labelIcon: Icons.lock_outline_rounded,
            requiredField: true,
            controller: _currentCtrl,
            enabled: !locked,
            obscureText: _obscureCurrent,
            textInputAction: TextInputAction.next,
            suffixIcon: IconButton(
              tooltip:
                  _obscureCurrent ? 'Mostrar contraseña' : 'Ocultar contraseña',
              onPressed:
                  locked
                      ? null
                      : () =>
                          setState(() => _obscureCurrent = !_obscureCurrent),
              icon: Icon(
                _obscureCurrent
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
          const SizedBox(height: AsgSpacing.md),
          AsgTextField(
            label: 'Nueva contraseña',
            labelIcon: Icons.lock_reset_rounded,
            requiredField: true,
            controller: _newCtrl,
            enabled: !locked,
            obscureText: _obscureNew,
            textInputAction: TextInputAction.next,
            suffixIcon: IconButton(
              tooltip:
                  _obscureNew ? 'Mostrar contraseña' : 'Ocultar contraseña',
              onPressed:
                  locked
                      ? null
                      : () => setState(() => _obscureNew = !_obscureNew),
              icon: Icon(
                _obscureNew
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
          const SizedBox(height: AsgSpacing.md),
          AsgTextField(
            label: 'Confirmar contraseña',
            labelIcon: Icons.lock_outline_rounded,
            requiredField: true,
            controller: _confirmCtrl,
            enabled: !locked,
            obscureText: _obscureConfirm,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            suffixIcon: IconButton(
              tooltip:
                  _obscureConfirm ? 'Mostrar contraseña' : 'Ocultar contraseña',
              onPressed:
                  locked
                      ? null
                      : () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
              icon: Icon(
                _obscureConfirm
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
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
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Requisitos de la contraseña:',
                  style: TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: AsgSpacing.xs),
                Text(
                  '• Entre 8 y 72 caracteres\n'
                  '• Al menos una mayúscula y una minúscula\n'
                  '• Al menos un número y un símbolo',
                  style: TextStyle(
                    color: AsgColors.textSecondary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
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
