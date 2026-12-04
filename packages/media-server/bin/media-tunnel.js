#!/usr/bin/env node
'use strict';

/**
 * Managed Cloudflare HTTPS Tunnel for RobOS Media Server (:19234).
 *
 * Mirrors `robos-shopping-lists-tunnel`:
 *   1. Runs `cloudflared tunnel --no-autoupdate --protocol http2 --url http://127.0.0.1:19234`
 *   2. Captures the `https://*.trycloudflare.com` URL
 *   3. Saves it to `~/.config/robos/media-server-launch.json`
 *   4. Triggers `POST http://127.0.0.1:19234/api/launch-doc/sync` so the Google Drive Doc
 *      (`RobOS Media Server — Launch Page`) automatically updates its launch buttons!
 */

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const { spawn } = require('node:child_process');
const { saveLaunchConfig } = require('../lib/google-launch-doc');
const { detectLanIp } = require('../server');

const mediaPort = Number(process.env.ROBOS_MEDIA_SERVER_PORT || 19234);
const lanUrl = `http://${detectLanIp()}:${mediaPort}`;

function resolveCloudflaredBin() {
  const candidates = [
    process.env.CLOUDFLARED_BIN,
    path.join(os.homedir(), '.local', 'bin', 'cloudflared'),
    '/usr/local/bin/cloudflared',
    '/usr/bin/cloudflared',
  ].filter(Boolean);
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  return 'cloudflared';
}

function triggerServerDocSync(publicTunnelUrl) {
  return new Promise((resolve) => {
    const body = JSON.stringify({ publicTunnelUrl, lanUrl });
    const req = http.request({
      hostname: '127.0.0.1',
      port: mediaPort,
      path: '/api/launch-doc/sync',
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(body),
      },
      timeout: 30000,
    }, (res) => {
      let raw = '';
      res.on('data', c => raw += c);
      res.on('end', () => {
        try { resolve(JSON.parse(raw)); } catch { resolve(null); }
      });
    });
    req.on('error', () => resolve(null));
    req.on('timeout', () => { req.destroy(); resolve(null); });
    req.end(body);
  });
}

const bin = resolveCloudflaredBin();
const child = spawn(bin, [
  'tunnel',
  '--no-autoupdate',
  '--protocol', 'http2',
  '--url', `http://127.0.0.1:${mediaPort}`,
], { stdio: ['ignore', 'pipe', 'pipe'] });

let tail = '';
let activeOrigin = '';

async function onChunk(data) {
  const text = String(data);
  process.stderr.write(text);
  tail = (tail + text).slice(-16000);
  const m = tail.match(/https:\/\/[a-z0-9-]+\.trycloudflare\.com/i);
  if (!m || m[0] === activeOrigin) return;
  activeOrigin = m[0];
  saveLaunchConfig({ publicTunnelUrl: activeOrigin, lanUrl });
  console.log(`[RobOS Media Tunnel] Public HTTPS tunnel active: ${activeOrigin}`);
  const syncRes = await triggerServerDocSync(activeOrigin);
  if (syncRes?.ok) {
    console.log(`[RobOS Media Tunnel] Updated Google Drive Doc: ${syncRes.state?.docUrl}`);
  }
}

child.stdout.on('data', onChunk);
child.stderr.on('data', onChunk);
child.on('error', (err) => {
  console.error('[RobOS Media Tunnel] Failed to spawn cloudflared:', err.message);
  process.exit(1);
});
child.on('exit', (code) => process.exit(code || 1));

for (const sig of ['SIGTERM', 'SIGINT']) {
  process.on(sig, () => {
    child.kill(sig);
    setTimeout(() => process.exit(0), 3000).unref();
  });
}
