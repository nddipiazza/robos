'use strict';
// Forge storage: plain files, one folder per repository. Handlers are synchronous between read and write,
// and one process owns the folder, so a reference update is atomic.
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { promisify } = require('node:util');
const { ObjectStore, graphDigest, HASH } = require('../core/store');
const { readJson, writeJson, REF_NAME } = require('../core/repo');
const { validateObject } = require('../core/remote');
const { digest, sha256 } = require('../core/canon');
const documents = require('../core/documents');
const review = require('../core/review');
const { verify, fingerprint } = require('../core/keys');

const scrypt = promisify(crypto.scrypt);
const NAME = /^(?!(?:api|login|logout|new|user|assets|explore)$)[a-z0-9](?:[a-z0-9-]{0,38}[a-z0-9])?$/;
class Refusal extends Error { constructor(status, message) { super(message); this.name = 'Refusal'; this.status = status; } }
const refuse = (status, message) => { throw new Refusal(status, message); };

class Forge {
  constructor(dir) { this.dir = path.resolve(dir); fs.mkdirSync(path.join(this.dir, 'repos'), { recursive: true }); this.failures = new Map(); }

  // --- people ----------------------------------------------------------------
  get users() { return readJson(path.join(this.dir, 'users.json'), {}); }
  saveUsers(users) { writeJson(path.join(this.dir, 'users.json'), users, 0o600); }
  user(login) { const u = this.users; return Object.hasOwn(u, login) ? { login, ...u[login] } : null; }
  async addUser(login, password, { name = login, admin = false } = {}) {
    if (!NAME.test(login)) refuse(422, 'A user name is 1 to 40 lowercase letters, digits and dashes');
    if (typeof password !== 'string' || password.length < 8) refuse(422, 'A password needs at least 8 characters');
    const salt = crypto.randomBytes(16).toString('hex'), hash = (await scrypt(password, salt, 64)).toString('hex');
    const users = this.users;
    if (Object.hasOwn(users, login)) refuse(409, `${login} is taken`);
    users[login] = { name, admin, salt, hash, keys: [], tokens: [], since: new Date().toISOString() };
    this.saveUsers(users);
  }
  async signIn(login, password) {
    const now = Date.now(), recent = (this.failures.get(login) || []).filter(t => now - t < 15 * 60_000);
    if (recent.length >= 10) refuse(429, 'Too many failed attempts. Try again in 15 minutes');
    const user = this.user(String(login)), salt = user?.salt || 'nobody';
    const given = await scrypt(String(password), salt, 64), known = Buffer.from(user?.hash || '0'.repeat(128), 'hex');
    if (!crypto.timingSafeEqual(given, known) || !user) {
      if (this.failures.size > 10_000) this.failures.clear();
      this.failures.set(login, [...recent, now]);
      refuse(401, 'Wrong user name or password');
    }
    this.failures.delete(login);
    return user;
  }
  addToken(login, name, key) {
    const token = `kgf_${crypto.randomBytes(24).toString('base64url')}`, users = this.users, u = users[login];
    u.tokens.push({ hash: sha256(token), name: String(name || 'token').slice(0, 80), at: new Date().toISOString() });
    if (key && !u.keys.some(k => k.key === key)) {
      if (Object.values(users).some(x => x.keys.some(k => k.key === key))) refuse(409, 'That signing key belongs to someone else');
      let valid = false;
      try { valid = crypto.createPublicKey({ key: Buffer.from(key, 'base64'), type: 'spki', format: 'der' }).asymmetricKeyType === 'ed25519'; } catch { /* reported below */ }
      if (!valid) refuse(422, 'That is not an ed25519 public key');
      u.keys.push({ key, name: String(name || 'key').slice(0, 80), at: new Date().toISOString() });
    }
    this.saveUsers(users);
    return token;
  }
  byToken(token) {
    const hash = sha256(token), hit = Object.entries(this.users).find(([, u]) => u.tokens.some(t => t.hash === hash));
    return hit ? { login: hit[0], ...hit[1] } : null;
  }
  removeCredential(login, kind, id) {
    const users = this.users, field = kind === 'key' ? 'keys' : 'tokens', idOf = x => (kind === 'key' ? fingerprint(x.key) : x.hash.slice(0, 16));
    users[login][field] = users[login][field].filter(x => idOf(x) !== id);
    this.saveUsers(users);
  }

  // --- repositories ----------------------------------------------------------
  repoDir(owner, name) { return path.join(this.dir, 'repos', owner, name); }
  create(owner, { name, description = '', isPrivate = false }) {
    if (!NAME.test(name || '')) refuse(422, 'A repository name is 1 to 40 lowercase letters, digits and dashes');
    const dir = this.repoDir(owner, name);
    if (fs.existsSync(dir)) refuse(409, `${owner}/${name} already exists`);
    writeJson(path.join(dir, 'meta.json'), { description: String(description).slice(0, 300), private: Boolean(isPrivate), since: new Date().toISOString(),
      collaborators: [], protected: { main: { receipt: true, proposal: false } } });
    return this.repo(owner, name);
  }
  repo(owner, name) {
    if (!NAME.test(owner || '') || !NAME.test(name || '')) return null;
    return fs.existsSync(path.join(this.repoDir(owner, name), 'meta.json')) ? new ForgeRepo(this, owner, name) : null;
  }
  /** Repositories `viewer` may see. */
  list(viewer, owner) {
    const root = path.join(this.dir, 'repos');
    return (owner ? [owner] : fs.readdirSync(root)).flatMap(o => (NAME.test(o) && fs.existsSync(path.join(root, o)) ? fs.readdirSync(path.join(root, o)).map(n => this.repo(o, n)) : []))
      .filter(r => r?.canRead(viewer));
  }
}

class ForgeRepo {
  constructor(forge, owner, name) {
    Object.assign(this, { forge, owner, name, dir: forge.repoDir(owner, name) });
    this.store = new ObjectStore(path.join(this.dir, 'objects'));
    this.meta = readJson(path.join(this.dir, 'meta.json'), null);
  }
  saveMeta() { writeJson(path.join(this.dir, 'meta.json'), this.meta); }
  canWrite(user) { return Boolean(user && (user.login === this.owner || this.meta.collaborators.includes(user.login))); }
  canRead(user) { return !this.meta.private || this.canWrite(user); }
  isOwner(user) { return user?.login === this.owner; }

  get refs() { return readJson(path.join(this.dir, 'refs.json'), { branches: {}, tags: {} }); }
  resolve(name) {
    const { branches, tags } = this.refs;
    if (Object.hasOwn(branches, name)) return branches[name];
    if (Object.hasOwn(tags, name)) return tags[name];
    return HASH.test(name) && this.store.has(name) && this.store.get(name).type === 'revision' ? name : null;
  }
  files(hash) { return hash ? this.store.readSnapshot(this.store.revision(hash).snapshot) : new Map(); }

  /** Accept an object only if it is well formed and everything it points at is already here. */
  accept(object) {
    const deps = validateObject(object);
    for (const [hash, type] of deps) {
      if (!this.store.has(hash)) refuse(422, `Object refers to ${hash.slice(0, 12)}, which has not been sent`);
      if (type !== 'clause' && this.store.get(hash).type !== type) refuse(422, `${hash.slice(0, 12)} is not a ${type}`);
    }
    if (object.type === 'revision') {
      const want = 1 + Math.max(0, ...object.body.parents.map(p => this.store.revision(p).generation));
      if (object.body.generation !== want) refuse(422, 'Revision generation does not follow from its parents');
    }
    if (object.type === 'snapshot') this.checkSnapshot(object.body);
    return this.store.put(object.type, object.body);
  }
  /** The same rules the client applies when it reads files, so nothing can be smuggled in as raw objects. */
  checkSnapshot({ files }) {
    const owner = new Set();
    for (const [file, kind, clauses] of files) {
      const doc = { kind, clauses: clauses.map(([id, d]) => { const c = this.store.get(d, 'clause'); return c.id === id ? c : refuse(422, `${file}: ${id} is mislabeled`); }) };
      let again;
      try { again = documents.parse(file, documents.render(doc)); } catch (e) { refuse(422, e.name === 'DocumentError' ? e.message : `${file} is malformed`); }
      if (digest(again.clauses) !== digest(doc.clauses)) refuse(422, `${file} is not in canonical form`);
      for (const [id] of clauses) { if (owner.has(id)) refuse(422, `${id} is defined twice`); owner.add(id); }
    }
  }

  // --- proof -----------------------------------------------------------------
  receiptFile(graph) { return path.join(this.dir, 'receipts', `${graph}.json`); }
  saveReceipt(receipt) {
    if (!receipt?.body || !HASH.test(receipt.body.graph) || JSON.stringify(receipt).length > 1 << 20) refuse(422, 'Malformed receipt');
    if (!this.signer(receipt)) refuse(422, 'The receipt is not signed by a key that a member of this repository registered. Run: kgraphit login');
    writeJson(this.receiptFile(receipt.body.graph), receipt);
  }
  signer(receipt) {
    if (!verify(receipt)) return null;
    const hit = Object.entries(this.forge.users).find(([login, u]) => u.keys.some(k => k.key === receipt.key) && this.canWrite({ login }));
    return hit ? hit[0] : null;
  }
  /** Does a trusted receipt show that this exact contract passed every spec it contains? */
  proof(hash) {
    const files = this.files(hash), graph = graphDigest(files), receipt = readJson(this.receiptFile(graph), null);
    const no = reason => ({ ok: false, graph, reason });
    if (!receipt) return no('No receipt for this contract. Run kgbuild test, then push again');
    const by = this.signer(receipt);
    if (!by) return no('The receipt is not signed by a current member');
    const { body } = receipt, lock = files.get('kgraph.lock')?.clauses[0].body;
    if (body.graph !== graph) return no('The receipt is for another contract');
    if (body.mode !== 'js' || !lock || body.toolchain !== lock.toolchain?.js) return no('The receipt was made with a different toolchain than kgraph.lock pins');
    const want = [...files].filter(([, d]) => d.kind === 'feature').map(([f]) => `//specs:${path.posix.basename(f, '.feature')}`).sort();
    const got = (Array.isArray(body.specs) ? body.specs : []).filter(s => s.passed === true && s.scenarios > 0).map(s => s.label).sort();
    if (!want.length) return no('The contract has no specs, so nothing is proven');
    if (want.join() !== got.join()) return no(`The receipt does not cover every spec (${got.length} of ${want.length})`);
    return { ok: true, graph, by, at: body.at, specs: body.specs, scenarios: body.specs.reduce((n, s) => n + s.scenarios, 0) };
  }

  // --- references ------------------------------------------------------------
  updateRef(kind, name, old, next, { force = false, viaProposal = false } = {}) {
    if (!['heads', 'tags'].includes(kind) || !REF_NAME.test(name) || name === '__proto__') refuse(422, 'Invalid reference name');
    const refs = this.refs, group = kind === 'tags' ? refs.tags : refs.branches, current = Object.hasOwn(group, name) ? group[name] : null;
    if (current !== old) refuse(409, `${name} moved to ${current ? current.slice(0, 10) : 'nothing'} in the meantime. Run: kgraphit pull`);
    if (kind === 'tags' && current) refuse(409, `Tag ${name} is released and does not move`);
    const rule = kind === 'heads' && Object.hasOwn(this.meta.protected, name) ? this.meta.protected[name] : null;
    if (!next) { if (rule) refuse(403, `${name} is protected`); delete group[name]; } else {
      if (!this.store.has(next) || this.store.get(next).type !== 'revision') refuse(422, 'That revision has not been sent');
      if (current && !this.store.isAncestor(current, next) && (rule || !force)) {
        refuse(409, rule ? `${name} is protected, so its history cannot be rewritten` : `${name} has revisions you do not have. Run: kgraphit pull`);
      }
      if ((rule?.proposal || rule?.review) && current && !viaProposal) refuse(403, `${name} only changes through proposals. Run: kgraphit propose`);
      if (rule?.receipt) { const p = this.proof(next); if (!p.ok) refuse(403, `${name} only accepts proven contracts. ${p.reason}`); }
      group[name] = next;
    }
    writeJson(path.join(this.dir, 'refs.json'), refs);
  }

  // --- proposals -------------------------------------------------------------
  get proposals() { return readJson(path.join(this.dir, 'proposals.json'), []); }
  saveProposals(list) { writeJson(path.join(this.dir, 'proposals.json'), list); }
  proposal(n) { return this.proposals.find(p => p.number === Number(n)) || refuse(404, 'There is no such proposal'); }
  propose(user, { title, body = '', source, target = 'main' }) {
    const { branches } = this.refs, list = this.proposals, has = b => typeof b === 'string' && Object.hasOwn(branches, b);
    if (!has(source) || !has(target)) refuse(422, `Both branches must exist: ${source}, ${target}`);
    if (source === target) refuse(422, 'Source and target are the same branch');
    if (this.store.isAncestor(branches[source], branches[target])) refuse(422, `${source} has nothing that ${target} does not`);
    const open = list.find(p => p.state === 'open' && p.source === source && p.target === target);
    if (open) return open;
    const p = { number: list.length + 1, title: String(title || source).trim().slice(0, 200) || source, body: String(body).slice(0, 20000), source, target, by: user.login, at: new Date().toISOString(), state: 'open', comments: [] };
    this.saveProposals([...list, p]);
    return p;
  }
  /** Everything that decides whether a proposal may land. */
  readiness(p) {
    const { branches } = this.refs, head = p.state === 'open' ? branches[p.source] : p.head, base = p.state === 'open' ? branches[p.target] : p.base;
    if (!head || !base) return { head, base, gone: true, current: false, proof: { ok: false, reason: 'A branch was deleted' }, ready: false, review: null };
    // The proof covers one exact contract. Requiring the source to contain the target means that contract is what lands.
    const current = this.store.isAncestor(base, head), proof = this.proof(head), rule = this.meta.protected[p.target], reviewed = review.read(this.reviewContext(p, base, head));
    return { head, base, current, proof, review: reviewed, ready: p.state === 'open' && current && (proof.ok || !rule?.receipt) && (reviewed.done || !rule?.review) };
  }
  reviewContext(p, base, head) { return { files: new Map(this.files(head)), base: this.files(this.store.mergeBase(base, head)), change: review.changeOf(p.source), branch: p.source }; }
  /** Add to the review from the web. It becomes a revision on the proposal's branch, so a clone and the next agent have it too. */
  editReview(user, n, edit) {
    const p = this.proposal(n), r = this.readiness(p);
    if (p.state !== 'open') refuse(409, `This proposal is ${p.state}`);
    if (r.gone) refuse(409, 'A branch was deleted');
    const at = new Date().toISOString(), ctx = { ...this.reviewContext(p, r.base, r.head), by: { name: user.name }, at };
    const id = edit(review, ctx), file = review.fileOf(ctx.change);
    documents.parse(file, documents.render(ctx.files.get(file)));
    const revision = this.store.put('revision', { snapshot: this.store.putSnapshot(ctx.files), parents: [r.head], message: `Review ${p.source}: ${review.short(id)}`,
      author: { name: user.name, email: `${user.login}@kgforge` }, at, generation: this.store.revision(r.head).generation + 1 });
    this.updateRef('heads', p.source, r.head, revision);
  }
  land(user, n) {
    const list = this.proposals, p = list.find(x => x.number === Number(n)) || refuse(404, 'There is no such proposal');
    if (p.state !== 'open') refuse(409, `This proposal is ${p.state}`);
    const r = this.readiness(p);
    if (r.gone) refuse(409, 'A branch was deleted');
    if (this.meta.protected[p.target]?.review && !r.review.done) refuse(409, `The review is not finished. ${review.headline(r.review)}`);
    if (!r.current) refuse(409, `${p.source} is behind ${p.target}. Pull ${p.target}, run kgbuild test, and push`);
    this.updateRef('heads', p.target, r.base, r.head, { viaProposal: true });
    Object.assign(p, { state: 'merged', head: r.head, base: r.base, closedBy: user.login, closedAt: new Date().toISOString() });
    this.saveProposals(list);
    return p;
  }
  editProposal(n, edit) { const list = this.proposals, p = list.find(x => x.number === Number(n)) || refuse(404, 'There is no such proposal'); edit(p); this.saveProposals(list); return p; }
}

module.exports = { Forge, Refusal, refuse, NAME };
