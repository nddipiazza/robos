const $ = id => document.getElementById(`kg-${id}`);
const encoder = new TextEncoder();
const units = { ms: 1, s: 1000, m: 60000 };
const initialLimit = 60000;
const compiler = 'duration-wasm/1';
const consumers = {
  scheduler: { input: '45s', value: 45000, label: 'Scheduler' },
  reminder: { input: '30s', value: 30000, label: 'Reminder' },
};
const actions = [
  { id: 'compile', label: 'Compile duration rules', needs: [], reason: 'Reads the changed limit clause.' },
  { id: 'contract', label: 'Parser conformance', needs: ['compile'], reason: 'Checks exact limit, over-limit, units, and invalid input.' },
  { id: 'scheduler', label: 'Scheduler consumer', needs: ['compile'], reason: 'Calls parse-duration for its 45-second interval.' },
  { id: 'reminder', label: 'Reminder consumer', needs: ['scheduler'], reason: 'Uses the scheduler for its 30-second reminder.' },
  { id: 'format-date', label: 'Date formatter', needs: [], reason: 'Has no dependency on the duration parser.' },
];
const cache = new Map();
let main = { limit: initialLimit, id: 'base', version: '1.0.0' };
let mergeMain = { ...main };
let lastProposal;
let artifactUrl;
let sequence = 0;
let busy = false;

function leb(value) {
  let remaining = BigInt(value);
  const bytes = [];
  let hasMore;
  do {
    const chunk = Number(remaining & 0x7fn);
    remaining >>= 7n;
    hasMore = !((remaining === 0n && !(chunk & 0x40)) || (remaining === -1n && (chunk & 0x40)));
    bytes.push(chunk | (hasMore ? 0x80 : 0));
  } while (hasMore);
  return bytes;
}

function lengthBytes(length) {
  const bytes = [];
  do {
    const chunk = length & 0x7f;
    length >>>= 7;
    bytes.push(chunk | (length ? 0x80 : 0));
  } while (length);
  return bytes;
}

function compileBytes(limit) {
  const section = (id, payload) => [id, ...lengthBytes(payload.length), ...payload];
  const name = [...encoder.encode('parse_duration')];
  // ABI: (amount i32, milliseconds per unit i32) => milliseconds i64, or -1 on overflow of the contract limit.
  // Multiply as i64, save the product, and compare it with the limit emitted from the contract.
  const body = [1, 1, 0x7e,
    0x20, 0, 0xad, 0x20, 1, 0xad, 0x7e, 0x22, 2,
    0x42, ...leb(limit), 0x55,
    0x04, 0x7e, 0x42, ...leb(-1), 0x05, 0x20, 2, 0x0b, 0x0b];
  return Uint8Array.from([
    0x00, 0x61, 0x73, 0x6d, 1, 0, 0, 0,
    ...section(1, [1, 0x60, 2, 0x7f, 0x7f, 1, 0x7e]),
    ...section(3, [1, 0]),
    ...section(7, [1, ...lengthBytes(name.length), ...name, 0, 0]),
    ...section(10, [1, ...lengthBytes(body.length), ...body]),
  ]);
}

async function digest(bytes) {
  const hash = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, '0')).join('');
}

async function compile(limit) {
  const bytes = compileBytes(limit);
  const { instance } = await WebAssembly.instantiate(bytes);
  return { bytes, id: await digest(bytes), evaluate: instance.exports.parse_duration };
}

function parse(artifact, input) {
  const match = /^([0-9]{1,9})([a-z]+)$/.exec(input);
  if (!match) return { error: 'INVALID_FORMAT' };
  if (!Object.hasOwn(units, match[2])) return { error: 'UNKNOWN_UNIT' };
  const value = artifact.evaluate(Number(match[1]), units[match[2]]);
  return value === -1n ? { error: 'OUT_OF_RANGE' } : { value: Number(value) };
}

function display(result) {
  return result.error || `${result.value.toLocaleString('en-US')} ms`;
}

function graph(limit) {
  return {
    '@context': { '@vocab': 'https://rowbose.com/kgraphit/vocab#' },
    '@id': 'urn:commons:skill:parse-duration',
    '@type': 'SkillContract',
    input: 'duration: string',
    output: 'milliseconds: integer',
    unitFactors: units,
    maximumMilliseconds: limit,
    errors: ['INVALID_FORMAT', 'UNKNOWN_UNIT', 'OUT_OF_RANGE'],
  };
}

function renderGraph() {
  const valid = $('limit').checkValidity();
  $('graph').textContent = valid ? JSON.stringify(graph($('limit').valueAsNumber), null, 2) : 'Enter a whole number from 1,000 to 600,000.';
  $('compile').disabled = !valid;
  $('download').hidden = true;
}

function setStatus(element, message, state = '') {
  element.textContent = message;
  element.dataset.state = state;
}

async function runSample() {
  const run = ++sequence;
  if (!$('limit').checkValidity()) {
    setStatus($('result'), 'Enter a valid duration limit.', 'fail');
    return;
  }
  const limit = $('limit').valueAsNumber;
  const input = $('input').value;
  try {
    const artifact = await compile(limit);
    if (run !== sequence) return;
    const result = parse(artifact, input);
    setStatus($('result'), `${display(result)}  ·  ${artifact.bytes.length} B Wasm  ·  ${artifact.id.slice(0, 12)}`, result.error ? 'fail' : 'pass');
    if (artifactUrl) URL.revokeObjectURL(artifactUrl);
    artifactUrl = URL.createObjectURL(new Blob([artifact.bytes], { type: 'application/wasm' }));
    $('download').href = artifactUrl;
    $('download').hidden = false;
  } catch (error) {
    if (run === sequence) setStatus($('result'), `Compilation failed. ${error.message}`, 'fail');
  }
}

function proposal(limit, base, force = false) {
  const selected = new Set(limit !== base.limit || force ? ['compile'] : []);
  // The list is in topological order. Select the reverse dependency closure.
  for (const action of actions) {
    if (action.needs.some(id => selected.has(id))) selected.add(action.id);
  }
  return { limit, base, selected };
}

function renderPlan(plan, results = new Map()) {
  $('impact-count').textContent = `${plan.selected.size} / ${actions.length} SELECTED`;
  $('change-summary').textContent = plan.selected.size
    ? `Maximum ${plan.base.limit.toLocaleString()} → ${plan.limit.toLocaleString()} ms · base ${plan.base.id.slice(0, 12)} · changing a public boundary requires review.`
    : `The draft matches main at ${plan.base.id.slice(0, 12)}. Change the limit in Contract Lab to stage a proposal.`;
  $('dag').replaceChildren(...actions.map(action => {
    const item = document.createElement('li');
    const label = document.createElement('strong');
    const reason = document.createElement('small');
    const badge = document.createElement('span');
    const result = results.get(action.id);
    const status = result?.cached ? 'cached' : result?.status || (plan.selected.has(action.id) ? 'queued' : 'skipped');
    item.dataset.state = status;
    label.textContent = action.label;
    reason.textContent = result?.message || action.reason;
    badge.textContent = status;
    item.append(label, badge, reason);
    return item;
  }));
}

function tests(id, artifact, limit) {
  const fixtures = id === 'contract'
    ? [
      ['1s', { value: 1000 }],
      [`${limit}ms`, { value: limit }],
      [`${limit + 1}ms`, { error: 'OUT_OF_RANGE' }],
      ['2h', { error: 'UNKNOWN_UNIT' }],
      ['1.5s', { error: 'INVALID_FORMAT' }],
    ] : [[consumers[id].input, { value: consumers[id].value }]];
  for (const [input, expected] of fixtures) {
    const actual = parse(artifact, input);
    if (actual.value !== expected.value || actual.error !== expected.error) {
      return { status: 'failed', message: `${input} expected ${display(expected)}; received ${display(actual)}.` };
    }
  }
  return { status: 'passed', message: `${fixtures.length} ${fixtures.length === 1 ? 'scenario' : 'scenarios'} passed.` };
}

async function verify(plan, onResult) {
  const results = new Map();
  let artifact;
  for (const action of actions.filter(item => plan.selected.has(item.id))) {
    if (action.needs.some(id => results.get(id)?.status !== 'passed')) {
      results.set(action.id, { status: 'blocked', message: 'An upstream action failed.' });
      onResult(results);
      continue;
    }
    const input = action.id === 'compile' ? [compiler, graph(plan.limit)] : [artifact.id, 'fixtures/1', consumers[action.id] || plan.limit];
    const key = JSON.stringify([action.id, input]);
    let result = cache.get(key);
    if (result) {
      result = { ...result, cached: true };
    } else if (action.id === 'compile') {
      artifact = await compile(plan.limit);
      result = { status: 'passed', message: `Built ${artifact.bytes.length} bytes · ${artifact.id.slice(0, 12)}`, artifact };
    } else {
      result = tests(action.id, artifact, plan.limit);
    }
    if (result.status === 'passed' && !result.cached) cache.set(key, result);
    artifact = result.artifact || artifact;
    results.set(action.id, result);
    onResult(results);
  }
  return { results, artifact, passed: [...results.values()].every(result => result.status === 'passed') };
}

async function record(plan, run, parents, branchVersion) {
  const major = Number(branchVersion.split('.')[0]);
  const version = plan.limit === plan.base.limit ? branchVersion : `${major + 1}.0.0`;
  const receipt = {
    parents,
    graph: graph(plan.limit),
    artifact: run.artifact.id,
    compiler,
    tests: [...run.results].map(([action, result]) => ({ action, status: result.status })),
    version,
  };
  const id = await digest(encoder.encode(JSON.stringify(receipt)));
  return { id, limit: plan.limit, version, receipt };
}

function refreshProposal() {
  const valid = $('limit').checkValidity();
  const current = proposal(valid ? $('limit').valueAsNumber : main.limit, main);
  renderPlan(current);
  $('run-commit').disabled = !valid || !current.selected.size;
}

async function tryCommit(replay) {
  const plan = replay ? lastProposal : proposal($('limit').valueAsNumber, main);
  if (!plan?.selected.size || busy || (!replay && !$('limit').checkValidity())) return;
  busy = true;
  $('run-commit').disabled = true;
  $('rerun').disabled = true;
  $('limit').disabled = true;
  document.querySelectorAll('[data-limit]').forEach(button => { button.disabled = true; });
  $('reset').disabled = true;
  setStatus($('commit-result'), 'Running the selected actions…');
  renderPlan(plan);
  try {
    const run = await verify(plan, results => renderPlan(plan, results));
    lastProposal = plan;
    $('rerun').hidden = false;
    const cached = [...run.results.values()].filter(result => result.cached).length;
    if (!run.passed) {
      setStatus($('commit-result'), `Commit blocked. main stays at ${main.id.slice(0, 12)} · ${cached} cache hits.`, 'fail');
    } else if (replay) {
      setStatus($('commit-result'), `Replay passed · ${cached} of ${run.results.size} actions from cache · main at ${main.id.slice(0, 12)}.`, 'pass');
    } else if (main.id === plan.base.id) {
      main = await record(plan, run, [plan.base.id], main.version);
      $('receipt-json').textContent = JSON.stringify({ revision: main.id, ...main.receipt }, null, 2);
      $('receipt').hidden = false;
      setStatus($('commit-result'), `Accepted ${main.id.slice(0, 12)} on main · v${main.version} · ${cached} cache hits.`, 'pass');
    }
  } catch (error) {
    setStatus($('commit-result'), `Verification failed. ${error.message}`, 'fail');
  } finally {
    busy = false;
    $('limit').disabled = false;
    document.querySelectorAll('[data-limit]').forEach(button => { button.disabled = false; });
    $('reset').disabled = false;
    $('rerun').disabled = false;
    $('run-commit').disabled = !$('limit').checkValidity() || $('limit').valueAsNumber === main.limit;
  }
}

function selectedResolution() {
  return document.querySelector('input[name="kg-merge-choice"]:checked');
}

async function resolveMerge() {
  const choice = selectedResolution();
  if (!choice || busy) return;
  busy = true;
  $('resolve').disabled = true;
  $('branches').disabled = true;
  $('reset').disabled = true;
  const plan = proposal(Number(choice.value), mergeMain, true);
  let accepted = false;
  try {
    const run = await verify(plan, () => {});
    if (run.passed) {
      mergeMain = await record(plan, run, ['short-timeouts@30000', 'batch-jobs@120000'], mergeMain.version);
      accepted = true;
      setStatus($('merge-result'), `Resolution accepted · ${mergeMain.limit.toLocaleString()} ms · ${mergeMain.id.slice(0, 12)} on merge-room/main.`, 'pass');
    } else {
      const failure = [...run.results.entries()].find(([, result]) => result.status === 'failed');
      const consumer = consumers[failure[0]]?.label || 'Conformance';
      setStatus($('merge-result'), `Merge blocked. ${consumer}: ${failure[1].message} merge-room/main stays at ${mergeMain.id.slice(0, 12)}.`, 'fail');
    }
  } catch (error) {
    setStatus($('merge-result'), `Merge verification failed. ${error.message}`, 'fail');
  } finally {
    busy = false;
    $('resolve').disabled = accepted;
    $('branches').disabled = accepted;
    $('reset').disabled = false;
  }
}

function editLimit() {
  renderGraph();
  refreshProposal();
  setStatus($('commit-result'), `Draft updated. main is at ${main.id.slice(0, 12)} · v${main.version}.`);
  $('rerun').hidden = true;
  runSample();
}

function resetWorkspace() {
  main = { limit: initialLimit, id: 'base', version: '1.0.0' };
  mergeMain = { ...main };
  cache.clear();
  lastProposal = undefined;
  $('limit').value = initialLimit;
  $('input').value = consumers.scheduler.input;
  if (selectedResolution()) selectedResolution().checked = false;
  $('resolve').disabled = true;
  $('branches').disabled = false;
  $('receipt').hidden = true;
  $('receipt').open = false;
  $('receipt-json').textContent = '';
  setStatus($('merge-result'), 'The merge is blocked until you choose a resolution.');
  editLimit();
}

$('input').addEventListener('input', runSample);
$('limit').addEventListener('input', editLimit);
$('compile').addEventListener('click', runSample);
$('reset').addEventListener('click', resetWorkspace);
$('run-commit').addEventListener('click', () => tryCommit(false));
$('rerun').addEventListener('click', () => tryCommit(true));
$('branches').addEventListener('change', () => { $('resolve').disabled = !selectedResolution(); });
$('resolve').addEventListener('click', resolveMerge);
for (const button of document.querySelectorAll('[data-limit]')) {
  button.addEventListener('click', () => {
    $('limit').value = button.dataset.limit;
    editLimit();
  });
}

const tabs = [...$('console').querySelectorAll('[role="tab"]')];
function openTab(activeTab, focus = false) {
  for (const tab of tabs) {
    const active = tab === activeTab;
    tab.setAttribute('aria-selected', String(active));
    tab.tabIndex = active ? 0 : -1;
    document.getElementById(tab.getAttribute('aria-controls')).hidden = !active;
  }
  if (focus) activeTab.focus();
}
for (const [index, tab] of tabs.entries()) {
  tab.addEventListener('click', () => openTab(tab));
  tab.addEventListener('keydown', event => {
    const navigation = { ArrowLeft: (index + tabs.length - 1) % tabs.length, ArrowRight: (index + 1) % tabs.length, Home: 0, End: tabs.length - 1 };
    if (!(event.key in navigation)) return;
    event.preventDefault();
    openTab(tabs[navigation[event.key]], true);
  });
}

$('scenario').textContent = `Scenario: a scheduler can wait 45 seconds
  Given the candidate duration skill
  When the scheduler parses "${consumers.scheduler.input}"
  Then the result is ${consumers.scheduler.value} milliseconds`;
renderGraph();
refreshProposal();
$('console').hidden = false;
runSample();
