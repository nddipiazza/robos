// Step 1 of the film: use the real tools and the real app, and keep what they show.
//   node capture.mjs <folder>
// Needs playwright-core (NODE_PATH or a local install) and Chrome. Nothing here is mocked: every terminal line and
// every screen comes from a run in a temporary folder.
import { createRequire } from 'node:module';
import { spawn, spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const require = createRequire(import.meta.url), { chromium } = require('playwright-core');
const here = import.meta.dirname, out = path.resolve(process.argv[2]), root = fs.mkdtempSync(path.join(os.tmpdir(), 'kgraphit-film-'));
fs.mkdirSync(out, { recursive: true });
const bin = t => path.join(here, '..', '..', 'bin', `${t}.js`), pass = { ada: crypto.randomUUID(), grace: crypto.randomUUID() };
const data = { terminals: {}, boxes: {}, files: {} }, children = [];
let who = 'ada', cwd = root;
const env = () => ({ ...process.env, NO_COLOR: '1', KGRAPHIT_HOME: path.join(root, `home-${who}`), KGRAPHIT_CACHE: path.join(root, `cache-${who}`), KGRAPHIT_PASSWORD: pass[who], KGFORGE_PASSWORD: pass[who] });
function run(name, line, { fails } = {}) {
  const [tool, ...args] = line.match(/"[^"]*"|\S+/g).map(a => a.replace(/^"|"$/g, ''));
  const r = spawnSync(process.execPath, [bin(tool), ...args], { cwd, env: env(), encoding: 'utf8', input: '' }), text = (r.stdout + r.stderr).trimEnd().replaceAll(root, '~').replaceAll('\\', '/');
  if ((r.status !== 0) !== Boolean(fails)) throw new Error(`${line}\n${text}`);
  if (name) (data.terminals[name] ||= []).push({ who, line, out: text.split('\n') });
  return text;
}
const as = (person, dir) => { who = person; cwd = path.join(root, dir); };
function edit(file, from, to) {
  const at = path.join(cwd, '.kgraph', file), text = fs.readFileSync(at, 'utf8');
  if (!text.includes(from)) throw new Error(`${file}: ${from}`);
  fs.writeFileSync(at, text.replace(from, () => to));
}
const serve = (tool, args, dir) => new Promise((resolve, reject) => {
  const child = spawn(process.execPath, [bin(tool), ...args], { cwd: dir, env: env() });
  children.push(child);
  child.stdout.on('data', d => { const m = String(d).match(/(http|grpc):\/\/[\w.:]+/); if (m) resolve(m[0]); });
  child.stderr.on('data', d => process.stderr.write(d));
  child.on('exit', c => reject(new Error(`${tool} stopped (${c})`)));
});

const browser = await chromium.launch({ channel: 'chrome' });
const VIEW = { width: 1120, height: 800 };
const open = (options = {}) => browser.newContext({ viewport: VIEW, deviceScaleFactor: 2, reducedMotion: 'reduce', ...options }).then(c => c.newPage());
const shot = async (page, name) => { await page.waitForTimeout(250); await page.screenshot({ path: path.join(out, `${name}.png`) }); };
/** Where the pointer has to go, in page pixels. */
const box = async (name, target) => { const b = await target.boundingBox(); data.boxes[name] = [b.x + b.width / 2, b.y + b.height / 2, b.width, b.height]; };

try {
  // --- the forge and two people
  for (who of ['ada', 'grace']) run(null, `kgforge user add ${who} --data "${path.join(root, 'forge')}"`);
  const forge = await serve('kgforge', ['serve', '--port', '0', '--data', path.join(root, 'forge')], root);
  for (who of ['ada', 'grace']) { run(null, `kgraphit config user.name ${who}`); run(null, `kgraphit config user.email ${who}@example.com`); run(null, `kgraphit login ${forge} --user ${who}`); }
  as('ada', '.');
  run(null, 'kgraphit init petstore'); as('ada', 'petstore');
  fs.cpSync(path.join(here, '..', 'petstore', '.kgraph'), path.join(cwd, '.kgraph'), { recursive: true });
  run('start', 'kgraphit add .'); run('start', 'kgraphit commit -m "Describe the petstore"');
  run('refused', `kgraphit remote create ${forge}/ada/petstore`); run('refused', 'kgraphit push', { fails: true });
  run('test', 'kgbuild test'); run('test', 'kgraphit push'); run(null, 'kgraphit tag v1.0.0'); run(null, 'kgraphit push --tags');
  const member = await open();
  await member.goto(`${forge}/login`); await member.fill('[name=user]', 'ada'); await member.fill('[name=password]', pass.ada); await member.click('main button');
  await member.goto(`${forge}/ada/petstore/settings`); await member.fill('[name=collaborators]', 'grace'); await member.click('text=Save');

  // --- one worker pool, two people on two machines
  const pool = (await serve('kgworker', ['serve', '--port', '0', '--jobs', '4', '--name', 'worker', '--data', path.join(root, 'pool')], root)).replace('grpc://', '');
  as('grace', '.'); run(null, `kgraphit clone ${forge}/ada/petstore first`);
  for (const [person, dir] of [['ada', 'petstore'], ['grace', 'first']]) {
    as(person, dir); fs.rmSync(path.join(root, `cache-${person}`), { recursive: true, force: true }); // a machine that has never built this
    run('remote', `kgbuild test --remote grpc://${pool}`);
    const last = data.terminals.remote.at(-1); last.line = last.line.replace(pool, 'build-pool:8980'); last.out = last.out.filter(l => !/^(Analyzed|Built|Receipt)/.test(l));
  }
  as('ada', 'petstore');

  // --- the shop
  const shop = await serve('kgbuild', ['run', '--', '--port', '0'], cwd);
  const page = await open();
  await page.goto(shop); await page.waitForSelector('.card'); await shot(page, 'shop-browse');
  const dog = page.getByRole('button', { name: 'Dog', exact: true }); await box('dog', dog); await dog.click(); await shot(page, 'shop-dogs');
  const biscuit = page.getByRole('link', { name: 'Meet Biscuit' }); await box('biscuit', page.locator('.card').first()); await biscuit.click(); await page.waitForSelector('form'); await shot(page, 'shop-pet');
  await box('form', page.locator('.panel'));
  const name = page.getByLabel('Your name'), email = page.getByLabel('Email');
  await box('name', name); await box('email', email); await box('reserve', page.getByRole('button', { name: 'Reserve' }));
  await name.click(); await shot(page, 'type-0');
  let n = 0;
  for (const ch of 'Ada') { await page.keyboard.type(ch); await page.screenshot({ path: path.join(out, `type-${++n}.png`) }); }
  await email.click();
  for (const ch of 'ada@example.com') { await page.keyboard.type(ch); await page.screenshot({ path: path.join(out, `type-${++n}.png`) }); }
  data.typed = n;
  await page.getByRole('button', { name: 'Reserve' }).click(); await page.waitForURL(/orders/); await page.waitForSelector('.facts'); await shot(page, 'shop-order');
  const approve = page.getByRole('button', { name: 'Approve' }); await box('approve', approve); await approve.click(); await page.waitForSelector('text=Ready for pickup'); await shot(page, 'shop-approved');
  const dark = await open({ colorScheme: 'dark' }); await dark.goto(shop); await dark.waitForSelector('.card'); await shot(dark, 'shop-dark');
  const phone = await open({ viewport: { width: 390, height: 844 }, colorScheme: 'dark' }); await phone.goto(`${shop}/pets/clementine`); await phone.waitForSelector('form'); await shot(phone, 'shop-phone');
  const manage = await open(); await manage.goto(`${shop}/shop`); await manage.waitForSelector('.stat'); await shot(manage, 'shop-manage');

  // --- two people, one file, two clauses
  as('grace', '.'); run(null, `kgraphit clone ${forge}/ada/petstore grace`); as('grace', 'grace');
  run(null, 'kgraphit switch -c bunny');
  edit('ui/app.jsonld', '"rabbit": "Rabbit"', '"rabbit": "Bunny"');
  run('grace', 'kgraphit diff'); run('grace', 'kgraphit commit -a -m "Call them bunnies"');
  as('ada', 'petstore');
  edit('ui/app.jsonld', '#0b6a55', '#7a2e6b');
  run('ada', 'kgraphit diff'); run('ada', 'kgraphit commit -a -m "Plum"'); run(null, 'kgbuild test'); run('ada', 'kgraphit push');
  as('grace', 'grace');
  run('merge', 'kgraphit fetch'); run('merge', 'kgraphit merge origin/main'); run('merge', 'kgbuild test'); run('merge', 'kgraphit semver'); run('merge', 'kgraphit propose -t "Call them bunnies"');
  const merged = await serve('kgbuild', ['run', '--', '--port', '0'], cwd), after = await open();
  await after.goto(merged); await after.waitForSelector('.card'); await shot(after, 'shop-merged'); await box('bunny', after.getByRole('button', { name: 'Bunny' }));
  await after.goto(`${merged}/pets/juniper`); await after.waitForSelector('form'); await shot(after, 'shop-plum');

  // --- what the film quotes from the contract
  const quote = (file, from, to) => { const all = fs.readFileSync(path.join(here, '..', 'petstore', '.kgraph', file), 'utf8').split(/\r?\n/), a = all.findIndex(l => l.includes(from)), b = all.findIndex((l, i) => i >= a && l.includes(to)), cut = all.slice(a, b + 1), pad = Math.min(...cut.filter(Boolean).map(l => l.match(/^ */)[0].length)); return cut.map(l => l.slice(pad)); };
  data.files.form = ['{', ...quote('ui/screens/customer.jsonld', '"is": "Form"', '"submit": "Reserve"').map(l => `  ${l}`), '}'];
  data.files.place = quote('contracts/orders.wit', 'place: func', 'place: func');
  data.files.tree = fs.readdirSync(path.join(here, '..', 'petstore', '.kgraph'), { recursive: true }).map(x => x.replaceAll('\\', '/')).sort();

  // --- the forge
  await member.goto(`${forge}/ada/petstore`); await shot(member, 'forge-contract');
  await member.goto(`${forge}/ada/petstore/graph`); await shot(member, 'forge-graph');
  await member.goto(`${forge}/ada/petstore/proposals/1`); await shot(member, 'forge-proposal');
  const merge = member.getByRole('button', { name: /Merge into/ }); await merge.scrollIntoViewIfNeeded(); await shot(member, 'forge-ready'); await box('merge', merge);
  await merge.click(); await member.waitForLoadState(); await shot(member, 'forge-merged');

  // --- a real conflict, and builds that are refused
  as('ada', 'petstore'); run(null, 'kgraphit pull'); run(null, 'kgraphit switch -c longer'); edit('domain/pets.jsonld', '"maxLength": 40', '"maxLength": 50'); run(null, 'kgraphit commit -a -m Longer');
  run(null, 'kgraphit switch main'); edit('domain/pets.jsonld', '"maxLength": 60', '"maxLength": 80'); run(null, 'kgraphit commit -a -m Breeds');
  run('conflict', 'kgraphit merge longer', { fails: true }); run('conflict', 'kgraphit resolve petstore:Pet --theirs'); run(null, 'kgraphit merge --abort');
  const at = f => path.join(cwd, '.kgraph', f);
  for (const [key, file, from, to] of [
    ['link', 'ui/screens/customer.jsonld', '"to": "/orders/{order.id}"', '"to": "/order/{order.id}"'],
    ['color', 'ui/app.jsonld', '#4c635c', '#9fb0a8'],
    ['words', 'ui/app.jsonld', '"pet-not-available"', '"sold-out"'],
    ['null', 'behavior/pets.jsonld', "(it.breed == null ? '' : it.breed)", 'it.breed'],
    ['grant', 'policy/effects.jsonld', ', "clock.now"', ''],
  ]) { const was = fs.readFileSync(at(file)); edit(file, from, to); run(`refuse-${key}`, 'kgbuild build', { fails: true }); fs.writeFileSync(at(file), was); }
} finally {
  for (const c of children) c.kill();
  await browser.close();
  fs.writeFileSync(path.join(out, 'data.json'), JSON.stringify(data, null, 1));
  setTimeout(() => { fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 }); process.exit(process.exitCode); }, 800);
}
