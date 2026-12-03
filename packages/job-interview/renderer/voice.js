'use strict';

class Microphone {
  constructor({ onStart, onSegment, onStop, onDisconnect, isPlaying, canStart }) {
    Object.assign(this, { onStart, onSegment, onStop, onDisconnect, isPlaying, canStart });
    this.reset();
  }

  async open() {
    const stream = this.stream = await navigator.mediaDevices.getUserMedia({
      audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
    });
    const context = this.context = new AudioContext({ sampleRate: 16000 });
    try {
      await context.audioWorklet.addModule('mic-worklet.js');
      const node = new AudioWorkletNode(context, 'interview-mic');
      node.port.onmessage = event => { if (this.enabled) this.sample(event.data); };
      const silence = context.createGain();
      silence.gain.value = 0;
      context.createMediaStreamSource(stream).connect(node).connect(silence).connect(context.destination);
      for (const track of stream.getAudioTracks()) track.addEventListener('ended', this.onDisconnect);
      await context.resume();
    } catch (error) {
      this.close();
      throw error;
    }
  }

  reset() {
    this.frames = [];
    this.preRoll = [];
    this.noise = 0.002;
    this.calibration = 8;
    this.attack = 0;
    this.silence = 0;
    this.active = false;
  }

  sample(frame) {
    const energy = Math.sqrt(frame.reduce((sum, sample) => sum + sample * sample, 0) / frame.length);
    const playback = this.isPlaying();
    if (this.calibration > 0 && !playback) {
      const clamped = Math.min(0.04, Math.max(0.002, energy));
      this.noise = this.calibration === 8 ? clamped : 0.75 * this.noise + 0.25 * clamped;
      this.calibration--;
      this.preRoll.push(frame);
      if (this.preRoll.length > 25) this.preRoll.shift();
      return;
    }
    const voiced = energy > Math.max(playback ? 0.045 : 0.009, this.noise * (playback ? 6 : 3));
    if (!this.active) {
      if (!playback) {
        if (!voiced) this.noise = 0.95 * this.noise + 0.05 * energy;
        else if (energy < 0.04) this.noise = Math.min(0.04, 0.99 * this.noise + 0.01 * energy);
      }
      this.preRoll.push(frame);
      if (this.preRoll.length > 25) this.preRoll.shift();
      if (this.canStart && !this.canStart()) {
        this.attack = 0;
        return;
      }
      this.attack = voiced ? this.attack + 1 : Math.max(0, this.attack - 1);
      if (this.attack >= (playback ? 8 : 4)) {
        this.active = true;
        this.frames = this.preRoll;
        this.preRoll = [];
        this.onStart();
      }
      return;
    }
    this.frames.push(frame);
    this.silence = voiced ? 0 : this.silence + 1;
    if (this.silence >= 25) return this.flush(true);
    if (this.frames.length >= 440) this.flush(false);
  }

  flush(final) {
    const trimmed = this.frames.slice(0, this.frames.length - Math.max(0, this.silence - 3));
    this.frames = [];
    if (trimmed.length > 4) {
      const samples = new Float32Array(trimmed.length * 640);
      trimmed.forEach((frame, index) => samples.set(frame, index * 640));
      this.onSegment(samples);
    }
    if (final) {
      this.active = false;
      this.attack = 0;
      this.silence = 0;
      this.onStop();
    }
  }

  close() {
    this.enabled = false;
    this.stream?.getTracks().forEach(track => track.stop());
    this.context?.close().catch(() => {});
    this.reset();
  }
}

function devilSamples(rate, intensity, random = Math.random) {
  const duration = 1.25;
  const samples = new Float32Array(Math.round(duration * rate));
  const echo = Math.round(0.097 * rate);
  const depth = 1 + 0.08 * Math.min(3, Math.max(0, intensity - 1));
  let wind = 0;
  let breath = 0;
  for (let index = 0; index < samples.length; index++) {
    const time = index / rate;
    const fade = Math.min(1, time / 0.024) * Math.min(1, (duration - time) / 0.19);
    const phase = 2 * Math.PI * (69 * time - 12 * time * time) / depth;
    const rumble = (Math.sin(phase) + 0.34 * Math.sin(phase * 1.53)) * Math.exp(-3.1 * time);
    const noise = 2 * random() - 1;
    wind = 0.95 * wind + 0.05 * noise;
    breath = 0.58 * breath + 0.42 * noise;
    const swell = Math.sin(Math.PI * time / duration) ** 1.7;
    const scrape = Math.sin(phase * 6.2 + 2.3 * Math.sin(2 * Math.PI * 32 * time)) * swell;
    const impact = 0.065 * Math.sin(2 * Math.PI * (98 * time - 85 * time * time)) * Math.exp(-15 * time);
    samples[index] = fade * (0.20 * rumble + 0.29 * wind + 0.11 * (breath - wind) * swell
      + 0.027 * scrape + impact + (index >= echo ? 0.21 * samples[index - echo] : 0));
  }
  return samples;
}

class InterviewSpeaker {
  constructor({ onMouth, onPlaying, onPreparing, onError }) {
    Object.assign(this, { onMouth, onPlaying, onPreparing, onError });
    this.generation = 0;
    this.tail = Promise.resolve();
  }

  async open() {
    this.context ||= new AudioContext();
    window.interview.warmVoice().catch(() => {});
    await this.context.resume();
  }

  devilCue(intensity) {
    const context = this.context;
    if (!context || context.state !== 'running') return;
    this.stopCue();
    const samples = devilSamples(context.sampleRate, intensity);
    const buffer = context.createBuffer(1, samples.length, context.sampleRate);
    buffer.copyToChannel(samples, 0);
    const source = context.createBufferSource();
    const gain = context.createGain();
    source.buffer = buffer;
    const cue = { source, gain };
    this.cue = cue;
    source.connect(gain).connect(context.destination);
    source.onended = () => {
      source.disconnect();
      gain.disconnect();
      if (this.cue === cue) this.cue = null;
    };
    source.start();
  }

  stopCue() {
    if (!this.cue) return;
    const { source, gain } = this.cue;
    const now = this.context.currentTime;
    gain.gain.setTargetAtTime(0, now, 0.012);
    source.stop(now + 0.05);
    this.cue = null;
  }

  say(text, devil = false) {
    const generation = this.generation;
    const synthesis = window.interview.speak(text, devil).catch(() => null);
    this.tail = this.tail.then(async () => {
      if (generation !== this.generation) return;
      this.onPreparing(true);
      const audio = await synthesis;
      if (generation !== this.generation) return;
      this.onPreparing(false);
      if (!audio) throw new Error('The neural voice could not load. You can continue using the transcript.');
      await this.playAudio(audio, devil);
    }).catch(error => {
      if (generation === this.generation) this.onError(error);
    });
  }

  async playAudio({ samples, sampleRate, effect }, devil) {
    if (devil && this.cue) this.cue.gain.gain.setTargetAtTime(0.28, this.context.currentTime, 0.045);
    const buffer = this.context.createBuffer(1, samples.length, sampleRate);
    buffer.copyToChannel(samples, 0);
    const source = this.context.createBufferSource();
    const analyser = this.context.createAnalyser();
    source.buffer = buffer;
    source.connect(analyser);
    if (devil && !effect) {
      source.playbackRate.value = 0.76;
      const warmth = this.context.createBiquadFilter();
      warmth.type = 'lowshelf';
      warmth.frequency.value = 280;
      warmth.gain.value = 8;
      analyser.connect(warmth).connect(this.context.destination);
      const delay = this.context.createDelay();
      delay.delayTime.value = 0.065;
      const echo = this.context.createGain();
      echo.gain.value = 0.24;
      warmth.connect(delay).connect(echo).connect(this.context.destination);
    } else analyser.connect(this.context.destination);
    this.source = source;
    this.effect = effect || (devil ? 'web-audio' : null);
    const waveform = new Float32Array(analyser.fftSize);
    await this.play((finish) => {
      source.onended = finish;
      source.start();
    }, () => {
      analyser.getFloatTimeDomainData(waveform);
      const peak = Math.sqrt(waveform.reduce((sum, sample) => sum + sample * sample, 0) / waveform.length);
      return Math.min(1, 6 * peak);
    }, () => { source.stop(); }, 5000 + 1000 * buffer.duration / source.playbackRate.value);
    source.disconnect();
    analyser.disconnect();
    if (this.source === source) {
      this.source = null;
      this.effect = null;
    }
  }

  play(start, level, cancel, timeout) {
    return new Promise((resolve, reject) => {
      let animation;
      let timer;
      let open = 0;
      const tick = () => {
        open = open * 0.46 + level() * 0.54;
        this.onMouth(open);
        animation = requestAnimationFrame(tick);
      };
      const finish = error => {
        if (this.stopCurrent !== stop) return;
        this.stopCurrent = null;
        clearTimeout(timer);
        cancelAnimationFrame(animation);
        this.onMouth(0);
        this.onPlaying(false);
        if (error) reject(error);
        else resolve();
      };
      const stop = () => {
        finish();
        try { cancel(); } catch {}
      };
      this.stopCurrent = stop;
      timer = setTimeout(stop, timeout);
      this.onPlaying(true);
      try {
        start(() => finish(), finish);
        if (this.stopCurrent === stop) tick();
      } catch (error) { finish(error); }
    });
  }

  stop() {
    this.generation++;
    this.stopCue();
    this.stopCurrent?.();
    this.tail = Promise.resolve();
    this.onPreparing(false);
    window.interview.cancelSpeech().catch(() => {});
  }
}

function sentences(text, final = false) {
  const pieces = [];
  const boundary = /[!?]+["”']?(?=\s|$)|\.+["”']?(?=\s|$)|\n+/g;
  let offset = 0;
  for (const match of text.matchAll(boundary)) {
    const end = match.index + match[0].length;
    if (end === text.length && !final) break;
    const piece = text.slice(offset, end).trim();
    if (piece) pieces.push(piece);
    offset = end;
  }
  const tail = text.slice(offset).trim();
  if (final && tail) pieces.push(tail);
  return pieces;
}
