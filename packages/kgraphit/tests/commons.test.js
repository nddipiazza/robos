'use strict';
const { test, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { dir, edit, petstoreCopy, readContract, PETSTORE } = require('./helpers');
const commons = require('../lib/graph/commons');
const registry = require('../lib/commons/registry');
const { analyze } = require('../lib/build/targets');
const { VOCABULARY } = require('../lib/graph/gherkin');

process.env.KGRAPHIT_COMMONS = '';
const all = () => commons.list().map(commons.find);
const BIN = path.join(__dirname, '..', 'bin', 'kgbuild.js');
const servers = []; after(() => servers.forEach(s => s.close()));
async function serve(folder) {
  const server = http.createServer((q, r) => { const f = path.join(folder, q.url); if (!fs.existsSync(f)) { r.writeHead(404); return r.end(); } return r.end(fs.readFileSync(f)); });
  await new Promise(r => server.listen(0, '127.0.0.1', r)); servers.push(server);
  return `http://127.0.0.1:${server.address().port}`;
}
/** A catalog with a skill that is not in the package. */
function shelf(change = s => s) {
  const at = dir('shelf'), to = path.join(at, 'shout', '1.0.0'), skill = { '@id': 'commons:shout', '@type': 'Skill', alias: 'shout', description: 'Says the same thing, only louder.', functions: { loud: { doc: 'The text in capitals.', params: ['string'], result: 'string', examples: [[['a'], 'A'], [['Bc'], 'BC'], [[''], ''], [['é'], 'É']] } } };
  fs.mkdirSync(to, { recursive: true });
  const code = change('export const loud = text => text.toUpperCase();\n');
  fs.writeFileSync(path.join(to, 'skill.json'), JSON.stringify(skill)); fs.writeFileSync(path.join(to, 'js.mjs'), code);
  const s = commons.read('commons:shout@1.0.0', to);
  fs.writeFileSync(path.join(at, 'index.json'), JSON.stringify({ format: 1, skills: [{ ref: s.ref, digest: s.digest, alias: s.alias, description: skill.description, functions: skill.functions }] }));
  return at;
}

test('every skill passes the gate, and no two do the same', async () => {
  for (const s of all()) assert.deepEqual(await registry.gate(s.ref, s.dir, { others: all() }), [], s.ref);
});

test('the gate refuses what a contract could not rely on', async () => {
  const attempt = async (code, change = x => x) => {
    const at = path.join(dir('gate'), 'percent', '1.0.0'); fs.mkdirSync(at, { recursive: true });
    const s = structuredClone(commons.find('commons:percent@1.0.0').contract); delete s.functions.off; change(s);
    fs.writeFileSync(path.join(at, 'skill.json'), JSON.stringify(s)); fs.writeFileSync(path.join(at, 'js.mjs'), code);
    return (await registry.gate('commons:percent@1.0.0', at)).join('\n');
  };
  const good = 'export const of = (a, p) => Math.floor((a * p + 50) / 100);';
  assert.equal(await attempt(good), '');
  assert.match(await attempt('export const of = (a, p) => Math.floor(a * p / 100);'), /of\(999, 50\) gave 499, promised 500/);
  assert.match(await attempt("import fs from 'node:fs'; export const of = () => 1;"), /uses "import"/);
  assert.match(await attempt('export const of = (a, p) => Date.now() && Math.floor((a * p + 50) / 100);'), /may not use Date.now/);
  assert.match(await attempt('export const of = (a, p) => new Date() && 1;'), /may not use the current time/);
  assert.match(await attempt(`let n = 0; ${good.replace('=> ', '=> n++ + ')}`), /different answer each time|gave/);
  assert.match(await attempt(`${good} export const extra = 1;`), /exports extra, of|exports of, extra/);
  assert.match(await attempt('export const of = () => { for (;;); };'), /longer than/);
  assert.match(await attempt(good, s => { s.functions.of.examples.length = 2; }), /needs at least 4/);
  assert.match(await attempt(good, s => { s.functions.of.result = 'cash'; }), /unknown type/);
});

test('a second skill that keeps the same promises is turned away', async () => {
  const at = path.join(dir('twin'), 'tip', '1.0.0'); fs.cpSync(commons.find('commons:percent@1.0.0').dir, at, { recursive: true });
  edit(at, 'skill.json', '"commons:percent"', '"commons:tip"');
  assert.match((await registry.gate('commons:tip@1.0.0', at, { others: all() })).join(), /commons:percent@1.0.0 already does this/);
});

test('plain words find the right tool', async () => {
  for (const [words, name] of [['search with typos', 'fuzzy-match'], ['ten percent off a price', 'percent'], ['days between two dates', 'calendar'], ['hide an email address', 'privacy'], ['distance in kilometers', 'geo-distance'], ['check phone numbers', 'phone-number'], ['web address from a title', 'slug']]) {
    assert.equal((await registry.search(words)).hits[0]?.ref.slice(8).split('@')[0], name, words);
  }
});

test('a contract that links a public skill fetches it once, by digest', async () => {
  const source = await serve(shelf()), contract = petstoreCopy();
  edit(contract, 'wiring/assembly.jsonld', '"commons:text-search@1.0.0"', '"commons:text-search@1.0.0", "commons:shout@1.0.0"');
  process.env.KGRAPHIT_COMMONS = source;
  assert.equal((await registry.search('louder')).hits[0].ref, 'commons:shout@1.0.0');
  assert.deepEqual(await registry.ensure(readContract(contract)), ['commons:shout@1.0.0']);
  assert.deepEqual(await registry.ensure(readContract(contract)), []);
  assert.ok(analyze(readContract(contract)).issues.every(i => !/not on this machine/.test(i.message)));
  fs.rmSync(commons.installed(), { recursive: true });
  await assert.rejects(registry.fetchSkill('commons:shout@1.0.0', 'f'.repeat(64)), /not the one kgraph.lock pins/);
  process.env.KGRAPHIT_COMMONS = shelf(c => c); fs.appendFileSync(path.join(process.env.KGRAPHIT_COMMONS, 'shout', '1.0.0', 'js.mjs'), '// changed');
  await assert.rejects(registry.fetchSkill('commons:shout@1.0.0'), /not the one the catalog lists/);
  process.env.KGRAPHIT_COMMONS = shelf(() => 'export const loud = text => text;\n');
  await assert.rejects(registry.fetchSkill('commons:shout@1.0.0'), /promised "A"/);
  process.env.KGRAPHIT_COMMONS = '';
  await assert.rejects(registry.fetchSkill('commons:shout@1.0.0'), /could not be fetched/);
});

test('adding a skill links it, pins it and leaves the rest alone', () => {
  const root = dir('add'); fs.cpSync(PETSTORE, path.join(root, '.kgraph'), { recursive: true });
  const run = (...a) => execFileSync(process.execPath, [BIN, 'commons', ...a], { cwd: root, encoding: 'utf8' });
  assert.match(run('add', 'percent', '--to', 'petstore:module/orders'), /Linked.*commons:percent@1\.0\.0/);
  const files = readContract(path.join(root, '.kgraph')), { ok, issues } = analyze(files);
  assert.ok(ok, JSON.stringify(issues));
  assert.equal(files.get('kgraph.lock').clauses[0].body.commons['commons:percent@1.0.0'], commons.find('commons:percent@1.0.0').digest);
  assert.throws(() => run('add', 'percent'), /Say which module/);
});

test('a published catalog can be used as it is', async () => {
  const to = dir('catalog'); await registry.writeCatalog(to);
  const index = JSON.parse(fs.readFileSync(path.join(to, 'index.json'), 'utf8'));
  for (const e of index.skills) { const [name, version] = e.ref.slice(8).split('@'); assert.equal(commons.read(e.ref, path.join(to, name, version)).digest, e.digest); }
});

test('the agent skills list exactly what the compiler accepts', () => {
  const text = n => fs.readFileSync(path.join(__dirname, '..', '..', '..', 'plugins', 'robos', 'skills', `kgraphit-${n}`, 'SKILL.md'), 'utf8');
  const source = f => fs.readFileSync(path.join(__dirname, '..', 'lib', 'build', f), 'utf8');
  const first = p => p.replace(/^I (\w+) .*/, 'I $1').replace(/"[^"]*"/g, '"');
  for (const v of VOCABULARY) assert.ok(text('spec').includes(first(v).split('   ')[0].split('"')[0].trim()), v);
  for (const v of eval(source('behavior.js').match(/VERBS = (\[.*?\])/)[1])) assert.ok(text('operation').includes(`| \`${v}\` |`), v);
  const list = source('ui.js').split('const COMPONENTS = {')[1].split('\n  };')[0];
  const components = [...list.matchAll(/^ {4}([A-Z]\w+): \{/gm)].map(m => m[1]);
  assert.ok(components.length > 10);
  for (const c of components) assert.ok(text('screen').includes(`\`${c}\``), c);
  for (const t of Object.keys(require('../lib/graph/model').FIELD_TYPES)) assert.ok(text('entity').includes(`\`${t}\``), t);
});

test('the files for a new app, in an empty Git folder, make an app that builds', () => {
  const root = dir('start'), env = { ...process.env, KGRAPHIT_HOME: dir('home'), KGRAPHIT_CACHE: dir('cache'), NO_COLOR: '1' };
  const run = (tool, ...a) => execFileSync(process.execPath, [path.join(__dirname, '..', 'bin', `${tool}.js`), ...a], { cwd: root, env, encoding: 'utf8' });
  assert.match(run('kgraphit', 'skills'), /kgraphit-start for a new app/);
  const skill = fs.readFileSync(path.join(root, '.agents', 'skills', 'kgraphit-start', 'SKILL.md'), 'utf8').replace(/\r/g, '');
  const put = (name, text) => { fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true }); fs.writeFileSync(path.join(root, name), text); };
  const files = [...skill.matchAll(/^`(\.kgraph\/[^`]+)`.*\n\n```\w+\n([\s\S]*?)```$/gm)];
  assert.ok(files.length >= 8, 'the skill shows the files');
  for (const [, name, text] of files) put(name, text);
  const graph = (up, ...nodes) => JSON.stringify({ '@context': `${up}context.jsonld`, '@graph': nodes });
  put('.kgraph/behavior/tools.jsonld', graph('../',
    { '@id': 'shed:tools/find', '@type': 'Operation', implements: 'tools.find', steps: [{ id: 'all', find: 'shed:Tool', orderBy: ['name'], as: 'tools' }, { id: 'done', return: 'tools' }] },
    { '@id': 'shed:tools/lend', '@type': 'Operation', implements: 'tools.lend', steps: [{ id: 'load', load: 'shed:Tool', by: 'input.id', as: 'tool', else: 'not-found' }, { id: 'lend', transition: 'tool', via: 'lend', else: 'wrong-state' }, { id: 'done', return: 'tool' }] }));
  put('.kgraph/ui/screens/tools.jsonld', graph('../../', { '@id': 'shed:screen/tools', '@type': 'Screen', title: 'Tools', path: '/', data: [{ name: 'tools', query: 'tools.find' }],
    view: [{ is: 'Each', each: 'tools', as: 'tool', view: [{ is: 'Badge', value: 'tool.status' }, { is: 'Button', label: 'Borrow {tool.name}', do: [{ run: 'tools.lend', with: { id: 'tool.id' } }] }], empty: [{ is: 'Text', text: 'The shed is empty.' }] }] }));
  put('.kgraph/specs/borrowing.feature', 'Feature: Borrowing\n\n  Scenario: Borrow a tool\n    Given I open "/"\n    When I press "Borrow Ladder"\n    Then I see "Lent out"\n');
  run('kgbuild', 'lock');
  assert.match(run('kgbuild', 'test'), /1 specs passed/);
});
