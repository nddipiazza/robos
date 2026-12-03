'use strict';

/**
 * RobOS Voice Profile, Neural CAM++ Speaker ID & Target-Speaker Isolation Library
 * (`robos-lib/voice-profile`)
 * -------------------------------------------------------------------------------
 * Shared library usable by any RobOS Electron app, CLI, daemon, or game to:
 *   1. Read, enroll, verify, and manage neural `voiceProfile` objects stored
 *      directly on RobOS Users (`~/.config/robos/people/<uid>.json`) with
 *      automatic backwards-compatible mirroring to `~/.config/robos/voice-speakers.json`
 *      and lossless hydration from legacy voice samples.
 *   2. Identify *who* is speaking (`identifySpeaker`) or biometrically verify a
 *      specific RobOS User (`verifySpeaker`) using the C++ `sherpa-onnx-node`
 *      WeSpeaker VoxCeleb CAM++ 512-dim neural speaker verification model
 *      (~20-44ms on CPU) with a deterministic 32-dim pitch + formant spectral
 *      fallback when ONNX models are absent or in hermetic unit tests.
 *   3. Isolate a single main speaker with a direct voice line to the microphone
 *      in a crowded room (`TargetSpeakerIsolator`) by combining:
 *        - Direct-line inverse-square proximity & on-axis consonant clarity gating
 *        - Sliding sub-window speaker diarization & non-target audio masking
 *        - 512-dim CAM++ biometric verification + cohort impostor rejection
 *        - Zero-enrollment session main-speaker auto-lock fallback
 */

const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const peopleStore = require('./people-store');

const DEFAULT_SAMPLE_RATE = 16000;
const MAX_SAMPLES_PER_SPEAKER = 8;
const CAMPP_DEFAULT_THRESHOLD = 0.52;
const FALLBACK_DEFAULT_THRESHOLD = 0.86;

const ISOLATION_PRESETS = {
  strict: {
    id: 'strict',
    label: 'Strict (High-Confidence Match & Close Mic)',
    camppThreshold: 0.60,
    fallbackThreshold: 0.89,
    directLineDropDb: -10.5,
    impostorMargin: 0.01,
    minDirectClarity: 0.20,
  },
  balanced: {
    id: 'balanced',
    label: 'Balanced (Direct Mic Line + Neural Voice ID)',
    camppThreshold: 0.52,
    fallbackThreshold: 0.84,
    directLineDropDb: -13.5,
    impostorMargin: 0.04,
    minDirectClarity: 0.12,
  },
  permissive: {
    id: 'permissive',
    label: 'Permissive (Reject Distant & Impostor Voices)',
    camppThreshold: 0.43,
    fallbackThreshold: 0.78,
    directLineDropDb: -17.5,
    impostorMargin: 0.07,
    minDirectClarity: 0.06,
  },
};

let _cachedExtractor = null;
let _extractorLoadAttempted = false;

/**
 * Load C++ `sherpa-onnx-node` WeSpeaker CAM++ 512-dim ONNX speaker extractor if installed.
 */
function getCamPlusPlusExtractor() {
  if (process.env.ROBOS_TEST === '1' && process.env.ROBOS_ENABLE_CAMPP_IN_TEST !== '1') {
    return null;
  }
  if (_cachedExtractor) return _cachedExtractor;
  if (_extractorLoadAttempted) return null;
  _extractorLoadAttempted = true;

  const home = os.homedir();
  const baseDirs = [
    path.join(home, '.local/share/robos/asr-fast'),
    '/usr/local/share/robos/asr-fast',
  ];

  for (const base of baseDirs) {
    const addonDir = path.join(base, 'node_modules/sherpa-onnx-node');
    const modelPath = path.join(base, 'wespeaker_en_voxceleb_cam++.onnx');
    if (fs.existsSync(addonDir) && fs.existsSync(modelPath)) {
      try {
        const sherpa = require(addonDir);
        const numThreads = Math.min(4, Math.max(2, Math.floor((os.cpus()?.length || 4) / 2)));
        _cachedExtractor = new sherpa.SpeakerEmbeddingExtractor({
          model: modelPath,
          numThreads,
          debug: 0,
          provider: 'cpu',
        });
        return _cachedExtractor;
      } catch (err) {
        console.warn('[voice-profile] Failed to load CAM++ extractor, using spectral fallback:', err.message);
      }
    }
  }
  return null;
}

// ── Vector & Math Utilities ──────────────────────────────────────────────────

function l2Normalize(vec) {
  if (!vec || !vec.length) return [];
  let sumSq = 0;
  for (let i = 0; i < vec.length; i++) {
    const v = Number(vec[i]) || 0;
    sumSq += v * v;
  }
  const norm = Math.sqrt(sumSq);
  if (norm < 1e-9) return Array.from({ length: vec.length }, () => 0);
  const out = new Array(vec.length);
  for (let i = 0; i < vec.length; i++) {
    out[i] = Math.round(((Number(vec[i]) || 0) / norm) * 1e6) / 1e6;
  }
  return out;
}

function cosineSimilarity(a, b) {
  if (!a || !b || a.length !== b.length || a.length === 0) return 0;
  let dot = 0;
  let na = 0;
  let nb = 0;
  for (let i = 0; i < a.length; i++) {
    const va = Number(a[i]) || 0;
    const vb = Number(b[i]) || 0;
    dot += va * vb;
    na += va * va;
    nb += vb * vb;
  }
  const denom = Math.sqrt(na) * Math.sqrt(nb);
  return denom < 1e-9 ? 0 : dot / denom;
}

function computeCentroid(vectors) {
  if (!Array.isArray(vectors) || vectors.length === 0) return [];
  const valid = vectors.filter((v) => Array.isArray(v) && v.length > 0);
  if (!valid.length) return [];
  const dim = valid[0].length;
  const sum = new Float64Array(dim);
  let count = 0;
  for (const v of valid) {
    if (v.length !== dim) continue;
    for (let i = 0; i < dim; i++) sum[i] += Number(v[i]) || 0;
    count++;
  }
  if (!count) return [];
  return l2Normalize(sum);
}

// ── WAV Decoding, Encoding, Resampling & Acoustic Physics ────────────────────

/**
 * Decode a RIFF WAVE Buffer or file path into mono Float32Array + true header sampleRate.
 * Supports 16-bit PCM, 24-bit PCM, 32-bit PCM, and 32-bit IEEE Float WAVs, mono or multi-channel.
 */
function decodeWavToMonoFloat32(wavBufferOrPath) {
  let buffer = wavBufferOrPath;
  if (typeof wavBufferOrPath === 'string') {
    if (!fs.existsSync(wavBufferOrPath)) return null;
    try {
      buffer = fs.readFileSync(wavBufferOrPath);
    } catch {
      return null;
    }
  }
  if (!Buffer.isBuffer(buffer) || buffer.length <= 44) return null;

  try {
    const isRiff = buffer.toString('ascii', 0, 4) === 'RIFF' && buffer.toString('ascii', 8, 12) === 'WAVE';
    let audioFormat = 1;
    let numChannels = 1;
    let sampleRate = DEFAULT_SAMPLE_RATE;
    let bitsPerSample = 16;

    if (isRiff) {
      let offset = 12;
      while (offset <= buffer.length - 8) {
        const chunkId = buffer.toString('ascii', offset, offset + 4);
        const chunkSize = buffer.readUInt32LE(offset + 4);
        const chunkDataStart = offset + 8;

        if (chunkId === 'fmt ' && chunkSize >= 16 && chunkDataStart + 16 <= buffer.length) {
          audioFormat = buffer.readUInt16LE(chunkDataStart);
          numChannels = Math.max(1, buffer.readUInt16LE(chunkDataStart + 2));
          sampleRate = buffer.readUInt32LE(chunkDataStart + 4) || DEFAULT_SAMPLE_RATE;
          bitsPerSample = buffer.readUInt16LE(chunkDataStart + 14) || 16;
        } else if (chunkId === 'data') {
          const availBytes = (chunkSize > 0 && chunkSize <= buffer.length - chunkDataStart)
            ? chunkSize
            : Math.max(0, buffer.length - chunkDataStart);
          const bytesPerSample = Math.max(1, Math.floor(bitsPerSample / 8));
          const frameStride = bytesPerSample * numChannels;
          const frameCount = Math.floor(availBytes / frameStride);
          if (frameCount <= 0) return null;

          const mono = new Float32Array(frameCount);
          for (let f = 0; f < frameCount; f++) {
            let sum = 0;
            for (let ch = 0; ch < numChannels; ch++) {
              const pos = chunkDataStart + f * frameStride + ch * bytesPerSample;
              if (audioFormat === 3 && bitsPerSample === 32) {
                sum += buffer.readFloatLE(pos);
              } else if (bitsPerSample === 16) {
                sum += buffer.readInt16LE(pos) / 32768.0;
              } else if (bitsPerSample === 24) {
                const b0 = buffer[pos];
                const b1 = buffer[pos + 1];
                const b2 = buffer[pos + 2];
                const int24 = (b0 | (b1 << 8) | (b2 << 16)) << 8 >> 8;
                sum += int24 / 8388608.0;
              } else if (bitsPerSample === 32) {
                sum += buffer.readInt32LE(pos) / 2147483648.0;
              } else if (bitsPerSample === 8) {
                sum += (buffer[pos] - 128) / 128.0;
              }
            }
            mono[f] = sum / numChannels;
          }
          return { samples: mono, sampleRate, channels: numChannels };
        }

        const padded = chunkSize + (chunkSize % 2);
        offset = chunkSize > 0 ? chunkDataStart + padded : chunkDataStart;
      }
    }

    // Raw 44-byte header fallback (16-bit mono 16kHz)
    const sampleCount = Math.floor((buffer.length - 44) / 2);
    if (sampleCount <= 0) return null;
    const mono = new Float32Array(sampleCount);
    for (let i = 0; i < sampleCount; i++) {
      mono[i] = buffer.readInt16LE(44 + i * 2) / 32768.0;
    }
    return { samples: mono, sampleRate: DEFAULT_SAMPLE_RATE, channels: 1 };
  } catch {
    return null;
  }
}

/**
 * Encode a mono Float32Array into a standard 16-bit PCM RIFF WAVE Buffer.
 */
function encodeMonoWavBuffer(samples, sampleRate = DEFAULT_SAMPLE_RATE) {
  const len = samples ? samples.length : 0;
  const dataBytes = len * 2;
  const buf = Buffer.alloc(44 + dataBytes);
  buf.write('RIFF', 0);
  buf.writeUInt32LE(36 + dataBytes, 4);
  buf.write('WAVE', 8);
  buf.write('fmt ', 12);
  buf.writeUInt32LE(16, 16);
  buf.writeUInt16LE(1, 20); // PCM
  buf.writeUInt16LE(1, 22); // Mono
  buf.writeUInt32LE(sampleRate, 24);
  buf.writeUInt32LE(sampleRate * 2, 28);
  buf.writeUInt16LE(2, 32);
  buf.writeUInt16LE(16, 34);
  buf.write('data', 36);
  buf.writeUInt32LE(dataBytes, 40);
  for (let i = 0; i < len; i++) {
    const clamped = Math.max(-1, Math.min(1, Number(samples[i]) || 0));
    buf.writeInt16LE(Math.round(clamped * 32767), 44 + i * 2);
  }
  return buf;
}

/**
 * Resample a mono Float32Array to target sampleRate (default 16000 Hz) using a
 * Hamming-windowed sinc low-pass filter so non-integer ratios (24kHz, 44.1kHz, 48kHz -> 16kHz)
 * preserve formant & vocal timbre geometry without aliasing or box-filter HF roll-off.
 */
function resampleFloat32(samples, fromRate, toRate = DEFAULT_SAMPLE_RATE) {
  if (!samples || samples.length === 0) return new Float32Array(0);
  const srcRate = Number(fromRate) || DEFAULT_SAMPLE_RATE;
  const dstRate = Number(toRate) || DEFAULT_SAMPLE_RATE;
  if (srcRate === dstRate) return samples;

  const ratio = srcRate / dstRate;
  const outLen = Math.max(1, Math.round(samples.length / ratio));
  const out = new Float32Array(outLen);
  const cutoff = ratio > 1.0 ? (0.94 / ratio) : 0.94;
  const halfTaps = 8;
  const filterScale = ratio > 1.0 ? (1.0 / ratio) : 1.0;

  for (let i = 0; i < outLen; i++) {
    const center = i * ratio;
    const iCenter = Math.floor(center);
    const jMin = Math.max(0, iCenter - halfTaps + 1);
    const jMax = Math.min(samples.length - 1, iCenter + halfTaps);
    let acc = 0;
    let wSum = 0;
    for (let j = jMin; j <= jMax; j++) {
      const x = j - center;
      const sx = x * filterScale;
      const arg = Math.PI * cutoff * x;
      const sinc = Math.abs(arg) < 1e-7 ? 1.0 : Math.sin(arg) / arg;
      const winPos = sx / halfTaps;
      if (Math.abs(winPos) >= 1.0) continue;
      const hamming = 0.54 + 0.46 * Math.cos(Math.PI * winPos);
      const w = sinc * hamming;
      acc += samples[j] * w;
      wSum += w;
    }
    out[i] = wSum !== 0 ? acc / wSum : samples[Math.min(samples.length - 1, Math.max(0, iCenter))];
  }
  return out;
}

/**
 * Trim leading and trailing silence from 16kHz Float32 speech samples.
 */
function trimSilenceFloat32(samples, sampleRate = DEFAULT_SAMPLE_RATE, threshold = 0.012) {
  if (!samples || samples.length === 0) return new Float32Array(0);
  const win = Math.max(80, Math.floor(sampleRate * 0.01)); // 10ms window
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
  const pad = Math.floor(sampleRate * 0.08);
  const start = Math.max(0, first - pad);
  const end = Math.min(samples.length, last + pad);
  return samples.subarray(start, end);
}

function goertzelPower(samples, offset, length, freqHz, sampleRate) {
  if (length <= 0) return 0;
  const omega = (2 * Math.PI * freqHz) / sampleRate;
  const coeff = 2 * Math.cos(omega);
  let s1 = 0;
  let s2 = 0;
  for (let i = 0; i < length; i++) {
    const s0 = samples[offset + i] + coeff * s1 - s2;
    s2 = s1;
    s1 = s0;
  }
  return Math.max(0, (s1 * s1 + s2 * s2 - coeff * s1 * s2) / (length * length));
}

/**
 * Compute physical & vocal acoustic telemetry used for:
 *   1. Direct-voice-line-to-mic proximity verification (activeRms, high-band consonant clarity)
 *   2. Speaker vocal profile metadata (meanPitchHz, spectralCentroidHz, meanRms)
 */
function computeAcousticStats(samples, sampleRate = DEFAULT_SAMPLE_RATE) {
  if (!samples || samples.length < 320) {
    return {
      rms: 0,
      activeRms: 0,
      peak: 0,
      crestFactor: 0,
      meanPitchHz: 0,
      spectralCentroidHz: 0,
      highBandRatio: 0,
      directLineClarity: 0,
    };
  }

  const n = samples.length;
  let sumSq = 0;
  let peak = 0;
  for (let i = 0; i < n; i++) {
    const a = Math.abs(samples[i]);
    sumSq += a * a;
    if (a > peak) peak = a;
  }
  const rms = Math.sqrt(sumSq / n);

  // 80th-percentile 20ms frame RMS so pauses between words don't penalize active vocal loudness
  const frameWin = Math.max(160, Math.floor(sampleRate * 0.02));
  const frameRmsList = [];
  for (let i = 0; i + frameWin <= n; i += frameWin) {
    let fSq = 0;
    for (let j = 0; j < frameWin; j++) {
      const v = samples[i + j];
      fSq += v * v;
    }
    const fRms = Math.sqrt(fSq / frameWin);
    if (fRms > 0.003) frameRmsList.push(fRms);
  }
  frameRmsList.sort((a, b) => a - b);
  const activeRms = frameRmsList.length > 0
    ? frameRmsList[Math.min(frameRmsList.length - 1, Math.floor(frameRmsList.length * 0.8))]
    : rms;

  // Pitch F0 estimation via autocorrelation (75Hz .. 400Hz)
  const minLag = Math.max(20, Math.floor(sampleRate / 400));
  const maxLag = Math.min(Math.floor(sampleRate / 75), Math.floor(sampleRate * 0.015));
  const pFrame = Math.min(1024, n);
  const pStep = Math.max(256, Math.floor((n - pFrame) / 10) || 256);
  let pitchSum = 0;
  let voicedCount = 0;
  for (let start = 0; start + pFrame <= n; start += pStep) {
    let bestLag = minLag;
    let bestCorr = 0;
    let energy0 = 0;
    for (let j = 0; j < pFrame - maxLag; j += 2) {
      energy0 += samples[start + j] * samples[start + j];
    }
    if (energy0 < 1e-4) continue;
    for (let lag = minLag; lag <= maxLag; lag += 2) {
      let c = 0;
      for (let j = 0; j < pFrame - maxLag; j += 2) {
        c += samples[start + j] * samples[start + j + lag];
      }
      const normCorr = c / (energy0 + 1e-9);
      if (normCorr > bestCorr) {
        bestCorr = normCorr;
        bestLag = lag;
      }
    }
    if (bestCorr > 0.32) {
      pitchSum += sampleRate / bestLag;
      voicedCount++;
    }
  }
  const meanPitchHz = voicedCount > 0 ? Math.round((pitchSum / voicedCount) * 10) / 10 : 0;

  // Spectral band analysis: direct-line speech has crisp 1.8kHz-5kHz consonant/formant energy
  // whereas off-axis / distant room chatter suffers head-shadow & reverberant high-freq roll-off
  const probeLen = Math.min(4096, n);
  const probeOffset = Math.floor((n - probeLen) / 2);
  const lowFreqs = [180, 320, 520, 800];
  const midHighFreqs = [1400, 2100, 3000, 4200, 5200];
  let lowEnergy = 0;
  let highEnergy = 0;
  let weightedFreqSum = 0;
  let totalBandEnergy = 0;

  for (const f of lowFreqs) {
    const p = Math.sqrt(goertzelPower(samples, probeOffset, probeLen, f, sampleRate));
    lowEnergy += p;
    weightedFreqSum += f * p;
    totalBandEnergy += p;
  }
  for (const f of midHighFreqs) {
    const p = Math.sqrt(goertzelPower(samples, probeOffset, probeLen, f, sampleRate));
    highEnergy += p;
    weightedFreqSum += f * p;
    totalBandEnergy += p;
  }

  const spectralCentroidHz = totalBandEnergy > 1e-9 ? Math.round(weightedFreqSum / totalBandEnergy) : 0;
  const highBandRatio = lowEnergy > 1e-9 ? highEnergy / lowEnergy : 0;
  const crestFactor = rms > 1e-6 ? peak / rms : 0;

  // Direct-line clarity score in [0, 1]
  const clarityFromRatio = Math.min(1, highBandRatio / 0.55);
  const clarityFromCentroid = Math.min(1, Math.max(0, (spectralCentroidHz - 350) / 1400));
  const directLineClarity = Math.round((0.6 * clarityFromRatio + 0.4 * clarityFromCentroid) * 1000) / 1000;

  return {
    rms: Math.round(rms * 1e5) / 1e5,
    activeRms: Math.round(activeRms * 1e5) / 1e5,
    peak: Math.round(peak * 1e5) / 1e5,
    crestFactor: Math.round(crestFactor * 100) / 100,
    meanPitchHz,
    spectralCentroidHz,
    highBandRatio: Math.round(highBandRatio * 1000) / 1000,
    directLineClarity,
  };
}

/**
 * Deterministic 32-dim spectral/pitch fallback embedding when CAM++ ONNX is not installed.
 */
function computeSpectralFallbackEmbedding(samples, sampleRate = DEFAULT_SAMPLE_RATE) {
  const dim = 32;
  const feat = new Float64Array(dim);
  const n = samples ? samples.length : 0;
  if (n < 320) return l2Normalize(feat);

  let zc = 0;
  let sumSq = 0;
  for (let i = 1; i < n; i++) {
    if ((samples[i] >= 0 && samples[i - 1] < 0) || (samples[i] < 0 && samples[i - 1] >= 0)) zc++;
    sumSq += samples[i] * samples[i];
  }
  const zcr = zc / n;
  const rms = Math.sqrt(sumSq / n);
  feat[0] = zcr * 10;
  feat[1] = Math.log1p(rms * 20);

  const minLag = Math.max(20, Math.floor(sampleRate / 400));
  const maxLag = Math.min(Math.floor(sampleRate / 75), 240);
  const frameLen = Math.min(1024, n);
  const step = Math.max(256, Math.floor((n - frameLen) / 12) || 256);
  let bestLagSum = 0;
  let voicedFrames = 0;
  for (let start = 0; start + frameLen <= n; start += step) {
    let bestLag = minLag;
    let bestCorr = -1;
    for (let lag = minLag; lag <= maxLag; lag += 2) {
      let c = 0;
      for (let j = 0; j < frameLen - lag; j += 2) {
        c += samples[start + j] * samples[start + j + lag];
      }
      if (c > bestCorr) {
        bestCorr = c;
        bestLag = lag;
      }
      const bin = 2 + Math.min(15, Math.floor(((lag - minLag) / Math.max(1, maxLag - minLag)) * 16));
      feat[bin] += Math.max(0, c);
    }
    if (bestCorr > 0.001) {
      bestLagSum += sampleRate / bestLag;
      voicedFrames++;
    }
  }
  const meanPitchHz = voicedFrames > 0 ? bestLagSum / voicedFrames : 150;
  feat[18] = meanPitchHz / 300;

  const freqs = [110, 165, 220, 300, 420, 580, 800, 1100, 1500, 2000, 2600, 3300, 4100];
  const probeLen = Math.min(4096, n);
  const probeOffset = Math.floor((n - probeLen) / 2);
  for (let fi = 0; fi < freqs.length; fi++) {
    const omega = (2 * Math.PI * freqs[fi]) / sampleRate;
    const coeff = 2 * Math.cos(omega);
    let s1 = 0;
    let s2 = 0;
    for (let i = 0; i < probeLen; i++) {
      const s0 = samples[probeOffset + i] + coeff * s1 - s2;
      s2 = s1;
      s1 = s0;
    }
    const power = Math.max(0, s1 * s1 + s2 * s2 - coeff * s1 * s2) / probeLen;
    feat[19 + fi] = Math.log1p(power * 100);
  }

  return l2Normalize(feat);
}

/**
 * Normalize arbitrary audio input (Float32Array, WAV Buffer, or WAV file path) into 16kHz mono Float32Array.
 */
function normalizeAudioTo16kMono(audioInput, inputSampleRate = DEFAULT_SAMPLE_RATE) {
  if (audioInput instanceof Float32Array) {
    return resampleFloat32(audioInput, inputSampleRate || DEFAULT_SAMPLE_RATE, DEFAULT_SAMPLE_RATE);
  }
  if (ArrayBuffer.isView(audioInput) && !Buffer.isBuffer(audioInput)) {
    const f32 = Float32Array.from(audioInput);
    return resampleFloat32(f32, inputSampleRate || DEFAULT_SAMPLE_RATE, DEFAULT_SAMPLE_RATE);
  }
  const decoded = decodeWavToMonoFloat32(audioInput);
  if (!decoded || !decoded.samples || decoded.samples.length === 0) return null;
  return resampleFloat32(decoded.samples, decoded.sampleRate || DEFAULT_SAMPLE_RATE, DEFAULT_SAMPLE_RATE);
}

/**
 * Extract an L2-normalized voiceprint embedding + acoustic telemetry from WAV Buffer, file path, or Float32Array.
 */
function extractVoiceEmbedding(audioInput, sampleRate = DEFAULT_SAMPLE_RATE, options = {}) {
  const mono16k = normalizeAudioTo16kMono(audioInput, sampleRate);
  if (!mono16k || mono16k.length === 0) {
    return { ok: false, error: 'Invalid or empty audio buffer.', durationSec: 0 };
  }
  const minDurationSec = options.minDurationSec !== undefined ? Number(options.minDurationSec) : 0.35;
  const trimmed = options.skipTrim ? mono16k : trimSilenceFloat32(mono16k, DEFAULT_SAMPLE_RATE);
  const durationSec = trimmed.length / DEFAULT_SAMPLE_RATE;
  if (durationSec < minDurationSec) {
    return {
      ok: false,
      error: 'Speech clip is too short for voiceprint extraction (speak at least half a second).',
      durationSec,
    };
  }

  const acousticStats = computeAcousticStats(trimmed, DEFAULT_SAMPLE_RATE);
  const extractor = getCamPlusPlusExtractor();
  if (extractor) {
    try {
      const stream = extractor.createStream();
      stream.acceptWaveform({ sampleRate: DEFAULT_SAMPLE_RATE, samples: trimmed });
      stream.inputFinished();
      if (extractor.isReady(stream)) {
        const rawVec = extractor.compute(stream);
        if (rawVec && rawVec.length > 0) {
          return {
            ok: true,
            engine: 'wespeaker-cam++',
            dim: rawVec.length,
            embedding: l2Normalize(rawVec),
            durationSec,
            acousticStats,
          };
        }
      }
    } catch (err) {
      console.warn('[voice-profile] CAM++ compute error:', err.message);
    }
  }

  const fallbackVec = computeSpectralFallbackEmbedding(trimmed, DEFAULT_SAMPLE_RATE);
  return {
    ok: true,
    engine: 'spectral-fallback',
    dim: fallbackVec.length,
    embedding: fallbackVec,
    durationSec,
    acousticStats,
  };
}

function slugifySpeakerId(str) {
  return String(str || '')
    .trim()
    .toLowerCase()
    .replace(/['"]/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '') || 'speaker';
}

function cleanPersonDisplayShortName(person) {
  if (!person) return '';
  if (person.nickname && String(person.nickname).trim()) return String(person.nickname).trim();
  const rawName = String(person.displayName || person.name || '').trim();
  const quoted = rawName.match(/"([^"]+)"/);
  if (quoted) return quoted[1].trim();
  return rawName.split(/\s+/)[0] || rawName;
}

// ── Unified RobOS User VoiceProfile Manager & SpeakerIdentifier ──────────────

class VoiceProfileManager {
  constructor(options = {}) {
    this.homeDir = options.homeDir || process.env.HOME || os.homedir();
    this._configDirOverride = options.configDir || null;
    this._storeFileOverride = options.storeFile || null;
    this._peopleDirOverride = options.peopleDir || null;
    this._autoHydrateLegacy = options.hydrateLegacySamples !== false;
    this._legacyHydratedForDir = '';
    this._cache = null;
    this._cachePath = '';
    this._lastMtimeMs = 0;
    this._lastPeopleSig = '';
  }

  get configDir() {
    return this._configDirOverride || process.env.ROBOS_CONFIG_DIR || path.join(this.homeDir, '.config', 'robos');
  }

  get storeFile() {
    return this._storeFileOverride || process.env.ROBOS_SPEAKERS_FILE || path.join(this.configDir, 'voice-speakers.json');
  }

  get peopleDir() {
    return this._peopleDirOverride || process.env.ROBOS_PEOPLE_DIR || path.join(this.configDir, 'people');
  }

  getEngineName() {
    return getCamPlusPlusExtractor() ? 'wespeaker-cam++' : 'spectral-fallback';
  }

  _isCustomTestIsolation() {
    return Boolean(
      process.env.ROBOS_TEST === '1' ||
      process.env.ROBOS_TEST_MODE === '1' ||
      this._storeFileOverride ||
      this._peopleDirOverride ||
      process.env.ROBOS_SPEAKERS_FILE ||
      process.env.ROBOS_PEOPLE_DIR
    );
  }

  _canSyncPeopleDir() {
    const hasStoreOverride = Boolean(this._storeFileOverride || process.env.ROBOS_SPEAKERS_FILE);
    const hasPeopleOverride = Boolean(
      this._peopleDirOverride ||
      this._configDirOverride ||
      process.env.ROBOS_PEOPLE_DIR ||
      process.env.ROBOS_CONFIG_DIR
    );
    if (hasStoreOverride && !hasPeopleOverride) return false;
    return true;
  }

  _computePeopleDirSig() {
    if (!fs.existsSync(this.peopleDir)) return 'missing';
    try {
      const files = fs.readdirSync(this.peopleDir).filter((f) => f.endsWith('.json') && f !== 'config.json').sort();
      return files.map((f) => {
        try { return `${f}:${fs.statSync(path.join(this.peopleDir, f)).mtimeMs}`; } catch { return f; }
      }).join('|');
    } catch {
      return 'err';
    }
  }

  _readPersonRaw(uid) {
    if (!uid) return null;
    const fp = path.join(this.peopleDir, `${uid}.json`);
    if (!fs.existsSync(fp)) return null;
    try {
      return JSON.parse(fs.readFileSync(fp, 'utf8'));
    } catch {
      return null;
    }
  }

  _writePersonVoiceProfile(uid, voiceProfileObj) {
    if (!uid) return false;
    const fp = path.join(this.peopleDir, `${uid}.json`);
    if (!fs.existsSync(fp)) return false;
    try {
      const raw = JSON.parse(fs.readFileSync(fp, 'utf8'));
      const updated = peopleStore.normalizePerson({
        ...raw,
        uid: raw.uid || uid,
        voiceProfile: voiceProfileObj,
      });
      delete updated.photoDataUrl;
      updated.photos = (updated.photos || []).map(({ id, url, caption }) => ({ id, url, caption }));
      const tmp = `${fp}.${process.pid}.${Date.now()}.tmp`;
      fs.writeFileSync(tmp, `${JSON.stringify(updated, null, 2)}\n`, 'utf8');
      fs.renameSync(tmp, fp);
      return true;
    } catch (err) {
      console.warn(`[voice-profile] Failed to update voiceProfile on RobOS User ${uid}:`, err.message);
      return false;
    }
  }

  /**
   * Automatically hydrate RobOS User `voiceProfile` objects from legacy `~/.config/robos/voice-samples/<username>/*.wav`
   * and `~/.config/robos/voice-profiles.json` when a user has recorded samples on disk but no `voiceProfile` yet.
   */
  hydrateLegacyVoiceSamples(options = {}) {
    const force = Boolean(options.force);
    if (!force && this._isCustomTestIsolation()) return { hydrated: 0, users: [] };
    if (!force && this._legacyHydratedForDir === this.peopleDir) return { hydrated: 0, users: [] };
    this._legacyHydratedForDir = this.peopleDir;

    if (!fs.existsSync(this.peopleDir)) return { hydrated: 0, users: [] };
    const activeEngine = this.getEngineName();
    const samplesRoot = options.samplesDir || path.join(this.configDir, 'voice-samples');
    const legacyProfilesFile = options.legacyProfilesFile || path.join(this.configDir, 'voice-profiles.json');

    let legacyProfiles = [];
    if (fs.existsSync(legacyProfilesFile)) {
      try {
        const parsed = JSON.parse(fs.readFileSync(legacyProfilesFile, 'utf8'));
        if (parsed && Array.isArray(parsed.profiles)) legacyProfiles = parsed.profiles;
      } catch {}
    }

    const hydratedUsers = [];
    const files = fs.readdirSync(this.peopleDir).filter((f) => f.endsWith('.json') && f !== 'config.json');
    for (const f of files) {
      const uid = f.replace(/\.json$/, '');
      const raw = this._readPersonRaw(uid);
      if (!raw) continue;
      const existingVp = peopleStore.normalizeVoiceProfile(raw.voiceProfile);
      if (existingVp.enrolled && existingVp.engine === activeEngine && !force) continue;

      // Collect candidate WAV files from ~/.config/robos/voice-samples/<uid|username|nickname>/ and voice-profiles.json
      const wavCandidates = [];
      const folderKeys = [raw.uid, raw.username, raw.nickname, slugifySpeakerId(raw.firstName)]
        .filter(Boolean)
        .map((s) => String(s).trim());

      for (const key of folderKeys) {
        const dir = path.join(samplesRoot, key);
        if (fs.existsSync(dir)) {
          try {
            for (const wf of fs.readdirSync(dir).sort()) {
              if (wf.toLowerCase().endsWith('.wav')) {
                const full = path.join(dir, wf);
                if (!wavCandidates.includes(full)) wavCandidates.push(full);
              }
            }
          } catch {}
        }
      }

      const lowerKeys = new Set(
        [raw.uid, raw.username, raw.nickname, raw.firstName, raw.displayName, raw.name]
          .filter(Boolean)
          .map((s) => String(s).trim().toLowerCase())
      );
      for (const lp of legacyProfiles) {
        const lpKeys = [lp.userId, lp.robosUserUid, lp.name, lp.displayName]
          .filter(Boolean)
          .map((s) => String(s).trim().toLowerCase());
        if (lpKeys.some((k) => lowerKeys.has(k)) && Array.isArray(lp.samples)) {
          for (const s of lp.samples) {
            if (s && s.wavPath && fs.existsSync(s.wavPath) && !wavCandidates.includes(s.wavPath)) {
              wavCandidates.push(s.wavPath);
            }
          }
        }
      }

      if (!wavCandidates.length) continue;

      const embeddings = [];
      const sampleMeta = [];
      const statPitch = [];
      const statRms = [];
      const statCentroid = [];
      let dim = 0;
      let engine = activeEngine;

      for (const wavPath of wavCandidates.slice(0, MAX_SAMPLES_PER_SPEAKER)) {
        const ext = extractVoiceEmbedding(wavPath);
        if (!ext.ok) continue;
        dim = ext.dim;
        engine = ext.engine;
        embeddings.push(ext.embedding);
        if (ext.acousticStats?.meanPitchHz > 0) statPitch.push(ext.acousticStats.meanPitchHz);
        if (ext.acousticStats?.activeRms > 0) statRms.push(ext.acousticStats.activeRms);
        if (ext.acousticStats?.spectralCentroidHz > 0) statCentroid.push(ext.acousticStats.spectralCentroidHz);
        sampleMeta.push({
          id: `sample-${sampleMeta.length + 1}`,
          createdAt: new Date().toISOString(),
          durationSec: Math.round(ext.durationSec * 100) / 100,
          source: 'migrated-wav',
          wavPath,
        });
      }

      if (!embeddings.length) continue;
      const nowIso = new Date().toISOString();
      const avg = (arr) => (arr.length ? arr.reduce((a, b) => a + b, 0) / arr.length : 0);
      const vp = {
        enrolled: true,
        engine,
        dim,
        sampleCount: embeddings.length,
        embeddings,
        centroid: computeCentroid(embeddings),
        acousticStats: {
          meanPitchHz: Math.round(avg(statPitch) * 10) / 10,
          meanRms: Math.round(avg(statRms) * 1e5) / 1e5,
          spectralCentroidHz: Math.round(avg(statCentroid)),
        },
        samples: sampleMeta,
        threshold: null,
        createdAt: existingVp.createdAt || nowIso,
        updatedAt: nowIso,
      };
      if (this._writePersonVoiceProfile(uid, vp)) {
        hydratedUsers.push(uid);
      }
    }

    if (hydratedUsers.length > 0) {
      this._cache = null;
    }
    return { hydrated: hydratedUsers.length, users: hydratedUsers };
  }

  /**
   * Load unified speaker records by merging RobOS User `voiceProfile` objects (`people/*.json`)
   * with `voice-speakers.json` (and migrating any linked `voice-speakers.json` records onto their RobOS User).
   */
  _loadStore() {
    if (this._autoHydrateLegacy) {
      this.hydrateLegacyVoiceSamples();
    }

    const activeStoreFile = this.storeFile;
    let mtime = 0;
    try { mtime = fs.statSync(activeStoreFile).mtimeMs; } catch {}
    const peopleSig = this._computePeopleDirSig();

    if (
      this._cache &&
      this._cachePath === activeStoreFile &&
      mtime === this._lastMtimeMs &&
      peopleSig === this._lastPeopleSig
    ) {
      return this._cache;
    }

    let fileStore = { schema: 1, speakers: [], updatedAt: new Date().toISOString() };
    const storeFileExists = fs.existsSync(activeStoreFile);
    if (storeFileExists) {
      try {
        const parsed = JSON.parse(fs.readFileSync(activeStoreFile, 'utf8'));
        if (parsed && Array.isArray(parsed.speakers)) {
          fileStore = parsed;
        }
      } catch {}
    }

    const byKey = new Map();
    for (const s of fileStore.speakers) {
      if (s && s.speakerId) byKey.set(s.speakerId, { ...s });
    }

    // Merge voiceProfiles directly from RobOS User objects (`~/.config/robos/people/*.json`)
    if (this._canSyncPeopleDir() && fs.existsSync(this.peopleDir)) {
      try {
        const pFiles = fs.readdirSync(this.peopleDir).filter((f) => f.endsWith('.json') && f !== 'config.json');
        for (const pf of pFiles) {
          const raw = this._readPersonRaw(pf.replace(/\.json$/, ''));
          if (!raw) continue;
          const uid = String(raw.uid || pf.replace(/\.json$/, ''));
          const fullName = String(raw.displayName || raw.name || uid).trim();
          const shortName = cleanPersonDisplayShortName(raw);
          const vp = peopleStore.normalizeVoiceProfile(raw.voiceProfile);

          if (vp.enrolled && vp.centroid.length > 0) {
            byKey.set(uid, {
              speakerId: uid,
              name: fullName,
              shortName,
              robosUserUid: uid,
              authorizedForCommands: vp.authorizedForCommands !== false,
              engine: vp.engine,
              dim: vp.dim,
              embeddings: vp.embeddings,
              centroid: vp.centroid,
              acousticStats: vp.acousticStats,
              samples: vp.samples,
              threshold: vp.threshold,
              createdAt: vp.createdAt || fileStore.updatedAt,
              updatedAt: vp.updatedAt || fileStore.updatedAt,
            });
          } else if (byKey.has(uid)) {
            // Backfill voice-speakers.json entry onto the RobOS User JSON object!
            const fromStore = byKey.get(uid);
            if (Array.isArray(fromStore.embeddings) && fromStore.embeddings.length > 0) {
              this._writePersonVoiceProfile(uid, {
                enrolled: true,
                authorizedForCommands: fromStore.authorizedForCommands !== false,
                engine: fromStore.engine || 'wespeaker-cam++',
                dim: fromStore.dim || fromStore.embeddings[0].length,
                sampleCount: fromStore.embeddings.length,
                embeddings: fromStore.embeddings,
                centroid: fromStore.centroid || computeCentroid(fromStore.embeddings),
                acousticStats: fromStore.acousticStats || {},
                samples: fromStore.samples || [],
                threshold: fromStore.threshold ?? null,
                createdAt: fromStore.createdAt || new Date().toISOString(),
                updatedAt: fromStore.updatedAt || new Date().toISOString(),
              });
            }
          }
        }
      } catch {}
    }

    const mergedStore = {
      schema: 2,
      speakers: Array.from(byKey.values()),
      updatedAt: fileStore.updatedAt || new Date().toISOString(),
    };

    this._cache = mergedStore;
    this._cachePath = activeStoreFile;
    this._lastMtimeMs = mtime;
    this._lastPeopleSig = this._computePeopleDirSig();
    return this._cache;
  }

  _saveStore(storeObj) {
    const activeStoreFile = this.storeFile;
    storeObj.updatedAt = new Date().toISOString();
    fs.mkdirSync(path.dirname(activeStoreFile), { recursive: true });
    const tmp = `${activeStoreFile}.${process.pid}.${Date.now()}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(storeObj, null, 2) + '\n', 'utf8');
    fs.renameSync(tmp, activeStoreFile);
    this._cache = storeObj;
    this._cachePath = activeStoreFile;
    try { this._lastMtimeMs = fs.statSync(activeStoreFile).mtimeMs; } catch {}
    this._lastPeopleSig = this._computePeopleDirSig();
    return storeObj;
  }

  /**
   * Return the active RobOS User UID from `~/.config/robos/settings.json` (`myProfileUid`).
   */
  getActiveUserUid() {
    const settingsFile = path.join(this.configDir, 'settings.json');
    if (fs.existsSync(settingsFile)) {
      try {
        const s = JSON.parse(fs.readFileSync(settingsFile, 'utf8'));
        if (s && s.myProfileUid) return String(s.myProfileUid).trim();
      } catch {}
    }
    const people = this.listRobosPeople();
    const nick = people.find((p) => p.uid === 'nicholas-dipiazza');
    return nick ? nick.uid : (people[0]?.uid || '');
  }

  /**
   * List RobOS Users from `~/.config/robos/people/*.json` including their `voiceProfile` status.
   */
  listRobosPeople() {
    if (this._autoHydrateLegacy) {
      this.hydrateLegacyVoiceSamples();
    }
    const out = [];
    if (!fs.existsSync(this.peopleDir)) return out;
    try {
      const files = fs.readdirSync(this.peopleDir).filter((f) => f.endsWith('.json') && f !== 'config.json');
      for (const f of files) {
        try {
          const p = JSON.parse(fs.readFileSync(path.join(this.peopleDir, f), 'utf8'));
          if (p && (p.uid || p.name || p.displayName)) {
            const uid = String(p.uid || f.replace(/\.json$/, ''));
            const fullName = String(p.displayName || p.name || uid).trim();
            const shortName = cleanPersonDisplayShortName(p);
            const vp = peopleStore.normalizeVoiceProfile(p.voiceProfile);
            out.push({
              uid,
              name: fullName,
              shortName,
              username: String(p.username || '').trim(),
              hasVoiceProfile: vp.enrolled,
              authorizedForCommands: vp.authorizedForCommands !== false,
              voiceProfile: {
                enrolled: vp.enrolled,
                authorizedForCommands: vp.authorizedForCommands !== false,
                engine: vp.engine,
                dim: vp.dim,
                sampleCount: vp.sampleCount,
                updatedAt: vp.updatedAt,
              },
            });
          }
        } catch {}
      }
    } catch {}
    return out.sort((a, b) => a.shortName.localeCompare(b.shortName));
  }

  resolveRobosPerson(nameOrUid) {
    const q = String(nameOrUid || '').trim().toLowerCase().replace(/['".!?]+/g, '');
    if (!q) return null;
    const people = this.listRobosPeople();
    for (const p of people) {
      const firstName = p.name.replace(/"[^"]*"/g, '').trim().split(/\s+/)[0].toLowerCase();
      if (
        p.uid.toLowerCase() === q ||
        (p.username && p.username.toLowerCase() === q) ||
        p.name.toLowerCase() === q ||
        p.shortName.toLowerCase() === q ||
        firstName === q
      ) {
        return p;
      }
    }
    return people.find((p) => p.name.toLowerCase().includes(q) || p.uid.toLowerCase().includes(q)) || null;
  }

  /**
   * Get the full RobOS User object + normalized `voiceProfile` by uid, username, nickname, or display name.
   */
  getUserVoiceProfile(uidOrName) {
    const store = this._loadStore();
    const matched = this.resolveRobosPerson(uidOrName);
    if (matched) {
      const raw = this._readPersonRaw(matched.uid);
      const person = raw ? peopleStore.normalizePerson(raw) : null;
      const storeEntry = store.speakers.find((s) => s.speakerId === matched.uid || s.robosUserUid === matched.uid);
      const vp = person?.voiceProfile?.enrolled
        ? person.voiceProfile
        : (storeEntry ? peopleStore.normalizeVoiceProfile({ ...storeEntry, enrolled: true }) : peopleStore.normalizeVoiceProfile(null));
      return {
        uid: matched.uid,
        name: matched.name,
        shortName: matched.shortName,
        isRobosUser: true,
        enrolled: vp.enrolled,
        voiceProfile: vp,
        user: person,
      };
    }

    const q = String(uidOrName || '').trim().toLowerCase();
    const guest = store.speakers.find(
      (s) => s.speakerId.toLowerCase() === q || s.name.toLowerCase() === q || (s.shortName || '').toLowerCase() === q
    );
    if (!guest) return null;
    const vp = peopleStore.normalizeVoiceProfile({ ...guest, enrolled: true });
    return {
      uid: guest.speakerId,
      name: guest.name,
      shortName: guest.shortName || guest.name,
      isRobosUser: Boolean(guest.robosUserUid),
      enrolled: vp.enrolled,
      voiceProfile: vp,
      user: null,
    };
  }

  /**
   * Get the active RobOS User's (`myProfileUid`) voice profile.
   */
  getActiveUserVoiceProfile() {
    const activeUid = this.getActiveUserUid();
    if (!activeUid) return null;
    return this.getUserVoiceProfile(activeUid);
  }

  extractEmbeddingFromWav(wavBufferOrFloat32, sampleRate = DEFAULT_SAMPLE_RATE, options = {}) {
    return extractVoiceEmbedding(wavBufferOrFloat32, sampleRate, options);
  }

  extractEmbedding(audioInput, sampleRate = DEFAULT_SAMPLE_RATE, options = {}) {
    return extractVoiceEmbedding(audioInput, sampleRate, options);
  }

  listSpeakers() {
    const store = this._loadStore();
    return store.speakers.map((s) => ({
      speakerId: s.speakerId,
      name: s.name,
      shortName: s.shortName || s.name,
      robosUserUid: s.robosUserUid || '',
      authorizedForCommands: s.authorizedForCommands !== false,
      engine: s.engine || 'wespeaker-cam++',
      dim: s.dim || (s.centroid ? s.centroid.length : 0),
      sampleCount: Array.isArray(s.embeddings) ? s.embeddings.length : 0,
      acousticStats: s.acousticStats || null,
      createdAt: s.createdAt,
      updatedAt: s.updatedAt,
    }));
  }

  listUsersWithVoiceProfiles() {
    return this.listSpeakers();
  }

  /**
   * Enroll a speech sample onto a RobOS User's `voiceProfile` (and mirror to `voice-speakers.json`).
   * Argument order alias `enrollUserVoice(uidOrName, audioInput, options)` for library consumers.
   */
  enrollUserVoice(targetNameOrUid, audioInput, options = {}) {
    return this.enrollWav(audioInput, targetNameOrUid, options);
  }

  enrollWav(wavBuffer, rawName, options = {}) {
    const cleanRaw = String(rawName || '').trim().replace(/^[,.!?;:\s]+|[,.!?;:\s]+$/g, '');
    if (!cleanRaw) {
      return { ok: false, error: 'Please specify a name to enroll (for example, "Commander, remember my voice as Nick").' };
    }

    const ext = extractVoiceEmbedding(wavBuffer, options.sampleRate || DEFAULT_SAMPLE_RATE, options);
    if (!ext.ok) return ext;

    const matchedPerson = this.resolveRobosPerson(cleanRaw);
    const speakerId = matchedPerson ? matchedPerson.uid : slugifySpeakerId(cleanRaw);
    const fullName = matchedPerson ? matchedPerson.name : cleanRaw.replace(/\b\w/g, (c) => c.toUpperCase());
    const shortName = matchedPerson ? matchedPerson.shortName : fullName.split(/\s+/)[0];
    const robosUserUid = matchedPerson ? matchedPerson.uid : '';

    const store = this._loadStore();
    const nowIso = new Date().toISOString();
    let record = store.speakers.find(
      (s) => s.speakerId === speakerId || s.shortName?.toLowerCase() === shortName.toLowerCase(),
    );
    let isNew = false;

    const sampleEntry = {
      id: `sample-${Date.now().toString(36)}`,
      createdAt: nowIso,
      durationSec: Math.round(ext.durationSec * 100) / 100,
      source: String(options.source || 'robos-voice'),
      ...(options.phrase ? { phrase: String(options.phrase) } : {}),
      ...(typeof wavBuffer === 'string' ? { wavPath: wavBuffer } : {}),
    };

    if (!record || record.dim !== ext.dim) {
      isNew = !record;
      if (record) {
        store.speakers = store.speakers.filter((s) => s !== record);
      }
      record = {
        speakerId,
        name: fullName,
        shortName,
        robosUserUid,
        authorizedForCommands: options.authorizedForCommands !== undefined
          ? Boolean(options.authorizedForCommands)
          : (record ? record.authorizedForCommands !== false : true),
        engine: ext.engine,
        dim: ext.dim,
        embeddings: [ext.embedding],
        centroid: ext.embedding,
        acousticStats: {
          meanPitchHz: ext.acousticStats?.meanPitchHz || 0,
          meanRms: ext.acousticStats?.activeRms || ext.acousticStats?.rms || 0,
          spectralCentroidHz: ext.acousticStats?.spectralCentroidHz || 0,
        },
        samples: [sampleEntry],
        createdAt: nowIso,
        updatedAt: nowIso,
      };
      store.speakers.push(record);
    } else {
      record.name = fullName;
      record.shortName = shortName;
      if (robosUserUid) record.robosUserUid = robosUserUid;
      record.engine = ext.engine;
      record.embeddings = [...(record.embeddings || []), ext.embedding].slice(-MAX_SAMPLES_PER_SPEAKER);
      record.centroid = computeCentroid(record.embeddings);
      const prevStats = record.acousticStats || {};
      const newPitch = ext.acousticStats?.meanPitchHz || 0;
      const newRms = ext.acousticStats?.activeRms || ext.acousticStats?.rms || 0;
      const newCent = ext.acousticStats?.spectralCentroidHz || 0;
      record.acousticStats = {
        meanPitchHz: prevStats.meanPitchHz && newPitch
          ? Math.round((0.65 * prevStats.meanPitchHz + 0.35 * newPitch) * 10) / 10
          : (newPitch || prevStats.meanPitchHz || 0),
        meanRms: prevStats.meanRms && newRms
          ? Math.round((0.65 * prevStats.meanRms + 0.35 * newRms) * 1e5) / 1e5
          : (newRms || prevStats.meanRms || 0),
        spectralCentroidHz: prevStats.spectralCentroidHz && newCent
          ? Math.round(0.65 * prevStats.spectralCentroidHz + 0.35 * newCent)
          : (newCent || prevStats.spectralCentroidHz || 0),
      };
      record.samples = [...(record.samples || []), sampleEntry].slice(-MAX_SAMPLES_PER_SPEAKER);
      record.updatedAt = nowIso;
    }

    // Persist directly onto the RobOS User JSON (`~/.config/robos/people/<uid>.json`)!
    if (robosUserUid && this._canSyncPeopleDir()) {
      this._writePersonVoiceProfile(robosUserUid, {
        enrolled: true,
        authorizedForCommands: record.authorizedForCommands !== false,
        engine: record.engine,
        dim: record.dim,
        sampleCount: record.embeddings.length,
        embeddings: record.embeddings,
        centroid: record.centroid,
        acousticStats: record.acousticStats,
        samples: record.samples,
        threshold: record.threshold ?? null,
        createdAt: record.createdAt,
        updatedAt: record.updatedAt,
      });
    }

    this._saveStore(store);
    return {
      ok: true,
      isNew,
      speakerId: record.speakerId,
      speakerName: record.shortName,
      fullName: record.name,
      robosUserUid: record.robosUserUid,
      sampleCount: record.embeddings.length,
      engine: record.engine,
      acousticStats: record.acousticStats,
    };
  }

  _scoreSpeakerRecord(embedding, spk) {
    const samples = Array.isArray(spk.embeddings) && spk.embeddings.length ? spk.embeddings : [spk.centroid];
    let maxSampleCos = -1;
    for (const sVec of samples) {
      const c = cosineSimilarity(embedding, sVec);
      if (c > maxSampleCos) maxSampleCos = c;
    }
    const centroidCos = spk.centroid ? cosineSimilarity(embedding, spk.centroid) : maxSampleCos;
    return 0.6 * maxSampleCos + 0.4 * centroidCos;
  }

  identifySpeaker(audioInput, options = {}) {
    return this.identifyWav(audioInput, options);
  }

  identifyWav(wavBuffer, options = {}) {
    const store = this._loadStore();
    if (!store.speakers.length) {
      return {
        ok: true,
        identified: false,
        enrolledCount: 0,
        speakerId: '',
        speakerName: '',
        fullName: '',
        robosUserUid: '',
        similarity: 0,
        confidencePct: 0,
        candidates: [],
      };
    }

    const ext = options._preExtracted || extractVoiceEmbedding(wavBuffer, options.sampleRate || DEFAULT_SAMPLE_RATE, options);
    if (!ext.ok) {
      return {
        ok: true,
        identified: false,
        enrolledCount: store.speakers.length,
        speakerId: '',
        speakerName: '',
        fullName: '',
        robosUserUid: '',
        similarity: 0,
        confidencePct: 0,
        reason: ext.error,
        candidates: [],
      };
    }

    const threshold = options.threshold !== undefined
      ? Number(options.threshold)
      : (ext.engine === 'wespeaker-cam++' ? CAMPP_DEFAULT_THRESHOLD : FALLBACK_DEFAULT_THRESHOLD);

    const candidates = [];
    for (const spk of store.speakers) {
      if (spk.dim !== ext.dim) continue;
      const score = this._scoreSpeakerRecord(ext.embedding, spk);
      candidates.push({
        speakerId: spk.speakerId,
        speakerName: spk.shortName || spk.name,
        fullName: spk.name,
        robosUserUid: spk.robosUserUid || '',
        similarity: Math.round(score * 1000) / 1000,
        confidencePct: this._scoreToConfidencePct(score, ext.engine),
      });
    }

    candidates.sort((a, b) => b.similarity - a.similarity);
    const best = candidates[0] || null;
    if (!best || best.similarity < threshold) {
      return {
        ok: true,
        identified: false,
        enrolledCount: store.speakers.length,
        speakerId: '',
        speakerName: '',
        fullName: '',
        robosUserUid: '',
        similarity: best ? best.similarity : 0,
        confidencePct: best ? best.confidencePct : 0,
        closestSpeakerName: best ? best.speakerName : '',
        engine: ext.engine,
        acousticStats: ext.acousticStats,
        candidates,
      };
    }

    return {
      ok: true,
      identified: true,
      enrolledCount: store.speakers.length,
      speakerId: best.speakerId,
      speakerName: best.speakerName,
      fullName: best.fullName,
      robosUserUid: best.robosUserUid,
      similarity: best.similarity,
      confidencePct: best.confidencePct,
      engine: ext.engine,
      acousticStats: ext.acousticStats,
      candidates,
    };
  }

  /**
   * Biometrically verify whether `audioInput` was spoken by `targetUserOrUid`.
   * Combines absolute similarity threshold AND cohort impostor margin against other enrolled speakers.
   */
  verifySpeaker(audioInput, targetUserOrUid, options = {}) {
    const targetQuery = targetUserOrUid || this.getActiveUserUid();
    const targetProfile = this.getUserVoiceProfile(targetQuery);
    if (!targetProfile || !targetProfile.enrolled) {
      return {
        ok: true,
        verified: false,
        enrolled: false,
        reason: 'target-not-enrolled',
        targetUid: targetProfile?.uid || String(targetQuery || ''),
        targetName: targetProfile?.shortName || String(targetQuery || ''),
        similarity: 0,
        confidencePct: 0,
      };
    }

    const ext = options._preExtracted || extractVoiceEmbedding(audioInput, options.sampleRate || DEFAULT_SAMPLE_RATE, options);
    if (!ext.ok) {
      return {
        ok: true,
        verified: false,
        enrolled: true,
        reason: 'too-short-or-silent',
        error: ext.error,
        targetUid: targetProfile.uid,
        targetName: targetProfile.shortName,
        similarity: 0,
        confidencePct: 0,
      };
    }

    const vp = targetProfile.voiceProfile;
    if (vp.dim !== ext.dim) {
      return {
        ok: true,
        verified: false,
        enrolled: false,
        reason: 'engine-dim-mismatch',
        targetUid: targetProfile.uid,
        targetName: targetProfile.shortName,
        similarity: 0,
        confidencePct: 0,
      };
    }

    const defaultThreshold = ext.engine === 'wespeaker-cam++' ? CAMPP_DEFAULT_THRESHOLD : FALLBACK_DEFAULT_THRESHOLD;
    const threshold = options.threshold !== undefined
      ? Number(options.threshold)
      : (vp.threshold !== null && vp.threshold !== undefined ? Number(vp.threshold) : defaultThreshold);
    const impostorMargin = options.impostorMargin !== undefined ? Number(options.impostorMargin) : 0.04;

    const idRes = this.identifyWav(null, { ...options, threshold: -1, _preExtracted: ext });
    const targetCand = idRes.candidates.find(
      (c) => c.speakerId === targetProfile.uid || c.robosUserUid === targetProfile.uid
    );
    const targetSim = targetCand
      ? targetCand.similarity
      : Math.round(this._scoreSpeakerRecord(ext.embedding, vp) * 1000) / 1000;
    const confidencePct = this._scoreToConfidencePct(targetSim, ext.engine);

    const bestOther = idRes.candidates.find(
      (c) => c.speakerId !== targetProfile.uid && c.robosUserUid !== targetProfile.uid
    ) || null;

    if (bestOther && bestOther.similarity > targetSim + impostorMargin && bestOther.similarity >= threshold * 0.85) {
      return {
        ok: true,
        verified: false,
        enrolled: true,
        reason: 'impostor-speaker',
        targetUid: targetProfile.uid,
        targetName: targetProfile.shortName,
        similarity: targetSim,
        confidencePct,
        threshold,
        detectedOtherSpeaker: bestOther.speakerName,
        detectedOtherSimilarity: bestOther.similarity,
        engine: ext.engine,
        acousticStats: ext.acousticStats,
      };
    }

    const verified = targetSim >= threshold;
    return {
      ok: true,
      verified,
      enrolled: true,
      reason: verified ? 'verified' : 'below-threshold',
      targetUid: targetProfile.uid,
      targetName: targetProfile.shortName,
      fullName: targetProfile.name,
      similarity: targetSim,
      confidencePct,
      threshold,
      detectedOtherSpeaker: bestOther ? bestOther.speakerName : '',
      detectedOtherSimilarity: bestOther ? bestOther.similarity : 0,
      engine: ext.engine,
      acousticStats: ext.acousticStats,
    };
  }

  _scoreToConfidencePct(score, engine) {
    if (engine === 'wespeaker-cam++') {
      if (score <= 0) return 0;
      const pct = Math.round(25 + ((score - 0.25) / 0.60) * 74);
      return Math.max(1, Math.min(99, pct));
    }
    return Math.max(0, Math.min(99, Math.round(score * 100)));
  }

  clearUserVoiceProfile(uidOrName) {
    return this.removeSpeaker(uidOrName);
  }

  removeSpeaker(nameOrId) {
    const q = String(nameOrId || '').trim().toLowerCase().replace(/['"’]s?\b/g, '').trim();
    if (!q) return { ok: false, removed: false, error: 'Speaker name required' };
    const store = this._loadStore();
    const idx = store.speakers.findIndex(
      (s) =>
        s.speakerId.toLowerCase() === q ||
        (s.robosUserUid || '').toLowerCase() === q ||
        s.name.toLowerCase() === q ||
        (s.shortName || '').toLowerCase() === q ||
        s.name.toLowerCase().includes(q),
    );
    if (idx === -1) {
      // Also check if a RobOS User file had a voiceProfile directly
      const matched = this._canSyncPeopleDir() ? this.resolveRobosPerson(q) : null;
      if (matched && matched.hasVoiceProfile) {
        this._writePersonVoiceProfile(matched.uid, null);
        this._cache = null;
        return { ok: true, removed: true, speaker: { speakerId: matched.uid, name: matched.name, shortName: matched.shortName } };
      }
      return { ok: false, removed: false, error: `No enrolled voiceprint found for "${nameOrId}".` };
    }
    const [removed] = store.speakers.splice(idx, 1);
    const targetUid = removed.robosUserUid || removed.speakerId;
    if (targetUid && this._canSyncPeopleDir()) {
      this._writePersonVoiceProfile(targetUid, null);
    }
    this._saveStore(store);
    return { ok: true, removed: true, speaker: removed };
  }

  createSpeakerIsolator(options = {}) {
    return new TargetSpeakerIsolator({
      ...options,
      voiceProfiles: this,
    });
  }

  /**
   * Grant or revoke voice-command execution authorization for a RobOS User / enrolled speaker.
   */
  setSpeakerCommandAuthorization(nameOrUid, authorized) {
    const isAuth = Boolean(authorized);
    const store = this._loadStore();
    const q = String(nameOrUid || '').trim().toLowerCase();
    if (!q) return { ok: false, error: 'User or speaker identifier required.' };

    const matched = this.resolveRobosPerson(q);
    const targetUid = matched ? matched.uid : '';
    let updatedSpeaker = null;

    for (const spk of store.speakers) {
      if (
        spk.speakerId.toLowerCase() === q ||
        (spk.robosUserUid || '').toLowerCase() === q ||
        (targetUid && (spk.speakerId === targetUid || spk.robosUserUid === targetUid)) ||
        spk.name.toLowerCase() === q ||
        (spk.shortName || '').toLowerCase() === q
      ) {
        spk.authorizedForCommands = isAuth;
        spk.updatedAt = new Date().toISOString();
        updatedSpeaker = spk;
      }
    }

    if (targetUid && this._canSyncPeopleDir()) {
      const raw = this._readPersonRaw(targetUid);
      if (raw) {
        const vp = peopleStore.normalizeVoiceProfile(raw.voiceProfile);
        this._writePersonVoiceProfile(targetUid, {
          ...vp,
          authorizedForCommands: isAuth,
          updatedAt: new Date().toISOString(),
        });
      }
    }

    if (updatedSpeaker) {
      this._saveStore(store);
    } else {
      this._cache = null;
    }

    return {
      ok: true,
      uid: targetUid || updatedSpeaker?.speakerId || q,
      authorizedForCommands: isAuth,
    };
  }

  /**
   * Gate voice-command execution to authorized RobOS Users by default (`requireAuthorizedSpeaker: true`),
   * with full support for override (`requireAuthorizedSpeaker: false` / `allowUnauthorizedCommands: true`).
   */
  authorizeCommandExecution(options = {}) {
    const requireAuth = options.allowUnauthorizedCommands === true
      ? false
      : (options.requireAuthorizedSpeaker !== false);
    const query = String(options.query || '').trim();
    const parsedCmd = this.parseVoiceCommand(query);
    const audioInput = options.wavBuffer || options.samples || null;
    const hasAudio = Boolean(
      (Buffer.isBuffer(audioInput) && audioInput.length > 44) ||
      (audioInput instanceof Float32Array && audioInput.length > 640) ||
      (typeof audioInput === 'string' && audioInput.trim())
    );

    const speakerMatch = options.preIdentified || (
      hasAudio ? this.identifyWav(audioInput, { sampleRate: options.sampleRate || DEFAULT_SAMPLE_RATE }) : null
    );

    if (!requireAuth) {
      return {
        allowed: true,
        overridden: true,
        unauthorizedSpeaker: false,
        reason: 'override-allow-all',
        speakerMatch,
        speakerId: speakerMatch?.identified ? speakerMatch.speakerId : '',
        speakerName: speakerMatch?.identified ? speakerMatch.speakerName : '',
        confidencePct: speakerMatch?.confidencePct || 0,
        message: '',
      };
    }

    // Read-only "who is talking?" probe is safe to answer without executing state-changing actions
    if (parsedCmd && parsedCmd.type === 'identify') {
      return {
        allowed: true,
        overridden: false,
        unauthorizedSpeaker: false,
        isIdentityProbeOnly: true,
        reason: 'identity-probe',
        speakerMatch,
        speakerId: speakerMatch?.identified ? speakerMatch.speakerId : '',
        speakerName: speakerMatch?.identified ? speakerMatch.speakerName : '',
        confidencePct: speakerMatch?.confidencePct || 0,
        message: '',
      };
    }

    const speakers = this.listSpeakers();
    const enrolledCount = speakers.length;

    // Bootstrap path when 0 voiceprints exist yet on a fresh setup:
    // Allow first-time voice enrollment ("Commander, remember my voice as <Name>") or local typed text
    if (enrolledCount === 0) {
      if (parsedCmd && parsedCmd.type === 'enroll') {
        return {
          allowed: true,
          overridden: false,
          unauthorizedSpeaker: false,
          reason: 'bootstrap-first-enrollment',
          speakerMatch,
          speakerId: '',
          speakerName: '',
          confidencePct: 0,
          message: '',
        };
      }
      if (!hasAudio && !options.preIdentified) {
        return {
          allowed: true,
          overridden: false,
          unauthorizedSpeaker: false,
          reason: 'local-text-input',
          speakerMatch: null,
          speakerId: '',
          speakerName: '',
          confidencePct: 0,
          message: '',
        };
      }
      return {
        allowed: false,
        overridden: false,
        unauthorizedSpeaker: true,
        reason: 'no-authorized-voices-enrolled',
        speakerMatch,
        speakerId: '',
        speakerName: '',
        confidencePct: 0,
        message: 'Command blocked — no authorized RobOS User voice profile is enrolled yet. Enroll your voice in RobOS Voice Settings (or say "Commander, remember my voice as [Your Name]"), or override Authorized Users Only.',
      };
    }

    // Local keyboard/CLI text query with no microphone audio
    if (!hasAudio && !options.preIdentified) {
      return {
        allowed: true,
        overridden: false,
        unauthorizedSpeaker: false,
        reason: 'local-text-input',
        speakerMatch: null,
        speakerId: '',
        speakerName: '',
        confidencePct: 0,
        message: '',
      };
    }

    if (!speakerMatch || !speakerMatch.identified) {
      return {
        allowed: false,
        overridden: false,
        unauthorizedSpeaker: true,
        reason: 'unrecognized-speaker',
        speakerMatch,
        speakerId: '',
        speakerName: '',
        confidencePct: speakerMatch?.confidencePct || 0,
        closestSpeakerName: speakerMatch?.closestSpeakerName || '',
        message: 'Command ignored — voice does not match an authorized RobOS user. Override Authorized Users Only in RobOS Voice to allow all voices.',
      };
    }

    const spkRecord = speakers.find(
      (s) => s.speakerId === speakerMatch.speakerId || (s.robosUserUid && s.robosUserUid === speakerMatch.robosUserUid)
    );
    const spkFlagAllowed = spkRecord ? spkRecord.authorizedForCommands !== false : true;
    const explicitList = Array.isArray(options.authorizedSpeakerUids)
      ? options.authorizedSpeakerUids.map((u) => String(u || '').trim()).filter(Boolean)
      : [];
    const whitelistAllowed = explicitList.length === 0 || explicitList.some(
      (uid) => uid === speakerMatch.speakerId || uid === speakerMatch.robosUserUid
    );

    if (!spkFlagAllowed || !whitelistAllowed) {
      return {
        allowed: false,
        overridden: false,
        unauthorizedSpeaker: true,
        reason: 'unauthorized-user',
        speakerMatch,
        speakerId: speakerMatch.speakerId || '',
        speakerName: speakerMatch.speakerName || '',
        confidencePct: speakerMatch.confidencePct || 0,
        message: `Command blocked — ${speakerMatch.speakerName || 'this user'} is not authorized to execute voice commands.`,
      };
    }

    return {
      allowed: true,
      overridden: false,
      unauthorizedSpeaker: false,
      reason: 'authorized-speaker',
      speakerMatch,
      speakerId: speakerMatch.speakerId || '',
      speakerName: speakerMatch.speakerName || '',
      confidencePct: speakerMatch.confidencePct || 0,
      message: '',
    };
  }

  /**
   * Detect if a spoken `"Commander, _____"` query is a Speaker ID / Voiceprint command.
   */
  parseVoiceCommand(rawQuery) {
    const q = String(rawQuery || '').trim().replace(/^[,\s]+|[.!?,\s]+$/g, '');
    if (!q) return null;

    const enrollMatch = q.match(
      /^(?:remember|enroll|register|save|learn)\s+my\s+voice(?:\s*print)?\s+as\s+(.+)$/i
    ) || q.match(
      /^my\s+name\s+is\s+([a-z][a-z\s'-]{0,30}?)\s+and\s+(?:remember|enroll|save)\s+my\s+voice$/i
    ) || q.match(
      /^this\s+is\s+([a-z][a-z\s'-]{0,30}?)\s*,?\s+(?:remember|enroll|save)\s+my\s+voice$/i
    );
    if (enrollMatch) {
      const targetName = enrollMatch[1].trim().replace(/\s+(?:please|now|thanks|thank you)$/i, '').trim();
      if (targetName) return { type: 'enroll', targetName };
    }

    if (/^(?:who\s+is\s+(?:talking|speaking)|whose\s+voice\s+is\s+this|recognize\s+my\s+voice|identify\s+my\s+voice|do\s+you\s+(?:know|recognize)\s+(?:my\s+voice|who\s+is\s+(?:talking|speaking))|who\s+am\s+i(?:\s+by\s+voice)?)$/i.test(q)) {
      return { type: 'identify', isBareWhoAmI: /^who\s+am\s+i$/i.test(q) };
    }

    if (/^(?:whose\s+voices?\s+do\s+you\s+know|(?:list|show|what\s+are)\s+(?:all\s+)?(?:the\s+)?(?:enrolled\s+|known\s+)?(?:voices?|voice\s*prints?|speakers?)|who\s+can\s+you\s+recognize(?:\s+by\s+voice)?)$/i.test(q)) {
      return { type: 'list' };
    }

    const forgetMatch = q.match(/^(?:forget|remove|delete|erase|clear)\s+(?:the\s+)?(?:voice(?:\s*print)?\s+(?:for|of)\s+(.+)|(.+?)(?:'s|s')\s+voice(?:\s*print)?)$/i);
    if (forgetMatch) {
      const targetName = (forgetMatch[1] || forgetMatch[2] || '').trim();
      if (targetName) return { type: 'forget', targetName };
    }

    return null;
  }

  executeVoiceCommand(rawQuery, context = {}) {
    const parsed = this.parseVoiceCommand(rawQuery);
    if (!parsed) return null;

    if (parsed.type === 'list') {
      const list = this.listSpeakers();
      if (!list.length) {
        const msg = 'No voices are enrolled yet, Commander. Say "Commander, remember my voice as" followed by your name to enroll.';
        return { ok: true, skill: 'speaker-id:list', actionDone: msg, response: msg, data: { speakers: [] } };
      }
      const desc = list.map((s) => `${s.shortName} (${s.sampleCount} sample${s.sampleCount === 1 ? '' : 's'})`);
      const joined = desc.length === 1 ? desc[0] : `${desc.slice(0, -1).join(', ')} and ${desc[desc.length - 1]}`;
      const msg = `I know ${list.length} voice${list.length === 1 ? '' : 's'}: ${joined}.`;
      return { ok: true, skill: 'speaker-id:list', actionDone: msg, response: msg, data: { speakers: list } };
    }

    if (parsed.type === 'forget') {
      const rem = this.removeSpeaker(parsed.targetName);
      const msg = rem.removed
        ? `Forgot the voiceprint for ${rem.speaker.shortName || rem.speaker.name}.`
        : rem.error;
      return { ok: rem.ok, skill: 'speaker-id:forget', actionDone: msg, response: msg, data: rem };
    }

    if (parsed.type === 'enroll') {
      const wavBuf = context.utteranceWavBuffer;
      if (!wavBuf || !Buffer.isBuffer(wavBuf) || wavBuf.length <= 44) {
        const msg = `Speak aloud from your microphone or phone and say "Commander, remember my voice as ${parsed.targetName}" so I can capture your voiceprint.`;
        return { ok: false, skill: 'speaker-id:enroll', actionDone: msg, response: msg };
      }
      const enrolled = this.enrollWav(wavBuf, parsed.targetName);
      if (!enrolled.ok) {
        return { ok: false, skill: 'speaker-id:enroll', actionDone: enrolled.error, response: enrolled.error };
      }
      const linkedNote = enrolled.robosUserUid && enrolled.fullName !== enrolled.speakerName
        ? ` (${enrolled.fullName})`
        : '';
      const msg = enrolled.sampleCount === 1
        ? `Got it, ${enrolled.speakerName}${linkedNote}! I enrolled your voiceprint and will recognize when you are talking.`
        : `Saved voice sample ${enrolled.sampleCount} for ${enrolled.speakerName}${linkedNote} — voice recognition is even sharper now.`;
      return {
        ok: true,
        skill: 'speaker-id:enroll',
        actionDone: `Enrolled voiceprint for ${enrolled.speakerName} (sample #${enrolled.sampleCount})`,
        response: msg,
        data: enrolled,
      };
    }

    if (parsed.type === 'identify') {
      const wavBuf = context.utteranceWavBuffer;
      if ((!wavBuf || wavBuf.length <= 44) && !context.preIdentified && parsed.isBareWhoAmI) {
        return null;
      }
      const idRes = context.preIdentified || (wavBuf && wavBuf.length > 44 ? this.identifyWav(wavBuf) : null);
      if (!idRes || idRes.enrolledCount === 0) {
        const msg = 'I do not have any voiceprints enrolled yet. Say "Commander, remember my voice as" followed by your name to teach me your voice.';
        return { ok: true, skill: 'speaker-id:identify', actionDone: msg, response: msg, data: idRes };
      }
      if (idRes.identified) {
        const fullNote = idRes.fullName && idRes.fullName !== idRes.speakerName ? ` (${idRes.fullName})` : '';
        const msg = `You are ${idRes.speakerName}${fullNote} — ${idRes.confidencePct}% voice match.`;
        return { ok: true, skill: 'speaker-id:identify', actionDone: msg, response: msg, data: idRes };
      }
      const closestNote = idRes.closestSpeakerName ? ` (closest was ${idRes.closestSpeakerName} at ${idRes.confidencePct}%)` : '';
      const msg = `I don't recognize this voice yet${closestNote}. Say "Commander, remember my voice as" followed by your name to enroll.`;
      return { ok: true, skill: 'speaker-id:identify', actionDone: msg, response: msg, data: idRes };
    }

    return null;
  }
}

// ── Crowded-Room Main Speaker Isolation Engine ───────────────────────────────

/**
 * Isolates the main speaker (direct voice line to microphone + RobOS User neural voiceprint)
 * and ignores background / off-axis / other speakers in a room full of people.
 */
class TargetSpeakerIsolator {
  constructor(options = {}) {
    this.voiceProfiles = options.voiceProfiles || new VoiceProfileManager(options);
    this.enabled = options.enabled !== false;
    this.targetUserUid = String(options.targetUserUid || '').trim();
    this.sensitivity = ISOLATION_PRESETS[options.sensitivity] ? options.sensitivity : 'balanced';
    this.autoLockSessionSpeaker = options.autoLockSessionSpeaker !== false;

    // Rolling direct-line foreground RMS envelope (calibrated from confirmed target speech)
    this.foregroundRefRms = 0;
    // Ephemeral session voiceprint when target user has not enrolled a permanent voiceProfile yet
    this.sessionLock = null;

    this.stats = {
      acceptedUtterances: 0,
      trimmedMixedUtterances: 0,
      ignoredUtterances: 0,
      ignoredByProximity: 0,
      ignoredByVoiceprint: 0,
      lastIgnoredReason: '',
      lastIgnoredSpeaker: '',
      lastAcceptedSpeaker: '',
      lastConfidencePct: 0,
    };
  }

  getPreset() {
    return ISOLATION_PRESETS[this.sensitivity] || ISOLATION_PRESETS.balanced;
  }

  configure(opts = {}) {
    if (opts.enabled !== undefined) this.enabled = Boolean(opts.enabled);
    if (opts.targetUserUid !== undefined) {
      const nextUid = String(opts.targetUserUid || '').trim();
      if (nextUid !== this.targetUserUid) {
        this.targetUserUid = nextUid;
        this.foregroundRefRms = 0;
        this.sessionLock = null;
      }
    }
    if (opts.sensitivity && ISOLATION_PRESETS[opts.sensitivity]) {
      this.sensitivity = opts.sensitivity;
    }
    if (opts.autoLockSessionSpeaker !== undefined) {
      this.autoLockSessionSpeaker = Boolean(opts.autoLockSessionSpeaker);
    }
    return this.getStatus();
  }

  resetSession() {
    this.foregroundRefRms = 0;
    this.sessionLock = null;
  }

  resolveTargetProfile() {
    const uid = this.targetUserUid || this.voiceProfiles.getActiveUserUid();
    const profile = uid ? this.voiceProfiles.getUserVoiceProfile(uid) : null;
    if (profile && profile.enrolled) {
      return {
        mode: 'enrolled-user',
        uid: profile.uid,
        name: profile.name,
        shortName: profile.shortName,
        voiceProfile: profile.voiceProfile,
      };
    }
    if (this.sessionLock) {
      return {
        mode: 'session-lock',
        uid: profile?.uid || 'session-main-speaker',
        name: profile?.name || 'Main Speaker (Auto-Locked)',
        shortName: profile?.shortName || 'Main Speaker',
        voiceProfile: this.sessionLock,
      };
    }
    return {
      mode: 'direct-line-pending-lock',
      uid: profile?.uid || uid || '',
      name: profile?.name || 'Main Speaker',
      shortName: profile?.shortName || 'Main Speaker',
      voiceProfile: null,
    };
  }

  getStatus() {
    const target = this.resolveTargetProfile();
    return {
      enabled: this.enabled,
      sensitivity: this.sensitivity,
      preset: this.getPreset(),
      targetUserUid: this.targetUserUid,
      resolvedTargetUid: target.uid,
      resolvedTargetName: target.shortName,
      resolvedTargetFullName: target.name,
      mode: target.mode,
      enrolled: target.mode === 'enrolled-user',
      sampleCount: target.voiceProfile?.sampleCount || 0,
      engine: this.voiceProfiles.getEngineName(),
      foregroundRefRms: Math.round(this.foregroundRefRms * 1e5) / 1e5,
      stats: { ...this.stats },
    };
  }

  /**
   * Stage 1: Real-time 200ms streaming chunk gate.
   * Rejects distant / off-axis background chatter in a crowded room so background talkers
   * neither start foreground utterances nor hold the main speaker's utterance open!
   */
  analyzeStreamingChunk(chunk, vadResult = {}) {
    const rawSpeech = Boolean(vadResult.speech);
    const energy = Number(vadResult.energy) || 0;
    if (!this.enabled || !rawSpeech) {
      // Slowly decay foreground envelope slightly over long quiet stretches so if the user leans back slightly it adapts
      if (this.foregroundRefRms > 0.025 && !rawSpeech) {
        this.foregroundRefRms = Math.max(0.022, this.foregroundRefRms * 0.9985);
      }
      return {
        foregroundSpeech: rawSpeech,
        backgroundChatter: false,
        energy,
        foregroundRefRms: this.foregroundRefRms,
        relativeDb: 0,
      };
    }

    const preset = this.getPreset();
    if (this.foregroundRefRms > 0.012) {
      const relativeDb = 20 * Math.log10((energy + 1e-7) / (this.foregroundRefRms + 1e-7));
      if (relativeDb < preset.directLineDropDb) {
        return {
          foregroundSpeech: false,
          backgroundChatter: true,
          energy,
          foregroundRefRms: this.foregroundRefRms,
          relativeDb: Math.round(relativeDb * 10) / 10,
        };
      }
      return {
        foregroundSpeech: true,
        backgroundChatter: false,
        energy,
        foregroundRefRms: this.foregroundRefRms,
        relativeDb: Math.round(relativeDb * 10) / 10,
      };
    }

    // Before reference envelope is locked: require clear speech well above room noise floor
    const noiseFloor = Number(vadResult.noiseFloor) || 0.002;
    const snrDb = 20 * Math.log10((energy + 1e-7) / (noiseFloor + 1e-7));
    const isClearForeground = snrDb >= 8.5 && energy >= 0.010;
    return {
      foregroundSpeech: isClearForeground,
      backgroundChatter: !isClearForeground,
      energy,
      foregroundRefRms: this.foregroundRefRms,
      relativeDb: Math.round(snrDb * 10) / 10,
    };
  }

  _scoreTargetMatch(ext, targetVp, preset) {
    const baseThreshold = ext.engine === 'wespeaker-cam++'
      ? preset.camppThreshold
      : preset.fallbackThreshold;
    const threshold = targetVp.threshold !== null && targetVp.threshold !== undefined
      ? Number(targetVp.threshold)
      : baseThreshold;

    const targetSim = this.voiceProfiles._scoreSpeakerRecord(ext.embedding, targetVp);
    const idRes = this.voiceProfiles.identifyWav(null, { threshold: -1, _preExtracted: ext });
    const targetUid = this.resolveTargetProfile().uid;
    const bestOther = idRes.candidates.find(
      (c) => c.speakerId !== targetUid && c.robosUserUid !== targetUid
    ) || null;

    if (
      bestOther &&
      bestOther.similarity > targetSim + preset.impostorMargin &&
      bestOther.similarity >= threshold * 0.85
    ) {
      return {
        matched: false,
        reason: 'impostor-speaker',
        similarity: Math.round(targetSim * 1000) / 1000,
        confidencePct: this.voiceProfiles._scoreToConfidencePct(targetSim, ext.engine),
        threshold,
        closestOtherSpeaker: bestOther.speakerName,
        closestOtherSimilarity: bestOther.similarity,
      };
    }

    const matched = targetSim >= threshold;
    return {
      matched,
      reason: matched ? 'verified' : 'other-speaker',
      similarity: Math.round(targetSim * 1000) / 1000,
      confidencePct: this.voiceProfiles._scoreToConfidencePct(targetSim, ext.engine),
      threshold,
      closestOtherSpeaker: bestOther ? bestOther.speakerName : '',
      closestOtherSimilarity: bestOther ? bestOther.similarity : 0,
    };
  }

  /**
   * Stage 2 & 3: Isolate the main speaker from a captured speech buffer or WAV.
   *   - Masks out background/other-speaker sub-windows when multiple people talk back-to-back
   *   - Verifies direct-line acoustic proximity + neural 512-dim CAM++ voiceprint
   *   - Auto-locks onto the main direct-line speaker if no permanent profile is enrolled yet
   */
  isolateUtterance(audioInput, sampleRate = DEFAULT_SAMPLE_RATE, options = {}) {
    const mono16k = normalizeAudioTo16kMono(audioInput, sampleRate);
    if (!mono16k || mono16k.length === 0) {
      return {
        accepted: false,
        reason: 'empty-audio',
        isolatedSamples: new Float32Array(0),
        wasTrimmed: false,
      };
    }

    if (!this.enabled) {
      const idRes = this.voiceProfiles.identifyWav(mono16k, { sampleRate: DEFAULT_SAMPLE_RATE });
      const fallbackUnknown = idRes.enrolledCount > 0 ? 'Unknown Speaker' : '';
      return {
        accepted: true,
        reason: 'isolation-disabled',
        isolatedSamples: mono16k,
        wasTrimmed: false,
        speakerId: idRes.identified ? idRes.speakerId : '',
        speakerName: idRes.identified ? idRes.speakerName : fallbackUnknown,
        fullName: idRes.identified ? (idRes.fullName || idRes.speakerName) : fallbackUnknown,
        closestOtherSpeaker: !idRes.identified ? (idRes.closestSpeakerName || '') : '',
        confidencePct: idRes.confidencePct || 0,
      };
    }

    const preset = this.getPreset();
    const target = this.resolveTargetProfile();
    const overallStats = computeAcousticStats(mono16k, DEFAULT_SAMPLE_RATE);

    // Check overall direct-line proximity against calibrated foreground main speaker
    const refRms = Math.max(this.foregroundRefRms, 0);
    const overallRelDb = refRms > 0.012
      ? 20 * Math.log10((overallStats.activeRms + 1e-7) / (refRms + 1e-7))
      : 0;

    if (refRms > 0.012 && overallRelDb < preset.directLineDropDb - 1.5) {
      this.stats.ignoredUtterances++;
      this.stats.ignoredByProximity++;
      this.stats.lastIgnoredReason = 'distant-background-voice';
      return {
        accepted: false,
        reason: 'distant-background-voice',
        relativeDb: Math.round(overallRelDb * 10) / 10,
        directLineClarity: overallStats.directLineClarity,
        isolatedSamples: new Float32Array(0),
        wasTrimmed: false,
        speakerId: '',
        speakerName: '',
        confidencePct: 0,
      };
    }

    let workingSamples = mono16k;
    let wasTrimmed = false;

    // Sub-window diarization & background speaker masking for multi-part buffers (>= 1.4s)
    const winLen = Math.floor(DEFAULT_SAMPLE_RATE * 0.90); // 0.9s window
    const hopLen = Math.floor(DEFAULT_SAMPLE_RATE * 0.45); // 0.45s hop
    if (mono16k.length >= Math.floor(DEFAULT_SAMPLE_RATE * 1.40)) {
      const windows = [];
      let peakWinRms = refRms > 0.012 ? refRms : 0;
      for (let start = 0; start < mono16k.length; start += hopLen) {
        const end = Math.min(mono16k.length, start + winLen);
        if (end - start < Math.floor(DEFAULT_SAMPLE_RATE * 0.40) && windows.length > 0) {
          windows[windows.length - 1].end = end;
          break;
        }
        const sub = mono16k.subarray(start, end);
        const st = computeAcousticStats(sub, DEFAULT_SAMPLE_RATE);
        if (st.activeRms > peakWinRms) peakWinRms = st.activeRms;
        windows.push({ start, end, sub, stats: st, voiced: st.activeRms >= 0.0035, keep: false });
        if (end === mono16k.length) break;
      }

      let keptVoiced = 0;
      let rejectedVoiced = 0;
      let unvoicedCount = 0;
      for (const w of windows) {
        if (!w.voiced) {
          unvoicedCount++;
          continue;
        }
        const relDb = peakWinRms > 0.010
          ? 20 * Math.log10((w.stats.activeRms + 1e-7) / (peakWinRms + 1e-7))
          : 0;
        if (relDb < preset.directLineDropDb) {
          w.keep = false;
          rejectedVoiced++;
          continue;
        }

        if (target.voiceProfile && target.voiceProfile.enrolled) {
          const wExt = extractVoiceEmbedding(w.sub, DEFAULT_SAMPLE_RATE, { minDurationSec: 0.30 });
          if (wExt.ok && wExt.dim === target.voiceProfile.dim) {
            // Relax threshold slightly (-0.05) on short 0.9s sub-windows due to phonetic variance
            const relaxedVp = {
              ...target.voiceProfile,
              threshold: (wExt.engine === 'wespeaker-cam++' ? preset.camppThreshold : preset.fallbackThreshold) - 0.05,
            };
            const m = this._scoreTargetMatch(wExt, relaxedVp, preset);
            if (!m.matched) {
              w.keep = false;
              rejectedVoiced++;
              continue;
            }
          }
        }

        w.keep = true;
        keptVoiced++;
      }

      if (keptVoiced === 0 && rejectedVoiced > 0) {
        // Every voiced sub-window failed proximity or voiceprint!
        this.stats.ignoredUtterances++;
        this.stats.ignoredByVoiceprint++;
        this.stats.lastIgnoredReason = 'other-speaker';
        return {
          accepted: false,
          reason: 'other-speaker',
          relativeDb: Math.round(overallRelDb * 10) / 10,
          directLineClarity: overallStats.directLineClarity,
          isolatedSamples: new Float32Array(0),
          wasTrimmed: false,
          speakerId: '',
          speakerName: '',
          confidencePct: 0,
        };
      }

      if (keptVoiced > 0 && (rejectedVoiced > 0 || unvoicedCount > 0)) {
        // Build sample-level mask with smooth 20ms crossfades to excise non-target speakers cleanly
        const mask = new Float32Array(mono16k.length);
        for (const w of windows) {
          if (w.keep) {
            for (let i = w.start; i < w.end; i++) mask[i] = 1.0;
          }
        }
        const ramp = Math.floor(DEFAULT_SAMPLE_RATE * 0.02);
        for (let i = 1; i < mask.length; i++) {
          if (mask[i] === 1 && mask[i - 1] === 0) {
            for (let k = 0; k < ramp && i - 1 - k >= 0; k++) {
              mask[i - 1 - k] = Math.max(mask[i - 1 - k], 1 - (k + 1) / ramp);
            }
          } else if (mask[i] === 0 && mask[i - 1] === 1) {
            for (let k = 0; k < ramp && i + k < mask.length; k++) {
              mask[i + k] = Math.max(mask[i + k], 1 - (k + 1) / ramp);
            }
          }
        }
        const masked = new Float32Array(mono16k.length);
        for (let i = 0; i < mono16k.length; i++) {
          masked[i] = mono16k[i] * mask[i];
        }
        const trimmedMasked = trimSilenceFloat32(masked, DEFAULT_SAMPLE_RATE, 0.008);
        if (trimmedMasked.length >= Math.floor(DEFAULT_SAMPLE_RATE * 0.35)) {
          workingSamples = trimmedMasked;
          wasTrimmed = true;
        }
      }
    }

    // Final full-utterance voiceprint verification on the isolated foreground audio
    const ext = extractVoiceEmbedding(workingSamples, DEFAULT_SAMPLE_RATE, { minDurationSec: 0.30 });
    if (!ext.ok) {
      return {
        accepted: false,
        reason: 'too-short-or-silent',
        isolatedSamples: new Float32Array(0),
        wasTrimmed,
      };
    }

    if (target.voiceProfile && target.voiceProfile.enrolled && target.voiceProfile.dim === ext.dim) {
      const check = this._scoreTargetMatch(ext, target.voiceProfile, preset);
      if (!check.matched) {
        this.stats.ignoredUtterances++;
        this.stats.ignoredByVoiceprint++;
        this.stats.lastIgnoredReason = check.reason;
        this.stats.lastIgnoredSpeaker = check.closestOtherSpeaker || '';
        return {
          accepted: false,
          reason: check.reason,
          similarity: check.similarity,
          confidencePct: check.confidencePct,
          closestOtherSpeaker: check.closestOtherSpeaker,
          relativeDb: Math.round(overallRelDb * 10) / 10,
          directLineClarity: ext.acousticStats?.directLineClarity || 0,
          isolatedSamples: new Float32Array(0),
          wasTrimmed,
          speakerId: '',
          speakerName: '',
        };
      }

      // Confirmed main speaker! Update foreground direct-line RMS envelope
      const confirmedRms = ext.acousticStats?.activeRms || overallStats.activeRms;
      if (confirmedRms > 0.010) {
        this.foregroundRefRms = this.foregroundRefRms > 0.010
          ? 0.72 * this.foregroundRefRms + 0.28 * confirmedRms
          : confirmedRms;
      }
      this.stats.acceptedUtterances++;
      if (wasTrimmed) this.stats.trimmedMixedUtterances++;
      this.stats.lastAcceptedSpeaker = target.shortName;
      this.stats.lastConfidencePct = check.confidencePct;

      return {
        accepted: true,
        reason: wasTrimmed ? 'verified-and-isolated' : 'verified',
        mode: target.mode,
        speakerId: target.uid,
        speakerName: target.shortName,
        fullName: target.name,
        similarity: check.similarity,
        confidencePct: check.confidencePct,
        relativeDb: Math.round(overallRelDb * 10) / 10,
        directLineClarity: ext.acousticStats?.directLineClarity || 0,
        isolatedSamples: workingSamples,
        wasTrimmed,
      };
    }

    // Cold-start path when target user has not enrolled a permanent voiceProfile yet:
    // Require direct-line clarity, then auto-lock session voiceprint on first clear utterance >= 0.7s!
    if ((ext.acousticStats?.directLineClarity || 0) < preset.minDirectClarity && ext.durationSec < 1.0) {
      this.stats.ignoredUtterances++;
      this.stats.ignoredByProximity++;
      this.stats.lastIgnoredReason = 'muffled-off-axis-voice';
      return {
        accepted: false,
        reason: 'muffled-off-axis-voice',
        directLineClarity: ext.acousticStats?.directLineClarity || 0,
        isolatedSamples: new Float32Array(0),
        wasTrimmed,
      };
    }

    const activeRms = ext.acousticStats?.activeRms || overallStats.activeRms;
    if (this.autoLockSessionSpeaker && ext.durationSec >= 0.65 && activeRms >= 0.012) {
      this.sessionLock = {
        enrolled: true,
        engine: ext.engine,
        dim: ext.dim,
        sampleCount: 1,
        embeddings: [ext.embedding],
        centroid: ext.embedding,
        acousticStats: ext.acousticStats,
        threshold: null,
      };
      this.foregroundRefRms = activeRms;
    }

    this.stats.acceptedUtterances++;
    if (wasTrimmed) this.stats.trimmedMixedUtterances++;
    this.stats.lastAcceptedSpeaker = target.shortName;
    this.stats.lastConfidencePct = this.sessionLock ? 90 : 0;

    return {
      accepted: true,
      reason: this.sessionLock ? 'session-speaker-locked' : 'direct-line-accepted',
      mode: this.sessionLock ? 'session-lock' : 'direct-line',
      speakerId: target.uid,
      speakerName: target.shortName,
      fullName: target.name,
      similarity: this.sessionLock ? 1 : 0,
      confidencePct: this.sessionLock ? 90 : 75,
      relativeDb: Math.round(overallRelDb * 10) / 10,
      directLineClarity: ext.acousticStats?.directLineClarity || 0,
      isolatedSamples: workingSamples,
      wasTrimmed,
    };
  }
}

// Backwards-compatible alias for `packages/voice-prompt/lib/speaker-id.js`
const SpeakerIdentifier = VoiceProfileManager;
const voiceProfiles = new VoiceProfileManager();

function identifySpeaker(audioInput, options = {}) {
  return voiceProfiles.identifySpeaker(audioInput, options);
}

function verifySpeaker(audioInput, targetUserOrUid, options = {}) {
  return voiceProfiles.verifySpeaker(audioInput, targetUserOrUid, options);
}

function createSpeakerIsolator(options = {}) {
  return voiceProfiles.createSpeakerIsolator(options);
}

function authorizeCommandExecution(options = {}) {
  return voiceProfiles.authorizeCommandExecution(options);
}

module.exports = {
  ISOLATION_PRESETS,
  CAMPP_DEFAULT_THRESHOLD,
  FALLBACK_DEFAULT_THRESHOLD,
  VoiceProfileManager,
  SpeakerIdentifier,
  TargetSpeakerIsolator,
  voiceProfiles,
  getCamPlusPlusExtractor,
  extractVoiceEmbedding,
  identifySpeaker,
  verifySpeaker,
  createSpeakerIsolator,
  authorizeCommandExecution,
  decodeWavToMonoFloat32,
  encodeMonoWavBuffer,
  resampleFloat32,
  trimSilenceFloat32,
  computeAcousticStats,
  computeSpectralFallbackEmbedding,
  cosineSimilarity,
  computeCentroid,
  l2Normalize,
};
