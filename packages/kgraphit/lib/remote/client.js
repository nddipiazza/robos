'use strict';
// Runs actions on a Remote Execution service: anything that speaks REAPI v2 over gRPC, kgworker included.
const http2 = require('node:http2');
const crypto = require('node:crypto');
const { execFile } = require('node:child_process');
const { encode, decode, RPC, SHA256, frame, deframer } = require('./messages');

class RemoteError extends Error { constructor(m, code) { super(m); this.name = 'RemoteError'; this.code = code; } }
const digestOf = data => ({ hash: crypto.createHash('sha256').update(data).digest('hex'), size: data.length });
const MAX = 4 << 20, NAMES = { 3: 'INVALID_ARGUMENT', 4: 'DEADLINE_EXCEEDED', 5: 'NOT_FOUND', 7: 'PERMISSION_DENIED', 8: 'RESOURCE_EXHAUSTED', 9: 'FAILED_PRECONDITION', 12: 'UNIMPLEMENTED', 13: 'INTERNAL', 14: 'UNAVAILABLE', 16: 'UNAUTHENTICATED' };
const sleep = ms => new Promise(r => setTimeout(r, ms));
const local = host => /^(localhost|127(\.\d+){3}|\[::1\])$/.test(host);

/** Ask a Bazel-style credential helper for headers. They are never printed or stored. */
const helperHeaders = (helper, uri) => new Promise((resolve, reject) => {
  const child = execFile(helper, ['get'], { timeout: 15_000 }, (error, stdout) => {
    if (error) return reject(new RemoteError(`The credential helper failed: ${error.killed ? 'timed out' : `exit ${error.code}`}`));
    try { resolve(Object.fromEntries(Object.entries(JSON.parse(stdout).headers || {}).map(([k, v]) => [k.toLowerCase(), v]))); } catch { reject(new RemoteError('The credential helper did not print JSON')); }
  });
  child.stdin.on('error', () => {});
  child.stdin.end(JSON.stringify({ uri }));
});

class Remote {
  /** @param {{url:string, instance?:string, properties?:Record<string,string>, header?:string, helper?:string}} o */
  constructor(o) {
    let url;
    try { url = new URL(o.url); } catch { throw new RemoteError(`"${o.url}" is not an address. Use grpc://host:port or grpcs://host`); }
    if (!['grpc:', 'grpcs:'].includes(url.protocol)) throw new RemoteError('A remote starts with grpc:// or grpcs://');
    this.secure = url.protocol === 'grpcs:';
    if ((o.header || o.helper) && !this.secure && !local(url.hostname)) throw new RemoteError('Credentials are only sent over grpcs://');
    Object.assign(this, { address: `${this.secure ? 'https' : 'http'}://${url.host}`, instance: o.instance || '', helper: o.helper, headers: {}, known: new Set(), invocation: crypto.randomUUID() });
    this.properties = Object.entries(o.properties || {}).sort(([a], [b]) => (a < b ? -1 : 1)).map(([name, value]) => ({ name, value }));
    if (o.header) { const i = o.header.indexOf(':'); if (i < 1) throw new RemoteError('KGBUILD_REMOTE_HEADER must look like "name: value"'); this.headers[o.header.slice(0, i).trim().toLowerCase()] = o.header.slice(i + 1).trim(); }
  }
  session() {
    if (this.http && !this.http.closed && !this.http.destroyed) return this.http;
    this.http = http2.connect(this.address);
    this.http.setMaxListeners(0); // one per call in flight
    this.http.on('error', () => {}); // each call reports it
    return this.http;
  }
  close() { this.http?.close(); }

  /** One RPC. Returns the last message, which for Execute is the finished operation. */
  call(name, request, { timeout = 60_000, metadata = {}, until } = {}) {
    const [path, input, output] = RPC[name];
    return new Promise((resolve, reject) => {
      let last = null, status = null, detail = '', settled = false;
      const done = (error, value) => { if (settled) return; settled = true; clearTimeout(timer); error ? reject(error) : resolve(value); };
      const lost = e => done(new RemoteError(`Cannot reach ${this.address.replace('http', 'grpc')}: ${e?.code || e?.message || 'connection closed'}`, 14));
      const session = this.session();
      const stream = session.request({
        ':method': 'POST', ':path': path, 'content-type': 'application/grpc', te: 'trailers', 'user-agent': 'kgbuild', ...this.headers,
        'build.bazel.remote.execution.v2.requestmetadata-bin': encode('RequestMetadata', { tool: { name: 'kgbuild', version: '1' }, invocation: this.invocation, ...metadata }).toString('base64'),
      });
      const timer = setTimeout(() => { stream.close(http2.constants.NGHTTP2_CANCEL); done(new RemoteError(`${name} took longer than ${timeout / 1000} s`, 4)); }, timeout);
      session.once('error', lost); stream.once('close', () => session.off('error', lost));
      const read = headers => { if (headers['grpc-status'] !== undefined) { status = Number(headers['grpc-status']); try { detail = decodeURIComponent(headers['grpc-message'] || ''); } catch { detail = String(headers['grpc-message']); } } };
      let http = 200;
      stream.on('response', h => { http = h[':status']; read(h); });
      stream.on('trailers', read);
      const feed = deframer(m => { last = decode(output, m); if (until?.(last)) { done(null, last); stream.close(); } });
      stream.on('data', chunk => { try { feed(chunk); } catch (e) { stream.close(); done(new RemoteError(e.message, 13)); } });
      stream.on('error', lost);
      stream.on('close', () => {
        if (http !== 200) return done(new RemoteError(`The remote answered HTTP ${http}`, http === 401 ? 16 : http === 403 ? 7 : 14));
        if (status === null) return lost();
        if (status) return done(new RemoteError(`The remote refused ${name}: ${NAMES[status] || status}${detail ? `, ${detail}` : ''}`, status));
        if (!last) return done(new RemoteError(`The remote gave no answer to ${name}`, 13));
        done(null, last);
      });
      stream.end(frame(encode(input, { instance: this.instance, ...request })));
    });
  }
  /** Workers come and go; a lost connection or a busy pool is worth another try. */
  async retry(...args) {
    for (let i = 0; ; i++) try { return await this.call(...args); } catch (e) { if (![8, 14].includes(e.code) || i === 3) throw e; await sleep(200 * 2 ** i); }
  }
  async connect() {
    if (this.helper) Object.assign(this.headers, await helperHeaders(this.helper, this.address));
    const c = await this.retry('capabilities', {}, { timeout: 20_000 });
    if (!c.execution?.enabled) throw new RemoteError('That service has a cache but no workers (execution is not enabled)');
    if (!(c.execution.functions.includes(SHA256) || c.execution.function === SHA256)) throw new RemoteError('That service does not use SHA-256 digests');
    this.batch = Math.min(c.cache?.maxBatch || MAX, MAX) - (64 << 10);
    this.paths = !c.high || c.high.major > 2 || c.high.minor >= 1;
    return this;
  }

  async upload(blobs) {
    const all = [...blobs.values()].filter(b => !this.known.has(b.digest.hash));
    if (!all.length) return;
    const { missing } = await this.retry('missing', { digests: all.map(b => b.digest), digestFunction: SHA256 });
    let group = [], size = 0;
    const send = async () => {
      if (!group.length) return;
      const { responses } = await this.retry('update', { blobs: group, digestFunction: SHA256 });
      const bad = responses.find(r => r.status?.code);
      if (bad) throw new RemoteError(`The remote did not store a file: ${bad.status.message || NAMES[bad.status.code]}`, bad.status.code);
      group = []; size = 0;
    };
    for (const { hash } of missing) {
      const b = blobs.get(hash);
      if (!b) throw new RemoteError('The remote asked for a file kgbuild did not offer', 13);
      if (b.data.length > this.batch) throw new RemoteError(`A file of ${b.data.length} bytes is too large for this remote`);
      if (size + b.data.length > this.batch) await send();
      group.push(b); size += b.data.length + 100;
    }
    await send();
    all.forEach(b => this.known.add(b.digest.hash));
  }
  async download(digests) {
    const out = new Map(), want = [...new Map(digests.filter(d => d.size).map(d => [d.hash, d])).values()];
    out.set(digestOf('').hash, Buffer.alloc(0));
    while (want.length) {
      const group = []; let size = 0;
      while (want.length && (!group.length || size + want[0].size < this.batch)) { size += want[0].size; group.push(want.shift()); }
      const { responses } = await this.retry('read', { digests: group, digestFunction: SHA256 });
      for (const r of responses) {
        const data = r.data || Buffer.alloc(0);
        if (r.status?.code || digestOf(data).hash !== r.digest.hash) throw new RemoteError('The remote returned a file that does not match its digest', 13);
        out.set(r.digest.hash, data);
      }
    }
    for (const d of digests) if (!out.has(d.hash)) throw new RemoteError('The remote lost an output file', 5);
    return out;
  }

  /** @param {{args:string[], files:Map<string,string|Buffer>, outputs?:string[], timeout?:number, mnemonic:string, target:string, fresh?:boolean}} a */
  async run(a) {
    const blobs = new Map();
    const add = data => { const digest = digestOf(data); blobs.set(digest.hash, { digest, data }); return digest; };
    const tree = { files: new Map(), dirs: new Map() };
    for (const [file, content] of a.files) {
      const parts = file.split('/'), name = parts.pop();
      let at = tree;
      for (const p of parts) { if (!at.dirs.has(p)) at.dirs.set(p, { files: new Map(), dirs: new Map() }); at = at.dirs.get(p); }
      at.files.set(name, add(Buffer.from(content)));
    }
    const sorted = m => [...m].sort(([x], [y]) => (x < y ? -1 : 1));
    const seal = d => add(encode('Directory', { files: sorted(d.files).map(([name, digest]) => ({ name, digest })), directories: sorted(d.dirs).map(([name, x]) => ({ name, digest: seal(x) })) }));
    const root = seal(tree), platform = this.properties.length ? { properties: this.properties } : undefined, outputs = [...(a.outputs || [])].sort();
    const command = add(encode('Command', { args: a.args, env: [{ name: 'LANG', value: 'C' }, { name: 'PATH', value: '/usr/local/bin:/usr/bin:/bin' }, { name: 'TZ', value: 'UTC' }], platform, ...(this.paths ? { outputPaths: outputs } : { outputFiles: outputs }) }));
    const seconds = a.timeout || 60, action = add(encode('Action', { command, root, timeout: { seconds }, platform }));
    const metadata = { action: action.hash, mnemonic: a.mnemonic, target: a.target };

    let result = null, cached = false;
    if (!a.fresh) try { result = await this.retry('result', { action, digestFunction: SHA256 }, { metadata }); cached = true; } catch (e) { if (e.code !== 5) throw e; }
    for (let i = 0; !result; i++) {
      await this.upload(blobs);
      const op = await this.retry('execute', { action, skipCache: Boolean(a.fresh), digestFunction: SHA256 }, { metadata, timeout: (seconds + 600) * 1000, until: o => o.done });
      if (op.error?.code) throw new RemoteError(`The remote could not run ${a.target}: ${op.error.message || NAMES[op.error.code]}`, op.error.code);
      if (!op.response) throw new RemoteError(`The remote stopped before ${a.target} finished`, 14);
      const r = decode('ExecuteResponse', op.response.value), code = r.status?.code || 0;
      if (code === 9 && i === 0) { blobs.forEach((_, h) => this.known.delete(h)); continue; } // an input was evicted; send it again
      if (code || !r.result) throw new RemoteError(`The remote could not run ${a.target}: ${r.status?.message || NAMES[code] || 'no result'}`, code);
      ({ result } = r); cached = r.cached;
    }
    const need = [...result.files.filter(f => !f.contents?.length).map(f => f.digest), ...[result.stdoutDigest, result.stderrDigest].filter(d => d?.size)];
    const data = await this.download(need);
    const text = (raw, digest) => (raw?.length ? raw : digest?.size ? data.get(digest.hash) : Buffer.alloc(0)).toString('utf8');
    const time = t => (t ? t.seconds * 1000 + (t.nanos || 0) / 1e6 : 0), m = result.metadata || {};
    return {
      action: action.hash, cached, worker: m.worker || 'worker', ms: Math.max(0, Math.round(time(m.end) - time(m.start))), exitCode: result.exitCode,
      stdout: text(result.stdout, result.stdoutDigest), stderr: text(result.stderr, result.stderrDigest),
      files: new Map(result.files.map(f => { const c = f.contents?.length ? f.contents : data.get(f.digest.hash); if (digestOf(c).hash !== f.digest.hash) throw new RemoteError('The remote returned a file that does not match its digest', 13); return [f.path, c]; })),
    };
  }
}
module.exports = { Remote, RemoteError, digestOf };
