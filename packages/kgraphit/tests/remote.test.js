'use strict';
const { test, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http2 = require('node:http2');
const path = require('node:path');
const { dir, petstoreCopy, edit, readContract } = require('./helpers');
const { analyze } = require('../lib/build/targets');
const engine = require('../lib/build/engine');
const { slice } = require('../lib/build/slice');
const { render } = require('../lib/core/documents');
const { Remote, digestOf } = require('../lib/remote/client');
const { createWorker } = require('../lib/remote/server');
const { encode, decode, deframer, frame, RPC } = require('../lib/remote/messages');

const servers = [], clients = [];
async function worker(options = {}) {
  const ran = [], server = createWorker({ dir: dir('worker'), jobs: 3, name: 'test', log: e => ran.push(e.target), ...options });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  servers.push(server);
  return { url: `grpc://127.0.0.1:${server.address().port}`, ran };
}
async function connect(url, options) { const r = new Remote({ url, ...options }); clients.push(r); return r.connect(); }
after(() => { clients.forEach(c => c.close()); servers.forEach(s => s.close()); });

/** What `kgbuild test --remote` does. */
async function remoteTest(contract, remote, { cache = true } = {}) {
  const files = readContract(contract), { targets, model } = analyze(files), labels = [...targets.keys()];
  const made = await engine.buildRemotely(targets, labels, { contract: files, model, remote, fresh: !cache });
  process.env.KGRAPHIT_CACHE = dir('cache'); // as on another machine
  const specs = await engine.test(targets, labels.filter(l => l.startsWith('//specs:')), { out: dir('out'), remote, cache });
  return { made, specs, files };
}

test('messages have the bytes that protobuf gives them', () => {
  assert.equal(encode('Digest', { hash: 'ab', size: 300 }).toString('hex'), '0a02616210ac02');
  assert.equal(encode('ActionResult', { exitCode: -1 }).toString('hex'), '20ffffffffffffffffff01');
  assert.equal(decode('ActionResult', encode('ActionResult', { exitCode: -1 })).exitCode, -1);
  assert.deepEqual(decode('ExecutionCapabilities', Buffer.from('2a020102', 'hex')).functions, [1, 2], 'packed');
  assert.equal(decode('Digest', Buffer.from('fa0702686910051801', 'hex')).size, 5, 'unknown fields are skipped');
  assert.throws(() => decode('Digest', Buffer.from('0aff', 'hex')), /Malformed/);
  // The digest of an empty directory is well known: it is the empty string.
  assert.equal(digestOf(encode('Directory', {})).hash, 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
});

test('gRPC frames may arrive in any pieces', () => {
  const got = [], feed = deframer(m => got.push(m.toString())), all = Buffer.concat([frame(Buffer.from('one')), frame(Buffer.from('')), frame(Buffer.from('three'))]);
  for (const byte of all) feed(Buffer.from([byte]));
  assert.deepEqual(got, ['one', '', 'three']);
});

test('workers make every component, and the next machine makes none', async () => {
  const w = await worker(), contract = petstoreCopy(), first = await remoteTest(contract, await connect(w.url));
  assert.ok(first.made.length > 5 && first.made.every(r => !r.cached && r.worker.startsWith('test/')));
  assert.ok(first.specs.every(r => r.ok && !r.shared), JSON.stringify(first.specs));
  const ran = w.ran.length, second = await remoteTest(contract, await connect(w.url));
  assert.ok(second.made.every(r => r.cached) && second.specs.every(r => r.ok && r.shared));
  assert.equal(w.ran.length, ran, 'nothing ran again');
  const fresh = await remoteTest(contract, await connect(w.url), { cache: false });
  assert.ok(fresh.made.every(r => !r.cached) && fresh.specs.every(r => !r.shared), '--nocache runs everything');
});

test('a change reruns only what it can reach', async () => {
  const w = await worker(), contract = petstoreCopy(), remote = await connect(w.url);
  await remoteTest(contract, remote);
  w.ran.length = 0;
  edit(contract, 'behavior/orders.jsonld', '"orderBy": ["-placedAt"]', '"orderBy": ["placedAt"]');
  const { made } = await remoteTest(contract, remote);
  assert.ok(!w.ran.includes('//services:pets') && !w.ran.includes('//domain:Pet') && !w.ran.includes('//specs:catalog'), w.ran.join(' '));
  assert.ok(w.ran.includes('//services:orders') && made.some(r => r.cached));
});

test('a component is built from its own clauses only', () => {
  const files = readContract(petstoreCopy()), { targets, model } = analyze(files);
  const ids = label => slice(files, model, targets.get(label)).get('nodes.jsonld').clauses.map(c => c.id);
  assert.ok(ids('//domain:Pet').includes('petstore:PetLifecycle') && !ids('//domain:Pet').includes('petstore:Order'));
  assert.ok(!ids('//services:pets').some(i => /orders|screen/.test(i)));
  for (const t of targets.values()) {
    if (['toolchain', 'skill'].includes(t.kind)) continue;
    const part = slice(files, model, t), again = analyze(part, { partial: true });
    assert.deepEqual([...(again.targets.get(t.label)?.files || [])], [...t.files], t.label);
    assert.ok([...part.values()].every(d => render(d)));
  }
});

test('a promise that fails on a worker fails here, and is not remembered', async () => {
  const w = await worker(), contract = petstoreCopy(), remote = await connect(w.url);
  edit(contract, 'behavior/pets.jsonld', "\"pet.status == 'available'\"", '"true"');
  const { specs } = await remoteTest(contract, remote), bad = specs.filter(r => !r.ok);
  assert.deepEqual(bad.map(r => r.label), ['//specs:ordering']);
  assert.deepEqual(bad[0].scenarios.filter(s => !s.ok).map(s => s.id), ['spec:ordering/a-reserved-pet-stays-listed']);
  assert.ok((await remoteTest(contract, remote)).specs.filter(r => !r.ok).every(r => !r.shared));
});

test('a worker that makes something else is caught', async () => {
  const w = await worker(), remote = await connect(w.url), run = remote.run.bind(remote), files = readContract(petstoreCopy()), { targets, model } = analyze(files);
  remote.run = async a => { const r = await run(a); for (const [k, v] of r.files) r.files.set(k, Buffer.concat([v, Buffer.from('\n// extra')])); return r; };
  await assert.rejects(engine.buildRemotely(targets, ['//domain:Pet'], { contract: files, model, remote }), /made a different/);
});

test('a worker runs Node programs in a box and nothing else', async () => {
  const w = await worker(), remote = await connect(w.url), run = (code, extra) => remote.run({ args: ['node', 'a.mjs'], files: new Map([['a.mjs', code]]), mnemonic: 'T', target: 't', ...extra });
  const secret = path.join(dir('secret'), 'key'); fs.writeFileSync(secret, 'x');
  for (const code of [`import fs from 'node:fs'; fs.readFileSync(${JSON.stringify(secret)})`, `import fs from 'node:fs'; fs.writeFileSync('stray', 'x')`, `import c from 'node:child_process'; c.execFileSync(process.execPath)`]) {
    const r = await run(code);
    assert.notEqual(r.exitCode, 0); assert.match(r.stderr, /ERR_ACCESS_DENIED/);
  }
  process.env.KG_SECRET = 'x';
  assert.equal((await run('console.log(process.env.KG_SECRET)')).stdout.trim(), 'undefined');
  assert.equal((await run("import fs from 'node:fs'; fs.writeFileSync('out/x', 'made')", { outputs: ['out/x'] })).files.get('out/x').toString(), 'made');
  await assert.rejects(run('', { args: ['sh', '-c', 'id'] }), /only runs Node programs/);
  await assert.rejects(run('', { args: ['node', '-e', '1'] }), /only runs Node programs/);
  await assert.rejects(run('', { args: ['node', '../a.mjs'] }), /Bad path/);
  await assert.rejects(run('', { outputs: ['../x'] }), /Bad path/);
  await assert.rejects(remote.run({ args: ['node', 'a.mjs'], files: new Map([['..', '']]), mnemonic: 'T', target: 't' }), /Bad file name/);
  await assert.rejects(run('for (;;) {}', { timeout: 1 }), /longer than 1 s/);
});

test('the store takes only what matches its digest', async () => {
  const w = await worker(), remote = await connect(w.url);
  const { responses } = await remote.call('update', { blobs: [{ digest: digestOf('good'), data: Buffer.from('evil') }] });
  assert.equal(responses[0].status.code, 3);
  assert.equal((await remote.call('missing', { digests: [digestOf('good')] })).missing.length, 1);
  await assert.rejects(remote.call('missing', { digests: [{ hash: '../../x', size: 1 }] }), /INVALID_ARGUMENT/);
});

test('an input that was evicted is sent again', async () => {
  const at = dir('evict'), w = await worker({ dir: at }), remote = await connect(w.url), action = { args: ['node', 'a.mjs'], files: new Map([['a.mjs', 'console.log(1)']]), mnemonic: 'T', target: 't', fresh: true };
  await remote.run(action);
  fs.rmSync(path.join(at, 'cas'), { recursive: true });
  assert.equal((await remote.run(action)).stdout.trim(), '1');
});

test('a token keeps strangers out, and credentials need TLS', async () => {
  const w = await worker({ token: 'a-long-enough-token' });
  await assert.rejects(connect(w.url), /UNAUTHENTICATED/);
  await connect(w.url, { header: 'authorization: Bearer a-long-enough-token' });
  assert.throws(() => new Remote({ url: 'grpc://build.example.com', header: 'authorization: x' }), /only sent over grpcs/);
  assert.throws(() => new Remote({ url: 'http://x' }), /starts with grpc/);
});

test('a service without workers, or no service, says so', async () => {
  const server = http2.createServer(); servers.push(server);
  server.on('stream', s => { s.respond({ ':status': 200, 'content-type': 'application/grpc' }, { waitForTrailers: true }); s.on('wantTrailers', () => s.sendTrailers({ 'grpc-status': '0' })); s.end(frame(encode(RPC.capabilities[2], { cache: { functions: [1] } }))); });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  await assert.rejects(connect(`grpc://127.0.0.1:${server.address().port}`), /no workers/);
  await assert.rejects(connect('grpc://127.0.0.1:9'), /Cannot reach/);
});
