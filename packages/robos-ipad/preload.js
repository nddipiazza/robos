'use strict';

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('robosIpad', {
  getOverview: () => ipcRenderer.invoke('ipad:getOverview'),
  discoverDevices: () => ipcRenderer.invoke('ipad:discoverDevices'),
  pairDevice: (udid) => ipcRenderer.invoke('ipad:pairDevice', udid),
  revealDeveloperMode: (udid) => ipcRenderer.invoke('ipad:revealDeveloperMode', udid),
  updateSettings: (patch) => ipcRenderer.invoke('ipad:updateSettings', patch),
  generateProject: (templateId, opts) => ipcRenderer.invoke('ipad:generateProject', templateId, opts),
  buildIpa: (templateId, opts) => ipcRenderer.invoke('ipad:buildIpa', templateId, opts),
  deployToIpad: (templateId, opts) => ipcRenderer.invoke('ipad:deployToIpad', templateId, opts),
  pickAndInstallIpa: (udid) => ipcRenderer.invoke('ipad:pickAndInstallIpa', udid),
  installSideStore: (udid) => ipcRenderer.invoke('ipad:installSideStore', udid),
  removeLease: (bundleId, udid) => ipcRenderer.invoke('ipad:removeLease', bundleId, udid),
  exportMobileConfig: (opts) => ipcRenderer.invoke('ipad:exportMobileConfig', opts),
  toggleCompanionServer: (enable) => ipcRenderer.invoke('ipad:toggleCompanionServer', enable),
  openTerminalSetup: (mode) => ipcRenderer.invoke('ipad:openTerminalSetup', mode),
  openPath: (targetPath) => ipcRenderer.invoke('ipad:openPath', targetPath),
  openExternal: (url) => ipcRenderer.invoke('ipad:openExternal', url),
});
