'use strict';
// Typed expressions: a subset of CEL (Common Expression Language).
// Expressions have no loops, no assignment and no side effects, so every one terminates and is safe to evaluate anywhere.
// Capabilities (clock.now) and linked skills (text.matches) appear as typed functions and only when they are in scope.

const T = {
  string: { t: 'string' }, int: { t: 'int' }, float: { t: 'float' }, bool: { t: 'bool' }, null: { t: 'null' },
  list: of => ({ t: 'list', of }), option: of => (of.t === 'option' ? of : { t: 'option', of }),
  enum: (name, values) => ({ t: 'enum', name, values }), record: (name, fields) => ({ t: 'record', name, fields }),
};
class ExprError extends Error { constructor(m) { super(m); this.name = 'ExprError'; } }

const show = t => t.t === 'list' ? `list<${show(t.of)}>` : t.t === 'option' ? `option<${show(t.of)}>`
  : t.t === 'enum' || t.t === 'record' ? t.name : t.format ? `${t.t} (${t.format})` : t.t;
const plain = t => (t.t === 'option' ? t.of : t);

/** Can a value of type `from` be used where `to` is expected? */
function fits(from, to) {
  if (to.t === 'option') return from.t === 'null' || fits(plain(from), to.of);
  if (from.t !== to.t) return from.t === 'int' && to.t === 'float';
  if (to.t === 'list') return from.of.t === 'never' || fits(from.of, to.of);
  if (to.t === 'enum') return from.name === to.name;
  if (to.t === 'record') return from.name === to.name
    || Object.entries(to.fields).every(([k, v]) => from.fields[k] ? fits(from.fields[k], v) : v.t === 'option');
  return true;
}

const TOKEN = /\s*(?:(\d+\.\d+|\d+)|([A-Za-z_]\w*)|('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")|(==|!=|<=|>=|&&|\|\||[-+*\/%<>!?:.,()\[\]]))/y;
function tokenize(src) {
  const out = [];
  TOKEN.lastIndex = 0;
  while (src.slice(TOKEN.lastIndex).trim()) {
    const at = TOKEN.lastIndex, m = TOKEN.exec(src);
    if (!m) throw new ExprError(`unexpected "${src.slice(at).trim()[0]}" in: ${src}`);
    if (m[1]) out.push({ k: 'num', v: m[1] });
    else if (m[2]) out.push({ k: 'id', v: m[2] });
    else if (m[3]) out.push({ k: 'str', v: m[3].slice(1, -1).replace(/\\(.)/g, (_, c) => ({ n: '\n', t: '\t' }[c] || c)) });
    else out.push({ k: m[4], v: m[4] });
  }
  return out;
}

function parse(src) {
  if (typeof src !== 'string') throw new ExprError(`expected an expression in quotes, got ${JSON.stringify(src)}`);
  const tokens = tokenize(src);
  let i = 0;
  const peek = (...k) => tokens[i] && k.includes(tokens[i].k);
  const next = () => tokens[i++];
  const want = k => { if (!peek(k)) throw new ExprError(`expected "${k}" ${tokens[i] ? `before "${tokens[i].v}"` : 'at the end'} in: ${src}`); return next(); };
  const LEVELS = [['||'], ['&&'], ['==', '!=', '<', '<=', '>', '>=', 'in'], ['+', '-'], ['*', '/', '%']];
  const isIn = () => tokens[i]?.k === 'id' && tokens[i].v === 'in';
  function binary(level) {
    if (level === LEVELS.length) return unary();
    let left = binary(level + 1);
    while (peek(...LEVELS[level]) || (level === 2 && isIn())) {
      const op = next().v;
      left = { k: 'bin', op, a: left, b: binary(level + 1) };
      if (level === 2 && (peek(...LEVELS[2]) || isIn())) throw new ExprError(`use parentheses to combine comparisons in: ${src}`);
    }
    return left;
  }
  function expr() {
    const test = binary(0);
    if (!peek('?')) return test;
    next(); const a = expr(); want(':');
    return { k: 'if', test, a, b: expr() };
  }
  const unary = () => (peek('!', '-') ? { k: 'un', op: next().k, a: unary() } : postfix());
  function args() {
    const out = [];
    want('(');
    while (!peek(')')) { out.push(expr()); if (!peek(')')) want(','); }
    next();
    return out;
  }
  function postfix() {
    let node = primary();
    for (;;) {
      if (peek('.')) {
        next(); const name = want('id').v;
        node = peek('(') ? { k: 'method', o: node, name, args: args() } : { k: 'get', o: node, name };
      } else if (peek('[')) { next(); node = { k: 'index', o: node, i: expr() }; want(']'); } else return node;
    }
  }
  function primary() {
    if (!tokens[i]) throw new ExprError(`unfinished expression: ${src || '(empty)'}`);
    const t = next();
    if (t.k === 'num') return t.v.includes('.') ? { k: 'lit', v: Number(t.v), t: T.float } : { k: 'lit', v: Number(t.v), t: T.int };
    if (t.k === 'str') return { k: 'lit', v: t.v, t: T.string };
    if (t.k === '(') { const e = expr(); want(')'); return e; }
    if (t.k === '[') { const items = []; while (!peek(']')) { items.push(expr()); if (!peek(']')) want(','); } next(); return { k: 'list', items }; }
    if (t.k === 'id') {
      if (t.v === 'true' || t.v === 'false') return { k: 'lit', v: t.v === 'true', t: T.bool };
      if (t.v === 'null') return { k: 'lit', v: null, t: T.null };
      return peek('(') ? { k: 'call', name: t.v, args: args() } : { k: 'id', name: t.v };
    }
    throw new ExprError(`unexpected "${t.v}" in: ${src}`);
  }
  const ast = expr();
  if (tokens[i]) throw new ExprError(`unexpected "${tokens[i].v}" in: ${src}`);
  return ast;
}

// A dotted path such as input.status can be narrowed from option<T> to T by a null test.
const pathOf = n => n.k === 'id' ? n.name : n.k === 'get' && pathOf(n.o) ? `${pathOf(n.o)}.${n.name}` : null;
function factsOf(n, truth) {
  if (n.k === 'un' && n.op === '!') return factsOf(n.a, !truth);
  if (n.k === 'bin' && n.op === (truth ? '&&' : '||')) return [...factsOf(n.a, truth), ...factsOf(n.b, truth)];
  if (n.k === 'bin' && n.op === (truth ? '!=' : '==')) {
    const other = n.b.t?.t === 'null' ? n.a : n.a.t?.t === 'null' ? n.b : null;
    return other && pathOf(other) ? [pathOf(other)] : [];
  }
  return [];
}

const js = JSON.stringify;
/**
 * Type-check and translate to JavaScript.
 * scope: { known?: names already proven not null, vars: {name: {type, js}}, fns: {'ns.name' | name: {params, result, js}} }
 * @returns {{type, js, uses:Set<string>}} uses lists the functions called
 */
function compile(src, scope, expected) {
  const uses = new Set();
  const visit = (n, vars, known) => {
    const go = (m, v = vars, k = known) => visit(m, v, k);
    switch (n.k) {
      case 'lit': return { type: n.t, js: js(n.v), lit: n.v };
      case 'id': {
        const v = Object.hasOwn(vars, n.name) ? vars[n.name] : null;
        if (!v) throw new ExprError(`unknown name "${n.name}". In scope: ${Object.keys(vars).join(', ') || 'nothing'}`);
        return { type: known.has(n.name) ? plain(v.type) : v.type, js: v.js };
      }
      case 'get': {
        const o = go(n.o);
        if (o.type.t === 'option') throw new ExprError(`"${pathOf(n.o) || 'this value'}" may be null; test it first (x != null && ...)`);
        if (o.type.t !== 'record' || !Object.hasOwn(o.type.fields, n.name)) {
          throw new ExprError(`${show(o.type)} has no field "${n.name}"${o.type.fields ? `. It has: ${Object.keys(o.type.fields).join(', ')}` : ''}`);
        }
        const type = o.type.fields[n.name];
        return { type: known.has(pathOf(n)) ? plain(type) : type, js: `${o.js}.${n.name}` };
      }
      case 'index': {
        const o = go(n.o), i = go(n.i);
        if (o.type.t !== 'list' || i.type.t !== 'int') throw new ExprError('only list[int] can be indexed');
        return { type: T.option(o.type.of), js: `(${o.js}[${i.js}] ?? null)` };
      }
      case 'list': {
        const items = n.items.map(x => go(x));
        const of = items[0]?.type || { t: 'never' };
        for (const x of items) if (!fits(x.type, of)) throw new ExprError(`a list cannot mix ${show(of)} and ${show(x.type)}`);
        return { type: T.list(of), js: `[${items.map(x => x.js).join(', ')}]`, items };
      }
      case 'un': {
        const a = go(n.a);
        if (n.op === '!' ? a.type.t !== 'bool' : !['int', 'float'].includes(a.type.t)) throw new ExprError(`"${n.op}" does not apply to ${show(a.type)}`);
        return { type: a.type, js: `${n.op}(${a.js})` };
      }
      case 'if': {
        const c = go(n.test);
        if (c.type.t !== 'bool') throw new ExprError('the test before "?" must be true or false');
        const a = go(n.a, vars, new Set([...known, ...factsOf(n.test, true)]));
        const b = go(n.b, vars, new Set([...known, ...factsOf(n.test, false)]));
        const type = a.type.t === 'null' ? T.option(b.type) : b.type.t === 'null' ? T.option(a.type)
          : fits(a.type, b.type) ? b.type : fits(b.type, a.type) ? a.type : null;
        if (!type) throw new ExprError(`both sides of ":" must agree, got ${show(a.type)} and ${show(b.type)}`);
        return { type, js: `(${c.js} ? ${a.js} : ${b.js})` };
      }
      case 'bin': return binary(n, go, known, vars);
      case 'call': case 'method': return call(n, go, vars, known);
    }
  };
  function binary(n, go, known, vars) {
    if (n.op === '&&' || n.op === '||') {
      const a = go(n.a), b = go(n.b, vars, new Set([...known, ...factsOf(n.a, n.op === '&&')]));
      if (a.type.t !== 'bool' || b.type.t !== 'bool') throw new ExprError(`"${n.op}" joins true/false values, got ${show(a.type)} and ${show(b.type)}`);
      return { type: T.bool, js: `(${a.js} ${n.op} ${b.js})` };
    }
    const a = go(n.a), b = go(n.b);
    // A string literal beside an enum must be one of its values.
    const literal = (x, y) => {
      const e = plain(y.type);
      if (e.t !== 'enum' || typeof x.lit !== 'string') return x;
      if (!e.values.includes(x.lit)) throw new ExprError(`'${x.lit}' is not a ${e.name}. Use: ${e.values.join(', ')}`);
      return { ...x, type: e };
    };
    if (n.op === 'in') {
      if (b.type.t !== 'list') throw new ExprError('"in" needs a list on the right');
      if (b.items) b.items.forEach(x => literal(x, a));
      else if (!fits(literal(a, { type: b.type.of }).type, T.option(b.type.of))) throw new ExprError(`a list of ${show(b.type.of)} never holds ${show(a.type)}`);
      return { type: T.bool, js: `${b.js}.includes(${a.js})` };
    }
    const x = literal(a, b), y = literal(b, a), p = plain(x.type), q = plain(y.type);
    if (n.op === '==' || n.op === '!=') {
      if (x.type.t === 'null' || y.type.t === 'null') return { type: T.bool, js: `(${(x.type.t === 'null' ? y : x).js} ${n.op} null)` };
      if ((!fits(p, q) && !fits(q, p)) || ['list', 'record'].includes(p.t)) throw new ExprError(`cannot compare ${show(x.type)} with ${show(y.type)}`);
      const side = z => (z.type.t === 'option' ? `(${z.js} ?? null)` : z.js);
      return { type: T.bool, js: `(${side(x)} ${n.op}= ${side(y)})` };
    }
    const numeric = z => z.t === 'int' || z.t === 'float';
    if (['<', '<=', '>', '>='].includes(n.op)) {
      if (!(numeric(x.type) && numeric(y.type)) && !(x.type.t === 'string' && y.type.t === 'string')) throw new ExprError(`cannot order ${show(x.type)} and ${show(y.type)}`);
      return { type: T.bool, js: `(${x.js} ${n.op} ${y.js})` };
    }
    if (n.op === '+' && x.type.t === 'string' && y.type.t === 'string') return { type: T.string, js: `(${x.js} + ${y.js})` };
    if (!numeric(x.type) || !numeric(y.type)) throw new ExprError(`"${n.op}" does not apply to ${show(x.type)} and ${show(y.type)}`);
    const int = x.type.t === 'int' && y.type.t === 'int';
    const format = x.type.format || y.type.format;
    const type = int ? (format ? { t: 'int', format } : T.int) : T.float;
    return { type, js: n.op === '/' && int ? `Math.trunc(${x.js} / ${y.js})` : `(${x.js} ${n.op} ${y.js})` };
  }
  function call(n, go, vars, known) {
    const full = n.k === 'call' ? n.name : n.o.k === 'id' && !Object.hasOwn(vars, n.o.name) ? `${n.o.name}.${n.name}` : null;
    if (full) {
      const fn = Object.hasOwn(scope.fns || {}, full) ? scope.fns[full] : null;
      if (full === 'string') { const [a] = n.args.map(x => go(x)); return { type: T.string, js: `String(${a.js})` }; }
      if (!fn) throw new ExprError(`unknown function "${full}". Available: ${Object.keys(scope.fns || {}).join(', ') || 'none'}`);
      const args = n.args.map(x => go(x));
      if (args.length !== fn.params.length) throw new ExprError(`${full} takes ${fn.params.length} argument(s), got ${args.length}`);
      args.forEach((a, i) => { if (!fits(a.type, fn.params[i])) throw new ExprError(`${full} argument ${i + 1} must be ${show(fn.params[i])}, got ${show(a.type)}`); });
      uses.add(full);
      return { type: fn.result, js: `${fn.js}(${args.map(a => a.js).join(', ')})` };
    }
    const o = go(n.o);
    if (o.type.t === 'option') throw new ExprError(`"${pathOf(n.o) || 'this value'}" may be null; test it first`);
    if (n.name === 'size' && !n.args.length && ['list', 'string'].includes(o.type.t)) return { type: T.int, js: `${o.js}.length` };
    if (o.type.t === 'string' && ['contains', 'startsWith', 'endsWith'].includes(n.name) && n.args.length === 1) {
      const a = go(n.args[0]);
      if (a.type.t !== 'string') throw new ExprError(`${n.name} takes a string`);
      return { type: T.bool, js: `${o.js}.${n.name === 'contains' ? 'includes' : n.name}(${a.js})` };
    }
    if (o.type.t === 'list' && ['filter', 'exists', 'all', 'map', 'sum'].includes(n.name)) {
      if (n.args.length !== 2 || n.args[0].k !== 'id') throw new ExprError(`write ${n.name} as list.${n.name}(x, expression)`);
      const v = n.args[0].name;
      if (Object.hasOwn(vars, v)) throw new ExprError(`"${v}" is already in use; pick another name inside ${n.name}`);
      const body = visit(n.args[1], { ...vars, [v]: { type: o.type.of, js: `$${v}` } }, known);
      if (n.name === 'map') return { type: T.list(body.type), js: `${o.js}.map($${v} => ${body.js})` };
      if (n.name === 'sum') {
        if (!['int', 'float'].includes(body.type.t)) throw new ExprError('sum needs numbers');
        return { type: body.type, js: `${o.js}.reduce((sum, $${v}) => sum + ${body.js}, 0)` };
      }
      if (body.type.t !== 'bool') throw new ExprError(`${n.name} needs a true/false expression`);
      const m = { filter: 'filter', exists: 'some', all: 'every' }[n.name];
      return { type: n.name === 'filter' ? o.type : T.bool, js: `${o.js}.${m}($${v} => ${body.js})` };
    }
    throw new ExprError(`${show(o.type)} has no method "${n.name}"`);
  }

  let out = visit(parse(src), scope.vars, scope.known || new Set());
  if (expected) {
    const e = plain(expected);
    if (e.t === 'enum' && typeof out.lit === 'string') {
      if (!e.values.includes(out.lit)) throw new ExprError(`'${out.lit}' is not a ${e.name}. Use: ${e.values.join(', ')}`);
      out = { ...out, type: e };
    }
    if (!fits(out.type, expected)) throw new ExprError(`expected ${show(expected)}, got ${show(out.type)}`);
  }
  return { type: out.type, js: out.js, uses };
}

/** Names that a test proves present, for whoever renders the two branches. */
const facts = (src, truth) => factsOf(parse(src), truth);

/** Text with {expression} holes. `format(type, js)` turns a hole into a string expression. */
function compileTemplate(src, scope, format) {
  if (typeof src !== 'string') throw new ExprError('expected text');
  const uses = new Set(), parts = [];
  let type = null;
  for (const [, text, hole] of src.matchAll(/([^{}]+)|\{([^{}]*)\}/g)) {
    if (text !== undefined) { parts.push(js(text)); continue; }
    const c = compile(hole, scope);
    c.uses.forEach(u => uses.add(u));
    type = c.type;
    parts.push(format(c.type, c.js));
  }
  if (src.replace(/\{[^{}]*\}/g, '').match(/[{}]/)) throw new ExprError(`unbalanced braces in "${src}"`);
  return { js: parts.length ? parts.join(' + ') : '""', uses, type: parts.length === 1 ? type : null };
}

module.exports = { T, compile, compileTemplate, facts, fits, plain, show, ExprError };
