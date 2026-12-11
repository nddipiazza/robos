'use strict';
// Uses the real packaged main process, downloader, extractor, UI and native shortcuts.
// Only the release transport is redirected to a local fixture server.
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const http = require('node:http');
const crypto = require('node:crypto');
const repo = path.resolve(__dirname, '../..');
const tools = name => require(process.env.ROBOS_PLAYWRIGHT && name === 'playwright-core' ? process.env.ROBOS_PLAYWRIGHT : path.join(repo, 'packages/app-manager/node_modules', name));
async function main() {
  const output = path.join(repo, 'run/app-manager-smoke'); fs.mkdirSync(output, { recursive: true });
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-manager-smoke-'));
  const source = path.join(temporary, 'fixture'); fs.mkdirSync(source);
  fs.writeFileSync(path.join(source, 'package.json'), '{"name":"robos-smoke-app","version":"1.0.0","main":"main.js"}');
  fs.writeFileSync(path.join(source, 'main.js'), `const {app,BrowserWindow}=require('electron');app.whenReady().then(()=>{const w=new BrowserWindow({webPreferences:{contextIsolation:true,nodeIntegration:false}});w.loadURL('data:text/html,<h1>Selected app opened successfully</h1>')});app.on('window-all-closed',()=>app.quit());`);
  const archive = path.join(temporary, 'fixture.tgz'); await tools('tar').c({ cwd: source, file: archive, gzip: true, portable: true }, ['.']);
  const payload = fs.readFileSync(archive), version = require('../../packages/app-manager/package.json').version;
  const labels = { 'smoke-one': 'Sample Notes', 'smoke-two': 'Sample Register', 'smoke-three': 'Sample Calendar' };
  const item = (id, group) => ({ id, label: labels[id], group, kind: 'app', description: 'An independently downloaded test app',
    version, dependencies: [], bytes: payload.length, unpackedBytes: 10000, sha256: crypto.createHash('sha256').update(payload).digest('hex'),
    url: `https://github.com/nddipiazza/robos/releases/download/apps-v${version}-${process.platform}-${process.arch}/${id}.tgz` });
  const catalog = { schema: 1, version, platform: process.platform, arch: process.arch, components: [item('smoke-one', 'Everyday & business'), item('smoke-two', 'Developer tools'), item('smoke-three', 'Everyday & business')] };
  const server = http.createServer((req, res) => { if (req.url.endsWith('.json')) { res.setHeader('Content-Type', 'application/json'); res.end(JSON.stringify(catalog)); } else res.end(payload); });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const env = { ...process.env, HOME: temporary, USERPROFILE: temporary, LOCALAPPDATA: path.join(temporary, 'AppData/Local'), APPDATA: path.join(temporary, 'AppData/Roaming') };
  fs.mkdirSync(env.LOCALAPPDATA, { recursive: true }); fs.mkdirSync(env.APPDATA, { recursive: true });
  delete env.ELECTRON_RUN_AS_NODE;
  const executablePath = process.platform === 'win32' ? path.join(repo, 'release/app-manager/win-unpacked/RobOS.exe') :
    process.platform === 'darwin' ? path.join(repo, `release/app-manager/${process.arch === 'arm64' ? 'mac-arm64' : 'mac'}/RobOS.app/Contents/MacOS/RobOS`) :
      path.join(repo, 'release/app-manager/linux-unpacked/robos-app-manager');
  const { _electron: electron } = tools('playwright-core');
  let application, applicationClosed = false;
  const steps = [];
  try {
    application = await electron.launch({ executablePath, args: ['--no-sandbox', '--disable-gpu', '--enable-logging=stderr'], env, timeout: 30000 });
    application.on('close', () => { applicationClosed = true; });
    await application.evaluate(({ dialog }, port) => {
      const original = globalThis.fetch;
      globalThis.fetch = (url, options) => original(`http://127.0.0.1:${port}/${String(url).split('/').pop()}`, options);
      globalThis.robosSmokeConfirmations = [];
      dialog.showMessageBox = async (_window, options) => { globalThis.robosSmokeConfirmations.push(options.message); return { response: 1 }; };
    }, server.address().port);
    const window = await application.firstWindow(); await window.waitForSelector('#refresh');
    await window.locator('#refresh').click(); await window.getByText('Sample Notes', { exact: true }).waitFor();
    const narrate = async text => { steps.push(text); await window.evaluate(text => {
      let card = document.getElementById('smoke-caption'); if (!card) { card = document.createElement('div'); card.id = 'smoke-caption'; card.setAttribute('role', 'status'); document.body.append(card); }
      card.textContent = text;
    }, text); };
    await narrate('Choose just one app. Other apps stay uninstalled.');
    await window.getByRole('checkbox', { name: 'Select Sample Notes', exact: true }).check();
    await window.locator('#install').click(); await window.getByText('Selected apps are ready to open.', { exact: true }).waitFor();
    await window.getByRole('button', { name: 'Open', exact: true }).waitFor();
    const state = await window.evaluate(() => window.robosManager.state());
    if (Object.keys(state.installed).join() !== 'smoke-one') throw new Error('An unselected app was installed');
    await narrate('The selected app is installed and has a native menu entry.');
    const locations = require('../../packages/app-manager/lib/paths.cjs').paths({ platform: process.platform, home: temporary, env });
    const shortcut = process.platform === 'win32' ? path.join(locations.shortcuts, 'smoke-one/RobOS Sample Notes.lnk') :
      process.platform === 'darwin' ? path.join(locations.shortcuts, 'smoke-one.app') : path.join(locations.shortcuts, 'robos-managed-smoke-one.desktop');
    if (!fs.existsSync(shortcut)) throw new Error('Missing native menu entry');
    await window.screenshot({ path: path.join(output, 'installed.png') });
    await narrate('Open the downloaded app using the shared RobOS runtime.');
    await window.getByRole('button', { name: 'Open', exact: true }).click();
    await window.getByText('Opened Sample Notes.', { exact: true }).waitFor();
    await window.getByRole('button', { name: 'Uninstall', exact: true }).waitFor();
    // Close managed child processes so removal can proceed. Query the test process
    // tree on Windows; Linux pkill matches only this isolated owner's app argument.
    const { execFileSync } = require('node:child_process');
    if (process.platform === 'win32') {
      const lease = JSON.parse(fs.readFileSync(path.join(locations.root, 'running/smoke-one.json')));
      if (lease.id !== 'smoke-one' || !Number.isSafeInteger(lease.pid)) throw new Error('Invalid fixture process');
      execFileSync('taskkill.exe', ['/PID', String(lease.pid), '/T', '/F'], { windowsHide: true, stdio: 'ignore' });
    }
    else { try { execFileSync('pkill', ['-P', String(application.process().pid), '-f', '--', '--app=smoke-one']); } catch {} }
    await new Promise(resolve => setTimeout(resolve, 500));
    await narrate('Uninstall the app and remove its native menu entry.');
    await window.getByRole('button', { name: 'Uninstall', exact: true }).click();
    try { await window.getByRole('button', { name: 'Open', exact: true }).waitFor({ state: 'detached', timeout: 10000 }); }
    catch (error) { throw new Error(`${error.message}\nUI status: ${await window.locator('#notice').innerText()}`); }
    const removedState = await window.evaluate(() => window.robosManager.state());
    if (Object.keys(removedState.installed).length) throw new Error('Uninstall left an installed component');
    if (fs.existsSync(shortcut)) throw new Error('Uninstall left a stale shortcut');
    await window.screenshot({ path: path.join(output, 'removed.png') });
    const installedApps = async () => Object.values((await window.evaluate(() => window.robosManager.state())).installed).filter(item => item.kind === 'app').map(item => item.id).sort();
    const expectApps = async ids => { const actual = await installedApps(); if (actual.join() !== [...ids].sort().join()) throw new Error(`Unexpected installed apps: ${actual}`); };
    await narrate('Select two apps from different groups and install them in one batch.');
    await window.getByRole('checkbox', { name: 'Select Sample Notes', exact: true }).check();
    await window.getByRole('checkbox', { name: 'Select Sample Register', exact: true }).check();
    await window.locator('#install').click(); await window.getByText('Selected apps are ready to open.', { exact: true }).waitFor();
    await expectApps(['smoke-one', 'smoke-two']);
    await narrate('Select both installed apps and uninstall them with one confirmation.');
    await window.getByRole('checkbox', { name: 'Select Sample Notes', exact: true }).check();
    await window.getByRole('checkbox', { name: 'Select Sample Register', exact: true }).check();
    const beforeBatch = await application.evaluate(() => globalThis.robosSmokeConfirmations.length);
    await window.locator('#uninstall').click(); await window.getByText('Selected apps were uninstalled.', { exact: true }).waitFor();
    await expectApps([]);
    if (await application.evaluate(() => globalThis.robosSmokeConfirmations.length) !== beforeBatch + 1) throw new Error('Batch removal asked for more than one confirmation');
    await narrate('Select the entire library, including apps hidden by the search filter.');
    await window.locator('#search').fill('Notes'); await window.locator('#select-library').click();
    await window.getByText('3 apps selected', { exact: true }).waitFor();
    await window.locator('#search').fill(''); await window.locator('#install').click();
    await window.getByText('Selected apps are ready to open.', { exact: true }).waitFor(); await expectApps(Object.keys(labels));
    await window.screenshot({ path: path.join(output, 'all-installed.png') });
    await narrate('Uninstall the entire library while keeping App Manager available.');
    await window.locator('#installed').click(); const beforeAll = await application.evaluate(() => globalThis.robosSmokeConfirmations.length);
    await window.locator('#uninstall-all').click();
    await window.getByText('All RobOS apps were uninstalled. App Manager is ready to install apps again.', { exact: true }).waitFor();
    await expectApps([]);
    if (!fs.existsSync(locations.root)) throw new Error('Uninstall all apps removed the manager data directory');
    if (await application.evaluate(() => globalThis.robosSmokeConfirmations.length) !== beforeAll + 1) throw new Error('Uninstall all apps asked for more than one confirmation');
    await narrate('Install an app again, then remove RobOS and its whole managed library.');
    await window.locator('#browse').click(); await window.getByRole('checkbox', { name: 'Select Sample Calendar', exact: true }).check();
    await window.locator('#install').click(); await window.getByText('Selected apps are ready to open.', { exact: true }).waitFor();
    const personal = path.join(temporary, '.config/robos/personal-settings.json'); fs.writeFileSync(personal, '{}');
    const closed = application.waitForEvent('close'); await window.locator('#remove-all').click(); await closed;
    if (fs.existsSync(locations.root)) throw new Error('Uninstall RobOS left managed app files');
    if (process.platform === 'win32' && fs.existsSync(locations.shortcuts)) throw new Error('Uninstall RobOS left Start menu entries');
    if (process.platform === 'darwin' && (fs.existsSync(locations.shortcuts) || fs.existsSync(locations.macManager))) throw new Error('Uninstall RobOS left its Mac applications');
    if (!fs.existsSync(personal)) throw new Error('Uninstall RobOS removed personal settings');
    fs.writeFileSync(path.join(output, 'results.json'), JSON.stringify({ passed: true, platform: process.platform, steps }, null, 2));
    console.log('Packaged manager: one, multiple and all app installs/removals, native shortcuts, launch, and full RobOS removal passed.');
  } catch (error) {
    fs.writeFileSync(path.join(output, 'results.json'), JSON.stringify({ passed: false, error: error.stack, steps }, null, 2));
    throw error;
  } finally {
    // A crashed or hung app must fail the test, not hang the release job.
    if (application && !applicationClosed) {
      await Promise.race([application.close().catch(() => {}), new Promise(resolve => setTimeout(resolve, 15000).unref())]);
      if (!applicationClosed) { try { application.process().kill('SIGKILL'); } catch {} }
    }
    await new Promise(resolve => server.close(resolve));
    try { fs.rmSync(temporary, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 }); }
    catch { console.warn(`Temporary test profile could not be removed: ${temporary}`); }
  }
}
if (require.main === module) main().catch(error => { console.error(error); process.exitCode = 1; });
