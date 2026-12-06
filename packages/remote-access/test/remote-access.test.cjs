'use strict';

const assert = require('node:assert/strict');
const { createHash, generateKeyPairSync, sign } = require('node:crypto');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { Readable } = require('node:stream');
const { createService } = require('../server.cjs');
const { accessVerifier } = require('../lib/cloudflare.cjs');
const { createStore } = require('../../shopping-lists/lib/store');
const dictatePath = require.resolve('../../shopping-lists/lib/dictate-agent');
require.cache[dictatePath] = { loaded: true, exports: { processDictationAudio: () => { throw new Error('Unexpected dictation'); } } };
const { createMobileServer } = require('../../shopping-lists/lib/mobile-server');

const team = 'household.cloudflareaccess.com';
const audience = 'a'.repeat(64);
const otherAudience = 'b'.repeat(64);
const shoppingHost = 'shopping.example.com';
const mediaHost = 'media.example.com';
const guest = 'guest@example.com';
const gatewayKey = 'c'.repeat(64);
const keys = generateKeyPairSync('rsa', { modulusLength: 2048 });
const b64 = value => Buffer.from(JSON.stringify(value)).toString('base64url');

function jwt(claims = {}, privateKey = keys.privateKey) {
  const payload = {
    iss: 'https://' + team, aud: [audience], type: 'app', email: guest, sub: 'stable-id',
    exp: Math.floor(Date.now() / 1000) + 300, ...claims,
  };
  const bytes = b64({ alg: 'RS256', kid: 'test-key' }) + '.' + b64(payload);
  return bytes + '.' + sign('sha256', Buffer.from(bytes), privateKey).toString('base64url');
}

function verify() {
  return accessVerifier({
    fetchKeys: async url => {
      assert.equal(url, 'https://' + team + '/cdn-cgi/access/certs');
      return Response.json({ keys: [{ ...keys.publicKey.export({ format: 'jwk' }), kid: 'test-key' }] });
    },
  });
}

function listen(t, server) {
  t.after(() => { server.closeAllConnections(); server.close(); });
  return new Promise(resolve => server.listen(0, '127.0.0.1', () => resolve(server.address().port)));
}

function admin(port, route, data, origin = 'http://127.0.0.1:' + port) {
  return fetch('http://127.0.0.1:' + port + '/api/' + route, data === undefined ? {} : {
    method: 'POST', headers: { 'Content-Type': 'application/json', Origin: origin }, body: JSON.stringify(data),
  });
}

async function save(port, route, input) {
  const response = await admin(port, route, input);
  const result = await response.json();
  assert.equal(response.status, 200, JSON.stringify(result));
  return result;
}

function remote(port, hostname, route, token, options = {}) {
  return new Promise((resolve, reject) => {
    const headers = { host: hostname, ...(token ? { 'cf-access-jwt-assertion': token } : {}), ...options.headers };
    const request = http.request({ hostname: '127.0.0.1', port, path: route, method: options.method, headers }, response => {
      const headers = new Headers();
      for (let i = 0; i < response.rawHeaders.length; i += 2) headers.append(response.rawHeaders[i], response.rawHeaders[i + 1]);
      resolve(new Response(Readable.toWeb(response), { status: response.statusCode, headers }));
    });
    request.on('error', reject);
    request.end(options.body);
  });
}

function config(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-remote-access-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  return dir;
}

test('a bookmark still opens after service restart and revocation ends active streams', async t => {
  const dir = config(t);
  const upstream = http.createServer((req, res) => {
    assert.equal(req.headers['cf-access-jwt-assertion'], undefined);
    assert.equal(req.headers['x-robos-remote-access'], undefined);
    if (req.url === '/events') {
      res.writeHead(200, { 'content-type': 'text/event-stream' });
      res.write('data: shopping-list\n\n');
    } else res.end('shopping-list');
  });
  const port = await listen(t, upstream);
  const opts = { configDir: dir, verify: verify() };
  const first = createService(opts);
  const a = await listen(t, first.admin);
  const g = await listen(t, first.gateway);
  assert.equal((await admin(a, 'settings', { team }, 'https://unrelated.example.com')).status, 403);
  assert.equal((await remote(g, shoppingHost, '/api/state', jwt())).status, 404);
  await save(a, 'settings', { team });
  const app = await save(a, 'apps', { name: 'Shopping', host: shoppingHost, port, audience });
  await save(a, 'apps', { name: 'Media', host: mediaHost, port, audience: otherAudience });
  const invite = await save(a, 'invites', { appId: app.id, email: guest.toUpperCase() });
  assert.equal((await save(a, 'invites', { appId: app.id, email: guest })).id, invite.id);
  assert.equal((await remote(g, shoppingHost, '/', undefined)).status, 403);
  assert.equal((await remote(g, shoppingHost, '/', jwt({ email: 'another@example.com' }))).status, 403);
  assert.equal((await remote(g, shoppingHost, '/', jwt({ aud: [otherAudience] }))).status, 403);
  assert.equal((await remote(g, mediaHost, '/', jwt({ aud: [otherAudience] }))).status, 403);
  assert.equal((await remote(g, shoppingHost, '/', jwt({ exp: 1 }))).status, 403);
  assert.equal((await remote(g, shoppingHost, '/', jwt({ iss: 'https://other.cloudflareaccess.com' }))).status, 403);
  assert.equal((await remote(g, shoppingHost, '/', jwt(), { method: 'POST', headers: { origin: 'https://' + mediaHost } })).status, 403);
  first.admin.closeAllConnections();
  first.gateway.closeAllConnections();
  await Promise.all([new Promise(resolve => first.admin.close(resolve)), new Promise(resolve => first.gateway.close(resolve))]);

  const restarted = createService(opts);
  const adminPort = await listen(t, restarted.admin);
  const gatewayPort = await listen(t, restarted.gateway);
  const bookmarked = await remote(gatewayPort, shoppingHost, '/', jwt(), { headers: { 'x-robos-remote-access': 'untrusted' } });
  assert.equal(await bookmarked.text(), 'shopping-list');
  const stream = await remote(gatewayPort, shoppingHost, '/events', jwt());
  const reader = stream.body.getReader();
  assert.match(Buffer.from((await reader.read()).value).toString(), /shopping-list/);
  await save(adminPort, 'revoke-invite', { id: invite.id });
  await assert.rejects(reader.read());
  assert.equal((await remote(gatewayPort, shoppingHost, '/', jwt())).status, 403);
});

test('Shopping Lists guest view edits lists while withholding owner settings and pairing routes', async t => {
  const dir = config(t);
  const shopping = createStore({ configDir: dir, homeDir: dir });
  const mobile = createMobileServer({ store: shopping, autoSyncDrive: false, remoteGatewayKey: gatewayKey });
  t.after(() => mobile.close());
  const mobilePort = (await mobile.listen(0, '127.0.0.1')).port;
  const service = createService({ configDir: dir, gatewayKey, verify: verify() });
  const a = await listen(t, service.admin);
  const g = await listen(t, service.gateway);
  await save(a, 'settings', { team });
  const app = await save(a, 'apps', { name: 'Shopping', host: shoppingHost, port: mobilePort, audience, adapter: 'shopping-lists' });
  await save(a, 'invites', { appId: app.id, email: guest });
  const baseline = await (await fetch('http://127.0.0.1:' + mobilePort + '/api/state')).json();
  assert.ok(baseline.sync.mobileAuthToken);
  const result = await remote(g, shoppingHost, '/api/state', jwt());
  assert.equal(result.status, 200);
  const sharedState = await result.json();
  assert.equal(sharedState.remoteAccess, true);
  assert.equal(sharedState.sync, undefined);
  assert.equal(sharedState.lists.length, baseline.lists.length);
  assert.equal((await remote(g, shoppingHost, '/qr', jwt())).status, 403);
  assert.equal((await remote(g, shoppingHost, '/api/sync', jwt(), { method: 'POST', headers: { origin: 'https://' + shoppingHost } })).status, 403);
  const added = await remote(g, shoppingHost, '/api/item/add', jwt(), {
    method: 'POST', headers: { origin: 'https://' + shoppingHost, 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: 'Fresh ginger', listId: 'grocery' }),
  });
  assert.equal(added.status, 200);
  const mutation = await added.json();
  assert.equal(mutation.item.name, 'Fresh ginger');
  assert.equal(mutation.state.sync, undefined);
  assert.ok(shopping.getSnapshot().lists[0].items.some(item => item.name === 'Fresh ginger'));

  const stream = await remote(g, shoppingHost, '/api/events', jwt());
  const reader = stream.body.getReader();
  try {
    const chunk = Buffer.from((await reader.read()).value).toString();
    assert.match(chunk, /"remoteAccess":true/);
    assert.doesNotMatch(chunk, /mobileAuthToken|appsScriptWebAppUrl/);
  } finally { await reader.cancel(); }
});

test('optional Drive shares preserve preexisting access and retry a pending grant', async t => {
  const dir = config(t);
  const files = new Map();
  let failed = false;
  const drive = {
    accounts: () => [{ id: 'google-test' }],
    forAccount: () => ({
      file: async id => ({ id, name: 'Test document', mimeType: 'application/vnd.google-apps.document', capabilities: { canShare: true } }),
      inspectDoc: async id => id === 'legacy-doc123' ? { body: { link: { url: 'https://short.trycloudflare.com/?auth=sample' } } } : {},
      find: async (file, email) => files.get(file + email),
      add: async (file, email) => {
        const permission = { id: 'managed-' + email };
        files.set(file + email, permission);
        if (!failed) { failed = true; throw new Error('Temporary failure after Google created the grant'); }
        return permission;
      },
      remove: async (file, permission) => {
        for (const [key, row] of files) if (key.startsWith(file) && row.id === permission) files.delete(key);
      },
    }),
  };
  const service = createService({ configDir: dir, drive });
  const a = await listen(t, service.admin);
  assert.equal((await admin(a, 'documents', { file: 'new-document-123' })).status, 400);
  await save(a, 'settings', { driveAccountId: 'google-test' });
  const legacy = await save(a, 'documents', { file: 'legacy-doc123' });
  assert.equal((await admin(a, 'drive-shares', { docId: legacy.id, email: guest })).status, 400);
  const doc = await save(a, 'documents', { file: 'new-document-123' });
  assert.equal((await admin(a, 'drive-shares', { docId: doc.id, email: guest })).status, 502);
  assert.equal((await save(a, 'state')).shares[0].status, 'pending');
  const managed = await save(a, 'drive-shares', { docId: doc.id, email: guest });
  assert.equal(managed.managed, true);
  files.set(doc.fileId + 'editor@example.com', { id: 'preexisting' });
  const existing = await save(a, 'drive-shares', { docId: doc.id, email: 'editor@example.com' });
  assert.equal(existing.managed, false);
  await save(a, 'settings', { driveAccountId: '' });
  await save(a, 'revoke-drive', { id: existing.id });
  await save(a, 'revoke-drive', { id: managed.id });
  assert.equal(files.get(doc.fileId + 'editor@example.com').id, 'preexisting');
  assert.equal(files.has(doc.fileId + guest), false);
});

test('Drive HTML export inspects deflated entries with a bounded output', () => {
  const { deflateRawSync } = require('node:zlib');
  const { htmlEntries } = require('../lib/doc-export.cjs');
  const filename = Buffer.from('invite.html');
  const html = Buffer.from('<a href="https://shopping.example.com/">Shopping</a>');
  const compressed = deflateRawSync(html);
  const local = Buffer.alloc(30);
  local.writeUInt32LE(0x04034b50, 0);
  local.writeUInt16LE(filename.length, 26);
  const directory = Buffer.alloc(46);
  directory.writeUInt32LE(0x02014b50, 0);
  directory.writeUInt16LE(8, 10);
  directory.writeUInt32LE(compressed.length, 20);
  directory.writeUInt32LE(html.length, 24);
  directory.writeUInt16LE(filename.length, 28);
  const footer = Buffer.alloc(22);
  footer.writeUInt32LE(0x06054b50, 0);
  footer.writeUInt16LE(1, 10);
  footer.writeUInt32LE(local.length + filename.length + compressed.length, 16);
  const archive = Buffer.concat([local, filename, compressed, directory, filename, footer]);
  assert.deepEqual(htmlEntries(archive), [html.toString()]);
  assert.throws(() => htmlEntries(archive.subarray(0, -1)), /unreadable/);
});

test('RobOS Google sign-in binds the callback, validates identity and revokes persistent sessions', async t => {
  const dir = config(t);
  const clientId = 'test-client.apps.googleusercontent.com';
  const clientSecret = 'test-google-secret';
  let claims;
  let nonce;
  let challenge;
  let exchanges = 0;
  const googleFetch = async (url, options) => {
    if (url === 'https://www.googleapis.com/oauth2/v3/certs') {
      return Response.json({ keys: [{ ...keys.publicKey.export({ format: 'jwk' }), kid: 'test-key' }] });
    }
    assert.equal(url, 'https://oauth2.googleapis.com/token');
    exchanges++;
    assert.equal(options.body.get('client_id'), clientId);
    assert.equal(options.body.get('client_secret'), clientSecret);
    assert.equal(options.body.get('redirect_uri'), 'https://' + shoppingHost + '/.robos/access/callback');
    const hash = createHash('sha256').update(options.body.get('code_verifier')).digest('base64url');
    assert.equal(hash, challenge);
    const tokenClaims = {
      iss: 'https://accounts.google.com', aud: clientId, nonce, email: 'shopper@gmail.com', email_verified: true, ...claims,
    };
    return Response.json({ id_token: jwt(tokenClaims) });
  };
  const upstream = http.createServer((req, res) => {
    assert.doesNotMatch(String(req.headers.cookie || ''), /robos_access|robos_google/);
    res.end('grocery');
  });
  const port = await listen(t, upstream);
  const first = createService({ configDir: dir, googleFetch });
  const adminPort = await listen(t, first.admin);
  const gatewayPort = await listen(t, first.gateway);
  await save(adminPort, 'google-credentials', { clientId, clientSecret });
  const state = await save(adminPort, 'state');
  assert.equal(state.googleClientId, clientId);
  assert.doesNotMatch(JSON.stringify(state), /test-google-secret/);
  const app = await save(adminPort, 'apps', { name: 'Shopping', host: shoppingHost, port, auth: 'google' });
  await save(adminPort, 'apps', { name: 'Media', host: mediaHost, port, auth: 'google' });
  const invitation = await save(adminPort, 'invites', { appId: app.id, email: 'shopper@gmail.com' });
  const off = await remote(gatewayPort, shoppingHost, '/', jwt());
  assert.equal(off.status, 401);
  assert.match(await off.text(), /Sign in with Google/);
  assert.equal((await remote(gatewayPort, shoppingHost, '/api/state', jwt())).status, 403);
  assert.equal((await remote(gatewayPort, '127.0.0.1:19408', '/', undefined, { headers: { 'x-robos-public-host': shoppingHost } })).status, 401);

  async function start(overrides = {}) {
    claims = overrides;
    const response = await remote(gatewayPort, shoppingHost, '/.robos/access/start');
    assert.equal(response.status, 303);
    const params = new URL(response.headers.get('location')).searchParams;
    nonce = params.get('nonce');
    challenge = params.get('code_challenge');
    assert.equal(params.get('scope'), 'openid email');
    const flow = response.headers.getSetCookie()[0];
    assert.match(flow, /;\s*Secure;\s*HttpOnly;\s*SameSite=Lax/);
    const callback = '/.robos/access/callback?code=mock&state=' + params.get('state');
    const options = { headers: { cookie: flow.split(';')[0] } };
    return { callback, options };
  }

  const flow = await start();
  assert.equal((await remote(gatewayPort, shoppingHost, flow.callback, undefined)).status, 401);
  assert.equal((await remote(gatewayPort, mediaHost, flow.callback, undefined, flow.options)).status, 401);
  assert.equal(exchanges, 0);
  const success = await remote(gatewayPort, shoppingHost, flow.callback, undefined, flow.options);
  assert.equal(success.status, 303);
  const session = success.headers.getSetCookie().find(row => row.startsWith('__Host-robos_access=')).split(';')[0];
  const signedIn = { headers: { cookie: session } };
  assert.equal(await (await remote(gatewayPort, shoppingHost, '/', undefined, signedIn)).text(), 'grocery');
  assert.equal((await remote(gatewayPort, mediaHost, '/', undefined, signedIn)).status, 401);
  assert.equal((await remote(gatewayPort, shoppingHost, flow.callback, undefined, flow.options)).status, 401);

  for (const [changes, expected] of [[{ email: 'unknown@gmail.com' }, 403], [{ nonce: 'wrong' }, 401],
    [{ aud: 'wrong' }, 401], [{ email_verified: false }, 401], [{ email: 'shopper@example.com' }, 401]]) {
    const rejected = await start(changes);
    assert.equal((await remote(gatewayPort, shoppingHost, rejected.callback, undefined, rejected.options)).status, expected);
  }

  const restarted = createService({ configDir: dir, googleFetch });
  const reopened = await listen(t, restarted.gateway);
  const reopenedAdmin = await listen(t, restarted.admin);
  assert.equal(await (await remote(reopened, shoppingHost, '/', undefined, signedIn)).text(), 'grocery');
  await save(reopenedAdmin, 'revoke-invite', { id: invitation.id });
  await save(reopenedAdmin, 'invites', { appId: app.id, email: 'shopper@gmail.com' });
  assert.equal((await remote(reopened, shoppingHost, '/', undefined, signedIn)).status, 401);
});

test('access overview reads all active Drive permissions and preserves independent access', async t => {
  const { createDrive } = require('../lib/drive.cjs');
  const requests = [];
  const drive = createDrive(name => ({
    'cloud-accounts': { listAccounts: () => ({ accounts: [
      { provider: 'google', id: 'google-owner', hasAccessToken: true },
    ] }) },
    'config-sync-backends': { googleTokenProvider: () => ({ get: async () => 'fixture' }) },
    'google-drive-fetch': { driveFetchJson: async (raw, options) => {
      const url = new URL(raw, 'https://drive.test');
      requests.push(url);
      assert.equal(options.method, 'GET');
      if (!url.pathname.endsWith('/permissions')) {
        return { name: 'Existing list', mimeType: 'application/vnd.google-apps.document', capabilities: { canShare: true } };
      }
      if (!url.searchParams.has('pageToken')) return { nextPageToken: 'next-page', permissions: [
        { id: 'owner', type: 'user', role: 'owner', displayName: 'List owner', emailAddress: 'owner@example.com' },
        { id: 'expired', type: 'user', role: 'reader', expirationTime: '2001-01-01T00:00:00Z' },
        { id: 'deleted', type: 'user', role: 'reader', deleted: true },
      ] };
      assert.equal(url.searchParams.get('pageToken'), 'next-page');
      return { permissions: [
        { id: 'group', type: 'group', role: 'writer', emailAddress: 'group@example.com', permissionDetails: [{ inherited: true }] },
        { id: 'link', type: 'anyone', role: 'reader', allowFileDiscovery: false },
        { id: 'org', type: 'domain', role: 'commenter', domain: 'example.com' },
      ] };
    } },
  })[name]);
  const service = createService({ configDir: config(t), drive });
  const a = await listen(t, service.admin);
  await save(a, 'settings', { driveAccountId: 'google-owner' });
  const doc = await save(a, 'documents', { file: 'drive-document-1234' });
  const checked = await save(a, 'document-access/' + doc.id);
  assert.ok(Date.parse(checked.checkedAt) > 0);
  assert.deepEqual(checked.permissions.map(row => [row.type, row.role]), [
    ['user', 'owner'], ['group', 'writer'], ['anyone', 'reader'], ['domain', 'commenter'],
  ]);
  assert.equal(checked.permissions[1].inherited, true);
  assert.equal(checked.permissions[2].discoverable, false);
  assert.equal(checked.permissions[3].domain, 'example.com');
  assert.equal(requests.filter(url => url.pathname.endsWith('/permissions')).length, 2);
  assert.equal((await save(a, 'state')).shares.length, 0, 'Reading Drive leaves local grants unchanged');

  await save(a, 'settings', {});
  assert.equal((await admin(a, 'document-access/' + doc.id)).status, 409);
});
