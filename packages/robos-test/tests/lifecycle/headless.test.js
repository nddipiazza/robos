'use strict';
const { describe, it } = require('node:test');
const assert = require('node:assert');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const net = require('node:net');
const path = require('node:path');

const LIB = path.resolve(__dirname, '../../lib/headless.js');
const TESTS = path.resolve(__dirname, '..');

/** Run ensureHeadless() in a fresh process whose desktop is `env.DISPLAY`. */
function run(env, script) {
  const { ROBOS_DISPLAY, XVFB_DISPLAY, ROBOS_DEMO_SHOW, ROBOS_PRIVATE_DISPLAY, ...clean } = process.env;
  const result = spawnSync(process.execPath, ['-e', `const { ensureHeadless, isVirtualDisplay } = require(${JSON.stringify(LIB)});${script}`], {
    env: { ...clean, ...env }, encoding: 'utf8',
  });
  assert.strictEqual(result.status, 0, result.stderr);
  return JSON.parse(result.stdout);
}

describe('Test windows stay off the desktop', { skip: process.platform !== 'linux' }, () => {
  it('replaces a real desktop display with a private virtual one that stops with the test', async () => {
    const result = run({ DISPLAY: ':987', WAYLAND_DISPLAY: 'wayland-987' },
      `const d = ensureHeadless(); console.log(JSON.stringify({ d, again: ensureHeadless(), env: process.env.DISPLAY, wayland: process.env.WAYLAND_DISPLAY ?? null, virtual: isVirtualDisplay(d) }))`);
    assert.notStrictEqual(result.d, ':987');
    assert.deepStrictEqual(result, { d: result.d, again: result.d, env: result.d, wayland: null, virtual: true });
    const running = () => new Promise(resolve => {
      const socket = net.connect(`/tmp/.X11-unix/X${result.d.slice(1)}`, () => { socket.destroy(); resolve(true); });
      socket.on('error', () => resolve(false));
    });
    for (let i = 0; i < 50 && await running(); i++) await new Promise(r => setTimeout(r, 100));
    assert.strictEqual(await running(), false, 'The private display must stop with the process');
  });

  it('honours a chosen display and ROBOS_DEMO_SHOW', () => {
    assert.strictEqual(run({ DISPLAY: ':987', ROBOS_DISPLAY: ':986' }, 'console.log(JSON.stringify(ensureHeadless()))'), ':986');
    assert.strictEqual(run({ DISPLAY: ':987', ROBOS_DEMO_SHOW: '1' }, 'console.log(JSON.stringify(ensureHeadless()))'), ':987');
  });

  it('no suite opens Electron directly without asking for a virtual display', () => {
    const offenders = fs.readdirSync(TESTS, { recursive: true })
      .filter(file => file.endsWith('.js') && path.join(TESTS, file) !== __filename)
      .filter(file => {
        const source = fs.readFileSync(path.join(TESTS, file), 'utf8');
        return source.includes('electron.launch(') && !source.includes('ensureHeadless()');
      });
    assert.deepStrictEqual(offenders, [], "Call require('../../lib/headless').ensureHeadless() first");
  });
});
