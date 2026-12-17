import { expect, test } from '@playwright/test';

type FailureMode =
  | 'unavailable'
  | 'connection-refused'
  | 'timeout'
  | 'profile-unauthorized';

const scenarios: FailureMode[] = [
  'unavailable',
  'connection-refused',
  'timeout',
  'profile-unauthorized'
];

test.describe('GATE-R05-T12 Startup resilience', () => {
  for (const mode of scenarios) {
    test(`protected startup: ${mode}`, async ({
      page, context, baseURL
    }) => {
      test.setTimeout(45000);

      const allowedOrigin = new URL(baseURL!).origin;
      let refreshCalls = 0;
      let profileCalls = 0;
      let refreshStarted = 0;

      await context.route('**/*', async route => {
        const url = new URL(route.request().url());

        if (url.pathname === '/api/auth/refresh-token') {
          refreshCalls++;
          refreshStarted = Date.now();

          if (mode === 'connection-refused') {
            await route.abort('connectionrefused');
            return;
          }

          if (mode === 'timeout') {
            await new Promise<void>(
              resolve => setTimeout(resolve, 15000)
            );

            await route.abort('timedout').catch(() => {});
            return;
          }

          if (mode === 'profile-unauthorized') {
            await route.fulfill({
              status: 200,
              json: { token: 'r05-provisional-token' }
            });
            return;
          }

          await route.fulfill({
            status: 503,
            json: { detail: 'Synthetic unavailable' }
          });
          return;
        }

        if (url.pathname === '/api/users/profile/me') {
          profileCalls++;

          await route.fulfill({
            status: 401,
            json: { detail: 'Synthetic unauthorized' }
          });
          return;
        }

        if (url.pathname.startsWith('/api/')) {
          await route.fulfill({
            status: 503,
            json: { detail: 'Synthetic unavailable' }
          });
          return;
        }

        if (url.origin !== allowedOrigin) {
          await route.abort('blockedbyclient');
          return;
        }

        await route.continue();
      });

      const started = Date.now();

      await page.goto('/user', {
        waitUntil: 'domcontentloaded'
      });

      await expect(page).toHaveURL(
        /\/login(?:[?#].*)?$/,
        { timeout: 30000 }
      );

      await expect(page.locator('#email')).toBeVisible();
      await expect(page.locator('#password')).toBeVisible();

      await page.locator('#email').fill('r05@test.local');
      await expect(page.locator('#email'))
        .toHaveValue('r05@test.local');

      const elapsed = Date.now() - started;

      expect(refreshCalls).toBe(1);
      expect(refreshStarted).toBeGreaterThan(0);

      if (mode === 'profile-unauthorized') {
        expect(profileCalls).toBe(1);
      } else {
        expect(profileCalls).toBe(0);
      }

      if (mode === 'timeout') {
        expect(Date.now() - refreshStarted)
          .toBeGreaterThanOrEqual(9000);

        expect(elapsed).toBeLessThan(30000);
      }

      expect(await page.evaluate(
        () => localStorage.getItem('token')
      )).toBeNull();

      expect(await page.evaluate(
        () => sessionStorage.getItem('token')
      )).toBeNull();

      console.log(
        `R05_STARTUP mode=${mode}` +
        ` elapsed_ms=${elapsed}` +
        ` refresh=${refreshCalls}` +
        ` profile=${profileCalls}`
      );
    });
  }
});