'use strict';
/**
 * Pass Manager E2E against the KeePassXC (.kdbx) vault.
 *
 * Each scenario gets its own vault in the sandbox home (lib/kdbx-fixture.js); the harness
 * points ROBOS_CONFIG_DIR / ROBOS_KDBX_PATH at it and clears its /dev/shm unlock session
 * when the app is killed. Building and opening a .kdbx needs keepassxc-cli.
 */
const { describe, it, before, after } = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const { launchApp, killApp } = require('../../lib/harness');
const { findById, flatText, evalJS, evalClick, evalType, evalWaitFor } = require('../../lib/snapshot');
const scenarios = require('../../lib/scenarios');
const kdbxFixture = require('../../lib/kdbx-fixture');

const NO_CLI = kdbxFixture.hasKeepassCli() ? false : 'keepassxc-cli is not installed (apt install keepassxc)';
const MASTER_PW = scenarios['kdbx-locked'].kdbx.password;

/** Shown = in the snapshot (display:none subtrees are left out) and not marked hidden. */
function shown(snap, id) {
  const node = findById(snap, id);
  return Boolean(node && !node.hidden);
}

function waitShown(app, id, timeoutMs = 10000) {
  return evalWaitFor(app.port, (snap) => shown(snap, id), timeoutMs, 250);
}

async function until(check, what, timeoutMs = 10000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await check()) return;
    await new Promise(r => setTimeout(r, 200));
  }
  throw new Error(`Timed out waiting for ${what}`);
}

function treeEntryPaths(app) {
  return evalJS(app.port, `[...document.querySelectorAll('#tree-container .tree-entry')].map(e => e.dataset.path)`);
}

function treeGroupNames(app) {
  return evalJS(app.port, `[...document.querySelectorAll('#tree-container .tree-dir-label span:last-child')].map(e => e.textContent.replace(/^📁\\s*/, ''))`);
}

function textOf(app, id) {
  return evalJS(app.port, `document.getElementById(${JSON.stringify(id)}).textContent`);
}

function valueOf(app, id) {
  return evalJS(app.port, `document.getElementById(${JSON.stringify(id)}).value`);
}

describe('pass-manager E2E', () => {
  describe('kdbx-not-initialized: no .kdbx yet', () => {
    let app, snap;

    before(async () => {
      app = await launchApp('pass-manager', scenarios['kdbx-not-initialized']);
      snap = await waitShown(app, 'panel-setup');
    });
    after(() => killApp(app));

    it('shows the setup panel and no other panel', () => {
      assert.ok(shown(snap, 'panel-setup'), 'panel-setup is shown');
      for (const id of ['panel-unlock', 'panel-empty', 'panel-entry', 'panel-import', 'panel-sync']) {
        assert.ok(!shown(snap, id), `${id} is hidden`);
      }
      assert.ok(flatText(snap).includes('Create or open a .kdbx archive to begin.'), 'tree asks for a database');
    });

    it('has the database path, master password and create controls', async () => {
      for (const id of ['setup-dbpath', 'setup-pw', 'setup-pw2', 'btn-setup-init']) {
        assert.ok(shown(snap, id), `${id} is shown`);
      }
      assert.strictEqual(await valueOf(app, 'setup-dbpath'), app.kdbxPath, 'path field holds the sandbox vault path');
      assert.strictEqual(await textOf(app, 'active-kdbx-pill'), 'robos-passwords.kdbx');
    });

    it('offers Sync but not Import… or Lock before a database exists', () => {
      assert.ok(shown(snap, 'btn-sync'), 'btn-sync is shown');
      assert.ok(!shown(snap, 'btn-import'), 'btn-import is hidden');
      assert.ok(!shown(snap, 'btn-lock'), 'btn-lock is hidden');
    });

    it('rejects master passwords that do not match', async () => {
      await evalType(app.port, '#setup-pw', 'one-password');
      await evalType(app.port, '#setup-pw2', 'another-password');
      await evalClick(app.port, '#btn-setup-init');
      await waitShown(app, 'setup-error');
      assert.match(await textOf(app, 'setup-error'), /do not match/);
      assert.ok(!fs.existsSync(app.kdbxPath), 'no database was created');
    });

    it('creates a password-only .kdbx and opens it, empty and unlocked', { skip: NO_CLI }, async () => {
      await evalJS(app.port, `(() => { const c = document.getElementById('setup-enroll-hw'); if (c.checked) c.click(); return c.checked; })()`);
      await evalType(app.port, '#setup-pw', MASTER_PW);
      await evalType(app.port, '#setup-pw2', MASTER_PW);
      await evalClick(app.port, '#btn-setup-init');
      const after = await waitShown(app, 'panel-empty', 20000);

      assert.ok(fs.existsSync(app.kdbxPath), 'database file was created at the sandbox path');
      assert.ok(kdbxFixture.isUnlocked(app.kdbxPath), 'the new database has an unlock session');
      assert.ok(flatText(after).includes('No entries yet'), 'tree shows the empty state');
      assert.ok(shown(after, 'btn-import'), 'btn-import is shown once unlocked');
      assert.ok(shown(after, 'btn-lock'), 'btn-lock is shown once unlocked');
      assert.ok(!shown(after, 'panel-setup'), 'panel-setup is hidden');
    });
  });

  describe('kdbx-locked: existing locked .kdbx', { skip: NO_CLI }, () => {
    let app, snap;

    before(async () => {
      app = await launchApp('pass-manager', scenarios['kdbx-locked']);
      snap = await waitShown(app, 'panel-unlock');
    });
    after(() => killApp(app));

    it('shows the unlock panel for the sandbox database', async () => {
      assert.ok(shown(snap, 'panel-unlock'), 'panel-unlock is shown');
      assert.ok(!shown(snap, 'panel-setup'), 'panel-setup is hidden');
      assert.ok(!shown(snap, 'panel-empty'), 'panel-empty is hidden');
      assert.strictEqual(await textOf(app, 'unlock-db-path'), app.kdbxPath);
      assert.ok(flatText(snap).includes('Keystore locked'), 'tree says the keystore is locked');
    });

    it('has password and physical key unlock buttons', () => {
      for (const id of ['unlock-pw', 'btn-unlock-pw', 'btn-unlock-hw']) {
        assert.ok(shown(snap, id), `${id} is shown`);
      }
    });

    it('lists no entries and hides Import… and Lock while locked', async () => {
      assert.deepStrictEqual(await treeEntryPaths(app), []);
      assert.ok(!shown(snap, 'btn-import'), 'btn-import is hidden');
      assert.ok(!shown(snap, 'btn-lock'), 'btn-lock is hidden');
      assert.ok(shown(snap, 'btn-sync'), 'btn-sync is shown');
    });

    it('refuses a wrong master password', async () => {
      await evalType(app.port, '#unlock-pw', 'not-the-password');
      await evalClick(app.port, '#btn-unlock-pw');
      await waitShown(app, 'unlock-error');
      assert.match(await textOf(app, 'unlock-error'), /Incorrect Master Password/);
      assert.ok(!kdbxFixture.isUnlocked(app.kdbxPath), 'still locked');
    });

    it('unlocks with the master password and lists the entries', async () => {
      await evalType(app.port, '#unlock-pw', MASTER_PW);
      await evalClick(app.port, '#btn-unlock-pw');
      const after = await waitShown(app, 'panel-empty', 15000);
      assert.deepStrictEqual((await treeEntryPaths(app)).sort(), ['personal/email', 'work/github-token']);
      assert.ok(kdbxFixture.isUnlocked(app.kdbxPath), 'unlock session written');
      assert.ok(shown(after, 'btn-import'), 'btn-import is shown once unlocked');
      assert.ok(shown(after, 'btn-lock'), 'btn-lock is shown once unlocked');
    });

    it('locks again from the header', async () => {
      await evalClick(app.port, '#btn-lock');
      const after = await waitShown(app, 'panel-unlock');
      assert.ok(!kdbxFixture.isUnlocked(app.kdbxPath), 'unlock session cleared');
      assert.deepStrictEqual(await treeEntryPaths(app), []);
      assert.ok(!shown(after, 'btn-import'), 'btn-import is hidden again');
    });
  });

  describe('kdbx-unlocked: unlocked .kdbx with entries', { skip: NO_CLI }, () => {
    let app, snap;

    before(async () => {
      app = await launchApp('pass-manager', scenarios['kdbx-unlocked']);
      snap = await waitShown(app, 'panel-empty');
    });
    after(() => killApp(app));

    it('shows every entry and group in the tree', async () => {
      assert.deepStrictEqual((await treeEntryPaths(app)).sort(), [
        'personal/email',
        'wifi-home',
        'work/cloud/aws-prod',
        'work/github-token',
      ]);
      assert.deepStrictEqual((await treeGroupNames(app)).sort(), ['cloud', 'personal', 'work']);
      assert.ok(!shown(snap, 'panel-unlock'), 'panel-unlock is hidden');
      assert.ok(!shown(snap, 'panel-setup'), 'panel-setup is hidden');
    });

    it('has the Import… and Sync header buttons', async () => {
      assert.ok(shown(snap, 'btn-import'), 'btn-import is shown');
      assert.ok(shown(snap, 'btn-sync'), 'btn-sync is shown');
      assert.ok(shown(snap, 'btn-lock'), 'btn-lock is shown');
      assert.strictEqual((await textOf(app, 'btn-import')).trim(), 'Import…');
      assert.strictEqual((await textOf(app, 'btn-sync')).trim(), 'Sync');
    });

    it('opens an entry and shows its fields', async () => {
      await evalClick(app.port, '.tree-entry[data-path="work/github-token"]');
      await waitShown(app, 'panel-entry');
      await until(async () => (await valueOf(app, 'user-display')) === 'dev-user', 'entry fields to load');
      assert.strictEqual(await textOf(app, 'entry-path'), 'work/github-token');
      assert.strictEqual(await valueOf(app, 'user-display'), 'dev-user');
      assert.strictEqual(await valueOf(app, 'url-display'), 'https://github.com');
      assert.strictEqual(await valueOf(app, 'pw-display'), 'ghp_fake123');
      assert.strictEqual(await textOf(app, 'meta-display'), 'Fixture entry');
    });

    it('Import… opens the Quick Import panel for this keystore', async () => {
      await evalClick(app.port, '#btn-import');
      const s = await waitShown(app, 'panel-import');
      assert.strictEqual(await textOf(app, 'import-target-name'), 'robos-passwords.kdbx');
      assert.ok(shown(s, 'btn-import-browse'), 'btn-import-browse is shown');
      assert.ok(!shown(s, 'panel-entry'), 'panel-entry is hidden');
    });

    it('Sync opens the RobOS Server panel, not yet linked', async () => {
      await evalClick(app.port, '#btn-sync');
      const s = await waitShown(app, 'panel-sync');
      assert.ok(shown(s, 'sync-url'), 'sync-url is shown');
      assert.strictEqual(await valueOf(app, 'sync-url'), '', 'no server configured in the sandbox');
      assert.ok(!shown(s, 'panel-import'), 'panel-import is hidden');
    });
  });
});
