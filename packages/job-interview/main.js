'use strict';

const { app, BrowserWindow, ipcMain } = require('electron');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { InterviewRound } = require('./round.cjs');
const { dealJob } = require('./game.cjs');

const page = path.join(__dirname, 'renderer', 'index.html');
const pageUrl = pathToFileURL(page).href;
app.setName('robos-job-interview');
if (process.platform === 'linux') {
  for (const flag of ['no-sandbox', 'disable-gpu', 'disable-dev-shm-usage']) app.commandLine.appendSwitch(flag);
}

let window;
let job;
let round;
let voice;
const getVoice = () => {
  if (!voice) {
    const { InterviewVoice } = require('./voice.cjs');
    voice = new InterviewVoice();
  }
  return voice;
};

function handle(name, action) {
  ipcMain.handle(`job-interview:${name}`, async (event, ...args) => {
    if (event.sender !== window?.webContents || event.senderFrame?.url !== pageUrl) {
      return { error: 'Invalid interview window.' };
    }
    try {
      return { data: await action(...args) };
    } catch (error) {
      return { error: error.message.slice(0, 500) };
    }
  });
}

handle('deal', () => {
  round?.close();
  round = null;
  job = dealJob(job?.title);
  return job;
});

handle('open', async ({ mode, id }) => {
  if (!job || !['agy', 'practice'].includes(mode) || !Number.isSafeInteger(id)) {
    throw new Error('Choose an interviewer first.');
  }
  round?.close();
  const current = new InterviewRound(job, {
    mode,
    emit(type, data) {
      if (round === current && window && !window.isDestroyed()) {
        window.webContents.send('job-interview:round', { id, type, ...data });
      }
    },
  });
  round = current;
  await current.open();
});

handle('answer', text => {
  if (!round || typeof text !== 'string' || !text.trim() || text.length > 4000) {
    throw new Error('Enter an answer of up to 4,000 characters.');
  }
  return round.answer(text.trim());
});

handle('finish', () => {
  if (!round) throw new Error('Start an interview first.');
  return round.run(() => round.finish());
});

handle('warm-mic', () => { getVoice().warmMic(); });
handle('warm-voice', async () => { await getVoice().warmSpeech(); });
handle('transcribe', samples => getVoice().transcribe(samples));
handle('cancel-speech', () => { voice?.cancelSpeech(); });
handle('speak', (text, devil) => {
  if (typeof text !== 'string' || !text.trim() || text.length > 900) throw new Error('Invalid speech text.');
  return getVoice().speak(text, devil === true);
});

function createWindow() {
  window = new BrowserWindow({
    width: 1180, height: 790, minWidth: 660, minHeight: 640,
    title: 'Job Interview', icon: path.join(__dirname, 'icon.svg'), backgroundColor: '#101715',
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, sandbox: true },
  });
  const contents = window.webContents;
  contents.setWindowOpenHandler(() => ({ action: 'deny' }));
  contents.on('will-navigate', event => event.preventDefault());
  contents.session.setPermissionCheckHandler((sender, permission, _origin, details) =>
    sender === contents && permission === 'media' && details.mediaType === 'audio');
  contents.session.setPermissionRequestHandler((sender, permission, callback, details) => {
    callback(sender === contents && permission === 'media'
      && details.requestingUrl === pageUrl && details.mediaTypes?.every(type => type === 'audio'));
  });
  contents.on('did-start-navigation', (_event, _url, inPlace, mainFrame) => {
    if (mainFrame && !inPlace) round?.close();
  });
  window.on('closed', () => {
    round?.close();
    round = null;
    window = null;
  });
  window.loadFile(page);
  if (process.env.ROBOS_JOB_INTERVIEW_DEBUG === '1') {
    const { startDebugServer, registerSnapshotIPC } = require('../robos-lib/dom-snapshot');
    registerSnapshotIPC(window);
    const server = startDebugServer(window, 19211, 'job-interview', { host: '127.0.0.1' });
    window.on('closed', () => server?.close());
  }
}

app.whenReady().then(createWindow);
app.on('activate', () => { if (!window) createWindow(); });
app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
app.on('before-quit', () => voice?.close());
