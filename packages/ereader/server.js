#!/usr/bin/env node
'use strict';

/**
 * RobOS eReader Server & Local Stream/Calibre/OPDS Engine (:19236)
 *
 * Serves:
 *   1. Full Plex-like RobOS eReader Web UI (`GET /`, `/bundle.js`, `/style.css`)
 *   2. HTTP 206 Byte-Range streaming for PDFs, EPUBs, AZW3/MOBI & M4B Audiobooks (`/stream/:id`)
 *   3. Cached cover art extraction across EPUB, PDF (`pdftoppm`), AZW3/MOBI, CBZ, M4B + stylized book-cover SVG fallback (`/api/art/:id.jpg`)
 *   4. Chapter/TOC/Search/Progress/Shelves/Calibre Conversion REST API (`/api/*`)
 *   5. Calibre Content Server JSON API (`/calibre/ajax/*`, `/ajax/*`) & OPDS 1.2 Catalog (`/opds*`)
 */

const http = require('node:http');
const https = require('node:https');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { BookLibrary } = require('./lib/book-library');
const formats = require('./lib/ebook-formats');
const calibreSdk = require('./lib/calibre-sdk');
const { generateAiReadingList } = require('./lib/ai-librarian');

let smartSpeakerVolLib = null;
for (const p of [
  path.resolve(__dirname, '..', 'robos-lib', 'smart-speaker-volume'),
  '/usr/local/share/robos/robos-lib/smart-speaker-volume',
]) {
  try {
    smartSpeakerVolLib = require(p);
    break;
  } catch {}
}

const DEFAULT_EREADER_PORT = 19236;

function detectLanIp() {
  const ifaces = os.networkInterfaces();
  for (const list of Object.values(ifaces)) {
    for (const i of list || []) {
      if (!i.internal && i.family === 'IPv4' && (i.address.startsWith('192.168.') || i.address.startsWith('10.') || i.address.startsWith('100.'))) {
        return i.address;
      }
    }
  }
  return '127.0.0.1';
}

function xmlEsc(s) {
  return String(s || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function generateBookCoverSvg(book) {
  const title = String(book?.title || 'Untitled Book').slice(0, 64);
  const author = String(book?.author || book?.artist || 'RobOS eReader').slice(0, 42);
  const fmt = String(book?.bookFormat || 'BOOK').toUpperCase();
  const series = book?.series ? `${book.series}${book.seriesIndex != null ? ` #${book.seriesIndex}` : ''}` : '';
  const hash = crypto.createHash('md5').update(`${title}:${author}`).digest();
  const palettes = [
    ['#2c1e14', '#4a2f1d', '#e8a33d'],
    ['#16242b', '#223b47', '#67e8f9'],
    ['#26192b', '#3e2647', '#f0abfc'],
    ['#1b291e', '#2b4430', '#86efac'],
    ['#2e1a1a', '#4d2929', '#fca5a5'],
    ['#1f2433', '#313a54', '#93c5fd'],
  ];
  const [c1, c2, accent] = palettes[hash[0] % palettes.length];

  // Wrap title into up to 4 lines of ~18 chars
  const words = title.split(/\s+/);
  const lines = [];
  let cur = '';
  for (const w of words) {
    if ((cur + ' ' + w).trim().length > 18 && cur) {
      lines.push(cur);
      cur = w;
      if (lines.length >= 3) break;
    } else {
      cur = (cur + ' ' + w).trim();
    }
  }
  if (cur && lines.length < 4) lines.push(cur);

  const titleTspans = lines.map((ln, idx) =>
    `<tspan x="160" dy="${idx === 0 ? 0 : 28}">${xmlEsc(ln)}</tspan>`
  ).join('');

  return `<svg xmlns="http://www.w3.org/2000/svg" width="320" height="480" viewBox="0 0 320 480">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="${c1}"/>
      <stop offset="100%" stop-color="${c2}"/>
    </linearGradient>
  </defs>
  <rect width="320" height="480" rx="10" fill="url(#bg)"/>
  <rect x="14" y="14" width="292" height="452" rx="6" fill="none" stroke="${accent}" stroke-opacity="0.35" stroke-width="1.5"/>
  <rect x="0" y="0" width="16" height="480" fill="#000" fill-opacity="0.28"/>
  <rect x="220" y="28" width="74" height="24" rx="4" fill="${accent}" fill-opacity="0.18" stroke="${accent}" stroke-opacity="0.6"/>
  <text x="257" y="45" text-anchor="middle" fill="${accent}" font-family="system-ui, sans-serif" font-size="11" font-weight="700">${xmlEsc(fmt)}</text>
  ${series ? `<text x="160" y="128" text-anchor="middle" fill="${accent}" font-family="Georgia, serif" font-size="13" font-style="italic">${xmlEsc(series.slice(0, 34))}</text>` : ''}
  <text x="160" y="185" text-anchor="middle" fill="#f6efe2" font-family="Georgia, Palatino, serif" font-size="22" font-weight="700">${titleTspans}</text>
  <line x1="90" y1="340" x2="230" y2="340" stroke="${accent}" stroke-opacity="0.45" stroke-width="1"/>
  <text x="160" y="376" text-anchor="middle" fill="#d8cbb8" font-family="system-ui, sans-serif" font-size="14" font-weight="500">${xmlEsc(author)}</text>
  <text x="160" y="446" text-anchor="middle" fill="#9a8f80" font-family="system-ui, sans-serif" font-size="10" letter-spacing="1.5">ROBOS EREADER</text>
</svg>`;
}

function streamFileWithRanges(req, res, filePath, mimeType = 'application/octet-stream', { downloadName = '' } = {}) {
  if (!filePath || !fs.existsSync(filePath)) {
    res.writeHead(404, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ ok: false, error: 'File not found' }));
    return;
  }
  const stat = fs.statSync(filePath);
  const total = stat.size;
  const headers = {
    'Content-Type': mimeType,
    'Accept-Ranges': 'bytes',
    'Access-Control-Allow-Origin': '*',
    ...(downloadName ? { 'Content-Disposition': `attachment; filename="${downloadName.replace(/"/g, '')}"` } : {}),
  };

  const range = req.headers.range;
  if (range) {
    const m = range.match(/bytes=(\d*)-(\d*)/);
    if (m) {
      const start = m[1] ? parseInt(m[1], 10) : 0;
      const end = m[2] ? Math.min(total - 1, parseInt(m[2], 10)) : total - 1;
      if (start >= 0 && start < total && end >= start) {
        res.writeHead(206, {
          ...headers,
          'Content-Range': `bytes ${start}-${end}/${total}`,
          'Content-Length': end - start + 1,
        });
        if (req.method === 'HEAD') return res.end();
        fs.createReadStream(filePath, { start, end }).pipe(res);
        return;
      }
    }
  }

  res.writeHead(200, { ...headers, 'Content-Length': total });
  if (req.method === 'HEAD') return res.end();
  fs.createReadStream(filePath).pipe(res);
}

function readJsonBody(req, maxBytes = 2 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size > maxBytes) { req.destroy(); reject(new Error('Payload too large')); return; }
      chunks.push(c);
    });
    req.on('end', () => {
      const raw = Buffer.concat(chunks).toString('utf8');
      if (!raw.trim()) return resolve({});
      try { resolve(JSON.parse(raw)); } catch { reject(new Error('Invalid JSON')); }
    });
    req.on('error', reject);
  });
}

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
    'Cache-Control': 'no-store',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, PATCH, DELETE, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-RobOS-Token',
  });
  res.end(body);
}

function proxyHttpArt(artUrl, res) {
  return new Promise((resolve) => {
    const u = new URL(artUrl);
    const mod = u.protocol === 'https:' ? https : http;
    const req = mod.get(artUrl, { timeout: 5000 }, (up) => {
      if (up.statusCode && up.statusCode < 400) {
        res.writeHead(200, {
          'Content-Type': up.headers['content-type'] || 'image/jpeg',
          'Cache-Control': 'public, max-age=86400',
          'Access-Control-Allow-Origin': '*',
        });
        up.pipe(res);
        up.on('end', () => resolve(true));
      } else {
        up.resume();
        resolve(false);
      }
    });
    req.on('timeout', () => { req.destroy(); resolve(false); });
    req.on('error', () => resolve(false));
  });
}

function createEreaderServer(options = {}) {
  const bookLibrary = options.bookLibrary || new BookLibrary(options);
  const host = options.host || process.env.ROBOS_EREADER_HOST || '0.0.0.0';
  const port = Number(options.port ?? process.env.ROBOS_EREADER_PORT ?? DEFAULT_EREADER_PORT);
  const lanIp = detectLanIp();
  const artCacheDir = path.join(bookLibrary.cacheDir, 'art');
  const convertCacheDir = path.join(bookLibrary.cacheDir, 'converted');
  fs.mkdirSync(artCacheDir, { recursive: true });
  fs.mkdirSync(convertCacheDir, { recursive: true });
  const onReloadCallbacks = new Set();

  if (options.onReload) onReloadCallbacks.add(options.onReload);

  async function serveBookCover(res, book) {
    if (!book) {
      res.writeHead(404);
      res.end();
      return;
    }

    const cachedFile = path.join(artCacheDir, `${book.id}.jpg`);
    const cachedPng = path.join(artCacheDir, `${book.id}.png`);
    if (fs.existsSync(cachedFile)) {
      res.writeHead(200, { 'Content-Type': 'image/jpeg', 'Cache-Control': 'public, max-age=86400', 'Access-Control-Allow-Origin': '*' });
      fs.createReadStream(cachedFile).pipe(res);
      return;
    }
    if (fs.existsSync(cachedPng)) {
      res.writeHead(200, { 'Content-Type': 'image/png', 'Cache-Control': 'public, max-age=86400', 'Access-Control-Allow-Origin': '*' });
      fs.createReadStream(cachedPng).pipe(res);
      return;
    }

    // Try local file or remoteFilePath on disk first
    const localCandidate = (book.filePath && fs.existsSync(book.filePath))
      ? book.filePath
      : (book.remoteFilePath && fs.existsSync(book.remoteFilePath) ? book.remoteFilePath : null);
    if (localCandidate) {
      const extracted = formats.extractBookCover(localCandidate, { cacheDir: artCacheDir });
      if (extracted && extracted.buffer) {
        const dest = extracted.mime === 'image/png' ? cachedPng : cachedFile;
        try { fs.writeFileSync(dest, extracted.buffer); } catch {}
        res.writeHead(200, { 'Content-Type': extracted.mime, 'Cache-Control': 'public, max-age=86400', 'Access-Control-Allow-Origin': '*' });
        res.end(extracted.buffer);
        return;
      }
    }

    // Try upstream Media Server / Calibre Server artUrl
    if (book.artUrl && /^https?:\/\//i.test(book.artUrl)) {
      const ok = await proxyHttpArt(book.artUrl, res);
      if (ok) return;
    }

    // Stylized warm theater book cover SVG fallback
    const svg = generateBookCoverSvg(book);
    res.writeHead(200, {
      'Content-Type': 'image/svg+xml; charset=utf-8',
      'Cache-Control': 'public, max-age=3600',
      'Access-Control-Allow-Origin': '*',
    });
    res.end(svg);
  }

  const server = http.createServer(async (req, res) => {
    try {
      if (req.method === 'OPTIONS') {
        res.writeHead(204, {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET, POST, PATCH, DELETE, OPTIONS',
          'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-RobOS-Token',
        });
        res.end();
        return;
      }

      const addr = server.address();
      const actualPort = (addr && typeof addr === 'object' ? addr.port : port) || DEFAULT_EREADER_PORT;
      const fwdProto = String(req.headers['x-forwarded-proto'] || '').split(',')[0].trim();
      const proto = fwdProto || (String(req.headers['cf-visitor'] || '').includes('https') ? 'https' : 'http');
      const mountPrefix = String(req.headers['x-forwarded-prefix'] || '').replace(/\/+$/, '');
      const originUrl = req.headers.host ? `${proto}://${req.headers.host}` : `http://${lanIp}:${actualPort}`;
      const baseUrl = `${originUrl}${mountPrefix}`;
      const url = new URL(req.url || '/', originUrl);
      const pathname = url.pathname;

      // ── Static Web UI Assets (Plex-like Web eReader on RobOS Server!) ──────
      const rendererDir = path.join(__dirname, 'renderer');
      if (req.method === 'GET' && (pathname === '/' || pathname === '/index.html')) {
        let html = fs.readFileSync(path.join(rendererDir, 'index.html'), 'utf8');
        if (mountPrefix) {
          const headInject = `<script>window.__ROBOS_EREADER_BASE__=${JSON.stringify(mountPrefix)};</script>` +
            `<style>.robos-launch-back{position:fixed;bottom:14px;left:50%;transform:translateX(-50%);z-index:9999;background:#26211b;color:#f1e9dc;border:1px solid #e8a33d;border-radius:999px;padding:6px 14px;font:600 12.5px/1.2 system-ui,sans-serif;text-decoration:none;box-shadow:0 6px 20px rgba(0,0,0,.55)}.robos-launch-back:hover{background:#e8a33d;color:#15120f}</style>`;
          const bodyInject = `<a class="robos-launch-back" href="/">← Media Server Launch Page</a>`;
          html = html.replace('</head>', `${headInject}</head>`).replace('</body>', `${bodyInject}</body>`);
        }
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(html);
        return;
      }
      if (req.method === 'GET' && pathname === '/bundle.js') {
        streamFileWithRanges(req, res, path.join(rendererDir, 'bundle.js'), 'application/javascript; charset=utf-8');
        return;
      }
      if (req.method === 'GET' && pathname === '/style.css') {
        streamFileWithRanges(req, res, path.join(rendererDir, 'style.css'), 'text/css; charset=utf-8');
        return;
      }
      if (req.method === 'GET' && pathname === '/icon.svg') {
        streamFileWithRanges(req, res, path.join(__dirname, 'icon.svg'), 'image/svg+xml');
        return;
      }

      // ── Calibre Content Server (`/calibre/ajax/*`, `/ajax/*`) & OPDS 1.2 (`/opds*`) ──
      if (pathname.startsWith('/calibre/') || pathname.startsWith('/ajax/') || pathname.startsWith('/get/') || pathname === '/opds' || pathname.startsWith('/opds/')) {
        const handled = await calibreSdk.handleCalibreAndOpdsRequest(req, res, {
          pathname,
          url,
          baseUrl,
          getBooks: () => bookLibrary.books,
          getBookById: (id) => bookLibrary.getBook(id),
          serveCover: serveBookCover,
          streamFile: streamFileWithRanges,
          convertCacheDir,
        });
        if (handled !== false) return;
      }

      // ── Health & Snapshot REST API ─────────────────────────────────────────
      if (req.method === 'GET' && pathname === '/api/health') {
        return sendJson(res, 200, {
          ok: true,
          service: 'robos-ereader-server',
          bookCount: bookLibrary.books.length,
          calibre: calibreSdk.getCalibreStatus(),
          opdsUrl: `${baseUrl}/opds`,
          calibreAjaxUrl: `${baseUrl}/calibre/ajax/books`,
          uptime: process.uptime(),
        });
      }

      if (req.method === 'GET' && pathname === '/api/state') {
        return sendJson(res, 200, {
          ok: true,
          ...bookLibrary.getSnapshot(),
          serverInfo: {
            baseUrl,
            lanUrl: `http://${lanIp}:${actualPort}`,
            opdsUrl: `http://${lanIp}:${actualPort}/opds`,
            calibreUrl: `http://${lanIp}:${actualPort}/calibre`,
          },
        });
      }

      if (req.method === 'POST' && pathname === '/api/media-service-reload') {
        bookLibrary.reloadFromDisk();
        for (const fn of onReloadCallbacks) { try { fn(); } catch {} }
        return sendJson(res, 200, { ok: true, count: bookLibrary.books.length });
      }

      if (req.method === 'POST' && pathname === '/api/folders') {
        const body = await readJsonBody(req);
        await bookLibrary.addFolder(body.path || body.spec || body.url, { label: body.label || '', kind: body.kind || '' });
        for (const fn of onReloadCallbacks) { try { fn(); } catch {} }
        return sendJson(res, 201, { ok: true, ...bookLibrary.getSnapshot() });
      }

      if (req.method === 'POST' && pathname === '/api/folders/sync') {
        const body = await readJsonBody(req);
        const snap = await bookLibrary.syncFolder(body.folderId || null);
        for (const fn of onReloadCallbacks) { try { fn(); } catch {} }
        return sendJson(res, 200, { ok: true, ...snap });
      }

      if (req.method === 'DELETE' && pathname.startsWith('/api/folders/')) {
        const id = decodeURIComponent(pathname.slice('/api/folders/'.length));
        const removeBooks = url.searchParams.get('removeBooks') !== 'false';
        const snap = bookLibrary.removeFolder(id, removeBooks);
        for (const fn of onReloadCallbacks) { try { fn(); } catch {} }
        return sendJson(res, 200, { ok: true, ...snap });
      }

      // ── Cover Art, Stream & Download ───────────────────────────────────────
      if ((req.method === 'GET' || req.method === 'HEAD') && pathname.startsWith('/api/art/')) {
        const id = decodeURIComponent(pathname.slice('/api/art/'.length)).replace(/\.[a-z0-9]+$/i, '');
        const book = bookLibrary.getBook(id);
        await serveBookCover(res, book);
        return;
      }

      if ((req.method === 'GET' || req.method === 'HEAD') && (pathname.startsWith('/stream/') || pathname.startsWith('/download/'))) {
        const isDownload = pathname.startsWith('/download/');
        const rawSeg = decodeURIComponent(pathname.slice(isDownload ? '/download/'.length : '/stream/'.length));
        const id = rawSeg.replace(/\.[a-z0-9]{1,6}$/i, '');
        const book = bookLibrary.getBook(id);
        if (!book) return sendJson(res, 404, { ok: false, error: 'Book not found' });
        const localFile = await bookLibrary.ensureBookLocalFile(book);

        // If AZW4 Print Replica, unwrap embedded PDF so PDF viewer renders it directly!
        if (book.ext === '.azw4' && !isDownload) {
          const pdfBuf = formats.extractAzw4PdfBuffer(localFile);
          if (pdfBuf) {
            res.writeHead(200, { 'Content-Type': 'application/pdf', 'Content-Length': pdfBuf.length, 'Access-Control-Allow-Origin': '*' });
            res.end(pdfBuf);
            return;
          }
        }

        streamFileWithRanges(req, res, localFile, book.mimeType || formats.MIME_BY_BOOK_EXT[book.ext] || 'application/octet-stream', {
          downloadName: isDownload ? path.basename(localFile) : '',
        });
        return;
      }

      // ── Smart Speakers Volume REST API ─────────────────────────────────────
      if (req.method === 'GET' && pathname === '/api/smart-speakers') {
        if (!smartSpeakerVolLib) return sendJson(res, 200, { ok: true, speakers: [] });
        const scanLan = url.searchParams.get('scan') === '1';
        const speakers = await smartSpeakerVolLib.listSmartSpeakers({
          configDir: bookLibrary.configDir,
          includeTvs: false,
          scanLan,
          probeStatus: true,
        });
        return sendJson(res, 200, { ok: true, speakers });
      }

      if (req.method === 'POST' && pathname === '/api/smart-speakers/volume') {
        if (!smartSpeakerVolLib) return sendJson(res, 501, { ok: false, error: 'Smart speaker volume module unavailable' });
        const body = await readJsonBody(req);
        const result = await smartSpeakerVolLib.setSmartSpeakerVolume({
          ...body,
          configDir: bookLibrary.configDir,
          includeTvs: false,
        });
        return sendJson(res, result.ok ? 200 : 400, result);
      }

      // ── Book Filesystem Deletion ───────────────────────────────────────────
      if (req.method === 'POST' && pathname === '/api/books/delete') {
        const body = await readJsonBody(req);
        const ids = Array.isArray(body?.bookIds) ? body.bookIds : (Array.isArray(body?.ids) ? body.ids : (body?.bookId ? [body.bookId] : []));
        const result = await bookLibrary.deleteBooksFromDisk(ids);
        if (result.deletedIds?.length) {
          for (const fn of onReloadCallbacks) { try { fn(); } catch {} }
        }
        const ok = Boolean(result.ok || result.partialSuccess);
        return sendJson(res, ok ? 200 : 400, {
          ...bookLibrary.getSnapshot(),
          ...result,
          ok,
        });
      }

      if (req.method === 'DELETE' && pathname.startsWith('/api/books/')) {
        const bookId = decodeURIComponent(pathname.slice('/api/books/'.length));
        const result = await bookLibrary.deleteBooksFromDisk([bookId]);
        if (result.deletedIds?.length) {
          for (const fn of onReloadCallbacks) { try { fn(); } catch {} }
        }
        const ok = Boolean(result.ok || result.partialSuccess);
        return sendJson(res, ok ? 200 : 400, {
          ...bookLibrary.getSnapshot(),
          ...result,
          ok,
        });
      }

      // ── Book Reader Endpoints: TOC, Chapter, CBZ Page, Search ──────────────
      if (req.method === 'GET' && pathname.startsWith('/api/books/')) {
        const parts = pathname.slice('/api/books/'.length).split('/').filter(Boolean);
        const bookId = decodeURIComponent(parts[0] || '');
        const action = parts[1] || 'info';
        const book = bookLibrary.getBook(bookId);
        if (!book) return sendJson(res, 404, { ok: false, error: 'Book not found' });

        if (action === 'info') {
          return sendJson(res, 200, { ok: true, book, stats: bookLibrary.stats[book.id] || {} });
        }

        const localFile = await bookLibrary.ensureBookLocalFile(book);

        if (action === 'toc') {
          let toc = formats.readBookToc(localFile);
          // Fallback: if KFX/CBR/DjVu needs Calibre conversion to EPUB to read chapters cleanly
          if ((!toc || (toc.mode === 'chapters' && !toc.chapterCount)) && calibreSdk.getCalibreStatus().binaries.ebookConvert) {
            const conv = await calibreSdk.convertBookFormat({
              inputPath: localFile,
              targetFormat: 'epub',
              outputDir: convertCacheDir,
              title: book.title,
              author: book.author,
            });
            toc = formats.readBookToc(conv.outputPath);
          }
          if (!toc) return sendJson(res, 422, { ok: false, error: `Could not open ${book.bookFormat} structure.` });
          return sendJson(res, 200, {
            ok: true,
            bookId: book.id,
            streamUrl: `${baseUrl}/stream/${encodeURIComponent(book.id)}${book.ext || ''}`,
            ...toc,
          });
        }

        if (action === 'chapter') {
          const chIdx = Number(parts[2] || 0);
          let ch = formats.readBookChapter(localFile, chIdx);
          if (!ch) {
            const stem = path.basename(localFile, path.extname(localFile));
            const convPath = path.join(convertCacheDir, `${stem}.epub`);
            if (fs.existsSync(convPath)) ch = formats.readBookChapter(convPath, chIdx);
          }
          if (!ch) return sendJson(res, 404, { ok: false, error: 'Chapter not found' });
          return sendJson(res, 200, { ok: true, ...ch });
        }

        if (action === 'comic-page') {
          const pgIdx = Number(parts[2] || 0);
          const pg = formats.readCbzPage(localFile, pgIdx);
          if (!pg) return sendJson(res, 404, { ok: false, error: 'Page not found' });
          res.writeHead(200, { 'Content-Type': pg.mime, 'Content-Length': pg.buffer.length, 'Cache-Control': 'public, max-age=3600' });
          res.end(pg.buffer);
          return;
        }

        if (action === 'search') {
          const q = url.searchParams.get('q') || '';
          const hits = formats.searchInsideBook(localFile, q);
          return sendJson(res, 200, { ok: true, hits });
        }
      }

      // ── Progress, Bookmarks, Highlights & Shelves ──────────────────────────
      if (req.method === 'POST' && pathname === '/api/progress') {
        const body = await readJsonBody(req);
        const stat = bookLibrary.updateProgress(body.bookId, body);
        return sendJson(res, 200, { ok: true, stat });
      }

      if (req.method === 'POST' && pathname === '/api/loved') {
        const body = await readJsonBody(req);
        const changed = bookLibrary.setLoved(body.bookIds || body.bookId, body.loved !== false);
        return sendJson(res, 200, { ok: true, changed });
      }

      if (req.method === 'POST' && pathname === '/api/finished') {
        const body = await readJsonBody(req);
        const changed = bookLibrary.setBookFinished(body.bookIds || body.bookId, body.finished !== false);
        return sendJson(res, 200, { ok: true, changed });
      }

      if (req.method === 'POST' && pathname === '/api/bookmarks') {
        const body = await readJsonBody(req);
        const stat = bookLibrary.addBookmark(body.bookId, body);
        return sendJson(res, 200, { ok: true, stat });
      }

      if (req.method === 'DELETE' && pathname.startsWith('/api/bookmarks/')) {
        const [, bookId, bmId] = pathname.slice('/api/bookmarks/'.length).split('/');
        const stat = bookLibrary.removeBookmark(decodeURIComponent(bookId), decodeURIComponent(bmId));
        return sendJson(res, 200, { ok: true, stat });
      }

      if (req.method === 'POST' && pathname === '/api/highlights') {
        const body = await readJsonBody(req);
        const stat = bookLibrary.addHighlight(body.bookId, body);
        return sendJson(res, 200, { ok: true, stat });
      }

      if (req.method === 'DELETE' && pathname.startsWith('/api/highlights/')) {
        const [, bookId, hlId] = pathname.slice('/api/highlights/'.length).split('/');
        const stat = bookLibrary.removeHighlight(decodeURIComponent(bookId), decodeURIComponent(hlId));
        return sendJson(res, 200, { ok: true, stat });
      }

      if (req.method === 'POST' && pathname === '/api/shelves') {
        const body = await readJsonBody(req);
        const shelf = bookLibrary.createShelf(body);
        return sendJson(res, 201, { ok: true, shelf, shelves: bookLibrary.listShelves() });
      }

      if (req.method === 'PATCH' && pathname.startsWith('/api/shelves/')) {
        const id = decodeURIComponent(pathname.slice('/api/shelves/'.length));
        const body = await readJsonBody(req);
        const shelf = bookLibrary.updateShelf(id, body);
        return sendJson(res, 200, { ok: true, shelf, shelves: bookLibrary.listShelves() });
      }

      if (req.method === 'DELETE' && pathname.startsWith('/api/shelves/')) {
        const id = decodeURIComponent(pathname.slice('/api/shelves/'.length));
        const shelves = bookLibrary.deleteShelf(id);
        return sendJson(res, 200, { ok: true, shelves });
      }

      // ── Calibre Format Conversion & Metadata Endpoints ─────────────────────
      if (req.method === 'GET' && pathname === '/api/calibre/status') {
        return sendJson(res, 200, { ok: true, status: calibreSdk.getCalibreStatus({ force: true }) });
      }

      if (req.method === 'POST' && pathname === '/api/calibre/convert') {
        const body = await readJsonBody(req);
        const book = bookLibrary.getBook(body.bookId);
        if (!book) return sendJson(res, 404, { ok: false, error: 'Book not found' });
        const localFile = await bookLibrary.ensureBookLocalFile(book);
        const outDir = body.saveBesideSource && fs.existsSync(path.dirname(localFile))
          ? path.dirname(localFile)
          : convertCacheDir;
        const result = await calibreSdk.convertBookFormat({
          inputPath: localFile,
          targetFormat: body.targetFormat || 'epub',
          outputDir: outDir,
          title: book.title,
          author: book.author,
        });
        if (body.addToLibrary !== false && result.outputPath) {
          bookLibrary.addLocalFiles([result.outputPath]);
        }
        return sendJson(res, 200, { ok: true, ...result, snapshot: bookLibrary.getSnapshot() });
      }

      if (req.method === 'POST' && pathname === '/api/calibre/openlibrary') {
        const body = await readJsonBody(req);
        const results = await calibreSdk.fetchOpenLibraryMetadata(body);
        return sendJson(res, 200, { ok: true, results });
      }

      if (req.method === 'POST' && pathname === '/api/ai/reading-list') {
        const body = await readJsonBody(req);
        const curated = await generateAiReadingList({
          prompt: body.prompt,
          books: bookLibrary.books,
          agentOptions: body.agentOptions || {},
        });
        const shelf = bookLibrary.createShelf({
          name: curated.name,
          description: curated.description,
          bookIds: curated.bookIds,
        });
        return sendJson(res, 200, { ok: true, curated, shelf, shelves: bookLibrary.listShelves() });
      }

      return sendJson(res, 404, { ok: false, error: `Unknown endpoint: ${pathname}` });
    } catch (err) {
      if (!res.headersSent) {
        sendJson(res, 500, { ok: false, error: err.message || 'Server error' });
      } else {
        try { res.end(); } catch {}
      }
    }
  });

  async function start() {
    await new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(port, host, () => {
        server.removeListener('error', reject);
        resolve();
      });
    });

    const addr = server.address();
    const actualPort = (addr && typeof addr === 'object' ? addr.port : port) || DEFAULT_EREADER_PORT;

    // Register runtime tracking for RobOS Services if available
    try {
      for (const p of [
        path.resolve(__dirname, '..', 'robos-lib', 'service-registry.cjs'),
        '/usr/local/share/robos/robos-lib/service-registry.cjs',
      ]) {
        if (fs.existsSync(p)) {
          require(p).trackServer(server, { appId: 'ereader', name: 'RobOS eReader & Calibre Server' });
          break;
        }
      }
    } catch {}

    return {
      port: actualPort,
      host,
      lanIp,
      localUrl: `http://127.0.0.1:${actualPort}`,
      lanUrl: `http://${lanIp}:${actualPort}`,
      opdsUrl: `http://${lanIp}:${actualPort}/opds`,
      calibreUrl: `http://${lanIp}:${actualPort}/calibre`,
      bookLibrary,
      server,
    };
  }

  async function stop() {
    await new Promise((resolve) => server.close(() => resolve()));
  }

  return { server, bookLibrary, start, stop, onReload: (fn) => onReloadCallbacks.add(fn) };
}

if (require.main === module) {
  const instance = createEreaderServer();
  instance.start().then((info) => {
    console.log(`[RobOS eReader Server] Listening on ${info.lanUrl}`);
    console.log(`[RobOS eReader Server] Calibre Content Server API: ${info.calibreUrl}/ajax/books`);
    console.log(`[RobOS eReader Server] OPDS 1.2 Catalog:           ${info.opdsUrl}`);
  }).catch((err) => {
    console.error('[RobOS eReader Server] Startup failed:', err.message);
    process.exit(1);
  });
  for (const sig of ['SIGINT', 'SIGTERM']) {
    process.on(sig, () => instance.stop().finally(() => process.exit(0)));
  }
}

module.exports = { createEreaderServer, DEFAULT_EREADER_PORT, generateBookCoverSvg };
