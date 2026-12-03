'use strict';

document.addEventListener('DOMContentLoaded', async () => {
  const countBadge = document.getElementById('commands-count-badge');
  const searchInput = document.getElementById('commands-search-input');
  const btnClearSearch = document.getElementById('btn-clear-search');
  const btnCloseWindow = document.getElementById('btn-close-window');
  const tabButtons = document.querySelectorAll('.category-tab-btn');
  const listContainer = document.getElementById('commands-list-container');
  const toastBanner = document.getElementById('toast-banner');
  const toastMessage = document.getElementById('toast-message');

  let allCommands = [];
  let currentCategory = 'all';
  let toastTimer = null;

  function escapeHtml(str) {
    if (!str) return '';
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function normalize(str) {
    return (str || '').toLowerCase().trim();
  }

  function showToast(msg, durationMs = 3000) {
    if (!toastBanner || !toastMessage) return;
    toastMessage.textContent = msg;
    toastBanner.classList.remove('hidden');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      toastBanner.classList.add('hidden');
    }, durationMs);
  }

  async function loadCommands() {
    if (window.voiceCommandsApi && typeof window.voiceCommandsApi.getCommands === 'function') {
      try {
        allCommands = await window.voiceCommandsApi.getCommands();
      } catch (err) {
        console.warn('Failed to load commands:', err);
      }
    }
    if (countBadge) {
      countBadge.textContent = allCommands.length;
    }
    renderCommands();
  }

  function renderCommands() {
    if (!listContainer) return;
    const query = normalize(searchInput?.value || '');

    let filtered = allCommands;
    if (currentCategory === 'apps') {
      filtered = filtered.filter(c => c.targetType === 'app');
    } else if (currentCategory === 'skills') {
      filtered = filtered.filter(c => c.targetType === 'skill');
    }

    if (query) {
      filtered = filtered.filter(c => {
        if (normalize(c.title).includes(query)) return true;
        if (normalize(c.description).includes(query)) return true;
        if (normalize(c.targetId).includes(query)) return true;
        return Array.isArray(c.matchers) && c.matchers.some(m => normalize(m).includes(query));
      });
    }

    if (filtered.length === 0) {
      listContainer.innerHTML = `
        <div class="empty-state">
          No voice commands matching "${escapeHtml(searchInput?.value || '')}"
        </div>`;
      return;
    }

    listContainer.innerHTML = '';
    filtered.forEach(cmd => {
      const card = document.createElement('div');
      card.className = 'command-card';

      const typeLabel = cmd.targetType === 'app' ? 'App' : 'Skill';
      const typeClass = cmd.targetType === 'app' ? 'app' : 'skill';

      const phrasesHtml = (cmd.matchers || []).slice(0, 5).map(p =>
        `<span class="cmd-phrase-pill" data-phrase="${escapeHtml(p)}" title="Click to test: &quot;${escapeHtml(p)}&quot;">&ldquo;${escapeHtml(p)}&rdquo;</span>`
      ).join('');

      card.innerHTML = `
        <div class="command-card-top">
          <div class="command-card-title-group">
            <span class="command-type-badge ${typeClass}">${typeLabel}</span>
            <span class="command-card-title">${escapeHtml(cmd.title)}</span>
            <span class="command-target-pill">${escapeHtml(cmd.targetId)}</span>
          </div>
          <button type="button" class="btn-test-card" data-phrase="${escapeHtml(cmd.matchers?.[0] || cmd.title)}">Test</button>
        </div>
        <div class="command-card-desc">${escapeHtml(cmd.description || '')}</div>
        <div class="command-phrases-group">
          <span class="phrases-label">Spoken Triggers:</span>
          ${phrasesHtml}
        </div>
      `;

      card.querySelector('.btn-test-card')?.addEventListener('click', (e) => {
        const phrase = e.currentTarget.getAttribute('data-phrase');
        testPhrase(phrase);
      });

      card.querySelectorAll('.cmd-phrase-pill').forEach(pill => {
        pill.addEventListener('click', (e) => {
          const phrase = e.currentTarget.getAttribute('data-phrase');
          testPhrase(phrase);
        });
      });

      listContainer.appendChild(card);
    });
  }

  async function testPhrase(phrase) {
    if (!phrase) return;
    showToast(`⚡ Sent to RobOS Voice HUD: "${phrase}"`);
    if (window.voiceCommandsApi && typeof window.voiceCommandsApi.testPhrase === 'function') {
      await window.voiceCommandsApi.testPhrase(phrase);
    }
  }

  // Search input events
  searchInput?.addEventListener('input', () => {
    const val = searchInput.value || '';
    if (btnClearSearch) {
      if (val.trim()) {
        btnClearSearch.classList.remove('hidden');
      } else {
        btnClearSearch.classList.add('hidden');
      }
    }
    renderCommands();
  });

  btnClearSearch?.addEventListener('click', () => {
    if (searchInput) {
      searchInput.value = '';
      searchInput.focus();
    }
    btnClearSearch.classList.add('hidden');
    renderCommands();
  });

  // Category tab switching
  tabButtons.forEach(btn => {
    btn.addEventListener('click', () => {
      tabButtons.forEach(b => b.classList.remove('active'));
      btn.classList.add('active');
      currentCategory = btn.getAttribute('data-tab') || 'all';
      renderCommands();
    });
  });

  // Close button & Escape key
  btnCloseWindow?.addEventListener('click', () => {
    if (window.voiceCommandsApi && typeof window.voiceCommandsApi.closeWindow === 'function') {
      window.voiceCommandsApi.closeWindow();
    } else {
      window.close();
    }
  });

  window.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') {
      if (window.voiceCommandsApi && typeof window.voiceCommandsApi.closeWindow === 'function') {
        window.voiceCommandsApi.closeWindow();
      } else {
        window.close();
      }
    }
  });

  const settingsTabs = [...document.querySelectorAll('[role="tab"]')];
  function selectTab(tab) {
    if (tab.id !== 'tab-device') stopMicrophoneTest();
    settingsTabs.forEach(button => {
      const selected = button === tab;
      button.setAttribute('aria-selected', String(selected));
      button.tabIndex = selected ? 0 : -1;
      document.getElementById(button.getAttribute('aria-controls')).hidden = !selected;
    });
  }
  settingsTabs.forEach((tab, index) => {
    tab.addEventListener('click', () => selectTab(tab));
    tab.addEventListener('keydown', event => {
      let next;
      if (event.key === 'ArrowRight') next = (index + 1) % settingsTabs.length;
      if (event.key === 'ArrowLeft') next = (index + settingsTabs.length - 1) % settingsTabs.length;
      if (event.key === 'Home') next = 0;
      if (event.key === 'End') next = settingsTabs.length - 1;
      if (next === undefined) return;
      event.preventDefault();
      selectTab(settingsTabs[next]);
      settingsTabs[next].focus();
    });
  });

  const deviceSelect = document.getElementById('select-settings-device');
  const refreshDevices = document.getElementById('btn-refresh-devices');
  const saveDevice = document.getElementById('btn-save-device');
  const deviceStatus = document.getElementById('device-status');
  const testDevice = document.getElementById('btn-test-device');
  const testStatus = document.getElementById('microphone-test-status');
  const wave = document.getElementById('microphone-wave');
  const ctx = wave.getContext('2d');
  let testing = false;
  let testGeneration = 0;
  function drawWave(samples = []) {
    ctx.clearRect(0, 0, wave.width, wave.height);
    ctx.strokeStyle = '#00bcd4';
    ctx.beginPath();
    ctx.moveTo(0, 45); ctx.lineTo(wave.width, 45);
    samples.forEach((sample, index) => {
      const height = Math.min(42, sample * 180);
      const x = (index + .5) * wave.width / samples.length;
      ctx.moveTo(x, 45 - height); ctx.lineTo(x, 45 + height);
    });
    ctx.stroke();
  }
  function resetTest(text = 'Microphone test stopped.') {
    testing = false;
    testDevice.textContent = 'Test microphone';
    testDevice.setAttribute('aria-pressed', 'false');
    testStatus.textContent = text;
    drawWave();
  }
  function stopMicrophoneTest() {
    testGeneration++;
    if (testing) window.voiceCommandsApi.stopMicrophoneTest().catch(() => {});
    resetTest();
  }
  window.voiceCommandsApi.onMicrophoneTestData(data => {
    if (data.generation !== testGeneration) return;
    if (data.error) { resetTest(`Could not test microphone: ${data.error}`); return; }
    if (data.stopped) { resetTest(); return; }
    if (!testing) return;
    drawWave(data.samples);
    wave.dataset.frames = String(Number(wave.dataset.frames || 0) + 1);
    testStatus.textContent = data.level > .005 ? 'Microphone is receiving sound.' : 'Listening — speak into your microphone.';
  });
  testDevice.addEventListener('click', async () => {
    if (testing) { stopMicrophoneTest(); return; }
    const generation = ++testGeneration;
    testing = true;
    testDevice.textContent = 'Stop test';
    testDevice.setAttribute('aria-pressed', 'true');
    testStatus.textContent = 'Starting microphone test… (stops automatically after 30 seconds)';
    wave.dataset.frames = '0';
    try {
      await window.voiceCommandsApi.startMicrophoneTest(deviceSelect.value, generation);
    } catch (error) {
      if (generation === testGeneration) resetTest(`Could not test microphone: ${error.message}`);
    }
  });
  window.addEventListener('beforeunload', stopMicrophoneTest);
  drawWave();
  function deviceMessage(text, error = false) {
    deviceStatus.textContent = text;
    deviceStatus.dataset.error = String(error);
  }
  async function loadDevices() {
    stopMicrophoneTest();
    testDevice.disabled = true;
    deviceSelect.disabled = saveDevice.disabled = refreshDevices.disabled = true;
    deviceMessage('Loading microphones…');
    try {
      const [devices, prefs] = await Promise.all([
        window.voiceCommandsApi.listDevices(), window.voiceCommandsApi.getPrefs(),
      ]);
      deviceSelect.replaceChildren();
      for (const device of devices) {
        deviceSelect.add(new Option(device.name, String(device.id)));
      }
      const savedId = String(prefs.configuredDevice || 'default');
      const selected = devices.find(device => device.legacyId === savedId)?.id || savedId;
      const available = devices.some(device => String(device.id) === selected);
      if (!available) {
        const missing = new Option(`Unavailable microphone (${selected})`, selected);
        missing.disabled = true;
        deviceSelect.add(missing);
      }
      deviceSelect.value = selected;
      deviceSelect.disabled = false;
      saveDevice.disabled = testDevice.disabled = !available;
      deviceMessage(available ? '' : 'The saved microphone is unavailable. Choose another input or refresh.', !available);
    } catch (error) {
      deviceMessage(`Could not load microphones: ${error.message}`, true);
    } finally {
      refreshDevices.disabled = false;
    }
  }
  deviceSelect.addEventListener('change', () => {
    stopMicrophoneTest();
    testDevice.disabled = false;
    saveDevice.disabled = false;
    deviceMessage('Selection not saved yet.');
  });
  refreshDevices.addEventListener('click', loadDevices);
  saveDevice.addEventListener('click', async () => {
    saveDevice.disabled = deviceSelect.disabled = refreshDevices.disabled = true;
    try {
      const saved = await window.voiceCommandsApi.savePrefs({ configuredDevice: deviceSelect.value });
      if (!saved || saved.configuredDevice !== deviceSelect.value) throw new Error('Device selection was not saved');
      deviceMessage('Microphone saved. It will be used for the next recording.');
    } catch (error) {
      deviceMessage(`Could not save microphone: ${error.message}`, true);
    } finally {
      saveDevice.disabled = deviceSelect.disabled = refreshDevices.disabled = false;
    }
  });

  // ── Voice Isolation & RobOS User Voice Profiles Tab ─────────────────────
  const selectVoiceMode = document.getElementById('select-voice-mode');
  const chkIsolateSpeaker = document.getElementById('chk-isolate-speaker');
  const chkRequireAuthSpeaker = document.getElementById('chk-require-auth-speaker');
  const selectTargetSpeaker = document.getElementById('select-target-speaker');
  const selectIsolationSensitivity = document.getElementById('select-isolation-sensitivity');
  const speakerProfileTitle = document.getElementById('speaker-profile-title');
  const speakerProfileDetail = document.getElementById('speaker-profile-detail');
  const btnEnrollVoiceSample = document.getElementById('btn-enroll-voice-sample');
  const btnClearVoiceProfile = document.getElementById('btn-clear-voice-profile');
  const authorizedUsersList = document.getElementById('authorized-users-list');
  const speakerIsolationStatusEl = document.getElementById('speaker-isolation-status');
  let lastSpeakerPayload = null;
  let enrollingSample = false;

  function speakerMessage(text, isError = false) {
    if (!speakerIsolationStatusEl) return;
    speakerIsolationStatusEl.textContent = text || '';
    speakerIsolationStatusEl.dataset.error = String(Boolean(isError));
  }

  function renderSpeakerIsolationPanel(payload) {
    if (!payload) return;
    lastSpeakerPayload = payload;
    const iso = payload.isolation || {};
    const people = Array.isArray(payload.robosPeople) ? payload.robosPeople : [];
    const activeUid = payload.activeUserUid || '';
    const activePerson = people.find((p) => p.uid === activeUid);

    if (selectVoiceMode && payload.voiceMode) {
      selectVoiceMode.value = payload.voiceMode === 'assistant' ? 'assistant' : 'journal';
    }
    if (chkIsolateSpeaker) {
      chkIsolateSpeaker.checked = payload.onlyRecordMe !== undefined ? Boolean(payload.onlyRecordMe) : Boolean(iso.enabled);
    }
    if (chkRequireAuthSpeaker) {
      chkRequireAuthSpeaker.checked = payload.requireAuthorizedSpeaker !== false;
    }
    if (selectIsolationSensitivity && iso.sensitivity) {
      selectIsolationSensitivity.value = iso.sensitivity;
    }

    if (selectTargetSpeaker) {
      const currentTarget = String(iso.targetUserUid || '');
      selectTargetSpeaker.replaceChildren();
      const autoLabel = activePerson
        ? `Active RobOS User — ${activePerson.shortName} (${activePerson.hasVoiceProfile ? '✓ Voice Profile' : 'Direct-Mic Auto-Lock'})`
        : 'Active RobOS User (Auto)';
      selectTargetSpeaker.add(new Option(autoLabel, ''));
      for (const p of people) {
        const tag = p.hasVoiceProfile
          ? `✓ Voice Profile (${p.voiceProfile?.sampleCount || 1} sample${(p.voiceProfile?.sampleCount || 1) === 1 ? '' : 's'})`
          : 'No voiceprint yet';
        selectTargetSpeaker.add(new Option(`${p.name} — ${tag}`, p.uid));
      }
      selectTargetSpeaker.value = currentTarget;
    }

    if (authorizedUsersList) {
      authorizedUsersList.replaceChildren();
      for (const p of people) {
        const row = document.createElement('label');
        row.className = 'authorized-user-row';
        const isAuth = p.authorizedForCommands !== false;
        const badgeText = p.hasVoiceProfile
          ? `✓ Voiceprint (${p.voiceProfile?.sampleCount || 1})`
          : 'Needs voice sample';
        row.innerHTML = `
          <span class="authorized-user-left">
            <input type="checkbox" data-uid="${escapeHtml(p.uid)}" ${isAuth ? 'checked' : ''} />
            <span>${escapeHtml(p.name)}</span>
          </span>
          <span class="authorized-user-badge ${p.hasVoiceProfile ? 'enrolled' : ''}">${escapeHtml(badgeText)}</span>
        `;
        const cb = row.querySelector('input[type="checkbox"]');
        cb?.addEventListener('change', async () => {
          if (!window.voiceCommandsApi?.setSpeakerCommandAuth) return;
          try {
            const updated = await window.voiceCommandsApi.setSpeakerCommandAuth({
              target: p.uid,
              authorizedForCommands: cb.checked,
            });
            renderSpeakerIsolationPanel(updated);
            speakerMessage(
              cb.checked
                ? `${p.shortName} is now authorized to run voice commands.`
                : `Revoked voice command authorization for ${p.shortName}.`,
              false
            );
          } catch (err) {
            speakerMessage(err.message, true);
          }
        });
        authorizedUsersList.appendChild(row);
      }
    }

    const resolvedUid = iso.resolvedTargetUid || activeUid;
    const resolvedPerson = people.find((p) => p.uid === resolvedUid);
    if (speakerProfileTitle) {
      speakerProfileTitle.textContent = resolvedPerson
        ? `${resolvedPerson.name} (${resolvedPerson.shortName})`
        : (iso.resolvedTargetName || 'Main Speaker');
    }
    if (speakerProfileDetail) {
      if (iso.enrolled) {
        speakerProfileDetail.textContent = `Enrolled on RobOS User object · ${iso.sampleCount || 1} voice sample${(iso.sampleCount || 1) === 1 ? '' : 's'} · ${iso.engine || 'CAM++'} (${iso.stats?.ignoredUtterances || 0} background voices ignored)`;
      } else {
        speakerProfileDetail.textContent = `No permanent voiceprint enrolled yet — using Direct-Mic-Line Auto-Lock. Record a 3.5s sample to save your neural voiceprint onto your RobOS User profile.`;
      }
    }
    if (btnClearVoiceProfile) {
      btnClearVoiceProfile.disabled = !iso.enrolled || enrollingSample;
    }
  }

  async function loadSpeakerIsolation() {
    if (!window.voiceCommandsApi || typeof window.voiceCommandsApi.getSpeakerIsolation !== 'function') return;
    try {
      const payload = await window.voiceCommandsApi.getSpeakerIsolation();
      renderSpeakerIsolationPanel(payload);
    } catch (err) {
      speakerMessage(`Could not load speaker isolation settings: ${err.message}`, true);
    }
  }

  async function persistSpeakerIsolationPatch(patch, confirmMsg) {
    if (!window.voiceCommandsApi || typeof window.voiceCommandsApi.saveSpeakerIsolation !== 'function') return;
    try {
      const updated = await window.voiceCommandsApi.saveSpeakerIsolation(patch);
      renderSpeakerIsolationPanel(updated);
      if (confirmMsg) speakerMessage(confirmMsg, false);
    } catch (err) {
      speakerMessage(`Could not save speaker isolation settings: ${err.message}`, true);
    }
  }

  selectVoiceMode?.addEventListener('change', () => {
    persistSpeakerIsolationPatch(
      { voiceMode: selectVoiceMode.value },
      selectVoiceMode.value === 'assistant'
        ? 'Switched to Assistant Mode — listening for "Commander" commands.'
        : 'Switched to Journal Mode — recording voice notes without running commands.'
    );
  });

  chkIsolateSpeaker?.addEventListener('change', () => {
    persistSpeakerIsolationPatch(
      { onlyRecordMe: chkIsolateSpeaker.checked, isolateMainSpeaker: chkIsolateSpeaker.checked },
      chkIsolateSpeaker.checked
        ? '"Only Record Me" enabled — ignoring other voices in the room.'
        : '"Only Record Me" disabled — transcribing all speakers.'
    );
  });

  chkRequireAuthSpeaker?.addEventListener('change', () => {
    persistSpeakerIsolationPatch(
      { requireAuthorizedSpeaker: chkRequireAuthSpeaker.checked },
      chkRequireAuthSpeaker.checked
        ? 'Authorized Users Only enabled — unauthorized voices cannot run commands.'
        : 'Override active — any speaker can run voice commands.'
    );
  });

  selectTargetSpeaker?.addEventListener('change', () => {
    persistSpeakerIsolationPatch(
      { targetSpeakerUid: selectTargetSpeaker.value },
      'Updated target RobOS User for voice isolation.'
    );
  });

  selectIsolationSensitivity?.addEventListener('change', () => {
    persistSpeakerIsolationPatch(
      { speakerIsolationSensitivity: selectIsolationSensitivity.value },
      `Filter strength set to ${selectIsolationSensitivity.value}.`
    );
  });

  btnEnrollVoiceSample?.addEventListener('click', async () => {
    if (enrollingSample || !window.voiceCommandsApi?.enrollSpeakerFromMic) return;
    stopMicrophoneTest();
    enrollingSample = true;
    btnEnrollVoiceSample.disabled = true;
    if (btnClearVoiceProfile) btnClearVoiceProfile.disabled = true;
    btnEnrollVoiceSample.textContent = 'Recording 3.5s… Speak now!';
    speakerMessage('Speak clearly with a direct line to your microphone for 3.5 seconds…', false);

    try {
      const target = selectTargetSpeaker?.value || lastSpeakerPayload?.activeUserUid || 'Main Speaker';
      const res = await window.voiceCommandsApi.enrollSpeakerFromMic({
        target,
        durationMs: 3500,
        device: deviceSelect?.value || undefined,
      });
      if (!res || !res.ok) {
        throw new Error(res?.error || 'Voice sample enrollment failed.');
      }
      renderSpeakerIsolationPanel(res);
      speakerMessage(`Saved voice sample #${res.sampleCount || 1} onto RobOS User ${res.speakerName || target}!`, false);
    } catch (err) {
      speakerMessage(err.message, true);
    } finally {
      enrollingSample = false;
      btnEnrollVoiceSample.disabled = false;
      btnEnrollVoiceSample.textContent = 'Record 3.5s Voice Sample';
      if (btnClearVoiceProfile && lastSpeakerPayload?.isolation) {
        btnClearVoiceProfile.disabled = !lastSpeakerPayload.isolation.enrolled;
      }
    }
  });

  btnClearVoiceProfile?.addEventListener('click', async () => {
    if (!window.voiceCommandsApi?.removeSpeakerProfile) return;
    const target = lastSpeakerPayload?.isolation?.resolvedTargetUid || selectTargetSpeaker?.value || lastSpeakerPayload?.activeUserUid;
    if (!target) return;
    try {
      const res = await window.voiceCommandsApi.removeSpeakerProfile(target);
      if (res && res.isolation) renderSpeakerIsolationPanel(res);
      speakerMessage(`Cleared voice profile for ${res?.speaker?.shortName || target}.`, false);
    } catch (err) {
      speakerMessage(`Could not clear voice profile: ${err.message}`, true);
    }
  });

  if (window.voiceCommandsApi?.onSpeakerIsolationUpdated) {
    window.voiceCommandsApi.onSpeakerIsolationUpdated((payload) => renderSpeakerIsolationPanel(payload));
  }
  if (window.voiceCommandsApi?.onVoiceIgnored) {
    window.voiceCommandsApi.onVoiceIgnored((evt) => {
      if (evt?.status && lastSpeakerPayload) {
        renderSpeakerIsolationPanel({ ...lastSpeakerPayload, isolation: evt.status });
      }
    });
  }

  // Initialize
  await loadDevices();
  await loadSpeakerIsolation();
  await loadCommands();
});
