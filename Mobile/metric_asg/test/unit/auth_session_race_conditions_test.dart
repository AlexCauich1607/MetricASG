import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/session_store.dart';

class _ControlledRaceSessionStore implements SessionStorage {
  String? accessToken;
  String? refreshToken;
  StoredUserSummary? userSummary;

  Completer<void>? writeTokensStarted;
  Completer<void>? writeTokensRelease;
  int writeTokensCalls = 0;

  Completer<void>? readAccessStarted;
  Completer<void>? readAccessRelease;
  bool throwOnWriteTokens = false;

  @override
  Future<void> clearAll() async {
    accessToken = null;
    refreshToken = null;
    userSummary = null;
  }

  @override
  Future<String?> readAccessToken() async {
    final started = readAccessStarted;
    final release = readAccessRelease;
    if (started != null && release != null) {
      readAccessStarted = null;
      readAccessRelease = null;
      if (!started.isCompleted) started.complete();
      await release.future;
    }
    return accessToken;
  }

  @override
  Future<String?> readRefreshToken() async => refreshToken;

  @override
  Future<StoredUserSummary?> readUserSummary() async => userSummary;

  @override
  Future<void> writeTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    writeTokensCalls++;
    if (throwOnWriteTokens) {
      throw StateError('Simulated secure storage write failure');
    }
    final started = writeTokensStarted;
    final release = writeTokensRelease;
    if (started != null && release != null) {
      writeTokensStarted = null;
      writeTokensRelease = null;
      if (!started.isCompleted) started.complete();
      await release.future;
    }
    this.accessToken = accessToken;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      this.refreshToken = refreshToken;
    }
  }

  @override
  Future<void> writeUserSummary(StoredUserSummary user) async {
    userSummary = user;
  }
}

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

ResponseBody _jsonResponse(
  int statusCode,
  Object? body, {
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    body == null ? '' : jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...?headers,
    },
  );
}

void main() {
  group('HU-073 Mobile Session Race Conditions', () {
    test(
      'RACE-M01: suspended refresh writeTokens during logout keeps session closed and storage empty',
      () async {
        final store = _ControlledRaceSessionStore();
        final refreshDio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
        refreshDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          return _jsonResponse(
            200,
            {'token': 'stale-access-after-logout'},
            headers: {
              'set-cookie': ['refresh_token=stale-refresh-after-logout; HttpOnly'],
            },
          );
        });

        final mainDio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
        mainDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          return _jsonResponse(200, {'ok': true});
        });

        late ProviderContainer container;
        final apiClient = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          dio: mainDio,
          refreshDio: refreshDio,
          onSessionExpired: () async {
            await container.read(authStateProvider.notifier).forceExpireSession();
          },
          runSerializedStorage: <T>(action) {
            return container
                .read(authStateProvider.notifier)
                .runSerializedStorage<T>(action);
          },
        );

        container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-user-a',
          refreshToken: 'ref-user-a',
          user: const StoredUserSummary(
            id: 10,
            name: 'User A',
            email: 'a@empresa.com',
            role: 'user',
          ),
        );
        final gen1 = apiClient.authGeneration;

        final writeStarted = Completer<void>();
        final writeRelease = Completer<void>();
        store.writeTokensStarted = writeStarted;
        store.writeTokensRelease = writeRelease;

        final refreshFuture = apiClient.refreshAccessTokenSingleFlight(gen1);
        await writeStarted.future;

        final logoutFuture = container.read(authStateProvider.notifier).logout();
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(Duration.zero);
        }

        writeRelease.complete();
        await Future.wait([refreshFuture, logoutFuture]);

        expect(container.read(authStateProvider).status, AuthStatus.unauthenticated);
        expect(container.read(authStateProvider).user, isNull);
        expect(await store.readAccessToken(), isNull);
        expect(await store.readRefreshToken(), isNull);
        expect(await store.readUserSummary(), isNull);

        // Verify subsequent restoreSession stays unauthenticated
        final restoreContainer = ProviderContainer(
          overrides: [sessionStoreProvider.overrideWithValue(store)],
        );
        addTearDown(restoreContainer.dispose);
        await restoreContainer.read(authStateProvider.notifier).restoreSession();
        expect(
          restoreContainer.read(authStateProvider).status,
          AuthStatus.unauthenticated,
        );
      },
    );

    test(
      'RACE-M02: suspended User A refresh writeTokens during User B login preserves User B credentials and state',
      () async {
        final store = _ControlledRaceSessionStore();
        final refreshDio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
        refreshDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          return _jsonResponse(
            200,
            {'token': 'stale-access-user-a'},
            headers: {
              'set-cookie': ['refresh_token=stale-refresh-user-a; HttpOnly'],
            },
          );
        });

        late ProviderContainer container;
        final apiClient = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          refreshDio: refreshDio,
          onSessionExpired: () async {
            await container.read(authStateProvider.notifier).forceExpireSession();
          },
          runSerializedStorage: <T>(action) {
            return container
                .read(authStateProvider.notifier)
                .runSerializedStorage<T>(action);
          },
        );

        container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-a1',
          refreshToken: 'ref-a1',
          user: const StoredUserSummary(
            id: 10,
            name: 'User A',
            email: 'a@empresa.com',
            role: 'user',
          ),
        );
        final genA = apiClient.authGeneration;

        final writeStarted = Completer<void>();
        final writeRelease = Completer<void>();
        store.writeTokensStarted = writeStarted;
        store.writeTokensRelease = writeRelease;

        final refreshFuture = apiClient.refreshAccessTokenSingleFlight(genA);
        await writeStarted.future;

        final loginBFuture = container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-b1',
          refreshToken: 'ref-b1',
          user: const StoredUserSummary(
            id: 20,
            name: 'User B',
            email: 'b@empresa.com',
            role: 'user',
          ),
        );

        writeRelease.complete();
        await Future.wait([refreshFuture, loginBFuture]);

        expect(container.read(authStateProvider).isAuthenticated, isTrue);
        expect(container.read(authStateProvider).user?.id, 20);
        expect(await store.readAccessToken(), 'tok-b1');
        expect(await store.readRefreshToken(), 'ref-b1');
        expect((await store.readUserSummary())?.id, 20);

        // Verify subsequent restoreSession restores User B exclusively
        final restoreContainer = ProviderContainer(
          overrides: [sessionStoreProvider.overrideWithValue(store)],
        );
        addTearDown(restoreContainer.dispose);
        await restoreContainer.read(authStateProvider.notifier).restoreSession();
        expect(restoreContainer.read(authStateProvider).isAuthenticated, isTrue);
        expect(restoreContainer.read(authStateProvider).user?.id, 20);
      },
    );

    test(
      'RACE-M03: suspended cookie persistence from previous session response does not overwrite new session credentials',
      () async {
        final store = _ControlledRaceSessionStore();
        final mainDio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
        mainDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          return _jsonResponse(
            200,
            {'ok': true},
            headers: {
              'set-cookie': ['refresh_token=stale-cookie-user-a; HttpOnly'],
            },
          );
        });

        late ProviderContainer container;
        final apiClient = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          dio: mainDio,
          onSessionExpired: () async {
            await container.read(authStateProvider.notifier).forceExpireSession();
          },
          runSerializedStorage: <T>(action) {
            return container
                .read(authStateProvider.notifier)
                .runSerializedStorage<T>(action);
          },
        );

        container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-a1',
          refreshToken: 'ref-a1',
          user: const StoredUserSummary(
            id: 10,
            name: 'User A',
            email: 'a@empresa.com',
            role: 'user',
          ),
        );

        // Suspend inside persistCookiesFromResponse during writeTokens
        final writeStarted = Completer<void>();
        final writeRelease = Completer<void>();
        store.writeTokensStarted = writeStarted;
        store.writeTokensRelease = writeRelease;

        final requestFuture = apiClient.get<Map<String, dynamic>>('/api/users/profile/me');
        await writeStarted.future;

        // User B logs in while User A's cookie persistence is suspended
        final loginBFuture = container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-b1',
          refreshToken: 'ref-b1',
          user: const StoredUserSummary(
            id: 20,
            name: 'User B',
            email: 'b@empresa.com',
            role: 'user',
          ),
        );

        writeRelease.complete();
        await Future.wait([
          requestFuture.then<void>((_) {}, onError: (_) {}),
          loginBFuture,
        ]);

        expect(container.read(authStateProvider).isAuthenticated, isTrue);
        expect(container.read(authStateProvider).user?.id, 20);
        expect(await store.readAccessToken(), 'tok-b1');
        expect(await store.readRefreshToken(), 'ref-b1');
        expect((await store.readUserSummary())?.id, 20);
      },
    );

    test(
      'RACE-M04: refresh returning after generation change during suspended writeTokens returns null and preserves new session',
      () async {
        final store = _ControlledRaceSessionStore();
        final refreshDio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
        refreshDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          return _jsonResponse(
            200,
            {'token': 'stale-access-user-a'},
            headers: {
              'set-cookie': ['refresh_token=stale-refresh-user-a; HttpOnly'],
            },
          );
        });

        late ProviderContainer container;
        final apiClient = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          refreshDio: refreshDio,
          onSessionExpired: () async {
            await container.read(authStateProvider.notifier).forceExpireSession();
          },
          runSerializedStorage: <T>(action) {
            return container
                .read(authStateProvider.notifier)
                .runSerializedStorage<T>(action);
          },
        );

        container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-a1',
          refreshToken: 'ref-a1',
          user: const StoredUserSummary(
            id: 10,
            name: 'User A',
            email: 'a@empresa.com',
            role: 'user',
          ),
        );
        final genA = apiClient.authGeneration;

        final writeStarted = Completer<void>();
        final writeRelease = Completer<void>();
        store.writeTokensStarted = writeStarted;
        store.writeTokensRelease = writeRelease;

        final refreshFuture = apiClient.refreshAccessTokenSingleFlight(genA);
        await writeStarted.future;

        final loginBFuture = container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-b1',
          refreshToken: 'ref-b1',
          user: const StoredUserSummary(
            id: 20,
            name: 'User B',
            email: 'b@empresa.com',
            role: 'user',
          ),
        );

        writeRelease.complete();
        final results = await Future.wait([refreshFuture, loginBFuture]);
        final refreshResult = results[0] as String?;

        expect(refreshResult, isNull);
        expect(container.read(authStateProvider).isAuthenticated, isTrue);
        expect(container.read(authStateProvider).user?.id, 20);
        expect(await store.readAccessToken(), 'tok-b1');
        expect(await store.readRefreshToken(), 'ref-b1');
        expect((await store.readUserSummary())?.id, 20);
      },
    );

    test(
      'RACE-M05: refresh single-flight is isolated per generation and preserves same-generation coalescing',
      () async {
        final store = _ControlledRaceSessionStore();
        final refreshAStarted = Completer<void>();
        final refreshARelease = Completer<void>();
        final refreshBStarted = Completer<void>();
        final refreshBRelease = Completer<void>();
        var refreshCalls = 0;

        final refreshDio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
        refreshDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          refreshCalls++;
          final cookie = options.headers['Cookie'] as String?;
          if (cookie == 'refresh_token=ref-a1') {
            if (!refreshAStarted.isCompleted) refreshAStarted.complete();
            await refreshARelease.future;
            return _jsonResponse(
              200,
              {'token': 'stale-access-user-a'},
              headers: {
                'set-cookie': ['refresh_token=stale-refresh-user-a; HttpOnly'],
              },
            );
          }
          if (!refreshBStarted.isCompleted) refreshBStarted.complete();
          await refreshBRelease.future;
          return _jsonResponse(
            200,
            {'token': 'fresh-access-user-b'},
            headers: {
              'set-cookie': ['refresh_token=fresh-refresh-user-b; HttpOnly'],
            },
          );
        });

        late ProviderContainer container;
        final apiClient = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          refreshDio: refreshDio,
          onSessionExpired: () async {
            await container.read(authStateProvider.notifier).forceExpireSession();
          },
          runSerializedStorage: <T>(action) {
            return container
                .read(authStateProvider.notifier)
                .runSerializedStorage<T>(action);
          },
        );

        container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-a1',
          refreshToken: 'ref-a1',
          user: const StoredUserSummary(
            id: 10,
            name: 'User A',
            email: 'a@empresa.com',
            role: 'user',
          ),
        );
        final genA = apiClient.authGeneration;

        final refreshAFuture = apiClient.refreshAccessTokenSingleFlight(genA);
        await refreshAStarted.future;

        await container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-b1',
          refreshToken: 'ref-b1',
          user: const StoredUserSummary(
            id: 20,
            name: 'User B',
            email: 'b@empresa.com',
            role: 'user',
          ),
        );
        final genB = apiClient.authGeneration;

        // Two concurrent refreshes in genB must coalesce with each other, NOT with genA
        final refreshBFuture1 = apiClient.refreshAccessTokenSingleFlight(genB);
        final refreshBFuture2 = apiClient.refreshAccessTokenSingleFlight(genB);
        await refreshBStarted.future;

        // Release genA first: must return null and must NOT clobber genB's completer
        refreshARelease.complete();
        expect(await refreshAFuture, isNull);

        refreshBRelease.complete();
        final bResults = await Future.wait([refreshBFuture1, refreshBFuture2]);

        expect(refreshCalls, 2);
        expect(bResults[0], 'fresh-access-user-b');
        expect(bResults[1], 'fresh-access-user-b');
        expect(await store.readAccessToken(), 'fresh-access-user-b');
        expect(await store.readRefreshToken(), 'fresh-refresh-user-b');
      },
    );

    test(
      'RACE-M06: HTTP response whose cookie persistence spans a generation change is rejected instead of delivered',
      () async {
        final store = _ControlledRaceSessionStore();
        final mainDio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
        mainDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          return _jsonResponse(
            200,
            {'user': 'user-a-data'},
            headers: {
              'set-cookie': ['refresh_token=stale-cookie-user-a; HttpOnly'],
            },
          );
        });

        late ProviderContainer container;
        final apiClient = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          dio: mainDio,
          onSessionExpired: () async {
            await container.read(authStateProvider.notifier).forceExpireSession();
          },
          runSerializedStorage: <T>(action) {
            return container
                .read(authStateProvider.notifier)
                .runSerializedStorage<T>(action);
          },
        );

        container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-a1',
          refreshToken: 'ref-a1',
          user: const StoredUserSummary(
            id: 10,
            name: 'User A',
            email: 'a@empresa.com',
            role: 'user',
          ),
        );

        final writeStarted = Completer<void>();
        final writeRelease = Completer<void>();
        store.writeTokensStarted = writeStarted;
        store.writeTokensRelease = writeRelease;

        final requestFuture = apiClient.get<Map<String, dynamic>>('/api/users/profile/me');
        await writeStarted.future;

        final loginBFuture = container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-b1',
          refreshToken: 'ref-b1',
          user: const StoredUserSummary(
            id: 20,
            name: 'User B',
            email: 'b@empresa.com',
            role: 'user',
          ),
        );

        writeRelease.complete();

        await expectLater(
          requestFuture,
          throwsA(
            isA<ApiException>().having((e) => e.isCancelled, 'cancelled', isTrue),
          ),
        );
        await loginBFuture;
        expect(await store.readAccessToken(), 'tok-b1');
        expect(await store.readRefreshToken(), 'ref-b1');
      },
    );

    test(
      'Complementary: generation change during async credential read in onRequest cancels request before adapter',
      () async {
        final store = _ControlledRaceSessionStore();
        var adapterCalled = false;
        final mainDio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
        mainDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          adapterCalled = true;
          return _jsonResponse(200, {'ok': true});
        });

        late ProviderContainer container;
        final apiClient = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          dio: mainDio,
          runSerializedStorage: <T>(action) {
            return container
                .read(authStateProvider.notifier)
                .runSerializedStorage<T>(action);
          },
        );

        container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-a1',
          refreshToken: 'ref-a1',
          user: const StoredUserSummary(
            id: 10,
            name: 'User A',
            email: 'a@empresa.com',
            role: 'user',
          ),
        );

        final readStarted = Completer<void>();
        final readRelease = Completer<void>();
        store.readAccessStarted = readStarted;
        store.readAccessRelease = readRelease;

        final requestFuture = apiClient.get<Map<String, dynamic>>('/api/users/profile/me');
        await readStarted.future;

        await container.read(authStateProvider.notifier).setAuthenticated(
          accessToken: 'tok-b1',
          refreshToken: 'ref-b1',
          user: const StoredUserSummary(
            id: 20,
            name: 'User B',
            email: 'b@empresa.com',
            role: 'user',
          ),
        );

        readRelease.complete();

        await expectLater(
          requestFuture,
          throwsA(
            isA<ApiException>().having((e) => e.isCancelled, 'cancelled', isTrue),
          ),
        );
        expect(adapterCalled, isFalse);
      },
    );

    test(
      'Complementary: storage exception during refresh completes single-flight completers safely',
      () async {
        final store = _ControlledRaceSessionStore()
          ..accessToken = 'expired'
          ..refreshToken = 'ref-1'
          ..throwOnWriteTokens = true;

        final refreshStarted = Completer<void>();
        final refreshRelease = Completer<void>();
        final refreshDio = Dio(BaseOptions(baseUrl: 'https://api.metricasg.test'));
        refreshDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          if (!refreshStarted.isCompleted) refreshStarted.complete();
          await refreshRelease.future;
          return _jsonResponse(200, {'token': 'new-tok'});
        });

        final apiClient = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          refreshDio: refreshDio,
        );

        final gen = apiClient.authGeneration;
        final f1 = apiClient.refreshAccessTokenSingleFlight(gen);
        final f2 = apiClient.refreshAccessTokenSingleFlight(gen);
        await refreshStarted.future;
        refreshRelease.complete();

        final results = await Future.wait([f1, f2]);
        expect(results, [isNull, isNull]);
      },
    );
  });
}
