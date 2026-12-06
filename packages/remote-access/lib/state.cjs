'use strict';

const { randomUUID } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

function bad(message, status = 400) {
  return Object.assign(new Error(message), { status });
}

function email(value) {
  const result = String(value || '').trim().toLowerCase();
  if (result.length > 254 || !/^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(result)) throw bad('Enter a valid email address.');
  return result;
}

function hostname(value) {
  const host = String(value || '').trim().toLowerCase();
  if (host.length > 253 || !/^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{1,62}$/.test(host) ||
      /(?:^|\.)(?:localhost|local|trycloudflare\.com|cloudflareaccess\.com)$/.test(host)) {
    throw bad('Enter a stable public hostname on your Cloudflare domain.');
  }
  return host;
}

function fileId(value) {
  let id = String(value || '').trim();
  if (id.startsWith('https://')) {
    const url = new URL(id);
    if (url.origin === 'https://docs.google.com') {
      id = url.pathname.match(/^\/(?:document|spreadsheets|presentation)\/d\/([\w-]+)(?:\/|$)/)?.[1] || '';
    } else if (url.origin === 'https://drive.google.com') {
      id = url.pathname.match(/^\/file\/d\/([\w-]+)(?:\/|$)/)?.[1] || url.searchParams.get('id') || '';
    } else id = '';
  }
  if (!/^[\w-]{10,150}$/.test(id)) throw bad('Enter a Google Drive file link or ID.');
  return id;
}

function label(value) {
  const name = String(value || '').trim();
  if (!name || name.length > 120) throw bad('Enter a name of up to 120 characters.');
  return name;
}

function openState(file) {
  const initial = { version: 1, settings: { team: '', driveAccountId: '' }, apps: [], invites: [], docs: [], shares: [] };
  let state;
  try {
    state = JSON.parse(fs.readFileSync(file, 'utf8'));
    if (state.version !== 1 || !state.settings || !['apps', 'invites', 'docs', 'shares'].every(key => Array.isArray(state[key]))) {
      throw new Error('Unsupported Remote Access data format.');
    }
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
    state = initial;
  }

  function update(edit) {
    const next = structuredClone(state);
    const result = edit(next);
    fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
    const temporary = file + '.' + randomUUID() + '.tmp';
    try {
      fs.writeFileSync(temporary, JSON.stringify(next, null, 2) + '\n', { mode: 0o600, flush: true });
      fs.renameSync(temporary, file);
    } finally {
      fs.rmSync(temporary, { force: true });
    }
    state = next;
    return result;
  }
  return { read: () => state, update };
}

function saveApp(state, input) {
  const previous = state.apps.find(app => app.id === input.id);
  const host = hostname(input.host);
  const port = Number(input.port);
  const auth = input.auth === 'google' ? 'google' : 'cloudflare';
  const audience = auth === 'cloudflare' ? String(input.audience || '').trim().toLowerCase() : '';
  const adapter = input.adapter === 'shopping-lists' ? 'shopping-lists' : 'http';
  if (!Number.isInteger(port) || port < 1024 || port > 65535 || (port >= 19400 && port <= 19499)) {
    throw bad('Enter the local web app port. Remote Access uses 19407 and 19408.');
  }
  if (auth === 'cloudflare' && !/^[a-f0-9]{64}$/.test(audience)) throw bad('Enter the Cloudflare Access application audience tag.');
  if (previous?.adapter === 'shopping-lists' && adapter !== previous.adapter) throw bad('Keep the Shopping Lists integration for its managed hostname.');
  if (previous && previous.host !== host) throw bad('Create a new app for a different hostname. This keeps existing bookmarks working.');
  if (state.apps.some(app => app.id !== input.id && (app.host === host || (audience && app.audience === audience)))) {
    throw bad('Use a separate hostname and Cloudflare Access application for each web app.');
  }
  if (adapter === 'shopping-lists' && state.apps.some(app => app.id !== input.id && app.adapter === adapter)) {
    throw bad('Shopping Lists already has a managed hostname.');
  }
  if (input.id && !previous) throw bad('Web app was not found.', 404);
  const saved = { id: previous?.id || randomUUID(), name: label(input.name), host, port, audience, auth, adapter, enabled: input.enabled !== false };
  state.apps = [...state.apps.filter(app => app.id !== saved.id), saved];
  return saved;
}

function invite(state, input) {
  if (!state.apps.some(app => app.id === input.appId && app.enabled)) throw bad('Select an enabled web app.');
  const recipient = email(input.email);
  const previous = state.invites.find(row => row.appId === input.appId && row.email === recipient);
  const saved = { id: previous?.id || randomUUID(), appId: input.appId, email: recipient, createdAt: previous?.createdAt || new Date().toISOString() };
  if (!previous) state.invites.push(saved);
  return saved;
}

module.exports = { bad, email, fileId, label, openState, saveApp, invite };
