'use strict';

let app, BrowserWindow, ipcMain, dialog, shell;
try {
  ({ app, BrowserWindow, ipcMain, dialog, shell } = require('electron'));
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
  dialog = {};
  shell = { openExternal: async () => {} };
}

const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');

const HOME_DIR = process.env.HOME || os.homedir();
const CONFIG_DIR = process.env.ROBOS_CONFIG_DIR || path.join(HOME_DIR, '.config', 'robos');
const CLIENT_CONFIG_FILE = path.join(CONFIG_DIR, 'nearby-flight-client.json');
const SNAPSHOT_PORT = Number(process.env.ROBOS_DEBUG_PORT || 19239);
const DEFAULT_SERVICE_URL = process.env.ROBOS_NEARBY_FLIGHT_URL || 'http://192.168.1.25:19240';

try {
  const { setupGlobalErrorHandlers } = require('../robos-lib/logger');
  setupGlobalErrorHandlers('nearby-flight-notifier', dialog);
} catch {
  try {
    const { setupGlobalErrorHandlers } = require('/usr/local/share/robos/robos-lib/logger');
    setupGlobalErrorHandlers('nearby-flight-notifier', dialog);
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

function normalizeServerUrl(url) {
  let s = String(url || '').trim();
  if (!s) s = DEFAULT_SERVICE_URL;
  if (!/^https?:\/\//i.test(s)) s = `http://${s}`;
  return s.replace(/\/+$/, '');
}

function loadClientPrefs() {
  try {
    if (fs.existsSync(CLIENT_CONFIG_FILE)) {
      const parsed = JSON.parse(fs.readFileSync(CLIENT_CONFIG_FILE, 'utf8'));
      return {
        serviceUrl: normalizeServerUrl(parsed.serviceUrl || DEFAULT_SERVICE_URL),
      };
    }
  } catch {}
  return { serviceUrl: normalizeServerUrl(DEFAULT_SERVICE_URL) };
}

function saveClientPrefs(prefs) {
  const clean = {
    serviceUrl: normalizeServerUrl(prefs?.serviceUrl || DEFAULT_SERVICE_URL),
    updatedAt: new Date().toISOString(),
  };
  fs.mkdirSync(CONFIG_DIR, { recursive: true });
  fs.writeFileSync(CLIENT_CONFIG_FILE, JSON.stringify(clean, null, 2));
  return clean;
}

async function serviceRequest(pathname, options = {}) {
  const prefs = loadClientPrefs();
  const baseUrl = normalizeServerUrl(options.serviceUrl || prefs.serviceUrl);
  const url = `${baseUrl}${pathname}`;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), options.timeoutMs || 12000);
  try {
    const res = await fetch(url, {
      method: options.method || 'GET',
      signal: controller.signal,
      headers: {
        Accept: 'application/json',
        ...(options.body ? { 'Content-Type': 'application/json' } : {}),
      },
      body: options.body ? JSON.stringify(options.body) : undefined,
    });
    const text = await res.text();
    let json = null;
    try {
      json = text ? JSON.parse(text) : {};
    } catch {
      json = { ok: false, error: `Invalid response from server (${res.status})` };
    }
    if (!res.ok && json && json.ok === undefined) {
      json.ok = false;
    }
    return {
      ...json,
      _httpStatus: res.status,
      _serviceUrl: baseUrl,
    };
  } catch (err) {
    return {
      ok: false,
      unreachable: true,
      _serviceUrl: baseUrl,
      error: err.name === 'AbortError'
        ? `Timed out connecting to ${baseUrl}`
        : `Cannot reach Nearby Flight Service at ${baseUrl}: ${err.message}`,
    };
  } finally {
    clearTimeout(timer);
  }
}

const userDataDir = path.join(CONFIG_DIR, 'electron', 'nearby-flight-notifier');
app.setName?.('robos-nearby-flight-notifier');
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
    title: 'RobOS Nearby Flight Notifier',
    width: 1200,
    height: 820,
    minWidth: 920,
    minHeight: 660,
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
      _debugServer.startDebugServer(mainWindow, SNAPSHOT_PORT, 'nearby-flight-notifier');
    } catch {}
  }

  mainWindow.on?.('closed', () => {
    mainWindow = null;
  });

  return mainWindow;
}

function registerIpc() {
  ipcMain.handle('client:getPrefs', async () => loadClientPrefs());
  ipcMain.handle('client:setServiceUrl', async (_ev, serviceUrl) => {
    const saved = saveClientPrefs({ serviceUrl });
    const health = await serviceRequest('/api/health', { serviceUrl: saved.serviceUrl, timeoutMs: 5000 });
    return { ok: !health.unreachable, prefs: saved, health };
  });

  ipcMain.handle('flight:getStatus', async () => serviceRequest('/api/status'));
  ipcMain.handle('flight:geocode', async (_ev, address) =>
    serviceRequest('/api/geocode', { method: 'POST', body: { address }, timeoutMs: 12000 })
  );
  ipcMain.handle('flight:saveConfig', async (_ev, configPatch) =>
    serviceRequest('/api/config', { method: 'PUT', body: configPatch, timeoutMs: 12000 })
  );
  ipcMain.handle('flight:resetConfig', async () =>
    serviceRequest('/api/config/reset', { method: 'POST', body: {} })
  );
  ipcMain.handle('flight:pollNow', async (_ev, opts) =>
    serviceRequest('/api/poll', { method: 'POST', body: opts || { notify: true, force: true }, timeoutMs: 15000 })
  );
  ipcMain.handle('flight:listSpeakers', async () => serviceRequest('/api/speakers'));
  ipcMain.handle('flight:scanSpeakers', async () =>
    serviceRequest('/api/speakers/scan', { method: 'POST', body: {}, timeoutMs: 12000 })
  );
  ipcMain.handle('flight:testSpeaker', async (_ev, payload) =>
    serviceRequest('/api/speakers/test', { method: 'POST', body: payload || {}, timeoutMs: 25000 })
  );
  ipcMain.handle('flight:clearHistory', async (_ev, resetCooldowns) =>
    serviceRequest('/api/history/clear', { method: 'POST', body: { resetCooldowns: Boolean(resetCooldowns) } })
  );
  ipcMain.handle('flight:enrich', async (_ev, payload) =>
    serviceRequest('/api/flight/enrich', { method: 'POST', body: payload || {}, timeoutMs: 8000 })
  );
  ipcMain.handle('app:openExternal', async (_ev, url) => {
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

app.on?.('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit?.();
});

module.exports = { createMainWindow, loadClientPrefs, saveClientPrefs, serviceRequest };
