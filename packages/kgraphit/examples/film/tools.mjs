// The slides on /kgraphit/ that take one change through all four tools. Everything on them comes from this run.
//   node tools.mjs
// Needs playwright-core (NODE_PATH or a local install), Chrome and ffmpeg. Writes site/_data/kgraphit_tools.json and
// site/assets/kgraphit/proposal.jpg.
import { createRequire } from 'node:module';
import { spawn, spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const require = createRequire(import.meta.url), { chromium } = require('playwright-core');
const here = import.meta.dirname, site = path.join(here, '../../../../site'), root = fs.mkdtempSync(path.join(os.tmpdir(), 'kgraphit-tools-'));
const bin = t => path.join(here, '..', '..', 'bin', `${t}.js`), password = crypto.randomUUID(), children = [], repo = path.join(root, 'petstore');
const env = { ...process.env, NO_COLOR: '1', KGRAPHIT_HOME: path.join(root, 'home'), KGRAPHIT_CACHE: path.join(root, 'cache'), KGRAPHIT_PASSWORD: password, KGFORGE_PASSWORD: password };
function run(line, cwd = repo) {
  const [tool, ...args] = line.match(/"[^"]*"|\S+/g).map(a => a.replace(/^"|"$/g, ''));
  const r = spawnSync(process.execPath, [bin(tool), ...args], { cwd, env, encoding: 'utf8', input: '' }), text = (r.stdout + r.stderr).trimEnd();
  if (r.status) throw new Error(`${line}\n${text}`);
  return text.replaceAll('\\', '/').split('\n');
}
const serve = (tool, args) => new Promise((resolve, reject) => {
  const child = spawn(process.execPath, [bin(tool), ...args], { cwd: root, env });
  children.push(child);
  child.stdout.on('data', d => { const m = String(d).match(/(http|grpc):\/\/[\w.:]+/); if (m) resolve(m[0]); });
  child.on('exit', c => reject(new Error(`${tool} stopped (${c})`)));
});

/** The build graph in layers, with what the change reached. */
function draw(base) {
  const { Repo } = require('../../lib/core/repo'), { analyze, targetKey } = require('../../lib/build/targets'), { diffFiles } = require('../../lib/core/diff');
  const r = Repo.find(repo), before = r.files(r.resolve(base)), after = r.work(), a = analyze(before).targets, b = analyze(after).targets;
  const depth = {}, d = l => (depth[l] ??= 1 + Math.max(-1, ...b.get(l).deps.map(d))), rows = [];
  for (const l of b.keys()) (rows[d(l)] ||= []).push(l);
  const reach = {}, all = l => (reach[l] ??= new Set(b.get(l).deps.flatMap(x => [x, ...all(x)]))), changed = l => targetKey(a, l) !== targetKey(b, l);
  const touched = new Set(diffFiles(before, after).map(c => c.id)), W = 146, H = 46, GX = 14, GY = 50, width = 4 * (W + GX) - GX, at = {};
  if (rows.some(x => x.length > 4)) throw new Error('The graph has outgrown its slide');
  rows.forEach((row, y) => row.forEach((l, x) => { at[l] = [(width - row.length * (W + GX) + GX) / 2 + x * (W + GX), (rows.length - 1 - y) * (H + GY)]; }));
  const nodes = [...b.keys()].map(l => { const [kind, name] = l.slice(2).split(':'); return { x: at[l][0], y: at[l][1], kind, name, layer: depth[l], changed: changed(l), origin: b.get(l).clauses.some(c => touched.has(c)) && !b.get(l).deps.some(changed) }; });
  const edges = [...b.values()].flatMap(t => t.deps.filter(x => !t.deps.some(y => y !== x && all(y).has(x))).map(x => {
    const x1 = at[t.label][0] + W / 2, y1 = at[t.label][1] + H, x2 = at[x][0] + W / 2, y2 = at[x][1], bend = Math.max(22, (y2 - y1) / 2);
    return { d: `M${x2} ${y2}C${x2} ${y2 - bend} ${x1} ${y1 + bend} ${x1} ${y1}`, layer: depth[t.label], changed: changed(t.label) && changed(x) };
  }));
  return { width, height: rows.length * (H + GY) - GY, w: W, h: H, nodes, edges, total: nodes.length, changed: nodes.filter(n => n.changed).length };
}

const browser = await chromium.launch({ channel: 'chrome' });
try {
  run(`kgforge user add ada --data "${path.join(root, 'forge')}"`, root);
  const [forge, pool] = await Promise.all([serve('kgforge', ['serve', '--port', '0', '--data', path.join(root, 'forge')]), serve('kgworker', ['serve', '--port', '0', '--jobs', '4', '--name', 'worker', '--data', path.join(root, 'pool')])]);
  run('kgraphit config user.name Ada', root); run('kgraphit config user.email ada@example.com', root); run(`kgraphit login ${forge} --user ada`, root); run('kgraphit init petstore', root);
  fs.cpSync(path.join(here, '..', 'petstore', '.kgraph'), path.join(repo, '.kgraph'), { recursive: true });
  run('kgraphit commit -a -m "Describe the petstore"'); run(`kgbuild test --remote ${pool}`); run(`kgraphit remote create ${forge}/ada/petstore`); run('kgraphit push');

  run('kgraphit switch -c tidy-list');
  const edit = (file, from, to) => { const f = path.join(repo, '.kgraph', file), text = fs.readFileSync(f, 'utf8'); if (!text.includes(from)) throw new Error(`The contract changed: ${from}`); fs.writeFileSync(f, text.replace(from, to)); };
  edit('behavior/orders.jsonld', 'input.status == null || it.status == input.status', "input.status == null ? it.status != 'cancelled' : it.status == input.status");
  edit('specs/ordering.feature', '  Scenario: A reserved pet stays listed', ['  Scenario: A cancelled order leaves the list', '    When I call "orders.cancel"', '      | id | {order} |', '    And I call "orders.find"', '    Then the result has no item whose "id" is "{order}"', '', '  Scenario: A reserved pet stays listed'].join('\n'));
  const change = { diff: run('kgraphit diff'), commit: run('kgraphit commit -a -m "Leave cancelled orders out"').slice(0, 2) }, graph = draw('main'), affected = run('kgbuild affected main');
  run('kgraphit review start');
  run('kgraphit review verify "A cancelled order leaves the list" --on petstore:orders/find,spec:ordering/a-cancelled-order-leaves-the-list --how "The new scenario cancels an order and reads the list"'); run('kgraphit review finish');
  if (affected.filter(l => l.startsWith('changed')).length !== graph.changed) throw new Error('kgbuild and the picture disagree');
  const test = run(`kgbuild test --remote ${pool}`).filter(l => !/^(Analyzed|Built)/.test(l)).map(l => l.replaceAll('\\', '/'));
  const propose = run('kgraphit propose -t "Leave cancelled orders out"').map(l => l.replace(forge, 'https://forge.example.com'));

  const page = await (await browser.newContext({ viewport: { width: 900, height: 900 }, deviceScaleFactor: 2 })).newPage();
  await page.goto(`${forge}/login`); await page.fill('[name=user]', 'ada'); await page.fill('[name=password]', password); await page.click('main button');
  await page.goto(`${forge}/ada/petstore/proposals/1`);
  const png = path.join(root, 'proposal.png'), top = await page.locator('main h2').first().boundingBox(), end = await page.locator('.columns').boundingBox();
  await page.screenshot({ path: png, fullPage: true, clip: { x: end.x - 20, y: top.y - 16, width: end.width + 40, height: end.y + end.height - top.y + 32 } });
  spawnSync('ffmpeg', ['-v', 'error', '-y', '-i', png, '-q:v', '3', path.join(site, 'assets/kgraphit/proposal.jpg')], { stdio: 'inherit' });
  await page.click('text=Merge into main'); await page.waitForSelector('text=Merged by ada');
  fs.writeFileSync(path.join(site, '_data/kgraphit_tools.json'), `${JSON.stringify({ change, affected, test, propose, graph }, null, 1)}\n`);
} finally {
  for (const c of children) { c.removeAllListeners('exit'); c.kill(); }
  await browser.close();
  setTimeout(() => fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 }), 500);
}
