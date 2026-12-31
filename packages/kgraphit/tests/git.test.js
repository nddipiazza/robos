'use strict';
// Clause merges in an ordinary Git repository, through Git itself.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { dir, edit, PETSTORE } = require('./helpers');
const { parse } = require('../lib/core/documents');
const { mergeText, diffText, RULES } = require('../lib/git');

const BIN = path.join(__dirname, '..', 'bin', 'kgraphit.js');
const PETS = 'domain/pets.jsonld', ORDERING = 'specs/ordering.feature';
const read = file => fs.readFileSync(path.join(PETSTORE, file), 'utf8').replace(/\r\n/g, '\n');
const merge = (file, base, ours, theirs, marks) => mergeText(file, Buffer.from(base), Buffer.from(ours), Buffer.from(theirs), marks);
const swap = (text, from, to) => { assert.ok(text.includes(from), from); return text.replace(from, () => to); };
/** What is left when somebody takes one side of every conflict. */
const pick = (text, side) => text.replace(/^<{7} .*\n([\s\S]*?)^={7}\n([\s\S]*?)^>{7} .*\n/gm, (_, a, b) => (side === 'ours' ? a : b));

/** A Git repository in a folder with a space, with the petstore in a subfolder of it. */
function gitRepo({ setup = true } = {}) {
  const root = path.join(dir('git'), 'my work'), contract = path.join(root, 'shop', '.kgraph');
  fs.cpSync(PETSTORE, contract, { recursive: true });
  const env = { ...process.env, GIT_CONFIG_GLOBAL: path.join(root, '..', 'none'), GIT_CONFIG_NOSYSTEM: '1', GIT_EDITOR: 'true', NO_COLOR: '1' };
  const call = (cmd, args) => { const r = spawnSync(cmd, args, { cwd: root, env, encoding: 'utf8' }); return { code: r.status, out: r.stdout + r.stderr }; };
  const tryGit = (...args) => call('git', args), git = (...args) => { const r = tryGit(...args); assert.equal(r.code, 0, `git ${args.join(' ')}\n${r.out}`); return r.out; };
  const kgraphit = (...args) => { const r = call(process.execPath, [BIN, ...args]); assert.equal(r.code, 0, r.out); return r.out; };
  git('init', '-q', '-b', 'main');
  for (const [k, v] of [['user.name', 'Ada'], ['user.email', 'ada@example.com'], ['core.autocrlf', 'false']]) git('config', k, v);
  if (setup) kgraphit('git', 'setup');
  const save = message => { git('add', '-A'); git('commit', '-qm', message); };
  save('Start');
  const branch = (name, change, from = 'main') => { git('switch', '-q', from); git('switch', '-qc', name); change(contract); save(name); };
  return { root, contract, git, tryGit, kgraphit, branch, save, file: f => fs.readFileSync(path.join(contract, f), 'utf8') };
}
const scenario = (name, base) => fs.appendFileSync(path.join(base, ORDERING), `\n  Scenario: ${name}\n    Then the result "status" is "placed"\n`);

test('two scenarios added in the same place merge in Git, however the changes meet', () => {
  const plain = gitRepo({ setup: false });
  for (const w of ['One', 'Two']) plain.branch(w, base => scenario(w, base));
  assert.match(plain.tryGit('merge', 'One').out, /CONFLICT/, 'Git alone cannot do this, or the test shows nothing');

  const r = gitRepo();
  for (const w of ['One', 'Two']) r.branch(w, base => scenario(w, base));
  for (const [verb, ...args] of [['merge', '--no-edit', 'One'], ['rebase', 'One'], ['cherry-pick', 'One']]) {
    r.git('switch', '-q', 'Two'); r.git('switch', '-qc', `with-${verb}`);
    r.git(verb, ...args);
    const names = parse(ORDERING, Buffer.from(r.file(ORDERING))).clauses.map(k => k.id);
    assert.ok(names.includes('spec:ordering/one') && names.includes('spec:ordering/two'), verb);
  }
  r.git('switch', '-q', 'Two'); scenario('Three', r.contract); r.git('stash'); r.git('switch', '-q', 'One'); r.git('stash', 'pop');
  assert.match(r.file(ORDERING), /Scenario: One[\s\S]*Scenario: Three|Scenario: Three[\s\S]*Scenario: One/);
  assert.doesNotMatch(r.file(ORDERING), /Scenario: Two$|<<<</m);
  r.save('Three'); r.git('revert', '--no-edit', 'HEAD~1');
  assert.match(r.file(ORDERING), /Scenario: Three/); assert.doesNotMatch(r.file(ORDERING), /Scenario: One/);
});

test('a clause that both sides changed stops the merge, and only that clause is marked', () => {
  const r = gitRepo();
  r.branch('names', base => { edit(base, PETS, '"maxLength": 40', '"maxLength": 50'); edit(base, PETS, '"dog", "cat"', '"cat", "dog"'); });
  r.branch('breeds', base => edit(base, PETS, '"maxLength": 60', '"maxLength": 80'));
  const { code, out } = r.tryGit('merge', 'names');
  assert.equal(code, 1);
  assert.match(out, /! petstore:Pet\n {2}HEAD:\n {4}fields\[breed\]\.maxLength\n {4}- 60\n {4}\+ 80\n {2}names:\n {4}fields\[name\]\.maxLength\n {4}- 40\n {4}\+ 50/);
  assert.match(r.git('status', '--short'), /^UU shop\/\.kgraph\/domain\/pets\.jsonld/m);
  const text = r.file(PETS);
  assert.equal(text.match(/^<{7} HEAD$/gm).length, 1);
  assert.match(text, /^>{7} names$/m);
  assert.match(text, /\["cat", "dog"/, 'the other clause is merged');
  assert.throws(() => parse(PETS, Buffer.from(text)), /a merge left a conflict here/);
  assert.match(r.git('diff'), /\+\+<{7} HEAD/);
  assert.doesNotMatch(r.git('diff'), /## /, 'a file with markers is compared as it is');
  for (const [side, name, breed] of [['ours', 40, 80], ['theirs', 50, 60]]) {
    const { fields } = JSON.parse(pick(text, side))['@graph'].find(n => n['@id'] === 'petstore:Pet');
    assert.deepEqual(['name', 'breed'].map(f => fields.find(x => x.name === f).maxLength), [name, breed]);
  }
});

test('one side deletes a clause and the other changes it: either choice is a valid file', () => {
  const base = read(PETS), json = JSON.parse(base);
  const without = id => JSON.stringify({ ...json, '@graph': json['@graph'].filter(n => n['@id'] !== id) });
  for (const [id, from, to] of [['petstore:PetLifecycle', '"name": "release"', '"name": "free"'], ['petstore:Species', '"rabbit"', '"bunny"'], ['petstore:Pet', '"maxLength": 40', '"maxLength": 50']]) {
    const changed = swap(base, from, to);
    for (const [ours, theirs, gone] of [[without(id), changed, 'ours'], [changed, without(id), 'theirs']]) {
      const { text, conflicts } = merge(PETS, base, ours, theirs);
      assert.deepEqual(conflicts.map(x => x.id), [id]);
      for (const side of ['ours', 'theirs']) assert.equal(JSON.parse(pick(text, side))['@graph'].some(n => n['@id'] === id), side !== gone, `${id}, ${side}`);
    }
  }
});

test('interfaces, headings and files without a graph are marked as well', () => {
  const wit = read('contracts/pets.wit'), a = merge('contracts/pets.wit', wit, swap(wit, 'How many pets are in each state', 'Ours'), swap(wit, 'How many pets are in each state', 'Theirs'));
  assert.match(a.text, /^<{7} ours\n.*Ours.*\n={7}\n.*Theirs.*\n>{7} theirs$/m);
  assert.equal(pick(a.text, 'ours'), swap(wit, 'How many pets are in each state', 'Ours'));
  const feature = read(ORDERING), b = merge(ORDERING, feature, swap(feature, 'An order holds', 'Every order holds'), swap(feature, 'An order holds', 'One order holds'));
  assert.equal(pick(b.text, 'theirs'), swap(feature, 'An order holds', 'One order holds'));
  const head = read(PETS), x = merge(PETS, head, swap(head, '../context.jsonld', '../a.jsonld'), swap(head, '../context.jsonld', '../b.jsonld'));
  assert.deepEqual(['ours', 'theirs'].map(s => JSON.parse(pick(x.text, s))['@context']), ['../a.jsonld', '../b.jsonld']);
  const pack = JSON.stringify({ '@id': 'petstore:package', name: 'a' }), y = merge('package.jsonld', pack, pack.replace('"a"', '"b"'), pack.replace('"a"', '"c"'));
  assert.deepEqual(['ours', 'theirs'].map(s => JSON.parse(pick(y.text, s)).name), ['b', 'c']);
});

test('conflicts follow the style and the line endings that are in use', () => {
  const base = read(PETS), ours = swap(base, '"maxLength": 40', '"maxLength": 50'), theirs = swap(base, '"maxLength": 40', '"maxLength": 30');
  assert.match(merge(PETS, base, ours, theirs, { base: 'before', size: 9 }).text, /^<{9} ours\n.*50.*\n\|{9} before\n.*40.*\n={9}\n.*30.*\n>{9} theirs$/m);
  const { text } = merge(PETS, base, ours.replace(/\n/g, '\r\n'), swap(base, '"rabbit"', '"bunny"'));
  assert.ok(text.includes('"bunny"') && text.includes('"maxLength": 50'));
  assert.equal(text.match(/\n/g).length, text.match(/\r\n/g).length);
});

test('a file that both sides added merges, and one that cannot be read is left to Git', () => {
  const r = gitRepo(), at = base => path.join(base, 'specs/extra.feature');
  r.branch('a', base => fs.writeFileSync(at(base), 'Feature: Extra\n\n  Scenario: A\n    Then it succeeds\n'));
  r.branch('b', base => fs.writeFileSync(at(base), 'Feature: Extra\n\n  Scenario: B\n    Then it succeeds\n'));
  r.git('merge', '--no-edit', 'a');
  assert.match(r.file('specs/extra.feature'), /Scenario: A[\s\S]*Scenario: B|Scenario: B[\s\S]*Scenario: A/);

  r.branch('broken', base => edit(base, PETS, '"@graph": [', '"@graph": [,'));
  r.branch('fine', base => edit(base, PETS, '"to": "sold"', '"to":  "sold"'));
  const out = r.git('merge', '--no-edit', 'broken');
  assert.match(out, /their version cannot be read: invalid JSON[\s\S]*Merging by line instead: shop\/\.kgraph\/domain\/pets\.jsonld/);
  assert.match(r.file(PETS), /"@graph": \[,[\s\S]*"to": {2}"sold"/, 'Git merged the lines');
  r.branch('worse', base => edit(base, PETS, '"to": "sold"', '"to": "gone",'));
  assert.equal(r.tryGit('merge', 'fine').code, 1);
  assert.match(r.file(PETS), /^<{7} HEAD$[\s\S]*^>{7} fine$/m, 'and names the branches');
});

test('branches that merged each other before can merge again', () => {
  const r = gitRepo(), limit = n => base => fs.writeFileSync(path.join(base, PETS), fs.readFileSync(path.join(base, PETS), 'utf8').replace(/("name": "name".*"maxLength": )\d+/, `$1${n}`));
  r.branch('x', limit(50)); r.branch('y', limit(30)); r.git('tag', 'x1', 'x'); r.git('tag', 'y1', 'y');
  for (const [on, other, value] of [['x', 'y1', 50], ['y', 'x1', 30]]) {
    r.git('switch', '-q', on);
    assert.equal(r.tryGit('merge', other).code, 1);
    fs.writeFileSync(path.join(r.contract, PETS), pick(r.file(PETS), 'ours')); r.save(`keep ${value}`);
  }
  // Now there are two common versions, and Git merges those first.
  const { code, out } = r.tryGit('merge', 'x');
  assert.equal(code, 1, out);
  assert.doesNotMatch(out, /Merging by line/);
  assert.deepEqual(['ours', 'theirs'].map(s => pick(r.file(PETS), s).match(/"name": "name".*"maxLength": (\d+)/)[1]), ['30', '50']);
});

test('git diff shows clauses, and layout is no difference', () => {
  const r = gitRepo(), at = path.join(r.contract, PETS), json = JSON.parse(read(PETS));
  json['@graph'].reverse();
  fs.writeFileSync(at, JSON.stringify(json, null, 4));
  assert.equal(r.git('diff'), '');
  fs.writeFileSync(at, swap(JSON.stringify(json, null, 4), '"maxLength": 40', '"maxLength": 50'));
  const out = r.git('diff');
  assert.match(out, /^@@ .* @@ petstore:Pet$/m);
  assert.deepEqual(out.split('\n').filter(l => /^[-+] /.test(l)).map(l => l.match(/\d+/)[0]), ['40', '50']);
  assert.equal(diffText('x.jsonld', Buffer.from('{ broken')), '{ broken');
  assert.match(diffText('/tmp/Ab12_ordering.feature', Buffer.from(read(ORDERING))), /^## heading\nFeature: Ordering[\s\S]*^## cancelling-frees-the-pet\nScenario:/m);
});

test('setup keeps what is there, can run twice, and can be undone', () => {
  const r = gitRepo({ setup: false }), at = path.join(r.root, '.gitattributes');
  fs.writeFileSync(at, '*.png binary');
  r.kgraphit('git', 'setup');
  assert.equal(fs.readFileSync(at, 'utf8'), `*.png binary\n${RULES.join('\n')}\n`);
  assert.match(r.kgraphit('git', 'setup'), /had the rules already/);
  assert.equal(fs.readFileSync(at, 'utf8').split('\n').length, 5);
  assert.match(r.git('check-attr', 'merge', 'shop/.kgraph/package.jsonld', '.kgraph/a/b/c.wit', 'shop/other.jsonld', 'shop/.kgraph/README.md'), /package\.jsonld: merge: kgraphit\n.*c\.wit: merge: kgraphit\n.*other\.jsonld: merge: unspecified\n.*README\.md: merge: unspecified/);
  r.kgraphit('git', 'setup', '--undo'); r.kgraphit('git', 'setup', '--undo');
  assert.equal(fs.readFileSync(at, 'utf8').trim(), '*.png binary');
  assert.equal(r.tryGit('config', '--local', '--get-regexp', 'kgraphit').code, 1);
});
