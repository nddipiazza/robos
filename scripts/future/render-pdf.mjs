#!/usr/bin/env node
// Print an HTML file to PDF with Chrome or Chromium. SVG figures are put into the page, so that they use its fonts.
//   node scripts/future/render-pdf.mjs <in.html> <out.pdf> "<footer text>"
import { createRequire } from 'node:module';
import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
const require = createRequire('/opt/node22/lib/node_modules/');
const load = () => { try { return require('playwright'); } catch { return require('playwright-core'); } };
const { chromium } = load();

const [, , input, output, footer = ''] = process.argv;
const chrome = process.env.CHROME_BIN || '/opt/pw-browsers/chromium-1194/chrome-linux/chrome';
const browser = await chromium.launch({ ...(existsSync(chrome) ? { executablePath: chrome } : { channel: 'chrome' }), args: ['--no-sandbox'] });
const page = await browser.newPage();
await page.goto(pathToFileURL(resolve(input)).href, { waitUntil: 'networkidle' });
for (const img of await page.$$('img[src$=".svg"]')) {
  const svg = readFileSync(new URL(await img.evaluate((e) => e.src)), 'utf8');
  await img.evaluate((e, svg) => { e.outerHTML = svg; }, svg);
}
await page.evaluate(() => Promise.all([...document.fonts].map((f) => f.load())));
const broken = await page.evaluate(() => [...document.images].filter((i) => !i.naturalWidth).map((i) => i.src));
if (broken.length) throw new Error(`Images that did not load: ${broken.join(', ')}`);
const style = "font-family: Inter, 'Liberation Sans', Arial, sans-serif; font-size: 7.5pt; color: #6b7280; width: 100%; padding: 0 0.8in;";
await page.pdf({
  path: output,
  preferCSSPageSize: true,
  printBackground: true,
  displayHeaderFooter: true,
  headerTemplate: '<span></span>',
  footerTemplate: `<div style="${style} display:flex; justify-content:space-between;"><span>${footer}</span><span><span class="pageNumber"></span> / <span class="totalPages"></span></span></div>`,
  tagged: true,
  outline: true,
});
await browser.close();
console.log('wrote', output);
