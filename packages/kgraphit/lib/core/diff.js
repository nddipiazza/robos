'use strict';
// Semantic diff: which clauses changed, and which properties inside them.
const { digest, inline } = require('./canon');
const { clauseText } = require('./documents');
const { widens } = require('../graph/wit');
const { isReviewFile } = require('./review-shape');
const { bareBody } = require('./origin');

const isHead = c => Boolean(c.body.head);

/** Index a file map by clause id. */
function clauseIndex(files) {
  const index = new Map();
  for (const [file, doc] of files) for (const c of doc.clauses) {
    if (!isHead(c)) index.set(c.id, { id: c.id, file, kind: doc.kind, body: c.body, digest: digest(c.body) });
  }
  return index;
}

/** @returns {{change:'added'|'removed'|'changed'|'moved', id, file, kind, before?, after?}[]} */
function diffFiles(before, after) {
  const a = clauseIndex(before), b = clauseIndex(after), out = [];
  for (const [id, x] of a) {
    const y = b.get(id);
    if (!y) out.push({ change: 'removed', id, file: x.file, kind: x.kind, before: x.body });
    else if (x.digest !== y.digest) out.push({ change: 'changed', id, file: y.file, kind: y.kind, before: x.body, after: y.body });
    else if (x.file !== y.file) out.push({ change: 'moved', id, file: y.file, from: x.file, kind: y.kind, before: x.body, after: y.body });
  }
  for (const [id, y] of b) if (!a.has(id)) out.push({ change: 'added', id, file: y.file, kind: y.kind, after: y.body });
  return out.sort((p, q) => (p.file + p.id < q.file + q.id ? -1 : 1));
}

const nameOf = v => v && typeof v === 'object' && !Array.isArray(v) ? v['@id'] || v.id || v.name : undefined;
const keyedList = v => Array.isArray(v) && v.length > 0 && v.every(x => typeof nameOf(x) === 'string')
  && new Set(v.map(nameOf)).size === v.length;

/** Property-level changes: [{path, before, after}]. Named list items are matched by name, not position. */
function propertyChanges(before, after, path = '') {
  if (digest(before ?? null) === digest(after ?? null)) return [];
  const object = v => v && typeof v === 'object' && !Array.isArray(v);
  if (object(before) && object(after)) {
    return [...new Set([...Object.keys(before), ...Object.keys(after)])]
      .flatMap(k => propertyChanges(before[k], after[k], path ? `${path}.${k}` : k));
  }
  if (keyedList(before) && keyedList(after)) {
    const a = new Map(before.map(v => [nameOf(v), v])), b = new Map(after.map(v => [nameOf(v), v]));
    const out = [...new Set([...a.keys(), ...b.keys()])].flatMap(k => propertyChanges(a.get(k), b.get(k), `${path}[${k}]`));
    const common = l => l.filter(k => a.has(k) && b.has(k));
    if (common([...a.keys()]).join('\0') !== common([...b.keys()]).join('\0')) {
      out.push({ path: `${path} order`, before: [...a.keys()], after: [...b.keys()] });
    }
    return out;
  }
  return [{ path, before, after }];
}

/** Line diff for text clauses: [' '|'+'|'-', line][] */
function lineDiff(a, b) {
  const x = a.split('\n'), y = b.split('\n');
  if (x.length * y.length > 4e6) return [...x.map(l => ['-', l]), ...y.map(l => ['+', l])];
  const lcs = Array.from({ length: x.length + 1 }, () => new Uint32Array(y.length + 1));
  for (let i = x.length - 1; i >= 0; i--) for (let j = y.length - 1; j >= 0; j--) {
    lcs[i][j] = x[i] === y[j] ? lcs[i + 1][j + 1] + 1 : Math.max(lcs[i + 1][j], lcs[i][j + 1]);
  }
  const out = [];
  let i = 0, j = 0;
  while (i < x.length || j < y.length) {
    if (i < x.length && j < y.length && x[i] === y[j]) { out.push([' ', x[i]]); i++; j++; }
    else if (i < x.length && (j >= y.length || lcs[i + 1][j] >= lcs[i][j + 1])) out.push(['-', x[i++]]);
    else out.push(['+', y[j++]]);
  }
  return out;
}

/** One change as reviewable lines, shared by the CLI and the forge. */
function changeLines(c) {
  if (c.change === 'added') return clauseText(c.after).split('\n').map(l => ['+', l]);
  if (c.change === 'removed') return clauseText(c.before).split('\n').map(l => ['-', l]);
  if (c.change === 'moved') return [[' ', `moved from ${c.from}`]];
  if (c.kind !== 'jsonld') return lineDiff(clauseText(c.before), clauseText(c.after));
  return propertyChanges(c.before, c.after).flatMap(p => [
    ['@', p.path],
    ...(p.before === undefined ? [] : [['-', inline(p.before)]]),
    ...(p.after === undefined ? [] : [['+', inline(p.after)]]),
  ]);
}

// --- SemVer ---------------------------------------------------------------
// Consumers rely on the interface, the HTTP bindings, the entities and the scenarios. Those decide the version.
// Behavior, UI and theme edits that leave every scenario untouched are patches: the scenarios are the guarantee.
const LEVELS = ['none', 'patch', 'minor', 'major'];
const PUBLIC_TYPES = new Set(['Entity', 'Enum', 'StateMachine', 'HttpBinding', 'HttpErrors']);

function classify(change) {
  const { change: kind, id } = change;
  if (kind === 'moved' || id.startsWith('file:')) return ['patch', 'no change in meaning'];
  if (kind === 'changed' && digest(bareBody(change.before, change.kind)) === digest(bareBody(change.after, change.kind))) return ['patch', 'only where it comes from'];
  const node = change.after || change.before;
  if (id.startsWith('spec:')) {
    if (kind === 'added') return ['minor', 'new guaranteed behavior'];
    return kind === 'removed' ? ['major', 'a guaranteed behavior was dropped'] : ['major', 'a guaranteed behavior was redefined'];
  }
  if (id.startsWith('wit:')) {
    if (kind === 'added') return ['minor', 'new interface item'];
    if (kind === 'removed') return ['major', 'interface item removed'];
    const code = t => t.replace(/\/\/.*$/gm, '').replace(/\s+/g, ' ').trim();
    if (code(change.before.text) === code(change.after.text)) return ['patch', 'documentation only'];
    return widens(change.before.text, change.after.text) ? ['minor', 'accepts a new optional input'] : ['major', 'interface signature changed'];
  }
  if (node['@type'] === 'Policy') {
    const extra = (change.after?.allow || []).filter(g => !(change.before?.allow || []).includes(g));
    return extra.length ? ['minor', `needs new capability ${extra.join(', ')}`] : ['patch', 'fewer capabilities'];
  }
  if (!PUBLIC_TYPES.has(node['@type'])) return ['patch', 'internal'];
  if (kind === 'added') return ['minor', `new ${node['@type']}`];
  if (kind === 'removed') return ['major', `${node['@type']} removed`];
  let worst = ['patch', 'documentation only'];
  for (const p of propertyChanges(change.before, change.after)) {
    if (/(^|\.)(label|description|message|hint)$/.test(p.path)) continue;
    const field = p.path.match(/^fields\[([^\]]+)\]$/);
    if (field && p.before === undefined && (p.after.optional || p.after.default !== undefined)) {
      if (worst[0] === 'patch') worst = ['minor', `new optional field ${field[1]}`];
    } else if (p.path === 'transitions' || /^transitions\[[^\]]+\]$/.test(p.path) && p.before === undefined) {
      if (worst[0] === 'patch') worst = ['minor', 'new transition'];
    } else return ['major', `${p.path} changed`];
  }
  return worst;
}
function semver(changes) {
  const reasons = changes.filter(c => !isReviewFile(c.file)).map(c => { const [level, why] = classify(c); return { id: c.id, level, why }; });
  return { level: LEVELS[Math.max(0, ...reasons.map(r => LEVELS.indexOf(r.level)))], reasons };
}
function bump(version, level) {
  const [a, b, c] = version.replace(/^v/, '').split('.').map(Number);
  return level === 'major' ? `${a + 1}.0.0` : level === 'minor' ? `${a}.${b + 1}.0` : level === 'patch' ? `${a}.${b}.${c + 1}` : `${a}.${b}.${c}`;
}

module.exports = { clauseIndex, diffFiles, propertyChanges, changeLines, lineDiff, semver, bump };
