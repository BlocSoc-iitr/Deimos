import { expect, test } from '@playwright/test';
import { iPhone, result } from '../../backend/tests/result.js';

const onThree = (phone, seconds, changes) =>
  seconds.map((one, i) => result(one, changes, { ...phone, deviceId: `${phone.device}-${i}` }));
const pixel = { device: 'Pixel 8' };

// 25 results on three pages: 60 s in the 15 for SHA256, 90 s in the 10 for MiMC256.
const oldestFirst = [
  ...onThree(pixel, [4, 6, 11]),
  ...onThree(pixel, [2, 3, 7], { inputSize: 32 }),
  ...onThree(pixel, [1, 1, 4], { language: 'barretenberg' }),
  ...onThree(iPhone, [1, 1, 1], { inputSize: 32 }),
  ...onThree(iPhone, [2, 7, 9]),
  ...Array.from({ length: 10 }, (_, i) => result(9, { circuit: 'mimc256', framework: 'Other', inputSize: i + 1 })),
].map((one, i) => ({ ...one, timestamp: `2026-12-01T10:00:${10 + i}.000Z` }));

test.beforeAll(async ({ request }) => {
  const reply = await request.post('/api/benchmark-results', { data: { results: oldestFirst } });
  expect(await reply.json()).toMatchObject({ success: true, rejected: 0 });
});

const expectNumber = (page, label, number) =>
  expect(page.getByText(label).locator(':scope + *')).toHaveText(number);
const pick = (page, name) => page.getByRole('button', { name, exact: true }).click();

test('every page shows its own results and the averages of all of them', async ({ page }) => {
  await page.goto('/benchmarks');
  for (const [number, seconds] of [
    ['1', Array(10).fill('9.00')],
    ['2', ['9.00', '7.00', '2.00', '1.00', '1.00', '1.00', '4.00', '1.00', '1.00', '7.00']],
    ['3', ['3.00', '2.00', '11.00', '6.00', '4.00']],
  ]) {
    await pick(page, number);
    await expect(page.getByRole('row').filter({ has: page.getByRole('cell') })).toContainText(seconds);
    await expectNumber(page, /^total/i, '25');
    await expectNumber(page, /^av.*proving/i, '6.00s'); // 150 s / 25
    await expectNumber(page, /^av.*verif/i, '0.60s');
    await expectNumber(page, /^av.*memory/i, '30.0%');
  }
});

test('a filter leaves only what matches, also when it is chosen on the last page', async ({ page }) => {
  await page.goto('/benchmarks');
  const choose = (option, value = option) => page.getByRole('combobox')
    .filter({ has: page.getByRole('option', { name: option, exact: true }) }).selectOption(value);
  for (const [option, count, mean] of [
    ['sha256', '15', '4.00s'], // 60 s / 15
    ['Other', '10', '9.00s'], // 90 s / 10
    ['barretenberg', '3', '2.00s'], // 6 s / 3
    ['iOS', '6', '3.50s'], // 21 s / 6
  ]) {
    await pick(page, '3');
    await choose(option);
    await expectNumber(page, /^total/i, count);
    await expectNumber(page, /^av.*proving/i, mean);
    await choose(option, 'all');
    await expectNumber(page, /^total/i, '25');
  }
  await choose('sha256');
  await expectNumber(page, /^total/i, '15');
  await choose('Android');
  await expectNumber(page, /^total/i, '9');
  await expectNumber(page, /^av.*proving/i, '4.33s'); // 39 s / 9
});

test.describe('for the chosen phone, input size and proof system', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/charts');
    await page.getByRole('tab', { name: 'sha256' }).click();
  });

  test('the bars show the middle one of three phones', async ({ page }) => {
    const bars = page.getByRole('application').filter({ hasText: 'circom' });
    await pick(page, 'Pixel 8 (Android)');
    await pick(page, '64 bytes');
    await expect(bars).toHaveText([
      ['1.00s', '6.00s'], ['100ms', '600ms'], ['256.0 MB', '1.50 GB'], ['4.00s', '24.00s'], ['1 KB', '6 KB'], ['4.0 MB', '24.0 MB'],
    ].map(([barretenberg, circom]) => `barretenbergcircom${barretenberg}${circom}`));
    await pick(page, '32 bytes');
    await expect(bars.first()).toHaveText('circom3.00s');
    await pick(page, 'iPhone 15 Pro (iOS)');
    await expect(bars.first()).toHaveText('circom1.00s');
  });

  test('the lines show it at every input size', async ({ page }) => {
    await pick(page, 'circom');
    const lines = page.getByRole('application').filter({ hasText: 'bytes' }).first();
    await lines.focus();
    await expect(lines.locator('..')).toContainText('32 bytesPixel 8 (Android)3.00siPhone 15 Pro (iOS)1.00s');
    await page.keyboard.press('ArrowRight');
    await expect(lines.locator('..')).toContainText('64 bytesiPhone 15 Pro (iOS)7.00sPixel 8 (Android)6.00s');
  });
});
