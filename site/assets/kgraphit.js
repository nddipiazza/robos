const $ = id => document.getElementById(`kg-${id}`);
const encoder = new TextEncoder();
const currency = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD' });
const cart = 6000;
const fee = 500;
const originalMinimum = 5000;
const proposedMinimum = 7500;
const compiler = 'shipping-wasm/1';
const initial = { policy: originalMinimum, advertised: originalMinimum };
const cache = new Map();
let accepted = initial;
let lastRun;
let artifactUrl;
let busy = false;

const money = amount => currency.format(amount / 100);
const shipping = amount => amount === 0 ? 'Free' : money(amount);
const minimumLabel = amount => amount % 100 === 0 ? `$${amount / 100}` : money(amount);

function signedBytes(value) {
  const bytes = [];
  let more;
  do {
    const chunk = value & 0x7f;
    value >>= 7;
    more = !((value === 0 && !(chunk & 0x40)) || (value === -1 && (chunk & 0x40)));
    bytes.push(chunk | (more ? 0x80 : 0));
  } while (more);
  return bytes;
}

function compileBytes(minimum) {
  // All sections in this fixed module fit in a one-byte unsigned length.
  const section = (id, body) => [id, body.length, ...body];
  const name = [...encoder.encode('shipping_cost')];
  const body = [0,
    // A negative subtotal returns the error sentinel. Otherwise compare with the compiled threshold.
    0x20, 0, 0x41, 0, 0x48, 0x04, 0x7f, 0x41, 0x7f, 0x05,
    0x20, 0, 0x41, ...signedBytes(minimum), 0x4e, 0x04, 0x7f,
    0x41, 0, 0x05, 0x41, ...signedBytes(fee), 0x0b, 0x0b, 0x0b];
  return Uint8Array.from([
    0x00, 0x61, 0x73, 0x6d, 1, 0, 0, 0,
    ...section(1, [1, 0x60, 1, 0x7f, 1, 0x7f]),
    ...section(3, [1, 0]),
    ...section(7, [1, name.length, ...name, 0, 0]),
    ...section(10, [1, body.length, ...body]),
  ]);
}

async function digest(bytes) {
  const hash = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, '0')).join('');
}

async function compile(minimum) {
  const bytes = compileBytes(minimum);
  const { instance } = await WebAssembly.instantiate(bytes);
  return { bytes, id: await digest(bytes), quote: instance.exports.shipping_cost };
}

function graph(candidate) {
  return {
    '@context': { '@vocab': 'https://rowbose.com/kgraphit/vocab#' },
    '@graph': [
      {
        '@id': 'urn:commons:skill:shipping-quote',
        '@type': 'ShippingQuote',
        input: 'subtotalCents: nonnegative i32',
        returns: 'shippingCents: nonnegative i32, or INVALID_SUBTOTAL',
        currency: 'USD',
        freeShippingAtCents: candidate.policy,
        standardFeeCents: fee,
      },
      {
        '@id': 'urn:store:checkout:shipping-promise',
        '@type': 'StorefrontPromise',
        freeShippingAtCents: candidate.advertised,
        uses: { '@id': 'urn:commons:skill:shipping-quote' },
      },
    ],
  };
}

function checkoutCase(advertised) {
  // This expectation belongs to the storefront, independently of the compiled shipping policy.
  const expected = cart >= advertised ? 0 : fee;
  return {
    input: cart,
    expected,
    gherkin: `Scenario: The checkout honors the storefront promise\n  Given the storefront advertises free shipping at ${minimumLabel(advertised)}\n  When a customer checks out with a ${minimumLabel(cart)} cart\n  Then shipping costs ${money(expected)}`,
  };
}

async function action(name, inputs, work) {
  const key = JSON.stringify([name, inputs]);
  if (cache.has(key)) return { ...cache.get(key), cached: true };
  const result = await work();
  if (result.passed) cache.set(key, result);
  return result;
}

function check(artifact, input, expected) {
  const actual = artifact.quote(input);
  return { input, expected, actual, passed: actual === expected };
}

async function verify(candidate) {
  const compileResult = await action('compile', [compiler, candidate.policy, fee], async () => ({
    passed: true,
    artifact: await compile(candidate.policy),
  }));
  const { artifact } = compileResult;
  const fixtures = [[-1, -1], [0, fee], [candidate.policy - 1, fee], [candidate.policy, 0], [candidate.policy + 1, 0]];
  const policy = await action('shipping policy tests', [artifact.id, fixtures], () => {
    const cases = fixtures.map(([input, expected]) => check(artifact, input, expected));
    return { passed: cases.every(result => result.passed), cases };
  });
  const { input, expected, gherkin } = checkoutCase(candidate.advertised);
  const checkout = await action('checkout test', [artifact.id, input, expected, gherkin], () => check(artifact, input, expected));
  return { artifact, compileResult, policy, checkout, passed: policy.passed && checkout.passed };
}

function renderContract(candidate) {
  $('graph').textContent = JSON.stringify(graph(candidate), null, 2);
  $('scenario').textContent = checkoutCase(candidate.advertised).gherkin;
}

function renderAccepted() {
  $('promise').textContent = `Free shipping on orders of ${minimumLabel(accepted.advertised)} or more`;
  $('current-shipping').textContent = shipping(cart >= accepted.policy ? 0 : fee);
}

function buildTableRow(test, expected, actual, passed) {
  const row = document.createElement('tr');
  const title = document.createElement('th');
  title.scope = 'row';
  title.textContent = test;
  row.append(title);
  for (const value of [expected, actual]) {
    const cell = document.createElement('td');
    cell.textContent = value;
    row.append(cell);
  }
  row.lastElementChild.dataset.state = passed ? 'pass' : 'fail';
  return row;
}

function renderRun(candidate, run, replay) {
  $('outcome-rows').replaceChildren(
    buildTableRow('Shipping calculator', `Free at ${minimumLabel(candidate.policy)} and up`, run.policy.passed ? `Passed all ${run.policy.cases.length} checks` : 'Failed a policy check', run.policy.passed),
    buildTableRow('Checkout with a $60 cart', shipping(run.checkout.expected), shipping(run.checkout.actual), run.checkout.passed),
  );
  $('outcome').dataset.state = run.passed ? 'pass' : 'fail';
  if (run.passed) {
    $('outcome-title').textContent = replay ? 'The tests still pass' : 'Change accepted';
    $('outcome-text').textContent = 'The storefront and checkout agree. Free shipping starts at $75, so this $60 cart now costs $5 to ship.';
  } else {
    $('outcome-title').textContent = 'Change blocked';
    $('outcome-text').textContent = 'The calculator follows the new $75 rule. Checkout still promised free shipping on this $60 cart, but the new calculator charges $5. The live rule stays at $50.';
  }
  $('outcome').hidden = false;
}

async function renderEvidence(candidate, run, replay) {
  renderContract(candidate);
  const rows = [
    ['Compile the shipping rule', run.compileResult.cached ? 'Reused' : 'Built'],
    ['Shipping calculator tests', run.policy.cached ? 'Reused' : run.policy.passed ? 'Passed' : 'Failed'],
    ['Checkout test', run.checkout.cached ? 'Reused' : run.checkout.passed ? 'Passed' : 'Failed'],
    ['Sales tax calculation', 'Not affected'],
  ];
  $('actions-ran').replaceChildren(...rows.map(([name, status]) => {
    const item = document.createElement('li');
    item.textContent = `${name}: ${status}`;
    return item;
  }));
  if (artifactUrl) URL.revokeObjectURL(artifactUrl);
  artifactUrl = URL.createObjectURL(new Blob([run.artifact.bytes], { type: 'application/wasm' }));
  $('download').href = artifactUrl;
  $('download').hidden = false;
  $('evidence').hidden = false;
  $('receipt').hidden = !run.passed;
  if (!run.passed || replay) return;
  const record = {
    parent: 'initial-shipping-policy',
    version: '2.0.0',
    compiler,
    contract: graph(candidate),
    artifactSha256: run.artifact.id,
    checkout: run.checkout,
    policyTests: run.policy.cases,
  };
  const revision = await digest(encoder.encode(JSON.stringify(record)));
  $('receipt-json').textContent = JSON.stringify({ revision, ...record }, null, 2);
}

async function runProposal(candidate, replay = false) {
  if (busy) return;
  busy = true;
  $('run').disabled = true;
  $('fix').disabled = true;
  $('reset').disabled = true;
  $('rerun').disabled = true;
  try {
    const run = await verify(candidate);
    lastRun = candidate;
    if (run.passed && !replay) {
      accepted = candidate;
      renderAccepted();
    }
    renderRun(candidate, run, replay);
    $('run').hidden = true;
    $('fix').hidden = run.passed;
    $('reset').hidden = false;
    await renderEvidence(candidate, run, replay);
  } catch (error) {
    $('outcome-title').textContent = 'The example could not run';
    $('outcome-text').textContent = error.message;
    $('outcome').hidden = false;
  } finally {
    busy = false;
    $('run').disabled = false;
    $('fix').disabled = false;
    $('reset').disabled = false;
    $('rerun').disabled = false;
  }
}

function reset() {
  accepted = initial;
  lastRun = undefined;
  cache.clear();
  $('run').hidden = false;
  $('fix').hidden = true;
  $('reset').hidden = true;
  $('outcome').hidden = true;
  $('evidence').hidden = true;
  $('technical').open = false;
  renderAccepted();
  renderContract({ policy: proposedMinimum, advertised: originalMinimum });
}

async function resolve() {
  const choice = document.querySelector('input[name="kg-merge-choice"]:checked');
  if (!choice || busy) return;
  busy = true;
  $('resolve').disabled = true;
  try {
    const run = await verify({ policy: Number(choice.value), advertised: originalMinimum });
    $('merge-result').textContent = run.passed
      ? `Merge can proceed. Shipping is still free on the $60 cart, as the storefront promises.`
      : `Merge blocked. The storefront promised free shipping on the $60 cart, but this rule charges ${money(run.checkout.actual)}.`;
    $('merge-result').dataset.state = run.passed ? 'pass' : 'fail';
  } catch (error) {
    $('merge-result').textContent = 'Merge test could not run. ' + error.message;
  } finally {
    busy = false;
    $('resolve').disabled = false;
  }
}

$('run').addEventListener('click', () => runProposal({ policy: proposedMinimum, advertised: originalMinimum }));
$('fix').addEventListener('click', () => runProposal({ policy: proposedMinimum, advertised: proposedMinimum }));
$('rerun').addEventListener('click', () => { if (lastRun) runProposal(lastRun, true); });
$('reset').addEventListener('click', reset);
$('resolve').addEventListener('click', resolve);
$('merge-demo').addEventListener('change', () => { $('resolve').disabled = false; });
reset();
$('console').hidden = false;
