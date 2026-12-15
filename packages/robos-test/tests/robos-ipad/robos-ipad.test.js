'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');
const { spawnSync } = require('node:child_process');

const APP_DIR = path.resolve(__dirname, '../../../robos-ipad');
const CLI_PATH = path.resolve(__dirname, '../../../robos-cli/robos-ipad');
const iconsRegistry = require('../../../../packages/robos-icons');
const appMeshEngine = require('../../../../packages/robos-lib/app-mesh-engine');
const configSyncCatalog = require('../../../../packages/robos-lib/config-sync-catalog');
const { createIpadEngine } = require('../../../../packages/robos-lib/ipad-engine');

describe('RobOS iPad Studio Suite', () => {
  it('registers package.json, robos-ipad.desktop, icon.svg, icon.png, robos-icons, App Mesh, and Config Sync', () => {
    const pkg = JSON.parse(fs.readFileSync(path.join(APP_DIR, 'package.json'), 'utf8'));
    assert.equal(pkg.name, 'robos-ipad');
    assert.ok(fs.existsSync(path.join(APP_DIR, 'main.js')));
    assert.ok(fs.existsSync(path.join(APP_DIR, 'preload.js')));
    assert.ok(fs.existsSync(path.join(APP_DIR, 'renderer', 'index.html')));
    assert.ok(fs.existsSync(path.join(APP_DIR, 'renderer', 'app.js')));
    assert.ok(fs.existsSync(path.join(APP_DIR, 'renderer', 'style.css')));

    const desktop = fs.readFileSync(path.join(APP_DIR, 'robos-ipad.desktop'), 'utf8');
    assert.match(desktop, /X-RobOS-App=true/);
    assert.match(desktop, /X-RobOS-Category=System/);
    assert.match(desktop, /StartupWMClass=robos-ipad/);

    const svg = fs.readFileSync(path.join(APP_DIR, 'icon.svg'), 'utf8');
    assert.match(svg, /width="48"/);
    assert.match(svg, /#00bcd4/);
    assert.ok(fs.existsSync(path.join(APP_DIR, 'icon.png')));
    assert.ok(iconsRegistry.getIcon('robos-ipad'));

    const html = fs.readFileSync(path.join(APP_DIR, 'renderer', 'index.html'), 'utf8');
    for (const selectorId of [
      'tab-devices',
      'tab-toolchain',
      'tab-apps',
      'tab-refresh',
      'btn-pair-ipad',
      'btn-save-settings',
      'btn-xtool-setup',
      'btn-install-sidestore',
      'btn-toggle-companion',
      'btn-export-mobileconfig',
    ]) {
      assert.match(html, new RegExp(`id="${selectorId}"`));
    }

    const ports = appMeshEngine.getAppPortCatalog();
    assert.ok(ports.some((p) => p.appId === 'robos-ipad' && p.port === 19237));
    assert.ok(ports.some((p) => p.appId === 'ipad-companion-server' && p.port === 19238));

    const smartHomeCat = configSyncCatalog.CATEGORIES.find((c) => c.id === 'smart-home');
    assert.ok(smartHomeCat && smartHomeCat.include.includes('config/ipad-studio.json'));
  });

  it('generates xtool SwiftPM projects and zero-expiry .mobileconfig hermetically via CLI and engine', () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-ipad-suite-'));
    try {
      const cfgDir = path.join(tmp, 'config');
      const dataDir = path.join(tmp, 'data');
      const engine = createIpadEngine({
        configDir: cfgDir,
        dataDir,
        hostIp: '192.168.1.55',
        iconSize: 64,
      });

      const gen = engine.generateXtoolProject('hub');
      assert.equal(gen.ok, true);
      assert.equal(gen.bundleId, 'com.robos.ipad.hub');
      assert.ok(fs.existsSync(path.join(gen.projectDir, 'Package.swift')));
      assert.ok(fs.existsSync(path.join(gen.projectDir, 'xtool.yml')));
      assert.ok(fs.existsSync(path.join(gen.projectDir, 'Sources', 'RobOSiPadHub', 'ContentView.swift')));

      const profilePath = path.join(tmp, 'robos-apps.mobileconfig');
      const cliRes = spawnSync(
        process.execPath,
        [CLI_PATH, 'mobileconfig', '--out', profilePath, '--host-ip', '192.168.1.55'],
        {
          env: {
            ...process.env,
            ROBOS_CONFIG_DIR: cfgDir,
            ROBOS_IPAD_DATA_DIR: dataDir,
          },
          encoding: 'utf8',
        }
      );
      assert.equal(cliRes.status, 0);
      assert.ok(fs.existsSync(profilePath));
      const xml = fs.readFileSync(profilePath, 'utf8');
      assert.match(xml, /com\.apple\.webClip\.managed/);
      assert.match(xml, /http:\/\/192\.168\.1\.55:19234\//);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });
});
