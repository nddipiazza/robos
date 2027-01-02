'use strict';
/**
 * Keeps test windows off the developer's desktop.
 *
 * ensureHeadless() points this process, and every app it starts, at a virtual display:
 *   1. ROBOS_DISPLAY or XVFB_DISPLAY, when the caller chose one
 *   2. the current DISPLAY, when it is already virtual (xvfb-run, the test container, CI)
 *   3. otherwise a private Xvfb that stops when this process ends
 * Set ROBOS_DEMO_SHOW=1 in the shell to watch the windows on the real desktop instead.
 */
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

/** True when the X server behind `display` is Xvfb, so nobody can see its windows. */
function isVirtualDisplay(display) {
  // Set below for a private display: Xvfb -displayfd writes no lock file to look at.
  if (display && display === process.env.ROBOS_PRIVATE_DISPLAY) return true;
  const match = /^(?:unix)?:(\d+)(?:\.\d+)?$/.exec(display || '');
  if (!match) return false;
  try {
    const pid = Number(fs.readFileSync(`/tmp/.X${match[1]}-lock`, 'utf8').trim());
    return fs.readFileSync(`/proc/${pid}/comm`, 'utf8').trim() === 'Xvfb';
  } catch { return false; }
}

function startXvfb(timeoutMs = 10000) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-xvfb-'));
  const file = path.join(dir, 'display');
  const fd = fs.openSync(file, 'w');
  // The shell also stops Xvfb when the test process is killed and cannot clean up itself.
  const script = `Xvfb -displayfd 3 -screen 0 1920x1080x24 -nolisten tcp & x=$!
    trap 'kill $x 2>/dev/null; exit' TERM INT
    while kill -0 ${process.pid} 2>/dev/null && kill -0 $x 2>/dev/null; do sleep 1 & wait $!; done
    kill $x 2>/dev/null`;
  const child = spawn('sh', ['-c', script], { stdio: ['ignore', 'ignore', 'ignore', fd], detached: true });
  child.unref();
  fs.closeSync(fd);
  process.once('exit', () => { try { process.kill(child.pid, 'SIGTERM'); } catch {} });

  try {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      const text = fs.readFileSync(file, 'utf8');
      if (/^\d+\n/.test(text)) return `:${text.trim()}`;
      Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 50);
    }
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
  try { process.kill(child.pid, 'SIGTERM'); } catch {}
  throw new Error('Could not start Xvfb for a headless test run. Install it (sudo apt install xvfb), '
    + 'or set ROBOS_DEMO_SHOW=1 to run the apps on your desktop.');
}

function ensureHeadless() {
  if (process.platform !== 'linux') return process.env.DISPLAY;
  const chosen = process.env.ROBOS_DISPLAY || process.env.XVFB_DISPLAY;
  if (!chosen && process.env.ROBOS_DEMO_SHOW) return process.env.DISPLAY || ':0';
  let current = chosen;
  if (!current && isVirtualDisplay(process.env.DISPLAY)) current = process.env.DISPLAY;
  if (!current) current = process.env.ROBOS_PRIVATE_DISPLAY = startXvfb();
  process.env.DISPLAY = current;
  // Otherwise toolkits that prefer Wayland would still open on the desktop.
  delete process.env.WAYLAND_DISPLAY;
  if (process.env.XDG_SESSION_TYPE) process.env.XDG_SESSION_TYPE = 'x11';
  return current;
}

module.exports = { ensureHeadless, isVirtualDisplay };
