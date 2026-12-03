'use strict';

const { contextBridge, ipcRenderer } = require('electron');

async function invoke(action, ...args) {
  const result = await ipcRenderer.invoke(`job-interview:${action}`, ...args);
  if (result.error) throw new Error(result.error);
  return result.data;
}

contextBridge.exposeInMainWorld('interview', {
  catalog: () => invoke('catalog'),
  reset: () => invoke('reset'),
  generate: options => invoke('generate', options),
  open: options => invoke('open', options),
  answer: text => invoke('answer', text),
  finish: () => invoke('finish'),
  warmMic: () => invoke('warm-mic'),
  warmVoice: () => invoke('warm-voice'),
  transcribe: samples => invoke('transcribe', samples),
  cancelSpeech: () => invoke('cancel-speech'),
  speak: (text, devil) => invoke('speak', text, devil),
  onRound: callback => ipcRenderer.on('job-interview:round', (_event, message) => callback(message)),
});
