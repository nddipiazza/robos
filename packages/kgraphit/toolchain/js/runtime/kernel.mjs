// The kernel every generated service links against: contract checks, traps and capability scoping.

/** A contract refused the call. `clause` names the exact clause that said no. */
export class Trap extends Error {
  constructor(code, clause, details) {
    super(code);
    this.name = 'Trap';
    Object.assign(this, { code, clause, details });
  }
}
export const trap = (code, clause, details) => { throw new Trap(code, clause, details); };

/** Call another module and translate its errors into ours. The build proves that `map` covers all of them. */
export function relay(fn, map, clause) {
  try { return fn(); } catch (e) {
    if (e instanceof Trap && Object.hasOwn(map, e.code)) throw new Trap(map[e.code], clause, e.details);
    throw e;
  }
}

/** Check a value against a type and return a clean copy. Problems are collected, not thrown one at a time. */
export function conform(type, value, path, issues) {
  const bad = message => { issues.push({ field: path, message }); return undefined; };
  if (type.t === 'option') return value === undefined || value === null ? null : conform(type.of, value, path, issues);
  if (value === undefined || value === null) return bad('is required');
  switch (type.t) {
    case 'string': return typeof value === 'string' ? value : bad('must be text');
    case 'bool': return typeof value === 'boolean' ? value : bad('must be true or false');
    case 'float': return typeof value === 'number' && Number.isFinite(value) ? value : bad('must be a number');
    case 'int':
      if (!Number.isSafeInteger(value)) return bad('must be a whole number');
      return type.min !== undefined && value < type.min ? bad(`must be at least ${type.min}`) : value;
    case 'enum': return type.values.includes(value) ? value : bad(`must be one of: ${type.values.join(', ')}`);
    case 'list': return Array.isArray(value) ? value.map((v, i) => conform(type.of, v, `${path}[${i}]`, issues)) : bad('must be a list');
    case 'record': {
      if (typeof value !== 'object' || Array.isArray(value)) return bad('must be an object');
      const at = k => (path ? `${path}.${k}` : k), out = {};
      for (const k of Object.keys(value)) if (!Object.hasOwn(type.fields, k)) issues.push({ field: at(k), message: 'is not part of the contract' });
      for (const [k, t] of Object.entries(type.fields)) out[k] = conform(t, Object.hasOwn(value, k) ? value[k] : undefined, at(k), issues);
      return out;
    }
    default: throw new Error(`Unknown type ${type.t}`);
  }
}
export function check(type, value, clause) {
  const issues = [], out = conform(type, value, '', issues);
  if (issues.length) trap('invalid', clause, issues);
  return out;
}

const EMAIL = /^[^\s@]{1,64}@[^\s@.]+(\.[^\s@.]+)+$/;
/** Build a valid entity or trap with every field that is wrong. */
export function make(entity, draft) {
  const issues = [], value = conform({ t: 'record', fields: entity.types }, draft, '', issues);
  for (const [k, rule] of Object.entries(entity.rules)) {
    const v = value[k], say = message => issues.push({ field: k, message });
    if (v === null || v === undefined || issues.some(i => i.field === k)) continue;
    if (typeof v === 'string') {
      if (rule.minLength && v.trim().length < rule.minLength) say(rule.minLength === 1 ? 'is required' : `needs at least ${rule.minLength} characters`);
      if (rule.maxLength && v.length > rule.maxLength) say(`must be ${rule.maxLength} characters or fewer`);
      if (rule.format === 'email' && !EMAIL.test(v)) say('must be an email address');
      if (rule.format === 'datetime' && Number.isNaN(Date.parse(v))) say('must be a date');
    }
    if (typeof v === 'number') {
      const shown = n => (rule.format === 'money' ? (n / 100).toFixed(2) : n);
      if (rule.min !== undefined && v < rule.min) say(`must be at least ${shown(rule.min)}`);
      if (rule.max !== undefined && v > rule.max) say(`must be at most ${shown(rule.max)}`);
    }
  }
  if (!issues.length) for (const i of entity.invariants) if (!i.holds(value)) trap('invalid', i.clause, [{ field: '', message: i.message }]);
  if (issues.length) trap('invalid', entity.clause, issues);
  return Object.freeze(value);
}

/** Sort by [fieldName, direction]; ids break ties so results never depend on insertion order. */
export const ordered = (rows, ...keys) => [...rows].sort((a, b) => {
  for (const [k, dir] of [...keys, ['id', 1]]) {
    const x = a[k] ?? null, y = b[k] ?? null;
    if (x === y) continue;
    if (x === null) return 1;
    if (y === null) return -1;
    return (x < y ? -1 : 1) * dir;
  }
  return 0;
});

/** Give a module only what its policy grants. Anything else is absent, not merely forbidden. */
export function grant(policy, host) {
  const caps = { store: {} };
  const reads = new Set(policy.read), writes = new Set(policy.write);
  const guard = (set, name, verb) => { if (!set.has(name)) trap('denied', policy.clause, `${policy.module} may not ${verb} ${name}`); };
  caps.store.get = (name, id) => { guard(reads, name, 'read'); return host.store.get(name, id); };
  caps.store.all = name => { guard(reads, name, 'read'); return host.store.all(name); };
  caps.store.put = (name, row) => { guard(writes, name, 'write'); return host.store.put(name, row); };
  caps.store.remove = (name, id) => { guard(writes, name, 'write'); return host.store.remove(name, id); };
  if (policy.clock) caps.clock = { now: host.clock };
  if (policy.random) caps.random = { id: host.id };
  return Object.freeze(caps);
}

/** Wrap a generated implementation: every call is checked against its interface and runs as one transaction. */
export function service(ops, impl, store) {
  return Object.freeze(Object.fromEntries(Object.entries(ops).map(([name, op]) => [name, raw =>
    store.transaction(() => impl[name](check(op.input, raw ?? {}, op.clause)))])));
}
