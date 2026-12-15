'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFileSync } = require('node:child_process');
const { createIpadEngine, IPAD_APP_TEMPLATES } = require('../../packages/robos-lib/ipad-engine');

const root = path.resolve(__dirname, '../..');
const outDir = path.join(root, 'release', 'ipad');

function sha256Sync(file) {
  return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

function main() {
  fs.rmSync(outDir, { recursive: true, force: true });
  fs.mkdirSync(outDir, { recursive: true });

  const workDir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-ipad-ci-'));
  const engine = createIpadEngine({
    configDir: path.join(workDir, 'config'),
    dataDir: path.join(workDir, 'data'),
    hostIp: process.env.ROBOS_SERVER_IP || '192.168.1.25',
    iconSize: 1024,
  });

  const revision = execFileSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' }).trim();
  const built = [];
  const sums = [];

  for (const tpl of IPAD_APP_TEMPLATES) {
    const gen = engine.generateXtoolProject(
      tpl.id,
      tpl.id === 'voice-assistant' ? { hostIp: '' } : {}
    );
    console.log(`\n=== Building unsigned ${gen.packageName}.ipa (${gen.bundleId}) ===`);
    execFileSync('xtool', ['dev', 'build', '-c', 'release', '--ipa'], {
      cwd: gen.projectDir,
      stdio: 'inherit',
    });

    const xtDir = path.join(gen.projectDir, 'xtool');
    const ipaFile = fs.existsSync(xtDir)
      ? fs.readdirSync(xtDir).find((f) => f.endsWith('.ipa'))
      : null;
    if (!ipaFile) {
      throw new Error(`xtool did not emit an .ipa inside ${xtDir}`);
    }

    const srcIpa = path.join(xtDir, ipaFile);
    const destName = `${gen.packageName}.ipa`;
    const destIpa = path.join(outDir, destName);

    // Rename Payload/<Module>.app -> Payload/<DisplayName>.app and inject en.lproj/InfoPlist.strings
    // so iPadOS Home Screen, Spotlight, and Settings -> VPN & Device Management all show the human DisplayName
    // instead of the CamelCase Swift target name.
    const repackDir = fs.mkdtempSync(path.join(workDir, `repack-${tpl.id}-`));
    execFileSync('unzip', ['-q', srcIpa, '-d', repackDir]);
    const payloadDir = path.join(repackDir, 'Payload');
    const appFolder = fs.readdirSync(payloadDir).find((f) => f.endsWith('.app'));
    if (appFolder) {
      const oldAppDir = path.join(payloadDir, appFolder);
      const iconLabel = tpl.id === 'voice-assistant' ? 'Voice Assistant' : gen.displayName;
      const lprojDir = path.join(oldAppDir, 'en.lproj');
      fs.mkdirSync(lprojDir, { recursive: true });
      fs.writeFileSync(
        path.join(lprojDir, 'InfoPlist.strings'),
        `"CFBundleDisplayName" = "${iconLabel}";\n"CFBundleName" = "${gen.displayName}";\n`,
        'utf8'
      );
      const desiredFolder = `${gen.displayName}.app`;
      if (desiredFolder !== appFolder) {
        fs.renameSync(oldAppDir, path.join(payloadDir, desiredFolder));
      }
    }
    execFileSync('zip', ['-qr', destIpa, 'Payload'], { cwd: repackDir });

    const digest = sha256Sync(destIpa);
    const size = fs.statSync(destIpa).size;
    sums.push(`${digest}  ${destName}`);
    built.push({
      templateId: tpl.id,
      packageName: gen.packageName,
      displayName: gen.displayName,
      bundleId: gen.bundleId,
      fileName: destName,
      sizeBytes: size,
      sha256: digest,
    });
    console.log(`✔ Staged ${destName} (${(size / 1024).toFixed(1)} KB, sha256:${digest.slice(0, 12)})`);
  }

  fs.writeFileSync(path.join(outDir, 'SHA256SUMS.txt'), sums.join('\n') + '\n', 'utf8');
  fs.writeFileSync(
    path.join(outDir, 'build-manifest.json'),
    JSON.stringify({ revision, builtAt: new Date().toISOString(), apps: built }, null, 2) + '\n',
    'utf8'
  );
  fs.rmSync(workDir, { recursive: true, force: true });
}

if (require.main === module) {
  main();
}
