'use strict';

let currentOverview = null;

function esc(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function showToast(msg, isError = false) {
  const el = document.getElementById('status-toast');
  if (!el) return;
  el.textContent = msg;
  el.className = isError ? 'toast error' : 'toast';
  clearTimeout(showToast._timer);
  showToast._timer = setTimeout(() => {
    el.className = 'toast hidden';
  }, 6000);
}

function appendConsole(text) {
  const box = document.getElementById('console-output');
  if (!box) return;
  const ts = new Date().toLocaleTimeString();
  box.textContent = `[${ts}] ${text}\n\n${box.textContent}`.slice(0, 24000);
}

function getActiveUdid() {
  const devices = currentOverview?.discovery?.devices || [];
  return devices.find((d) => d.connected)?.udid || devices[0]?.udid || '';
}

function renderDevices(ov) {
  const container = document.getElementById('devices-list');
  const devices = ov.discovery?.devices || [];
  if (!devices.length) {
    const hint = ov.discovery?.rawUsbHint
      ? `<p class="mono-line">USB bus detected: ${esc(ov.discovery.rawUsbHint)} — unlock the iPad and click "Pair USB iPad".</p>`
      : '';
    container.innerHTML = `
      <div class="card">
        <h3>No iPad Connected Yet</h3>
        <p class="muted">Plug your iPad into this Linux machine via USB, unlock the screen, and click <strong>Pair USB iPad ("Trust")</strong>.</p>
        ${hint}
      </div>`;
    return;
  }

  container.innerHTML = devices.map((d) => {
    const badgeClass = d.connected ? (d.paired ? 'pill ok' : 'pill warn') : 'pill';
    const badgeText = d.connected ? (d.paired ? 'USB Connected & Paired' : 'USB Connected · Tap Trust') : 'Saved (Unplugged)';
    const devBadge = d.developerModeEnabled === true
      ? '<span class="pill ok">Developer Mode: ON</span>'
      : (d.developerModeEnabled === false ? '<span class="pill warn">Developer Mode: OFF</span>' : '');
    const appsHtml = d.installedRobosApps?.length
      ? `<p class="muted"><strong>Installed RobOS / SideStore apps:</strong> ${d.installedRobosApps.map((a) => `<code>${esc(a.name)}</code>`).join(', ')}</p>`
      : '<p class="muted">No RobOS or SideStore .ipa installed on this iPad yet.</p>';
    return `
      <div class="card" data-udid="${esc(d.udid)}">
        <div class="card-header-row">
          <div>
            <h3>${esc(d.name)}</h3>
            <p class="muted">${esc(d.modelName)} · iPadOS ${esc(d.osVersion || '?')} (${esc(d.cpuArchitecture)})</p>
          </div>
          <div style="display:flex;gap:6px;flex-wrap:wrap;justify-content:flex-end;">
            <span class="${badgeClass}">${esc(badgeText)}</span>
            ${devBadge}
          </div>
        </div>
        <p class="mono-line">UDID: ${esc(d.udid)}</p>
        ${appsHtml}
        <div class="card-actions">
          <button class="btn primary btn-reveal-devmode" data-udid="${esc(d.udid)}" type="button">Reveal Developer Mode in iPad Settings</button>
          <button class="btn secondary btn-pair-one" data-udid="${esc(d.udid)}" type="button">Validate / Pair USB</button>
        </div>
      </div>`;
  }).join('');

  container.querySelectorAll('.btn-reveal-devmode').forEach((btn) => {
    btn.addEventListener('click', async () => {
      btn.disabled = true;
      try {
        const res = await window.robosIpad.revealDeveloperMode(btn.dataset.udid);
        showToast(res.message || res.error || 'Reveal sent', !res.ok);
      } finally {
        btn.disabled = false;
        await refreshAll();
      }
    });
  });

  container.querySelectorAll('.btn-pair-one').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const res = await window.robosIpad.pairDevice(btn.dataset.udid);
      showToast(res.message || res.error || 'Pair finished', !res.ok);
      await refreshAll();
    });
  });
}

function renderToolchain(ov) {
  const tc = ov.toolchain;
  const items = [
    { label: 'usbmuxd USB Daemon', ok: tc.usbmuxd.installed, detail: tc.usbmuxd.installed ? 'Active socket daemon' : 'Missing (`sudo apt install usbmuxd`)' },
    { label: 'libimobiledevice', ok: tc.libimobiledevice.installed, detail: tc.libimobiledevice.installed ? 'idevice_id / ideviceinfo / idevicepair ready' : 'Missing (`libimobiledevice-utils`)' },
    { label: 'ideviceinstaller', ok: tc.ideviceinstaller.installed, detail: tc.ideviceinstaller.installed ? 'App inspector ready' : 'Missing (`ideviceinstaller`)' },
    { label: 'pymobiledevice3 (AMFI)', ok: Boolean(tc.pymobiledevice3?.installed), detail: tc.pymobiledevice3?.installed ? 'Unhides Developer Mode menu' : 'Missing (`./scripts/setup-ipad-dev.sh`)' },
    { label: 'xtool (Linux Xcode)', ok: tc.xtool.installed, detail: tc.xtool.installed ? tc.xtool.version : 'Missing (`./scripts/setup-ipad-dev.sh`)' },
    { label: 'Swift 6 Toolchain', ok: tc.swift.installed, detail: tc.swift.installed ? tc.swift.version : 'Missing (`./scripts/setup-ipad-dev.sh`)' },
    { label: 'Darwin iOS SDK (Xcode.xip)', ok: tc.darwinSdk.installed, detail: tc.darwinSdk.status },
    { label: 'Apple ID Signing Auth', ok: tc.appleAuth.loggedIn, detail: tc.appleAuth.status },
    { label: 'SideStore.ipa Cache', ok: tc.sideStore.cached, detail: tc.sideStore.cached ? tc.sideStore.path : 'Will auto-download on demand' },
  ];

  document.getElementById('toolchain-grid').innerHTML = items.map((item) => `
    <div class="card">
      <div class="card-header-row">
        <h3>${esc(item.label)}</h3>
        <span class="pill ${item.ok ? 'ok' : 'warn'}">${item.ok ? 'Ready' : 'Action Needed'}</span>
      </div>
      <p class="muted">${esc(item.detail)}</p>
    </div>`).join('');

  const cmds = (tc.nextSteps || []).map((s) => `# ${s.title}\n${s.command}`).join('\n\n')
    || '# All Linux -> iPadOS Developer Mode tools are ready!\n./packages/robos-cli/robos-ipad deploy hub';
  document.getElementById('toolchain-commands').textContent = cmds;
}

function renderTemplates(ov) {
  const grid = document.getElementById('templates-grid');
  grid.innerHTML = (ov.templates || []).map((tpl) => {
    const projectPath = `${ov.settings.projectsDir}/${tpl.packageName}`;
    return `
      <div class="card" data-template="${esc(tpl.id)}">
        <div class="card-header-row">
          <div>
            <h3>${esc(tpl.displayName)} (<code>${esc(tpl.packageName)}</code>)</h3>
            <p class="mono-line">${esc(tpl.bundleId)}</p>
          </div>
          ${tpl.recommendedForFreeAppleId ? '<span class="pill ok">Recommended · 1 Free Slot</span>' : '<span class="pill">1 Slot</span>'}
        </div>
        <p class="muted">${esc(tpl.summary)}</p>
        <ul class="cap-list">
          ${(tpl.capabilities || []).map((c) => `<li>${esc(c)}</li>`).join('')}
        </ul>
        <div class="card-actions">
          <button class="btn primary btn-deploy-tpl" data-id="${esc(tpl.id)}" type="button">Build &amp; Sideload to iPad</button>
          <button class="btn secondary btn-gen-tpl" data-id="${esc(tpl.id)}" type="button">Generate Swift Project</button>
          <button class="btn secondary btn-build-tpl" data-id="${esc(tpl.id)}" type="button">Build .ipa Only</button>
          <button class="btn ghost btn-open-tpl" data-path="${esc(projectPath)}" type="button">Open Folder</button>
        </div>
      </div>`;
  }).join('');

  grid.querySelectorAll('.btn-gen-tpl').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const res = await window.robosIpad.generateProject(btn.dataset.id, {});
      appendConsole(`Generated ${res.packageName} (${res.bundleId}) at ${res.projectDir}\nFiles: ${res.files.join(', ')}`);
      showToast(`Generated ${res.packageName} SwiftPM project`);
    });
  });

  grid.querySelectorAll('.btn-build-tpl').forEach((btn) => {
    btn.addEventListener('click', async () => {
      btn.disabled = true;
      appendConsole(`Building ${btn.dataset.id} .ipa via xtool...`);
      try {
        const res = await window.robosIpad.buildIpa(btn.dataset.id, {});
        appendConsole(`${res.output || ''}${res.hint ? `\nHint: ${res.hint}` : ''}`);
        showToast(res.ok ? `Built IPA: ${res.ipaPath || res.projectDir}` : (res.hint || 'Build failed'), !res.ok);
      } finally {
        btn.disabled = false;
        await refreshAll();
      }
    });
  });

  grid.querySelectorAll('.btn-deploy-tpl').forEach((btn) => {
    btn.addEventListener('click', async () => {
      btn.disabled = true;
      const udid = getActiveUdid();
      appendConsole(`Building, signing & sideloading '${btn.dataset.id}' to iPad ${udid || '(auto)'}...`);
      try {
        const res = await window.robosIpad.deployToIpad(btn.dataset.id, { udid });
        appendConsole(`${res.output || res.error || ''}${res.hint ? `\nHint: ${res.hint}` : ''}`);
        showToast(res.ok ? `Sideloaded ${res.bundleId} onto ${res.deviceName}!` : (res.error || res.hint || 'Deploy failed'), !res.ok);
      } finally {
        btn.disabled = false;
        await refreshAll();
      }
    });
  });

  grid.querySelectorAll('.btn-open-tpl').forEach((btn) => {
    btn.addEventListener('click', () => window.robosIpad.openPath(btn.dataset.path));
  });
}

function renderLeasesAndCompanion(ov) {
  const ls = ov.leases;
  const pill = document.getElementById('slot-pill');
  if (ls.accountType === 'paid') {
    pill.textContent = `Paid Developer · ${ls.usedSlots} Active Apps (365-Day)`;
    pill.className = 'pill ok';
  } else {
    pill.textContent = `${ls.usedSlots} / ${ls.maxSlots} Free Apple ID Slots · 7-Day Refresh`;
    pill.className = ls.remainingSlots === 0 ? 'pill warn' : 'pill';
  }

  const compLine = document.getElementById('companion-url-line');
  const compBtn = document.getElementById('btn-toggle-companion');
  if (ov.companion?.running) {
    compLine.textContent = `Companion LAN Server LIVE: ${ov.companion.url} (open in Safari on your iPad)`;
    compBtn.textContent = 'Stop Companion LAN Server';
  } else {
    compLine.textContent = `Companion LAN Server: stopped (will listen on http://${ov.settings.hostIp}:${ov.companion?.port || 19238})`;
    compBtn.textContent = `Start Companion LAN Server (:${ov.companion?.port || 19238})`;
  }

  const container = document.getElementById('leases-container');
  if (!ls.leases?.length) {
    container.innerHTML = '<p class="muted">No sideloaded .ipa certificate leases recorded yet. Sideloading RobOS iPad Hub or SideStore automatically tracks its 7-day refresh countdown here.</p>';
    return;
  }

  container.innerHTML = `
    <table class="lease-table">
      <thead>
        <tr>
          <th>App</th>
          <th>Bundle ID</th>
          <th>iPad</th>
          <th>Expires</th>
          <th>Status</th>
          <th>Action</th>
        </tr>
      </thead>
      <tbody>
        ${ls.leases.map((l) => `
          <tr>
            <td><strong>${esc(l.appName)}</strong></td>
            <td><code>${esc(l.bundleId)}</code></td>
            <td>${esc(l.deviceName)}</td>
            <td>${esc(new Date(l.expiresAt).toLocaleString())}</td>
            <td><span class="pill ${l.expired || l.expiringSoon ? 'warn' : 'ok'}">${l.expired ? 'Expired' : `${l.daysRemaining}d left`}</span></td>
            <td><button class="btn ghost btn-rm-lease" data-bundle="${esc(l.bundleId)}" data-udid="${esc(l.udid)}" type="button">Clear Slot</button></td>
          </tr>`).join('')}
      </tbody>
    </table>`;

  container.querySelectorAll('.btn-rm-lease').forEach((btn) => {
    btn.addEventListener('click', async () => {
      await window.robosIpad.removeLease(btn.dataset.bundle, btn.dataset.udid);
      await refreshAll();
    });
  });
}

async function refreshAll() {
  const ov = await window.robosIpad.getOverview();
  currentOverview = ov;

  document.getElementById('input-host-ip').value = ov.settings.hostIp || '';
  document.getElementById('input-bundle-prefix').value = ov.settings.bundlePrefix || 'com.robos.ipad';
  document.getElementById('select-account-type').value = ov.settings.accountType || 'free';

  document.getElementById('devmode-steps').innerHTML = (ov.developerModeSteps || []).map((s) => (
    `<li><strong>${esc(s.title)}</strong><span>${esc(s.detail)}</span></li>`
  )).join('');

  renderDevices(ov);
  renderToolchain(ov);
  renderTemplates(ov);
  renderLeasesAndCompanion(ov);
}

document.addEventListener('DOMContentLoaded', async () => {
  document.querySelectorAll('.tab').forEach((tab) => {
    tab.addEventListener('click', () => {
      document.querySelectorAll('.tab').forEach((t) => t.classList.remove('active'));
      document.querySelectorAll('.panel').forEach((p) => p.classList.remove('active'));
      tab.classList.add('active');
      document.getElementById(tab.dataset.panel)?.classList.add('active');
    });
  });

  document.getElementById('btn-refresh').addEventListener('click', refreshAll);

  document.getElementById('btn-pair-ipad').addEventListener('click', async () => {
    const res = await window.robosIpad.pairDevice(getActiveUdid());
    showToast(res.message || res.error || 'Pairing request finished', !res.ok);
    await refreshAll();
  });

  document.getElementById('btn-save-settings').addEventListener('click', async () => {
    await window.robosIpad.updateSettings({
      hostIp: document.getElementById('input-host-ip').value.trim(),
      bundlePrefix: document.getElementById('input-bundle-prefix').value.trim(),
      accountType: document.getElementById('select-account-type').value,
    });
    showToast('Saved RobOS Host & Apple Developer account settings');
    await refreshAll();
  });

  document.getElementById('btn-open-xcode-dl').addEventListener('click', () => {
    window.robosIpad.openExternal('https://developer.apple.com/download/all/?q=Xcode');
  });

  document.getElementById('btn-xtool-setup').addEventListener('click', async () => {
    const res = await window.robosIpad.openTerminalSetup('setup');
    showToast(res.ok ? `Opened ${res.terminal} running '${res.command}'` : res.error, !res.ok);
  });

  document.getElementById('btn-xtool-auth').addEventListener('click', async () => {
    const res = await window.robosIpad.openTerminalSetup('auth');
    showToast(res.ok ? `Opened ${res.terminal} running '${res.command}'` : res.error, !res.ok);
  });

  document.getElementById('btn-install-custom-ipa').addEventListener('click', async () => {
    const res = await window.robosIpad.pickAndInstallIpa(getActiveUdid());
    if (res?.canceled) return;
    appendConsole(`${res.output || res.error || ''}${res.hint ? `\nHint: ${res.hint}` : ''}`);
    showToast(res.ok ? `Installed ${res.ipaPath}!` : (res.error || res.hint || 'Install failed'), !res.ok);
    await refreshAll();
  });

  document.getElementById('btn-install-sidestore').addEventListener('click', async (ev) => {
    const btn = ev.currentTarget;
    btn.disabled = true;
    appendConsole('Installing SideStore.ipa to connected iPad via xtool...');
    try {
      const res = await window.robosIpad.installSideStore(getActiveUdid());
      appendConsole(`${res.output || res.error || ''}${res.hint ? `\nHint: ${res.hint}` : ''}`);
      showToast(res.ok ? 'Installed SideStore onto your iPad!' : (res.error || res.hint || 'SideStore install failed'), !res.ok);
    } finally {
      btn.disabled = false;
      await refreshAll();
    }
  });

  document.getElementById('btn-toggle-companion').addEventListener('click', async () => {
    const next = !currentOverview?.companion?.running;
    const res = await window.robosIpad.toggleCompanionServer(next);
    showToast(res.running ? `Companion LAN server live at ${res.url}` : 'Companion LAN server stopped');
    await refreshAll();
  });

  document.getElementById('btn-export-mobileconfig').addEventListener('click', async () => {
    const res = await window.robosIpad.exportMobileConfig({});
    if (res?.canceled) return;
    showToast(res.ok ? `Saved ${res.outFile}` : 'Export failed', !res.ok);
  });

  document.getElementById('btn-clear-console').addEventListener('click', () => {
    document.getElementById('console-output').textContent = '';
  });

  await refreshAll();
});
