'use strict';
// Lowers the UI contract. Screens are trees of a closed set of components bound to operations.
// The build refuses a UI that could strand someone: dead links, lists with no empty state, errors with no words,
// images with no description, unreadable colors, buttons that reach operations nobody exposed.
const { T, compile, compileTemplate, facts, plain, show, fits } = require('../graph/cel');
const { shape, identifier, refuse, local } = require('../graph/model');
const js = JSON.stringify;

// --- theme ------------------------------------------------------------------
const COLORS = ['page', 'surface', 'ink', 'muted', 'line', 'accent', 'onAccent', 'good', 'warn', 'bad'];
const READABLE = [['ink', 'page'], ['ink', 'surface'], ['muted', 'page'], ['muted', 'surface'], ['accent', 'surface'], ['accent', 'page'],
  ['onAccent', 'accent'], ['good', 'surface'], ['warn', 'surface'], ['bad', 'surface'], ['bad', 'page']];
const luminance = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255)
  .map(c => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4)).reduce((sum, c, i) => sum + c * [0.2126, 0.7152, 0.0722][i], 0);
const contrast = (a, b) => { const [x, y] = [luminance(a), luminance(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };

function compileTheme(model) {
  const t = shape(model.theme, ['light', 'dark', 'fonts', 'radius', 'tones'], ['label']);
  for (const mode of ['light', 'dark']) {
    shape(t[mode], COLORS, [], `${mode} colors`);
    for (const c of COLORS) if (!/^#[0-9a-f]{6}$/i.test(t[mode][c])) refuse(`${mode}.${c} must be a color like #1a2b3c`);
    for (const [fg, bg] of READABLE) {
      const ratio = contrast(t[mode][fg], t[mode][bg]);
      if (ratio < 4.5) model.issue('error', t['@id'], `${mode}: ${fg} on ${bg} has contrast ${ratio.toFixed(2)}; text needs at least 4.5`);
    }
  }
  shape(t.fonts, ['display', 'body'], [], 'fonts');
  for (const f of Object.values(t.fonts)) if (!/^[A-Za-z0-9 ,'"-]+$/.test(f)) refuse(`"${f}" is not a font list`);
  if (!Number.isInteger(t.radius) || t.radius < 0 || t.radius > 40) refuse('radius must be 0 to 40');
  for (const [name, tones] of Object.entries(t.tones)) {
    const e = model.enums[name] || refuse(`tones: there is no Enum "${name}"`);
    for (const [v, tone] of Object.entries(tones)) {
      if (!e.values.includes(v)) refuse(`tones: "${v}" is not a ${name}`);
      if (!['good', 'warn', 'bad', 'plain'].includes(tone)) refuse(`tones: "${tone}" must be good, warn, bad or plain`);
    }
  }
  const tokens = mode => COLORS.map(c => `  --${c.toLowerCase()}: ${t[mode][c].toLowerCase()};`).join('\n');
  return `/* ${t['@id']} */\n:root {\n  color-scheme: light dark;\n  --display: ${t.fonts.display};\n  --body: ${t.fonts.body};\n  --radius: ${t.radius}px;\n${tokens('light')}\n}\n`
    + `@media (prefers-color-scheme: dark) { :root {\n${tokens('dark')}\n} }\n`;
}

// --- screens ----------------------------------------------------------------
function compileScreen(model, screen, routes) {
  shape(screen, ['path', 'title', 'view'], ['state', 'data']);
  const clause = screen['@id'];
  const params = Object.fromEntries([...screen.path.matchAll(/\{([^}]+)\}/g)].map(m => [identifier(m[1], 'a path parameter'), T.string]));
  const fns = {};
  for (const m of Object.values(model.modules)) for (const s of m.skills) Object.assign(fns, s.fns);
  const skills = new Set(), operations = new Set();
  let forms = 0;

  const compiled = (out) => { out.uses.forEach(u => skills.add(u.split('.')[0])); return out; };
  const expr = (src, env, expected) => compiled(compile(src, env, expected));
  const text = (src, env) => compiled(compileTemplate(src, env, (type, code) => {
    if (type.t === 'option') refuse(`"${src}": this value may be null. Show it inside a When that tests for it`);
    if (type.t === 'enum') return `fmt.label(${js(type.name)}, ${code})`;
    if (type.format === 'money' || type.format === 'datetime') return `fmt.${type.format}(${code})`;
    if (['string', 'int', 'float'].includes(type.t)) return `String(${code})`;
    return refuse(`"${src}": a ${show(type)} cannot be shown as text`);
  })).js;
  const narrowed = (env, src, truth) => ({ ...env, known: new Set([...(env.known || []), ...facts(src, truth)]) });

  const state = {}, stateInit = [];
  for (const v of screen.state || []) {
    shape(v, ['name', 'type'], ['initial'], 'state');
    const e = model.enums[local(v.type)];
    const base = e?.type || { string: T.string, bool: T.bool }[v.type] || refuse(`state "${v.name}" has unknown type "${v.type}"`);
    state[identifier(v.name, 'a state name')] = v.initial === undefined ? T.option(base) : base;
    stateInit.push(`${v.name}: ${v.initial === undefined ? 'null' : expr(v.initial, { vars: {}, fns }, base).js}`);
  }
  const env = { vars: { params: { type: T.record('params', params), js: 's.params' }, state: { type: T.record('state', state), js: 's.state' } }, fns, known: new Set() };

  function operation(name) {
    const op = model.operations[name] || refuse(`there is no operation "${name}"`);
    if (!model.bindings[name]) refuse(`${name} has no HttpBinding, so a screen cannot reach it`);
    const words = model.copy?.errors?.[op.module] || {};
    for (const e of op.signature.errors || []) if (!words[e]) refuse(`${name} can fail with "${e}" but the Copy node has no words for it (errors.${op.module}.${e})`);
    operations.add(name);
    return op;
  }
  function withArgs(op, given = {}, scope, except = []) {
    for (const k of Object.keys(given)) if (!op.signature.params.some(p => p.name === k)) refuse(`${op.key} has no parameter "${k}"`);
    return op.signature.params.flatMap(p => {
      if (given[p.name] !== undefined) return [`${p.name}: ${expr(given[p.name], scope, p.type).js}`];
      return p.type.t === 'option' || except.includes(p.name) ? [] : refuse(`${op.key} needs "${p.name}"`);
    });
  }
  const data = (screen.data || []).map(d => {
    shape(d, ['name', 'query'], ['with'], 'data');
    const op = operation(d.query);
    if (op.writes) refuse(`data "${d.name}" uses ${d.query}, which changes things. Use a Button or Form for that`);
    if (!op.signature.result) refuse(`${d.query} returns nothing`);
    const args = withArgs(op, d.with, env);
    env.vars[identifier(d.name, 'a data name')] = { type: op.signature.result, js: `s.data.${d.name}` };
    return `{ name: ${js(d.name)}, run: s => [${js(d.query)}, { ${args.join(', ')} }] }`;
  });

  /** A link must lead somewhere. */
  function destination(src, scope) {
    const probe = src.replace(/\{[^}]*\}/g, '\0').split('/').filter(Boolean);
    const hit = src.startsWith('/') && routes.some(r => {
      const parts = r.split('/').filter(Boolean);
      return parts.length === probe.length && parts.every((p, i) => (p.startsWith('{') ? true : p === probe[i]));
    });
    if (!hit) refuse(`"${src}" leads to no screen. Screens: ${routes.join(', ')}`);
    // Encode what goes in the holes so a value cannot add path segments.
    return compiled(compileTemplate(src, scope, (type, code) => (type.t === 'string' ? `encodeURIComponent(${code})` : refuse(`"${src}": only text can be part of an address`)))).js;
  }
  /** Actions run in order; a failed operation stops the rest. */
  function actions(list, scope, form) {
    if (!Array.isArray(list) || !list.length) refuse('"do" must list at least one action');
    let inner = scope;
    const lines = list.map(a => {
      const verb = ['run', 'go', 'set', 'say'].find(k => a[k] !== undefined) || refuse('an action is one of: run, go, set, say');
      if (verb === 'go') { shape(a, ['go'], [], 'go'); return `await app.go(${destination(a.go, inner)});`; }
      if (verb === 'say') { shape(a, ['say'], [], 'say'); return `app.say(${text(a.say, inner)});`; }
      if (verb === 'set') {
        shape(a, ['set'], [], 'set');
        return `app.set({ ${Object.entries(a.set).map(([k, v]) => `${k}: ${expr(v, inner, state[k] || refuse(`there is no state "${k}"`)).js}`).join(', ')} });`;
      }
      shape(a, ['run'], ['with', 'as', 'confirm'], 'run');
      const op = operation(a.run);
      const ask = a.confirm ? `if (!await app.confirm(${text(a.confirm, inner)})) throw new Error('cancelled');\n` : '';
      const call = `await app.run(${js(a.run)}, { ${withArgs(op, a.with, inner).join(', ')} });`;
      if (!a.as) return ask + call;
      if (!op.signature.result) refuse(`${a.run} returns nothing`);
      inner = { ...inner, vars: { ...inner.vars, [identifier(a.as, 'a result name')]: { type: op.signature.result, js: a.as } } };
      return `${ask}const ${a.as} = ${call}`;
    });
    return `async (s, app${form ? ', input' : ''}) => {\n${lines.join('\n')}\n}`;
  }
  const items = (list, scope) => (Array.isArray(list) ? `[${list.map(n => component(n, scope)).join(',\n')}]` : refuse('"view" must be a list of components'));

  const bound = (n, test, what) => (state[n.bind] && test(state[n.bind]) ? js(n.bind) : refuse(`${n.is} must bind ${what}`));
  const COMPONENTS = {
    Stack: { need: ['view'], make: (n, e) => `ui.box('stack', ${items(n.view, e)})` },
    Row: { need: ['view'], make: (n, e) => `ui.box('row', ${items(n.view, e)})` },
    Split: { need: ['view'], make: (n, e) => `ui.box('split', ${items(n.view, e)})` },
    Panel: { need: ['view'], make: (n, e) => `ui.box('panel', ${items(n.view, e)})` },
    Card: { need: ['view'], may: ['to', 'label'], make: (n, e) => (n.to && !n.label ? refuse('a Card that links needs a "label" for screen readers')
      : `ui.card(${n.to ? destination(n.to, e) : 'null'}, ${n.label ? text(n.label, e) : 'null'}, ${items(n.view, e)})`) },
    Section: { need: ['title', 'view'], make: (n, e) => `ui.section(${text(n.title, e)}, ${items(n.view, e)})` },
    Heading: { need: ['text'], may: ['level'], make: (n, e) => ([2, 3].includes(n.level ?? 2) ? `ui.heading(${n.level ?? 2}, ${text(n.text, e)})` : refuse('Heading level is 2 or 3; the screen title is level 1')) },
    Text: { need: ['text'], may: ['tone'], make: (n, e) => (['normal', 'muted', 'strong', 'lead'].includes(n.tone ?? 'normal') ? `ui.text(${js(n.tone ?? 'normal')}, ${text(n.text, e)})` : refuse('tone is normal, muted, strong or lead')) },
    Badge: { need: ['value'], make: (n, e) => { const v = expr(n.value, e); return v.type.t === 'enum' ? `ui.badge(${js(v.type.name)}, ${v.js})` : refuse('a Badge shows an enum value'); } },
    Art: { need: ['value', 'alt'], make: (n, e) => {
      const v = expr(n.value, e);
      if (v.type.t !== 'enum') refuse('Art picks a picture by enum value');
      const missing = v.type.values.filter(x => !model.assets.has(`ui/assets/${x}.svg`));
      if (missing.length) refuse(`there is no picture for ${missing.map(m => `ui/assets/${m}.svg`).join(', ')}`);
      return `ui.art(${v.js}, ${text(n.alt, e)})`;
    } },
    Facts: { need: ['items'], make: (n, e) => `ui.facts([${n.items.map(f => {
      shape(f, ['label', 'text'], ['when'], 'fact');
      const inner = f.when ? narrowed(e, f.when, true) : e;
      const pair = `[${text(f.label, inner)}, ${text(f.text, inner)}]`;
      return f.when ? `${expr(f.when, e, T.bool).js} ? ${pair} : null` : pair;
    }).join(', ')}])` },
    Stat: { need: ['label', 'text'], make: (n, e) => `ui.stat(${text(n.label, e)}, ${text(n.text, e)})` },
    Button: { need: ['label', 'do'], may: ['tone'], make: (n, e) => (['primary', 'quiet', 'danger'].includes(n.tone ?? 'primary')
      ? `ui.button(${js(n.tone ?? 'primary')}, ${text(n.label, e)}, ${actions(n.do, e)})` : refuse('tone is primary, quiet or danger')) },
    Link: { need: ['label', 'to'], make: (n, e) => `ui.link(${text(n.label, e)}, ${destination(n.to, e)})` },
    Search: { need: ['label', 'bind'], make: n => `ui.search(${js(n.label)}, ${bound(n, t => t.t === 'string', 'a string state')})` },
    Choice: { need: ['label', 'bind'], make: n => {
      const name = bound(n, t => plain(t).t === 'enum', 'an enum state'), t = state[n.bind];
      return `ui.choice(${js(n.label)}, ${name}, ${js(plain(t).name)}, ${js(plain(t).values)}, ${t.t === 'option'})`;
    } },
    Each: { need: ['each', 'as', 'view', 'empty'], may: ['layout'], make: (n, e) => {
      const rows = expr(n.each, e);
      if (rows.type.t !== 'list') refuse(`Each needs a list, got ${show(rows.type)}`);
      if (!['grid', 'rows', 'inline'].includes(n.layout ?? 'grid')) refuse('layout is grid, rows or inline');
      if (!n.empty.length) refuse('"empty" must say something when there is nothing to list');
      identifier(n.as, 'an item name');
      const inner = { ...e, vars: { ...e.vars, [n.as]: { type: rows.type.of, js: n.as } } };
      return `ui.each(${js(n.layout ?? 'grid')}, ${rows.js}, ${n.as} => ${items(n.view, inner)}, ${items(n.empty, e)})`;
    } },
    When: { need: ['when', 'view'], may: ['else'], make: (n, e) => `${expr(n.when, e, T.bool).js} ? ${items(n.view, narrowed(e, n.when, true))} : ${n.else ? items(n.else, narrowed(e, n.when, false)) : 'null'}` },
    Form: { need: ['run', 'submit', 'do'], may: ['with', 'values', 'labels', 'as'], make: (n, e) => form(n, e) },
  };
  function component(n, scope) {
    const c = Object.hasOwn(COMPONENTS, n.is) ? COMPONENTS[n.is] : refuse(`unknown component "${n.is}". Use: ${Object.keys(COMPONENTS).join(', ')}`);
    shape(n, c.need, c.may, n.is);
    return c.make(n, scope);
  }
  /** Inputs, labels, limits and messages all come from the operation and the entity it fills. */
  function form(n, e) {
    const op = operation(n.run), given = n.with || {};
    if (!op.writes) refuse(`${n.run} changes nothing; use Search or Choice to filter`);
    const values = n.values ? expr(n.values, e) : null;
    const fields = op.signature.params.filter(p => given[p.name] === undefined).flatMap(p => {
      const t = plain(p.type);
      return t.t === 'record' ? Object.entries(t.fields).map(([k, x]) => [`${p.name}.${k}`, k, x]) : [[p.name, p.name, p.type]];
    }).map(([path, name, type]) => {
      const b = op.binds[path], f = b && model.entities[b.entity].fields[b.field], t = b ? plain(model.entities[b.entity].types[b.field]) : plain(type);
      const label = n.labels?.[name] || f?.label || refuse(`the input "${path}" has no label. Give the field a label in domain/ or add it to "labels"`);
      const kind = t.t === 'enum' ? 'enum' : t.t === 'list' ? 'list' : t.t === 'int' ? (t.format === 'money' ? 'money' : 'int')
        : t.t === 'string' ? (['email', 'text'].includes(t.format) ? t.format : 'string') : refuse(`forms cannot edit ${path} (${show(type)}) yet`);
      if (values && !fits(values.type.fields?.[name] || refuse(`"values" has no field "${name}"`), T.option(plain(type)))) refuse(`"values.${name}" does not match the form`);
      return { path, name, label, kind, optional: type.t === 'option' || undefined, hint: f?.hint, maxLength: f?.maxLength, enum: t.name, values: t.values };
    });
    if (!fields.length) refuse(`${n.run} needs no input; use a Button`);
    for (const k of Object.keys(n.labels || {})) if (!fields.some(f => f.name === k)) refuse(`labels: the form has no input "${k}"`);
    const fixed = withArgs(op, given, e, op.signature.params.map(p => p.name));
    const after = n.as ? { ...e, vars: { ...e.vars, [identifier(n.as, 'a result name')]: { type: op.signature.result || refuse(`${n.run} returns nothing`), js: n.as } } } : e;
    const then = actions(n.do, after, true).replace(/^async \(s, app, input\) => \{\n/, '');
    return `ui.form({ name: ${js(`form${++forms}`)}, submit: ${js(n.submit)}, values: ${values?.js ?? 'null'},\nfields: ${js(fields)},\n`
      + `action: async (s, app, input) => {\n${n.as ? `const ${n.as} = ` : ''}await app.run(${js(n.run)}, { ...input, ${fixed.join(', ')} });\n${then} })`;
  }

  const view = items(screen.view, env);
  const title = text(screen.title, env);
  return {
    operations, skills,
    code: `  { // ${clause}\n    path: ${js(screen.path)},\n    title: (s, fmt) => ${title},\n    state: s => ({ ${stateInit.join(', ')} }),\n    data: [${data.join(', ')}],\n    view: (s, ui, fmt) => ${view},\n  },`,
  };
}

function compileUi(model) {
  if (!model.web) return null;
  const { web } = model;
  return model.guard(web['@id'], () => {
    shape(web, ['title', 'home', 'nav'], ['tagline', 'language']);
    if (!model.theme) refuse('the web app needs a Theme node');
    if (!model.copy) refuse('the web app needs a Copy node for the words people read');
    if (!model.app?.web) refuse('the App node does not include this web app; add "web"');
    if (web.language && !/^[a-z]{2}(-[A-Z]{2})?$/.test(web.language)) refuse('language must look like en or en-US');
    const css = model.guard(model.theme['@id'], () => compileTheme(model));
    model.guard(model.copy['@id'], () => {
      shape(model.copy, ['enums', 'errors']);
      for (const e of Object.values(model.enums)) for (const v of e.values) {
        if (!model.copy.enums[e.name]?.[v]) refuse(`${e.name} value "${v}" has no words (enums.${e.name}.${v})`);
      }
    });
    const routes = [];
    for (const s of model.screens) model.guard(s['@id'], () => {
      if (!/^\/([a-z0-9-]+|\{[a-z][A-Za-z0-9]*\})?(\/([a-z0-9-]+|\{[a-z][A-Za-z0-9]*\}))*$/.test(s.path || '') || /^\/(api|assets|runtime)(\/|$)/.test(s.path)) refuse('path must look like /pets/{id} and stay out of /api, /assets and /runtime');
      if (routes.some(r => r.replace(/\{[^}]+\}/g, '{}') === s.path.replace(/\{[^}]+\}/g, '{}'))) refuse(`another screen already uses ${s.path}`);
      routes.push(s.path);
    });
    for (const to of [web.home, ...web.nav.map(n => shape(n, ['label', 'to'], [], 'nav').to)]) if (!routes.includes(to)) refuse(`"${to}" leads to no screen. Screens: ${routes.join(', ')}`);
    const screens = model.screens.map(s => model.guard(s['@id'], () => compileScreen(model, s, routes))).filter(Boolean);
    return { css, screens, operations: new Set(screens.flatMap(s => [...s.operations])), skills: new Set(screens.flatMap(s => [...s.skills])) };
  });
}

module.exports = { compileUi, contrast };
