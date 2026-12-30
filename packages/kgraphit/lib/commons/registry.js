'use strict';
// The Skill Commons as a shared catalog: search it, fetch from it by digest, and decide what may enter it.
//   A catalog is a folder or a web address holding index.json and <name>/<version>/{skill.json,js.mjs}.
//   KGRAPHIT_COMMONS lists catalogs, first match wins, so a company shelf can stand in front of the public one.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFile } = require('node:child_process');
const local = require('../graph/commons');
const { digest, pretty, lf } = require('../core/canon');
const { UserError, writeFile } = require('../core/repo');
const { sandboxed } = require('../build/engine');

const PUBLIC = 'https://rowbose.com/kgraphit/commons';
const sources = () => (process.env.KGRAPHIT_COMMONS ?? PUBLIC).split(',').map(s => s.trim()).filter(Boolean);
const parts = ref => { const m = String(ref).match(/^(?:commons:)?([a-z][a-z0-9-]*)(?:@(\d+\.\d+\.\d+))?$/); if (!m) throw new UserError(`"${ref}" is not a skill. It looks like commons:text-search@1.0.0`); return { name: m[1], version: m[2] }; };
const newest = (a, b) => { const x = a.split('.').map(Number), y = b.split('.').map(Number); return y[0] - x[0] || y[1] - x[1] || y[2] - x[2]; };

async function get(source, file) {
  if (/^https?:\/\//.test(source)) {
    if (!source.startsWith('https://') && !/^http:\/\/(127\.0\.0\.1|localhost)(:|\/|$)/.test(source)) throw new UserError(`${source} must use https`);
    const r = await fetch(`${source.replace(/\/$/, '')}/${file}`, { signal: AbortSignal.timeout(15_000) });
    if (r.status === 404) return null;
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const text = await r.text();
    if (text.length > 4 << 20) throw new Error('too large');
    return text;
  }
  const at = path.join(source, file);
  return fs.existsSync(at) ? fs.readFileSync(at, 'utf8') : null;
}
const entry = s => ({ ref: s.ref, digest: s.digest, alias: s.alias, description: s.contract.description,
  functions: Object.fromEntries(Object.entries(s.contract.functions).map(([k, f]) => [k, { params: f.params, result: f.result, doc: f.doc, example: f.examples[0] }])) });

/** Everything on offer: what is on this machine, then each catalog. An unreachable catalog is reported, not fatal. */
async function catalog() {
  const all = new Map(local.list().map(ref => [ref, { ...entry(local.find(ref)), here: true }])), problems = [];
  for (const source of sources()) {
    try { for (const e of JSON.parse(await get(source, 'index.json') || '{"skills":[]}').skills) if (!all.has(e.ref)) all.set(e.ref, { ...e, source }); } catch (e) { problems.push(`${source}: ${e.cause?.code || e.message}`); }
  }
  return { skills: [...all.values()].sort((a, b) => (a.ref < b.ref ? -1 : 1)), problems };
}
const signature = (e, fn) => `${e.alias}.${fn}(${e.functions[fn].params.join(', ')}) -> ${e.functions[fn].result}`;
const SMALL = new Set('the and for with from that this into its two one are has have how what when any all not you your'.split(' '));
async function search(words) {
  const { skills, problems } = await catalog(), want = [...new Set(words.toLowerCase().split(/[^a-z0-9]+/).filter(w => w.length > 2 && !SMALL.has(w)).map(w => w.replace(/(ing|ed|es|s)$/, '')))];
  const texts = skills.map(e => [e.ref, e.description, ...Object.entries(e.functions).flatMap(([k, f]) => [k, f.doc])].join(' ').toLowerCase());
  // A word few skills use says more than one that many do.
  const weight = Object.fromEntries(want.map(w => { const n = texts.filter(t => t.includes(w)).length; return [w, n ? Math.log(1 + skills.length / n) : 0]; }));
  const scored = skills.map((e, i) => [want.reduce((n, w) => n + (texts[i].includes(w) ? weight[w] * (e.ref.includes(w) ? 1.3 : 1) : 0), 0), e]).filter(([n]) => n || !want.length);
  return { hits: scored.sort((a, b) => b[0] - a[0]).map(([, e]) => e), problems };
}

const isFn = v => v && Array.isArray(v.params) && Array.isArray(v.examples);
/** Run a skill's functions where nothing but its own code exists. Answers come back as data. */
async function answers(code, calls) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'kgraphit-skill-'));
  try {
    fs.writeFileSync(path.join(dir, 'skill.mjs'), code);
    fs.writeFileSync(path.join(dir, 'calls.json'), JSON.stringify(calls));
    fs.copyFileSync(path.join(__dirname, 'runner.mjs'), path.join(dir, 'runner.mjs'));
    const [args, options] = sandboxed(dir, 'runner.mjs');
    return await new Promise(resolve => execFile(process.execPath, args, { ...options, timeout: 6_000, maxBuffer: 8 << 20 }, (error, stdout, stderr) => {
      try { resolve(JSON.parse(stdout)); } catch { resolve({ crash: error?.killed ? 'it took longer than 6 s' : (stderr.match(/^\w*Error.*$/m)?.[0] || String(error)) }); }
    }));
  } finally { fs.rmSync(dir, { recursive: true, force: true, maxRetries: 5 }); }
}

/** The admission gate. The same checks run before a skill is linked, fetched or published. */
async function gate(ref, dir, { others = [] } = {}) {
  let skill;
  try { skill = local.read(ref, dir); } catch (e) { return [`it cannot be read: ${e.message}`]; }
  const { contract, code } = skill, bad = [], fns = Object.entries(contract.functions || {});
  if (contract['@id'] !== `commons:${skill.name}` || contract['@type'] !== 'Skill') bad.push(`skill.json must have "@id": "commons:${skill.name}" and "@type": "Skill"`);
  if (!/^[a-z][A-Za-z0-9]{1,30}$/.test(contract.alias || '')) bad.push('it needs an alias, a short word that expressions use');
  if (String(contract.description || '').length < 20) bad.push('the description must say what it does');
  if (!fns.length) bad.push('it has no functions');
  for (const [name, f] of fns) {
    if (!isFn(f)) { bad.push(`${name} needs params and examples`); continue; }
    if (!skill.fns[`${contract.alias}.${name}`].result || skill.fns[`${contract.alias}.${name}`].params.some(t => !t)) bad.push(`${name} uses an unknown type. Use ${Object.keys(local.TYPES).filter(t => typeof local.TYPES[t] === 'object' && t !== 'null').join(', ')} or list<...>`);
    if (String(f.doc || '').length < 10) bad.push(`${name} needs a doc line`);
    if (f.examples.length < 4) bad.push(`${name} has ${f.examples.length} examples and needs at least 4`);
    else if (new Set(f.examples.map(e => digest(e[1]))).size < 2) bad.push(`the examples of ${name} all have the same answer, so they prove nothing`);
  }
  const bare = code.replace(/\/\*[\s\S]*?\*\/|\/\/.*$/gm, '');
  const ambient = bare.match(/\b(import|require|process|globalThis|eval|Function|Intl|toLocale\w*|async|await)\b/);
  if (ambient) bad.push(`the code uses "${ambient[0]}". A skill is a pure function of its arguments`);
  if (bad.length) return bad;

  const calls = fns.flatMap(([fn, f]) => f.examples.map(([args]) => ({ fn, args }))), wants = fns.flatMap(([, f]) => f.examples.map(e => e[1]));
  const got = await answers(code, calls);
  if (got.crash) return [`it does not run: ${got.crash}`];
  if (digest([...got.exports].sort()) !== digest(fns.map(([k]) => k).sort())) bad.push(`it exports ${got.exports.join(', ')}, but the contract lists ${fns.map(([k]) => k).join(', ')}`);
  got.results.forEach((r, i) => {
    const call = `${calls[i].fn}(${calls[i].args.map(a => JSON.stringify(a)).join(', ')})`;
    if (r.error) bad.push(`${call} failed: ${r.error}`);
    else if (!r.steady) bad.push(`${call} gives a different answer each time`);
    else if (r.value === undefined || digest(r.value) !== digest(wants[i])) bad.push(`${call} gave ${JSON.stringify(r.value)}, promised ${JSON.stringify(wants[i])}`);
  });
  if (bad.length) return bad;

  // Behavioral twins: if an existing skill already keeps every promise of a new function, link that one instead.
  for (const [fn, f] of fns) for (const other of others) {
    if (other.name === skill.name) continue;
    for (const [ofn, o] of Object.entries(other.contract.functions)) {
      if (digest([o.params, o.result]) !== digest([f.params, f.result])) continue;
      const theirs = await answers(other.code, f.examples.map(([args]) => ({ fn: ofn, args })));
      if (!theirs.crash && theirs.results.every((r, i) => r.value !== undefined && digest(r.value) === digest(f.examples[i][1]))) bad.push(`${other.ref} already does this: ${other.alias}.${ofn} gives the same answer to every example of ${fn}. Link it, or add an example that shows the difference`);
    }
  }
  return bad;
}
const verify = ref => { const s = local.find(ref); return gate(ref, s.dir); };

/** Get a skill onto this machine. The digest decides, not the address it came from. */
async function fetchSkill(ref, pin) {
  const { name, version } = parts(ref), problems = [];
  for (const source of sources()) {
    try {
      const [contract, code] = [await get(source, `${name}/${version}/skill.json`), await get(source, `${name}/${version}/js.mjs`)];
      if (contract === null || code === null) continue;
      const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'kgraphit-fetch-'));
      try {
        fs.writeFileSync(path.join(dir, 'skill.json'), contract); fs.writeFileSync(path.join(dir, 'js.mjs'), lf(code));
        const found = local.read(ref, dir), listed = pin || JSON.parse(await get(source, 'index.json') || '{"skills":[]}').skills.find(e => e.ref === ref)?.digest;
        if (found.digest !== listed) throw new Error(pin ? 'its digest is not the one kgraph.lock pins' : 'its digest is not the one the catalog lists');
        const failures = await gate(ref, dir);
        if (failures.length) throw new Error(failures[0]);
        for (const f of ['js.mjs', 'skill.json']) writeFile(path.join(local.installed(), name, version, f), fs.readFileSync(path.join(dir, f)));
        return local.find(ref);
      } finally { fs.rmSync(dir, { recursive: true, force: true }); }
    } catch (e) { problems.push(`${source}: ${e.cause?.code || e.message}`); }
  }
  throw new UserError(`${ref} could not be fetched. ${problems.join('; ') || `No catalog has it (${sources().join(', ') || 'KGRAPHIT_COMMONS is empty'})`}`);
}

/** Fetch whatever a contract links and this machine lacks. Names nobody offers are left for the build to report. */
async function ensure(files) {
  const pins = files.get('kgraph.lock')?.clauses[0].body.commons || {}, got = [];
  const refs = [...files.values()].filter(d => d.kind === 'jsonld').flatMap(d => d.clauses).filter(c => c.body['@type'] === 'Module').flatMap(c => (Array.isArray(c.body.uses) ? c.body.uses : []));
  for (const ref of new Set(refs)) if (typeof ref === 'string' && /^commons:[a-z][a-z0-9-]*@\d+\.\d+\.\d+$/.test(ref) && !local.find(ref)) { await fetchSkill(ref, pins[ref]); got.push(ref); }
  return got;
}

/** Write a catalog that any web server can host. Nothing enters it without passing the gate. */
async function writeCatalog(to) {
  const skills = local.list().map(local.find).filter(s => s.dir.startsWith(local.ROOT)), failed = [];
  await Promise.all(skills.map(async s => { const f = await gate(s.ref, s.dir, { others: skills }); if (f.length) failed.push(`${s.ref}: ${f[0]}`); }));
  if (failed.length) throw new UserError(`Not published:\n${failed.join('\n')}`);
  for (const s of skills) for (const [f, text] of [['skill.json', `${pretty(s.contract)}\n`], ['js.mjs', s.code]]) writeFile(path.join(to, s.name, s.ref.split('@')[1], f), text);
  writeFile(path.join(to, 'index.json'), `${JSON.stringify({ format: 1, skills: skills.map(entry) }, null, 1)}\n`);
  return skills.map(entry);
}
async function resolve(ref) {
  const { name, version } = parts(ref), { skills, problems } = await catalog();
  const versions = skills.map(e => parts(e.ref)).filter(p => p.name === name).map(p => p.version).sort(newest), pick = version || versions[0];
  if (!pick || !versions.includes(pick)) throw new UserError(`The Commons has no ${version ? `${name}@${version}` : name}. ${versions.length ? `It has ${versions.join(', ')}` : 'Try: kgbuild commons search <words>'}${problems.length ? ` (${problems.join('; ')})` : ''}`);
  return `commons:${name}@${pick}`;
}
module.exports = { search, signature, gate, verify, ensure, fetchSkill, resolve, writeCatalog, sources, PUBLIC };
