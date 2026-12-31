#!/usr/bin/env node
'use strict';
// The kgraphit pages show the petstore as it is now: the app itself, clauses quoted from its contract, and what the
// compiler says when the contract is wrong. All of it is made here, so none of it can go stale.
//   site/kgraphit/petstore/live/       the app, running in the visitor's browser
//   site/_data/kgraphit_petstore.json  quotes and compiler messages for the pages
//   site/kgraphit/commons/             the public Skill Commons, as files that kgbuild downloads and /commons/ runs
//   site/_data/kgraphit_commons.json   the same catalog, for its page
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const root = path.resolve(__dirname, '..'), kgraphit = path.join(root, 'packages/kgraphit'), petstore = path.join(kgraphit, 'examples/petstore');
const { readContract } = require(path.join(kgraphit, 'lib/core/repo'));
const { pretty } = require(path.join(kgraphit, 'lib/core/canon'));
const { analyze } = require(path.join(kgraphit, 'lib/build/targets'));
const registry = require(path.join(kgraphit, 'lib/commons/registry'));

execFileSync(process.execPath, [path.join(kgraphit, 'bin/kgbuild.js'), 'export', path.join(root, 'site/kgraphit/petstore/live')], { cwd: petstore, stdio: 'inherit' });

// [clause, tab, what it does, where to see it in the app, what to look for there]
const STOPS = [
  ['petstore:Pet', 'A pet', 'What a pet is: its fields, their labels and their limits.', '/shop/new', 'The form for adding a pet has exactly these labels, hints and limits.'],
  ['petstore:PetLifecycle', 'Its life', 'The only ways a pet can change status. Nothing can set the status directly.', '/shop', 'Every pet here is available, reserved or sold.'],
  ['wit:orders/place', 'A question', 'One thing the shop can be asked to do, with the ways it can fail.', '/pets/olive', 'The reserve form asks for a name and an email because this line does. The pet is already known.'],
  ['petstore:orders/place', 'The answer', 'How an order is placed. Holding the pet and writing the order happen together or not at all.', '/pets/olive', 'Reserve Olive, then look for Olive in the list of pets. Nobody else can order the same bird.'],
  ['petstore:policy/orders', 'Permission', 'What the orders module may touch. It has no access to pets, so it has to ask the pets module.', '/orders', 'Orders you place show up here.'],
  ['petstore:screen/orders', 'A screen', 'What people see at one address. A list has to say what to show when it is empty.', '/orders', 'Choose a status with no orders to see the empty message.'],
  ['petstore:theme', 'The look', 'Colors for light and dark, and which statuses look good or bad. The build measures the contrast.', '/', 'Switch your system to dark mode and the shop follows.'],
  ['spec:ordering/two-people-cannot-order-the-same-pet', 'A promise', 'A rule the shop must keep. It runs against the compiled shop on every test.', '/pets/biscuit', 'Reserve Biscuit, then open Biscuit\'s page again.'],
];
// [what goes wrong, file, from, to]
const MISTAKES = [
  ['A link that leads nowhere', 'ui/screens/customer.jsonld', '"to": "/orders/{order.id}"', '"to": "/order/{order.id}"'],
  ['Text too pale to read', 'ui/app.jsonld', '#4c635c', '#9fb0a8'],
  ['An error nobody wrote words for', 'ui/app.jsonld', '"pet-not-available"', '"sold-out"'],
  ['A permission that was never granted', 'policy/effects.jsonld', ', "clock.now"', ''],
  ['A status changed behind the lifecycle\'s back', 'behavior/pets.jsonld', '"update": "pet", "from": "input.draft" }', '"update": "pet", "from": "input.draft", "set": { "status": "\'sold\'" } }'],
];

const files = readContract(path.join(petstore, '.kgraph')), clauses = new Map();
for (const [file, doc] of files) for (const c of doc.clauses) clauses.set(c.id, { file, body: c.body });
const dedent = text => { const lines = text.replace(/^\n+|\s+$/g, '').split('\n'), pad = Math.min(...lines.filter(l => l.trim()).map(l => l.match(/^ */)[0].length)); return lines.map(l => l.slice(pad)).join('\n'); };
const stops = STOPS.map(([id, tab, what, at, look]) => {
  const c = clauses.get(id);
  if (!c) throw new Error(`The petstore has no clause ${id}`);
  return { id, tab, what, at, look, file: c.file, code: c.file.endsWith('.jsonld') ? pretty(c.body) : dedent(c.body.text) };
});

const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'kgraphit-site-'));
let mistakes;
try {
  mistakes = MISTAKES.map(([title, file, from, to], i) => {
    const dir = path.join(temp, String(i)), at = path.join(dir, file);
    fs.cpSync(path.join(petstore, '.kgraph'), dir, { recursive: true });
    const text = fs.readFileSync(at, 'utf8');
    if (!text.includes(from)) throw new Error(`${file} no longer contains ${from}`);
    fs.writeFileSync(at, text.replace(from, () => to));
    const { ok, issues } = analyze(readContract(dir));
    if (ok) throw new Error(`The compiler accepts: ${title}`);
    return { title, clause: issues[0].clause, message: issues[0].message };
  });
} finally { fs.rmSync(temp, { recursive: true, force: true }); }
fs.writeFileSync(path.join(root, 'site/_data/kgraphit_petstore.json'), JSON.stringify({ stops, mistakes }, null, 2) + '\n');
console.log(`Quoted ${stops.length} clauses and ${mistakes.length} compiler messages for /kgraphit/`);

const shelf = path.join(root, 'site/kgraphit/commons');
fs.mkdirSync(shelf, { recursive: true });
for (const e of fs.readdirSync(shelf, { withFileTypes: true })) if (e.isDirectory()) fs.rmSync(path.join(shelf, e.name), { recursive: true });
registry.writeCatalog(shelf).then(skills => {
  fs.writeFileSync(path.join(root, 'site/_data/kgraphit_commons.json'), JSON.stringify({ skills }, null, 2) + '\n');
  console.log(`Published ${skills.length} skills for /kgraphit/commons/`);
}).catch(e => { console.error(e.message); process.exitCode = 1; });
