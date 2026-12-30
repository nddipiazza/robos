'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { dir, petstoreCopy, edit, readContract, PETSTORE } = require('./helpers');
const { analyze } = require('../lib/build/targets');
const engine = require('../lib/build/engine');

const specs = targets => [...targets.keys()].filter(l => l.startsWith('//specs:'));

test('specs pass, then come from the cache, and a broken rule fails exactly the promise it breaks', async () => {
  const contract = petstoreCopy(), out = dir('out'), { targets } = analyze(readContract(contract));
  const first = await engine.test(targets, specs(targets), { out });
  assert.deepEqual(first.map(r => [r.label, r.ok, r.cached]), [['//specs:catalog', true, false], ['//specs:ordering', true, false], ['//specs:storefront', true, false]], JSON.stringify(first));
  assert.ok((await engine.test(targets, specs(targets), { out })).every(r => r.cached));
  edit(contract, 'behavior/pets.jsonld', "\"pet.status == 'available'\"", '"true"');
  const broken = analyze(readContract(contract)).targets, results = await engine.test(broken, specs(broken), { out });
  assert.deepEqual(results.flatMap(r => r.scenarios.filter(s => !s.ok).map(s => s.id)), ['spec:ordering/a-reserved-pet-stays-listed']);
  assert.ok((await engine.test(broken, ['//specs:ordering'], { out })).every(r => !r.cached), 'failures are never cached');
});

test('a setup step that fails cannot be overlooked', async () => {
  const contract = petstoreCopy();
  edit(contract, 'specs/ordering.feature', '| petId    | biscuit         |', '| petId    | nobody          |');
  const { targets } = analyze(readContract(contract)), [r] = await engine.test(targets, ['//specs:ordering'], { out: dir('out') });
  assert.ok(r.scenarios.every(s => !s.ok));
});

test('the sandbox has no disk writes, no child processes and no reads outside', async () => {
  const box = dir('box'), secret = path.join(dir('outside'), 'secret.txt');
  fs.writeFileSync(secret, 'x');
  fs.writeFileSync(path.join(box, 'probe.mjs'), `import fs from 'node:fs'; import cp from 'node:child_process';
    const t = f => { try { f(); return 'allowed'; } catch (e) { return e.code; } };
    console.log(JSON.stringify([t(() => fs.writeFileSync('x', '')), t(() => fs.readFileSync(${JSON.stringify(secret)})), t(() => cp.execFileSync(process.execPath, ['-v'])), Object.keys(process.env).includes('KGRAPHIT_HOME')]));`);
  const [args, options] = engine.sandboxed(box, 'probe.mjs');
  const out = await new Promise(r => { let s = ''; spawn(process.execPath, args, options).stdout.on('data', d => { s += d; }).on('end', () => r(s)); });
  assert.deepEqual(JSON.parse(out), ['ERR_ACCESS_DENIED', 'ERR_ACCESS_DENIED', 'ERR_ACCESS_DENIED', false]);
});

/** Start the built app the way `kgbuild run` does. */
async function start(t, data) {
  const { targets } = analyze(readContract(PETSTORE)), out = dir('out');
  engine.build(targets, ['//app:petstore'], out);
  const extra = [...(Number(process.versions.node.split('.')[0]) >= 25 ? ['--allow-net'] : []), ...(data ? [data, `${data}.tmp`].flatMap(f => [`--allow-fs-read=${f}`, `--allow-fs-write=${f}`]) : [])];
  const [args, options] = engine.sandboxed(path.join(out, 'js'), 'server.mjs', ['--port', '0', ...(data ? ['--data', data] : [])], extra);
  const child = spawn(process.execPath, args, options);
  let log = ''; child.stderr.on('data', d => { log += d; });
  const stop = () => new Promise(r => { if (child.exitCode !== null || child.signalCode) return r(); child.on('exit', r); child.kill(); });
  t.after(stop);
  const url = await new Promise((resolve, reject) => { child.stdout.on('data', d => { const m = String(d).match(/http:\S+/); if (m) resolve(m[0]); }); child.on('exit', () => reject(new Error(log))); });
  const call = async (method, at, body, headers = {}) => { const r = await fetch(url + at, { method, headers: { ...(body ? { 'Content-Type': 'application/json' } : {}), ...headers }, body: body && JSON.stringify(body) }); return [r.status, r.status === 204 ? null : await r.json().catch(() => null)]; };
  return { url, call, stop };
}

test('the running service keeps the contract over HTTP and across a restart', async t => {
  const data = path.join(dir('data'), 'petstore.json'), a = await start(t, data);
  const [s1, order] = await a.call('POST', '/api/orders', { petId: 'biscuit', customer: 'Ada', email: 'ada@example.com' });
  assert.deepEqual([s1, order.status, order.total], [201, 'placed', 45000]);
  assert.deepEqual(await a.call('POST', '/api/orders', { petId: 'biscuit', customer: 'Bo', email: 'bo@example.com' }), [409, { error: 'pet-not-available', message: 'pet not available', clause: 'petstore:orders/place#hold-pet' }]);
  const [s2, bad] = await a.call('POST', '/api/orders', { petId: 'olive', customer: '', email: 'x' });
  assert.equal(s2, 422);
  assert.deepEqual(bad.details.map(d => d.field).sort(), ['customer', 'email']);
  assert.equal((await a.call('GET', '/api/pets/olive'))[1].status, 'available', 'a refused order leaves no trace');
  assert.equal((await a.call('POST', '/api/orders', { petId: 'olive', customer: 'Ada', email: 'a@b.co', total: 1 }))[1].details[0].message, 'is not part of the contract');
  assert.equal((await a.call('GET', '/api/pets?status=lost'))[0], 422);
  assert.equal((await a.call('GET', '/api/pets/__proto__'))[0], 404);
  assert.equal((await a.call('PATCH', '/api/pets'))[0], 405);
  assert.equal((await a.call('POST', `/api/orders/${order.id}/approve`, null, { Origin: 'http://evil.test' }))[0], 403);
  assert.equal((await a.call('POST', `/api/orders/${order.id}/approve`, null, { Origin: 'null' }))[0], 403);
  assert.equal((await fetch(`${a.url}/api/orders`, { method: 'POST', body: 'petId=olive' })).status, 415);
  await a.stop();
  const b = await start(t, data);
  assert.equal((await b.call('GET', `/api/orders/${order.id}`))[1].customer, 'Ada');
  assert.equal((await b.call('GET', '/api/inventory'))[1].reserved, 1);
});

test('pages, pictures and the OpenAPI document are served, and nothing else is', async t => {
  const { url } = await start(t);
  const get = async p => { const r = await fetch(url + p); return [r.status, r.headers.get('content-type'), await r.text(), r.headers.get('content-security-policy')]; };
  const [status, , page, policy] = await get('/pets/biscuit');
  assert.equal(status, 200); assert.match(page, /<title>Petstore/); assert.match(policy, /default-src 'self'/); assert.doesNotMatch(policy, /unsafe/);
  assert.equal((await get('/assets/dog.svg'))[1], 'image/svg+xml');
  for (const p of ['/server.mjs', '/app/compose.mjs', '/services/pets.mjs', '/..%2fserver.mjs', '/web/app.mjs']) assert.notEqual((await get(p))[0], 200, p);
  const api = JSON.parse((await get('/openapi.json'))[2]);
  assert.equal(Object.keys(api.paths).length, 8);
  assert.deepEqual(api.components.schemas.PetStatus.enum, ['available', 'reserved', 'sold']);
  assert.ok(!JSON.stringify(api.paths).includes('pets.reserve'), 'internal operations stay internal');
});

test('export writes a complete static app and never overwrites something else', () => {
  const { spawnSync } = require('node:child_process');
  const run = to => spawnSync(process.execPath, [path.join(__dirname, '..', 'bin', 'kgbuild.js'), 'export', to], { cwd: path.dirname(PETSTORE), encoding: 'utf8' });
  const to = dir('site');
  for (const again of [false, true]) { const r = run(to); assert.equal(r.status, 0, `${again} ${r.stderr}`); }
  const files = fs.readdirSync(to, { recursive: true }).map(f => f.replaceAll('\\', '/')).filter(f => f.endsWith('.mjs'));
  assert.ok(files.includes('main.mjs') && files.includes('app/compose.mjs'));
  for (const file of files) for (const [, spec] of fs.readFileSync(path.join(to, file), 'utf8').matchAll(/^(?:import|export)\b(?:[^'"=]*\bfrom)? *['"]([^'"]+)['"]/gm)) {
    assert.ok(spec.startsWith('.'), `${file} needs ${spec}, which a browser does not have`);
    assert.ok(fs.existsSync(path.join(to, path.dirname(file), spec)), `${file} needs ${spec}`);
  }
  const mine = dir('mine'); fs.writeFileSync(path.join(mine, 'notes.txt'), 'keep');
  assert.notEqual(run(mine).status, 0);
  assert.deepEqual(fs.readdirSync(mine), ['notes.txt']);
});
