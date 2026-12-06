'use strict';

const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { accessVerifier } = require('./lib/cloudflare.cjs');
const { googleConfig, createGoogleSignIn } = require('./lib/google.cjs');
const { createDrive, addDocument, shareDocument, revokeDocument, importKnownDocuments, documentAccess } = require('./lib/drive.cjs');
const { discover } = require('./lib/discovery.cjs');
const { createGateway, reply } = require('./lib/gateway.cjs');
const { bad, openState, saveApp, invite } = require('./lib/state.cjs');

const ADMIN_PORT = 19407;
const GATEWAY_PORT = 19408;
const CONTENT = 'application/json; charset=utf-8';
const ASSETS = { '/': ['index.html', 'text/html'], '/app.js': ['app.js', 'text/javascript'], '/style.css': ['style.css', 'text/css'] };

function robosLib(name) {
  const directories = [process.env.ROBOS_SHARED_LIB, path.join(__dirname, '..', 'robos-lib'), '/usr/local/share/robos/robos-lib'].filter(Boolean);
  const file = directories.map(dir => path.join(dir, name + '.js')).find(candidate => fs.existsSync(candidate));
  if (!file) throw new Error('The RobOS shared library is missing. Install Remote Access from a RobOS checkout.');
  return require(file);
}

async function body(req) {
  if (req.headers['content-type']?.split(';')[0].trim() !== 'application/json') throw bad('Use a JSON request.', 415);
  const chunks = [];
  let bytes = 0;
  for await (const chunk of req) {
    bytes += chunk.length;
    if (bytes > 16_384) throw bad('The request is too large.', 413);
    chunks.push(chunk);
  }
  try {
    const value = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error();
    return value;
  } catch {
    throw bad('Enter a valid JSON object.');
  }
}

function createService({
  configDir = process.env.ROBOS_CONFIG_DIR || path.join(os.homedir(), '.config', 'robos'),
  verify = accessVerifier(), googleFetch = fetch, drive = createDrive(robosLib),
  getPeople = () => robosLib('people-store').loadAllPeople({ configDir, includePhotoDataUrl: false }),
  gatewayKey,
} = {}) {
  const directory = path.join(configDir, 'remote-access');
  const store = openState(path.join(directory, 'state.json'));
  const google = googleConfig(path.join(directory, 'google-sign-in.json'));
  const googleSignIn = createGoogleSignIn({ config: google, fetchImpl: googleFetch, consumeInvite(app, email) {
    const current = store.read();
    if (!current.apps.some(row => row.id === app.id && row.auth === 'google' && row.enabled)) return null;
    return current.invites.find(row => row.appId === app.id && row.email === email);
  } });
  const gateway = createGateway({ store, verify, googleSignIn, gatewayKey });
  let queue = Promise.resolve();
  function serial(operation) {
    const result = queue.then(operation);
    queue = result.catch(() => {});
    return result;
  }

  async function change(pathname, data) {
    switch (pathname) {
      case '/api/settings': {
        const team = String(data.team || '').trim().toLowerCase();
        const driveAccountId = String(data.driveAccountId || '').trim();
        if (team && !/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.cloudflareaccess\.com$/.test(team)) throw bad('Enter the Cloudflare Access team domain.');
        if (driveAccountId && !drive.accounts().some(account => account.id === driveAccountId)) throw bad('Select a Google account signed in on the server.');
        const teamChanged = store.read().settings.team !== team;
        store.update(state => { state.settings = { team, driveAccountId }; });
        if (teamChanged) gateway.disconnect();
        return { ok: true };
      }
      case '/api/google-credentials':
        if (google.save(data)) {
          for (const app of store.read().apps.filter(app => app.auth === 'google')) gateway.disconnect({ appId: app.id });
        }
        return { ok: true };
      case '/api/apps': {
        if (data.auth !== 'google' && !store.read().settings.team) throw bad('Save the Cloudflare Access team domain first.');
        const saved = store.update(state => saveApp(state, data));
        gateway.disconnect({ appId: saved.id });
        return saved;
      }
      case '/api/invites': return store.update(state => invite(state, data));
      case '/api/revoke-invite':
        if (typeof data.id !== 'string' || !data.id) throw bad('Select an invitation.');
        store.update(state => { state.invites = state.invites.filter(row => row.id !== data.id); });
        gateway.disconnect({ inviteId: data.id });
        return { ok: true };
      case '/api/documents': return addDocument(store, drive, data);
      case '/api/import-documents': return importKnownDocuments(store, discover(configDir).docs);
      case '/api/drive-shares': return shareDocument(store, drive, data);
      case '/api/revoke-drive':
        await revokeDocument(store, drive, data.id);
        return { ok: true };
      default: throw bad('Unknown Remote Access operation.', 404);
    }
  }

  const admin = http.createServer(async (req, res) => {
    const host = req.headers.host || '';
    const address = admin.address();
    const local = '127.0.0.1:' + address?.port;
    if (host !== local || req.headers['cf-connecting-ip'] || req.headers['x-forwarded-for']) return reply(res, 403, 'Use the local Remote Access app or an SSH session.');
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Content-Security-Policy', "default-src 'self'; frame-ancestors 'none'; form-action 'self'; base-uri 'none'");
    const send = (status, value) => {
      res.writeHead(status, { 'Content-Type': CONTENT });
      res.end(JSON.stringify(value));
    };
    try {
      const pathname = req.url;
      if (req.method === 'GET' && pathname === '/health') return send(200, { ok: true, service: 'robos-remote-access' });
      if (req.method === 'GET' && pathname === '/api/state') {
        let accounts = [];
        let people = [];
        let accountError = '';
        try { accounts = drive.accounts(); } catch { accountError = 'The server Google accounts could not be loaded.'; }
        try {
          people = getPeople().filter(row => row.email).map(row => ({ name: row.displayName || row.email, email: row.email }));
        } catch {}
        return send(200, { ...store.read(), accounts, accountError, people, discoveredDocs: discover(configDir).docs,
          shoppingConnected: Boolean(gatewayKey), googleClientId: google.get()?.clientId || '' });
      }
      const accessPath = /^\/api\/document-access\/([\w-]+)$/.exec(pathname);
      if (req.method === 'GET' && accessPath) {
        return send(200, await documentAccess(store.read(), drive, accessPath[1]));
      }
      if (req.method === 'GET' && Object.hasOwn(ASSETS, pathname)) {
        const [file, type] = ASSETS[pathname];
        res.writeHead(200, { 'Content-Type': type + '; charset=utf-8' });
        return res.end(fs.readFileSync(path.join(__dirname, 'renderer', file)));
      }
      if (req.method === 'POST') {
        if (req.headers.origin !== 'http://' + local) throw bad('Use the Remote Access app to make changes.', 403);
        const data = await body(req);
        return send(200, await serial(() => change(pathname, data)));
      }
      return send(404, { error: 'Remote Access page not found.' });
    } catch (error) {
      const safe = error.status && error.status < 500;
      return send(safe ? error.status : 502, { error: safe ? error.message : 'The server could not complete this request. Check the connection and retry.' });
    }
  });
  return { admin, gateway: gateway.server };
}

function start() {
  const configDir = process.env.ROBOS_CONFIG_DIR || path.join(os.homedir(), '.config', 'robos');
  let gatewayKey = '';
  try { gatewayKey = fs.readFileSync(path.join(configDir, 'remote-access', 'shopping-gateway.key'), 'utf8').trim(); } catch {}
  const service = createService({ configDir, gatewayKey: /^[a-f0-9]{64}$/.test(gatewayKey) ? gatewayKey : '' });
  for (const [name, server, port] of [['admin', service.admin, ADMIN_PORT], ['gateway', service.gateway, GATEWAY_PORT]]) {
    server.on('error', error => { process.stderr.write(JSON.stringify({ level: 'error', service: 'remote-access', listener: name, code: error.code }) + '\n'); process.exit(1); });
    server.listen(port, '127.0.0.1', () => process.stdout.write(JSON.stringify({ level: 'info', service: 'remote-access', listener: name, port }) + '\n'));
  }
}

if (require.main === module) start();
module.exports = { createService, ADMIN_PORT, GATEWAY_PORT };
