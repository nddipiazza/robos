'use strict';
// Where a clause comes from: the ticket, law, standard or conversation outside the contract that it is based on.
//
//   .jsonld    "source": "Refund policy, section 2 https://example.com/refunds"     (or a list of them)
//   .wit       // source: ...     .feature   # source: ...                           (one line each)
//
// A source is a link, words, both, or the name of another clause. A clause without one takes it from the clause it serves.
// Sources are for people. They are taken out before anything is compiled, hashed for a receipt or sent to a worker, so
// noting one down never invalidates a proof and never reaches the program.
const { isReviewFile } = require('./review-shape');

const LINE = { wit: /^\s*\/\/\/? ?source:(.*)$/i, feature: /^\s*# ?source:(.*)$/i };
const kebab = s => String(s).replace(/([a-z0-9])([A-Z])/g, '$1-$2').toLowerCase();

/** The sources written on a clause itself. */
function sourcesOf(body, kind) {
  if (kind === 'jsonld') return body.source === undefined ? [] : [body.source].flat();
  if (!LINE[kind]) return [];
  return body.text.split('\n').map(l => l.match(LINE[kind])?.[1].trim()).filter(s => s !== undefined);
}
/** What is wrong with the sources of a clause, or null. */
function sourceProblem(body, kind) {
  const all = sourcesOf(body, kind);
  if (body.source !== undefined && !all.length) return 'an empty list of sources says nothing. Leave "source" out';
  const ok = s => typeof s === 'string' && s.trim() && s.length <= 500 && !/[\u0000-\u001f\u007f-\u009f]/.test(s);
  return all.every(ok) ? null : 'a source must be one line of text, like "Refund policy, section 2 https://example.com/refunds"';
}

function bareBody(body, kind) {
  if (!sourcesOf(body, kind).length) return body;
  if (kind === 'jsonld') { const { source, ...rest } = body; return rest; }
  return { ...body, text: body.text.split('\n').filter(l => !LINE[kind].test(l)).join('\n') };
}
/** The contract as the compiler sees it. */
const withoutSources = files => new Map([...files].map(([file, doc]) => [file, isReviewFile(file) ? doc
  : { ...doc, clauses: doc.clauses.map(c => ({ ...c, body: bareBody(c.body, doc.kind) })) }]));

// The clause that a clause exists for. Its reason is their reason.
const SERVES = {
  Operation: n => `wit:${String(n.implements).split('.').map(kebab).join('/')}`, Module: n => `wit:${kebab(n.implements)}`,
  HttpBinding: n => `wit:${String(n.operation).split('.').map(kebab).join('/')}`,
  Policy: n => n.module, StateMachine: n => n.entity, Seed: n => n.entity,
};
const servedBy = ({ id, body, kind }) => (kind === 'jsonld' ? SERVES[body['@type']]?.(body) : id.includes('/') ? id.slice(0, id.indexOf('/')) : undefined);

function readSource(text) {
  const url = text.match(/https?:\/\/[^\s<>"]+/)?.[0].replace(/[.,;:)\]]+$/, '');
  return { text: (url ? text.replace(url, '').replace(/<>|\(\)/, '') : text).replace(/\s+/g, ' ').trim(), url: url && URL.canParse(url) ? url : null };
}

/**
 * @returns {{of(id): {text, url, via: string[]}[], without: {id, file}[], total: number, dangling: {id, source}[]}}
 * `via` lists the clauses a source was reached through, nearest first. `without` lists the clauses that lead to none.
 */
function origins(files) {
  const index = new Map(), claims = [], dangling = [];
  for (const [file, doc] of files) {
    if (isReviewFile(file) || file === 'kgraph.lock' || !['jsonld', 'wit', 'feature'].includes(doc.kind)) continue;
    doc.clauses.forEach((c, i) => {
      if (c.body.head || (doc.kind === 'jsonld' && !c.body['@type'])) return;
      index.set(c.id, { id: c.id, file, kind: doc.kind, body: c.body });
      // Headings and imports hold other clauses together; they claim nothing themselves.
      if (doc.kind === 'jsonld' || (i > 0 && !/^wit:[^/]+\/use-/.test(c.id))) claims.push({ id: c.id, file });
    });
  }
  const prefixes = new Set([...index.keys()].map(id => id.split(':')[0]).concat('wit', 'spec'));
  const isClause = s => /^[a-z][a-z0-9-]*:[A-Za-z0-9][A-Za-z0-9._/-]*$/.test(s) && prefixes.has(s.split(':')[0]);
  const of = (id, seen = new Set()) => {
    const clause = index.get(id);
    if (!clause || seen.has(id)) return [];
    const trail = new Set(seen).add(id), own = sourcesOf(clause.body, clause.kind);
    const through = next => of(next, trail).map(s => ({ ...s, via: [next, ...s.via] }));
    if (!own.length) { const next = servedBy(clause); return next ? through(next) : []; }
    const all = own.flatMap(s => (isClause(s) ? through(s) : [{ ...readSource(s), via: [] }]));
    return all.filter((s, i) => all.findIndex(x => x.text === s.text && x.url === s.url) === i);
  };
  for (const c of index.values()) for (const s of sourcesOf(c.body, c.kind)) if (isClause(s) && !index.has(s)) dangling.push({ id: c.id, source: s });
  return { of: id => of(id), without: claims.filter(c => !of(c.id).length), total: claims.length, dangling };
}

module.exports = { sourcesOf, sourceProblem, bareBody, withoutSources, origins };
