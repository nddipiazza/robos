'use strict';
// Clause merges and clause diffs inside an ordinary Git repository.
//
// Git lets a repository name its own program to merge a file and to turn a file into text for a diff. `kgraphit git setup`
// names ours: .gitattributes says which files (shared, committed), and this clone's config says what to run (Git never
// takes programs from a commit, so every clone runs setup once). Without it, Git does what it always did.
//
// Merge, rebase, cherry-pick, revert and stash all use the merge program. The merge button of a Git host does not.
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { parse, render, clauseDigest, DocumentError } = require('./core/documents');
const { mergeFiles } = require('./core/merge');
const { changeLines } = require('./core/diff');
const { pretty } = require('./core/canon');
const cli = require('./cli-kit');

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

function run([verb, ...rest]) {
  if (verb === 'merge-file') { try { return mergeFile(rest); } catch (e) { if (e.name !== 'DocumentError') throw e; console.error(e.message); return 2; } }
  if (verb === 'text') {
    // A file with conflict markers has no clauses to show, and Git compares it with both sides. So show all three as they are.
    const text = fs.readFileSync(rest[0]);
    return void process.stdout.write(tryGit('ls-files', '--unmerged') ? text : diffText(rest[0], text));
  }
  const { undo } = cli.parse(rest, { flags: ['undo'] });
  if (verb !== 'setup') cli.fail('Use: kgraphit git setup [--undo]');
  return setup(undo);
}

module.exports = { run, mergeText, diffText, RULES };
