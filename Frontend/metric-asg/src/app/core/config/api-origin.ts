import { environment } from '../../../environments/environment';

export const DEFAULT_API_ORIGIN = environment.apiOrigin;

export function getEffectiveApiOrigin(baseOrigin?: string): string {
  if (DEFAULT_API_ORIGIN) {
    return DEFAULT_API_ORIGIN;
  }
  return baseOrigin ?? '';
}

export function apiUrl(path: string): string {
  const normalizedPath = path.startsWith('/') ? path : `/${path}`;
  return DEFAULT_API_ORIGIN ? `${DEFAULT_API_ORIGIN}${normalizedPath}` : normalizedPath;
}

function effectivePort(url: URL): string {
  if (url.port) {
    return url.port;
  }
  return url.protocol === 'https:' ? '443' : '80';
}

function isAllowedHttpProtocol(protocol: string): boolean {
  return protocol === 'http:' || protocol === 'https:';
}

export function resolveRequestUrl(
  rawUrl: string,
  baseOrigin?: string
): URL | null {
  if (typeof rawUrl !== 'string') {
    return null;
  }
  const trimmed = rawUrl.trim();
  if (!trimmed || trimmed !== rawUrl) {
    return null;
  }
  // Reject protocol-relative (//host) and backslash-ambiguous (/\\host, \\\\host, \\/host, etc.)
  if (/^(\/\/|\\\\|\/\\|\\\/)/.test(rawUrl) || rawUrl.includes('\\')) {
    return null;
  }

  try {
    const parsed = baseOrigin ? new URL(rawUrl, baseOrigin) : new URL(rawUrl);
    if (!isAllowedHttpProtocol(parsed.protocol)) {
      return null;
    }
    if (!parsed.hostname) {
      return null;
    }
    if (parsed.username !== '' || parsed.password !== '') {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

export function isAuthorizedApiUrl(
  rawUrl: string,
  allowedOrigin: string = DEFAULT_API_ORIGIN,
  baseOrigin?: string
): boolean {
  const effectiveAllowed = allowedOrigin || baseOrigin || '';
  const allowed = resolveRequestUrl(effectiveAllowed);
  if (!allowed) {
    return false;
  }

  const target = resolveRequestUrl(rawUrl, baseOrigin);
  if (!target) {
    return false;
  }

  return (
    target.protocol === allowed.protocol &&
    target.hostname.toLowerCase() === allowed.hostname.toLowerCase() &&
    effectivePort(target) === effectivePort(allowed)
  );
}

export function isAuthorizedAuthEndpoint(
  rawUrl: string,
  expectedPathname: string,
  allowedOrigin: string = DEFAULT_API_ORIGIN,
  baseOrigin?: string
): boolean {
  if (!isAuthorizedApiUrl(rawUrl, allowedOrigin, baseOrigin)) {
    return false;
  }
  const target = resolveRequestUrl(rawUrl, baseOrigin);
  return target !== null && target.pathname === expectedPathname;
}
