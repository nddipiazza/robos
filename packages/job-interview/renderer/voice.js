'use strict';

class Microphone {
  constructor({ onStart, onSegment, onStop, onDisconnect, isPlaying }) {
    Object.assign(this, { onStart, onSegment, onStop, onDisconnect, isPlaying });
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
    this.attack = 0;
    this.silence = 0;
    this.active = false;
  }

  sample(frame) {
    const energy = Math.sqrt(frame.reduce((sum, sample) => sum + sample * sample, 0) / frame.length);
    const playback = this.isPlaying();
    const voiced = energy > Math.max(playback ? 0.025 : 0.009, this.noise * (playback ? 5 : 3));
    if (!this.active) {
      if (!voiced && !playback) this.noise = 0.97 * this.noise + 0.03 * energy;
      this.preRoll.push(frame);
      if (this.preRoll.length > 8) this.preRoll.shift();
      this.attack = voiced ? this.attack + 1 : 0;
      if (this.attack >= (playback ? 5 : 3)) {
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

class InterviewSpeaker {
  constructor({ onMouth, onPlaying, onError }) {
    Object.assign(this, { onMouth, onPlaying, onError });
    this.generation = 0;
    this.tail = Promise.resolve();
  }

  async open() {
    this.context ||= new AudioContext();
    await this.context.resume();
  }

  say(text, devil = false) {
    const generation = this.generation;
    const synthesis = window.interview.speak(text).catch(() => null);
    this.tail = this.tail.then(async () => {
      if (generation !== this.generation) return;
      const audio = await synthesis;
      if (generation !== this.generation) return;
      if (audio) {
        try {
          return await this.playBuffer(audio.bytes, devil, generation);
        } catch {
          if (generation !== this.generation) return;
        }
      }
      await this.playSystemVoice(text, devil);
    }).catch(error => {
      if (generation === this.generation) this.onError(error);
    });
  }

  async playBuffer(bytes, devil, generation) {
    const buffer = await this.context.decodeAudioData(Uint8Array.from(bytes).buffer);
    if (generation !== this.generation) return;
    const source = this.context.createBufferSource();
    const analyser = this.context.createAnalyser();
    source.buffer = buffer;
    source.playbackRate.value = devil ? 0.79 : 1;
    source.connect(analyser);
    if (devil) {
      const warmth = this.context.createBiquadFilter();
      warmth.type = 'lowshelf';
      warmth.frequency.value = 280;
      warmth.gain.value = 8;
      analyser.connect(warmth).connect(this.context.destination);
    } else analyser.connect(this.context.destination);
    this.source = source;
    const waveform = new Float32Array(analyser.fftSize);
    await this.play((finish) => {
      source.onended = finish;
      source.start();
    }, () => {
      analyser.getFloatTimeDomainData(waveform);
      const peak = Math.sqrt(waveform.reduce((sum, sample) => sum + sample * sample, 0) / waveform.length);
      return Math.min(1, 6 * peak);
    }, () => { source.stop(); });
    source.disconnect();
    analyser.disconnect();
    if (this.source === source) this.source = null;
  }

  playSystemVoice(text, devil) {
    if (!window.speechSynthesis) throw new Error('Spoken playback unavailable. The transcript is still available.');
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = 'en-US';
    utterance.rate = devil ? 0.78 : 1;
    utterance.pitch = devil ? 0.36 : 1;
    return this.play((finish, fail) => {
      utterance.onend = finish;
      utterance.onerror = () => fail(new Error('Spoken playback unavailable. The transcript is still available.'));
      speechSynthesis.speak(utterance);
    }, () => 0.32 + Math.abs(Math.sin(performance.now() / 75)) * 0.42, () => speechSynthesis.cancel());
  }

  play(start, level, cancel) {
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
      timer = setTimeout(stop, 30000);
      this.onPlaying(true);
      try {
        start(() => finish(), finish);
        if (this.stopCurrent === stop) tick();
      } catch (error) { finish(error); }
    });
  }

  stop() {
    this.generation++;
    this.stopCurrent?.();
    this.tail = Promise.resolve();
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
