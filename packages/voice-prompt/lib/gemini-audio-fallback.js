'use strict';

/**
 * RobOS Voice Server — Gemini Multimodal Audio Command Fallback
 * -------------------------------------------------------------
 * When local ASR (Moonshine / Whisper) hears a wake-worded command that does not
 * match any deterministic RobOS voice skill or registry command, this module sends
 * the raw WAV audio snippet (along with the noisy local transcript and a concise
 * catalog of supported RobOS voice commands + household device/user context) to
 * Gemini so Gemini can listen directly to the audio and return the canonical
 * RobOS voice command to execute.
 *
 * Supported Gemini authentication / invocation backends (in auto priority order):
 *   1. Direct Gemini REST API (`api`): uses `GEMINI_API_KEY` / `GOOGLE_API_KEY`,
 *      `~/.config/robos/gemini-voice-fallback.json` (`apiKey`), or `robos-llm`
 *      password-store entry (`robos/ai/gemini-key`). Fastest (~1-2s).
 *   2. `@google/gemini-cli` (`gemini-cli`): uses Google account OAuth sign-in
 *      (`~/.gemini/oauth_creds.json` / `~/.gemini/google_accounts.json`) and
 *      passes the WAV snippet via `@voice-clip.wav` in headless `-p` mode with
 *      read-only `--approval-mode plan`.
 *   3. Antigravity CLI (`agy`): uses signed-in Antigravity CLI if installed.
 */

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const https = require('node:https');
const { spawn } = require('node:child_process');

const DEFAULT_MODEL = 'gemini-2.5-flash';
const DEFAULT_TIMEOUT_MS = 25000;
const DEFAULT_MIN_CONFIDENCE = 0.55;
const MAX_AUDIO_BYTES = 10 * 1024 * 1024; // 10 MB safety cap

function resolveHomeDir(options = {}) {
  return options.homeDir || process.env.HOME || os.homedir();
}

function resolveConfigDir(options = {}) {
  if (options.configDir) return options.configDir;
  return path.join(resolveHomeDir(options), '.config', 'robos');
}

function getConfigPath(options = {}) {
  return path.join(resolveConfigDir(options), 'gemini-voice-fallback.json');
}

function loadConfig(options = {}) {
  const filePath = getConfigPath(options);
  let raw = {};
  try {
    if (fs.existsSync(filePath)) {
      raw = JSON.parse(fs.readFileSync(filePath, 'utf8')) || {};
    }
  } catch {
    raw = {};
  }

  const envDisabled =
    process.env.ROBOS_GEMINI_VOICE_FALLBACK === '0' ||
    String(process.env.ROBOS_GEMINI_VOICE_FALLBACK || '').toLowerCase() === 'false';

  return {
    enabled: !envDisabled && raw.enabled !== false,
    backend: String(process.env.ROBOS_GEMINI_VOICE_BACKEND || raw.backend || 'auto').trim().toLowerCase(),
    model: String(process.env.ROBOS_GEMINI_VOICE_MODEL || raw.model || DEFAULT_MODEL).trim() || DEFAULT_MODEL,
    timeoutMs: Number(process.env.ROBOS_GEMINI_VOICE_TIMEOUT_MS || raw.timeoutMs || DEFAULT_TIMEOUT_MS) || DEFAULT_TIMEOUT_MS,
    minConfidence: Number(raw.minConfidence !== undefined ? raw.minConfidence : DEFAULT_MIN_CONFIDENCE),
    apiKey: String(raw.apiKey || '').trim(),
  };
}

function saveConfig(patch = {}, options = {}) {
  const filePath = getConfigPath(options);
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  let existing = {};
  try {
    if (fs.existsSync(filePath)) {
      existing = JSON.parse(fs.readFileSync(filePath, 'utf8')) || {};
    }
  } catch {
    existing = {};
  }

  const next = { ...existing };
  if (typeof patch.enabled === 'boolean') next.enabled = patch.enabled;
  if (typeof patch.backend === 'string' && ['auto', 'api', 'gemini-cli', 'agy'].includes(patch.backend.trim().toLowerCase())) {
    next.backend = patch.backend.trim().toLowerCase();
  }
  if (typeof patch.model === 'string' && patch.model.trim()) {
    next.model = patch.model.trim();
  }
  if (patch.timeoutMs !== undefined && Number.isFinite(Number(patch.timeoutMs)) && Number(patch.timeoutMs) >= 1000) {
    next.timeoutMs = Math.min(60000, Math.round(Number(patch.timeoutMs)));
  }
  if (patch.minConfidence !== undefined && Number.isFinite(Number(patch.minConfidence))) {
    next.minConfidence = Math.max(0, Math.min(1, Number(patch.minConfidence)));
  }
  if (typeof patch.apiKey === 'string') {
    if (patch.apiKey.trim()) next.apiKey = patch.apiKey.trim();
    else delete next.apiKey;
  }

  fs.writeFileSync(filePath, JSON.stringify(next, null, 2), { mode: 0o600 });
  return loadConfig(options);
}

function findExecutable(binName, homeDir) {
  const pathDirs = (process.env.PATH || '').split(path.delimiter).filter(Boolean);
  const extraDirs = [
    path.join(homeDir, '.local', 'bin'),
    path.join(homeDir, '.local', 'share', 'robos', 'node', 'bin'),
    '/usr/local/bin',
    '/usr/bin',
  ];
  const seen = new Set();
  for (const dir of [...pathDirs, ...extraDirs]) {
    if (!dir || seen.has(dir)) continue;
    seen.add(dir);
    const full = path.join(dir, binName);
    try {
      fs.accessSync(full, fs.constants.X_OK);
      return full;
    } catch {}
  }
  return null;
}

function readJsonSafe(filePath) {
  try {
    if (fs.existsSync(filePath)) {
      return JSON.parse(fs.readFileSync(filePath, 'utf8'));
    }
  } catch {}
  return null;
}

function resolveGeminiApiKey(options = {}, cfg = null) {
  const resolvedCfg = cfg || loadConfig(options);
  if (options.apiKey && String(options.apiKey).trim()) {
    return { key: String(options.apiKey).trim(), source: 'option' };
  }
  if (process.env.GEMINI_API_KEY && process.env.GEMINI_API_KEY.trim()) {
    return { key: process.env.GEMINI_API_KEY.trim(), source: 'env:GEMINI_API_KEY' };
  }
  if (process.env.GOOGLE_API_KEY && process.env.GOOGLE_API_KEY.trim()) {
    return { key: process.env.GOOGLE_API_KEY.trim(), source: 'env:GOOGLE_API_KEY' };
  }
  if (resolvedCfg.apiKey) {
    return { key: resolvedCfg.apiKey, source: 'config:gemini-voice-fallback.json' };
  }

  // Optional: read from robos-llm password store if configured
  if (!options.skipPassStore) {
    const candidates = [
      path.resolve(__dirname, '..', '..', 'robos-llm', 'credentials'),
      '/usr/local/share/robos/robos-llm/credentials',
    ];
    for (const modPath of candidates) {
      try {
        const creds = require(modPath);
        if (typeof creds.hasKey === 'function' && creds.hasKey('gemini')) {
          if (options.checkOnly) {
            return { key: '__PASS_STORE__', source: 'pass:robos/ai/gemini-key' };
          }
          const val = creds.readKey('gemini');
          if (val && val.trim()) {
            return { key: val.trim(), source: 'pass:robos/ai/gemini-key' };
          }
        }
        break;
      } catch {}
    }
  }

  return { key: '', source: '' };
}

function inspectGeminiCliAuth(homeDir) {
  const binPath = findExecutable('gemini', homeDir);
  const geminiDir = path.join(homeDir, '.gemini');
  const oauthCredsPath = path.join(geminiDir, 'oauth_creds.json');
  const accountsPath = path.join(geminiDir, 'google_accounts.json');
  const settingsPath = path.join(geminiDir, 'settings.json');

  const oauthCreds = readJsonSafe(oauthCredsPath);
  const accounts = readJsonSafe(accountsPath);
  const settings = readJsonSafe(settingsPath);

  const hasOauthToken = Boolean(
    oauthCreds &&
    (oauthCreds.refresh_token || oauthCreds.access_token || oauthCreds.id_token)
  );
  const accountEmail = String(
    (accounts && (accounts.active || accounts.email)) ||
    (oauthCreds && oauthCreds.email) ||
    ''
  ).trim();
  const hasEnvKey = Boolean(
    (process.env.GEMINI_API_KEY && process.env.GEMINI_API_KEY.trim()) ||
    (process.env.GOOGLE_API_KEY && process.env.GOOGLE_API_KEY.trim())
  );
  const authType = String(
    (settings && settings.security && settings.security.auth && settings.security.auth.selectedType) ||
    (settings && settings.selectedAuthType) ||
    (hasOauthToken ? 'oauth-personal' : (hasEnvKey ? 'gemini-api-key' : ''))
  ).trim();

  const signedIn = Boolean(hasOauthToken || accountEmail || hasEnvKey);
  return {
    installed: Boolean(binPath),
    binPath: binPath || '',
    signedIn,
    account: accountEmail,
    authType,
    oauthCredsPath,
    hasOauthToken,
  };
}

function inspectAgyAuth(homeDir) {
  const binPath = findExecutable('agy', homeDir);
  const agyStatePaths = [
    path.join(homeDir, '.gemini', 'antigravity', 'antigravity_state.pbtxt'),
    path.join(homeDir, '.gemini', 'antigravity-cli', 'jetski_state.pbtxt'),
  ];
  const signedIn = Boolean(binPath && agyStatePaths.some((p) => {
    try { return fs.existsSync(p) && fs.statSync(p).size > 20; } catch { return false; }
  }));
  return {
    installed: Boolean(binPath),
    binPath: binPath || '',
    signedIn,
  };
}

/**
 * Inspect whether Gemini audio fallback is installed, signed in, and ready on this server.
 */
function getGeminiAuthStatus(options = {}) {
  const homeDir = resolveHomeDir(options);
  const cfg = loadConfig(options);
  const apiInfo = resolveGeminiApiKey({ ...options, checkOnly: true }, cfg);
  const geminiCli = inspectGeminiCliAuth(homeDir);
  const agy = inspectAgyAuth(homeDir);

  const backends = {
    api: {
      available: Boolean(apiInfo.key),
      source: apiInfo.source,
    },
    geminiCli,
    agy,
  };

  let activeBackend = null;
  if (cfg.backend === 'api') {
    if (backends.api.available) activeBackend = 'api';
  } else if (cfg.backend === 'gemini-cli') {
    if (geminiCli.installed && geminiCli.signedIn) activeBackend = 'gemini-cli';
  } else if (cfg.backend === 'agy') {
    if (agy.installed && agy.signedIn) activeBackend = 'agy';
  } else {
    // auto priority: direct REST API (fastest) -> signed-in gemini CLI -> signed-in agy CLI
    if (backends.api.available) activeBackend = 'api';
    else if (geminiCli.installed && geminiCli.signedIn) activeBackend = 'gemini-cli';
    else if (agy.installed && agy.signedIn) activeBackend = 'agy';
  }

  const ready = Boolean(cfg.enabled && activeBackend);
  let reason = '';
  let setupHint = '';
  if (!cfg.enabled) {
    reason = 'Gemini audio fallback is disabled in configuration.';
    setupHint = 'Enable via POST /api/gemini/config {"enabled": true} or remove ROBOS_GEMINI_VOICE_FALLBACK=0.';
  } else if (!activeBackend) {
    if (geminiCli.installed && !geminiCli.signedIn) {
      reason = 'Gemini CLI is installed on the RobOS server, but not signed in yet.';
      setupHint = 'SSH to the RobOS server and run: robos-voice gemini-login   (or: NO_BROWSER=true gemini)';
    } else if (!geminiCli.installed) {
      reason = 'Gemini is not installed or signed in on the RobOS server.';
      setupHint = 'Run packages/voice-prompt/bin/setup-gemini-voice.sh on the RobOS server to install @google/gemini-cli and sign in with Google (or set GEMINI_API_KEY).';
    } else {
      reason = `Configured Gemini backend "${cfg.backend}" is not ready.`;
      setupHint = 'Check `robos-voice gemini-status` on the RobOS server.';
    }
  } else {
    reason = activeBackend === 'api'
      ? `Ready via Gemini REST API (${apiInfo.source}).`
      : activeBackend === 'gemini-cli'
        ? `Ready via signed-in Gemini CLI${geminiCli.account ? ` (${geminiCli.account})` : ''}.`
        : 'Ready via signed-in Antigravity CLI (agy).';
  }

  return {
    ready,
    enabled: cfg.enabled,
    preferredBackend: cfg.backend,
    activeBackend,
    model: cfg.model,
    timeoutMs: cfg.timeoutMs,
    minConfidence: cfg.minConfidence,
    signedInAccount: geminiCli.account || '',
    backends,
    reason,
    setupHint,
  };
}

/**
 * Gather compact, privacy-safe household context (device names, shopping lists,
 * user/group names, watchlisted TV shows) so Gemini can accurately resolve
 * phonetically misheard local entities.
 */
function loadHouseholdVoiceContext(options = {}) {
  const configDir = resolveConfigDir(options);
  const ctx = {
    speakers: [],
    tvs: [],
    shoppingLists: ['Grocery', 'Target', 'Costco'],
    users: [],
    groups: [],
    watchlistTitles: [],
  };

  // Smart speakers / Cast devices
  const speakersDoc = readJsonSafe(path.join(configDir, 'home-speakers.json'));
  const rawSpeakers = Array.isArray(speakersDoc)
    ? speakersDoc
    : (speakersDoc && (speakersDoc.speakers || speakersDoc.devices || speakersDoc.castDevices)) || [];
  if (Array.isArray(rawSpeakers)) {
    const names = rawSpeakers
      .map((s) => String((s && (s.name || s.friendlyName || s.label)) || '').trim())
      .filter(Boolean);
    ctx.speakers = [...new Set(names)].slice(0, 15);
  }

  // Smart TVs
  const tvDoc = readJsonSafe(path.join(configDir, 'tv-studio.json'));
  const rawTvs = (tvDoc && (tvDoc.tvs || tvDoc.devices || tvDoc.pairedTvs)) || [];
  if (Array.isArray(rawTvs)) {
    const names = rawTvs
      .map((t) => String((t && (t.name || t.friendlyName || t.model)) || '').trim())
      .filter(Boolean);
    ctx.tvs = [...new Set(names)].slice(0, 12);
  }

  // RobOS Users
  try {
    const peopleDir = path.join(configDir, 'people');
    if (fs.existsSync(peopleDir)) {
      const files = fs.readdirSync(peopleDir).filter((f) => f.endsWith('.json')).slice(0, 20);
      for (const f of files) {
        const p = readJsonSafe(path.join(peopleDir, f));
        const name = String((p && (p.displayName || p.name || p.shortName)) || '').trim();
        if (name) ctx.users.push(name);
      }
      ctx.users = [...new Set(ctx.users)];
    }
  } catch {}

  // RobOS Groups
  try {
    const groupsDir = path.join(configDir, 'groups');
    if (fs.existsSync(groupsDir)) {
      const files = fs.readdirSync(groupsDir).filter((f) => f.endsWith('.json')).slice(0, 20);
      for (const f of files) {
        const g = readJsonSafe(path.join(groupsDir, f));
        const name = String((g && (g.name || g.label || g.id)) || '').trim();
        if (name) ctx.groups.push(name);
      }
      ctx.groups = [...new Set(ctx.groups)];
    }
  } catch {}

  // Custom Shopping List names
  try {
    const shopState = readJsonSafe(path.join(configDir, 'household', 'shopping-lists.json')) ||
      readJsonSafe(path.join(configDir, 'shopping-lists.json'));
    if (shopState && Array.isArray(shopState.lists)) {
      const names = shopState.lists
        .map((l) => String((l && (l.name || l.title || l.id)) || '').trim())
        .filter(Boolean);
      ctx.shoppingLists = [...new Set([...ctx.shoppingLists, ...names])].slice(0, 12);
    }
  } catch {}

  // Watchlist / recent shows (compact)
  try {
    const playlistsDoc = readJsonSafe(path.join(configDir, 'movie-playlists.json'));
    if (playlistsDoc && typeof playlistsDoc === 'object') {
      const titles = [];
      const lists = Array.isArray(playlistsDoc) ? playlistsDoc : (playlistsDoc.playlists || playlistsDoc.watchlist || []);
      if (Array.isArray(lists)) {
        for (const item of lists) {
          if (typeof item === 'string') titles.push(item);
          else if (item && (item.title || item.show || item.name)) {
            if (Array.isArray(item.items)) {
              for (const sub of item.items) {
                const t = String((sub && (sub.series || sub.show || sub.title)) || '').trim();
                if (t) titles.push(t);
              }
            } else {
              titles.push(String(item.series || item.show || item.title || item.name).trim());
            }
          }
        }
      }
      ctx.watchlistTitles = [...new Set(titles.filter(Boolean))].slice(0, 25);
    }
  } catch {}

  return ctx;
}

/**
 * Canonical RobOS voice command catalog sent to Gemini so it outputs an exact
 * phrase that SkillsExecutor / nabu-command-router / VoiceCommandsRegistry executes.
 */
const CANONICAL_COMMAND_CATALOG = [
  'Music & Listening Devices:',
  '- "play <song/artist/album/genre>" or "play <song> on <speaker>"',
  '- "stop playing music" or "stop playing music on <speaker>"',
  '- "pause" / "resume" / "next song" / "previous song" / "restart"',
  '- "set my listening device to <speaker>" / "what is my listening device" / "list listening devices"',
  '- "set volume to <N>%" / "set <device> volume to <N>%" / "volume up" / "volume down" / "mute" / "unmute"',
  '',
  'Movies, TV Shows, Watchlist & Smart TVs:',
  '- "play movie <title>" or "play movie <title> on <TV>"',
  '- "play <show> season <S> episode <E>" or "play a random episode of <show>" or "play an unwatched random episode of <show> on <TV>"',
  '- "continue watching <show>" or "play the next episode of <show>"',
  '- "what season of <show> did we leave off on" / "where did we leave off on <show>" / "have we seen <movie>" / "what are we watching"',
  '- "add <show/movie> to my watch list" / "remove <show/movie> from my watch list" / "what is on my watch list"',
  '- "mark all episodes of <show> as new" / "mark season <S> of <show> as watched" / "my current episode of <show> is season <S> episode <E>"',
  '- "set my default tv to <TV>" / "list smart tvs" / "stop casting on <TV>" / "pause <TV>"',
  '',
  'Shopping Lists:',
  '- "add <item(s)> to <grocery/target/costco> list"',
  '- "remove <item> from <grocery/target/costco> list" / "check off <item> on <grocery/target/costco> list"',
  '- "what is on my <grocery/target/costco> list" / "clear checked on <grocery/target/costco> list" / "undo"',
  '',
  'Google Calendar:',
  '- "add <event> to family calendar on <date> at <time>" / "schedule <event> on <date> at <time>"',
  '- "what google calendars do I have" / "sync calendar google doc"',
  '',
  'RobOS Users, Groups, Email & Speaker ID:',
  '- "who is talking" / "who am I" / "remember my voice as <name>" / "whose voices do you know"',
  '- "who are the robos users" / "tell me about <user>" / "what robos groups do we have" / "who is in the <group> group"',
  '- "send an email to <user> saying <message>" / "email the <group> group saying <message>" / "confirm email" / "cancel email"',
  '',
  'Clock, System, Tasks, KGraph & Apps:',
  '- "what time is it" / "what date is it"',
  '- "open <app name>" (e.g. "open audio player", "open movie player", "open shopping lists", "open task explorer", "open dev central")',
  '- "add a task <title>" / "list tasks" / "git status" / "system status" / "read error logs" / "validate knowledge graph" / "search knowledge graph for <term>"',
  '- "stop speaking" / "change voice to <voice>"',
].join('\n');

function buildCommandMatchingPrompt(options = {}) {
  const localTranscript = String(options.localTranscript || options.localQuery || '').trim();
  const household = options.householdContext || loadHouseholdVoiceContext(options);

  const contextLines = [];
  if (household.speakers.length) contextLines.push(`- Smart Speakers / Cast Devices: ${household.speakers.join(', ')}`);
  if (household.tvs.length) contextLines.push(`- Smart TVs: ${household.tvs.join(', ')}`);
  if (household.shoppingLists.length) contextLines.push(`- Shopping Lists: ${household.shoppingLists.join(', ')}`);
  if (household.users.length) contextLines.push(`- RobOS Users: ${household.users.join(', ')}`);
  if (household.groups.length) contextLines.push(`- RobOS Groups: ${household.groups.join(', ')}`);
  if (household.watchlistTitles.length) contextLines.push(`- Known TV Shows / Movies: ${household.watchlistTitles.join(', ')}`);

  return [
    'You are the RobOS Voice Command Matcher.',
    'Listen carefully to the attached audio clip. The fast local speech-to-text engine could not match a RobOS command (often because of phonetic mishearings, background noise, accents, band/show names, or phrasing variations).',
    localTranscript ? `Noisy local ASR transcript (HINT ONLY — trust the actual audio over this): "${localTranscript}"` : '',
    '',
    'Supported RobOS voice command patterns:',
    CANONICAL_COMMAND_CATALOG,
    contextLines.length ? '' : '',
    contextLines.length ? 'Known household context on this RobOS server:' : '',
    ...contextLines,
    '',
    'Instructions:',
    '1. Listen to the actual audio clip to determine what the user actually asked for.',
    '2. If the user intended one of the supported RobOS voice commands above, output the BEST matching canonical RobOS command phrase in `command` (WITHOUT any wake word like "Commander", "Hey RobOS", or "OK Nabu").',
    '3. Preserve the exact song/artist/movie/show/item/event/person/device names from the audio, correcting mishearings using the household context where appropriate.',
    '4. If the audio is NOT a RobOS command (e.g. casual conversation, chatter, TV background noise, gibberish, or an unsupported request), set `"matched": false` and `"command": ""`.',
    '5. Respond ONLY with a single raw JSON object (no markdown fences, no commentary) matching:',
    '{"matched": boolean, "transcript": string, "command": string, "confidence": number, "reason": string}',
  ].filter((line) => line !== undefined && line !== null).join('\n');
}

function stripWakePrefix(cmd) {
  return String(cmd || '')
    .trim()
    .replace(/^(?:(?:hey|ok|okay|hi|hello)\s+)?(?:commander|robos|rob\s+os|row\s+bose|nabu|na\s+bu|naboo)\s*[,;:.\-–—]?\s*/i, '')
    .replace(/^["'`]+|["'`]+$/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function normalizeForComparison(str) {
  return String(str || '')
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * Extract the JSON decision object from raw Gemini API or Gemini CLI output.
 */
function parseGeminiCommandResponse(rawOutput) {
  let text = String(rawOutput || '').trim();
  if (!text) return null;

  // Unwrap `gemini --output-format json` envelope `{ "response": "...", "stats": ... }`
  try {
    const outer = JSON.parse(text);
    if (outer && typeof outer === 'object') {
      if (typeof outer.matched === 'boolean' || typeof outer.command === 'string') {
        return outer;
      }
      if (typeof outer.response === 'string') {
        text = outer.response.trim();
      } else if (outer.candidates && Array.isArray(outer.candidates)) {
        const parts = outer.candidates[0]?.content?.parts || [];
        text = parts.map((p) => p.text || '').join('\n').trim();
      }
    }
  } catch {}

  // Strip ```json ... ``` fences if present
  const fenceMatch = text.match(/```(?:json)?\s*([\s\S]*?)```/i);
  if (fenceMatch && fenceMatch[1]) {
    text = fenceMatch[1].trim();
  }

  // Try direct JSON.parse
  try {
    const direct = JSON.parse(text);
    if (direct && typeof direct === 'object') return direct;
  } catch {}

  // Try extracting the outermost JSON object `{ ... }`
  const firstBrace = text.indexOf('{');
  const lastBrace = text.lastIndexOf('}');
  if (firstBrace !== -1 && lastBrace > firstBrace) {
    try {
      const sliced = JSON.parse(text.slice(firstBrace, lastBrace + 1));
      if (sliced && typeof sliced === 'object') return sliced;
    } catch {}
  }

  return null;
}

/**
 * Backend 1: Direct Gemini REST API (fastest — ~1-2s with native inline_data audio/wav)
 */
function invokeGeminiRestApi(wavBuffer, prompt, { apiKey, model, timeoutMs }) {
  return new Promise((resolve) => {
    const endpointPath = `/v1beta/models/${encodeURIComponent(model || DEFAULT_MODEL)}:generateContent?key=${encodeURIComponent(apiKey)}`;
    const payload = JSON.stringify({
      contents: [
        {
          role: 'user',
          parts: [
            { text: prompt },
            {
              inline_data: {
                mime_type: 'audio/wav',
                data: wavBuffer.toString('base64'),
              },
            },
          ],
        },
      ],
      generationConfig: {
        temperature: 0.1,
        responseMimeType: 'application/json',
        ...(/gemini-2\.5/i.test(model || DEFAULT_MODEL) ? { thinkingConfig: { thinkingBudget: 0 } } : {}),
      },
    });

    const req = https.request(
      {
        hostname: 'generativelanguage.googleapis.com',
        port: 443,
        path: endpointPath,
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Content-Length': Buffer.byteLength(payload),
        },
        timeout: timeoutMs || DEFAULT_TIMEOUT_MS,
      },
      (res) => {
        let body = '';
        res.on('data', (chunk) => { body += chunk; });
        res.on('end', () => {
          if (res.statusCode < 200 || res.statusCode >= 300) {
            let errMsg = `Gemini API HTTP ${res.statusCode}`;
            try {
              const parsedErr = JSON.parse(body);
              if (parsedErr && parsedErr.error && parsedErr.error.message) {
                errMsg = parsedErr.error.message;
              }
            } catch {}
            return resolve({ ok: false, raw: body, error: errMsg });
          }
          return resolve({ ok: true, raw: body, error: '' });
        });
      }
    );

    req.on('error', (err) => resolve({ ok: false, raw: '', error: err.message }));
    req.on('timeout', () => {
      req.destroy();
      resolve({ ok: false, raw: '', error: `Gemini API timed out after ${timeoutMs}ms` });
    });
    req.write(payload);
    req.end();
  });
}

/**
 * Backend 2: `@google/gemini-cli` headless mode with Google OAuth credentials (`~/.gemini/oauth_creds.json`)
 * Passes the WAV snippet via `@voice-clip.wav` in an isolated read-only temp directory.
 */
function invokeGeminiCli(wavBuffer, prompt, { binPath, model, timeoutMs, homeDir }) {
  return new Promise((resolve) => {
    let tmpDir = null;
    try {
      tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-gemini-voice-'));
      const clipName = 'voice-clip.wav';
      const clipPath = path.join(tmpDir, clipName);
      fs.writeFileSync(clipPath, wavBuffer, { mode: 0o600 });

      const fullPrompt = `${prompt}\n\nAttached audio clip: @${clipName}`;
      const args = [
        '--model', model || DEFAULT_MODEL,
        '--output-format', 'json',
        '--approval-mode', 'plan',
        '--skip-trust',
        '--include-directories', tmpDir,
        '-p', fullPrompt,
      ];

      const cleanup = () => {
        if (tmpDir) {
          try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch {}
          tmpDir = null;
        }
      };

      let settled = false;
      const done = (result) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        cleanup();
        resolve(result);
      };

      const proc = spawn(binPath || 'gemini', args, {
        cwd: tmpDir,
        env: {
          ...process.env,
          HOME: homeDir || process.env.HOME || os.homedir(),
          NO_BROWSER: 'true',
          CI: 'true',
        },
        stdio: ['ignore', 'pipe', 'pipe'],
      });

      let stdout = '';
      let stderr = '';
      proc.stdout.on('data', (d) => { stdout += d.toString(); });
      proc.stderr.on('data', (d) => { stderr += d.toString(); });

      const timer = setTimeout(() => {
        try { proc.kill('SIGKILL'); } catch {}
        done({ ok: false, raw: stdout, error: `gemini CLI timed out after ${timeoutMs}ms` });
      }, timeoutMs || DEFAULT_TIMEOUT_MS);

      proc.on('error', (err) => {
        done({ ok: false, raw: '', error: `Could not launch gemini CLI: ${err.message}` });
      });

      proc.on('close', (code) => {
        if (code !== 0) {
          const detail = stderr.trim() || stdout.trim().slice(0, 400) || `exit code ${code}`;
          return done({ ok: false, raw: stdout, error: `gemini CLI failed: ${detail}` });
        }
        return done({ ok: true, raw: stdout, error: '' });
      });
    } catch (err) {
      if (tmpDir) {
        try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch {}
      }
      resolve({ ok: false, raw: '', error: err.message });
    }
  });
}

/**
 * Backend 3: Antigravity CLI (`agy`) headless mode if signed in.
 */
function invokeAgyCli(wavBuffer, prompt, { binPath, model, timeoutMs, homeDir }) {
  return new Promise((resolve) => {
    let tmpDir = null;
    try {
      tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-agy-voice-'));
      const clipPath = path.join(tmpDir, 'voice-clip.wav');
      fs.writeFileSync(clipPath, wavBuffer, { mode: 0o600 });

      const fullPrompt = `${prompt}\n\nRead and listen to the audio file at absolute path: ${clipPath}`;
      const args = [
        '--disable-slash-commands',
        '--dangerously-skip-permissions',
        '--print-timeout', String(Math.max(10, Math.round((timeoutMs || DEFAULT_TIMEOUT_MS) / 1000))) + 's',
        ...(model ? ['--model', model] : []),
        '-p', fullPrompt,
      ];

      const cleanup = () => {
        if (tmpDir) {
          try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch {}
          tmpDir = null;
        }
      };

      let settled = false;
      const done = (result) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        cleanup();
        resolve(result);
      };

      const proc = spawn(binPath || 'agy', args, {
        cwd: tmpDir,
        env: { ...process.env, HOME: homeDir || process.env.HOME || os.homedir() },
        stdio: ['ignore', 'pipe', 'pipe'],
      });

      let stdout = '';
      let stderr = '';
      proc.stdout.on('data', (d) => { stdout += d.toString(); });
      proc.stderr.on('data', (d) => { stderr += d.toString(); });

      const timer = setTimeout(() => {
        try { proc.kill('SIGKILL'); } catch {}
        done({ ok: false, raw: stdout, error: `agy CLI timed out after ${timeoutMs}ms` });
      }, timeoutMs || DEFAULT_TIMEOUT_MS);

      proc.on('error', (err) => {
        done({ ok: false, raw: '', error: `Could not launch agy CLI: ${err.message}` });
      });

      proc.on('close', (code) => {
        if (code !== 0) {
          const detail = stderr.trim() || stdout.trim().slice(0, 400) || `exit code ${code}`;
          return done({ ok: false, raw: stdout, error: `agy CLI failed: ${detail}` });
        }
        return done({ ok: true, raw: stdout, error: '' });
      });
    } catch (err) {
      if (tmpDir) {
        try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch {}
      }
      resolve({ ok: false, raw: '', error: err.message });
    }
  });
}

/**
 * Send an unrecognized WAV audio snippet to Gemini to identify the intended
 * canonical RobOS voice command.
 *
 * @param {Buffer} wavBuffer Raw 16kHz WAV audio snippet
 * @param {object} [options]
 * @returns {Promise<{
 *   ok: boolean,
 *   matched: boolean,
 *   command: string,
 *   transcript: string,
 *   confidence: number,
 *   reason: string,
 *   via: string,
 *   model: string,
 *   elapsedMs: number,
 *   skipped?: boolean,
 *   ready?: boolean,
 *   setupHint?: string,
 *   error?: string
 * }>}
 */
async function matchAudioCommand(wavBuffer, options = {}) {
  const startedAt = Date.now();
  const homeDir = resolveHomeDir(options);
  const cfg = loadConfig(options);

  if (!Buffer.isBuffer(wavBuffer) || wavBuffer.length <= 44) {
    return {
      ok: false,
      matched: false,
      command: '',
      transcript: '',
      confidence: 0,
      reason: 'No audio snippet available for Gemini fallback.',
      via: '',
      model: cfg.model,
      elapsedMs: Date.now() - startedAt,
      skipped: true,
    };
  }

  if (wavBuffer.length > MAX_AUDIO_BYTES) {
    return {
      ok: false,
      matched: false,
      command: '',
      transcript: '',
      confidence: 0,
      reason: `Audio snippet too large (${wavBuffer.length} bytes > ${MAX_AUDIO_BYTES} limit).`,
      via: '',
      model: cfg.model,
      elapsedMs: Date.now() - startedAt,
      skipped: true,
    };
  }

  const prompt = buildCommandMatchingPrompt(options);
  const model = String(options.model || cfg.model || DEFAULT_MODEL);
  const timeoutMs = Number(options.timeoutMs || cfg.timeoutMs || DEFAULT_TIMEOUT_MS);
  const minConfidence = options.minConfidence !== undefined ? Number(options.minConfidence) : cfg.minConfidence;

  // Test / custom invoker hook (also prevents live network/CLI calls under ROBOS_TEST=1)
  let rawResult = null;
  let via = '';

  if (typeof options.invoker === 'function') {
    via = options.invokerVia || 'mock';
    rawResult = await options.invoker({ wavBuffer, prompt, model, timeoutMs, options });
  } else {
    if (process.env.ROBOS_TEST === '1' && !options.allowInTest) {
      return {
        ok: false,
        matched: false,
        command: '',
        transcript: '',
        confidence: 0,
        reason: 'Skipped live Gemini call under ROBOS_TEST=1.',
        via: '',
        model,
        elapsedMs: Date.now() - startedAt,
        skipped: true,
      };
    }

    const status = getGeminiAuthStatus(options);
    if (!status.ready) {
      return {
        ok: false,
        matched: false,
        command: '',
        transcript: '',
        confidence: 0,
        reason: status.reason,
        setupHint: status.setupHint,
        ready: false,
        via: '',
        model,
        elapsedMs: Date.now() - startedAt,
        skipped: true,
      };
    }

    via = status.activeBackend;
    if (via === 'api') {
      const apiInfo = resolveGeminiApiKey(options, cfg);
      rawResult = await invokeGeminiRestApi(wavBuffer, prompt, {
        apiKey: apiInfo.key,
        model,
        timeoutMs,
      });
    } else if (via === 'gemini-cli') {
      rawResult = await invokeGeminiCli(wavBuffer, prompt, {
        binPath: status.backends.geminiCli.binPath,
        model,
        timeoutMs,
        homeDir,
      });
    } else if (via === 'agy') {
      rawResult = await invokeAgyCli(wavBuffer, prompt, {
        binPath: status.backends.agy.binPath,
        model,
        timeoutMs,
        homeDir,
      });
    }
  }

  if (!rawResult || !rawResult.ok) {
    return {
      ok: false,
      matched: false,
      command: '',
      transcript: '',
      confidence: 0,
      reason: (rawResult && rawResult.error) || 'Gemini audio invocation failed.',
      error: (rawResult && rawResult.error) || 'Gemini audio invocation failed.',
      via,
      model,
      elapsedMs: Date.now() - startedAt,
    };
  }

  const parsed = parseGeminiCommandResponse(rawResult.raw);
  if (!parsed) {
    return {
      ok: false,
      matched: false,
      command: '',
      transcript: '',
      confidence: 0,
      reason: 'Could not parse JSON command match from Gemini response.',
      error: 'Invalid JSON response from Gemini',
      via,
      model,
      elapsedMs: Date.now() - startedAt,
    };
  }

  const command = stripWakePrefix(parsed.command || '');
  const transcript = String(parsed.transcript || '').trim();
  const confidence = Number.isFinite(Number(parsed.confidence)) ? Number(parsed.confidence) : (parsed.matched ? 0.8 : 0);
  const reason = String(parsed.reason || '').trim();

  const localQueryNorm = normalizeForComparison(options.localQuery || '');
  const matchedNorm = normalizeForComparison(command);
  const isDuplicateOfFailedQuery = Boolean(localQueryNorm && matchedNorm && localQueryNorm === matchedNorm);

  const accepted = Boolean(
    parsed.matched === true &&
    command &&
    confidence >= minConfidence &&
    !isDuplicateOfFailedQuery
  );

  return {
    ok: true,
    matched: accepted,
    command: accepted ? command : '',
    suggestedCommand: command,
    transcript,
    confidence,
    reason: isDuplicateOfFailedQuery
      ? `Gemini returned the same unrecognized command ("${command}").`
      : (reason || (accepted ? `Matched "${command}"` : 'Audio did not match a RobOS command.')),
    via,
    model,
    elapsedMs: Date.now() - startedAt,
  };
}

/**
 * Helper to wrap raw 16kHz 16-bit mono PCM bytes into a standard WAV Buffer.
 */
function pcm16kToWavBuffer(pcmBuffer, sampleRate = 16000) {
  if (!Buffer.isBuffer(pcmBuffer) || pcmBuffer.length === 0) return null;
  if (pcmBuffer.length >= 12 && pcmBuffer.toString('ascii', 0, 4) === 'RIFF') {
    return pcmBuffer;
  }
  const numChannels = 1;
  const bitsPerSample = 16;
  const byteRate = sampleRate * numChannels * (bitsPerSample / 8);
  const blockAlign = numChannels * (bitsPerSample / 8);
  const header = Buffer.alloc(44);
  header.write('RIFF', 0);
  header.writeUInt32LE(36 + pcmBuffer.length, 4);
  header.write('WAVE', 8);
  header.write('fmt ', 12);
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);
  header.writeUInt16LE(numChannels, 22);
  header.writeUInt32LE(sampleRate, 24);
  header.writeUInt32LE(byteRate, 28);
  header.writeUInt16LE(blockAlign, 32);
  header.writeUInt16LE(bitsPerSample, 34);
  header.write('data', 36);
  header.writeUInt32LE(pcmBuffer.length, 40);
  return Buffer.concat([header, pcmBuffer]);
}

module.exports = {
  DEFAULT_MODEL,
  DEFAULT_TIMEOUT_MS,
  DEFAULT_MIN_CONFIDENCE,
  CANONICAL_COMMAND_CATALOG,
  getConfigPath,
  loadConfig,
  saveConfig,
  getGeminiAuthStatus,
  loadHouseholdVoiceContext,
  buildCommandMatchingPrompt,
  parseGeminiCommandResponse,
  stripWakePrefix,
  matchAudioCommand,
  pcm16kToWavBuffer,
};
