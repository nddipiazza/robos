'use strict';
// A working repository.
//   <root>/.kgraph/        the contract: the only thing that is versioned
//   <root>/.kgraphit/      this clone's database, like .git (HEAD, refs, objects, index, receipts)
//   <root>/kgraphit-out/   what kgbuild derives, like bazel-out
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { ObjectStore, graphDigest } = require('./store');
const documents = require('./documents');
const { diffFiles } = require('./diff');
const { mergeFiles } = require('./merge');

const REF_NAME = /^(?!.*(?:\.\.|\/\/|\.lock$|\/$))[A-Za-z0-9][A-Za-z0-9._\/-]{0,99}$/;
const home = () => process.env.KGRAPHIT_HOME || path.join(os.homedir(), '.config', 'robos', 'kgraphit');
class UserError extends Error { constructor(m) { super(m); this.name = 'UserError'; } }

const readJson = (file, fallback) => { try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch (e) { if (e.code === 'ENOENT') return fallback; throw e; } };
function writeFile(file, data, mode) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const temp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(temp, data, mode ? { mode } : {});
  fs.renameSync(temp, file);
}
const writeJson = (file, value, mode) => writeFile(file, JSON.stringify(value, null, 2) + '\n', mode);

const ignored = name => /^\.|~$|\.(swp|tmp)$/.test(name); // editor and OS droppings
/** Put parsed files together. A clause has one home. */
function collect(entries) {
  const files = new Map(entries), owner = new Map();
  for (const [file, doc] of files) for (const { id } of doc.clauses) {
    if (owner.has(id)) throw new documents.DocumentError(file, `clause ${id} is already defined in ${owner.get(id)}`);
    owner.set(id, file);
  }
  return files;
}
/** Read a contract directory into a file map. */
function readContract(dir) {
  const files = [];
  const walk = (at, prefix) => {
    for (const entry of fs.readdirSync(at, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))) {
      const rel = prefix + entry.name;
      if (ignored(entry.name)) continue;
      if (entry.isDirectory()) walk(path.join(at, entry.name), `${rel}/`);
      else if (entry.isFile()) files.push([rel, documents.parse(rel, fs.readFileSync(path.join(at, entry.name)))]);
      else throw new documents.DocumentError(rel, 'links are not allowed in a contract');
    }
  };
  if (fs.existsSync(dir)) walk(dir, '');
  return collect(files);
}

class Repo {
  constructor(root) {
    this.tool = 'kgraphit';
    this.root = root;
    this.contract = path.join(root, '.kgraph');
    this.db = path.join(root, '.kgraphit');
    this.store = new ObjectStore(path.join(this.db, 'objects'));
  }
  static init(root, branch = 'main') {
    const repo = new Repo(path.resolve(root));
    if (fs.existsSync(repo.db)) throw new UserError(`Already a kgraphit repository: ${repo.root}`);
    fs.mkdirSync(path.join(repo.db, 'objects'), { recursive: true });
    fs.mkdirSync(repo.contract, { recursive: true });
    writeFile(path.join(repo.db, 'HEAD'), `ref: refs/heads/${branch}\n`);
    writeJson(path.join(repo.db, 'config.json'), { remotes: {} });
    return repo;
  }
  static find(from = process.cwd()) {
    for (let dir = path.resolve(from); ; dir = path.dirname(dir)) {
      if (fs.existsSync(path.join(dir, '.kgraphit', 'HEAD'))) return new Repo(dir);
      if (dir === path.dirname(dir)) throw new UserError('There is no contract here or above. In a Git repository, put one in .kgraph/: kgraphit skills gives your agent instructions for it. Without Git, run: kgraphit init');
    }
  }

  // --- refs ------------------------------------------------------------------
  refFile(ref) {
    if (!REF_NAME.test(ref)) throw new UserError(`Invalid name: ${ref}`);
    return path.join(this.db, 'refs', ...ref.split('/'));
  }
  ref(name) { try { return fs.readFileSync(this.refFile(name), 'utf8').trim(); } catch (e) { if (['ENOENT', 'EISDIR', 'ENOTDIR'].includes(e.code)) return null; throw e; } }
  setRef(name, hash) { hash ? writeFile(this.refFile(name), hash + '\n') : fs.rmSync(this.refFile(name), { force: true }); }
  refs(prefix) {
    const base = path.join(this.db, 'refs', ...prefix.split('/')), out = {};
    const walk = (dir, rel) => {
      if (fs.existsSync(dir)) for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
        if (e.isDirectory()) walk(path.join(dir, e.name), `${rel}${e.name}/`);
        else if (!e.name.endsWith('.tmp')) out[rel + e.name] = fs.readFileSync(path.join(dir, e.name), 'utf8').trim();
      }
    };
    walk(base, '');
    return out;
  }
  get branch() { return fs.readFileSync(path.join(this.db, 'HEAD'), 'utf8').match(/^ref: refs\/heads\/(.+)$/m)?.[1] || null; }
  get head() { return this.branch ? this.ref(`heads/${this.branch}`) : fs.readFileSync(path.join(this.db, 'HEAD'), 'utf8').trim(); }
  setHead(value) { writeFile(path.join(this.db, 'HEAD'), `${value}\n`); }
  /** Branch, tag, origin/branch, digest prefix, HEAD, each with an optional ~n. */
  resolve(name) {
    const [, base, back] = name.match(/^(.*?)(?:~(\d*))?$/);
    let hash = base === 'HEAD' ? this.head : null;
    if (!hash && REF_NAME.test(base)) hash = this.ref(`heads/${base}`) || this.ref(`tags/${base}`) || this.ref(`remotes/${base}`);
    hash = hash || this.store.expand(base);
    if (!hash) throw new UserError(`Unknown revision: ${name}`);
    for (let i = back === undefined ? 0 : Number(back || 1); i > 0; i--) {
      hash = this.store.revision(hash).parents[0];
      if (!hash) throw new UserError(`${name} goes past the first revision`);
    }
    this.store.revision(hash);
    return hash;
  }
  files(revision) { return revision ? this.store.readSnapshot(this.store.revision(revision).snapshot) : new Map(); }

  // --- config ----------------------------------------------------------------
  get config() { return readJson(path.join(this.db, 'config.json'), { remotes: {} }); }
  set config(value) { writeJson(path.join(this.db, 'config.json'), value); }
  get author() {
    const user = { ...readJson(path.join(home(), 'config.json'), {}).user, ...this.config.user };
    if (!user.name || !user.email) {
      throw new UserError('Tell kgraphit who you are:\n  kgraphit config user.name "Your Name"\n  kgraphit config user.email you@example.com');
    }
    return { name: user.name, email: user.email };
  }

  // --- working tree and index ------------------------------------------------
  work() { return readContract(this.contract); }
  get indexHash() { return readJson(path.join(this.db, 'index.json'), {}).snapshot || null; }
  index() { return this.indexHash ? this.store.readSnapshot(this.indexHash) : new Map(); }
  setIndex(files) { writeJson(path.join(this.db, 'index.json'), { snapshot: this.store.putSnapshot(files) }); }
  add(paths) {
    const work = this.work(), index = this.index();
    const wanted = paths.map(p => {
      const rel = path.relative(this.contract, path.resolve(p)).split(path.sep).join('/');
      if (rel === '..' || rel === '') return ''; // the repository root or .kgraph itself
      if (rel.startsWith('../') || path.isAbsolute(rel)) throw new UserError(`${p} is outside .kgraph/. Only contracts are versioned`);
      return rel;
    });
    for (const w of wanted) {
      const hit = f => !w || f === w || f.startsWith(`${w}/`);
      const found = [...work.keys()].filter(hit), known = [...index.keys()].filter(hit);
      if (!found.length && !known.length && w) throw new UserError(`No such contract: ${w}`);
      for (const f of known) if (!work.has(f)) index.delete(f);
      for (const f of found) index.set(f, work.get(f));
    }
    this.setIndex(index);
  }
  status() {
    const head = this.files(this.head), index = this.index(), work = this.work();
    return { branch: this.branch, head: this.head, staged: diffFiles(head, index), unstaged: diffFiles(index, work), merge: this.merge, work };
  }
  assertClean(action) {
    const { staged, unstaged, merge } = this.status();
    if (merge) throw new UserError(`A merge is in progress. Finish it (kgraphit commit) or stop it (kgraphit merge --abort) before you ${action}`);
    if (staged.length || unstaged.length) throw new UserError(`Commit or restore your changes before you ${action}`);
  }
  /** Write a file map to .kgraph/, touching only what differs. */
  materialize(files) {
    const known = this.index();
    const lower = new Set();
    for (const file of files.keys()) {
      documents.assertContract(file);
      if (lower.has(file.toLowerCase())) throw new UserError(`${file} collides with another file on a case-insensitive disk`);
      lower.add(file.toLowerCase());
    }
    for (const [file, doc] of files) {
      const target = path.join(this.contract, ...file.split('/')), data = documents.render(doc);
      const current = fs.existsSync(target) ? fs.readFileSync(target) : null;
      if (current && !known.has(file) && !current.equals(data)) throw new UserError(`${file} is untracked and would be overwritten`);
      if (!current || !current.equals(data)) writeFile(target, data);
    }
    for (const file of known.keys()) {
      if (files.has(file)) continue;
      fs.rmSync(path.join(this.contract, ...file.split('/')), { force: true });
      for (let dir = path.dirname(file); dir !== '.'; dir = path.dirname(dir)) {
        try { fs.rmdirSync(path.join(this.contract, ...dir.split('/'))); } catch { break; }
      }
    }
    this.setIndex(files);
  }
  restore(paths) {
    const index = this.index();
    for (const p of paths) {
      const rel = path.relative(this.contract, path.resolve(p)).split(path.sep).join('/');
      if (!index.has(rel)) throw new UserError(`${rel} is not tracked`);
      writeFile(path.join(this.contract, ...rel.split('/')), documents.render(index.get(rel)));
    }
  }
  /** Rewrite the working files in canonical form. */
  format() {
    const changed = [];
    for (const [file, doc] of this.work()) {
      const target = path.join(this.contract, ...file.split('/')), data = documents.render(doc);
      if (!fs.readFileSync(target).equals(data)) { writeFile(target, data); changed.push(file); }
    }
    return changed;
  }

  // --- history ---------------------------------------------------------------
  makeRevision(snapshot, parents, message) {
    return this.store.put('revision', {
      snapshot, parents, message, author: this.author,
      at: process.env.KGRAPHIT_DATE || new Date().toISOString(),
      generation: 1 + Math.max(0, ...parents.map(p => this.store.revision(p).generation)),
    });
  }
  commit(message) {
    if (!message?.trim()) throw new UserError('A revision needs a message: kgraphit commit -m "..."');
    const merge = this.merge;
    if (merge?.conflicts.length) throw new UserError(`Unresolved clauses:\n${merge.conflicts.map(c => `  ${c.id}`).join('\n')}`);
    const index = this.index(), head = this.head;
    if (!merge && !diffFiles(this.files(head), index).length && (head || !index.size)) throw new UserError('Nothing staged. Use: kgraphit add <path>');
    const revision = this.makeRevision(this.store.putSnapshot(index), [head, merge?.theirs].filter(Boolean), message.trim());
    this.advance(revision);
    this.merge = null;
    return revision;
  }
  advance(revision) { this.branch ? this.setRef(`heads/${this.branch}`, revision) : this.setHead(revision); }
  switchTo(name, { create = false } = {}) {
    if (create) {
      if (this.ref(`heads/${name}`)) throw new UserError(`Branch ${name} already exists`);
      if (this.head) this.setRef(`heads/${name}`, this.head); else this.refFile(name);
      return this.setHead(`ref: refs/heads/${name}`);
    }
    this.assertClean('switch');
    let target = REF_NAME.test(name) ? this.ref(`heads/${name}`) : null;
    if (!target && REF_NAME.test(name) && this.ref(`remotes/origin/${name}`)) this.setRef(`heads/${name}`, target = this.ref(`remotes/origin/${name}`));
    const isBranch = Boolean(target);
    target = target || this.resolve(name);
    this.materialize(this.files(target));
    this.setHead(isBranch ? `ref: refs/heads/${name}` : target);
  }

  // --- merge -----------------------------------------------------------------
  get merge() { return readJson(path.join(this.db, 'merge.json'), null); }
  set merge(value) { const f = path.join(this.db, 'merge.json'); value ? writeJson(f, value) : fs.rmSync(f, { force: true }); }
  /** @returns {{result:'current'|'fast-forward'|'merged'|'conflicts', revision?, conflicts?}} */
  mergeFrom(name) {
    this.assertClean('merge');
    const theirs = this.resolve(name), ours = this.head;
    if (ours && this.store.isAncestor(theirs, ours)) return { result: 'current' };
    if (this.store.isAncestor(ours, theirs)) {
      this.materialize(this.files(theirs));
      this.advance(theirs);
      return { result: 'fast-forward', revision: theirs };
    }
    const merged = mergeFiles(this.files(this.store.mergeBase(ours, theirs)), this.files(ours), this.files(theirs));
    this.materialize(merged.files);
    const message = `Merge ${name} into ${this.branch || 'HEAD'}`;
    this.merge = { theirs, name, message, conflicts: merged.conflicts };
    if (merged.conflicts.length) return { result: 'conflicts', conflicts: merged.conflicts };
    return { result: 'merged', revision: this.commit(message) };
  }
  resolveConflict(id, side) {
    const merge = this.merge, conflict = merge?.conflicts.find(c => c.id === id);
    if (!conflict) throw new UserError(`${id} is not in conflict`);
    if (side === 'theirs') {
      const work = this.work();
      const file = [...work].find(([, d]) => d.clauses.some(c => c.id === id))?.[0]
        || [...this.files(merge.theirs)].find(([, d]) => d.clauses.some(c => c.id === id))[0];
      const doc = work.get(file) || { ...this.files(merge.theirs).get(file), clauses: [this.files(merge.theirs).get(file).clauses[0]] };
      const at = doc.clauses.findIndex(c => c.id === id);
      doc.clauses.splice(at < 0 ? doc.clauses.length : at, at < 0 ? 0 : 1, ...(conflict.theirs ? [conflict.theirs] : []));
      writeFile(path.join(this.contract, ...file.split('/')), documents.render(doc));
    }
    // 'ours' is already in the working tree unless we deleted the clause; 'edited' keeps whatever is there now.
    if (side === 'ours' && !conflict.ours) {
      for (const [file, doc] of this.work()) if (doc.clauses.some(c => c.id === id)) {
        doc.clauses = doc.clauses.filter(c => c.id !== id);
        writeFile(path.join(this.contract, ...file.split('/')), documents.render(doc));
      }
    }
    merge.conflicts = merge.conflicts.filter(c => c !== conflict);
    this.merge = merge;
    this.add([this.contract]);
    return merge.conflicts.length;
  }
  abortMerge() {
    if (!this.merge) throw new UserError('No merge in progress');
    this.materialize(this.files(this.head));
    this.merge = null;
  }

  // --- receipts --------------------------------------------------------------
  receiptFile(graph) { return path.join(this.db, 'receipts', `${graph}.json`); }
  receipt(graph) { return readJson(this.receiptFile(graph), null); }
  saveReceipt(receipt) { writeJson(this.receiptFile(receipt.body.graph), receipt); }
  graphOf(revision) { return graphDigest(this.files(revision)); }

  /** Commit the review and nothing else. */
  commitReview(file, message) {
    if (this.merge || this.status().staged.some(x => x.file !== file)) return { left: `Other clauses are staged, so commit it yourself: kgraphit add .kgraph/${file}` };
    this.add([path.join(this.contract, ...file.split('/'))]);
    return this.status().staged.length ? { revision: this.commit(message) } : {};
  }
}

Repo.ignored = ignored;

module.exports = { Repo, UserError, readContract, collect, home, readJson, writeJson, writeFile, REF_NAME };
