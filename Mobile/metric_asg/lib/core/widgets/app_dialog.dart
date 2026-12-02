import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/asg_tokens.dart';
import 'asg_design_system.dart';

/// Abre un diálogo modal institucional de formulario sobre el navegador raíz,
/// con barrera [AsgColors.backdropScrim] y cierre exterior desactivado por
/// defecto para proteger escrituras asíncronas.
Future<T?> showAppFormDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = false,
  Color barrierColor = AsgColors.backdropScrim,
  bool useRootNavigator = true,
  String? barrierLabel,
  RouteSettings? routeSettings,
  VoidCallback? onRouteDisposed,
}) {
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: useRootNavigator).context,
  );
  return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
    _AsgFormDialogRoute<T>(
      context: context,
      builder: builder,
      themes: themes,
      barrierColor: barrierColor,
      barrierDismissible: barrierDismissible,
      barrierLabel:
          barrierLabel ??
          MaterialLocalizations.of(context).modalBarrierDismissLabel,
      settings: routeSettings,
      onRouteDisposed: onRouteDisposed,
    ),
  );
}

class _AsgFormDialogRoute<T> extends DialogRoute<T> {
  _AsgFormDialogRoute({
    required super.context,
    required super.builder,
    super.themes,
    super.barrierColor,
    super.barrierDismissible,
    super.barrierLabel,
    super.settings,
    this.onRouteDisposed,
  });

  final VoidCallback? onRouteDisposed;

  @override
  void dispose() {
    onRouteDisposed?.call();
    super.dispose();
  }
}

/// Cierra únicamente la ruta modal representada por [route] (o la ruta actual
/// de [context]) devolviendo [result] si sigue activa y es la ruta superior.
///
/// Evita cerrar rutas ajenas abiertas durante una operación asíncrona.
bool popOwnedModalRouteSafely<T>(
  BuildContext context, {
  ModalRoute<dynamic>? route,
  T? result,
}) {
  final targetRoute = route ?? ModalRoute.of(context);
  if (targetRoute == null || !targetRoute.isActive || !targetRoute.isCurrent) {
    return false;
  }
  final navigator = targetRoute.navigator;
  if (navigator == null) {
    return false;
  }
  navigator.pop<T>(result);
  return true;
}

/// Estado explícito del ciclo de vida de un modal con operaciones asíncronas.
enum AsgModalWritePhase {
  /// Formulario listo para recibir entrada o iniciar una escritura.
  idle,

  /// Escritura asíncrona actualmente en curso.
  submitting,

  /// La escritura falló con un error recuperable; permite editar y reintentar.
  recoverableError,

  /// La escritura fue exitosa en el servidor, pero la ruta modal no era la
  /// superior al concluir; el resultado queda retenido para entrega diferida.
  deferredCompletion,

  /// El resultado exitoso ya fue entregado al llamador (cierre iniciado o
  /// reconciliado exactamente una vez).
  delivered,

  /// La ruta modal fue eliminada externamente antes de poder entregar el
  /// resultado por navegación.
  routeRemoved,
}

/// Resultado explícito al intentar completar y cerrar la ruta modal propia.
enum AsgModalRouteCompletionStatus {
  /// La ruta propietaria era la superior activa y recibió `pop(result)`.
  poppedImmediately,

  /// Otra ruta estaba encima (`isActive && !isCurrent`); el resultado quedó
  /// retenido para entregarse automáticamente al recuperar el primer plano.
  deferredUntilCurrent,

  /// La ruta ya no existe o dejó de estar activa (`!mounted || !isActive`).
  routeUnavailable,

  /// Ya existía un resultado exitoso retenido o entregado; se ignoró el
  /// intento duplicado para garantizar entrega exactamente una vez.
  alreadyCompleted,
}

/// Ámbito de sesión y empresa capturado al iniciar una operación modal para
/// validar reconciliaciones posteriores sin cruzar sesiones ni organizaciones.
class AsgModalOperationScope {
  const AsgModalOperationScope({
    required this.isAuthenticated,
    required this.userId,
    required this.authGeneration,
    this.companyId,
  });

  final bool isAuthenticated;
  final int? userId;
  final int authGeneration;
  final int? companyId;

  bool get hasVerifiableIdentity => isAuthenticated && userId != null;

  bool matchesSession({
    required bool isAuthenticated,
    required int? userId,
    required int authGeneration,
  }) {
    if (!hasVerifiableIdentity || !isAuthenticated || userId == null) {
      return false;
    }
    return userId == this.userId && authGeneration == this.authGeneration;
  }

  bool matchesSessionAndCompany({
    required bool isAuthenticated,
    required int? userId,
    required int authGeneration,
    required int? companyId,
  }) {
    return matchesSession(
          isAuthenticated: isAuthenticated,
          userId: userId,
          authGeneration: authGeneration,
        ) &&
        this.companyId != null &&
        companyId == this.companyId;
  }
}

/// Protege el ciclo de vida y la identidad de ruta de diálogos y hojas
/// modales con operaciones asíncronas.
///
/// Contrato explícito de estados ([AsgModalWritePhase]):
/// - `idle` / `recoverableError`: operación disponible ([canStartModalWrite]).
/// - `submitting`: escritura en curso; bloquea reenvío y cierre.
/// - `deferredCompletion`: escritura exitosa pendiente de entrega porque otra
///   ruta estaba encima; bloquea reenvío, cancelación y Atrás sin mostrar
///   spinner indefinido de escritura, y entrega exactamente una vez cuando la
///   ruta vuelve a ser superior.
/// - `delivered`: resultado ya entregado; bloquea reenvíos o pops duplicados.
/// - `routeRemoved`: ruta eliminada externamente; ejecuta reconciliación
///   segura exactamente una vez si se proporciona `onRouteUnavailable`.
mixin AsgModalRouteLifecycleMixin<W extends StatefulWidget, T> on State<W> {
  ModalRoute<dynamic>? _ownedModalRoute;
  AsgModalWritePhase _modalWritePhase = AsgModalWritePhase.idle;
  bool _hasDeferredModalResult = false;
  T? _deferredModalResult;
  void Function(T result)? _deferredOnRouteUnavailable;
  bool _deferredPopScheduled = false;
  bool _resultDelivered = false;
  bool _reconciledExternally = false;

  ModalRoute<dynamic>? get ownedModalRoute => _ownedModalRoute;
  AsgModalWritePhase get modalWritePhase => _modalWritePhase;
  bool get hasDeferredModalResult => _hasDeferredModalResult;
  bool get isModalSubmitting =>
      _modalWritePhase == AsgModalWritePhase.submitting;
  bool get isModalDeferredCompletion =>
      _modalWritePhase == AsgModalWritePhase.deferredCompletion;
  bool get hasCompletedModalWrite =>
      _resultDelivered ||
      _hasDeferredModalResult ||
      _modalWritePhase == AsgModalWritePhase.delivered ||
      _modalWritePhase == AsgModalWritePhase.deferredCompletion;

  /// Indica si se permite iniciar una nueva operación de escritura.
  bool get canStartModalWrite =>
      _modalWritePhase == AsgModalWritePhase.idle ||
      _modalWritePhase == AsgModalWritePhase.recoverableError;

  /// Indica si los controles de entrada y envío deben bloquearse.
  bool get isModalInteractionLocked => !canStartModalWrite;

  /// Indica si deben bloquearse los mecanismos de cierre (Atrás, botón cerrar,
  /// barrera y arrastre).
  bool get shouldBlockModalDismissal =>
      _modalWritePhase == AsgModalWritePhase.submitting ||
      _modalWritePhase == AsgModalWritePhase.deferredCompletion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ownedModalRoute = ModalRoute.of(context);
    _flushDeferredModalResultIfCurrent();
  }

  @override
  void dispose() {
    if (_hasDeferredModalResult && !_resultDelivered) {
      final pending = _deferredModalResult as T;
      final reconciler = _deferredOnRouteUnavailable;
      _hasDeferredModalResult = false;
      _deferredModalResult = null;
      _deferredOnRouteUnavailable = null;
      _modalWritePhase = AsgModalWritePhase.routeRemoved;
      Future.microtask(
        () => _deliverExternalReconciliationOnce(pending, reconciler),
      );
    }
    super.dispose();
  }

  /// Inicia una operación de escritura si el ciclo de vida lo permite.
  ///
  /// Retorna `false` si ya existe una escritura en curso, un resultado
  /// diferido pendiente, una entrega completada o una ruta eliminada.
  bool beginModalWrite() {
    if (!canStartModalWrite) {
      return false;
    }
    _modalWritePhase = AsgModalWritePhase.submitting;
    return true;
  }

  /// Restaura el formulario a estado [AsgModalWritePhase.recoverableError]
  /// tras un fallo recuperable para permitir edición y reintento legítimo.
  void markModalWriteRecoverableError() {
    if (_modalWritePhase == AsgModalWritePhase.submitting &&
        !hasCompletedModalWrite) {
      _modalWritePhase = AsgModalWritePhase.recoverableError;
    }
  }

  /// Cierra explícitamente la ruta propia solo cuando la operación no está
  /// bloqueada y la ruta sigue activa y en la cima.
  ///
  /// Nunca descarta un resultado exitoso diferido: si existe uno pendiente y
  /// la ruta no es superior, retorna `false` conservándolo intacto; si la ruta
  /// ya es superior, entrega el resultado exitoso exactamente una vez.
  bool cancelOwnedModalRoute([T? result]) {
    if (!mounted ||
        _modalWritePhase == AsgModalWritePhase.submitting ||
        _resultDelivered) {
      return false;
    }

    if (_hasDeferredModalResult) {
      final route = _ownedModalRoute ?? ModalRoute.of(context);
      if (route == null || !route.isActive || !route.isCurrent) {
        return false;
      }
      final navigator = route.navigator;
      if (navigator == null) {
        return false;
      }
      final deliveredResult = _deferredModalResult as T;
      _resultDelivered = true;
      _hasDeferredModalResult = false;
      _deferredModalResult = null;
      _deferredOnRouteUnavailable = null;
      _modalWritePhase = AsgModalWritePhase.delivered;
      navigator.pop<T>(deliveredResult);
      return true;
    }

    return popOwnedModalRouteSafely<T>(
      context,
      route: _ownedModalRoute,
      result: result,
    );
  }

  /// Entrega [result] cerrando la ruta propia únicamente si sigue siendo la
  /// ruta superior activa.
  ///
  /// - Si otra ruta está encima, transiciona a
  ///   [AsgModalWritePhase.deferredCompletion] sin cerrar la ruta ajena ni
  ///   permitir nuevas escrituras, entregando [result] automáticamente cuando
  ///   la ruta vuelva a ser superior.
  /// - Si la ruta fue eliminada externamente, transiciona a
  ///   [AsgModalWritePhase.routeRemoved] y ejecuta [onRouteUnavailable]
  ///   exactamente una vez para reconciliar estado de forma segura.
  AsgModalRouteCompletionStatus completeOwnedModalRoute(
    T result, {
    void Function(T result)? onRouteUnavailable,
  }) {
    if (_resultDelivered || _hasDeferredModalResult) {
      return AsgModalRouteCompletionStatus.alreadyCompleted;
    }

    if (!mounted) {
      _modalWritePhase = AsgModalWritePhase.routeRemoved;
      _deliverExternalReconciliationOnce(result, onRouteUnavailable);
      return AsgModalRouteCompletionStatus.routeUnavailable;
    }

    final route = _ownedModalRoute ?? ModalRoute.of(context);
    if (route == null || !route.isActive) {
      _modalWritePhase = AsgModalWritePhase.routeRemoved;
      _deliverExternalReconciliationOnce(result, onRouteUnavailable);
      return AsgModalRouteCompletionStatus.routeUnavailable;
    }

    if (route.isCurrent) {
      final navigator = route.navigator;
      if (navigator == null) {
        _modalWritePhase = AsgModalWritePhase.routeRemoved;
        _deliverExternalReconciliationOnce(result, onRouteUnavailable);
        return AsgModalRouteCompletionStatus.routeUnavailable;
      }
      _resultDelivered = true;
      _hasDeferredModalResult = false;
      _deferredModalResult = null;
      _deferredOnRouteUnavailable = null;
      _modalWritePhase = AsgModalWritePhase.delivered;
      navigator.pop<T>(result);
      return AsgModalRouteCompletionStatus.poppedImmediately;
    }

    _hasDeferredModalResult = true;
    _deferredModalResult = result;
    _deferredOnRouteUnavailable = onRouteUnavailable;
    _modalWritePhase = AsgModalWritePhase.deferredCompletion;
    return AsgModalRouteCompletionStatus.deferredUntilCurrent;
  }

  void _deliverExternalReconciliationOnce(
    T result,
    void Function(T result)? onRouteUnavailable,
  ) {
    if (_reconciledExternally || _resultDelivered) {
      return;
    }
    _reconciledExternally = true;
    onRouteUnavailable?.call(result);
  }

  void _flushDeferredModalResultIfCurrent() {
    if (!_hasDeferredModalResult ||
        _resultDelivered ||
        _deferredPopScheduled ||
        !mounted) {
      return;
    }
    final route = _ownedModalRoute;
    if (route == null || !route.isActive || !route.isCurrent) {
      return;
    }
    _deferredPopScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _deferredPopScheduled = false;
      if (!mounted || !_hasDeferredModalResult || _resultDelivered) {
        return;
      }
      final currentRoute = _ownedModalRoute;
      if (currentRoute != null &&
          currentRoute.isActive &&
          currentRoute.isCurrent &&
          currentRoute.navigator != null) {
        final result = _deferredModalResult as T;
        _resultDelivered = true;
        _hasDeferredModalResult = false;
        _deferredModalResult = null;
        _deferredOnRouteUnavailable = null;
        _modalWritePhase = AsgModalWritePhase.delivered;
        currentRoute.navigator!.pop<T>(result);
      }
    });
  }
}

/// Determina si [AppFormDialog] debe usar un desplazamiento integral único
/// (encabezado + cuerpo + pie dentro de un mismo scroll) cuando la altura útil
/// disponible (tras teclado, SafeArea y TextScaler) no permite mantener
/// encabezado y pie fijos con un área de contenido operable.
bool shouldUseIntegralDialogScroll({
  required double maxWidth,
  required double? maxHeight,
  required double textScale,
  required String title,
  String? subtitle,
  required int actionCount,
  required bool hasFooterLeading,
  double? measuredHeaderHeight,
}) {
  if (maxHeight == null || !maxHeight.isFinite) {
    return false;
  }
  final effectiveWidth = math.max(200.0, maxWidth);
  final compact = effectiveWidth < 480;
  final headerPadding = compact ? AsgSpacing.lg : AsgSpacing.xl;
  final footerVerticalPadding = compact ? AsgSpacing.md : AsgSpacing.lg;

  final double estimatedHeaderHeight;
  if (measuredHeaderHeight != null) {
    estimatedHeaderHeight = measuredHeaderHeight;
  } else {
    final charsPerTitleLine = math.max(
      8.0,
      (effectiveWidth - (headerPadding * 2) - 88.0) / (14.0 * textScale),
    );
    final titleLines = (title.length / charsPerTitleLine).ceil().clamp(1, 6);

    final subtitleLines =
        (subtitle == null || subtitle.trim().isEmpty)
            ? 0
            : (subtitle.length /
                    math.max(
                      10.0,
                      (effectiveWidth - (headerPadding * 2)) /
                          (11.0 * textScale),
                    ))
                .ceil()
                .clamp(1, 8);

    estimatedHeaderHeight =
        (headerPadding * 2) +
        (titleLines * 24.0 * textScale) +
        (subtitleLines > 0
            ? AsgSpacing.xs + (subtitleLines * 21.0 * textScale)
            : 0.0);
  }

  final stackActionsVertically = effectiveWidth < 460 || textScale >= 1.3;
  final actionRows =
      actionCount == 0 ? 0 : (stackActionsVertically ? actionCount : 1);
  final singleActionHeight = math.max(
    AsgInteraction.minTouchTarget,
    (32.0 * textScale) + 20.0,
  );
  final leadingHeight =
      hasFooterLeading ? ((18.0 * textScale) + AsgSpacing.sm) : 0.0;
  final estimatedFooterHeight =
      (footerVerticalPadding * 2) +
      leadingHeight +
      (actionRows * singleActionHeight) +
      (math.max(0, actionRows - 1) * AsgSpacing.sm);

  const minOperableBodyHeight = 160.0;
  return maxHeight <
      (estimatedHeaderHeight + estimatedFooterHeight + minOperableBodyHeight);
}

double _measureTextHeight({
  required String text,
  required TextStyle style,
  required double maxWidth,
  required TextScaler textScaler,
  required TextDirection textDirection,
}) {
  if (text.isEmpty || maxWidth <= 0) {
    return 0;
  }
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
  );
  try {
    painter.layout(maxWidth: maxWidth);
    return painter.height;
  } finally {
    painter.dispose();
  }
}

/// Contenedor estándar institucional de tres regiones para diálogos modales
/// (encabezado `#F5F8FC`, cuerpo desplazable `#FFFFFF` y pie `#F8FAFC`),
/// adaptable a SafeArea, teclado, TextScaler y protección de cierre mientras
/// [busy] está activo.
class AppFormDialog extends StatefulWidget {
  const AppFormDialog({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor = AsgColors.brandPrimary,
    this.iconBackgroundColor,
    required this.content,
    required this.actions,
    this.errorMessage,
    this.maxWidth = standardMaxWidth,
    this.showCloseButton = false,
    this.onClose,
    this.busy = false,
    this.footerLeading,
    this.insetPadding,
  }) : assert(maxWidth > 0, 'AppFormDialog.maxWidth debe ser mayor que cero.');

  static const double confirmationMaxWidth = 480;
  static const double standardMaxWidth = 520;
  static const double wideMaxWidth = 760;

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color iconColor;
  final Color? iconBackgroundColor;
  final Widget content;
  final List<Widget> actions;
  final String? errorMessage;
  final double maxWidth;
  final bool showCloseButton;
  final VoidCallback? onClose;
  final bool busy;
  final Widget? footerLeading;
  final EdgeInsets? insetPadding;

  @override
  State<AppFormDialog> createState() => _AppFormDialogState();
}

class _AppFormDialogState extends State<AppFormDialog> {
  // Conserva la identidad de Element/State (EditableTextState, FocusNode y
  // conexión IME activa) cuando useIntegralScroll cambia al abrirse el teclado.
  final GlobalKey _headerKey = GlobalKey();
  final GlobalKey _bodyKey = GlobalKey();
  final GlobalKey _footerKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final viewportWidth = mediaQuery.size.width;
    final viewInsets = mediaQuery.viewInsets;
    final textScale = mediaQuery.textScaler.scale(1.0);
    final resolvedInsetPadding =
        widget.insetPadding ??
        EdgeInsets.symmetric(
          horizontal: viewportWidth < 360 ? AsgSpacing.md : AsgSpacing.lg,
          vertical: AsgSpacing.lg,
        );

    return PopScope(
      canPop: !widget.busy,
      child: SafeArea(
        // Dialog aplica MediaQuery.viewInsetsOf(context) una sola vez; cuando
        // el teclado está abierto evitamos sumar además padding.bottom.
        bottom: viewInsets.bottom == 0,
        child: Dialog(
          insetPadding: resolvedInsetPadding,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          elevation: 0,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final constrainedWidth =
                  constraints.hasBoundedWidth
                      ? math.min(widget.maxWidth, constraints.maxWidth)
                      : widget.maxWidth;
              final compact = constrainedWidth < 480;
              final stackHeaderSubtitle = constrainedWidth < 400;
              final sectionHorizontalPadding =
                  compact ? AsgSpacing.lg : AsgSpacing.xl;
              final headerVerticalPadding =
                  compact ? AsgSpacing.lg : AsgSpacing.xl;
              final bodyVerticalPadding =
                  compact ? AsgSpacing.lg : AsgSpacing.xl;
              final footerVerticalPadding =
                  compact ? AsgSpacing.md : AsgSpacing.lg;

              final innerHeaderWidth = math.max(
                80.0,
                constrainedWidth - (sectionHorizontalPadding * 2) - 2.0,
              );
              final iconReservedWidth =
                  widget.icon != null
                      ? ((compact ? 40.0 : 44.0) + AsgSpacing.md)
                      : 0.0;
              final closeReservedWidth =
                  widget.showCloseButton
                      ? (AsgSpacing.xs + AsgInteraction.minTouchTarget)
                      : 0.0;
              final titleMaxWidth = math.max(
                60.0,
                innerHeaderWidth - iconReservedWidth - closeReservedWidth,
              );
              final subtitleMaxWidth =
                  stackHeaderSubtitle ? innerHeaderWidth : titleMaxWidth;
              final textDirection = Directionality.of(context);
              final measuredTitleHeight = _measureTextHeight(
                text: widget.title,
                style: AsgTypography.section,
                maxWidth: titleMaxWidth,
                textScaler: mediaQuery.textScaler,
                textDirection: textDirection,
              );
              final hasSubtitle =
                  widget.subtitle != null && widget.subtitle!.isNotEmpty;
              final measuredSubtitleHeight =
                  hasSubtitle
                      ? _measureTextHeight(
                        text: widget.subtitle!,
                        style: AsgTypography.bodySecondary,
                        maxWidth: subtitleMaxWidth,
                        textScaler: mediaQuery.textScaler,
                        textDirection: textDirection,
                      )
                      : 0.0;
              final leadingControlsMinHeight = math.max(
                widget.icon != null ? (compact ? 40.0 : 44.0) : 0.0,
                widget.showCloseButton ? AsgInteraction.minTouchTarget : 0.0,
              );
              final measuredHeaderHeight =
                  (headerVerticalPadding * 2) +
                  (stackHeaderSubtitle
                      ? math.max(
                            leadingControlsMinHeight,
                            measuredTitleHeight,
                          ) +
                          (hasSubtitle
                              ? (AsgSpacing.sm + measuredSubtitleHeight)
                              : 0.0)
                      : math.max(
                        leadingControlsMinHeight,
                        measuredTitleHeight +
                            (hasSubtitle
                                ? (AsgSpacing.xs + measuredSubtitleHeight)
                                : 0.0),
                      ));

              final useIntegralScroll = shouldUseIntegralDialogScroll(
                maxWidth: constrainedWidth,
                maxHeight:
                    constraints.hasBoundedHeight ? constraints.maxHeight : null,
                textScale: textScale,
                title: widget.title,
                subtitle: widget.subtitle,
                actionCount: widget.actions.length,
                hasFooterLeading: widget.footerLeading != null,
                measuredHeaderHeight: measuredHeaderHeight,
              );

              final headerRegion = KeyedSubtree(
                key: _headerKey,
                child: _AppFormDialogHeader(
                  title: widget.title,
                  subtitle: widget.subtitle,
                  icon: widget.icon,
                  iconColor: widget.iconColor,
                  iconBackgroundColor: widget.iconBackgroundColor,
                  compact: compact,
                  stackSubtitleBelowRow: stackHeaderSubtitle,
                  padding: EdgeInsets.symmetric(
                    horizontal: sectionHorizontalPadding,
                    vertical: headerVerticalPadding,
                  ),
                  showCloseButton: widget.showCloseButton,
                  busy: widget.busy,
                  onClose:
                      widget.onClose ??
                      () => popOwnedModalRouteSafely<void>(context),
                ),
              );

              final bodyRegion = KeyedSubtree(
                key: _bodyKey,
                child: Container(
                  key: const ValueKey('app_form_dialog_body'),
                  color: AsgColors.surfaceDefault,
                  padding: EdgeInsets.symmetric(
                    horizontal: sectionHorizontalPadding,
                    vertical: bodyVerticalPadding,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      widget.content,
                      if (widget.errorMessage != null &&
                          widget.errorMessage!.isNotEmpty) ...[
                        const SizedBox(height: AsgSpacing.md),
                        _AppFormDialogErrorBanner(
                          message: widget.errorMessage!,
                        ),
                      ],
                    ],
                  ),
                ),
              );

              final footerRegion = KeyedSubtree(
                key: _footerKey,
                child: _AppFormDialogFooter(
                  leading: widget.footerLeading,
                  actions: widget.actions,
                  padding: EdgeInsets.symmetric(
                    horizontal: sectionHorizontalPadding,
                    vertical: footerVerticalPadding,
                  ),
                ),
              );

              final Widget modalLayout;
              if (useIntegralScroll) {
                modalLayout = SingleChildScrollView(
                  key: const ValueKey('app_form_dialog_integral_scroll'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      headerRegion,
                      const Divider(
                        height: 1,
                        thickness: 1,
                        color: AsgColors.divider,
                      ),
                      bodyRegion,
                      const Divider(
                        height: 1,
                        thickness: 1,
                        color: AsgColors.divider,
                      ),
                      footerRegion,
                    ],
                  ),
                );
              } else {
                modalLayout = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    headerRegion,
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: AsgColors.divider,
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        key: const ValueKey('app_form_dialog_body_scroll'),
                        child: bodyRegion,
                      ),
                    ),
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: AsgColors.divider,
                    ),
                    footerRegion,
                  ],
                );
              }

              return ConstrainedBox(
                constraints: BoxConstraints(maxWidth: widget.maxWidth),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AsgColors.surfaceDefault,
                    borderRadius: BorderRadius.circular(AsgRadii.dialog),
                    border: Border.all(color: AsgColors.divider),
                    boxShadow: AsgShadows.dialog,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AsgRadii.dialog),
                    child: Material(
                      type: MaterialType.transparency,
                      child: modalLayout,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AppFormDialogHeader extends StatelessWidget {
  const _AppFormDialogHeader({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.iconBackgroundColor,
    required this.compact,
    required this.stackSubtitleBelowRow,
    required this.padding,
    required this.showCloseButton,
    required this.busy,
    required this.onClose,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color iconColor;
  final Color? iconBackgroundColor;
  final bool compact;
  final bool stackSubtitleBelowRow;
  final EdgeInsets padding;
  final bool showCloseButton;
  final bool busy;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final effectiveIconBg =
        iconBackgroundColor ??
        (iconColor == AsgColors.brandPrimary
            ? AsgColors.surfaceBlue
            : iconColor.withValues(alpha: 0.12));
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;

    final topRow = Row(
      crossAxisAlignment:
          stackSubtitleBelowRow
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          AsgIconTile(
            icon: icon!,
            color: iconColor,
            backgroundColor: effectiveIconBg,
            surfaceColor: AsgColors.modalHeaderSurface,
            containerSize: compact ? 40 : 44,
            iconSize: compact ? 20 : 22,
            borderRadius: AsgRadii.sm,
          ),
          const SizedBox(width: AsgSpacing.md),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: AsgTypography.section),
              ),
              if (hasSubtitle && !stackSubtitleBelowRow) ...[
                const SizedBox(height: AsgSpacing.xs),
                Text(subtitle!, style: AsgTypography.bodySecondary),
              ],
            ],
          ),
        ),
        if (showCloseButton) ...[
          const SizedBox(width: AsgSpacing.xs),
          IconButton(
            key: const ValueKey('app_form_dialog_close_button'),
            tooltip: 'Cerrar',
            onPressed: busy ? null : onClose,
            icon: const Icon(Icons.close_rounded),
            color: AsgColors.iconMuted,
            style: IconButton.styleFrom(
              minimumSize: const Size(
                AsgInteraction.minTouchTarget,
                AsgInteraction.minTouchTarget,
              ),
            ),
          ),
        ],
      ],
    );

    return Container(
      key: const ValueKey('app_form_dialog_header'),
      color: AsgColors.modalHeaderSurface,
      padding: padding,
      child:
          hasSubtitle && stackSubtitleBelowRow
              ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  topRow,
                  const SizedBox(height: AsgSpacing.sm),
                  Text(subtitle!, style: AsgTypography.bodySecondary),
                ],
              )
              : topRow,
    );
  }
}

class _AppFormDialogErrorBanner extends StatelessWidget {
  const _AppFormDialogErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const ValueKey('app_form_dialog_error_banner'),
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: AsgColors.errorSurface,
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          border: Border.all(color: AsgColors.error.withValues(alpha: 0.28)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ExcludeSemantics(
              child: Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.error_outline_rounded,
                  color: AsgColors.error,
                  size: 18,
                ),
              ),
            ),
            const SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Text(
                message,
                softWrap: true,
                style: const TextStyle(
                  color: AsgColors.error,
                  fontSize: AsgTypography.bodySecondarySize,
                  fontWeight: FontWeight.w500,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppFormDialogFooter extends StatelessWidget {
  const _AppFormDialogFooter({
    required this.leading,
    required this.actions,
    required this.padding,
  });

  final Widget? leading;
  final List<Widget> actions;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final actionsWrap = Wrap(
      alignment: WrapAlignment.end,
      spacing: AsgSpacing.sm,
      runSpacing: AsgSpacing.sm,
      children: actions,
    );

    return Container(
      key: const ValueKey('app_form_dialog_footer'),
      color: AsgColors.modalFooterSurface,
      padding: padding,
      child:
          leading == null
              ? actionsWrap
              : Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AsgSpacing.md,
                runSpacing: AsgSpacing.sm,
                children: [leading!, actionsWrap],
              ),
    );
  }
}

/// Diálogo estándar de confirmación institucional (cierre de sesión, envío,
/// eliminación).
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirmar',
  String cancelLabel = 'Cancelar',
  IconData? icon,
  Color iconColor = AsgColors.brandPrimary,
  bool destructive = false,
  String? subtitle,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) async {
  final effectiveColor = destructive ? AsgColors.error : iconColor;
  final effectiveIconBg = destructive ? AsgColors.errorSurface : null;

  final result = await showDialog<bool>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: barrierDismissible,
    barrierColor: AsgColors.backdropScrim,
    builder:
        (dialogContext) => AppFormDialog(
          title: title,
          subtitle: subtitle,
          icon: icon,
          iconColor: effectiveColor,
          iconBackgroundColor: effectiveIconBg,
          maxWidth: AppFormDialog.confirmationMaxWidth,
          content: Text(
            message,
            style: const TextStyle(
              color: AsgColors.textPrimary,
              fontSize: AsgTypography.bodySecondarySize,
              height: 1.5,
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed:
                  () => popOwnedModalRouteSafely<bool>(
                    dialogContext,
                    result: false,
                  ),
              child: Text(cancelLabel),
            ),
            FilledButton(
              style:
                  destructive
                      ? FilledButton.styleFrom(
                        backgroundColor: AsgColors.error,
                        foregroundColor: AsgColors.textInverse,
                      )
                      : null,
              onPressed:
                  () => popOwnedModalRouteSafely<bool>(
                    dialogContext,
                    result: true,
                  ),
              child: Text(confirmLabel),
            ),
          ],
        ),
  );
  return result == true;
}
