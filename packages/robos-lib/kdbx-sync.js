'use strict';

// RobOS Pass Sync client — keeps a local KeePassXC (.kdbx) vault in step with a copy stored
// on a RobOS Server (packages/pass-manager/server/sync-server.cjs, default :19237).
//
// The server only ever holds the encrypted .kdbx bytes. When both sides changed since the
// last sync, the server copy is downloaded to a temp file and merged into the unlocked local
// vault with `keepassxc-cli merge` (entries matched by UUID, newest wins), then uploaded as
// the next revision with optimistic concurrency (If-Match).
//
// Settings live in <vault dir>/sync-settings.json (mode 0600):
//   { serverUrl, token, caFile, deviceName, autoSync, links: { <dbPath>: { vaultId, ... } } }

const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const https = require('https');
const crypto = require('crypto');
const kdbx = require('./kdbx-vault');

const DEFAULT_PORT = 19237;
const REQUEST_TIMEOUT_MS = 30000;
const MAX_MERGE_ATTEMPTS = 3;

class SyncError extends Error {
  constructor(message, { status = 0, body = null, code = '' } = {}) {
    super(message);
    this.status = status;
    this.body = body;
    this.code = code;
  }
}

// ── Settings ────────────────────────────────────────────────────────────────

function getSettingsPath() {
  return path.join(kdbx.getDefaultVaultDir(), 'sync-settings.json');
}

function readSettings() {
  try {
    const st = JSON.parse(fs.readFileSync(getSettingsPath(), 'utf8'));
    if (!st.links || typeof st.links !== 'object') st.links = {};
    return st;
  } catch {
    return { serverUrl: '', token: '', caFile: '', deviceName: '', autoSync: false, links: {} };
  }
}

function writeSettings(st) {
  const file = getSettingsPath();
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(st, null, 2) + '\n', { mode: 0o600 });
  fs.renameSync(tmp, file);
  return st;
}

function normalizeServerUrl(raw) {
  let s = String(raw || '').trim();
  if (!s) return '';
  if (!/^https?:\/\//i.test(s)) s = `http://${s}`;
  let u;
  try { u = new URL(s); } catch { throw new SyncError(`Not a valid server address: ${raw}`); }
  if (!u.port && u.protocol === 'http:') u.port = String(DEFAULT_PORT);
  return `${u.protocol}//${u.host}`;
}

function defaultDeviceName() {
  return `${os.userInfo().username}@${os.hostname()}`;
}

/** Settings safe to show in the UI: the token is replaced by `hasToken`. */
function getSettings() {
  const st = readSettings();
  return {
    ok: true,
    serverUrl: st.serverUrl || '',
    hasToken: Boolean(st.token),
    caFile: st.caFile || '',
    deviceName: st.deviceName || defaultDeviceName(),
    autoSync: Boolean(st.autoSync),
    links: st.links,
  };
}

/** Update connection settings. A blank or omitted token keeps the saved one. */
function saveSettings({ serverUrl, token, caFile, deviceName, autoSync } = {}) {
  const st = readSettings();
  if (serverUrl !== undefined) st.serverUrl = normalizeServerUrl(serverUrl);
  if (token) st.token = String(token).trim();
  if (caFile !== undefined) st.caFile = String(caFile || '').trim();
  if (deviceName !== undefined) st.deviceName = String(deviceName || '').trim().slice(0, 80);
  if (autoSync !== undefined) st.autoSync = Boolean(autoSync);
  writeSettings(st);
  return getSettings();
}

function forgetServer() {
  const st = readSettings();
  st.token = '';
  st.links = {};
  writeSettings(st);
  return getSettings();
}

function getLink(dbPath) {
  return readSettings().links[path.resolve(dbPath)] || null;
}

function setLink(dbPath, link) {
  const st = readSettings();
  const key = path.resolve(dbPath);
  if (link) st.links[key] = link;
  else delete st.links[key];
  writeSettings(st);
  return link;
}

// ── HTTP client ─────────────────────────────────────────────────────────────

function createClient(opts = {}) {
  const st = readSettings();
  const serverUrl = normalizeServerUrl(opts.serverUrl !== undefined ? opts.serverUrl : st.serverUrl);
  const token = opts.token || st.token || '';
  const caFile = opts.caFile !== undefined ? opts.caFile : st.caFile;
  const device = opts.deviceName || st.deviceName || defaultDeviceName();
  if (!serverUrl) throw new SyncError('Set the RobOS Server address first.', { code: 'not-configured' });
  const base = new URL(serverUrl);
  const transport = base.protocol === 'https:' ? https : http;
  const ca = caFile ? fs.readFileSync(caFile) : undefined;

  function request(method, pathname, { body = null, headers = {}, binary = false, auth = true } = {}) {
    return new Promise((resolve, reject) => {
      const h = { Accept: binary ? 'application/octet-stream' : 'application/json', 'X-RobOS-Device': encodeURIComponent(device), ...headers };
      if (auth) {
        if (!token) return reject(new SyncError('Enter the RobOS Pass Sync token for this server.', { code: 'no-token' }));
        h.Authorization = `Bearer ${token}`;
      }
      if (body) h['Content-Length'] = body.length;
      const req = transport.request({
        protocol: base.protocol,
        hostname: base.hostname,
        port: base.port,
        method,
        path: pathname,
        headers: h,
        timeout: REQUEST_TIMEOUT_MS,
        ca,
      }, (res) => {
        const chunks = [];
        res.on('data', (c) => chunks.push(c));
        res.on('end', () => {
          const buf = Buffer.concat(chunks);
          const isJson = String(res.headers['content-type'] || '').includes('application/json');
          let json = null;
          if (isJson) { try { json = JSON.parse(buf.toString('utf8')); } catch {} }
          if (res.statusCode >= 400) {
            const msg = (json && json.error) || `RobOS Server answered HTTP ${res.statusCode}.`;
            return reject(new SyncError(msg, { status: res.statusCode, body: json }));
          }
          resolve({ status: res.statusCode, headers: res.headers, json, buffer: binary ? buf : null });
        });
      });
      req.on('timeout', () => req.destroy(new SyncError(`RobOS Server ${serverUrl} did not answer in time.`, { code: 'timeout' })));
      req.on('error', (e) => reject(e instanceof SyncError ? e : new SyncError(`Cannot reach RobOS Server ${serverUrl}: ${e.message}`, { code: 'unreachable' })));
      if (body) req.write(body);
      req.end();
    });
  }

  const enc = encodeURIComponent;
  return {
    serverUrl,
    device,
    health: async () => (await request('GET', '/api/health', { auth: false })).json,
    listVaults: async () => (await request('GET', '/api/vaults')).json.vaults,
    getVault: async (id) => (await request('GET', `/api/vaults/${enc(id)}`)).json.vault,
    createVault: async ({ name, description = '', content }) => {
      const q = `?name=${enc(name)}${description ? `&description=${enc(description)}` : ''}`;
      return (await request('POST', `/api/vaults${q}`, { body: content, headers: { 'Content-Type': 'application/octet-stream' } })).json.vault;
    },
    updateVault: async (id, patch) => {
      const body = Buffer.from(JSON.stringify(patch || {}));
      return (await request('PATCH', `/api/vaults/${enc(id)}`, { body, headers: { 'Content-Type': 'application/json' } })).json.vault;
    },
    deleteVault: async (id, { revision } = {}) => {
      const headers = revision ? { 'If-Match': `"${revision}"` } : {};
      return (await request('DELETE', `/api/vaults/${enc(id)}`, { headers })).json;
    },
    download: async (id, revision = null) => {
      const p = revision == null ? `/api/vaults/${enc(id)}/content` : `/api/vaults/${enc(id)}/revisions/${enc(revision)}/content`;
      const res = await request('GET', p, { binary: true });
      return { content: res.buffer, revision: Number(res.headers['x-robos-revision']), sha256: res.headers['x-robos-sha256'] || '' };
    },
    upload: async (id, content, baseRevision, { resolves = [] } = {}) => {
      const headers = { 'Content-Type': 'application/octet-stream', 'If-Match': `"${baseRevision}"` };
      if (resolves.length) headers['X-RobOS-Resolves'] = resolves.join(',');
      const res = await request('PUT', `/api/vaults/${enc(id)}/content`, { body: content, headers });
      return res.json;
    },
    listRevisions: async (id) => (await request('GET', `/api/vaults/${enc(id)}/revisions`)).json.revisions,
    downloadIncoming: async (id, incomingId) => {
      const res = await request('GET', `/api/vaults/${enc(id)}/incoming/${enc(incomingId)}/content`, { binary: true });
      return { content: res.buffer, sha256: res.headers['x-robos-sha256'] || '' };
    },
    discardIncoming: async (id, incomingId) => (await request('DELETE', `/api/vaults/${enc(id)}/incoming/${enc(incomingId)}`)).json,
    // Google Drive mirror (runs on the RobOS Server with a Google account signed in there)
    googleAccounts: async () => (await request('GET', '/api/google/accounts')).json.accounts,
    getDrive: async (id) => (await request('GET', `/api/vaults/${enc(id)}/google-drive`)).json.googleDrive,
    setDrive: async (id, body) => {
      const res = await request('PUT', `/api/vaults/${enc(id)}/google-drive`, { body: Buffer.from(JSON.stringify(body || {})), headers: { 'Content-Type': 'application/json' } });
      return res.json;
    },
    syncDrive: async (id) => (await request('POST', `/api/vaults/${enc(id)}/google-drive/sync`)).json,
    disableDrive: async (id) => (await request('DELETE', `/api/vaults/${enc(id)}/google-drive`)).json,
    createFromDrive: async (body) => {
      const res = await request('POST', '/api/vaults/from-google-drive', { body: Buffer.from(JSON.stringify(body || {})), headers: { 'Content-Type': 'application/json' } });
      return res.json.vault;
    },
  };
}

// ── Sync engine ─────────────────────────────────────────────────────────────

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

function fileSha256(file) {
  try { return sha256(fs.readFileSync(file)); } catch { return ''; }
}

function writeFileAtomic(file, data) {
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  const tmp = `${file}.sync-${process.pid}-${crypto.randomBytes(4).toString('hex')}.tmp`;
  fs.writeFileSync(tmp, data, { mode: 0o600 });
  fs.renameSync(tmp, file);
}

function makeLink(vault, sha) {
  return {
    vaultId: vault.id,
    vaultName: vault.name,
    revision: vault.revision,
    sha256: sha,
    syncedAt: new Date().toISOString(),
  };
}

function wrap(fn) {
  return async (...args) => {
    try {
      return await fn(...args);
    } catch (e) {
      return { ok: false, error: e.message, status: e.status || 0, code: e.code || '' };
    }
  };
}

/**
 * Compare the local vault with its linked server copy without changing anything.
 * state: unlinked | in-sync | local-ahead | remote-ahead | diverged | remote-missing | local-missing
 */
async function getStatus({ dbPath = kdbx.getDefaultKdbxPath(), client } = {}) {
  const resolved = path.resolve(dbPath);
  const settings = getSettings();
  const link = getLink(resolved);
  const out = { ok: true, dbPath: resolved, configured: Boolean(settings.serverUrl && settings.hasToken), link, state: 'unlinked' };
  if (!link) return out;
  const localExists = fs.existsSync(resolved);
  const localChanged = !localExists || fileSha256(resolved) !== link.sha256;
  let remote;
  try {
    remote = await (client || createClient()).getVault(link.vaultId);
  } catch (e) {
    if (e.status === 404) return { ...out, state: 'remote-missing' };
    return { ...out, ok: false, state: 'unreachable', error: e.message };
  }
  const remoteChanged = remote.revision !== link.revision;
  out.remote = remote;
  if (!localExists) out.state = 'local-missing';
  else if (!localChanged && !remoteChanged) out.state = 'in-sync';
  else if (localChanged && !remoteChanged) out.state = 'local-ahead';
  else if (!localChanged && remoteChanged) out.state = 'remote-ahead';
  else out.state = 'diverged';
  out.incoming = remote.incoming || [];
  if (localExists && out.incoming.length) out.state = 'incoming';
  return out;
}

/** Upload the local vault to the server as a new remote vault and link the two. */
async function publish({ dbPath = kdbx.getDefaultKdbxPath(), name, description = '', client } = {}) {
  const resolved = path.resolve(dbPath);
  if (!fs.existsSync(resolved)) throw new SyncError(`Keystore file not found: ${resolved}`);
  const content = fs.readFileSync(resolved);
  if (!kdbx.isKdbxBuffer(content)) throw new SyncError('The active file is not a KeePassXC (.kdbx) database.');
  const c = client || createClient();
  const vault = await c.createVault({ name: name || path.basename(resolved, '.kdbx'), description, content });
  setLink(resolved, makeLink(vault, sha256(content)));
  return { ok: true, action: 'published', vault, dbPath: resolved };
}

function mergeFile(resolved, tmpFile, remotePassword) {
  const merged = kdbx.mergeDatabase({
    dbPath: resolved,
    sourcePath: tmpFile,
    sameCredentials: !remotePassword,
    sourcePassword: remotePassword,
  });
  try { fs.unlinkSync(tmpFile); } catch {}
  if (!merged.ok) {
    throw new SyncError(merged.locked
      ? 'Unlock this keystore so the server changes can be merged into it.'
      : merged.error, { code: merged.locked ? 'locked' : (merged.needsSourceCredentials ? 'remote-credentials' : 'merge-failed') });
  }
  return merged;
}

/**
 * Merge the server copy, and any incoming copies edited outside RobOS (a phone through
 * Google Drive), into the unlocked local vault and push the result, retrying when another
 * device uploads in between. Incoming copies that were merged are resolved on the server.
 */
async function mergeAndPush(c, resolved, vaultId, { remotePassword = '', incoming = [] } = {}) {
  const tmpDir = fs.mkdtempSync(path.join(path.dirname(resolved), '.robos-sync-'));
  const merges = [];
  try {
    let pending = incoming;
    for (let attempt = 1; attempt <= MAX_MERGE_ATTEMPTS; attempt++) {
      const remote = await c.download(vaultId);
      const tmpFile = path.join(tmpDir, `remote-r${remote.revision}.kdbx`);
      fs.writeFileSync(tmpFile, remote.content, { mode: 0o600 });
      const merged = mergeFile(resolved, tmpFile, remotePassword);
      merges.push({ source: 'server', revision: remote.revision, changes: merged.changes, summary: merged.summary });

      const resolves = [];
      for (const inc of pending) {
        const dl = await c.downloadIncoming(vaultId, inc.id);
        const incFile = path.join(tmpDir, `incoming-${inc.id}.kdbx`);
        fs.writeFileSync(incFile, dl.content, { mode: 0o600 });
        const m = mergeFile(resolved, incFile, remotePassword);
        merges.push({ source: inc.id, label: inc.label || inc.id, changes: m.changes, summary: m.summary });
        resolves.push(`${inc.id}:${dl.sha256 || inc.sha256}`);
      }

      const content = fs.readFileSync(resolved);
      try {
        const res = await c.upload(vaultId, content, remote.revision, { resolves });
        setLink(resolved, makeLink(res.vault, sha256(content)));
        return { vault: res.vault, merges, unchanged: res.unchanged, resolved: res.resolved || [] };
      } catch (e) {
        if (e.status !== 409 || attempt === MAX_MERGE_ATTEMPTS) throw e;
        // Another device uploaded: re-read which incoming copies are still waiting.
        pending = ((await c.getVault(vaultId)).incoming) || [];
      }
    }
    throw new SyncError('The server copy kept changing during sync. Try again.');
  } finally {
    try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch {}
  }
}

/**
 * Two-way sync of a linked vault:
 *   remote unchanged, local changed  → upload
 *   remote changed, local unchanged  → download and replace the local file
 *   both changed                     → keepassxc-cli merge server copy into local, upload
 */
async function sync({ dbPath = kdbx.getDefaultKdbxPath(), remotePassword = '', client } = {}) {
  const resolved = path.resolve(dbPath);
  const link = getLink(resolved);
  if (!link) throw new SyncError('This keystore is not linked to a RobOS Server vault yet.', { code: 'unlinked' });
  const c = client || createClient();

  let remote;
  try {
    remote = await c.getVault(link.vaultId);
  } catch (e) {
    if (e.status === 404) throw new SyncError('The linked vault no longer exists on the RobOS Server. Publish it again or link another vault.', { status: 404, code: 'remote-missing' });
    throw e;
  }

  if (!fs.existsSync(resolved)) {
    const dl = await c.download(link.vaultId);
    writeFileAtomic(resolved, dl.content);
    setLink(resolved, makeLink({ ...remote, revision: dl.revision }, sha256(dl.content)));
    return { ok: true, action: 'downloaded', vault: remote, dbPath: resolved, incomingPending: (remote.incoming || []).length };
  }

  const incoming = remote.incoming || [];
  if (incoming.length) {
    const merged = await mergeAndPush(c, resolved, link.vaultId, { remotePassword, incoming });
    return { ok: true, action: 'merged', vault: merged.vault, merges: merged.merges, resolved: merged.resolved, dbPath: resolved };
  }

  const localContent = fs.readFileSync(resolved);
  const localChanged = sha256(localContent) !== link.sha256;
  const remoteChanged = remote.revision !== link.revision;

  if (!localChanged && !remoteChanged) {
    setLink(resolved, { ...link, syncedAt: new Date().toISOString() });
    return { ok: true, action: 'up-to-date', vault: remote, dbPath: resolved };
  }

  if (!localChanged && remoteChanged) {
    const dl = await c.download(link.vaultId);
    // Only fast-forward if nothing was saved locally while the download was in flight.
    if (fileSha256(resolved) === link.sha256) {
      writeFileAtomic(resolved, dl.content);
      setLink(resolved, makeLink({ ...remote, revision: dl.revision }, sha256(dl.content)));
      return { ok: true, action: 'downloaded', vault: { ...remote, revision: dl.revision }, dbPath: resolved };
    }
  }

  if (localChanged && !remoteChanged) {
    try {
      const res = await c.upload(link.vaultId, localContent, remote.revision);
      setLink(resolved, makeLink(res.vault, sha256(localContent)));
      return { ok: true, action: 'uploaded', vault: res.vault, dbPath: resolved };
    } catch (e) {
      if (e.status !== 409) throw e;
      // Another device uploaded since we looked: fall through to merge.
    }
  }

  const merged = await mergeAndPush(c, resolved, link.vaultId, { remotePassword });
  return { ok: true, action: 'merged', vault: merged.vault, merges: merged.merges, dbPath: resolved };
}

/**
 * Link the local keystore path to an existing server vault. If the local file does not exist
 * the server copy is downloaded; otherwise the two are merged (requires the local vault to be
 * unlocked) so nothing on either side is lost.
 */
async function link({ dbPath = kdbx.getDefaultKdbxPath(), vaultId, remotePassword = '', client } = {}) {
  if (!vaultId) throw new SyncError('Choose a server vault to link.');
  const resolved = path.resolve(dbPath);
  const c = client || createClient();
  const remote = await c.getVault(vaultId);
  if (!fs.existsSync(resolved)) {
    const dl = await c.download(vaultId);
    writeFileAtomic(resolved, dl.content);
    setLink(resolved, makeLink({ ...remote, revision: dl.revision }, sha256(dl.content)));
    return { ok: true, action: 'downloaded', vault: remote, dbPath: resolved };
  }
  const merged = await mergeAndPush(c, resolved, vaultId, { remotePassword, incoming: remote.incoming || [] });
  return { ok: true, action: 'merged', vault: merged.vault, merges: merged.merges, dbPath: resolved };
}

function unlink({ dbPath = kdbx.getDefaultKdbxPath() } = {}) {
  setLink(dbPath, null);
  return { ok: true };
}

/**
 * Roll the vault back to an older server revision: the revision becomes the local file and is
 * uploaded as the newest server revision, so other devices pick it up on their next sync.
 * The current local file is kept next to it as <name>.before-restore-<time>.kdbx.
 */
async function restoreRevision({ dbPath = kdbx.getDefaultKdbxPath(), vaultId, revision, client } = {}) {
  const resolved = path.resolve(dbPath);
  const link = getLink(resolved);
  const id = vaultId || (link || {}).vaultId;
  if (!id) throw new SyncError('Choose a server vault.');
  if (revision == null) throw new SyncError('Choose a revision to restore.');
  const c = client || createClient();
  const old = await c.download(id, revision);
  let backupPath = '';
  if (fs.existsSync(resolved)) {
    const stamp = new Date().toISOString().replace(/[:.]/g, '-');
    backupPath = resolved.replace(/\.kdbx$/i, '') + `.before-restore-${stamp}.kdbx`;
    fs.copyFileSync(resolved, backupPath);
    try { fs.chmodSync(backupPath, 0o600); } catch {}
  }
  for (let attempt = 1; attempt <= MAX_MERGE_ATTEMPTS; attempt++) {
    const current = await c.getVault(id);
    try {
      const res = await c.upload(id, old.content, current.revision);
      writeFileAtomic(resolved, old.content);
      setLink(resolved, makeLink(res.vault, sha256(old.content)));
      return { ok: true, action: 'restored', restoredRevision: old.revision, vault: res.vault, backupPath, dbPath: resolved };
    } catch (e) {
      if (e.status !== 409 || attempt === MAX_MERGE_ATTEMPTS) throw e;
    }
  }
  throw new SyncError('The server copy kept changing during restore. Try again.');
}

/** Save a server revision as a standalone .kdbx file (e.g. to open or keep as a backup). */
async function downloadTo({ vaultId, revision = null, destPath, overwrite = false, client } = {}) {
  if (!destPath) throw new SyncError('Choose where to save the .kdbx file.');
  const dest = path.resolve(destPath);
  if (fs.existsSync(dest) && !overwrite) throw new SyncError(`${dest} already exists.`);
  const dl = await (client || createClient()).download(vaultId, revision);
  writeFileAtomic(dest, dl.content);
  return { ok: true, dbPath: dest, revision: dl.revision };
}

async function testConnection(opts = {}) {
  const c = createClient(opts);
  const health = await c.health();
  if (!health || health.service !== 'robos-pass-sync') {
    throw new SyncError(`${c.serverUrl} is not a RobOS Pass Sync server.`);
  }
  const vaults = await c.listVaults();
  return { ok: true, serverUrl: c.serverUrl, vaultCount: vaults.length, vaults };
}

async function listRemoteVaults() {
  const vaults = await createClient().listVaults();
  const links = readSettings().links;
  const linkedBy = {};
  for (const [p, l] of Object.entries(links)) (linkedBy[l.vaultId] = linkedBy[l.vaultId] || []).push(p);
  return { ok: true, vaults: vaults.map((v) => ({ ...v, linkedPaths: linkedBy[v.id] || [] })) };
}

async function renameRemoteVault({ vaultId, name, description } = {}) {
  const vault = await createClient().updateVault(vaultId, { name, description });
  const st = readSettings();
  for (const l of Object.values(st.links)) if (l.vaultId === vaultId) l.vaultName = vault.name;
  writeSettings(st);
  return { ok: true, vault };
}

async function deleteRemoteVault({ vaultId } = {}) {
  await createClient().deleteVault(vaultId);
  const st = readSettings();
  for (const [p, l] of Object.entries(st.links)) if (l.vaultId === vaultId) delete st.links[p];
  writeSettings(st);
  return { ok: true, deleted: vaultId };
}

async function listRevisions({ vaultId } = {}) {
  return { ok: true, vaultId, revisions: await createClient().listRevisions(vaultId) };
}

// ── Google Drive mirror (configured on the RobOS Server) ──────────────────────

async function googleAccounts() {
  return { ok: true, accounts: await createClient().googleAccounts() };
}

async function getDriveMirror({ vaultId } = {}) {
  return { ok: true, vaultId, googleDrive: await createClient().getDrive(vaultId) };
}

async function setDriveMirror({ vaultId, accountId, folder = '', fileName = '', file = '' } = {}) {
  if (!vaultId) throw new SyncError('Choose a server vault.');
  if (!accountId) throw new SyncError('Choose the Google account signed in on the RobOS Server.');
  const res = await createClient().setDrive(vaultId, { accountId, folder, fileName, file });
  return { ok: true, result: res.result, vault: res.vault, googleDrive: res.vault.googleDrive };
}

async function syncDriveMirror({ vaultId } = {}) {
  const res = await createClient().syncDrive(vaultId);
  return { ok: true, result: res.result, vault: res.vault, googleDrive: res.vault.googleDrive };
}

async function disableDriveMirror({ vaultId } = {}) {
  const res = await createClient().disableDrive(vaultId);
  return { ok: true, vault: res.vault };
}

async function createVaultFromDrive({ accountId, file, name = '' } = {}) {
  if (!accountId) throw new SyncError('Choose the Google account signed in on the RobOS Server.');
  if (!file) throw new SyncError('Paste the Google Drive link of the .kdbx file.');
  return { ok: true, vault: await createClient().createFromDrive({ accountId, file, name }) };
}

async function discardIncoming({ vaultId, incomingId } = {}) {
  await createClient().discardIncoming(vaultId, incomingId);
  return { ok: true, discarded: incomingId };
}

module.exports = {
  DEFAULT_PORT,
  SyncError,
  getSettingsPath,
  getSettings,
  saveSettings,
  forgetServer,
  normalizeServerUrl,
  getLink,
  createClient,
  // Raw (throwing) API for scripts and tests
  raw: {
    getStatus, publish, sync, link, restoreRevision, downloadTo, testConnection, listRemoteVaults, renameRemoteVault, deleteRemoteVault, listRevisions,
    googleAccounts, getDriveMirror, setDriveMirror, syncDriveMirror, disableDriveMirror, createVaultFromDrive, discardIncoming,
  },
  // { ok, error } API for IPC handlers
  getStatus: wrap(getStatus),
  publish: wrap(publish),
  sync: wrap(sync),
  link: wrap(link),
  unlink,
  restoreRevision: wrap(restoreRevision),
  downloadTo: wrap(downloadTo),
  testConnection: wrap(testConnection),
  listRemoteVaults: wrap(listRemoteVaults),
  renameRemoteVault: wrap(renameRemoteVault),
  deleteRemoteVault: wrap(deleteRemoteVault),
  listRevisions: wrap(listRevisions),
  googleAccounts: wrap(googleAccounts),
  getDriveMirror: wrap(getDriveMirror),
  setDriveMirror: wrap(setDriveMirror),
  syncDriveMirror: wrap(syncDriveMirror),
  disableDriveMirror: wrap(disableDriveMirror),
  createVaultFromDrive: wrap(createVaultFromDrive),
  discardIncoming: wrap(discardIncoming),
};
