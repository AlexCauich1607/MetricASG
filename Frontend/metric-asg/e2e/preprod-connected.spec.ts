import { expect, test } from '@playwright/test';

/**
 * GATE-R07 B3.4/B3.5A — Connected E2E Acceptance Suite (Preproduction / Local Compose).
 * Distinguishes:
 *   - Mocked unit/e2e tests: playwright.config.ts
 *   - Local Compose integration: E2E_CONNECTED=1 PLAYWRIGHT_BASE_URL=http://127.0.0.1:8080
 *   - Remote preproduction HTTPS: E2E_CONNECTED=1 PLAYWRIGHT_BASE_URL=https://<METRICASG_DOMAIN>
 *
 * Requires synthetic test credentials via env vars when running connected flows:
 *   E2E_CONNECTED=1, E2E_USER_EMAIL, E2E_USER_PASSWORD
 */

const CONNECTED = process.env['E2E_CONNECTED'] === '1';
const userEmail = process.env['E2E_USER_EMAIL'] ?? '';
const userPassword = process.env['E2E_USER_PASSWORD'] ?? '';

test.describe('GATE-R07 Connected Preproduction Smoke & Session Guard', () => {
  test.skip(!CONNECTED, 'Requires E2E_CONNECTED=1 against running local or remote preproduction stack.');

  test('serves SPA root, blocks internal API docs, and exposes health', async ({ page, request }) => {
    const health = await request.get('/health/ready');
    expect(health.status()).toBe(200);

    const docs = await request.get('/docs');
    expect(docs.status()).toBe(404);

    await page.goto('/login');
    await expect(page.locator('#email')).toBeVisible();
    await expect(page.locator('#password')).toBeVisible();
  });

  test('authenticates, accesses protected route, logs out cleanly, and blocks post-logout access', async ({ page }) => {
    test.skip(!userEmail || !userPassword, 'Requires E2E_USER_EMAIL and E2E_USER_PASSWORD for connected auth flow.');

    await page.goto('/login');
    await page.fill('#email', userEmail);
    await page.fill('#password', userPassword);

    const [loginResponse] = await Promise.all([
      page.waitForResponse(r => r.url().includes('/api/auth/login') && r.request().method() === 'POST'),
      page.getByRole('button', { name: /Iniciar sesión/i }).click(),
    ]);
    expect(loginResponse.status()).toBe(200);
    await page.waitForURL(/\/user/);

    const storageTokens = await page.evaluate(() => ({
      sessionToken: sessionStorage.getItem('token'),
      localToken: localStorage.getItem('token'),
    }));
    expect(storageTokens.sessionToken).toBeNull();
    expect(storageTokens.localToken).toBeNull();

    const profileMenuBtn = page.locator('button[aria-label="Abrir menú de perfil"]');
    await expect(profileMenuBtn).toBeVisible();

    await page.goto('/user/company-settings');
    await expect(page).toHaveURL(/\/user\/company-settings/);

    // Mandatory logout verification (no conditional skip)
    await profileMenuBtn.click();
    const [logoutResponse] = await Promise.all([
      page.waitForResponse(r => r.url().includes('/api/auth/logout') && r.request().method() === 'POST'),
      page.locator('.user-navbar__logout').click(),
    ]);
    expect(logoutResponse.status()).toBe(200);
    await page.waitForURL(/\/home|\/login/);

    // Verify session does not reactivate and protected route is blocked after logout
    await page.goto('/user/company-settings');
    await page.waitForURL(/\/login|\/home/);
    await expect(profileMenuBtn).toBeHidden();
  });
});
