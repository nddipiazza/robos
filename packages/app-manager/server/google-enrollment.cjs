'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { createHash, randomBytes } = require('node:crypto');
const { readJSON, httpsOrigin } = require('../lib/profile-schema.cjs');
const installedVerifier = path.join(__dirname, 'jwt.cjs');
const { jwtVerifier } = require(fs.existsSync(installedVerifier)
  ? installedVerifier : '../../remote-access/lib/jwt.cjs');

const START = '/v1/google/start';
const CALLBACK = '/v1/google/callback';
const REDEEM = '/v1/google/redeem';
const COOKIE = '__Host-robos_setup';
const GOOGLE_AUTH = 'https://accounts.google.com/o/oauth2/v2/auth';
const GOOGLE_TOKEN = 'https://oauth2.googleapis.com/token';
const GOOGLE_KEYS = 'https://www.googleapis.com/oauth2/v3/certs';
const FLOW_TTL = 5 * 60_000;
const GRANT_TTL = 60_000;
const MAX_PENDING = 512;
const PROOF = /^[A-Za-z0-9_-]{43}$/;
const newProof = () => randomBytes(32).toString('base64url');
const challengeFor = value => createHash('sha256').update(value).digest('base64url');

function readGoogleConfig(dir) {
  const value = readJSON(path.join(dir, 'google.json'), null);
  if (!value) return null;
  if (typeof value.clientId !== 'string' || !/^[A-Za-z0-9-]+\.apps\.googleusercontent\.com$/.test(value.clientId) ||
      typeof value.clientSecret !== 'string' || !/^[\w-]{8,256}$/.test(value.clientSecret)) {
    throw new Error('Enter a Google web application client ID and secret in google.json');
  }
  return { origin: httpsOrigin(value.origin), clientId: value.clientId, clientSecret: value.clientSecret };
}

function trustedEmail(dir, email) {
  const list = readJSON(path.join(dir, 'trusted-emails.json'), []);
  return Array.isArray(list) && list.some(value => typeof value === 'string' && value.trim().toLowerCase() === email);
}

function reply(response, status, message) {
  response.writeHead(status, {
    'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store',
    'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'", 'Referrer-Policy': 'no-referrer',
  });
  response.end(message);
}

function redirect(response, location, state, maxAge) {
  response.writeHead(303, {
    Location: location, 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer',
    'Set-Cookie': COOKIE + '=' + state + '; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=' + maxAge,
  });
  response.end();
}

function prune(entries, now) {
  for (const [key, value] of entries) if (value.expires <= now) entries.delete(key);
}

function googleEnrollment({ config, isTrusted, fetchImpl = fetch, now = Date.now }) {
  const flows = new Map();
  const grants = new Map();
  const verify = jwtVerifier({ fetchKeys: fetchImpl, now });
  const redirectUri = config.origin + CALLBACK;

  function start(response, url) {
    const port = Number(url.searchParams.get('port'));
    const challenge = url.searchParams.get('challenge');
    if (!Number.isInteger(port) || port < 1024 || port > 65535 || !PROOF.test(challenge)) {
      return reply(response, 400, 'Open Google sign-in from RobOS App Manager.');
    }
    prune(flows, now());
    if (flows.size >= MAX_PENDING) return reply(response, 503, 'Setup is busy. Try again in a few minutes.');
    const state = newProof();
    const nonce = newProof();
    const verifier = newProof();
    flows.set(state, { port, challenge, nonce, verifier, expires: now() + FLOW_TTL });
    const target = new URL(GOOGLE_AUTH);
    target.search = new URLSearchParams({
      client_id: config.clientId, redirect_uri: redirectUri, response_type: 'code', scope: 'openid email',
      state, nonce, prompt: 'select_account', code_challenge_method: 'S256', code_challenge: challengeFor(verifier),
    });
    return redirect(response, target.href, state, FLOW_TTL / 1000);
  }

  async function callback(request, response, url) {
    const state = url.searchParams.get('state');
    const cookie = String(request.headers.cookie || '').split(';').map(part => part.trim())
      .find(part => part.startsWith(COOKIE + '='))?.slice(COOKIE.length + 1);
    const flow = state && state === cookie && flows.get(state);
    if (!flow || flow.expires <= now()) return reply(response, 401, 'Sign-in expired. Start again from RobOS App Manager.');
    flows.delete(state);

    const target = new URL('http://127.0.0.1:' + flow.port + '/robos-setup');
    target.searchParams.set('state', flow.challenge);
    function finish(key, value) {
      target.searchParams.set(key, value);
      return redirect(response, target.href, '', 0);
    }

    if (url.searchParams.has('error')) return finish('error', 'cancelled');
    const code = url.searchParams.get('code');
    if (!code || code.length > 4096) return finish('error', 'invalid');

    let identity;
    try {
      const result = await fetchImpl(GOOGLE_TOKEN, {
        method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
        body: new URLSearchParams({
          code, client_id: config.clientId, client_secret: config.clientSecret, redirect_uri: redirectUri,
          grant_type: 'authorization_code', code_verifier: flow.verifier,
        }),
      });
      if (result.ok) {
        const { id_token: token } = await result.json();
        identity = await verify(token, GOOGLE_KEYS, claims =>
          ['https://accounts.google.com', 'accounts.google.com'].includes(claims.iss) &&
          claims.aud === config.clientId && (!claims.azp || claims.azp === config.clientId) &&
          claims.nonce === flow.nonce && claims.email_verified === true && typeof claims.email === 'string' &&
          (/@gmail\.com$/i.test(claims.email) || (typeof claims.hd === 'string' && claims.hd.length > 0)));
      }
    } catch {
      return finish('error', 'unavailable');
    }
    if (!identity) return finish('error', 'invalid');
    const email = identity.email.trim().toLowerCase();
    if (!isTrusted(email)) return finish('error', 'denied');

    prune(grants, now());
    if (grants.size >= MAX_PENDING) return finish('error', 'unavailable');
    const grant = newProof();
    grants.set(grant, { email, challenge: flow.challenge, expires: now() + GRANT_TTL });
    return finish('grant', grant);
  }

  function redeem(grant, verifier) {
    if (typeof grant !== 'string' || typeof verifier !== 'string' || !PROOF.test(grant) || !PROOF.test(verifier)) return null;
    const entry = grants.get(grant);
    if (!entry || entry.expires <= now() || entry.challenge !== challengeFor(verifier)) return null;
    grants.delete(grant);
    return isTrusted(entry.email) ? entry.email : null;
  }

  return { start, callback, redeem };
}

module.exports = { readGoogleConfig, trustedEmail, googleEnrollment, START, CALLBACK, REDEEM };
