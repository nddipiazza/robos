const $ = id => document.getElementById(`kg-${id}`);
const encoder = new TextEncoder();
const units = { ms: 1, s: 1000, m: 60000 };
const initialLimit = 60000;
const compiler = 'duration-wasm/1';
const consumers = {
  scheduler: {
    label: 'Scheduler',
    gherkin: 'Scenario: a scheduler can wait 45 seconds\n  Given the candidate duration skill\n  When the scheduler parses "45s"\n  Then the result is 45000 milliseconds',
  },
  reminder: {
    label: 'Reminder',
    gherkin: 'Scenario: a reminder can wait 30 seconds\n  Given the candidate duration skill\n  When the scheduler parses "30s"\n  Then the result is 30000 milliseconds',
  },
};
const mergeDefaults = { ours: 30000, theirs: 120000 };
const actions = [
  { id: 'compile', label: 'Compile duration rules', needs: [], reason: 'Reads the changed limit clause.' },
  { id: 'contract', label: 'Parser conformance', needs: ['compile'], reason: 'Checks exact limit, over-limit, units, and invalid input.' },
  { id: 'link-scheduler', label: 'Bind the scheduler to the parser', needs: ['compile'], reason: 'The scheduler depends on parse-duration.' },
  { id: 'scheduler', label: 'Scheduler scenario', needs: ['link-scheduler'], reason: 'The scheduler parses its configured 45-second interval.' },
  { id: 'reminder', label: 'Reminder scenario', needs: ['link-scheduler'], reason: 'The reminder uses the scheduler with a 30-second interval.' },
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
    '@context': {
      '@vocab': 'https://rowbose.com/kgraphit/vocab#',
      unitFactors: { '@type': '@json' },
    },
    '@id': 'urn:commons:skill:parse-duration',
    '@type': 'SkillContract',
    input: 'duration: string',
    output: 'milliseconds: integer',
    unitFactors: units,
    rule: {
      '@id': 'urn:commons:skill:parse-duration#maximum',
      maximumMilliseconds: limit,
      onViolation: 'OUT_OF_RANGE',
    },
    errors: ['INVALID_FORMAT', 'UNKNOWN_UNIT', 'OUT_OF_RANGE'],
  };
}

function renderGraph() {
  const valid = $('limit').checkValidity();
  $('graph').textContent = valid ? JSON.stringify(graph($('limit').valueAsNumber), null, 2) : 'Enter a whole number from 1,000 to 600,000.';
  $('compile').disabled = !valid;
  for (const button of document.querySelectorAll('[data-limit]')) {
    button.setAttribute('aria-pressed', String(valid && Number(button.dataset.limit) === $('limit').valueAsNumber));
  }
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
    setStatus($('result'), display(result), result.error ? 'fail' : 'pass');
    $('download').title = `${artifact.bytes.length} bytes, SHA-256 ${artifact.id}`;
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
  $('change-summary').textContent = plan.selected.size
    ? `Maximum ${plan.base.limit.toLocaleString()} → ${plan.limit.toLocaleString()} ms · base ${plan.base.id.slice(0, 12)}. The guaranteed result changes, so this demo proposes a new major version.`
    : `The draft matches main at ${plan.base.id.slice(0, 12)}. Change the maximum duration to prepare a revision.`;
  $('dag').replaceChildren(...actions.map(action => {
    const item = document.createElement('li');
    const label = document.createElement('strong');
    const reason = document.createElement('small');
    const badge = document.createElement('span');
    const result = results.get(action.id);
    const status = result?.cached ? 'cached' : result?.status || (plan.selected.has(action.id) ? 'queued' : 'skipped');
    item.dataset.state = status;
    label.textContent = action.label;
    reason.textContent = result?.message ? [action.reason, result.message].join(' ') : action.reason;
    badge.textContent = { queued: 'Will run', skipped: 'Unaffected', passed: 'Passed', failed: 'Failed', blocked: 'Blocked', cached: 'Reused' }[status];
    item.append(label, badge, reason);
    return item;
  }));
}

function scenarioFixture(gherkin) {
  const [heading, given, when, then, ...rest] = gherkin.split('\n').map(line => line.trim());
  const input = /^When the scheduler parses "([^"]+)"$/.exec(when);
  const value = /^Then the result is ([0-9]+) milliseconds$/.exec(then);
  if (!heading.startsWith('Scenario: ') || given !== 'Given the candidate duration skill' || !input || !value || rest.length) {
    throw new Error('Consumer scenario contains an unbound step.');
  }
  return [input[1], { value: Number(value[1]) }];
}

function conformanceFixtures(limit) {
  return [
    ['1s', { value: 1000 }],
    [limit + 'ms', { value: limit }],
    [(limit + 1) + 'ms', { error: 'OUT_OF_RANGE' }],
    ['999999999m', { error: 'OUT_OF_RANGE' }],
    ['2h', { error: 'UNKNOWN_UNIT' }],
    ['1.5s', { error: 'INVALID_FORMAT' }],
  ];
}

function runFixtures(fixtures, evaluate) {
  const cases = fixtures.map(([input, expected]) => {
    const actual = evaluate(input);
    const passes = actual.value === expected.value && actual.error === expected.error;
    return { input, expected: display(expected), actual: display(actual), passes };
  });
  const failed = cases.find(result => !result.passes);
  if (failed) {
    return { status: 'failed', message: failed.input + ' expected ' + failed.expected + '; received ' + failed.actual + '.', cases };
  }
  const description = cases.length === 1 ? 'scenario passed.' : 'scenarios passed.';
  return { status: 'passed', message: cases.length + ' ' + description, cases };
}

function describeAction({ id }, plan, results) {
  if (id === 'compile') {
    return {
      inputs: [compiler, graph(plan.limit)],
      run: async () => {
        const artifact = await compile(plan.limit);
        return { status: 'passed', message: 'Built ' + artifact.bytes.length + ' bytes. SHA-256 begins ' + artifact.id.slice(0, 12) + '.', artifact };
      },
    };
  }
  const artifact = results.get('compile').artifact;
  if (id === 'link-scheduler') {
    return {
      inputs: [artifact.id, 'scheduler-adapter/1'],
      run: () => ({ status: 'passed', message: 'The scheduler now evaluates durations with this artifact.', schedule: input => parse(artifact, input) }),
    };
  }
  const isConformance = id === 'contract';
  const fixtures = isConformance ? conformanceFixtures(plan.limit) : [scenarioFixture(consumers[id].gherkin)];
  const evaluator = isConformance ? input => parse(artifact, input) : results.get('link-scheduler').schedule;
  return {
    inputs: [artifact.id, isConformance ? 'parser-runner/1' : 'scheduler-adapter/1', fixtures],
    run: () => runFixtures(fixtures, evaluator),
  };
}

async function verify(plan, onResult = () => {}) {
  const results = new Map();
  for (const action of actions.filter(item => plan.selected.has(item.id))) {
    if (action.needs.some(id => results.get(id)?.status !== 'passed')) {
      results.set(action.id, { status: 'blocked', message: 'An upstream build action failed.' });
      onResult(results);
      continue;
    }
    const { inputs, run } = describeAction(action, plan, results);
    const key = JSON.stringify([action.id, ...inputs]);
    const previous = cache.get(key);
    const result = previous ? { ...previous, cached: true } : await run();
    if (result.status === 'passed' && !previous) cache.set(key, result);
    results.set(action.id, result);
    onResult(results);
  }
  return { results, artifact: results.get('compile').artifact, passed: [...results.values()].every(result => result.status === 'passed') };
}

function evidence(run) {
  return [...run.results].map(([action, result]) => ({ action, status: result.status, cases: result.cases }));
}

function renderTestRows(run) {
  const rows = [];
  for (const action of actions) {
    for (const item of run.results.get(action.id)?.cases || []) {
      const row = document.createElement('tr');
      const heading = document.createElement('th');
      heading.scope = 'row';
      heading.textContent = action.label;
      row.append(heading);
      for (const value of [item.input, item.expected, item.actual]) {
        const cell = document.createElement('td');
        cell.textContent = value;
        row.append(cell);
      }
      row.lastElementChild.dataset.state = item.passes ? 'pass' : 'fail';
      rows.push(row);
    }
  }
  $('test-rows').replaceChildren(...rows);
  $('results').hidden = !rows.length;
}

async function record(plan, run, parents, branchVersion) {
  const major = Number(branchVersion.split('.')[0]);
  const version = plan.limit === plan.base.limit ? branchVersion : `${major + 1}.0.0`;
  const receipt = {
    parents,
    graph: graph(plan.limit),
    artifact: run.artifact.id,
    compiler,
    changes: [{ entity: 'urn:commons:skill:parse-duration#maximum', before: plan.base.limit, after: plan.limit }],
    checks: evidence(run),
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
    renderTestRows(run);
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

function compareBranches() {
  if (!$('ours').checkValidity() || !$('theirs').checkValidity()) return undefined;
  const ours = $('ours').valueAsNumber;
  const theirs = $('theirs').valueAsNumber;
  const competing = ours !== theirs && ours !== initialLimit && theirs !== initialLimit;
  return {
    competing,
    automatic: competing ? undefined : (ours === initialLimit ? theirs : ours),
    base: { ref: 'base', maximumMilliseconds: initialLimit },
    ours: { ref: 'short-timeouts', maximumMilliseconds: ours },
    theirs: { ref: 'batch-jobs', maximumMilliseconds: theirs },
  };
}

function refreshMerge() {
  const current = compareBranches();
  if (selectedResolution()) selectedResolution().checked = false;
  $('branches').hidden = !current?.competing;
  $('merge-evidence').hidden = true;
  $('merge-evidence').open = false;
  $('resolve').disabled = !current || current.competing;
  if (!current) {
    setStatus($('merge-result'), 'Enter both limits as whole milliseconds from 1,000 to 600,000.', 'fail');
  } else if (current.competing) {
    for (const side of ['ours', 'theirs']) {
      $('choose-' + side).value = current[side].maximumMilliseconds;
      $(side + '-choice').textContent = 'Use ' + current[side].maximumMilliseconds.toLocaleString('en-US') + ' ms';
    }
    setStatus($('merge-result'), 'Both branches edited the same clause. Choose a resolution before testing it.', 'fail');
  } else {
    setStatus($('merge-result'), 'The three-way comparison resolves this clause to ' + current.automatic.toLocaleString('en-US') + ' ms. The candidate is ready to test.');
  }
}

function setMergeControls(disabled, accepted = false) {
  $('ours').disabled = disabled || accepted;
  $('theirs').disabled = disabled || accepted;
  $('branches').disabled = disabled || accepted;
  $('reset-merge').disabled = disabled;
}

function resetMerge() {
  mergeMain = { limit: initialLimit, id: 'base', version: '1.0.0' };
  $('ours').value = mergeDefaults.ours;
  $('theirs').value = mergeDefaults.theirs;
  $('merge-json').textContent = '';
  setMergeControls(false);
  refreshMerge();
}

async function resolveMerge() {
  const comparison = compareBranches();
  const choice = selectedResolution();
  if (!comparison || (comparison.competing && !choice) || busy) return;
  const candidate = comparison.competing ? Number(choice.value) : comparison.automatic;
  busy = true;
  $('resolve').disabled = true;
  $('reset').disabled = true;
  setMergeControls(true);
  const plan = proposal(candidate, mergeMain, true);
  let accepted = false;
  try {
    const run = await verify(plan);
    let acceptedRevision;
    if (run.passed) {
      const parents = [comparison.ours, comparison.theirs].map(branch => branch.ref + '@' + branch.maximumMilliseconds);
      mergeMain = await record(plan, run, parents, mergeMain.version);
      accepted = true;
      acceptedRevision = mergeMain.id;
      setStatus($('merge-result'), 'Resolution accepted. Maximum ' + mergeMain.limit.toLocaleString() + ' ms. Revision ' + mergeMain.id.slice(0, 12) + '.', 'pass');
    } else {
      const failure = [...run.results.entries()].find(([, result]) => result.status === 'failed');
      const consumer = consumers[failure[0]]?.label || 'Conformance';
      setStatus($('merge-result'), 'Merge blocked. ' + consumer + ': ' + failure[1].message + ' The merge branch stays at ' + mergeMain.id.slice(0, 12) + '.', 'fail');
    }
    $('merge-json').textContent = JSON.stringify({ ...comparison, resolutionMilliseconds: plan.limit, revision: acceptedRevision, checks: evidence(run) }, null, 2);
    $('merge-evidence').hidden = false;
  } catch (error) {
    setStatus($('merge-result'), 'Merge verification failed. ' + error.message, 'fail');
  } finally {
    busy = false;
    $('resolve').disabled = accepted;
    $('reset').disabled = false;
    setMergeControls(false, accepted);
  }
}

function editLimit() {
  renderGraph();
  refreshProposal();
  setStatus($('commit-result'), `Draft updated. main is at ${main.id.slice(0, 12)} · v${main.version}.`);
  $('rerun').hidden = true;
  $('results').hidden = true;
  $('results').open = false;
  runSample();
}

function resetWorkspace() {
  main = { limit: initialLimit, id: 'base', version: '1.0.0' };
  cache.clear();
  lastProposal = undefined;
  $('limit').value = initialLimit;
  $('input').value = scenarioFixture(consumers.scheduler.gherkin)[0];
  resetMerge();
  $('receipt').hidden = true;
  $('receipt').open = false;
  $('receipt-json').textContent = '';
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
$('ours').addEventListener('input', refreshMerge);
$('theirs').addEventListener('input', refreshMerge);
$('reset-merge').addEventListener('click', resetMerge);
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

$('scenario').textContent = consumers.scheduler.gherkin;
renderGraph();
refreshProposal();
resetMerge();
$('console').hidden = false;
runSample();
