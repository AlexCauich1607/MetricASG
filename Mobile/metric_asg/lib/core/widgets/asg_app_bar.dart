import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/asg_tokens.dart';
import '../../features/notifications/data/notifications_provider.dart';
import '../session/auth_state.dart';
import '../session/company_context.dart';
import 'company_selector_sheet.dart';

/// Encabezado institucional adaptable de MetricASG Mobile.
///
/// Presenta superficie blanca `#FFFFFF`, separación inferior sutil, logotipo
/// institucional original, selector empresarial adaptativo según ancho efectivo
/// y escala tipográfica, acceso a notificaciones con lectura de contador real
/// y acceso al perfil institucional del usuario.
class AsgAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const AsgAppBar({super.key, this.title});

  final String? title;

  @override
  Size get preferredSize =>
      const Size.fromHeight(AsgBreakpoints.headerBaseHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final companyState = ref.watch(companyContextProvider);
    final unreadCount =
        ref.watch(unreadNotificationsCountProvider).valueOrNull ?? 0;
    final authState = ref.watch(authStateProvider);
    final membership = companyState.selectedMembership;

    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return Material(
      color: AsgColors.surfaceDefault,
      surfaceTintColor: Colors.transparent,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: AsgColors.surfaceDefault,
          border: Border(bottom: BorderSide(color: AsgColors.divider)),
        ),
        child: SafeArea(
          bottom: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AsgBreakpoints.headerBaseHeight,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final availableWidth =
                    constraints.hasBoundedWidth
                        ? constraints.maxWidth
                        : MediaQuery.sizeOf(context).width;
                final screenSize = AsgBreakpoints.classify(availableWidth);
                final horizontalPadding =
                    screenSize == AsgScreenSize.compact
                        ? AsgSpacing.md
                        : AsgSpacing.lg;

                // Reserva espacio real para logotipo, separaciones y botones de 48 dp.
                const logoSlotWidth = 24.0;
                const actionButtonsWidth =
                    AsgShadows.minTouchTarget * 2 + AsgSpacing.xs;
                final reservedWidth =
                    (horizontalPadding * 2) +
                    logoSlotWidth +
                    AsgSpacing.sm +
                    AsgSpacing.sm +
                    actionButtonsWidth;
                final availableSelectorWidth = availableWidth - reservedWidth;

                final estimatedFullSummaryHeight =
                    (textScale * 13.5 * 1.25) +
                    (textScale * 11.5 * 1.25) +
                    14.0;
                final canFitVertically =
                    !constraints.hasBoundedHeight ||
                    estimatedFullSummaryHeight <= constraints.maxHeight;

                final useFullSelector =
                    screenSize != AsgScreenSize.compact &&
                    availableSelectorWidth >= 190 &&
                    canFitVertically;

                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                  child: Row(
                    children: [
                      const _InstitutionalLogo(),
                      const SizedBox(width: AsgSpacing.sm),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _CompanyContextSelector(
                            companyState: companyState,
                            membership: membership,
                            useFullRepresentation: useFullSelector,
                            onSelectTap:
                                () => showCompanySelectorSheet(context),
                            onRetryTap:
                                () =>
                                    ref
                                        .read(companyContextProvider.notifier)
                                        .loadMemberships(),
                          ),
                        ),
                      ),
                      const SizedBox(width: AsgSpacing.xs),
                      _NotificationsAction(
                        unreadCount: unreadCount,
                        onPressed: () => context.push('/notifications'),
                      ),
                      const SizedBox(width: AsgSpacing.xs),
                      _ProfileAction(
                        userName: authState.user?.name,
                        profilePhoto: authState.user?.profilePhoto,
                        onPressed: () => context.push('/profile'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _InstitutionalLogo extends StatelessWidget {
  const _InstitutionalLogo();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'MetricASG',
      image: true,
      excludeSemantics: true,
      child: Image.asset(
        'assets/images/logo_nav.png',
        height: 30,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const SizedBox(width: 24, height: 30),
      ),
    );
  }
}

class _CompanyContextSelector extends StatelessWidget {
  const _CompanyContextSelector({
    required this.companyState,
    required this.membership,
    required this.useFullRepresentation,
    required this.onSelectTap,
    required this.onRetryTap,
  });

  final CompanyContextState companyState;
  final UserCompanyMembership? membership;
  final bool useFullRepresentation;
  final VoidCallback onSelectTap;
  final VoidCallback onRetryTap;

  @override
  Widget build(BuildContext context) {
    final locked = companyState.lockedByEvaluation;
    final hasErrorWithoutMembership =
        !companyState.loading &&
        companyState.errorMessage != null &&
        membership == null;

    if (companyState.loading && membership == null) {
      return Semantics(
        label: 'Cargando empresas',
        liveRegion: false,
        excludeSemantics: true,
        child: Container(
          constraints: BoxConstraints(
            minWidth: AsgShadows.minTouchTarget,
            minHeight: AsgShadows.minTouchTarget,
            maxWidth:
                useFullRepresentation
                    ? AsgBreakpoints.companySelectorMaxWidth
                    : 64,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: useFullRepresentation ? AsgSpacing.md : AsgSpacing.sm,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: AsgColors.surfaceDefault,
            borderRadius: BorderRadius.circular(AsgRadii.card),
            border: Border.all(color: AsgColors.formBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AsgColors.brandPrimary,
                ),
              ),
              if (useFullRepresentation) ...[
                const SizedBox(width: AsgSpacing.sm),
                const Flexible(
                  child: Text(
                    'Cargando empresas...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (hasErrorWithoutMembership) {
      return Semantics(
        button: true,
        enabled: true,
        label: 'No se pudieron cargar las empresas. Toca para reintentar.',
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: AsgShadows.minTouchTarget,
            minHeight: AsgShadows.minTouchTarget,
            maxWidth:
                useFullRepresentation
                    ? AsgBreakpoints.companySelectorMaxWidth
                    : 68,
          ),
          child: Material(
            color: AsgColors.errorSurface,
            borderRadius: BorderRadius.circular(AsgRadii.card),
            child: InkWell(
              borderRadius: BorderRadius.circular(AsgRadii.card),
              onTap: onRetryTap,
              child: ExcludeSemantics(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal:
                        useFullRepresentation ? AsgSpacing.md : AsgSpacing.sm,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AsgRadii.card),
                    border: Border.all(color: AsgColors.error),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: AsgColors.error,
                      ),
                      if (useFullRepresentation) ...[
                        const SizedBox(width: AsgSpacing.sm),
                        const Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Error al cargar empresas',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AsgColors.error,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                ),
                              ),
                              Text(
                                'Toca para reintentar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AsgColors.textPrimary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AsgSpacing.xs),
                        const Icon(
                          Icons.refresh_rounded,
                          size: 18,
                          color: AsgColors.error,
                        ),
                      ] else ...[
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.refresh_rounded,
                          size: 16,
                          color: AsgColors.error,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final primaryLabel = membership?.companyName ?? 'Sin empresa';
    final secondaryLabel =
        membership?.role.label ?? 'Configura tu primera empresa';

    final accessibleLabel =
        membership != null
            ? (locked
                ? 'Empresa activa ${membership!.companyName}, rol ${membership!.role.label}. Cambio bloqueado durante evaluación activa.'
                : 'Empresa activa ${membership!.companyName}, rol ${membership!.role.label}. Toca para cambiar.')
            : 'Sin empresa activa. Configura tu primera empresa. Toca para crear o aceptar invitación.';

    return Tooltip(
      message: membership != null ? primaryLabel : 'Seleccionar empresa',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: !locked,
        label: accessibleLabel,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: AsgShadows.minTouchTarget,
            minHeight: AsgShadows.minTouchTarget,
            maxWidth:
                useFullRepresentation
                    ? AsgBreakpoints.companySelectorMaxWidth
                    : 72,
          ),
          child: Material(
            color:
                locked
                    ? AsgColors.surfaceMuted
                    : (membership != null
                        ? AsgColors.surfaceDefault
                        : AsgColors.modalHeaderSurface),
            borderRadius: BorderRadius.circular(AsgRadii.card),
            child: InkWell(
              borderRadius: BorderRadius.circular(AsgRadii.card),
              onTap: locked ? null : onSelectTap,
              child: ExcludeSemantics(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal:
                        useFullRepresentation ? AsgSpacing.md : AsgSpacing.sm,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AsgRadii.card),
                    border: Border.all(
                      color:
                          membership != null
                              ? AsgColors.formBorder
                              : AsgColors.borderInput,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.apartment_rounded,
                        size: 18,
                        color:
                            locked
                                ? AsgColors.textMuted
                                : AsgColors.brandPrimary,
                      ),
                      if (useFullRepresentation) ...[
                        const SizedBox(width: AsgSpacing.sm),
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                primaryLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color:
                                      locked
                                          ? AsgColors.textSecondary
                                          : AsgColors.brandPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                ),
                              ),
                              Text(
                                secondaryLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AsgColors.textMuted,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AsgSpacing.xs),
                      ] else
                        const SizedBox(width: 2),
                      Icon(
                        locked
                            ? Icons.lock_outline_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: useFullRepresentation ? 18 : 16,
                        color:
                            locked ? AsgColors.textMuted : AsgColors.iconMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationsAction extends StatelessWidget {
  const _NotificationsAction({
    required this.unreadCount,
    required this.onPressed,
  });

  final int unreadCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final semanticLabel =
        unreadCount > 0
            ? 'Notificaciones, $unreadCount sin leer'
            : 'Notificaciones';

    return Tooltip(
      message: 'Notificaciones',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: true,
        label: semanticLabel,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: ExcludeSemantics(
              child: SizedBox(
                width: AsgShadows.minTouchTarget,
                height: AsgShadows.minTouchTarget,
                child: Center(
                  child: Badge(
                    isLabelVisible: unreadCount > 0,
                    label: Text(unreadCount > 99 ? '99+' : '$unreadCount'),
                    backgroundColor: AsgColors.brandPrimary,
                    textColor: AsgColors.textInverse,
                    child: const Icon(
                      Icons.notifications_outlined,
                      size: 24,
                      color: AsgColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileAction extends StatelessWidget {
  const _ProfileAction({
    required this.userName,
    required this.profilePhoto,
    required this.onPressed,
  });

  final String? userName;
  final String? profilePhoto;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final trimmedName = userName?.trim();
    final hasName = trimmedName != null && trimmedName.isNotEmpty;
    final semanticLabel = hasName ? 'Mi perfil, $trimmedName' : 'Mi perfil';
    final photoBytes = _decodeProfilePhoto(profilePhoto);

    final avatar =
        photoBytes != null
            ? ClipOval(
              child: Image.memory(
                photoBytes,
                width: 36,
                height: 36,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder:
                    (_, __, ___) =>
                        _InstitutionalAvatarFallback(userName: trimmedName),
              ),
            )
            : _InstitutionalAvatarFallback(userName: trimmedName);

    return Tooltip(
      message: 'Mi perfil',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: true,
        label: semanticLabel,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: ExcludeSemantics(
              child: SizedBox(
                width: AsgShadows.minTouchTarget,
                height: AsgShadows.minTouchTarget,
                child: Center(child: avatar),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InstitutionalAvatarFallback extends StatelessWidget {
  const _InstitutionalAvatarFallback({this.userName});

  final String? userName;

  @override
  Widget build(BuildContext context) {
    final initials = _extractInitials(userName);
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: AsgColors.brandPrimary,
        shape: BoxShape.circle,
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child:
            initials != null
                ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    initials,
                    style: const TextStyle(
                      color: AsgColors.textInverse,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
                : const Icon(
                  Icons.person_rounded,
                  size: 20,
                  color: AsgColors.textInverse,
                ),
      ),
    );
  }

  static String? _extractInitials(String? rawName) {
    if (rawName == null) {
      return null;
    }
    final parts =
        rawName
            .trim()
            .split(RegExp(r'\s+'))
            .where((part) => part.isNotEmpty)
            .toList();
    if (parts.isEmpty) {
      return null;
    }
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
        .toUpperCase();
  }
}

Uint8List? _decodeProfilePhoto(String? raw) {
  if (raw == null || raw.isEmpty) {
    return null;
  }
  try {
    final comma = raw.indexOf(',');
    final payload = comma >= 0 ? raw.substring(comma + 1) : raw;
    final bytes = base64Decode(payload.trim());
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}
