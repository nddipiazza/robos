'use strict';
// What a review file may hold. Checked wherever a contract is read, so a malformed review is refused by the client and the forge alike.
const isReviewFile = file => file.startsWith('reviews/');

const LIMIT = 20000;
// Reviews are read by the next agent and printed in terminals, so nothing invisible may hide in them.
const HIDDEN = /[\u0000-\u0008\u000b-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]/;
const text = v => (typeof v === 'string' && v.trim() && v.length <= LIMIT && !HIDDEN.test(v) ? null : `must be 1 to ${LIMIT} characters of plain text`);
const flag = v => (v === true ? null : 'can only be true, or left out');
const list = of => v => (Array.isArray(v) && v.length ? v.map(of).find(Boolean) || null : 'must be a list with something in it');
const pins = v => (v && typeof v === 'object' && !Array.isArray(v) && Object.values(v).every(d => /^([0-9a-f]{16}|gone)$/.test(d)) ? null : 'must map clauses to the digests that were looked at');
const record = (required, optional = {}) => v => {
  if (!v || typeof v !== 'object' || Array.isArray(v)) return 'must be an object';
  for (const k of Object.keys(required)) if (v[k] === undefined) return `needs "${k}"`;
  for (const [k, x] of Object.entries(v)) {
    const check = Object.hasOwn(required, k) ? required[k] : Object.hasOwn(optional, k) ? optional[k] : null;
    if (!check) return `does not take "${k}"`;
    const wrong = check(x);
    if (wrong) return `"${k}" ${wrong}`;
  }
  return null;
};
const by = record({ name: text }, { agent: text, pass: text });
const decision = { state: v => (['fixed', 'declined'].includes(v) ? null : 'must be fixed or declined'), because: text, by, at: text, on: pins };

const TYPES = {
  Review: ['', record({ branch: text })],
  ReviewPass: ['/pass/', record({ by, at: text, graph: text }, { prompt: text, extra: list(text), confirmed: list(text), finished: record({ at: text }, { summary: text }) })],
  ReviewPoint: ['/verify/', record({ verify: text, by, at: text, on: pins }, { holds: flag, how: text })],
  ReviewIssue: ['/issue/', record({ title: text, when: text, by, at: text, on: pins }, {
    point: text, minor: flag, unlike: list(text), decision: record(decision, { spec: text }),
    earlier: list(record({ ...decision, reopened: record({ because: text, by, at: text }) }, { spec: text })),
  })],
};

/** @returns {string|null} what is wrong with the clauses of a review file */
function reviewProblem(file, clauses) {
  const change = file.match(/^reviews\/([a-z0-9][a-z0-9-]*)\.jsonld$/)?.[1];
  if (!change) return 'a review is one file per change, like reviews/longer-names.jsonld';
  for (const { id, body } of clauses) {
    if (body.head) { if (Object.keys(body.head).length) return 'a review file holds only a @graph'; continue; }
    const { '@id': _, '@type': type, ...rest } = body;
    if (!Object.hasOwn(TYPES, type)) return `${id} has @type "${type}". A review holds: ${Object.keys(TYPES).join(', ')}`;
    const [part, check] = TYPES[type], start = `review:${change}${part}`;
    if (part ? !id.startsWith(start) || !/^[a-z0-9][a-z0-9-]*$/.test(id.slice(start.length)) : id !== start) return `${id} must be called ${start}${part ? '<name>' : ''}`;
    const wrong = check(rest);
    if (wrong) return `${id} ${wrong}`;
  }
  return null;
}
module.exports = { isReviewFile, reviewProblem };
