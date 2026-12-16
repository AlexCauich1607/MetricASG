import { expect, Page, test } from '@playwright/test';

const CONNECTED = process.env['E2E_CONNECTED'] === '1';
const ADMIN_EMAIL = process.env['E2E_PLATFORM_ADMIN_EMAIL'] ?? '';
const ADMIN_PASSWORD = process.env['E2E_PLATFORM_ADMIN_PASSWORD'] ?? '';
const TARGET_COMPANY = process.env['E2E_TARGET_COMPANY_NAME'] ?? '';

async function loginAdminViaUi(page: Page): Promise<void> {
  await page.goto('/login');
  await page.fill('#email', ADMIN_EMAIL);
  await page.fill('#password', ADMIN_PASSWORD);
  await Promise.all([
    page.waitForResponse(r => r.url().includes('/api/auth/login') && r.request().method() === 'POST'),
    page.getByRole('button', { name: /Iniciar sesión/i }).click()
  ]);
  await page.waitForURL(/\/admin/);
}

test.describe('HU-079 Connected Admin Company Management (B4)', () => {
  test.skip(
    !CONNECTED || !ADMIN_EMAIL || !ADMIN_PASSWORD || !TARGET_COMPANY,
    'Requires isolated connected stack with E2E_CONNECTED=1 and synthetic platform admin env vars'
  );

  test('filters directory, opens company detail, and executes deactivate/reactivate with mandatory reason', async ({
    page
  }) => {
    await loginAdminViaUi(page);
    await page.goto('/admin/companies');
    await page.fill('#company-search', TARGET_COMPANY);
    await page.getByRole('button', { name: new RegExp(`Ver detalle de ${TARGET_COMPANY}`, 'i') }).click();

    await expect(page.locator('#admin-company-detail-title')).toContainText(TARGET_COMPANY);
    await page.getByRole('button', { name: /Desactivar empresa/i }).click();
    await page.fill('#company-op-reason', 'Suspensión controlada E2E');
    await page.getByRole('button', { name: /^Confirmar$/i }).click();
    await expect(page.getByText(/Empresa desactivada correctamente/i)).toBeVisible();

    await page.getByRole('button', { name: /Reactivar empresa/i }).click();
    await page.fill('#company-op-reason', 'Reactivación controlada E2E');
    await page.getByRole('button', { name: /^Confirmar$/i }).click();
    await expect(page.getByText(/Empresa reactivada correctamente/i)).toBeVisible();
  });
});
