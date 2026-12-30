// Runs one feature in a sandbox: node --permission spec.mjs. Prints one JSON report on stdout.
import { openStore } from './runtime/store.mjs';
import { createHandler } from './runtime/http.mjs';
import { Trap } from './runtime/kernel.mjs';
import { compose, routes, errors, seeds, ops } from './app/compose.mjs';
import { feature, screens } from './feature.mjs';

const web = screens ? { ...await import('./web/runtime.mjs'), ...await import('./web/app.mjs') } : null;
const fail = message => { throw Object.assign(new Error(message), { expected: true }); };
const show = v => (v === undefined || v === null ? 'empty' : typeof v === 'object' ? JSON.stringify(v) : String(v));
const at = (value, path) => path.split('.').reduce((v, k) => v?.[k], value);

/** Table text -> the type the interface asks for. */
function typed(type, raw) {
  const t = type.t === 'option' ? type.of : type;
  if (type.t === 'option' && raw === '') return null;
  if (t.t === 'int' || t.t === 'float') return Number(raw);
  if (t.t === 'bool') return raw === 'true';
  if (t.t === 'list') return raw === '' ? [] : raw.split(',').map(x => typed(t.of, x.trim()));
  return raw;
}
function inputFrom(op, table) {
  const input = {};
  for (const [path, raw] of table) {
    const keys = path.split('.');
    let type = op.input, target = input;
    keys.forEach((k, i) => {
      type = (type.t === 'option' ? type.of : type).fields?.[k] ?? fail(`"${path}" is not an input`);
      if (i === keys.length - 1) target[k] = typed(type, raw); else target = target[k] ||= {};
    });
  }
  return input;
}

const text = n => (typeof n === 'string' ? n : n.kids.map(text).join(n.tag === 'span' || n.tag === 'a' ? '' : ' '));
const name = n => (n.attrs['aria-label'] || text(n)).replace(/\s+/g, ' ').trim();
const all = (nodes, test, out = []) => { for (const n of nodes) if (typeof n === 'object') { if (test(n)) out.push(n); all(n.kids, test, out); } return out; };

async function runScenario(steps) {
  let tick = Date.parse('2026-01-01T09:00:00Z'), ids = 0;
  const app = compose({ store: openStore(), clock: () => new Date(tick += 60_000).toISOString(), id: () => `new-${++ids}` });
  app.seed(seeds);
  const handle = createHandler({ call: app.call, routes, errors });
  const page = web && web.createApp({ config: web.config, transport: handle });
  const memory = {};
  let outcome = null, working = null;
  const fill = t => t.replace(/\{(\w+)\}/g, (_, k) => (k in memory ? memory[k] : fail(`nothing was remembered as "${k}"`)));
  const settled = () => (outcome?.error ? fail(`it failed with "${outcome.error.code}" ${show(outcome.error.details) === 'empty' ? '' : show(outcome.error.details)} at ${outcome.error.clause}`) : outcome.value);
  const only = (nodes, what) => (nodes.length === 1 ? nodes[0] : fail(nodes.length ? `${nodes.length} elements match ${what}` : `there is no ${what} on ${page.path}. The page says: ${seen().slice(0, 300)}`));
  const seen = () => page.tree().map(text).join(' ').replace(/\s+/g, ' ');
  const scope = () => { const t = page.tree(); return page.asking ? all(t, n => n.attrs.role === 'alertdialog') : t; };
  const field = label => {
    const l = only(all(scope(), n => n.tag === 'label' && text(n).replace('(optional)', '').trim() === label), `field "${label}"`);
    return l.attrs.for ? all(scope(), n => n.attrs.id === l.attrs.for)[0] : all(l.kids, n => n.tag === 'input')[0];
  };
  // A press may pause on a question, so wait for either the action or the question.
  const act = async run => {
    let done = false;
    working = run().finally(() => { done = true; });
    const asked = async () => { while (!page.asking && !done) await new Promise(r => setImmediate(r)); };
    await Promise.race([working, asked()]);
  };

  const DO = {
    call(s) {
      if (outcome?.error && !outcome.checked) settled(); // an earlier refusal nobody expected
      try { outcome = { value: app.call(s.operation, inputFrom(ops[s.operation], (s.table || []).map(([k, v]) => [k, fill(v)]))) }; } catch (e) {
        if (!(e instanceof Trap)) throw e;
        outcome = { error: e };
      }
    },
    ok: () => { settled(); },
    fails: s => { if (outcome.error?.code !== s.error) fail(outcome.error ? `it failed with "${outcome.error.code}" instead (${show(outcome.error.details)})` : 'it succeeded'); outcome.checked = true; },
    value: s => { const v = at(settled(), s.path), want = fill(s.value); if (show(v) !== want) fail(`"${s.path}" is ${show(v)}, not ${want}`); },
    empty: s => { const v = at(settled(), s.path); if (v !== null && v !== undefined && v.length !== 0) fail(`"${s.path}" is ${show(v)}`); },
    count: s => { const v = settled(); if (v?.length !== Number(s.count)) fail(`the result has ${v?.length ?? 'no'} items`); },
    has: s => { const want = fill(s.value); if (!settled().some(x => show(at(x, s.path)) === want)) fail(`the values are: ${settled().map(x => show(at(x, s.path))).join(', ') || 'none'}`); },
    lacks: s => { if (settled().some(x => show(at(x, s.path)) === fill(s.value))) fail('the result includes one'); },
    keep: s => { memory[s.name] = show(at(settled(), s.path)); },
    open: s => page.navigate(fill(s.path)),
    press: async s => {
      const label = fill(s.label);
      const n = only(all(scope(), x => ['button', 'a'].includes(x.tag) && name(x) === label), `button or link "${label}"`);
      if (n.attrs['aria-disabled']) fail(`"${label}" is disabled`);
      if (n.attrs.type === 'submit') return act(() => submit(n));
      return act(() => Promise.resolve(n.on.click()));
    },
    confirm: async () => { if (!page.asking) fail('nothing is asking for confirmation'); const w = working; page.answer(true); await w; },
    fill: s => field(s.label).on.input(fill(s.value)),
    choose: async s => {
      const group = all(scope(), n => n.tag === 'fieldset' && text(n.kids[0]) === s.label)[0];
      if (group) return only(all(group.kids, n => n.tag === 'button' && name(n) === s.value), `choice "${s.value}"`).on.click();
      const select = field(s.label);
      return select.on.input(only(all(select.kids, n => n.tag === 'option' && name(n) === s.value), `option "${s.value}" in "${s.label}"`).attrs.value);
    },
    see: s => { if (!seen().includes(fill(s.text))) fail(`the page says: ${seen().slice(0, 400)}`); },
    unseen: s => { if (seen().includes(fill(s.text))) fail('it is on the page'); },
    at: s => { if (page.path !== fill(s.path)) fail(`the page is ${page.path}`); },
  };
  // tree() builds fresh nodes each time, so match the submit button to its form by structure.
  const submit = button => only(all(page.tree(), x => x.tag === 'form' && all(x.kids, y => y.attrs.type === 'submit' && name(y) === name(button)).length > 0), 'form').on.submit();

  for (const step of steps) {
    try { await DO[step.do](step); } catch (e) {
      return { ok: false, step: step.text, message: e.expected ? e.message : e.stack };
    }
  }
  // A refused call that no step looked at is a mistake in the spec, not a pass.
  if (outcome?.error && !outcome.checked) return { ok: false, step: steps.at(-1).text, message: `the last call failed with "${outcome.error.code}" and no step checked it` };
  return { ok: true };
}

const scenarios = [];
for (const s of feature.scenarios) scenarios.push({ id: s.id, title: s.title, ...await runScenario([...feature.background, ...s.steps]) });
console.log(JSON.stringify({ scenarios }));
if (!scenarios.every(s => s.ok)) process.exitCode = 1; // a worker remembers only what succeeded
