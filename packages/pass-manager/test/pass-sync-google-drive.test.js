'use strict';

// RobOS Pass Sync ⇄ Google Drive mirror, end to end on real .kdbx files against the in-memory
// Google Drive (packages/robos-test/lib/mock-gdrive-server.js). A "phone" is played by editing
// the Drive file directly, the way KeePassDX / KeePass2Android / Strongbox write it back.
// Skipped when keepassxc-cli is not installed.

const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { execFileSync } = require('child_process');

let hasCli = true;
try { execFileSync('keepassxc-cli', ['--version'], { stdio: 'ignore' }); } catch { hasCli = false; }

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-pass-sync-gdrive-'));
const prev = { HOME: process.env.HOME, ROBOS_CONFIG_DIR: process.env.ROBOS_CONFIG_DIR, ROBOS_GDRIVE_API_BASE: process.env.ROBOS_GDRIVE_API_BASE };
process.env.HOME = path.join(root, 'server-home'); // the RobOS Server's Cloud Accounts live here
process.env.ROBOS_CONFIG_DIR = path.join(root, 'laptop');
process.env.ROBOS_GDRIVE_RETRY_BASE_MS = '5';
fs.mkdirSync(process.env.HOME, { recursive: true });

const kdbx = require('../../robos-lib/kdbx-vault');
const sync = require('../../robos-lib/kdbx-sync');
const cloudAccounts = require('../../robos-lib/cloud-accounts');
const backends = require('../../robos-lib/config-sync-backends');
const { startMockDrive } = require('../../robos-test/lib/mock-gdrive-server');
const { startServer } = require('../server/sync-server.cjs');
const { VaultStore } = require('../server/vault-store.cjs');
const { parseFileRef } = require('../server/drive-mirror.cjs');

const PW = 'Family-Vault-2026!';
const EMAIL = 'family.vault@gmail.com';
const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');

describe('RobOS Pass Sync mirrors vaults to Google Drive for phone KeePass apps', { skip: !hasCli && 'keepassxc-cli not installed' }, () => {
  let drive;
  let srv;
  let vaultId;
  let accountId;
  const laptop = path.join(root, 'laptop', 'vault', 'family.kdbx');
  const phoneFile = path.join(root, 'phone', 'Family.kdbx');

  const titles = (dbPath) => kdbx.listEntries({ dbPath }).entries.slice().sort();
  const driveFile = () => drive.files.get(srv.store.get(vaultId).drive.fileId);

  /** The phone opens the Drive file, adds an entry and saves it back to Drive. */
  async function phoneAdds(entryPath) {
    fs.mkdirSync(path.dirname(phoneFile), { recursive: true });
    fs.writeFileSync(phoneFile, driveFile().content);
    assert.equal(kdbx.unlockWithPassword({ dbPath: phoneFile, masterPassword: PW }).ok, true);
    await new Promise((r) => setTimeout(r, 1100)); // KeePass timestamps have 1 s resolution
    assert.equal(kdbx.saveEntry({ dbPath: phoneFile, entryPath, password: `${entryPath}-pw` }).ok, true);
    const f = driveFile();
    f.content = fs.readFileSync(phoneFile);
    f.modifiedTime = new Date(Date.now() + 5).toISOString();
  }

  function phoneSees() {
    fs.mkdirSync(path.dirname(phoneFile), { recursive: true });
    fs.writeFileSync(phoneFile, driveFile().content);
    kdbx.unlockWithPassword({ dbPath: phoneFile, masterPassword: PW });
    return titles(phoneFile);
  }

  before(async () => {
    drive = await startMockDrive({ users: { 'tok-family': EMAIL } });
    process.env.ROBOS_GDRIVE_API_BASE = drive.url;
    const saved = cloudAccounts.saveAccount({
      provider: 'google',
      email: EMAIL,
      accessToken: 'tok-family',
      refreshToken: 'refresh-family',
      scopes: ['openid', 'email', 'https://www.googleapis.com/auth/drive'],
    });
    accountId = (saved.account || saved).id || cloudAccounts.getAccountById(EMAIL).id;
    srv = await startServer({ port: 0, host: '127.0.0.1', dataDir: path.join(root, 'server'), drivePollSeconds: 0, log: () => {} });
    sync.saveSettings({ serverUrl: srv.url, token: srv.token, deviceName: 'laptop' });

    assert.equal((await kdbx.initDatabase({ dbPath: laptop, masterPassword: PW })).ok, true);
    kdbx.saveEntry({ dbPath: laptop, entryPath: 'shared/netflix', password: 'n1' });
    const pub = await sync.publish({ dbPath: laptop, name: 'Family' });
    assert.equal(pub.ok, true, pub.error);
    vaultId = pub.vault.id;
  });

  after(async () => {
    await srv.close();
    await drive.close();
    kdbx.lockDatabase();
    for (const [k, v] of Object.entries(prev)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; }
    fs.rmSync(root, { recursive: true, force: true });
  });

  it('lists the Google accounts signed in on the RobOS Server', async () => {
    const res = await sync.googleAccounts();
    assert.equal(res.ok, true, res.error);
    assert.deepEqual(res.accounts.map((a) => [a.email, a.driveAccess]), [[EMAIL, true]]);
  });

  it('refuses an account that is not signed in on the server', async () => {
    const res = await sync.setDriveMirror({ vaultId, accountId: 'google-nobody' });
    assert.equal(res.ok, false);
    assert.equal(res.status, 400);
    assert.match(res.error, /Sign in with Google on the RobOS Server/);
  });

  it('turns on the mirror: "RobOS Pass Sync/Family.kdbx" appears in My Drive with the server copy', async () => {
    const res = await sync.setDriveMirror({ vaultId, accountId });
    assert.equal(res.ok, true, res.error);
    assert.equal(res.result.action, 'created');
    const g = res.googleDrive;
    assert.equal(g.accountEmail, EMAIL);
    assert.equal(g.folderName, 'RobOS Pass Sync');
    assert.equal(g.fileName, 'Family.kdbx');
    assert.equal(g.syncedRevision, 1);
    assert.match(g.webViewLink, /^https:\/\/drive\.google\.com\/file\/d\//);
    const f = driveFile();
    assert.equal(drive.files.get(f.parents[0]).name, 'RobOS Pass Sync');
    assert.equal(sha(f.content), srv.store.get(vaultId).sha256);
  });

  it('pushes each new server revision to Drive', async () => {
    kdbx.saveEntry({ dbPath: laptop, entryPath: 'shared/wifi', password: 'w1' });
    assert.equal((await sync.sync({ dbPath: laptop })).action, 'uploaded');
    const res = await sync.syncDriveMirror({ vaultId });
    assert.equal(res.ok, true, res.error);
    assert.ok(['pushed', 'up-to-date'].includes(res.result.action), res.result.action); // the debounced push may have run first
    assert.equal(res.googleDrive.syncedRevision, 2);
    assert.deepEqual(phoneSees(), ['shared/netflix', 'shared/wifi']);
    const again = await sync.syncDriveMirror({ vaultId });
    assert.equal(again.result.action, 'up-to-date');
  });

  it('imports a phone edit as the next server revision, and the laptop downloads it', async () => {
    await phoneAdds('phone/bank-app');
    const res = await sync.syncDriveMirror({ vaultId });
    assert.equal(res.result.action, 'imported', res.error);
    assert.equal(res.vault.revision, 3);
    assert.equal(res.vault.updatedBy, `Google Drive (${EMAIL})`);
    const down = await sync.sync({ dbPath: laptop });
    assert.equal(down.action, 'downloaded', down.error);
    assert.deepEqual(titles(laptop), ['phone/bank-app', 'shared/netflix', 'shared/wifi']);
  });

  it('when phone and laptop both change, holds the phone copy for a desktop merge instead of overwriting it', async () => {
    await phoneAdds('phone/doctor');
    kdbx.saveEntry({ dbPath: laptop, entryPath: 'shared/disney', password: 'd1' });
    assert.equal((await sync.sync({ dbPath: laptop })).action, 'uploaded');

    const res = await sync.syncDriveMirror({ vaultId });
    assert.equal(res.result.action, 'incoming');
    assert.equal(res.vault.incoming.length, 1);
    assert.equal(res.vault.incoming[0].id, 'google-drive');
    const phoneCopy = sha(driveFile().content);

    const held = await sync.syncDriveMirror({ vaultId });
    assert.equal(held.result.action, 'waiting-merge');
    assert.equal(sha(driveFile().content), phoneCopy, 'the phone copy on Drive is not overwritten');

    const status = await sync.getStatus({ dbPath: laptop });
    assert.equal(status.state, 'incoming');
  });

  it('the laptop merges the phone copy, and the merge goes back to Drive for the phone', async () => {
    const merged = await sync.sync({ dbPath: laptop });
    assert.equal(merged.ok, true, merged.error);
    assert.equal(merged.action, 'merged');
    assert.ok(merged.merges.some((m) => m.source === 'google-drive' && m.summary.created >= 1), JSON.stringify(merged.merges));
    assert.deepEqual(merged.resolved, [`google-drive`]);
    assert.deepEqual(titles(laptop), ['phone/bank-app', 'phone/doctor', 'shared/disney', 'shared/netflix', 'shared/wifi']);
    assert.equal(srv.store.get(vaultId).incoming.length, 0);

    const push = await sync.syncDriveMirror({ vaultId });
    assert.ok(['pushed', 'up-to-date'].includes(push.result.action), push.result.action);
    assert.equal(sha(driveFile().content), srv.store.get(vaultId).sha256);
    assert.deepEqual(phoneSees(), ['phone/bank-app', 'phone/doctor', 'shared/disney', 'shared/netflix', 'shared/wifi']);
  });

  it('recreates the Drive file if someone deletes it', async () => {
    const oldId = srv.store.get(vaultId).drive.fileId;
    drive.files.delete(oldId);
    const res = await sync.syncDriveMirror({ vaultId });
    assert.equal(res.result.action, 'created');
    assert.notEqual(res.googleDrive.fileId, oldId);
    assert.match(res.googleDrive.lastError, /deleted/);
    assert.equal(sha(driveFile().content), srv.store.get(vaultId).sha256);
  });

  it('can adopt an existing .kdbx on Drive; differences are merged by the desktop', async () => {
    // A copy the phone has been using, with an entry the server never saw.
    fs.writeFileSync(phoneFile, driveFile().content);
    kdbx.unlockWithPassword({ dbPath: phoneFile, masterPassword: PW });
    await new Promise((r) => setTimeout(r, 1100));
    kdbx.saveEntry({ dbPath: phoneFile, entryPath: 'phone/gym', password: 'g1' });
    const client = backends.createDriveClient({ tokens: { get: async () => 'tok-family' } });
    const up = await client.upload('Family (phone).kdbx', drive.rootId(EMAIL), fs.readFileSync(phoneFile));

    const res = await sync.setDriveMirror({ vaultId, accountId, file: `https://drive.google.com/file/d/${up.id}/view?usp=sharing` });
    assert.equal(res.ok, true, res.error);
    assert.equal(res.googleDrive.fileId, up.id);
    assert.equal(res.googleDrive.fileName, 'Family (phone).kdbx');
    assert.equal(res.result.action, 'incoming');

    const merged = await sync.sync({ dbPath: laptop });
    assert.equal(merged.action, 'merged', merged.error);
    assert.ok(titles(laptop).includes('phone/gym'));
    await sync.syncDriveMirror({ vaultId });
    assert.equal(sha(drive.files.get(up.id).content), srv.store.get(vaultId).sha256);
  });

  it('creates a new server vault from a .kdbx already on Google Drive', async () => {
    const other = path.join(root, 'phone', 'Work.kdbx');
    assert.equal((await kdbx.initDatabase({ dbPath: other, masterPassword: 'work-pw' })).ok, true);
    kdbx.saveEntry({ dbPath: other, entryPath: 'vpn', password: 'v1' });
    const client = backends.createDriveClient({ tokens: { get: async () => 'tok-family' } });
    const up = await client.upload('Work.kdbx', drive.rootId(EMAIL), fs.readFileSync(other));

    const res = await sync.createVaultFromDrive({ accountId, file: up.id });
    assert.equal(res.ok, true, res.error);
    assert.equal(res.vault.name, 'Work');
    assert.equal(res.vault.revision, 1);
    assert.equal(res.vault.googleDrive.fileId, up.id);

    const desk = path.join(root, 'laptop', 'vault', 'work.kdbx');
    const linked = await sync.link({ dbPath: desk, vaultId: res.vault.id });
    assert.equal(linked.action, 'downloaded', linked.error);
    assert.equal(kdbx.unlockWithPassword({ dbPath: desk, masterPassword: 'work-pw' }).ok, true);
    assert.deepEqual(titles(desk), ['vpn']);

    const notKdbx = await client.upload('notes.txt', drive.rootId(EMAIL), Buffer.from('hello'));
    const bad = await sync.createVaultFromDrive({ accountId, file: notKdbx.id });
    assert.equal(bad.ok, false);
    assert.equal(bad.status, 415);
  });

  it('stops mirroring without deleting the Drive file', async () => {
    const fileId = srv.store.get(vaultId).drive.fileId;
    const res = await sync.disableDriveMirror({ vaultId });
    assert.equal(res.ok, true, res.error);
    assert.equal(res.vault.googleDrive, null);
    assert.ok(drive.files.has(fileId));
  });
});

describe('Google Drive mirror helpers', () => {
  it('parses Drive file links and IDs', () => {
    const id = '1AbCdEfGhIjKlMnOpQrStUvWxYz012345';
    for (const ref of [
      `https://drive.google.com/file/d/${id}/view?usp=sharing`,
      `https://drive.google.com/file/d/${id}/view?usp=drive_link`,
      `https://drive.google.com/open?id=${id}`,
      `https://drive.google.com/uc?id=${id}&export=download`,
      id,
    ]) assert.equal(parseFileRef(ref), id, ref);
    assert.throws(() => parseFileRef('https://drive.google.com/drive/folders/'), /not a Google Drive file link/);
  });

  it('a merge only resolves the incoming copy it actually merged', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-incoming-'));
    try {
      const store = new VaultStore({ dataDir: dir });
      const magic = Buffer.from([0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5]);
      const kd = (t) => Buffer.concat([magic, Buffer.from(t)]);
      const v = store.create({ name: 'V', content: kd('r1') });
      const first = store.setIncoming(v.id, { source: 'google-drive', content: kd('phone-1') });
      const second = store.setIncoming(v.id, { source: 'google-drive', content: kd('phone-2') });
      assert.notEqual(first.sha256, second.sha256);
      assert.equal(store.get(v.id).incoming.length, 1, 'a newer copy from the same source replaces the old one');
      // A desktop that merged phone-1 must not drop phone-2.
      const res = store.update(v.id, { content: kd('r2'), baseRevision: 1, resolves: [`google-drive:${first.sha256}`] });
      assert.deepEqual(res.resolved, []);
      assert.equal(store.get(v.id).incoming.length, 1);
      const res2 = store.update(v.id, { content: kd('r3'), baseRevision: 2, resolves: [`google-drive:${second.sha256}`] });
      assert.deepEqual(res2.resolved, ['google-drive']);
      assert.equal(store.get(v.id).incoming.length, 0);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });
});
