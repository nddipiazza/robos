'use strict';

const { AntigravityInterview } = require('./agent.cjs');
const { QUESTIONS, greeting, disruptionKind, warningLine, parseScore, practiceScore, scriptedQuestion } = require('./game.cjs');

const DISRUPTION = '[[DISRUPTION]]';
const COMEDY_BEATS = [
  'Ask them to improvise one short pitch, public statement, or slogan for the employer.',
  'Bring back a specific detail from their previous answer and turn it into a problem that now needs solving.',
  'Introduce a ridiculous but job-specific new rule or stakeholder and ask how they would deal with it.',
  'Give them a concrete workplace crisis tied to the posting and ask how they would handle it in character.',
  'Offer a bizarre choice between two job-specific tools or strategies and ask them to defend one.',
  'Make them explain an absurd incident to a particular customer, coworker, or boss from this workplace.',
];

function comedyBeats() {
  const beats = [...COMEDY_BEATS];
  for (let index = beats.length - 1; index > 0; index--) {
    const other = Math.floor(Math.random() * (index + 1));
    [beats[index], beats[other]] = [beats[other], beats[index]];
  }
  return beats;
}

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
    this.party = job.style === 'party';
    if (this.party) this.comedy = comedyBeats();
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

  warning(reason = 'derailment', comeback = '') {
    this.disruptions++;
    const line = comeback.trim().replace(/\s+/g, ' ');
    const text = line && line.length <= 230 && line !== this.lastWarning
      ? line : warningLine(this.job.style, reason, this.lastWarning);
    this.lastWarning = text;
    this.emit('warning', { text, intensity: this.disruptions });
  }

  warned(result) {
    const text = result.trim();
    if (!text.startsWith(DISRUPTION)) return false;
    this.warning('derailment', text.slice(DISRUPTION.length));
    return true;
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
      const reason = disruptionKind(text);
      if (reason) return this.warning(reason);
      if (this.warmup) {
        await this.beginQuestions(text);
        return;
      }
      if (this.answers.length + 1 >= QUESTIONS) {
        await this.finish(text);
        return;
      }
      const direction = this.party ? `Funny Party mode. Your comedy beat for this follow-up: ${this.comedy[this.answers.length]} Build on the candidate’s last answer where it fits and give them room to be funny. Use the job posting’s scenario and complication as material. A joke in character is a good-faith answer.`
        : 'Serious mode. Ask one realistic next question about a responsibility or decision in the posting. Use the candidate’s answer to follow up when useful.';
      const prompt = `The following JSON is the candidate's answer: ${JSON.stringify(text)}. If they are deliberately heckling or derailing you, use the disruption marker and a witty comeback before redirecting them. Otherwise: ${direction}`;
      const next = this.agent ? await this.question(prompt) : scriptedQuestion(this.job, this.answers.length + 1);
      if (this.finished) return;
      if (this.warned(next)) return;
      this.answers.push(text);
      this.say(next);
    });
  }

  async beginQuestions(smallTalk) {
    const introduction = this.party
      ? 'Funny Party mode. Keep a straight face and treat the absurd job as real. Acknowledge their reply with a quick deadpan observation. Then name the company and position and use or adapt the opening question from the job posting. Make the premise funny and easy to play along with.'
      : 'Serious mode. Acknowledge their reply naturally in one short sentence. If they asked how you are, answer briefly. Then name the company and position, explain that you will discuss their experience and job situations, and ask one open question about their recent work or background.';
    const prompt = 'The interview just started with a greeting and a small-talk question. ' +
      `Fictional job posting: ${JSON.stringify(this.job)}. Your greeting: ${JSON.stringify(greeting(this.job))}. ` +
      `The candidate replied: ${JSON.stringify(smallTalk)}. ` +
      introduction + ' The greeting is unscored. Use the disruption marker and a comeback if warranted.';
    const lead = this.party ? 'Good. Our typo budget is quite strict.' :
      (/\b(?:how are you|how about you|and you)\b/i.test(smallTalk) ? 'I’m doing well, thanks.' : 'I’m glad you could join me.');
    const text = this.agent
      ? await this.question(prompt)
      : `${lead} ${scriptedQuestion(this.job, 0)}`;
    if (this.finished) return;
    if (this.warned(text)) return;
    this.warmup = false;
    this.say(text);
  }

  async finish(lastAnswer) {
    const answers = lastAnswer ? [...this.answers, lastAnswer] : this.answers;
    let score;
    if (this.agent && answers.length) {
      const prompt = 'The application is ending the interview. ' +
        (lastAnswer ? 'First check the final answer for deliberate disruption. If it qualifies, return [[DISRUPTION]] followed by a witty comeback and ask them to retry. ' : '') +
        'Grade only the candidate answers in the following JSON. ' +
        'Return a JSON object with integer fields relevance, evidence, clarity, judgment (each 0 through 25) and a short string feedback. ' +
        (this.party
          ? 'Funny Party mode. Score relevance as commitment to the ridiculous role, evidence as originality, clarity as how well the joke reads, and judgment as improvisation and callbacks. Give a funny panel assessment with one specific callback to the candidate’s answers. '
          : 'Serious mode. Award points for relevance to the posting, specific examples and results, clear communication, and practical judgment and professionalism. ') +
        `Candidate record: ${JSON.stringify({ answers, disruptions: this.disruptions })}`;
      try {
        const result = await this.agent.ask(prompt);
        if (!this.finished && lastAnswer && this.warned(result)) return;
        score = { ...parseScore(result, this.job.style), source: 'AI assessment' };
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
