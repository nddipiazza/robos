'use strict';

function role(title, company, location, description, duties, scenario, complication, opening) {
  return { title, company, location, description, duties, scenario, complication, opening };
}

const serious = {
  'Software & IT': [
    role('Front-End Engineer', 'Aster Fieldworks', 'Remote', 'Build accessible field-reporting tools for conservation crews using older devices.',
      ['Build accessible, resilient interfaces', 'Debug slow interactions and offline failures', 'Collaborate with design and field researchers'],
      'A field worker loses a report when their connection drops. How would you fix the experience and verify it?'),
    role('IT Support Technician', 'Pine District Library', 'On-site', 'Keep public computers and staff equipment working across a library network.',
      ['Triage help desk tickets', 'Set up staff accounts and workstations', 'Document fixes'],
      'Public computers can reach the web, but none can print. How would you narrow down the cause?'),
  ],
  'Data & Analytics': [
    role('Data Analyst', 'Northline Transit Labs', 'Hybrid', 'Turn noisy operations data into better service decisions for small transit agencies.',
      ['Validate and reconcile operational data', 'Build dashboards for service planners', 'Present findings and uncertainty'],
      'Ridership appears to fall 20 percent after a data migration. How would you investigate before briefing the operations lead?'),
    role('Business Intelligence Developer', 'Quarry Table', 'Remote', 'Build reporting tools for a chain of independent grocers.',
      ['Model inventory and sales data', 'Maintain dashboards and data definitions', 'Investigate reporting failures'],
      'Two dashboards show different sales totals for the same day. How would you resolve the discrepancy?'),
  ],
  'Accounting & Finance': [
    role('Staff Accountant', 'Linden Ledger', 'Hybrid', 'Manage monthly close tasks for a group of small manufacturers.',
      ['Reconcile balance sheet accounts', 'Prepare adjusting entries', 'Document close procedures'],
      'A large vendor invoice arrives after you close the month. How would you decide how to record it?'),
    role('Financial Analyst', 'Blue Fen Foods', 'Hybrid', 'Help a packaged-food business understand costs and plan expansion.',
      ['Maintain cash-flow forecasts', 'Explain budget variances', 'Model business scenarios'],
      'Revenue is on plan but operating cash is falling. How would you explain what is happening?'),
  ],
  'Administration & HR': [
    role('Administrative Coordinator', 'Bramble Partners', 'On-site', 'Run a busy consulting office’s calendar, records, and event logistics.',
      ['Coordinate shared calendars', 'Handle travel and vendor arrangements', 'Maintain office records'],
      'A client meeting and an internal review both need the same room and host. How would you resolve the conflict?'),
    role('Talent Acquisition Coordinator', 'Fernbridge Studio', 'Hybrid', 'Keep a design studio’s interview process organized and welcoming.',
      ['Schedule panel interviews', 'Communicate with candidates', 'Maintain accurate recruiting records'],
      'A candidate has already traveled when a panelist cancels. How would you handle the situation?'),
  ],
  'Customer Service': [
    role('Product Support Specialist', 'Signal Harbor', 'Remote', 'Turn confusing support requests into clear next steps for community clinics.',
      ['Diagnose issues across chat and email', 'Explain fixes in plain language', 'Spot patterns and write clear bug reports'],
      'A clinic says online bookings disappeared just before opening. How would you handle the first ten minutes?'),
    role('Customer Success Manager', 'Orchid Desk', 'Remote', 'Help small businesses get their teams up and running on a scheduling platform.',
      ['Plan client onboarding', 'Identify adoption problems', 'Coordinate account reviews'],
      'A customer says they plan to cancel even though their team uses the product every day. What would you ask first?'),
  ],
  'Healthcare': [
    role('Patient Services Coordinator', 'Meadowbend Clinic', 'On-site', 'Help a community clinic schedule visits and keep patient intake moving.',
      ['Verify appointment details', 'Coordinate referrals and follow-ups', 'Protect patient information'],
      'The clinic is running an hour behind and patients are frustrated. How would you communicate and prioritize?'),
    role('Medical Records Specialist', 'Oriole Health Network', 'Hybrid', 'Support timely access to complete, accurate clinic records.',
      ['Review incomplete records', 'Process authorized information requests', 'Correct filing discrepancies'],
      'Two records appear to describe the same patient but show different birth dates. What would you do before merging anything?'),
  ],
  'Education': [
    role('Instructional Designer', 'Harborline Learning', 'Remote', 'Build practical onboarding courses for teams moving to new software.',
      ['Interview subject matter experts', 'Design practice exercises', 'Measure learning outcomes'],
      'Learners pass the quiz but still make the same mistake on the job. What would you change in the training?'),
  ],
  'Arts': [],
  'Engineering & Manufacturing': [
    role('Mechanical Design Engineer', 'Summit Fixture Works', 'Hybrid', 'Design durable fixtures for small manufacturing lines.',
      ['Develop and review CAD designs', 'Test prototypes', 'Coordinate design changes with production'],
      'A prototype passes the load test but is difficult for technicians to assemble. How would you approach the redesign?'),
    role('Quality Technician', 'Mica Components', 'On-site', 'Help a components shop catch defects and prevent recurrence.',
      ['Inspect production samples', 'Track defects by batch', 'Support root-cause investigations'],
      'One shift reports a spike in failures while the other shift reports none. What would you check first?'),
  ],
  'Skilled Trades & Construction': [
    role('HVAC Service Technician', 'Cedar Air Services', 'On-site', 'Maintain and troubleshoot heating and cooling systems for small businesses.',
      ['Inspect equipment and document faults', 'Explain repair options to customers', 'Plan preventive maintenance'],
      'A system cools normally at opening but fails during the afternoon rush. How would you diagnose it safely?'),
    role('Construction Project Coordinator', 'Keystone Ridge Builders', 'On-site', 'Keep schedules, subcontractors, and material deliveries aligned on remodels.',
      ['Maintain schedules and change logs', 'Coordinate suppliers and subcontractors', 'Escalate site issues'],
      'A critical delivery slips by two days and other trades are already booked. How would you revise the plan?'),
  ],
  'Automotive': [
    role('Automotive Service Advisor', 'Maple Junction Auto', 'On-site', 'Work with technicians and customers at an independent repair shop.',
      ['Document customer symptoms', 'Explain estimates and options', 'Coordinate vehicle pickup'],
      'A customer says their original problem still occurs after a repair. How would you handle the conversation?'),
    role('Fleet Maintenance Coordinator', 'Seabrook Utility Fleet', 'On-site', 'Track inspections and service needs across a regional vehicle fleet.',
      ['Schedule vehicle maintenance', 'Track parts and downtime', 'Coordinate loaner vehicles'],
      'Three vehicles need immediate service and a fourth is due for inspection tomorrow. How would you assign replacements?'),
  ],
  'Retail & Sales': [
    role('Retail Store Manager', 'Moss Market', 'On-site', 'Run a neighborhood shop with seasonal demand and a small staff.',
      ['Plan staffing', 'Resolve customer issues', 'Review stock and sales trends'],
      'A promotion is doing well but the featured item has nearly sold out. What would you do today?'),
    role('Account Executive', 'Copperlake Supply', 'Hybrid', 'Sell operations software to small warehouse teams.',
      ['Qualify opportunities', 'Run product demonstrations', 'Manage proposals and follow-ups'],
      'A customer likes the product but says switching would disrupt their busiest season. How would you respond?'),
  ],
  'Marketing, Design & Media': [
    role('Marketing Campaign Coordinator', 'Wrenlight Music', 'Hybrid', 'Promote independent venues and measure which campaigns drive ticket sales.',
      ['Coordinate campaign launches', 'Review audience and conversion data', 'Run message tests'],
      'An ad gets plenty of clicks but few purchases. What would you investigate before spending more?'),
    role('UX Designer', 'Cove Collections', 'Remote', 'Make a digital gallery usable for visitors with different levels of technical experience.',
      ['Research user needs', 'Prototype and test interactions', 'Collaborate with engineering'],
      'Visitors abandon the search page even when it finds the right item. How would you learn why?'),
  ],
  'Hospitality & Food Service': [
    role('Restaurant Shift Lead', 'Elm & Amber Kitchen', 'On-site', 'Keep service moving at a busy neighborhood restaurant.',
      ['Coordinate front and back of house', 'Handle guest concerns', 'Train new staff'],
      'A table has been waiting fifty minutes and the kitchen missed one entrée. What do you do next?'),
    role('Hotel Front Desk Supervisor', 'Silverwharf Inn', 'On-site', 'Lead guest services and manage room assignments at an independent hotel.',
      ['Resolve booking issues', 'Coordinate room readiness', 'Coach desk staff'],
      'Two guests arrive to find their rooms were booked twice on a sold-out night. How would you help them?'),
  ],
  'Transportation & Logistics': [
    role('Operations Coordinator', 'Morrow Parcel', 'On-site', 'Keep drivers, packages, and merchants coordinated for same-day deliveries.',
      ['Plan daily routes and handoffs', 'Triage delays with dispatch and merchants', 'Improve service metrics'],
      'Two drivers call out and your busiest merchant has a time-sensitive pickup. What do you do first?'),
    role('Inventory Control Specialist', 'Pebble Cross Distribution', 'On-site', 'Keep stock counts accurate and orders moving in a distribution center.',
      ['Analyze stock discrepancies', 'Plan cycle counts', 'Coordinate with receiving and picking teams'],
      'A high-volume product shows 200 units in the system and 12 on the shelf. How would you investigate?'),
  ],
  'Public & Community Services': [
    role('Community Program Lead', 'Juniper Chapter', 'Hybrid', 'Organize workshops with neighborhood libraries and volunteer teams.',
      ['Plan events with community partners', 'Support and schedule volunteers', 'Use feedback to improve programs'],
      'Registration is strong but half the people who sign up never show. How would you learn what to change?'),
    role('Grants Coordinator', 'Riverside Arts Council', 'Hybrid', 'Support grant applications and reporting for community arts projects.',
      ['Review application requirements', 'Maintain reporting calendars', 'Explain requirements to applicants'],
      'A small organization misses a required form just before the deadline. How would you help while treating applicants fairly?'),
  ],
  'Science & Environment': [
    role('Environmental Field Technician', 'Hemlock Watershed Group', 'On-site', 'Collect water-quality data across a regional watershed.',
      ['Plan field sampling', 'Calibrate instruments', 'Track sample handling and results'],
      'A sensor produces results far outside the expected range at one site. How would you verify the reading in the field?'),
    role('Laboratory Research Assistant', 'Sparrow Materials Lab', 'On-site', 'Support experiments on biodegradable packaging.',
      ['Prepare samples', 'Maintain experiment records', 'Check results against controls'],
      'A control sample returns an unexpected result halfway through a run. How would you protect the integrity of the study?'),
  ],
  'Legal & Compliance': [
    role('Paralegal', 'Stillwater Legal Group', 'Hybrid', 'Help a small legal team organize evidence, records, and filing deadlines.',
      ['Maintain case files', 'Track deadlines', 'Review documents for completeness'],
      'You find two conflicting versions of a document that needs to be filed tomorrow. How would you determine which is correct?'),
    role('Compliance Coordinator', 'Birch Harbor Assurance', 'Hybrid', 'Help an insurance provider track internal controls and resolve audit findings.',
      ['Collect evidence for audits', 'Track corrective actions', 'Communicate policy changes'],
      'A manager says a required check wastes time and wants to skip it this month. How would you respond?'),
  ],
  'Agriculture & Animal Care': [
    role('Greenhouse Operations Assistant', 'Hearthsprig Growers', 'On-site', 'Support daily plant care and order preparation at a commercial greenhouse.',
      ['Monitor irrigation and plant health', 'Track growing conditions', 'Prepare orders for delivery'],
      'Seedlings in one section are wilting despite normal irrigation logs. What would you investigate first?'),
    role('Animal Shelter Coordinator', 'Marshlight Animal Haven', 'On-site', 'Manage intake schedules, adoption records, and volunteer handoffs.',
      ['Prioritize intake requests', 'Maintain accurate animal records', 'Coordinate volunteer shifts'],
      'You are almost at capacity when several new intake requests arrive. What information would help you prioritize?'),
  ],
  'Cleaning Services': [
    role('Commercial Cleaning Supervisor', 'Brightwell Building Care', 'On-site', 'Lead a commercial cleaning crew across offices and shared facilities.',
      ['Inspect finished work', 'Assign shifts and site coverage', 'Train staff on site-specific procedures'],
      'A client finds a high-traffic lobby untouched just before opening. How would you prioritize the recovery and prevent a repeat?'),
    role('Residential Housekeeping Specialist', 'Alder Home Services', 'On-site', 'Provide scheduled household cleaning for a mix of regular and new clients.',
      ['Agree on cleaning priorities', 'Follow client access and privacy preferences', 'Report supply and equipment issues'],
      'A new client is unhappy that a room you were told to skip was left untouched. How would you resolve the misunderstanding?'),
  ],
};

const party = {
  'Supernatural Services': [
    role('Haunted House Customer Support', 'Spookline', 'Hybrid', 'Help ghosts and guests resolve complaints about scare quality without violating the haunting warranty.',
      ['Triage unwanted apparitions', 'Explain possession exclusions', 'Upsell the premium creak package'],
      'A guest wants a refund because their ghost just sat there folding laundry. How do you handle the call?',
      'The ghost has posted a public response blaming the guest’s choice of detergent. What goes in your reply?'),
    role('Moonlight Werewolf Barber', 'Full Moon Fades', 'On-site', 'Run a barbershop where almost every customer needs a double appointment.',
      ['Price last-minute transformations', 'Maintain reinforced clippers', 'Offer fur-safe styling'],
      'A werewolf booked a trim and has grown a second full coat in the chair. How do you quote them?',
      'Your only spare clipper is shaped like a silver spoon. What do you tell the queue?'),
  ],
  'Animal Affairs': [
    role('Goose Labor Negotiator', 'Pondside Mediation', 'On-site', 'Keep the municipal geese from declaring the park their sovereign territory.',
      ['Negotiate bread allowances', 'Interpret synchronized honking', 'Write treaties that survive rain'],
      'The geese want the tennis courts every Tuesday and refuse to bargain indoors. What is your opening offer?',
      'The ducks are now asking for back pay in croutons. How do you keep both sides at the table?'),
    role('Cat Apology Coach', 'Purr Relations', 'Remote', 'Teach cats how to acknowledge the damage they caused while maintaining absolute eye contact.',
      ['Draft sincere-seeming apologies', 'Coach voluntary chair sharing', 'Track unresolved vase incidents'],
      'Your client knocked a vase off a shelf and says the shelf was asking for it. What do you put in their apology?',
      'Your client starts slowly pushing a second vase toward the edge during the apology. How do you improvise?'),
  ],
  'Food & Beverage Shenanigans': [
    role('Emergency Pizza Topping Diplomat', 'Slice Accord', 'On-site', 'Settle topping disputes at group dinners before everyone orders separately.',
      ['Draft half-and-half agreements', 'Defuse pineapple walkouts', 'Keep negotiations slice-neutral'],
      'One side demands pineapple and the other calls it a declaration of war. What deal do you offer?',
      'A third faction has appeared with a bowl of raisins. Pitch your emergency peace plan.'),
    role('Pudding Structural Engineer', 'JiggleWorks', 'Hybrid', 'Keep dessert bridges standing long enough for ribbon cutting.',
      ['Test spoon load limits', 'Design gelatin supports', 'Inspect custard foundations'],
      'The mayor wants to cross a pudding bridge that is visibly wobbling. What do you say?',
      'Someone just served the load-bearing corner with a dollop of cream. How do you manage the unveiling?'),
  ],
  'Space & Time': [
    role('UFO Valet', 'Orbital Park & Warp', 'On-site', 'Park spacecraft without blocking the wormhole or losing the keys inside another timeline.',
      ['Handle zero-gravity handoffs', 'Settle disputes over curb space-time', 'Return ships in the right century'],
      'A saucer will not stop levitating, and the pilot wants express parking. What is your plan?',
      'The same customer arrives from tomorrow with a parking ticket from yesterday. What do you tell them?'),
    role('Time Travel Lost and Found Clerk', 'Yesterday’s Tomorrow', 'On-site', 'Reunite travelers with objects they have not actually lost yet.',
      ['Log items by century', 'Verify ownership paradoxes', 'Label suspicious duplicates'],
      'A traveler says they will lose their wallet next week and wants it back now. What proof do you ask for?',
      'A second wallet appears with a note claiming the first wallet is a forgery. How do you proceed?'),
  ],
  'Public Nonsense': [
    role('Director of Public Bench Comfort', 'City of Sitwell', 'On-site', 'Keep municipal benches comfortable enough for lunch and awkward enough for meetings.',
      ['Test public seating angles', 'Respond to squeak reports', 'Negotiate with territorial pigeons'],
      'A bench has become so comfortable that nobody will get up. How do you solve the queue problem?',
      'A city council member is giving a speech from the bench and refuses to move. What is your announcement?'),
    role('Deputy Minister of Awkward Silences', 'Department of Pauses', 'Hybrid', 'Determine how long a silence may last before it must be filed as an incident.',
      ['Calibrate ceremonial pauses', 'Manage national elevator silence', 'Teach small-talk de-escalation'],
      'Two people in an elevator both say “you first” for six floors. What is your intervention?',
      'Your press conference has gone silent for a record twelve minutes. How do you spin it?'),
  ],
  'Arts': [
    role('Theme Park Villain Understudy', 'Grudge Gardens', 'On-site', 'Take over the park villain’s monologues between scheduled water breaks.',
      ['Rehearse menacing entrances', 'Recover from cape snags', 'Keep speeches on schedule'],
      'You make your entrance and find the audience applauding the cleaning crew. How do you win the room back?',
      'Your evil laugh won’t come out and the parade is waiting. What do you tell the crowd?'),
    role('Professional Applause Starter', 'Enthusiasm Cooperative', 'On-site', 'Get applause going at events where nobody is quite sure the presentation is over.',
      ['Spot real endings', 'Train a dependable second clapper', 'Recover from false starts'],
      'You started clapping during a dramatic mid-sentence pause. How do you save it?',
      'Your second clapper says the clap was intentional and wants credit. What is the public version of events?'),
  ],
  'Education': [],
  'Office Absurdity': [
    role('Spreadsheet Exorcist', 'Column Zero Consulting', 'Hybrid', 'Help office teams get their spreadsheets back after the formulas develop opinions.',
      ['Diagnose haunted formulas', 'Contain circular references', 'Negotiate with pivot tables'],
      'A spreadsheet has renamed every employee “Gary” and refuses to explain why. What do you do first?',
      'The pivot table has started scheduling meetings under your name. How do you make it stop?'),
    role('Chief Meeting Cancellation Officer', 'The Agenda Factory', 'Remote', 'Find a short message hiding inside every recurring meeting.',
      ['Decommission redundant meetings', 'Renegotiate calendar treaties', 'Recover afternoon focus time'],
      'You have a standing meeting about reducing standing meetings. What is your first move?',
      'Leadership scheduled an emergency meeting to discuss your success. What agenda do you send?'),
  ],
  'Cleaning Services': [
    role('Elderly Butthole Lint Cleaning Services', 'The Dignified Duster', 'On-site', 'Provide discreet rear-end lint removal with the solemnity normally reserved for restoring fine art.',
      ['Explain the service and get permission before beginning', 'Take every complaint about discomfort seriously', 'Defend clients’ dignity and their right to stop the service'],
      'A client is worried your Deluxe Lint Duster might hurt. How do you reassure them, and what would make you stop?',
      'Our brochure promises a bill of rights for elderly buttholes. What is the first right you would put on it, and how would you uphold it?',
      'Have you ever cleaned your own butt? Did you enjoy the work enough to make a career out of it?'),
    role('Luxury Belly Button Detailer', 'Naval Detail', 'On-site', 'Provide boutique belly button detailing to customers who insist their lint has sentimental value.',
      ['Explain what a detail includes', 'Honor sentimental lint requests', 'Document disputed before-and-after results'],
      'A customer wants their lint removed but preserved in the original arrangement. What do you propose?',
      'Your manager insists lint has provenance. Can you explain the chain of custody to a skeptical customer?'),
  ],
  'Mythical Trades': [
    role('Dragon Fire Safety Inspector', 'Ember County Works', 'On-site', 'Inspect dragon-owned businesses for compliant levels of accidental flambé.',
      ['Review chimney permits', 'Schedule supervised flame demonstrations', 'Explain smoke alarms to irritated dragons'],
      'A dragon insists that breathing fire indoors is just “opening a window with enthusiasm.” How do you respond?',
      'The inspector clipboard is now a pile of ashes. Can you give your report from memory?'),
    role('Castle Drawbridge Concierge', 'Moat & Welcome', 'On-site', 'Keep castle arrivals moving while the drawbridge staff deals with trolls, knights, and tour groups.',
      ['Schedule drawbridge openings', 'Explain the moat policy', 'Handle competing royal reservations'],
      'A troll demands the drawbridge be lowered during a royal photo. What do you tell the impatient guests?',
      'The knight at the front of the line left his reservation in his other suit of armor. How do you settle it?'),
  ],
};

const specialties = {
  serious: {
    Education: {
      'K–12': [
        role('Elementary School Teacher', 'Riverstep Academy', 'On-site', 'Teach a fourth-grade class with a wide range of reading levels.',
          ['Adapt lessons for different learners', 'Assess student understanding', 'Communicate with families'],
          'Half the class has mastered a topic while the other half is falling behind. How would you plan tomorrow’s lesson?'),
      ],
      College: [
        role('Academic Advisor', 'Westmere College', 'On-site', 'Help college students plan courses and reach graduation.',
          ['Review progress toward a degree', 'Explain academic policies', 'Connect students with campus resources'],
          'A student finds out a prerequisite may delay graduation. What would you review first, and how would you explain their options?'),
      ],
    },
    Arts: {
      Music: [
        role('Live Sound Technician', 'Camber Hall', 'On-site', 'Set up and mix performances at an independent music venue.',
          ['Run sound checks', 'Coordinate with visiting musicians', 'Resolve equipment faults during shows'],
          'The headline singer can’t hear their monitor and the show has already started. How would you diagnose it without disrupting the set?'),
      ],
      Movies: [
        role('Film Production Coordinator', 'Ternlight Pictures', 'On-site', 'Coordinate locations, schedules, and paperwork for an independent film.',
          ['Build call sheets', 'Communicate schedule changes', 'Coordinate with location managers'],
          'A location cancels a morning shoot at short notice. How do you reorganize the day and communicate the new plan?'),
      ],
    },
  },
  party: {
    Education: {
      'K–12': [
        role('Children’s Fart Instructor', 'West Bottom Elementary', 'On-site', 'Teach a classroom of young scholars when a fart is funny, when it is disruptive, and who gets to deny it.',
          ['Write the inaugural gas etiquette syllabus', 'Run the quietest practical exam in school history', 'De-escalate blame during group work'],
          'Someone produces a perfect squeaker during a spelling bee. How do you handle the room without accusing the wrong kid?',
          'The principal wants a measurable learning objective for “pull my finger.” What do you put in the lesson plan?',
          'What experience do you have turning an accidental fart into a teachable moment?'),
      ],
      College: [
        role('Adjunct Professor of Procrastination', 'Better Late College', 'Hybrid', 'Teach students to put off their assignments with increasing methodological rigor.',
          ['Post an eventually accurate syllabus', 'Grade excuses using peer review', 'Maintain generous but incomprehensible office hours'],
          'Your only punctual student has turned in the final weeks early. What grade do they get?',
          'The dean wants proof the course is behind schedule. How do you deliver it by Friday?',
          'How late do you think you should have been for this interview?'),
      ],
    },
    Arts: {
      Music: [
        role('Professional Funeral Bagpipe Player', 'Last Note Bagpiping', 'On-site', 'Provide a dignified farewell with an instrument nobody can subtly turn down.',
          ['Read the room before choosing a march', 'Coordinate entrances with the officiant', 'Manage unsolicited requests for party songs'],
          'A family member requests a dance remix in the middle of a quiet service. What do you do?',
          'Your bagpipes squeal at the most solemn moment. How do you recover without turning it into an encore?',
          'Tell me about a time you made an occasion more dignified by getting dramatically louder.'),
      ],
      Movies: [
        role('Diarrhea Commercial Filmmaker', 'Sudden Cut Studios', 'On-site', 'Direct a national commercial that communicates urgency without showing a single regrettable detail.',
          ['Storyboard tasteful bathroom urgency', 'Direct uncomfortable close-ups', 'Get legal approval for sound effects'],
          'The client wants audiences to recognize the problem in three seconds, with the bathroom door closed. What do you put on screen?',
          'Your sound designer brought a trombone and refuses to explain. How do you direct the next take?',
          'Pitch me your opening shot for a diarrhea commercial where the actor is desperately pretending everything is fine.'),
      ],
    },
  },
};

function slug(value) {
  return value.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/-$/, '');
}

const catalog = Object.fromEntries(Object.entries({ serious, party }).map(([style, categories]) => [
  style, Object.entries(categories).map(([name, jobs]) => {
    const prepare = job => ({ ...job, id: slug(job.title), style, category: name });
    const groups = Object.entries(specialties[style][name] || {}).map(([specialty, entries]) => ({
      id: slug(specialty), name: specialty, jobs: entries.map(prepare),
    }));
    return { id: slug(name), name, jobs: [...jobs.map(prepare), ...groups.flatMap(group => group.jobs)], groups };
  }),
]));

function findCategory(style, categoryId, specialtyId) {
  if (style !== 'serious' && style !== 'party') return undefined;
  const category = catalog[style].find(entry => entry.id === categoryId);
  if (!category || !specialtyId) return category;
  const group = category.groups.find(entry => entry.id === specialtyId);
  return group && { ...category, specialty: group.name, jobs: group.jobs };
}

const categories = Object.fromEntries(Object.entries(catalog).map(([style, entries]) => [
  style, entries.map(({ id, name, groups }) => ({
    id, name, specialties: groups.map(group => ({ id: group.id, name: group.name })),
  })),
]));

module.exports = { categories, findCategory };
