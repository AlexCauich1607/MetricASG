import {
  DEFAULT_API_ORIGIN,
  isAuthorizedApiUrl,
  isAuthorizedAuthEndpoint
} from './api-origin';

describe('api-origin (HU-069-T03 / OBS-C02)', () => {
  it('accepts authorized absolute URLs with case-insensitive host and normalized default ports', () => {
    expect(isAuthorizedApiUrl('http://localhost:8000/api/users')).toBeTrue();
    expect(isAuthorizedApiUrl('http://LOCALHOST:8000/api/users')).toBeTrue();
    expect(
      isAuthorizedApiUrl('https://api.example.com:443/v1', 'https://api.example.com')
    ).toBeTrue();
    expect(
      isAuthorizedApiUrl('http://localhost:80/v1', 'http://localhost')
    ).toBeTrue();
  });

  it('accepts legitimate relative URLs only when resolved against an authorized baseOrigin', () => {
    expect(
      isAuthorizedApiUrl('/api/users', DEFAULT_API_ORIGIN, 'http://localhost:8000')
    ).toBeTrue();
    expect(
      isAuthorizedApiUrl('api/users?page=1', DEFAULT_API_ORIGIN, 'http://localhost:8000')
    ).toBeTrue();
    expect(
      isAuthorizedApiUrl('/api/users', DEFAULT_API_ORIGIN, 'http://localhost:4200')
    ).toBeFalse();
  });

  it('rejects protocol-relative and backslash-ambiguous references even for authorized host', () => {
    const ambiguous = [
      '//localhost:8000/api/users',
      '//example.invalid/api/users',
      '\\\\localhost:8000\\api\\users',
      '/\\localhost:8000/api/users',
      '\\/localhost:8000/api/users'
    ];
    for (const url of ambiguous) {
      expect(
        isAuthorizedApiUrl(url, DEFAULT_API_ORIGIN, 'http://localhost:8000')
      )
        .withContext(`Expected ${url} to be rejected`)
        .toBeFalse();
    }
  });

  it('rejects external hosts, prefix/suffix lookalikes, wrong port/scheme, embedded credentials, and malformed URLs', () => {
    const rejected = [
      'https://evil.example.com/api/data',
      'http://localhost:8000.evil.com/api/data',
      'http://my-localhost:8000/api/data',
      'http://localhost:8001/api/data',
      'https://localhost:8000/api/data',
      'http://localhost/api/data',
      'ftp://localhost:8000/api/data',
      'javascript:alert(1)',
      'http://user:pass@localhost:8000/api/data',
      'http://[::1',
      ' http://localhost:8000/api/data'
    ];
    for (const url of rejected) {
      expect(
        isAuthorizedApiUrl(url, DEFAULT_API_ORIGIN, 'http://localhost:8000')
      )
        .withContext(`Expected ${url} to be rejected`)
        .toBeFalse();
    }
  });

  it('matches auth endpoints strictly by authorized origin and exact pathname', () => {
    expect(
      isAuthorizedAuthEndpoint(
        'http://localhost:8000/api/auth/login?next=/user',
        '/api/auth/login'
      )
    ).toBeTrue();
    expect(
      isAuthorizedAuthEndpoint(
        'http://localhost:8000/api/auth/refresh-token?attempt=1',
        '/api/auth/refresh-token'
      )
    ).toBeTrue();
    expect(
      isAuthorizedAuthEndpoint(
        'https://evil.example.com/api/auth/login',
        '/api/auth/login'
      )
    ).toBeFalse();
  });
});
