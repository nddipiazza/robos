'use strict';

const { app, BrowserWindow, ipcMain, clipboard, dialog, shell } = require('electron');
const path = require('path');
const fs = require('fs');
const os = require('os');
const crypto = require('crypto');
const { spawn } = require('child_process');
const { pathToFileURL } = require('url');
const { CastService, audioMimeType, sniffAudioType } = require('./lib/cast-service');
const { MediaLibrary } = require('./lib/media-library');
const cloud = require('./lib/cloud-storage');
const { createTagQueue } = require('./lib/cloud-tags');
const lyrics = require('./lib/lyrics');
const { LibraryFolders } = require('./lib/library-folders');
const aiPlaylist = require('./lib/ai-playlist');
const aiMetadata = require('./lib/ai-metadata');
const { createControlServer } = require('./lib/control-server');

// Shared RobOS modules: the repo checkout in development, the installed copy on the VM.
function requireShared(...relPaths) {
  for (const rel of relPaths) {
    const candidates = [
      process.env.ROBOS_LIB_PATH && rel.startsWith('robos-lib/') && path.join(process.env.ROBOS_LIB_PATH, rel.slice('robos-lib/'.length)),
      path.resolve(__dirname, '..', rel),
      path.join('/usr/local/share/robos', rel),
    ].filter(Boolean);
    for (const p of candidates) {
      try { return require(p); } catch {}
    }
  }
  return null;
}

function ensureFileAccessible(filePath) {
  if (!filePath || typeof filePath !== 'string') return false;
  if (fs.existsSync(filePath)) return true;
  // If it's a GVFS SFTP mount that timed out or disconnected, attempt auto-reconnect via gio mount
  const match = filePath.match(/\/run\/user\/\d+\/gvfs\/sftp:host=([^/]+)/);
  if (match) {
    const host = match[1];
    try {
      const { execFileSync } = require('child_process');
      execFileSync('gio', ['mount', `sftp://${host}`], { stdio: 'ignore', timeout: 5000 });
      return fs.existsSync(filePath);
    } catch {}
  }
  return false;
}

// Optional snapshot debug server
let _debugServer = null;
try {
  const libPaths = [
    process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'dom-snapshot'),
    path.resolve(__dirname, '..', 'robos-lib', 'dom-snapshot'),
    '/usr/local/share/robos/robos-lib/dom-snapshot',
  ].filter(Boolean);
  for (const p of libPaths) {
    try { _debugServer = require(p); break; } catch {}
  }
} catch {}

const gotLock = app.requestSingleInstanceLock();
if (!gotLock) {
  app.quit();
  process.exit(0);
}

app.commandLine.appendSwitch('no-sandbox');
app.commandLine.appendSwitch('disable-gpu');
app.commandLine.appendSwitch('disable-dev-shm-usage');

let mainWindow = null;
app.on('second-instance', () => {
  if (!mainWindow || mainWindow.isDestroyed()) {
    if (app.isReady()) createWindow();
    return;
  }
  if (mainWindow.isMinimized()) mainWindow.restore();
  mainWindow.show();
  mainWindow.focus();
});
const castService = new CastService();
const mediaLibrary = new MediaLibrary();
castService.mediaLibrary = mediaLibrary;
castService.cloudStorage = cloud;
const libraryFolders = new LibraryFolders({ mediaLibrary, cloud, castService });

// ── Cloud library & play history ────────────────────────────────────────────
// Plays and loved songs are also kept in ~/.config/robos/media-history/audio-player.json,
// keyed by artist/album/title, so they follow you to another computer. When RobOS
// Preferences has a backup vault (for example on Google Drive), this player keeps its
// folders, playlists and that history synced with it (robos-lib/media-cloud-sync).
const mediaHistoryLib = requireShared('robos-lib/media-history');
const mediaCloudSyncLib = requireShared('robos-lib/media-cloud-sync');
const mediaServiceClientLib = requireShared('robos-lib/media-service-client');
const smartSpeakerVolLib = requireShared('robos-lib/smart-speaker-volume');
let mediaSync = null;
if (mediaHistoryLib) {
  try {
    mediaHistoryLib.attachHistory(mediaLibrary, { app: 'audio-player', onChange: () => mediaSync && mediaSync.notifyLocalChange() });
  } catch (err) { console.warn('[AudioPlayer] Play history unavailable:', err.message); }
}

function applyHistoryFromOtherComputers() {
  if (typeof mediaLibrary.syncHistory !== 'function') return {};
  const changed = mediaLibrary.syncHistory();
  if (Object.keys(changed).length) sendToWindow('audio:track-stats-updated', changed);
  return changed;
}

// Another computer changed the library or the play history and it just arrived here.
function onVaultPulled(rels) {
  if (rels.some(r => r.startsWith('config/media-history/'))) applyHistoryFromOtherComputers();
  if (rels.includes('config/audio-playlists.json')) {
    mediaLibrary._loadPlaylists();
    sendToWindow('audio:playlists-updated', mediaLibrary.getPlaylists());
  }
  if (rels.includes('config/audio-folders.json') || rels.includes('config/media-servers.json')) {
    libraryFolders.folders = libraryFolders._load();
    const fresh = libraryFolders.list().filter(f => f.syncEnabled !== false && (f.trackCount === 0 || f.kind === 'media-service'));
    scanLocalFolders(fresh);
    syncCloudFolders(fresh)
      .catch(err => console.warn('[AudioPlayer] Indexing folders from the vault failed:', err.message))
      .finally(() => sendToWindow('audio:folders-updated', folderState({ withLibrary: true })));
  }
}

// Refresh cloud track stream URLs once CastService streamServer allocates its port,
// and migrate any legacy cloud tracks stored under ~/.cache/robos/audio-player/cloud/
function refreshCloudTrackUrls() {
  if (!castService.streamPort) return;
  let updated = false;
  for (const track of mediaLibrary.tracks) {
    if (!track.cloud && track.filePath && track.filePath.startsWith(cloud.CACHE_ROOT + path.sep)) {
      const rel = path.relative(cloud.CACHE_ROOT, track.filePath);
      const parts = rel.split(path.sep);
      if (parts.length >= 2) {
        const connId = parts[0];
        const remotePath = '/' + parts.slice(1).join('/');
        track.cloud = {
          connectionId: connId,
          driverType: 'gdrive',
          remotePath,
          driveId: null,
          size: fs.existsSync(track.filePath) ? fs.statSync(track.filePath).size : null,
          cached: fs.existsSync(track.filePath),
        };
        updated = true;
      }
    }
    if (track.cloud) {
      track.cloud.cached = cloud.isTrackCached(track.filePath, track.cloud.size);
      const nextSrc = castService.getCloudStreamUrl(track.id, false);
      if (track.src !== nextSrc) {
        track.src = nextSrc;
        updated = true;
      }
    }
  }
  if (updated) {
    mediaLibrary._saveCache();
  }
}

// ── Cloud song tags ─────────────────────────────────────────────────────────
// Cloud songs are listed without downloading them, so their tags are read in the
// background, fetching only the bytes that hold them (lib/cloud-tags).
const cloudTagQueue = createTagQueue({
  read: (track) => mediaLibrary.refreshCloudTags(track, cloud.readRemoteRange),
  flush: () => {
    mediaLibrary._rebuildIndexes();
    mediaLibrary._saveCacheSoon();
    sendToWindow('audio:library-scan-batch', { library: mediaLibrary.getLibrary() });
  },
  flushMs: 2500,
  onAuthRequired: () => {}, // Data Sources already shows its "sign in" toast
});

function readCloudTagsInBackground(tracks = mediaLibrary.cloudTracksNeedingTags()) {
  if (tracks.length) cloudTagQueue.add(tracks);
}

castService.onCloudTrackCached = (track) => cloudTagQueue.add([track]);

setTimeout(refreshCloudTrackUrls, 200);
setTimeout(() => {
  mediaLibrary.upgradeCloudGuesses();
  readCloudTagsInBackground();
}, 3000);
try { cloud.enforceCacheLimit(); } catch {}

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1360,
    height: 860,
    minWidth: 840,
    minHeight: 580,
    backgroundColor: '#0d1117',
    title: 'RobOS Audio Player',
    icon: fs.existsSync(path.join(__dirname, 'icon.png')) ? path.join(__dirname, 'icon.png') : path.join(__dirname, 'icon.svg'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false
    }
  });

  app.setName('robos-audio-player');

  mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));

  // Wire snapshot server on port 19196
  if (_debugServer) {
    try {
      if (typeof _debugServer.registerSnapshotIPC === 'function') {
        _debugServer.registerSnapshotIPC(mainWindow);
      }
      if (typeof _debugServer.startDebugServer === 'function') {
        _debugServer.startDebugServer(mainWindow, 19196, 'audio-player');
      }
    } catch (e) {
      console.warn('[AudioPlayer] Could not start debug snapshot server:', e.message);
    }
  }

  mainWindow.on('closed', () => {
    mainWindow = null;
  });
}

app.whenReady().then(() => {
  createWindow();
  controlServer.start().catch(err => console.warn('[AudioPlayer] Control API unavailable:', err.message));
  if (mediaCloudSyncLib && !process.env.ROBOS_MEDIA_SYNC_DISABLED) {
    mediaSync = mediaCloudSyncLib.startMediaCloudSync({
      category: 'audio-library',
      onPulled: onVaultPulled,
      onStatus: (st) => sendToWindow('audio:media-sync-status', st),
      log: (m) => console.log('[AudioPlayer]', m),
    });
  }
  // Wait until the renderer subscribes; checks run without blocking first paint.
  mainWindow.webContents.once('did-finish-load', () => {
    libraryFolders.list();
    const targets = libraryFolders.folders.filter(f => f.syncEnabled !== false);
    scanLocalFolders(targets);
    syncCloudFolders(targets).then(() => {
      sendToWindow('audio:folders-updated', folderState({ withLibrary: true }));
    }).catch(err => console.error('Startup folder check failed:', err.message));
  });

  // Discover LAN Google Cast speakers in the background so Voice & Session Listening Device
  // resolution immediately knows every speaker on the network even on a fresh install.
  setTimeout(() => {
    castService.scanSubnet()
      .then(devs => persistDiscoveredSpeakersToConfig(devs))
      .catch(() => {});
  }, 2500);

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

// Large libraries batch their cache writes; make sure the last one lands.
app.on('before-quit', () => {
  try { mediaLibrary.flush(); } catch {}
  try { controlServer.stop(); } catch {}
  try { mediaSync && mediaSync.stop(); } catch {}
});

// ── Control API for other RobOS apps (lib/control-server.js) ────────────────

// The renderer owns playback, so each call is answered there.
const controlRequests = new Map(); // requestId → resolve
let controlRequestSeq = 0;
function askRenderer(action, payload = {}, timeoutMs = 15000) {
  if (!mainWindow || mainWindow.isDestroyed()) return Promise.resolve({ ok: false, error: 'The Audio Player window is closed' });
  const requestId = ++controlRequestSeq;
  return new Promise((resolve) => {
    const timer = setTimeout(() => {
      controlRequests.delete(requestId);
      resolve({ ok: false, error: 'The Audio Player did not answer' });
    }, timeoutMs);
    controlRequests.set(requestId, (result) => { clearTimeout(timer); resolve(result); });
    mainWindow.webContents.send('audio:control-request', { requestId, action, payload });
  });
}

ipcMain.handle('audio:control-reply', async (_evt, { requestId, result } = {}) => {
  const resolve = controlRequests.get(requestId);
  controlRequests.delete(requestId);
  if (resolve) resolve(result || { ok: false });
  return true;
});

const controlHandlers = {
    status: () => askRenderer('status'),
    speakClip: (clip) => askRenderer('speak-clip', clip, 60000),
    play: async (body = {}) => {
      refreshCloudTrackUrls();
      const byId = new Map(mediaLibrary.tracks.map(t => [t.id, t]));
      let tracks = [];
      if (Array.isArray(body.trackIds) && body.trackIds.length) {
        tracks = body.trackIds.map(id => byId.get(id)).filter(Boolean);
      } else if (Array.isArray(body.tracks) && body.tracks.length) {
        tracks = body.tracks.map(t => (t && byId.get(t.id)) || t).filter(Boolean);
      }
      if (!tracks.length) return { ok: false, error: 'No matching tracks to play' };
      if (mainWindow && !mainWindow.isDestroyed()) {
        if (mainWindow.isMinimized()) mainWindow.restore();
        mainWindow.show();
      }
      return askRenderer('play', {
        tracks,
        shuffle: Boolean(body.shuffle),
        targetIp: body.targetIp || null,
        robosUser: body.robosUser || null,
      });
    },
    next: (body = {}) => askRenderer('next', { robosUser: body.robosUser || null }),
    previous: (body = {}) => askRenderer('previous', { robosUser: body.robosUser || null }),
    pause: (body = {}) => askRenderer('pause', { robosUser: body.robosUser || null }),
    resume: (body = {}) => askRenderer('resume', { robosUser: body.robosUser || null }),
    stop: async (body = {}) => {
      const targetIp = typeof body.targetIp === 'string' && body.targetIp.trim() ? body.targetIp.trim() : null;
      if (targetIp === 'all') {
        const stopped = await castService.stopAllPlayback();
        if (mainWindow && !mainWindow.isDestroyed()) {
          mainWindow.webContents.send('audio:speaker-playback-stopped', { all: true });
        }
        await askRenderer('set-output', { clear: true, robosUser: body.robosUser || null }).catch(() => {});
        return { ok: true, stoppedAll: true, stopped };
      }
      if (targetIp && targetIp !== 'local') {
        const res = await castService.stopPlayback(targetIp);
        if (mainWindow && !mainWindow.isDestroyed()) {
          mainWindow.webContents.send('audio:speaker-playback-stopped', { ip: targetIp });
        }
        const st = await askRenderer('status', {}).catch(() => null);
        if (st && Array.isArray(st.speakerIps) && st.speakerIps.includes(targetIp)) {
          await askRenderer('set-output', { clear: true, robosUser: body.robosUser || null }).catch(() => {});
        }
        return { ok: true, targetIp, ...res };
      }
      await askRenderer('set-output', { clear: true, robosUser: body.robosUser || null }).catch(() => {});
      return askRenderer('pause', { robosUser: body.robosUser || null });
    },
    setOutput: (body = {}) => askRenderer('set-output', {
      targetIp: body.targetIp || null,
      deviceName: body.deviceName || null,
      clear: Boolean(body.clear),
      robosUser: body.robosUser || null,
    }),
    setVolume: (body = {}) => askRenderer('volume', {
      level: typeof body.level === 'number' ? body.level : null,
      delta: typeof body.delta === 'number' ? body.delta : null,
      muted: typeof body.muted === 'boolean' ? body.muted : null,
      robosUser: body.robosUser || null,
    }),
};

// Play history, answered from the portable history file without the renderer.
//   GET  /api/history[?limit=n]   recently played songs, newest first
//   GET  /api/media-sync          last cloud sync of library and history
//   POST /api/media-sync-now
controlHandlers.queries = {
  '/api/history': (q) => {
    if (!mediaHistoryLib) return { ok: false, error: 'RobOS media history is not installed' };
    const entries = mediaLibrary.history ? mediaLibrary.history.entries() : mediaHistoryLib.readEntries('audio-player');
    return { ok: true, items: mediaHistoryLib.recentHistory(entries, { kind: 'audio', limit: Number(q.limit) || 20 }) };
  },
  '/api/media-sync': () => ({ ok: true, ...(mediaSync ? mediaSync.status() : { outcome: 'unavailable' }) }),
};
controlHandlers.actions = {
  '/api/media-sync-now': async () => ({ ok: true, ...(mediaSync ? await mediaSync.runNow('manual') : { outcome: 'unavailable' }) }),
  '/api/media-service-reload': async () => {
    mediaLibrary._loadCache();
    libraryFolders.folders = libraryFolders._load();
    libraryFolders.list();
    sendToWindow('audio:folders-updated', folderState({ withLibrary: true }));
    return { ok: true, totalTracks: mediaLibrary.tracks.length };
  },
};

const controlServer = createControlServer({
  handlers: controlHandlers,
  log: (entry) => console.warn('[AudioPlayer] control:', JSON.stringify(entry)),
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});

// ── Background scan → renderer updates ─────────────────────────────────────

// Library payloads are large (100k tracks ≈ 30 MB over IPC) and rebuilding the
// renderer's browse index costs a few hundred ms, so during a scan the renderer
// receives progress a few times per second and the library itself only every few
// seconds, scaled to the library size.
const PROGRESS_INTERVAL_MS = 150;

function libraryPushInterval() {
  const n = mediaLibrary.tracks.length;
  return n < 5000 ? 1000 : n < 30000 ? 3000 : 6000;
}

function scanUpdates({ onDone } = {}) {
  let lastProgress = 0;
  let lastLibraryPush = 0;
  let pendingLibrary = null;
  const pushLibrary = () => {
    if (pendingLibrary) { clearTimeout(pendingLibrary); pendingLibrary = null; }
    lastLibraryPush = Date.now();
    sendToWindow('audio:library-scan-batch', { library: mediaLibrary.getLibrary() });
  };
  return {
    onDiscovered: (data) => sendToWindow('audio:library-scan-discovered', data),
    onProgress: (progress) => {
      const now = Date.now();
      if (now - lastProgress < PROGRESS_INTERVAL_MS && progress.current !== progress.total) return;
      lastProgress = now;
      sendToWindow('audio:library-scan-progress', { current: progress.current, total: progress.total, file: progress.file });
    },
    onBatch: () => {
      const wait = libraryPushInterval() - (Date.now() - lastLibraryPush);
      if (wait <= 0) pushLibrary();
      else if (!pendingLibrary) pendingLibrary = setTimeout(pushLibrary, wait);
    },
    onDone: (done) => {
      if (pendingLibrary) { clearTimeout(pendingLibrary); pendingLibrary = null; }
      if (onDone) onDone(done);
      sendToWindow('audio:library-scan-complete', { totalFound: done.totalFound, canceled: done.canceled, library: mediaLibrary.getLibrary() });
    },
    onError: (err) => {
      if (pendingLibrary) { clearTimeout(pendingLibrary); pendingLibrary = null; }
      sendToWindow('audio:library-scan-error', { error: err.message });
    },
  };
}

// ── IPC Handlers ────────────────────────────────────────────────────────────

function persistDiscoveredSpeakersToConfig(discovered = []) {
  if (!Array.isArray(discovered) || !discovered.length) return;
  try {
    const cfgDir = process.env.ROBOS_CONFIG_DIR || path.join(os.homedir(), '.config', 'robos');
    const spkFile = path.join(cfgDir, 'home-speakers.json');
    let existing = [];
    if (fs.existsSync(spkFile)) {
      const parsed = JSON.parse(fs.readFileSync(spkFile, 'utf8'));
      if (Array.isArray(parsed.speakers)) existing = parsed.speakers;
    }
    const byIp = new Map(existing.filter(s => s && s.ip).map(s => [s.ip, s]));
    for (const d of discovered) {
      if (!d || !d.ip) continue;
      const prev = byIp.get(d.ip) || {};
      byIp.set(d.ip, {
        ...prev,
        ip: d.ip,
        name: d.name || prev.name || `Speaker (${d.ip})`,
        model: d.model || prev.model || 'Google Cast Speaker',
        protocol: prev.protocol || 'google-cast',
        online: true,
        volume: typeof d.volume === 'number' ? d.volume : (prev.volume ?? 0.65),
        muted: Boolean(d.muted ?? prev.muted),
        lastSeen: d.lastSeen || Date.now(),
      });
    }
    fs.mkdirSync(cfgDir, { recursive: true });
    fs.writeFileSync(spkFile, JSON.stringify({ updatedAt: new Date().toISOString(), speakers: [...byIp.values()] }, null, 2));
  } catch (err) {
    console.warn('[AudioPlayer] Could not persist discovered speakers:', err.message);
  }
}

ipcMain.handle('audio:discover-speakers', async (_evt, opts = {}) => {
  try {
    if (opts?.scanLan !== false) {
      const found = await castService.scanSubnet();
      persistDiscoveredSpeakersToConfig(found);
      if (smartSpeakerVolLib) {
        return await smartSpeakerVolLib.listSmartSpeakers({
          configDir: mediaLibrary.configDir,
          scanLan: false,
          probeStatus: opts?.probeStatus !== false,
        });
      }
      return found;
    }
    if (smartSpeakerVolLib) {
      return await smartSpeakerVolLib.listSmartSpeakers({
        configDir: mediaLibrary.configDir,
        scanLan: false,
        probeStatus: opts?.probeStatus !== false,
      });
    }
    return await castService.scanSubnet();
  } catch (err) {
    console.error('[AudioPlayer] Error scanning speakers:', err);
    if (smartSpeakerVolLib) {
      return await smartSpeakerVolLib.listSmartSpeakers({
        configDir: mediaLibrary.configDir,
        scanLan: false,
        probeStatus: false,
      }).catch(() => []);
    }
    return [];
  }
});

ipcMain.handle('audio:list-smart-speakers', async (_evt, opts = {}) => {
  try {
    if (smartSpeakerVolLib) {
      return await smartSpeakerVolLib.listSmartSpeakers({
        configDir: mediaLibrary.configDir,
        scanLan: Boolean(opts?.scanLan),
        probeStatus: opts?.probeStatus !== false,
      });
    }
    return await castService.scanSubnet();
  } catch (err) {
    return [];
  }
});

ipcMain.handle('audio:get-speaker-status', async (_evt, ip) => {
  try {
    if (smartSpeakerVolLib) {
      return await smartSpeakerVolLib.getSmartSpeakerStatus(ip, { configDir: mediaLibrary.configDir });
    }
    return await castService.getSpeakerStatus(ip);
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('audio:set-speaker-volume', async (_evt, payload = {}) => {
  try {
    if (smartSpeakerVolLib) {
      return await smartSpeakerVolLib.setSmartSpeakerVolume({
        ...payload,
        configDir: mediaLibrary.configDir,
        includeTvs: false,
      });
    }
    return await castService.setSpeakerVolume(payload.ip, payload.level, payload.muted);
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('audio:cast-file', async (_evt, { ip, filePath, metadata }) => {
  try {
    let streamUrl;
    if (fs.existsSync(filePath)) {
      if (filePath.startsWith(cloud.CACHE_ROOT + path.sep)) {
        cloud.touchCacheFile(filePath);
      }
      streamUrl = castService.registerFile(filePath);
    } else {
      // Check if it's a cloud or RobOS Media Service track that should be streamed on demand
      const remoteTrack = mediaLibrary.tracks.find(t => t.filePath === filePath && (t.cloud || t.mediaService));
      if (!remoteTrack) throw new Error('File does not exist: ' + filePath);
      streamUrl = remoteTrack.cloud
        ? castService.getCloudStreamUrl(remoteTrack.id, true)
        : (remoteTrack.mediaService?.streamUrl || remoteTrack.src);
    }
    const meta = { ...(metadata || {}), contentType: (metadata && metadata.contentType) || (fs.existsSync(filePath) ? sniffAudioType(filePath) : audioMimeType(filePath)) };
    return await castService.castMediaUrl(ip, streamUrl, meta, (status) => {
      if (mainWindow && !mainWindow.isDestroyed()) {
        mainWindow.webContents.send('audio:speaker-status-change', { ip, status });
      }
    });
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

// Downloads the next cloud song into the cache while the current one plays, so
// the change of song doesn't wait for it (a cache miss downloads the whole file).
ipcMain.handle('audio:prefetch-track', async (_evt, filePath) => {
  const track = filePath && mediaLibrary.tracks.find(t => t.filePath === filePath && t.cloud);
  if (!track) return { ok: false };
  if (cloud.isTrackCached(track.filePath, track.cloud.size)) return { ok: true, cached: true };
  try {
    await cloud.ensureTrackCached(track.cloud);
    track.cloud.cached = true;
    cloudTagQueue.add([track]);
    return { ok: true, cached: true };
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('audio:cast-url', async (_evt, { ip, url, metadata }) => {
  try {
    return await castService.castMediaUrl(ip, url, metadata, (status) => {
      if (mainWindow && !mainWindow.isDestroyed()) {
        mainWindow.webContents.send('audio:speaker-status-change', { ip, status });
      }
    });
  } catch (err) {
    return { ok: false, error: err.message };
  }
});


ipcMain.handle('audio:play-test-chime', async (_evt, ip) => {
  try {
    return await castService.playTestChime(ip);
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('audio:cast-pause', async (_evt, ip) => {
  return castService.pausePlayback(ip);
});

ipcMain.handle('audio:cast-resume', async (_evt, ip) => {
  return castService.resumePlayback(ip);
});

ipcMain.handle('audio:cast-seek', async (_evt, { ip, seconds } = {}) => {
  if (!ip || ip === 'all') {
    const results = await Promise.all([...castService.activeConnections.keys()].map(i => castService.seekPlayback(i, seconds)));
    return { ok: results.some(r => r.ok) };
  }
  return castService.seekPlayback(ip, seconds);
});

ipcMain.handle('audio:cast-stop', async (_evt, ip) => {
  const res = await castService.stopPlayback(ip);
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('audio:speaker-playback-stopped', { ip });
  }
  return res;
});

ipcMain.handle('audio:cast-stop-all', async () => {
  const res = await castService.stopAllPlayback();
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('audio:speaker-playback-stopped', { all: true });
  }
  return res;
});

ipcMain.handle('audio:open-file-dialog', async () => {
  if (!mainWindow) return { canceled: true };
  const res = await dialog.showOpenDialog(mainWindow, {
    title: 'Select Audio Files',
    properties: ['openFile', 'multiSelections'],
    filters: [
      { name: 'Audio Files', extensions: ['mp3', 'wav', 'ogg', 'flac', 'aac', 'm4a'] },
      { name: 'All Files', extensions: ['*'] }
    ]
  });

  if (res.canceled || !res.filePaths.length) {
    return { canceled: true, tracks: [] };
  }

  const tracks = res.filePaths.map(p => {
    const filename = path.basename(p);
    return {
      id: `trk_${crypto.createHash('sha1').update(p).digest('hex').slice(0, 16)}`,
      title: path.parse(filename).name,
      artist: 'Local File',
      album: 'Local Files',
      filePath: p,
      src: pathToFileURL(p).href
    };
  });

  return { canceled: false, tracks };
});

ipcMain.handle('audio:ensure-file-accessible', async (_evt, filePath) => {
  if (filePath && filePath.startsWith(cloud.CACHE_ROOT + path.sep) && fs.existsSync(filePath)) {
    cloud.touchCacheFile(filePath);
    return true;
  }
  const remoteTrack = mediaLibrary.tracks.find(t => t.filePath === filePath && (t.cloud || t.mediaService));
  if (remoteTrack) return true; // Will be streamed on demand via /cloud-stream/:trackId or RobOS Media Service
  return ensureFileAccessible(filePath);
});

ipcMain.handle('audio:get-library', async () => {
  refreshCloudTrackUrls();
  return mediaLibrary.getLibrary();
});

ipcMain.handle('audio:select-library-folder', async () => {
  if (!mainWindow) return { canceled: true };
  const res = await dialog.showOpenDialog(mainWindow, {
    title: 'Select Music Folder(s)',
    buttonLabel: 'Add Folder',
    properties: ['openDirectory', 'multiSelections', 'dontAddToRecent']
  });

  if (res.canceled || !res.filePaths.length) {
    return { canceled: true };
  }

  // Launch background scan worker off the main thread
  mediaLibrary.scanFoldersInBackground(res.filePaths, scanUpdates());

  return {
    canceled: false,
    started: true,
    folders: res.filePaths
  };
});

ipcMain.handle('audio:scan-folders', async (_evt, folders) => {
  if (!Array.isArray(folders) || !folders.length) return { canceled: true };
  mediaLibrary.scanFoldersInBackground(folders, scanUpdates());
  return { started: true, folders };
});

ipcMain.handle('audio:cancel-scan', async () => {
  const canceled = mediaLibrary.cancelScan();
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('audio:library-scan-canceled');
  }
  return { canceled };
});

async function indexLocalFiles(files) {
  const quickTracks = [];
  for (const f of files) {
    try {
      const track = await mediaLibrary.parseTrack(f);
      quickTracks.push(track);
    } catch {}
  }
  mediaLibrary.mergeTracks(quickTracks);
  return quickTracks;
}

ipcMain.handle('audio:import-paths', async (_evt, targetPaths) => {
  if (!Array.isArray(targetPaths) || !targetPaths.length) return { canceled: true, tracks: [] };
  
  const files = [];
  const dirs = [];
  for (const p of targetPaths) {
    try {
      if (fs.existsSync(p)) {
        const stat = fs.statSync(p);
        if (stat.isDirectory()) dirs.push(p);
        else if (stat.isFile()) files.push(p);
      }
    } catch {}
  }

  const quickTracks = await indexLocalFiles(files);

  if (dirs.length > 0) {
    mediaLibrary.scanFoldersInBackground(dirs, scanUpdates());
  }

  return {
    tracks: quickTracks,
    scanningDirs: dirs.length > 0,
    dirs,
    library: mediaLibrary.getLibrary()
  };
});

async function enrichRecordedAudio(track) {
  // The source tags take precedence. Only use MusicBrainz when both identifying
  // tags are available and the matched recording has the same title and artist.
  if (!track.artist || track.artist === 'Unknown Artist' || track.album !== 'Unknown Album') return;
  try {
    const metadata = await aiMetadata.lookupMusicBrainz(track);
    const normalize = (value) => String(value || '').normalize('NFKC').trim().toLowerCase();
    if (!metadata?.album || normalize(metadata.title) !== normalize(track.title)
      || normalize(metadata.artist) !== normalize(track.artist)
      || !metadata.duration || !track.duration || Math.abs(metadata.duration - track.duration) > 5) return;
    if (mediaLibrary.tracks.find((item) => item.id === track.id) !== track) return;
    mediaLibrary.mergeTracks([{
      ...track, album: metadata.album, albumArtist: track.albumArtist || metadata.albumArtist,
      year: track.year || metadata.year, genre: track.genre || metadata.genre,
      trackNumber: track.trackNumber || metadata.trackNumber,
    }]);
    sendToWindow('audio:library-scan-batch', { library: mediaLibrary.getLibrary() });
  } catch (err) {
    console.warn('[AudioPlayer] Recording metadata lookup failed:', err.message);
  }
}

const mediaRecorder = requireShared('robos-lib/media-recorder');
mediaRecorder?.registerMediaRecorder({
  app, ipcMain, clipboard, shell, getWindow: () => mainWindow,
  kind: 'audio',
  directory: path.join(mediaLibrary.configDir, 'audio-player', 'recordings'),
  async index(file) {
    const [track] = await indexLocalFiles([file]);
    if (!track) throw new Error('The recording could not be indexed.');
    sendToWindow('audio:library-scan-batch', { library: mediaLibrary.getLibrary() });
    enrichRecordedAudio(track);
    return track;
  },
});

// ── Managed library folders (local + cloud) ────────────────────────────────

// Only attach the (potentially huge) library when the call changed tracks.
function folderState({ withLibrary = false } = {}) {
  const state = { folders: libraryFolders.list() };
  if (withLibrary) state.library = mediaLibrary.getLibrary();
  return state;
}

function scanLocalFolders(folders) {
  const paths = folders.filter(f => f.kind === 'local' && fs.existsSync(f.path)).map(f => f.path);
  if (!paths.length) return;
  mediaLibrary.scanFoldersInBackground(paths, scanUpdates({
    onDone: () => { folders.forEach(f => f.kind === 'local' && libraryFolders.markSynced(f.id)); applyHistoryFromOtherComputers(); },
  }));
}

async function syncCloudFolders(folders) {
  const results = [];
  for (const f of folders.filter(x => x.kind === 'cloud')) {
    try {
      results.push({ id: f.id, ...(await libraryFolders.syncCloud(f.id, (p) => sendToWindow('audio:cloud-progress', { ...p, folder: f.label }))) });
    } catch (err) {
      f.syncError = err.message;
      results.push({ id: f.id, error: err.message });
    }
  }
  for (const f of folders.filter(x => x.kind === 'media-service')) {
    try {
      results.push({ id: f.id, ...(await libraryFolders.syncMediaService(f.id, (p) => sendToWindow('audio:cloud-progress', { ...p, folder: f.label }))) });
    } catch (err) {
      f.syncError = err.message;
      results.push({ id: f.id, error: err.message });
    }
  }
  readCloudTagsInBackground();
  applyHistoryFromOtherComputers();
  return results;
}

ipcMain.handle('audio:folders-list', async () => folderState());

ipcMain.handle('audio:folders-set-enabled', async (_evt, { id, enabled }) => {
  try {
    const folder = libraryFolders.setEnabled(id, enabled);
    const results = enabled ? await syncCloudFolders([folder]) : [];
    if (enabled) scanLocalFolders([folder]);
    const failed = results.find(r => r.error);
    return { ok: !failed, error: failed?.error, ...folderState({ withLibrary: true }) };
  } catch (err) { return { ok: false, error: err.message, ...folderState() }; }
});

ipcMain.handle('audio:folders-add-local', async () => {
  if (!mainWindow) return { canceled: true };
  const res = await dialog.showOpenDialog(mainWindow, {
    title: 'Add Music Folder(s) to Library',
    buttonLabel: 'Add Folder',
    properties: ['openDirectory', 'multiSelections', 'dontAddToRecent'],
  });
  if (res.canceled || !res.filePaths.length) return { canceled: true };
  const added = res.filePaths.map(p => libraryFolders.add({ kind: 'local', path: p }));
  scanLocalFolders(added);
  return { canceled: false, ...folderState() };
});

ipcMain.handle('audio:folders-add-cloud', async (_evt, { connectionId, path: remotePath, label }) => {
  try {
    const folder = libraryFolders.add({ kind: 'cloud', connectionId, path: remotePath, label });
    const [result] = await syncCloudFolders([folder]);
    if (result && result.error) return { ok: false, error: result.error, ...folderState({ withLibrary: true }) };
    return { ok: true, ...result, ...folderState({ withLibrary: true }) };
  } catch (err) {
    return { ok: false, error: err.message, ...folderState() };
  }
});

ipcMain.handle('audio:media-services-list', async () => {
  try {
    if (!mediaServiceClientLib) return { ok: true, servers: [] };
    return await mediaServiceClientLib.listMediaServers();
  } catch (err) {
    return { ok: false, error: err.message, servers: [] };
  }
});

ipcMain.handle('audio:media-services-discover', async () => {
  try {
    if (!mediaServiceClientLib) return { ok: true, servers: [] };
    return await mediaServiceClientLib.discoverMediaServersOnLan();
  } catch (err) {
    return { ok: false, error: err.message, servers: [] };
  }
});

ipcMain.handle('audio:folders-add-media-service', async (_evt, { endpoint, label } = {}) => {
  try {
    const rawEndpoint = String(endpoint || '').trim();
    if (!rawEndpoint) throw new Error('Enter a RobOS Media Server URL or IP address');
    if (mediaServiceClientLib) {
      await mediaServiceClientLib.saveMediaServer({ url: rawEndpoint, name: label || undefined }, { syncNow: false });
    }
    const folder = libraryFolders.add({ kind: 'media-service', endpoint: rawEndpoint, label });
    const [result] = await syncCloudFolders([folder]);
    if (mediaSync) mediaSync.notifyLocalChange();
    if (result && result.error) return { ok: false, error: result.error, ...folderState({ withLibrary: true }) };
    return { ok: true, ...result, ...folderState({ withLibrary: true }) };
  } catch (err) {
    return { ok: false, error: err.message, ...folderState() };
  }
});

ipcMain.handle('audio:folders-rescan', async (_evt, id) => {
  const targets = id ? [libraryFolders.get(id)].filter(Boolean) : libraryFolders.folders.filter(f => f.syncEnabled !== false);
  scanLocalFolders(targets);
  const results = await syncCloudFolders(targets);
  const failed = results.filter(r => r.error);
  return { ok: !failed.length, error: failed.map(r => r.error).join('; ') || undefined, ...folderState({ withLibrary: true }) };
});

ipcMain.handle('audio:folders-rename', async (_evt, { id, label }) => {
  libraryFolders.rename(id, label);
  return folderState();
});

ipcMain.handle('audio:folders-remove', async (_evt, { id, removeTracks }) => {
  libraryFolders.remove(id, !!removeTracks);
  return folderState({ withLibrary: !!removeTracks });
});

ipcMain.handle('audio:get-lyrics', async (_evt, track) => lyrics.getLyrics(track));

// ── AI playlists & Virtual DJ (RobOS agent + RobOS voice) ──────────────────

// The agent, model and effort come from <robos-agent-selector> (the RobOS provider
// catalog, same as PR Review), never from a fixed default.
const agentProviders = requireShared('robos-agent-client/providers');
const agentOneShot = requireShared('robos-agent-client/one-shot');
const aiJson = requireShared('robos-lib/ai-json');
const quickAsk = requireShared('robos-lib/quick-ask');
const skillCatalog = requireShared('robos-lib/skill-catalog');
if (quickAsk && typeof quickAsk.registerQuickAskIPC === 'function') {
  try { quickAsk.registerQuickAskIPC(ipcMain); } catch {}
}

ipcMain.handle('robos-skills-list', async () => {
  try {
    return skillCatalog && typeof skillCatalog.listSkills === 'function' ? skillCatalog.listSkills() : [];
  } catch {
    return [];
  }
});

ipcMain.handle('ap-list-path', async (_evt, prefix = '') => {
  try {
    const home = os.homedir();
    const expanded = String(prefix || '').replace(/^~/, home);
    const isDir = expanded.endsWith('/');
    const dir = isDir ? expanded : path.dirname(expanded);
    const partial = isDir ? '' : path.basename(expanded);
    if (!fs.existsSync(dir)) return { ok: true, items: [] };
    const entries = fs.readdirSync(dir, { withFileTypes: true });
    const items = entries
      .filter(e => !partial || e.name.toLowerCase().startsWith(partial.toLowerCase()))
      .slice(0, 12)
      .map(e => ({
        name: e.name + (e.isDirectory() ? '/' : ''),
        path: path.join(dir, e.name) + (e.isDirectory() ? '/' : ''),
      }));
    return { ok: true, items };
  } catch (err) {
    return { ok: false, items: [], error: err.message };
  }
});

let ttsEngine = null;
function getTtsEngine() {
  if (!ttsEngine) {
    const mod = requireShared('voice-prompt/lib/tts-engine');
    if (mod && mod.TTSEngine) ttsEngine = new mod.TTSEngine();
  }
  return ttsEngine;
}

const AGENT_MISSING = 'RobOS agent tools are not installed (robos-agent-client). Install RobOS or set ROBOS_LIB_PATH.';

function agentAsk(agent) {
  const { provider, model = '', effort = '' } = agent || {};
  return (prompt) => agentOneShot.ask({ provider, model, effort, prompt, timeoutMs: 240000 });
}

ipcMain.handle('audio:agent-providers', async (_evt, options) => {
  if (!agentProviders) return [];
  return agentProviders.options({ refresh: options?.refresh === true });
});

ipcMain.handle('audio:ai-playlist-generate', async (_evt, { request, count, dj, agent } = {}) => {
  if (!agentOneShot) return { ok: false, error: AGENT_MISSING };
  if (!agent || !agent.provider) return { ok: false, error: 'Choose an AI agent.' };
  try {
    return await aiPlaylist.generateAiPlaylist(
      { tracks: mediaLibrary.tracks, request, count, dj },
      {
        ask: agentAsk(agent),
        parseJson: aiJson && aiJson.parseAIJson,
        onProgress: (p) => sendToWindow('audio:ai-progress', p),
      }
    );
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('audio:ai-fix-metadata-preview', async (_evt, { trackIds, scope = 'selected', prompt, agent, enableOpenLookup = true } = {}) => {
  if (!agentOneShot) return { ok: false, error: AGENT_MISSING };
  if (!agent || !agent.provider) return { ok: false, error: 'Choose an AI agent.' };
  try {
    let targetTracks = [];
    if (Array.isArray(trackIds) && trackIds.length > 0) {
      const idSet = new Set(trackIds);
      targetTracks = mediaLibrary.tracks.filter(t => idSet.has(t.id));
    } else if (scope === 'missing') {
      targetTracks = mediaLibrary.tracks.filter(t => aiMetadata.trackNeedsMetadataFix(t));
    } else {
      targetTracks = mediaLibrary.tracks.slice(0, 40);
    }

    if (!targetTracks.length) {
      return { ok: false, error: 'No tracks matched the selected scope.' };
    }

    const ask = agentAsk(agent);
    return await aiMetadata.previewAiMetadataFixes({
      tracks: targetTracks,
      prompt: prompt || aiMetadata.DEFAULT_FIX_METADATA_PROMPT,
      providerId: agent.provider,
      mediaLibrary,
      enableOpenLookup: enableOpenLookup !== false,
      onProgress: (p) => sendToWindow('audio:ai-progress', p),
      askFn: async (fullPrompt) => {
        const text = await ask(fullPrompt);
        return { ok: true, text: typeof text === 'string' ? text : (text && text.text) || '', providerId: agent.provider };
      },
    });
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('audio:ai-fix-metadata-apply', async (_evt, { fixes, writeFiles = false } = {}) => {
  try {
    return await aiMetadata.applyAiMetadataFixes({
      fixes: Array.isArray(fixes) ? fixes : [],
      writeFiles: !!writeFiles,
      mediaLibrary,
    });
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('audio:dj-lines', async (_evt, { persona, upcoming, agent } = {}) => {
  if (!agentOneShot) return { ok: false, error: AGENT_MISSING, lines: {} };
  if (!agent || !agent.provider) return { ok: false, error: 'Choose an AI agent in the Virtual DJ settings.', lines: {} };
  try {
    return await aiPlaylist.generateDjLines({ persona, upcoming }, { ask: agentAsk(agent), parseJson: aiJson && aiJson.parseAIJson });
  } catch (err) {
    return { ok: false, error: err.message, lines: {} };
  }
});

ipcMain.handle('audio:dj-voices', async () => {
  const tts = getTtsEngine();
  if (!tts) return { ok: false, voices: {} };
  try {
    return { ok: true, voices: await tts.listVoices() };
  } catch (err) {
    return { ok: false, error: err.message, voices: {} };
  }
});

// The voice the user set up in RobOS Voice ("engine:voiceId"), tried when the DJ's
// own voice can't be produced.
function robosVoicePref() {
  try {
    const file = process.env.ROBOS_VOICE_PREFS_FILE || path.join(os.homedir(), '.config', 'robos', 'voice-prompt-prefs.json');
    const tts = (JSON.parse(fs.readFileSync(file, 'utf8')) || {}).tts || {};
    return tts.engine ? `${tts.engine}:${tts.voice || ''}` : '';
  } catch { return ''; }
}

// DJ lines are rendered to a loud, level MP3 used both here and on speakers:
// - voice engines write quiet audio (and WAV, sometimes float, which speakers may
//   refuse; the voice cache also stores MP3s under .wav names);
// - a speaker plays the line at the music's volume, so its level must be in the file.
// The line is normalised to typical music loudness (-14 LUFS), then `level` (% of
// that; 100 = as loud as the music) is applied, with a limiter against clipping.
const DJ_LEVEL_DEFAULT = 150;
const djClipDir = path.join(os.tmpdir(), 'robos-dj-clips');
function djClip(filePath, level = DJ_LEVEL_DEFAULT) {
  const pct = Math.max(25, Math.min(300, Number(level) || DJ_LEVEL_DEFAULT));
  const gainDb = (20 * Math.log10(pct / 100)).toFixed(2);
  return new Promise((resolve) => {
    try {
      fs.mkdirSync(djClipDir, { recursive: true });
      const key = `${filePath}:${fs.statSync(filePath).mtimeMs}:${pct}`;
      const out = path.join(djClipDir, `${crypto.createHash('md5').update(key).digest('hex').slice(0, 16)}.mp3`);
      if (fs.existsSync(out) && fs.statSync(out).size > 0) return resolve(out);
      const filter = `loudnorm=I=-14:TP=-1.5:LRA=11,volume=${gainDb}dB,alimiter=limit=0.97:level=false`;
      const ff = spawn('ffmpeg', ['-y', '-hide_banner', '-loglevel', 'error', '-i', filePath, '-af', filter,
        '-ac', '2', '-ar', '44100', '-codec:a', 'libmp3lame', '-b:a', '160k', out], { stdio: 'ignore' });
      ff.on('error', () => resolve(filePath));
      ff.on('close', (code) => resolve(code === 0 && fs.existsSync(out) ? out : filePath));
    } catch { resolve(filePath); }
  });
}

// Start the voice engine (Kokoro loads its model in the background) before the
// first line is needed.
ipcMain.handle('audio:dj-warmup', async () => ({ ok: !!getTtsEngine() }));

// Renders a DJ line to an audio file. `voice` is "engine:voiceId" from audio:dj-voices.
ipcMain.handle('audio:dj-synthesize', async (_evt, { text, voice, level } = {}) => {
  const tts = getTtsEngine();
  if (!tts) return { ok: false, error: 'RobOS voice (voice-prompt) is not installed.' };
  const attempts = [String(voice || ''), robosVoicePref()].filter((v, i, a) => a.indexOf(v) === i);
  const problems = [];
  for (const choice of attempts) {
    try {
      const [engine, ...rest] = choice.split(':');
      const opts = engine ? { engine, voice: rest.join(':') || undefined, kokoroTimeoutMs: 60000 } : { kokoroTimeoutMs: 60000 };
      const res = await tts.synthesize(String(text || ''), opts);
      // The engine's last resort is a second of silence; treat that as "no voice".
      if (res && res.ok && res.engine !== 'fallback') {
        const clip = await djClip(res.filePath, level);
        return { ok: true, filePath: clip, castPath: clip, sourcePath: res.filePath, durationMs: res.durationMs, engine: res.engine };
      }
      for (const e of (res && res.errors) || []) problems.push(`${e.engine}: ${String(e.error).split('\n')[0].slice(0, 160)}`);
    } catch (err) {
      problems.push(err.message);
    }
  }
  const unique = [...new Set(problems)];
  return { ok: false, error: `No text-to-speech engine produced audio${unique.length ? ` — ${unique.join('; ')}` : ''}.` };
});

// ── Library browsing: cover art, play statistics, loved tracks ─────────────

async function waitForStreamPort(timeoutMs = 3000) {
  const started = Date.now();
  while (!castService.streamPort && Date.now() - started < timeoutMs) {
    await new Promise(r => setTimeout(r, 50));
  }
  return castService.streamPort;
}

// The renderer loads art over loopback; Cast speakers need the LAN address.
ipcMain.handle('audio:get-art-base', async () => {
  const port = await waitForStreamPort();
  if (!port) return { local: null, cast: null };
  return {
    local: `http://127.0.0.1:${port}/art/`,
    cast: `http://${castService.hostIp}:${port}/art/`,
  };
});

ipcMain.handle('audio:get-track-stats', async () => mediaLibrary.getStats());

ipcMain.handle('audio:record-play', async (_evt, trackId) => mediaLibrary.recordPlay(trackId));

ipcMain.handle('audio:set-loved', async (_evt, { ids, loved }) => mediaLibrary.setLoved(ids, loved));

ipcMain.handle('audio:media-sync-status', async () => controlHandlers.queries['/api/media-sync']());
ipcMain.handle('audio:media-sync-now', async () => controlHandlers.actions['/api/media-sync-now']());

ipcMain.handle('audio:show-in-folder', async (_evt, filePath) => {
  if (!filePath || typeof filePath !== 'string' || !fs.existsSync(filePath)) return { ok: false };
  shell.showItemInFolder(filePath);
  return { ok: true };
});

ipcMain.handle('audio:delete-tracks-from-disk', async (_evt, payload) => {
  try {
    const rawItems = Array.isArray(payload)
      ? payload
      : (Array.isArray(payload?.tracks) ? payload.tracks : (Array.isArray(payload?.trackIds) ? payload.trackIds : []));
    if (!rawItems.length) {
      return { ok: false, error: 'No tracks specified for deletion', deleted: [], deletedIds: [], failed: [] };
    }

    const byId = new Map(mediaLibrary.tracks.map(t => [t.id, t]));
    const targets = [];
    const seen = new Set();
    for (const entry of rawItems) {
      const id = typeof entry === 'string' ? entry : entry?.id;
      const libTrack = id ? byId.get(id) : null;
      const candidate = libTrack || (entry && typeof entry === 'object' ? entry : null);
      if (!candidate) {
        if (id) targets.push({ id, _missingInLibrary: true });
        continue;
      }
      const key = candidate.id || candidate.filePath;
      if (!key || seen.has(key)) continue;
      seen.add(key);
      targets.push({ track: candidate, inLibrary: Boolean(libTrack) });
    }

    const deleted = [];
    const deletedTrackIds = new Set();
    const failed = [];
    const remoteGroups = new Map(); // endpoint -> Map<remoteItemId, track[]>

    for (const item of targets) {
      if (item._missingInLibrary) {
        failed.push({ id: item.id, error: 'Track not found in library' });
        continue;
      }
      const track = item.track;
      if (track.mediaService?.endpoint && track.mediaService?.remoteItemId) {
        const endpoint = mediaServiceClientLib
          ? mediaServiceClientLib.normalizeServerUrl(track.mediaService.endpoint)
          : String(track.mediaService.endpoint).replace(/\/+$/, '');
        if (!remoteGroups.has(endpoint)) remoteGroups.set(endpoint, new Map());
        const group = remoteGroups.get(endpoint);
        const rid = String(track.mediaService.remoteItemId);
        if (!group.has(rid)) group.set(rid, []);
        group.get(rid).push(track);
        continue;
      }

      if (track.cloud || track.peer) {
        failed.push({
          id: track.id,
          title: track.title || track.filePath || track.id,
          error: 'Cloud and peer stream tracks cannot be deleted from local filesystem',
        });
        continue;
      }

      const fp = track.filePath;
      if (!fp || typeof fp !== 'string' || !path.isAbsolute(fp)) {
        failed.push({ id: track.id, title: track.title || track.id, error: 'Track does not have a valid local file path' });
        continue;
      }

      if (!item.inLibrary) {
        const ext = path.extname(fp).toLowerCase();
        const allowedAudioExts = new Set(['.mp3', '.flac', '.wav', '.ogg', '.opus', '.m4a', '.aac', '.wma', '.aiff', '.alac', '.ape', '.webm']);
        if (!allowedAudioExts.has(ext)) {
          failed.push({ id: track.id, title: track.title || fp, error: 'Refusing to delete non-audio file outside library' });
          continue;
        }
      }

      try {
        if (fs.existsSync(fp)) {
          const st = fs.statSync(fp);
          if (!st.isFile()) {
            failed.push({ id: track.id, title: track.title || fp, filePath: fp, error: 'Target path is not a regular file' });
            continue;
          }
          fs.unlinkSync(fp);
          if (track.id) deletedTrackIds.add(track.id);
          deleted.push({ id: track.id, title: track.title || '', filePath: fp, remote: false });
        } else if (item.inLibrary) {
          if (track.id) deletedTrackIds.add(track.id);
          deleted.push({ id: track.id, title: track.title || '', filePath: fp, remote: false, alreadyMissing: true });
        } else {
          failed.push({ id: track.id, title: track.title || fp, filePath: fp, error: 'File does not exist on disk' });
        }
      } catch (err) {
        failed.push({ id: track.id, title: track.title || fp, filePath: fp, error: err.message || String(err) });
      }
    }

    for (const [endpoint, group] of remoteGroups.entries()) {
      const remoteIds = [...group.keys()];
      try {
        if (!mediaServiceClientLib || typeof mediaServiceClientLib.deleteMediaServerItems !== 'function') {
          throw new Error('Media Server client library does not support remote deletion');
        }
        const res = await mediaServiceClientLib.deleteMediaServerItems(endpoint, remoteIds);
        const remoteDeletedSet = new Set(Array.isArray(res?.deletedIds) ? res.deletedIds : (res?.deleted || []).map(d => d.id));
        for (const rid of remoteDeletedSet) {
          for (const t of group.get(rid) || []) {
            if (t.id) deletedTrackIds.add(t.id);
            deleted.push({
              id: t.id,
              title: t.title || '',
              filePath: t.mediaService?.remoteFilePath || endpoint,
              remote: true,
              endpoint,
            });
          }
        }
        for (const f of res?.failed || []) {
          const matched = group.get(String(f.id)) || [];
          if (matched.length) {
            for (const t of matched) {
              failed.push({
                id: t.id,
                title: t.title || f.title || f.id,
                filePath: t.mediaService?.remoteFilePath || f.filePath || endpoint,
                error: f.error || 'Server rejected file deletion',
              });
            }
          } else {
            failed.push({ id: f.id, title: f.title || f.id, error: f.error || 'Server rejected file deletion' });
          }
        }
      } catch (err) {
        for (const tracksForRid of group.values()) {
          for (const t of tracksForRid) {
            failed.push({
              id: t.id,
              title: t.title || t.id,
              filePath: t.mediaService?.remoteFilePath || endpoint,
              error: `Media Server (${endpoint}): ${err.message || String(err)}`,
            });
          }
        }
      }
    }

    if (deletedTrackIds.size > 0) {
      mediaLibrary.removeTracksByIds([...deletedTrackIds]);
      if (mediaSync) mediaSync.notifyLocalChange();
      sendToWindow('audio:playlists-updated', { playlists: mediaLibrary.getPlaylists() });
    }

    return {
      ok: failed.length === 0 && deleted.length > 0,
      deleted,
      deletedIds: [...deletedTrackIds],
      failed,
      library: mediaLibrary.getLibrary(),
      playlists: mediaLibrary.getPlaylists(),
    };
  } catch (err) {
    return { ok: false, error: err.message || String(err), deleted: [], deletedIds: [], failed: [] };
  }
});

// ── RobOS cloud storage (Data Sources FTP / SFTP connections) ───────────────

function sendToWindow(channel, payload) {
  if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send(channel, payload);
}

ipcMain.handle('audio:cloud-connections', async () => {
  const connections = cloud.listConnections();
  return connections.map(c => ({ ...c, folders: c.folders.map(f => ({ ...f,
    cloudKey: libraryFolders.cloudIdentity(c.id, f.remotePath, connections),
  })) }));
});

ipcMain.handle('audio:cloud-list', async (_evt, { id, path: remotePath, forceRefresh }) => {
  try {
    return { ok: true, ...(await cloud.list(id, remotePath, { forceRefresh: !!forceRefresh, strict: !!forceRefresh })) };
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('audio:cloud-import', async (_evt, { id, paths }) => {
  try {
    const descriptors = await cloud.indexCloudAudio(id, paths || [], (p) => sendToWindow('audio:cloud-progress', p));
    const tracks = [];
    const known = new Map(mediaLibrary.tracks.map(t => [t.filePath, t]));
    for (const desc of descriptors) {
      // Re-importing a song whose tags were already read keeps them.
      const had = known.get(desc.localPath);
      if (had && had.cloud && had.cloud.tagsRead) continue;
      try {
        const trackId = mediaLibrary._generateTrackId(desc.localPath);
        const streamUrl = castService.getCloudStreamUrl(trackId, false);
        tracks.push(await mediaLibrary.buildCloudTrack(desc, streamUrl));
      } catch {}
    }
    mediaLibrary.mergeTracks(tracks);
    readCloudTagsInBackground();
    return { ok: true, added: tracks.length, library: mediaLibrary.getLibrary() };
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('audio:cloud-cache-stats', async () => cloud.getCacheStats());

ipcMain.handle('audio:cloud-cache-set-max', async (_evt, maxBytes) => {
  const stats = cloud.setMaxCacheBytes(maxBytes);
  refreshCloudTrackUrls();
  return stats;
});

ipcMain.handle('audio:cloud-cache-clear', async () => {
  const res = cloud.clearCache();
  refreshCloudTrackUrls();
  return res;
});

ipcMain.handle('audio:scan-default-library', async () => {
  const musicDir = path.join(os.homedir(), 'Music');
  if (!fs.existsSync(musicDir)) {
    fs.mkdirSync(musicDir, { recursive: true });
  }
  mediaLibrary.scanFoldersInBackground([musicDir], scanUpdates());
  return { started: true, folder: musicDir };
});

// ── Playlist IPC Handlers ───────────────────────────────────────────────────

ipcMain.handle('audio:get-playlists', async () => {
  return mediaLibrary.getPlaylists();
});

ipcMain.handle('audio:get-playlist', async (_evt, id) => {
  return mediaLibrary.getPlaylist(id);
});

ipcMain.handle('audio:create-playlist', async (_evt, data) => {
  return mediaLibrary.createPlaylist(data || {});
});

ipcMain.handle('audio:update-playlist', async (_evt, { id, updates }) => {
  return mediaLibrary.updatePlaylist(id, updates || {});
});

ipcMain.handle('audio:delete-playlist', async (_evt, id) => {
  return mediaLibrary.deletePlaylist(id);
});

ipcMain.handle('audio:add-tracks-to-playlist', async (_evt, { id, tracks }) => {
  return mediaLibrary.addTracksToPlaylist(id, tracks || []);
});

ipcMain.handle('audio:remove-track-from-playlist', async (_evt, { id, trackIndex }) => {
  return mediaLibrary.removeTrackFromPlaylist(id, trackIndex);
});

ipcMain.handle('audio:reorder-playlist-tracks', async (_evt, { id, fromIndex, toIndex }) => {
  return mediaLibrary.reorderPlaylistTracks(id, fromIndex, toIndex);
});

ipcMain.handle('audio:export-playlist-m3u', async (_evt, id) => {
  if (!mainWindow) return { canceled: true };
  const playlist = mediaLibrary.getPlaylist(id);
  if (!playlist) return { canceled: true, error: 'Playlist not found' };
  const res = await dialog.showSaveDialog(mainWindow, {
    title: 'Export Playlist as M3U',
    defaultPath: `${playlist.name.replace(/[^a-zA-Z0-9_\-\s]/g, '_')}.m3u`,
    filters: [{ name: 'M3U Playlist', extensions: ['m3u', 'm3u8'] }]
  });
  if (res.canceled || !res.filePath) return { canceled: true };
  return mediaLibrary.exportM3u(id, res.filePath);
});

ipcMain.handle('audio:import-playlist-m3u', async () => {
  if (!mainWindow) return { canceled: true };
  const res = await dialog.showOpenDialog(mainWindow, {
    title: 'Import M3U Playlist',
    properties: ['openFile'],
    filters: [{ name: 'M3U Playlists', extensions: ['m3u', 'm3u8'] }]
  });
  if (res.canceled || !res.filePaths.length) return { canceled: true };
  const playlist = await mediaLibrary.importM3u(res.filePaths[0]);
  return { canceled: false, playlist };
});



