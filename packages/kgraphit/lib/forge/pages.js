'use strict';
// Forge pages. Plain HTML from the server: no client script, so the content policy can forbid scripts outright.
const path = require('node:path');
const { diffFiles, changeLines, semver, bump } = require('../core/diff');
const { clauseText, kindOf } = require('../core/documents');
const { fingerprint } = require('../core/keys');
const { analyze, targetKey } = require('../build/targets');
const { headline } = require('../core/review');
const { origins } = require('../core/origin');
const { isReviewFile } = require('../core/review-shape');
const { panel } = require('./review-page');

class Html { constructor(s) { this.s = s; } toString() { return this.s; } }
const esc = v => String(v).replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`);
const put = v => (v instanceof Html ? v.s : Array.isArray(v) ? v.map(put).join('') : v === null || v === undefined || v === false ? '' : esc(v));
const html = (s, ...v) => new Html(s.reduce((out, part, i) => out + put(v[i - 1]) + part));

const short = h => (h ? h.slice(0, 10) : '—');
const ago = at => {
  const s = (Date.now() - Date.parse(at)) / 1000;
  for (const [n, u] of [[31536000, 'year'], [2592000, 'month'], [86400, 'day'], [3600, 'hour'], [60, 'minute']]) if (s >= n) { const k = Math.floor(s / n); return `${k} ${u}${k > 1 ? 's' : ''} ago`; }
  return 'just now';
};
const time = at => html`<time datetime="${at}" title="${at}">${ago(at)}</time>`;
const enc = p => p.split('/').map(encodeURIComponent).join('/');

function layout({ user, title, repo, tab, notice, body }) {
  const base = repo && `/${repo.owner}/${repo.name}`;
  const open = repo ? repo.proposals.filter(p => p.state === 'open').length : 0;
  const tabs = repo && [['contract', 'Contract', ''], ['graph', 'Graph', '/graph'], ['revisions', 'Revisions', '/revisions'], ['branches', 'Branches', '/branches'], ['proposals', `Proposals${open ? ` ${open}` : ''}`, '/proposals'],
    ...(repo.isOwner(user) ? [['settings', 'Settings', '/settings']] : [])];
  return html`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>${title}</title><link rel="icon" href="data:,"><link rel="stylesheet" href="/assets/forge.css"></head><body>
<header class="top"><a class="brand" href="/">kgforge</a><a href="/">Explore</a><span class="grow"></span>${user
    ? html`<a href="/new">New repository</a><a href="/user/settings">${user.login}</a><form method="post" action="/logout"><button class="plain">Sign out</button></form>` : html`<a href="/login">Sign in</a>`}</header>
${repo ? html`<div class="repo-head"><h1><a href="/${repo.owner}">${repo.owner}</a> / <a href="${base}">${repo.name}</a>${repo.meta.private ? html` <span class="tag">private</span>` : ''}</h1>
<nav aria-label="Repository">${tabs.map(([id, label, to]) => html`<a href="${base}${to}"${id === tab ? html` aria-current="page"` : ''}>${label}</a>`)}</nav></div>` : ''}
<main>${notice ? html`<p class="notice" role="alert">${notice}</p>` : ''}${body}</main></body></html>`.toString();
}

const proofBadge = p => (p.ok ? html`<span class="proof ok" title="Signed by ${p.by}: ${p.scenarios} scenarios passed">proven</span>` : html`<span class="proof" title="${p.reason}">not proven</span>`);

/** The little Markdown a README needs. */
function markdown(text) {
  const inline = t => new Html(esc(t).replace(/`([^`]+)`/g, '<code>$1</code>').replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>'));
  const out = []; let code = null;
  for (const block of text.split(/\n(?=```)|\n{2,}/)) {
    if (code !== null || block.startsWith('```')) {
      code = code === null ? block.replace(/^```.*\n?/, '') : `${code}\n\n${block}`;
      if (/\n?```\s*$/.test(code)) { out.push(html`<pre>${code.replace(/\n?```\s*$/, '')}</pre>`); code = null; }
      continue;
    }
    const h = block.match(/^(#{1,4}) (.+)$/);
    if (h) out.push(new Html(`<h${h[1].length + 1}>${inline(h[2])}</h${h[1].length + 1}>`));
    else if (/^[-*] /.test(block)) out.push(html`<ul>${block.split(/\n(?=[-*] )/).map(l => html`<li>${inline(l.slice(2))}</li>`)}</ul>`);
    else if (block.trim()) out.push(html`<p>${inline(block)}</p>`);
  }
  if (code !== null) out.push(html`<pre>${code}</pre>`);
  return out;
}

const FOLDERS = {
  domain: 'What exists: entities, their limits and their life cycles', contracts: 'What can be asked: typed interfaces and their HTTP addresses', behavior: 'What happens: the steps behind each operation',
  policy: 'What is allowed: the capabilities each module may use', wiring: 'What is connected: modules, skills and the app', ui: 'What people see: screens, theme and words', specs: 'What is promised: scenarios that must pass', reviews: 'What was checked: the review of each change',
};

function explore({ user, repos, owner }) {
  return html`<h1 class="page">${owner || 'Repositories'}</h1>${repos.length ? html`<ul class="list">${repos.map(r => {
    const head = r.refs.branches.main;
    return html`<li><div><a class="strong" href="/${r.owner}/${r.name}">${r.owner}/${r.name}</a><p>${r.meta.description || 'No description'}</p></div>${head ? html`<div class="side">${proofBadge(r.proof(head))} ${time(r.store.revision(head).at)}</div>` : html`<div class="side">empty</div>`}</li>`;
  })}</ul>` : html`<p>No repositories yet. ${user ? html`<a href="/new">Create the first one</a>` : html`<a href="/login">Sign in</a> to create one`}.</p>`}`;
}

/** Which revision last changed each file. */
function lastTouched(repo, tip) {
  const now = new Map(repo.store.get(repo.store.revision(tip).snapshot, 'snapshot').files.map(([f, , c]) => [f, JSON.stringify(c)]));
  const out = new Map(); let n = 0, newer = null;
  for (const r of repo.store.history(tip)) {
    if (n++ > 300) break;
    const files = new Map(repo.store.get(r.snapshot, 'snapshot').files.map(([f, , c]) => [f, JSON.stringify(c)]));
    for (const [f, c] of now) if (!out.get(f)?.done) { if (files.get(f) === c) out.set(f, { r }); else if (out.has(f)) out.get(f).done = true; }
    newer = r;
  }
  for (const f of now.keys()) if (!out.has(f)) out.set(f, { r: newer });
  return out;
}

function picker(repo, at, to) {
  const { branches, tags } = repo.refs;
  return html`<form class="picker" action="/${repo.owner}/${repo.name}${to || ''}"><label>Showing <select name="at">${[...Object.keys(branches), ...Object.keys(tags)].map(b => html`<option${b === at ? html` selected` : ''}>${b}</option>`)}${repo.refs.branches[at] || repo.refs.tags[at] ? '' : html`<option selected value="${at}">${short(at)}</option>`}</select></label><button>Go</button></form>`;
}

function contract({ repo, at, hash, origin }) {
  const base = `/${repo.owner}/${repo.name}`, url = origin + base;
  if (!hash) return html`<h2>This repository is empty</h2><p>Push a contract to it:</p><pre>kgraphit login ${origin}
kgraphit remote add origin ${url}
kgbuild test
kgraphit push</pre>`;
  const files = repo.files(hash), touched = lastTouched(repo, hash), r = repo.store.revision(hash), groups = {};
  for (const [f, d] of files) (groups[f.includes('/') ? f.split('/')[0] : ''] ||= []).push([f, d]);
  const readme = files.get('README.md'), pkg = files.get('package.jsonld')?.clauses[0].body;
  const row = ([f, d]) => html`<tr><td><a href="${base}/file/${enc(f)}?at=${at}">${f.includes('/') ? f.slice(f.indexOf('/') + 1) : f}</a></td><td class="dim">${d.kind === 'asset' ? 'image' : d.clauses.length > 1 ? `${d.clauses.length - 1} clause${d.clauses.length > 2 ? 's' : ''}` : ''}</td><td class="dim msg"><a href="${base}/revision/${touched.get(f).r.hash}">${touched.get(f).r.message.split('\n')[0]}</a></td><td class="dim">${time(touched.get(f).r.at)}</td></tr>`;
  return html`<div class="bar">${picker(repo, at)}<code class="clone">kgraphit clone ${url}</code></div>
<p class="latest"><strong>${r.author.name}</strong> <a href="${base}/revision/${hash}">${r.message.split('\n')[0]}</a> ${proofBadge(repo.proof(hash))} <span class="dim">${short(hash)}, ${time(r.at)}${pkg ? `, version ${pkg.version}` : ''}</span></p>
<table class="files">${Object.keys(FOLDERS).filter(g => groups[g]).map(g => html`<tbody><tr class="folder"><th scope="rowgroup" colspan="4">${g} <span>${FOLDERS[g]}</span></th></tr>${groups[g].map(row)}</tbody>`)}
${Object.keys(groups).filter(g => !FOLDERS[g]).map(g => html`<tbody><tr class="folder"><th scope="rowgroup" colspan="4">${g || 'repository'}</th></tr>${groups[g].map(row)}</tbody>`)}</table>
${readme ? html`<article class="readme">${markdown(readme.clauses[0].body.text)}</article>` : ''}`;
}

function file({ repo, at, hash, name }) {
  const doc = repo.files(hash).get(name), base = `/${repo.owner}/${repo.name}`;
  return html`<div class="bar"><h2>${name}</h2>${picker(repo, at, `/file/${enc(name)}`)}</div>${kindOf(name) === 'asset' ? html`<img class="asset" src="${base}/raw/${enc(name)}?at=${hash}" alt="${name}">`
    : doc.clauses.filter(c => !c.body.head).map(c => html`<section class="clause" id="${c.id}"><h3><a href="${base}/clause/${enc(c.id)}?at=${at}">${c.id}</a>${c.body['@type'] ? html` <span class="tag">${c.body['@type']}</span>` : ''}</h3><pre>${clauseText(c.body)}</pre></section>`)}`;
}

const MARK = { added: '+', removed: '−', changed: '~', moved: '›' };
const changes = list => (list.length ? list.map(c => html`<section class="clause change ${c.change}"><h3><span class="mark" aria-hidden="true">${MARK[c.change]}</span> ${c.id} <span class="dim">${c.change}, ${c.file}</span></h3><pre class="diff">${
  changeLines(c).map(([m, l]) => new Html(`<span class="${{ '+': 'add', '-': 'del', '@': 'at', ' ': 'ctx' }[m]}">${m === '@' ? '' : m} ${esc(l)}\n</span>`))}</pre></section>`) : html`<p>No clauses changed.</p>`);
const summary = list => ['added', 'changed', 'removed', 'moved'].map(k => [k, list.filter(c => c.change === k).length]).filter(([, n]) => n).map(([k, n]) => `${n} ${k}`).join(', ') || 'no clauses changed';

function revisionList(repo, rows) {
  const base = `/${repo.owner}/${repo.name}`;
  return html`<ul class="list">${rows.map(r => html`<li><div><a class="strong" href="${base}/revision/${r.hash}">${r.message.split('\n')[0]}</a><p>${r.author.name}, ${time(r.at)}</p></div><div class="side">${proofBadge(repo.proof(r.hash))} <code>${short(r.hash)}</code></div></li>`)}</ul>`;
}
const take = (iterable, n) => { const out = []; for (const x of iterable) { if (out.length >= n) break; out.push(x); } return out; };
const revisions = ({ repo, at, hash }) => html`<div class="bar"><h2>Revisions</h2>${picker(repo, at, '/revisions')}</div>${revisionList(repo, take(repo.store.history(hash), 100))}`;
function revision({ repo, hash }) {
  const r = repo.store.revision(hash), list = diffFiles(repo.files(r.parents[0]), repo.files(hash)), p = repo.proof(hash), base = `/${repo.owner}/${repo.name}`;
  return html`<h2>${r.message.split('\n')[0]}</h2><p>${r.message.split('\n').slice(1).join('\n').trim()}</p>
<dl class="facts"><div><dt>Author</dt><dd>${r.author.name}, ${time(r.at)}</dd></div><div><dt>Revision</dt><dd><code>${hash}</code></dd></div><div><dt>Graph</dt><dd><code>${p.graph}</code></dd></div>
<div><dt>Parents</dt><dd>${r.parents.length ? r.parents.map(x => html`<a href="${base}/revision/${x}"><code>${short(x)}</code></a> `) : 'none, this is the first'}</dd></div><div><dt>Proof</dt><dd>${proof(p)}</dd></div></dl><p>${summary(list)}</p>${changes(list)}`;
}
const proof = p => (p.ok ? html`${proofBadge(p)} ${p.scenarios} scenarios in ${p.specs.length} specs, signed by ${p.by} ${time(p.at)}` : html`${proofBadge(p)} ${p.reason}`);

const comesFrom = (list, base, at) => list.map(s => html`<li>${s.text} ${s.url ? html`<a href="${s.url}" rel="noreferrer nofollow">${s.url}</a>` : ''}${s.via.length ? html` <span class="dim">through ${s.via.map((v, i) => html`${i ? ', ' : ''}<a href="${base}/clause/${enc(v)}?at=${at}">${v}</a>`)}</span>` : ''}</li>`);
function clause({ repo, id, hash, at }) {
  const base = `/${repo.owner}/${repo.name}`, rows = []; let last, current = null;
  const find = h => { for (const [f, d] of repo.files(h)) for (const c of d.clauses) if (c.id === id) return { f, body: c.body, key: JSON.stringify(c.body) }; return null; };
  current = find(hash);
  const all = take(repo.store.history(hash), 300).map(r => [r, find(r.hash)]);
  all.forEach(([r, c], i) => { const older = all[i + 1]?.[1]; if (c?.key !== older?.key) rows.push(r); last = r; });
  if (!current && !last) return null;
  const from = current ? origins(repo.files(hash)).of(id) : [];
  return html`<h2>${id}</h2>${current ? html`<p class="dim">in <a href="${base}/file/${enc(current.f)}?at=${at}">${current.f}</a></p><pre>${clauseText(current.body)}</pre><h3>Where it comes from</h3>${from.length ? html`<ul>${comesFrom(from, base, at)}</ul>` : html`<p>It does not say.</p>`}` : html`<p>Not part of ${at}.</p>`}<h3>History of this clause</h3>${revisionList(repo, rows)}`;
}

function branches({ repo, user }) {
  const { branches: all, tags } = repo.refs, base = `/${repo.owner}/${repo.name}`, main = all.main;
  return html`<h2>Branches</h2><ul class="list">${Object.entries(all).map(([b, h]) => html`<li><div><a class="strong" href="${base}?at=${b}">${b}</a>${repo.meta.protected[b] ? html` <span class="tag">protected</span>` : ''}<p>${repo.store.revision(h).message.split('\n')[0]}, ${time(repo.store.revision(h).at)}</p></div>
<div class="side">${proofBadge(repo.proof(h))}${repo.canWrite(user) && b !== 'main' && main && !repo.store.isAncestor(h, main) ? html` <a class="button" href="${base}/proposals/new?source=${encodeURIComponent(b)}">Propose</a>` : ''}</div></li>`)}</ul>
<h2>Versions</h2>${Object.keys(tags).length ? html`<ul class="list">${Object.entries(tags).reverse().map(([t, h]) => html`<li><div><a class="strong" href="${base}?at=${t}">${t}</a><p>${time(repo.store.revision(h).at)}</p></div><div class="side">${proofBadge(repo.proof(h))}</div></li>`)}</ul>` : html`<p>No versions yet. Tag one with <code>kgraphit tag v1.0.0</code> and <code>kgraphit push --tags</code>.</p>`}`;
}

function proposals({ repo, user, state }) {
  const base = `/${repo.owner}/${repo.name}`, list = repo.proposals.filter(p => (state === 'open') === (p.state === 'open')).reverse();
  return html`<div class="bar"><h2>Proposals</h2><nav class="sub" aria-label="Filter"><a href="?state=open"${state === 'open' ? html` aria-current="page"` : ''}>Open</a><a href="?state=closed"${state !== 'open' ? html` aria-current="page"` : ''}>Closed</a></nav>${repo.canWrite(user) ? html`<a class="button" href="${base}/proposals/new">New proposal</a>` : ''}</div>
${list.length ? html`<ul class="list">${list.map(p => html`<li><div><a class="strong" href="${base}/proposals/${p.number}">${p.title}</a><p>${p.source} into ${p.target}, by ${p.by} ${time(p.at)}</p></div><div class="side"><span class="tag">${p.state}</span></div></li>`)}</ul>` : html`<p>Nothing here.</p>`}`;
}
const newProposal = ({ repo, source, csrf }) => html`<h2>New proposal</h2><form class="stack" method="post">${csrf}<label>From branch <select name="source">${Object.keys(repo.refs.branches).filter(b => b !== 'main').map(b => html`<option${b === source ? html` selected` : ''}>${b}</option>`)}</select></label>
<label>Into <select name="target">${Object.keys(repo.refs.branches).map(b => html`<option${b === 'main' ? html` selected` : ''}>${b}</option>`)}</select></label><label>Title <input name="title" required maxlength="200"></label><label>Why <textarea name="body" rows="6"></textarea></label><button class="button primary">Propose</button></form>`;

/** What changes for the build: derived from both contracts, no code is run. */
function impact(before, after) {
  try {
    const a = analyze(before), b = analyze(after);
    if (!b.ok) return { problems: b.issues.filter(i => i.level === 'error') };
    const same = l => a.targets.has(l) && targetKey(a.targets, l) === targetKey(b.targets, l);
    return { total: b.targets.size, affected: [...b.targets.keys()].filter(l => !same(l)), removed: [...a.targets.keys()].filter(l => !b.targets.has(l)) };
  } catch (e) { return { problems: [{ clause: 'contract', message: `could not be analyzed (${e.message.slice(0, 200)})` }] }; }
}
function proposal({ repo, user, p, csrf }) {
  const r = repo.readiness(p), base = `/${repo.owner}/${repo.name}`, may = repo.canWrite(user);
  // Compare with the common ancestor, so revisions that landed on the target meanwhile do not show up as removals.
  const from = r.gone ? null : repo.store.mergeBase(r.base, r.head), before = repo.files(from), after = r.gone ? before : repo.files(r.head);
  const list = diffFiles(before, after).filter(c => !isReviewFile(c.file)), v = semver(list), rule = repo.meta.protected[p.target], version = before.get('package.jsonld')?.clauses[0].body.version, i = impact(before, after);
  const grants = list.filter(c => (c.after || c.before)['@type'] === 'Policy').flatMap(c => { const x = c.before?.allow || [], y = c.after?.allow || []; return [...y.filter(g => !x.includes(g)).map(g => ['gains', c.id, g]), ...x.filter(g => !y.includes(g)).map(g => ['loses', c.id, g])]; });
  const added = new Set(list.filter(c => c.change === 'added').map(c => c.id)), unsourced = added.size ? origins(after).without.filter(c => added.has(c.id)).map(c => c.id) : [];
  const line = (ok, text) => html`<li class="${ok ? 'yes' : 'no'}"><span class="mark" aria-hidden="true">${ok ? '✓' : '✕'}</span> ${text}</li>`;
  return html`<h2>${p.title} <span class="dim">${p.number}</span></h2><p><span class="tag">${p.state}</span> ${p.by} wants to bring <strong>${p.source}</strong> into <strong>${p.target}</strong>, ${time(p.at)}</p>${p.body ? html`<article class="readme">${markdown(p.body)}</article>` : ''}
<div class="columns"><section class="gate"><h3>${p.state === 'merged' ? html`Merged by ${p.closedBy} ${time(p.closedAt)}` : p.state === 'closed' ? html`Closed by ${p.closedBy}` : r.ready && !i.problems ? 'Ready to merge' : 'Not ready to merge'}</h3><ul>
${i.problems ? line(false, html`The contract does not hold together: ${i.problems.slice(0, 5).map(x => html`<br><code>${x.clause}</code> ${x.message}`)}`) : line(true, 'The contract holds together')}
${line(r.proof.ok, proof(r.proof))}${r.review ? line(r.review.done, html`<a href="#review">${headline(r.review)}</a>${!r.review.done && p.state === 'open' && !rule?.review ? html` <span class="dim">(not required by ${p.target})</span>` : ''}`) : ''}${p.state === 'open' ? line(r.current, r.current ? `Contains everything in ${p.target}` : html`Behind ${p.target}. Run <code>kgraphit fetch</code>, <code>kgraphit merge origin/${p.target}</code>, <code>kgbuild test</code> and <code>kgraphit push</code>`) : ''}</ul>
${p.state === 'open' && may ? html`<div class="row"><form method="post" action="${base}/proposals/${p.number}/merge">${csrf}<button class="button primary"${r.ready && !i.problems ? '' : html` disabled`}>Merge into ${p.target}</button></form><form method="post" action="${base}/proposals/${p.number}/close">${csrf}<button class="button">Close</button></form></div>` : ''}</section>
<section class="gate"><h3>Impact</h3><dl class="facts"><div><dt>Version</dt><dd><strong>${v.level}</strong>${version && v.level !== 'none' ? html`, ${version} → ${bump(version, v.level)}` : ''}</dd></div><div><dt>Clauses</dt><dd>${summary(list)}</dd></div>
${i.problems ? '' : html`<div><dt>Targets</dt><dd>${i.affected.length} of ${i.total} change${i.removed.length ? `, ${i.removed.length} removed` : ''}</dd></div>`}<div><dt>Capabilities</dt><dd>${grants.length ? grants.map(([w, id, g]) => html`<div class="${w}">${id} ${w} <code>${g}</code></div>`) : 'unchanged'}</dd></div></dl>
${unsourced.length ? html`<details><summary>${unsourced.length} new clause${unsourced.length > 1 ? 's do' : ' does'} not say where ${unsourced.length > 1 ? 'they come' : 'it comes'} from</summary><pre>${unsourced.join('\n')}</pre></details>` : ''}
${i.affected?.length ? html`<details><summary>Affected targets</summary><pre>${i.affected.join('\n')}</pre></details>` : ''}${v.reasons.length ? html`<details><summary>Why ${v.level}</summary><pre>${v.reasons.map(x => `${x.level.padEnd(6)} ${x.id}  ${x.why}`).join('\n')}</pre></details>` : ''}</section></div>
${r.review ? panel({ html, time, r: r.review, p, base, may, csrf }) : ''}
<h3>Conversation</h3>${p.comments.map(c => html`<article class="comment"><p class="dim">${c.by}, ${time(c.at)}</p>${markdown(c.body)}</article>`)}${may ? html`<form class="stack" method="post" action="${base}/proposals/${p.number}/comment">${csrf}<label>Comment <textarea name="body" rows="3" required></textarea></label><button class="button">Comment</button></form>` : p.comments.length ? '' : html`<p>No comments.</p>`}
<h3>Changes</h3>${changes(list)}`;
}

/** The build graph as a layered picture. */
function graph({ repo, at, hash }) {
  let a; try { a = analyze(repo.files(hash)); } catch (e) { a = { ok: false, issues: [{ clause: 'contract', message: e.message }] }; }
  const head = html`<div class="bar"><h2>Build graph</h2>${picker(repo, at, '/graph')}</div>`;
  if (!a.ok) return html`${head}<p>This contract does not hold together:</p><ul>${a.issues.filter(i => i.level === 'error').map(i => html`<li><code>${i.clause}</code> ${i.message}</li>`)}</ul>`;
  const depth = {}, d = l => (depth[l] ??= 1 + Math.max(-1, ...a.targets.get(l).deps.map(d)));
  const rows = [];
  for (const l of [...a.targets.keys()]) (rows[d(l)] ||= []).push(l);
  const W = 196, H = 44, GX = 18, GY = 58, width = Math.max(...rows.map(r => r.length)) * (W + GX) + GX, at2 = {};
  rows.forEach((r, y) => r.forEach((l, x) => { at2[l] = [(width - r.length * (W + GX) + GX) / 2 + x * (W + GX), (rows.length - 1 - y) * (H + GY) + 10]; }));
  // Edges already implied by a longer path add clutter, not information.
  const reach = {}, all = l => (reach[l] ??= new Set(a.targets.get(l).deps.flatMap(x => [x, ...all(x)])));
  const edges = [...a.targets.values()].flatMap(t => t.deps.filter(x => !t.deps.some(y => y !== x && all(y).has(x))).map(x => [t.label, x]));
  return html`${head}<p>Every target and arrow is read off the contract. An arrow points at what a target needs.</p><div class="scroll"><svg viewBox="0 0 ${width} ${rows.length * (H + GY)}" width="${width}" role="img" aria-label="Build graph with ${a.targets.size} targets"><defs><marker id="tip" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto"><path d="M0 0l8 4-8 4z"/></marker></defs>
${edges.map(([f, t]) => { const [x1, y1] = at2[f], [x2, y2] = at2[t]; const a1 = x1 + W / 2, b1 = y1 + H, a2 = x2 + W / 2, b2 = y2 - 3; return html`<path class="edge" d="M${a1} ${b1}C${a1} ${b1 + 30} ${a2} ${b2 - 30} ${a2} ${b2}" marker-end="url(#tip)"/>`; })}
${[...a.targets.values()].map(t => html`<g class="node ${t.kind}" transform="translate(${at2[t.label][0]} ${at2[t.label][1]})"><rect width="${W}" height="${H}" rx="6"/><text x="12" y="19">${t.label.length > 25 ? `${t.label.slice(0, 24)}…` : t.label}</text><text class="kind" x="12" y="34">${t.kind}</text></g>`)}</svg></div>`;
}

const settings = ({ repo, csrf }) => { const rule = repo.meta.protected.main; return html`<h2>Settings</h2><form class="stack" method="post">${csrf}<label>Description <input name="description" maxlength="300" value="${repo.meta.description}"></label>
<label>Members who may push, separated by commas <input name="collaborators" value="${repo.meta.collaborators.join(', ')}"></label>
<label class="check"><input type="checkbox" name="private"${repo.meta.private ? html` checked` : ''}> Only members can see this repository</label>
<fieldset><legend>Rules for main</legend><label class="check"><input type="checkbox" name="receipt"${rule?.receipt ? html` checked` : ''}> Only accept contracts with a signed receipt for every spec</label><label class="check"><input type="checkbox" name="proposal"${rule?.proposal ? html` checked` : ''}> Only change through proposals</label><label class="check"><input type="checkbox" name="review"${rule?.review ? html` checked` : ''}> Only take proposals whose review is finished</label></fieldset><button class="button primary">Save</button></form>`; };
const newRepo = ({ csrf }) => html`<h1 class="page">New repository</h1><form class="stack" method="post">${csrf}<label>Name <input name="name" required pattern="[a-z0-9]([a-z0-9\\-]*[a-z0-9])?" maxlength="40" autocomplete="off"></label><label>Description <input name="description" maxlength="300"></label><label class="check"><input type="checkbox" name="private"> Only members can see it</label><button class="button primary">Create</button></form>`;
const login = ({ next, registration }) => html`<h1 class="page">Sign in</h1><form class="stack" method="post"><input type="hidden" name="next" value="${next}"><label>User name <input name="user" required autocomplete="username"></label><label>Password <input type="password" name="password" required autocomplete="current-password"></label><button class="button primary">Sign in</button></form>${registration ? html`<p><a href="/register">Create an account</a></p>` : html`<p class="dim">Accounts are made by whoever runs this forge: <code>kgforge user add</code></p>`}`;
const register = () => html`<h1 class="page">Create an account</h1><form class="stack" method="post"><label>User name <input name="user" required autocomplete="username"></label><label>Your name <input name="name" autocomplete="name"></label><label>Password <input type="password" name="password" required minlength="8" autocomplete="new-password"></label><button class="button primary">Create account</button></form>`;
const userSettings = ({ user, csrf }) => html`<h1 class="page">${user.name}</h1><h2>Signing keys</h2><p>A receipt counts only if one of these keys signed it. <code>kgraphit login</code> registers yours.</p>${credentials(user.keys.map(k => [fingerprint(k.key), k]), 'key', csrf)}<h2>Access tokens</h2>${credentials(user.tokens.map(t => [t.hash.slice(0, 16), t]), 'token', csrf)}`;
const credentials = (rows, kind, csrf) => (rows.length ? html`<ul class="list">${rows.map(([id, k]) => html`<li><div><strong>${k.name}</strong><p><code>${id}</code>, added ${time(k.at)}</p></div><form method="post">${csrf}<input type="hidden" name="kind" value="${kind}"><input type="hidden" name="id" value="${id}"><button class="button">Remove</button></form></li>`)}</ul>` : html`<p>None.</p>`);

module.exports = { layout, html, explore, contract, file, clause, revisions, revision, branches, proposals, newProposal, proposal, graph, settings, newRepo, login, register, userSettings };
