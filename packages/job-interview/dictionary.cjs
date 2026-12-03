'use strict';

// Spoken-English interview phrasebook, anti-cliché rules, human question bank,
// and randomized Party / Serious experience archetypes so no two rounds play alike.

const BANNED_PHRASES = [
  'i appreciate you making the time',
  'thanks for making the time today',
  'today we will discuss',
  "today we'll discuss",
  'walk through a few realistic',
  'is great training for',
  'to start us off',
  "let's jump right into",
  "let's dive right in",
  'synergy',
  'wear many hats',
  'fast-paced environment',
  'accidentally put on a billboard',
  'back pay in croutons',
  'whimsical',
  'chaos gremlin',
];

const SPOKEN_LEXICON = {
  serious: {
    backchannels: [
      'Fair enough.',
      'Gotcha.',
      'Makes sense.',
      'Right, been there.',
      'Good call.',
      'Solid.',
      'Interesting.',
      'Noted.',
    ],
    pivots: [
      'Real talk:',
      'Skip the polished version—',
      'Be honest with me:',
      'Quick gut check:',
      'Switch gears—',
      'Walk me through it:',
      'Short version:',
    ],
  },
  party: {
    backchannels: [
      'Bold.',
      'Huh. Concerning.',
      'Writing that down.',
      'Brave answer.',
      'Sure you did.',
      'Red flag, moving on.',
      'Wait—seriously?',
      'Do not repeat that to legal.',
      'Weirdly respectable.',
      'Okay, yikes.',
    ],
    pivots: [
      'Yes or no:',
      'Ten words or less:',
      'Don’t overthink it:',
      'Off the record:',
      'Look me in the eye:',
      'Quick—no lying:',
      'Hypothetically, not legally:',
      'Pick one right now:',
    ],
  },
};

const HUMAN_SERIOUS_MOVES = [
  {
    id: 'dropped-ball',
    angle: 'Ask about a real mistake they owned ("Tell me about a time you dropped the ball—what happened?").',
  },
  {
    id: 'day-one',
    angle: 'Ask the concrete first thing they would check or fix on Monday morning in this role.',
  },
  {
    id: 'pushback',
    angle: 'Ask about pushing back when a boss, client, or teammate wanted the wrong thing.',
  },
  {
    id: 'goalposts',
    angle: 'Ask how they reacted when priorities or requirements changed halfway through the work.',
  },
  {
    id: 'six-months',
    angle: 'Curveball: "If this job went sideways six months in, what probably went wrong?"',
  },
  {
    id: 'bad-news',
    angle: 'Ask about the last time they had to deliver bad news without sugarcoating it.',
  },
  {
    id: 'tradeoff',
    angle: 'Force a real job tradeoff (speed vs. accuracy, policy vs. angry customer) tied to one duty.',
  },
  {
    id: 'followup-drill',
    angle: 'Pick one concrete detail from their last answer and ask what actually made it hard.',
  },
];

const SERIOUS_PERSONAS = [
  {
    id: 'direct-lead',
    stageLabel: 'Alex · Team Lead',
    tone: 'Direct, grounded team lead who hates resume buzzwords and talks like a normal coworker.',
    openings: [
      job => `Hey, I’m Alex at ${job.company}. How’s your week treating you?`,
      job => `Hi, I’m Alex. Glad we connected—ready to jump straight into the ${job.title} role?`,
    ],
  },
  {
    id: 'candid-founder',
    stageLabel: 'Alex · Founder',
    tone: 'Candid small-company founder—warm, fast-moving, cares about judgment over pedigree.',
    skipWarmup: true,
    openings: [
      job => `Hey, I’m Alex—let’s skip the stiff HR intro. What got you interested in ${job.company}?`,
      job => `I’m Alex. Skip the resume summary—what’s the main thing you’ve been working on lately?`,
    ],
  },
  {
    id: 'skeptical-ops',
    stageLabel: 'Alex · Ops Director',
    tone: 'Pragmatic, slightly skeptical operations manager who respects short, honest answers.',
    openings: [
      () => 'Morning—I’m Alex. Busy day on our end, how’s yours going?',
      job => `Hi, I’m Alex from ${job.company}. Did you get a chance to read the posting, or winging it?`,
    ],
  },
];

const PARTY_ARCHETYPES = [
  {
    id: 'craigslist-boss',
    stageLabel: 'Alex · Sketchy Boss',
    tone: 'Sketchy Craigslist boss interviewing from a folding chair. Cash-adjacent energy, suspiciously practical questions, deadpan.',
    openings: [
      () => 'Door’s shut, grab the folding chair. First off—did anyone follow you here?',
      job => `Welcome to ${job.company}. Quick question before we start: how fast can you run in dress shoes?`,
    ],
  },
  {
    id: 'crisis-mode',
    stageLabel: 'Alex · Crisis Mode',
    tone: 'Panicking manager in the middle of an active workplace disaster. The last hire quit ten minutes ago; needs answers NOW.',
    skipWarmup: true,
    openings: [
      job => `Skip the handshake—our last ${job.title} just sprinted to their car. ${job.opening || job.scenario}`,
      job => `Don’t sit yet, everything’s on fire. Can you start in four minutes, and ${lowerFirst(job.opening || job.scenario)}`,
    ],
  },
  {
    id: 'hostile-roaster',
    stageLabel: 'Alex · Unimpressed',
    tone: 'Between Two Ferns style dry, unimpressed interviewer. Deadpan one-liners, treats your application like a dare.',
    openings: [
      () => 'I’m Alex. I read your application twice and it didn’t get better. Did you lose a bet?',
      job => `So you want to be our ${job.title}. Honest question: are we your backup plan’s backup plan?`,
    ],
  },
  {
    id: 'legal-fixer',
    stageLabel: 'Alex · Damage Control',
    tone: 'Nathan For You style hyper-literal corporate fixer. Ice-cold, polite, treats utterly insane liabilities like routine paperwork.',
    openings: [
      () => 'For the tape, I’m Alex. Before we proceed, are you currently wearing a hidden microphone?',
      () => 'Hi, I’m Alex from legal containment. On a scale of one to ten, how comfortable are you with NDAs?',
    ],
  },
  {
    id: 'cult-founder',
    stageLabel: 'Alex · Visionary CEO',
    tone: 'Unhinged startup founder who treats this ridiculous job like curing mortality. Intense eye contact, dramatic gut-checks.',
    skipWarmup: true,
    openings: [
      job => `Forget small talk—at ${job.company}, this isn’t a job, it’s a calling. ${job.opening || job.scenario}`,
      job => `Look at me. Anybody can be a ${job.title}—why are you the chosen one?`,
    ],
  },
  {
    id: 'burnt-out-vet',
    stageLabel: 'Alex · Checked Out',
    tone: 'Exhausted lifetimer two days from quitting. Brutally candid about how weird this workplace is; checks if you are a snitch.',
    openings: [
      () => 'Shut the door. Before I ask anything: you’re not a cop or corporate undercover, right?',
      job => `I’ve survived ${job.company} for six years. Give me one reason you won’t quit by lunch.`,
    ],
  },
  {
    id: 'zero-boundaries',
    stageLabel: 'Alex · Oversharer',
    tone: 'Awkward zero-boundaries interviewer (Chicken Shop Date energy). Weirdly personal tangents, flat delivery, sudden pivots.',
    openings: [
      () => 'Hi, I’m Alex—my therapist said I need better boundaries today. Anyway, what’s your worst trait?',
      () => 'You walked in with strong middle-child energy. Am I warm, or are you an only child?',
    ],
  },
  {
    id: 'interrogator',
    stageLabel: 'Alex · Internal Affairs',
    tone: 'Paranoid investigator treating the job interview like an alibi check for a bizarre workplace incident.',
    skipWarmup: true,
    openings: [
      job => `Sit down. Don’t touch the desk. ${job.opening || job.scenario}`,
      job => `Let’s skip pleasantries—we both know why ${job.company} has an opening. ${job.opening || job.scenario}`,
    ],
  },
];

const PARTY_MOVES = [
  'SNAP YES/NO TRAP: Ask a blunt "Yes or no—" moral or workplace trap about this job, plus "and why?"',
  'ONE-LINE ROLEPLAY: Play an angry customer, weird boss, or inspector RIGHT NOW in quotes and tell them to answer in character.',
  'CALLBACK AMBUSH: Grab ONE specific word or claim from their last answer and twist it into an immediate workplace problem.',
  'EITHER/OR DILEMMA: Force them to pick between two terrible, funny options specific to this job.',
  'COVER-UP ALIBI: Something just went horribly wrong on shift—ask what excuse they give in five seconds.',
  'SUSPICIOUS RESUME CHECK: Accuse them of a weirdly specific past incident and ask them to explain themselves.',
  'WEIRD PERK / DEALBREAKER: Offer terrible pay or a bizarre workplace rule and ask their counter-demand.',
  'TEN-SECOND EMERGENCY: Drop a grounded, deadpan crisis from the job duties—ask "What’s your first move?"',
];

const PARTY_POSTING_ANGLES = [
  'a sketchy local business with a suspiciously specific rulebook',
  'an ultra-serious luxury or VIP service for an embarrassing human problem',
  'a chaotic night-shift or municipal job dealing with stubborn weirdos',
  'a corporate damage-control role covering up recurring disasters',
  'an underpaid specialist hired by rich eccentrics with zero common sense',
  'a deadpan safety, inspection, or etiquette job nobody admits exists',
];

function lowerFirst(text = '') {
  if (!text) return '';
  return text.charAt(0).toLowerCase() + text.slice(1);
}

function shuffle(items, random = Math.random) {
  const copy = [...items];
  for (let i = copy.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy;
}

function pick(items, random = Math.random) {
  return items[Math.floor(random() * items.length)];
}

function drawExperience(job, random = Math.random) {
  const isParty = job.style === 'party';
  if (isParty) {
    const archetype = pick(PARTY_ARCHETYPES, random);
    const openingFn = pick(archetype.openings, random);
    const moves = shuffle(PARTY_MOVES, random);
    const backchannels = shuffle(SPOKEN_LEXICON.party.backchannels, random);
    const pivots = shuffle(SPOKEN_LEXICON.party.pivots, random);
    return {
      style: 'party',
      id: archetype.id,
      stageLabel: archetype.stageLabel,
      tone: archetype.tone,
      skipWarmup: Boolean(archetype.skipWarmup),
      openingLine: openingFn(job),
      moves,
      backchannels,
      pivots,
    };
  }
  const persona = pick(SERIOUS_PERSONAS, random);
  const openingFn = pick(persona.openings, random);
  const moves = shuffle(HUMAN_SERIOUS_MOVES, random).map(item => item.angle);
  const backchannels = shuffle(SPOKEN_LEXICON.serious.backchannels, random);
  const pivots = shuffle(SPOKEN_LEXICON.serious.pivots, random);
  return {
    style: 'serious',
    id: persona.id,
    stageLabel: persona.stageLabel,
    tone: persona.tone,
    skipWarmup: Boolean(persona.skipWarmup),
    openingLine: openingFn(job),
    moves,
    backchannels,
    pivots,
  };
}

function splitSentences(text) {
  const clean = (text || '').replace(/\s+/g, ' ').trim();
  if (!clean) return [];
  return clean.match(/[^.!?]+[.!?]+["”']?|[^.!?]+$/g)?.map(s => s.trim()).filter(Boolean) || [clean];
}

function compactTurn(raw, style = 'serious') {
  const text = (raw || '').replace(/\s+/g, ' ').trim();
  if (!text) return text;
  const maxWords = style === 'party' ? 26 : 34;
  if (text.split(/\s+/).length <= maxWords) return text;
  const parts = splitSentences(text);

  // Preserve the setup sentence immediately preceding the question rather than generic throat-clearing at index 0.
  const questionIdx = parts.findLastIndex(part => part.includes('?'));
  const targetIdx = questionIdx >= 0 ? questionIdx : parts.length - 1;
  const question = parts[targetIdx];
  const setup = targetIdx > 0 ? parts[targetIdx - 1] : '';
  if (!setup) return trimWords(question, maxWords);

  const combined = `${setup} ${question}`;
  if (combined.split(/\s+/).length <= maxWords) return combined;
  return trimWords(question, maxWords);
}

function trimWords(sentence, maxWords) {
  const words = sentence.split(/\s+/);
  if (words.length <= maxWords) return sentence;
  // If there's a comma/dash clause preamble before the core question, drop the preamble first.
  const qClause = sentence.split(/[—:;]\s+/);
  if (qClause.length > 1 && qClause.at(-1).includes('?') && qClause.at(-1).split(/\s+/).length <= maxWords) {
    const tail = qClause.at(-1).trim();
    return tail.charAt(0).toUpperCase() + tail.slice(1);
  }
  const sliced = words.slice(0, maxWords).join(' ').replace(/[,;:-]+$/, '');
  return sentence.includes('?') && !sliced.endsWith('?') ? `${sliced}?` : sliced;
}

module.exports = {
  BANNED_PHRASES,
  SPOKEN_LEXICON,
  PARTY_ARCHETYPES,
  PARTY_MOVES,
  PARTY_POSTING_ANGLES,
  HUMAN_SERIOUS_MOVES,
  SERIOUS_PERSONAS,
  drawExperience,
  compactTurn,
  pick,
};
