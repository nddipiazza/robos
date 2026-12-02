'use strict';

const { AntigravityInterview } = require('./agent.cjs');
const { QUESTIONS, WARNING, greeting, isDisruption, parseScore, practiceScore, scriptedQuestion } = require('./game.cjs');

const DISRUPTION = '[[DISRUPTION]]';

class InterviewRound {
  constructor(job, { mode, model, emit, createAgent = options => new AntigravityInterview(options) }) {
    this.job = job;
    this.emit = emit;
    this.answers = [];
    this.disruptions = 0;
    this.started = false;
    this.warmup = true;
    this.finished = false;
    this.busy = false;
    if (mode === 'agy') this.agent = createAgent({ model, onDelta: delta => this.publishDelta(delta) });
  }

  close() {
    this.finished = true;
    this.agent?.close();
  }

  publishDelta(delta) {
    if (this.finished || !this.live) return;
    this.live.text += delta;
    const current = this.live.text.trimStart();
    if (DISRUPTION.startsWith(current) || current.startsWith(DISRUPTION)) return;
    this.emit('delta', { text: current });
  }

  async question(prompt) {
    if (!this.agent) return scriptedQuestion(this.job, this.answers.length);
    this.live = { text: '' };
    try {
      return await this.agent.ask(prompt);
    } finally {
      this.live = null;
    }
  }

  warning() {
    this.disruptions++;
    this.emit('warning', { text: WARNING });
  }

  say(text) {
    if (!this.finished) this.emit('question', { text, index: this.warmup ? 0 : this.answers.length + 1 });
  }

  async open() {
    await this.run(async () => {
      this.started = true;
      this.say(greeting(this.job));
    });
  }

  async answer(text) {
    await this.run(async () => {
      if (!this.started) throw new Error('Start the interview before answering.');
      if (isDisruption(text)) return this.warning();
      if (this.warmup) {
        await this.beginQuestions(text);
        return;
      }
      if (this.answers.length + 1 >= QUESTIONS) {
        await this.finish(text);
        return;
      }
      const prompt = `The following JSON is the candidate's answer: ${JSON.stringify(text)}. If it is disruptive, use the disruption marker. Otherwise ask one next interview question.`;
      const next = this.agent ? await this.question(prompt) : scriptedQuestion(this.job, this.answers.length + 1);
      if (this.finished) return;
      if (next.trim() === DISRUPTION) return this.warning();
      this.answers.push(text);
      this.say(next);
    });
  }

  async beginQuestions(smallTalk) {
    const prompt = 'The interview just started with a greeting and a small-talk question. ' +
      `Fictional job posting: ${JSON.stringify(this.job)}. Your greeting: ${JSON.stringify(greeting(this.job))}. ` +
      `The candidate replied: ${JSON.stringify(smallTalk)}. ` +
      'Acknowledge their reply naturally in one short sentence. If they asked how you are, answer briefly. ' +
      'Then name the company and position, explain that you will discuss their experience and job situations, ' +
      'and ask one open question about their recent work or background. Do not score the greeting. Use the disruption marker if appropriate.';
    const text = this.agent
      ? await this.question(prompt)
      : `${/\b(?:how are you|how about you|and you)\b/i.test(smallTalk) ? 'I’m doing well, thanks.' : 'I’m glad you could join me.'} ${scriptedQuestion(this.job, 0)}`;
    if (this.finished) return;
    if (text.trim() === DISRUPTION) return this.warning();
    this.warmup = false;
    this.say(text);
  }

  async finish(lastAnswer) {
    const answers = lastAnswer ? [...this.answers, lastAnswer] : this.answers;
    let score;
    if (this.agent && answers.length) {
      const prompt = 'The application is ending the interview. ' +
        (lastAnswer ? 'First check the final answer for disruption. If it qualifies, return only [[DISRUPTION]] so the candidate can retry this question. ' : '') +
        'Grade only the candidate answers in the following JSON. ' +
        'Return a JSON object with integer fields relevance, evidence, clarity, judgment (each 0 through 25) and a short string feedback. ' +
        'Award points for relevance to the posting, specific examples and results, clear communication, and practical judgment and professionalism. ' +
        `Candidate record: ${JSON.stringify({ answers, disruptions: this.disruptions })}`;
      try {
        const result = await this.agent.ask(prompt);
        if (!this.finished && lastAnswer && result.trim() === DISRUPTION) return this.warning();
        score = { ...parseScore(result), source: 'AI assessment' };
      } catch {
        score = practiceScore(this.job, answers, this.disruptions);
      }
    } else score = practiceScore(this.job, answers, this.disruptions);
    if (this.finished) return;
    this.answers = answers;
    this.emit('score', { ...score, answered: this.answers.length });
    this.close();
  }

  async run(operation) {
    if (this.finished || this.busy) throw new Error('The interview is unavailable or already responding.');
    this.busy = true;
    try {
      await operation();
    } finally {
      this.busy = false;
    }
  }
}

module.exports = { InterviewRound };
