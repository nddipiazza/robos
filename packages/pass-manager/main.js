'use strict';

const { app, BrowserWindow, ipcMain, clipboard, dialog, shell, powerMonitor } = require('electron');
const { spawn } = require('child_process');
const readline = require('readline');
const path = require('path');
const fs = require('fs');
const os = require('os');

app.commandLine.appendSwitch('no-sandbox');
app.commandLine.appendSwitch('disable-gpu');
app.commandLine.appendSwitch('disable-dev-shm-usage');

const gotLock = app.requestSingleInstanceLock();
if (!gotLock) {
  app.quit();
  process.exit(0);
}

let kdbx = null;
let kdbxSync = null;
for (const dir of [
  path.resolve(__dirname, '..', 'robos-lib'),
  '/usr/local/share/robos/robos-lib',
]) {
  try {
    kdbx = require(path.join(dir, 'kdbx-vault'));
    try { kdbxSync = require(path.join(dir, 'kdbx-sync')); } catch {}
    break;
  } catch {}
}

let _debugServer = null;
try {
  const libPaths = [
    process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'dom-snapshot'),
    path.resolve(__dirname, '..', 'robos-lib', 'dom-snapshot'),
    '/usr/local/share/robos/robos-lib/dom-snapshot',
  ].filter(Boolean);
  for (const p of libPaths) {
    try { _debugServer = require(p); break; } catch {}
  }
} catch {}

let win = null;
let activeDbPath = kdbx ? kdbx.getDefaultKdbxPath() : path.join(os.homedir(), '.config', 'robos', 'vault', 'robos-passwords.kdbx');

function sendTouchStatus(payload) {
  if (win && !win.isDestroyed()) {
    win.webContents.send('kdbx:touch-status', payload);
  }
}

function sendSyncStatus(payload) {
  if (win && !win.isDestroyed()) {
    win.webContents.send('kdbx:sync-status', payload);
  }
}

// ── RobOS Server auto-sync ──────────────────────────────────────────────────
// After any change to the active vault (and after unlocking it) a linked vault is synced
// with the RobOS Pass Sync server when "Sync automatically" is on. Runs are serialized.

let syncTimer = null;
let syncChain = Promise.resolve();

function runSyncSerialized(fn) {
  const next = syncChain.then(fn, fn);
  syncChain = next.catch(() => {});
  return next;
}

function scheduleAutoSync(delayMs = 1200) {
  if (!kdbxSync) return;
  const st = kdbxSync.getSettings();
  if (!st.autoSync || !st.serverUrl || !st.hasToken || !kdbxSync.getLink(activeDbPath)) return;
  clearTimeout(syncTimer);
  const dbPath = activeDbPath;
  syncTimer = setTimeout(() => {
    sendSyncStatus({ phase: 'syncing', dbPath, auto: true });
    runSyncSerialized(() => kdbxSync.sync({ dbPath })).then((result) => {
      sendSyncStatus({ phase: 'done', dbPath, auto: true, result });
    });
  }, delayMs);
}

function afterChange(res) {
  if (res && res.ok) {
    invalidateVault();
    scheduleAutoSync();
  }
  return res;
}

// ── In-memory vault ─────────────────────────────────────────────────────────
// The whole unlocked vault is read once with a single `keepassxc-cli export` and kept in
// this (main) process. The renderer gets every field except passwords; a password crosses
// over only when it is revealed, copied or edited, and comes straight from this cache.
// The cache is dropped on lock, after any change, and whenever the .kdbx file changes on disk.

let vaultCache = null;

function invalidateVault() {
  vaultCache = null;
}

function fileMtime(p) {
  try { return fs.statSync(p).mtimeMs; } catch { return 0; }
}

function getVault({ reload = false } = {}) {
  const dbPath = path.resolve(activeDbPath);
  const st = kdbx.getVaultStatus({ dbPath });
  if (!st.initialized || st.locked) {
    invalidateVault();
    return { ok: true, locked: st.locked, notInitialized: !st.initialized, status: st, groups: [], entries: [] };
  }
  // Using the vault in this window counts as use: it postpones the idle auto-lock.
  if (kdbx.touchSession(dbPath)) seenUnlocked = true;
  if (reload || !vaultCache || vaultCache.dbPath !== dbPath || vaultCache.mtimeMs !== fileMtime(dbPath)) {
    const res = kdbx.loadVault({ dbPath });
    if (!res.ok || res.locked) {
      invalidateVault();
      return { ...res, status: st };
    }
    vaultCache = {
      ...res,
      byUuid: new Map(res.entries.map(e => [e.uuid, e])),
    };
  }
  return { ok: true, locked: false, status: st, cache: vaultCache };
}

function publicEntry(e) {
  const { password, ...rest } = e;
  return { ...rest, hasPassword: Boolean(password) };
}

function findCachedEntry(ref) {
  const v = getVault();
  if (!v.cache) return null;
  const key = ref && typeof ref === 'object' ? (ref.uuid || ref.path) : ref;
  return v.cache.byUuid.get(key) || v.cache.entries.find(e => e.path === key) || null;
}

// ── Clipboard (cleared after 10 seconds, like KeePassXC) ────────────────────

const CLIPBOARD_CLEAR_MS = 10000;
let clipboardTimer = null;
let clipboardValue = null;

/** Clear the clipboard now if it still holds what Pass Manager copied (used when locking). */
function clearCopiedSecret() {
  clearTimeout(clipboardTimer);
  if (clipboardValue !== null) {
    try { if (clipboard.readText() === clipboardValue) clipboard.clear(); } catch {}
    clipboardValue = null;
    if (win && !win.isDestroyed()) win.webContents.send('clipboard-cleared');
  }
}

function copyToClipboard(text) {
  const value = String(text || '');
  clipboard.writeText(value);
  clipboardValue = value;
  clearTimeout(clipboardTimer);
  clipboardTimer = setTimeout(() => {
    // Only clear it if the user has not copied something else since.
    try { if (clipboard.readText() === value) clipboard.clear(); } catch {}
    clipboardValue = null;
    if (win && !win.isDestroyed()) win.webContents.send('clipboard-cleared');
  }, CLIPBOARD_CLEAR_MS);
  return { ok: true, clearsInMs: CLIPBOARD_CLEAR_MS };
}

// ── Auto-lock ───────────────────────────────────────────────────────────────
// robos-lib ends a session after the idle / maximum time in the auto-lock settings, whichever
// app asks next. While this window is open we also check every 15 seconds, so the window locks
// itself on time, and we end every session when the screen locks or the computer goes to sleep.

const AUTO_LOCK_CHECK_MS = 15000;
let seenUnlocked = false;
let autoLockTimer = null;
const busWatchers = [];

function notifyLocked(reason) {
  invalidateVault();
  clearCopiedSecret();
  if (win && !win.isDestroyed()) win.webContents.send('kdbx:locked', { reason, dbPath: activeDbPath });
}

function checkAutoLock() {
  if (!kdbx) return;
  let ended = [];
  try { ended = kdbx.expireSessions(); } catch {}
  const unlocked = kdbx.isUnlocked(activeDbPath);
  const mine = ended.find(e => e.dbPath === path.resolve(activeDbPath));
  if (!unlocked && (seenUnlocked || mine)) notifyLocked(mine ? mine.reason : 'elsewhere');
  seenUnlocked = unlocked;
}

function lockEverything(reason) {
  if (!kdbx) return;
  const settings = kdbx.getAutoLockSettings();
  if (reason === 'screen-lock' && !settings.onScreenLock) return;
  if (reason === 'suspend' && !settings.onSuspend) return;
  const wasUnlocked = kdbx.isUnlocked(activeDbPath);
  try { kdbx.lockDatabase({ reason }); } catch {}
  if (wasUnlocked) notifyLocked(reason);
  seenUnlocked = false;
}

/**
 * Follow the desktop's screen locker and logind with `gdbus monitor`: GNOME and freedesktop
 * screensavers announce ActiveChanged(true) when the screen locks, `loginctl lock-session`
 * sends Session.Lock, and logind sends PrepareForSleep(true) before suspend.
 */
function watchDesktopLock() {
  if (process.platform !== 'linux') return;
  const watches = [
    ['--session', '--dest', 'org.gnome.ScreenSaver'],
    ['--session', '--dest', 'org.freedesktop.ScreenSaver'],
    ['--system', '--dest', 'org.freedesktop.login1'],
  ];
  for (const args of watches) {
    let child;
    try {
      child = spawn('gdbus', ['monitor', ...args], { stdio: ['ignore', 'pipe', 'ignore'] });
    } catch {
      continue;
    }
    child.on('error', () => {});
    readline.createInterface({ input: child.stdout }).on('line', (line) => {
      if (/ScreenSaver\.ActiveChanged \(true/.test(line) || /login1\.Session\.Lock \(\)/.test(line)) {
        lockEverything('screen-lock');
      } else if (/login1\.Manager\.PrepareForSleep \(true/.test(line)) {
        lockEverything('suspend');
      }
    });
    busWatchers.push(child);
  }
}

function startAutoLock() {
  checkAutoLock();
  autoLockTimer = setInterval(checkAutoLock, AUTO_LOCK_CHECK_MS);
  try {
    powerMonitor.on('suspend', () => lockEverything('suspend'));
    powerMonitor.on('lock-screen', () => lockEverything('screen-lock'));
  } catch {}
  watchDesktopLock();
}

app.on('will-quit', () => {
  clearInterval(autoLockTimer);
  for (const child of busWatchers) { try { child.kill(); } catch {} }
});

app.on('second-instance', () => {
  if (win) {
    if (win.isMinimized()) win.restore();
    win.focus();
    win.moveTop();
  }
});

app.setName('pass-manager');
if (process.platform === 'win32') app.setAppUserModelId('com.robos.pass-manager');
app.whenReady().then(() => {
  const iconPng = path.join(__dirname, 'icon.png');
  if (process.platform === 'darwin' && app.dock && fs.existsSync(iconPng)) {
    try { app.dock.setIcon(iconPng); } catch {}
  }
  win = new BrowserWindow({
    width: 1180,
    height: 760,
    minWidth: 820,
    minHeight: 540,
    title: 'Pass Manager',
    backgroundColor: '#2b2b2b',
    icon: fs.existsSync(iconPng) ? iconPng : path.join(__dirname, 'icon.svg'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  win.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  startAutoLock();
  win.setMenuBarVisibility(false);
  if (_debugServer) {
    try {
      if (typeof _debugServer.registerSnapshotIPC === 'function') {
        _debugServer.registerSnapshotIPC(win);
      }
      _debugServer.startDebugServer(win, 19113, 'pass-manager');
    } catch {}
  }
});

app.on('window-all-closed', () => app.quit());

// ── KeePassXC (.kdbx) + Physical Key IPC Handlers ───────────────────────────

ipcMain.handle('get-vault-status', (_, opts = {}) => {
  const dbPath = opts.dbPath || activeDbPath;
  activeDbPath = dbPath;
  return kdbx.getVaultStatus({ dbPath });
});

ipcMain.handle('list-entries', (_, opts = {}) => {
  const dbPath = (opts && opts.dbPath) || activeDbPath;
  return kdbx.listEntries({ dbPath });
});

ipcMain.handle('init-store', async (_, opts = {}) => {
  const dbPath = opts.dbPath || activeDbPath;
  activeDbPath = path.resolve(dbPath);
  const res = await kdbx.initDatabase({
    dbPath: activeDbPath,
    masterPassword: opts.passphrase || opts.masterPassword || '',
    enrollHardwareKey: Boolean(opts.enrollHardwareKey),
    hardwareOnly: Boolean(opts.hardwareOnly),
    requireBoth2FA: Boolean(opts.requireBoth2FA),
    pin: opts.pin || '',
    simulateHardware: Boolean(opts.simulateHardware),
    onStatus: (st) => sendTouchStatus(st),
  });
  return res;
});

ipcMain.handle('unlock-password', async (_, opts = {}) => {
  const dbPath = opts.dbPath || activeDbPath;
  activeDbPath = path.resolve(dbPath);
  const res = kdbx.unlockWithPassword({
    dbPath: activeDbPath,
    masterPassword: opts.masterPassword || opts.passphrase || '',
  });
  if (res.ok) { seenUnlocked = true; scheduleAutoSync(200); }
  return res;
});

ipcMain.handle('unlock-hardware-key', async (_, opts = {}) => {
  const dbPath = opts.dbPath || activeDbPath;
  activeDbPath = path.resolve(dbPath);
  const res = await kdbx.unlockWithHardwareKey({
    dbPath: activeDbPath,
    masterPassword: opts.masterPassword || '',
    pin: opts.pin || '',
    simulate: Boolean(opts.simulate),
    onStatus: (st) => sendTouchStatus(st),
  });
  if (res.ok) { seenUnlocked = true; scheduleAutoSync(200); }
  return res;
});

ipcMain.handle('enroll-hardware-key', async (_, opts = {}) => {
  const dbPath = opts.dbPath || activeDbPath;
  activeDbPath = path.resolve(dbPath);
  return kdbx.enrollHardwareKeyOnDatabase({
    dbPath: activeDbPath,
    masterPassword: opts.masterPassword || '',
    requireBoth2FA: Boolean(opts.requireBoth2FA),
    pin: opts.pin || '',
    simulate: Boolean(opts.simulate),
    onStatus: (st) => sendTouchStatus(st),
  });
});

ipcMain.handle('load-vault', (_, opts = {}) => {
  const v = getVault({ reload: Boolean(opts && opts.reload) });
  if (!v.cache) return v;
  const c = v.cache;
  return {
    ok: true,
    locked: false,
    status: v.status,
    databaseName: c.databaseName,
    rootName: c.rootName,
    groups: c.groups,
    entries: c.entries.map(publicEntry),
  };
});

// Full entry (password included) for the edit form, from memory.
ipcMain.handle('get-entry', async (_, ref) => {
  const e = findCachedEntry(ref);
  if (e) return { ok: true, ...e, entry: { ...e } };
  const entryPath = ref && typeof ref === 'object' ? ref.path : ref;
  return kdbx.getEntry({ dbPath: activeDbPath, entryPath });
});

ipcMain.handle('reveal-all-passwords', () => {
  const v = getVault();
  if (!v.cache) return { ok: false, locked: true };
  return { ok: true, passwords: Object.fromEntries(v.cache.entries.map(e => [e.uuid, e.password || ''])) };
});

ipcMain.handle('reveal-password', (_, ref) => {
  const e = findCachedEntry(ref);
  return e ? { ok: true, password: e.password || '' } : { ok: false, error: 'Entry not found.' };
});

const COPY_FIELDS = { username: 'username', password: 'password', url: 'url', notes: 'notes', title: 'title' };

ipcMain.handle('copy-field', (_, { ref, field } = {}) => {
  const e = findCachedEntry(ref);
  if (!e) return { ok: false, error: 'Entry not found.' };
  const key = COPY_FIELDS[field];
  if (!key) return { ok: false, error: `Unknown field: ${field}` };
  if (!e[key]) return { ok: false, empty: true, error: `This entry has no ${field}.` };
  return copyToClipboard(e[key]);
});

ipcMain.handle('copy-entry', async (_, ref) => {
  const e = findCachedEntry(ref);
  if (!e) return { ok: false, error: 'Entry not found.' };
  return copyToClipboard(e.password || '');
});

ipcMain.handle('copy-text', async (_, text) => copyToClipboard(text));

ipcMain.handle('open-url', async (_, ref) => {
  const e = findCachedEntry(ref);
  let url = String((e && e.url) || '').trim();
  if (!url) return { ok: false, error: 'This entry has no URL.' };
  if (!/^[a-z][a-z0-9+.-]*:/i.test(url)) url = `https://${url}`;
  if (!/^(https?|ftp|ssh|mailto):/i.test(url)) return { ok: false, error: 'Only web, mail, ssh and ftp links can be opened.' };
  await shell.openExternal(url);
  return { ok: true };
});

ipcMain.handle('window-action', (_, action) => {
  if (!win || win.isDestroyed()) return { ok: false };
  if (action === 'minimize') win.minimize();
  else if (action === 'quit') app.quit();
  return { ok: true };
});

ipcMain.handle('save-entry', async (_, opts = {}) => {
  const splitPath = (p) => {
    const i = String(p).lastIndexOf('/');
    return i >= 0 ? [p.slice(0, i), p.slice(i + 1)] : ['', String(p)];
  };
  const fields = {
    username: opts.username || '',
    password: opts.password || opts.value || '',
    url: opts.url || '',
    notes: opts.notes || '',
  };
  const v = vaultCache && vaultCache.dbPath === path.resolve(activeDbPath) ? vaultCache : null;
  let entryPath = opts.entryPath;
  let newTitle = '';
  let relocated = false;

  // Editing an entry whose title or group changed. A new title alone goes into the same
  // `edit` run; a new group needs `mv` first. Both keep the entry's UUID and history.
  if (opts.originalPath && opts.originalPath !== entryPath) {
    const [fromGroup] = splitPath(opts.originalPath);
    const [toGroup, toTitle] = splitPath(entryPath);
    if (fromGroup === toGroup) {
      newTitle = toTitle;
      entryPath = opts.originalPath;
    } else {
      const moved = kdbx.relocateEntry({
        dbPath: activeDbPath,
        from: opts.originalPath,
        title: toTitle,
        group: toGroup,
        knownGroupExists: Boolean(v && (!toGroup || v.groups.some(g => g.path === toGroup))),
      });
      if (!moved.ok) return afterChange(moved);
      entryPath = moved.entryPath;
      relocated = true;
    }
  }

  // What the in-memory vault already knows saves keepassxc-cli runs (each one derives the key).
  const known = {};
  if (v) {
    const [group] = splitPath(entryPath);
    known.knownExists = relocated || v.entries.some(e => e.path === entryPath);
    known.knownGroupExists = relocated || !group || v.groups.some(g => g.path === group);
  }
  const res = kdbx.saveEntry({ ...known, ...fields, newTitle, dbPath: activeDbPath, entryPath });
  if (!res.ok) return afterChange(res);

  // An edit of an entry we hold in memory: patch it there instead of re-reading the file.
  const cached = v && !relocated && res.updated ? v.entries.find(e => e.path === entryPath) : null;
  if (cached) {
    const [group, title] = splitPath(res.entryPath);
    Object.assign(cached, fields, { title, name: title, group, path: res.entryPath, modified: new Date().toISOString() });
    v.mtimeMs = fileMtime(v.dbPath);
    scheduleAutoSync();
    return res;
  }
  return afterChange(res);
});

// Backward-compatible IPC aliases
ipcMain.handle('add-entry', async (_, { entryPath, value, username, url, notes }) => {
  return afterChange(kdbx.saveEntry({
    dbPath: activeDbPath,
    entryPath,
    username: username || '',
    password: value || '',
    url: url || '',
    notes: notes || '',
  }));
});

ipcMain.handle('add-multiline', async (_, { entryPath, value }) => {
  const lines = String(value || '').split('\n');
  const password = lines[0] || '';
  let username = '';
  let url = '';
  const noteLines = [];
  for (const line of lines.slice(1)) {
    if (/^(login|user|username):\s*/i.test(line) && !username) {
      username = line.replace(/^(login|user|username):\s*/i, '').trim();
    } else if (/^url:\s*/i.test(line) && !url) {
      url = line.replace(/^url:\s*/i, '').trim();
    } else {
      noteLines.push(line);
    }
  }
  return afterChange(kdbx.saveEntry({
    dbPath: activeDbPath,
    entryPath,
    username,
    password,
    url,
    notes: noteLines.join('\n').trim(),
  }));
});

ipcMain.handle('delete-entry', async (_, entryPath) => {
  return afterChange(kdbx.deleteEntry({ dbPath: activeDbPath, entryPath }));
});

ipcMain.handle('rename-entry', async (_, { from, to }) => {
  return afterChange(kdbx.moveEntry({ dbPath: activeDbPath, from, to }));
});

ipcMain.handle('generate-password', async (_, opts = {}) => {
  return kdbx.generatePassword(opts);
});

ipcMain.handle('generate-entry', async (_, { entryPath, length, username, url, notes }) => {
  const gen = kdbx.generatePassword({ length: length || 32 });
  if (!gen.ok) return gen;
  return afterChange(kdbx.saveEntry({
    dbPath: activeDbPath,
    entryPath,
    username: username || '',
    password: gen.password,
    url: url || '',
    notes: notes || '',
  }));
});

ipcMain.handle('get-db-info', async () => {
  return kdbx.getDatabaseInfo({ dbPath: activeDbPath });
});

ipcMain.handle('get-lock-status', () => {
  const st = kdbx.getVaultStatus({ dbPath: activeDbPath });
  return { locked: st.locked, status: st };
});

ipcMain.handle('lock-store', (_, opts = {}) => {
  invalidateVault();
  clearCopiedSecret();
  const res = kdbx.lockDatabase({ dbPath: opts && opts.all ? undefined : activeDbPath });
  seenUnlocked = false;
  return res;
});

ipcMain.handle('autolock-get', () => ({ ok: true, autoLock: kdbx.getAutoLockSettings() }));

ipcMain.handle('autolock-set', (_, patch = {}) => {
  const res = kdbx.setAutoLockSettings(patch || {});
  // A shorter limit can end the current session straight away.
  checkAutoLock();
  return { ...res, status: kdbx.getVaultStatus({ dbPath: activeDbPath }) };
});

ipcMain.handle('open-unlock-dialog', () => {
  if (win) {
    win.show();
    win.focus();
  }
  return { ok: true };
});

ipcMain.handle('choose-kdbx-file', async (_, { mode = 'open' } = {}) => {
  if (mode === 'create') {
    const r = await dialog.showSaveDialog(win, {
      title: 'Create New KeePassXC (.kdbx) Keystore Archive',
      defaultPath: path.join(kdbx.getDefaultVaultDir(), 'my-keystore.kdbx'),
      filters: [{ name: 'KeePassXC Database (.kdbx)', extensions: ['kdbx'] }],
    });
    if (r.canceled || !r.filePath) return { ok: false, canceled: true };
    activeDbPath = r.filePath.endsWith('.kdbx') ? r.filePath : `${r.filePath}.kdbx`;
    return { ok: true, dbPath: activeDbPath, status: kdbx.getVaultStatus({ dbPath: activeDbPath }) };
  }
  const r = await dialog.showOpenDialog(win, {
    title: 'Open KeePassXC (.kdbx) Keystore Archive',
    defaultPath: kdbx.getDefaultVaultDir(),
    properties: ['openFile'],
    filters: [{ name: 'KeePassXC Database (.kdbx)', extensions: ['kdbx'] }],
  });
  if (r.canceled || !r.filePaths || !r.filePaths[0]) return { ok: false, canceled: true };
  activeDbPath = r.filePaths[0];
  kdbx.setActiveKdbxPath(activeDbPath);
  return { ok: true, dbPath: activeDbPath, status: kdbx.getVaultStatus({ dbPath: activeDbPath }) };
});

// ── Quick Import All from another .kdbx (keepassxc-cli merge) ───────────────

ipcMain.handle('import-list-candidates', () => {
  return kdbx.listImportCandidates({ dbPath: activeDbPath });
});

ipcMain.handle('import-choose-source', async () => {
  const r = await dialog.showOpenDialog(win, {
    title: 'Import All From Another KeePassXC (.kdbx) Database',
    defaultPath: kdbx.getDefaultVaultDir(),
    properties: ['openFile'],
    filters: [{ name: 'KeePassXC Database (.kdbx)', extensions: ['kdbx'] }],
  });
  if (r.canceled || !r.filePaths || !r.filePaths[0]) return { ok: false, canceled: true };
  return { ok: true, sourcePath: r.filePaths[0], isKdbx: kdbx.isKdbxFile(r.filePaths[0]) };
});

ipcMain.handle('import-choose-key-file', async () => {
  const r = await dialog.showOpenDialog(win, {
    title: 'Key File of the Database to Import From',
    properties: ['openFile'],
  });
  if (r.canceled || !r.filePaths || !r.filePaths[0]) return { ok: false, canceled: true };
  return { ok: true, keyFile: r.filePaths[0] };
});

ipcMain.handle('import-database', async (_, opts = {}) => {
  const res = kdbx.mergeDatabase({
    dbPath: activeDbPath,
    sourcePath: opts.sourcePath,
    sourcePassword: opts.sourcePassword || '',
    sourceKeyFile: opts.sourceKeyFile || '',
    sameCredentials: Boolean(opts.sameCredentials),
    dryRun: Boolean(opts.dryRun),
  });
  if (res.ok && res.changed) {
    invalidateVault();
    scheduleAutoSync();
  }
  return res;
});

// ── RobOS Server sync (RobOS Pass Sync server, :19237) ──────────────────────

const syncUnavailable = { ok: false, error: 'RobOS Pass Sync client (robos-lib/kdbx-sync) is not installed.' };

function syncHandler(channel, fn) {
  ipcMain.handle(channel, async (_, opts = {}) => {
    if (!kdbxSync) return syncUnavailable;
    try {
      return await fn(opts || {});
    } catch (e) {
      return { ok: false, error: e.message };
    }
  });
}

function syncAndNotify(fn) {
  return runSyncSerialized(fn).then((result) => {
    sendSyncStatus({ phase: 'done', dbPath: activeDbPath, auto: false, result });
    return result;
  });
}

syncHandler('sync-get-settings', () => kdbxSync.getSettings());
syncHandler('sync-save-settings', (o) => kdbxSync.saveSettings({
  serverUrl: o.serverUrl,
  token: o.token,
  deviceName: o.deviceName,
  autoSync: o.autoSync,
}));
syncHandler('sync-forget-server', () => kdbxSync.forgetServer());
syncHandler('sync-test', () => kdbxSync.testConnection());
syncHandler('sync-status', () => kdbxSync.getStatus({ dbPath: activeDbPath }));
syncHandler('sync-list-remote', () => kdbxSync.listRemoteVaults());
syncHandler('sync-publish', (o) => syncAndNotify(() => kdbxSync.publish({ dbPath: activeDbPath, name: o.name, description: o.description })));
syncHandler('sync-link', (o) => syncAndNotify(() => kdbxSync.link({ dbPath: activeDbPath, vaultId: o.vaultId, remotePassword: o.remotePassword })));
syncHandler('sync-unlink', () => kdbxSync.unlink({ dbPath: activeDbPath }));
syncHandler('sync-now', (o) => syncAndNotify(() => kdbxSync.sync({ dbPath: activeDbPath, remotePassword: o.remotePassword })));
syncHandler('sync-rename-remote', (o) => kdbxSync.renameRemoteVault({ vaultId: o.vaultId, name: o.name, description: o.description }));
syncHandler('sync-delete-remote', async (o) => {
  const r = await dialog.showMessageBox(win, {
    type: 'warning',
    buttons: ['Cancel', 'Delete From Server'],
    defaultId: 0,
    cancelId: 0,
    title: 'Delete Server Vault',
    message: `Delete "${o.name || o.vaultId}" and its revision history from the RobOS Server?`,
    detail: 'Local .kdbx files on this and other devices are kept; they stop syncing.',
  });
  if (r.response !== 1) return { ok: false, canceled: true };
  return kdbxSync.deleteRemoteVault({ vaultId: o.vaultId });
});
syncHandler('sync-revisions', (o) => kdbxSync.listRevisions({ vaultId: o.vaultId }));
syncHandler('sync-restore-revision', async (o) => {
  const r = await dialog.showMessageBox(win, {
    type: 'warning',
    buttons: ['Cancel', `Restore Revision ${o.revision}`],
    defaultId: 0,
    cancelId: 0,
    title: 'Restore Server Revision',
    message: `Roll this keystore back to revision ${o.revision}?`,
    detail: 'The revision becomes the newest copy on the server and replaces the local file. A copy of the current local file is kept next to it.',
  });
  if (r.response !== 1) return { ok: false, canceled: true };
  return syncAndNotify(() => kdbxSync.restoreRevision({ dbPath: activeDbPath, vaultId: o.vaultId, revision: o.revision }));
});
syncHandler('sync-download-revision', async (o) => {
  const r = await dialog.showSaveDialog(win, {
    title: 'Save Server Vault Revision As',
    defaultPath: path.join(kdbx.getDefaultVaultDir(), `${(o.name || 'vault').replace(/[^\w.-]+/g, '-')}-r${o.revision || 'latest'}.kdbx`),
    filters: [{ name: 'KeePassXC Database (.kdbx)', extensions: ['kdbx'] }],
  });
  if (r.canceled || !r.filePath) return { ok: false, canceled: true };
  const dest = r.filePath.endsWith('.kdbx') ? r.filePath : `${r.filePath}.kdbx`;
  return kdbxSync.downloadTo({ vaultId: o.vaultId, revision: o.revision == null ? null : o.revision, destPath: dest, overwrite: true });
});

// ── Google Drive mirror (configured on the RobOS Server) ────────────────────

syncHandler('sync-google-accounts', () => kdbxSync.googleAccounts());
syncHandler('sync-drive-set', (o) => kdbxSync.setDriveMirror({
  vaultId: o.vaultId,
  accountId: o.accountId,
  folder: o.folder,
  fileName: o.fileName,
  file: o.file,
}));
syncHandler('sync-drive-sync', (o) => kdbxSync.syncDriveMirror({ vaultId: o.vaultId }));
syncHandler('sync-drive-disable', async (o) => {
  const r = await dialog.showMessageBox(win, {
    type: 'question',
    buttons: ['Cancel', 'Stop Mirroring'],
    defaultId: 0,
    cancelId: 0,
    title: 'Stop Google Drive Mirror',
    message: `Stop mirroring "${o.name || 'this vault'}" to Google Drive?`,
    detail: 'The .kdbx file stays in Google Drive but no longer receives changes, and edits made to it are no longer picked up.',
  });
  if (r.response !== 1) return { ok: false, canceled: true };
  return kdbxSync.disableDriveMirror({ vaultId: o.vaultId });
});
syncHandler('sync-drive-create-vault', (o) => kdbxSync.createVaultFromDrive({ accountId: o.accountId, file: o.file, name: o.name }));
syncHandler('sync-discard-incoming', async (o) => {
  const r = await dialog.showMessageBox(win, {
    type: 'warning',
    buttons: ['Cancel', 'Discard'],
    defaultId: 0,
    cancelId: 0,
    title: 'Discard Google Drive Changes',
    message: 'Discard the copy edited on Google Drive without merging it?',
    detail: 'Entries added or changed only in that copy are lost, and the server copy is written back to Google Drive.',
  });
  if (r.response !== 1) return { ok: false, canceled: true };
  return kdbxSync.discardIncoming({ vaultId: o.vaultId, incomingId: o.incomingId });
});
ipcMain.handle('sync-drive-open', async (_, url) => {
  if (!/^https:\/\/drive\.google\.com\//.test(String(url || ''))) return { ok: false, error: 'Not a Google Drive link.' };
  await shell.openExternal(url);
  return { ok: true };
});
