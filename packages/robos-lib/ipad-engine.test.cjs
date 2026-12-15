'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');

const {
  createIpadEngine,
  buildIpadAppIconPng,
  IPAD_APP_TEMPLATES,
  FREE_APPLE_ID_MAX_SLOTS,
} = require('./ipad-engine');

function createMockExec(overrides = {}) {
  const calls = [];
  const runner = (cmd, args = [], opts = {}) => {
    calls.push({ cmd, args, cwd: opts.cwd });
    const key = `${cmd} ${args.join(' ')}`.trim();
    if (typeof overrides[key] === 'function') return overrides[key](cmd, args, opts);
    if (overrides[key]) return overrides[key];
    if (typeof overrides[cmd] === 'function') return overrides[cmd](cmd, args, opts);
    if (overrides[cmd]) return overrides[cmd];

    if (cmd === 'usbmuxd') return { status: 0, stdout: 'usbmuxd 1.1.1\n', stderr: '' };
    if (cmd === 'idevice_id' && args[0] === '--version') return { status: 0, stdout: 'idevice_id 1.4.0\n', stderr: '' };
    if (cmd === 'idevice_id' && args[0] === '-l') return { status: 0, stdout: '00008027-000639A921E3002E\n', stderr: '' };
    if (cmd === 'ideviceinstaller' && args[0] === '--version') return { status: 0, stdout: 'ideviceinstaller 1.2.0\n', stderr: '' };
    if (cmd === 'ideviceinstaller' && args.includes('list')) {
      return {
        status: 0,
        stdout: [
          'CFBundleIdentifier, CFBundleShortVersionString, CFBundleDisplayName',
          'com.SideStore.SideStore, "0.6.4", "SideStore"',
          'XTL-ABCD.com.robos.ipad.hub, "0.1.0", "RobOS"',
        ].join('\n'),
        stderr: '',
      };
    }
    if (cmd === 'ideviceinfo') {
      return {
        status: 0,
        stdout: [
          'DeviceName: Test iPad Pro',
          'DeviceClass: iPad',
          'ProductType: iPad8,1',
          'ProductVersion: 26.5.2',
          'BuildVersion: 23F84',
          'CPUArchitecture: arm64e',
          'WiFiAddress: 50:de:06:59:6c:0b',
        ].join('\n'),
        stderr: '',
      };
    }
    if (cmd === 'idevicepair') return { status: 0, stdout: 'SUCCESS: Validated pairing with device 00008027-000639A921E3002E\n', stderr: '' };
    if (cmd === 'pymobiledevice3' && args[0] === 'version') return { status: 0, stdout: '6.1.0\n', stderr: '' };
    if (cmd === 'pymobiledevice3' && args[0] === 'amfi' && args[1] === 'developer-mode-status') return { status: 0, stdout: 'true\n', stderr: '' };
    if (cmd === 'pymobiledevice3' && args[0] === 'amfi' && args[1] === 'reveal-developer-mode') return { status: 0, stdout: '', stderr: '' };
    if (cmd === 'xtool' && args[0] === '--version') return { status: 0, stdout: 'xtool 1.24.0\n', stderr: '' };
    if (cmd === 'xtool' && args[0] === 'sdk') return { status: 0, stdout: 'Installed (iPhoneOS 26.0)\n', stderr: '' };
    if (cmd === 'xtool' && args[0] === 'auth') return { status: 0, stdout: 'Logged in (Free Apple ID)\n', stderr: '' };
    if (cmd === 'xtool' && args[0] === 'dev' && args[1] === 'run') return { status: 0, stdout: 'Successfully installed!\n', stderr: '' };
    if (cmd === 'xtool' && args[0] === 'dev' && args[1] === 'build') {
      if (opts.cwd) {
        const outDir = path.join(opts.cwd, 'xtool');
        fs.mkdirSync(outDir, { recursive: true });
        fs.writeFileSync(path.join(outDir, 'RobOSiPadHub.ipa'), 'MOCK-IPA-BYTES');
      }
      return { status: 0, stdout: 'Built IPA\n', stderr: '' };
    }
    if (cmd === 'xtool' && args[0] === 'install') return { status: 0, stdout: 'Successfully installed!\n', stderr: '' };
    if (cmd === 'swift' && args[0] === '--version') return { status: 0, stdout: 'Swift version 6.4.3\n', stderr: '' };
    return { status: 127, stdout: '', stderr: 'not found' };
  };
  runner.calls = calls;
  return runner;
}

function httpGet(url) {
  return new Promise((resolve, reject) => {
    http.get(url, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks).toString('utf8') }));
    }).on('error', reject);
  });
}

describe('robos-lib/ipad-engine', () => {
  it('generates an opaque 24-bit RGB PNG icon without alpha channel (Apple icon spec)', () => {
    const png = buildIpadAppIconPng(64, [0, 188, 212]);
    assert.equal(png.slice(0, 8).toString('hex'), '89504e470d0a1a0a');
    assert.equal(png.slice(12, 16).toString('ascii'), 'IHDR');
    assert.equal(png.readUInt32BE(16), 64);
    assert.equal(png.readUInt32BE(20), 64);
    assert.equal(png[24], 8); // 8-bit depth
    assert.equal(png[25], 2); // color type 2 = RGB opaque (no alpha)
  });

  it('inspects Linux toolchain, discovers USB iPad, and tracks installed RobOS/SideStore apps', () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-ipad-engine-'));
    try {
      const mockExec = createMockExec();
      const engine = createIpadEngine({
        configDir: path.join(tmp, 'config'),
        dataDir: path.join(tmp, 'data'),
        hostIp: '192.168.1.42',
        iconSize: 64,
        execRunner: mockExec,
      });

      const tc = engine.inspectToolchain();
      assert.equal(tc.usbmuxd.installed, true);
      assert.equal(tc.xtool.installed, true);
      assert.equal(tc.xtool.version, 'xtool 1.24.0');
      assert.equal(tc.swift.installed, true);
      assert.equal(tc.darwinSdk.installed, true);
      assert.equal(tc.appleAuth.loggedIn, true);
      assert.equal(tc.readyFullDeploy, true);

      const disc = engine.discoverDevices();
      assert.equal(disc.connectedCount, 1);
      assert.equal(disc.devices[0].udid, '00008027-000639A921E3002E');
      assert.equal(disc.devices[0].name, 'Test iPad Pro');
      assert.equal(disc.devices[0].modelName, 'iPad Pro 11-inch (1st Gen)');
      assert.equal(disc.devices[0].paired, true);
      assert.equal(disc.devices[0].developerModeEnabled, true);

      const rev = engine.revealDeveloperMode('00008027-000639A921E3002E');
      assert.equal(rev.ok, true);
      assert.match(rev.message, /Revealed Developer Mode menu/);
      assert.equal(disc.devices[0].sideStoreInstalled, true);
      assert.equal(disc.devices[0].installedRobosApps.length, 2);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });

  it('generates valid xtool SwiftPM projects for all 3 iPad templates and enforces Free Apple ID 3-slot limit', () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-ipad-gen-'));
    try {
      const mockExec = createMockExec();
      const engine = createIpadEngine({
        configDir: path.join(tmp, 'config'),
        dataDir: path.join(tmp, 'data'),
        hostIp: '192.168.1.99',
        iconSize: 64,
        execRunner: mockExec,
      });

      for (const tpl of IPAD_APP_TEMPLATES) {
        const res = engine.generateXtoolProject(tpl.id);
        assert.equal(res.ok, true);
        const pkgSwift = fs.readFileSync(path.join(res.projectDir, 'Package.swift'), 'utf8');
        assert.match(pkgSwift, /\.library\(/);
        assert.match(pkgSwift, new RegExp(`name: "${tpl.moduleName}"`));
        const xtoolYml = fs.readFileSync(path.join(res.projectDir, 'xtool.yml'), 'utf8');
        assert.match(xtoolYml, /^version: 1/m);
        assert.match(xtoolYml, /infoPath: Info\.plist/);
        assert.match(xtoolYml, /iconPath: Resources\/AppIcon\.png/);
        const infoPlist = fs.readFileSync(path.join(res.projectDir, 'Info.plist'), 'utf8');
        assert.match(infoPlist, /NSAllowsLocalNetworking/);
        assert.match(infoPlist, /UIInterfaceOrientationLandscapeLeft/);
        assert.ok(fs.existsSync(path.join(res.projectDir, 'Resources', 'AppIcon.png')));
        assert.ok(fs.existsSync(path.join(res.projectDir, 'sideload-ipad.sh')));
      }

      const buildRes = engine.buildIpa('hub');
      assert.equal(buildRes.ok, true);
      assert.ok(buildRes.ipaPath && fs.existsSync(buildRes.ipaPath));

      // Deploy 3 distinct apps -> fills all 3 Free Apple ID slots
      assert.equal(engine.deployToIpad('hub').ok, true);
      assert.equal(engine.deployToIpad('smart-home').ok, true);
      assert.equal(engine.deployToIpad('media-reader').ok, true);

      const leases = engine.getLeases('00008027-000639A921E3002E');
      assert.equal(leases.usedSlots, FREE_APPLE_ID_MAX_SLOTS);
      assert.equal(leases.remainingSlots, 0);

      // Re-deploying an already-leased bundleId refreshes in place without failing
      assert.equal(engine.deployToIpad('hub').ok, true);

      // Deploying a 4th distinct bundleId under Free Apple ID is blocked with a clear message
      const fourth = engine.deployToIpad('voice-assistant');
      assert.equal(fourth.ok, false);
      assert.match(fourth.error, /3-app sideload limit reached/);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });

  it('falls back to downloading prebuilt unsigned IPA and signing locally via xtool install when Darwin SDK is not installed', () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-ipad-fallback-'));
    try {
      const mockExec = createMockExec({
        'xtool dev run -u 00008027-000639A921E3002E': { status: 1, stdout: '', stderr: 'Error: Darwin SDK is not installed (Xcode.xip required)\n' },
        curl: (_cmd, args) => {
          const outIdx = args.indexOf('-o');
          if (outIdx >= 0 && args[outIdx + 1]) {
            fs.writeFileSync(args[outIdx + 1], Buffer.alloc(4096, 0x50));
          }
          return { status: 0, stdout: '', stderr: '' };
        },
      });
      const engine = createIpadEngine({
        configDir: path.join(tmp, 'config'),
        dataDir: path.join(tmp, 'data'),
        hostIp: '192.168.1.34',
        iconSize: 64,
        execRunner: mockExec,
      });

      const deployed = engine.deployToIpad('voice-assistant');
      assert.equal(deployed.ok, true);
      assert.equal(deployed.bundleId, 'com.robos.ipad.assistant');
      assert.match(deployed.output, /Fetched prebuilt unsigned RobOSAssistant\.ipa/);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });

  it('serves zero-expiry .mobileconfig WebClips over the Companion LAN HTTP server', async () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-ipad-srv-'));
    const engine = createIpadEngine({
      configDir: path.join(tmp, 'config'),
      dataDir: path.join(tmp, 'data'),
      hostIp: '192.168.1.77',
      companionPort: 0,
      iconSize: 48,
      execRunner: createMockExec(),
    });
    try {
      const srv = await engine.startCompanionServer(0);
      assert.equal(srv.running, true);
      assert.ok(srv.port > 0);

      const health = await httpGet(`http://127.0.0.1:${srv.port}/api/health`);
      assert.equal(health.status, 200);
      assert.equal(JSON.parse(health.body).hostIp, '192.168.1.77');

      const mc = await httpGet(`http://127.0.0.1:${srv.port}/robos-apps.mobileconfig`);
      assert.equal(mc.status, 200);
      assert.match(mc.headers['content-type'], /x-apple-aspen-config/);
      assert.match(mc.body, /com\.apple\.webClip\.managed/);
      assert.match(mc.body, /http:\/\/192\.168\.1\.77:19234\//);
      assert.match(mc.body, /http:\/\/192\.168\.1\.77:19236\//);
    } finally {
      await engine.stopCompanionServer();
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });
});
