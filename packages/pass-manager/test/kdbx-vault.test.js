'use strict';

const { describe, it, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const os = require('os');

const kdbx = require('../../robos-lib/kdbx-vault');

describe('RobOS KeePassXC .kdbx Single-Archive Keystore & Physical Key Engine', () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-kdbx-test-'));
  const dbPath = path.join(tmpDir, 'robos-vault.kdbx');

  after(() => {
    try { kdbx.lockDatabase(); } catch {}
    try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch {}
  });

  it('creates an encrypted KDBX 4.1 single-file archive and binds a Physical Key (FIDO2 hmac-secret)', async () => {
    const res = await kdbx.initDatabase({
      dbPath,
      password: 'TestMasterPassword!2026',
      mode: 'hardware-unlock',
      useHardwareKey: true,
      simulate: true,
    });
    assert.equal(res.ok, true, res.error || 'initDatabase should succeed');
    assert.equal(fs.existsSync(dbPath), true, '.kdbx file should exist on disk');
    assert.equal(fs.existsSync(`${dbPath}.fido2.json`), true, 'FIDO2 hmac-secret envelope should exist');
    assert.equal(res.hardwareEnrolled, true);

    const st = kdbx.getVaultStatus({ dbPath });
    assert.equal(st.exists, true);
    assert.equal(st.unlocked, true);
    assert.equal(st.hasFido2Binding, true);
    assert.equal(st.fido2Enrollment.mode, 'hardware-unlock');
  });

  it('adds, lists, reads, moves, and deletes entries inside the .kdbx archive', () => {
    const add1 = kdbx.saveEntry({
      dbPath,
      entryPath: 'work/github',
      username: 'ndipiazza',
      password: 'ghp_SecretTokenValue123!',
      url: 'https://github.com',
      notes: 'GitHub PAT stored inside single .kdbx archive',
    });
    assert.equal(add1.ok, true, add1.error);

    const add2 = kdbx.saveEntry({
      dbPath,
      entryPath: 'cloud/aws-prod',
      username: 'admin@robos.local',
      password: 'AKIA_SecretPassword456!',
      url: 'https://console.aws.amazon.com',
      notes: 'Production AWS console',
    });
    assert.equal(add2.ok, true, add2.error);

    const list = kdbx.listEntries({ dbPath });
    assert.equal(list.ok, true, list.error);
    assert.ok(list.entries.includes('work/github'));
    assert.ok(list.entries.includes('cloud/aws-prod'));

    // List view metadata: every entry carries its group, username, URL and timestamps.
    assert.ok(Array.isArray(list.items), 'listEntries should return items with metadata');
    const gh = list.items.find(it => it.path === 'work/github');
    assert.ok(gh, 'work/github should be in items');
    assert.equal(gh.name, 'github');
    assert.equal(gh.group, 'work');
    assert.equal(gh.username, 'ndipiazza');
    assert.equal(gh.url, 'https://github.com');
    assert.ok(gh.created && !Number.isNaN(Date.parse(gh.created)), 'created should be an ISO date');
    assert.ok(gh.modified && !Number.isNaN(Date.parse(gh.modified)), 'modified should be an ISO date');
    assert.ok(Math.abs(Date.now() - Date.parse(gh.created)) < 10 * 60 * 1000, 'created should be recent');

    const item = kdbx.getEntry({ dbPath, entryPath: 'work/github' });
    assert.equal(item.ok, true, item.error);
    assert.equal(item.entry.username, 'ndipiazza');
    assert.equal(item.entry.password, 'ghp_SecretTokenValue123!');
    assert.equal(item.entry.url, 'https://github.com');

    // Move entry
    const mv = kdbx.moveEntry({ dbPath, fromPath: 'cloud/aws-prod', toPath: 'infra/aws-prod' });
    assert.equal(mv.ok, true, mv.error);
    const listAfterMove = kdbx.listEntries({ dbPath });
    assert.ok(listAfterMove.entries.includes('infra/aws-prod'));

    // Delete entry
    const del = kdbx.deleteEntry({ dbPath, entryPath: 'infra/aws-prod' });
    assert.equal(del.ok, true, del.error);
    const listAfterDel = kdbx.listEntries({ dbPath });
    assert.ok(!listAfterDel.entries.includes('infra/aws-prod'));
  });

  it('locks the .kdbx keystore and unlocks it using Physical Key FIDO2 hmac-secret touch', async () => {
    const lockRes = kdbx.lockDatabase();
    assert.equal(lockRes.ok, true);

    const lockedStatus = kdbx.getVaultStatus({ dbPath });
    assert.equal(lockedStatus.unlocked, false);

    // Listing while locked should report locked: true
    const lockedList = kdbx.listEntries({ dbPath });
    assert.equal(lockedList.locked, true);

    // Unlock using Physical Key FIDO2 hmac-secret
    const unlockRes = await kdbx.unlockWithHardwareKey({
      dbPath,
      simulate: true,
    });
    assert.equal(unlockRes.ok, true, unlockRes.error);
    assert.equal(unlockRes.unlockedVia, 'hardware-key');

    // Verify we can read entries again
    const item = kdbx.getEntry({ dbPath, entryPath: 'work/github' });
    assert.equal(item.ok, true);
    assert.equal(item.entry.password, 'ghp_SecretTokenValue123!');
  });

  it('locks and unlocks with Master Password and inspects KDBX cipher metadata', () => {
    kdbx.lockDatabase();
    const pwUnlock = kdbx.unlockWithPassword({
      dbPath,
      password: 'TestMasterPassword!2026',
    });
    assert.equal(pwUnlock.ok, true, pwUnlock.error);

    const info = kdbx.getDatabaseInfo({ dbPath });
    assert.equal(info.ok, true, info.error);
    assert.match(info.raw, /AES 256-bit|KDF/i);

    const gen = kdbx.generatePassword({ length: 28, upper: true, lower: true, digits: true, special: true });
    assert.equal(gen.ok, true);
    assert.equal(gen.password.length, 28);
  });
});

describe('KeePass XML entry metadata for the list view', () => {
  const xml = `<?xml version="1.0"?><KeePassFile><Meta><RecycleBinUUID>BIN==</RecycleBinUUID></Meta><Root>
    <Group><UUID>ROOT==</UUID><Name>Passwords</Name>
      <Entry><UUID>E1==</UUID><Times><LastModificationTime>2026-03-02T10:00:00Z</LastModificationTime><CreationTime>2026-01-05T09:00:00Z</CreationTime></Times>
        <String><Key>Password</Key><Value ProtectInMemory="True">nope</Value></String>
        <String><Key>Title</Key><Value>top &amp; level</Value></String>
        <String><Key>URL</Key><Value/></String>
        <String><Key>UserName</Key><Value>a&lt;b&gt;</Value></String>
        <History><Entry><UUID>E1==</UUID><Times><CreationTime>2020-01-01T00:00:00Z</CreationTime></Times><String><Key>Title</Key><Value>old title</Value></String></Entry></History>
      </Entry>
      <Group><UUID>G1==</UUID><Name>work</Name>
        <Group><UUID>G2==</UUID><Name>git</Name>
          <Entry><UUID>E2==</UUID><Times><LastModificationTime>AAWg4g4AAAA=</LastModificationTime><CreationTime>AAWg4g4AAAA=</CreationTime></Times>
            <String><Key>Title</Key><Value>github</Value></String>
            <String><Key>URL</Key><Value>https://github.com</Value></String>
          </Entry>
        </Group>
      </Group>
      <Group><UUID>BIN==</UUID><Name>Trash</Name>
        <Entry><UUID>E3==</UUID><String><Key>Title</Key><Value>deleted</Value></String></Entry>
      </Group>
    </Group>
    <DeletedObjects><DeletedObject><UUID>X==</UUID></DeletedObject></DeletedObjects>
  </Root></KeePassFile>`;

  it('reads paths, usernames, URLs and ISO + KDBX4 base64 times, skipping history and the recycle bin', () => {
    const items = kdbx.parseEntryMetaFromXml(xml);
    assert.deepEqual(items.map(i => i.path), ['top & level', 'work/git/github']);
    const [top, gh] = items;
    assert.equal(top.username, 'a<b>');
    assert.equal(top.group, '');
    assert.equal(top.created, '2026-01-05T09:00:00.000Z');
    assert.equal(top.modified, '2026-03-02T10:00:00.000Z');
    assert.equal(top.password, undefined, 'passwords are never kept');
    assert.equal(gh.group, 'work/git');
    assert.equal(gh.url, 'https://github.com');
    assert.equal(gh.created, '2026-12-01T00:00:00.000Z', 'base64 KDBX4 time decodes to ISO');
  });
});

describe('Whole-vault load for the desktop view (one keepassxc-cli export)', () => {
  it('parses every field, groups, attributes and attachments, skipping history and the recycle bin', () => {
    const xml = `<?xml version="1.0"?><KeePassFile><Meta><DatabaseName>Home</DatabaseName><RecycleBinUUID>BIN==</RecycleBinUUID></Meta><Root>
      <Group><UUID>ROOT==</UUID><Name>Passwords</Name>
        <Group><UUID>G1==</UUID><Name>work</Name><Notes>job stuff</Notes>
          <Entry><UUID>h7G9LnkOT1Sml0b43kA9bQ==</UUID><Tags>dev;ci</Tags>
            <Times><LastModificationTime>2026-03-02T10:00:00Z</LastModificationTime><CreationTime>2026-01-05T09:00:00Z</CreationTime><Expires>True</Expires><ExpiryTime>2027-01-01T00:00:00Z</ExpiryTime></Times>
            <String><Key>Notes</Key><Value>line1
line2</Value></String>
            <String><Key>Password</Key><Value ProtectInMemory="True">p&lt;w&amp;</Value></String>
            <String><Key>Title</Key><Value>github</Value></String>
            <String><Key>UserName</Key><Value>me</Value></String>
            <String><Key>URL</Key><Value>https://github.com</Value></String>
            <String><Key>Recovery</Key><Value>abc-123</Value></String>
            <Binary><Key>key.txt</Key><Value Ref="0"/></Binary>
            <CustomData><Item><Key>KPXC_X</Key><Value>ignored</Value></Item></CustomData>
            <History><Entry><UUID>h7G9LnkOT1Sml0b43kA9bQ==</UUID><String><Key>Title</Key><Value>old</Value></String></Entry></History>
          </Entry>
        </Group>
        <Group><UUID>BIN==</UUID><Name>Trash</Name>
          <Entry><UUID>E3==</UUID><String><Key>Title</Key><Value>deleted</Value></String></Entry>
        </Group>
      </Group>
    </Root></KeePassFile>`;
    const v = kdbx.parseVaultXml(xml);
    assert.equal(v.databaseName, 'Home');
    assert.deepEqual(v.groups.map(g => [g.path, g.notes]), [['work', 'job stuff']]);
    assert.equal(v.entries.length, 1);
    const e = v.entries[0];
    assert.equal(e.path, 'work/github');
    assert.equal(e.password, 'p<w&');
    assert.equal(e.notes, 'line1\nline2');
    assert.equal(e.tags, 'dev;ci');
    assert.equal(e.expires, true);
    assert.equal(e.expiryTime, '2027-01-01T00:00:00.000Z');
    assert.deepEqual(e.attributes, { Recovery: 'abc-123' });
    assert.deepEqual(e.attachments, ['key.txt']);
    assert.equal(e.historyCount, 1);
    assert.equal(e.uuidHex, '87b1bd2e790e4f54a69746f8de403d6d');
  });

  it('loads a real vault in one export and renames / moves entries in place', async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-kdbx-load-'));
    const dbPath = path.join(dir, 'load.kdbx');
    try {
      const init = await kdbx.initDatabase({ dbPath, masterPassword: 'pw-Load-2026' });
      assert.equal(init.ok, true, init.error);
      assert.equal(kdbx.saveEntry({ dbPath, entryPath: 'mail/fastmail', username: 'a@b.c', password: 's3cret', url: 'https://fastmail.com', notes: 'n' }).ok, true);
      const before = kdbx.loadVault({ dbPath });
      assert.equal(before.ok, true, before.error);
      const e = before.entries.find(x => x.path === 'mail/fastmail');
      assert.equal(e.password, 's3cret');
      assert.equal(e.username, 'a@b.c');

      const renamed = kdbx.saveEntry({ dbPath, entryPath: 'mail/fastmail', username: 'x@y.z', password: 's3cret', url: '', notes: '', knownExists: true, knownGroupExists: true, newTitle: 'Fastmail' });
      assert.equal(renamed.ok, true, renamed.error);
      assert.equal(renamed.entryPath, 'mail/Fastmail');

      const moved = kdbx.relocateEntry({ dbPath, from: 'mail/Fastmail', group: 'personal/mail' });
      assert.equal(moved.ok, true, moved.error);
      assert.equal(moved.entryPath, 'personal/mail/Fastmail');

      const after = kdbx.loadVault({ dbPath });
      const e2 = after.entries.find(x => x.path === 'personal/mail/Fastmail');
      assert.ok(e2, 'entry should be at its new path');
      assert.equal(e2.uuid, e.uuid, 'rename and move keep the UUID');
      assert.equal(e2.username, 'x@y.z');
      assert.ok(after.groups.some(g => g.path === 'personal/mail'));
    } finally {
      kdbx.lockDatabase({ dbPath });
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });
});
