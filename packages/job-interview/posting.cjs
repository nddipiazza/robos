'use strict';

const { randomUUID } = require('node:crypto');

function postingPrompt(style, category, recentTitles, seed) {
  const party = style === 'party';
  const flavor = party
    ? 'Funny Party mode. Invent an absurdly specific, genuinely funny job that falls under the chosen category. Write the posting as if an unflappable hiring manager takes it completely seriously. Put jokes into the actual duties and on-the-job dilemmas. Include a deadpan first interview question and a second workplace complication with a different comic angle. Bodily or cheeky humor is welcome when it fits.'
    : 'Serious mode. Invent a plausible real-world job in the chosen category, a credible fictional employer, and practical responsibilities. Include a scenario that tests judgment specific to this role.';
  const example = party && category.id === 'cleaning-services'
    ? 'Here is the intended comedic range for Cleaning Services: elderly butthole lint cleaning, with questions about whether the candidate has cleaned their own butt and liked it, how they would avoid hurting a client, and whether elderly buttholes have rights. Use this as inspiration for original jobs and jokes. The target of the joke is the absurd service and its deadpan professionalism.'
    : '';
  return [
    'Application action: write a fictional job posting for an interview game. Return the posting only, with no greeting or interview dialogue outside the JSON.',
    flavor,
    `Job category: ${category.name}${category.specialty ? ` → ${category.specialty}` : ''}.`,
    `Examples of the category: ${category.jobs.map(job => job.title).join(' / ')}. Invent a fresh job instead of using an example title.`,
    example,
    `Avoid repeating recent job titles or premises: ${JSON.stringify(recentTitles)}. Use variation seed ${seed} to choose a distinct specialty or workplace.`,
    'Return a JSON object with strings title, company, location, description, scenario, and an array duties of three short strings. The scenario must be a question.',
    party ? 'Also include opening and complication as short, funny interview questions. Treat both as part of the fictional premise.' : '',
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
    description: field(value.description, 'description', 450),
    duties: value.duties.map(duty => field(duty, 'responsibility', 140)),
    scenario: field(value.scenario, 'scenario', 270),
  };
  if (style === 'party') {
    job.opening = field(value.opening, 'opening question', 245);
    job.complication = field(value.complication, 'complication', 270);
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
