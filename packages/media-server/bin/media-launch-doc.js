#!/usr/bin/env node
'use strict';

/**
 * CLI for syncing & sharing the RobOS Media Server Google Drive Launch Doc:
 *   node packages/media-server/bin/media-launch-doc.js sync [--share email@gmail.com]
 *   node packages/media-server/bin/media-launch-doc.js status [--json]
 */

const http = require('node:http');
const os = require('node:os');
const {
  loadLaunchConfig,
  syncMediaLaunchGoogleDoc,
  withAuthToken,
} = require('../lib/google-launch-doc');
const { detectLanIp } = require('../server');

function fetchJson(url) {
  return new Promise((resolve) => {
    const req = http.get(url, { timeout: 4000 }, (res) => {
      let raw = '';
      res.on('data', c => raw += c);
      res.on('end', () => {
        try { resolve(JSON.parse(raw)); } catch { resolve(null); }
      });
    });
    req.on('error', () => resolve(null));
    req.on('timeout', () => { req.destroy(); resolve(null); });
  });
}

async function main() {
  const args = process.argv.slice(2);
  const cmd = args.find(a => !a.startsWith('-')) || 'sync';
  const asJson = args.includes('--json');

  const flagVal = (name) => {
    const i = args.indexOf(name);
    return i >= 0 && args[i + 1] ? args[i + 1] : '';
  };

  if (cmd === 'status') {
    const st = loadLaunchConfig();
    if (asJson) {
      console.log(JSON.stringify({ ok: true, state: st }, null, 2));
    } else {
      console.log(`Google Doc:    ${st.docUrl || '(not synced yet)'}`);
      console.log(`Drive Folder:  ${st.folderUrl || '(not synced yet)'}`);
      console.log(`Tunnel URL:    ${st.publicTunnelUrl || '(LAN only)'}`);
      console.log(`LAN URL:       ${st.lanUrl || `http://${detectLanIp()}:19234`}`);
      console.log(`Last Synced:   ${st.lastSyncedAt || 'never'}`);
    }
    return;
  }

  const port = Number(process.env.ROBOS_MEDIA_SERVER_PORT || 19234);
  const lanIp = detectLanIp();
  const serverBase = flagVal('--server') || `http://127.0.0.1:${port}`;
  const lanUrl = flagVal('--lan-url') || `http://${lanIp}:${port}`;
  const tunnelArg = args.includes('--tunnel-url') ? flagVal('--tunnel-url') : undefined;
  const shareArg = flagVal('--share');
  const shareEmails = shareArg ? shareArg.split(',').map(s => s.trim()).filter(Boolean) : [];

  const [info, erHealth] = await Promise.all([
    fetchJson(`${serverBase}/api/info`),
    fetchJson('http://127.0.0.1:19236/api/health'),
  ]);

  const counts = {
    ...(info?.counts || {}),
    books: Math.max(Number(info?.counts?.books || 0), Number(erHealth?.bookCount || 0)),
  };
  const serverName = info?.serverName || `RobOS Media Server (${os.hostname()})`;

  const saved = await syncMediaLaunchGoogleDoc({
    publicTunnelUrl: tunnelArg,
    lanUrl,
    counts,
    serverName,
    shareEmails,
  });

  const primaryBase = saved.publicTunnelUrl || saved.lanUrl || lanUrl;
  const result = {
    ok: true,
    docTitle: saved.docTitle,
    docUrl: saved.docUrl,
    folderUrl: saved.folderUrl,
    launchPageUrl: withAuthToken(primaryBase, '/', saved.mobileAuthToken),
    audioPlayerUrl: withAuthToken(primaryBase, '/audio-player/', saved.mobileAuthToken),
    moviePlayerUrl: withAuthToken(primaryBase, '/movie-player/', saved.mobileAuthToken),
    bookPlayerUrl: withAuthToken(primaryBase, '/ereader/', saved.mobileAuthToken),
    lanLaunchPageUrl: `${lanUrl}/`,
    counts,
  };

  if (asJson) {
    console.log(JSON.stringify(result, null, 2));
  } else {
    console.log(`Synced Google Doc: ${result.docTitle}`);
    console.log(`  Google Doc URL:  ${result.docUrl}`);
    console.log(`  Drive Folder:    ${result.folderUrl}`);
    console.log(`  Launch Page:     ${result.launchPageUrl}`);
    console.log(`  LAN Launch Page: ${result.lanLaunchPageUrl}`);
  }
}

main().catch((err) => {
  console.error('Error:', err.message);
  process.exit(1);
});
