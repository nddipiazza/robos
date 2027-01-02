#!/usr/bin/env node
'use strict';
// Reads what a person typed in Codex and Claude Code sessions into a HOAAC record (hoaac.json).
// Nothing leaves the computer. Run without arguments for help.
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const readline = require('node:readline');

const HELP = `collect.cjs find <words...>            list sessions where you typed any of these words
collect.cjs add --session <id> [...]   add a session's messages to the record

  --record <file>   the record to create or extend (default hoaac.json)
  --session <id>    a session id, or the start of one; repeat it for more sessions
  --title, --author, --timezone          set once, on a new record
  --since, --until  only take messages in this range (ISO dates)
  --logs <dir>      look for session logs here (default: ~/.codex and ~/.claude)`;

function parseArgs(argv) {
  const args = { _: [], session: [] };
  for (let i = 0; i < argv.length; i++) {
    if (!argv[i].startsWith('--')) { args._.push(argv[i]); continue; }
    const name = argv[i].slice(2);
    const value = argv[++i];
    if (value === undefined) throw new Error(`--${name} needs a value`);
    if (name === 'session') args.session.push(value); else args[name] = value;
  }
  return args;
}

function logFiles(root) {
  const roots = root ? [root] : ['.codex/sessions', '.codex/archived_sessions', '.claude/projects'].map(d => path.join(os.homedir(), d));
  const walk = dir => fs.existsSync(dir) ? fs.readdirSync(dir, { withFileTypes: true }).flatMap(e => {
    const file = path.join(dir, e.name);
    if (e.isDirectory()) return e.name === 'subagents' ? [] : walk(file);
    return e.name.endsWith('.jsonl') ? [file] : [];
  }) : [];
  return roots.flatMap(walk);
}

// Agent apps wrap what a person typed in context of their own. Keep only the person's words.
function unwrap(raw) {
  let text = raw.replace(/<system-reminder>[\s\S]*?<\/system-reminder>/g, '').trim();
  if (!text || /^<(environment_context|user_instructions|task-notification|command-|local-command|bash-)/.test(text)) return null;
  if (/^# AGENTS\.md instructions/.test(text) || /^Side conversation boundary/.test(text) || /^\[Request interrupted/.test(text)) return null;

  const out = {};
  if (text.startsWith('<send_user_message_question_reply>')) {
    try {
      const [reply] = JSON.parse(text.slice(text.indexOf('['), text.lastIndexOf(']') + 1));
      return { text: tidy(reply.answer), asked: tidy(reply.question) };
    } catch { return null; }
  }
  const request = text.indexOf('## My request:');
  if (text.startsWith('# Browser comments:')) {
    const head = request < 0 ? text : text.slice(0, request);
    out.notes = head.split(/## User Comment \d+/).slice(1).map(block => {
      const note = { text: tidy(block.split(/^Comment:\r?\n/m)[1] || '') };
      const selected = block.match(/^Selected text: "([\s\S]*?)"\s*\r?\n(?=[A-Z][\w ]*:)/m);
      const target = block.match(/^Target: "([\s\S]*?)"\s*\r?\n/m);
      let on = (selected || target || [])[1];
      if (on) {
        on = on.replace(/\\n/g, '\n').replace(/\\t/g, '\t').replace(/\\"/g, '"').trim();
        if (!selected && on.length >= 78) on += '…';
        if (on.length > 2 && !/^(img|Selected browser region)$/.test(on)) note.on = on;
      }
      const page = block.match(/^Page URL: (\S+)/m);
      if (page) note.page = page[1];
      return note;
    }).filter(n => n.text);
    text = request < 0 ? '' : text.slice(request + 14).split(/The next image is/)[0];
  } else if (text.startsWith('# Files mentioned by the user:') && request >= 0) {
    text = text.slice(request + 14);
  }
  text = tidy(text);
  if (text) out.text = text;
  return out.text || (out.notes && out.notes.length) ? out : null;
}

// Undo the Markdown escapes that chat boxes add, so the words read as they were typed.
function tidy(text) {
  return String(text).replace(/\r\n/g, '\n').replace(/&#x20;/g, ' ').replace(/&#x9;/g, '\t').replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
    .replace(/\\([_~*#])/g, '$1').replace(/\\$/gm, '').replace(/\[(https?:[^\]\s]+)\]\(\1\)/g, '$1').replace(/\n{3,}/g, '\n\n').trim();
}

const PRIVATE = [
  ['local path', /(?:[A-Za-z]:\\+Users\\+|\/(?:home|Users)\/)[^\s"'`<>)\]]*[^\s"'`<>)\].,;:!?]/g],
  ['email address', /[\w.+-]+@[\w-]+\.[\w.-]*\w/g],
  ['secret', /\b(?:sk-[\w-]{16,}|gh[pousr]_\w{20,}|github_pat_\w{20,}|AKIA[0-9A-Z]{16}|xox[abprs]-[\w-]{10,}|eyJ[\w-]{10,}\.[\w-]{10,}\.[\w-]+)/g],
  ['secret', /\b(?:password|passwd|api[_-]?key|secret|token)\s*[:=]\s*\S{6,}/gi],
];
function redact(value, counts) {
  if (Array.isArray(value)) return value.map(v => redact(v, counts));
  if (value && typeof value === 'object') return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, redact(v, counts)]));
  if (typeof value !== 'string') return value;
  for (const [name, pattern] of PRIVATE) {
    value = value.replace(pattern, () => { counts[name] = (counts[name] || 0) + 1; return `[${name}]`; });
  }
  return value;
}

async function readSession(file) {
  const messages = [];
  const seen = new Set();
  let agent = null;
  for await (const line of readline.createInterface({ input: fs.createReadStream(file), crlfDelay: Infinity })) {
    const codex = line.slice(0, 500).includes('"role":"user"') && line.includes('"response_item"');
    if (!codex && !line.includes('"type":"user"')) continue;
    let entry;
    try { entry = JSON.parse(line); } catch { continue; }
    let parts, id;
    if (entry.type === 'response_item' && entry.payload?.type === 'message' && entry.payload.role === 'user') {
      agent = 'Codex';
      id = entry.payload.id;
      parts = (entry.payload.content || []).filter(c => c.type === 'input_text').map(c => c.text);
    } else if (entry.type === 'user' && !entry.isMeta && !entry.isSidechain && !entry.isCompactSummary && entry.message) {
      agent = 'Claude Code';
      id = entry.uuid;
      const content = entry.message.content;
      parts = typeof content === 'string' ? [content] : (content || []).filter(c => c.type === 'text').map(c => c.text);
    } else continue;
    const message = unwrap(parts.join('\n'));
    if (!message) continue;
    const key = crypto.createHash('sha256').update(`${id || ''}${entry.timestamp}${JSON.stringify(message)}`).digest('hex').slice(0, 8);
    const repeat = `${id}|${JSON.stringify(message)}`;
    if (seen.has(repeat)) continue;
    seen.add(repeat);
    messages.push({ id: key, at: entry.timestamp, ...message });
  }
  return { agent, session: sessionId(file), messages };
}
const sessionId = file => (path.basename(file).match(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/) || [path.basename(file, '.jsonl')])[0];
const allText = m => [m.text, ...(m.notes || []).flatMap(n => [n.text, n.on, n.page])].filter(Boolean).join('\n');

async function main(argv) {
  const args = parseArgs(argv);
  const files = logFiles(args.logs);
  if (args._[0] === 'find') {
    const words = args._.slice(1).map(w => w.toLowerCase());
    if (!words.length) throw new Error('Give some words to look for, such as the title of the piece.');
    const found = (await Promise.all(files.map(readSession))).map(s => ({ ...s, hits: s.messages.filter(m => words.some(w => allText(m).toLowerCase().includes(w))) }))
      .filter(s => s.hits.length).sort((a, b) => b.hits.length - a.hits.length);
    for (const s of found) {
      console.log(`${s.session}  ${s.agent}  ${s.hits.length} of ${s.messages.length} messages  ${s.messages[0].at.slice(0, 10)} to ${s.messages.at(-1).at.slice(0, 10)}`);
      console.log(`    ${allText(s.hits[0]).replace(/\s+/g, ' ').slice(0, 140)}`);
    }
    if (!found.length) console.log('No session mentions that.');
    return;
  }
  if (args._[0] !== 'add' || !args.session.length) { console.log(HELP); return; }

  const recordFile = path.resolve(args.record || 'hoaac.json');
  const record = fs.existsSync(recordFile) ? JSON.parse(fs.readFileSync(recordFile, 'utf8'))
    : { hoaac: 1, title: args.title, author: args.author, timezone: args.timezone || Intl.DateTimeFormat().resolvedOptions().timeZone, sources: [], removed: {}, missing: [], sections: [], messages: [] };
  if (!record.title || !record.author) throw new Error('A new record needs --title and --author.');
  const known = new Map(record.messages.map(m => [m.id, m]));
  const counts = {};
  for (const wanted of args.session) {
    const matches = files.filter(f => sessionId(f).startsWith(wanted));
    if (matches.length !== 1) throw new Error(`${matches.length} sessions match ${wanted}. Use "find" to get the id.`);
    const session = await readSession(matches[0]);
    const messages = session.messages.filter(m => (!args.since || m.at >= args.since) && (!args.until || m.at <= args.until));
    let added = 0;
    for (const m of messages) if (!known.has(m.id)) { known.set(m.id, redact(m, counts)); added++; }
    if (!record.sources.some(s => s.session === session.session)) record.sources.push({ agent: session.agent, session: session.session });
    console.log(`${session.agent} ${session.session}: ${added} added, ${messages.length - added} already there`);
  }
  for (const [name, n] of Object.entries(counts)) record.removed[name] = (record.removed[name] || 0) + n;
  record.messages = [...known.values()].sort((a, b) => a.at < b.at ? -1 : 1);
  fs.writeFileSync(recordFile, JSON.stringify(record, null, 2) + '\n');
  console.log(`${record.messages.length} messages in ${path.relative(process.cwd(), recordFile) || recordFile}`);
  const removed = Object.entries(counts).map(([name, n]) => `${n} ${name}${n === 1 ? '' : /s$/.test(name) ? 'es' : 's'}`);
  console.log(removed.length ? `Removed: ${removed.join(', ')}.` : 'Nothing private was recognized.');
  console.log('Read the messages before you publish them. This only catches the obvious.');
}

module.exports = { unwrap, redact, readSession };
if (require.main === module) main(process.argv.slice(2)).catch(e => { console.error(e.message); process.exitCode = 1; });
