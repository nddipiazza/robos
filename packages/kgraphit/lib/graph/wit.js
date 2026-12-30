'use strict';
// The part of WIT (WebAssembly Interface Types) a contract uses: one interface with use, record, enum, type and func.
// WIT names are kebab-case. JSON and expressions use the camelCase form of the same name.
const { T } = require('./cel');

const camel = s => s.replace(/-([a-z0-9])/g, (_, c) => c.toUpperCase());
const pascal = s => camel(s).replace(/^./, c => c.toUpperCase());
const kebab = s => s.replace(/([a-z0-9])([A-Z])/g, '$1-$2').toLowerCase();
class WitError extends Error { constructor(m) { super(m); this.name = 'WitError'; } }

const PRIMITIVES = { string: T.string, bool: T.bool, f64: T.float, u32: { t: 'int', min: 0 }, s32: T.int, u64: { t: 'int', min: 0 }, s64: T.int };

function splitTop(text) {
  const out = []; let depth = 0, cur = '';
  for (const c of text) {
    if ('<({'.includes(c)) depth++;
    if (c === ')' || c === '}' || (c === '>' && !cur.endsWith('-'))) depth--;
    if (c === ',' && depth === 0) { out.push(cur); cur = ''; } else cur += c;
  }
  if (cur.trim()) out.push(cur);
  return out.map(s => s.trim()).filter(Boolean);
}

/**
 * @param doc parsed .wit document  @param domain {kebabName: type} the types behind `use domain.{...}`
 * @returns {{name, id, doc, types:{}, ops:{[camel]:{id, name, doc, params:[{name,type}], result, errors:string[]|null}}}}
 */
function readInterface(doc, domain) {
  const [head, ...items] = doc.clauses;
  const name = head.id.slice(4);
  const types = {}, ops = {}, uses = [];
  const at = (id, fn) => { try { return fn(); } catch (e) { e.clause = e.clause || id; throw e; } };
  const comment = text => text.split('\n').map(l => l.match(/^\s*\/\/\/ ?(.*)/)?.[1]).filter(l => l !== undefined).join(' ').trim();
  const bare = text => text.replace(/\/\/.*$/gm, '').replace(/\s+/g, ' ').trim();
  function type(src) {
    const m = src.match(/^([a-z][a-z0-9-]*)(?:<(.+)>)?$/);
    if (!m) throw new WitError(`cannot read the type "${src}"`);
    const [, base, inner] = m;
    if (base === 'option' && inner) return T.option(type(inner));
    if (base === 'list' && inner) return T.list(type(inner));
    if (inner) throw new WitError(`${base}<> is not supported here. Use option, list or, as a function result, result<ok, error>`);
    if (PRIMITIVES[base]) return PRIMITIVES[base];
    if (Object.hasOwn(types, base)) return types[base];
    throw new WitError(`unknown type "${base}". Import it with: use domain.{${base}};`);
  }
  for (const { id, body } of items) at(id, () => {
    const text = bare(body.text), about = comment(body.text);
    let m;
    if ((m = text.match(/^use domain\.\{(.+)\};$/))) {
      for (const n of splitTop(m[1])) {
        if (!Object.hasOwn(domain, n)) throw new WitError(`the domain has no "${n}". It has: ${Object.keys(domain).join(', ')}`);
        types[n] = domain[n]; uses.push(n);
      }
    } else if ((m = text.match(/^record ([a-z0-9-]+) \{(.*)\}$/))) {
      const fields = {};
      for (const f of splitTop(m[2])) {
        const [, k, v] = f.match(/^([a-z][a-z0-9-]*)\s*:\s*(.+)$/) || [];
        if (!k) throw new WitError(`cannot read the field "${f}"`);
        fields[camel(k)] = type(v);
      }
      types[m[1]] = T.record(pascal(m[1]), fields);
    } else if ((m = text.match(/^enum ([a-z0-9-]+) \{(.*)\}$/))) {
      types[m[1]] = T.enum(pascal(m[1]), splitTop(m[2]));
    } else if ((m = text.match(/^type ([a-z0-9-]+) = (.+);$/))) {
      types[m[1]] = type(m[2].trim());
    } else if ((m = text.match(/^([a-z][a-z0-9-]*)\s*:\s*func\((.*)\)(?:\s*->\s*(.+))?;$/))) {
      const params = splitTop(m[2]).map(p => {
        const [, k, v] = p.match(/^([a-z][a-z0-9-]*)\s*:\s*(.+)$/) || [];
        if (!k) throw new WitError(`cannot read the parameter "${p}"`);
        return { name: camel(k), type: type(v) };
      });
      const r = (m[3] || '').trim(), inner = r.match(/^result<(.+)>$/);
      let result = null, errors = null;
      if (inner) {
        const [ok, err] = splitTop(inner[1]);
        const e = err && type(err);
        if (!e || e.t !== 'enum') throw new WitError('the error side of result<ok, error> must be an enum');
        result = ok === '_' ? null : type(ok); errors = e.values;
      } else if (r) result = type(r);
      ops[camel(m[1])] = { id, name: camel(m[1]), doc: about, params, result, errors };
    } else throw new WitError(`cannot read "${text.slice(0, 80)}"`);
  });
  const pkg = bare(head.body.text).match(/^package ([a-z0-9-]+:[a-z0-9-]+@\d+\.\d+\.\d+);/)?.[1];
  if (!pkg) throw Object.assign(new WitError('expected "package <name>:<part>@<version>;" first'), { clause: head.id });
  return { name: camel(name), id: head.id, package: pkg, doc: comment(head.body.text), types, ops, uses };
}

/** Can everyone who used `before` keep using `after` unchanged? True when only optional inputs or fields were added. */
function widens(before, after) {
  const read = text => {
    const t = text.replace(/\/\/.*$/gm, '').replace(/\s+/g, ' ').trim();
    const m = t.match(/^([a-z0-9-]+ ?: ?func)\((.*)\)([^()]*);$/) || t.match(/^(record [a-z0-9-]+) \{(.*)\}()$/);
    return m && { shape: m[1] + m[3], parts: splitTop(m[2]).map(p => p.replace(/\s+/g, '')) };
  };
  const a = read(before), b = read(after);
  return Boolean(a && b && a.shape === b.shape && a.parts.every(p => b.parts.includes(p))
    && b.parts.every(p => a.parts.includes(p) || /^[a-z0-9-]+:option</.test(p)));
}

module.exports = { readInterface, widens, camel, pascal, kebab, WitError };
