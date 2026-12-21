let electronPkg;
try {
  electronPkg = require('electron');
} catch {}

const isElectronRuntime = electronPkg && typeof electronPkg === 'object' && typeof electronPkg.app === 'object';
const app = isElectronRuntime ? electronPkg.app : {
  setName: () => {},
  commandLine: { appendSwitch: () => {} },
  requestSingleInstanceLock: () => true,
  whenReady: () => new Promise(() => {}),
  on: () => {},
  quit: () => {},
};
const BrowserWindow = isElectronRuntime ? electronPkg.BrowserWindow : class {};
const ipcMain = isElectronRuntime ? electronPkg.ipcMain : { handle: () => {}, on: () => {} };
const globalShortcut = isElectronRuntime ? electronPkg.globalShortcut : { register: () => {}, unregisterAll: () => {} };
const dialog = isElectronRuntime ? electronPkg.dialog : { showErrorBox: () => {} };
const path = require('path');
const fs = require('fs');
const os = require('os');
const http = require('http');
const promptStore = require('./lib/prompt-store');
const contextProvider = require('./lib/context-provider');
const { MicrophoneTest } = require('./lib/microphone-test');
const microphoneTest = new MicrophoneTest();
app.on('before-quit', () => microphoneTest.stop());
const { STTEngine } = require('./lib/stt-engine');
const { TTSEngine } = require('./lib/tts-engine');
const { WakeWordDetector } = require('./lib/wake-word');
const { DesktopAssistant } = require('./lib/desktop-assistant');
const { SpeakerIdentifier } = require('./lib/speaker-id');
const { defaultRegistry: voiceCommandsRegistry } = require('./lib/voice-commands-registry');
const { defaultIntentResolver } = require('./lib/skill-intent-resolver');
const geminiAudioFallback = require('./lib/gemini-audio-fallback');

function getAppIcon() {
  const iconPng = path.join(__dirname, 'icon.png');
  const iconSvg = path.join(__dirname, 'icon.svg');
  return fs.existsSync(iconPng) ? iconPng : iconSvg;
}

app.setName('robos-voice');
app.commandLine.appendSwitch('no-sandbox');
app.commandLine.appendSwitch('disable-gpu');
app.commandLine.appendSwitch('disable-dev-shm-usage');

// Single-instance lock (bypassed in test mode)
if (process.env.ROBOS_TEST !== '1' && process.env.ROBOS_TEST_MODE !== '1') {
  const gotLock = app.requestSingleInstanceLock();
  if (!gotLock) { app.quit(); process.exit(0); }
}

let mainWindow = null;
let hudWindow = null;
let voiceCommandsWindow = null;
let apiServer = null;
let currentApiPort = parseInt(process.env.ROBOS_VOICE_PORT || '19188', 10);
const connectedAssistantNodes = new Map();

function normalizeRemoteIp(rawAddress = '') {
  const trimmed = String(rawAddress || '').trim();
  return trimmed.startsWith('::ffff:') ? trimmed.slice(7) : trimmed;
}

function upsertAssistantNode(body = {}, remoteAddress = '') {
  const deviceUuid = String(body.deviceUuid || '').trim();
  if (!deviceUuid) return null;
  const hostIp = String(body.hostIp || normalizeRemoteIp(remoteAddress) || '').trim();
  const entry = {
    deviceUuid,
    assistantName: String(body.assistantName || 'RobOS Phone Assistant').trim().slice(0, 64),
    room: String(body.room || 'Living Room').trim().slice(0, 48),
    hostIp,
    port: Number(body.phonePort || body.port || 8090) || 8090,
    lastSeenIso: new Date().toISOString(),
    lastSeenMs: Date.now(),
  };
  connectedAssistantNodes.set(deviceUuid, entry);
  return entry;
}

function listActiveAssistantNodes(maxAgeMs = 60_000) {
  const cutoff = Date.now() - maxAgeMs;
  const items = [];
  for (const [id, node] of connectedAssistantNodes.entries()) {
    if (node.lastSeenMs < cutoff) {
      connectedAssistantNodes.delete(id);
    } else {
      items.push(node);
    }
  }
  return items;
}

function broadcastToWindows(channel, data) {
  if (mainWindow && !mainWindow.isDestroyed()) {
    try { mainWindow.webContents.send(channel, data); } catch {}
  }
  if (hudWindow && hudWindow !== mainWindow && !hudWindow.isDestroyed()) {
    try { hudWindow.webContents.send(channel, data); } catch {}
  }
}

const voicePrefs = promptStore.loadPrefs();
if (/^\d+$/.test(String(voicePrefs.configuredDevice))) {
  try {
    const { pipewireSources } = require('./lib/capture-device');
    const source = pipewireSources().find(source => source.legacyId === String(voicePrefs.configuredDevice));
    if (source) {
      voicePrefs.configuredDevice = source.id;
      promptStore.savePrefs({ configuredDevice: source.id });
    }
  } catch {} // Preserve an unavailable selection; never replace it with default.
}
const speakerIdentifier = new SpeakerIdentifier();
const sttEngine = new STTEngine({ ...voicePrefs, speakerIdentifier });
const ttsEngine = new TTSEngine((promptStore.loadPrefs() && promptStore.loadPrefs().tts) || {});
const wakeDetector = new WakeWordDetector({ enabled: true, cooldownMs: 4000 });
const desktopAssistant = new DesktopAssistant({ ttsEngine, wakeDetector, promptStore, speakerIdentifier });

function buildSpeakerIsolationPayload() {
  const prefs = promptStore.loadPrefs();
  return {
    ok: true,
    engine: speakerIdentifier.getEngineName(),
    activeUserUid: speakerIdentifier.getActiveUserUid(),
    voiceMode: prefs.voiceMode || 'journal',
    onlyRecordMe: Boolean(prefs.onlyRecordMe),
    requireAuthorizedSpeaker: prefs.requireAuthorizedSpeaker !== false,
    assistantRequireWakeWord: prefs.assistantRequireWakeWord !== false,
    assistantSpeakReplies: prefs.assistantSpeakReplies !== false,
    authorizedSpeakerUids: prefs.authorizedSpeakerUids || [],
    isolation: sttEngine.getSpeakerIsolationStatus(),
    speakers: speakerIdentifier.listSpeakers(),
    robosPeople: speakerIdentifier.listRobosPeople(),
  };
}

function broadcastSpeakerIsolationUpdate() {
  const payload = buildSpeakerIsolationPayload();
  broadcastToWindows('vp-hud-speaker-isolation', payload);
  if (voiceCommandsWindow && !voiceCommandsWindow.isDestroyed()) {
    try { voiceCommandsWindow.webContents.send('vp-speaker-isolation-updated', payload); } catch {}
  }
  return payload;
}

// Acoustic echo suppression gate
let echoCooldownUntil = 0;

ttsEngine.on('speaking-start', () => {
  echoCooldownUntil = Infinity;
});

ttsEngine.on('speaking-end', () => {
  echoCooldownUntil = Date.now() + 150;
  if (typeof sttEngine.resetRecordingBuffer === 'function') {
    sttEngine.resetRecordingBuffer();
  }
});

ttsEngine.on('speaking-stopped', () => {
  echoCooldownUntil = Date.now() + 100;
  if (typeof sttEngine.resetRecordingBuffer === 'function') {
    sttEngine.resetRecordingBuffer();
  }
});

sttEngine.on('interim-text', (data) => {
  try {
    const msg = (data && (data.text || data.msg)) || '';
    if (msg.trim()) {
      const analysis = defaultIntentResolver.resolveLikelySkills(msg);
      promptStore.recordLiveBubble({
        text: msg,
        isFinal: false,
        speakerId: data.speakerId || '',
        speakerName: data.speakerName || '',
        speakerConfidencePct: data.speakerConfidencePct || 0,
        likelySkills: analysis.likelySkills || [],
        isAmbient: Boolean(analysis.isAmbient),
        ambientReason: analysis.ambientReason || null,
      });
    }
  } catch {}
  broadcastToWindows('vp-hud-interim-text', data);
  broadcastToWindows('vp-event-interim-text', data);
});

async function executeDesktopAssistantWithRegistryFallback(query, options = {}) {
  const cleanQuery = String(query || '').trim();
  if (!cleanQuery) return { ok: false, error: 'Empty query' };

  const shouldTryGemini = options.enableGeminiAudioFallback !== false && !options._geminiFallbackAttempted;
  const result = await desktopAssistant.processQuery(cleanQuery, {
    ...options,
    enableGeminiAudioFallback: false,
    deferSpeakOnUnknown: true,
  });
  if (result.ok && result.turn && result.turn.skill && result.turn.skill !== 'unknown-command') {
    return result;
  }

  // Fallback to VoiceCommandsRegistry app/skill matchers so all registered app launchers also work in Assistant Mode
  const regMatch = voiceCommandsRegistry.matchCommand(cleanQuery);
  if (regMatch && regMatch.matched && regMatch.command) {
    const cmdRes = await handleExecuteVoiceCommand(regMatch.command.id, regMatch.args, cleanQuery);
    if (cmdRes && cmdRes.ok) {
      const doneText = cmdRes.actionDone || cmdRes.response || `Opened ${regMatch.command.title}.`;
      if (!options.silent && ttsEngine) {
        try { await ttsEngine.speak(doneText); } catch {}
      }
      return {
        ok: true,
        turn: {
          query: cleanQuery,
          response: doneText,
          actionDone: doneText,
          skill: regMatch.command.id,
          timestamp: new Date().toISOString(),
        },
      };
    }
  }

  // Local neural speech-denoiser retry (GTCRN + Parakeet TDT, ~350ms local) before calling Gemini:
  // strips background TV / fan / room noise when first-pass ASR didn't match a known command.
  if (shouldTryGemini && !options._denoiseRetryAttempted && process.env.ROBOS_TEST !== '1') {
    const rawWav = Buffer.isBuffer(options.utteranceWavBuffer) ? options.utteranceWavBuffer : null;
    if (rawWav && rawWav.length > 44 && typeof sttEngine.transcribeWavBuffer === 'function') {
      try {
        const denStt = await sttEngine.transcribeWavBuffer(rawWav, { denoise: true });
        if (denStt && denStt.denoised && denStt.text) {
          const denWake = (new WakeWordDetector({ enabled: true, cooldownMs: 0 })).processText(denStt.text);
          const denQuery = String((denWake.matched ? denWake.query : denStt.text) || '').trim();
          if (denQuery && denQuery.toLowerCase() !== cleanQuery.toLowerCase()) {
            const denRes = await executeDesktopAssistantWithRegistryFallback(denQuery, {
              ...options,
              _denoiseRetryAttempted: true,
              _geminiFallbackAttempted: true,
              enableGeminiAudioFallback: false,
            });
            if (denRes && denRes.ok && denRes.turn && denRes.turn.skill && denRes.turn.skill !== 'unknown-command') {
              console.log(`[robos-voice-server] GTCRN neural denoise rescued "${cleanQuery}" -> "${denQuery}"`);
              return denRes;
            }
          }
        }
      } catch {}
    }
  }

  // Gemini multimodal audio fallback: when local ASR + deterministic parsers could not recognize
  // the command, send the raw WAV audio snippet to Gemini to identify the intended canonical command.
  let geminiMeta = null;
  if (shouldTryGemini) {
    let wavBuf = Buffer.isBuffer(options.utteranceWavBuffer) ? options.utteranceWavBuffer : null;
    if (!wavBuf && options.wavPath) {
      try {
        if (fs.existsSync(options.wavPath)) wavBuf = fs.readFileSync(options.wavPath);
      } catch {}
    }

    if (wavBuf && wavBuf.length > 44) {
      try {
        const matchRes = await geminiAudioFallback.matchAudioCommand(wavBuf, {
          localTranscript: options.fullTranscript || cleanQuery,
          localQuery: cleanQuery,
          invoker: options.geminiInvoker,
          invokerVia: options.geminiInvokerVia,
          allowInTest: options.allowGeminiInTest,
        });
        geminiMeta = {
          used: false,
          ready: matchRes.ready !== false,
          via: matchRes.via || '',
          model: matchRes.model || '',
          originalQuery: cleanQuery,
          matchedCommand: matchRes.command || '',
          suggestedCommand: matchRes.suggestedCommand || '',
          transcript: matchRes.transcript || '',
          confidence: matchRes.confidence || 0,
          reason: matchRes.reason || '',
          setupHint: matchRes.setupHint || '',
          elapsedMs: matchRes.elapsedMs || 0,
        };

        if (matchRes.matched && matchRes.command) {
          console.log(`[robos-voice-server] Gemini audio fallback (${matchRes.via}, ${matchRes.elapsedMs}ms) matched "${cleanQuery}" -> "${matchRes.command}" (conf=${matchRes.confidence})`);
          const retryRes = await executeDesktopAssistantWithRegistryFallback(matchRes.command, {
            ...options,
            _geminiFallbackAttempted: true,
            enableGeminiAudioFallback: false,
          });
          if (retryRes && retryRes.ok && retryRes.turn && retryRes.turn.skill && retryRes.turn.skill !== 'unknown-command') {
            geminiMeta.used = true;
            retryRes.turn.geminiFallback = geminiMeta;
            retryRes.turn.data = retryRes.turn.data && typeof retryRes.turn.data === 'object'
              ? { ...retryRes.turn.data, geminiFallback: geminiMeta }
              : { result: retryRes.turn.data ?? null, geminiFallback: geminiMeta };
            return retryRes;
          }
          geminiMeta.reason = `Gemini suggested "${matchRes.command}", but it still did not match a RobOS command.`;
        } else if (matchRes.reason) {
          console.log(`[robos-voice-server] Gemini audio fallback did not rescue "${cleanQuery}": ${matchRes.reason}`);
        }
      } catch (err) {
        geminiMeta = {
          used: false,
          originalQuery: cleanQuery,
          reason: `Gemini audio fallback error: ${err.message}`,
        };
      }
    }
  }

  if (geminiMeta && result && result.turn) {
    result.turn.geminiFallback = geminiMeta;
    result.turn.data = result.turn.data && typeof result.turn.data === 'object'
      ? { ...result.turn.data, geminiFallback: geminiMeta }
      : { query: cleanQuery, recognized: false, geminiFallback: geminiMeta };
  }

  if (!options.silent && ttsEngine && result && result.turn && result.turn.response) {
    try { await ttsEngine.speak(result.turn.response); } catch {}
  }

  return result;
}

sttEngine.on('stream-text', async (data) => {
  const { _utteranceWavBuffer, ...publicData } = data || {};
  const msg = (publicData && (publicData.text || publicData.msg)) || '';
  const isFinal = Boolean(publicData && publicData.isFinal);

  try {
    if (msg.trim()) {
      const analysis = defaultIntentResolver.resolveLikelySkills(msg);
      promptStore.recordLiveBubble({
        text: msg,
        isFinal,
        speakerId: publicData.speakerId || '',
        speakerName: publicData.speakerName || '',
        speakerConfidencePct: publicData.speakerConfidencePct || 0,
        likelySkills: analysis.likelySkills || [],
        isAmbient: Boolean(analysis.isAmbient),
        ambientReason: analysis.ambientReason || null,
      });
    }
  } catch {}
  broadcastToWindows('vp-hud-stream-text', publicData);
  broadcastToWindows('vp-event-stream-text', publicData);

  if (!isFinal || !msg.trim()) return;
  if ((ttsEngine && ttsEngine.isSpeaking) || (echoCooldownUntil && Date.now() < echoCooldownUntil)) {
    return;
  }

  const prefs = promptStore.loadPrefs();
  if (prefs.voiceMode === 'journal') {
    // Journal Mode: record utterance into Voice Journal archive, never execute commands!
    if (process.env.ROBOS_TEST !== '1' || publicData.persistJournal) {
      try {
        const ctx = await contextProvider.getAggregatedContext();
        promptStore.savePrompt({
          text: msg,
          durationMs: publicData.elapsedMs || 0,
          device: sttEngine.configuredDevice || 'default',
          status: 'journal',
          metadata: {
            ...ctx,
            mode: 'journal',
            onlyRecordMe: Boolean(prefs.onlyRecordMe),
            speakerId: publicData.speakerId || '',
            speakerName: publicData.speakerName || '',
            speakerConfidencePct: publicData.speakerConfidencePct || 0,
          },
        });
      } catch {}
    }
    return;
  }

  // Assistant Mode: evaluate wake-word ("Commander, <command>") + Authorized User Command Gate!
  const requireWake = prefs.assistantRequireWakeWord !== false;
  const wakeRes = requireWake
    ? (new WakeWordDetector({ enabled: true, cooldownMs: 0 })).processText(msg)
    : { matched: true, trigger: 'Assistant', query: msg };

  if (!wakeRes.matched) return;
  const query = String(wakeRes.query || '').trim();
  const isGreetingOnly = !query ||
    /^(?:hi|hello|hey|howdy|what'?s\s+up|there|yes|yeah|um|uh)[!.?\s]*$/i.test(query) ||
    query.replace(/[^a-z0-9]/gi, '').length < 2;
  if (isGreetingOnly) return;

  const auth = speakerIdentifier.authorizeCommandExecution({
    wavBuffer: _utteranceWavBuffer,
    query,
    requireAuthorizedSpeaker: prefs.requireAuthorizedSpeaker !== false,
    authorizedSpeakerUids: prefs.authorizedSpeakerUids || [],
  });

  const bubbleId = publicData.bubble?.bubbleId || '';
  if (!auth.allowed) {
    broadcastToWindows('vp-hud-command-blocked', {
      bubbleId,
      query,
      transcript: msg,
      reason: auth.reason,
      message: auth.message,
      speakerId: auth.speakerId || '',
      speakerName: auth.speakerName || auth.closestSpeakerName || '',
      unauthorizedSpeaker: true,
    });
    return;
  }

  if (prefs.assistantSpeakReplies !== false) {
    try { ttsEngine.playWakePing(); } catch {}
  }

  const turnRes = await executeDesktopAssistantWithRegistryFallback(query, {
    silent: prefs.assistantSpeakReplies === false,
    utteranceWavBuffer: _utteranceWavBuffer,
    preIdentified: auth.speakerMatch,
  });
  const turn = turnRes.turn || {};
  if (turn.skill === 'speaker-id:enroll' || turn.skill === 'speaker-id:forget') {
    sttEngine.speakerIsolator.resetSession();
    broadcastSpeakerIsolationUpdate();
  }
  broadcastToWindows('vp-hud-assistant-result', {
    bubbleId,
    query,
    transcript: msg,
    ok: Boolean(turnRes.ok && turn.skill !== 'unknown-command'),
    response: turn.response || turnRes.response || '',
    actionDone: turn.actionDone || turnRes.actionDone || '',
    skill: turn.skill || '',
    speakerName: auth.speakerName || publicData.speakerName || '',
    overridden: Boolean(auth.overridden),
    error: turnRes.error || '',
  });
});

sttEngine.on('bubble', (data) => {
  try {
    const msg = (data && (data.msg || data.text)) || '';
    if (msg.trim()) {
      const analysis =
        data && (data.likelySkills !== undefined || data.isAmbient !== undefined)
          ? data
          : defaultIntentResolver.resolveLikelySkills(msg);
      promptStore.recordLiveBubble({
        id: data.bubbleId || data.id,
        text: msg,
        time: data.timestamp || data.time,
        isoTime: data.isoTime,
        isFinal: Boolean(data.isFinal),
        speakerId: data.speakerId || '',
        speakerName: data.speakerName || '',
        speakerConfidencePct: data.speakerConfidencePct || 0,
        likelySkills: analysis.likelySkills || [],
        isAmbient: Boolean(analysis.isAmbient),
        ambientReason: analysis.ambientReason || null,
      });
    }
  } catch {}
  broadcastToWindows('vp-hud-bubble', data);
  broadcastToWindows('vp-event-bubble', data);
});

sttEngine.on('activated', (data) => {
  try {
    promptStore.saveLiveBubbles({
      active: true,
      backgroundMode: Boolean(data && data.backgroundMode),
    });
  } catch {}
  broadcastToWindows('vp-hud-recording-state', { active: true, ...data });
  broadcastToWindows('vp-event-activated', data);
});

sttEngine.on('deactivated', (data) => {
  try {
    promptStore.saveLiveBubbles({
      active: false,
      backgroundMode: false,
      interimBubble: null,
    });
  } catch {}
  broadcastToWindows('vp-hud-recording-state', { active: false, ...data });
  broadcastToWindows('vp-event-deactivated', data);
});

sttEngine.on('voice-ignored', (data) => {
  broadcastToWindows('vp-hud-voice-ignored', data);
  if (voiceCommandsWindow && !voiceCommandsWindow.isDestroyed()) {
    try { voiceCommandsWindow.webContents.send('vp-speaker-voice-ignored', data); } catch {}
  }
});

sttEngine.on('interim-cleared', (data) => {
  broadcastToWindows('vp-hud-interim-cleared', data);
});

sttEngine.on('speaker-detected', (data) => {
  broadcastToWindows('vp-hud-speaker-detected', data);
});

desktopAssistant.on('state-change', (data) => {
  if (data.state === 'IDLE') {
    if (typeof wakeDetector.resetCooldown === 'function') {
      wakeDetector.resetCooldown();
    }
    if (typeof sttEngine.resetRecordingBuffer === 'function') {
      sttEngine.resetRecordingBuffer();
    }
  }
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('vp-event-assistant-state', data);
  }
  if (hudWindow && !hudWindow.isDestroyed()) {
    hudWindow.webContents.send('vp-hud-assistant-state', data);
  }
});

desktopAssistant.on('assistant-turn', (data) => {
  if (typeof sttEngine.resetRecordingBuffer === 'function') {
    sttEngine.resetRecordingBuffer();
  }
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('vp-event-assistant-turn', data);
  }
  if (hudWindow && !hudWindow.isDestroyed()) {
    hudWindow.webContents.send('vp-hud-assistant-turn', data);
  }
});

desktopAssistant.on('action-done', (data) => {
  if (hudWindow && !hudWindow.isDestroyed()) {
    hudWindow.webContents.send('vp-hud-action-done', data);
  }
});

desktopAssistant.on('wake-greeting', (data) => {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('vp-event-wake-greeting', data);
  }
  if (hudWindow && !hudWindow.isDestroyed()) {
    hudWindow.webContents.send('vp-hud-wake-greeting', data);
  }
});

desktopAssistant.on('show-hud', (data) => {
  showHudWindow();
  if (hudWindow && !hudWindow.isDestroyed()) {
    hudWindow.webContents.send('vp-hud-wake-greeting', data);
  }
});

wakeDetector.on('wake-word', async (data) => {
  const q = String((data && data.query) || '').trim();
  if (!q || /^(?:hi|hello|hey|howdy|what'?s\s+up|there)[!.?\s]*$/i.test(q)) {
    // Never trigger on standalone "Commander" without an actual trailing command
    wakeDetector.resetCooldown();
    return;
  }
  // Wake-word + command starts execution & displays floating HUD
  if (sttEngine.isBackgroundMode()) {
    sttEngine.setBackgroundMode(false);
  }
  if (!sttEngine.isActive()) {
    try {
      await sttEngine.activate({ backgroundMode: false });
    } catch {}
  }
  showHudWindow();
  // Clear the recording buffer so the wake word utterance doesn't linger into command dictation
  if (typeof sttEngine.resetRecordingBuffer === 'function') {
    sttEngine.resetRecordingBuffer();
  }
  await desktopAssistant.handleWakeWord(data);
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('vp-event-wake-word', data);
  }
});

// Optional dom-snapshot integration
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

function parseBody(req) {
  return new Promise((resolve) => {
    let body = '';
    req.on('data', chunk => { body += chunk; });
    req.on('end', () => {
      if (!body.trim()) return resolve({});
      try {
        resolve(JSON.parse(body));
      } catch {
        resolve({ text: body });
      }
    });
    req.on('error', () => resolve({}));
  });
}

/**
 * Handle speech-to-text dictation and automatically capture RobOS app context
 */
async function handleDictation(input, options = {}) {
  const prefs = promptStore.loadPrefs();
  const sttResult = await sttEngine.processDictation(input, options);

  // Automatically gather active RobOS app context
  const context = await contextProvider.getAggregatedContext();

  const promptEntry = {
    text: sttResult.text,
    durationMs: sttResult.durationMs,
    device: sttResult.device || prefs.configuredDevice || 'default',
    status: 'recorded',
    metadata: {
      ...context,
      confidence: sttResult.confidence,
      sttEngine: 'robos-voice-stt',
    },
  };

  const savedPrompt = promptStore.savePrompt(promptEntry);
  try {
    const analysis = defaultIntentResolver.resolveLikelySkills(savedPrompt.text || '', context);
    promptStore.recordLiveBubble({
      id: savedPrompt.id,
      text: savedPrompt.text,
      isoTime: savedPrompt.timestamp,
      isFinal: true,
      likelySkills: analysis.likelySkills || [],
      isAmbient: Boolean(analysis.isAmbient),
      ambientReason: analysis.ambientReason || null,
    });
  } catch {}

  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('vp-event-dictation', savedPrompt);
  }

  return savedPrompt;
}

/**
 * Handle streaming dictated text to a RobOS agent
 */
async function handleAgentStream(payload = {}) {
  const text = (payload.text || '').trim();
  const agentId = payload.agentId || 'fast-reactive';
  const isAuto = Boolean(payload.isAuto);

  if (!text) {
    return { ok: false, error: 'text is required' };
  }

  const context = payload.context || (await contextProvider.getAggregatedContext());
  let agentResponseText = '';
  let usedAgent = agentId;

  if (agentId !== 'fast-reactive') {
    try {
      let aiAgent = null;
      const agentPaths = [
        path.resolve(__dirname, '..', 'robos-lib', 'ai-agent'),
        '/usr/local/share/robos/robos-lib/ai-agent',
      ];
      for (const p of agentPaths) {
        try { aiAgent = require(p); break; } catch {}
      }
      if (aiAgent && typeof aiAgent.ask === 'function') {
        const promptWithContext = `Context: ${context.summary || 'RobOS Workspace'}\nUser voice prompt: "${text}"`;
        const res = await aiAgent.ask(promptWithContext, { providerId: agentId });
        if (res && res.ok) {
          agentResponseText = res.text;
        } else {
          agentResponseText = `Agent received: "${text}" (processed with ${agentId})`;
        }
      } else {
        agentResponseText = `Agent received: "${text}" (processed with ${agentId})`;
      }
    } catch (err) {
      agentResponseText = `Agent received: "${text}" (processed with ${agentId})`;
    }
  } else {
    agentResponseText = `[Fast Reactive Assistant] Processed: "${text}"`;
  }

  const eventPayload = {
    type: 'agent_stream',
    agentId: usedAgent,
    text,
    response: agentResponseText,
    context,
    isAuto,
    timestamp: new Date().toISOString(),
  };

  sttEngine.emit('interim-text', {
    type: 'agent_stream',
    agentId: usedAgent,
    text,
    agentResponse: agentResponseText,
    isFinal: true,
  });

  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('vp-event-agent-response', eventPayload);
  }

  return { ok: true, agentId: usedAgent, text, response: agentResponseText, context };
}

/**
 * Handle executing a matched voice command
 */
async function handleExecuteVoiceCommand(commandId, args = '', text = '') {
  const cmd = voiceCommandsRegistry.getCommand(commandId);
  if (!cmd) {
    return { ok: false, error: `Command not found: ${commandId}` };
  }

  const context = await contextProvider.getAggregatedContext();

  if (cmd.targetType === 'app') {
    return desktopAssistant.skillsExecutor.executeOpenApp(cmd.targetId);
  }

  const query = (cmd.targetId === 'shopping-lists' && text)
    ? text
    : (args ? `${cmd.matchers[0]} ${args}` : (text || cmd.matchers[0]));
  return desktopAssistant.skillsExecutor.executeCommand(query, context, { ttsEngine });
}

/**
 * Starts HTTP REST API Server on port 19188
 */
function startApiServer(overridePort) {
  if (overridePort) {
    currentApiPort = overridePort;
  } else if (process.env.ROBOS_VOICE_PORT) {
    currentApiPort = parseInt(process.env.ROBOS_VOICE_PORT, 10);
  }
  if (apiServer) return apiServer;

  apiServer = http.createServer(async (req, res) => {
    const urlObj = new URL(req.url, `http://localhost:${currentApiPort}`);
    const pathname = urlObj.pathname;
    const method = req.method.toUpperCase();

    res.setHeader('Content-Type', 'application/json');
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, DELETE, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

    if (method === 'OPTIONS') {
      res.writeHead(204);
      return res.end();
    }

    try {
      // 1. GET /api/status
      if (pathname === '/api/status' && method === 'GET') {
        const activeWin = await contextProvider.getActiveWindow();
        const prefs = promptStore.loadPrefs();
        const prompts = promptStore.loadPrompts();
        res.writeHead(200);
        return res.end(JSON.stringify({
          ok: true,
          active: sttEngine.isActive(),
          backgroundMode: sttEngine.isBackgroundMode(),
          configuredDevice: prefs.configuredDevice,
          activeApp: activeWin.appId || 'desktop',
          activeWindowTitle: activeWin.title,
          totalPrompts: prompts.length,
          interimText: sttEngine.lastInterimText || '',
          port: currentApiPort,
          ttsEngine: ttsEngine.getPrefs().engine,
          assistantState: desktopAssistant.getState(),
          wakeWordEnabled: wakeDetector.isEnabled(),
          geminiFallback: (() => {
            const st = geminiAudioFallback.getGeminiAuthStatus();
            return {
              ready: st.ready,
              enabled: st.enabled,
              activeBackend: st.activeBackend,
              model: st.model,
              signedInAccount: st.signedInAccount,
            };
          })(),
        }));
      }

      // 1.1 GET /api/stream — Server-Sent Events (SSE) for live streaming dictation
      if (pathname === '/api/stream' && method === 'GET') {
        res.writeHead(200, {
          'Content-Type': 'text/event-stream',
          'Cache-Control': 'no-cache',
          'Connection': 'keep-alive',
        });
        const onStream = (data) => {
          const { _utteranceWavBuffer: _ignoredBuf, ...ssePayload } = data || {};
          try { res.write(`data: ${JSON.stringify(ssePayload)}\n\n`); } catch {}
        };
        sttEngine.on('stream-text', onStream);
        sttEngine.on('interim-text', onStream);
        sttEngine.on('bubble', onStream);
        req.on('close', () => {
          sttEngine.off('stream-text', onStream);
          sttEngine.off('interim-text', onStream);
          sttEngine.off('bubble', onStream);
        });
        return;
      }

      // 2. POST /api/activate
      if (pathname === '/api/activate' && method === 'POST') {
        const body = await parseBody(req);
        if (body && typeof body === 'object') {
          sttEngine.setContext(body);
        }
        const result = await sttEngine.activate(body);
        showHudWindow();
        if (mainWindow && !mainWindow.isDestroyed()) {
          mainWindow.webContents.send('vp-event-activated', result);
        }
        res.writeHead(200);
        return res.end(JSON.stringify(result));
      }

      // 3. POST /api/deactivate
      if (pathname === '/api/deactivate' && method === 'POST') {
        const result = await sttEngine.deactivate();
        let promptEntry = null;
        if (!result.backgroundMode && result.text && result.text.trim()) {
          promptEntry = await handleDictation(result.text, {
            durationMs: result.durationMs,
            confidence: 0.95,
            device: sttEngine.configuredDevice,
          });
        }
        const fullResult = { ...result, prompt: promptEntry };
        if (mainWindow && !mainWindow.isDestroyed()) {
          mainWindow.webContents.send('vp-event-deactivated', fullResult);
        }
        res.writeHead(200);
        return res.end(JSON.stringify(fullResult));
      }

      // 4. GET /api/context — query active RobOS app context in real-time
      if (pathname === '/api/context' && method === 'GET') {
        const context = await contextProvider.getAggregatedContext();
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, context }));
      }

      // 5. POST /api/dictate — dictate speech to text + attach active app context + save
      if (pathname === '/api/dictate' && method === 'POST') {
        const body = await parseBody(req);
        if (!body || (!body.text && typeof body !== 'string')) {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'text or payload required' }));
        }
        const prompt = await handleDictation(body.text ? body.text : body, body);
        res.writeHead(201);
        return res.end(JSON.stringify({ ok: true, prompt }));
      }

      // 5.1 POST /api/agent-stream — stream text to a RobOS agent
      if (pathname === '/api/agent-stream' && method === 'POST') {
        const body = await parseBody(req);
        const result = await handleAgentStream(body);
        res.writeHead(result.ok ? 200 : 400);
        return res.end(JSON.stringify(result));
      }

      // 6. GET /api/prompts — list saved prompts
      if (pathname === '/api/prompts' && method === 'GET') {
        let prompts = promptStore.loadPrompts();
        const appFilter = urlObj.searchParams.get('app');
        if (appFilter) {
          prompts = prompts.filter(p => p.metadata?.activeApp?.appId === appFilter);
        }
        const limit = parseInt(urlObj.searchParams.get('limit') || '100', 10);
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, count: prompts.length, prompts: prompts.slice(0, limit) }));
      }

      // 7. GET /api/prompts/:id or DELETE /api/prompts/:id
      const promptMatch = pathname.match(/^\/api\/prompts\/([^/]+)$/);
      if (promptMatch) {
        const promptId = promptMatch[1];
        if (method === 'GET') {
          const p = promptStore.getPrompt(promptId);
          if (!p) { res.writeHead(404); return res.end(JSON.stringify({ ok: false, error: 'Prompt not found' })); }
          res.writeHead(200);
          return res.end(JSON.stringify({ ok: true, prompt: p }));
        }
        if (method === 'DELETE') {
          promptStore.deletePrompt(promptId);
          res.writeHead(200);
          return res.end(JSON.stringify({ ok: true, deletedId: promptId }));
        }
      }

      // 8. DELETE /api/prompts — clear all prompts
      if (pathname === '/api/prompts' && method === 'DELETE') {
        promptStore.clearPrompts();
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, cleared: true }));
      }

      // 9. GET /api/devices — enumerate capture devices
      if (pathname === '/api/devices' && method === 'GET') {
        const devices = await sttEngine.listDevices();
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, devices }));
      }

      // 10. GET /api/config & POST /api/config
      if (pathname === '/api/config') {
        if (method === 'GET') {
          res.writeHead(200);
          return res.end(JSON.stringify({ ok: true, config: promptStore.loadPrefs() }));
        }
        if (method === 'POST') {
          const body = await parseBody(req);
          const updated = promptStore.savePrefs(body);
          if (body.configuredDevice) {
            sttEngine.setDevice(body.configuredDevice);
          }
          if (
            body.isolateMainSpeaker !== undefined ||
            body.targetSpeakerUid !== undefined ||
            body.speakerIsolationSensitivity !== undefined
          ) {
            sttEngine.configureSpeakerIsolation(updated);
            broadcastSpeakerIsolationUpdate();
          }
          res.writeHead(200);
          return res.end(JSON.stringify({ ok: true, config: updated }));
        }
      }

      // 10.1 POST /api/speak or POST /api/tts/speak — outgoing speech synthesis
      if ((pathname === '/api/speak' || pathname === '/api/tts/speak') && method === 'POST') {
        const body = await parseBody(req);
        const text = typeof body === 'string' ? body : (body.text || '');
        const result = await ttsEngine.speak(text, typeof body === 'object' ? body : {});
        res.writeHead(result.ok ? 200 : 400);
        return res.end(JSON.stringify(result));
      }

      // 10.2 POST /api/stop-speaking — stop active audio playback
      if (pathname === '/api/stop-speaking' && method === 'POST') {
        ttsEngine.stop();
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, stopped: true }));
      }

      // 10.3 GET /api/voices — enumerate available TTS voices
      if (pathname === '/api/voices' && method === 'GET') {
        const voices = await ttsEngine.listVoices();
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, voices }));
      }

      // 10.4 GET /api/tts/config & POST /api/tts/config — TTS preferences
      if (pathname === '/api/tts/config') {
        if (method === 'GET') {
          res.writeHead(200);
          return res.end(JSON.stringify({ ok: true, config: ttsEngine.getPrefs() }));
        }
        if (method === 'POST') {
          const body = await parseBody(req);
          const updated = ttsEngine.savePrefs(body);
          res.writeHead(200);
          return res.end(JSON.stringify({ ok: true, config: updated }));
        }
      }

      // 10.5 POST /api/background/start & POST /api/background/stop — ephemeral stream mode
      if (pathname === '/api/background/start' && method === 'POST') {
        const body = await parseBody(req);
        const result = await sttEngine.activate({ ...body, backgroundMode: true });
        if (mainWindow && !mainWindow.isDestroyed()) {
          mainWindow.webContents.send('vp-event-activated', result);
        }
        res.writeHead(200);
        return res.end(JSON.stringify(result));
      }

      if (pathname === '/api/background/stop' && method === 'POST') {
        const result = await sttEngine.deactivate();
        if (mainWindow && !mainWindow.isDestroyed()) {
          mainWindow.webContents.send('vp-event-deactivated', result);
        }
        res.writeHead(200);
        return res.end(JSON.stringify(result));
      }

      // 10.6 POST /api/assistant/chat — interact directly with Desktop Assistant
      if (pathname === '/api/assistant/chat' && method === 'POST') {
        const body = await parseBody(req);
        const query = typeof body === 'string' ? body : (body.message || body.text || body.query || '');
        const result = await desktopAssistant.processQuery(query, typeof body === 'object' ? body : {});
        res.writeHead(result.ok ? 200 : 400);
        return res.end(JSON.stringify(result));
      }

      // 10.7 GET /api/assistant/history & DELETE /api/assistant/history
      if (pathname === '/api/assistant/history') {
        if (method === 'GET') {
          res.writeHead(200);
          return res.end(JSON.stringify({ ok: true, history: desktopAssistant.getHistory() }));
        }
        if (method === 'DELETE') {
          const result = desktopAssistant.clearHistory();
          res.writeHead(200);
          return res.end(JSON.stringify(result));
        }
      }

      // 10.8 POST /api/wake-word/toggle — enable or disable wake-word detection
      if (pathname === '/api/wake-word/toggle' && method === 'POST') {
        const body = await parseBody(req);
        const enabled = body.enabled !== false;
        wakeDetector.setEnabled(enabled);
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, enabled: wakeDetector.isEnabled() }));
      }

      // 10.9 POST /api/stream/simulate — push simulated speech chunk into the stream
      if (pathname === '/api/stream/simulate' && method === 'POST') {
        const body = await parseBody(req);
        const text = typeof body === 'string' ? body : (body.text || '');
        const isFinal = Boolean(body.isFinal);
        const extra = typeof body === 'object' && body !== null ? { ...body } : {};
        delete extra.text;
        delete extra.isFinal;
        const chunk = sttEngine.simulateStreamChunk(text, isFinal, extra);
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, chunk }));
      }

      // 10.9a GET /api/mode & POST /api/mode — switch between Journal Mode & Assistant Mode
      if (pathname === '/api/mode') {
        if (method === 'GET') {
          res.writeHead(200);
          return res.end(JSON.stringify(buildSpeakerIsolationPayload()));
        }
        if (method === 'POST') {
          const body = await parseBody(req);
          const patch = {};
          if (body.voiceMode !== undefined || body.mode !== undefined) {
            patch.voiceMode = (body.voiceMode || body.mode) === 'assistant' ? 'assistant' : 'journal';
          }
          if (body.onlyRecordMe !== undefined) patch.onlyRecordMe = Boolean(body.onlyRecordMe);
          if (body.requireAuthorizedSpeaker !== undefined) patch.requireAuthorizedSpeaker = Boolean(body.requireAuthorizedSpeaker);
          if (body.assistantRequireWakeWord !== undefined) patch.assistantRequireWakeWord = Boolean(body.assistantRequireWakeWord);
          if (body.assistantSpeakReplies !== undefined) patch.assistantSpeakReplies = Boolean(body.assistantSpeakReplies);
          const saved = promptStore.savePrefs(patch);
          sttEngine.configureSpeakerIsolation(saved);
          const payload = broadcastSpeakerIsolationUpdate();
          res.writeHead(200);
          return res.end(JSON.stringify({ ...payload, prefs: saved }));
        }
      }

      // 10.9b GET /api/bubbles, POST /api/bubbles, DELETE /api/bubbles — live RobOS Voice dialogue bubbles
      if (pathname === '/api/bubbles') {
        if (method === 'GET') {
          const live = promptStore.loadLiveBubbles();
          res.writeHead(200);
          return res.end(
            JSON.stringify({
              ok: true,
              ...live,
              active: sttEngine.isActive(),
              backgroundMode: sttEngine.isBackgroundMode(),
              assistantState: desktopAssistant.getState(),
            })
          );
        }
        if (method === 'POST') {
          const body = await parseBody(req);
          const msg = typeof body === 'string' ? body : body.text || body.msg || '';
          const isFinal = body && body.isFinal !== undefined ? Boolean(body.isFinal) : true;
          const analysis = defaultIntentResolver.resolveLikelySkills(msg);
          const updated = promptStore.recordLiveBubble({
            ...(typeof body === 'object' ? body : {}),
            text: msg,
            isFinal,
            likelySkills: (body && body.likelySkills) || analysis.likelySkills || [],
            isAmbient: body && body.isAmbient !== undefined ? Boolean(body.isAmbient) : Boolean(analysis.isAmbient),
            ambientReason: (body && body.ambientReason) || analysis.ambientReason || null,
          });
          res.writeHead(200);
          return res.end(JSON.stringify({ ok: true, ...updated }));
        }
        if (method === 'DELETE') {
          const cleared = promptStore.clearLiveBubbles();
          res.writeHead(200);
          return res.end(JSON.stringify({ ok: true, ...cleared }));
        }
      }

      // 10.10 GET /api/skills & POST /api/skills/execute — execute RobOS skills via voice/API
      if (pathname === '/api/skills' && method === 'GET') {
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, skills: desktopAssistant.skillsExecutor.getSupportedSkills() }));
      }

      if (pathname === '/api/skills/execute' && method === 'POST') {
        const body = await parseBody(req);
        const command = typeof body === 'string' ? body : (body.command || body.query || body.message || '');
        const context = await contextProvider.getAggregatedContext();
        const result = await desktopAssistant.skillsExecutor.executeCommand(command, context, typeof body === 'object' ? body : {});
        res.writeHead(result.ok ? 200 : 400);
        return res.end(JSON.stringify(result));
      }

      // 10.10b POST /api/skills/resolve — evaluate bubble text against available skills and ambient noise
      if (pathname === '/api/skills/resolve' && method === 'POST') {
        const body = await parseBody(req);
        const msg = typeof body === 'string' ? body : (body.msg || body.text || body.query || '');
        const ctx = typeof body === 'object' && body.context ? body.context : (await contextProvider.getAggregatedContext());
        const result = defaultIntentResolver.resolveLikelySkills(msg, ctx);
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, msg, ...result }));
      }

      // 10.11 Voice Activated Commands endpoints
      if (pathname === '/api/voice-commands' && method === 'GET') {
        const q = urlObj.searchParams.get('q') || '';
        const category = urlObj.searchParams.get('category') || 'all';
        const commands = voiceCommandsRegistry.searchCommands(q, category);
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, count: commands.length, commands }));
      }

      if (pathname === '/api/voice-commands/match' && method === 'POST') {
        const body = await parseBody(req);
        const matchText = typeof body === 'string' ? body : (body.text || body.query || '');
        const match = voiceCommandsRegistry.matchCommand(matchText);
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, ...match }));
      }

      if (pathname === '/api/voice-commands/execute' && method === 'POST') {
        const body = await parseBody(req);
        const commandId = typeof body === 'object' ? body.commandId : null;
        const args = typeof body === 'object' ? (body.args || '') : '';
        const rawText = typeof body === 'object' ? (body.text || '') : '';
        const result = await handleExecuteVoiceCommand(commandId, args, rawText);
        res.writeHead(result.ok ? 200 : 400);
        return res.end(JSON.stringify(result));
      }

      if (pathname === '/api/voice-commands/window/open' && method === 'POST') {
        showVoiceCommandsWindow();
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, open: true }));
      }

      if (pathname === '/api/voice-commands/window/close' && method === 'POST') {
        hideVoiceCommandsWindow();
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, open: false }));
      }

      if (pathname === '/api/voice-commands/window/toggle' && method === 'POST') {
        const resToggle = toggleVoiceCommandsWindow();
        res.writeHead(200);
        return res.end(JSON.stringify(resToggle));
      }

      if (pathname === '/api/voice-commands/window/status' && method === 'GET') {
        const isOpen = Boolean(voiceCommandsWindow && !voiceCommandsWindow.isDestroyed() && voiceCommandsWindow.isVisible());
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, open: isOpen }));
      }

      // 10.115 Speaker Identification, RobOS User Voice Profiles & Crowded-Room Isolation (/api/speakers/*)
      if (pathname === '/api/speakers' && method === 'GET') {
        res.writeHead(200);
        return res.end(JSON.stringify({
          ok: true,
          engine: speakerIdentifier.getEngineName(),
          activeUserUid: speakerIdentifier.getActiveUserUid(),
          isolation: sttEngine.getSpeakerIsolationStatus(),
          speakers: speakerIdentifier.listSpeakers(),
          robosPeople: speakerIdentifier.listRobosPeople(),
        }));
      }

      if (pathname === '/api/speakers/isolation') {
        if (method === 'GET') {
          res.writeHead(200);
          return res.end(JSON.stringify(buildSpeakerIsolationPayload()));
        }
        if (method === 'POST') {
          const body = await parseBody(req);
          const patch = {};
          if (body.voiceMode !== undefined || body.mode !== undefined) {
            patch.voiceMode = (body.voiceMode || body.mode) === 'assistant' ? 'assistant' : 'journal';
          }
          if (body.onlyRecordMe !== undefined) patch.onlyRecordMe = Boolean(body.onlyRecordMe);
          if (body.isolateMainSpeaker !== undefined) patch.isolateMainSpeaker = Boolean(body.isolateMainSpeaker);
          if (body.enabled !== undefined) patch.isolateMainSpeaker = Boolean(body.enabled);
          if (body.requireAuthorizedSpeaker !== undefined) patch.requireAuthorizedSpeaker = Boolean(body.requireAuthorizedSpeaker);
          if (body.assistantRequireWakeWord !== undefined) patch.assistantRequireWakeWord = Boolean(body.assistantRequireWakeWord);
          if (body.assistantSpeakReplies !== undefined) patch.assistantSpeakReplies = Boolean(body.assistantSpeakReplies);
          if (Array.isArray(body.authorizedSpeakerUids)) patch.authorizedSpeakerUids = body.authorizedSpeakerUids;
          if (body.targetSpeakerUid !== undefined) patch.targetSpeakerUid = String(body.targetSpeakerUid || '').trim();
          if (body.targetUserUid !== undefined) patch.targetSpeakerUid = String(body.targetUserUid || '').trim();
          if (body.speakerIsolationSensitivity !== undefined) patch.speakerIsolationSensitivity = String(body.speakerIsolationSensitivity);
          if (body.sensitivity !== undefined) patch.speakerIsolationSensitivity = String(body.sensitivity);
          const updatedPrefs = promptStore.savePrefs(patch);
          sttEngine.configureSpeakerIsolation(updatedPrefs);
          const payload = broadcastSpeakerIsolationUpdate();
          res.writeHead(200);
          return res.end(JSON.stringify({ ...payload, prefs: updatedPrefs }));
        }
      }

      if (pathname === '/api/speakers/authorization' && method === 'POST') {
        const body = await parseBody(req);
        if (body && body.target !== undefined) {
          speakerIdentifier.setSpeakerCommandAuthorization(String(body.target), body.authorizedForCommands !== false);
        }
        const patch = {};
        if (body && body.requireAuthorizedSpeaker !== undefined) {
          patch.requireAuthorizedSpeaker = Boolean(body.requireAuthorizedSpeaker);
        }
        if (body && Array.isArray(body.authorizedSpeakerUids)) {
          patch.authorizedSpeakerUids = body.authorizedSpeakerUids;
        }
        const updatedPrefs = Object.keys(patch).length ? promptStore.savePrefs(patch) : promptStore.loadPrefs();
        const payload = broadcastSpeakerIsolationUpdate();
        res.writeHead(200);
        return res.end(JSON.stringify({ ...payload, prefs: updatedPrefs }));
      }

      if (pathname === '/api/speakers/verify' && method === 'POST') {
        const body = await parseBody(req);
        const wavB64 = typeof body === 'object' ? String(body.audioWavBase64 || '').trim() : '';
        if (!wavB64) {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'audioWavBase64 is required' }));
        }
        const target = typeof body === 'object' ? String(body.target || body.targetUserUid || body.name || '').trim() : '';
        const verRes = speakerIdentifier.verifySpeaker(Buffer.from(wavB64, 'base64'), target, {
          threshold: body && body.threshold !== undefined ? Number(body.threshold) : undefined,
        });
        res.writeHead(200);
        return res.end(JSON.stringify(verRes));
      }

      if (pathname === '/api/speakers/enroll' && method === 'POST') {
        const body = await parseBody(req);
        const name = typeof body === 'object' ? String(body.name || body.speakerName || '').trim() : '';
        const wavB64 = typeof body === 'object' ? String(body.audioWavBase64 || '').trim() : '';
        if (!name || !wavB64) {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'name and audioWavBase64 are required' }));
        }
        const enrolled = speakerIdentifier.enrollWav(Buffer.from(wavB64, 'base64'), name);
        if (enrolled.ok) {
          sttEngine.speakerIsolator.resetSession();
          broadcastSpeakerIsolationUpdate();
        }
        res.writeHead(enrolled.ok ? 200 : 400);
        return res.end(JSON.stringify(enrolled));
      }

      if (pathname === '/api/speakers/identify' && method === 'POST') {
        const body = await parseBody(req);
        const wavB64 = typeof body === 'object' ? String(body.audioWavBase64 || '').trim() : '';
        if (!wavB64) {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'audioWavBase64 is required' }));
        }
        const idRes = speakerIdentifier.identifyWav(Buffer.from(wavB64, 'base64'), {
          threshold: body && body.threshold !== undefined ? Number(body.threshold) : undefined,
        });
        res.writeHead(200);
        return res.end(JSON.stringify(idRes));
      }

      if (pathname === '/api/speakers/remove' && method === 'POST') {
        const body = await parseBody(req);
        const name = typeof body === 'string' ? body : String((body && (body.name || body.speakerId)) || '');
        const rem = speakerIdentifier.removeSpeaker(name);
        if (rem.ok) {
          sttEngine.speakerIsolator.resetSession();
          broadcastSpeakerIsolationUpdate();
        }
        res.writeHead(rem.ok ? 200 : 404);
        return res.end(JSON.stringify(rem));
      }

      const spkDelMatch = pathname.match(/^\/api\/speakers\/([^/]+)$/);
      if (spkDelMatch && method === 'DELETE') {
        const rem = speakerIdentifier.removeSpeaker(decodeURIComponent(spkDelMatch[1]));
        if (rem.ok) {
          sttEngine.speakerIsolator.resetSession();
          broadcastSpeakerIsolationUpdate();
        }
        res.writeHead(rem.ok ? 200 : 404);
        return res.end(JSON.stringify(rem));
      }

      // 10.12 RobOS Assistant Phone Hub & Turn Bridge (packages/robos-assistant-android)
      if (pathname === '/api/robos-assistant-hub' && method === 'GET') {
        const deviceUuid = urlObj.searchParams.get('deviceUuid') || '';
        if (deviceUuid) {
          upsertAssistantNode({
            deviceUuid,
            assistantName: urlObj.searchParams.get('assistantName') || '',
            room: urlObj.searchParams.get('room') || '',
            phonePort: urlObj.searchParams.get('phonePort') || '8090',
          }, req.socket && req.socket.remoteAddress);
        }
        const ttsPrefs = ttsEngine.getPrefs();
        const geminiStatus = geminiAudioFallback.getGeminiAuthStatus();
        const asrInfo = (() => {
          try {
            const { getFastAsrRecognizer } = require('./lib/stt-engine');
            const fast = getFastAsrRecognizer();
            return fast ? { engine: fast.engine || 'sherpa-onnx', modelId: fast.modelId } : { engine: 'whisper', modelId: 'Xenova/whisper-base.en' };
          } catch {
            return { engine: 'whisper', modelId: 'Xenova/whisper-base.en' };
          }
        })();
        res.writeHead(200);
        return res.end(JSON.stringify({
          ok: true,
          service: 'robos-voice-server',
          hostname: os.hostname(),
          port: currentApiPort,
          assistantState: desktopAssistant.getState(),
          ttsEngine: ttsPrefs.engine || 'kokoro',
          voice: ttsPrefs.voice || 'af_heart',
          asrEngine: asrInfo.engine,
          asrModel: asrInfo.modelId,
          wakeWordEnabled: wakeDetector.isEnabled(),
          geminiFallback: {
            ready: geminiStatus.ready,
            enabled: geminiStatus.enabled,
            activeBackend: geminiStatus.activeBackend,
            model: geminiStatus.model,
            signedInAccount: geminiStatus.signedInAccount,
            reason: geminiStatus.reason,
          },
          connectedAssistants: listActiveAssistantNodes(),
        }));
      }

      // 10.12b Gemini Audio Command Fallback status, config & test endpoints
      if (pathname === '/api/gemini/status' && method === 'GET') {
        const status = geminiAudioFallback.getGeminiAuthStatus();
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, ...status }));
      }

      if (pathname === '/api/gemini/config' && method === 'POST') {
        const body = await parseBody(req);
        if (!body || typeof body !== 'object') {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'JSON object body required' }));
        }
        const saved = geminiAudioFallback.saveConfig(body);
        const status = geminiAudioFallback.getGeminiAuthStatus();
        res.writeHead(200);
        return res.end(JSON.stringify({
          ok: true,
          config: { ...saved, apiKey: saved.apiKey ? '***configured***' : '' },
          status,
        }));
      }

      if (pathname === '/api/gemini/match-audio' && method === 'POST') {
        const body = await parseBody(req);
        const wavB64 = body && typeof body === 'object' ? String(body.audioWavBase64 || '') : '';
        if (!wavB64) {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'audioWavBase64 is required' }));
        }
        const matchRes = await geminiAudioFallback.matchAudioCommand(Buffer.from(wavB64, 'base64'), {
          localTranscript: body.localTranscript || body.transcript || '',
          localQuery: body.localQuery || body.query || '',
          model: body.model,
          timeoutMs: body.timeoutMs,
          minConfidence: body.minConfidence,
        });
        res.writeHead(200);
        return res.end(JSON.stringify(matchRes));
      }

      if (pathname === '/api/assistant-nodes' && method === 'GET') {
        res.writeHead(200);
        return res.end(JSON.stringify({ ok: true, nodes: listActiveAssistantNodes() }));
      }

      if (pathname === '/api/assistant-nodes/register' && method === 'POST') {
        const body = await parseBody(req);
        const node = upsertAssistantNode(body, req.socket && req.socket.remoteAddress);
        if (!node) {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'deviceUuid is required' }));
        }
        res.writeHead(200);
        return res.end(JSON.stringify({
          ok: true,
          service: 'robos-voice-server',
          hostname: os.hostname(),
          port: currentApiPort,
          node,
        }));
      }

      if (pathname === '/api/tts/wake-ping' && method === 'GET') {
        const pingBuf = ttsEngine.getWakePingWavBuffer();
        res.writeHead(200);
        return res.end(JSON.stringify({
          ok: true,
          durationMs: 190,
          audioWavBase64: pingBuf.toString('base64'),
        }));
      }

      if (pathname === '/api/tts/synthesize' && method === 'POST') {
        const body = await parseBody(req);
        const text = typeof body === 'string' ? body : (body.text || '');
        if (!String(text).trim()) {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'text is required' }));
        }
        const synth = await ttsEngine.synthesize(text, typeof body === 'object' ? body : {});
        const wavBuf = (synth && synth.filePath && fs.existsSync(synth.filePath))
          ? fs.readFileSync(synth.filePath)
          : Buffer.alloc(0);
        res.writeHead(200);
        return res.end(JSON.stringify({
          ok: true,
          engine: synth.engine || ttsEngine.getPrefs().engine,
          durationMs: synth.durationMs || 0,
          audioWavBase64: wavBuf.toString('base64'),
        }));
      }

      if (pathname === '/api/assistant/phone-turn' && method === 'POST') {
        const body = await parseBody(req);
        if (body && typeof body === 'object' && body.deviceUuid) {
          upsertAssistantNode(body, req.socket && req.socket.remoteAddress);
        }
        const query = typeof body === 'string'
          ? body
          : (body.query || body.message || body.text || '');
        if (!String(query).trim()) {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'query is required' }));
        }
        const speakOnServer = Boolean(body && typeof body === 'object' && body.speakOnServer);
        const returnAudio = !body || typeof body !== 'object' || body.returnAudio !== false;
        const result = await desktopAssistant.processQuery(query, {
          ...(typeof body === 'object' ? body : {}),
          silent: !speakOnServer,
        });
        if (!result.ok) {
          res.writeHead(400);
          return res.end(JSON.stringify(result));
        }
        const turn = result.turn || {};
        let audioWavBase64 = '';
        let audioDurationMs = 0;
        let audioEngine = '';
        if (returnAudio && turn.response) {
          try {
            const synth = await ttsEngine.synthesize(turn.response, {
              mockAudio: Boolean(body && body.mockAudio),
            });
            if (synth && synth.filePath && fs.existsSync(synth.filePath)) {
              audioWavBase64 = fs.readFileSync(synth.filePath).toString('base64');
              audioDurationMs = synth.durationMs || 0;
              audioEngine = synth.engine || '';
            }
          } catch {}
        }
        res.writeHead(200);
        return res.end(JSON.stringify({
          ok: true,
          turn,
          response: turn.response || '',
          skill: turn.skill || '',
          actionDone: turn.actionDone || '',
          audioWavBase64,
          audioDurationMs,
          audioEngine,
        }));
      }

      // Server-side fast Moonshine/Whisper audio processing + "Commander" wake-word & action execution for connected phones
      if (pathname === '/api/assistant/process-audio' && method === 'POST') {
        const reqStartMs = Date.now();
        const body = await parseBody(req);
        if (body && typeof body === 'object' && body.deviceUuid) {
          upsertAssistantNode(body, req.socket && req.socket.remoteAddress);
        }
        const wavB64 = body && typeof body === 'object' ? String(body.audioWavBase64 || '') : '';
        if (!wavB64 && !(body && body.mockTranscript !== undefined)) {
          res.writeHead(400);
          return res.end(JSON.stringify({ ok: false, error: 'audioWavBase64 is required' }));
        }

        const rawWavBuffer = wavB64 ? Buffer.from(wavB64, 'base64') : null;
        let transcript = '';
        let sttSource = 'robos-server-asr';
        if (body && typeof body.mockTranscript === 'string') {
          transcript = body.mockTranscript.trim();
        } else if (rawWavBuffer) {
          const sttRes = await sttEngine.transcribeWavBuffer(rawWavBuffer);
          transcript = (sttRes && sttRes.text ? sttRes.text : '').trim();
          if (sttRes && sttRes.modelId) sttSource = sttRes.modelId;
          if (!transcript && body && typeof body.fallbackTranscript === 'string') {
            transcript = body.fallbackTranscript.trim();
            if (transcript) sttSource = 'vosk-fallback';
          }
        }

        const ackStream = Boolean(body && body.ackStream);
        const sendFinalResult = (payloadObj) => {
          if (ackStream) {
            if (!res.headersSent) {
              if (req.socket && typeof req.socket.setNoDelay === 'function') {
                req.socket.setNoDelay(true);
              }
              res.writeHead(200, {
                'Content-Type': 'application/x-ndjson; charset=utf-8',
                'Cache-Control': 'no-cache, no-transform',
                'X-Accel-Buffering': 'no',
              });
            }
            return res.end(JSON.stringify({ type: 'result', ...payloadObj }) + '\n');
          }
          res.writeHead(200);
          return res.end(JSON.stringify(payloadObj));
        };

        if (!transcript) {
          return sendFinalResult({
            ok: true,
            isSpeech: false,
            transcript: '',
            sttSource,
          });
        }

        const wakeEnabled = !body || body.wakeWordEnabled !== false;
        const returnAudio = !body || body.returnAudio !== false;
        const speakOnServer = Boolean(body && body.speakOnServer);

        const localWake = wakeEnabled
          ? (new WakeWordDetector({ enabled: true, cooldownMs: 0 })).processText(transcript)
          : { matched: false, trigger: null, query: null };

        const trigger = localWake.matched ? (localWake.trigger || 'Commander') : '';
        const query = localWake.matched ? String(localWake.query || '').trim() : '';

        // Require "Commander, <command>" together in one phrase — never respond to standalone "Commander"
        const isGreetingOnly = !query ||
          /^(?:hi|hello|hey|howdy|what'?s\s+up|there|yes|yeah|um|uh)[!.?\s]*$/i.test(query) ||
          query.replace(/[^a-z0-9]/gi, '').length < 2;

        if (!localWake.matched || isGreetingOnly) {
          const ambientSpeaker = (rawWavBuffer && rawWavBuffer.length > 44)
            ? speakerIdentifier.identifyWav(rawWavBuffer)
            : { identified: false, speakerId: '', speakerName: '', fullName: '', robosUserUid: '', confidencePct: 0 };
          return sendFinalResult({
            ok: true,
            isSpeech: true,
            transcript,
            sttSource,
            wakeWordDetected: false,
            greetingOnly: Boolean(localWake.matched && isGreetingOnly),
            actionExecuted: false,
            speakerId: ambientSpeaker.identified ? ambientSpeaker.speakerId : '',
            speakerName: ambientSpeaker.identified ? ambientSpeaker.speakerName : '',
            speakerFullName: ambientSpeaker.identified ? ambientSpeaker.fullName : '',
            speakerConfidencePct: ambientSpeaker.identified ? ambientSpeaker.confidencePct : 0,
          });
        }

        // Identify who is speaking via 512-dim CAM++ neural voiceprint (~25-44ms on CPU)
        // and enforce Authorized User Command Gate BEFORE waking or running actions!
        const hasRawAudio = Boolean(rawWavBuffer && rawWavBuffer.length > 44);
        let speakerMatch = hasRawAudio
          ? speakerIdentifier.identifyWav(rawWavBuffer)
          : null;

        const serverPrefs = promptStore.loadPrefs();
        const requireAuth = (body && (body.allowUnauthorizedCommands === true || body.requireAuthorizedSpeaker === false))
          ? false
          : (body && body.requireAuthorizedSpeaker === true ? true : (serverPrefs.requireAuthorizedSpeaker !== false));

        const authCheck = speakerIdentifier.authorizeCommandExecution({
          wavBuffer: hasRawAudio ? rawWavBuffer : null,
          preIdentified: speakerMatch,
          query,
          requireAuthorizedSpeaker: requireAuth,
          authorizedSpeakerUids: serverPrefs.authorizedSpeakerUids || [],
        });

        if (!authCheck.allowed) {
          let blockedAudioB64 = '';
          let blockedAudioMs = 0;
          let blockedAudioEngine = '';
          if (returnAudio && authCheck.message) {
            try {
              const synth = await ttsEngine.synthesize(authCheck.message, {
                mockAudio: Boolean(body && body.mockAudio),
              });
              if (synth && synth.filePath && fs.existsSync(synth.filePath)) {
                blockedAudioB64 = fs.readFileSync(synth.filePath).toString('base64');
                blockedAudioMs = synth.durationMs || 0;
                blockedAudioEngine = synth.engine || '';
              }
            } catch {}
          }
          return sendFinalResult({
            ok: true,
            isSpeech: true,
            transcript,
            sttSource,
            wakeWordDetected: true,
            greetingOnly: false,
            actionExecuted: false,
            unauthorizedSpeaker: true,
            trigger,
            query,
            error: authCheck.message,
            response: authCheck.message,
            speakerId: authCheck.speakerId || '',
            speakerName: authCheck.speakerName || '',
            speakerFullName: (speakerMatch && speakerMatch.identified) ? speakerMatch.fullName : '',
            speakerConfidencePct: authCheck.confidencePct || 0,
            audioWavBase64: blockedAudioB64,
            audioDurationMs: blockedAudioMs,
            audioEngine: blockedAudioEngine,
          });
        }

        // IMMEDIATELY flush `wake_ack` once authorized — before skill execution and TTS synthesis!
        if (ackStream) {
          if (req.socket && typeof req.socket.setNoDelay === 'function') {
            req.socket.setNoDelay(true);
          }
          res.writeHead(200, {
            'Content-Type': 'application/x-ndjson; charset=utf-8',
            'Cache-Control': 'no-cache, no-transform',
            'X-Accel-Buffering': 'no',
          });
          res.write(JSON.stringify({
            type: 'wake_ack',
            ok: true,
            trigger,
            query,
            transcript,
          }) + '\n');
        }
        if (speakOnServer) {
          try { ttsEngine.playWakePing(); } catch {}
        }

        const result = await executeDesktopAssistantWithRegistryFallback(query, {
          ...(typeof body === 'object' ? body : {}),
          silent: !speakOnServer,
          utteranceWavBuffer: rawWavBuffer,
          fullTranscript: transcript,
          preIdentified: speakerMatch,
        });
        if (!result.ok) {
          return sendFinalResult({
            ok: true,
            isSpeech: true,
            transcript,
            sttSource,
            wakeWordDetected: true,
            greetingOnly: false,
            actionExecuted: false,
            trigger,
            query,
            error: result.error || 'Action failed',
            speakerId: (speakerMatch && speakerMatch.identified) ? speakerMatch.speakerId : '',
            speakerName: (speakerMatch && speakerMatch.identified) ? speakerMatch.speakerName : '',
            speakerFullName: (speakerMatch && speakerMatch.identified) ? speakerMatch.fullName : '',
            speakerConfidencePct: (speakerMatch && speakerMatch.identified) ? speakerMatch.confidencePct : 0,
          });
        }

        const turn = result.turn || {};
        const geminiFallback = turn.geminiFallback || (turn.data && turn.data.geminiFallback) || null;
        // If this turn enrolled the speaker's voice, immediately reflect their identity on this clip!
        if (turn.skill === 'speaker-id:enroll' && turn.data && turn.data.speakerName) {
          speakerMatch = {
            identified: true,
            speakerId: turn.data.speakerId || '',
            speakerName: turn.data.speakerName || '',
            fullName: turn.data.fullName || turn.data.speakerName || '',
            robosUserUid: turn.data.robosUserUid || '',
            confidencePct: 99,
          };
        }

        let audioWavBase64 = '';
        let audioDurationMs = 0;
        let audioEngine = '';
        if (returnAudio && turn.response) {
          try {
            const synth = await ttsEngine.synthesize(turn.response, {
              mockAudio: Boolean(body && body.mockAudio),
            });
            if (synth && synth.filePath && fs.existsSync(synth.filePath)) {
              audioWavBase64 = fs.readFileSync(synth.filePath).toString('base64');
              audioDurationMs = synth.durationMs || 0;
              audioEngine = synth.engine || '';
            }
          } catch {}
        }

        const wasRecognized = turn.skill !== 'unknown-command';
        return sendFinalResult({
          ok: true,
          isSpeech: true,
          transcript: (geminiFallback && geminiFallback.used && geminiFallback.transcript) ? geminiFallback.transcript : transcript,
          localTranscript: transcript,
          sttSource: (geminiFallback && geminiFallback.used) ? `${sttSource}+gemini-${geminiFallback.via || 'audio'}` : sttSource,
          wakeWordDetected: true,
          greetingOnly: false,
          actionExecuted: wasRecognized,
          trigger,
          query: (geminiFallback && geminiFallback.used && geminiFallback.matchedCommand) ? geminiFallback.matchedCommand : query,
          originalQuery: query,
          response: turn.response || '',
          skill: turn.skill || '',
          actionDone: turn.actionDone || '',
          error: wasRecognized ? '' : (turn.actionDone || `No command ${query}`),
          geminiFallbackUsed: Boolean(geminiFallback && geminiFallback.used),
          geminiMatchedCommand: (geminiFallback && geminiFallback.matchedCommand) || '',
          geminiTranscript: (geminiFallback && geminiFallback.transcript) || '',
          geminiVia: (geminiFallback && geminiFallback.via) || '',
          geminiConfidence: (geminiFallback && geminiFallback.confidence) || 0,
          geminiReason: (geminiFallback && geminiFallback.reason) || '',
          ...(geminiFallback && geminiFallback.ready === false && geminiFallback.setupHint
            ? { geminiSetupHint: geminiFallback.setupHint }
            : {}),
          speakerId: (speakerMatch && speakerMatch.identified) ? speakerMatch.speakerId : '',
          speakerName: (speakerMatch && speakerMatch.identified) ? speakerMatch.speakerName : '',
          speakerFullName: (speakerMatch && speakerMatch.identified) ? speakerMatch.fullName : '',
          speakerConfidencePct: (speakerMatch && speakerMatch.identified) ? speakerMatch.confidencePct : 0,
          audioWavBase64,
          audioDurationMs,
          audioEngine,
        });
      }

      // 11. Debug / Testing endpoints for harness & snapshot-cli: /eval, /health
      if (pathname === '/eval' && method === 'POST') {
        const body = await parseBody(req);
        const js = (typeof body === 'string' ? body : body.__raw || body.text || body.js || '');
        if (mainWindow && !mainWindow.isDestroyed() && mainWindow.webContents) {
          try {
            const result = await mainWindow.webContents.executeJavaScript(js || 'null');
            res.writeHead(200, { 'Content-Type': 'application/json' });
            return res.end(JSON.stringify({ result }));
          } catch (err) {
            res.writeHead(200, { 'Content-Type': 'application/json' });
            return res.end(JSON.stringify({ error: err.message, result: null }));
          }
        } else {
          res.writeHead(200, { 'Content-Type': 'application/json' });
          return res.end(JSON.stringify({ result: null }));
        }
      }

      if (pathname === '/screenshot' && method === 'GET') {
        const targetParam = urlObj.searchParams.get('window') || urlObj.searchParams.get('target');
        let targetWin = (mainWindow && !mainWindow.isDestroyed()) ? mainWindow : hudWindow;
        if ((targetParam === 'commands' || targetParam === 'voice-commands') && voiceCommandsWindow && !voiceCommandsWindow.isDestroyed()) {
          targetWin = voiceCommandsWindow;
        }
        if (!targetWin || targetWin.isDestroyed()) {
          res.writeHead(503, { 'Content-Type': 'application/json' });
          return res.end(JSON.stringify({ error: 'No active window to capture' }));
        }
        try {
          const image = await targetWin.webContents.capturePage();
          const pngBuffer = image.toPNG();
          res.writeHead(200, {
            'Content-Type': 'image/png',
            'Content-Length': pngBuffer.length,
          });
          return res.end(pngBuffer);
        } catch (err) {
          res.writeHead(500, { 'Content-Type': 'application/json' });
          return res.end(JSON.stringify({ error: err.message }));
        }
      }

      if (pathname === '/health' && method === 'GET') {
        if (!mainWindow || mainWindow.isDestroyed() || !mainWindow.webContents || mainWindow.webContents.isLoading()) {
          res.writeHead(503, { 'Content-Type': 'application/json' });
          return res.end(JSON.stringify({ ok: false, loading: true }));
        }
        const title = (typeof mainWindow.getTitle === 'function') ? mainWindow.getTitle() : 'RobOS Voice Prompt';
        res.writeHead(200, { 'Content-Type': 'application/json' });
        return res.end(JSON.stringify({ ok: true, appId: 'voice-prompt', title }));
      }

      // Fallback 404
      res.writeHead(404);
      return res.end(JSON.stringify({ error: 'Endpoint not found', path: pathname }));
    } catch (err) {
      console.error('[voice-prompt] API handler error:', err);
      res.writeHead(500);
      return res.end(JSON.stringify({ error: err.message }));
    }
  });

  apiServer.listen(currentApiPort, () => {
    console.log(`[voice-prompt] API server listening on http://localhost:${currentApiPort}`);
  });

  apiServer.on('close', () => {
    apiServer = null;
  });

  return apiServer;
}

function createWindow() {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.show();
    mainWindow.focus();
    return mainWindow;
  }

  const prefs = promptStore.loadPrefs();
  const bounds = getHudBounds(prefs.hudPosition || 'bottom-right', 380, 520);

  mainWindow = new BrowserWindow({
    title: 'RobOS Voice',
    icon: getAppIcon(),
    width: bounds.width,
    height: bounds.height,
    x: bounds.x,
    y: bounds.y,
    minWidth: 320,
    minHeight: 380,
    backgroundColor: '#00000000',
    frame: false,
    transparent: true,
    alwaysOnTop: true,
    resizable: true,
    hasShadow: true,
    webPreferences: {
      preload: path.join(__dirname, 'hud-preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
    autoHideMenuBar: true,
  });

  hudWindow = mainWindow;

  mainWindow.loadFile(path.join(__dirname, 'renderer', 'hud.html'));

  mainWindow.once('ready-to-show', () => {
    mainWindow.show();
    mainWindow.focus();
  });

  mainWindow.on('closed', () => {
    mainWindow = null;
    hudWindow = null;
    if (voiceCommandsWindow && !voiceCommandsWindow.isDestroyed()) {
      try { voiceCommandsWindow.close(); } catch {}
      voiceCommandsWindow = null;
    }
  });

  // Connect dom-snapshot debug IPC if available
  if (_debugServer && _debugServer.registerSnapshotIPC) {
    try {
      _debugServer.registerSnapshotIPC(mainWindow);
    } catch {}
  }

  // Register push-to-talk hotkey Super+V
  try {
    const key = prefs.pushToTalkKey || 'Super+V';
    globalShortcut.register(key, async () => {
      if (sttEngine.isActive()) {
        await sttEngine.deactivate();
      } else {
        await sttEngine.activate({ backgroundMode: true });
      }
    });
  } catch (err) {
    console.warn('[voice-prompt] hotkey registration notice:', err.message);
  }

  return mainWindow;
}

/**
 * Calculate on-screen coordinates for floating HUD window
 */
function getHudBounds(pos = 'bottom-right', width = 380, height = 520, customWorkArea = null) {
  let workArea = customWorkArea;
  if (!workArea) {
    const screen = electronPkg ? electronPkg.screen : null;
    if (screen && typeof screen.getPrimaryDisplay === 'function') {
      try {
        const primary = screen.getPrimaryDisplay();
        if (primary && primary.workArea) {
          workArea = primary.workArea;
        }
      } catch {}
    }
  }
  if (!workArea) {
    workArea = { x: 0, y: 0, width: 1920, height: 1080 };
  }

  const margin = 24;
  let x, y;
  switch (pos) {
    case 'bottom-left':
      x = Math.round(workArea.x + margin);
      y = Math.round(workArea.y + workArea.height - height - margin);
      break;
    case 'top-right':
      x = Math.round(workArea.x + workArea.width - width - margin);
      y = Math.round(workArea.y + margin);
      break;
    case 'top-left':
      x = Math.round(workArea.x + margin);
      y = Math.round(workArea.y + margin);
      break;
    case 'bottom-right':
    default:
      x = Math.round(workArea.x + workArea.width - width - margin);
      y = Math.round(workArea.y + workArea.height - height - margin);
      break;
  }
  return { x, y, width, height };
}

/**
 * Create always-on-top HUD BrowserWindow (delegates to createWindow)
 */
function createHudWindow() {
  if (mainWindow && !mainWindow.isDestroyed()) {
    hudWindow = mainWindow;
    return mainWindow;
  }
  return createWindow();
}

function showHudWindow() {
  if (!isElectronRuntime) return;
  try {
    if (!mainWindow || mainWindow.isDestroyed()) {
      createWindow();
    }
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.show();
      mainWindow.setAlwaysOnTop(true, 'screen-saver');
      mainWindow.focus();
    }
  } catch (err) {
    console.warn('[voice-prompt] showHudWindow notice:', err.message);
  }
}

function hideHudWindow() {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.hide();
  }
}

/**
 * Voice Activated Commands standalone dialog window
 */
function createVoiceCommandsWindow() {
  if (voiceCommandsWindow && !voiceCommandsWindow.isDestroyed()) {
    voiceCommandsWindow.show();
    voiceCommandsWindow.focus();
    return voiceCommandsWindow;
  }

  voiceCommandsWindow = new BrowserWindow({
    title: 'RobOS Voice Settings',
    icon: getAppIcon(),
    width: 720,
    height: 640,
    minWidth: 480,
    minHeight: 400,
    backgroundColor: '#0d1117',
    frame: true,
    resizable: true,
    alwaysOnTop: true,
    hasShadow: true,
    webPreferences: {
      preload: path.join(__dirname, 'commands-preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
    autoHideMenuBar: true,
  });

  voiceCommandsWindow.webContents.on('render-process-gone', () => microphoneTest.stop());
  voiceCommandsWindow.loadFile(path.join(__dirname, 'renderer', 'commands-window.html'));

  voiceCommandsWindow.once('ready-to-show', () => {
    voiceCommandsWindow.show();
    voiceCommandsWindow.focus();
  });

  voiceCommandsWindow.on('closed', () => {
    microphoneTest.stop();
    voiceCommandsWindow = null;
    if (mainWindow && !mainWindow.isDestroyed()) {
      try { mainWindow.webContents.send('vp-voice-commands-window-closed'); } catch {}
    }
  });

  // Optional dom-snapshot debug IPC if available
  if (_debugServer && _debugServer.registerSnapshotIPC) {
    try {
      _debugServer.registerSnapshotIPC(voiceCommandsWindow);
    } catch {}
  }

  return voiceCommandsWindow;
}

function showVoiceCommandsWindow() {
  if (!isElectronRuntime) return null;
  try {
    if (!voiceCommandsWindow || voiceCommandsWindow.isDestroyed()) {
      createVoiceCommandsWindow();
    } else {
      voiceCommandsWindow.show();
      voiceCommandsWindow.focus();
    }
    return voiceCommandsWindow;
  } catch (err) {
    console.warn('[voice-prompt] showVoiceCommandsWindow error:', err.message);
    return null;
  }
}

function hideVoiceCommandsWindow() {
  if (voiceCommandsWindow && !voiceCommandsWindow.isDestroyed()) {
    try {
      voiceCommandsWindow.close();
    } catch {}
    voiceCommandsWindow = null;
  }
}

function toggleVoiceCommandsWindow() {
  if (voiceCommandsWindow && !voiceCommandsWindow.isDestroyed() && voiceCommandsWindow.isVisible()) {
    hideVoiceCommandsWindow();
    return { ok: true, open: false };
  } else {
    showVoiceCommandsWindow();
    return { ok: true, open: true };
  }
}

function repositionHudWindow(position) {
  const prefs = promptStore.loadPrefs();
  prefs.hudPosition = position;
  promptStore.savePrefs(prefs);

  const targetWin = (mainWindow && !mainWindow.isDestroyed()) ? mainWindow : hudWindow;
  if (targetWin && !targetWin.isDestroyed()) {
    const bounds = getHudBounds(position, 380, 520);
    targetWin.setBounds(bounds);
  }
  return { ok: true, position };
}

// ── IPC Handlers ─────────────────────────────────────────────────────────────

ipcMain.handle('vp-save-chat-as', async (event, text) => {
  if (!mainWindow || event.sender !== mainWindow.webContents) throw new Error('Open RobOS Voice to save chat history.');
  if (typeof text !== 'string' || !text.trim()) return { error: 'There are no messages to save.' };
  try {
    const result = await dialog.showSaveDialog(mainWindow, {
      title: 'Save voice chat history',
      defaultPath: path.join(app.getPath('documents'), `robos-voice-${new Date().toISOString().replace(/[:.]/g, '-')}.txt`),
      filters: [{ name: 'Text files', extensions: ['txt'] }],
    });
    if (result.canceled || !result.filePath) return { canceled: true };
    await fs.promises.writeFile(result.filePath, text, 'utf8');
    return { ok: true, filePath: result.filePath };
  } catch (error) {
    return { error: `Could not save chat history: ${error.message}` };
  }
});

ipcMain.handle('vp-get-status', async () => {
  const activeWin = await contextProvider.getActiveWindow();
  const prefs = promptStore.loadPrefs();
  return {
    active: sttEngine.isActive(),
    backgroundMode: sttEngine.isBackgroundMode(),
    configuredDevice: prefs.configuredDevice,
    activeApp: activeWin.appId || 'desktop',
    activeWindowTitle: activeWin.title,
    totalPrompts: promptStore.loadPrompts().length,
    ttsEngine: ttsEngine.getPrefs().engine,
    assistantState: desktopAssistant.getState(),
    wakeWordEnabled: wakeDetector.isEnabled(),
  };
});

ipcMain.handle('vp-get-app-context', async () => {
  return contextProvider.getAggregatedContext();
});

ipcMain.handle('vp-microphone-test-start', (event, device, generation) => {
  if (!voiceCommandsWindow || event.sender !== voiceCommandsWindow.webContents) {
    throw new Error('Open Voice settings to test a microphone.');
  }
  microphoneTest.start(device, data => {
    if (!event.sender.isDestroyed()) event.sender.send('vp-microphone-test-data', { ...data, generation });
  });
  return { ok: true };
});
ipcMain.handle('vp-microphone-test-stop', event => {
  if (voiceCommandsWindow && event.sender === voiceCommandsWindow.webContents) microphoneTest.stop();
});

ipcMain.handle('vp-list-devices', async () => {
  return sttEngine.listDevices();
});

ipcMain.handle('vp-activate', async (_e, options) => {
  const res = await sttEngine.activate(options);
  showHudWindow();
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('vp-event-activated', res);
  }
  return res;
});

ipcMain.handle('vp-deactivate', async () => {
  const res = await sttEngine.deactivate();
  let promptEntry = null;
  if (!res.backgroundMode && res.text && res.text.trim()) {
    promptEntry = await handleDictation(res.text, {
      durationMs: res.durationMs,
      confidence: 0.95,
      device: sttEngine.configuredDevice,
    });
  }
  const fullResult = { ...res, prompt: promptEntry };
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('vp-event-deactivated', fullResult);
  }
  return fullResult;
});

ipcMain.handle('vp-dictate', async (_e, payload) => {
  const text = typeof payload === 'string' ? payload : (payload?.text || '');
  return handleDictation(text, payload || {});
});

ipcMain.handle('vp-stream-to-agent', async (_e, payload) => {
  return handleAgentStream(payload || {});
});

ipcMain.handle('vp-get-prompts', (_e, query) => {
  let prompts = promptStore.loadPrompts();
  if (query && query.app) {
    prompts = prompts.filter(p => p.metadata?.activeApp?.appId === query.app);
  }
  return prompts;
});

ipcMain.handle('vp-get-prompt', (_e, id) => {
  return promptStore.getPrompt(id);
});

ipcMain.handle('vp-delete-prompt', (_e, id) => {
  return promptStore.deletePrompt(id);
});

ipcMain.handle('vp-clear-prompts', () => {
  return promptStore.clearPrompts();
});

ipcMain.handle('vp-get-prefs', () => {
  return promptStore.loadPrefs();
});

ipcMain.handle('vp-save-prefs', (_e, prefs) => {
  const saved = promptStore.savePrefs(prefs);
  if (prefs?.configuredDevice) {
    sttEngine.setDevice(prefs.configuredDevice);
  }
  if (
    prefs &&
    (prefs.voiceMode !== undefined ||
      prefs.onlyRecordMe !== undefined ||
      prefs.isolateMainSpeaker !== undefined ||
      prefs.requireAuthorizedSpeaker !== undefined ||
      prefs.assistantRequireWakeWord !== undefined ||
      prefs.assistantSpeakReplies !== undefined ||
      prefs.targetSpeakerUid !== undefined ||
      prefs.speakerIsolationSensitivity !== undefined)
  ) {
    sttEngine.configureSpeakerIsolation(saved);
    broadcastSpeakerIsolationUpdate();
  }
  return saved;
});

ipcMain.handle('vp-speaker-isolation-status', () => {
  return buildSpeakerIsolationPayload();
});

ipcMain.handle('vp-speaker-isolation-save', (_e, patch = {}) => {
  const cleanPatch = {};
  if (patch.voiceMode !== undefined) cleanPatch.voiceMode = patch.voiceMode === 'assistant' ? 'assistant' : 'journal';
  if (patch.onlyRecordMe !== undefined) cleanPatch.onlyRecordMe = Boolean(patch.onlyRecordMe);
  if (patch.isolateMainSpeaker !== undefined) cleanPatch.isolateMainSpeaker = Boolean(patch.isolateMainSpeaker);
  if (patch.requireAuthorizedSpeaker !== undefined) cleanPatch.requireAuthorizedSpeaker = Boolean(patch.requireAuthorizedSpeaker);
  if (patch.assistantRequireWakeWord !== undefined) cleanPatch.assistantRequireWakeWord = Boolean(patch.assistantRequireWakeWord);
  if (patch.assistantSpeakReplies !== undefined) cleanPatch.assistantSpeakReplies = Boolean(patch.assistantSpeakReplies);
  if (Array.isArray(patch.authorizedSpeakerUids)) cleanPatch.authorizedSpeakerUids = patch.authorizedSpeakerUids;
  if (patch.targetSpeakerUid !== undefined) cleanPatch.targetSpeakerUid = String(patch.targetSpeakerUid || '').trim();
  if (patch.speakerIsolationSensitivity !== undefined) {
    cleanPatch.speakerIsolationSensitivity = String(patch.speakerIsolationSensitivity);
  }
  const saved = promptStore.savePrefs(cleanPatch);
  sttEngine.configureSpeakerIsolation(saved);
  return { ...broadcastSpeakerIsolationUpdate(), prefs: saved };
});

ipcMain.handle('vp-speaker-set-auth', (_e, { target, authorizedForCommands } = {}) => {
  const res = speakerIdentifier.setSpeakerCommandAuthorization(target, authorizedForCommands !== false);
  return { ...res, ...broadcastSpeakerIsolationUpdate() };
});

ipcMain.handle('vp-assistant-ask-typed', async (_e, query, options = {}) => {
  const prefs = promptStore.loadPrefs();
  const cleanQ = String(query || '').replace(/^(?:hey\s+|hello\s+|ok\s+|okay\s+)?commander[,\s:]*/i, '').trim() || String(query || '').trim();
  if (!cleanQ) return { ok: false, error: 'Enter a question or command.' };
  const turnRes = await executeDesktopAssistantWithRegistryFallback(cleanQ, {
    silent: options.silent !== undefined ? Boolean(options.silent) : (prefs.assistantSpeakReplies === false),
  });
  const turn = turnRes.turn || {};
  return {
    ok: Boolean(turnRes.ok && turn.skill !== 'unknown-command'),
    query: cleanQ,
    response: turn.response || turnRes.response || '',
    actionDone: turn.actionDone || turnRes.actionDone || '',
    skill: turn.skill || '',
    error: turnRes.error || '',
  };
});

ipcMain.handle('vp-override-execute-once', async (_e, query) => {
  const prefs = promptStore.loadPrefs();
  const cleanQ = String(query || '').trim();
  if (!cleanQ) return { ok: false, error: 'Empty command' };
  const turnRes = await executeDesktopAssistantWithRegistryFallback(cleanQ, {
    silent: prefs.assistantSpeakReplies === false,
  });
  const turn = turnRes.turn || {};
  return {
    ok: Boolean(turnRes.ok && turn.skill !== 'unknown-command'),
    overridden: true,
    query: cleanQ,
    response: turn.response || turnRes.response || '',
    actionDone: turn.actionDone || turnRes.actionDone || '',
    skill: turn.skill || '',
    error: turnRes.error || '',
  };
});

ipcMain.handle('vp-speaker-enroll-mic', async (_e, { target, durationMs, device, phrase } = {}) => {
  const res = await sttEngine.enrollVoiceFromMic(target, { durationMs, device, phrase });
  if (res.ok) {
    broadcastSpeakerIsolationUpdate();
  }
  return { ...res, ...buildSpeakerIsolationPayload() };
});

ipcMain.handle('vp-speaker-remove', (_e, targetNameOrUid) => {
  const res = speakerIdentifier.removeSpeaker(targetNameOrUid);
  if (res.ok) {
    sttEngine.speakerIsolator.resetSession();
    broadcastSpeakerIsolationUpdate();
  }
  return { ...res, ...buildSpeakerIsolationPayload() };
});

// Outgoing TTS IPC handlers
ipcMain.handle('vp-tts-speak', async (_e, text, options) => {
  return ttsEngine.speak(text, options || {});
});

ipcMain.handle('vp-tts-stop', () => {
  ttsEngine.stop();
  return { ok: true, stopped: true };
});

ipcMain.handle('vp-tts-get-voices', async () => {
  return ttsEngine.listVoices();
});

ipcMain.handle('vp-tts-get-prefs', () => {
  return ttsEngine.getPrefs();
});

ipcMain.handle('vp-tts-save-prefs', (_e, prefs) => {
  return ttsEngine.savePrefs(prefs);
});

// Background stream & Desktop Assistant IPC handlers
ipcMain.handle('vp-background-toggle', async (_e, enable) => {
  if (enable) {
    repositionHudWindow('bottom-right');
    showHudWindow();
    const res = await sttEngine.activate({ backgroundMode: true });
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send('vp-event-activated', res);
    }
    return res;
  } else {
    const res = await sttEngine.deactivate();
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send('vp-event-deactivated', res);
    }
    return res;
  }
});

ipcMain.handle('vp-trigger-wake-word', async () => {
  showHudWindow();
  return desktopAssistant.handleWakeWord({ trigger: 'Commander', query: '' });
});

ipcMain.handle('vp-assistant-chat', async (_e, query, options) => {
  return desktopAssistant.processQuery(query, options || {});
});

ipcMain.handle('vp-assistant-get-history', () => {
  return desktopAssistant.getHistory();
});

ipcMain.handle('vp-assistant-clear-history', () => {
  return desktopAssistant.clearHistory();
});

ipcMain.handle('vp-wake-word-toggle', (_e, enabled) => {
  wakeDetector.setEnabled(enabled !== false);
  return { ok: true, enabled: wakeDetector.isEnabled() };
});

ipcMain.handle('vp-skills-list', () => {
  return desktopAssistant.skillsExecutor.getSupportedSkills();
});

ipcMain.handle('vp-skills-execute', async (_e, command, options) => {
  const context = await contextProvider.getAggregatedContext();
  return desktopAssistant.skillsExecutor.executeCommand(command, context, options || {});
});

ipcMain.handle('vp-resolve-bubble-skills', async (_e, { msg, text, context } = {}) => {
  const query = msg || text || '';
  const ctx = context || (await contextProvider.getAggregatedContext());
  return defaultIntentResolver.resolveLikelySkills(query, ctx);
});

ipcMain.handle('vp-voice-commands-list', (_e, { query, category } = {}) => {
  return voiceCommandsRegistry.searchCommands(query || '', category || 'all');
});

ipcMain.handle('vp-voice-command-match', (_e, text) => {
  return voiceCommandsRegistry.matchCommand(text);
});

ipcMain.handle('vp-voice-command-execute', async (_e, { commandId, args, text } = {}) => {
  return handleExecuteVoiceCommand(commandId, args, text);
});

ipcMain.handle('vp-voice-commands-window-open', () => {
  showVoiceCommandsWindow();
  return { ok: true, open: true };
});

ipcMain.handle('vp-voice-commands-window-close', () => {
  hideVoiceCommandsWindow();
  return { ok: true, open: false };
});

ipcMain.handle('vp-voice-commands-window-toggle', () => {
  return toggleVoiceCommandsWindow();
});

ipcMain.handle('vp-voice-commands-test-phrase', (_e, phrase) => {
  if (mainWindow && !mainWindow.isDestroyed()) {
    try {
      mainWindow.webContents.send('vp-hud-test-phrase', phrase);
    } catch {}
  }
  return { ok: true, phrase };
});

// Floating HUD IPC Handlers
ipcMain.handle('vp-hud-show', () => {
  showHudWindow();
  return { ok: true, shown: true };
});

ipcMain.handle('vp-hud-hide', () => {
  hideHudWindow();
  return { ok: true, hidden: true };
});

ipcMain.handle('vp-hud-set-position', (_e, pos) => {
  return repositionHudWindow(pos);
});

ipcMain.handle('vp-hud-toggle-mic', async (_e, enable) => {
  if (enable === false || (enable === undefined && sttEngine.isActive())) {
    return sttEngine.deactivate();
  } else {
    return sttEngine.activate({ backgroundMode: true });
  }
});

ipcMain.handle('vp-hud-sync-bubbles', (_e, payload = {}) => {
  return promptStore.saveLiveBubbles({
    active: payload.active !== undefined ? Boolean(payload.active) : sttEngine.isActive(),
    backgroundMode: sttEngine.isBackgroundMode(),
    assistantState: desktopAssistant.getState(),
    interimBubble: payload.interimBubble !== undefined ? payload.interimBubble : null,
    bubbles: Array.isArray(payload.bubbles) ? payload.bubbles : promptStore.loadLiveBubbles().bubbles,
    cleared: Boolean(payload.cleared),
  });
});

ipcMain.handle('vp-hud-clear-bubbles', () => {
  return promptStore.clearLiveBubbles();
});

// App lifecycle
app.whenReady().then(() => {
  startApiServer();
  createWindow();
});

app.on('second-instance', () => {
  if (mainWindow && !mainWindow.isDestroyed()) {
    if (mainWindow.isMinimized()) mainWindow.restore();
    mainWindow.show();
    mainWindow.focus();
  } else {
    createWindow();
  }
});

app.on('window-all-closed', () => {
  globalShortcut.unregisterAll();
  if (apiServer) {
    try { apiServer.close(); } catch {}
  }
  app.quit();
});

module.exports = {
  startApiServer,
  handleDictation,
  handleAgentStream,
  sttEngine,
  ttsEngine,
  wakeDetector,
  speakerIdentifier,
  desktopAssistant,
  promptStore,
  contextProvider,
  createHudWindow,
  showHudWindow,
  hideHudWindow,
  createVoiceCommandsWindow,
  showVoiceCommandsWindow,
  hideVoiceCommandsWindow,
  toggleVoiceCommandsWindow,
  getHudBounds,
  repositionHudWindow,
  voiceCommandsRegistry,
  handleExecuteVoiceCommand,
  geminiAudioFallback,
};
