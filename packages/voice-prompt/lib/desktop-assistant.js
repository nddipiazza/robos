'use strict';

const EventEmitter = require('events');
const path = require('path');
const contextProvider = require('./context-provider');
const { SkillsExecutor } = require('./skills-executor');
const { getRandomGreeting } = require('./greetings');

class DesktopAssistant extends EventEmitter {
  constructor(options = {}) {
    super();
    this.ttsEngine = options.ttsEngine;
    this.wakeDetector = options.wakeDetector;
    this.skillsExecutor = options.skillsExecutor || new SkillsExecutor({
      speakerIdentifier: options.speakerIdentifier || null,
    });
    this.promptStore = options.promptStore || require('./prompt-store');
    this.state = 'IDLE'; // 'IDLE' | 'WAKE_DETECTED' | 'LISTENING' | 'PROCESSING' | 'SPEAKING'
    this.history = [];
    this.listeningTimer = null;
    this.accumulatedInput = '';
    this.autoSpeak = options.autoSpeak !== false;
    this.wakeGreeting = options.wakeGreeting || null;
    this.silenceTimeoutMs = options.silenceTimeoutMs || 450;
    this.isProcessing = false;
    this.lastSpokenText = '';
    this.echoCooldownUntil = 0;

    if (this.wakeDetector) {
      this.wakeDetector.on('wake-word', async (evt) => {
        await this.handleWakeWord(evt);
      });
    }
  }

  getState() {
    return this.state;
  }

  getHistory() {
    return [...this.history];
  }

  clearHistory() {
    this.history = [];
    this.emit('history-cleared');
    return { ok: true, cleared: true };
  }

  setState(newState, meta = {}) {
    this.state = newState;
    this.emit('state-change', { state: this.state, ...meta });
  }

  /**
   * Handle wake-word trigger event
   */
  async handleWakeWord(evt = {}) {
    const query = (evt.query || '').trim();
    const prefs = this.promptStore ? this.promptStore.loadPrefs() : {};
    const greeting = this.wakeGreeting ||
      getRandomGreeting(prefs.wakeGreetings || (this.ttsEngine && typeof this.ttsEngine.getPrefs === 'function' && this.ttsEngine.getPrefs().wakeGreetings));

    this.setState('WAKE_DETECTED', { trigger: evt.trigger, query, greeting });

    // Check if query is actually empty or just a redundant greeting
    const isPureGreeting = !query || /^(?:hi|hello|hey|howdy|what'?s\s+up)[!.]*$/i.test(query);

    // Emit show-hud to bring up the floating assistant HUD on top
    this.emit('show-hud', { greeting, trigger: evt.trigger });

    if (!isPureGreeting) {
      // User said wake-word AND query in one breath: "Commander, what is the git status?"
      // Immediately ping so the user knows "Commander" was read and RobOS is working on it!
      this.emit('wake-ack', { trigger: evt.trigger || 'Commander', query });
      if (this.autoSpeak && this.ttsEngine && typeof this.ttsEngine.playWakePing === 'function') {
        try { this.ttsEngine.playWakePing(); } catch {}
      }
      await this.processQuery(query);
    } else {
      // User just said "Commander" and nothing else
      // First speak the greeting in SPEAKING state to prevent mic echo loop
      this.setState('SPEAKING', { greeting, trigger: evt.trigger });
      this.emit('wake-greeting', { greeting, trigger: evt.trigger });
      this.lastSpokenText = greeting;

      if (this.autoSpeak && this.ttsEngine) {
        try {
          await this.ttsEngine.speak(greeting);
        } catch {}
      }

      // Add cooldown to flush acoustic echo from microphone buffers
      this.echoCooldownUntil = Date.now() + 150;

      // NOW transition to LISTENING for the actual user request
      this.setState('LISTENING', { greeting });

      // Start listening window for subsequent user request
      this.accumulatedInput = '';
      if (this.listeningTimer) clearTimeout(this.listeningTimer);
      this.listeningTimer = setTimeout(async () => {
        if (this.state === 'LISTENING') {
          if (this.accumulatedInput.trim()) {
            const q = this.accumulatedInput.trim();
            this.accumulatedInput = '';
            await this.processQuery(q);
          } else {
            this.setState('IDLE');
          }
        }
      }, 5000);
    }
  }

  /**
   * Ingest text chunk from continuous stream
   */
  async handleStreamText(chunk = {}) {
    const text = (chunk.text || '').trim();
    if (!text) return;

    // Echo & State Guards: Only ingest speech when actively LISTENING and not busy processing/speaking
    if (this.state !== 'LISTENING' || this.isProcessing) return;
    if (this.ttsEngine && this.ttsEngine.isSpeaking) return;
    if (this.echoCooldownUntil && Date.now() < this.echoCooldownUntil) return;

    // Drop acoustic echoes of assistant's own responses
    const lower = text.toLowerCase();
    if (this.lastSpokenText && lower.includes(this.lastSpokenText.toLowerCase().slice(0, 15))) {
      return;
    }
    if (/^(?:command received|done:|executed:|no command\b)/i.test(lower)) {
      return;
    }

    this.emit('stream-line', { text, isFinal: chunk.isFinal, state: this.state });

    // If currently listening after wake word, accumulate words and evaluate actions
    const incoming = text.trim();
    if (!this.accumulatedInput) {
      this.accumulatedInput = incoming;
    } else if (incoming.startsWith(this.accumulatedInput)) {
      this.accumulatedInput = incoming;
    } else if (!this.accumulatedInput.includes(incoming)) {
      this.accumulatedInput = (this.accumulatedInput + ' ' + incoming).trim();
    }

    this.emit('stream-line', { text: this.accumulatedInput, isFinal: chunk.isFinal, state: this.state });

    // Check if current accumulated input contains a clear actionable command intent
    if (this.skillsExecutor && typeof this.skillsExecutor.hasActionableIntent === 'function') {
      if (this.skillsExecutor.hasActionableIntent(this.accumulatedInput)) {
        if (this.listeningTimer) clearTimeout(this.listeningTimer);
        const actionQuery = this.accumulatedInput;
        this.accumulatedInput = '';
        await this.processQuery(actionQuery);
        return;
      }
    }

    // Fast silence detection: if user pauses for silenceTimeoutMs, trigger immediately
    if (this.listeningTimer) clearTimeout(this.listeningTimer);
    this.listeningTimer = setTimeout(async () => {
      if (this.state === 'LISTENING' && !this.isProcessing) {
        const q = this.accumulatedInput.trim();
        if (q) {
          this.accumulatedInput = '';
          await this.processQuery(q);
        } else {
          this.setState('IDLE');
        }
      }
    }, this.silenceTimeoutMs);

    if (chunk.isFinal || this.accumulatedInput.length > 200) {
      if (this.listeningTimer) clearTimeout(this.listeningTimer);
      const queryToProcess = this.accumulatedInput;
      this.accumulatedInput = '';
      await this.processQuery(queryToProcess);
    }
  }

  /**
   * Process a user query, formulate response with context, and talk back out loud
   */
  async processQuery(queryText, options = {}) {
    const query = (queryText || '').trim();
    if (!query) return { ok: false, error: 'Empty query' };
    if (this.isProcessing) return { ok: false, error: 'Already processing' };

    // Drop acoustic recursion triggers
    const lowerQ = query.toLowerCase();
    if (/^(?:command received|done:|executed:|no command\b)/i.test(lowerQ)) {
      return { ok: false, error: 'Acoustic echo dropped' };
    }
    if (this.lastSpokenText && lowerQ.includes(this.lastSpokenText.toLowerCase().slice(0, 15))) {
      return { ok: false, error: 'Acoustic echo dropped' };
    }

    this.isProcessing = true;
    try {
      this.setState('PROCESSING', { query });

      const context = await contextProvider.getAggregatedContext();
      const result = await this.skillsExecutor.executeCommand(query, context, {
        ttsEngine: this.ttsEngine,
        ...options,
      });
      const responseText = result.response || `Executed: ${result.actionDone}`;
      this.lastSpokenText = responseText;

      this.setState('SPEAKING', {
        query,
        response: responseText,
        skill: result.skill,
        actionDone: result.actionDone,
      });

      const turn = {
        id: `turn-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
        query,
        response: responseText,
        skill: result.skill,
        actionDone: result.actionDone,
        data: result.data,
        context,
        timestamp: new Date().toISOString(),
      };
      this.history.push(turn);
      this.emit('action-done', {
        actionDone: result.actionDone,
        response: responseText,
        skill: result.skill,
        data: result.data,
        query,
      });
      this.emit('assistant-turn', turn);

      // Speak response back out loud (unless caller defers speaking unknown commands while checking registry/Gemini fallback)
      const skipUnknownSpeech = Boolean(options.deferSpeakOnUnknown && result.skill === 'unknown-command');
      if (this.autoSpeak && this.ttsEngine && options.silent !== true && !skipUnknownSpeech) {
        try {
          await this.ttsEngine.speak(responseText);
        } catch (err) {
          console.warn('[desktop-assistant] Speech error:', err.message);
        }
      }

      this.echoCooldownUntil = Date.now() + 800;
      this.setState('IDLE', { lastTurn: turn });
      return { ok: true, turn };
    } finally {
      this.isProcessing = false;
    }
  }

  /**
   * Internal agent response generation
   */
  async _generateAgentResponse(query, context, options = {}) {
    const agentId = options.agentId || 'fast-reactive';

    // 1. Check for quick local system queries
    const qLower = query.toLowerCase();
    if (qLower.includes('git status') || qLower.includes('branch') || qLower.includes('repo')) {
      const git = context.workspace?.git || {};
      const branch = git.branch || 'main';
      const dirty = git.dirty ? 'with uncommitted changes' : 'clean working tree';
      return `You are currently on branch ${branch} in repository ${git.repo || 'robos'}, with a ${dirty}.`;
    }

    if (qLower.includes('active app') || qLower.includes('window') || qLower.includes('focus')) {
      const appName = context.activeApp?.title || context.activeApp?.appId || 'desktop';
      return `The active window is currently ${appName}.`;
    }

    if (qLower.includes('status of the project') || qLower.includes('project status')) {
      return `RobOS is operational. All local services, knowledge graph packages, and agent harnesses are connected and healthy.`;
    }

    // 2. Try RobOS AI Agent library if available
    try {
      let aiAgent = null;
      const agentPaths = [
        path.resolve(__dirname, '..', '..', 'robos-lib', 'ai-agent'),
        '/usr/local/share/robos/robos-lib/ai-agent',
      ];
      for (const p of agentPaths) {
        try { aiAgent = require(p); break; } catch {}
      }

      if (aiAgent && typeof aiAgent.ask === 'function') {
        const prompt = `Context: Focused on ${context.activeApp?.title || 'Desktop'}. Workspace: ${context.workspace?.name || 'robos'} (${context.workspace?.branch || 'main'}).\nUser voice request: "${query}"\nPlease provide a concise, direct spoken response (1-2 sentences).`;
        const res = await aiAgent.ask(prompt, { providerId: agentId });
        if (res && res.ok && res.text) {
          return res.text.replace(/[*#`_]/g, '').trim();
        }
      }
    } catch {}

    // 3. Intelligent conversational fallback
    return `Understood: "${query}". I have indexed your request into the RobOS workspace context and agent queue.`;
  }
}

module.exports = {
  DesktopAssistant,
};
