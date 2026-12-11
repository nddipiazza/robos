'use strict';
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { source, detectClones, SCRIPT } = require('../lib/source.cjs');

const temp = () => fs.mkdtempSync(path.join(os.tmpdir(), 'robos-am-source-'));
function fakeClone(dir) {
  fs.mkdirSync(path.join(dir, 'packages'), { recursive: true });
  fs.mkdirSync(path.dirname(path.join(dir, SCRIPT)), { recursive: true });
  fs.writeFileSync(path.join(dir, SCRIPT), '');
  return dir;
}

test('finds RobOS clones and worktrees in the usual folders, and nothing else', () => {
  const home = temp();
  fakeClone(path.join(home, 'source/robos')); fakeClone(path.join(home, 'source/robos-source-apps'));
  fs.mkdirSync(path.join(home, 'source/robos-notes')); fakeClone(path.join(home, 'source/other'));
  assert.deepStrictEqual(detectClones(home), [path.join(home, 'source/robos'), path.join(home, 'source/robos-source-apps')]);
});

test('runs the clone\'s script to list, add, remove and refresh *FS entries', async () => {
  const home = temp(), root = temp(), clone = fakeClone(path.join(home, 'source/robos-source-apps')), calls = [];
  const shortcuts = new Set(['pass-manager']);
  const run = async (node, args, cwd) => {
    calls.push([node, path.relative(clone, args[0]).split(path.sep).join('/'), ...args.slice(1), cwd === clone]);
    const [command, ...ids] = args.slice(1);
    if (command === 'list') return JSON.stringify({ apps: ['pass-manager', 'dev-central'].map(id => ({ id, shortcut: shortcuts.has(id) })) });
    for (const id of ids) command === 'install' ? shortcuts.add(id) : shortcuts.delete(id);
    return '';
  };
  const fs_ = source({ root, home, run, findNode: async () => '/usr/bin/node' });
  const before = await fs_.state();
  assert.strictEqual(before.clone, null); assert.deepStrictEqual(before.candidates, [clone]);
  await assert.rejects(fs_.set(['dev-central'], true), /Choose your RobOS clone/);
  assert.throws(() => fs_.use(home), /not a RobOS clone/);
  fs_.use(clone);
  assert.deepStrictEqual(JSON.parse(fs.readFileSync(path.join(root, 'source.json'), 'utf8')), { clone });
  await fs_.set(['dev-central'], true);
  assert.deepStrictEqual((await fs_.state()).apps.map(app => app.shortcut), [true, true]);
  await fs_.set(['pass-manager'], false);
  await fs_.refresh();
  assert.deepStrictEqual(calls.filter(call => call[2] !== 'list'), [
    ['/usr/bin/node', SCRIPT, 'install', 'dev-central', true],
    ['/usr/bin/node', SCRIPT, 'remove', 'pass-manager', true],
    ['/usr/bin/node', SCRIPT, 'install', 'dev-central', true]]);
  assert.throws(() => fs_.set(['../etc'], true), /Select apps/);
  // A new App Manager process remembers the clone.
  assert.strictEqual((await source({ root, home, run, findNode: async () => '/usr/bin/node' }).state()).clone, clone);
});

test('explains that Node.js is needed when none can be found', async () => {
  const home = temp(), root = temp(), clone = fakeClone(path.join(home, 'robos'));
  const fs_ = source({ root, home, run: async () => '', findNode: async () => null });
  fs_.use(clone);
  assert.match((await fs_.state()).error, /needs Node\.js/);
});
