'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { dir, edit, petstoreRepo, save, readContract } = require('./helpers');
const { Repo } = require('../lib/core/repo');
const { graphDigest } = require('../lib/core/store');
const { diffFiles, semver } = require('../lib/core/diff');
const documents = require('../lib/core/documents');
const { analyze } = require('../lib/build/targets');
const { slice } = require('../lib/build/slice');
const review = require('../lib/core/review');

const cli = (repo, ...args) => { const r = spawnSync(process.execPath, [path.join(__dirname, '..', 'bin', 'kgraphit.js'), 'review', ...args], { cwd: repo.root, encoding: 'utf8', env: { ...process.env, NO_COLOR: '1' } }); return { ok: r.status === 0, out: r.stdout + r.stderr }; };
const must = (repo, ...args) => { const r = cli(repo, ...args); assert.ok(r.ok, r.out); return r.out; };
const refused = (repo, why, ...args) => { const r = cli(repo, ...args); assert.ok(!r.ok, `expected a refusal: ${r.out}`); assert.match(r.out, why); };
/** A petstore with one change on a branch: pets may have longer names. */
function changed() {
  const repo = petstoreRepo();
  repo.switchTo('longer-names', { create: true });
  edit(repo.contract, 'domain/pets.jsonld', '"maxLength": 40', '"maxLength": 50');
  save(repo, 'Allow longer names');
  return repo;
}
const state = repo => JSON.parse(must(repo, '--json'));
const pet = 'petstore:Pet';

test('a review travels with the change without touching what is built or proven', () => {
  const repo = changed(), before = repo.work(), graph = graphDigest(before), targets = [...analyze(before).targets.keys()];
  must(repo, 'start'); must(repo, 'verify', 'Long names fit', '--on', pet, '--how', 'Opened the page with 50 letters');
  assert.match(must(repo, 'finish'), /Finished[\s\S]*Committed as/);
  const after = repo.work(), a = analyze(after);
  assert.equal(repo.status().staged.length + repo.status().unstaged.length, 0);
  assert.ok(after.has('reviews/longer-names.jsonld'));
  assert.equal(graphDigest(after), graph);
  assert.ok(a.ok); assert.deepEqual([...a.targets.keys()], targets);
  const changes = diffFiles(before, after);
  assert.ok(changes.length > 2);
  assert.equal(semver(changes).level, 'none');
  for (const t of a.targets.values()) if (!['toolchain', 'skill'].includes(t.kind)) assert.ok(!JSON.stringify([...slice(after, a.model, t)]).includes('review:'), `${t.label} is built from a review`);
});

test('the next agent gets everything the last one was asked, checked and found', () => {
  const repo = changed();
  refused(repo, /Begin a pass first/, 'verify', 'Long names fit', '--on', pet, '--how', 'x');
  refused(repo, /what the agent was asked/, 'start', '--agent', 'Model A');
  must(repo, 'start', '--agent', 'Model A', '--prompt', 'Review this for bugs', '--extra', 'Mind the forms', '--extra', 'And the cards');
  refused(repo, /already/, 'start');
  must(repo, 'verify', 'The form allows 50 letters');
  must(repo, 'issue', 'Cards cut long names', '--on', pet, '--when', 'a name has 45 letters, its end is hidden', '--point', 'the-form-allows-50-letters');
  must(repo, 'finish', '--summary', 'One problem');
  const text = must(repo);
  for (const x of ['Model A for Ada', 'Review this for bugs', 'Mind the forms', 'And the cards', 'One problem', 'The form allows 50 letters', 'Cards cut long names', 'its end is hidden', 'Not finished']) assert.ok(text.includes(x), `missing: ${x}`);
  const { points, issues, left, done } = state(repo);
  assert.equal(points[0].status, 'issue'); assert.equal(issues[0].status, 'open');
  assert.deepEqual(left, { unseen: [pet], points: [], issues: ['review:longer-names/issue/cards-cut-long-names'] });
  assert.equal(done, false);
});

test('the same finding cannot be raised twice, and a decision stands until somebody says what it missed', () => {
  const repo = changed();
  must(repo, 'start', '--agent', 'Model A', '--prompt', 'Review'); must(repo, 'issue', 'Cards cut long names', '--on', pet, '--when', 'a name has 45 letters'); must(repo, 'finish');
  must(repo, 'decide', 'cards-cut-long-names', '--declined', '--because', 'The card wraps, so nothing is hidden');
  must(repo, 'start', '--agent', 'Model B', '--prompt', 'Review');
  const again = ['issue', 'Names overflow', '--on', `${pet},petstore:pets/find`, '--when', 'a name is long'];
  refused(repo, /have been discussed[\s\S]*cards-cut-long-names[\s\S]*The card wraps/, ...again);
  refused(repo, /raised already/, 'issue', 'Cards cut long names', '--on', pet, '--when', 'again');
  refused(repo, /what the decision missed/, 'reopen', 'cards-cut-long-names');
  assert.equal(state(repo).issues.length, 1);
  must(repo, 'confirm', 'cards-cut-long-names');
  assert.deepEqual(state(repo).issues[0].also.map(b => b.agent), ['Model B']);
  must(repo, 'issue', 'Names may be blank', '--on', pet, '--when', 'a name is one space', '--unlike', 'cards-cut-long-names');
  must(repo, 'reopen', 'cards-cut-long-names', '--because', 'A name without spaces does not wrap');
  const i = state(repo).issues.find(x => x.id.endsWith('cards-cut-long-names'));
  assert.equal(i.status, 'open'); assert.equal(i.node.earlier[0].because, 'The card wraps, so nothing is hidden');
});

test('answers go out of date only when their clauses change, so a review can finish', () => {
  const repo = changed();
  must(repo, 'start');
  must(repo, 'verify', 'Long names fit', '--on', pet, '--how', 'Looked');
  must(repo, 'issue', 'Breeds are too short', '--on', pet, '--when', 'a breed has 61 letters');
  refused(repo, /Nothing in these clauses changed/, 'decide', 'breeds-are-too-short', '--fixed', '--because', 'Done');
  edit(repo.contract, 'ui/app.jsonld', '#0b6a55', '#0b6b55');
  assert.equal(state(repo).points[0].status, 'holds', 'an edit elsewhere leaves the answer alone');
  assert.deepEqual(state(repo).left.unseen, ['petstore:theme']);
  edit(repo.contract, 'domain/pets.jsonld', '"maxLength": 60', '"maxLength": 80');
  let s = state(repo);
  assert.equal(s.points[0].status, 'again'); assert.deepEqual(s.points[0].moved, [pet]);
  must(repo, 'decide', 'breeds-are-too-short', '--fixed', '--because', 'Breeds may have 80 letters');
  must(repo, 'verify', 'long-names-fit', '--how', 'Looked again');
  must(repo, 'verify', 'The green passes the contrast check', '--on', 'petstore:theme', '--how', 'kgbuild test checks it');
  s = state(repo);
  assert.ok(s.done, JSON.stringify(s.left)); assert.equal(s.points.length, 2);
  assert.match(must(repo), /Nothing is left to look at/);
  edit(repo.contract, 'domain/pets.jsonld', '"maxLength": 80', '"maxLength": 90');
  assert.equal(state(repo).issues[0].status, 'again', 'a fix nobody guards has to be looked at again');
  refused(repo, /There is no scenario/, 'decide', 'breeds-are-too-short', '--fixed', '--because', 'x', '--spec', 'spec:catalog/nope');
  const spec = [...repo.work()].find(([f]) => f === 'specs/catalog.feature')[1].clauses[1].id;
  must(repo, 'decide', 'breeds-are-too-short', '--fixed', '--because', 'x', '--spec', spec);
  edit(repo.contract, 'domain/pets.jsonld', '"maxLength": 90', '"maxLength": 95');
  assert.equal(state(repo).issues[0].status, 'fixed', 'a scenario guards this one');
});

test('long texts that begin alike stay apart, and the same text is the same point', () => {
  const repo = changed(), long = 'A name that is as long as the limit allows is shown in full on';
  must(repo, 'start');
  must(repo, 'verify', `${long} the card`, '--on', pet, '--how', 'Looked'); must(repo, 'verify', `${long} the form`); must(repo, 'verify', `${long} the form`, '--on', pet, '--how', 'Looked');
  const { points } = state(repo);
  assert.equal(points.length, 2); assert.ok(points.every(p => p.status === 'holds' && p.id.length < 80)); assert.notEqual(points[0].id, points[1].id);
});

test('minor issues and issues outside the change are kept but do not hold it up', () => {
  const repo = changed();
  must(repo, 'start'); must(repo, 'verify', 'Long names fit', '--on', pet, '--how', 'Looked');
  must(repo, 'issue', 'The label could be shorter', '--on', pet, '--when', 'always', '--minor');
  must(repo, 'issue', 'Orders cannot be found by name', '--on', 'petstore:orders/find', '--when', 'you search for a name');
  const s = state(repo);
  assert.equal(s.issues.length, 2); assert.equal(s.issues[1].inside, false); assert.ok(s.done);
});

test('what was turned down in one change is known in the next', () => {
  const repo = changed();
  must(repo, 'start'); must(repo, 'issue', 'Names may hold digits', '--on', pet, '--when', 'a name is R2'); must(repo, 'decide', 'names-may-hold-digits', '--declined', '--because', 'Some pets are called that'); must(repo, 'finish');
  repo.switchTo('main'); repo.mergeFrom('longer-names'); repo.switchTo('more', { create: true });
  edit(repo.contract, 'domain/pets.jsonld', '"maxLength": 60', '"maxLength": 80'); save(repo, 'Longer breeds');
  const s = state(repo);
  assert.deepEqual(s.earlier.map(e => e.id), ['review:longer-names/issue/names-may-hold-digits']); assert.equal(s.issues.length, 0);
  assert.match(must(repo), /Turned down before[\s\S]*Some pets are called that/);
});

test('two people can review at the same time', () => {
  const repo = changed(), other = Repo.init(dir('other'));
  fs.cpSync(repo.db, other.db, { recursive: true }); fs.cpSync(repo.contract, other.contract, { recursive: true });
  must(repo, 'start'); must(repo, 'issue', 'First', '--on', pet, '--when', 'a'); must(repo, 'finish');
  must(other, 'start'); must(other, 'verify', 'Second', '--on', pet, '--how', 'b'); must(other, 'finish');
  fs.cpSync(other.store.dir, repo.store.dir, { recursive: true }); repo.setRef('heads/other', other.head);
  assert.equal(repo.mergeFrom('other').result, 'merged');
  const s = state(repo);
  assert.deepEqual([s.passes.length, s.points.length, s.issues.length], [2, 1, 1]);
});

test('a review file holds reviews and nothing else', () => {
  const file = (...nodes) => Buffer.from(JSON.stringify({ '@graph': nodes })), at = { by: { name: 'Ada' }, at: 'now', on: {} };
  const bad = (name, why, ...nodes) => assert.throws(() => documents.parse(name, file(...nodes)), why);
  documents.parse('reviews/x.jsonld', file({ '@id': 'review:x/verify/a', '@type': 'ReviewPoint', verify: 'A', ...at }));
  bad('reviews/x.jsonld', /has @type "Entity"/, { '@id': 'petstore:Pet', '@type': 'Entity' });
  bad('reviews/x.jsonld', /must be called review:x\/verify/, { '@id': 'review:y/verify/a', '@type': 'ReviewPoint', verify: 'A', ...at });
  bad('reviews/x.jsonld', /does not take "ran"/, { '@id': 'review:x/verify/a', '@type': 'ReviewPoint', verify: 'A', ran: 1, ...at });
  bad('reviews/x.jsonld', /plain text/, { '@id': 'review:x/verify/a', '@type': 'ReviewPoint', verify: 'A\u202e', ...at });
  bad('reviews/x.jsonld', /plain text/, { '@id': 'review:x/verify/a', '@type': 'ReviewPoint', verify: '\u001b[2J', ...at });
  bad('reviews/x/y.jsonld', /one file per change/);
  bad('domain/x.jsonld', /belongs in reviews/, { '@id': 'review:x', '@type': 'Review', branch: 'x' });
  assert.throws(() => documents.parse('reviews/x.md', Buffer.from('hi')), /one file per change/);
  assert.throws(() => documents.parse('reviews/x.feature', Buffer.from('Feature: x\n')), /one file per change/);
});
