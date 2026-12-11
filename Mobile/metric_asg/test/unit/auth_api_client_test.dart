import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

    test(
      'rejects malformed, protocol-relative, credential-embedded, and mismatched origin URIs in isAuthorizedTarget',
      () {
        final client = ApiClient(
          baseUri: Uri.parse('https://api.example.com'),
          sessionStore: InMemorySessionStore(),
        );

        expect(
          client.isAuthorizedTarget(Uri.parse('/api/users/profile/me')),
          isTrue,
        );
        expect(
          client.isAuthorizedTarget(
            Uri.parse('https://API.EXAMPLE.COM:443/api/users/profile/me'),
          ),
          isTrue,
        );
        expect(
          client.isAuthorizedTarget(Uri.parse('https:///path-without-host')),
          isFalse,
        );
        expect(
          client.isAuthorizedTarget(Uri.parse('//evil.attacker.com/steal')),
          isFalse,
        );
        expect(
          client.isAuthorizedTarget(
            Uri.parse('https://user:pass@api.example.com/api/users'),
          ),
          isFalse,
        );
        expect(
          client.isAuthorizedTarget(
            Uri.parse('https://api.example.com.evil.com/api/users'),
          ),
          isFalse,
        );
        expect(
          client.isAuthorizedTarget(
            Uri.parse('http://api.example.com/api/users'),
          ),
          isFalse,
        );
        expect(
          client.isAuthorizedTarget(
            Uri.parse('https://api.example.com:8443/api/users'),
          ),
          isFalse,
        );
        expect(
          client.isAuthorizedTarget(Uri.parse('ftp://api.example.com/file')),
          isFalse,
        );
      },
    );

    test(
      'does not follow HTTP 302/307/308 redirects (same-origin or cross-port) or leak Authorization, Cookie, or POST body, while allowing normal 200 responses',
      () async {
        final primaryRequests = <Map<String, dynamic>>[];
        final secondaryRequests = <Map<String, dynamic>>[];
        final secondaryServer = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        secondaryServer.listen((HttpRequest req) async {
          final body = await utf8.decoder.bind(req).join();
          secondaryRequests.add({
            'method': req.method,
            'auth': req.headers.value('authorization'),
            'cookie': req.headers.value('cookie'),
            'body': body,
          });
          req.response.statusCode = 200;
          await req.response.close();
        });

        final primaryServer = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        primaryServer.listen((HttpRequest req) async {
          final body = await utf8.decoder.bind(req).join();
          primaryRequests.add({
            'method': req.method,
            'path': req.uri.path,
            'auth': req.headers.value('authorization'),
            'cookie': req.headers.value('cookie'),
            'body': body,
          });
          if (req.uri.path == '/api/normal-ok') {
            req.response.statusCode = 200;
            req.response.headers.contentType = ContentType.json;
            req.response.write('{"ok":true}');
            await req.response.close();
            return;
          }
          final target =
              req.uri.path == '/api/redirect-same-302'
                  ? '/api/normal-ok'
                  : 'http://127.0.0.1:${secondaryServer.port}/captured';
          if (req.uri.path == '/api/redirect-302' ||
              req.uri.path == '/api/redirect-same-302') {
            req.response.statusCode = 302;
          } else if (req.uri.path == '/api/redirect-307') {
            req.response.statusCode = 307;
          } else {
            req.response.statusCode = 308;
          }
          req.response.headers.set('location', target);
          await req.response.close();
        });

        try {
          final store = InMemorySessionStore();
          await store.writeTokens(
            accessToken: 'synthetic-access-jwt',
            refreshToken: 'synthetic-refresh-jwt',
          );
          final client = ApiClient(
            baseUri: Uri.parse('http://127.0.0.1:${primaryServer.port}'),
            sessionStore: store,
          );

          // 1. Normal 200 request succeeds
          final okResp = await client.get<dynamic>('/api/normal-ok');
          expect(okResp.statusCode, 200);
          expect(okResp.data, {'ok': true});

          // 2. Same-origin 302 is rejected with status 302 (not connection error)
          await expectLater(
            () => client.get<dynamic>('/api/redirect-same-302'),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.statusCode, 'statusCode', 302)
                  .having((e) => e.isNetworkError, 'isNetworkError', false),
            ),
          );

          // 3. Cross-port GET 302 rejected with status 302
          await expectLater(
            () => client.get<dynamic>('/api/redirect-302'),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.statusCode, 'statusCode', 302)
                  .having((e) => e.isNetworkError, 'isNetworkError', false),
            ),
          );

          // 4. Cross-port POST 307 with credentials in body rejected with status 307
          await expectLater(
            () => client.post<dynamic>(
              '/api/redirect-307',
              data: {'email': 'u@test.local', 'password': 'SyntheticPass1!'},
            ),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.statusCode, 'statusCode', 307)
                  .having((e) => e.isNetworkError, 'isNetworkError', false),
            ),
          );

          // 5. Cross-port POST 308 refresh-token with Cookie rejected with status 308
          await expectLater(
            () => client.post<dynamic>(
              '/api/auth/refresh-token',
              data: const <String, dynamic>{},
            ),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.statusCode, 'statusCode', 308)
                  .having((e) => e.isNetworkError, 'isNetworkError', false),
            ),
          );

          expect(primaryRequests.length, 5);
          expect(primaryRequests[0]['path'], '/api/normal-ok');
          expect(primaryRequests[1]['path'], '/api/redirect-same-302');
          expect(primaryRequests[2]['path'], '/api/redirect-302');
          expect(primaryRequests[3]['path'], '/api/redirect-307');
          expect(primaryRequests[4]['path'], '/api/auth/refresh-token');
          expect(secondaryRequests, isEmpty);
        } finally {
          await primaryServer.close(force: true);
          await secondaryServer.close(force: true);
        }
      },
    );

    test(
      'internal _refreshDio does not follow 307 redirect triggered during 401 refresh flow and preserves legitimate refresh',
      () async {
        final primaryRequests = <Map<String, dynamic>>[];
        final secondaryRequests = <Map<String, dynamic>>[];
        var returnRedirectOnRefresh = true;
        var protectedCalls = 0;

        final secondaryServer = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        secondaryServer.listen((HttpRequest req) async {
          await req.drain<void>();
          secondaryRequests.add({
            'method': req.method,
            'path': req.uri.path,
            'cookie': req.headers.value('cookie'),
          });
          req.response.statusCode = 200;
          await req.response.close();
        });

        final primaryServer = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        primaryServer.listen((HttpRequest req) async {
          await req.drain<void>();
          primaryRequests.add({
            'method': req.method,
            'path': req.uri.path,
            'auth': req.headers.value('authorization'),
            'cookie': req.headers.value('cookie'),
          });

          if (req.uri.path == '/api/protected') {
            protectedCalls++;
            if (protectedCalls == 1 || protectedCalls == 2) {
              req.response.statusCode = 401;
              req.response.headers.contentType = ContentType.json;
              req.response.write('{"detail":"Expired"}');
              await req.response.close();
              return;
            }
            req.response.statusCode = 200;
            req.response.headers.contentType = ContentType.json;
            req.response.write('{"ok":true}');
            await req.response.close();
            return;
          }

          if (req.uri.path == '/api/auth/refresh-token') {
            if (returnRedirectOnRefresh) {
              req.response.statusCode = 307;
              req.response.headers.set(
                'location',
                'http://127.0.0.1:${secondaryServer.port}/steal-refresh',
              );
              await req.response.close();
              return;
            }
            req.response.statusCode = 200;
            req.response.headers.contentType = ContentType.json;
            req.response.headers.add(
              'set-cookie',
              'refresh_token=rotated-synthetic-refresh; HttpOnly; Path=/',
            );
            req.response.write('{"token":"rotated-synthetic-access"}');
            await req.response.close();
            return;
          }

          req.response.statusCode = 404;
          await req.response.close();
        });

        try {
          // 1. 401 -> _refreshDio hits 307 redirect: must NOT follow to secondaryServer
          var expiredCalled = false;
          final store = InMemorySessionStore();
          await store.writeTokens(
            accessToken: 'expired-synthetic-access',
            refreshToken: 'synthetic-refresh-jwt',
          );
          final client = ApiClient(
            baseUri: Uri.parse('http://127.0.0.1:${primaryServer.port}'),
            sessionStore: store,
            onSessionExpired: () async {
              expiredCalled = true;
            },
          );

          await expectLater(
            () => client.get<dynamic>('/api/protected'),
            throwsA(
              isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401),
            ),
          );
          expect(expiredCalled, isTrue);
          expect(secondaryRequests, isEmpty);
          expect(await store.readAccessToken(), isNull);
          expect(await store.readRefreshToken(), isNull);
          expect(
            primaryRequests.any(
              (r) =>
                  r['path'] == '/api/auth/refresh-token' &&
                  r['cookie'] == 'refresh_token=synthetic-refresh-jwt',
            ),
            isTrue,
          );

          // 2. Legitimate refresh flow without redirect succeeds
          returnRedirectOnRefresh = false;
          await store.writeTokens(
            accessToken: 'expired-synthetic-access-2',
            refreshToken: 'synthetic-refresh-jwt-2',
          );
          final okResp = await client.get<dynamic>('/api/protected');
          expect(okResp.statusCode, 200);
          expect(okResp.data, {'ok': true});
          expect(await store.readAccessToken(), 'rotated-synthetic-access');
          expect(await store.readRefreshToken(), 'rotated-synthetic-refresh');
        } finally {
          await primaryServer.close(force: true);
          await secondaryServer.close(force: true);
        }
      },
    );
  });
}
