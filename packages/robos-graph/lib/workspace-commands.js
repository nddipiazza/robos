'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { GraphWorkspace, hash, serialize, validateDocument, diffNodes } = require('./graph-workspace');

const COMMANDS = new Set(['init', 'inspect', 'propose', 'apply', 'recover', 'context', 'verify', 'sources', 'compact']);
const EDITS = new Map([['insert', 'add'], ['add', 'add'], ['create', 'add'], ['update', 'update'], ['patch', 'update'], ['edit', 'update'], ['delete', 'remove'], ['remove', 'remove'], ['rm', 'remove'], ['del', 'remove']]);

const readJSON = file => {
  if (typeof file !== 'string') throw new Error('A JSON file path is required');
  return JSON.parse(fs.readFileSync(file, 'utf8'));
};
function openWorkspace(flags, fallback) {
  const checkouts = flags.sources ? readJSON(flags.sources) : undefined;
  if (checkouts && (typeof checkouts !== 'object' || Array.isArray(checkouts) || Object.values(checkouts).some(p => typeof p !== 'string' || !path.isAbsolute(p)))) throw new Error('--sources must name a JSON file that maps repository IDs to absolute checkout paths');
  return new GraphWorkspace(flags['graph-root'] || process.env.ROBOS_GRAPH_ROOT || fallback, { checkouts });
}

function workspaceCommand(command, flags) {
  const workspace = openWorkspace(flags);
  let result;
  if (command === 'init') {
    if (fs.existsSync(workspace.file)) throw new Error('Graph already exists; use propose to change it');
    result = workspace.apply(workspace.propose({ mode: 'replace', document: workspace.empty(flags.title || 'Workspace Knowledge Graph') }));
  } else if (command === 'inspect') {
    const doc = workspace.read();
    const packages = {};
    for (const node of doc['robos:nodes']) packages[node['robos:package']] = (packages[node['robos:package']] || 0) + 1;
    result = { title: doc['dcterms:title'], revision: hash(doc), nodes: doc['robos:nodes'].length, packages, validation: validateDocument(doc, { requireEvidence: !!flags['require-evidence'] }) };
  } else if (command === 'propose') {
    const input = readJSON(flags.file);
    result = workspace.propose({ mode: flags.mode || (input.edits ? 'refine' : 'import'), document: input.document || input, edits: input.edits, prompt: flags.prompt || input.prompt || '', requireEvidence: !!flags['require-evidence'], allowUnverified: !!flags['allow-unverified'] });
  } else if (command === 'apply') result = workspace.apply(readJSON(flags.file));
  else if (command === 'recover') result = workspace.recover();
  else if (command === 'compact') result = workspace.compact();
  else if (command === 'sources') {
    if (flags.file) workspace.rememberCheckouts(openWorkspace({ ...flags, sources: flags.file }).explicitCheckouts);
    result = { sources: workspace.checkouts() };
  } else if (command === 'verify') {
    result = workspace.verify();
    if (result.wrong.length || result.unverified.length) process.exitCode = 1;
  } else if (command === 'context') {
    const { WorkspaceReview } = require('./workspace-review');
    result = new WorkspaceReview(workspace.root).context({ prompt: flags.prompt || '', query: flags.query || '', packageId: flags.package, nodeId: flags.id, limit: Number(flags.limit || 40) });
  } else if (command === 'diff') result = diffNodes(workspace.read()['robos:nodes'], readJSON(flags.file)['robos:nodes']);
  else throw new Error(`Unsupported workspace command: ${command}`);
  if (flags.output) fs.writeFileSync(flags.output, serialize(result));
  else console.log(serialize(result));
  if (result.validation && !result.validation.conforms) process.exitCode = 1;
  return result;
}

const parse = (value, what) => { try { return JSON.parse(value); } catch { throw new Error(`${what} is not valid JSON`); } };
function editsFor(op, args, flags, workspace) {
  const body = flags.file ? readJSON(flags.file) : null;
  if (op === 'add') {
    const node = body || (args[0] ? parse(args[0], 'The node') : flags.id && flags.type && flags.title ? {
      '@id': flags.id, '@type': [flags.type.includes(':') ? flags.type : `robos:${flags.type}`], 'dcterms:title': flags.title,
      ...(flags.description || flags.desc ? { 'dcterms:description': flags.description || flags.desc } : {}), ...(flags.package ? { 'robos:package': flags.package } : {}),
    } : null);
    if (!node || typeof node !== 'object' || Array.isArray(node)) throw new Error('Give the node as JSON, with --file <path>, or with --id, --type and --title');
    return [{ op, node }];
  }
  const id = args[0] || flags.id;
  if (!id) throw new Error('A node ID is required');
  if (op === 'update') {
    let set = body || (args[1] ? parse(args[1], 'The change') : null);
    if (!set && typeof flags.set === 'string') {
      const at = flags.set.indexOf('=');
      if (at < 1) throw new Error('--set takes <property>=<value>');
      set = { [flags.set.slice(0, at).trim()]: flags.set.slice(at + 1).trim() };
    }
    if (!set || typeof set !== 'object' || Array.isArray(set) || !Object.keys(set).length) throw new Error('Say what to change with --set <property>=<value>, --file <path>, or JSON');
    return [{ op, id, set }];
  }
  const edits = [], refers = v => v === id || v?.['@id'] === id;
  if (flags.cascade) for (const node of workspace.read()['robos:nodes']) {
    if (node['@id'] === id) continue;
    const set = {}, unset = [];
    const put = (key, values) => values.length ? set[key] = values : unset.push(key);
    for (const [key, value] of Object.entries(node)) {
      if (key.startsWith('@') || key === 'robos:evidence') continue;
      if (key === 'robos:relationshipEvidence') { if ([].concat(value).some(r => refers(r?.target))) put(key, value.filter(r => !refers(r?.target))); } else if (Array.isArray(value) ? value.some(refers) : refers(value)) put(key, Array.isArray(value) ? value.filter(v => !refers(v)) : []);
    }
    if (Object.keys(set).length || unset.length) edits.push({ op: 'update', id: node['@id'], set, unset });
  }
  return [...edits, { op, id }];
}

/** insert, update and delete: they prepare a proposal. Only `apply` changes the graph. */
function editCommand(command, args, flags) {
  const op = EDITS.get(command), workspace = openWorkspace(flags, os.homedir());
  // Removing a reference states nothing new, so a cascade needs no evidence of its own.
  const proposal = workspace.propose({ mode: 'refine', edits: editsFor(op, args, flags, workspace), prompt: flags.prompt || `kgraph ${command}`, ...(op === 'remove' ? {} : { requireEvidence: !flags['allow-uncited'], evidenceScope: 'edited' }), allowUnverified: !!flags['allow-unverified'] });
  const { validation, delta } = proposal, file = flags.output ? path.resolve(flags.output) : null;
  const saved = validation.conforms ? file ? (fs.writeFileSync(file, serialize(proposal)), file) : workspace.saveDraft(proposal) : null;
  const cli = path.relative(process.cwd(), path.resolve(__dirname, '../bin/kgraph-cli.js'));
  const next = saved ? `node "${cli}" apply --graph-root "${workspace.root}" --file "${saved}"${flags.sources ? ` --sources "${path.resolve(flags.sources)}"` : ''}` : null;
  if (flags.json) console.log(JSON.stringify({ applied: false, proposalId: proposal.id, proposal: saved, next, delta, validation }, null, 2));
  else {
    for (const n of delta.added) console.log(`+ ${n['@id']}  ${n['dcterms:title'] || ''}`);
    for (const n of delta.removed) console.log(`- ${n['@id']}  ${n['dcterms:title'] || ''}`);
    for (const c of delta.changed) for (const p of c.properties) console.log(`~ ${c.id}  ${p.property}: ${JSON.stringify(p.before) ?? 'nothing'} -> ${JSON.stringify(p.after) ?? 'nothing'}`);
    if (saved) console.log(`\nThe graph has not changed. To accept this change:\n  ${next}`);
    else for (const e of validation.errors) console.error(`Error: ${e}`);
  }
  if (!saved) process.exitCode = 1;
  return proposal;
}

const title = n => `${n['dcterms:title'] || n['@id']}  ${n['@id']}`;
function branchDiffCommand(branch, flags) {
  const { diffGitGraph } = require('./git-graph');
  const result = diffGitGraph({ graphRoot: flags['graph-root'] || process.env.ROBOS_GRAPH_ROOT || process.cwd(), branch: branch || (typeof flags.target === 'string' ? flags.target : undefined), base: typeof flags.base === 'string' ? flags.base : undefined });
  const { diff, blastRadius } = result;
  if (flags.json) { const { unchangedNodes, ...rest } = diff; console.log(JSON.stringify({ ...result, diff: rest }, null, 2)); return result; }
  console.log(`\nGraph changes from ${result.baseBranch} (${result.baseCommit.slice(0, 10)}) to ${result.targetBranch}${result.targetCommit ? ` (${result.targetCommit.slice(0, 10)})` : ''}:`);
  console.log(`  Added Nodes:    ${diff.addedNodes.length}\n  Modified Nodes: ${diff.modifiedNodes.length}\n  Removed Nodes:  ${diff.removedNodes.length}`);
  for (const n of diff.addedNodes) console.log(`  + ${title(n)}`);
  for (const m of diff.modifiedNodes) console.log(`  ~ ${title(m.node)}  (${m.changes.map(c => c.property).join(', ')})`);
  for (const n of diff.removedNodes) console.log(`  - ${title(n)}`);
  if (diff.breakingChanges.length) console.log(`\n  Breaking changes (${diff.breakingChanges.length}):`);
  for (const b of diff.breakingChanges) console.log(`    - ${b.nodeId}: ${b.reason}`);
  if (blastRadius.impactedServices.length) console.log(`\n  Services to check: ${blastRadius.impactedServices.join(', ')}`);
  return result;
}

module.exports = { workspaceCommand, editCommand, branchDiffCommand, COMMANDS, EDITS };
