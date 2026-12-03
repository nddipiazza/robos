'use strict';

const { describe, it, before, after } = require('node:test');
const assert = require('node:assert');
const path = require('path');
const fs = require('fs');
const os = require('os');

const { STTEngine } = require('../../../voice-prompt/lib/stt-engine');
const { TTSEngine } = require('../../../voice-prompt/lib/tts-engine');
const { WakeWordDetector } = require('../../../voice-prompt/lib/wake-word');
const { DesktopAssistant } = require('../../../voice-prompt/lib/desktop-assistant');
const promptStore = require('../../../voice-prompt/lib/prompt-store');
const { RobOSVoiceClient } = require('../../../robos-lib/voice');

describe('RobOS Voice Background Stream, Wake-Word & Desktop Assistant Tests', () => {
  let tmpDir;
  let testPromptsFile;

  before(() => {
    tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-voice-stream-test-'));
    testPromptsFile = path.join(tmpDir, 'test-prompts.json');
  });

  after(() => {
    try { fs.rmSync(tmpDir, { recursive: true }); } catch {}
  });

  describe('1. Background Stream Topic Mode (Ephemeral Pub/Sub)', () => {
    it('emits stream chunks and does NOT persist to prompt store by default', async () => {
      const stt = new STTEngine();
      let streamChunkReceived = false;

      stt.on('stream-text', (data) => {
        if (data.text === 'Live speech chunk') {
          streamChunkReceived = true;
        }
      });

      // Activate background mode
      await stt.activate({ backgroundMode: true });
      assert.strictEqual(stt.isBackgroundMode(), true);

      // Simulate incoming chunk on topic
      stt.simulateStreamChunk('Live speech chunk', false);
      assert.strictEqual(streamChunkReceived, true);

      // Deactivate in background mode
      const deactResult = await stt.deactivate();
      assert.strictEqual(deactResult.backgroundMode, true);
      stt.destroy();

      // Verify promptStore was NOT modified
      const prompts = promptStore.loadPrompts(testPromptsFile);
      assert.strictEqual(prompts.length, 0, 'No prompts should be persisted in background stream mode');
    });
  });

  describe('2. Wake-Word Detection ("Commander", "Hey Commander", "Hello Commander")', () => {
    it('detects "Commander" and extracts trailing query', () => {
      const detector = new WakeWordDetector();
      let wakeTriggered = false;
      let capturedQuery = null;

      detector.on('wake-word', (evt) => {
        wakeTriggered = true;
        capturedQuery = evt.query;
      });

      const res = detector.processText('Commander, what is the git status?');
      assert.strictEqual(res.matched, true);
      assert.strictEqual(wakeTriggered, true);
      assert.strictEqual(capturedQuery, 'what is the git status?');
    });

    it('detects "Hey Commander" variant', () => {
      const detector = new WakeWordDetector();
      const res = detector.processText('Hey Commander how are you?');
      assert.strictEqual(res.matched, true);
      assert.strictEqual(res.query, 'how are you?');
    });

    it('detects "Hello Commander" and "OK Commander" variants', () => {
      const detector = new WakeWordDetector();
      const res1 = detector.processText('hello commander what is the active window');
      assert.strictEqual(res1.matched, true);
      assert.strictEqual(res1.query, 'what is the active window');

      const res2 = detector.processText('commander run tests');
      assert.strictEqual(res2.matched, true);
      assert.strictEqual(res2.query, 'run tests');

      const res3 = detector.processText('ok commander status report');
      assert.strictEqual(res3.matched, true);
      assert.strictEqual(res3.query, 'status report');
    });

    it('detects wake-word with standard speech punctuation (commas, periods, capitalizations)', () => {
      const detector = new WakeWordDetector();
      const res1 = detector.processText('Commander.');
      assert.strictEqual(res1.matched, true);
      assert.strictEqual(res1.query, '');

      const res2 = detector.processText('Hello, Commander, what is the git status?');
      assert.strictEqual(res2.matched, true);
      assert.strictEqual(res2.query, 'what is the git status?');

      const res3 = detector.processText('Hey, Commander, list active tasks.');
      assert.strictEqual(res3.matched, true);
      assert.strictEqual(res3.query, 'list active tasks.');

      const res4 = detector.processText('Okay, Commander.');
      assert.strictEqual(res4.matched, true);
      assert.strictEqual(res4.query, '');
    });

    it('ignores normal conversation without wake word', () => {
      const detector = new WakeWordDetector();
      const res = detector.processText('We should refactor the database connector tomorrow');
      assert.strictEqual(res.matched, false);
    });
  });

  describe('3. RobOS Desktop Assistant', () => {
    it('processes queries with desktop context and speaks response aloud', async () => {
      const tts = new TTSEngine();
      let spokenText = null;

      // Intercept speak call
      tts.speak = async (text) => {
        spokenText = text;
        return { ok: true, text };
      };

      const assistant = new DesktopAssistant({ ttsEngine: tts, autoSpeak: true });

      const result = await assistant.processQuery('What is the git status?');
      assert.ok(result.ok);
      assert.ok(result.turn.response.includes('branch'));
      assert.ok(spokenText, 'Assistant should have spoken the response aloud');
      assert.strictEqual(assistant.getHistory().length, 1);
    });

    it('transitions states through IDLE -> PROCESSING -> SPEAKING -> IDLE', async () => {
      const tts = new TTSEngine();
      tts.speak = async () => ({ ok: true });

      const states = [];
      const assistant = new DesktopAssistant({ ttsEngine: tts });
      assistant.on('state-change', (data) => states.push(data.state));

      await assistant.processQuery('Hello assistant test');
      assert.ok(states.includes('PROCESSING'));
      assert.ok(states.includes('SPEAKING'));
      assert.ok(states.includes('IDLE'));
    });

    it('responds casually with one of 50+ greetings and emits show-hud when user says "commander"', async () => {
      const tts = new TTSEngine();
      let spokenText = null;
      tts.speak = async (text) => {
        spokenText = text;
        return { ok: true, text };
      };

      const detector = new WakeWordDetector();
      const assistant = new DesktopAssistant({ ttsEngine: tts, wakeDetector: detector, autoSpeak: true });

      let hudShown = false;
      let hudGreeting = null;
      assistant.on('show-hud', (evt) => {
        hudShown = true;
        hudGreeting = evt.greeting;
      });

      // Assert at least 50 greeting options exist
      const { DEFAULT_GREETINGS } = require('../../../voice-prompt/lib/greetings');
      assert.ok(DEFAULT_GREETINGS.length >= 50, `Must have at least 50 greeting varieties, found ${DEFAULT_GREETINGS.length}`);

      // User says "commander" on the stream and nothing else
      const wakeRes = detector.processText('commander');
      assert.strictEqual(wakeRes.matched, true);
      assert.strictEqual(wakeRes.query, '');

      // Allow microtask ticks for handleWakeWord
      await new Promise(r => setTimeout(r, 50));

      assert.ok(spokenText, 'Assistant must speak greeting aloud');
      assert.ok(!spokenText.includes("10/4"), 'Greeting must be clean without 10/4');
      assert.ok(DEFAULT_GREETINGS.includes(spokenText), 'Spoken greeting should be one of the default greetings');
      assert.strictEqual(hudShown, true, 'Assistant must emit show-hud event');
      assert.strictEqual(hudGreeting, spokenText, 'HUD greeting must match spoken greeting');
      assert.strictEqual(assistant.getState(), 'LISTENING');
    });

    it('respects custom user-configured greeting override', async () => {
      const tts = new TTSEngine();
      let spokenText = null;
      tts.speak = async (text) => {
        spokenText = text;
        return { ok: true, text };
      };

      const detector = new WakeWordDetector();
      const assistant = new DesktopAssistant({
        ttsEngine: tts,
        wakeDetector: detector,
        autoSpeak: true,
        wakeGreeting: 'Ready to build.'
      });

      detector.processText('commander');
      await new Promise(r => setTimeout(r, 50));

      assert.strictEqual(spokenText, 'Ready to build.');
      assert.strictEqual(assistant.getState(), 'LISTENING');
    });

    it('responds with casual greeting when direct query is a greeting ("commander", "hi", "hey commander")', async () => {
      const tts = new TTSEngine();
      let spokenText = null;
      tts.speak = async (text) => {
        spokenText = text;
        return { ok: true, text };
      };

      const assistant = new DesktopAssistant({ ttsEngine: tts, autoSpeak: true });

      const res1 = await assistant.processQuery('commander');
      assert.ok(!res1.turn.response.includes("10/4"));
      assert.ok(res1.turn.response.length > 0);

      const res2 = await assistant.processQuery('hi');
      assert.ok(!res2.turn.response.includes("10/4"));
      assert.ok(res2.turn.response.length > 0);

      const res3 = await assistant.processQuery('hey commander');
      assert.ok(!res3.turn.response.includes("10/4"));
      assert.ok(res3.turn.response.length > 0);
    });

    it('executes command directly on stream and triggers action without requiring 10/4', async () => {
      const tts = new TTSEngine();
      let spokenText = null;
      tts.speak = async (text) => {
        spokenText = text;
        return { ok: true, text };
      };

      const assistant = new DesktopAssistant({ ttsEngine: tts, autoSpeak: true });
      assistant.setState('LISTENING');

      let actionDone = null;
      assistant.on('action-done', (evt) => {
        actionDone = evt.actionDone;
      });

      // User says "open task explorer"
      await assistant.handleStreamText({ text: 'open task explorer' });
      assert.ok(actionDone && actionDone.includes('Task Explorer'));
      assert.ok(spokenText && spokenText.includes('Task Explorer'));

      // Unrecognized command returns "No command {command}." instead of pretending it ran
      const res = await assistant.processQuery('run verification audit');
      assert.strictEqual(res.turn.response, 'No command run verification audit.');
      assert.strictEqual(res.turn.skill, 'unknown-command');
    });

    it('continuously analyzes speech stream and autonomously executes matched action', async () => {
      const tts = new TTSEngine();
      let spokenText = null;
      tts.speak = async (text) => {
        spokenText = text;
        return { ok: true, text };
      };

      const assistant = new DesktopAssistant({ ttsEngine: tts, autoSpeak: true });
      assistant.setState('LISTENING');

      let actionDoneData = null;
      assistant.on('action-done', (evt) => {
        actionDoneData = evt;
      });

      // Stream in words: "open task explorer"
      await assistant.handleStreamText({ text: 'open task explorer' });

      assert.ok(actionDoneData, 'Should emit action-done when actionable command is heard on stream');
      assert.ok(actionDoneData.actionDone.includes('Task Explorer'), 'Should execute open task explorer action');
      assert.ok(spokenText && spokenText.includes('Task Explorer'), 'Should voice back action response');
    });
  });

  describe('4. RobOS Voice Library Wrapper (packages/robos-lib/voice.js)', () => {
    it('speaks text via library client and accesses available voices', async () => {
      const client = new RobOSVoiceClient();
      const voices = await client.getVoices();
      assert.ok(voices.kokoro || voices['edge-tts'], 'Should return voice categories');

      // Speak using library wrapper (runs with silent fallback when daemon is offline)
      const res = await client.speak('Testing RobOS voice library wrapper.', { silent: true });
      assert.ok(res.ok);
    });

    it('queries Desktop Assistant via library wrapper', async () => {
      const client = new RobOSVoiceClient();
      const res = await client.askAssistant('What is the git status?', { silent: true });
      assert.ok(res.ok);
      assert.ok(res.turn);
      assert.ok(res.turn.response);
    });
  });

  describe('5. RobOS Voice Assistant HUD Overlay & Intent Engine', () => {
    const { getHudBounds } = require('../../../voice-prompt/main');
    const { SkillsExecutor } = require('../../../voice-prompt/lib/skills-executor');

    it('calculates screen positions for all 4 HUD dock corners', () => {
      const br = getHudBounds('bottom-right', 400, 200);
      assert.ok(br.x > 0 && br.y > 0);
      assert.strictEqual(br.width, 400);
      assert.strictEqual(br.height, 200);

      const bl = getHudBounds('bottom-left', 400, 200);
      assert.strictEqual(bl.x, 24);
      assert.ok(bl.y > 0);

      const tr = getHudBounds('top-right', 400, 200);
      assert.ok(tr.x > 0);
      assert.strictEqual(tr.y, 24);

      const tl = getHudBounds('top-left', 400, 200);
      assert.strictEqual(tl.x, 24);
      assert.strictEqual(tl.y, 24);
    });

    it('detects actionable commands in continuous stream and rejects fillers', () => {
      const executor = new SkillsExecutor();

      assert.strictEqual(executor.hasActionableIntent('open task explorer'), true);
      assert.strictEqual(executor.hasActionableIntent('open task explorer and add a task: implement auth'), true);
      assert.strictEqual(executor.hasActionableIntent('add a task to verify payment gateway'), true);
      assert.strictEqual(executor.hasActionableIntent('what is the git status'), true);
      assert.strictEqual(executor.hasActionableIntent('validate knowledge graph'), true);
      assert.strictEqual(executor.hasActionableIntent('restart taskbar'), true);

      // Rejects non-actionable speech
      assert.strictEqual(executor.hasActionableIntent('commander'), false);
      assert.strictEqual(executor.hasActionableIntent('hi'), false);
      assert.strictEqual(executor.hasActionableIntent('um yeah okay'), false);
      assert.strictEqual(executor.hasActionableIntent(''), false);
    });

    it('verifies promptStore defaults contain HUD configuration and 50+ greetings', () => {
      const prefs = promptStore.loadPrefs(path.join(tmpDir, 'default-prefs-probe.json'));
      assert.strictEqual(prefs.hudPosition, 'bottom-right');
      assert.strictEqual(prefs.showHudOnWake, true);
      assert.strictEqual(prefs.voiceMode, 'journal');
      assert.strictEqual(prefs.onlyRecordMe, true);
      assert.strictEqual(prefs.requireAuthorizedSpeaker, true);
      assert.ok(Array.isArray(prefs.wakeGreetings));
      assert.ok(prefs.wakeGreetings.length >= 50);
    });

    it('executes speech after silenceTimeoutMs without requiring long silence or manual completion suffix', async () => {
      const tts = new TTSEngine();
      let spokenText = null;
      tts.speak = async (text) => { spokenText = text; return { ok: true, text }; };

      const assistant = new DesktopAssistant({
        ttsEngine: tts,
        autoSpeak: true,
        silenceTimeoutMs: 120, // fast silence timeout for test
      });
      assistant.setState('LISTENING');

      // User speaks conversational query without eager intent or done suffix
      let actionFired = false;
      assistant.on('action-done', () => { actionFired = true; });
      const actionPromise = new Promise(resolve => assistant.once('action-done', resolve));
      await assistant.handleStreamText({ text: 'how is our cluster deployment running', isFinal: false });

      // Immediately after speech: should be buffering/waiting for silence
      assert.strictEqual(actionFired, false);

      // Wait for silence timeout to trigger processQuery
      const evt = await Promise.race([
        actionPromise,
        new Promise((_, reject) => setTimeout(() => reject(new Error('Timed out waiting for silence trigger')), 1500)),
      ]);

      assert.ok(evt, 'Assistant should execute query automatically upon silence timeout');
      assert.ok(spokenText);
    });

    it('verifies HUD HTML was simplified to dictation feed with record on/off toggle and copy all', () => {
      const hudHtml = fs.readFileSync(path.join(__dirname, '../../../voice-prompt/renderer/hud.html'), 'utf8');
      assert.ok(hudHtml.includes('id="chat-feed"'), 'Should have dictation chat-feed');
      assert.ok(hudHtml.includes('id="btn-toggle-record"'), 'Should have record toggle button');
      assert.ok(hudHtml.includes('id="btn-copy-all"'), 'Should have copy-all button');
      assert.ok(!hudHtml.includes('btn-hello-robos'), 'Old btn-hello-robos should be removed');
      assert.ok(!hudHtml.includes('btn-hud-send'), 'Old btn-hud-send 10/4 button should be removed');
      assert.ok(!hudHtml.includes('hud-waveform'), 'Old waveform bars should be removed');
      assert.ok(!hudHtml.includes('id="chat-form"'), 'Old chat-form should be removed');
      assert.ok(!hudHtml.includes('id="chat-input"'), 'Old chat-input should be removed');
    });

    it('routes wake-word with query directly to desktop assistant without manual trigger', async () => {
      const tts = new TTSEngine();
      let spokenText = null;
      tts.speak = async (text) => { spokenText = text; return { ok: true, text }; };

      const detector = new WakeWordDetector();
      const assistant = new DesktopAssistant({ ttsEngine: tts, autoSpeak: true });

      let actionExecuted = null;
      assistant.on('action-done', (evt) => { actionExecuted = evt.actionDone; });

      // Simulate wake detector matching wake-word with trailing query
      const wakeMatch = detector.processText('Commander, what is the git status?');
      assert.strictEqual(wakeMatch.matched, true);
      assert.strictEqual(wakeMatch.query, 'what is the git status?');

      await assistant.handleWakeWord(wakeMatch);

      assert.ok(actionExecuted);
      assert.ok(spokenText && spokenText.includes('branch'));
    });
  });
});

