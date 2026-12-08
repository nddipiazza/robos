'use strict';
/**
 * Unit tests of Pass Manager's renderer helpers.
 *
 * renderer/app.js is a plain browser script, so it is run as-is in a vm context with a
 * stub window/document, and its top-level functions and constants are read from there.
 * The .kdbx engine, Quick Import All and the RobOS Pass Sync server are covered by
 * packages/pass-manager/test/.
 */
const { describe, it } = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { PACKAGES_DIR } = require('../../lib/harness');

const RENDERER_DIR = path.join(PACKAGES_DIR, 'pass-manager', 'renderer');
const APP_JS = fs.readFileSync(path.join(RENDERER_DIR, 'app.js'), 'utf8');
const INDEX_HTML = fs.readFileSync(path.join(RENDERER_DIR, 'index.html'), 'utf8');
const HTML_IDS = new Set([...INDEX_HTML.matchAll(/\bid="([^"]+)"/g)].map(m => m[1]));

/** A fake element with just enough of classList for showPanel(). */
function fakeElement(id) {
  const classes = new Set(['hidden']);
  return {
    id,
    classList: {
      toggle(cls, force) { (force ?? !classes.has(cls)) ? classes.add(cls) : classes.delete(cls); },
      contains: (cls) => classes.has(cls),
    },
  };
}

function loadRenderer() {
  const elements = new Map();
  const document = {
    getElementById(id) {
      if (!HTML_IDS.has(id)) return null;
      if (!elements.has(id)) elements.set(id, fakeElement(id));
      return elements.get(id);
    },
  };
  const ctx = vm.createContext({ window: { addEventListener() {} }, document });
  vm.runInContext(APP_JS, ctx, { filename: 'renderer/app.js' });
  // Top-level const/let live in the context's script scope, not on the global object.
  ctx.SYNC_STATES = vm.runInContext('SYNC_STATES', ctx);
  return { ctx, elements };
}

const { ctx: R, elements } = loadRenderer();

describe('pass-manager renderer: DOM wiring', () => {
  it('every element id app.js looks up exists in index.html', () => {
    const used = [...new Set([...APP_JS.matchAll(/\$\('([^']+)'\)/g)].map(m => m[1]))];
    assert.ok(used.length > 50, `found ${used.length} $('id') lookups`);
    const missing = used.filter(id => !HTML_IDS.has(id));
    assert.deepStrictEqual(missing, [], `ids missing from index.html: ${missing.join(', ')}`);
  });

  it('index.html has the setup, unlock, Import… and Sync controls', () => {
    for (const id of ['panel-setup', 'setup-dbpath', 'setup-pw', 'btn-setup-init',
      'panel-unlock', 'unlock-pw', 'btn-unlock-pw', 'btn-unlock-hw',
      'btn-import', 'panel-import', 'btn-sync', 'panel-sync', 'tree-container']) {
      assert.ok(HTML_IDS.has(id), `#${id} exists`);
    }
  });

  it('showPanel shows exactly the named panel', () => {
    for (const name of ['setup', 'unlock', 'empty', 'entry', 'form', 'dbinfo', 'import', 'sync']) {
      R.showPanel(name);
      const visible = [...elements.values()]
        .filter(e => e.id.startsWith('panel-') && !e.classList.contains('hidden'))
        .map(e => e.id);
      assert.deepStrictEqual(visible, [`panel-${name}`]);
    }
    // Every panel showPanel toggles is a real element.
    assert.strictEqual([...elements.keys()].filter(id => id.startsWith('panel-')).length, 8);
  });
});

describe('pass-manager renderer: helpers', () => {
  it('esc escapes HTML and treats null/undefined as empty', () => {
    assert.strictEqual(R.esc('<b>"a" & b</b>'), '&lt;b&gt;"a" &amp; b&lt;/b&gt;');
    assert.strictEqual(R.esc(null), '');
    assert.strictEqual(R.esc(undefined), '');
    assert.strictEqual(R.esc(42), '42');
  });

  it('flattenTree lists entries depth-first and drops groups', () => {
    const tree = [
      { type: 'entry', name: 'wifi-home', path: 'wifi-home' },
      { type: 'dir', name: 'work', path: 'work', children: [
        { type: 'dir', name: 'cloud', path: 'work/cloud', children: [
          { type: 'entry', name: 'aws-prod', path: 'work/cloud/aws-prod' },
        ] },
        { type: 'entry', name: 'github-token', path: 'work/github-token' },
      ] },
      { type: 'dir', name: 'empty', path: 'empty', children: [] },
    ];
    assert.deepStrictEqual(Array.from(R.flattenTree(tree), e => e.path), ['wifi-home', 'work/cloud/aws-prod', 'work/github-token']);
    assert.deepStrictEqual(Array.from(R.flattenTree([])), []);
  });

  it('fmtBytes picks B, KB or MB', () => {
    assert.strictEqual(R.fmtBytes(0), '0 B');
    assert.strictEqual(R.fmtBytes(undefined), '0 B');
    assert.strictEqual(R.fmtBytes(512), '512 B');
    assert.strictEqual(R.fmtBytes(1536), '1.5 KB');
    assert.strictEqual(R.fmtBytes(3 * 1024 * 1024), '3.0 MB');
  });

  it('fmtTime returns "" for missing or invalid timestamps', () => {
    assert.strictEqual(R.fmtTime(''), '');
    assert.strictEqual(R.fmtTime(null), '');
    assert.strictEqual(R.fmtTime('not a date'), '');
    const iso = '2026-01-02T03:04:05.000Z';
    assert.strictEqual(R.fmtTime(iso), new Date(iso).toLocaleString());
  });
});

describe('pass-manager renderer: RobOS Server sync messages', () => {
  it('SYNC_STATES gives a label, pill class and header dot for every sync state', () => {
    const states = ['in-sync', 'local-ahead', 'remote-ahead', 'diverged', 'local-missing', 'remote-missing', 'unreachable', 'unlinked'];
    assert.deepStrictEqual(Object.keys(R.SYNC_STATES).sort(), [...states].sort());
    for (const [state, [label, pill, dot]] of Object.entries(R.SYNC_STATES)) {
      assert.ok(label, `${state} has a label`);
      assert.match(pill, /^pill-(ok|info|warn|bad)$/, `${state} pill class`);
      assert.ok(['', 'ok', 'warn', 'bad'].includes(dot), `${state} dot class`);
    }
    assert.strictEqual(R.SYNC_STATES['in-sync'][2], 'ok');
    assert.strictEqual(R.SYNC_STATES.unreachable[2], 'bad');
  });

  it('describeSyncResult describes each sync action', () => {
    const vault = { name: 'Family', revision: 7 };
    assert.strictEqual(R.describeSyncResult({ action: 'published', vault }), '✓ Published as "Family" (revision 7).');
    assert.strictEqual(R.describeSyncResult({ action: 'uploaded', vault }), '✓ Uploaded your changes as revision 7.');
    assert.strictEqual(R.describeSyncResult({ action: 'downloaded', vault }), '✓ Downloaded revision 7 from the server.');
    assert.strictEqual(R.describeSyncResult({ action: 'up-to-date', vault }), '✓ Already up to date.');
    assert.strictEqual(
      R.describeSyncResult({ action: 'restored', vault, restoredRevision: 3, backupPath: '/tmp/x.kdbx.bak' }),
      '✓ Restored revision 3; it is now server revision 7. Previous local copy: /tmp/x.kdbx.bak');
    assert.match(R.describeSyncResult({ action: 'restored', vault, restoredRevision: 3 }), /Previous local copy: none$/);
    assert.strictEqual(R.describeSyncResult({ action: 'something-new' }), '✓ Done.');
  });

  it('describeSyncResult counts the changes of every merge', () => {
    const res = {
      action: 'merged',
      vault: { revision: 9 },
      merges: [{ changes: [{}, {}] }, { changes: [{}] }],
    };
    assert.strictEqual(R.describeSyncResult(res), '✓ Merged 3 change(s) from the server with yours and uploaded revision 9.');
    assert.match(R.describeSyncResult({ action: 'merged', vault: { revision: 9 } }), /Merged 0 change/);
  });
});
