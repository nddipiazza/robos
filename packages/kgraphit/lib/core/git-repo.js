'use strict';
// A contract that is kept in an ordinary Git repository. Git does the version control; this reads the contract at any commit,
// so that reviews, receipts, diffs and version numbers work there as they do in a native repository.
//
//   .kgraph/reviews/<branch>.jsonld   the review of a change, as in a native repository
//   .kgraph/.proof/signers.json       whose receipts count. Having this file turns receipts on
//   .kgraph/.proof/<graph>.json       a signed receipt, named by the contract it is for
//   <git dir>/kgraphit/               what only this clone knows, like the review pass you are in
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const documents = require('./documents');
const { Repo, UserError, readContract, collect, home, readJson, writeFile } = require('./repo');
const { graphDigest } = require('./store');
const { checkReceipt } = require('./proof');
const { digest } = require('./canon');
const { sign, verify } = require('./keys');

const PROOF = '.proof', SIGNERS = 'signers.json';
const receiptName = graph => `${graph.slice(0, 20)}.json`;
/** What the person who changes the list signs. `previous` is the whole file it replaces, signature included, so an old list never fits again. */
const listBody = (signers, previous) => ({ signers: signers.map(({ name, key }) => ({ name, key })), previous: previous ? digest(JSON.parse(previous)) : null });
function signedBy(text, previous) {
  const { key, signature } = JSON.parse(text).changed || {};
  return verify({ body: listBody(readSigners(text), previous), key, signature }) ? readSigners(previous).find(s => s.key === key)?.name || null : null;
}
const readSigners = text => {
  let list;
  try { list = JSON.parse(text).signers; } catch { /* said below */ }
  if (!Array.isArray(list) || !list.every(s => typeof s?.name === 'string' && s.name.trim() && typeof s.key === 'string')) throw new UserError(`${SIGNERS} must look like { "signers": [{ "name": "Ada", "key": "..." }] }`);
  return list;
};

/** Contracts at the commits of a Git repository. Needs no working tree, so it also works in a server's hook. */
class GitHistory {
  constructor(cwd) { this.cwd = cwd; this.docs = new Map(); }
  run(args, options) {
    try { return execFileSync('git', args, { cwd: this.cwd, maxBuffer: 1 << 29, stdio: ['pipe', 'pipe', 'pipe'], ...options }); } catch (e) {
      if (e.code === 'ENOENT') throw new UserError('Git is not installed');
      throw new UserError(`git ${args[0]}: ${String(e.stderr || e.message).trim()}`);
    }
  }
  text(...args) { return this.run(args).toString().trim(); }
  ask(...args) { try { return this.text(...args) || null; } catch { return null; } }
  resolve(name) { return this.ask('rev-parse', '--verify', '--quiet', '--end-of-options', `${name}^{commit}`) || (() => { throw new UserError(`Unknown revision: ${name}`); })(); }
  isAncestor(a, b) { try { this.run(['merge-base', '--is-ancestor', a, b]); return true; } catch { return false; } }
  mergeBase(a, b) { return this.ask('merge-base', a, b); }

  /** [{mode, oid, path}] of what Git lists, with paths from the top of the repository. */
  entries(listing) {
    return listing.toString().split('\0').filter(Boolean).map(line => {
      const [info, file] = [line.slice(0, line.indexOf('\t')), line.slice(line.indexOf('\t') + 1)], parts = info.split(' ');
      // ls-tree says "mode type oid", ls-files says "mode oid stage".
      return /^[0-9a-f]{40,}$/.test(parts[1]) ? { mode: parts[0], oid: parts[1], stage: parts[2], path: file } : { mode: parts[0], oid: parts[2], path: file };
    });
  }
  blobs(oids) {
    const out = new Map(), wanted = [...new Set(oids)];
    if (!wanted.length) return out;
    const data = this.run(['cat-file', '--batch'], { input: `${wanted.join('\n')}\n` });
    for (let at = 0; at < data.length;) {
      const end = data.indexOf(10, at), [oid, , size] = data.subarray(at, end).toString().split(' ');
      if (size === undefined) throw new UserError(`Git does not have ${oid}. Fetch the whole history, not a shallow copy`);
      out.set(oid, data.subarray(end + 1, end + 1 + Number(size)));
      at = end + 2 + Number(size);
    }
    return out;
  }
  /** The contract in `folder` (like "shop/.kgraph/"), from a listing. Parsed files are kept: most do not change between commits. */
  contractOf(entries, folder) {
    const mine = entries.filter(e => e.path.startsWith(folder)).map(e => ({ ...e, file: e.path.slice(folder.length) })).filter(e => !e.file.split('/').some(s => Repo.ignored(s)));
    for (const e of mine) if (!/^100/.test(e.mode)) throw new documents.DocumentError(e.file, 'links are not allowed in a contract');
    const key = e => `${e.oid} ${e.file}`, data = this.blobs(mine.filter(e => !this.docs.has(key(e))).map(e => e.oid));
    return collect(mine.map(e => {
      if (!this.docs.has(key(e))) this.docs.set(key(e), documents.parse(e.file, data.get(e.oid)));
      return [e.file, this.docs.get(key(e))];
    }));
  }
  tree(commit, folder) { return this.entries(this.run(['ls-tree', '-r', '-z', '--full-tree', commit, ...(folder ? ['--', folder] : [])])); }
  contractAt(commit, folder) { return this.contractOf(this.tree(commit, folder), folder); }
  /** Every folder of this commit that holds a contract. */
  contracts(commit) { return [...new Set(this.tree(commit).map(e => e.path.match(/^(?:.*\/)?\.kgraph\//)?.[0]).filter(Boolean))].sort(); }
  file(commit, name) { const hit = this.tree(commit, name).find(e => e.path === name); return hit ? this.blobs([hit.oid]).get(hit.oid).toString() : null; }

  signers(commit, folder) { const text = this.file(commit, `${folder}${PROOF}/${SIGNERS}`); return text === null ? null : readSigners(text); }
  /** What a change does to the list of signers, and whether somebody on the old list stands behind it. */
  signersChange(base, commit, folder) {
    const [before, text] = [base, commit].map(c => this.file(c, `${folder}${PROOF}/${SIGNERS}`));
    if (text === null) return { ok: false, what: 'removes the list of signers' };
    const was = readSigners(before), is = readSigners(text);
    if (digest(JSON.parse(text)) === digest(JSON.parse(before))) return null;
    const names = list => list.map(s => s.name).join(', '), not = (a, b) => a.filter(x => !b.some(y => y.key === x.key && y.name === x.name));
    const added = not(is, was), gone = not(was, is);
    const by = signedBy(text, before);
    return { ok: Boolean(by) && is.length > 0, by, what: [added.length && `trusts ${names(added)}`, gone.length && `no longer trusts ${names(gone)}`].filter(Boolean).join(' and ') || 'rewrites the list of signers' };
  }
  /** Judge the contract of a commit by the signers of another one, so a change cannot name its own. */
  proof(commit, folder, signers) {
    const files = this.contractAt(commit, folder), text = this.file(commit, `${folder}${PROOF}/${receiptName(graphDigest(files))}`);
    let receipt = null;
    try { receipt = text && text.length < 1 << 20 ? JSON.parse(text) : null; } catch { /* as good as none */ }
    return { files, ...checkReceipt(files, receipt, key => signers.find(s => s.key === key)?.name || null, 'Run kgbuild test, commit the receipt it leaves, then push again') };
  }
}

/** The working copy, with the parts of Repo that reading and reviewing need. */
class GitRepo extends GitHistory {
  constructor(root) {
    super(root);
    this.tool = 'git';
    this.root = root;
    this.contract = path.join(root, '.kgraph');
    this.folder = `${this.text('rev-parse', '--show-prefix')}.kgraph/`;
    this.db = path.join(path.resolve(root, this.text('rev-parse', '--git-dir')), 'kgraphit', this.folder.replace(/\/?\.kgraph\/$/, '').replaceAll('/', '+') || '.');
    this.store = {
      mergeBase: (a, b) => this.mergeBase(a, b), isAncestor: (a, b) => !a || this.isAncestor(a, b),
      revision: h => this.revision(h), history: tip => this.history(tip),
    };
  }
  /** The contract here or above, when Git keeps it. */
  static at(dir) {
    if (!fs.existsSync(path.join(dir, '.kgraph'))) return null;
    try { return execFileSync('git', ['rev-parse', '--is-inside-work-tree'], { cwd: dir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim() === 'true' ? new GitRepo(dir) : null; } catch { return null; }
  }
  get branch() { return this.ask('symbolic-ref', '--quiet', '--short', 'HEAD'); }
  get head() { return this.ask('rev-parse', '--verify', '--quiet', 'HEAD^{commit}'); }
  ref(name) { return this.ask('rev-parse', '--verify', '--quiet', `refs/${name}^{commit}`); }
  refs(kind) { return Object.fromEntries(this.text('for-each-ref', '--format=%(refname) %(objectname) %(*objectname)', `refs/${kind}`).split('\n').filter(Boolean).map(l => { const [name, oid, tagged] = l.split(' '); return [name.slice(`refs/${kind}/`.length), tagged || oid]; })); }
  files(revision) { return revision ? this.contractAt(revision, this.folder) : new Map(); }
  graphOf(revision) { return graphDigest(this.files(revision)); }
  work() { return readContract(this.contract); }
  index() { return this.contractOf(this.entries(this.run(['ls-files', '-s', '-z', '--full-name', '--', '.kgraph'])).filter(e => ['0', '2'].includes(e.stage)), this.folder); }
  format() { return Repo.prototype.format.call(this); }
  get author() {
    const [name, email] = ['user.name', 'user.email'].map(k => this.ask('config', k)), own = readJson(path.join(home(), 'config.json'), {}).user || {};
    if (!(name || own.name) || !(email || own.email)) throw new UserError('Tell Git who you are:\n  git config --global user.name "Your Name"\n  git config --global user.email you@example.com');
    return { name: name || own.name, email: email || own.email };
  }
  /** Commits that touched the contract, newest first. Git leaves out the others and joins up the parents. */
  *history(tip) {
    const out = this.text('log', '--topo-order', '--parents', '--format=%H%x00%P%x00%an%x00%ae%x00%aI%x00%B%x01', tip, '--', '.kgraph');
    for (const entry of out.split('\x01').map(e => e.trim()).filter(Boolean)) {
      const [hash, parents, name, email, at, message] = entry.split('\0');
      yield { hash, parents: parents.split(' ').filter(Boolean), author: { name, email }, at, message: message.trim() };
    }
  }
  revision(hash) {
    const [parents, name, email, at, message] = this.text('show', '--no-patch', '--format=%P%x00%an%x00%ae%x00%aI%x00%B', hash).split('\0');
    return { parents: parents.split(' ').filter(Boolean), author: { name, email }, at, message: message.trim(), generation: Number(this.text('rev-list', '--count', hash)) };
  }

  // --- receipts: files that are committed with the change ----------------------
  get proofDir() { return path.join(this.contract, PROOF); }
  receipt(graph) { return readJson(path.join(this.proofDir, receiptName(graph)), null); }
  get trusted() { const f = path.join(this.proofDir, SIGNERS); return fs.existsSync(f) ? readSigners(fs.readFileSync(f, 'utf8')) : null; }
  /** Where this branch left the one it will land on. */
  get base() {
    const head = this.head, tip = head && ['refs/remotes/origin/HEAD', 'refs/remotes/origin/main', 'refs/remotes/origin/master', 'refs/heads/main', 'refs/heads/master'].map(r => this.ask('rev-parse', '--verify', '--quiet', `${r}^{commit}`)).find(Boolean);
    return tip ? this.mergeBase(tip, head) : head;
  }
  setSigners(list) {
    const base = this.base, body = listBody(list, base && this.file(base, `${this.folder}${PROOF}/${SIGNERS}`)), { key, signature } = sign(body);
    writeFile(path.join(this.proofDir, SIGNERS), `{\n  "signers": [\n${body.signers.map(s => `    ${JSON.stringify(s)}`).join(',\n')}\n  ],\n  "changed": ${JSON.stringify({ key, signature })}\n}\n`);
  }
  /** Keep one receipt for this branch. Those that were here before it stay: they belong to changes that landed. */
  saveReceipt(receipt, files) {
    const signers = this.trusted || [], nameOf = key => signers.find(s => s.key === key)?.name || null, name = receiptName(receipt.body.graph), at = path.join(this.proofDir, name);
    const kept = checkReceipt(files, this.receipt(receipt.body.graph), nameOf).ok;
    if (!kept) writeFile(at, `${JSON.stringify(receipt, null, 2)}\n`);
    const base = this.base;
    const landed = new Set(base ? this.tree(base, `${this.folder}${PROOF}/`).map(e => path.posix.basename(e.path)) : []);
    for (const f of fs.readdirSync(this.proofDir)) if (/^[0-9a-f]{20}\.json$/.test(f) && f !== name && !landed.has(f)) fs.rmSync(path.join(this.proofDir, f));
    return { file: `.kgraph/${PROOF}/${name}`, kept, trusted: kept || Boolean(nameOf(receipt.key)) };
  }

  /** Commit the review and nothing else, whatever is staged. */
  commitReview(file, message) {
    const at = `.kgraph/${file}`;
    if (['MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'rebase-merge', 'rebase-apply'].some(f => fs.existsSync(path.resolve(this.root, this.text('rev-parse', '--git-path', f))))) return { left: `Git is in the middle of something, so commit it yourself: git add ${at}` };
    this.run(['add', '--', at]);
    if (!this.ask('diff', '--cached', '--name-only', '--', at)) return {};
    this.run(['commit', '--quiet', '-m', message, '--only', '--', at]);
    return { revision: this.head };
  }
}

/** The repository around a folder: a native one if there is one, otherwise the contract that Git keeps here. */
function openRepo(from = process.cwd()) {
  for (let dir = path.resolve(from); ; dir = path.dirname(dir)) {
    if (fs.existsSync(path.join(dir, '.kgraphit', 'HEAD'))) return new Repo(dir);
    const kept = GitRepo.at(dir);
    if (kept) return kept;
    if (dir === path.dirname(dir)) return Repo.find(from); // says what is missing
  }
}

module.exports = { GitHistory, GitRepo, openRepo, PROOF };
