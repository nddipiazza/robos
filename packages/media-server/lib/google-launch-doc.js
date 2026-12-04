'use strict';

/**
 * RobOS Media Server — Google Drive Launch Doc Sync & Tunnel Session Gate.
 *
 * Mirrors the exact household sharing approach used by RobOS Shopping Lists:
 *   1. Maintains a 256-bit cryptographic session key in `~/.config/robos/media-server-launch.json`
 *   2. Creates & updates a native Google Doc (`application/vnd.google-apps.document`) in Google Drive:
 *        Folder: "RobOS Media Server"
 *        Doc:    "RobOS Media Server — Launch Page"
 *      containing large 1-tap launch buttons for:
 *        - Media Server Launch Page (`/`)
 *        - RobOS Audio Player (`/audio-player/`)
 *        - RobOS Movie Player (`/movie-player/`)
 *        - RobOS Book Player / eReader (`/ereader/`)
 *   3. Gates public Cloudflare HTTPS tunnel traffic via `?auth=<token>` -> 1-year `HttpOnly`
 *      HMAC session cookie (`robos_media_session`), while keeping local LAN / loopback requests
 *      zero-friction for Roku TVs, desktop app sync, and MCP clients.
 */

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');

const FOLDER_MIME = 'application/vnd.google-apps.folder';
const GDOC_MIME = 'application/vnd.google-apps.document';
const DEFAULT_FOLDER_NAME = 'RobOS Media Server';
const DEFAULT_DOC_TITLE = 'RobOS Media Server — Launch Page';
const SESSION_COOKIE_NAME = 'robos_media_session';

function requireRobosLib(modName) {
  const candidates = [
    process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, modName),
    path.resolve(__dirname, '..', '..', 'robos-lib', modName),
    `/usr/local/share/robos/robos-lib/${modName}`,
  ].filter(Boolean);
  for (const p of candidates) {
    try { return require(p); } catch {}
  }
  throw new Error(`RobOS shared module "${modName}" not found.`);
}

function escHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function formatTimestamp(isoStr) {
  const d = isoStr ? new Date(isoStr) : new Date();
  if (Number.isNaN(d.getTime())) return String(isoStr || '—');
  return d.toLocaleString('en-US', {
    month: 'short',
    day: 'numeric',
    year: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  });
}

function googleDocEditUrl(docId) {
  const base = (process.env.ROBOS_GDOCS_WEB_BASE || 'https://docs.google.com').replace(/\/+$/, '');
  return `${base}/document/d/${docId}/edit`;
}

function googleDriveFolderUrl(folderId) {
  const base = (process.env.ROBOS_GDRIVE_WEB_BASE || 'https://drive.google.com').replace(/\/+$/, '');
  return `${base}/drive/folders/${folderId}`;
}

function getLaunchConfigPath({ homeDir } = {}) {
  const home = homeDir || process.env.HOME || os.homedir();
  const cfgDir = process.env.ROBOS_CONFIG_DIR || path.join(home, '.config', 'robos');
  return path.join(cfgDir, 'media-server-launch.json');
}

function loadLaunchConfig(opts = {}) {
  const filePath = getLaunchConfigPath(opts);
  let data = {};
  try {
    if (fs.existsSync(filePath)) {
      data = JSON.parse(fs.readFileSync(filePath, 'utf8')) || {};
    }
  } catch {}
  let dirty = false;
  if (!data.mobileAuthToken || String(data.mobileAuthToken).length < 32) {
    data.mobileAuthToken = crypto.randomBytes(32).toString('hex');
    dirty = true;
  }
  const normalized = {
    schema: 1,
    accountId: data.accountId || '',
    folderId: data.folderId || '',
    folderName: data.folderName || DEFAULT_FOLDER_NAME,
    folderUrl: data.folderUrl || '',
    docId: data.docId || '',
    docTitle: data.docTitle || DEFAULT_DOC_TITLE,
    docUrl: data.docUrl || '',
    publicTunnelUrl: data.publicTunnelUrl || '',
    lanUrl: data.lanUrl || '',
    mobileAuthToken: data.mobileAuthToken,
    sharedWith: Array.isArray(data.sharedWith) ? data.sharedWith : [],
    lastSyncedAt: data.lastSyncedAt || null,
    lastSyncStatus: data.lastSyncStatus || '',
    lastSyncMessage: data.lastSyncMessage || '',
  };
  if (dirty) {
    saveLaunchConfig(normalized, opts);
  }
  return normalized;
}

function saveLaunchConfig(patch = {}, opts = {}) {
  const filePath = getLaunchConfigPath(opts);
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  let prev = {};
  try {
    if (fs.existsSync(filePath)) prev = JSON.parse(fs.readFileSync(filePath, 'utf8')) || {};
  } catch {}
  const merged = {
    ...prev,
    ...patch,
    schema: 1,
    mobileAuthToken: patch.mobileAuthToken || prev.mobileAuthToken || crypto.randomBytes(32).toString('hex'),
  };
  fs.writeFileSync(filePath, JSON.stringify(merged, null, 2), { mode: 0o600 });
  return merged;
}

function computeSessionCookieValue(secretToken) {
  return crypto.createHmac('sha256', String(secretToken || 'robos-media-launch'))
    .update('robos-media-server-launch-session-v1')
    .digest('hex');
}

function parseCookies(cookieHeader = '') {
  const out = {};
  for (const part of String(cookieHeader || '').split(';')) {
    const idx = part.indexOf('=');
    if (idx <= 0) continue;
    const k = part.slice(0, idx).trim();
    const v = part.slice(idx + 1).trim();
    if (k) {
      try { out[k] = decodeURIComponent(v); } catch { out[k] = v; }
    }
  }
  return out;
}

function safeEqualHex(a, b) {
  const sa = String(a || '');
  const sb = String(b || '');
  if (!sa || !sb || sa.length !== sb.length) return false;
  try {
    return crypto.timingSafeEqual(Buffer.from(sa, 'utf8'), Buffer.from(sb, 'utf8'));
  } catch {
    return false;
  }
}

function isPublicProxiedRequest(req) {
  return Boolean(req.headers['cf-connecting-ip'] || req.headers['cf-ray'] || req.headers['x-forwarded-for']);
}

function withAuthToken(baseUrl, pathSuffix, token) {
  const cleanBase = String(baseUrl || '').replace(/\/+$/, '');
  if (!cleanBase) return '';
  const suffix = pathSuffix.startsWith('/') ? pathSuffix : `/${pathSuffix}`;
  if (!token) return `${cleanBase}${suffix}`;
  const sep = suffix.includes('?') ? '&' : '?';
  return `${cleanBase}${suffix}${sep}auth=${encodeURIComponent(token)}`;
}

function listGoogleAccounts({ homeDir } = {}) {
  try {
    const ca = requireRobosLib('cloud-accounts');
    const raw = ca.listAccounts(homeDir ? { homeDir } : {});
    const arr = Array.isArray(raw) ? raw : (raw?.accounts || []);
    return arr
      .filter((a) => a.provider === 'google')
      .map((a) => ({
        id: a.id,
        email: a.email || '',
        label: a.label || a.email || a.id,
        isDefault: Boolean(a.isDefault),
      }));
  } catch {
    return [];
  }
}

function renderGoogleLoginGateHtml({ state = {}, serverName = 'RobOS Media Server' } = {}) {
  const accounts = listGoogleAccounts();
  const m = String(state.accountId || '').match(/^google-(.+)-gmail-com$/i);
  const primaryEmail = accounts[0]?.email || (m ? `${m[1].replace(/-/g, '.')}@gmail.com` : 'your Google account');
  const docUrl = state.docUrl || '';
  const folderUrl = state.folderUrl || 'https://drive.google.com';

  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Sign in via Google Doc · ${escHtml(serverName)}</title>
  <style>
    body { margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center; padding: 20px; background: #15120f; color: #f1e9dc; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; }
    .card { max-width: 460px; width: 100%; background: #1c1814; border: 1px solid #3a3128; border-radius: 18px; padding: 28px 24px; text-align: center; box-shadow: 0 22px 54px rgba(0,0,0,0.55); }
    .lock { font-size: 40px; margin-bottom: 10px; }
    h1 { font-size: 21px; margin: 0 0 8px; color: #f1e9dc; }
    p { font-size: 14px; color: #b8aa96; line-height: 1.55; margin: 0 0 16px; }
    .email-pill { display: inline-block; background: rgba(232,163,61,0.14); color: #e8a33d; border: 1px solid rgba(232,163,61,0.38); border-radius: 999px; padding: 4px 13px; font-size: 13px; font-weight: 600; margin-bottom: 18px; }
    .btn-doc { display: block; width: 100%; box-sizing: border-box; padding: 14px 16px; border-radius: 12px; background: #e8a33d; color: #15120f; font-weight: 800; font-size: 15px; text-decoration: none; margin-bottom: 10px; }
    .btn-secondary { display: block; width: 100%; box-sizing: border-box; padding: 12px 16px; border-radius: 12px; background: #26211b; color: #f1e9dc; font-weight: 600; font-size: 14px; text-decoration: none; border: 1px solid #3a3128; margin-bottom: 10px; }
    .steps { text-align: left; font-size: 13px; color: #d8ccb8; background: #15120f; border: 1px solid #2e261f; border-radius: 12px; padding: 12px 14px 12px 28px; margin: 14px 0 0; line-height: 1.55; }
  </style>
</head>
<body>
  <div class="card">
    <div class="lock">🔒</div>
    <h1>Protected by Google Drive Access</h1>
    <p>This ${escHtml(serverName)} launch portal is private and gated through your shared Google Doc:</p>
    <div class="email-pill">${escHtml(primaryEmail)}</div>
    ${docUrl ? `<a class="btn-doc" href="${escHtml(docUrl)}">📄 Open My Media Launch Google Doc (1-Tap)</a>` : ''}
    <a class="btn-secondary" href="${escHtml(folderUrl)}">📁 Open Google Drive Folder</a>
    <ol class="steps">
      <li>Open <strong>RobOS Media Server — Launch Page</strong> in Google Docs.</li>
      <li>Tap <strong>👉 Open Media Server Launch Page</strong> (or tap Audio Player, Movie Player, or Book Player directly).</li>
      <li>Your browser receives a 1-year encrypted session cookie and launches the app!</li>
    </ol>
  </div>
</body>
</html>`;
}

/**
 * Verifies session cookie or `?auth=` query parameter on incoming HTTP requests.
 * Returns `{ allowed: true, redirected: boolean }` or writes 401/302 and returns `{ allowed: false }`.
 */
function verifyTunnelOrLanAccess(req, res, url, { homeDir, serverName } = {}) {
  const state = loadLaunchConfig({ homeDir });
  const expectedToken = state.mobileAuthToken;
  const expectedCookie = computeSessionCookieValue(expectedToken);
  const providedAuth = url.searchParams.get('auth') || '';

  if (providedAuth && safeEqualHex(providedAuth, expectedToken)) {
    const isHttps = String(req.headers['x-forwarded-proto'] || '').includes('https') || String(req.headers['cf-visitor'] || '').includes('https');
    const cookieParts = [
      `${SESSION_COOKIE_NAME}=${expectedCookie}`,
      'Path=/',
      'Max-Age=31536000',
      'HttpOnly',
      'SameSite=Lax',
      ...(isHttps ? ['Secure'] : []),
    ];
    res.setHeader('Set-Cookie', cookieParts.join('; '));

    // Strip `?auth=` on browser GET navigation so URLs stay clean
    const accept = String(req.headers.accept || '');
    if (req.method === 'GET' && accept.includes('text/html')) {
      const cleanUrl = new URL(url.toString());
      cleanUrl.searchParams.delete('auth');
      res.writeHead(302, { Location: cleanUrl.pathname + cleanUrl.search });
      res.end();
      return { allowed: false, redirected: true };
    }
    return { allowed: true, redirected: false, state };
  }

  // Allow all direct LAN & loopback traffic with zero friction
  if (!isPublicProxiedRequest(req)) {
    return { allowed: true, redirected: false, state };
  }

  // Public Cloudflare Tunnel request: check 1-year session cookie
  const cookies = parseCookies(req.headers.cookie || '');
  if (cookies[SESSION_COOKIE_NAME] && safeEqualHex(cookies[SESSION_COOKIE_NAME], expectedCookie)) {
    return { allowed: true, redirected: false, state };
  }

  if (url.pathname === '/api/health') {
    return { allowed: true, redirected: false, state };
  }

  const accept = String(req.headers.accept || '');
  if (req.method === 'GET' && (accept.includes('text/html') || url.pathname === '/' || url.pathname.startsWith('/audio-player') || url.pathname.startsWith('/movie-player') || url.pathname.startsWith('/ereader'))) {
    const html = renderGoogleLoginGateHtml({ state, serverName });
    res.writeHead(401, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
    res.end(html);
    return { allowed: false, redirected: false };
  }

  const body = JSON.stringify({ ok: false, error: 'Google Doc launch session required' });
  res.writeHead(401, { 'Content-Type': 'application/json; charset=utf-8', 'Content-Length': Buffer.byteLength(body) });
  res.end(body);
  return { allowed: false, redirected: false };
}

/**
 * Renders the mobile- and desktop-friendly Google Doc HTML with large launch buttons
 * for the Media Server Launch Page, Audio Player, Movie Player, and Book Player (eReader).
 */
function renderMediaLaunchGoogleDocHtml({
  state = {},
  counts = {},
  serverName = 'RobOS Media Server',
  syncedAt,
} = {}) {
  const token = state.mobileAuthToken || '';
  const tunnelBase = String(state.publicTunnelUrl || '').replace(/\/+$/, '');
  const lanBase = String(state.lanUrl || 'http://127.0.0.1:19234').replace(/\/+$/, '');
  const primaryBase = tunnelBase || lanBase;

  const launchPageHref = withAuthToken(primaryBase, '/', token);
  const audioHref = withAuthToken(primaryBase, '/audio-player/', token);
  const movieHref = withAuthToken(primaryBase, '/movie-player/', token);
  const bookHref = withAuthToken(primaryBase, '/ereader/', token);

  const lanLaunchHref = `${lanBase}/`;
  const lanAudioHref = `${lanBase}/audio-player/`;
  const lanMovieHref = `${lanBase}/movie-player/`;
  const lanBookHref = `${lanBase}/ereader/`;

  const moviesCount = Number(counts.movies || 0);
  const showsCount = Number(counts.shows || 0);
  const episodesCount = Number(counts.episodes || 0);
  const songsCount = Number(counts.musicTracks || 0);
  const albumsCount = Number(counts.albums || 0);
  const booksCount = Number(counts.books || 0);
  const syncedLabel = formatTimestamp(syncedAt || new Date().toISOString());

  const docTitle = state.docTitle || DEFAULT_DOC_TITLE;
  const folderLinkHtml = state.folderUrl
    ? `<p style="margin:6px 0 12px 0;font-size:10pt;color:#475569;">📁 Drive Folder: <a href="${escHtml(state.folderUrl)}" style="color:#0369a1;font-weight:bold;text-decoration:none;">${escHtml(state.folderName || DEFAULT_FOLDER_NAME)}</a> &nbsp;·&nbsp; Mode: <b>${tunnelBase ? 'Anywhere HTTPS (Wi-Fi &amp; 5G)' : 'Home Wi-Fi (LAN)'}</b></p>`
    : '';

  return `<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
  <title>${escHtml(docTitle)}</title>
</head>
<body style="font-family:Arial,Helvetica,sans-serif;color:#0f172a;max-width:740px;margin:0 auto;padding:8px;">
  <table style="width:100%;border-collapse:collapse;background-color:#1c1814;color:#f1e9dc;border:2px solid #e8a33d;">
    <tr>
      <td style="padding:16px 18px;">
        <h1 style="margin:0 0 6px 0;font-size:20pt;color:#f1e9dc;">🎬🎵📚 ${escHtml(serverName)} — App Launcher</h1>
        <p style="margin:0;font-size:10.5pt;color:#e8a33d;">
          <b>${songsCount.toLocaleString()}</b> songs &nbsp;·&nbsp;
          <b>${moviesCount.toLocaleString()}</b> movies &nbsp;·&nbsp;
          <b>${showsCount.toLocaleString()}</b> TV series (${episodesCount.toLocaleString()} eps) &nbsp;·&nbsp;
          <b>${booksCount.toLocaleString()}</b> books &nbsp;·&nbsp;
          Synced: <b>${escHtml(syncedLabel)}</b>
        </p>
      </td>
    </tr>
  </table>

  ${folderLinkHtml}

  <table style="width:100%;border-collapse:collapse;margin:14px 0 16px 0;border:3px solid #d97706;background-color:#fffbeb;">
    <tr>
      <td style="padding:20px 18px;text-align:center;">
        <p style="margin:0 0 8px 0;font-size:18pt;font-weight:bold;line-height:1.3;">
          <a href="${escHtml(launchPageHref)}" style="color:#b45309;text-decoration:underline;font-weight:bold;">👉 CLICK THIS TO OPEN THE MEDIA SERVER LAUNCH PAGE</a>
        </p>
        <p style="margin:0 0 10px 0;font-size:11pt;color:#78350f;">
          <a href="${escHtml(launchPageHref)}" style="color:#d97706;text-decoration:none;font-weight:bold;">🚀 Open the Big-Button Media Launcher (Choose Audio Player, Movie Player, or Book Player) →</a>
        </p>
        <p style="margin:0;padding:8px 10px;background-color:#fef2f2;border:1px solid #fecaca;color:#991b1b;font-size:10pt;font-weight:bold;">
          ⚠️ DO NOT TRY TO EDIT THIS DOC — This Google Doc is a READ-ONLY launcher. Click the Launch Page button above or any of the 3 Player buttons below!
        </p>
      </td>
    </tr>
  </table>

  <h2 style="margin:18px 0 10px 0;font-size:13.5pt;color:#0f172a;">🎯 Or Launch an App Directly (1-Click):</h2>

  <table style="width:100%;border-collapse:collapse;margin:0 0 12px 0;border:3px solid #db2777;background-color:#fdf2f8;">
    <tr>
      <td style="padding:18px 18px;text-align:center;">
        <p style="margin:0 0 6px 0;font-size:16.5pt;font-weight:bold;line-height:1.3;">
          <a href="${escHtml(audioHref)}" style="color:#be185d;text-decoration:underline;font-weight:bold;">🎵 LAUNCH AUDIO PLAYER</a>
        </p>
        <p style="margin:0;font-size:10.5pt;color:#831843;">
          <b>${songsCount.toLocaleString()} Songs${albumsCount ? ` · ${albumsCount.toLocaleString()} Albums` : ''}</b> — Stream albums, artists, playlists &amp; continuous queue on phone or desktop
        </p>
      </td>
    </tr>
  </table>

  <table style="width:100%;border-collapse:collapse;margin:0 0 12px 0;border:3px solid #0284c7;background-color:#eff6ff;">
    <tr>
      <td style="padding:18px 18px;text-align:center;">
        <p style="margin:0 0 6px 0;font-size:16.5pt;font-weight:bold;line-height:1.3;">
          <a href="${escHtml(movieHref)}" style="color:#0369a1;text-decoration:underline;font-weight:bold;">🎬 LAUNCH MOVIE PLAYER</a>
        </p>
        <p style="margin:0;font-size:10.5pt;color:#0c4a6e;">
          <b>${moviesCount.toLocaleString()} Movies · ${showsCount.toLocaleString()} TV Series (${episodesCount.toLocaleString()} Episodes)</b> — Posters, Show &amp; Season Navigator, synced subtitles &amp; HD streaming
        </p>
      </td>
    </tr>
  </table>

  <table style="width:100%;border-collapse:collapse;margin:0 0 16px 0;border:3px solid #059669;background-color:#ecfdf5;">
    <tr>
      <td style="padding:18px 18px;text-align:center;">
        <p style="margin:0 0 6px 0;font-size:16.5pt;font-weight:bold;line-height:1.3;">
          <a href="${escHtml(bookHref)}" style="color:#047857;text-decoration:underline;font-weight:bold;">📚 LAUNCH BOOK PLAYER (RobOS eReader)</a>
        </p>
        <p style="margin:0;font-size:10.5pt;color:#064e3b;">
          <b>${booksCount.toLocaleString()} Books &amp; Audiobooks</b> — Plex-style Book Theater for EPUB, PDF, Amazon Kindle (AZW3/MOBI) &amp; M4B
        </p>
      </td>
    </tr>
  </table>

  <table style="width:100%;border-collapse:collapse;margin:14px 0 6px 0;border:1px solid #cbd5e1;background-color:#f8fafc;">
    <tr>
      <td style="padding:12px 14px;font-size:10pt;color:#334155;">
        <p style="margin:0 0 6px 0;font-weight:bold;color:#0f172a;">🏠 Home Wi-Fi Direct LAN Links (Fastest when at home):</p>
        <p style="margin:0;line-height:1.6;">
          • <a href="${escHtml(lanLaunchHref)}" style="color:#0369a1;font-weight:bold;">Media Launch Page (${escHtml(lanLaunchHref)})</a><br/>
          • <a href="${escHtml(lanAudioHref)}" style="color:#be185d;font-weight:bold;">Audio Player (${escHtml(lanAudioHref)})</a> &nbsp;|&nbsp;
          <a href="${escHtml(lanMovieHref)}" style="color:#0369a1;font-weight:bold;">Movie Player (${escHtml(lanMovieHref)})</a> &nbsp;|&nbsp;
          <a href="${escHtml(lanBookHref)}" style="color:#047857;font-weight:bold;">Book Player (${escHtml(lanBookHref)})</a>
        </p>
      </td>
    </tr>
  </table>
</body>
</html>`;
}

function createGoogleDocsDriveApi({ accountId, homeDir, tokens, fetchImpl }) {
  const { driveFetch, readDriveError, DriveError } = requireRobosLib('google-drive-fetch');
  const backends = requireRobosLib('config-sync-backends');
  const tokenSource = tokens || backends.googleTokenProvider(accountId, { homeDir });

  async function request(method, url, { body, headers = {}, raw = false, retried = false } = {}) {
    const token = await tokenSource.get();
    const res = await driveFetch(
      url,
      { method, headers: { Authorization: `Bearer ${token}`, ...headers }, body },
      { fetchImpl, timeoutMs: 45000 },
    );
    if (res.status === 401 && !retried && tokenSource.refresh) {
      await tokenSource.refresh();
      return request(method, url, { body, headers, raw, retried: true });
    }
    if (!res.ok) {
      const err = await readDriveError(res);
      throw new DriveError(err.userMessage, err.status, err.reason, err.kind);
    }
    if (raw) return Buffer.from(await res.arrayBuffer());
    if (res.status === 204) return null;
    return res.json();
  }

  const qStr = (s) => `'${String(s).replace(/\\/g, '\\\\').replace(/'/g, "\\'")}'`;
  const common = 'supportsAllDrives=true&includeItemsFromAllDrives=true';

  async function listChildren(parentId) {
    const parts = [`${qStr(parentId)} in parents`, 'trashed = false'];
    const url = `/drive/v3/files?q=${encodeURIComponent(parts.join(' and '))}&fields=${encodeURIComponent('files(id,name,mimeType,modifiedTime,webViewLink)')}&pageSize=100&${common}`;
    const res = await request('GET', url);
    return res.files || [];
  }

  async function findFolderByName(name) {
    const parts = [`name = ${qStr(name)}`, `mimeType = ${qStr(FOLDER_MIME)}`, 'trashed = false'];
    const url = `/drive/v3/files?q=${encodeURIComponent(parts.join(' and '))}&fields=${encodeURIComponent('files(id,name,modifiedTime)')}&pageSize=10&${common}`;
    const res = await request('GET', url);
    return (res.files || [])[0] || null;
  }

  async function getFile(fileId) {
    return request('GET', `/drive/v3/files/${encodeURIComponent(fileId)}?fields=${encodeURIComponent('id,name,mimeType,modifiedTime,webViewLink')}&supportsAllDrives=true`);
  }

  async function createFolder(name, parentId) {
    return request('POST', '/drive/v3/files?fields=id,name&supportsAllDrives=true', {
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name,
        mimeType: FOLDER_MIME,
        ...(parentId ? { parents: [parentId] } : {}),
      }),
    });
  }

  async function createMultipartFile({ name, parentId, targetMimeType, contentMimeType, buf }) {
    const boundary = `robos-media-${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}`;
    const meta = JSON.stringify({
      name,
      mimeType: targetMimeType,
      ...(parentId ? { parents: [parentId] } : {}),
    });
    const payload = Buffer.concat([
      Buffer.from(`--${boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${meta}\r\n--${boundary}\r\nContent-Type: ${contentMimeType}\r\n\r\n`),
      Buffer.isBuffer(buf) ? buf : Buffer.from(String(buf), 'utf8'),
      Buffer.from(`\r\n--${boundary}--`),
    ]);
    return request('POST', '/upload/drive/v3/files?uploadType=multipart&fields=id,name,mimeType,webViewLink&supportsAllDrives=true', {
      headers: { 'Content-Type': `multipart/related; boundary=${boundary}` },
      body: payload,
    });
  }

  async function updateFileMedia(fileId, contentMimeType, buf) {
    return request('PATCH', `/upload/drive/v3/files/${encodeURIComponent(fileId)}?uploadType=media&fields=id,name,modifiedTime&supportsAllDrives=true`, {
      headers: { 'Content-Type': contentMimeType },
      body: Buffer.isBuffer(buf) ? buf : Buffer.from(String(buf), 'utf8'),
    });
  }

  async function sharePermission(fileId, email, role = 'reader', message = '') {
    const params = new URLSearchParams({ sendNotificationEmail: 'true', supportsAllDrives: 'true', fields: 'id,emailAddress,role' });
    if (message) params.set('emailMessage', message);
    return request('POST', `/drive/v3/files/${encodeURIComponent(fileId)}/permissions?${params}`, {
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ type: 'user', role, emailAddress: email }),
    });
  }

  return {
    listChildren,
    findFolderByName,
    getFile,
    createFolder,
    createMultipartFile,
    updateFileMedia,
    sharePermission,
  };
}

/**
 * Creates or updates the native Google Doc (`RobOS Media Server — Launch Page`) in Google Drive.
 */
async function syncMediaLaunchGoogleDoc({
  homeDir,
  accountId,
  publicTunnelUrl,
  lanUrl,
  counts = {},
  serverName = 'RobOS Media Server',
  shareEmails = [],
  tokens,
  fetchImpl,
} = {}) {
  const stateBefore = loadLaunchConfig({ homeDir });
  let effectiveAccountId = accountId || stateBefore.accountId;
  if (!effectiveAccountId && !tokens) {
    const accounts = listGoogleAccounts({ homeDir });
    const chosen = accounts.find((a) => a.isDefault) || accounts[0];
    if (chosen) effectiveAccountId = chosen.id;
  }
  if (!effectiveAccountId && !tokens) {
    throw new Error('No Google account configured in RobOS Cloud Accounts.');
  }

  const api = createGoogleDocsDriveApi({ accountId: effectiveAccountId, homeDir, tokens, fetchImpl });

  // 1. Resolve or create Drive folder ("RobOS Media Server")
  let folderId = stateBefore.folderId || '';
  let folderName = stateBefore.folderName || DEFAULT_FOLDER_NAME;
  if (folderId) {
    try {
      const meta = await api.getFile(folderId);
      folderName = meta.name || DEFAULT_FOLDER_NAME;
    } catch {
      folderId = '';
    }
  }
  if (!folderId) {
    const existing = await api.findFolderByName(DEFAULT_FOLDER_NAME);
    if (existing) {
      folderId = existing.id;
      folderName = existing.name || DEFAULT_FOLDER_NAME;
    } else {
      const created = await api.createFolder(DEFAULT_FOLDER_NAME);
      folderId = created.id;
      folderName = created.name || DEFAULT_FOLDER_NAME;
    }
  }
  const folderUrl = googleDriveFolderUrl(folderId);

  // 2. Resolve or create Google Doc ("RobOS Media Server — Launch Page")
  const docTitle = stateBefore.docTitle || DEFAULT_DOC_TITLE;
  let docId = stateBefore.docId || '';
  if (docId) {
    try {
      await api.getFile(docId);
    } catch {
      docId = '';
    }
  }
  if (!docId) {
    const children = await api.listChildren(folderId);
    const match = children.find((f) => f.mimeType === GDOC_MIME && f.name === docTitle);
    if (match) docId = match.id;
  }

  const syncedAt = new Date().toISOString();
  const nextState = {
    ...stateBefore,
    accountId: effectiveAccountId || stateBefore.accountId,
    folderId,
    folderName,
    folderUrl,
    docTitle,
    publicTunnelUrl: publicTunnelUrl !== undefined ? String(publicTunnelUrl || '').trim() : stateBefore.publicTunnelUrl,
    lanUrl: lanUrl !== undefined ? String(lanUrl || '').trim() : stateBefore.lanUrl,
  };

  const docHtml = renderMediaLaunchGoogleDocHtml({
    state: nextState,
    counts,
    serverName,
    syncedAt,
  });

  if (!docId) {
    const createdDoc = await api.createMultipartFile({
      name: docTitle,
      parentId: folderId,
      targetMimeType: GDOC_MIME,
      contentMimeType: 'text/html; charset=UTF-8',
      buf: Buffer.from(docHtml, 'utf8'),
    });
    docId = createdDoc.id;
  } else {
    await api.updateFileMedia(docId, 'text/html; charset=UTF-8', Buffer.from(docHtml, 'utf8'));
  }

  const docUrl = googleDocEditUrl(docId);
  const sharedSet = new Set(nextState.sharedWith || []);
  for (const rawEmail of shareEmails || []) {
    const email = String(rawEmail || '').trim();
    if (!email) continue;
    await api.sharePermission(
      docId,
      email,
      'reader',
      `Here is the ${serverName} Launch Page with 1-click buttons for Audio Player, Movie Player, and Book Player!`,
    );
    sharedSet.add(email.toLowerCase());
  }

  const saved = saveLaunchConfig({
    ...nextState,
    docId,
    docUrl,
    sharedWith: [...sharedSet],
    lastSyncedAt: syncedAt,
    lastSyncStatus: 'ok',
    lastSyncMessage: `Synced "${docTitle}" to Google Drive.`,
  }, { homeDir });

  return saved;
}

module.exports = {
  DEFAULT_FOLDER_NAME,
  DEFAULT_DOC_TITLE,
  SESSION_COOKIE_NAME,
  getLaunchConfigPath,
  loadLaunchConfig,
  saveLaunchConfig,
  computeSessionCookieValue,
  verifyTunnelOrLanAccess,
  renderGoogleLoginGateHtml,
  renderMediaLaunchGoogleDocHtml,
  syncMediaLaunchGoogleDoc,
  withAuthToken,
};
