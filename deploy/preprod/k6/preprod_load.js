import http from 'k6/http';
import { check, group, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const BASE_URL = (__ENV.K6_TARGET_BASE_URL || '').replace(/\/+$/, '');
const PROFILE = __ENV.K6_PROFILE || '1vu_2m';
const MODE = __ENV.K6_MODE || 'authenticated_load'; // 'smoke_anonymous' | 'authenticated_load'
const TEST_EMAIL = __ENV.K6_TEST_EMAIL || '';
const TEST_PASSWORD = __ENV.K6_TEST_PASSWORD || '';

if (!BASE_URL) {
  throw new Error('K6_TARGET_BASE_URL is required (e.g., http://127.0.0.1:8080 or https://<preprod-domain>)');
}
if (__ENV.K6_ALLOW_PREPROD !== 'true') {
  throw new Error('Set K6_ALLOW_PREPROD=true explicitly to confirm target is an authorized preproduction/local instance.');
}
if (
  !BASE_URL.startsWith('http://127.0.0.1:') &&
  !BASE_URL.startsWith('http://localhost:') &&
  !BASE_URL.startsWith('https://')
) {
  throw new Error(`Unsafe K6_TARGET_BASE_URL='${BASE_URL}': must be loopback HTTP or HTTPS.`);
}
if (MODE !== 'smoke_anonymous' && MODE !== 'authenticated_load') {
  throw new Error(`Invalid K6_MODE='${MODE}': expected 'smoke_anonymous' or 'authenticated_load'.`);
}
if (MODE === 'authenticated_load' && (!TEST_EMAIL || !TEST_PASSWORD)) {
  throw new Error('authenticated_load requires K6_TEST_EMAIL and K6_TEST_PASSWORD.');
}

const PROFILES = {
  '1vu_2m': { vus: 1, duration: '2m' },
  '5vu_5m': { vus: 5, duration: '5m' },
  '10vu_10m': { vus: 10, duration: '10m' },
  '25vu_10m': { vus: 25, duration: '10m' },
  '50vu_5m': { vus: 50, duration: '5m' },
};

if (!PROFILES[PROFILE]) {
  throw new Error(`Unknown K6_PROFILE='${PROFILE}'. Expected one of: ${Object.keys(PROFILES).join(', ')}`);
}

const apiDuration = new Trend('api_req_duration', true);
const apiErrorRate = new Rate('api_errors');
const pdfDuration = new Trend('pdf_req_duration', true);
const evidenceDuration = new Trend('evidence_req_duration', true);

function isJsonResponse(res) {
  const ct = (res.headers['Content-Type'] || res.headers['content-type'] || '').toLowerCase();
  if (!ct.includes('application/json')) {
    return false;
  }
  try {
    res.json();
    return true;
  } catch (_) {
    return false;
  }
}

export const options = {
  vus: PROFILES[PROFILE].vus,
  duration: PROFILES[PROFILE].duration,
  thresholds: {
    api_req_duration: ['p(95)<=1000', 'p(99)<=2500'],
    api_errors: [
      { threshold: 'rate<0.01', abortOnFail: true, delayAbortEval: '30s' },
    ],
    http_req_failed: ['rate<0.01'],
    checks: ['rate>0.99'],
  },
};

export function setup() {
  const healthRes = http.get(`${BASE_URL}/health/ready`);
  if (healthRes.status !== 200 || !isJsonResponse(healthRes) || healthRes.json('status') !== 'ready') {
    throw new Error(`Preprod /health/ready failed: status=${healthRes.status}`);
  }

  if (MODE === 'smoke_anonymous') {
    return { token: null };
  }

  const loginRes = http.post(
    `${BASE_URL}/api/auth/login`,
    JSON.stringify({ email: TEST_EMAIL, password: TEST_PASSWORD }),
    { headers: { 'Content-Type': 'application/json' } }
  );

  if (loginRes.status !== 200 || !isJsonResponse(loginRes) || !loginRes.json('access_token')) {
    throw new Error(`Authenticated load login failed: status=${loginRes.status}`);
  }

  return { token: loginRes.json('access_token') };
}

export default function (data) {
  group('conventional_api', () => {
    const resHealth = http.get(`${BASE_URL}/health`);
    apiDuration.add(resHealth.timings.duration);
    const healthOk = resHealth.status === 200 && isJsonResponse(resHealth) && resHealth.json('status') === 'ok';
    apiErrorRate.add(!healthOk);
    check(resHealth, {
      'health 200 JSON': () => healthOk,
    });

    if (MODE === 'authenticated_load') {
      const headers = { Authorization: `Bearer ${data.token}` };

      const resMeth = http.get(`${BASE_URL}/api/methodologies/`, { headers });
      apiDuration.add(resMeth.timings.duration);
      const methOk = resMeth.status === 200 && isJsonResponse(resMeth) && Array.isArray(resMeth.json());
      apiErrorRate.add(!methOk);
      check(resMeth, {
        'methodologies 200 JSON array': () => methOk,
      });

      const resNotif = http.get(`${BASE_URL}/api/notifications/me`, { headers });
      apiDuration.add(resNotif.timings.duration);
      const notifOk = resNotif.status === 200 && isJsonResponse(resNotif) && Array.isArray(resNotif.json());
      apiErrorRate.add(!notifOk);
      check(resNotif, {
        'notifications/me 200 JSON array': () => notifOk,
      });
    }
  });

  if (MODE === 'authenticated_load' && __ITER % 10 === 0 && __ENV.K6_EVALUATION_ID) {
    const headers = { Authorization: `Bearer ${data.token}` };
    const evalId = __ENV.K6_EVALUATION_ID;

    group('evidence_listing_isolated_metric', () => {
      const resEv = http.get(`${BASE_URL}/api/evaluations/${evalId}/evidences`, { headers });
      evidenceDuration.add(resEv.timings.duration);
      check(resEv, {
        'evidences list 200 JSON': (r) => r.status === 200 && isJsonResponse(r),
      });
    });

    if (__ENV.K6_ENABLE_PDF_SAMPLE === 'true') {
      group('pdf_report_isolated_metric', () => {
        const resPdf = http.get(`${BASE_URL}/api/evaluations/${evalId}/report/pdf`, {
          headers,
          timeout: '30s',
        });
        pdfDuration.add(resPdf.timings.duration);
        check(resPdf, {
          'pdf report 200 application/pdf': (r) =>
            r.status === 200 &&
            (r.headers['Content-Type'] || r.headers['content-type'] || '').toLowerCase().includes('application/pdf'),
        });
      });
    }
  }

  sleep(1);
}
