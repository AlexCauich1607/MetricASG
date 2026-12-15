import { expect, test } from '@playwright/test';

test.describe('GATE-R02-B2-B Browser Auth Security (Mocked Backend)', () => {
  test('IF12-43 & OBS-R02-B2-04: real two-tab login, restore, UI logout propagation, and zero credentials in storage/BroadcastChannel', async ({
    context
  }) => {
    const issuedTokens = ['jwt-login-1', 'jwt-restored-2'];
    let refreshCount = 0;

    await context.route('**/api/auth/login', async route => {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        headers: {
          'Set-Cookie': 'csrf_token=csrf-e2e-1; Path=/; SameSite=Lax'
        },
        body: JSON.stringify({
          access_token: issuedTokens[0],
          token_type: 'bearer',
          user: {
            id: 77,
            name: 'E2E User',
            role: 'user',
            email: 'e2e@test.local',
            profile_photo: null
          }
        })
      });
    });

    await context.route('**/api/auth/refresh-token', async route => {
      refreshCount++;
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({ token: issuedTokens[1] })
      });
    });

    await context.route('**/api/users/profile/me', async route => {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({
          id: 77,
          name: 'E2E User',
          role: 'user',
          email: 'e2e@test.local',
          profile_photo: null
        })
      });
    });

    await context.route('**/api/companies/me', async route => {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify([])
      });
    });

    await context.route('**/api/notifications/**', async route => {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify([])
      });
    });

    await context.route('**/api/auth/logout', async route => {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({ success: true })
      });
    });

    const page1 = await context.newPage();

    // Spy BroadcastChannel messages to prove no tokens/secrets are ever sent
    await page1.addInitScript(() => {
      const OrigBC = window.BroadcastChannel;
      (window as any).__bcMessages = [];
      window.BroadcastChannel = class extends OrigBC {
        override postMessage(message: unknown): void {
          (window as any).__bcMessages.push(message);
          super.postMessage(message);
        }
      };
    });

    await page1.goto('/login');
    await page1.fill('#email', 'e2e@test.local');
    await page1.fill('#password', 'Test-Password-123!');
    await page1.getByRole('button', { name: /Iniciar sesión/i }).click();
    await page1.waitForURL(/\/user/);

    const storageCheck = await page1.evaluate(() => ({
      ssToken: sessionStorage.getItem('token'),
      lsToken: localStorage.getItem('token')
    }));
    expect(storageCheck.ssToken).toBeNull();
    expect(storageCheck.lsToken).toBeNull();

    await page1.reload();
    await page1.waitForURL(/\/user/);
    expect(refreshCount).toBeGreaterThanOrEqual(1);

    // Open Tab 2 and genuinely authenticate it via bootstrap restoration
    const page2 = await context.newPage();
    await page2.goto('/user');
    await page2.waitForURL(/\/user/);

    // Trigger REAL UI logout from page2 (no fabricated BroadcastChannel message)
    await page2.locator('button[aria-label="Abrir menú de perfil"]').click();
    await Promise.all([
      page2.waitForResponse(r => r.url().includes('/api/auth/logout') && r.request().method() === 'POST'),
      page2.locator('.user-navbar__logout').click()
    ]);

    // page1 must close its session and navigate to /login via real BroadcastChannel propagation
    await page1.waitForURL(/\/login/);

    const bcMsgs = await page1.evaluate(() => (window as any).__bcMessages);
    for (const msg of bcMsgs) {
      const serialized = JSON.stringify(msg);
      expect(serialized).not.toContain('jwt-');
    }
  });
});

test.describe('GATE-R02-B2-B Connected Angular-Backend-PostgreSQL Auth', () => {
  test.skip(
    !process.env['CONNECTED_TEST_EMAIL'] || !process.env['CONNECTED_TEST_PASSWORD'],
    'Requires live Backend and CONNECTED_TEST_EMAIL / CONNECTED_TEST_PASSWORD'
  );

  test('OBS-R02-B2-01: login -> reload restore -> mandatory UI logout -> 401 on old access & refresh -> cannot restore', async ({
    page
  }) => {
    const email = process.env['CONNECTED_TEST_EMAIL']!;
    const password = process.env['CONNECTED_TEST_PASSWORD']!;
    const liveBase = process.env['CONNECTED_BACKEND_URL'] || 'http://127.0.0.1:18000';

    await page.route('http://localhost:8000/**', async route => {
      const targetUrl = route.request().url().replace('http://localhost:8000', liveBase);
      const response = await route.fetch({ url: targetUrl });
      await route.fulfill({ response });
    });

    await page.goto('/login');
    await page.fill('#email', email);
    await page.fill('#password', password);

    const [loginResp] = await Promise.all([
      page.waitForResponse(r => r.url().includes('/api/auth/login') && r.request().method() === 'POST'),
      page.getByRole('button', { name: /Iniciar sesión/i }).click()
    ]);
    expect(loginResp.status()).toBe(200);
    expect(loginResp.headers()['cache-control']?.toLowerCase()).toContain('no-store');
    const loginBody = await loginResp.json();
    const capturedAccessToken: string = loginBody.access_token;
    expect(capturedAccessToken).toBeTruthy();

    await page.waitForURL(/\/user/);

    // Verify no JWT in Web Storage
    expect(await page.evaluate(() => sessionStorage.getItem('token'))).toBeNull();
    expect(await page.evaluate(() => localStorage.getItem('token'))).toBeNull();

    // Reload -> real Backend refresh-token + /api/users/profile/me
    const [refreshResp] = await Promise.all([
      page.waitForResponse(
        r => r.url().includes('/api/auth/refresh-token') && r.request().method() === 'POST'
      ),
      page.reload()
    ]);
    expect(refreshResp.status()).toBe(200);
    const refreshBody = await refreshResp.json();
    const restoredAccessToken: string = refreshBody.token;
    await page.waitForURL(/\/user/);

    const cookiesBefore = await page.context().cookies();
    const csrfCookie = cookiesBefore.find(c => c.name === 'csrf_token');
    expect(csrfCookie?.value).toBeTruthy();

    // Mandatory UI logout (must NOT skip!)
    const profileMenuBtn = page.locator('button[aria-label="Abrir menú de perfil"]');
    await expect(profileMenuBtn).toBeVisible();
    await profileMenuBtn.click();

    const logoutBtn = page.locator('.user-navbar__logout');
    await expect(logoutBtn).toBeVisible();

    const [logoutResp] = await Promise.all([
      page.waitForResponse(r => r.url().includes('/api/auth/logout') && r.request().method() === 'POST'),
      logoutBtn.click()
    ]);
    expect(logoutResp.status()).toBe(200);
    expect(logoutResp.request().headers()['authorization']).toBe(`Bearer ${restoredAccessToken}`);
    expect(logoutResp.request().headers()['x-csrf-token']).toBeTruthy();
    await page.waitForURL(/\/home/);

    // Verify old access JWT and restored access JWT are both rejected with 401 (SID revoked in PostgreSQL)
    const oldAccessStatus = await page.evaluate(
      async ({ url, tok }) => {
        const res = await fetch(`${url}/api/users/profile/me`, {
          headers: { Authorization: `Bearer ${tok}` }
        });
        return res.status;
      },
      { url: liveBase, tok: capturedAccessToken }
    );
    expect(oldAccessStatus).toBe(401);

    const restoredAccessStatus = await page.evaluate(
      async ({ url, tok }) => {
        const res = await fetch(`${url}/api/users/profile/me`, {
          headers: { Authorization: `Bearer ${tok}` }
        });
        return res.status;
      },
      { url: liveBase, tok: restoredAccessToken }
    );
    expect(restoredAccessStatus).toBe(401);

    // Reload /user -> must NOT restore session (redirected to /login)
    await page.goto('/user');
    await page.waitForURL(/\/login/);
  });
});
