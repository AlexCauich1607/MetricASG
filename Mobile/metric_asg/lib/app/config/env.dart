import 'package:flutter/foundation.dart';

/// Configuración de entorno inyectada en compilación mediante `--dart-define`.
class AppEnv {
  const AppEnv._();

  static const String rawApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static String? validateBaseUrl(String raw, {bool isRelease = kReleaseMode}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Falta configurar API_BASE_URL mediante --dart-define.';
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return 'La URL configurada en API_BASE_URL no es válida.';
    }

    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') {
      return 'API_BASE_URL debe usar el esquema HTTPS o HTTP.';
    }

    if (isRelease && scheme != 'https') {
      return 'Las compilaciones release requieren HTTPS en API_BASE_URL.';
    }

    return null;
  }

  static String? get configurationError => validateBaseUrl(rawApiBaseUrl);

  static bool get isConfigured => configurationError == null;

  static Uri? get baseUri {
    if (!isConfigured) {
      return null;
    }
    final trimmed = rawApiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse(trimmed);
  }

  static String get baseUrl => baseUri?.toString() ?? '';
}
