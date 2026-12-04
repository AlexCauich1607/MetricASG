import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/cookie_parser.dart';
import '../../../core/session/auth_state.dart';
import '../models/auth_models.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.watch(apiClientProvider));
});

final userProfileProvider = FutureProvider.autoDispose<UserProfile>((
  ref,
) async {
  final auth = ref.watch(authStateProvider);
  if (!auth.isAuthenticated) {
    throw StateError('Not authenticated');
  }
  return ref.watch(authRepositoryProvider).getProfile();
});

class AuthRepository {
  AuthRepository(this._client);

  final ApiClient _client;

  Future<LoginResult> login({
    required String email,
    required String password,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/auth/login',
      data: {'email': email.trim(), 'password': password},
    );

    final data = response.data ?? const <String, dynamic>{};
    final user = (data['user'] as Map<String, dynamic>?) ?? const {};
    final accessToken = (data['access_token'] as String?) ?? '';
    final refreshToken = extractCookieValue(
      response.headers.map['set-cookie'],
      'refresh_token',
    );

    return LoginResult(
      accessToken: accessToken,
      refreshToken: refreshToken,
      userId: (user['id'] as num).toInt(),
      name: (user['name'] as String?) ?? '',
      email: (user['email'] as String?) ?? email.trim(),
      role: (user['role'] as String?) ?? 'user',
      profilePhoto: user['profile_photo'] as String?,
    );
  }

  Future<UserProfile> register({
    required String name,
    required String lastname,
    required String position,
    required String email,
    required String phone,
    required String password,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/auth/register',
      data: {
        'name': name.trim(),
        'lastname': lastname.trim(),
        'position': position.trim(),
        'email': email.trim(),
        'phone': phone.trim(),
        'password': password,
      },
    );
    return UserProfile.fromJson(response.data ?? const <String, dynamic>{});
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _client.post<Map<String, dynamic>>(
      '/api/auth/change-password',
      data: {'bf_password': currentPassword, 'new_password': newPassword},
    );
  }

  Future<UserProfile> getProfile({CancelToken? cancelToken}) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/api/users/profile/me',
      cancelToken: cancelToken,
    );
    return UserProfile.fromJson(response.data ?? const <String, dynamic>{});
  }

  Future<UserProfile> updateProfile({
    String? name,
    String? lastname,
    String? position,
    bool clearPosition = false,
    String? phone,
    bool clearPhone = false,
    String? profilePhoto,
  }) async {
    final payload = <String, dynamic>{
      if (name != null) 'name': name.trim(),
      if (lastname != null) 'lastname': lastname.trim(),
      if (clearPosition)
        'position': null
      else if (position != null)
        'position': position.trim(),
      if (clearPhone)
        'phone': null
      else if (phone != null)
        'phone': phone.trim(),
      if (profilePhoto != null) 'profile_photo': profilePhoto,
    };
    final response = await _client.put<Map<String, dynamic>>(
      '/api/users/profile/me',
      data: payload,
    );
    return UserProfile.fromJson(response.data ?? const <String, dynamic>{});
  }
}
