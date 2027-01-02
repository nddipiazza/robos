#!/usr/bin/env node
'use strict';
// Puts a HOAAC record inside the finished HTML document: a label on every section, the author's notes
// beside the passages they changed, and a "Prove human origins" button that opens every prompt.
// Running it again replaces what it added before.
const fs = require('node:fs');
const path = require('node:path');

const HELP = `publish.cjs <page.html> [--record hoaac.json] [--commits <url>] [--out <file>]

  --record <file>   default hoaac.json
  --commits <url>   address commits are opened at, such as https://github.com/you/book/commit/
  --out <file>      write here instead of changing the page

Each section id in the record must be the id of an element in the page.
To choose where the main button goes, put <!-- hoaac:button --> in the page.`;

const BEGIN = '<!-- hoaac:begin -->', END = '<!-- hoaac:end -->';
const wrap = html => BEGIN + html + END;
const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const textOf = html => html.replace(/<[^>]+>/g, '').replace(/&(lt|gt|quot|#39|nbsp|amp);/g, (_, e) => ({ lt: '<', gt: '>', quot: '"', '#39': "'", nbsp: ' ', amp: '&' })[e]).replace(/\s+/g, ' ').trim();
const plural = (n, word) => `${n} ${word}${n === 1 ? '' : /s$/.test(word) ? 'es' : 's'}`;

const CSS = `.hoaac-label,.hoaac-open,.hoaac-note,.hoaac-dialog{font-family:system-ui,sans-serif}
.hoaac-label{display:flex;flex-wrap:wrap;align-items:center;gap:.4rem .8rem;margin:0 0 .6rem;font-size:.85rem;line-height:1.5;break-after:avoid}
.hoaac-state{padding:.15em .6em;border:1px solid currentColor;border-radius:.25rem;font-weight:600}
.hoaac-human{background:#e7f3e8;color:#205d3d}.hoaac-reviewed{border-color:#1f7a45;background:#1f7a45;color:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}.hoaac-pending{background:#fff2d8;color:#75431a}
button.hoaac-open{padding:0;border:0;background:none;color:inherit;font-size:inherit;font-weight:inherit;text-decoration:underline;text-underline-offset:.18em;cursor:pointer}
.hoaac-note{display:none;margin:.8rem 0 1.2rem;padding:.8rem 1rem;background:#fff3c4;color:#3a3218;font-size:.9rem;line-height:1.5}
.hoaac-show .hoaac-note{display:block}.hoaac-note:target,.hoaac-note.hoaac-here{outline:3px solid #b8860b;outline-offset:2px}
.hoaac-note p,.hoaac-dialog p{margin:0}.hoaac-by{margin-top:.3rem;font-size:.9em;opacity:.85}
.hoaac-dialog{width:min(900px,calc(100vw - 24px));height:min(940px,calc(100dvh - 24px));max-width:none;max-height:none;padding:0;border:1px solid #c9cfca;background:#fff;color:#1b2930;font-size:1rem;line-height:1.55}
.hoaac-dialog[open]{display:flex;flex-direction:column}.hoaac-dialog::backdrop{background:rgb(0 0 0 / 55%)}
.hoaac-dialog a,.hoaac-note a{color:inherit;text-decoration:underline;text-underline-offset:.18em}
.hoaac-bar{display:flex;align-items:center;justify-content:space-between;gap:1rem;padding:.9rem clamp(1rem,4vw,2rem);border-bottom:1px solid #dfe4e0}
.hoaac-bar h2{margin:0;font:700 1.35rem/1.25 system-ui,sans-serif;letter-spacing:-.02em}
.hoaac-dialog button,.hoaac-dialog select{padding:.4rem .8rem;border:1px solid #9aa6a0;border-radius:.3rem;background:#fff;color:inherit;font:inherit;max-width:100%}.hoaac-dialog button{cursor:pointer}
.hoaac-body{flex:1;min-height:0;overflow-y:auto;overscroll-behavior:contain;padding:1.1rem clamp(1rem,4vw,2rem) 2.5rem}
.hoaac-body .hoaac-fine{margin-top:.5rem;color:#56646a;font-size:.9rem}
.hoaac-tools{display:flex;flex-wrap:wrap;align-items:center;gap:.6rem 1.4rem;margin-top:1rem}.hoaac-tools label{display:flex;align-items:center;gap:.4rem;min-width:0;max-width:100%}.hoaac-tools select{min-width:0}
.hoaac-day h3{margin:1.8rem 0 .5rem;font:700 1.05rem/1.3 system-ui,sans-serif}.hoaac-day ol{margin:0;padding:0;list-style:none}
.hoaac-day li{display:grid;grid-template-columns:5rem minmax(0,1fr);gap:.8rem;margin:0;padding:.8rem 0;border-top:1px solid #dfe4e0}
.hoaac-time,.hoaac-on{color:#56646a;font-size:.88rem}.hoaac-time{line-height:1.75}
.hoaac-said{white-space:pre-wrap;overflow-wrap:anywhere;tab-size:4}.hoaac-said+.hoaac-on{margin-top:.7rem}
.hoaac-on,.hoaac-links{overflow-wrap:anywhere}.hoaac-links{display:flex;flex-wrap:wrap;gap:.1rem 1.1rem;margin-top:.35rem!important;font-size:.9rem}
.hoaac-dialog details{margin:.35rem 0 0;padding:0;border:0;background:none;font-size:.92rem}.hoaac-dialog summary{width:fit-content;cursor:pointer;font-size:.9rem;text-decoration:underline;text-underline-offset:.18em}
.hoaac-dialog del,.hoaac-dialog ins{display:block;margin-top:.5rem;padding:.5rem .7rem;text-decoration:none;white-space:pre-wrap;overflow-wrap:anywhere}.hoaac-dialog del{background:#fbe9e6;color:#7a2a20}.hoaac-dialog ins{background:#e7f3e8;color:#1d4d34}
.hoaac-dialog [hidden]{display:none}
@media(max-width:640px){.hoaac-day li{grid-template-columns:minmax(0,1fr);gap:.1rem}}
@media print{button.hoaac-open,.hoaac-note,.hoaac-show .hoaac-note,.hoaac-bar button,.hoaac-tools,.hoaac-jump,.hoaac-dialog details{display:none}.hoaac-dialog{display:block;position:static;width:auto;height:auto;margin:0;border:0;break-before:page;font-size:9pt}.hoaac-bar,.hoaac-body{padding:0;border:0;overflow:visible}.hoaac-day li{padding:1.5mm 0;gap:3mm}}`;

const SCRIPT = `(()=>{const d=document.getElementById('hoaac'),root=document.documentElement;if(!d)return;
const pick=d.querySelector('[data-hoaac-section]'),show=d.querySelector('[data-hoaac-show]');
d.querySelector('.hoaac-tools').hidden=false;
const filter=()=>{d.querySelectorAll('.hoaac-day').forEach(day=>{day.querySelectorAll('li').forEach(li=>{li.hidden=!!pick.value&&!li.dataset.sections.split(' ').includes(pick.value)});day.hidden=!day.querySelector('li:not([hidden])')})};
const open=s=>{pick.value=s||'';filter();if(!d.open)d.showModal();d.querySelector('.hoaac-body').scrollTop=0};
const notes=on=>{show.checked=on;root.classList.toggle('hoaac-show',on)};
document.addEventListener('click',e=>{const b=e.target.closest('[data-hoaac-open]');if(b){e.preventDefault();open(b.dataset.hoaacOpen);return}
const j=e.target.closest('.hoaac-jump');if(j){e.preventDefault();notes(true);d.close();const n=document.getElementById(j.hash.slice(1));document.querySelectorAll('.hoaac-here').forEach(x=>x.classList.remove('hoaac-here'));n.classList.add('hoaac-here');history.replaceState(null,'',j.hash);n.scrollIntoView({block:'center'});return}
if(e.target===d||e.target.closest('[data-hoaac-close]'))d.close()});
pick.addEventListener('change',filter);show.addEventListener('change',()=>notes(show.checked));
d.addEventListener('close',()=>{if(location.hash==='#proof')history.replaceState(null,'',location.pathname+location.search)});
const fromHash=()=>{if(location.hash==='#proof')open();else if(location.hash.startsWith('#hoaac-')){const n=document.getElementById(location.hash.slice(1));if(n){notes(true);n.scrollIntoView({block:'center'})}}};
addEventListener('hashchange',fromHash);fromHash();filter()})();`;

// The published words only change what readers see. The record itself is never altered here.
function inject(html, record, options = {}) {
  const warnings = [];
  html = html.replace(new RegExp(`${BEGIN}[\\s\\S]*?${END}`, 'g'), '');
  const zone = record.timezone || 'UTC';
  const when = (at, o) => new Date(at).toLocaleString('en-US', { timeZone: zone, ...o });
  const time = at => when(at, { hour: 'numeric', minute: '2-digit' });
  const day = at => when(at, { month: 'long', day: 'numeric', year: 'numeric' });
  const sections = new Map(record.sections.map(s => [s.id, s]));
  const commits = options.commits || record.commits;
  const commitLink = m => !m.commit ? '' : (label => commits ? `<a href="${esc(commits + m.commit)}">${label}</a>` : label)(`${m.minutes < 1 ? 'Under a minute' : plural(m.minutes, 'minute')} later: ${esc(m.change)}`);
  const words = m => [...(m.notes || []).map(n => n.text), m.text].filter(Boolean).join('\n\n');

  const placed = new Set();
  const sectionPattern = id => new RegExp(`<([a-z][a-z0-9]*)\\b[^>]*\\sid="${id.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}"[^>]*>`, 'i');
  const starts = record.sections.map(s => {
    const match = sectionPattern(s.id).exec(html);
    if (!match) throw new Error(`The page has no element with the id "${s.id}".`);
    return { s, tag: match[1].toLowerCase(), at: match.index, open: match[0].length };
  }).sort((a, b) => b.at - a.at);

  let end = html.length;
  let done = '';
  for (const { s, tag, at, open } of starts) {
    let body = html.slice(at, end);
    end = at;
    // The author's notes, beside the passage they changed.
    const byPassage = new Map();
    for (const m of record.messages) if (m.passage && (m.sections || [])[0] === s.id) byPassage.set(m.passage, [...(byPassage.get(m.passage) || []), m]);
    for (const [passage, messages] of byPassage) {
      const wanted = passage.replace(/\s+/g, ' ').trim();
      const block = [...body.matchAll(/<(p|li|pre|h[1-6]|blockquote|figcaption|td)\b[^>]*>([\s\S]*?)<\/\1>/g)].find(b => textOf(b[2]).includes(wanted));
      if (!block) { warnings.push(`${s.id}: the page no longer says "${wanted.slice(0, 70)}". Its note is only in the list.`); continue; }
      const inside = /^(li|td|blockquote|figcaption)$/.test(block[1]);
      const stop = block.index + block[0].length - (inside ? block[1].length + 3 : 0);
      const notes = messages.map(m => {
        placed.add(m.id);
        return `<aside class="hoaac-note" id="hoaac-${m.id}"><p class="hoaac-said">${esc(words(m))}</p><p class="hoaac-by">${esc(record.author)}, ${day(m.at)}, ${time(m.at)}${m.commit ? '. ' + commitLink(m) : ''}</p></aside>`;
      }).join('');
      body = body.slice(0, stop) + wrap(notes) + body.slice(stop);
    }
    const count = record.messages.filter(m => (m.sections || []).includes(s.id)).length;
    const parts = record.sections.filter(x => !x.whole);
    const checked = parts.filter(x => x.review === 'reviewed').length;
    const state = s.whole ? [checked ? 'reviewed' : 'pending', `${checked} of ${plural(parts.length, 'section')} human reviewed`] : s.origin === 'human' ? ['human', 'Human origin'] : s.review === 'reviewed' ? ['reviewed', 'Human reviewed', 'AI origin'] : ['pending', 'AI origin · Human review pending'];
    const button = count ? `<button type="button" class="hoaac-open" data-hoaac-open="${esc(s.id)}">See the ${count === 1 ? 'prompt' : count + ' prompts'} behind this</button>` : '';
    const label = wrap(`<div class="hoaac-label"><span class="hoaac-state hoaac-${state[0]}">${state[1]}</span>${state[2] ? `<span>${state[2]}</span>` : ''}${button}</div>`);
    const heading = /^h[1-6]$/.test(tag);
    const point = heading ? body.indexOf(`</${tag}>`) + tag.length + 3 : open;
    done = body.slice(0, point) + label + body.slice(point) + done;
  }
  html = html.slice(0, end) + done;

  const entry = m => {
    const parts = [];
    if (m.asked) parts.push(`<p class="hoaac-on">The agent asked: ${esc(m.asked)}</p>`);
    for (const n of m.notes || []) {
      const on = n.on && (n.on.length > 220 ? n.on.slice(0, 219) + '…' : n.on);
      parts.push(`<p class="hoaac-on">Note on the page${on ? `, next to “${esc(on)}”` : ''}</p><p class="hoaac-said">${esc(n.text)}</p>`);
    }
    if (m.text) parts.push(`<p class="hoaac-said">${esc(m.text)}</p>`);
    const links = [commitLink(m), placed.has(m.id) ? `<a class="hoaac-jump" href="#hoaac-${m.id}">Show it in place</a>` : ''].filter(Boolean).map(l => `<span>${l}</span>`).join('');
    if (links) parts.push(`<p class="hoaac-links">${links}</p>`);
    if ((m.before || []).length || (m.after || []).length) {
      parts.push(`<details><summary>Before and after</summary>${m.before.length ? `<del>${esc(m.before.join('\n'))}</del>` : ''}${m.after.length ? `<ins>${esc(m.after.join('\n'))}</ins>` : ''}${m.shortened ? '<p class="hoaac-fine">Shortened. The commit has the rest.</p>' : ''}</details>`);
    }
    return `<li data-sections="${esc((m.sections || []).join(' '))}"><span class="hoaac-time">${time(m.at)}</span><div>${parts.join('')}</div></li>`;
  };
  const days = new Map();
  for (const m of record.messages) days.set(day(m.at), [...(days.get(day(m.at)) || []), m]);
  const agents = [...new Set(record.sources.map(s => s.agent))].join(' and ');
  const removed = Object.entries(record.removed || {}).filter(([, n]) => n).map(([name, n]) => plural(n, name));
  const fine = [removed.length ? `Removed: ${removed.join(', ')}.` : '', ...(record.missing || []), `Times are in the ${zone.replace(/_/g, ' ')} time zone.`].filter(Boolean).join(' ');
  const choices = record.sections.filter(s => record.messages.some(m => (m.sections || []).includes(s.id))).map(s => `<option value="${esc(s.id)}">${esc(s.title)}</option>`).join('');
  const dialog = `<style>${CSS}</style><dialog class="hoaac-dialog" id="hoaac" aria-labelledby="hoaac-title"><div class="hoaac-bar"><h2 id="hoaac-title">The prompts behind this ${esc(record.kind || 'document')}</h2><button type="button" data-hoaac-close>Close</button></div><div class="hoaac-body" id="proof" tabindex="0" role="region" aria-labelledby="hoaac-title"><p>Every message ${esc(record.author)} sent ${esc(agents)} to make it, in order and as typed. ${commits ? 'Links go to the commits they led to.' : ''}</p><p class="hoaac-fine">${esc(fine)}</p><div class="hoaac-tools" hidden><label>Show <select data-hoaac-section><option value="">everything</option>${choices}</select></label>${placed.size ? '<label><input type="checkbox" data-hoaac-show> Show the notes in place</label>' : ''}</div>${[...days].map(([d, list]) => `<section class="hoaac-day"><h3>${d}</h3><ol>${list.map(entry).join('')}</ol></section>`).join('')}</div></dialog><noscript><style>.hoaac-dialog{display:block;position:static;height:auto;margin:2rem auto}button.hoaac-open{display:none}.hoaac-note{display:block}</style></noscript><script>${SCRIPT}</script>`;
  const main = wrap('<a class="hoaac-open" href="#proof" data-hoaac-open="">Prove human origins</a>');
  if (html.includes('<!-- hoaac:button -->')) html = html.replaceAll('<!-- hoaac:button -->', () => '<!-- hoaac:button -->' + main);
  else html = html.replace(/<body[^>]*>/i, tag => `${tag}${wrap('<p style="margin:1rem"><a class="hoaac-open" href="#proof" data-hoaac-open="">Prove human origins</a></p>')}`);
  const close = html.lastIndexOf('</body>');
  if (close < 0) throw new Error('The page has no </body>.');
  return { html: html.slice(0, close) + wrap(dialog) + html.slice(close), warnings, placed: placed.size };
}

function main(argv) {
  const args = { _: [] };
  for (let i = 0; i < argv.length; i++) if (argv[i].startsWith('--')) args[argv[i].slice(2)] = argv[++i]; else args._.push(argv[i]);
  if (args._.length !== 1) { console.log(HELP); return; }
  const record = JSON.parse(fs.readFileSync(args.record || 'hoaac.json', 'utf8'));
  const result = inject(fs.readFileSync(args._[0], 'utf8'), record, { commits: args.commits });
  fs.writeFileSync(path.resolve(args.out || args._[0]), result.html);
  result.warnings.forEach(w => console.error(w));
  const pending = record.sections.filter(s => !s.whole && s.origin === 'ai' && s.review !== 'reviewed').length;
  console.log(`${record.messages.length} prompts, ${result.placed} notes in place, ${record.sections.length} sections (${pending} waiting for human review).`);
}

module.exports = { inject };
if (require.main === module) { try { main(process.argv.slice(2)); } catch (e) { console.error(e.message); process.exitCode = 1; } }
