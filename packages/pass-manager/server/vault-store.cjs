'use strict';

// RobOS Pass Sync — on-disk store for encrypted KeePassXC (.kdbx) vaults.
//
// The server never sees plaintext: it stores each uploaded .kdbx file byte-for-byte and
// keeps a bounded revision history so any device can roll back or re-import an older copy.
//
//   <dataDir>/vaults/<id>/meta.json            vault record + revision index
//   <dataDir>/vaults/<id>/rev-<n>.kdbx         encrypted database bytes for revision n
//   <dataDir>/vaults/<id>/incoming-<src>.kdbx  a copy edited elsewhere (e.g. a phone through
//                                              Google Drive) that a desktop must merge

const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');

const KDBX_MAGIC = Buffer.from([0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5]);
const ID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const MAX_NAME = 120;
const MAX_DESCRIPTION = 500;
const MAX_DEVICE = 80;
const SOURCE_RE = /^[a-z0-9-]{1,40}$/;

class StoreError extends Error {
  constructor(status, message, extra = {}) {
    super(message);
    this.status = status;
    Object.assign(this, extra);
  }
}

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

function isKdbx(buf) {
  return Buffer.isBuffer(buf) && buf.length >= KDBX_MAGIC.length && buf.subarray(0, KDBX_MAGIC.length).equals(KDBX_MAGIC);
}

function cleanText(value, max) {
  return String(value == null ? '' : value).replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, max);
}

function writeFileAtomic(file, data) {
  const tmp = `${file}.${process.pid}.${crypto.randomBytes(4).toString('hex')}.tmp`;
  fs.writeFileSync(tmp, data, { mode: 0o600 });
  fs.renameSync(tmp, file);
}

class VaultStore {
  constructor({ dataDir, maxRevisions = 25, maxBytes = 64 * 1024 * 1024 } = {}) {
    if (!dataDir) throw new Error('dataDir is required');
    this.dataDir = path.resolve(dataDir);
    this.vaultsDir = path.join(this.dataDir, 'vaults');
    this.maxRevisions = Math.max(1, Number(maxRevisions) || 25);
    this.maxBytes = maxBytes;
    fs.mkdirSync(this.vaultsDir, { recursive: true, mode: 0o700 });
  }

  _dir(id) {
    if (!ID_RE.test(String(id || ''))) throw new StoreError(404, 'Vault not found.');
    return path.join(this.vaultsDir, id);
  }

  _readMeta(id) {
    const file = path.join(this._dir(id), 'meta.json');
    try {
      return JSON.parse(fs.readFileSync(file, 'utf8'));
    } catch {
      throw new StoreError(404, 'Vault not found.');
    }
  }

  _writeMeta(meta) {
    writeFileAtomic(path.join(this._dir(meta.id), 'meta.json'), JSON.stringify(meta, null, 2) + '\n');
  }

  _validateContent(buf) {
    if (!Buffer.isBuffer(buf) || buf.length === 0) throw new StoreError(400, 'Upload the .kdbx file bytes as the request body.');
    if (buf.length > this.maxBytes) throw new StoreError(413, 'The .kdbx file is larger than this server allows.');
    if (!isKdbx(buf)) throw new StoreError(415, 'The upload is not a KeePass 2.x / KeePassXC (.kdbx) database.');
  }

  /** Public view of a vault record; `withRevisions` adds the history list. */
  static view(meta, { withRevisions = false } = {}) {
    const out = {
      id: meta.id,
      name: meta.name,
      description: meta.description || '',
      revision: meta.revision,
      sha256: meta.sha256,
      size: meta.size,
      createdAt: meta.createdAt,
      updatedAt: meta.updatedAt,
      updatedBy: meta.updatedBy || '',
    };
    out.incoming = (meta.incoming || []).map((i) => ({ ...i }));
    out.googleDrive = meta.drive ? VaultStore.driveView(meta.drive) : null;
    if (withRevisions) out.revisions = [...meta.revisions].reverse();
    return out;
  }

  /** Google Drive mirror settings and state that are safe to show to clients. */
  static driveView(d) {
    return {
      enabled: d.enabled !== false,
      accountId: d.accountId || '',
      accountEmail: d.accountEmail || '',
      folderId: d.folderId || '',
      folderName: d.folderName || '',
      fileId: d.fileId || '',
      fileName: d.fileName || '',
      webViewLink: d.fileId ? `https://drive.google.com/file/d/${d.fileId}/view` : '',
      syncedRevision: d.syncedRevision || 0,
      lastAction: d.lastAction || '',
      lastSyncedAt: d.lastSyncedAt || null,
      lastCheckedAt: d.lastCheckedAt || null,
      lastError: d.lastError || '',
    };
  }

  list() {
    const vaults = [];
    for (const id of fs.readdirSync(this.vaultsDir)) {
      if (!ID_RE.test(id)) continue;
      try { vaults.push(VaultStore.view(this._readMeta(id))); } catch {}
    }
    vaults.sort((a, b) => a.name.localeCompare(b.name) || a.createdAt.localeCompare(b.createdAt));
    return vaults;
  }

  get(id) {
    return this._readMeta(id);
  }

  create({ name, description = '', content, device = '' }) {
    this._validateContent(content);
    const cleanName = cleanText(name, MAX_NAME);
    if (!cleanName) throw new StoreError(400, 'A vault name is required.');
    const id = crypto.randomUUID();
    const dir = path.join(this.vaultsDir, id);
    fs.mkdirSync(dir, { mode: 0o700 });
    const now = new Date().toISOString();
    const digest = sha256(content);
    const who = cleanText(device, MAX_DEVICE);
    writeFileAtomic(path.join(dir, 'rev-1.kdbx'), content);
    const meta = {
      id,
      name: cleanName,
      description: cleanText(description, MAX_DESCRIPTION),
      revision: 1,
      sha256: digest,
      size: content.length,
      createdAt: now,
      updatedAt: now,
      updatedBy: who,
      revisions: [{ revision: 1, sha256: digest, size: content.length, createdAt: now, device: who }],
    };
    this._writeMeta(meta);
    return meta;
  }

  /** Returns { meta, content } for the latest or a retained older revision. */
  read(id, revision = null) {
    const meta = this._readMeta(id);
    const rev = revision == null ? meta.revision : Number(revision);
    if (!meta.revisions.some((r) => r.revision === rev)) {
      throw new StoreError(404, `Revision ${revision} is not retained for this vault.`);
    }
    const content = fs.readFileSync(path.join(this._dir(id), `rev-${rev}.kdbx`));
    return { meta, revision: rev, content };
  }

  /**
   * Store a new revision. `baseRevision` must equal the current revision (optimistic
   * concurrency); otherwise the caller gets 409 with the current record so it can download,
   * merge locally with keepassxc-cli and retry.
   */
  update(id, { content, baseRevision, device = '', resolves = [] }) {
    const meta = this._readMeta(id);
    if (baseRevision == null || baseRevision === '' || !Number.isInteger(Number(baseRevision))) {
      throw new StoreError(428, 'Send If-Match with the revision this upload is based on.', { vault: VaultStore.view(meta) });
    }
    if (Number(baseRevision) !== meta.revision) {
      throw new StoreError(409, `The vault changed on the server (now revision ${meta.revision}). Download, merge and retry.`, { vault: VaultStore.view(meta) });
    }
    this._validateContent(content);
    const resolved = this._dropIncomingFromMeta(meta, resolves);
    const digest = sha256(content);
    if (digest === meta.sha256) {
      if (resolved.length) this._writeMeta(meta);
      return { meta, unchanged: true, resolved };
    }

    const now = new Date().toISOString();
    const rev = meta.revision + 1;
    const who = cleanText(device, MAX_DEVICE);
    writeFileAtomic(path.join(this._dir(id), `rev-${rev}.kdbx`), content);
    meta.revision = rev;
    meta.sha256 = digest;
    meta.size = content.length;
    meta.updatedAt = now;
    meta.updatedBy = who;
    meta.revisions.push({ revision: rev, sha256: digest, size: content.length, createdAt: now, device: who });
    while (meta.revisions.length > this.maxRevisions) {
      const dropped = meta.revisions.shift();
      try { fs.unlinkSync(path.join(this._dir(id), `rev-${dropped.revision}.kdbx`)); } catch {}
    }
    this._writeMeta(meta);
    return { meta, unchanged: false, resolved };
  }

  // ── Incoming copies (edited outside RobOS, waiting for a desktop merge) ──

  /** Keep the latest copy from one outside source; a newer copy from it replaces the older. */
  setIncoming(id, { source, label = '', content }) {
    if (!SOURCE_RE.test(String(source || ''))) throw new StoreError(400, 'Bad incoming source.');
    this._validateContent(content);
    const meta = this._readMeta(id);
    const digest = sha256(content);
    writeFileAtomic(path.join(this._dir(id), `incoming-${source}.kdbx`), content);
    const entry = { id: source, source, label: cleanText(label, MAX_DEVICE), sha256: digest, size: content.length, receivedAt: new Date().toISOString() };
    meta.incoming = (meta.incoming || []).filter((i) => i.id !== source).concat(entry);
    this._writeMeta(meta);
    return entry;
  }

  readIncoming(id, incomingId) {
    const meta = this._readMeta(id);
    const entry = (meta.incoming || []).find((i) => i.id === incomingId);
    if (!entry) throw new StoreError(404, 'That incoming copy was already merged or discarded.');
    return { entry, content: fs.readFileSync(path.join(this._dir(id), `incoming-${entry.id}.kdbx`)) };
  }

  dropIncoming(id, ids) {
    const meta = this._readMeta(id);
    const dropped = this._dropIncomingFromMeta(meta, ids);
    if (dropped.length) this._writeMeta(meta);
    return dropped;
  }

  /**
   * Drop incoming copies by id. An id written as "<id>:<sha256>" only drops the copy with
   * that hash, so a newer copy that arrived while a desktop was merging the old one is kept.
   */
  _dropIncomingFromMeta(meta, ids) {
    const wanted = new Map();
    for (const raw of [].concat(ids || [])) {
      const [iid, sha = ''] = String(raw).split(':');
      wanted.set(iid, sha);
    }
    const dropped = [];
    meta.incoming = (meta.incoming || []).filter((i) => {
      if (!wanted.has(i.id)) return true;
      const sha = wanted.get(i.id);
      if (sha && sha !== i.sha256) return true;
      dropped.push(i.id);
      try { fs.unlinkSync(path.join(this._dir(meta.id), `incoming-${i.id}.kdbx`)); } catch {}
      return false;
    });
    return dropped;
  }

  // ── Google Drive mirror state (managed by drive-mirror.cjs) ──

  setDrive(id, drive) {
    const meta = this._readMeta(id);
    if (drive) meta.drive = drive;
    else delete meta.drive;
    this._writeMeta(meta);
    return meta;
  }

  patchDrive(id, patch) {
    const meta = this._readMeta(id);
    if (!meta.drive) return meta;
    meta.drive = { ...meta.drive, ...patch };
    this._writeMeta(meta);
    return meta;
  }

  patch(id, { name, description } = {}) {
    const meta = this._readMeta(id);
    if (name !== undefined) {
      const cleanName = cleanText(name, MAX_NAME);
      if (!cleanName) throw new StoreError(400, 'A vault name is required.');
      meta.name = cleanName;
    }
    if (description !== undefined) meta.description = cleanText(description, MAX_DESCRIPTION);
    meta.updatedAt = new Date().toISOString();
    this._writeMeta(meta);
    return meta;
  }

  remove(id) {
    const dir = this._dir(id);
    this._readMeta(id);
    fs.rmSync(dir, { recursive: true, force: true });
    return true;
  }
}

module.exports = { VaultStore, StoreError, isKdbx, sha256 };
