'use strict';

const $ = id => document.getElementById(id);
let state;

function announce(message, error = false) {
  const area = $('message');
  area.textContent = message;
  area.classList.toggle('error', error);
  area.hidden = false;
}

async function api(route = 'state', data) {
  const response = await fetch('/api/' + route, data === undefined ? {} : {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data),
  });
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

function render() {
  $('server-status').textContent = 'Server connected';
  $('settings-form').elements.team.value = state.settings.team;
  $('google-form').elements.clientId.value = state.googleClientId;
  $('google-form').elements.clientSecret.required = !state.googleClientId;
  options($('drive-account'), 'Google Drive disabled', state.accounts.map(account => ({ id: account.id, name: account.email || account.label })), state.settings.driveAccountId);
  $('invite-form').querySelector('button').disabled = !state.apps.some(app => app.enabled);
  options($('invite-app'), 'Choose a web app', state.apps.filter(app => app.enabled), $('invite-app').value);
  $('people').replaceChildren(...state.people.map(row => new Option(row.name, row.email)));
  $('app-list').replaceChildren(...state.apps.map(app => record(app.name, app.host + (app.auth === 'google' ? ' · Google sign-in' : ' · Cloudflare Access') + (app.enabled ? '' : ' · Disabled'), [
    ['Edit', () => edit(app)], ['Copy link', () => copy('https://' + app.host + '/')],
  ])));
  $('invite-list').replaceChildren(...state.invites.map(invite => {
    const app = state.apps.find(row => row.id === invite.appId);
    return record(app?.name || 'Web app', invite.email, [
      ['Copy link', () => copy('https://' + app.host + '/')],
      ['Revoke', () => {
        if (confirm('Remove this person’s access to ' + app.name + '?')) return change('revoke-invite', { id: invite.id }, 'App access revoked.');
      }],
    ]);
  }));

  const drive = state.accounts.find(row => row.id === state.settings.driveAccountId);
  $('drive-controls').hidden = !drive;
  $('import-docs').hidden = !state.discoveredDocs.some(entry => !state.docs.some(doc => doc.accountId === drive?.id && doc.fileId === entry.file));
  $('drive-status').textContent = state.accountError || (drive
    ? 'Connected as ' + (drive.email || drive.label) + '. Grants are for individual files.'
    : 'Choose a server Google account in Settings to add documents and grant access.');
  $('discovered').replaceChildren(...state.discoveredDocs.map(row => new Option(row.name, row.file)));
  options($('share-doc'), 'Choose a document', state.docs.filter(row => row.accountId === drive?.id), $('share-doc').value);
  $('drive-list').replaceChildren(...state.shares.map(share => {
    const doc = state.docs.find(row => row.id === share.docId);
    const status = share.status === 'pending' ? ' · Pending, retry to finish' : share.managed ? ' · Viewer' : ' · Existing Google access';
    return record(doc?.name || 'Document', share.email + status, [
      ['Copy link', () => copy(doc.url)],
      ...(share.status === 'pending' && drive?.id === doc.accountId
        ? [['Retry', () => change('drive-shares', { docId: doc.id, email: share.email }, 'Document access saved.')]] : []),
      [share.managed ? 'Revoke' : 'Remove record', () => {
        if (confirm('Remove this document share from Remote Access?')) return change('revoke-drive', { id: share.id }, 'Document share removed.');
      }],
    ]);
  }));
}

async function refresh() {
  state = await api();
  render();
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
refresh().catch(error => {
  $('server-status').textContent = 'Connection unavailable';
  announce(error.message, true);
});
