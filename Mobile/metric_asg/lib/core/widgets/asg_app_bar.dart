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

/// Configuración adaptativa calculada para el encabezado institucional.
class AsgHeaderLayoutConfig {
  const AsgHeaderLayoutConfig({
    required this.screenSize,
    required this.horizontalPadding,
    required this.brandToControlsGap,
    required this.selectorToActionsGap,
    required this.showBrandName,
    required this.useFullSelector,
  });

  final AsgScreenSize screenSize;
  final double horizontalPadding;
  final double brandToControlsGap;
  final double selectorToActionsGap;
  final bool showBrandName;
  final bool useFullSelector;
}

/// Resuelve la composición adaptativa del encabezado institucional en función
/// del ancho útil, altura máxima disponible, escala tipográfica y dimensiones
/// reales medidas del texto de marca `MetricASG`.
AsgHeaderLayoutConfig resolveAsgHeaderLayout({
  required double availableWidth,
  required double? maxHeight,
  required double textScale,
  required double brandWordmarkWidth,
  required double brandWordmarkHeight,
}) {
  final screenSize = AsgBreakpoints.classify(availableWidth);
  final isCompact = screenSize == AsgScreenSize.compact;
  final horizontalPadding = isCompact ? AsgSpacing.md : AsgSpacing.lg;
  final brandToControlsGap = isCompact ? AsgSpacing.sm : AsgSpacing.md;
  final selectorToActionsGap = isCompact ? AsgSpacing.xs : AsgSpacing.sm;

  // Ancho real del isotipo (`logo_nav.png` 434x541 a 30 dp de alto ≈ 24.1 dp).
  const isotypeWidth = 25.0;
  const brandInnerGap = AsgSpacing.sm;
  const brandWidthSafetyBuffer = 4.0;
  final fullBrandWidth =
      isotypeWidth +
      brandInnerGap +
      brandWordmarkWidth +
      brandWidthSafetyBuffer;

  const actionButtonsWidth = AsgInteraction.minTouchTarget * 2 + AsgSpacing.xs;
  const minFullSelectorWidth = 190.0;
  const compactSelectorMaxWidth = 72.0;

  final sharedWidth =
      availableWidth -
      (horizontalPadding * 2) -
      actionButtonsWidth -
      selectorToActionsGap -
      brandToControlsGap;

  final estimatedFullSummaryHeight =
      (textScale * 13.5 * 1.25) + (textScale * 11.5 * 1.25) + 14.0;
  final selectorFitsVertically =
      maxHeight == null || estimatedFullSummaryHeight <= maxHeight;
  final wordmarkFitsVertically =
      maxHeight == null || (brandWordmarkHeight + 8.0) <= maxHeight;

  final canShowFullSelectorWithBrand =
      !isCompact &&
      selectorFitsVertically &&
      wordmarkFitsVertically &&
      (sharedWidth - fullBrandWidth) >= minFullSelectorWidth;

  final canShowFullSelectorOnly =
      !isCompact &&
      selectorFitsVertically &&
      (sharedWidth - isotypeWidth) >= minFullSelectorWidth;

  final bool useFullSelector;
  final bool showBrandName;
  if (canShowFullSelectorWithBrand) {
    useFullSelector = true;
    showBrandName = true;
  } else if (canShowFullSelectorOnly) {
    useFullSelector = true;
    showBrandName = false;
  } else {
    useFullSelector = false;
    showBrandName =
        wordmarkFitsVertically &&
        (sharedWidth - compactSelectorMaxWidth) >= fullBrandWidth;
  }

  return AsgHeaderLayoutConfig(
    screenSize: screenSize,
    horizontalPadding: horizontalPadding,
    brandToControlsGap: brandToControlsGap,
    selectorToActionsGap: selectorToActionsGap,
    showBrandName: showBrandName,
    useFullSelector: useFullSelector,
  );
}

/// Encabezado institucional adaptable de MetricASG Mobile.
///
/// Presenta superficie blanca `#FFFFFF`, separación inferior sutil, identidad
/// institucional original (isotipo + texto `MetricASG` cuando las restricciones
/// lo permiten, con fallback compacto a isotipo), selector empresarial
/// adaptativo según ancho efectivo y escala tipográfica, acceso a
/// notificaciones con lectura de contador real y acceso al perfil institucional
/// del usuario agrupados hacia la derecha.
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

    final textScaler = MediaQuery.textScalerOf(context);
    final textScale = textScaler.scale(1.0);
    final brandWordmarkStyle = (Theme.of(context).textTheme.headlineSmall ??
            AsgTypography.section)
        .copyWith(
          color: AsgColors.brandPrimary,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        );
    final brandPainter = TextPainter(
      text: TextSpan(text: 'MetricASG', style: brandWordmarkStyle),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: textScaler,
    );
    final double brandWordmarkWidth;
    final double brandWordmarkHeight;
    try {
      brandPainter.layout();
      brandWordmarkWidth = brandPainter.width;
      brandWordmarkHeight = brandPainter.height;
    } finally {
      brandPainter.dispose();
    }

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
                final headerLayout = resolveAsgHeaderLayout(
                  availableWidth: availableWidth,
                  maxHeight:
                      constraints.hasBoundedHeight
                          ? constraints.maxHeight
                          : null,
                  textScale: textScale,
                  brandWordmarkWidth: brandWordmarkWidth,
                  brandWordmarkHeight: brandWordmarkHeight,
                );

                return Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: headerLayout.horizontalPadding,
                  ),
                  child: Row(
                    children: [
                      _InstitutionalBrand(
                        showWordmark: headerLayout.showBrandName,
                        wordmarkStyle: brandWordmarkStyle,
                      ),
                      SizedBox(width: headerLayout.brandToControlsGap),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: _CompanyContextSelector(
                            companyState: companyState,
                            membership: membership,
                            useFullRepresentation: headerLayout.useFullSelector,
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
                      SizedBox(width: headerLayout.selectorToActionsGap),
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

class _InstitutionalBrand extends StatelessWidget {
  const _InstitutionalBrand({
    required this.showWordmark,
    required this.wordmarkStyle,
  });

  final bool showWordmark;
  final TextStyle wordmarkStyle;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'MetricASG',
      image: !showWordmark,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Image.asset(
            'assets/images/logo_nav.png',
            height: 30,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const SizedBox(width: 24, height: 30),
          ),
          if (showWordmark) ...[
            const SizedBox(width: AsgSpacing.sm),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                'MetricASG',
                maxLines: 1,
                softWrap: false,
                style: wordmarkStyle,
              ),
            ),
          ],
        ],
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
            minWidth: AsgInteraction.minTouchTarget,
            minHeight: AsgInteraction.minTouchTarget,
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
            minWidth: AsgInteraction.minTouchTarget,
            minHeight: AsgInteraction.minTouchTarget,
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
            minWidth: AsgInteraction.minTouchTarget,
            minHeight: AsgInteraction.minTouchTarget,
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
                width: AsgInteraction.minTouchTarget,
                height: AsgInteraction.minTouchTarget,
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
                width: AsgInteraction.minTouchTarget,
                height: AsgInteraction.minTouchTarget,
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
