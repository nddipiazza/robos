'use strict';

const { KokoroTTS } = require('kokoro-js');
const { env } = require('@huggingface/transformers');

env.cacheDir = process.argv[2];
const MODEL = 'onnx-community/Kokoro-82M-v1.0-ONNX';
const VOICE = 'am_michael';
let ready;

function loadVoice() {
  ready ||= (async () => {
    const model = await KokoroTTS.from_pretrained(MODEL, { device: 'cpu', dtype: 'q8' });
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
