'use strict';
// The program a worker runs to make one component:  node kgbuild/lib/build/compile.js //services:orders
// It sees the compiler, the component's slice of the contract, and nothing else.
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('../core/documents');
const { analyze } = require('./targets');

const files = new Map(), root = path.resolve('contract');
const walk = at => { for (const e of fs.readdirSync(at, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))) { const p = path.join(at, e.name), rel = path.relative(root, p).split(path.sep).join('/'); if (e.isDirectory()) walk(p); else files.set(rel, parse(rel, fs.readFileSync(p))); } };
walk(root);
const { ok, issues, targets } = analyze(files, { partial: true }), target = targets.get(process.argv[2]);
if (!ok || !target) { console.error(ok ? `The slice has no ${process.argv[2]}` : issues.filter(i => i.level === 'error').map(i => `${i.clause}: ${i.message}`).join('\n')); process.exit(1); }
for (const [file, content] of target.files) { const at = path.resolve('out', ...file.split('/')); fs.mkdirSync(path.dirname(at), { recursive: true }); fs.writeFileSync(at, content); }
