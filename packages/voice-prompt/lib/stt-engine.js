'use strict';

const EventEmitter = require('events');
const { pipewireSources, captureCommand } = require('./capture-device');
const { exec, spawn } = require('child_process');
const { Worker } = require('worker_threads');
const fs = require('fs');
const path = require('path');
const os = require('os');

const { SkillIntentResolver, defaultIntentResolver } = require('./skill-intent-resolver');
const { TargetSpeakerIsolator, SpeakerIdentifier, encodeMonoWavBuffer } = require('./speaker-id');

function cleanTranscript(text) {
  if (!text) return '';
  let cleaned = text
    .replace(/\[(?:BLANK_AUDIO|silence|music|applause|laughter|noise|sigh|groan|cough|sound|whistle|whistling|inaudible| static )\]/gi, '')
    .replace(/\((?:blank[\s_]*audio|silence|music|applause|laughter|noise|sigh|groan|cough|sound|whistle|whistling|inaudible|static|clicking|breathing|clearing throat|bell|beep|tone)\)/gi, '')
    .replace(/\[.*?\]/g, '')
    .replace(/\s+/g, ' ')
    .trim();

  // Detect and collapse Whisper autoregressive repetition loops
  cleaned = cleaned.replace(/(\b[\w'-]+\b)(?:\s+\1\b){2,}/gi, '$1');
  cleaned = cleaned.replace(/(\b[\w'-]+\s+[\w'-]+\b)(?:\s+\1\b){2,}/gi, '$1');

  // Phonetic correction for common Whisper acoustic confusions in commands:
  // e.g. "to broom 19" -> "to room 19", "in broom 1" -> "in room 1", "broom 19" -> "room 19"
  cleaned = cleaned
    .replace(/\b(?:to|in|into|at|inside)\s+(?:b|g)rooms?\b/gi, (match) => {
      const prep = match.split(/\s+/)[0];
      return `${prep} room`;
    })
    .replace(/\b(?:b|g)rooms?\s+(#?\d+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|[a-z0-9\-_]+)\b/gi, 'room $1');

  // High-accuracy neural ASR models (like Parakeet TDT) sometimes treat "Commander" as a
  // third-person grammatical subject ("Commander plays a random episode" / "Commander stops music").
  // Normalize those command verbs right after the wake word back into imperative form.
  cleaned = cleaned.replace(
    /\b(commander)[,\s]+(plays|adds|stops|pauses|resumes|opens|launches|sets|removes|deletes|clears|checks|mutes|unmutes|skips|restarts|lists|shows|emails|sends|schedules)\b/gi,
    (_m, wake, verb) => {
      const imperativeMap = {
        plays: 'play',
        adds: 'add',
        stops: 'stop',
        pauses: 'pause',
        resumes: 'resume',
        opens: 'open',
        launches: 'launch',
        sets: 'set',
        removes: 'remove',
        deletes: 'delete',
        clears: 'clear',
        checks: 'check',
        mutes: 'mute',
        unmutes: 'unmute',
        skips: 'skip',
        restarts: 'restart',
        lists: 'list',
        shows: 'show',
        emails: 'email',
        sends: 'send',
        schedules: 'schedule',
      };
      return `${wake}, ${imperativeMap[verb.toLowerCase()] || verb}`;
    }
  );

  return cleaned.trim();
}

function decodeWavBufferToFloat32(buffer) {
  if (!buffer || buffer.length <= 44) return null;
  try {
    let offset = 12;
    while (offset < buffer.length - 8) {
      const chunkId = buffer.toString('ascii', offset, offset + 4);
      const chunkSize = buffer.readUInt32LE(offset + 4);
      if (chunkId === 'data') {
        const dataOffset = offset + 8;
        const availableBytes = (chunkSize > 0 && chunkSize <= buffer.length - dataOffset)
          ? chunkSize
          : Math.max(0, buffer.length - dataOffset);
        const sampleCount = Math.floor(availableBytes / 2);
        if (sampleCount <= 0) return null;
        const float32 = new Float32Array(sampleCount);
        for (let i = 0; i < sampleCount; i++) {
          float32[i] = buffer.readInt16LE(dataOffset + i * 2) / 32768.0;
        }
        return float32;
      }
      if (chunkSize <= 0) {
        offset += 8;
      } else {
        offset += 8 + chunkSize;
      }
    }
    if (buffer.length > 44) {
      const dataOffset = 44;
      const sampleCount = Math.floor((buffer.length - dataOffset) / 2);
      if (sampleCount <= 0) return null;
      const float32 = new Float32Array(sampleCount);
      for (let i = 0; i < sampleCount; i++) {
        float32[i] = buffer.readInt16LE(dataOffset + i * 2) / 32768.0;
      }
      return float32;
    }
  } catch (err) {
    console.warn('[stt-engine] decodeWavBufferToFloat32 error:', err.message);
  }
  return null;
}

function trimSilenceFloat32(samples, sampleRate = 16000, threshold = 0.004) {
  if (!samples || samples.length === 0) return samples;
  const win = 160; // 10ms window at 16kHz
  let first = -1;
  let last = -1;
  for (let i = 0; i + win <= samples.length; i += win) {
    let sumSq = 0;
    for (let j = 0; j < win; j++) {
      const v = samples[i + j];
      sumSq += v * v;
    }
    const rms = Math.sqrt(sumSq / win);
    if (rms >= threshold) {
      if (first === -1) first = i;
      last = i + win;
    }
  }
  if (first === -1) return new Float32Array(0);
  const pad = Math.floor(sampleRate * 0.20); // 200ms pad so leading/trailing consonants are never clipped
  const start = Math.max(0, first - pad);
  const end = Math.min(samples.length, last + pad);
  return samples.subarray(start, end);
}

/**
 * Gentle Automatic Gain Control (AGC) for far-field phone / room microphones.
 * Normalizes quiet speech clips up to a clean -3 dBFS (0.72 peak), capped at 10x gain,
 * while leaving silence untouched and never clipping loud clips.
 */
function normalizeAudioFloat32(samples, { targetPeak = 0.72, minPeak = 0.015, maxGain = 10.0 } = {}) {
  if (!samples || samples.length === 0) return samples;
  let peak = 0;
  for (let i = 0; i < samples.length; i++) {
    const a = Math.abs(samples[i]);
    if (a > peak) peak = a;
  }
  if (peak < minPeak || peak >= targetPeak * 0.85) return samples;
  const gain = Math.min(maxGain, targetPeak / peak);
  if (gain <= 1.05) return samples;
  const out = new Float32Array(samples.length);
  for (let i = 0; i < samples.length; i++) {
    const v = samples[i] * gain;
    out[i] = v > 1 ? 1 : (v < -1 ? -1 : v);
  }
  return out;
}

let _fastAsrRecognizer = undefined;
let _speechDenoiser = undefined;

function getOptimalAsrThreads() {
  const envThreads = parseInt(process.env.ROBOS_ASR_THREADS || '', 10);
  if (Number.isFinite(envThreads) && envThreads > 0) return envThreads;
  // Physical core count (logical / 2 on HT CPUs) avoids hyperthread contention in ONNX Runtime
  const logical = Math.max(1, os.cpus().length);
  return Math.min(4, Math.max(2, Math.floor(logical / 2)));
}

function getSpeechDenoiser() {
  if (_speechDenoiser !== undefined) return _speechDenoiser;
  if (process.env.ROBOS_TEST === '1' || process.env.ROBOS_TEST_MODE === '1') {
    _speechDenoiser = null;
    return null;
  }
  try {
    const asrFastDir = path.join(os.homedir(), '.local/share/robos/asr-fast');
    const sherpaPath = path.join(asrFastDir, 'node_modules/sherpa-onnx-node');
    const modelPath = path.join(asrFastDir, 'gtcrn_simple.onnx');
    if (!fs.existsSync(sherpaPath) || !fs.existsSync(modelPath)) {
      _speechDenoiser = null;
      return null;
    }
    const sherpa = require(sherpaPath);
    if (typeof sherpa.OfflineSpeechDenoiser !== 'function') {
      _speechDenoiser = null;
      return null;
    }
    const denoiser = new sherpa.OfflineSpeechDenoiser({
      model: {
        gtcrn: { model: modelPath },
        numThreads: 2,
        provider: 'cpu',
        debug: 0,
      },
    });
    _speechDenoiser = denoiser;
    console.log('[stt-engine] Loaded neural GTCRN speech denoiser (gtcrn_simple.onnx)');
    return _speechDenoiser;
  } catch (err) {
    console.warn('[stt-engine] GTCRN speech denoiser unavailable:', err.message);
    _speechDenoiser = null;
    return null;
  }
}

function getFastAsrRecognizer() {
  if (_fastAsrRecognizer !== undefined) return _fastAsrRecognizer;
  if (process.env.ROBOS_TEST === '1' || process.env.ROBOS_TEST_MODE === '1') {
    _fastAsrRecognizer = null;
    return null;
  }
  try {
    const asrFastDir = path.join(os.homedir(), '.local/share/robos/asr-fast');
    const sherpaPath = path.join(asrFastDir, 'node_modules/sherpa-onnx-node');
    if (!fs.existsSync(sherpaPath)) {
      _fastAsrRecognizer = null;
      return null;
    }
    const sherpa = require(sherpaPath);
    const numThreads = getOptimalAsrThreads();
    const forced = String(process.env.ROBOS_ASR_MODEL || '').trim().toLowerCase();

    // 1. Prefer NVIDIA Parakeet TDT 0.6B v2 INT8 (#1 English Open ASR Leaderboard, ~550-750ms on CPU)
    const parakeetDir = path.join(asrFastDir, 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8');
    if (forced !== 'moonshine' && fs.existsSync(path.join(parakeetDir, 'encoder.int8.onnx'))) {
      const rec = new sherpa.OfflineRecognizer({
        featConfig: { sampleRate: 16000, featureDim: 80 },
        modelConfig: {
          transducer: {
            encoder: path.join(parakeetDir, 'encoder.int8.onnx'),
            decoder: path.join(parakeetDir, 'decoder.int8.onnx'),
            joiner: path.join(parakeetDir, 'joiner.int8.onnx'),
          },
          modelType: 'nemo_transducer',
          tokens: path.join(parakeetDir, 'tokens.txt'),
          numThreads,
          provider: 'cpu',
          debug: 0,
        },
      });
      const warmStream = rec.createStream();
      warmStream.acceptWaveform({ sampleRate: 16000, samples: new Float32Array(8000) });
      rec.decode(warmStream);
      _fastAsrRecognizer = { rec, modelId: path.basename(parakeetDir), engine: 'parakeet-tdt' };
      console.log(`[stt-engine] Loaded SOTA C++ ASR (${_fastAsrRecognizer.modelId}, threads=${numThreads})`);
      return _fastAsrRecognizer;
    }

    // 2. Fallback to Moonshine INT8 (base -> tiny)
    const modelDir = fs.existsSync(path.join(asrFastDir, 'sherpa-onnx-moonshine-base-en-int8/encode.int8.onnx'))
      ? path.join(asrFastDir, 'sherpa-onnx-moonshine-base-en-int8')
      : (fs.existsSync(path.join(asrFastDir, 'sherpa-onnx-moonshine-tiny-en-int8/encode.int8.onnx'))
        ? path.join(asrFastDir, 'sherpa-onnx-moonshine-tiny-en-int8')
        : null);
    if (!modelDir) {
      _fastAsrRecognizer = null;
      return null;
    }
    const rec = new sherpa.OfflineRecognizer({
      featConfig: { sampleRate: 16000, featureDim: 80 },
      modelConfig: {
        moonshine: {
          preprocessor: path.join(modelDir, 'preprocess.onnx'),
          encoder: path.join(modelDir, 'encode.int8.onnx'),
          uncachedDecoder: path.join(modelDir, 'uncached_decode.int8.onnx'),
          cachedDecoder: path.join(modelDir, 'cached_decode.int8.onnx'),
        },
        tokens: path.join(modelDir, 'tokens.txt'),
        numThreads,
        provider: 'cpu',
        debug: 0,
      },
    });
    // Warm up JIT / ONNX arenas once with 0.25s dummy buffer
    const warmStream = rec.createStream();
    warmStream.acceptWaveform({ sampleRate: 16000, samples: new Float32Array(4000) });
    rec.decode(warmStream);
    _fastAsrRecognizer = { rec, modelId: path.basename(modelDir), engine: 'moonshine' };
    console.log(`[stt-engine] Loaded fast C++ ASR (${_fastAsrRecognizer.modelId}, threads=${numThreads})`);
    return _fastAsrRecognizer;
  } catch (err) {
    console.warn('[stt-engine] Fast C++ ASR unavailable, falling back to Whisper:', err.message);
    _fastAsrRecognizer = null;
    return null;
  }
}

function getFastMoonshineRecognizer() {
  return getFastAsrRecognizer();
}

function readWavToFloat32(filePath) {
  if (!fs.existsSync(filePath)) return null;
  try {
    return decodeWavBufferToFloat32(fs.readFileSync(filePath));
  } catch (err) {
    console.warn('[stt-engine] readWavToFloat32 error:', err.message);
    return null;
  }
}

/**
 * Adaptive Energy Voice Activity Detector (VAD)
 * Based on proven open-source implementations (Rhasspy energy-vad & Jam3 voice-activity-detection).
 * Dynamically tracks ambient room noise floor and adjusts speech threshold.
 */
class AdaptiveEnergyVad {
  constructor(options = {}) {
    this.noiseFloor = options.initialNoiseFloor || 0.002;
    this.speechThreshold = options.initialThreshold || 0.006;
    this.alpha = options.alpha || 0.95; // Smoothing factor for noise tracking
  }

  reset() {
    this.noiseFloor = 0.002;
    this.speechThreshold = 0.006;
  }

  analyze(chunk) {
    if (!chunk || chunk.length === 0) return { speech: false, energy: 0 };
    let sum = 0;
    const step = 4;
    let count = 0;
    for (let i = 0; i < chunk.length; i += step) {
      const s = chunk[i];
      sum += s * s;
      count++;
    }
    const energy = Math.sqrt(sum / count);
    const speech = energy > this.speechThreshold;
    if (!speech && energy < 0.02) {
      // Adapt noise floor only during quiet intervals
      this.noiseFloor = this.alpha * this.noiseFloor + (1 - this.alpha) * energy;
      this.speechThreshold = Math.max(0.0055, this.noiseFloor * 2.2 + 0.003);
    }
    return { speech, energy, threshold: this.speechThreshold, noiseFloor: this.noiseFloor };
  }
}

class STTEngine extends EventEmitter {
  constructor(options = {}) {
    super();
    this.configuredDevice = options.configuredDevice || 'default';
    this.language = options.language || 'en-US';
    this.active = false;
    this.recordingProcess = null;
    this.currentRecordingFile = null;
    this.recordingStartTime = null;
    this.transcriberPromise = null;
    this.streamInterval = null;
    this.isTranscribing = false;
    this.lastInterimText = '';
    this.processedSampleOffset = 0;
    this.backgroundMode = Boolean(options.backgroundMode);
    this.worker = null;
    this.pendingRequests = new Map();
    this.reqSeq = 0;
    this.workerOptions = options.workerOptions;

    // VAD & Streaming Utterance Tracking
    this.vad = new AdaptiveEnergyVad();
    this.inSpeech = false;
    this.speechStartSample = 0;
    this.silenceStartOffset = 0;
    this.vadSampleOffset = 0;

    // Crowded-Room Main Speaker Isolation (Direct-Mic Proximity + Neural CAM++ Voiceprint)
    const voiceProfileMgr = options.speakerIdentifier || new SpeakerIdentifier();
    this.speakerIsolator = options.speakerIsolator || new TargetSpeakerIsolator({
      voiceProfiles: voiceProfileMgr,
      enabled: options.isolateMainSpeaker !== false,
      targetUserUid: options.targetSpeakerUid || '',
      sensitivity: options.speakerIsolationSensitivity || 'balanced',
    });

    // AI Skill Intent Resolver & Bubble Tracking
    this.intentResolver = options.intentResolver || defaultIntentResolver;
    this.currentContext = options.context || {};
    this.bubbleSeq = 0;

    // Pre-warm fast Moonshine C++ ASR (or Whisper fallback) in background
    if (options.prewarm !== false && process.env.ROBOS_TEST !== '1' && process.env.ROBOS_TEST_MODE !== '1') {
      setTimeout(() => {
        try {
          if (this.workerOptions || !getFastMoonshineRecognizer()) {
            const w = this.getWorker();
            if (w) w.postMessage({ type: 'init' });
          }
        } catch {}
      }, 50);
    }
  }

  setContext(context = {}) {
    this.currentContext = { ...this.currentContext, ...context };
  }

  getContext() {
    return { ...this.currentContext };
  }

  createBubblePayload(text, isFinal = false, extra = {}) {
    const cleanText = (text || '').trim();
    const now = Date.now();
    const d = new Date(now);
    const timeFormatted = d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
    const bubbleId = extra.bubbleId || `bubble-${now}-${++this.bubbleSeq}`;

    const analysis = this.intentResolver
      ? this.intentResolver.resolveLikelySkills(cleanText, this.currentContext || {})
      : { isAmbient: false, ambientReason: null, likelySkills: [] };

    return {
      type: 'bubble',
      bubbleId,
      timestamp: timeFormatted,
      time: timeFormatted,
      isoTime: d.toISOString(),
      msg: cleanText,
      text: cleanText,
      isFinal: Boolean(isFinal),
      isAmbient: Boolean(analysis.isAmbient),
      ambientReason: analysis.ambientReason || null,
      likelySkills: analysis.likelySkills || [],
      ...extra
    };
  }

  isBackgroundMode() {
    return this.backgroundMode;
  }

  setBackgroundMode(enabled) {
    this.backgroundMode = Boolean(enabled);
  }

  getWorker() {
    if (!this.worker && process.env.ROBOS_TEST !== '1' && process.env.ROBOS_TEST_MODE !== '1') {
      try {
        const workerPath = path.join(__dirname, 'whisper-worker.js');
        if (fs.existsSync(workerPath)) {
          this.worker = new Worker(workerPath, { workerData: this.workerOptions });
          this.worker.unref();
          this.worker.on('message', (msg) => {
            if (!msg || !msg.id) return;
            const handler = this.pendingRequests.get(msg.id);
            if (handler) {
              this.pendingRequests.delete(msg.id);
              if (msg.error) handler.reject(new Error(msg.error));
              else handler.resolve(msg);
            }
          });
          this.worker.on('error', (err) => {
            console.warn('[stt-engine] Worker error:', err.message);
            this.worker = null;
          });
          this.worker.on('exit', () => {
            this.worker = null;
          });
        }
      } catch (err) {
        console.warn('[stt-engine] Could not spawn worker:', err.message);
        this.worker = null;
      }
    }
    return this.worker;
  }

  destroy() {
    if (this.streamInterval) {
      clearInterval(this.streamInterval);
      this.streamInterval = null;
    }
    if (this.worker) {
      try {
        this.worker.postMessage({ type: 'shutdown' });
        this.worker.terminate();
      } catch {}
      this.worker = null;
    }
    for (const request of this.pendingRequests.values()) request.reject(new Error('Whisper worker was closed.'));
    this.pendingRequests.clear();
  }

  async transcribeAsync(samples, opts = {}, { strict = false, timeoutMs = 20000 } = {}) {
    const worker = this.getWorker();
    if (worker) {
      return new Promise((resolve, reject) => {
        const id = `req-${++this.reqSeq}-${Date.now()}`;
        const fail = (error) => {
          clearTimeout(timeout);
          this.pendingRequests.delete(id);
          if (strict) reject(error);
          else resolve({ text: '' });
        };
        const timeout = setTimeout(() => {
          fail(new Error('Whisper transcription timed out.'));
        }, timeoutMs);
        this.pendingRequests.set(id, {
          resolve: (res) => { clearTimeout(timeout); resolve(res); },
          reject: fail,
        });
        try {
          worker.postMessage({ type: 'transcribe', id, samples, opts });
        } catch (error) {
          fail(error);
        }
      });
    }

    if (strict && this.workerOptions) throw new Error('Whisper worker is unavailable.');
    const transcriber = await this.getTranscriber();
    if (!transcriber) return { text: '' };
    return await transcriber(samples, opts);
  }

  async getTranscriber() {
    if (!this.transcriberPromise) {
      this.transcriberPromise = (async () => {
        try {
          const { pipeline } = await import('@xenova/transformers');
          return await pipeline('automatic-speech-recognition', 'Xenova/whisper-tiny.en');
        } catch (err) {
          console.warn('[stt-engine] Offline whisper pipeline notice:', err.message);
          return null;
        }
      })();
    }
    return this.transcriberPromise;
  }

  /**
   * Enumerate available microphone / audio capture devices
   */
  async listDevices() {
    const devices = [
      { id: 'default', name: 'Default System Microphone', isDefault: true },
    ];

    let hasPipewire = false;
    try {
      const sources = pipewireSources();
      devices.push(...sources);
      hasPipewire = sources.length > 0;
    } catch {} // ALSA-only systems still support direct capture below.

    // 2. If no PipeWire, fallback to arecord -l for ALSA hardware cards
    if (!hasPipewire) {
      await new Promise((resolve) => {
        exec('arecord -l 2>/dev/null', (err, stdout) => {
          if (!err && stdout) {
            const lines = stdout.split('\n');
            for (const line of lines) {
              const cardMatch = line.match(/card\s+(\d+):\s+([^,]+),\s+device\s+(\d+):\s+([^[]+)\[([^\]]+)\]/i);
              if (cardMatch) {
                const cardNum = cardMatch[1];
                const devNum = cardMatch[3];
                const desc = cardMatch[5].trim();
                const hwId = `hw:${cardNum},${devNum}`;
                if (!devices.some(d => d.id === hwId)) {
                  devices.push({
                    id: hwId,
                    name: `ALSA: ${desc} (${hwId})`,
                    card: cardNum,
                    device: devNum,
                    isDefault: false,
                    type: 'alsa',
                  });
                }
              }
            }
          }
          resolve();
        });
      });
    }

    return devices;
  }

  setDevice(deviceId) {
    this.configuredDevice = deviceId || 'default';
  }

  configureSpeakerIsolation(prefs = {}) {
    const enabledVal = prefs.onlyRecordMe !== undefined
      ? Boolean(prefs.onlyRecordMe)
      : (prefs.isolateMainSpeaker !== undefined ? Boolean(prefs.isolateMainSpeaker) : prefs.enabled);
    return this.speakerIsolator.configure({
      ...(enabledVal !== undefined ? { enabled: Boolean(enabledVal) } : {}),
      ...(prefs.targetSpeakerUid !== undefined ? { targetUserUid: prefs.targetSpeakerUid } : {}),
      ...(prefs.targetUserUid !== undefined ? { targetUserUid: prefs.targetUserUid } : {}),
      ...(prefs.speakerIsolationSensitivity !== undefined ? { sensitivity: prefs.speakerIsolationSensitivity } : {}),
      ...(prefs.sensitivity !== undefined ? { sensitivity: prefs.sensitivity } : {}),
    });
  }

  getSpeakerIsolationStatus() {
    return this.speakerIsolator.getStatus();
  }

  /**
   * Capture a dedicated short direct-mic sample and enroll it onto a RobOS User's `voiceProfile`.
   */
  async enrollVoiceFromMic(targetNameOrUid, options = {}) {
    const durationMs = Math.max(1200, Math.min(8000, Number(options.durationMs) || 3500));
    const device = options.device || this.configuredDevice;
    const target = String(targetNameOrUid || '').trim() || this.speakerIsolator.voiceProfiles.getActiveUserUid() || 'Main Speaker';
    const tmpWav = path.join(os.tmpdir(), `robos-voice-enroll-${Date.now()}-${Math.random().toString(36).slice(2, 6)}.wav`);

    const proc = this._startRecordingProcess(tmpWav, device);
    if (!proc) {
      return { ok: false, error: 'Selected microphone is unavailable. Refresh devices and choose an input.' };
    }

    await new Promise((resolve) => setTimeout(resolve, durationMs));
    await new Promise((resolve) => {
      let doneFlag = false;
      const done = () => { if (!doneFlag) { doneFlag = true; resolve(); } };
      proc.once('close', done);
      proc.once('exit', done);
      try { proc.kill('SIGINT'); } catch { done(); }
      setTimeout(done, 500);
    });

    try {
      if (!fs.existsSync(tmpWav) || fs.statSync(tmpWav).size <= 200) {
        return { ok: false, error: 'No microphone audio captured. Check your selected input device.' };
      }
      const wavBuf = fs.readFileSync(tmpWav);
      const enrolled = this.speakerIsolator.voiceProfiles.enrollWav(wavBuf, target, {
        source: 'robos-voice-settings',
        phrase: options.phrase || '',
      });
      if (enrolled.ok) {
        this.speakerIsolator.resetSession();
      }
      return enrolled;
    } finally {
      try { if (fs.existsSync(tmpWav)) fs.unlinkSync(tmpWav); } catch {}
    }
  }

  isActive() {
    return this.active;
  }

  _startRecordingProcess(tmpFile, device = this.configuredDevice) {
    try {
      const { command: spawnCmd, args: spawnArgs } = captureCommand(device, tmpFile);
      const proc = spawn(spawnCmd, spawnArgs, { stdio: ['ignore', 'pipe', 'pipe'] });
      proc.on('error', (err) => {
        console.warn(`[stt-engine] Recording process error (${spawnCmd}):`, err.message);
      });
      return proc;
    } catch (err) {
      console.warn('[stt-engine] Could not open selected microphone:', err.message);
      return null;
    }
  }

  resetRecordingBuffer() {
    this.vad.reset();
    this.inSpeech = false;
    this.speechStartSample = 0;
    this.silenceStartOffset = 0;
    this.vadSampleOffset = 0;
    this.lastInterimText = '';
    this.processedSampleOffset = 0;
    if (!this.active) return;

    const oldFile = this.currentRecordingFile;
    const oldProc = this.recordingProcess;

    const tmpFile = path.join(os.tmpdir(), `robos-voice-${Date.now()}-${Math.random().toString(36).slice(2, 6)}.wav`);
    this.currentRecordingFile = tmpFile;
    this.recordingStartTime = Date.now();
    this.recordingProcess = this._startRecordingProcess(tmpFile, this.configuredDevice);

    if (oldProc) {
      try { oldProc.kill('SIGINT'); } catch {}
    }
    if (oldFile && fs.existsSync(oldFile)) {
      setTimeout(() => {
        try { if (fs.existsSync(oldFile)) fs.unlinkSync(oldFile); } catch {}
      }, 1000);
    }
  }

  /**
   * Activate listening / dictating (starts hardware recording)
   */
  async activate(options = {}) {
    this.currentContext = { ...this.currentContext, ...options };
    if (options.backgroundMode !== undefined || options.background !== undefined) {
      this.backgroundMode = Boolean(options.backgroundMode || options.background);
    }
    if (this.active) return { ok: true, active: true, alreadyActive: true, backgroundMode: this.backgroundMode };
    this.active = true;
    this.backgroundMode = Boolean(options.backgroundMode || options.background);
    this.recordingStartTime = Date.now();
    const device = options.device || this.configuredDevice;

    const tmpFile = path.join(os.tmpdir(), `robos-voice-${Date.now()}-${Math.random().toString(36).slice(2, 6)}.wav`);
    this.currentRecordingFile = tmpFile;
    this.recordingProcess = this._startRecordingProcess(tmpFile, device);
    if (!this.recordingProcess) {
      this.active = false;
      return { ok: false, active: false, error: 'Selected microphone is unavailable. Refresh devices and choose an input.' };
    }

    this.vad.reset();
    this.inSpeech = false;
    this.speechStartSample = 0;
    this.silenceStartOffset = 0;
    this.vadSampleOffset = 0;
    this.lastInterimText = '';
    this.processedSampleOffset = 0;

    // Start streaming interim transcription interval if not in test mode
    if (process.env.ROBOS_TEST !== '1' && process.env.ROBOS_TEST_MODE !== '1') {
      if (this.streamInterval) clearInterval(this.streamInterval);
      this.streamInterval = setInterval(async () => {
        if (!this.active || this.isTranscribing) return;
        const recFile = this.currentRecordingFile;
        if (!recFile || !fs.existsSync(recFile)) return;

        try {
          const stats = fs.statSync(recFile);
          if (stats.size < 9600) return;

          const fullSamples = readWavToFloat32(recFile);
          if (!fullSamples) return;

          const chunkStep = 3200; // 200ms at 16kHz
          if (!this.vadSampleOffset) this.vadSampleOffset = 0;

          // Run VAD + Direct-Mic Foreground Gate on newly arrived audio
          while (this.vadSampleOffset + chunkStep <= fullSamples.length) {
            const chunk = fullSamples.subarray(this.vadSampleOffset, this.vadSampleOffset + chunkStep);
            const vadRes = this.vad.analyze(chunk);
            const gateRes = this.speakerIsolator.analyzeStreamingChunk(chunk, vadRes);
            const speech = gateRes.foregroundSpeech;

            if (speech && !this.inSpeech) {
              this.inSpeech = true;
              this.speechStartSample = Math.max(0, this.vadSampleOffset - 4800); // 0.3s pre-roll buffer
              this.silenceStartOffset = 0;
            } else if (this.inSpeech) {
              if (!speech) {
                if (this.silenceStartOffset === 0) this.silenceStartOffset = this.vadSampleOffset;
              } else {
                this.silenceStartOffset = 0;
              }
            }
            this.vadSampleOffset += chunkStep;
          }

          const currentSample = fullSamples.length;

          // Case A: NOT currently in speech
          if (!this.inSpeech) {
            this.processedSampleOffset = Math.max(0, currentSample - 4800);
            return;
          }

          // Case B: IN speech
          const silenceDurationSec = this.silenceStartOffset > 0
            ? (currentSample - this.silenceStartOffset) / 16000
            : 0;
          const speechSegmentDurationSec = (currentSample - this.speechStartSample) / 16000;

          // Utterance completion check:
          // Condition 1: Silence hangover >= 0.85s
          // Condition 2: Max segment length >= 15.0s (buffer trimming per ufal/whisper_streaming)
          const isComplete = (silenceDurationSec >= 0.85) || (speechSegmentDurationSec >= 15.0);

          if (isComplete) {
            this.isTranscribing = true;
            try {
              // Bounded audio: up to silence onset + 0.1s tail (no trailing room noise!)
              const endSample = this.silenceStartOffset > 0
                ? Math.min(currentSample, this.silenceStartOffset + 1600)
                : currentSample;
              const speechChunk = fullSamples.subarray(this.speechStartSample, endSample);

              if (speechChunk.length >= 6400) { // at least 0.4s
                const isoRes = this.speakerIsolator.isolateUtterance(speechChunk, 16000);
                if (!isoRes.accepted) {
                  if (this.lastInterimText) {
                    this.emit('interim-cleared', { reason: isoRes.reason });
                  }
                  this.emit('voice-ignored', {
                    reason: isoRes.reason,
                    closestOtherSpeaker: isoRes.closestOtherSpeaker || '',
                    confidencePct: isoRes.confidencePct || 0,
                    relativeDb: isoRes.relativeDb || 0,
                    status: this.speakerIsolator.getStatus(),
                  });
                } else {
                  const targetAudio = isoRes.isolatedSamples && isoRes.isolatedSamples.length >= 3200
                    ? isoRes.isolatedSamples
                    : speechChunk;
                  const res = await this.transcribeAsync(targetAudio, {});
                  const text = cleanTranscript(res?.text || '');
                  if (text && this.active) {
                    const now = Date.now();
                    const speakerExtra = {
                      speakerId: isoRes.speakerId || '',
                      speakerName: isoRes.fullName || isoRes.speakerName || '',
                      speakerShortName: isoRes.shortName || isoRes.speakerName || '',
                      speakerConfidencePct: Math.round(Number(isoRes.confidencePct) || 0),
                      wasTrimmed: Boolean(isoRes.wasTrimmed),
                    };
                    this.emit('speaker-detected', { active: false, isFinal: true, ...speakerExtra });
                    const bubble = this.createBubblePayload(text, true, speakerExtra);
                    const utteranceWavBuffer = encodeMonoWavBuffer(targetAudio, 16000);
                    const payload = {
                      text,
                      isFinal: true,
                      elapsedMs: now - (this.recordingStartTime || now),
                      backgroundMode: this.backgroundMode,
                      ...speakerExtra,
                      bubble,
                      _utteranceWavBuffer: utteranceWavBuffer,
                    };
                    this.emit('stream-text', payload);
                    this.emit('bubble', bubble);
                  }
                }
              }
            } finally {
              this.isTranscribing = false;
              this.inSpeech = false;
              this.silenceStartOffset = 0;
              this.speechStartSample = currentSample;
              this.processedSampleOffset = currentSample;
              this.lastInterimText = '';
            }
            return;
          }

          // In speech, still vocalizing: emit interim text & live speaker identity if speech length >= 0.55s
          if (speechSegmentDurationSec >= 0.55 && !this.isTranscribing) {
            this.isTranscribing = true;
            try {
              const speechChunk = fullSamples.subarray(this.speechStartSample, currentSample);
              let allowInterim = true;
              let interimAudio = speechChunk;
              let speakerExtra = {};
              const interimIso = this.speakerIsolator.isolateUtterance(speechChunk, 16000);
              if (this.speakerIsolator.enabled && !interimIso.accepted) {
                allowInterim = false;
                if (this.lastInterimText) {
                  this.lastInterimText = '';
                  this.emit('interim-cleared', { reason: interimIso.reason });
                }
              } else {
                if (interimIso.isolatedSamples && interimIso.isolatedSamples.length >= 3200) {
                  interimAudio = interimIso.isolatedSamples;
                }
                speakerExtra = {
                  speakerId: interimIso.speakerId || '',
                  speakerName: interimIso.fullName || interimIso.speakerName || '',
                  speakerShortName: interimIso.shortName || interimIso.speakerName || '',
                  speakerConfidencePct: Math.round(Number(interimIso.confidencePct) || 0),
                };
                if (speakerExtra.speakerName) {
                  this.emit('speaker-detected', { active: true, isFinal: false, ...speakerExtra });
                }
              }

              if (allowInterim) {
                const res = await this.transcribeAsync(interimAudio, {});
                const text = cleanTranscript(res?.text || '');
                if (text && this.active && text !== this.lastInterimText) {
                  this.lastInterimText = text;
                  const now = Date.now();
                  const bubble = this.createBubblePayload(text, false, speakerExtra);
                  const payload = {
                    text,
                    isFinal: false,
                    elapsedMs: now - (this.recordingStartTime || now),
                    backgroundMode: this.backgroundMode,
                    ...speakerExtra,
                    bubble,
                  };
                  this.emit('interim-text', payload);
                  this.emit('bubble', bubble);
                }
              }
            } finally {
              this.isTranscribing = false;
            }
          }
        } catch (err) {
          console.warn('[stt-engine] Streaming transcribe error:', err.message);
          this.isTranscribing = false;
        }
      }, 250);
    }

    this.emit('activated', { device, startTime: this.recordingStartTime, recordingFile: tmpFile, backgroundMode: this.backgroundMode });
    return { ok: true, active: true, device, startTime: this.recordingStartTime, backgroundMode: this.backgroundMode };
  }

  /**
   * Deactivate listening and clean up
   */
  async deactivate() {
    if (!this.active) return { ok: true, active: false, backgroundMode: this.backgroundMode };
    const durationMs = this.recordingStartTime ? Date.now() - this.recordingStartTime : 0;
    this.active = false;
    this.recordingStartTime = null;

    if (this.streamInterval) {
      clearInterval(this.streamInterval);
      this.streamInterval = null;
    }

    const recFile = this.currentRecordingFile;
    this.currentRecordingFile = null;

    if (this.recordingProcess) {
      const proc = this.recordingProcess;
      this.recordingProcess = null;
      await new Promise((resolve) => {
        let resolved = false;
        const done = () => {
          if (!resolved) { resolved = true; resolve(); }
        };
        proc.once('close', done);
        proc.once('exit', done);
        try {
          proc.kill('SIGINT');
        } catch {
          done();
        }
        setTimeout(done, 500);
      });
    }

    // Wait briefly if an interim transcription pass is currently in flight
    for (let i = 0; i < 25; i++) {
      if (!this.isTranscribing) break;
      await new Promise(r => setTimeout(r, 100));
    }

    const wasBackground = this.backgroundMode;
    this.backgroundMode = false;

    if (process.env.ROBOS_TEST === '1' || process.env.ROBOS_TEST_MODE === '1') {
      if (recFile && fs.existsSync(recFile)) {
        try { fs.unlinkSync(recFile); } catch {}
      }
      this.processedSampleOffset = 0;
      this.silenceFinalEmitted = false;
      this.lastSpeechDetectedTime = 0;
      this.lastInterimText = '';
      this.emit('deactivated', { durationMs, text: '', backgroundMode: wasBackground });
      return { ok: true, active: false, durationMs, text: '', backgroundMode: wasBackground };
    }

    let text = '';

    if (wasBackground) {
      // In background/continuous streaming dictation mode:
      // Utterances were already streamed and finalized into individual bubbles!
      // If there was an unfinalized utterance in flight when user clicked stop, emit it as final.
      if (this.lastInterimText && !this.silenceFinalEmitted) {
        text = this.lastInterimText.trim();
        this.lastInterimText = '';
        if (text) {
          const bubble = this.createBubblePayload(text, true);
          this.emit('stream-text', { text, isFinal: true, durationMs, backgroundMode: wasBackground, bubble });
          this.emit('bubble', bubble);
        }
      }
      if (recFile && fs.existsSync(recFile)) {
        try { fs.unlinkSync(recFile); } catch {}
      }
    } else {
      // Push-to-talk mode: transcribe recorded file once on release (after speaker isolation)
      let pttSpeakerExtra = {};
      let ignoredPttVoice = false;
      if (recFile && fs.existsSync(recFile)) {
        try {
          const stats = fs.statSync(recFile);
          if (stats.size > 200) {
            const samples = readWavToFloat32(recFile);
            if (samples && samples.length >= 1600) {
              const isoRes = this.speakerIsolator.isolateUtterance(samples, 16000);
              if (!isoRes.accepted) {
                ignoredPttVoice = true;
                this.lastInterimText = '';
                this.emit('voice-ignored', {
                  reason: isoRes.reason,
                  closestOtherSpeaker: isoRes.closestOtherSpeaker || '',
                  confidencePct: isoRes.confidencePct || 0,
                  relativeDb: isoRes.relativeDb || 0,
                  status: this.speakerIsolator.getStatus(),
                });
              } else {
                const targetSamples = isoRes.isolatedSamples && isoRes.isolatedSamples.length >= 1600
                  ? isoRes.isolatedSamples
                  : samples;
                pttSpeakerExtra = {
                  speakerId: isoRes.speakerId || '',
                  speakerName: isoRes.fullName || isoRes.speakerName || '',
                  speakerShortName: isoRes.speakerName || '',
                  speakerConfidencePct: Math.round(Number(isoRes.confidencePct) || 0),
                  wasTrimmed: Boolean(isoRes.wasTrimmed),
                };
                const opts = targetSamples.length > 16000 * 30
                  ? { chunk_length_s: 30, stride_length_s: 5 }
                  : {};
                const res = await this.transcribeAsync(targetSamples, opts);
                text = cleanTranscript(res?.text || '');
              }
            }
          }
        } catch (err) {
          console.warn('[stt-engine] Transcription error:', err.message);
        } finally {
          try { fs.unlinkSync(recFile); } catch {}
        }
      }
      if (!ignoredPttVoice && !text && this.lastInterimText) {
        text = this.lastInterimText;
      }
      if (text) {
        const bubble = this.createBubblePayload(text, true, pttSpeakerExtra);
        this.emit('interim-text', { text, isFinal: true, durationMs, backgroundMode: wasBackground, ...pttSpeakerExtra, bubble });
        this.emit('stream-text', { text, isFinal: true, durationMs, backgroundMode: wasBackground, ...pttSpeakerExtra, bubble });
        this.emit('bubble', bubble);
      }
    }

    this.processedSampleOffset = 0;
    this.silenceFinalEmitted = false;
    this.lastSpeechDetectedTime = 0;

    this.emit('deactivated', { durationMs, text, backgroundMode: wasBackground });
    return { ok: true, active: false, durationMs, text, backgroundMode: wasBackground };
  }

  simulateStreamChunk(text, isFinal = false, extra = {}) {
    const { audioWavBase64, utteranceWavBuffer, ...cleanExtra } = extra || {};
    let wavBuf = Buffer.isBuffer(utteranceWavBuffer) ? utteranceWavBuffer : null;
    if (!wavBuf && typeof audioWavBase64 === 'string' && audioWavBase64.trim()) {
      try { wavBuf = Buffer.from(audioWavBase64.trim(), 'base64'); } catch {}
    }
    if (wavBuf && wavBuf.length > 44 && !cleanExtra.speakerName && this.speakerIsolator?.voiceProfiles) {
      try {
        const idRes = this.speakerIsolator.voiceProfiles.identifyWav(wavBuf);
        if (idRes && (idRes.identified || idRes.enrolledCount > 0)) {
          cleanExtra.speakerId = idRes.identified ? idRes.speakerId : '';
          cleanExtra.speakerName = idRes.identified ? (idRes.fullName || idRes.speakerName) : 'Unknown Speaker';
          cleanExtra.speakerConfidencePct = Math.round(Number(idRes.confidencePct) || 0);
        }
      } catch {}
    }
    if (cleanExtra.speakerName) {
      this.emit('speaker-detected', {
        active: !isFinal,
        isFinal: Boolean(isFinal),
        speakerId: cleanExtra.speakerId || '',
        speakerName: cleanExtra.speakerName,
        speakerConfidencePct: Math.round(Number(cleanExtra.speakerConfidencePct) || 0),
      });
    }
    const bubble = this.createBubblePayload(text, isFinal, cleanExtra);
    const data = {
      text: bubble.msg,
      isFinal,
      elapsedMs: 1000,
      backgroundMode: this.backgroundMode,
      timestamp: bubble.isoTime,
      ...(cleanExtra.speakerName ? {
        speakerId: cleanExtra.speakerId || '',
        speakerName: cleanExtra.speakerName,
        speakerConfidencePct: Math.round(Number(cleanExtra.speakerConfidencePct) || 0),
      } : {}),
      bubble,
      ...(wavBuf ? { _utteranceWavBuffer: wavBuf } : {}),
    };
    this.emit('interim-text', data);
    this.emit('stream-text', data);
    this.emit('bubble', bubble);
    return bubble;
  }

  /**
   * Transcribe dictated text or audio explicitly
   */
  async processDictation(input, options = {}) {
    const text = typeof input === 'string' ? input.trim() : (input.text || '').trim();
    const durationMs = options.durationMs || (this.recordingStartTime ? Date.now() - this.recordingStartTime : 2000);
    const device = options.device || this.configuredDevice;

    const result = {
      text,
      durationMs,
      device,
      confidence: options.confidence || 0.98,
      timestamp: new Date().toISOString(),
    };

    this.emit('dictation', result);
    return result;
  }

  /**
   * Transcribe a raw 16kHz PCM16LE WAV Buffer on the server using SOTA C++ ASR
   * (NVIDIA Parakeet TDT 0.6B v2 INT8 -> Moonshine INT8 -> Whisper fallback),
   * with gentle silence trimming, peak AGC gain normalization, and optional GTCRN denoising.
   */
  async transcribeWavBuffer(wavBuffer, options = {}) {
    const rawSamples = decodeWavBufferToFloat32(wavBuffer);
    if (!rawSamples || rawSamples.length < 800) {
      return { ok: true, text: '', modelId: null };
    }
    const trimmed = trimSilenceFloat32(rawSamples, 16000);
    if (!trimmed || trimmed.length < 640) {
      return { ok: true, text: '', modelId: 'vad-trimmed-empty' };
    }
    let samples = normalizeAudioFloat32(trimmed);
    let denoised = false;
    if (options.denoise) {
      const denoiser = getSpeechDenoiser();
      if (denoiser) {
        try {
          const enhanced = denoiser.run({ samples, sampleRate: 16000 });
          if (enhanced && enhanced.samples && enhanced.samples.length > 0) {
            samples = normalizeAudioFloat32(enhanced.samples);
            denoised = true;
          }
        } catch (err) {
          console.warn('[stt-engine] GTCRN denoise error:', err.message);
        }
      }
    }

    const fast = getFastAsrRecognizer();
    if (fast && fast.rec) {
      try {
        const stream = fast.rec.createStream();
        stream.acceptWaveform({ sampleRate: 16000, samples });
        fast.rec.decode(stream);
        const out = fast.rec.getResult(stream);
        const cleaned = cleanTranscript(out?.text || '');
        return {
          ok: true,
          text: cleaned,
          modelId: denoised ? `${fast.modelId}+gtcrn` : fast.modelId,
          denoised,
        };
      } catch (err) {
        console.warn('[stt-engine] Fast C++ ASR decode error, falling back:', err.message);
      }
    }

    const opts = samples.length > 16000 * 30
      ? { chunk_length_s: 30, stride_length_s: 5 }
      : {};
    const res = await this.transcribeAsync(samples, opts);
    const cleaned = cleanTranscript(res?.text || '');
    return {
      ok: true,
      text: cleaned,
      modelId: res?.modelId || 'Xenova/whisper-base.en',
      denoised,
    };
  }
}

module.exports = {
  STTEngine,
  AdaptiveEnergyVad,
  readWavToFloat32,
  decodeWavBufferToFloat32,
  trimSilenceFloat32,
  normalizeAudioFloat32,
  cleanTranscript,
  getFastAsrRecognizer,
  getFastMoonshineRecognizer,
  getSpeechDenoiser,
};
