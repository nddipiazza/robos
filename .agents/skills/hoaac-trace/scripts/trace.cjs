#!/usr/bin/env node
'use strict';
// Connects the messages in a HOAAC record to the sections they are about and the commits they led to.
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const HELP = `trace.cjs suggest              list each message with the commits that followed it
trace.cjs apply <links.json>   write the links you settled on, with the text before and after
trace.cjs check                verify every link in the record

  --record <file>    default hoaac.json
  --path <path>      only look at commits that touch this path; repeat it for more
  --minutes <n>      how long after a message a commit still counts (default 30)
  --public <ref>     commits must be on this ref, so readers can open them (default origin/main)

links.json maps a message id to what it changed. Every field is optional:
  { "3f9a01bc": { "sections": ["chapter-3"], "commit": "046e28ab", "passage": "words now in the piece",
                  "draft": "1423342f", "file": "book/chapter-3.md" } }
"draft" names the commit to take the before and after from, when the public commit holds only built files.`;

function parseArgs(argv) {
  const args = { _: [], path: [] };
  for (let i = 0; i < argv.length; i++) {
    if (!argv[i].startsWith('--')) { args._.push(argv[i]); continue; }
    const name = argv[i].slice(2);
    const value = argv[++i];
    if (value === undefined) throw new Error(`--${name} needs a value`);
    if (name === 'path') args.path.push(value); else args[name] = value;
  }
  return args;
}
const git = (...a) => execFileSync('git', a, { encoding: 'utf8', maxBuffer: 1 << 28, stdio: ['ignore', 'pipe', 'pipe'] }).trim();
const minutesBetween = (from, to) => Math.round((new Date(to) - new Date(from)) / 60000);
const say = m => [m.text, ...(m.notes || []).map(n => n.text)].filter(Boolean).join(' / ').replace(/\s+/g, ' ').slice(0, 150);

function commitInfo(ref, publicRef) {
  let line;
  try { line = git('log', '-1', '--format=%h%x09%cI%x09%s', ref); } catch { throw new Error(`There is no commit ${ref}.`); }
  const [hash, date, subject] = line.split('\t');
  if (publicRef) {
    try { git('merge-base', '--is-ancestor', ref, publicRef); } catch { throw new Error(`Commit ${ref} is not on ${publicRef}, so readers can't open it.`); }
  }
  return { hash, date, subject };
}

const plain = line => line.replace(/^#+\s+|^\s*(?:[-*]|\d+\.)\s+/, '').replace(/!?\[([^\]]*)\]\([^)]*\)/g, '$1').replace(/\*\*|`/g, '').trim();
// The prose a commit took out and put in. Long changes are cut, and the record says so.
function beforeAndAfter(ref, files) {
  const diff = git('show', '--format=', '--unified=0', '--no-ext-diff', ref, '--', ...files);
  const before = [], after = [];
  for (const line of diff.split('\n')) {
    if (/^(---|\+\+\+) /.test(line)) continue;
    const text = plain(line.slice(1));
    if (!text) continue;
    if (line[0] === '-') before.push(text);
    if (line[0] === '+') after.push(text);
  }
  const moved = new Set(before.filter(t => after.includes(t)));
  const cut = list => {
    const kept = [];
    let length = 0;
    for (const t of list.filter(t => !moved.has(t))) {
      if (length + t.length > 900 && kept.length) return { kept, cut: true };
      kept.push(t); length += t.length;
    }
    return { kept, cut: false };
  };
  const b = cut(before), a = cut(after);
  return { before: b.kept, after: a.kept, ...(b.cut || a.cut ? { shortened: true } : {}) };
}

function check(record, publicRef) {
  const problems = [];
  const sections = new Set(record.sections.map(s => s.id));
  for (const s of record.sections) {
    if (!['human', 'ai'].includes(s.origin)) problems.push(`Section ${s.id}: origin must be "human" or "ai".`);
    if (s.origin === 'ai' && !['reviewed', 'pending'].includes(s.review)) problems.push(`Section ${s.id}: review must be "reviewed" or "pending".`);
  }
  for (const m of record.messages) {
    for (const s of m.sections || []) if (!sections.has(s)) problems.push(`Message ${m.id} points to an unknown section ${s}.`);
    if (m.commit) try {
      const c = commitInfo(m.commit, publicRef);
      if (new Date(c.date) < new Date(m.at)) problems.push(`Message ${m.id} came after commit ${m.commit}, so it can't have led to it.`);
    } catch (e) { problems.push(`Message ${m.id}: ${e.message}`); }
  }
  return problems;
}

function main(argv) {
  const args = parseArgs(argv);
  const file = path.resolve(args.record || 'hoaac.json');
  const publicRef = args.public || 'origin/main';
  const command = args._[0];
  if (!['suggest', 'apply', 'check'].includes(command)) { console.log(HELP); return; }
  const record = JSON.parse(fs.readFileSync(file, 'utf8'));

  if (command === 'suggest') {
    const window = Number(args.minutes || 30);
    const last = record.messages.at(-1);
    const log = git('log', publicRef, '--reverse', '--format=%h%x09%cI%x09%s', `--since=${record.messages[0].at}`, `--until=${new Date(+new Date(last.at) + window * 60000).toISOString()}`, '--', ...args.path);
    const commits = log ? log.split('\n').map(l => l.split('\t')) : [];
    for (const m of record.messages) {
      console.log(`${m.id}  ${m.at.slice(0, 16)}  ${m.commit ? `[${m.commit}] ` : ''}${say(m)}`);
      if (m.commit) continue;
      for (const [hash, date, subject] of commits) {
        const after = minutesBetween(m.at, date);
        if (new Date(date) > new Date(m.at) && after <= window) console.log(`      ${hash}  ${after} min later  ${subject}`);
      }
    }
    return;
  }
  if (command === 'apply') {
    if (!args._[1]) throw new Error('Name the links file.');
    const links = JSON.parse(fs.readFileSync(args._[1], 'utf8'));
    const byId = new Map(record.messages.map(m => [m.id, m]));
    for (const [id, link] of Object.entries(links)) {
      const m = byId.get(id);
      if (!m) throw new Error(`There is no message ${id}.`);
      if (link.sections) m.sections = link.sections;
      if (link.passage) m.passage = link.passage;
      if (!link.commit) continue;
      const c = commitInfo(link.commit, publicRef);
      Object.assign(m, { commit: c.hash, change: c.subject.replace(/^\w+(\([^)]*\))?!?:\s*/, ''), minutes: minutesBetween(m.at, c.date) });
      if (link.file) Object.assign(m, beforeAndAfter(link.draft || link.commit, [].concat(link.file)));
    }
    fs.writeFileSync(file, JSON.stringify(record, null, 2) + '\n');
  }
  const problems = check(record, publicRef);
  problems.forEach(p => console.error(p));
  const count = key => record.messages.filter(m => m[key] && m[key].length).length;
  console.log(`${record.messages.length} messages: ${count('sections')} tied to a section, ${count('commit')} to a commit, ${count('passage')} to a passage.`);
  if (problems.length) process.exitCode = 1;
}

module.exports = { beforeAndAfter, check };
if (require.main === module) { try { main(process.argv.slice(2)); } catch (e) { console.error(e.message); process.exitCode = 1; } }
