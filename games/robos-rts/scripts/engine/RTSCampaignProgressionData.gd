extends RefCounted

static var CREDITS := [0, 45000, 55000, 100000, 110000, 110000, 110000, 125000, 110000, 120000, 120000, 120000, 125000, 125000] + preload("res://scripts/engine/RTSRemainingCampaignData.gd").CREDITS

const FIELD_INTEL := {
	"campaign-cut-the-signal": "Optional: Destroy six propaganda statues.",
	"campaign-white-ridge": "Optional: Recover supply caches and relieve the besieged militia.",
	"campaign-hold-for-dawn": "Optional: Rescue three militia squads and collect two research artifacts.",
	"campaign-last-road": "Optional: Recover three Brood samples and destroy nests along the route.",
	"campaign-ashfall": "Optional: Hunt the Mireweavers when they emerge after dark.",
	"campaign-redstone-claim": "Optional: Rescue stranded miners and hunt the lava behemoth.",
	"campaign-shattered-shrine": "Optional: Recover four Concord relics.",
	"campaign-sanctuary-skies": "Keep your Kestrels between the Purifier and the colony ships.",
	"campaign-iron-intercept": "Optional: Recover abandoned Rail Skimmers and three Brood samples.",
	"campaign-verdant-pressure": "Keep a Pioneer on each active vent and escort it back to the Hub.",
	"campaign-vaultbreaker": "Optional: Locate three guarded Concord relics.",
	"campaign-scrapyard-contract": "Optional: Recover three Concord relics.",
	"campaign-glass-knife": "Keep Voss outside detector range and save field strikes for fortified positions.",
	"campaign-blackgate": "Optional: Free the captives in two cell blocks.",
}

# Armory entries use credits. Lab entries use earned research thresholds and share a tier choice.
const UPGRADES := {
	"atlas_plating": {"title": "Atlas Reinforced Hull", "desc": "Atlas Walkers gain 100 health.", "cost": 90000, "requires": "campaign-colossus-run", "types": ["atlas_walker", "atlas_walker_precision"], "hp": 100},
	"harrier_hull": {"title": "Harrier Impact Lining", "desc": "Night Harriers gain 35 health.", "cost": 80000, "requires": "campaign-fireline", "types": ["night_harrier"], "hp": 35},
	"capital_plating": {"title": "Capital Ship Plating", "desc": "Dreadnoughts gain 1 armor.", "cost": 150000, "requires": "campaign-rift-silence", "types": ["dreadnought"], "armor": 1},
	"rifle_shields": {"title": "Combat Shields", "desc": "Riflemen gain 10 health.", "cost": 50000, "types": ["rifleman"], "hp": 10},
	"field_kits": {"title": "Reinforced Field Kits", "desc": "Triage Specialists gain 20 health.", "cost": 45000, "types": ["triage_specialist"], "hp": 20},
	"bunker_plating": {"title": "Bunker Plating", "desc": "Field Bunkers gain 125 health.", "cost": 55000, "types": ["field_bunker"], "hp": 125},
	"pioneer_harness": {"title": "Powered Work Harness", "desc": "Pioneers move 10% faster.", "cost": 40000, "types": ["pioneer"], "speed": 1.10},
	"torch_insulation": {"title": "Insulated Suits", "desc": "Torchguards gain 1 armor.", "cost": 65000, "requires": "campaign-last-road", "types": ["torchguard"], "armor": 1},
	"runner_treads": {"title": "Ceramic Treads", "desc": "Cinder Runners move 15% faster.", "cost": 65000, "requires": "campaign-ashfall", "types": ["cinder_runner"], "speed": 1.15},
	"scout_armor": {"title": "Scout Impact Lining", "desc": "Ridge Scouts gain 25 health.", "cost": 65000, "requires": "campaign-redstone-claim", "types": ["ridge_scout"], "hp": 25},
	"breacher_armor": {"title": "Breach Plating", "desc": "Breachers gain 1 armor.", "cost": 75000, "requires": "campaign-shattered-shrine", "types": ["breacher"], "armor": 1},
	"airframe_lining": {"title": "Airframe Impact Lining", "desc": "Kestrel Interceptors gain 35 health.", "cost": 80000, "requires": "campaign-sanctuary-skies", "types": ["kestrel_interceptor", "kestrel_assault"], "hp": 35},
	"rail_suspension": {"title": "Grav Suspension", "desc": "Rail Skimmers move 15% faster.", "cost": 75000, "requires": "campaign-iron-intercept", "types": ["rail_skimmer"], "speed": 1.15},
	"walker_armor": {"title": "Warden Laminate", "desc": "Warden Walkers gain 1 armor.", "cost": 80000, "requires": "campaign-verdant-pressure", "types": ["warden_walker"], "armor": 1},
	"howitzer_armor": {"title": "Artillery Hull Lining", "desc": "Howitzers gain 50 health in either mode.", "cost": 90000, "requires": "campaign-vaultbreaker", "types": ["howitzer", "howitzer_emplaced"], "hp": 50},
	"brood_bunker": {"title": "Chitin Lining", "desc": "Field Bunkers gain 1 armor.", "track": "brood", "points": 3, "types": ["field_bunker"], "armor": 1},
	"brood_silo": {"title": "Living Laminate", "desc": "Provision Silos gain 100 health.", "track": "brood", "points": 3, "types": ["silo", "silo_retracted"], "hp": 100},
	"brood_medic": {"title": "Regenerative Weave", "desc": "Triage Specialists gain 1 armor.", "track": "brood", "points": 6, "types": ["triage_specialist"], "armor": 1},
	"brood_runner": {"title": "Thermal Membrane", "desc": "Torchguards and Cinder Runners gain 35 health.", "track": "brood", "points": 6, "types": ["torchguard", "cinder_runner"], "hp": 35},
	"concord_infantry": {"title": "Prismatic Lining", "desc": "Riflemen and Breachers gain 1 armor.", "track": "concord", "points": 2, "types": ["rifleman", "breacher"], "armor": 1},
	"concord_turret": {"title": "Harmonic Bracing", "desc": "Sentry Turrets gain 60 health.", "track": "concord", "points": 2, "types": ["sentry_turret"], "hp": 60},
	"concord_drive": {"title": "Prism Drive", "desc": "Rail Skimmers and Kestrels move 10% faster.", "track": "concord", "points": 5, "types": ["rail_skimmer", "kestrel_interceptor", "kestrel_assault"], "speed": 1.10},
	"concord_hull": {"title": "Crystal Composite", "desc": "Wardens and Howitzers gain 1 armor.", "track": "concord", "points": 5, "types": ["warden_walker", "howitzer", "howitzer_emplaced"], "armor": 1},
}

const CONVERSATIONS := {
	"cantina": [
		["Any word from the settlements?", "Dispatch", "The long-range relays keep cutting out. People still get messages through on the local channels. If you hear a distress call out there, follow it."],
		["Why Vesper Gate?", "Captain Vale", "That relay lets the Directorate decide whose calls get through. Once it goes down, every settlement hears that someone finally pushed back."],
		["What are we digging for?", "Captain Vale", "The Directorate moved real troops out to White Ridge. They wouldn’t do that for ore. Whatever they found, I want it off their hands.", "campaign-cut-the-signal"],
		["Who’s coming for us?", "Dispatch", "We have an extraction ship on approach. It can’t land while the Brood owns the perimeter. Hold the bridges and keep the landing zone clear.", "campaign-white-ridge"],
		["What happened to the colonists?", "Dispatch", "Bracken’s people are still making for the ships. The ones who stayed behind in Ashfall are the reason we’re going back.", "campaign-last-road"],
		["Can we hire the Roadwardens?", "Quartermaster", "If there’s a Contract Post on the ground, the Roadwardens will answer it. Keep crystal for the call. They come as trained squads, and there are only so many to spare."],
	],
	"bridge": [
		["What did the broadcast expose?", "Captain Vale", "The facility in those documents never appeared on a Directorate budget. Pick up the coordinates in the field and we can send a team inside.", "campaign-airwave-coup"],
		["What does Neral's memory mean?", "Captain Vale", "He showed us what happens if we let the Brood finish its work. Every relic we recover brings us closer to stopping it.", "campaign-last-light"],
		["Which target do we take on the surface?", "Dispatch", "The tunnel mission removes the Brood's ground reinforcements. Skybreaker removes their heavy air support. The last one you complete sets our plan for the relic defense.", "campaign-cinderfall"],
		["Are we ready for the final landing?", "Captain Vale", "Finish your refits and research before we deploy. Build a repair line behind the defenses, keep replacing losses, and save the Nova for the moments that matter.", "campaign-rift-silence"],
		["How's the ship holding up?", "Dispatch", "The flight crew's ready. We can make one landing at a time, so choose a destination on the star map and I’ll get you a clear approach."],
		["Which job comes next?", "Captain Vale", "Pick the work we can finish with the crew we have. Saving settlers, finding relics, and cutting supply lines all open up different leads."],
		["What about the Directorate trains?", "Dispatch", "Freight runs on three tracks. Recover the abandoned Skimmers early so you can respond when a train takes the far line.", "campaign-iron-intercept"],
		["Why take the Helix Drill?", "Captain Vale", "The Concord sealed the vault for a reason. We only need the drill to cut us an opening. Keep both approaches covered until it’s done.", "campaign-shattered-shrine"],
		["How do we get the prison open?", "Dispatch", "An agent can get us through the first door. Once the guards know we’re there, the people we free will need a way out.", "campaign-verdant-pressure"],
		["Why send an agent alone?", "Captain Vale", "The Directorate watches the roads, so we’re taking the service tunnels. Voss can get close on her own. When the detectors come up, give her cover.", "campaign-verdant-pressure"],
		["What did the trains carry?", "Dispatch", "Weapons and enough salvage to keep the Directorate in armor. We know where the next shipment ends up. The scrapyard crew wants a better offer.", "campaign-iron-intercept"],
	],
	"hangar": [
		["What’s ready to deploy?", "Quartermaster", "The hangar keeps track of the crews and equipment we’ve recovered. Check the operations brief before you deploy. Some jobs bring their own gear."],
		["Why fly a ship through here?", "Quartermaster", "The shield links are the real problem. Drop them first so our Kestrels can put rounds into the ship itself.", "campaign-last-road"],
		["What about the miners at Redstone?", "Quartermaster", "They cut power to the lower camp after the last surge. Our Scouts can cross the rock before the valley fills. If you see a signal flare, get the miners uphill.", "campaign-hold-for-dawn"],
		["Can the new vehicles clear Ashfall?", "Quartermaster", "The Runners can keep a street clear, but send infantry with them. Once it gets dark, come back through the same choke you left by.", "campaign-ashfall"],
	],
	"armory": [
		["How do refits work?", "Quartermaster", "Mission pay buys permanent equipment. Pick what you’ll use in the field. I can fit new recruits with the same gear after you deploy."],
		["Where should I spend first?", "Quartermaster", "Shields help Riflemen stay alive through a push. If you’re defending a bridge or a landing zone, buy plating for the bunkers first."],
	],
	"lab": [
		["What earns research?", "Science Officer", "Bring back samples and relics from optional objectives. I can use Brood tissue and Concord tech to make different kinds of refits."],
		["Can I take both designs?", "Science Officer", "Each milestone funds one design per research track. Once we commit, the fabrication crew starts building around that design."],
		["Why are the jungle vents being sealed?", "Science Officer", "The Concord thinks the vapor is too volatile to leave exposed. We can study it if a Pioneer can get a sealed canister back to the Hub.", "campaign-redstone-claim"],
	],
}

