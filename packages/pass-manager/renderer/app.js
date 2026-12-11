'use strict';

let allEntries = [];
let lastTree = [];
let selectedPath = null;

// Sidebar list view state (persisted between launches).
const LIST_PREFS_KEY = 'robos-pass-manager:list-view';
const SORT_DEFAULT_DIR = { created: 'desc', modified: 'desc', name: 'asc', group: 'asc', username: 'asc', url: 'asc' };
const listPrefs = Object.assign(
  { view: 'list', sort: 'created', dir: 'desc', group: '' },
  (() => { try { return JSON.parse(localStorage.getItem(LIST_PREFS_KEY) || '{}'); } catch { return {}; } })()
);
function saveListPrefs() {
  try { localStorage.setItem(LIST_PREFS_KEY, JSON.stringify(listPrefs)); } catch {}
}
let currentEntry = null;
let vaultStatus = null;

function $(id) {
  return document.getElementById(id);
}

function esc(s) {
  return String(s == null ? '' : s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

window.addEventListener('DOMContentLoaded', async () => {
  $('btn-refresh').addEventListener('click', loadEntries);
  $('btn-add').addEventListener('click', openAddForm);
  $('btn-db-info').addEventListener('click', openDbInfoPanel);
  $('search').addEventListener('input', onSearch);
  initListControls();
  $('btn-lock').addEventListener('click', doLock);
  $('btn-import').addEventListener('click', openImportPanel);
  $('btn-sync').addEventListener('click', openSyncPanel);
  initImportPanel();
  initSyncPanel();

  // Open / Create .kdbx archive buttons
  $('btn-open-kdbx').addEventListener('click', async () => {
    const res = await window.api.chooseKdbxFile({ mode: 'open' });
    if (res && res.ok) {
      selectedPath = null;
      await loadEntries();
    }
  });

  $('btn-new-kdbx').addEventListener('click', async () => {
    const res = await window.api.chooseKdbxFile({ mode: 'create' });
    if (res && res.ok) {
      $('setup-dbpath').value = res.dbPath;
      showPanel('setup');
    } else {
      showPanel('setup');
    }
  });

  // Entry actions
  $('btn-copy-user').addEventListener('click', copyUsername);
  $('btn-copy-pw').addEventListener('click', copyPassword);
  $('btn-toggle-pw').addEventListener('click', () => {
    const input = $('pw-display');
    input.type = input.type === 'password' ? 'text' : 'password';
  });
  $('btn-edit').addEventListener('click', openEditForm);
  $('btn-delete').addEventListener('click', deleteEntry);

  // Add/Edit form actions
  $('btn-gen-inline').addEventListener('click', generateInlinePassword);
  $('btn-toggle-form-pw').addEventListener('click', () => {
    const inp = $('form-pw');
    inp.type = inp.type === 'password' ? 'text' : 'password';
  });
  $('btn-form-save').addEventListener('click', saveForm);
  $('btn-form-cancel').addEventListener('click', cancelForm);

  // Setup .kdbx form
  $('setup-enroll-hw').addEventListener('change', updateSetupHwFields);
  document.querySelectorAll('input[name="setup-hw-mode"]').forEach((r) => {
    r.addEventListener('change', updateSetupHwFields);
  });
  $('btn-setup-init').addEventListener('click', doInitStore);

  // Unlock .kdbx actions (Physical Key & Password)
  $('btn-unlock-hw').addEventListener('click', doUnlockHardwareKey);
  $('unlock-touch-disc').addEventListener('click', doUnlockHardwareKey);
  $('btn-unlock-pw').addEventListener('click', doUnlockPassword);
  $('unlock-pw').addEventListener('keydown', (e) => {
    if (e.key === 'Enter') doUnlockPassword();
  });

  // Bind Physical Key to existing .kdbx
  $('btn-bind-hw-now').addEventListener('click', doBindHardwareKeyNow);

  window.api.onTouchStatus((st) => {
    const banner = $('touch-banner');
    const txt = $('touch-banner-text');
    const disc = $('unlock-touch-disc');
    if (st.state === 'waiting-touch') {
      banner.classList.remove('hidden');
      txt.textContent = st.message || 'Touch the flashing gold contact on your YubiKey now...';
      if (disc) disc.classList.add('waiting');
    } else {
      if (disc) disc.classList.remove('waiting');
      setTimeout(() => banner.classList.add('hidden'), 1000);
    }
  });

  initResizer();
  await loadEntries();
  refreshSyncDot();
});

function updateSetupHwFields() {
  const enroll = $('setup-enroll-hw').checked;
  $('setup-hw-modes').classList.toggle('hidden', !enroll);
  const mode = document.querySelector('input[name="setup-hw-mode"]:checked')?.value || 'either';
  const pwWrap = $('setup-pw-fields');
  pwWrap.classList.toggle('hidden', enroll && mode === 'hw-only');
}

function initResizer() {
  const resizer = $('panel-resizer');
  const panel = $('sidebar');
  if (!resizer || !panel) return;
  let startX, startW;
  resizer.addEventListener('mousedown', (e) => {
    startX = e.clientX;
    startW = panel.getBoundingClientRect().width;
    resizer.classList.add('dragging');
    document.body.style.cursor = 'col-resize';
    const onMove = (ev) => {
      const w = Math.max(170, Math.min(420, startW + ev.clientX - startX));
      panel.style.width = w + 'px';
    };
    const onUp = () => {
      resizer.classList.remove('dragging');
      document.body.style.cursor = '';
      document.removeEventListener('mousemove', onMove);
      document.removeEventListener('mouseup', onUp);
    };
    document.addEventListener('mousemove', onMove);
    document.addEventListener('mouseup', onUp);
  });
}

function updateHeaderStatus(st) {
  if (!st) return;
  vaultStatus = st;
  $('active-kdbx-pill').textContent = st.dbFileName || 'robos-passwords.kdbx';
  $('active-kdbx-pill').title = st.dbPath || '';
  $('setup-dbpath').value = st.dbPath || '';
  $('unlock-db-path').textContent = st.dbPath || '';

  const lockBtn = $('btn-lock');
  const unlockedNow = st.initialized && !st.locked;
  lockBtn.classList.toggle('hidden', !unlockedNow);
  $('btn-import').classList.toggle('hidden', !unlockedNow);
}

async function loadEntries() {
  const st = await window.api.getVaultStatus();
  updateHeaderStatus(st);

  if (!st.initialized) {
    $('list-controls').classList.add('hidden');
    $('tree-container').innerHTML = '<div style="padding:10px;color:#8b949e;font-size:12px;">Create or open a .kdbx archive to begin.</div>';
    showPanel('setup');
    return;
  }

  if (st.locked) {
    $('list-controls').classList.add('hidden');
    $('tree-container').innerHTML = '<div style="padding:10px;color:#8b949e;font-size:12px;">🔒 Keystore locked. Touch your YubiKey or enter Master Password to unlock.</div>';
    renderUnlockPanel(st);
    showPanel('unlock');
    return;
  }

  const res = await window.api.listEntries();
  if (!res.ok) {
    $('tree-container').innerHTML = `<div style="padding:12px;color:#f85149;font-size:12px">${esc(res.error)}</div>`;
    return;
  }

  setEntriesFromResult(res);
  renderEntries();
  if (selectedPath) {
    await selectEntry(selectedPath);
  } else {
    showPanel('empty');
  }
}

function renderUnlockPanel(st) {
  $('unlock-error').classList.add('hidden');
  const hwTitle = $('unlock-hw-title');
  const hwDesc = $('unlock-hw-desc');
  const hwBtn = $('btn-unlock-hw');

  if (st.fido2Enrolled) {
    const b = st.fido2Binding || {};
    hwTitle.innerHTML = `Physical Key Bound: <strong>${esc(b.deviceName || 'YubiKey FIDO2')}</strong>`;
    hwDesc.textContent = b.requireBoth2FA
      ? '2FA Mode: Enter your Master Password below, then click to touch your YubiKey.'
      : '1-Touch Unlock: Click the button below and touch the flashing gold disc on your YubiKey.';
    hwBtn.disabled = false;
  } else {
    hwTitle.textContent = st.hardwareKeyConnected
      ? `${st.hardwareKeyName} Connected (Not Yet Bound to This .kdbx)`
      : 'No Physical Security Key Bound Yet';
    hwDesc.textContent = 'Unlock with your Master Password below, then click the ⚙ icon to bind your YubiKey for 1-touch unlock.';
    hwBtn.disabled = false;
  }
}

async function doUnlockHardwareKey() {
  const errEl = $('unlock-error');
  errEl.classList.add('hidden');
  const masterPassword = $('unlock-pw').value;
  const pin = $('unlock-pin').value;

  const btn = $('btn-unlock-hw');
  btn.disabled = true;
  btn.textContent = '👆 Touch Your YubiKey Now…';

  const res = await window.api.unlockWithHardwareKey({ masterPassword, pin });
  $('touch-banner').classList.add('hidden');
  btn.disabled = false;
  btn.textContent = '👆 Touch YubiKey to Unlock Keystore';

  if (res.ok) {
    $('unlock-pw').value = '';
    await loadEntries();
  } else {
    errEl.textContent = res.error || 'Hardware key unlock failed.';
    errEl.classList.remove('hidden');
  }
}

async function doUnlockPassword() {
  const errEl = $('unlock-error');
  errEl.classList.add('hidden');
  const masterPassword = $('unlock-pw').value;
  if (!masterPassword) {
    errEl.textContent = 'Enter your Master Password, or click "Touch YubiKey to Unlock Keystore".';
    errEl.classList.remove('hidden');
    return;
  }
  const btn = $('btn-unlock-pw');
  btn.disabled = true;
  btn.textContent = 'Unlocking…';
  const res = await window.api.unlockWithPassword({ masterPassword });
  btn.disabled = false;
  btn.textContent = '🔓 Unlock with Password';

  if (res.ok) {
    $('unlock-pw').value = '';
    await loadEntries();
  } else {
    errEl.textContent = res.error || 'Failed to unlock keystore.';
    errEl.classList.remove('hidden');
  }
}

async function doLock() {
  await window.api.lockStore();
  selectedPath = null;
  currentEntry = null;
  $('pw-display').value = '';
  $('pw-display').type = 'password';
  $('meta-display').textContent = '';
  await loadEntries();
}

function flattenTree(nodes, result = []) {
  for (const n of nodes) {
    if (n.type === 'entry') result.push(n);
    if (n.children) flattenTree(n.children, result);
  }
  return result;
}

function renderTree(nodes, container = null) {
  const root = container || $('tree-container');
  root.innerHTML = '';
  if (!container && (!nodes || nodes.length === 0)) {
    root.innerHTML = '<div style="padding:10px;color:#8b949e;font-size:12px;">No entries yet. Click + to add one.</div>';
    return;
  }
  for (const node of nodes) {
    if (node.type === 'dir') {
      const div = document.createElement('div');
      div.className = 'tree-dir';
      const label = document.createElement('div');
      label.className = 'tree-dir-label open';
      label.innerHTML = `<span class="dir-arrow">▶</span><span>📁 ${esc(node.name)}</span>`;
      const childWrap = document.createElement('div');
      childWrap.className = 'tree-dir-children';
      label.addEventListener('click', () => {
        label.classList.toggle('open');
        childWrap.classList.toggle('hidden');
      });
      renderTree(node.children, childWrap);
      div.appendChild(label);
      div.appendChild(childWrap);
      root.appendChild(div);
    } else {
      const item = document.createElement('div');
      item.className = 'tree-entry' + (node.path === selectedPath ? ' active' : '');
      item.dataset.path = node.path;
      item.innerHTML = `🔑 ${esc(node.name)}`;
      const meta = allEntries.find(en => en.path === node.path);
      if (meta && meta.created) item.title = `Added ${fmtTime(meta.created)}`;
      item.addEventListener('click', () => selectEntry(node.path));
      root.appendChild(item);
    }
  }
}

function onSearch() {
  renderEntries();
}

/** Keep the flat item list (with created / modified times) and the group tree from listEntries. */
function setEntriesFromResult(res) {
  lastTree = res.tree || [];
  const flat = flattenTree(lastTree);
  const byPath = new Map((res.items || []).map(it => [it.path, it]));
  allEntries = flat.map(n => {
    const it = byPath.get(n.path) || {};
    const slash = n.path.lastIndexOf('/');
    return {
      path: n.path,
      name: n.name,
      group: slash >= 0 ? n.path.slice(0, slash) : '',
      username: it.username || '',
      url: it.url || '',
      created: it.created || null,
      modified: it.modified || null,
    };
  });
  refreshGroupFilter();
}

function allGroups() {
  const groups = new Set();
  const walk = nodes => {
    for (const n of nodes || []) {
      if (n.type === 'dir') { groups.add(n.path); walk(n.children); }
    }
  };
  walk(lastTree);
  for (const en of allEntries) if (en.group) groups.add(en.group);
  return [...groups].sort((a, b) => a.localeCompare(b, undefined, { sensitivity: 'base', numeric: true }));
}

function refreshGroupFilter() {
  const sel = $('list-group');
  const groups = allGroups();
  if (listPrefs.group && listPrefs.group !== '/' && !groups.includes(listPrefs.group)) listPrefs.group = '';
  sel.innerHTML = '';
  sel.appendChild(el('option', { value: '' }, ['All groups']));
  if (allEntries.some(en => !en.group)) sel.appendChild(el('option', { value: '/' }, ['(Top level)']));
  for (const g of groups) {
    const depth = g.split('/').length - 1;
    sel.appendChild(el('option', { value: g }, ['  '.repeat(depth) + g.split('/').pop()]));
  }
  sel.value = listPrefs.group || '';
}

function initListControls() {
  $('btn-view-list').addEventListener('click', () => setView('list'));
  $('btn-view-tree').addEventListener('click', () => setView('tree'));
  $('list-sort').addEventListener('change', e => {
    listPrefs.sort = e.target.value;
    listPrefs.dir = SORT_DEFAULT_DIR[listPrefs.sort] || 'asc';
    saveListPrefs();
    renderEntries();
  });
  $('btn-sort-dir').addEventListener('click', () => {
    listPrefs.dir = listPrefs.dir === 'asc' ? 'desc' : 'asc';
    saveListPrefs();
    renderEntries();
  });
  $('list-group').addEventListener('change', e => {
    listPrefs.group = e.target.value;
    saveListPrefs();
    renderEntries();
  });
  if (!SORT_DEFAULT_DIR[listPrefs.sort]) listPrefs.sort = 'created';
  if (!['asc', 'desc'].includes(listPrefs.dir)) listPrefs.dir = SORT_DEFAULT_DIR[listPrefs.sort];
  if (!['list', 'tree'].includes(listPrefs.view)) listPrefs.view = 'list';
  syncListControls();
}

function setView(view) {
  listPrefs.view = view;
  saveListPrefs();
  renderEntries();
}

function syncListControls() {
  const isList = listPrefs.view === 'list';
  $('btn-view-list').classList.toggle('active', isList);
  $('btn-view-tree').classList.toggle('active', !isList);
  $('list-controls').classList.toggle('hidden', !isList);
  $('list-sort').value = listPrefs.sort;
  $('list-group').value = listPrefs.group || '';
  const asc = listPrefs.dir === 'asc';
  const dateSort = listPrefs.sort === 'created' || listPrefs.sort === 'modified';
  $('btn-sort-dir').textContent = asc ? '↑' : '↓';
  $('btn-sort-dir').title = dateSort
    ? (asc ? 'Oldest first (click for newest first)' : 'Newest first (click for oldest first)')
    : (asc ? 'A → Z (click for Z → A)' : 'Z → A (click for A → Z)');
}

const collator = new Intl.Collator(undefined, { sensitivity: 'base', numeric: true });

function compareEntries(a, b, key, dir) {
  const sign = dir === 'asc' ? 1 : -1;
  let r = 0;
  if (key === 'created' || key === 'modified') {
    const ta = a[key] ? Date.parse(a[key]) : NaN;
    const tb = b[key] ? Date.parse(b[key]) : NaN;
    // Entries without a timestamp always go last, whichever way the list is sorted.
    if (Number.isNaN(ta) && !Number.isNaN(tb)) return 1;
    if (!Number.isNaN(ta) && Number.isNaN(tb)) return -1;
    if (!Number.isNaN(ta) && !Number.isNaN(tb)) r = (ta - tb) * sign;
  } else {
    const va = String(a[key] || '');
    const vb = String(b[key] || '');
    // Blank usernames / URLs sink to the bottom (top-level entries still lead a group sort).
    if (key !== 'group' && !va && vb) return 1;
    if (key !== 'group' && va && !vb) return -1;
    r = collator.compare(va, vb) * sign;
  }
  if (r) return r;
  return collator.compare(a.group, b.group) || collator.compare(a.name, b.name);
}

/** Entries that match the search box and the group filter, in the chosen sort order. */
function visibleEntries() {
  const q = $('search').value.toLowerCase().trim();
  const g = listPrefs.group;
  let list = allEntries.filter(en => {
    if (g === '/' && en.group) return false;
    if (g && g !== '/' && en.group !== g && !en.group.startsWith(g + '/')) return false;
    if (!q) return true;
    return [en.path, en.username, en.url].some(v => String(v || '').toLowerCase().includes(q));
  });
  list = list.slice().sort((a, b) => compareEntries(a, b, listPrefs.sort, listPrefs.dir));
  return list;
}

function fmtRelative(iso) {
  if (!iso) return '';
  const t = Date.parse(iso);
  if (Number.isNaN(t)) return '';
  const s = Math.round((Date.now() - t) / 1000);
  if (s < 60) return 'just now';
  const m = Math.round(s / 60);
  if (m < 60) return `${m}m ago`;
  const h = Math.round(m / 60);
  if (h < 24) return `${h}h ago`;
  const d = Math.round(h / 24);
  if (d < 30) return `${d}d ago`;
  return new Date(t).toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
}

function renderEntries() {
  syncListControls();
  const root = $('tree-container');
  const q = $('search').value.trim();
  if (listPrefs.view === 'tree' && !q) {
    $('list-count').textContent = '';
    renderTree(lastTree);
    return;
  }
  if (listPrefs.view === 'tree') {
    // Searching in tree view: flat matches, as before.
    root.innerHTML = '';
    for (const en of visibleEntries()) {
      const item = document.createElement('div');
      item.className = 'tree-entry' + (en.path === selectedPath ? ' active' : '');
      item.dataset.path = en.path;
      item.innerHTML = `🔑 ${esc(en.path)}`;
      item.addEventListener('click', () => selectEntry(en.path));
      root.appendChild(item);
    }
    return;
  }
  renderList(visibleEntries());
}

function renderList(list) {
  const root = $('tree-container');
  root.innerHTML = '';
  const total = allEntries.length;
  $('list-count').textContent = list.length === total
    ? `${total} ${total === 1 ? 'entry' : 'entries'}`
    : `${list.length} of ${total} entries`;
  if (!total) {
    root.innerHTML = '<div style="padding:10px;color:#8b949e;font-size:12px;">No entries yet. Click + to add one.</div>';
    return;
  }
  if (!list.length) {
    root.innerHTML = '<div style="padding:10px;color:#8b949e;font-size:12px;">No entries match.</div>';
    return;
  }
  const dateKey = listPrefs.sort === 'modified' ? 'modified' : 'created';
  const dateWord = dateKey === 'modified' ? 'Modified' : 'Added';
  const showGroupHeadings = listPrefs.sort === 'group';
  let lastGroup = null;
  for (const en of list) {
    if (showGroupHeadings && en.group !== lastGroup) {
      lastGroup = en.group;
      root.appendChild(el('div', { class: 'list-group-heading' }, [`📁 ${en.group || '(Top level)'}`]));
    }
    const subParts = [];
    if (!showGroupHeadings && en.group) subParts.push(`📁 ${en.group}`);
    if (listPrefs.sort === 'url' && en.url) subParts.push(en.url);
    else if (en.username) subParts.push(en.username);
    const row = el('div', {
      class: 'entry-row' + (en.path === selectedPath ? ' active' : ''),
      title: [
        en.path,
        en.username && `User: ${en.username}`,
        en.url && `URL: ${en.url}`,
        en.created && `Added: ${fmtTime(en.created)}`,
        en.modified && `Modified: ${fmtTime(en.modified)}`,
      ].filter(Boolean).join('\n'),
    }, [
      el('div', { class: 'entry-row-main' }, [
        el('div', { class: 'entry-row-name' }, [`🔑 ${en.name}`]),
        subParts.length ? el('div', { class: 'entry-row-sub' }, [subParts.join(' · ')]) : null,
      ].filter(Boolean)),
      el('div', { class: 'entry-row-date', title: `${dateWord} ${fmtTime(en[dateKey])}` }, [fmtRelative(en[dateKey])]),
    ]);
    row.dataset.path = en.path;
    row.addEventListener('click', () => selectEntry(en.path));
    root.appendChild(row);
  }
}

async function selectEntry(entryPath) {
  selectedPath = entryPath;
  document.querySelectorAll('.tree-entry, .entry-row').forEach(el =>
    el.classList.toggle('active', el.dataset.path === entryPath)
  );

  showPanel('entry');
  $('entry-path').textContent = entryPath;
  $('entry-uuid').textContent = '';
  $('user-display').value = '';
  $('url-display').value = '';
  $('pw-display').value = '';
  $('pw-display').type = 'password';
  $('meta-display').textContent = '';

  const res = await window.api.getEntry(entryPath);
  if (res.ok) {
    currentEntry = res;
    $('entry-uuid').textContent = res.uuid ? `UUID: ${res.uuid}` : '';
    $('user-display').value = res.username || '';
    $('url-display').value = res.url || '';
    $('pw-display').value = res.password || '';
    $('meta-display').textContent = res.notes || '';
  } else {
    $('meta-display').textContent = 'Error: ' + res.error;
  }
}

async function copyUsername() {
  if (!currentEntry || !currentEntry.username) return;
  await window.api.copyText(currentEntry.username);
  const btn = $('btn-copy-user');
  btn.textContent = '✓ Copied!';
  setTimeout(() => { btn.textContent = '👤 Copy User'; }, 1600);
}

async function copyPassword() {
  if (!selectedPath) return;
  const res = await window.api.copyEntry(selectedPath);
  const btn = $('btn-copy-pw');
  if (res.ok) {
    btn.textContent = '✓ Copied!';
    setTimeout(() => { btn.textContent = '📋 Copy Password'; }, 1600);
  }
}

async function deleteEntry() {
  if (!selectedPath) return;
  if (!confirm(`Delete "${selectedPath}" from the .kdbx archive?`)) return;
  const res = await window.api.deleteEntry(selectedPath);
  if (res.ok) {
    selectedPath = null;
    currentEntry = null;
    await loadEntries();
  }
}

function openAddForm() {
  $('form-title').textContent = 'New KeePassXC Entry';
  $('form-path').value = '';
  $('form-path').readOnly = false;
  $('form-username').value = '';
  $('form-url').value = '';
  $('form-pw').value = '';
  $('form-pw2').value = '';
  $('form-notes').value = '';
  $('form-entropy').textContent = '';
  $('form-error').classList.add('hidden');
  showPanel('form');
}

function openEditForm() {
  if (!selectedPath || !currentEntry) return;
  $('form-title').textContent = `Edit Entry: ${selectedPath}`;
  $('form-path').value = selectedPath;
  $('form-path').readOnly = true;
  $('form-username').value = currentEntry.username || '';
  $('form-url').value = currentEntry.url || '';
  $('form-pw').value = currentEntry.password || '';
  $('form-pw2').value = currentEntry.password || '';
  $('form-notes').value = currentEntry.notes || '';
  $('form-entropy').textContent = '';
  $('form-error').classList.add('hidden');
  showPanel('form');
}

async function generateInlinePassword() {
  const len = parseInt($('form-gen-len').value, 10) || 32;
  const res = await window.api.generatePassword({ length: len });
  if (res.ok) {
    $('form-pw').value = res.password;
    $('form-pw2').value = res.password;
    $('form-entropy').textContent = res.estimate || `Generated ${len}-character high-entropy secret`;
  }
}

async function saveForm() {
  const entryPath = $('form-path').value.trim();
  const username = $('form-username').value.trim();
  const url = $('form-url').value.trim();
  const password = $('form-pw').value;
  const password2 = $('form-pw2').value;
  const notes = $('form-notes').value;
  const errEl = $('form-error');

  errEl.classList.add('hidden');
  if (!entryPath) {
    errEl.textContent = 'Group/Entry path is required (e.g. work/github).';
    errEl.classList.remove('hidden');
    return;
  }
  if (!password) {
    errEl.textContent = 'Password is required (click "Generate Password" to create one).';
    errEl.classList.remove('hidden');
    return;
  }
  if (password !== password2) {
    errEl.textContent = 'Passwords do not match.';
    errEl.classList.remove('hidden');
    return;
  }

  const btn = $('btn-form-save');
  btn.disabled = true;
  btn.textContent = 'Saving to .kdbx…';

  const res = await window.api.saveEntry({
    entryPath,
    username,
    password,
    url,
    notes,
  });

  btn.disabled = false;
  btn.textContent = '💾 Save to .kdbx';

  if (res.ok) {
    selectedPath = res.entryPath;
    await loadEntries();
  } else {
    errEl.textContent = res.error || 'Failed to save entry.';
    errEl.classList.remove('hidden');
  }
}

function cancelForm() {
  if (selectedPath) showPanel('entry');
  else showPanel('empty');
}

async function doInitStore() {
  const dbPath = $('setup-dbpath').value.trim();
  const enrollHw = $('setup-enroll-hw').checked;
  const hwMode = document.querySelector('input[name="setup-hw-mode"]:checked')?.value || 'either';
  const hardwareOnly = enrollHw && hwMode === 'hw-only';
  const requireBoth2FA = enrollHw && hwMode === '2fa';
  const pw = $('setup-pw').value;
  const pw2 = $('setup-pw2').value;
  const errEl = $('setup-error');
  const progress = $('setup-progress');

  errEl.classList.add('hidden');
  if (!hardwareOnly) {
    if (!pw) {
      errEl.textContent = 'Master Password is required (or select "Physical YubiKey Touch ONLY").';
      errEl.classList.remove('hidden');
      return;
    }
    if (pw !== pw2) {
      errEl.textContent = 'Master Passwords do not match.';
      errEl.classList.remove('hidden');
      return;
    }
  }

  const btn = $('btn-setup-init');
  btn.disabled = true;
  progress.classList.remove('hidden');
  progress.textContent = enrollHw
    ? '👆 Touch your flashing YubiKey (2 touches) to enroll FIDO2 hmac-secret and create the .kdbx archive…'
    : '⏳ Creating KeePassXC .kdbx archive…';

  const res = await window.api.initStore({
    dbPath,
    masterPassword: pw,
    enrollHardwareKey: enrollHw,
    hardwareOnly,
    requireBoth2FA,
  });

  btn.disabled = false;
  progress.classList.add('hidden');
  $('touch-banner').classList.add('hidden');

  if (res.ok) {
    await loadEntries();
  } else {
    errEl.textContent = res.error || 'Failed to initialize .kdbx keystore.';
    errEl.classList.remove('hidden');
  }
}

async function openDbInfoPanel() {
  const st = await window.api.getVaultStatus();
  updateHeaderStatus(st);
  if (!st.initialized) {
    showPanel('setup');
    return;
  }
  if (st.locked) {
    showPanel('unlock');
    return;
  }
  showPanel('dbinfo');
  const pre = $('dbinfo-pre');
  pre.textContent = 'Loading keepassxc-cli db-info…';
  const infoRes = await window.api.getDbInfo();
  const fidoDesc = st.fido2Enrolled
    ? `\nPhysical Key Binding: ENROLLED (${st.fido2Binding.deviceName}, RP=${st.fido2Binding.rpId}, 2FA=${st.fido2Binding.requireBoth2FA})`
    : '\nPhysical Key Binding: Not yet bound to a YubiKey';
  pre.textContent = (infoRes.ok ? infoRes.raw : infoRes.error) + fidoDesc;
}

async function doBindHardwareKeyNow() {
  const statusEl = $('bind-status');
  statusEl.classList.remove('hidden');
  statusEl.textContent = '👆 Touch your flashing YubiKey (Step 1/2, then Step 2/2) to bind this .kdbx keystore…';
  const requireBoth2FA = $('bind-2fa').checked;
  const res = await window.api.enrollHardwareKey({ requireBoth2FA });
  $('touch-banner').classList.add('hidden');
  if (res.ok) {
    statusEl.textContent = '✓ Physical YubiKey bound! You can now unlock this .kdbx archive with a single touch.';
    await openDbInfoPanel();
  } else {
    statusEl.textContent = '✗ ' + (res.error || 'Binding failed');
  }
}

function showPanel(name) {
  ['empty', 'unlock', 'setup', 'entry', 'form', 'dbinfo', 'sync'].forEach((p) => {
    const el = $(`panel-${p}`);
    if (el) el.classList.toggle('hidden', p !== name);
  });
  // A locked or missing vault can't take an import, so drop the popup if it is open.
  if ((name === 'unlock' || name === 'setup') && isImportModalOpen()) closeImportModal();
}

// ── Shared helpers ──────────────────────────────────────────────────────────

function fmtBytes(n) {
  if (!n) return '0 B';
  if (n < 1024) return `${n} B`;
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
  return `${(n / 1024 / 1024).toFixed(1)} MB`;
}

function fmtTime(iso) {
  if (!iso) return '';
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? '' : d.toLocaleString();
}

function el(tag, attrs = {}, children = []) {
  const node = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (k === 'class') node.className = v;
    else if (k === 'text') node.textContent = v;
    else if (k === 'onclick') node.addEventListener('click', v);
    else node.setAttribute(k, v);
  }
  for (const c of [].concat(children)) if (c) node.appendChild(typeof c === 'string' ? document.createTextNode(c) : c);
  return node;
}

function setMsg(id, text, kind = '') {
  const node = $(id);
  node.textContent = text || '';
  node.className = `sync-msg${kind ? ' ' + kind : ''}`;
  node.classList.toggle('hidden', !text);
}

/** Re-read the entry tree without leaving the current panel (after an import or sync). */
async function refreshTree() {
  const res = await window.api.listEntries();
  if (res && res.ok && !res.locked) {
    setEntriesFromResult(res);
    renderEntries();
  }
}

// ── Quick Import All from another .kdbx ─────────────────────────────────────

let importSource = '';
let importKeyFile = '';

function initImportPanel() {
  $('btn-import-browse').addEventListener('click', async () => {
    const res = await window.api.chooseImportSource();
    if (res && res.ok) {
      setImportSource(res.sourcePath);
      if (!res.isKdbx) showImportError('That file is not a KeePass 2.x / KeePassXC (.kdbx) database.');
      else $('import-src-pw').focus();
    }
  });
  $('btn-import-keyfile').addEventListener('click', async () => {
    const res = await window.api.chooseImportKeyFile();
    if (res && res.ok) setImportKeyFile(res.keyFile);
  });
  $('btn-import-keyfile-clear').addEventListener('click', () => setImportKeyFile(''));
  $('import-same-pw').addEventListener('change', () => {
    $('import-pw-row').classList.toggle('hidden', $('import-same-pw').checked);
  });
  $('import-src-pw').addEventListener('keydown', (e) => { if (e.key === 'Enter') runImport(false); });
  $('btn-import-preview').addEventListener('click', () => runImport(true));
  $('btn-import-run').addEventListener('click', () => runImport(false));

  // The import screen is a popup over the app: close it with ✕, Close, Esc or a click outside it.
  $('btn-import-close-x').addEventListener('click', closeImportModal);
  $('btn-import-close').addEventListener('click', closeImportModal);
  $('import-modal').addEventListener('mousedown', (e) => {
    if (e.target === $('import-modal')) closeImportModal();
  });
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && isImportModalOpen()) {
      e.preventDefault();
      closeImportModal();
    }
  });
}

function isImportModalOpen() {
  return !$('import-modal').classList.contains('hidden');
}

function closeImportModal() {
  $('import-modal').classList.add('hidden');
  $('import-src-pw').value = '';
}

function showImportError(text) {
  const e = $('import-error');
  e.textContent = text || '';
  e.classList.toggle('hidden', !text);
}

function setImportSource(p) {
  importSource = p || '';
  const box = $('import-source-path');
  box.textContent = importSource || 'No database selected';
  box.title = importSource;
  $('btn-import-preview').disabled = !importSource;
  $('btn-import-run').disabled = !importSource;
  document.querySelectorAll('.candidate-row').forEach((r) => r.classList.toggle('selected', r.dataset.path === importSource));
  showImportError('');
  $('import-result').classList.add('hidden');
}

function setImportKeyFile(p) {
  importKeyFile = p || '';
  $('import-keyfile').textContent = importKeyFile || 'None';
  $('import-keyfile').title = importKeyFile;
}

async function openImportPanel() {
  const st = await window.api.getVaultStatus();
  updateHeaderStatus(st);
  if (!st.initialized) { showPanel('setup'); return; }
  if (st.locked) { renderUnlockPanel(st); showPanel('unlock'); return; }
  $('import-target-name').textContent = st.dbFileName;
  $('import-src-pw').value = '';
  setImportSource(importSource && importSource !== st.dbPath ? importSource : '');
  $('import-modal').classList.remove('hidden');
  await renderImportCandidates();
}

async function renderImportCandidates() {
  const box = $('import-candidates');
  box.innerHTML = '<div class="muted">Looking for other .kdbx databases…</div>';
  const res = await window.api.listImportCandidates();
  box.innerHTML = '';
  if (!res || !res.ok || !res.candidates.length) {
    box.appendChild(el('div', { class: 'muted', text: 'No other .kdbx databases opened recently. Browse for one below.' }));
    return;
  }
  for (const c of res.candidates) {
    const pills = [
      c.unlocked
        ? el('span', { class: 'pill pill-ok', text: 'Unlocked · 1-click' })
        : el('span', { class: 'pill pill-warn', text: 'Locked' }),
      c.hasFido2Binding ? el('span', { class: 'pill pill-info', text: 'YubiKey' }) : null,
    ];
    const action = c.unlocked
      ? el('button', { class: 'btn-sm', text: '⇣ Import All', onclick: (ev) => { ev.stopPropagation(); setImportSource(c.dbPath); runImport(false); } })
      : el('button', { class: 'btn-sm', text: 'Select', onclick: (ev) => { ev.stopPropagation(); setImportSource(c.dbPath); $('import-src-pw').focus(); } });
    const row = el('div', { class: 'candidate-row' + (c.dbPath === importSource ? ' selected' : '') }, [
      el('div', { class: 'candidate-main' }, [
        el('div', { class: 'candidate-name' }, [c.dbFileName, ...pills]),
        el('div', { class: 'candidate-sub', text: `${c.dbPath} · ${fmtBytes(c.sizeBytes)} · ${fmtTime(c.modifiedAt)}`, title: c.dbPath }),
      ]),
      action,
    ]);
    row.dataset.path = c.dbPath;
    row.addEventListener('click', () => setImportSource(c.dbPath));
    box.appendChild(row);
  }
}

async function runImport(dryRun) {
  if (!importSource) { showImportError('Choose a database to import from.'); return; }
  showImportError('');
  const runBtn = $('btn-import-run');
  const prevBtn = $('btn-import-preview');
  runBtn.disabled = true;
  prevBtn.disabled = true;
  const busyBtn = dryRun ? prevBtn : runBtn;
  const label = busyBtn.textContent;
  busyBtn.textContent = dryRun ? 'Comparing…' : 'Importing…';

  const res = await window.api.importDatabase({
    sourcePath: importSource,
    sourcePassword: $('import-same-pw').checked ? '' : $('import-src-pw').value,
    sourceKeyFile: importKeyFile,
    sameCredentials: $('import-same-pw').checked,
    dryRun,
  });

  busyBtn.textContent = label;
  runBtn.disabled = false;
  prevBtn.disabled = false;

  if (!res.ok) {
    showImportError(res.error || 'Import failed.');
    if (res.needsSourceCredentials && !$('import-same-pw').checked) $('import-src-pw').focus();
    return;
  }
  renderImportResult(res);
  if (!dryRun && res.changed) {
    $('import-src-pw').value = '';
    await refreshTree();
    renderImportCandidates();
  }
}

function renderChangeList(changes) {
  const list = el('ul', { class: 'change-list' });
  for (const c of changes) {
    list.appendChild(el('li', {}, [
      el('span', { class: `kind kind-${c.kind}`, text: c.kind }),
      c.kind === 'other' ? c.text : `${c.name}${c.uuid ? `  [${c.uuid.slice(0, 8)}]` : ''}`,
    ]));
  }
  return list;
}

function summaryPills(summary) {
  const wrap = el('div', { class: 'result-summary' });
  const labels = { created: ['added', 'pill-ok'], updated: ['updated', 'pill-info'], relocated: ['moved', 'pill-info'], deleted: ['deleted', 'pill-bad'], other: ['other', 'pill-warn'] };
  for (const [k, [label, cls]] of Object.entries(labels)) {
    if (summary && summary[k]) wrap.appendChild(el('span', { class: `pill ${cls}`, text: `${summary[k]} ${label}` }));
  }
  return wrap;
}

function renderImportResult(res) {
  const box = $('import-result');
  box.innerHTML = '';
  const title = res.dryRun
    ? (res.wouldChange ? `Preview: ${res.changes.length} change(s) would be imported` : 'Preview: nothing new to import')
    : (res.changed ? `✓ ${res.message}` : res.message);
  box.appendChild(el('div', { class: 'result-title', text: title }));
  if (res.changes.length) {
    box.appendChild(summaryPills(res.summary));
    box.appendChild(renderChangeList(res.changes));
  }
  if (res.dryRun && res.wouldChange) {
    box.appendChild(el('div', { class: 'btn-row-spread' }, [
      el('button', { class: 'btn-primary', text: '⇣ Import All Now', onclick: () => runImport(false) }),
    ]));
  }
  box.classList.remove('hidden');
}

// ── RobOS Server sync ───────────────────────────────────────────────────────

const SYNC_STATES = {
  'in-sync': ['Up to date', 'pill-ok', 'ok'],
  'local-ahead': ['Local changes to upload', 'pill-info', 'warn'],
  'remote-ahead': ['Server has newer changes', 'pill-info', 'warn'],
  diverged: ['Both changed: sync will merge', 'pill-warn', 'warn'],
  incoming: ['Google Drive changes waiting to merge', 'pill-warn', 'warn'],
  'local-missing': ['Local file missing: sync will download', 'pill-warn', 'warn'],
  'remote-missing': ['Deleted on the server', 'pill-bad', 'bad'],
  unreachable: ['Server unreachable', 'pill-bad', 'bad'],
  unlinked: ['Not linked', 'pill-warn', ''],
};

let syncSettings = null;
let syncLinkState = null;
let historyVault = null;

function initSyncPanel() {
  $('btn-sync-save').addEventListener('click', saveSyncSettingsAndTest);
  $('btn-sync-forget').addEventListener('click', forgetSyncServer);
  $('btn-sync-now').addEventListener('click', doSyncNow);
  $('btn-sync-publish').addEventListener('click', doSyncPublish);
  $('btn-sync-unlink').addEventListener('click', doSyncUnlink);
  $('btn-sync-refresh-remote').addEventListener('click', refreshRemoteList);
  $('btn-sync-history-close').addEventListener('click', () => { historyVault = null; $('sync-history').classList.add('hidden'); });
  initDrivePanel();
  $('sync-auto').addEventListener('change', async () => {
    syncSettings = await window.api.syncSaveSettings({ autoSync: $('sync-auto').checked });
  });

  window.api.onSyncStatus((st) => {
    if (st.phase === 'syncing') { setSyncDot('busy'); return; }
    const r = st.result || {};
    if (r.ok && ['downloaded', 'merged', 'restored'].includes(r.action)) refreshTree();
    if (!r.ok && st.auto) setMsg('sync-action-status', `Auto-sync: ${r.error}`, 'bad');
    refreshSyncDot();
    if (!$('panel-sync').classList.contains('hidden')) refreshSyncLink();
  });
}

function setSyncDot(kind, title) {
  const dot = $('sync-dot');
  dot.className = `sync-dot${kind ? ' ' + kind : ''}`;
  if (title) $('btn-sync').title = title;
}

async function refreshSyncDot() {
  const st = await window.api.syncStatus();
  if (!st || !st.configured) { setSyncDot('', 'Sync this .kdbx with a RobOS Server'); return; }
  const [label, , dot] = SYNC_STATES[st.state] || ['', '', ''];
  setSyncDot(dot, `RobOS Server sync: ${label}`);
}

async function openSyncPanel() {
  showPanel('sync');
  syncSettings = await window.api.syncGetSettings();
  if (!syncSettings.ok) {
    setMsg('sync-conn-status', syncSettings.error, 'bad');
    return;
  }
  $('sync-url').value = syncSettings.serverUrl || '';
  $('sync-token').value = '';
  $('sync-token').placeholder = syncSettings.hasToken ? 'Saved (leave blank to keep)' : 'From robos-pass-sync-server --print-token';
  $('sync-device').value = syncSettings.deviceName || '';
  $('sync-auto').checked = Boolean(syncSettings.autoSync);
  setMsg('sync-conn-status', '');
  setMsg('sync-action-status', '');
  $('sync-remote-pw-row').classList.add('hidden');
  await refreshSyncLink();
  if (syncSettings.serverUrl && syncSettings.hasToken) refreshRemoteList();
}

async function saveSyncSettingsAndTest() {
  const btn = $('btn-sync-save');
  btn.disabled = true;
  setMsg('sync-conn-status', 'Connecting…');
  syncSettings = await window.api.syncSaveSettings({
    serverUrl: $('sync-url').value,
    token: $('sync-token').value,
    deviceName: $('sync-device').value,
    autoSync: $('sync-auto').checked,
  });
  if (!syncSettings.ok) {
    btn.disabled = false;
    setMsg('sync-conn-status', syncSettings.error, 'bad');
    return;
  }
  $('sync-url').value = syncSettings.serverUrl;
  $('sync-token').value = '';
  $('sync-token').placeholder = syncSettings.hasToken ? 'Saved (leave blank to keep)' : 'From robos-pass-sync-server --print-token';
  const res = await window.api.syncTest();
  btn.disabled = false;
  if (res.ok) {
    setMsg('sync-conn-status', `✓ Connected to ${res.serverUrl}: ${res.vaultCount} vault(s) on the server.`, 'ok');
    renderRemoteList(res.vaults);
  } else {
    setMsg('sync-conn-status', res.error, 'bad');
  }
  await refreshSyncLink();
}

async function forgetSyncServer() {
  if (!confirm('Forget the saved Pass Sync token and every vault link on this device? Files on disk and on the server are kept.')) return;
  syncSettings = await window.api.syncForgetServer();
  $('sync-token').placeholder = 'From robos-pass-sync-server --print-token';
  $('sync-remote-list').innerHTML = '<div class="muted">Connect to a server to see its vaults.</div>';
  setMsg('sync-conn-status', 'Token and links removed from this device.');
  await refreshSyncLink();
}

async function refreshSyncLink() {
  const info = $('sync-link-info');
  const st = await window.api.syncStatus();
  syncLinkState = st;
  const configured = st && st.configured;
  const linked = st && st.link;
  $('btn-sync-now').classList.toggle('hidden', !configured || !linked);
  $('btn-sync-unlink').classList.toggle('hidden', !linked);
  $('btn-sync-publish').classList.toggle('hidden', !configured || Boolean(linked));
  info.innerHTML = '';
  if (!st || (!st.ok && !st.link)) {
    info.textContent = (st && st.error) || 'Sync status is unavailable.';
    return;
  }
  const [label, pillCls, dot] = SYNC_STATES[st.state] || [st.state, 'pill-warn', 'warn'];
  if (!configured) {
    info.textContent = 'Connect to a RobOS Server above to sync this keystore.';
    setSyncDot('');
    return;
  }
  setSyncDot(dot, `RobOS Server sync: ${label}`);
  if (!linked) {
    info.appendChild(document.createTextNode('This keystore is not linked to a server vault. Publish it as a new vault, or choose Link on a vault below to merge the two.'));
    return;
  }
  const remoteRev = st.remote ? st.remote.revision : st.link.revision;
  info.appendChild(el('div', {}, [el('strong', { text: st.link.vaultName || 'Server vault' }), el('span', { class: `pill ${pillCls}`, text: label })]));
  info.appendChild(el('div', { text: `Server revision ${remoteRev} · last synced here at revision ${st.link.revision}, ${fmtTime(st.link.syncedAt)}` }));
  if (st.remote && st.remote.updatedBy) info.appendChild(el('div', { text: `Last upload from ${st.remote.updatedBy}, ${fmtTime(st.remote.updatedAt)}` }));
  if (st.error) info.appendChild(el('div', { class: 'error', text: st.error }));
}

function describeSyncResult(res) {
  const rev = res.vault ? res.vault.revision : '';
  switch (res.action) {
    case 'published': return `✓ Published as "${res.vault.name}" (revision ${rev}).`;
    case 'uploaded': return `✓ Uploaded your changes as revision ${rev}.`;
    case 'downloaded': return `✓ Downloaded revision ${rev} from the server.`;
    case 'up-to-date': return '✓ Already up to date.';
    case 'restored': return `✓ Restored revision ${res.restoredRevision}; it is now server revision ${rev}. Previous local copy: ${res.backupPath || 'none'}`;
    case 'merged': {
      const total = (res.merges || []).reduce((n, m) => n + m.changes.length, 0);
      const fromDrive = (res.merges || []).some((m) => m.source === 'google-drive');
      return `✓ Merged ${total} change(s) from the server${fromDrive ? ' and the copy edited in Google Drive' : ''} with yours and uploaded revision ${rev}.`;
    }
    default: return '✓ Done.';
  }
}

function handleSyncResult(res) {
  if (res.canceled) return false;
  if (res.ok) {
    $('sync-remote-pw').value = '';
    $('sync-remote-pw-row').classList.add('hidden');
    setMsg('sync-action-status', describeSyncResult(res), 'ok');
    return true;
  }
  if (res.code === 'remote-credentials') {
    $('sync-remote-pw-row').classList.remove('hidden');
    $('sync-remote-pw').focus();
  }
  setMsg('sync-action-status', res.error || 'Sync failed.', 'bad');
  return false;
}

async function withBusy(btn, label, fn) {
  const prev = btn.textContent;
  btn.disabled = true;
  btn.textContent = label;
  setSyncDot('busy');
  try {
    return await fn();
  } finally {
    btn.disabled = false;
    btn.textContent = prev;
  }
}

async function doSyncNow() {
  const res = await withBusy($('btn-sync-now'), 'Syncing…', () => window.api.syncNow({ remotePassword: $('sync-remote-pw').value }));
  handleSyncResult(res);
  await refreshSyncLink();
  refreshRemoteList();
}

async function doSyncPublish() {
  const st = await window.api.getVaultStatus();
  const name = (st.dbFileName || 'vault.kdbx').replace(/\.kdbx$/i, '');
  const res = await withBusy($('btn-sync-publish'), 'Publishing…', () => window.api.syncPublish({ name }));
  handleSyncResult(res);
  await refreshSyncLink();
  refreshRemoteList();
}

async function doSyncUnlink() {
  if (!confirm('Stop syncing this keystore? The local file and the server vault are both kept.')) return;
  await window.api.syncUnlink();
  setMsg('sync-action-status', 'Unlinked. This keystore no longer syncs.');
  await refreshSyncLink();
  refreshRemoteList();
}

async function refreshRemoteList() {
  const res = await window.api.syncListRemote();
  if (!res.ok) {
    $('sync-remote-list').innerHTML = '';
    $('sync-remote-list').appendChild(el('div', { class: 'error', text: res.error }));
    return;
  }
  renderRemoteList(res.vaults);
  if (driveVault) {
    const current = res.vaults.find((v) => v.id === driveVault.id);
    if (current) { driveVault = current; renderDrive(current); } else closeDrivePanel();
  }
  if (historyVault) {
    const still = res.vaults.find((v) => v.id === historyVault.id);
    if (still) showHistory(still); else $('sync-history').classList.add('hidden');
  }
}

function renderRemoteList(vaults) {
  const box = $('sync-remote-list');
  box.innerHTML = '';
  if (!vaults || !vaults.length) {
    box.appendChild(el('div', { class: 'muted', text: 'No vaults on this server yet. Publish this keystore to create one.' }));
    return;
  }
  const activePath = vaultStatus ? vaultStatus.dbPath : '';
  const linkedId = syncLinkState && syncLinkState.link ? syncLinkState.link.vaultId : '';
  for (const v of vaults) {
    const linkedHere = v.id === linkedId || (v.linkedPaths || []).includes(activePath);
    const mirrored = v.googleDrive && v.googleDrive.enabled;
    const waiting = (v.incoming || []).length > 0;
    const nameBox = el('div', { class: 'remote-name' }, [
      v.name,
      linkedHere ? el('span', { class: 'pill pill-ok', text: 'Linked to this keystore' }) : null,
      mirrored ? el('span', { class: `pill ${v.googleDrive.lastError ? 'pill-bad' : 'pill-info'}`, text: 'Google Drive', title: v.googleDrive.lastError || `${v.googleDrive.folderName || 'Drive'} / ${v.googleDrive.fileName}` }) : null,
      waiting ? el('span', { class: 'pill pill-warn', text: 'Drive changes to merge' }) : null,
    ]);
    const main = el('div', { class: 'remote-main' }, [
      nameBox,
      el('div', { class: 'remote-sub', text: `rev ${v.revision} · ${fmtBytes(v.size)} · ${fmtTime(v.updatedAt)}${v.updatedBy ? ' · ' + v.updatedBy : ''}` }),
    ]);
    const actions = el('div', { class: 'remote-actions' }, [
      linkedHere ? null : el('button', { class: 'btn-sm', text: '🔗 Link', onclick: () => doLinkRemote(v) }),
      el('button', { class: 'btn-sm', text: '✏️ Rename', onclick: () => startRename(v, nameBox) }),
      el('button', { class: 'btn-sm', text: '☁ Drive', title: 'Mirror this vault to Google Drive', onclick: () => openDrivePanel(v) }),
      el('button', { class: 'btn-sm', text: '🕘 History', onclick: () => showHistory(v) }),
      el('button', { class: 'btn-sm', text: '⇣ Save As…', onclick: () => doDownloadRevision(v, null) }),
      el('button', { class: 'btn-sm btn-danger', text: '🗑', title: 'Delete from server', onclick: () => doDeleteRemote(v) }),
    ]);
    box.appendChild(el('div', { class: 'remote-row' }, [main, actions]));
  }
}

async function doLinkRemote(v) {
  if (!confirm(`Link this keystore to "${v.name}"?\n\nThe server copy is merged into this keystore (nothing is removed) and the result is uploaded.`)) return;
  setMsg('sync-action-status', `Linking to "${v.name}"…`);
  setSyncDot('busy');
  const res = await window.api.syncLink({ vaultId: v.id, remotePassword: $('sync-remote-pw').value });
  handleSyncResult(res);
  await refreshSyncLink();
  refreshRemoteList();
}

function startRename(v, nameBox) {
  const input = el('input', { type: 'text', value: v.name, class: 'rename-input' });
  const save = async () => {
    const name = input.value.trim();
    if (!name || name === v.name) { refreshRemoteList(); return; }
    const res = await window.api.syncRenameRemote({ vaultId: v.id, name });
    if (!res.ok) setMsg('sync-action-status', res.error, 'bad');
    await refreshSyncLink();
    refreshRemoteList();
  };
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') save();
    if (e.key === 'Escape') refreshRemoteList();
  });
  nameBox.innerHTML = '';
  nameBox.appendChild(input);
  nameBox.appendChild(el('button', { class: 'btn-sm', text: 'Save', onclick: save }));
  input.focus();
  input.select();
}

async function doDeleteRemote(v) {
  const res = await window.api.syncDeleteRemote({ vaultId: v.id, name: v.name });
  if (res.canceled) return;
  if (res.ok) setMsg('sync-action-status', `Deleted "${v.name}" from the server.`, 'ok');
  else setMsg('sync-action-status', res.error, 'bad');
  await refreshSyncLink();
  refreshRemoteList();
}

async function doDownloadRevision(v, revision) {
  const res = await window.api.syncDownloadRevision({ vaultId: v.id, name: v.name, revision });
  if (res.canceled) return;
  if (res.ok) setMsg('sync-action-status', `✓ Saved revision ${res.revision} to ${res.dbPath}. Use Import… to pull entries from it.`, 'ok');
  else setMsg('sync-action-status', res.error, 'bad');
}

async function showHistory(v) {
  historyVault = v;
  $('sync-history').classList.remove('hidden');
  $('sync-history-title').textContent = `Revision history: ${v.name}`;
  const box = $('sync-history-list');
  box.innerHTML = '<div class="muted">Loading…</div>';
  const res = await window.api.syncRevisions({ vaultId: v.id });
  box.innerHTML = '';
  if (!res.ok) { box.appendChild(el('div', { class: 'error', text: res.error })); return; }
  const linkedHere = syncLinkState && syncLinkState.link && syncLinkState.link.vaultId === v.id;
  for (const r of res.revisions) {
    const isLatest = r.revision === v.revision;
    box.appendChild(el('div', { class: 'remote-row' }, [
      el('div', { class: 'remote-main' }, [
        el('div', { class: 'remote-name' }, [`Revision ${r.revision}`, isLatest ? el('span', { class: 'pill pill-ok', text: 'Latest' }) : null]),
        el('div', { class: 'remote-sub', text: `${fmtTime(r.createdAt)} · ${fmtBytes(r.size)}${r.device ? ' · ' + r.device : ''} · sha256 ${r.sha256.slice(0, 12)}` }),
      ]),
      el('div', { class: 'remote-actions' }, [
        linkedHere && !isLatest ? el('button', { class: 'btn-sm', text: '⟲ Restore', onclick: () => doRestoreRevision(v, r.revision) }) : null,
        el('button', { class: 'btn-sm', text: '⇣ Save As…', onclick: () => doDownloadRevision(v, r.revision) }),
      ]),
    ]));
  }
}

async function doRestoreRevision(v, revision) {
  const res = await window.api.syncRestoreRevision({ vaultId: v.id, revision });
  if (!handleSyncResult(res)) return;
  await refreshSyncLink();
  refreshRemoteList();
}

// ── Google Drive mirror (runs on the RobOS Server) ──────────────────────────

let driveVault = null;
let driveEditing = false;
let googleAccounts = [];
let googleAccountsResult = { ok: true };

const DRIVE_ACTIONS = {
  created: 'Created the file in Google Drive',
  pushed: 'Sent the latest revision to Google Drive',
  imported: 'Brought in changes made in Google Drive',
  incoming: 'Google Drive and a desktop both changed the vault; waiting for a desktop merge',
  'waiting-merge': 'Waiting for a desktop to merge the Google Drive copy',
  'in-sync': 'Google Drive and the server match',
  'up-to-date': 'Google Drive and the server match',
  invalid: 'The Drive file is not a .kdbx database',
  disabled: 'Mirroring is off',
};

function initDrivePanel() {
  $('btn-drive-close').addEventListener('click', closeDrivePanel);
  $('btn-drive-save').addEventListener('click', saveDriveMirror);
  $('btn-drive-check').addEventListener('click', checkDriveNow);
  $('btn-drive-disable').addEventListener('click', disableDriveMirror);
  $('btn-drive-open').addEventListener('click', () => {
    if (driveVault && driveVault.googleDrive) window.api.syncDriveOpen(driveVault.googleDrive.webViewLink);
  });
  $('btn-drive-change').addEventListener('click', () => { driveEditing = true; renderDrive(driveVault); });
  $('btn-drive-cancel').addEventListener('click', () => { driveEditing = false; renderDrive(driveVault); });
  document.querySelectorAll('input[name="drive-mode"]').forEach((r) => r.addEventListener('change', () => {
    const existing = document.querySelector('input[name="drive-mode"]:checked').value === 'existing';
    $('drive-new-fields').classList.toggle('hidden', existing);
    $('drive-existing-fields').classList.toggle('hidden', !existing);
  }));
  $('btn-sync-from-drive').addEventListener('click', openDriveImport);
  $('btn-drive-import-close').addEventListener('click', () => $('sync-drive-import').classList.add('hidden'));
  $('btn-drive-import-run').addEventListener('click', runDriveImport);
}

async function loadGoogleAccounts() {
  googleAccountsResult = await window.api.syncGoogleAccounts();
  googleAccounts = googleAccountsResult.ok ? googleAccountsResult.accounts : [];
  return googleAccounts;
}

function fillAccountSelect(sel, selectedId) {
  sel.innerHTML = '';
  for (const a of googleAccounts) {
    const opt = el('option', { value: a.id, text: `${a.email || a.label}${a.driveAccess ? '' : ' (no Drive access: sign in again on the server)'}` });
    if (a.id === selectedId || (!selectedId && a.isDefault)) opt.selected = true;
    sel.appendChild(opt);
  }
}

function noAccountsMessage() {
  if (!googleAccountsResult.ok) return googleAccountsResult.error || 'Could not ask the RobOS Server for its Google accounts.';
  return 'No Google account is signed in on the RobOS Server yet. On the server, open RobOS Preferences → Cloud Suite Accounts and sign in with Google with Google Drive access, then open this again.';
}

async function openDrivePanel(v) {
  driveVault = v;
  driveEditing = false;
  $('sync-drive-import').classList.add('hidden');
  $('sync-drive').classList.remove('hidden');
  $('sync-drive-title').textContent = `Google Drive: ${v.name}`;
  setMsg('drive-action-status', '');
  $('drive-folder').value = '';
  $('drive-file').value = '';
  $('drive-filename').value = `${v.name}.kdbx`;
  await loadGoogleAccounts();
  renderDrive(v);
  $('sync-drive').scrollIntoView({ block: 'nearest' });
}

function closeDrivePanel() {
  driveVault = null;
  $('sync-drive').classList.add('hidden');
}

function renderDrive(v) {
  if (!v) return;
  const g = v.googleDrive && v.googleDrive.enabled ? v.googleDrive : null;
  const panel = $('sync-drive');
  const status = $('drive-status');
  const noAcc = panel.querySelector('.drive-no-accounts');
  const showForm = (!g || driveEditing) && googleAccounts.length > 0;

  status.innerHTML = '';
  status.classList.toggle('hidden', !g);
  $('drive-status-actions').classList.toggle('hidden', !g || driveEditing);
  if (g) {
    status.appendChild(el('div', {}, ['Mirrored to ', el('span', { class: 'drive-path', text: `${g.folderName || 'Google Drive'} / ${g.fileName}` }), ` as ${g.accountEmail}`]));
    status.appendChild(el('div', { text: `Google Drive has server revision ${g.syncedRevision || '–'} (server is at ${v.revision}). Last checked ${fmtTime(g.lastCheckedAt) || 'never'}.` }));
    if (g.lastAction) status.appendChild(el('div', { text: DRIVE_ACTIONS[g.lastAction] || g.lastAction }));
    if (g.lastError) status.appendChild(el('div', { class: 'error', text: g.lastError }));
  }

  const inc = (v.incoming || []).find((i) => i.id === 'google-drive');
  const incBox = $('drive-incoming');
  incBox.innerHTML = '';
  incBox.classList.toggle('hidden', !inc);
  if (inc) {
    const linkedHere = syncLinkState && syncLinkState.link && syncLinkState.link.vaultId === v.id;
    incBox.appendChild(el('span', { text: `A copy edited in Google Drive (received ${fmtTime(inc.receivedAt)}) is waiting to be merged with the desktop changes. ${linkedHere ? 'Sync Now merges it.' : 'Link this vault to a keystore and sync to merge it.'}` }));
    if (linkedHere) incBox.appendChild(el('button', { class: 'btn-sm', text: '⟳ Merge Now', onclick: async () => { await doSyncNow(); } }));
    incBox.appendChild(el('button', { class: 'btn-sm btn-danger', text: 'Discard', onclick: () => discardDriveIncoming(v) }));
  }

  noAcc.textContent = noAccountsMessage();
  noAcc.classList.toggle('hidden', googleAccounts.length > 0 || Boolean(g && !driveEditing));
  $('drive-form').classList.toggle('hidden', !showForm);
  $('btn-drive-cancel').classList.toggle('hidden', !g);
  if (showForm) fillAccountSelect($('drive-account'), g ? g.accountId : '');
}

function describeDriveResult(r, vault) {
  const g = vault && vault.googleDrive;
  switch (r && r.action) {
    case 'created': return `✓ Created ${g.folderName || 'Google Drive'} / ${g.fileName}. Open it from Google Drive in your phone's KeePass app with this vault's master password.`;
    case 'pushed': return `✓ Sent revision ${g.syncedRevision} to Google Drive.`;
    case 'imported': return `✓ Brought in the changes made in Google Drive as server revision ${vault.revision}. Sync Now downloads them here.`;
    case 'incoming': return '⚠ The Google Drive copy differs from the server copy. Sync a linked keystore to merge the two; until then the Drive file is left as it is.';
    case 'waiting-merge': return 'Waiting for a desktop to merge the Google Drive copy.';
    case 'in-sync': case 'up-to-date': return '✓ Google Drive and the server match.';
    case 'invalid': return 'The Drive file is not a .kdbx database any more; it was left alone.';
    default: return '✓ Done.';
  }
}

async function saveDriveMirror() {
  const existing = document.querySelector('input[name="drive-mode"]:checked').value === 'existing';
  const body = { vaultId: driveVault.id, accountId: $('drive-account').value };
  if (existing) body.file = $('drive-file').value.trim();
  else { body.folder = $('drive-folder').value.trim(); body.fileName = $('drive-filename').value.trim(); }
  if (existing && !body.file) { setMsg('drive-action-status', 'Paste the Google Drive link of the .kdbx file.', 'bad'); return; }
  const res = await withBusy($('btn-drive-save'), 'Talking to Google Drive…', () => window.api.syncDriveSet(body));
  if (!res.ok) { setMsg('drive-action-status', res.error, 'bad'); refreshSyncDot(); return; }
  driveEditing = false;
  driveVault = res.vault;
  setMsg('drive-action-status', describeDriveResult(res.result, res.vault), ['incoming', 'invalid'].includes(res.result.action) ? '' : 'ok');
  renderDrive(res.vault);
  await refreshSyncLink();
  refreshRemoteList();
}

async function checkDriveNow() {
  const res = await withBusy($('btn-drive-check'), 'Checking…', () => window.api.syncDriveSync({ vaultId: driveVault.id }));
  if (!res.ok) { setMsg('drive-action-status', res.error, 'bad'); refreshSyncDot(); refreshRemoteList(); return; }
  driveVault = res.vault;
  const waiting = ['incoming', 'waiting-merge', 'invalid'].includes(res.result.action);
  setMsg('drive-action-status', describeDriveResult(res.result, res.vault), waiting ? '' : 'ok');
  renderDrive(res.vault);
  await refreshSyncLink();
  refreshRemoteList();
}

async function disableDriveMirror() {
  const res = await window.api.syncDriveDisable({ vaultId: driveVault.id, name: driveVault.name });
  if (res.canceled) return;
  if (!res.ok) { setMsg('drive-action-status', res.error, 'bad'); return; }
  driveVault = res.vault;
  setMsg('drive-action-status', 'Stopped mirroring. The file is still in Google Drive.');
  renderDrive(res.vault);
  refreshRemoteList();
}

async function discardDriveIncoming(v) {
  const res = await window.api.syncDiscardIncoming({ vaultId: v.id, incomingId: 'google-drive' });
  if (res.canceled) return;
  if (!res.ok) { setMsg('drive-action-status', res.error, 'bad'); return; }
  setMsg('drive-action-status', 'Discarded the Google Drive copy. The server copy will be written back to Drive.');
  await refreshSyncLink();
  refreshRemoteList();
}

async function openDriveImport() {
  closeDrivePanel();
  const box = $('sync-drive-import');
  box.classList.remove('hidden');
  setMsg('drive-import-status', '');
  await loadGoogleAccounts();
  const noAcc = box.querySelector('.drive-no-accounts');
  noAcc.textContent = noAccountsMessage();
  noAcc.classList.toggle('hidden', googleAccounts.length > 0);
  box.querySelector('.drive-form').classList.toggle('hidden', googleAccounts.length === 0);
  fillAccountSelect($('drive-import-account'), '');
  box.scrollIntoView({ block: 'nearest' });
}

async function runDriveImport() {
  const file = $('drive-import-file').value.trim();
  if (!file) { setMsg('drive-import-status', 'Paste the Google Drive link of the .kdbx file.', 'bad'); return; }
  const res = await withBusy($('btn-drive-import-run'), 'Copying from Google Drive…', () => window.api.syncDriveCreateVault({
    accountId: $('drive-import-account').value,
    file,
    name: $('drive-import-name').value.trim(),
  }));
  refreshSyncDot();
  if (!res.ok) { setMsg('drive-import-status', res.error, 'bad'); return; }
  $('drive-import-file').value = '';
  $('drive-import-name').value = '';
  setMsg('drive-import-status', `✓ Created server vault "${res.vault.name}" from ${res.vault.googleDrive.fileName}. Click 🔗 Link on it to use it in this keystore, or open it on another device.`, 'ok');
  refreshRemoteList();
}

(function() {
  const _apps = window.ROBOS_BUILTIN_APPS || [];
  const _entry = _apps.find(a => a.appId === 'pass-manager');
  if (_entry) {
    const _el = $('app-logo-icon');
    if (_el) {
      _el.innerHTML = _entry.iconSvg
        .replace(/width="48"/, 'width="26"')
        .replace(/height="48"/, 'height="26"');
    }
  }
})();
