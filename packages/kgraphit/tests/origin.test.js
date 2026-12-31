'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { petstoreCopy, petstoreRepo, edit, save, readContract, PETSTORE } = require('./helpers');
const { origins } = require('../lib/core/origin');
const { graphDigest } = require('../lib/core/store');
const { diffFiles, semver } = require('../lib/core/diff');
const documents = require('../lib/core/documents');
const { analyze, targetKey, bundle } = require('../lib/build/targets');
const { slice } = require('../lib/build/slice');

const cli = (repo, ...args) => { const r = spawnSync(process.execPath, [path.join(__dirname, '..', 'bin', 'kgraphit.js'), ...args], { cwd: repo.root, encoding: 'utf8', env: { ...process.env, NO_COLOR: '1' } }); return { status: r.status, out: r.stdout + r.stderr }; };
const TICKET = 'Ticket 41 https://tracker.example/41';
/** One source in each kind of file. */
function addSources(dir, text = TICKET) {
  edit(dir, 'domain/pets.jsonld', '"@id": "petstore:Pet",', `"@id": "petstore:Pet",\n      "source": ${JSON.stringify(text)},`);
  edit(dir, 'contracts/orders.wit', '  approve: func', `  // source: ${text}\n  approve: func`);
  edit(dir, 'specs/ordering.feature', '  Scenario: Delivery sells the pet', `  # source: ${text}\n  Scenario: Delivery sells the pet`);
  edit(dir, 'specs/storefront.feature', 'Feature: Storefront', `# source: ${text}\nFeature: Storefront`);
}

test('noting a source changes neither the proof nor anything that is built or sent to a worker', () => {
  const dir = petstoreCopy(), before = readContract(dir), a = analyze(before);
  addSources(dir);
  const after = readContract(dir), b = analyze(after);
  assert.deepEqual(b.issues, []);
  assert.equal(diffFiles(before, after).length, 4, 'but it is a change that shows up in history');
  assert.equal(graphDigest(after), graphDigest(before));
  for (const l of a.targets.keys()) {
    assert.equal(targetKey(b.targets, l), targetKey(a.targets, l), l);
    assert.ok(![...bundle(b.targets, l).values()].some(f => /tracker\.example|swagger/i.test(f.toString())), `${l} holds a source`);
    if (!['toolchain', 'skill'].includes(a.targets.get(l).kind)) assert.doesNotMatch(JSON.stringify([...slice(after, b.model, b.targets.get(l))]), /tracker\.example|swagger/i, l);
  }
  assert.equal(semver(diffFiles(before, after)).level, 'patch');
});

test('a clause without a source takes it from the clause it serves', () => {
  const dir = petstoreCopy();
  addSources(dir);
  const from = origins(readContract(dir)), only = id => { const [s, ...more] = from.of(id); assert.equal(more.length, 0); return s; };
  const ticket = via => ({ text: 'Ticket 41', url: 'https://tracker.example/41', via });
  assert.deepEqual(only('petstore:Pet'), ticket([]));
  assert.deepEqual(only('spec:ordering/delivery-sells-the-pet'), ticket([]));
  assert.deepEqual(only('petstore:orders/approve'), ticket(['wit:orders/approve']));
  assert.deepEqual(only('petstore:http/orders-approve'), ticket(['wit:orders/approve']));
  assert.deepEqual(only('petstore:seed/pets'), ticket(['petstore:Pet']));
  assert.deepEqual(only('petstore:PetLifecycle'), ticket(['petstore:Pet']));
  assert.deepEqual(only('spec:storefront/nothing-matches'), ticket(['spec:storefront']));
  assert.deepEqual(from.of('spec:ordering/cancelling-frees-the-pet'), []);
  assert.ok(from.without.some(c => c.id === 'spec:ordering/cancelling-frees-the-pet'));
  assert.ok(!from.without.some(c => /use-domain|^file:/.test(c.id) || c.id === 'wit:orders'));
});

test('a source can be another clause, and one that leads nowhere is reported', () => {
  const dir = petstoreCopy(), set = value => { const at = path.join(dir, 'ui/app.jsonld'), json = JSON.parse(fs.readFileSync(at, 'utf8')); json['@graph'][1].source = value; fs.writeFileSync(at, JSON.stringify(json)); return readContract(dir); };
  addSources(dir);
  assert.deepEqual(origins(set(['spec:storefront/nothing-matches', 'Brand guide, page 3'])).of('petstore:theme'), [
    { text: 'Ticket 41', url: 'https://tracker.example/41', via: ['spec:storefront/nothing-matches', 'spec:storefront'] }, { text: 'Brand guide, page 3', url: null, via: [] }]);
  assert.deepEqual(origins(set('petstore:theme')).of('petstore:theme'), [], 'a circle is not a source');
  const { ok, issues } = analyze(set('spec:storefront/gone'));
  assert.ok(ok, 'the program does not depend on it');
  assert.deepEqual(issues.map(i => [i.level, i.clause]), [['warning', 'petstore:theme']]);
  assert.deepEqual(analyze(set('jira:ABC-12')).issues, [], 'a ticket number is not mistaken for a clause');
});

test('a source that says nothing is refused', () => {
  const node = source => () => documents.parse('x.jsonld', Buffer.from(JSON.stringify({ '@graph': [{ '@id': 'a:b', '@type': 'Copy', source }] })));
  for (const bad of ['', ' ', [], 7, null, { url: 'https://example.com' }, 'two\nlines', '\u001b[2J', 'x'.repeat(501)]) assert.throws(node(bad), /a:b: .*source/, JSON.stringify(bad));
  assert.doesNotThrow(node(['Law 1', 'Law 2']));
  assert.throws(() => documents.parse('x.feature', Buffer.from('Feature: X\n\n  # source:\n  Scenario: Y\n    Given I confirm\n')), /one line of text/);
});

test('the petstore names real sources, and kgraphit goes from a step to its source at once', () => {
  assert.ok(origins(readContract(PETSTORE)).total > origins(readContract(PETSTORE)).without.length);
  const repo = petstoreRepo(), log = cli(repo, 'log', 'petstore:orders/place#create');
  assert.equal(log.status, 0, log.out);
  assert.match(log.out, /^from {2}Swagger Petstore, POST \/store\/order {2}https:\/\/petstore3\.swagger\.io\/ {2}\(through wit:orders\/place\)/);
  assert.match(log.out, /Describe the petstore/);
  assert.match(cli(repo, 'log', 'petstore:theme').out, /does not say where it comes from/);
  assert.equal(cli(repo, 'check').status, 0);
  const all = cli(repo, 'check', '--sources');
  assert.equal(all.status, 1);
  assert.match(all.out, /petstore:theme/);
  assert.doesNotMatch(all.out, /petstore:orders\/place /);
  edit(repo.contract, 'domain/pets.jsonld', 'the status of a Pet', 'the states of a Pet');
  save(repo, 'Say it better');
  assert.match(cli(repo, 'show').out, /source\n.*the status of a Pet.*\n.*the states of a Pet/);
});
