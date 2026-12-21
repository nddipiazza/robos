'use strict';

const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

function loadHomeSpeakerServiceClass() {
  const candidates = [
    path.resolve(__dirname, '..', '..', 'home-speaker', 'lib', 'speaker-service'),
    '/usr/local/share/robos/home-speaker/lib/speaker-service',
  ];
  for (const cand of candidates) {
    try {
      const mod = require(cand);
      if (mod && mod.HomeSpeakerService) {
        return mod.HomeSpeakerService;
      }
    } catch {}
  }
  return null;
}

class SmartSpeakerBridge {
  constructor(options = {}) {
    this.configDir = options.configDir || process.env.ROBOS_CONFIG_DIR || path.join(os.homedir(), '.config', 'robos');
    this.service = null;
    this.initError = null;
    this._init();
  }

  _init() {
    const HomeSpeakerService = loadHomeSpeakerServiceClass();
    if (!HomeSpeakerService) {
      this.initError = 'RobOS Home Speaker library not found';
      return;
    }
    try {
      this.service = new HomeSpeakerService();
      // Do not run Home Speaker's own cron scheduler from inside the flight service
      if (this.service.scheduler && typeof this.service.scheduler.stop === 'function') {
        this.service.scheduler.stop();
      }
    } catch (err) {
      this.initError = err.message;
      this.service = null;
    }
  }

  _readFallbackSpeakers() {
    const file = path.join(this.configDir, 'home-speakers.json');
    try {
      if (fs.existsSync(file)) {
        const data = JSON.parse(fs.readFileSync(file, 'utf8'));
        if (Array.isArray(data.speakers)) return data.speakers;
      }
    } catch {}
    return [];
  }

  listSpeakers() {
    if (this.service) {
      // Refresh from disk in case Home Speaker app updated speakers
      if (typeof this.service._loadCache === 'function') {
        try { this.service._loadCache(); } catch {}
      }
      return this.service.getSpeakers();
    }
    return this._readFallbackSpeakers();
  }

  async scanSpeakers() {
    if (!this.service) {
      return {
        ok: false,
        error: this.initError || 'Home Speaker service unavailable',
        speakers: this._readFallbackSpeakers(),
      };
    }
    const speakers = await this.service.scan(2500);
    return { ok: true, speakers };
  }

  async probeSpeakers() {
    if (!this.service) {
      return { ok: false, error: this.initError || 'Home Speaker service unavailable', speakers: this._readFallbackSpeakers() };
    }
    const speakers = await this.service.probeKnownSpeakers(1800);
    return { ok: true, speakers };
  }

  async announce(target, text, options = {}) {
    const cleanText = String(text || '').trim();
    if (!cleanText) {
      return { ok: false, error: 'Announcement text is empty' };
    }
    if (!target) {
      return { ok: false, error: 'No target smart speaker configured' };
    }
    if (!this.service) {
      return { ok: false, error: this.initError || 'Home Speaker service unavailable' };
    }

    let previousVolume = null;
    const isEmergency = Boolean(options.isEmergency);
    const targetVolume = isEmergency
      ? Math.max(95, typeof options.volume === 'number' ? options.volume : 95)
      : typeof options.volume === 'number' && options.volume >= 0 && options.volume <= 100
      ? options.volume
      : null;

    if (isEmergency) {
      try {
        const spk = typeof this.service.getSpeaker === 'function' ? this.service.getSpeaker(target) : null;
        if (spk && typeof spk.volume === 'number' && spk.volume >= 0 && spk.volume <= 1) {
          previousVolume = spk.volume;
        }
      } catch {}
    }

    if (targetVolume !== null) {
      try {
        await this.service.setVolume(target, Math.min(100, Math.max(0, targetVolume)) / 100, false);
      } catch (err) {
        console.warn('[NearbyFlight:Speaker] Volume set skipped:', err.message);
      }
    }

    const res = await this.service.castTTS(target, cleanText, {
      engine: options.engine || 'kokoro',
      voice: options.voice || 'af_heart',
      prependChime: isEmergency ? true : options.prependChime !== false,
      title: options.title || (isEmergency ? 'EMERGENCY FLIGHT ALERT' : 'RobOS Nearby Flight Alert'),
    });

    if (isEmergency && previousVolume !== null) {
      // Restore normal speaker volume after the loud emergency announcement finishes playing
      const restoreTimer = setTimeout(() => {
        this.service.setVolume(target, previousVolume, false).catch(() => {});
      }, 14000);
      restoreTimer.unref?.();
    }

    const results = Array.isArray(res?.results) ? res.results : [];
    const anyOk = results.length > 0 ? results.some((r) => r.ok) : true;
    const failed = results.filter((r) => !r.ok);

    return {
      ok: anyOk,
      results,
      streamUrl: res?.streamUrl || null,
      error: !anyOk
        ? failed.map((f) => `${f.ip}: ${f.error}`).join('; ') || 'Speaker playback failed'
        : null,
    };
  }
}

module.exports = { SmartSpeakerBridge };
