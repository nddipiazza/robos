'use strict';

const EventEmitter = require('events');

const WAKE_PATTERNS = [
  /^(?:(?:and|um|uh|so|well|oh|yeah|yes)[,.\s]+)?(?:hello|hey|hi|ok|okay|yo|what'?s\s+up)[,\s.-]*commander\b/i,
  /^(?:(?:and|um|uh|so|well|oh|yeah|yes)[,.\s]+)?commander\b/i,
];

const INLINE_GREETING_WAKE = /\b(?:hello|hey|hi|ok|okay|yo|what'?s\s+up)[,\s.-]+commander\b/ig;

class WakeWordDetector extends EventEmitter {
  constructor(options = {}) {
    super();
    this.enabled = options.enabled !== false;
    this.wakePatterns = options.patterns || WAKE_PATTERNS;
    this.activeListening = false;
    this.listeningTimeout = null;
    this.cooldownMs = options.cooldownMs !== undefined ? options.cooldownMs : 0;
    this.lastTriggerTime = 0;
  }

  setEnabled(enabled) {
    this.enabled = Boolean(enabled);
  }

  isEnabled() {
    return this.enabled;
  }

  resetCooldown() {
    this.lastTriggerTime = 0;
  }

  /**
   * Process a text stream chunk
   * @param {string} text
   * @param {object} meta
   * @returns {{ matched: boolean, trigger: string|null, query: string|null }}
   */
  processText(text, meta = {}) {
    if (!this.enabled || !text) {
      return { matched: false, trigger: null, query: null };
    }

    const now = Date.now();
    if (now - this.lastTriggerTime < this.cooldownMs) {
      return { matched: false, trigger: null, query: null, inCooldown: true };
    }

    const trimmed = text.trim();
    const segments = trimmed.split(/[.!?]+\s+/).filter(Boolean).reverse();
    const candidates = segments.length > 1 ? [...segments, trimmed] : [trimmed];

    for (const seg of candidates) {
      for (const pattern of this.wakePatterns) {
        const match = seg.match(pattern);
        if (match) {
          this.lastTriggerTime = now;
          const trigger = match[0].trim().replace(/^[,.!?\s]+/, '').replace(/[,.!?\s]+$/, '');
          let query = seg.slice(match.index + match[0].length).trim().replace(/^[,.!?\s]+/, '');
          for (let i = 0; i < 2; i++) {
            const rep = this.wakePatterns.map((p) => query.match(p)).find(Boolean);
            if (!rep) break;
            const next = query.slice(rep.index + rep[0].length).trim().replace(/^[,.!?\s]+/, '');
            if (!next) break;
            query = next;
          }

          const eventData = {
            trigger,
            query,
            fullText: trimmed,
            timestamp: new Date().toISOString(),
            ...meta,
          };

          this.emit('wake-word', eventData);
          return { matched: true, trigger, query };
        }
      }
    }

    if (this.wakePatterns === WAKE_PATTERNS) {
      const all = [...trimmed.matchAll(INLINE_GREETING_WAKE)];
      if (all.length > 0) {
        const last = all[all.length - 1];
        this.lastTriggerTime = now;
        const trigger = last[0].trim().replace(/^[,.!?\s]+/, '').replace(/[,.!?\s]+$/, '');
        const query = trimmed.slice(last.index + last[0].length).trim().replace(/^[,.!?\s]+/, '');
        const eventData = {
          trigger,
          query,
          fullText: trimmed,
          timestamp: new Date().toISOString(),
          ...meta,
        };
        this.emit('wake-word', eventData);
        return { matched: true, trigger, query };
      }
    }

    return { matched: false, trigger: null, query: null };
  }
}

module.exports = {
  WakeWordDetector,
  WAKE_PATTERNS,
};
