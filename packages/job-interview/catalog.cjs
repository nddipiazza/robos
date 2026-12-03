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
    role('Craigslist Basement Exorcist', 'Flat-Rate Banishings', 'Cash Only', 'Clear haunted rentals before the security deposit walkthrough at noon.',
      ['Evict squatters from the astral plane', 'Paint over bleeding drywall', 'Never mention the crawlspace'],
      'The demon offers you fifty bucks to blame the radiator. Do you take it?',
      'The landlord wants the ghost on the lease as a cosigner. How do you pitch it?'),
    role('Graveyard Shift Cryptid Bouncer', 'Pine Barrens Lounge', 'Night Shift', 'Check IDs at a dive bar where half the regulars walk in on hooves.',
      ['Spot fake Bigfoot IDs', 'Break up mothman parking fights', 'Hose down the patio before sunrise'],
      'A guy in a trenchcoat is clearly three raccoons. Do you let him in?',
      'Health inspector asks about the claw marks on the fryer. What’s your lie?'),
  ],
  'Animal Affairs': [
    role('HOA Aggressive Raccoon Mediator', 'Oakridge Estates', 'On-site', 'Stop trash-night turf wars without getting sued by residents or bitten.',
      ['Secure overturned bins', 'Calm down screaming neighbors', 'Barter with alpha raccoons'],
      'An eight-pound raccoon is holding a car key hostage. What’s your move?',
      'The HOA president demands you issue citations to wildlife. What do you tell her?'),
    role('Divorce Court Pet Custody Bailiff', 'Split Leash Services', 'On-site', 'Supervise dramatic golden-retriever handoffs in neutral Chili’s parking lots.',
      ['Enforce five-minute goodbyes', 'Block passive-aggressive baby talk', 'Verify chew-toy inventory'],
      'Both exes call the dog at once to prove who it loves more. Do you step in?',
      'Someone tries to swap in a slightly different beagle. How fast do you catch it?'),
  ],
  'Food & Beverage Shenanigans': [
    role('Buffet Crab-Leg Peacekeeper', 'Captain Barnaby’s All-You-Can-Eat', 'Weekends', 'Keep grown adults from fistfighting over the fresh steamer tray at 5:15 PM.',
      ['Enforce plate limits', 'Spot purse-stuffing', 'Cut off belligerent regulars'],
      'Two uncles grab the same king crab cluster and lock eyes. What do you say?',
      'A regular lined her tote bag with Ziplocs. How do you kick her out quietly?'),
    role('Gas Station Sushi Hype Man', 'Pump & Roll #14', 'Night Shift', 'Convince sober commuters that warm Spicy Tuna next to wiper fluid is safe.',
      ['Rotate questionable trays', 'Project reckless confidence', 'Deflect health questions'],
      'A trucker asks how Tuesday’s shrimp looks on Friday. Look him in the eye—what do you say?',
      'Your boss says eat one on camera for TikTok. What’s your price?'),
  ],
  'Space & Time': [
    role('Area 51 NDA Enforcer', 'Desert Contractors LLC', 'Classified', 'Talk chatty warehouse temps out of posting blurry saucer selfies.',
      ['Confiscate phones gently', 'Invent weather-balloon cover stories', 'Run exit polygraphs'],
      'An intern live-streamed an alien smoking by the dumpster. First ten seconds—go.',
      'Your mom asks what your company actually makes. What’s your cover story?'),
    role('Time-Machine Rental Damage Inspector', 'Chronoertz Rent-A-Pod', 'On-site', 'Charge customers extra when their pod comes back covered in dinosaur mud.',
      ['Check mileage across centuries', 'Fine butterfly-effect violations', 'Vacuum colonial dust'],
      'A guy swears the spear dent was already there in 1998. Do you waive the fee?',
      'Someone left a baby mammoth in the trunk. Who do you call first?'),
  ],
  'Public Nonsense': [
    role('DMV Line Vibe Suppressor', 'County Annex B', 'On-site', 'Ensure nobody in Waiting Area C experiences hope before their number is called.',
      ['Announce printer jams loudly', 'Guard the good pens', 'Send people to Window 4'],
      'A guy at the front is smiling and has every form filled out right. Now what?',
      'Someone starts clapping when #84 gets called. How do you shut that down?'),
    role('Wedding Open-Bar Uncle Wrangler', 'Vow & Tackle', 'Weekends', 'Intercept drunk relatives three steps before they grab a live microphone.',
      ['Cut off Uncle Terry', 'Fake DJ mic malfunctions', 'Steer fistfights outside'],
      'The bride’s ex just stood up tapping his champagne glass. You have four seconds—go.',
      'Groom’s dad offers you a hundred bucks for the mic. What’s your move?'),
  ],
  'Arts': [
    role('Reality TV Drama Instigator', 'Hot Tub Productions', 'On-site', 'Whisper messy rumors off-camera whenever contestants start getting along.',
      ['Plant suspicious text screenshots', 'Hide one suitcase', 'Keep confessionals spicy'],
      'Everyone in the house is getting along and reading books. How do you ruin tonight?',
      'Two contestants realize you started the rumor. How do you talk your way out?'),
    role('True-Crime Podcast Reenactment Grunt', 'Grimly Audio', 'On-site', 'Perform dramatic flashlight walks and muffled gasps for zero-budget docs.',
      ['Sprint dramatically in hoodies', 'Spill coffee in slow motion', 'Look suspicious in silhouette'],
      'Director says "walk like you definitely hid the money." Show me in words.',
      'Neighbors call 911 on your fourth fake scream. What do you tell the cop?'),
  ],
  'Education': [],
  'Office Absurdity': [
    role('Professional Firing Squad Stand-In', 'Soft Landing HR', 'Remote', 'Join Zoom calls for cowardly CEOs and break the bad news in ninety seconds.',
      ['Deliver layoffs deadpan', 'Disable screen-sharing fast', 'Survive awkward silences'],
      'The guy you’re firing asks if this is a prank. What do you say?',
      'Turns out the CEO sent you the wrong Zoom link—you just fired a client. Next move?'),
    role('Executive Ego Translator', 'Yes-Man Staffing', 'Hybrid', 'Turn a billionaire founder’s 2 AM voice memos into tasks normal humans understand.',
      ['Nod seriously at terrible ideas', 'Quietly delete illegal directives', 'Blame staging servers'],
      'The CEO wants the app to "feel wetter." What do you tell engineering?',
      'He asks why nobody laughed at his all-hands joke. Be honest or lie?'),
  ],
  'Cleaning Services': [
    role('Elderly Butthole Lint Cleaning Services', 'The Dignified Duster', 'On-site', 'Provide discreet rear-end lint removal with deadpan white-glove professionalism.',
      ['Get clear consent first', 'Stop immediately at discomfort', 'Protect client dignity'],
      'A client worries the Deluxe Lint Duster might hurt. How do you reassure them?',
      'We publish a bill of rights for elderly buttholes. What’s rule number one?',
      'Have you ever cleaned your own butt, and did you enjoy it enough to go pro?'),
    role('Crime-Scene Airbnb Rapid Flipper', 'Five-Star Alibi', 'On-site', 'Get sketchy weekend rentals spotless before 3 PM check-in—zero questions asked.',
      ['Scrub mysterious ceiling stains', 'Stage fresh throw pillows', 'Leave mints on the pillow'],
      'Next guests are in the driveway and there’s glitter and duct tape everywhere. Go.',
      'Guest leaves a 4-star review mentioning "weird bleach vibes." Write the host reply.'),
  ],
  'Mythical Trades': [
    role('Dragon HOA Fire Inspector', 'Ember County Works', 'On-site', 'Write code citations to cranky dragons who keep scorching the cul-de-sac.',
      ['Check chimney permits', 'Measure scorch radii', 'Survive angry appeals'],
      'A dragon claims torching the mailbox was "seasonal yard work." Do you fine him?',
      'He just ate your ticket book. What do you say next?'),
    role('Dungeon Trap OSHA Compliance Tech', 'Pitfall Safety Co.', 'On-site', 'Put required wet-floor signs and handrails around active spike pits.',
      ['Label swinging blades', 'Test poison-dart pressure plates', 'File goblin injury reports'],
      'Dark Lord says safety railings ruin the vibe of the skull bridge. Your response?',
      'An intern fell in the pit during orientation. How do you log it?'),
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
