'use strict';

// Reads the graph as a Git commit holds it, so two versions of it can be compared.
const fs = require('node:fs');
const path = require('node:path');
const { git, readObjects } = require('./citation-check');
const { GraphWorkspace, normalize, hash } = require('./graph-workspace');
const { GraphDiffEngine } = require('./graph-diff');
const { BlastRadiusAnalyzer } = require('./blast-radius');

const text = (root, ...args) => git(root, args).toString('utf8').trim();
function commitOf(root, name) {
  if (typeof name !== 'string' || !name || name.startsWith('-')) throw new Error(`Not a branch or commit: ${name}`);
  for (const candidate of [name, `origin/${name}`]) {
    try { return text(root, 'rev-parse', '--verify', '--quiet', '--end-of-options', `${candidate}^{commit}`); } catch { /* Try the remote's copy. */ }
  }
  throw new Error(`There is no branch or commit named ${name} in ${root}`);
}

function graphAt(root, folder, commit) {
  const files = git(root, ['ls-tree', '-r', '-z', '--name-only', '--full-tree', commit, '--', ...(folder ? [`:(literal)${folder}`] : [])]).toString('utf8').split('\0');
  const inside = f => folder ? f.slice(folder.length + 1) : f;
  const packages = files.filter(f => /^kgraphs\/[^/]+\/package\.jsonld$/.test(inside(f)));
  const wanted = packages.length ? packages : files.filter(f => inside(f) === 'knowledge-graph.jsonld');
  if (!wanted.length) return null;
  const objects = readObjects(root, wanted.map(f => `${commit}:${f}`));
  return normalize({ 'robos:nodes': wanted.flatMap(f => JSON.parse(objects.get(`${commit}:${f}`).toString('utf8'))['robos:nodes'] || []) });
}

/**
 * Compares the graph on a branch, or the one on disk, with the base it started from.
 * @param {{graphRoot: string, branch?: string, base?: string}} options
 */
function diffGitGraph({ graphRoot, branch, base = 'main' }) {
  const workspace = new GraphWorkspace(graphRoot);
  if (!fs.existsSync(workspace.root)) throw new Error(`There is no graph in ${workspace.root}`);
  let root;
  try { root = text(workspace.root, 'rev-parse', '--show-toplevel'); } catch { throw new Error(`${workspace.root} is not in a Git repository, so there are no branches to compare`); }
  const folder = text(workspace.root, 'rev-parse', '--show-prefix').replace(/\/$/, '');
  const baseCommit = commitOf(root, base), targetCommit = commitOf(root, branch || 'HEAD');
  let from;
  // Start where the branch left the base: later changes on the base are not this branch's removals.
  try { from = text(root, 'merge-base', baseCommit, targetCommit); } catch { throw new Error(`${branch || 'HEAD'} and ${base} have no common commit`); }
  const empty = { 'robos:nodes': [] }, before = graphAt(root, folder, from);
  const after = branch ? graphAt(root, folder, targetCommit) : workspace.read();
  if (!before && !after) throw new Error(`Neither side has a graph in ${folder || '.'}`);
  const diff = new GraphDiffEngine().diffGraphs(before || empty, after || empty);
  return {
    baseBranch: base, targetBranch: branch || 'files on disk', baseCommit: from, targetCommit: branch ? targetCommit : null,
    baseRevision: hash(before || empty), targetRevision: hash(after || empty),
    diff, blastRadius: new BlastRadiusAnalyzer().analyzeImpact(diff, after || empty, before || empty),
  };
}

module.exports = { diffGitGraph };
