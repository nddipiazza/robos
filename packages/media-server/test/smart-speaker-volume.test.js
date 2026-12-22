'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');

const smartVol = require('../../robos-lib/smart-speaker-volume');
const { createMediaServer } = require('../server');
const { MediaCatalogStore } = require('../lib/catalog-store');
const { BookLibrary } = require('../../ereader/lib/book-library');
const { createEreaderServer } = require('../../ereader/server');

function makeTempDir(prefix) {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

function httpGetText(url) {
  return new Promise((resolve, reject) => {
    http.get(url, (res) => {
      let raw = '';
      res.on('data', c => { raw += c; });
      res.on('end', () => resolve({ status: res.statusCode, text: raw }));
    }).on('error', reject);
  });
}

test('smart-speaker-volume lists and controls Google Cast, ESPHome, All Speakers, and Roku ECP TVs', async () => {
  const cfgDir = makeTempDir('robos-smart-vol-');
  try {
    fs.writeFileSync(path.join(cfgDir, 'home-speakers.json'), JSON.stringify({
      speakers: [
        {
          ip: '10.99.0.10',
          name: 'Kitchen speaker',
          model: 'Google Cast Speaker',
          protocol: 'google-cast',
          online: true,
          volume: 0.4,
          muted: false,
        },
        {
          ip: '10.99.0.11',
          name: 'Study speaker',
          model: 'Google Cast Speaker',
          protocol: 'google-cast',
          online: true,
          volume: 0.5,
          muted: false,
        },
        {
          ip: '10.99.0.64',
          port: 6053,
          name: 'Home Assistant Voice',
          model: 'Nabu Casa HA Voice PE',
          protocol: 'esphome-native',
          online: true,
          volume: 0.7,
          muted: false,
        },
      ],
    }, null, 2));

    fs.writeFileSync(path.join(cfgDir, 'tv-studio.json'), JSON.stringify({
      tvs: [
        {
          id: 'tv-roku',
          name: 'Living Room Roku TV',
          ip: '10.99.0.15',
          platformId: 'roku-os',
          model: 'TCL Roku TV',
          online: true,
          ports: { ecp: 8060 },
        },
      ],
    }, null, 2));

    const castState = new Map([
      ['10.99.0.10', { volume: 0.45, muted: false }],
      ['10.99.0.11', { volume: 0.55, muted: false }],
    ]);
    const esphomeCalls = [];
    const rokuCalls = [];

    const transport = {
      getCastStatus: async (ip) => ({ ip, ...(castState.get(ip) || { volume: 0.5, muted: false }) }),
      setCastVolume: async (ip, level, muted) => {
        const cur = castState.get(ip) || { volume: 0.5, muted: false };
        const next = {
          volume: typeof level === 'number' ? level : cur.volume,
          muted: typeof muted === 'boolean' ? muted : cur.muted,
        };
        castState.set(ip, next);
        return { level: next.volume, muted: next.muted };
      },
      setEspHomeVolume: async (ip, level, muted, port) => {
        esphomeCalls.push({ ip, level, muted, port });
        return { ok: true };
      },
      sendRokuKey: async (ip, keyName, port) => {
        rokuCalls.push({ ip, keyName, port });
        return { ok: true };
      },
    };

    // 1. List speakers + TVs with live Cast volume probe
    const listed = await smartVol.listSmartSpeakers({
      configDir: cfgDir,
      includeTvs: true,
      probeStatus: true,
      transport,
    });
    assert.equal(listed.length, 4);
    assert.equal(listed.find(d => d.ip === '10.99.0.10').volumePct, 45);
    assert.equal(listed.find(d => d.ip === '10.99.0.15').volumeMode, 'step');

    // 2. Set single Google Cast speaker volume to 80%
    const resCast = await smartVol.setSmartSpeakerVolume({
      ip: '10.99.0.10',
      level: 0.8,
      muted: false,
      configDir: cfgDir,
      transport,
    });
    assert.equal(resCast.ok, true);
    assert.equal(resCast.volumePct, 80);
    assert.equal(castState.get('10.99.0.10').volume, 0.8);

    // 3. Set ESPHome native speaker volume to 35%
    const resEsp = await smartVol.setSmartSpeakerVolume({
      ip: '10.99.0.64',
      level: 0.35,
      muted: false,
      configDir: cfgDir,
      transport,
    });
    assert.equal(resEsp.ok, true);
    assert.equal(resEsp.volumePct, 35);
    assert.equal(esphomeCalls.length, 1);
    assert.equal(esphomeCalls[0].port, 6053);

    // 4. Adjust ALL continuous smart speakers simultaneously to 60%
    const resAll = await smartVol.setSmartSpeakerVolume({
      ip: 'all',
      level: 0.6,
      configDir: cfgDir,
      transport,
    });
    assert.equal(resAll.ok, true);
    assert.equal(resAll.results.filter(r => r.ok).length, 3);
    assert.equal(castState.get('10.99.0.10').volume, 0.6);
    assert.equal(castState.get('10.99.0.11').volume, 0.6);

    // Verify persisted home-speakers.json reflects 0.6
    const savedDoc = JSON.parse(fs.readFileSync(path.join(cfgDir, 'home-speakers.json'), 'utf8'));
    assert.equal(savedDoc.speakers.find(s => s.ip === '10.99.0.10').volume, 0.6);
    assert.equal(savedDoc.speakers.find(s => s.ip === '10.99.0.64').volume, 0.6);

    // 5. Step Roku TV volume up (3 steps) and mute
    const resRokuUp = await smartVol.setSmartSpeakerVolume({
      ip: '10.99.0.15',
      action: 'up',
      steps: 3,
      configDir: cfgDir,
      transport,
    });
    assert.equal(resRokuUp.ok, true);
    assert.equal(rokuCalls.filter(c => c.keyName === 'VolumeUp').length, 3);

    const resRokuMute = await smartVol.setSmartSpeakerVolume({
      ip: '10.99.0.15',
      action: 'mute',
      configDir: cfgDir,
      transport,
    });
    assert.equal(resRokuMute.ok, true);
    assert.equal(rokuCalls[rokuCalls.length - 1].keyName, 'VolumeMute');
  } finally {
    fs.rmSync(cfgDir, { recursive: true, force: true });
  }
});

test('eReader Server and Media Server expose /api/smart-speakers and Web Speaker Volume UI', async () => {
  const root = makeTempDir('robos-web-vol-');
  let erSrv = null;
  let msSrv = null;
  try {
    const erConfig = path.join(root, 'er-cfg');
    fs.mkdirSync(erConfig, { recursive: true });
    fs.writeFileSync(path.join(erConfig, 'home-speakers.json'), JSON.stringify({ speakers: [] }));

    const bookLibrary = new BookLibrary({ configDir: erConfig, cacheDir: path.join(root, 'er-cache') });
    erSrv = createEreaderServer({ bookLibrary, host: '127.0.0.1', port: 0 });
    const erInfo = await erSrv.start();

    const erSpkRes = await httpGetText(`${erInfo.localUrl}/api/smart-speakers`);
    assert.equal(erSpkRes.status, 200);
    assert.equal(JSON.parse(erSpkRes.text).ok, true);

    const msStore = new MediaCatalogStore({
      homeDir: path.join(root, 'ms-home'),
      dataDir: path.join(root, 'ms-data'),
      cacheDir: path.join(root, 'ms-cache'),
      autoWatch: false,
      initialServices: [],
    });
    msSrv = createMediaServer({ host: '127.0.0.1', port: 0, store: msStore, autoScanOnStart: false, autoWatch: false });
    const msInfo = await msSrv.start();
    const msUrl = `http://127.0.0.1:${msInfo.port}`;

    const audioHtml = await httpGetText(`${msUrl}/audio-player/`);
    assert.equal(audioHtml.status, 200);
    assert.match(audioHtml.text, /btn-open-spk-vol/);

    const movieHtml = await httpGetText(`${msUrl}/movie-player/`);
    assert.equal(movieHtml.status, 200);
    assert.match(movieHtml.text, /btn-open-spk-vol/);
  } finally {
    if (erSrv) await erSrv.stop().catch(() => {});
    if (msSrv) await msSrv.stop().catch(() => {});
    fs.rmSync(root, { recursive: true, force: true });
  }
});
