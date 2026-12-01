import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/config/env.dart';
import '../network/api_client.dart';
import 'session_store.dart';
import 'temp_files_cleaner.dart';

final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

final sessionStoreProvider = Provider<SessionStorage>(
  (ref) => SecureSessionStore(),
);

final apiClientProvider = Provider<ApiClient>((ref) {
  final store = ref.watch(sessionStoreProvider);
  return ApiClient(
    baseUri: AppEnv.baseUri,
    sessionStore: store,
    onSessionExpired: () async {
      await ref.read(authStateProvider.notifier).forceExpireSession();
    },
  );
});

enum AuthStatus { initializing, unauthenticated, authenticated }

class AuthState {
  const AuthState({required this.status, this.user, this.expiredMessage});

  final AuthStatus status;
  final StoredUserSummary? user;
  final String? expiredMessage;

  bool get isAuthenticated => status == AuthStatus.authenticated;

  AuthState copyWith({
    AuthStatus? status,
    StoredUserSummary? user,
    bool clearUser = false,
    String? expiredMessage,
    bool clearExpiredMessage = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: clearUser ? null : (user ?? this.user),
      expiredMessage:
          clearExpiredMessage ? null : (expiredMessage ?? this.expiredMessage),
    );
  }
}

final authStateProvider = StateNotifierProvider<AuthStateNotifier, AuthState>((
  ref,
) {
  return AuthStateNotifier(ref);
});

class AuthStateNotifier extends StateNotifier<AuthState> {
  AuthStateNotifier(this._ref)
    : super(const AuthState(status: AuthStatus.initializing));

  final Ref _ref;

  Future<void> restoreSession() async {
    final store = _ref.read(sessionStoreProvider);
    final accessToken = await store.readAccessToken();
    final user = await store.readUserSummary();

    if (accessToken != null && accessToken.isNotEmpty && user != null) {
      state = AuthState(status: AuthStatus.authenticated, user: user);
    } else {
      await store.clearAll();
      await clearSensitiveTempFiles();
      state = const AuthState(status: AuthStatus.unauthenticated);
    }
  }

  Future<void> setAuthenticated({
    required String accessToken,
    String? refreshToken,
    required StoredUserSummary user,
  }) async {
    final store = _ref.read(sessionStoreProvider);
    await store.writeTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    await store.writeUserSummary(user);
    _ref.read(apiClientProvider).bumpGeneration();
    state = AuthState(status: AuthStatus.authenticated, user: user);
  }

  Future<void> updateUserSummary(StoredUserSummary user) async {
    final store = _ref.read(sessionStoreProvider);
    await store.writeUserSummary(user);
    if (state.isAuthenticated) {
      state = state.copyWith(user: user);
    }
  }

  Future<void> logout() async {
    final apiClient = _ref.read(apiClientProvider);
    final store = _ref.read(sessionStoreProvider);
    apiClient.beginLogout();
    try {
      if (apiClient.isConfigured) {
        try {
          await apiClient.rawDio.post<dynamic>(
            '/api/auth/logout',
            data: const <String, dynamic>{},
          );
        } catch (_) {
          // El cierre de sesión local siempre debe completarse.
        }
      }
      await store.clearAll();
      await clearSensitiveTempFiles();
      state = const AuthState(status: AuthStatus.unauthenticated);
    } finally {
      apiClient.finishLogout();
    }
  }

  Future<void> forceExpireSession() async {
    final apiClient = _ref.read(apiClientProvider);
    final store = _ref.read(sessionStoreProvider);
    apiClient.beginLogout();
    try {
      await store.clearAll();
      await clearSensitiveTempFiles();
      state = const AuthState(
        status: AuthStatus.unauthenticated,
        expiredMessage: 'Tu sesión expiró. Inicia sesión nuevamente.',
      );
    } finally {
      apiClient.finishLogout();
    }
  }

  void clearExpiredMessage() {
    if (state.expiredMessage != null) {
      state = state.copyWith(clearExpiredMessage: true);
    }
  }
}
