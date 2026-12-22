'use strict';

const { app, BrowserWindow, ipcMain, dialog, clipboard, shell } = require('electron');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { BookLibrary } = require('./lib/book-library');
const formats = require('./lib/ebook-formats');
const calibreSdk = require('./lib/calibre-sdk');
const { generateAiReadingList } = require('./lib/ai-librarian');
const { createEreaderServer } = require('./server');

const DEBUG_PORT = Number(process.env.ROBOS_DEBUG_PORT || 19235);
const CONFIG_DIR = process.env.ROBOS_CONFIG_DIR || path.join(process.env.HOME || os.homedir(), '.config', 'robos');

function requireShared(relPath) {
  const candidates = [
    process.env.ROBOS_LIB_PATH && relPath.startsWith('robos-lib/') && path.join(process.env.ROBOS_LIB_PATH, relPath.slice('robos-lib/'.length)),
    path.resolve(__dirname, '..', relPath),
    path.join('/usr/local/share/robos', relPath),
  ].filter(Boolean);
  for (const p of candidates) {
    try { return require(p); } catch {}
  }
  return null;
}

app.setName('robos-ereader');
if (process.platform === 'linux' && typeof app.setDesktopName === 'function') {
  app.setDesktopName('robos-ereader.desktop');
}
const electronProfile = path.join(CONFIG_DIR, 'electron', 'robos-ereader');
try {
  fs.mkdirSync(electronProfile, { recursive: true });
  app.setPath('userData', electronProfile);
} catch {}

app.commandLine.appendSwitch('no-sandbox');
app.commandLine.appendSwitch('disable-gpu');
app.commandLine.appendSwitch('disable-dev-shm-usage');

if (!process.env.ROBOS_ALLOW_MULTI_INSTANCE) {
  const gotLock = app.requestSingleInstanceLock();
  if (!gotLock) {
    app.quit();
    process.exit(0);
  }
}

let mainWindow = null;
let localServerInfo = null;
let activeSpeechProc = null;

const mediaHistoryLib = requireShared('robos-lib/media-history');
const mediaServiceClient = requireShared('robos-lib/media-service-client');
const smartSpeakerVolLib = requireShared('robos-lib/smart-speaker-volume');
const debugSnapshotLib = requireShared('robos-lib/dom-snapshot');

const bookLibrary = new BookLibrary({ configDir: CONFIG_DIR });
if (mediaHistoryLib && typeof mediaHistoryLib.attachHistory === 'function') {
  try {
    mediaHistoryLib.attachHistory(bookLibrary, { app: 'ereader', configDir: CONFIG_DIR });
  } catch {}
}

function buildRendererState() {
  const snap = bookLibrary.getSnapshot();
  return {
    ...snap,
    serverInfo: localServerInfo
      ? {
          baseUrl: localServerInfo.localUrl,
          lanUrl: localServerInfo.lanUrl,
          opdsUrl: localServerInfo.opdsUrl,
          calibreUrl: localServerInfo.calibreUrl,
        }
      : null,
  };
}

function broadcastState() {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('ereader:state-updated', buildRendererState());
  }
}

function pushProgressRemote(book, stat) {
  if (!book || !stat || !mediaServiceClient?.pushProgressToMediaServer) return;
  mediaServiceClient.pushProgressToMediaServer(book, {
    positionSec: stat.chapterIndex || stat.pageNumber || 0,
    durationSec: stat.totalChapters || stat.totalPages || 100,
    progressPct: stat.progressPct || 0,
    completed: Boolean(stat.completed),
    loved: Boolean(stat.loved),
    deviceName: `RobOS eReader (${os.hostname()})`,
  }).catch(() => {});
}

// ── IPC Registration ─────────────────────────────────────────────────────────

ipcMain.handle('ereader:get-state', () => buildRendererState());

ipcMain.handle('ereader:pick-folder', async () => {
  const res = await dialog.showOpenDialog(mainWindow, {
    title: 'Select Book or Calibre Library Folder',
    properties: ['openDirectory'],
  });
  if (res.canceled || !res.filePaths?.length) return { canceled: true };
  await bookLibrary.addFolder(res.filePaths[0]);
  return { ok: true, ...buildRendererState() };
});

ipcMain.handle('ereader:pick-files', async () => {
  const res = await dialog.showOpenDialog(mainWindow, {
    title: 'Add eBook, PDF, or Kindle Files',
    properties: ['openFile', 'multiSelections'],
    filters: [
      {
        name: 'eBooks, PDFs & Kindle Books',
        extensions: ['epub', 'epub3', 'pdf', 'azw', 'azw3', 'azw4', 'mobi', 'prc', 'kfx', 'cbz', 'cbr', 'fb2', 'm4b', 'txt', 'md'],
      },
    ],
  });
  if (res.canceled || !res.filePaths?.length) return { canceled: true };
  const added = bookLibrary.addLocalFiles(res.filePaths);
  return { ok: true, added: added.added, ...buildRendererState() };
});

ipcMain.handle('ereader:add-folder', async (_ev, spec, opts = {}) => {
  await bookLibrary.addFolder(spec, opts);
  return { ok: true, ...buildRendererState() };
});

ipcMain.handle('ereader:remove-folder', (_ev, folderId, removeBooks = true) => {
  bookLibrary.removeFolder(folderId, removeBooks);
  return { ok: true, ...buildRendererState() };
});

ipcMain.handle('ereader:rename-folder', (_ev, folderId, label) => {
  bookLibrary.renameFolder(folderId, label);
  return { ok: true, ...buildRendererState() };
});

ipcMain.handle('ereader:set-folder-enabled', (_ev, folderId, enabled) => {
  bookLibrary.setFolderEnabled(folderId, enabled);
  return { ok: true, ...buildRendererState() };
});

ipcMain.handle('ereader:sync-folder', async (_ev, folderId = null) => {
  await bookLibrary.syncFolder(folderId);
  return { ok: true, ...buildRendererState() };
});

ipcMain.handle('ereader:book-toc', async (_ev, bookId) => {
  const book = bookLibrary.getBook(bookId);
  if (!book) return { ok: false, error: 'Book not found' };
  const localFile = await bookLibrary.ensureBookLocalFile(book);
  const convertCacheDir = path.join(bookLibrary.cacheDir, 'converted');
  let toc = formats.readBookToc(localFile);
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
  if (!toc) return { ok: false, error: `Could not parse ${book.bookFormat} book.` };
  const baseUrl = localServerInfo ? localServerInfo.localUrl : '';
  return {
    ok: true,
    bookId: book.id,
    streamUrl: `${baseUrl}/stream/${encodeURIComponent(book.id)}${book.ext || ''}`,
    ...toc,
  };
});

ipcMain.handle('ereader:book-chapter', async (_ev, bookId, chapterIndex = 0) => {
  const book = bookLibrary.getBook(bookId);
  if (!book) return { ok: false, error: 'Book not found' };
  const localFile = await bookLibrary.ensureBookLocalFile(book);
  let ch = formats.readBookChapter(localFile, chapterIndex);
  if (!ch) {
    const convFile = path.join(bookLibrary.cacheDir, 'converted', `${path.basename(localFile, path.extname(localFile))}.epub`);
    if (fs.existsSync(convFile)) ch = formats.readBookChapter(convFile, chapterIndex);
  }
  if (!ch) return { ok: false, error: 'Chapter not found' };
  return { ok: true, ...ch };
});

ipcMain.handle('ereader:book-search', async (_ev, bookId, query) => {
  const book = bookLibrary.getBook(bookId);
  if (!book) return { ok: false, hits: [] };
  const localFile = await bookLibrary.ensureBookLocalFile(book);
  return { ok: true, hits: formats.searchInsideBook(localFile, query) };
});

ipcMain.handle('ereader:update-progress', (_ev, bookId, progress) => {
  const stat = bookLibrary.updateProgress(bookId, progress);
  const book = bookLibrary.getBook(bookId);
  pushProgressRemote(book, stat);
  return { ok: true, stat };
});

ipcMain.handle('ereader:set-loved', (_ev, bookIds, loved = true) => {
  const changed = bookLibrary.setLoved(bookIds, loved);
  return { ok: true, changed, stats: bookLibrary.stats };
});

ipcMain.handle('ereader:set-finished', (_ev, bookIds, finished = true) => {
  const changed = bookLibrary.setBookFinished(bookIds, finished);
  return { ok: true, changed, stats: bookLibrary.stats };
});

ipcMain.handle('ereader:add-bookmark', (_ev, bookId, bm) => ({
  ok: true,
  stat: bookLibrary.addBookmark(bookId, bm),
}));

ipcMain.handle('ereader:remove-bookmark', (_ev, bookId, bmId) => ({
  ok: true,
  stat: bookLibrary.removeBookmark(bookId, bmId),
}));

ipcMain.handle('ereader:add-highlight', (_ev, bookId, hl) => ({
  ok: true,
  stat: bookLibrary.addHighlight(bookId, hl),
}));

ipcMain.handle('ereader:remove-highlight', (_ev, bookId, hlId) => ({
  ok: true,
  stat: bookLibrary.removeHighlight(bookId, hlId),
}));

ipcMain.handle('ereader:create-shelf', (_ev, data) => {
  const shelf = bookLibrary.createShelf(data);
  return { ok: true, shelf, shelves: bookLibrary.listShelves() };
});

ipcMain.handle('ereader:update-shelf', (_ev, shelfId, patch) => {
  const shelf = bookLibrary.updateShelf(shelfId, patch);
  return { ok: true, shelf, shelves: bookLibrary.listShelves() };
});

ipcMain.handle('ereader:delete-shelf', (_ev, shelfId) => ({
  ok: true,
  shelves: bookLibrary.deleteShelf(shelfId),
}));

ipcMain.handle('ereader:calibre-status', () => ({
  ok: true,
  status: calibreSdk.getCalibreStatus({ force: true }),
}));

ipcMain.handle('ereader:calibre-convert', async (_ev, { bookId, targetFormat = 'epub', saveBesideSource = false } = {}) => {
  const book = bookLibrary.getBook(bookId);
  if (!book) throw new Error('Book not found');
  const localFile = await bookLibrary.ensureBookLocalFile(book);
  const outDir = saveBesideSource && fs.existsSync(path.dirname(localFile))
    ? path.dirname(localFile)
    : path.join(bookLibrary.cacheDir, 'converted');
  const res = await calibreSdk.convertBookFormat({
    inputPath: localFile,
    targetFormat,
    outputDir: outDir,
    title: book.title,
    author: book.author,
  });
  if (res.outputPath) {
    bookLibrary.addLocalFiles([res.outputPath]);
  }
  return { ok: true, ...res, ...buildRendererState() };
});

ipcMain.handle('ereader:openlibrary-search', async (_ev, query) => {
  const results = await calibreSdk.fetchOpenLibraryMetadata(query);
  return { ok: true, results };
});

ipcMain.handle('ereader:ai-reading-list', async (_ev, payload = {}) => {
  const curated = await generateAiReadingList({
    prompt: payload.prompt,
    books: bookLibrary.books,
    agentOptions: payload.agentOptions || {},
  });
  const shelf = bookLibrary.createShelf({
    name: curated.name,
    description: curated.description,
    bookIds: curated.bookIds,
  });
  return { ok: true, curated, shelf, shelves: bookLibrary.listShelves() };
});

ipcMain.handle('ereader:discover-media-servers', async () => {
  if (!mediaServiceClient?.discoverMediaServersOnLan) return { ok: true, servers: [] };
  return mediaServiceClient.discoverMediaServersOnLan({ configDir: CONFIG_DIR });
});

ipcMain.handle('ereader:connect-media-server', async (_ev, input = {}) => {
  const url = input.url || input.endpoint;
  if (mediaServiceClient?.saveMediaServer) {
    await mediaServiceClient.saveMediaServer({ url, name: input.name }, { configDir: CONFIG_DIR });
  }
  await bookLibrary.addFolder(url, { label: input.name || '', kind: 'media-service' });
  return { ok: true, ...buildRendererState() };
});

ipcMain.handle('ereader:speak-text', async (_ev, text) => {
  const clean = String(text || '').trim().slice(0, 2500);
  if (!clean) return { ok: false };
  if (activeSpeechProc) {
    try { activeSpeechProc.kill('SIGTERM'); } catch {}
    activeSpeechProc = null;
  }
  const voiceCli = path.resolve(__dirname, '..', 'robos-cli', 'robos-voice');
  if (fs.existsSync(voiceCli)) {
    activeSpeechProc = spawn(voiceCli, ['speak', clean], { stdio: 'ignore' });
    activeSpeechProc.once('exit', () => { activeSpeechProc = null; });
    return { ok: true, engine: 'robos-voice' };
  }
  return { ok: false, fallbackBrowserTts: true };
});

ipcMain.handle('ereader:stop-speaking', () => {
  if (activeSpeechProc) {
    try { activeSpeechProc.kill('SIGTERM'); } catch {}
    activeSpeechProc = null;
  }
  return { ok: true };
});

ipcMain.handle('ereader:copy-text', (_ev, text) => {
  clipboard.writeText(String(text || ''));
  return { ok: true };
});

ipcMain.handle('ereader:open-external', (_ev, url) => {
  if (/^https?:\/\//i.test(String(url || ''))) {
    shell.openExternal(url);
  }
  return { ok: true };
});

ipcMain.handle('ereader:reveal-in-folder', (_ev, bookId) => {
  const book = bookLibrary.getBook(bookId);
  if (book?.filePath && fs.existsSync(book.filePath)) {
    shell.showItemInFolder(book.filePath);
    return { ok: true };
  }
  return { ok: false };
});

ipcMain.handle('ereader:delete-books-from-disk', async (_ev, bookIds) => {
  const res = await bookLibrary.deleteBooksFromDisk(bookIds);
  const state = buildRendererState();
  broadcastState();
  return {
    ...state,
    ...res,
    ok: Boolean(res.ok || res.partialSuccess),
  };
});

ipcMain.handle('ereader:list-smart-speakers', async (_ev, opts = {}) => {
  if (!smartSpeakerVolLib) return { ok: true, speakers: [] };
  const speakers = await smartSpeakerVolLib.listSmartSpeakers({
    configDir: CONFIG_DIR,
    includeTvs: false,
    scanLan: Boolean(opts?.scanLan),
    probeStatus: opts?.probeStatus !== false,
  });
  return { ok: true, speakers };
});

ipcMain.handle('ereader:set-smart-speaker-volume', async (_ev, payload = {}) => {
  if (!smartSpeakerVolLib) return { ok: false, error: 'Smart speaker volume module unavailable' };
  return smartSpeakerVolLib.setSmartSpeakerVolume({
    ...payload,
    configDir: CONFIG_DIR,
    includeTvs: false,
  });
});

// ── Window & Embedded Stream/OPDS Server Lifecycle ───────────────────────────

async function createWindow() {
  const iconPng = path.join(__dirname, 'icon.png');
  const iconSvg = path.join(__dirname, 'icon.svg');

  mainWindow = new BrowserWindow({
    width: 1440,
    height: 900,
    minWidth: 980,
    minHeight: 640,
    title: 'RobOS eReader',
    backgroundColor: '#15120f',
    icon: fs.existsSync(iconPng) ? iconPng : iconSvg,
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      plugins: true, // Enable Chromium built-in PDF viewer inside <iframe>
    },
  });

  await mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));

  if (debugSnapshotLib) {
    try {
      if (typeof debugSnapshotLib.registerSnapshotIPC === 'function') {
        debugSnapshotLib.registerSnapshotIPC(mainWindow);
      }
      if (typeof debugSnapshotLib.startDebugServer === 'function') {
        debugSnapshotLib.startDebugServer(mainWindow, DEBUG_PORT, 'ereader');
      }
    } catch {}
  }

  if (typeof process.send === 'function') {
    try { process.send({ type: 'robos:window-ready', id: 'ereader' }); } catch {}
  }
}

app.on('second-instance', () => {
  if (!mainWindow || mainWindow.isDestroyed()) {
    if (app.isReady()) createWindow();
    return;
  }
  if (mainWindow.isMinimized()) mainWindow.restore();
  mainWindow.show();
  mainWindow.focus();
});

app.whenReady().then(async () => {
  // Start local stream + cover + Calibre/OPDS server on ephemeral loopback port
  const srv = createEreaderServer({
    bookLibrary,
    host: '127.0.0.1',
    port: 0,
    onReload: broadcastState,
  });
  localServerInfo = await srv.start();

  // Write `~/.config/robos/ereader-control.json` so `media-service-client` & CLI can reload live!
  try {
    fs.mkdirSync(CONFIG_DIR, { recursive: true });
    fs.writeFileSync(path.join(CONFIG_DIR, 'ereader-control.json'), JSON.stringify({
      port: localServerInfo.port,
      url: localServerInfo.localUrl,
      pid: process.pid,
      updatedAt: new Date().toISOString(),
    }, null, 2));
  } catch {}

  await createWindow();

  // Background refresh of configured folders (e.g., 192.168.1.25 Media Service or SSH) after window appears
  setTimeout(() => {
    bookLibrary.syncFolder(null).then(() => broadcastState()).catch(() => {});
  }, 800);
});

app.on('window-all-closed', () => {
  app.quit();
});
