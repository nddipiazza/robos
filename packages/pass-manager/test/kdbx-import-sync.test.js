'use strict';

// Quick Import All (keepassxc-cli merge) and two-device RobOS Server sync, end to end on real
// .kdbx files. Skipped when keepassxc-cli is not installed.

const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

let hasCli = true;
try { execFileSync('keepassxc-cli', ['--version'], { stdio: 'ignore' }); } catch { hasCli = false; }

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-kdbx-import-sync-'));
const prevConfig = process.env.ROBOS_CONFIG_DIR;
process.env.ROBOS_CONFIG_DIR = path.join(root, 'config-a');

const kdbx = require('../../robos-lib/kdbx-vault');
const sync = require('../../robos-lib/kdbx-sync');
const { startServer } = require('../server/sync-server.cjs');

const PW = 'Correct-Horse-Battery-2026';
const titles = (dbPath) => {
  const res = kdbx.listEntries({ dbPath });
  assert.equal(res.ok, true, res.error);
  return res.entries.slice().sort();
};
const useDevice = (name) => { process.env.ROBOS_CONFIG_DIR = path.join(root, `config-${name}`); };

describe('Quick Import All from another KeePassXC database', { skip: !hasCli && 'keepassxc-cli not installed' }, () => {
  const target = path.join(root, 'import', 'main.kdbx');
  const other = path.join(root, 'import', 'old-laptop.kdbx');

  before(async () => {
    useDevice('a');
    assert.equal((await kdbx.initDatabase({ dbPath: other, masterPassword: 'other-password' })).ok, true);
    kdbx.saveEntry({ dbPath: other, entryPath: 'work/github', username: 'octo', password: 'gh-secret', url: 'https://github.com' });
    kdbx.saveEntry({ dbPath: other, entryPath: 'banking/credit-union', username: 'me', password: 'cu-secret' });
    kdbx.saveEntry({ dbPath: other, entryPath: 'wifi', password: 'wifi-secret' });

    assert.equal((await kdbx.initDatabase({ dbPath: target, masterPassword: PW })).ok, true);
    kdbx.saveEntry({ dbPath: target, entryPath: 'email/fastmail', username: 'me@fm', password: 'fm-secret' });
  });

  it('lists the other database as an import candidate (already unlocked → 1-click)', () => {
    const res = kdbx.listImportCandidates({ dbPath: target });
    assert.equal(res.ok, true);
    const cand = res.candidates.find((c) => c.dbPath === path.resolve(other));
    assert.ok(cand, 'old-laptop.kdbx is offered');
    assert.equal(cand.unlocked, true);
    assert.ok(!res.candidates.some((c) => c.dbPath === path.resolve(target)), 'the active vault is not offered');
  });

  it('asks for the source password when the source is locked', () => {
    kdbx.lockDatabase({ dbPath: other });
    const res = kdbx.mergeDatabase({ dbPath: target, sourcePath: other });
    assert.equal(res.ok, false);
    assert.equal(res.needsSourceCredentials, true);
  });

  it('reports a wrong source password and a wrong "same master password" guess', () => {
    const wrong = kdbx.mergeDatabase({ dbPath: target, sourcePath: other, sourcePassword: 'nope' });
    assert.equal(wrong.ok, false);
    assert.equal(wrong.needsSourceCredentials, true);
    assert.match(wrong.error, /incorrect/);

    const same = kdbx.mergeDatabase({ dbPath: target, sourcePath: other, sameCredentials: true });
    assert.equal(same.ok, false);
    assert.match(same.error, /different master password/);
  });

  it('previews the import with a dry run without changing the target', () => {
    const before = fs.readFileSync(target);
    const res = kdbx.mergeDatabase({ dbPath: target, sourcePath: other, sourcePassword: 'other-password', dryRun: true });
    assert.equal(res.ok, true, res.error);
    assert.equal(res.dryRun, true);
    assert.equal(res.changed, false);
    assert.equal(res.wouldChange, true);
    const createdNames = res.changes.filter((c) => c.kind === 'created').map((c) => c.name).sort();
    assert.deepEqual(createdNames, ['banking', 'credit-union', 'github', 'wifi', 'work']);
    assert.ok(res.changes.every((c) => !c.uuid || /^[0-9a-f]{32}$/.test(c.uuid)));
    assert.deepEqual(fs.readFileSync(target), before, 'dry run leaves the file untouched');
  });

  it('imports every group and entry, keeping the target\'s own entries and master password', () => {
    const res = kdbx.mergeDatabase({ dbPath: target, sourcePath: other, sourcePassword: 'other-password' });
    assert.equal(res.ok, true, res.error);
    assert.equal(res.changed, true);
    assert.equal(res.summary.created, 5);
    assert.deepEqual(titles(target), ['banking/credit-union', 'email/fastmail', 'wifi', 'work/github']);
    const gh = kdbx.getEntry({ dbPath: target, entryPath: 'work/github' });
    assert.equal(gh.password, 'gh-secret');
    assert.equal(gh.url, 'https://github.com');

    kdbx.lockDatabase({ dbPath: target });
    assert.equal(kdbx.unlockWithPassword({ dbPath: target, masterPassword: PW }).ok, true, 'target still opens with its own password');
  });

  it('is idempotent: importing again changes nothing', () => {
    const res = kdbx.mergeDatabase({ dbPath: target, sourcePath: other, sourcePassword: 'other-password' });
    assert.equal(res.ok, true, res.error);
    assert.equal(res.changed, false);
    assert.equal(res.changes.length, 0);
  });

  it('brings in newer edits made in the source after the first import', async () => {
    assert.equal(kdbx.unlockWithPassword({ dbPath: other, masterPassword: 'other-password' }).ok, true);
    await new Promise((r) => setTimeout(r, 1100)); // KeePass timestamps have 1 s resolution
    kdbx.saveEntry({ dbPath: other, entryPath: 'wifi', password: 'new-wifi-secret' });
    const res = kdbx.mergeDatabase({ dbPath: target, sourcePath: other }); // uses the source's unlocked session
    assert.equal(res.ok, true, res.error);
    assert.equal(res.credentialSource, 'session');
    assert.ok(res.summary.updated >= 1, JSON.stringify(res.changes));
    assert.equal(kdbx.getEntry({ dbPath: target, entryPath: 'wifi' }).password, 'new-wifi-secret');
  });

  it('refuses to import a database into itself or a non-kdbx file', () => {
    assert.equal(kdbx.mergeDatabase({ dbPath: target, sourcePath: target, sameCredentials: true }).ok, false);
    const junk = path.join(root, 'import', 'notes.kdbx');
    fs.writeFileSync(junk, 'not a database');
    const res = kdbx.mergeDatabase({ dbPath: target, sourcePath: junk, sourcePassword: 'x' });
    assert.equal(res.ok, false);
    assert.match(res.error, /Not a KeePass/);
  });
});

describe('RobOS Server sync of a .kdbx vault across two devices', { skip: !hasCli && 'keepassxc-cli not installed' }, () => {
  let srv;
  const dbA = path.join(root, 'device-a', 'vault.kdbx');
  const dbB = path.join(root, 'device-b', 'vault.kdbx');
  let vaultId;

  before(async () => {
    srv = await startServer({ port: 0, host: '127.0.0.1', dataDir: path.join(root, 'server') });
    for (const dev of ['a', 'b']) {
      useDevice(dev);
      const st = sync.saveSettings({ serverUrl: srv.url, token: srv.token, deviceName: `device-${dev}` });
      assert.equal(st.hasToken, true);
    }
  });

  after(async () => {
    await srv.close();
    kdbx.lockDatabase();
    if (prevConfig === undefined) delete process.env.ROBOS_CONFIG_DIR;
    else process.env.ROBOS_CONFIG_DIR = prevConfig;
    fs.rmSync(root, { recursive: true, force: true });
  });

  it('stores the server token in a 0600 settings file and never returns it to the UI', () => {
    useDevice('a');
    assert.equal(fs.statSync(sync.getSettingsPath()).mode & 0o777, 0o600);
    const st = sync.getSettings();
    assert.equal(st.token, undefined);
    assert.equal(st.hasToken, true);
  });

  it('tests the connection and rejects a wrong token', async () => {
    useDevice('a');
    const okRes = await sync.testConnection();
    assert.equal(okRes.ok, true, okRes.error);
    const bad = await sync.testConnection({ token: 'wrong' });
    assert.equal(bad.ok, false);
    assert.equal(bad.status, 401);
  });

  it('device A publishes its vault to the RobOS Server', async () => {
    useDevice('a');
    assert.equal((await kdbx.initDatabase({ dbPath: dbA, masterPassword: PW })).ok, true);
    kdbx.saveEntry({ dbPath: dbA, entryPath: 'shared/netflix', username: 'family', password: 'n1' });
    const res = await sync.publish({ dbPath: dbA, name: 'Family' });
    assert.equal(res.ok, true, res.error);
    vaultId = res.vault.id;
    assert.equal(res.vault.revision, 1);
    const status = await sync.getStatus({ dbPath: dbA });
    assert.equal(status.state, 'in-sync');
  });

  it('device B links the server vault and downloads it', async () => {
    useDevice('b');
    const list = await sync.listRemoteVaults();
    assert.equal(list.ok, true, list.error);
    assert.deepEqual(list.vaults.map((v) => v.name), ['Family']);
    const res = await sync.link({ dbPath: dbB, vaultId });
    assert.equal(res.ok, true, res.error);
    assert.equal(res.action, 'downloaded');
    assert.equal(kdbx.unlockWithPassword({ dbPath: dbB, masterPassword: PW }).ok, true);
    assert.deepEqual(titles(dbB), ['shared/netflix']);
  });

  it('device B edits and uploads; device A downloads (fast-forward both ways)', async () => {
    useDevice('b');
    kdbx.saveEntry({ dbPath: dbB, entryPath: 'shared/wifi', password: 'w1' });
    assert.equal((await sync.getStatus({ dbPath: dbB })).state, 'local-ahead');
    const up = await sync.sync({ dbPath: dbB });
    assert.equal(up.ok, true, up.error);
    assert.equal(up.action, 'uploaded');
    assert.equal(up.vault.revision, 2);

    useDevice('a');
    assert.equal((await sync.getStatus({ dbPath: dbA })).state, 'remote-ahead');
    const down = await sync.sync({ dbPath: dbA });
    assert.equal(down.ok, true, down.error);
    assert.equal(down.action, 'downloaded');
    assert.deepEqual(titles(dbA), ['shared/netflix', 'shared/wifi']);
  });

  it('merges when both devices changed the vault, without losing either side', async () => {
    useDevice('a');
    kdbx.saveEntry({ dbPath: dbA, entryPath: 'shared/hulu', password: 'h1' });
    useDevice('b');
    kdbx.saveEntry({ dbPath: dbB, entryPath: 'kids/minecraft', password: 'm1' });
    const upB = await sync.sync({ dbPath: dbB });
    assert.equal(upB.action, 'uploaded', upB.error);

    useDevice('a');
    assert.equal((await sync.getStatus({ dbPath: dbA })).state, 'diverged');
    const merged = await sync.sync({ dbPath: dbA });
    assert.equal(merged.ok, true, merged.error);
    assert.equal(merged.action, 'merged');
    assert.ok(merged.merges[0].summary.created >= 1);
    assert.deepEqual(titles(dbA), ['kids/minecraft', 'shared/hulu', 'shared/netflix', 'shared/wifi']);

    useDevice('b');
    const pull = await sync.sync({ dbPath: dbB });
    assert.equal(pull.action, 'downloaded', pull.error);
    assert.deepEqual(titles(dbB), ['kids/minecraft', 'shared/hulu', 'shared/netflix', 'shared/wifi']);
    assert.equal((await sync.sync({ dbPath: dbB })).action, 'up-to-date');
  });

  it('propagates deletions through the merge', async () => {
    useDevice('b');
    kdbx.deleteEntry({ dbPath: dbB, entryPath: 'shared/hulu' });
    assert.equal((await sync.sync({ dbPath: dbB })).action, 'uploaded');
    useDevice('a');
    kdbx.saveEntry({ dbPath: dbA, entryPath: 'shared/disney', password: 'd1' });
    const merged = await sync.sync({ dbPath: dbA });
    assert.equal(merged.action, 'merged', merged.error);
    const list = titles(dbA);
    assert.ok(!list.includes('shared/hulu'), `hulu deleted on B stays deleted: ${list}`);
    assert.ok(list.includes('shared/disney'));
  });

  it('needs the local vault unlocked to merge, and says so', async () => {
    useDevice('b');
    kdbx.saveEntry({ dbPath: dbB, entryPath: 'kids/roblox', password: 'r1' });
    kdbx.lockDatabase({ dbPath: dbB });
    const res = await sync.sync({ dbPath: dbB });
    assert.equal(res.ok, false);
    assert.equal(res.code, 'locked');
    assert.equal(kdbx.unlockWithPassword({ dbPath: dbB, masterPassword: PW }).ok, true);
    assert.equal((await sync.sync({ dbPath: dbB })).action, 'merged');
  });

  it('restores an older revision as the newest one, keeping a backup, and other devices follow', async () => {
    useDevice('a');
    assert.equal((await sync.sync({ dbPath: dbA })).ok, true);
    const revs = await sync.listRevisions({ vaultId });
    assert.equal(revs.ok, true, revs.error);
    const latest = revs.revisions[0].revision;
    assert.ok(revs.revisions.some((r) => r.revision === 4), 'revision 4 (before hulu was deleted) is retained');

    const res = await sync.restoreRevision({ dbPath: dbA, revision: 4 });
    assert.equal(res.ok, true, res.error);
    assert.equal(res.action, 'restored');
    assert.equal(res.vault.revision, latest + 1, 'restore is recorded as a new revision, history kept');
    assert.ok(fs.existsSync(res.backupPath), 'pre-restore copy saved');
    assert.ok(titles(dbA).includes('shared/hulu'), 'hulu is back');
    assert.ok(!titles(dbA).includes('kids/roblox'), 'later entries rolled back');
    assert.equal((await sync.getStatus({ dbPath: dbA })).state, 'in-sync');

    useDevice('b');
    const pull = await sync.sync({ dbPath: dbB });
    assert.equal(pull.action, 'downloaded', pull.error);
    assert.deepEqual(titles(dbB), titles(dbA));
    // dbB stays unlocked after the swap: the master password did not change.
    assert.equal(kdbx.getVaultStatus({ dbPath: dbB }).unlocked, true);
    fs.rmSync(res.backupPath);
  });

  it('downloads a revision to a standalone .kdbx file', async () => {
    useDevice('a');
    const dest = path.join(root, 'device-a', 'family-r1.kdbx');
    const res = await sync.downloadTo({ vaultId, revision: 1, destPath: dest });
    assert.equal(res.ok, true, res.error);
    assert.equal(kdbx.isKdbxFile(dest), true);
    const again = await sync.downloadTo({ vaultId, revision: 1, destPath: dest });
    assert.equal(again.ok, false, 'does not overwrite without asking');
  });

  it('renames and deletes the server vault, clearing local links', async () => {
    useDevice('a');
    const ren = await sync.renameRemoteVault({ vaultId, name: 'Family 2027' });
    assert.equal(ren.ok, true, ren.error);
    assert.equal(sync.getLink(dbA).vaultName, 'Family 2027');
    const del = await sync.deleteRemoteVault({ vaultId });
    assert.equal(del.ok, true, del.error);
    assert.equal(sync.getLink(dbA), null);
    assert.equal(fs.existsSync(dbA), true, 'deleting the server copy keeps the local file');
    useDevice('b');
    const res = await sync.sync({ dbPath: dbB });
    assert.equal(res.ok, false);
    assert.equal(res.code, 'remote-missing');
  });
});
