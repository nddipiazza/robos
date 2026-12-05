#!/usr/bin/env node
/**
 * Build the one-page student project brief PDF from its single source page:
 *   site/students/index.html -> site/students/robos-student-project-brief.pdf (US Letter, 1 page)
 *
 * Zero npm dependencies: renders the page's Liquid-free subset through the default layout and
 * prints it with Google Chrome. Fails if the result is not exactly one page.
 * Usage: node scripts/build-student-brief.mjs
 */
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SITE = path.join(ROOT, 'site');
const OUT = path.join(SITE, 'students/robos-student-project-brief.pdf');
const TITLE = 'RobOS Student Project Brief';

const page = fs.readFileSync(path.join(SITE, 'students/index.html'), 'utf8');
const fm = page.match(/^---\r?\n([\s\S]*?)\r?\n---\r?\n([\s\S]*)$/);
if (!fm) throw new Error('students/index.html has no front matter');
const meta = {};
for (const line of fm[1].split(/\r?\n/)) {
  const m = line.match(/^([a-zA-Z0-9_]+):\s*(.+)$/);
  if (m) meta[m[1]] = m[2].trim().replace(/^["']|["']$/g, '');
}

const resolveUrls = (html) => html.replace(/(href|src)="(\/[^"]*)"/g, (_match, attribute, url) => {
  const target = url.startsWith('/assets/')
    ? pathToFileURL(path.join(SITE, url.slice(1)))
    : new URL(url, 'https://rowbose.com');
  return `${attribute}="${target.href}"`;
});
const clean = (s) =>
  s
    .replace(/\{\{\s*'([^']+)'\s*\|\s*relative_url\s*\}\}/g, '$1')
    .replace(/\{\{\s*site\.data\.release\.version\s*\}\}/g, '');

let html = fs
  .readFileSync(path.join(SITE, '_layouts/default.html'), 'utf8')
  .replace(/\{%\s*include\s+seo\.html\s*%\}/g, `<title>${TITLE}</title>`)
  .replace(/\{%-?\s*if\s+page\.extra_css\s*%\}[\s\S]*?\{%-?\s*endif\s*-?%\}/g, `<link rel="stylesheet" href="${meta.extra_css}">`)
  .replace(/\{\{\s*page\.body_class\s*\}\}/g, meta.body_class || '')
  .replace(/\{\{\s*content\s*\}\}/g, clean(fm[2]));
html = resolveUrls(clean(html));

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'student-brief-'));
const file = path.join(tmp, 'brief.html');
fs.writeFileSync(file, html);

const chrome = process.env.CHROME || ['google-chrome', 'chromium', 'chromium-browser'].find((c) => {
  try { execFileSync('which', [c], { stdio: 'ignore' }); return true; } catch { return false; }
});
if (!chrome) throw new Error('Google Chrome or Chromium is required (or set CHROME=/path/to/chrome)');

execFileSync(chrome, ['--headless=new', '--no-sandbox', '--disable-gpu', '--allow-file-access-from-files',
  '--no-pdf-header-footer', `--print-to-pdf=${OUT}`, pathToFileURL(file).href], { stdio: 'ignore' });
fs.rmSync(tmp, { recursive: true, force: true });

const pages = (fs.readFileSync(OUT).toString('latin1').match(/\/Type\s*\/Page[^s]/g) || []).length;
if (pages !== 1) throw new Error(`Expected a 1-page PDF, got ${pages}`);
console.log(`Wrote ${path.relative(ROOT, OUT)} (1 page)`);
