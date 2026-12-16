'use strict';
// The Model router: policy loading, routing, escalation on failure and verify, the ledger
// and its cost-per-passing-task report. Agent CLIs are replaced by scripted fake processes.
const { test, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { EventEmitter } = require('node:events');

const router = require(path.resolve(__dirname, '../../../robos-agent-client/model-router'));
const runner = require(path.resolve(__dirname, '../../../robos-agent-client/work-task/runner'));
const oneShot = require(path.resolve(__dirname, '../../../robos-agent-client/one-shot'));

let dir;
const saved = {};
beforeEach(() => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-router-test-'));
  for (const k of ['ROBOS_MODEL_ROUTER_POLICY', 'ROBOS_MODEL_ROUTER_LEDGER', 'ROBOS_LITELLM_BIN']) saved[k] = process.env[k];
  process.env.ROBOS_MODEL_ROUTER_POLICY = path.join(dir, 'model-router.json');
  process.env.ROBOS_MODEL_ROUTER_LEDGER = path.join(dir, 'ledger.jsonl');
  // These tests cover the rules engine; LiteLLM has its own suite.
  process.env.ROBOS_LITELLM_BIN = path.join(dir, 'no-litellm');
});
afterEach(() => {
  for (const [k, v] of Object.entries(saved)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; }
  fs.rmSync(dir, { recursive: true, force: true });
});

const catalog = [
  { id: 'codex', available: false, models: [] },
  { id: 'claude', available: true, models: [{ id: 'opus' }, { id: 'sonnet' }, { id: 'haiku' }] },
  { id: 'copilot', available: true, models: [{ id: 'gpt-5-mini' }, { id: 'claude-sonnet-4.5' }] },
];

// Fake child process per call; `script` entries are { stdout, stderr, code } or a function of the call.
function fakeSpawn(script) {
  const calls = [];
  const spawnCLI = (bin, args, opts) => {
    const call = { bin, args, opts };
    calls.push(call);
    let step = script[Math.min(calls.length - 1, script.length - 1)];
    if (typeof step === 'function') step = step(call);
    const child = new EventEmitter();
    child.stdout = new EventEmitter();
    child.stderr = new EventEmitter();
    child.kill = () => {};
    setImmediate(() => {
      if (step.stdout) child.stdout.emit('data', step.stdout);
      if (step.stderr) child.stderr.emit('data', step.stderr);
      child.emit('close', step.code || 0);
    });
    return child;
  };
  return { spawnCLI, calls };
}
const claudeResult = (text, { error = false, cost = 0.01 } = {}) => JSON.stringify({
  type: 'result', is_error: error, result: text, total_cost_usd: cost,
  usage: { input_tokens: 100, output_tokens: 20, cache_read_input_tokens: 50, cache_creation_input_tokens: 0 },
}) + '\n';
const runAndWait = opts => new Promise(resolve => {
  const events = [];
  runner.start({ ...opts, onEvent: e => events.push(e), onExit: r => resolve({ ...r, events }) });
});
const common = { authenticate: () => {}, resolveBinary: id => `/bin/${id}`, catalog, guard: p => ({ blocked: false, text: p }) };

test('default roster uses the first signed-in agent with a small and a large model', () => {
  assert.deepStrictEqual(router.defaultRoster(catalog), {
    small: { agent: 'claude', model: 'haiku' }, large: { agent: 'claude', model: 'sonnet' },
  });
  const copilotOnly = catalog.map(p => p.id === 'claude' ? { ...p, available: false } : p);
  assert.deepStrictEqual(router.defaultRoster(copilotOnly), {
    small: { agent: 'copilot', model: 'gpt-5-mini' }, large: { agent: 'copilot', model: 'claude-sonnet-4.5' },
  });
  assert.strictEqual(router.defaultRoster([]), null);
});

test('policy files merge: defaults, then the user file, then the repo file', () => {
  fs.writeFileSync(process.env.ROBOS_MODEL_ROUTER_POLICY, JSON.stringify({ verify: 'npm test', routes: { plan: 'small' } }));
  const repo = path.join(dir, 'repo');
  fs.mkdirSync(path.join(repo, '.robos'), { recursive: true });
  fs.writeFileSync(path.join(repo, '.robos', 'model-router.json'), JSON.stringify({ verify: 'make check' }));
  const policy = router.loadPolicy({ cwd: repo });
  assert.strictEqual(policy.verify, 'make check');
  assert.strictEqual(policy.routes.plan, 'small');
  assert.strictEqual(policy.routes.implement, 'small', 'unset keys keep their defaults');
  assert.strictEqual(policy.sources.length, 2);
});

test('routes by kind of work, hard keywords and prompt length, or by a fixed assignment', () => {
  const policy = { ...router.DEFAULTS, roster: router.defaultRoster(catalog) };
  assert.strictEqual(router.route({ kind: 'implement', prompt: 'rename a variable', policy }).tier, 'small');
  assert.strictEqual(router.route({ kind: 'plan', prompt: 'plan it', policy }).tier, 'large');
  const hard = router.route({ kind: 'implement', prompt: 'Fix the race condition in the queue', policy });
  assert.strictEqual(hard.tier, 'large');
  assert.match(hard.reason, /race condition/);
  assert.strictEqual(router.route({ kind: 'one-shot', prompt: 'x'.repeat(13000), policy }).tier, 'large');
  assert.strictEqual(router.route({ kind: 'plan', prompt: 'p', policy, assignment: 'small' }).tier, 'small');
  assert.strictEqual(router.route({ kind: 'one-shot', prompt: 'p', policy, assignment: 'random', random: () => 0.9 }).tier, 'large');
  assert.strictEqual(router.route({ kind: 'one-shot', prompt: 'p', policy, assignment: 'random', random: () => 0.1 }).tier, 'small');
});

test('a work task that passes on the small tier is not escalated, and its usage is recorded', async () => {
  const { spawnCLI, calls } = fakeSpawn([{ stdout: claudeResult('Done.') }]);
  const res = await runAndWait({ ...common, provider: 'router', mode: 'implement', prompt: 'add a test', spawnCLI });
  assert.strictEqual(res.code, 0);
  assert.strictEqual(res.tier, 'small');
  assert.strictEqual(res.attempts, 1);
  assert.strictEqual(calls.length, 1);
  assert.strictEqual(calls[0].bin, '/bin/claude');
  assert.deepStrictEqual(calls[0].args.slice(calls[0].args.indexOf('--model'), calls[0].args.indexOf('--model') + 2), ['--model', 'haiku']);
  assert.ok(res.events.some(e => e.role === 'system' && /small tier/.test(e.text)));
  const ledger = router.readLedger();
  assert.strictEqual(ledger.length, 1);
  assert.deepStrictEqual(ledger[0].usage, { input: 100, output: 20, cacheRead: 50, cacheWrite: 0 });
  assert.strictEqual(ledger[0].costUsd, 0.01);
  assert.strictEqual(ledger[0].ok, true);
});

test('a failed small attempt escalates to the large tier with a note about the failure', async () => {
  const { spawnCLI, calls } = fakeSpawn([{ stdout: claudeResult('I could not do it', { error: true }), code: 1 }, { stdout: claudeResult('Fixed.', { cost: 0.05 }) }]);
  const res = await runAndWait({ ...common, provider: 'router', mode: 'implement', prompt: 'fix the bug', spawnCLI });
  assert.strictEqual(res.code, 0);
  assert.strictEqual(res.tier, 'large');
  assert.strictEqual(res.attempts, 2);
  assert.ok(calls[1].args.includes('sonnet'));
  assert.match(calls[1].args.at(-1), /^fix the bug[\s\S]*ROBOS MODEL ROUTER[\s\S]*failed/);
  assert.ok(res.events.some(e => /escalating to the large tier/.test(e.text)));
  const ledger = router.readLedger();
  assert.deepStrictEqual(ledger.map(e => [e.attempt, e.tier, e.ok]), [[1, 'small', false], [2, 'large', true]]);
  assert.strictEqual(ledger[0].task, ledger[1].task);
});

test('a failing verify command escalates, and a passing one finishes the task', async () => {
  fs.writeFileSync(process.env.ROBOS_MODEL_ROUTER_POLICY, JSON.stringify({ verify: 'npm test' }));
  let verifies = 0;
  const { spawnCLI, calls } = fakeSpawn([call => {
    if (call.bin === 'sh') { verifies++; return verifies === 1 ? { stdout: '1 failing', code: 1 } : { stdout: 'all passing' }; }
    return { stdout: claudeResult('Done.') };
  }]);
  const res = await runAndWait({ ...common, provider: 'router', mode: 'implement', prompt: 'add feature', cwd: dir, spawnCLI });
  assert.strictEqual(res.code, 0);
  assert.strictEqual(res.tier, 'large');
  assert.deepStrictEqual(calls.map(c => c.bin), ['/bin/claude', 'sh', '/bin/claude', 'sh']);
  assert.deepStrictEqual(calls[1].args, ['-c', 'npm test']);
  assert.match(calls[2].args.at(-1), /verify command "npm test" failed[\s\S]*1 failing/);
  assert.deepStrictEqual(router.readLedger().map(e => e.verify), [{ ok: false }, { ok: true }]);
});

test('fixed assignments never escalate', async () => {
  const { spawnCLI, calls } = fakeSpawn([{ stdout: '', code: 1 }]);
  const res = await runAndWait({ ...common, provider: 'router', model: 'small', mode: 'implement', prompt: 'x', spawnCLI });
  assert.notStrictEqual(res.code, 0);
  assert.strictEqual(calls.length, 1);
  assert.strictEqual(router.readLedger()[0].assignment, 'small');
});

test('stopping a routed run stops the current attempt and does not escalate', async () => {
  const kills = [];
  const spawnCLI = () => {
    const child = new EventEmitter();
    child.stdout = new EventEmitter(); child.stderr = new EventEmitter();
    child.kill = () => { kills.push(1); setImmediate(() => child.emit('close', 143)); };
    return child;
  };
  let run;
  const done = new Promise(resolve => { run = runner.start({ ...common, provider: 'router', mode: 'implement', prompt: 'x', spawnCLI, onExit: resolve }); });
  await new Promise(r => setTimeout(r, 20));
  run.child.kill();
  const res = await done;
  assert.strictEqual(kills.length, 1);
  assert.strictEqual(res.attempts, 1);
  assert.strictEqual(router.readLedger()[0].stopped, true);
});

test('the advisor setting adds --advisor for Claude Code tiers', async () => {
  fs.writeFileSync(process.env.ROBOS_MODEL_ROUTER_POLICY, JSON.stringify({ advisor: { model: 'opus' } }));
  const { spawnCLI, calls } = fakeSpawn([{ stdout: claudeResult('ok') }]);
  await runAndWait({ ...common, provider: 'router', mode: 'implement', prompt: 'x', spawnCLI });
  const at = calls[0].args.indexOf('--advisor');
  assert.deepStrictEqual(calls[0].args.slice(at, at + 2), ['--advisor', 'opus']);
});

test('one-shot requests route through the policy and escalate when the small model fails', async () => {
  const { spawnCLI, calls } = fakeSpawn([{ stdout: claudeResult('', { error: true }), code: 1 }, { stdout: claudeResult('The answer.') }]);
  const res = await oneShot.ask({ provider: 'router', prompt: 'summarize', spawnCLI, authenticate: () => {}, binary: '/bin/claude', catalog });
  assert.strictEqual(res.ok, true);
  assert.strictEqual(res.text, 'The answer.');
  assert.strictEqual(res.provider, 'router');
  assert.strictEqual(res.tier, 'large');
  assert.ok(calls[0].args.includes('json'), 'Claude Code is asked for JSON so usage is recorded');
  assert.ok(calls[0].args.includes('haiku'));
  assert.strictEqual(router.readLedger().length, 2);
});

test('report gives pass rate and cost per passing task by assignment', () => {
  const rows = router.report([
    { task: 'a', assignment: 'policy', attempt: 1, ok: false, costUsd: 0.01, usage: { input: 10, output: 1 } },
    { task: 'a', assignment: 'policy', attempt: 2, ok: true, costUsd: 0.05, usage: { input: 30, output: 3 } },
    { task: 'b', assignment: 'policy', attempt: 1, ok: true, costUsd: 0.01 },
    { task: 'c', assignment: 'random', attempt: 1, ok: false, costUsd: 0.02 },
  ]);
  const policy = rows.find(r => r.assignment === 'policy');
  assert.strictEqual(policy.tasks, 2);
  assert.strictEqual(policy.passed, 2);
  assert.strictEqual(policy.escalated, 1);
  assert.strictEqual(policy.input, 40);
  assert.ok(Math.abs(policy.costPerPassingTask - 0.035) < 1e-9);
  assert.strictEqual(rows.find(r => r.assignment === 'random').costPerPassingTask, null);
  assert.match(router.formatReport(rows), /USD per passing task/);
});

test('the selector entry lists the assignments and reports a roster agent that is not signed in', () => {
  const item = router.option(catalog);
  assert.strictEqual(item.id, 'router');
  assert.strictEqual(item.available, true);
  assert.deepStrictEqual(item.models.map(m => m.id), ['small', 'large', 'random']);
  assert.match(item.hint, /Small: claude · haiku/);
  fs.writeFileSync(process.env.ROBOS_MODEL_ROUTER_POLICY, JSON.stringify({ roster: { small: { agent: 'codex', model: 'gpt-5-mini' }, large: { agent: 'claude', model: 'opus' } } }));
  const blocked = router.option(catalog);
  assert.strictEqual(blocked.available, false);
  assert.match(blocked.error, /codex/);
});
