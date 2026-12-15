'use strict';

// Auto-lock of unlock sessions: a vault unlocked yesterday must not open today without
// asking, idle sessions end, using the vault postpones the idle lock, status checks do not,
// and a lock keeps only its reason (never the key) for the unlock screen.

const { describe, it, before, after, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { execFileSync } = require('child_process');

const kdbx = require('../../robos-lib/kdbx-vault');

const PASSWORD = 'AutoLockTest!2026';
const MIN = 60 * 1000;
const HOUR = 60 * MIN;

describe('Pass Manager auto-lock', () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-autolock-test-'));
  const dbPath = path.join(tmpDir, 'autolock.kdbx');
  const prevConfigDir = process.env.ROBOS_CONFIG_DIR;

  const sessions = () => {
    try { return JSON.parse(fs.readFileSync(kdbx.getVolatileSessionPath(), 'utf8')); } catch { return {}; }
  };
  /** Rewrite this database's session as if it had been unlocked / last used some time ago. */
  const ageSession = ({ unlockedAgo, lastUsedAgo }) => {
    const all = sessions();
    const item = all[dbPath];
    assert.ok(item && item.secret, 'there is a session to age');
    item.unlockedAt = new Date(Date.now() - unlockedAgo).toISOString();
    if (lastUsedAgo === undefined) delete item.lastUsedAt; // a session written before auto-lock existed
    else item.lastUsedAt = new Date(Date.now() - lastUsedAgo).toISOString();
    fs.writeFileSync(kdbx.getVolatileSessionPath(), JSON.stringify(all), { mode: 0o600 });
  };

  before(() => {
    process.env.ROBOS_CONFIG_DIR = path.join(tmpDir, 'config');
    execFileSync('keepassxc-cli', ['db-create', '-q', '-p', dbPath], { input: `${PASSWORD}\n${PASSWORD}\n` });
    execFileSync('keepassxc-cli', ['add', '-q', '-p', '-u', 'alice', dbPath, 'Mail'], { input: `${PASSWORD}\nsecret\n` });
  });

  after(() => {
    try { kdbx.lockDatabase({ dbPath }); } catch {}
    if (prevConfigDir === undefined) delete process.env.ROBOS_CONFIG_DIR;
    else process.env.ROBOS_CONFIG_DIR = prevConfigDir;
    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  beforeEach(() => {
    kdbx.setAutoLockSettings({ idleMinutes: 30, maxHours: 12, onScreenLock: true, onSuspend: true });
    const res = kdbx.unlockWithPassword({ dbPath, masterPassword: PASSWORD });
    assert.equal(res.ok, true, res.error);
  });

  it('defaults to 30 minutes idle, 12 hours at most, and locking on screen lock and sleep', () => {
    assert.deepEqual(kdbx.AUTO_LOCK_DEFAULTS, { idleMinutes: 30, maxHours: 12, onScreenLock: true, onSuspend: true });
    const st = kdbx.getVaultStatus({ dbPath });
    assert.equal(st.unlocked, true);
    assert.ok(st.lastUsedAt, 'a fresh session records when it was last used');
    const locksIn = Date.parse(st.locksAt) - Date.now();
    assert.ok(locksIn > 29 * MIN && locksIn <= 30 * MIN, `locks in about 30 minutes (got ${locksIn} ms)`);
    assert.equal(st.locksBecause, 'idle');
  });

  it('asks again for a vault unlocked yesterday (an old session with no "last used" time)', () => {
    ageSession({ unlockedAgo: 26 * HOUR });
    const st = kdbx.getVaultStatus({ dbPath });
    assert.equal(st.locked, true, 'a day-old session must not unlock the vault');
    assert.equal(st.lockedReason, 'max-age');
    assert.ok(st.lockedAt);
    const stored = sessions()[dbPath];
    assert.equal(stored.secret, undefined, 'the expired key is removed from /dev/shm');
    const list = kdbx.listEntries({ dbPath });
    assert.equal(list.locked, true, 'reading entries needs a new unlock');
  });

  it('locks after the idle time, even if it was unlocked only an hour ago', () => {
    ageSession({ unlockedAgo: HOUR, lastUsedAgo: 31 * MIN });
    assert.equal(kdbx.isUnlocked(dbPath), false);
    const st = kdbx.getVaultStatus({ dbPath });
    assert.equal(st.lockedReason, 'idle');
  });

  it('using the vault postpones the idle lock; status checks do not', () => {
    ageSession({ unlockedAgo: HOUR, lastUsedAgo: 20 * MIN });
    const before = Date.parse(sessions()[dbPath].lastUsedAt);

    kdbx.getVaultStatus({ dbPath });
    assert.equal(kdbx.isUnlocked(dbPath), true);
    assert.equal(Date.parse(sessions()[dbPath].lastUsedAt), before, 'a status check is not use');

    const list = kdbx.listEntries({ dbPath });
    assert.equal(list.ok, true, list.error);
    assert.deepEqual(list.entries, ['Mail']);
    const after = Date.parse(sessions()[dbPath].lastUsedAt);
    assert.ok(Date.now() - after < 5000, 'reading entries refreshes "last used"');
  });

  it('the maximum age applies even while the vault is in use', () => {
    ageSession({ unlockedAgo: 13 * HOUR, lastUsedAgo: 1000 });
    assert.equal(kdbx.touchSession(dbPath), false, 'use cannot extend past the maximum age');
    assert.equal(kdbx.getVaultStatus({ dbPath }).lockedReason, 'max-age');
  });

  it('0 turns a limit off, and settings are clamped and saved privately', () => {
    const res = kdbx.setAutoLockSettings({ idleMinutes: 0, maxHours: 0 });
    assert.equal(res.ok, true);
    ageSession({ unlockedAgo: 48 * HOUR, lastUsedAgo: 48 * HOUR });
    const st = kdbx.getVaultStatus({ dbPath });
    assert.equal(st.unlocked, true, 'with both limits off the session stays');
    assert.equal(st.locksAt, null);

    const clamped = kdbx.setAutoLockSettings({ idleMinutes: -5, maxHours: 9999, onScreenLock: false });
    assert.deepEqual(clamped.autoLock, { idleMinutes: 0, maxHours: 168, onScreenLock: false, onSuspend: true });
    const file = path.join(process.env.ROBOS_CONFIG_DIR, 'vault', 'vault-settings.json');
    assert.equal(fs.statSync(file).mode & 0o777, 0o600);
    assert.deepEqual(JSON.parse(fs.readFileSync(file, 'utf8')).autoLock, clamped.autoLock);
  });

  it('a lock with a reason keeps the reason, not the key; unlocking again clears it', () => {
    kdbx.lockDatabase({ reason: 'screen-lock' });
    const st = kdbx.getVaultStatus({ dbPath });
    assert.equal(st.locked, true);
    assert.equal(st.lockedReason, 'screen-lock');
    assert.ok(!JSON.stringify(sessions()).includes(PASSWORD), 'no key is left in /dev/shm');

    assert.equal(kdbx.unlockWithPassword({ dbPath, masterPassword: PASSWORD }).ok, true);
    const again = kdbx.getVaultStatus({ dbPath });
    assert.equal(again.unlocked, true);
    assert.equal(again.lockedReason, null);
  });

  it('expireSessions ends every run-out session and reports why', () => {
    ageSession({ unlockedAgo: 2 * HOUR, lastUsedAgo: 45 * MIN });
    const ended = kdbx.expireSessions();
    assert.deepEqual(ended, [{ dbPath, reason: 'idle' }]);
    assert.deepEqual(kdbx.expireSessions(), [], 'nothing left to end');
  });
});
