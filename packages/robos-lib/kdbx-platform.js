'use strict';

// Finds the external tools the KeePassXC vault needs (keepassxc-cli and a Python with
// python-fido2) on Linux, macOS and Windows, and turns "not found" errors into install steps.
//
// Apps started from the macOS Dock or the Windows Start menu don't get the shell's PATH, so
// besides PATH we look where the official installers put the tools. Override either tool with
// ROBOS_KEEPASSXC_CLI or ROBOS_PYTHON (a full path).

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const PLATFORM = process.platform;
const IS_WIN = PLATFORM === 'win32';
const IS_MAC = PLATFORM === 'darwin';

function isFile(p) {
  try { return fs.statSync(p).isFile(); } catch { return false; }
}

/** Full path of `cmd` on PATH (with PATHEXT on Windows), or null. */
function which(cmd, envPath = process.env.PATH || process.env.Path || '') {
  const exts = IS_WIN ? ['', ...(process.env.PATHEXT || '.EXE;.CMD;.BAT;.COM').split(';')] : [''];
  for (const dir of envPath.split(path.delimiter)) {
    if (!dir) continue;
    for (const ext of exts) {
      const p = path.join(dir, cmd + ext.toLowerCase());
      if (isFile(p)) return p;
      if (ext && isFile(path.join(dir, cmd + ext))) return path.join(dir, cmd + ext);
    }
  }
  return null;
}

function keepassxcCliCandidates() {
  const c = [];
  if (IS_MAC) {
    c.push(
      '/Applications/KeePassXC.app/Contents/MacOS/keepassxc-cli',
      path.join(os.homedir(), 'Applications', 'KeePassXC.app', 'Contents', 'MacOS', 'keepassxc-cli'),
      '/opt/homebrew/bin/keepassxc-cli',
      '/usr/local/bin/keepassxc-cli',
    );
  } else if (IS_WIN) {
    for (const base of [
      process.env.ProgramFiles,
      process.env['ProgramFiles(x86)'],
      process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Programs'),
    ]) {
      if (base) c.push(path.join(base, 'KeePassXC', 'keepassxc-cli.exe'));
    }
  } else {
    c.push('/usr/bin/keepassxc-cli', '/usr/local/bin/keepassxc-cli', '/snap/bin/keepassxc.cli');
  }
  return c;
}

let cliCache = null;

/** The keepassxc-cli to run: a full path when found, else the bare name (fails with ENOENT). */
function keepassxcCli() {
  if (process.env.ROBOS_KEEPASSXC_CLI) return process.env.ROBOS_KEEPASSXC_CLI;
  if (cliCache && isFile(cliCache)) return cliCache;
  cliCache = which('keepassxc-cli') || keepassxcCliCandidates().find(isFile) || null;
  return cliCache || 'keepassxc-cli';
}

function installHint(tool) {
  if (tool === 'keepassxc') {
    if (IS_MAC) return 'Install KeePassXC with "brew install --cask keepassxc" or from keepassxc.org, then try again.';
    if (IS_WIN) return 'Install KeePassXC with "winget install KeePassXCTeam.KeePassXC" or from keepassxc.org, then try again.';
    return 'Install KeePassXC with "sudo apt install keepassxc" (or your distribution\'s package), then try again.';
  }
  if (tool === 'python') {
    if (IS_MAC) return 'Security keys need Python 3 with python-fido2: run "brew install python" and then "python3 -m pip install fido2".';
    if (IS_WIN) return 'Security keys need Python 3 with python-fido2: run "winget install Python.Python.3.12" and then "py -m pip install fido2".';
    return 'Security keys need Python 3 with python-fido2: run "sudo apt install python3-fido2" (or "pip3 install fido2").';
  }
  if (tool === 'fido2') {
    if (IS_WIN) return 'Security keys need python-fido2: run "py -m pip install fido2" and try again.';
    if (IS_MAC) return 'Security keys need python-fido2: run "python3 -m pip install fido2" and try again.';
    return 'Security keys need python-fido2: run "sudo apt install python3-fido2" (or "pip3 install fido2") and try again.';
  }
  return '';
}

/** Error text for a keepassxc-cli run that failed, with install steps when it isn't installed. */
function describeCliError(e) {
  if (e && e.code === 'ENOENT') return `keepassxc-cli was not found. ${installHint('keepassxc')}`;
  return null;
}

function pythonCandidates() {
  const c = [];
  if (IS_WIN) {
    c.push({ cmd: 'py', args: ['-3'] }, { cmd: 'python', args: [] }, { cmd: 'python3', args: [] });
  } else {
    c.push({ cmd: 'python3', args: [] });
    if (IS_MAC) {
      for (const p of ['/opt/homebrew/bin/python3', '/usr/local/bin/python3', '/usr/bin/python3']) c.push({ cmd: p, args: [] });
    }
  }
  return c;
}

let pythonCache = null;

/**
 * The Python to run security-key scripts with: `{ cmd, args }`. Prefers one that can import
 * fido2, so a Homebrew or python.org install with fido2 wins over the system one without it.
 */
function python() {
  if (process.env.ROBOS_PYTHON) return { cmd: process.env.ROBOS_PYTHON, args: [] };
  if (pythonCache) return pythonCache;
  let firstWorking = null;
  for (const cand of pythonCandidates()) {
    const exe = path.isAbsolute(cand.cmd) ? (isFile(cand.cmd) ? cand.cmd : null) : which(cand.cmd);
    if (!exe) continue;
    const found = { cmd: exe, args: cand.args };
    try {
      execFileSync(exe, [...cand.args, '-c', 'import fido2'], { stdio: 'ignore', timeout: 8000, windowsHide: true });
      pythonCache = found;
      return found;
    } catch (e) {
      // Exit 1 is Python's ImportError. The Microsoft Store "python" alias exits 9009 and
      // only opens the Store, so it doesn't count as a working Python.
      if (!firstWorking && e.status === 1) firstWorking = found;
    }
  }
  // Not cached, so installing fido2 later works without restarting the app.
  return firstWorking || { cmd: IS_WIN ? 'python' : 'python3', args: [] };
}

/** Error text for a failed security-key script, from its stderr or spawn error. */
function describePythonError(errText, spawnError) {
  if (spawnError && spawnError.code === 'ENOENT') return `Python 3 was not found. ${installHint('python')}`;
  const text = String(errText || '');
  if (/No module named ['"]?fido2/.test(text)) return installHint('fido2');
  return null;
}

/**
 * The time the computer started (ms since epoch, to the nearest minute). Where there is no
 * RAM-backed /dev/shm (macOS, Windows), unlock sessions record it so a restart ends them.
 */
function bootTimeMs() {
  return Math.round((Date.now() - os.uptime() * 1000) / 60000) * 60000;
}

module.exports = {
  PLATFORM,
  IS_WIN,
  IS_MAC,
  which,
  keepassxcCli,
  keepassxcCliCandidates,
  describeCliError,
  python,
  describePythonError,
  installHint,
  bootTimeMs,
};
