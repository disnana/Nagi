import AxeBuilder from '@axe-core/playwright';
import { expect, test } from '@playwright/test';

const basePath = process.env.PAGES_BASE_PATH ?? '';
const sitePath = (path: string) => `${basePath}${path}`;

test('Japanese and English pages remain separate and navigable', async ({ page }) => {
  await page.goto(sitePath('/docs/writing/'));
  await expect(page.locator('html')).toHaveAttribute('lang', 'ja');
  await expect(page.getByRole('heading', { level: 1 })).toContainText('Nagi');
  await expect(page.getByRole('button', { name: '検索を開く' })).toBeVisible();

  await page.goto(sitePath('/en/docs/writing/'));
  await expect(page.locator('html')).toHaveAttribute('lang', 'en');
  await expect(page.getByRole('heading', { level: 1 })).toContainText('Nagi');
  await expect(page.getByRole('button', { name: 'Open Search' })).toBeVisible();
});

test('installation guide is discoverable and the old route points to it', async ({ page }) => {
  await page.goto(sitePath('/'));
  await page.getByRole('link', { name: 'Nagiをインストール', exact: true }).click();
  await expect(page).toHaveURL(/\/docs\/install\/$/);
  await expect(page.getByRole('heading', { level: 1, name: 'Nagiをインストール' })).toBeVisible();
  await expect(page.locator('pre').filter({ hasText: 'scripts/install.ps1' }).first()).toBeVisible();
  await expect(page.locator('pre').filter({ hasText: 'scripts/install.sh' }).first()).toBeVisible();

  await page.goto(sitePath('/docs/getting-started/'));
  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute(
    'href',
    'https://nagi.disnana.com/docs/install/',
  );
  await page.getByRole('link', { name: '新しいページを開く' }).click();
  await expect(page).toHaveURL(/\/docs\/install\/$/);

  await page.goto(sitePath('/en/docs/getting-started/'));
  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute(
    'href',
    'https://nagi.disnana.com/en/docs/install/',
  );
  await page.getByRole('link', { name: 'Open the new page' }).click();
  await expect(page).toHaveURL(/\/en\/docs\/install\/$/);
  await expect(page.getByRole('heading', { level: 1, name: 'Install Nagi' })).toBeVisible();
});

test('command guide documents runnable map output without claiming package install', async ({ page }) => {
  await page.goto(sitePath('/docs/commands/'));
  await expect(page.getByRole('heading', { level: 1, name: 'nagicコマンド' })).toBeVisible();
  await expect(page.locator('pre').filter({ hasText: 'nagic map calls map_example.nagi' }).first()).toBeVisible();
  await expect(page.getByText('No matching definitions', { exact: false })).toBeVisible();
  await expect(page.getByText('map uses --output FILE', { exact: false })).toBeVisible();
  const japaneseInstallStatus = page.locator('p').filter({ hasText: 'nagic install <package>' });
  await expect(japaneseInstallStatus).toContainText('0.3.0にはありません');

  await page.goto(sitePath('/en/docs/commands/'));
  await expect(page.getByRole('heading', { level: 1, name: 'nagic commands' })).toBeVisible();
  await expect(page.locator('pre').filter({ hasText: 'nagic map calls map_example.nagi' }).first()).toBeVisible();
  await expect(page.getByText('No matching definitions', { exact: false })).toBeVisible();
  const englishInstallStatus = page.locator('p').filter({ hasText: 'nagic install <package>' });
  await expect(englishInstallStatus).toContainText('does not provide');
});

test('language switch preserves the equivalent docs route', async ({ page }) => {
  await page.goto(sitePath('/docs/writing/#keep-me'));
  const japaneseSwitch = page.getByRole('button', { name: '表示言語を選択: 日本語' }).first();
  await japaneseSwitch.focus();
  await expect(japaneseSwitch).toBeFocused();
  await page.keyboard.press('Enter');
  const englishOption = page.getByRole('button', { name: 'English', exact: true });
  await englishOption.focus();
  await page.keyboard.press('Enter');
  await expect(page).toHaveURL(/\/en\/docs\/writing\/#keep-me$/);
  await expect(page.locator('html')).toHaveAttribute('lang', 'en');
  await page.getByRole('button', { name: 'Choose a language: English' }).first().click();
  await page.getByRole('button', { name: '日本語', exact: true }).click();
  await expect(page).toHaveURL(/\/docs\/writing\/#keep-me$/);
  await expect(page.locator('html')).toHaveAttribute('lang', 'ja');
});

test('mobile language and theme controls share the utility row', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto(sitePath('/docs/writing/'));
  await page.getByRole('button', { name: 'サイドバーを開く' }).click();
  const language = page.getByRole('button', { name: '表示言語を選択: 日本語' });
  const theme = page.getByRole('button', { name: '外観を切り替える' });
  await expect(language).toBeVisible();
  await expect(theme).toBeVisible();
  const [languageBox, themeBox] = await Promise.all([language.boundingBox(), theme.boundingBox()]);
  expect(languageBox).not.toBeNull();
  expect(themeBox).not.toBeNull();
  expect(Math.abs(languageBox!.y - themeBox!.y)).toBeLessThanOrEqual(8);
});

test('static search is lazy, keyboard accessible, and locale scoped', async ({ page }) => {
  const searchRequests: string[] = [];
  page.on('request', (request) => {
    if (request.url().includes('/api/search/')) searchRequests.push(request.url());
  });
  await page.goto(sitePath('/docs/writing/'));
  expect(searchRequests).toEqual([]);
  await page.keyboard.press(process.platform === 'darwin' ? 'Meta+KeyK' : 'Control+KeyK');
  const input = page.getByRole('combobox', { name: 'ドキュメントを検索' });
  await expect(input).toBeFocused();
  // Opening the dialog must not eagerly download the index. It is fetched only
  // after the reader starts a search, so it stays off the initial page path.
  expect(searchRequests).toEqual([]);
  await input.fill('書き始める');
  await expect.poll(() => searchRequests.length).toBeGreaterThan(0);
  expect(searchRequests.every((url) => url.endsWith('/api/search/ja'))).toBe(true);
  const result = page.getByRole('option', { name: /Nagiを書き始める/ });
  await expect(result).toBeVisible();
  await result.click();
  await expect(page).toHaveURL(/\/docs\/writing\/$/);
});

for (const width of [360, 390]) {
  test(`code blocks copy and stay inside a ${width}px viewport`, async ({ page }) => {
    await page.setViewportSize({ width, height: 800 });
    await page.goto(sitePath('/docs/writing/'));
    const copy = page.getByRole('button', { name: 'コードをコピー' }).first();
    await expect(copy).toBeVisible();
    await copy.click();
    await expect.poll(() => page.evaluate(() => navigator.clipboard.readText())).toContain('def main() -> Result[unit, Error]:');
    const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    expect(overflow).toBeLessThanOrEqual(1);
  });
}

test('theme control applies dark mode without accessibility regressions', async ({ page }) => {
  await page.goto(sitePath('/docs/writing/'));
  await page.getByRole('button', { name: '外観を切り替える' }).click();
  await expect(page.locator('html')).toHaveClass(/dark/);
  const result = await new AxeBuilder({ page }).analyze();
  expect(result.violations.filter((item) => item.impact === 'serious' || item.impact === 'critical')).toEqual([]);
});

for (const route of ['/docs/writing/', '/en/docs/writing/']) {
  test(`${route} has no serious accessibility violations`, async ({ page }) => {
    await page.goto(sitePath(route));
    const result = await new AxeBuilder({ page }).analyze();
    expect(result.violations.filter((item) => item.impact === 'serious' || item.impact === 'critical')).toEqual([]);
  });
}

test('legacy aliases are physical pages with canonical locale routes', async ({ page }) => {
  await page.goto(sitePath('/docs/use-cases/'));
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('このページは移動しました');
  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute(
    'href',
    'https://nagi.disnana.com/docs/writing/',
  );
  await page.getByRole('link', { name: '新しいページを開く' }).click();
  await expect(page).toHaveURL(/\/docs\/writing\/$/);
});

test('historical versioned changelog permalink keeps locale alternates', async ({ page }) => {
  await page.goto(sitePath('/docs/changelog/nagi-0-2-3/'));
  await expect(page.getByRole('heading', { name: 'Nagi 0.2.3', exact: true })).toBeVisible();
  await expect(page.locator('link[hreflang="en"]')).toHaveAttribute(
    'href',
    'https://nagi.disnana.com/en/docs/changelog/nagi-0-2-3/',
  );
});

test('Nagi 0.3.0 is listed and linked in both public changelogs', async ({ page }) => {
  for (const prefix of ['', '/en']) {
    await page.goto(sitePath(`${prefix}/docs/changelog/`));
    const expectedPath = sitePath(`${prefix}/docs/changelog/nagi-0-3-0`);
    const releaseLink = page.getByRole('heading', { level: 2 })
      .locator('a[href="./nagi-0-3-0"]', { hasText: 'Nagi 0.3.0' });
    await expect(releaseLink).toBeVisible();
    await releaseLink.click();
    await expect(page).toHaveURL((url) => url.pathname.replace(/\/$/, '') === expectedPath);
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Nagi 0.3.0');
    await expect(page.getByRole('link', { name: /Downloads and checksums|配布物とチェックサム/ }))
      .toHaveAttribute('href', 'https://github.com/disnana/Nagi/releases/tag/nagi-v0.3.0');
  }
});
