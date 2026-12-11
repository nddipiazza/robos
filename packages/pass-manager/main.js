'use strict';

const { app, BrowserWindow, ipcMain, clipboard, dialog, shell } = require('electron');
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
  if (res && res.ok) scheduleAutoSync();
  return res;
}

app.on('second-instance', () => {
  if (win) {
    if (win.isMinimized()) win.restore();
    win.focus();
    win.moveTop();
  }
});

app.setName('pass-manager');
app.whenReady().then(() => {
  const iconPng = path.join(__dirname, 'icon.png');
  win = new BrowserWindow({
    width: 980,
    height: 660,
    minWidth: 780,
    minHeight: 520,
    title: 'RobOS Pass Manager (KeePassXC .kdbx + Physical Key Studio)',
    backgroundColor: '#0d1117',
    icon: fs.existsSync(iconPng) ? iconPng : path.join(__dirname, 'icon.svg'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  win.loadFile(path.join(__dirname, 'renderer', 'index.html'));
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
  if (res.ok) scheduleAutoSync(200);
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
  if (res.ok) scheduleAutoSync(200);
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

ipcMain.handle('get-entry', async (_, entryPath) => {
  return kdbx.getEntry({ dbPath: activeDbPath, entryPath });
});

ipcMain.handle('copy-entry', async (_, entryPath) => {
  const res = kdbx.getEntry({ dbPath: activeDbPath, entryPath });
  if (!res.ok) return res;
  clipboard.writeText(res.password || '');
  return { ok: true };
});

ipcMain.handle('copy-text', async (_, text) => {
  clipboard.writeText(String(text || ''));
  return { ok: true };
});

ipcMain.handle('save-entry', async (_, opts = {}) => {
  return afterChange(kdbx.saveEntry({
    dbPath: activeDbPath,
    entryPath: opts.entryPath,
    username: opts.username || '',
    password: opts.password || opts.value || '',
    url: opts.url || '',
    notes: opts.notes || '',
  }));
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

ipcMain.handle('lock-store', () => {
  const res = kdbx.lockDatabase({ dbPath: activeDbPath });
  return res;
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
  if (res.ok && res.changed) scheduleAutoSync();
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
