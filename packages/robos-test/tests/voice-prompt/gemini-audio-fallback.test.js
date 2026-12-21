'use strict';

const { describe, it, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');

const geminiFallback = require('../../../voice-prompt/lib/gemini-audio-fallback');
const { SkillsExecutor } = require('../../../voice-prompt/lib/skills-executor');
const { cleanTranscript, normalizeAudioFloat32, trimSilenceFloat32 } = require('../../../voice-prompt/lib/stt-engine');

function makeSilentWavBuffer(durationSec = 0.25, sampleRate = 16000) {
  const numSamples = Math.floor(durationSec * sampleRate);
  const pcm = Buffer.alloc(numSamples * 2);
  return geminiFallback.pcm16kToWavBuffer(pcm, sampleRate);
}

describe('Gemini Audio Command Fallback', () => {
  let tmpHome;
  let tmpConfig;

  beforeEach(() => {
    tmpHome = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-gemini-test-'));
    tmpConfig = path.join(tmpHome, '.config', 'robos');
    fs.mkdirSync(tmpConfig, { recursive: true });
  });

  afterEach(() => {
    try { fs.rmSync(tmpHome, { recursive: true, force: true }); } catch {}
  });

  describe('parseGeminiCommandResponse & stripWakePrefix', () => {
    it('parses raw JSON decision', () => {
      const parsed = geminiFallback.parseGeminiCommandResponse(
        '{"matched":true,"transcript":"Commander what time is it","command":"what time is it","confidence":0.95,"reason":"clear time request"}'
      );
      assert.equal(parsed.matched, true);
      assert.equal(parsed.command, 'what time is it');
      assert.equal(parsed.confidence, 0.95);
    });

    it('unwraps gemini-cli --output-format json envelope with fenced JSON inside', () => {
      const cliEnvelope = JSON.stringify({
        response: '```json\n{"matched": true, "transcript": "Commander add milk to grocery list", "command": "Commander, add milk to grocery list", "confidence": 0.91, "reason": "shopping list"}\n```',
        stats: { models: {} },
      });
      const parsed = geminiFallback.parseGeminiCommandResponse(cliEnvelope);
      assert.equal(parsed.matched, true);
      assert.equal(geminiFallback.stripWakePrefix(parsed.command), 'add milk to grocery list');
    });

    it('unwraps Gemini REST API candidates envelope', () => {
      const restEnvelope = JSON.stringify({
        candidates: [
          {
            content: {
              parts: [
                {
                  text: '{"matched":true,"transcript":"Commander play Atypical","command":"play a random episode of Atypical","confidence":0.89,"reason":"show match"}',
                },
              ],
            },
          },
        ],
      });
      const parsed = geminiFallback.parseGeminiCommandResponse(restEnvelope);
      assert.equal(parsed.matched, true);
      assert.equal(parsed.command, 'play a random episode of Atypical');
    });
  });

  describe('getGeminiAuthStatus & config persistence', () => {
    it('reports not signed in with actionable setupHint when neither API key nor OAuth creds exist', () => {
      const savedKey = process.env.GEMINI_API_KEY;
      const savedGKey = process.env.GOOGLE_API_KEY;
      delete process.env.GEMINI_API_KEY;
      delete process.env.GOOGLE_API_KEY;
      try {
        const st = geminiFallback.getGeminiAuthStatus({
          homeDir: tmpHome,
          configDir: tmpConfig,
          skipPassStore: true,
        });
        assert.equal(st.ready, false);
        assert.equal(st.activeBackend, null);
        assert.ok(st.setupHint.length > 10);
      } finally {
        if (savedKey !== undefined) process.env.GEMINI_API_KEY = savedKey;
        if (savedGKey !== undefined) process.env.GOOGLE_API_KEY = savedGKey;
      }
    });

    it('detects signed-in gemini CLI via ~/.gemini/oauth_creds.json and google_accounts.json', () => {
      const savedKey = process.env.GEMINI_API_KEY;
      const savedGKey = process.env.GOOGLE_API_KEY;
      delete process.env.GEMINI_API_KEY;
      delete process.env.GOOGLE_API_KEY;
      try {
        const fakeBinDir = path.join(tmpHome, '.local', 'bin');
        fs.mkdirSync(fakeBinDir, { recursive: true });
        const fakeGemini = path.join(fakeBinDir, 'gemini');
        fs.writeFileSync(fakeGemini, '#!/bin/sh\necho ok\n', { mode: 0o755 });

        const geminiDir = path.join(tmpHome, '.gemini');
        fs.mkdirSync(geminiDir, { recursive: true });
        fs.writeFileSync(path.join(geminiDir, 'oauth_creds.json'), JSON.stringify({ refresh_token: 'rt-123' }));
        fs.writeFileSync(path.join(geminiDir, 'google_accounts.json'), JSON.stringify({ active: 'nick@example.com' }));

        const st = geminiFallback.getGeminiAuthStatus({
          homeDir: tmpHome,
          configDir: tmpConfig,
          skipPassStore: true,
        });
        assert.equal(st.ready, true);
        assert.equal(st.activeBackend, 'gemini-cli');
        assert.equal(st.signedInAccount, 'nick@example.com');
        assert.equal(st.backends.geminiCli.signedIn, true);
      } finally {
        if (savedKey !== undefined) process.env.GEMINI_API_KEY = savedKey;
        if (savedGKey !== undefined) process.env.GOOGLE_API_KEY = savedGKey;
      }
    });

    it('detects saved API key in gemini-voice-fallback.json and respects enabled toggle', () => {
      geminiFallback.saveConfig({ apiKey: 'AIza-test-key', model: 'gemini-2.5-flash' }, {
        homeDir: tmpHome,
        configDir: tmpConfig,
      });
      const st1 = geminiFallback.getGeminiAuthStatus({
        homeDir: tmpHome,
        configDir: tmpConfig,
        skipPassStore: true,
      });
      assert.equal(st1.ready, true);
      assert.equal(st1.activeBackend, 'api');

      geminiFallback.saveConfig({ enabled: false }, {
        homeDir: tmpHome,
        configDir: tmpConfig,
      });
      const st2 = geminiFallback.getGeminiAuthStatus({
        homeDir: tmpHome,
        configDir: tmpConfig,
        skipPassStore: true,
      });
      assert.equal(st2.ready, false);
      assert.equal(st2.enabled, false);
    });
  });

  describe('loadHouseholdVoiceContext & buildCommandMatchingPrompt', () => {
    it('injects speakers, TVs, users, groups, and noisy local transcript into the Gemini prompt', () => {
      fs.writeFileSync(path.join(tmpConfig, 'home-speakers.json'), JSON.stringify({
        speakers: [{ name: 'Kitchen Speaker' }, { name: 'Office Hub' }],
      }));
      fs.writeFileSync(path.join(tmpConfig, 'tv-studio.json'), JSON.stringify({
        tvs: [{ name: 'Basement TV' }, { name: '65 TCL Roku TV' }],
      }));
      fs.mkdirSync(path.join(tmpConfig, 'people'), { recursive: true });
      fs.writeFileSync(path.join(tmpConfig, 'people', 'nick.json'), JSON.stringify({ displayName: 'Nicholas DiPiazza' }));
      fs.mkdirSync(path.join(tmpConfig, 'groups'), { recursive: true });
      fs.writeFileSync(path.join(tmpConfig, 'groups', 'family.json'), JSON.stringify({ name: 'DiPiazza Family' }));

      const prompt = geminiFallback.buildCommandMatchingPrompt({
        homeDir: tmpHome,
        configDir: tmpConfig,
        localTranscript: 'Commander put in typical season 2 on basement',
      });
      assert.match(prompt, /Kitchen Speaker/);
      assert.match(prompt, /Basement TV/);
      assert.match(prompt, /Nicholas DiPiazza/);
      assert.match(prompt, /DiPiazza Family/);
      assert.match(prompt, /Commander put in typical season 2 on basement/);
      assert.match(prompt, /play a random episode of/);
    });
  });

  describe('matchAudioCommand', () => {
    it('matches a misheard audio snippet and strips wake-word prefix', async () => {
      const wav = makeSilentWavBuffer();
      let capturedWavLen = 0;
      const res = await geminiFallback.matchAudioCommand(wav, {
        homeDir: tmpHome,
        configDir: tmpConfig,
        localTranscript: 'Commander wut thyme izzit',
        localQuery: 'wut thyme izzit',
        invokerVia: 'gemini-cli',
        invoker: async ({ wavBuffer, prompt }) => {
          capturedWavLen = wavBuffer.length;
          assert.match(prompt, /wut thyme izzit/);
          return {
            ok: true,
            raw: JSON.stringify({
              response: JSON.stringify({
                matched: true,
                transcript: 'Commander, what time is it?',
                command: 'Commander, what time is it',
                confidence: 0.96,
                reason: 'Phonetic match for time inquiry',
              }),
            }),
          };
        },
      });
      assert.ok(capturedWavLen > 44);
      assert.equal(res.ok, true);
      assert.equal(res.matched, true);
      assert.equal(res.command, 'what time is it');
      assert.equal(res.via, 'gemini-cli');
    });

    it('rejects low-confidence matches and duplicate failed queries', async () => {
      const wav = makeSilentWavBuffer();
      const lowConf = await geminiFallback.matchAudioCommand(wav, {
        homeDir: tmpHome,
        configDir: tmpConfig,
        localQuery: 'blargle',
        minConfidence: 0.6,
        invoker: async () => ({
          ok: true,
          raw: JSON.stringify({ matched: true, transcript: 'blargle', command: 'what time is it', confidence: 0.3, reason: 'unsure' }),
        }),
      });
      assert.equal(lowConf.matched, false);

      const dup = await geminiFallback.matchAudioCommand(wav, {
        homeDir: tmpHome,
        configDir: tmpConfig,
        localQuery: 'blargle foo',
        invoker: async () => ({
          ok: true,
          raw: JSON.stringify({ matched: true, transcript: 'blargle foo', command: 'blargle foo', confidence: 0.99, reason: 'same' }),
        }),
      });
      assert.equal(dup.matched, false);
    });
  });

  describe('SkillsExecutor integration', () => {
    it('does NOT call Gemini when a command is already recognized locally', async () => {
      const executor = new SkillsExecutor();
      executor.homeDir = tmpHome;
      executor.configDir = tmpConfig;
      let geminiCalls = 0;

      const res = await executor.executeCommand('what time is it', {}, {
        utteranceWavBuffer: makeSilentWavBuffer(),
        geminiInvoker: async () => {
          geminiCalls++;
          return { ok: true, raw: '{}' };
        },
      });
      assert.equal(res.ok, true);
      assert.equal(res.skill, 'clock:time');
      assert.equal(geminiCalls, 0);
    });

    it('rescues an unrecognized command by sending its WAV snippet to Gemini and executing the matched command', async () => {
      const executor = new SkillsExecutor();
      executor.homeDir = tmpHome;
      executor.configDir = tmpConfig;
      let geminiCalls = 0;

      const res = await executor.executeCommand('wut thyme izzit', {}, {
        utteranceWavBuffer: makeSilentWavBuffer(),
        fullTranscript: 'Commander, wut thyme izzit',
        geminiInvokerVia: 'gemini-cli',
        geminiInvoker: async () => {
          geminiCalls++;
          return {
            ok: true,
            raw: JSON.stringify({
              matched: true,
              transcript: 'Commander, what time is it?',
              command: 'what time is it',
              confidence: 0.95,
              reason: 'User asked for the current time',
            }),
          };
        },
      });

      assert.equal(geminiCalls, 1);
      assert.equal(res.ok, true);
      assert.equal(res.skill, 'clock:time');
      assert.match(res.response, /It is /);
      assert.equal(res.data.geminiFallback.used, true);
      assert.equal(res.data.geminiFallback.matchedCommand, 'what time is it');
      assert.equal(res.data.geminiFallback.originalQuery, 'wut thyme izzit');
    });

    it('never loops infinitely if Gemini returns another unrecognized string', async () => {
      const executor = new SkillsExecutor();
      executor.homeDir = tmpHome;
      executor.configDir = tmpConfig;
      let geminiCalls = 0;

      const res = await executor.executeCommand('mumble grumble', {}, {
        utteranceWavBuffer: makeSilentWavBuffer(),
        geminiInvoker: async () => {
          geminiCalls++;
          return {
            ok: true,
            raw: JSON.stringify({
              matched: true,
              transcript: 'something unsupported',
              command: 'fly me to mars right now',
              confidence: 0.85,
              reason: 'guess',
            }),
          };
        },
      });

      assert.equal(geminiCalls, 1);
      assert.equal(res.skill, 'unknown-command');
      assert.equal(res.data.geminiFallback.used, false);
    });

    it('falls back cleanly to unknown-command when Gemini determines audio is not a RobOS command', async () => {
      const executor = new SkillsExecutor();
      executor.homeDir = tmpHome;
      executor.configDir = tmpConfig;

      const res = await executor.executeCommand('hey pass the salt', {}, {
        utteranceWavBuffer: makeSilentWavBuffer(),
        geminiInvoker: async () => ({
          ok: true,
          raw: JSON.stringify({
            matched: false,
            transcript: 'hey pass the salt',
            command: '',
            confidence: 0.1,
            reason: 'Dinner table conversation, not a RobOS command',
          }),
        }),
      });

      assert.equal(res.skill, 'unknown-command');
      assert.equal(res.recognized, false);
      assert.equal(res.data.geminiFallback.used, false);
    });
  });

  describe('RobOS Voice Server HTTP API (/api/gemini/status & /api/assistant/process-audio)', () => {
    let server;
    let port;

    function postJson(urlPath, payload) {
      return new Promise((resolve, reject) => {
        const body = JSON.stringify(payload);
        const req = http.request({
          hostname: '127.0.0.1',
          port,
          path: urlPath,
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'Content-Length': Buffer.byteLength(body),
          },
        }, (res) => {
          let data = '';
          res.on('data', (c) => { data += c; });
          res.on('end', () => resolve({ status: res.statusCode, data: JSON.parse(data) }));
        });
        req.on('error', reject);
        req.write(body);
        req.end();
      });
    }

    function getJson(urlPath) {
      return new Promise((resolve, reject) => {
        http.get(`http://127.0.0.1:${port}${urlPath}`, (res) => {
          let data = '';
          res.on('data', (c) => { data += c; });
          res.on('end', () => resolve({ status: res.statusCode, data: JSON.parse(data) }));
        }).on('error', reject);
      });
    }

    afterEach(async () => {
      if (server) {
        await new Promise((r) => server.close(r));
        server = null;
      }
    });

    it('exposes /api/gemini/status and rescues unrecognized /api/assistant/process-audio clip via Gemini', async () => {
      process.env.ROBOS_TEST = '1';
      process.env.ROBOS_HEADLESS = '1';
      const voiceMain = require('../../../voice-prompt/main');
      port = 29188 + Math.floor(Math.random() * 500);
      server = voiceMain.startApiServer(port);
      await new Promise((r) => setTimeout(r, 100));

      const statusRes = await getJson('/api/gemini/status');
      assert.equal(statusRes.status, 200);
      assert.equal(statusRes.data.ok, true);
      assert.equal(typeof statusRes.data.ready, 'boolean');

      const hubRes = await getJson('/api/robos-assistant-hub');
      assert.equal(hubRes.status, 200);
      assert.ok(hubRes.data.geminiFallback);

      // Stub matchAudioCommand cleanly for HTTP route verification
      const origMatch = voiceMain.geminiAudioFallback.matchAudioCommand;
      let calledWithAudio = false;
      voiceMain.geminiAudioFallback.matchAudioCommand = async (wavBuf, opts) => {
        calledWithAudio = Buffer.isBuffer(wavBuf) && wavBuf.length > 44;
        assert.equal(opts.localQuery, 'zorb florb');
        return {
          ok: true,
          matched: true,
          command: 'what date is it',
          transcript: 'Commander, what date is it?',
          confidence: 0.93,
          reason: 'Audio asked for today date',
          via: 'gemini-cli',
          model: 'gemini-2.5-flash',
          elapsedMs: 120,
        };
      };

      try {
        const audioRes = await postJson('/api/assistant/process-audio', {
          audioWavBase64: makeSilentWavBuffer().toString('base64'),
          mockTranscript: 'Commander, zorb florb',
          allowUnauthorizedCommands: true,
          returnAudio: false,
        });
        assert.equal(audioRes.status, 200);
        assert.equal(calledWithAudio, true);
        assert.equal(audioRes.data.actionExecuted, true);
        assert.equal(audioRes.data.skill, 'clock:date');
        assert.equal(audioRes.data.geminiFallbackUsed, true);
        assert.equal(audioRes.data.geminiMatchedCommand, 'what date is it');
        assert.equal(audioRes.data.originalQuery, 'zorb florb');
        assert.match(audioRes.data.response, /Today is /);
      } finally {
        voiceMain.geminiAudioFallback.matchAudioCommand = origMatch;
      }
    });
  });

  describe('STT Audio Front-End & Imperative Command Normalization', () => {
    it('normalizes third-person verb agreement right after Commander back to imperative', () => {
      assert.equal(
        cleanTranscript('Commander plays a random episode of Atypical on basement TV.'),
        'Commander, play a random episode of Atypical on basement TV.'
      );
      assert.equal(
        cleanTranscript('Commander adds milk to grocery list'),
        'Commander, add milk to grocery list'
      );
      assert.equal(
        cleanTranscript('Commander stops playing music on kitchen speaker'),
        'Commander, stop playing music on kitchen speaker'
      );
    });

    it('applies gentle peak AGC to quiet far-field speech without amplifying silence', () => {
      const quiet = new Float32Array(1600);
      for (let i = 0; i < quiet.length; i++) quiet[i] = Math.sin(i * 0.1) * 0.08;
      const boosted = normalizeAudioFloat32(quiet);
      let maxVal = 0;
      for (let i = 0; i < boosted.length; i++) maxVal = Math.max(maxVal, Math.abs(boosted[i]));
      assert.ok(maxVal >= 0.70 && maxVal <= 0.75, `expected ~0.72 peak, got ${maxVal}`);

      const silence = new Float32Array(1600).fill(0.001);
      const untouched = normalizeAudioFloat32(silence);
      assert.equal(untouched, silence);
    });

    it('preserves soft speech consonants with 0.004 threshold and 200ms padding', () => {
      const buf = new Float32Array(16000); // 1 second
      // Put a soft speech burst (rms ~0.008) from 0.4s to 0.6s
      for (let i = 6400; i < 9600; i++) buf[i] = Math.sin(i * 0.2) * 0.011;
      const trimmed = trimSilenceFloat32(buf, 16000);
      assert.ok(trimmed.length >= 6400, `expected soft speech + 200ms padding preserved, got ${trimmed.length}`);
    });
  });
});
