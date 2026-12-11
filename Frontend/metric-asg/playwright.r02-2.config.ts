import { defineConfig } from '@playwright/test';

/**
 * R-02.2: Angular HTTP redirect protection.
 *
 * Requires a development build:
 * npm run build -- --configuration development
 *
 * Run:
 * npx playwright test --config=playwright.r02-2.config.ts
 *
 * The suite manages its own isolated HTTP servers.
 * No Angular development server or real Backend is required.
 */
export default defineConfig({
  testDir: './e2e',
  testMatch: 'r02-2-redirect-protection.spec.ts',
  fullyParallel: false,
  workers: 1,
  retries: 0,
  timeout: 60000,
  reporter: 'list',
  use: {
    browserName: 'chromium',
    headless: true,
  },
});
