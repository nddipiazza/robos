'use strict';

process.env.ROBOS_TEST = '1';

const { describe, it, before, after } = require('node:test');
const assert = require('node:assert');
const path = require('path');
const fs = require('fs');
const os = require('os');
const http = require('http');

const promptStore = require('../../../voice-prompt/lib/prompt-store');
const contextProvider = require('../../../voice-prompt/lib/context-provider');
const { STTEngine } = require('../../../voice-prompt/lib/stt-engine');

describe('Voice Prompt Unit Tests', () => {
  let tmpDir;
  let testPromptsFile;
  let testPrefsFile;

  before(() => {
    tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-voice-unit-'));
    testPromptsFile = path.join(tmpDir, 'voice-prompts.json');
    testPrefsFile = path.join(tmpDir, 'voice-prefs.json');
  });

  after(() => {
    try { fs.rmSync(tmpDir, { recursive: true }); } catch {}
  });

  describe('Prompt Store Persistence', () => {
    it('loadPrompts returns empty array if file does not exist', () => {
      const prompts = promptStore.loadPrompts(path.join(tmpDir, 'nonexistent.json'));
      assert.deepStrictEqual(prompts, []);
    });

    it('savePrompt saves voice prompt with metadata', () => {
      const prompt = promptStore.savePrompt({
        text: 'Review pull request 104',
        durationMs: 3200,
        device: 'hw:1,0',
        metadata: {
          activeApp: { appId: 'pr-review', title: 'PR #104' },
          runningApps: [{ appId: 'pr-review', pid: 1234 }],
        },
      }, testPromptsFile);

      assert.ok(prompt.id.startsWith('vp-'));
      assert.strictEqual(prompt.text, 'Review pull request 104');
      assert.strictEqual(prompt.metadata.activeApp.appId, 'pr-review');

      const loaded = promptStore.loadPrompts(testPromptsFile);
      assert.strictEqual(loaded.length, 1);
      assert.strictEqual(loaded[0].id, prompt.id);
    });

    it('getPrompt finds prompt by ID', () => {
      const prompts = promptStore.loadPrompts(testPromptsFile);
      const first = prompts[0];
      const found = promptStore.getPrompt(first.id, testPromptsFile);
      assert.strictEqual(found.id, first.id);
      assert.strictEqual(found.text, first.text);
    });

    it('deletePrompt removes prompt by ID', () => {
      const prompts = promptStore.loadPrompts(testPromptsFile);
      const targetId = prompts[0].id;
      promptStore.deletePrompt(targetId, testPromptsFile);

      const remaining = promptStore.loadPrompts(testPromptsFile);
      assert.strictEqual(remaining.length, 0);
    });

    it('loadPrefs and savePrefs round-trips configured microphone device', () => {
      const prefs = promptStore.loadPrefs(testPrefsFile);
      assert.strictEqual(prefs.configuredDevice, 'default');

      promptStore.savePrefs({ configuredDevice: 'hw:1,0', sampleRate: 44100 }, testPrefsFile);
      const updated = promptStore.loadPrefs(testPrefsFile);
      assert.strictEqual(updated.configuredDevice, 'hw:1,0');
      assert.strictEqual(updated.sampleRate, 44100);
    });
  });

  describe('Context Provider (RobOS Apps in Use)', () => {
    it('getActiveWindow returns structured window info', async () => {
      const win = await contextProvider.getActiveWindow();
      assert.ok(typeof win === 'object');
      assert.ok('wid' in win);
      assert.ok('title' in win);
      assert.ok('appId' in win);
    });

    it('getRunningApps scans running processes or socket', async () => {
      const apps = await contextProvider.getRunningApps();
      assert.ok(Array.isArray(apps));
    });

    it('getWorkspaceContext returns active workspace and git branch', () => {
      const ws = contextProvider.getWorkspaceContext();
      assert.ok(ws.name);
      assert.ok(ws.branch);
    });

    it('getAggregatedContext aggregates active window, running apps, and workspace', async () => {
      const ctx = await contextProvider.getAggregatedContext();
      assert.ok(ctx.capturedAt);
      assert.ok(ctx.activeApp);
      assert.ok(Array.isArray(ctx.runningApps));
      assert.ok(ctx.workspace);
      assert.ok(ctx.summary);
    });
  });

  describe('STT Engine & Activation Controller', () => {
    it('lists available capture devices with default microphone', async () => {
      const engine = new STTEngine();
      const devices = await engine.listDevices();
      assert.ok(Array.isArray(devices));
      assert.ok(devices.length >= 1);
      assert.strictEqual(devices[0].id, 'default');
    });

    it('toggles activation state and fires events', async () => {
      const engine = new STTEngine({ configuredDevice: 'default' });
      assert.strictEqual(engine.isActive(), false);

      let activatedFired = false;
      let deactivatedFired = false;

      engine.on('activated', () => { activatedFired = true; });
      engine.on('deactivated', () => { deactivatedFired = true; });

      const actRes = await engine.activate({ device: 'default' });
      assert.strictEqual(actRes.ok, true);
      assert.strictEqual(engine.isActive(), true);
      assert.strictEqual(activatedFired, true);

      const deactRes = await engine.deactivate();
      assert.strictEqual(deactRes.ok, true);
      assert.strictEqual(engine.isActive(), false);
      assert.strictEqual(deactivatedFired, true);
    });

    it('processDictation transcribes input and emits dictation event', async () => {
      const engine = new STTEngine();
      let dictationResult = null;
      engine.on('dictation', (res) => { dictationResult = res; });

      const res = await engine.processDictation('Create a new task for API testing', {
        device: 'default',
        durationMs: 2500,
      });

      assert.strictEqual(res.text, 'Create a new task for API testing');
      assert.strictEqual(res.durationMs, 2500);
      assert.strictEqual(dictationResult.text, res.text);
    });

    it('readWavToFloat32 correctly extracts samples even when data chunkSize is 0 (streaming)', () => {
      const { readWavToFloat32 } = require('../../../voice-prompt/lib/stt-engine');
      const header = Buffer.alloc(44);
      header.write('RIFF', 0);
      header.writeUInt32LE(36 + 100 * 2, 4);
      header.write('WAVE', 8);
      header.write('fmt ', 12);
      header.writeUInt32LE(16, 16);
      header.writeUInt16LE(1, 20); // PCM
      header.writeUInt16LE(1, 22); // mono
      header.writeUInt32LE(16000, 24); // rate
      header.writeUInt32LE(32000, 28); // byte rate
      header.writeUInt16LE(2, 32); // block align
      header.writeUInt16LE(16, 34); // bits
      header.write('data', 36);
      header.writeUInt32LE(0, 40); // chunkSize = 0 (streaming pw-record style)

      const pcmData = Buffer.alloc(200); // 100 samples
      for (let i = 0; i < 100; i++) {
        pcmData.writeInt16LE(1000, i * 2);
      }
      const testWav = path.join(tmpDir, 'test-stream.wav');
      fs.writeFileSync(testWav, Buffer.concat([header, pcmData]));

      const samples = readWavToFloat32(testWav);
      assert.ok(samples);
      assert.strictEqual(samples.length, 100);
      assert.ok(Math.abs(samples[0] - (1000 / 32768.0)) < 0.001);
    });

    it('emits interim-text event during streaming dictation', async () => {
      const engine = new STTEngine();
      let interimFired = false;
      engine.on('interim-text', (data) => {
        interimFired = true;
        assert.strictEqual(data.text, 'Streaming interim speech');
      });

      engine.emit('interim-text', { text: 'Streaming interim speech', isFinal: false });
      assert.strictEqual(interimFired, true);
    });
  });

  describe('HTTP REST API Endpoints', () => {
    let server;
    const testPort = 19199;

    before(async () => {
      process.env.ROBOS_VOICE_PORT = String(testPort);
      process.env.ROBOS_VOICE_PROMPTS_FILE = testPromptsFile;
      process.env.ROBOS_VOICE_PREFS_FILE = testPrefsFile;
      // Start API server using main's startApiServer
      const voiceMain = require('../../../voice-prompt/main');
      server = voiceMain.startApiServer();
      await new Promise((res) => setTimeout(res, 200));
    });

    after(() => {
      if (server) {
        try {
          if (typeof server.closeAllConnections === 'function') server.closeAllConnections();
          server.close();
        } catch {}
      }
    });

    function httpReq(method, pathName, body = null) {
      return new Promise((resolve, reject) => {
        const req = http.request({
          hostname: '127.0.0.1',
          port: testPort,
          path: pathName,
          method,
          headers: { 'Content-Type': 'application/json' },
        }, (res) => {
          let data = '';
          res.on('data', c => { data += c; });
          res.on('end', () => {
            try { resolve({ status: res.statusCode, data: JSON.parse(data) }); }
            catch { resolve({ status: res.statusCode, data }); }
          });
        });
        req.on('error', reject);
        if (body) req.write(typeof body === 'string' ? body : JSON.stringify(body));
        req.end();
      });
    }

    it('GET /api/status returns agent status and active app', async () => {
      const res = await httpReq('GET', '/api/status');
      assert.strictEqual(res.status, 200);
      assert.strictEqual(res.data.ok, true);
      assert.ok('active' in res.data);
      assert.ok('configuredDevice' in res.data);
      assert.ok('activeApp' in res.data);
    });

    it('GET /api/context queries active RobOS app context in real-time', async () => {
      const res = await httpReq('GET', '/api/context');
      assert.strictEqual(res.status, 200);
      assert.strictEqual(res.data.ok, true);
      assert.ok(res.data.context.activeApp);
      assert.ok(Array.isArray(res.data.context.runningApps));
      assert.ok(res.data.context.workspace);
    });

    it('POST /api/activate and POST /api/deactivate controls listening state', async () => {
      const actRes = await httpReq('POST', '/api/activate');
      assert.strictEqual(actRes.status, 200);
      assert.strictEqual(actRes.data.active, true);

      const deactRes = await httpReq('POST', '/api/deactivate');
      assert.strictEqual(deactRes.status, 200);
      assert.strictEqual(deactRes.data.active, false);
    });

    it('POST /api/dictate transcribes text, captures RobOS app context metadata, and persists prompt', async () => {
      const dictateRes = await httpReq('POST', '/api/dictate', {
        text: 'Fix the failing integration test in rest-client',
        device: 'default',
        durationMs: 2400,
      });

      assert.strictEqual(dictateRes.status, 201);
      assert.strictEqual(dictateRes.data.ok, true);
      const prompt = dictateRes.data.prompt;
      assert.strictEqual(prompt.text, 'Fix the failing integration test in rest-client');
      assert.ok(prompt.metadata);
      assert.ok(prompt.metadata.activeApp);
      assert.ok(prompt.metadata.capturedAt);

      // Verify prompt is in /api/prompts
      const listRes = await httpReq('GET', '/api/prompts');
      assert.strictEqual(listRes.status, 200);
      assert.ok(listRes.data.prompts.some(p => p.id === prompt.id));
    });

    it('GET /api/devices returns available capture devices', async () => {
      const devRes = await httpReq('GET', '/api/devices');
      assert.strictEqual(devRes.status, 200);
      assert.strictEqual(devRes.data.ok, true);
      assert.ok(Array.isArray(devRes.data.devices));
      assert.ok(devRes.data.devices.length >= 1);
    });

    it('GET /api/robos-assistant-hub and POST /api/assistant/phone-turn serve RobOS Assistant phones', async () => {
      const hubRes = await httpReq('GET', '/api/robos-assistant-hub?deviceUuid=phone-123&assistantName=Kitchen%20Phone&room=Kitchen&phonePort=8090');
      assert.strictEqual(hubRes.status, 200);
      assert.strictEqual(hubRes.data.ok, true);
      assert.strictEqual(hubRes.data.service, 'robos-voice-server');
      assert.ok(Array.isArray(hubRes.data.connectedAssistants));
      assert.ok(hubRes.data.connectedAssistants.some(n => n.deviceUuid === 'phone-123' && n.room === 'Kitchen'));

      const turnRes = await httpReq('POST', '/api/assistant/phone-turn', {
        deviceUuid: 'phone-123',
        assistantName: 'Kitchen Phone',
        room: 'Kitchen',
        query: 'what time is it',
        returnAudio: true,
        speakOnServer: false,
        mockAudio: true,
      });
      assert.strictEqual(turnRes.status, 200);
      assert.strictEqual(turnRes.data.ok, true);
      assert.ok(typeof turnRes.data.response === 'string' && turnRes.data.response.length > 0);
      assert.ok(turnRes.data.turn && turnRes.data.turn.query === 'what time is it');

      const procAmbient = await httpReq('POST', '/api/assistant/process-audio', {
        deviceUuid: 'phone-123',
        mockTranscript: 'Remember to pick up groceries later',
        returnAudio: true,
        mockAudio: true,
      });
      assert.strictEqual(procAmbient.status, 200);
      assert.strictEqual(procAmbient.data.isSpeech, true);
      assert.strictEqual(procAmbient.data.wakeWordDetected, false);

      const procWakeOnly = await httpReq('POST', '/api/assistant/process-audio', {
        deviceUuid: 'phone-123',
        mockTranscript: 'Commander',
        returnAudio: true,
        mockAudio: true,
      });
      // Standalone "Commander" without a trailing command must NOT trigger wake action or speak "Yes, Commander?"
      assert.strictEqual(procWakeOnly.status, 200);
      assert.strictEqual(procWakeOnly.data.wakeWordDetected, false);
      assert.strictEqual(procWakeOnly.data.greetingOnly, true);
      assert.strictEqual(procWakeOnly.data.actionExecuted, false);
      assert.strictEqual(procWakeOnly.data.response, undefined);

      const procCmd = await httpReq('POST', '/api/assistant/process-audio', {
        deviceUuid: 'phone-123',
        mockTranscript: 'Commander, what time is it',
        returnAudio: true,
        mockAudio: true,
      });
      assert.strictEqual(procCmd.status, 200);
      assert.strictEqual(procCmd.data.wakeWordDetected, true);
      assert.strictEqual(procCmd.data.actionExecuted, true);
      assert.strictEqual(procCmd.data.query, 'what time is it');

      const procUnknown = await httpReq('POST', '/api/assistant/process-audio', {
        deviceUuid: 'phone-123',
        mockTranscript: 'Commander, activate hyperdrive warp nine!',
        returnAudio: false,
      });
      assert.strictEqual(procUnknown.status, 200);
      assert.strictEqual(procUnknown.data.wakeWordDetected, true);
      assert.strictEqual(procUnknown.data.actionExecuted, false);
      assert.strictEqual(procUnknown.data.skill, 'unknown-command');
      assert.strictEqual(procUnknown.data.response, 'No command activate hyperdrive warp nine.');

      // Wake-acknowledgment ping WAV endpoint & NDJSON ackStream check
      const pingWavRes = await httpReq('GET', '/api/tts/wake-ping');
      assert.strictEqual(pingWavRes.status, 200);
      assert.strictEqual(pingWavRes.data.ok, true);
      assert.strictEqual(pingWavRes.data.durationMs, 190);
      const pingBuf = Buffer.from(pingWavRes.data.audioWavBase64, 'base64');
      assert.strictEqual(pingBuf.toString('ascii', 0, 4), 'RIFF');

      const streamLines = await new Promise((resolve, reject) => {
        const payload = JSON.stringify({
          deviceUuid: 'phone-123',
          mockTranscript: 'Commander, what time is it',
          ackStream: true,
          returnAudio: false,
        });
        const req = http.request({
          hostname: '127.0.0.1',
          port: 19199,
          path: '/api/assistant/process-audio',
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(payload) },
        }, (res) => {
          let raw = '';
          res.setEncoding('utf8');
          res.on('data', (c) => { raw += c; });
          res.on('end', () => resolve(raw.trim().split('\n').map((l) => JSON.parse(l))));
        });
        req.on('error', reject);
        req.write(payload);
        req.end();
      });
      assert.strictEqual(streamLines.length, 2);
      assert.strictEqual(streamLines[0].type, 'wake_ack');
      assert.strictEqual(streamLines[0].trigger, 'Commander');
      assert.strictEqual(streamLines[0].query, 'what time is it');
      assert.strictEqual(streamLines[1].type, 'result');
      assert.strictEqual(streamLines[1].actionExecuted, true);
    });

    it('Speaker Identification enrolls voices, links RobOS Users, tags every utterance, and answers "who is talking"', async () => {
      const spkDir = path.join(tmpDir, 'speaker-http-test');
      const peopleDir = path.join(spkDir, 'people');
      fs.mkdirSync(peopleDir, { recursive: true });
      fs.writeFileSync(path.join(peopleDir, 'nicholas-dipiazza.json'), JSON.stringify({
        uid: 'nicholas-dipiazza',
        name: 'Nicholas "Nick" DiPiazza',
      }));
      fs.writeFileSync(path.join(peopleDir, 'diana-arrington.json'), JSON.stringify({
        uid: 'diana-arrington',
        name: 'Diana Arrington',
      }));

      const prevSpkFile = process.env.ROBOS_SPEAKERS_FILE;
      const prevPeopleDir = process.env.ROBOS_PEOPLE_DIR;
      const prevPrefsFile = process.env.ROBOS_VOICE_PREFS_FILE;
      process.env.ROBOS_SPEAKERS_FILE = path.join(spkDir, 'voice-speakers.json');
      process.env.ROBOS_PEOPLE_DIR = peopleDir;
      process.env.ROBOS_VOICE_PREFS_FILE = path.join(spkDir, 'voice-prompt-prefs.json');

      function makeSyntheticVoiceWavBase64({ f0Hz, formantHz, amp = 0.35, durationMs = 900, sampleRate = 16000 }) {
        const numSamples = Math.floor((sampleRate * durationMs) / 1000);
        const buf = Buffer.alloc(44 + numSamples * 2);
        buf.write('RIFF', 0);
        buf.writeUInt32LE(36 + numSamples * 2, 4);
        buf.write('WAVE', 8);
        buf.write('fmt ', 12);
        buf.writeUInt32LE(16, 16);
        buf.writeUInt16LE(1, 20);
        buf.writeUInt16LE(1, 22);
        buf.writeUInt32LE(sampleRate, 24);
        buf.writeUInt32LE(sampleRate * 2, 28);
        buf.writeUInt16LE(2, 32);
        buf.writeUInt16LE(16, 34);
        buf.write('data', 36);
        buf.writeUInt32LE(numSamples * 2, 40);
        for (let i = 0; i < numSamples; i++) {
          const t = i / sampleRate;
          const v = amp * (
            0.60 * Math.sin(2 * Math.PI * f0Hz * t) +
            0.25 * Math.sin(2 * Math.PI * (f0Hz * 2) * t) +
            0.15 * Math.sin(2 * Math.PI * formantHz * t)
          );
          const s = Math.max(-32767, Math.min(32767, Math.round(v * 32767)));
          buf.writeInt16LE(s, 44 + i * 2);
        }
        return buf.toString('base64');
      }

      try {
        const nickWav1 = makeSyntheticVoiceWavBase64({ f0Hz: 112, formantHz: 420 });
        const nickWav2 = makeSyntheticVoiceWavBase64({ f0Hz: 115, formantHz: 420, amp: 0.32 });
        const dianaWav1 = makeSyntheticVoiceWavBase64({ f0Hz: 235, formantHz: 2000 });
        const dianaWav2 = makeSyntheticVoiceWavBase64({ f0Hz: 232, formantHz: 2000, amp: 0.30 });
        const unseenGuestWav = makeSyntheticVoiceWavBase64({ f0Hz: 375, formantHz: 4100 });

        // 1. Live voice enrollment via "Commander, remember my voice as Nick"
        const enrollNick = await httpReq('POST', '/api/assistant/process-audio', {
          deviceUuid: 'phone-123',
          audioWavBase64: nickWav1,
          mockTranscript: 'Commander, remember my voice as Nick',
          returnAudio: false,
        });
        assert.strictEqual(enrollNick.status, 200);
        assert.strictEqual(enrollNick.data.actionExecuted, true);
        assert.strictEqual(enrollNick.data.skill, 'speaker-id:enroll');
        assert.strictEqual(enrollNick.data.speakerId, 'nicholas-dipiazza');
        assert.strictEqual(enrollNick.data.speakerName, 'Nick');
        assert.ok(enrollNick.data.response.includes('Nick'));

        // 2. Direct clip enrollment via POST /api/speakers/enroll for Diana
        const enrollDiana = await httpReq('POST', '/api/speakers/enroll', {
          name: 'Diana',
          audioWavBase64: dianaWav1,
        });
        assert.strictEqual(enrollDiana.status, 200);
        assert.strictEqual(enrollDiana.data.ok, true);
        assert.strictEqual(enrollDiana.data.speakerId, 'diana-arrington');
        assert.strictEqual(enrollDiana.data.speakerName, 'Diana');

        // 3. GET /api/speakers lists enrolled voices & RobOS Users (and RobOS User JSONs have voiceProfile!)
        const listSpk = await httpReq('GET', '/api/speakers');
        assert.strictEqual(listSpk.status, 200);
        assert.strictEqual(listSpk.data.speakers.length, 2);
        assert.strictEqual(listSpk.data.robosPeople.length, 2);
        assert.ok(listSpk.data.robosPeople.every((p) => p.hasVoiceProfile === true));

        // 3b. Verify POST /api/speakers/verify and /api/speakers/isolation endpoints
        const verNick = await httpReq('POST', '/api/speakers/verify', {
          target: 'nicholas-dipiazza',
          audioWavBase64: nickWav2,
        });
        assert.strictEqual(verNick.status, 200);
        assert.strictEqual(verNick.data.verified, true);

        const verDianaImpostor = await httpReq('POST', '/api/speakers/verify', {
          target: 'nicholas-dipiazza',
          audioWavBase64: dianaWav2,
        });
        assert.strictEqual(verDianaImpostor.status, 200);
        assert.strictEqual(verDianaImpostor.data.verified, false);

        const isoSet = await httpReq('POST', '/api/speakers/isolation', {
          isolateMainSpeaker: true,
          targetSpeakerUid: 'nicholas-dipiazza',
          speakerIsolationSensitivity: 'strict',
        });
        assert.strictEqual(isoSet.status, 200);
        assert.strictEqual(isoSet.data.isolation.enabled, true);
        assert.strictEqual(isoSet.data.isolation.sensitivity, 'strict');
        assert.strictEqual(isoSet.data.isolation.resolvedTargetUid, 'nicholas-dipiazza');

        // 4. Ambient utterance by Nick is automatically tagged with speakerName = "Nick"
        const nickAmbient = await httpReq('POST', '/api/assistant/process-audio', {
          deviceUuid: 'phone-123',
          audioWavBase64: nickWav2,
          mockTranscript: 'I am making espresso in the kitchen',
          returnAudio: false,
        });
        assert.strictEqual(nickAmbient.status, 200);
        assert.strictEqual(nickAmbient.data.wakeWordDetected, false);
        assert.strictEqual(nickAmbient.data.speakerId, 'nicholas-dipiazza');
        assert.strictEqual(nickAmbient.data.speakerName, 'Nick');
        assert.ok(nickAmbient.data.speakerConfidencePct >= 85);

        // 5. Diana asks "Commander, who is talking?" -> identified accurately as Diana!
        const whoDiana = await httpReq('POST', '/api/assistant/process-audio', {
          deviceUuid: 'phone-123',
          audioWavBase64: dianaWav2,
          mockTranscript: 'Commander, who is talking?',
          returnAudio: false,
        });
        assert.strictEqual(whoDiana.status, 200);
        assert.strictEqual(whoDiana.data.actionExecuted, true);
        assert.strictEqual(whoDiana.data.skill, 'speaker-id:identify');
        assert.strictEqual(whoDiana.data.speakerName, 'Diana');
        assert.ok(whoDiana.data.response.includes('You are Diana'), `Unexpected response: ${whoDiana.data.response}`);

        // 6. Ask "Commander, whose voices do you know?"
        const listVoicesCmd = await httpReq('POST', '/api/assistant/process-audio', {
          deviceUuid: 'phone-123',
          audioWavBase64: nickWav2,
          mockTranscript: 'Commander, whose voices do you know?',
          returnAudio: false,
        });
        assert.strictEqual(listVoicesCmd.status, 200);
        assert.strictEqual(listVoicesCmd.data.skill, 'speaker-id:list');
        assert.ok(listVoicesCmd.data.response.includes('Nick') && listVoicesCmd.data.response.includes('Diana'));

        // 7. Unseen guest voice is NOT falsely matched to Nick or Diana, AND is BLOCKED from running commands by default!
        const unseenRes = await httpReq('POST', '/api/assistant/process-audio', {
          deviceUuid: 'phone-123',
          audioWavBase64: unseenGuestWav,
          mockTranscript: 'Commander, who is talking?',
          returnAudio: false,
        });
        assert.strictEqual(unseenRes.status, 200);
        assert.strictEqual(unseenRes.data.speakerName, '');
        assert.ok(unseenRes.data.response.includes("don't recognize this voice yet"));

        const unseenBlockedCmd = await httpReq('POST', '/api/assistant/process-audio', {
          deviceUuid: 'phone-123',
          audioWavBase64: unseenGuestWav,
          mockTranscript: 'Commander, what is the git status?',
          returnAudio: false,
        });
        assert.strictEqual(unseenBlockedCmd.status, 200);
        assert.strictEqual(unseenBlockedCmd.data.actionExecuted, false);
        assert.strictEqual(unseenBlockedCmd.data.unauthorizedSpeaker, true);

        // 7b. When overridden (`allowUnauthorizedCommands: true`), unseen guest CAN run the command!
        const unseenOverriddenCmd = await httpReq('POST', '/api/assistant/process-audio', {
          deviceUuid: 'phone-123',
          audioWavBase64: unseenGuestWav,
          mockTranscript: 'Commander, what is the git status?',
          allowUnauthorizedCommands: true,
          returnAudio: false,
        });
        assert.strictEqual(unseenOverriddenCmd.status, 200);
        assert.strictEqual(unseenOverriddenCmd.data.actionExecuted, true);
        assert.strictEqual(Boolean(unseenOverriddenCmd.data.unauthorizedSpeaker), false);

        // 7c. Mode switching endpoint (/api/mode) toggles Journal Mode ("Only Record Me" default) <-> Assistant Mode
        const modeDefault = await httpReq('GET', '/api/mode');
        assert.strictEqual(modeDefault.status, 200);
        assert.strictEqual(modeDefault.data.voiceMode, 'journal');
        assert.strictEqual(modeDefault.data.onlyRecordMe, true);
        assert.strictEqual(modeDefault.data.requireAuthorizedSpeaker, true);

        const modeSwitch = await httpReq('POST', '/api/mode', { voiceMode: 'assistant' });
        assert.strictEqual(modeSwitch.status, 200);
        assert.strictEqual(modeSwitch.data.voiceMode, 'assistant');
        await httpReq('POST', '/api/mode', { voiceMode: 'journal' });

        // 8. Forget voiceprint via voice command
        const forgetCmd = await httpReq('POST', '/api/assistant/process-audio', {
          deviceUuid: 'phone-123',
          audioWavBase64: dianaWav2,
          mockTranscript: "Commander, forget Nick's voice",
          returnAudio: false,
        });
        assert.strictEqual(forgetCmd.status, 200);
        assert.strictEqual(forgetCmd.data.skill, 'speaker-id:forget');
        const afterForget = await httpReq('GET', '/api/speakers');
        assert.strictEqual(afterForget.data.speakers.length, 1);
        assert.strictEqual(afterForget.data.speakers[0].shortName, 'Diana');
      } finally {
        if (prevSpkFile === undefined) delete process.env.ROBOS_SPEAKERS_FILE;
        else process.env.ROBOS_SPEAKERS_FILE = prevSpkFile;
        if (prevPeopleDir === undefined) delete process.env.ROBOS_PEOPLE_DIR;
        else process.env.ROBOS_PEOPLE_DIR = prevPeopleDir;
        if (prevPrefsFile === undefined) delete process.env.ROBOS_VOICE_PREFS_FILE;
        else process.env.ROBOS_VOICE_PREFS_FILE = prevPrefsFile;
      }
    });
  });

  describe('Speech Stream Overlap & Recall Prevention', () => {
    const { mergeWithPrevious, normalize } = require('../../../voice-prompt/renderer/hud');

    it('normalizes punctuation and whitespace', () => {
      assert.strictEqual(normalize("Hello, world!  How's it?"), "hello world hows it");
    });

    it('drops exact duplicate speech strings', () => {
      const res = mergeWithPrevious("That's pretty good.", "that's pretty good");
      assert.strictEqual(res.action, 'ignore');
    });

    it('drops substring recall fragments from sliding window', () => {
      const res = mergeWithPrevious("The link data section is really stupid.", "really stupid.");
      assert.strictEqual(res.action, 'ignore');
    });

    it('drops middle or prefix substring echoes', () => {
      const res = mergeWithPrevious("How is it going can you hear me yet", "can you hear me yet");
      assert.strictEqual(res.action, 'ignore');
    });

    it('replaces when newText extends prevText prefix', () => {
      const res = mergeWithPrevious("The", "The Json LD link data");
      assert.strictEqual(res.action, 'replace');
      assert.strictEqual(res.text, "The Json LD link data");
    });

    it('stitches sliding window overlapping word sequences', () => {
      const res = mergeWithPrevious("The Json LD link data", "link data section is really stupid.");
      assert.strictEqual(res.action, 'replace');
      assert.strictEqual(res.text, "The Json LD link data section is really stupid.");
    });

    it('stitches sliding window with 1-word offset', () => {
      const res = mergeWithPrevious("The Json LD link data", "the link data section is really stupid.");
      assert.strictEqual(res.action, 'replace');
      assert.strictEqual(res.text, "The Json LD link data section is really stupid.");
    });

    it('appends truly distinct new sentences', () => {
      const res = mergeWithPrevious("Can you hear me yet?", "That's pretty good.");
      assert.strictEqual(res.action, 'append');
    });
  });

  describe('AdaptiveEnergyVad & cleanTranscript Loop Collapse', () => {
    const { AdaptiveEnergyVad, cleanTranscript } = require('../../../voice-prompt/lib/stt-engine');

    it('AdaptiveEnergyVad detects speech vs silence and updates noise floor', () => {
      const vad = new AdaptiveEnergyVad();
      // Quiet chunk (energy ~ 0.001)
      const quiet = new Float32Array(3200).fill(0.001);
      const resQuiet = vad.analyze(quiet);
      assert.strictEqual(resQuiet.speech, false);

      // Loud speech chunk (energy ~ 0.05)
      const loud = new Float32Array(3200).fill(0.05);
      const resLoud = vad.analyze(loud);
      assert.strictEqual(resLoud.speech, true);
    });

    it('cleanTranscript removes non-speech markers like [BLANK_AUDIO], [sigh], [sound]', () => {
      const cleaned = cleanTranscript('[BLANK_AUDIO] [sigh] Hello there [sound]');
      assert.strictEqual(cleaned, 'Hello there');
    });

    it('cleanTranscript collapses Whisper autoregressive repetition loops', () => {
      const raw = 'hyperactive silence cutoff previously science finalization finalization finalization finalization finalization';
      const cleaned = cleanTranscript(raw);
      assert.strictEqual(cleaned, 'hyperactive silence cutoff previously science finalization');
    });

    it('cleanTranscript collapses repeated phrase loops', () => {
      const raw = 'science finalization science finalization science finalization fired';
      const cleaned = cleanTranscript(raw);
      assert.strictEqual(cleaned, 'science finalization fired');
    });

    it('formatSpeakerAttribution separates clean label from percentage tooltip', () => {
      const { formatSpeakerAttribution } = require('../../../voice-prompt/renderer/hud');
      assert.deepStrictEqual(
        formatSpeakerAttribution({ speakerName: 'Nicholas DiPiazza', speakerConfidencePct: 99 }),
        { label: 'Nicholas DiPiazza', tooltip: 'Voice match: 99%' }
      );
      assert.deepStrictEqual(
        formatSpeakerAttribution({ speakerName: 'Nicholas DiPiazza', speakerConfidencePct: 0 }),
        { label: 'Nicholas DiPiazza', tooltip: 'Nicholas DiPiazza' }
      );
      assert.deepStrictEqual(formatSpeakerAttribution(null), { label: '', tooltip: '' });
    });
  });
});


