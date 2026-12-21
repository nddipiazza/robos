'use strict';

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('robos', {
  getClientPrefs: () => ipcRenderer.invoke('client:getPrefs'),
  setServiceUrl: (url) => ipcRenderer.invoke('client:setServiceUrl', url),
  getStatus: () => ipcRenderer.invoke('flight:getStatus'),
  geocodeAddress: (address) => ipcRenderer.invoke('flight:geocode', address),
  saveConfig: (configPatch) => ipcRenderer.invoke('flight:saveConfig', configPatch),
  resetConfig: () => ipcRenderer.invoke('flight:resetConfig'),
  pollNow: (opts) => ipcRenderer.invoke('flight:pollNow', opts),
  listSpeakers: () => ipcRenderer.invoke('flight:listSpeakers'),
  scanSpeakers: () => ipcRenderer.invoke('flight:scanSpeakers'),
  testSpeaker: (payload) => ipcRenderer.invoke('flight:testSpeaker', payload),
  clearHistory: (resetCooldowns) => ipcRenderer.invoke('flight:clearHistory', resetCooldowns),
  enrichFlight: (payload) => ipcRenderer.invoke('flight:enrich', payload),
  openExternal: (url) => ipcRenderer.invoke('app:openExternal', url),
});
