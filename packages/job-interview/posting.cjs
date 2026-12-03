'use strict';

const { randomUUID } = require('node:crypto');
const { BANNED_PHRASES, PARTY_POSTING_ANGLES, pick } = require('./dictionary.cjs');

function postingPrompt(style, category, recentTitles, seed) {
  const party = style === 'party';
  const angle = party ? pick(PARTY_POSTING_ANGLES) : '';
  const flavor = party
    ? `Funny Party mode. Invent a grounded, absurdly specific job in this category framed as ${angle}. Think deadpan Craigslist ad, shady local business, VIP rich-person problem, or awkward human service—NOT corny AI fairy-tale whimsy. Bodily, blunt, or cheeky humor is welcome.`
    : 'Serious mode. Invent a believable real-world job in this category with a realistic employer and concrete day-to-day work. No corporate buzzwords.';
  const example = party && category.id === 'cleaning-services'
    ? 'Comedic benchmark for Cleaning Services: elderly butthole lint cleaning, with deadpan questions about whether they have cleaned their own butt, avoiding hurting a client, and an elderly butthole bill of rights. Invent a fresh job with that level of blunt deadpan specificity.'
    : '';
  return [
    'Application action: write a fictional job posting for an interview game. Return JSON only.',
    flavor,
    `Job category: ${category.name}${category.specialty ? ` → ${category.specialty}` : ''}.`,
    `Reference titles (do NOT reuse): ${category.jobs.map(job => job.title).join(' / ')}.`,
    example,
    `Avoid recent titles/premises: ${JSON.stringify(recentTitles)}. Seed: ${seed}.`,
    `Never use cheesy AI clichés (${BANNED_PHRASES.slice(-6).join(', ')}).`,
    'STRICT BREVITY FOR HUMAN READABILITY:',
    '- description: ONE crisp sentence under 18 words.',
    '- duties: array of 3 punchy bullets, 3 to 7 words each.',
    '- scenario: ONE short, blunt interview question under 16 words.',
    party
      ? '- opening and complication: ONE short, funny interview question each, under 16 words.'
      : '',
    'Return JSON with strings title, company, location, description, scenario, duties (3 strings)' +
      (party ? ', opening, complication.' : '.'),
  ].filter(Boolean).join('\n');
}

function parsePosting(raw, style, category) {
  const value = JSON.parse(raw.trim().replace(/^```(?:json)?\s*|\s*```$/gi, ''));
  function field(text, name, limit) {
    if (typeof text !== 'string' || !text.trim() || text.trim().length > limit) {
      throw new Error(`The generated posting has an invalid ${name}.`);
    }
    return text.trim();
  }
  if (!value || !Array.isArray(value.duties) || value.duties.length < 2 || value.duties.length > 4) {
    throw new Error('The generated posting needs two to four responsibilities.');
  }
  const job = {
    id: randomUUID(),
    style,
    category: category.name,
    specialty: category.specialty,
    title: field(value.title, 'title', 95),
    company: field(value.company, 'employer', 100),
    location: field(value.location, 'location', 75),
    description: field(value.description, 'description', 260),
    duties: value.duties.map(duty => field(duty, 'responsibility', 110)),
    scenario: field(value.scenario, 'scenario', 220),
  };
  if (style === 'party') {
    job.opening = field(value.opening, 'opening question', 200);
    job.complication = field(value.complication, 'complication', 220);
  }
  return job;
}

async function generatePosting({ style, category, recentTitles, ask }) {
  const known = new Set(recentTitles.map(title => title.toLowerCase()));
  for (let attempt = 0; attempt < 2; attempt++) {
    const raw = await ask(postingPrompt(style, category, recentTitles, randomUUID().slice(0, 8)));
    const job = parsePosting(raw, style, category);
    if (!known.has(job.title.toLowerCase())) return job;
  }
  throw new Error('Antigravity repeated a recent posting. Generate another job to try again.');
}

function practicePosting(category, previousTitle) {
  const options = category.jobs.filter(job => job.title !== previousTitle);
  const available = options.length ? options : category.jobs;
  return { ...available[Math.floor(Math.random() * available.length)], id: randomUUID(), specialty: category.specialty };
}

module.exports = { generatePosting, practicePosting };
