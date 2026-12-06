'use strict';

const fs = require('node:fs');
const path = require('node:path');

function discover(configDir) {
  function read(file) {
    try { return JSON.parse(fs.readFileSync(path.join(configDir, file), 'utf8')); } catch { return {}; }
  }

  const shopping = read('household/shopping-lists.json');
  const media = read('media-server-launch.json');
  const calendar = read('google-calendar-settings.json');
  const camera = read('camera-watch/web-share.json');
  const theater = read('game-theater/settings.json');
  const docs = new Map();
  function add(name, fields) {
    const candidate = fields?.docId || fields?.docUrl;
    const match = String(candidate || '').match(/^(?:https:\/\/docs\.google\.com\/document\/d\/)?([\w-]{10,150})(?:\/edit(?:[?#].*)?)?$/);
    if (match) docs.set(match[1], { name, file: match[1] });
  }

  for (const list of shopping.lists || []) {
    add(list.docTitle || list.name || 'Shopping list', { docId: list.docId || shopping.sync?.docIds?.[list.id], docUrl: list.docUrl || shopping.sync?.docUrls?.[list.id] });
  }
  add('RobOS Media Library', media);
  add('RobOS Calendar', calendar.accessDoc);
  for (const [id, entry] of Object.entries(calendar.calendarDocs || {})) {
    add(entry.docTitle || entry.name || 'Calendar ' + id, entry);
  }
  add('RobOS Camera Watch', camera);
  for (const [id, entry] of Object.entries(theater.playerDocs || {})) {
    add(entry.docTitle || entry.name || 'Game Theater ' + id, entry);
  }

  return { docs: [...docs.values()] };
}

module.exports = { discover };
