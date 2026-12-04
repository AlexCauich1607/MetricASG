import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Resumen mínimo del usuario autenticado (nunca incluye contraseña).
class StoredUserSummary {
  const StoredUserSummary({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.profilePhoto,
  });

  final int id;
  final String name;
  final String email;
  final String role;
  final String? profilePhoto;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'role': role,
    'profile_photo': profilePhoto,
  };

  factory StoredUserSummary.fromJson(Map<String, dynamic> json) {
    return StoredUserSummary(
      id: (json['id'] as num).toInt(),
      name: (json['name'] as String?) ?? '',
      email: (json['email'] as String?) ?? '',
      role: (json['role'] as String?) ?? 'user',
      profilePhoto: json['profile_photo'] as String?,
    );
  }
}

/// Contrato de almacenamiento seguro de sesión para permitir pruebas sin plataforma nativa.
abstract class SessionStorage {
  Future<String?> readAccessToken();
  Future<String?> readRefreshToken();
  Future<StoredUserSummary?> readUserSummary();

  Future<void> writeTokens({required String accessToken, String? refreshToken});

  Future<void> writeUserSummary(StoredUserSummary user);
  Future<void> clearAll();
}

/// Implementación segura respaldada por KeyStore / EncryptedSharedPreferences en Android.
class SecureSessionStore implements SessionStorage {
  SecureSessionStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          );

  static const _accessTokenKey = 'asg_access_token';
  static const _refreshTokenKey = 'asg_refresh_token';
  static const _userSummaryKey = 'asg_user_summary';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readAccessToken() => _storage.read(key: _accessTokenKey);

  @override
  Future<String?> readRefreshToken() => _storage.read(key: _refreshTokenKey);

  @override
  Future<StoredUserSummary?> readUserSummary() async {
    final raw = await _storage.read(key: _userSummaryKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return StoredUserSummary.fromJson(decoded);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  @override
  Future<void> writeTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    await _storage.write(key: _accessTokenKey, value: accessToken);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _storage.write(key: _refreshTokenKey, value: refreshToken);
    }
  }

  @override
  Future<void> writeUserSummary(StoredUserSummary user) {
    return _storage.write(
      key: _userSummaryKey,
      value: jsonEncode(user.toJson()),
    );
  }

  @override
  Future<void> clearAll() async {
    await Future.wait([
      _storage.delete(key: _accessTokenKey),
      _storage.delete(key: _refreshTokenKey),
      _storage.delete(key: _userSummaryKey),
    ]);
  }
}

/// Almacenamiento en memoria para pruebas unitarias y de widgets.
class InMemorySessionStore implements SessionStorage {
  String? _accessToken;
  String? _refreshToken;
  StoredUserSummary? _userSummary;

  @override
  Future<String?> readAccessToken() async => _accessToken;

  @override
  Future<String?> readRefreshToken() async => _refreshToken;

  @override
  Future<StoredUserSummary?> readUserSummary() async => _userSummary;

  @override
  Future<void> writeTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    _accessToken = accessToken;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      _refreshToken = refreshToken;
    }
  }

  @override
  Future<void> writeUserSummary(StoredUserSummary user) async {
    _userSummary = user;
  }

  @override
  Future<void> clearAll() async {
    _accessToken = null;
    _refreshToken = null;
    _userSummary = null;
  }
}
