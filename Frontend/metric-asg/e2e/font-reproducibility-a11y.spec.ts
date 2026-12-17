import { test, expect, Page } from '@playwright/test';

const DISALLOWED_CDNS = [
  'fonts.googleapis.com',
  'fonts.gstatic.com',
  'cdn.jsdelivr.net',
];

function trackExternalFontRequests(page: Page, baseURL: string) {
  const cdnRequests: string[] = [];
  const localFontResponses: Array<{ url: string; status: number }> = [];

  page.on('request', (req) => {
    const url = req.url();
    if (DISALLOWED_CDNS.some((host) => url.includes(host))) {
      cdnRequests.push(url);
    }
  });

  page.on('response', (res) => {
    const url = res.url();
    if (
      new URL(url).origin === new URL(baseURL).origin &&
      /\.(ttf|woff2?|css)(\?|$)/i.test(url)
    ) {
      localFontResponses.push({ url, status: res.status() });
    }
  });

  return { cdnRequests, localFontResponses };
}

test.describe('T04 - Reproducibilidad tipográfica local y accesibilidad focalizada', () => {
  test('carga local de Material Icons, Bootstrap Icons y Roboto sin solicitudes CDN en /login', async ({ page, baseURL }) => {
    const { cdnRequests, localFontResponses } = trackExternalFontRequests(page, baseURL!);

    await page.goto('/login', { waitUntil: 'networkidle' });
    await page.evaluate(async () => {
      await document.fonts.ready;
      await Promise.all([
        document.fonts.load('300 16px Roboto'),
        document.fonts.load('400 16px Roboto'),
        document.fonts.load('500 16px Roboto'),
      ]);
    });

    const fontStatus = await page.evaluate(() => {
      const faces = Array.from(document.fonts).map((f) => ({
        family: f.family.replace(/['"]/g, ''),
        weight: f.weight,
        status: f.status,
      }));
      return {
        materialIconsLoaded: faces.some((f) => f.family === 'Material Icons' && f.status === 'loaded'),
        bootstrapIconsLoaded: faces.some((f) => f.family === 'bootstrap-icons' && f.status === 'loaded'),
        robotoLoaded: faces.some((f) => f.family === 'Roboto' && f.status === 'loaded'),
        faces,
      };
    });

    expect(cdnRequests, 'No debe haber solicitudes a CDNs externos eliminados').toEqual([]);
    expect(fontStatus.materialIconsLoaded, 'Material Icons debe cargarse localmente').toBe(true);
    expect(fontStatus.bootstrapIconsLoaded, 'Bootstrap Icons debe cargarse localmente').toBe(true);
    expect(fontStatus.robotoLoaded, 'Roboto debe cargarse localmente').toBe(true);

    const ttfOrWoffLoaded = localFontResponses.some(
      (r) => r.status === 200 && /\.(ttf|woff2?)(\?|$)/i.test(r.url)
    );
    expect(ttfOrWoffLoaded, 'Debe servirse al menos una fuente local con HTTP 200').toBe(true);

    // Verificar ligadura en Material Icons (un glifo cuadrado mide ~24px, no >70px como texto plano "visibility")
    const toggleIcon = page.locator('.toggle-password .material-icons');
    await expect(toggleIcon).toBeVisible();
    await expect(toggleIcon).toHaveAttribute('aria-hidden', 'true');

    const iconMetrics = await toggleIcon.evaluate((el) => {
      const style = window.getComputedStyle(el);
      const rect = el.getBoundingClientRect();
      return {
        fontFamily: style.fontFamily,
        width: rect.width,
        height: rect.height,
        text: el.textContent?.trim(),
      };
    });

    expect(iconMetrics.fontFamily).toContain('Material Icons');
    expect(iconMetrics.width).toBeLessThanOrEqual(36);
    expect(iconMetrics.height).toBeLessThanOrEqual(36);

    // Verificar semántica accesible del botón de contraseña
    const toggleBtn = page.locator('.toggle-password');
    await expect(toggleBtn).toHaveAttribute('type', 'button');
    await expect(toggleBtn).toHaveAttribute('aria-label', 'Mostrar contraseña');
    await expect(page.locator('#password')).toHaveAttribute('type', 'password');

    await toggleBtn.click();
    await expect(page.locator('#password')).toHaveAttribute('type', 'text');
    await expect(toggleBtn).toHaveAttribute('aria-label', 'Ocultar contraseña');

    await toggleBtn.click();
    await expect(page.locator('#password')).toHaveAttribute('type', 'password');
    await expect(toggleBtn).toHaveAttribute('aria-label', 'Mostrar contraseña');
  });

  test('ligaduras Material Icons renderizadas correctamente en footer protegido sin CDN', async ({ page, baseURL }) => {
    const { cdnRequests } = trackExternalFontRequests(page, baseURL!);

    await page.addInitScript(() => {
      sessionStorage.setItem('metricasg-selected-company-id', '501');
    });

    await page.route('**/api/**', async (route) => {
      const req = route.request();
      const path = new URL(req.url()).pathname.replace(/\/$/, '');
      if (req.method() === 'POST' && path === '/api/auth/refresh-token') {
        return route.fulfill({ status: 200, json: { token: 'token-e2e-ficticio' } });
      }
      if (req.method() === 'GET' && path === '/api/users/profile/me') {
        return route.fulfill({
          status: 200,
          json: {
            id: 9001, name: 'Usuario E2E', lastname: 'Auditoria', position: 'Analista',
            email: 'audit@example.test', phone: null, role: 'user', profile_photo: null,
            joined: '2026-11-25T12:00:00', last_login: '2026-11-25T12:00:00', active: true,
          },
        });
      }
      if (req.method() === 'GET' && path === '/api/companies/me/memberships') {
        return route.fulfill({
          status: 200,
          json: [{ membership_id: 1001, company_id: 501, company_name: 'Empresa E2E', role: 'COMPANY_ADMIN', joined_at: '2026-11-25T12:00:00' }],
        });
      }
      if (req.method() === 'GET' && path === '/api/notifications/me/unread-count') {
        return route.fulfill({ status: 200, json: { unread_count: 0 } });
      }
      if (req.method() === 'GET' && path === '/api/notifications/me') {
        return route.fulfill({ status: 200, json: [] });
      }
      if (req.method() === 'GET' && path === '/api/evaluations/dashboard/history/me') {
        return route.fulfill({ status: 200, json: { history: [] } });
      }
      if (req.method() === 'GET' && path === '/api/evaluations/results/me') {
        return route.fulfill({ status: 404, json: { detail: 'No results' } });
      }
      return route.fulfill({ status: 200, json: [] });
    });

    await page.goto('/user/home', { waitUntil: 'networkidle' });
    await page.evaluate(() => document.fonts.ready);

    expect(cdnRequests).toEqual([]);

    const footerIcons = page.locator('footer .asg-footer__contact .material-icons');
    await expect(footerIcons).toHaveCount(3);

    for (const icon of await footerIcons.all()) {
      await expect(icon).toHaveAttribute('aria-hidden', 'true');
      const box = await icon.boundingBox();
      expect(box).not.toBeNull();
      expect(box!.width).toBeLessThanOrEqual(36);
    }
  });
});
