'use strict';
// The review of a proposal: what each pass was asked, what holds, what was found and what is left.
const { short, nameOf, headline } = require('../core/review');

const SAYS = { holds: 'holds', settled: 'settled', planned: 'to be checked', again: 'look again', issue: 'does not hold', open: 'to decide', fixed: 'fixed', declined: 'declined' };
const GOOD = ['holds', 'settled', 'fixed'];

function panel({ html, time, r, p, base, may, csrf }) {
  const state = s => html`<span class="tag state ${GOOD.includes(s) ? 'good' : s === 'declined' ? '' : 'due'}">${SAYS[s]}</span>`;
  const on = pins => (Object.keys(pins).length ? html`<p class="dim">${Object.keys(pins).map(id => html`<code>${id}</code> `)}</p>` : '');
  const post = `${base}/proposals/${p.number}`, edit = may && p.state === 'open';
  const pass = x => html`<li><div><strong>${nameOf(x.by)}</strong> <span class="dim">${time(x.at)}${x.finished ? '' : ', not finished'}</span>${x.finished?.summary ? html`<p>${x.finished.summary}</p>` : ''}
${x.prompt || x.extra ? html`<details><summary>What it was asked</summary>${x.prompt ? html`<pre>${x.prompt}</pre>` : ''}${(x.extra || []).map(e => html`<pre>${e}</pre>`)}</details>` : ''}</div></li>`;
  const point = ({ node, status, moved }) => html`<li><div><strong>${node.verify}</strong>${node.how ? html`<p>${node.how}</p><p class="dim">Checked by ${nameOf(node.by)}</p>` : ''}${moved.length ? html`<p>Changed since: ${moved.map(id => html`<code>${id}</code> `)}</p>` : ''}${on(node.on)}</div><div class="side">${state(status)}</div></li>`;
  const issue = ({ id, node, status, moved, also, inside }) => { const d = node.decision; return html`<li id="${short(id)}"><div><strong>${node.title}</strong><p>${node.when}</p>
<p class="dim">Raised by ${nameOf(node.by)}${also?.length ? `, found again by ${also.map(nameOf).join(', ')}` : ''}${node.minor ? ', minor' : ''}${inside === false && status === 'open' ? ', not part of this change' : ''}</p>${(node.earlier || []).map(e => html`<p>${SAYS[e.state]} by ${nameOf(e.by)}: ${e.because}</p><p>Reopened by ${nameOf(e.reopened.by)}: ${e.reopened.because}</p>`)}
${d ? html`<p><strong>${d.state === 'fixed' ? 'Fixed' : 'Declined'}</strong> by ${nameOf(d.by)}: ${d.because}${d.spec ? html` <code>${d.spec}</code>` : ''}</p>` : ''}${moved.length && status !== 'fixed' ? html`<p>Changed since: ${moved.map(m => html`<code>${m}</code> `)}</p>` : ''}${on(node.on)}
${edit && !id.startsWith(`review:${r.change}/`) ? '' : edit ? html`<details><summary>${d && status !== 'again' ? 'Reopen' : 'Decide'}</summary><form class="stack" method="post" action="${post}/${d && status !== 'again' ? 'reopen' : 'decide'}">${csrf}<input type="hidden" name="issue" value="${id}">
${d && status !== 'again' ? '' : html`<label>Decision <select name="state"><option value="declined">Declined</option><option value="fixed">Fixed</option></select></label><label>Scenario that shows it is fixed, if there is one <input name="spec" placeholder="spec:catalog/..."></label>`}<label>${d && status !== 'again' ? 'What the decision missed' : 'Why'} <textarea name="because" rows="2" required></textarea></label><button class="button">Save</button></form></details>` : ''}</div><div class="side">${state(status)}</div></li>`; };
  const group = (title, list, row) => (list.length ? html`<h4>${title}</h4><ul class="list">${list.map(row)}</ul>` : '');
  const due = r.issues.filter(i => ['open', 'again'].includes(i.status)), settled = r.issues.filter(i => !due.includes(i));
  return html`<h3 id="review">Review</h3><p>${headline(r)}</p>
${group('Issues to decide', due, issue)}${group('Settled issues', settled, issue)}${group('Verified, or to be verified', r.points, point)}${group('Turned down before, in other changes to these clauses', r.earlier, x => issue({ ...x, moved: [], also: [] }))}${group('Passes', r.passes, pass)}
${r.left.unseen.length ? html`<h4>Changed, and nobody has looked at it</h4><p>${r.left.unseen.map(id => html`<code>${id}</code> `)}</p>` : ''}
${edit && r.clauses.length ? html`<details><summary>Raise an issue</summary><form class="stack" method="post" action="${post}/issue">${csrf}<label>Clause <select name="on">${r.clauses.map(c => html`<option>${c.id}</option>`)}</select></label><label>What is wrong <input name="title" required maxlength="200"></label><label>When it goes wrong, and what happens then <textarea name="when" rows="2" required></textarea></label>
<label>If this clause already has issues that are not the same thing, name them <input name="unlike"></label><label class="check"><input type="checkbox" name="minor"> Minor: it does not hold up the change</label><button class="button">Raise</button></form></details>
<details><summary>Verify something</summary><form class="stack" method="post" action="${post}/verify">${csrf}<label>Clause <select name="on">${r.clauses.map(c => html`<option>${c.id}</option>`)}</select></label><label>What should hold <input name="verify" required maxlength="200"></label><label>How you know it does. Leave empty to ask others to check <textarea name="how" rows="2"></textarea></label><button class="button">Add</button></form></details>` : ''}
${edit ? html`<p class="dim">What you add here becomes a revision on ${p.source}. An agent reads all of it with <code>kgraphit review</code>.</p>` : ''}`;
}
module.exports = { panel };
