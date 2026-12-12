import 'dart:async';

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
    runSerializedStorage: <T>(action) {
      return ref.read(authStateProvider.notifier).runSerializedStorage<T>(
        action,
      );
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
  Future<void> _storageChain = Future<void>.value();
  int _sessionEpoch = 0;

  Future<T> runSerializedStorage<T>(Future<T> Function() action) {
    return _runSerializedStorage(action);
  }

  Future<T> _runSerializedStorage<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _storageChain = _storageChain.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) {
          completer.complete(result);
        }
      } catch (e, st) {
        if (!completer.isCompleted) {
          completer.completeError(e, st);
        }
      }
    });
    return completer.future;
  }

  Future<void> restoreSession() {
    final epoch = ++_sessionEpoch;
    return _runSerializedStorage(() async {
      if (!mounted || _sessionEpoch != epoch) return;
      final store = _ref.read(sessionStoreProvider);

      String? accessToken;
      StoredUserSummary? user;
      var readFailed = false;
      try {
        accessToken = await store.readAccessToken();
        if (!mounted || _sessionEpoch != epoch) return;
        user = await store.readUserSummary();
      } catch (_) {
        readFailed = true;
      }

      if (!mounted || _sessionEpoch != epoch) return;

      if (!readFailed &&
          accessToken != null &&
          accessToken.isNotEmpty &&
          user != null) {
        state = AuthState(status: AuthStatus.authenticated, user: user);
        return;
      }

      try {
        await store.clearAll();
      } catch (_) {
        // Si la limpieza del almacén falla, degradar a unauthenticated para
        // evitar bloqueo indefinido en AuthStatus.initializing.
      }
      await clearSensitiveTempFiles();
      if (!mounted || _sessionEpoch != epoch) return;
      state = const AuthState(status: AuthStatus.unauthenticated);
    });
  }

  Future<void> setAuthenticated({
    required String accessToken,
    String? refreshToken,
    required StoredUserSummary user,
  }) {
    final epoch = ++_sessionEpoch;
    _ref.read(apiClientProvider).bumpGeneration();
    return _runSerializedStorage(() async {
      if (!mounted || _sessionEpoch != epoch) return;
      final store = _ref.read(sessionStoreProvider);
      await store.writeTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
      );
      if (!mounted || _sessionEpoch != epoch) return;
      await store.writeUserSummary(user);
      if (!mounted || _sessionEpoch != epoch) return;
      state = AuthState(status: AuthStatus.authenticated, user: user);
    });
  }

  Future<void> updateUserSummary(
    StoredUserSummary user, {
    int? expectedUserId,
    int? expectedAuthGeneration,
  }) {
    final apiClient = _ref.read(apiClientProvider);
    final capturedEpoch = _sessionEpoch;
    final capturedAuthGen = expectedAuthGeneration ?? apiClient.authGeneration;
    final capturedUserId = expectedUserId ?? state.user?.id;
    if (!state.isAuthenticated ||
        capturedUserId == null ||
        capturedUserId != user.id ||
        state.user?.id != capturedUserId ||
        apiClient.authGeneration != capturedAuthGen) {
      return Future<void>.value();
    }

    return _runSerializedStorage(() async {
      if (!mounted ||
          _sessionEpoch != capturedEpoch ||
          !state.isAuthenticated ||
          state.user?.id != capturedUserId ||
          apiClient.authGeneration != capturedAuthGen) {
        return;
      }
      final store = _ref.read(sessionStoreProvider);
      await store.writeUserSummary(user);
      if (!mounted ||
          _sessionEpoch != capturedEpoch ||
          !state.isAuthenticated ||
          state.user?.id != capturedUserId ||
          apiClient.authGeneration != capturedAuthGen) {
        return;
      }
      state = state.copyWith(user: user);
    });
  }

  Future<void> logout() {
    final epoch = ++_sessionEpoch;
    final apiClient = _ref.read(apiClientProvider);
    apiClient.beginLogout();
    return _runSerializedStorage(() async {
      final store = _ref.read(sessionStoreProvider);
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
        if (!mounted || _sessionEpoch != epoch) return;
        await store.clearAll();
        await clearSensitiveTempFiles();
        if (!mounted || _sessionEpoch != epoch) return;
        state = const AuthState(status: AuthStatus.unauthenticated);
      } finally {
        apiClient.finishLogout();
      }
    });
  }

  Future<void> forceExpireSession() {
    final epoch = ++_sessionEpoch;
    final apiClient = _ref.read(apiClientProvider);
    apiClient.beginLogout();
    return _runSerializedStorage(() async {
      final store = _ref.read(sessionStoreProvider);
      try {
        if (!mounted || _sessionEpoch != epoch) return;
        await store.clearAll();
        await clearSensitiveTempFiles();
        if (!mounted || _sessionEpoch != epoch) return;
        state = const AuthState(
          status: AuthStatus.unauthenticated,
          expiredMessage: 'Tu sesión expiró. Inicia sesión nuevamente.',
        );
      } finally {
        apiClient.finishLogout();
      }
    });
  }

  void clearExpiredMessage() {
    if (state.expiredMessage != null) {
      state = state.copyWith(clearExpiredMessage: true);
    }
  }
}
