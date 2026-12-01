/// Extrae una cookie por nombre desde las cabeceras `Set-Cookie` sin registrar secretos.
String? extractCookieValue(List<String>? setCookieHeaders, String cookieName) {
  if (setCookieHeaders == null || setCookieHeaders.isEmpty) {
    return null;
  }

  for (final header in setCookieHeaders) {
    final segments = header.split(';');
    if (segments.isEmpty) {
      continue;
    }
    final firstPart = segments.first.trim();
    final equalsIndex = firstPart.indexOf('=');
    if (equalsIndex <= 0) {
      continue;
    }
    final name = firstPart.substring(0, equalsIndex).trim();
    if (name == cookieName) {
      final value = firstPart.substring(equalsIndex + 1).trim();
      return value.isEmpty ? null : value;
    }
  }

  return null;
}
