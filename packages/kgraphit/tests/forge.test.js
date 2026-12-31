'use strict';
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { dir, petstoreRepo, edit, save, root } = require('./helpers');
const { createForge } = require('../lib/forge/server');
const { Remote, request, saveToken } = require('../lib/core/remote');
const { Repo } = require('../lib/core/repo');
const { identity, sign } = require('../lib/core/keys');
const { canonical } = require('../lib/core/canon');
const { analyze } = require('../lib/build/targets');
const engine = require('../lib/build/engine');

let origin, forge, server, close;
const PASSWORD = 'correct-horse', HOME = process.env.KGRAPHIT_HOME;
/** Act as someone: each person has their own keys and tokens. */
const as = async (who, fn) => { const home = process.env.KGRAPHIT_HOME; process.env.KGRAPHIT_HOME = path.join(root, `home-${who}`); try { return await fn(); } finally { process.env.KGRAPHIT_HOME = home; } };
async function signIn(who) {
  await as(who, async () => {
    fs.cpSync(path.join(HOME, 'config.json'), path.join(process.env.KGRAPHIT_HOME, 'config.json'));
    const { token } = await request(origin, 'POST', '/api/v1/tokens', { user: who, password: PASSWORD, name: 'test', key: identity().publicKey });
    saveToken(origin, who, token);
  });
}
before(async () => {
  ({ server, forge } = createForge({ data: dir('forge') }));
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  origin = `http://127.0.0.1:${server.address().port}`;
  close = () => new Promise(r => { server.close(r); server.closeAllConnections(); });
  for (const u of ['ada', 'grace', 'mallory']) { await forge.addUser(u, PASSWORD); await signIn(u); }
});
after(() => close());

async function prove(repo) {
  const files = repo.work(), { targets } = analyze(files), labels = [...targets.keys()].filter(l => l.startsWith('//specs:'));
  const receipt = engine.makeReceipt(files, await engine.test(targets, labels, { out: path.join(repo.root, 'kgraphit-out') }), repo.author);
  repo.saveReceipt(receipt);
  return receipt;
}
let n = 0;
/** A proven petstore on the forge, owned by ada. */
async function hosted({ members = [], isPrivate } = {}) {
  const name = `shop${++n}`, repo = petstoreRepo();
  forge.create('ada', { name, isPrivate });
  const hub = forge.repo('ada', name);
  hub.meta.collaborators = members; hub.saveMeta();
  repo.config = { remotes: { origin: `${origin}/ada/${name}` } };
  await as('ada', async () => { await prove(repo); await new Remote(repo).push('heads', 'main'); });
  return { repo, name, hub: () => forge.repo('ada', name) };
}
async function clone(who, name) {
  const repo = Repo.init(dir(who));
  repo.config = { remotes: { origin: `${origin}/ada/${name}` } };
  await as(who, async () => { const { branches } = await new Remote(repo).fetch(); repo.setRef('heads/main', branches.main); repo.materialize(repo.files(branches.main)); });
  return repo;
}

test('a protected branch takes proven contracts only, and a clone is identical', async () => {
  const { repo, name } = await hosted();
  const copy = await clone('grace', name);
  assert.equal(copy.graphOf(copy.head), repo.graphOf(repo.head));
  edit(repo.contract, 'ui/app.jsonld', '#0b6a55', '#0b6b55');
  save(repo, 'Greener');
  await as('ada', async () => {
    await assert.rejects(new Remote(repo).push('heads', 'main'), /only accepts proven contracts/);
    await prove(repo);
    assert.ok((await new Remote(repo).push('heads', 'main')).sent < 5, 'only new objects travel');
  });
});

test('receipts that prove nothing are refused', async () => {
  const { repo, hub } = await hosted({ members: ['grace'] }), good = repo.receipt(repo.graphOf(repo.head)), head = repo.head;
  const put = r => as('ada', () => new Remote(repo).api('POST', '/receipts', r));
  await assert.rejects(put({ ...good, body: { ...good.body, mode: 'native' } }), /not signed/, 'altered after signing');
  await as('mallory', async () => { const r = sign(good.body); await as('ada', () => assert.rejects(put(r), /not signed by a key that a member/)); });
  const { privateKey, publicKey } = crypto.generateKeyPairSync('ed25519');
  await assert.rejects(put({ body: good.body, key: publicKey.export({ type: 'spki', format: 'der' }).toString('base64'), signature: crypto.sign(null, Buffer.from(canonical(good.body)), privateKey).toString('base64') }), /not signed/);
  const proofOf = async change => { const body = structuredClone(good.body); change(body); await as('ada', () => new Remote(repo).api('POST', '/receipts', sign(body))); return hub().proof(head); };
  assert.match((await proofOf(b => b.specs.pop())).reason, /does not cover every spec/);
  assert.match((await proofOf(b => { b.specs[0].passed = false; })).reason, /does not cover every spec/);
  assert.match((await proofOf(b => { b.specs[0].scenarios = 0; })).reason, /does not cover every spec/);
  assert.match((await proofOf(b => { b.toolchain = '0'.repeat(64); })).reason, /different toolchain/);
  assert.ok((await proofOf(() => {})).ok);
});

test('nothing unsafe can be sent as raw objects', async () => {
  const { repo, hub } = await hosted(), head = repo.store.revision(repo.head);
  const send = objects => as('ada', () => new Remote(repo).api('POST', '/objects', { objects }));
  const file = async (name, kind, id, body) => { const d = repo.store.put('clause', { id, body }); await send([repo.store.get(d)]); return [{ type: 'snapshot', body: { files: [[name, kind, [[id, d]]]] } }]; };
  await assert.rejects(send(await file('ui/assets/x.svg', 'asset', 'file:ui/assets/x.svg', { text: '<svg><script>alert(1)</script></svg>' })), /may not contain scripts/);
  await assert.rejects(send(await file('main.js', 'text', 'file:main.js', { text: 'x\n' })), /not a contract/);
  await assert.rejects(send(await file('../up.md', 'text', 'file:../up.md', { text: 'x\n' })), /unsafe path/);
  await assert.rejects(send(await file('a.jsonld', 'jsonld', 'petstore:x', { '@id': 'petstore:y' })), /canonical form/);
  await assert.rejects(send([{ type: 'revision', body: { ...head, parents: ['f'.repeat(64)] } }]), /has not been sent/);
  await assert.rejects(send([{ type: 'revision', body: { ...head, generation: 99 } }]), /generation/);
  await assert.rejects(send([{ type: 'program', body: {} }]), /unknown type/);
  assert.equal(Object.keys(hub().refs.branches).length, 1);
});

test('only members write, private repositories are invisible, released tags do not move', async () => {
  const { repo, name } = await hosted({ isPrivate: true });
  await as('mallory', async () => {
    await assert.rejects(new Remote(repo).fetch(), /no repository/);
    await assert.rejects(request(origin, 'POST', `/api/v1/repos/ada/${name}/refs`, { ref: 'heads/main', old: repo.head, new: null }), /no repository/);
    assert.ok(!(await request(origin, 'GET', '/api/v1/repos')).some(r => r.name === name));
  });
  assert.equal((await fetch(`${origin}/ada/${name}`)).status, 404);
  const open = await hosted();
  await as('mallory', () => assert.rejects(new Remote(open.repo).push('heads', 'main', { force: true }).then(() => request(origin, 'POST', `/api/v1/repos/ada/${open.name}/refs`, { ref: 'heads/x', old: null, new: open.repo.head })), /cannot push/));
  await as('ada', async () => {
    open.repo.setRef('tags/v1.0.0', open.repo.head);
    await new Remote(open.repo).push('tags', 'v1.0.0');
    await assert.rejects(request(origin, 'POST', `/api/v1/repos/ada/${open.name}/refs`, { ref: 'tags/v1.0.0', old: open.repo.head, new: null }), /does not move/);
  });
});

test('two people, two proposals: the second must prove the combination', async () => {
  const { repo, name, hub } = await hosted({ members: ['grace'] }), grace = await clone('grace', name);
  repo.switchTo('greener', { create: true });
  edit(repo.contract, 'ui/app.jsonld', '#0b6a55', '#0b6b55');
  save(repo, 'Greener');
  grace.switchTo('names', { create: true });
  edit(grace.contract, 'domain/pets.jsonld', '"maxLength": 40', '"maxLength": 50');
  save(grace, 'Longer names');
  const propose = (who, r, source) => as(who, async () => { const remote = new Remote(r); await remote.push('heads', source); return remote.api('POST', '/proposals', { title: source, source, target: 'main' }); });
  const land = (who, r, p) => as(who, () => new Remote(r).api('POST', `/proposals/${p.number}/merge`));
  const one = await propose('ada', repo, 'greener');
  await assert.rejects(land('ada', repo, one), /only accepts proven/);
  await as('ada', () => prove(repo)); await as('grace', () => prove(grace));
  await propose('ada', repo, 'greener');
  const two = await propose('grace', grace, 'names');
  assert.equal((await land('ada', repo, one)).state, 'merged');
  await assert.rejects(land('grace', grace, two), /is behind main/, 'proven alone, not together');
  await as('grace', async () => {
    await new Remote(grace).fetch();
    assert.equal(grace.mergeFrom('origin/main').result, 'merged');
    await new Remote(grace).push('heads', 'names');
    await assert.rejects(new Remote(grace).api('POST', `/proposals/${two.number}/merge`), /only accepts proven/);
    await prove(grace);
    await new Remote(grace).push('heads', 'names');
  });
  const page = await (await fetch(`${origin}/ada/${name}/proposals/${two.number}`)).text();
  assert.match(page, /Ready to merge/); assert.match(page, /petstore:Pet/); assert.doesNotMatch(page, /petstore:theme/, 'shows only what this proposal brings');
  assert.equal((await land('grace', grace, two)).state, 'merged');
  assert.equal(hub().refs.branches.main, grace.head);
  await assert.rejects(land('grace', grace, two), /is merged/);
});

test('history on the forge is not rewritten and stale updates lose', async () => {
  const { repo, name } = await hosted({ members: ['grace'] }), grace = await clone('grace', name);
  for (const [who, r, c] of [['ada', repo, '#0b6b55'], ['grace', grace, '#0b6c55']]) { edit(r.contract, 'ui/app.jsonld', '#0b6a55', c); save(r, c); await as(who, () => prove(r)); }
  await as('ada', () => new Remote(repo).push('heads', 'main'));
  await as('grace', () => assert.rejects(new Remote(grace).push('heads', 'main', { force: true }), /cannot be rewritten/));
});

test('pages escape what people write and forms need a session token', async () => {
  const { repo, name, hub } = await hosted();
  repo.switchTo('x', { create: true });
  edit(repo.contract, 'README.md', '# Petstore', '# <img src=x onerror=alert(1)>');
  save(repo, '<script>alert(1)</script>');
  await as('ada', async () => { const r = new Remote(repo); await r.push('heads', 'x'); await r.api('POST', '/proposals', { title: '"><script>alert(2)</script>', body: '**hi** <b>x</b>', source: 'x', target: 'main' }); });
  const base = `${origin}/ada/${name}`;
  for (const p of ['?at=x', '/revisions?at=x', `/revision/${repo.head}`, '/branches', '/proposals', '/proposals/1', '/graph?at=x', '/file/README.md?at=x', '/file/domain/pets.jsonld', '/clause/petstore:Pet', '/file/ui/assets/dog.svg']) {
    const res = await fetch(base + p), text = await res.text();
    assert.equal(res.status, 200, p);
    assert.doesNotMatch(text, /<script|<img src=x|<b>x/, p);
    assert.match(res.headers.get('content-security-policy'), /default-src 'none'/);
  }
  assert.match((await fetch(`${base}/raw/ui/assets/dog.svg`)).headers.get('content-security-policy'), /sandbox/);
  assert.equal((await fetch(`${base}?at=nope`)).status, 404);

  const form = (url, body, headers = {}) => fetch(url, { method: 'POST', redirect: 'manual', body: new URLSearchParams(body), headers });
  assert.equal((await form(`${origin}/login`, { user: 'ada', password: 'wrong' })).status, 401);
  const signed = await form(`${origin}/login`, { user: 'ada', password: PASSWORD, next: '//evil.test' }), cookie = signed.headers.get('set-cookie').split(';')[0];
  assert.equal(signed.headers.get('location'), '/');
  assert.equal((await form(`${base}/proposals/1/close`, {}, { cookie })).status, 403);
  const csrf = (await (await fetch(`${base}/proposals/1`, { headers: { cookie } })).text()).match(/name="csrf" value="([^"]+)"/)[1];
  assert.equal((await form(`${base}/proposals/1/close`, { csrf }, { cookie, origin: 'http://evil.test' })).status, 403);
  assert.equal((await form(`${base}/proposals/1/close`, { csrf }, { cookie })).status, 303);
  assert.equal(hub().proposal(1).state, 'closed');
});

test('password guessing is slowed down', async () => {
  await forge.addUser('target', PASSWORD);
  for (let i = 0; i < 10; i++) await assert.rejects(forge.signIn('target', 'nope'), /Wrong/);
  await assert.rejects(forge.signIn('target', PASSWORD), /Too many/);
});

test('a proposal shows its review, people add to it on the web, and main can wait until it is finished', async () => {
  const { repo, name, hub } = await hosted({ members: ['grace'] }), base = `${origin}/ada/${name}`;
  const rules = hub(); rules.meta.protected.main.review = true; rules.saveMeta();
  repo.switchTo('greener', { create: true });
  edit(repo.contract, 'ui/app.jsonld', '#0b6a55', '#0b6b55'); save(repo, 'Greener');
  await as('ada', async () => { await prove(repo); await new Remote(repo).push('heads', 'greener'); await new Remote(repo).api('POST', '/proposals', { title: 'Greener', source: 'greener' }); });
  const land = () => as('ada', () => new Remote(repo).api('POST', '/proposals/1/merge'));
  await assert.rejects(land(), /review is not finished. Not finished: 1 clause not looked at/);
  const send = (url, fields, cookie) => fetch(url, { method: 'POST', redirect: 'manual', headers: cookie ? { cookie } : {}, body: new URLSearchParams(fields) });
  const session = async user => { const cookie = (await send(`${origin}/login`, { user, password: PASSWORD })).headers.get('set-cookie').split(';')[0]; return { cookie, csrf: (await (await fetch(user === 'mallory' ? `${origin}/user/settings` : `${base}/proposals/1`, { headers: { cookie } })).text()).match(/name="csrf" value="([^"]+)"/)[1] }; };
  const [grace, mallory] = [await session('grace'), await session('mallory')], act = (who, what, fields) => send(`${base}/proposals/1/${what}`, { csrf: who.csrf, ...fields }, who.cookie);
  const issue = { on: 'petstore:theme', title: 'The green is <b>too dark</b>', when: 'The page is read in sunlight' };
  assert.equal((await act(mallory, 'issue', issue)).status, 403);
  assert.equal((await act(grace, 'issue', { ...issue, on: 'petstore:nothing' })).status, 422);
  assert.equal((await act(grace, 'issue', issue)).status, 303);
  assert.ok(hub().proof(hub().refs.branches.greener).ok, 'the receipt still counts after a review');
  const page = await (await fetch(`${base}/proposals/1`)).text();
  assert.ok(page.includes('The page is read in sunlight') && page.includes('to decide') && !page.includes('<b>too dark'));
  assert.equal((await act(grace, 'issue', { ...issue, title: 'Too dark' })).status, 422, 'the clause has been discussed');
  assert.equal((await act(grace, 'decide', { issue: 'the-green-is-b-too-dark-b', state: 'declined', because: 'It passes the contrast check' })).status, 303);
  assert.equal((await act(grace, 'verify', { on: 'petstore:theme', verify: 'Text on the green can be read', how: '' })).status, 303);
  await assert.rejects(land(), /1 point to verify/);
  // The web's revisions reach a clone like any others, and what a clone adds counts here.
  const copy = await clone('grace', name);
  await as('grace', async () => { await new Remote(copy).fetch(); copy.switchTo('greener'); });
  assert.ok(copy.work().has('reviews/greener.jsonld'));
  assert.equal((await act(grace, 'verify', { on: 'petstore:theme', verify: 'Text on the green can be read', how: 'kgbuild test checks the contrast' })).status, 303);
  await land();
  assert.ok(hub().files(hub().refs.branches.main).has('reviews/greener.jsonld'), 'the review lands with the change');
  assert.match(await (await fetch(`${base}/proposals/1`)).text(), /It passes the contrast check/);
  await as('ada', async () => { repo.switchTo('main'); await new Remote(repo).fetch(); repo.mergeFrom('origin/main'); edit(repo.contract, 'ui/app.jsonld', '#0b6b55', '#0b6c55'); save(repo, 'Greener still'); await prove(repo); await assert.rejects(new Remote(repo).push('heads', 'main'), /only changes through proposals/); });
});

test('a clause page links to where the clause comes from, and a proposal says which new clauses do not', async () => {
  const { repo, name } = await hosted(), base = `${origin}/ada/${name}`, page = async p => (await fetch(base + p)).text();
  assert.match(await page('/clause/petstore:orders/place'), /<a href="https:&#47;&#47;petstore3\.swagger\.io&#47;|<a href="https:\/\/petstore3\.swagger\.io\/" rel="noreferrer nofollow">/);
  assert.match(await page('/clause/petstore:orders/place'), /through <a href="[^"]*\/clause\/wit%3Aorders\/place\?at=main">/);
  repo.switchTo('x', { create: true });
  edit(repo.contract, 'domain/pets.jsonld', '"@id": "petstore:Pet",', '"@id": "petstore:Pet",\n      "source": "<img src=x> javascript:alert(1)",');
  edit(repo.contract, 'specs/catalog.feature', '  Scenario: Count the stock', '  Scenario: Shown again\n    When I call "pets.inventory"\n    Then it succeeds\n\n  # source: Ticket 7\n  Scenario: And again\n    When I call "pets.inventory"\n    Then it succeeds\n\n  Scenario: Count the stock');
  save(repo, 'More promises');
  await as('ada', async () => { const r = new Remote(repo); await r.push('heads', 'x'); await r.api('POST', '/proposals', { title: 'More', source: 'x', target: 'main' }); });
  const pet = await page('/clause/petstore:Pet?at=x');
  assert.match(pet, /javascript:alert\(1\)/);
  assert.doesNotMatch(pet, /href="javascript|<img src=x/);
  const proposal = await page('/proposals/1');
  assert.match(proposal, /1 new clause does not say where it comes from/);
  assert.match(proposal, /<pre>spec:catalog\/shown-again<\/pre>/);
});
