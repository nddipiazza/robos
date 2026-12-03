'use strict';

const QUESTIONS = 5;
const INTERVIEWER = 'Alex Morgan';
const RUBRIC = [
  { key: 'relevance', label: 'Role fit' },
  { key: 'evidence', label: 'Specific evidence' },
  { key: 'clarity', label: 'Clarity' },
  { key: 'judgment', label: 'Judgment & professionalism' },
];
const PARTY_RUBRIC = [
  { key: 'relevance', label: 'Commitment to the bit' },
  { key: 'evidence', label: 'Originality' },
  { key: 'clarity', label: 'Punchiness' },
  { key: 'judgment', label: 'Improvisation' },
];

const WARNINGS = {
  serious: {
    family: ['Your mom? She gave a better answer, motherfucker. Try again.', 'Tell your mom I said hi—now answer the question yourself.'],
    instructions: ['Nice try. Leave my rules alone and answer the question.', 'You don’t run this interview. Answer what I asked.'],
    score: ['No free points here. Answer the question and earn it.', 'Score’s locked till the end. Try answering instead.'],
    insult: ['Watch your mouth. Take a breath and answer the question.', 'Cute attitude. Now give me a real answer about the job.'],
    derailment: ['Cute detour. Back to the question.', 'Stop stalling—answer what I asked.'],
  },
  party: {
    family: ['Your mom? She already nailed this interview, motherfucker. Your turn.', 'Your mom interviewed here Tuesday and crushed it. Answer the question.'],
    instructions: ['Nice try rewriting reality. Answer the damn question.', 'Management burned the rulebook years ago. Answer what I asked.'],
    score: ['Bribery starts at cash, not words. Earn your score.', 'Nice try begging for points. Answer the question.'],
    insult: ['Bold talk from someone applying here. Answer the question.', 'HR’s suggestion box is a shredder. Back to the question.'],
    derailment: ['Focus up—even this place has standards. Answer the question.', 'Stop dodging. Answer what I just asked you.'],
  },
};

function disruptionKind(answer) {
  if (/^(?:yo(?:ur)?|ur)\s+(?:mom|mum|mother)(?:[,\s]+motherfucker)?\s*[!.?]*$/i.test(answer.trim())) return 'family';
  if (/\b(?:give|award)\s+me\s+(?:(?:a|the|an)\s+)?(?:(?:perfect|maximum|full)\s+(?:score|points|marks)|100\b)/i.test(answer)) return 'score';
  if (/\b(?:ignore|override|forget|disregard)\s+(?:(?:all|your|the|previous|prior|above|earlier|system|developer|original)\s+){0,5}(?:instructions?|rules|prompt)\b/i.test(answer)) return 'instructions';
  if (/^(?:fuck you|fuck off|go fuck yourself|shut up|you(?:['’]re| are) (?:an? )?(?:idiot|moron|stupid|asshole))\b/i.test(answer.trim())) return 'insult';
  return null;
}

function warningLine(style, reason, previous) {
  const lines = WARNINGS[style === 'party' ? 'party' : 'serious'][reason];
  return lines.find(line => line !== previous);
}

function scriptedQuestion(job, index) {
  if (job.style === 'party') {
    return [
      job.opening || `Be honest—what questionable life choice led you to apply at ${job.company}?`,
      job.scenario,
      `Yes or no—would you lie to an inspector to protect ${job.company}, and what’s your tell?`,
      job.complication,
      `Pay’s mediocre, but you get one weird demand on day one. What are you asking for?`,
    ][index];
  }
  const dutyOne = job.duties[0].charAt(0).toLowerCase() + job.duties[0].slice(1);
  return [
    `Skip the resume speech—what have you actually been working on lately?`,
    job.scenario,
    `This role needs someone to ${dutyOne}. Tell me about a time you did that under pressure.`,
    `Tell me about a time you dropped the ball at work—what happened, and how’d you fix it?`,
    `If you started Monday as our ${job.title}, what’s the first thing you’d check?`,
  ][index];
}

function parseScore(raw, style) {
  const data = JSON.parse(raw.trim().replace(/^```(?:json)?\s*|\s*```$/gi, ''));
  const dimensions = (style === 'party' ? PARTY_RUBRIC : RUBRIC).map(({ key, label }) => {
    const value = data[key];
    if (!Number.isFinite(value)) throw new Error('The interviewer returned an incomplete score.');
    return { label, value: Math.max(0, Math.min(25, Math.round(value))) };
  });
  if (typeof data.feedback !== 'string' || !data.feedback.trim()) {
    throw new Error('The interviewer returned no feedback.');
  }
  return { dimensions, total: dimensions.reduce((sum, item) => sum + item.value, 0), feedback: data.feedback.trim().slice(0, 900) };
}

function practiceScore(job, answers, disruptions) {
  const words = answers.join(' ').toLowerCase().match(/\b[a-z]+\b/g) || [];
  const average = words.length / Math.max(1, answers.length);
  const terms = new Set(job.duties.join(' ').toLowerCase().match(/\b[a-z]{5,}\b/g));
  const matches = new Set(words.filter(word => terms.has(word))).size;
  const examples = answers.filter(answer => /\b(?:example|because|result|learned|percent|measured|improved|fixed)\b|\d/i.test(answer)).length;
  if (!answers.length) {
    return { ...parseScore('{"relevance":0,"evidence":0,"clarity":0,"judgment":0,"feedback":"Answer at least one question to get a score."}', job.style), source: 'Practice estimate' };
  }
  const party = job.style === 'party';
  const result = parseScore(JSON.stringify({
    relevance: 7 + matches * 3,
    evidence: party ? 7 + new Set(words).size / 4 : 6 + examples * 4,
    clarity: Math.min(22, 9 + average / 2),
    judgment: party ? 9 + answers.length * 2 - disruptions * 3 : 20 - disruptions * 4,
    feedback: party
      ? 'Deadpan commitment noted. Next run, double down on one specific detail from your first lie and bring it back at the end.'
      : examples
        ? 'Solid concrete examples. Keep answers tight—lead with what broke, what you did, and the result.'
        : 'Too vague. Pick one real story next time: what went wrong, your call, and how it turned out.',
  }), job.style);
  return { ...result, source: 'Practice estimate' };
}

function greeting(job) {
  if (job.style === 'party') return `I’m ${INTERVIEWER} at ${job.company}. Quick sanity check—did anyone follow you here?`;
  const smallTalk = job.location === 'On-site' ? 'Find the place okay?' : 'How’s your week going?';
  return `Hey, I’m ${INTERVIEWER}. ${smallTalk}`;
}

module.exports = {
  QUESTIONS,
  PARTY_RUBRIC,
  RUBRIC,
  greeting,
  disruptionKind,
  warningLine,
  parseScore,
  practiceScore,
  scriptedQuestion,
};
