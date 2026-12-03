'use strict';

function normalize(str) {
  return (str || '')
    .toLowerCase()
    .replace(/[^\w\s]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * Evaluates relationship between previous text and incoming speech text.
 * Prevents replaying overlapping streams of audio data and duplicate recall fragments.
 */
function mergeWithPrevious(prevText, newText) {
  const normPrev = normalize(prevText);
  const normNew = normalize(newText);
  if (!normNew) return { action: 'ignore' };
  if (!normPrev) return { action: 'append' };

  // 1. Exact match (ignore duplicate)
  if (normPrev === normNew) {
    return { action: 'ignore' };
  }

  // 2. Substring recall check: newText is already fully contained within prevText
  // (e.g. prev="the link data section is really stupid", new="really stupid")
  if (normPrev.includes(normNew)) {
    return { action: 'ignore' };
  }

  // 3. Extension check: newText starts with and extends prevText
  // (e.g. prev="The", new="The Json LD link data")
  // (e.g. prev="It is me", new="It is me, Nick")
  if (normNew.startsWith(normPrev)) {
    return { action: 'replace', text: newText };
  }

  // 4. Word-level suffix-prefix overlap check (Whisper sliding window overlap)
  // (e.g. prev="The Json LD link data", new="link data section is really stupid")
  const wordsPrev = prevText.trim().split(/\s+/);
  const wordsNew = newText.trim().split(/\s+/);
  const normWordsPrev = wordsPrev.map(w => normalize(w));
  const normWordsNew = wordsNew.map(w => normalize(w));

  const maxCheck = Math.min(normWordsPrev.length, normWordsNew.length, 12);
  for (let k = maxCheck; k >= 2; k--) {
    const prevSuffix = normWordsPrev.slice(-k).join(' ');
    const newPrefix = normWordsNew.slice(0, k).join(' ');
    if (prevSuffix === newPrefix) {
      const remainingNewWords = wordsNew.slice(k);
      if (remainingNewWords.length === 0) {
        return { action: 'ignore' };
      }
      const stitched = wordsPrev.join(' ') + ' ' + remainingNewWords.join(' ');
      return { action: 'replace', text: stitched };
    }
  }

  // Check with 1-2 words offset in newText (e.g. "the link data" where "the" was added)
  for (let start = 1; start < Math.min(3, normWordsNew.length); start++) {
    for (let k = Math.min(normWordsPrev.length, normWordsNew.length - start, 8); k >= 2; k--) {
      const prevSuffix = normWordsPrev.slice(-k).join(' ');
      const newPart = normWordsNew.slice(start, start + k).join(' ');
      if (prevSuffix === newPart) {
        const remainingNewWords = wordsNew.slice(start + k);
        if (remainingNewWords.length === 0) {
          return { action: 'ignore' };
        }
        const stitched = wordsPrev.join(' ') + ' ' + remainingNewWords.join(' ');
        return { action: 'replace', text: stitched };
      }
    }
  }

  return { action: 'append' };
}

function formatSpeakerAttribution(meta) {
  if (!meta || !meta.speakerName) return { label: '', tooltip: '' };
  const name = String(meta.speakerName).trim();
  if (!name) return { label: '', tooltip: '' };
  const pct = Math.round(Number(meta.speakerConfidencePct) || 0);
  return {
    label: name,
    tooltip: pct > 0 ? `Voice match: ${pct}%` : name,
  };
}

if (typeof document !== 'undefined') {
  document.addEventListener('DOMContentLoaded', async () => {
  const chatFeed = document.getElementById('chat-feed');
  const chatWelcome = document.getElementById('chat-welcome');
  const btnToggleRecord = document.getElementById('btn-toggle-record');
  const recordBtnLabel = document.getElementById('record-btn-label');
  const recordStatusHint = document.getElementById('record-status-hint');
  const btnCopyAll = document.getElementById('btn-copy-all');
  const copyAllLabel = document.getElementById('copy-all-label');
  const btnClearChat = document.getElementById('btn-clear-chat');
  const btnPosCycle = document.getElementById('btn-pos-cycle');
  const posLabel = document.getElementById('pos-label');
  const btnCloseHud = document.getElementById('btn-close-hud');
  const btnVoiceCommands = document.getElementById('btn-voice-commands');
  const btnModeJournal = document.getElementById('btn-mode-journal');
  const btnModeAssistant = document.getElementById('btn-mode-assistant');
  const btnSpeakerLock = document.getElementById('btn-speaker-lock');
  const speakerLockIcon = document.getElementById('speaker-lock-icon');
  const speakerLockLabel = document.getElementById('speaker-lock-label');
  const btnAuthGate = document.getElementById('btn-auth-gate');
  const authGateIcon = document.getElementById('auth-gate-icon');
  const authGateLabel = document.getElementById('auth-gate-label');
  const ignoredVoicesPill = document.getElementById('ignored-voices-pill');
  const liveSpeakerBanner = document.getElementById('live-speaker-banner');
  const liveSpeakerCaption = document.getElementById('live-speaker-caption');
  const liveSpeakerName = document.getElementById('live-speaker-name');
  const liveSpeakerMeterFill = document.getElementById('live-speaker-meter-fill');
  const welcomeHeading = document.getElementById('welcome-heading');
  const welcomeDesc = document.getElementById('welcome-desc');
  const assistantAskForm = document.getElementById('assistant-ask-form');
  const assistantAskInput = document.getElementById('assistant-ask-input');
  const btnAssistantAsk = document.getElementById('btn-assistant-ask');


  const positions = ['bottom-right', 'bottom-left', 'top-left', 'top-right'];
  const posShort = {
    'bottom-right': 'BR',
    'bottom-left': 'BL',
    'top-left': 'TL',
    'top-right': 'TR',
  };

  let currentPos = 'bottom-right';
  let isRecording = false;
  let currentInterimBubble = null;
  let silenceTimer = null;
  const finalizedMessages = [];

  // Load position from saved preferences
  if (window.robosVoiceHud && typeof window.robosVoiceHud.getPrefs === 'function') {
    try {
      const prefs = await window.robosVoiceHud.getPrefs();
      if (prefs && prefs.hudPosition) {
        currentPos = prefs.hudPosition;
        if (posLabel) posLabel.textContent = posShort[currentPos] || 'BR';
      }
    } catch {}
  }

  // Check initial recording status
  if (window.robosVoiceHud && typeof window.robosVoiceHud.getStatus === 'function') {
    try {
      const status = await window.robosVoiceHud.getStatus();
      updateRecordingUI(Boolean(status && status.active));
    } catch {}
  }

  let voiceMode = 'journal';
  let isolationEnabled = true;
  let requireAuthorizedSpeaker = true;
  let ignoredHintTimer = null;

  function renderSpeakerIsolationUI(payload) {
    const iso = payload?.isolation || payload || {};
    if (payload?.voiceMode) voiceMode = payload.voiceMode === 'assistant' ? 'assistant' : 'journal';
    if (payload?.onlyRecordMe !== undefined) isolationEnabled = Boolean(payload.onlyRecordMe);
    else if (iso.enabled !== undefined) isolationEnabled = Boolean(iso.enabled);
    if (payload?.requireAuthorizedSpeaker !== undefined) {
      requireAuthorizedSpeaker = Boolean(payload.requireAuthorizedSpeaker);
    }

    const isAssistant = voiceMode === 'assistant';
    if (btnModeJournal) {
      btnModeJournal.classList.toggle('active', !isAssistant);
      btnModeJournal.setAttribute('aria-pressed', String(!isAssistant));
    }
    if (btnModeAssistant) {
      btnModeAssistant.classList.toggle('active', isAssistant);
      btnModeAssistant.setAttribute('aria-pressed', String(isAssistant));
    }
    if (assistantAskForm) {
      assistantAskForm.classList.toggle('hidden', !isAssistant);
    }
    if (welcomeHeading && welcomeDesc) {
      if (isAssistant) {
        welcomeHeading.textContent = 'Voice Assistant';
        welcomeDesc.innerHTML = 'Say <strong>&ldquo;Commander, &lt;command&gt;&rdquo;</strong> aloud or ask below. Only authorized users can run commands by default.';
      } else {
        welcomeHeading.textContent = 'Voice Journal';
        welcomeDesc.innerHTML = 'Click <strong>Start Recording</strong> above and speak. Only your voice is recorded by default, with zero unintended command triggers.';
      }
    }
    if (!isRecording && recordStatusHint) {
      recordStatusHint.textContent = isAssistant
        ? 'Assistant Mode — say "Commander, <command>" or ask below'
        : 'Journal Mode — click Start Recording or press Super+V';
    }

    if (btnSpeakerLock) {
      btnSpeakerLock.classList.toggle('active', isolationEnabled);
      btnSpeakerLock.setAttribute('aria-pressed', String(isolationEnabled));
    }
    if (speakerLockIcon) {
      speakerLockIcon.textContent = isolationEnabled ? '🎯' : '👥';
    }
    if (speakerLockLabel) {
      if (!isolationEnabled) {
        speakerLockLabel.textContent = isAssistant ? 'All Voices' : 'Record Everyone';
      } else if (iso.enrolled && iso.resolvedTargetName) {
        speakerLockLabel.textContent = `Only Record Me (${iso.resolvedTargetName})`;
      } else {
        speakerLockLabel.textContent = 'Only Record Me';
      }
    }

    if (btnAuthGate) {
      btnAuthGate.classList.toggle('active', requireAuthorizedSpeaker);
      btnAuthGate.classList.toggle('overridden', !requireAuthorizedSpeaker);
      btnAuthGate.setAttribute('aria-pressed', String(requireAuthorizedSpeaker));
    }
    if (authGateIcon) {
      authGateIcon.textContent = requireAuthorizedSpeaker ? '🔒' : '🔓';
    }
    if (authGateLabel) {
      authGateLabel.textContent = requireAuthorizedSpeaker ? 'Auth Only' : 'Override: Anyone';
    }

    const ignoredCount = Number(iso.stats?.ignoredUtterances || 0);
    if (ignoredVoicesPill) {
      if (ignoredCount > 0) {
        ignoredVoicesPill.textContent = `${ignoredCount} ignored`;
        ignoredVoicesPill.classList.remove('hidden');
      } else {
        ignoredVoicesPill.classList.add('hidden');
      }
    }
  }

  if (window.robosVoiceHud && typeof window.robosVoiceHud.getSpeakerIsolation === 'function') {
    try {
      const isoPayload = await window.robosVoiceHud.getSpeakerIsolation();
      renderSpeakerIsolationUI(isoPayload);
    } catch {}
  }

  async function switchVoiceMode(nextMode) {
    if (!window.robosVoiceHud?.saveSpeakerIsolation) return;
    try {
      const updated = await window.robosVoiceHud.saveSpeakerIsolation({ voiceMode: nextMode });
      renderSpeakerIsolationUI(updated);
    } catch {}
  }

  btnModeJournal?.addEventListener('click', () => switchVoiceMode('journal'));
  btnModeAssistant?.addEventListener('click', () => switchVoiceMode('assistant'));

  btnSpeakerLock?.addEventListener('click', async () => {
    if (!window.robosVoiceHud || typeof window.robosVoiceHud.saveSpeakerIsolation !== 'function') return;
    try {
      const next = !isolationEnabled;
      const updated = await window.robosVoiceHud.saveSpeakerIsolation({
        onlyRecordMe: next,
        isolateMainSpeaker: next,
      });
      renderSpeakerIsolationUI(updated);
    } catch {}
  });

  btnAuthGate?.addEventListener('click', async () => {
    if (!window.robosVoiceHud || typeof window.robosVoiceHud.saveSpeakerIsolation !== 'function') return;
    try {
      const next = !requireAuthorizedSpeaker;
      const updated = await window.robosVoiceHud.saveSpeakerIsolation({
        requireAuthorizedSpeaker: next,
      });
      renderSpeakerIsolationUI(updated);
    } catch {}
  });

  function formatTime(isoOrDate = new Date()) {
    const d = typeof isoOrDate === 'string' ? new Date(isoOrDate) : (isoOrDate || new Date());
    return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
  }

  function escapeHtml(str) {
    if (!str) return '';
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#039;');
  }

  function hideWelcome() {
    if (chatWelcome) {
      chatWelcome.style.display = 'none';
      chatWelcome.classList.add('hidden');
    }
  }

  function showWelcomeIfEmpty() {
    if (!chatFeed) return;
    const bubbles = chatFeed.querySelectorAll('.dictation-bubble:not(.interim)');
    if (bubbles.length === 0 && chatWelcome) {
      chatWelcome.style.display = 'flex';
      chatWelcome.classList.remove('hidden');
    }
  }

  function scrollToBottom() {
    if (chatFeed) {
      chatFeed.scrollTop = chatFeed.scrollHeight;
    }
  }

  function updateRecordingUI(active) {
    isRecording = Boolean(active);
    if (!btnToggleRecord) return;

    if (isRecording) {
      btnToggleRecord.classList.add('recording');
      btnToggleRecord.title = 'Stop Recording (Super+V)';
      if (recordBtnLabel) recordBtnLabel.textContent = 'Stop Recording';
      if (recordStatusHint) recordStatusHint.textContent = 'Recording live... Dictate naturally';
    } else {
      btnToggleRecord.classList.remove('recording');
      btnToggleRecord.title = 'Start Recording (Super+V)';
      if (recordBtnLabel) recordBtnLabel.textContent = 'Start Recording';
      if (recordStatusHint) recordStatusHint.textContent = 'Click to record or press Super+V';
      if (liveSpeakerBanner) liveSpeakerBanner.classList.add('hidden');
    }
  }

  function updateLiveSpeakerBanner(meta = {}, speakingNow = false) {
    if (!liveSpeakerBanner) return;
    const { label, tooltip } = formatSpeakerAttribution(meta);
    if (!label) return;
    const pct = Math.max(0, Math.min(100, Math.round(Number(meta.speakerConfidencePct) || 0)));
    const isUnknown = /^unknown/i.test(label);
    liveSpeakerBanner.classList.remove('hidden');
    liveSpeakerBanner.classList.toggle('speaking', Boolean(speakingNow && !isUnknown));
    liveSpeakerBanner.classList.toggle('unknown', isUnknown);
    liveSpeakerBanner.title = tooltip;
    if (liveSpeakerCaption) {
      liveSpeakerCaption.textContent = speakingNow ? 'Listening to:' : 'Last speaker:';
    }
    if (liveSpeakerName) {
      liveSpeakerName.textContent = label;
      liveSpeakerName.title = tooltip;
    }
    if (liveSpeakerMeterFill) {
      liveSpeakerMeterFill.style.width = `${pct}%`;
    }
  }

  function applySpeakerMetaToBubble(bubbleEl, meta) {
    if (!bubbleEl || !meta || !meta.speakerName) return;
    const prevPct = Number(bubbleEl._speakerMeta?.speakerConfidencePct) || 0;
    const nextPct = Number(meta.speakerConfidencePct) || 0;
    if (bubbleEl._speakerMeta?.speakerName && nextPct < prevPct && meta.speakerName === bubbleEl._speakerMeta.speakerName) {
      return;
    }
    bubbleEl._speakerMeta = {
      speakerId: meta.speakerId || bubbleEl._speakerMeta?.speakerId || '',
      speakerName: meta.speakerName,
      speakerConfidencePct: nextPct || prevPct,
    };
    const { label, tooltip } = formatSpeakerAttribution(bubbleEl._speakerMeta);
    if (!label) return;

    let lineEl = bubbleEl.querySelector('.bubble-line');
    const textEl = bubbleEl.querySelector('.bubble-text');
    if (!lineEl && textEl) {
      lineEl = document.createElement('div');
      lineEl.className = 'bubble-line';
      textEl.parentNode.insertBefore(lineEl, textEl);
      lineEl.appendChild(textEl);
    }
    if (lineEl) {
      let prefixEl = lineEl.querySelector('.bubble-speaker-prefix');
      if (!prefixEl) {
        prefixEl = document.createElement('strong');
        prefixEl.className = 'bubble-speaker-prefix';
        lineEl.insertBefore(prefixEl, lineEl.firstChild);
        lineEl.insertBefore(document.createTextNode(' '), prefixEl.nextSibling);
      }
      prefixEl.textContent = `${label}:`;
      prefixEl.title = tooltip;
    }

    const metaLeft = bubbleEl.querySelector('.bubble-meta-left');
    if (metaLeft) {
      let tagEl = metaLeft.querySelector('.bubble-speaker-tag');
      if (!tagEl) {
        tagEl = document.createElement('span');
        tagEl.className = 'bubble-speaker-tag';
        metaLeft.appendChild(tagEl);
      }
      tagEl.textContent = `🗣️ ${label}`;
      tagEl.title = tooltip;
    }

    const liveLabelEl = bubbleEl.querySelector('.bubble-live-badge .live-speaker-inline');
    if (liveLabelEl) {
      liveLabelEl.textContent = `Listening · ${label}`;
      liveLabelEl.title = tooltip;
    }
  }

  async function copyTextToClipboard(text) {
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        await navigator.clipboard.writeText(text);
        return true;
      }
    } catch {}
    // Fallback using temporary textarea
    try {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.focus();
      ta.select();
      document.execCommand('copy');
      ta.remove();
      return true;
    } catch {}
    return false;
  }


  function syncHudBubblesToMain(cleared = false) {
    if (!window.robosVoiceHud || typeof window.robosVoiceHud.syncBubbles !== 'function') return;
    try {
      let interimObj = null;
      if (currentInterimBubble) {
        const iText = currentInterimBubble.querySelector('.bubble-text')?.textContent?.trim() || '';
        const iTime = currentInterimBubble.querySelector('.bubble-time')?.textContent?.trim() || formatTime();
        const sMeta = currentInterimBubble._speakerMeta || {};
        if (iText) {
          interimObj = {
            id: 'interim-live',
            text: iText,
            msg: iText,
            time: iTime,
            isFinal: false,
            speakerId: sMeta.speakerId || '',
            speakerName: sMeta.speakerName || '',
            speakerConfidencePct: sMeta.speakerConfidencePct || 0,
            likelySkills: currentInterimBubble._analysis?.likelySkills || [],
            isAmbient: Boolean(currentInterimBubble._analysis?.isAmbient),
            ambientReason: currentInterimBubble._analysis?.ambientReason || null,
          };
        }
      }
      const bubblesList = finalizedMessages.slice(-20).map((m) => {
        const bEl = chatFeed?.querySelector(`[data-id="${m.id}"]`);
        const analysis = (bEl && bEl._analysis) || m.analysis || {};
        const cmdCard = (bEl && bEl._commandCard) || m.commandCard || null;
        const sMeta = (bEl && bEl._speakerMeta) || m.speakerMeta || {};
        return {
          id: m.id,
          text: m.text,
          msg: m.text,
          time: m.time,
          ts: m.ts,
          isFinal: true,
          speakerId: sMeta.speakerId || '',
          speakerName: sMeta.speakerName || '',
          speakerConfidencePct: sMeta.speakerConfidencePct || 0,
          likelySkills: analysis.likelySkills || [],
          isAmbient: Boolean(analysis.isAmbient),
          ambientReason: analysis.ambientReason || null,
          commandCard: cmdCard,
        };
      });
      window.robosVoiceHud.syncBubbles({
        active: isRecording,
        interimBubble: interimObj,
        bubbles: bubblesList,
        cleared: Boolean(cleared && bubblesList.length === 0 && !interimObj),
      });
    } catch {}
  }

  // AI Stream Likely Skills & Ambient Badge Renderer
  function renderBubbleSkills(bubbleEl, analysis) {
    if (!bubbleEl || !analysis) return;
    bubbleEl._analysis = analysis;
    let container = bubbleEl.querySelector('.ai-skills-stream');
    if (!container) {
      container = document.createElement('div');
      container.className = 'ai-skills-stream';
      bubbleEl.appendChild(container);
    }
    container.innerHTML = '';

    if (analysis.isAmbient) {
      bubbleEl.classList.add('ambient-bubble');
      const badge = document.createElement('div');
      badge.className = 'ai-ambient-badge';
      badge.innerHTML = `
        <span class="ai-ambient-icon">🍃</span>
        <span class="ai-ambient-label">Ambient audio: ${escapeHtml(analysis.ambientReason || 'Background sound')}</span>
      `;
      container.appendChild(badge);
      return;
    }

    bubbleEl.classList.remove('ambient-bubble');

    const likely = analysis.likelySkills || [];
    if (likely.length > 0) {
      for (const skill of likely) {
        const badge = document.createElement('div');
        badge.className = 'ai-skill-badge';
        const confPct = skill.confidence ? `${Math.round(skill.confidence * 100)}% match` : '';
        badge.innerHTML = `
          <span class="ai-skill-sparkle">⚡</span>
          <span class="ai-skill-category">${escapeHtml(skill.category || 'Skill')}</span>
          <span class="ai-skill-title">${escapeHtml(skill.title || skill.name)}</span>
          ${confPct ? `<span class="ai-skill-confidence">${confPct}</span>` : ''}
        `;
        container.appendChild(badge);
      }
    }
  }

  async function resolveAndRenderBubbleSkills(bubbleEl, text) {
    if (!bubbleEl || !text || !text.trim()) return;
    if (window.robosVoiceHud && typeof window.robosVoiceHud.resolveBubbleSkills === 'function') {
      try {
        const analysis = await window.robosVoiceHud.resolveBubbleSkills(text);
        if (analysis) {
          renderBubbleSkills(bubbleEl, analysis);
        }
      } catch {}
    }
  }

  // Update or create live interim text bubble
  function updateInterimBubble(text, bubbleMeta = null) {
    const cleanText = (text || '').trim();
    if (!cleanText || !chatFeed) return;

    if (bubbleMeta && bubbleMeta.speakerName) {
      updateLiveSpeakerBanner(bubbleMeta, true);
    }

    // Check against the last finalized message if it was finalized within the last 6 seconds
    const lastFinal = finalizedMessages[finalizedMessages.length - 1];
    const now = Date.now();
    if (lastFinal && (now - (lastFinal.ts || 0) < 6000)) {
      const merge = mergeWithPrevious(lastFinal.text, cleanText);
      if (merge.action === 'ignore') {
        const lastBubble = chatFeed.querySelector(`[data-id="${lastFinal.id}"]`);
        if (lastBubble && bubbleMeta?.speakerName) {
          applySpeakerMetaToBubble(lastBubble, bubbleMeta);
          lastFinal.speakerMeta = lastBubble._speakerMeta;
        }
        if (currentInterimBubble) {
          currentInterimBubble.remove();
          currentInterimBubble = null;
        }
        return;
      }
      if (merge.action === 'replace') {
        lastFinal.text = merge.text;
        lastFinal.ts = now;
        const lastBubble = chatFeed.querySelector(`[data-id="${lastFinal.id}"]`);
        const lastEl = lastBubble?.querySelector('.bubble-text');
        if (lastEl) lastEl.textContent = merge.text;
        if (lastBubble && bubbleMeta?.speakerName) {
          applySpeakerMetaToBubble(lastBubble, bubbleMeta);
          lastFinal.speakerMeta = lastBubble._speakerMeta;
        }
        if (currentInterimBubble) {
          currentInterimBubble.remove();
          currentInterimBubble = null;
        }
        return;
      }
    }

    hideWelcome();

    const { label: speakerLabel, tooltip: speakerTooltip } = formatSpeakerAttribution(bubbleMeta);
    if (!currentInterimBubble) {
      currentInterimBubble = document.createElement('div');
      currentInterimBubble.className = 'dictation-bubble interim';
      currentInterimBubble.innerHTML = `
        <div class="bubble-header">
          <span class="bubble-time">${formatTime()}</span>
          <span class="bubble-live-badge">
            <span class="live-dot"></span>
            <span class="live-speaker-inline" ${speakerTooltip ? `title="${escapeHtml(speakerTooltip)}"` : ''}>${speakerLabel ? `Listening · ${escapeHtml(speakerLabel)}` : 'Listening'}</span>
          </span>
        </div>
        <div class="bubble-line">${speakerLabel ? `<strong class="bubble-speaker-prefix" title="${escapeHtml(speakerTooltip)}">${escapeHtml(speakerLabel)}:</strong> ` : ''}<span class="bubble-text">${escapeHtml(cleanText)}</span></div>`;
      if (bubbleMeta?.speakerName) {
        currentInterimBubble._speakerMeta = {
          speakerId: bubbleMeta.speakerId || '',
          speakerName: bubbleMeta.speakerName,
          speakerConfidencePct: Math.round(Number(bubbleMeta.speakerConfidencePct) || 0),
        };
      }
      chatFeed.appendChild(currentInterimBubble);
    } else {
      const textEl = currentInterimBubble.querySelector('.bubble-text');
      if (textEl) textEl.textContent = cleanText;
      if (bubbleMeta?.speakerName) {
        applySpeakerMetaToBubble(currentInterimBubble, bubbleMeta);
      }
    }

    if (bubbleMeta && (bubbleMeta.likelySkills !== undefined || bubbleMeta.isAmbient !== undefined)) {
      renderBubbleSkills(currentInterimBubble, bubbleMeta);
      syncHudBubblesToMain();
    } else {
      resolveAndRenderBubbleSkills(currentInterimBubble, cleanText).then(() => syncHudBubblesToMain());
      syncHudBubblesToMain();
    }

    scrollToBottom();
  }

  function scheduleBubbleSettle(bubbleEl, text) {
    if (!bubbleEl) return;
    if (bubbleEl._settleTimer) {
      clearTimeout(bubbleEl._settleTimer);
    }
    bubbleEl._settleTimer = setTimeout(() => {
      bubbleEl._settleTimer = null;
      checkAndExecuteVoiceCommand(bubbleEl, text);
    }, 650);
  }

  async function checkAndExecuteVoiceCommand(bubbleEl, text) {
    if (!bubbleEl || bubbleEl._commandMatched) return;
    if (!window.robosVoiceHud || typeof window.robosVoiceHud.matchVoiceCommand !== 'function') return;

    const currentText = bubbleEl.querySelector('.bubble-text')?.textContent || text || '';
    if (!currentText.trim()) return;

    try {
      const match = await window.robosVoiceHud.matchVoiceCommand(currentText);
      if (!match || !match.matched || !match.command) {
        return;
      }

      bubbleEl._commandMatched = true;
      const cmd = match.command;

      // 1. Play bounce effect
      bubbleEl.classList.remove('command-matched-bounce');
      void bubbleEl.offsetWidth; // Force reflow to replay bounce animation
      bubbleEl.classList.add('command-matched-bounce');

      // 2. Format dialog bubble showing what command ran
      const typeLabel = cmd.targetType === 'app' ? 'App' : 'Skill';
      const typeClass = cmd.targetType === 'app' ? 'app' : 'skill';
      const cardEl = document.createElement('div');
      cardEl.className = 'bubble-command-card';
      cardEl.innerHTML = `
        <div class="command-card-header">
          <div class="command-card-title-group">
            <span class="command-card-icon">⚡</span>
            <span class="command-type-badge ${typeClass}">${typeLabel}</span>
            <span class="command-card-title" title="${escapeHtml(cmd.title)}">${escapeHtml(cmd.title)}</span>
          </div>
          <span class="command-status-badge running">
            <span class="live-dot"></span>
            <span>Executing</span>
          </span>
        </div>
        <div class="command-card-result">Executing <strong>${escapeHtml(cmd.title)}</strong>...</div>
      `;
      bubbleEl.appendChild(cardEl);
      bubbleEl._commandCard = {
        typeLabel,
        typeClass,
        title: cmd.title,
        status: 'running',
        statusLabel: 'Executing',
        resultText: `Executing ${cmd.title}...`,
      };
      syncHudBubblesToMain();
      scrollToBottom();

      // 3. Execute the command
      if (typeof window.robosVoiceHud.executeVoiceCommand === 'function') {
        const result = await window.robosVoiceHud.executeVoiceCommand(cmd.id, match.args, currentText);
        const statusBadge = cardEl.querySelector('.command-status-badge');
        const resultText = cardEl.querySelector('.command-card-result');

        if (result && result.ok) {
          if (statusBadge) {
            statusBadge.className = 'command-status-badge done';
            statusBadge.textContent = '✓ Done';
          }
          const doneMsg = result.actionDone || result.response || `Successfully executed ${cmd.title}`;
          if (resultText) {
            resultText.innerHTML = escapeHtml(doneMsg);
          }
          bubbleEl._commandCard = {
            typeLabel,
            typeClass,
            title: cmd.title,
            status: 'done',
            statusLabel: '✓ Done',
            resultText: doneMsg,
          };
        } else {
          if (statusBadge) {
            statusBadge.className = 'command-status-badge failed';
            statusBadge.textContent = '✕ Error';
          }
          const errMsg = (result && result.error) || 'Command failed or encountered an error';
          if (resultText) {
            resultText.textContent = errMsg;
          }
          bubbleEl._commandCard = {
            typeLabel,
            typeClass,
            title: cmd.title,
            status: 'failed',
            statusLabel: '✕ Error',
            resultText: errMsg,
          };
        }
        syncHudBubblesToMain();
        scrollToBottom();
      }
    } catch (err) {
      console.warn('Error checking voice command:', err);
    }
  }

  // Finalize an interim bubble into a permanent bubble with timestamp & copy button
  function finalizeBubble(text, time = new Date(), bubbleMeta = null, options = {}) {
    const cleanText = (text || '').trim();
    if (!cleanText) {
      if (currentInterimBubble) {
        currentInterimBubble.remove();
        currentInterimBubble = null;
      }
      return;
    }

    const now = Date.now();
    const lastFinal = finalizedMessages[finalizedMessages.length - 1];
    const resolvedMeta = (bubbleMeta && bubbleMeta.speakerName)
      ? bubbleMeta
      : (currentInterimBubble && currentInterimBubble._speakerMeta)
        ? { ...(bubbleMeta || {}), ...currentInterimBubble._speakerMeta }
        : bubbleMeta;

    if (resolvedMeta && resolvedMeta.speakerName) {
      updateLiveSpeakerBanner(resolvedMeta, false);
    }

    if (lastFinal) {
      const merge = mergeWithPrevious(lastFinal.text, cleanText);
      if (merge.action === 'ignore') {
        const lastBubble = chatFeed.querySelector(`[data-id="${lastFinal.id}"]`);
        if (lastBubble && resolvedMeta?.speakerName) {
          applySpeakerMetaToBubble(lastBubble, resolvedMeta);
          lastFinal.speakerMeta = lastBubble._speakerMeta;
          syncHudBubblesToMain();
        }
        if (currentInterimBubble) {
          currentInterimBubble.remove();
          currentInterimBubble = null;
        }
        return;
      }
      if (merge.action === 'replace') {
        lastFinal.text = merge.text;
        lastFinal.ts = now;
        const lastEl = chatFeed.querySelector(`[data-id="${lastFinal.id}"] .bubble-text`);
        if (lastEl) lastEl.textContent = merge.text;
        const lastBubble = chatFeed.querySelector(`[data-id="${lastFinal.id}"]`);
        if (lastBubble) {
          if (resolvedMeta?.speakerName) {
            applySpeakerMetaToBubble(lastBubble, resolvedMeta);
            lastFinal.speakerMeta = lastBubble._speakerMeta;
          }
          scheduleBubbleSettle(lastBubble, merge.text);
          if (resolvedMeta && (resolvedMeta.likelySkills !== undefined || resolvedMeta.isAmbient !== undefined)) {
            renderBubbleSkills(lastBubble, resolvedMeta);
          } else {
            resolveAndRenderBubbleSkills(lastBubble, merge.text);
          }
        }
        if (currentInterimBubble) {
          currentInterimBubble.remove();
          currentInterimBubble = null;
        }
        syncHudBubblesToMain();
        return;
      }
    }

    hideWelcome();

    const formattedTime = formatTime(time);
    const msgId = (resolvedMeta && resolvedMeta.bubbleId) || `msg-${now}-${Math.random().toString(36).slice(2, 6)}`;
    const speakerMeta = resolvedMeta && resolvedMeta.speakerName ? {
      speakerId: resolvedMeta.speakerId || '',
      speakerName: resolvedMeta.speakerName,
      speakerConfidencePct: Math.round(Number(resolvedMeta.speakerConfidencePct) || 0),
    } : null;
    finalizedMessages.push({ id: msgId, text: cleanText, time: formattedTime, ts: now, speakerMeta });

    let bubbleEl = currentInterimBubble;
    if (bubbleEl) {
      bubbleEl.className = 'dictation-bubble';
      bubbleEl.setAttribute('data-id', msgId);
      currentInterimBubble = null;
    } else {
      bubbleEl = document.createElement('div');
      bubbleEl.className = 'dictation-bubble';
      bubbleEl.setAttribute('data-id', msgId);
      chatFeed.appendChild(bubbleEl);
    }

    const { label: speakerLabel, tooltip: speakerTooltip } = formatSpeakerAttribution(speakerMeta);
    const speakerBadgeHtml = speakerLabel
      ? `<span class="bubble-speaker-tag" title="${escapeHtml(speakerTooltip)}">🗣️ ${escapeHtml(speakerLabel)}</span>`
      : '';
    if (speakerMeta) {
      bubbleEl._speakerMeta = speakerMeta;
    }

    bubbleEl.innerHTML = `
      <div class="bubble-header">
        <div class="bubble-meta-left">
          <span class="bubble-time">${formattedTime}</span>
          ${speakerBadgeHtml}
        </div>
        <button type="button" class="btn-copy-msg" title="Copy this message">
          <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
            <rect x="9" y="9" width="13" height="13" rx="2" ry="2"/>
            <path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>
          </svg>
          <span class="copy-label">Copy</span>
        </button>
      </div>
      <div class="bubble-line">${speakerLabel ? `<strong class="bubble-speaker-prefix" title="${escapeHtml(speakerTooltip)}">${escapeHtml(speakerLabel)}:</strong> ` : ''}<span class="bubble-text">${escapeHtml(cleanText)}</span></div>`;

    const copyBtn = bubbleEl.querySelector('.btn-copy-msg');
    const copyLabel = bubbleEl.querySelector('.copy-label');
    copyBtn?.addEventListener('click', async () => {
      const textToCopy = bubbleEl.querySelector('.bubble-text')?.textContent || cleanText;
      const ok = await copyTextToClipboard(textToCopy);
      if (ok && copyLabel) {
        copyLabel.textContent = 'Copied!';
        copyBtn.classList.add('copied');
        setTimeout(() => {
          copyLabel.textContent = 'Copy';
          copyBtn.classList.remove('copied');
        }, 1500);
      }
    });

    if (voiceMode === 'assistant') {
      if (bubbleMeta && (bubbleMeta.likelySkills !== undefined || bubbleMeta.isAmbient !== undefined)) {
        renderBubbleSkills(bubbleEl, bubbleMeta);
      } else {
        resolveAndRenderBubbleSkills(bubbleEl, cleanText).then(() => syncHudBubblesToMain());
      }
    }
    syncHudBubblesToMain();

    if (options.forceExecuteCommand) {
      scheduleBubbleSettle(bubbleEl, cleanText);
    }
    scrollToBottom();
    return bubbleEl;
  }

  function findBubbleForTurn(bubbleId) {
    if (!chatFeed) return null;
    if (bubbleId) {
      const exact = chatFeed.querySelector(`[data-id="${bubbleId}"]`);
      if (exact) return exact;
    }
    const all = chatFeed.querySelectorAll('.dictation-bubble:not(.interim)');
    return all.length ? all[all.length - 1] : null;
  }

  function attachAssistantResultCard(bubbleEl, evt = {}) {
    if (!bubbleEl) return;
    bubbleEl.querySelector('.bubble-command-card')?.remove();
    const ok = evt.ok !== false;
    const reply = evt.response || evt.actionDone || evt.error || 'Done.';
    const cardEl = document.createElement('div');
    cardEl.className = 'bubble-command-card';
    cardEl.innerHTML = `
      <div class="command-card-header">
        <div class="command-card-title-group">
          <span class="command-card-icon">🤖</span>
          <span class="command-type-badge skill">Commander</span>
          ${evt.overridden ? '<span class="command-override-pill">Override</span>' : ''}
        </div>
        <span class="command-status-badge ${ok ? 'done' : 'failed'}">${ok ? '✓ Done' : '✕ Unmatched'}</span>
      </div>
      <div class="command-card-result">${escapeHtml(reply)}</div>
    `;
    bubbleEl.appendChild(cardEl);
    bubbleEl._commandCard = {
      typeLabel: 'Commander',
      typeClass: 'skill',
      title: evt.skill || 'Assistant',
      status: ok ? 'done' : 'failed',
      statusLabel: ok ? '✓ Done' : '✕ Unmatched',
      resultText: reply,
    };
    syncHudBubblesToMain();
    scrollToBottom();
  }

  function attachBlockedCommandCard(bubbleEl, evt = {}) {
    if (!bubbleEl) return;
    bubbleEl.querySelector('.bubble-command-card')?.remove();
    const msg = evt.message || 'Command blocked — unauthorized voice.';
    const cardEl = document.createElement('div');
    cardEl.className = 'bubble-command-card blocked-card';
    cardEl.innerHTML = `
      <div class="command-card-header">
        <div class="command-card-title-group">
          <span class="command-card-icon">🔒</span>
          <span class="command-type-badge blocked">Blocked</span>
          <span class="command-card-title">${escapeHtml(evt.speakerName ? `Speaker: ${evt.speakerName}` : 'Unauthorized Voice')}</span>
        </div>
        <button type="button" class="btn-override-once">Run Anyway</button>
      </div>
      <div class="command-card-result">${escapeHtml(msg)}</div>
    `;
    const btnOverrideOnce = cardEl.querySelector('.btn-override-once');
    btnOverrideOnce?.addEventListener('click', async () => {
      if (!window.robosVoiceHud?.overrideExecuteOnce || !evt.query) return;
      btnOverrideOnce.disabled = true;
      btnOverrideOnce.textContent = 'Running…';
      try {
        const res = await window.robosVoiceHud.overrideExecuteOnce(evt.query);
        attachAssistantResultCard(bubbleEl, { ...res, overridden: true });
      } catch (err) {
        btnOverrideOnce.disabled = false;
        btnOverrideOnce.textContent = 'Run Anyway';
      }
    });
    bubbleEl.appendChild(cardEl);
    syncHudBubblesToMain();
    scrollToBottom();
  }

  assistantAskForm?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const q = (assistantAskInput?.value || '').trim();
    if (!q || !window.robosVoiceHud?.askAssistantTyped) return;
    assistantAskInput.value = '';
    if (btnAssistantAsk) btnAssistantAsk.disabled = true;
    const bubbleEl = finalizeBubble(`Commander, ${q.replace(/^(?:commander[,\s:]*)/i, '')}`);
    try {
      const res = await window.robosVoiceHud.askAssistantTyped(q);
      attachAssistantResultCard(bubbleEl, res);
    } catch (err) {
      attachAssistantResultCard(bubbleEl, { ok: false, error: err.message });
    } finally {
      if (btnAssistantAsk) btnAssistantAsk.disabled = false;
    }
  });

  // Toggle Record Button Click
  btnToggleRecord?.addEventListener('click', async () => {
    const nextState = !isRecording;
    updateRecordingUI(nextState);

    if (window.robosVoiceHud && typeof window.robosVoiceHud.toggleMic === 'function') {
      try {
        const res = await window.robosVoiceHud.toggleMic(nextState);
        if (res && res.active !== undefined) {
          updateRecordingUI(Boolean(res.active));
        }
      } catch (err) {
        console.warn('Failed to toggle mic:', err);
      }
    }
  });

  const saveAsButton = document.getElementById('btn-save-as');
  saveAsButton?.addEventListener('click', async () => {
    const status = document.getElementById('export-status');
    const messages = [...(chatFeed?.querySelectorAll('.dictation-bubble') || [])].map(bubble => {
      const text = bubble.querySelector('.bubble-text')?.textContent?.trim();
      if (!text) return '';
      const prefix = bubble.querySelector('.bubble-speaker-prefix')?.textContent?.trim();
      const time = bubble.querySelector('.bubble-time')?.textContent || 'In progress';
      const result = bubble.querySelector('.command-card-result')?.textContent?.trim();
      return `[${time}] ${prefix ? `${prefix} ` : ''}${text}${result ? '\nRobOS: ' + result : ''}`;
    }).filter(Boolean);
    if (!messages.length) { status.textContent = 'There are no messages to save.'; return; }
    saveAsButton.disabled = true;
    status.textContent = '';
    try {
      const result = await window.robosVoiceHud.saveChatAs(`RobOS Voice chat history\n\n${messages.join('\n\n')}\n`);
      status.textContent = result.error || (result.ok ? `Saved to ${result.filePath}` : 'Save canceled.');
    } catch (error) {
      status.textContent = `Could not save chat history: ${error.message}`;
    } finally {
      saveAsButton.disabled = false;
    }
  });

  // Copy All Button Click
  btnCopyAll?.addEventListener('click', async () => {
    const bubbles = chatFeed?.querySelectorAll('.dictation-bubble:not(.interim)');
    if (!bubbles || bubbles.length === 0) {
      if (copyAllLabel) {
        copyAllLabel.textContent = 'Nothing to copy';
        setTimeout(() => { copyAllLabel.textContent = 'Copy All'; }, 1200);
      }
      return;
    }

    const lines = [];
    bubbles.forEach(b => {
      const time = b.querySelector('.bubble-time')?.textContent || '';
      const prefix = b.querySelector('.bubble-speaker-prefix')?.textContent?.trim() || '';
      const text = b.querySelector('.bubble-text')?.textContent || '';
      if (text.trim()) {
        lines.push(`[${time}] ${prefix ? `${prefix} ` : ''}${text.trim()}`);
      }
    });

    const fullContent = lines.join('\n');
    const ok = await copyTextToClipboard(fullContent);
    if (ok && copyAllLabel) {
      copyAllLabel.textContent = 'Copied All!';
      btnCopyAll.classList.add('copied');
      setTimeout(() => {
        copyAllLabel.textContent = 'Copy All';
        btnCopyAll.classList.remove('copied');
      }, 1500);
    }
  });

  // Clear Chat Feed
  btnClearChat?.addEventListener('click', () => {
    if (currentInterimBubble) {
      currentInterimBubble.remove();
      currentInterimBubble = null;
    }
    finalizedMessages.length = 0;
    if (chatFeed) {
      chatFeed.querySelectorAll('.dictation-bubble').forEach(b => b.remove());
      showWelcomeIfEmpty();
    }
    syncHudBubblesToMain(true);
  });

  // Position Cycle Button
  btnPosCycle?.addEventListener('click', async () => {
    const nextIndex = (positions.indexOf(currentPos) + 1) % positions.length;
    currentPos = positions[nextIndex];
    if (posLabel) posLabel.textContent = posShort[currentPos] || 'BR';
    if (window.robosVoiceHud && typeof window.robosVoiceHud.setHudPosition === 'function') {
      await window.robosVoiceHud.setHudPosition(currentPos);
    }
  });

  // Close Button
  btnCloseHud?.addEventListener('click', async () => {
    if (window.robosVoiceHud && typeof window.robosVoiceHud.hideHud === 'function') {
      await window.robosVoiceHud.hideHud();
    }
  });

  // ── Voice Activated Commands Dialog Window ───────────────────────────────────
  btnVoiceCommands?.addEventListener('click', async () => {
    if (window.robosVoiceHud && typeof window.robosVoiceHud.toggleVoiceCommandsWindow === 'function') {
      try {
        const res = await window.robosVoiceHud.toggleVoiceCommandsWindow();
        if (res && res.open) {
          btnVoiceCommands.classList.add('active');
        } else {
          btnVoiceCommands.classList.remove('active');
        }
      } catch (err) {
        console.warn('Failed to toggle voice commands window:', err);
      }
    }
  });

  // IPC Event Listeners from Main Process
  if (window.robosVoiceHud) {
    // Listen for voice commands window close to toggle button state off
    if (typeof window.robosVoiceHud.onVoiceCommandsWindowClosed === 'function') {
      window.robosVoiceHud.onVoiceCommandsWindowClosed(() => {
        btnVoiceCommands?.classList.remove('active');
      });
    }

    // Listen for test phrase from voice commands window
    if (typeof window.robosVoiceHud.onTestPhrase === 'function') {
      window.robosVoiceHud.onTestPhrase((phrase) => {
        finalizeBubble(phrase, new Date(), null, { forceExecuteCommand: true });
      });
    }

    // 1. Live interim speech stream (words being spoken in real-time)
    window.robosVoiceHud.onInterimText((evt = {}) => {
      const text = (evt.text || '').trim();
      if (!text) return;
      const meta = evt.bubble || evt;
      updateInterimBubble(text, meta);

      if (silenceTimer) clearTimeout(silenceTimer);
      silenceTimer = setTimeout(() => {
        if (currentInterimBubble) {
          const interimText = currentInterimBubble.querySelector('.bubble-text')?.textContent || '';
          if (interimText.trim()) finalizeBubble(interimText, new Date(), currentInterimBubble._speakerMeta || null);
        }
      }, 12000);
    });

    // 2. Finalized speech stream
    window.robosVoiceHud.onStreamText((evt = {}) => {
      const text = (evt.text || '').trim();
      if (!text) return;
      const meta = evt.bubble || evt;

      if (evt.isFinal) {
        if (silenceTimer) clearTimeout(silenceTimer);
        finalizeBubble(text, evt.timestamp || new Date(), meta);
      } else {
        updateInterimBubble(text, meta);
      }
    });

    // 2.5 Structured AI Bubble Stream (tracking bubble timestamp, msg, and likely skills)
    if (typeof window.robosVoiceHud.onBubble === 'function') {
      window.robosVoiceHud.onBubble((bubble = {}) => {
        const msg = (bubble.msg || bubble.text || '').trim();
        if (!msg) return;

        if (bubble.isFinal) {
          if (silenceTimer) clearTimeout(silenceTimer);
          finalizeBubble(msg, bubble.isoTime || new Date(), bubble);
        } else {
          updateInterimBubble(msg, bubble);
        }
      });
    }

    // 3. Recording state changes (e.g. from hotkey Super+V)
    if (typeof window.robosVoiceHud.onRecordingState === 'function') {
      window.robosVoiceHud.onRecordingState((evt = {}) => {
        updateRecordingUI(Boolean(evt && evt.active));
      });
    }

    // 4. Crowded-room speaker isolation events
    if (typeof window.robosVoiceHud.onInterimCleared === 'function') {
      window.robosVoiceHud.onInterimCleared(() => {
        if (currentInterimBubble) {
          currentInterimBubble.remove();
          currentInterimBubble = null;
          syncHudBubblesToMain();
        }
      });
    }

    if (typeof window.robosVoiceHud.onVoiceIgnored === 'function') {
      window.robosVoiceHud.onVoiceIgnored((evt = {}) => {
        if (evt.status) {
          renderSpeakerIsolationUI({ isolation: evt.status });
        }
        if (recordStatusHint && isRecording) {
          const who = evt.closestOtherSpeaker ? ` (${evt.closestOtherSpeaker})` : '';
          recordStatusHint.title = evt.confidencePct ? `Voice match: ${Math.round(evt.confidencePct)}%` : '';
          recordStatusHint.textContent = evt.reason === 'distant-background-voice'
            ? 'Filtered distant background chatter — listening for you'
            : `Ignored non-target voice${who} — listening for you`;
          if (ignoredHintTimer) clearTimeout(ignoredHintTimer);
          ignoredHintTimer = setTimeout(() => {
            if (isRecording && recordStatusHint) {
              recordStatusHint.textContent = 'Listening... speak naturally';
            }
          }, 3500);
        }
      });
    }

    if (typeof window.robosVoiceHud.onSpeakerDetected === 'function') {
      window.robosVoiceHud.onSpeakerDetected((evt = {}) => {
        if (evt.speakerName) {
          updateLiveSpeakerBanner(evt, Boolean(evt.active));
          if (evt.active && currentInterimBubble) {
            applySpeakerMetaToBubble(currentInterimBubble, evt);
          }
        }
      });
    }

    if (typeof window.robosVoiceHud.onSpeakerIsolation === 'function') {
      window.robosVoiceHud.onSpeakerIsolation((payload = {}) => {
        renderSpeakerIsolationUI(payload);
      });
    }

    if (typeof window.robosVoiceHud.onAssistantResult === 'function') {
      window.robosVoiceHud.onAssistantResult((evt = {}) => {
        const bubbleEl = findBubbleForTurn(evt.bubbleId);
        if (bubbleEl) attachAssistantResultCard(bubbleEl, evt);
      });
    }

    if (typeof window.robosVoiceHud.onCommandBlocked === 'function') {
      window.robosVoiceHud.onCommandBlocked((evt = {}) => {
        const bubbleEl = findBubbleForTurn(evt.bubbleId);
        if (bubbleEl) attachBlockedCommandCard(bubbleEl, evt);
      });
    }
  }
});
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = {
    normalize,
    mergeWithPrevious,
    formatSpeakerAttribution,
  };
}
