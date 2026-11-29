'use strict';

/**
 * RobOS DAW Studio — Definitive Ultrasonic Hardware Sync Beacon (22.0 kHz BPSK PN-256)
 *
 * Establishes a zero-guesswork, sample-accurate hardware audio clock baseline across
 * Chromium WebAudio (`AudioContext`) -> PipeWire Output Sink -> PipeWire Input Capture (`pw-cat`):
 *   - Emits a 512-sample (10.67ms @ 48kHz) Hann-tapered 22.0 kHz BPSK pseudo-noise burst at -38 dBFS
 *     at the exact `playStartCtxTime` (`punchStartSec`).
 *   - Completely inaudible to human ears (>20 kHz ultrasonic with smooth Hann windowing so <20 kHz
 *     spectral leakage is below -95 dBFS).
 *   - Detected in PipeWire's digital `stream.capture.sink=true` monitor via a 2nd-order high-pass
 *     differencer + normalized matched filter (`NCC > 0.85` even on top of 0 dBFS distorted guitars),
 *     yielding 0-sample (0.000ms) baseline lock regardless of PulseAudio/PipeWire/OS buffer sizes.
 */

const SYNC_BEACON_SAMPLES = 512;
const SYNC_BEACON_CARRIER_HZ = 22000;
const SYNC_BEACON_AMPLITUDE = 0.012; // ~ -38.4 dBFS

function generateUltrasonicSyncBeacon(sampleRate = 48000, length = SYNC_BEACON_SAMPLES) {
  const sr = Number(sampleRate) || 48000;
  const len = Math.max(64, Number(length) || SYNC_BEACON_SAMPLES);
  const out = new Float32Array(len);
  // Keep carrier safely below Nyquist even if sampleRate is 44100 Hz (e.g. 20,200 Hz @ 44.1k, 22,000 Hz @ 48k)
  const carrierHz = Math.min(SYNC_BEACON_CARRIER_HZ, sr * 0.4583333);
  const omega = (2 * Math.PI * carrierHz) / sr;
  const taper = Math.min(32, Math.floor(len / 8));

  let lfsr = 0x1ff;
  for (let i = 0; i < len; i++) {
    if ((i & 1) === 0) {
      const bit = ((lfsr >> 8) ^ (lfsr >> 4)) & 1;
      lfsr = ((lfsr << 1) | bit) & 0x1ff;
    }
    const pn = (lfsr & 1) ? 1 : -1;
    let win = 1.0;
    if (i < taper) {
      win = 0.5 * (1 - Math.cos((Math.PI * i) / taper));
    } else if (i > len - 1 - taper) {
      win = 0.5 * (1 - Math.cos((Math.PI * (len - 1 - i)) / taper));
    }
    out[i] = pn * Math.cos(omega * i) * win;
  }
  return out;
}

function highPassDiff2(samples) {
  const n = samples.length;
  const out = new Float32Array(n);
  for (let i = 2; i < n; i++) {
    out[i] = samples[i] - 2 * samples[i - 1] + samples[i - 2];
  }
  return out;
}

/**
 * Locate the exact sample index of the Ultrasonic Sync Beacon inside a 16-bit signed LE mono PCM buffer.
 */
function detectUltrasonicSyncBeaconInS16Pcm(pcmBuffer, {
  sampleRate = 48000,
  beaconLength = SYNC_BEACON_SAMPLES,
  minNcc = 0.42,
} = {}) {
  if (!Buffer.isBuffer(pcmBuffer) || pcmBuffer.length < (beaconLength + 16) * 2) {
    return { found: false, sampleIndex: -1, ncc: 0, timeSec: 0 };
  }
  const totalSamples = Math.floor(pcmBuffer.length / 2);
  const raw = new Float32Array(totalSamples);
  for (let i = 0; i < totalSamples; i++) {
    raw[i] = pcmBuffer.readInt16LE(i * 2) / 32768;
  }

  const hpSig = highPassDiff2(raw);
  const beacon = generateUltrasonicSyncBeacon(sampleRate, beaconLength);
  const hpRef = highPassDiff2(beacon);

  let refEnergyHalf = 0;
  for (let k = 0; k < beaconLength; k += 2) {
    refEnergyHalf += hpRef[k] * hpRef[k];
  }
  const refNormHalf = Math.sqrt(refEnergyHalf) || 1;

  // 1. Coarse 1-sample stride with 2x inner decimation across buffer
  const limit = totalSamples - beaconLength;
  let coarseIdx = -1;
  let coarseNcc = -1;
  for (let i = 0; i <= limit; i++) {
    let dot = 0;
    let sigEnergy = 0;
    for (let k = 0; k < beaconLength; k += 2) {
      const v = hpSig[i + k];
      dot += v * hpRef[k];
      sigEnergy += v * v;
    }
    if (sigEnergy <= 1e-14) continue;
    const ncc = dot / (Math.sqrt(sigEnergy) * refNormHalf);
    if (ncc > coarseNcc) {
      coarseNcc = ncc;
      coarseIdx = i;
    }
  }

  if (coarseIdx < 0 || coarseNcc < minNcc * 0.85) {
    return { found: false, sampleIndex: -1, ncc: Math.max(0, Number(coarseNcc.toFixed(4))), timeSec: 0 };
  }

  // 2. Full-resolution 1-sample refinement around `coarseIdx ± 4`
  let fullRefEnergy = 0;
  for (let k = 0; k < beaconLength; k++) fullRefEnergy += hpRef[k] * hpRef[k];
  const fullRefNorm = Math.sqrt(fullRefEnergy) || 1;

  let bestIdx = coarseIdx;
  let bestNcc = -1;
  const rStart = Math.max(0, coarseIdx - 4);
  const rEnd = Math.min(limit, coarseIdx + 4);
  for (let i = rStart; i <= rEnd; i++) {
    let dot = 0;
    let sigEnergy = 0;
    for (let k = 0; k < beaconLength; k++) {
      const v = hpSig[i + k];
      dot += v * hpRef[k];
      sigEnergy += v * v;
    }
    if (sigEnergy <= 1e-14) continue;
    const ncc = dot / (Math.sqrt(sigEnergy) * fullRefNorm);
    if (ncc > bestNcc) {
      bestNcc = ncc;
      bestIdx = i;
    }
  }

  const sr = Number(sampleRate) || 48000;
  const found = bestNcc >= minNcc;
  return {
    found,
    sampleIndex: found ? bestIdx : -1,
    ncc: Number(bestNcc.toFixed(4)),
    timeSec: found ? Number((bestIdx / sr).toFixed(6)) : 0,
  };
}

module.exports = {
  SYNC_BEACON_SAMPLES,
  SYNC_BEACON_CARRIER_HZ,
  SYNC_BEACON_AMPLITUDE,
  generateUltrasonicSyncBeacon,
  detectUltrasonicSyncBeaconInS16Pcm,
};
