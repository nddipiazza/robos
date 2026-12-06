'use strict';

const $ = id => document.getElementById(id);
let state;
let stateRequest = 0;
let backgroundRefresh;
const driveAccess = new Map();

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
  for (const [text, click] of actions) {
    const button = document.createElement('button');
    button.className = 'secondary';
    button.type = 'button';
    button.textContent = text;
    button.addEventListener('click', async () => {
      button.disabled = true;
      try { await click(); } catch (error) { announce(error.message, true); }
      finally { button.disabled = false; }
    });
    buttons.append(button);
  }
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
  $('app-list').replaceChildren(...state.apps.map(app => record(app.name, app.host + (app.auth === 'google' ? ' · Google sign-in' : ' · Cloudflare Access') + (app.enabled ? '' : ' · Disabled'), [
    ['Edit', () => edit(app)], ['Copy link', () => copy('https://' + app.host + '/')],
  ])));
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
  const person = state.people.find(row => row.email.toLowerCase() === address.toLowerCase());
  return (person?.name !== address && person?.name) || fallback || address;
}

function resourceCard(name, type, url, status, entries) {
  const card = document.createElement('article');
  card.className = 'access-card';
  const header = document.createElement('div');
  header.className = 'section-heading';
  const title = document.createElement('h3');
  title.textContent = name;
  const link = document.createElement('a');
  link.href = url;
  link.target = '_blank';
  link.rel = 'noopener noreferrer';
  link.textContent = type === 'app' ? 'Open app' : 'Open in Drive';
  header.append(title, link);
  const detail = document.createElement('p');
  detail.textContent = status;
  card.append(header, detail, ...entries.map(row => record(row.title, row.detail, row.actions)));
  return card;
}

function appAccessGroups() {
  return state.apps.map(app => {
    const url = 'https://' + app.host + '/';
    const signIn = app.auth === 'google' ? 'Google sign-in' : 'Cloudflare Access';
    const ready = app.auth === 'google' ? state.googleClientId : state.settings.team;
    const condition = !app.enabled ? 'App disabled' : !ready ? 'Sign-in setup pending' : '';
    const entries = state.invites.filter(invite => invite.appId === app.id).map(invite => ({
      title: personName(invite.email),
      detail: [invite.email, condition ? 'Invitation paused' : 'Invited via RobOS'].join(' · '),
      actions: [
        ['Copy link', () => copy(url)],
        ['Revoke', () => {
          if (confirm('Remove this person’s access to ' + app.name + '?')) return change('revoke-invite', { id: invite.id }, 'App access revoked.');
        }],
      ],
    }));
    const summary = ['Web app', signIn, condition, entries.length
      ? entries.length + (entries.length === 1 ? ' invitation' : ' invitations') : 'No invitations'].filter(Boolean);
    return { name: app.name, type: 'app', url, status: summary.join(' · '), entries };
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

function documentAccessGroups() {
  return state.docs.map(doc => {
    const saved = state.shares.filter(share => share.docId === doc.id);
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
      return { title: driveRecipient(permission), detail, actions: driveActions(doc, share) };
    });
    for (const share of saved) {
      if (matched.has(share.id)) continue;
      const status = share.status === 'pending' ? 'Pending in RobOS'
        : check?.result && !check.loading && !check.error ? 'Saved record · Google Drive no longer lists this access'
          : 'Saved in RobOS · Google Drive access unverified';
      entries.push({ title: personName(share.email), detail: share.email + ' · ' + status, actions: driveActions(doc, share) });
    }

    let status;
    const checked = check?.result && new Date(check.result.checkedAt).toLocaleString();
    if (doc.accountId !== state.settings.driveAccountId) status = 'Connect this document’s Google account to check access';
    else if (!check || check.loading) status = checked ? 'Refreshing · Last checked ' + checked : 'Checking access…';
    else if (check.error) status = checked ? check.error + ' Last checked ' + checked : check.error;
    else status = (entries.length ? 'Checked ' : 'No permissions reported · Checked ') + checked;
    return { name: doc.name, type: 'document', url: doc.url, status: 'Google Drive document · ' + status, entries };
  });
}

function renderAccess() {
  if (!state) return;
  const query = $('access-search').value.trim().toLowerCase();
  const type = $('access-type').value;
  const cards = [];
  for (const group of [...appAccessGroups(), ...documentAccessGroups()]) {
    if (type && group.type !== type) continue;
    const wholeGroup = !query || [group.name, group.status, group.url].some(text => text.toLowerCase().includes(query));
    const entries = wholeGroup ? group.entries : group.entries.filter(row => (row.title + ' ' + row.detail).toLowerCase().includes(query));
    if (wholeGroup || entries.length) cards.push(resourceCard(group.name, group.type, group.url, group.status, entries));
  }
  if (!cards.length) {
    const empty = document.createElement('p');
    empty.textContent = query || type ? 'No access matches this filter.' : 'Add a web app or a Google Drive document to see access here.';
    cards.push(empty);
  }
  $('access-list').replaceChildren(...cards);
  $('access-list').setAttribute('aria-busy', 'false');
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
  renderAccess();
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
      if (driveAccess.get(job.doc.id) === job.entry) renderAccess();
    }
  }
  await Promise.all([readNext(), readNext()]);
}

$('access-search').addEventListener('input', renderAccess);
$('access-type').addEventListener('change', renderAccess);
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
  render(passive && Boolean(previous));
  renderAccess();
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
window.addEventListener('focus', watchServer);
document.addEventListener('visibilitychange', watchServer);
setInterval(watchServer, 20_000);
refresh().catch(error => {
  $('server-status').textContent = 'Connection unavailable';
  announce(error.message, true);
});
