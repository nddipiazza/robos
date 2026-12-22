'use strict';

/**
 * Shared RobOS Smart Speaker & Smart TV Volume Controller
 *
 * Used by:
 *   - RobOS Audio Player (`packages/audio-player`)
 *   - RobOS Movie Player (`packages/movie-player`)
 *   - RobOS eReader / Book Player (`packages/ereader` desktop + `:19236` server)
 *   - RobOS Media Server Web Theater Players (`packages/media-server` `:19234`)
 *
 * Supports:
 *   1. Google Cast Smart Speakers & Google TVs (`castv2-client` TCP :8009, 0–100% + Mute)
 *   2. ESPHome Native Smart Speakers (e.g. Home Assistant Voice PE TCP :6053, 0–100% + Mute)
 *   3. Roku OS Smart TVs (ECP HTTP :8060 `VolumeUp`, `VolumeDown`, `VolumeMute`)
 */

const fs = require('node:fs');
const os = require('node:os');
const net = require('node:net');
const path = require('node:path');
const http = require('node:http');

function resolveConfigDir(configDir) {
  return configDir || process.env.ROBOS_CONFIG_DIR || path.join(process.env.HOME || os.homedir(), '.config', 'robos');
}

function readJsonSafe(filePath, fallback) {
  try {
    if (fs.existsSync(filePath)) {
      return JSON.parse(fs.readFileSync(filePath, 'utf8'));
    }
  } catch {}
  return fallback;
}

function writeJsonAtomic(filePath, data) {
  try {
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    const tmp = `${filePath}.${process.pid}.${Math.random().toString(36).slice(2, 6)}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(data, null, 2), 'utf8');
    fs.renameSync(tmp, filePath);
  } catch {}
}

let _cachedCastClientCtor = undefined;
function getCastClientCtor() {
  if (_cachedCastClientCtor !== undefined) return _cachedCastClientCtor;
  const candidates = [
    'castv2-client',
    path.resolve(__dirname, '..', 'audio-player', 'node_modules', 'castv2-client'),
    path.resolve(__dirname, '..', 'movie-player', 'node_modules', 'castv2-client'),
    path.resolve(__dirname, '..', 'home-speaker', 'node_modules', 'castv2-client'),
    '/usr/local/share/robos/audio-player/node_modules/castv2-client',
    '/usr/local/share/robos/movie-player/node_modules/castv2-client',
  ];
  for (const modPath of candidates) {
    try {
      const mod = require(modPath);
      if (mod && typeof mod.Client === 'function') {
        _cachedCastClientCtor = mod.Client;
        return _cachedCastClientCtor;
      }
    } catch {}
  }
  _cachedCastClientCtor = null;
  return null;
}

let _esphomeInstance = undefined;
function getEspHomeService() {
  if (_esphomeInstance !== undefined) return _esphomeInstance;
  const candidates = [
    path.resolve(__dirname, '..', 'home-speaker', 'lib', 'esphome-voice-service'),
    '/usr/local/share/robos/home-speaker/lib/esphome-voice-service',
  ];
  for (const p of candidates) {
    try {
      const mod = require(p);
      if (mod && typeof mod.EspHomeVoiceService === 'function') {
        _esphomeInstance = new mod.EspHomeVoiceService();
        return _esphomeInstance;
      }
    } catch {}
  }
  _esphomeInstance = null;
  return null;
}

function getCastStatusRaw(ip, timeoutMs = 2000) {
  const Client = getCastClientCtor();
  if (!Client) return Promise.reject(new Error('castv2-client module is not installed'));

  return new Promise((resolve, reject) => {
    const client = new Client();
    let settled = false;
    const finish = (err, val) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      try { client.close(); } catch {}
      if (err) reject(err);
      else resolve(val);
    };
    const timer = setTimeout(() => finish(new Error(`Timed out querying Cast speaker ${ip}`)), timeoutMs);
    client.on('error', (err) => finish(err));
    try {
      client.connect(ip, () => {
        client.getStatus((err, status) => {
          if (err) return finish(err);
          finish(null, {
            ip,
            volume: typeof status?.volume?.level === 'number' ? status.volume.level : 0.65,
            muted: Boolean(status?.volume?.muted),
          });
        });
      });
    } catch (err) {
      finish(err);
    }
  });
}

function setCastVolumeRaw(ip, level, muted, timeoutMs = 2500) {
  const Client = getCastClientCtor();
  if (!Client) return Promise.reject(new Error('castv2-client module is not installed'));

  return new Promise((resolve, reject) => {
    const client = new Client();
    let settled = false;
    const finish = (err, val) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      try { client.close(); } catch {}
      if (err) reject(err);
      else resolve(val);
    };
    const timer = setTimeout(() => finish(new Error(`Timed out updating volume on Cast speaker ${ip}`)), timeoutMs);
    client.on('error', (err) => finish(err));
    try {
      client.connect(ip, () => {
        const opts = {};
        if (typeof level === 'number' && Number.isFinite(level)) {
          opts.level = Math.max(0, Math.min(1, level));
        }
        if (typeof muted === 'boolean') {
          opts.muted = muted;
        }
        if (opts.level === undefined && opts.muted === undefined) {
          return finish(new Error('No volume level or mute state provided'));
        }
        client.setVolume(opts, (err, vol) => {
          if (err) return finish(err);
          finish(null, {
            level: typeof vol?.level === 'number' ? vol.level : opts.level,
            muted: typeof vol?.muted === 'boolean' ? vol.muted : opts.muted,
          });
        });
      });
    } catch (err) {
      finish(err);
    }
  });
}

function sendRokuEcpKeyRaw(ip, keyName, port = 8060, timeoutMs = 2000) {
  return new Promise((resolve, reject) => {
    const req = http.request({
      hostname: ip,
      port: port || 8060,
      path: `/keypress/${encodeURIComponent(keyName)}`,
      method: 'POST',
      headers: { 'Content-Length': 0 },
      timeout: timeoutMs,
    }, (res) => {
      res.resume();
      if (res.statusCode && res.statusCode >= 400) {
        return reject(new Error(`Roku ECP HTTP ${res.statusCode}`));
      }
      resolve({ ok: true, keyName });
    });
    req.on('timeout', () => { req.destroy(); reject(new Error(`Timed out reaching Roku TV at ${ip}:${port}`)); });
    req.on('error', reject);
    req.end();
  });
}

function probeTcpOpen(ip, port, timeoutMs = 450) {
  return new Promise((resolve) => {
    const sock = new net.Socket();
    let done = false;
    const finish = (open) => {
      if (done) return;
      done = true;
      sock.destroy();
      resolve(open);
    };
    sock.setTimeout(timeoutMs);
    sock.once('connect', () => finish(true));
    sock.once('timeout', () => finish(false));
    sock.once('error', () => finish(false));
    sock.connect(port, ip);
  });
}

function queryEurekaInfo(ip, timeoutMs = 1100) {
  return new Promise((resolve) => {
    const req = http.get(`http://${ip}:8008/setup/eureka_info?params=name,device_info`, { timeout: timeoutMs }, (res) => {
      let raw = '';
      res.on('data', c => { raw += c; });
      res.on('end', () => {
        try {
          const d = JSON.parse(raw);
          resolve({
            name: d.name || d.device_info?.legal_name || `Google Cast Speaker (${ip})`,
            model: d.device_info?.model_name || 'Google Cast Speaker',
          });
        } catch {
          resolve(null);
        }
      });
    });
    req.on('error', () => resolve(null));
    req.on('timeout', () => { req.destroy(); resolve(null); });
  });
}

async function scanCastSubnetRaw() {
  const ifaces = os.networkInterfaces();
  const prefixes = new Set();
  for (const list of Object.values(ifaces)) {
    for (const iface of list || []) {
      if (!iface.internal && iface.family === 'IPv4') {
        const parts = iface.address.split('.');
        if (parts.length === 4) prefixes.add(`${parts[0]}.${parts[1]}.${parts[2]}`);
      }
    }
  }
  const found = [];
  for (const prefix of prefixes) {
    const ips = [];
    for (let i = 1; i <= 254; i++) ips.push(`${prefix}.${i}`);
    const batchSize = 64;
    for (let b = 0; b < ips.length; b += batchSize) {
      const slice = ips.slice(b, b + batchSize);
      const hits = await Promise.all(slice.map(async (ip) => {
        const open = await probeTcpOpen(ip, 8009, 420);
        if (!open) return null;
        const info = await queryEurekaInfo(ip, 1000);
        return {
          ip,
          name: info?.name || `Cast Speaker (${ip})`,
          model: info?.model || 'Google Cast Speaker',
          protocol: 'google-cast',
          online: true,
        };
      }));
      for (const h of hits) {
        if (h) found.push(h);
      }
    }
  }
  return found;
}

function normalizeDeviceRecord(raw, { defaultKind = 'speaker' } = {}) {
  const isRoku = raw.platformId === 'roku-os'
    || raw.protocol === 'roku-ecp'
    || /roku/i.test(String(raw.platformName || raw.model || ''));
  const isEspHome = raw.protocol === 'esphome-native' || Number(raw.port) === 6053;
  const protocol = isRoku
    ? 'roku-ecp'
    : (isEspHome ? 'esphome-native' : (raw.protocol || 'google-cast'));
  const volumeMode = isRoku ? 'step' : 'continuous';
  const vol = typeof raw.volume === 'number' && Number.isFinite(raw.volume)
    ? Math.max(0, Math.min(1, raw.volume))
    : 0.65;
  return {
    ip: raw.ip,
    port: raw.port || (isRoku ? (raw.ports?.ecp || 8060) : (isEspHome ? 6053 : 8009)),
    name: raw.name || `Speaker (${raw.ip})`,
    model: raw.model || (isRoku ? 'Roku Smart TV' : 'Google Cast Speaker'),
    protocol,
    platformId: raw.platformId || null,
    platformName: raw.platformName || null,
    kind: raw.kind || defaultKind,
    volumeMode,
    volume: Number(vol.toFixed(3)),
    volumePct: Math.round(vol * 100),
    muted: Boolean(raw.muted),
    online: raw.online !== false,
    isDefault: Boolean(raw.isDefault),
  };
}

function loadKnownDevices(configDir, { includeTvs = false } = {}) {
  const cfgDir = resolveConfigDir(configDir);
  const spkFile = path.join(cfgDir, 'home-speakers.json');
  const spkDoc = readJsonSafe(spkFile, { speakers: [] });
  const byIp = new Map();

  for (const s of Array.isArray(spkDoc?.speakers) ? spkDoc.speakers : []) {
    if (!s || !s.ip) continue;
    byIp.set(s.ip, normalizeDeviceRecord(s, { defaultKind: 'speaker' }));
  }

  if (includeTvs) {
    const tvDoc = readJsonSafe(path.join(cfgDir, 'tv-studio.json'), { tvs: [] });
    const prefsDoc = readJsonSafe(path.join(cfgDir, 'voice-assistant.json'), {});
    const defaultTvIp = prefsDoc?.defaultSmartTvIp || tvDoc?.defaultTvIp || '';
    for (const tv of Array.isArray(tvDoc?.tvs) ? tvDoc.tvs : []) {
      if (!tv || !tv.ip) continue;
      // Only include TVs with network volume control (Google Cast or Roku OS) unless already known
      const hasCast = tv.platformId === 'android-tv' || Boolean(tv.ports?.cast);
      const hasRoku = tv.platformId === 'roku-os' || Boolean(tv.ports?.ecp);
      if (!hasCast && !hasRoku && !byIp.has(tv.ip)) continue;
      const prev = byIp.get(tv.ip);
      // Avoid overwriting an ESPHome device that happens to share a mock IP in tv-studio.json
      if (prev && prev.protocol === 'esphome-native' && !hasCast && !hasRoku) continue;
      byIp.set(tv.ip, normalizeDeviceRecord({
        ...(prev || {}),
        ...tv,
        protocol: hasRoku ? 'roku-ecp' : 'google-cast',
        kind: 'tv',
        isDefault: tv.ip === defaultTvIp || Boolean(tv.isDefault),
      }, { defaultKind: 'tv' }));
    }
  }

  return { cfgDir, spkFile, spkDoc, devices: [...byIp.values()] };
}

function persistSpeakerVolumeInCache(configDir, updatesByIp) {
  if (!updatesByIp || updatesByIp.size === 0) return;
  const cfgDir = resolveConfigDir(configDir);
  const spkFile = path.join(cfgDir, 'home-speakers.json');
  const spkDoc = readJsonSafe(spkFile, { speakers: [] });
  const list = Array.isArray(spkDoc?.speakers) ? spkDoc.speakers.slice() : [];
  let changed = false;

  for (const [ip, patch] of updatesByIp.entries()) {
    const idx = list.findIndex(s => s && s.ip === ip);
    if (idx >= 0) {
      if (typeof patch.volume === 'number' && list[idx].volume !== patch.volume) {
        list[idx].volume = patch.volume;
        changed = true;
      }
      if (typeof patch.muted === 'boolean' && list[idx].muted !== patch.muted) {
        list[idx].muted = patch.muted;
        changed = true;
      }
      if (typeof patch.online === 'boolean' && list[idx].online !== patch.online) {
        list[idx].online = patch.online;
        changed = true;
      }
    } else if (patch.name) {
      list.push({
        ip,
        name: patch.name,
        model: patch.model || 'Google Cast Speaker',
        protocol: patch.protocol || 'google-cast',
        online: patch.online !== false,
        volume: typeof patch.volume === 'number' ? patch.volume : 0.65,
        muted: Boolean(patch.muted),
        lastSeen: Date.now(),
      });
      changed = true;
    }
  }

  if (changed) {
    writeJsonAtomic(spkFile, {
      ...(spkDoc && typeof spkDoc === 'object' ? spkDoc : {}),
      updatedAt: new Date().toISOString(),
      speakers: list,
    });
  }
}

/**
 * Lists smart speakers (and optionally Smart TVs), optionally probing live hardware
 * volume and mute state so UI sliders reflect real device state.
 */
async function listSmartSpeakers(opts = {}) {
  const {
    configDir,
    includeTvs = false,
    scanLan = false,
    probeStatus = true,
    timeoutMs = 1500,
    transport = null,
  } = opts;

  let { devices } = loadKnownDevices(configDir, { includeTvs });

  if (scanLan) {
    const scanFn = transport?.scanCastSubnet || scanCastSubnetRaw;
    const scanned = await scanFn().catch(() => []);
    const updates = new Map();
    const byIp = new Map(devices.map(d => [d.ip, d]));
    for (const s of scanned) {
      if (!s || !s.ip) continue;
      const prev = byIp.get(s.ip);
      const merged = normalizeDeviceRecord({ ...(prev || {}), ...s }, { defaultKind: prev?.kind || 'speaker' });
      byIp.set(s.ip, merged);
      updates.set(s.ip, merged);
    }
    devices = [...byIp.values()];
    persistSpeakerVolumeInCache(configDir, updates);
  }

  if (probeStatus && devices.length > 0) {
    const getCastFn = transport?.getCastStatus || getCastStatusRaw;
    const updates = new Map();
    await Promise.all(devices.map(async (dev) => {
      if (dev.protocol !== 'google-cast') return;
      try {
        const live = await getCastFn(dev.ip, timeoutMs);
        if (live && typeof live.volume === 'number') {
          dev.volume = Number(Math.max(0, Math.min(1, live.volume)).toFixed(3));
          dev.volumePct = Math.round(dev.volume * 100);
          dev.muted = Boolean(live.muted);
          dev.online = true;
          updates.set(dev.ip, { volume: dev.volume, muted: dev.muted, online: true });
        }
      } catch {}
    }));
    persistSpeakerVolumeInCache(configDir, updates);
  }

  return devices;
}

async function getSmartSpeakerStatus(ip, opts = {}) {
  const { configDir, timeoutMs = 2000, transport = null } = opts;
  const { devices } = loadKnownDevices(configDir, { includeTvs: true });
  const dev = devices.find(d => d.ip === ip) || normalizeDeviceRecord({ ip });

  if (dev.protocol === 'roku-ecp') {
    return { ok: true, ...dev };
  }
  if (dev.protocol === 'esphome-native') {
    return { ok: true, ...dev };
  }

  const getCastFn = transport?.getCastStatus || getCastStatusRaw;
  const live = await getCastFn(ip, timeoutMs);
  const vol = typeof live?.volume === 'number' ? Math.max(0, Math.min(1, live.volume)) : dev.volume;
  const muted = typeof live?.muted === 'boolean' ? live.muted : dev.muted;
  persistSpeakerVolumeInCache(configDir, new Map([[ip, { volume: Number(vol.toFixed(3)), muted, online: true }]]));
  return {
    ok: true,
    ...dev,
    volume: Number(vol.toFixed(3)),
    volumePct: Math.round(vol * 100),
    muted,
  };
}

/**
 * Adjusts volume or mute state on a single smart speaker / Smart TV or `'all'` speakers.
 */
async function setSmartSpeakerVolume(payload = {}) {
  const {
    ip,
    level,
    volumePct,
    delta,
    action,
    muted,
    steps,
    configDir,
    includeTvs = true,
    timeoutMs = 2500,
    transport = null,
  } = payload;

  if (!ip) throw new Error('Target speaker IP (or "all") is required');

  const { devices } = loadKnownDevices(configDir, { includeTvs });
  const setCastFn = transport?.setCastVolume || setCastVolumeRaw;
  const getCastFn = transport?.getCastStatus || getCastStatusRaw;
  const sendRokuFn = transport?.sendRokuKey || sendRokuEcpKeyRaw;
  const setEspHomeFn = transport?.setEspHomeVolume || (async (targetIp, nextLvl, nextMute, port) => {
    const svc = getEspHomeService();
    if (!svc) throw new Error('ESPHome service unavailable');
    return svc.setVolume(targetIp, nextLvl, nextMute, port);
  });

  const targets = ip === 'all'
    ? devices.filter(d => d.volumeMode === 'continuous' && d.online !== false)
    : [
        devices.find(d => d.ip === ip || d.name?.toLowerCase() === String(ip).toLowerCase())
        || normalizeDeviceRecord({ ip }),
      ];

  if (!targets.length) {
    return { ok: false, error: 'No online smart speakers found to adjust volume' };
  }

  const cacheUpdates = new Map();
  const results = [];

  await Promise.all(targets.map(async (dev) => {
    try {
      if (dev.protocol === 'roku-ecp' || dev.volumeMode === 'step') {
        const port = dev.port || 8060;
        let keyName = null;
        let repeat = 1;
        if (action === 'mute' || action === 'unmute' || typeof muted === 'boolean') {
          keyName = 'VolumeMute';
        } else if (action === 'up' || (typeof delta === 'number' && delta > 0)) {
          keyName = 'VolumeUp';
          repeat = Math.max(1, Math.min(15, Number(steps) || Math.round(Math.abs(delta || 0.05) * 20) || 2));
        } else if (action === 'down' || (typeof delta === 'number' && delta < 0)) {
          keyName = 'VolumeDown';
          repeat = Math.max(1, Math.min(15, Number(steps) || Math.round(Math.abs(delta || 0.05) * 20) || 2));
        } else {
          throw new Error(`${dev.name} uses step volume controls (Vol + / Vol − / Mute)`);
        }
        for (let i = 0; i < repeat; i++) {
          await sendRokuFn(dev.ip, keyName, port, timeoutMs);
        }
        results.push({ ok: true, ip: dev.ip, name: dev.name, volumeMode: 'step', keyName, steps: repeat });
        return;
      }

      let curLevel = typeof dev.volume === 'number' ? dev.volume : 0.65;
      let curMuted = Boolean(dev.muted);

      const needsCurrent = (level === undefined && volumePct === undefined)
        && (action === 'up' || action === 'down' || typeof delta === 'number');
      if (needsCurrent && dev.protocol === 'google-cast') {
        try {
          const live = await getCastFn(dev.ip, Math.min(timeoutMs, 1500));
          if (typeof live?.volume === 'number') curLevel = live.volume;
          if (typeof live?.muted === 'boolean') curMuted = live.muted;
        } catch {}
      }

      let nextLevel = curLevel;
      if (typeof level === 'number' && Number.isFinite(level)) {
        nextLevel = Math.max(0, Math.min(1, level));
      } else if (typeof volumePct === 'number' && Number.isFinite(volumePct)) {
        nextLevel = Math.max(0, Math.min(1, volumePct / 100));
      } else if (typeof delta === 'number' && Number.isFinite(delta)) {
        nextLevel = Math.max(0, Math.min(1, curLevel + delta));
      } else if (action === 'up') {
        nextLevel = Math.max(0, Math.min(1, curLevel + 0.05));
      } else if (action === 'down') {
        nextLevel = Math.max(0, Math.min(1, curLevel - 0.05));
      }

      let nextMuted = curMuted;
      if (action === 'mute') nextMuted = true;
      else if (action === 'unmute') nextMuted = false;
      else if (typeof muted === 'boolean') nextMuted = muted;
      else if (nextLevel > 0 && (action === 'up' || typeof level === 'number' || typeof volumePct === 'number' || (typeof delta === 'number' && delta > 0))) {
        nextMuted = false;
      }

      if (dev.protocol === 'esphome-native') {
        await setEspHomeFn(dev.ip, nextLevel, nextMuted, dev.port || 6053);
      } else {
        const castRes = await setCastFn(dev.ip, nextLevel, nextMuted, timeoutMs);
        if (typeof castRes?.level === 'number') nextLevel = castRes.level;
        if (typeof castRes?.muted === 'boolean') nextMuted = castRes.muted;
      }

      const rounded = Number(Math.max(0, Math.min(1, nextLevel)).toFixed(3));
      cacheUpdates.set(dev.ip, { volume: rounded, muted: Boolean(nextMuted), online: true });
      results.push({
        ok: true,
        ip: dev.ip,
        name: dev.name,
        volumeMode: 'continuous',
        volume: rounded,
        volumePct: Math.round(rounded * 100),
        muted: Boolean(nextMuted),
      });
    } catch (err) {
      results.push({
        ok: false,
        ip: dev.ip,
        name: dev.name,
        error: err.message || String(err),
      });
    }
  }));

  persistSpeakerVolumeInCache(configDir, cacheUpdates);

  const succeeded = results.filter(r => r.ok);
  const failed = results.filter(r => !r.ok);
  const primary = results[0] || {};

  return {
    ok: succeeded.length > 0,
    ip,
    volume: primary.volume,
    volumePct: primary.volumePct,
    muted: primary.muted,
    volumeMode: primary.volumeMode || 'continuous',
    results,
    error: succeeded.length === 0 && failed[0] ? failed[0].error : undefined,
  };
}

module.exports = {
  listSmartSpeakers,
  getSmartSpeakerStatus,
  setSmartSpeakerVolume,
  normalizeDeviceRecord,
};
