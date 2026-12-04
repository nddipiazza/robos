'use strict';

/**
 * RobOS eReader — Unified Multi-Format eBook Engine
 *
 * Handles inspection, cover extraction, TOC parsing, and chapter/page reading for:
 *   - EPUB (.epub, .epub3) with NCX/Nav TOC & inline base64 illustrations
 *   - PDF (.pdf) with pdfinfo metadata, pdftoppm Page-1 cover rendering & pdftotext extraction
 *   - Amazon Kindle (.azw, .azw3, .azw4, .mobi, .prc, .kfx, .tpz) via native binary engine + Calibre fallback
 *   - Comics (.cbz, .cbr)
 *   - FictionBook (.fb2), Markdown (.md), Plain Text (.txt), HTML (.html), Audiobooks (.m4b)
 */

const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const crypto = require('node:crypto');
const { execFileSync } = require('node:child_process');
const amazon = require('./amazon-ebook');

const EBOOK_EXTS = new Set([
  '.epub', '.epub3',
  '.pdf',
  '.azw', '.azw3', '.azw4', '.mobi', '.prc', '.kfx', '.tpz',
  '.cbz', '.cbr',
  '.fb2', '.djvu',
  '.txt', '.md', '.html', '.htm',
  '.m4b',
]);

// Extensions allowed when scanning a dedicated books directory (excludes stray .html/.txt torrent spam)
const PRIMARY_BOOK_EXTS = new Set([
  '.epub', '.epub3',
  '.pdf',
  '.azw', '.azw3', '.azw4', '.mobi', '.prc', '.kfx', '.tpz',
  '.cbz', '.cbr',
  '.fb2', '.djvu',
  '.m4b',
]);

const MIME_BY_BOOK_EXT = {
  '.epub': 'application/epub+zip',
  '.epub3': 'application/epub+zip',
  '.pdf': 'application/pdf',
  '.mobi': 'application/x-mobipocket-ebook',
  '.prc': 'application/x-mobipocket-ebook',
  '.azw': 'application/vnd.amazon.ebook',
  '.azw3': 'application/vnd.amazon.ebook',
  '.azw4': 'application/vnd.amazon.ebook',
  '.kfx': 'application/vnd.amazon.ebook',
  '.tpz': 'application/vnd.amazon.ebook',
  '.cbz': 'application/vnd.comicbook+zip',
  '.cbr': 'application/vnd.comicbook-rar',
  '.fb2': 'application/x-fictionbook+xml',
  '.djvu': 'image/vnd.djvu',
  '.txt': 'text/plain; charset=utf-8',
  '.md': 'text/markdown; charset=utf-8',
  '.html': 'text/html; charset=utf-8',
  '.htm': 'text/html; charset=utf-8',
  '.m4b': 'audio/mp4',
};

const JUNK_FILENAME_RE = /(?:torrentgalaxy|\[tgx\]|tutsnode|tutsgalaxy|rarbg|1337x|demonoid|yts\.|free\s+audiobook\s+version|download\s+free\s+ebooks|more\s+books,\s*audiobooks|uploads\s+will\s+stop|downloaded\s+from|seedbox|readme\.txt|info\.txt)/i;

const SIDE_ART_NAMES = [
  'cover.jpg', 'cover.jpeg', 'cover.png', 'cover.webp',
  'poster.jpg', 'poster.jpeg', 'poster.png', 'poster.webp',
  'folder.jpg', 'folder.jpeg', 'folder.png',
  'front.jpg', 'front.png', 'thumb.jpg',
];

function isJunkBookFile(filePath, sizeBytes = 0) {
  const ext = path.extname(String(filePath || '')).toLowerCase();
  const base = path.basename(String(filePath || ''));
  if (!base || base.startsWith('.')) return true;
  if (JUNK_FILENAME_RE.test(base)) return true;
  if (ext === '.nfo' || ext === '.url' || ext === '.lnk' || ext === '.DS_Store') return true;
  if (ext === '.txt' || ext === '.html' || ext === '.htm') {
    if (sizeBytes > 0 && sizeBytes < 4096) return true;
    // Check if the same directory already has a primary ebook (.epub/.pdf/.azw3/.mobi/.m4b)
    try {
      const dir = path.dirname(filePath);
      const siblings = fs.readdirSync(dir);
      if (siblings.some(s => PRIMARY_BOOK_EXTS.has(path.extname(s).toLowerCase()))) {
        return true;
      }
    } catch {}
  }
  return false;
}

function formatFamilyOf(ext) {
  const e = String(ext || '').toLowerCase().replace(/^(?!\.)/, '.');
  if (e === '.epub' || e === '.epub3') return 'EPUB';
  if (e === '.pdf') return 'PDF';
  if (amazon.AMAZON_EXTS.has(e)) return 'Kindle';
  if (e === '.cbz' || e === '.cbr') return 'Comics';
  if (e === '.m4b') return 'Audiobook';
  if (e === '.fb2') return 'FB2';
  if (e === '.djvu') return 'DjVu';
  return e.slice(1).toUpperCase() || 'BOOK';
}

function formatBadgeOf(ext) {
  return String(ext || '').replace(/^\./, '').toUpperCase() || 'BOOK';
}

function decodeXmlEntities(str) {
  return String(str || '')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/&#(\d+);/g, (_, d) => {
      const n = Number(d);
      return Number.isFinite(n) && n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : '';
    })
    .replace(/&#x([0-9a-f]+);/gi, (_, h) => {
      const n = parseInt(h, 16);
      return Number.isFinite(n) && n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : '';
    });
}

function stripTagsToText(html) {
  return decodeXmlEntities(
    String(html || '')
      .replace(/<script[\s\S]*?<\/script>/gi, '')
      .replace(/<style[\s\S]*?<\/style>/gi, '')
      .replace(/<\/(p|div|h[1-6]|li|tr|blockquote|section|article)>/gi, '\n\n')
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<[^>]+>/g, '')
  )
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

// ── ZIP Central Directory Reader (EPUB & CBZ) ────────────────────────────────

function listZipEntries(filePath) {
  let fd = null;
  try {
    fd = fs.openSync(filePath, 'r');
    const stat = fs.fstatSync(fd);
    if (stat.size < 22) return null;
    const tailLen = Math.min(stat.size, 65557);
    const tail = Buffer.alloc(tailLen);
    fs.readSync(fd, tail, 0, tailLen, stat.size - tailLen);

    let eocdPos = -1;
    for (let i = tail.length - 22; i >= 0; i--) {
      if (tail.readUInt32LE(i) === 0x06054b50) {
        eocdPos = i;
        break;
      }
    }
    if (eocdPos < 0) return null;

    const totalEntries = tail.readUInt16LE(eocdPos + 10);
    const cdSize = tail.readUInt32LE(eocdPos + 12);
    const cdOffset = tail.readUInt32LE(eocdPos + 16);
    if (cdOffset + cdSize > stat.size || cdSize > 32 * 1024 * 1024) return null;

    const cd = Buffer.alloc(cdSize);
    fs.readSync(fd, cd, 0, cdSize, cdOffset);

    const entries = [];
    let pos = 0;
    for (let i = 0; i < totalEntries && pos + 46 <= cd.length; i++) {
      if (cd.readUInt32LE(pos) !== 0x02014b50) break;
      const compression = cd.readUInt16LE(pos + 10);
      const compressedSize = cd.readUInt32LE(pos + 20);
      const uncompressedSize = cd.readUInt32LE(pos + 24);
      const nameLen = cd.readUInt16LE(pos + 28);
      const extraLen = cd.readUInt16LE(pos + 30);
      const commentLen = cd.readUInt16LE(pos + 32);
      const localHeaderOffset = cd.readUInt32LE(pos + 42);
      const name = cd.toString('utf8', pos + 46, pos + 46 + nameLen);
      entries.push({ name, compression, compressedSize, uncompressedSize, localHeaderOffset });
      pos += 46 + nameLen + extraLen + commentLen;
    }
    return entries;
  } catch {
    return null;
  } finally {
    if (fd !== null) { try { fs.closeSync(fd); } catch {} }
  }
}

function readZipEntry(filePath, entry, maxBytes = 12 * 1024 * 1024) {
  if (!entry || entry.uncompressedSize > maxBytes || entry.compressedSize > maxBytes) return null;
  let fd = null;
  try {
    fd = fs.openSync(filePath, 'r');
    const localHead = Buffer.alloc(30);
    if (fs.readSync(fd, localHead, 0, 30, entry.localHeaderOffset) < 30) return null;
    if (localHead.readUInt32LE(0) !== 0x04034b50) return null;
    const nameLen = localHead.readUInt16LE(26);
    const extraLen = localHead.readUInt16LE(28);
    const dataOffset = entry.localHeaderOffset + 30 + nameLen + extraLen;
    const raw = Buffer.alloc(entry.compressedSize);
    fs.readSync(fd, raw, 0, entry.compressedSize, dataOffset);
    if (entry.compression === 0) return raw;
    if (entry.compression === 8) return zlib.inflateRawSync(raw, { maxOutputLength: maxBytes });
    return null;
  } catch {
    return null;
  } finally {
    if (fd !== null) { try { fs.closeSync(fd); } catch {} }
  }
}

// ── EPUB 2 & EPUB 3 Parser (OPF + NCX/Nav + Inline Images) ───────────────────

function parseEpubOpf(filePath, entries) {
  if (!entries || !entries.length) return null;
  const byName = new Map(entries.map(e => [e.name, e]));
  let opfPath = null;
  const containerEntry = byName.get('META-INF/container.xml');
  if (containerEntry) {
    const xml = readZipEntry(filePath, containerEntry, 256 * 1024)?.toString('utf8') || '';
    const m = xml.match(/full-path\s*=\s*["']([^"']+)["']/i);
    if (m) opfPath = m[1];
  }
  if (!opfPath) {
    const found = entries.find(e => e.name.toLowerCase().endsWith('.opf'));
    if (found) opfPath = found.name;
  }
  if (!opfPath || !byName.get(opfPath)) return null;

  const opfXml = readZipEntry(filePath, byName.get(opfPath), 4 * 1024 * 1024)?.toString('utf8') || '';
  if (!opfXml) return null;

  const opfDir = path.posix.dirname(opfPath);
  const resolveHref = (href, relDir = opfDir) => {
    const clean = decodeURIComponent(String(href || '').split('#')[0]);
    if (!clean) return '';
    return relDir === '.' ? clean : path.posix.normalize(`${relDir}/${clean}`);
  };

  const tagText = (tag) => {
    const m = opfXml.match(new RegExp(`<dc:${tag}[^>]*>([\\s\\S]*?)<\\/dc:${tag}>`, 'i'));
    return m ? stripTagsToText(m[1]) : '';
  };
  const allTagTexts = (tag) => {
    const out = [];
    for (const m of opfXml.matchAll(new RegExp(`<dc:${tag}[^>]*>([\\s\\S]*?)<\\/dc:${tag}>`, 'gi'))) {
      const v = stripTagsToText(m[1]);
      if (v) out.push(v);
    }
    return out;
  };
  const metaContent = (name) => {
    const re1 = new RegExp(`<meta[^>]+name=["']${name}["'][^>]+content=["']([^"']+)["']`, 'i');
    const re2 = new RegExp(`<meta[^>]+content=["']([^"']+)["'][^>]+name=["']${name}["']`, 'i');
    const m = opfXml.match(re1) || opfXml.match(re2);
    return m ? decodeXmlEntities(m[1]).trim() : '';
  };

  const title = tagText('title');
  const creators = allTagTexts('creator');
  const author = creators.join(', ');
  const description = tagText('description');
  const subjects = allTagTexts('subject');
  const publisher = tagText('publisher');
  const language = tagText('language');
  const dateRaw = tagText('date');
  const yearMatch = dateRaw.match(/\b(18\d\d|19\d\d|20\d\d)\b/);
  const year = yearMatch ? Number(yearMatch[1]) : null;

  // Calibre & EPUB3 series metadata
  let series = metaContent('calibre:series');
  let seriesIndex = metaContent('calibre:series_index') ? Number(metaContent('calibre:series_index')) : null;
  if (!series) {
    const colMatch = opfXml.match(/<meta[^>]+property=["']belongs-to-collection["'][^>]*>([\s\S]*?)<\/meta>/i);
    if (colMatch) series = stripTagsToText(colMatch[1]);
    const posMatch = opfXml.match(/<meta[^>]+property=["']group-position["'][^>]*>([\s\S]*?)<\/meta>/i);
    if (posMatch && !Number.isFinite(seriesIndex)) seriesIndex = Number(stripTagsToText(posMatch[1])) || null;
  }

  // ISBN / ASIN identifiers
  let isbn = '';
  let asin = '';
  for (const m of opfXml.matchAll(/<dc:identifier([^>]*)>([\s\S]*?)<\/dc:identifier>/gi)) {
    const attrs = m[1] || '';
    const val = stripTagsToText(m[2]).replace(/^urn:isbn:/i, '').trim();
    if (/isbn/i.test(attrs) || /^(?:97[89])?\d{9}[\dXx]$/.test(val.replace(/-/g, ''))) {
      if (!isbn) isbn = val;
    } else if (/asin|mobi-asin|amazon/i.test(attrs)) {
      if (!asin) asin = val;
    }
  }

  const manifest = new Map();
  let coverHref = null;
  let navHref = null;
  let ncxHref = null;
  const coverId = metaContent('cover') || null;

  for (const m of opfXml.matchAll(/<item\b([^>]+?)\/?>/gi)) {
    const attrs = m[1];
    const id = attrs.match(/\bid\s*=\s*["']([^"']+)["']/i)?.[1];
    const href = attrs.match(/\bhref\s*=\s*["']([^"']+)["']/i)?.[1];
    const mediaType = attrs.match(/\bmedia-type\s*=\s*["']([^"']+)["']/i)?.[1] || '';
    const props = attrs.match(/\bproperties\s*=\s*["']([^"']+)["']/i)?.[1] || '';
    if (id && href) {
      const resolved = resolveHref(href);
      manifest.set(id, { id, href: resolved, mediaType, props });
      if (!coverHref && (props.includes('cover-image') || (coverId && id === coverId))) {
        coverHref = resolved;
      }
      if (!navHref && /\bnav\b/.test(props)) {
        navHref = resolved;
      }
      if (!ncxHref && /ncx/i.test(mediaType)) {
        ncxHref = resolved;
      }
    }
  }
  if (!coverHref) {
    for (const item of manifest.values()) {
      if (/^image\//i.test(item.mediaType) && /cover/i.test(item.href)) {
        coverHref = item.href;
        break;
      }
    }
  }

  // Parse TOC labels mapped by normalized href -> label
  const tocLabels = new Map();
  if (ncxHref && byName.has(ncxHref)) {
    const ncxDir = path.posix.dirname(ncxHref);
    const ncxXml = readZipEntry(filePath, byName.get(ncxHref), 2 * 1024 * 1024)?.toString('utf8') || '';
    for (const m of ncxXml.matchAll(/<navPoint\b[\s\S]*?<navLabel>\s*<text[^>]*>([\s\S]*?)<\/text>\s*<\/navLabel>\s*<content[^>]+src=["']([^"']+)["']/gi)) {
      const lbl = stripTagsToText(m[1]);
      const target = resolveHref(m[2], ncxDir);
      if (lbl && target && !tocLabels.has(target)) {
        tocLabels.set(target, lbl);
      }
    }
  }
  if (navHref && byName.has(navHref)) {
    const navDir = path.posix.dirname(navHref);
    const navXml = readZipEntry(filePath, byName.get(navHref), 2 * 1024 * 1024)?.toString('utf8') || '';
    const tocBlock = navXml.match(/<nav[^>]+epub:type=["'][^"']*toc[^"']*["'][^>]*>([\s\S]*?)<\/nav>/i)?.[1] || navXml;
    for (const m of tocBlock.matchAll(/<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi)) {
      const target = resolveHref(m[1], navDir);
      const lbl = stripTagsToText(m[2]);
      if (lbl && target && !tocLabels.has(target)) {
        tocLabels.set(target, lbl);
      }
    }
  }

  const spine = [];
  for (const m of opfXml.matchAll(/<itemref\b([^>]+?)\/?>/gi)) {
    const idref = m[1].match(/\bidref\s*=\s*["']([^"']+)["']/i)?.[1];
    const item = idref && manifest.get(idref);
    if (item && /html|xml/i.test(item.mediaType)) {
      spine.push(item);
    }
  }

  return {
    title,
    author,
    description,
    subject: subjects[0] || '',
    subjects,
    publisher,
    language,
    year,
    series: series || '',
    seriesIndex: Number.isFinite(seriesIndex) ? seriesIndex : null,
    isbn,
    asin,
    coverHref,
    hasCover: Boolean(coverHref && byName.has(coverHref)),
    chapterCount: spine.length,
    spine,
    tocLabels,
    byName,
  };
}

function sanitizeEpubChapterHtml(rawHtml, filePath, chapterHref, byName) {
  let body = String(rawHtml || '');
  const bodyMatch = body.match(/<body[^>]*>([\s\S]*?)<\/body>/i);
  if (bodyMatch) body = bodyMatch[1];

  const chapDir = path.posix.dirname(chapterHref || '.');
  const resolveAsset = (rel) => {
    const clean = decodeURIComponent(String(rel || '').split('#')[0].split('?')[0]).trim();
    if (!clean || /^data:|^https?:/i.test(clean)) return null;
    const norm = chapDir === '.' ? clean : path.posix.normalize(`${chapDir}/${clean}`);
    return byName.get(norm) || byName.get(clean) || null;
  };
  const entryToDataUrl = (entry) => {
    if (!entry || entry.uncompressedSize > 3 * 1024 * 1024) return null;
    const buf = readZipEntry(filePath, entry, 3 * 1024 * 1024);
    if (!buf) return null;
    const ext = path.extname(entry.name).toLowerCase();
    const mime = ext === '.png' ? 'image/png'
      : ext === '.webp' ? 'image/webp'
        : ext === '.gif' ? 'image/gif'
          : ext === '.svg' ? 'image/svg+xml'
            : 'image/jpeg';
    return `data:${mime};base64,${buf.toString('base64')}`;
  };

  // Convert SVG <image xlink:href="..."> wrappers (very common for EPUB covers & maps) into <img>
  body = body.replace(/<svg\b[^>]*>[\s\S]*?<\/svg>/gi, (svg) => {
    const m = svg.match(/(?:xlink:href|href)\s*=\s*["']([^"']+)["']/i);
    if (!m) return '';
    const dataUrl = entryToDataUrl(resolveAsset(m[1]));
    return dataUrl ? `<img src="${dataUrl}" class="ereader-inline-img" alt="" />` : '';
  });

  // Inline chapter <img> assets from the EPUB archive
  body = body.replace(/<img\b([^>]*?)>/gi, (full, attrs) => {
    const m = attrs.match(/\bsrc\s*=\s*["']([^"']+)["']/i);
    if (!m) return '';
    if (/^data:image\//i.test(m[1])) return `<img src="${m[1]}" class="ereader-inline-img" alt="" />`;
    const dataUrl = entryToDataUrl(resolveAsset(m[1]));
    const alt = attrs.match(/\balt\s*=\s*["']([^"']*)["']/i)?.[1] || '';
    return dataUrl ? `<img src="${dataUrl}" class="ereader-inline-img" alt="${alt}" />` : '';
  });

  return body
    .replace(/<script[\s\S]*?<\/script>/gi, '')
    .replace(/<style[\s\S]*?<\/style>/gi, '')
    .replace(/<link[^>]*>/gi, '')
    .replace(/\son[a-z]+\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)/gi, '')
    .trim();
}

// ── PDF Metadata, Cover Rendering (`pdftoppm`), and Text (`pdftotext`) ───────

function inspectPdfMetadata(filePath) {
  const result = {
    title: '',
    author: '',
    subject: '',
    year: null,
    pageCount: null,
    hasCover: false,
  };

  // Check if pdftoppm is available on PATH -> PDF has renderable Page-1 cover!
  try {
    execFileSync('pdftoppm', ['-v'], { stdio: 'ignore', timeout: 1500 });
    result.hasCover = true;
  } catch {}

  try {
    const out = execFileSync('pdfinfo', [filePath], {
      encoding: 'utf8',
      timeout: 3500,
      stdio: ['ignore', 'pipe', 'ignore'],
    });
    for (const line of out.split('\n')) {
      const idx = line.indexOf(':');
      if (idx <= 0) continue;
      const k = line.slice(0, idx).trim().toLowerCase();
      const v = line.slice(idx + 1).trim();
      if (!v) continue;
      if (k === 'title' && !/^(untitled|microsoft word|\.pdf)/i.test(v)) result.title = v;
      else if (k === 'author' && !/^(unknown|admin|user)$/i.test(v)) result.author = v;
      else if (k === 'subject') result.subject = v;
      else if (k === 'pages') {
        const p = parseInt(v, 10);
        if (p > 0) result.pageCount = p;
      } else if ((k === 'creationdate' || k === 'moddate') && !result.year) {
        const ym = v.match(/\b(19\d\d|20\d\d)\b/);
        if (ym) result.year = Number(ym[1]);
      }
    }
  } catch {
    // Lightweight binary fallback for page count
    try {
      const fd = fs.openSync(filePath, 'r');
      const len = Math.min(fs.fstatSync(fd).size, 256 * 1024);
      const buf = Buffer.alloc(len);
      fs.readSync(fd, buf, 0, len, 0);
      fs.closeSync(fd);
      const str = buf.toString('latin1');
      const counts = [...str.matchAll(/\/Count\s+(\d+)/g)].map(m => Number(m[1])).filter(n => n > 0 && n < 20000);
      if (counts.length) result.pageCount = Math.max(...counts);
    } catch {}
  }

  return result;
}

function extractPdfCover(filePath, cacheDir = null) {
  const hash = crypto.createHash('sha1').update(String(filePath)).digest('hex').slice(0, 16);
  const outDir = cacheDir || path.join(require('node:os').tmpdir(), 'robos-ereader-pdf-covers');
  fs.mkdirSync(outDir, { recursive: true });
  const cachedJpg = path.join(outDir, `pdf_${hash}.jpg`);
  if (fs.existsSync(cachedJpg) && fs.statSync(cachedJpg).size > 256) {
    return { buffer: fs.readFileSync(cachedJpg), mime: 'image/jpeg', cachedPath: cachedJpg };
  }
  const prefix = path.join(outDir, `pdf_${hash}_tmp`);
  try {
    execFileSync('pdftoppm', ['-jpeg', '-jpegopt', 'quality=84', '-f', '1', '-l', '1', '-singlefile', '-scale-to', '600', filePath, prefix], {
      timeout: 10000,
      stdio: 'ignore',
    });
    const generated = `${prefix}.jpg`;
    if (fs.existsSync(generated)) {
      fs.renameSync(generated, cachedJpg);
      return { buffer: fs.readFileSync(cachedJpg), mime: 'image/jpeg', cachedPath: cachedJpg };
    }
  } catch {}
  return null;
}

function readPdfPageText(filePath, pageNumber = 1, pageSpan = 5) {
  const first = Math.max(1, Number(pageNumber) || 1);
  const last = Math.max(first, first + Math.max(0, (Number(pageSpan) || 1) - 1));
  try {
    const text = execFileSync('pdftotext', ['-f', String(first), '-l', String(last), '-layout', filePath, '-'], {
      encoding: 'utf8',
      timeout: 8000,
      maxBuffer: 8 * 1024 * 1024,
      stdio: ['ignore', 'pipe', 'ignore'],
    });
    return text.replace(/\f/g, '\n\n─── Page Break ───\n\n').trim();
  } catch {
    return '';
  }
}

// ── FictionBook (.fb2) Parser ────────────────────────────────────────────────

function parseFb2(filePath) {
  try {
    const xml = fs.readFileSync(filePath, 'utf8');
    const tag = (t, src = xml) => {
      const m = src.match(new RegExp(`<${t}[^>]*>([\\s\\S]*?)<\\/${t}>`, 'i'));
      return m ? stripTagsToText(m[1]) : '';
    };
    const title = tag('book-title');
    const first = tag('first-name');
    const last = tag('last-name');
    const author = [first, last].filter(Boolean).join(' ');
    const description = tag('annotation');
    const genre = tag('genre');
    const dateRaw = tag('date');
    const year = dateRaw.match(/\b(18\d\d|19\d\d|20\d\d)\b/) ? Number(RegExp.$1) : null;

    let cover = null;
    const binMatch = xml.match(/<binary[^>]+content-type=["']([^"']+)["'][^>]*>([\s\S]*?)<\/binary>/i)
      || xml.match(/<binary[^>]*>([\s\S]*?)<\/binary>/i);
    if (binMatch) {
      const mime = binMatch[2] ? binMatch[1] : 'image/jpeg';
      const b64 = (binMatch[2] || binMatch[1]).replace(/\s+/g, '');
      if (b64.length > 200) cover = { buffer: Buffer.from(b64, 'base64'), mime };
    }

    const bodyXml = xml.match(/<body[^>]*>([\s\S]*?)<\/body>/i)?.[1] || '';
    const sections = [...bodyXml.matchAll(/<section[^>]*>([\s\S]*?)<\/section>/gi)];
    const rawChaps = sections.length ? sections.map(m => m[1]) : [bodyXml];
    const chapters = rawChaps.map((sec, idx) => {
      const titleBlock = sec.match(/<title[^>]*>([\s\S]*?)<\/title>/i)?.[1] || '';
      const chTitle = stripTagsToText(titleBlock).replace(/\s+/g, ' ').trim() || `Chapter ${idx + 1}`;
      const html = sec
        .replace(/<title[^>]*>([\s\S]*?)<\/title>/gi, '<h2>$1</h2>')
        .replace(/<empty-line\s*\/?>/gi, '<br/>')
        .replace(/<emphasis>/gi, '<em>').replace(/<\/emphasis>/gi, '</em>')
        .replace(/<(?!\/?(?:p|h[1-6]|em|strong|blockquote|br|ul|ol|li)\b)[^>]+>/gi, '');
      const text = stripTagsToText(html);
      return { index: idx, id: `fb2_${idx}`, title: chTitle, html, text };
    }).filter(c => c.text.length > 0);

    return { title, author, description, subject: genre, year, cover, chapters };
  } catch {
    return null;
  }
}

// ── CBZ Comic Reader ─────────────────────────────────────────────────────────

function listCbzPages(filePath) {
  const entries = listZipEntries(filePath);
  if (!entries) return null;
  return entries
    .filter(e => /\.(jpg|jpeg|png|webp|gif)$/i.test(e.name) && !e.name.startsWith('__MACOSX') && !path.basename(e.name).startsWith('.'))
    .sort((a, b) => a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: 'base' }));
}

function readCbzPage(filePath, pageIndex = 0) {
  const pages = listCbzPages(filePath);
  if (!pages || !pages.length) return null;
  const idx = Math.max(0, Math.min(Number(pageIndex) || 0, pages.length - 1));
  const entry = pages[idx];
  const buffer = readZipEntry(filePath, entry, 16 * 1024 * 1024);
  if (!buffer) return null;
  const ext = path.extname(entry.name).toLowerCase();
  const mime = ext === '.png' ? 'image/png' : ext === '.webp' ? 'image/webp' : ext === '.gif' ? 'image/gif' : 'image/jpeg';
  return { index: idx, totalPages: pages.length, name: entry.name, buffer, mime };
}

// ── M4B Audiobook Cover & Atom Tag Reader ────────────────────────────────────

function extractM4bCover(filePath) {
  let fd = null;
  try {
    fd = fs.openSync(filePath, 'r');
    const stat = fs.fstatSync(fd);
    const len = Math.min(stat.size, 8 * 1024 * 1024);
    const buf = Buffer.alloc(len);
    fs.readSync(fd, buf, 0, len, 0);
    const covrPos = buf.indexOf(Buffer.from('covr'));
    if (covrPos >= 0) {
      const searchSlice = buf.subarray(covrPos, Math.min(buf.length, covrPos + 4 * 1024 * 1024));
      const jpgIdx = searchSlice.indexOf(Buffer.from([0xff, 0xd8, 0xff]));
      const pngIdx = searchSlice.indexOf(Buffer.from([0x89, 0x50, 0x4e, 0x47]));
      if (jpgIdx >= 0 && jpgIdx < 64) {
        const dataLen = searchSlice.readUInt32BE(Math.max(0, jpgIdx - 16));
        const end = dataLen > 512 && jpgIdx + dataLen <= searchSlice.length ? jpgIdx + dataLen : searchSlice.length;
        return { buffer: Buffer.from(searchSlice.subarray(jpgIdx, end)), mime: 'image/jpeg' };
      }
      if (pngIdx >= 0 && pngIdx < 64) {
        const dataLen = searchSlice.readUInt32BE(Math.max(0, pngIdx - 16));
        const end = dataLen > 512 && pngIdx + dataLen <= searchSlice.length ? pngIdx + dataLen : searchSlice.length;
        return { buffer: Buffer.from(searchSlice.subarray(pngIdx, end)), mime: 'image/png' };
      }
    }
  } catch {} finally {
    if (fd !== null) { try { fs.closeSync(fd); } catch {} }
  }
  return null;
}

// ── Sidecar OPF (`metadata.opf`) & Cover Discovery ───────────────────────────

function findSidecarCover(filePath) {
  const dir = path.dirname(filePath);
  const stem = path.basename(filePath, path.extname(filePath));
  for (const ext of ['.jpg', '.jpeg', '.png', '.webp']) {
    const p1 = path.join(dir, stem + ext);
    if (fs.existsSync(p1)) return p1;
    const p2 = path.join(dir, `${stem}-cover${ext}`);
    if (fs.existsSync(p2)) return p2;
  }
  for (const name of SIDE_ART_NAMES) {
    const candidate = path.join(dir, name);
    if (fs.existsSync(candidate)) return candidate;
  }
  try {
    const entries = fs.readdirSync(dir);
    const img = entries.find(e => /\.(jpg|jpeg|png|webp)$/i.test(e) && !/sample/i.test(e));
    if (img) return path.join(dir, img);
  } catch {}
  return null;
}

function readSidecarOpf(filePath) {
  const dir = path.dirname(filePath);
  const candidates = [
    path.join(dir, 'metadata.opf'),
    path.join(dir, `${path.basename(filePath, path.extname(filePath))}.opf`),
  ];
  for (const opfFile of candidates) {
    try {
      if (!fs.existsSync(opfFile)) continue;
      const xml = fs.readFileSync(opfFile, 'utf8');
      const tag = (t) => {
        const m = xml.match(new RegExp(`<dc:${t}[^>]*>([\\s\\S]*?)<\\/dc:${t}>`, 'i'));
        return m ? stripTagsToText(m[1]) : '';
      };
      const meta = (name) => {
        const m = xml.match(new RegExp(`<meta[^>]+name=["']${name}["'][^>]+content=["']([^"']+)["']`, 'i'))
          || xml.match(new RegExp(`<meta[^>]+content=["']([^"']+)["'][^>]+name=["']${name}["']`, 'i'));
        return m ? decodeXmlEntities(m[1]).trim() : '';
      };
      const subjects = [...xml.matchAll(/<dc:subject[^>]*>([\s\S]*?)<\/dc:subject>/gi)].map(m => stripTagsToText(m[1])).filter(Boolean);
      const dateRaw = tag('date');
      const ym = dateRaw.match(/\b(18\d\d|19\d\d|20\d\d)\b/);
      return {
        title: tag('title'),
        author: tag('creator'),
        description: tag('description'),
        publisher: tag('publisher'),
        subject: subjects[0] || '',
        subjects,
        series: meta('calibre:series'),
        seriesIndex: meta('calibre:series_index') ? Number(meta('calibre:series_index')) : null,
        rating: meta('calibre:rating') ? Number(meta('calibre:rating')) : null,
        year: ym ? Number(ym[1]) : null,
      };
    } catch {}
  }
  return null;
}

// ── Filename & Directory Hierarchy Smart Parser ──────────────────────────────

function cleanFormatNoise(raw) {
  return String(raw || '')
    .replace(/\[(?:PDF|ePUB|MOBI|AZW3|M4B|CBZ|RETAIL|Gooner|32Skulls|B0[A-Z0-9]{8})\]/gi, ' ')
    .replace(/\((?:Pdf|Epub|Mobi|Azw3|Retail|eBook|Unabridged|[,\s&]+)+\)/gi, ' ')
    .replace(/\s+(?:EPUB|PDF|MOBI|AZW3|RETAIL|eBook)\s*$/i, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function inferBookGenre(title, author = '', subject = '', folderHint = '') {
  if (subject && subject.length >= 3 && subject.length <= 48 && !/^books?$/i.test(subject)) {
    return subject;
  }
  const hay = `${title} ${author} ${folderHint}`.toLowerCase();
  if (/\b(thriller|housemaid|freida mcfadden|murder|mystery|crime|detective|gone girl|silent patient)\b/.test(hay)) return 'Mystery & Thriller';
  if (/\b(wheel of time|brandonsanderson|sanderson|jordan|fantasy|dragon|sword|stormlight|magic|tolkien)\b/.test(hay)) return 'Fantasy';
  if (/\b(murderbot|martha wells|sci-fi|science fiction|hitchhiker|dune|space|cyberpunk|asimov|galaxy)\b/.test(hay)) return 'Sci-Fi';
  if (/\b(java|javascript|node|sql|database|python|programming|coding|developer|software|algorithm|cryptography|cyber\s*security|security)\b/.test(hay)) return 'Tech & Programming';
  if (/\b(backman|anxious people|beartown|summer|romance|novel|fiction|literature)\b/.test(hay)) return 'Literature & Fiction';
  if (/\b(new york times|book review|history|biography|memoir|business|finance|psychology)\b/.test(hay)) return 'Non-Fiction & Essays';
  return 'Books & Literature';
}

function parseBookPathMetadata(filePath, rootDir = '') {
  const ext = path.extname(filePath).toLowerCase();
  const rawBase = path.basename(filePath, ext);
  const rel = rootDir ? path.relative(rootDir, filePath) : filePath;
  const parts = rel.split(/[\\/]/).filter(Boolean);
  const topFolder = parts.length > 1 ? cleanFormatNoise(parts[0]) : '';
  const cleanBase = cleanFormatNoise(rawBase.replace(/_/g, ' '));

  let title = '';
  let author = '';
  let series = '';
  let seriesIndex = null;
  let year = null;

  const ym = `${topFolder} ${cleanBase}`.match(/[([]?\b(19[2-9]\d|20[0-3]\d)\b[)\]]?/);
  if (ym) year = Number(ym[1]);

  // Pattern 1: "Series Name, Books 01-14 by Author" parent folder + "01. Book Title" filename
  const folderSeriesBy = topFolder.match(/^(.+?)\s+Series(?:,\s*Books?\s*[\d-]+)?\s+by\s+(.+)$/i);
  if (folderSeriesBy) {
    series = folderSeriesBy[1].trim();
    author = folderSeriesBy[2].trim();
  }

  const leadingNum = cleanBase.match(/^(\d{1,2}(?:\.\d+)?)\.\s+(.+)$/);
  if (leadingNum) {
    seriesIndex = Number(leadingNum[1]);
    title = leadingNum[2].trim();
  }

  // Pattern 2: "Title (Series Name, Book 4) by Author" or "(The Housemaid #2.5)"
  const parenSeries = `${cleanBase} ${topFolder}`.match(/\(([^()]+?)(?:,\s*Book\s*|[\s#]+)(\d+(?:\.\d+)?)\)/i);
  if (parenSeries) {
    if (!series) series = parenSeries[1].replace(/,\s*$/, '').trim();
    if (seriesIndex === null) seriesIndex = Number(parenSeries[2]);
  }

  // Pattern 3: "Author - [Series 04-05] - Title"
  const bracketSeries = cleanBase.match(/^(.+?)\s*-\s*\[([^\]]+?)\s+(\d{1,2})(?:-\d{1,2})?\]\s*-\s*(.+)$/);
  if (bracketSeries) {
    author = author || bracketSeries[1].trim();
    series = series || bracketSeries[2].trim();
    if (seriesIndex === null) seriesIndex = Number(bracketSeries[3]);
    title = bracketSeries[4].trim();
  }

  // Pattern 4: "Author - Series 01 - Title" or "Author - 2023 - Title"
  if (!title) {
    const threeDash = cleanBase.match(/^([A-Za-z][^-]+?)\s+-\s+(.+?)\s+-\s+(.+)$/);
    if (threeDash) {
      author = author || threeDash[1].trim();
      const mid = threeDash[2].trim();
      if (/^\d{4}$/.test(mid)) {
        year = year || Number(mid);
      } else {
        const sm = mid.match(/^(.+?)\s+(\d{1,2}(?:\.\d+)?)$/);
        if (sm) {
          series = series || sm[1].trim();
          if (seriesIndex === null) seriesIndex = Number(sm[2]);
        }
      }
      title = threeDash[3].replace(/\([^)]*thriller[^)]*\)/i, '').trim();
    }
  }

  // Pattern 5: "Title by Author" on filename or folder
  for (const candidate of [cleanBase, topFolder]) {
    if (title && author) break;
    const byMatch = candidate.match(/^(.+?)\s+by\s+([A-Z][A-Za-z0-9 .,'&-]+)$/);
    if (byMatch) {
      if (!title) title = byMatch[1].replace(/\([^)]*Book\s*\d+[^)]*\)/i, '').trim();
      if (!author) author = byMatch[2].trim();
    }
  }

  // Pattern 6: "Author - Title"
  if (!title && cleanBase.includes(' - ')) {
    const [left, ...rest] = cleanBase.split(' - ');
    const right = rest.join(' - ').trim();
    if (left.trim() && right) {
      if (!author) author = left.trim();
      title = right;
    }
  }

  if (!title) title = cleanBase || rawBase;
  title = title.replace(/\s*\((?:thriller|short|novel|unabridged)\)\s*$/i, '').trim();

  return {
    title,
    author: author || '',
    series: series || '',
    seriesIndex,
    year,
    folderName: topFolder || 'Library Books',
  };
}

// ── Unified Public API Across All Formats ────────────────────────────────────

function inspectBookFile(filePath, rootDir = '', { pdfCoverCacheDir = null } = {}) {
  const ext = path.extname(String(filePath || '')).toLowerCase();
  const stat = fs.statSync(filePath);
  const pathMeta = parseBookPathMetadata(filePath, rootDir);
  const sidecarOpf = readSidecarOpf(filePath);
  const sidecarArt = findSidecarCover(filePath);

  let formatMeta = null;
  if (ext === '.epub' || ext === '.epub3') {
    const entries = listZipEntries(filePath);
    const opf = entries ? parseEpubOpf(filePath, entries) : null;
    if (opf) {
      formatMeta = {
        title: opf.title,
        author: opf.author,
        description: opf.description,
        subject: opf.subject,
        subjects: opf.subjects,
        publisher: opf.publisher,
        language: opf.language,
        year: opf.year,
        series: opf.series,
        seriesIndex: opf.seriesIndex,
        isbn: opf.isbn,
        asin: opf.asin,
        hasCover: opf.hasCover,
        chapterCount: opf.chapterCount,
      };
    }
  } else if (amazon.isAmazonFormat(ext)) {
    formatMeta = amazon.inspectAmazonMetadata(filePath);
  } else if (ext === '.pdf') {
    formatMeta = inspectPdfMetadata(filePath);
    if (pdfCoverCacheDir && formatMeta.hasCover) {
      // Pre-warm or keep lazy; extractBookCover renders on demand
    }
  } else if (ext === '.fb2') {
    const fb = parseFb2(filePath);
    if (fb) {
      formatMeta = {
        title: fb.title,
        author: fb.author,
        description: fb.description,
        subject: fb.subject,
        year: fb.year,
        hasCover: Boolean(fb.cover),
        chapterCount: fb.chapters.length,
      };
    }
  } else if (ext === '.cbz') {
    const pages = listCbzPages(filePath);
    formatMeta = {
      hasCover: Boolean(pages && pages.length),
      pageCount: pages ? pages.length : null,
      chapterCount: pages ? pages.length : null,
    };
  } else if (ext === '.m4b') {
    formatMeta = {
      hasCover: Boolean(extractM4bCover(filePath)),
    };
  }

  const title = formatMeta?.title || sidecarOpf?.title || pathMeta.title || path.basename(filePath, ext);
  const author = formatMeta?.author || sidecarOpf?.author || pathMeta.author || 'Unknown Author';
  const series = formatMeta?.series || sidecarOpf?.series || pathMeta.series || '';
  const seriesIndex = formatMeta?.seriesIndex ?? sidecarOpf?.seriesIndex ?? pathMeta.seriesIndex ?? null;
  const year = formatMeta?.year || sidecarOpf?.year || pathMeta.year || null;
  const subject = formatMeta?.subject || sidecarOpf?.subject || '';
  const genre = inferBookGenre(title, author, subject, `${pathMeta.folderName} ${rootDir}`);
  const format = formatBadgeOf(ext);
  const formatFamily = formatFamilyOf(ext);

  return {
    filePath,
    ext,
    mimeType: MIME_BY_BOOK_EXT[ext] || 'application/octet-stream',
    sizeBytes: stat.size,
    mtimeMs: stat.mtimeMs,
    mediaType: 'book',
    title,
    author,
    artist: author,
    album: series || pathMeta.folderName || 'Books',
    series,
    seriesIndex,
    bookFormat: format,
    formatFamily,
    chapterCount: formatMeta?.chapterCount || null,
    pageCount: formatMeta?.pageCount || null,
    publisher: formatMeta?.publisher || sidecarOpf?.publisher || '',
    isbn: formatMeta?.isbn || '',
    asin: formatMeta?.asin || '',
    language: formatMeta?.language || 'en',
    rating: sidecarOpf?.rating || null,
    overview: formatMeta?.description || sidecarOpf?.description || `${format} ${formatFamily === 'Kindle' ? 'Amazon Kindle eBook' : 'book'}${series ? ` · ${series}${seriesIndex !== null ? ` #${seriesIndex}` : ''}` : ''}.`,
    genre,
    genres: formatMeta?.subjects?.length ? formatMeta.subjects : [genre],
    year,
    sidecarArt,
    hasEmbeddedArt: Boolean(formatMeta?.hasCover || sidecarArt),
    isEncrypted: Boolean(formatMeta?.isEncrypted),
    readableInApp: !formatMeta?.isEncrypted,
  };
}

function extractBookCover(filePath, { cacheDir = null } = {}) {
  const sidecar = findSidecarCover(filePath);
  if (sidecar) {
    try {
      const sExt = path.extname(sidecar).toLowerCase();
      const mime = sExt === '.png' ? 'image/png' : sExt === '.webp' ? 'image/webp' : 'image/jpeg';
      return { buffer: fs.readFileSync(sidecar), mime };
    } catch {}
  }

  const ext = path.extname(String(filePath || '')).toLowerCase();
  if (ext === '.epub' || ext === '.epub3' || ext === '.cbz') {
    const entries = listZipEntries(filePath);
    if (!entries) return null;
    if (ext !== '.cbz') {
      const opf = parseEpubOpf(filePath, entries);
      if (opf && opf.coverHref && opf.byName.has(opf.coverHref)) {
        const entry = opf.byName.get(opf.coverHref);
        const buffer = readZipEntry(filePath, entry, 8 * 1024 * 1024);
        if (buffer) {
          const cExt = path.extname(opf.coverHref).toLowerCase();
          return { buffer, mime: cExt === '.png' ? 'image/png' : cExt === '.webp' ? 'image/webp' : 'image/jpeg' };
        }
      }
    }
    const imgEntry = entries
      .filter(e => /\.(jpg|jpeg|png|webp)$/i.test(e.name) && !e.name.startsWith('__MACOSX'))
      .sort((a, b) => a.name.localeCompare(b.name, undefined, { numeric: true }))[0];
    if (imgEntry) {
      const buffer = readZipEntry(filePath, imgEntry, 8 * 1024 * 1024);
      if (buffer) {
        return { buffer, mime: path.extname(imgEntry.name).toLowerCase() === '.png' ? 'image/png' : 'image/jpeg' };
      }
    }
    return null;
  }

  if (amazon.isAmazonFormat(ext)) {
    return amazon.extractAmazonCover(filePath);
  }

  if (ext === '.pdf') {
    return extractPdfCover(filePath, cacheDir);
  }

  if (ext === '.fb2') {
    return parseFb2(filePath)?.cover || null;
  }

  if (ext === '.m4b') {
    return extractM4bCover(filePath);
  }

  return null;
}

function readBookToc(filePath) {
  const ext = path.extname(String(filePath || '')).toLowerCase();

  if (ext === '.epub' || ext === '.epub3') {
    const entries = listZipEntries(filePath);
    if (!entries) return null;
    const opf = parseEpubOpf(filePath, entries);
    if (!opf) return null;
    const chapters = opf.spine.map((item, idx) => {
      let chapterTitle = opf.tocLabels.get(item.href) || '';
      if (!chapterTitle) {
        const entry = opf.byName.get(item.href);
        if (entry && entry.uncompressedSize < 512 * 1024) {
          const html = readZipEntry(filePath, entry, 512 * 1024)?.toString('utf8') || '';
          const hMatch = html.match(/<h[1-3][^>]*>([\s\S]*?)<\/h[1-3]>/i) || html.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
          const extracted = hMatch ? stripTagsToText(hMatch[1]).replace(/\s+/g, ' ').trim() : '';
          if (extracted && extracted.length < 120 && !/^(unknown|untitled)$/i.test(extracted)) {
            chapterTitle = extracted;
          }
        }
      }
      return {
        index: idx,
        id: item.id,
        href: item.href,
        title: chapterTitle || `Section ${idx + 1}`,
      };
    });
    return {
      mode: 'chapters',
      format: 'EPUB',
      title: opf.title,
      author: opf.author,
      description: opf.description,
      chapterCount: chapters.length,
      chapters,
    };
  }

  if (ext === '.azw4') {
    return {
      mode: 'pdf',
      format: 'AZW4',
      title: path.basename(filePath, ext),
      pageCount: null,
      chapters: [],
    };
  }

  if (amazon.isAmazonFormat(ext)) {
    const toc = amazon.readAmazonChapters(filePath);
    if (!toc) return null;
    return {
      mode: 'chapters',
      format: ext.slice(1).toUpperCase(),
      ...toc,
    };
  }

  if (ext === '.pdf') {
    const meta = inspectPdfMetadata(filePath);
    const pages = meta.pageCount || 1;
    const chapters = [];
    const step = pages > 80 ? 10 : pages > 25 ? 5 : 1;
    for (let p = 1; p <= pages; p += step) {
      chapters.push({ index: p - 1, pageNumber: p, id: `p_${p}`, title: `Page ${p}` });
    }
    return {
      mode: 'pdf',
      format: 'PDF',
      title: meta.title || path.basename(filePath, ext),
      author: meta.author || '',
      pageCount: pages,
      chapterCount: pages,
      chapters,
    };
  }

  if (ext === '.cbz') {
    const pages = listCbzPages(filePath) || [];
    return {
      mode: 'comic',
      format: 'CBZ',
      title: path.basename(filePath, ext),
      pageCount: pages.length,
      chapterCount: pages.length,
      chapters: pages.map((p, idx) => ({ index: idx, id: `pg_${idx}`, title: `Page ${idx + 1}` })),
    };
  }

  if (ext === '.fb2') {
    const fb = parseFb2(filePath);
    if (!fb) return null;
    return {
      mode: 'chapters',
      format: 'FB2',
      title: fb.title,
      author: fb.author,
      description: fb.description,
      chapterCount: fb.chapters.length,
      chapters: fb.chapters.map(({ index, id, title }) => ({ index, id, title })),
    };
  }

  if (ext === '.m4b') {
    return {
      mode: 'audiobook',
      format: 'M4B',
      title: path.basename(filePath, ext),
      chapterCount: 1,
      chapters: [{ index: 0, id: 'audio_0', title: 'Full Audiobook' }],
    };
  }

  if (ext === '.txt' || ext === '.md' || ext === '.html' || ext === '.htm') {
    const raw = fs.readFileSync(filePath, 'utf8');
    const chunks = splitPlainTextIntoChapters(raw, ext);
    return {
      mode: 'chapters',
      format: ext.slice(1).toUpperCase(),
      title: path.basename(filePath, ext),
      chapterCount: chunks.length,
      chapters: chunks.map(({ index, id, title }) => ({ index, id, title })),
    };
  }

  return null;
}

function splitPlainTextIntoChapters(raw, ext) {
  if (ext === '.html' || ext === '.htm') {
    const clean = String(raw || '')
      .replace(/<script[\s\S]*?<\/script>/gi, '')
      .replace(/<style[\s\S]*?<\/style>/gi, '');
    return [{ index: 0, id: 'ch_0', title: 'Document', html: clean, text: stripTagsToText(clean) }];
  }

  const text = String(raw || '').replace(/\r\n/g, '\n');
  let blocks;
  if (ext === '.md' && /^#{1,2}\s+.+/m.test(text)) {
    blocks = text.split(/(?=^#{1,2}\s+.+)/m).filter(s => s.trim());
  } else if (/^(?:CHAPTER|Chapter|BOOK|PART)\s+[0-9IVXLCDM]+/m.test(text)) {
    blocks = text.split(/(?=^(?:CHAPTER|Chapter|BOOK|PART)\s+[0-9IVXLCDM]+)/m).filter(s => s.trim());
  } else {
    blocks = [];
    for (let i = 0; i < text.length; i += 24000) {
      blocks.push(text.slice(i, i + 24000));
    }
  }
  if (!blocks.length) blocks = [text];

  return blocks.map((blk, idx) => {
    const trimmed = blk.trim();
    const firstLine = trimmed.split('\n')[0].replace(/^#+\s*/, '').trim();
    const title = firstLine && firstLine.length <= 80 ? firstLine : `Section ${idx + 1}`;
    const escaped = trimmed
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;');
    const html = escaped
      .split(/\n{2,}/)
      .map((para) => {
        if (/^#{1,3}\s+/.test(para)) {
          const lvl = para.match(/^(#+)/)[1].length;
          return `<h${lvl}>${para.replace(/^#+\s+/, '')}</h${lvl}>`;
        }
        return `<p>${para.replace(/\n/g, '<br/>')}</p>`;
      })
      .join('\n');
    return { index: idx, id: `ch_${idx}`, title, html, text: trimmed };
  });
}

function readBookChapter(filePath, chapterIndex = 0) {
  const ext = path.extname(String(filePath || '')).toLowerCase();

  if (ext === '.epub' || ext === '.epub3') {
    const entries = listZipEntries(filePath);
    if (!entries) return null;
    const opf = parseEpubOpf(filePath, entries);
    if (!opf || !opf.spine.length) return null;
    const idx = Math.max(0, Math.min(Number(chapterIndex) || 0, opf.spine.length - 1));
    const item = opf.spine[idx];
    const entry = opf.byName.get(item.href);
    if (!entry) return null;
    const rawHtml = readZipEntry(filePath, entry, 6 * 1024 * 1024)?.toString('utf8') || '';
    const html = sanitizeEpubChapterHtml(rawHtml, filePath, item.href, opf.byName);
    const text = stripTagsToText(rawHtml);
    const tocTitle = opf.tocLabels.get(item.href);
    const hMatch = rawHtml.match(/<h[1-3][^>]*>([\s\S]*?)<\/h[1-3]>/i);
    const chapterTitle = tocTitle || (hMatch && stripTagsToText(hMatch[1]).trim()) || `Section ${idx + 1}`;
    return {
      index: idx,
      totalChapters: opf.spine.length,
      title: chapterTitle,
      html,
      text,
    };
  }

  if (amazon.isAmazonFormat(ext) && ext !== '.azw4') {
    return amazon.readAmazonChapterContent(filePath, chapterIndex);
  }

  if (ext === '.pdf') {
    const page = Math.max(1, (Number(chapterIndex) || 0) + 1);
    const text = readPdfPageText(filePath, page, 1);
    const escaped = text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
    return {
      index: page - 1,
      pageNumber: page,
      title: `Page ${page}`,
      html: `<pre class="ereader-pdf-text">${escaped}</pre>`,
      text,
    };
  }

  if (ext === '.fb2') {
    const fb = parseFb2(filePath);
    if (!fb || !fb.chapters.length) return null;
    const idx = Math.max(0, Math.min(Number(chapterIndex) || 0, fb.chapters.length - 1));
    const ch = fb.chapters[idx];
    return { index: idx, totalChapters: fb.chapters.length, title: ch.title, html: ch.html, text: ch.text };
  }

  if (ext === '.txt' || ext === '.md' || ext === '.html' || ext === '.htm') {
    const raw = fs.readFileSync(filePath, 'utf8');
    const chunks = splitPlainTextIntoChapters(raw, ext);
    const idx = Math.max(0, Math.min(Number(chapterIndex) || 0, chunks.length - 1));
    const ch = chunks[idx];
    return { index: idx, totalChapters: chunks.length, title: ch.title, html: ch.html, text: ch.text };
  }

  return null;
}

/**
 * Full-text search across chapters of a book (returns matching snippets & chapter indices).
 */
function searchInsideBook(filePath, query, { maxHits = 40 } = {}) {
  const q = String(query || '').trim().toLowerCase();
  if (!q) return [];
  const toc = readBookToc(filePath);
  if (!toc) return [];

  const hits = [];
  if (toc.mode === 'pdf') {
    const total = Math.min(toc.pageCount || 1, 300);
    const fullText = readPdfPageText(filePath, 1, total);
    const pages = fullText.split('─── Page Break ───');
    for (let p = 0; p < pages.length && hits.length < maxHits; p++) {
      const hay = pages[p];
      const pos = hay.toLowerCase().indexOf(q);
      if (pos >= 0) {
        const snippet = hay.slice(Math.max(0, pos - 60), Math.min(hay.length, pos + q.length + 90)).replace(/\s+/g, ' ').trim();
        hits.push({ chapterIndex: p, pageNumber: p + 1, chapterTitle: `Page ${p + 1}`, snippet });
      }
    }
    return hits;
  }

  const count = Math.min(toc.chapterCount || 0, 250);
  for (let i = 0; i < count && hits.length < maxHits; i++) {
    const ch = readBookChapter(filePath, i);
    if (!ch || !ch.text) continue;
    const lower = ch.text.toLowerCase();
    let from = 0;
    while (hits.length < maxHits) {
      const pos = lower.indexOf(q, from);
      if (pos < 0) break;
      const snippet = ch.text.slice(Math.max(0, pos - 60), Math.min(ch.text.length, pos + q.length + 90)).replace(/\s+/g, ' ').trim();
      hits.push({ chapterIndex: i, chapterTitle: ch.title, snippet });
      from = pos + q.length + 40;
    }
  }
  return hits;
}

module.exports = {
  EBOOK_EXTS,
  PRIMARY_BOOK_EXTS,
  MIME_BY_BOOK_EXT,
  isJunkBookFile,
  formatFamilyOf,
  formatBadgeOf,
  parseBookPathMetadata,
  inferBookGenre,
  inspectBookFile,
  extractBookCover,
  extractPdfCover,
  readBookToc,
  readBookChapter,
  readCbzPage,
  searchInsideBook,
  extractAzw4PdfBuffer: amazon.extractAzw4PdfBuffer,
  isAmazonFormat: amazon.isAmazonFormat,
};
