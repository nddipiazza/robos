'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const robosLib = require('./index');
const {
  VoiceProfileManager,
  TargetSpeakerIsolator,
  encodeMonoWavBuffer,
  decodeWavToMonoFloat32,
  peopleStore,
  usersGroups,
  voice,
} = robosLib;

/**
 * Synthesize a realistic harmonic human-like voiced waveform with distinct F0, formants, and amplitude
 * so both the deterministic spectral engine and acoustic direct-line stats behave realistically.
 */
function synthSpeakerAudio({
  f0 = 120,
  formants = [450, 1450, 2650],
  durationSec = 1.2,
  sampleRate = 16000,
  amplitude = 0.14,
  muffled = false,
} = {}) {
  const len = Math.floor(durationSec * sampleRate);
  const out = new Float32Array(len);
  for (let i = 0; i < len; i++) {
    const t = i / sampleRate;
    // Slight natural vibrato + glottal harmonics
    const phase = 2 * Math.PI * f0 * t + 0.08 * Math.sin(2 * Math.PI * 5.2 * t);
    let sig = 0.55 * Math.sin(phase) + 0.28 * Math.sin(2 * phase) + 0.14 * Math.sin(3 * phase);
    // Add vocal-tract formant resonances (attenuate upper formants if muffled/off-axis)
    const f1Gain = 0.30;
    const f2Gain = muffled ? 0.05 : 0.24;
    const f3Gain = muffled ? 0.01 : 0.18;
    sig += f1Gain * Math.sin(2 * Math.PI * formants[0] * t);
    sig += f2Gain * Math.sin(2 * Math.PI * formants[1] * t);
    sig += f3Gain * Math.sin(2 * Math.PI * formants[2] * t);
    // Syllable amplitude modulation so activeRms & crestFactor look like real speech
    const env = 0.65 + 0.35 * Math.sin(2 * Math.PI * 3.5 * t);
    out[i] = Math.max(-0.98, Math.min(0.98, sig * 0.6 * amplitude * env));
  }
  return out;
}

function makeTempConfigDir() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-vp-test-'));
  peopleStore.ensureDefaultProfiles({ configDir: dir });
  return dir;
}

test('RobOS User voiceProfile persistence, KGraph export, and non-destructive savePerson', () => {
  const prevTest = process.env.ROBOS_TEST;
  process.env.ROBOS_TEST = '1';
  const configDir = makeTempConfigDir();
  try {
    const mgr = new VoiceProfileManager({ configDir, hydrateLegacySamples: false });

    // Initially Nick has no enrolled voiceProfile
    const before = mgr.getUserVoiceProfile('nicholas-dipiazza');
    assert.equal(before.enrolled, false);
    assert.equal(before.user.voiceProfile.enrolled, false);

    // Enroll 2 voice samples for Nick (baritone, 115 Hz)
    const nickClip1 = encodeMonoWavBuffer(synthSpeakerAudio({ f0: 115, formants: [420, 1380, 2550], amplitude: 0.15 }));
    const nickClip2 = encodeMonoWavBuffer(synthSpeakerAudio({ f0: 118, formants: [430, 1400, 2580], amplitude: 0.14 }));
    const e1 = mgr.enrollUserVoice('Nick', nickClip1);
    assert.equal(e1.ok, true);
    assert.equal(e1.robosUserUid, 'nicholas-dipiazza');
    assert.equal(e1.sampleCount, 1);

    const e2 = mgr.enrollUserVoice('nicholas-dipiazza', nickClip2);
    assert.equal(e2.ok, true);
    assert.equal(e2.sampleCount, 2);

    // Verify voiceProfile is written directly onto ~/.config/robos/people/nicholas-dipiazza.json!
    const rawUserJson = JSON.parse(fs.readFileSync(path.join(configDir, 'people', 'nicholas-dipiazza.json'), 'utf8'));
    assert.equal(rawUserJson.voiceProfile.enrolled, true);
    assert.equal(rawUserJson.voiceProfile.sampleCount, 2);
    assert.equal(rawUserJson.voiceProfile.embeddings.length, 2);
    assert.ok(rawUserJson.voiceProfile.centroid.length > 0);
    assert.ok(rawUserJson.voiceProfile.acousticStats.meanPitchHz > 0);

    // Verify saving unrelated user fields via peopleStore.savePerson preserves voiceProfile!
    peopleStore.savePerson({
      uid: 'nicholas-dipiazza',
      displayName: 'Nicholas DiPiazza',
      firstName: 'Nicholas',
      lastName: 'DiPiazza',
      nickname: 'Nick',
      title: 'Principal Architect',
    }, { configDir });

    const afterSave = peopleStore.getPerson('nicholas-dipiazza', { configDir, includePhotoDataUrl: false });
    assert.equal(afterSave.title, 'Principal Architect');
    assert.equal(afterSave.voiceProfile.enrolled, true);
    assert.equal(afterSave.voiceProfile.sampleCount, 2);

    // Verify KGraph export includes robos:hasVoiceProfile metadata on robos:User nodes
    const kg = usersGroups.buildUsersGroupsKGraph({ configDir });
    const nickNode = kg['@graph'].find((n) => n['@id'] === 'urn:robos:person:nicholas-dipiazza');
    assert.ok(nickNode);
    assert.equal(nickNode['robos:hasVoiceProfile'], true);
    assert.equal(nickNode['robos:voiceProfileSamples'], 2);

    // Verify clearing removes voiceProfile from both User JSON and speaker store
    const cleared = mgr.clearUserVoiceProfile('Nick');
    assert.equal(cleared.ok, true);
    const afterClear = peopleStore.getPerson('nicholas-dipiazza', { configDir, includePhotoDataUrl: false });
    assert.equal(afterClear.voiceProfile.enrolled, false);
  } finally {
    if (prevTest === undefined) delete process.env.ROBOS_TEST;
    else process.env.ROBOS_TEST = prevTest;
    fs.rmSync(configDir, { recursive: true, force: true });
  }
});

test('Legacy voice-samples WAV auto-hydration onto RobOS User objects & multi-sampleRate WAV decoding', () => {
  const prevTest = process.env.ROBOS_TEST;
  process.env.ROBOS_TEST = '1';
  const configDir = makeTempConfigDir();
  try {
    // Write a 24kHz WAV into voice-samples/ndipiazza/sample1.wav
    const samplesDir = path.join(configDir, 'voice-samples', 'ndipiazza');
    fs.mkdirSync(samplesDir, { recursive: true });
    const wav24k = encodeMonoWavBuffer(
      synthSpeakerAudio({ f0: 120, sampleRate: 24000, durationSec: 1.1 }),
      24000
    );
    const decoded = decodeWavToMonoFloat32(wav24k);
    assert.equal(decoded.sampleRate, 24000);

    fs.writeFileSync(path.join(samplesDir, 'real-sample-1.wav'), wav24k);

    const mgr = new VoiceProfileManager({ configDir, hydrateLegacySamples: false });
    const hydrated = mgr.hydrateLegacyVoiceSamples({ force: true, samplesDir: path.join(configDir, 'voice-samples') });
    assert.equal(hydrated.hydrated, 1);
    assert.deepEqual(hydrated.users, ['nicholas-dipiazza']);

    const nickVp = mgr.getUserVoiceProfile('nicholas-dipiazza');
    assert.equal(nickVp.enrolled, true);
    assert.equal(nickVp.voiceProfile.sampleCount, 1);
  } finally {
    if (prevTest === undefined) delete process.env.ROBOS_TEST;
    else process.env.ROBOS_TEST = prevTest;
    fs.rmSync(configDir, { recursive: true, force: true });
  }
});

test('TargetSpeakerIsolator isolates direct-mic main speaker and ignores crowded-room voices & mixed buffers', () => {
  const prevTest = process.env.ROBOS_TEST;
  process.env.ROBOS_TEST = '1';
  const configDir = makeTempConfigDir();
  try {
    const mgr = new VoiceProfileManager({ configDir, hydrateLegacySamples: false });

    // Enroll Nick (115 Hz baritone, direct-mic amplitude ~0.15) and Diana (225 Hz alto)
    const nickTrain = synthSpeakerAudio({ f0: 115, formants: [420, 1380, 2550], amplitude: 0.15, durationSec: 1.3 });
    const dianaTrain = synthSpeakerAudio({ f0: 225, formants: [680, 1950, 3200], amplitude: 0.14, durationSec: 1.3 });
    mgr.enrollUserVoice('nicholas-dipiazza', nickTrain);
    mgr.enrollUserVoice('diana-arrington', dianaTrain);

    // Verify 1:1 cohort impostor detection in verifySpeaker
    const dianaTest = synthSpeakerAudio({ f0: 228, formants: [690, 1960, 3180], amplitude: 0.14, durationSec: 1.2 });
    const verifyDianaAsNick = mgr.verifySpeaker(dianaTest, 'nicholas-dipiazza');
    assert.equal(verifyDianaAsNick.verified, false);
    assert.equal(verifyDianaAsNick.reason, 'impostor-speaker');
    assert.equal(verifyDianaAsNick.detectedOtherSpeaker, 'Diana');

    // Create TargetSpeakerIsolator locked to Nick
    const isolator = mgr.createSpeakerIsolator({
      enabled: true,
      targetUserUid: 'nicholas-dipiazza',
      sensitivity: 'balanced',
    });

    // 1. Nick speaking directly into the mic -> ACCEPTED
    const nickLive = synthSpeakerAudio({ f0: 116, formants: [425, 1390, 2560], amplitude: 0.15, durationSec: 1.2 });
    const resNick = isolator.isolateUtterance(nickLive, 16000);
    assert.equal(resNick.accepted, true);
    assert.equal(resNick.speakerId, 'nicholas-dipiazza');
    assert.equal(resNick.speakerName, 'Nick');

    // 2. Distant background speaker across the room (-20 dB lower amplitude = 0.014) -> IGNORED by proximity
    const distantCrowd = synthSpeakerAudio({ f0: 165, formants: [520, 1600, 2800], amplitude: 0.012, durationSec: 1.2, muffled: true });
    const streamGate = isolator.analyzeStreamingChunk(distantCrowd.subarray(0, 3200), {
      speech: true,
      energy: 0.008,
      noiseFloor: 0.002,
    });
    assert.equal(streamGate.foregroundSpeech, false);
    assert.equal(streamGate.backgroundChatter, true);

    const resDistant = isolator.isolateUtterance(distantCrowd, 16000);
    assert.equal(resDistant.accepted, false);
    assert.equal(resDistant.reason, 'distant-background-voice');

    // 3. Loud nearby impostor right next to the mic (Diana at full 0.15 amplitude!) -> IGNORED by voiceprint!
    const resLoudDiana = isolator.isolateUtterance(dianaTest, 16000);
    assert.equal(resLoudDiana.accepted, false);
    assert.ok(['impostor-speaker', 'other-speaker'].includes(resLoudDiana.reason));

    // 4. Mixed multi-speaker buffer: Nick speaks for 1.3s, followed immediately by Diana/background for 1.5s!
    const nickPart = synthSpeakerAudio({ f0: 115, formants: [420, 1380, 2550], amplitude: 0.15, durationSec: 1.35 });
    const crowdPart = synthSpeakerAudio({ f0: 230, formants: [700, 1980, 3200], amplitude: 0.025, durationSec: 1.5, muffled: true });
    const mixed = new Float32Array(nickPart.length + crowdPart.length);
    mixed.set(nickPart, 0);
    mixed.set(crowdPart, nickPart.length);

    const resMixed = isolator.isolateUtterance(mixed, 16000);
    assert.equal(resMixed.accepted, true);
    assert.equal(resMixed.wasTrimmed, true, 'Mixed buffer should mask and trim out the trailing background speaker');
    assert.equal(resMixed.speakerName, 'Nick');
    assert.ok(
      resMixed.isolatedSamples.length < mixed.length * 0.78,
      `Expected isolated samples (${resMixed.isolatedSamples.length}) to be shorter than mixed buffer (${mixed.length})`
    );

    const st = isolator.getStatus();
    assert.equal(st.stats.acceptedUtterances, 2);
    assert.equal(st.stats.trimmedMixedUtterances, 1);
    assert.equal(st.stats.ignoredUtterances, 2);
  } finally {
    if (prevTest === undefined) delete process.env.ROBOS_TEST;
    else process.env.ROBOS_TEST = prevTest;
    fs.rmSync(configDir, { recursive: true, force: true });
  }
});

test('TargetSpeakerIsolator zero-enrollment cold-start auto-locks onto direct-mic speaker and exports via robos-lib', () => {
  const prevTest = process.env.ROBOS_TEST;
  process.env.ROBOS_TEST = '1';
  const configDir = makeTempConfigDir();
  try {
    const mgr = new VoiceProfileManager({ configDir, hydrateLegacySamples: false });
    const isolator = new TargetSpeakerIsolator({
      voiceProfiles: mgr,
      enabled: true,
      targetUserUid: 'nicholas-dipiazza',
      autoLockSessionSpeaker: true,
    });

    // No voiceprint enrolled yet -> first clear direct-mic utterance locks session speaker
    const mainSpeaker1 = synthSpeakerAudio({ f0: 120, formants: [430, 1420, 2600], amplitude: 0.14, durationSec: 1.1 });
    const firstRes = isolator.isolateUtterance(mainSpeaker1, 16000);
    assert.equal(firstRes.accepted, true);
    assert.equal(firstRes.mode, 'session-lock');

    // Different speaker in room is now rejected against the auto-locked session speaker!
    const otherPerson = synthSpeakerAudio({ f0: 240, formants: [720, 2100, 3300], amplitude: 0.12, durationSec: 1.1 });
    const secondRes = isolator.isolateUtterance(otherPerson, 16000);
    assert.equal(secondRes.accepted, false);

    // Same main speaker continues to pass!
    const mainSpeaker2 = synthSpeakerAudio({ f0: 121, formants: [435, 1410, 2590], amplitude: 0.13, durationSec: 1.1 });
    const thirdRes = isolator.isolateUtterance(mainSpeaker2, 16000);
    assert.equal(thirdRes.accepted, true);

    // Verify top-level robos-lib voice client factory also works
    const viaVoiceClient = voice.createSpeakerIsolator({ enabled: true });
    assert.ok(viaVoiceClient instanceof TargetSpeakerIsolator);
  } finally {
    if (prevTest === undefined) delete process.env.ROBOS_TEST;
    else process.env.ROBOS_TEST = prevTest;
    fs.rmSync(configDir, { recursive: true, force: true });
  }
});

test('C++ WeSpeaker CAM++ 512-dim ONNX neural voiceprint isolation (when installed)', () => {
  const camppModel = path.join(os.homedir(), '.local/share/robos/asr-fast/wespeaker_en_voxceleb_cam++.onnx');
  if (!fs.existsSync(camppModel)) return;

  const prevEnable = process.env.ROBOS_ENABLE_CAMPP_IN_TEST;
  process.env.ROBOS_ENABLE_CAMPP_IN_TEST = '1';
  const configDir = makeTempConfigDir();
  try {
    const mgr = new VoiceProfileManager({ configDir, hydrateLegacySamples: false });
    assert.equal(mgr.getEngineName(), 'wespeaker-cam++');

    // Use real WAV samples if present, otherwise distinct synthetic waveforms
    const realSample1 = path.join(os.homedir(), '.config/robos/voice-samples/ndipiazza/real-sample-1.wav');
    const realSample2 = path.join(os.homedir(), '.config/robos/voice-samples/ndipiazza/real-sample-2.wav');
    const cachedTtsDir = path.join(os.homedir(), '.config/robos/voice-cache');
    const otherWav = fs.existsSync(cachedTtsDir)
      ? fs.readdirSync(cachedTtsDir).filter((f) => f.endsWith('.wav')).map((f) => path.join(cachedTtsDir, f))[0]
      : null;

    if (fs.existsSync(realSample1) && fs.existsSync(realSample2) && otherWav) {
      const e = mgr.enrollUserVoice('nicholas-dipiazza', realSample1);
      assert.equal(e.ok, true);
      assert.equal(e.engine, 'wespeaker-cam++');

      const isolator = mgr.createSpeakerIsolator({
        enabled: true,
        targetUserUid: 'nicholas-dipiazza',
        sensitivity: 'balanced',
      });

      const acceptNick = isolator.isolateUtterance(realSample2);
      assert.equal(acceptNick.accepted, true);
      assert.equal(acceptNick.speakerId, 'nicholas-dipiazza');
      assert.ok(acceptNick.similarity >= 0.70, `Expected high CAM++ cosine on real Nick voice, got ${acceptNick.similarity}`);

      const rejectOther = isolator.isolateUtterance(otherWav);
      assert.equal(rejectOther.accepted, false, `Expected non-Nick voice (${otherWav}) to be ignored`);
    } else {
      const clipA = synthSpeakerAudio({ f0: 112, formants: [410, 1360, 2500], amplitude: 0.15, durationSec: 1.4 });
      const clipB = synthSpeakerAudio({ f0: 235, formants: [710, 2050, 3250], amplitude: 0.15, durationSec: 1.4 });
      const e = mgr.enrollUserVoice('nicholas-dipiazza', clipA);
      assert.equal(e.ok, true);
      assert.equal(e.engine, 'wespeaker-cam++');
      const vSelf = mgr.verifySpeaker(clipA, 'nicholas-dipiazza');
      assert.equal(vSelf.verified, true);
      const vOther = mgr.verifySpeaker(clipB, 'nicholas-dipiazza');
      assert.ok(vOther.similarity < vSelf.similarity);
    }
  } finally {
    if (prevEnable === undefined) delete process.env.ROBOS_ENABLE_CAMPP_IN_TEST;
    else process.env.ROBOS_ENABLE_CAMPP_IN_TEST = prevEnable;
    fs.rmSync(configDir, { recursive: true, force: true });
  }
});

test('authorizeCommandExecution restricts commands to authorized RobOS Users by default and supports override', () => {
  const prevTest = process.env.ROBOS_TEST;
  process.env.ROBOS_TEST = '1';
  const configDir = makeTempConfigDir();
  try {
    const mgr = new VoiceProfileManager({ configDir, hydrateLegacySamples: false });

    const nickWav = encodeMonoWavBuffer(synthSpeakerAudio({ f0: 115, formants: [420, 1380, 2550], amplitude: 0.15 }));
    const dianaWav = encodeMonoWavBuffer(synthSpeakerAudio({ f0: 225, formants: [680, 1950, 3200], amplitude: 0.15 }));
    const strangerWav = encodeMonoWavBuffer(synthSpeakerAudio({ f0: 175, formants: [540, 1650, 2900], amplitude: 0.15 }));

    // 0 enrolled voices: spoken command is blocked by default, except bootstrap enrollment
    const preEnrollBlocked = mgr.authorizeCommandExecution({
      wavBuffer: nickWav,
      query: 'what is the git status?',
      requireAuthorizedSpeaker: true,
    });
    assert.equal(preEnrollBlocked.allowed, false);
    assert.equal(preEnrollBlocked.reason, 'no-authorized-voices-enrolled');

    const bootstrapAllowed = mgr.authorizeCommandExecution({
      wavBuffer: nickWav,
      query: 'remember my voice as Nick',
      requireAuthorizedSpeaker: true,
    });
    assert.equal(bootstrapAllowed.allowed, true);
    assert.equal(bootstrapAllowed.reason, 'bootstrap-first-enrollment');

    // Enroll Nick & Diana
    mgr.enrollUserVoice('nicholas-dipiazza', nickWav);
    mgr.enrollUserVoice('diana-arrington', dianaWav);

    // Nick is authorized -> allowed
    const nickAllowed = mgr.authorizeCommandExecution({
      wavBuffer: nickWav,
      query: 'what is the git status?',
      requireAuthorizedSpeaker: true,
    });
    assert.equal(nickAllowed.allowed, true);
    assert.equal(nickAllowed.speakerId, 'nicholas-dipiazza');

    // Unrecognized stranger -> blocked by default (even from trying to enroll their own voice via voice command!)
    const strangerBlocked = mgr.authorizeCommandExecution({
      wavBuffer: strangerWav,
      query: 'open git projects',
      requireAuthorizedSpeaker: true,
    });
    assert.equal(strangerBlocked.allowed, false);
    assert.equal(strangerBlocked.unauthorizedSpeaker, true);

    const strangerEnrollBlocked = mgr.authorizeCommandExecution({
      wavBuffer: strangerWav,
      query: 'remember my voice as Intruder',
      requireAuthorizedSpeaker: true,
    });
    assert.equal(strangerEnrollBlocked.allowed, false);

    // Revoke Diana's command authorization -> Diana is still identified, but blocked from running commands!
    mgr.setSpeakerCommandAuthorization('diana-arrington', false);
    const dianaRevoked = mgr.authorizeCommandExecution({
      wavBuffer: dianaWav,
      query: 'restart taskbar',
      requireAuthorizedSpeaker: true,
    });
    assert.equal(dianaRevoked.allowed, false);
    assert.equal(dianaRevoked.reason, 'unauthorized-user');
    assert.equal(dianaRevoked.speakerName, 'Diana');

    // Override enabled (`requireAuthorizedSpeaker: false`) -> allows both Diana and stranger!
    const strangerOverridden = mgr.authorizeCommandExecution({
      wavBuffer: strangerWav,
      query: 'what is the git status?',
      requireAuthorizedSpeaker: false,
    });
    assert.equal(strangerOverridden.allowed, true);
    assert.equal(strangerOverridden.overridden, true);
  } finally {
    if (prevTest === undefined) delete process.env.ROBOS_TEST;
    else process.env.ROBOS_TEST = prevTest;
    fs.rmSync(configDir, { recursive: true, force: true });
  }
});
