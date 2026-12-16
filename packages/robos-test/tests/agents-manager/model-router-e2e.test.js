'use strict';
// RobOS Agents shows the Model router as a provider: its roster from the signed-in agent,
// Set as Active, creating the policy file, and the cost-per-passing-task table from the ledger.
const { describe, it, before, after } = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const { launchApp, killApp } = require('../../lib/harness');
const { evalJS, evalClick, maximizeWindow } = require('../../lib/snapshot');

// Polls a DOM expression in the app window until it is truthy.
async function waitForJS(port, expr, timeoutMs = 10000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try { if (await evalJS(port, expr)) return; } catch {}
    await new Promise(r => setTimeout(r, 300));
  }
  throw new Error(`Timed out waiting for: ${expr}`);
}
const { docScreenshotDir } = require('../../lib/repo-fixture');
const scenarios = require('../../lib/scenarios');

function screenshot(port, file) {
  return new Promise((resolve, reject) => {
    http.get(`http://localhost:${port}/screenshot`, { timeout: 15000 }, res => {
      const chunks = [];
      res.on('data', c => chunks.push(c));
      res.on('end', () => { fs.writeFileSync(file, Buffer.concat(chunks)); resolve(file); });
    }).on('error', reject);
  });
}

const ledgerLine = e => JSON.stringify({ ts: '2026-12-14T10:00:00.000Z', kind: 'implement', ...e });
const ledger = [
  ledgerLine({ task: 't1', assignment: 'policy', attempt: 1, tier: 'small', ok: true, costUsd: 0.04, usage: { input: 42000, output: 3100 } }),
  ledgerLine({ task: 't2', assignment: 'policy', attempt: 1, tier: 'small', ok: false, costUsd: 0.03, usage: { input: 39000, output: 2500 } }),
  ledgerLine({ task: 't2', assignment: 'policy', attempt: 2, tier: 'large', ok: true, costUsd: 0.21, usage: { input: 52000, output: 4200 } }),
  ledgerLine({ task: 't3', assignment: 'random', attempt: 1, tier: 'large', ok: true, costUsd: 0.19, usage: { input: 48000, output: 3900 } }),
  ledgerLine({ task: 't4', assignment: 'random', attempt: 1, tier: 'small', ok: false, costUsd: 0.03, usage: { input: 40000, output: 2600 } }),
].join('\n') + '\n';

describe('agents-manager Model router', () => {
  let app, claudeBin;

  before(async () => {
    claudeBin = path.join(require('node:os').tmpdir(), `robos-fake-claude-${process.pid}`);
    fs.writeFileSync(claudeBin, '#!/bin/sh\necho "2.1.300 (Claude Code)"\n', { mode: 0o755 });
    app = await launchApp('agents-manager', {
      ...scenarios['all-good'],
      env: { ROBOS_CLAUDE_PATH: claudeBin, ANTHROPIC_API_KEY: 'test-key', ROBOS_LITELLM_BIN: '/nonexistent/litellm' },
      files: { '.config/robos/model-router-ledger.jsonl': ledger },
    });
  });
  after(async () => { await killApp(app); fs.rmSync(claudeBin, { force: true }); });

  it('lists the Model router and shows its roster and report', async () => {
    await waitForJS(app.port, `[...document.querySelectorAll('.provider-nav-label')].some(e => e.textContent === 'Model router')`, 15000);
    await evalJS(app.port, `[...document.querySelectorAll('.provider-nav-item')].find(b => b.textContent.includes('Model router')).click()`);
    await waitForJS(app.port, `!!(document.getElementById('router-roster') || document.getElementById('router-error'))`, 15000);
    const roster = await evalJS(app.port, `document.getElementById('router-roster')?.textContent || document.getElementById('router-error')?.textContent`);
    assert.match(await evalJS(app.port, `document.getElementById('router-engine').textContent`), /Rules[\s\S]*LiteLLM is not used: LiteLLM is not installed/);
    assert.ok(await evalJS(app.port, `!!document.getElementById('btn-router-install-litellm')`));
    assert.match(roster, /claude · haiku/);
    assert.match(roster, /claude · sonnet/);
    const report = await evalJS(app.port, `document.getElementById('router-report').textContent`);
    assert.match(report, /policy/);
    assert.match(report, /random/);
    assert.match(report, /\$0\.1400/, 'policy: $0.28 over 2 passing tasks');
    // The panel re-renders when provider status refreshes; capture it once it is stable.
    await new Promise(r => setTimeout(r, 1500));
    await waitForJS(app.port, `!!document.getElementById('router-report')`);
    await screenshot(app.port, path.join(docScreenshotDir('model-router'), 'model-router-rules-engine.png'));
  });

  it('creates the policy file and sets the router active', async () => {
    await evalClick(app.port, '#btn-router-init');
    await waitForJS(app.port, `!!document.getElementById('btn-router-open')`);
    const policy = JSON.parse(fs.readFileSync(path.join(app.sandboxHome, '.config/robos/model-router.json'), 'utf8'));
    assert.deepStrictEqual(policy.roster.small, { agent: 'claude', model: 'haiku' });
    await evalClick(app.port, '#btn-set-active');
    await waitForJS(app.port, `!!document.querySelector('#provider-detail .active-badge')`);
    const config = JSON.parse(fs.readFileSync(path.join(app.sandboxHome, '.config/robos/ai-provider.json'), 'utf8'));
    assert.strictEqual(config.activeProvider, 'model-router');
  });

  describe('with LiteLLM installed', () => {
    let app2, claudeBin2;
    const call = (model, input, output, costUsd) => JSON.stringify({ ts: '2026-12-16T10:00:00Z', task: 't9:1', model, input, output, cached: 0, costUsd });
    before(async () => {
      const tmp = require('node:os').tmpdir();
      claudeBin2 = path.join(tmp, `robos-fake-claude2-${process.pid}`);
      fs.writeFileSync(claudeBin2, '#!/bin/sh\necho "2.1.300 (Claude Code)"\n', { mode: 0o755 });
      app2 = await launchApp('agents-manager', {
        ...scenarios['all-good'],
        env: { ROBOS_CLAUDE_PATH: claudeBin2, ANTHROPIC_API_KEY: 'test-key' },
        files: {
          // Where "Install LiteLLM" puts it.
          '.local/share/robos/litellm/bin/litellm': '#!/bin/sh\n',
          '.config/robos/model-router-ledger.jsonl': ledger,
          '.config/robos/model-router-calls.jsonl': [
            ...Array(34).fill(call('anthropic/claude-haiku-5-5', 2100, 180, 0.0003)),
            ...Array(9).fill(call('anthropic/claude-sonnet-5-5', 5200, 640, 0.0168)),
          ].join('\n') + '\n',
        },
      });
    });
    after(async () => { await killApp(app2); fs.rmSync(claudeBin2, { force: true }); });

    it('uses the LiteLLM engine and shows calls per model', async () => {
      await waitForJS(app2.port, `[...document.querySelectorAll('.provider-nav-label')].some(e => e.textContent === 'Model router')`, 15000);
      await evalJS(app2.port, `[...document.querySelectorAll('.provider-nav-item')].find(b => b.textContent.includes('Model router')).click()`);
      await waitForJS(app2.port, `!!document.getElementById('router-calls')`, 15000);
      const engine = await evalJS(app2.port, `document.getElementById('router-engine').textContent`);
      assert.match(engine, /LiteLLM complexity router/);
      assert.match(engine, /claude-haiku-5-5/);
      assert.match(engine, /Classifier\s*heuristic/);
      const calls = await evalJS(app2.port, `document.getElementById('router-calls').textContent`);
      assert.match(calls, /anthropic\/claude-haiku-5-5\s*34\s*79%/);
      assert.match(engine, /~\/\.local\/share\/robos\/litellm\/bin\/litellm/);
      await maximizeWindow(app2.port);
      await new Promise(r => setTimeout(r, 1500));
      await waitForJS(app2.port, `!!document.getElementById('router-calls')`);
      await screenshot(app2.port, path.join(docScreenshotDir('model-router'), 'model-router-agents-manager.png'));
    });
  });
});
