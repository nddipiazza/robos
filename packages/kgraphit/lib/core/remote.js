'use strict';
// The client half of the forge protocol. Only missing objects travel, and every object is checked against its digest on arrival.
const path = require('node:path');
const { home, readJson, writeJson, UserError } = require('./repo');
const { objectDigest, HASH } = require('./store');
const documents = require('./documents');

class RemoteError extends Error { constructor(m, status) { super(m); this.name = 'RemoteError'; this.status = status; } }
const credentialsFile = () => path.join(home(), 'credentials.json');
const token = origin => process.env.KGRAPHIT_TOKEN || readJson(credentialsFile(), {})[origin]?.token;
const saveToken = (origin, login, value) => writeJson(credentialsFile(), { ...readJson(credentialsFile(), {}), [origin]: { login, token: value } }, 0o600);

function parseUrl(url) {
  const u = URL.canParse(url) ? new URL(url) : null;
  const [owner, name, extra] = u ? u.pathname.split('/').filter(Boolean) : [];
  if (!u || !/^https?:$/.test(u.protocol) || !name || extra) throw new UserError(`A remote looks like http://localhost:3400/ada/petstore, not ${url}`);
  return { origin: u.origin, owner, name };
}
async function request(origin, method, url, body) {
  const auth = token(origin);
  let res;
  try {
    res = await fetch(origin + url, { method, headers: { 'Content-Type': 'application/json', ...(auth ? { Authorization: `Bearer ${auth}` } : {}) }, body: body && JSON.stringify(body) });
  } catch (e) { throw new RemoteError(`Cannot reach ${origin} (${e.cause?.code || e.message})`); }
  const json = await res.json().catch(() => ({ message: `${origin} did not answer like a kgraphit forge` }));
  if (!res.ok) throw new RemoteError(res.status === 401 ? `${json.message}. Sign in with: kgraphit login ${origin}` : json.message, res.status);
  return json;
}

/** Structure check used on both ends, so neither side stores an object it could not use. */
function validateObject(o) {
  const is = (v, t) => typeof v === t, bad = m => { throw new RemoteError(`Malformed object: ${m}`, 422); };
  if (!o || !is(o.type, 'string') || !o.body || !is(o.body, 'object') || Object.keys(o).length !== 2) bad('shape');
  const b = o.body;
  if (o.type === 'clause') { if (!is(b.id, 'string') || b.id.length > 300 || !b.body || !is(b.body, 'object')) bad('clause'); return []; }
  if (o.type === 'snapshot') {
    if (!Array.isArray(b.files)) bad('snapshot');
    const names = new Set();
    return b.files.flatMap(f => {
      if (!Array.isArray(f) || !Array.isArray(f[2]) || !f[2].length) bad('file entry');
      documents.assertContract(f[0]);
      if (names.has(f[0].toLowerCase())) bad(`${f[0]} appears twice`);
      names.add(f[0].toLowerCase());
      if (documents.kindOf(f[0]) !== f[1]) bad(`${f[0]} is not a ${f[1]}`);
      return f[2].map(([id, hash]) => (is(id, 'string') && HASH.test(hash) ? [hash, 'clause'] : bad('clause entry')));
    });
  }
  if (o.type === 'revision') {
    if (!HASH.test(b.snapshot) || !Array.isArray(b.parents) || b.parents.length > 2 || !b.parents.every(p => HASH.test(p)) || !is(b.message, 'string')
      || b.message.length > 20000 || !is(b.author?.name, 'string') || !is(b.author?.email, 'string') || !is(b.at, 'string') || Number.isNaN(Date.parse(b.at)) || !Number.isInteger(b.generation)) bad('revision');
    return [[b.snapshot, 'snapshot'], ...b.parents.map(p => [p, 'revision'])];
  }
  return bad(`unknown type ${o.type}`);
}

/** Digests reachable from `tips` that are not reachable from `known` revisions. */
function reachable(store, tips, known = []) {
  const skip = new Set(known.filter(k => store.has(k)).flatMap(k => [...store.history(k)].map(r => r.hash)));
  const out = new Set();
  for (const tip of tips) for (const r of store.history(tip)) {
    if (skip.has(r.hash) || out.has(r.hash)) continue;
    out.add(r.hash); out.add(r.snapshot);
    for (const [, , clauses] of store.get(r.snapshot, 'snapshot').files) for (const [, d] of clauses) out.add(d);
  }
  return [...out];
}
const chunk = (list, n) => Array.from({ length: Math.ceil(list.length / n) }, (_, i) => list.slice(i * n, i * n + n));

class Remote {
  constructor(repo, name = 'origin') {
    const url = repo.config.remotes?.[name];
    if (!url) throw new UserError(`No remote called ${name}. Add one: kgraphit remote add ${name} <url>`);
    Object.assign(this, parseUrl(url), { repo, remote: name });
    this.base = `/api/v1/repos/${this.owner}/${this.name}`;
  }
  api(method, url, body) { return request(this.origin, method, this.base + url, body); }
  async fetch() {
    const { store } = this.repo, { branches, tags } = await this.api('GET', '/refs');
    const tips = [...Object.values(branches), ...Object.values(tags)];
    const have = [...Object.values(this.repo.refs('heads')), ...Object.values(this.repo.refs(`remotes/${this.remote}`))];
    const { digests } = tips.length ? await this.api('POST', '/objects/reachable', { tips, have }) : { digests: [] };
    const wanted = digests.filter(d => !store.has(d));
    for (const part of chunk(wanted, 500)) {
      const { objects } = await this.api('POST', '/objects/read', { digests: part });
      part.forEach((d, i) => {
        validateObject(objects[i]);
        if (objectDigest(objects[i]) !== d) throw new RemoteError(`The forge sent the wrong bytes for ${d.slice(0, 12)}`);
        store.put(objects[i].type, objects[i].body);
      });
    }
    const updates = [];
    const before = this.repo.refs(`remotes/${this.remote}`);
    for (const [b, h] of Object.entries(branches)) if (before[b] !== h) { this.repo.setRef(`remotes/${this.remote}/${b}`, h); updates.push([b, before[b], h]); }
    for (const b of Object.keys(before)) if (!branches[b]) { this.repo.setRef(`remotes/${this.remote}/${b}`, null); updates.push([b, before[b], null]); }
    for (const [t, h] of Object.entries(tags)) if (!this.repo.ref(`tags/${t}`)) this.repo.setRef(`tags/${t}`, h);
    return { objects: wanted.length, updates, branches };
  }
  /** kind: heads | tags */
  async push(kind, name, { force = false } = {}) {
    const { repo } = this, hash = repo.ref(`${kind}/${name}`);
    if (!hash) throw new UserError(`There is no ${kind === 'tags' ? 'tag' : 'branch'} called ${name}`);
    const refs = await this.api('GET', '/refs');
    const old = (kind === 'tags' ? refs.tags : refs.branches)[name] || null;
    let sent = 0;
    if (old !== hash) {
      const digests = reachable(repo.store, [hash], Object.values(refs.branches));
      const { missing } = await this.api('POST', '/objects/missing', { digests });
      // Leaves first: the forge only accepts an object once everything it points at has arrived.
      const order = { clause: 0, snapshot: 1, revision: 2 };
      const objects = missing.map(d => repo.store.get(d)).sort((a, b) => order[a.type] - order[b.type] || (a.body.generation || 0) - (b.body.generation || 0));
      for (const part of chunk(objects, 300)) await this.api('POST', '/objects', { objects: part });
      sent = objects.length;
    }
    // The proof goes first, so a protected branch can judge the update when it arrives.
    const receipt = repo.receipt(repo.graphOf(hash));
    if (receipt) await this.api('POST', '/receipts', receipt);
    if (old !== hash) await this.api('POST', '/refs', { ref: `${kind}/${name}`, old, new: hash, force });
    if (kind === 'heads') repo.setRef(`remotes/${this.remote}/${name}`, hash);
    return { sent, old, hash, proven: Boolean(receipt) };
  }
}

module.exports = { Remote, RemoteError, parseUrl, request, saveToken, validateObject, reachable };
