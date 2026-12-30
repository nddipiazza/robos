// The UI runtime. A screen is data in, a tree out, and named actions back.
// It never touches the DOM, so the same compiled screens run in a browser (dom.mjs) and inside a spec (spec.mjs).
import { encode, matchPath, bySpecificity } from '../runtime/http.mjs';

export class ContractError extends Error {
  constructor(body) { super(body.message || body.error); this.code = body.error; this.details = body.details || []; }
}
const h = (tag, attrs = {}, kids = [], on = {}) => ({ tag, attrs, on, kids: kids.flat(Infinity).filter(k => k !== null && k !== undefined && k !== false && k !== '') });

/** @param transport ({method, url, body}) -> Promise<{status, json}> */
export function createApp({ config, transport, href = p => p, asset = p => p, onChange = () => {}, onNavigate = () => {} }) {
  const screens = [...config.screens].sort(bySpecificity);
  let screen = null, s = null, path = '', visit = 0;
  let toast = '', problem = '', question = null, forms = {}, busy = 0;

  const operation = async (name, input) => {
    const { status, json } = await transport(encode(config.routes[name], input));
    if (status >= 400) throw new ContractError(json);
    return json;
  };
  const explain = (op, e) => {
    if (!(e instanceof ContractError)) return 'The store could not be reached. Try again.';
    if (e.code === 'invalid') return e.details.map(d => d.message).join('. ');
    return config.copy.errors[op.split('.')[0]]?.[e.code] || e.message;
  };

  async function load() {
    const mine = ++visit, data = {}, next = { ...s, data };
    try {
      for (const d of screen.data) {
        const [op, input] = d.run(next);
        try { data[d.name] = await operation(op, input); } catch (e) { e.shown = explain(op, e); throw e; }
        if (mine !== visit) return; // a newer visit or filter replaced this one
      }
      s = next; s.ready = true; s.failed = null;
    } catch (e) {
      if (mine !== visit) return;
      if (!e.shown) throw e;
      s = { ...s, ready: false, failed: e.shown };
    }
    onChange();
  }
  async function navigate(to, { replace = false } = {}) {
    path = new URL(to, 'http://app').pathname;
    const hit = screens.map(x => [x, matchPath(x.path, path)]).find(([, p]) => p);
    screen = hit?.[0] || null; forms = {}; problem = ''; question = null;
    onNavigate(path, replace);
    if (!screen) { visit++; s = null; return onChange(); }
    s = { params: hit[1], data: {}, ready: false, failed: null };
    s.state = screen.state(s);
    onChange();
    await load();
  }

  // What generated actions may do. Nothing else is reachable from a contract.
  const actions = {
    run: (op, input) => operation(op, input).catch(e => { e.op = op; throw e; }),
    go: to => navigate(to),
    set: patch => { s = { ...s, state: { ...s.state, ...patch } }; },
    say: message => { toast = message; },
    confirm: text => new Promise(resolve => { question = { text, resolve }; onChange(); }),
  };
  async function perform(action, ...args) {
    if (busy) return;
    busy++; problem = ''; toast = '';
    const from = path;
    try {
      const done = action(s, actions, ...args);
      onChange();
      await done;
      if (args.length) forms = {}; // submitted: start the next one clean
      if (path === from && screen) await load();
    } catch (e) {
      if (e.message === 'cancelled') return;
      if (!e.op) throw e;
      if (args.length) throw e; // a form shows its own problems
      problem = explain(e.op, e);
      await load();
    } finally { busy--; onChange(); }
  }
  const answer = yes => { const q = question; question = null; onChange(); q.resolve(yes); };

  // --- components: the closed vocabulary a contract can use ------------------
  const label = (name, v) => config.copy.enums[name]?.[v] ?? v;
  const money = new Intl.NumberFormat('en-US', { style: 'currency', currency: config.currency });
  const date = new Intl.DateTimeFormat('en-US', { dateStyle: 'medium', timeZone: 'UTC' });
  const fmt = { money: v => money.format(v / 100), datetime: v => date.format(new Date(v)), label };
  // Not the disabled attribute: that would drop keyboard focus while an action runs. perform() ignores the extra press.
  const idle = () => ({ 'aria-disabled': busy ? 'true' : null });
  const link = (to, attrs, kids) => h('a', { href: href(to), ...attrs }, kids, { click: () => navigate(to) });
  const id = (...parts) => parts.join('-').replace(/[^\w-]/g, '-');

  const ui = {
    box: (kind, kids) => h('div', { class: kind }, kids),
    card: (to, name, kids) => h('article', { class: 'card' }, to ? [link(to, { class: 'card-link', 'aria-label': name }, []), kids] : kids),
    section: (title, kids) => h('section', { class: 'section' }, [h('h2', {}, [title]), ...kids]),
    heading: (level, text) => h(`h${level}`, {}, [text]),
    text: (tone, text) => h('p', { class: `text ${tone}` }, [text]),
    badge: (name, v) => h('span', { class: `badge ${config.tones[name]?.[v] || 'plain'}` }, [label(name, v)]),
    art: (v, alt) => h('div', { class: `art art-${v}` }, [h('img', { src: asset(`/assets/${v}.svg`), alt, loading: 'lazy' })]),
    facts: items => h('dl', { class: 'facts' }, items.filter(Boolean).map(([k, v]) => h('div', {}, [h('dt', {}, [k]), h('dd', {}, [v])]))),
    stat: (name, v) => h('div', { class: 'stat' }, [h('span', { class: 'stat-value' }, [v]), h('span', { class: 'stat-label' }, [name])]),
    button: (tone, text, action) => h('button', { type: 'button', class: `button ${tone}`, ...idle() }, [text], { click: () => perform(action) }),
    link: (text, to) => link(to, { class: 'link' }, [text]),
    search: (text, name) => h('label', { class: 'field search' }, [h('span', {}, [text]),
      h('input', { type: 'search', name, value: s.state[name], autocomplete: 'off' }, [], { input: v => { actions.set({ [name]: v }); return load(); } })]),
    choice: (text, name, enumName, values, optional) => h('fieldset', { class: 'choice' }, [h('legend', {}, [text]),
      ...(optional ? [null, ...values] : values).map(v => h('button', { type: 'button', 'aria-pressed': String((s.state[name] ?? null) === v) },
        [v === null ? 'All' : label(enumName, v)], { click: () => { actions.set({ [name]: v }); onChange(); return load(); } }))]),
    each: (layout, rows, view, empty) => (rows.length ? h('ul', { class: `each ${layout}` }, rows.map(r => ({ ...h('li', {}, [view(r)]), key: r?.id })))
      : h('div', { class: 'empty' }, empty)),
    form: spec => form(spec),
  };

  function form({ name, fields, values, submit, action }) {
    const f = forms[name] ||= { values: Object.fromEntries(fields.map(x => [x.path, toInput(x, values?.[x.name])])), errors: {}, problem: '' };
    const send = async () => {
      f.errors = {}; f.problem = '';
      const input = {};
      for (const x of fields) {
        const v = fromInput(x, f.values[x.path]);
        if (v === null && !x.optional) f.errors[x.path] = `${x.label} is required`;
        if (Number.isNaN(v)) f.errors[x.path] = `${x.label} must be a number`;
        const keys = x.path.split('.'), last = keys.pop();
        keys.reduce((o, k) => (o[k] ||= {}), input)[last] = v;
      }
      if (Object.keys(f.errors).length) return onChange();
      try { await perform(action, input); } catch (e) {
        if (!(e instanceof ContractError)) { if (!e.op) throw e; f.problem = explain(e.op, e); return onChange(); }
        // The contract names a field; show the message beside the input that filled it.
        for (const d of e.code === 'invalid' ? e.details : []) {
          const x = fields.find(y => y.path === d.field || y.name === d.field);
          if (x) f.errors[x.path] = `${x.label} ${d.message}`; else f.problem = d.message;
        }
        if (e.code !== 'invalid') f.problem = explain(e.op, e);
        onChange();
      }
    };
    return h('form', { class: 'form', novalidate: true }, [
      ...fields.map(x => {
        const at = id(name, x.path), error = f.errors[x.path], common = { id: at, name: x.path, 'aria-invalid': error ? 'true' : null, 'aria-describedby': error ? `${at}-error` : null };
        const on = { input: v => { f.values[x.path] = v; } };
        const input = x.kind === 'enum'
          ? h('select', { ...common, value: f.values[x.path] }, [
            h('option', { value: '', selected: !f.values[x.path] }, [x.optional ? 'None' : 'Choose…']),
            ...x.values.map(v => h('option', { value: v, selected: f.values[x.path] === v }, [label(x.enum, v)]))], on)
          : x.kind === 'text' ? h('textarea', { ...common, rows: 4, maxlength: x.maxLength, value: f.values[x.path] }, [], on)
            : h('input', { ...common, type: { email: 'email', money: 'text', int: 'text' }[x.kind] || 'text', inputmode: { money: 'decimal', int: 'numeric' }[x.kind] || null, maxlength: x.maxLength, value: f.values[x.path], autocomplete: x.kind === 'email' ? 'email' : null }, [], on);
        return h('div', { class: 'field' }, [
          h('label', { for: at }, [x.label, x.optional ? h('span', { class: 'hint' }, [' (optional)']) : null]), input,
          x.hint ? h('span', { class: 'hint' }, [x.hint]) : null,
          error ? h('span', { class: 'error', id: `${at}-error` }, [error]) : null]);
      }),
      f.problem ? h('p', { class: 'problem', role: 'alert' }, [f.problem]) : null,
      h('button', { type: 'submit', class: 'button primary', ...idle() }, [submit]),
    ], { submit: send });
  }
  const toInput = (x, v) => (v === undefined || v === null ? '' : x.kind === 'money' ? (v / 100).toFixed(2) : x.kind === 'list' ? v.join(', ') : String(v));
  function fromInput(x, raw) {
    const v = String(raw ?? '').trim();
    if (x.kind === 'list') return v ? v.split(',').map(t => t.trim()).filter(Boolean) : [];
    if (!v) return null;
    if (x.kind === 'money') return /^\$?\d+(\.\d{1,2})?$/.test(v) ? Math.round(Number(v.replace('$', '')) * 100) : NaN;
    return x.kind === 'int' ? (/^-?\d+$/.test(v) ? Number(v) : NaN) : v;
  }

  const title = () => (s?.ready ? screen.title(s, fmt) : screen ? '' : 'Page not found');
  function tree() {
    const body = !screen ? [ui.text('muted', 'There is nothing at this address.'), ui.link('Back to the start', config.home)]
      : s.failed ? [h('p', { class: 'problem', role: 'alert' }, [s.failed]), ui.link('Back to the start', config.home)]
        : s.ready ? screen.view(s, ui, fmt) : [h('p', { class: 'loading', role: 'status' }, ['Loading…'])];
    const current = to => (path === to ? 'page' : null);
    return [
      h('a', { class: 'skip', href: '#main' }, ['Skip to content']),
      h('header', { class: 'bar' }, [
        link(config.home, { class: 'brand' }, [config.title]),
        h('nav', { 'aria-label': 'Main' }, config.nav.map(n => link(n.to, { 'aria-current': current(n.to) }, [n.label])))]),
      { ...h('main', { id: 'main' }, [title() ? h('h1', { tabindex: '-1' }, [title()]) : null, problem ? h('p', { class: 'problem', role: 'alert' }, [problem]) : null, ...body]), key: path },
      h('div', { class: `toast ${toast ? 'on' : ''}`, role: 'status', 'aria-live': 'polite' }, [toast]),
      question ? h('div', { class: 'veil' }, [h('div', { class: 'dialog', role: 'alertdialog', 'aria-modal': 'true', 'aria-label': question.text }, [
        h('p', {}, [question.text]),
        h('div', { class: 'row' }, [
          h('button', { type: 'button', class: 'button danger', autofocus: true }, ['Yes, go ahead'], { click: () => answer(true) }),
          h('button', { type: 'button', class: 'button quiet' }, ['No, go back'], { click: () => answer(false) })])])]) : null,
    ].filter(Boolean);
  }
  return { navigate, tree, title: () => (title() ? `${title()} · ${config.title}` : config.title), get path() { return path; }, get asking() { return Boolean(question); }, answer };
}
