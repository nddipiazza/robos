'use strict';

const { parentPort, workerData } = require('worker_threads');
const { pathToFileURL } = require('node:url');

let transcriberPromise = null;

async function getTranscriber() {
  if (!transcriberPromise) {
    transcriberPromise = (async () => {
      try {
        const moduleId = workerData?.transformersPath
          ? pathToFileURL(workerData.transformersPath).href : '@xenova/transformers';
        const library = await import(moduleId);
        const { pipeline, env } = library.default || library;
        if (workerData?.cacheDir) env.cacheDir = workerData.cacheDir;
        return await pipeline('automatic-speech-recognition', 'Xenova/whisper-tiny.en',
          workerData?.transformersPath ? { dtype: 'q8' } : {});
      } catch (err) {
        console.warn('[whisper-worker] Failed to load Whisper pipeline:', err.message);
        transcriberPromise = null;
        return null;
      }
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
    parentPort.postMessage({ type: 'init-done', ready: Boolean(t) });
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
      parentPort.postMessage({ type: 'transcribe-result', id, text: res?.text || '' });
    } catch (err) {
      parentPort.postMessage({ type: 'transcribe-result', id, text: '', error: err.message });
    }
  }
});
