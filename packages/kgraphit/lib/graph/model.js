'use strict';
// Reads a contract into a typed model and reports every problem against the clause that caused it.
const { T, compile, fits, show, plain } = require('./cel');
const { readInterface, camel, kebab } = require('./wit');
const { readFeature } = require('./gherkin');
const commons = require('./commons');
const { isReviewFile } = require('../core/review-shape');

const FIELD_TYPES = {
  id: { t: 'string', format: 'id' }, string: { t: 'string' }, text: { t: 'string', format: 'text' }, email: { t: 'string', format: 'email' },
  datetime: { t: 'string', format: 'datetime' }, int: { t: 'int' }, money: { t: 'int', format: 'money' }, float: { t: 'float' }, bool: { t: 'bool' },
  'list<string>': { t: 'list', of: { t: 'string' } },
};
const RESERVED = new Set(('input caps deps await break case catch class const continue debugger default delete do else enum export extends false finally for '
  + 'function if implements import in instanceof interface let new null package private protected public return static super switch this throw true try '
  + 'typeof var void while with yield it state params app ui fmt').split(' '));

class ContractIssue extends Error {
  constructor(message, clause) { super(message); this.name = 'ContractIssue'; if (clause) this.clause = clause; }
}
const refuse = (message, clause) => { throw new ContractIssue(message, clause); };

/** Reject unknown and missing keys, so a typo is an error instead of a silent no-op. */
function shape(node, required, optional = [], what = node['@type'] || node.is || 'this object') {
  if (!node || typeof node !== 'object' || Array.isArray(node)) refuse(`${what} must be an object`);
  const allowed = new Set(['@id', '@type', '@context', 'id', 'is', 'description', ...required, ...optional]);
  for (const k of Object.keys(node)) if (!allowed.has(k)) refuse(`${what} does not take "${k}". It takes: ${[...required, ...optional].join(', ')}`);
  for (const k of required) if (node[k] === undefined) refuse(`${what} needs "${k}"`);
  return node;
}
function identifier(name, what) {
  if (typeof name !== 'string' || !/^[a-z][A-Za-z0-9]{0,40}$/.test(name) || RESERVED.has(name)) refuse(`${JSON.stringify(name)} cannot be used as ${what}. Use a camelCase word`);
  return name;
}
const local = id => id.slice(id.indexOf(':') + 1);

const dict = () => Object.create(null); // no inherited names, so a contract cannot refer to "constructor"

/** `partial`: the contract is a slice made by build/slice.js, so the parts that hold an app together may be absent. */
function load(files, { partial = false } = {}) {
  const model = {
    issues: [], nodes: new Map(), entities: dict(), enums: dict(), interfaces: dict(), modules: dict(), operations: dict(), policies: dict(),
    bindings: dict(), httpErrors: dict(), features: [], assets: new Set(), app: null, web: null, theme: null, screens: [], copy: null, package: null, lock: null,
  };
  const issue = (level, clause, message) => model.issues.push({ level, clause, message });
  /** Run a check; turn a refusal into an issue on `clause`. */
  const guard = (clause, fn) => {
    try { return fn(); } catch (e) {
      const known = ['ContractIssue', 'ExprError', 'WitError', 'GherkinError'].includes(e.name);
      if (!known && (!(e instanceof TypeError) || process.env.KGRAPHIT_DEBUG)) throw e;
      issue('error', e.clause || clause, known ? e.message : `malformed clause (${e.message})`);
      return undefined;
    }
  };
  Object.assign(model, { issue, guard });

  const byType = {};
  for (const [file, doc] of files) {
    if (doc.kind === 'asset') model.assets.add(file);
    if (file === 'kgraph.lock') { model.lock = doc.clauses[0].body; continue; }
    if (doc.kind !== 'jsonld' || isReviewFile(file)) continue;
    for (const c of doc.clauses) {
      if (c.body.head || !c.body['@type']) continue;
      model.nodes.set(c.id, c.body);
      (byType[c.body['@type']] ||= []).push(c.body);
    }
  }
  const KNOWN = ['Package', 'Enum', 'Entity', 'StateMachine', 'Seed', 'HttpBinding', 'HttpErrors', 'Operation', 'Policy', 'Module', 'App', 'WebApp', 'Theme', 'Screen', 'Copy'];
  for (const [type, nodes] of Object.entries(byType)) if (!KNOWN.includes(type)) nodes.forEach(n => issue('error', n['@id'], `unknown @type "${type}". Known types: ${KNOWN.join(', ')}`));
  const each = (type, fn) => (byType[type] || []).forEach(n => guard(n['@id'], () => fn(n)));
  const single = (type, required = true) => {
    const found = byType[type] || [];
    if (required && !found.length) issue('error', 'contract', `there is no ${type} node`);
    found.slice(1).forEach(n => issue('error', n['@id'], `only one ${type} is allowed`));
    return found[0] || null;
  };
  const get = (id, type) => {
    const n = model.nodes.get(id);
    if (!n) refuse(`${id} does not exist`);
    if (n['@type'] !== type) refuse(`${id} is a ${n['@type']}, expected ${type}`);
    return n;
  };

  model.package = single('Package');
  if (model.package) guard(model.package['@id'], () => {
    shape(model.package, ['name', 'version', 'title']);
    if (!/^\d+\.\d+\.\d+$/.test(model.package.version)) refuse('version must look like 1.0.0');
    if (!/^[a-z][a-z0-9-]*$/.test(model.package.name)) refuse('name must be a lowercase word');
  });

  // --- domain ----------------------------------------------------------------
  each('Enum', n => {
    shape(n, ['values'], ['label']);
    if (!Array.isArray(n.values) || !n.values.length || !n.values.every(v => /^[a-z][a-z0-9-]*$/.test(v)) || new Set(n.values).size !== n.values.length) refuse('values must be distinct lowercase words');
    const name = local(n['@id']);
    if (!/^[A-Z][A-Za-z0-9]*$/.test(name)) refuse('name an Enum in PascalCase, like petstore:PetStatus');
    model.enums[name] = { id: n['@id'], name, values: n.values, type: T.enum(name, n.values) };
  });
  each('Entity', n => {
    shape(n, ['fields'], ['label', 'invariants']);
    const name = local(n['@id']);
    if (!/^[A-Z][A-Za-z0-9]*$/.test(name)) refuse('name an Entity in PascalCase, like petstore:Pet');
    const types = dict(), rules = {}, fields = dict();
    for (const f of n.fields) {
      shape(f, ['name', 'type'], ['label', 'hint', 'optional', 'default', 'ref', 'minLength', 'maxLength', 'min', 'max', 'generated'], `field ${f.name}`);
      identifier(f.name, 'a field name');
      const base = Object.hasOwn(FIELD_TYPES, f.type) ? FIELD_TYPES[f.type] : model.enums[local(String(f.type))]?.type;
      if (!base) refuse(`field ${f.name} has unknown type "${f.type}". Use ${Object.keys(FIELD_TYPES).join(', ')} or the @id of an Enum`);
      if (f.ref) get(f.ref, 'Entity');
      types[f.name] = f.optional ? T.option(base) : base;
      fields[f.name] = f;
      const rule = Object.fromEntries(['minLength', 'maxLength', 'min', 'max'].filter(k => f[k] !== undefined).map(k => [k, f[k]]));
      if (base.t === 'string' && !f.optional && f.type !== 'id') rule.minLength ??= 1;
      if (base.format) rule.format = base.format;
      if (Object.keys(rule).length) rules[f.name] = rule;
    }
    if (n.fields[0]?.name !== 'id' || n.fields[0].type !== 'id') refuse('the first field must be { "name": "id", "type": "id" }');
    model.entities[name] = { id: n['@id'], name, label: n.label || name, node: n, fields, types, rules, type: T.record(name, types), machine: null, invariants: [] };
  });
  for (const e of Object.values(model.entities)) for (const inv of e.node.invariants || []) guard(e.id, () => {
    shape(inv, ['id', 'that', 'message'], [], 'invariant');
    e.invariants.push({ clause: `${e.id}#${inv.id}`, message: inv.message, js: compile(inv.that, { vars: { self: { type: e.type, js: 'self' } } }, T.bool).js });
  });
  each('StateMachine', n => {
    shape(n, ['entity', 'field', 'initial', 'transitions'], ['label']);
    const e = model.entities[local(get(n.entity, 'Entity')['@id'])] || refuse(`${n.entity} has errors`);
    const type = e.types[n.field];
    if (type?.t !== 'enum') refuse(`${n.field} must be an enum field of ${e.name}`);
    const known = v => type.values.includes(v) || refuse(`"${v}" is not a ${type.name}`);
    known(n.initial);
    const transitions = dict();
    for (const t of n.transitions) {
      shape(t, ['name', 'from', 'to'], [], 'transition');
      identifier(t.name, 'a transition name');
      t.from.forEach(known); known(t.to);
      transitions[t.name] = t;
    }
    const reachable = new Set([n.initial]);
    for (let grew = true; grew;) { grew = false; for (const t of n.transitions) if (t.from.some(f => reachable.has(f)) && !reachable.has(t.to)) { reachable.add(t.to); grew = true; } }
    for (const v of type.values) if (!reachable.has(v)) issue('error', n['@id'], `state "${v}" can never be reached from "${n.initial}"`);
    e.machine = { id: n['@id'], field: n.field, initial: n.initial, transitions };
  });

  // --- interfaces ------------------------------------------------------------
  const domain = dict();
  for (const x of [...Object.values(model.enums), ...Object.values(model.entities)]) domain[kebab(x.name)] = x.type;
  for (const [file, doc] of files) if (doc.kind === 'wit') guard(doc.clauses[0].id, () => {
    const i = readInterface(doc, domain);
    if (model.interfaces[i.name]) refuse(`interface ${i.name} is defined twice`);
    model.interfaces[i.name] = { ...i, file };
  });

  // --- wiring and policy -----------------------------------------------------
  each('Module', n => {
    shape(n, ['implements', 'owns'], ['uses', 'label']);
    const i = model.interfaces[camel(n.implements)] || refuse(`there is no interface "${n.implements}"`);
    if (model.modules[i.name]) refuse(`${i.name} is already implemented by ${model.modules[i.name].id}`);
    const m = { id: n['@id'], name: i.name, interface: i, owns: [], modules: [], skills: [] };
    for (const e of n.owns) {
      get(e, 'Entity');
      const taken = Object.values(model.modules).find(o => o.owns.includes(local(e)));
      if (taken) refuse(`${e} is already owned by ${taken.id}. One module owns each entity; others call it`);
      m.owns.push(local(e));
    }
    for (const u of n.uses || []) {
      if (u.startsWith('commons:')) { m.skills.push(commons.find(u) || refuse(`${u} is not on this machine. kgbuild fetches skills from the Commons, so run: kgbuild build. Already here: ${commons.list().join(', ')}`)); } else m.modules.push(get(u, 'Module'));
    }
    model.modules[i.name] = m;
  });
  for (const m of Object.values(model.modules)) m.modules = m.modules.map(n => Object.values(model.modules).find(x => x.id === n['@id'])).filter(Boolean);
  const visiting = [], settled = new Set();
  const walk = m => {
    if (settled.has(m)) return;
    if (visiting.includes(m)) return issue('error', m.id, `modules may not depend on each other in a circle: ${[...visiting.slice(visiting.indexOf(m)), m].map(x => x.name).join(' -> ')}`);
    visiting.push(m); m.modules.forEach(walk); visiting.pop(); settled.add(m);
  };
  Object.values(model.modules).forEach(walk);
  model.cyclic = model.issues.some(i => i.message.startsWith('modules may not depend'));
  for (const i of Object.values(model.interfaces)) if (!model.modules[i.name]) issue('error', i.id, `no Module implements ${i.name}`);

  each('Policy', n => {
    shape(n, ['module', 'allow']);
    const m = Object.values(model.modules).find(x => x.id === n.module) || refuse(`${n.module} is not a Module`);
    if (model.policies[m.name]) refuse(`${m.name} already has a policy`);
    for (const g of n.allow) {
      const [verb, target] = g.split(' ');
      if (verb === 'store.read' || verb === 'store.write') {
        if (!m.owns.includes(local(get(target, 'Entity')['@id']))) refuse(`${m.name} does not own ${target}, so it cannot be granted "${g}"`);
      } else if (!['clock.now', 'random.id'].includes(g)) refuse(`unknown capability "${g}". Use store.read <entity>, store.write <entity>, clock.now or random.id`);
    }
    model.policies[m.name] = { id: n['@id'], allow: new Set(n.allow), used: new Set() };
  });

  each('Operation', n => {
    shape(n, ['implements', 'steps'], ['label']);
    const [i, op] = String(n.implements).split('.');
    const signature = model.interfaces[i]?.ops[op] || refuse(`there is no operation "${n.implements}" in any interface`);
    if (model.operations[n.implements]) refuse(`${n.implements} is already defined by ${model.operations[n.implements].id}`);
    model.operations[n.implements] = { id: n['@id'], key: n.implements, module: i, name: op, node: n, signature, writes: false, raises: new Set(), calls: new Set(), binds: {}, js: null };
  });
  for (const i of Object.values(model.interfaces)) for (const op of Object.values(i.ops)) {
    if (!model.operations[`${i.name}.${op.name}`]) issue('error', op.id, `no Operation implements ${i.name}.${op.name}`);
  }

  // --- HTTP ------------------------------------------------------------------
  each('HttpBinding', n => {
    shape(n, ['operation', 'method', 'path'], ['body', 'status']);
    const op = model.operations[n.operation] || refuse(`there is no operation "${n.operation}"`);
    if (!['GET', 'POST', 'PUT', 'PATCH', 'DELETE'].includes(n.method)) refuse(`unknown method ${n.method}`);
    if (!/^\/api(\/([a-z0-9-]+|\{[a-z][A-Za-z0-9]*\}))+$/.test(n.path)) refuse('path must look like /api/pets/{id}');
    if (model.bindings[n.operation]) refuse(`${n.operation} is already bound`);
    const key = `${n.method} ${n.path.replace(/\{[^}]+\}/g, '{}')}`;
    const twin = Object.values(model.bindings).find(b => b.key === key);
    if (twin) refuse(`${n.method} ${n.path} is already bound to ${twin.operation}`);
    const holes = [...n.path.matchAll(/\{([^}]+)\}/g)].map(m => m[1]);
    const params = op.signature.params.map(p => {
      const simple = !['record', 'list'].includes(plain(p.type).t);
      if (holes.includes(p.name)) return simple ? { ...p, in: 'path' } : refuse(`${p.name} cannot be part of a path`);
      if (n.body === p.name) return { ...p, in: 'whole' };
      if (['GET', 'DELETE'].includes(n.method)) return simple ? { ...p, in: 'query' } : refuse(`${p.name} is a ${show(p.type)}; ${n.method} can only carry simple values`);
      return { ...p, in: 'body' };
    });
    if (params.some(p => p.in === 'whole') && params.some(p => p.in === 'body')) refuse(`"${n.body}" fills the whole body, so no other parameter fits`);
    for (const hole of [...holes, ...(n.body ? [n.body] : [])]) if (!op.signature.params.some(p => p.name === hole)) refuse(`${n.operation} has no parameter "${hole}"`);
    model.bindings[n.operation] = { id: n['@id'], key, operation: n.operation, method: n.method, path: n.path, params, status: n.status || (n.method === 'POST' ? 201 : 200) };
  });
  const errorNode = single('HttpErrors', false);
  if (errorNode) guard(errorNode['@id'], () => {
    for (const [code, status] of Object.entries(shape(errorNode, ['status']).status)) {
      if (!Number.isInteger(status) || status < 400 || status > 499) refuse(`${code} must map to a 4xx status`);
      model.httpErrors[code] = status;
    }
  });
  for (const b of Object.values(model.bindings)) for (const e of model.operations[b.operation].signature.errors || []) {
    if (!model.httpErrors[e]) issue('error', b.id, `${b.operation} can fail with "${e}" but HttpErrors gives it no status`);
  }

  // --- seeds, copy, app --------------------------------------------------------
  model.seeds = [];
  each('Seed', n => {
    shape(n, ['entity', 'rows']);
    const e = model.entities[local(get(n.entity, 'Entity')['@id'])] || refuse(`${n.entity} has errors`);
    n.rows.forEach((row, i) => {
      const name = row.id || `row ${i + 1}`;
      for (const k of Object.keys(row)) if (!e.types[k]) refuse(`${name}: ${e.name} has no field "${k}"`);
      for (const [k, t] of Object.entries(e.types)) {
        if (row[k] === undefined) { if (t.t !== 'option') refuse(`${name}: "${k}" is missing`); continue; }
        const p = plain(t);
        if (p.t === 'enum' && !p.values.includes(row[k])) refuse(`${name}: "${row[k]}" is not a ${p.name}`);
      }
    });
    model.seeds.push({ id: n['@id'], entity: e.name, rows: n.rows });
  });
  for (const e of Object.values(model.entities)) for (const f of Object.values(e.fields)) if (f.ref) {
    const target = model.seeds.filter(s => s.entity === local(f.ref)).flatMap(s => s.rows.map(r => r.id));
    for (const s of model.seeds) if (s.entity === e.name) for (const r of s.rows) {
      if (r[f.name] && !target.includes(r[f.name])) issue('error', s.id, `${r.id}: ${f.name} points at "${r[f.name]}", which no seed defines`);
    }
  }
  model.copy = single('Copy', false);
  model.theme = single('Theme', false);
  model.web = single('WebApp', false);
  model.app = single('App', !partial);
  if (model.app) guard(model.app['@id'], () => {
    shape(model.app, ['modules'], ['web', 'currency', 'label']);
    model.app.modules.forEach(m => get(m, 'Module'));
    for (const m of Object.values(model.modules)) if (!model.app.modules.includes(m.id)) issue('error', model.app['@id'], `${m.id} is not part of the app`);
    if (model.app.currency && !/^[A-Z]{3}$/.test(model.app.currency)) refuse('currency must be an ISO code like USD');
    if (model.app.web) get(model.app.web, 'WebApp');
  });
  each('Screen', n => { model.screens.push(n); });

  for (const doc of files.values()) if (doc.kind === 'feature') guard(doc.clauses[0].id, () => model.features.push(readFeature(doc)));
  return model;
}

module.exports = { load, shape, identifier, refuse, local, FIELD_TYPES, ContractIssue, fits };
