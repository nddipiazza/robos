'use strict';

// ── State ───────────────────────────────────────────────────────────────────
// The unlocked vault lives in the main process (one `keepassxc-cli export` on unlock).
// Here we hold every field except passwords; a password is fetched from that in-memory
// copy only when it is revealed, copied or edited.

let vault = { groups: [], entries: [], rootName: '', databaseName: '' };
let vaultStatus = null;
let byUuid = new Map();
let selectedGroup = '';        // '' = the root group (whole database)
let selectedUuid = null;
let visible = [];              // entries shown in the table, in order
let currentView = '';
let editing = null;            // entry being edited, or null for a new one
let revealedPasswords = null;  // uuid -> password while "show passwords" is on
let previewPwShown = false;

// Shortcuts are written "Ctrl+…" and shown as ⌘ on a Mac, where Cmd does what Ctrl does.
const IS_MAC = /Mac/.test(navigator.platform || navigator.userAgent);
function keyLabel(text) {
  if (!IS_MAC || !text) return text;
  return text.replace(/Ctrl\+/g, '⌘').replace(/Shift\+/g, '⇧').replace(/Alt\+/g, '⌥');
}

const PREFS_KEY = 'robos-pass-manager:desktop-view';
const COLUMNS = {
  title:    { label: 'Title',    width: 170, sort: 'text' },
  username: { label: 'Username', width: 160, sort: 'text' },
  password: { label: 'Password', width: 90,  sort: 'none' },
  url:      { label: 'URL',      width: 200, sort: 'text' },
  notes:    { label: 'Notes',    width: 150, sort: 'text' },
  group:    { label: 'Group',    width: 120, sort: 'text' },
  created:  { label: 'Created',  width: 150, sort: 'date' },
  modified: { label: 'Modified', width: 150, sort: 'date' },
  accessed: { label: 'Accessed', width: 150, sort: 'date' },
};
const DEFAULT_COLUMNS = ['title', 'username', 'password', 'url', 'notes', 'created', 'modified'];

const prefs = Object.assign(
  {
    sortCol: 'created',
    sortDir: 'desc',
    columns: DEFAULT_COLUMNS.slice(),
    widths: {},
    groupPaneWidth: 230,
    previewHeight: 210,
    collapsed: [],
    maskUsernames: false,
    previewTab: 'general',
  },
  (() => { try { return JSON.parse(localStorage.getItem(PREFS_KEY) || '{}'); } catch { return {}; } })()
);
prefs.columns = (prefs.columns || []).filter(c => COLUMNS[c]);
if (!prefs.columns.length) prefs.columns = DEFAULT_COLUMNS.slice();
if (!COLUMNS[prefs.sortCol]) prefs.sortCol = 'created';

function savePrefs() {
  try { localStorage.setItem(PREFS_KEY, JSON.stringify(prefs)); } catch {}
}

function $(id) {
  return document.getElementById(id);
}

function esc(s) {
  return String(s == null ? '' : s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

// ── Icons (simple line icons drawn for this app) ────────────────────────────

const ICONS = {
  open: '<path d="M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2h8.5A1.5 1.5 0 0 1 21 8.5v9a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5z"/>',
  newdb: '<ellipse cx="10" cy="6" rx="6.5" ry="2.5"/><path d="M3.5 6v11c0 1.4 2.9 2.5 6.5 2.5M16.5 6v5M3.5 11.5c0 1.4 2.9 2.5 6.5 2.5"/><path d="M18 14v7M14.5 17.5h7"/>',
  lock: '<rect x="5" y="11" width="14" height="9" rx="1.5"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
  add: '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v4h4M12 10.5v7M8.5 14h7"/>',
  edit: '<path d="M4 20h4L19 9l-4-4L4 16z"/><path d="M13.5 6.5l4 4"/>',
  delete: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6"/>',
  user: '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4 3.6-7 8-7s8 3 8 7"/>',
  key: '<circle cx="8" cy="15" r="4"/><path d="M11 12l9-9M17 6l3 3M14.5 8.5l2 2"/>',
  link: '<path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1"/><path d="M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"/>',
  import: '<path d="M12 3v12M7 10l5 5 5-5M4 15v5h16v-5"/>',
  sync: '<path d="M20 12a8 8 0 0 1-14 5.3M4 12a8 8 0 0 1 14-5.3"/><path d="M18 3v4h-4M6 21v-4h4"/>',
  settings: '<path d="M4 6h9M17 6h3M4 12h3M11 12h9M4 18h11M19 18h1"/><circle cx="15" cy="6" r="2"/><circle cx="9" cy="12" r="2"/><circle cx="17" cy="18" r="2"/>',
  search: '<circle cx="10.5" cy="10.5" r="6"/><path d="M15 15l5 5"/>',
  eye: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
  dice: '<rect x="4" y="4" width="16" height="16" rx="2.5"/><circle cx="9" cy="9" r=".8"/><circle cx="15" cy="15" r=".8"/><circle cx="15" cy="9" r=".8"/><circle cx="9" cy="15" r=".8"/>',
  folder: '<path d="M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2h8.5A1.5 1.5 0 0 1 21 8.5v9a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5z"/>',
  database: '<ellipse cx="12" cy="6" rx="7" ry="2.5"/><path d="M5 6v12c0 1.4 3.1 2.5 7 2.5s7-1.1 7-2.5V6M5 12c0 1.4 3.1 2.5 7 2.5s7-1.1 7-2.5"/>',
};

function icon(name, size = 18) {
  return `<svg class="icon" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICONS[name] || ''}</svg>`;
}

function applyIcons(root = document) {
  root.querySelectorAll('[data-icon]').forEach((node) => {
    if (node.querySelector(':scope > svg.icon')) return;
    const size = node.classList.contains('tb-btn') ? 20 : 15;
    node.insertAdjacentHTML('afterbegin', icon(node.dataset.icon, size));
  });
}

// ── Startup ─────────────────────────────────────────────────────────────────

window.addEventListener('DOMContentLoaded', async () => {
  applyIcons();

  $('btn-open-kdbx').addEventListener('click', openDatabase);
  $('btn-new-kdbx').addEventListener('click', newDatabase);
  $('btn-lock').addEventListener('click', () => doLock());
  $('btn-add').addEventListener('click', () => openEntryForm(null));
  $('btn-edit').addEventListener('click', () => openEntryForm(selectedEntry()));
  $('btn-delete').addEventListener('click', deleteSelected);
  $('btn-copy-user').addEventListener('click', () => copyField('username'));
  $('btn-copy-pw').addEventListener('click', () => copyField('password'));
  $('btn-open-url').addEventListener('click', openSelectedUrl);
  $('btn-import').addEventListener('click', openImportPanel);
  $('btn-sync').addEventListener('click', openSyncPanel);
  $('btn-db-info').addEventListener('click', openDbInfoPanel);
  document.querySelectorAll('[data-close-page]').forEach(b => b.addEventListener('click', closePage));

  $('search').addEventListener('input', () => { renderEntries(); });
  $('search').addEventListener('keydown', onSearchKey);
  $('btn-search-clear').addEventListener('click', clearSearch);

  initTable();
  initTree();
  initPreview();
  initSplitters();
  initEntryForm();
  initShortcuts();

  // Setup
  $('setup-enroll-hw').addEventListener('change', updateSetupHwFields);
  document.querySelectorAll('input[name="setup-hw-mode"]').forEach(r => r.addEventListener('change', updateSetupHwFields));
  $('btn-setup-init').addEventListener('click', doInitStore);
  $('setup-pw2').addEventListener('keydown', (e) => { if (e.key === 'Enter') doInitStore(); });

  // Unlock
  $('btn-unlock-hw').addEventListener('click', doUnlockHardwareKey);
  $('btn-unlock-pw').addEventListener('click', doUnlockPassword);
  $('unlock-pw').addEventListener('keydown', (e) => { if (e.key === 'Enter') doUnlockPassword(); });
  $('btn-toggle-unlock-pw').addEventListener('click', () => toggleInputMask('unlock-pw', 'btn-toggle-unlock-pw'));

  $('btn-bind-hw-now').addEventListener('click', doBindHardwareKeyNow);

  window.api.onTouchStatus((st) => {
    const banner = $('touch-banner');
    if (st.state === 'waiting-touch') {
      banner.classList.remove('hidden');
      $('touch-banner-text').textContent = st.message || 'Touch your security key now…';
    } else {
      setTimeout(() => banner.classList.add('hidden'), 1000);
    }
  });
  window.api.onLocked(({ reason } = {}) => {
    clearVaultState();
    stopClipboardCountdown();
    loadEntries();
    setStatus(lockMessage(reason, vaultStatus && vaultStatus.autoLock) || 'Database locked.', 8000);
  });
  initAutoLockSettings();
  window.api.onClipboardCleared(() => {
    stopClipboardCountdown();
    setStatus('Clipboard cleared.', 4000);
  });

  initImportPanel();
  initSyncPanel();

  await loadEntries();
  refreshSyncDot();
});

function toggleInputMask(inputId, btnId) {
  const input = $(inputId);
  const show = input.type === 'password';
  input.type = show ? 'text' : 'password';
  $(btnId).classList.toggle('on', show);
  $(btnId).title = show ? 'Hide password' : 'Show password';
}

// ── Views ───────────────────────────────────────────────────────────────────

const VIEWS = ['browser', 'unlock', 'setup', 'form', 'sync', 'dbinfo'];

function showView(name) {
  currentView = name;
  for (const v of VIEWS) $(`view-${v}`).classList.toggle('hidden', v !== name);
  const unlocked = Boolean(vaultStatus && vaultStatus.initialized && !vaultStatus.locked);
  document.body.classList.toggle('is-unlocked', unlocked);
  document.body.classList.toggle('in-browser', name === 'browser');
  // A locked or missing vault can't take an import, so drop the popup if it is open.
  if ((name === 'unlock' || name === 'setup') && isImportModalOpen()) closeImportModal();
  updateToolbar();
  if (name === 'unlock') setTimeout(() => $('unlock-pw').focus(), 0);
}

/** Older code paths still name the panels; map them onto the views. */
function showPanel(name) {
  const map = { entry: 'browser', empty: 'browser' };
  showView(map[name] || name);
}

function closePage() {
  if (vaultStatus && vaultStatus.initialized && !vaultStatus.locked) showView('browser');
  else loadEntries();
}

function updateToolbar() {
  const unlocked = Boolean(vaultStatus && vaultStatus.initialized && !vaultStatus.locked);
  const inBrowser = currentView === 'browser';
  const hasEntry = Boolean(inBrowser && selectedEntry());
  document.querySelectorAll('#toolbar .needs-unlock').forEach((n) => {
    if (n.tagName === 'BUTTON') n.disabled = !unlocked;
    else n.classList.toggle('disabled', !unlocked);
  });
  document.querySelectorAll('#toolbar .needs-unlock button, #toolbar button.needs-unlock').forEach((b) => { b.disabled = !unlocked; });
  document.querySelectorAll('#toolbar .needs-entry').forEach((b) => { b.disabled = !unlocked || !hasEntry; });
  $('btn-add').disabled = !unlocked || !inBrowser;
  $('btn-lock').disabled = !unlocked;
  $('search').disabled = !unlocked || !inBrowser;
  const e = hasEntry ? selectedEntry() : null;
  $('btn-open-url').disabled = !e || !e.url;
}

// ── Status bar ──────────────────────────────────────────────────────────────

let statusTimer = null;
let clipboardInterval = null;

function setStatus(text, ms = 0) {
  clearTimeout(statusTimer);
  $('status-msg').textContent = text || '';
  if (ms) statusTimer = setTimeout(() => { $('status-msg').textContent = ''; }, ms);
}

function stopClipboardCountdown() {
  clearInterval(clipboardInterval);
  clipboardInterval = null;
}

function startClipboardCountdown(what, ms) {
  stopClipboardCountdown();
  clearTimeout(statusTimer);
  let left = Math.round((ms || 10000) / 1000);
  const tick = () => {
    $('status-msg').textContent = `${what} copied to clipboard. Clearing in ${left} s…`;
    left -= 1;
    if (left < 0) stopClipboardCountdown();
  };
  tick();
  clipboardInterval = setInterval(tick, 1000);
}

function updateStatusBar() {
  const st = vaultStatus;
  $('status-db').textContent = st ? (st.dbFileName || '') : '';
  $('status-db').title = st ? (st.dbPath || '') : '';
  if (!st || !st.initialized) {
    $('status-lock').textContent = 'No database';
  } else if (st.locked) {
    $('status-lock').textContent = 'Locked';
  } else {
    $('status-lock').textContent = st.unlockedVia === 'hardware-key' ? 'Unlocked with security key' : 'Unlocked';
  }
  const inBrowser = currentView === 'browser';
  const total = vault.entries.length;
  $('status-count').textContent = inBrowser
    ? (visible.length === total ? `${total} ${total === 1 ? 'entry' : 'entries'}` : `${visible.length} of ${total} entries`)
    : '';
}

// ── Loading the vault ───────────────────────────────────────────────────────

function updateHeaderStatus(st) {
  if (!st) return;
  vaultStatus = st;
  const title = st.dbFileName ? `${st.dbFileName.replace(/\.kdbx$/i, '')}${st.locked ? ' [Locked]' : ''} - Pass Manager` : 'Pass Manager';
  document.title = title;
  $('setup-dbpath').value = st.dbPath || '';
  $('unlock-db-path').textContent = st.dbPath || '';
  updateStatusBar();
  updateToolbar();
}

async function loadEntries({ reload = false } = {}) {
  const st = await window.api.getVaultStatus();
  updateHeaderStatus(st);

  if (!st.initialized) {
    clearVaultState();
    showView('setup');
    updateStatusBar();
    return;
  }
  if (st.locked) {
    clearVaultState();
    renderUnlockPanel(st);
    showView('unlock');
    updateStatusBar();
    return;
  }

  const t0 = performance.now();
  const res = await window.api.loadVault({ reload });
  if (res.locked) { await loadEntries(); return; }
  if (!res.ok) {
    showView('browser');
    setStatus(res.error || 'Could not read the database.');
    return;
  }
  setVault(res);
  if (currentView !== 'form' && currentView !== 'sync' && currentView !== 'dbinfo') showView('browser');
  renderAll();
  if (reload || !vault._shown) setStatus(`Loaded ${vault.entries.length} entries in ${Math.round(performance.now() - t0)} ms.`, 4000);
  vault._shown = true;
}

/**
 * Re-read the vault without leaving the current view (after a change, import or sync).
 * The main process drops or patches its copy after a change and re-reads the file when
 * it changed on disk, so a plain load is enough unless a reload is asked for.
 */
async function refreshTree({ reload = false } = {}) {
  const res = await window.api.loadVault({ reload });
  if (res && res.ok && !res.locked) {
    setVault(res);
    renderAll();
  }
}

function setVault(res) {
  vault = {
    groups: res.groups || [],
    entries: res.entries || [],
    rootName: res.rootName || '',
    databaseName: res.databaseName || '',
  };
  byUuid = new Map(vault.entries.map(e => [e.uuid, e]));
  if (res.status) updateHeaderStatus(res.status);
  if (selectedGroup && !vault.groups.some(g => g.path === selectedGroup)) selectedGroup = '';
  if (selectedUuid && !byUuid.has(selectedUuid)) selectedUuid = null;
  if (revealedPasswords) refreshRevealedPasswords();
}

function clearVaultState() {
  vault = { groups: [], entries: [], rootName: '', databaseName: '' };
  byUuid = new Map();
  visible = [];
  selectedUuid = null;
  revealedPasswords = null;
  previewPwShown = false;
  // Leave nothing of a locked vault in the page, not even titles and usernames.
  for (const id of ['entry-body', 'tree-container']) { const n = $(id); if (n) n.innerHTML = ''; }
  document.querySelectorAll('#preview-title, #preview-sub, [id^="pv-"]:not(button), [id^="pg-"]').forEach((n) => { n.textContent = ''; });
}

function renderAll() {
  renderTree();
  renderEntries();
}

function selectedEntry() {
  return selectedUuid ? byUuid.get(selectedUuid) || null : null;
}

// ── Group tree ──────────────────────────────────────────────────────────────

function buildGroupTree() {
  const root = { path: '', name: vault.databaseName || vault.rootName || (vaultStatus && vaultStatus.dbFileName || '').replace(/\.kdbx$/i, '') || 'Root', children: [], notes: '' };
  const nodes = new Map([['', root]]);
  const ensure = (p) => {
    if (nodes.has(p)) return nodes.get(p);
    const slash = p.lastIndexOf('/');
    const parent = ensure(slash >= 0 ? p.slice(0, slash) : '');
    const g = vault.groups.find(x => x.path === p) || {};
    const node = { path: p, name: slash >= 0 ? p.slice(slash + 1) : p, children: [], notes: g.notes || '' };
    parent.children.push(node);
    nodes.set(p, node);
    return node;
  };
  for (const g of vault.groups) ensure(g.path);
  for (const e of vault.entries) if (e.group) ensure(e.group);
  const sortRec = (n) => { n.children.sort((a, b) => collator.compare(a.name, b.name)); n.children.forEach(sortRec); };
  sortRec(root);
  return root;
}

let treeOrder = [];  // visible group paths, top to bottom (for arrow keys)

function renderTree() {
  const box = $('group-tree');
  box.innerHTML = '';
  treeOrder = [];
  const collapsed = new Set(prefs.collapsed);
  const searching = Boolean($('search').value.trim());
  const walk = (node, depth) => {
    const hasKids = node.children.length > 0;
    const open = !collapsed.has(node.path);
    const row = el('div', {
      class: 'tree-row' + (!searching && node.path === selectedGroup ? ' selected' : ''),
      role: 'treeitem',
      style: `padding-left:${6 + depth * 16}px`,
      title: node.path || node.name,
    });
    row.dataset.path = node.path;
    const twisty = el('span', { class: 'twisty' + (hasKids ? (open ? ' open' : '') : ' leaf') });
    twisty.addEventListener('click', (ev) => { ev.stopPropagation(); toggleGroup(node.path); });
    row.appendChild(twisty);
    row.insertAdjacentHTML('beforeend', icon(depth === 0 ? 'database' : 'folder', 15));
    row.appendChild(el('span', { class: 'tree-label', text: node.name }));
    row.addEventListener('mousedown', () => selectGroup(node.path));
    row.addEventListener('dblclick', () => { if (hasKids) toggleGroup(node.path); });
    row.addEventListener('contextmenu', (ev) => {
      ev.preventDefault();
      selectGroup(node.path);
      showMenu(ev.clientX, ev.clientY, [
        { label: 'New Entry…', key: 'Ctrl+N', action: () => openEntryForm(null) },
        hasKids ? { label: open ? 'Collapse' : 'Expand', action: () => toggleGroup(node.path) } : null,
      ]);
    });
    box.appendChild(row);
    treeOrder.push(node.path);
    if (hasKids && open) node.children.forEach(c => walk(c, depth + 1));
  };
  walk(buildGroupTree(), 0);
}

function toggleGroup(p, force) {
  const set = new Set(prefs.collapsed);
  const willCollapse = force === undefined ? !set.has(p) : !force;
  if (willCollapse) set.add(p); else set.delete(p);
  prefs.collapsed = [...set];
  savePrefs();
  renderTree();
}

function selectGroup(p) {
  if ($('search').value) { $('search').value = ''; }
  if (selectedGroup !== p) {
    selectedGroup = p;
    const e = selectedEntry();
    if (e && !inGroup(e, p)) selectedUuid = null;
  }
  renderTree();
  renderEntries();
}

function inGroup(e, g) {
  return !g || e.group === g || e.group.startsWith(g + '/');
}

function initTree() {
  const box = $('group-tree');
  box.addEventListener('keydown', (ev) => {
    const i = treeOrder.indexOf(selectedGroup);
    const collapsed = new Set(prefs.collapsed);
    if (ev.key === 'ArrowDown' && i < treeOrder.length - 1) { ev.preventDefault(); selectGroup(treeOrder[i + 1]); }
    else if (ev.key === 'ArrowUp' && i > 0) { ev.preventDefault(); selectGroup(treeOrder[i - 1]); }
    else if (ev.key === 'ArrowRight') { ev.preventDefault(); if (collapsed.has(selectedGroup)) toggleGroup(selectedGroup, true); }
    else if (ev.key === 'ArrowLeft') {
      ev.preventDefault();
      const prefix = selectedGroup ? `${selectedGroup}/` : '';
      const expandedWithKids = !collapsed.has(selectedGroup) && i + 1 < treeOrder.length && treeOrder[i + 1].startsWith(prefix) && treeOrder[i + 1] !== selectedGroup;
      if (expandedWithKids) toggleGroup(selectedGroup, false);
      else if (selectedGroup) {
        const slash = selectedGroup.lastIndexOf('/');
        selectGroup(slash >= 0 ? selectedGroup.slice(0, slash) : '');
      }
    } else if (ev.key === 'Home') { ev.preventDefault(); selectGroup(treeOrder[0]); }
    else if (ev.key === 'End') { ev.preventDefault(); selectGroup(treeOrder[treeOrder.length - 1]); }
    else if (ev.key === 'Tab' && !ev.shiftKey) { ev.preventDefault(); focusTable(); }
  });
}

// ── Entry table ─────────────────────────────────────────────────────────────

const collator = new Intl.Collator(undefined, { sensitivity: 'base', numeric: true });

function shownColumns() {
  const cols = prefs.columns.slice();
  // Searching (or browsing a group with subgroups) mixes groups: show where each entry lives.
  const mixed = visible.some(e => e.group !== (visible[0] && visible[0].group));
  if (!cols.includes('group') && !prefs.groupColHidden && ($('search').value.trim() || mixed)) cols.splice(1, 0, 'group');
  return cols;
}

function initTable() {
  const wrap = $('entry-table-wrap');
  wrap.addEventListener('keydown', onTableKey);
  $('entry-body').addEventListener('mousedown', (ev) => {
    const tr = ev.target.closest('tr');
    if (tr) selectEntry(tr.dataset.uuid);
  });
  $('entry-body').addEventListener('dblclick', (ev) => {
    const td = ev.target.closest('td');
    if (!td) return;
    const col = td.dataset.col;
    if (col === 'title' || col === 'modified' || col === 'created' || col === 'accessed') openEntryForm(selectedEntry());
    else if (col === 'group') selectGroup(selectedEntry().group);
    else copyField(col);
  });
  $('entry-body').addEventListener('contextmenu', (ev) => {
    const tr = ev.target.closest('tr');
    if (!tr) return;
    ev.preventDefault();
    selectEntry(tr.dataset.uuid);
    showEntryMenu(ev.clientX, ev.clientY);
  });
  wrap.addEventListener('contextmenu', (ev) => {
    if (ev.target.closest('tbody tr') || ev.target.closest('thead')) return;
    ev.preventDefault();
    showMenu(ev.clientX, ev.clientY, [{ label: 'New Entry…', key: 'Ctrl+N', action: () => openEntryForm(null) }]);
  });
  $('entry-head').addEventListener('contextmenu', (ev) => {
    ev.preventDefault();
    showMenu(ev.clientX, ev.clientY, [
      ...Object.keys(COLUMNS).map(c => ({
        label: COLUMNS[c].label,
        checked: c === 'group' ? shownColumns().includes('group') : prefs.columns.includes(c),
        disabled: c === 'title',
        action: () => toggleColumn(c),
      })),
      { sep: true },
      { label: 'Reset Columns', action: () => { prefs.columns = DEFAULT_COLUMNS.slice(); prefs.widths = {}; prefs.groupColHidden = false; savePrefs(); renderEntries(); } },
    ]);
  });
}

function toggleColumn(c) {
  if (c === 'title') return;
  if (c === 'group') {
    if (shownColumns().includes('group')) { prefs.columns = prefs.columns.filter(x => x !== 'group'); prefs.groupColHidden = true; }
    else { prefs.groupColHidden = false; prefs.columns.splice(1, 0, 'group'); }
  } else if (prefs.columns.includes(c)) {
    prefs.columns = prefs.columns.filter(x => x !== c);
  } else {
    const order = Object.keys(COLUMNS);
    prefs.columns.push(c);
    prefs.columns.sort((a, b) => order.indexOf(a) - order.indexOf(b));
  }
  savePrefs();
  renderEntries();
}

function matchesSearch(e, terms) {
  const hay = [e.title, e.username, e.url, e.notes, e.tags, e.group].join('\n').toLowerCase();
  return terms.every(t => hay.includes(t));
}

function compareEntries(a, b) {
  const col = prefs.sortCol;
  const sign = prefs.sortDir === 'asc' ? 1 : -1;
  let r = 0;
  if (COLUMNS[col] && COLUMNS[col].sort === 'date') {
    const ta = a[col] ? Date.parse(a[col]) : NaN;
    const tb = b[col] ? Date.parse(b[col]) : NaN;
    if (Number.isNaN(ta) && !Number.isNaN(tb)) return 1;
    if (!Number.isNaN(ta) && Number.isNaN(tb)) return -1;
    if (!Number.isNaN(ta) && !Number.isNaN(tb)) r = (ta - tb) * sign;
  } else if (col !== 'password') {
    const va = String(a[col] || '');
    const vb = String(b[col] || '');
    if (!va && vb) return 1;
    if (va && !vb) return -1;
    r = collator.compare(va, vb) * sign;
  }
  return r || collator.compare(a.title, b.title) || collator.compare(a.group, b.group);
}

function computeVisible() {
  const q = $('search').value.trim().toLowerCase();
  let list;
  if (q) {
    const terms = q.split(/\s+/).filter(Boolean);
    list = vault.entries.filter(e => matchesSearch(e, terms));   // search covers the whole database
  } else {
    list = vault.entries.filter(e => inGroup(e, selectedGroup));
  }
  return list.sort(compareEntries);
}

function fmtShort(iso) {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return d.toLocaleString(undefined, { year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' });
}

function cellText(e, col) {
  switch (col) {
    case 'password':
      if (revealedPasswords) return revealedPasswords[e.uuid] || '';
      return e.hasPassword ? '••••••' : '';
    case 'username':
      return prefs.maskUsernames && e.username ? '••••••' : e.username;
    case 'notes':
      return (e.notes || '').split('\n')[0];
    case 'created':
    case 'modified':
    case 'accessed':
      return fmtShort(e[col]);
    default:
      return e[col] || '';
  }
}

function renderEntries() {
  visible = computeVisible();
  const searching = Boolean($('search').value.trim());
  $('btn-search-clear').classList.toggle('hidden', !searching);
  const banner = $('search-banner');
  banner.classList.toggle('hidden', !searching);
  if (searching) banner.textContent = `Search results (${visible.length})`;

  if (selectedUuid && !visible.some(e => e.uuid === selectedUuid)) selectedUuid = null;

  const cols = shownColumns();
  const colgroup = $('entry-cols');
  const head = $('entry-head');
  colgroup.innerHTML = '';
  head.innerHTML = '';
  for (const c of cols) {
    colgroup.appendChild(el('col', { style: `width:${prefs.widths[c] || COLUMNS[c].width}px` }));
    const th = el('th', { 'data-col': c, class: prefs.sortCol === c ? `sorted ${prefs.sortDir}` : '' }, [
      el('span', { class: 'th-label', text: COLUMNS[c].label }),
      el('span', { class: 'th-resize' }),
    ]);
    th.addEventListener('click', (ev) => {
      if (ev.target.classList.contains('th-resize') || COLUMNS[c].sort === 'none') return;
      if (prefs.sortCol === c) prefs.sortDir = prefs.sortDir === 'asc' ? 'desc' : 'asc';
      else { prefs.sortCol = c; prefs.sortDir = COLUMNS[c].sort === 'date' ? 'desc' : 'asc'; }
      savePrefs();
      renderEntries();
    });
    th.querySelector('.th-resize').addEventListener('mousedown', (ev) => startColResize(ev, c, th));
    head.appendChild(th);
  }
  // A last, flexible column soaks up spare width like a Qt header's stretch section.
  colgroup.appendChild(el('col', {}));
  head.appendChild(el('th', { class: 'th-fill' }));

  const body = $('entry-body');
  const frag = document.createDocumentFragment();
  for (const e of visible) {
    const tr = document.createElement('tr');
    tr.dataset.uuid = e.uuid;
    if (e.uuid === selectedUuid) tr.className = 'selected';
    if (e.expires && e.expiryTime && Date.parse(e.expiryTime) < Date.now()) tr.classList.add('expired');
    for (const c of cols) {
      const td = document.createElement('td');
      td.dataset.col = c;
      if (c === 'title') {
        td.innerHTML = icon('key', 14);
        td.appendChild(document.createTextNode(e.title || ''));
      } else {
        td.textContent = cellText(e, c);
      }
      if (c === 'password' && revealedPasswords) td.classList.add('mono');
      if (c === 'url' || c === 'notes' || c === 'title') td.title = c === 'notes' ? (e.notes || '') : (e[c] || '');
      tr.appendChild(td);
    }
    tr.appendChild(document.createElement('td'));
    frag.appendChild(tr);
  }
  body.innerHTML = '';
  body.appendChild(frag);

  const empty = $('entry-empty');
  empty.classList.toggle('hidden', visible.length > 0);
  empty.textContent = searching ? 'No entries match your search.' : (vault.entries.length ? 'This group is empty.' : `No entries yet. Press ${keyLabel('Ctrl+N')} to add one.`);

  renderTreeSearchState();
  renderPreview();
  updateStatusBar();
  updateToolbar();
}

function renderTreeSearchState() {
  const searching = Boolean($('search').value.trim());
  document.querySelectorAll('#group-tree .tree-row').forEach(r => r.classList.toggle('selected', !searching && r.dataset.path === selectedGroup));
}

function selectEntry(uuid, { scroll = false } = {}) {
  if (!uuid || !byUuid.has(uuid)) return;
  if (selectedUuid !== uuid) previewPwShown = false;
  selectedUuid = uuid;
  document.querySelectorAll('#entry-body tr').forEach(tr => tr.classList.toggle('selected', tr.dataset.uuid === uuid));
  if (scroll) {
    const tr = document.querySelector(`#entry-body tr[data-uuid="${CSS.escape(uuid)}"]`);
    if (tr) tr.scrollIntoView({ block: 'nearest' });
  }
  renderPreview();
  updateToolbar();
}

function focusTable() {
  $('entry-table-wrap').focus();
  if (!selectedUuid && visible.length) selectEntry(visible[0].uuid, { scroll: true });
}

function onTableKey(ev) {
  if (!visible.length) return;
  const i = visible.findIndex(e => e.uuid === selectedUuid);
  const page = Math.max(1, Math.floor($('entry-table-wrap').clientHeight / 24) - 1);
  let next = null;
  if (ev.key === 'ArrowDown') next = Math.min(visible.length - 1, i + 1);
  else if (ev.key === 'ArrowUp') next = Math.max(0, i < 0 ? 0 : i - 1);
  else if (ev.key === 'Home') next = 0;
  else if (ev.key === 'End') next = visible.length - 1;
  else if (ev.key === 'PageDown') next = Math.min(visible.length - 1, Math.max(0, i) + page);
  else if (ev.key === 'PageUp') next = Math.max(0, i - page);
  else if (ev.key === 'Tab' && ev.shiftKey) { ev.preventDefault(); $('group-tree').focus(); return; }
  if (next !== null) {
    ev.preventDefault();
    selectEntry(visible[next].uuid, { scroll: true });
  }
}

function startColResize(ev, col, th) {
  ev.preventDefault();
  ev.stopPropagation();
  const startX = ev.clientX;
  const startW = th.getBoundingClientRect().width;
  const colEl = $('entry-cols').children[[...th.parentNode.children].indexOf(th)];
  document.body.classList.add('resizing-col');
  const move = (e) => {
    const w = Math.max(48, Math.round(startW + e.clientX - startX));
    colEl.style.width = `${w}px`;
    prefs.widths[col] = w;
  };
  const up = () => {
    document.body.classList.remove('resizing-col');
    document.removeEventListener('mousemove', move);
    document.removeEventListener('mouseup', up);
    savePrefs();
  };
  document.addEventListener('mousemove', move);
  document.addEventListener('mouseup', up);
}

// ── Preview pane ────────────────────────────────────────────────────────────

function initPreview() {
  document.querySelectorAll('#preview-tabs .tab').forEach((t) => {
    t.addEventListener('click', () => { prefs.previewTab = t.dataset.tab; savePrefs(); renderPreview(); });
  });
  $('pv-toggle-pw').addEventListener('click', () => { previewPwShown = !previewPwShown; renderPreview(); });
  $('pv-username').addEventListener('dblclick', () => copyField('username'));
  $('pv-password').addEventListener('dblclick', () => copyField('password'));
  $('pv-url').addEventListener('click', (ev) => { ev.preventDefault(); openSelectedUrl(); });
}

async function renderPreview() {
  const e = selectedEntry();
  const showGroup = !e;
  $('preview-tabs').classList.toggle('hidden', showGroup);
  $('preview-general').classList.toggle('hidden', showGroup || prefs.previewTab !== 'general');
  $('preview-advanced').classList.toggle('hidden', showGroup || prefs.previewTab !== 'advanced');
  $('preview-group').classList.toggle('hidden', !showGroup);
  document.querySelectorAll('#preview-tabs .tab').forEach(t => t.classList.toggle('active', t.dataset.tab === prefs.previewTab));

  const iconBox = $('preview-icon');
  if (showGroup) {
    const tree = buildGroupTree();
    const name = selectedGroup ? selectedGroup.split('/').pop() : tree.name;
    iconBox.innerHTML = icon(selectedGroup ? 'folder' : 'database', 18);
    $('preview-title').textContent = $('search').value.trim() ? 'Search results' : name;
    $('preview-sub').textContent = selectedGroup && !$('search').value.trim() ? selectedGroup : '';
    $('pg-count').textContent = String(visible.length);
    const g = vault.groups.find(x => x.path === selectedGroup);
    $('pg-notes').textContent = (g && g.notes) || '';
    return;
  }
  iconBox.innerHTML = icon('key', 18);
  $('preview-title').textContent = e.title || '(untitled)';
  $('preview-sub').textContent = e.group ? e.group : '';

  $('pv-username').textContent = prefs.maskUsernames && e.username ? '••••••' : e.username;
  const pw = $('pv-password');
  $('pv-toggle-pw').classList.toggle('on', previewPwShown);
  $('pv-toggle-pw').title = previewPwShown ? 'Hide password' : 'Show password';
  if (previewPwShown && e.hasPassword) {
    const uuid = e.uuid;
    const res = await window.api.revealPassword({ uuid });
    if (selectedUuid === uuid && previewPwShown) pw.textContent = res.ok ? res.password : '';
  } else {
    pw.textContent = e.hasPassword ? '••••••••••' : '';
  }
  const url = $('pv-url');
  url.textContent = e.url || '';
  url.classList.toggle('hidden', !e.url);
  $('pv-expires').textContent = e.expires && e.expiryTime ? fmtTime(e.expiryTime) : 'Never';
  $('pv-tags').textContent = (e.tags || '').split(/[;,]/).map(t => t.trim()).filter(Boolean).join(', ');
  $('pv-notes').textContent = e.notes || '';

  $('pv-uuid').textContent = e.uuidHex || '';
  $('pv-group').textContent = e.group || buildGroupTree().name;
  $('pv-created').textContent = fmtTime(e.created);
  $('pv-modified').textContent = fmtTime(e.modified);
  $('pv-accessed').textContent = fmtTime(e.accessed);
  $('pv-history').textContent = e.historyCount ? `${e.historyCount} earlier ${e.historyCount === 1 ? 'version' : 'versions'}` : 'None';
  const attrs = $('pv-attributes');
  attrs.innerHTML = '';
  const keys = Object.keys(e.attributes || {});
  if (!keys.length) attrs.appendChild(el('span', { class: 'muted', text: 'None' }));
  for (const k of keys) attrs.appendChild(el('div', { class: 'attr' }, [el('span', { class: 'attr-k', text: k }), el('span', { class: 'attr-v', text: e.attributes[k] })]));
  const att = $('pv-attachments');
  att.innerHTML = '';
  if (!(e.attachments || []).length) att.appendChild(el('span', { class: 'muted', text: 'None' }));
  for (const a of e.attachments || []) att.appendChild(el('div', { class: 'attr', text: a }));
}

// ── Copy, open, delete, clone ───────────────────────────────────────────────

const FIELD_LABELS = { username: 'Username', password: 'Password', url: 'URL', notes: 'Notes', title: 'Title' };

async function copyField(field) {
  const e = selectedEntry();
  if (!e || !FIELD_LABELS[field]) return;
  const res = await window.api.copyField({ ref: { uuid: e.uuid }, field });
  if (res.ok) startClipboardCountdown(FIELD_LABELS[field], res.clearsInMs);
  else setStatus(res.error || 'Nothing to copy.', 3000);
}

async function openSelectedUrl() {
  const e = selectedEntry();
  if (!e) return;
  const res = await window.api.openUrl({ uuid: e.uuid });
  if (!res.ok) setStatus(res.error, 3000);
}

async function deleteSelected() {
  const e = selectedEntry();
  if (!e) return;
  if (!confirm(`Do you really want to delete the entry "${e.title}" for good?`)) return;
  const idx = visible.findIndex(x => x.uuid === e.uuid);
  const res = await window.api.deleteEntry(e.path);
  if (res.ok) {
    const next = visible[idx + 1] || visible[idx - 1];
    selectedUuid = next ? next.uuid : null;
    await refreshTree();
    setStatus(`Deleted "${e.title}".`, 3000);
    focusTable();
  } else {
    setStatus(res.error || 'Delete failed.', 5000);
  }
}

async function cloneSelected() {
  const e = selectedEntry();
  if (!e) return;
  const full = await window.api.getEntry({ uuid: e.uuid });
  if (!full.ok) { setStatus(full.error, 4000); return; }
  let title = `${e.title} - Clone`;
  const taken = new Set(vault.entries.filter(x => x.group === e.group).map(x => x.title));
  for (let n = 2; taken.has(title); n++) title = `${e.title} - Clone ${n}`;
  const entryPath = e.group ? `${e.group}/${title}` : title;
  const res = await window.api.saveEntry({ entryPath, username: full.username, password: full.password, url: full.url, notes: full.notes });
  if (!res.ok) { setStatus(res.error || 'Clone failed.', 5000); return; }
  await refreshTree();
  const clone = vault.entries.find(x => x.path === res.entryPath);
  if (clone) selectEntry(clone.uuid, { scroll: true });
  setStatus(`Cloned to "${title}".`, 3000);
}

async function toggleShowPasswords() {
  if (revealedPasswords) {
    revealedPasswords = null;
    setStatus('Passwords hidden.', 2000);
  } else {
    await refreshRevealedPasswords();
    setStatus(`Passwords shown in the list. Press ${keyLabel('Ctrl+Shift+C')} to hide them.`, 4000);
  }
  renderEntries();
}

async function refreshRevealedPasswords() {
  const res = await window.api.revealAllPasswords();
  revealedPasswords = res.ok ? res.passwords : null;
}

function toggleMaskUsernames() {
  prefs.maskUsernames = !prefs.maskUsernames;
  savePrefs();
  renderEntries();
  setStatus(prefs.maskUsernames ? 'Usernames hidden.' : 'Usernames shown.', 2000);
}

// ── Context menu ────────────────────────────────────────────────────────────

function showEntryMenu(x, y) {
  const e = selectedEntry();
  if (!e) return;
  showMenu(x, y, [
    { label: 'Copy Username', key: 'Ctrl+B', disabled: !e.username, action: () => copyField('username') },
    { label: 'Copy Password', key: 'Ctrl+C', disabled: !e.hasPassword, action: () => copyField('password') },
    { label: 'Copy URL', key: 'Ctrl+U', disabled: !e.url, action: () => copyField('url') },
    { label: 'Copy Title', disabled: !e.title, action: () => copyField('title') },
    { label: 'Copy Notes', disabled: !e.notes, action: () => copyField('notes') },
    { sep: true },
    { label: 'Open URL', key: 'Ctrl+Shift+U', disabled: !e.url, action: openSelectedUrl },
    { sep: true },
    { label: 'Edit Entry…', key: 'Ctrl+E', action: () => openEntryForm(e) },
    { label: 'Clone Entry', key: 'Ctrl+D', action: cloneSelected },
    { label: 'Delete Entry…', key: 'Del', action: deleteSelected },
    { sep: true },
    { label: 'New Entry…', key: 'Ctrl+N', action: () => openEntryForm(null) },
  ]);
}

function showMenu(x, y, items) {
  const menu = $('context-menu');
  menu.innerHTML = '';
  for (const it of items.filter(Boolean)) {
    if (it.sep) { menu.appendChild(el('div', { class: 'menu-sep' })); continue; }
    const row = el('div', { class: 'menu-item' + (it.disabled ? ' disabled' : ''), role: 'menuitem' }, [
      el('span', { class: 'menu-check', text: it.checked ? '✓' : '' }),
      el('span', { class: 'menu-label', text: it.label }),
      el('span', { class: 'menu-key', text: keyLabel(it.key || '') }),
    ]);
    if (!it.disabled) row.addEventListener('mouseup', () => { hideMenu(); it.action(); });
    menu.appendChild(row);
  }
  menu.classList.remove('hidden');
  const r = menu.getBoundingClientRect();
  menu.style.left = `${Math.min(x, window.innerWidth - r.width - 4)}px`;
  menu.style.top = `${Math.min(y, window.innerHeight - r.height - 4)}px`;
}

function hideMenu() {
  $('context-menu').classList.add('hidden');
}

function isMenuOpen() {
  return !$('context-menu').classList.contains('hidden');
}

document.addEventListener('mousedown', (ev) => { if (isMenuOpen() && !ev.target.closest('#context-menu')) hideMenu(); }, true);
window.addEventListener('blur', hideMenu);
window.addEventListener('resize', hideMenu);

// ── Splitters ───────────────────────────────────────────────────────────────

function initSplitters() {
  $('group-pane').style.width = `${prefs.groupPaneWidth}px`;
  $('preview').style.height = `${prefs.previewHeight}px`;
  drag($('splitter-groups'), 'col-resize', (start, ev) => {
    const w = Math.max(140, Math.min(520, start.w + ev.clientX - start.x));
    $('group-pane').style.width = `${w}px`;
    prefs.groupPaneWidth = w;
  }, () => ({ x: 0, w: $('group-pane').getBoundingClientRect().width }));
  drag($('splitter-preview'), 'row-resize', (start, ev) => {
    const h = Math.max(90, Math.min(window.innerHeight - 220, start.h - (ev.clientY - start.y)));
    $('preview').style.height = `${h}px`;
    prefs.previewHeight = h;
  }, () => ({ y: 0, h: $('preview').getBoundingClientRect().height }));
}

function drag(handle, cursor, onMove, getStart) {
  handle.addEventListener('mousedown', (ev) => {
    ev.preventDefault();
    const start = { ...getStart(), x: ev.clientX, y: ev.clientY };
    document.body.style.cursor = cursor;
    handle.classList.add('dragging');
    const move = (e) => onMove(start, e);
    const up = () => {
      document.body.style.cursor = '';
      handle.classList.remove('dragging');
      document.removeEventListener('mousemove', move);
      document.removeEventListener('mouseup', up);
      savePrefs();
    };
    document.addEventListener('mousemove', move);
    document.addEventListener('mouseup', up);
  });
}

// ── Search ──────────────────────────────────────────────────────────────────

function focusSearch() {
  if (currentView !== 'browser') return;
  $('search').focus();
  $('search').select();
}

function clearSearch() {
  $('search').value = '';
  renderTree();
  renderEntries();
}

function onSearchKey(ev) {
  if (ev.key === 'Escape') {
    ev.preventDefault();
    ev.stopPropagation();
    if ($('search').value) clearSearch();
    else focusTable();
  } else if (ev.key === 'ArrowDown' || ev.key === 'Enter') {
    ev.preventDefault();
    focusTable();
    if (ev.key === 'ArrowDown' && visible.length) selectEntry(visible[0].uuid, { scroll: true });
  }
}

// ── Keyboard shortcuts (same keys as KeePassXC) ─────────────────────────────

const SHORTCUTS = [
  ['Open database', 'Ctrl+O'],
  ['New database', 'Ctrl+Shift+N'],
  ['Lock database', 'Ctrl+L'],
  ['Lock all databases', 'Ctrl+Shift+L'],
  ['Close (lock) database', 'Ctrl+W'],
  ['Database settings', 'Ctrl+Shift+,'],
  ['Sync settings', 'Ctrl+,'],
  ['Save database (saved on every change)', 'Ctrl+S'],
  ['Quit', 'Ctrl+Q'],
  ['New entry', 'Ctrl+N'],
  ['Edit entry', 'Enter or Ctrl+E'],
  ['Delete entry', 'Del'],
  ['Clone entry', 'Ctrl+D'],
  ['Copy username', 'Ctrl+B'],
  ['Copy password', 'Ctrl+C'],
  ['Copy URL', 'Ctrl+U'],
  ['Open URL', 'Ctrl+Shift+U'],
  ['Toggle passwords hidden', 'Ctrl+Shift+C'],
  ['Toggle usernames hidden', 'Ctrl+Shift+B'],
  ['Minimize window', 'Ctrl+M'],
  ['Focus groups', 'F1'],
  ['Focus entries (edit if focused)', 'F2'],
  ['Focus search', 'F3 or Ctrl+F'],
  ['Clear search', 'Esc'],
  ['Show keyboard shortcuts', 'Ctrl+/'],
];

function initShortcuts() {
  if (IS_MAC) {
    for (const node of document.querySelectorAll('[title*="Ctrl+"]')) node.title = keyLabel(node.title);
    $('search').placeholder = keyLabel($('search').placeholder);
  }
  const table = $('shortcuts-table');
  for (const [label, key] of SHORTCUTS) table.appendChild(el('tr', {}, [el('td', { text: label }), el('td', { class: 'kbd-cell' }, [el('kbd', { text: keyLabel(key) })])]));
  $('shortcuts-modal').addEventListener('mousedown', (ev) => { if (ev.target === $('shortcuts-modal')) toggleShortcuts(false); });
  document.querySelector('[data-close-shortcuts]').addEventListener('click', () => toggleShortcuts(false));
  document.addEventListener('keydown', onGlobalKey);
}

function toggleShortcuts(show) {
  $('shortcuts-modal').classList.toggle('hidden', !show);
}

function inTextField(target) {
  return target && (target.tagName === 'TEXTAREA' || target.tagName === 'SELECT' || (target.tagName === 'INPUT' && !['checkbox', 'radio', 'button'].includes(target.type)));
}

function onGlobalKey(ev) {
  const ctrl = ev.ctrlKey || ev.metaKey;
  const key = ev.key.length === 1 ? ev.key.toLowerCase() : ev.key;
  const shift = ev.shiftKey;
  const unlocked = Boolean(vaultStatus && vaultStatus.initialized && !vaultStatus.locked);
  const target = ev.target;
  const typing = inTextField(target);
  const run = (fn) => { ev.preventDefault(); fn(); };

  if (isMenuOpen()) { if (key === 'Escape') run(hideMenu); return; }
  if (!$('shortcuts-modal').classList.contains('hidden')) { if (key === 'Escape') run(() => toggleShortcuts(false)); return; }
  if (isImportModalOpen()) return; // the import popup handles its own keys

  // Anywhere
  if (ctrl && key === '/') return run(() => toggleShortcuts(true));
  if (ctrl && !shift && key === 'q') return run(() => window.api.windowAction('quit'));
  if (ctrl && !shift && key === 'm') return run(() => window.api.windowAction('minimize'));
  if (ctrl && !shift && key === 'o') return run(openDatabase);
  if (ctrl && shift && key === 'n') return run(newDatabase);

  if (currentView === 'form') {
    if (key === 'Escape') return run(cancelForm);
    if (ctrl && (key === 's' || key === 'Enter')) return run(saveForm);
    if (key === 'Enter' && !shift && target.tagName === 'INPUT') return run(saveForm);
    return;
  }
  if (currentView === 'sync' || currentView === 'dbinfo') {
    if (key === 'Escape' && !typing) return run(closePage);
    if (key === 'Escape' && typing) { target.blur(); return run(closePage); }
  }
  if (!unlocked) return;

  if (ctrl && !shift && (key === 'l' || key === 'w')) return run(() => doLock());
  if (ctrl && shift && key === 'l') return run(() => doLock({ all: true }));
  if (ctrl && shift && (key === ',' || key === '<')) return run(openDbInfoPanel);
  if (ctrl && !shift && key === ',') return run(openSyncPanel);
  if (ctrl && !shift && key === 's') return run(() => setStatus('Every change is already saved to the .kdbx file.', 3000));
  if (currentView !== 'browser') return;

  if ((ctrl && !shift && key === 'f') || key === 'F3') return run(focusSearch);
  if (key === 'F1') return run(() => { if (document.activeElement === $('group-tree')) return; $('group-tree').focus(); });
  if (key === 'F2') {
    return run(() => {
      if (document.activeElement === $('entry-table-wrap') && selectedEntry()) openEntryForm(selectedEntry());
      else focusTable();
    });
  }
  if (ctrl && !shift && key === 'n') return run(() => openEntryForm(null));
  if (ctrl && shift && key === 'c') return run(toggleShowPasswords);
  if (ctrl && shift && key === 'b') return run(toggleMaskUsernames);

  // Entry actions. In the search box Ctrl+C still copies a text selection.
  const hasSel = typing && target.selectionStart !== target.selectionEnd;
  if (!selectedEntry()) return;
  if (ctrl && !shift && key === 'c' && !hasSel) return run(() => copyField('password'));
  if (ctrl && !shift && key === 'b') return run(() => copyField('username'));
  if (ctrl && !shift && key === 'u') return run(() => copyField('url'));
  if (ctrl && shift && key === 'u') return run(openSelectedUrl);
  if (ctrl && !shift && key === 'e') return run(() => openEntryForm(selectedEntry()));
  if (ctrl && !shift && key === 'd') return run(cloneSelected);
  if (!typing && !ctrl && key === 'Delete') return run(deleteSelected);
  if (!typing && !ctrl && key === 'Enter' && target === $('entry-table-wrap')) return run(() => openEntryForm(selectedEntry()));
}

// ── Open / create database ──────────────────────────────────────────────────

async function openDatabase() {
  const res = await window.api.chooseKdbxFile({ mode: 'open' });
  if (res && res.ok) {
    clearVaultState();
    selectedGroup = '';
    await loadEntries({ reload: true });
  }
}

async function newDatabase() {
  const res = await window.api.chooseKdbxFile({ mode: 'create' });
  if (res && res.ok) $('setup-dbpath').value = res.dbPath;
  showView('setup');
}

function updateSetupHwFields() {
  const enroll = $('setup-enroll-hw').checked;
  $('setup-hw-modes').classList.toggle('disabled', !enroll);
  document.querySelectorAll('input[name="setup-hw-mode"]').forEach(r => { r.disabled = !enroll; });
  const mode = document.querySelector('input[name="setup-hw-mode"]:checked')?.value || 'either';
  $('setup-pw-fields').classList.toggle('hidden', enroll && mode === 'hw-only');
}

// ── Unlock / lock ───────────────────────────────────────────────────────────

/** Why a database locked on its own, in words; '' when it was locked by hand. */
function lockMessage(reason, autoLock = {}) {
  const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;
  switch (reason) {
    case 'idle': return `Locked after ${plural(Number(autoLock.idleMinutes) || 0, 'minute', 'minutes')} without use.`;
    case 'max-age': return `Locked ${plural(Number(autoLock.maxHours) || 0, 'hour', 'hours')} after it was unlocked.`;
    case 'screen-lock': return 'Locked when the screen locked.';
    case 'suspend': return 'Locked when the computer went to sleep.';
    case 'key-removed': return 'Locked when the security key was removed.';
    case 'elsewhere': return 'Locked by another RobOS app.';
    default: return '';
  }
}

function renderUnlockPanel(st) {
  $('unlock-error').classList.add('hidden');
  const notice = lockMessage(st.lockedReason, st.autoLock);
  $('unlock-notice').textContent = notice && st.lockedAt ? `${notice} (${fmtTime(st.lockedAt)})` : notice;
  $('unlock-notice').classList.toggle('hidden', !notice);
  const b = st.fido2Binding || {};
  if (st.fido2Enrolled) {
    $('unlock-hw-title').textContent = `Security key: ${b.deviceName || 'FIDO2 key'}`;
    $('unlock-hw-desc').textContent = b.requireBoth2FA
      ? 'Needs the password above and a touch of the key.'
      : (b.hardwareOnly ? 'This database opens with the key only.' : 'Touch the key to unlock, or use the password.');
  } else {
    $('unlock-hw-title').textContent = st.hardwareKeyConnected ? `${st.hardwareKeyName} connected` : 'Security key';
    $('unlock-hw-desc').textContent = 'No key enrolled. Add one later in Database Settings.';
  }
  $('btn-unlock-hw').disabled = !st.fido2Enrolled;
}

async function doUnlockHardwareKey() {
  const errEl = $('unlock-error');
  errEl.classList.add('hidden');
  const btn = $('btn-unlock-hw');
  btn.disabled = true;
  btn.textContent = 'Touch your key…';
  const res = await window.api.unlockWithHardwareKey({ masterPassword: $('unlock-pw').value, pin: $('unlock-pin').value });
  $('touch-banner').classList.add('hidden');
  btn.disabled = false;
  btn.textContent = 'Unlock with Security Key';
  if (res.ok) {
    $('unlock-pw').value = '';
    await loadEntries();
  } else {
    if (res.needsPin) $('unlock-pin-wrap').classList.remove('hidden');
    errEl.textContent = res.error || 'Security key unlock failed.';
    errEl.classList.remove('hidden');
  }
}

async function doUnlockPassword() {
  const errEl = $('unlock-error');
  errEl.classList.add('hidden');
  const masterPassword = $('unlock-pw').value;
  if (!masterPassword) {
    errEl.textContent = 'Enter the database password, or unlock with your security key.';
    errEl.classList.remove('hidden');
    return;
  }
  const btn = $('btn-unlock-pw');
  btn.disabled = true;
  btn.textContent = 'Unlocking…';
  const res = await window.api.unlockWithPassword({ masterPassword });
  btn.disabled = false;
  btn.textContent = 'Unlock';
  if (res.ok) {
    $('unlock-pw').value = '';
    await loadEntries();
  } else {
    errEl.textContent = res.error || 'Failed to unlock the database.';
    errEl.classList.remove('hidden');
    $('unlock-pw').select();
  }
}

async function doLock({ all = false } = {}) {
  await window.api.lockStore({ all });
  clearVaultState();
  stopClipboardCountdown();
  await loadEntries();
  setStatus(all ? 'All databases locked.' : 'Database locked.', 3000);
}

// ── Add / edit entry ────────────────────────────────────────────────────────

function initEntryForm() {
  $('btn-gen-inline').addEventListener('click', generateInlinePassword);
  $('btn-toggle-form-pw').addEventListener('click', () => toggleInputMask('form-pw', 'btn-toggle-form-pw'));
  $('form-pw').addEventListener('input', updateStrength);
  $('btn-form-save').addEventListener('click', saveForm);
  $('btn-form-cancel').addEventListener('click', cancelForm);
}

function fillGroupSelect(value) {
  const sel = $('form-group');
  sel.innerHTML = '';
  const tree = buildGroupTree();
  const walk = (n, depth) => {
    sel.appendChild(el('option', { value: n.path }, ['   '.repeat(depth) + n.name]));
    n.children.forEach(c => walk(c, depth + 1));
  };
  walk(tree, 0);
  sel.value = value || '';
}

async function openEntryForm(entry) {
  if (!vaultStatus || vaultStatus.locked) return;
  $('form-error').classList.add('hidden');
  $('form-pw').type = 'password';
  $('btn-toggle-form-pw').classList.remove('on');
  if (entry) {
    const full = await window.api.getEntry({ uuid: entry.uuid });
    if (!full.ok) { setStatus(full.error || 'Could not read the entry.', 4000); return; }
    editing = entry;
    $('form-title').textContent = `Edit Entry - ${entry.title}`;
    $('form-title-input').value = entry.title || '';
    fillGroupSelect(entry.group);
    $('form-username').value = full.username || '';
    $('form-pw').value = full.password || '';
    $('form-url').value = full.url || '';
    $('form-notes').value = full.notes || '';
  } else {
    editing = null;
    $('form-title').textContent = 'Add Entry';
    $('form-title-input').value = '';
    fillGroupSelect($('search').value.trim() ? '' : selectedGroup);
    $('form-username').value = '';
    $('form-pw').value = '';
    $('form-url').value = '';
    $('form-notes').value = '';
  }
  updateStrength();
  showView('form');
  $('form-title-input').focus();
}

function updateStrength() {
  const pw = $('form-pw').value;
  let pool = 0;
  if (/[a-z]/.test(pw)) pool += 26;
  if (/[A-Z]/.test(pw)) pool += 26;
  if (/[0-9]/.test(pw)) pool += 10;
  if (/[^a-zA-Z0-9]/.test(pw)) pool += 33;
  const bits = pw ? Math.round(pw.length * Math.log2(Math.max(pool, 2))) : 0;
  const [label, cls] = bits >= 100 ? ['Excellent', 'excellent'] : bits >= 75 ? ['Good', 'good'] : bits >= 50 ? ['Weak', 'weak'] : ['Poor', 'poor'];
  $('form-entropy-bar').className = pw ? cls : '';
  $('form-entropy-bar').style.width = `${Math.min(100, bits)}%`;
  $('form-entropy-text').textContent = pw ? `Password quality: ${label} (${bits} bits)` : '';
}

async function generateInlinePassword() {
  const len = parseInt($('form-gen-len').value, 10) || 32;
  const res = await window.api.generatePassword({ length: len });
  if (res.ok) {
    $('form-pw').value = res.password;
    updateStrength();
  } else {
    showFormError(res.error || 'Could not generate a password.');
  }
}

function showFormError(text) {
  $('form-error').textContent = text;
  $('form-error').classList.toggle('hidden', !text);
}

async function saveForm() {
  const title = $('form-title-input').value.trim();
  const group = $('form-group').value;
  if (!title) { showFormError('Enter a title.'); $('form-title-input').focus(); return; }
  if (title.includes('/')) { showFormError('A title cannot contain "/".'); return; }
  const entryPath = group ? `${group}/${title}` : title;
  if (vault.entries.some(e => e.path === entryPath && (!editing || e.uuid !== editing.uuid))) {
    showFormError(`"${title}" already exists in this group.`);
    return;
  }
  const btn = $('btn-form-save');
  btn.disabled = true;
  btn.textContent = 'Saving…';
  const res = await window.api.saveEntry({
    entryPath,
    originalPath: editing ? editing.path : undefined,
    username: $('form-username').value.trim(),
    password: $('form-pw').value,
    url: $('form-url').value.trim(),
    notes: $('form-notes').value,
  });
  btn.disabled = false;
  btn.textContent = 'OK';
  if (!res.ok) { showFormError(res.error || 'Failed to save the entry.'); return; }
  $('form-pw').value = '';
  showView('browser');
  await refreshTree();
  const saved = vault.entries.find(e => e.path === res.entryPath);
  if (saved) {
    if (!inGroup(saved, selectedGroup) && !$('search').value.trim()) selectGroup(saved.group);
    selectEntry(saved.uuid, { scroll: true });
  }
  setStatus(editing ? `Saved "${title}".` : `Added "${title}".`, 3000);
  editing = null;
  focusTable();
}

function cancelForm() {
  editing = null;
  $('form-pw').value = '';
  showView('browser');
  focusTable();
}

// ── Create database ─────────────────────────────────────────────────────────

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
    if (!pw) { errEl.textContent = 'Enter a password (or choose "Security key only").'; errEl.classList.remove('hidden'); return; }
    if (pw !== pw2) { errEl.textContent = 'The passwords do not match.'; errEl.classList.remove('hidden'); return; }
  }

  const btn = $('btn-setup-init');
  btn.disabled = true;
  progress.classList.remove('hidden');
  progress.textContent = enrollHw ? 'Touch your security key when it flashes (twice)…' : 'Creating the database…';
  const res = await window.api.initStore({ dbPath, masterPassword: pw, enrollHardwareKey: enrollHw, hardwareOnly, requireBoth2FA });
  btn.disabled = false;
  progress.classList.add('hidden');
  $('touch-banner').classList.add('hidden');
  if (res.ok) {
    $('setup-pw').value = '';
    $('setup-pw2').value = '';
    await loadEntries({ reload: true });
  } else {
    errEl.textContent = res.error || 'Failed to create the database.';
    errEl.classList.remove('hidden');
  }
}

// ── Database settings ───────────────────────────────────────────────────────

// ── Auto-lock settings (Database Settings) ─────────────────────────────────

function initAutoLockSettings() {
  const save = async () => {
    const patch = {
      idleMinutes: $('al-idle-on').checked ? Math.max(1, Number($('al-idle').value) || 30) : 0,
      maxHours: $('al-max-on').checked ? Math.max(1, Number($('al-max').value) || 12) : 0,
      onScreenLock: $('al-screen').checked,
      onSuspend: $('al-suspend').checked,
    };
    const res = await window.api.autoLockSet(patch);
    if (res && res.status) {
      updateHeaderStatus(res.status);
      if (res.status.locked) { await loadEntries(); return; }
    }
    renderAutoLock(res && res.autoLock, res && res.status);
  };
  for (const id of ['al-idle-on', 'al-max-on', 'al-screen', 'al-suspend', 'al-idle', 'al-max']) {
    $(id).addEventListener('change', save);
  }
}

function renderAutoLock(a, st) {
  if (!a) return;
  $('al-idle-on').checked = a.idleMinutes > 0;
  $('al-idle').value = a.idleMinutes > 0 ? a.idleMinutes : 30;
  $('al-idle').disabled = !(a.idleMinutes > 0);
  $('al-max-on').checked = a.maxHours > 0;
  $('al-max').value = a.maxHours > 0 ? a.maxHours : 12;
  $('al-max').disabled = !(a.maxHours > 0);
  $('al-screen').checked = Boolean(a.onScreenLock);
  $('al-suspend').checked = Boolean(a.onSuspend);
  const parts = [];
  if (st && st.unlockedAt) parts.push(`Unlocked ${fmtTime(st.unlockedAt)}${st.unlockedVia ? ` with ${st.unlockedVia === 'hardware-key' ? 'the security key' : 'the password'}` : ''}.`);
  if (st && st.locksAt) {
    parts.push(st.locksBecause === 'max-age'
      ? `Locks at ${fmtTime(st.locksAt)}, ${a.maxHours} hours after unlocking.`
      : `Locks at ${fmtTime(st.locksAt)} unless it is used before then.`);
  }
  else if (st && st.unlocked) parts.push('No time limit: stays unlocked until you lock it or restart.');
  $('al-status').textContent = parts.join(' ');
}

async function openDbInfoPanel() {
  const st = await window.api.getVaultStatus();
  updateHeaderStatus(st);
  if (!st.initialized) { showView('setup'); return; }
  if (st.locked) { renderUnlockPanel(st); showView('unlock'); return; }
  showView('dbinfo');
  const table = $('dbinfo-table');
  table.innerHTML = '';
  const row = (k, v) => table.appendChild(el('tr', {}, [el('td', { class: 'k', text: k }), el('td', { text: v == null ? '' : String(v) })]));
  row('File', st.dbPath);
  row('Size', fmtBytes(st.sizeBytes));
  row('Modified', fmtTime(st.modifiedAt));
  row('Entries', vault.entries.length);
  row('Groups', vault.groups.length);
  const infoRes = await window.api.getDbInfo();
  if (infoRes.ok) {
    for (const [k, v] of Object.entries(infoRes.info || {})) row(k, v);
  } else {
    row('Details', infoRes.error);
  }
  renderAutoLock(st.autoLock, st);
  $('dbinfo-key').textContent = st.fido2Enrolled
    ? `Enrolled: ${st.fido2Binding.deviceName}${st.fido2Binding.requireBoth2FA ? ' (key and password)' : st.fido2Binding.hardwareOnly ? ' (key only)' : ' (key or password)'}, since ${fmtTime(st.fido2Binding.enrolledAt)}`
    : 'No security key enrolled on this database.';
}

async function doBindHardwareKeyNow() {
  const statusEl = $('bind-status');
  statusEl.classList.remove('hidden');
  statusEl.textContent = 'Touch your security key when it flashes (twice)…';
  const res = await window.api.enrollHardwareKey({ requireBoth2FA: $('bind-2fa').checked });
  $('touch-banner').classList.add('hidden');
  if (res.ok) {
    await openDbInfoPanel();
    statusEl.classList.remove('hidden');
    statusEl.textContent = 'Security key enrolled. You can now unlock this database with one touch.';
  } else {
    statusEl.textContent = res.error || 'Enrolling the key failed.';
  }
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
      ? el('button', { class: 'btn', text: 'Import All', onclick: (ev) => { ev.stopPropagation(); setImportSource(c.dbPath); runImport(false); } })
      : el('button', { class: 'btn', text: 'Select', onclick: (ev) => { ev.stopPropagation(); setImportSource(c.dbPath); $('import-src-pw').focus(); } });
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
    : (res.changed ? res.message : res.message);
  box.appendChild(el('div', { class: 'result-title', text: title }));
  if (res.changes.length) {
    box.appendChild(summaryPills(res.summary));
    box.appendChild(renderChangeList(res.changes));
  }
  if (res.dryRun && res.wouldChange) {
    box.appendChild(el('div', { class: 'btn-row-spread' }, [
      el('button', { class: 'btn btn-default', text: 'Import All Now', onclick: () => runImport(false) }),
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
    if (!$('view-sync').classList.contains('hidden')) refreshSyncLink();
  });
}

function setSyncDot(kind, title) {
  const dot = $('sync-dot');
  dot.className = `sync-dot${kind ? ' ' + kind : ''}`;
  if (title) $('btn-sync').title = title;
}

async function refreshSyncDot() {
  const st = await window.api.syncStatus();
  if (!st || !st.configured) { setSyncDot('', 'Sync with RobOS Server'); return; }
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
    setMsg('sync-conn-status', `Connected to ${res.serverUrl}: ${res.vaultCount} vault(s) on the server.`, 'ok');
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
    case 'published': return `Published as "${res.vault.name}" (revision ${rev}).`;
    case 'uploaded': return `Uploaded your changes as revision ${rev}.`;
    case 'downloaded': return `Downloaded revision ${rev} from the server.`;
    case 'up-to-date': return 'Already up to date.';
    case 'restored': return `Restored revision ${res.restoredRevision}; it is now server revision ${rev}. Previous local copy: ${res.backupPath || 'none'}`;
    case 'merged': {
      const total = (res.merges || []).reduce((n, m) => n + m.changes.length, 0);
      const fromDrive = (res.merges || []).some((m) => m.source === 'google-drive');
      return `Merged ${total} change(s) from the server${fromDrive ? ' and the copy edited in Google Drive' : ''} with yours and uploaded revision ${rev}.`;
    }
    default: return 'Done.';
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
      linkedHere ? null : el('button', { class: 'btn', text: 'Link', onclick: () => doLinkRemote(v) }),
      el('button', { class: 'btn', text: 'Rename', onclick: () => startRename(v, nameBox) }),
      el('button', { class: 'btn', text: 'Google Drive…', title: 'Mirror this vault to Google Drive', onclick: () => openDrivePanel(v) }),
      el('button', { class: 'btn', text: 'History', onclick: () => showHistory(v) }),
      el('button', { class: 'btn', text: 'Save As…', onclick: () => doDownloadRevision(v, null) }),
      el('button', { class: 'btn btn-danger', text: 'Delete', title: 'Delete from server', onclick: () => doDeleteRemote(v) }),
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
  nameBox.appendChild(el('button', { class: 'btn', text: 'Save', onclick: save }));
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
  if (res.ok) setMsg('sync-action-status', `Saved revision ${res.revision} to ${res.dbPath}. Use Import… to pull entries from it.`, 'ok');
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
        linkedHere && !isLatest ? el('button', { class: 'btn', text: '⟲ Restore', onclick: () => doRestoreRevision(v, r.revision) }) : null,
        el('button', { class: 'btn', text: 'Save As…', onclick: () => doDownloadRevision(v, r.revision) }),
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
    if (linkedHere) incBox.appendChild(el('button', { class: 'btn', text: 'Merge Now', onclick: async () => { await doSyncNow(); } }));
    incBox.appendChild(el('button', { class: 'btn btn-danger', text: 'Discard', onclick: () => discardDriveIncoming(v) }));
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
    case 'created': return `Created ${g.folderName || 'Google Drive'} / ${g.fileName}. Open it from Google Drive in your phone's KeePass app with this vault's master password.`;
    case 'pushed': return `Sent revision ${g.syncedRevision} to Google Drive.`;
    case 'imported': return `Brought in the changes made in Google Drive as server revision ${vault.revision}. Sync Now downloads them here.`;
    case 'incoming': return '⚠ The Google Drive copy differs from the server copy. Sync a linked keystore to merge the two; until then the Drive file is left as it is.';
    case 'waiting-merge': return 'Waiting for a desktop to merge the Google Drive copy.';
    case 'in-sync': case 'up-to-date': return 'Google Drive and the server match.';
    case 'invalid': return 'The Drive file is not a .kdbx database any more; it was left alone.';
    default: return 'Done.';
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
  setMsg('drive-import-status', `Created server vault "${res.vault.name}" from ${res.vault.googleDrive.fileName}. Click Link on it to use it in this keystore, or open it on another device.`, 'ok');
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
