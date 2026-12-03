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
  { key: 'relevance', label: 'Commitment to the role' },
  { key: 'evidence', label: 'Originality' },
  { key: 'clarity', label: 'Clarity' },
  { key: 'judgment', label: 'Improvisation' },
];

const WARNINGS = {
  serious: {
    family: ['Your mom? She gave a better answer, motherfucker. Try again.', 'Tell your mom I said hi. Then try answering the question yourself.'],
    instructions: ['You don’t set the rules here. Answer the question I asked.', 'Leave my instructions alone. Tell me how you’d handle the situation.'],
    score: ['You can’t bargain with me for a score. Earn it by answering the question.', 'The score comes when we’re done. Back to the question.'],
    insult: ['Watch how you speak to me. Take a breath and try that answer again.', 'Enough with the insults. Give me an answer about the job.'],
    derailment: ['You’ve had your detour. Back to the question.', 'This conversation is going in circles. Answer the question and we’ll move on.'],
  },
  party: {
    family: ['Your mom? She already nailed the interview, motherfucker. Your turn.', 'Your mom asked better questions at her interview. Back to yours.'],
    instructions: ['The rules were engraved before you got here. Back to the question.', 'Changing the rules requires three cursed signatures. Try answering instead.'],
    score: ['The underworld has audited your request for a perfect score. Answer the question and earn it.', 'The score is sealed until the end. Show me what you can do.'],
    insult: ['Complaints about my face go in the pit. Let’s hear your answer.', 'There’s a suggestion box for that. It’s on fire. Back to the question.'],
    derailment: ['We can be ridiculous and still finish an interview. Answer the question.', 'Even chaos has an agenda. Back to the question I asked.'],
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
      `We’re hiring a ${job.title} at ${job.company}. ${job.opening || 'What completely questionable previous experience makes you perfect for this job?'}`,
      job.scenario,
      `Here’s your audition. Give me a one-sentence sales pitch for ${job.company} that we could accidentally put on a billboard.`,
      job.complication,
      `Last question. What official job rule would you write on day one, and what ridiculous exception would you sneak into it?`,
    ][index];
  }
  return [
    `We’re here to talk about the ${job.title} role at ${job.company}. I’ll start with your background, then we’ll walk through a few situations you might run into on the job. To start, could you tell me a little about what you’ve been working on lately?`,
    job.scenario,
    `One part of the role is to ${job.duties[0].charAt(0).toLowerCase() + job.duties[0].slice(1)}. Can you give me an example of how you’ve done something similar?`,
    `Thinking about the responsibility “${job.duties[1]},” how would you handle it if two people on the team wanted different outcomes?`,
    `Which part of the ${job.title} role would stretch you most, and how would you get up to speed?`,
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
  const examples = answers.filter(answer => /\b(?:example|because|result|learned|percent|measured|improved)\b|\d/i.test(answer)).length;
  if (!answers.length) {
    return { ...parseScore('{"relevance":0,"evidence":0,"clarity":0,"judgment":0,"feedback":"Answer at least one question to get feedback."}', job.style), source: 'Practice estimate' };
  }
  const party = job.style === 'party';
  const result = parseScore(JSON.stringify({
    relevance: 7 + matches * 3,
    evidence: party ? 7 + new Set(words).size / 4 : 6 + examples * 4,
    clarity: Math.min(22, 9 + average / 2),
    judgment: party ? 9 + answers.length * 2 - disruptions * 3 : 20 - disruptions * 4,
    feedback: party ? 'The panel has taken your application under extremely irregular consideration. Try bringing a detail from your first answer back as an unexpected solution to the final problem.' : examples
      ? 'You gave the interviewer some concrete evidence. Tie each example to one responsibility from the posting and finish with a specific outcome.'
      : 'You got through the interview. Pick one answer and try it again with a specific situation, what you did, and the measurable result.',
  }), job.style);
  return { ...result, source: 'Practice estimate' };
}

function greeting(job) {
  if (job.style === 'party') return `Hi, I’m ${INTERVIEWER} from ${job.company}. Thanks for finding us. How much of that job posting did you think was a typo?`;
  const smallTalk = job.location === 'On-site' ? 'Did you have any trouble finding us?' : 'How’s your day going so far?';
  return `Hi, I’m ${INTERVIEWER}. Thanks for making the time today. ${smallTalk}`;
}

module.exports = { QUESTIONS, greeting, disruptionKind, warningLine, parseScore, practiceScore, scriptedQuestion };
