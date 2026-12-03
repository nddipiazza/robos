'use strict';

const { fork, spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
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

let cachedPiperPython;
function piperPython() {
  if (cachedPiperPython !== undefined) return cachedPiperPython;
  const candidates = process.platform === 'win32'
    ? [process.env.ROBOS_PYTHON_PATH, 'python', 'python3']
    : [process.env.ROBOS_PYTHON_PATH, '/usr/bin/python3', 'python3', 'python'];
  for (const bin of candidates.filter(Boolean)) {
    try {
      const check = spawnSync(bin, ['-c', 'import piper'], { windowsHide: true, timeout: 2500 });
      if (check.status === 0) {
        cachedPiperPython = bin;
        return bin;
      }
    } catch {}
  }
  cachedPiperPython = null;
  return null;
}

function cleanSpeechText(raw) {
  if (typeof raw !== 'string') return '';
  let text = raw
    .replace(/\[[^\]]*\]/g, ' ')
    .replace(/\*[^*]+\*/g, ' ')
    .replace(/♪[^♪]*♪/g, ' ')
    .replace(/\((?:[^)]*\b(?:air|audio|bell|blank|breath|buzz|cheering|chuckle|click|clearing|cough|crowd|crying|ding|exhale|footstep|gasp|groan|grunt|hiss|hum|inaudible|inhale|keyboard|laugh|mic|music|noise|pant|pause|ring|rustl|scream|sigh|silence|singing|snort|soft|sound|speaking|static|throat|thud|typing|unintelligible|whisper|whoosh|wind|yawn)[^)]*)\)/gi, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (/^(?:\([^)]*\)\s*)+$/.test(text)) return '';
  return text;
}

function forkNodeWorker(scriptPath, args) {
  const externalNode = nodeBinary();
  return fork(scriptPath, args, {
    execPath: externalNode || process.execPath,
    serialization: 'advanced',
    windowsHide: true,
    env: !externalNode && process.versions.electron
      ? { ...process.env, ELECTRON_RUN_AS_NODE: '1' }
      : process.env,
  });
}

class InterviewVoice {
  constructor() {
    this.requests = new Map();
    this.sttRequests = new Map();
    this.requestId = 0;
    this.sttRequestId = 0;
    this.pendingSpeech = Promise.resolve();
    this.speechGeneration = 0;
    this.piperDisabled = false;
  }

  sttProcess() {
    if (this.sttWorker) return this.sttWorker;
    const worker = forkNodeWorker(path.join(__dirname, 'stt-worker.cjs'), [cacheDir]);
    this.sttWorker = worker;
    worker.on('message', ({ id, error, text }) => {
      const request = this.sttRequests.get(id);
      if (!request) return;
      request.finish(error ? new Error(error) : null, text);
    });
    worker.on('error', error => this.sttStopped(worker, error));
    worker.on('exit', () => this.sttStopped(worker, new Error('Speech recognition worker stopped.')));
    worker.unref();
    return worker;
  }

  sttStopped(worker, error) {
    if (this.sttWorker !== worker) return;
    this.sttWorker = null;
    for (const request of this.sttRequests.values()) request.finish(error);
  }

  sttRequest(type, samples) {
    return new Promise((resolve, reject) => {
      const worker = this.sttProcess();
      const id = ++this.sttRequestId;
      const timer = setTimeout(() => {
        this.sttStopped(worker, new Error('Speech recognition timed out.'));
        worker.kill();
      }, 60000);
      this.sttRequests.set(id, {
        finish: (error, text) => {
          clearTimeout(timer);
          this.sttRequests.delete(id);
          if (error) reject(error);
          else resolve(text);
        },
      });
      try {
        worker.send({ id, type, samples }, error => {
          if (error) this.sttRequests.get(id)?.finish(error);
        });
      } catch (error) {
        this.sttRequests.get(id)?.finish(error);
      }
    });
  }

  warmMic() {
    return this.sttRequest('warm').catch(() => {});
  }

  async transcribe(samples) {
    if (!(samples instanceof Float32Array) || samples.length < 1600 || samples.length > 320000) {
      throw new Error('Invalid microphone audio.');
    }
    const text = await this.sttRequest('transcribe', samples);
    return cleanSpeechText(text);
  }

  piperWorker() {
    const py = !this.piperDisabled && piperPython();
    if (!py) return null;
    const proc = spawn(py, [path.join(__dirname, 'piper-worker.py'), cacheDir], {
      stdio: ['pipe', 'pipe', 'pipe'],
      windowsHide: true,
    });
    let buffer = Buffer.alloc(0);
    const handle = {
      kind: 'piper',
      proc,
      send: payload => {
        proc.stdin.write(JSON.stringify(payload) + '\n');
      },
      kill: () => proc.kill(),
    };
    proc.stdout.on('data', chunk => {
      buffer = buffer.length ? Buffer.concat([buffer, chunk]) : chunk;
      while (buffer.length >= 4) {
        const headerLen = buffer.readUInt32LE(0);
        if (buffer.length < 4 + headerLen) break;
        let header;
        try {
          header = JSON.parse(buffer.subarray(4, 4 + headerLen).toString('utf8'));
        } catch (error) {
          this.piperDisabled = true;
          this.workerStopped(handle, error);
          proc.kill();
          return;
        }
        const payloadLen = header.byteLength || 0;
        if (buffer.length < 4 + headerLen + payloadLen) break;
        const start = 4 + headerLen;
        const raw = buffer.subarray(start, start + payloadLen);
        buffer = buffer.subarray(start + payloadLen);
        const request = this.requests.get(header.id);
        if (!request) continue;
        if (header.error) {
          request.finish(new Error(header.error));
        } else if (payloadLen > 0) {
          const copy = raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.byteLength);
          request.finish(null, { samples: new Float32Array(copy), sampleRate: header.sampleRate });
        } else {
          request.finish(null, {});
        }
      }
    });
    proc.stdin.on('error', () => {});
    proc.on('error', error => {
      this.piperDisabled = true;
      this.workerStopped(handle, error);
    });
    proc.on('exit', () => this.workerStopped(handle, new Error('Piper speech worker stopped.')));
    proc.unref();
    proc.stdin.unref?.();
    proc.stdout.unref?.();
    proc.stderr.unref?.();
    return handle;
  }

  kokoroWorker() {
    const worker = forkNodeWorker(path.join(__dirname, 'kokoro-worker.cjs'), [cacheDir]);
    const handle = {
      kind: 'kokoro',
      proc: worker,
      send: payload => {
        worker.send(payload, error => {
          if (error) this.requests.get(payload.id)?.finish(error);
        });
      },
      kill: () => worker.kill(),
    };
    worker.on('message', ({ id, error, samples, sampleRate }) => {
      const request = this.requests.get(id);
      if (!request) return;
      request.finish(error ? new Error(error) : null, { samples, sampleRate });
    });
    worker.on('error', error => this.workerStopped(handle, error));
    worker.on('exit', () => this.workerStopped(handle, new Error('Kokoro speech worker stopped.')));
    worker.unref();
    return handle;
  }

  speechWorker() {
    if (this.worker) return this.worker;
    this.worker = this.piperWorker() || this.kokoroWorker();
    return this.worker;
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
        this.workerStopped(worker, new Error('Speech synthesis timed out.'));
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
        worker.send({ id, type, text });
      } catch (error) {
        this.requests.get(id)?.finish(error);
      }
    });
  }

  async speechWithFallback(type, text) {
    try {
      return await this.speechRequest(type, text);
    } catch (error) {
      if (this.piperDisabled || this.worker?.kind !== 'piper' && !piperPython()) throw error;
      this.piperDisabled = true;
      if (this.worker?.kind === 'piper') {
        const old = this.worker;
        this.worker = null;
        old.kill();
      }
      return await this.speechRequest(type, text);
    }
  }

  warmSpeech() {
    return this.speechWithFallback('warm');
  }

  speak(text, devil) {
    const generation = this.speechGeneration;
    const playback = this.pendingSpeech.then(async () => {
      if (generation !== this.speechGeneration) return null;
      const audio = await this.speechWithFallback('speak', text.replace(/\brobos\b/gi, 'Row Bose'));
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
    const stt = this.sttWorker;
    if (stt) {
      this.sttStopped(stt, new Error('Interview voice closed.'));
      stt.kill();
    }
    const worker = this.worker;
    if (worker) {
      this.workerStopped(worker, new Error('Interview voice closed.'));
      worker.kill();
    }
  }
}

module.exports = { InterviewVoice, nodeBinary, cleanSpeechText };
