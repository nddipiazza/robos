'use strict';

const assert = require('node:assert/strict');
const { createHash, generateKeyPairSync, randomBytes, sign } = require('node:crypto');
const { once } = require('node:events');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { createGoogleServer } = require('../server/setup-server.cjs');
const { ServerProfile } = require('../lib/server-profile.cjs');
const { validateProfile, writeJSON } = require('../lib/profile-schema.cjs');

const ORIGIN = 'https://setup.example.com';
const EMAIL = 'member@gmail.com';
const CLIENT_ID = 'test.apps.googleusercontent.com';
const CONFIG = { origin: ORIGIN, clientId: CLIENT_ID, clientSecret: 'fixture-secret' };
const PROFILE = {
  schema: 1, name: 'Household', revision: 1, apps: ['audio-player', 'movie-player', 'robos-preferences'],
  settings: { theme: 'dark' },
  services: [
    { type: 'media', name: 'Home library', url: 'http://192.168.1.25:19234' },
    { type: 'web', name: 'Shopping Lists', url: 'https://shopping.example.com/' },
    { type: 'config-share', name: 'Household setup', url: 'https://drive.google.com/drive/folders/fixture' },
  ],
};

async function fixture(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-google-setup-'));
  writeJSON(path.join(dir, 'profile.json'), PROFILE);
  writeJSON(path.join(dir, 'trusted-emails.json'), [EMAIL.toUpperCase()]);
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const jwk = { ...publicKey.export({ format: 'jwk' }), kid: 'test-signing-key' };
  const authorizations = new Map();
  let time = Date.now();
  const fetchImpl = async (url, options) => {
    if (url.endsWith('/certs')) return Response.json({ keys: [jwk] });
    assert.equal(url, 'https://oauth2.googleapis.com/token');
    const expected = authorizations.get(options.body.get('code'));
    assert.ok(expected);
    assert.equal(options.body.get('redirect_uri'), ORIGIN + '/v1/google/callback');
    const challenge = createHash('sha256').update(options.body.get('code_verifier')).digest('base64url');
    assert.equal(challenge, expected.challenge);
    const claims = { iss: 'https://accounts.google.com', aud: CLIENT_ID, sub: 'fixture-google-user',
      email: EMAIL, email_verified: true, nonce: expected.nonce, exp: Math.floor(time / 1000) + 120, ...expected.claims };
    const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
    const payload = encode({ alg: 'RS256', kid: jwk.kid }) + '.' + encode(claims);
    return Response.json({ id_token: payload + '.' + sign('sha256', Buffer.from(payload), privateKey).toString('base64url') });
  };

  const server = createGoogleServer(dir, dir, CONFIG, { fetchImpl, now: () => time }).listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(async () => {
    await new Promise(resolve => server.close(resolve));
    fs.rmSync(dir, { recursive: true, force: true });
  });

  function proxy(route, { token, body, cookie } = {}) {
    return new Promise((resolve, reject) => {
      const json = body && JSON.stringify(body);
      const request = http.request({
        host: '127.0.0.1', port: server.address().port, path: route, method: json ? 'POST' : 'GET',
        headers: {
          host: 'setup.example.com', ...(token && { Authorization: 'Bearer ' + token }), ...(cookie && { Cookie: cookie }),
          ...(json && { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(json) }),
        },
      }, async response => {
        const chunks = [];
        for await (const chunk of response) chunks.push(chunk);
        const text = Buffer.concat(chunks).toString();
        resolve({ status: response.statusCode, headers: response.headers, text });
      });
      request.on('error', reject);
      request.end(json);
    });
  }

  async function authorize(startUrl, claims, { omitCookie = false } = {}) {
    const url = new URL(startUrl);
    const start = await proxy(url.pathname + url.search);
    assert.equal(start.status, 303);
    const auth = new URL(start.headers.location);
    assert.equal(auth.origin, 'https://accounts.google.com');
    assert.equal(auth.searchParams.get('scope'), 'openid email');
    const code = randomBytes(8).toString('hex');
    authorizations.set(code, { claims, nonce: auth.searchParams.get('nonce'), challenge: auth.searchParams.get('code_challenge') });
    const callback = '/v1/google/callback?' + new URLSearchParams({ code, state: auth.searchParams.get('state') });
    const cookie = start.headers['set-cookie'][0].split(';')[0];
    return proxy(callback, { cookie: omitCookie ? undefined : cookie });
  }

  const client = new ServerProfile({
    dataDir: path.join(dir, 'client'), configDir: path.join(dir, 'preferences'), deviceName: 'Fresh laptop',
    storage: { isEncryptionAvailable: () => true, encryptString: value => Buffer.from(value.split('').reverse().join('')),
      decryptString: buffer => buffer.toString().split('').reverse().join('') },
    async request(destination, route, options) {
      assert.equal(destination.origin, ORIGIN);
      const result = await proxy(route, options);
      const body = JSON.parse(result.text);
      if (result.status !== 200) throw new Error(body.error);
      return body;
    },
  });

  return { dir, proxy, authorize, client, advance: ms => { time += ms; } };
}

test('a fresh client installs with a verified Google identity and shares media configuration with native apps', async t => {
  const { dir, client, authorize, proxy } = await fixture(t);
  assert.equal((await proxy('/v1/profile')).status, 401);
  assert.equal((await proxy('/v1/pair', { body: { name: 'Device' } })).status, 404);

  const connection = await client.pairGoogle(ORIGIN, async url => {
    const response = await authorize(url);
    assert.equal(response.status, 303);
    const complete = await fetch(response.headers.location);
    assert.equal(complete.status, 200);
    assert.match(await complete.text(), /Return to RobOS App Manager/);
  });

  assert.deepEqual(connection.profile, PROFILE);
  assert.equal(connection.email, EMAIL);
  assert.equal(Object.hasOwn(connection, 'credential'), false);
  assert.equal(fs.existsSync(client.mediaFile), false);

  writeJSON(client.settingsFile, { notification_sound: false });
  writeJSON(client.mediaFile, { version: 1, autoSyncPlayers: false, defaultServerId: 'manual',
    servers: [{ id: 'manual', name: 'Existing', url: 'https://existing.example.com', enabled: true }] });
  await client.verifyForApply(connection.profile);
  client.applySettings(connection.profile);
  client.applySettings(connection.profile);
  const media = JSON.parse(fs.readFileSync(client.mediaFile));
  assert.equal(media.defaultServerId, 'manual');
  assert.equal(media.autoSyncPlayers, false);
  assert.deepEqual(media.servers.map(row => row.url), ['https://existing.example.com', PROFILE.services[0].url]);
  assert.deepEqual(JSON.parse(fs.readFileSync(client.settingsFile)), { notification_sound: false, theme: 'dark' });

  const fresh = { ...PROFILE, name: 'Updated', revision: 2 };
  writeJSON(path.join(dir, 'profile.json'), fresh);
  await assert.rejects(client.verifyForApply(connection.profile), /review it/i);
  assert.deepEqual(client.state().profile, fresh);
  writeJSON(path.join(dir, 'trusted-emails.json'), []);
  await assert.rejects(client.refresh(), /revoked/);
  await assert.rejects(client.verifyForApply(fresh), /revoked/);
});

test('Google setup denies other identities and binds redemption to the originating installer', async t => {
  const { authorize, proxy, advance, dir } = await fixture(t);
  const verifier = randomBytes(32).toString('base64url');
  const challenge = createHash('sha256').update(verifier).digest('base64url');
  const start = ORIGIN + '/v1/google/start?' + new URLSearchParams({ port: '54321', challenge });
  const redeem = (grant, proof = verifier) => proxy('/v1/google/redeem', { body: { name: 'Computer', grant, verifier: proof } });
  assert.equal((await authorize(start, {}, { omitCookie: true })).status, 401);
  for (const [claims, error] of [
    [{ email: 'other@gmail.com' }, 'denied'], [{ email_verified: false }, 'invalid'],
    [{ nonce: 'invalid' }, 'invalid'], [{ aud: 'different.apps.googleusercontent.com' }, 'invalid'],
    [{ email: 'member@example.com' }, 'invalid'],
  ]) {
    const callback = new URL((await authorize(start, claims)).headers.location);
    assert.equal(callback.searchParams.get('error'), error);
    assert.equal(callback.searchParams.has('grant'), false);
  }

  const grantFrom = async () => new URL((await authorize(start)).headers.location).searchParams.get('grant');
  const grant = await grantFrom();
  assert.equal((await redeem(grant, randomBytes(32).toString('base64url'))).status, 401);
  const paired = await redeem(grant);
  assert.equal(paired.status, 200);
  assert.equal((await proxy('/v1/profile', { token: JSON.parse(paired.text).token })).status, 200);
  assert.equal((await redeem(grant)).status, 401);
  const expiring = await grantFrom();
  advance(61_000);
  assert.equal((await redeem(expiring)).status, 401);
  const revoked = await grantFrom();
  writeJSON(path.join(dir, 'trusted-emails.json'), []);
  assert.equal((await redeem(revoked)).status, 401);
});

test('cancelled sign-in leaves the client ready to start again and unsafe service configuration is rejected', async t => {
  const { client } = await fixture(t);
  await assert.rejects(client.pairGoogle(ORIGIN, async () => client.cancelSignIn()), /cancelled/);
  assert.equal(client.state(), null);
  assert.equal(client.pending, false);
  await assert.rejects(client.pairGoogle('http://setup.example.com', () => assert.fail('Browser should not open')), /HTTPS/);
  for (const service of [
    { type: 'web', name: 'Unsafe transport', url: 'http://app.example.com/' },
    { type: 'web', name: 'Credential URL', url: 'https://app.example.com/?auth=fixture' },
    { type: 'media', name: 'Public plain HTTP', url: 'http://media.example.com:19234' },
    { type: 'config-share', name: 'Other host', url: 'https://drive.example.com/drive/folders/fixture' },
  ]) assert.throws(() => validateProfile({ ...PROFILE, services: [service] }));
});
