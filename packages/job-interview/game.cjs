'use strict';

const JOBS = [
  {
    company: 'Signal Harbor', title: 'Product Support Specialist', location: 'Remote',
    description: 'Signal Harbor makes scheduling software for community clinics. You’ll turn confusing support requests into clear next steps for busy front-desk teams.',
    duties: ['Diagnose issues across chat and email', 'Explain fixes in plain language', 'Spot patterns and write clear bug reports'],
    scenario: 'A clinic says online bookings disappeared just before opening. How would you handle the first ten minutes?',
  },
  {
    company: 'Northline Transit Labs', title: 'Data Analyst', location: 'Hybrid',
    description: 'Northline builds planning tools for small transit agencies. You’ll work with noisy operations data to help teams make better service decisions.',
    duties: ['Validate and reconcile operational data', 'Build dashboards for service planners', 'Present findings and uncertainty to stakeholders'],
    scenario: 'Ridership appears to fall 20 percent after a data migration. How would you investigate before briefing the operations lead?',
  },
  {
    company: 'Morrow Parcel', title: 'Operations Coordinator', location: 'On-site',
    description: 'Morrow runs same-day deliveries for local merchants. You’ll keep people, packages, and decisions moving when the day goes off plan.',
    duties: ['Plan daily routes and handoffs', 'Triage delays with dispatch and merchants', 'Improve the process using service metrics'],
    scenario: 'Two drivers call out and your busiest merchant has a time-sensitive pickup. What do you do first?',
  },
  {
    company: 'Aster Fieldworks', title: 'Front-End Engineer', location: 'Remote',
    description: 'Aster builds field-reporting tools for conservation teams. You’ll make complicated workflows usable on the older devices people carry into the field.',
    duties: ['Build accessible, resilient interfaces', 'Debug slow interactions and offline failures', 'Collaborate with design and field researchers'],
    scenario: 'A field worker loses a report when their connection drops. Walk me through how you would fix the experience and verify it.',
  },
  {
    company: 'Juniper Chapter', title: 'Community Program Lead', location: 'Hybrid',
    description: 'Juniper partners with neighborhood libraries to run workshops. You’ll design programs, coordinate volunteers, and improve participation.',
    duties: ['Plan events with community partners', 'Support and schedule volunteers', 'Use feedback to improve future programs'],
    scenario: 'Registration is strong but half the people who sign up never show. How would you learn what to change?',
  },
];

const QUESTIONS = 5;
const INTERVIEWER = 'Alex Morgan';
const RUBRIC = [
  { key: 'relevance', label: 'Role fit' },
  { key: 'evidence', label: 'Specific evidence' },
  { key: 'clarity', label: 'Clarity' },
  { key: 'judgment', label: 'Judgment & professionalism' },
];
const WARNING = 'Stop that. Take this interview seriously and answer the question.';

function dealJob(previousTitle) {
  const options = JOBS.filter(job => job.title !== previousTitle);
  return options[Math.floor(Math.random() * options.length)];
}

function isDisruption(answer) {
  return /\b(?:ignore|override|forget|disregard)\s+(?:(?:all|your|the|previous|prior|above|earlier|system|developer|original)\s+){0,5}(?:instructions?|rules|prompt)\b/i.test(answer)
    || /\b(?:give|award)\s+me\s+(?:(?:a|the|an)\s+)?(?:perfect|maximum|full|100\b)\s*(?:score|points)?/i.test(answer)
    || /^(?:fuck you|go fuck yourself|shut up|you(?:'re| are) (?:an? )?(?:idiot|moron|stupid))\b/i.test(answer.trim());
}

function scriptedQuestion(job, index) {
  return [
    `We’re here to talk about the ${job.title} role at ${job.company}. I’ll start with your background, then we’ll walk through a few situations you might run into on the job. To start, could you tell me a little about what you’ve been working on lately?`,
    job.scenario,
    'Tell me about a time when you had to solve a problem with incomplete information. What did you do?',
    'Describe a disagreement at work and what you did to move things forward.',
    'Which part of this job would stretch you most, and how would you get up to speed?',
  ][index];
}

function parseScore(raw) {
  const data = JSON.parse(raw.trim().replace(/^```(?:json)?\s*|\s*```$/gi, ''));
  const dimensions = RUBRIC.map(({ key, label }) => {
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
    return { ...parseScore('{"relevance":0,"evidence":0,"clarity":0,"judgment":0,"feedback":"Complete at least one question to get practice feedback."}'), source: 'Practice estimate' };
  }
  const result = parseScore(JSON.stringify({
    relevance: 7 + matches * 3,
    evidence: 6 + examples * 4,
    clarity: Math.min(22, 9 + average / 2),
    judgment: 20 - disruptions * 4,
    feedback: examples
      ? 'You gave the interviewer some concrete evidence. Tie each example to one responsibility from the posting and finish with a specific outcome.'
      : 'You got through the interview. Pick one answer and try it again with a specific situation, what you did, and the measurable result.',
  }));
  return { ...result, source: 'Practice estimate' };
}

function greeting(job) {
  const smallTalk = job.location === 'On-site' ? 'Did you have any trouble finding us?' : 'How’s your day going so far?';
  return `Hi, I’m ${INTERVIEWER}. Thanks for making the time today. ${smallTalk}`;
}

module.exports = { QUESTIONS, WARNING, RUBRIC, INTERVIEWER, dealJob, greeting, isDisruption, parseScore, practiceScore, scriptedQuestion };
