'use strict';

let app, BrowserWindow, ipcMain, shell, dialog;
try {
  ({ app, BrowserWindow, ipcMain, shell, dialog } = require('electron'));
} catch (error) {
  if (process.versions.electron) throw error;
  app = {
    requestSingleInstanceLock: () => true,
    commandLine: { appendSwitch: () => {} },
    setName: () => {},
    setPath: () => {},
    whenReady: () => new Promise(() => {}),
    on: () => {},
    quit: () => {},
  };
  BrowserWindow = class {};
  ipcMain = { handle: () => {} };
  shell = { openExternal: async () => {}, openPath: async () => '' };
  dialog = {};
}

const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');

const HOME_DIR = process.env.HOME || os.homedir();
const CONFIG_DIR = process.env.ROBOS_CONFIG_DIR || path.join(HOME_DIR, '.config', 'robos');
const SNAPSHOT_PORT = 19237;

try {
  const { setupGlobalErrorHandlers } = require('../robos-lib/logger');
  setupGlobalErrorHandlers('robos-ipad', dialog);
} catch {
  try {
    const { setupGlobalErrorHandlers } = require('/usr/local/share/robos/robos-lib/logger');
    setupGlobalErrorHandlers('robos-ipad', dialog);
  } catch {}
}

let _debugServer = null;
for (const p of [
  process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'dom-snapshot'),
  path.resolve(__dirname, '..', 'robos-lib', 'dom-snapshot'),
  '/usr/local/share/robos/robos-lib/dom-snapshot',
].filter(Boolean)) {
  try {
    _debugServer = require(p);
    break;
  } catch {}
}

let ipadEngineModule = null;
for (const base of [
  process.env.ROBOS_LIB_PATH,
  path.resolve(__dirname, '..', 'robos-lib'),
  '/usr/local/share/robos/robos-lib',
].filter(Boolean)) {
  try {
    ipadEngineModule = require(path.join(base, 'ipad-engine'));
    break;
  } catch {}
}

const ipadEngine = ipadEngineModule.createIpadEngine({
  configDir: CONFIG_DIR,
  companionPort: Number(process.env.ROBOS_IPAD_COMPANION_PORT || ipadEngineModule.DEFAULT_COMPANION_PORT),
});

const userDataDir = path.join(CONFIG_DIR, 'electron', 'robos-ipad');
app.setName?.('robos-ipad');
app.setPath?.('userData', userDataDir);

if (process.env.ROBOS_TEST !== '1' && process.env.ROBOS_TEST_MODE !== '1') {
  const gotLock = app.requestSingleInstanceLock?.();
  if (gotLock === false) {
    app.quit();
    process.exit(0);
  }
}

app.commandLine?.appendSwitch('no-sandbox');
app.commandLine?.appendSwitch('disable-gpu');
app.commandLine?.appendSwitch('disable-dev-shm-usage');

let mainWindow = null;

function createMainWindow() {
  if (mainWindow && !mainWindow.isDestroyed?.()) {
    if (mainWindow.isMinimized?.()) mainWindow.restore();
    mainWindow.show();
    mainWindow.focus();
    return mainWindow;
  }

  const iconPng = path.join(__dirname, 'icon.png');
  mainWindow = new BrowserWindow({
    title: 'RobOS iPad Studio',
    width: 1180,
    height: 800,
    minWidth: 900,
    minHeight: 620,
    backgroundColor: '#0d1117',
    icon: fs.existsSync(iconPng) ? iconPng : path.join(__dirname, 'icon.svg'),
    show: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });

  mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  mainWindow.setMenuBarVisibility?.(false);

  if (_debugServer) {
    try {
      _debugServer.registerSnapshotIPC(mainWindow);
      _debugServer.startDebugServer(mainWindow, SNAPSHOT_PORT, 'robos-ipad');
    } catch {}
  }

  mainWindow.on?.('closed', () => {
    mainWindow = null;
  });

  return mainWindow;
}

function registerIpc() {
  ipcMain.handle('ipad:getOverview', async () => ipadEngine.getOverview());
  ipcMain.handle('ipad:discoverDevices', async () => ipadEngine.discoverDevices());
  ipcMain.handle('ipad:pairDevice', async (_ev, udid) => ipadEngine.pairDevice(udid));
  ipcMain.handle('ipad:revealDeveloperMode', async (_ev, udid) => ipadEngine.revealDeveloperMode(udid));
  ipcMain.handle('ipad:updateSettings', async (_ev, patch) => ipadEngine.updateSettings(patch || {}));
  ipcMain.handle('ipad:generateProject', async (_ev, templateId, opts) => ipadEngine.generateXtoolProject(templateId, opts || {}));
  ipcMain.handle('ipad:buildIpa', async (_ev, templateId, opts) => ipadEngine.buildIpa(templateId, opts || {}));
  ipcMain.handle('ipad:deployToIpad', async (_ev, templateId, opts) => ipadEngine.deployToIpad(templateId, opts || {}));
  ipcMain.handle('ipad:installSideStore', async (_ev, udid) => ipadEngine.installSideStore({ udid }));
  ipcMain.handle('ipad:removeLease', async (_ev, bundleId, udid) => ipadEngine.removeLease(bundleId, udid));
  ipcMain.handle('ipad:openTerminalSetup', async (_ev, mode) => ipadEngine.openInteractiveSetupTerminal(mode || 'setup'));

  ipcMain.handle('ipad:pickAndInstallIpa', async (_ev, udid) => {
    if (!dialog.showOpenDialog) return { ok: false, canceled: true };
    const picked = await dialog.showOpenDialog(mainWindow, {
      title: 'Select iPadOS .ipa File to Sign & Sideload',
      filters: [{ name: 'iOS App Package (.ipa)', extensions: ['ipa'] }],
      properties: ['openFile'],
    });
    if (picked.canceled || !picked.filePaths?.length) {
      return { ok: false, canceled: true };
    }
    return ipadEngine.installCustomIpa(picked.filePaths[0], { udid });
  });

  ipcMain.handle('ipad:exportMobileConfig', async (_ev, opts) => {
    let outFile = opts?.outFile || path.join(HOME_DIR, 'Downloads', 'robos-apps.mobileconfig');
    if (dialog.showSaveDialog && !opts?.outFile) {
      const saved = await dialog.showSaveDialog(mainWindow, {
        title: 'Save RobOS Zero-Expiry iPad Home Screen Profile (.mobileconfig)',
        defaultPath: outFile,
        filters: [{ name: 'Apple Configuration Profile', extensions: ['mobileconfig'] }],
      });
      if (saved.canceled || !saved.filePath) return { ok: false, canceled: true };
      outFile = saved.filePath;
    }
    const res = ipadEngine.generateMobileConfig({ ...opts, outFile });
    return { ok: true, ...res };
  });

  ipcMain.handle('ipad:toggleCompanionServer', async (_ev, enable) => {
    if (enable) {
      return ipadEngine.startCompanionServer();
    }
    return ipadEngine.stopCompanionServer();
  });

  ipcMain.handle('ipad:openPath', async (_ev, targetPath) => {
    if (!targetPath) return { ok: false };
    const err = await shell.openPath(String(targetPath));
    return { ok: !err, error: err || null };
  });

  ipcMain.handle('ipad:openExternal', async (_ev, url) => {
    if (!url || !/^https?:\/\//i.test(String(url))) return { ok: false };
    await shell.openExternal(String(url));
    return { ok: true };
  });
}

app.whenReady?.().then(() => {
  registerIpc();
  createMainWindow();
  app.on?.('activate', () => {
    if (!mainWindow) createMainWindow();
  });
});

app.on?.('window-all-closed', async () => {
  await ipadEngine.stopCompanionServer();
  if (process.platform !== 'darwin') app.quit?.();
});

module.exports = { createMainWindow, ipadEngine };
