'use strict';
// "Run from source": App Manager drives scripts/source-shortcuts/source-shortcuts.cjs in a git
// clone of RobOS, so a developer turns an app's "<App> *FS" menu entry on or off from the app
// list instead of typing the script's commands. The entries run the app straight from the
// clone: a `git pull` is picked up the next time the app is opened, with nothing to reinstall.
// The clone owns the code; App Manager only remembers which clone and runs its script.
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { execFile } = require('node:child_process');
const { ID } = require('./catalog.cjs');

const SCRIPT = 'scripts/source-shortcuts/source-shortcuts.cjs';
const isClone = dir => typeof dir === 'string' && path.isAbsolute(dir) &&
  fs.existsSync(path.join(dir, SCRIPT)) && fs.existsSync(path.join(dir, 'packages'));

/** RobOS clones (and worktrees) in the usual places: ~/source/robos*, ~/src/robos*, ~/robos … */
function detectClones(home = os.homedir()) {
  const found = [];
  for (const parent of ['source', 'src', 'code', 'workspace', 'projects', 'git', 'dev', ''].map(dir => path.join(home, dir))) {
    let names = [];
    try { names = fs.readdirSync(parent); } catch { continue; }
    for (const name of names) if (/^robos/i.test(name) && isClone(path.join(parent, name))) found.push(path.join(parent, name));
  }
  return [...new Set(found)].sort();
}

const quiet = (cmd, args, options = {}) => new Promise(resolve => execFile(cmd, args, { encoding: 'utf8', timeout: 10000, windowsHide: true, ...options },
  (error, stdout) => resolve(error ? null : String(stdout).trim())));

/**
 * The developer's Node, which the script records so first-launch `npm install` works from a
 * desktop menu. A menu-started App Manager often lacks nvm/fnm/Volta on PATH, so the login
 * shell is asked too.
 */
async function defaultFindNode({ platform = process.platform, env = process.env, home = os.homedir() } = {}) {
  const usable = file => file && fs.existsSync(file) ? file : null;
  if (platform === 'win32') return usable((await quiet('where.exe', ['node']))?.split(/\r?\n/)[0]);
  for (const dir of (env.PATH || '').split(path.delimiter)) { const file = usable(dir && path.join(dir, 'node')); if (file) return file; }
  const fromShell = await quiet(env.SHELL || '/bin/bash', ['-lic', 'command -v node']);
  const line = fromShell?.split('\n').map(text => text.trim()).reverse().find(text => text.startsWith('/'));
  if (usable(line)) return line;
  // nvm without a login-shell hook: newest installed version.
  try {
    const dir = path.join(home, '.nvm/versions/node');
    const newest = fs.readdirSync(dir).sort((a, b) => b.localeCompare(a, undefined, { numeric: true }))[0];
    if (newest) return usable(path.join(dir, newest, 'bin/node'));
  } catch {}
  return null;
}

function defaultRun(node, args, cwd) {
  const env = { ...process.env }; delete env.ELECTRON_RUN_AS_NODE;
  return new Promise((resolve, reject) => execFile(node, args, { cwd, env, encoding: 'utf8', timeout: 15 * 60000, maxBuffer: 32 * 1024 ** 2, windowsHide: true },
    (error, stdout, stderr) => {
      if (!error) return resolve(stdout);
      const detail = String(stderr || stdout || '').trim().split('\n').slice(-6).join('\n');
      reject(new Error(detail || error.message));
    }));
}

function source({ root, home = os.homedir(), platform = process.platform, run = defaultRun, findNode = defaultFindNode } = {}) {
  const file = path.join(root, 'source.json');
  let settings = {};
  try { settings = JSON.parse(fs.readFileSync(file, 'utf8')); } catch {}
  let busy = false, node = null;
  const save = () => { fs.mkdirSync(root, { recursive: true }); fs.writeFileSync(`${file}.tmp`, JSON.stringify(settings, null, 2)); fs.renameSync(`${file}.tmp`, file); };
  const clone = () => isClone(settings.clone) ? settings.clone : null;
  async function script(args) {
    const dir = clone();
    if (!dir) throw new Error('Choose your RobOS clone first');
    node ??= await findNode({ platform, home });
    if (!node) throw new Error('Running apps from source needs Node.js. Install it (or add it to PATH) and try again.');
    return run(node, [path.join(dir, SCRIPT), ...args], dir);
  }
  async function exclusive(work) {
    if (busy) throw new Error('Another from-source change is in progress');
    busy = true;
    try { return await work(); } finally { busy = false; }
  }
  /** The clone, clones found on this computer, and each app in the clone with its *FS entry state. */
  async function state() {
    const result = { clone: clone(), candidates: detectClones(home), apps: [], busy };
    if (!result.clone) return result;
    try { result.apps = JSON.parse(await script(['list', '--json'])).apps; } catch (error) { result.error = error.message; }
    return result;
  }
  function use(dir) {
    if (!isClone(dir)) throw new Error(`${dir} is not a RobOS clone (it has no ${SCRIPT})`);
    settings.clone = path.resolve(dir); save();
  }
  /** Adds (on) or removes the *FS entries of the given apps. */
  function set(ids, on) {
    if (!Array.isArray(ids) || !ids.length || !ids.every(id => typeof id === 'string' && ID.test(id))) throw new Error('Select apps from your clone');
    return exclusive(() => script([on ? 'install' : 'remove', ...ids]));
  }
  /**
   * On start: rewrite the entries that exist so renamed apps, new icons and a moved Electron
   * show up without anyone running the script.
   */
  async function refresh() {
    if (!clone()) return;
    const ids = (await state()).apps.filter(app => app.shortcut).map(app => app.id);
    if (ids.length) await exclusive(() => script(['install', ...ids]));
  }
  return { state, use, set, refresh, detectClones: () => detectClones(home) };
}

module.exports = { source, detectClones, isClone, defaultFindNode, SCRIPT };
