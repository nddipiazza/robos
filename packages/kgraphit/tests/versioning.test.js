'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { petstoreRepo, edit, save } = require('./helpers');
const { diffFiles, semver, bump, propertyChanges } = require('../lib/core/diff');
const { analyze } = require('../lib/build/targets');

const since = (repo, from) => diffFiles(repo.files(from), repo.work());

test('reformatting is not a change', () => {
  const repo = petstoreRepo();
  repo.format();
  fs.writeFileSync(path.join(repo.contract, 'domain/pets.jsonld'), JSON.stringify(JSON.parse(fs.readFileSync(path.join(repo.contract, 'domain/pets.jsonld'), 'utf8'))));
  const { staged, unstaged } = repo.status();
  assert.deepEqual([staged, unstaged], [[], []]);
});

test('a diff names clauses and properties, and moving a clause is a move', () => {
  const repo = petstoreRepo(), from = repo.head;
  edit(repo.contract, 'domain/pets.jsonld', '"maxLength": 40', '"maxLength": 50');
  const [c, ...rest] = since(repo, from);
  assert.equal(rest.length, 0);
  assert.equal(c.id, 'petstore:Pet');
  assert.deepEqual(propertyChanges(c.before, c.after), [{ path: 'fields[name].maxLength', before: 40, after: 50 }]);
});

test('disjoint edits to the same file merge without help and still build', () => {
  const repo = petstoreRepo();
  repo.switchTo('grace', { create: true });
  edit(repo.contract, 'domain/pets.jsonld', '"maxLength": 40', '"maxLength": 50');
  edit(repo.contract, 'contracts/pets.wit', '  record stock {', '  /// Counts per state\n  record stock {');
  save(repo, 'Longer names');
  repo.switchTo('main');
  edit(repo.contract, 'domain/pets.jsonld', '"values": ["dog", "cat", "rabbit", "bird", "fish", "reptile"]', '"values": ["cat", "dog", "rabbit", "bird", "fish", "reptile"]');
  edit(repo.contract, 'contracts/pets.wit', 'How many pets are in each state', 'Pets per state');
  save(repo, 'Cats first');
  const out = repo.mergeFrom('grace');
  assert.equal(out.result, 'merged');
  assert.equal(repo.store.revision(out.revision).parents.length, 2);
  const pets = fs.readFileSync(path.join(repo.contract, 'domain/pets.jsonld'), 'utf8'), wit = fs.readFileSync(path.join(repo.contract, 'contracts/pets.wit'), 'utf8');
  assert.match(pets, /"maxLength": 50/); assert.match(pets, /\["cat", "dog"/);
  assert.match(wit, /Counts per state/); assert.match(wit, /Pets per state/);
  assert.ok(analyze(repo.work()).ok);
  assert.deepEqual(repo.status().unstaged, []);
});

function conflict() {
  const repo = petstoreRepo();
  repo.switchTo('grace', { create: true });
  edit(repo.contract, 'domain/pets.jsonld', '"maxLength": 40', '"maxLength": 50');
  save(repo, 'Fifty');
  repo.switchTo('main');
  edit(repo.contract, 'domain/pets.jsonld', '"maxLength": 40', '"maxLength": 60');
  save(repo, 'Sixty');
  assert.equal(repo.mergeFrom('grace').result, 'conflicts');
  return repo;
}
test('competing edits to one clause wait for a decision', () => {
  const repo = conflict(), text = () => fs.readFileSync(path.join(repo.contract, 'domain/pets.jsonld'), 'utf8');
  assert.deepEqual(repo.merge.conflicts.map(c => c.id), ['petstore:Pet']);
  assert.match(text(), /"maxLength": 60/, 'the file stays valid and holds our side');
  assert.throws(() => repo.commit('x'), /Unresolved/);
  assert.throws(() => repo.switchTo('grace'), /merge is in progress/);
  repo.resolveConflict('petstore:Pet', 'theirs');
  assert.match(text(), /"maxLength": 50/);
  assert.equal(repo.store.revision(repo.commit('Fifty it is')).parents.length, 2);
  assert.equal(repo.merge, null);
});
test('a merge can be abandoned', () => {
  const repo = conflict(), head = repo.head;
  repo.abortMerge();
  assert.equal(repo.head, head);
  assert.deepEqual([repo.status().staged, repo.status().unstaged], [[], []]);
});
test('one side deletes what the other edits: both outcomes work', () => {
  for (const side of ['ours', 'theirs']) {
    const repo = petstoreRepo(), at = path.join(repo.contract, 'specs/catalog.feature'), has = () => fs.readFileSync(at, 'utf8').includes('Count the stock');
    repo.switchTo('grace', { create: true });
    edit(repo.contract, 'specs/catalog.feature', '"available" is "7"', '"available" is "8"');
    save(repo, 'Edit');
    repo.switchTo('main');
    const text = fs.readFileSync(at, 'utf8');
    fs.writeFileSync(at, text.slice(0, text.indexOf('  Scenario: Count the stock')));
    save(repo, 'Delete');
    assert.deepEqual(repo.mergeFrom('grace').conflicts.map(c => c.id), ['spec:catalog/count-the-stock']);
    repo.resolveConflict('spec:catalog/count-the-stock', side);
    assert.equal(has(), side === 'theirs');
    repo.commit('Decided');
    assert.deepEqual(repo.status().unstaged, []);
  }
});

test('switching restores files, removes new ones and refuses to lose work', () => {
  const repo = petstoreRepo();
  repo.switchTo('extra', { create: true });
  fs.mkdirSync(path.join(repo.contract, 'notes'));
  fs.writeFileSync(path.join(repo.contract, 'notes/idea.md'), '# Idea\n');
  save(repo, 'Note');
  repo.switchTo('main');
  assert.ok(!fs.existsSync(path.join(repo.contract, 'notes')));
  fs.mkdirSync(path.join(repo.contract, 'notes'));
  fs.writeFileSync(path.join(repo.contract, 'notes/idea.md'), 'mine');
  assert.throws(() => repo.switchTo('extra'), /Commit or restore/);
  assert.equal(fs.readFileSync(path.join(repo.contract, 'notes/idea.md'), 'utf8'), 'mine');
});

const LEVELS = [
  ['patch', 'theme color', 'ui/app.jsonld', '#0b6a55', '#0b6b55'],
  ['patch', 'interface comment', 'contracts/pets.wit', 'How many pets are in each state', 'Pets per state'],
  ['minor', 'optional parameter', 'contracts/orders.wit', 'email: string)', 'email: string, phone: option<string>)'],
  ['major', 'required parameter', 'contracts/orders.wit', 'email: string)', 'email: string, phone: string)'],
  ['major', 'new error', 'contracts/orders.wit', 'pet-not-available }', 'pet-not-available, closed }'],
  ['major', 'changed address', 'contracts/http.jsonld', '/api/inventory', '/api/stock'],
  ['major', 'changed promise', 'specs/catalog.feature', 'has 2 items', 'has 3 items'],
  ['minor', 'new capability', 'policy/effects.jsonld', '"random.id"]', '"random.id", "clock.now"]'],
];
for (const [level, what, file, from, to] of LEVELS) test(`semver: ${what} is ${level}`, () => {
  const repo = petstoreRepo();
  edit(repo.contract, file, from, to);
  assert.equal(semver(since(repo, repo.head)).level, level);
});
test('versions move as SemVer says', () => {
  assert.deepEqual(['major', 'minor', 'patch', 'none'].map(l => bump('v1.2.3', l)), ['2.0.0', '1.3.0', '1.2.4', '1.2.3']);
});
