'use strict';

// Checks source evidence against the cited files. Structure alone proves nothing:
// a well-formed citation can name a file, commit or hash that never existed.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFileSync } = require('node:child_process');

const MAX_BYTES = 2 * 1024 * 1024;
const BATCH = 400;
const SOURCES_FILE = 'sources.local.json';
const digest = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const lineCount = bytes => { let n = 1; for (const b of bytes) if (b === 10) n++; return n; };
const withCRLF = bytes => Buffer.from(bytes.toString('latin1').replace(/\r?\n/g, '\r\n'), 'latin1');
const key = e => JSON.stringify([e.repository, e.path, e.line, e.revision ?? null, e.sha256 ?? null, e.workingTreeStatus ?? null]);

/** Every evidence record on a node, including the ones behind its relationships. */
const citationsOf = node => [node?.['robos:evidence'], ...[].concat(node?.['robos:relationshipEvidence'] || []).map(r => r?.evidence)]
  .flatMap(list => Array.isArray(list) ? list : []).filter(e => e && typeof e === 'object');

/** Citations the candidate adds. Ones already accepted are not checked again. */
function newCitations(before, after) {
  const accepted = new Map(before.map(n => [n['@id'], n]));
  return after.flatMap(node => {
    const known = new Set(citationsOf(accepted.get(node['@id'])).map(key));
    return citationsOf(node).filter(e => !known.has(key(e))).map(evidence => ({ id: node['@id'], evidence }));
  });
}

// One repository is written several ways: with or without a scheme, a login or ".git".
const repositoryKey = name => name.replace(/^[a-z+]+:\/\//i, '').replace(/^[^/@]*@/, '').replace(/^([^/:]+):(?!\d+\/)/, '$1/').replace(/\/$/, '').replace(/\.git$/, '').toLowerCase();
function checkoutOf(checkouts, repository) {
  if (Object.hasOwn(checkouts, repository)) return checkouts[repository];
  const wanted = repositoryKey(repository);
  const same = wanted.includes('/') ? [...new Set(Object.keys(checkouts).filter(k => repositoryKey(k) === wanted).map(k => checkouts[k]))] : [];
  return same.length === 1 ? same[0] : null;
}

/** The checkout that holds the graph itself, by its origin. It needs no configuration. */
function ownCheckout(root) {
  try {
    const top = git(root, ['rev-parse', '--show-toplevel']).toString().trim(), origin = git(root, ['config', '--get', 'remote.origin.url']).toString().trim();
    const name = repositoryKey(origin);
    return name.includes('/') && !path.isAbsolute(origin) && !/^(?:file:|\.)/.test(origin) ? { [name]: path.resolve(top) } : {};
  } catch { return {}; }
}

/** Where this machine keeps each repository: an explicit map, ROBOS_GRAPH_SOURCES, or sources.local.json in the workspace. */
function loadCheckouts(root, explicit) {
  if (explicit) return explicit;
  const file = process.env.ROBOS_GRAPH_SOURCES || path.join(root, SOURCES_FILE);
  if (!fs.existsSync(file)) return {};
  const map = JSON.parse(fs.readFileSync(file, 'utf8'));
  if (!map || typeof map !== 'object' || Array.isArray(map) || Object.values(map).some(p => typeof p !== 'string' || !path.isAbsolute(p))) throw new Error(`${file} must map repository IDs to absolute checkout paths`);
  return map;
}

// No hooks, network, prompts or user configuration, as in the source extractor.
function git(root, args, input) {
  return execFileSync('git', ['--no-optional-locks', '-c', 'core.fsmonitor=false', '-c', 'core.hooksPath=/dev/null', '-C', root, ...args], {
    input, maxBuffer: 1024 * 1024 * 1024, stdio: ['pipe', 'pipe', 'pipe'],
    env: { PATH: process.env.PATH, GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: '/dev/null', GIT_TERMINAL_PROMPT: '0', GIT_NO_LAZY_FETCH: '1', LC_ALL: 'C' },
  });
}

/** Reads many `revision:path` objects with one git process per batch. */
function readObjects(root, names) {
  const found = new Map();
  for (let at = 0; at < names.length; at += BATCH) {
    const batch = names.slice(at, at + BATCH);
    const out = git(root, ['cat-file', '--batch'], batch.join('\n') + '\n');
    let p = 0;
    for (const name of batch) {
      const end = out.indexOf(10, p), header = out.toString('utf8', p, end);
      p = end + 1;
      const object = header.match(/^[0-9a-f]+ (\w+) (\d+)$/);
      if (!object) { found.set(name, null); continue; }
      const size = Number(object[2]);
      found.set(name, object[1] === 'blob' ? out.subarray(p, p + size) : null);
      p += size + 1;
    }
  }
  return found;
}

function readWorkingFile(root, file) {
  try {
    const absolute = path.join(root, file), stat = fs.lstatSync(absolute);
    if (!stat.isFile() || stat.size > MAX_BYTES || !fs.realpathSync(absolute).startsWith(fs.realpathSync(root) + path.sep)) return null;
    return fs.readFileSync(absolute);
  } catch { return null; }
}

/**
 * @param {{id: string, evidence: object}[]} citations
 * @param {Record<string, string>} checkouts repository ID -> absolute checkout path
 * @param {{accepted?: boolean}} [options] accepted: these were checked when they were added. A rebase or a
 *   squash can drop the commit they name, so the same bytes in the checkout are enough.
 * @returns {{checked: number, confirmed: number, wrong: object[], unverified: object[]}}
 *   wrong: the source says otherwise. unverified: there is no source here to compare with.
 */
function checkCitations(citations, checkouts = {}, { accepted = false } = {}) {
  const wrong = [], unverified = [], groups = new Map();
  let confirmed = 0;
  const report = (list, { id, evidence: e }, reason) => list.push({ id, repository: String(e.repository), path: String(e.path), line: e.line, reason });
  for (const c of citations) {
    const { repository, path: file } = c.evidence;
    // Malformed records are reported by the structural check.
    if (typeof repository !== 'string' || typeof file !== 'string' || /[\r\n\0]/.test(file) || file.split(/[\\/]/).includes('..') || path.isAbsolute(file)) { report(wrong, c, 'malformed citation'); continue; }
    if (!checkoutOf(checkouts, repository)) { report(unverified, c, `no checkout of ${repository} is configured (kgraph sources)`); continue; }
    if (!groups.has(repository)) groups.set(repository, []);
    groups.get(repository).push(c);
  }
  for (const [repository, list] of groups) {
    const root = checkoutOf(checkouts, repository);
    try { git(root, ['rev-parse', '--git-dir']); } catch { for (const c of list) report(unverified, c, `the checkout of ${repository} is missing or is not a Git repository`); continue; }
    const pinned = list.filter(c => c.evidence.revision !== undefined && (c.evidence.workingTreeStatus ?? 'clean') === 'clean');
    const revisions = [...new Set(pinned.map(c => c.evidence.revision))].filter(r => /^[0-9a-f]{7,64}$/i.test(r));
    const commits = new Set();
    if (revisions.length) {
      const lines = git(root, ['cat-file', '--batch-check=%(objecttype)'], revisions.join('\n') + '\n').toString('utf8').split('\n');
      revisions.forEach((r, i) => { if (lines[i] === 'commit') commits.add(r); });
    }
    const shallow = () => git(root, ['rev-parse', '--is-shallow-repository']).toString().trim() === 'true';
    const name = e => `${e.revision}:${e.path.replace(/^\.\//, '')}`;
    const objects = readObjects(root, [...new Set(pinned.filter(c => commits.has(c.evidence.revision)).map(c => name(c.evidence)))]);
    // Filters such as Git LFS make an unmodified checkout differ from the commit in other ways.
    const sameInCheckout = e => {
      try { if (git(root, ['rev-parse', 'HEAD']).toString().trim() !== e.revision) return false; git(root, ['diff', '--quiet', 'HEAD', '--', `:(literal)${e.path}`]); } catch { return false; }
      const bytes = readWorkingFile(root, e.path);
      return !!bytes && digest(bytes) === String(e.sha256).toLowerCase() && e.line <= lineCount(bytes);
    };
    for (const c of list) {
      const e = c.evidence, fromCommit = pinned.includes(c);
      if (fromCommit && !commits.has(e.revision)) {
        const now = accepted && readWorkingFile(root, e.path);
        if (now && [digest(now), digest(withCRLF(now))].includes(String(e.sha256).toLowerCase()) && e.line <= lineCount(now)) confirmed++;
        else report(shallow() ? unverified : wrong, c, `commit ${String(e.revision).slice(0, 12)} is not in ${repository}`);
        continue;
      }
      const bytes = fromCommit ? objects.get(name(e)) : readWorkingFile(root, e.path);
      if (!bytes) { report(wrong, c, fromCommit ? `no such file in commit ${e.revision.slice(0, 12)}` : 'no such file in the checkout'); continue; }
      // A checkout may convert line endings, and the extractor hashes the bytes it reads there.
      if (e.sha256 !== undefined && ![digest(bytes), digest(withCRLF(bytes))].includes(String(e.sha256).toLowerCase())) {
        if (fromCommit && sameInCheckout(e)) confirmed++; else report(wrong, c, 'the file does not have this hash');
        continue;
      }
      if (!Number.isInteger(e.line) || e.line < 1 || e.line > lineCount(bytes)) { report(wrong, c, `the file has no line ${e.line}`); continue; }
      confirmed++;
    }
  }
  return { checked: citations.length, confirmed, wrong, unverified };
}

module.exports = { checkCitations, citationsOf, newCitations, loadCheckouts, ownCheckout, git, readObjects, SOURCES_FILE };
