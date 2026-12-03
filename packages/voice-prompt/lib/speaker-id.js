'use strict';

/**
 * RobOS Voice Prompt Speaker Identification Bridge
 * ------------------------------------------------
 * Delegates to the shared `robos-lib/voice-profile` library so RobOS User
 * `voiceProfile` objects (`~/.config/robos/people/<uid>.json`), neural 512-dim
 * WeSpeaker CAM++ speaker embeddings, and `TargetSpeakerIsolator` are shared
 * uniformly across RobOS Voice and all other RobOS apps.
 */

const path = require('node:path');

let sharedVoiceProfile = null;
const candidatePaths = [
  process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'voice-profile'),
  path.resolve(__dirname, '..', '..', 'robos-lib', 'voice-profile'),
  '/usr/local/share/robos/robos-lib/voice-profile',
].filter(Boolean);

for (const candidate of candidatePaths) {
  try {
    sharedVoiceProfile = require(candidate);
    break;
  } catch {}
}

if (!sharedVoiceProfile) {
  throw new Error('Could not resolve robos-lib/voice-profile from voice-prompt/lib/speaker-id.js');
}

module.exports = {
  ...sharedVoiceProfile,
};
