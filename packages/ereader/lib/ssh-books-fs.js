'use strict';

/**
 * RobOS eReader — Local & Remote (`host:/path`, e.g. `192.168.1.25:/downloads/books`)
 * Filesystem Scanner & On-Demand Book Cache
 */

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFile, spawn } = require('node:child_process');
const formats = require('./ebook-formats');
const calibreSdk = require('./calibre-sdk');

const SSH_SPEC_RE = /^(?:([a-zA-Z0-9._-]+)@)?([a-zA-Z0-9.-]+):(\/.+)$/;

function getLocalIpv4Set() {
  const set = new Set(['127.0.0.1', 'localhost', os.hostname()]);
  const ifaces = os.networkInterfaces();
  for (const list of Object.values(ifaces)) {
    for (const iface of list || []) {
      if (iface.address) set.add(iface.address);
    }
  }
  return set;
}

function parseFolderSpec(rawSpec) {
  const s = String(rawSpec || '').trim();
  if (!s) throw new Error('Folder path is required');

  // Check ssh://[user@]host/path
  if (/^sftp:\/\/|^ssh:\/\//i.test(s)) {
    const u = new URL(s);
    const host = u.hostname;
    const user = u.username || '';
    const remotePath = decodeURIComponent(u.pathname || '/');
    if (getLocalIpv4Set().has(host) && fs.existsSync(remotePath)) {
      return { kind: 'local', path: path.resolve(remotePath) };
    }
    return {
      kind: 'ssh',
      user,
      host,
      remotePath,
      spec: `${user ? `${user}@` : ''}${host}:${remotePath}`,
    };
  }

  // Check [user@]192.168.1.25:/downloads/books
  const m = s.match(SSH_SPEC_RE);
  if (m) {
    const [, user = '', host, remotePath] = m;
    if (getLocalIpv4Set().has(host) && fs.existsSync(remotePath)) {
      return { kind: 'local', path: path.resolve(remotePath) };
    }
    return {
      kind: 'ssh',
      user,
      host,
      remotePath,
      spec: `${user ? `${user}@` : ''}${host}:${remotePath}`,
    };
  }

  if (/^https?:\/\//i.test(s)) {
    return { kind: 'url', url: s };
  }

  return { kind: 'local', path: path.resolve(s) };
}

function bookIdForPath(uniqueKey) {
  return `bk_${crypto.createHash('sha1').update(String(uniqueKey)).digest('hex').slice(0, 16)}`;
}

/**
 * Walks a local filesystem directory (just like Plex / Movie Player / Audio Player),
 * using Calibre `metadata.db` automatically if the root is a Calibre library!
 */
function scanLocalBooksDirectory(rootDir, { folderId = null, maxDepth = 7 } = {}) {
  const resolvedRoot = path.resolve(rootDir);
  if (!fs.existsSync(resolvedRoot)) {
    return [];
  }

  // If this folder is a Calibre library with metadata.db, enrich directly from SQLite!
  if (fs.existsSync(path.join(resolvedRoot, 'metadata.db'))) {
    try {
      const cal = calibreSdk.readCalibreLibraryDb(resolvedRoot);
      return cal.books.map(b => ({
        ...b,
        id: bookIdForPath(b.filePath),
        folderId,
        rootDir: resolvedRoot,
        sourceKind: 'calibre-db',
        addedAt: new Date(b.mtimeMs || Date.now()).toISOString(),
      }));
    } catch {}
  }

  const found = [];

  function walk(currentDir, depth) {
    if (depth > maxDepth) return;
    let entries;
    try {
      entries = fs.readdirSync(currentDir, { withFileTypes: true });
    } catch {
      return;
    }

    for (const entry of entries) {
      if (entry.name.startsWith('.')) continue;
      const fullPath = path.join(currentDir, entry.name);
      if (entry.isDirectory()) {
        if (/^(?:node_modules|__MACOSX|\.git|\.caltrash)$/i.test(entry.name)) continue;
        walk(fullPath, depth + 1);
      } else if (entry.isFile()) {
        const ext = path.extname(entry.name).toLowerCase();
        if (!formats.EBOOK_EXTS.has(ext)) continue;
        let stat;
        try { stat = fs.statSync(fullPath); } catch { continue; }
        if (formats.isJunkBookFile(fullPath, stat.size)) continue;
        try {
          const item = formats.inspectBookFile(fullPath, resolvedRoot);
          found.push({
            ...item,
            id: bookIdForPath(fullPath),
            folderId,
            rootDir: resolvedRoot,
            sourceKind: 'local',
            addedAt: new Date(stat.mtimeMs || Date.now()).toISOString(),
          });
        } catch {}
      }
    }
  }

  walk(resolvedRoot, 0);
  return found;
}

// Remote Python fast scanner for `host:/path` (e.g. `192.168.1.25:/downloads/books`)
const REMOTE_SCAN_PY = `
import json, os, re, struct, sys, zipfile

root_dir = sys.argv[1]
PRIMARY_EXTS = {'.epub', '.epub3', '.pdf', '.azw', '.azw3', '.azw4', '.mobi', '.prc', '.kfx', '.tpz', '.cbz', '.cbr', '.fb2', '.djvu', '.m4b'}
ALL_EXTS = PRIMARY_EXTS | {'.txt', '.md'}
JUNK_RE = re.compile(r'(?:torrentgalaxy|\\[tgx\\]|tutsnode|tutsgalaxy|rarbg|1337x|free\\s+audiobook\\s+version|download\\s+free\\s+ebooks|more\\s+books,\\s*audiobooks|uploads\\s+will\\s+stop|downloaded\\s+from|readme\\.txt|info\\.txt)', re.I)

def strip_xml(s):
    s = re.sub(r'<[^>]+>', ' ', s or '')
    return re.sub(r'\\s+', ' ', s).strip()

def quick_epub_meta(p):
    try:
        with zipfile.ZipFile(p, 'r') as z:
            names = z.namelist()
            opf_name = None
            if 'META-INF/container.xml' in names:
                cxml = z.read('META-INF/container.xml').decode('utf-8', 'ignore')
                m = re.search(r'full-path=["\\\']([^"\\\']+)', cxml)
                if m: opf_name = m.group(1)
            if not opf_name:
                for n in names:
                    if n.lower().endswith('.opf'):
                        opf_name = n
                        break
            if not opf_name or opf_name not in names:
                return {}
            opf = z.read(opf_name).decode('utf-8', 'ignore')
            t = re.search(r'<dc:title[^>]*>([\\s\\S]*?)</dc:title>', opf, re.I)
            a = re.search(r'<dc:creator[^>]*>([\\s\\S]*?)</dc:creator>', opf, re.I)
            d = re.search(r'<dc:description[^>]*>([\\s\\S]*?)</dc:description>', opf, re.I)
            s = re.search(r'<dc:subject[^>]*>([\\s\\S]*?)</dc:subject>', opf, re.I)
            dt = re.search(r'<dc:date[^>]*>([\\s\\S]*?)</dc:date>', opf, re.I)
            ser = re.search(r'name=["\\\']calibre:series["\\\'][^>]+content=["\\\']([^"\\\']+)', opf, re.I)
            sidx = re.search(r'name=["\\\']calibre:series_index["\\\'][^>]+content=["\\\']([^"\\\']+)', opf, re.I)
            yr = None
            if dt:
                ym = re.search(r'\\b(18\\d\\d|19\\d\\d|20\\d\\d)\\b', dt.group(1))
                if ym: yr = int(ym.group(1))
            has_cov = bool(re.search(r'cover', opf, re.I))
            ch_cnt = len(re.findall(r'<itemref\\b', opf, re.I))
            return {
                'title': strip_xml(t.group(1)) if t else '',
                'author': strip_xml(a.group(1)) if a else '',
                'description': strip_xml(d.group(1))[:600] if d else '',
                'subject': strip_xml(s.group(1)) if s else '',
                'year': yr,
                'series': ser.group(1).strip() if ser else '',
                'seriesIndex': float(sidx.group(1)) if sidx else None,
                'hasCover': has_cov,
                'chapterCount': ch_cnt or None,
            }
    except Exception:
        return {}

def quick_mobi_meta(p):
    try:
        with open(p, 'rb') as f:
            data = f.read(131072)
        if len(data) < 90 or data[60:68] not in (b'BOOKMOBI', b'TEXtREAd'):
            return {}
        rec0_off = struct.unpack('>I', data[78:82])[0]
        rec1_off = struct.unpack('>I', data[86:90])[0]
        rec0 = data[rec0_off:min(len(data), rec1_off)]
        if len(rec0) < 92 or rec0[16:20] != b'MOBI':
            return {}
        hlen = struct.unpack('>I', rec0[20:24])[0]
        fn_off, fn_len = struct.unpack('>II', rec0[84:92])
        title = rec0[fn_off:fn_off+fn_len].decode('utf-8', 'ignore').strip() if fn_off + fn_len <= len(rec0) else ''
        author = ''
        yr = None
        exth_flags = struct.unpack('>I', rec0[128:132])[0] if len(rec0) >= 132 else 0
        if exth_flags & 0x40:
            ep = 16 + hlen
            if ep + 12 <= len(rec0) and rec0[ep:ep+4] == b'EXTH':
                elen, ecnt = struct.unpack('>II', rec0[ep+4:ep+12])
                pos = ep + 12
                end = min(len(rec0), ep + elen)
                authors = []
                for _ in range(ecnt):
                    if pos + 8 > end: break
                    rt, rl = struct.unpack('>II', rec0[pos:pos+8])
                    if rl < 8 or pos + rl > end: break
                    val = rec0[pos+8:pos+rl]
                    pos += rl
                    if rt == 100: authors.append(val.decode('utf-8', 'ignore').strip())
                    elif rt == 503: title = val.decode('utf-8', 'ignore').strip() or title
                    elif rt == 106:
                        ym = re.search(r'\\b(18\\d\\d|19\\d\\d|20\\d\\d)\\b', val.decode('utf-8', 'ignore'))
                        if ym: yr = int(ym.group(1))
                if authors: author = ', '.join(authors)
        return {'title': title, 'author': author, 'year': yr, 'hasCover': True}
    except Exception:
        return {}

items = []
if os.path.isdir(root_dir):
    for cur, dirs, files in os.walk(root_dir):
        dirs[:] = [d for d in dirs if not d.startswith('.') and d not in ('node_modules', '__MACOSX', '.caltrash')]
        has_primary = any(os.path.splitext(fn)[1].lower() in PRIMARY_EXTS for fn in files)
        for fn in files:
            if fn.startswith('.'): continue
            ext = os.path.splitext(fn)[1].lower()
            if ext not in ALL_EXTS: continue
            if JUNK_RE.search(fn): continue
            fp = os.path.join(cur, fn)
            try:
                st = os.stat(fp)
            except Exception:
                continue
            if ext in ('.txt', '.md') and (st.st_size < 4096 or has_primary):
                continue
            meta = {}
            if ext in ('.epub', '.epub3'):
                meta = quick_epub_meta(fp)
            elif ext in ('.azw', '.azw3', '.mobi', '.prc'):
                meta = quick_mobi_meta(fp)
            elif ext == '.pdf':
                meta = {'hasCover': True}
            items.append({
                'remoteFilePath': fp,
                'ext': ext,
                'sizeBytes': st.st_size,
                'mtimeMs': int(st.st_mtime * 1000),
                'meta': meta,
            })

print(json.dumps({'ok': True, 'rootDir': root_dir, 'items': items}))
`;

function sshTarget(specObj) {
  return specObj.user ? `${specObj.user}@${specObj.host}` : specObj.host;
}

function localCachePathForRemote(cacheRoot, host, remoteFilePath) {
  const safeHost = String(host || 'remote').replace(/[^a-zA-Z0-9._-]+/g, '_');
  const hash = crypto.createHash('sha1').update(remoteFilePath).digest('hex').slice(0, 12);
  const base = path.basename(remoteFilePath);
  return path.join(cacheRoot, 'ssh', safeHost, `${hash}_${base}`);
}

function scanRemoteSshBooks({ user = '', host, remotePath, folderId = null, cacheRoot = null, mediaServerUrl = null } = {}) {
  const target = sshTarget({ user, host });
  const cRoot = cacheRoot || path.join(os.homedir(), '.cache', 'robos', 'ereader');

  return new Promise((resolve, reject) => {
    const proc = spawn('ssh', [
      '-o', 'BatchMode=yes',
      '-o', 'ConnectTimeout=6',
      '-o', 'StrictHostKeyChecking=accept-new',
      target,
      'python3', '-', remotePath,
    ], { stdio: ['pipe', 'pipe', 'pipe'] });

    let stdout = '';
    let stderr = '';
    const timer = setTimeout(() => {
      try { proc.kill(); } catch {}
      reject(new Error(`Timed out scanning ${target}:${remotePath}`));
    }, 45000);

    proc.stdout.on('data', c => { stdout += c.toString('utf8'); });
    proc.stderr.on('data', c => { stderr += c.toString('utf8'); });
    proc.on('error', (err) => { clearTimeout(timer); reject(err); });
    proc.on('close', (code) => {
      clearTimeout(timer);
      if (code !== 0) {
        return reject(new Error(stderr.trim() || `SSH scan exited with code ${code}`));
      }
      try {
        const parsed = JSON.parse(stdout);
        const rawItems = Array.isArray(parsed.items) ? parsed.items : [];
        const books = rawItems.map((raw) => {
          const rPath = raw.remoteFilePath;
          const pathMeta = formats.parseBookPathMetadata(rPath, remotePath);
          const m = raw.meta || {};
          const title = m.title || pathMeta.title || path.basename(rPath, raw.ext);
          const author = m.author || pathMeta.author || 'Unknown Author';
          const series = m.series || pathMeta.series || '';
          const seriesIndex = m.seriesIndex ?? pathMeta.seriesIndex ?? null;
          const year = m.year || pathMeta.year || null;
          const genre = formats.inferBookGenre(title, author, m.subject || '', `${pathMeta.folderName} ${remotePath}`);
          const bookFormat = formats.formatBadgeOf(raw.ext);
          const formatFamily = formats.formatFamilyOf(raw.ext);
          const localCachedPath = localCachePathForRemote(cRoot, host, rPath);
          // Match RobOS Media Server deterministic item ID (`itm_<sha1(filePath).slice(0,16)>`) when Media Server runs on the same host!
          const remoteMediaItemId = 'itm_' + crypto.createHash('sha1').update(String(rPath)).digest('hex').slice(0, 16);
          const specStr = `${target}:${remotePath}`;

          return {
            id: bookIdForPath(`${host}:${rPath}`),
            folderId,
            filePath: localCachedPath,
            remoteSpec: { user, host, remotePath: rPath, rootSpec: specStr },
            ext: raw.ext,
            mimeType: formats.MIME_BY_BOOK_EXT[raw.ext] || 'application/octet-stream',
            sizeBytes: raw.sizeBytes,
            mtimeMs: raw.mtimeMs,
            addedAt: new Date(raw.mtimeMs || Date.now()).toISOString(),
            mediaType: 'book',
            sourceKind: 'ssh',
            title,
            author,
            artist: author,
            album: series || pathMeta.folderName || `${host}:${remotePath}`,
            series,
            seriesIndex,
            bookFormat,
            formatFamily,
            chapterCount: m.chapterCount || null,
            overview: m.description || `${bookFormat} book on ${target}:${remotePath}.`,
            genre,
            genres: m.subject ? [m.subject] : [genre],
            year,
            hasEmbeddedArt: Boolean(m.hasCover),
            artUrl: mediaServerUrl ? `${mediaServerUrl}/api/art/${remoteMediaItemId}.jpg` : null,
            streamUrl: mediaServerUrl ? `${mediaServerUrl}/stream/${remoteMediaItemId}${raw.ext}` : null,
            readableInApp: true,
          };
        });
        resolve(books);
      } catch (err) {
        reject(new Error(`Failed to parse remote book scan from ${target}: ${err.message}`));
      }
    });

    proc.stdin.end(REMOTE_SCAN_PY);
  });
}

/**
 * Downloads a book from `host:/remote/path` into the local cache on demand when opened.
 */
function ensureRemoteBookCached(book, { cacheRoot = null } = {}) {
  if (!book) return Promise.reject(new Error('No book specified'));
  if (book.filePath && fs.existsSync(book.filePath) && fs.statSync(book.filePath).size > 0) {
    return Promise.resolve(book.filePath);
  }
  if (!book.remoteSpec || !book.remoteSpec.host || !book.remoteSpec.remotePath) {
    return Promise.reject(new Error('Book file is not available locally'));
  }

  const cRoot = cacheRoot || path.join(os.homedir(), '.cache', 'robos', 'ereader');
  const destPath = book.filePath || localCachePathForRemote(cRoot, book.remoteSpec.host, book.remoteSpec.remotePath);
  fs.mkdirSync(path.dirname(destPath), { recursive: true });
  const tmpPath = `${destPath}.${process.pid}.tmp`;
  const target = sshTarget(book.remoteSpec);

  return new Promise((resolve, reject) => {
    // Stream over ssh `cat -- <quoted>` to avoid scp remote-shell quoting quirks with spaces/apostrophes/brackets!
    const safeRemote = `'${String(book.remoteSpec.remotePath).replace(/'/g, `'\\''`)}'`;
    const outStream = fs.createWriteStream(tmpPath);
    const proc = spawn('ssh', [
      '-o', 'BatchMode=yes',
      '-o', 'ConnectTimeout=8',
      '-o', 'StrictHostKeyChecking=accept-new',
      target,
      `cat -- ${safeRemote}`,
    ], { stdio: ['ignore', 'pipe', 'pipe'] });

    let stderr = '';
    proc.stdout.pipe(outStream);
    proc.stderr.on('data', c => { stderr += c.toString('utf8'); });
    proc.on('error', (err) => {
      try { fs.unlinkSync(tmpPath); } catch {}
      reject(err);
    });
    proc.on('close', (code) => {
      outStream.end(() => {
        if (code !== 0 || !fs.existsSync(tmpPath) || fs.statSync(tmpPath).size === 0) {
          try { fs.unlinkSync(tmpPath); } catch {}
          return reject(new Error(stderr.trim() || `Failed to fetch ${target}:${book.remoteSpec.remotePath}`));
        }
        fs.renameSync(tmpPath, destPath);
        resolve(destPath);
      });
    });
  });
}

/**
 * Permanently deletes a remote book file over SSH (`host:/remote/path`),
 * verifying that it has a valid eBook extension and is not a directory.
 */
function deleteRemoteSshBook(remoteSpec, { timeoutMs = 15000 } = {}) {
  if (!remoteSpec || !remoteSpec.host || !remoteSpec.remotePath) {
    return Promise.reject(new Error('Missing SSH remote book specification'));
  }
  const remotePath = String(remoteSpec.remotePath).trim();
  if (!remotePath.startsWith('/') || remotePath === '/') {
    return Promise.reject(new Error(`Invalid remote book path: ${remotePath}`));
  }
  const ext = path.posix.extname(remotePath).toLowerCase();
  if (!formats.EBOOK_EXTS.has(ext) && ext !== '.txt' && ext !== '.md') {
    return Promise.reject(new Error(`Refusing to delete remote non-book file: ${remotePath}`));
  }
  if (remoteSpec.rootSpec) {
    const colonIdx = String(remoteSpec.rootSpec).indexOf(':');
    const rootPath = colonIdx >= 0 ? String(remoteSpec.rootSpec).slice(colonIdx + 1) : '';
    if (rootPath && rootPath.startsWith('/')) {
      const normRoot = path.posix.resolve(rootPath);
      const normTarget = path.posix.resolve(remotePath);
      const rel = path.posix.relative(normRoot, normTarget);
      if (!rel || rel.startsWith('..') || path.posix.isAbsolute(rel)) {
        return Promise.reject(new Error(`Refusing to delete remote file outside root folder ${normRoot}`));
      }
    }
  }

  const target = sshTarget(remoteSpec);
  const safeRemote = `'${remotePath.replace(/'/g, `'\\''`)}'`;

  return new Promise((resolve, reject) => {
    const proc = spawn('ssh', [
      '-o', 'BatchMode=yes',
      '-o', 'ConnectTimeout=8',
      '-o', 'StrictHostKeyChecking=accept-new',
      target,
      `if [ -d ${safeRemote} ]; then echo "Target is a directory" >&2; exit 2; fi; rm -f -- ${safeRemote}`,
    ], { stdio: ['ignore', 'pipe', 'pipe'] });

    let stderr = '';
    const timer = setTimeout(() => {
      try { proc.kill(); } catch {}
      reject(new Error(`Timed out deleting ${target}:${remotePath}`));
    }, timeoutMs);

    proc.stderr.on('data', c => { stderr += c.toString('utf8'); });
    proc.on('error', (err) => { clearTimeout(timer); reject(err); });
    proc.on('close', (code) => {
      clearTimeout(timer);
      if (code !== 0) {
        return reject(new Error(stderr.trim() || `SSH rm exited with code ${code}`));
      }
      resolve({ ok: true, host: remoteSpec.host, remotePath });
    });
  });
}

module.exports = {
  SSH_SPEC_RE,
  parseFolderSpec,
  bookIdForPath,
  scanLocalBooksDirectory,
  scanRemoteSshBooks,
  ensureRemoteBookCached,
  deleteRemoteSshBook,
  localCachePathForRemote,
};
