import 'dart:async';

import 'package:dio/dio.dart';

import 'api_exception.dart';
import 'cookie_parser.dart';
import '../session/session_store.dart';

typedef SessionExpiredCallback = Future<void> Function();
typedef StorageSerializer = Future<T> Function<T>(Future<T> Function() action);

/// Cliente HTTP centralizado con manejo de Bearer JWT, cookie `refresh_token`,
/// renovación single-flight, aislamiento de origen e invalidación por generación.
class ApiClient {
  ApiClient({
    required Uri? baseUri,
    required SessionStorage sessionStore,
    Dio? dio,
    Dio? refreshDio,
    this.onSessionExpired,
    StorageSerializer? runSerializedStorage,
  }) : _baseUri = baseUri,
       _sessionStore = sessionStore,
       _runSerializedStorage = runSerializedStorage,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: baseUri?.toString() ?? '',
               followRedirects: false,
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 30),
               sendTimeout: const Duration(seconds: 30),
               headers: const {'Accept': 'application/json'},
             ),
           ),
       _refreshDio =
           refreshDio ??
           Dio(
             BaseOptions(
               baseUrl: baseUri?.toString() ?? '',
               followRedirects: false,
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 20),
               headers: const {'Accept': 'application/json'},
             ),
           ) {
    _dio.interceptors.add(_AuthInterceptor(this));
  }

  final Uri? _baseUri;
  final SessionStorage _sessionStore;
  final Dio _dio;
  final Dio _refreshDio;
  final SessionExpiredCallback? onSessionExpired;
  final StorageSerializer? _runSerializedStorage;

  int _authGeneration = 0;
  int _logoutDepth = 0;
  ({int generation, Completer<String?> completer})? _inFlightRefresh;
  Future<void> _internalStorageChain = Future<void>.value();

  final Set<CancelToken> _activeTokens = <CancelToken>{};

  int get authGeneration => _authGeneration;
  bool get _isLoggingOut => _logoutDepth > 0;
  bool get isLoggingOut => _isLoggingOut;
  bool get isConfigured => _baseUri != null;

  Future<T> _runSerialized<T>(Future<T> Function() action) {
    final external = _runSerializedStorage;
    if (external != null) {
      return external<T>(action);
    }
    final completer = Completer<T>();
    _internalStorageChain = _internalStorageChain.then((_) async {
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

  Dio get rawDio => _dio;

  CancelToken createCancelToken() {
    final token = CancelToken();
    _activeTokens.add(token);
    return token;
  }

  void releaseCancelToken(CancelToken? token) {
    if (token != null) {
      _activeTokens.remove(token);
    }
  }

  void cancelAllPending([String reason = 'Context invalidated']) {
    final copy = List<CancelToken>.from(_activeTokens);
    _activeTokens.clear();
    for (final token in copy) {
      if (!token.isCancelled) {
        token.cancel(reason);
      }
    }
  }

  void beginLogout() {
    _logoutDepth++;
    _authGeneration++;
    cancelAllPending('Logout started');
  }

  void finishLogout() {
    if (_logoutDepth > 0) {
      _logoutDepth--;
    }
  }

  void bumpGeneration() {
    _authGeneration++;
  }

  bool isAuthorizedTarget(Uri target) {
    final base = _baseUri;
    if (base == null) {
      return false;
    }
    if (!target.hasScheme && target.hasAuthority) {
      // Bloquear referencias relativas al esquema (p. ej. //evil.com/path).
      return false;
    }
    if (target.hasScheme && target.host.isEmpty) {
      // Rechazar URIs malformadas con esquema presente pero host vacío.
      return false;
    }
    final resolved = !target.hasScheme ? base.resolveUri(target) : target;
    final scheme = resolved.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return false;
    }
    if (resolved.host.isEmpty || resolved.userInfo.isNotEmpty) {
      return false;
    }
    final targetPort =
        resolved.hasPort ? resolved.port : _defaultPort(scheme);
    final baseScheme = base.scheme.toLowerCase();
    if (baseScheme != 'http' && baseScheme != 'https') {
      return false;
    }
    final basePort = base.hasPort ? base.port : _defaultPort(baseScheme);
    return scheme == baseScheme &&
        resolved.host.toLowerCase() == base.host.toLowerCase() &&
        targetPort == basePort;
  }

  static int _defaultPort(String scheme) {
    return scheme.toLowerCase() == 'https' ? 443 : 80;
  }

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    ResponseType responseType = ResponseType.json,
  }) async {
    _ensureConfigured();
    final token = cancelToken ?? createCancelToken();
    try {
      return await _dio.get<T>(
        path,
        queryParameters: queryParameters,
        cancelToken: token,
        options: Options(responseType: responseType),
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } finally {
      if (cancelToken == null) {
        releaseCancelToken(token);
      }
    }
  }

  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Options? options,
    ProgressCallback? onSendProgress,
  }) async {
    _ensureConfigured();
    final token = cancelToken ?? createCancelToken();
    try {
      return await _dio.post<T>(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: token,
        options: options,
        onSendProgress: onSendProgress,
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } finally {
      if (cancelToken == null) {
        releaseCancelToken(token);
      }
    }
  }

  Future<Response<T>> patch<T>(
    String path, {
    dynamic data,
    CancelToken? cancelToken,
  }) async {
    _ensureConfigured();
    final token = cancelToken ?? createCancelToken();
    try {
      return await _dio.patch<T>(path, data: data, cancelToken: token);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } finally {
      if (cancelToken == null) {
        releaseCancelToken(token);
      }
    }
  }

  Future<Response<T>> put<T>(
    String path, {
    dynamic data,
    CancelToken? cancelToken,
  }) async {
    _ensureConfigured();
    final token = cancelToken ?? createCancelToken();
    try {
      return await _dio.put<T>(path, data: data, cancelToken: token);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } finally {
      if (cancelToken == null) {
        releaseCancelToken(token);
      }
    }
  }

  Future<Response<T>> delete<T>(String path, {CancelToken? cancelToken}) async {
    _ensureConfigured();
    final token = cancelToken ?? createCancelToken();
    try {
      return await _dio.delete<T>(path, cancelToken: token);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    } finally {
      if (cancelToken == null) {
        releaseCancelToken(token);
      }
    }
  }

  void _ensureConfigured() {
    if (!isConfigured) {
      throw const ApiException(
        message: 'La URL de la API no está configurada.',
        isNetworkError: true,
      );
    }
  }

  Future<String?> refreshAccessTokenSingleFlight(int requestGeneration) async {
    if (_isLoggingOut || requestGeneration != _authGeneration) {
      return null;
    }

    final existing = _inFlightRefresh;
    if (existing != null && existing.generation == requestGeneration) {
      return existing.completer.future;
    }

    final completer = Completer<String?>();
    final currentRefresh = (
      generation: requestGeneration,
      completer: completer,
    );
    _inFlightRefresh = currentRefresh;

    try {
      final refreshToken = await _sessionStore.readRefreshToken();
      if (_isLoggingOut || requestGeneration != _authGeneration) {
        completer.complete(null);
        return null;
      }
      if (refreshToken == null || refreshToken.isEmpty) {
        await _handleRefreshFailure(requestGeneration);
        completer.complete(null);
        return null;
      }

      final response = await _refreshDio.post<Map<String, dynamic>>(
        '/api/auth/refresh-token',
        data: const <String, dynamic>{},
        options: Options(
          headers: <String, dynamic>{'Cookie': 'refresh_token=$refreshToken'},
        ),
      );

      if (_isLoggingOut || requestGeneration != _authGeneration) {
        completer.complete(null);
        return null;
      }

      final body = response.data;
      final newAccess = body?['token'] as String?;
      final rotatedRefresh = extractCookieValue(
        response.headers.map['set-cookie'],
        'refresh_token',
      );

      if (newAccess == null || newAccess.isEmpty) {
        await _handleRefreshFailure(requestGeneration);
        completer.complete(null);
        return null;
      }

      final persisted = await _runSerialized(() async {
        if (_isLoggingOut || requestGeneration != _authGeneration) {
          return false;
        }
        await _sessionStore.writeTokens(
          accessToken: newAccess,
          refreshToken: rotatedRefresh,
        );
        return true;
      });

      if (!persisted || _isLoggingOut || requestGeneration != _authGeneration) {
        completer.complete(null);
        return null;
      }

      completer.complete(newAccess);
      return newAccess;
    } catch (_) {
      await _handleRefreshFailure(requestGeneration);
      if (!completer.isCompleted) {
        completer.complete(null);
      }
      return null;
    } finally {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
      if (identical(_inFlightRefresh, currentRefresh)) {
        _inFlightRefresh = null;
      }
    }
  }

  Future<void> _handleRefreshFailure(int requestGeneration) async {
    final shouldExpire = await _runSerialized(() async {
      if (_isLoggingOut || requestGeneration != _authGeneration) {
        return false;
      }
      await _sessionStore.clearAll();
      return !_isLoggingOut && requestGeneration == _authGeneration;
    });
    if (shouldExpire && onSessionExpired != null) {
      await onSessionExpired!.call();
    }
  }

  Future<void> persistCookiesFromResponse(
    Response<dynamic> response, {
    int? requestGeneration,
  }) {
    if (!isAuthorizedTarget(response.requestOptions.uri)) {
      return Future<void>.value();
    }
    final refreshCookie = extractCookieValue(
      response.headers.map['set-cookie'],
      'refresh_token',
    );
    if (refreshCookie == null || refreshCookie.isEmpty) {
      return Future<void>.value();
    }
    return _runSerialized(() async {
      if (_isLoggingOut ||
          (requestGeneration != null && requestGeneration != _authGeneration)) {
        return;
      }
      final access = await _sessionStore.readAccessToken() ?? '';
      if (_isLoggingOut ||
          (requestGeneration != null && requestGeneration != _authGeneration)) {
        return;
      }
      await _sessionStore.writeTokens(
        accessToken: access,
        refreshToken: refreshCookie,
      );
    });
  }
}

class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this._client);

  final ApiClient _client;

  static const _genKey = '_asgAuthGen';
  static const _retriedKey = '_asgRetried';

  bool _isAuthCookieRoute(String path) {
    return path.endsWith('/api/auth/refresh-token') ||
        path.endsWith('/api/auth/logout');
  }

  bool _isNoRefreshRoute(String path) {
    return path.endsWith('/api/auth/login') ||
        path.endsWith('/api/auth/register') ||
        path.endsWith('/api/auth/refresh-token') ||
        path.endsWith('/api/auth/logout');
  }

  bool _isSafeRetryMethod(String method) {
    final upper = method.toUpperCase();
    return upper == 'GET' || upper == 'HEAD';
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final generation = _client.authGeneration;
    options.extra[_genKey] = generation;

    if (!_client.isAuthorizedTarget(options.uri)) {
      handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.cancel,
          message: 'Blocked request to unauthorized host',
        ),
      );
      return;
    }

    if (_isAuthCookieRoute(options.path)) {
      final refreshToken = await _client._sessionStore.readRefreshToken();
      if (refreshToken != null && refreshToken.isNotEmpty) {
        options.headers['Cookie'] = 'refresh_token=$refreshToken';
      }
    }

    if (!options.path.endsWith('/api/auth/refresh-token') &&
        !options.path.endsWith('/api/auth/login') &&
        !options.path.endsWith('/api/auth/register')) {
      final accessToken = await _client._sessionStore.readAccessToken();
      if (accessToken != null && accessToken.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $accessToken';
      }
    }

    if (!options.path.endsWith('/api/auth/logout') &&
        (_client.isLoggingOut || generation != _client.authGeneration)) {
      handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.cancel,
          message: 'Request cancelled due to session change',
        ),
      );
      return;
    }

    handler.next(options);
  }

  @override
  Future<void> onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    final requestGen = response.requestOptions.extra[_genKey] as int?;
    if (_client.isLoggingOut ||
        (requestGen != null && requestGen != _client.authGeneration)) {
      handler.reject(
        DioException(
          requestOptions: response.requestOptions,
          type: DioExceptionType.cancel,
          message: 'Response discarded due to session change',
        ),
      );
      return;
    }

    await _client.persistCookiesFromResponse(
      response,
      requestGeneration: requestGen,
    );
    if (_client.isLoggingOut ||
        (requestGen != null && requestGen != _client.authGeneration)) {
      handler.reject(
        DioException(
          requestOptions: response.requestOptions,
          type: DioExceptionType.cancel,
          message: 'Response discarded due to session change',
        ),
      );
      return;
    }
    handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final requestGen =
        (options.extra[_genKey] as int?) ?? _client.authGeneration;
    final alreadyRetried = options.extra[_retriedKey] == true;
    final statusCode = err.response?.statusCode;

    if (statusCode == 401 &&
        !alreadyRetried &&
        !_client.isLoggingOut &&
        requestGen == _client.authGeneration &&
        !_isNoRefreshRoute(options.path)) {
      final newToken = await _client.refreshAccessTokenSingleFlight(requestGen);
      if (newToken == null ||
          _client.isLoggingOut ||
          requestGen != _client.authGeneration) {
        handler.next(err);
        return;
      }

      // No reenviar automáticamente operaciones mutables tras un 401.
      if (!_isSafeRetryMethod(options.method)) {
        handler.next(err);
        return;
      }

      final retryOptions = options.copyWith(
        headers: <String, dynamic>{
          ...options.headers,
          'Authorization': 'Bearer $newToken',
        },
        extra: <String, dynamic>{...options.extra, _retriedKey: true},
      );

      try {
        final retryResponse = await _client.rawDio.fetch<dynamic>(retryOptions);
        handler.resolve(retryResponse);
        return;
      } on DioException catch (retryErr) {
        handler.next(retryErr);
        return;
      }
    }

    handler.next(err);
  }
}
