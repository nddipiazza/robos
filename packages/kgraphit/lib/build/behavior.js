'use strict';
// Lowers one Operation (a list of steps) to JavaScript, proving as it goes that
//   every name and type is right, every failure is a declared error, every capability is granted by policy,
//   and a lifecycle field only changes through a declared transition.
const { T, compile, fits, show, plain } = require('../graph/cel');
const { shape, identifier, refuse, local } = require('../graph/model');
const js = JSON.stringify;

const VERBS = ['find', 'load', 'require', 'call', 'create', 'update', 'transition', 'delete', 'return'];

function compileOperation(model, op) {
  const module = model.modules[op.module] || refuse(`no Module implements ${op.module}`);
  const policy = model.policies[op.module] || refuse(`${module.id} has no Policy, so it may not touch anything. Add one in policy/`);
  const { signature } = op;
  const errors = signature.errors || [];
  const vars = { input: { type: T.record('input', Object.fromEntries(signature.params.map(p => [p.name, p.type]))), js: 'input' } };
  const fns = { 'clock.now': { params: [], result: { t: 'string', format: 'datetime' }, js: 'caps.clock.now' } };
  for (const s of module.skills) Object.assign(fns, s.fns);
  const lines = [];
  let returned = false;

  const need = capability => {
    if (!policy.allow.has(capability)) refuse(`needs the capability "${capability}", which ${policy.id} does not grant`);
    policy.used.add(capability);
  };
  const expr = (src, expected, extra) => {
    const out = compile(src, { vars: extra ? { ...vars, ...extra } : vars, fns }, expected);
    if (out.uses.has('clock.now')) need('clock.now');
    return out;
  };
  const entity = id => {
    const e = model.entities[local(String(id))];
    if (!e || e.id !== id) refuse(`${id} is not an Entity`);
    if (!module.owns.includes(e.name)) {
      const owner = Object.values(model.modules).find(m => m.owns.includes(e.name));
      refuse(`${module.name} does not own ${e.name}. ${owner ? `Call an operation of ${owner.name} instead` : 'No module owns it'}`);
    }
    return e;
  };
  const error = code => {
    if (!errors.includes(code)) refuse(`"${code}" is not an error of ${op.key}. ${errors.length ? `It can fail with: ${errors.join(', ')}` : 'Its interface declares no errors'}`);
    op.raises.add(code);
    return js(code);
  };
  const bind = (name, type) => {
    identifier(name, 'a result name');
    if (Object.hasOwn(vars, name)) refuse(`"${name}" is already in use`);
    vars[name] = { type, js: name };
    return name;
  };
  const variable = name => {
    const v = Object.hasOwn(vars, name) ? vars[name] : null;
    const e = v && Object.values(model.entities).find(x => x.type === v.type);
    if (!e) refuse(`"${name}" is not an entity loaded by an earlier step`);
    return entity(e.id);
  };
  // Remember which entity field an input ends up in, so forms can borrow its label and limits.
  const trace = (source, e, field) => { const m = String(source).match(/^input\.([\w.]+)$/); if (m) op.binds[m[1]] ||= { entity: e.name, field }; };
  /** Fields for create/update: everything `from` has in common with the entity, then `set` on top. */
  function assignments(step, e, { creating }) {
    const out = {};
    const settable = f => {
      if (!e.types[f]) refuse(`${e.name} has no field "${f}"`);
      if (f === 'id') refuse('ids are assigned by the store');
      if (f === e.machine?.field) refuse(`${e.name}.${f} is a lifecycle field; change it with a transition`);
    };
    if (step.from) {
      const src = expr(step.from);
      if (src.type.t !== 'record') refuse(`"from" must be a record, got ${show(src.type)}`);
      for (const [f, t] of Object.entries(src.type.fields)) {
        settable(f);
        if (!fits(t, e.types[f])) refuse(`${step.from}.${f} is ${show(t)} but ${e.name}.${f} is ${show(e.types[f])}`);
        out[f] = `${src.js}.${f}`;
        trace(`${step.from}.${f}`, e, f);
      }
    }
    for (const [f, src] of Object.entries(step.set || {})) { settable(f); out[f] = expr(src, e.types[f]).js; trace(src, e, f); }
    if (creating) for (const [f, t] of Object.entries(e.types)) {
      if (f === 'id' || f === e.machine?.field || out[f]) continue;
      if (e.fields[f].default !== undefined) out[f] = js(e.fields[f].default);
      else if (t.t !== 'option') refuse(`${e.name}.${f} is required but this step does not set it`);
    }
    return Object.entries(out).map(([f, v]) => `${f}: ${v}`);
  }

  const DO = {
    find(s) {
      shape(s, ['find', 'as'], ['where', 'orderBy'], 'find');
      const e = entity(s.find);
      need(`store.read ${e.id}`);
      let out = `caps.store.all(${js(e.name)})`;
      if (s.where) out += `.filter(it => ${expr(s.where, T.bool, { it: { type: e.type, js: 'it' } }).js})`;
      const keys = (s.orderBy || []).map(k => {
        const f = k.replace(/^-/, '');
        if (!e.types[f] || ['list', 'record'].includes(plain(e.types[f]).t)) refuse(`cannot order by "${f}"`);
        return `[${js(f)}, ${k.startsWith('-') ? -1 : 1}]`;
      });
      return `const ${bind(s.as, T.list(e.type))} = ordered(${[out, ...keys].join(', ')});`;
    },
    load(s) {
      shape(s, ['load', 'by', 'as', 'else'], [], 'load');
      const e = entity(s.load);
      need(`store.read ${e.id}`);
      const by = expr(s.by, T.string);
      return `let ${bind(s.as, e.type)} = caps.store.get(${js(e.name)}, ${by.js}) ?? trap(${error(s.else)}, clause);`;
    },
    require(s) {
      shape(s, ['require', 'else'], [], 'require');
      return `if (!${expr(s.require, T.bool).js}) trap(${error(s.else)}, clause);`;
    },
    call(s) {
      shape(s, ['call'], ['with', 'as', 'else'], 'call');
      const [m, name] = s.call.split('.');
      const target = module.modules.find(x => x.name === m) || refuse(`${module.id} does not use "${m}". Add it to "uses" in wiring/`);
      const callee = model.operations[s.call] || refuse(`there is no operation "${s.call}"`);
      op.calls.add(s.call);
      const given = s.with || {}, sig = callee.signature;
      for (const k of Object.keys(given)) if (!sig.params.some(p => p.name === k)) refuse(`${s.call} has no parameter "${k}"`);
      const args = sig.params.flatMap(p => {
        if (given[p.name] === undefined) return p.type.t === 'option' ? [] : refuse(`${s.call} needs "${p.name}"`);
        const link = String(given[p.name]).match(/^input\.([\w.]+)$/);
        if (link) (op.links ||= []).push([link[1], s.call, p.name]);
        return [`${p.name}: ${expr(given[p.name], p.type).js}`];
      });
      const map = s.else || {};
      for (const e of sig.errors || []) if (!Object.hasOwn(map, e)) refuse(`${s.call} can fail with "${e}"; say what that means here in "else"`);
      for (const e of Object.keys(map)) if (!(sig.errors || []).includes(e)) refuse(`${s.call} never fails with "${e}"`);
      const pairs = Object.entries(map).map(([k, v]) => `${js(k)}: ${error(v)}`);
      const run = `relay(() => deps.${target.name}.${name}({ ${args.join(', ')} }), { ${pairs.join(', ')} }, clause);`;
      if (s.as && !sig.result) refuse(`${s.call} returns nothing`);
      return s.as ? `const ${bind(s.as, sig.result)} = ${run}` : run;
    },
    create(s) {
      shape(s, ['create', 'as'], ['from', 'set'], 'create');
      const e = entity(s.create);
      need(`store.write ${e.id}`); need('random.id');
      op.writes = true;
      const fields = ['id: caps.random.id()', ...assignments(s, e, { creating: true }), ...(e.machine ? [`${e.machine.field}: ${js(e.machine.initial)}`] : [])];
      return `let ${bind(s.as, e.type)} = caps.store.put(${js(e.name)}, make(${e.name}, { ${fields.join(', ')} }));`;
    },
    update(s) {
      shape(s, ['update'], ['from', 'set'], 'update');
      const e = variable(s.update);
      need(`store.write ${e.id}`);
      op.writes = true;
      return `${s.update} = caps.store.put(${js(e.name)}, make(${e.name}, { ...${s.update}, ${assignments(s, e, {}).join(', ')} }));`;
    },
    transition(s) {
      shape(s, ['transition', 'via', 'else'], ['set'], 'transition');
      const e = variable(s.transition);
      const t = e.machine?.transitions[s.via] || refuse(`${e.name} has no transition "${s.via}"${e.machine ? `. It has: ${Object.keys(e.machine.transitions).join(', ')}` : ''}`);
      need(`store.write ${e.id}`);
      op.writes = true;
      const { field } = e.machine, x = s.transition;
      return `if (!${js(t.from)}.includes(${x}.${field})) trap(${error(s.else)}, clause);\n`
        + `    ${x} = caps.store.put(${js(e.name)}, make(${e.name}, { ...${[x, ...assignments(s, e, {}), `${field}: ${js(t.to)}`].join(', ')} }));`;
    },
    delete(s) {
      shape(s, ['delete'], [], 'delete');
      const e = variable(s.delete);
      need(`store.write ${e.id}`);
      op.writes = true;
      return `caps.store.remove(${js(e.name)}, ${s.delete}.id);`;
    },
    return(s) {
      shape(s, ['return'], [], 'return');
      returned = true;
      const want = signature.result || refuse(`${op.key} returns nothing in its interface`);
      if (typeof s.return === 'string') return `return ${expr(s.return, want).js};`;
      if (want.t !== 'record') refuse(`${op.key} returns ${show(want)}, not an object`);
      for (const k of Object.keys(s.return)) if (!Object.hasOwn(want.fields, k)) refuse(`${want.name} has no field "${k}"`);
      const out = Object.entries(want.fields).map(([k, t]) => {
        if (s.return[k] === undefined) return t.t === 'option' ? `${k}: null` : refuse(`${want.name}.${k} is missing`);
        return `${k}: ${expr(s.return[k], t).js}`;
      });
      return `return { ${out.join(', ')} };`;
    },
  };

  const ids = new Set();
  let failed = false;
  for (const step of op.node.steps) {
    const clause = `${op.id}#${step.id || '?'}`;
    const code = model.guard(clause, () => {
      if (!/^[a-z][a-z0-9-]*$/.test(step.id || '')) refuse('every step needs an "id" like "check-status"; it is what errors and reviews point at', op.id);
      if (ids.has(step.id)) refuse(`two steps are called "${step.id}"`);
      ids.add(step.id);
      if (returned) refuse('nothing may follow "return"');
      const verbs = VERBS.filter(v => step[v] !== undefined);
      if (verbs.length !== 1) refuse(`a step does exactly one of: ${VERBS.join(', ')}`);
      return DO[verbs[0]](step);
    });
    // Later steps depend on earlier ones, so stop at the first problem instead of reporting its echoes.
    if (code === undefined) { failed = true; break; }
    lines.push(`    clause = ${js(clause)};\n    ${code}`);
  }
  if (failed) return;
  if (signature.result && !returned) refuse(`${op.key} must end with "return"`);
  for (const e of errors) if (!op.raises.has(e)) model.issue('warning', signature.id, `declares the error "${e}" but nothing raises it`);
  op.js = `  ${op.name}(input) {\n    let clause;\n${lines.join('\n')}\n  },`;
}

function compileAll(model) {
  for (const op of Object.values(model.operations)) model.guard(op.id, () => compileOperation(model, op));
  // Follow calls: a write or a field binding behind another module counts too.
  const seen = new Set();
  const settle = op => {
    if (!op || seen.has(op)) return op;
    seen.add(op);
    for (const c of op.calls) if (settle(model.operations[c])?.writes) op.writes = true;
    for (const [from, callee, param] of op.links || []) {
      const b = model.operations[callee].binds;
      for (const [k, v] of Object.entries(b)) if (k === param || k.startsWith(`${param}.`)) op.binds[from + k.slice(param.length)] ||= v;
    }
    return op;
  };
  Object.values(model.operations).forEach(settle);
  for (const b of Object.values(model.bindings)) {
    if (b.method === 'GET' && model.operations[b.operation].writes) model.issue('error', b.id, `GET must not change anything, but ${b.operation} writes. Use POST, PUT, PATCH or DELETE`);
  }
  if (model.issues.some(i => i.level === 'error')) return; // unused grants are only certain once everything compiles
  for (const p of Object.values(model.policies)) for (const g of p.allow) if (!p.used.has(g)) model.issue('warning', p.id, `grants "${g}" but nothing uses it`);
}

module.exports = { compileAll };
