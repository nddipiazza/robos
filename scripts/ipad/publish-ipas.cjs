'use strict';

const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFileSync } = require('node:child_process');
const { client } = require('../app-manager/publish-release.cjs');

const root = path.resolve(__dirname, '../..');
const releaseDir = path.join(root, 'release', 'ipad');
const TAG = process.env.ROBOS_IPAD_RELEASE_TAG || 'ipad-apps-latest';

function sha256Sync(file) {
  return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

async function publish() {
  if (!process.env.GITHUB_TOKEN) {
    throw new Error('Publishing requires GITHUB_TOKEN');
  }
  const revision = execFileSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' }).trim();
  const files = fs.readdirSync(releaseDir).filter((f) => f.endsWith('.ipa') || f === 'SHA256SUMS.txt' || f === 'build-manifest.json');
  if (!files.some((f) => f === 'RobOSAssistant.ipa')) {
    throw new Error('Missing RobOSAssistant.ipa in release/ipad');
  }

  const request = client(process.env.GITHUB_TOKEN);
  const api = 'https://api.github.com/repos/nddipiazza/robos';

  let release = (await request(`${api}/releases/tags/${TAG}`, { allow404: true })).data;
  if (!release) {
    release = (await request(`${api}/releases`, {
      method: 'POST',
      json: {
        tag_name: TAG,
        target_commitish: revision,
        name: 'RobOS iPadOS Developer Mode Unsigned IPAs (Latest)',
        draft: false,
        prerelease: true,
        body: 'Unsigned arm64-apple-ios .ipa packages built from Swift 6 source via xtool. Sign locally on Linux with your own Apple ID via `./packages/robos-cli/robos-ipad deploy voice-assistant` or `xtool install`.',
      },
    })).data;
  }

  const existingAssets = (await request(`${api}/releases/${release.id}/assets?per_page=100`)).data || [];
  for (const name of files) {
    const filePath = path.join(releaseDir, name);
    const hash = sha256Sync(filePath);
    const existing = existingAssets.find((a) => a.name === name);
    if (existing) {
      if (existing.digest === `sha256:${hash}` && existing.size === fs.statSync(filePath).size && existing.state === 'uploaded') {
        console.log(`Unchanged ${name}, skipping re-upload.`);
        continue;
      }
      await request(`${api}/releases/assets/${existing.id}`, { method: 'DELETE' });
    }
    const uploadUrl = new URL(release.upload_url.split('{')[0]);
    uploadUrl.searchParams.set('name', name);
    await request(uploadUrl.href, { method: 'POST', file: filePath });
    console.log(`Uploaded ${name} (sha256:${hash.slice(0, 12)})`);
  }

  await request(`${api}/releases/${release.id}`, {
    method: 'PATCH',
    json: {
      target_commitish: revision,
      name: 'RobOS iPadOS Developer Mode Unsigned IPAs (Latest)',
      draft: false,
      prerelease: true,
      body: [
        `Unsigned \`arm64-apple-ios\` packages built at commit \`${revision.slice(0, 8)}\` with \`xtool\`.`,
        '',
        'Sign and install directly onto a Developer Mode iPad from Ubuntu Linux without downloading a 12 GB `Xcode.xip`:',
        '```bash',
        './packages/robos-cli/robos-ipad deploy voice-assistant',
        './packages/robos-cli/robos-ipad deploy hub',
        '```',
      ].join('\n'),
    },
  });

  console.log(`Published https://github.com/nddipiazza/robos/releases/tag/${TAG}`);
}

if (require.main === module) {
  publish().catch((err) => {
    console.error(err);
    process.exitCode = 1;
  });
}

module.exports = { publish };
