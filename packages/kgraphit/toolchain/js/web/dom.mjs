// Puts a UI tree on the page and keeps it in step: same shape stays the same element, so focus and typing survive updates.
const OWN = Symbol('node');

function create(v) {
  if (typeof v !== 'object') return document.createTextNode(v);
  const el = document.createElement(v.tag);
  el[OWN] = { attrs: {}, on: {}, kids: [] };
  update(el, v);
  return el;
}
function update(el, v) {
  const was = el[OWN];
  el[OWN] = { attrs: v.attrs, on: v.on, kids: was.kids };
  for (const type of Object.keys(v.on)) if (!was.on[type]) el.addEventListener(type, listen);
  children(el, v.kids);
  for (const k of new Set([...Object.keys(was.attrs), ...Object.keys(v.attrs)])) {
    const x = v.attrs[k];
    if (k === 'value' || k === 'selected') { if (x !== undefined && el[k] !== x) el[k] = x; continue; }
    if (was.attrs[k] === x) continue;
    if (x === null || x === undefined || x === false) el.removeAttribute(k); else el.setAttribute(k, x === true ? '' : x);
  }
}
function listen(event) {
  const handler = event.currentTarget[OWN].on[event.type];
  if (!handler) return;
  if (event.type === 'click' && event.currentTarget.tagName === 'A') {
    if (event.button || event.metaKey || event.ctrlKey || event.shiftKey) return; // let the browser open a new tab
    event.preventDefault();
  }
  if (event.type === 'submit') event.preventDefault();
  handler(event.type === 'input' ? event.currentTarget.value : undefined);
}
function children(parent, kids) {
  const old = parent[OWN].kids, keyed = new Map(old.filter(o => o.v.key !== undefined).map(o => [o.v.key, o]));
  const same = (o, v) => o && typeof o.v === typeof v && o.v.tag === v.tag && o.v.key === v.key;
  const next = kids.map((v, i) => {
    const o = v.key !== undefined ? keyed.get(v.key) : old[i];
    if (!same(o, v)) return { v, el: create(v) };
    if (typeof v !== 'object') { if (o.v !== v) o.el.data = v; } else update(o.el, v);
    return { v, el: o.el };
  });
  const keep = new Set(next.map(n => n.el));
  for (const o of old) if (!keep.has(o.el)) o.el.remove();
  next.forEach((n, i) => { if (parent.childNodes[i] !== n.el) parent.insertBefore(n.el, parent.childNodes[i] || null); });
  parent[OWN].kids = next;
}

export function mount(root, app) {
  root[OWN] = { attrs: {}, on: {}, kids: [] };
  let asking = false, returnTo = null;
  return () => {
    const active = document.activeElement;
    if (app.asking && !asking) returnTo = active;
    children(root, app.tree());
    document.title = app.title();
    if (app.asking && !asking) root.querySelector('[autofocus]')?.focus();
    if (!app.asking && asking && returnTo?.isConnected) returnTo.focus();
    // The control that was just used may be gone ("Cancel order" on a cancelled order). Do not leave the keyboard nowhere.
    if (!active.isConnected && document.activeElement === document.body) root.querySelector('main h1')?.focus();
    asking = app.asking;
  };
}
