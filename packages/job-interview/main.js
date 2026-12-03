'use strict';

const { app, BrowserWindow, ipcMain } = require('electron');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { InterviewRound } = require('./round.cjs');
const { AntigravityInterview } = require('./agent.cjs');
const { categories, findCategory } = require('./catalog.cjs');
const { generatePosting, practicePosting } = require('./posting.cjs');

const page = path.join(__dirname, 'renderer', 'index.html');
const pageUrl = pathToFileURL(page).href;
app.setName('robos-job-interview');
if (process.platform === 'linux') {
  for (const flag of ['no-sandbox', 'disable-gpu', 'disable-dev-shm-usage']) app.commandLine.appendSwitch(flag);
}

let window;
let round;
let voice;
let posting;
let generation;
const previousPostings = new Map();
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

function reset() {
  round?.close();
  round = null;
  generation?.agent?.close();
  generation = null;
  posting = null;
}

handle('catalog', () => categories);
handle('reset', reset);

handle('generate', async ({ style, categoryId, specialtyId, mode }) => {
  const category = findCategory(style, categoryId, specialtyId);
  if (!category || !['agy', 'practice'].includes(mode)) throw new Error('Choose a job category and interviewer.');
  reset();
  const request = { agent: mode === 'agy' ? new AntigravityInterview() : null };
  generation = request;
  const key = `${mode}:${style}:${categoryId}:${specialtyId || ''}`;
  const recentTitles = previousPostings.get(key) || [];
  try {
    const job = request.agent
      ? await generatePosting({ style, category, recentTitles, ask: prompt => request.agent.ask(prompt) })
      : practicePosting(category, recentTitles[0]);
    if (generation !== request) throw new Error('Job generation was canceled.');
    previousPostings.set(key, [job.title, ...recentTitles].slice(0, 6));
    posting = { job, mode };
    return job;
  } finally {
    request.agent?.close();
    if (generation === request) generation = null;
  }
});

handle('open', async ({ id, jobId }) => {
  if (!posting || posting.job.id !== jobId || !Number.isSafeInteger(id)) {
    throw new Error('Create a job posting first.');
  }
  const { job, mode } = posting;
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
    if (mainFrame && !inPlace) reset();
  });
  window.on('closed', () => {
    reset();
    window = null;
  });
  contents.once('did-finish-load', () => {
    const v = getVoice();
    v.warmSpeech().catch(() => {});
    v.warmMic();
  });
  window.loadFile(page);
  if (process.env.ROBOS_JOB_INTERVIEW_DEBUG === '1') {
    const { startDebugServer, registerSnapshotIPC } = require('../robos-lib/dom-snapshot');
    const { getPort } = require('../robos-lib/snapshot-cli');
    registerSnapshotIPC(window);
    const server = startDebugServer(window, getPort('job-interview'), 'job-interview', { host: '127.0.0.1' });
    window.on('closed', () => server?.close());
  }
}

app.whenReady().then(createWindow);
app.on('activate', () => { if (!window) createWindow(); });
app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
app.on('before-quit', () => voice?.close());
