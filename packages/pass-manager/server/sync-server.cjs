#!/usr/bin/env node
'use strict';

// RobOS Pass Sync Server (:19237) — RobOS Server CRUD service for KeePassXC (.kdbx) vaults.
//
// Pass Manager on each desktop uploads its encrypted .kdbx file here and downloads other
// devices' updates. The server stores ciphertext only; merging happens on the desktop with
// keepassxc-cli, where the vault is unlocked.
//
//   GET    /api/health                              service liveness (no auth)
//   GET    /api/vaults                              list vaults
//   POST   /api/vaults?name=&description=           create (body: .kdbx bytes)
//   GET    /api/vaults/:id                          vault record + revision history
//   PATCH  /api/vaults/:id                          rename / describe (JSON body)
//   DELETE /api/vaults/:id                          delete vault and its history
//   GET    /api/vaults/:id/content                  download latest .kdbx
//   PUT    /api/vaults/:id/content                  upload new revision (If-Match: "<rev>")
//   GET    /api/vaults/:id/revisions                revision history
//   GET    /api/vaults/:id/revisions/:rev/content   download an older revision
//
// Google Drive mirror (Google account signed in on this server via RobOS Cloud Accounts):
//   GET    /api/google/accounts                     Google sign-ins usable for Drive
//   POST   /api/vaults/from-google-drive            create a vault from a .kdbx on Drive
//   GET    /api/vaults/:id/google-drive             mirror settings and state
//   PUT    /api/vaults/:id/google-drive             turn on / change ({ accountId, folder?, fileName?, file? })
//   POST   /api/vaults/:id/google-drive/sync        check Drive now
//   DELETE /api/vaults/:id/google-drive             stop mirroring (the Drive file is kept)
//   GET    /api/vaults/:id/incoming/:src/content    a Drive copy waiting for a desktop merge
//   DELETE /api/vaults/:id/incoming/:src            discard it
//   PUT .../content with `X-RobOS-Resolves: <src>`  upload a merge that includes it
//
// Every /api/vaults request needs `Authorization: Bearer <token>`. The token comes from
// ROBOS_PASS_SYNC_TOKEN or <dataDir>/server-token (created on first start, mode 0600).
// Set ROBOS_PASS_SYNC_TLS_CERT and ROBOS_PASS_SYNC_TLS_KEY to serve HTTPS.

const http = require('node:http');
const https = require('node:https');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { VaultStore, StoreError } = require('./vault-store.cjs');
const { createDriveMirror } = require('./drive-mirror.cjs');

const DEFAULT_PORT = 19237;
const SERVICE = 'robos-pass-sync';
const VERSION = 1;
const AUTH_WINDOW_MS = 60 * 1000;
const AUTH_MAX_FAILURES = 10;

function defaultDataDir() {
  const base = process.env.ROBOS_CONFIG_DIR || path.join(os.homedir(), '.config', 'robos');
  return path.join(base, 'pass-sync-server');
}

function loadOrCreateToken(dataDir) {
  const file = path.join(dataDir, 'server-token');
  try {
    const existing = fs.readFileSync(file, 'utf8').trim();
    if (existing.length >= 32) return existing;
  } catch {}
  fs.mkdirSync(dataDir, { recursive: true, mode: 0o700 });
  const token = crypto.randomBytes(32).toString('hex');
  fs.writeFileSync(file, token + '\n', { mode: 0o600 });
  return token;
}

function tokenMatches(given, expected) {
  const a = crypto.createHash('sha256').update(String(given || '')).digest();
  const b = crypto.createHash('sha256').update(String(expected || '')).digest();
  return crypto.timingSafeEqual(a, b) && Boolean(given);
}

function parseIfMatch(value) {
  if (!value) return null;
  const m = String(value).trim().match(/^(?:W\/)?"?(\d+)"?$/);
  return m ? Number(m[1]) : NaN;
}

function decodeHeader(value) {
  if (!value) return '';
  try { return decodeURIComponent(String(value)); } catch { return String(value); }
}

function createHandler({ store, token, maxBytes, mirror = null }) {
  const failures = new Map();

  function rateLimited(ip) {
    const f = failures.get(ip);
    if (!f) return false;
    if (Date.now() > f.resetAt) { failures.delete(ip); return false; }
    return f.count >= AUTH_MAX_FAILURES;
  }

  function recordFailure(ip) {
    const now = Date.now();
    const f = failures.get(ip);
    if (!f || now > f.resetAt) failures.set(ip, { count: 1, resetAt: now + AUTH_WINDOW_MS });
    else f.count += 1;
  }

  async function readBody(req, limit) {
    const chunks = [];
    let size = 0;
    for await (const chunk of req) {
      size += chunk.length;
      if (size > limit) throw new StoreError(413, 'Request body is too large.');
      chunks.push(chunk);
    }
    return Buffer.concat(chunks);
  }

  async function readJson(req) {
    const raw = await readBody(req, 64 * 1024);
    try { return JSON.parse(raw.toString('utf8') || '{}'); } catch { throw new StoreError(400, 'Send a JSON body.'); }
  }

  function needMirror() {
    if (!mirror) throw new StoreError(501, 'Google Drive mirroring is turned off on this server.');
    return mirror;
  }

  return async function handle(req, res) {
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    const sendJson = (status, body, headers = {}) => {
      res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', ...headers });
      res.end(JSON.stringify(body));
    };
    const sendKdbx = (status, buf, headers = {}) => {
      res.writeHead(status, { 'Content-Type': 'application/octet-stream', 'Content-Length': buf.length, ...headers });
      res.end(buf);
    };

    let url;
    try { url = new URL(req.url, 'http://localhost'); } catch { return sendJson(400, { ok: false, error: 'Bad request URL.' }); }
    const parts = url.pathname.split('/').filter(Boolean);
    const method = req.method;

    if (method === 'GET' && url.pathname === '/api/health') {
      return sendJson(200, { ok: true, service: SERVICE, version: VERSION });
    }
    if (parts[0] !== 'api' || !['vaults', 'google'].includes(parts[1])) {
      return sendJson(404, { ok: false, error: 'Not found.' });
    }

    const ip = req.socket.remoteAddress || 'unknown';
    if (rateLimited(ip)) {
      return sendJson(429, { ok: false, error: 'Too many failed sign-in attempts. Wait a minute and retry.' }, { 'Retry-After': '60' });
    }
    const auth = String(req.headers.authorization || '');
    const given = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
    if (!tokenMatches(given, token)) {
      recordFailure(ip);
      return sendJson(401, { ok: false, error: 'Missing or wrong RobOS Pass Sync token.' }, { 'WWW-Authenticate': 'Bearer realm="robos-pass-sync"' });
    }

    const device = decodeHeader(req.headers['x-robos-device']);
    const id = parts[2];
    const sub = parts[3];

    try {
      // /api/google/accounts
      if (parts[1] === 'google') {
        if (parts.length === 3 && parts[2] === 'accounts' && method === 'GET') {
          return sendJson(200, { ok: true, accounts: needMirror().listAccounts() });
        }
        return sendJson(404, { ok: false, error: 'Not found.' });
      }

      // /api/vaults/from-google-drive
      if (parts.length === 3 && id === 'from-google-drive') {
        if (method !== 'POST') return sendJson(405, { ok: false, error: 'Method not allowed.' }, { Allow: 'POST' });
        const body = await readJson(req);
        const vault = await needMirror().createVaultFromDrive({ accountId: body.accountId, file: body.file, name: body.name, device });
        return sendJson(201, { ok: true, vault }, { Location: `/api/vaults/${vault.id}`, ETag: `"${vault.revision}"` });
      }

      // /api/vaults/:id/google-drive[/sync]
      if (sub === 'google-drive') {
        const m = needMirror();
        if (parts.length === 4) {
          if (method === 'GET') {
            const meta = store.get(id);
            return sendJson(200, { ok: true, googleDrive: meta.drive ? VaultStore.driveView(meta.drive) : null });
          }
          if (method === 'PUT') {
            const body = await readJson(req);
            const { result, vault } = await m.configure(id, { accountId: body.accountId, folder: body.folder, fileName: body.fileName, file: body.file });
            return sendJson(200, { ok: true, result, vault });
          }
          if (method === 'DELETE') return sendJson(200, { ok: true, ...m.disable(id) });
          return sendJson(405, { ok: false, error: 'Method not allowed.' }, { Allow: 'GET, PUT, DELETE' });
        }
        if (parts.length === 5 && parts[4] === 'sync' && method === 'POST') {
          const result = await m.syncNow(id);
          return sendJson(200, { ok: true, result, vault: VaultStore.view(store.get(id), { withRevisions: true }) });
        }
        return sendJson(404, { ok: false, error: 'Not found.' });
      }

      // /api/vaults/:id/incoming/:src[/content]
      if (sub === 'incoming' && parts.length >= 5) {
        const src = parts[4];
        if (parts.length === 6 && parts[5] === 'content' && method === 'GET') {
          const { entry, content } = store.readIncoming(id, src);
          return sendKdbx(200, content, { 'X-RobOS-Incoming': entry.id, 'X-RobOS-Sha256': entry.sha256 });
        }
        if (parts.length === 5 && method === 'DELETE') {
          const dropped = store.dropIncoming(id, [src]);
          if (!dropped.length) throw new StoreError(404, 'That incoming copy was already merged or discarded.');
          if (mirror) mirror.schedule(id);
          return sendJson(200, { ok: true, discarded: src });
        }
        return sendJson(405, { ok: false, error: 'Method not allowed.' });
      }

      // /api/vaults
      if (parts.length === 2) {
        if (method === 'GET') return sendJson(200, { ok: true, vaults: store.list() });
        if (method === 'POST') {
          const content = await readBody(req, maxBytes);
          const meta = store.create({
            name: url.searchParams.get('name') || decodeHeader(req.headers['x-robos-vault-name']),
            description: url.searchParams.get('description') || '',
            content,
            device,
          });
          return sendJson(201, { ok: true, vault: VaultStore.view(meta, { withRevisions: true }) }, {
            Location: `/api/vaults/${meta.id}`,
            ETag: `"${meta.revision}"`,
          });
        }
        return sendJson(405, { ok: false, error: 'Method not allowed.' }, { Allow: 'GET, POST' });
      }

      // /api/vaults/:id
      if (parts.length === 3) {
        if (method === 'GET') {
          const meta = store.get(id);
          return sendJson(200, { ok: true, vault: VaultStore.view(meta, { withRevisions: true }) }, { ETag: `"${meta.revision}"` });
        }
        if (method === 'PATCH') {
          const raw = await readBody(req, 64 * 1024);
          let body;
          try { body = JSON.parse(raw.toString('utf8') || '{}'); } catch { throw new StoreError(400, 'Send a JSON body.'); }
          const meta = store.patch(id, { name: body.name, description: body.description });
          return sendJson(200, { ok: true, vault: VaultStore.view(meta, { withRevisions: true }) });
        }
        if (method === 'DELETE') {
          const ifMatch = parseIfMatch(req.headers['if-match']);
          if (ifMatch !== null) {
            const meta = store.get(id);
            if (ifMatch !== meta.revision) throw new StoreError(409, 'The vault changed on the server since you looked at it.', { vault: VaultStore.view(meta) });
          }
          store.remove(id);
          return sendJson(200, { ok: true, deleted: id });
        }
        return sendJson(405, { ok: false, error: 'Method not allowed.' }, { Allow: 'GET, PATCH, DELETE' });
      }

      // /api/vaults/:id/content
      if (parts.length === 4 && sub === 'content') {
        if (method === 'GET') {
          const { meta, revision, content } = store.read(id);
          return sendKdbx(200, content, {
            ETag: `"${revision}"`,
            'X-RobOS-Revision': String(revision),
            'X-RobOS-Sha256': meta.sha256,
            'Content-Disposition': `attachment; filename="${encodeURIComponent(meta.name)}.kdbx"`,
          });
        }
        if (method === 'PUT') {
          const base = parseIfMatch(req.headers['if-match'] || req.headers['x-robos-base-revision']);
          if (base === null) store.update(id, { baseRevision: null });
          if (Number.isNaN(base)) throw new StoreError(400, 'If-Match must be a revision number.');
          const content = await readBody(req, maxBytes);
          const resolves = String(req.headers['x-robos-resolves'] || '').split(',').map((x) => x.trim()).filter(Boolean);
          const { meta, unchanged, resolved } = store.update(id, { content, baseRevision: base, device, resolves });
          if (mirror && (!unchanged || resolved.length)) mirror.schedule(id);
          return sendJson(200, { ok: true, unchanged, resolved, vault: VaultStore.view(meta) }, { ETag: `"${meta.revision}"` });
        }
        return sendJson(405, { ok: false, error: 'Method not allowed.' }, { Allow: 'GET, PUT' });
      }

      // /api/vaults/:id/revisions[/:rev/content]
      if (sub === 'revisions') {
        if (method !== 'GET') return sendJson(405, { ok: false, error: 'Method not allowed.' }, { Allow: 'GET' });
        if (parts.length === 4) {
          const meta = store.get(id);
          return sendJson(200, { ok: true, revisions: VaultStore.view(meta, { withRevisions: true }).revisions });
        }
        if (parts.length === 6 && parts[5] === 'content' && /^\d+$/.test(parts[4])) {
          const { revision, content } = store.read(id, Number(parts[4]));
          const rec = store.get(id).revisions.find((r) => r.revision === revision);
          return sendKdbx(200, content, {
            ETag: `"${revision}"`,
            'X-RobOS-Revision': String(revision),
            'X-RobOS-Sha256': rec ? rec.sha256 : '',
          });
        }
      }

      return sendJson(404, { ok: false, error: 'Not found.' });
    } catch (e) {
      if (e instanceof StoreError) {
        const body = { ok: false, error: e.message };
        if (e.vault) body.vault = e.vault;
        return sendJson(e.status, body);
      }
      console.error('[pass-sync] request failed:', e && e.stack ? e.stack : e);
      return sendJson(500, { ok: false, error: 'Internal server error.' });
    }
  };
}

async function startServer({
  port = Number(process.env.ROBOS_PASS_SYNC_PORT || DEFAULT_PORT),
  host = process.env.ROBOS_PASS_SYNC_HOST || '127.0.0.1',
  dataDir = process.env.ROBOS_PASS_SYNC_DATA_DIR || defaultDataDir(),
  token = process.env.ROBOS_PASS_SYNC_TOKEN || '',
  maxRevisions = Number(process.env.ROBOS_PASS_SYNC_MAX_REVISIONS || 25),
  maxBytes = Number(process.env.ROBOS_PASS_SYNC_MAX_BYTES || 64 * 1024 * 1024),
  tlsCert = process.env.ROBOS_PASS_SYNC_TLS_CERT || '',
  tlsKey = process.env.ROBOS_PASS_SYNC_TLS_KEY || '',
  googleDrive = process.env.ROBOS_PASS_SYNC_GOOGLE_DRIVE !== '0',
  drivePollSeconds = Number(process.env.ROBOS_PASS_SYNC_DRIVE_POLL_SECONDS || 60),
  lib,
  log = (msg) => console.log(msg),
} = {}) {
  fs.mkdirSync(dataDir, { recursive: true, mode: 0o700 });
  const effectiveToken = token || loadOrCreateToken(dataDir);
  const store = new VaultStore({ dataDir, maxRevisions, maxBytes });
  const mirror = googleDrive ? createDriveMirror({ store, ...(lib ? { lib } : {}), log }) : null;
  const handler = createHandler({ store, token: effectiveToken, maxBytes, mirror });
  const useTls = Boolean(tlsCert && tlsKey);
  const server = useTls
    ? https.createServer({ cert: fs.readFileSync(tlsCert), key: fs.readFileSync(tlsKey) }, handler)
    : http.createServer(handler);
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(port, host, resolve);
  });
  if (mirror) mirror.start(drivePollSeconds * 1000);
  const addr = server.address();
  const shownHost = host === '0.0.0.0' || host === '::' ? '127.0.0.1' : host;
  return {
    server,
    store,
    mirror,
    token: effectiveToken,
    port: addr.port,
    url: `${useTls ? 'https' : 'http'}://${shownHost}:${addr.port}`,
    close: () => {
      if (mirror) mirror.stop();
      return new Promise((resolve) => server.close(() => resolve()));
    },
  };
}

if (require.main === module) {
  const dataDir = process.env.ROBOS_PASS_SYNC_DATA_DIR || defaultDataDir();
  if (process.argv.includes('--print-token')) {
    process.stdout.write(loadOrCreateToken(dataDir) + '\n');
    process.exit(0);
  }
  startServer({ dataDir }).then((s) => {
    console.log(`RobOS Pass Sync Server listening on ${s.url} (data: ${dataDir})`);
    console.log(`Pair Pass Manager with the token in ${path.join(dataDir, 'server-token')} (or run with --print-token).`);
  }).catch((e) => {
    console.error('RobOS Pass Sync Server failed to start:', e.message);
    process.exit(1);
  });
}

module.exports = { startServer, createHandler, DEFAULT_PORT, SERVICE };
