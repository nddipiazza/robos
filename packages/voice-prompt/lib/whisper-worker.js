'use strict';

const { parentPort, workerData } = require('worker_threads');
const { pathToFileURL } = require('node:url');

let transcriberPromise = null;
let loadedModelId = null;

async function getTranscriber() {
  if (!transcriberPromise) {
    transcriberPromise = (async () => {
      const preferred = workerData?.transformersPath ? 'Xenova/whisper-tiny.en'
        : process.env.ROBOS_WHISPER_MODEL || 'Xenova/whisper-base.en';
      const candidates = preferred === 'Xenova/whisper-tiny.en'
        ? ['Xenova/whisper-tiny.en']
        : [preferred, 'Xenova/whisper-tiny.en'];
      for (const modelId of candidates) {
        try {
          const moduleId = workerData?.transformersPath
            ? pathToFileURL(workerData.transformersPath).href : '@xenova/transformers';
          const library = await import(moduleId);
          const { pipeline, env } = workerData?.transformersPath ? library.default || library : library;
          if (workerData?.cacheDir) env.cacheDir = workerData.cacheDir;
          const asr = await pipeline('automatic-speech-recognition', modelId,
            workerData?.transformersPath ? { dtype: 'q8' } : {});
          loadedModelId = modelId;
          return asr;
        } catch (err) {
          console.warn(`[whisper-worker] Failed to load ${modelId}:`, err.message);
        }
      }
      if (workerData?.transformersPath) transcriberPromise = null;
      return null;
    })();
  }
  return transcriberPromise;
}

parentPort.on('message', async (msg) => {
  if (!msg || !msg.type) return;

  if (msg.type === 'shutdown') {
    process.exit(0);
  }

  if (msg.type === 'init') {
    const t = await getTranscriber();
    parentPort.postMessage({ type: 'init-done', ready: Boolean(t), modelId: loadedModelId });
    return;
  }

  if (msg.type === 'transcribe') {
    const { id, samples, opts = {} } = msg;
    try {
      const transcriber = await getTranscriber();
      if (!transcriber) {
        parentPort.postMessage({ type: 'transcribe-result', id, text: '', error: 'Transcriber not available' });
        return;
      }
      const res = await transcriber(samples, opts);
      parentPort.postMessage({ type: 'transcribe-result', id, text: res?.text || '', modelId: loadedModelId });
    } catch (err) {
      parentPort.postMessage({ type: 'transcribe-result', id, text: '', error: err.message });
    }
  }
});
