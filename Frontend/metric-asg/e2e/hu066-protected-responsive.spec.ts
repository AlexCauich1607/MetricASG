import { test, expect, Page } from '@playwright/test';

// HU-066: synthetic, read-only API fixtures. Real Angular guards stay active.
const widths = [320, 375, 390, 768, 1024, 1440];
const date = '2026-11-25T12:00:00';
const member = { membership_id: 1001, company_id: 501, company_name: 'Empresa E2E', role: 'COMPANY_ADMIN', joined_at: date };
const company = { id: 501, name: member.company_name, sector_id: 1, size_id: 1, active: true, biannual_evaluation: false, next_evaluation: '2027-05-25' };
const user = { id: 9001, name: 'Usuario E2E', lastname: 'Auditoria', position: 'Analista', email: 'audit@example.test', phone: null, role: 'user', profile_photo: null, joined: date, last_login: date, active: true };
const level = { id: 1, methodology_id: 1, name: 'Inicial E2E', value: 1, min_score: 0, max_score: 10, is_removable: false, color: '#00245D' };
const methodology = { id: 1, name: 'Metodologia E2E', version: '1.0', status: 'PUBLISHED', is_active: true };
const ambit = { id: 1, methodology_id: 1, name: 'Ambiental', description: 'Gestion ambiental', letter: 'A', color: '#32A344', is_removable: false };
const component = { id: 1, ambit_id: 1, name: 'Energia E2E', description: 'Gestion energetica', display_order: 1 };
const indicator = { id: 1, ambit_id: 1, component_id: 1, title: 'Indicador E2E', question: 'Como se gestiona la energia?' };
const resultAmbit = { ambit_id: 1, ambit_name: ambit.name, score: 6, letter: 'A', color: ambit.color, maturity_level: level.name, maturity_color: level.color, feedback: 'Mejorar la gestion energetica.', components: [{ component_id: 1, name: component.name, description: component.description, display_order: 1, score: 6, indicator_count: 1, answered_count: 1, indicators: [{ indicator_id: 1, title: indicator.title, question: indicator.question, score: 6, maturity_level_id: 1, maturity_level: level.name, maturity_color: level.color, indicator_answer_id: 1, answer_text: 'En desarrollo' }] }], unassigned_indicators: [] };
const result = { evaluation_id: 101, methodology_id: 1, methodology_version: '1.0', date, global_score: 6, global_maturity_level: level.name, global_maturity_color: level.color, ambits: [resultAmbit] };
const previousDate = '2026-05-25T12:00:00';
const history = [{ evaluation_id: 101, date, global_score: 6, ambits: [{ ambit_id: 1, ambit_name: ambit.name, ambit_color: ambit.color, score: 6, letter: 'A' }] }, { evaluation_id: 100, date: previousDate, global_score: 5, ambits: [{ ambit_id: 1, ambit_name: ambit.name, ambit_color: ambit.color, score: 5, letter: 'A' }] }];
const dashboard = { history: [...history].reverse().map((h, i) => ({ ...h, methodology_id: 1, methodology_version: '1.0', global_delta: i ? 1 : null, ambits: h.ambits.map(a => ({ ...a, delta: i ? 1 : null })) })) };
const comparison = { comparable: true, warning: null, evaluations: [...history].reverse().map(h => ({ ...h, methodology_id: 1, methodology_version: '1.0' })), differences: { global_score: 1, ambits: [{ ambit_id: 1, ambit_name: ambit.name, delta: 1 }] } };
const action = { id: 1, evaluation_id: 101, indicator_id: 1, ai_recommendation_id: null, title: 'Accion E2E', gap_description: 'Brecha energetica', description: 'Registrar consumos', priority: 'MEDIUM', responsible: 'Usuario E2E', target_date: '2027-01-20', status: 'PENDING', created_at: date, updated_at: date };
const responses: Record<string, unknown> = {
  '/api/companies/me/memberships': [member], '/api/companies/501': company,
  '/api/companies/501/members': [{ membership_id: 1001, user_id: user.id, name: user.name, lastname: user.lastname, email: user.email, position: user.position, role: member.role, status: 'ACTIVE', joined_at: date }],
  '/api/company-sectors': [{ id: 1, name: 'Sector E2E' }], '/api/company-sizes': [{ id: 1, name: 'Tamano E2E' }],
  '/api/users/profile/me': user, '/api/notifications/me': [], '/api/notifications/me/unread-count': { unread_count: 0 }, '/api/notifications/me/center': [], '/api/notifications/preferences/me': { in_app_enabled: true, email_enabled: false },
  '/api/evaluations/results/me': result, '/api/evaluations/101/results': result, '/api/evaluations/100/results': { ...result, evaluation_id: 100, date: previousDate, global_score: 5 },
  '/api/evaluations/history/me': { history, averages: { global_score: 5.5, ambits: [{ ...history[0].ambits[0], score: 5.5 }] } },
  '/api/evaluations/dashboard/history/me': dashboard, '/api/evaluations/compare': comparison,
  '/api/evaluations/structure/all': { methodology_id: 1, methodology_version: '1.0', ambits: [{ ...ambit, components: [component], indicators: [{ ...indicator, answers: [{ id: 1, maturity_level_id: 1, maturity_name: level.name, value: 1, text: 'En desarrollo' }] }] }] },
  '/api/evaluations/draft': null, '/api/evaluations/101/evidences': [],
  '/api/evaluations/101/ai-recommendations': { evaluation_id: 101, recommendations: [{ id: 1, indicator_id: 1, gap_description: action.gap_description, title: 'Recomendacion E2E', description: action.description, justification: 'Seguimiento', priority: 'MEDIUM', status: 'PENDING', reviewed_by: null, reviewed_at: null, improvement_action_id: null }] },
  '/api/evaluations/101/improvement-actions': [action], '/api/evaluations/101/improvement-actions/progress': { evaluation_id: 101, total: 1, pending: 1, in_progress: 0, completed: 0, cancelled: 0, progress_percentage: 0 },
  '/api/benchmark': { available: true, methodology_id: 1, global_average: 5, ambits: [{ ambit_id: 1, name: ambit.name, letter: 'A', average: 5 }] },
  '/api/methodologies': [methodology], '/api/ambits': [ambit], '/api/maturity-levels': [level], '/api/ambit-components': [component], '/api/indicators': [indicator],
  '/api/admin/summary': { users: { total: 1 }, companies: { total: 1, completed_evaluation: 1, pending_evaluation: 0 }, asg: { global_average: 6 }, users_by_month: [{ month: '2026-11', count: 1 }], ambits: [{ id: 1, name: ambit.name, letter: 'A', color: ambit.color, maturity_levels: [{ id: 1, name: level.name, color: level.color, user_count: 1 }] }] },
  '/api/admin/users/directory': { summary: { total: 1, administrators: 0, active: 1, without_company: 0 }, total: 1, limit: 10, offset: 0, companies: [{ id: 501, name: 'Empresa E2E' }], users: [{ ...user, company_count: 1, memberships: [{ ...member, company_active: true, status: 'ACTIVE' }] }] }
};
async function setup(page: Page, role: 'user' | 'admin') {
  const unexpected: string[] = [];
  const errors: string[] = [];
  page.on('pageerror', error => errors.push(error.message));
  await page.addInitScript(({role}) => {
    if (role === 'user') sessionStorage.setItem('metricasg-selected-company-id', '501');
  }, { role });
  await page.route('**/api/**', async route => {
    const request = route.request();
    const path = new URL(request.url()).pathname.replace(/\/$/, '');
    if (request.method() === 'POST' && path === '/api/auth/refresh-token') {
      return route.fulfill({ status: 200, json: { token: 'token-e2e-ficticio' } });
    }
    if (request.method() === 'GET' && path === '/api/users/profile/me') {
      return route.fulfill({ status: 200, json: { ...user, role } });
    }
    if (request.method() === 'GET' && Object.prototype.hasOwnProperty.call(responses, path)) {
      return route.fulfill({ status: 200, json: responses[path] });
    }
    unexpected.push(`${request.method()} ${path}`);
    return route.fulfill({ status: 501, json: { detail: 'Unmapped HU-066 fixture' } });
  });
  return { unexpected, errors };
}
const routes = [
  ['user-home', '/user/home', '#dashboard-performance-title'],
  ['evaluation', '/user/evaluation', '#evaluation-question-title'],
  ['results', '/user/analysis/results', '#results-next-steps-title'],
  ['history', '/user/analysis/evolution', '#history-trends-title'],
  ['compare', '/user/analysis/evolution/compare?evaluation_id_1=100&evaluation_id_2=101', '#comparison-overview-title'],
  ['benchmark', '/user/analysis/benchmark', '#benchmark-summary-title'],
  ['recommendations', '/user/improvement/recommendations', '#feedback-plan-title'],
  ['plan-selector', '/user/improvement/plan', '#planEvaluationId'],
  ['plan', '/user/improvement/plan/101', '#plan-action-title-1'],
  ['company', '/user/company-settings', '#company-information-title'],
  ['members', '/user/members', 'text=Usuario E2E Auditoria'],
  ['admin-dashboard', '/admin/dashboard', '#admin-analysis-title'],
  ['admin-users', '/admin/users', '#directory-search'],
  ['admin-company', '/admin/company', '#sector-filters-title'],
  ['admin-ambits', '/admin/ambits', 'text=Indicador E2E'],
  ['admin-maturity', '/admin/maturity-levels', '#maturity-detail-title']
] as const;
for (const [name, path, marker] of routes) {
  test(`HU-066 ${name} - six widths`, async ({ page }, testInfo) => {
    test.setTimeout(180_000);
    const { unexpected, errors } = await setup(page, path.startsWith('/admin') ? 'admin' : 'user');
    await page.setViewportSize({ width: 320, height: 900 });
    const response = await page.goto(path, { waitUntil: 'domcontentloaded' });
    expect(response?.ok()).toBe(true);
    await expect.poll(() => new URL(page.url()).pathname).toBe(path.split('?')[0]);
    await expect(page.locator(marker).first()).toBeVisible({ timeout: 20_000 });
    await page.evaluate(() => document.fonts.ready);
    for (const width of widths) {
      await test.step(`${width}px`, async () => {
        await page.setViewportSize({ width, height: 900 });
        await expect(page.locator(marker).first()).toBeVisible();
        await page.evaluate(() => new Promise<void>(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve()))));
        const dimensions = await page.evaluate(() => ({ scroll: document.documentElement.scrollWidth, client: document.documentElement.clientWidth }));
        console.log(`[HU066] ${name} ${width}px overflow=${Math.max(0, dimensions.scroll - dimensions.client)}px`);
        await page.screenshot({ path: testInfo.outputPath(`${name}-${width}.png`), fullPage: true });
        expect.soft(dimensions.scroll - dimensions.client, `${name} ${width}px horizontal overflow`).toBeLessThanOrEqual(0);
      });
    }
    expect.soft(unexpected, 'Unmapped API requests (fixture gaps, not product defects)').toEqual([]);
    expect.soft(errors, 'Uncaught browser errors').toEqual([]);
  });
}


// HU066_NAVIGATION_AUDIT

test('HU-066 navigation - global modules', async ({ page }) => {
  const { unexpected, errors } = await setup(page, 'user');

  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/user/home');

  await expect(page.locator('.company-context__trigger'))
    .toContainText(member.company_name);

  const navbar = page.locator('#mainNavbar');

  for (const [href, destination] of [
    ['/user/company-settings', '/user/company-settings'],
    ['/user/analysis', '/user/analysis/results'],
    ['/user/improvement', '/user/improvement/recommendations'],
    ['/user/home', '/user/home']
  ]) {
    const link = navbar.locator(`a[href="${href}"]`);

    await expect(link).toBeVisible();
    await link.click();

    await expect.poll(() => new URL(page.url()).pathname)
      .toBe(destination);
  }

  expect(unexpected).toEqual([]);
  expect(errors).toEqual([]);
});

test('HU-066 navigation - legacy redirects', async ({ page }) => {
  test.setTimeout(120_000);

  const { unexpected, errors } = await setup(page, 'user');

  const redirects = [
    ['/user/results', '/user/analysis/results'],
    ['/user/history', '/user/analysis/evolution'],
    ['/user/compare', '/user/analysis/evolution/compare'],
    ['/user/benchmark', '/user/analysis/benchmark'],
    ['/user/feedback', '/user/improvement/recommendations'],
    ['/user/evaluations/101/improvement-plan', '/user/improvement/plan/101']
  ];

  for (const [legacy, destination] of redirects) {
    await page.goto(
      `${legacy}?evaluation_id_1=100&evaluation_id_2=101&hu066=audit#verification`
    );

    await expect.poll(() => new URL(page.url()).pathname)
      .toBe(destination);

    const url = new URL(page.url());

    expect(url.searchParams.get('hu066')).toBe('audit');
    expect(url.hash).toBe('#verification');
  }

  expect(unexpected).toEqual([]);
  expect(errors).toEqual([]);
});

test('HU-066 navigation - single company', async ({ page }) => {
  await setup(page, 'user');

  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/user/home');

  const trigger = page.locator('.company-context__trigger');

  await expect(trigger).toContainText(member.company_name);
  await trigger.click();

  const options = page.locator('.company-context__option');

  await expect(options).toHaveCount(1);
  await expect(options.first())
    .toHaveAttribute('aria-current', 'true');
});

test('HU-066 navigation - membership loading', async ({ page }) => {
  await setup(page, 'user');

  let release!: () => void;

  const pending = new Promise<void>(resolve => {
    release = resolve;
  });

  await page.route('**/api/companies/me/memberships', async route => {
    await pending;
    await route.fulfill({ status: 200, json: [member] });
  });

  await page.setViewportSize({ width: 1440, height: 900 });

  try {
    await page.goto('/user/home', {
      waitUntil: 'domcontentloaded'
    });

    await expect(
      page.locator('.company-context [role="status"]')
    ).toBeVisible();

    await expect(
      page.locator('.company-context__trigger')
    ).toHaveCount(0);
  } finally {
    release();
  }

  await expect(page.locator('.company-context__trigger'))
    .toContainText(member.company_name);
});

test('HU-066 navigation - membership error', async ({ page }) => {
  await setup(page, 'user');

  await page.route('**/api/companies/me/memberships', async route => {
    await route.fulfill({
      status: 500,
      json: { detail: 'Synthetic membership error' }
    });
  });

  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/user/home');

  await expect(
    page.locator('.company-context [role="alert"]')
  ).toBeVisible();

  await expect(
    page.locator('.company-context__trigger')
  ).toHaveCount(0);
});


// HU066_INTERNAL_NAVIGATION

test('HU-066 internal navigation - analysis tabs', async ({ page }) => {
  test.setTimeout(90_000);

  const { unexpected, errors } = await setup(page, 'user');

  await page.setViewportSize({ width: 390, height: 900 });
  await page.goto('/user/analysis/results');

  await expect(page.locator('#results-next-steps-title')).toBeVisible();

  const navigation = page.locator('.analysis-navigation__tabs');

  const destinations = [
    ['/user/analysis/evolution', '#history-trends-title', 'location'],
    ['/user/analysis/benchmark', '#benchmark-summary-title', 'page'],
    ['/user/analysis/results', '#results-next-steps-title', 'page']
  ];

  for (const [destination, marker, ariaCurrent] of destinations) {
    const link = navigation.locator(`a[href="${destination}"]`);

    await expect(link).toBeVisible();
    await link.click();

    await expect.poll(() => new URL(page.url()).pathname)
      .toBe(destination);

    await expect(page.locator(marker)).toBeVisible();
    await expect(link).toHaveClass(/\bactive\b/);
    await expect(link).toHaveAttribute('aria-current', ariaCurrent);
  }

  expect(unexpected).toEqual([]);
  expect(errors).toEqual([]);
});

test('HU-066 internal navigation - results and improvement', async ({ page }) => {
  test.setTimeout(90_000);

  const { unexpected, errors } = await setup(page, 'user');

  await page.setViewportSize({ width: 390, height: 900 });
  await page.goto('/user/analysis/results');

  await expect(page.locator('#results-next-steps-title')).toBeVisible();

  await page.getByRole('button', {
    name: 'Ver recomendaciones',
    exact: true
  }).click();

  await expect.poll(() => new URL(page.url()).pathname)
    .toBe('/user/improvement/recommendations');

  await expect(page.locator('#feedback-plan-title')).toBeVisible();

  const navigation = page.locator('.improvement-navigation__tabs');

  const planTab = navigation.locator('a[href="/user/improvement/plan"]');

  await planTab.click();

  await expect.poll(() => new URL(page.url()).pathname)
    .toBe('/user/improvement/plan');

  await expect(page.locator('#planEvaluationId')).toBeVisible();
  await expect(planTab).toHaveAttribute('aria-current', 'location');

  await navigation.locator(
    'a[href="/user/improvement/recommendations"]'
  ).click();

  await expect(page.locator('#feedback-plan-title')).toBeVisible();

  await page.getByRole('button', {
    name: 'Consultar plan de mejora',
    exact: true
  }).click();

  await expect.poll(() => new URL(page.url()).pathname)
    .toBe('/user/improvement/plan/101');

  await expect(page.locator('#plan-action-title-1')).toBeVisible();

  await page.goto('/user/analysis/results');

  await expect(page.locator('#results-next-steps-title')).toBeVisible();

  await page.getByRole('button', {
    name: 'Ver plan de mejora',
    exact: true
  }).click();

  await expect.poll(() => new URL(page.url()).pathname)
    .toBe('/user/improvement/plan/101');

  await expect(page.locator('#plan-action-title-1')).toBeVisible();

  expect(unexpected).toEqual([]);
  expect(errors).toEqual([]);
});


// HU066_ACCESSIBILITY_AUDIT

const accessibilityRoutes = [
  ['public-home', '/home', '.home-hero__features'],
  ['public-login', '/login', '#email'],
  ['public-register', '/sing-up', '#name'],
  ...routes
] as const;

for (const [name, path, marker] of accessibilityRoutes) {
  test(`HU-066 accessibility - ${name}`, async ({ page }, testInfo) => {
    test.setTimeout(180_000);

    const { default: AxeBuilder } = await import('@axe-core/playwright');

    const isProtected =
      path.startsWith('/user/') || path.startsWith('/admin/');

    const diagnostics = isProtected
      ? await setup(page, path.startsWith('/admin/') ? 'admin' : 'user')
      : { unexpected: [] as string[], errors: [] as string[] };

    if (!isProtected) {
      page.on('pageerror', error =>
        diagnostics.errors.push(error.message)
      );
    }

    for (const width of [390, 1440]) {
      await test.step(`Accessibility at ${width}px`, async () => {
        await page.setViewportSize({ width, height: 900 });

        const response = await page.goto(path, {
          waitUntil: 'domcontentloaded'
        });

        expect(response?.ok()).toBe(true);

        await expect.poll(() => new URL(page.url()).pathname)
          .toBe(path.split('?')[0]);

        await expect(page.locator(marker).first())
          .toBeVisible({ timeout: 20_000 });

        if (name === 'public-home') {
          await expect(page.getByRole('main')).toBeVisible();
          await expect(page.locator('h1').first()).toBeVisible();

          const icons = page.locator(
            '.home-hero__features .material-icons'
          );

          await expect(icons).toHaveCount(3);

          for (const icon of await icons.all()) {
            await expect(icon).toBeVisible();
            await expect(icon).toHaveCSS(
              'color', 'rgb(64, 117, 43)'
            );
          }
        }

        await page.evaluate(() => document.fonts.ready);

        await page.evaluate(() =>
          new Promise<void>(resolve =>
            requestAnimationFrame(() =>
              requestAnimationFrame(() => resolve())
            )
          )
        );

        const result = await new AxeBuilder({ page })
          .withTags([
            'wcag2a',
            'wcag2aa',
            'wcag21a',
            'wcag21aa',
            'wcag22aa',
            'best-practice'
          ])
          .analyze();

        const summarize = (
          rules: typeof result.violations
        ) => rules.map(rule => ({
          id: rule.id,
          impact: rule.impact,
          tags: rule.tags,
          description: rule.description,
          help: rule.help,
          helpUrl: rule.helpUrl,
          nodes: rule.nodes.map(node => ({
            impact: node.impact,
            target: node.target,
            html: node.html,
            failureSummary: node.failureSummary,
            any: node.any,
            all: node.all,
            none: node.none
          }))
        }));

        const evidence = {
          route: name,
          path,
          width,
          violations: summarize(result.violations),
          incomplete: summarize(result.incomplete),
          passes: result.passes.map(rule => rule.id),
          inapplicable: result.inapplicable.map(rule => rule.id)
        };

        console.log(
          `[HU066-A11Y] ${name} ${width}px ` +
          `violations=${result.violations.length} ` +
          `incomplete=${result.incomplete.length} ` +
          `passes=${result.passes.length}`
        );

        console.log(
          '[HU066-A11Y-DETAIL] ' + JSON.stringify(evidence)
        );

        await testInfo.attach(`a11y-${name}-${width}.json`, {
          body: JSON.stringify(evidence, null, 2),
          contentType: 'application/json'
        });

        // HU066_WCAG_REGRESSION_GATE
        const wcagViolations = result.violations.filter(rule =>
          rule.tags.some(tag =>
            /^wcag(?:2|21|22)(?:a|aa)$/.test(tag)
          )
        );

        expect.soft(
          summarize(wcagViolations),
          `WCAG violations: ${name} at ${width}px`
        ).toEqual([]);
      });
    }

    expect.soft(
      diagnostics.unexpected,
      'Unmapped API requests'
    ).toEqual([]);

    expect.soft(
      diagnostics.errors,
      'Uncaught browser errors'
    ).toEqual([]);
  });
}
