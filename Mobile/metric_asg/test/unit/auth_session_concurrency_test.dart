import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';

class _ControlledSessionStore implements SessionStorage {
  String? accessToken;
  String? refreshToken;
  StoredUserSummary? userSummary;

  Completer<void>? writeSummaryStarted;
  Completer<void>? writeSummaryRelease;
  int writeSummaryCalls = 0;
  int clearAllCalls = 0;

  @override
  Future<void> clearAll() async {
    clearAllCalls++;
    accessToken = null;
    refreshToken = null;
    userSummary = null;
  }

  @override
  Future<String?> readAccessToken() async => accessToken;

  @override
  Future<String?> readRefreshToken() async => refreshToken;

  @override
  Future<StoredUserSummary?> readUserSummary() async => userSummary;

  @override
  Future<void> writeTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    this.accessToken = accessToken;
    if (refreshToken != null) {
      this.refreshToken = refreshToken;
    }
  }

  @override
  Future<void> writeUserSummary(StoredUserSummary user) async {
    writeSummaryCalls++;
    final started = writeSummaryStarted;
    final release = writeSummaryRelease;
    if (started != null && release != null) {
      writeSummaryStarted = null;
      writeSummaryRelease = null;
      if (!started.isCompleted) started.complete();
      await release.future;
    }
    userSummary = user;
  }
}

class _DelayedPrefs implements SharedPreferences {
  final Map<String, Object> _data = {};
  Completer<void>? setIntStarted;
  Completer<void>? setIntRelease;
  final List<int> writtenCompanyIds = [];

  @override
  int? getInt(String key) => _data[key] as int?;

  @override
  Future<bool> setInt(String key, int value) async {
    writtenCompanyIds.add(value);
    final started = setIntStarted;
    final release = setIntRelease;
    if (started != null && release != null) {
      setIntStarted = null;
      setIntRelease = null;
      if (!started.isCompleted) started.complete();
      await release.future;
    }
    _data[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _data.remove(key);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MembershipsAdapter implements HttpClientAdapter {
  List<Map<String, dynamic>> items = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(items),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

class _RefreshFailureAdapter implements HttpClientAdapter {
  final Completer<void> refreshStarted = Completer<void>();
  final Completer<void> refreshRelease = Completer<void>();

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/api/auth/refresh-token')) {
      if (!refreshStarted.isCompleted) refreshStarted.complete();
      await refreshRelease.future;
      return ResponseBody.fromString(
        jsonEncode({'detail': 'Expired'}),
        401,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode({}),
      401,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

void main() {
  group(
    'AUD-M12-01 / DT-M12-11 AuthStateNotifier.updateUserSummary concurrency',
    () {
      test(
        'user switch during effective writeUserSummary preserves new user in store and memory',
        () async {
          final store = _ControlledSessionStore();
          final container = ProviderContainer(
            overrides: [sessionStoreProvider.overrideWithValue(store)],
          );
          addTearDown(container.dispose);

          await container
              .read(authStateProvider.notifier)
              .setAuthenticated(
                accessToken: 'tok-10',
                user: const StoredUserSummary(
                  id: 10,
                  name: 'User 10',
                  email: 'u10@empresa.com',
                  role: 'user',
                ),
              );

          final started = Completer<void>();
          final release = Completer<void>();
          store.writeSummaryStarted = started;
          store.writeSummaryRelease = release;
          final callsBefore = store.writeSummaryCalls;

          final staleUpdate = container
              .read(authStateProvider.notifier)
              .updateUserSummary(
                const StoredUserSummary(
                  id: 10,
                  name: 'User 10 Stale',
                  email: 'u10@empresa.com',
                  role: 'user',
                ),
              );

          // 1. Wait until writeUserSummary actually enters SessionStorage
          await started.future;
          expect(store.writeSummaryCalls, callsBefore + 1);

          // 2. Switch user while original write is suspended inside store
          final newLogin = container
              .read(authStateProvider.notifier)
              .setAuthenticated(
                accessToken: 'tok-20',
                user: const StoredUserSummary(
                  id: 20,
                  name: 'User 20',
                  email: 'u20@empresa.com',
                  role: 'user',
                ),
              );

          // 3. Release original write & await all
          release.complete();
          await Future.wait([staleUpdate, newLogin]);

          expect(container.read(authStateProvider).user?.id, 20);
          expect(container.read(authStateProvider).user?.name, 'User 20');
          expect(store.userSummary?.id, 20);
          expect(store.userSummary?.name, 'User 20');
          expect(store.accessToken, 'tok-20');
        },
      );

      test(
        'logout -> login of same user during effective writeUserSummary preserves fresh session',
        () async {
          final store = _ControlledSessionStore();
          final container = ProviderContainer(
            overrides: [sessionStoreProvider.overrideWithValue(store)],
          );
          addTearDown(container.dispose);

          await container
              .read(authStateProvider.notifier)
              .setAuthenticated(
                accessToken: 'tok-1',
                user: const StoredUserSummary(
                  id: 10,
                  name: 'Session 1',
                  email: 'u10@empresa.com',
                  role: 'user',
                ),
              );
          final gen1 = container.read(apiClientProvider).authGeneration;

          final started = Completer<void>();
          final release = Completer<void>();
          store.writeSummaryStarted = started;
          store.writeSummaryRelease = release;
          final callsBefore = store.writeSummaryCalls;

          final staleUpdate = container
              .read(authStateProvider.notifier)
              .updateUserSummary(
                const StoredUserSummary(
                  id: 10,
                  name: 'Session 1 Stale',
                  email: 'u10@empresa.com',
                  role: 'user',
                ),
                expectedUserId: 10,
                expectedAuthGeneration: gen1,
              );

          await started.future;
          expect(store.writeSummaryCalls, callsBefore + 1);

          final logoutFuture =
              container.read(authStateProvider.notifier).logout();
          final reloginFuture = container
              .read(authStateProvider.notifier)
              .setAuthenticated(
                accessToken: 'tok-2',
                user: const StoredUserSummary(
                  id: 10,
                  name: 'Session 2 Fresh',
                  email: 'u10@empresa.com',
                  role: 'user',
                ),
              );

          release.complete();
          await Future.wait([staleUpdate, logoutFuture, reloginFuture]);

          expect(
            container.read(authStateProvider).user?.name,
            'Session 2 Fresh',
          );
          expect(store.userSummary?.name, 'Session 2 Fresh');
          expect(store.accessToken, 'tok-2');
        },
      );
    },
  );

  group('AUD-M12-03 / DT-M12-14 CompanyContextNotifier concurrency', () {
    test(
      'selectCompany during effective prefs write compensates when lockedByEvaluation becomes true',
      () async {
        final store = _ControlledSessionStore();
        final prefs = _DelayedPrefs();
        final adapter =
            _MembershipsAdapter()
              ..items = [
                {
                  'membership_id': 1,
                  'company_id': 10,
                  'company_name': 'Empresa A',
                  'role': 'COMPANY_ADMIN',
                  'joined_at': '2026-01-01T00:00:00Z',
                },
                {
                  'membership_id': 2,
                  'company_id': 20,
                  'company_name': 'Empresa B',
                  'role': 'ASG_MANAGER',
                  'joined_at': '2026-01-01T00:00:00Z',
                },
              ];
        final dio = Dio()..httpClientAdapter = adapter;

        final container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            sharedPreferencesProvider.overrideWithValue(prefs),
            apiClientProvider.overrideWithValue(
              ApiClient(
                baseUri: Uri.parse('https://api.metricasg.test'),
                sessionStore: store,
                dio: dio,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(authStateProvider.notifier)
            .setAuthenticated(
              accessToken: 'tok',
              user: const StoredUserSummary(
                id: 1,
                name: 'User',
                email: 'u@empresa.com',
                role: 'user',
              ),
            );
        container.read(companyContextProvider);
        await Future<void>.delayed(Duration.zero);
        await container.read(companyContextProvider.notifier).loadMemberships();
        expect(container.read(companyContextProvider).selectedCompanyId, 10);
        expect(prefs.getInt('metricasg_selected_company_id'), 10);

        final started = Completer<void>();
        final release = Completer<void>();
        prefs.setIntStarted = started;
        prefs.setIntRelease = release;

        final selectFuture = container
            .read(companyContextProvider.notifier)
            .selectCompany(20);
        await started.future;
        expect(prefs.writtenCompanyIds.last, 20);

        // Evaluation locks while prefs.setInt(20) is suspended
        container
            .read(companyContextProvider.notifier)
            .setLockedByEvaluation(true);

        release.complete();
        final ok = await selectFuture;

        expect(ok, isFalse);
        expect(
          container.read(companyContextProvider).lockedByEvaluation,
          isTrue,
        );
        expect(container.read(companyContextProvider).selectedCompanyId, 10);
        expect(prefs.getInt('metricasg_selected_company_id'), 10);
      },
    );

    test(
      'selectCompany during effective prefs write followed by clear leaves null in memory and prefs',
      () async {
        final store = _ControlledSessionStore();
        final prefs = _DelayedPrefs();
        final adapter =
            _MembershipsAdapter()
              ..items = [
                {
                  'membership_id': 1,
                  'company_id': 10,
                  'company_name': 'Empresa A',
                  'role': 'COMPANY_ADMIN',
                  'joined_at': '2026-01-01T00:00:00Z',
                },
                {
                  'membership_id': 2,
                  'company_id': 20,
                  'company_name': 'Empresa B',
                  'role': 'ASG_MANAGER',
                  'joined_at': '2026-01-01T00:00:00Z',
                },
              ];
        final dio = Dio()..httpClientAdapter = adapter;

        final container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            sharedPreferencesProvider.overrideWithValue(prefs),
            apiClientProvider.overrideWithValue(
              ApiClient(
                baseUri: Uri.parse('https://api.metricasg.test'),
                sessionStore: store,
                dio: dio,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(authStateProvider.notifier)
            .setAuthenticated(
              accessToken: 'tok',
              user: const StoredUserSummary(
                id: 1,
                name: 'User',
                email: 'u@empresa.com',
                role: 'user',
              ),
            );
        container.read(companyContextProvider);
        await Future<void>.delayed(Duration.zero);
        await container.read(companyContextProvider.notifier).loadMemberships();

        final started = Completer<void>();
        final release = Completer<void>();
        prefs.setIntStarted = started;
        prefs.setIntRelease = release;

        final selectFuture = container
            .read(companyContextProvider.notifier)
            .selectCompany(20);
        await started.future;
        expect(prefs.writtenCompanyIds.last, 20);

        final clearFuture =
            container.read(companyContextProvider.notifier).clear();
        release.complete();

        final selected = await selectFuture;
        await clearFuture;

        expect(selected, isFalse);
        expect(
          container.read(companyContextProvider).selectedCompanyId,
          isNull,
        );
        expect(container.read(companyContextProvider).loading, isFalse);
        expect(prefs.getInt('metricasg_selected_company_id'), isNull);
      },
    );
  });

  group('AUD-M12-04 ApiClient & AuthStateNotifier coordination', () {
    test(
      'stale refresh failure from old authGeneration does not clear or expire new session',
      () async {
        final store = _ControlledSessionStore()..refreshToken = 'ref-1';
        final refreshAdapter = _RefreshFailureAdapter();
        final refreshDio = Dio()..httpClientAdapter = refreshAdapter;

        late ProviderContainer container;
        final apiClient = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: store,
          refreshDio: refreshDio,
          onSessionExpired: () async {
            await container
                .read(authStateProvider.notifier)
                .forceExpireSession();
          },
        );

        container = ProviderContainer(
          overrides: [
            sessionStoreProvider.overrideWithValue(store),
            apiClientProvider.overrideWithValue(apiClient),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(authStateProvider.notifier)
            .setAuthenticated(
              accessToken: 'tok-1',
              refreshToken: 'ref-1',
              user: const StoredUserSummary(
                id: 10,
                name: 'User 10',
                email: 'u10@empresa.com',
                role: 'user',
              ),
            );
        final gen1 = apiClient.authGeneration;

        final refreshFuture = apiClient.refreshAccessTokenSingleFlight(gen1);
        await refreshAdapter.refreshStarted.future;

        // New session authenticates while old refresh is in flight
        await container
            .read(authStateProvider.notifier)
            .setAuthenticated(
              accessToken: 'tok-2',
              refreshToken: 'ref-2',
              user: const StoredUserSummary(
                id: 20,
                name: 'User 20',
                email: 'u20@empresa.com',
                role: 'user',
              ),
            );

        final clearsBefore = store.clearAllCalls;
        refreshAdapter.refreshRelease.complete();
        final refreshed = await refreshFuture;

        expect(refreshed, isNull);
        expect(store.clearAllCalls, clearsBefore);
        expect(container.read(authStateProvider).isAuthenticated, isTrue);
        expect(container.read(authStateProvider).user?.id, 20);
        expect(store.accessToken, 'tok-2');
      },
    );
  });
}
