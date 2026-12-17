'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { execFileSync, spawn } = require('child_process');
const platform = require('./kdbx-platform');

let hkCore = null;
try {
  hkCore = require('../hardware-keys/lib/hardware-keys-core');
} catch {
  try {
    hkCore = require('/usr/local/share/robos/hardware-keys/lib/hardware-keys-core');
  } catch {}
}

function getDefaultVaultDir() {
  const base = process.env.ROBOS_CONFIG_DIR || path.join(process.env.HOME || os.homedir(), '.config', 'robos');
  return path.join(base, 'vault');
}

function getDefaultKdbxPath() {
  if (process.env.ROBOS_KDBX_PATH) return process.env.ROBOS_KDBX_PATH;
  const settingsFile = path.join(getDefaultVaultDir(), 'vault-settings.json');
  try {
    if (fs.existsSync(settingsFile)) {
      const st = JSON.parse(fs.readFileSync(settingsFile, 'utf8'));
      if (st.activeKdbxPath && (!st.activeKdbxPath.startsWith(os.tmpdir() + path.sep) || fs.existsSync(st.activeKdbxPath))) {
        return st.activeKdbxPath;
      }
    }
  } catch {}
  return path.join(getDefaultVaultDir(), 'robos-passwords.kdbx');
}

function setActiveKdbxPath(kdbxPath) {
  const resolved = path.resolve(kdbxPath);
  if (resolved.startsWith(os.tmpdir() + path.sep) && !process.env.ROBOS_CONFIG_DIR) {
    return { activeKdbxPath: resolved, recentDatabases: [resolved] };
  }
  const dir = getDefaultVaultDir();
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  const settingsFile = path.join(dir, 'vault-settings.json');
  let st = { recentDatabases: [] };
  try {
    if (fs.existsSync(settingsFile)) st = JSON.parse(fs.readFileSync(settingsFile, 'utf8'));
  } catch {}
  st.activeKdbxPath = resolved;
  st.recentDatabases = [resolved, ...(st.recentDatabases || []).filter(p => p !== resolved && !p.startsWith(os.tmpdir() + path.sep))].slice(0, 10);
  fs.writeFileSync(settingsFile, JSON.stringify(st, null, 2) + '\n', { mode: 0o600 });
  return st;
}

function getFido2MetaPath(dbPath) {
  return `${dbPath}.fido2.json`;
}

// ── Unlock sessions & auto-lock ─────────────────────────────────────────────
// An unlocked database's key is kept in RAM (/dev/shm, mode 0600) so the RobOS apps that use
// the vault share one unlock. A session ends when you click Lock, when the computer restarts,
// and on its own: after `idleMinutes` without use, or `maxHours` after unlocking, whichever
// comes first (the "autoLock" settings in vault-settings.json; 0 turns a limit off). Apps
// that stay open (Pass Manager) also end every session when the screen locks or the computer
// goes to sleep (`onScreenLock`, `onSuspend`). An ended session keeps only why and when it
// ended, never the key, so the unlock screen can say why it is asking again.

const AUTO_LOCK_DEFAULTS = Object.freeze({
  idleMinutes: 30,
  maxHours: 12,
  onScreenLock: true,
  onSuspend: true,
});

// Using the vault refreshes "last used" at most this often, to keep writes to /dev/shm rare.
const TOUCH_INTERVAL_MS = 15000;

function sessionUserTag() {
  if (typeof process.getuid === 'function') return process.getuid();
  try { return os.userInfo().username.replace(/[^A-Za-z0-9._-]/g, '_') || 'default'; } catch { return 'default'; }
}

// macOS and Windows have no RAM-backed /dev/shm: the session file then lives in the per-user
// temp folder, which survives a restart, so each session also records when the computer started
// and is dropped once that changes.
function sessionsSurviveRestart() {
  return !fs.existsSync('/dev/shm');
}

function getVolatileSessionPath() {
  const shmDir = sessionsSurviveRestart() ? os.tmpdir() : '/dev/shm';
  return path.join(shmDir, `robos-kdbx-session-${sessionUserTag()}.json`);
}

function fromThisBoot(item) {
  if (!item || !item.secret || !sessionsSurviveRestart()) return true;
  return Math.abs(Number(item.bootedAt) - platform.bootTimeMs()) <= 120000;
}

function readVolatileSessions() {
  const p = getVolatileSessionPath();
  try {
    if (fs.existsSync(p)) {
      const all = JSON.parse(fs.readFileSync(p, 'utf8'));
      if (all && typeof all === 'object' && !Array.isArray(all)) {
        for (const [key, item] of Object.entries(all)) {
          if (!fromThisBoot(item)) delete all[key];
        }
        return all;
      }
    }
  } catch {}
  return {};
}

function writeVolatileSessions(all) {
  const p = getVolatileSessionPath();
  if (!Object.keys(all).length) {
    try { fs.unlinkSync(p); } catch {}
    return;
  }
  // Write and rename, so another app never reads half a file.
  const tmp = `${p}.${process.pid}.${crypto.randomBytes(4).toString('hex')}.tmp`;
  try {
    fs.writeFileSync(tmp, JSON.stringify(all), { mode: 0o600 });
    fs.renameSync(tmp, p);
  } catch (e) {
    try { fs.unlinkSync(tmp); } catch {}
    throw e;
  }
}

function writeVolatileSession(dbPath, secret, unlockedVia = 'password') {
  const all = readVolatileSessions();
  const now = new Date().toISOString();
  all[path.resolve(dbPath)] = {
    secret,
    unlockedVia,
    unlockedAt: now,
    lastUsedAt: now,
    ...(sessionsSurviveRestart() ? { bootedAt: platform.bootTimeMs() } : {}),
  };
  writeVolatileSessions(all);
}

function vaultSettingsPath() {
  return path.join(getDefaultVaultDir(), 'vault-settings.json');
}

function readVaultSettings() {
  try {
    const st = JSON.parse(fs.readFileSync(vaultSettingsPath(), 'utf8'));
    return st && typeof st === 'object' ? st : {};
  } catch {
    return {};
  }
}

function normalizeAutoLock(raw = {}) {
  const num = (v, max, fallback) => {
    const n = Number(v);
    return v === undefined || v === null || v === '' || !Number.isFinite(n) ? fallback : Math.min(max, Math.max(0, n));
  };
  const bool = (v, fallback) => (v === undefined || v === null ? fallback : Boolean(v));
  return {
    idleMinutes: num(raw.idleMinutes, 24 * 60, AUTO_LOCK_DEFAULTS.idleMinutes),
    maxHours: num(raw.maxHours, 7 * 24, AUTO_LOCK_DEFAULTS.maxHours),
    onScreenLock: bool(raw.onScreenLock, AUTO_LOCK_DEFAULTS.onScreenLock),
    onSuspend: bool(raw.onSuspend, AUTO_LOCK_DEFAULTS.onSuspend),
  };
}

/** Auto-lock settings, shared by every database and every RobOS app on this account. */
function getAutoLockSettings() {
  return normalizeAutoLock(readVaultSettings().autoLock || {});
}

function setAutoLockSettings(patch = {}) {
  const dir = getDefaultVaultDir();
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  const st = readVaultSettings();
  const merged = { ...getAutoLockSettings() };
  for (const key of Object.keys(AUTO_LOCK_DEFAULTS)) {
    if (patch[key] !== undefined) merged[key] = patch[key];
  }
  st.autoLock = normalizeAutoLock(merged);
  fs.writeFileSync(vaultSettingsPath(), JSON.stringify(st, null, 2) + '\n', { mode: 0o600 });
  return { ok: true, autoLock: st.autoLock };
}

/** When a session will lock on its own (ms since epoch), or null if no limit applies. */
function sessionDeadline(item, settings = getAutoLockSettings()) {
  if (!item || !item.secret) return null;
  const unlockedAt = Date.parse(item.unlockedAt);
  const lastUsedAt = Date.parse(item.lastUsedAt);
  const deadlines = [];
  if (settings.maxHours > 0) deadlines.push((Number.isFinite(unlockedAt) ? unlockedAt : 0) + settings.maxHours * 3600000);
  if (settings.idleMinutes > 0) {
    // Sessions written before auto-lock existed have no lastUsedAt: count from the unlock.
    const base = Number.isFinite(lastUsedAt) ? lastUsedAt : (Number.isFinite(unlockedAt) ? unlockedAt : 0);
    deadlines.push(base + settings.idleMinutes * 60000);
  }
  return deadlines.length ? Math.min(...deadlines) : null;
}

/** Why a session has run out ('idle' or 'max-age'), or null while it is still valid. */
function sessionExpiry(item, settings = getAutoLockSettings(), now = Date.now()) {
  if (!item || !item.secret) return null;
  const unlockedAt = Date.parse(item.unlockedAt);
  if (!Number.isFinite(unlockedAt)) return 'max-age';
  if (settings.maxHours > 0 && now >= unlockedAt + settings.maxHours * 3600000) return 'max-age';
  const deadline = sessionDeadline(item, settings);
  if (deadline !== null && now >= deadline) return 'idle';
  return null;
}

/** Replace a session with a note of why it ended; the key itself is dropped. */
function endedSession(reason, at = new Date()) {
  return { lockedReason: reason, lockedAt: at.toISOString() };
}

/**
 * The unlocked key of a database, or null when it is locked. An expired session is ended
 * here. Reading the key counts as use (it postpones the idle lock) unless touch is false:
 * status checks pass false, so an app that only shows "locked/unlocked" never keeps a vault open.
 */
function getUnlockedSecret(dbPath, { touch = true } = {}) {
  const resolved = path.resolve(dbPath);
  const all = readVolatileSessions();
  const item = all[resolved];
  if (!item || !item.secret) return null;

  const reason = sessionExpiry(item);
  if (reason) {
    all[resolved] = endedSession(reason);
    try { writeVolatileSessions(all); } catch {}
    return null;
  }

  if (touch) {
    const now = Date.now();
    const last = Date.parse(item.lastUsedAt);
    if (!(now - last < TOUCH_INTERVAL_MS)) {
      // Re-read right before writing, so a Lock from another app in the meantime is not undone.
      const fresh = readVolatileSessions();
      const cur = fresh[resolved];
      if (cur && cur.secret === item.secret && cur.unlockedAt === item.unlockedAt) {
        cur.lastUsedAt = new Date(now).toISOString();
        try { writeVolatileSessions(fresh); } catch {}
      } else {
        return cur && cur.secret && !sessionExpiry(cur) ? cur.secret : null;
      }
    }
  }
  return item.secret;
}

function isUnlocked(dbPath) {
  return Boolean(getUnlockedSecret(dbPath, { touch: false }));
}

/** Record that the vault is in use right now (postpones the idle lock). */
function touchSession(dbPath) {
  return Boolean(getUnlockedSecret(dbPath, { touch: true }));
}

/** End every session that has run out. Returns [{ dbPath, reason }] for those it ended. */
function expireSessions({ now = Date.now() } = {}) {
  const all = readVolatileSessions();
  const settings = getAutoLockSettings();
  const ended = [];
  for (const [dbPath, item] of Object.entries(all)) {
    const reason = sessionExpiry(item, settings, now);
    if (reason) {
      all[dbPath] = endedSession(reason, new Date(now));
      ended.push({ dbPath, reason });
    }
  }
  if (ended.length) writeVolatileSessions(all);
  return ended;
}

/**
 * End the session of one database, or of all of them when dbPath is not given. With a
 * reason ('screen-lock', 'suspend', 'key-removed'…), a note of it is kept for the unlock screen.
 */
function clearVolatileSession(dbPath, reason = '') {
  const all = readVolatileSessions();
  const targets = dbPath ? [path.resolve(dbPath)] : Object.keys(all);
  for (const key of targets) {
    if (reason && all[key] && all[key].secret) all[key] = endedSession(reason);
    else if (!reason) delete all[key];
  }
  if (!dbPath && !reason) {
    try { fs.unlinkSync(getVolatileSessionPath()); } catch {}
    return;
  }
  writeVolatileSessions(all);
}

function loadFido2Binding(dbPath) {
  const metaPath = getFido2MetaPath(dbPath);
  try {
    if (fs.existsSync(metaPath)) {
      return JSON.parse(fs.readFileSync(metaPath, 'utf8'));
    }
  } catch {}
  return null;
}

function saveFido2Binding(dbPath, binding) {
  const metaPath = getFido2MetaPath(dbPath);
  fs.mkdirSync(path.dirname(metaPath), { recursive: true, mode: 0o700 });
  fs.writeFileSync(metaPath, JSON.stringify(binding, null, 2) + '\n', { mode: 0o600 });
  return binding;
}

/**
 * Run keepassxc-cli with the database password piped on stdin.
 */
function runKeepassCli(args, stdinText = '', timeoutMs = 15000) {
  try {
    return execFileSync(platform.keepassxcCli(), args, {
      input: stdinText,
      encoding: 'utf8',
      timeout: timeoutMs,
      stdio: ['pipe', 'pipe', 'pipe'],
      windowsHide: true,
    });
  } catch (e) {
    throw cliMissingError(e) || e;
  }
}

/** An error saying how to install KeePassXC when keepassxc-cli isn't there, else null. */
function cliMissingError(e) {
  const hint = platform.describeCliError(e);
  if (!hint) return null;
  const err = new Error(hint);
  err.code = 'KEEPASSXC_MISSING';
  err.stderr = hint;
  return err;
}

// On Windows, programs that aren't run as administrator can't reach a security key over raw
// HID; they have to go through Windows' own WebAuthn service, which shows its own "touch your
// key" and PIN prompts. This runs before the enroll and unlock scripts below and takes over when
// raw HID finds no key on Windows. It asks for the same thing as the Linux and macOS path: the
// key's raw hmac-secret for our salt (not the hashed WebAuthn PRF value), so a key enrolled on
// one system unlocks on the others.
const WINDOWS_WEBAUTHN_PY = String.raw`
import sys as _sys

def _robos_windows_webauthn(mode):
    import os, json
    from collections.abc import Mapping

    def out(obj):
        print(json.dumps(obj), flush=True)

    try:
        from fido2.client.windows import WindowsClient
    except ImportError:
        try:
            from fido2.client import WindowsClient
        except ImportError:
            WindowsClient = None
    if WindowsClient is None or not WindowsClient.is_available():
        out({"ok": False, "error": "No security key was found, and Windows' WebAuthn service is not available. Run Pass Manager as administrator, or unlock with your password."})
        return

    rp_id = _sys.argv[1]
    origin = "https://" + rp_id
    try:
        from fido2.client import DefaultClientDataCollector
        client = WindowsClient(DefaultClientDataCollector(origin, verify=lambda r, o: True), allow_hmac_secret=True)
    except ImportError:
        client = WindowsClient(origin, verify=lambda r, o: True, allow_hmac_secret=True)

    def as_bytes(v):
        if v is None or isinstance(v, (bytes, bytearray)):
            return bytes(v) if v is not None else None
        from fido2.utils import websafe_decode
        return websafe_decode(v)

    def hmac_output(selection):
        resp = selection.get_response(0)
        ext = getattr(resp, "client_extension_results", None) or getattr(resp, "extension_results", None) or {}
        hs = ext.get("hmacGetSecret") if isinstance(ext, Mapping) else None
        if hs is None:
            return None
        val = getattr(hs, "output1", None)
        if val is None and isinstance(hs, Mapping):
            val = hs.get("output1")
        return as_bytes(val)

    def assertion(cred_id, salt):
        return client.get_assertion({
            "challenge": os.urandom(32),
            "rpId": rp_id,
            "timeout": 60000,
            "allowCredentials": [{"type": "public-key", "id": cred_id}],
            "userVerification": "preferred",
            "extensions": {"hmacGetSecret": {"salt1": salt}},
        })

    try:
        if mode == "enroll":
            out({"event": "waiting-touch", "message": "Step 1/2: Windows will ask you to touch your security key (and enter its PIN if it has one) to add it..."})
            reg = client.make_credential({
                "rp": {"id": rp_id, "name": "RobOS KeePassXC Keystore"},
                "user": {"id": os.urandom(16), "name": "robos-vault", "displayName": "RobOS Keystore"},
                "challenge": os.urandom(32),
                "timeout": 60000,
                "pubKeyCredParams": [{"type": "public-key", "alg": -8}, {"type": "public-key", "alg": -7}],
                "authenticatorSelection": {"authenticatorAttachment": "cross-platform", "residentKey": "discouraged", "userVerification": "discouraged"},
                "extensions": {"hmacCreateSecret": True},
            })
            att = getattr(getattr(reg, "response", reg), "attestation_object")
            cred_id = att.auth_data.credential_data.credential_id
            salt = os.urandom(32)
            out({"event": "waiting-touch", "message": "Step 2/2: Touch your security key again to seal the vault key..."})
            secret = hmac_output(assertion(cred_id, salt))
            if not secret:
                out({"ok": False, "error": "This security key did not return an hmac-secret through Windows. It needs FIDO2 hmac-secret support."})
                return
            out({
                "ok": True, "simulated": False, "rpId": rp_id,
                "credentialIdHex": cred_id.hex(), "saltHex": salt.hex(),
                "hmacSecretHex": secret[:32].hex(),
                "deviceName": "FIDO2 security key (Windows)", "aaguid": "",
            })
        else:
            import time
            cred_id = bytes.fromhex(_sys.argv[2])
            salt = bytes.fromhex(_sys.argv[3])
            out({"event": "waiting-touch", "message": "Windows will ask you to touch your security key to unlock the keystore..."})
            t0 = time.time()
            secret = hmac_output(assertion(cred_id, salt))
            if not secret:
                out({"ok": False, "error": "The security key did not return its unlock secret through Windows."})
                return
            out({"ok": True, "simulated": False, "hmacSecretHex": secret[:32].hex(), "latencyMs": int((time.time() - t0) * 1000)})
    except Exception as e:
        out({"ok": False, "error": "The security key request was cancelled or failed: " + str(e)})

if _sys.platform == "win32":
    try:
        from fido2.hid import CtapHidDevice as _RobosHid
        _robos_has_hid = bool(list(_RobosHid.list_devices()))
    except ImportError:
        raise
    except Exception:
        _robos_has_hid = False
    if not _robos_has_hid:
        import os as _os
        _robos_windows_webauthn(_os.environ.get("ROBOS_FIDO_MODE", "unlock"))
        _sys.exit(0)
`;

/** Run a security-key Python script; its stdout carries JSON lines. */
function spawnPython(script, args, mode) {
  const py = platform.python();
  const proc = spawn(py.cmd, [...py.args, '-c', script, ...args], {
    stdio: ['ignore', 'pipe', 'pipe'],
    windowsHide: true,
    env: { ...process.env, ROBOS_FIDO_MODE: mode, PYTHONIOENCODING: 'utf-8' },
  });
  proc.spawnError = null;
  proc.on('error', (e) => { proc.spawnError = e; });
  return proc;
}

/** A security-key script failure, with install steps when Python or python-fido2 is missing. */
function keyScriptError(proc, errBuf) {
  return platform.describePythonError(errBuf, proc.spawnError) || errBuf.trim();
}

/**
 * Enroll a FIDO2 credential with the `hmac-secret` CTAP2 extension and immediately evaluate
 * the 32-byte deterministic hardware secret for a 32-byte random salt.
 */
function enrollAndEvaluateFido2HmacSecret({ rpId = 'robos.keystore', pin = '', simulate = false, onStatus } = {}) {
  if (simulate) {
    const credIdHex = crypto.randomBytes(32).toString('hex');
    const saltHex = crypto.randomBytes(32).toString('hex');
    const hmacSecretHex = crypto
      .createHmac('sha256', Buffer.from('robos-simulated-yubikey-root-key'))
      .update(Buffer.from(saltHex, 'hex'))
      .digest('hex');
    if (onStatus) onStatus({ state: 'waiting-touch', message: 'Simulated YubiKey touch for keystore enrollment...' });
    return Promise.resolve({
      ok: true,
      simulated: true,
      rpId,
      credentialIdHex: credIdHex,
      saltHex,
      hmacSecretHex,
      deviceName: 'Simulated FIDO2 Security Key',
      aaguid: 'e77e3c64-05e3-428b-8824-0cbeb04b829d',
    });
  }

  return new Promise((resolve) => {
    const pyScript = `
import sys, os, json, hashlib
from fido2.hid import CtapHidDevice
from fido2.ctap2 import Ctap2, ClientPin

rp_id = sys.argv[1]
pin = sys.argv[2]

devs = list(CtapHidDevice.list_devices())
if not devs:
    print(json.dumps({"ok": False, "error": "No physical security key detected on USB/HID."}), flush=True)
    sys.exit(0)

dev = devs[0]
ctap = Ctap2(dev)
info = ctap.get_info()
exts = list(info.extensions or [])
if "hmac-secret" not in exts:
    print(json.dumps({"ok": False, "error": "Connected key does not support the FIDO2 hmac-secret extension."}), flush=True)
    sys.exit(0)

opts = dict(info.options or {})
pin_set = opts.get("clientPin", False)
cp = ClientPin(ctap)
pin_uv_param = None
pin_uv_proto = None

challenge = os.urandom(32)
cdh = hashlib.sha256(challenge).digest()

if pin_set:
    if not pin:
        print(json.dumps({"ok": False, "needsPin": True, "error": "This YubiKey has a FIDO2 PIN set. Enter your FIDO2 PIN to enroll it."}), flush=True)
        sys.exit(0)
    token = cp.get_pin_token(pin)
    pin_uv_param = cp.protocol.authenticate(token, cdh)
    pin_uv_proto = cp.protocol.VERSION

print(json.dumps({"event": "waiting-touch", "message": "Step 1/2: Touch your flashing YubiKey to create the Keystore FIDO2 credential..."}), flush=True)

att = ctap.make_credential(
    client_data_hash=cdh,
    rp={"id": rp_id, "name": "RobOS KeePassXC Keystore"},
    user={"id": os.urandom(16), "name": "robos-vault", "displayName": "RobOS Keystore"},
    key_params=[{"type": "public-key", "alg": -8}, {"type": "public-key", "alg": -7}],
    extensions={"hmac-secret": True},
    options={"rk": False},
    pin_uv_param=pin_uv_param,
    pin_uv_protocol=pin_uv_proto,
)

cred_id = att.auth_data.credential_data.credential_id
salt = os.urandom(32)

ka, shared_secret = cp._get_shared_secret()
salt_enc = cp.protocol.encrypt(shared_secret, salt)
salt_auth = cp.protocol.authenticate(shared_secret, salt_enc)

cdh2 = hashlib.sha256(os.urandom(32)).digest()
pin_uv_param2 = None
if pin_set and pin:
    token2 = cp.get_pin_token(pin)
    pin_uv_param2 = cp.protocol.authenticate(token2, cdh2)

print(json.dumps({"event": "waiting-touch", "message": "Step 2/2: Touch your flashing YubiKey again to seal the 256-bit hmac-secret vault key..."}), flush=True)

assertion = ctap.get_assertion(
    rp_id=rp_id,
    client_data_hash=cdh2,
    allow_list=[{"type": "public-key", "id": cred_id}],
    extensions={
        "hmac-secret": {
            1: ka,
            2: salt_enc,
            3: salt_auth,
            4: cp.protocol.VERSION,
        }
    },
    pin_uv_param=pin_uv_param2,
    pin_uv_protocol=pin_uv_proto,
)

enc_output = assertion.auth_data.extensions.get("hmac-secret")
hmac_secret = cp.protocol.decrypt(shared_secret, enc_output)

print(json.dumps({
    "ok": True,
    "simulated": False,
    "rpId": rp_id,
    "credentialIdHex": cred_id.hex(),
    "saltHex": salt.hex(),
    "hmacSecretHex": hmac_secret[:32].hex(),
    "deviceName": getattr(dev.descriptor, "product_name", "YubiKey FIDO2"),
    "aaguid": info.aaguid.hex() if info.aaguid else "",
}), flush=True)
`;

    const proc = spawnPython(WINDOWS_WEBAUTHN_PY + pyScript, [rpId, pin || ''], 'enroll');

    let result = null;
    let errBuf = '';

    proc.stdout.on('data', (chunk) => {
      for (const line of chunk.toString().split('\n').map(l => l.trim()).filter(Boolean)) {
        try {
          const msg = JSON.parse(line);
          if (msg.event === 'waiting-touch') {
            if (onStatus) onStatus({ state: 'waiting-touch', message: msg.message });
          } else if (typeof msg.ok === 'boolean') {
            result = msg;
          }
        } catch {}
      }
    });
    proc.stderr.on('data', (d) => { errBuf += d.toString(); });
    proc.on('close', () => {
      if (result) resolve(result);
      else resolve({ ok: false, error: keyScriptError(proc, errBuf) || 'Physical key enrollment timed out or failed.' });
    });
  });
}

/**
 * Evaluate the deterministic 32-byte `hmac-secret` on the connected YubiKey to unlock a keystore.
 */
function evaluateFido2HmacSecret({ rpId = 'robos.keystore', credentialIdHex, saltHex, pin = '', simulate = false, onStatus } = {}) {
  if (simulate) {
    const hmacSecretHex = crypto
      .createHmac('sha256', Buffer.from('robos-simulated-yubikey-root-key'))
      .update(Buffer.from(saltHex, 'hex'))
      .digest('hex');
    if (onStatus) onStatus({ state: 'waiting-touch', message: 'Simulated YubiKey touch to unlock keystore...' });
    return Promise.resolve({
      ok: true,
      simulated: true,
      hmacSecretHex,
      latencyMs: 310,
    });
  }

  return new Promise((resolve) => {
    const pyScript = `
import sys, os, time, json, hashlib
from fido2.hid import CtapHidDevice
from fido2.ctap2 import Ctap2, ClientPin

rp_id = sys.argv[1]
cred_id = bytes.fromhex(sys.argv[2])
salt = bytes.fromhex(sys.argv[3])
pin = sys.argv[4]

devs = list(CtapHidDevice.list_devices())
if not devs:
    print(json.dumps({"ok": False, "error": "No physical YubiKey / FIDO2 key detected on USB. Plug in your key and try again."}), flush=True)
    sys.exit(0)

dev = devs[0]
ctap = Ctap2(dev)
info = ctap.get_info()
opts = dict(info.options or {})
pin_set = opts.get("clientPin", False)
cp = ClientPin(ctap)

ka, shared_secret = cp._get_shared_secret()
salt_enc = cp.protocol.encrypt(shared_secret, salt)
salt_auth = cp.protocol.authenticate(shared_secret, salt_enc)

cdh = hashlib.sha256(os.urandom(32)).digest()
pin_uv_param = None
pin_uv_proto = None
if pin_set and pin:
    token = cp.get_pin_token(pin)
    pin_uv_param = cp.protocol.authenticate(token, cdh)
    pin_uv_proto = cp.protocol.VERSION

print(json.dumps({"event": "waiting-touch", "message": "Touch the flashing gold contact on your YubiKey to unlock the keystore..."}), flush=True)
t0 = time.time()

assertion = ctap.get_assertion(
    rp_id=rp_id,
    client_data_hash=cdh,
    allow_list=[{"type": "public-key", "id": cred_id}],
    extensions={
        "hmac-secret": {
            1: ka,
            2: salt_enc,
            3: salt_auth,
            4: cp.protocol.VERSION,
        }
    },
    pin_uv_param=pin_uv_param,
    pin_uv_protocol=pin_uv_proto,
)

latency_ms = int((time.time() - t0) * 1000)
enc_output = assertion.auth_data.extensions.get("hmac-secret")
hmac_secret = cp.protocol.decrypt(shared_secret, enc_output)

print(json.dumps({
    "ok": True,
    "simulated": False,
    "hmacSecretHex": hmac_secret[:32].hex(),
    "latencyMs": latency_ms,
}), flush=True)
`;

    const proc = spawnPython(WINDOWS_WEBAUTHN_PY + pyScript, [rpId, credentialIdHex, saltHex, pin || ''], 'unlock');

    let result = null;
    let errBuf = '';

    proc.stdout.on('data', (chunk) => {
      for (const line of chunk.toString().split('\n').map(l => l.trim()).filter(Boolean)) {
        try {
          const msg = JSON.parse(line);
          if (msg.event === 'waiting-touch') {
            if (onStatus) onStatus({ state: 'waiting-touch', message: msg.message });
          } else if (typeof msg.ok === 'boolean') {
            result = msg;
          }
        } catch {}
      }
    });
    proc.stderr.on('data', (d) => { errBuf += d.toString(); });
    proc.on('close', () => {
      if (result) resolve(result);
      else resolve({ ok: false, error: keyScriptError(proc, errBuf) || 'Physical touch unlock timed out or failed.' });
    });
  });
}

function deriveWrappingKey(hmacSecretHex, masterPassword = '', requireBoth2FA = false) {
  const hwBuf = Buffer.from(hmacSecretHex, 'hex');
  if (!requireBoth2FA) return hwBuf;
  return crypto.pbkdf2Sync(masterPassword || '', hwBuf, 100000, 32, 'sha256');
}

function wrapVaultSecret(vaultSecret, wrappingKeyBuf) {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', wrappingKeyBuf, iv);
  const enc = Buffer.concat([cipher.update(vaultSecret, 'utf8'), cipher.final()]);
  const tag = cipher.getAuthTag();
  return {
    ivHex: iv.toString('hex'),
    authTagHex: tag.toString('hex'),
    ciphertextHex: enc.toString('hex'),
  };
}

function unwrapVaultSecret({ ivHex, authTagHex, ciphertextHex }, wrappingKeyBuf) {
  const decipher = crypto.createDecipheriv(
    'aes-256-gcm',
    wrappingKeyBuf,
    Buffer.from(ivHex, 'hex')
  );
  decipher.setAuthTag(Buffer.from(authTagHex, 'hex'));
  const dec = Buffer.concat([
    decipher.update(Buffer.from(ciphertextHex, 'hex')),
    decipher.final(),
  ]);
  return dec.toString('utf8');
}

function getVaultStatus({ dbPath = getDefaultKdbxPath() } = {}) {
  const resolved = path.resolve(dbPath);
  const exists = fs.existsSync(resolved);
  const unlockedSecret = getUnlockedSecret(resolved, { touch: false });
  const allSessions = readVolatileSessions();
  const sessionInfo = allSessions[resolved] || null;
  const autoLock = getAutoLockSettings();
  const deadline = unlockedSecret ? sessionDeadline(sessionInfo, autoLock) : null;
  const fido2Binding = loadFido2Binding(resolved);

  let hardwareKeys = [];
  if (hkCore) {
    try {
      const hid = hkCore.scanHidrawDevices();
      hardwareKeys = hid;
    } catch {}
  }

  let sizeBytes = 0;
  let modifiedAt = null;
  if (exists) {
    try {
      const st = fs.statSync(resolved);
      sizeBytes = st.size;
      modifiedAt = st.mtime.toISOString();
    } catch {}
  }

  const settingsFile = path.join(getDefaultVaultDir(), 'vault-settings.json');
  let recentDatabases = [resolved];
  try {
    if (fs.existsSync(settingsFile)) {
      const st = JSON.parse(fs.readFileSync(settingsFile, 'utf8'));
      if (Array.isArray(st.recentDatabases) && st.recentDatabases.length) {
        recentDatabases = st.recentDatabases;
      }
    }
  } catch {}

  const legacyPassDir = path.join(process.env.HOME || os.homedir(), '.password-store');
  const hasLegacyPassStore = fs.existsSync(path.join(legacyPassDir, '.gpg-id'));

  const fido2Enrolled = Boolean(fido2Binding && fido2Binding.credentialIdHex);
  const fido2Summary = fido2Binding ? {
    rpId: fido2Binding.rpId,
    deviceName: fido2Binding.deviceName,
    aaguid: fido2Binding.aaguid,
    requireBoth2FA: Boolean(fido2Binding.requireBoth2FA),
    hardwareOnly: Boolean(fido2Binding.hardwareOnly),
    mode: fido2Binding.hardwareOnly ? 'hardware-only' : (fido2Binding.requireBoth2FA ? '2fa' : 'hardware-unlock'),
    enrolledAt: fido2Binding.enrolledAt,
  } : null;

  return {
    ok: true,
    initialized: exists,
    exists,
    locked: !unlockedSecret,
    unlocked: Boolean(unlockedSecret),
    unlockedAt: unlockedSecret && sessionInfo ? sessionInfo.unlockedAt : null,
    unlockedVia: unlockedSecret && sessionInfo ? sessionInfo.unlockedVia : null,
    lastUsedAt: unlockedSecret && sessionInfo ? (sessionInfo.lastUsedAt || sessionInfo.unlockedAt) : null,
    locksAt: deadline ? new Date(deadline).toISOString() : null,
    // 'max-age' when the next lock is the hard limit (use does not postpone it), else 'idle'.
    locksBecause: deadline
      ? (autoLock.maxHours > 0 && deadline === Date.parse(sessionInfo.unlockedAt) + autoLock.maxHours * 3600000 ? 'max-age' : 'idle')
      : null,
    autoLock,
    // Why the last session of this database ended on its own (idle, max-age, screen-lock…).
    lockedReason: !unlockedSecret && sessionInfo ? (sessionInfo.lockedReason || null) : null,
    lockedAt: !unlockedSecret && sessionInfo ? (sessionInfo.lockedAt || null) : null,
    dbPath: resolved,
    dbFileName: path.basename(resolved),
    sizeBytes,
    modifiedAt,
    recentDatabases,
    fido2Enrolled,
    hasFido2Binding: fido2Enrolled,
    fido2Binding: fido2Summary,
    fido2Enrollment: fido2Summary,
    hardwareKeyConnected: hardwareKeys.length > 0,
    hardwareKeyName: hardwareKeys[0] ? hardwareKeys[0].name : null,
    hasLegacyPassStore,
  };
}

async function initDatabase({
  dbPath = getDefaultKdbxPath(),
  masterPassword = '',
  password = '',
  enrollHardwareKey = false,
  useHardwareKey = false,
  hardwareOnly = false,
  requireBoth2FA = false,
  pin = '',
  simulateHardware = false,
  simulate = false,
  onStatus,
} = {}) {
  const resolved = path.resolve(dbPath);
  fs.mkdirSync(path.dirname(resolved), { recursive: true, mode: 0o700 });
  const effectivePassword = masterPassword || password;
  const shouldEnroll = enrollHardwareKey || useHardwareKey || hardwareOnly;
  const shouldSimulate = simulateHardware || simulate;

  let fidoRes = null;
  if (shouldEnroll) {
    fidoRes = await enrollAndEvaluateFido2HmacSecret({
      rpId: 'robos.keystore',
      pin,
      simulate: shouldSimulate,
      onStatus,
    });
    if (!fidoRes.ok) return fidoRes;
  }

  // Determine the actual secret that encrypts the .kdbx archive
  const vaultSecret = hardwareOnly
    ? fidoRes.hmacSecretHex
    : (effectivePassword || (fidoRes ? fidoRes.hmacSecretHex : ''));

  if (!vaultSecret) {
    return { ok: false, error: 'Provide a Master Password or enable Physical YubiKey Protection.' };
  }

  try {
    if (fs.existsSync(resolved)) fs.unlinkSync(resolved);
    runKeepassCli(
      ['db-create', '-q', '-p', '-t', '150', resolved],
      `${vaultSecret}\n${vaultSecret}\n`
    );
  } catch (e) {
    const msg = (e.stderr || e.stdout || e.message || '').toString().trim();
    return { ok: false, error: `keepassxc-cli db-create failed: ${msg}` };
  }

  if (fidoRes) {
    const wrappingKey = deriveWrappingKey(fidoRes.hmacSecretHex, effectivePassword, requireBoth2FA);
    const wrapped = wrapVaultSecret(vaultSecret, wrappingKey);
    saveFido2Binding(resolved, {
      rpId: fidoRes.rpId,
      credentialIdHex: fidoRes.credentialIdHex,
      saltHex: fidoRes.saltHex,
      deviceName: fidoRes.deviceName,
      aaguid: fidoRes.aaguid,
      simulated: Boolean(fidoRes.simulated),
      hardwareOnly: Boolean(hardwareOnly),
      requireBoth2FA: Boolean(requireBoth2FA),
      ...wrapped,
      enrolledAt: new Date().toISOString(),
    });
  }

  setActiveKdbxPath(resolved);
  writeVolatileSession(resolved, vaultSecret, fidoRes ? 'hardware-key' : 'password');

  return {
    ok: true,
    dbPath: resolved,
    fido2Enrolled: Boolean(fidoRes),
    hardwareEnrolled: Boolean(fidoRes),
    status: getVaultStatus({ dbPath: resolved }),
  };
}

async function enrollHardwareKeyOnDatabase({
  dbPath = getDefaultKdbxPath(),
  masterPassword = '',
  requireBoth2FA = false,
  pin = '',
  simulate = false,
  onStatus,
} = {}) {
  const resolved = path.resolve(dbPath);
  const currentSecret = getUnlockedSecret(resolved) || masterPassword;
  if (!currentSecret) {
    return { ok: false, error: 'Unlock the keystore first or enter its Master Password to bind a physical key.' };
  }

  // Verify currentSecret actually opens the .kdbx database
  try {
    runKeepassCli(['ls', '-q', resolved], `${currentSecret}\n`);
  } catch (e) {
    if (e.code === 'KEEPASSXC_MISSING') return { ok: false, error: e.message };
    return { ok: false, error: 'Invalid Master Password for this .kdbx keystore.' };
  }

  const fidoRes = await enrollAndEvaluateFido2HmacSecret({
    rpId: 'robos.keystore',
    pin,
    simulate,
    onStatus,
  });
  if (!fidoRes.ok) return fidoRes;

  const wrappingKey = deriveWrappingKey(fidoRes.hmacSecretHex, masterPassword, requireBoth2FA);
  const wrapped = wrapVaultSecret(currentSecret, wrappingKey);
  const binding = saveFido2Binding(resolved, {
    rpId: fidoRes.rpId,
    credentialIdHex: fidoRes.credentialIdHex,
    saltHex: fidoRes.saltHex,
    deviceName: fidoRes.deviceName,
    aaguid: fidoRes.aaguid,
    simulated: Boolean(fidoRes.simulated),
    hardwareOnly: false,
    requireBoth2FA: Boolean(requireBoth2FA),
    ...wrapped,
    enrolledAt: new Date().toISOString(),
  });

  writeVolatileSession(resolved, currentSecret, 'hardware-key');
  return {
    ok: true,
    binding,
    status: getVaultStatus({ dbPath: resolved }),
  };
}

function unlockWithPassword({ dbPath = getDefaultKdbxPath(), masterPassword = '', password = '' } = {}) {
  const resolved = path.resolve(dbPath);
  const effectivePassword = masterPassword || password;
  if (!fs.existsSync(resolved)) {
    return { ok: false, notInitialized: true, error: `Keystore file not found: ${resolved}` };
  }
  const binding = loadFido2Binding(resolved);
  if (binding && binding.hardwareOnly) {
    return {
      ok: false,
      needsHardwareTouch: true,
      error: 'This keystore is sealed in Physical Key-Only mode. Touch your YubiKey to unlock it.',
    };
  }
  if (binding && binding.requireBoth2FA) {
    return {
      ok: false,
      needsHardwareTouch: true,
      error: 'This keystore requires both your Master Password and a physical YubiKey touch (2FA). Click "Unlock with Physical Key".',
    };
  }

  try {
    runKeepassCli(['ls', '-q', resolved], `${effectivePassword}\n`);
    setActiveKdbxPath(resolved);
    writeVolatileSession(resolved, effectivePassword, 'password');
    return { ok: true, unlockedVia: 'password', status: getVaultStatus({ dbPath: resolved }) };
  } catch (e) {
    if (e.code === 'KEEPASSXC_MISSING') return { ok: false, error: e.message };
    return { ok: false, error: 'Incorrect Master Password for this KeePassXC keystore.' };
  }
}

async function unlockWithHardwareKey({
  dbPath = getDefaultKdbxPath(),
  masterPassword = '',
  pin = '',
  simulate = false,
  onStatus,
} = {}) {
  const resolved = path.resolve(dbPath);
  if (!fs.existsSync(resolved)) {
    return { ok: false, notInitialized: true, error: `Keystore file not found: ${resolved}` };
  }
  const binding = loadFido2Binding(resolved);
  if (!binding || !binding.credentialIdHex || !binding.saltHex) {
    return {
      ok: false,
      error: 'No Physical Security Key is enrolled on this .kdbx keystore yet. Unlock with your password first and click "Bind Physical Key".',
    };
  }
  if (binding.requireBoth2FA && !masterPassword) {
    return {
      ok: false,
      needsPassword: true,
      error: 'This keystore uses Master Password + Physical Key 2FA. Enter your Master Password and click "Unlock with Physical Key".',
    };
  }

  const evalRes = await evaluateFido2HmacSecret({
    rpId: binding.rpId || 'robos.keystore',
    credentialIdHex: binding.credentialIdHex,
    saltHex: binding.saltHex,
    pin,
    simulate: simulate || Boolean(binding.simulated),
    onStatus,
  });
  if (!evalRes.ok) return evalRes;

  let vaultSecret;
  try {
    const wrappingKey = deriveWrappingKey(evalRes.hmacSecretHex, masterPassword, Boolean(binding.requireBoth2FA));
    vaultSecret = unwrapVaultSecret(binding, wrappingKey);
  } catch {
    return {
      ok: false,
      error: binding.requireBoth2FA
        ? 'Physical touch succeeded, but the Master Password or YubiKey did not match this keystore.'
        : 'Physical touch succeeded, but this YubiKey does not match the key enrolled on this keystore.',
    };
  }

  try {
    runKeepassCli(['ls', '-q', resolved], `${vaultSecret}\n`);
    setActiveKdbxPath(resolved);
    writeVolatileSession(resolved, vaultSecret, 'hardware-key');
    return {
      ok: true,
      unlockedVia: 'hardware-key',
      latencyMs: evalRes.latencyMs,
      status: getVaultStatus({ dbPath: resolved }),
    };
  } catch {
    return { ok: false, error: 'Failed to open .kdbx archive with unwrapped hardware secret.' };
  }
}

function lockDatabase({ dbPath, reason = '' } = {}) {
  clearVolatileSession(dbPath || null, reason);
  return { ok: true, status: getVaultStatus({ dbPath: dbPath || getDefaultKdbxPath() }) };
}

function buildTreeFromFlatLines(lines) {
  const root = [];
  const dirMap = new Map();

  function ensureDir(dirPath) {
    const clean = dirPath.replace(/\/+$/, '');
    if (!clean) return root;
    if (dirMap.has(clean)) return dirMap.get(clean).children;

    const parts = clean.split('/');
    const name = parts[parts.length - 1];
    const parentPath = parts.slice(0, -1).join('/');
    const parentChildren = ensureDir(parentPath);

    const dirNode = { type: 'dir', name, path: clean, children: [] };
    parentChildren.push(dirNode);
    dirMap.set(clean, dirNode);
    return dirNode.children;
  }

  for (const raw of lines) {
    const line = raw.trim();
    if (!line || line === '[empty]') continue;
    // Skip Recycle Bin group in main tree unless desired
    if (line.startsWith('Recycle Bin/') || line === 'Recycle Bin') continue;

    if (line.endsWith('/')) {
      ensureDir(line.slice(0, -1));
    } else {
      const parts = line.split('/');
      const name = parts[parts.length - 1];
      const parentPath = parts.slice(0, -1).join('/');
      const parentChildren = ensureDir(parentPath);
      parentChildren.push({
        type: 'entry',
        name,
        path: line,
      });
    }
  }
  return root;
}

function decodeXmlText(s) {
  return String(s || '')
    .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'")
    .replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
    .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(parseInt(d, 10)))
    .replace(/&amp;/g, '&');
}

/**
 * KeePass XML times are ISO strings (KDBX 3.x) or base64 of a little-endian int64 count of
 * seconds since 0001-01-01T00:00:00Z (KDBX 4.x). Returns an ISO string or null.
 */
function parseKdbxTime(raw) {
  const v = String(raw || '').trim();
  if (!v) return null;
  if (/^\d{4}-\d{2}-\d{2}T/.test(v)) {
    const d = new Date(v);
    return Number.isNaN(d.getTime()) ? null : d.toISOString();
  }
  try {
    const buf = Buffer.from(v, 'base64');
    if (buf.length !== 8) return null;
    const secs = Number(buf.readBigInt64LE(0)) - 62135596800;
    const d = new Date(secs * 1000);
    return Number.isNaN(d.getTime()) ? null : d.toISOString();
  } catch {
    return null;
  }
}

/**
 * Pull list-view metadata (created / modified times, username, URL, UUID) for every live
 * entry out of a KeePass XML export. Passwords, notes, history and the Recycle Bin are
 * skipped; only the fields the list view needs are kept. Paths match `keepassxc-cli ls -R -f`
 * (root group name dropped, groups joined with "/").
 */
function parseEntryMetaFromXml(xml) {
  const recycleMatch = /<RecycleBinUUID>([^<]*)<\/RecycleBinUUID>/.exec(xml);
  const recycleUuid = recycleMatch ? recycleMatch[1].trim() : '';
  const rootStart = xml.indexOf('<Root>');
  const body = rootStart >= 0 ? xml.slice(rootStart) : xml;

  const tokenRe = /<(\/?)(Group|Entry|History|UUID|Name|String|Key|Value|CreationTime|LastModificationTime)(?:\s[^>]*?)?(\/?)>|([^<]+)/g;
  const groups = [];          // stack of { name, uuid, skip }
  let entry = null;           // entry being read (null inside <History>)
  let historyDepth = 0;
  let field = null;           // current leaf tag collecting text
  let text = '';
  let strKey = '';
  const out = [];

  const groupSkipped = () => groups.some(g => g.skip);
  let m;
  while ((m = tokenRe.exec(body))) {
    const [, close, tag, selfClose, chunk] = m;
    if (chunk !== undefined) { if (field) text += chunk; continue; }

    if (tag === 'History') { historyDepth += close ? -1 : (selfClose ? 0 : 1); continue; }
    if (historyDepth > 0) continue;

    if (!close) {
      if (tag === 'Group' && !selfClose) { groups.push({ name: '', uuid: '', skip: false }); continue; }
      if (tag === 'Entry' && !selfClose) { entry = { uuid: '', title: '', username: '', url: '', created: null, modified: null }; continue; }
      if (selfClose) continue; // empty element: defaults already empty
      field = tag; text = '';
      continue;
    }

    // closing tag
    if (tag === 'Group') { groups.pop(); continue; }
    if (tag === 'Entry') {
      if (entry && !groupSkipped()) {
        const groupPath = groups.slice(1).map(g => g.name).filter(Boolean).join('/');
        const p = groupPath ? `${groupPath}/${entry.title}` : entry.title;
        out.push({ ...entry, path: p, group: groupPath });
      }
      entry = null;
      continue;
    }
    const value = decodeXmlText(text);
    if (field === tag) field = null;
    const g = groups[groups.length - 1];
    if (entry) {
      if (tag === 'UUID') entry.uuid = value.trim();
      else if (tag === 'CreationTime') entry.created = parseKdbxTime(value);
      else if (tag === 'LastModificationTime') entry.modified = parseKdbxTime(value);
      else if (tag === 'Key') strKey = value;
      else if (tag === 'Value') {
        if (strKey === 'Title') entry.title = value;
        else if (strKey === 'UserName') entry.username = value;
        else if (strKey === 'URL') entry.url = value;
      }
    } else if (g) {
      if (tag === 'Name') {
        g.name = value;
        if (groups.length === 2 && value === 'Recycle Bin') g.skip = true;
      } else if (tag === 'UUID') {
        g.uuid = value.trim();
        if (recycleUuid && g.uuid === recycleUuid && groups.length > 1) g.skip = true;
      }
    }
    text = '';
  }
  return out;
}

function readEntryMeta(resolvedDbPath, secret) {
  try {
    const xml = runKeepassCli(['export', '-q', '-f', 'xml', resolvedDbPath], `${secret}\n`, 30000);
    return parseEntryMetaFromXml(xml);
  } catch {
    return null;
  }
}

/**
 * Parse a full KeePass XML export into groups and entries, with every field the desktop view
 * needs (passwords included), so the whole vault can be held in memory after one
 * `keepassxc-cli export` instead of a `show` per click. History and the Recycle Bin are skipped.
 * Paths match `keepassxc-cli ls -R -f` (root group name dropped, groups joined with "/").
 */
function parseVaultXml(xml) {
  const recycleMatch = /<RecycleBinUUID>([^<]*)<\/RecycleBinUUID>/.exec(xml);
  const recycleUuid = recycleMatch ? recycleMatch[1].trim() : '';
  const dbNameMatch = /<Meta>[\s\S]*?<DatabaseName>([^<]*)<\/DatabaseName>/.exec(xml);
  const rootStart = xml.indexOf('<Root>');
  const body = rootStart >= 0 ? xml.slice(rootStart) : xml;

  const TIME_TAGS = { CreationTime: 'created', LastModificationTime: 'modified', LastAccessTime: 'accessed', ExpiryTime: 'expiryTime' };
  const tokenRe = /<(\/?)(Group|Entry|History|UUID|Name|Notes|String|Key|Value|Binary|Tags|Expires|UsageCount|CreationTime|LastModificationTime|LastAccessTime|ExpiryTime)(?:\s[^>]*?)?(\/?)>|([^<]+)/g;
  const groups = [];
  const groupList = [];
  const entries = [];
  let entry = null;
  let historyDepth = 0;
  let historyCount = 0;
  let field = null;
  let text = '';
  let strKey = '';
  let container = null;
  let rootName = '';

  const groupSkipped = () => groups.some(g => g.skip);
  const groupPathOf = () => groups.slice(1).map(g => g.name).join('/');
  let m;
  while ((m = tokenRe.exec(body))) {
    const [, close, tag, selfClose, chunk] = m;
    if (chunk !== undefined) { if (field) text += chunk; continue; }

    if (tag === 'History') {
      if (!close && !selfClose) historyDepth++;
      else if (close) historyDepth--;
      continue;
    }
    if (historyDepth > 0) {
      if (tag === 'Entry' && close) historyCount++;
      continue;
    }

    if (!close) {
      if (tag === 'Group' && !selfClose) {
        groups.push({ name: '', uuid: '', notes: '', skip: false, created: null, modified: null });
        continue;
      }
      if (tag === 'Entry' && !selfClose) {
        entry = {
          uuid: '', title: '', username: '', password: '', url: '', notes: '', tags: '',
          created: null, modified: null, accessed: null, expires: false, expiryTime: null,
          usageCount: 0, attributes: {}, attachments: [],
        };
        historyCount = 0;
        continue;
      }
      if ((tag === 'String' || tag === 'Binary') && !selfClose) { container = tag; strKey = ''; continue; }
      if (selfClose) continue;
      field = tag; text = '';
      continue;
    }

    if (tag === 'String' || tag === 'Binary') { container = null; strKey = ''; continue; }
    if (tag === 'Group') {
      const g = groups[groups.length - 1];
      if (g && groups.length === 1) rootName = g.name;
      if (g && groups.length > 1 && !groupSkipped()) {
        groupList.push({ path: groupPathOf(), name: g.name, uuid: g.uuid, notes: g.notes, created: g.created, modified: g.modified });
      }
      groups.pop();
      continue;
    }
    if (tag === 'Entry') {
      if (entry && !groupSkipped()) {
        const groupPath = groupPathOf();
        entry.group = groupPath;
        entry.path = groupPath ? `${groupPath}/${entry.title}` : entry.title;
        entry.name = entry.title;
        entry.historyCount = historyCount;
        entry.uuidHex = uuidToHex(entry.uuid);
        entries.push(entry);
      }
      entry = null;
      continue;
    }
    const value = decodeXmlText(text);
    if (field === tag) field = null;
    text = '';
    const g = groups[groups.length - 1];
    if (entry) {
      if (tag === 'UUID') entry.uuid = value.trim();
      else if (TIME_TAGS[tag]) entry[TIME_TAGS[tag]] = parseKdbxTime(value);
      else if (tag === 'Expires') entry.expires = /^true$/i.test(value.trim());
      else if (tag === 'UsageCount') entry.usageCount = parseInt(value, 10) || 0;
      else if (tag === 'Tags') entry.tags = value;
      else if (tag === 'Key' && container === 'Binary') entry.attachments.push(value);
      else if (tag === 'Key' && container === 'String') strKey = value;
      else if (tag === 'Value' && container === 'String') {
        if (strKey === 'Title') entry.title = value;
        else if (strKey === 'UserName') entry.username = value;
        else if (strKey === 'Password') entry.password = value;
        else if (strKey === 'URL') entry.url = value;
        else if (strKey === 'Notes') entry.notes = value;
        else if (strKey) entry.attributes[strKey] = value;
        strKey = '';
      }
    } else if (g) {
      if (tag === 'Name') {
        g.name = value;
        if (groups.length === 2 && value === 'Recycle Bin') g.skip = true;
      } else if (tag === 'UUID') {
        g.uuid = value.trim();
        if (recycleUuid && g.uuid === recycleUuid && groups.length > 1) g.skip = true;
      } else if (tag === 'Notes') g.notes = value;
      else if (tag === 'CreationTime') g.created = parseKdbxTime(value);
      else if (tag === 'LastModificationTime') g.modified = parseKdbxTime(value);
    }
  }
  groupList.sort((a, b) => a.path.localeCompare(b.path));
  return {
    databaseName: dbNameMatch ? decodeXmlText(dbNameMatch[1]) : '',
    rootName,
    groups: groupList,
    entries,
  };
}

function uuidToHex(b64) {
  try {
    const buf = Buffer.from(String(b64 || ''), 'base64');
    return buf.length === 16 ? buf.toString('hex') : '';
  } catch {
    return '';
  }
}

/**
 * Read the whole unlocked vault with a single `keepassxc-cli export` (one key derivation).
 */
function loadVault({ dbPath = getDefaultKdbxPath() } = {}) {
  const resolved = path.resolve(dbPath);
  if (!fs.existsSync(resolved)) {
    return { ok: false, notInitialized: true, error: 'KeePassXC (.kdbx) keystore is not initialized yet.' };
  }
  const secret = getUnlockedSecret(resolved);
  if (!secret) return { ok: true, locked: true, groups: [], entries: [] };
  let mtimeMs = 0;
  try { mtimeMs = fs.statSync(resolved).mtimeMs; } catch {}
  try {
    const xml = runKeepassCli(['export', '-q', '-f', 'xml', resolved], `${secret}\n`, 60000);
    return { ok: true, locked: false, dbPath: resolved, mtimeMs, ...parseVaultXml(xml) };
  } catch (e) {
    const msg = (e.stderr || e.stdout || e.message || '').toString().trim();
    return { ok: false, error: msg || 'Failed to read the .kdbx database.' };
  }
}

function listEntries({ dbPath = getDefaultKdbxPath() } = {}) {
  const resolved = path.resolve(dbPath);
  if (!fs.existsSync(resolved)) {
    return { ok: false, notInitialized: true, error: 'KeePassXC (.kdbx) keystore is not initialized yet.' };
  }
  const secret = getUnlockedSecret(resolved);
  if (!secret) {
    return { ok: true, locked: true, tree: [], status: getVaultStatus({ dbPath: resolved }) };
  }

  try {
    const out = runKeepassCli(['ls', '-q', '-R', '-f', resolved], `${secret}\n`);
    const lines = out.split('\n').map(l => l.trim()).filter(Boolean);
    const entries = lines.filter(l => l && l !== '[empty]' && !l.endsWith('/') && !l.startsWith('Recycle Bin/') && l !== 'Recycle Bin');
    const tree = buildTreeFromFlatLines(lines);
    const meta = readEntryMeta(resolved, secret);
    const byPath = new Map();
    for (const it of meta || []) if (!byPath.has(it.path)) byPath.set(it.path, it);
    const items = entries.map(p => {
      const it = byPath.get(p) || {};
      const slash = p.lastIndexOf('/');
      return {
        path: p,
        name: slash >= 0 ? p.slice(slash + 1) : p,
        group: slash >= 0 ? p.slice(0, slash) : '',
        uuid: it.uuid || '',
        username: it.username || '',
        url: it.url || '',
        created: it.created || null,
        modified: it.modified || null,
      };
    });
    return {
      ok: true,
      locked: false,
      entries,
      items,
      tree,
      status: getVaultStatus({ dbPath: resolved }),
    };
  } catch (e) {
    const msg = (e.stderr || e.stdout || e.message || '').toString().trim();
    return { ok: false, error: msg || 'Failed to list entries from .kdbx database' };
  }
}

function ensureGroupsExist(resolvedDbPath, secret, entryPath) {
  const parts = entryPath.split('/').filter(Boolean);
  if (parts.length <= 1) return;
  let currentGroup = '';
  for (let i = 0; i < parts.length - 1; i++) {
    currentGroup = currentGroup ? `${currentGroup}/${parts[i]}` : parts[i];
    try {
      runKeepassCli(['mkdir', '-q', resolvedDbPath, currentGroup], `${secret}\n`);
    } catch {
      // Group already exists
    }
  }
}

function getEntry({ dbPath = getDefaultKdbxPath(), entryPath }) {
  const resolved = path.resolve(dbPath);
  const secret = getUnlockedSecret(resolved);
  if (!secret) return { ok: false, locked: true, error: 'Keystore is locked. Unlock with your YubiKey or Master Password.' };

  try {
    const out = runKeepassCli(['show', '-q', '-s', resolved, entryPath], `${secret}\n`);
    const fields = {
      title: '',
      username: '',
      password: '',
      url: '',
      notes: '',
      uuid: '',
      tags: '',
    };
    let inNotes = false;
    const noteLines = [];
    for (const rawLine of out.split('\n')) {
      if (rawLine.startsWith('Title:')) { fields.title = rawLine.slice(6).trim(); inNotes = false; }
      else if (rawLine.startsWith('UserName:')) { fields.username = rawLine.slice(9).trim(); inNotes = false; }
      else if (rawLine.startsWith('Password:')) { fields.password = rawLine.slice(9).trim(); inNotes = false; }
      else if (rawLine.startsWith('URL:')) { fields.url = rawLine.slice(4).trim(); inNotes = false; }
      else if (rawLine.startsWith('Uuid:')) { fields.uuid = rawLine.slice(5).trim(); inNotes = false; }
      else if (rawLine.startsWith('Tags:')) { fields.tags = rawLine.slice(5).trim(); inNotes = false; }
      else if (rawLine.startsWith('Notes:')) {
        inNotes = true;
        const firstNote = rawLine.slice(6).trim();
        if (firstNote) noteLines.push(firstNote);
      } else if (inNotes) {
        noteLines.push(rawLine);
      }
    }
    fields.notes = noteLines.join('\n').trim();

    const metaParts = [];
    if (fields.username) metaParts.push(`UserName: ${fields.username}`);
    if (fields.url) metaParts.push(`URL: ${fields.url}`);
    if (fields.notes) metaParts.push(fields.notes);

    return {
      ok: true,
      ...fields,
      entry: { ...fields },
      meta: metaParts.join('\n'),
    };
  } catch (e) {
    const msg = (e.stderr || e.stdout || e.message || '').toString().trim();
    return { ok: false, error: msg || `Entry not found: ${entryPath}` };
  }
}

function saveEntry({
  dbPath = getDefaultKdbxPath(),
  entryPath,
  username = '',
  password = '',
  url = '',
  notes = '',
  knownExists,
  knownGroupExists = false,
  newTitle = '',
}) {
  const resolved = path.resolve(dbPath);
  const secret = getUnlockedSecret(resolved);
  if (!secret) return { ok: false, locked: true, error: 'Keystore is locked.' };

  const cleanPath = String(entryPath || '').replace(/^\/+|\/+$/g, '').trim();
  if (!cleanPath) return { ok: false, error: 'Entry path is required.' };

  // Callers holding the vault in memory can say what already exists, which saves a
  // keepassxc-cli run (one key derivation) per group level and one for the existence check.
  if (!knownGroupExists) ensureGroupsExist(resolved, secret, cleanPath);

  let exists = false;
  if (typeof knownExists === 'boolean') {
    exists = knownExists;
  } else {
    try {
      runKeepassCli(['show', '-q', resolved, cleanPath], `${secret}\n`);
      exists = true;
    } catch {}
  }

  const cmd = exists ? 'edit' : 'add';
  const args = [cmd, '-q', '-p'];
  if (username !== undefined) args.push('-u', username);
  if (url !== undefined) args.push('--url', url);
  if (notes !== undefined) args.push('--notes', notes);
  // Renaming an existing entry in the same edit (keeps its UUID and history).
  let finalPath = cleanPath;
  if (exists && newTitle && !newTitle.includes('/')) {
    args.push('-t', newTitle);
    const slash = cleanPath.lastIndexOf('/');
    finalPath = slash >= 0 ? `${cleanPath.slice(0, slash)}/${newTitle}` : newTitle;
  }
  args.push(resolved, cleanPath);

  try {
    runKeepassCli(args, `${secret}\n${password}\n`);
    return { ok: true, entryPath: finalPath, updated: exists };
  } catch (e) {
    const msg = (e.stderr || e.stdout || e.message || '').toString().trim();
    return { ok: false, error: msg || `Failed to ${cmd} entry ${cleanPath}` };
  }
}

function deleteEntry({ dbPath = getDefaultKdbxPath(), entryPath }) {
  const resolved = path.resolve(dbPath);
  const secret = getUnlockedSecret(resolved);
  if (!secret) return { ok: false, locked: true, error: 'Keystore is locked.' };

  try {
    runKeepassCli(['rm', '-q', resolved, entryPath], `${secret}\n`);
    return { ok: true };
  } catch (e) {
    const msg = (e.stderr || e.stdout || e.message || '').toString().trim();
    return { ok: false, error: msg || `Failed to delete ${entryPath}` };
  }
}

function moveEntry({ dbPath = getDefaultKdbxPath(), from, to, fromPath, toPath }) {
  const resolved = path.resolve(dbPath);
  const secret = getUnlockedSecret(resolved);
  if (!secret) return { ok: false, locked: true, error: 'Keystore is locked.' };

  const src = String(from || fromPath || '').replace(/^\/+|\/+$/g, '').trim();
  const dst = String(to || toPath || '').replace(/^\/+|\/+$/g, '').trim();
  if (!src || !dst) return { ok: false, error: 'Source and destination paths are required.' };

  const existing = getEntry({ dbPath: resolved, entryPath: src });
  if (!existing.ok) return existing;

  const saved = saveEntry({
    dbPath: resolved,
    entryPath: dst,
    username: existing.username,
    password: existing.password,
    url: existing.url,
    notes: existing.notes,
  });
  if (!saved.ok) return saved;

  if (src !== dst) {
    deleteEntry({ dbPath: resolved, entryPath: src });
  }
  return { ok: true, from: src, to: dst };
}

/**
 * Rename an entry and/or move it to another group in place (keeps its UUID and history),
 * using `keepassxc-cli edit --title` and `keepassxc-cli mv`.
 */
function relocateEntry({ dbPath = getDefaultKdbxPath(), from, title, group, knownGroupExists = false }) {
  const resolved = path.resolve(dbPath);
  const secret = getUnlockedSecret(resolved);
  if (!secret) return { ok: false, locked: true, error: 'Keystore is locked.' };
  const src = String(from || '').replace(/^\/+|\/+$/g, '').trim();
  if (!src) return { ok: false, error: 'Entry path is required.' };
  const slash = src.lastIndexOf('/');
  const curGroup = slash >= 0 ? src.slice(0, slash) : '';
  const curTitle = slash >= 0 ? src.slice(slash + 1) : src;
  const newTitle = String(title == null ? curTitle : title).trim();
  const newGroup = String(group == null ? curGroup : group).replace(/^\/+|\/+$/g, '').trim();
  if (!newTitle) return { ok: false, error: 'Title is required.' };
  if (newTitle.includes('/')) return { ok: false, error: 'A title cannot contain "/".' };
  let current = src;
  try {
    if (newTitle !== curTitle) {
      runKeepassCli(['edit', '-q', '-t', newTitle, resolved, current], `${secret}\n`);
      current = curGroup ? `${curGroup}/${newTitle}` : newTitle;
    }
    if (newGroup !== curGroup) {
      if (newGroup && !knownGroupExists) ensureGroupsExist(resolved, secret, `${newGroup}/x`);
      runKeepassCli(['mv', '-q', resolved, current, newGroup || '/'], `${secret}\n`);
      current = newGroup ? `${newGroup}/${newTitle}` : newTitle;
    }
    return { ok: true, entryPath: current };
  } catch (e) {
    const msg = (e.stderr || e.stdout || e.message || '').toString().trim();
    return { ok: false, error: msg || `Failed to rename ${src}`, entryPath: current };
  }
}

function generatePassword({ length = 32, lower = true, upper = true, numeric = true, special = true } = {}) {
  try {
    const args = ['generate', '-L', String(length)];
    if (lower) args.push('-l');
    if (upper) args.push('-U');
    if (numeric) args.push('-n');
    if (special) args.push('-s');
    const pw = execFileSync(platform.keepassxcCli(), args, { encoding: 'utf8', timeout: 5000, windowsHide: true }).trim();
    let estimate = '';
    try {
      estimate = execFileSync(platform.keepassxcCli(), ['estimate', pw], { encoding: 'utf8', timeout: 3000, windowsHide: true }).trim();
    } catch {}
    return { ok: true, password: pw, estimate };
  } catch (e) {
    const fallback = crypto.randomBytes(Math.ceil(length * 0.75)).toString('base64url').slice(0, length);
    return { ok: true, password: fallback, estimate: '' };
  }
}

// ── Quick Import All / Merge (keepassxc-cli merge) ──────────────────────────

const KDBX_MAGIC = Buffer.from([0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5]);

/** True when the buffer starts with the KeePass 2.x (.kdbx) file signature. */
function isKdbxBuffer(buf) {
  return Buffer.isBuffer(buf) && buf.length >= KDBX_MAGIC.length && buf.subarray(0, KDBX_MAGIC.length).equals(KDBX_MAGIC);
}

function isKdbxFile(filePath) {
  let fd = null;
  try {
    fd = fs.openSync(filePath, 'r');
    const head = Buffer.alloc(KDBX_MAGIC.length);
    const n = fs.readSync(fd, head, 0, head.length, 0);
    return n === head.length && isKdbxBuffer(head);
  } catch {
    return false;
  } finally {
    if (fd !== null) try { fs.closeSync(fd); } catch {}
  }
}

const MERGE_ACTIONS = [
  [/^Creating missing\s+/i, 'created'],
  [/^Relocating\s+/i, 'relocated'],
  [/^Overwriting\s+/i, 'updated'],
  [/^Synchronizing from (?:newer|older) source\s+/i, 'updated'],
  [/^Deleting (?:child|orphan)\s+/i, 'deleted'],
];

/**
 * Parse the change list keepassxc-cli merge prints (one tab-indented line per change),
 * e.g. "\tCreating missing github [66372f7fd83d4595a56dd2d15963d021]".
 */
function parseMergeOutput(out) {
  const changes = [];
  for (const raw of String(out || '').split('\n')) {
    if (!raw.startsWith('\t')) continue;
    const text = raw.trim();
    if (!text) continue;
    let kind = 'other';
    let rest = text;
    for (const [re, k] of MERGE_ACTIONS) {
      if (re.test(text)) { kind = k; rest = text.replace(re, ''); break; }
    }
    const m = rest.match(/^(.*?)\s*\[([0-9a-f]{32})\]$/i);
    changes.push({
      kind,
      name: kind === 'other' ? '' : (m ? m[1] : rest),
      uuid: m ? m[2].toLowerCase() : '',
      text,
    });
  }
  const summary = { created: 0, updated: 0, relocated: 0, deleted: 0, other: 0 };
  for (const c of changes) summary[c.kind] += 1;
  return { changes, summary };
}

/**
 * Merge ("Quick Import All") every group and entry of another KeePassXC database into the
 * unlocked target database. Entries are matched by UUID: new ones are created, newer
 * copies overwrite older ones, moved ones are relocated and recorded deletions apply.
 *
 * Source credentials, in order of preference:
 *   sameCredentials  → the source uses the target's master password
 *   sourcePassword / sourceKeyFile
 *   the source's own unlocked RobOS session (a vault already unlocked in Pass Manager)
 */
function mergeDatabase({
  dbPath = getDefaultKdbxPath(),
  sourcePath,
  sourcePassword = '',
  sourceKeyFile = '',
  sameCredentials = false,
  dryRun = false,
  timeoutMs = 120000,
} = {}) {
  const resolved = path.resolve(dbPath);
  if (!fs.existsSync(resolved)) {
    return { ok: false, notInitialized: true, error: `Keystore file not found: ${resolved}` };
  }
  const secret = getUnlockedSecret(resolved);
  if (!secret) return { ok: false, locked: true, error: 'Unlock the target keystore before importing into it.' };

  if (!sourcePath) return { ok: false, error: 'Choose a .kdbx database to import from.' };
  const source = path.resolve(sourcePath);
  if (source === resolved) return { ok: false, error: 'Choose a different database: a keystore cannot import itself.' };
  if (!fs.existsSync(source)) return { ok: false, error: `Source database not found: ${source}` };
  if (!isKdbxFile(source)) return { ok: false, error: `Not a KeePass 2.x / KeePassXC database: ${path.basename(source)}` };
  if (sourceKeyFile && !fs.existsSync(sourceKeyFile)) {
    return { ok: false, error: `Key file not found: ${sourceKeyFile}` };
  }

  let sourceSecret = sourcePassword;
  let credentialSource = 'password';
  if (sameCredentials) {
    credentialSource = 'same';
  } else if (!sourcePassword && !sourceKeyFile) {
    const sessionSecret = getUnlockedSecret(source);
    if (sessionSecret) {
      sourceSecret = sessionSecret;
      credentialSource = 'session';
    } else {
      return {
        ok: false,
        needsSourceCredentials: true,
        error: `Enter the master password (or key file) of ${path.basename(source)}, or choose "It uses the same master password".`,
      };
    }
  } else if (!sourcePassword) {
    credentialSource = 'key-file';
  }

  const args = ['merge'];
  if (dryRun) args.push('--dry-run');
  if (sameCredentials) {
    args.push('-s');
  } else {
    if (sourceKeyFile) args.push('--key-file-from', path.resolve(sourceKeyFile));
    if (!sourceSecret && sourceKeyFile) args.push('--no-password-from');
  }
  args.push(resolved, source);

  let stdin = `${secret}\n`;
  if (!sameCredentials && sourceSecret) stdin += `${sourceSecret}\n`;

  let out = '';
  try {
    out = runKeepassCli(args, stdin, timeoutMs);
  } catch (e) {
    const msg = (e.stderr || e.stdout || e.message || '').toString().replace(/Enter password to unlock[^\n]*\n?/g, '').trim();
    if (/invalid credentials|wrong key|HMAC mismatch/i.test(msg)) {
      return {
        ok: false,
        needsSourceCredentials: true,
        error: credentialSource === 'same'
          ? `${path.basename(source)} uses a different master password. Untick "It uses the same master password" and enter it.`
          : `The master password or key file for ${path.basename(source)} is incorrect.`,
      };
    }
    return { ok: false, error: msg ? `keepassxc-cli merge failed: ${msg}` : 'keepassxc-cli merge failed.' };
  }

  const { changes, summary } = parseMergeOutput(out);
  const changed = changes.length > 0 && !dryRun && /Successfully merged/i.test(out);
  return {
    ok: true,
    dryRun: Boolean(dryRun),
    changed,
    wouldChange: changes.length > 0,
    changes,
    summary,
    credentialSource,
    dbPath: resolved,
    sourcePath: source,
    message: dryRun
      ? (changes.length ? `${changes.length} change(s) would be imported from ${path.basename(source)}.` : `${path.basename(source)} has nothing new to import.`)
      : (changed ? `Imported ${changes.length} change(s) from ${path.basename(source)}.` : `${path.basename(source)} had nothing new to import.`),
  };
}

/**
 * Other .kdbx databases the user can import from: recent databases plus any *.kdbx in the
 * vault directory, flagged with whether they are already unlocked (1-click import).
 */
function listImportCandidates({ dbPath = getDefaultKdbxPath() } = {}) {
  const active = path.resolve(dbPath);
  const seen = new Set([active]);
  const candidates = [];
  const sessions = readVolatileSessions();
  const add = (p) => {
    const resolved = path.resolve(p);
    if (seen.has(resolved)) return;
    seen.add(resolved);
    if (!fs.existsSync(resolved) || !isKdbxFile(resolved)) return;
    let sizeBytes = 0;
    let modifiedAt = null;
    try {
      const st = fs.statSync(resolved);
      sizeBytes = st.size;
      modifiedAt = st.mtime.toISOString();
    } catch {}
    candidates.push({
      dbPath: resolved,
      dbFileName: path.basename(resolved),
      sizeBytes,
      modifiedAt,
      unlocked: isUnlocked(resolved),
      hasFido2Binding: Boolean(loadFido2Binding(resolved)),
    });
  };

  const settingsFile = path.join(getDefaultVaultDir(), 'vault-settings.json');
  try {
    const st = JSON.parse(fs.readFileSync(settingsFile, 'utf8'));
    for (const p of st.recentDatabases || []) add(p);
  } catch {}
  for (const p of Object.keys(sessions)) add(p);
  for (const dir of [getDefaultVaultDir(), path.dirname(active)]) {
    try {
      for (const name of fs.readdirSync(dir)) {
        if (name.toLowerCase().endsWith('.kdbx')) add(path.join(dir, name));
      }
    } catch {}
  }
  return { ok: true, dbPath: active, candidates };
}

function getDatabaseInfo({ dbPath = getDefaultKdbxPath() } = {}) {
  const resolved = path.resolve(dbPath);
  const secret = getUnlockedSecret(resolved);
  if (!secret) return { ok: false, locked: true, error: 'Keystore is locked.' };

  try {
    const raw = runKeepassCli(['db-info', '-q', resolved], `${secret}\n`);
    const info = {};
    for (const line of raw.split('\n')) {
      const idx = line.indexOf(':');
      if (idx > 0) {
        info[line.slice(0, idx).trim()] = line.slice(idx + 1).trim();
      }
    }
    return { ok: true, info, raw: raw.trim() };
  } catch (e) {
    return { ok: false, error: e.message };
  }
}

module.exports = {
  getDefaultVaultDir,
  getDefaultKdbxPath,
  setActiveKdbxPath,
  getFido2MetaPath,
  loadFido2Binding,
  getVaultStatus,
  initDatabase,
  enrollHardwareKeyOnDatabase,
  unlockWithPassword,
  unlockWithHardwareKey,
  lockDatabase,
  isUnlocked,
  touchSession,
  expireSessions,
  getAutoLockSettings,
  setAutoLockSettings,
  AUTO_LOCK_DEFAULTS,
  getVolatileSessionPath,
  listEntries,
  parseEntryMetaFromXml,
  parseVaultXml,
  loadVault,
  getEntry,
  saveEntry,
  deleteEntry,
  moveEntry,
  relocateEntry,
  generatePassword,
  getDatabaseInfo,
  isKdbxBuffer,
  isKdbxFile,
  parseMergeOutput,
  mergeDatabase,
  importFromDatabase: mergeDatabase,
  listImportCandidates,
};
