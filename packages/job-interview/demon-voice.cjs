'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');

function ffmpegBinary() {
  return process.env.ROBOS_FFMPEG_PATH
    || ['/opt/homebrew/bin/ffmpeg', '/usr/local/bin/ffmpeg'].find(file => fs.existsSync(file))
    || 'ffmpeg';
}

function demonFilter(sampleRate) {
  const leadRate = Math.round(sampleRate * 0.76);
  const shadowRate = Math.round(sampleRate * 0.55);
  return [
    '[0:a]asplit=2[lead][shadow]',
    `[lead]asetrate=${leadRate},aresample=${sampleRate},atempo=1.19,highpass=f=78,lowpass=f=4800[low]`,
    `[shadow]asetrate=${shadowRate},aresample=${sampleRate},atempo=1.6,highpass=f=54,lowpass=f=1150,adelay=42:all=1,volume=0.43[undertone]`,
    '[low][undertone]amix=inputs=2:duration=longest:normalize=0,aecho=0.86:0.82:55|132:0.26|0.16,alimiter=limit=0.85:level=0[out]',
  ].join(';');
}

function demonVoice({ samples, sampleRate }) {
  return new Promise((resolve, reject) => {
    const args = ['-hide_banner', '-loglevel', 'error', '-f', 'f32le', '-ar', String(sampleRate),
      '-ac', '1', '-i', 'pipe:0', '-filter_complex', demonFilter(sampleRate), '-map', '[out]', '-f', 'f32le', 'pipe:1'];
    const child = spawn(ffmpegBinary(), args, { windowsHide: true });
    const output = [];
    let errors = '';
    const timeout = setTimeout(() => {
      child.kill();
      reject(new Error('FFmpeg voice processing timed out.'));
    }, 6000);
    child.stdout.on('data', chunk => output.push(chunk));
    child.stderr.on('data', chunk => { errors = (errors + chunk).slice(-2000); });
    child.stdin.on('error', () => { /* The close event reports the failure. */ });
    child.on('error', error => { clearTimeout(timeout); reject(error); });
    child.on('close', code => {
      clearTimeout(timeout);
      const bytes = Buffer.concat(output);
      if (code || !bytes.length || bytes.length % 4) {
        reject(new Error(errors.trim() || 'FFmpeg could not process the voice.'));
        return;
      }
      const mixed = new Float32Array(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length));
      resolve({ samples: mixed, sampleRate, effect: 'ffmpeg' });
    });
    child.stdin.end(Buffer.from(samples.buffer, samples.byteOffset, samples.byteLength));
  });
}

module.exports = { demonVoice };
