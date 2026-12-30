'use strict';
// Skills from the Skill Commons that are on this machine: tested tools a contract links by name and pins by digest.
// lib/commons/registry.js finds, checks and fetches more of them.
//   commons/<name>/<version>/skill.json   the formal contract: functions, types, examples
//   commons/<name>/<version>/js.mjs       the artifact for JavaScript mode
const fs = require('node:fs');
const path = require('node:path');
const { sha256, digest, lf } = require('../core/canon');
const os = require('node:os');
const { T } = require('./cel');

const ROOT = path.join(__dirname, '..', '..', 'commons');
const installed = () => path.join(process.env.KGRAPHIT_CACHE || path.join(os.homedir(), '.cache', 'robos', 'kgraphit'), 'commons');
const NAME = /^[a-z][a-z0-9-]*$/, VERSION = /^\d+\.\d+\.\d+$/;
const dirs = (at, pattern) => (fs.existsSync(at) ? fs.readdirSync(at).filter(n => pattern.test(n)) : []);
const list = () => [...new Set([ROOT, installed()].flatMap(r => dirs(r, NAME).flatMap(n => dirs(path.join(r, n), VERSION).map(v => `commons:${n}@${v}`))))].sort();
const TYPES = { ...T, text: { t: 'string', format: 'text' }, email: { t: 'string', format: 'email' }, datetime: { t: 'string', format: 'datetime' }, money: { t: 'int', format: 'money' } };

/** Read one skill folder. */
function read(ref, dir) {
  const contract = JSON.parse(fs.readFileSync(path.join(dir, 'skill.json'), 'utf8'));
  const code = lf(fs.readFileSync(path.join(dir, 'js.mjs'), 'utf8'));
  const type = t => { const l = String(t).match(/^list<(.+)>$/); return l ? T.list(type(l[1])) : TYPES[t]; };
  return {
    ref, dir, name: ref.slice(8).split('@')[0], alias: contract.alias, contract, code,
    // One digest covers the promise (contract and examples) and the artifact that keeps it.
    digest: sha256(digest(contract) + sha256(code)),
    fns: Object.fromEntries(Object.entries(contract.functions).map(([fn, f]) => [`${contract.alias}.${fn}`,
      { params: f.params.map(type), result: type(f.result), js: `${contract.alias}.${fn}` }])),
  };
}
function find(ref) {
  const m = ref.match(/^commons:([a-z][a-z0-9-]*)@(\d+\.\d+\.\d+)$/);
  const dir = m && [ROOT, installed()].map(r => path.join(r, m[1], m[2])).find(d => fs.existsSync(path.join(d, 'skill.json')));
  return dir ? read(ref, dir) : null;
}
module.exports = { find, read, list, ROOT, installed, TYPES };
