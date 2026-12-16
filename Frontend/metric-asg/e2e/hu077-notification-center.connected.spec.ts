import { expect, Page, test } from '@playwright/test';

const CONNECTED = process.env['E2E_CONNECTED'] === '1';
const ADMIN_EMAIL = process.env['E2E_INVITER_EMAIL'] ?? '';
const ADMIN_PASSWORD = process.env['E2E_INVITER_PASSWORD'] ?? '';
const RECIPIENT_EMAIL = process.env['E2E_RECIPIENT_EMAIL'] ?? '';
const RECIPIENT_PASSWORD = process.env['E2E_RECIPIENT_PASSWORD'] ?? '';
const OTHER_EMAIL = process.env['E2E_OTHER_EMAIL'] ?? '';
const OTHER_PASSWORD = process.env['E2E_OTHER_PASSWORD'] ?? '';

async function loginViaUi(page: Page, email: string, password: string): Promise<void> {
  await page.goto('/login');
  await page.fill('#email', email);
  await page.fill('#password', password);
  await Promise.all([
    page.waitForResponse(r => r.url().includes('/api/auth/login') && r.request().method() === 'POST'),
    page.getByRole('button', { name: /Iniciar sesión/i }).click()
  ]);
  await page.waitForURL(/\/user/);

  const storageTokens = await page.evaluate(() => ({
    sessionToken: sessionStorage.getItem('token'),
    localToken: localStorage.getItem('token')
  }));
  expect(storageTokens.sessionToken).toBeNull();
  expect(storageTokens.localToken).toBeNull();
}

async function logoutViaUi(page: Page): Promise<void> {
  await page.locator('button[aria-label="Abrir menú de perfil"]').click();
  await Promise.all([
    page.waitForResponse(r => r.url().includes('/api/auth/logout') && r.request().method() === 'POST'),
    page.locator('.user-navbar__logout').click()
  ]);
  await page.waitForURL(/\/home|\/login/);
}

test.describe('HU-077 Connected Notification Center E2E (GATE-R02)', () => {
  test.skip(
    !CONNECTED || !ADMIN_EMAIL || !RECIPIENT_EMAIL || !OTHER_EMAIL,
    'Requires isolated connected stack with E2E_CONNECTED=1 and synthetic account env vars'
  );

  test('generates real invitation notification, displays badge, marks read across reload, and isolates other accounts', async ({
    page
  }) => {
    // 1. Company admin logs in and triggers a real company invitation event.
    await loginViaUi(page, ADMIN_EMAIL, ADMIN_PASSWORD);
    await expect(page.getByRole('button', { name: /Seleccionar empresa:.*Administrador empresarial/i })).toBeVisible();
    await page.getByRole('link', { name: 'Empresa', exact: true }).click();
    await expect(page).toHaveURL(/\/user\/company-settings(?:[?#].*)?$/);
    await expect(page.getByRole('heading', { name: 'Invitar integrante', exact: true })).toBeVisible();
    await page.locator('#invitationEmail').fill(RECIPIENT_EMAIL);
    const [invitationResponse] = await Promise.all([
      page.waitForResponse(
        r => new URL(r.url()).pathname.replace(/\/+$/,'') === '/api/company-invitations' && r.request().method() === 'POST'
      ),
      page.getByRole('button', { name: /Enviar invitación/i }).click()
    ]);
    if (!invitationResponse.ok()) {
      const error = await invitationResponse.json().catch(() => null);
      const details = Array.isArray(error?.detail)
        ? error.detail.map((item: any) => ({ loc: item.loc, type: item.type }))
        : [];
      throw new Error(`Invitation HTTP ${invitationResponse.status()} validation=${JSON.stringify(details)}`);
    }
    expect(invitationResponse.ok()).toBeTruthy();
    await logoutViaUi(page);

    // 2. Authorized recipient logs in and verifies unread badge + center item.
    await loginViaUi(page, RECIPIENT_EMAIL, RECIPIENT_PASSWORD);
    const badge = page.locator('.notification-badge');
    await expect(badge).toBeVisible();
    const initialUnread = Number((await badge.textContent())?.trim() ?? '0');
    expect(initialUnread).toBeGreaterThanOrEqual(1);

    await page.locator('.notification-trigger').click();
    const unreadItem = page.locator('.notification-item--unread').first();
    await expect(unreadItem).toBeVisible();

    const markButton = unreadItem.locator('.notification-mark-read');
    await Promise.all([
      page.waitForResponse(
        r =>
          /\/api\/notifications\/me\/\d+\/read$/.test(new URL(r.url()).pathname) &&
          r.request().method() === 'PATCH' &&
          r.status() === 200
      ),
      markButton.click()
    ]);

    if (initialUnread === 1) {
      await expect(badge).toBeHidden();
    } else {
      await expect(badge).toHaveText(String(initialUnread - 1));
    }

    // 3. Reload page (real GATE-R02 session restoration) and confirm read persistence.
    await page.reload();
    await page.waitForURL(/\/user/);
    if (initialUnread === 1) {
      await expect(page.locator('.notification-badge')).toBeHidden();
    }
    await page.locator('.notification-trigger').click();
    await expect(page.locator('.notification-read-label').first()).toBeVisible();
    await logoutViaUi(page);

    // 4. Unauthorized other user does not see the recipient's notification.
    await loginViaUi(page, OTHER_EMAIL, OTHER_PASSWORD);
    await expect(page.locator('.notification-badge')).toBeHidden();
  });
});
