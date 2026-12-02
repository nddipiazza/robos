'use strict';

const { execFile } = require('node:child_process');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const { STTEngine } = require('../voice-prompt/lib/stt-engine');
const { TTSEngine } = require('../voice-prompt/lib/tts-engine');

const POWERSHELL_SPEECH = Buffer.from(`
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Speech
$line = [Console]::ReadLine()
$text = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($line))
$voice = [System.Speech.Synthesis.SpeechSynthesizer]::new()
try {
  $voice.SetOutputToWaveFile($env:ROBOS_INTERVIEW_AUDIO)
  $voice.Speak($text)
} finally {
  $voice.Dispose()
}
`, 'utf16le').toString('base64');

async function windowsSpeech(text) {
  const file = path.join(os.tmpdir(), `robos-interview-${randomUUID()}.wav`);
  try {
    await new Promise((resolve, reject) => {
      const child = execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-EncodedCommand', POWERSHELL_SPEECH], {
        windowsHide: true, timeout: 12000, env: { ...process.env, ROBOS_INTERVIEW_AUDIO: file },
      }, error => error ? reject(error) : resolve());
      child.stdin.on('error', () => {});
      child.stdin.end(Buffer.from(text, 'utf8').toString('base64') + '\n');
    });
    return await fs.readFile(file);
  } finally {
    await fs.rm(file, { force: true });
  }
}

class InterviewVoice {
  constructor() {
    this.stt = new STTEngine({
      prewarm: false,
      workerOptions: {
        transformersPath: require.resolve('@huggingface/transformers', { paths: [__dirname] }),
        cacheDir: path.join(os.homedir(), '.config', 'robos', 'speech-models'),
      },
    });
    if (process.platform !== 'win32') this.tts = new TTSEngine();
    this.pendingSpeech = Promise.resolve();
    this.speechGeneration = 0;
  }

  warm() {
    this.stt.getWorker()?.postMessage({ type: 'init' });
  }

  async transcribe(samples) {
    if (!(samples instanceof Float32Array) || samples.length < 1600 || samples.length > 320000) {
      throw new Error('Invalid microphone audio.');
    }
    const { text } = await this.stt.transcribeAsync(samples, { return_timestamps: false },
      { strict: true, timeoutMs: 120000 });
    return (text || '').replace(/\[(?:BLANK_AUDIO|silence|music|noise)\]/gi, '').trim();
  }

  speak(text) {
    const generation = this.speechGeneration;
    const playback = this.pendingSpeech.then(() => {
      if (generation === this.speechGeneration) return this.synthesize(text);
      return null;
    });
    this.pendingSpeech = playback.catch(() => {});
    return playback;
  }

  cancelSpeech() {
    this.speechGeneration++;
  }

  async synthesize(text) {
    if (process.platform === 'win32') return { bytes: await windowsSpeech(text), mime: 'audio/wav' };
    const result = await this.tts.synthesize(text, { cache: false, allowSilentFallback: false });
    try {
      return { bytes: await fs.readFile(result.filePath), mime: result.filePath.endsWith('.mp3') ? 'audio/mpeg' : 'audio/wav' };
    } finally {
      await fs.rm(result.filePath, { force: true });
    }
  }

  close() {
    this.stt.destroy();
    this.tts?.destroy();
  }
}

module.exports = { InterviewVoice };
