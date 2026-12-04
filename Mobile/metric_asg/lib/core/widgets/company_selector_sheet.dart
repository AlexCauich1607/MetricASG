import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/asg_tokens.dart';
import '../../features/company/presentation/company_screen.dart';
import '../network/api_exception.dart';
import '../session/auth_state.dart';
import '../session/company_context.dart';
import 'app_dialog.dart';

/// Abre el selector empresarial institucional sobre el navegador raíz con
/// barrera [AsgColors.backdropScrim] y bloqueo dinámico de arrastre, barrera y
/// navegación Atrás durante operaciones asíncronas pendientes.
Future<void> showCompanySelectorSheet(BuildContext context) {
  final rootNavigator = Navigator.of(context, rootNavigator: true);
  final localizations = MaterialLocalizations.of(context);
  final dismissalLocked = ValueNotifier<bool>(false);

  return rootNavigator.push<void>(
    _GuardableModalBottomSheetRoute<void>(
      dismissalLocked: dismissalLocked,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: rootNavigator.context,
      ),
      barrierLabel: localizations.scrimLabel,
      barrierOnTapHint: localizations.scrimOnTapHint(
        localizations.bottomSheetLabel,
      ),
      backgroundColor: AsgColors.surfaceDefault,
      modalBarrierColor: AsgColors.backdropScrim,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      showDragHandle: true,
      builder: (_) => _CompanySelectorSheet(dismissalLocked: dismissalLocked),
    ),
  );
}

/// Ruta de ModalBottomSheet con bloqueo dinámico real de cierre exterior
/// (`barrierDismissible`), arrastre descendente (`enableDrag` y manija de
/// arrastre) y callback `onClosing` durante operaciones pendientes, preservando
/// todos los mecanismos de cierre nativos en reposo.
class _GuardableModalBottomSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _GuardableModalBottomSheetRoute({
    required this.dismissalLocked,
    required super.builder,
    super.capturedThemes,
    super.barrierLabel,
    super.barrierOnTapHint,
    super.backgroundColor,
    super.modalBarrierColor,
    super.isDismissible = true,
    super.enableDrag = true,
    super.showDragHandle,
    required super.isScrollControlled,
  });

  final ValueNotifier<bool> dismissalLocked;

  @override
  void install() {
    super.install();
    dismissalLocked.addListener(_handleLockChanged);
  }

  @override
  void dispose() {
    dismissalLocked.removeListener(_handleLockChanged);
    dismissalLocked.dispose();
    super.dispose();
  }

  void _handleLockChanged() {
    changedInternalState();
  }

  @override
  bool get barrierDismissible => !dismissalLocked.value && isDismissible;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final localizations = MaterialLocalizations.of(context);
    final routeLabel = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => '',
      TargetPlatform.android ||
      TargetPlatform.fuchsia ||
      TargetPlatform.linux ||
      TargetPlatform.windows => localizations.dialogLabel,
    };

    final sheetContent = Builder(builder: builder);
    final content = DisplayFeatureSubScreen(
      anchorPoint: anchorPoint,
      child: ValueListenableBuilder<bool>(
        valueListenable: dismissalLocked,
        child: sheetContent,
        builder: (context, locked, child) {
          final sheetTheme = Theme.of(context).bottomSheetTheme;
          final effectiveColor =
              backgroundColor ??
              sheetTheme.modalBackgroundColor ??
              sheetTheme.backgroundColor;
          final effectiveConstraints =
              constraints ??
              sheetTheme.constraints ??
              const BoxConstraints(maxWidth: 640);
          final hasVisualHandle = showDragHandle ?? false;

          final sheet = BottomSheet(
            animationController: controller,
            onClosing: () {
              if (!dismissalLocked.value && isCurrent) {
                navigator?.pop();
              }
            },
            builder: (sheetContext) {
              if (!hasVisualHandle) {
                return child!;
              }
              // Estructura de árbol estable en reposo y bloqueado para no
              // recrear el State de _CompanySelectorSheet ni activar el
              // GestureDetector interno del _DragHandle de Flutter cuando
              // enableDrag es false.
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ExcludeSemantics(
                    child: SizedBox(
                      height: kMinInteractiveDimension,
                      child: Center(
                        child: Container(
                          width: 32,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Theme.of(sheetContext)
                                .colorScheme
                                .onSurfaceVariant
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Flexible(child: child!),
                ],
              );
            },
            backgroundColor: effectiveColor,
            elevation: elevation ?? sheetTheme.modalElevation,
            shape: shape ?? sheetTheme.shape,
            clipBehavior: clipBehavior ?? sheetTheme.clipBehavior,
            constraints: effectiveConstraints,
            enableDrag: !locked && enableDrag,
            showDragHandle: false,
          );

          return AnimatedBuilder(
            animation: animation,
            child: sheet,
            builder: (context, child) {
              final curvedValue = Curves.decelerate.transform(animation.value);
              return Semantics(
                scopesRoute: true,
                namesRoute: true,
                label: routeLabel,
                explicitChildNodes: true,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionalTranslation(
                    translation: Offset(0, 1 - curvedValue),
                    child: child,
                  ),
                ),
              );
            },
          );
        },
      ),
    );

    final bottomSheet = MediaQuery.removePadding(
      context: context,
      removeTop: true,
      child: content,
    );
    return capturedThemes?.wrap(bottomSheet) ?? bottomSheet;
  }
}

class _CompanySelectorSheet extends ConsumerStatefulWidget {
  const _CompanySelectorSheet({required this.dismissalLocked});

  final ValueNotifier<bool> dismissalLocked;

  @override
  ConsumerState<_CompanySelectorSheet> createState() =>
      _CompanySelectorSheetState();
}

enum _ChildDialogPhase {
  idle,
  routeOpen,
  writePending,
  reconcilingAfterRouteRemoval,
}

class _CompanySelectorSheetState extends ConsumerState<_CompanySelectorSheet>
    with AsgModalRouteLifecycleMixin<_CompanySelectorSheet, void> {
  int _childOperationSeq = 0;
  int? _activeChildOperationId;
  _ChildDialogPhase _childPhase = _ChildDialogPhase.idle;
  bool _childRouteDisposed = false;
  int? _pendingPostRemoveCompanyId;
  String? _actionError;
  int? _pendingPreferredCompanyId;
  AsgModalOperationScope? _pendingReloadScope;

  bool get _hasActiveChildOperation => _childPhase != _ChildDialogPhase.idle;
  bool get _hasPendingPostWriteReload => _pendingPreferredCompanyId != null;
  bool get _isLocked => _hasActiveChildOperation || isModalInteractionLocked;
  bool get _shouldBlockDismissal =>
      _hasActiveChildOperation || shouldBlockModalDismissal;

  void _syncDismissalLock() {
    final nextLocked = _shouldBlockDismissal;
    if (widget.dismissalLocked.value != nextLocked) {
      widget.dismissalLocked.value = nextLocked;
    }
  }

  AsgModalOperationScope _captureScope(ProviderContainer container) {
    final auth = container.read(authStateProvider);
    final apiClient = container.read(apiClientProvider);
    final company = container.read(companyContextProvider);
    return AsgModalOperationScope(
      isAuthenticated: auth.isAuthenticated,
      userId: auth.user?.id,
      authGeneration: apiClient.authGeneration,
      companyId: company.selectedCompanyId,
    );
  }

  Future<void> _selectCompany(int companyId) async {
    if (_hasActiveChildOperation ||
        _hasPendingPostWriteReload ||
        !beginModalWrite()) {
      return;
    }
    final companyNotifier = ref.read(companyContextProvider.notifier);
    setState(() {
      _actionError = null;
    });
    _syncDismissalLock();

    try {
      final switched = await companyNotifier.selectCompany(companyId);
      if (switched) {
        final status = completeOwnedModalRoute(null);
        if (mounted) {
          setState(() {});
          if (status != AsgModalRouteCompletionStatus.poppedImmediately) {
            _syncDismissalLock();
          }
        }
        return;
      }

      markModalWriteRecoverableError();
      if (mounted) {
        final lockedByEval =
            ref.read(companyContextProvider).lockedByEvaluation;
        setState(() {
          _actionError =
              lockedByEval
                  ? null
                  : 'No fue posible seleccionar la empresa solicitada.';
        });
        _syncDismissalLock();
      }
    } on ApiException catch (e) {
      markModalWriteRecoverableError();
      if (mounted) {
        setState(() {
          _actionError = e.message;
        });
        _syncDismissalLock();
      }
    } catch (_) {
      markModalWriteRecoverableError();
      if (mounted) {
        setState(() {
          _actionError =
              'No fue posible cambiar de empresa. Intenta nuevamente.';
        });
        _syncDismissalLock();
      }
    }
  }

  void _handleChildDialogDisposed(int operationId) {
    if (operationId != _activeChildOperationId) return;
    _childRouteDisposed = true;
    // Si ya inició una escritura remota o una reconciliación tras remover la
    // ruta, mantener bloqueado el selector hasta que finalice definitivamente.
    if (_childPhase != _ChildDialogPhase.routeOpen) {
      return;
    }
    Future.microtask(() {
      if (!mounted ||
          operationId != _activeChildOperationId ||
          _childPhase != _ChildDialogPhase.routeOpen) {
        return;
      }
      setState(() {
        _activeChildOperationId = null;
        _childPhase = _ChildDialogPhase.idle;
      });
      _syncDismissalLock();
    });
  }

  void _handleChildWriteStarted(int operationId) {
    if (operationId != _activeChildOperationId) return;
    if (mounted) {
      setState(() {
        _childPhase = _ChildDialogPhase.writePending;
        _actionError = null;
      });
    } else {
      _childPhase = _ChildDialogPhase.writePending;
    }
    _syncDismissalLock();
  }

  void _handleChildWriteFailed(int operationId) {
    if (operationId != _activeChildOperationId) return;
    if (_childRouteDisposed) {
      if (mounted) {
        setState(() {
          _activeChildOperationId = null;
          _childPhase = _ChildDialogPhase.idle;
          _actionError = 'La operación empresarial no pudo completarse.';
        });
        _syncDismissalLock();
      } else {
        _activeChildOperationId = null;
        _childPhase = _ChildDialogPhase.idle;
      }
      return;
    }
    if (mounted) {
      setState(() {
        _childPhase = _ChildDialogPhase.routeOpen;
      });
      _syncDismissalLock();
    } else {
      _childPhase = _ChildDialogPhase.routeOpen;
    }
  }

  void _handleChildWriteSucceeded(int operationId, int targetCompanyId) {
    if (operationId != _activeChildOperationId) return;
    _pendingPostRemoveCompanyId = targetCompanyId;
    if (_childRouteDisposed) {
      if (mounted) {
        setState(() {
          _childPhase = _ChildDialogPhase.reconcilingAfterRouteRemoval;
        });
      } else {
        _childPhase = _ChildDialogPhase.reconcilingAfterRouteRemoval;
      }
      _syncDismissalLock();
    }
  }

  void _handleChildReconcileFinished(
    int operationId,
    ProviderContainer container,
    AsgModalOperationScope scope,
  ) {
    if (operationId != _activeChildOperationId) return;
    final reconciledId = _pendingPostRemoveCompanyId;
    _pendingPostRemoveCompanyId = null;
    try {
      final currentAuth = container.read(authStateProvider);
      final currentAuthGen = container.read(apiClientProvider).authGeneration;
      final sameSession = scope.matchesSession(
        isAuthenticated: currentAuth.isAuthenticated,
        userId: currentAuth.user?.id,
        authGeneration: currentAuthGen,
      );
      if (sameSession) {
        final reloadError = container.read(companyContextProvider).errorMessage;
        if (reloadError != null && reconciledId != null) {
          _pendingPreferredCompanyId = reconciledId;
          _pendingReloadScope = scope;
        }
      } else {
        _pendingPreferredCompanyId = null;
        _pendingReloadScope = null;
      }
    } on StateError {
      // Contenedor liberado externamente.
    }
    if (mounted) {
      setState(() {
        _activeChildOperationId = null;
        _childPhase = _ChildDialogPhase.idle;
      });
      _syncDismissalLock();
    } else {
      _activeChildOperationId = null;
      _childPhase = _ChildDialogPhase.idle;
    }
  }

  Future<void> _openCreateCompany() async {
    await _runCompanyCreationOrInviteFlow(
      ({
        required onRouteDisposed,
        required onWriteStarted,
        required onWriteFailed,
        required onWriteSucceeded,
        required onReconcileFinished,
      }) => showAppFormDialog<int>(
        context: context,
        onRouteDisposed: onRouteDisposed,
        builder:
            (_) => CreateCompanyDialog(
              onWriteStarted: onWriteStarted,
              onWriteFailed: onWriteFailed,
              onWriteSucceeded: onWriteSucceeded,
              onReconcileFinished: onReconcileFinished,
            ),
      ),
    );
  }

  Future<void> _openAcceptInvitation() async {
    await _runCompanyCreationOrInviteFlow(
      ({
        required onRouteDisposed,
        required onWriteStarted,
        required onWriteFailed,
        required onWriteSucceeded,
        required onReconcileFinished,
      }) => showAppFormDialog<int>(
        context: context,
        onRouteDisposed: onRouteDisposed,
        builder:
            (_) => AcceptInvitationDialog(
              onWriteStarted: onWriteStarted,
              onWriteFailed: onWriteFailed,
              onWriteSucceeded: onWriteSucceeded,
              onReconcileFinished: onReconcileFinished,
            ),
      ),
    );
  }

  Future<void> _runCompanyCreationOrInviteFlow(
    Future<int?> Function({
      required VoidCallback onRouteDisposed,
      required VoidCallback onWriteStarted,
      required VoidCallback onWriteFailed,
      required ValueChanged<int> onWriteSucceeded,
      required VoidCallback onReconcileFinished,
    })
    openDialog,
  ) async {
    if (_isLocked || _hasPendingPostWriteReload) return;
    final operationId = ++_childOperationSeq;
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _captureScope(container);

    setState(() {
      _activeChildOperationId = operationId;
      _childPhase = _ChildDialogPhase.routeOpen;
      _childRouteDisposed = false;
      _pendingPostRemoveCompanyId = null;
      _actionError = null;
    });
    _syncDismissalLock();

    int? targetCompanyId;
    try {
      targetCompanyId = await openDialog(
        onRouteDisposed: () => _handleChildDialogDisposed(operationId),
        onWriteStarted: () => _handleChildWriteStarted(operationId),
        onWriteFailed: () => _handleChildWriteFailed(operationId),
        onWriteSucceeded: (id) => _handleChildWriteSucceeded(operationId, id),
        onReconcileFinished:
            () => _handleChildReconcileFinished(operationId, container, scope),
      );
    } catch (_) {
      if (operationId != _activeChildOperationId) return;
      _pendingPostRemoveCompanyId = null;
      if (mounted) {
        setState(() {
          _activeChildOperationId = null;
          _childPhase = _ChildDialogPhase.idle;
          _actionError = 'No fue posible abrir el formulario empresarial.';
        });
        _syncDismissalLock();
      }
      return;
    }

    if (operationId != _activeChildOperationId) return;

    if (targetCompanyId == null) {
      if (_childPhase == _ChildDialogPhase.routeOpen) {
        if (mounted) {
          setState(() {
            _activeChildOperationId = null;
            _childPhase = _ChildDialogPhase.idle;
          });
          _syncDismissalLock();
        } else {
          _activeChildOperationId = null;
          _childPhase = _ChildDialogPhase.idle;
        }
      }
      return;
    }

    _pendingPostRemoveCompanyId = null;
    _pendingPreferredCompanyId = targetCompanyId;
    _pendingReloadScope = scope;

    if (mounted) {
      setState(() {
        _activeChildOperationId = null;
        _childPhase = _ChildDialogPhase.idle;
      });
    } else {
      _activeChildOperationId = null;
      _childPhase = _ChildDialogPhase.idle;
    }

    await _executePostWriteReload(
      container: container,
      preferredCompanyId: targetCompanyId,
      scope: scope,
    );
  }

  Future<void> _retryPendingPostWriteReload() async {
    final preferredId = _pendingPreferredCompanyId;
    final scope = _pendingReloadScope;
    if (_hasActiveChildOperation || preferredId == null || scope == null) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    if (mounted) {
      setState(() {
        _actionError = null;
      });
    }
    await _executePostWriteReload(
      container: container,
      preferredCompanyId: preferredId,
      scope: scope,
    );
  }

  Future<void> _executePostWriteReload({
    required ProviderContainer container,
    required int preferredCompanyId,
    required AsgModalOperationScope scope,
  }) async {
    if (!beginModalWrite()) {
      _syncDismissalLock();
      return;
    }
    if (mounted) {
      setState(() {});
    }
    _syncDismissalLock();

    final companyNotifier = container.read(companyContextProvider.notifier);

    try {
      final currentAuth = container.read(authStateProvider);
      final currentAuthGen = container.read(apiClientProvider).authGeneration;
      if (!scope.matchesSession(
        isAuthenticated: currentAuth.isAuthenticated,
        userId: currentAuth.user?.id,
        authGeneration: currentAuthGen,
      )) {
        _pendingPreferredCompanyId = null;
        _pendingReloadScope = null;
        markModalWriteRecoverableError();
        if (mounted) {
          setState(() {
            _actionError =
                'La sesión cambió antes de poder actualizar tus empresas.';
          });
          _syncDismissalLock();
        }
        return;
      }

      await companyNotifier.loadMemberships(
        preferredCompanyId: preferredCompanyId,
      );

      final reloadError = container.read(companyContextProvider).errorMessage;
      if (reloadError != null) {
        // Conserva el identificador preferente y la hoja abierta para permitir
        // reintentar únicamente la recarga sin repetir la escritura.
        markModalWriteRecoverableError();
        if (mounted) {
          setState(() {});
          _syncDismissalLock();
        }
        return;
      }

      _pendingPreferredCompanyId = null;
      _pendingReloadScope = null;
      final status = completeOwnedModalRoute(null);
      if (mounted) {
        setState(() {});
        if (status != AsgModalRouteCompletionStatus.poppedImmediately) {
          _syncDismissalLock();
        }
      }
    } on ApiException catch (e) {
      markModalWriteRecoverableError();
      if (mounted) {
        setState(() {
          _actionError = e.message;
        });
        _syncDismissalLock();
      }
    } catch (_) {
      markModalWriteRecoverableError();
      if (mounted) {
        setState(() {
          _actionError =
              'No se pudieron actualizar tus empresas. Intenta nuevamente.';
        });
        _syncDismissalLock();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final companyState = ref.watch(companyContextProvider);
    final effectiveError = companyState.errorMessage ?? _actionError;
    final showProviderRetry = companyState.errorMessage != null;

    return PopScope(
      canPop: !_shouldBlockDismissal,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AsgSpacing.lg,
            0,
            AsgSpacing.lg,
            AsgSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Seleccionar empresa',
                style: TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (isModalSubmitting) ...[
                const SizedBox(height: AsgSpacing.sm),
                Semantics(
                  liveRegion: true,
                  label: 'Actualizando contexto empresarial',
                  child: const LinearProgressIndicator(
                    minHeight: 2,
                    color: AsgColors.brandPrimary,
                    backgroundColor: AsgColors.trackBackground,
                  ),
                ),
              ],
              const SizedBox(height: AsgSpacing.sm),
              if (companyState.lockedByEvaluation)
                Container(
                  padding: const EdgeInsets.all(AsgSpacing.md),
                  decoration: BoxDecoration(
                    color: AsgColors.warningSurface,
                    borderRadius: BorderRadius.circular(AsgRadii.sm),
                  ),
                  child: const Text(
                    'Finaliza o sal de la evaluación activa antes de cambiar de empresa.',
                    style: TextStyle(
                      color: AsgColors.warning,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else ...[
                if (effectiveError != null) ...[
                  Semantics(
                    liveRegion: true,
                    container: true,
                    child: Container(
                      padding: const EdgeInsets.all(AsgSpacing.md),
                      decoration: BoxDecoration(
                        color: AsgColors.errorSurface,
                        borderRadius: BorderRadius.circular(AsgRadii.sm),
                        border: Border.all(color: AsgColors.error),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: AsgColors.error,
                            size: 20,
                          ),
                          const SizedBox(width: AsgSpacing.sm),
                          Expanded(
                            child: Text(
                              effectiveError,
                              style: const TextStyle(
                                color: AsgColors.error,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (showProviderRetry || _hasPendingPostWriteReload)
                            TextButton(
                              onPressed:
                                  (_isLocked || companyState.loading)
                                      ? null
                                      : () {
                                        if (_hasPendingPostWriteReload) {
                                          _retryPendingPostWriteReload();
                                        } else {
                                          setState(() => _actionError = null);
                                          ref
                                              .read(
                                                companyContextProvider.notifier,
                                              )
                                              .loadMemberships();
                                        }
                                      },
                              child: const Text('Reintentar'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AsgSpacing.md),
                ],
                if (companyState.loading && companyState.memberships.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AsgSpacing.md),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AsgColors.brandPrimary,
                          ),
                        ),
                        SizedBox(width: AsgSpacing.md),
                        Expanded(
                          child: Text(
                            'Cargando empresas...',
                            style: TextStyle(color: AsgColors.textMuted),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (companyState.memberships.isEmpty &&
                    effectiveError == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AsgSpacing.md),
                    child: Text(
                      'Todavía no perteneces a ninguna empresa activa.',
                      style: TextStyle(color: AsgColors.textMuted),
                    ),
                  )
                else if (companyState.memberships.isNotEmpty)
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: companyState.memberships.length,
                      separatorBuilder:
                          (_, __) => const SizedBox(height: AsgSpacing.sm),
                      itemBuilder: (context, index) {
                        final item = companyState.memberships[index];
                        final selected =
                            item.companyId == companyState.selectedCompanyId;

                        return Material(
                          color:
                              selected
                                  ? AsgColors.surfaceBlue
                                  : AsgColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(AsgRadii.card),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(AsgRadii.card),
                            onTap:
                                (_isLocked || _hasPendingPostWriteReload)
                                    ? null
                                    : () => _selectCompany(item.companyId),
                            child: Padding(
                              padding: const EdgeInsets.all(AsgSpacing.md),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.business_rounded,
                                    color:
                                        selected
                                            ? AsgColors.brandPrimary
                                            : AsgColors.textMuted,
                                  ),
                                  const SizedBox(width: AsgSpacing.md),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.companyName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: AsgColors.textPrimary,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.role.label,
                                          style: const TextStyle(
                                            color: AsgColors.textMuted,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (selected)
                                    const Icon(
                                      Icons.check_circle_rounded,
                                      color: AsgColors.brandPrimary,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: AsgSpacing.md),
                const Divider(height: 1),
                const SizedBox(height: AsgSpacing.md),
                Wrap(
                  spacing: AsgSpacing.sm,
                  runSpacing: AsgSpacing.sm,
                  children: [
                    OutlinedButton.icon(
                      onPressed:
                          (_isLocked || _hasPendingPostWriteReload)
                              ? null
                              : _openCreateCompany,
                      icon: const Icon(Icons.add_business_outlined, size: 18),
                      label: const Text('Crear empresa'),
                    ),
                    OutlinedButton.icon(
                      onPressed:
                          (_isLocked || _hasPendingPostWriteReload)
                              ? null
                              : _openAcceptInvitation,
                      icon: const Icon(
                        Icons.mark_email_read_outlined,
                        size: 18,
                      ),
                      label: const Text('Ingresar invitación'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
