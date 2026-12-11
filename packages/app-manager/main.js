'use strict';
const { app, BrowserWindow, ipcMain, shell, dialog } = require('electron'); // dialog: fatal startup errors only
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { spawn } = require('node:child_process');
const { paths } = require('./lib/paths.cjs');
const { integration } = require('./lib/integration.cjs');
const { Manager } = require('./lib/manager.cjs');
const { activeApps } = require('./lib/leases.cjs');
const { source: sourceMode } = require('./lib/source.cjs');
const locations = paths();
const id = process.argv.find(arg => arg.startsWith('--app='))?.slice(6);
if (id) {
  require('./lib/app-host.cjs').start(id, locations);
} else {
  app.setName('robos-app-manager');
  if (process.platform === 'linux') app.setDesktopName('robos-app-manager.desktop');
  const profile = path.join(os.homedir(), '.config/robos/electron/app-manager');
  fs.mkdirSync(profile, { recursive: true }); app.setPath('userData', profile);
  if (!app.requestSingleInstanceLock()) { app.quit(); } else {
    let window, manager;
    const running = new Map();
    const image = process.env.APPIMAGE;
    const macBundle = process.platform === 'darwin' && app.isPackaged ? path.resolve(path.dirname(process.execPath), '../..') : null;
    const fromDiskImage = macBundle && !macBundle.startsWith('/Applications/') && !macBundle.startsWith(path.join(os.homedir(), 'Applications') + path.sep);
    const executable = process.platform === 'linux' && image ? locations.image : fromDiskImage ? path.join(locations.macManager, 'Contents/MacOS/RobOS') : process.execPath;
    const native = integration({ locations, executable, host: path.dirname(__filename), packaged: app.isPackaged, shell });
    // Questions are asked inside the window, never in native dialogs: those block the window,
    // look foreign on GNOME and can't be driven by tests or by an agent operating the app.
    const pendingAsks = new Map(); let askCount = 0, defaultsRunning = false, closing = false;
    function ask({ message, detail = '', buttons = ['OK'], cancelId = 0, danger = false }) {
      if (!window || window.isDestroyed()) return Promise.resolve(cancelId);
      const id = ++askCount;
      return new Promise(resolve => {
        pendingAsks.set(id, { resolve, cancelId });
        window.webContents.send('manager:ask', { id, message, detail, buttons, cancelId, danger });
      });
    }
    const show = () => { if (window) { if (window.isMinimized()) window.restore(); window.show(); window.focus(); } };
    // The .deb is owned by the system, so finishing its removal needs the admin prompt.
    async function removeSystemPackage() {
      const name = require('./package.json').name;
      const code = await new Promise(resolve => {
        const child = spawn('pkexec', ['apt-get', 'remove', '-y', name], { stdio: 'ignore' });
        child.once('error', () => resolve(-1)); child.once('exit', resolve);
      });
      if (code !== 0) await ask({ message: 'Your RobOS apps were removed.', detail: `To finish removing App Manager, run:\n\nsudo apt remove ${name}` });
    }
    const removeRequested = argv => argv.find(arg => arg.startsWith('--remove='))?.slice(9);
    async function remove(ids, all = false) {
      if (manager.busy) throw new Error('Another operation is in progress');
      if (typeof ids === 'string') ids = [ids];
      const preview = manager.previewUninstall(ids, { all });
      if (!preview.items.length) return manager.state();
      const active = new Set(activeApps(locations.root));
      if (preview.items.some(item => active.has(item.id))) throw new Error('Close the selected RobOS apps before removing them');
      const message = all ? 'Uninstall all RobOS apps?' : preview.apps.length === 1 ? `Uninstall ${preview.apps[0].label}?` : `Uninstall ${preview.apps.length} selected apps?`;
      const names = preview.apps.map(item => item.label);
      const summary = names.length > 12 ? `${names.slice(0, 12).join('\n')}\n…and ${names.length - 12} more apps.` : names.join('\n');
      const response = await ask({ buttons: ['Keep apps', 'Uninstall'], danger: true,
        message, detail: `${summary}\n\nSelected apps, their shortcuts and unused shared components will be removed. RobOS App Manager and personal settings will be kept.` });
      if (response !== 1) return { ...manager.state(), cancelled: true };
      return all ? manager.uninstallAll() : manager.uninstall(ids);
    }
    app.on('second-instance', (_event, argv) => { show(); const id = removeRequested(argv); if (id) remove(id).catch(error => window?.webContents.send('manager:notice', `Could not remove app: ${error.message}`)); });
    app.whenReady().then(async () => {
      fs.mkdirSync(path.join(os.homedir(), '.config/robos/logs'), { recursive: true });
      const logger = require('pino')({ name: 'app-manager' }, require('pino').destination(path.join(os.homedir(), '.config/robos/logs/app-manager.ndjson')));
      manager = new Manager({ locations, native, version: require('./package.json').version, logger });
      try { manager.loadCached(); } catch (error) { logger.warn({ err: error }, 'Ignoring invalid cached catalog'); }
      if (image) native.installManager(image);
      if (process.platform === 'linux' && app.isPackaged) {
        if (!image) native.adoptSystemManager();
        native.pinManager();
        // Keep existing entries current across upgrades and a move between AppImage and .deb.
        for (const item of Object.values(manager.installed)) if (item.kind === 'app') native.writeEntry(item);
      }
      if (fromDiskImage) native.installManager(macBundle);
      if (process.platform === 'linux') native.refreshFolder(Object.values(manager.installed));
      // Keep Start menu shortcuts current (names and target) across upgrades.
      if (process.platform === 'win32') for (const item of Object.values(manager.installed)) if (item.kind === 'app') { try { native.shortcut(item); } catch (error) { logger.warn({ err: error, id: item.id }, 'Could not refresh Start menu shortcut'); } }
      ipcMain.handle('manager:state', () => manager.state());
      ipcMain.handle('manager:answer', (_event, id, response) => {
        const waiting = pendingAsks.get(id); if (!waiting) return;
        pendingAsks.delete(id); waiting.resolve(Number.isInteger(response) ? response : waiting.cancelId);
      });
      // First launch: install the default apps (RobOS Preferences) and open Preferences on
      // cloud backup, so connecting Google Drive is the first thing offered.
      async function setUpDefaults() {
        // Run from a clone (App Manager *FS), a developer picks their apps in Run from source.
        if (process.env.ROBOS_SOURCE_APP || activeApps(locations.root).length) return;
        let ids = [];
        // A background install the person didn't start: closing the window cancels it (it is
        // retried next launch) instead of refusing to close.
        defaultsRunning = true;
        try { ids = await manager.installDefaults(); } catch (error) { logger.warn({ err: error }, 'Could not install default apps'); return; }
        finally { defaultsRunning = false; }
        if (closing) return;
        if (!ids.length) return;
        const labels = ids.map(id => manager.installed[id]?.label || id).join(', ');
        if (!window.isDestroyed()) window.webContents.send('manager:notice', `${labels} installed. Back up your RobOS settings, libraries and watch history to Google Drive there.`);
        if (ids.includes('robos-preferences') && !process.env.ROBOS_NO_DEFAULT_LAUNCH) {
          try {
            const file = path.join(os.homedir(), '.config/robos/open-requests/robos-preferences.json');
            fs.mkdirSync(path.dirname(file), { recursive: true });
            fs.writeFileSync(file, JSON.stringify({ section: 'config_sync', tab: 'vault', reason: 'first-run', at: Date.now() }));
          } catch {}
          launchApp('robos-preferences').catch(error => logger.warn({ err: error }, 'Could not open RobOS Preferences'));
        }
      }
      ipcMain.handle('manager:refresh', async () => {
        const state = await manager.refresh();
        setUpDefaults();
        return state;
      });
      ipcMain.handle('manager:preview', (_event, ids) => manager.preview(ids));
      ipcMain.handle('manager:install', async (_event, ids) => {
        const active = activeApps(locations.root);
        if (active.length && manager.preview(ids).items.length) throw new Error('Close running RobOS apps before installing or updating shared components');
        const result = await manager.install(ids);
        setTimeout(() => native.refreshFolder(Object.values(manager.installed)), 3000).unref?.();
        return result;
      });
      ipcMain.handle('manager:cancel', () => manager.cancel());
      // Run from source: "<App> *FS" entries that run each app from a git clone (lib/source.cjs).
      const source = sourceMode({ root: locations.root });
      ipcMain.handle('source:state', () => source.state());
      ipcMain.handle('source:use', async (_event, dir) => {
        if (typeof dir !== 'string' || !dir.trim()) throw new Error('Enter the folder of your RobOS clone');
        // "~/source/robos" as typed in the window.
        source.use(path.resolve(dir.trim().replace(/^~(?=$|[\\/])/, os.homedir())));
        return source.state();
      });
      ipcMain.handle('source:set', async (_event, ids, on) => { await source.set(ids, !!on); return source.state(); });
      ipcMain.handle('manager:uninstall', (_event, id) => remove(id));
      ipcMain.handle('manager:uninstall-all', () => remove([], true));
      ipcMain.handle('manager:launch', (_event, id) => launchApp(id));
      async function launchApp(id) {
        if (!manager.installed[id] || manager.installed[id].kind !== 'app') throw new Error('Install this app first');
        if (activeApps(locations.root).includes(id)) throw new Error('This app is already running. Switch to its open window.');
        const env = { ...process.env }; delete env.ELECTRON_RUN_AS_NODE;
        const logDir = path.join(os.homedir(), '.config/robos/logs'); fs.mkdirSync(logDir, { recursive: true });
        const log = fs.openSync(path.join(logDir, `${id}.log`), 'a');
        let child;
        try { child = spawn(executable, [...(app.isPackaged ? [] : [path.dirname(__filename)]), `--app=${id}`], { env, stdio: ['ignore', log, log, 'ipc'] }); }
        finally { fs.closeSync(log); }
        running.set(id, child); child.once('exit', () => running.delete(id));
        return new Promise((resolve, reject) => {
          const finish = error => { clearTimeout(timer); child.removeAllListeners('message'); child.removeListener('exit', failed); if (child.connected) child.disconnect(); error ? reject(error) : resolve(true); };
          const failed = code => finish(new Error(`App exited before opening a window (${code}). See ${path.join(logDir, `${id}.log`)}`));
          const timer = setTimeout(() => finish(new Error(`The app did not open a window. See ${path.join(logDir, `${id}.log`)}`)), 30000);
          child.once('error', error => finish(error)); child.once('exit', failed);
          child.on('message', message => { if (message?.type === 'robos:window-ready' && message.id === id) finish(); });
        });
      }
      ipcMain.handle('manager:remove-all', async () => {
        if (activeApps(locations.root).length) throw new Error('Close your running RobOS apps first');
        const response = await ask({ buttons: ['Keep RobOS', 'Uninstall RobOS'], danger: true,
          message: 'Uninstall RobOS and all managed apps?', detail: 'This removes the manager, every downloaded RobOS app and their native launchers. Personal app data and settings are kept.' });
        if (response !== 1) return;
        await manager.removeAll();
        if (process.platform === 'win32' && app.isPackaged) {
          const uninstaller = path.join(path.dirname(process.execPath), 'Uninstall RobOS.exe');
          if (fs.existsSync(uninstaller)) { const child = spawn(uninstaller, [], { detached: true, stdio: 'ignore' }); child.unref(); }
        } else if (process.platform === 'linux') {
          native.removeManager();
          if (app.isPackaged && !image) await removeSystemPackage();
        } else if (process.platform === 'darwin' && macBundle?.endsWith('/RobOS.app')) {
          await shell.trashItem(fromDiskImage ? locations.macManager : macBundle);
        }
        app.quit();
      });
      window = new BrowserWindow({ width: 1180, height: 850, minWidth: 960, minHeight: 600, backgroundColor: '#202020', autoHideMenuBar: true,
        ...(app.isPackaged && process.platform === 'linux' ? { icon: path.join(__dirname, 'icon.png') } : {}),
        webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, sandbox: true } });
      window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
      window.webContents.on('will-navigate', event => event.preventDefault());
      manager.on('state', state => { if (!window.isDestroyed()) window.webContents.send('manager:state', state); });
      manager.on('progress', value => { if (!window.isDestroyed()) window.webContents.send('manager:progress', value); });
      window.on('close', event => {
        if (!manager.busy) return;
        event.preventDefault();
        if (defaultsRunning) {
          closing = true; manager.cancel();
          const done = () => { if (!manager.busy) { manager.off('state', done); if (!window.isDestroyed()) window.close(); } };
          manager.on('state', done); done();
          return;
        }
        window.webContents.send('manager:notice', 'Wait for the operation to finish or cancel the download before closing.');
      });
      await window.loadFile(path.join(__dirname, 'renderer/index.html'));
      try {
        const { registerSnapshotIPC, startDebugServer } = require('/usr/local/share/robos/robos-lib/dom-snapshot');
        registerSnapshotIPC(window); startDebugServer(window, 19207, 'app-manager');
      } catch { /* Shared diagnostics are optional in standalone builds. */ }
      source.refresh().catch(error => logger.warn({ err: error }, 'Could not refresh *FS entries'));
      const requested = removeRequested(process.argv); if (requested) await remove(requested);
    }).catch(error => { dialog.showErrorBox('RobOS App Manager', error.stack || error.message); app.quit(); });
    app.on('window-all-closed', () => app.quit());
  }
}
