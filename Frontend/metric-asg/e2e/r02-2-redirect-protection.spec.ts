import { test, expect } from '@playwright/test';
import * as http from 'node:http';
import * as fs from 'node:fs';
import * as path from 'node:path';
import * as os from 'node:os';
import { build as esbuild } from 'esbuild';

interface RecordedRequest {
  method: string;
  url: string;
  headers: Record<string, string | string[] | undefined>;
  bodyBytes: number;
  bodyText: string;
  statusSent?: number;
  locationSent?: string;
}

const MIME_TYPES: Record<string, string> = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.ttf': 'font/ttf'
};

function readBody(req: http.IncomingMessage): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const chunks: Buffer[] = [];
    req.on('data', chunk => chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk)));
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

function listenServer(server: http.Server): Promise<number> {
  return new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', () => {
      const addr = server.address();
      if (!addr || typeof addr === 'string') {
        reject(new Error('Unexpected server address'));
        return;
      }
      resolve(addr.port);
    });
  });
}

function closeServer(server: http.Server): Promise<void> {
  return new Promise(resolve => {
    server.close(() => resolve());
  });
}

function setCorsHeaders(
  res: http.ServerResponse,
  origin: string,
  allowCredentials = true,
  requestOrigin?: string
): void {
  if (requestOrigin === 'null') {
    res.setHeader('Access-Control-Allow-Origin', allowCredentials ? 'null' : '*');
  } else {
    res.setHeader('Access-Control-Allow-Origin', origin);
  }
  if (allowCredentials && requestOrigin !== 'null') {
    res.setHeader('Access-Control-Allow-Credentials', 'true');
  } else if (allowCredentials && requestOrigin === 'null') {
    res.setHeader('Access-Control-Allow-Credentials', 'true');
  }
  res.setHeader(
    'Access-Control-Allow-Headers',
    'Authorization, Content-Type, X-Test-Header'
  );
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
  res.setHeader('Access-Control-Expose-Headers', 'Content-Type');
}

function appUsesXhr(): boolean {
  const appModulePath = path.resolve(__dirname, '../src/app/app.module.ts');
  const content = fs.readFileSync(appModulePath, 'utf-8');
  return /\bwithXhr\s*\(/.test(content);
}

test.describe('R-02.2 Angular HTTP 307/308 Redirect Protection & Transport Regression', () => {
  let appServer: http.Server;
  let apiServer: http.Server;
  let targetServer: http.Server;

  let appOrigin = '';
  let apiOrigin = '';
  let targetOrigin = '';

  let bundlePath = '';
  let harnessUseXhr = false;
  let isRedMode = false;

  let apiRequests: RecordedRequest[] = [];
  let targetRequests: RecordedRequest[] = [];
  let sameOriginTargetRequests: RecordedRequest[] = [];
  let unauthorizedRequests: RecordedRequest[] = [];

  let protectedAttemptCount = 0;
  let refreshCallCount = 0;
  let releaseLate401: (() => void) | null = null;

  test.beforeAll(async () => {
    // Default security mode ALWAYS enforces FetchBackend + redirect: 'error' (zero target hits/bytes).
    // RED mode requires explicit opt-in via R02_2_ALLOW_RED=1.
    // R02_2_FORCE_XHR_FOR_NEGATIVE_CHECK=1 forces XHR in the harness while keeping default security assertions
    // so tests can prove the default suite fails if XHR is reintroduced.
    isRedMode = process.env['R02_2_ALLOW_RED'] === '1';
    const forceXhrCheck = process.env['R02_2_FORCE_XHR_FOR_NEGATIVE_CHECK'] === '1';
    harnessUseXhr = isRedMode || forceXhrCheck || appUsesXhr();

    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'metricasg-r02-2-'));
    bundlePath = path.join(tmpDir, 'r02-2-harness.js');

    await esbuild({
      entryPoints: [path.resolve(__dirname, 'r02-2-harness.ts')],
      bundle: true,
      format: 'iife',
      platform: 'browser',
      target: 'es2022',
      outfile: bundlePath,
      sourcemap: false
    });

    const distDir = path.resolve(__dirname, '../dist/metric-asg/browser');

    targetServer = http.createServer(async (req, res) => {
      const bodyBuf = await readBody(req);
      const url = req.url || '/';

      if (url.startsWith('/unauthorized')) {
        unauthorizedRequests.push({
          method: req.method || 'GET',
          url,
          headers: req.headers,
          bodyBytes: bodyBuf.length,
          bodyText: bodyBuf.toString('utf-8')
        });
      } else {
        targetRequests.push({
          method: req.method || 'GET',
          url,
          headers: req.headers,
          bodyBytes: bodyBuf.length,
          bodyText: bodyBuf.toString('utf-8')
        });
      }

      const isPositiveControl = url.startsWith('/positive-control');
      setCorsHeaders(res, appOrigin, !isPositiveControl, String(req.headers['origin'] || ''));
      if (req.method === 'OPTIONS') {
        res.writeHead(204);
        res.end();
        return;
      }

      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(
        JSON.stringify({
          captured: true,
          method: req.method,
          url,
          bodyBytes: bodyBuf.length
        })
      );
    });

    apiServer = http.createServer(async (req, res) => {
      const bodyBuf = await readBody(req);
      const rawUrl = req.url || '/';
      const parsed = new URL(rawUrl, 'http://127.0.0.1');
      const pathname = parsed.pathname;

      setCorsHeaders(res, appOrigin, true);

      if (pathname === '/api/same-origin-target') {
        sameOriginTargetRequests.push({
          method: req.method || 'GET',
          url: rawUrl,
          headers: req.headers,
          bodyBytes: bodyBuf.length,
          bodyText: bodyBuf.toString('utf-8')
        });
        if (req.method === 'OPTIONS') {
          res.writeHead(204);
          res.end();
          return;
        }
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ sameOriginCaptured: true }));
        return;
      }

      if (req.method === 'OPTIONS') {
        res.writeHead(204);
        res.end();
        return;
      }

      const redirectMode = parsed.searchParams.get('redirect');
      const scope = parsed.searchParams.get('scope') || 'cross';

      const record: RecordedRequest = {
        method: req.method || 'GET',
        url: rawUrl,
        headers: req.headers,
        bodyBytes: bodyBuf.length,
        bodyText: bodyBuf.toString('utf-8')
      };

      if (redirectMode === '307' || redirectMode === '308') {
        const statusCode = Number(redirectMode);
        const location =
          scope === 'same'
            ? `${apiOrigin}/api/same-origin-target?from=${encodeURIComponent(pathname)}`
            : `${targetOrigin}/capture?from=${encodeURIComponent(pathname)}`;
        record.statusSent = statusCode;
        record.locationSent = location;
        apiRequests.push(record);
        res.writeHead(statusCode, { Location: location });
        res.end();
        return;
      }

      if (pathname === '/api/positive-control') {
        const location =
          scope === 'same'
            ? `${apiOrigin}/api/same-origin-target?from=positive-control`
            : `${targetOrigin}/positive-control`;
        record.statusSent = 307;
        record.locationSent = location;
        apiRequests.push(record);
        res.writeHead(307, { Location: location });
        res.end();
        return;
      }

      apiRequests.push(record);

      // Functional endpoints (B2-T06)
      if (pathname === '/api/auth/login' && req.method === 'POST') {
        const json = JSON.parse(bodyBuf.toString('utf-8') || '{}');
        if (json.password === 'ValidPass123!') {
          res.setHeader(
            'Set-Cookie',
            'refresh_cookie=valid_refresh_cookie; HttpOnly; Path=/; SameSite=Lax'
          );
          res.writeHead(200, { 'Content-Type': 'application/json' });
          res.end(
            JSON.stringify({
              access_token: 'jwt-access-1',
              user: {
                id: 42,
                name: 'Test User',
                role: 'USER',
                profile_photo: null
              }
            })
          );
        } else {
          res.writeHead(401, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ detail: 'Invalid credentials' }));
        }
        return;
      }

      if (pathname === '/api/auth/refresh-token' && req.method === 'POST') {
        refreshCallCount++;
        const cookieHeader = String(req.headers['cookie'] || '');
        if (
          cookieHeader.includes('refresh_cookie=valid_refresh_cookie') ||
          cookieHeader.includes('refresh_cookie=rotated_refresh_cookie')
        ) {
          res.setHeader(
            'Set-Cookie',
            'refresh_cookie=rotated_refresh_cookie; HttpOnly; Path=/; SameSite=Lax'
          );
          res.writeHead(200, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ token: `jwt-refreshed-${refreshCallCount}` }));
        } else {
          res.writeHead(401, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ detail: 'Missing or invalid refresh cookie' }));
        }
        return;
      }

      if (pathname === '/api/auth/logout' && req.method === 'POST') {
        res.setHeader(
          'Set-Cookie',
          'refresh_cookie=; HttpOnly; Path=/; Max-Age=0; SameSite=Lax'
        );
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ success: true }));
        return;
      }

      if (pathname === '/api/protected-retry') {
        protectedAttemptCount++;
        const auth = String(req.headers['authorization'] || '');
        if (auth === 'Bearer jwt-expired' || !auth.startsWith('Bearer jwt-refreshed-')) {
          res.writeHead(401, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ detail: 'Token expired' }));
        } else {
          res.writeHead(200, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ ok: true, auth, attempt: protectedAttemptCount }));
        }
        return;
      }

      if (pathname === '/api/protected-late-401') {
        const seq = parsed.searchParams.get('seq');
        const auth = String(req.headers['authorization'] || '');
        if (auth === 'Bearer jwt-expired' && seq === '2') {
          await new Promise<void>(resolve => {
            releaseLate401 = resolve;
          });
        }
        if (auth === 'Bearer jwt-expired' || !auth.startsWith('Bearer jwt-refreshed-')) {
          res.writeHead(401, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ detail: 'Token expired' }));
        } else {
          res.writeHead(200, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ ok: true, auth, seq }));
        }
        return;
      }

      if (pathname === '/api/release-late-401' && req.method === 'POST') {
        if (releaseLate401) {
          releaseLate401();
          releaseLate401 = null;
        }
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ released: true }));
        return;
      }

      if (pathname === '/api/protected-500') {
        res.writeHead(500, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ detail: 'Synthetic server error' }));
        return;
      }

      if (pathname === '/api/evaluations/1/evidences/upload' && req.method === 'POST') {
        const contentType = String(req.headers['content-type'] || '');
        const text = bodyBuf.toString('utf-8');
        const hasIndicator = text.includes('name="indicator_id"') && text.includes('7');
        const hasFile = text.includes('filename="dummy-evidence.txt"') && text.includes('SYNTHETIC_EVIDENCE_PAYLOAD');
        if (!contentType.includes('multipart/form-data') || !hasIndicator || !hasFile) {
          res.writeHead(400, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ detail: 'Invalid FormData payload' }));
          return;
        }
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(
          JSON.stringify({
            id: 101,
            evaluation_id: 1,
            indicator_id: 7,
            type: 'FILE',
            original_filename: 'dummy-evidence.txt',
            mime_type: 'text/plain',
            file_size: bodyBuf.length
          })
        );
        return;
      }

      if (pathname === '/api/evaluations/1/evidences/1/download' && req.method === 'GET') {
        const payload = Buffer.from('SYNTHETIC_BINARY_BLOB_CONTENT_0123456789', 'utf-8');
        res.writeHead(200, {
          'Content-Type': 'application/octet-stream',
          'Content-Length': String(payload.length)
        });
        res.end(payload);
        return;
      }

      res.writeHead(404, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ detail: 'Not found' }));
    });

    appServer = http.createServer((req, res) => {
      const rawUrl = (req.url || '/').split('?')[0];

      if (rawUrl === '/__r02_harness.html') {
        const html = `<!doctype html>
<html>
<head><meta charset="utf-8"><title>R-02.2 Harness</title></head>
<body>
  <div id="status">R-02.2 Harness Ready</div>
  <script>
    window.__R02_2_CONFIG__ = ${JSON.stringify({ apiOrigin, useXhr: harnessUseXhr })};
  </script>
  <script src="/__r02_harness.js"></script>
</body>
</html>`;
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(html);
        return;
      }

      if (rawUrl === '/__r02_harness.js') {
        res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8' });
        fs.createReadStream(bundlePath).pipe(res);
        return;
      }

      // Serve compiled Angular app (dist/metric-asg/browser)
      if (!fs.existsSync(distDir)) {
        res.writeHead(500);
        res.end('dist/metric-asg/browser not built');
        return;
      }

      let filePath = path.join(distDir, rawUrl === '/' ? 'index.html' : rawUrl);
      if (!filePath.startsWith(distDir) || !fs.existsSync(filePath) || fs.statSync(filePath).isDirectory()) {
        filePath = path.join(distDir, 'index.html');
      }

      const ext = path.extname(filePath).toLowerCase();
      res.writeHead(200, { 'Content-Type': MIME_TYPES[ext] || 'application/octet-stream' });
      fs.createReadStream(filePath).pipe(res);
    });

    const targetPort = await listenServer(targetServer);
    const apiPort = await listenServer(apiServer);
    const appPort = await listenServer(appServer);

    targetOrigin = `http://127.0.0.1:${targetPort}`;
    apiOrigin = `http://127.0.0.1:${apiPort}`;
    appOrigin = `http://127.0.0.1:${appPort}`;
  });

  test.afterAll(async () => {
    await Promise.all([
      closeServer(appServer),
      closeServer(apiServer),
      closeServer(targetServer)
    ]);
    if (bundlePath && fs.existsSync(path.dirname(bundlePath))) {
      fs.rmSync(path.dirname(bundlePath), { recursive: true, force: true });
    }
    console.log(
      `[CLEANUP] Closed appServer (${appOrigin}), apiServer (${apiOrigin}), targetServer (${targetOrigin}) and removed temp bundle dir.`
    );
  });

  test.beforeEach(() => {
    apiRequests = [];
    targetRequests = [];
    sameOriginTargetRequests = [];
    unauthorizedRequests = [];
    protectedAttemptCount = 0;
    refreshCallCount = 0;
    if (releaseLate401) {
      releaseLate401();
      releaseLate401 = null;
    }
  });

  test('verifies effective HttpBackend in compiled Angular AppModule', async ({ page }) => {
    await page.addInitScript(() => {
      const calls: { transport: 'fetch' | 'xhr'; url: string; redirect?: string }[] = [];
      (window as unknown as { __r02TransportCalls: typeof calls }).__r02TransportCalls = calls;

      const origFetch = window.fetch.bind(window);
      window.fetch = ((input: RequestInfo | URL, init?: RequestInit) => {
        const url = input instanceof Request ? input.url : String(input);
        const redirect = input instanceof Request ? input.redirect : init?.redirect;
        calls.push({ transport: 'fetch', url, redirect });
        return origFetch(input, init);
      }) as typeof window.fetch;

      const origXhrOpen = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function (
        method: string,
        url: string | URL,
        ...rest: unknown[]
      ) {
        calls.push({ transport: 'xhr', url: String(url) });
        return (origXhrOpen as (...args: unknown[]) => unknown).apply(this, [method, url, ...rest]);
      } as typeof XMLHttpRequest.prototype.open;
    });

    await page.route('http://localhost:8000/api/auth/login', async route => {
      await route.fulfill({
        status: 401,
        contentType: 'application/json',
        body: JSON.stringify({ detail: 'Synthetic probe intercepted' })
      });
    });

    await page.goto(`${appOrigin}/login`);
    await page.locator('#email').fill('ci-probe@example.test');
    await page.locator('#password').fill('DummyProbePassword123!');
    await page.getByRole('button', { name: /Iniciar sesión/i }).click();

    await page.waitForFunction(() => {
      const calls = (window as unknown as { __r02TransportCalls?: { url: string }[] }).__r02TransportCalls || [];
      return calls.some(c => c.url.includes('/api/auth/login'));
    });

    const loginCalls = await page.evaluate(() => {
      const calls = (window as unknown as { __r02TransportCalls?: { transport: string; url: string; redirect?: string }[] }).__r02TransportCalls || [];
      return calls.filter(c => c.url.includes('/api/auth/login'));
    });

    const usedFetch = loginCalls.some(c => c.transport === 'fetch');
    const usedXhr = loginCalls.some(c => c.transport === 'xhr');
    const actualBackend = usedFetch && !usedXhr ? 'FetchBackend' : usedXhr ? 'HttpXhrBackend' : 'UNKNOWN';
    const expectedBackend = isRedMode ? 'HttpXhrBackend' : 'FetchBackend';

    console.log(
      `[COMPILED_APP_BACKEND] expected=${expectedBackend} actual=${actualBackend} calls=${JSON.stringify(loginCalls)}`
    );
    expect(actualBackend).toBe(expectedBackend);
    if (!isRedMode) {
      expect(loginCalls[0].redirect).toBe('error');
    }
  });

  test('positive control: cross-origin and same-origin target instrumentation (including OPTIONS) record followed redirects', async ({ page }) => {
    await page.goto(`${appOrigin}/__r02_harness.html`);
    await page.waitForFunction(() => Boolean((window as unknown as { __r02Harness?: unknown }).__r02Harness));

    const crossResult = await page.evaluate(async url => {
      const res = await fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ control: 'positive-check' }),
        redirect: 'follow'
      });
      return { status: res.status, json: await res.json() };
    }, `${apiOrigin}/api/positive-control?scope=cross`);

    const nonOptionsTargetHits = targetRequests.filter(r => r.method !== 'OPTIONS');
    const optionsTargetHits = targetRequests.filter(r => r.method === 'OPTIONS');
    const totalTargetBodyBytes = targetRequests.reduce((acc, r) => acc + r.bodyBytes, 0);

    console.log(
      `[POSITIVE_CONTROL_CROSS] apiRequests=${apiRequests.length} targetHits=${targetRequests.length} optionsHits=${optionsTargetHits.length} nonOptionsHits=${nonOptionsTargetHits.length} targetBodyBytes=${totalTargetBodyBytes}`
    );

    expect(crossResult.status).toBe(200);
    expect(apiRequests.length).toBe(1);
    expect(apiRequests[0].statusSent).toBe(307);
    expect(optionsTargetHits.length).toBe(1);
    expect(nonOptionsTargetHits.length).toBe(1);
    expect(totalTargetBodyBytes).toBeGreaterThan(0);

    apiRequests = [];
    sameOriginTargetRequests = [];

    const sameResult = await page.evaluate(async url => {
      const res = await fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ control: 'same-origin-check' }),
        redirect: 'follow'
      });
      return { status: res.status, json: await res.json() };
    }, `${apiOrigin}/api/positive-control?scope=same`);

    const sameOptionsHits = sameOriginTargetRequests.filter(r => r.method === 'OPTIONS');
    const sameNonOptionsHits = sameOriginTargetRequests.filter(r => r.method !== 'OPTIONS');
    const sameBodyBytes = sameOriginTargetRequests.reduce((acc, r) => acc + r.bodyBytes, 0);

    console.log(
      `[POSITIVE_CONTROL_SAME] apiRequests=${apiRequests.length} sameOriginHits=${sameOriginTargetRequests.length} optionsHits=${sameOptionsHits.length} nonOptionsHits=${sameNonOptionsHits.length} bodyBytes=${sameBodyBytes}`
    );

    expect(sameResult.status).toBe(200);
    expect(apiRequests.length).toBe(1);
    expect(sameOptionsHits.length).toBe(1);
    expect(sameNonOptionsHits.length).toBe(1);
    expect(sameBodyBytes).toBeGreaterThan(0);
  });

  test('HTTP 307/308 redirect matrix through Angular HttpClient + authInterceptor', async ({ page }) => {
    await page.goto(`${appOrigin}/__r02_harness.html`);
    await page.waitForFunction(() => Boolean((window as unknown as { __r02Harness?: unknown }).__r02Harness));

    const matrix = [
      {
        name: '307-login-cross-origin',
        method: 'POST' as const,
        path: '/api/auth/login?redirect=307&scope=cross',
        status: 307,
        scope: 'cross' as const,
        withCredentials: true,
        token: null,
        body: { email: 'dummy-user@example.test', password: 'DummySecretPassword123!' }
      },
      {
        name: '308-login-cross-origin',
        method: 'POST' as const,
        path: '/api/auth/login?redirect=308&scope=cross',
        status: 308,
        scope: 'cross' as const,
        withCredentials: true,
        token: null,
        body: { email: 'dummy-user@example.test', password: 'DummySecretPassword123!' }
      },
      {
        name: '307-refresh-cross-origin',
        method: 'POST' as const,
        path: '/api/auth/refresh-token?redirect=307&scope=cross',
        status: 307,
        scope: 'cross' as const,
        withCredentials: true,
        token: null,
        body: {}
      },
      {
        name: '308-refresh-cross-origin',
        method: 'POST' as const,
        path: '/api/auth/refresh-token?redirect=308&scope=cross',
        status: 308,
        scope: 'cross' as const,
        withCredentials: true,
        token: null,
        body: {}
      },
      {
        name: '307-bearer-cross-origin',
        method: 'POST' as const,
        path: '/api/evaluations/1/evidences?redirect=307&scope=cross',
        status: 307,
        scope: 'cross' as const,
        withCredentials: false,
        token: 'dummy-bearer-jwt-token',
        body: { indicator_id: 7, content: 'Dummy sensitive payload' }
      },
      {
        name: '308-bearer-cross-origin',
        method: 'POST' as const,
        path: '/api/evaluations/1/evidences?redirect=308&scope=cross',
        status: 308,
        scope: 'cross' as const,
        withCredentials: false,
        token: 'dummy-bearer-jwt-token',
        body: { indicator_id: 7, content: 'Dummy sensitive payload' }
      },
      {
        name: '307-login-same-origin',
        method: 'POST' as const,
        path: '/api/auth/login?redirect=307&scope=same',
        status: 307,
        scope: 'same' as const,
        withCredentials: true,
        token: null,
        body: { email: 'dummy-user@example.test', password: 'DummySecretPassword123!' }
      },
      {
        name: '308-login-same-origin',
        method: 'POST' as const,
        path: '/api/auth/login?redirect=308&scope=same',
        status: 308,
        scope: 'same' as const,
        withCredentials: true,
        token: null,
        body: { email: 'dummy-user@example.test', password: 'DummySecretPassword123!' }
      },
      {
        name: '307-refresh-same-origin',
        method: 'POST' as const,
        path: '/api/auth/refresh-token?redirect=307&scope=same',
        status: 307,
        scope: 'same' as const,
        withCredentials: true,
        token: null,
        body: {}
      },
      {
        name: '308-refresh-same-origin',
        method: 'POST' as const,
        path: '/api/auth/refresh-token?redirect=308&scope=same',
        status: 308,
        scope: 'same' as const,
        withCredentials: true,
        token: null,
        body: {}
      },
      {
        name: '307-bearer-same-origin',
        method: 'POST' as const,
        path: '/api/evaluations/1/evidences?redirect=307&scope=same',
        status: 307,
        scope: 'same' as const,
        withCredentials: false,
        token: 'dummy-bearer-jwt-token',
        body: { indicator_id: 7, content: 'Dummy sensitive payload' }
      },
      {
        name: '308-bearer-same-origin',
        method: 'POST' as const,
        path: '/api/evaluations/1/evidences?redirect=308&scope=same',
        status: 308,
        scope: 'same' as const,
        withCredentials: false,
        token: 'dummy-bearer-jwt-token',
        body: { indicator_id: 7, content: 'Dummy sensitive payload' }
      }
    ];

    for (const scenario of matrix) {
      apiRequests = [];
      targetRequests = [];
      sameOriginTargetRequests = [];

      const outcome = await page.evaluate(
        async ({ url, method, body, withCredentials, token }) => {
          const h = (window as unknown as { __r02Harness: any }).__r02Harness;
          h.clearSession();
          h.setToken(token);
          return h.sendRequest({ method, url, body, withCredentials });
        },
        {
          url: `${apiOrigin}${scenario.path}`,
          method: scenario.method,
          body: scenario.body,
          withCredentials: scenario.withCredentials,
          token: scenario.token
        }
      );

      const targetHits =
        scenario.scope === 'cross'
          ? targetRequests.length
          : sameOriginTargetRequests.length;
      const targetBodyBytes =
        scenario.scope === 'cross'
          ? targetRequests.reduce((acc, r) => acc + r.bodyBytes, 0)
          : sameOriginTargetRequests.reduce((acc, r) => acc + r.bodyBytes, 0);

      console.log(
        `[MATRIX] mode=${isRedMode ? 'RED_XHR' : 'GREEN_FETCH'} harnessXhr=${harnessUseXhr} scenario=${scenario.name} method=${scenario.method} apiHits=${apiRequests.length} apiStatus=${apiRequests[0]?.statusSent} location=${apiRequests[0]?.locationSent} targetHits=${targetHits} targetBodyBytes=${targetBodyBytes} angularOk=${outcome.ok} angularStatus=${outcome.status}`
      );

      expect(apiRequests.length).toBe(1);
      expect(apiRequests[0].statusSent).toBe(scenario.status);

      if (isRedMode) {
        // Explicit opt-in RED mode only: XHR follows 307/308 and retransmits body to target
        expect(targetHits).toBeGreaterThan(0);
        if (scenario.body && Object.keys(scenario.body).length > 0) {
          expect(targetBodyBytes).toBeGreaterThan(0);
        }
      } else {
        // Default permanent security gate: FetchBackend + redirect: 'error' must block before contacting target
        expect(targetHits).toBe(0);
        expect(targetBodyBytes).toBe(0);
        expect(outcome.ok).toBe(false);
        expect(outcome.status).toBe(0);
      }
    }
  });

  test('B2-T06 functional regression: auth, cookies, single-flight refresh, 401 retry, allowlist, FormData, Blob, errors', async ({ page }) => {
    test.skip(isRedMode, 'Functional regression skipped only when R02_2_ALLOW_RED=1');

    await page.goto(`${appOrigin}/__r02_harness.html`);
    await page.waitForFunction(() => Boolean((window as unknown as { __r02Harness?: unknown }).__r02Harness));

    // 1. Login rejected (401) -> no refresh loop
    const badLogin = await page.evaluate(async () => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      h.clearSession();
      return h.login('user@example.test', 'WrongPass!');
    });
    expect(badLogin.ok).toBe(false);
    expect(badLogin.status).toBe(401);
    expect(refreshCallCount).toBe(0);

    // 2. Login success -> sets Set-Cookie + sessionStorage
    const goodLogin = await page.evaluate(async () => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      const res = await h.login('user@example.test', 'ValidPass123!');
      return { res, storedToken: h.getToken() };
    });
    expect(goodLogin.res.ok).toBe(true);
    expect(goodLogin.storedToken).toBe('jwt-access-1');

    // 3. Refresh token -> sends HttpOnly cookie via credentials: 'include'
    const refreshRes = await page.evaluate(async () => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      return h.refreshToken();
    });
    expect(refreshRes.ok).toBe(true);
    expect((refreshRes.body as { token: string }).token).toBe('jwt-refreshed-1');

    // 4. Concurrent 401 requests -> single-flight refresh + authorized retry
    const concurrentRes = await page.evaluate(async url => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      h.setToken('jwt-expired');
      const [r1, r2] = await Promise.all([
        h.sendRequest({ method: 'GET', url }),
        h.sendRequest({ method: 'GET', url })
      ]);
      return { r1, r2, finalToken: h.getToken() };
    }, `${apiOrigin}/api/protected-retry`);

    expect(concurrentRes.r1.ok).toBe(true);
    expect(concurrentRes.r2.ok).toBe(true);
    expect(refreshCallCount).toBe(2); // 1 from step 3 + 1 single-flight from step 4
    expect(concurrentRes.finalToken).toBe('jwt-refreshed-2');

    // 5. Unauthorized origin does NOT receive Authorization Bearer header
    await page.evaluate(async url => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      return h.sendRequest({ method: 'POST', url, body: { ping: 1 } });
    }, `${targetOrigin}/unauthorized`);

    const nonOptionsUnauth = unauthorizedRequests.filter(r => r.method !== 'OPTIONS');
    expect(nonOptionsUnauth.length).toBe(1);
    expect(nonOptionsUnauth[0].headers['authorization']).toBeUndefined();

    // 6. FormData upload (EvidenceService.uploadEvidence)
    const uploadRes = await page.evaluate(async () => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      return h.uploadDummyEvidence(1, 7, 'dummy-evidence.txt', 'SYNTHETIC_EVIDENCE_PAYLOAD', 'text/plain');
    });
    expect(uploadRes.ok).toBe(true);
    expect((uploadRes.body as { original_filename: string }).original_filename).toBe('dummy-evidence.txt');

    // 7. Blob download (EvidenceService.downloadEvidence)
    const downloadRes = await page.evaluate(async () => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      return h.downloadEvidence(1, 1);
    });
    expect(downloadRes.ok).toBe(true);
    expect(downloadRes.text).toBe('SYNTHETIC_BINARY_BLOB_CONTENT_0123456789');
    expect(downloadRes.size).toBe(40);
    expect(downloadRes.type).toBe('application/octet-stream');

    // 8. HTTP 500 error handling
    const err500 = await page.evaluate(async url => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      return h.sendRequest({ method: 'GET', url });
    }, `${apiOrigin}/api/protected-500`);
    expect(err500.ok).toBe(false);
    expect(err500.status).toBe(500);

    // 9. Logout lifecycle (LogoutStateService + AuthService.logout + SessionService.logout) clears cookie & session
    const logoutTrace = await page.evaluate(async () => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      const initialGen = h.getLogoutGeneration();
      const initialPhase = h.getLogoutPhase();
      const began = h.beginLogoutAuthorization();
      const authorizingPhase = h.getLogoutPhase();
      const authorized = h.authorizeLogout();
      const loggingOutPhase = h.getLogoutPhase();
      const newGen = h.getLogoutGeneration();
      const res = await h.logout();
      h.clearSessionLogout();
      h.finishLogout();
      const finalPhase = h.getLogoutPhase();
      const tokenAfterLogout = h.getToken();
      return {
        initialGen,
        initialPhase,
        began,
        authorizingPhase,
        authorized,
        loggingOutPhase,
        newGen,
        res,
        finalPhase,
        tokenAfterLogout
      };
    });
    expect(logoutTrace.initialPhase).toBe('idle');
    expect(logoutTrace.began).toBe(true);
    expect(logoutTrace.authorizingPhase).toBe('authorizing');
    expect(logoutTrace.authorized).toBe(true);
    expect(logoutTrace.loggingOutPhase).toBe('logging-out');
    expect(logoutTrace.newGen).toBe(logoutTrace.initialGen + 1);
    expect(logoutTrace.res.ok).toBe(true);
    expect(logoutTrace.finalPhase).toBe('idle');
    expect(logoutTrace.tokenAfterLogout).toBeNull();

    // 10. Refresh after logout fails with 401 (cookie cleared)
    const refreshAfterLogout = await page.evaluate(async () => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      return h.refreshToken();
    });
    expect(refreshAfterLogout.ok).toBe(false);
    expect(refreshAfterLogout.status).toBe(401);

    console.log('[B2-T06] All functional regression checks passed.');
  });

  test('GF-02 deterministic late 401 after completed refresh does not trigger duplicate refresh', async ({ page }) => {
    test.skip(isRedMode, 'Functional regression skipped only when R02_2_ALLOW_RED=1');

    await page.goto(`${appOrigin}/__r02_harness.html`);
    await page.waitForFunction(() => Boolean((window as unknown as { __r02Harness?: unknown }).__r02Harness));

    const loginRes = await page.evaluate(async () => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      h.clearSession();
      return h.login('user@example.test', 'ValidPass123!');
    });
    expect(loginRes.ok).toBe(true);

    const lateOutcome = await page.evaluate(async baseApi => {
      const h = (window as unknown as { __r02Harness: any }).__r02Harness;
      h.setToken('jwt-expired');

      const p1 = h.sendRequest({ method: 'GET', url: `${baseApi}/api/protected-late-401?seq=1` });
      const p2 = h.sendRequest({ method: 'GET', url: `${baseApi}/api/protected-late-401?seq=2` });

      const r1 = await p1;
      await fetch(`${baseApi}/api/release-late-401`, { method: 'POST' });
      const r2 = await p2;

      return { r1, r2, finalToken: h.getToken() };
    }, apiOrigin);

    expect(lateOutcome.r1.ok).toBe(true);
    expect(lateOutcome.r2.ok).toBe(true);
    expect(refreshCallCount).toBe(1);
    expect(lateOutcome.finalToken).toBe('jwt-refreshed-1');
  });
});
