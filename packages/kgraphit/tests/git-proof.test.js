'use strict';
// Receipts and reviews in ordinary Git repositories, pushed to a server that checks them in a hook.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { dir, PETSTORE } = require('./helpers');

const bin = name => path.join(__dirname, '..', 'bin', `${name}.js`);
const PETS = 'domain/pets.jsonld';
const HOSTS = path.join(__dirname, '..', 'examples', 'git-hosts');
const q = s => `'${s.replaceAll('\\', '/')}'`;

/** A server that guards main, and people who each have a clone and a key. The petstore is in shop/. */
function team({ flags = '' } = {}) {
  const top = path.join(dir('proof'), 'our team'), hub = path.join(top, 'hub.git'), cache = path.join(top, 'cache');
  fs.mkdirSync(top, { recursive: true });
  const base = { ...process.env, GIT_CONFIG_GLOBAL: path.join(top, 'none'), GIT_CONFIG_NOSYSTEM: '1', GIT_EDITOR: 'true', NO_COLOR: '1', KGRAPHIT_CACHE: cache };
  const call = (cwd, env, cmd, args) => { const r = spawnSync(cmd, args, { cwd, env, encoding: 'utf8' }); return { code: r.status, out: r.stdout + r.stderr }; };
  assert.equal(call(top, base, 'git', ['init', '-q', '--bare', '-b', 'main', hub]).code, 0);
  const person = name => {
    const root = path.join(top, name), shop = path.join(root, 'shop'), env = { ...base, KGRAPHIT_HOME: path.join(top, `${name}-home`) };
    const ok = r => { assert.equal(r.code, 0, r.out); return r.out; };
    const p = {
      name, root, shop, contract: path.join(shop, '.kgraph'),
      tryGit: (...a) => call(root, env, 'git', a), git: (...a) => ok(call(root, env, 'git', a)),
      try: (...a) => call(shop, env, process.execPath, [bin('kgraphit'), ...a]), kgraphit: (...a) => ok(p.try(...a)),
      build: (...a) => ok(call(shop, env, process.execPath, [bin('kgbuild'), ...a])),
      save: m => { p.git('add', '-A'); p.git('commit', '-qm', m); },
      branch: n => { p.git('fetch', '-q'); p.git('switch', '-q', '--no-track', '-c', n, 'origin/main'); },
      longer: n => { const f = path.join(p.contract, ...PETS.split('/')), t = fs.readFileSync(f, 'utf8'); fs.writeFileSync(f, t.replace(/"maxLength": \d+/, `"maxLength": ${n}`)); },
      land: () => p.tryGit('push', '-q', 'origin', 'HEAD:main'),
      proofs: () => fs.readdirSync(path.join(p.contract, '.proof')).filter(f => f !== 'signers.json'),
    };
    ok(call(top, env, 'git', ['clone', '-q', hub, root]));
    for (const [k, v] of [['user.name', name], ['user.email', `${name.toLowerCase()}@example.com`], ['core.autocrlf', 'false']]) p.git('config', k, v);
    return p;
  };
  const ada = person('Ada');
  fs.cpSync(PETSTORE, ada.contract, { recursive: true });
  fs.writeFileSync(path.join(ada.root, '.gitignore'), 'kgraphit-out/\n');
  ada.git('switch', '-qc', 'main');
  ada.kgraphit('git', 'trust'); ada.save('Start'); ada.git('push', '-q', '-u', 'origin', 'main');
  const tool = path.join(top, 'kgraphit'), hook = fs.readFileSync(path.join(HOSTS, 'pre-receive'), 'utf8').replace(/\r\n/g, '\n');
  fs.writeFileSync(tool, `#!/bin/sh\nexec ${q(process.execPath)} ${q(bin('kgraphit'))} "$@"\n`, { mode: 0o755 });
  fs.writeFileSync(path.join(hub, 'hooks', 'pre-receive'), hook.replace('--against "$old"', `--against "$old" ${flags}`).replace('#!/bin/sh\n', `#!/bin/sh\nKGRAPHIT=${q(tool)}\n`), { mode: 0o755 });
  return { ada, person, top, hub, call, base };
}

test('a Git server takes a change only with a receipt from somebody it trusts', () => {
  const { ada, person } = team();
  ada.branch('names'); ada.longer(50); ada.save('Longer names');
  let r = ada.land();
  assert.notEqual(r.code, 0); assert.match(r.out, /shop\/\.kgraph\s+No receipt for this contract/);

  assert.match(ada.build('test'), /Receipt .* is proven and signed\. Commit \.kgraph\/\.proof\/[0-9a-f]{20}\.json/);
  const [first] = ada.proofs();
  ada.save('Proof');
  const again = ada.build('test');
  assert.match(again, /Receipt/); assert.equal(ada.git('status', '--porcelain'), '', 'testing again changes nothing');

  // A second try on the same branch replaces the receipt instead of piling up.
  ada.longer(60); ada.build('test');
  assert.equal(ada.proofs().length, 1); assert.notEqual(ada.proofs()[0], first);
  ada.save('Even longer names');
  r = ada.land(); assert.equal(r.code, 0, r.out); assert.match(r.out, /Proven by Ada: \d+ scenarios/);

  // Somebody the server does not know can test and sign, but it does not count.
  const eve = person('Eve');
  eve.branch('more'); eve.longer(70);
  assert.match(eve.build('test'), /does not count yet/);
  assert.equal(eve.proofs().length, 2, 'receipts of landed changes stay');
  eve.save('More');
  r = eve.land(); assert.notEqual(r.code, 0); assert.match(r.out, /not signed by a current member/);

  // Files next to the contract are not its business.
  ada.branch('readme'); fs.writeFileSync(path.join(ada.root, 'README.md'), 'Hello\n'); ada.save('Readme');
  r = ada.land(); assert.equal(r.code, 0, r.out); assert.match(r.out, /The contract is the same/);
});

test('nobody can put themselves on the list of signers', () => {
  const { ada, person } = team(), eve = person('Eve'), list = p => path.join(p.contract, '.proof', 'signers.json');
  const asked = eve.try('git', 'trust');
  assert.notEqual(asked.code, 0); assert.match(asked.out, /Ask Ada to run this/);
  const key = asked.out.match(/--key (\S+)/)[1], original = fs.readFileSync(list(eve), 'utf8');
  const refused = (name, change, why) => { eve.branch(name); change(); eve.save(name); const r = eve.land(); assert.notEqual(r.code, 0, `${name}\n${r.out}`); assert.match(r.out, why, name); };

  // By hand, without touching the contract.
  const own = JSON.parse(original); own.signers.push({ name: 'Eve', key });
  refused('by-hand', () => fs.writeFileSync(list(eve), JSON.stringify(own)), /trusts Eve\. Somebody who is trusted already/);
  // With a list that Eve signed herself, by starting over.
  refused('start-over', () => { fs.rmSync(list(eve)); eve.kgraphit('git', 'trust'); }, /trusts Eve and no longer trusts Ada\. Somebody/);
  refused('remove', () => fs.rmSync(list(eve)), /removes the list of signers/);
  refused('no-contract', () => fs.rmSync(eve.contract, { recursive: true }), /The contract is gone/);
  refused('broken', () => fs.writeFileSync(list(eve), '{'), /must look like/);

  // Ada can add Eve, and then Eve's receipts count.
  ada.branch('eve'); ada.kgraphit('git', 'trust', '--name', 'Eve', '--key', key); ada.save('Trust Eve');
  let r = ada.land(); assert.equal(r.code, 0, r.out); assert.match(r.out, /trusts Eve, signed by Ada/);
  const withEve = (ada.git('fetch', '-q'), fs.readFileSync(list(ada), 'utf8'));
  eve.branch('names'); eve.longer(50); assert.doesNotMatch(eve.build('test'), /does not count/); eve.save('Longer names');
  r = eve.land(); assert.equal(r.code, 0, r.out); assert.match(r.out, /Proven by Eve/);

  // Once removed, the old list, which Ada did sign, does not let Eve back in.
  ada.branch('goodbye'); ada.kgraphit('git', 'trust', '--remove', 'Eve'); ada.save('Remove Eve');
  r = ada.land(); assert.equal(r.code, 0, r.out);
  refused('replay', () => fs.writeFileSync(list(eve), withEve), /trusts Eve\. Somebody who is trusted already/);
  // Nor by first putting back the text of an older list with the same names.
  refused('rewind', () => fs.writeFileSync(list(eve), original), /rewrites the list of signers\. Somebody/);
  refused('late', () => { eve.longer(80); eve.build('test'); }, /not signed by a current member/);
});

test('a receipt is for one contract, and for what will be on main', () => {
  const { ada } = team();
  ada.branch('names'); ada.longer(50); ada.build('test');
  ada.longer(51); ada.save('Changed after the test');
  let r = ada.land(); assert.notEqual(r.code, 0); assert.match(r.out, /No receipt for this contract/);
  // Renaming the receipt does not help.
  ada.kgraphit('check');
  const old = ada.proofs()[0], from = path.join(ada.contract, '.proof', old), text = fs.readFileSync(from, 'utf8');
  ada.build('test'); const now = ada.proofs()[0];
  assert.notEqual(now, old);
  fs.writeFileSync(path.join(ada.contract, '.proof', now), text); ada.save('Another receipt under this name');
  r = ada.land(); assert.notEqual(r.code, 0); assert.match(r.out, /The receipt is for another contract/);

  // Two changes that were each proven alone. The second has to be tested with the first.
  ada.branch('one'); ada.longer(52); ada.build('test'); ada.save('One');
  ada.branch('two'); fs.appendFileSync(path.join(ada.contract, 'specs/ordering.feature'), '\n  Scenario: Nobody orders a pet that is not there\n    When I call "orders.place"\n      | petId    | nope            |\n      | customer | Ada             |\n      | email    | ada@example.com |\n    Then it fails with "pet-not-found"\n');
  const tested = ada.build('test'); assert.match(tested, /Receipt/); ada.save('Two');
  ada.git('push', '-q', 'origin', 'two');
  ada.git('switch', '-q', 'one'); r = ada.land(); assert.equal(r.code, 0, r.out);
  ada.git('switch', '-q', 'two');
  r = ada.try('git', 'verify', '--against', 'origin/main'); assert.notEqual(r.code, 0); assert.match(r.out, /has commits that this does not/);
  ada.git('merge', '-q', '--no-edit', 'origin/main');
  r = ada.land(); assert.notEqual(r.code, 0); assert.match(r.out, /No receipt/);
  ada.build('test'); ada.save('Proof'); r = ada.land(); assert.equal(r.code, 0, r.out);

  // A squash has the same content, so the same receipt holds.
  ada.branch('squash-me'); ada.longer(53); ada.save('a'); ada.longer(54); ada.build('test'); ada.save('b');
  ada.branch('squashed'); ada.git('merge', '-q', '--squash', 'squash-me'); ada.git('commit', '-qm', 'Squashed');
  r = ada.land(); assert.equal(r.code, 0, r.out);
});

test('a review in Git remembers what was found, and the server can wait for it', () => {
  const { ada, person, top } = team({ flags: '--review' });
  ada.branch('feature/long names'.replace(' ', '-')); ada.longer(50); ada.build('test'); ada.save('Longer names'); ada.git('push', '-q', 'origin', 'HEAD');
  let r = ada.land(); assert.notEqual(r.code, 0); assert.match(r.out, /Nobody has reviewed it/);

  ada.kgraphit('review', 'start', '--agent', 'model-a', '--prompt', 'Check the limits');
  ada.kgraphit('review', 'issue', 'The form stops at 40', '--on', 'petstore:Pet', '--when', 'a name has 45 letters; the form cuts it off');
  fs.writeFileSync(path.join(ada.root, 'notes.txt'), 'mine\n'); ada.git('add', 'notes.txt');
  assert.match(ada.kgraphit('review', 'finish'), /Committed as [0-9a-f]{10}\. Share it with: git push/);
  assert.equal(ada.git('status', '--porcelain').trim(), 'A  notes.txt', 'what was staged stays staged');
  assert.deepEqual(ada.git('show', '--name-only', '--format=').trim().split('\n'), ['shop/.kgraph/reviews/feature-long-names.jsonld']);
  ada.git('commit', '-qm', 'Notes'); ada.git('push', '-q', 'origin', 'HEAD');
  r = ada.land(); assert.notEqual(r.code, 0); assert.match(r.out, /The review is not finished\. .*1 issue to decide/);

  // The next reviewer has another clone and another agent, and sees what is known.
  const ben = person('Ben');
  ben.git('switch', '-q', 'feature/long-names');
  const known = ben.kgraphit('review');
  assert.match(known, /asked: Check the limits/); assert.match(known, /The form stops at 40/); assert.match(known, /raised by model-a for Ada/);
  ben.kgraphit('review', 'start', '--agent', 'model-b', '--prompt', 'Look again');
  r = ben.try('review', 'issue', 'Long names are cut', '--on', 'petstore:Pet', '--when', 'a long name');
  assert.notEqual(r.code, 0); assert.match(r.out, /have been discussed/);
  ben.kgraphit('review', 'decide', 'the-form-stops-at-40', '--declined', '--because', 'The form takes its limit from the same clause');
  ben.kgraphit('review', 'verify', 'Old names still fit', '--on', 'petstore:Pet', '--how', 'the limit only went up');
  ben.kgraphit('review', 'finish'); ben.git('push', '-q', 'origin', 'HEAD');

  // The review did not touch the proof, so Ada's receipt still counts.
  ada.git('pull', '-q', 'origin', 'feature/long-names');
  assert.match(ada.kgraphit('review'), /Finished/);
  r = ada.land(); assert.equal(r.code, 0, r.out); assert.match(r.out, /Proven by Ada/); assert.match(r.out, /every changed clause was looked at/);
  assert.ok(!fs.existsSync(path.join(ada.shop, '.kgraphit')), 'nothing of a native repository is left behind');
  assert.ok(fs.existsSync(top));
});

test('the commands that read a contract work on Git history', () => {
  const { ada } = team();
  ada.branch('names'); ada.longer(50);
  assert.match(ada.kgraphit('diff'), /petstore:Pet/);
  ada.git('add', '-A'); assert.match(ada.kgraphit('diff', '--staged'), /petstore:Pet/); ada.save('Longer names');
  assert.match(ada.kgraphit('diff', 'main', 'HEAD'), /maxLength[\s\S]*\+ 50/);
  assert.match(ada.kgraphit('log', 'petstore:Pet'), /Longer names[\s\S]*Start/);
  assert.match(ada.kgraphit('show', 'petstore:Pet'), /50/);
  assert.match(ada.kgraphit('semver', 'main', 'HEAD'), /minor|major|patch/i);
  assert.match(ada.build('affected', 'main'), /changed +\/\/domain:Pet/);
  ada.kgraphit('check'); ada.kgraphit('fmt');
  for (const c of [['status'], ['add', '.'], ['commit', '-m', 'x'], ['push']]) { const r = ada.try(...c); assert.notEqual(r.code, 0); assert.match(r.out, /so use git for this/); }
  const file = path.join(ada.contract, '.proof', 'signers.json');
  assert.equal(JSON.parse(fs.readFileSync(file, 'utf8')).signers[0].name, 'Ada');
});

test('the GitHub workflow judges a pull request with the commands it contains', () => {
  const { ada, hub, top, call, base } = team();
  call(hub, base, 'git', ['config', 'uploadpack.allowAnySHA1InWant', 'true']); // as GitHub does
  const yml = fs.readFileSync(path.join(HOSTS, 'github-check.yml'), 'utf8').replace(/\r\n/g, '\n');
  const script = yml.match(/ {8}run: \|\n((?: {10}.*\n)+)/)[1].replace(/^ {10}/gm, '').replace('.robos/packages/kgraphit/bin/kgraphit.js', bin('kgraphit').replaceAll('\\', '/'));
  const runner = path.join(top, 'runner');
  const judge = () => {
    fs.rmSync(runner, { recursive: true, force: true });
    assert.equal(call(top, base, 'git', ['clone', '-q', '-c', 'core.autocrlf=false', hub, runner]).code, 0);
    return call(runner, { ...base, HEAD: ada.git('rev-parse', 'HEAD').trim(), BASE: 'main' }, 'sh', ['-e', '-c', script]);
  };
  ada.branch('names'); ada.longer(50); ada.save('Longer names'); ada.git('push', '-q', 'origin', 'HEAD:refs/pull/1/head');
  let r = judge(); assert.equal(r.code, 1, r.out); assert.match(r.out, /No receipt/);
  ada.build('test'); ada.save('Proof'); ada.git('push', '-q', 'origin', 'HEAD:refs/pull/1/head');
  r = judge(); assert.equal(r.code, 0, r.out); assert.match(r.out, /Proven by Ada/);
});
