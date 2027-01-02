'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');

const skills = path.resolve(__dirname, '../../../../plugins/robos/skills');
const script = name => path.join(skills, `hoaac-${name}`, 'scripts', `${name}.cjs`);
const { unwrap, redact } = require(script('collect'));
const { inject } = require(script('publish'));

const SESSION = '11111111-2222-3333-4444-555555555555';
const CLAUDE = '99999999-2222-3333-4444-555555555555';
const codexLine = (at, text, id) => JSON.stringify({ timestamp: at, type: 'response_item', payload: { type: 'message', role: 'user', id, content: [{ type: 'input_text', text }] } });

// A small article with its own repository, one Codex session and one Claude Code session.
function project(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'hoaac-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const git = (at, ...a) => execFileSync('git', ['-c', 'user.name=Sam', '-c', 'user.email=sam@example.test', '-c', 'core.autocrlf=false', ...a], { cwd: dir, encoding: 'utf8', env: { ...process.env, GIT_COMMITTER_DATE: at, GIT_AUTHOR_DATE: at } }).trim();
  const run = (name, ...a) => spawnSync(process.execPath, [script(name), ...a], { cwd: dir, encoding: 'utf8' });
  const write = (name, text) => { fs.mkdirSync(path.dirname(path.join(dir, name)), { recursive: true }); fs.writeFileSync(path.join(dir, name), text); };
  git('2026-01-01T09:00:00Z', 'init', '-q', '-b', 'main');
  write('bread.md', '# Bread\n\nLeave the dough until it is ready.\n');
  git('2026-01-01T09:00:00Z', 'add', 'bread.md');
  git('2026-01-01T09:00:00Z', 'commit', '-qm', 'docs: first draft');
  write('bread.md', '# Bread\n\nLeave the dough until a finger leaves a dent.\n');
  git('2026-01-01T10:04:00Z', 'commit', '-qam', 'docs: say when the dough is ready');
  write('logs/rollout-' + SESSION + '.jsonl', [
    codexLine('2026-01-01T08:00:00Z', '<environment_context>cwd</environment_context>', 'a'),
    codexLine('2026-01-01T08:01:00Z', 'write a guide about bread. my notes are in /home/sam/bread/notes.txt, ask sam@example.test', 'b'),
    codexLine('2026-01-01T10:00:00Z', 'how do i know it is ready?? <script>alert(1)</script>', 'c'),
    codexLine('2026-01-01T10:00:00Z', 'how do i know it is ready?? <script>alert(1)</script>', 'c'),
  ].join('\n'));
  write('logs/' + CLAUDE + '.jsonl', [
    JSON.stringify({ type: 'user', uuid: 'd', timestamp: '2026-01-02T08:00:00Z', message: { content: 'bread title is boring' } }),
    JSON.stringify({ type: 'user', uuid: 'e', timestamp: '2026-01-02T08:01:00Z', isMeta: true, message: { content: 'bread, added by the app' } }),
    JSON.stringify({ type: 'user', uuid: 'f', timestamp: '2026-01-02T08:02:00Z', message: { content: [{ type: 'tool_result', content: 'bread' }] } }),
  ].join('\n'));
  write('page.html', '<!doctype html><html><body><h1>Bread</h1><h2 id="why">Why I bake</h2><p>I like it.</p><h2 id="rise">Let it rise</h2><p>Leave the dough until a <em>finger</em> leaves a dent.</p></body></html>');
  const record = () => JSON.parse(fs.readFileSync(path.join(dir, 'hoaac.json'), 'utf8'));
  const collect = () => run('collect', 'add', '--logs', 'logs', '--title', 'Bread', '--author', 'Sam', '--timezone', 'UTC', '--session', SESSION.slice(0, 8), '--session', CLAUDE.slice(0, 8));
  return { dir, git, run, write, record, collect };
}

test('collects what the person typed, once, and takes private data out', t => {
  const p = project(t);
  assert.match(p.run('collect', 'find', 'bread', '--logs', 'logs').stdout, /11111111[\s\S]*99999999|99999999[\s\S]*11111111/);
  assert.equal(p.collect().status, 0);
  const first = p.record();
  assert.deepEqual(first.messages.map(m => m.text), [
    'write a guide about bread. my notes are in [local path], ask [email address]',
    'how do i know it is ready?? <script>alert(1)</script>',
    'bread title is boring',
  ]);
  assert.deepEqual(first.removed, { 'local path': 1, 'email address': 1 });
  p.collect();
  assert.deepEqual(p.record(), first);
});

test('reads notes left on a page and answers to questions', () => {
  const note = unwrap('# Browser comments:\n\n## User Comment 1\nPage URL: https://example.test/#rise\nSelected text: "until it is ready"\nTarget: "p"\nComment:\nhow long is that\n\n## My request:\nfix it');
  assert.deepEqual(note, { notes: [{ text: 'how long is that', on: 'until it is ready', page: 'https://example.test/#rise' }], text: 'fix it' });
  assert.deepEqual(unwrap('<send_user_message_question_reply>\n[{"question":"Which oven?","answer":"gas"}]\n</send_user_message_question_reply>'), { text: 'gas', asked: 'Which oven?' });
  assert.equal(unwrap('<environment_context>x</environment_context>'), null);
});

test('removes keys and passwords', () => {
  const counts = {};
  assert.equal(redact('use sk-abcdefghijklmnop1234 and password: hunter22', counts), 'use [secret] and [secret]');
  assert.deepEqual(counts, { secret: 2 });
});

test('goes from a session log to a page that holds its own proof', t => {
  const p = project(t);
  p.collect();
  assert.match(p.run('review', 'sections', 'page.html').stdout, /rise {2}AI origin, review pending/);
  const ask = p.record().messages[1].id;
  assert.match(p.run('trace', 'suggest', '--public', 'main').stdout, /4 min later {2}docs: say when the dough is ready/);
  p.write('links.json', JSON.stringify({ [ask]: { sections: ['rise'], commit: p.git('', 'rev-parse', 'HEAD'), file: 'bread.md', passage: 'a finger leaves a dent' } }));
  const applied = p.run('trace', 'apply', 'links.json', '--public', 'main');
  assert.equal(applied.status, 0, applied.stderr);
  const m = p.record().messages[1];
  assert.deepEqual([m.minutes, m.change, m.before, m.after], [4, 'say when the dough is ready', ['Leave the dough until it is ready.'], ['Leave the dough until a finger leaves a dent.']]);

  p.run('review', 'origin', 'why', 'human');
  assert.equal(p.run('publish', 'page.html', '--commits', 'https://example.test/commit/').status, 0);
  const once = fs.readFileSync(path.join(p.dir, 'page.html'), 'utf8');
  assert.match(once, /<h2 id="why">Why I bake<\/h2><!-- hoaac:begin --><div class="hoaac-label"><span class="hoaac-state hoaac-human">Human origin/);
  assert.match(once, /leaves a dent\.<\/p><!-- hoaac:begin --><aside class="hoaac-note"/);
  assert.match(once, /AI origin · Human review pending/);
  assert.match(once, /href="#proof"[^>]*>Prove human origins/);
  assert.match(once, /https:\/\/example\.test\/commit\/[0-9a-f]+/);
  assert.equal(once.match(/<li data-sections/g).length, 3);
  assert.doesNotMatch(once, /<script>alert/);
  p.run('publish', 'page.html', '--commits', 'https://example.test/commit/');
  assert.equal(fs.readFileSync(path.join(p.dir, 'page.html'), 'utf8'), once);
});

test('refuses a link to a commit that is older than the message or not public', t => {
  const p = project(t);
  p.collect();
  const [, , last] = p.record().messages;
  p.write('links.json', JSON.stringify({ [last.id]: { commit: p.git('', 'rev-parse', 'HEAD') } }));
  const old = p.run('trace', 'apply', 'links.json', '--public', 'main');
  assert.equal(old.status, 1);
  assert.match(old.stderr, /came after commit/);
  p.git('2026-01-03T00:00:00Z', 'checkout', '-qb', 'private');
  p.git('2026-01-03T00:00:00Z', 'commit', '-q', '--allow-empty', '-m', 'docs: x');
  p.write('links.json', JSON.stringify({ [last.id]: { commit: p.git('', 'rev-parse', 'HEAD') } }));
  assert.match(p.run('trace', 'apply', 'links.json', '--public', 'main').stderr, /is not on main/);
});

test('a review ends when the section changes', t => {
  const p = project(t);
  p.collect();
  p.run('review', 'sections', 'page.html');
  p.run('review', 'file', 'rise', 'bread.md');
  assert.equal(p.run('review', 'reviewed', 'rise').status, 1);
  assert.match(p.run('review', 'reviewed', 'rise', '--how', 'baked it').stdout, /rise {2}AI origin, human reviewed/);
  assert.match(p.run('review', 'check').stdout, /rise {2}AI origin, human reviewed/);
  p.write('bread.md', '# Bread\n\nSomething else.\n');
  assert.match(p.run('review', 'check').stdout, /Changed since its review: rise[\s\S]*rise {2}AI origin, review pending/);
});

test('a reviewed section says so, and the title only counts them', () => {
  const at = '2026-01-01T00:00:00Z';
  const record = { author: 'Sam', sources: [{ agent: 'Codex' }], messages: [{ id: 'x', at, text: 'hi', sections: ['a', 't'] }], sections: [
    { id: 't', title: 'T', origin: 'ai', review: 'pending', whole: true },
    { id: 'a', title: 'A', origin: 'ai', review: 'reviewed' }, { id: 'b', title: 'B', origin: 'ai', review: 'pending' }] };
  const { html } = inject('<body><h1 id="t">T</h1><h2 id="a">A</h2><h2 id="b">B</h2></body>', record);
  assert.match(html, /<h1 id="t">T<\/h1>.{0,80}hoaac-reviewed">1 of 2 sections human reviewed</);
  assert.match(html, /<h2 id="a">A<\/h2>.{0,80}hoaac-reviewed">Human reviewed<\/span><span>AI origin<\/span><button[^>]*>See the prompt behind this</);
  assert.match(html, /<h2 id="b">B<\/h2>.{0,80}hoaac-pending">AI origin · Human review pending</);
});

test('says when the page no longer holds a passage', () => {
  const record = { author: 'Sam', sources: [{ agent: 'Codex' }], sections: [{ id: 'a', title: 'A', origin: 'ai', review: 'pending' }], messages: [{ id: 'x', at: '2026-01-01T00:00:00Z', text: 'hi', sections: ['a'], passage: 'gone' }] };
  const result = inject('<body><h2 id="a">A</h2><p>new</p></body>', record);
  assert.equal(result.warnings.length, 1);
  assert.match(result.html, /hi<\/p>/);
  assert.throws(() => inject('<body></body>', record), /no element with the id "a"/);
});
