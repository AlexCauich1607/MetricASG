import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metric_asg/app/config/env.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/network/cookie_parser.dart';
import 'package:metric_asg/core/session/session_store.dart';

typedef AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.handler);

  final AdapterHandler handler;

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
  group('AppEnv validation', () {
    test('rejects empty base url and HTTP in release mode', () {
      expect(AppEnv.validateBaseUrl(''), isNotNull);
      expect(
        AppEnv.validateBaseUrl('http://api.metricasg.test', isRelease: true),
        isNotNull,
      );
      expect(
        AppEnv.validateBaseUrl('https://api.metricasg.test', isRelease: true),
        isNull,
      );
      expect(
        AppEnv.validateBaseUrl('http://10.0.2.2:8000', isRelease: false),
        isNull,
      );
    });
  });

  group('Cookie parser', () {
    test('extracts refresh_token from Set-Cookie list', () {
      final token = extractCookieValue([
        'other=1; Path=/',
        'refresh_token=abc.def.ghi; HttpOnly; SameSite=lax',
      ], 'refresh_token');
      expect(token, 'abc.def.ghi');
    });
  });

  group('ApiClient auth security & single-flight refresh', () {
    test(
      'performs single-flight refresh and rotates refresh_token on concurrent 401 GETs',
      () async {
        final store = InMemorySessionStore();
        await store.writeTokens(
          accessToken: 'expired-access',
          refreshToken: 'refresh-1',
        );

        var refreshCalls = 0;
        var protectedCalls = 0;
        String? sentRefreshCookie;

        final mainDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
        mainDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          protectedCalls++;
          final authHeader = options.headers['Authorization'];
          if (authHeader == 'Bearer expired-access') {
            return _jsonResponse(401, {'detail': 'Invalid or expired token'});
          }
          if (authHeader == 'Bearer fresh-access') {
            return _jsonResponse(200, {'ok': true});
          }
          return _jsonResponse(401, {'detail': 'Unexpected'});
        });

        final refreshDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
        refreshDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          refreshCalls++;
          sentRefreshCookie = options.headers['Cookie'] as String?;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return _jsonResponse(
            200,
            {'token': 'fresh-access'},
            headers: {
              'set-cookie': ['refresh_token=refresh-2; HttpOnly; SameSite=lax'],
            },
          );
        });

        final client = ApiClient(
          baseUri: Uri.parse('https://api.example.com'),
          sessionStore: store,
          dio: mainDio,
          refreshDio: refreshDio,
        );

        final responses = await Future.wait([
          client.get<Map<String, dynamic>>('/api/companies/me/memberships'),
          client.get<Map<String, dynamic>>('/api/users/profile/me'),
          client.get<Map<String, dynamic>>('/api/evaluations/results/me'),
        ]);

        expect(refreshCalls, 1);
        expect(sentRefreshCookie, 'refresh_token=refresh-1');
        expect(protectedCalls, 6);
        expect(await store.readAccessToken(), 'fresh-access');
        expect(await store.readRefreshToken(), 'refresh-2');
        for (final res in responses) {
          expect(res.data?['ok'], isTrue);
        }
      },
    );

    test(
      'prevents infinite refresh loop when retried GET still returns 401',
      () async {
        final store = InMemorySessionStore();
        await store.writeTokens(
          accessToken: 'expired-access',
          refreshToken: 'refresh-1',
        );

        var refreshCalls = 0;
        var expiredTriggered = false;

        final mainDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
        mainDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          return _jsonResponse(401, {'detail': 'Invalid or expired token'});
        });

        final refreshDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
        refreshDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          refreshCalls++;
          return _jsonResponse(200, {'token': 'still-rejected'});
        });

        final client = ApiClient(
          baseUri: Uri.parse('https://api.example.com'),
          sessionStore: store,
          dio: mainDio,
          refreshDio: refreshDio,
          onSessionExpired: () async {
            expiredTriggered = true;
          },
        );

        await expectLater(
          () => client.get<dynamic>('/api/users/profile/me'),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'status', 401),
          ),
        );

        expect(refreshCalls, 1);
        expect(expiredTriggered, isFalse);
      },
    );

    test(
      'does NOT automatically replay mutable POST requests after 401',
      () async {
        final store = InMemorySessionStore();
        await store.writeTokens(
          accessToken: 'expired-access',
          refreshToken: 'refresh-1',
        );

        var postCalls = 0;
        var refreshCalls = 0;

        final mainDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
        mainDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          postCalls++;
          return _jsonResponse(401, {'detail': 'Invalid or expired token'});
        });

        final refreshDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
        refreshDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          refreshCalls++;
          return _jsonResponse(200, {'token': 'fresh-access'});
        });

        final client = ApiClient(
          baseUri: Uri.parse('https://api.example.com'),
          sessionStore: store,
          dio: mainDio,
          refreshDio: refreshDio,
        );

        await expectLater(
          () => client.post<dynamic>('/api/evaluations/submit', data: {}),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'status', 401),
          ),
        );

        expect(refreshCalls, 1);
        expect(postCalls, 1);
      },
    );

    test(
      'blocks sending tokens or cookies to unauthorized external host',
      () async {
        final store = InMemorySessionStore();
        await store.writeTokens(
          accessToken: 'secret-token',
          refreshToken: 'secret-refresh',
        );

        var adapterCalled = false;
        final mainDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
        mainDio.httpClientAdapter = _FakeHttpAdapter((options) async {
          adapterCalled = true;
          return _jsonResponse(200, {});
        });

        final client = ApiClient(
          baseUri: Uri.parse('https://api.example.com'),
          sessionStore: store,
          dio: mainDio,
        );

        await expectLater(
          () => client.get<dynamic>('https://evil.attacker.com/steal'),
          throwsA(
            isA<ApiException>().having((e) => e.isCancelled, 'cancelled', true),
          ),
        );

        expect(adapterCalled, isFalse);
      },
    );

    test(
      'expires session and clears store when refresh fails with 401',
      () async {
        final store = InMemorySessionStore();
        await store.writeTokens(
          accessToken: 'expired-access',
          refreshToken: 'revoked-refresh',
        );

        var sessionExpiredCalled = false;
        final mainDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
        mainDio.httpClientAdapter = _FakeHttpAdapter(
          (_) async => _jsonResponse(401, {'detail': 'Expired'}),
        );
        final refreshDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
        refreshDio.httpClientAdapter = _FakeHttpAdapter(
          (_) async =>
              _jsonResponse(401, {'detail': 'Refresh session revoked'}),
        );

        final client = ApiClient(
          baseUri: Uri.parse('https://api.example.com'),
          sessionStore: store,
          dio: mainDio,
          refreshDio: refreshDio,
          onSessionExpired: () async {
            sessionExpiredCalled = true;
          },
        );

        await expectLater(
          () => client.get<dynamic>('/api/users/profile/me'),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'status', 401),
          ),
        );

        expect(sessionExpiredCalled, isTrue);
        expect(await store.readAccessToken(), isNull);
        expect(await store.readRefreshToken(), isNull);
      },
    );
  });
}
