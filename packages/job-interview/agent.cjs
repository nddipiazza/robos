'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createInterface } = require('node:readline');
const { guardPrompt } = require('../robos-lib/ai-agent');

const FAST_MODEL = 'gemini-4-hydrogen-low';

function antigravityBinary() {
  const candidates = [process.env.ROBOS_AGY_PATH, path.join(os.homedir(), '.local', 'bin', 'agy')];
  if (process.platform === 'win32' && process.env.LOCALAPPDATA) {
    candidates.splice(1, 0, path.join(process.env.LOCALAPPDATA, 'agy', 'bin', 'agy.exe'));
  }
  return candidates.find(file => file && fs.existsSync(file)) || 'agy';
}

class AntigravityInterview {
  constructor({ bin = antigravityBinary(), onDelta, model = FAST_MODEL } = {}) {
    this.onDelta = onDelta;
    this.bin = bin;
    this.model = model;
  }

  connect() {
    const cwd = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-interview-'));
    const agents = path.join(cwd, '.agents', 'agents');
    try {
      fs.mkdirSync(agents, { recursive: true });
      fs.copyFileSync(path.join(__dirname, 'interviewer.md'), path.join(agents, 'robos-job-interview.md'));
      const args = ['--input-format', 'stream-json', '--output-format', 'stream-json',
        '--agent', 'robos-job-interview', '--disable-slash-commands', '--mode=default'];
      if (this.model) args.push('--model', this.model);
      if (this.conversationId) args.push('--conversation', this.conversationId);
      const child = spawn(this.bin, args, { cwd, windowsHide: true });
      this.child = child;
      let diagnostics = '';
      child.stderr.setEncoding('utf8');
      child.stderr.on('data', chunk => { diagnostics = (diagnostics + chunk).slice(-1600); });
      const lines = createInterface({ input: child.stdout, crlfDelay: Infinity });
      lines.on('line', line => {
        if (this.child === child) this.receive(line);
      });
      const fail = error => {
        if (this.child !== child) return;
        this.child = null;
        this.finish(error);
      };
      child.stdin.on('error', () => { /* The process close event includes the diagnostic. */ });
      child.on('error', error => fail(new Error(error.code === 'ENOENT'
        ? 'Antigravity CLI is missing. Install and sign in to agy, or choose Scripted practice.'
        : error.message)));
      child.on('close', code => {
        lines.close();
        fail(new Error(diagnostics.trim() || `Antigravity exited with code ${code}.`));
        fs.rm(cwd, { recursive: true, force: true, maxRetries: 3 }, () => {});
      });
    } catch (error) {
      fs.rmSync(cwd, { recursive: true, force: true });
      throw error;
    }
  }

  receive(line) {
    let event;
    try { event = JSON.parse(line); } catch { return; }
    if (event.event === 'init') this.conversationId = event.conversation_id;
    if (!this.pending) return;
    if (event.event === 'step_update') {
      const step = event.step_update;
      if (step?.step_type === 'agent_response' && typeof step.text_delta === 'string') {
        this.onDelta?.(step.text_delta);
      }
    }
    if (event.event === 'result') {
      const result = event.result || {};
      const text = typeof result.response === 'string' ? result.response.trim() : '';
      if (result.status === 'SUCCESS' && text) this.finish(null, text);
      else this.finish(new Error(result.error || 'Antigravity did not return an interview response.'));
    }
  }

  async ask(prompt) {
    if (this.pending) throw new Error('The interviewer is still responding.');
    const scan = guardPrompt(prompt);
    if (scan.blocked) throw new Error(scan.summary);
    try {
      return await this.send(scan.text);
    } catch (error) {
      if (this.model !== FAST_MODEL || this.conversationId ||
          !/invalid model selection|model.{0,100}(?:unavailable|not available|not recognized|not found)/i.test(error.message)) throw error;
      this.close();
      this.model = '';
      return await this.send(scan.text);
    }
  }

  send(text) {
    if (!this.child) this.connect();
    return new Promise((resolve, reject) => {
      const timeout = setTimeout(() => this.close('Antigravity took too long to respond.'), 60000);
      this.pending = { resolve, reject, timeout };
      this.child.stdin.write(JSON.stringify({ event: 'user', message: { content: text } }) + '\n');
    });
  }

  finish(error, text) {
    if (!this.pending) return;
    const { resolve, reject, timeout } = this.pending;
    this.pending = null;
    clearTimeout(timeout);
    if (error) reject(error);
    else resolve(text);
  }

  close(message = 'Interview ended.') {
    const child = this.child;
    const wasResponding = Boolean(this.pending);
    this.child = null;
    this.finish(new Error(message));
    if (wasResponding) child?.kill();
    else child?.stdin.end();
  }
}

module.exports = { AntigravityInterview, antigravityBinary };
