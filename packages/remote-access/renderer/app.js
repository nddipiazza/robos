'use strict';

const $ = id => document.getElementById(id);
let state;
let stateRequest = 0;
let backgroundRefresh;
let accessMode = 'resource';
let accessPage = 0;
let appPage = 0;
let activeAccessKey;
let resources = [];
let namesByEmail = new Map();
const driveAccess = new Map();
const pageSize = 30;
const alphabetical = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' });

function showPane() {
  const links = [...document.querySelectorAll('nav a')];
  const hash = location.hash === '#invites' ? '#web-apps' : location.hash;
  const active = links.find(link => link.hash === hash) || links[0];
  for (const link of links) {
    $(link.hash.slice(1)).hidden = link !== active;
    if (link === active) link.setAttribute('aria-current', 'page');
    else link.removeAttribute('aria-current');
  }
}

function openPane(id) {
  location.hash = id;
  showPane();
}

function pageOf(prefix, rows, requested, countLabel) {
  const page = Math.max(0, Math.min(requested, Math.ceil(rows.length / pageSize) - 1));
  const start = page * pageSize;
  const end = Math.min(start + pageSize, rows.length);
  $(prefix + '-count').textContent = rows.length > pageSize
    ? `${start + 1}–${end} of ${rows.length} ${countLabel}`
    : `${rows.length} ${countLabel}`;
  $(prefix + '-pager').hidden = rows.length <= pageSize;
  $(prefix + '-prev').disabled = page === 0;
  $(prefix + '-next').disabled = end === rows.length;
  return { page, rows: rows.slice(start, end) };
}

function announce(message, error = false) {
  const area = $('message');
  area.textContent = message;
  area.classList.toggle('error', error);
  area.hidden = false;
}

async function api(route = 'state', data) {
  const options = data === undefined ? {} : {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data),
  };
  if (route === 'state') options.signal = AbortSignal.timeout(5000);
  const response = await fetch('/api/' + route, options);
  const result = await response.json();
  if (!response.ok) throw new Error(result.error || 'The server rejected the request.');
  return result;
}

function options(select, placeholder, rows, selected = '') {
  select.replaceChildren(new Option(placeholder, ''), ...rows.map(({ id, name }) => new Option(name, id)));
  select.value = rows.some(row => row.id === selected) ? selected : '';
}

function actionButton(text, click) {
  const button = document.createElement('button');
  button.className = 'secondary';
  button.type = 'button';
  button.textContent = text;
  button.addEventListener('click', async () => {
    button.disabled = true;
    try { await click(); } catch (error) { announce(error.message, true); }
    finally { button.disabled = false; }
  });
  return button;
}

function record(title, detail, actions = []) {
  const row = document.createElement('div');
  row.className = 'record';
  const label = document.createElement('div');
  const name = document.createElement('strong');
  const notes = document.createElement('small');
  name.textContent = title;
  notes.textContent = detail;
  label.append(name, notes);
  const buttons = document.createElement('div');
  buttons.className = 'record-actions';
  for (const [text, click] of actions) buttons.append(actionButton(text, click));
  row.append(label, buttons);
  return row;
}

async function copy(text) {
  await navigator.clipboard.writeText(text);
  announce('Link copied.');
}

async function change(route, data, message) {
  await api(route, data);
  if (route === 'drive-shares') driveAccess.delete(data.docId);
  if (route === 'revoke-drive') driveAccess.delete(state.shares.find(share => share.id === data.id)?.docId);
  await refresh();
  announce(message);
}

function edit(app) {
  const form = $('app-form');
  for (const name of ['id', 'name', 'host', 'port', 'audience', 'adapter']) form.elements[name].value = app[name];
  form.elements.auth.value = app.auth || 'cloudflare';
  form.elements.enabled.checked = app.enabled;
  authFields();
  form.elements.host.readOnly = true;
  $('app-details').open = true;
  form.elements.name.focus();
}

function authFields() {
  const form = $('app-form');
  const cloudflare = form.elements.auth.value === 'cloudflare';
  $('app-audience').hidden = !cloudflare;
  form.elements.audience.required = cloudflare;
  const host = form.elements.host.value.trim();
  $('app-callback').hidden = cloudflare || !host;
  $('app-callback').textContent = 'OAuth redirect URL  https://' + host + '/.robos/access/callback';
}

function textMatches(query, ...fields) {
  return fields.some(field => field?.toLowerCase().includes(query));
}

function renderApps() {
  if (!state) return;
  const query = $('app-search').value.trim().toLowerCase();
  const matches = state.apps.filter(app => textMatches(query, app.name, app.host))
    .sort((left, right) => alphabetical.compare(left.name, right.name));
  const page = pageOf('app', matches, appPage, matches.length === 1 ? 'web app' : 'web apps');
  appPage = page.page;
  $('app-list').replaceChildren(...page.rows.map(app => record(app.name, app.host + (app.auth === 'google' ? ' · Google sign-in' : ' · Cloudflare Access') + (app.enabled ? '' : ' · Disabled'), [
    ['Edit', () => edit(app)], ['Copy link', () => copy('https://' + app.host + '/')],
    ...(app.enabled ? [['Invite', () => prepareGrant('app', app.id)]] : []),
  ])));
}

function render(preserveSettings = false) {
  if (!preserveSettings) {
    $('settings-form').elements.team.value = state.settings.team;
    $('google-form').elements.clientId.value = state.googleClientId;
    $('google-form').elements.clientSecret.required = !state.googleClientId;
    options($('drive-account'), 'Google Drive disabled', state.accounts.map(account => ({ id: account.id, name: account.email || account.label })), state.settings.driveAccountId);
  }
  $('invite-form').querySelector('button').disabled = !state.apps.some(app => app.enabled);
  options($('invite-app'), 'Choose a web app', state.apps.filter(app => app.enabled), $('invite-app').value);
  $('people').replaceChildren(...state.people.map(row => new Option(row.name, row.email)));
  renderApps();
  const drive = state.accounts.find(row => row.id === state.settings.driveAccountId);
  $('drive-controls').hidden = !drive;
  $('import-docs').hidden = !state.discoveredDocs.some(entry => !state.docs.some(doc => doc.accountId === drive?.id && doc.fileId === entry.file));
  $('drive-status').textContent = state.accountError || (drive
    ? 'Connected as ' + (drive.email || drive.label) + '. Grants are for individual files.'
    : 'Choose a server Google account in Settings to add documents and grant access.');
  $('discovered').replaceChildren(...state.discoveredDocs.map(row => new Option(row.name, row.file)));
  options($('share-doc'), 'Choose a document', state.docs.filter(row => row.accountId === drive?.id), $('share-doc').value);
}

function personName(address, fallback) {
  const name = namesByEmail.get(address.toLowerCase());
  return (name !== address && name) || fallback || address;
}

function prepareGrant(type, id) {
  const app = type === 'app';
  openPane(app ? 'web-apps' : 'drive');
  $(app ? 'invite-app' : 'share-doc').value = id;
  $(app ? 'invite-form' : 'drive-form').elements.email.focus();
}

function detailHeading(name, status) {
  const header = document.createElement('div');
  header.className = 'detail-heading';
  const title = document.createElement('h3');
  title.textContent = name;
  const detail = document.createElement('p');
  detail.textContent = status;
  header.append(title, detail);
  return header;
}

function resourceDetail(group) {
  const header = detailHeading(group.name, group.status);
  const actions = document.createElement('div');
  actions.className = 'detail-actions';
  const link = document.createElement('a');
  link.href = group.url;
  link.target = '_blank';
  link.rel = 'noopener noreferrer';
  link.textContent = group.type === 'app' ? 'Open app' : 'Open in Drive';
  if (group.canGrant) actions.append(actionButton(group.type === 'app' ? 'Invite someone' : 'Grant view access', () => prepareGrant(group.type, group.id)));
  actions.append(actionButton('Copy link', () => copy(group.url)), link);
  const entries = group.entries.map(row => record(row.title, row.detail, row.actions));
  if (!entries.length) {
    const empty = document.createElement('p');
    empty.textContent = group.type === 'app' ? 'No invitations for this app.' : 'No permissions to display.';
    entries.push(empty);
  }
  return [header, actions, ...entries];
}

function indexBy(rows, key) {
  const index = new Map();
  for (const row of rows) {
    const id = row[key];
    if (!index.has(id)) index.set(id, []);
    index.get(id).push(row);
  }
  return index;
}

function appAccessGroups(invites) {
  return state.apps.map(app => {
    const url = 'https://' + app.host + '/';
    const signIn = app.auth === 'google' ? 'Google sign-in' : 'Cloudflare Access';
    const ready = app.auth === 'google' ? state.googleClientId : state.settings.team;
    const condition = !app.enabled ? 'App disabled' : !ready ? 'Sign-in setup pending' : '';
    const entries = (invites.get(app.id) || []).map(invite => ({
      key: 'user:' + invite.email.toLowerCase(),
      subtitle: invite.email,
      title: personName(invite.email),
      detail: [invite.email, condition ? 'Invitation paused' : 'Invited via RobOS'].join(' · '),
      actions: [
        ['Revoke', () => {
          if (confirm('Remove this person’s access to ' + app.name + '?')) return change('revoke-invite', { id: invite.id }, 'App access revoked.');
        }],
      ],
    }));
    const summary = [signIn, condition, entries.length + (entries.length === 1 ? ' invitation' : ' invitations')].filter(Boolean);
    return { id: app.id, name: app.name, type: 'app', url, canGrant: app.enabled, subtitle: app.host, status: summary.join(' · '), entries };
  });
}

const driveRoles = { owner: 'Owner', organizer: 'Manager', fileOrganizer: 'Content manager',
  writer: 'Editor', commenter: 'Commenter', reader: 'Viewer' };

function driveRecipient(permission) {
  if (permission.type === 'anyone') return permission.discoverable ? 'Anyone' : 'Anyone with the link';
  if (permission.type === 'domain') return permission.domain || 'Organization';
  if (permission.type === 'group') return permission.name || permission.email || 'Google Group';
  return personName(permission.email, permission.name) || 'Google account';
}

function driveActions(doc, share) {
  if (!share) return [];
  const actions = [];
  if (share.status === 'pending' && doc.accountId === state.settings.driveAccountId) {
    actions.push(['Retry', () => change('drive-shares', { docId: doc.id, email: share.email }, 'Document access saved.')]);
  }
  actions.push([share.managed ? 'Revoke' : 'Remove record', () => {
    if (confirm('Remove this document share from Remote Access?')) return change('revoke-drive', { id: share.id }, 'Document share removed.');
  }]);
  return actions;
}

function documentAccessGroups(shares) {
  return state.docs.map(doc => {
    const saved = shares.get(doc.id) || [];
    const check = driveAccess.get(doc.id);
    const matched = new Set();
    const entries = (check?.result?.permissions || []).map(permission => {
      const share = permission.type === 'user' && saved.find(row =>
        row.permissionId ? row.permissionId === permission.id : permission.email.toLowerCase() === row.email);
      if (share) matched.add(share.id);
      const source = share?.managed && share.status === 'active' ? 'Managed by RobOS' : 'Google Drive';
      const expiry = permission.expiresAt && 'Expires ' + new Date(permission.expiresAt).toLocaleDateString();
      const detail = [permission.email, driveRoles[permission.role] || permission.role, source,
        permission.type === 'group' && 'Group', permission.inherited && 'Inherited',
        share?.status === 'pending' && 'Pending in RobOS', expiry].filter(Boolean).join(' · ');
      const title = driveRecipient(permission);
      const identity = permission.email || permission.domain || (permission.type === 'anyone' ? title : permission.id);
      const subtitle = permission.email || (permission.type === 'domain' ? 'Google Workspace domain' : 'Google Drive');
      return { key: permission.type + ':' + identity.toLowerCase(), subtitle, title, detail, actions: driveActions(doc, share) };
    });
    for (const share of saved) {
      if (matched.has(share.id)) continue;
      const status = share.status === 'pending' ? 'Pending in RobOS'
        : check?.result && !check.loading && !check.error ? 'Saved record · Google Drive no longer lists this access'
          : 'Saved in RobOS · Google Drive access unverified';
      entries.push({ key: 'user:' + share.email.toLowerCase(), subtitle: share.email, title: personName(share.email),
        detail: share.email + ' · ' + status, actions: driveActions(doc, share) });
    }

    let status;
    const checked = check?.result && new Date(check.result.checkedAt).toLocaleString();
    if (doc.accountId !== state.settings.driveAccountId) status = 'Connect this document’s Google account to check access';
    else if (!check || check.loading) status = checked ? 'Refreshing · Last checked ' + checked : 'Checking access…';
    else if (check.error) status = checked ? check.error + ' Last checked ' + checked : check.error;
    else status = (entries.length ? 'Checked ' : 'No permissions reported · Checked ') + checked;
    return { id: doc.id, name: doc.name, type: 'document', url: doc.url, subtitle: 'Google Drive document',
      canGrant: doc.accountId === state.settings.driveAccountId, status, entries };
  });
}

function rebuildResources() {
  const byName = (left, right) => alphabetical.compare(left.name, right.name);
  resources = [
    ...appAccessGroups(indexBy(state.invites, 'appId')).sort(byName),
    ...documentAccessGroups(indexBy(state.shares, 'docId')).sort(byName),
  ];
  renderAccess();
}

function searchResources(type, query) {
  const matches = [];
  for (const group of resources) {
    if (type && group.type !== type) continue;
    const matchesResource = !query || textMatches(query, group.name, group.url, group.subtitle);
    const entries = matchesResource ? group.entries : group.entries.filter(row => textMatches(query, row.title, row.detail));
    if (matchesResource || entries.length) matches.push({ ...group, key: group.type + ':' + group.id, entries });
  }
  return matches;
}

function searchRecipients(type, query) {
  const recipients = new Map();
  for (const group of resources) {
    if (type && group.type !== type) continue;
    const matchesResource = !query || textMatches(query, group.name, group.url, group.subtitle);
    for (const entry of group.entries) {
      if (!matchesResource && !textMatches(query, entry.title, entry.detail)) continue;
      let recipient = recipients.get(entry.key);
      if (!recipient) {
        recipient = { key: entry.key, name: entry.title, subtitle: entry.subtitle, grants: [], resourceIds: new Set() };
        recipients.set(entry.key, recipient);
      }
      if (recipient.name === recipient.subtitle) recipient.name = entry.title;
      recipient.grants.push({ group, entry });
      recipient.resourceIds.add(group.type + ':' + group.id);
    }
  }
  return [...recipients.values()].sort((left, right) => alphabetical.compare(left.name, right.name));
}

function recipientDetail(recipient) {
  const count = recipient.resourceIds.size;
  const label = count === 1 ? '1 resource' : `${count} resources`;
  const header = detailHeading(recipient.name, [recipient.subtitle !== recipient.name && recipient.subtitle, label].filter(Boolean).join(' · '));
  return [header, ...recipient.grants.map(({ group, entry }) => record(group.name,
    [group.type === 'app' ? 'Web app' : 'Google Drive document', entry.detail].join(' · '),
    [['Copy link', () => copy(group.url)], ...entry.actions]))];
}

function resultButton(row, selected) {
  const item = document.createElement('li');
  const button = document.createElement('button');
  button.type = 'button';
  button.dataset.key = row.key;
  if (selected) button.setAttribute('aria-current', 'true');
  const name = document.createElement('strong');
  name.textContent = row.name;
  const text = document.createElement('small');
  text.textContent = row.subtitle;
  if (row.subtitle && row.subtitle !== row.name) button.append(name, text);
  else button.append(name);
  item.append(button);
  return item;
}

function renderAccess() {
  if (!state) return;
  const list = $('access-list');
  const query = $('access-search').value.trim().toLowerCase();
  const type = $('access-type').value;
  const byRecipient = accessMode === 'recipient';
  const rows = byRecipient ? searchRecipients(type, query) : searchResources(type, query);
  const label = byRecipient ? (rows.length === 1 ? 'recipient' : 'recipients') : (rows.length === 1 ? 'resource' : 'resources');
  const page = pageOf('access', rows, accessPage, label);
  accessPage = page.page;
  const selected = page.rows.find(row => row.key === activeAccessKey) || page.rows[0];
  activeAccessKey = selected?.key;
  const focusedKey = list.contains(document.activeElement) && document.activeElement.dataset.key;
  const scrollTop = list.scrollTop;
  list.replaceChildren(...page.rows.map(row => resultButton(row, row === selected)));
  list.scrollTop = scrollTop;
  if (focusedKey) {
    const focusTarget = [...list.querySelectorAll('button')].find(button => button.dataset.key === focusedKey);
    focusTarget?.focus({ preventScroll: true });
  }
  list.setAttribute('aria-busy', 'false');
  $('access-empty').hidden = Boolean(selected);
  if (!selected) {
    $('access-empty').textContent = query || type ? 'No matches.' : byRecipient
      ? 'No recipients to display.' : 'Add a web app or Google Drive document to review access.';
  }
  $('access-detail').hidden = !selected;
  $('access-detail').replaceChildren(...(selected ? (byRecipient ? recipientDetail(selected) : resourceDetail(selected)) : []));
}

async function checkDriveAccess(force) {
  const docs = state.docs.filter(doc => doc.accountId === state.settings.driveAccountId &&
    !driveAccess.get(doc.id)?.loading && (force || !driveAccess.has(doc.id)));
  if (!docs.length) return;
  const jobs = docs.map(doc => {
    const entry = { result: driveAccess.get(doc.id)?.result, loading: true };
    driveAccess.set(doc.id, entry);
    return { doc, entry };
  });
  rebuildResources();
  async function readNext() {
    for (let job; (job = jobs.shift()); ) {
      if (driveAccess.get(job.doc.id) !== job.entry) continue;
      try {
        job.entry.result = await api('document-access/' + job.doc.id);
      } catch (error) {
        job.entry.error = error.message;
      } finally {
        job.entry.loading = false;
      }
      if (driveAccess.get(job.doc.id) === job.entry) rebuildResources();
    }
  }
  await Promise.all([readNext(), readNext()]);
}

function resetAccessPage() {
  accessPage = 0;
  $('access-list').scrollTop = 0;
  renderAccess();
}

function setAccessMode(mode) {
  accessMode = mode;
  $('by-resource').setAttribute('aria-pressed', String(mode === 'resource'));
  $('by-recipient').setAttribute('aria-pressed', String(mode === 'recipient'));
  resetAccessPage();
}

$('by-resource').addEventListener('click', () => setAccessMode('resource'));
$('by-recipient').addEventListener('click', () => setAccessMode('recipient'));
$('access-search').addEventListener('input', resetAccessPage);
$('access-type').addEventListener('change', resetAccessPage);
$('access-list').addEventListener('click', event => {
  const button = event.target.closest('button[data-key]');
  if (!button) return;
  activeAccessKey = button.dataset.key;
  renderAccess();
});
for (const [direction, step] of [['prev', -1], ['next', 1]]) {
  $('access-' + direction).addEventListener('click', () => {
    accessPage += step;
    $('access-list').scrollTop = 0;
    renderAccess();
    $('access-list').querySelector('[aria-current]')?.focus();
  });
  $('app-' + direction).addEventListener('click', () => {
    appPage += step;
    renderApps();
    ($('app-' + direction).disabled ? $('app-' + (step === 1 ? 'prev' : 'next')) : $('app-' + direction)).focus();
  });
}
$('app-search').addEventListener('input', () => {
  appPage = 0;
  renderApps();
});
$('refresh-access').addEventListener('click', async event => {
  const button = event.currentTarget;
  button.disabled = true;
  try { await refresh(true); } catch (error) { announce(error.message, true); }
  finally { button.disabled = false; }
});

async function refresh(force = false, passive = false) {
  const request = ++stateRequest;
  const next = await api();
  if (request !== stateRequest) return;
  $('server-status').textContent = 'Server connected';
  if (passive && JSON.stringify(next) === JSON.stringify(state)) return;
  const previous = state;
  if (previous?.settings.driveAccountId !== next.settings.driveAccountId) driveAccess.clear();
  state = next;
  namesByEmail = new Map(state.people.map(person => [person.email.toLowerCase(), person.name]));
  render(passive && Boolean(previous));
  rebuildResources();
  const checks = checkDriveAccess(force);
  if (force) await checks;
}

function watchServer() {
  if (backgroundRefresh || document.visibilityState === 'hidden') return;
  backgroundRefresh = refresh(false, true).catch(() => {
    $('server-status').textContent = state ? 'Disconnected · showing last loaded access' : 'Connection unavailable';
  }).finally(() => { backgroundRefresh = null; });
}

function bind(id, route, message, adjust = data => data) {
  const form = $(id);
  form.addEventListener('submit', async event => {
    event.preventDefault();
    const button = event.submitter;
    button.disabled = true;
    try {
      const data = adjust(Object.fromEntries(new FormData(form)));
      await change(route, data, message);
      if (id === 'app-form' || id === 'document-form') form.reset();
      if (id === 'google-form') form.elements.clientSecret.value = '';
    } catch (error) {
      await refresh().catch(() => {});
      announce(error.message, true);
    } finally {
      button.disabled = id === 'invite-form' && !state?.apps.some(app => app.enabled);
    }
  });
}

$('import-docs').addEventListener('click', async () => {
  $('import-docs').disabled = true;
  try {
    const { added } = await api('import-documents', {});
    await refresh();
    announce(added + (added === 1 ? ' server document added.' : ' server documents added.'));
  } catch (error) { announce(error.message, true); }
  finally { $('import-docs').disabled = false; }
});
$('app-form').addEventListener('reset', () => {
  $('app-form').elements.host.readOnly = false;
  setTimeout(authFields, 0);
});
$('app-form').elements.host.addEventListener('input', authFields);
$('app-auth').addEventListener('change', authFields);
bind('google-form', 'google-credentials', 'Google sign-in saved.');
bind('settings-form', 'settings', 'Server settings saved.');
bind('app-form', 'apps', 'Web app saved.', data => ({ ...data, enabled: $('app-form').elements.enabled.checked }));
bind('invite-form', 'invites', 'Invitation saved. Copy the link to send it.');
bind('document-form', 'documents', 'Document added.');
bind('drive-form', 'drive-shares', 'Document access saved. Copy the document link to send it.');
window.addEventListener('hashchange', showPane);
showPane();
window.addEventListener('focus', watchServer);
document.addEventListener('visibilitychange', watchServer);
setInterval(watchServer, 20_000);
refresh().catch(error => {
  $('server-status').textContent = 'Connection unavailable';
  announce(error.message, true);
});
