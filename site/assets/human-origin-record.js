const escape = (text) => String(text).replace(/[&<>"']/g, (character) => ({
  '&': '&amp;',
  '<': '&lt;',
  '>': '&gt;',
  '"': '&quot;',
  "'": '&#39;',
})[character]);

const labels = {
  accepted: 'Accepted',
  edited: 'Edited and applied',
  rejected: 'Rejected',
};

export const decisionLabel = (event) => labels[event.decision];

function eventHtml(event, index) {
  const { before, after, request, suggestion, applied, target } = event;
  const context = (text) => `${escape(before)}<mark>${escape(text)}</mark>${escape(after)}`;
  const original = target.selected || '〔cursor〕';
  return `<article>
<h3>${index + 1}. ${decisionLabel(event)} · Line ${target.line}, column ${target.column}</h3>
<p>Model ${escape(event.model)} · Requested ${escape(event.time)} · Reviewed ${escape(event.reviewedAt)}</p>
<h4>Draft excerpt before the request</h4>
<pre><span>${context(original)}</span></pre>
<h4>Author’s request</h4>
<pre>${escape(request)}</pre>
<h4>AI suggestion</h4>
<pre>${escape(suggestion)}</pre>
${event.decision !== 'rejected' ? `<h4>Draft excerpt after approval</h4><pre><span>${context(applied || '〔selection deleted〕')}</span></pre>` : ''}
</article>`;
}

export function downloadRecord(state) {
  const exported = new Date().toISOString();
  const title = state.title.trim() || 'Untitled draft';
  const original = state.original ?? { text: state.draft, time: exported };
  const html = `<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>${escape(title)} · Creation record</title>
<style>
  * { box-sizing: border-box }
  body { max-width: 780px; margin: 36px auto; padding: 0 20px; color: #211f1b; background: #fbf8f2; font: 16px/1.55 system-ui, sans-serif }
  h1, h2, h3, pre { overflow-wrap: anywhere }
  h1 { font: 2.5rem/1.1 Georgia, serif }
  h3, h4 { margin-bottom: .4em }
  p { margin-top: .4em }
  pre { white-space: pre-wrap; font: inherit; background: #fff; border: 1px solid #ded5c8; padding: 12px 16px; border-radius: 6px }
  mark { background: #ffe2a5; color: inherit }
  section, article { margin-top: 1.5rem; border-top: 1px solid #ded5c8 }
</style>
<main>
<p>Human Origin, AI-Assisted Content · Creation record</p>
<h1>${escape(title)}</h1>
<p>Exported ${escape(exported)}. This file records the text supplied and actions taken in the editor. Earlier work and changes made outside the editor are outside the record.</p>
<section><h2>Starting draft</h2><p>Captured ${escape(original.time)}</p><pre><span>${escape(original.text)}</span></pre></section>
<section><h2>Current draft at export</h2><pre><span>${escape(state.draft)}</span></pre></section>
<section><h2>AI suggestions and author decisions</h2>
<p>Each excerpt shows the targeted passage at the time of the request. The current draft may include later edits.</p>
${state.history.length ? state.history.map(eventHtml).join('\n') : '<p>No AI suggestions were reviewed.</p>'}
</section>
</main>
</html>`;
  const blob = new Blob([html], { type: 'text/html;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  const name = title.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 60);
  link.href = url;
  link.download = `${name || 'draft'}-creation-record.html`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 30_000);
}
