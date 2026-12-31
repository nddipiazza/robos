'use strict';
// Content-addressed object store, the same idea as .git/objects. Three object types:
//   clause    one contract clause
//   snapshot  every file of a revision as [path, kind, [[clauseId, clauseDigest], ...]]
//   revision  snapshot + parents + author + message
// The digest covers the type and the canonical body, so an object can never change under its name.
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { canonical, digest } = require('./canon');
const { bareBody } = require('./origin');
const { isReviewFile } = require('./review-shape');

const HASH = /^[0-9a-f]{64}$/;
const objectDigest = o => digest(o);

class ObjectStore {
  constructor(dir) { this.dir = dir; }
  file(hash) {
    if (!HASH.test(hash)) throw new Error(`Not an object digest: ${hash}`);
    return path.join(this.dir, hash.slice(0, 2), hash.slice(2));
  }
  has(hash) { return HASH.test(hash) && fs.existsSync(this.file(hash)); }
  put(type, body) {
    const object = { type, body };
    const hash = objectDigest(object);
    const file = this.file(hash);
    if (!fs.existsSync(file)) {
      fs.mkdirSync(path.dirname(file), { recursive: true });
      const temp = `${file}.${process.pid}.tmp`;
      fs.writeFileSync(temp, zlib.deflateSync(canonical(object)));
      fs.renameSync(temp, file);
    }
    return hash;
  }
  get(hash, type) {
    if (!this.has(hash)) throw new Error(`Missing object ${hash.slice(0, 12)}`);
    const object = JSON.parse(zlib.inflateSync(fs.readFileSync(this.file(hash)), { maxOutputLength: 64 << 20 }));
    if (objectDigest(object) !== hash) throw new Error(`Corrupt object ${hash.slice(0, 12)}`);
    if (type && object.type !== type) throw new Error(`${hash.slice(0, 12)} is a ${object.type}, expected a ${type}`);
    return type ? object.body : object;
  }
  /** Find one object from a digest prefix. */
  expand(prefix) {
    if (!/^[0-9a-f]{4,64}$/.test(prefix)) return null;
    if (prefix.length === 64) return this.has(prefix) ? prefix : null;
    const dir = path.join(this.dir, prefix.slice(0, 2));
    const hits = fs.existsSync(dir) ? fs.readdirSync(dir).filter(f => HASH.test(prefix.slice(0, 2) + f) && f.startsWith(prefix.slice(2))) : [];
    if (hits.length > 1) throw new Error(`${prefix} is ambiguous`);
    return hits.length ? prefix.slice(0, 2) + hits[0] : null;
  }

  // --- snapshots -----------------------------------------------------------
  putSnapshot(files) { // Map path -> {kind, clauses:[{id, body}]}
    const entries = [...files].sort(([a], [b]) => (a < b ? -1 : 1))
      .map(([file, doc]) => [file, doc.kind, doc.clauses.map(c => [c.id, this.put('clause', c)])]);
    return this.put('snapshot', { files: entries });
  }
  readSnapshot(hash) {
    return new Map(this.get(hash, 'snapshot').files.map(([file, kind, clauses]) =>
      [file, { kind, clauses: clauses.map(([, d]) => this.get(d, 'clause')) }]));
  }
  revision(hash) { return this.get(hash, 'revision'); }
  /** Newest-first ancestry, each revision once, parents always after children. */
  *history(tip) {
    const pending = new Map();
    const add = h => { if (h && !pending.has(h) && !done.has(h)) pending.set(h, this.revision(h)); };
    const done = new Set();
    add(tip);
    while (pending.size) {
      let next = null;
      for (const [h, r] of pending) if (!next || r.generation > pending.get(next).generation
        || (r.generation === pending.get(next).generation && r.at > pending.get(next).at)) next = h;
      const revision = pending.get(next);
      pending.delete(next); done.add(next);
      yield { hash: next, ...revision };
      revision.parents.forEach(add);
    }
  }
  isAncestor(ancestor, tip) {
    if (!ancestor) return true;
    const floor = this.revision(ancestor).generation;
    for (const r of this.history(tip)) {
      if (r.hash === ancestor) return true;
      if (r.generation < floor) return false;
    }
    return false;
  }
  mergeBase(a, b) {
    const left = new Set([...this.history(a)].map(r => r.hash));
    for (const r of this.history(b)) if (left.has(r.hash)) return r.hash;
    return null;
  }
}

/** Identity of the contract itself: independent of file layout, clause order, formatting, history and where clauses come from. */
function graphDigest(files) {
  const clauses = {};
  for (const [file, doc] of files) {
    if (doc.kind === 'text' || isReviewFile(file)) continue; // prose and reviews do not change what is built
    for (const c of doc.clauses) if (!c.body.head) clauses[c.id] = digest(bareBody(c.body, doc.kind));
  }
  return digest(clauses);
}

module.exports = { ObjectStore, graphDigest, objectDigest, HASH };
