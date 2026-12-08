/**
 * KeePassXC (.kdbx) fixtures for Pass Manager scenarios.
 *
 * A scenario with a `kdbx` key gets its own vault inside the sandbox home, and the harness
 * points ROBOS_CONFIG_DIR / ROBOS_KDBX_PATH at it so the app never sees the real vault:
 *
 *   kdbx: {}                                    no database yet (setup panel)
 *   kdbx: { password, entries }                 locked database
 *   kdbx: { password, entries, unlocked: true } unlocked database
 *
 * `entries` maps "group/entry" paths to a password string or { password, username, url, notes }.
 *
 * Unlock state is the same volatile session file packages/robos-lib/kdbx-vault.js uses:
 * /dev/shm/robos-kdbx-session-<uid>.json, keyed by the resolved database path. It is shared
 * by every process of this user, so entries are added and removed one key at a time.
 */
'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

let _cliChecked = null;

function hasKeepassCli() {
  if (_cliChecked === null) {
    try {
      execFileSync('keepassxc-cli', ['--version'], { stdio: 'ignore', timeout: 5000 });
      _cliChecked = true;
    } catch {
      _cliChecked = false;
    }
  }
  return _cliChecked;
}

/** The vault directory and database path the app resolves inside a sandbox home. */
function vaultPaths(homeDir) {
  const configDir = path.join(homeDir, '.config', 'robos');
  const vaultDir = path.join(configDir, 'vault');
  return { configDir, vaultDir, dbPath: path.join(vaultDir, 'robos-passwords.kdbx') };
}

function cli(args, stdin) {
  return execFileSync('keepassxc-cli', args, {
    input: stdin,
    encoding: 'utf8',
    timeout: 15000,
    stdio: ['pipe', 'pipe', 'pipe'],
  });
}

/** Create a password-protected .kdbx at dbPath holding the given entries. */
function createKdbx(dbPath, password, entries = {}) {
  if (!hasKeepassCli()) {
    throw new Error('keepassxc-cli is not installed; it is needed to build .kdbx fixtures (apt install keepassxc).');
  }
  fs.mkdirSync(path.dirname(dbPath), { recursive: true, mode: 0o700 });
  fs.rmSync(dbPath, { force: true });
  // A short key-derivation time keeps every keepassxc-cli call the app makes fast.
  cli(['db-create', '-q', '-p', '-t', '100', dbPath], `${password}\n${password}\n`);

  const groups = new Set();
  for (const [entryPath, spec] of Object.entries(entries)) {
    const parts = entryPath.split('/');
    for (let i = 1; i < parts.length; i++) {
      const group = parts.slice(0, i).join('/');
      if (groups.has(group)) continue;
      cli(['mkdir', '-q', dbPath, group], `${password}\n`);
      groups.add(group);
    }
    const e = typeof spec === 'string' ? { password: spec } : spec;
    const args = ['add', '-q', '-p'];
    if (e.username) args.push('-u', e.username);
    if (e.url) args.push('--url', e.url);
    if (e.notes) args.push('--notes', e.notes);
    args.push(dbPath, entryPath);
    cli(args, `${password}\n${e.password || ''}\n`);
  }
  return dbPath;
}

function sessionFile() {
  const uid = typeof process.getuid === 'function' ? process.getuid() : 'default';
  const shmDir = fs.existsSync('/dev/shm') ? '/dev/shm' : os.tmpdir();
  return path.join(shmDir, `robos-kdbx-session-${uid}.json`);
}

function readSessions() {
  try { return JSON.parse(fs.readFileSync(sessionFile(), 'utf8')); } catch { return {}; }
}

/** Mark dbPath unlocked with password, as kdbx-vault's unlockWithPassword would. */
function writeSession(dbPath, password) {
  const all = readSessions();
  all[path.resolve(dbPath)] = { secret: password, unlockedVia: 'password', unlockedAt: new Date().toISOString() };
  fs.writeFileSync(sessionFile(), JSON.stringify(all), { mode: 0o600 });
}

/** Forget the unlock state of dbPath only, leaving every other vault's session alone. */
function clearSession(dbPath) {
  const file = sessionFile();
  const all = readSessions();
  const key = path.resolve(dbPath);
  if (!(key in all)) return;
  delete all[key];
  if (Object.keys(all).length) fs.writeFileSync(file, JSON.stringify(all), { mode: 0o600 });
  else fs.rmSync(file, { force: true });
}

function isUnlocked(dbPath) {
  return path.resolve(dbPath) in readSessions();
}

/** Build the vault a scenario's `kdbx` key describes inside homeDir. Returns its paths. */
function setupScenarioVault(homeDir, spec) {
  const paths = vaultPaths(homeDir);
  fs.mkdirSync(paths.vaultDir, { recursive: true, mode: 0o700 });
  if (spec.password) {
    createKdbx(paths.dbPath, spec.password, spec.entries || {});
    if (spec.unlocked) writeSession(paths.dbPath, spec.password);
  }
  return paths;
}

module.exports = {
  hasKeepassCli,
  vaultPaths,
  createKdbx,
  sessionFile,
  writeSession,
  clearSession,
  isUnlocked,
  setupScenarioVault,
};
