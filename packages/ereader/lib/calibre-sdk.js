'use strict';

/**
 * RobOS eReader — Calibre SDK, SQLite `metadata.db` Reader, Format Converter,
 * Calibre Content Server (`/calibre/ajax/*`) & OPDS 1.2 (`/opds`) Engine
 */

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const https = require('node:https');
const zlib = require('node:zlib');
const crypto = require('node:crypto');
const { execFile, execFileSync } = require('node:child_process');
const formats = require('./ebook-formats');

const CALIBRE_SEARCH_DIRS = [
  '/usr/bin',
  '/usr/local/bin',
  '/opt/calibre',
  path.join(os.homedir(), '.local', 'bin'),
  '/Applications/calibre.app/Contents/MacOS',
];

const SUPPORTED_CONVERT_FORMATS = ['epub', 'azw3', 'mobi', 'pdf', 'txt', 'htmlz', 'fb2'];

function findBinary(name) {
  const pathDirs = String(process.env.PATH || '').split(path.delimiter).filter(Boolean);
  for (const dir of [...pathDirs, ...CALIBRE_SEARCH_DIRS]) {
    const candidate = path.join(dir, name);
    try {
      fs.accessSync(candidate, fs.constants.X_OK);
      return candidate;
    } catch {}
  }
  return null;
}

let _cachedStatus = null;
let _cachedStatusAt = 0;

function getCalibreStatus({ force = false } = {}) {
  if (!force && _cachedStatus && Date.now() - _cachedStatusAt < 30000) {
    return _cachedStatus;
  }
  const ebookConvert = findBinary('ebook-convert');
  const ebookMeta = findBinary('ebook-meta');
  const calibredb = findBinary('calibredb');
  const calibreServer = findBinary('calibre-server');

  let version = null;
  if (ebookConvert) {
    try {
      const out = execFileSync(ebookConvert, ['--version'], {
        encoding: 'utf8',
        timeout: 4000,
        stdio: ['ignore', 'pipe', 'ignore'],
      });
      const m = out.match(/calibre\s*\([^)]*?([\d.]+)\)/i) || out.match(/([\d]+\.[\d]+(?:\.[\d]+)?)/);
      version = m ? m[1] : out.trim().split('\n')[0];
    } catch {}
  }

  _cachedStatus = {
    installed: Boolean(ebookConvert || calibredb),
    version,
    binaries: {
      ebookConvert,
      ebookMeta,
      calibredb,
      calibreServer,
    },
    nativeEngine: {
      epub: true,
      pdf: true,
      amazonMobi: true,
      amazonAzw3Kf8: true,
      huffCdicDecompression: true,
      calibreSqliteDb: true,
      opds12: true,
      calibreAjaxApi: true,
    },
    convertTargets: ebookConvert ? SUPPORTED_CONVERT_FORMATS : ['epub', 'txt'],
    installHint: 'sudo apt-get install -y calibre',
  };
  _cachedStatusAt = Date.now();
  return _cachedStatus;
}

function execFileAsync(bin, args, opts = {}) {
  return new Promise((resolve, reject) => {
    execFile(bin, args, {
      timeout: opts.timeoutMs || 120000,
      maxBuffer: 16 * 1024 * 1024,
      env: { ...process.env, QT_QPA_PLATFORM: 'offscreen' },
    }, (err, stdout, stderr) => {
      if (err) {
        const msg = (stderr || stdout || err.message || '').toString().trim();
        return reject(new Error(msg || err.message));
      }
      resolve({ stdout: String(stdout || ''), stderr: String(stderr || '') });
    });
  });
}

// ── Minimal Pure-Node ZIP / EPUB 2.0 Writer (Zero-Dependency Fallback) ───────

const CRC32_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let i = 0; i < 256; i++) {
    let c = i;
    for (let k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    table[i] = c >>> 0;
  }
  return table;
})();

function crc32(buf) {
  let crc = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    crc = CRC32_TABLE[(crc ^ buf[i]) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function createZipBuffer(files) {
  const localParts = [];
  const cdParts = [];
  let offset = 0;

  for (const f of files) {
    const nameBuf = Buffer.from(f.name, 'utf8');
    const rawData = Buffer.isBuffer(f.data) ? f.data : Buffer.from(String(f.data || ''), 'utf8');
    const store = Boolean(f.store);
    const compData = store ? rawData : zlib.deflateRawSync(rawData);
    const method = store ? 0 : 8;
    const crc = crc32(rawData);

    const lh = Buffer.alloc(30);
    lh.writeUInt32LE(0x04034b50, 0);
    lh.writeUInt16LE(20, 4);
    lh.writeUInt16LE(0, 6);
    lh.writeUInt16LE(method, 8);
    lh.writeUInt16LE(0, 10);
    lh.writeUInt16LE(0, 12);
    lh.writeUInt32LE(crc, 14);
    lh.writeUInt32LE(compData.length, 18);
    lh.writeUInt32LE(rawData.length, 22);
    lh.writeUInt16LE(nameBuf.length, 26);
    lh.writeUInt16LE(0, 28);

    localParts.push(lh, nameBuf, compData);

    const cd = Buffer.alloc(46);
    cd.writeUInt32LE(0x02014b50, 0);
    cd.writeUInt16LE(20, 4);
    cd.writeUInt16LE(20, 6);
    cd.writeUInt16LE(0, 8);
    cd.writeUInt16LE(method, 10);
    cd.writeUInt16LE(0, 12);
    cd.writeUInt16LE(0, 14);
    cd.writeUInt32LE(crc, 16);
    cd.writeUInt32LE(compData.length, 20);
    cd.writeUInt32LE(rawData.length, 24);
    cd.writeUInt16LE(nameBuf.length, 28);
    cd.writeUInt16LE(0, 30);
    cd.writeUInt16LE(0, 32);
    cd.writeUInt16LE(0, 34);
    cd.writeUInt16LE(0, 36);
    cd.writeUInt32LE(0, 38);
    cd.writeUInt32LE(offset, 42);
    cdParts.push(cd, nameBuf);

    offset += 30 + nameBuf.length + compData.length;
  }

  const cdBuf = Buffer.concat(cdParts);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(0, 4);
  eocd.writeUInt16LE(0, 6);
  eocd.writeUInt16LE(files.length, 8);
  eocd.writeUInt16LE(files.length, 10);
  eocd.writeUInt32LE(cdBuf.length, 12);
  eocd.writeUInt32LE(offset, 16);
  eocd.writeUInt16LE(0, 20);

  return Buffer.concat([...localParts, cdBuf, eocd]);
}

function xmlEsc(str) {
  return String(str || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function buildNativeEpubFromSource(inputPath, { title, author } = {}) {
  const meta = formats.inspectBookFile(inputPath);
  const toc = formats.readBookToc(inputPath);
  if (!toc || !toc.chapterCount) {
    throw new Error(`Could not extract readable chapters from ${path.basename(inputPath)}`);
  }
  const bookTitle = title || meta.title || path.basename(inputPath, path.extname(inputPath));
  const bookAuthor = author || meta.author || 'Unknown Author';
  const uid = `urn:uuid:${crypto.randomUUID()}`;
  const cover = formats.extractBookCover(inputPath);

  const zipFiles = [
    { name: 'mimetype', data: 'application/epub+zip', store: true },
    {
      name: 'META-INF/container.xml',
      data: `<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>`,
    },
  ];

  const manifestItems = [
    `<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>`,
  ];
  const spineRefs = [];
  const navPoints = [];

  if (cover && cover.buffer) {
    const cExt = cover.mime === 'image/png' ? 'png' : 'jpg';
    zipFiles.push({ name: `OEBPS/cover.${cExt}`, data: cover.buffer });
    manifestItems.push(`<item id="cover-image" href="cover.${cExt}" media-type="${cover.mime}" properties="cover-image"/>`);
  }

  for (let i = 0; i < toc.chapterCount; i++) {
    const ch = formats.readBookChapter(inputPath, i);
    if (!ch) continue;
    const id = `ch_${i + 1}`;
    const href = `chapter_${i + 1}.xhtml`;
    const bodyText = xmlEsc(ch.text || '').split(/\n{2,}/).map(p => `<p>${p.replace(/\n/g, '<br/>')}</p>`).join('\n');
    const xhtml = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" lang="en">
<head><meta charset="utf-8"/><title>${xmlEsc(ch.title)}</title></head>
<body>
<h2>${xmlEsc(ch.title)}</h2>
${bodyText}
</body>
</html>`;
    zipFiles.push({ name: `OEBPS/${href}`, data: xhtml });
    manifestItems.push(`<item id="${id}" href="${href}" media-type="application/xhtml+xml"/>`);
    spineRefs.push(`<itemref idref="${id}"/>`);
    navPoints.push(`<navPoint id="nav_${i + 1}" playOrder="${i + 1}"><navLabel><text>${xmlEsc(ch.title)}</text></navLabel><content src="${href}"/></navPoint>`);
  }

  zipFiles.push({
    name: 'OEBPS/content.opf',
    data: `<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="BookId" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>${xmlEsc(bookTitle)}</dc:title>
    <dc:creator>${xmlEsc(bookAuthor)}</dc:creator>
    <dc:language>en</dc:language>
    <dc:identifier id="BookId">${uid}</dc:identifier>
    ${cover ? '<meta name="cover" content="cover-image"/>' : ''}
  </metadata>
  <manifest>
    ${manifestItems.join('\n    ')}
  </manifest>
  <spine toc="ncx">
    ${spineRefs.join('\n    ')}
  </spine>
</package>`,
  });

  zipFiles.push({
    name: 'OEBPS/toc.ncx',
    data: `<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="${uid}"/></head>
  <docTitle><text>${xmlEsc(bookTitle)}</text></docTitle>
  <navMap>
    ${navPoints.join('\n    ')}
  </navMap>
</ncx>`,
  });

  return createZipBuffer(zipFiles);
}

// ── Book Format Conversion (`ebook-convert` + Native Fallback) ───────────────

async function convertBookFormat({
  inputPath,
  targetFormat = 'epub',
  outputDir = null,
  title = '',
  author = '',
  timeoutMs = 180000,
} = {}) {
  if (!inputPath || !fs.existsSync(inputPath)) {
    throw new Error(`Source book file not found: ${inputPath}`);
  }
  const fmt = String(targetFormat || 'epub').toLowerCase().replace(/^\./, '');
  if (!SUPPORTED_CONVERT_FORMATS.includes(fmt)) {
    throw new Error(`Unsupported target format "${fmt}". Supported: ${SUPPORTED_CONVERT_FORMATS.join(', ')}`);
  }

  const destDir = outputDir || path.dirname(inputPath);
  fs.mkdirSync(destDir, { recursive: true });
  const stem = path.basename(inputPath, path.extname(inputPath));
  const outputPath = path.join(destDir, `${stem}.${fmt}`);

  if (path.resolve(inputPath) === path.resolve(outputPath)) {
    return { ok: true, outputPath, engine: 'existing', sizeBytes: fs.statSync(outputPath).size };
  }

  const status = getCalibreStatus();
  if (status.binaries.ebookConvert) {
    const args = [inputPath, outputPath];
    if (title) args.push('--title', title);
    if (author) args.push('--authors', author);
    await execFileAsync(status.binaries.ebookConvert, args, { timeoutMs });
    if (fs.existsSync(outputPath) && fs.statSync(outputPath).size > 0) {
      return {
        ok: true,
        outputPath,
        format: fmt.toUpperCase(),
        engine: `calibre (${status.version || 'ebook-convert'})`,
        sizeBytes: fs.statSync(outputPath).size,
      };
    }
  }

  // Pure-Node fallback for EPUB and TXT!
  if (fmt === 'epub') {
    const epubBuf = buildNativeEpubFromSource(inputPath, { title, author });
    fs.writeFileSync(outputPath, epubBuf);
    return {
      ok: true,
      outputPath,
      format: 'EPUB',
      engine: 'robos-native-epub-builder',
      sizeBytes: epubBuf.length,
    };
  }
  if (fmt === 'txt') {
    const toc = formats.readBookToc(inputPath);
    if (!toc || !toc.chapterCount) throw new Error('Cannot extract text without Calibre ebook-convert');
    const parts = [];
    for (let i = 0; i < toc.chapterCount; i++) {
      const ch = formats.readBookChapter(inputPath, i);
      if (ch?.text) parts.push(`=== ${ch.title} ===\n\n${ch.text}`);
    }
    fs.writeFileSync(outputPath, parts.join('\n\n\n'), 'utf8');
    return {
      ok: true,
      outputPath,
      format: 'TXT',
      engine: 'robos-native-text-extractor',
      sizeBytes: fs.statSync(outputPath).size,
    };
  }

  throw new Error(`Calibre ebook-convert is required to convert to .${fmt} (${status.installHint})`);
}

// ── Calibre `ebook-meta` CLI Wrapper ─────────────────────────────────────────

async function readMetadataViaCalibre(filePath) {
  const status = getCalibreStatus();
  if (!status.binaries.ebookMeta) {
    return formats.inspectBookFile(filePath);
  }
  const { stdout } = await execFileAsync(status.binaries.ebookMeta, [filePath], { timeoutMs: 15000 });
  const parsed = {};
  for (const line of stdout.split('\n')) {
    const idx = line.indexOf(':');
    if (idx <= 0) continue;
    const k = line.slice(0, idx).trim().toLowerCase();
    const v = line.slice(idx + 1).trim();
    if (!v) continue;
    if (k === 'title') parsed.title = v;
    else if (k.startsWith('author')) parsed.author = v.replace(/\s*\[[^\]]+\]\s*$/, '').trim();
    else if (k === 'publisher') parsed.publisher = v;
    else if (k === 'tags') parsed.tags = v.split(',').map(s => s.trim()).filter(Boolean);
    else if (k === 'series') parsed.series = v.replace(/\s*#\d+.*$/, '').trim();
    else if (k === 'published') {
      const ym = v.match(/\b(18\d\d|19\d\d|20\d\d)\b/);
      if (ym) parsed.year = Number(ym[1]);
    } else if (k === 'comments') parsed.overview = v;
  }
  return { ...formats.inspectBookFile(filePath), ...parsed };
}

async function writeMetadataViaCalibre(filePath, { title, author, series, seriesIndex, publisher, tags, comments, coverPath } = {}) {
  const status = getCalibreStatus();
  if (!status.binaries.ebookMeta) {
    throw new Error(`ebook-meta binary not installed (${status.installHint})`);
  }
  const args = [filePath];
  if (title) args.push('--title', String(title));
  if (author) args.push('--authors', String(author));
  if (series) args.push('--series', String(series));
  if (seriesIndex !== undefined && seriesIndex !== null && seriesIndex !== '') args.push('--index', String(seriesIndex));
  if (publisher) args.push('--publisher', String(publisher));
  if (Array.isArray(tags) && tags.length) args.push('--tags', tags.join(','));
  if (comments) args.push('--comments', String(comments));
  if (coverPath && fs.existsSync(coverPath)) args.push('--cover', coverPath);
  await execFileAsync(status.binaries.ebookMeta, args, { timeoutMs: 30000 });
  return { ok: true, updated: await readMetadataViaCalibre(filePath) };
}

// ── Calibre SQLite `metadata.db` Reader (Zero-Lock Read Mode) ────────────────

function querySqliteJson(dbPath, sql) {
  // Prefer Node 22 built-in node:sqlite DatabaseSync
  try {
    const { DatabaseSync } = require('node:sqlite');
    const db = new DatabaseSync(dbPath, { open: true, readOnly: true });
    try {
      return db.prepare(sql).all();
    } finally {
      db.close();
    }
  } catch {}

  // Fallback to sqlite3 -json CLI
  const sqliteBin = findBinary('sqlite3');
  if (sqliteBin) {
    const out = execFileSync(sqliteBin, ['-readonly', '-json', dbPath, sql], {
      encoding: 'utf8',
      timeout: 10000,
      maxBuffer: 32 * 1024 * 1024,
    });
    return out.trim() ? JSON.parse(out) : [];
  }

  // Fallback to python3 sqlite3 stdlib
  const pyOut = execFileSync('python3', [
    '-c',
    'import json, sqlite3, sys; con = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True); con.row_factory = sqlite3.Row; print(json.dumps([dict(r) for r in con.execute(sys.argv[2])]))',
    dbPath,
    sql,
  ], { encoding: 'utf8', timeout: 10000, maxBuffer: 32 * 1024 * 1024 });
  return pyOut.trim() ? JSON.parse(pyOut) : [];
}

function readCalibreLibraryDb(libraryRoot) {
  const dbPath = libraryRoot.endsWith('metadata.db')
    ? libraryRoot
    : path.join(libraryRoot, 'metadata.db');
  const rootDir = path.dirname(dbPath);
  if (!fs.existsSync(dbPath)) {
    throw new Error(`No Calibre metadata.db found at ${dbPath}`);
  }

  const rows = querySqliteJson(dbPath, `
    SELECT
      b.id AS calibre_id,
      b.title AS title,
      b.path AS rel_path,
      b.series_index AS series_index,
      b.pubdate AS pubdate,
      b.has_cover AS has_cover,
      (SELECT GROUP_CONCAT(a.name, ', ')
       FROM books_authors_link bal JOIN authors a ON a.id = bal.author
       WHERE bal.book = b.id) AS authors,
      (SELECT s.name
       FROM books_series_link bsl JOIN series s ON s.id = bsl.series
       WHERE bsl.book = b.id LIMIT 1) AS series_name,
      (SELECT GROUP_CONCAT(t.name, ', ')
       FROM books_tags_link btl JOIN tags t ON t.id = btl.tag
       WHERE btl.book = b.id) AS tags,
      (SELECT c.text FROM comments c WHERE c.book = b.id LIMIT 1) AS comments,
      (SELECT p.name
       FROM books_publishers_link bpl JOIN publishers p ON p.id = bpl.publisher
       WHERE bpl.book = b.id LIMIT 1) AS publisher
    FROM books b
    ORDER BY b.id DESC
  `);

  const formatRows = querySqliteJson(dbPath, `SELECT book, format, name FROM data`);
  const formatsByBook = new Map();
  for (const fr of formatRows) {
    if (!formatsByBook.has(fr.book)) formatsByBook.set(fr.book, []);
    formatsByBook.get(fr.book).push(fr);
  }

  const books = [];
  for (const row of rows) {
    const bookDir = path.join(rootDir, row.rel_path || '');
    const dataEntries = formatsByBook.get(row.calibre_id) || [];
    // Prefer EPUB -> AZW3 -> PDF -> MOBI -> first available
    const order = ['EPUB', 'AZW3', 'PDF', 'MOBI', 'AZW', 'CBZ', 'FB2', 'M4B', 'TXT'];
    dataEntries.sort((a, b) => {
      const ia = order.indexOf(String(a.format).toUpperCase());
      const ib = order.indexOf(String(b.format).toUpperCase());
      return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib);
    });

    for (const d of dataEntries) {
      const ext = `.${String(d.format || '').toLowerCase()}`;
      const filePath = path.join(bookDir, `${d.name}${ext}`);
      if (!fs.existsSync(filePath)) continue;
      const stat = fs.statSync(filePath);
      const coverCandidate = path.join(bookDir, 'cover.jpg');
      const hasCoverFile = fs.existsSync(coverCandidate);
      const ym = String(row.pubdate || '').match(/\b(18\d\d|19\d\d|20\d\d)\b/);
      const year = ym && Number(ym[1]) > 101 ? Number(ym[1]) : null;
      const tags = row.tags ? String(row.tags).split(',').map(s => s.trim()).filter(Boolean) : [];
      const overview = row.comments
        ? String(row.comments).replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim()
        : '';

      books.push({
        calibreId: row.calibre_id,
        filePath,
        ext,
        mimeType: formats.MIME_BY_BOOK_EXT[ext] || 'application/octet-stream',
        sizeBytes: stat.size,
        mtimeMs: stat.mtimeMs,
        mediaType: 'book',
        title: row.title || d.name,
        author: row.authors || 'Unknown Author',
        artist: row.authors || 'Unknown Author',
        album: row.series_name || 'Calibre Library',
        series: row.series_name || '',
        seriesIndex: row.series_index != null ? Number(row.series_index) : null,
        bookFormat: ext.slice(1).toUpperCase(),
        formatFamily: formats.formatFamilyOf(ext),
        availableFormats: dataEntries.map(x => String(x.format).toUpperCase()),
        publisher: row.publisher || '',
        overview: overview || `${ext.slice(1).toUpperCase()} book in Calibre Library.`,
        genre: tags[0] || formats.inferBookGenre(row.title || '', row.authors || ''),
        genres: tags.length ? tags : ['Books'],
        year,
        sidecarArt: hasCoverFile ? coverCandidate : null,
        hasEmbeddedArt: hasCoverFile || Boolean(row.has_cover),
        readableInApp: true,
      });
      break; // Primary format entry representing the book, with availableFormats attached
    }
  }
  return { rootDir, dbPath, count: books.length, books };
}

async function runCalibredb(libraryPath, args = []) {
  const status = getCalibreStatus();
  if (!status.binaries.calibredb) {
    throw new Error(`calibredb is not installed (${status.installHint})`);
  }
  const fullArgs = ['--with-library', libraryPath, ...args];
  return execFileAsync(status.binaries.calibredb, fullArgs, { timeoutMs: 45000 });
}

// ── Open Library CC0 Metadata & Cover Lookup ─────────────────────────────────

function httpGetBuffer(url, timeoutMs = 8000, redirects = 3) {
  return new Promise((resolve, reject) => {
    const u = new URL(url);
    const mod = u.protocol === 'https:' ? https : http;
    const req = mod.get(url, {
      timeout: timeoutMs,
      headers: { 'User-Agent': 'RobOS-eReader/1.0 (Open-Source Book Manager)' },
    }, (res) => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location && redirects > 0) {
        res.resume();
        const nextUrl = new URL(res.headers.location, url).href;
        return resolve(httpGetBuffer(nextUrl, timeoutMs, redirects - 1));
      }
      if (res.statusCode >= 400) {
        res.resume();
        return reject(new Error(`HTTP ${res.statusCode} from ${url}`));
      }
      const chunks = [];
      res.on('data', c => chunks.push(c));
      res.on('end', () => resolve({ buffer: Buffer.concat(chunks), headers: res.headers }));
    });
    req.on('timeout', () => { req.destroy(); reject(new Error(`Timed out: ${url}`)); });
    req.on('error', reject);
  });
}

async function fetchOpenLibraryMetadata({ title, author = '', isbn = '' } = {}) {
  const params = new URLSearchParams();
  if (isbn) params.set('isbn', String(isbn).replace(/[^0-9Xx]/g, ''));
  else {
    if (title) params.set('title', String(title));
    if (author && author !== 'Unknown Author') params.set('author', String(author).split(',')[0]);
  }
  params.set('limit', '5');
  const url = `https://openlibrary.org/search.json?${params.toString()}`;
  const { buffer } = await httpGetBuffer(url, 8000);
  const data = JSON.parse(buffer.toString('utf8'));
  const docs = Array.isArray(data.docs) ? data.docs : [];
  return docs.map(d => ({
    key: d.key,
    title: d.title || '',
    author: Array.isArray(d.author_name) ? d.author_name.join(', ') : '',
    year: d.first_publish_year || null,
    isbn: Array.isArray(d.isbn) ? d.isbn[0] : '',
    publisher: Array.isArray(d.publisher) ? d.publisher[0] : '',
    subjects: Array.isArray(d.subject) ? d.subject.slice(0, 6) : [],
    coverUrl: d.cover_i ? `https://covers.openlibrary.org/b/id/${d.cover_i}-L.jpg` : null,
  }));
}

// ── Remote Calibre Content Server & OPDS 1.2 Client ──────────────────────────

async function fetchCalibreRemoteCatalog(serverUrl, { timeoutMs = 12000 } = {}) {
  const base = String(serverUrl || '').replace(/\/+$/, '');
  // Try Calibre Content Server /ajax/books (or /calibre/ajax/books on RobOS Server)
  for (const prefix of ['', '/calibre']) {
    try {
      const { buffer } = await httpGetBuffer(`${base}${prefix}/ajax/books`, timeoutMs);
      const map = JSON.parse(buffer.toString('utf8'));
      if (map && typeof map === 'object' && !Array.isArray(map)) {
        const books = Object.entries(map).map(([id, b]) => {
          const fmts = Array.isArray(b.formats) ? b.formats : ['epub'];
          const primaryFmt = fmts.find(f => /^epub$/i.test(f)) || fmts[0] || 'epub';
          const ext = `.${String(primaryFmt).toLowerCase()}`;
          return {
            id: `cal_${crypto.createHash('sha1').update(`${base}:${id}`).digest('hex').slice(0, 14)}`,
            remoteId: String(id),
            title: b.title || 'Untitled Book',
            author: Array.isArray(b.authors) ? b.authors.join(', ') : (b.author || 'Unknown Author'),
            artist: Array.isArray(b.authors) ? b.authors.join(', ') : (b.author || 'Unknown Author'),
            series: b.series || '',
            seriesIndex: b.series_index != null ? Number(b.series_index) : null,
            album: b.series || 'Calibre Server',
            bookFormat: primaryFmt.toUpperCase(),
            formatFamily: formats.formatFamilyOf(ext),
            ext,
            year: b.pubdate ? (Number((String(b.pubdate).match(/\b(18\d\d|19\d\d|20\d\d)\b/) || [])[1]) || null) : null,
            overview: b.comments ? String(b.comments).replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim() : '',
            genre: Array.isArray(b.tags) && b.tags[0] ? b.tags[0] : 'Books',
            genres: Array.isArray(b.tags) && b.tags.length ? b.tags : ['Books'],
            artUrl: b.cover ? (b.cover.startsWith('http') ? b.cover : `${base}${b.cover}`) : `${base}${prefix}/get/cover/${encodeURIComponent(id)}`,
            streamUrl: `${base}${prefix}/get/${encodeURIComponent(primaryFmt.toLowerCase())}/${encodeURIComponent(id)}`,
            downloadUrl: `${base}${prefix}/get/${encodeURIComponent(primaryFmt.toLowerCase())}/${encodeURIComponent(id)}`,
            calibreServer: { endpoint: base, bookId: String(id), formats: fmts },
          };
        });
        return { ok: true, protocol: 'calibre-ajax', endpoint: base, books };
      }
    } catch {}
  }

  // Fallback to OPDS 1.2 Atom XML feed (/opds or /opds/books)
  for (const suffix of ['/opds/books', '/opds', '']) {
    try {
      const { buffer } = await httpGetBuffer(`${base}${suffix}`, timeoutMs);
      const xml = buffer.toString('utf8');
      if (!/<feed\b/i.test(xml)) continue;
      const entries = [...xml.matchAll(/<entry\b[^>]*>([\s\S]*?)<\/entry>/gi)].map(m => m[1]);
      const books = [];
      for (const entry of entries) {
        const acqLink = entry.match(/<link[^>]+rel=["']http:\/\/opds-spec\.org\/acquisition[^"']*["'][^>]*>/i)?.[0]
          || entry.match(/<link[^>]+type=["']application\/(?:epub\+zip|pdf|x-mobipocket-ebook|vnd\.amazon\.ebook)[^"']*["'][^>]*>/i)?.[0];
        if (!acqLink) continue;
        const href = acqLink.match(/\bhref=["']([^"']+)["']/i)?.[1];
        const type = acqLink.match(/\btype=["']([^"']+)["']/i)?.[1] || 'application/epub+zip';
        if (!href) continue;
        const fullHref = new URL(href, `${base}/`).href;
        const imgLink = entry.match(/<link[^>]+rel=["']http:\/\/opds-spec\.org\/image[^"']*["'][^>]*>/i)?.[0];
        const imgHref = imgLink?.match(/\bhref=["']([^"']+)["']/i)?.[1];
        const title = (entry.match(/<title[^>]*>([\s\S]*?)<\/title>/i)?.[1] || 'Untitled').replace(/<[^>]+>/g, '').trim();
        const author = (entry.match(/<author>[\s\S]*?<name[^>]*>([\s\S]*?)<\/name>[\s\S]*?<\/author>/i)?.[1] || 'Unknown Author').trim();
        const summary = (entry.match(/<(?:summary|content)[^>]*>([\s\S]*?)<\/(?:summary|content)>/i)?.[1] || '').replace(/<[^>]+>/g, ' ').trim();
        const ext = /pdf/i.test(type) ? '.pdf' : /mobi/i.test(type) ? '.mobi' : /amazon/i.test(type) ? '.azw3' : '.epub';
        books.push({
          id: `opds_${crypto.createHash('sha1').update(fullHref).digest('hex').slice(0, 14)}`,
          title,
          author,
          artist: author,
          album: 'OPDS Catalog',
          bookFormat: ext.slice(1).toUpperCase(),
          formatFamily: formats.formatFamilyOf(ext),
          ext,
          overview: summary,
          genre: 'Books',
          genres: ['Books'],
          artUrl: imgHref ? new URL(imgHref, `${base}/`).href : null,
          streamUrl: fullHref,
          downloadUrl: fullHref,
          calibreServer: { endpoint: base, opds: true },
        });
      }
      if (books.length) return { ok: true, protocol: 'opds', endpoint: base, books };
    } catch {}
  }

  throw new Error(`Could not find a Calibre Content Server (/ajax/books) or OPDS feed (/opds) at ${base}`);
}

// ── Calibre Content Server (`/calibre/ajax/*`) + OPDS 1.2 Server Handler ─────

function toCalibreBookRecord(item, baseUrl) {
  const fmt = String(item.bookFormat || item.ext || 'epub').replace(/^\./, '').toLowerCase();
  const fmts = Array.from(new Set([fmt, 'epub'])).map(s => s.toUpperCase());
  return {
    application_id: item.id,
    title: item.title || 'Untitled',
    authors: String(item.author || item.artist || 'Unknown Author').split(',').map(s => s.trim()).filter(Boolean),
    author_sort: item.author || item.artist || 'Unknown Author',
    series: item.series || null,
    series_index: item.seriesIndex ?? null,
    publisher: item.publisher || 'RobOS Library',
    pubdate: item.year ? `${item.year}-01-01T00:00:00+00:00` : null,
    comments: item.overview || '',
    tags: Array.isArray(item.genres) ? item.genres : (item.genre ? [item.genre] : ['Books']),
    formats: fmts,
    main_format: { [fmt]: `${baseUrl}/calibre/get/${fmt}/${encodeURIComponent(item.id)}` },
    format_sizes: { [fmt.toUpperCase()]: Number(item.sizeBytes) || 0 },
    cover: `${baseUrl}/calibre/get/cover/${encodeURIComponent(item.id)}`,
    thumbnail: `${baseUrl}/calibre/get/thumb/${encodeURIComponent(item.id)}`,
    last_modified: item.addedAt || new Date().toISOString(),
  };
}

function renderOpdsFeedXml({ id, title, baseUrl, entriesXml }) {
  const updated = new Date().toISOString();
  return `<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:dc="http://purl.org/dc/terms/" xmlns:opds="http://opds-spec.org/2010/catalog">
  <id>${xmlEsc(id)}</id>
  <title>${xmlEsc(title)}</title>
  <updated>${updated}</updated>
  <author><name>RobOS eReader &amp; Calibre Server</name></author>
  <link rel="start" href="${baseUrl}/opds" type="application/atom+xml;profile=opds-catalog;kind=navigation"/>
  <link rel="search" href="${baseUrl}/opds/opensearch.xml" type="application/opensearchdescription+xml"/>
${entriesXml}
</feed>`;
}

function renderOpdsBookEntry(item, baseUrl) {
  const ext = String(item.ext || '.epub').toLowerCase();
  const mime = formats.MIME_BY_BOOK_EXT[ext] || 'application/epub+zip';
  const updated = item.addedAt || new Date().toISOString();
  const extraEpubLink = ext !== '.epub' && ext !== '.pdf'
    ? `\n    <link rel="http://opds-spec.org/acquisition" href="${baseUrl}/calibre/get/epub/${encodeURIComponent(item.id)}" type="application/epub+zip" title="Convert to EPUB"/>`
    : '';
  return `  <entry>
    <title>${xmlEsc(item.title)}</title>
    <id>urn:robos:book:${xmlEsc(item.id)}</id>
    <updated>${xmlEsc(updated)}</updated>
    <author><name>${xmlEsc(item.author || item.artist || 'Unknown Author')}</name></author>
    ${item.genre ? `<category term="${xmlEsc(item.genre)}" label="${xmlEsc(item.genre)}"/>` : ''}
    <summary type="text">${xmlEsc(item.overview || '')}</summary>
    <link rel="http://opds-spec.org/image" href="${baseUrl}/api/art/${encodeURIComponent(item.id)}.jpg" type="image/jpeg"/>
    <link rel="http://opds-spec.org/image/thumbnail" href="${baseUrl}/api/art/${encodeURIComponent(item.id)}.jpg" type="image/jpeg"/>
    <link rel="http://opds-spec.org/acquisition" href="${baseUrl}/download/${encodeURIComponent(item.id)}${ext}" type="${mime}" title="${xmlEsc(item.bookFormat || ext.slice(1).toUpperCase())}"/>${extraEpubLink}
  </entry>`;
}

async function handleCalibreAndOpdsRequest(req, res, {
  pathname,
  url,
  baseUrl,
  getBooks,
  getBookById,
  serveCover,
  streamFile,
  convertCacheDir,
}) {
  const sendJson = (status, obj) => {
    const body = JSON.stringify(obj);
    res.writeHead(status, {
      'Content-Type': 'application/json; charset=utf-8',
      'Content-Length': Buffer.byteLength(body),
      'Access-Control-Allow-Origin': '*',
    });
    res.end(body);
  };
  const sendXml = (status, xml, contentType = 'application/atom+xml;profile=opds-catalog;charset=utf-8') => {
    res.writeHead(status, {
      'Content-Type': contentType,
      'Content-Length': Buffer.byteLength(xml),
      'Access-Control-Allow-Origin': '*',
    });
    res.end(xml);
  };

  // Normalize /ajax/* as alias for /calibre/ajax/*
  const normPath = pathname.startsWith('/ajax/') || pathname.startsWith('/get/')
    ? `/calibre${pathname}`
    : pathname;

  if (req.method === 'GET' && normPath === '/calibre/ajax/library-info') {
    const books = getBooks();
    return sendJson(200, {
      library_map: { robos_books: 'RobOS Books & Calibre Library' },
      default_library: 'robos_books',
      total_books: books.length,
      calibre_sdk: getCalibreStatus(),
    });
  }

  if (req.method === 'GET' && (normPath === '/calibre/ajax/books' || normPath === '/calibre/ajax/books/robos_books')) {
    const books = getBooks();
    const out = {};
    for (const b of books) out[b.id] = toCalibreBookRecord(b, baseUrl);
    return sendJson(200, out);
  }

  if (req.method === 'GET' && normPath.startsWith('/calibre/ajax/book/')) {
    const id = decodeURIComponent(normPath.slice('/calibre/ajax/book/'.length).split('/')[0]);
    const item = getBookById(id);
    if (!item) return sendJson(404, { error: 'Book not found' });
    return sendJson(200, toCalibreBookRecord(item, baseUrl));
  }

  if (req.method === 'GET' && normPath.startsWith('/calibre/ajax/search')) {
    const q = (url.searchParams.get('query') || url.searchParams.get('q') || '').trim().toLowerCase();
    const limit = Math.max(1, Math.min(500, Number(url.searchParams.get('num') || 100)));
    const offset = Math.max(0, Number(url.searchParams.get('offset') || 0));
    let books = getBooks();
    if (q) {
      books = books.filter(b => `${b.title} ${b.author || b.artist} ${b.series || ''} ${b.genre || ''} ${b.bookFormat || ''}`.toLowerCase().includes(q));
    }
    return sendJson(200, {
      total_num: books.length,
      offset,
      num: limit,
      book_ids: books.slice(offset, offset + limit).map(b => b.id),
    });
  }

  if (req.method === 'GET' && normPath.startsWith('/calibre/ajax/categories')) {
    const books = getBooks();
    const authors = new Map();
    const series = new Map();
    const fmts = new Map();
    for (const b of books) {
      const a = b.author || b.artist || 'Unknown Author';
      authors.set(a, (authors.get(a) || 0) + 1);
      if (b.series) series.set(b.series, (series.get(b.series) || 0) + 1);
      const f = b.bookFormat || 'EPUB';
      fmts.set(f, (fmts.get(f) || 0) + 1);
    }
    return sendJson(200, {
      authors: [...authors.entries()].map(([name, count]) => ({ name, count })),
      series: [...series.entries()].map(([name, count]) => ({ name, count })),
      formats: [...fmts.entries()].map(([name, count]) => ({ name, count })),
    });
  }

  if ((req.method === 'GET' || req.method === 'HEAD') && normPath.startsWith('/calibre/get/')) {
    const parts = normPath.slice('/calibre/get/'.length).split('/').filter(Boolean);
    const what = String(parts[0] || '').toLowerCase();
    const id = decodeURIComponent(String(parts[1] || '').replace(/\.[a-z0-9]+$/i, ''));
    const item = getBookById(id);
    if (!item) return sendJson(404, { error: 'Book not found' });

    if (what === 'cover' || what === 'thumb') {
      await serveCover(res, item);
      return true;
    }

    const itemExt = String(item.ext || '').replace(/^\./, '').toLowerCase();
    if (what === itemExt || !what) {
      streamFile(req, res, item.filePath, item.mimeType || formats.MIME_BY_BOOK_EXT[`.${itemExt}`], {
        downloadName: path.basename(item.filePath),
      });
      return true;
    }

    // On-the-fly Calibre format conversion (e.g., AZW3/MOBI -> EPUB)!
    const cacheDir = convertCacheDir || path.join(os.tmpdir(), 'robos-calibre-conversions');
    fs.mkdirSync(cacheDir, { recursive: true });
    const convFile = path.join(cacheDir, `${item.id}.${what}`);
    if (!fs.existsSync(convFile)) {
      const converted = await convertBookFormat({
        inputPath: item.filePath,
        targetFormat: what,
        outputDir: cacheDir,
        title: item.title,
        author: item.author || item.artist,
      });
      if (converted.outputPath !== convFile && fs.existsSync(converted.outputPath)) {
        fs.renameSync(converted.outputPath, convFile);
      }
    }
    streamFile(req, res, convFile, formats.MIME_BY_BOOK_EXT[`.${what}`] || 'application/octet-stream', {
      downloadName: `${path.basename(item.filePath, path.extname(item.filePath))}.${what}`,
    });
    return true;
  }

  // ── OPDS 1.2 Feeds (/opds*) ────────────────────────────────────────────────
  if (req.method === 'GET' && pathname === '/opds/opensearch.xml') {
    const xml = `<?xml version="1.0" encoding="UTF-8"?>
<OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
  <ShortName>RobOS Books</ShortName>
  <Description>Search RobOS eReader &amp; Calibre Book Catalog</Description>
  <Url type="application/atom+xml;profile=opds-catalog;kind=acquisition" template="${baseUrl}/opds/search?q={searchTerms}"/>
</OpenSearchDescription>`;
    return sendXml(200, xml, 'application/opensearchdescription+xml; charset=utf-8');
  }

  if (req.method === 'GET' && (pathname === '/opds' || pathname === '/opds/')) {
    const books = getBooks();
    const navEntries = [
      { id: 'all', title: `All Books (${books.length})`, href: `${baseUrl}/opds/books`, desc: 'Complete eBook, PDF & Amazon Kindle catalog' },
      { id: 'recent', title: 'Recently Added', href: `${baseUrl}/opds/recent`, desc: 'Newest additions to your library' },
      { id: 'authors', title: 'By Author', href: `${baseUrl}/opds/authors`, desc: 'Browse books grouped by author' },
      { id: 'series', title: 'By Series', href: `${baseUrl}/opds/series`, desc: 'Browse book series in reading order' },
    ].map(n => `  <entry>
    <title>${xmlEsc(n.title)}</title>
    <id>urn:robos:opds:nav:${n.id}</id>
    <updated>${new Date().toISOString()}</updated>
    <content type="text">${xmlEsc(n.desc)}</content>
    <link rel="subsection" href="${n.href}" type="application/atom+xml;profile=opds-catalog;kind=acquisition"/>
  </entry>`).join('\n');
    return sendXml(200, renderOpdsFeedXml({ id: 'urn:robos:opds:root', title: 'RobOS eReader & Calibre OPDS Catalog', baseUrl, entriesXml: navEntries }));
  }

  if (req.method === 'GET' && pathname.startsWith('/opds/')) {
    const sub = pathname.slice('/opds/'.length).replace(/\/+$/, '');
    let books = getBooks().slice();

    if (sub === 'recent') {
      books.sort((a, b) => (b.mtimeMs || 0) - (a.mtimeMs || 0));
      books = books.slice(0, 100);
      return sendXml(200, renderOpdsFeedXml({
        id: 'urn:robos:opds:recent',
        title: 'Recently Added Books',
        baseUrl,
        entriesXml: books.map(b => renderOpdsBookEntry(b, baseUrl)).join('\n'),
      }));
    }

    if (sub === 'search') {
      const q = (url.searchParams.get('q') || '').trim().toLowerCase();
      if (q) {
        books = books.filter(b => `${b.title} ${b.author || b.artist} ${b.series || ''} ${b.bookFormat || ''}`.toLowerCase().includes(q));
      }
      return sendXml(200, renderOpdsFeedXml({
        id: 'urn:robos:opds:search',
        title: q ? `Search: ${q}` : 'All Books',
        baseUrl,
        entriesXml: books.slice(0, 200).map(b => renderOpdsBookEntry(b, baseUrl)).join('\n'),
      }));
    }

    if (sub === 'authors' && !url.searchParams.get('author')) {
      const byAuthor = new Map();
      for (const b of books) {
        const a = b.author || b.artist || 'Unknown Author';
        byAuthor.set(a, (byAuthor.get(a) || 0) + 1);
      }
      const entriesXml = [...byAuthor.entries()].sort((a, b) => a[0].localeCompare(b[0])).map(([a, cnt]) => `  <entry>
    <title>${xmlEsc(a)} (${cnt})</title>
    <id>urn:robos:opds:author:${xmlEsc(a)}</id>
    <updated>${new Date().toISOString()}</updated>
    <content type="text">${cnt} book${cnt === 1 ? '' : 's'} by ${xmlEsc(a)}</content>
    <link rel="subsection" href="${baseUrl}/opds/authors?author=${encodeURIComponent(a)}" type="application/atom+xml;profile=opds-catalog;kind=acquisition"/>
  </entry>`).join('\n');
      return sendXml(200, renderOpdsFeedXml({ id: 'urn:robos:opds:authors', title: 'Authors', baseUrl, entriesXml }));
    }

    if (sub === 'series' && !url.searchParams.get('series')) {
      const bySeries = new Map();
      for (const b of books) {
        if (b.series) bySeries.set(b.series, (bySeries.get(b.series) || 0) + 1);
      }
      const entriesXml = [...bySeries.entries()].sort((a, b) => a[0].localeCompare(b[0])).map(([s, cnt]) => `  <entry>
    <title>${xmlEsc(s)} (${cnt})</title>
    <id>urn:robos:opds:series:${xmlEsc(s)}</id>
    <updated>${new Date().toISOString()}</updated>
    <content type="text">${cnt} book${cnt === 1 ? '' : 's'} in ${xmlEsc(s)}</content>
    <link rel="subsection" href="${baseUrl}/opds/series?series=${encodeURIComponent(s)}" type="application/atom+xml;profile=opds-catalog;kind=acquisition"/>
  </entry>`).join('\n');
      return sendXml(200, renderOpdsFeedXml({ id: 'urn:robos:opds:series', title: 'Book Series', baseUrl, entriesXml }));
    }

    const authorFilter = url.searchParams.get('author');
    const seriesFilter = url.searchParams.get('series');
    if (authorFilter) books = books.filter(b => (b.author || b.artist) === authorFilter);
    if (seriesFilter) {
      books = books.filter(b => b.series === seriesFilter)
        .sort((a, b) => (a.seriesIndex ?? 999) - (b.seriesIndex ?? 999));
    }

    return sendXml(200, renderOpdsFeedXml({
      id: `urn:robos:opds:${sub}`,
      title: authorFilter || seriesFilter || 'All Books',
      baseUrl,
      entriesXml: books.slice(0, 500).map(b => renderOpdsBookEntry(b, baseUrl)).join('\n'),
    }));
  }

  return false;
}

module.exports = {
  SUPPORTED_CONVERT_FORMATS,
  getCalibreStatus,
  buildNativeEpubFromSource,
  convertBookFormat,
  readMetadataViaCalibre,
  writeMetadataViaCalibre,
  readCalibreLibraryDb,
  runCalibredb,
  fetchOpenLibraryMetadata,
  fetchCalibreRemoteCatalog,
  handleCalibreAndOpdsRequest,
};
