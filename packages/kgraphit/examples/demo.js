#!/usr/bin/env node
'use strict';
// Two people build a pet store together, using only the three command-line tools.
// Everything happens in a temporary folder. Run it with: npm run demo   (add --keep to look around afterwards)
const { spawn, spawnSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const keep = process.argv.includes('--keep');
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'kgraphit-demo-'));
const bin = tool => path.join(__dirname, '..', 'bin', `${tool}.js`);
const passwords = { ada: crypto.randomUUID(), grace: crypto.randomUUID() };
let where = root, who = 'ada', forge, origin;

const env = () => ({ ...process.env, NO_COLOR: '1', KGRAPHIT_HOME: path.join(root, `home-${who}`), KGRAPHIT_CACHE: path.join(root, `cache-${who}`), KGRAPHIT_PASSWORD: passwords[who], KGFORGE_PASSWORD: passwords[who] });
function run(line, { fails } = {}) {
  const [tool, ...args] = line.match(/"[^"]*"|\S+/g).map(a => a.replace(/^"|"$/g, ''));
  console.log(`\n${who}$ ${line.replaceAll(root, '...')}`);
  const r = spawnSync(process.execPath, [bin(tool), ...args], { cwd: where, env: env(), encoding: 'utf8', input: '' }), out = (r.stdout + r.stderr).trim();
  console.log(out.replaceAll(root, '...').split('\n').slice(0, 24).map(l => `  ${l}`).join('\n'));
  if (fails ? !(r.status !== 0 && fails.test(out)) : r.status !== 0) throw new Error(`"${line}" ${fails ? `should have failed with ${fails}` : `failed with ${r.status}`}`);
  return out;
}
const say = text => console.log(`\n\n# ${text}`);
const as = (person, dir) => { who = person; where = path.join(root, dir); };
function edit(file, from, to) {
  const at = path.join(where, '.kgraph', file), text = fs.readFileSync(at, 'utf8');
  if (!text.includes(from)) throw new Error(`${file} has no ${from}`);
  fs.writeFileSync(at, text.replace(from, () => to));
  console.log(`\n${who} edits .kgraph/${file}:  ${from}  ->  ${to}`);
}
const serve = port => new Promise((resolve, reject) => {
  forge = spawn(process.execPath, [bin('kgforge'), 'serve', '--port', String(port), '--data', path.join(root, 'forge')], { env: env() });
  forge.stdout.on('data', d => { const m = String(d).match(/http:\/\/\S+/); if (m) resolve(m[0].replace(/\/$/, '')); });
  forge.stderr.on('data', d => process.stderr.write(d));
  forge.on('exit', c => reject(new Error(`The forge stopped (${c})`)));
});
const stop = () => new Promise(r => { if (!forge || forge.exitCode !== null || forge.signalCode) return r(); forge.on('exit', r); forge.kill(); });

/** Fill in a form on the web pages as Ada, the way a browser would. */
let cookie;
async function submit(action, fields, page = action) {
  const post = (to, body) => fetch(origin + to, { method: 'POST', redirect: 'manual', headers: { cookie: cookie || '' }, body: new URLSearchParams(body) });
  cookie = (await post('/login', { user: 'ada', password: passwords.ada })).headers.get('set-cookie').split(';')[0];
  const csrf = (await (await fetch(origin + page, { headers: { cookie } })).text()).match(/name="csrf" value="([^"]+)"/)[1];
  const { status } = await post(action, { ...fields, csrf });
  console.log(`\nada, in the browser: ${action}  (${status})`);
  if (status !== 303) throw new Error(`${action} answered ${status}`);
}

async function story() {
  say('A forge, with two people on it');
  for (who of ['ada', 'grace']) run(`kgforge user add ${who} --data "${path.join(root, 'forge')}"`);
  origin = await serve(0);
  for (who of ['ada', 'grace']) { run(`kgraphit config user.name ${who}`); run(`kgraphit config user.email ${who}@example.com`); run(`kgraphit login ${origin} --user ${who}`); }

  say('Ada writes a contract. There is no source code in it');
  as('ada', '.');
  run('kgraphit init petstore');
  as('ada', 'petstore');
  fs.cpSync(path.join(__dirname, 'petstore', '.kgraph'), path.join(where, '.kgraph'), { recursive: true });
  run('kgraphit add .');
  run('kgraphit commit -m "Describe the petstore"');
  run(`kgraphit remote create ${origin}/ada/petstore`);
  run('kgraphit push', { fails: /proven/ });
  run('kgbuild test');
  run('kgraphit tag v1.0.0');
  run('kgraphit push --tags');

  say('Grace clones it and allows longer names, while Ada changes a color');
  as('grace', '.');
  run(`kgraphit clone ${origin}/ada/petstore grace`);
  as('grace', 'grace');
  run('kgraphit switch -c longer-names');
  edit('domain/pets.jsonld', '"maxLength": 40', '"maxLength": 50');
  run('kgraphit diff');
  run('kgbuild affected main');
  run('kgraphit commit -a -m "Allow longer names"');
  as('ada', 'petstore');
  edit('ui/app.jsonld', '#0b6a55', '#0b6b55');
  edit('domain/pets.jsonld', '"maxLength": 60', '"maxLength": 80');
  run('kgraphit commit -a -m "Greener, with longer breeds"');
  run('kgbuild test');
  run('kgraphit push');

  say('Both changed the Pet clause, so Grace decides what it should say');
  as('grace', 'grace');
  run('kgraphit fetch');
  run('kgraphit merge origin/main', { fails: /petstore:Pet/ });
  run('kgraphit commit -m "Merge"', { fails: /Unresolved/ });
  edit('domain/pets.jsonld', '"maxLength": 60', '"maxLength": 80');
  run('kgraphit resolve petstore:Pet --edited');
  run('kgraphit commit -m "Merge main: names 50, breeds 80"');
  run('kgbuild test');
  run('kgraphit semver');

  say('The forge restarts and has lost nothing. Grace is not a member yet, so she cannot push');
  const { port } = new URL(origin);
  await stop();
  await serve(port);
  run('kgraphit propose -t "Allow longer names"', { fails: /cannot push/ });

  say('Ada adds her on the web, and lands the proposal there');
  await submit('/ada/petstore/settings', { collaborators: 'grace', receipt: 'on' });
  run('kgraphit propose -t "Allow longer names"');

  say('Grace had an agent review it. What it was asked, checked and found is part of the change');
  as('grace', 'grace');
  run('kgraphit review start --agent "Some model" --prompt "Review this change. Look for names that no longer fit"');
  run('kgraphit review issue "Long names are cut on the cards" --on petstore:Pet --when "A name has 50 letters and the shop shows its card"');
  run('kgraphit review finish --summary "One issue"');
  run('kgraphit push');

  say('Ada runs another agent. It reads that review first, so it adds to it instead of starting over');
  as('ada', 'petstore');
  run('kgraphit fetch');
  run('kgraphit switch longer-names');
  run('kgraphit review');
  run('kgraphit review start --agent "Another model" --prompt "Review this change"');
  run('kgraphit review issue "Card names overflow" --on petstore:Pet --when "A name is very long"', { fails: /have been discussed/ });
  run('kgraphit review confirm long-names-are-cut-on-the-cards');
  run('kgraphit review decide long-names-are-cut-on-the-cards --declined --because "Names wrap onto a second line, so nothing is hidden"');
  run('kgraphit review verify "A name of 50 letters can be saved" --on petstore:Pet --how "The limit of the field is 50 and forms take theirs from it"');
  run('kgraphit review finish');
  run('kgraphit push');

  say('Nothing is left to look at, so Ada lands it');
  await submit('/ada/petstore/proposals/1/merge', {}, '/ada/petstore/proposals/1');
  run('kgraphit switch main');
  run('kgraphit pull');
  if (!/names 50, breeds 80/.test(run('kgraphit log'))) throw new Error('The proposal did not land');
}
story().then(() => console.log('\n\nEverything went as described.'), e => { console.error(`\n${e.message}`); process.exitCode = 1; }).finally(async () => {
  await stop();
  if (keep) console.log(`Files: ${root}`); else fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 });
});
