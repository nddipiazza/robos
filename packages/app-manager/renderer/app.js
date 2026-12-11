'use strict';
const api = window.robosManager, $ = id => document.getElementById(id);
let state = { installed: {}, busy: false }, selected = new Set(), view = 'all', previewToken = 0;
// Run from source: the clone, the clones found on this computer and each app's *FS entry.
let source = { clone: null, candidates: [], apps: [] }, sourceBusy = false, choosingClone = false;
const bytes = n => n < 1024 ** 2 ? `${Math.ceil(n / 1024)} KB` : `${(n / 1024 ** 2).toFixed(1)} MB`;
const notice = message => { $('notice').textContent = message; };
const attempt = async work => { try { return await work(); } catch (error) { notice(error.message.replace(/^Error invoking remote method '[^']+': Error: /, '')); } };
const element = (tag, text, className) => { const el = document.createElement(tag); if (text) el.textContent = text; if (className) el.className = className; return el; };
function scope() {
  if (view === 'source') return source.apps;
  const entries = new Map(Object.values(state.installed).filter(item => item.kind === 'app').map(item => [item.id, item]));
  for (const item of state.catalog?.components || []) if (item.kind === 'app') entries.set(item.id, item);
  return [...entries.values()].filter(item => (view !== 'installed' || state.installed[item.id]) &&
    (view !== 'updates' || state.catalog && state.installed[item.id] && state.installed[item.id].sha256 !== item.sha256));
}
function visible() { const query = $('search').value.toLowerCase(); return scope().filter(item => `${item.label} ${item.description || ''} ${item.group}`.toLowerCase().includes(query)); }
function installedSelection() { return [...selected].filter(id => state.installed[id]?.kind === 'app'); }
const sourceSelection = on => [...selected].filter(id => source.apps.some(app => app.id === id && app.shortcut !== on));
const shortPath = dir => dir.replace(/^\/home\/[^/]+|^\/Users\/[^/]+|^[A-Z]:\\Users\\[^\\]+/, '~');
async function changeSource(work, message) {
  sourceBusy = true; render(); notice(message || '');
  try { source = await work(); notice(source.error || ''); }
  catch (error) { notice(error.message.replace(/^Error invoking remote method '[^']+': Error: /, '')); }
  finally { sourceBusy = false; render(); }
}
const setFs = (ids, on) => changeSource(() => api.sourceSet(ids, on), on
  ? `Adding ${ids.length === 1 ? 'the *FS entry' : `${ids.length} *FS entries`}… (the first time also downloads the shared Electron, which takes a minute)`
  : `Removing ${ids.length === 1 ? 'the *FS entry' : `${ids.length} *FS entries`}…`).then(() => { if (!sourceBusy) ids.forEach(id => selected.delete(id)); render(); });
function renderSourceSetup() {
  const panel = element('div', '', 'source-setup');
  panel.append(element('h2', 'Run apps from your RobOS clone'),
    element('p', 'Each app gets an "*FS" entry in the app grid that runs it straight from your git clone. After a git pull, open the app again to run the new code: nothing to reinstall. An app sets up its own dependencies the first time it opens, and again when a pull changes them.'));
  const use = dir => changeSource(async () => { const value = await api.sourceUse(dir); choosingClone = false; return value; });
  const choices = element('div', '', 'choices');
  for (const dir of source.candidates) { const button = element('button', `Use ${shortPath(dir)}`); button.disabled = sourceBusy; button.onclick = () => use(dir); choices.append(button); }
  if (!source.candidates.length) panel.append(element('p', 'No clone found in ~/source, ~/src, ~/code or your home folder. Clone github.com/nddipiazza/robos, then enter its folder here.'));
  // A typed path, not a native folder picker: it stays in this window and anything can fill it in.
  const row = element('div', '', 'path-row'), input = element('input'); input.type = 'text'; input.id = 'clone-path';
  input.placeholder = '~/source/robos'; input.value = source.clone ? shortPath(source.clone) : ''; input.setAttribute('aria-label', 'Folder of your RobOS clone');
  const go = element('button', 'Use this folder'); go.id = 'clone-use'; go.disabled = sourceBusy;
  go.onclick = () => use(input.value); input.onkeydown = event => { if (event.key === 'Enter') go.click(); };
  row.append(input, go);
  if (source.candidates.length) panel.append(choices);
  panel.append(row);
  if (source.clone) { const cancel = element('button', 'Cancel', 'subtle'); cancel.onclick = () => { choosingClone = false; render(); }; panel.append(cancel); }
  $('tree').append(panel);
}
function checkbox(items) {
  const box = document.createElement('input'); box.type = 'checkbox'; box.disabled = state.busy;
  const n = items.filter(item => selected.has(item.id)).length;
  box.checked = n > 0 && n === items.length; box.indeterminate = n > 0 && n < items.length;
  box.onchange = () => { items.forEach(item => box.checked ? selected.add(item.id) : selected.delete(item.id)); render(); };
  return box;
}
function render() {
  const open = new Map(Array.from($('tree').querySelectorAll('details')).map(node => [node.dataset.group, node.open]));
  $('tree').replaceChildren();
  const order = ['Everyday & business', 'Developer tools', 'AI & agents', 'Games & game tools', 'System & security'];
  const apps = view === 'source' && choosingClone ? [] : visible(), groups = [...new Set(apps.map(item => item.group))].sort((a, b) => (order.indexOf(a) < 0 ? 99 : order.indexOf(a)) - (order.indexOf(b) < 0 ? 99 : order.indexOf(b)) || a.localeCompare(b));
  for (const group of groups) {
    const items = apps.filter(item => item.group === group), details = element('details'); details.open = open.get(group) ?? true; details.dataset.group = group;
    const summary = element('summary'), label = element('label');
    label.onclick = event => event.stopPropagation(); label.append(checkbox(items), document.createTextNode(group));
    summary.append(label, element('span', `(${items.length})`, 'group-count')); details.append(summary);
    for (const item of items) {
      const row = element('div', '', 'app'); row.dataset.id = item.id;
      const label = element('label'), box = checkbox([item]); box.setAttribute('aria-label', `Select ${item.label}`);
      const copy = element('span', '', 'copy'); copy.append(element('strong', item.label), element('small', item.description || 'RobOS desktop application')); copy.title = item.description || item.label;
      const icon = element('span', '', 'app-icon');
      if (typeof item.iconSvg === 'string' && item.iconSvg.length < 16000) { const image = element('img'); image.alt = ''; image.src = `data:image/svg+xml,${encodeURIComponent(item.iconSvg)}`; icon.append(image); }
      else { const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); svg.setAttribute('viewBox', '0 0 20 20'); const rect = document.createElementNS(svg.namespaceURI, 'rect'); for (const [key, value] of Object.entries({ x: 3, y: 3, width: 14, height: 14, rx: 3 })) rect.setAttribute(key, value); svg.append(rect); icon.append(svg); }
      label.append(box, icon, copy); row.append(label);
      const actions = element('div', '', 'app-actions'), current = state.installed[item.id];
      if (view === 'source') {
        row.append(element('span', item.shortcut ? 'On' : '—', `version${item.shortcut ? ' fs-on' : ''}`), element('span', item.ready ? 'Ready' : 'Sets up on open', 'version'), element('span', '', 'size'));
        const button = element('button', item.shortcut ? 'Remove *FS' : 'Add *FS'); button.disabled = sourceBusy;
        if (item.shortcut) button.className = 'remove';
        button.title = item.shortcut ? `Remove "${item.name}" from the app grid` : `Add "${item.name}" to the app grid`;
        button.onclick = () => setFs([item.id], !item.shortcut); actions.append(button);
        row.append(actions); details.append(row); continue;
      }
      row.append(element('span', current?.version || '—', 'version'), element('span', item.version, `version${current && current.sha256 !== item.sha256 ? ' available' : ''}`), element('span', bytes(item.bytes), 'size'));
      if (current) {
        for (const [text, fn] of [['Open', () => api.launch(item.id)], ['Uninstall', () => api.uninstall(item.id)]]) {
          const button = element('button', text); button.disabled = state.busy;
          if (text === 'Uninstall') button.className = 'remove';
          button.onclick = () => attempt(async () => { const result = await fn(); if (result?.cancelled) return; if (result?.installed) { state = result; selected.delete(item.id); render(); } else if (text === 'Open') notice(`Opened ${item.label}.`); }); actions.append(button);
        }
      }
      row.append(actions); details.append(row);
    }
    $('tree').append(details);
  }
  if (view === 'source' && (!source.clone || choosingClone)) renderSourceSetup();
  else if (!apps.length) $('tree').append(element('p', view === 'source' ? (sourceBusy ? 'Reading your clone…' : 'No apps match this view.') : state.catalog ? 'No apps match this view.' : 'The app catalog is unavailable. Use Refresh catalog to try again.', 'empty'));
  const fsCount = source.apps.filter(app => app.shortcut).length;
  $('source-count').textContent = fsCount ? fsCount : '';
  $('source-bar').hidden = view !== 'source' || !source.clone || choosingClone; $('source-clone').textContent = source.clone ? shortPath(source.clone) : ''; $('source-clone').title = source.clone || '';
  $('source-change').disabled = sourceBusy;
  $('source').classList.toggle('active', view === 'source');
  $('col-installed').textContent = view === 'source' ? '*FS entry' : 'Installed';
  $('col-available').textContent = view === 'source' ? 'Dependencies' : 'Available';
  $('col-size').textContent = view === 'source' ? '' : 'Download';
  $('count').textContent = Object.values(state.installed).filter(item => item.kind === 'app').length;
  $('update-count').textContent = (state.catalog?.components || []).filter(item => item.kind === 'app' && state.installed[item.id] && state.installed[item.id].sha256 !== item.sha256).length;
  $('app-total').textContent = `${apps.length} applications`;
  $('view-title').textContent = { all: 'All apps', installed: 'Installed apps', updates: 'Updates', source: 'Run from source' }[view];
  $('platform').textContent = `${{ win32: 'Windows', linux: 'Linux', darwin: 'macOS' }[state.platform] || ''} · v${state.version || ''}`;
  $('browse').classList.toggle('active', view === 'all'); $('installed').classList.toggle('active', view === 'installed'); $('updates').classList.toggle('active', view === 'updates');
  $('select-all').checked = apps.length > 0 && apps.every(item => selected.has(item.id));
  $('select-all').indeterminate = apps.some(item => selected.has(item.id)) && !$('select-all').checked;
  for (const id of ['refresh', 'clear', 'select-all', 'select-library', 'remove-all', 'uninstall-all']) $(id).disabled = state.busy;
  $('select-library').disabled = state.busy || !scope().length;
  $('select-library').textContent = view === 'installed' ? 'Select all installed' : view === 'updates' ? 'Select all updates' : 'Select all apps';
  $('uninstall-all').hidden = view !== 'installed'; $('uninstall-all').disabled = state.busy || !Object.keys(state.installed).length;
  const removable = installedSelection();
  $('uninstall').disabled = state.busy || !removable.length;
  $('uninstall').textContent = removable.length ? `Uninstall selected (${removable.length})` : 'Uninstall selected';
  $('install').disabled = true; $('install').hidden = !state.catalog; $('progress-area').hidden = !state.busy;
  $('selection').textContent = selected.size ? `${selected.size} ${selected.size === 1 ? 'app' : 'apps'} selected` : 'No apps selected';
  $('estimate').textContent = 'Select apps using the checkboxes.';
  if (view === 'source') {
    const add = sourceSelection(true), drop = sourceSelection(false);
    $('select-library').textContent = 'Select all apps'; $('select-library').disabled = sourceBusy || !source.apps.length; $('refresh').disabled = sourceBusy;
    $('install').hidden = false; $('install').disabled = sourceBusy || !add.length; $('install').textContent = add.length ? `Add *FS for selected (${add.length})` : 'Add *FS for selected';
    $('uninstall').disabled = sourceBusy || !drop.length; $('uninstall').textContent = drop.length ? `Remove *FS for selected (${drop.length})` : 'Remove *FS for selected';
    $('progress-area').hidden = !sourceBusy; if (sourceBusy) { $('progress-label').textContent = 'Updating *FS entries…'; $('progress').removeAttribute('value'); } $('cancel').hidden = sourceBusy;
    $('estimate').textContent = source.clone ? `Entries run from ${shortPath(source.clone)}. After a git pull, reopen an app to run the new code.` : 'Choose your RobOS clone to begin.';
    previewToken++; return;
  }
  $('cancel').hidden = false;
  const token = ++previewToken;
  const installable = [...selected].filter(id => state.catalog?.components.some(item => item.kind === 'app' && item.id === id));
  if (installable.length && !state.busy) attempt(async () => {
    const preview = await api.preview(installable); if (token !== previewToken) return;
    $('estimate').textContent = preview.items.length ? `${bytes(preview.bytes)} to download · ${bytes(preview.unpackedBytes)} on disk` : 'Selected apps are up to date.';
    $('install').disabled = !preview.items.length;
    $('install').textContent = preview.items.some(item => state.installed[item.id]) ? 'Apply updates' : 'Install selected';
  });
}
$('search').oninput = render;
$('browse').onclick = () => { if (view === 'source') selected.clear(); view = 'all'; render(); };
$('installed').onclick = () => { if (view === 'source') selected.clear(); view = 'installed'; render(); };
$('updates').onclick = () => { if (view === 'source') selected.clear(); view = 'updates'; render(); };
$('source').onclick = () => { if (view !== 'source') selected.clear(); view = 'source'; render(); changeSource(() => api.sourceState()); };
$('source-change').onclick = () => { choosingClone = true; render(); };
// In-window questions (confirmations) instead of native dialogs.
api.onAsk(({ id, message, detail, buttons, cancelId, danger }) => {
  document.body.dataset.asks = Number(document.body.dataset.asks || 0) + 1;
  $('ask-message').textContent = message; $('ask-detail').textContent = detail || '';
  const reply = response => { $('ask').hidden = true; document.removeEventListener('keydown', escape); api.answer(id, response); };
  const escape = event => { if (event.key === 'Escape') reply(cancelId); };
  $('ask-buttons').replaceChildren(...buttons.map((text, index) => {
    const button = element('button', text, index === cancelId || buttons.length === 1 ? (buttons.length === 1 ? 'primary' : '') : danger ? 'danger' : 'primary');
    button.dataset.answer = index; button.onclick = () => reply(index); return button;
  }));
  document.addEventListener('keydown', escape);
  $('ask').hidden = false; $('ask-buttons').querySelector(`[data-answer="${cancelId}"]`)?.focus();
});
$('select-all').onchange = () => { visible().forEach(item => $('select-all').checked ? selected.add(item.id) : selected.delete(item.id)); render(); };
$('select-library').onclick = () => { selected = new Set(scope().map(item => item.id)); render(); };
$('clear').onclick = () => { selected.clear(); render(); };
$('refresh').onclick = () => view === 'source' ? changeSource(() => api.sourceState()) : attempt(async () => { notice('Refreshing app catalog…'); state = await api.refresh(); notice(''); render(); });
$('install').onclick = () => view === 'source' ? setFs(sourceSelection(true), true) : attempt(async () => { const ids = [...selected].filter(id => state.catalog?.components.some(item => item.kind === 'app' && item.id === id)); notice(''); state = await api.install(ids); selected.clear(); render(); notice('Selected apps are ready to open.'); });
$('uninstall').onclick = () => view === 'source' ? setFs(sourceSelection(false), false) : attempt(async () => { const ids = installedSelection(); notice(''); const result = await api.uninstall(ids); if (result.cancelled) return; state = result; ids.forEach(id => selected.delete(id)); render(); notice('Selected apps were uninstalled.'); });
$('uninstall-all').onclick = () => attempt(async () => { notice(''); const result = await api.uninstallAll(); if (result.cancelled) return; state = result; selected.clear(); render(); notice('All RobOS apps were uninstalled. App Manager is ready to install apps again.'); });
$('cancel').onclick = () => attempt(() => api.cancel());
$('remove-all').onclick = () => attempt(() => api.removeAll());
api.onState(value => { state = value; render(); });
if (api.onNotice) api.onNotice(message => notice(message));
api.onProgress(value => { $('progress-label').textContent = `${value.phase}: ${value.label || state.catalog?.components.find(item => item.id === value.id)?.label || value.id}`; if (value.total) $('progress').value = value.received / value.total * 100; else if (value.count) $('progress').value = value.completed / value.count * 100; else $('progress').removeAttribute('value'); });
api.sourceState().then(value => { source = value; render(); }).catch(() => {});
attempt(async () => { state = await api.state(); render(); try { state = await api.refresh(); render(); } catch (error) { notice(`${error.message}\n${state.catalog ? 'Showing the saved catalog. Installed apps can still be opened.' : 'Your installed apps remain on this computer.'}`); } });
