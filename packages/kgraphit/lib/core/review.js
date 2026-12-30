'use strict';
// The review of a change, kept as clauses in reviews/<branch>.jsonld so it is versioned, merged and landed with the change.
//
//   Review        the change it belongs to
//   ReviewPass    one sitting by one person or agent, with the prompts they were given
//   ReviewPoint   something to verify, and how it was shown to hold
//   ReviewIssue   something found, and what was decided about it
//
// Every point, issue and decision records the digests of the clauses it is about. A clause that has not changed since does
// not need another look, and one that has says exactly which answers are out of date. That is what lets a review end.
// Reviews are not part of the graph digest: writing one down never invalidates the proof of the contract it is about.
const crypto = require('node:crypto');
const { clauseIndex, diffFiles } = require('./diff');
const { slug } = require('./documents');
const { isReviewFile } = require('./review-shape');

class ReviewError extends Error { constructor(m) { super(m); this.name = 'ReviewError'; this.status = 422; } }
const refuse = m => { throw new ReviewError(m); };

const changeOf = branch => slug(branch).slice(0, 80).replace(/-$/, '') || 'change';
const fileOf = change => `reviews/${change}.jsonld`;
const nodesOf = (files, change) => (files.get(fileOf(change))?.clauses || []).filter(c => !c.body.head).map(c => c.body);
const ofType = (nodes, type) => nodes.filter(n => n['@type'] === type);
const nameOf = by => (by.agent ? `${by.agent} for ${by.name}` : by.name);
const short = id => id.replace(/^review:[^/]+\/(pass|verify|issue)\//, '');
const mark = index => id => index.get(id)?.digest.slice(0, 16) || 'gone';

/** The clauses a change is made of. Prose and the lock file follow from the rest, so nobody has to vouch for them. */
const changed = (base, files) => diffFiles(base, files).filter(c => c.change !== 'moved' && c.kind !== 'text' && c.file !== 'kgraph.lock' && !isReviewFile(c.file));

/** Everything the next reviewer needs: what was asked, what holds, what was found, and what is left. */
function read({ files, base, change }) {
  const nodes = nodesOf(files, change), digest = mark(clauseIndex(files)), list = changed(base, files), here = new Set(list.map(c => c.id));
  const movedIn = on => Object.keys(on).filter(id => digest(id) !== on[id]), touches = on => Object.keys(on).some(id => here.has(id));
  const passes = ofType(nodes, 'ReviewPass').sort((a, b) => (a.at < b.at ? -1 : 1));

  const issues = ofType(nodes, 'ReviewIssue').map(node => {
    const d = node.decision, moved = movedIn(d ? d.on : node.on);
    // A fix that a scenario guards stays fixed for as long as the scenario says the same thing.
    const status = !d ? 'open' : (d.spec ? moved.includes(d.spec) : moved.length) ? 'again' : d.state;
    return { id: node['@id'], node, status, moved, inside: touches(node.on), also: passes.filter(p => p.confirmed?.includes(node['@id'])).map(p => p.by) };
  });
  const points = ofType(nodes, 'ReviewPoint').map(node => {
    const linked = issues.filter(i => i.node.point === node['@id']), moved = node.holds ? movedIn(node.on) : [];
    const status = linked.some(i => ['open', 'again'].includes(i.status)) ? 'issue' : node.holds ? (moved.length ? 'again' : 'holds')
      : !linked.length ? 'planned' : linked.some(i => i.status === 'fixed') ? 'again' : 'settled';
    return { id: node['@id'], node, status, moved, inside: touches(node.on) || !Object.keys(node.on).length, issues: linked.map(i => i.id) };
  });
  const covering = points.filter(p => ['holds', 'settled'].includes(p.status));
  const clauses = list.map(c => ({ id: c.id, change: c.change, file: c.file, points: covering.filter(p => Object.hasOwn(p.node.on, c.id)).map(p => p.id) }));

  // What was turned down in earlier changes to the same clauses, so nobody argues it twice.
  const earlier = [...files.keys()].filter(f => isReviewFile(f) && f !== fileOf(change)).flatMap(f => ofType(files.get(f).clauses.map(c => c.body), 'ReviewIssue'))
    .filter(n => n.decision?.state === 'declined' && touches(n.on)).sort((a, b) => (a.decision.at < b.decision.at ? 1 : -1)).slice(0, 10)
    .map(node => ({ id: node['@id'], node, status: 'declined', same: !movedIn(node.decision.on).length }));

  const left = {
    unseen: clauses.filter(c => !c.points.length).map(c => c.id),
    points: points.filter(p => p.inside && ['planned', 'again'].includes(p.status)).map(p => p.id),
    issues: issues.filter(i => i.inside && !i.node.minor && ['open', 'again'].includes(i.status)).map(i => i.id),
  };
  return { change, passes, points, issues, clauses, earlier, left, done: !left.unseen.length && !left.points.length && !left.issues.length };
}
const count = (n, one, many = `${one}s`) => `${n} ${n === 1 ? one : many}`;
/** One line that says where a review stands. */
function headline({ clauses, left, done, issues }) {
  if (!clauses.length) return 'This change has no clauses to review';
  if (done) return `Finished: every changed clause was looked at, ${count(issues.length, 'issue')} raised, none left to decide`;
  return `Not finished: ${[left.unseen.length && `${count(left.unseen.length, 'clause')} not looked at`, left.points.length && `${count(left.points.length, 'point')} to verify`,
    left.issues.length && `${count(left.issues.length, 'issue')} to decide`].filter(Boolean).join(', ')}`;
}

// --- writing. Each takes {files, base, change, branch, by, at} and puts the result into `files`. ----------------------
function put(ctx, node) {
  const file = fileOf(ctx.change), id = node['@id'], root = `review:${ctx.change}`;
  const old = ctx.files.get(file) || { kind: 'jsonld', clauses: [{ id: `file:${file}`, body: { head: {} } }, { id: root, body: { '@id': root, '@type': 'Review', branch: ctx.branch } }] };
  const clean = JSON.parse(JSON.stringify(node)), has = old.clauses.some(c => c.id === id);
  ctx.files.set(file, { ...old, clauses: has ? old.clauses.map(c => (c.id === id ? { id, body: clean } : c)) : [...old.clauses, { id, body: clean }] });
  return id;
}
const words = (v, what) => (typeof v === 'string' && v.trim() ? v.trim() : refuse(what));
/** A short name made of whole words. Two long texts that begin alike get different names. */
function name(ctx, kind, text) {
  const words = slug(text).split('-'), taken = new Set(nodesOf(ctx.files, ctx.change).map(n => n['@id']));
  let s = words[0].slice(0, 48) || refuse('Use some letters or digits in the text');
  for (const w of words.slice(1)) { if (s.length + w.length >= 48) break; s += `-${w}`; }
  const id = `review:${ctx.change}/${kind}/${s}`;
  let n = 1;
  while (taken.has(n > 1 ? `${id}-${n}` : id)) n++;
  return n > 1 ? `${id}-${n}` : id;
}
const same = (a, b) => slug(a) === slug(b);
function find(ctx, kind, text) {
  const type = kind === 'issue' ? 'ReviewIssue' : kind === 'pass' ? 'ReviewPass' : 'ReviewPoint', all = ofType(nodesOf(ctx.files, ctx.change), type);
  const id = String(text || '').startsWith('review:') ? text : `review:${ctx.change}/${kind}/${text}`;
  return all.find(n => n['@id'] === id) || refuse(`There is no ${kind === 'verify' ? 'point' : kind} called ${text}.${all.length ? ` There ${all.length > 1 ? 'are' : 'is'}: ${all.map(n => short(n['@id'])).join(', ')}` : ''}`);
}
function pin(ctx, ids) {
  const now = clauseIndex(ctx.files), before = clauseIndex(ctx.base), digest = mark(now);
  return Object.fromEntries([...new Set(ids)].map(id => {
    if (id.startsWith('review:')) refuse(`${id} is part of a review. Name the clause of the contract it is about`);
    if (now.has(id) || before.has(id)) return [id, digest(id)];
    const tail = id.split(/[:/#]/).at(-1).toLowerCase(), near = [...now.keys()].filter(k => !k.startsWith('review:') && k.toLowerCase().includes(tail)).slice(0, 5);
    return refuse(`There is no clause ${id}${near.length ? `. Did you mean ${near.join(', ')}?` : ''}`);
  }));
}

function start(ctx, { prompt, extra = [], graph }) {
  if (ctx.by.agent) words(prompt, 'Say what the agent was asked: --prompt "..." or --prompt-file <file>. The next reviewer needs it to know what was looked for');
  const id = `${name(ctx, 'pass', ctx.by.name)}-${crypto.randomBytes(2).toString('hex')}`;
  return put(ctx, { '@id': id, '@type': 'ReviewPass', by: ctx.by, at: ctx.at, graph, prompt: prompt?.trim() || undefined, extra: extra.length ? extra : undefined });
}
/** Without `how` this is a point that somebody still has to check. */
function verify(ctx, { verify: what, on = [], how }) {
  words(what, 'Say what should be verified');
  const old = ofType(nodesOf(ctx.files, ctx.change), 'ReviewPoint').find(n => n['@id'] === what || short(n['@id']) === what || same(n.verify, what));
  if (!old && what.startsWith('review:')) find(ctx, 'verify', what);
  const ids = on.length ? on : Object.keys(old?.on || {});
  if (how !== undefined) { words(how, 'Say how you know it holds'); if (!ids.length) refuse('Name every clause the answer depends on: --on petstore:Pet,petstore:pets/find'); }
  else if (old) refuse(`${short(old['@id'])} is already a point. Answer it with --how "..."`);
  return put(ctx, { '@id': old?.['@id'] || name(ctx, 'verify', what), '@type': 'ReviewPoint', verify: old?.verify || what.trim(), by: ctx.by, at: ctx.at, on: pin(ctx, ids), ...(how === undefined ? {} : { holds: true, how: how.trim() }) });
}
const describe = i => `  ${short(i.id)}  (${i.status === 'again' ? `${i.node.decision.state}, but the clause changed since` : i.status})\n    ${i.node.title}\n    when: ${i.node.when}${i.node.decision ? `\n    ${i.node.decision.state}: ${i.node.decision.because}` : ''}`;
function raise(ctx, { title, when, on = [], point, minor, unlike = [] }) {
  words(title, 'Give the issue a title');
  words(when, 'Say when it goes wrong: --when "which input or state, and what happens then". If you cannot, it is not an issue yet; use kgraphit review verify');
  if (!on.length) refuse('Name the clause the issue is in: --on petstore:orders/place');
  const pins = pin(ctx, on), id = name(ctx, 'issue', title), known = read(ctx), overlaps = i => Object.keys(i.node.on).some(k => Object.hasOwn(pins, k));
  const twin = known.issues.find(i => same(i.node.title, title));
  if (twin) refuse(`${short(twin.id)} was raised already. Agree with: kgraphit review confirm ${short(twin.id)}`);
  const others = [...known.issues, ...known.earlier.filter(e => e.same)].filter(overlaps), is = (i, u) => u === i.id || u === short(i.id);
  const unseen = others.filter(i => !unlike.some(u => is(i, u))), strange = unlike.find(u => !others.some(i => is(i, u)));
  if (unseen.length) {
    refuse(`These clauses have been discussed. Compare yours first:\n\n${unseen.map(describe).join('\n')}\n\n`
      + 'The same thing?     kgraphit review confirm <issue>\nDecided wrongly?    kgraphit review reopen <issue> --because "what they missed"\n'
      + `Something else?     add --unlike ${others.map(i => (i.id.startsWith(`review:${ctx.change}/`) ? short(i.id) : i.id)).join(',')}`);
  }
  if (strange) refuse(`${strange} is not an issue on these clauses`);
  return put(ctx, { '@id': id, '@type': 'ReviewIssue', title: title.trim(), when: when.trim(), by: ctx.by, at: ctx.at, on: pins, minor: minor || undefined,
    point: point ? find(ctx, 'verify', point)['@id'] : undefined, unlike: unlike.length ? others.map(i => i.id) : undefined });
}
function confirm(ctx, issue) {
  const node = find(ctx, 'issue', issue), pass = find(ctx, 'pass', ctx.by.pass || refuse('Only a review pass can confirm an issue. Run: kgraphit review start'));
  if (node.by.pass === pass['@id']) refuse('You raised this one yourself');
  put(ctx, { ...pass, confirmed: [...new Set([...(pass.confirmed || []), node['@id']])] });
  return node['@id'];
}
function decide(ctx, issue, { state, because, spec }) {
  const node = find(ctx, 'issue', issue), index = clauseIndex(ctx.files);
  if (!['fixed', 'declined'].includes(state)) refuse('An issue is decided with --fixed or --declined');
  words(because, 'Say why: --because "...". The next reviewer reads this instead of raising it again');
  if (spec !== undefined && state !== 'fixed') refuse('--spec goes with --fixed');
  if (spec !== undefined && !(spec.startsWith('spec:') && index.has(spec))) refuse(`There is no scenario ${spec}`);
  const on = pin(ctx, [...Object.keys(node.on), ...(spec ? [spec] : [])]);
  if (state === 'fixed' && !spec && Object.keys(node.on).every(id => on[id] === node.on[id])) refuse('Nothing in these clauses changed since the issue was raised. Name the scenario that shows it is fixed: --spec spec:orders/...');
  return put(ctx, { ...node, decision: { state, because: because.trim(), by: ctx.by, at: ctx.at, on, spec } });
}
function reopen(ctx, issue, { because }) {
  const node = find(ctx, 'issue', issue), { decision, ...rest } = node;
  if (!decision) refuse(`${short(node['@id'])} is still open`);
  words(because, 'Say what the decision missed: --because "..."');
  return put(ctx, { ...rest, on: pin(ctx, Object.keys(node.on)), earlier: [...(node.earlier || []), { ...decision, reopened: { because: because.trim(), by: ctx.by, at: ctx.at } }] });
}
function finish(ctx, { summary }) {
  const pass = find(ctx, 'pass', ctx.by.pass);
  return put(ctx, { ...pass, finished: { at: ctx.at, summary: summary?.trim() || undefined } });
}

module.exports = { ReviewError, changeOf, fileOf, nameOf, short, count, read, headline, start, verify, raise, confirm, decide, reopen, finish };
