'use strict';
// The local Skill Commons: tested tools a contract links by name and pins by digest.
//   commons/<name>/<version>/skill.json   the formal contract: functions, types, examples
//   commons/<name>/<version>/js.mjs       the artifact for JavaScript mode
const fs = require('node:fs');
const path = require('node:path');
const { sha256, digest, lf } = require('../core/canon');
const { T } = require('./cel');

const ROOT = path.join(__dirname, '..', '..', 'commons');
const list = () => fs.readdirSync(ROOT).flatMap(n => fs.readdirSync(path.join(ROOT, n)).map(v => `commons:${n}@${v}`)).sort();

function find(ref) {
  const m = ref.match(/^commons:([a-z][a-z0-9-]*)@(\d+\.\d+\.\d+)$/);
  const dir = m && path.join(ROOT, m[1], m[2]);
  if (!m || !fs.existsSync(path.join(dir, 'skill.json'))) return null;
  const contract = JSON.parse(fs.readFileSync(path.join(dir, 'skill.json'), 'utf8'));
  const code = lf(fs.readFileSync(path.join(dir, 'js.mjs'), 'utf8'));
  const type = t => { const l = t.match(/^list<(.+)>$/); return l ? T.list(type(l[1])) : T[t]; };
  return {
    ref, name: m[1], alias: contract.alias, contract, code,
    // One digest covers the promise (contract and examples) and the artifact that keeps it.
    digest: sha256(digest(contract) + sha256(code)),
    fns: Object.fromEntries(Object.entries(contract.functions).map(([fn, f]) => [`${contract.alias}.${fn}`,
      { params: f.params.map(type), result: type(f.result), js: `${contract.alias}.${fn}` }])),
  };
}

/** The admission gate: every example in the contract must hold for the artifact. */
async function verify(ref) {
  const skill = find(ref), [, name, version] = ref.match(/^commons:(.+)@(.+)$/);
  const impl = await import(require('node:url').pathToFileURL(path.join(ROOT, name, version, 'js.mjs')).href);
  const failures = [];
  for (const [fn, f] of Object.entries(skill.contract.functions)) for (const [args, want] of f.examples) {
    const got = impl[fn](...args);
    if (digest(got) !== digest(want)) failures.push(`${fn}(${args.map(a => JSON.stringify(a)).join(', ')}) gave ${JSON.stringify(got)}, promised ${JSON.stringify(want)}`);
  }
  return failures;
}
module.exports = { find, list, verify };
