'use strict';

const fs = require('node:fs');
const { KokoroTTS } = require('kokoro-js');

const cacheDir = process.argv[2];
const MODEL = 'onnx-community/Kokoro-82M-v1.0-ONNX';
const VOICE = 'am_michael';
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

function loadVoice() {
  ready ||= (async () => {
    const transformers = await import('@huggingface/transformers');
    const { env } = transformers.default || transformers;
    if (cacheDir) env.cacheDir = cacheDir;
    const model = await KokoroTTS.from_pretrained(MODEL, { device: 'cpu', dtype: preferredDtype() });
    await model.generate('Hello.', { voice: VOICE });
    return model;
  })().catch(error => {
    ready = null;
    throw error;
  });
  return ready;
}

process.once('disconnect', () => process.exit());
process.on('message', async ({ id, type, text }) => {
  try {
    const model = await loadVoice();
    if (type === 'warm') {
      process.send({ id });
      return;
    }
    const audio = await model.generate(text, { voice: VOICE });
    const samples = audio.audio;
    process.send({ id, samples, sampleRate: audio.sampling_rate });
  } catch (error) {
    process.send({ id, error: error.message });
  }
});
