'use strict';

const { contextBridge, ipcRenderer, webUtils } = require('electron');

function subscribe(channel, cb) {
  const listener = (_e, payload) => cb(payload);
  ipcRenderer.on(channel, listener);
  return () => ipcRenderer.removeListener(channel, listener);
}

contextBridge.exposeInMainWorld('robos', {
  // Hardware & Audio Devices
  getAudioSnapshot: () => ipcRenderer.invoke('daw:audio-snapshot'),
  saveAudioEngine: (payload) => ipcRenderer.invoke('daw:save-audio-engine', payload),
  setFocusriteControl: (payload) => ipcRenderer.invoke('daw:set-focusrite-control', payload),
  setHeadphoneMix: (payload) => ipcRenderer.invoke('daw:set-headphone-mix', payload),
  testInputCapture: (payload) => ipcRenderer.invoke('daw:test-input', payload),
  playTestTone: (payload) => ipcRenderer.invoke('daw:play-test-tone', payload),
  onHardwareChanged: (cb) => subscribe('daw:hardware-changed', cb),

  // Studio Init, Add Mic Wizard & Drum Instruments
  getStudioInit: () => ipcRenderer.invoke('daw:get-studio-init'),
  wizardStartTapDetect: (payload) => ipcRenderer.invoke('daw:wizard-start-tap-detect', payload),
  wizardStopTapDetect: () => ipcRenderer.invoke('daw:wizard-stop-tap-detect'),
  onTapLevels: (cb) => subscribe('daw:tap-levels', cb),

  addMicTrack: (payload) => ipcRenderer.invoke('daw:add-mic-track', payload),
  updateProjectMeta: (payload) => ipcRenderer.invoke('daw:update-project-meta', payload),
  updateTrack: (payload) => ipcRenderer.invoke('daw:update-track', payload),
  syncProject: (payload) => ipcRenderer.invoke('daw:sync-project', payload),
  deleteTrack: (payload) => ipcRenderer.invoke('daw:delete-track', payload),
  clearTrackClips: (payload) => ipcRenderer.invoke('daw:clear-track-clips', payload),

  getDrumkitsStatus: () => ipcRenderer.invoke('daw:drumkits-status'),
  downloadDrumkit: (payload) => ipcRenderer.invoke('daw:download-drumkit', payload),
  onDrumkitProgress: (cb) => subscribe('daw:drumkit-progress', cb),
  readAudioFile: (payload) => ipcRenderer.invoke('daw:read-audio-file', payload),

  // Custom VST / LV2 / CLAP & Sample Library Directories
  vstDirsGet: () => ipcRenderer.invoke('daw:vst-dirs-get'),
  vstDirsAdd: (payload) => ipcRenderer.invoke('daw:vst-dirs-add', payload),
  vstDirsRemove: (payload) => ipcRenderer.invoke('daw:vst-dirs-remove', payload),
  openFolderPath: (payload) => ipcRenderer.invoke('daw:open-folder-path', payload),

  // DrumSet AI All-Mic Soundcheck Wizard (All Mics -> RobOS Agent / Gemini)
  soundcheckStart: (payload) => ipcRenderer.invoke('daw:soundcheck-start', payload),
  soundcheckCancel: () => ipcRenderer.invoke('daw:soundcheck-cancel'),
  soundcheckStopAndClassify: (payload) => ipcRenderer.invoke('daw:soundcheck-stop-and-classify', payload),
  soundcheckApply: (payload) => ipcRenderer.invoke('daw:soundcheck-apply', payload),
  onSoundcheckLevels: (cb) => subscribe('daw:soundcheck-levels', cb),
  onSoundcheckStatus: (cb) => subscribe('daw:soundcheck-status', cb),

  // Multi-Track Recording & Project Save / Open
  recordStart: (payload) => ipcRenderer.invoke('daw:record-start', payload),
  recordStop: (payload) => ipcRenderer.invoke('daw:record-stop', payload),
  recordCancel: () => ipcRenderer.invoke('daw:record-cancel'),
  onRecordProgress: (cb) => subscribe('daw:record-progress', cb),

  projectNew: (payload) => ipcRenderer.invoke('daw:project-new', payload),
  projectSave: (payload) => ipcRenderer.invoke('daw:project-save', payload),
  projectOpen: (payload) => ipcRenderer.invoke('daw:project-open', payload),
  projectList: () => ipcRenderer.invoke('daw:project-list'),

  addBlankTracks: (payload) => ipcRenderer.invoke('daw:add-blank-tracks', payload),
  importAudioFiles: (payload) => ipcRenderer.invoke('daw:import-audio-files', payload),
  generateClickTrack: (payload) => ipcRenderer.invoke('daw:generate-click-track', payload),
  generateStartingClicks: (payload) => ipcRenderer.invoke('daw:generate-starting-clicks', payload),
  onClickTrackProgress: (cb) => subscribe('daw:click-track-progress', cb),
  getHumanClickCatalog: () => ipcRenderer.invoke('daw:human-click-catalog'),
  previewHumanClickMetronome: (payload) => ipcRenderer.invoke('daw:human-click-preview', payload),
  startHumanClickTapCapture: (payload) => ipcRenderer.invoke('daw:human-click-tap-start', payload),
  cancelHumanClickTapCapture: () => ipcRenderer.invoke('daw:human-click-tap-cancel'),
  finishHumanClickTrack: (payload) => ipcRenderer.invoke('daw:human-click-finish', payload),
  onHumanClickTapLevels: (cb) => subscribe('daw:human-click-tap-levels', cb),
  removeDrumsFromTrack: (payload) => ipcRenderer.invoke('daw:remove-drums-from-track', payload),
  onRemoveDrumsProgress: (cb) => subscribe('daw:remove-drums-progress', cb),
  createLyricsTrack: (payload) => ipcRenderer.invoke('daw:create-lyrics-track', payload),
  updateLyricsClip: (payload) => ipcRenderer.invoke('daw:update-lyrics-clip', payload),
  onLyricsProgress: (cb) => subscribe('daw:lyrics-progress', cb),
  getPathForFile: (file) => {
    try {
      if (webUtils && typeof webUtils.getPathForFile === 'function') {
        return webUtils.getPathForFile(file) || file?.path || '';
      }
      return file?.path || '';
    } catch {
      return file?.path || '';
    }
  },
  pickExportMixdownPath: (payload) => ipcRenderer.invoke('daw:pick-export-path', payload),
  exportMixdown: (payload) => ipcRenderer.invoke('daw:export-mixdown', payload),
  exportMixdownWav: (payload) => ipcRenderer.invoke('daw:export-mixdown-wav', payload),
  pickKdenlivePath: (payload) => ipcRenderer.invoke('daw:pick-kdenlive-path', payload),
  saveKdenliveProject: (payload) => ipcRenderer.invoke('daw:save-kdenlive-project', payload),
  revealFileInFolder: (filePath) => ipcRenderer.invoke('daw:reveal-file-in-folder', filePath),
  openSessionFolder: () => ipcRenderer.invoke('daw:open-session-folder'),
  quitApp: (payload) => ipcRenderer.invoke('daw:quit-app', payload),

  // Video Mode: Video Inputs (RobOS Android IP Cam, ONVIF, V4L2) & Video Output Monitor Window
  discoverVideoSources: (payload) => ipcRenderer.invoke('daw:video-discover', payload),
  probeRobosIpCamera: (payload) => ipcRenderer.invoke('daw:robos-cam-probe', payload),
  controlRobosIpCamera: (payload) => ipcRenderer.invoke('daw:robos-cam-control', payload),
  captureVideoSnapshot: (payload) => ipcRenderer.invoke('daw:video-snapshot', payload),
  startVideoLiveMonitor: (payload) => ipcRenderer.invoke('daw:video-live-monitor-start', payload),
  stopVideoLiveMonitor: () => ipcRenderer.invoke('daw:video-live-monitor-stop'),
  appendWebVideoChunk: (payload) => ipcRenderer.invoke('daw:video-web-chunk', payload),
  onVideoLiveFrame: (cb) => subscribe('daw:video-live-frame', cb),
  getVideoFilmstrip: (payload) => ipcRenderer.invoke('daw:video-filmstrip', payload),
  addVideoTrack: (payload) => ipcRenderer.invoke('daw:add-video-track', payload),
  openVideoOutputWindow: (payload) => ipcRenderer.invoke('daw:video-window-open', payload),
  closeVideoOutputWindow: () => ipcRenderer.invoke('daw:video-window-close'),
  syncVideoOutputWindow: (payload) => ipcRenderer.send('daw:video-window-sync', payload),
  onVideoWindowState: (cb) => subscribe('daw:video-window-state', cb),
  onVideoSelectTrackFromPopout: (cb) => subscribe('daw:video-select-track-from-popout', cb),
});
