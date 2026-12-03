'use strict';

const { contextBridge, ipcRenderer } = require('electron');

const hudApi = {
  saveChatAs: text => ipcRenderer.invoke('vp-save-chat-as', text),
  getStatus: () => ipcRenderer.invoke('vp-get-status'),
  getPrefs: () => ipcRenderer.invoke('vp-get-prefs'),
  savePrefs: (prefs) => ipcRenderer.invoke('vp-save-prefs', prefs),
  setHudPosition: (pos) => ipcRenderer.invoke('vp-hud-set-position', pos),
  hideHud: () => ipcRenderer.invoke('vp-hud-hide'),
  showHud: () => ipcRenderer.invoke('vp-hud-show'),
  toggleMic: (enable) => ipcRenderer.invoke('vp-hud-toggle-mic', enable),
  stopTts: () => ipcRenderer.invoke('vp-tts-stop'),
  speak: (text, opts) => ipcRenderer.invoke('vp-tts-speak', text, opts),
  triggerWakeWord: () => ipcRenderer.invoke('vp-trigger-wake-word'),
  executeSkill: (cmd, opts) => ipcRenderer.invoke('vp-skills-execute', cmd, opts),
  askAssistant: (query, opts) => ipcRenderer.invoke('vp-assistant-chat', query, opts),
  getAssistantHistory: () => ipcRenderer.invoke('vp-assistant-get-history'),
  clearAssistantHistory: () => ipcRenderer.invoke('vp-assistant-clear-history'),
  getVoiceCommands: (opts) => ipcRenderer.invoke('vp-voice-commands-list', opts),
  matchVoiceCommand: (text) => ipcRenderer.invoke('vp-voice-command-match', text),
  executeVoiceCommand: (commandId, args, text) => ipcRenderer.invoke('vp-voice-command-execute', { commandId, args, text }),
  openVoiceCommandsWindow: () => ipcRenderer.invoke('vp-voice-commands-window-open'),
  closeVoiceCommandsWindow: () => ipcRenderer.invoke('vp-voice-commands-window-close'),
  toggleVoiceCommandsWindow: () => ipcRenderer.invoke('vp-voice-commands-window-toggle'),
  resolveBubbleSkills: (msg, context) => ipcRenderer.invoke('vp-resolve-bubble-skills', { msg, context }),
  syncBubbles: (payload) => ipcRenderer.invoke('vp-hud-sync-bubbles', payload),
  clearBubbles: () => ipcRenderer.invoke('vp-hud-clear-bubbles'),
  getSpeakerIsolation: () => ipcRenderer.invoke('vp-speaker-isolation-status'),
  saveSpeakerIsolation: (patch) => ipcRenderer.invoke('vp-speaker-isolation-save', patch),
  askAssistantTyped: (query, opts) => ipcRenderer.invoke('vp-assistant-ask-typed', query, opts),
  overrideExecuteOnce: (query) => ipcRenderer.invoke('vp-override-execute-once', query),

  // Events from main process
  onBubble: (callback) => {
    ipcRenderer.on('vp-hud-bubble', (_e, data) => callback(data));
  },
  onRecordingState: (callback) => {
    ipcRenderer.on('vp-hud-recording-state', (_e, data) => callback(data));
  },
  onWakeGreeting: (callback) => {
    ipcRenderer.on('vp-hud-wake-greeting', (_e, data) => callback(data));
  },
  onStreamText: (callback) => {
    ipcRenderer.on('vp-hud-stream-text', (_e, data) => callback(data));
  },
  onAssistantState: (callback) => {
    ipcRenderer.on('vp-hud-assistant-state', (_e, data) => callback(data));
  },
  onActionDone: (callback) => {
    ipcRenderer.on('vp-hud-action-done', (_e, data) => callback(data));
  },
  onAssistantTurn: (callback) => {
    ipcRenderer.on('vp-hud-assistant-turn', (_e, data) => callback(data));
  },
  onInterimText: (callback) => {
    ipcRenderer.on('vp-hud-interim-text', (_e, data) => callback(data));
  },
  onVoiceCommandsWindowClosed: (callback) => {
    ipcRenderer.on('vp-voice-commands-window-closed', (_e, data) => callback(data));
  },
  onTestPhrase: (callback) => {
    ipcRenderer.on('vp-hud-test-phrase', (_e, phrase) => callback(phrase));
  },
  onVoiceIgnored: (callback) => {
    ipcRenderer.on('vp-hud-voice-ignored', (_e, data) => callback(data));
  },
  onInterimCleared: (callback) => {
    ipcRenderer.on('vp-hud-interim-cleared', (_e, data) => callback(data));
  },
  onSpeakerIsolation: (callback) => {
    ipcRenderer.on('vp-hud-speaker-isolation', (_e, data) => callback(data));
  },
  onCommandBlocked: (callback) => {
    ipcRenderer.on('vp-hud-command-blocked', (_e, data) => callback(data));
  },
  onAssistantResult: (callback) => {
    ipcRenderer.on('vp-hud-assistant-result', (_e, data) => callback(data));
  },
  onSpeakerDetected: (callback) => {
    ipcRenderer.on('vp-hud-speaker-detected', (_e, data) => callback(data));
  },
};

contextBridge.exposeInMainWorld('robosVoiceHud', hudApi);
