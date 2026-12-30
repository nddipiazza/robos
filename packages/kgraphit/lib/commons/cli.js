'use strict';
const fs = require('node:fs');
const path = require('node:path');
const local = require('../graph/commons');
const registry = require('./registry');
const documents = require('../core/documents');
const { pretty } = require('../core/canon');
const { readContract, writeFile } = require('../core/repo');
const { analyze, expectedLock } = require('../build/targets');
const { c, fail, printIssues } = require('../cli-kit');

const HELP = `kgbuild commons: tested tools that expressions in a contract can call.

  search <words>             find one, in the public Commons and on this machine
  show <name>                its functions, with examples
  add <name> [--to module]   link it to a module and pin it in kgraph.lock
  verify                     check every skill on this machine again
  new <name>                 start a skill in commons/<name>/1.0.0
  check <folder>             the admission gate: would the Commons take this skill?
  publish <folder>           write a catalog that any web server can host

The public Commons is ${registry.PUBLIC}. KGRAPHIT_COMMONS=<folder or address>,... puts your own first.`;

const show = e => { console.log(`${c.bold(e.ref)}  ${e.description}`); for (const fn of Object.keys(e.functions)) { const f = e.functions[fn]; console.log(`    ${registry.signature(e, fn)}${f.doc ? c.dim(`  ${f.doc}`) : ''}`); } };
const report = (ref, failures, digest) => { console.log(`${failures.length ? c.red('FAILED') : c.green('PASSED')}  ${ref}  ${c.dim(digest ? `sha256:${digest.slice(0, 16)}` : '')}`); failures.forEach(f => console.log(`    ${f}`)); return failures.length; };

async function run(args, findRoot) {
  const [command, ...rest] = args._;
  if (!command || command === 'help') return console.log(HELP);
  if (command === 'search') {
    const { hits, problems } = await registry.search(rest.join(' '));
    hits.slice(0, 6).forEach(show);
    if (!hits.length) console.log('Nothing in the Commons fits. To make one: kgbuild commons new <name>');
    problems.forEach(p => console.error(c.yellow(`Could not ask ${p}`)));
    return 0;
  }
  if (command === 'show' || command === 'add') {
    const ref = await registry.resolve(rest[0] || fail(`Use: kgbuild commons ${command} <name>`)), skill = local.find(ref) || await registry.fetchSkill(ref);
    if (command === 'show') {
      console.log(`${c.bold(ref)}  ${skill.contract.description}\n${c.dim(`sha256:${skill.digest}`)}`);
      for (const [fn, f] of Object.entries(skill.contract.functions)) { console.log(`\n${skill.alias}.${fn}(${f.params.join(', ')}) -> ${f.result}   ${f.doc || ''}`); for (const [a, r] of f.examples) console.log(`  ${skill.alias}.${fn}(${a.map(x => JSON.stringify(x)).join(', ')})  ${c.dim('=')}  ${JSON.stringify(r)}`); }
      return 0;
    }
    const root = path.join(findRoot(), '.kgraph'), files = readContract(root);
    const modules = [...files].flatMap(([file, doc]) => doc.clauses.filter(x => x.body['@type'] === 'Module').map(x => ({ file, doc, node: x.body })));
    const pick = args.to ? modules.filter(m => [m.node['@id'], m.node.implements].includes(args.to)) : modules;
    if (pick.length !== 1) fail(`${args.to ? `There is no module ${args.to}` : 'Say which module may use it'}: --to ${modules.map(m => m.node['@id']).join(' or --to ')}`);
    const { file, doc, node } = pick[0], name = ref.split('@')[0];
    const uses = [...(node.uses || []).filter(u => u.split('@')[0] !== name), ref];
    node.uses = uses;
    writeFile(path.join(root, file), documents.render(doc));
    const { ok, issues, model } = analyze(files), lock = files.get('kgraph.lock');
    writeFile(path.join(root, 'kgraph.lock'), `${pretty({ ...(lock ? lock.clauses[0].body : expectedLock(model)), commons: expectedLock(model).commons })}\n`);
    console.log(`${c.green('Linked')}  ${ref} to ${node['@id']}, pinned at sha256:${skill.digest.slice(0, 16)}`);
    for (const [fn, f] of Object.entries(skill.contract.functions)) console.log(`    ${skill.alias}.${fn}(${f.params.join(', ')}) -> ${f.result}`);
    if (!ok) { console.log(c.yellow('\nThe contract does not hold together yet, for other reasons:')); printIssues(issues.filter(i => i.level === 'error')); }
    return 0;
  }
  if (command === 'verify') { let bad = 0; for (const ref of local.list()) bad += report(ref, await registry.verify(ref), local.find(ref).digest); return bad ? 1 : 0; }
  if (command === 'new') {
    const name = rest[0]; if (!/^[a-z][a-z0-9-]*$/.test(name || '')) fail('Use: kgbuild commons new <lowercase-name>');
    const dir = path.resolve('commons', name, '1.0.0'), alias = name.split('-')[0];
    if (fs.existsSync(dir)) fail(`${dir} already exists`);
    writeFile(path.join(dir, 'skill.json'), `${pretty({ '@id': `commons:${name}`, '@type': 'Skill', alias, description: '', functions: { run: { doc: '', params: ['string'], result: 'string', examples: [] } } })}\n`);
    writeFile(path.join(dir, 'js.mjs'), 'export const run = text => text;\n');
    console.log(`Started ${path.relative(process.cwd(), dir)}\nWrite the examples first, then: kgbuild commons check ${path.relative(process.cwd(), dir).split(path.sep).join('/')}`);
    return 0;
  }
  if (command === 'check') {
    const dir = path.resolve(rest[0] || fail('Use: kgbuild commons check <folder>/<name>/<version>')), ref = `commons:${path.basename(path.dirname(dir))}@${path.basename(dir)}`;
    if (!/^commons:[a-z][a-z0-9-]*@\d+\.\d+\.\d+$/.test(ref)) fail('A skill lives in a folder like commons/text-search/1.0.0');
    const failures = await registry.gate(ref, dir, { others: local.list().map(local.find) });
    return report(ref, failures, failures.length ? '' : local.read(ref, dir).digest) ? 1 : 0;
  }
  if (command === 'publish') { const all = await registry.writeCatalog(path.resolve(rest[0] || fail('Use: kgbuild commons publish <folder>'))); console.log(`Published ${all.length} skills to ${rest[0]}`); return 0; }
  return fail(`Unknown command "commons ${command}". Try: kgbuild commons help`);
}
module.exports = { run };
