// Entry point of a runnable bundle: node server.mjs [--port 8080] [--host 127.0.0.1] [--data file.json]
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import { openStore } from './runtime/store.mjs';
import { createHandler } from './runtime/http.mjs';
import { compose, routes, errors, seeds, title } from './app/compose.mjs';

const option = (name, fallback) => { const i = process.argv.indexOf(`--${name}`); return i < 0 ? fallback : process.argv[i + 1]; };
const port = Number(option('port', 8080)), host = option('host', '127.0.0.1'), data = option('data', null);
const here = import.meta.dirname, web = path.join(here, 'web');

const store = openStore(data ? {
  load: () => { try { return JSON.parse(fs.readFileSync(data, 'utf8')); } catch (e) { if (e.code === 'ENOENT') return null; throw e; } },
  save: tables => { fs.writeFileSync(`${data}.tmp`, JSON.stringify(tables)); fs.renameSync(`${data}.tmp`, data); },
} : {});
const app = compose({ store, clock: () => new Date().toISOString(), id: () => randomUUID() });
if (store.empty) app.seed(seeds);
const handle = createHandler({ call: app.call, routes, errors });

const TYPES = { '.html': 'text/html; charset=utf-8', '.mjs': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp' };
const HEADERS = {
  'Content-Security-Policy': "default-src 'self'; style-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'",
  'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer', 'Cache-Control': 'no-cache',
};
// The bundle is fixed at build time, so the set of files that can be served is too.
const files = new Map();
if (fs.existsSync(web)) for (const f of fs.readdirSync(web, { recursive: true })) {
  if (fs.statSync(path.join(web, f)).isFile()) files.set(`/${String(f).split(path.sep).join('/')}`, path.join(web, f));
}
for (const f of ['kernel.mjs', 'http.mjs']) files.set(`/runtime/${f}`, path.join(here, 'runtime', f));

const send = (res, status, type, body) => { res.writeHead(status, { ...HEADERS, 'Content-Type': type }); res.end(body); };
const json = (res, status, value) => (status === 204 ? (res.writeHead(204, HEADERS), res.end()) : send(res, status, TYPES['.json'], JSON.stringify(value)));

async function readBody(req) {
  const chunks = []; let size = 0;
  for await (const c of req) { if ((size += c.length) > 1 << 20) return { status: 413, error: 'too-large' }; chunks.push(c); }
  if (!size) return { value: undefined };
  // Requiring JSON keeps plain cross-site forms from reaching the API.
  if (!/^application\/json\b/.test(req.headers['content-type'] || '')) return { status: 415, error: 'send-json' };
  try { return { value: JSON.parse(Buffer.concat(chunks)) }; } catch { return { status: 400, error: 'bad-json' }; }
}

const server = http.createServer(async (req, res) => {
  try {
    const { pathname } = new URL(req.url, 'http://local');
    if (pathname === '/openapi.json') return send(res, 200, TYPES['.json'], fs.readFileSync(path.join(here, 'app/openapi.json')));
    if (pathname.startsWith('/api/')) {
      const { origin } = req.headers;
      const foreign = origin && (!URL.canParse(origin) || new URL(origin).host !== req.headers.host);
      if (foreign && req.method !== 'GET') return json(res, 403, { error: 'cross-site' });
      const body = await readBody(req);
      if (body.error) return json(res, body.status, { error: body.error });
      const out = await handle({ method: req.method, url: req.url, body: body.value });
      return json(res, out.status, out.json);
    }
    if (req.method !== 'GET' && req.method !== 'HEAD') return json(res, 405, { error: 'method-not-allowed' });
    const file = files.get(pathname) || (path.extname(pathname) ? null : files.get('/index.html'));
    if (!file) return json(res, 404, { error: 'not-found' });
    return send(res, 200, TYPES[path.extname(file)] || 'application/octet-stream', fs.readFileSync(file));
  } catch (e) {
    console.error(e);
    if (!res.headersSent) json(res, 500, { error: 'internal' }); else res.end();
  }
});
server.on('error', e => { console.error(e.code === 'EADDRINUSE' ? `Port ${port} is in use. Pick another: --port ${port + 1}` : e.message); process.exit(1); });
server.listen(port, host, () => console.log(`${title} is running at http://${host.includes(':') ? `[${host}]` : host}:${server.address().port}`));
for (const s of ['SIGINT', 'SIGTERM']) process.on(s, () => process.exit(0));
