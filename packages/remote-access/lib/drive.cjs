'use strict';

const { randomUUID } = require('node:crypto');
const { bad, email, fileId, label } = require('./state.cjs');
const { htmlEntries } = require('./doc-export.cjs');

function containsLegacyLink(value) {
  if (typeof value === 'string') {
    const links = value.match(/https?:\/\/[^\s<>"']+/gi) || [];
    return links.some(link => {
      try {
        const url = new URL(link.replaceAll('&amp;', '&'));
        return url.hostname.endsWith('.trycloudflare.com') ||
          [...url.searchParams.keys()].some(key => /^(auth|key|token|access_token)$/i.test(key));
      } catch { return false; }
    });
  }
  if (value && typeof value === 'object') return Object.values(value).some(containsLegacyLink);
  return false;
}

function createDrive(lib) {
  function accounts() {
    return lib('cloud-accounts').listAccounts().accounts
      .filter(row => row.provider === 'google' && (row.hasAccessToken || row.hasRefreshToken))
      .map(({ id, email, label, isDefault }) => ({ id, email, label, isDefault }));
  }

  function forAccount(accountId) {
    const token = lib('config-sync-backends').googleTokenProvider(accountId);
    const { driveFetch, driveFetchJson, readDriveError, DriveError } = lib('google-drive-fetch');
    async function request(method, url, body, raw = false) {
      const call = async (value) => {
        const fetchDrive = raw ? driveFetch : driveFetchJson;
        const result = await fetchDrive(url, {
          method, headers: { Authorization: 'Bearer ' + value, 'Content-Type': 'application/json' },
          body: body ? JSON.stringify(body) : undefined,
        }, { maxRetries: method === 'POST' ? 0 : 4, timeoutMs: 8000 });
        if (raw && !result.ok) {
          const error = await readDriveError(result);
          throw new DriveError(error.userMessage, error.status, error.reason, error.kind);
        }
        return result;
      };
      try {
        return await call(await token.get());
      } catch (error) {
        if (error.status !== 401) throw error;
        return call(await token.refresh());
      }
    }

    function permissions(id) {
      return '/drive/v3/files/' + encodeURIComponent(id) + '/permissions';
    }

    async function* permissionEntries(id, includeDetails = false) {
      const fields = 'id,type,emailAddress,role,deleted,expirationTime' +
        (includeDetails ? ',displayName,domain,allowFileDiscovery,permissionDetails(inherited)' : '');
      let next = '';
      do {
        const params = new URLSearchParams({
          fields: 'nextPageToken,permissions(' + fields + ')',
          supportsAllDrives: 'true', pageSize: '100',
        });
        if (next) params.set('pageToken', next);
        const page = await request('GET', permissions(id) + '?' + params);
        for (const entry of page.permissions || []) {
          if (!entry.deleted && (!entry.expirationTime || Date.parse(entry.expirationTime) > Date.now())) yield entry;
        }
        next = page.nextPageToken;
      } while (next);
    }

    return {
      async inspectDoc(id) {
        const archive = await request('GET', '/drive/v3/files/' + encodeURIComponent(id) + '/export?mimeType=application%2Fzip', undefined, true);
        return htmlEntries(Buffer.from(await archive.arrayBuffer()));
      },
      file: id => request('GET', '/drive/v3/files/' + encodeURIComponent(id) + '?fields=id,name,mimeType,webViewLink,capabilities(canShare)&supportsAllDrives=true'),
      async find(id, address) {
        for await (const row of permissionEntries(id)) {
          if (row.type === 'user' && row.emailAddress?.toLowerCase() === address) return row;
        }
        return null;
      },
      async listPermissions(id) {
        const result = [];
        for await (const row of permissionEntries(id, true)) result.push(row);
        return result;
      },
      add: (id, address) => request('POST', permissions(id) + '?supportsAllDrives=true&sendNotificationEmail=false&fields=id,role', {
        type: 'user', role: 'reader', emailAddress: address,
      }),
      async remove(id, permission) {
        try {
          await request('DELETE', permissions(id) + '/' + encodeURIComponent(permission) + '?supportsAllDrives=true');
        } catch (error) {
          if (error.status !== 404) throw error;
        }
      },
    };
  }

  return { accounts, forAccount };
}

async function addDocument(store, drive, input) {
  const accountId = store.read().settings.driveAccountId;
  if (!accountId) throw bad('Enable Google Drive and select a server account first.');
  const id = fileId(input.file);
  const existing = store.read().docs.find(doc => doc.fileId === id && doc.accountId === accountId);
  if (existing) return existing;
  const file = await drive.forAccount(accountId).file(id);
  if (file.mimeType === 'application/vnd.google-apps.folder' || file.mimeType === 'application/vnd.google-apps.shortcut' || !file.capabilities?.canShare) {
    throw bad('Select a file this Google account can share.');
  }
  const saved = { id: randomUUID(), accountId, fileId: id, name: label(input.name || file.name), mimeType: file.mimeType, url: 'https://drive.google.com/open?id=' + id };
  return store.update(state => { state.docs.push(saved); return saved; });
}

function saveShare(store, share) {
  return store.update(state => {
    state.shares = [...state.shares.filter(row => row.id !== share.id), share];
    return share;
  });
}

async function shareDocument(store, drive, input) {
  const state = store.read();
  if (!state.settings.driveAccountId) throw bad('Google Drive sharing is disabled.');
  const doc = state.docs.find(row => row.id === input.docId);
  if (!doc || doc.accountId !== state.settings.driveAccountId) throw bad('Select a document on the connected Google account.');
  const address = email(input.email);
  let share = state.shares.find(row => row.docId === doc.id && row.email === address);
  if (share?.status === 'active') return share;
  const client = drive.forAccount(doc.accountId);
  const file = await client.file(doc.fileId);
  if (file.mimeType.endsWith('.folder') || file.mimeType.endsWith('.shortcut') || !file.capabilities?.canShare) {
    throw bad('This server Google account cannot share this file.');
  }
  if (file.mimeType === 'application/vnd.google-apps.document' &&
      containsLegacyLink(await client.inspectDoc(doc.fileId))) {
    throw bad('This document contains a temporary or credential-bearing launch link. Replace it with the protected permanent link before sharing.');
  }
  const found = await client.find(doc.fileId, address);
  if (!share) {
    share = { id: randomUUID(), docId: doc.id, email: address, managed: !found, status: 'pending', permissionId: '' };
    saveShare(store, share);
  }
  const permission = found || await client.add(doc.fileId, address);
  if (!permission?.id) throw new Error('Google Drive did not confirm the permission. Retry the share.');
  return saveShare(store, { ...share, status: 'active', permissionId: permission.id });
}

async function revokeDocument(store, drive, id) {
  const state = store.read();
  const share = state.shares.find(row => row.id === id);
  if (!share) return;
  if (share.managed) {
    const doc = state.docs.find(row => row.id === share.docId);
    const client = drive.forAccount(doc.accountId);
    const permissionId = share.permissionId || (await client.find(doc.fileId, share.email))?.id;
    if (permissionId) await client.remove(doc.fileId, permissionId);
  }
  store.update(next => { next.shares = next.shares.filter(row => row.id !== id); });
}

function importKnownDocuments(store, entries) {
  const accountId = store.read().settings.driveAccountId;
  if (!accountId) throw bad('Enable Google Drive and select a server account first.');
  return store.update(state => {
    let added = 0;
    for (const entry of entries) {
      if (state.docs.some(doc => doc.fileId === entry.file && doc.accountId === accountId)) continue;
      state.docs.push({ id: randomUUID(), accountId, fileId: entry.file, name: label(entry.name),
        url: 'https://drive.google.com/open?id=' + entry.file });
      added++;
    }
    return { added };
  });
}

async function documentAccess(state, drive, id) {
  const doc = state.docs.find(row => row.id === id);
  if (!doc) throw bad('This document is no longer registered.', 404);
  if (doc.accountId !== state.settings.driveAccountId) throw bad('Connect this document’s Google Drive account to check access.', 409);

  try {
    const entries = await drive.forAccount(doc.accountId).listPermissions(doc.fileId);
    const permissions = entries.map(row => ({
      id: row.id, type: row.type, role: row.role, name: row.displayName || '',
      email: row.emailAddress || '', domain: row.domain || '',
      discoverable: row.allowFileDiscovery === true,
      inherited: row.permissionDetails?.some(detail => detail.inherited) === true,
      expiresAt: row.expirationTime || '',
    }));
    return { permissions, checkedAt: new Date().toISOString() };
  } catch (error) {
    if (error.kind === 'rate_limited') throw bad('Google Drive is rate-limiting access checks. Try again in a minute.', 429);
    if (error.status === 404) throw bad('This file is unavailable to the connected Google Drive account.', 404);
    if (error.status === 403) throw bad('This Google account cannot read the file’s permissions.', 403);
    if (error.status === 401) throw bad('Sign in to the server’s Google Drive account again.', 401);
    throw bad('Google Drive permissions could not be verified. Try refreshing access.', 424);
  }
}

module.exports = { createDrive, addDocument, shareDocument, revokeDocument, importKnownDocuments, documentAccess };
