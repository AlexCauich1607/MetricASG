import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/session_store.dart';

/// Delegating wrapper around the real [SecureSessionStore] that exposes
/// deterministic synchronization hooks without replacing native storage.
class _SynchronizedNativeSessionStore implements SessionStorage {
  _SynchronizedNativeSessionStore(this._delegate);

  final SecureSessionStore _delegate;

  Completer<void>? writeTokensStarted;
  Completer<void>? writeTokensRelease;

  @override
  Future<void> clearAll() => _delegate.clearAll();

  @override
  Future<String?> readAccessToken() => _delegate.readAccessToken();

  @override
  Future<String?> readRefreshToken() => _delegate.readRefreshToken();

  @override
  Future<StoredUserSummary?> readUserSummary() => _delegate.readUserSummary();

  @override
  Future<void> writeTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    final started = writeTokensStarted;
    final release = writeTokensRelease;
    if (started != null && release != null) {
      writeTokensStarted = null;
      writeTokensRelease = null;
      if (!started.isCompleted) {
        started.complete();
      }
      await release.future;
    }
    await _delegate.writeTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
  }

  @override
  Future<void> writeUserSummary(StoredUserSummary user) =>
      _delegate.writeUserSummary(user);
}

class _DeterministicHttpAdapter implements HttpClientAdapter {
  _DeterministicHttpAdapter(this.handler);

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
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const syntheticUserA = StoredUserSummary(
    id: 9010,
    name: 'Synthetic User A',
    email: 'user-a@synthetic.metricasg.test',
    role: 'user',
  );
  const syntheticUserB = StoredUserSummary(
    id: 9020,
    name: 'Synthetic User B',
    email: 'user-b@synthetic.metricasg.test',
    role: 'admin',
  );

  late SecureSessionStore nativeStore;

  setUp(() async {
    nativeStore = SecureSessionStore();
    await nativeStore.clearAll();
  });

  tearDown(() async {
    await nativeStore.clearAll();
  });

  group('R-10 Android Native SecureSessionStore Integration', () {
    testWidgets(
      'write, read, cross-instance persistence, and clearAll use real native storage',
      (tester) async {
        await nativeStore.writeTokens(
          accessToken: 'native-access-a',
          refreshToken: 'native-refresh-a',
        );
        await nativeStore.writeUserSummary(syntheticUserA);

        expect(await nativeStore.readAccessToken(), 'native-access-a');
        expect(await nativeStore.readRefreshToken(), 'native-refresh-a');
        final readUser = await nativeStore.readUserSummary();
        expect(readUser, isNotNull);
        expect(readUser!.id, syntheticUserA.id);
        expect(readUser.email, syntheticUserA.email);

        // Fresh SecureSessionStore instance must read the same native entries.
        final freshStore = SecureSessionStore();
        expect(await freshStore.readAccessToken(), 'native-access-a');
        expect(await freshStore.readRefreshToken(), 'native-refresh-a');
        final freshUser = await freshStore.readUserSummary();
        expect(freshUser?.id, syntheticUserA.id);

        await freshStore.clearAll();
        expect(await nativeStore.readAccessToken(), isNull);
        expect(await nativeStore.readRefreshToken(), isNull);
        expect(await nativeStore.readUserSummary(), isNull);
      },
    );

    testWidgets(
      'session restoration, user isolation, and explicit logout (DEC-HU073R-03) with real SecureSessionStore',
      (tester) async {
        await nativeStore.writeTokens(
          accessToken: 'native-restore-tok',
          refreshToken: 'native-restore-ref',
        );
        await nativeStore.writeUserSummary(syntheticUserA);

        final container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(nativeStore),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).restoreSession();
        expect(
          container.read(authStateProvider).status,
          AuthStatus.authenticated,
        );
        expect(
          container.read(authStateProvider).user?.id,
          syntheticUserA.id,
        );

        // Switching to User B isolates credentials in native storage.
        await container.read(authStateProvider.notifier).setAuthenticated(
              accessToken: 'native-tok-b',
              refreshToken: 'native-ref-b',
              user: syntheticUserB,
            );
        expect(await nativeStore.readAccessToken(), 'native-tok-b');
        expect(await nativeStore.readRefreshToken(), 'native-ref-b');
        expect((await nativeStore.readUserSummary())?.id, syntheticUserB.id);

        // Explicit logout clears native storage and prevents recovery on restore.
        await container.read(authStateProvider.notifier).logout();
        expect(
          container.read(authStateProvider).status,
          AuthStatus.unauthenticated,
        );
        expect(await nativeStore.readAccessToken(), isNull);
        expect(await nativeStore.readRefreshToken(), isNull);
        expect(await nativeStore.readUserSummary(), isNull);

        await container.read(authStateProvider.notifier).restoreSession();
        expect(
          container.read(authStateProvider).status,
          AuthStatus.unauthenticated,
        );
      },
    );

    testWidgets(
      'RACE-M03: suspended cookie persistence from previous session does not overwrite new credentials in native storage',
      (tester) async {
        final syncedStore = _SynchronizedNativeSessionStore(nativeStore);
        final mainDio = Dio(
          BaseOptions(baseUrl: 'https://api.synthetic.metricasg.test'),
        );
        mainDio.httpClientAdapter = _DeterministicHttpAdapter((options) async {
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
          baseUri: Uri.parse('https://api.synthetic.metricasg.test'),
          sessionStore: syncedStore,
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
            sessionStoreProvider.overrideWithValue(syncedStore),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).setAuthenticated(
              accessToken: 'tok-a1',
              refreshToken: 'ref-a1',
              user: syntheticUserA,
            );

        final writeStarted = Completer<void>();
        final writeRelease = Completer<void>();
        syncedStore.writeTokensStarted = writeStarted;
        syncedStore.writeTokensRelease = writeRelease;

        final requestFuture = apiClient.get<Map<String, dynamic>>(
          '/api/users/profile/me',
        );
        await writeStarted.future;

        final loginBFuture =
            container.read(authStateProvider.notifier).setAuthenticated(
                  accessToken: 'tok-b1',
                  refreshToken: 'ref-b1',
                  user: syntheticUserB,
                );

        writeRelease.complete();
        await Future.wait([
          requestFuture.then<void>((_) {}, onError: (_) {}),
          loginBFuture,
        ]);

        expect(await nativeStore.readAccessToken(), 'tok-b1');
        expect(await nativeStore.readRefreshToken(), 'ref-b1');
        expect((await nativeStore.readUserSummary())?.id, syntheticUserB.id);
      },
    );

    testWidgets(
      'RACE-M06: HTTP response spanning a generation change during native cookie persistence is rejected',
      (tester) async {
        final syncedStore = _SynchronizedNativeSessionStore(nativeStore);
        final mainDio = Dio(
          BaseOptions(baseUrl: 'https://api.synthetic.metricasg.test'),
        );
        mainDio.httpClientAdapter = _DeterministicHttpAdapter((options) async {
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
          baseUri: Uri.parse('https://api.synthetic.metricasg.test'),
          sessionStore: syncedStore,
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
            sessionStoreProvider.overrideWithValue(syncedStore),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container.read(authStateProvider.notifier).setAuthenticated(
              accessToken: 'tok-a1',
              refreshToken: 'ref-a1',
              user: syntheticUserA,
            );

        final writeStarted = Completer<void>();
        final writeRelease = Completer<void>();
        syncedStore.writeTokensStarted = writeStarted;
        syncedStore.writeTokensRelease = writeRelease;

        final requestFuture = apiClient.get<Map<String, dynamic>>(
          '/api/users/profile/me',
        );
        await writeStarted.future;

        final loginBFuture =
            container.read(authStateProvider.notifier).setAuthenticated(
                  accessToken: 'tok-b1',
                  refreshToken: 'ref-b1',
                  user: syntheticUserB,
                );

        writeRelease.complete();

        await expectLater(
          requestFuture,
          throwsA(
            isA<ApiException>().having((e) => e.isCancelled, 'cancelled', isTrue),
          ),
        );
        await loginBFuture;

        expect(await nativeStore.readAccessToken(), 'tok-b1');
        expect(await nativeStore.readRefreshToken(), 'ref-b1');
      },
    );
  });
}
