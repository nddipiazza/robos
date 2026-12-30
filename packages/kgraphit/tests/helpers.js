'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { after } = require('node:test');

// Every test process gets its own home and cache, so nothing touches the developer's keys, tokens or results.
const root = fs.realpathSync.native(fs.mkdtempSync(path.join(os.tmpdir(), 'kgraphit-test-')));
process.env.KGRAPHIT_HOME = path.join(root, 'home');
process.env.KGRAPHIT_CACHE = path.join(root, 'cache');
delete process.env.KGRAPHIT_TOKEN;
after(() => fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 }));

const { Repo, readContract, writeJson } = require('../lib/core/repo');
const PETSTORE = path.join(__dirname, '..', 'examples', 'petstore', '.kgraph');
writeJson(path.join(process.env.KGRAPHIT_HOME, 'config.json'), { user: { name: 'Ada', email: 'ada@example.com' } });

let n = 0;
const dir = name => { const d = path.join(root, `${name}-${++n}`); fs.mkdirSync(d); return d; };
/** Edit a contract file; the text must be there, so a test cannot pass by accident. */
function edit(base, file, from, to) {
  const at = path.join(base, file), text = fs.readFileSync(at, 'utf8').replace(/\r\n/g, '\n');
  if (!text.includes(from)) throw new Error(`${file} does not contain ${from}`);
  fs.writeFileSync(at, text.replace(from, () => to));
}
function petstoreCopy(name = 'contract') { const d = dir(name); fs.cpSync(PETSTORE, d, { recursive: true }); return d; }
function petstoreRepo(name = 'repo') {
  const repo = Repo.init(dir(name));
  fs.cpSync(PETSTORE, repo.contract, { recursive: true });
  repo.add([repo.contract]);
  repo.commit('Describe the petstore');
  return repo;
}
const save = (repo, message) => { repo.add([repo.contract]); return repo.commit(message); };
module.exports = { root, dir, edit, petstoreCopy, petstoreRepo, save, PETSTORE, readContract };
