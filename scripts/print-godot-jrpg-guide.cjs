#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');

const guideRoute = '/games/quest-warrior-dragon/development-guide/';
const siteOrigin = new URL(process.argv[2] || 'http://127.0.0.1:4000');
const output = path.resolve(__dirname, '../site' + guideRoute, 'godot-4-jrpg-development-guide.pdf');

async function main() {
  const browser = await chromium.launch({ executablePath: process.env.CHROME_BIN });
  try {
    const page = await browser.newPage();
    const response = await page.goto(new URL(guideRoute, siteOrigin).href, { waitUntil: 'load' });
    assert.ok(response?.ok(), 'Serve the built rowbose.com site before printing the guide');
    assert.equal(await page.locator('[data-lesson]').count(), Number(await page.locator('#jrpg-meter').getAttribute('max')));
    assert.ok(await page.locator('#capstone').count(), 'The built guide must include the capstone');

    await page.evaluate(async () => {
      for (const element of document.querySelectorAll('.jrpg details')) element.open = true;
      for (const link of document.querySelectorAll('.jrpg a[href^="/"]')) {
        link.href = new URL(link.getAttribute('href'), 'https://rowbose.com').href;
      }
      for (const image of document.images) image.loading = 'eager';
      await Promise.all([...document.querySelectorAll('.jrpg img')].map(image => image.decode()));
      await document.fonts.ready;
    });
    await page.pdf({
      path: output,
      preferCSSPageSize: true,
      printBackground: true,
      displayHeaderFooter: true,
      headerTemplate: '<span></span>',
      footerTemplate: '<div style="width:100%;padding:0 .68in;display:flex;justify-content:space-between;font:8px Arial;color:#455548"><span>RobOS eLearning · Quest: Warrior Dragon</span><span><span class="pageNumber"></span> / <span class="totalPages"></span></span></div>',
      tagged: true,
      outline: true,
    });
  } finally {
    await browser.close();
  }
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
