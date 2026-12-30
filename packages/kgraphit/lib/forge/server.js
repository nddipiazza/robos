'use strict';
// kgforge: hosts contract repositories the way Gitea hosts git ones. /api/v1 for the client, plain pages for people.
const crypto = require('node:crypto');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { Forge, refuse } = require('./db');
const pages = require('./pages');
const registry = require('../commons/registry');
const { reachable } = require('../core/remote');
const documents = require('../core/documents');
const { HASH } = require('../core/store');

const { html } = pages;
const CSS = fs.readFileSync(path.join(__dirname, 'forge.css'));
const POLICY = "default-src 'none'; style-src 'self'; img-src 'self' data:; form-action 'self'; frame-ancestors 'none'; base-uri 'none'";
const IMAGE = { '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp' };

function createForge({ data, registration = false, secureCookies = false, log = () => {} }) {
  const forge = new Forge(data), sessions = new Map();
  const cookie = req => (req.headers.cookie || '').match(/(?:^|; )kgforge=([\w-]{43})/)?.[1];
  const session = req => { const s = sessions.get(cookie(req)); return s && Date.now() - s.at < 7 * 864e5 ? s : null; };
  const startSession = login => {
    if (sessions.size > 10_000) sessions.delete(sessions.keys().next().value);
    const id = crypto.randomBytes(32).toString('base64url');
    sessions.set(id, { login, at: Date.now(), csrf: crypto.randomBytes(24).toString('base64url') });
    return `kgforge=${id}; Path=/; HttpOnly; SameSite=Lax; Max-Age=604800${secureCookies ? '; Secure' : ''}`;
  };
  async function body(req, limit) {
    const chunks = []; let size = 0;
    for await (const c of req) { if ((size += c.length) > limit) refuse(413, 'That is too large'); chunks.push(c); }
    return Buffer.concat(chunks).toString('utf8');
  }

  // --- API ---------------------------------------------------------------------
  async function api(req, url) {
    const auth = req.headers.authorization?.match(/^Bearer (kgf_[\w-]+)$/)?.[1], user = auth ? forge.byToken(auth) : null;
    if (auth && !user) refuse(401, 'That access token is no longer valid');
    let input = {};
    if (req.method !== 'GET') {
      if (!/^application\/json\b/.test(req.headers['content-type'] || '')) refuse(415, 'Send JSON');
      try { input = JSON.parse(await body(req, 48 << 20) || '{}'); } catch (e) { if (e.status) throw e; refuse(400, 'That is not valid JSON'); }
      if (!input || typeof input !== 'object') refuse(400, 'Send a JSON object');
    }
    const parts = url.pathname.split('/').filter(Boolean).slice(2), key = `${req.method} ${parts[0]}`;
    if (key === 'POST tokens') { const u = await forge.signIn(String(input.user), String(input.password)); return { token: forge.addToken(u.login, input.name, input.key) }; }
    if (parts[0] !== 'repos') refuse(404, 'There is no such address');
    const describe = r => ({ owner: r.owner, name: r.name, description: r.meta.description, private: r.meta.private });
    if (parts.length === 1) {
      if (req.method === 'GET') return forge.list(user).map(describe);
      if (!user) refuse(401, 'Sign in to create a repository');
      return describe(forge.create(user.login, { name: input.name, description: input.description, isPrivate: input.private }));
    }
    const repo = forge.repo(parts[1], parts[2]);
    // A private repository looks the same as a missing one.
    if (!repo || !repo.canRead(user)) refuse(user ? 404 : 401, user ? `There is no repository ${parts[1]}/${parts[2]}` : `${parts[1]}/${parts[2]} does not exist or needs a sign-in`);
    const write = () => { if (!repo.canWrite(user)) refuse(user ? 403 : 401, user ? `You cannot push to ${repo.owner}/${repo.name}` : 'Sign in to push'); };
    const digests = list => (Array.isArray(list) && list.length <= 200_000 && list.every(d => typeof d === 'string' && HASH.test(d)) ? list : refuse(422, 'Expected a list of digests'));
    const action = `${req.method} ${parts.slice(3).map(p => (/^\d+$/.test(p) ? ':n' : p)).join('/')}`;
    switch (action) {
      case 'GET ': return describe(repo);
      case 'GET refs': return repo.refs;
      case 'POST objects/reachable': {
        const known = new Set([...Object.values(repo.refs.branches), ...Object.values(repo.refs.tags)]);
        const tips = digests(input.tips); if (!tips.every(t => known.has(t))) refuse(409, 'A branch moved while fetching. Try again');
        return { digests: reachable(repo.store, tips, digests(input.have).filter(h => repo.store.has(h) && repo.store.get(h).type === 'revision')) };
      }
      case 'POST objects/read': return { objects: digests(input.digests).slice(0, 1000).map(d => (repo.store.has(d) ? repo.store.get(d) : refuse(404, `There is no object ${d.slice(0, 12)}`))) };
      case 'POST objects/missing': write(); return { missing: digests(input.digests).filter(d => !repo.store.has(d)) };
      case 'POST objects': write(); if (!Array.isArray(input.objects)) refuse(422, 'Expected objects'); input.objects.forEach(o => repo.accept(o)); return { stored: input.objects.length };
      case 'POST receipts': write(); repo.saveReceipt(input); return { ok: true };
      case 'POST refs': {
        write();
        const [kind, ...rest] = String(input.ref).split('/');
        repo.updateRef(kind, rest.join('/'), input.old ?? null, input.new ?? null, { force: input.force === true });
        log(`${user.login} moved ${input.ref} of ${repo.owner}/${repo.name}`);
        // Have the skills it links at hand, so that pages can show its build graph. A page that lacks one says which.
        if (input.new) registry.ensure(repo.files(input.new)).catch(e => log(e.message));
        return { ok: true };
      }
      case 'GET proposals': return repo.proposals;
      case 'POST proposals': write(); return repo.propose(user, input);
      case 'POST proposals/:n/merge': write(); return repo.land(user, parts[4]);
      default: return refuse(404, 'There is no such address');
    }
  }

  // --- pages ---------------------------------------------------------------------
  async function page(req, url) {
    const s = session(req), user = s && forge.user(s.login), parts = url.pathname.split('/').filter(Boolean).map(p => { try { return decodeURIComponent(p); } catch { return refuse(400, 'Bad address'); } });
    const csrf = s ? html`<input type="hidden" name="csrf" value="${s.csrf}">` : '';
    const post = req.method === 'POST';
    const form = post ? new URLSearchParams(await body(req, 1 << 20)) : null, field = n => (form.get(n) ?? '').replace(/\r\n/g, '\n');
    const words = v => v.split(/[\s,]+/).filter(Boolean);
    const origin = `${secureCookies ? 'https' : 'http'}://${req.headers.host}`;
    // SameSite cookies stop most cross-site posts; the origin and the per-session token stop the rest.
    if (post) {
      if (req.headers.origin && req.headers.origin !== origin) refuse(403, 'That form came from another site');
      if (!['login', 'register', 'logout'].includes(parts[0]) && (!s || field('csrf') !== s.csrf)) refuse(403, 'That form has expired. Go back, reload and try again');
    }
    const show = (title, content, extra = {}) => ({ html: pages.layout({ user, title: `${title} · kgforge`, body: content, ...extra }) });
    const go = (to, headers = {}) => ({ redirect: to, headers });
    const member = () => user || refuse(401, 'Sign in first');
    const local = to => (/^\/(?![\/\\])[^\\]*$/.test(to) ? to : '/');

    const [a, b, c, d, e] = parts;
    if (!a) return show('Repositories', pages.explore({ user, repos: forge.list(user) }));
    if (a === 'login') {
      const next = local(post ? field('next') : url.searchParams.get('next') || '/');
      if (!post) return show('Sign in', pages.login({ next, registration }));
      try { const u = await forge.signIn(field('user'), field('password')); return go(next, { 'Set-Cookie': startSession(u.login) }); } catch (x) { if (!x.status) throw x; return { status: x.status, ...show('Sign in', pages.login({ next, registration }), { notice: x.message }) }; }
    }
    if (a === 'register' && registration) {
      if (!post) return show('Create an account', pages.register());
      try { await forge.addUser(field('user'), field('password'), { name: field('name') || field('user') }); return go('/', { 'Set-Cookie': startSession(field('user')) }); } catch (x) { if (!x.status) throw x; return { status: x.status, ...show('Create an account', pages.register(), { notice: x.message }) }; }
    }
    if (a === 'logout' && post) { sessions.delete(cookie(req)); return go('/', { 'Set-Cookie': 'kgforge=; Path=/; Max-Age=0' }); }
    if (a === 'new' || a === 'user') {
      if (!user) return go(`/login?next=${encodeURIComponent(url.pathname)}`);
      if (a === 'user') { if (post) { forge.removeCredential(user.login, field('kind'), field('id')); return go('/user/settings'); } return show('Your settings', pages.userSettings({ user, csrf })); }
      if (!post) return show('New repository', pages.newRepo({ csrf }));
      try { const r = forge.create(user.login, { name: field('name'), description: field('description'), isPrivate: form.has('private') }); return go(`/${r.owner}/${r.name}`); } catch (x) { if (!x.status) throw x; return { status: x.status, ...show('New repository', pages.newRepo({ csrf }), { notice: x.message }) }; }
    }
    if (!b) { const repos = forge.list(user, a); if (!repos.length && !forge.user(a)) refuse(404, 'There is nobody by that name'); return show(a, pages.explore({ user, repos, owner: a })); }

    const repo = forge.repo(a, b);
    if (!repo || !repo.canRead(user)) refuse(404, `There is no repository ${a}/${b}${user ? '' : ', or it is private and you are not signed in'}`);
    const base = `/${a}/${b}`, writer = () => { member(); if (!repo.canWrite(user)) refuse(403, 'Only members can do that'); };
    const at = url.searchParams.get('at') || 'main', hash = repo.resolve(at), needHash = () => hash || refuse(404, `There is no branch, version or revision called ${at}`);
    const view = (tab, content, extra) => show(`${a}/${b}`, content, { repo, tab, ...extra });
    const rest = parts.slice(3).join('/');
    switch (c) {
      case undefined: if (!hash && Object.keys(repo.refs.branches).length) needHash(); return view('contract', pages.contract({ repo, at, hash, origin }));
      case 'file': if (!repo.files(needHash()).has(rest)) refuse(404, `${rest} is not in ${at}`); return view('contract', pages.file({ repo, at, hash, name: rest }));
      case 'raw': {
        const doc = repo.files(needHash()).get(rest), type = IMAGE[path.extname(rest).toLowerCase()];
        if (!doc) refuse(404, `${rest} is not in ${at}`);
        return { raw: documents.render(doc), type: type || 'text/plain; charset=utf-8' };
      }
      case 'clause': return view('contract', pages.clause({ repo, id: rest, hash: needHash(), at }) || refuse(404, 'There is no such clause'));
      case 'graph': return view('graph', pages.graph({ repo, at, hash: needHash() }));
      case 'revisions': return view('revisions', pages.revisions({ repo, at, hash: needHash() }));
      case 'revision': if (!repo.resolve(d || '')) refuse(404, 'There is no such revision'); return view('revisions', pages.revision({ repo, hash: repo.resolve(d) }));
      case 'branches': return view('branches', pages.branches({ repo, user }));
      case 'proposals': {
        if (!d) return view('proposals', pages.proposals({ repo, user, state: url.searchParams.get('state') === 'closed' ? 'closed' : 'open' }));
        if (d === 'new') {
          writer();
          const blank = extra => view('proposals', pages.newProposal({ repo, csrf, source: url.searchParams.get('source') }), extra);
          if (!post) return blank();
          try { return go(`${base}/proposals/${repo.propose(user, { title: field('title'), body: field('body'), source: field('source'), target: field('target') }).number}`); } catch (x) { if (!x.status) throw x; return { status: x.status, ...blank({ notice: x.message }) }; }
        }
        const p = repo.proposal(d), render = notice => view('proposals', pages.proposal({ repo, user, p: repo.proposal(d), csrf }), { notice });
        if (!post) return render();
        writer();
        try {
          if (e === 'merge') repo.land(user, p.number);
          else if (e === 'close') repo.editProposal(p.number, x => { if (x.state !== 'open') refuse(409, `This proposal is ${x.state}`); const r = repo.readiness(x); Object.assign(x, { state: 'closed', head: r.head, base: r.base, closedBy: user.login, closedAt: new Date().toISOString() }); });
          else if (e === 'issue') repo.editReview(user, p.number, (review, ctx) => review.raise(ctx, { title: field('title'), when: field('when'), on: [field('on')], minor: form.has('minor'), unlike: words(field('unlike')) }));
          else if (e === 'verify') repo.editReview(user, p.number, (review, ctx) => review.verify(ctx, { verify: field('verify'), on: [field('on')], how: field('how').trim() ? field('how') : undefined }));
          else if (e === 'decide') repo.editReview(user, p.number, (review, ctx) => review.decide(ctx, field('issue'), { state: field('state'), because: field('because'), spec: field('spec').trim() || undefined }));
          else if (e === 'reopen') repo.editReview(user, p.number, (review, ctx) => review.reopen(ctx, field('issue'), { because: field('because') }));
          else if (e === 'comment' && field('body').trim()) repo.editProposal(p.number, x => { x.comments.push({ by: user.login, at: new Date().toISOString(), body: field('body').slice(0, 20000) }); });
        } catch (x) { if (!x.status) throw x; return { status: x.status, ...render(x.message) }; }
        return go(`${base}/proposals/${p.number}`);
      }
      case 'settings': {
        if (!repo.isOwner(user)) refuse(user ? 403 : 401, 'Only the owner can change settings');
        if (!post) return view('settings', pages.settings({ repo, csrf }));
        const people = field('collaborators').split(',').map(x => x.trim()).filter(Boolean), unknown = people.filter(x => !forge.user(x));
        if (unknown.length) return { status: 422, ...view('settings', pages.settings({ repo, csrf }), { notice: `Nobody here is called ${unknown.join(', ')}` }) };
        Object.assign(repo.meta, { description: field('description').slice(0, 300), private: form.has('private'), collaborators: people, protected: { ...repo.meta.protected, main: { receipt: form.has('receipt'), proposal: form.has('proposal'), review: form.has('review') } } });
        repo.saveMeta();
        return go(`${base}/settings`);
      }
      default: return refuse(404, 'There is no such page');
    }
  }

  const server = http.createServer(async (req, res) => {
    const headers = { 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'same-origin', 'Content-Security-Policy': POLICY, 'Cache-Control': 'no-store' };
    const send = (status, type, data, extra = {}) => { res.writeHead(status, { ...headers, 'Content-Type': type, ...extra }); res.end(req.method === 'HEAD' ? undefined : data); };
    let isApi = false;
    try {
      const url = new URL(req.url, 'http://forge');
      isApi = url.pathname.startsWith('/api/v1/');
      if (!['GET', 'HEAD', 'POST'].includes(req.method)) refuse(405, 'Use GET or POST');
      if (isApi) return send(200, 'application/json', JSON.stringify(await api(req, url)));
      if (url.pathname === '/assets/forge.css') return send(200, 'text/css', CSS);
      const out = await page(req, url);
      if (out.redirect) { res.writeHead(303, { ...headers, Location: out.redirect, ...out.headers }); return res.end(); }
      if (out.raw) return send(200, out.type, out.raw, { 'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; sandbox" });
      return send(out.status || 200, 'text/html; charset=utf-8', out.html);
    } catch (x) {
      const status = x.status || (x.name === 'DocumentError' ? 422 : 500), message = status === 500 ? 'Something went wrong on the forge' : x.message;
      if (status === 500) log(x.stack);
      if (res.headersSent) return res.end();
      if (isApi) return send(status, 'application/json', JSON.stringify({ message }));
      const user = session(req) && forge.user(session(req).login);
      return send(status, 'text/html; charset=utf-8', pages.layout({ user, title: `${status} · kgforge`, body: html`<h1 class="page">${message}</h1><p>${status === 401 ? html`<a href="/login">Sign in</a>` : html`<a href="/">All repositories</a>`}</p>` }));
    }
  });
  return { server, forge };
}

module.exports = { createForge };
