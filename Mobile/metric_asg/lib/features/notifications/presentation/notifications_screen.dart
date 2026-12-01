import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../data/notifications_provider.dart';

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _markRead(
    BuildContext context,
    WidgetRef ref,
    NotificationCenterItem item,
  ) async {
    if (item.isRead) return;
    try {
      await ref.read(notificationsRepositoryProvider).markAsRead(item.id);
      ref.invalidate(notificationCenterProvider);
      ref.invalidate(unreadNotificationsCountProvider);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listAsync = ref.watch(notificationCenterProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Notificaciones')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(notificationCenterProvider);
            ref.invalidate(unreadNotificationsCountProvider);
          },
          child: listAsync.when(
            loading:
                () => ListView(
                  padding: const EdgeInsets.all(AsgSpacing.lg),
                  children: const [
                    AsgUiState(
                      type: AsgUiStateType.loading,
                      title: 'Cargando notificaciones...',
                    ),
                  ],
                ),
            error:
                (err, _) => ListView(
                  padding: const EdgeInsets.all(AsgSpacing.lg),
                  children: [
                    AsgUiState(
                      type: AsgUiStateType.error,
                      title: 'No se pudieron cargar las notificaciones',
                      message: err.toString(),
                      actionLabel: 'Reintentar',
                      onAction:
                          () => ref.invalidate(notificationCenterProvider),
                    ),
                  ],
                ),
            data: (items) {
              if (items.isEmpty) {
                return ListView(
                  padding: const EdgeInsets.all(AsgSpacing.lg),
                  children: const [
                    AsgUiState(
                      type: AsgUiStateType.empty,
                      icon: Icons.notifications_none_rounded,
                      title: 'Sin notificaciones',
                      message: 'No tienes notificaciones pendientes.',
                    ),
                  ],
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(AsgSpacing.lg),
                itemCount: items.length,
                separatorBuilder:
                    (_, __) => const SizedBox(height: AsgSpacing.sm),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return Card(
                    color:
                        item.isRead
                            ? AsgColors.surfaceDefault
                            : AsgColors.surfaceBlue,
                    child: ListTile(
                      onTap: () => _markRead(context, ref, item),
                      leading: Icon(
                        item.isRead
                            ? Icons.mark_email_read_outlined
                            : Icons.notifications_active_outlined,
                        color: AsgColors.brandPrimary,
                      ),
                      title: Text(
                        item.title,
                        style: TextStyle(
                          fontWeight:
                              item.isRead ? FontWeight.w600 : FontWeight.w800,
                        ),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          Text(item.message),
                          const SizedBox(height: 4),
                          Text(
                            DateFormat(
                              'dd/MM/yyyy HH:mm',
                            ).format(item.createdAt.toLocal()),
                            style: const TextStyle(
                              fontSize: 11,
                              color: AsgColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
