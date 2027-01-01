#!/usr/bin/env node
'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const readline = require('node:readline');
const { Repo, home, readJson, writeJson } = require('../lib/core/repo');
const { diffFiles, clauseIndex, changeLines, semver, bump } = require('../lib/core/diff');
const { clauseText } = require('../lib/core/documents');
const { GitRepo, openRepo } = require('../lib/core/git-repo');
const { origins } = require('../lib/core/origin');
const { Remote, parseUrl, request, saveToken } = require('../lib/core/remote');
const { identity } = require('../lib/core/keys');
const { analyze } = require('../lib/build/targets');
const { c, parse, fail, main, printIssues } = require('../lib/cli-kit');

const HELP = `kgraphit: version control for contracts. It works like git, but the unit is a clause, not a line.

start      init [dir]                    clone <url> [dir]
work       status                        add <path...>            restore <path...>
           commit -m <message> [-a]      fmt                      check [--sources]
look       log [clause] [-n N]           show [revision]          diff [a] [b] [--staged]
           log <clause> also says where the clause comes from
branch     branch [name] [-d name]       switch [-c] <branch>     merge <branch> | --abort
           resolve <clause> --ours | --theirs | --edited
review     review                        what was checked, what was found, what is left
           review help                   start a pass, verify, raise and decide issues
version    semver [from] [to]            tag [name]
share      login <url>                   remote create <url>      remote add <name> <url>
           fetch                         pull
           push [branch] [--tags] [--force]
           propose -t <title> [-b text] [--into main]
in git     git setup [--undo]            have Git merge and compare contracts by clause
           git trust [--name <n>]        count your receipts: kgbuild test then leaves one to commit
           git verify [<commit>] --against <branch> [--review]
                                         is it proven, by somebody the branch trusts?
agents     skills [folder]               give an AI agent the skills to write clauses
other      config user.name <value>      object <digest>

Build and test with kgbuild. Host repositories with kgforge.`;

const short = h => (h ? h.slice(0, 10) : 'nothing');
const MARK = { added: c.green('+'), removed: c.red('-'), changed: c.yellow('~'), moved: c.cyan('>') };
const listChanges = changes => changes.forEach(x => console.log(`  ${MARK[x.change]} ${x.id}  ${c.dim(x.change === 'moved' ? `${x.from} -> ${x.file}` : x.file)}`));
function printDiff(changes) {
  for (const x of changes) {
    console.log(`${MARK[x.change]} ${c.bold(x.id)}  ${c.dim(x.file)}`);
    for (const [m, line] of changeLines(x)) console.log(m === '@' ? `    ${c.cyan(line)}` : m === '+' ? c.green(`    + ${line}`) : m === '-' ? c.red(`    - ${line}`) : `      ${line}`);
    console.log();
  }
}
function ask(question, hidden) {
  if (!process.stdin.isTTY) return new Promise(resolve => { let s = ''; process.stdin.on('data', d => { s += d; }).on('end', () => resolve(s.split(/\r?\n/)[0])); });
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  if (hidden) rl._writeToOutput = t => { if (t.startsWith(question)) process.stdout.write(question); };
  return new Promise(resolve => rl.question(question, a => { rl.close(); if (hidden) console.log(); resolve(a); }));
}
/** A clean clause merge can still be wrong as a whole (one side drops what the other starts using), so look. */
function afterMerge(repo) {
  const { issues, ok } = analyze(repo.work());
  if (ok) return console.log('Prove the combination with: kgbuild test');
  printIssues(issues.filter(i => i.level === 'error'));
  console.log(c.yellow('The clauses merged, but together they no longer form a valid contract. Fix this before you push.'));
}

/** For what Git does itself when it keeps the contract. */
function native() {
  const repo = openRepo();
  return repo instanceof GitRepo ? fail('Git keeps this contract, so use git for this. kgraphit has check, fmt, diff, show, log <clause>, semver and review here') : repo;
}

const COMMANDS = {
  init(argv) {
    const { _: [dir = '.'] } = parse(argv);
    console.log(`Created a kgraphit repository in ${Repo.init(dir).root}\nPut your contract in .kgraph/`);
  },
  async clone(argv) {
    const { _: [url, dir] } = parse(argv);
    const { name } = parseUrl(url || fail('Use: kgraphit clone <url> [dir]')), target = path.resolve(dir || name);
    if (fs.existsSync(target) && fs.readdirSync(target).length) fail(`${target} is not empty`);
    const existed = fs.existsSync(target), repo = Repo.init(target);
    try {
      repo.config = { remotes: { origin: url.replace(/\/$/, '') } };
      const { objects, branches } = await new Remote(repo).fetch();
      const branch = branches.main ? 'main' : Object.keys(branches)[0];
      if (branch) { repo.setHead(`ref: refs/heads/${branch}`); repo.setRef(`heads/${branch}`, branches[branch]); repo.materialize(repo.files(branches[branch])); }
      console.log(`Cloned into ${target} (${objects} objects)`);
    } catch (e) { for (const d of existed ? ['.kgraph', '.kgraphit'] : ['']) fs.rmSync(path.join(target, d), { recursive: true, force: true }); throw e; }
  },
  status(argv) {
    parse(argv);
    const repo = native(), { staged, unstaged, merge, branch, head } = repo.status();
    console.log(`On ${branch ? `branch ${c.bold(branch)}` : `revision ${short(head)}`}${head ? '' : ' (no revisions yet)'}`);
    const upstream = branch && repo.ref(`remotes/origin/${branch}`);
    if (upstream && upstream !== head) {
      const count = (from, to) => { const known = new Set([...repo.store.history(from)].map(r => r.hash)); return [...repo.store.history(to)].filter(r => !known.has(r.hash)).length; };
      console.log(`${count(upstream, head)} ahead of and ${count(head, upstream)} behind origin/${branch}`);
    }
    if (merge) { console.log(`\nMerging ${merge.name}`); merge.conflicts.forEach(x => console.log(`  ${c.red('!')} ${x.id}`)); if (merge.conflicts.length) console.log(c.dim('  Decide each: kgraphit resolve <clause> --ours | --theirs | --edited')); }
    if (staged.length) { console.log('\nStaged for commit'); listChanges(staged); }
    if (unstaged.length) { console.log('\nNot staged'); listChanges(unstaged); }
    if (!staged.length && !unstaged.length && !merge) console.log('Nothing to commit');
  },
  add(argv) { const { _: p } = parse(argv); native().add(p.length ? p : fail('Use: kgraphit add <path...>')); },
  restore(argv) { const { _: p } = parse(argv); native().restore(p.length ? p : fail('Use: kgraphit restore <path...>')); },
  fmt(argv) { parse(argv); const f = openRepo().format(); console.log(f.length ? f.map(x => `formatted ${x}`).join('\n') : 'Everything is in canonical form'); },
  skills(argv) {
    const root = () => { try { return openRepo().root; } catch { return process.cwd(); } }; // a new app has no contract yet
    const to = path.resolve(parse(argv)._[0] || path.join(root(), '.agents', 'skills')), from = path.join(__dirname, '..', '..', '..', 'plugins', 'robos', 'skills');
    const names = fs.existsSync(from) ? fs.readdirSync(from).filter(n => n.startsWith('kgraphit-')) : [];
    if (!names.length) fail('The agent skills come with the RobOS repository, in plugins/robos/skills');
    for (const n of names) fs.cpSync(path.join(from, n), path.join(to, n), { recursive: true });
    console.log(`${names.map(n => `added ${n}`).join('\n')}\nin ${to}. Tell your agent to start with kgraphit-start for a new app, or kgraphit-change for a change`);
  },
  check(argv) {
    const args = parse(argv, { flags: ['sources'] }), files = openRepo().work(), { issues, targets, ok } = analyze(files);
    printIssues(issues);
    if (!ok) return 1;
    console.log(`${c.green('The contract holds together')}: ${targets.size} targets`);
    const { without, total } = origins(files);
    if (!args.sources) return console.log(c.dim(`${total - without.length} of ${total} clauses say where they come from${without.length ? '. List the others: kgraphit check --sources' : ''}`));
    if (!without.length) return console.log('Every clause says where it comes from');
    console.log(`\n${without.length} of ${total} clauses do not say where they come from:`);
    for (const x of without) console.log(`  ${x.id}  ${c.dim(x.file)}`);
    return 1;
  },
  commit(argv) {
    const args = parse(argv, { values: ['m'], flags: ['a'], alias: { message: 'm', all: 'a' } }), repo = native();
    if (args.a) repo.add([repo.contract]);
    const message = args.m || repo.merge?.message, revision = repo.commit(message);
    const { parents } = repo.store.revision(revision), changes = diffFiles(repo.files(parents[0]), repo.files(revision));
    const proven = repo.receipt(repo.graphOf(revision));
    console.log(`[${repo.branch || 'detached'} ${short(revision)}] ${message.split('\n')[0]}\n  ${changes.length} clause(s) changed${proven ? `, ${c.green('proven')}` : ''}`);
    if (!proven) console.log(c.dim('  Not proven yet. Run: kgbuild test'));
  },
  log(argv) {
    // An error names a step, like petstore:orders/place#create. Its history is that of the clause.
    const args = parse(argv, { values: ['n'] }), repo = openRepo(), clause = args._[0]?.includes(':') ? args._[0].split('#')[0] : null;
    if (!clause && repo instanceof GitRepo) fail('Name a clause, like petstore:Pet. For everything else there is git log');
    const tip = clause || !args._[0] ? repo.head : repo.resolve(args._[0]);
    if (!tip) return console.log('No revisions yet');
    const names = {};
    for (const [kind, prefix] of [['heads', ''], ['tags', 'tag '], ['remotes', '']]) for (const [n, h] of Object.entries(repo.refs(kind))) (names[h] ||= []).push(prefix + n);
    const work = clause && repo.work();
    if (clause && clauseIndex(work).has(clause)) {
      const from = origins(work).of(clause);
      for (const s of from) console.log(`${c.bold('from')}  ${[s.text, s.url && c.cyan(s.url)].filter(Boolean).join('  ')}${s.via.length ? c.dim(`  (through ${s.via.join(', ')})`) : ''}`);
      console.log(from.length ? '' : c.dim('It does not say where it comes from\n'));
    }
    let left = Number(args.n || Infinity), found = false;
    for (const r of repo.store.history(tip)) {
      if (clause) {
        const at = rev => (rev ? clauseIndex(repo.files(rev)).get(clause)?.digest : undefined), now = at(r.hash);
        if (r.parents.length ? r.parents.some(p => at(p) === now) : now === undefined) continue;
      }
      if (left-- <= 0) break;
      found = true;
      console.log(`${c.yellow(short(r.hash))}${names[r.hash] ? c.cyan(` (${names[r.hash].join(', ')})`) : ''}${repo.receipt(repo.graphOf(r.hash)) ? c.green(' proven') : ''}  ${r.message.split('\n')[0]}\n  ${c.dim(`${r.author.name}, ${r.at.slice(0, 16).replace('T', ' ')}`)}`);
    }
    if (clause && !found) fail(`No revision touches ${clause}`);
  },
  show(argv) {
    const repo = openRepo(), name = parse(argv)._[0] || 'HEAD';
    if (name.includes(':')) return console.log(clauseText((clauseIndex(repo.work()).get(name.split('#')[0]) || fail(`There is no clause ${name}`)).body));
    const hash = repo.resolve(name), r = repo.store.revision(hash);
    console.log(`${c.yellow(`revision ${hash}`)}\nauthor   ${r.author.name} <${r.author.email}>\ndate     ${r.at}\ngraph    ${repo.graphOf(hash)}\n\n    ${r.message.replace(/\n/g, '\n    ')}\n`);
    printDiff(diffFiles(repo.files(r.parents[0]), repo.files(hash)));
  },
  diff(argv) {
    const args = parse(argv, { flags: ['staged'] }), repo = openRepo(), [a, b] = args._;
    printDiff(args.staged ? diffFiles(repo.files(repo.head), repo.index())
      : diffFiles(a ? repo.files(repo.resolve(a)) : repo.index(), b ? repo.files(repo.resolve(b)) : repo.work()));
  },
  branch(argv) {
    const args = parse(argv, { values: ['d'] }), repo = native();
    if (args.d) {
      if (args.d === repo.branch) fail('You are on that branch');
      const tip = repo.ref(`heads/${args.d}`) || fail(`There is no branch ${args.d}`);
      if (!repo.store.isAncestor(tip, repo.head) && repo.ref(`remotes/origin/${args.d}`) !== tip) fail(`${args.d} has revisions that are nowhere else. Merge or push it first`);
      repo.setRef(`heads/${args.d}`, null);
      return console.log(`Deleted ${args.d} (was ${short(tip)})`);
    }
    if (args._[0]) {
      if (repo.ref(`heads/${args._[0]}`)) fail(`Branch ${args._[0]} already exists`);
      return repo.setRef(`heads/${args._[0]}`, repo.head || fail('Commit something first'));
    }
    for (const [n, h] of Object.entries(repo.refs('heads'))) console.log(`${n === repo.branch ? c.green('* ' + n) : `  ${n}`}  ${c.dim(short(h))}`);
  },
  switch(argv) {
    const args = parse(argv, { flags: ['c'] }), name = args._[0] || fail('Use: kgraphit switch [-c] <branch>');
    native().switchTo(name, { create: args.c });
    console.log(`Now on ${name}`);
  },
  merge(argv) {
    const args = parse(argv, { flags: ['abort'] }), repo = native();
    if (args.abort) { repo.abortMerge(); return console.log('Merge abandoned'); }
    return COMMANDS._merged(repo, repo.mergeFrom(args._[0] || fail('Use: kgraphit merge <branch>')));
  },
  _merged(repo, out) {
    if (out.result === 'current') { console.log('Already up to date'); return 0; }
    if (out.result === 'fast-forward') { console.log(`Moved forward to ${short(out.revision)}`); return 0; }
    if (out.result === 'merged') { console.log(`Merged as ${short(out.revision)}`); afterMerge(repo); return 0; }
    console.log('Both sides changed these clauses:');
    for (const x of out.conflicts) {
      console.log(`\n${c.red('!')} ${c.bold(x.id)}`);
      const show = (side, y) => { console.log(`  ${side}:`); for (const [m, l] of y ? changeLines({ change: x.base ? 'changed' : 'added', kind: y.body.text === undefined ? 'jsonld' : 'text', before: x.base?.body, after: y.body }) : [['-', '(deleted)']]) if (m !== ' ') console.log(`    ${m === '@' ? c.cyan(l) : `${m} ${l}`}`); };
      show('ours', x.ours); show('theirs', x.theirs);
    }
    console.log('\nDecide each with: kgraphit resolve <clause> --ours | --theirs | --edited\nThen: kgraphit commit');
    return 1;
  },
  resolve(argv) {
    const args = parse(argv, { flags: ['ours', 'theirs', 'edited'] }), sides = ['ours', 'theirs', 'edited'].filter(s => args[s]);
    if (!args._[0] || sides.length !== 1) fail('Use: kgraphit resolve <clause> --ours | --theirs | --edited');
    const left = native().resolveConflict(args._[0], sides[0]);
    console.log(left ? `${left} clause(s) left` : 'All decided. Finish with: kgraphit commit');
  },
  git(argv) { return require('../lib/git').run(argv); },
  review(argv) { return require('../lib/review-cli').run(argv, openRepo); },
  semver(argv) {
    const repo = openRepo(), [from, to] = parse(argv)._;
    const base = from || Object.keys(repo.refs('tags')).filter(t => /^v\d+\.\d+\.\d+$/.test(t)).sort((a, b) => b.localeCompare(a, 'en', { numeric: true }))[0] || fail('No version tag yet. Name a revision to compare with');
    const { level, reasons } = semver(diffFiles(repo.files(repo.resolve(base)), to ? repo.files(repo.resolve(to)) : repo.work()));
    for (const l of ['major', 'minor', 'patch']) for (const r of reasons.filter(x => x.level === l)) console.log(`${l.padEnd(6)} ${r.id}  ${c.dim(r.why)}`);
    console.log(`\nChange since ${base}: ${c.bold(level)}${/^v\d/.test(base) ? `  next version ${c.bold(bump(base, level))}` : ''}`);
  },
  tag(argv) {
    const repo = native(), name = parse(argv)._[0];
    if (!name) return console.log(Object.keys(repo.refs('tags')).join('\n') || 'No tags');
    if (repo.ref(`tags/${name}`)) fail(`Tag ${name} already exists. Released versions do not move`);
    repo.setRef(`tags/${name}`, repo.head || fail('Commit something first'));
    console.log(`Tagged ${short(repo.head)} as ${name}`);
  },
  config(argv) {
    const [key, value] = parse(argv)._, file = path.join(home(), 'config.json');
    if (!['user.name', 'user.email'].includes(key)) fail('You can set user.name and user.email');
    const all = readJson(file, {}), field = key.slice(5);
    if (value === undefined) return console.log(all.user?.[field] || '');
    writeJson(file, { ...all, user: { ...all.user, [field]: value } });
  },
  async remote(argv) {
    const args = parse(argv, { values: ['description'], flags: ['private'] }), [verb, name, url] = args._, repo = native(), config = repo.config;
    if (!verb) return Object.entries(config.remotes).forEach(([n, u]) => console.log(`${n}  ${u}`));
    if (verb === 'create') {
      const r = parseUrl(name || fail('Use: kgraphit remote create <url> [--private] [--description text]'));
      const made = await request(r.origin, 'POST', '/api/v1/repos', { name: r.name, description: args.description, private: args.private });
      config.remotes.origin = `${r.origin}/${made.owner}/${made.name}`;
      repo.config = config;
      return console.log(`Created ${config.remotes.origin} and set it as origin`);
    }
    if (verb !== 'add' || !url) fail('Use: kgraphit remote add <name> <url>');
    parseUrl(url);
    config.remotes[name] = url.replace(/\/$/, '');
    repo.config = config;
  },
  async login(argv) {
    const args = parse(argv, { values: ['user'] });
    const { origin } = new URL(URL.canParse(args._[0] || '') ? args._[0] : fail('Use: kgraphit login <url> [--user name]'));
    const user = args.user || await ask('User: '), password = process.env.KGRAPHIT_PASSWORD || await ask('Password: ', true);
    const { token } = await request(origin, 'POST', '/api/v1/tokens', { user, password, name: `kgraphit on ${os.hostname()}`, key: identity().publicKey });
    saveToken(origin, user, token);
    console.log(`Signed in to ${origin} as ${user}. Your signing key is registered there`);
  },
  async fetch(argv) {
    parse(argv);
    const { objects, updates } = await new Remote(native()).fetch();
    console.log(updates.length ? updates.map(([b, a, z]) => `origin/${b}  ${short(a)} -> ${z ? short(z) : 'deleted'}`).join('\n') : 'Up to date', objects ? c.dim(`(${objects} objects)`) : '');
  },
  async pull(argv) {
    parse(argv);
    const repo = native(), branch = repo.branch || fail('Switch to a branch first');
    repo.assertClean('pull');
    await new Remote(repo).fetch();
    if (!repo.ref(`remotes/origin/${branch}`)) fail(`origin has no branch ${branch}`);
    return COMMANDS._merged(repo, repo.mergeFrom(`origin/${branch}`));
  },
  async push(argv) {
    const args = parse(argv, { flags: ['tags', 'force'] }), repo = native(), remote = new Remote(repo);
    const branch = args._[0] || repo.branch || fail('Name a branch to push');
    const { sent, old, hash, proven } = await remote.push('heads', branch, { force: args.force });
    console.log(old === hash ? `${branch} is up to date` : `${branch}  ${short(old)} -> ${short(hash)}  ${c.dim(`(${sent} objects)`)}`);
    console.log(proven ? c.green('Sent with its signed receipt') : c.dim('No receipt: run kgbuild test, then push again'));
    if (args.tags) for (const t of Object.keys(repo.refs('tags'))) { const r = await remote.push('tags', t); if (r.old !== r.hash) console.log(`tag ${t}`); }
  },
  async propose(argv) {
    const args = parse(argv, { values: ['t', 'b', 'into'], alias: { title: 't', body: 'b' } }), repo = native(), remote = new Remote(repo);
    const source = repo.branch || fail('Switch to a branch first'), into = args.into || 'main';
    if (source === into) fail(`You are on ${into}. Propose from another branch: kgraphit switch -c my-change`);
    await remote.push('heads', source);
    const p = await remote.api('POST', '/proposals', { title: args.t || repo.store.revision(repo.head).message.split('\n')[0], body: args.b || '', source, target: into });
    console.log(`Proposal ${p.number}: ${remote.origin}/${remote.owner}/${remote.name}/proposals/${p.number}`);
  },
  object(argv) { const repo = native(), [d] = parse(argv)._; console.log(JSON.stringify(repo.store.get(repo.store.expand(d || '') || fail('No such object')), null, 2)); },
};

main(() => {
  const [name, ...argv] = process.argv.slice(2);
  if (!name || ['help', '--help', '-h'].includes(name)) return console.log(HELP);
  if (['build', 'test', 'run', 'query'].includes(name)) fail(`Building is a separate tool. Try: kgbuild ${name}`);
  if (name.startsWith('_') || !Object.hasOwn(COMMANDS, name)) fail(`Unknown command "${name}". Try: kgraphit help`);
  return COMMANDS[name](argv);
});
