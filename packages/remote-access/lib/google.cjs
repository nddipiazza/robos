'use strict';

const { createHash, createHmac, randomBytes, timingSafeEqual } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { jwtVerifier } = require('./jwt.cjs');
const { bad } = require('./state.cjs');

const PREFIX = '/.robos/access';
const CALLBACK = PREFIX + '/callback';
const SESSION = '__Host-robos_access';
const FLOW = '__Host-robos_google';
const AUTH = 'https://accounts.google.com/o/oauth2/v2/auth';
const TOKEN = 'https://oauth2.googleapis.com/token';
const KEYS = 'https://www.googleapis.com/oauth2/v3/certs';
const FLOW_TTL = 600;
const SESSION_TTL = 7 * 24 * 60 * 60;
const random = () => randomBytes(32).toString('base64url');

function googleConfig(file) {
  let current;
  try {
    current = JSON.parse(fs.readFileSync(file, 'utf8'));
    if (!/^[A-Za-z0-9-]+\.apps\.googleusercontent\.com$/.test(current.clientId) ||
        !/^[\w-]{8,256}$/.test(current.clientSecret) || !/^[\w-]{43}$/.test(current.key)) {
      throw new Error('Invalid Remote Access Google credentials.');
    }
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
  return {
    get: () => current,
    save(input) {
      const clientId = String(input.clientId || '').trim();
      const clientSecret = String(input.clientSecret || '').trim() || (current?.clientId === clientId ? current.clientSecret : '');
      if (!/^[A-Za-z0-9-]+\.apps\.googleusercontent\.com$/.test(clientId) || !/^[\w-]{8,256}$/.test(clientSecret)) {
        throw bad('Enter the Google web application client ID and secret.');
      }
      if (current?.clientId === clientId && current?.clientSecret === clientSecret) return false;
      const next = { clientId, clientSecret, key: random() };
      fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
      const temporary = file + '.' + random() + '.tmp';
      try {
        fs.writeFileSync(temporary, JSON.stringify(next) + '\n', { mode: 0o600, flush: true, flag: 'wx' });
        fs.renameSync(temporary, file);
      } finally {
        fs.rmSync(temporary, { force: true });
      }
      current = next;
      return true;
    },
  };
}

function signed(key, purpose, claims) {
  const data = Buffer.from(JSON.stringify(claims)).toString('base64url');
  const mac = createHmac('sha256', key).update(purpose + '.' + data).digest('base64url');
  return data + '.' + mac;
}

function readCookie(value, key, purpose, host, now) {
  if (!key || typeof value !== 'string' || value.length > 4096) return null;
  const match = /^([\w-]+)\.([\w-]{43})$/.exec(value);
  if (!match) return null;
  const mac = createHmac('sha256', key).update(purpose + '.' + match[1]).digest('base64url');
  if (!timingSafeEqual(Buffer.from(mac), Buffer.from(match[2]))) return null;
  try {
    const data = JSON.parse(Buffer.from(match[1], 'base64url'));
    return data.host === host && Number.isSafeInteger(data.exp) && data.exp > now() ? data : null;
  } catch {
    return null;
  }
}

function getCookie(req, name) {
  return String(req.headers.cookie || '').split(';').map(cookie => cookie.trim())
    .find(cookie => cookie.startsWith(name + '='))?.slice(name.length + 1);
}

function cookie(name, value, age) {
  return name + '=' + value + '; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=' + age;
}

function redirect(res, location, cookies) {
  res.writeHead(303, { Location: location, 'Set-Cookie': cookies, 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' });
  res.end();
}

function page(res, status, message, canSignIn = true) {
  res.writeHead(status, {
    'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer',
    'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; form-action 'none'; base-uri 'none'",
  });
  res.end('<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<title>Sign in · RobOS Remote Access</title><style>body{background:#101820;color:#e6edf3;font:1rem system-ui;margin:0}main{max-width:28rem;margin:14vh auto;padding:1.5rem}a{display:inline-block;padding:.7rem 1rem;background:#83e7d9;color:#152524;border-radius:.4rem;font-weight:650}</style>' +
    '<main><h1>RobOS Remote Access</h1><p>' + message + '</p>' +
    (canSignIn ? '<a href="' + PREFIX + '/start">Sign in with Google</a>' : '') + '</main></html>');
}

function createGoogleSignIn({ config, fetchImpl = fetch, now = Date.now, consumeInvite }) {
  const verify = jwtVerifier({ fetchKeys: fetchImpl, now });
  const activeFlows = new Map();

  function session(req, app) {
    const data = readCookie(getCookie(req, SESSION), config.get()?.key, SESSION, app.host, now);
    return data?.appId === app.id ? { email: data.email, inviteId: data.inviteId, expires: data.exp } : null;
  }

  async function handle(req, res, app) {
    const configAtStart = config.get();
    if (!configAtStart) return page(res, 503, 'Google sign-in is waiting for server setup.', false);
    const url = new URL(req.url, 'https://' + app.host);
    if (req.method !== 'GET') return page(res, 405, 'Open the app in your browser.');
    const redirectUri = 'https://' + app.host + CALLBACK;
    const clearFlow = cookie(FLOW, '', 0);
    if (url.pathname === PREFIX + '/start') {
      for (const [id, expires] of activeFlows) if (expires <= now()) activeFlows.delete(id);
      if (activeFlows.size >= 1024) return page(res, 503, 'Sign-in is busy. Try again in a few minutes.');
      const flow = { host: app.host, appId: app.id, state: random(), nonce: random(), verifier: random(), exp: now() + FLOW_TTL * 1000 };
      activeFlows.set(flow.state, flow.exp);
      const target = new URL(AUTH);
      target.search = new URLSearchParams({
        client_id: configAtStart.clientId, redirect_uri: redirectUri, response_type: 'code', scope: 'openid email',
        state: flow.state, nonce: flow.nonce, prompt: 'select_account', code_challenge_method: 'S256',
        code_challenge: createHash('sha256').update(flow.verifier).digest('base64url'),
      });
      return redirect(res, target.href, [cookie(FLOW, signed(configAtStart.key, FLOW, flow), FLOW_TTL)]);
    }
    if (url.pathname !== CALLBACK) return page(res, 401, 'Sign in with the Google account that received your invitation.');
    const flow = readCookie(getCookie(req, FLOW), configAtStart.key, FLOW, app.host, now);
    const code = url.searchParams.get('code');
    res.setHeader('Set-Cookie', clearFlow);
    if (!flow || flow.appId !== app.id || flow.state !== url.searchParams.get('state') || !code || code.length > 4096 ||
        !activeFlows.delete(flow.state)) return page(res, 401, 'This sign-in request expired. Please start again.');
    try {
      const response = await fetchImpl(TOKEN, {
        method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
        body: new URLSearchParams({
          code, client_id: configAtStart.clientId, client_secret: configAtStart.clientSecret, redirect_uri: redirectUri,
          grant_type: 'authorization_code', code_verifier: flow.verifier,
        }),
      });
      if (!response.ok) return page(res, 401, 'Google could not complete sign-in. Please try again.');
      const { id_token: token } = await response.json();
      const identity = await verify(token, KEYS, claims =>
        ['https://accounts.google.com', 'accounts.google.com'].includes(claims.iss) &&
        claims.aud === configAtStart.clientId && (!claims.azp || claims.azp === configAtStart.clientId) &&
        claims.nonce === flow.nonce && claims.email_verified === true && typeof claims.email === 'string' &&
        (/@gmail\.com$/i.test(claims.email) || (typeof claims.hd === 'string' && claims.hd.length > 0)));
      if (!identity || config.get() !== configAtStart) return page(res, 401, 'Google could not verify this account. Please try again.');
      const email = identity.email.trim().toLowerCase();
      const invite = consumeInvite(app, email);
      if (!invite) return page(res, 403, 'This email has no invitation to this RobOS app.');
      const data = { host: app.host, appId: app.id, inviteId: invite.id, email, exp: now() + SESSION_TTL * 1000 };
      return redirect(res, '/', [clearFlow, cookie(SESSION, signed(configAtStart.key, SESSION, data), SESSION_TTL)]);
    } catch {
      return page(res, 503, 'Google sign-in is temporarily unavailable.');
    }
  }

  return { session, handle };
}

module.exports = { googleConfig, createGoogleSignIn, PREFIX, CALLBACK, SESSION, FLOW };
