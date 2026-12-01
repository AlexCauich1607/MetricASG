import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/session/auth_state.dart';

class NotificationCenterItem {
  const NotificationCenterItem({
    required this.id,
    required this.eventType,
    required this.title,
    required this.message,
    required this.createdAt,
    this.companyId,
    this.resourceType,
    this.resourceId,
    this.readAt,
  });

  final int id;
  final String eventType;
  final String title;
  final String message;
  final int? companyId;
  final String? resourceType;
  final int? resourceId;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get isRead => readAt != null;

  factory NotificationCenterItem.fromJson(Map<String, dynamic> json) {
    return NotificationCenterItem(
      id: (json['id'] as num).toInt(),
      eventType: (json['event_type'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      message: (json['message'] as String?) ?? '',
      companyId: (json['company_id'] as num?)?.toInt(),
      resourceType: json['resource_type'] as String?,
      resourceId: (json['resource_id'] as num?)?.toInt(),
      createdAt: DateTime.parse(json['created_at'] as String),
      readAt:
          json['read_at'] != null
              ? DateTime.tryParse(json['read_at'] as String)
              : null,
    );
  }
}

final notificationsRepositoryProvider = Provider<NotificationsRepository>((
  ref,
) {
  return NotificationsRepository(ref.watch(apiClientProvider));
});

final unreadNotificationsCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final auth = ref.watch(authStateProvider);
  if (!auth.isAuthenticated) return 0;

  final apiClient = ref.watch(apiClientProvider);
  final cancelToken = apiClient.createCancelToken();
  ref.onDispose(() {
    cancelToken.cancel('Unread count disposed');
    apiClient.releaseCancelToken(cancelToken);
  });

  return ref
      .read(notificationsRepositoryProvider)
      .getUnreadCount(cancelToken: cancelToken);
});

final notificationCenterProvider =
    FutureProvider.autoDispose<List<NotificationCenterItem>>((ref) async {
      final auth = ref.watch(authStateProvider);
      if (!auth.isAuthenticated) return const [];

      final apiClient = ref.watch(apiClientProvider);
      final cancelToken = apiClient.createCancelToken();
      ref.onDispose(() {
        cancelToken.cancel('Notification center disposed');
        apiClient.releaseCancelToken(cancelToken);
      });

      return ref
          .read(notificationsRepositoryProvider)
          .listCenter(cancelToken: cancelToken);
    });

class NotificationsRepository {
  NotificationsRepository(this._client);

  final ApiClient _client;

  Future<int> getUnreadCount({CancelToken? cancelToken}) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/notifications/me/unread-count',
      cancelToken: cancelToken,
    );
    return (response.data?['unread_count'] as num?)?.toInt() ?? 0;
  }

  Future<List<NotificationCenterItem>> listCenter({
    int limit = 20,
    int offset = 0,
    CancelToken? cancelToken,
  }) async {
    final response = await _client.get<List<dynamic>>(
      '/api/notifications/me/center',
      queryParameters: {'limit': limit, 'offset': offset},
      cancelToken: cancelToken,
    );
    return (response.data ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(NotificationCenterItem.fromJson)
        .toList();
  }

  Future<NotificationCenterItem> markAsRead(int notificationId) async {
    final response = await _client.patch<Map<String, dynamic>>(
      '/api/notifications/me/$notificationId/read',
    );
    return NotificationCenterItem.fromJson(
      response.data ?? const <String, dynamic>{},
    );
  }
}
