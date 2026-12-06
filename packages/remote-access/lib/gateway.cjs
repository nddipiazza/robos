'use strict';

const http = require('node:http');
const { PREFIX, SESSION, FLOW } = require('./google.cjs');

const HOP = ['connection', 'keep-alive', 'proxy-authorization', 'proxy-authenticate', 'te', 'trailer', 'transfer-encoding', 'upgrade'];
const SAFE = new Set(['GET', 'HEAD', 'OPTIONS']);

function reply(res, status, text) {
  res.writeHead(status, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(text);
}

function cleanHeaders(headers) {
  const clean = { ...headers };
  for (const name of [...HOP, ...String(headers.connection || '').toLowerCase().split(',').map(x => x.trim())]) delete clean[name];
  return clean;
}

function safeRequest(req, host, upgrade) {
  if (!req.url?.startsWith('/') || req.url.startsWith('//') || req.url.includes('\\')) return false;
  if (SAFE.has(req.method) && !upgrade) return true;
  return req.headers.origin === 'https://' + host;
}

function filteredRequestHeaders(req, app, upgrade, gatewayKey) {
  const headers = cleanHeaders(req.headers);
  for (const name of Object.keys(headers)) {
    if (/^(?:cf-|x-forwarded-|x-robos-|forwarded$|x-real-ip$)/i.test(name)) delete headers[name];
  }
  if (headers.cookie) {
    headers.cookie = headers.cookie.split(';').filter(cookie => !/^\s*cf_(?:authorization|appsession|session|access)/i.test(cookie) &&
      ![SESSION, FLOW].includes(cookie.trim().split('=')[0])).join(';');
  }
  headers.host = app.host;
  headers['x-forwarded-proto'] = 'https';
  headers['x-forwarded-host'] = app.host;
  if (app.adapter === 'shopping-lists') {
    delete headers.cookie;
    headers['x-robos-remote-access'] = gatewayKey;
  }
  if (upgrade) {
    headers.connection = 'Upgrade';
    headers.upgrade = 'websocket';
  }
  return headers;
}

function createGateway({ store, verify, googleSignIn, gatewayKey }) {
  const connections = new Set();

  async function authorize(req, upgrade) {
    const host = String(req.headers.host || '').toLowerCase();
    const relay = /^(?:127\.0\.0\.1|localhost)(?::19408)?$/.test(host) && req.headers['x-robos-public-host'];
    const current = store.read();
    const app = current.apps.find(row => row.enabled && (row.host === host || (row.auth === 'google' && row.host === relay)));
    if (!app) return { status: 404, text: 'This RobOS app is unavailable.' };
    if (!safeRequest(req, app.host, upgrade)) return { status: 403, text: 'Open this app from its original address.' };
    const google = app.auth === 'google';
    const pathname = new URL(req.url, 'https://' + app.host).pathname;
    if (google && !upgrade && pathname.startsWith(PREFIX + '/')) return { signIn: app };
    const identity = google ? googleSignIn.session(req, app) : await verify(req.headers['cf-access-jwt-assertion'], current.settings.team, app.audience);
    const latest = store.read();
    const invite = identity && latest.invites.find(row => row.appId === app.id && row.email === identity.email &&
      (!google || row.id === identity.inviteId));
    if ((!identity || !invite) && google && !upgrade && req.method === 'GET' && !pathname.startsWith('/api/')) return { signIn: app };
    if (!identity || !invite) return { status: 403, text: 'This email has no invitation to this RobOS app.' };
    if ((!google && latest.settings.team !== current.settings.team) || !latest.apps.some(row => row.id === app.id &&
      row.enabled && row.auth === app.auth && row.audience === app.audience && row.port === app.port && row.adapter === app.adapter)) return { status: 403, text: 'The app configuration changed. Reload and sign in again.' };
    if (app.adapter === 'shopping-lists' && upgrade) return { status: 400, text: 'This app does not use WebSockets.' };
    if (app.adapter === 'shopping-lists' && !gatewayKey) return { status: 503, text: 'Shopping Lists is waiting for its server connection.' };
    return { app, invite, identity, headers: filteredRequestHeaders(req, app, upgrade, gatewayKey) };
  }

  function watch(auth, close) {
    const max = Math.min(auth.identity.expires - Date.now(), 2 ** 31 - 1);
    const entry = { id: auth.invite.id, appId: auth.app.id, close };
    const timer = setTimeout(close, Math.max(0, max));
    timer.unref();
    connections.add(entry);
    return () => { clearTimeout(timer); connections.delete(entry); };
  }

  const server = http.createServer(async (req, res) => {
    try {
      const auth = await authorize(req, false);
      if (auth.signIn) return await googleSignIn.handle(req, res, auth.signIn);
      if (auth.status) return reply(res, auth.status, auth.text);
      if (req.destroyed || res.destroyed) return;
      const upstream = http.request({ hostname: '127.0.0.1', port: auth.app.port, method: req.method, path: req.url, headers: auth.headers });
      const release = watch(auth, () => { upstream.destroy(); res.destroy(); });
      res.on('close', () => { release(); upstream.destroy(); });
      upstream.on('response', response => {
        response.on('error', () => res.destroy());
        const headers = cleanHeaders(response.headers);
        if (String(headers['content-type'] || '').startsWith('text/event-stream')) upstream.setTimeout(0);
        headers['cache-control'] = 'private, no-store';
        res.writeHead(response.statusCode, headers);
        response.pipe(res);
      });
      upstream.on('error', () => {
        if (res.headersSent) res.destroy();
        else reply(res, 502, 'The RobOS app could not be reached.');
      });
      upstream.setTimeout(120_000, () => upstream.destroy());
      req.pipe(upstream);
    } catch {
      if (!res.headersSent) reply(res, 503, 'Remote Access is temporarily unavailable.');
      else res.destroy();
    }
  });

  server.on('upgrade', async (req, socket, head) => {
    socket.pause();
    socket.on('error', () => socket.destroy());
    const fail = (status) => socket.end('HTTP/1.1 ' + status + ' ' + http.STATUS_CODES[status] + '\r\nConnection: close\r\nContent-Length: 0\r\n\r\n');
    try {
      if (req.headers.upgrade?.toLowerCase() !== 'websocket') return fail(400);
      const auth = await authorize(req, true);
      if (auth.status) return fail(auth.status);
      if (socket.destroyed) return;
      const upstream = http.request({ hostname: '127.0.0.1', port: auth.app.port, method: 'GET', path: req.url, headers: auth.headers });
      let peer;
      const release = watch(auth, () => socket.destroy());
      socket.on('close', () => { release(); upstream.destroy(); peer?.destroy(); });
      upstream.once('upgrade', (response, upgraded, rest) => {
        peer = upgraded;
        peer.setTimeout(0);
        peer.on('error', () => socket.destroy());
        peer.on('close', () => socket.destroy());
        if (socket.destroyed) return peer.destroy();
        const fields = response.rawHeaders.reduce((lines, value, index, input) =>
          index % 2 ? lines : lines.concat(value + ': ' + input[index + 1] + '\r\n'), []);
        socket.write('HTTP/1.1 101 Switching Protocols\r\n' + fields.join('') + '\r\n');
        if (rest.length) socket.write(rest);
        if (head.length) peer.write(head);
        socket.pipe(peer).pipe(socket);
        socket.resume();
      });
      upstream.on('response', response => { response.resume(); fail(502); });
      upstream.on('error', () => fail(502));
      upstream.setTimeout(10_000, () => upstream.destroy());
      upstream.end();
    } catch {
      fail(503);
    }
  });

  function disconnect({ inviteId, appId } = {}) {
    for (const entry of connections) {
      if ((!inviteId || entry.id === inviteId) && (!appId || entry.appId === appId)) entry.close();
    }
  }
  return { server, disconnect };
}

module.exports = { createGateway, reply };
