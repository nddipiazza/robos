'use strict';
// A file is an ordered list of clauses. A clause is the unit of identity, diff, merge and review.
//
//   .jsonld   one clause per node in @graph, named by its @id
//   .wit      one clause per type or function, named wit:<interface>/<item>
//   .feature  one clause per scenario, named spec:<file>/<scenario>
//   other     one clause for the whole file, named file:<path>
//
// parse() and render() round-trip: render(parse(x)) is the canonical text of x.
const path = require('node:path');
const { digest, sha256, canonical, pretty, inline, lf } = require('./canon');
const { isReviewFile, reviewProblem } = require('./review-shape');
const { sourceProblem } = require('./origin');

const ASSET = /\.(svg|png|jpe?g|webp)$/i;
const kindOf = file => file === 'kgraph.lock' || file.endsWith('.jsonld') ? 'jsonld'
  : file.endsWith('.wit') ? 'wit' : file.endsWith('.feature') ? 'feature'
    : file.endsWith('.md') ? 'text' : ASSET.test(file) ? 'asset' : null;
const slug = s => s.normalize('NFKD').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

class DocumentError extends Error {
  constructor(file, message) { super(`${file}: ${message}`); this.name = 'DocumentError'; this.file = file; }
}

function assertContract(file) {
  const safe = segment => /^[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9_-])?$/.test(segment)
    && !/^(con|prn|aux|nul|com\d|lpt\d)(\.|$)/i.test(segment);
  if (typeof file !== 'string' || file.length > 200 || !file.split('/').every(safe)) {
    throw new DocumentError(String(file), 'unsafe path. Use letters, digits, ".", "_" and "-"');
  }
  if (!kindOf(file)) {
    throw new DocumentError(file, 'not a contract. A kgraphit repository holds .jsonld, .wit, .feature, .md and image files; '
      + 'programs are derived by kgbuild and never tracked');
  }
}

/** @returns {{kind:string, clauses:{id:string, body:any}[]}} */
function parse(file, buffer) {
  assertContract(file);
  const kind = kindOf(file);
  if (isReviewFile(file) && kind !== 'jsonld') throw new DocumentError(file, reviewProblem(file, []));
  if (kind === 'asset') {
    const isSvg = /\.svg$/i.test(file);
    if (isSvg && /<script|<foreignObject|\son\w+\s*=|javascript:/i.test(buffer.toString('utf8'))) {
      throw new DocumentError(file, 'SVG assets may not contain scripts, event handlers or foreignObject');
    }
    const body = isSvg ? { text: lf(buffer.toString('utf8')) } : { base64: buffer.toString('base64') };
    return { kind, clauses: [{ id: `file:${file}`, body }] };
  }
  const text = lf(buffer.toString('utf8'));
  // Left by a merge in a Git repository. A feature would otherwise take them for a line of its description.
  if (kind !== 'text' && /^(<{7,}|>{7,}) /m.test(text)) throw new DocumentError(file, 'a merge left a conflict here. Decide it, and remove the lines with <<<<<<<, ======= and >>>>>>>');
  let clauses;
  if (kind === 'jsonld') clauses = parseJsonLd(file, text);
  else if (kind === 'wit') clauses = parseWit(file, text);
  else if (kind === 'feature') clauses = parseFeature(file, text);
  else clauses = [{ id: `file:${file}`, body: { text: text.trimEnd() + '\n' } }];
  const seen = new Set();
  for (const { id, body } of clauses) {
    if (seen.has(id)) throw new DocumentError(file, `clause ${id} is defined twice`);
    seen.add(id);
    if (id.startsWith('review:') && !isReviewFile(file)) throw new DocumentError(file, `${id} belongs in reviews/`);
    const problem = !isReviewFile(file) && sourceProblem(body, kind);
    if (problem) throw new DocumentError(file, `${id}: ${problem}`);
  }
  const problem = isReviewFile(file) && reviewProblem(file, clauses);
  if (problem) throw new DocumentError(file, problem);
  return { kind, clauses };
}

function render(doc) {
  if (doc.kind === 'asset' || doc.kind === 'text') {
    const [{ body }] = doc.clauses;
    return body.base64 !== undefined ? Buffer.from(body.base64, 'base64') : Buffer.from(body.text);
  }
  const text = doc.kind === 'jsonld' ? renderJsonLd(doc.clauses)
    : doc.kind === 'wit' ? renderWit(doc.clauses) : renderFeature(doc.clauses);
  return Buffer.from(text);
}

// Ids end up in URLs, generated comments and terminals, so they stay within a plain alphabet.
function checkId(file, id) {
  if (typeof id !== 'string' || !/^[a-z][a-z0-9-]*:[A-Za-z0-9][A-Za-z0-9._\/-]*$/.test(id) || /^(wit|spec|file):/.test(id)) {
    throw new DocumentError(file, `@id ${JSON.stringify(id)} must look like petstore:pets/find`);
  }
}
function parseJsonLd(file, text) {
  let json;
  // Sorting keys here means nothing downstream, generated code included, can depend on how a file happened to be typed.
  try { json = JSON.parse(canonical(JSON.parse(text))); } catch (e) { throw new DocumentError(file, `invalid JSON: ${e.message}`); }
  if (!json || typeof json !== 'object' || Array.isArray(json)) throw new DocumentError(file, 'expected a JSON object');
  if (json['@id'] !== undefined) checkId(file, json['@id']);
  if (!Array.isArray(json['@graph'])) return [{ id: json['@id'] || `file:${file}`, body: json }];
  const { '@graph': graph, ...head } = json;
  return [{ id: `file:${file}`, body: { head } }, ...graph.map((node, i) => {
    if (typeof node?.['@id'] !== 'string') {
      throw new DocumentError(file, `@graph[${i}] has no @id. Every node needs a stable name so edits can be tracked and merged`);
    }
    checkId(file, node['@id']);
    return { id: node['@id'], body: node };
  })];
}
function renderJsonLd(clauses) {
  if (!clauses[0].body.head) return pretty(clauses[0].body) + '\n';
  const [{ body: { head } }, ...nodes] = clauses;
  const lines = Object.keys(head).sort().map(k => `  ${JSON.stringify(k)}: ${pretty(head[k], 2)}`);
  lines.push(`  "@graph": [${nodes.length ? `\n${nodes.map(n => `    ${pretty(n.body, 4)}`).join(',\n')}\n  ` : ''}]`);
  return `{\n${lines.join(',\n')}\n}\n`;
}

const tidy = lines => {
  const out = lines.map(l => l.trimEnd());
  while (out.length && !out[0]) out.shift();
  while (out.length && !out.at(-1)) out.pop();
  const indent = Math.min(...out.filter(Boolean).map(l => l.match(/^ */)[0].length));
  return out.map(l => l.slice(indent)).join('\n');
};
const indented = (text, pad = '  ') => text.split('\n').map(l => l && pad + l).join('\n');

// One interface per file, items at brace depth 1. The full grammar is checked later by graph/wit.js.
function parseWit(file, text) {
  const lines = text.split('\n');
  const open = lines.findIndex(l => /^\s*interface\s+[a-z][a-z0-9-]*\s*\{\s*$/.test(l));
  if (open < 0) throw new DocumentError(file, 'expected "interface <name> {"');
  const name = lines[open].match(/interface\s+([a-z0-9-]+)/)[1];
  const clauses = [{ id: `wit:${name}`, body: { text: tidy(lines.slice(0, open + 1)) } }];
  let depth = 1, buffer = [], end = -1;
  for (let i = open + 1; i < lines.length; i++) {
    const code = lines[i].replace(/\/\/.*$/, '');
    if (depth === 1 && code.trim() === '}') { end = i; break; }
    buffer.push(lines[i]);
    for (const c of code) if (c === '{') depth++; else if (c === '}') depth--;
    if (depth === 1 && /[;}]\s*$/.test(code)) {
      const body = tidy(buffer);
      const bare = body.replace(/^\s*\/\/.*$/gm, '').trim();
      const item = bare.match(/^(?:record|enum|type|variant|flags)\s+([a-z][a-z0-9-]*)/) || bare.match(/^([a-z][a-z0-9-]*)\s*:/);
      const id = item ? item[1] : bare.startsWith('use ') ? `use-${slug(bare.slice(4).split('.')[0])}` : null;
      if (!id) throw new DocumentError(file, `cannot read the declaration "${bare.split('\n')[0]}"`);
      clauses.push({ id: `wit:${name}/${id}`, body: { text: body } });
      buffer = [];
    }
  }
  if (end < 0) throw new DocumentError(file, `interface ${name} is not closed`);
  if (tidyOrEmpty(buffer)) throw new DocumentError(file, `unfinished declaration "${tidyOrEmpty(buffer).split('\n')[0]}"`);
  if (tidyOrEmpty(lines.slice(end + 1))) throw new DocumentError(file, 'only one interface per file');
  return clauses;
}
const tidyOrEmpty = lines => lines.some(l => l.trim()) ? tidy(lines) : '';
const renderWit = ([head, ...items]) => `${head.body.text}\n${items.map(i => indented(i.body.text)).join('\n\n')}\n}\n`;

// The heading clause holds the Feature line, its description and the Background.
function parseFeature(file, text) {
  const base = path.posix.basename(file, '.feature');
  const lines = text.split('\n');
  const starts = [];
  lines.forEach((l, i) => {
    if (!/^\s*Scenario( Outline)?:/.test(l)) return;
    let s = i;
    while (s > 0 && /^\s*(@|#)/.test(lines[s - 1])) s--;
    starts.push({ s, i });
  });
  const head = tidyOrEmpty(lines.slice(0, starts[0]?.s ?? lines.length));
  if (!/^(@.*\n|#.*\n)*Feature:/.test(head)) throw new DocumentError(file, 'expected "Feature: <name>" first');
  return [{ id: `spec:${base}`, body: { text: head } }, ...starts.map(({ s, i }, n) => {
    const body = tidy(lines.slice(s, starts[n + 1]?.s ?? lines.length));
    // An explicit @id:name tag keeps the identity when a scenario is retitled.
    const tag = lines.slice(s, i).join(' ').match(/@id:([a-z0-9-]+)/)?.[1];
    return { id: `spec:${base}/${tag || slug(lines[i].split(':').slice(1).join(':'))}`, body: { text: body } };
  })];
}
const renderFeature = ([head, ...items]) => `${[head.body.text, ...items.map(i => indented(i.body.text))].join('\n\n')}\n`;

// Clause text for people: what a diff or a clause page shows.
const clauseText = body => body.text !== undefined ? body.text
  : body.base64 !== undefined ? `(image, ${Math.round(body.base64.length * 0.75)} bytes, sha256 ${sha256(body.base64).slice(0, 12)})`
    : pretty(body);

module.exports = { parse, render, kindOf, assertContract, clauseText, clauseDigest: digest, DocumentError, slug, inline };
