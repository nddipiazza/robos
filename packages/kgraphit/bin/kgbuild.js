#!/usr/bin/env node
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { Repo, readContract, writeFile, UserError } = require('../lib/core/repo');
const { GitRepo, openRepo } = require('../lib/core/git-repo');
const { digest, pretty } = require('../lib/core/canon');
const { analyze, expectedLock, targetKey, bundle } = require('../lib/build/targets');
const engine = require('../lib/build/engine');
const registry = require('../lib/commons/registry');
const { Remote } = require('../lib/remote/client');
const { c, parse, fail, main, printIssues } = require('../lib/cli-kit');

const HELP = `kgbuild: build and test a contract. The build graph comes from .kgraph/; there are no BUILD files.

  kgbuild build [targets]         write a runnable bundle to kgraphit-out/js
  kgbuild test [targets]          run specs in a sandbox; unchanged specs come from the cache
  kgbuild run [app] [-- options]  build and start the app (options: --port, --host, --data file.json)
  kgbuild export <folder>         write the app as static files that need no server (data stays in the tab)
  kgbuild query <expr>            //...   deps(//app:x)   rdeps(//domain:X)
  kgbuild affected <revision>     which targets differ from a revision, without building
  kgbuild lock                    pin the toolchain and skills this contract uses
  kgbuild commons <command>       find, link, check and share tested tools (kgbuild commons help)
  kgbuild clean [--expunge]       remove kgraphit-out (and the shared test cache)

Targets: //...  //specs:all  //services:pets
Options: --mode=js|native  --jobs=N  --nocache

Remote: workers make the components and run the specs, and everyone shares the results.
  --remote=grpc://host:8980         any Remote Execution API v2 service, or your own: kgworker serve
  --remote-instance=NAME            --remote-properties=pool=small,OSFamily=linux
  --credential-helper=PROGRAM       a Bazel credential helper, or KGBUILD_REMOTE_HEADER="name: value"
KGBUILD_REMOTE sets a default remote.`;

/** .kgraph/ here or above, with or without version control around it. */
function findRoot() {
  for (let dir = process.cwd(); ; dir = path.dirname(dir)) {
    if (fs.existsSync(path.join(dir, '.kgraph'))) return dir;
    if (dir === path.dirname(dir)) throw new UserError('No .kgraph/ here or above');
  }
}

main(async () => {
  const [command, ...argv] = process.argv.slice(2);
  if (!command || ['help', '--help', '-h'].includes(command)) return console.log(HELP);
  const args = parse(argv, { values: ['mode', 'jobs', 'remote', 'remote-instance', 'remote-properties', 'credential-helper', 'to'], flags: ['nocache', 'expunge'] });
  const mode = args.mode || 'js';
  if (mode === 'native') fail('Native mode is not built yet. JavaScript mode is the only one that works: --mode=js');
  if (mode !== 'js') fail(`Unknown mode "${mode}". Use js`);
  const jobs = args.jobs === undefined ? undefined : Number(args.jobs);
  if (jobs !== undefined && !(Number.isInteger(jobs) && jobs > 0)) fail('--jobs must be a positive number');

  if (command === 'commons') return require('../lib/commons/cli').run(args, findRoot);

  const root = findRoot(), out = path.join(root, 'kgraphit-out');
  if (command === 'clean') {
    fs.rmSync(out, { recursive: true, force: true });
    if (args.expunge) fs.rmSync(path.join(engine.cacheDir(), 'tests'), { recursive: true, force: true });
    return console.log(`Removed kgraphit-out${args.expunge ? ' and the test cache' : ''}`);
  }
  if (!['build', 'test', 'run', 'export', 'query', 'affected', 'lock'].includes(command)) fail(`Unknown command "${command}". Try: kgbuild help`);

  const files = readContract(path.join(root, '.kgraph'));
  for (const ref of await registry.ensure(files)) console.log(`${c.green('Fetched')}  ${ref} from the Commons`);
  const start = Date.now();
  const { model, issues, ok, targets } = analyze(files);
  printIssues(issues);
  if (!ok) { console.error(`\n${c.red('Build refused:')} ${issues.filter(i => i.level === 'error').length} problem(s) in the contract`); return 1; }

  const lock = expectedLock(model);
  if (command === 'lock') { writeFile(path.join(root, '.kgraph', 'kgraph.lock'), pretty(lock) + '\n'); return console.log('Wrote .kgraph/kgraph.lock'); }

  if (command === 'query') {
    const q = args._.join(' ') || '//...', m = q.match(/^(deps|rdeps)\((.+)\)$/);
    const roots = engine.select(targets, [m ? m[2].trim() : q]);
    const seen = new Set();
    const next = l => (m[1] === 'deps' ? targets.get(l).deps : [...targets.values()].filter(t => t.deps.includes(l)).map(t => t.label));
    const visit = l => { if (seen.has(l)) return; seen.add(l); if (m) next(l).forEach(visit); };
    roots.forEach(visit);
    return console.log([...seen].sort().join('\n'));
  }
  if (command === 'affected') {
    const repo = openRepo(root), before = analyze(repo.files(repo.resolve(args._[0] || 'HEAD'))).targets;
    const changed = [...targets.keys()].filter(l => !before.has(l) || targetKey(before, l) !== targetKey(targets, l));
    const gone = [...before.keys()].filter(l => !targets.has(l));
    changed.forEach(l => console.log(`${before.has(l) ? 'changed' : 'new    '}  ${l}`));
    gone.forEach(l => console.log(`removed  ${l}`));
    return console.log(c.dim(`${changed.length + gone.length} of ${targets.size} targets affected`));
  }

  // From here on the pins matter: a build uses exactly the toolchain and skills the contract was locked to.
  if (!model.lock) fail('There is no kgraph.lock. Create it with: kgbuild lock');
  if (digest(model.lock) !== digest(lock)) {
    const drift = [...(model.lock.toolchain?.js === lock.toolchain.js ? [] : ['the JavaScript toolchain']),
      ...Object.keys({ ...model.lock.commons, ...lock.commons }).filter(k => model.lock.commons?.[k] !== lock.commons[k])];
    fail(`kgraph.lock does not match: ${drift.join(', ')}. If the change is intended, run: kgbuild lock`);
  }

  if (command === 'run') {
    const label = args._[0] || `//app:${model.package.name}`;
    if (targets.get(label)?.kind !== 'app') fail(`${label} is not an app target`);
    engine.build(targets, [label], out);
    const options = [...(args.rest || [])], extra = Number(process.versions.node.split('.')[0]) >= 25 ? ['--allow-net', '--disable-warning=ExperimentalWarning'] : [];
    const i = options.indexOf('--data');
    if (i >= 0) {
      const data = options[i + 1] = path.resolve(options[i + 1] || fail('--data needs a file'));
      fs.mkdirSync(path.dirname(data), { recursive: true });
      extra.push(...[data, `${data}.tmp`].flatMap(f => [`--allow-fs-read=${f}`, `--allow-fs-write=${f}`]));
    }
    const [node, opts] = engine.sandboxed(path.join(out, 'js'), 'server.mjs', options, extra);
    const child = spawn(process.execPath, node, { ...opts, stdio: 'inherit' });
    for (const s of ['SIGINT', 'SIGTERM']) process.on(s, () => child.kill(s));
    return new Promise(resolve => child.on('exit', code => resolve(code ?? 0)));
  }

  if (command === 'export') {
    const label = `//static:${model.package.name}`, to = path.resolve(args._[0] || fail('Use: kgbuild export <folder>'));
    if (!targets.has(label)) fail('This contract has no screens to export');
    if (fs.existsSync(to) && fs.readdirSync(to).length && !fs.existsSync(path.join(to, 'app', 'compose.mjs'))) fail(`${to} holds something else. Pick an empty folder`);
    fs.rmSync(to, { recursive: true, force: true });
    const files = bundle(targets, label);
    for (const [file, content] of files) writeFile(path.join(to, file), content);
    return console.log(`Exported ${files.size} files to ${path.relative(process.cwd(), to) || '.'}. Put them on any web server`);
  }

  const labels = engine.select(targets, args._);
  console.log(c.dim(`Analyzed ${targets.size} targets from ${[...files.values()].reduce((n, d) => n + d.clauses.length, 0)} clauses in ${Date.now() - start} ms (mode: ${mode})`));
  const address = args.remote || process.env.KGBUILD_REMOTE;
  let remote = null;
  if (address) {
    const properties = Object.fromEntries((args['remote-properties'] || '').split(',').filter(Boolean).map(p => { const i = p.indexOf('='); if (i < 1) fail('--remote-properties looks like pool=small,OSFamily=linux'); return [p.slice(0, i), p.slice(i + 1)]; }));
    remote = await new Remote({ url: address, instance: args['remote-instance'], properties, helper: args['credential-helper'], header: process.env.KGBUILD_REMOTE_HEADER }).connect();
  }
  const where = r => c.dim(r.shared ?? r.cached ? '(remote cache)' : `${r.ms} ms on ${r.worker}`);
  try {
  const made = remote ? await engine.buildRemotely(targets, labels, { contract: files, model, remote, fresh: Boolean(args.nocache), onResult: r => console.log(`${c.green('MADE')}    ${r.label.padEnd(24)} ${`${r.files} file${r.files === 1 ? '' : 's'}`.padEnd(12)} ${where(r)}`) }) : [];
  const built = engine.build(targets, labels, out);
  if (built.files) console.log(`${c.green('Built')}  ${built.files} files, ${built.written} changed  ${c.dim(path.relative(process.cwd(), path.join(out, 'js')) || '.')}`);
  if (command === 'build') return 0;

  const results = await engine.test(targets, labels, {
    out, jobs, remote, cache: !args.nocache,
    onResult: r => {
      console.log(`${r.ok ? c.green('PASSED') : c.red('FAILED')}  ${r.label.padEnd(24)} ${r.scenarios ? `${r.scenarios.length} scenarios` : 'crashed'}  ${r.worker ? where(r) : c.dim(r.cached ? '(cached)' : `${r.ms} ms`)}`);
      if (r.crash) console.log(r.crash.replace(/^/gm, '    '));
      for (const s of r.scenarios || []) if (!s.ok) console.log(`    ${c.bold(s.title)}\n      ${s.step}\n      ${c.red(s.message)}\n      ${c.dim(s.id)}`);
    },
  });
  if (!results.length) fail('None of those targets is a spec');
  const bad = results.filter(r => !r.ok).length, cached = results.filter(r => r.cached).length;
  console.log(`${bad ? c.red(`${bad} of ${results.length} specs failed`) : c.green(`${results.length} specs passed`)}${cached ? c.dim(`, ${cached} from cache`) : ''}`);
  const actions = [...made.map(r => r.cached), ...results.filter(r => r.worker).map(r => r.shared)], hits = actions.filter(Boolean).length;
  if (remote) console.log(c.dim(`${actions.length} remote actions: ${actions.length - hits} ran, ${hits} from the shared cache`));
  const all = [...targets.values()].filter(t => t.kind === 'test').length === results.length;
  if (!bad && all && fs.existsSync(path.join(root, '.kgraphit'))) {
    const repo = new Repo(root), receipt = engine.makeReceipt(files, results, repo.author);
    repo.saveReceipt(receipt);
    console.log(`${c.green('Receipt')}  graph ${receipt.body.graph.slice(0, 12)} is proven and signed`);
  }
  const kept = !bad && all && GitRepo.at(root);
  if (kept?.trusted) {
    const receipt = engine.makeReceipt(files, results, kept.author), { file, trusted } = kept.saveReceipt(receipt, files);
    console.log(`${c.green('Receipt')}  graph ${receipt.body.graph.slice(0, 12)} is proven and signed. Commit ${file} with the change`);
    if (!trusted) console.log(c.yellow('Your key is not in .kgraph/.proof/signers.json, so this receipt does not count yet. What to do: kgraphit git trust'));
  }
  return bad ? 1 : 0;
  } finally { remote?.close(); }
});
