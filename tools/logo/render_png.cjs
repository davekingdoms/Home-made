// Renders the legacy launcher icons (API 24 and 25) from the SVG masters
// written by tools/logo/logo.py. Needs Node and Playwright with Chromium.
//
//   node tools/logo/render_png.cjs
const { chromium } = require('playwright');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');

const root = join(__dirname, '..', '..');
const sizes = { mdpi: 48, hdpi: 72, xhdpi: 96, xxhdpi: 144, xxxhdpi: 192 };
const targets = [
  ['launcher-prod.svg', 'app/android/app/src/main/res'],
  ['launcher-dev.svg', 'app/android/app/src/dev/res'],
];

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  for (const [file, res] of targets) {
    const svg = readFileSync(join(root, 'tools/logo/out', file), 'utf8');
    for (const [density, size] of Object.entries(sizes)) {
      await page.setViewportSize({ width: size, height: size });
      await page.setContent(
        `<style>html,body{margin:0;background:transparent}svg{display:block;width:${size}px;height:${size}px}</style>${svg}`,
      );
      await page.locator('svg').screenshot({
        path: join(root, res, `mipmap-${density}`, 'ic_launcher.png'),
        omitBackground: true,
      });
    }
  }
  await browser.close();
})();
