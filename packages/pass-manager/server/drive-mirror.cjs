'use strict';

// RobOS Pass Sync — Google Drive mirror.
//
// Mirrors a server vault to one .kdbx file in Google Drive, so KeePass apps that open files
// from Drive (KeePassDX, KeePass2Android, Strongbox, KeePassXC on another computer) use the
// same vault as RobOS Pass Manager. The Google account is one signed in on the RobOS Server
// through RobOS Cloud Accounts (Preferences → Cloud Suite Accounts, with Drive access).
//
// The server never has the master password, so it never merges. Each cycle:
//   Drive file unchanged, server has a newer revision   → upload the revision to Drive
//   Drive file changed, server unchanged since the push  → store it as the next revision
//   Drive file changed AND server changed                → keep the Drive copy as an
//       "incoming" copy and stop pushing; Pass Manager on a desktop merges it with
//       keepassxc-cli on its next sync, uploads the result, and the merge is pushed to Drive.

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { VaultStore, StoreError, isKdbx, sha256 } = require('./vault-store.cjs');

const DEFAULT_FOLDER = 'RobOS Pass Sync';
const FOLDER_MIME = 'application/vnd.google-apps.folder';
const FILE_FIELDS = 'id,name,parents,mimeType,modifiedTime,size,md5Checksum,trashed';
const DRIVE_SOURCE = 'google-drive';
const md5 = (buf) => crypto.createHash('md5').update(buf).digest('hex');

/** Load a robos-lib module from the repo checkout or the installed shared copy. */
function defaultLib(name) {
  const dirs = [
    process.env.ROBOS_SHARED_LIB,
    path.join(__dirname, '..', '..', 'robos-lib'),
    '/usr/local/share/robos/robos-lib',
  ].filter(Boolean);
  for (const dir of dirs) {
    const file = path.join(dir, `${name}.js`);
    if (fs.existsSync(file)) return require(file);
  }
  throw new StoreError(501, 'Google Drive needs RobOS robos-lib on this server (set ROBOS_SHARED_LIB).');
}

/**
 * A Google Drive file link or ID → file ID.
 *   https://drive.google.com/file/d/<id>/view?usp=sharing
 *   https://drive.google.com/open?id=<id>, https://drive.google.com/uc?id=<id>
 *   <id>
 */
function parseFileRef(input) {
  const raw = String(input || '').trim();
  if (!raw) throw new StoreError(400, 'Paste the Google Drive link or ID of the .kdbx file.');
  if (/^https?:\/\//i.test(raw)) {
    let url;
    try { url = new URL(raw); } catch { throw new StoreError(400, 'That is not a valid link.'); }
    const m = url.pathname.match(/\/file\/d\/([A-Za-z0-9_-]+)/);
    if (m) return m[1];
    const id = url.searchParams.get('id');
    if (id && /^[A-Za-z0-9_-]+$/.test(id)) return id;
    throw new StoreError(400, 'That link is not a Google Drive file link. In Drive, choose Share → Copy link on the .kdbx file.');
  }
  if (/^[A-Za-z0-9_-]{10,}$/.test(raw)) return raw;
  throw new StoreError(400, `"${raw}" is not a Google Drive file link or ID.`);
}

function safeFileName(name) {
  const base = String(name || 'vault').replace(/[\\/:*?"<>|\u0000-\u001f]+/g, '-').trim().slice(0, 100) || 'vault';
  return /\.kdbx$/i.test(base) ? base : `${base}.kdbx`;
}

function driveError(e) {
  if (e instanceof StoreError) return e;
  const status = e && (e.status === 404 ? 404 : e.status === 401 || e.status === 403 ? 403 : 502);
  return new StoreError(status || 502, (e && e.message) || 'Google Drive request failed.');
}

function createDriveMirror({ store, lib = defaultLib, log = () => {} } = {}) {
  const locks = new Map();
  const timers = new Map();
  let interval = null;

  function withLock(id, fn) {
    const prev = locks.get(id) || Promise.resolve();
    const next = prev.then(fn, fn);
    const settled = next.catch(() => {});
    locks.set(id, settled);
    settled.then(() => { if (locks.get(id) === settled) locks.delete(id); });
    return next;
  }

  function listAccounts() {
    const ca = lib('cloud-accounts');
    return ca.listAccounts().accounts
      .filter((a) => a.provider === 'google' && (a.hasAccessToken || a.hasRefreshToken))
      .map((a) => ({
        id: a.id,
        email: a.email,
        label: a.label,
        isDefault: Boolean(a.isDefault),
        driveAccess: (a.scopes || []).some((s) => String(s).includes('/auth/drive')),
      }));
  }

  function resolveAccount(accountId) {
    const ca = lib('cloud-accounts');
    const acc = ca.getAccountById(accountId || '');
    if (!acc || acc.provider !== 'google') {
      throw new StoreError(400, 'Sign in with Google on the RobOS Server first (RobOS Preferences → Cloud Suite Accounts, with Google Drive access).');
    }
    if (!acc.accessToken && !acc.refreshToken) {
      throw new StoreError(400, `${acc.email || acc.label} needs to sign in again on the RobOS Server.`);
    }
    return acc;
  }

  function driveFor(accountId) {
    const backends = lib('config-sync-backends');
    return backends.createDriveClient({ tokens: backends.googleTokenProvider(accountId) });
  }

  async function getFileOrNull(drive, fileId) {
    try {
      const f = await drive.getFile(fileId, FILE_FIELDS);
      return f && !f.trashed ? f : null;
    } catch (e) {
      if (e && e.status === 404) return null;
      throw e;
    }
  }

  function changedSinceSeen(d, info) {
    if (info.md5Checksum && d.seenMd5) return info.md5Checksum !== d.seenMd5;
    return info.modifiedTime !== d.seenModifiedTime;
  }

  /** Upload the server's latest revision to Drive (create the file if needed). */
  async function pushHead(id, drive, d) {
    const { meta, content } = store.read(id);
    let fileId = d.fileId;
    let created = false;
    if (fileId) {
      await drive.updateContent(fileId, content);
    } else {
      let folderId = d.folderId;
      if (!folderId) {
        const dir = await findOrCreateFolder(drive, '');
        folderId = dir.id;
        store.patchDrive(id, { folderId: dir.id, folderName: dir.name });
      }
      fileId = (await drive.upload(d.fileName || safeFileName(meta.name), folderId, content)).id;
      created = true;
    }
    const info = await drive.getFile(fileId, FILE_FIELDS);
    store.patchDrive(id, {
      fileId,
      syncedRevision: meta.revision,
      seenMd5: md5(content),
      seenModifiedTime: info.modifiedTime,
      lastSyncedAt: new Date().toISOString(),
      lastAction: created ? 'created' : 'pushed',
    });
    return { action: created ? 'created' : 'pushed', revision: meta.revision };
  }

  /** One mirror cycle for a vault. Returns { action }. */
  async function cycle(id) {
    let meta = store.get(id);
    let d = meta.drive;
    if (!d || d.enabled === false) return { action: 'disabled' };
    const now = () => new Date().toISOString();
    const drive = driveFor(d.accountId);

    try {
      // 1. No Drive file yet (or it was deleted / trashed): create it from the latest revision.
      let info = d.fileId ? await getFileOrNull(drive, d.fileId) : null;
      if (!info) {
        if (d.fileId) store.patchDrive(id, { fileId: '', lastError: 'The Drive file was deleted; it was created again.' });
        const res = await pushHead(id, drive, { ...d, fileId: '' });
        store.patchDrive(id, { lastCheckedAt: now(), lastError: d.fileId ? 'The Drive file was deleted; it was created again.' : '' });
        return res;
      }

      // 2. Someone edited the Drive file (a phone KeePass app, KeePassXC elsewhere).
      if (changedSinceSeen(d, info)) {
        const content = await drive.download(d.fileId);
        const digest = sha256(content);
        const seen = { seenMd5: md5(content), seenModifiedTime: info.modifiedTime, lastCheckedAt: now() };
        meta = store.get(id);
        if (digest === meta.sha256) {
          store.patchDrive(id, { ...seen, syncedRevision: meta.revision, lastSyncedAt: now(), lastAction: 'in-sync', lastError: '' });
          return { action: 'in-sync' };
        }
        if (!isKdbx(content)) {
          store.patchDrive(id, { lastCheckedAt: now(), lastError: `${info.name} on Google Drive is no longer a .kdbx database; it was left alone.` });
          return { action: 'invalid' };
        }
        const label = `Google Drive (${d.accountEmail || 'phone'})`;
        if (meta.revision === d.syncedRevision && !(meta.incoming || []).some((i) => i.id === DRIVE_SOURCE)) {
          try {
            const res = store.update(id, { content, baseRevision: meta.revision, device: label });
            store.patchDrive(id, { ...seen, syncedRevision: res.meta.revision, lastSyncedAt: now(), lastAction: 'imported', lastError: '' });
            log(`[pass-sync] ${meta.name}: imported Google Drive edit as revision ${res.meta.revision}`);
            return { action: 'imported', revision: res.meta.revision };
          } catch (e) {
            if (!(e instanceof StoreError) || e.status !== 409) throw e;
          }
        }
        store.setIncoming(id, { source: DRIVE_SOURCE, label, content });
        store.patchDrive(id, { ...seen, lastAction: 'incoming', lastError: '' });
        log(`[pass-sync] ${meta.name}: Google Drive and the server both changed; waiting for a desktop merge`);
        return { action: 'incoming' };
      }

      // 3. A Drive copy is waiting for a desktop merge: don't overwrite it on Drive yet.
      meta = store.get(id);
      if ((meta.incoming || []).some((i) => i.id === DRIVE_SOURCE)) {
        store.patchDrive(id, { lastCheckedAt: now(), lastAction: 'waiting-merge' });
        return { action: 'waiting-merge' };
      }

      // 4. Server has a newer revision: push it, unless Drive changed in the meantime.
      if (meta.revision !== d.syncedRevision) {
        const fresh = await getFileOrNull(drive, d.fileId);
        if (fresh && changedSinceSeen(d, fresh)) return cycle(id);
        const res = await pushHead(id, drive, d);
        store.patchDrive(id, { lastCheckedAt: now(), lastError: '' });
        log(`[pass-sync] ${meta.name}: pushed revision ${res.revision} to Google Drive`);
        return res;
      }

      store.patchDrive(id, { lastCheckedAt: now(), lastAction: d.lastAction === 'waiting-merge' ? 'in-sync' : (d.lastAction || 'in-sync'), lastError: '' });
      return { action: 'up-to-date' };
    } catch (e) {
      const err = driveError(e);
      try { store.patchDrive(id, { lastCheckedAt: now(), lastError: err.message }); } catch {}
      throw err;
    }
  }

  function syncNow(id) {
    store.get(id); // 404 for unknown vaults
    return withLock(id, () => cycle(id));
  }

  /** Run a cycle soon (debounced), e.g. right after a desktop uploads a revision. */
  function schedule(id, delayMs = 1500) {
    let meta;
    try { meta = store.get(id); } catch { return; }
    if (!meta.drive || meta.drive.enabled === false) return;
    clearTimeout(timers.get(id));
    timers.set(id, setTimeout(() => {
      timers.delete(id);
      syncNow(id).catch((e) => log(`[pass-sync] Google Drive sync of ${meta.name} failed: ${e.message}`));
    }, delayMs));
  }

  async function adoptExistingFile(drive, fileId) {
    let info;
    try { info = await drive.getFile(fileId, FILE_FIELDS); } catch (e) { throw driveError(e); }
    if (!info || info.trashed) throw new StoreError(404, 'That Google Drive file is in the trash or no longer exists.');
    if (info.mimeType === FOLDER_MIME) throw new StoreError(400, 'That link is a folder. Link the .kdbx file itself.');
    return info;
  }

  async function findOrCreateFolder(drive, folderRef) {
    if (folderRef) {
      const ref = lib('config-sync-backends').parseFolderRef(folderRef);
      if (ref.kind !== 'gdrive') throw new StoreError(400, 'Paste a Google Drive folder link or ID.');
      const f = await drive.getFile(ref.folderId, 'id,name,mimeType');
      if (f.mimeType !== FOLDER_MIME) throw new StoreError(400, 'That link is a file, not a folder.');
      return { id: f.id, name: f.name };
    }
    const existing = await drive.listChildren('root', { name: DEFAULT_FOLDER, mimeType: FOLDER_MIME });
    if (existing.length) return { id: existing[0].id, name: existing[0].name };
    const created = await drive.createFolder(DEFAULT_FOLDER);
    return { id: created.id, name: DEFAULT_FOLDER };
  }

  /**
   * Turn on (or change) the Google Drive mirror of a vault.
   *   { accountId, folder?, fileName?, file? }
   * With `file` (a Drive link or ID) the mirror uses that existing .kdbx, e.g. the one a phone
   * already opens; if it differs from the server copy a desktop merges the two. Otherwise the
   * vault is written to <folder>/<fileName> (default "RobOS Pass Sync/<vault name>.kdbx"),
   * reusing a file of that name if one is already there.
   */
  async function configure(id, { accountId, folder = '', fileName = '', file = '' } = {}) {
    const meta = store.get(id);
    const acc = resolveAccount(accountId);
    const drive = driveFor(acc.id);
    let target;
    try {
      if (file) {
        const info = await adoptExistingFile(drive, parseFileRef(file));
        let folderName = '';
        if (info.parents && info.parents[0]) {
          try { folderName = (await drive.getFile(info.parents[0], 'id,name')).name; } catch {}
        }
        target = { folderId: (info.parents || [])[0] || '', folderName, fileId: info.id, fileName: info.name };
      } else {
        const dir = await findOrCreateFolder(drive, folder);
        const name = safeFileName(fileName || meta.name);
        const same = await drive.listChildren(dir.id, { name });
        target = { folderId: dir.id, folderName: dir.name, fileId: same.length ? same[0].id : '', fileName: name };
      }
    } catch (e) {
      throw driveError(e);
    }
    const previous = meta.drive || {};
    const sameFile = previous.fileId && previous.fileId === target.fileId && previous.accountId === acc.id;
    store.setDrive(id, {
      enabled: true,
      accountId: acc.id,
      accountEmail: acc.email || acc.label || '',
      ...target,
      // A file we did not write ourselves is compared with the server copy on the first cycle.
      syncedRevision: sameFile ? previous.syncedRevision : 0,
      seenMd5: sameFile ? previous.seenMd5 : '',
      seenModifiedTime: sameFile ? previous.seenModifiedTime : '',
      configuredAt: new Date().toISOString(),
      lastAction: '',
      lastError: '',
    });
    const result = await syncNow(id);
    return { result, vault: VaultStore.view(store.get(id), { withRevisions: true }) };
  }

  function disable(id) {
    store.get(id);
    clearTimeout(timers.get(id));
    store.setDrive(id, null);
    return { vault: VaultStore.view(store.get(id), { withRevisions: true }) };
  }

  /** Create a server vault from a .kdbx already on Google Drive and keep mirroring it. */
  async function createVaultFromDrive({ accountId, file, name = '', device = '' } = {}) {
    const acc = resolveAccount(accountId);
    const drive = driveFor(acc.id);
    let info;
    let content;
    let folderName = '';
    try {
      info = await adoptExistingFile(drive, parseFileRef(file));
      content = await drive.download(info.id);
      if (info.parents && info.parents[0]) {
        try { folderName = (await drive.getFile(info.parents[0], 'id,name')).name; } catch {}
      }
    } catch (e) {
      throw driveError(e);
    }
    if (!isKdbx(content)) throw new StoreError(415, `${info.name} is not a KeePass 2.x / KeePassXC (.kdbx) database.`);
    const meta = store.create({
      name: name || String(info.name).replace(/\.kdbx$/i, ''),
      content,
      device: device || `Google Drive (${acc.email || acc.label})`,
    });
    const now = new Date().toISOString();
    store.setDrive(meta.id, {
      enabled: true,
      accountId: acc.id,
      accountEmail: acc.email || acc.label || '',
      folderId: (info.parents || [])[0] || '',
      folderName,
      fileId: info.id,
      fileName: info.name,
      syncedRevision: meta.revision,
      seenMd5: md5(content),
      seenModifiedTime: info.modifiedTime,
      configuredAt: now,
      lastSyncedAt: now,
      lastCheckedAt: now,
      lastAction: 'imported',
      lastError: '',
    });
    return VaultStore.view(store.get(meta.id), { withRevisions: true });
  }

  /** Check every mirrored vault on a timer. */
  function start(intervalMs) {
    stop();
    if (!intervalMs || intervalMs <= 0) return;
    interval = setInterval(async () => {
      for (const v of store.list()) {
        if (!v.googleDrive || !v.googleDrive.enabled) continue;
        try { await syncNow(v.id); } catch (e) { log(`[pass-sync] Google Drive check of ${v.name} failed: ${e.message}`); }
      }
    }, intervalMs);
    if (interval.unref) interval.unref();
  }

  function stop() {
    if (interval) clearInterval(interval);
    interval = null;
    for (const t of timers.values()) clearTimeout(t);
    timers.clear();
  }

  return { listAccounts, configure, disable, syncNow, schedule, createVaultFromDrive, start, stop, DRIVE_SOURCE };
}

module.exports = { createDriveMirror, parseFileRef, safeFileName, DRIVE_SOURCE, DEFAULT_FOLDER };
