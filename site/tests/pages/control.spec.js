// "Show only what matters": recording an area, saving a frame, and cropping one, beside a picture of the area overlay.
import { expect, test } from './support.js';

const FACTS = [
  ['Record an area', 'Choose Area in Settings, double-tap your key, and drag the part of the screen you want. Nothing outside it is saved.'],
  ['Save a frame', 'Your key + Space keeps the frame on screen, for a moment Annotake wouldn’t keep by itself, like a tooltip.'],
  ['Crop a frame', 'Click the card, open a frame full screen, and drag across it to crop. One crop can go on every frame.'],
];

test('the block says what each of the three does, exactly', async ({ page }) => {
  await page.goto('/');
  const control = page.locator('section.control');
  await expect(control.locator('h2')).toHaveText('Show only what matters.');
  await expect(control.locator('h2 span')).toHaveText('what matters.');
  const facts = control.locator('.fact');
  await expect(facts).toHaveCount(3);
  for (const [i, [label, text]] of FACTS.entries()) {
    await expect(facts.nth(i).locator('dt')).toHaveText(label);
    await expect(facts.nth(i).locator('dd')).toHaveText(text);
  }
});

test('it sits between How it works and the privacy block', async ({ page }) => {
  await page.goto('/');
  const order = await page.locator('main > section').evaluateAll(sections => sections.map(section => section.classList[0]));
  expect(order).toEqual(['hero', 'gate-wrap', 'how', 'control', 'privacy', 'final']);
});

test('with JavaScript, the picture is the area overlay as the app draws it', async ({ page }) => {
  await page.goto('/');
  const shot = page.locator('section.control .shot');
  await expect(shot.locator('.menubar')).toHaveCount(1);
  await expect(shot.locator('.win .acme')).toHaveCount(1);
  await expect(shot.locator('.area')).toHaveCount(1);
  // The label is the size of the frames, and the hint is the app's, word for word.
  await expect(shot.locator('.area-label')).toHaveText('1200 × 722');
  await expect(shot.locator('.hint')).toHaveText('Drag the area to record · Esc cancels');
  await expect(shot.locator('.crosshair')).toHaveCount(1);
  // The picture is for the eye: a screen reader gets the text beside it.
  await expect(page.locator('section.control .shot-wrap')).toHaveAttribute('aria-hidden', 'true');

  // The area lies inside the picture, the label under its left corner, and the pointer at its far corner.
  const box = async selector => shot.locator(selector).boundingBox();
  const [frame, area, label, hint, pointer] = [await shot.boundingBox(), await box('.area'), await box('.area-label'),
    await box('.hint'), await box('.crosshair')];
  expect(area.x).toBeGreaterThan(frame.x);
  expect(area.y).toBeGreaterThan(frame.y);
  expect(area.x + area.width).toBeLessThan(frame.x + frame.width);
  expect(area.y + area.height).toBeLessThan(frame.y + frame.height);
  expect(label.y).toBeGreaterThanOrEqual(area.y + area.height);
  expect(Math.abs(label.x - area.x)).toBeLessThan(2);
  expect(hint.y).toBeGreaterThanOrEqual(label.y + label.height);
  expect(hint.y + hint.height).toBeLessThan(frame.y + frame.height);
  expect(Math.abs((hint.x + hint.width / 2) - (frame.x + frame.width / 2))).toBeLessThan(2);
  expect(Math.abs((pointer.x + pointer.width / 2) - (area.x + area.width))).toBeLessThan(2);
  expect(Math.abs((pointer.y + pointer.height / 2) - (area.y + area.height))).toBeLessThan(2);
  // 720 × 450 units, as the steps' frames are.
  expect(Math.abs(frame.width / frame.height - 720 / 450)).toBeLessThan(0.01);
});

test('the area holds the part of Acme that matters, and the rest of the picture is dimmed', async ({ page }) => {
  await page.goto('/');
  const shot = page.locator('section.control .shot');
  const area = await shot.locator('.area').boundingBox();
  const main = await shot.locator('.acme .main').boundingBox();
  expect(area.x).toBeLessThanOrEqual(main.x);
  expect(area.y).toBeLessThanOrEqual(main.y);
  expect(area.x + area.width).toBeGreaterThanOrEqual(main.x + main.width);
  expect(area.y + area.height).toBeGreaterThanOrEqual(main.y + main.height);
  // The dim is the area's own shadow, 45% black as in the app, cut off at the picture's edge.
  const style = await shot.locator('.area').evaluate(node => getComputedStyle(node).boxShadow);
  expect(style).toMatch(/rgba\(0, 0, 0, 0\.45\)/);
  expect(await shot.evaluate(node => getComputedStyle(node).overflow)).toBe('hidden');
});

test('without JavaScript, the picture stays a plain desktop and the text is all there', async ({ openPage }) => {
  const page = await openPage({ javaScriptEnabled: false });
  await page.goto('/');
  await expect(page.locator('section.control .shot')).toHaveCount(1);
  await expect(page.locator('section.control .shot > *')).toHaveCount(0);
  await expect(page.locator('section.control .fact')).toHaveCount(3);
  await expect(page.locator('section.control h2')).toHaveText('Show only what matters.');
});

for (const [width, side] of [[320, 'above'], [1440, 'right of']]) {
  test(`at ${width} px, the text sits ${side} the picture`, async ({ page }) => {
    await page.setViewportSize({ width, height: 900 });
    await page.goto('/');
    const text = await page.locator('section.control .control-text').boundingBox();
    const shot = await page.locator('section.control .shot').boundingBox();
    if (side === 'above') {
      // On a phone the words come first, as in the privacy block.
      expect(text.y + text.height).toBeLessThanOrEqual(shot.y);
    } else {
      expect(shot.x + shot.width).toBeLessThanOrEqual(text.x);
      expect(Math.abs((text.y + text.height / 2) - (shot.y + shot.height / 2))).toBeLessThan(shot.height);
    }
    expect(shot.width).toBeGreaterThan(width === 320 ? 260 : 400);
    expect(await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)).toBeLessThanOrEqual(0);
  });
}

test('the picture never changes after load: it is a still', async ({ page }) => {
  await page.goto('/');
  await expect(page.locator('section.control .shot .area')).toHaveCount(1);
  const before = await page.locator('section.control .shot').innerHTML();
  await page.waitForTimeout(1500);
  expect(await page.locator('section.control .shot').innerHTML()).toBe(before);
});
