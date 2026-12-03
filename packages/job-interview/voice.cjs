'use strict';

const { fork } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { STTEngine } = require('../voice-prompt/lib/stt-engine');
const { demonVoice } = require('./demon-voice.cjs');

const cacheDir = path.join(os.homedir(), '.config', 'robos', 'speech-models');

function nodeBinary() {
  if (!process.versions.electron) return process.execPath;
  const binName = process.platform === 'win32' ? 'node.exe' : 'node';
  const pathDirs = (process.env.PATH || '').split(path.delimiter).filter(Boolean);
  const candidates = [
    process.env.ROBOS_NODE_PATH,
    ...pathDirs.map(dir => path.join(dir, binName)),
    '/usr/bin/node',
    '/usr/local/bin/node',
    '/opt/homebrew/bin/node',
    process.platform === 'win32' ? 'C:\\Program Files\\nodejs\\node.exe' : null,
  ];
  return candidates.find(file => file && fs.existsSync(file)) || null;
}

class InterviewVoice {
  constructor() {
    this.stt = new STTEngine({
      prewarm: false,
      workerOptions: {
        transformersPath: require.resolve('@huggingface/transformers', { paths: [__dirname] }),
        cacheDir,
      },
    });
    this.requests = new Map();
    this.requestId = 0;
    this.pendingSpeech = Promise.resolve();
    this.speechGeneration = 0;
  }

  warmMic() {
    this.stt.getWorker()?.postMessage({ type: 'init' });
  }

  async transcribe(samples) {
    if (!(samples instanceof Float32Array) || samples.length < 1600 || samples.length > 320000) {
      throw new Error('Invalid microphone audio.');
    }
    const { text } = await this.stt.transcribeAsync(samples, { return_timestamps: false },
      { strict: true, timeoutMs: 120000 });
    return (text || '').replace(/\[(?:BLANK_AUDIO|silence|music|noise)\]/gi, '').trim();
  }

  speechWorker() {
    if (this.worker) return this.worker;
    // Run Kokoro in standalone Node when available so Electron's ABI never stalls ONNX Runtime.
    const externalNode = nodeBinary();
    const worker = fork(path.join(__dirname, 'kokoro-worker.cjs'), [cacheDir], {
      execPath: externalNode || process.execPath,
      serialization: 'advanced',
      windowsHide: true,
      env: !externalNode && process.versions.electron
        ? { ...process.env, ELECTRON_RUN_AS_NODE: '1' }
        : process.env,
    });
    this.worker = worker;
    worker.on('message', ({ id, error, samples, sampleRate }) => {
      const request = this.requests.get(id);
      if (!request) return;
      request.finish(error ? new Error(error) : null, { samples, sampleRate });
    });
    worker.on('error', error => this.workerStopped(worker, error));
    worker.on('exit', () => this.workerStopped(worker, new Error('Kokoro speech worker stopped.')));
    worker.unref();
    return worker;
  }

  workerStopped(worker, error) {
    if (this.worker !== worker) return;
    this.worker = null;
    for (const request of this.requests.values()) request.finish(error);
  }

  speechRequest(type, text) {
    return new Promise((resolve, reject) => {
      const worker = this.speechWorker();
      const id = ++this.requestId;
      const timer = setTimeout(() => {
        this.workerStopped(worker, new Error('Kokoro speech took too long to load.'));
        worker.kill();
      }, 120000);
      this.requests.set(id, {
        finish: (error, audio) => {
          clearTimeout(timer);
          this.requests.delete(id);
          if (error) reject(error);
          else resolve(audio);
        },
      });
      try {
        worker.send({ id, type, text }, error => {
          if (error) this.requests.get(id)?.finish(error);
        });
      } catch (error) {
        this.requests.get(id)?.finish(error);
      }
    });
  }

  warmSpeech() {
    return this.speechRequest('warm');
  }

  speak(text, devil) {
    const generation = this.speechGeneration;
    const playback = this.pendingSpeech.then(async () => {
      if (generation !== this.speechGeneration) return null;
      const audio = await this.speechRequest('speak', text.replace(/\brobos\b/gi, 'Row Bose'));
      if (generation !== this.speechGeneration) return null;
      if (!devil) return audio;
      try {
        return await demonVoice(audio);
      } catch {
        return audio;
      }
    });
    this.pendingSpeech = playback.catch(() => {});
    return playback;
  }

  cancelSpeech() {
    this.speechGeneration++;
  }

  close() {
    this.cancelSpeech();
    this.stt.destroy();
    const worker = this.worker;
    if (worker) {
      this.workerStopped(worker, new Error('Interview voice closed.'));
      worker.kill();
    }
  }
}

module.exports = { InterviewVoice, nodeBinary };
