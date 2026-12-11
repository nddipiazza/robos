'use strict';

// RobOS Pass Sync Server CRUD tests. These need no keepassxc-cli: the server only checks the
// KeePass 2.x signature and stores bytes, so a signature-prefixed buffer stands in for a vault.

const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');

const { startServer } = require('../server/sync-server.cjs');

const MAGIC = Buffer.from([0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5]);
const fakeKdbx = (text) => Buffer.concat([MAGIC, Buffer.from(text)]);

describe('RobOS Pass Sync Server (.kdbx CRUD on a RobOS Server)', () => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-pass-sync-srv-'));
  let srv;
  let auth;

  const call = async (method, p, { body, headers = {}, token } = {}) => {
    const res = await fetch(`${srv.url}${p}`, {
      method,
      body,
      headers: { Authorization: `Bearer ${token === undefined ? srv.token : token}`, ...headers },
    });
    const type = res.headers.get('content-type') || '';
    const data = type.includes('application/json') ? await res.json() : Buffer.from(await res.arrayBuffer());
    return { status: res.status, headers: res.headers, data };
  };

  before(async () => {
    srv = await startServer({ port: 0, host: '127.0.0.1', dataDir, maxRevisions: 3, token: '' });
    auth = { Authorization: `Bearer ${srv.token}` };
  });

  after(async () => {
    await srv.close();
    fs.rmSync(dataDir, { recursive: true, force: true });
  });

  it('creates a 0600 server token on first start and reports health without auth', async () => {
    const tokenFile = path.join(dataDir, 'server-token');
    assert.equal(fs.readFileSync(tokenFile, 'utf8').trim(), srv.token);
    assert.equal(fs.statSync(tokenFile).mode & 0o777, 0o600);
    const res = await fetch(`${srv.url}/api/health`);
    assert.deepEqual(await res.json(), { ok: true, service: 'robos-pass-sync', version: 1 });
  });

  it('rejects requests without the right bearer token', async () => {
    const none = await call('GET', '/api/vaults', { token: '' });
    assert.equal(none.status, 401);
    const wrong = await call('GET', '/api/vaults', { token: 'not-the-token' });
    assert.equal(wrong.status, 401);
  });

  it('rejects uploads that are not .kdbx databases', async () => {
    const res = await call('POST', '/api/vaults?name=Junk', { body: Buffer.from('hello world') });
    assert.equal(res.status, 415);
    const empty = await call('POST', '/api/vaults?name=Empty', { body: Buffer.alloc(0) });
    assert.equal(empty.status, 400);
    const noName = await call('POST', '/api/vaults', { body: fakeKdbx('x') });
    assert.equal(noName.status, 400);
  });

  let vaultId;

  it('Create: POST stores revision 1 and Read returns the exact bytes', async () => {
    const res = await call('POST', '/api/vaults?name=Family%20Vault&description=shared', {
      body: fakeKdbx('rev-1'),
      headers: { 'X-RobOS-Device': encodeURIComponent('laptop@home') },
    });
    assert.equal(res.status, 201);
    assert.equal(res.data.vault.name, 'Family Vault');
    assert.equal(res.data.vault.revision, 1);
    assert.equal(res.data.vault.updatedBy, 'laptop@home');
    assert.equal(res.headers.get('etag'), '"1"');
    vaultId = res.data.vault.id;

    const list = await call('GET', '/api/vaults');
    assert.equal(list.status, 200);
    assert.equal(list.data.vaults.length, 1);
    assert.equal(list.data.vaults[0].id, vaultId);
    assert.equal(list.data.vaults[0].revisions, undefined, 'list omits revision history');

    const dl = await call('GET', `/api/vaults/${vaultId}/content`);
    assert.equal(dl.status, 200);
    assert.deepEqual(dl.data, fakeKdbx('rev-1'));
    assert.equal(dl.headers.get('x-robos-revision'), '1');
    assert.equal(dl.headers.get('etag'), '"1"');

    const stored = fs.readdirSync(path.join(dataDir, 'vaults', vaultId)).sort();
    assert.deepEqual(stored, ['meta.json', 'rev-1.kdbx']);
  });

  it('Update: PUT requires If-Match and rejects stale revisions with 409 + current record', async () => {
    const missing = await call('PUT', `/api/vaults/${vaultId}/content`, { body: fakeKdbx('rev-2') });
    assert.equal(missing.status, 428);

    const ok = await call('PUT', `/api/vaults/${vaultId}/content`, { body: fakeKdbx('rev-2'), headers: { 'If-Match': '"1"' } });
    assert.equal(ok.status, 200, JSON.stringify(ok.data));
    assert.equal(ok.data.vault.revision, 2);
    assert.equal(ok.data.unchanged, false);

    const stale = await call('PUT', `/api/vaults/${vaultId}/content`, { body: fakeKdbx('other'), headers: { 'If-Match': '"1"' } });
    assert.equal(stale.status, 409);
    assert.equal(stale.data.vault.revision, 2);

    const same = await call('PUT', `/api/vaults/${vaultId}/content`, { body: fakeKdbx('rev-2'), headers: { 'If-Match': '"2"' } });
    assert.equal(same.status, 200);
    assert.equal(same.data.unchanged, true, 'identical bytes do not create a revision');
    assert.equal(same.data.vault.revision, 2);
  });

  it('keeps a bounded revision history and serves older revisions', async () => {
    for (const [base, text] of [[2, 'rev-3'], [3, 'rev-4']]) {
      const r = await call('PUT', `/api/vaults/${vaultId}/content`, { body: fakeKdbx(text), headers: { 'If-Match': `"${base}"` } });
      assert.equal(r.status, 200);
    }
    const revs = await call('GET', `/api/vaults/${vaultId}/revisions`);
    assert.deepEqual(revs.data.revisions.map((r) => r.revision), [4, 3, 2], 'newest first, max 3 kept');

    const old = await call('GET', `/api/vaults/${vaultId}/revisions/2/content`);
    assert.equal(old.status, 200);
    assert.deepEqual(old.data, fakeKdbx('rev-2'));

    const pruned = await call('GET', `/api/vaults/${vaultId}/revisions/1/content`);
    assert.equal(pruned.status, 404);
    assert.equal(fs.existsSync(path.join(dataDir, 'vaults', vaultId, 'rev-1.kdbx')), false);
  });

  it('Update metadata: PATCH renames the vault', async () => {
    const res = await call('PATCH', `/api/vaults/${vaultId}`, {
      body: JSON.stringify({ name: 'Home Vault', description: 'Everyone at home' }),
      headers: { 'Content-Type': 'application/json' },
    });
    assert.equal(res.status, 200);
    assert.equal(res.data.vault.name, 'Home Vault');
    assert.equal(res.data.vault.revision, 4, 'renaming does not create a content revision');
    const get = await call('GET', `/api/vaults/${vaultId}`);
    assert.equal(get.data.vault.description, 'Everyone at home');
    assert.equal(get.data.vault.revisions.length, 3);
  });

  it('Delete: DELETE honours If-Match and removes the vault and its history', async () => {
    const stale = await call('DELETE', `/api/vaults/${vaultId}`, { headers: { 'If-Match': '"1"' } });
    assert.equal(stale.status, 409);
    const del = await call('DELETE', `/api/vaults/${vaultId}`, { headers: { 'If-Match': '"4"' } });
    assert.equal(del.status, 200);
    assert.equal(fs.existsSync(path.join(dataDir, 'vaults', vaultId)), false);
    const gone = await call('GET', `/api/vaults/${vaultId}`);
    assert.equal(gone.status, 404);
  });

  it('treats malformed vault ids as not found (no path traversal)', async () => {
    const res = await call('GET', '/api/vaults/..%2F..%2Fserver-token/content');
    assert.equal(res.status, 404);
    const res2 = await call('GET', '/api/vaults/../server-token');
    assert.equal(res2.status, 404);
  });

  it('rate-limits repeated bad tokens from one address', async () => {
    let last;
    for (let i = 0; i < 12; i++) last = await call('GET', '/api/vaults', { token: `bad-${i}` });
    assert.equal(last.status, 429);
    const blockedEvenWithToken = await fetch(`${srv.url}/api/vaults`, { headers: auth });
    assert.equal(blockedEvenWithToken.status, 429);
  });
});

describe('RobOS Pass Sync Server over HTTPS (self-signed cert pinned as CA)', () => {
  const { execFileSync } = require('child_process');
  let hasOpenssl = true;
  try { execFileSync('openssl', ['version'], { stdio: 'ignore' }); } catch { hasOpenssl = false; }

  it('serves TLS and the Pass Manager client trusts it through caFile', { skip: !hasOpenssl && 'openssl not installed' }, async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-pass-sync-tls-'));
    const prevConfig = process.env.ROBOS_CONFIG_DIR;
    process.env.ROBOS_CONFIG_DIR = path.join(dir, 'config');
    const cert = path.join(dir, 'cert.pem');
    const key = path.join(dir, 'key.pem');
    execFileSync('openssl', ['req', '-x509', '-newkey', 'ec', '-pkeyopt', 'ec_paramgen_curve:prime256v1', '-nodes',
      '-keyout', key, '-out', cert, '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=IP:127.0.0.1,DNS:localhost'], { stdio: 'ignore' });
    const srv = await startServer({ port: 0, host: '127.0.0.1', dataDir: path.join(dir, 'server'), tlsCert: cert, tlsKey: key });
    try {
      assert.match(srv.url, /^https:\/\//);
      const sync = require('../../robos-lib/kdbx-sync');
      const untrusted = await sync.testConnection({ serverUrl: srv.url, token: srv.token });
      assert.equal(untrusted.ok, false, 'an unknown self-signed cert is rejected');
      const trusted = await sync.testConnection({ serverUrl: srv.url, token: srv.token, caFile: cert });
      assert.equal(trusted.ok, true, trusted.error);
      assert.equal(trusted.vaultCount, 0);
    } finally {
      await srv.close();
      if (prevConfig === undefined) delete process.env.ROBOS_CONFIG_DIR; else process.env.ROBOS_CONFIG_DIR = prevConfig;
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });
});
