'use strict';
// Clause merges and clause diffs inside an ordinary Git repository.
//
// Git lets a repository name its own program to merge a file and to turn a file into text for a diff. `kgraphit git setup`
// names ours: .gitattributes says which files (shared, committed), and this clone's config says what to run (Git never
// takes programs from a commit, so every clone runs setup once). Without it, Git does what it always did.
//
// Merge, rebase, cherry-pick, revert and stash all use the merge program. The merge button of a Git host does not.
//
// `kgraphit git trust` and `kgraphit git verify` are for proof: see core/git-repo.js for the files.
const { execFileSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { parse, render, clauseDigest, DocumentError } = require('./core/documents');
const { mergeFiles } = require('./core/merge');
const { changeLines } = require('./core/diff');
const { pretty } = require('./core/canon');
const cli = require('./cli-kit');
const { GitHistory, GitRepo, PROOF } = require('./core/git-repo');
const { identity } = require('./core/keys');
const { isReviewFile } = require('./core/review-shape');
const { graphDigest } = require('./core/store');
const review = require('./core/review');
const { c, fail } = cli;

// Prose and kgraph.lock are left to Git: each is a single clause here, and lines do better than all or nothing.
const RULES = ['jsonld', 'wit', 'feature'].map(ext => `**/.kgraph/**/*.${ext} merge=kgraphit diff=kgraphit`);
const CONFLICT = 3; // Node itself exits with 1 when it cannot start, so a conflict needs a code of its own.

const contractPath = file => file.replaceAll('\\', '/').split('/.kgraph/').at(-1).replace(/^\.kgraph\//, '');
const trimCommon = sides => {
  const lines = sides.map(s => [...s]), shared = at => lines.every(l => l.length && l.at(at) === lines[0].at(at));
  const top = [], bottom = [];
  while (shared(0)) { top.push(lines[0][0]); lines.forEach(l => l.shift()); }
  while (shared(-1)) { bottom.unshift(lines[0].at(-1)); lines.forEach(l => l.pop()); }
  return { top, lines, bottom };
};

/** Write a merged file with markers around the clauses that need a person, and nothing else. */
function withMarkers(doc, conflicts, { size, ours, theirs, base }) {
  const token = i => `conflict-${i}-of-this-merge`, json = doc.kind === 'jsonld', at = new Map(conflicts.map((x, i) => [x.id, i]));
  let clauses = doc.clauses.map(k => {
    if (!at.has(k.id)) return k;
    const name = token(at.get(k.id));
    return { id: k.id, body: !json ? { text: name } : k.body.head ? { head: { [name]: 0 } } : { [name]: 0 } };
  });
  // Whichever side is picked, the list must stay valid JSON. So a clause that one side deleted does not come last.
  const deletable = k => at.has(k.id) && !(conflicts[at.get(k.id)].ours && conflicts[at.get(k.id)].theirs);
  if (json && deletable(clauses.at(-1))) {
    const i = clauses.findLastIndex((k, n) => n > 0 && !deletable(k));
    if (i > 0) clauses = [...clauses.slice(0, i), ...clauses.slice(i + 1), clauses[i]];
  }
  const block = (clause, pad, comma) => {
    if (!clause) return [];
    const { text, head } = clause.body;
    const lines = (!json ? text.split('\n').map(l => l && pad + l).join('\n')
      : head ? Object.keys(head).sort().map(k => `${pad}${JSON.stringify(k)}: ${pretty(head[k], pad.length)}`).join(',\n')
        : pad + pretty(clause.body, pad.length)).split('\n');
    if (comma) lines[lines.length - 1] += ',';
    return lines;
  };
  return render({ kind: doc.kind, clauses }).toString().split('\n').flatMap(line => {
    const hit = conflicts.findIndex((x, i) => line.includes(token(i)));
    if (hit < 0) return [line];
    const x = conflicts[hit], pad = line.match(/^ */)[0], comma = json && line.endsWith(',');
    const { top, bottom, lines: [a, b, o] } = trimCommon([x.ours, x.theirs, ...(base ? [x.base] : [])].map(k => block(k, pad, comma)));
    return [...top, `${'<'.repeat(size)} ${ours}`, ...a, ...(base ? [`${'|'.repeat(size)} ${base}`, ...o] : []), '='.repeat(size), ...b, `${'>'.repeat(size)} ${theirs}`, ...bottom];
  }).join('\n');
}

/**
 * Merge three versions of one file by clause.
 * @returns {{text:string, conflicts:object[]}} throws a DocumentError when a version is not a readable contract
 */
function mergeText(file, base, ours, theirs, marks = {}) {
  const read = (side, buffer) => {
    if (!buffer.toString().trim()) return new Map(); // both sides added the file
    try { return new Map([[file, parse(file, buffer)]]); } catch (e) { throw new DocumentError(file, `${side} cannot be read: ${e.message.replace(`${file}: `, '')}`); }
  };
  const { files, conflicts } = mergeFiles(read('the common version', base), read('our version', ours), read('their version', theirs));
  const doc = files.get(file), text = doc && render(doc).toString();
  // The text is about to replace somebody's work. Read it back and see that every clause is there.
  const same = doc && (() => { try { const back = parse(file, Buffer.from(text)).clauses; return back.length === doc.clauses.length && back.every((k, i) => k.id === doc.clauses[i].id && clauseDigest(k.body) === clauseDigest(doc.clauses[i].body)); } catch { return false; } })();
  if (!same) throw new DocumentError(file, 'the two versions are too different to merge by clause');
  const out = !conflicts.length ? text
    // While Git works out a common version of its own, nobody is there to decide. What both sides started from stands.
    : marks.internal ? render({ kind: doc.kind, clauses: doc.clauses.map(k => conflicts.find(x => x.id === k.id)?.base || k) }).toString()
      : withMarkers(doc, conflicts, { size: 7, ours: 'ours', theirs: 'theirs', ...marks });
  return { text: /\r\n/.test(ours.toString()) ? out.replace(/\n/g, '\r\n') : out, conflicts };
}

/** The text Git compares: clauses by name, in one layout, so that moving or reindenting them is no difference. */
function diffText(file, buffer) {
  const name = `file${path.extname(file)}`;
  try {
    const { clauses } = parse(name, buffer), [head, ...rest] = clauses;
    const label = id => id.replace(/^(spec|wit):[^/]*\/?/, '') || 'heading';
    const show = k => `## ${k.id.startsWith('file:') ? 'heading' : label(k.id)}\n${k.body.text ?? pretty(k.body.head || k.body)}\n`;
    return [head, ...rest.sort((a, b) => (a.id < b.id ? -1 : 1))].map(show).join('\n');
  } catch { return buffer.toString(); }
}

// --- the commands --------------------------------------------------------------------------------------------------------
const git = (args, options) => execFileSync('git', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], ...options }).trim();
const tryGit = (...args) => { try { return git(args); } catch { return ''; } };
const quoted = s => `'${s.replaceAll('\\', '/').replaceAll("'", `'\\''`)}'`;

function setup(undo) {
  let root;
  try { root = git(['rev-parse', '--show-toplevel']); } catch (e) { cli.fail(e.code === 'ENOENT' ? 'Git is not installed' : 'This is not a Git repository'); }
  const file = path.join(root, '.gitattributes'), before = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '';
  const eol = before.includes('\r\n') ? '\r\n' : '\n', lines = before.split(/\r?\n/);
  if (undo) {
    const left = lines.filter(l => !RULES.includes(l.trim())).join(eol);
    if (left !== before) { if (left.trim()) fs.writeFileSync(file, left); else fs.rmSync(file); }
    for (const s of ['merge.kgraphit', 'diff.kgraphit']) if (tryGit('config', '--local', '--get-regexp', `^${s.replace('.', '\\.')}\\.`)) git(['config', '--local', '--remove-section', s]);
    return console.log('Git merges and compares contracts by line again. Commit .gitattributes if it changed');
  }
  const missing = RULES.filter(r => !lines.some(l => l.trim() === r));
  if (missing.length) fs.writeFileSync(file, `${before}${before && !before.endsWith('\n') ? eol : ''}${missing.join(eol)}${eol}`);
  const tool = `${quoted(process.execPath)} ${quoted(path.join(__dirname, '..', 'bin', 'kgraphit.js'))}`;
  // If the tool is gone or gives up, Git's own merge by line takes over. The same goes for the text of a diff.
  const driver = `${tool.replaceAll('%', '%%')} git merge-file %O %A %B %L %P %X %Y || { [ $? -eq ${CONFLICT} ] && exit 1; echo "Merging by line instead:" %P >&2; git merge-file --marker-size=%L -L %X -L before -L %Y %A %O %B; }`;
  git(['config', '--local', 'merge.kgraphit.name', 'kgraphit: merge contracts by clause']);
  git(['config', '--local', 'merge.kgraphit.driver', driver]);
  git(['config', '--local', 'diff.kgraphit.textconv', `f() { ${tool} git text "$1" 2>/dev/null || cat "$1"; }; f`]);
  git(['config', '--local', 'diff.kgraphit.xfuncname', '^## (.*)$']);
  console.log(`Git now merges and compares contracts by clause in ${root}`);
  console.log(missing.length ? 'Commit .gitattributes. Everyone else runs this command once in their own clone' : '.gitattributes had the rules already');
}

function mergeFile([O, A, B, size, file, ours, theirs]) {
  const name = contractPath(file || cli.fail('Git runs this command. Use: kgraphit git setup'));
  const label = (s, fallback) => (!s || /^%[XY]$/.test(s) ? fallback : s); // Git before 2.44 does not fill in the names
  const [mine, other] = [label(ours, 'ours'), label(theirs, 'theirs')];
  const internal = [mine, other].every(l => l.startsWith('Temporary merge branch '));
  const base = /^z?diff3$/.test(tryGit('config', 'merge.conflictStyle')) ? 'before' : undefined;
  const { text, conflicts } = mergeText(name, fs.readFileSync(O), fs.readFileSync(A), fs.readFileSync(B), { size: Number(size) || 7, ours: mine, theirs: other, base, internal });
  fs.writeFileSync(A, text);
  if (!conflicts.length || internal) return 0;
  console.error(`Both sides changed ${conflicts.length === 1 ? 'this clause' : 'these clauses'} in ${file}:`);
  for (const x of conflicts) {
    console.error(`\n! ${x.id}`);
    for (const [who, side] of [[mine, x.ours], [other, x.theirs]]) {
      console.error(`  ${who}:`);
      const change = side ? changeLines({ change: x.base ? 'changed' : 'added', kind: side.body.text === undefined ? 'jsonld' : 'text', before: x.base?.body, after: side.body }) : [['-', '(deleted)']];
      for (const [m, l] of change) if (m !== ' ') console.error(`    ${m === '@' ? l : `${m} ${l}`}`);
    }
  }
  console.error('');
  return CONFLICT;
}

// --- proof ----------------------------------------------------------------------------------------------------------------
/** Say whose receipts count. The first key turns receipts on, and after that only somebody on the list can change it. */
function trust({ name, key, remove }) {
  let repo = null;
  for (let dir = process.cwd(); !repo; dir = path.dirname(dir)) { repo = GitRepo.at(dir); if (dir === path.dirname(dir)) break; }
  if (!repo) fail('No .kgraph/ in a Git repository here or above');
  const list = repo.trusted || [], mine = identity().publicKey, file = `.kgraph/${PROOF}/signers.json`;
  if (list.length && !list.some(s => s.key === mine)) {
    fail(`Only somebody on the list can change it. Ask ${list.map(s => s.name).join(' or ')} to run this, and to commit ${file}:\n\n  kgraphit git trust --name "${(name || repo.author.name).replaceAll('"', '')}" --key ${mine}`);
  }
  if (remove) {
    const left = list.filter(s => s.name !== remove);
    if (left.length === list.length) fail(`${remove} is not on the list. It has: ${list.map(s => s.name).join(', ') || 'nobody'}`);
    if (!left.length) fail('Somebody has to stay on the list');
    repo.setSigners(left);
    return console.log(`Took ${remove} off ${file}. Commit it. It counts once it is on the branch you protect`);
  }
  if (key) {
    let type;
    try { type = crypto.createPublicKey({ key: Buffer.from(key, 'base64'), type: 'spki', format: 'der' }).asymmetricKeyType; } catch { /* said below */ }
    if (type !== 'ed25519') fail('That is not a key. Its owner gets it from: kgraphit git trust');
    if (!name) fail('Say whose key it is: --name "Grace"');
  }
  const entry = { name: name || repo.author.name, key: key || mine };
  if (list.some(s => s.key === entry.key)) return console.log(`${file} has this key already`);
  if (list.some(s => s.name === entry.name)) fail(`There is a ${entry.name} on the list already. Use another name, or take the old key off first: --remove "${entry.name}"`);
  repo.setSigners([...list, entry]);
  console.log(`Added ${entry.name} to ${file}. Commit it. It counts once it is on the branch you protect`);
  if (!list.length) console.log('From now on, kgbuild test leaves a signed receipt to commit with each change');
  return undefined;
}

/** What a Git host asks before it takes a change. It reads commits and runs nothing from them. */
function verify({ _: [name = 'HEAD'], against, review: reviewed }) {
  if (!against) fail('Say which branch is to take it: --against origin/main');
  const repo = new GitHistory(process.cwd()), [commit, base] = [repo.resolve(name), repo.resolve(against)], bad = [];
  const no = (at, why) => { bad.push(at); console.log(`${c.red('✗')} ${at}  ${why}`); }, yes = (at, why) => console.log(`${c.green('✓')} ${at}  ${why}`);
  if (!repo.isAncestor(base, commit)) fail(`${against} has commits that this does not. Merge it first, then run kgbuild test, so the receipt is for what will be there`);
  const was = repo.contracts(base), is = repo.contracts(commit), guarded = was.map(at => [at, repo.signers(base, at)]).filter(([, s]) => s);
  if (!guarded.length) fail(`${against} trusts nobody yet. Run kgraphit git trust, and commit .kgraph/${PROOF}/signers.json there first`);
  for (const [at, signers] of guarded) {
    const label = at.replace(/\/$/, '');
    if (!is.includes(at)) { no(label, 'The contract is gone. Somebody who may overrule this check has to take that change'); continue; }
    try {
      const { files, ...proof } = repo.proof(commit, at, signers), old = repo.contractAt(base, at);
      const listed = repo.signersChange(base, commit, at);
      if (listed) (listed.ok ? yes : no)(label, `This change ${listed.what}${listed.ok ? `, signed by ${listed.by}` : '. Somebody who is trusted already has to do that with kgraphit git trust'}`);
      if (graphDigest(old) === proof.graph) yes(label, 'The contract is the same');
      else if (proof.ok) yes(label, `Proven by ${proof.by}: ${proof.scenarios} scenarios in ${proof.specs.length} specs`);
      else no(label, proof.reason);
      if (!reviewed || graphDigest(old) === proof.graph) continue;
      // Every review that is new here. One of them has to cover the change, and none may have something left to decide.
      const reviews = [...files.keys()].filter(f => isReviewFile(f) && JSON.stringify(files.get(f)) !== JSON.stringify(old.get(f))).map(f => review.read({ files, base: old, change: f.slice('reviews/'.length, -'.jsonld'.length) }));
      const open = reviews.find(r => r.left.issues.length) || (reviews.some(r => r.done) ? null : reviews[0]);
      if (!reviews.length) no(label, 'Nobody has reviewed it. Run: kgraphit review start');
      else if (open) no(label, `The review is not finished. ${review.headline(open)}`);
      else yes(label, review.headline(reviews.find(r => r.done)));
    } catch (e) { if (!['DocumentError', 'UserError'].includes(e.name)) throw e; no(label, e.message); }
  }
  for (const at of is) if (!guarded.some(([g]) => g === at)) console.log(c.yellow(`! ${at.replace(/\/$/, '')}  Not checked: ${against} names no signers for it`));
  return bad.length ? 1 : 0;
}

function run([verb, ...rest]) {
  if (verb === 'merge-file') { try { return mergeFile(rest); } catch (e) { if (e.name !== 'DocumentError') throw e; console.error(e.message); return 2; } }
  if (verb === 'text') {
    // A file with conflict markers has no clauses to show, and Git compares it with both sides. So show all three as they are.
    const text = fs.readFileSync(rest[0]);
    return void process.stdout.write(tryGit('ls-files', '--unmerged') ? text : diffText(rest[0], text));
  }
  if (verb === 'trust') return trust(cli.parse(rest, { values: ['name', 'key', 'remove'] }));
  if (verb === 'verify') return verify(cli.parse(rest, { values: ['against'], flags: ['review'] }));
  const { undo } = cli.parse(rest, { flags: ['undo'] });
  if (verb !== 'setup') fail('Use: kgraphit git setup [--undo] | trust | verify --against <branch>');
  return setup(undo);
}

module.exports = { run, mergeText, diffText, RULES };
