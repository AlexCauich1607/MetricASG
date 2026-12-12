import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';

class _MockFlutterSecureStorage extends Mock implements FlutterSecureStorage {}

class _ControllableSessionStore implements SessionStorage {
  String? accessToken;
  String? refreshToken;
  StoredUserSummary? userSummary;

  int clearAllCalls = 0;
  Object? readAccessTokenError;
  Object? readUserSummaryError;
  Object? clearAllError;

  Completer<String?>? readAccessTokenCompleter;
  Completer<void>? readAccessTokenStarted;
  Completer<void>? clearAllCompleter;
  Completer<void>? clearAllStarted;

  @override
  Future<String?> readAccessToken() async {
    if (readAccessTokenCompleter != null) {
      readAccessTokenStarted?.complete();
      return readAccessTokenCompleter!.future;
    }
    if (readAccessTokenError != null) {
      throw readAccessTokenError!;
    }
    return accessToken;
  }

  @override
  Future<String?> readRefreshToken() async => refreshToken;

  @override
  Future<StoredUserSummary?> readUserSummary() async {
    if (readUserSummaryError != null) {
      throw readUserSummaryError!;
    }
    return userSummary;
  }

  @override
  Future<void> writeTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    this.accessToken = accessToken;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      this.refreshToken = refreshToken;
    }
  }

  @override
  Future<void> writeUserSummary(StoredUserSummary user) async {
    userSummary = user;
  }

  @override
  Future<void> clearAll() async {
    clearAllCalls++;
    if (clearAllCompleter != null) {
      clearAllStarted?.complete();
      await clearAllCompleter!.future;
    }
    if (clearAllError != null) {
      throw clearAllError!;
    }
    accessToken = null;
    refreshToken = null;
    userSummary = null;
  }
}

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.handler);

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

ResponseBody _jsonResponse(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

ProviderContainer _createAuthContainer({
  required SessionStorage store,
  SharedPreferences? prefs,
  HttpClientAdapter? adapter,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
  if (adapter != null) {
    dio.httpClientAdapter = adapter;
  } else {
    dio.httpClientAdapter = _StubHttpAdapter(
      (options) async => _jsonResponse(404, {'detail': 'not mocked'}),
    );
  }

  return ProviderContainer(
    overrides: [
      if (prefs != null) sharedPreferencesProvider.overrideWithValue(prefs),
      sessionStoreProvider.overrideWithValue(store),
      apiClientProvider.overrideWith((ref) {
        return ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          dio: dio,
          onSessionExpired: () async {
            await ref.read(authStateProvider.notifier).forceExpireSession();
          },
          runSerializedStorage: <T>(action) {
            return ref
                .read(authStateProvider.notifier)
                .runSerializedStorage<T>(action);
          },
        );
      }),
    ],
  );
}

const _userA = StoredUserSummary(
  id: 101,
  name: 'Usuario A',
  email: 'a@metricasg.test',
  role: 'ASG_MANAGER',
);

const _userB = StoredUserSummary(
  id: 202,
  name: 'Usuario B',
  email: 'b@metricasg.test',
  role: 'COMPANY_ADMIN',
);

void main() {
  group('A. SecureSessionStore contract (mocked FlutterSecureStorage)', () {
    late _MockFlutterSecureStorage mockStorage;
    late SecureSessionStore store;

    setUp(() {
      mockStorage = _MockFlutterSecureStorage();
      store = SecureSessionStore(storage: mockStorage);
    });

    test('writes and reads access and refresh tokens via storage', () async {
      when(
        () => mockStorage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => mockStorage.read(key: 'asg_access_token'),
      ).thenAnswer((_) async => 'tok-access-1');
      when(
        () => mockStorage.read(key: 'asg_refresh_token'),
      ).thenAnswer((_) async => 'tok-refresh-1');

      await store.writeTokens(
        accessToken: 'tok-access-1',
        refreshToken: 'tok-refresh-1',
      );

      verify(
        () => mockStorage.write(key: 'asg_access_token', value: 'tok-access-1'),
      ).called(1);
      verify(
        () => mockStorage.write(
          key: 'asg_refresh_token',
          value: 'tok-refresh-1',
        ),
      ).called(1);

      expect(await store.readAccessToken(), 'tok-access-1');
      expect(await store.readRefreshToken(), 'tok-refresh-1');
    });

    test('writes and reads StoredUserSummary JSON', () async {
      String? savedJson;
      when(
        () => mockStorage.write(
          key: 'asg_user_summary',
          value: any(named: 'value'),
        ),
      ).thenAnswer((invocation) async {
        savedJson = invocation.namedArguments[#value] as String?;
      });
      when(
        () => mockStorage.read(key: 'asg_user_summary'),
      ).thenAnswer((_) async => savedJson);

      await store.writeUserSummary(_userA);
      final restored = await store.readUserSummary();

      expect(restored, isNotNull);
      expect(restored!.id, _userA.id);
      expect(restored.name, _userA.name);
      expect(restored.email, _userA.email);
      expect(restored.role, _userA.role);
    });

    test('returns null when stored user summary JSON is invalid', () async {
      when(
        () => mockStorage.read(key: 'asg_user_summary'),
      ).thenAnswer((_) async => '{invalid-json');

      expect(await store.readUserSummary(), isNull);
    });

    test('clearAll deletes all session keys', () async {
      when(
        () => mockStorage.delete(key: any(named: 'key')),
      ).thenAnswer((_) async {});

      await store.clearAll();

      verify(() => mockStorage.delete(key: 'asg_access_token')).called(1);
      verify(() => mockStorage.delete(key: 'asg_refresh_token')).called(1);
      verify(() => mockStorage.delete(key: 'asg_user_summary')).called(1);
    });

    test('propagates PlatformException on storage read/delete failure', () async {
      when(() => mockStorage.read(key: 'asg_access_token')).thenAnswer(
        (_) async => throw PlatformException(
          code: 'KEYSTORE_ERROR',
          message: 'Key invalidated',
        ),
      );
      when(() => mockStorage.delete(key: any(named: 'key'))).thenAnswer(
        (_) async => throw PlatformException(
          code: 'KEYSTORE_ERROR',
          message: 'Delete failed',
        ),
      );

      await expectLater(
        store.readAccessToken(),
        throwsA(isA<PlatformException>()),
      );
      await expectLater(
        store.clearAll(),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('B. AuthStateNotifier.restoreSession()', () {
    test('nominal restoration transitions to authenticated with user', () async {
      final store = _ControllableSessionStore()
        ..accessToken = 'valid-token'
        ..userSummary = _userA;
      final container = _createAuthContainer(store: store);
      addTearDown(container.dispose);

      expect(
        container.read(authStateProvider).status,
        AuthStatus.initializing,
      );

      await container.read(authStateProvider.notifier).restoreSession();

      final auth = container.read(authStateProvider);
      expect(auth.status, AuthStatus.authenticated);
      expect(auth.user?.id, _userA.id);
      expect(auth.user?.email, _userA.email);
      expect(store.clearAllCalls, 0);
    });

    test('missing access token clears storage and transitions to unauthenticated', () async {
      final store = _ControllableSessionStore()
        ..accessToken = null
        ..userSummary = _userA;
      final container = _createAuthContainer(store: store);
      addTearDown(container.dispose);

      await container.read(authStateProvider.notifier).restoreSession();

      final auth = container.read(authStateProvider);
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.user, isNull);
      expect(store.clearAllCalls, 1);
      expect(store.userSummary, isNull);
    });

    test('missing user summary clears storage and transitions to unauthenticated', () async {
      final store = _ControllableSessionStore()
        ..accessToken = 'valid-token'
        ..userSummary = null;
      final container = _createAuthContainer(store: store);
      addTearDown(container.dispose);

      await container.read(authStateProvider.notifier).restoreSession();

      final auth = container.read(authStateProvider);
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.user, isNull);
      expect(store.clearAllCalls, 1);
      expect(store.accessToken, isNull);
    });

    test('corrupt user summary JSON in SecureSessionStore degrades safely', () async {
      final mockStorage = _MockFlutterSecureStorage();
      when(
        () => mockStorage.read(key: 'asg_access_token'),
      ).thenAnswer((_) async => 'valid-token');
      when(
        () => mockStorage.read(key: 'asg_user_summary'),
      ).thenAnswer((_) async => 'not-valid-json{{{');
      when(
        () => mockStorage.delete(key: any(named: 'key')),
      ).thenAnswer((_) async {});

      final secureStore = SecureSessionStore(storage: mockStorage);
      final container = _createAuthContainer(store: secureStore);
      addTearDown(container.dispose);

      await container.read(authStateProvider.notifier).restoreSession();

      final auth = container.read(authStateProvider);
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.user, isNull);
      verify(() => mockStorage.delete(key: 'asg_access_token')).called(1);
      verify(() => mockStorage.delete(key: 'asg_refresh_token')).called(1);
      verify(() => mockStorage.delete(key: 'asg_user_summary')).called(1);
    });

    test('exception in readAccessToken degrades to unauthenticated and clears storage', () async {
      final store = _ControllableSessionStore()
        ..accessToken = 'stale'
        ..userSummary = _userA
        ..readAccessTokenError = PlatformException(
          code: 'READ_FAILED',
          message: 'KeyStore unavailable',
        );
      final container = _createAuthContainer(store: store);
      addTearDown(container.dispose);

      await container.read(authStateProvider.notifier).restoreSession();

      final auth = container.read(authStateProvider);
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.user, isNull);
      expect(store.clearAllCalls, 1);
    });

    test('exception in readUserSummary degrades to unauthenticated and clears storage', () async {
      final store = _ControllableSessionStore()
        ..accessToken = 'valid-token'
        ..userSummary = _userA
        ..readUserSummaryError = PlatformException(
          code: 'READ_SUMMARY_FAILED',
          message: 'Decryption error',
        );
      final container = _createAuthContainer(store: store);
      addTearDown(container.dispose);

      await container.read(authStateProvider.notifier).restoreSession();

      final auth = container.read(authStateProvider);
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.user, isNull);
      expect(store.clearAllCalls, 1);
    });

    test('exception in clearAll during incomplete restore still leaves unauthenticated', () async {
      final store = _ControllableSessionStore()
        ..accessToken = null
        ..userSummary = _userA
        ..clearAllError = PlatformException(
          code: 'CLEAR_FAILED',
          message: 'Cannot delete keys',
        );
      final container = _createAuthContainer(store: store);
      addTearDown(container.dispose);

      await container.read(authStateProvider.notifier).restoreSession();

      final auth = container.read(authStateProvider);
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.user, isNull);
      expect(store.clearAllCalls, 1);
    });

    test('exception in read followed by exception in clearAll still leaves unauthenticated', () async {
      final store = _ControllableSessionStore()
        ..readAccessTokenError = PlatformException(code: 'READ_FAILED')
        ..clearAllError = PlatformException(code: 'CLEAR_FAILED');
      final container = _createAuthContainer(store: store);
      addTearDown(container.dispose);

      await container.read(authStateProvider.notifier).restoreSession();

      final auth = container.read(authStateProvider);
      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.user, isNull);
      expect(store.clearAllCalls, 1);
    });

    test('stale restore failing after session epoch change does not clear or close new session', () async {
      final store = _ControllableSessionStore();
      final readStarted = Completer<void>();
      final readCompleter = Completer<String?>();
      store.readAccessTokenStarted = readStarted;
      store.readAccessTokenCompleter = readCompleter;

      final container = _createAuthContainer(store: store);
      addTearDown(container.dispose);

      final notifier = container.read(authStateProvider.notifier);
      final restoreFuture = notifier.restoreSession();
      await readStarted.future;

      // New login bumps _sessionEpoch while old restoreSession is suspended.
      store.readAccessTokenCompleter = null;
      final loginFuture = notifier.setAuthenticated(
        accessToken: 'new-token-b',
        refreshToken: 'new-refresh-b',
        user: _userB,
      );

      // Fail the old restore read.
      readCompleter.completeError(
        PlatformException(code: 'STALE_READ_ERROR'),
      );

      await Future.wait([restoreFuture, loginFuture]);

      final auth = container.read(authStateProvider);
      expect(auth.status, AuthStatus.authenticated);
      expect(auth.user?.id, _userB.id);
      expect(store.clearAllCalls, 0);
      expect(await store.readAccessToken(), 'new-token-b');
      expect((await store.readUserSummary())?.id, _userB.id);
    });

    test(
      'OBS-HU073R-01: transient read + clearAll failure leaves snapshot intact and new container recovers session on next launch',
      () async {
        final store = _ControllableSessionStore()
          ..accessToken = 'persisted-token-a'
          ..refreshToken = 'persisted-refresh-a'
          ..userSummary = _userA
          ..readAccessTokenError = PlatformException(
            code: 'TRANSIENT_READ_ERROR',
            message: 'Temporary keystore lock',
          )
          ..clearAllError = PlatformException(
            code: 'TRANSIENT_CLEAR_ERROR',
            message: 'Temporary delete failure',
          );

        // First boot: transient read + clearAll both fail -> degrades to unauthenticated.
        final firstContainer = _createAuthContainer(store: store);
        await firstContainer.read(authStateProvider.notifier).restoreSession();
        expect(
          firstContainer.read(authStateProvider).status,
          AuthStatus.unauthenticated,
        );
        expect(store.clearAllCalls, 1);
        firstContainer.dispose();

        // Original credentials remained in storage because clearAll() failed.
        store
          ..readAccessTokenError = null
          ..clearAllError = null;
        expect(await store.readAccessToken(), 'persisted-token-a');
        expect((await store.readUserSummary())?.id, _userA.id);

        // Second boot (new ProviderContainer, same persistence): read succeeds ->
        // previously discarded session is recovered.
        final secondContainer = _createAuthContainer(store: store);
        addTearDown(secondContainer.dispose);
        await secondContainer.read(authStateProvider.notifier).restoreSession();

        final secondAuth = secondContainer.read(authStateProvider);
        expect(secondAuth.status, AuthStatus.authenticated);
        expect(secondAuth.user?.id, _userA.id);
      },
    );

    test(
      'OBS-HU073R-03: epoch change during suspended clearAll does not clobber subsequent setAuthenticated',
      () async {
        final store = _ControllableSessionStore()
          ..accessToken = null
          ..userSummary = _userA;
        final clearStarted = Completer<void>();
        final clearCompleter = Completer<void>();
        store.clearAllStarted = clearStarted;
        store.clearAllCompleter = clearCompleter;

        final container = _createAuthContainer(store: store);
        addTearDown(container.dispose);

        final notifier = container.read(authStateProvider.notifier);
        final restoreFuture = notifier.restoreSession();
        await clearStarted.future;

        // New login happens while old restoreSession is suspended inside clearAll().
        store.clearAllCompleter = null;
        final loginFuture = notifier.setAuthenticated(
          accessToken: 'fresh-token-b',
          refreshToken: 'fresh-refresh-b',
          user: _userB,
        );

        // Release suspended clearAll().
        clearCompleter.complete();
        await Future.wait([restoreFuture, loginFuture]);

        final auth = container.read(authStateProvider);
        expect(auth.status, AuthStatus.authenticated);
        expect(auth.user?.id, _userB.id);
        expect(await store.readAccessToken(), 'fresh-token-b');
        expect((await store.readUserSummary())?.id, _userB.id);
      },
    );
  });

  group('C. Identity and CompanyContext integration', () {
    test('restoreSession triggers loadMemberships and preserves persisted valid company', () async {
      SharedPreferences.setMockInitialValues({
        'metricasg_selected_company_id': 20,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = _ControllableSessionStore()
        ..accessToken = 'token-a'
        ..userSummary = _userA;

      final container = _createAuthContainer(
        store: store,
        prefs: prefs,
        adapter: _StubHttpAdapter((options) async {
          if (options.path == '/api/companies/me/memberships') {
            return _jsonResponse(200, [
              {
                'membership_id': 1,
                'company_id': 10,
                'company_name': 'Empresa Uno',
                'role': 'ASG_MANAGER',
                'joined_at': '2026-01-10T00:00:00Z',
              },
              {
                'membership_id': 2,
                'company_id': 20,
                'company_name': 'Empresa Dos',
                'role': 'COMPANY_ADMIN',
                'joined_at': '2026-02-10T00:00:00Z',
              },
            ]);
          }
          return _jsonResponse(404, {'detail': 'not found'});
        }),
      );
      addTearDown(container.dispose);

      final loaded = Completer<CompanyContextState>();
      container.listen<CompanyContextState>(companyContextProvider, (prev, next) {
        if (!next.loading && next.memberships.isNotEmpty && !loaded.isCompleted) {
          loaded.complete(next);
        }
      }, fireImmediately: true);

      await container.read(authStateProvider.notifier).restoreSession();
      final ctx = await loaded.future.timeout(const Duration(seconds: 2));

      expect(container.read(authStateProvider).user?.id, _userA.id);
      expect(ctx.memberships.map((m) => m.companyId), [10, 20]);
      expect(ctx.selectedCompanyId, 20);
      expect(prefs.getInt('metricasg_selected_company_id'), 20);
    });

    test('persisted company not belonging to restored user falls back to first membership', () async {
      SharedPreferences.setMockInitialValues({
        'metricasg_selected_company_id': 999,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = _ControllableSessionStore()
        ..accessToken = 'token-a'
        ..userSummary = _userA;

      final container = _createAuthContainer(
        store: store,
        prefs: prefs,
        adapter: _StubHttpAdapter((options) async {
          if (options.path == '/api/companies/me/memberships') {
            return _jsonResponse(200, [
              {
                'membership_id': 1,
                'company_id': 10,
                'company_name': 'Empresa Uno',
                'role': 'ASG_MANAGER',
                'joined_at': '2026-01-10T00:00:00Z',
              },
            ]);
          }
          return _jsonResponse(404, {'detail': 'not found'});
        }),
      );
      addTearDown(container.dispose);

      final loaded = Completer<CompanyContextState>();
      container.listen<CompanyContextState>(companyContextProvider, (prev, next) {
        if (!next.loading && next.memberships.isNotEmpty && !loaded.isCompleted) {
          loaded.complete(next);
        }
      }, fireImmediately: true);

      await container.read(authStateProvider.notifier).restoreSession();
      final ctx = await loaded.future.timeout(const Duration(seconds: 2));

      expect(ctx.selectedCompanyId, 10);
      expect(prefs.getInt('metricasg_selected_company_id'), 10);
    });

    test('switching from User A to User B does not leak A persisted company context', () async {
      SharedPreferences.setMockInitialValues({
        'metricasg_selected_company_id': 20,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = _ControllableSessionStore();
      final observedAuthHeaders = <String?>[];

      final container = _createAuthContainer(
        store: store,
        prefs: prefs,
        adapter: _StubHttpAdapter((options) async {
          if (options.path == '/api/companies/me/memberships') {
            final authHeader = options.headers['Authorization'] as String?;
            observedAuthHeaders.add(authHeader);
            if (authHeader == 'Bearer token-a') {
              return _jsonResponse(200, [
                {
                  'membership_id': 1,
                  'company_id': 20,
                  'company_name': 'Empresa A',
                  'role': 'ASG_MANAGER',
                  'joined_at': '2026-01-10T00:00:00Z',
                },
              ]);
            }
            if (authHeader == 'Bearer token-b') {
              return _jsonResponse(200, [
                {
                  'membership_id': 2,
                  'company_id': 30,
                  'company_name': 'Empresa B',
                  'role': 'COMPANY_ADMIN',
                  'joined_at': '2026-02-10T00:00:00Z',
                },
              ]);
            }
            return _jsonResponse(401, {
              'detail': 'Unexpected or missing Authorization header',
            });
          }
          return _jsonResponse(404, {'detail': 'not found'});
        }),
      );
      addTearDown(container.dispose);

      final userALoaded = Completer<CompanyContextState>();
      final userBLoaded = Completer<CompanyContextState>();
      container.listen<CompanyContextState>(companyContextProvider, (prev, next) {
        if (!next.loading && next.memberships.isNotEmpty) {
          if (next.selectedCompanyId == 20 && !userALoaded.isCompleted) {
            userALoaded.complete(next);
          } else if (next.selectedCompanyId == 30 && !userBLoaded.isCompleted) {
            userBLoaded.complete(next);
          }
        }
      }, fireImmediately: true);

      await container.read(authStateProvider.notifier).setAuthenticated(
        accessToken: 'token-a',
        user: _userA,
      );
      final ctxA = await userALoaded.future.timeout(const Duration(seconds: 2));
      expect(ctxA.selectedCompanyId, 20);
      expect(prefs.getInt('metricasg_selected_company_id'), 20);

      // Switch directly to User B while A's company was persisted.
      await container.read(authStateProvider.notifier).setAuthenticated(
        accessToken: 'token-b',
        user: _userB,
      );
      final ctxB = await userBLoaded.future.timeout(const Duration(seconds: 2));

      expect(observedAuthHeaders, ['Bearer token-a', 'Bearer token-b']);
      expect(container.read(authStateProvider).user?.id, _userB.id);
      expect(ctxB.memberships.map((m) => m.companyId), [30]);
      expect(ctxB.selectedCompanyId, 30);
      expect(prefs.getInt('metricasg_selected_company_id'), 30);
    });

    test('logout clears auth state, session storage, company context, and persisted company', () async {
      SharedPreferences.setMockInitialValues({
        'metricasg_selected_company_id': 20,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = _ControllableSessionStore()
        ..accessToken = 'token-a'
        ..refreshToken = 'refresh-a'
        ..userSummary = _userA;

      final container = _createAuthContainer(
        store: store,
        prefs: prefs,
        adapter: _StubHttpAdapter((options) async {
          if (options.path == '/api/companies/me/memberships') {
            return _jsonResponse(200, [
              {
                'membership_id': 1,
                'company_id': 20,
                'company_name': 'Empresa A',
                'role': 'ASG_MANAGER',
                'joined_at': '2026-01-10T00:00:00Z',
              },
            ]);
          }
          if (options.path == '/api/auth/logout') {
            return _jsonResponse(200, {'ok': true});
          }
          return _jsonResponse(404, {'detail': 'not found'});
        }),
      );
      addTearDown(container.dispose);

      final loaded = Completer<CompanyContextState>();
      container.listen<CompanyContextState>(companyContextProvider, (prev, next) {
        if (!next.loading && next.memberships.isNotEmpty && !loaded.isCompleted) {
          loaded.complete(next);
        }
      }, fireImmediately: true);

      await container.read(authStateProvider.notifier).restoreSession();
      await loaded.future.timeout(const Duration(seconds: 2));

      await container.read(authStateProvider.notifier).logout();
      await Future<void>.delayed(Duration.zero);

      final auth = container.read(authStateProvider);
      final ctx = container.read(companyContextProvider);

      expect(auth.status, AuthStatus.unauthenticated);
      expect(auth.user, isNull);
      expect(store.accessToken, isNull);
      expect(store.refreshToken, isNull);
      expect(store.userSummary, isNull);
      expect(ctx.memberships, isEmpty);
      expect(ctx.selectedCompanyId, isNull);
      expect(prefs.getInt('metricasg_selected_company_id'), isNull);
    });
  });
}
