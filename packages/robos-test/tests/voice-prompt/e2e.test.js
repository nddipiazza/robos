'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert');
const http = require('http');

const { launchApp, killApp } = require('../../lib/harness');
const { evalJS } = require('../../lib/snapshot');
const scenarios = require('../../lib/scenarios');

function postJson(port, pathName, payload) {
  return new Promise((resolve, reject) => {
    const data = JSON.stringify(payload);
    const req = http.request({
      hostname: '127.0.0.1',
      port,
      path: pathName,
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(data),
      },
    }, (res) => {
      let body = '';
      res.on('data', chunk => body += chunk);
      res.on('end', () => {
        try { resolve(JSON.parse(body)); } catch { resolve(body); }
      });
    });
    req.on('error', reject);
    req.write(data);
    req.end();
  });
}

describe('RobOS Voice Dictation App E2E Test Suite', () => {
  it('launches RobOS Voice app on bottom-right, validates record toggle, live dictation bubbles with timestamps, copy all, copy message, and clear', { timeout: 60000 }, async () => {
    const app = await launchApp('voice-prompt', {
      ...scenarios['all-good'],
      env: { ROBOS_TEST: '1', ROBOS_DEMO_SHOW: '1' },
    });

    try {
      assert.ok(app.port, 'Voice Prompt debug port should be allocated');

      // 1. Verify header title rendered
      const title = await evalJS(app.port, 'document.querySelector(".hud-title")?.textContent');
      assert.strictEqual(title, 'RobOS Voice');

      // 2. Verify record button and welcome empty state
      const initialRecordLabel = await evalJS(app.port, 'document.getElementById("record-btn-label")?.textContent');
      assert.strictEqual(initialRecordLabel, 'Start Recording');

      const isInitiallyRecording = await evalJS(app.port, 'document.getElementById("btn-toggle-record")?.classList.contains("recording")');
      assert.strictEqual(isInitiallyRecording, false);

      const hasCopyAllBtn = await evalJS(app.port, '!!document.getElementById("btn-copy-all")');
      assert.strictEqual(hasCopyAllBtn, true);

      const isWelcomeVisible = await evalJS(app.port, '!document.getElementById("chat-welcome")?.classList.contains("hidden")');
      assert.strictEqual(isWelcomeVisible, true);

      // 2b. Verify Journal Mode, "Only Record Me", and "Auth Only" are active by default
      const journalModeActive = await evalJS(app.port, 'document.getElementById("btn-mode-journal")?.getAttribute("aria-pressed")');
      assert.strictEqual(journalModeActive, 'true');

      const speakerLockActive = await evalJS(app.port, 'document.getElementById("btn-speaker-lock")?.getAttribute("aria-pressed")');
      assert.strictEqual(speakerLockActive, 'true');

      const authGateActive = await evalJS(app.port, 'document.getElementById("btn-auth-gate")?.getAttribute("aria-pressed")');
      assert.strictEqual(authGateActive, 'true');

      await evalJS(app.port, 'document.getElementById("btn-speaker-lock").click()');
      await new Promise(r => setTimeout(r, 150));
      const speakerLockOffLabel = await evalJS(app.port, 'document.getElementById("speaker-lock-label")?.textContent');
      assert.strictEqual(speakerLockOffLabel, 'Record Everyone');

      await evalJS(app.port, 'document.getElementById("btn-speaker-lock").click()');
      await new Promise(r => setTimeout(r, 150));
      const speakerLockReenabled = await evalJS(app.port, 'document.getElementById("btn-speaker-lock")?.getAttribute("aria-pressed")');
      assert.strictEqual(speakerLockReenabled, 'true');

      // 3. Test activation toggle via record button
      await evalJS(app.port, 'document.getElementById("btn-toggle-record").click()');
      await new Promise(r => setTimeout(r, 200));

      const activeRecordLabel = await evalJS(app.port, 'document.getElementById("record-btn-label")?.textContent');
      assert.strictEqual(activeRecordLabel, 'Stop Recording');

      const isNowRecording = await evalJS(app.port, 'document.getElementById("btn-toggle-record")?.classList.contains("recording")');
      assert.strictEqual(isNowRecording, true);

      // 4. Simulate streaming incoming speech chunk
      const testChunk1 = 'Investigate high memory usage in kubernetes cluster pods';
      await postJson(app.port, '/api/stream/simulate', { text: testChunk1, isFinal: true });
      await new Promise(r => setTimeout(r, 300));

      // 5. Verify the dictation bubble appears with timestamp and copy button
      const bubbleCount = await evalJS(app.port, 'document.querySelectorAll(".dictation-bubble:not(.interim)").length');
      assert.strictEqual(bubbleCount, 1, 'Should have 1 finalized dictation bubble');

      const bubbleText = await evalJS(app.port, 'document.querySelector(".dictation-bubble .bubble-text")?.textContent');
      assert.strictEqual(bubbleText, testChunk1);

      const hasTime = await evalJS(app.port, '!!document.querySelector(".dictation-bubble .bubble-time")?.textContent');
      assert.strictEqual(hasTime, true, 'Bubble should display timestamp');

      const hasCopyMsgBtn = await evalJS(app.port, '!!document.querySelector(".dictation-bubble .btn-copy-msg")');
      assert.strictEqual(hasCopyMsgBtn, true, 'Bubble should have individual copy button');

      // 6. Test copying single message
      await evalJS(app.port, 'document.querySelector(".dictation-bubble .btn-copy-msg").click()');
      await new Promise(r => setTimeout(r, 100));
      const copyMsgLabel = await evalJS(app.port, 'document.querySelector(".dictation-bubble .copy-label")?.textContent');
      assert.strictEqual(copyMsgLabel, 'Copied!');

      // 7. Stream second message with speaker identity & confidence percentage
      const testChunk2 = 'blah blah blah';
      await postJson(app.port, '/api/stream/simulate', {
        text: testChunk2,
        isFinal: false,
        speakerName: 'Nicholas DiPiazza',
        speakerConfidencePct: 99,
      });
      await new Promise(r => setTimeout(r, 150));

      const liveBannerVisible = await evalJS(app.port, '!document.getElementById("live-speaker-banner")?.classList.contains("hidden")');
      assert.strictEqual(liveBannerVisible, true, 'Live speaker banner should show while listening');
      const liveSpeakerName = await evalJS(app.port, 'document.getElementById("live-speaker-name")?.textContent');
      const liveSpeakerTooltip = await evalJS(app.port, 'document.getElementById("live-speaker-banner")?.title');
      assert.strictEqual(liveSpeakerName, 'Nicholas DiPiazza');
      assert.strictEqual(liveSpeakerTooltip, 'Voice match: 99%');
      const interimLine = await evalJS(app.port, 'document.querySelector(".dictation-bubble.interim .bubble-line")?.textContent');
      const interimTooltip = await evalJS(app.port, 'document.querySelector(".dictation-bubble.interim .bubble-speaker-prefix")?.title');
      assert.strictEqual(interimLine, 'Nicholas DiPiazza: blah blah blah');
      assert.strictEqual(interimTooltip, 'Voice match: 99%');

      await postJson(app.port, '/api/stream/simulate', {
        text: testChunk2,
        isFinal: true,
        speakerName: 'Nicholas DiPiazza',
        speakerConfidencePct: 99,
      });
      await new Promise(r => setTimeout(r, 300));

      const bubbleCount2 = await evalJS(app.port, 'document.querySelectorAll(".dictation-bubble:not(.interim)").length');
      assert.strictEqual(bubbleCount2, 2, 'Should have 2 finalized dictation bubbles');
      const finalAttributedLine = await evalJS(app.port, 'document.querySelectorAll(".dictation-bubble:not(.interim) .bubble-line")[1]?.textContent');
      const finalPrefixTooltip = await evalJS(app.port, 'document.querySelectorAll(".dictation-bubble:not(.interim) .bubble-speaker-prefix")[0]?.title');
      assert.strictEqual(finalAttributedLine, 'Nicholas DiPiazza: blah blah blah');
      assert.strictEqual(finalPrefixTooltip, 'Voice match: 99%');

      // 8. Test Copy All
      await evalJS(app.port, 'document.getElementById("btn-copy-all").click()');
      await new Promise(r => setTimeout(r, 100));
      const copyAllLabel = await evalJS(app.port, 'document.getElementById("copy-all-label")?.textContent');
      assert.strictEqual(copyAllLabel, 'Copied All!');

      // 9. Clear messages
      await evalJS(app.port, 'document.getElementById("btn-clear-chat").click()');
      await new Promise(r => setTimeout(r, 100));
      const clearedCount = await evalJS(app.port, 'document.querySelectorAll(".dictation-bubble").length');
      assert.strictEqual(clearedCount, 0, 'Dictation bubbles should be cleared');

      const isWelcomeBack = await evalJS(app.port, '!document.getElementById("chat-welcome")?.classList.contains("hidden")');
      assert.strictEqual(isWelcomeBack, true, 'Welcome placeholder should be restored');

      // 10. Switch to Assistant Mode, verify unauthorized voice command is blocked by default and override executes it
      await evalJS(app.port, 'document.getElementById("btn-mode-assistant").click()');
      await new Promise(r => setTimeout(r, 200));

      const isAssistantSelected = await evalJS(app.port, 'document.getElementById("btn-mode-assistant")?.getAttribute("aria-pressed")');
      assert.strictEqual(isAssistantSelected, 'true');

      const isAskBarVisible = await evalJS(app.port, '!document.getElementById("assistant-ask-form")?.classList.contains("hidden")');
      assert.strictEqual(isAskBarVisible, true, 'Ask Commander bar should appear in Assistant Mode');

      // Send a simulated spoken audio command from an unrecognized voice -> should render Blocked card!
      const { encodeMonoWavBuffer } = require('../../../robos-lib/voice-profile');
      const fakeAudio = new Float32Array(16000);
      for (let i = 0; i < fakeAudio.length; i++) fakeAudio[i] = 0.12 * Math.sin((2 * Math.PI * 195 * i) / 16000);
      const fakeWavB64 = encodeMonoWavBuffer(fakeAudio, 16000).toString('base64');

      await postJson(app.port, '/api/stream/simulate', {
        text: 'Commander, what is the git status?',
        isFinal: true,
        audioWavBase64: fakeWavB64,
      });
      await new Promise(r => setTimeout(r, 400));

      const hasBlockedCard = await evalJS(app.port, '!!document.querySelector(".bubble-command-card.blocked-card")');
      assert.strictEqual(hasBlockedCard, true, 'Unauthorized voice command must be blocked by default');

      // Click "Run Anyway" one-shot override button -> executes and turns into Commander Done card!
      await evalJS(app.port, 'document.querySelector(".btn-override-once")?.click()');
      await new Promise(r => setTimeout(r, 500));

      const doneBadge = await evalJS(app.port, 'document.querySelector(".bubble-command-card .command-status-badge")?.textContent');
      assert.strictEqual(doneBadge, '✓ Done');

      // 11. Deactivate recording
      await evalJS(app.port, 'document.getElementById("btn-toggle-record").click()');
      await new Promise(r => setTimeout(r, 200));

      const finalRecordLabel = await evalJS(app.port, 'document.getElementById("record-btn-label")?.textContent');
      assert.strictEqual(finalRecordLabel, 'Start Recording');
      const isFinallyRecording = await evalJS(app.port, 'document.getElementById("btn-toggle-record")?.classList.contains("recording")');
      assert.strictEqual(isFinallyRecording, false);

    } finally {
      await killApp(app);
    }
  });
});
