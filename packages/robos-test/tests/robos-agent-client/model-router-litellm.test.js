'use strict';
// The Model router's LiteLLM engine: engine choice, the generated proxy config, Claude Code
// runs pointed at the proxy, per-call ledger totals and escalation. The last test starts a
// real LiteLLM proxy with mock model responses when ROBOS_LITELLM_BIN names a litellm binary.
const { test, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const net = require('node:net');
const { EventEmitter } = require('node:events');

const router = require(path.resolve(__dirname, '../../../robos-agent-client/model-router'));
const litellm = require(path.resolve(__dirname, '../../../robos-agent-client/litellm'));
const runner = require(path.resolve(__dirname, '../../../robos-agent-client/work-task/runner'));

const REAL_BIN = process.env.ROBOS_LITELLM_BIN;
const ENV_KEYS = ['ROBOS_MODEL_ROUTER_POLICY', 'ROBOS_MODEL_ROUTER_LEDGER', 'ROBOS_MODEL_ROUTER_CALLS', 'ROBOS_MODEL_ROUTER_DIR', 'ROBOS_LITELLM_BIN'];
let dir;
const saved = {};
beforeEach(() => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-litellm-test-'));
  for (const k of ENV_KEYS) saved[k] = process.env[k];
  process.env.ROBOS_MODEL_ROUTER_POLICY = path.join(dir, 'model-router.json');
  process.env.ROBOS_MODEL_ROUTER_LEDGER = path.join(dir, 'ledger.jsonl');
  process.env.ROBOS_MODEL_ROUTER_CALLS = path.join(dir, 'calls.jsonl');
  process.env.ROBOS_MODEL_ROUTER_DIR = path.join(dir, 'state');
  process.env.ROBOS_LITELLM_BIN = path.join(dir, 'litellm');
  fs.writeFileSync(process.env.ROBOS_LITELLM_BIN, '#!/bin/sh\n', { mode: 0o755 });
});
afterEach(() => {
  for (const [k, v] of Object.entries(saved)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; }
  fs.rmSync(dir, { recursive: true, force: true });
});

const withKey = { hasKey: p => p === 'anthropic', readKey: p => (p === 'anthropic' ? 'sk-ant-test' : '') };
const noKeys = { hasKey: () => false, readKey: () => '' };
const ready = () => litellm.status({}, { creds: withKey });

test('status needs the litellm binary and an API key for the default Claude models', () => {
  const st = ready();
  assert.strictEqual(st.ready, true);
  assert.deepStrictEqual(st.models, { small: 'anthropic/claude-haiku-5-5', large: 'anthropic/claude-sonnet-5-5' });
  assert.match(litellm.status({}, { creds: noKeys }).reason, /Anthropic API key/);
  const openai = litellm.status({ models: { small: 'openai/gpt-5-mini', large: 'anthropic/claude-sonnet-5-5' } }, { creds: withKey });
  assert.deepStrictEqual(openai.missingKeys, ['openai']);
  assert.strictEqual(litellm.status({ models: { small: 'ollama/qwen3-coder', large: 'anthropic/claude-sonnet-5-5' } }, { creds: withKey }).ready, true, 'Ollama needs no key');
  process.env.ROBOS_LITELLM_BIN = path.join(dir, 'missing');
  assert.match(litellm.status({}, { creds: withKey }).reason, /not installed/);
});

test('engine auto picks LiteLLM when it can run and the rules engine otherwise', () => {
  const st = ready();
  assert.strictEqual(router.chooseEngine({ engine: 'auto' }, { status: st, claude: true }).engine, 'litellm');
  const fallback = router.chooseEngine({ engine: 'auto' }, { status: litellm.status({}, { creds: noKeys }), claude: true });
  assert.strictEqual(fallback.engine, 'rules');
  assert.match(fallback.reason, /LiteLLM is not used/);
  assert.strictEqual(router.chooseEngine({ engine: 'auto' }, { status: st, claude: false }).engine, 'rules');
  assert.strictEqual(router.chooseEngine({ engine: 'rules' }, { status: st, claude: true }).engine, 'rules');
  assert.throws(() => router.chooseEngine({ engine: 'litellm' }, { status: litellm.status({}, { creds: noKeys }), claude: true }), /asks for LiteLLM/);
});

test('the proxy config routes robos-auto through the complexity router and logs calls', () => {
  const config = litellm.buildConfig({ tiers: { MEDIUM: 'large' } }, { models: ready().models, masterKey: 'sk-robos-x' });
  const byName = Object.fromEntries(config.model_list.map(m => [m.model_name, m.litellm_params]));
  assert.deepStrictEqual(byName['robos-small'], { model: 'anthropic/claude-haiku-5-5', api_key: 'os.environ/ANTHROPIC_API_KEY' });
  assert.strictEqual(byName['robos-auto'].model, 'auto_router/complexity_router');
  assert.deepStrictEqual(byName['robos-auto'].complexity_router_config.tiers, { SIMPLE: 'robos-small', MEDIUM: 'robos-large', COMPLEX: 'robos-large', REASONING: 'robos-large' });
  assert.strictEqual(config.litellm_settings.callbacks, 'robos_ledger.handler');
  assert.strictEqual(config.general_settings.master_key, 'sk-robos-x');
});

test('litellm.classifier switches the complexity router classifier and fills in what it needs', () => {
  assert.deepStrictEqual(litellm.classifierConfig({}), { classifier_type: 'heuristic' });
  assert.deepStrictEqual(litellm.classifierConfig({ classifier: 'heuristic_first' }), {
    classifier_type: 'heuristic_first', heuristic_first_max_tier: 'MEDIUM', classifier_llm_config: { model: 'robos-small' },
  });
  assert.deepStrictEqual(litellm.classifierConfig({ classifier: 'llm', classifierModel: 'large' }).classifier_llm_config, { model: 'robos-large' });
  assert.throws(() => litellm.classifierConfig({ classifier: 'magic' }), /Unknown LiteLLM classifier "magic"/);
  const config = litellm.buildConfig({ classifier: 'hybrid', complexityRouter: { hybrid_boundary_margin: 0.08 } }, { models: ready().models, masterKey: 'k' });
  const cr = config.model_list.find(m => m.model_name === 'robos-auto').litellm_params.complexity_router_config;
  assert.strictEqual(cr.classifier_type, 'hybrid');
  assert.strictEqual(cr.hybrid_boundary_margin, 0.08, 'complexityRouter overrides the classifier defaults');
  assert.strictEqual(cr.tiers.SIMPLE, 'robos-small');
});

test('Claude Code runs against the proxy with the router aliases and a task header', () => {
  const env = litellm.claudeEnv({ ANTHROPIC_API_KEY: 'user-key', PATH: '/bin' }, { baseUrl: 'http://127.0.0.1:4141', masterKey: 'sk-robos-x' }, 't1:1');
  assert.strictEqual(env.ANTHROPIC_BASE_URL, 'http://127.0.0.1:4141');
  assert.strictEqual(env.ANTHROPIC_AUTH_TOKEN, 'sk-robos-x');
  assert.strictEqual(env.ANTHROPIC_API_KEY, undefined, 'the user key is not sent to the proxy');
  assert.strictEqual(env.ANTHROPIC_DEFAULT_HAIKU_MODEL, 'robos-small');
  assert.strictEqual(env.ANTHROPIC_CUSTOM_HEADERS, 'x-robos-task: t1:1');
  assert.match(env.NO_PROXY, /127\.0\.0\.1/);
});

// A fake Claude Code: records each run and, like the LiteLLM callback, logs calls for its task tag.
function fakeClaude(script) {
  const calls = [];
  const spawnCLI = (bin, args, opts) => {
    calls.push({ bin, args, opts });
    const step = script[Math.min(calls.length - 1, script.length - 1)];
    const tag = String(opts.env.ANTHROPIC_CUSTOM_HEADERS || '').replace('x-robos-task: ', '');
    for (const c of step.llmCalls || []) fs.appendFileSync(process.env.ROBOS_MODEL_ROUTER_CALLS, JSON.stringify({ task: tag, ...c }) + '\n');
    const child = new EventEmitter();
    child.stdout = new EventEmitter(); child.stderr = new EventEmitter(); child.kill = () => {};
    setImmediate(() => { child.stdout.emit('data', JSON.stringify({ type: 'result', is_error: !!step.error, result: step.text || '' }) + '\n'); child.emit('close', step.code || 0); });
    return child;
  };
  return { spawnCLI, calls };
}
const run = opts => new Promise(resolve => {
  const events = [];
  runner.start({ resolveBinary: () => '/bin/claude', guard: p => ({ blocked: false, text: p }), litellmStatus: ready(), claude: true,
    ensureProxy: async () => ({ baseUrl: 'http://127.0.0.1:4141', masterKey: 'sk-robos-x' }), ...opts,
    onEvent: e => events.push(e), onExit: r => resolve({ ...r, events }) });
});

test('a routed task records which models LiteLLM used and what they cost', async () => {
  const { spawnCLI, calls } = fakeClaude([{ text: 'Done.', llmCalls: [
    { model: 'anthropic/claude-haiku-5-5', input: 900, output: 80, costUsd: 0.0002 },
    { model: 'anthropic/claude-haiku-5-5', input: 1200, output: 60, costUsd: 0.0002 },
    { model: 'anthropic/claude-sonnet-5-5', input: 3000, output: 400, costUsd: 0.01 },
  ] }]);
  const res = await run({ provider: 'router', mode: 'implement', prompt: 'add a test', spawnCLI });
  assert.strictEqual(res.code, 0);
  assert.strictEqual(res.engine, 'litellm');
  assert.strictEqual(res.tier, 'auto');
  const at = calls[0].args.indexOf('--model');
  assert.deepStrictEqual(calls[0].args.slice(at, at + 2), ['--model', 'robos-auto']);
  assert.strictEqual(calls[0].opts.env.ANTHROPIC_BASE_URL, 'http://127.0.0.1:4141');
  assert.ok(res.events.some(e => /LiteLLM complexity router/.test(e.text)));
  assert.ok(res.events.some(e => /claude-haiku-5-5 ×2, anthropic\/claude-sonnet-5-5 ×1/.test(e.text)));
  const [entry] = router.readLedger();
  assert.strictEqual(entry.engine, 'litellm');
  assert.deepStrictEqual(entry.calls, { 'anthropic/claude-haiku-5-5': 2, 'anthropic/claude-sonnet-5-5': 1 });
  assert.strictEqual(entry.usage.input, 5100);
  assert.ok(Math.abs(entry.costUsd - 0.0104) < 1e-9);
  const share = litellm.callReport();
  assert.strictEqual(share[0].model, 'anthropic/claude-haiku-5-5');
  assert.ok(Math.abs(share[0].share - 2 / 3) < 1e-9);
});

test('a failed routed attempt is retried on the large model only', async () => {
  const { spawnCLI, calls } = fakeClaude([{ code: 1, error: true, text: 'stuck' }, { text: 'Fixed.' }]);
  const res = await run({ provider: 'router', mode: 'implement', prompt: 'fix it', spawnCLI });
  assert.strictEqual(res.code, 0);
  assert.strictEqual(res.tier, 'large');
  assert.ok(calls[1].args.includes('robos-large'));
  assert.notStrictEqual(calls[0].opts.env.ANTHROPIC_CUSTOM_HEADERS, calls[1].opts.env.ANTHROPIC_CUSTOM_HEADERS, 'each attempt has its own tag');
});

test('a proxy that cannot start fails the attempt with its reason', async () => {
  const { spawnCLI, calls } = fakeClaude([{ text: 'x' }]);
  const res = await run({ provider: 'router', model: 'small', mode: 'implement', prompt: 'x', spawnCLI, ensureProxy: async () => { throw Error('LiteLLM did not start'); } });
  assert.notStrictEqual(res.code, 0);
  assert.match(res.error, /did not start/);
  assert.strictEqual(calls.length, 0);
});

const freePort = () => new Promise(resolve => { const s = net.createServer().listen(0, '127.0.0.1', () => { const { port } = s.address(); s.close(() => resolve(port)); }); });

test('a real LiteLLM proxy sends a short request to the small model and a hard one to the large model', { skip: !REAL_BIN && 'set ROBOS_LITELLM_BIN to a litellm binary', timeout: 180000 }, async () => {
  process.env.ROBOS_LITELLM_BIN = REAL_BIN;
  const port = await freePort();
  const settings = { port, models: {
    small: { model: 'anthropic/claude-haiku-5-5', api_key: 'test', mock_response: 'from the small model' },
    large: { model: 'anthropic/claude-sonnet-5-5', api_key: 'test', mock_response: 'from the large model' },
  } };
  fs.writeFileSync(process.env.ROBOS_MODEL_ROUTER_POLICY, JSON.stringify({ engine: 'litellm', litellm: settings }));
  try {
    const easy = await router.ask({ provider: 'router', prompt: 'hi', claude: true });
    assert.strictEqual(easy.ok, true, easy.error);
    assert.strictEqual(easy.text, 'from the small model');
    const hard = await router.ask({ provider: 'router', claude: true, prompt: 'Design the architecture of a distributed consensus system. Think step by step about failure modes and network partitions, then implement the class with tests.' });
    assert.strictEqual(hard.text, 'from the large model');
    const models = router.readLedger().map(e => Object.keys(e.calls || {})[0]);
    assert.deepStrictEqual(models, ['anthropic/claude-haiku-5-5', 'anthropic/claude-sonnet-5-5']);
  } finally {
    litellm.stop();
  }
});
