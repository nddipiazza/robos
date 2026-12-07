'use strict';
const { randomUUID } = require('node:crypto');
const fs = require('node:fs');
const { isIPv4 } = require('node:net');
const path = require('node:path');

const DEFAULT_PORT = 19406;
const INVITE = /^robos1\.([a-f0-9]{64})\.([a-f0-9]{32})$/;
const DEVICE_ID = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/;
const DEVICE_TOKEN = /^([a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12})\.[a-f0-9]{64}$/;
const APP_ID = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const boundedText = (value, limit) => typeof value === 'string' && value.trim() && value.length <= limit && !/[\u0000-\u001f\u007f]/.test(value);
const object = value => value && typeof value === 'object' && !Array.isArray(value);

function httpsOrigin(value) {
  if (typeof value !== 'string' || value.length > 255) throw new Error('Enter the Rowbose server HTTPS address');
  const address = value.trim();
  let url;
  try { if (/^https:\/\//i.test(address)) url = new URL(address); } catch {}
  if (!url || url.protocol !== 'https:' || url.username || url.password || url.pathname !== '/' ||
      address.includes('?') || address.includes('#') || address.includes('\\')) {
    throw new Error('Enter the Rowbose server HTTPS address, without a path');
  }
  return url.origin;
}

function setupServices(value) {
  if (!Array.isArray(value) || value.length > 30) throw new Error('Invalid services in the setup profile');
  const rows = value.map(row => {
    if (!object(row) || !boundedText(row.name, 80) || !boundedText(row.url, 512) ||
        !['media', 'web', 'config-share'].includes(row.type)) throw new Error('Invalid setup profile service');
    const url = new URL(row.url);
    if (url.username || url.password || row.url.includes('?') || row.url.includes('#') || row.url.includes('\\')) {
      throw new Error('Use a service URL without credentials, query parameters, or fragments');
    }
    if (row.type === 'media') {
      const local = /^10\.|^192\.168\.|^172\.(1[6-9]|2[0-9]|3[01])\./.test(url.hostname) &&
        isIPv4(url.hostname);
      if (url.pathname !== '/' || (url.protocol !== 'https:' && !(url.protocol === 'http:' && local))) {
        throw new Error('Use an HTTPS media server origin or a private LAN IPv4 address');
      }
      return { type: row.type, name: row.name, url: url.origin };
    }
    if (url.protocol !== 'https:') throw new Error('Use an HTTPS address for server links');
    if (row.type === 'config-share' && (url.origin !== 'https://drive.google.com' ||
        !/^\/drive\/folders\/[A-Za-z0-9_-]+\/?$/.test(url.pathname))) {
      throw new Error('Use the Config Sync share’s Google Drive folder link');
    }
    return { type: row.type, name: row.name, url: url.href };
  });
  if (new Set(rows.map(row => row.type + '|' + row.url)).size !== rows.length) {
    throw new Error('Duplicate service in the setup profile');
  }
  return rows;
}

function validateProfile(value) {
  if (!object(value) || value.schema !== 1 || !boundedText(value.name, 80) ||
      !Number.isSafeInteger(value.revision) || value.revision < 1 ||
      !Array.isArray(value.apps) || value.apps.length > 100 ||
      !value.apps.every(id => typeof id === 'string' && id.length <= 80 && APP_ID.test(id)) ||
      new Set(value.apps).size !== value.apps.length || !object(value.settings)) {
    throw new Error('Invalid RobOS setup profile');
  }
  const settings = {};
  for (const [key, setting] of Object.entries(value.settings)) {
    const valid = key === 'theme' ? ['dark', 'light'].includes(setting) :
      ['toast_enabled', 'notification_sound', 'dnd_default'].includes(key) && typeof setting === 'boolean';
    if (!valid) throw new Error('The setup profile contains an unsupported setting');
    settings[key] = setting;
  }
  return { schema: 1, name: value.name, revision: value.revision, apps: value.apps, settings,
    ...(value.services !== undefined && { services: setupServices(value.services) }) };
}

function readJSON(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); }
  catch (error) { if (error.code === 'ENOENT' && fallback !== undefined) return fallback; throw error; }
}

function writeJSON(file, value) {
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  const temp = file + '.' + randomUUID() + '.tmp';
  try {
    fs.writeFileSync(temp, JSON.stringify(value, null, 2) + '\n', { mode: 0o600, flag: 'wx' });
    fs.renameSync(temp, file);
  } finally {
    fs.rmSync(temp, { force: true });
  }
}

module.exports = { DEFAULT_PORT, INVITE, DEVICE_ID, DEVICE_TOKEN, boundedText, object, httpsOrigin, validateProfile, readJSON, writeJSON };
