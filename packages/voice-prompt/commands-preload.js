'use strict';

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('voiceCommandsApi', {
  startMicrophoneTest: (device, generation) => ipcRenderer.invoke('vp-microphone-test-start', device, generation),
  stopMicrophoneTest: () => ipcRenderer.invoke('vp-microphone-test-stop'),
  onMicrophoneTestData: callback => {
    const listener = (_event, data) => callback(data);
    ipcRenderer.on('vp-microphone-test-data', listener);
    return () => ipcRenderer.removeListener('vp-microphone-test-data', listener);
  },
  listDevices: () => ipcRenderer.invoke('vp-list-devices'),
  getPrefs: () => ipcRenderer.invoke('vp-get-prefs'),
  savePrefs: (prefs) => ipcRenderer.invoke('vp-save-prefs', prefs),
  getCommands: (opts) => ipcRenderer.invoke('vp-voice-commands-list', opts),
  matchCommand: (text) => ipcRenderer.invoke('vp-voice-command-match', text),
  executeCommand: (commandId, args, text) => ipcRenderer.invoke('vp-voice-command-execute', { commandId, args, text }),
  testPhrase: (phrase) => ipcRenderer.invoke('vp-voice-commands-test-phrase', phrase),
  closeWindow: () => ipcRenderer.invoke('vp-voice-commands-window-close'),
  getSpeakerIsolation: () => ipcRenderer.invoke('vp-speaker-isolation-status'),
  saveSpeakerIsolation: (patch) => ipcRenderer.invoke('vp-speaker-isolation-save', patch),
  setSpeakerCommandAuth: (opts) => ipcRenderer.invoke('vp-speaker-set-auth', opts),
  enrollSpeakerFromMic: (opts) => ipcRenderer.invoke('vp-speaker-enroll-mic', opts),
  removeSpeakerProfile: (target) => ipcRenderer.invoke('vp-speaker-remove', target),
  onSpeakerIsolationUpdated: (callback) => {
    const listener = (_e, data) => callback(data);
    ipcRenderer.on('vp-speaker-isolation-updated', listener);
    return () => ipcRenderer.removeListener('vp-speaker-isolation-updated', listener);
  },
  onVoiceIgnored: (callback) => {
    const listener = (_e, data) => callback(data);
    ipcRenderer.on('vp-speaker-voice-ignored', listener);
    return () => ipcRenderer.removeListener('vp-speaker-voice-ignored', listener);
  },
});
