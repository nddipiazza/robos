'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { app, BrowserWindow, shell } = require('electron');

const adminUrl = 'http://127.0.0.1:19407';
let ssh;

async function healthy() {
  try {
    const response = await fetch(adminUrl + '/health', { signal: AbortSignal.timeout(500), redirect: 'error' });
    return response.ok && (await response.json()).service === 'robos-remote-access';
  } catch { return false; }
}

function startForward() {
  const file = path.join(os.homedir(), '.config', 'robos', 'services', 'hosts.json');
  let hosts;
  try {
    const configured = JSON.parse(fs.readFileSync(file, 'utf8'));
    hosts = Array.isArray(configured) ? configured : [configured];
  } catch { return; }
  const host = process.env.ROBOS_REMOTE_ACCESS_HOST_ID
    ? hosts.find(row => row.id === process.env.ROBOS_REMOTE_ACCESS_HOST_ID) : hosts[0];
  if (!host || !/^[a-z_][a-z0-9_.-]*$/i.test(host.user) || !/^[a-z0-9][a-z0-9.:-]*$/i.test(host.address)) return;
  const port = Number(host.port || 22);
  if (!Number.isInteger(port) || port < 1 || port > 65535) return;
  const args = ['-N', '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=yes', '-o', 'ConnectTimeout=6',
    '-o', 'ExitOnForwardFailure=yes', '-L', '127.0.0.1:19407:127.0.0.1:19407', '-p', String(port)];
  if (typeof host.identity === 'string' && host.identity) args.push('-i', host.identity);
  ssh = spawn('ssh', [...args, '--', host.user + '@' + host.address], { stdio: 'ignore', windowsHide: true });
  ssh.on('error', () => { ssh = null; });
  ssh.on('exit', () => { ssh = null; });
}

async function createWindow() {
  const win = new BrowserWindow({ width: 1080, height: 840, minWidth: 630, backgroundColor: '#101820',
    webPreferences: { sandbox: true, contextIsolation: true, nodeIntegration: false } });
  win.webContents.on('will-navigate', (event, url) => {
    if (new URL(url).origin !== adminUrl) event.preventDefault();
  });
  win.webContents.setWindowOpenHandler(({ url }) => {
    const target = new URL(url);
    if (target.protocol === 'https:' && !target.username && !target.password) void shell.openExternal(target.href);
    return { action: 'deny' };
  });
  if (!await healthy()) {
    startForward();
    for (let attempt = 0; ssh && attempt < 20 && !await healthy(); attempt++) {
      await new Promise(resolve => setTimeout(resolve, 250));
    }
  }
  if (await healthy()) await win.loadURL(adminUrl);
  else await win.loadFile(path.join(__dirname, 'renderer', 'connection.html'));
}

app.setName('RobOS Remote Access');
if (process.platform === 'linux') {
  app.commandLine.appendSwitch('disable-gpu');
  app.commandLine.appendSwitch('disable-dev-shm-usage');
}
if (!app.requestSingleInstanceLock()) app.quit();
else {
  app.whenReady().then(createWindow);
  app.on('activate', () => { if (!BrowserWindow.getAllWindows().length) void createWindow(); });
  app.on('second-instance', () => BrowserWindow.getAllWindows()[0]?.focus());
  app.on('before-quit', () => ssh?.kill());
  app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
}
