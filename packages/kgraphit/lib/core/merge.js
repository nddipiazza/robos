'use strict';
// Three-way merge by clause id. Two branches conflict only when both changed the same clause differently.
const { digest } = require('./canon');

function placed(files) {
  const out = new Map();
  for (const [file, doc] of files) for (const c of doc.clauses) out.set(c.id, { file, kind: doc.kind, clause: c, digest: digest(c.body) });
  return out;
}

/** @returns {{files:Map, conflicts:{id, base?, ours?, theirs?}[]}} conflicted clauses hold our side */
function mergeFiles(base, ours, theirs) {
  const b = placed(base), o = placed(ours), t = placed(theirs);
  const chosen = new Map(), conflicts = [];
  for (const id of new Set([...o.keys(), ...t.keys(), ...b.keys()])) {
    const [x, y, z] = [b.get(id), o.get(id), t.get(id)];
    let pick;
    if (y?.digest === z?.digest) pick = y;
    else if (y?.digest === x?.digest) pick = z;
    else if (z?.digest === x?.digest) pick = y;
    else { conflicts.push({ id, base: x?.clause, ours: y?.clause, theirs: z?.clause }); pick = y || z; }
    if (!pick) continue;
    const file = y && z ? (y.file === x?.file ? z.file : y.file) : pick.file;
    chosen.set(id, { ...pick, file });
  }
  // A file whose heading was deleted on one side survives if the other side still puts clauses in it.
  const heads = new Map();
  for (const side of [base, theirs, ours]) for (const [file, doc] of side) heads.set(file, { kind: doc.kind, clause: doc.clauses[0] });

  const files = new Map();
  const names = [...new Set([...chosen.values()].map(p => p.file))].sort();
  for (const file of names) {
    const head = heads.get(file);
    const here = id => chosen.get(id)?.file === file;
    const order = (ours.get(file)?.clauses || []).map(c => c.id).filter(here);
    let previous = null;
    for (const { id } of theirs.get(file)?.clauses || []) {
      if (!here(id)) continue;
      if (!order.includes(id)) order.splice(previous ? order.indexOf(previous) + 1 : 0, 0, id);
      previous = id;
    }
    for (const [id, p] of chosen) if (p.file === file && !order.includes(id)) order.push(id);
    const rest = order.filter(id => id !== head.clause.id);
    const first = chosen.get(head.clause.id)?.clause || head.clause;
    files.set(file, { kind: head.kind, clauses: [first, ...rest.map(id => chosen.get(id).clause)] });
  }
  return { files, conflicts };
}

module.exports = { mergeFiles };
