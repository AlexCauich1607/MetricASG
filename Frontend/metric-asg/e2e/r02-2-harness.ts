import 'zone.js';
import '@angular/compiler';
import { provideZoneChangeDetection } from '@angular/core';
import { createApplication } from '@angular/platform-browser';
import {
  HttpBackend,
  HttpClient,
  HttpErrorResponse,
  provideHttpClient,
  withInterceptors,
  withXhr
} from '@angular/common/http';
import { firstValueFrom } from 'rxjs';

import { API_ORIGIN, authInterceptor } from '../src/app/core/interceptors/auth.interceptor';
import { AuthService } from '../src/app/services/auth.service';
import { EvidenceService } from '../src/app/services/evidence.service';
import { LogoutStateService } from '../src/app/services/logout-state.service';
import { SessionService } from '../src/app/shared/class/temporalStorage';

interface HarnessGlobal {
  __R02_2_CONFIG__?: {
    apiOrigin: string;
    useXhr: boolean;
  };
  __r02Harness?: {
    getBackendName: () => string;
    setToken: (token: string | null) => void;
    getToken: () => string | null;
    clearSession: () => void;
    sendRequest: (opts: {
      method: 'GET' | 'POST';
      url: string;
      body?: unknown;
      withCredentials?: boolean;
      headers?: Record<string, string>;
    }) => Promise<{ ok: boolean; status: number; body?: unknown; errorName?: string }>;
    login: (email: string, password: string) => Promise<{ ok: boolean; status: number; body?: unknown }>;
    refreshToken: () => Promise<{ ok: boolean; status: number; body?: unknown }>;
    logout: () => Promise<{ ok: boolean; status: number; body?: unknown }>;
    uploadDummyEvidence: (
      evaluationId: number,
      indicatorId: number,
      filename: string,
      content: string,
      mimeType: string
    ) => Promise<{ ok: boolean; status: number; body?: unknown }>;
    downloadEvidence: (
      evaluationId: number,
      evidenceId: number
    ) => Promise<{ ok: boolean; status: number; size?: number; type?: string; text?: string }>;
    getLogoutPhase: () => string;
    getLogoutGeneration: () => number;
    beginLogoutAuthorization: () => boolean;
    authorizeLogout: () => boolean;
    finishLogout: () => void;
    clearSessionLogout: () => void;
  };
}

function normalizeError(err: unknown): { ok: false; status: number; errorName?: string } {
  if (err instanceof HttpErrorResponse) {
    return {
      ok: false,
      status: err.status,
      errorName: err.name
    };
  }
  return {
    ok: false,
    status: -1,
    errorName: err instanceof Error ? err.name : String(err)
  };
}

async function bootstrapHarness(): Promise<void> {
  const g = window as unknown as HarnessGlobal;
  const cfg = g.__R02_2_CONFIG__;
  if (!cfg) {
    throw new Error('Missing __R02_2_CONFIG__');
  }

  const httpFeatures = cfg.useXhr
    ? [withInterceptors([authInterceptor]), withXhr()]
    : [withInterceptors([authInterceptor])];

  const appRef = await createApplication({
    providers: [
      provideZoneChangeDetection({ eventCoalescing: true }),
      provideHttpClient(...httpFeatures),
      { provide: API_ORIGIN, useValue: cfg.apiOrigin },
      {
        provide: AuthService,
        useFactory: (http: HttpClient) => new AuthService(http),
        deps: [HttpClient]
      },
      {
        provide: EvidenceService,
        useFactory: (http: HttpClient) => new EvidenceService(http),
        deps: [HttpClient]
      },
      {
        provide: LogoutStateService,
        useFactory: () => new LogoutStateService(),
        deps: []
      }
    ]
  });

  const injector = appRef.injector;
  const http = injector.get(HttpClient);
  const backend = injector.get(HttpBackend);
  const authService = injector.get(AuthService);
  const evidenceService = injector.get(EvidenceService);
  const logoutState = injector.get(LogoutStateService);

  (authService as unknown as { apiUrl: string }).apiUrl = `${cfg.apiOrigin}/api/auth/`;
  (evidenceService as unknown as { baseUrl: string }).baseUrl = `${cfg.apiOrigin}/api/evaluations`;

  g.__r02Harness = {
    getBackendName: () => backend.constructor.name,
    setToken: (token: string | null) => {
      if (token === null) {
        SessionService.removeSessionItem('token');
      } else {
        SessionService.setSessionItem('token', token);
      }
    },
    getToken: () => SessionService.getSessionItem('token'),
    clearSession: () => {
      sessionStorage.clear();
    },
    sendRequest: async opts => {
      try {
        const res = await firstValueFrom(
          http.request(opts.method, opts.url, {
            body: opts.body,
            withCredentials: opts.withCredentials,
            headers: opts.headers,
            observe: 'response'
          })
        );
        return { ok: true, status: res.status, body: res.body };
      } catch (err) {
        return normalizeError(err);
      }
    },
    login: async (email, password) => {
      try {
        const res = await firstValueFrom(authService.login({ email, password }));
        return { ok: true, status: 200, body: res };
      } catch (err) {
        return normalizeError(err);
      }
    },
    refreshToken: async () => {
      try {
        const res = await firstValueFrom(authService.refreshToken());
        return { ok: true, status: 200, body: res };
      } catch (err) {
        return normalizeError(err);
      }
    },
    logout: async () => {
      try {
        const res = await firstValueFrom(authService.logout());
        return { ok: true, status: 200, body: res };
      } catch (err) {
        return normalizeError(err);
      }
    },
    uploadDummyEvidence: async (evaluationId, indicatorId, filename, content, mimeType) => {
      try {
        const file = new File([content], filename, { type: mimeType });
        const res = await firstValueFrom(
          evidenceService.uploadEvidence(evaluationId, indicatorId, file)
        );
        return { ok: true, status: 200, body: res };
      } catch (err) {
        return normalizeError(err);
      }
    },
    downloadEvidence: async (evaluationId, evidenceId) => {
      try {
        const blob = await firstValueFrom(
          evidenceService.downloadEvidence(evaluationId, evidenceId)
        );
        const text = await blob.text();
        return {
          ok: true,
          status: 200,
          size: blob.size,
          type: blob.type,
          text
        };
      } catch (err) {
        return normalizeError(err);
      }
    },
    getLogoutPhase: () => logoutState.phase(),
    getLogoutGeneration: () => logoutState.generation,
    beginLogoutAuthorization: () => logoutState.beginAuthorization(),
    authorizeLogout: () => logoutState.authorizeLogout(),
    finishLogout: () => logoutState.finishLogout(),
    clearSessionLogout: () => SessionService.logout()
  };
}

bootstrapHarness().catch(err => {
  console.error('Harness bootstrap error:', err);
  (window as unknown as { __R02_2_BOOT_ERROR__?: string }).__R02_2_BOOT_ERROR__ =
    String(err);
});
