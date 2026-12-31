import { decisionLabel, downloadRecord } from './human-origin-record.js';

const app = document.querySelector('.origin-workbench-app');
const get = (id) => document.getElementById(`origin-${id}`);
const title = get('draft-title');
const draft = get('draft');
const pin = get('pin');
const targetText = get('target');
const instruction = get('instruction');
const requestButton = get('request');
const cancelButton = get('cancel');
const status = get('status');
const review = get('review');
const suggestion = get('suggestion');
const history = get('history');
const exportButton = get('export');
const resetButton = get('reset');
const storageKey = 'rowbose-human-origin-v1';

let state = { original: null, pending: null, history: [] };
let target = null;
let activeRequest = null;
let worker = null;

try {
  const stored = JSON.parse(sessionStorage.getItem(storageKey));
  if (stored) {
    state = stored;
    title.value = state.title;
    draft.value = state.draft;
    instruction.value = state.instruction;
    suggestion.value = state.pending?.edited ?? '';
    target = state.pending?.target ?? null;
  }
} catch {
  get('storage').textContent = 'Browser storage is unavailable. Download your record before leaving this page.';
}

function save() {
  state.title = title.value;
  state.draft = draft.value;
  state.instruction = instruction.value;
  if (state.pending) state.pending.edited = suggestion.value;
  try {
    sessionStorage.setItem(storageKey, JSON.stringify(state));
  } catch {
    get('storage').textContent = 'This draft could not be saved in the browser. Download your record before leaving this page.';
  }
}

function describeTarget() {
  if (!target) return 'Choose a selection or cursor position in your draft.';
  const label = `Line ${target.line}, column ${target.column}`;
  return target.selected ? `${label}\n${target.selected}` : `${label} · Insert at cursor`;
}

function render() {
  const busy = Boolean(activeRequest || state.pending);
  draft.readOnly = busy;
  instruction.readOnly = busy;
  pin.disabled = busy;
  requestButton.disabled = busy || !target || !instruction.value.trim();
  cancelButton.hidden = !activeRequest;
  review.hidden = !state.pending;
  exportButton.disabled = busy || !draft.value.trim();
  resetButton.disabled = busy || (!draft.value && !title.value && !instruction.value && !state.original);
  targetText.textContent = describeTarget();
}

function historyRow(event) {
  const item = document.createElement('li');
  const details = document.createElement('details');
  const summary = document.createElement('summary');
  summary.textContent = `${decisionLabel(event)} · Line ${event.target.line}, column ${event.target.column}`;
  details.append(summary);
  const fields = [
    ['Selected text', event.target.selected || '(Insertion at cursor)'],
    ['Request', event.request],
    ['AI suggestion', event.suggestion],
  ];
  if (event.decision !== 'rejected') fields.push(['Applied text', event.applied || '(Deleted selection)']);
  for (const [label, text] of fields) {
    const field = document.createElement('p');
    const term = document.createElement('strong');
    term.textContent = label;
    field.append(term, '\n', text);
    details.append(field);
  }
  item.append(details);
  return item;
}

function renderHistory() {
  history.replaceChildren(...state.history.map(historyRow));
  const count = state.history.length;
  get('record-summary').textContent = count
    ? `${count} reviewed AI suggestion${count === 1 ? '' : 's'}.`
    : 'No AI suggestions reviewed yet.';
}

pin.addEventListener('click', () => {
  const { value, selectionStart: start, selectionEnd: end } = draft;
  if (!value.trim()) {
    status.textContent = 'Write some of your own draft first.';
    draft.focus();
    return;
  }
  if (end - start > 1200) {
    target = null;
    render();
    status.textContent = 'Choose a smaller passage of up to 1,200 characters.';
    draft.focus();
    return;
  }
  const preceding = value.slice(0, start);
  target = {
    start,
    end,
    line: preceding.split('\n').length,
    column: start - preceding.lastIndexOf('\n'),
    selected: value.slice(start, end),
  };
  status.textContent = 'Target selected. Describe what you want AI to add or revise.';
  render();
  instruction.focus();
});

draft.addEventListener('input', () => {
  if (target) status.textContent = 'Draft changed. Choose a new selection or cursor position.';
  target = null;
  save();
  render();
});

for (const field of [title, instruction, suggestion]) {
  field.addEventListener('input', () => {
    save();
    render();
  });
}

function stopRequest(message) {
  activeRequest = null;
  worker?.terminate();
  worker = null;
  status.textContent = message;
  render();
}

function handleModelMessage({ data }) {
  if (!activeRequest) return;
  if (data.status) {
    if (status.textContent !== data.status) status.textContent = data.status;
    return;
  }
  if (data.error) {
    stopRequest(data.error);
    return;
  }
  const preview = draft.value;
  state.pending = {
    ...activeRequest,
    before: preview.slice(Math.max(0, target.start - 100), target.start),
    after: preview.slice(target.end, target.end + 100),
    model: data.model,
    suggestion: data.suggestion,
  };
  activeRequest = null;
  suggestion.value = data.suggestion;
  save();
  render();
  status.textContent = 'Suggestion ready for review. Your draft is unchanged.';
  suggestion.focus();
}

get('request-form').addEventListener('submit', (event) => {
  event.preventDefault();
  if (requestButton.disabled) return;
  const time = new Date().toISOString();
  state.original ??= { text: draft.value, time };
  activeRequest = { target, request: instruction.value.trim(), time };
  save();
  render();
  status.textContent = 'Preparing the on-device model…';

  try {
    if (!worker) {
      worker = new Worker(new URL('./human-origin-model.js', import.meta.url), { type: 'module' });
      worker.onmessage = handleModelMessage;
      worker.onerror = () => stopRequest('The local AI could not start. Check your connection or try a browser that supports WebAssembly.');
    }
    worker.postMessage({
      before: draft.value.slice(Math.max(0, target.start - 750), target.start),
      selected: target.selected,
      after: draft.value.slice(target.end, target.end + 750),
      request: activeRequest.request,
    });
  } catch {
    stopRequest('The local AI could not start in this browser.');
  }
});

cancelButton.addEventListener('click', () => {
  stopRequest('Request canceled. Your draft is ready for editing.');
  requestButton.focus();
});

function finishReview(approved) {
  const pending = state.pending;
  if (!pending) return;
  const applied = suggestion.value;
  const { start, end } = pending.target;

  if (approved && draft.value.length - (end - start) + applied.length > draft.maxLength) {
    status.textContent = 'Shorten the replacement to keep the draft within 40,000 characters.';
    suggestion.focus();
    return;
  }

  if (approved) {
    draft.setRangeText(applied, start, end, 'select');
    instruction.value = '';
    target = null;
  }

  state.history.push({
    target: pending.target,
    request: pending.request,
    time: pending.time,
    before: pending.before,
    after: pending.after,
    model: pending.model,
    suggestion: pending.suggestion,
    decision: approved ? (applied === pending.suggestion ? 'accepted' : 'edited') : 'rejected',
    applied: approved ? applied : null,
    reviewedAt: new Date().toISOString(),
  });
  state.pending = null;
  suggestion.value = '';
  save();
  render();
  renderHistory();
  status.textContent = approved ? 'Applied to your draft and added to the record.' : 'Kept your original and recorded the rejected suggestion.';
  if (approved) draft.focus();
  else instruction.focus();
}

get('apply').addEventListener('click', () => finishReview(true));
get('reject').addEventListener('click', () => finishReview(false));

exportButton.addEventListener('click', () => {
  if (exportButton.disabled) return;
  save();
  downloadRecord(state);
  status.textContent = 'Creation record downloaded.';
});

resetButton.addEventListener('click', () => {
  if (!window.confirm('Clear this draft and its creation record?')) return;
  state = { original: null, pending: null, history: [] };
  title.value = '';
  draft.value = '';
  instruction.value = '';
  target = null;
  save();
  render();
  renderHistory();
  status.textContent = 'Ready for a new draft.';
  draft.focus();
});

render();
renderHistory();
app.hidden = false;
