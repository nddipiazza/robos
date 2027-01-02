#!/usr/bin/env node
'use strict';
// Keeps the sections of a HOAAC record and what a person has reviewed.
// A review belongs to the words that were read: when the section's file changes, it is pending again.
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const HELP = `review.cjs sections <page.html> [--tag h2]    add the page's sections to the record, as AI origin
review.cjs list                               show where every section stands
review.cjs origin <id> human|ai               say where a section started
review.cjs file <id> <file>                   name the source file a section is written in
review.cjs reviewed <id> --how "<what the person did>" [--by <name>]
review.cjs pending <id>                       take a review back
review.cjs whole <id>                         the title of the whole piece: shows how many sections are reviewed
review.cjs check                              set sections that changed since their review to pending

  --record <file>   default hoaac.json. Section files are relative to its folder.`;

const textOf = html => html.replace(/<[^>]+>/g, '').replace(/&(lt|gt|quot|#39|nbsp|amp);/g, (_, e) => ({ lt: '<', gt: '>', quot: '"', '#39': "'", nbsp: ' ', amp: '&' })[e]).replace(/\s+/g, ' ').trim();
const status = s => s.whole ? 'whole piece' : s.origin === 'human' ? 'human origin' : s.review === 'reviewed' ? 'AI origin, human reviewed' : 'AI origin, review pending';
const hash = file => crypto.createHash('sha256').update(fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n')).digest('hex').slice(0, 16);

// Sections whose words changed after a person read them.
function outdated(record, folder) {
  return record.sections.filter(s => s.review === 'reviewed' && s.file && s.reviewed?.hash !== hash(path.resolve(folder, s.file)));
}

function sectionsOf(html, tag) {
  return [...html.matchAll(new RegExp(`<${tag}\\b[^>]*\\sid="([^"]+)"[^>]*>([\\s\\S]*?)</${tag}>`, 'gi'))].map(m => {
    const heading = /^h[1-6]$/i.test(tag) ? m[2] : (m[2].match(/<h[1-6]\b[^>]*>([\s\S]*?)<\/h[1-6]>/i) || [])[1];
    return { id: m[1], title: textOf(heading || m[1]) };
  });
}

function main(argv) {
  const args = { _: [] };
  for (let i = 0; i < argv.length; i++) if (argv[i].startsWith('--')) args[argv[i].slice(2)] = argv[++i]; else args._.push(argv[i]);
  const [command, id, value] = args._;
  if (!['sections', 'list', 'origin', 'file', 'reviewed', 'pending', 'whole', 'check'].includes(command)) { console.log(HELP); return; }
  const file = path.resolve(args.record || 'hoaac.json');
  const folder = path.dirname(file);
  const record = JSON.parse(fs.readFileSync(file, 'utf8'));
  const save = () => fs.writeFileSync(file, JSON.stringify(record, null, 2) + '\n');
  const section = () => {
    const s = record.sections.find(x => x.id === id);
    if (!s) throw new Error(`There is no section ${id}.`);
    return s;
  };

  if (command === 'sections') {
    const found = sectionsOf(fs.readFileSync(id, 'utf8'), args.tag || 'h2');
    if (!found.length) throw new Error(`The page has no <${args.tag || 'h2'}> with an id.`);
    const old = new Map(record.sections.map(s => [s.id, s]));
    record.sections = found.map(s => ({ origin: 'ai', review: 'pending', ...old.get(s.id), ...s }));
    for (const s of old.keys()) if (!found.some(f => f.id === s)) console.log(`Gone from the page: ${s}`);
    save();
  } else if (command === 'origin') {
    if (!['human', 'ai'].includes(value)) throw new Error('The origin is "human" or "ai".');
    section().origin = value; save();
  } else if (command === 'file') {
    if (!fs.existsSync(path.resolve(folder, value || ''))) throw new Error(`There is no file ${value}.`);
    section().file = value; save();
  } else if (command === 'reviewed') {
    if (!args.how) throw new Error('Say with --how what the person did to review it.');
    const s = section();
    s.review = 'reviewed';
    s.reviewed = { by: args.by || record.author, at: new Date().toISOString(), how: args.how, ...(s.file ? { hash: hash(path.resolve(folder, s.file)) } : {}) };
    save();
  } else if (command === 'pending') {
    const s = section();
    s.review = 'pending'; delete s.reviewed; save();
  } else if (command === 'whole') {
    const s = section();
    s.whole = true; s.review = 'pending'; delete s.reviewed; save();
  } else if (command === 'check') {
    for (const s of outdated(record, folder)) { console.log(`Changed since its review: ${s.id}`); s.review = 'pending'; delete s.reviewed; }
    save();
  }
  for (const s of record.sections) console.log(`${s.id}  ${status(s)}  ${s.title}`);
}

module.exports = { outdated, sectionsOf };
if (require.main === module) { try { main(process.argv.slice(2)); } catch (e) { console.error(e.message); process.exitCode = 1; } }
