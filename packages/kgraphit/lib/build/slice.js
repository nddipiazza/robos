'use strict';
// The clauses one component is made from, and nothing else. This is what makes a component's inputs exact: an edit
// elsewhere in the contract leaves its slice, its action and its cached result alone.
const { local } = require('../graph/model');
const { kebab } = require('../graph/wit');
const { isReviewFile } = require('../core/review-shape');
const { withoutSources } = require('../core/origin');

/** @returns {Map<string, {kind, clauses}>} a smaller contract */
function slice(contract, model, target) {
  const files = withoutSources(contract); // a worker has no use for them
  const keep = new Set([model.package['@id']]), whole = new Set();
  let all = false;
  const entity = id => {
    const e = model.entities[local(id)];
    if (!e || keep.has(e.id)) return;
    keep.add(e.id); if (e.machine) keep.add(e.machine.id);
    for (const f of Object.values(e.fields)) { if (f.ref) entity(f.ref); const enumeration = model.enums[local(String(f.type))]; if (enumeration) keep.add(enumeration.id); }
  };
  const module = m => {
    if (keep.has(m.id)) return;
    keep.add(m.id); keep.add(model.policies[m.name].id); whole.add(m.interface.file);
    m.owns.forEach(entity); m.modules.forEach(module);
    for (const o of Object.values(model.operations)) if (o.module === m.name) keep.add(o.id);
    // An interface may mention any domain type by its kebab-case name.
    const text = files.get(m.interface.file).clauses.map(c => c.body.text).join('\n');
    for (const e of Object.values(model.entities)) if (new RegExp(`\\b${kebab(e.name)}\\b`).test(text)) entity(e.id);
    for (const e of Object.values(model.enums)) if (new RegExp(`\\b${kebab(e.name)}\\b`).test(text)) keep.add(e.id);
  };
  const [kind, name] = target.label.slice(2).split(':');
  if (kind === 'domain') entity(model.entities[name].id);
  else if (kind === 'services') module(model.modules[name]);
  else if (kind === 'specs') {
    whole.add([...files].find(([, d]) => d.clauses[0].id === `spec:${name}`)[0]);
    if (target.deps.includes('//web:app')) all = true;
    else {
      target.deps.filter(d => d.startsWith('//services:')).forEach(d => module(model.modules[d.split(':')[1]]));
      for (const [id, n] of model.nodes) if (n['@type'] === 'HttpErrors' || (n['@type'] === 'Seed' && keep.has(n.entity))) keep.add(id);
    }
  } else all = true;

  const out = new Map(), graph = [];
  for (const [file, doc] of files) {
    if (file === 'kgraph.lock' || doc.kind === 'text' || isReviewFile(file)) continue;
    if (doc.kind === 'jsonld') { for (const c of doc.clauses) if (!c.body.head && c.body['@type'] && (all || keep.has(c.id))) graph.push(c); } // file names carry no meaning
    else if (whole.has(file) || (all && doc.kind !== 'feature')) out.set(file, doc);
  }
  out.set('nodes.jsonld', { kind: 'jsonld', clauses: [{ id: 'file:nodes.jsonld', body: { head: {} } }, ...graph] });
  return out;
}
module.exports = { slice };
