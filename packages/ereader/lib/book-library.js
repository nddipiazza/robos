'use strict';

/**
 * RobOS eReader — Persistent Book Library, Folders, Shelves, Progress, Bookmarks & Highlights
 *
 * Mirrors the exact architecture of `packages/movie-player/lib/media-library.js` + `library-folders.js`:
 *   - `~/.config/robos/ereader-folders.json`    (Local, SSH `host:/path`, Media Service, Calibre DB/Server)
 *   - `~/.config/robos/ereader-library.json`    (Fast indexed book catalog)
 *   - `~/.config/robos/ereader-playlists.json`  (Reading shelves & AI reading lists)
 *   - `~/.config/robos/ereader-book-stats.json` (Reading progress, chapter/page cursor, loved, bookmarks, highlights)
 *   - `~/.config/robos/media-history/ereader.json` (Portable cross-machine reading history synced via Config Sync)
 */

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const https = require('node:https');
const crypto = require('node:crypto');
const formats = require('./ebook-formats');
const calibreSdk = require('./calibre-sdk');
const sshFs = require('./ssh-books-fs');

function readJson(file, fallback) {
  try {
    if (fs.existsSync(file)) return JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch {}
  return fallback;
}

function writeJsonAtomic(file, data) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.${process.pid}.${Math.random().toString(36).slice(2, 6)}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2), 'utf8');
  fs.renameSync(tmp, file);
}

function httpGetBuffer(url, timeoutMs = 15000) {
  return new Promise((resolve, reject) => {
    const u = new URL(url);
    const mod = u.protocol === 'https:' ? https : http;
    const req = mod.get(url, { timeout: timeoutMs }, (res) => {
      if (res.statusCode >= 400) {
        res.resume();
        return reject(new Error(`HTTP ${res.statusCode} from ${url}`));
      }
      const chunks = [];
      res.on('data', c => chunks.push(c));
      res.on('end', () => resolve(Buffer.concat(chunks)));
    });
    req.on('timeout', () => { req.destroy(); reject(new Error(`Timed out: ${url}`)); });
    req.on('error', reject);
  });
}

function httpPostJson(url, body = {}, timeoutMs = 20000) {
  return new Promise((resolve, reject) => {
    const u = new URL(url);
    const mod = u.protocol === 'https:' ? https : http;
    const payload = JSON.stringify(body);
    const req = mod.request({
      hostname: u.hostname,
      port: u.port || (u.protocol === 'https:' ? 443 : 80),
      path: u.pathname + u.search,
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(payload),
      },
      timeout: timeoutMs,
    }, (res) => {
      let raw = '';
      res.on('data', c => { raw += c; });
      res.on('end', () => {
        try {
          resolve(JSON.parse(raw));
        } catch {
          resolve({ ok: Boolean(res.statusCode && res.statusCode < 400), status: res.statusCode });
        }
      });
    });
    req.on('timeout', () => { req.destroy(); reject(new Error(`Timed out: ${url}`)); });
    req.on('error', reject);
    req.end(payload);
  });
}

function normalizeServerUrl(rawUrl) {
  let s = String(rawUrl || '').trim().replace(/\/+$/, '');
  if (!s) return 'http://127.0.0.1:19234';
  if (!/^https?:\/\//i.test(s)) s = `http://${s}`;
  try {
    const u = new URL(s);
    if (!u.port && u.protocol === 'http:') u.port = '19234';
    return u.origin;
  } catch {
    return s;
  }
}

class BookLibrary {
  constructor(opts = {}) {
    this.configDir = opts.configDir || process.env.ROBOS_CONFIG_DIR || path.join(process.env.HOME || os.homedir(), '.config', 'robos');
    this.cacheDir = opts.cacheDir || path.join(process.env.HOME || os.homedir(), '.cache', 'robos', 'ereader');
    this.foldersFile = path.join(this.configDir, 'ereader-folders.json');
    this.libraryFile = path.join(this.configDir, 'ereader-library.json');
    this.shelvesFile = path.join(this.configDir, 'ereader-playlists.json');
    this.statsFile = path.join(this.configDir, 'ereader-book-stats.json');

    this.folders = [];
    this.tracks = []; // kept as `.tracks` too so `robos-lib/media-history` attaches cleanly!
    this.shelves = [];
    this.stats = {};
    this.history = null;

    this._loadAll();
  }

  get books() {
    return this.tracks;
  }

  set books(list) {
    this.tracks = Array.isArray(list) ? list : [];
  }

  _loadAll() {
    this.folders = readJson(this.foldersFile, []);
    if (!Array.isArray(this.folders)) this.folders = [];

    const libDoc = readJson(this.libraryFile, null);
    if (libDoc && Array.isArray(libDoc.books)) {
      this.tracks = libDoc.books;
    } else if (libDoc && Array.isArray(libDoc.tracks)) {
      this.tracks = libDoc.tracks;
    } else {
      this.tracks = [];
    }

    this.shelves = readJson(this.shelvesFile, []);
    if (!Array.isArray(this.shelves)) this.shelves = [];

    this.stats = readJson(this.statsFile, {});
    if (!this.stats || typeof this.stats !== 'object') this.stats = {};

    this._syncDefaultSources();

    // If ereader-library.json is still empty on first run, seed immediately from `~/.config/robos/books-library.json`
    // (written by RobOS Media Server Auto-Sync) or local `/downloads/books` if present!
    if (this.tracks.length === 0) {
      this._bootstrapInitialCatalog();
    }
  }

  _syncDefaultSources() {
    let changed = false;

    // 1. Auto-link configured RobOS Media Servers (`~/.config/robos/media-servers.json`)
    const msCfg = readJson(path.join(this.configDir, 'media-servers.json'), null);
    if (msCfg && msCfg.autoSyncPlayers !== false && Array.isArray(msCfg.servers)) {
      for (const srv of msCfg.servers) {
        if (!srv || srv.enabled === false || srv.autoConnectEreader === false || !srv.url) continue;
        const endpoint = normalizeServerUrl(srv.url);
        const detId = `fld_ms_book_${crypto.createHash('sha1').update(endpoint.toLowerCase()).digest('hex').slice(0, 10)}`;
        const exists = this.folders.some(f => f.id === detId || (f.kind === 'media-service' && normalizeServerUrl(f.endpoint || f.path) === endpoint));
        if (!exists) {
          this.folders.push({
            id: detId,
            label: srv.name ? `${srv.name} (Books)` : `RobOS Media Service (${endpoint.replace(/^https?:\/\//, '')})`,
            kind: 'media-service',
            endpoint,
            path: endpoint,
            serverId: srv.id || null,
            serverName: srv.name || 'RobOS Media Server',
            syncEnabled: true,
            lastSynced: null,
          });
          changed = true;
        }
      }
    }

    // 2. If `/downloads/books` exists directly on this machine (e.g. RobOS Server 192.168.1.25), auto-add it!
    if (fs.existsSync('/downloads/books') && !this.folders.some(f => f.kind === 'local' && path.resolve(f.path) === '/downloads/books')) {
      this.folders.push({
        id: 'fld_local_downloads_books',
        label: 'Server Books (/downloads/books)',
        kind: 'local',
        path: '/downloads/books',
        syncEnabled: true,
        lastSynced: null,
      });
      changed = true;
    }

    if (changed) this._saveFolders();
  }

  _bootstrapInitialCatalog() {
    // Check `~/.config/robos/books-library.json` synced from RobOS Media Server
    const msBooksFile = path.join(this.configDir, 'books-library.json');
    const msSnap = readJson(msBooksFile, null);
    if (msSnap && Array.isArray(msSnap.books) && msSnap.books.length > 0) {
      const endpoint = normalizeServerUrl(msSnap.serverUrl || 'http://192.168.1.25:19234');
      const detId = `fld_ms_book_${crypto.createHash('sha1').update(endpoint.toLowerCase()).digest('hex').slice(0, 10)}`;
      const converted = msSnap.books
        .filter(b => !formats.isJunkBookFile(b.filePath || b.title || '', b.sizeBytes || 0))
        .map(b => this._convertMediaServerBook(b, { endpoint, folderId: detId, serverName: msSnap.serverName || 'RobOS Media Server' }));
      if (converted.length > 0) {
        this.tracks = converted;
        const fld = this.folders.find(f => f.id === detId);
        if (fld) {
          fld.lastSynced = msSnap.updatedAt || new Date().toISOString();
          this._saveFolders();
        }
        this._saveLibrary();
        return;
      }
    }

    // If local `/downloads/books` exists, scan it synchronously on bootstrap
    const localDefault = this.folders.find(f => f.kind === 'local' && fs.existsSync(f.path));
    if (localDefault) {
      const items = sshFs.scanLocalBooksDirectory(localDefault.path, { folderId: localDefault.id });
      if (items.length) {
        this.tracks = items;
        localDefault.lastSynced = new Date().toISOString();
        this._saveFolders();
        this._saveLibrary();
      }
    }
  }

  _convertMediaServerBook(item, { endpoint, folderId, serverName = 'RobOS Media Server' }) {
    const base = normalizeServerUrl(endpoint);
    const ext = String(item.ext || '.epub').toLowerCase();
    const pathMeta = formats.parseBookPathMetadata(item.filePath || item.title || '', item.rootDir || '');
    const title = (item.title && !/^\[tgx\]/i.test(item.title)) ? item.title : pathMeta.title;
    const rawAuthor = item.author && item.author !== 'Unknown Author' ? item.author : (item.artist && item.artist !== 'Unknown Author' ? item.artist : '');
    const author = rawAuthor || pathMeta.author || 'Unknown Author';
    const series = item.series || pathMeta.series || '';
    const seriesIndex = item.seriesIndex ?? pathMeta.seriesIndex ?? null;
    const year = item.year || pathMeta.year || null;
    const genre = (item.genre && item.genre !== 'Books')
      ? item.genre
      : formats.inferBookGenre(title, author, '', `${item.album || ''} ${item.rootDir || ''}`);
    const safeId = String(item.id).replace(/[^a-zA-Z0-9._-]+/g, '_');
    const localCacheFile = path.join(this.cacheDir, 'media-service', `${safeId}${ext}`);

    const streamUrl = item.streamUrl
      ? String(item.streamUrl).replace(/^https?:\/\/[^/]+/, base)
      : `${base}/stream/${encodeURIComponent(item.id)}${ext}`;
    const artUrl = item.artUrl
      ? String(item.artUrl).replace(/^https?:\/\/[^/]+/, base)
      : `${base}/api/art/${encodeURIComponent(item.id)}.jpg`;
    const downloadUrl = item.downloadUrl
      ? String(item.downloadUrl).replace(/^https?:\/\/[^/]+/, base)
      : `${base}/download/${encodeURIComponent(item.id)}${ext}`;

    return {
      id: `bk_ms_${safeId}`,
      remoteItemId: item.id,
      folderId,
      filePath: localCacheFile,
      remoteFilePath: item.filePath || '',
      rootDir: item.rootDir || '/downloads/books',
      ext,
      mimeType: item.mimeType || formats.MIME_BY_BOOK_EXT[ext] || 'application/octet-stream',
      sizeBytes: Number(item.sizeBytes) || 0,
      mtimeMs: Number(item.mtimeMs) || Date.now(),
      addedAt: item.addedAt || new Date().toISOString(),
      mediaType: 'book',
      sourceKind: 'media-service',
      title: title || 'Untitled Book',
      author,
      artist: author,
      album: series || item.album || 'Books',
      series,
      seriesIndex,
      bookFormat: item.bookFormat || formats.formatBadgeOf(ext),
      formatFamily: formats.formatFamilyOf(ext),
      chapterCount: item.chapterCount || null,
      pageCount: item.pageCount || null,
      overview: item.overview || `${formats.formatBadgeOf(ext)} eBook on ${serverName}.`,
      genre,
      genres: Array.isArray(item.genres) && item.genres.length ? item.genres : [genre],
      year,
      hasEmbeddedArt: Boolean(item.hasEmbeddedArt || item.sidecarArt || ext === '.pdf' || formats.isAmazonFormat(ext)),
      artUrl,
      streamUrl,
      downloadUrl,
      mediaService: {
        folderId,
        serverName,
        endpoint: base,
        remoteItemId: item.id,
        streamUrl,
        downloadUrl,
        artUrl,
      },
      readableInApp: true,
    };
  }

  _saveFolders() {
    writeJsonAtomic(this.foldersFile, this.folders);
  }

  _saveLibrary() {
    writeJsonAtomic(this.libraryFile, {
      updatedAt: new Date().toISOString(),
      books: this.tracks,
    });
  }

  _saveShelves() {
    writeJsonAtomic(this.shelvesFile, this.shelves);
  }

  _saveStats() {
    writeJsonAtomic(this.statsFile, this.stats);
  }

  reloadFromDisk() {
    this._loadAll();
    return this.getSnapshot();
  }

  listFolders() {
    this._syncDefaultSources();
    return this.folders.map((f) => {
      const owned = this.tracks.filter(b => this.folderOwnsBook(f, b));
      const fmtCounts = {};
      const seriesSet = new Set();
      for (const b of owned) {
        const fam = b.formatFamily || formats.formatFamilyOf(b.ext);
        fmtCounts[fam] = (fmtCounts[fam] || 0) + 1;
        if (b.series) seriesSet.add(b.series);
      }
      return {
        ...f,
        bookCount: owned.length,
        trackCount: owned.length,
        seriesCount: seriesSet.size,
        formatCounts: fmtCounts,
        available: f.kind === 'local' ? fs.existsSync(f.path) : true,
      };
    });
  }

  folderOwnsBook(folder, book) {
    if (!folder || !book) return false;
    if (book.folderId && book.folderId === folder.id) return true;
    if (folder.kind === 'media-service' && book.mediaService?.endpoint) {
      return normalizeServerUrl(book.mediaService.endpoint) === normalizeServerUrl(folder.endpoint || folder.path);
    }
    if (folder.kind === 'local' && book.filePath) {
      const root = path.resolve(folder.path);
      return book.filePath === root || book.filePath.startsWith(root + path.sep);
    }
    if (folder.kind === 'ssh' && book.remoteSpec) {
      return book.remoteSpec.host === folder.host && book.remoteSpec.remotePath.startsWith(folder.remotePath);
    }
    return false;
  }

  async addFolder(rawInput, { label = '', kind = '' } = {}) {
    const trimmed = String(rawInput || '').trim();
    if (!trimmed) throw new Error('Enter a folder path, host:/path (e.g. 192.168.1.25:/downloads/books), or server URL');

    // Explicit Calibre Server or RobOS Media Service URL
    if (kind === 'media-service' || (trimmed.startsWith('http') && trimmed.includes('19234'))) {
      const endpoint = normalizeServerUrl(trimmed);
      const id = `fld_ms_book_${crypto.createHash('sha1').update(endpoint.toLowerCase()).digest('hex').slice(0, 10)}`;
      let folder = this.folders.find(f => f.id === id);
      if (!folder) {
        folder = {
          id,
          label: label || `RobOS Media Server (${new URL(endpoint).hostname})`,
          kind: 'media-service',
          endpoint,
          path: endpoint,
          syncEnabled: true,
          lastSynced: null,
        };
        this.folders.push(folder);
        this._saveFolders();
      }
      await this.syncFolder(folder.id);
      return folder;
    }

    if (kind === 'calibre-server' || /^https?:\/\//i.test(trimmed)) {
      const endpoint = trimmed.replace(/\/+$/, '');
      const id = `fld_cal_${crypto.createHash('sha1').update(endpoint.toLowerCase()).digest('hex').slice(0, 10)}`;
      let folder = this.folders.find(f => f.id === id);
      if (!folder) {
        folder = {
          id,
          label: label || `Calibre / OPDS (${new URL(endpoint).host})`,
          kind: 'calibre-server',
          endpoint,
          path: endpoint,
          syncEnabled: true,
          lastSynced: null,
        };
        this.folders.push(folder);
        this._saveFolders();
      }
      await this.syncFolder(folder.id);
      return folder;
    }

    const parsed = sshFs.parseFolderSpec(trimmed);
    if (parsed.kind === 'ssh') {
      const id = `fld_ssh_${crypto.createHash('sha1').update(parsed.spec).digest('hex').slice(0, 10)}`;
      let folder = this.folders.find(f => f.id === id);
      if (!folder) {
        folder = {
          id,
          label: label || `${parsed.host}:${parsed.remotePath}`,
          kind: 'ssh',
          user: parsed.user,
          host: parsed.host,
          remotePath: parsed.remotePath,
          path: parsed.spec,
          syncEnabled: true,
          lastSynced: null,
        };
        this.folders.push(folder);
        this._saveFolders();
      }
      await this.syncFolder(folder.id);
      return folder;
    }

    // Local filesystem folder (or Calibre metadata.db directory)
    const localPath = parsed.path;
    const isCalibreDb = fs.existsSync(path.join(localPath, 'metadata.db'));
    const id = `fld_loc_${crypto.createHash('sha1').update(localPath).digest('hex').slice(0, 10)}`;
    let folder = this.folders.find(f => f.id === id || (f.kind === 'local' && path.resolve(f.path) === localPath));
    if (!folder) {
      folder = {
        id,
        label: label || (isCalibreDb ? `Calibre Library (${path.basename(localPath)})` : (path.basename(localPath) || localPath)),
        kind: 'local',
        isCalibreLibrary: isCalibreDb,
        path: localPath,
        syncEnabled: true,
        lastSynced: null,
      };
      this.folders.push(folder);
      this._saveFolders();
    }
    await this.syncFolder(folder.id);
    return folder;
  }

  removeFolder(folderId, removeBooks = true) {
    const target = this.folders.find(f => f.id === folderId);
    if (!target) return this.getSnapshot();
    this.folders = this.folders.filter(f => f.id !== folderId);
    this._saveFolders();
    if (removeBooks) {
      this.tracks = this.tracks.filter(b => !this.folderOwnsBook(target, b));
      this._saveLibrary();
    }
    return this.getSnapshot();
  }

  renameFolder(folderId, label) {
    const target = this.folders.find(f => f.id === folderId);
    if (target && String(label || '').trim()) {
      target.label = String(label).trim();
      this._saveFolders();
    }
    return this.listFolders();
  }

  setFolderEnabled(folderId, enabled) {
    const target = this.folders.find(f => f.id === folderId);
    if (target) {
      target.syncEnabled = Boolean(enabled);
      this._saveFolders();
    }
    return this.listFolders();
  }

  async syncFolder(folderId = null) {
    const targets = folderId
      ? this.folders.filter(f => f.id === folderId)
      : this.folders.filter(f => f.syncEnabled !== false);

    for (const folder of targets) {
      try {
        let scanned = [];
        if (folder.kind === 'local') {
          scanned = sshFs.scanLocalBooksDirectory(folder.path, { folderId: folder.id });
        } else if (folder.kind === 'ssh') {
          // Check if a Media Server is known on the same host so covers load over HTTP instantaneously
          const matchingSrv = this.folders.find(
            f => f.kind === 'media-service' && (f.endpoint || '').includes(folder.host)
          );
          const mediaServerUrl = matchingSrv ? normalizeServerUrl(matchingSrv.endpoint) : null;
          scanned = await sshFs.scanRemoteSshBooks({
            user: folder.user || '',
            host: folder.host,
            remotePath: folder.remotePath,
            folderId: folder.id,
            cacheRoot: this.cacheDir,
            mediaServerUrl,
          });
        } else if (folder.kind === 'media-service') {
          const endpoint = normalizeServerUrl(folder.endpoint || folder.path);
          const buf = await httpGetBuffer(`${endpoint}/api/catalog?type=book`, 20000);
          const payload = JSON.parse(buf.toString('utf8'));
          const rawItems = Array.isArray(payload.items) ? payload.items : [];
          scanned = rawItems
            .filter(it => !formats.isJunkBookFile(it.filePath || it.title || '', it.sizeBytes || 0))
            .map(it => this._convertMediaServerBook(it, {
              endpoint,
              folderId: folder.id,
              serverName: folder.serverName || folder.label || 'RobOS Media Server',
            }));
        } else if (folder.kind === 'calibre-server') {
          const res = await calibreSdk.fetchCalibreRemoteCatalog(folder.endpoint || folder.path);
          scanned = res.books.map(b => ({
            ...b,
            folderId: folder.id,
            sourceKind: 'calibre-server',
            filePath: path.join(this.cacheDir, 'calibre-remote', `${b.id}${b.ext || '.epub'}`),
            addedAt: new Date().toISOString(),
            readableInApp: true,
          }));
        }

        // Deduplicate: replace books owned by this folder, and avoid duplicating identical book paths across Media Service + SSH + Local
        const canonPathOf = (b) => b.remoteFilePath || b.remoteSpec?.remotePath || ((b.sourceKind === 'local' || b.sourceKind === 'calibre-db') ? b.filePath : '');
        const others = this.tracks.filter(b => !this.folderOwnsBook(folder, b));
        const existingByCanonPath = new Set(others.map(canonPathOf).filter(Boolean));
        const dedupedScanned = scanned.filter((b) => {
          const canon = canonPathOf(b);
          if (canon && existingByCanonPath.has(canon)) return false;
          return true;
        });

        this.tracks = others.concat(dedupedScanned);
        folder.lastSynced = new Date().toISOString();
        folder.syncError = null;
      } catch (err) {
        folder.syncError = err.message;
      }
    }

    this._saveFolders();
    this._saveLibrary();
    return this.getSnapshot();
  }

  /**
   * Ensures a book's binary file is available on the local disk (downloading from RobOS Media Server,
   * SSH `host:/path`, or Calibre Server into `~/.cache/robos/ereader/` if needed) so EPUB/AZW3/MOBI/PDF
   * chapters, covers, search, and Calibre conversions work identically regardless of source!
   */
  async ensureBookLocalFile(bookOrId) {
    const book = typeof bookOrId === 'string' ? this.getBook(bookOrId) : bookOrId;
    if (!book) throw new Error('Book not found in library');

    if (book.filePath && fs.existsSync(book.filePath) && fs.statSync(book.filePath).size > 0) {
      return book.filePath;
    }

    // If remoteFilePath actually exists on this machine (e.g. running on 192.168.1.25 itself!)
    if (book.remoteFilePath && fs.existsSync(book.remoteFilePath)) {
      return book.remoteFilePath;
    }

    // Download via HTTP streamUrl / downloadUrl (Media Service or Calibre Server)
    const downloadUrl = book.downloadUrl || book.streamUrl || book.mediaService?.downloadUrl || book.mediaService?.streamUrl;
    if (downloadUrl && /^https?:\/\//i.test(downloadUrl)) {
      const dest = book.filePath || path.join(this.cacheDir, 'downloads', `${book.id}${book.ext || '.epub'}`);
      fs.mkdirSync(path.dirname(dest), { recursive: true });
      const buf = await httpGetBuffer(downloadUrl, 45000);
      const tmp = `${dest}.${process.pid}.tmp`;
      fs.writeFileSync(tmp, buf);
      fs.renameSync(tmp, dest);
      book.filePath = dest;
      return dest;
    }

    // Download via SSH (`192.168.1.25:/downloads/books/...`)
    if (book.remoteSpec) {
      const dest = await sshFs.ensureRemoteBookCached(book, { cacheRoot: this.cacheDir });
      book.filePath = dest;
      return dest;
    }

    throw new Error(`Book file is unavailable: ${book.title}`);
  }

  getBook(id) {
    return this.tracks.find(b => b.id === id || b.remoteItemId === id) || null;
  }

  addLocalFiles(filePaths = []) {
    let added = 0;
    for (const fp of filePaths) {
      if (!fp || !fs.existsSync(fp)) continue;
      const ext = path.extname(fp).toLowerCase();
      if (!formats.EBOOK_EXTS.has(ext)) continue;
      const item = formats.inspectBookFile(fp, path.dirname(fp));
      const id = sshFs.bookIdForPath(fp);
      const idx = this.tracks.findIndex(b => b.id === id);
      const record = {
        ...item,
        id,
        sourceKind: 'local-file',
        addedAt: new Date().toISOString(),
      };
      if (idx >= 0) this.tracks[idx] = record;
      else this.tracks.push(record);
      added++;
    }
    if (added > 0) this._saveLibrary();
    return { added, snapshot: this.getSnapshot() };
  }

  // ── Reading Progress, Loved (Reading List), Bookmarks & Highlights ─────────

  updateProgress(bookId, {
    chapterIndex,
    totalChapters,
    pageNumber,
    totalPages,
    scrollPct,
    progressPct,
    completed,
    chapterTitle,
  } = {}) {
    const book = this.getBook(bookId);
    if (!book) return null;
    const prev = this.stats[book.id] || {};
    const now = new Date().toISOString();

    let pct = progressPct;
    if (pct === undefined || pct === null) {
      if (totalPages > 0 && pageNumber > 0) {
        pct = Math.round((pageNumber / totalPages) * 100);
      } else if (totalChapters > 0 && chapterIndex !== undefined) {
        const chBase = chapterIndex / totalChapters;
        const chStep = (Number(scrollPct) || 0) / 100 / totalChapters;
        pct = Math.round((chBase + chStep) * 100);
      } else {
        pct = prev.progressPct || 0;
      }
    }
    pct = Math.max(0, Math.min(100, Number(pct) || 0));
    const isDone = completed !== undefined ? Boolean(completed) : pct >= 98;

    const next = {
      ...prev,
      chapterIndex: chapterIndex ?? prev.chapterIndex ?? 0,
      totalChapters: totalChapters ?? prev.totalChapters ?? book.chapterCount ?? 1,
      pageNumber: pageNumber ?? prev.pageNumber ?? 1,
      totalPages: totalPages ?? prev.totalPages ?? book.pageCount ?? null,
      scrollPct: scrollPct ?? prev.scrollPct ?? 0,
      chapterTitle: chapterTitle ?? prev.chapterTitle ?? '',
      progressPct: isDone ? 100 : pct,
      completed: isDone,
      inProgress: !isDone && (pct > 0 || (chapterIndex || 0) > 0 || (pageNumber || 1) > 1),
      plays: Math.max(1, Number(prev.plays) || 0),
      lastPlayed: now,
      lastRead: now,
      updatedAt: now,
    };

    this.stats[book.id] = next;
    this._saveStats();

    if (this.history && typeof this.history.recordProgress === 'function') {
      try {
        this.history.recordProgress(book, {
          positionSec: next.chapterIndex || next.pageNumber || 0,
          durationSec: next.totalChapters || next.totalPages || 100,
          progressPct: next.progressPct,
          completed: next.completed,
        });
      } catch {}
    }

    return next;
  }

  setLoved(bookIds, loved = true) {
    const ids = Array.isArray(bookIds) ? bookIds : [bookIds];
    const now = new Date().toISOString();
    const changed = {};
    for (const id of ids) {
      const prev = this.stats[id] || {};
      const next = {
        ...prev,
        loved: Boolean(loved),
        lovedAt: loved ? now : null,
        updatedAt: now,
      };
      this.stats[id] = next;
      changed[id] = next;
    }
    this._saveStats();
    return changed;
  }

  setBookFinished(bookIds, finished = true) {
    const ids = Array.isArray(bookIds) ? bookIds : [bookIds];
    const now = new Date().toISOString();
    const changed = {};
    for (const id of ids) {
      const prev = this.stats[id] || {};
      const next = {
        ...prev,
        completed: Boolean(finished),
        inProgress: false,
        progressPct: finished ? 100 : 0,
        chapterIndex: finished ? (prev.chapterIndex || 0) : 0,
        pageNumber: finished ? (prev.pageNumber || 1) : 1,
        updatedAt: now,
        lastRead: finished ? now : prev.lastRead || null,
      };
      this.stats[id] = next;
      changed[id] = next;
    }
    this._saveStats();
    return changed;
  }

  addBookmark(bookId, { chapterIndex = 0, pageNumber = null, scrollPct = 0, label = '', excerpt = '' } = {}) {
    const prev = this.stats[bookId] || {};
    const bookmarks = Array.isArray(prev.bookmarks) ? prev.bookmarks.slice() : [];
    const bm = {
      id: `bm_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`,
      chapterIndex,
      pageNumber,
      scrollPct,
      label: label || (pageNumber ? `Page ${pageNumber}` : `Chapter ${chapterIndex + 1}`),
      excerpt: String(excerpt || '').slice(0, 280),
      createdAt: new Date().toISOString(),
    };
    bookmarks.unshift(bm);
    this.stats[bookId] = { ...prev, bookmarks, updatedAt: bm.createdAt };
    this._saveStats();
    return this.stats[bookId];
  }

  removeBookmark(bookId, bookmarkId) {
    const prev = this.stats[bookId];
    if (!prev || !Array.isArray(prev.bookmarks)) return prev || {};
    this.stats[bookId] = {
      ...prev,
      bookmarks: prev.bookmarks.filter(b => b.id !== bookmarkId),
      updatedAt: new Date().toISOString(),
    };
    this._saveStats();
    return this.stats[bookId];
  }

  addHighlight(bookId, { chapterIndex = 0, text = '', note = '', color = '#e8a33d' } = {}) {
    if (!String(text || '').trim()) return this.stats[bookId] || {};
    const prev = this.stats[bookId] || {};
    const highlights = Array.isArray(prev.highlights) ? prev.highlights.slice() : [];
    const hl = {
      id: `hl_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`,
      chapterIndex,
      text: String(text).trim().slice(0, 1000),
      note: String(note || '').trim().slice(0, 500),
      color,
      createdAt: new Date().toISOString(),
    };
    highlights.unshift(hl);
    this.stats[bookId] = { ...prev, highlights, updatedAt: hl.createdAt };
    this._saveStats();
    return this.stats[bookId];
  }

  removeHighlight(bookId, highlightId) {
    const prev = this.stats[bookId];
    if (!prev || !Array.isArray(prev.highlights)) return prev || {};
    this.stats[bookId] = {
      ...prev,
      highlights: prev.highlights.filter(h => h.id !== highlightId),
      updatedAt: new Date().toISOString(),
    };
    this._saveStats();
    return this.stats[bookId];
  }

  // ── Reading Shelves (Playlists) ────────────────────────────────────────────

  listShelves() {
    return this.shelves;
  }

  createShelf({ name, description = '', bookIds = [] } = {}) {
    const cleanName = String(name || '').trim();
    if (!cleanName) throw new Error('Shelf name is required');
    const shelf = {
      id: `shf_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`,
      name: cleanName,
      description: String(description || '').trim(),
      bookIds: Array.from(new Set(bookIds)),
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString(),
    };
    this.shelves.unshift(shelf);
    this._saveShelves();
    return shelf;
  }

  updateShelf(shelfId, patch = {}) {
    const idx = this.shelves.findIndex(s => s.id === shelfId);
    if (idx < 0) throw new Error('Shelf not found');
    const cur = this.shelves[idx];
    const next = {
      ...cur,
      ...(patch.name !== undefined ? { name: String(patch.name).trim() || cur.name } : {}),
      ...(patch.description !== undefined ? { description: String(patch.description).trim() } : {}),
      ...(Array.isArray(patch.bookIds) ? { bookIds: Array.from(new Set(patch.bookIds)) } : {}),
      updatedAt: new Date().toISOString(),
    };
    this.shelves[idx] = next;
    this._saveShelves();
    return next;
  }

  addBooksToShelf(shelfId, bookIds = []) {
    const shelf = this.shelves.find(s => s.id === shelfId);
    if (!shelf) throw new Error('Shelf not found');
    return this.updateShelf(shelfId, { bookIds: [...shelf.bookIds, ...bookIds] });
  }

  removeBookFromShelf(shelfId, bookId) {
    const shelf = this.shelves.find(s => s.id === shelfId);
    if (!shelf) throw new Error('Shelf not found');
    return this.updateShelf(shelfId, { bookIds: shelf.bookIds.filter(id => id !== bookId) });
  }

  deleteShelf(shelfId) {
    this.shelves = this.shelves.filter(s => s.id !== shelfId);
    this._saveShelves();
    return this.shelves;
  }

  /**
   * Permanently delete one or more books from their backing filesystem
   * (local disk, RobOS Media Server `:19234`, or remote `host:/path` SSH),
   * clean up cached copies/artwork, and prune them from the library, shelves, and stats.
   */
  async deleteBooksFromDisk(bookIds = []) {
    const ids = [...new Set(
      (Array.isArray(bookIds) ? bookIds : [bookIds])
        .map(x => String(x || '').trim())
        .filter(Boolean)
    )];
    if (!ids.length) {
      return { ok: false, error: 'No book IDs specified for deletion', deleted: [], deletedIds: [], failed: [] };
    }

    const deleted = [];
    const deletedIds = new Set();
    const deletedRemoteItemIds = new Set();
    const failed = [];
    const mediaServiceGroups = new Map(); // endpoint -> Map<remoteItemId, book[]>

    const cleanupLocalCachesForBook = (book) => {
      if (!book) return;
      const cacheCandidates = [
        path.join(this.cacheDir, 'art', `${book.id}.jpg`),
        path.join(this.cacheDir, 'art', `${book.id}.png`),
      ];
      if (book.filePath) {
        const stem = path.basename(book.filePath, path.extname(book.filePath));
        cacheCandidates.push(path.join(this.cacheDir, 'converted', `${stem}.epub`));
        // For remote books, book.filePath is inside this.cacheDir
        const relToCache = path.relative(path.resolve(this.cacheDir), path.resolve(book.filePath));
        if (relToCache && !relToCache.startsWith('..') && !path.isAbsolute(relToCache)) {
          cacheCandidates.push(book.filePath);
        }
      }
      for (const candidate of cacheCandidates) {
        try {
          if (fs.existsSync(candidate) && fs.statSync(candidate).isFile()) {
            fs.unlinkSync(candidate);
          }
        } catch {}
      }
    };

    for (const id of ids) {
      const book = this.getBook(id);
      if (!book) {
        failed.push({ id, error: 'Book not found in library' });
        continue;
      }

      if (book.sourceKind === 'calibre-server') {
        failed.push({
          id: book.id,
          title: book.title || book.id,
          error: 'Read-only external Calibre/OPDS feeds do not support remote file deletion',
        });
        continue;
      }

      const remoteItemId = book.remoteItemId || book.mediaService?.remoteItemId || null;
      const msEndpoint = book.mediaService?.endpoint || null;
      if (book.sourceKind === 'media-service' || (msEndpoint && remoteItemId)) {
        const endpoint = normalizeServerUrl(msEndpoint);
        if (!mediaServiceGroups.has(endpoint)) mediaServiceGroups.set(endpoint, new Map());
        const group = mediaServiceGroups.get(endpoint);
        const rid = String(remoteItemId);
        if (!group.has(rid)) group.set(rid, []);
        group.get(rid).push(book);
        continue;
      }

      if (book.sourceKind === 'ssh' || book.remoteSpec?.host) {
        try {
          await sshFs.deleteRemoteSshBook(book.remoteSpec);
          cleanupLocalCachesForBook(book);
          deletedIds.add(book.id);
          deleted.push({
            id: book.id,
            title: book.title || '',
            location: `${book.remoteSpec.host}:${book.remoteSpec.remotePath}`,
            remote: true,
          });
          // Best-effort sync if a RobOS Media Server is also running on the same host
          const detItemId = 'itm_' + crypto.createHash('sha1').update(String(book.remoteSpec.remotePath)).digest('hex').slice(0, 16);
          deletedRemoteItemIds.add(detItemId);
          const matchingSrv = this.folders.find(
            f => f.kind === 'media-service' && (f.endpoint || '').includes(book.remoteSpec.host)
          );
          if (matchingSrv) {
            const srvUrl = normalizeServerUrl(matchingSrv.endpoint || matchingSrv.path);
            await httpPostJson(`${srvUrl}/api/items/delete`, { ids: [detItemId] }, 5000).catch(() => {});
          }
        } catch (err) {
          failed.push({
            id: book.id,
            title: book.title || book.id,
            location: `${book.remoteSpec?.host || ''}:${book.remoteSpec?.remotePath || ''}`,
            error: err.message || String(err),
          });
        }
        continue;
      }

      // Local filesystem book (`local`, `local-file`, `calibre-db`)
      const fp = book.filePath;
      if (!fp || typeof fp !== 'string' || !path.isAbsolute(fp)) {
        failed.push({ id: book.id, title: book.title || book.id, error: 'Book has no valid local filesystem path' });
        continue;
      }
      try {
        if (fs.existsSync(fp)) {
          const st = fs.statSync(fp);
          if (!st.isFile()) {
            failed.push({ id: book.id, title: book.title || fp, location: fp, error: 'Target path is not a regular file' });
            continue;
          }
          fs.unlinkSync(fp);
          cleanupLocalCachesForBook(book);
          deletedIds.add(book.id);
          deleted.push({ id: book.id, title: book.title || '', location: fp, remote: false });
        } else {
          cleanupLocalCachesForBook(book);
          deletedIds.add(book.id);
          deleted.push({ id: book.id, title: book.title || '', location: fp, remote: false, alreadyMissing: true });
        }
      } catch (err) {
        failed.push({ id: book.id, title: book.title || fp, location: fp, error: err.message || String(err) });
      }
    }

    for (const [endpoint, group] of mediaServiceGroups.entries()) {
      const remoteIds = [...group.keys()];
      try {
        const res = await httpPostJson(`${endpoint}/api/items/delete`, { ids: remoteIds }, 20000);
        if (!res || (!Array.isArray(res.deleted) && !Array.isArray(res.failed))) {
          throw new Error(res?.error || `Media Server at ${endpoint} did not accept /api/items/delete`);
        }
        const remoteDeletedSet = new Set(Array.isArray(res.deletedIds) ? res.deletedIds : (res.deleted || []).map(d => d.id));
        for (const rid of remoteDeletedSet) {
          deletedRemoteItemIds.add(rid);
          for (const book of group.get(rid) || []) {
            cleanupLocalCachesForBook(book);
            deletedIds.add(book.id);
            deleted.push({
              id: book.id,
              title: book.title || '',
              location: book.remoteFilePath || endpoint,
              remote: true,
              endpoint,
            });
          }
        }
        for (const f of res.failed || []) {
          const matched = group.get(String(f.id)) || [];
          if (matched.length) {
            for (const book of matched) {
              failed.push({
                id: book.id,
                title: book.title || f.title || f.id,
                location: book.remoteFilePath || f.filePath || endpoint,
                error: f.error || 'Media Server rejected file deletion',
              });
            }
          } else {
            failed.push({ id: f.id, title: f.title || f.id, error: f.error || 'Media Server rejected file deletion' });
          }
        }
      } catch (err) {
        for (const booksForRid of group.values()) {
          for (const book of booksForRid) {
            failed.push({
              id: book.id,
              title: book.title || book.id,
              location: book.remoteFilePath || endpoint,
              error: `Media Server (${endpoint}): ${err.message || String(err)}`,
            });
          }
        }
      }
    }

    if (deletedIds.size > 0) {
      this.tracks = this.tracks.filter(b => b && !deletedIds.has(b.id));
      this._saveLibrary();

      let shelvesChanged = false;
      const now = new Date().toISOString();
      for (const sh of this.shelves) {
        if (sh && Array.isArray(sh.bookIds)) {
          const nextIds = sh.bookIds.filter(bid => !deletedIds.has(bid));
          if (nextIds.length !== sh.bookIds.length) {
            sh.bookIds = nextIds;
            sh.updatedAt = now;
            shelvesChanged = true;
          }
        }
      }
      if (shelvesChanged) this._saveShelves();

      let statsChanged = false;
      for (const id of deletedIds) {
        if (Object.prototype.hasOwnProperty.call(this.stats, id)) {
          delete this.stats[id];
          statsChanged = true;
        }
      }
      if (statsChanged) this._saveStats();

      if (deletedRemoteItemIds.size > 0) {
        const msBooksFile = path.join(this.configDir, 'books-library.json');
        const msSnap = readJson(msBooksFile, null);
        if (msSnap && Array.isArray(msSnap.books)) {
          const nextBooks = msSnap.books.filter(b => b && !deletedRemoteItemIds.has(b.id));
          if (nextBooks.length !== msSnap.books.length) {
            writeJsonAtomic(msBooksFile, { ...msSnap, updatedAt: now, books: nextBooks });
          }
        }
      }
    }

    return {
      ok: failed.length === 0 && deleted.length > 0,
      partialSuccess: deleted.length > 0 && failed.length > 0,
      error: failed.length > 0 ? failed.map(f => `${f.title || f.id}: ${f.error}`).slice(0, 3).join(' · ') : undefined,
      deleted,
      deletedIds: [...deletedIds],
      failed,
    };
  }

  getSnapshot() {
    return {
      books: this.tracks,
      folders: this.listFolders(),
      shelves: this.shelves,
      stats: this.stats,
      calibreStatus: calibreSdk.getCalibreStatus(),
    };
  }
}

module.exports = { BookLibrary, normalizeServerUrl };
