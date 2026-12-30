'use strict';
// kgworker: a small REAPI v2 service (cache, action cache and workers) for one machine. It exists so that remote builds
// work out of the box, for a team machine or a laptop. For a pool that grows and shrinks, point kgbuild at a cluster.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http2 = require('node:http2');
const crypto = require('node:crypto');
const { spawn } = require('node:child_process');
const { encode, decode, RPC, SHA256, frame, deframer } = require('./messages');
const { digestOf } = require('./client');

const LIMIT = 4 << 20, NAME = /^[A-Za-z0-9_][A-Za-z0-9._-]*$/, HASH = /^[0-9a-f]{64}$/;
class Refused extends Error { constructor(code, m) { super(m); this.code = code; } }
const refuse = (code, m) => { throw new Refused(code, m); };
const now = () => { const ms = Date.now(); return { seconds: Math.floor(ms / 1000), nanos: (ms % 1000) * 1e6 }; };

function createWorker({ dir, jobs = Math.max(1, os.availableParallelism() - 1), name = os.hostname(), token = '', log = () => {} }) {
  const at = (kind, hash) => { if (!HASH.test(hash || '')) refuse(3, 'Bad digest'); return path.join(dir, kind, hash.slice(0, 2), hash); };
  const has = d => d.size === 0 || fs.existsSync(at('cas', d.hash));
  const load = d => { if (!d) refuse(3, 'Missing digest'); if (d.size === 0) return Buffer.alloc(0); try { return fs.readFileSync(at('cas', d.hash)); } catch (e) { if (e.code !== 'ENOENT') throw e; return refuse(9, `Missing input ${d.hash.slice(0, 12)}`); } };
  const write = (file, data) => { if (fs.existsSync(file)) return; fs.mkdirSync(path.dirname(file), { recursive: true }); const t = `${file}.${crypto.randomUUID()}`; fs.writeFileSync(t, data); try { fs.renameSync(t, file); } catch (e) { fs.rmSync(t, { force: true }); if (!fs.existsSync(file)) throw e; } };
  const store = data => { const d = digestOf(data); if (d.size) write(at('cas', d.hash), data); return d; };
  const remembered = hash => { let r; try { r = decode('ActionResult', fs.readFileSync(at('ac', hash))); } catch (e) { if (e.code === 'ENOENT') return null; throw e; } return [...r.files.map(f => f.digest), r.stdoutDigest, r.stderrDigest].filter(Boolean).every(has) ? r : null; };

  // --- workers: a fixed number of slots, first come first served; the same action never runs twice at once
  const free = Array.from({ length: jobs }, (_, i) => `${name}/${i + 1}`), waiting = [], running = new Map();
  const slot = () => (free.length ? Promise.resolve(free.shift()) : new Promise(r => waiting.push(r)));
  const release = s => { const next = waiting.shift(); if (next) next(s); else { free.push(s); free.sort(); } };

  function place(digest, to, depth = 0) {
    if (depth > 40) refuse(3, 'The input tree is too deep');
    const d = decode('Directory', load(digest));
    if (d.symlinks.length) refuse(3, 'Links are not supported');
    fs.mkdirSync(to, { recursive: true });
    for (const n of [...d.files, ...d.directories]) if (!NAME.test(n.name)) refuse(3, `Bad file name ${JSON.stringify(n.name)}`);
    for (const f of d.files) fs.writeFileSync(path.join(to, f.name), load(f.digest));
    for (const x of d.directories) place(x.digest, path.join(to, x.name), depth + 1);
  }
  async function perform(hash, action, queued) {
    const command = decode('Command', load(action.command)), [program, ...args] = command.args;
    const outputs = command.outputPaths.length ? command.outputPaths : command.outputFiles;
    if (program !== 'node' || !args.length || args[0].startsWith('-')) refuse(3, 'This worker only runs Node programs from the inputs of an action');
    if (command.cwd || ![args[0], ...outputs].every(p => p.split('/').every(s => NAME.test(s)))) refuse(3, 'Bad path in the command');
    const worker = await slot(), root = fs.realpathSync.native(fs.mkdtempSync(path.join(os.tmpdir(), 'kgworker-')));
    try {
      place(action.root, root);
      const dirs = [...new Set(outputs.map(o => o.split('/')[0]))];
      if (dirs.some(d => fs.existsSync(path.join(root, d)))) refuse(3, 'An output may not be inside an input folder');
      for (const o of outputs) fs.mkdirSync(path.dirname(path.join(root, ...o.split('/'))), { recursive: true });
      const flags = ['--permission', `--allow-fs-read=${root}`, ...dirs.map(d => `--allow-fs-write=${path.join(root, d)}`)];
      const start = now(), limit = Math.min(action.timeout?.seconds || 60, 600);
      const child = spawn(process.execPath, [...flags, path.join(root, ...args[0].split('/')), ...args.slice(1)], { cwd: root, stdio: ['ignore', 'pipe', 'pipe'],
        env: { ...Object.fromEntries(command.env.filter(e => e.name !== 'PATH' && !/^NODE_/i.test(e.name)).map(e => [e.name, e.value])), ...(process.env.SystemRoot ? { SystemRoot: process.env.SystemRoot } : {}) } });
      const out = { stdout: [], stderr: [] }; let size = 0, killed = '';
      const stop = why => { killed ||= why; child.kill('SIGKILL'); };
      for (const k of ['stdout', 'stderr']) child[k].on('data', d => { size += d.length; if (size > 8 << 20) stop('It printed too much'); else out[k].push(d); });
      const timer = setTimeout(() => stop(`It ran longer than ${limit} s`), limit * 1000);
      const exitCode = await new Promise((r, x) => { child.on('error', x); child.on('close', c => r(c ?? 137)); }).finally(() => clearTimeout(timer));
      if (killed) refuse(killed.startsWith('It ran') ? 4 : 8, killed);
      const files = outputs.map(o => [o, path.join(root, ...o.split('/'))]).filter(([, f]) => fs.existsSync(f) && fs.lstatSync(f).isFile()).map(([o, f]) => ({ path: o, digest: store(fs.readFileSync(f)) }));
      const result = { files, exitCode, stdoutDigest: store(Buffer.concat(out.stdout)), stderrDigest: store(Buffer.concat(out.stderr)), metadata: { worker, queued, start, end: now() } };
      if (exitCode === 0 && !action.doNotCache) { const file = at('ac', hash); fs.rmSync(file, { force: true }); write(file, encode('ActionResult', result)); }
      return result;
    } finally { release(worker); fs.rmSync(root, { recursive: true, force: true, maxRetries: 5, retryDelay: 50 }); }
  }

  const HANDLE = {
    capabilities: () => ({ cache: { functions: [SHA256], maxBatch: LIMIT }, execution: { function: SHA256, enabled: true, functions: [SHA256] }, low: { major: 2, minor: 0 }, high: { major: 2, minor: 3 } }),
    missing: r => ({ missing: r.digests.filter(d => !has(d)) }),
    update: r => ({ responses: r.blobs.map(({ digest, data = Buffer.alloc(0) }) => {
      const real = digestOf(data);
      if (real.hash !== digest?.hash || real.size !== digest.size) return { digest, status: { code: 3, message: 'The data does not match its digest' } };
      store(data); return { digest, status: {} };
    }) }),
    read: r => { if (r.digests.reduce((n, d) => n + d.size, 0) > LIMIT) refuse(3, 'Too much for one batch'); return { responses: r.digests.map(d => (has(d) ? { digest: d, data: load(d), status: {} } : { digest: d, status: { code: 5, message: 'Not found' } })) }; },
    result: r => remembered(r.action?.hash) || refuse(5, 'Not in the action cache'),
  };
  async function execute(r, send, target) {
    const hash = r.action?.hash, queued = now(), operation = `operations/${crypto.randomUUID()}`;
    const finish = response => send({ name: operation, done: true, response: { type: 'type.googleapis.com/build.bazel.remote.execution.v2.ExecuteResponse', value: encode('ExecuteResponse', response) } });
    try {
      const action = decode('Action', load(r.action)), hit = !r.skipCache && remembered(hash);
      if (hit) return finish({ result: hit, cached: true });
      send({ name: operation, metadata: { type: 'type.googleapis.com/build.bazel.remote.execution.v2.ExecuteOperationMetadata', value: encode('OperationMetadata', { stage: 3, action: r.action }) } });
      if (!running.has(hash)) running.set(hash, perform(hash, action, queued).finally(() => running.delete(hash)));
      const result = await running.get(hash);
      log({ target, worker: result.metadata.worker, exitCode: result.exitCode });
      return finish({ result });
    } catch (e) { if (!(e instanceof Refused)) log({ target, error: e.message }); return finish({ status: { code: e.code instanceof Object || typeof e.code !== 'number' ? 13 : e.code, message: e instanceof Refused ? e.message : 'The worker failed' } }); }
  }

  const byPath = new Map(Object.entries(RPC).map(([k, [p, i, o]]) => [p, { k, i, o }]));
  const server = http2.createServer();
  const same = (a, b) => { const h = x => crypto.createHash('sha256').update(x).digest(); return crypto.timingSafeEqual(h(a), h(b)); };
  server.on('stream', (stream, headers) => {
    const end = (code, message = '') => { if (stream.closed || stream.destroyed) return; if (!stream.headersSent) stream.respond({ ':status': 200, 'content-type': 'application/grpc', 'grpc-status': code, 'grpc-message': encodeURIComponent(message) }, { endStream: true }); else { stream.trailers = { 'grpc-status': String(code), 'grpc-message': encodeURIComponent(message) }; stream.end(); } };
    stream.on('error', () => {});
    stream.on('wantTrailers', () => stream.sendTrailers(stream.trailers || { 'grpc-status': '0' }));
    if (token && !same(String(headers.authorization || ''), `Bearer ${token}`)) return end(16, 'Wrong or missing token');
    const rpc = byPath.get(headers[':path']);
    if (!rpc) return end(12, 'Not supported by kgworker');
    const send = m => { if (stream.closed || stream.destroyed) return; if (!stream.headersSent) stream.respond({ ':status': 200, 'content-type': 'application/grpc' }, { waitForTrailers: true }); stream.write(frame(encode(rpc.o, m))); };
    let target = '';
    try { target = decode('RequestMetadata', Buffer.from(String(headers['build.bazel.remote.execution.v2.requestmetadata-bin'] || ''), 'base64')).target; } catch { /* only used for the log */ }
    let handled = false;
    const feed = deframer(async m => {
      if (handled) return; handled = true;
      try { const r = decode(rpc.i, m); if (rpc.k === 'execute') await execute(r, send, target); else send(HANDLE[rpc.k](r)); end(0); } catch (e) { end(e instanceof Refused ? e.code : 13, e instanceof Refused ? e.message : 'The request could not be handled'); }
    }, LIMIT * 2);
    stream.on('data', c => { try { feed(c); } catch { end(3, 'Malformed request'); } });
    return undefined;
  });
  return server;
}
module.exports = { createWorker };
