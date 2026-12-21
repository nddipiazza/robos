'use strict';

(function () {
  const $ = (id) => document.getElementById(id);

  const state = {
    serviceUrl: 'http://192.168.1.25:19240',
    status: null,
    speakers: [],
    formHydrated: false,
    resolvedDisplayName: '',
    resolvedProvider: '',
    autoRefreshTimer: null,
    initialTabChosen: false,
  };

  function showToast(msg, durationMs = 3500) {
    const el = $('toast-bar');
    el.textContent = msg;
    el.classList.remove('hidden');
    clearTimeout(el._timer);
    el._timer = setTimeout(() => el.classList.add('hidden'), durationMs);
  }

  function setErrorBanner(msg) {
    const el = $('banner-error');
    if (!msg) {
      el.classList.add('hidden');
      $('banner-error-text').textContent = '';
      return;
    }
    $('banner-error-text').textContent = msg;
    el.classList.remove('hidden');
  }

  function escapeHtml(str) {
    return String(str ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  function switchTab(tabName) {
    document.querySelectorAll('.tab-btn').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.tab === tabName);
    });
    document.querySelectorAll('.tab-panel').forEach((panel) => {
      panel.classList.toggle('active', panel.id === `panel-${tabName}`);
    });
    if (tabName === 'radar') {
      drawRadar();
    }
  }

  function populateSpeakerSelect(speakers, selectedTarget) {
    const select = $('select-speaker');
    const currentVal = selectedTarget !== undefined ? selectedTarget : select.value;
    select.innerHTML = '';

    const blank = document.createElement('option');
    blank.value = '';
    blank.textContent = '-- Select a Smart Speaker --';
    select.appendChild(blank);

    const allOpt = document.createElement('option');
    allOpt.value = 'all';
    allOpt.textContent = 'All Home Smart Speakers';
    select.appendChild(allOpt);

    for (const spk of speakers || []) {
      const opt = document.createElement('option');
      opt.value = spk.ip;
      const statusDot = spk.online === false ? '[Offline]' : '[Online]';
      opt.textContent = `${spk.name || spk.ip} (${spk.ip}) ${statusDot}`;
      opt.dataset.name = spk.name || spk.ip;
      select.appendChild(opt);
    }

    if (currentVal) {
      const exists = Array.from(select.options).some((o) => o.value === currentVal);
      if (!exists) {
        const custom = document.createElement('option');
        custom.value = currentVal;
        custom.textContent = `${currentVal} (Saved Speaker)`;
        select.appendChild(custom);
      }
      select.value = currentVal;
    }
  }

  function hydrateFormFromConfig(cfg, force = false) {
    if (!cfg || (state.formHydrated && !force)) return;
    state.formHydrated = true;

    const loc = cfg.location || {};
    const spk = cfg.speaker || {};
    const det = cfg.detection || {};
    const qh = cfg.quietHours || {};

    $('input-address').value = loc.streetAddress || '';
    $('input-lat').value = loc.lat !== null && loc.lat !== undefined ? loc.lat : '';
    $('input-lon').value = loc.lon !== null && loc.lon !== undefined ? loc.lon : '';
    state.resolvedDisplayName = loc.displayName || '';
    state.resolvedProvider = loc.geocodeProvider || '';
    renderLocationPreview(loc.displayName, loc.lat, loc.lon, loc.geocodeProvider);

    populateSpeakerSelect(state.speakers, spk.target || '');
    $('select-voice').value = spk.voice || 'af_heart';
    $('select-style').value = det.announcementStyle || 'detailed';
    $('chk-chime').checked = spk.prependChime !== false;
    $('input-volume').value = typeof spk.volume === 'number' ? spk.volume : '';

    $('input-max-dist').value = det.maxDistanceMiles ?? 3.0;
    $('input-max-alt').value = det.maxAltitudeFeet ?? 12000;
    $('input-min-alt').value = det.minAltitudeFeet ?? 300;
    $('input-poll-sec').value = det.pollIntervalSeconds ?? 30;
    $('input-cooldown').value = det.cooldownMinutes ?? 15;
    $('input-radar-radius').value = det.radarRadiusMiles ?? 15;
    $('select-provider').value = det.apiProvider || 'auto';
    $('chk-commercial-only').checked = Boolean(det.commercialOnly);
    $('chk-lookup-routes').checked = det.lookupRoutes !== false;

    $('chk-quiet-enabled').checked = Boolean(qh.enabled);
    $('input-quiet-start').value = qh.start || '22:00';
    $('input-quiet-end').value = qh.end || '07:00';
    $('chk-enabled').checked = cfg.configured ? Boolean(cfg.enabled) : true;
  }

  function renderLocationPreview(displayName, lat, lon, provider) {
    const box = $('location-preview');
    const hasCoords =
      lat !== null &&
      lat !== undefined &&
      lat !== '' &&
      lon !== null &&
      lon !== undefined &&
      lon !== '' &&
      Number.isFinite(Number(lat)) &&
      Number.isFinite(Number(lon));
    if (hasCoords) {
      box.classList.add('resolved');
      box.innerHTML =
        `<div><strong>My Location:</strong> ${escapeHtml(displayName || $('input-address').value || 'Custom coordinates')}</div>` +
        `<div class="muted">Coordinates: ${Number(lat).toFixed(5)}, ${Number(lon).toFixed(5)}` +
        (provider ? ` &middot; Geocoded via ${escapeHtml(provider)}` : '') +
        `</div>`;
    } else {
      box.classList.remove('resolved');
      box.innerHTML =
        `<div class="muted">No location resolved yet. Enter your street address and click <strong>Find Address</strong>.</div>`;
    }
  }

  function renderStatus() {
    const st = state.status;
    const pill = $('service-state-pill');
    const toggleBtn = $('btn-toggle-enable');

    if (!st || st.unreachable) {
      pill.textContent = 'OFFLINE';
      pill.className = 'state-pill state-offline';
      toggleBtn.disabled = true;
      $('banner-unconfigured').classList.add('hidden');
      setErrorBanner(st?.error || `Cannot connect to ${state.serviceUrl}`);
      return;
    }

    setErrorBanner(st.lastError ? `Flight API warning: ${st.lastError}` : '');

    const svcState = st.state || 'unconfigured';
    const labels = {
      unconfigured: 'UNCONFIGURED',
      monitoring: 'MONITORING',
      paused: 'PAUSED',
      quiet_hours: 'QUIET HOURS',
    };
    pill.textContent = labels[svcState] || svcState.toUpperCase();
    pill.className = `state-pill state-${svcState}`;

    $('header-subtitle').textContent =
      `Connected to ${st.hostname || state.serviceUrl} (${state.serviceUrl})`;

    const unconfiguredBanner = $('banner-unconfigured');
    if (!st.configured) {
      const savedSpeakerName = st.config?.speaker?.targetName || st.config?.speaker?.target || '';
      const bannerBody = unconfiguredBanner.querySelector('.banner-body');
      if (bannerBody) {
        if (savedSpeakerName) {
          bannerBody.innerHTML =
            `<strong>Enter Your Street Address:</strong> ` +
            `<strong>${escapeHtml(savedSpeakerName)}</strong> is pre-configured as your notification speaker. ` +
            `Enter your street address below, click <strong>Find Address</strong>, and click <strong>Save &amp; Activate Service</strong> to start monitoring overhead flights.`;
        } else {
          bannerBody.innerHTML =
            `<strong>Configuration Required:</strong> ` +
            `The Nearby Flight Service is currently idle and will not check flight APIs or announce anything until you set your ` +
            `<strong>street address ("My Location")</strong> and choose a <strong>Smart Speaker</strong> below.`;
        }
      }
      unconfiguredBanner.classList.remove('hidden');
      toggleBtn.disabled = true;
      toggleBtn.textContent = 'Pause';
      if (!state.initialTabChosen) {
        state.initialTabChosen = true;
        switchTab('setup');
        setTimeout(() => {
          const addrInput = $('input-address');
          if (addrInput && !addrInput.value) addrInput.focus();
        }, 120);
      }
    } else {
      unconfiguredBanner.classList.add('hidden');
      toggleBtn.disabled = false;
      toggleBtn.textContent = st.enabled ? 'Pause' : 'Resume';
      if (!state.initialTabChosen) {
        state.initialTabChosen = true;
        switchTab('radar');
      }
    }

    // KPIs
    $('kpi-audible').textContent = String(st.audibleCount ?? 0);
    $('kpi-radar').textContent = String(st.radarCount ?? 0);
    $('kpi-notified').textContent = String(st.totalNotifications ?? 0);
    $('badge-radar').textContent = String(st.radarCount ?? 0);
    $('badge-history').textContent = String((st.history || []).length);

    if (st.lastPollAt) {
      const t = new Date(st.lastPollAt).toLocaleTimeString();
      $('kpi-poll').textContent = `${t} (${st.lastProvider || 'api'})`;
    } else {
      $('kpi-poll').textContent = st.configured ? 'Waiting for first poll' : 'Idle (unconfigured)';
    }

    const cfg = st.config || {};
    const loc = cfg.location || {};
    const det = cfg.detection || {};
    if (st.configured && loc.streetAddress) {
      $('radar-location-label').textContent =
        `${loc.streetAddress} (${Number(loc.lat).toFixed(4)}, ${Number(loc.lon).toFixed(4)})`;
    } else {
      $('radar-location-label').textContent = 'My Location not configured yet';
    }
    $('radar-ring-label').textContent =
      `Audible ring: ${det.maxDistanceMiles ?? 3} mi (<= ${Number(det.maxAltitudeFeet ?? 12000).toLocaleString()} ft) · Radar: ${det.radarRadiusMiles ?? 15} mi`;

    renderFlightsList(st);
    renderHistoryList(st);
    drawRadar();
  }

  function formatReasonBadge(f) {
    if (f.audible && f.inCooldown) return '<span class="tag tag-announced">Announced</span>';
    if (f.audible) return '<span class="tag tag-audible">Audible Overhead</span>';
    const map = {
      outside_distance: 'Outside Radius',
      above_max_altitude: 'Above Ceiling',
      below_min_altitude: 'Low / Ground',
      on_ground: 'On Ground',
      non_commercial: 'Non-Commercial',
      no_altitude: 'No Altitude',
    };
    return `<span class="tag tag-other">${map[f.statusReason] || 'Nearby'}</span>`;
  }

  function renderFlightsList(st) {
    const container = $('flights-list');
    if (!st.configured) {
      container.innerHTML =
        '<div class="empty-state">Service is idle. Go to <strong>Setup &amp; Settings</strong> to set your street address and smart speaker.</div>';
      return;
    }
    const flights = st.flights || [];
    if (flights.length === 0) {
      container.innerHTML =
        '<div class="empty-state">No aircraft currently detected within radar range. Click <strong>Scan Sky (Silent)</strong> or wait for the next poll.</div>';
      return;
    }

    container.innerHTML = flights
      .map((f) => {
        const title = f.airlineName && f.flightNumber
          ? `${escapeHtml(f.airlineName)} ${escapeHtml(f.flightNumber)} (${escapeHtml(f.callsign)})`
          : escapeHtml(f.callsign || f.hex);
        const routeStr = f.route && (f.route.originCode || f.route.destinationCode)
          ? `${escapeHtml(f.route.originName || f.route.originCode)} &rarr; ${escapeHtml(f.route.destinationName || f.route.destinationCode)}`
          : '';
        const altStr = f.altitudeFeet !== null ? `${Number(f.altitudeFeet).toLocaleString()} ft` : '—';
        const spdStr = f.groundSpeedKnots !== null ? `${f.groundSpeedKnots} kt` : '—';
        return `
          <div class="flight-row ${f.audible ? 'is-audible' : ''}">
            <div class="flight-top">
              <div class="flight-title">${title}</div>
              ${formatReasonBadge(f)}
            </div>
            <div class="flight-meta">
              <span><strong>${f.distanceMiles.toFixed(2)} mi</strong> ${escapeHtml(f.compassShort)}</span>
              <span>Alt: <strong>${altStr}</strong></span>
              <span>Speed: ${spdStr}</span>
              ${f.aircraftModel ? `<span>${escapeHtml(f.aircraftModel)}</span>` : f.typeCode ? `<span>${escapeHtml(f.typeCode)}</span>` : ''}
              ${routeStr ? `<span>Route: ${routeStr}</span>` : ''}
            </div>
          </div>`;
      })
      .join('');
  }

  function renderHistoryList(st) {
    const container = $('history-list');
    const history = st.history || [];
    if (history.length === 0) {
      container.innerHTML = '<div class="empty-state">No overhead flight notifications have been announced yet.</div>';
      return;
    }
    container.innerHTML = history
      .map((h) => {
        const timeStr = new Date(h.timestamp).toLocaleString();
        const badge = h.ok
          ? `<span class="tag tag-audible">Spoken on ${escapeHtml(h.targetSpeakerName || h.targetSpeaker)}</span>`
          : `<span class="tag tag-error">Failed: ${escapeHtml(h.error || 'speaker error')}</span>`;
        return `
          <div class="history-row">
            <div class="history-top">
              <div class="flight-title">${escapeHtml(h.airlineName || h.callsign)} &middot; ${escapeHtml(h.callsign)}</div>
              ${badge}
            </div>
            <div class="flight-meta">
              <span>${escapeHtml(timeStr)}</span>
              <span>${Number(h.distanceMiles).toFixed(2)} mi ${escapeHtml(h.compassShort || '')}</span>
              <span>${h.altitudeFeet !== null ? `${Number(h.altitudeFeet).toLocaleString()} ft` : '—'}</span>
              ${h.aircraftModel ? `<span>${escapeHtml(h.aircraftModel)}</span>` : ''}
            </div>
            <div class="history-msg">&ldquo;${escapeHtml(h.message)}&rdquo;</div>
          </div>`;
      })
      .join('');
  }

  function drawRadar() {
    const canvas = $('radar-canvas');
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    const w = canvas.width;
    const h = canvas.height;
    const cx = w / 2;
    const cy = h / 2;
    const outerR = Math.min(cx, cy) - 22;

    ctx.clearRect(0, 0, w, h);

    const cfg = state.status?.config || {};
    const det = cfg.detection || {};
    const maxRadarMiles = Math.max(det.radarRadiusMiles || 15, det.maxDistanceMiles || 3);
    const audibleMiles = det.maxDistanceMiles || 3;
    const audibleR = Math.max(16, (audibleMiles / maxRadarMiles) * outerR);

    // Range rings
    ctx.strokeStyle = 'rgba(0, 188, 212, 0.16)';
    ctx.lineWidth = 1;
    for (const frac of [0.33, 0.66, 1.0]) {
      ctx.beginPath();
      ctx.arc(cx, cy, outerR * frac, 0, Math.PI * 2);
      ctx.stroke();
    }

    // Crosshairs
    ctx.beginPath();
    ctx.moveTo(cx - outerR, cy);
    ctx.lineTo(cx + outerR, cy);
    ctx.moveTo(cx, cy - outerR);
    ctx.lineTo(cx, cy + outerR);
    ctx.stroke();

    // Audible zone circle
    ctx.save();
    ctx.fillStyle = 'rgba(34, 197, 94, 0.08)';
    ctx.strokeStyle = 'rgba(34, 197, 94, 0.72)';
    ctx.setLineDash([6, 4]);
    ctx.lineWidth = 1.6;
    ctx.beginPath();
    ctx.arc(cx, cy, audibleR, 0, Math.PI * 2);
    ctx.fill();
    ctx.stroke();
    ctx.restore();

    // Compass labels
    ctx.fillStyle = '#8b949e';
    ctx.font = 'bold 12px sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText('N', cx, 11);
    ctx.fillText('S', cx, h - 11);
    ctx.fillText('E', w - 11, cy);
    ctx.fillText('W', 11, cy);

    // Home marker
    ctx.fillStyle = '#00bcd4';
    ctx.beginPath();
    ctx.arc(cx, cy, 4.5, 0, Math.PI * 2);
    ctx.fill();

    // Aircraft blips
    const flights = state.status?.flights || [];
    for (const f of flights) {
      const distFrac = Math.min(1, f.distanceMiles / maxRadarMiles);
      const rad = ((f.bearingDeg - 90) * Math.PI) / 180;
      const x = cx + Math.cos(rad) * (distFrac * outerR);
      const y = cy + Math.sin(rad) * (distFrac * outerR);

      const color = f.audible
        ? f.inCooldown
          ? '#eab308'
          : '#22c55e'
        : '#00bcd4';

      // Heading vector
      if (typeof f.trackDeg === 'number') {
        const trackRad = ((f.trackDeg - 90) * Math.PI) / 180;
        ctx.strokeStyle = color;
        ctx.lineWidth = 1.5;
        ctx.beginPath();
        ctx.moveTo(x, y);
        ctx.lineTo(x + Math.cos(trackRad) * 14, y + Math.sin(trackRad) * 14);
        ctx.stroke();
      }

      // Blip dot
      ctx.fillStyle = color;
      ctx.beginPath();
      ctx.arc(x, y, f.audible ? 5.5 : 4, 0, Math.PI * 2);
      ctx.fill();

      // Label
      ctx.fillStyle = '#e6edf3';
      ctx.font = '11px monospace';
      ctx.textAlign = 'left';
      ctx.fillText(f.callsign || f.hex, x + 7, y - 4);
    }
  }

  async function refreshStatus(forceHydrate = false) {
    const res = await window.robos.getStatus();
    state.status = res;
    if (res && Array.isArray(res.speakers)) {
      state.speakers = res.speakers;
    }
    if (res && res.config) {
      hydrateFormFromConfig(res.config, forceHydrate);
    }
    renderStatus();
  }

  async function handleGeocode() {
    const address = $('input-address').value.trim();
    if (!address) {
      showToast('Enter a street address first.');
      return;
    }
    const btn = $('btn-geocode');
    btn.disabled = true;
    btn.textContent = 'Finding...';
    try {
      const res = await window.robos.geocodeAddress(address);
      if (!res || !res.ok) {
        showToast(res?.error || 'Could not find address.');
        return;
      }
      $('input-lat').value = res.lat;
      $('input-lon').value = res.lon;
      state.resolvedDisplayName = res.displayName;
      state.resolvedProvider = res.provider || '';
      renderLocationPreview(res.displayName, res.lat, res.lon, res.provider);

      const candWrap = $('geocode-candidates');
      if (Array.isArray(res.candidates) && res.candidates.length > 1) {
        candWrap.innerHTML = '';
        res.candidates.forEach((c) => {
          const b = document.createElement('button');
          b.type = 'button';
          b.className = 'candidate-btn';
          b.textContent = `${c.displayName} (${c.lat.toFixed(5)}, ${c.lon.toFixed(5)})`;
          b.addEventListener('click', () => {
            $('input-lat').value = c.lat;
            $('input-lon').value = c.lon;
            state.resolvedDisplayName = c.displayName;
            state.resolvedProvider = c.provider || res.provider || '';
            renderLocationPreview(c.displayName, c.lat, c.lon, state.resolvedProvider);
            candWrap.classList.add('hidden');
          });
          candWrap.appendChild(b);
        });
        candWrap.classList.remove('hidden');
      } else {
        candWrap.classList.add('hidden');
      }
      showToast('Location resolved! Review and click Save & Activate Service.');
    } finally {
      btn.disabled = false;
      btn.textContent = 'Find Address';
    }
  }

  async function handleSaveConfig() {
    const address = $('input-address').value.trim();
    const speakerSelect = $('select-speaker');
    const target = speakerSelect.value.trim();
    const selectedOpt = speakerSelect.options[speakerSelect.selectedIndex];
    const targetName = selectedOpt ? (selectedOpt.dataset.name || selectedOpt.textContent) : target;

    if (!address) {
      showToast('Please enter your street address before saving.');
      return;
    }
    if (!target) {
      showToast('Please choose a Smart Speaker before saving.');
      return;
    }

    const latRaw = $('input-lat').value.trim();
    const lonRaw = $('input-lon').value.trim();
    const volRaw = $('input-volume').value.trim();
    const voiceVal = $('select-voice').value;
    const engineVal = voiceVal.startsWith('en_US-') ? 'piper' : 'kokoro';

    const payload = {
      configured: true,
      enabled: $('chk-enabled').checked,
      location: {
        streetAddress: address,
        displayName: state.resolvedDisplayName || address,
        lat: latRaw !== '' ? Number(latRaw) : null,
        lon: lonRaw !== '' ? Number(lonRaw) : null,
        geocodeProvider: state.resolvedProvider || null,
      },
      speaker: {
        target,
        targetName,
        voice: voiceVal,
        engine: engineVal,
        prependChime: $('chk-chime').checked,
        volume: volRaw !== '' ? Number(volRaw) : null,
      },
      detection: {
        maxDistanceMiles: Number($('input-max-dist').value) || 3.0,
        maxAltitudeFeet: Number($('input-max-alt').value) || 12000,
        minAltitudeFeet: Number($('input-min-alt').value) || 300,
        pollIntervalSeconds: Number($('input-poll-sec').value) || 30,
        cooldownMinutes: Number($('input-cooldown').value) || 15,
        radarRadiusMiles: Number($('input-radar-radius').value) || 15,
        apiProvider: $('select-provider').value || 'auto',
        commercialOnly: $('chk-commercial-only').checked,
        lookupRoutes: $('chk-lookup-routes').checked,
        announcementStyle: $('select-style').value || 'detailed',
      },
      quietHours: {
        enabled: $('chk-quiet-enabled').checked,
        start: $('input-quiet-start').value || '22:00',
        end: $('input-quiet-end').value || '07:00',
      },
    };

    const btn = $('btn-save-config');
    btn.disabled = true;
    btn.textContent = 'Saving...';
    try {
      const res = await window.robos.saveConfig(payload);
      if (!res || !res.ok) {
        showToast(res?.error || 'Failed to save configuration.');
        return;
      }
      if (res.status) {
        state.status = { ...state.status, ...res.status };
      }
      hydrateFormFromConfig(res.config, true);
      renderStatus();
      showToast('Configuration saved! Nearby Flight Service is now active.');
      switchTab('radar');
    } finally {
      btn.disabled = false;
      btn.textContent = 'Save & Activate Service';
    }
  }

  async function init() {
    const prefs = await window.robos.getClientPrefs();
    state.serviceUrl = prefs?.serviceUrl || state.serviceUrl;
    $('input-service-url').value = state.serviceUrl;

    document.querySelectorAll('.tab-btn').forEach((btn) => {
      btn.addEventListener('click', () => switchTab(btn.dataset.tab));
    });

    $('btn-connect').addEventListener('click', async () => {
      const url = $('input-service-url').value.trim();
      const res = await window.robos.setServiceUrl(url);
      state.serviceUrl = res?.prefs?.serviceUrl || url;
      $('input-service-url').value = state.serviceUrl;
      state.formHydrated = false;
      await refreshStatus(true);
      showToast(res?.ok ? `Connected to ${state.serviceUrl}` : (res?.health?.error || 'Server unreachable'));
    });

    $('btn-refresh').addEventListener('click', () => refreshStatus(false));

    $('btn-toggle-enable').addEventListener('click', async () => {
      if (!state.status?.configured) return;
      const nextEnabled = !state.status.enabled;
      const res = await window.robos.saveConfig({ enabled: nextEnabled, runImmediatePoll: nextEnabled });
      if (res?.ok) {
        await refreshStatus(true);
        showToast(nextEnabled ? 'Flight monitoring resumed.' : 'Flight monitoring paused.');
      }
    });

    $('btn-geocode').addEventListener('click', handleGeocode);
    $('input-address').addEventListener('keydown', (e) => {
      if (e.key === 'Enter') handleGeocode();
    });

    $('btn-scan-speakers').addEventListener('click', async () => {
      const btn = $('btn-scan-speakers');
      btn.disabled = true;
      btn.textContent = 'Scanning...';
      try {
        const res = await window.robos.scanSpeakers();
        if (res && Array.isArray(res.speakers)) {
          state.speakers = res.speakers;
          populateSpeakerSelect(state.speakers);
          showToast(`Found ${res.speakers.length} smart speaker(s).`);
        } else {
          showToast(res?.error || 'Speaker scan failed.');
        }
      } finally {
        btn.disabled = false;
        btn.textContent = 'Scan Speakers';
      }
    });

    $('btn-test-speaker').addEventListener('click', async () => {
      const target = $('select-speaker').value;
      if (!target) {
        showToast('Select a smart speaker first.');
        return;
      }
      const btn = $('btn-test-speaker');
      const statusEl = $('speaker-test-status');
      btn.disabled = true;
      statusEl.textContent = 'Sending test announcement...';
      try {
        const voiceVal = $('select-voice').value;
        const volRaw = $('input-volume').value.trim();
        const res = await window.robos.testSpeaker({
          target,
          voice: voiceVal,
          engine: voiceVal.startsWith('en_US-') ? 'piper' : 'kokoro',
          prependChime: $('chk-chime').checked,
          volume: volRaw !== '' ? Number(volRaw) : undefined,
        });
        statusEl.textContent = res?.ok ? 'Test announcement sent!' : `Error: ${res?.error || 'failed'}`;
      } finally {
        btn.disabled = false;
      }
    });

    $('btn-save-config').addEventListener('click', handleSaveConfig);

    $('btn-reset-config').addEventListener('click', async () => {
      const res = await window.robos.resetConfig();
      if (res?.ok) {
        state.formHydrated = false;
        await refreshStatus(true);
        showToast('Service reset to unconfigured state.');
      }
    });

    $('btn-poll-now').addEventListener('click', async () => {
      const btn = $('btn-poll-now');
      btn.disabled = true;
      btn.textContent = 'Checking...';
      try {
        const res = await window.robos.pollNow({ notify: true, force: true });
        if (res?.skipped && res?.reason === 'unconfigured') {
          showToast('Configure your address and smart speaker first.');
          switchTab('setup');
        } else if (res?.ok) {
          await refreshStatus(false);
          const n = (res.notified || []).length;
          showToast(
            n > 0
              ? `Detected ${res.audibleCount} audible flight(s) — announced ${n} on smart speaker!`
              : `Checked sky via ${res.provider}: ${res.audibleCount} audible, ${(res.flights || []).length} in radar.`
          );
        } else {
          showToast(res?.error || 'Flight check failed.');
        }
      } finally {
        btn.disabled = false;
        btn.textContent = 'Check & Announce';
      }
    });

    $('btn-scan-silent').addEventListener('click', async () => {
      const btn = $('btn-scan-silent');
      btn.disabled = true;
      btn.textContent = 'Scanning...';
      try {
        const res = await window.robos.pollNow({ notify: false, force: true });
        if (res?.skipped && res?.reason === 'unconfigured') {
          showToast('Configure your address and smart speaker first.');
          switchTab('setup');
        } else if (res?.ok) {
          await refreshStatus(false);
          showToast(`Silent scan complete: ${(res.flights || []).length} aircraft on radar, ${res.audibleCount} audible.`);
        } else {
          showToast(res?.error || 'Scan failed.');
        }
      } finally {
        btn.disabled = false;
        btn.textContent = 'Scan Sky (Silent)';
      }
    });

    $('btn-clear-history').addEventListener('click', async () => {
      await window.robos.clearHistory(false);
      await refreshStatus(false);
      showToast('Notification history cleared.');
    });

    $('btn-clear-cooldowns').addEventListener('click', async () => {
      await window.robos.clearHistory(true);
      await refreshStatus(false);
      showToast('History cleared and aircraft cooldowns reset.');
    });

    await refreshStatus(true);

    // Periodic live UI refresh every 15s
    state.autoRefreshTimer = setInterval(() => {
      refreshStatus(false).catch(() => {});
    }, 15000);
  }

  document.addEventListener('DOMContentLoaded', init);
})();
