'use strict';

// macOS and Windows support: keepassxc-cli and Python are found off the PATH, a missing
// keepassxc-cli says how to install it (instead of "wrong password"), and where there is no
// /dev/shm a session from before a restart is dropped.

const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { execFileSync } = require('child_process');

const platform = require('../../robos-lib/kdbx-platform');
const kdbx = require('../../robos-lib/kdbx-vault');

let hasCli = true;
try { execFileSync(platform.keepassxcCli(), ['--version'], { stdio: 'ignore' }); } catch { hasCli = false; }

const PASSWORD = 'CrossPlatform!2026';

describe('kdbx-platform', () => {
  it('finds a command on a given PATH', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-which-'));
    const exe = path.join(dir, 'fake-tool');
    fs.writeFileSync(exe, '#!/bin/sh\n', { mode: 0o755 });
    assert.equal(platform.which('fake-tool', ['/nonexistent', dir].join(path.delimiter)), exe);
    assert.equal(platform.which('missing-tool', dir), null);
    fs.rmSync(dir, { recursive: true, force: true });
  });

  it('knows where the KeePassXC installers put keepassxc-cli', () => {
    assert.ok(platform.keepassxcCliCandidates().length > 0);
  });

  it('turns a missing keepassxc-cli into install steps', () => {
    const msg = platform.describeCliError(Object.assign(new Error('spawn keepassxc-cli ENOENT'), { code: 'ENOENT' }));
    assert.match(msg, /keepassxc-cli was not found/);
    assert.match(msg, /KeePassXC/);
    assert.equal(platform.describeCliError(new Error('Invalid credentials')), null);
  });

  it('explains a missing Python or python-fido2', () => {
    assert.match(platform.describePythonError('', { code: 'ENOENT' }), /Python 3 was not found/);
    assert.match(platform.describePythonError("ModuleNotFoundError: No module named 'fido2'"), /fido2/);
    assert.equal(platform.describePythonError('some other failure'), null);
  });

  it('honours ROBOS_KEEPASSXC_CLI and ROBOS_PYTHON', () => {
    const prev = [process.env.ROBOS_KEEPASSXC_CLI, process.env.ROBOS_PYTHON];
    process.env.ROBOS_KEEPASSXC_CLI = '/opt/custom/keepassxc-cli';
    process.env.ROBOS_PYTHON = '/opt/custom/python3';
    try {
      assert.equal(platform.keepassxcCli(), '/opt/custom/keepassxc-cli');
      assert.deepEqual(platform.python(), { cmd: '/opt/custom/python3', args: [] });
    } finally {
      if (prev[0] === undefined) delete process.env.ROBOS_KEEPASSXC_CLI; else process.env.ROBOS_KEEPASSXC_CLI = prev[0];
      if (prev[1] === undefined) delete process.env.ROBOS_PYTHON; else process.env.ROBOS_PYTHON = prev[1];
    }
  });

  it('gives a stable boot time', () => {
    const a = platform.bootTimeMs();
    assert.ok(a > 0 && a <= Date.now());
    assert.equal(platform.bootTimeMs(), a);
  });
});

describe('Pass Manager without /dev/shm (macOS, Windows)', { skip: !hasCli && 'keepassxc-cli not installed' }, () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-xplat-test-'));
  const dbPath = path.join(tmpDir, 'xplat.kdbx');
  const prevConfigDir = process.env.ROBOS_CONFIG_DIR;
  const realExists = fs.existsSync;

  before(() => {
    process.env.ROBOS_CONFIG_DIR = path.join(tmpDir, 'config');
    // Act like macOS / Windows, which have no /dev/shm.
    fs.existsSync = (p) => (p === '/dev/shm' ? false : realExists(p));
    execFileSync(platform.keepassxcCli(), ['db-create', '-q', '-p', dbPath], { input: `${PASSWORD}\n${PASSWORD}\n` });
  });

  after(() => {
    try { kdbx.lockDatabase({ dbPath }); } catch {}
    try { fs.unlinkSync(kdbx.getVolatileSessionPath()); } catch {}
    fs.existsSync = realExists;
    if (prevConfigDir === undefined) delete process.env.ROBOS_CONFIG_DIR;
    else process.env.ROBOS_CONFIG_DIR = prevConfigDir;
    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  it('keeps the session in the per-user temp folder', () => {
    assert.equal(path.dirname(kdbx.getVolatileSessionPath()), os.tmpdir());
  });

  it('records the boot time and stays unlocked until a restart', () => {
    const res = kdbx.unlockWithPassword({ dbPath, masterPassword: PASSWORD });
    assert.equal(res.ok, true, res.error);
    const all = JSON.parse(fs.readFileSync(kdbx.getVolatileSessionPath(), 'utf8'));
    assert.equal(all[dbPath].bootedAt, platform.bootTimeMs());
    assert.equal(kdbx.isUnlocked(dbPath), true);
  });

  it('drops a session from before the last restart', () => {
    const p = kdbx.getVolatileSessionPath();
    const all = JSON.parse(fs.readFileSync(p, 'utf8'));
    all[dbPath].bootedAt = platform.bootTimeMs() - 3 * 24 * 3600 * 1000;
    fs.writeFileSync(p, JSON.stringify(all), { mode: 0o600 });
    assert.equal(kdbx.isUnlocked(dbPath), false);
  });

  it('says how to install KeePassXC when keepassxc-cli is missing', () => {
    const prev = process.env.ROBOS_KEEPASSXC_CLI;
    process.env.ROBOS_KEEPASSXC_CLI = path.join(tmpDir, 'no-such-keepassxc-cli');
    try {
      const res = kdbx.unlockWithPassword({ dbPath, masterPassword: PASSWORD });
      assert.equal(res.ok, false);
      assert.match(res.error, /keepassxc-cli was not found/);
    } finally {
      if (prev === undefined) delete process.env.ROBOS_KEEPASSXC_CLI; else process.env.ROBOS_KEEPASSXC_CLI = prev;
    }
  });
});
