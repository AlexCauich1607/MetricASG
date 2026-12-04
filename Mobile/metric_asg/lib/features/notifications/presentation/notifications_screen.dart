import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../data/notifications_provider.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  final Map<int, Object> _inFlightMarks = <int, Object>{};

  Future<void> _markRead(NotificationCenterItem item) async {
    if (item.isRead || _inFlightMarks.containsKey(item.id)) return;

    final container = ProviderScope.containerOf(context, listen: false);
    final initialAuth = container.read(authStateProvider);
    final scope = AsgModalOperationScope(
      isAuthenticated: initialAuth.isAuthenticated,
      userId: initialAuth.user?.id,
      authGeneration: container.read(apiClientProvider).authGeneration,
    );
    final opToken = Object();
    setState(() {
      _inFlightMarks[item.id] = opToken;
    });

    try {
      await container.read(notificationsRepositoryProvider).markAsRead(item.id);
      final currentAuth = container.read(authStateProvider);
      final currentAuthGen = container.read(apiClientProvider).authGeneration;
      if (!scope.matchesSession(
        isAuthenticated: currentAuth.isAuthenticated,
        userId: currentAuth.user?.id,
        authGeneration: currentAuthGen,
      )) {
        return;
      }
      container.invalidate(notificationCenterProvider);
      container.invalidate(unreadNotificationsCountProvider);
    } on ApiException catch (e) {
      if (!mounted) return;
      final currentAuth = container.read(authStateProvider);
      final currentAuthGen = container.read(apiClientProvider).authGeneration;
      if (scope.matchesSession(
        isAuthenticated: currentAuth.isAuthenticated,
        userId: currentAuth.user?.id,
        authGeneration: currentAuthGen,
      )) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (identical(_inFlightMarks[item.id], opToken)) {
        _inFlightMarks.remove(item.id);
        if (mounted) {
          setState(() {});
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final listAsync = ref.watch(notificationCenterProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Notificaciones')),
      body: AsgPageCanvas(
        maxWidth: 780,
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(notificationCenterProvider);
              ref.invalidate(unreadNotificationsCountProvider);
            },
            child: ListView(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              children: [
                const AsgPageHeader(
                  eyebrow: 'Centro de notificaciones',
                  title: 'Notificaciones',
                  subtitle:
                      'Consulta los recordatorios relacionados con tu actividad empresarial.',
                ),
                const SizedBox(height: AsgSpacing.lg),
                listAsync.when(
                  loading: () => const AsgSkeletonList(itemCount: 3),
                  error:
                      (err, _) => AsgUiState(
                        type: AsgUiStateType.error,
                        title: 'No se pudieron cargar las notificaciones',
                        message: err.toString(),
                        actionLabel: 'Reintentar',
                        onAction:
                            () => ref.invalidate(notificationCenterProvider),
                      ),
                  data: (items) {
                    if (items.isEmpty) {
                      return const AsgUiState(
                        type: AsgUiStateType.empty,
                        icon: Icons.notifications_none_rounded,
                        title: 'Sin notificaciones',
                        message: 'No tienes recordatorios por el momento.',
                      );
                    }

                    final unread = items.where((i) => !i.isRead).toList();
                    final read = items.where((i) => i.isRead).toList();

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (unread.isNotEmpty) ...[
                          AsgSectionHeader(
                            title: 'No leídas (${unread.length})',
                            subtitle:
                                'Pulsa una notificación pendiente para marcarla como leída.',
                          ),
                          const SizedBox(height: AsgSpacing.sm),
                          ...unread.map(
                            (item) => _NotificationCard(
                              item: item,
                              busy: _inFlightMarks.containsKey(item.id),
                              onTap: () => _markRead(item),
                            ),
                          ),
                          const SizedBox(height: AsgSpacing.md),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.all(AsgSpacing.md),
                            decoration: BoxDecoration(
                              color: AsgColors.surfaceTintBlue,
                              borderRadius: BorderRadius.circular(
                                AsgRadii.card,
                              ),
                              border: Border.all(
                                color: AsgColors.borderBlueSubtle,
                              ),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.notifications_paused_outlined,
                                  color: AsgColors.brandPrimary,
                                  size: 20,
                                ),
                                SizedBox(width: AsgSpacing.sm),
                                Expanded(
                                  child: Text(
                                    'No tienes notificaciones no leídas pendientes.',
                                    style: TextStyle(
                                      color: AsgColors.textSecondary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AsgSpacing.lg),
                        ],
                        if (read.isNotEmpty) ...[
                          AsgSectionHeader(
                            title: 'Anteriores (${read.length})',
                          ),
                          const SizedBox(height: AsgSpacing.sm),
                          ...read.map(
                            (item) => _NotificationCard(
                              item: item,
                              busy: false,
                              onTap: null,
                            ),
                          ),
                        ],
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

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.item,
    required this.busy,
    required this.onTap,
  });

  final NotificationCenterItem item;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final unread = !item.isRead;
    final dateText = DateFormat(
      'dd/MM/yyyy HH:mm',
    ).format(item.createdAt.toLocal());

    return Padding(
      padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
      child: Card(
        color: unread ? AsgColors.surfaceBlue : AsgColors.surfaceDefault,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AsgRadii.card),
          side: BorderSide(
            color: unread ? AsgColors.borderBlueSubtle : AsgColors.borderSubtle,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AsgRadii.card),
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AsgIconTile(
                      icon:
                          unread
                              ? Icons.notifications_active_outlined
                              : Icons.mark_email_read_outlined,
                      containerSize: 40,
                      iconSize: 20,
                      backgroundColor:
                          unread
                              ? AsgColors.surfaceDefault
                              : AsgColors.surfaceTintBlue,
                    ),
                    if (unread)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: AsgColors.actionSuccess,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AsgColors.surfaceDefault,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: AsgSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              style: TextStyle(
                                color: AsgColors.textPrimary,
                                fontSize: 14.5,
                                fontWeight:
                                    unread ? FontWeight.w800 : FontWeight.w700,
                              ),
                            ),
                          ),
                          if (busy) ...[
                            const SizedBox(width: AsgSpacing.sm),
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: AsgSpacing.xs),
                      Text(
                        item.message,
                        style: const TextStyle(
                          color: AsgColors.textSecondary,
                          fontSize: 13.5,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: AsgSpacing.sm),
                      Text(
                        dateText,
                        style: const TextStyle(
                          color: AsgColors.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
