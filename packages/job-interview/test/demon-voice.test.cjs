'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { demonVoice } = require('../demon-voice.cjs');
const { nodeBinary, cleanSpeechText } = require('../voice.cjs');

test('the devil entrance generates a short effect with no hard cuts or clipping', () => {
  const script = fs.readFileSync(path.join(__dirname, '../renderer/voice.js'), 'utf8');
  const samples = vm.runInNewContext(script + '\ndevilSamples(16000, 2, () => 0.63);');
  assert.equal(samples.length, 20000);
  assert.equal(samples[0], 0);
  assert.ok(Math.abs(samples.at(-1)) < 0.001);
  const peak = samples.reduce((high, sample) => Math.max(high, Math.abs(sample)), 0);
  assert.ok(peak > 0.15 && peak < 0.50);
});

test('FFmpeg lengthens and reshapes the voice while limiting its peak', async context => {
  const sampleRate = 24000;
  const samples = Float32Array.from({ length: sampleRate }, (_, index) =>
    0.92 * Math.sin(2 * Math.PI * 220 * index / sampleRate));
  let mixed;
  try {
    mixed = await demonVoice({ samples, sampleRate });
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
    return context.skip('FFmpeg is unavailable on this host.');
  }
  assert.equal(mixed.effect, 'ffmpeg');
  assert.equal(mixed.sampleRate, sampleRate);
  assert.ok(mixed.samples.length > samples.length);
  const peak = mixed.samples.reduce((high, sample) => Math.max(high, Math.abs(sample)), 0);
  assert.ok(peak > 0.3 && peak <= 0.851);
});

test('microphone calibrates elevated laptop noise floor and waits until speech is ready', () => {
  const script = fs.readFileSync(path.join(__dirname, '../renderer/voice.js'), 'utf8');
  const Microphone = vm.runInNewContext(script + '\nMicrophone;');
  let starts = 0;
  let stops = 0;
  let ready = false;
  const mic = new Microphone({
    isPlaying: () => false,
    canStart: () => ready,
    onStart: () => { starts++; },
    onSegment: () => {},
    onStop: () => { stops++; },
    onDisconnect: () => {},
  });
  const steadyRoomNoise = new Float32Array(640).fill(0.015);
  const loudSpeech = new Float32Array(640).fill(0.09);
  for (let i = 0; i < 16; i++) mic.sample(steadyRoomNoise);
  assert.equal(starts, 0);
  assert.ok(mic.noise > 0.012);
  for (let i = 0; i < 6; i++) mic.sample(loudSpeech);
  assert.equal(starts, 0);
  assert.equal(mic.active, false);
  ready = true;
  for (let i = 0; i < 6; i++) mic.sample(steadyRoomNoise);
  assert.equal(starts, 0);
  for (let i = 0; i < 5; i++) mic.sample(loudSpeech);
  assert.equal(starts, 1);
  // Even if AGC boosted room hiss after speaking (0.018 > 0.015), peak-aware VAD ends within 14 frames (560ms)
  const boostedAgcHiss = new Float32Array(640).fill(0.018);
  for (let i = 0; i < 14; i++) mic.sample(boostedAgcHiss);
  assert.equal(stops, 1);
  assert.ok(fs.existsSync(nodeBinary()));
});

test('spokenSlice reveals words progressively and cleanSpeechText drops non-speech hallucinations', () => {
  const script = fs.readFileSync(path.join(__dirname, '../renderer/voice.js'), 'utf8');
  const spokenSlice = vm.runInNewContext(script + '\nspokenSlice;');
  const full = 'Hi, I am Alex Morgan from Northstar Health.';
  assert.equal(spokenSlice(full, 0), 'Hi,');
  const mid = spokenSlice(full, 0.45);
  assert.ok(mid.startsWith('Hi, I am'));
  assert.ok(mid.length < full.length);
  assert.equal(spokenSlice(full, 1), full);

  assert.equal(cleanSpeechText('(air whooshing)'), '');
  assert.equal(cleanSpeechText('(bell dings) (soft music) [BLANK_AUDIO]'), '');
  assert.equal(cleanSpeechText('(sighs) I cut deployment latency by 40 percent.'), 'I cut deployment latency by 40 percent.');
});
