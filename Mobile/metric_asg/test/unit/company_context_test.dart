import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

class _AuthenticatedTestAuthNotifier extends AuthStateNotifier {
  _AuthenticatedTestAuthNotifier(super.ref, AuthState initial) {
    state = initial;
  }
}

void main() {
  test(
    'BUG-MOB-002: loads memberships immediately when authState is already authenticated at provider creation',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final store = InMemorySessionStore();
      final dio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
      var callCount = 0;
      dio.httpClientAdapter = _StubAdapter((options) async {
        if (options.path == '/api/companies/me/memberships') {
          callCount++;
          return _json(200, [
            {
              'membership_id': 1,
              'company_id': 42,
              'company_name': 'Plenumsoft',
              'role': 'COMPANY_ADMIN',
              'joined_at': '2026-01-15T10:00:00Z',
            },
          ]);
        }
        return _json(404, {'detail': 'not found'});
      });
      final client = ApiClient(
        baseUri: Uri.parse('https://api.metricasg.test'),
        sessionStore: store,
        dio: dio,
        onSessionExpired: () async {},
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          sessionStoreProvider.overrideWithValue(store),
          apiClientProvider.overrideWithValue(client),
          authStateProvider.overrideWith(
            (ref) => _AuthenticatedTestAuthNotifier(
              ref,
              const AuthState(
                status: AuthStatus.authenticated,
                user: StoredUserSummary(
                  id: 7,
                  name: 'Alex',
                  email: 'alex@empresa.com',
                  role: 'USER',
                ),
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Primera lectura cuando AuthState ya estaba autenticado
      final done = Completer<CompanyContextState>();
      container.listen<CompanyContextState>(companyContextProvider, (
        prev,
        next,
      ) {
        if (!next.loading && !done.isCompleted) {
          done.complete(next);
        }
      }, fireImmediately: true);
      final initialState = container.read(companyContextProvider);
      expect(initialState.loading, isTrue);

      final loaded = await done.future.timeout(const Duration(seconds: 2));
      expect(callCount, 1);
      expect(loaded.loading, isFalse);
      expect(loaded.errorMessage, isNull);
      expect(loaded.memberships.length, 1);
      expect(loaded.selectedCompanyId, 42);
    },
  );

  test(
    'BUG-MOB-002: ignores stale membership response when auth logs out mid-request and exposes error instead of empty state',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final store = InMemorySessionStore();
      final dio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
      final responseGate = Completer<ResponseBody>();
      var failNext = false;
      dio.httpClientAdapter = _StubAdapter((options) async {
        if (failNext) {
          return _json(503, {'detail': 'Servicio temporalmente no disponible'});
        }
        return responseGate.future;
      });
      final client = ApiClient(
        baseUri: Uri.parse('https://api.metricasg.test'),
        sessionStore: store,
        dio: dio,
        onSessionExpired: () async {},
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          sessionStoreProvider.overrideWithValue(store),
          apiClientProvider.overrideWithValue(client),
          authStateProvider.overrideWith(
            (ref) => _AuthenticatedTestAuthNotifier(
              ref,
              const AuthState(
                status: AuthStatus.authenticated,
                user: StoredUserSummary(
                  id: 7,
                  name: 'Alex',
                  email: 'alex@empresa.com',
                  role: 'USER',
                ),
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(companyContextProvider);
      await Future<void>.delayed(Duration.zero);

      // Simular expiración/logout antes de que termine la petición en vuelo.
      await container.read(authStateProvider.notifier).forceExpireSession();
      responseGate.complete(
        _json(200, [
          {
            'membership_id': 1,
            'company_id': 99,
            'company_name': 'Fantasma SA',
            'role': 'AUDITOR',
            'joined_at': '2026-01-15T10:00:00Z',
          },
        ]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final afterLogout = container.read(companyContextProvider);
      expect(afterLogout.memberships, isEmpty);
      expect(afterLogout.selectedCompanyId, isNull);

      // Nuevo login con error de red debe reportar error, no falso sin empresas.
      failNext = true;
      await container
          .read(authStateProvider.notifier)
          .setAuthenticated(
            accessToken: 'tok',
            user: const StoredUserSummary(
              id: 8,
              name: 'Nuevo',
              email: 'nuevo@empresa.com',
              role: 'USER',
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final errored = container.read(companyContextProvider);
      expect(errored.loading, isFalse);
      expect(errored.errorMessage, isNotNull);
    },
  );
}
