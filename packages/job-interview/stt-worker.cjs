'use strict';

const fs = require('node:fs');

const cacheDir = process.argv[2];
const PRIMARY_MODEL = 'onnx-community/moonshine-base-ONNX';
const FALLBACK_MODEL = 'Xenova/whisper-tiny.en';
let ready;

function preferredDtype() {
  if (process.arch !== 'x64') return 'q8';
  try {
    if (process.platform === 'linux' && fs.readFileSync('/proc/cpuinfo', 'utf8').includes('avx512_vnni')) {
      return 'q8';
    }
  } catch {}
  return 'fp32';
}

function loadTranscriber() {
  ready ||= (async () => {
    const transformers = await import('@huggingface/transformers');
    const { pipeline, env } = transformers.default || transformers;
    if (cacheDir) env.cacheDir = cacheDir;
    const dtype = preferredDtype();
    let asr;
    try {
      asr = await pipeline('automatic-speech-recognition', PRIMARY_MODEL, { device: 'cpu', dtype });
    } catch {
      asr = await pipeline('automatic-speech-recognition', FALLBACK_MODEL, { device: 'cpu', dtype });
    }
    await asr(new Float32Array(16000));
    return asr;
  })().catch(error => {
    ready = null;
    throw error;
  });
  return ready;
}

process.once('disconnect', () => process.exit());
process.on('message', async ({ id, type, samples }) => {
  try {
    const asr = await loadTranscriber();
    if (type === 'warm') {
      process.send({ id });
      return;
    }
    const raw = samples instanceof Float32Array
      ? samples
      : new Float32Array(samples.buffer, samples.byteOffset, samples.byteLength / 4);
    const padded = new Float32Array(raw.length + 4000);
    padded.set(raw, 0);
    const result = await asr(padded);
    process.send({ id, text: result?.text || '' });
  } catch (error) {
    process.send({ id, error: error.message });
  }
});
