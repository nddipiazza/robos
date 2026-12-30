'use strict';
// Runs the build graph: writes outputs, runs specs in a sandbox, and never repeats work whose inputs have not changed.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFile } = require('node:child_process');
const { bundle, targetKey, toolchainDigest } = require('./targets');
const { graphDigest } = require('../core/store');
const { sign } = require('../core/keys');
const { writeJson, readJson, UserError } = require('../core/repo');

const cacheDir = () => process.env.KGRAPHIT_CACHE || path.join(os.homedir(), '.cache', 'robos', 'kgraphit');

/** //..., //specs:all, //specs:..., //services:pets */
function select(targets, patterns) {
  const out = new Set();
  for (const p of patterns.length ? patterns : ['//...']) {
    const group = p.match(/^\/\/([a-z]+)(?::(?:all|\*)|\/?(?::)?\.\.\.)$/)?.[1];
    const hits = [...targets.keys()].filter(l => p === '//...' || l === p || (group && l.startsWith(`//${group}:`)));
    if (!hits.length) throw new UserError(`No target matches ${p}. Targets:\n${[...targets.keys()].map(l => `  ${l}`).join('\n')}`);
    hits.forEach(h => out.add(h));
  }
  return [...out];
}

function sync(dir, files, prune) {
  let written = 0;
  for (const [rel, content] of files) {
    const file = path.join(dir, ...rel.split('/')), data = Buffer.from(content);
    if (fs.existsSync(file) && fs.readFileSync(file).equals(data)) continue;
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, data);
    written++;
  }
  if (prune && fs.existsSync(dir)) for (const rel of fs.readdirSync(dir, { recursive: true })) {
    const file = path.join(dir, rel);
    if (fs.statSync(file).isFile() && !files.has(rel.split(path.sep).join('/'))) fs.rmSync(file);
  }
  return written;
}

/** Write a runnable bundle of the app target; other targets are parts of it. */
function build(targets, labels, out) {
  const files = new Map();
  for (const l of labels) if (targets.get(l).kind !== 'test') for (const [p, c] of bundle(targets, l)) files.set(p, c);
  const whole = [...targets.values()].filter(t => t.kind === 'app').every(t => labels.includes(t.label));
  return { files: files.size, written: sync(path.join(out, 'js'), files, whole) };
}

/** The Node permission model is the sandbox: no writes, no child processes, and reads only inside the bundle. */
function sandboxed(dir, entry, args = [], extra = []) {
  const real = fs.realpathSync.native(dir);
  return [[...extra, '--permission', `--allow-fs-read=${real}`, path.join(real, entry), ...args],
    { cwd: real, env: { TZ: 'UTC', LANG: 'C', ...(process.env.SystemRoot ? { SystemRoot: process.env.SystemRoot } : {}) } }];
}

async function runSpec(targets, label, out, useCache) {
  const key = targetKey(targets, label), saved = path.join(cacheDir(), 'tests', key.slice(0, 2), `${key}.json`);
  const hit = useCache && readJson(saved, null);
  if (hit) return { label, key, cached: true, ...hit };
  const dir = path.join(out, 'sandbox', label.replace(/[^a-z0-9-]+/gi, '_'));
  fs.rmSync(dir, { recursive: true, force: true });
  sync(dir, bundle(targets, label));
  const start = process.hrtime.bigint();
  const [args, options] = sandboxed(dir, 'spec.mjs');
  const report = await new Promise(resolve => execFile(process.execPath, args, { ...options, timeout: 60_000, maxBuffer: 8 << 20 }, (error, stdout, stderr) => {
    try { resolve(JSON.parse(stdout)); } catch { resolve({ crash: (error?.killed ? 'Timed out after 60 s\n' : '') + (stderr || stdout || String(error)) }); }
  }));
  const result = { ok: !report.crash && report.scenarios.length > 0 && report.scenarios.every(s => s.ok), ms: Number((process.hrtime.bigint() - start) / 1_000_000n), ...report };
  if (result.ok) writeJson(saved, result);
  return { label, key, cached: false, ...result };
}

async function test(targets, labels, { out, cache = true, jobs = Math.max(1, Math.min(8, os.availableParallelism())), onResult = () => {} }) {
  const queue = labels.filter(l => targets.get(l).kind === 'test'), results = [];
  await Promise.all(Array.from({ length: Math.min(jobs, queue.length) }, async () => {
    while (queue.length) { const r = await runSpec(targets, queue.shift(), out, cache); results.push(r); onResult(r); }
  }));
  return results.sort((a, b) => (a.label < b.label ? -1 : 1));
}

/** Signed evidence that this exact contract passed all of its specs. */
function makeReceipt(files, results, author) {
  return sign({
    format: 1, graph: graphDigest(files), mode: 'js', toolchain: toolchainDigest(), at: new Date().toISOString(), by: author,
    specs: results.map(r => ({ label: r.label, key: r.key, scenarios: r.scenarios.length, passed: r.ok })),
  });
}

module.exports = { select, build, test, makeReceipt, sandboxed, cacheDir };
