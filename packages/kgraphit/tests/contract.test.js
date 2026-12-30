'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { petstoreCopy, edit, readContract, PETSTORE } = require('./helpers');
const documents = require('../lib/core/documents');
const { canonical, digest } = require('../lib/core/canon');
const { graphDigest } = require('../lib/core/store');
const { analyze, targetKey, expectedLock } = require('../lib/build/targets');
const { compile, T } = require('../lib/graph/cel');
const { contrast } = require('../lib/build/ui');
const commons = require('../lib/graph/commons');

test('every petstore file survives parse and render unchanged in meaning', () => {
  for (const [file, doc] of readContract(PETSTORE)) {
    const once = documents.render(doc), again = documents.parse(file, once);
    assert.equal(canonical(again.clauses), canonical(doc.clauses), file);
    assert.deepEqual(documents.render(again), once, `${file} is not stable`);
  }
});

test('the petstore is valid, free of warnings, and its lock is current', () => {
  const { issues, ok, model } = analyze(readContract(PETSTORE));
  assert.deepEqual(issues, []);
  assert.ok(ok);
  assert.equal(digest(model.lock), digest(expectedLock(model)), 'run kgbuild lock in examples/petstore');
});

test('key order, clause order, line endings and file layout do not change the graph or the build', () => {
  const dir = petstoreCopy(), before = readContract(dir), a = analyze(before).targets;
  const reverse = v => (Array.isArray(v) ? v.map(reverse) : v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).reverse().map(([k, x]) => [k, reverse(x)])) : v);
  for (const f of ['domain/pets.jsonld', 'behavior/orders.jsonld', 'ui/app.jsonld', 'ui/screens/customer.jsonld', 'policy/effects.jsonld', 'domain/seed.jsonld']) {
    fs.writeFileSync(path.join(dir, f), JSON.stringify(reverse(JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'))), null, 7).replace(/\n/g, '\r\n'));
  }
  const pets = JSON.parse(fs.readFileSync(path.join(dir, 'domain/pets.jsonld'), 'utf8')), moved = pets['@graph'].shift();
  fs.writeFileSync(path.join(dir, 'domain/pets.jsonld'), JSON.stringify(pets));
  fs.writeFileSync(path.join(dir, 'domain/species.jsonld'), JSON.stringify({ '@graph': [moved] }));
  const after = readContract(dir), b = analyze(after).targets;
  assert.equal(graphDigest(after), graphDigest(before));
  for (const l of a.keys()) assert.equal(targetKey(b, l), targetKey(a, l), l);
});

test('only what depends on an edit is affected', () => {
  const dir = petstoreCopy(), a = analyze(readContract(dir)).targets;
  const affected = () => { const b = analyze(readContract(dir)).targets; return [...b.keys()].filter(l => targetKey(a, l) !== targetKey(b, l)).sort(); };
  edit(dir, 'README.md', 'Petstore', 'Pet store');
  edit(dir, 'contracts/pets.wit', 'How many pets are in each state', 'Pets per state');
  assert.deepEqual(affected(), ['//app:petstore'], 'words only reach the published OpenAPI document');
  edit(dir, 'domain/orders.jsonld', '80', '90');
  assert.ok(affected().includes('//specs:ordering'));
  assert.ok(!affected().includes('//specs:catalog'), 'the catalog does not depend on orders');
});

// [what goes wrong, file, from, to, clause that must be named, words that must appear]
const MISTAKES = [
  ['unknown enum value', 'behavior/pets.jsonld', "p.status == 'sold'", "p.status == 'gone'", 'petstore:pets/inventory#count', /not a PetStatus/],
  ['unknown field', 'behavior/pets.jsonld', 'it.name +', 'it.nmae +', 'petstore:pets/find#match', /no field "nmae"/],
  ['value that may be null', 'behavior/pets.jsonld', "(it.breed == null ? '' : it.breed)", 'it.breed', 'petstore:pets/find#match', /does not apply to string and option/],
  ['capability without a grant', 'policy/effects.jsonld', ', "clock.now"', '', 'petstore:orders/place#create', /does not grant/],
  ['reaching into another module', 'behavior/orders.jsonld', '"find": "petstore:Order"', '"find": "petstore:Pet"', 'petstore:orders/find#match', /does not own Pet/],
  ['callee error left out', 'behavior/orders.jsonld', ', "not-found": "pet-not-found"', '', 'petstore:orders/place#hold-pet', /can fail with "not-found"/],
  ['undeclared error', 'behavior/pets.jsonld', '"else": "not-available"', '"else": "nope"', 'petstore:pets/remove#only-available', /not an error of pets.remove/],
  ['lifecycle bypass', 'behavior/pets.jsonld', '"update": "pet", "from": "input.draft" }', '"update": "pet", "from": "input.draft", "set": { "status": "\'sold\'" } }', 'petstore:pets/update#save', /change it with a transition/],
  ['unreachable state', 'domain/pets.jsonld', '"to": "sold"', '"to": "reserved"', 'petstore:PetLifecycle', /never be reached/],
  ['GET that writes', 'contracts/http.jsonld', '/approve",\n      "method": "POST"', '/approve",\n      "method": "GET"', 'petstore:http/orders-approve', /GET must not change/],
  ['module cycle', 'wiring/assembly.jsonld', '"uses": ["commons:text-search@1.0.0"]', '"uses": ["commons:text-search@1.0.0", "petstore:module/orders"]', 'petstore:module/pets', /circle/],
  ['skill that does not exist', 'wiring/assembly.jsonld', 'text-search@1.0.0', 'text-search@9.9.9', 'petstore:module/pets', /not in the Skill Commons/],
  ['dead link', 'ui/screens/customer.jsonld', '"to": "/orders/{order.id}"', '"to": "/order/{order.id}"', 'petstore:screen/orders', /leads to no screen/],
  ['operation nobody exposed', 'ui/screens/customer.jsonld', '"run": "orders.approve"', '"run": "pets.reserve"', 'petstore:screen/order', /no HttpBinding/],
  ['error without words', 'ui/app.jsonld', '"pet-not-available"', '"something-else"', 'petstore:screen/pet', /no words for it/],
  ['unreadable color', 'ui/app.jsonld', '#4c635c', '#9fb0a8', 'petstore:theme', /contrast/],
  ['picture missing for a value', 'ui/screens/customer.jsonld', '"value": "pet.species"', '"value": "pet.status"', 'petstore:screen/browse', /no picture for/],
  ['misspelled key', 'ui/screens/customer.jsonld', '"tone": "strong"', '"tine": "strong"', 'petstore:screen/browse', /does not take "tine"/],
  ['step that means nothing', 'specs/catalog.feature', 'Then the result has 2 items', 'Then there are 2 cats', 'spec:catalog/find-pets-by-species', /no such step/],
  ['error a spec cannot get', 'specs/ordering.feature', 'Then it fails with "pet-not-available"', 'Then it fails with "sold-out"', 'spec:ordering/two-people-cannot-order-the-same-pet', /can only fail with/],
  ['seed pointing nowhere', 'domain/seed.jsonld', '"species": "dog"', '"species": "dragon"', 'petstore:seed/pets', /not a Species/],
];
for (const [name, file, from, to, clause, words] of MISTAKES) test(`refuses: ${name}`, () => {
  const dir = petstoreCopy();
  edit(dir, file, from, to);
  const { ok, issues } = analyze(readContract(dir)), hit = issues.find(i => i.clause === clause && words.test(i.message));
  assert.ok(!ok);
  assert.ok(hit, `expected ${clause} ${words}, got:\n${issues.map(i => `${i.clause} ${i.message}`).join('\n')}`);
});

test('a list without an empty state is refused', () => {
  const dir = petstoreCopy(), at = path.join(dir, 'ui/screens/shop.jsonld'), json = JSON.parse(fs.readFileSync(at, 'utf8'));
  delete json['@graph'][0].view[1].empty;
  fs.writeFileSync(at, JSON.stringify(json));
  assert.match(analyze(readContract(dir)).issues[0].message, /Each needs "empty"/);
});

test('source code, unsafe paths, active pictures and code-carrying ids are refused', () => {
  const parse = (f, t) => () => documents.parse(f, Buffer.from(t));
  for (const f of ['server.js', 'src/main.py', 'run.sh', 'a.ts', 'Makefile']) assert.throws(parse(f, ''), /not a contract/, f);
  for (const f of ['../x.md', 'a/../../x.md', 'a\\b.md', '/x.md', 'con.md', '.hidden.md', 'a:b.md']) assert.throws(parse(f, ''), /unsafe path/, f);
  assert.throws(parse('ui/assets/x.svg', '<svg onload="alert(1)"/>'), /scripts/);
  assert.throws(parse('x.jsonld', JSON.stringify({ '@graph': [{ '@id': 'a:b\nprocess.exit()' }] })), /must look like/);
  assert.throws(parse('x.jsonld', '{"@graph":[{"@type":"Enum"}]}'), /no @id/);
});

test('names inherited from Object are not part of any contract', () => {
  const dir = petstoreCopy();
  edit(dir, 'contracts/http.jsonld', '"operation": "pets.find"', '"operation": "constructor"');
  assert.match(analyze(readContract(dir)).issues[0].message, /no operation "constructor"/);
  assert.throws(() => compile('constructor.name', { vars: {} }), /unknown name/);
  assert.throws(() => compile('x.constructor', { vars: { x: { type: T.record('X', {}), js: 'x' } } }), /no field/);
});

test('expressions are typed, and null tests narrow', () => {
  const vars = { s: { type: T.option(T.string), js: 's' }, n: { type: T.int, js: 'n' }, l: { type: T.list(T.int), js: 'l' } };
  const run = (src, s, n = 0, l = []) => new Function('s', 'n', 'l', `return ${compile(src, { vars }).js}`)(s, n, l);
  assert.equal(run("s != null && s.contains('a')", null), false);
  assert.equal(run("s == null ? 'none' : s", undefined), 'none');
  assert.equal(run('7 / 2 + n', null, 1), 4);
  assert.equal(run('2 + 3 * 4 == 14 && !(1 > 2)'), true);
  assert.equal(run('l.filter(x, x > 1).sum(x, x * 2)', null, 0, [1, 2, 3]), 10);
  for (const [src, why] of [["s.contains('a')", /may be null/], ["s == null && s.contains('a')", /may be null/], ["n + 'a'", /does not apply/], ['n = 1', /unexpected/], ['1 < 2 < 3', /parentheses/], ["n == 'a'", /cannot compare/], ['l.filter(x, x)', /true\/false/], ['n +', /unfinished/]]) {
    assert.throws(() => compile(src, { vars }), why, src);
  }
});

test('contrast matches the WCAG reference points', () => {
  assert.equal(contrast('#ffffff', '#000000').toFixed(1), '21.0');
  assert.equal(contrast('#777777', '#ffffff').toFixed(2), '4.48');
});

test('every skill in the Commons keeps its promises', async () => {
  for (const ref of commons.list()) assert.deepEqual(await commons.verify(ref), [], ref);
});
