'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const { GraphWorkspace, serialize } = require('../../../robos-graph/lib/graph-workspace');
const { extractSources } = require('../../../robos-graph/lib/source-extractor');

const CLI = path.resolve(__dirname, '../../../robos-graph/bin/kgraph-cli.js');
const sha = text => createHash('sha256').update(text).digest('hex');
const git = (root, ...args) => execFileSync('git', ['-C', root, '-c', 'commit.gpgsign=false', '-c', 'core.autocrlf=false', '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.test', ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
const save = (root, files) => { for (const [file, text] of Object.entries(files)) { fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true }); fs.writeFileSync(path.join(root, file), text); } };
const commit = (root, files, message = 'Change') => { save(root, files); git(root, 'add', '--all'); git(root, 'commit', '-m', message); return git(root, 'rev-parse', 'HEAD'); };

const MAIN = 'package main\n\nfunc main() {}\n';
function setup(t, files = { 'api/main.go': MAIN, 'README.md': '# App\n' }) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'trusted-graph-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const app = path.join(dir, 'app'), root = path.join(dir, 'graph');
  fs.mkdirSync(app); fs.mkdirSync(root);
  git(app, 'init', '--initial-branch=main');
  const revision = commit(app, files, 'First');
  const ws = new GraphWorkspace(root, { checkouts: { app } });
  const scan = () => extractSources({ namespace: 'demo', title: 'Demo', sources: [{ id: 'app' }] }, { app }).document;
  const kgraph = (...args) => {
    const r = spawnSync(process.execPath, [CLI, ...args], { encoding: 'utf8', cwd: dir, env: { ...process.env, HOME: dir, USERPROFILE: dir, ROBOS_GRAPH_ROOT: '', ROBOS_GRAPH_SOURCES: '' } });
    return { status: r.status, out: r.stdout + r.stderr, stdout: r.stdout };
  };
  return { dir, app, root, ws, revision, scan, kgraph };
}
const service = (evidence, id = 'urn:demo:project:api') => ({ '@id': id, '@type': ['robos:Project'], 'dcterms:title': 'API', 'robos:package': 'organization', 'robos:status': 'active', ...(evidence ? { 'robos:evidence': [evidence] } : {}) });
const add = (ws, evidence, options = {}) => ws.propose({ mode: 'refine', edits: [{ op: 'add', node: service(evidence) }], requireEvidence: true, ...options });
const ids = ws => ws.read()['robos:nodes'].map(n => n['@id']);

// ── Citations ────────────────────────────────────────────────────────────────

test('a citation must match the commit, file, line and hash it names', t => {
  const { ws, revision } = setup(t);
  const good = { repository: 'app', path: 'api/main.go', line: 3, revision, sha256: sha(MAIN) };
  assert.deepEqual(add(ws, good).citations, { checked: 1, confirmed: 1, wrong: [], unverified: [] });
  for (const [change, reason] of [
    [{ path: 'api/ghost.go' }, /no such file/],
    [{ revision: 'deadbeef' }, /commit deadbeef is not in app/],
    [{ sha256: '0'.repeat(64) }, /does not have this hash/],
    [{ line: 99 }, /has no line 99/],
    [{ revision: undefined, path: 'api/ghost.go' }, /no such file/],
  ]) {
    const proposal = add(ws, { ...good, ...change });
    assert.equal(proposal.validation.conforms, false, JSON.stringify(change));
    assert.match(proposal.validation.errors.join(), reason);
    assert.throws(() => ws.apply(proposal), /wrong citation/);
    assert.throws(() => ws.apply(add(ws, { ...good, ...change }, { requireEvidence: false })), /wrong citation/, 'a citation that is known to be wrong is refused without the strict check too');
  }
  assert.deepEqual(ids(ws), []);
  assert.equal(ws.apply(add(ws, good)).changed, true);
});

test('the citation behind a relationship is checked as well', t => {
  const { ws, revision } = setup(t);
  const good = { repository: 'app', path: 'README.md', line: 1, revision, sha256: sha('# App\n') };
  const from = { ...service(good), 'robos:dependsOn': { '@id': 'urn:demo:project:db' }, 'robos:relationshipEvidence': [{ predicate: 'robos:dependsOn', target: { '@id': 'urn:demo:project:db' }, evidence: [{ ...good, path: 'nowhere.md' }] }] };
  const proposal = ws.propose({ mode: 'refine', requireEvidence: true, edits: [{ op: 'add', node: service(good, 'urn:demo:project:db') }, { op: 'add', node: from }] });
  assert.match(proposal.validation.errors.join(), /nowhere\.md/);
});

test('without a checkout a citation is unverified: refused by default, kept only on request', t => {
  const { ws, root } = setup(t);
  const evidence = { repository: 'elsewhere', path: 'a.md', line: 1 };
  const refused = add(ws, evidence);
  assert.match(refused.validation.errors.join(), /unverified citation.*no checkout of elsewhere/);
  assert.throws(() => ws.apply(refused), /unverified citation/);
  const allowed = add(ws, evidence, { allowUnverified: true });
  assert.equal(allowed.validation.conforms, true);
  assert.match(allowed.validation.warnings.join(), /unverified citation/);
  ws.apply(allowed);
  const record = JSON.parse(fs.readFileSync(path.join(root, '.robos/revisions', `${allowed.id}.json`)));
  assert.equal(record.citations.unverified.length, 1, 'the revision says what was not checked');
  assert.equal(ws.verify().unverified.length, 1);
});

test('a source that changes between review and apply is caught, and proposals cannot claim a check', t => {
  const { ws, app } = setup(t);
  const text = '# App\n\nEdited\n';
  save(app, { 'README.md': text });
  const proposal = add(ws, { repository: 'app', path: 'README.md', line: 3, sha256: sha(text), workingTreeStatus: ' M' });
  assert.equal(proposal.validation.conforms, true);
  save(app, { 'README.md': '# App\n' });
  assert.throws(() => ws.apply(proposal), /wrong citation/);
  const { hash } = require('../../../robos-graph/lib/graph-workspace');
  const { id, ...forged } = add(ws, { repository: 'app', path: 'ghost', line: 1 });
  forged.citations = { checked: 1, confirmed: 1, wrong: [], unverified: [] };
  forged.validation = { ...forged.validation, conforms: true, errors: [] };
  assert.throws(() => ws.apply({ ...forged, id: hash(forged) }), /wrong citation/);
});

test('recovery finishes an accepted write even when the sources are gone', t => {
  const { ws, app, root, revision } = setup(t);
  const proposal = add(ws, { repository: 'app', path: 'README.md', line: 1, revision, sha256: sha('# App\n') });
  ws.finish = () => { throw new Error('stopped'); };
  assert.throws(() => ws.apply(proposal), /stopped/);
  fs.rmSync(app, { recursive: true, force: true });
  const fresh = new GraphWorkspace(root);
  assert.equal(fresh.recover().recovered, true);
  assert.equal(ids(fresh).length, 1);
});

test('verify finds citations that the source has left behind, and survives a rewritten history', t => {
  const { ws, app, root, kgraph } = setup(t);
  ws.apply(ws.propose({ document: scanOf(app), requireEvidence: true }));
  ws.rememberCheckouts({ app });
  assert.equal(kgraph('verify', '--graph-root', root).status, 0);
  git(app, 'checkout', '--orphan', 'squashed');
  git(app, 'commit', '-m', 'Squashed');
  git(app, 'branch', '-D', 'main');
  git(app, 'reflog', 'expire', '--expire=now', '--all');
  git(app, 'gc', '--prune=now', '--quiet');
  assert.equal(ws.verify().wrong.length, 0, 'the same bytes are still there');
  commit(app, { 'README.md': '# Something else\n' });
  const result = kgraph('verify', '--graph-root', root);
  assert.equal(result.status, 1);
  assert.match(result.out, /README\.md/);
});
const scanOf = app => extractSources({ namespace: 'demo', title: 'Demo', sources: [{ id: 'app' }] }, { app }).document;

// ── Reviewed edits ───────────────────────────────────────────────────────────

test('insert, update and delete write a proposal; only apply changes the graph', t => {
  const { ws, app, root, dir, revision, kgraph } = setup(t);
  ws.apply(ws.propose({ document: scanOf(app), requireEvidence: true }));
  ws.rememberCheckouts({ app });
  const g = ['--graph-root', root], file = path.join(dir, 'node.json'), before = serialize(ws.read());
  const good = service({ repository: 'app', path: 'README.md', line: 1, revision, sha256: sha('# App\n') });
  const accept = args => {
    const r = kgraph(...args, ...g, '--json'), { proposal, applied } = JSON.parse(r.stdout);
    assert.equal(r.status, 0, r.out);
    assert.equal(applied, false);
    return () => assert.equal(kgraph('apply', ...g, '--file', proposal).status, 0);
  };
  fs.writeFileSync(file, JSON.stringify(service()));
  const uncited = kgraph('insert', '--file', file, ...g);
  assert.equal(uncited.status, 1);
  assert.match(uncited.out, /missing evidence/);
  fs.writeFileSync(file, JSON.stringify(good));
  const insert = accept(['insert', '--file', file]);
  assert.equal(serialize(ws.read()), before, 'insert alone changes nothing');
  insert();
  assert.ok(ids(ws).includes(good['@id']));
  assert.equal(fs.readdirSync(path.join(ws.root, 'proposals')).length, 0, 'an applied draft is cleared');

  const update = accept(['update', good['@id'], '--set', 'dcterms:title=Orders API']);
  assert.equal(ws.read()['robos:nodes'].find(n => n['@id'] === good['@id'])['dcterms:title'], 'API');
  update();
  assert.equal(ws.read()['robos:nodes'].find(n => n['@id'] === good['@id'])['dcterms:title'], 'Orders API');

  const remove = accept(['delete', good['@id']]);
  assert.ok(ids(ws).includes(good['@id']));
  remove();
  assert.ok(!ids(ws).includes(good['@id']));
  assert.match(kgraph('update', 'urn:demo:project:none', '--set', 'a=b', ...g).out, /Unknown node/);
});

test('delete refuses to leave broken links unless the cascade is part of the proposal', t => {
  const { ws, root, kgraph, revision } = setup(t);
  const evidence = { repository: 'app', path: 'README.md', line: 1, revision, sha256: sha('# App\n') };
  const db = service(evidence, 'urn:demo:project:db'), api = { ...service(evidence), 'robos:dependsOn': [{ '@id': db['@id'] }] };
  ws.apply(ws.propose({ mode: 'replace', document: { ...ws.empty(), 'robos:nodes': [db, api] } }));
  const alone = kgraph('delete', db['@id'], '--graph-root', root);
  assert.equal(alone.status, 1);
  assert.match(alone.out, /unresolved/);
  const both = JSON.parse(kgraph('delete', db['@id'], '--cascade', '--graph-root', root, '--json').stdout);
  assert.equal(both.delta.changed[0].id, api['@id']);
  ws.apply(JSON.parse(fs.readFileSync(both.proposal)));
  assert.deepEqual(ids(ws), [api['@id']]);
});

test('a node accepted without evidence does not block later strict imports, and stays visible', t => {
  const { ws, app } = setup(t);
  ws.apply(ws.propose({ document: scanOf(app), requireEvidence: true }));
  ws.apply(ws.propose({ mode: 'refine', edits: [{ op: 'add', node: service() }] }));
  const proposal = ws.propose({ document: scanOf(app), requireEvidence: true });
  assert.equal(proposal.validation.conforms, true);
  assert.match(proposal.validation.warnings.join(), /urn:demo:project:api: accepted earlier without evidence/);
  const invented = scanOf(app);
  delete invented['robos:nodes'][0]['robos:evidence'];
  assert.match(ws.propose({ document: invented, requireEvidence: true }).validation.errors.join(), /missing evidence/);
});

test('an edit is not blamed for problems the graph already had, but still for its own', t => {
  const { ws, root, kgraph } = setup(t);
  const broken = { ...service(), 'robos:dependsOn': [{ '@id': 'urn:demo:project:gone' }] }, other = service(null, 'urn:demo:project:web');
  ws.apply(ws.propose({ mode: 'replace', document: { ...ws.empty(), 'robos:nodes': [other] } }));
  // A graph from before these checks, such as the built-in sample, holds links that lead nowhere.
  for (const file of ['kgraphs/organization/package.jsonld', 'knowledge-graph.jsonld']) {
    const at = path.join(ws.root, file), doc = JSON.parse(fs.readFileSync(at));
    doc['robos:nodes'].unshift(broken);
    fs.writeFileSync(at, JSON.stringify(doc));
  }
  const edit = set => ws.propose({ mode: 'refine', edits: [{ op: 'update', id: other['@id'], set }] });
  const fine = edit({ 'dcterms:title': 'Web' });
  assert.equal(fine.validation.conforms, true, fine.validation.errors.join());
  assert.match(fine.validation.warnings.join(), /already in the graph: urn:demo:project:api: unresolved/);
  assert.equal(ws.apply(fine).changed, true);
  assert.match(edit({ 'robos:dependsOn': [{ '@id': 'urn:demo:project:nope' }] }).validation.errors.join(), /nope/);
  assert.equal(edit({ '@type': ['robos:Microservice'] }).validation.conforms, false, 'the shape of the edited node is still checked');
  assert.equal(kgraph('update', other['@id'], '--set', 'dcterms:title=Site', '--allow-uncited', '--graph-root', root).status, 0);
});

test('a repository is the same one however its address is written', t => {
  const { ws, app: source } = setup(t);
  const cite = repository => [{ id: 'x', evidence: { repository, path: 'README.md', line: 1 } }];
  const { checkCitations, ownCheckout } = require('../../../robos-graph/lib/citation-check');
  fs.writeFileSync(path.join(source, 'README.md'), 'x\n');
  for (const name of ['https://host.test/a/b', 'host.test/a/b', 'git@host.test:a/b.git', 'ssh://git@host.test/a/b.git', 'https://host.test/A/b.git/']) {
    assert.equal(checkCitations(cite(name), { 'https://host.test/a/b.git': source }).confirmed, 1, name);
  }
  assert.equal(checkCitations(cite('b'), { 'https://host.test/a/b': source }).unverified.length, 1, 'a short name is not enough to pick a repository');
  assert.equal(checkCitations(cite('host.test/a/b'), { 'https://host.test/a/b': source, 'ssh://host.test/a/b': ws.root }).unverified.length, 1, 'two checkouts for one address is a question, not a guess');
  git(source, 'remote', 'add', 'origin', 'https://someone:pw@host.test/a/b.git');
  assert.deepEqual(Object.keys(ownCheckout(source)), ['host.test/a/b'], 'no login is kept');
});

test('applying a change touches only the files and lines it changes', t => {
  const { ws } = setup(t);
  const nodes = ['a', 'b', 'c'].map(k => service(null, `urn:demo:project:${k}`)).concat({ ...service(null, 'urn:demo:project:z'), 'robos:package': 'devops' });
  ws.apply(ws.propose({ mode: 'replace', document: { ...ws.empty(), 'robos:nodes': nodes } }));
  const at = (...p) => path.join(ws.root, ...p), own = at('kgraphs/organization/package.jsonld'), other = at('kgraphs/devops/package.jsonld');
  // Someone keeps one file in another order and the other in another layout.
  const doc = JSON.parse(fs.readFileSync(own)); doc['robos:nodes'].reverse(); fs.writeFileSync(own, JSON.stringify(doc));
  const compact = JSON.stringify(JSON.parse(fs.readFileSync(other))); fs.writeFileSync(other, compact);
  const edit = ws.propose({ mode: 'refine', edits: [{ op: 'update', id: 'urn:demo:project:b', set: { 'dcterms:title': 'B' } }, { op: 'add', node: service(null, 'urn:demo:project:aa') }] });
  assert.equal(ws.apply(edit).changed, true);
  assert.equal(fs.readFileSync(other, 'utf8'), compact);
  assert.deepEqual(JSON.parse(fs.readFileSync(own))['robos:nodes'].map(n => n['@id'].split(':').pop()), ['c', 'b', 'a', 'aa']);
  assert.equal(ws.apply(ws.propose({ mode: 'replace', document: ws.read() })).changed, false, 'the order of a file is not a change');
});

// ── Comparing branches ───────────────────────────────────────────────────────

test('diff compares the graphs that two Git branches hold', t => {
  const { ws, root, revision, kgraph } = setup(t);
  const evidence = { repository: 'app', path: 'README.md', line: 1, revision, sha256: sha('# App\n') };
  const library = { ...service(evidence, 'urn:demo:library:x'), '@type': ['robos:DocumentationPage'], 'robos:slug': 'x', 'robos:docPath': 'README.md', 'robos:package': 'documentation' };
  const contract = { ...service(evidence, 'urn:demo:contract:orders'), '@type': ['robos:Contract'], 'robos:specFile': 'orders.proto', 'robos:protocol': 'protobuf', 'robos:package': 'services' };
  const user = { ...service(evidence), 'robos:consumesContract': [{ '@id': contract['@id'] }] };
  const put = nodes => { ws.apply(ws.propose({ mode: 'replace', document: { ...ws.empty(), 'robos:nodes': nodes } })); git(root, 'add', '--all'); git(root, 'commit', '-m', 'Graph'); };
  git(root, 'init', '--initial-branch=main');
  put([user, contract]);
  git(root, 'checkout', '-b', 'drop-contract');
  put([{ ...service(evidence), 'dcterms:title': 'Renamed' }]);
  git(root, 'checkout', 'main');
  put([user, contract, library]); // main moves on; that is not the branch's doing
  const diff = (...args) => kgraph('diff', ...args, '--graph-root', root);

  const result = JSON.parse(diff('drop-contract', '--json').stdout);
  assert.deepEqual(result.diff.removedNodes.map(n => n['@id']), [contract['@id']]);
  assert.deepEqual(result.diff.modifiedNodes.map(n => n.id || n.node['@id']), [user['@id']]);
  assert.deepEqual(result.diff.addedNodes, []);
  assert.deepEqual(result.diff.breakingChanges, [{ nodeId: contract['@id'], reason: 'contract removed' }]);
  assert.match(diff('drop-contract').out, /Removed Nodes:\s+1/);

  const unknown = diff('no-such-branch');
  assert.equal(unknown.status, 1);
  assert.match(unknown.out, /no branch or commit named no-such-branch/);
  assert.doesNotMatch(unknown.out, /Nodes:/);
  assert.equal(diff('drop-contract', '--base', 'nope').status, 1);

  assert.match(diff().out, /Modified Nodes: 0/);
  ws.apply(ws.propose({ mode: 'refine', edits: [{ op: 'update', id: user['@id'], set: { 'dcterms:title': 'Not committed' } }] }));
  assert.match(diff().out, /files on disk[\s\S]*Modified Nodes: 1/);
});

test('diff outside a Git repository fails instead of reporting no changes', t => {
  const { ws, root, kgraph } = setup(t);
  ws.apply(ws.propose({ mode: 'replace', document: ws.empty() }));
  const r = kgraph('diff', 'main', '--graph-root', root);
  assert.equal(r.status, 1);
  assert.match(r.out, /not in a Git repository/);
});

// ── Steady citations and small revisions ─────────────────────────────────────

test('a commit that leaves a file alone leaves its node alone', t => {
  const { ws, app } = setup(t, Object.fromEntries([['README.md', '# App\n'], ...Array.from({ length: 20 }, (_, i) => [`page${i}.md`, `# Page ${i}\n`])]));
  ws.apply(ws.propose({ document: scanOf(app), requireEvidence: true }));
  commit(app, { 'page3.md': '# Page 3, revised\n' });
  const proposal = ws.propose({ document: scanOf(app), requireEvidence: true });
  const touched = proposal.delta.changed.filter(c => !c.id.includes(':repo:'));
  assert.ok(touched.length > 0);
  assert.ok(touched.every(c => c.id.includes('page3.md')), touched.map(c => c.id).join());
  assert.equal(proposal.validation.conforms, true);
  ws.apply(proposal);
  const again = ws.propose({ document: scanOf(app), requireEvidence: true });
  assert.deepEqual(again.delta, { added: [], changed: [], removed: [] });
});

test('a revision keeps the request and the changes, not copies of the graph', t => {
  const { ws, app, root } = setup(t, Object.fromEntries(Array.from({ length: 60 }, (_, i) => [`page${i}.md`, `# Page ${i}\n`])));
  const first = ws.propose({ document: scanOf(app), requireEvidence: true });
  ws.apply(first);
  const sizes = [], before = ws.read()['robos:nodes'][0];
  for (const title of ['A', 'B', 'C']) {
    const p = ws.propose({ mode: 'refine', prompt: `Rename to ${title}`, edits: [{ op: 'update', id: before['@id'], set: { 'dcterms:title': title } }] });
    ws.apply(p);
    const file = path.join(root, '.robos/revisions', `${p.id}.json`), record = JSON.parse(fs.readFileSync(file));
    assert.equal(record.request.edits[0].set['dcterms:title'], title);
    assert.equal(record.delta.changed[0].properties[0].after, title);
    assert.equal(record.candidate, undefined);
    assert.equal(record.base, p.base);
    sizes.push(fs.statSync(file).size);
  }
  const graph = fs.statSync(path.join(root, '.robos/knowledge-graph.jsonld')).size;
  assert.ok(Math.max(...sizes) < graph / 10, `${sizes} against ${graph}`);

  const old = path.join(root, '.robos/revisions', `${first.id}.json`);
  fs.writeFileSync(old, serialize(first)); // as earlier versions saved it
  const { compacted, bytesFreed } = ws.compact();
  assert.equal(compacted, 1);
  assert.ok(bytesFreed > graph);
  assert.equal(JSON.parse(fs.readFileSync(old)).delta.added.length, first.delta.added.length);
  assert.equal(ws.compact().compacted, 0);
});
