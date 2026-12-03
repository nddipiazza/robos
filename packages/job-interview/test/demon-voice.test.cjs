'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { demonVoice } = require('../demon-voice.cjs');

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
