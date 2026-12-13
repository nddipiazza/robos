extends RefCounted

enum { ASSAULT, RECOVERY, DEFENSE, EVACUATION, QUARANTINE, REDSTONE, SHRINE, SANCTUARY, RAIL, GAS, DRILL, CONTRACT, COVERT, BREAKOUT, CONTAINMENT, COLOSSUS, BROADCAST, LABORATORY, PROPHECY, REVENANT, MEMORY, LAST_STAND, ARCHIVE, FIRESTORM, RIFT, LANDING, TUNNELS, SKYBREAK, FINALE }

const RemainingData = preload("res://scripts/engine/RTSRemainingCampaignData.gd")
const RemainingMissions = preload("res://scripts/engine/RTSRemainingCampaign.gd")
const HubData = preload("res://scripts/engine/RTSCampaignProgressionData.gd")
const Mercenaries = preload("res://scripts/engine/RTSMercenaries.gd")
const PREREQUISITES := {RECOVERY: ASSAULT, DEFENSE: RECOVERY, EVACUATION: DEFENSE, QUARANTINE: EVACUATION,
	REDSTONE: DEFENSE, SHRINE: DEFENSE, SANCTUARY: QUARANTINE, RAIL: DEFENSE, GAS: REDSTONE,
	DRILL: SHRINE, CONTRACT: RAIL, COVERT: GAS, BREAKOUT: GAS}
const FRONTIER_MINIMUM := {REDSTONE: 1, SANCTUARY: 4, RAIL: 3, DRILL: 5, COVERT: 4, BREAKOUT: 4}
const BRANCHES := {EVACUATION: "Colonies", QUARANTINE: "Colonies", SANCTUARY: "Colonies",
	SHRINE: "Relics", DRILL: "Relics", REDSTONE: "Frontier", GAS: "Frontier", COVERT: "Frontier", BREAKOUT: "Frontier",
	RAIL: "Directorate", CONTRACT: "Directorate"}
const DIFFICULTIES := ["casual", "normal", "hard", "brutal"]
const CASUAL_DISABLED_STRUCTURES := ["field_armory", "sentry_turret"]
const CONSTRUCTION_TIMES := {"muster_hall": 60.0, "field_bunker": 30.0}
const INFANTRY_RESEARCH_SECONDS := 160.0
const DIRECTORATE_HEALING_MULTIPLIER := 1.25
static var MISSIONS := [
	{"id": "campaign-cut-the-signal", "title": "Cut the Signal", "brief": "Lead Vale's squad through Vesper Gate."},
	{"id": "campaign-white-ridge", "title": "The White Ridge Job", "brief": "Build an army and seize the artifact at White Ridge."},
	{"id": "campaign-hold-for-dawn", "title": "Hold for Dawn", "brief": "Defend the bridges until the rescue ship arrives."},
	{"id": "campaign-last-road", "title": "The Last Road", "brief": "Escort Bracken's colonists to the colony ships."},
	{"id": "campaign-ashfall", "title": "Ashfall Quarantine", "brief": "Clear the infected settlement by day and defend your base after dark."},
	{"id": "campaign-redstone-claim", "title": "Redstone Claim", "brief": "Stockpile crystal between lava surges and find the missing miners."},
	{"id": "campaign-shattered-shrine", "title": "The Shattered Shrine", "brief": "Reach the relic before the Brood and defeat its guardians."},
	{"id": "campaign-sanctuary-skies", "title": "Sanctuary Skies", "brief": "Break three shield links and bring down the ship threatening the colonies."},
	{"id": "campaign-iron-intercept", "title": "Iron Intercept", "brief": "Recover abandoned armor and stop eight Directorate trains across three rail lines."},
	{"id": "campaign-verdant-pressure", "title": "Verdant Pressure", "brief": "Escort Pioneers to the jungle vents and bring seven canisters back to base."},
	{"id": "campaign-vaultbreaker", "title": "Vaultbreaker", "brief": "Reclaim the laser drill and defend it while it cuts into the Concord vault."},
	{"id": "campaign-scrapyard-contract", "title": "Scrapyard Contract", "brief": "Beat the Directorate to 6,000 Crystal and take its scrapyard fortress."},
	{"id": "campaign-glass-knife", "title": "Glass Knife", "brief": "Guide a Shade Agent through three Directorate facilities and cut their weapons program."},
	{"id": "campaign-blackgate", "title": "Blackgate Breakout", "brief": "Breach Blackgate prison with an undercover agent and free the captives."},
] + RemainingData.MISSIONS
static var ROSTER_UNLOCKS := [
	{"units": ["rifleman"], "structures": [], "research": []},
	{"units": ["pioneer", "triage_specialist"], "structures": ["colony_hub", "silo", "aether_tap", "muster_hall", "research_module"], "research": []},
	{"units": [], "structures": ["field_bunker", "field_armory", "sentry_turret"], "research": ["weapons", "armor"]},
	{"units": ["torchguard"], "structures": ["fabrication_module"], "research": []},
	{"units": ["cinder_runner"], "structures": ["quarantine_relay", "workshop"], "research": []},
	{"units": ["ridge_scout"], "structures": [], "research": []},
	{"units": ["breacher"], "structures": [], "research": []},
	{"units": ["kestrel_interceptor"], "structures": ["airframe_hangar"], "research": []},
	{"units": ["rail_skimmer"], "structures": [], "research": []},
	{"units": ["warden_walker"], "structures": [], "research": []},
	{"units": ["howitzer"], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
	{"units": [], "structures": [], "research": []},
] + RemainingData.UNLOCKS
const DEFERRED_ABILITIES := ["surge", "upgrade_hub", "recon_sweep", "reinforce_supply", "deploy_prospector"]
const DEFENSE_BUNKERS := ["north_bunker", "west_bunker"]
const HARD_ASSAULT_GUARDS := [
	[0, "rifleman", Vector2(94, 144)], [1, "rifleman", Vector2(28, 119)],
	[3, "rifleman", Vector2(33, 56)], [4, "breacher", Vector2(95, 18)],
]
const BRUTAL_ASSAULT_GUARDS := [
	[0, "rifleman", Vector2(101, 142)], [3, "breacher", Vector2(37, 53)],
	[4, "rifleman", Vector2(86, 15)], [4, "howitzer", Vector2(101, 17)],
]
const CHECKPOINTS := [
	{"title": "Clear the roadblock", "point": Vector2(95, 141), "guards": ["checkpoint_1", "checkpoint_2", "checkpoint_3"], "cue": "road"},
	{"title": "Secure the lower junction", "point": Vector2(32, 118), "guards": ["bend_guard"], "cue": ""},
	{"title": "Secure the town square", "point": Vector2(55, 95), "guards": ["square_1", "square_2", "square_3", "square_4"], "cue": "square"},
	{"title": "Break the detention convoy", "point": Vector2(37, 59), "guards": ["convoy_guard", "convoy_transport"], "cue": "convoy"},
	{"title": "Destroy the Directorate relay HQ", "point": Vector2(94, 11), "guards": ["relay_hq"], "cue": ""},
]
const STATUES := ["statue_1", "statue_2", "statue_3", "statue_4", "statue_5", "statue_6"]
const REINFORCEMENTS := {
	"road": {"point": Vector2(82, 142), "units": ["rifleman", "rifleman", "rifleman"]},
	"square": {"point": Vector2(49, 99), "units": ["rifleman", "rifleman"]},
}
const UPRISING_PERIMETER := Vector2(90, 32)
const UPRISING_APPROACH_RADIUS := 13.5
const UPRISING_TRIGGER_RADIUS := 9.5
const UPRISING_RELAY_DEFENDERS := ["relay_guard_1", "relay_guard_2", "relay_guard_3", "relay_turret"]
const UPRISING_POSTS := [
	Vector2(92, 29), Vector2(95, 29), Vector2(93, 31),
	Vector2(96, 31), Vector2(94, 33), Vector2(97, 33),
]
const UPRISING_ESCORT_OFFSETS := [
	Vector2(-2.4, -1.0), Vector2(2.4, -1.0), Vector2(-3.6, 0.8),
	Vector2(3.6, 0.8), Vector2(-1.8, 2.0), Vector2(1.8, 2.0),
]
const UPRISING_WAVE := [
	["rifleman", Vector2(87, 21)], ["rifleman", Vector2(90, 22)],
	["breacher", Vector2(91, 19)], ["rifleman", Vector2(94, 21)],
	["breacher", Vector2(95, 23)], ["howitzer", Vector2(93, 24)],
]
const DIG_SITE := Vector2(39, 29)
const DIG_TARGETS := ["dig_hub", "dig_hall", "dig_workshop"]
const CAMP_BEACON := Vector2(32, 120)
const CAMP_UNITS := [
	"camp_hall", "camp_silo", "camp_rifle_1", "camp_rifle_2", "camp_rifle_3",
	"camp_rifle_4", "camp_rifle_5", "camp_medic",
]
const CACHE_SITES := [
	{"point": Vector2(99, 83), "crystal": 100, "aether": 0},
	{"point": Vector2(104, 86), "crystal": 0, "aether": 100},
	{"point": Vector2(93, 51), "crystal": 100, "aether": 0},
	{"point": Vector2(100, 55), "crystal": 100, "aether": 0},
	{"point": Vector2(104, 58), "crystal": 0, "aether": 100},
	{"point": Vector2(43, 127), "crystal": 100, "aether": 0},
	{"point": Vector2(38, 140), "crystal": 0, "aether": 100},
]
const DEFENSE_CACHE_SITES := [
	{"point": Vector2(118, 53), "crystal": 100, "aether": 0},
	{"point": Vector2(125, 55), "crystal": 0, "aether": 100},
	{"point": Vector2(54, 69), "crystal": 100, "aether": 0},
	{"point": Vector2(61, 70), "crystal": 0, "aether": 100},
]
const RAIDS := [
	{"at": 48, "units": {"rifleman": 3}},
	{"at": 108, "units": {"rifleman": 4, "breacher": 1}},
	{"at": 170, "units": {"rifleman": 5, "breacher": 1}},
	{"at": 235, "units": {"rifleman": 6, "breacher": 2}},
]
const RELICS := [Vector2(148, 35), Vector2(30, 52)]
const STRANDED_SQUADS := [
	{"at": 150, "point": Vector2(158, 55), "approach": Vector2(150, 56), "direction": "northeast road", "cue": "distress_north"},
	{"at": 360, "point": Vector2(70, 56), "approach": Vector2(79, 56), "direction": "lowland ruins", "cue": "distress_ruins"},
	{"at": 660, "point": Vector2(20, 72), "approach": Vector2(29, 72), "direction": "western road", "cue": "distress_west"},
]
const WAVE_LANES := [Vector2(138, 8), Vector2(111, 26), Vector2(21, 78), Vector2(129, 49)]
const WAVES := [
	{"at": 50, "lanes": [[1, {"skitterling": 5}]]},
	{"at": 125, "lanes": [[0, {"skitterling": 7, "bile_crawler": 2}]]},
	{"at": 205, "lanes": [[2, {"skitterling": 9, "bile_crawler": 3}]]},
	{"at": 295, "lanes": [[1, {"skitterling": 8, "bile_crawler": 3}], [0, {"skitterling": 5}]]},
	{"at": 385, "lanes": [[0, {"skitterling": 8, "bile_crawler": 4}], [2, {"skitterling": 8, "blight_hurler": 1}]]},
	{"at": 475, "lanes": [[1, {"skitterling": 11, "bile_crawler": 4, "blight_hurler": 1}], [2, {"skitterling": 8}], [3, {"needlewing": 2}]]},
	{"at": 565, "lanes": [[0, {"skitterling": 11, "bile_crawler": 4, "blight_hurler": 1}], [1, {"skitterling": 8, "carapace_bulwark": 1}], [2, {"skitterling": 5}], [3, {"needlewing": 3}]]},
	{"at": 655, "lanes": [[0, {"skitterling": 12, "bile_crawler": 5}], [2, {"skitterling": 14, "blight_hurler": 1}], [3, {"needlewing": 3}]]},
	{"at": 745, "lanes": [[1, {"skitterling": 14, "bile_crawler": 6, "blight_hurler": 1}], [2, {"skitterling": 12, "carapace_bulwark": 2}], [3, {"needlewing": 3}]]},
	{"at": 835, "lanes": [[0, {"skitterling": 15, "bile_crawler": 6}], [2, {"skitterling": 13, "blight_hurler": 1, "carapace_bulwark": 2}], [3, {"needlewing": 3}]]},
	{"at": 925, "lanes": [[1, {"skitterling": 16, "bile_crawler": 6, "blight_hurler": 1}], [2, {"skitterling": 13, "carapace_bulwark": 2}], [3, {"needlewing": 4}]]},
	{"at": 990, "lanes": [[0, {"skitterling": 17, "bile_crawler": 6}], [2, {"skitterling": 13, "blight_hurler": 2, "carapace_bulwark": 2}], [3, {"needlewing": 4}]]},
	{"at": 1045, "lanes": [[1, {"skitterling": 17, "bile_crawler": 6, "blight_hurler": 2}], [2, {"skitterling": 13, "carapace_bulwark": 2}], [3, {"needlewing": 4}]]},
	{"at": 1090, "lanes": [[0, {"skitterling": 15, "bile_crawler": 6, "blight_hurler": 2}], [2, {"skitterling": 13, "carapace_bulwark": 2}], [3, {"needlewing": 4}]]},
	{"at": 1130, "lanes": [[1, {"skitterling": 16, "bile_crawler": 6, "blight_hurler": 1}], [2, {"skitterling": 12, "carapace_bulwark": 2}], [3, {"needlewing": 4}]]},
	{"at": 1160, "lanes": [[0, {"skitterling": 16, "bile_crawler": 6, "blight_hurler": 1}], [2, {"skitterling": 12, "carapace_bulwark": 2}], [3, {"needlewing": 4}]]},
	{"at": 1180, "lanes": [[0, {"skitterling": 16, "bile_crawler": 6}], [1, {"skitterling": 5, "blight_hurler": 1}], [2, {"skitterling": 11, "carapace_bulwark": 2}], [3, {"needlewing": 5}]]},
]
const RESCUE_AT := 1200
const TUNNEL_AT := 975
const RESCUE_ENTRY := Vector2(165, 157)
const LANDING_ZONE := Vector2(128, 141)
const MILITIA_RESCUE_WINDOW_SECONDS := 180
const ARTIFACT_PICKUP_RADIUS := 2.5
const CUES := {
	"arrival": ["Captain Vale", "Vesper Gate, this is Vale. We're taking the relay. Follow the road and clear the Directorate checkpoints.", 7.5, Vector2(121, 119)],
	"road": ["Corporal Trychus", "Vale? Them Directorate cowards had us pinned behind the checkpoint! Got three hot rifles itching to blow some heads clean off—let's ride!", 9.0, Vector2(91, 142)],
	"square": ["Captain Vale", "Two more survivors. Fall in. Follow the road north. The Directorate has a convoy blocking the way.", 7.5, Vector2(54, 95)],
	"convoy": ["Captain Vale", "The transport is down. The detainees are clear. Take out the relay headquarters before they call for help.", 7.5, Vector2(37, 59)],
	"perimeter_low": ["Captain Vale", "We're running low. Hold the perimeter.", 3.25, Vector2.INF],
	"uprising": ["Vesper Gate Resistance", "It's time to fight! Vale's here!", 4.5, Vector2(94, 30)],
	"signal_off": ["Captain Vale", "The signal is down. Vesper Gate can call for help again.", 4.5, Vector2.INF],
	"dig_brief": ["Captain Vale", "The Directorate found something under White Ridge. Get the workers mining and raise an army. We need that artifact.", 8.0, Vector2(100, 124)],
	"camp_siege": ["Corporal Trychus", "White Ridge outpost hollerin'! Directorate boys are swarm-rushin' our wire—get on over here before I gotta beat 'em to death with an empty barrel!", 9.0, Vector2.INF],
	"camp_rescued": ["Corporal Trychus", "Hot damn, owe you a jug of shine, Hoss! Boys and the muster hall are yours—now let's go paint that ridge red!", 7.5, Vector2.INF],
	"dig_exposed": ["Captain Vale", "Their production line is down. Send a soldier to the excavation and secure the artifact.", 6.0, Vector2.INF],
	"quarantine_start": ["Captain Vale", "Clear the settlement while there’s light. Fall back to the perimeter when it gets dark.", 6.0, Vector2.INF],
	"quarantine_night": ["Captain Vale", "Nightfall. Get behind the barricades.", 4.0, Vector2.INF],
	"quarantine_day": ["Captain Vale", "Sun’s up. Clear the next block.", 4.0, Vector2.INF],
	"quarantine_vehicles": ["Captain Vale", "Cinder Runners incoming. Keep them moving through the streets.", 5.0, Vector2.INF],
	"quarantine_mireweavers": ["Captain Vale", "Optional objective. Hunt down the Mireweavers for Brood research. They surface after dark, so bring a squad.", 9.5, Vector2.INF],
	"quarantine_complete": ["Captain Vale", "The last building is clear. It’s safe to bring the settlers home.", 5.0, Vector2.INF],
	"dig_secured": ["Captain Vale", "Artifact secured. Get it to the evacuation outpost. The Brood are already on the move.", 6.0, Vector2.INF],
	"siege": ["Pilot Sable", "I'm coming for you, but I need time to reach the outpost. Keep at least one building standing until I land.", 7.5, Vector2(120, 120)],
	"distress_north": ["Corporal Trychus", "Militia boys are catchin' pure hell past the north bridge! Send a squad over there so we can stomp some bug guts!", 7.5, Vector2.INF],
	"distress_ruins": ["Captain Vale", "Another distress call from the lowland ruins. Send help before the Brood cut them off.", 6.0, Vector2.INF],
	"distress_west": ["Corporal Trychus", "Last militia squad's caught in a meat-grinder up past the west bridge—their radio's cuttin' out fast!", 6.5, Vector2.INF],
	"pressure": ["Captain Vale", "They're splitting up. Cover both bridges and watch for flyers over the river.", 5.5, Vector2.INF],
	"last_wave": ["Pilot Sable", "One last push. My ship's on final approach. Keep the pad clear.", 5.0, Vector2.INF],
	"inbound": ["Pilot Sable", "Rampart inbound from the southeast. I have the landing lights.", 5.0, Vector2.INF],
	"rescued": ["Pilot Sable", "We're on the pad. Get everyone aboard. We're going home.", 4.5, Vector2.INF],
	"evac_arrival": ["Pilot Sable", "You're down. Follow the road west to Bracken. The settlers are waiting for an escort.", 6.0, Vector2(169.95, 225)],
	"evac_settlement": ["Dr. Aster", "You made it. The trucks will head north as soon as we're loaded. Keep the road open.", 7.0, Vector2.INF],
	"evac_departure": ["Dr. Aster", "First truck is rolling. The bunkers cover the bends. Keep an escort with the truck between them.", 7.0, Vector2.INF],
	"evac_truck_lost": ["Dr. Aster", "The truck is down. Some people got out. Cover them while they make for the ships.", 6.0, Vector2.INF],
	"evac_complete": ["Pilot Sable", "Fifty aboard and climbing. Bracken is clear. Good work down there.", 7.0, Vector2.INF],
	"redstone_start": ["Captain Vale", "Build up a crystal stockpile. When the siren goes, pull your crews onto high ground.", 7.0, Vector2.INF],
	"redstone_jetpacks": ["Chief Engineer Holt", "Meet the Ridge Scouts. Those jetpacks carry them straight over cliffs. See the crystal and aether caches on that rock shelf? Regular infantry cannot reach them. Let the Scouts show you how it is done.", 14.0, Vector2(80.0, 131.0)],
	"redstone_warning": ["Pilot Sable", "Lava rising. Get to high ground.", 5.0, Vector2.INF],
	"redstone_clear": ["Pilot Sable", "The low ground is clear. Mining crews can go back in.", 5.0, Vector2.INF],
	"shrine_start": ["Captain Vale", "The Brood are converging on the shrine. We need to get there before they do.", 6.0, Vector2.INF],
	"shrine_guardians": ["Captain Vale", "Those statues are moving. Clear them before you touch the relic.", 6.0, Vector2.INF],
	"sanctuary_start": ["Dr. Aster", "The Concord ship is moving from colony to colony. Take out its three shield links.", 7.0, Vector2.INF],
	"sanctuary_exposed": ["Pilot Sable", "All three links are down. Interceptors, you have a clear shot.", 5.0, Vector2.INF],
	"sanctuary_targeted": ["Dr. Aster", "The ship is charging above another colony. Stop it before it fires.", 6.0, Vector2.INF],
	"iron_intercept_start": ["Captain Vale", "Three rail lines run through this depot. Recover the Skimmers and get ahead of the freight.", 7.0, Vector2.INF],
	"iron_intercept_track_one": ["Captain Vale", "Freight approaching on track one. Get in position.", 4.0, Vector2.INF],
	"iron_intercept_track_two": ["Captain Vale", "Incoming freight on track two. Move to intercept.", 4.0, Vector2.INF],
	"iron_intercept_track_three": ["Captain Vale", "Train coming down track three. Cut it off.", 4.0, Vector2.INF],
	"verdant_pressure_start": ["Dr. Aster", "Send a Pioneer to each vent. Cover the crew until they get their canisters back to the Hub.", 7.0, Vector2.INF],
	"vaultbreaker_start": ["Captain Vale", "Get to the Helix Drill and cover both approaches. We need it intact until the vault opens.", 7.0, Vector2.INF],
	"scrapyard_contract_start": ["Captain Vale", "Six thousand crystal buys the contract. Raid their salvage yards to slow them down.", 7.0, Vector2.INF],
	"glass_knife_start": ["Shade Agent Voss", "I'm inside. Watch for detectors and hold the support team back until I clear a route.", 7.0, Vector2.INF],
	"blackgate_start": ["Captain Vale", "Cut through the checkpoints. We'll send backup as you advance. Open the cell blocks if you can.", 8.0, Vector2.INF],
}

var mission_index: int
var difficulty: String
const Mutators = preload("res://scripts/engine/RTSCampaignMutators.gd")
const Evacuation = preload("res://scripts/engine/RTSEvacuation.gd")
const Quarantine = preload("res://scripts/engine/RTSQuarantine.gd")
const FrontierMissions = preload("res://scripts/engine/RTSFrontierMissions.gd")
var mutators: Mutators
var evacuation: Evacuation
var quarantine: Quarantine
var frontier: FrontierMissions
const Operations = preload("res://scripts/engine/RTSCampaignOperations.gd")
var operation: Operations
const Contracts = preload("res://scripts/engine/RTSCampaignContracts.gd")
var contract: Contracts
var remaining: RemainingMissions
var status := "playing"
var reason := ""
var stage := 0
var waves_sent := 0
var last_wave_size := 0
var troops_joined := 0
var cue: Dictionary = {}
var cue_history: Array[String] = []
var artifacts: Array[Dictionary] = []
var tags_by_id := {}
var rescue_tag := 0
var camp_rescued := false
var camp_siege_tags: Array[int] = []
var cache_claimed := {}
var squads: Array[Dictionary] = []
var squads_rescued := 0
var _tick_rate: int
var roster := {"units": [], "structures": [], "research": []}
var run_profile: Dictionary = {}
var saved_result := OK
var defense_turret_definition: Dictionary = {}
var _assault_guards := {}
var _uprising_civilians: Array[int] = []
var _uprising_counterattack: Array[int] = []
var _uprising_wave: Array[int] = []
var _uprising_entrance_tick := 0
var _uprising_clear := false
var _breaches := 0
var _tunnel_tag := 0
var _next_tunnel_wave := 0

static func mission_for_path(path: String) -> int:
	for index in MISSIONS.size():
		if path == "res://scenarios/%s.json" % MISSIONS[index].id:
			return index
	return -1

static func _progress_path() -> String:
	var override := OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH")
	return "user://starfall-campaign.cfg" if override.is_empty() else override

static func completed_missions() -> Array[String]:
	var config := ConfigFile.new()
	config.load(_progress_path())
	return _completed_from(config)

static func _completed_from(config: ConfigFile) -> Array[String]:
	var completed: Array[String] = []
	if config.has_section_key("ashfall_signal", "completed_ids"):
		for mission in MISSIONS:
			if mission.id in config.get_value("ashfall_signal", "completed_ids", []):
				completed.append(mission.id)
		return completed
	var old_count := int(config.get_value("ashfall_signal", "completed", 0))
	if old_count >= 1:
		completed.append(MISSIONS[ASSAULT].id)
	if old_count >= 2:
		completed.append(MISSIONS[DEFENSE].id)
	return completed

static func mission_available(index: int, completed: Array[String]) -> bool:
	return index >= 0 and index < MISSIONS.size() and mission_lock_reason(index, completed).is_empty()

static func mission_lock_reason(index: int, completed: Array[String]) -> String:
	if index < 0 or index >= MISSIONS.size():
		return "Unknown campaign mission"
	if index == ASSAULT or MISSIONS[index].id in completed:
		return ""
	if index >= RemainingData.FIRST:
		return RemainingData.lock_reason(index, completed, MISSIONS, profile().get("secret_documents", false))
	var prerequisite: Dictionary = MISSIONS[PREREQUISITES[index]]
	if prerequisite.id not in completed:
		return "Complete " + prerequisite.title
	var frontier := 0
	for other in range(EVACUATION, MISSIONS.size()):
		if MISSIONS[other].id in completed:
			frontier += 1
	var remaining := int(FRONTIER_MINIMUM.get(index, 0)) - frontier
	return "Complete %d more frontier operation%s" % [remaining, "" if remaining == 1 else "s"] if remaining > 0 else ""

static func profile() -> Dictionary:
	var config := ConfigFile.new()
	config.load(_progress_path())
	return _profile_from(config)

static func _profile_from(config: ConfigFile) -> Dictionary:
	var completed := _completed_from(config)
	var result := {"completed": completed, "started": not completed.is_empty() or config.get_value("ashfall_signal", "started", false),
		"credits": 0, "brood": 0, "concord": 0, "upgrades": [], "mercenaries": [],
		"secret_documents": config.get_value("ashfall_signal", "secret_documents", false),
		"final_threat": config.get_value("ashfall_signal", "final_threat", "tunnels")}
	for index in MISSIONS.size():
		var id: String = MISSIONS[index].id
		if id in completed:
			result.credits += HubData.CREDITS[index]
			for track in ["brood", "concord"]:
				result[track] += int(config.get_value(track + "_research", id, 0))
	for id in config.get_value("ashfall_signal", "upgrades", []):
		if HubData.UPGRADES.has(id) and id not in result.upgrades:
			result.upgrades.append(id)
			result.credits -= int(HubData.UPGRADES[id].get("cost", 0))
	var hired: Array = config.get_value("hub_cantina", "hired", [])
	for offer in Mercenaries.OFFERS:
		if Mercenaries.unlocked(offer, completed) and (offer.cost == 0 or offer.id in hired):
			result.mercenaries.append(offer.id)
			result.credits -= int(offer.cost)
	return result

static func mercenary_lock_reason(id: String, state: Dictionary) -> String:
	var offer := Mercenaries.find(id)
	if offer.is_empty():
		return "Unknown contract."
	if not Mercenaries.unlocked(offer, state.completed):
		var requirements: Array[String] = []
		for mission_id in offer.requires_any:
			for mission in MISSIONS:
				if mission.id == mission_id:
					requirements.append(mission.title)
		return "Complete " + " or ".join(requirements) + "."
	return ""

static func hire_mercenary(id: String) -> Dictionary:
	id = str(Mercenaries.find(id).get("id", id))
	var state := profile()
	var reason := mercenary_lock_reason(id, state)
	if not reason.is_empty():
		return {"ok": false, "error": reason}
	if id in state.mercenaries:
		return {"ok": false, "error": "Contract already active."}
	var offer := Mercenaries.find(id)
	if state.credits < offer.cost:
		return {"ok": false, "error": "Insufficient credits."}
	var config := ConfigFile.new()
	config.load(_progress_path())
	var hired: Array = config.get_value("hub_cantina", "hired", [])
	hired.append(id)
	config.set_value("hub_cantina", "hired", hired)
	var error := config.save(_progress_path())
	return {"ok": error == OK, "error": "Could not save contract." if error != OK else "", "credits": profile().credits}

static func remember_start() -> Error:
	var config := ConfigFile.new()
	config.load(_progress_path())
	if config.get_value("ashfall_signal", "started", false):
		return OK
	config.set_value("ashfall_signal", "started", true)
	return config.save(_progress_path())

static func start_new() -> Error:
	var path := ProjectSettings.globalize_path(_progress_path())
	var temporary := "%s.new-%d" % [path, OS.get_process_id()]
	var fresh := ConfigFile.new()
	fresh.set_value("ashfall_signal", "started", true)
	var error := fresh.save(temporary)
	if error == OK:
		error = DirAccess.rename_absolute(temporary, path)
	if error != OK and FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	return error

static func upgrade_lock_reason(id: String, state: Dictionary) -> String:
	if id not in HubData.UPGRADES:
		return "Unknown upgrade"
	if id in state.upgrades:
		return "Installed"
	if MISSIONS[DEFENSE].id not in state.completed:
		return "Complete Hold for Dawn"
	var offer: Dictionary = HubData.UPGRADES[id]
	if offer.has("requires") and offer.requires not in state.completed:
		for mission in MISSIONS:
			if mission.id == offer.requires:
				return "Complete " + mission.title
	if offer.has("cost") and state.credits < offer.cost:
		return "More credits needed"
	if offer.has("track"):
		for purchased in state.upgrades:
			var selected: Dictionary = HubData.UPGRADES[purchased]
			if selected.get("track") == offer.track and selected.points == offer.points:
				return "Tier already chosen"
		if state[offer.track] < offer.points:
			return "Requires %d %s research" % [offer.points, offer.track.capitalize()]
	return ""

static func purchase_upgrade(id: String) -> String:
	var config := ConfigFile.new()
	config.load(_progress_path())
	var state := _profile_from(config)
	var reason := upgrade_lock_reason(id, state)
	if not reason.is_empty():
		return reason
	state.upgrades.append(id)
	config.set_value("ashfall_signal", "upgrades", state.upgrades)
	return "" if config.save(_progress_path()) == OK else "Could not save the upgrade."

static func save_completion(index: int, brood_research: int = 0, concord_research: int = 0, result: Dictionary = {}) -> Error:
	if index < 0 or index >= MISSIONS.size():
		return ERR_INVALID_PARAMETER
	var config := ConfigFile.new()
	config.load(_progress_path())
	var completed := _completed_from(config)
	var id: String = MISSIONS[index].id
	var prior := int(config.get_value("brood_research", id, 0))
	var prior_concord := int(config.get_value("concord_research", id, 0))
	var new_secret: bool = index == BROADCAST and result.get("secret_found", false) and not config.get_value("ashfall_signal", "secret_documents", false)
	if new_secret:
		config.set_value("ashfall_signal", "secret_documents", true)
	if index in [TUNNELS, SKYBREAK]:
		config.set_value("ashfall_signal", "final_threat", "air" if index == TUNNELS else "tunnels")
	if id in completed and brood_research <= prior and concord_research <= prior_concord and index not in [TUNNELS, SKYBREAK] and not new_secret:
		if str(config.get_value("hub_state", "last_completed_id", "")) != id:
			config.set_value("hub_state", "last_completed_id", id)
			config.save(_progress_path())
		return OK
	if id not in completed:
		completed.append(id)
	config.set_value("ashfall_signal", "completed_ids", completed)
	config.set_value("hub_state", "last_completed_id", id)
	if brood_research > prior:
		config.set_value("brood_research", id, brood_research)
	if concord_research > prior_concord:
		config.set_value("concord_research", id, concord_research)
	return config.save(_progress_path())

func _init(engine, index: int, selected_difficulty: String = "normal", mission_data: Dictionary = {}, profile_at_launch: Dictionary = {}) -> void:
	mission_index = index
	difficulty = selected_difficulty
	run_profile = profile_at_launch
	_tick_rate = engine.TICK_RATE
	for unlocked_index in MISSIONS.size():
		var unlocked := unlocked_index <= index
		if index > DEFENSE and not run_profile.is_empty():
			unlocked = unlocked_index == index or MISSIONS[unlocked_index].id in run_profile.completed
		if not unlocked:
			continue
		for category in roster:
			roster[category].append_array(ROSTER_UNLOCKS[unlocked_index][category])
	if index in [COVERT, BREAKOUT, LABORATORY, PROPHECY, TUNNELS]:
		roster = {"units": [], "structures": [], "research": []}
	if index in [REVENANT, MEMORY, LAST_STAND]:
		roster = {"units": ["mote", "sunblade", "skirmisher", "aegis_warden", "duskblade", "spire_walker", "farsight_wisp", "lumen_carrier", "crownspire", "fleet_carrier", "prism_ray", "dawn_interceptor", "bastion_walker", "storm_scribe"],
			"structures": ["heartstone", "resonator", "waystone", "aether_prism", "aegis_relay", "shrine_cannon", "prism_forge", "robotics_foundry", "star_assembly"],
			"research": ["weapons", "armor", "concord_shields"]}
	if mission_index == QUARANTINE:
		roster.units.erase("cinder_runner")
		roster.structures.erase("workshop")
	if mission_index == DEFENSE:
		defense_turret_definition = engine.get_node("/root/RTSData").get_unit_def("sentry_turret").duplicate(true)
		defense_turret_definition["requires"] = ["field_armory"]
		defense_turret_definition["blurb"] = "Fires missiles at aircraft and reveals cloaked enemies. Requires a Field Armory."
		defense_turret_definition.weapon["targets_ground"] = false
	if mission_index == DEFENSE and difficulty == "casual":
		for structure in CASUAL_DISABLED_STRUCTURES:
			roster.structures.erase(structure)
		roster.research.clear()
	for unit in engine.units.values():
		tags_by_id[unit.id] = unit.tag
		_tune_enemy(unit)
	match mission_index:
		ASSAULT:
			var vale: Dictionary = _named(engine, "captain_vale")
			vale.merge({"name": "Captain Vale", "hero_profile": "captain_vale", "hp": 245.0, "max_hp": 245.0, "armor": 2.0}, true)
			if difficulty in ["hard", "brutal"]:
				_add_assault_guards(engine, HARD_ASSAULT_GUARDS)
			if difficulty == "brutal":
				_add_assault_guards(engine, BRUTAL_ASSAULT_GUARDS)
			_speak(engine, "arrival")
		RECOVERY:
			for id in CAMP_UNITS:
				var unit: Dictionary = _named(engine, id)
				_reserve(engine, unit)
			if difficulty in ["hard", "brutal"]:
				_spawn_force(engine, 2, Vector2(99, 52), {"rifleman": 2, "breacher": 1})
			if difficulty == "brutal":
				_spawn_force(engine, 2, Vector2(45, 23), {"howitzer_emplaced": 1})
				_spawn_force(engine, 2, Vector2(107, 61), {"triage_specialist": 1})
			engine._recompute_supplies()
			_speak(engine, "dig_brief")
		DEFENSE:
			for id in DEFENSE_BUNKERS:
				var bunker := _named(engine, id)
				if bunker.get("unit_type") != "field_bunker":
					continue
				for _i in 4:
					engine.spawn_unit("rifleman", 1, bunker.pos)
				engine._load_transport(bunker)
			for point in RELICS:
				artifacts.append({"point": point, "collected": false})
			for _entry in STRANDED_SQUADS:
				squads.append({"tags": [], "state": "waiting"})
			_speak(engine, "siege")
		EVACUATION:
			evacuation = Evacuation.new()
			evacuation.begin(engine, self)
		QUARANTINE:
			quarantine = Quarantine.new()
			quarantine.begin(engine, self)
		REDSTONE, SHRINE, SANCTUARY:
			frontier = FrontierMissions.new(engine, self, mission_data)
		RAIL, GAS, DRILL:
			operation = Operations.new(engine, self, mission_data)
		CONTRACT, COVERT, BREAKOUT:
			contract = Contracts.new(engine, self, mission_data)
		_:
			if mission_index >= RemainingData.FIRST:
				remaining = RemainingMissions.new(engine, self, mission_data)

func _tune_enemy(unit: Dictionary) -> void:
	if unit.owner != 2:
		return
	if difficulty == "casual":
		unit.max_hp = maxf(1.0, floorf(unit.max_hp * 0.5))
		unit.hp = minf(unit.max_hp, maxf(1.0, floorf(unit.hp * 0.5)))
	if mission_index == RECOVERY and difficulty in ["hard", "brutal"] and not unit.is_structure and not unit.is_worker:
		unit["campaign_weapons"] = 1
		unit["campaign_armor"] = 1
		if unit.unit_type == "triage_specialist":
			unit["campaign_healing_multiplier"] = DIRECTORATE_HEALING_MULTIPLIER

func _add_assault_guards(engine, guards: Array) -> void:
	for guard in guards:
		var unit: Dictionary = engine.spawn_unit(guard[1], 2, guard[2])
		_tune_enemy(unit)
		var tags: Array = _assault_guards.get(guard[0], [])
		tags.append(unit.tag)
		_assault_guards[guard[0]] = tags

func allows_training(unit_type: String) -> bool:
	return mission_index != ASSAULT and unit_type in roster.units

func apply_refits(unit: Dictionary) -> void:
	if mission_index <= DEFENSE or unit.owner != 1 or run_profile.is_empty():
		return
	var health := 0.0
	var armor := 0.0
	var speed := 1.0
	for id in run_profile.upgrades:
		var refit: Dictionary = HubData.UPGRADES[id]
		if unit.unit_type in refit.types:
			health += float(refit.get("hp", 0))
			armor += float(refit.get("armor", 0))
			speed *= float(refit.get("speed", 1.0))
	if health > 0.0:
		unit.hp += health * unit.hp / unit.max_hp
		unit.max_hp += health
	if not is_zero_approx(armor):
		unit.armor += armor
		unit["armor_refit_bonus"] = float(unit.get("armor_refit_bonus", 0.0)) + armor
	unit["campaign_speed_multiplier"] = speed

func allows_research(upgrade: String) -> bool:
	return upgrade in roster.research

func research_cap() -> int:
	var finished: int = run_profile.get("completed", []).size() if not run_profile.is_empty() else mission_index
	return 3 if finished >= 17 else 2 if finished >= 9 else 1

func playback_speed() -> float:
	if mission_index == DEFENSE:
		if difficulty == "hard":
			return 1.2
		if difficulty == "brutal":
			return 1.4
	return 1.0

func allows_ability(id: String, ability: Dictionary) -> bool:
	if id in DEFERRED_ABILITIES:
		return false
	var merc := Mercenaries.find(id)
	if not merc.is_empty():
		return mission_index >= EVACUATION and (merc.id in run_profile.get("mercenaries", []) or (run_profile.is_empty() and id == "call_roadwardens"))
	if mission_index >= QUARANTINE and id == "cinder_guard_mode":
		return false
	if id in ["lift", "land"]:
		return "muster_hall" in roster.structures
	if ability.has("unit"):
		return allows_training(ability.unit)
	if ability.has("structure"):
		return ability.structure in roster.structures
	if ability.has("upgrade"):
		return allows_research(ability.upgrade)
	return true

func _speak(engine, id: String) -> void:
	var line: Array = CUES[id]
	cue = {
		"id": id, "speaker": line[0], "text": line[1],
		"start_tick": engine.tick, "end_tick": engine.tick + int(float(line[2]) * _tick_rate),
		"point": line[3],
	}
	cue_history.append(id)

func step(engine) -> void:
	if status != "playing":
		return
	if evacuation != null:
		evacuation.move_truck(engine)
	if mission_index == RAIL:
		operation.move_trains(engine)
	if engine.tick % 8 != 0:
		return
	match mission_index:
		ASSAULT: _step_assault(engine)
		RECOVERY: _step_recovery(engine)
		DEFENSE: _step_defense(engine)
		EVACUATION: evacuation.step(engine, self)
		QUARANTINE: quarantine.step(engine, self)
		REDSTONE, SHRINE, SANCTUARY: frontier.step(engine, self)
		RAIL, GAS, DRILL: operation.step(engine, self)
		CONTRACT, COVERT, BREAKOUT: contract.step(engine, self)
		_:
			if remaining != null:
				remaining.step(engine, self)

func selected_mutators() -> Array:
	return [] if mutators == null else mutators.ids.duplicate()

func roadwarden_contract() -> Evacuation:
	if remaining != null:
		return remaining.roadwarden_contract
	if contract != null and mission_index == CONTRACT:
		return contract.roadwarden_contract
	if operation != null:
		return operation.roadwarden_contract
	if frontier != null:
		return frontier.roadwarden_contract
	if quarantine != null:
		return quarantine.roadwarden_contract
	return evacuation

func _step_assault(engine) -> void:
	if _named(engine, "captain_vale").is_empty():
		_finish(engine, false, "Captain Vale was lost.")
		return
	var objective: Dictionary = CHECKPOINTS[stage]
	if stage == CHECKPOINTS.size() - 1:
		if _uprising_civilians.is_empty():
			var approaching := _squad_near(engine, UPRISING_PERIMETER, UPRISING_APPROACH_RADIUS) or _squad_near(engine, objective.point, 20.0)
			if _uprising_entrance_tick == 0 and (not _any_named_alive(engine, objective.guards) or approaching):
				_speak(engine, "perimeter_low")
				_uprising_entrance_tick = int(cue.end_tick)
			elif _uprising_entrance_tick > 0 and (engine.tick >= _uprising_entrance_tick or _squad_near(engine, UPRISING_PERIMETER, UPRISING_TRIGGER_RADIUS)):
				_start_uprising(engine)
		else:
			_step_uprising(engine)
		if _uprising_clear and not _any_named_alive(engine, objective.guards):
			stage += 1
			_finish(engine, true, "The resistance cleared the square and the Directorate relay has gone silent.", "signal_off")
		return
	var intruder := _nearest_ground_squad(engine, objective.point, 10.0)
	var guards_alive: bool = _any_named_alive(engine, objective.guards) or _assault_guards.get(stage, []).any(func(tag): return engine.units.has(tag))
	if guards_alive:
		if not intruder.is_empty():
			for id in objective.guards:
				var guard_unit := _named(engine, id)
				if not guard_unit.is_empty() and guard_unit.orders.is_empty():
					engine.issue_command([guard_unit.tag], "attack_move", intruder.pos)
			for guard_tag in _assault_guards.get(stage, []):
				var extra_guard: Dictionary = engine.units.get(guard_tag, {})
				if not extra_guard.is_empty() and extra_guard.orders.is_empty():
					engine.issue_command([guard_tag], "attack_move", intruder.pos)
		if not _squad_near(engine, UPRISING_PERIMETER, UPRISING_APPROACH_RADIUS) and _any_named_alive(engine, CHECKPOINTS.back().guards):
			return
		# Failsafe if the player sprinted past an earlier guard with pure Move all the way to the northern relay approach.
		stage = CHECKPOINTS.size() - 1
		return
	# Ranged units can clear a checkpoint without entering its center. The
	# defenders' defeat secures it; a second proximity gate strands the story
	# and withholds reinforcements from players continuing along the road.
	stage += 1
	if not objective.cue.is_empty():
		_join_survivors(engine, objective.cue, objective.point)
		_speak(engine, objective.cue)

func _start_uprising(engine) -> void:
	var gate := _named(engine, "resistance_gate")
	if not gate.is_empty():
		engine._remove_destroyed_unit(gate)
	for index in UPRISING_POSTS.size():
		var start := Vector2(102.5 + float(index % 2) * 1.9, 31.2 + floorf(float(index) / 2.0) * 1.8)
		var civilian: Dictionary = engine.spawn_unit("resistance_civilian", 1, start, "uprising_civilian_%d" % index)
		if index == 0:
			civilian["name"] = "Resistance Leader"
			civilian["uprising_leader"] = true
			civilian.max_hp = 185.0
			civilian.hp = 185.0
		civilian["campaign_autonomous"] = true
		civilian["campaign_ally"] = true
		civilian["weapon_cooldown"] = 0.05 + float(index) * 0.16
		engine.issue_command([civilian.tag], "attack_move", UPRISING_POSTS[index], 0, "", false, false, true)
		_uprising_civilians.append(civilian.tag)
	for entry in UPRISING_WAVE:
		var enemy: Dictionary = engine.spawn_unit(entry[0], 2, entry[1], "uprising_wave_%d" % _uprising_wave.size())
		if enemy.unit_type == "howitzer":
			enemy["name"] = "Directorate Patrol Vehicle"
			enemy.hp = 85.0
			enemy.max_hp = 85.0
		_tune_enemy(enemy)
		_uprising_counterattack.append(enemy.tag)
		_uprising_wave.append(enemy.tag)
	engine.issue_command(_uprising_counterattack, "attack_move", UPRISING_PERIMETER + Vector2(0, 2))
	for id in UPRISING_RELAY_DEFENDERS:
		var defender := _named(engine, id)
		if not defender.is_empty():
			_uprising_wave.append(defender.tag)
	_uprising_wave.append_array(_assault_guards.get(stage, []))
	var relay := _named(engine, "relay_hq")
	if not relay.is_empty():
		_uprising_wave.append(relay.tag)
	engine._refresh_vision()
	engine.notice.emit(1, "Vesper Gate citizens joined your squad as allied militia.", "info")
	_speak(engine, "uprising")

func _step_uprising(engine) -> void:
	var counterattack_alive: Array = _uprising_counterattack.filter(func(tag): return engine.units.has(tag))
	var survivors: Array = _uprising_wave.filter(func(tag): return engine.units.has(tag))
	if not _uprising_clear and survivors.is_empty() and engine.tick >= int(cue.end_tick):
		_uprising_clear = true
		return
	var squad_anchor: Dictionary = _named(engine, "captain_vale")
	for index in _uprising_civilians.size():
		var tag: int = _uprising_civilians[index]
		var civilian: Dictionary = engine.units.get(tag, {})
		if civilian.is_empty() or civilian.attack_state == "windup":
			continue
		var target := _uprising_ally_target(engine, civilian, counterattack_alive, squad_anchor)
		if not target.is_empty():
			var current_order: Dictionary = civilian.orders.front() if not civilian.orders.is_empty() else {}
			if current_order.get("type") != "attack_target" or int(current_order.get("target_tag", 0)) != target.tag:
				engine.issue_command([tag], "attack_target", target.pos, target.tag, "", false, false, true)
			continue
		if not squad_anchor.is_empty():
			var escort_pos: Vector2 = squad_anchor.pos + UPRISING_ESCORT_OFFSETS[index % UPRISING_ESCORT_OFFSETS.size()]
			escort_pos = engine._clamp_to_walkable(escort_pos, float(civilian.radius))
			if civilian.pos.distance_to(escort_pos) > 2.6:
				var current_order: Dictionary = civilian.orders.front() if not civilian.orders.is_empty() else {}
				var goal_moved: bool = current_order.get("type") != "attack_move" or Vector2(current_order.get("target_pos", Vector2.INF)).distance_to(escort_pos) > 2.0
				if civilian.orders.is_empty() or goal_moved:
					engine.issue_command([tag], "attack_move", escort_pos, 0, "", false, false, true)

func _uprising_ally_target(engine, civilian: Dictionary, counterattack_alive: Array, squad_anchor: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -INF
	if not counterattack_alive.is_empty():
		for tag in counterattack_alive:
			var enemy: Dictionary = engine.units[tag]
			var score: float = (4.0 if enemy.attributes.has("Armored") else 0.0) - Vector2(civilian.pos).distance_to(Vector2(enemy.pos)) * 0.65
			if score > best_score:
				best_score = score
				best = enemy
		return best
	var anchor_pos: Vector2 = squad_anchor.pos if not squad_anchor.is_empty() else civilian.pos
	for candidate in engine.query_units_in_radius(anchor_pos, 22.0):
		if candidate.owner != 2 or candidate.hp <= 0.0 or not engine.can_see_unit(1, candidate):
			continue
		var armed_bonus: float = 0.0 if candidate.is_structure and not candidate.get("armed_structure", false) else 35.0
		if candidate.id == "relay_hq":
			armed_bonus = 12.0
		var score: float = armed_bonus - Vector2(civilian.pos).distance_to(Vector2(candidate.pos)) * 0.8
		if score > best_score:
			best_score = score
			best = candidate
	return best

func _join_survivors(engine, id: String, rally: Vector2) -> void:
	if not REINFORCEMENTS.has(id):
		return
	var group: Dictionary = REINFORCEMENTS[id]
	var tags: Array[int] = []
	for unit_type in group.units:
		var point: Vector2 = group.point + Vector2(tags.size() * 2.0, 0)
		var unit: Dictionary = engine.spawn_unit(unit_type, 1, point, "survivor_%s_%d" % [id, tags.size()])
		tags.append(unit.tag)
	engine.issue_command(tags, "move", rally)
	troops_joined += tags.size()
	engine.notice.emit(1, "%d survivors joined your squad." % tags.size(), "info")

func _is_ground_squad(unit: Dictionary) -> bool:
	return unit.owner == 1 and not unit.get("campaign_scripted", false) and not unit.get("campaign_autonomous", false) and not unit.is_structure and not unit.is_worker and unit.flight_height <= 0.0 and not unit.has("embarked_in")

func _nearest_ground_squad(engine, point: Vector2, radius: float) -> Dictionary:
	var nearest := {}
	var nearest_distance := radius * radius
	for unit in engine.query_units_in_radius(point, radius):
		var distance: float = unit.pos.distance_squared_to(point)
		if _is_ground_squad(unit) and distance <= nearest_distance:
			nearest = unit
			nearest_distance = distance
	return nearest

func _squad_near(engine, point: Vector2, radius: float) -> bool:
	return not _nearest_ground_squad(engine, point, radius).is_empty()

func _pickup_near(engine, point: Vector2, radius: float, require_walkable_contact: bool = false) -> bool:
	# Research and resource pickups are credited on contact, including workers.
	# Embarked, incapacitated and scripted actors cannot collect items remotely.
	for unit in engine.query_units_in_radius(point, radius):
		if unit.owner == 1 and unit.hp > 0 and not unit.is_structure and unit.flight_height <= 0.0 \
				and not unit.has("embarked_in") and not unit.get("gas_extracting", false) \
				and not unit.get("campaign_scripted", false) and not unit.get("campaign_incapacitated", false) \
				and unit.pos.distance_squared_to(point) <= radius * radius \
				and (not require_walkable_contact or engine._has_clear_line_of_walk(unit.pos, point, unit.radius, unit.get("cliff_walk", false))):
			return true
	return false

func _named(engine, id: String) -> Dictionary:
	return engine.units.get(tags_by_id.get(id, 0), {})

func _any_named_alive(engine, ids: Array) -> bool:
	for id in ids:
		if engine.units.has(tags_by_id.get(id, 0)):
			return true
	return false

func _reserve(engine, unit: Dictionary) -> void:
	if unit.is_empty():
		return
	if not unit.is_structure:
		engine.issue_command([unit.tag], "hold_position")
	unit["campaign_scripted"] = true
	unit["campaign_reserve"] = true

func _release_reserves(engine, tags: Array, new_owner: int = -1) -> void:
	var joined := 0
	var transferred := false
	for tag in tags:
		var unit: Dictionary = engine.units.get(tag, {})
		if unit.is_empty():
			continue
		if new_owner >= 0 and unit.owner != new_owner:
			engine._clear_controlled_unit_orders(unit)
			unit.owner = new_owner
			apply_refits(unit)
			transferred = true
		unit.erase("campaign_scripted")
		unit.erase("campaign_reserve")
		unit.erase("campaign_stranded")
		if not unit.is_structure:
			joined += 1
			engine.issue_command([tag], "stop")
	troops_joined += joined
	engine._recompute_supplies()
	if transferred:
		engine.nav_dirty = true
		engine._rebuild_spatial_grid()
		engine._refresh_vision()

func _spawn_force(engine, owner: int, origin: Vector2, composition: Dictionary) -> Array[int]:
	var tags: Array[int] = []
	for unit_type in composition:
		for _i in int(composition[unit_type]):
			var index := tags.size()
			var point := origin + Vector2(float(index % 5 - 2), float(index / 5)) * 2.1
			var unit: Dictionary = engine.spawn_unit(unit_type, owner, point)
			_tune_enemy(unit)
			tags.append(unit.tag)
	return tags

func _step_recovery(engine) -> void:
	var hub := _named(engine, "recovery_hub")
	if hub.is_empty():
		_finish(engine, false, "The White Ridge staging base was lost.")
		return
	_collect_supply_caches(engine, CACHE_SITES)
	if camp_siege_tags.is_empty() and engine.tick >= 34 * _tick_rate:
		var attackers := {"rifleman": 3}
		match difficulty:
			"casual": attackers = {"rifleman": 1}
			"hard": attackers = {"rifleman": 3, "breacher": 1}
			"brutal": attackers = {"rifleman": 5, "breacher": 1}
		camp_siege_tags = _spawn_force(engine, 2, Vector2(44, 114), attackers)
		engine.issue_command(camp_siege_tags, "attack_move", CAMP_BEACON)
		if _any_named_alive(engine, CAMP_UNITS):
			_speak(engine, "camp_siege")
	var siege_over := not camp_siege_tags.is_empty() and not camp_siege_tags.any(func(tag): return engine.units.has(tag))
	if not camp_rescued and siege_over and _any_named_alive(engine, CAMP_UNITS) and _squad_near(engine, CAMP_BEACON, 8.0):
		camp_rescued = true
		_release_reserves(engine, CAMP_UNITS.map(func(id): return tags_by_id[id]))
		_speak(engine, "camp_rescued")
	if waves_sent < RAIDS.size() and engine.tick >= _scaled_time(RAIDS[waves_sent].at) * _tick_rate and not _named(engine, "dig_hall").is_empty():
		var attackers := _spawn_force(engine, 2, Vector2(32, 71), _wave_composition(RAIDS[waves_sent].units))
		waves_sent += 1
		engine.issue_command(attackers, "attack_move", hub.pos)
		engine.notice.emit(1, "Directorate patrol moving toward the staging base.", "warn")
	if stage == 0 and not _any_named_alive(engine, DIG_TARGETS):
		stage = 1
		_speak(engine, "dig_exposed")
	if stage == 1 and _pickup_near(engine, DIG_SITE, ARTIFACT_PICKUP_RADIUS):
		stage = 2
		_finish(engine, true, "The White Ridge artifact was secured.", "dig_secured")

func _step_defense(engine) -> void:
	var outpost := _named(engine, "evac_hub")
	if outpost.is_empty():
		for unit in engine.units.values():
			if unit.owner == 1 and unit.is_structure and unit.hp > 0.0:
				outpost = unit
				break
	if outpost.is_empty():
		_finish(engine, false, "All of your buildings were destroyed.")
		return
	_collect_supply_caches(engine, DEFENSE_CACHE_SITES)
	_recover_artifacts(engine)
	_step_stranded_squads(engine, outpost.pos)
	if difficulty in ["hard", "brutal"]:
		_step_defense_escalation(engine, outpost.pos)
	if waves_sent < WAVES.size() and engine.tick >= int(WAVES[waves_sent].at) * _tick_rate:
		_send_wave(engine, outpost.pos)
	if rescue_tag == 0 and engine.tick >= RESCUE_AT * _tick_rate:
		var ship: Dictionary = engine.spawn_unit("rampart_transport", 1, RESCUE_ENTRY, "rescue_rampart")
		rescue_tag = ship.tag
		engine.issue_command([rescue_tag], "move", LANDING_ZONE)
		ship["campaign_scripted"] = true
		_speak(engine, "inbound")
	elif rescue_tag != 0:
		var ship: Dictionary = engine.units.get(rescue_tag, {})
		if ship.is_empty():
			_finish(engine, false, "The rescue ship was shot down.")
		elif ship.pos.distance_squared_to(LANDING_ZONE) <= 4.0:
			_finish(engine, true, "The rescue ship reached the landing zone.", "rescued")

func _collect_supply_caches(engine, sites: Array) -> void:
	for index in sites.size():
		var cache: Dictionary = sites[index]
		if not cache_claimed.has(index) and _squad_near(engine, cache.point, 2.8):
			cache_claimed[index] = true
			engine.players[1].crystal += cache.crystal
			engine.players[1].aether += cache.aether
			engine.notice.emit(1, "Supplies recovered: +%d %s." % [maxi(cache.crystal, cache.aether), "crystal" if cache.crystal > 0 else "aether"], "info")

func _step_stranded_squads(engine, outpost: Vector2) -> void:
	for index in squads.size():
		var squad: Dictionary = squads[index]
		var site: Dictionary = STRANDED_SQUADS[index]
		if squad.state == "waiting" and engine.tick >= int(site.at) * _tick_rate:
			squad.tags = _spawn_force(engine, 1, site.point + Vector2(1, 0), {"rifleman": 3, "triage_specialist": 1})
			squad.deadline = engine.tick + MILITIA_RESCUE_WINDOW_SECONDS * _tick_rate
			for tag in squad.tags:
				_reserve(engine, engine.units[tag])
				engine.units[tag]["campaign_stranded"] = true
				engine.units[tag]["rescue_cover_until"] = squad.deadline
			squad.ambush = _spawn_force(engine, 2, site.approach, _stranded_guards(index))
			engine.issue_command(squad.ambush, "attack_move", site.point)
			engine._recompute_supplies()
			squad.state = "stranded"
			engine.notice.emit(1, "Distress call near the %s. The militia can hold for %d minutes." % [site.direction, MILITIA_RESCUE_WINDOW_SECONDS / 60], "warn")
			_speak(engine, site.cue)
		if squad.state != "stranded":
			continue
		if not squad.tags.any(func(tag): return engine.units.has(tag)):
			squad.state = "lost"
			var survivors: Array = squad.ambush.filter(func(tag):
				return engine.units.get(tag, {}).get("owner", 0) == 2)
			var message := "The Brood overran the militia near the %s." % site.direction
			if not survivors.is_empty():
				engine.issue_command(survivors, "attack_move", outpost)
				message += " The attackers are moving toward the outpost."
			engine.notice.emit(1, message, "warn")

func on_player_hit_enemy(engine, target_tag: int) -> void:
	if mission_index != DEFENSE or status != "playing":
		return
	for squad in squads:
		if squad.state != "stranded" or target_tag not in squad.ambush:
			continue
		if not squad.tags.any(func(tag): return engine.units.has(tag)):
			return
		squad.state = "rescued"
		squads_rescued += 1
		for tag in squad.tags:
			if engine.units.has(tag):
				engine.units[tag].erase("rescue_cover_until")
		_release_reserves(engine, squad.tags)
		engine.notice.emit(1, "Militia reinforcements have joined your army.", "info")
		engine.militia_recruited.emit(1)
		return

func _stranded_guards(index: int) -> Dictionary:
	var guards := {"skitterling": 4}
	if index == 0:
		return guards
	if difficulty != "casual":
		guards["bile_crawler"] = index
	if difficulty in ["hard", "brutal"]:
		guards.skitterling += index * 2
		guards.bile_crawler += 1
	if difficulty == "brutal":
		guards["blight_hurler"] = index
	return guards

func _recover_artifacts(engine) -> void:
	for artifact in artifacts:
		if artifact.collected:
			continue
		if _pickup_near(engine, artifact.point, ARTIFACT_PICKUP_RADIUS):
			artifact.collected = true
			engine.notice.emit(1, "Research artifact collected.", "info")

func _scaled_time(seconds: int) -> int:
	match difficulty:
		"casual": return roundi(seconds * 1.08)
		"hard": return roundi(seconds * 0.9)
		"brutal": return roundi(seconds * 0.82)
	return seconds

func _wave_composition(original: Dictionary) -> Dictionary:
	var result := {}
	for unit_type in original:
		var count: int = original[unit_type]
		match difficulty:
			"casual":
				if unit_type in ["needlewing", "carapace_bulwark", "blight_hurler"]:
					continue
				count = maxi(1, ceili(count * 0.6))
			"hard": count = ceili(count * 1.18) if unit_type != "blight_hurler" else count
			"brutal": count = ceili(count * 1.35) if unit_type != "blight_hurler" else count
		result[unit_type] = count
	return result

func _step_defense_escalation(engine, target: Vector2) -> void:
	var brutal := difficulty == "brutal"
	var elapsed: int = engine.tick / _tick_rate
	var breach_times := [410, 710, 1010] if brutal else [575, 915]
	if _breaches < breach_times.size() and elapsed >= int(breach_times[_breaches]):
		var point := Vector2(154, 111) if _breaches % 2 == 0 else Vector2(143, 146)
		_breaches += 1
		var attackers := _spawn_force(engine, 2, point, {"skitterling": 6, "bile_crawler": 2} if brutal else {"skitterling": 5})
		engine.issue_command(attackers, "attack_move", target)
		engine.notice.emit(1, "Brood drop inside the perimeter.", "warn")
	if brutal and elapsed >= TUNNEL_AT and _tunnel_tag == 0:
		var tunnel: Dictionary = engine.spawn_unit("tunnel_mouth", 2, Vector2(150, 97), "assault_tunnel")
		_tunnel_tag = tunnel.tag
		_next_tunnel_wave = elapsed + 6
		engine.notice.emit(1, "Brood tunnel detected on the eastern ridge.", "warn")
	if _tunnel_tag != 0 and engine.units.has(_tunnel_tag) and elapsed >= _next_tunnel_wave:
		var attackers := _spawn_force(engine, 2, Vector2(151, 102), {"skitterling": 4, "bile_crawler": 1})
		engine.issue_command(attackers, "attack_move", target)
		_next_tunnel_wave = elapsed + 20

func _send_wave(engine, target: Vector2) -> void:
	var wave: Dictionary = WAVES[waves_sent]
	waves_sent += 1
	last_wave_size = 0
	for lane in wave.lanes:
		var composition := _wave_composition(lane[1])
		if composition.is_empty():
			continue
		var origin: Vector2 = WAVE_LANES[lane[0]]
		if lane[0] == 0 and difficulty in ["hard", "brutal"]:
			origin.y -= 5
		var tags := _spawn_force(engine, 2, origin, composition)
		last_wave_size += tags.size()
		engine.issue_command(tags, "attack_move", target)
	if difficulty == "brutal" and waves_sent in [3, 5, 12, 15]:
		var flank := _spawn_force(engine, 2, Vector2(161, 65), {"needlewing": 4})
		last_wave_size += flank.size()
		engine.issue_command(flank, "attack_move", target)
	if waves_sent == 4:
		_speak(engine, "pressure")
	elif waves_sent == WAVES.size():
		_speak(engine, "last_wave")

func _finish(engine, won: bool, message: String, final_cue: String = "") -> void:
	var was_playing := status == "playing"
	status = "victory" if won else "defeat"
	reason = message
	engine.paused = true
	if final_cue.is_empty():
		cue.clear()
	else:
		_speak(engine, final_cue)
	if won and not run_profile.is_empty():
		var result := snapshot(engine)
		saved_result = save_completion(mission_index, result.get("brood_research", 0), result.get("concord_research", 0), result)
	if was_playing and engine != null and engine.has_signal("mission_ended") and engine.campaign == self:
		engine.emit_signal("mission_ended", won)

func _marker(point: Vector2, label: String, bonus: bool = false, kind: String = "") -> Dictionary:
	return {"point": [point.x, point.y], "label": label, "bonus": bonus, "kind": kind}

func snapshot(engine, viewer: int = 0) -> Dictionary:
	var markers: Array[Dictionary] = []
	var primary := ""
	var bonus := ""
	var bonus_done := 0
	var bonus_total := 0
	var next_wave_in := -1
	var rescue_in := -1
	var extra := ""
	var extra_done := 0
	var extra_total := 0
	var mission_note := ""
	if mission_index == ASSAULT:
		var objective: Dictionary = CHECKPOINTS[mini(stage, CHECKPOINTS.size() - 1)]
		primary = objective.title
		var objective_point: Vector2 = objective.point
		if stage == CHECKPOINTS.size() - 1 and not _uprising_clear:
			if _uprising_civilians.is_empty():
				primary = "Advance to the relay perimeter"
				objective_point = UPRISING_PERIMETER
			elif _uprising_counterattack.any(func(tag): return engine.units.has(tag)):
				primary = "Repel the Directorate counterattack"
				objective_point = UPRISING_PERIMETER
		markers.append(_marker(objective_point, primary, false, "checkpoint"))
		var vale := _named(engine, "captain_vale")
		mission_note = "Keep Captain Vale alive"
		if not vale.is_empty():
			mission_note += "  •  %d/%d HP" % [ceili(vale.hp), int(vale.max_hp)]
			markers.append(_marker(vale.pos, "Captain Vale", false, "hero"))
		bonus = "Destroy Directorate statues"
		bonus_total = STATUES.size()
		for id in STATUES:
			var statue: Dictionary = engine.units.get(tags_by_id.get(id, 0), {})
			if statue.is_empty():
				bonus_done += 1
			else:
				markers.append(_marker(statue.pos, "Directorate statue", true))
	elif mission_index == RECOVERY:
		primary = "Destroy the Directorate dig base" if stage == 0 else "Secure the exposed artifact"
		markers.append(_marker(DIG_SITE, primary, false, "artifact" if stage == 1 else ""))
		bonus = "Rescue the militia outpost"
		bonus_total = 1
		bonus_done = int(camp_rescued)
		if not camp_rescued and _any_named_alive(engine, CAMP_UNITS):
			markers.append(_marker(CAMP_BEACON, "Militia outpost", true))
		mission_note = "Research Module unlocks Triage Specialists"
	elif mission_index == DEFENSE:
		rescue_in = maxi(0, ceili(float(RESCUE_AT * _tick_rate - engine.tick) / _tick_rate))
		if viewer == 0 and waves_sent < WAVES.size():
			next_wave_in = ceili(float(int(WAVES[waves_sent].at) * _tick_rate - engine.tick) / _tick_rate)
		primary = "Hold the outpost until rescue arrives" if rescue_tag == 0 else "Protect the landing zone"
		mission_note = "Keep at least one building standing until rescue lands"
		if rescue_tag != 0:
			markers.append(_marker(LANDING_ZONE, "Landing zone"))
		bonus = "Rescue stranded squads"
		bonus_done = squads_rescued
		bonus_total = squads.size()
		for index in squads.size():
			var squad: Dictionary = squads[index]
			if squad.state == "stranded":
				var marker := _marker(STRANDED_SQUADS[index].point, "Rescue militia", true)
				marker["cover_seconds"] = maxi(0, ceili(float(squad.deadline - engine.tick) / _tick_rate))
				markers.append(marker)
		extra = "Collect research artifacts"
		extra_total = artifacts.size()
		for artifact in artifacts:
			if artifact.collected:
				extra_done += 1
			else:
				markers.append(_marker(artifact.point, "Recover artifact", true, "artifact"))
	elif mission_index == EVACUATION:
		var objective := evacuation.objectives(engine, self)
		primary = objective.primary
		mission_note = objective.note
		markers.append_array(objective.markers)
		bonus = "Collect chrysalis samples"
		bonus_done = evacuation.samples_collected.size()
		bonus_total = Evacuation.SAMPLES.size()
		extra = "Clear Brood nests and hives"
		extra_total = Evacuation.BROOD_BASES.size()
		for id in Evacuation.BROOD_BASES:
			if _named(engine, id).is_empty():
				extra_done += 1
	elif mission_index == QUARANTINE:
		primary = "Clear the infestation  %d/%d" % [quarantine.cleared, Quarantine.TARGETS]
		mission_note = "Defend the settlement" if quarantine.night else "Clear the streets before nightfall"
		if quarantine.carriers_announced or quarantine.carriers_killed > 0:
			bonus = "Destroy the Mireweavers"
			bonus_done = quarantine.carriers_killed
			bonus_total = Quarantine.CARRIERS.size()
			for id in Quarantine.CARRIERS:
				var carrier := _named(engine, id)
				if not carrier.is_empty() and (viewer == 0 or engine.can_see_unit(viewer, carrier)):
					markers.append(_marker(carrier.pos, "Mireweaver", true))
	elif frontier != null:
		var objective := frontier.objectives(engine, self)
		primary = objective.primary
		mission_note = objective.note
		bonus = objective.bonus
		bonus_done = objective.bonus_done
		bonus_total = objective.bonus_total
		markers.append_array(objective.markers)
	elif remaining != null:
		var objective := remaining.objectives(engine, self)
		primary = objective.primary
		mission_note = objective.note
		bonus = objective.bonus
		bonus_done = objective.bonus_done
		bonus_total = objective.bonus_total
		markers.append_array(objective.markers)
	elif operation != null or contract != null:
		var objective: Dictionary = operation.objectives(engine, self) if operation != null else contract.objectives(engine, self)
		primary = objective.primary
		mission_note = objective.note
		bonus = objective.bonus
		bonus_done = objective.bonus_done
		bonus_total = objective.bonus_total
		extra = objective.extra
		extra_done = objective.extra_done
		extra_total = objective.extra_total
		markers.append_array(objective.markers)
	var supply_caches := CACHE_SITES if mission_index == RECOVERY else DEFENSE_CACHE_SITES if mission_index == DEFENSE else []
	for index in supply_caches.size():
		if not cache_claimed.has(index):
			var cache: Dictionary = supply_caches[index]
			var crystal: bool = cache.crystal > 0
			var marker := _marker(cache.point, "Crystal cache" if crystal else "Aether cache", true, "cache")
			marker["pickup"] = "crystal_cache" if crystal else "aether_cache"
			markers.append(marker)
	if viewer != 0:
		markers = markers.filter(func(marker):
			if viewer == 1 and marker.kind == "checkpoint":
				return true
			var visible: bool = engine.can_see_position(viewer, Vector2(marker.point[0], marker.point[1]))
			if not visible and viewer == 1 and marker.kind == "train":
				marker["minimap_only"] = true
				return true
			return visible
		)
	var public_cue := {}
	if not cue.is_empty() and engine.tick < int(cue.end_tick):
		public_cue = cue.duplicate()
		var point: Vector2 = public_cue.point
		public_cue.point = [point.x, point.y] if point.is_finite() else []
	var result := {
		"mission": mission_index + 1, "title": MISSIONS[mission_index].title, "difficulty": difficulty,
		"mutators": selected_mutators(),
		"status": status, "reason": reason, "primary": primary, "stage": stage,
		"stage_total": CHECKPOINTS.size() if mission_index == ASSAULT else 2 if mission_index in [RECOVERY, EVACUATION] else 0,
		"troops_joined": troops_joined,
		"bonus": bonus, "bonus_done": bonus_done, "bonus_total": bonus_total,
		"extra": extra, "extra_done": extra_done, "extra_total": extra_total, "mission_note": mission_note,
		"caches_claimed": cache_claimed.size(),
		"waves_sent": waves_sent, "wave_total": WAVES.size() if mission_index == DEFENSE else 0,
		"last_wave_size": last_wave_size,
		"rescue_in": rescue_in, "rescue_tag": rescue_tag,
		"markers": markers, "cue": public_cue, "cue_history": cue_history.duplicate(),
	}
	if viewer == 0:
		result["next_wave_in"] = next_wave_in
	if mission_index == DEFENSE:
		result["concord_research"] = extra_done
	if frontier != null:
		result.merge(frontier.telemetry(engine, self))
	if operation != null:
		result.merge(operation.research_rewards(self))
	if contract != null:
		result.merge(contract.telemetry(self))
	if remaining != null:
		result.merge(remaining.telemetry())
	if evacuation != null:
		result["colonists_safe"] = evacuation.safe
		result["colonists_lost"] = evacuation.lost
		result["convoys_sent"] = evacuation.convoys_sent
		result["convoy_tag"] = evacuation.truck_tag
		result["brood_research"] = evacuation.samples_collected.size()
		if viewer == 0:
			result["convoy_attacks_sent"] = evacuation.attacks_sent
	if quarantine != null:
		result["quarantine_night"] = quarantine.night
		result["quarantine_cycle"] = quarantine.night_number if quarantine.night else quarantine.night_number + 1
		result["quarantine_phase_in"] = quarantine.seconds_left(engine)
		result["infestation_cleared"] = quarantine.cleared
		result["brood_research"] = quarantine.carriers_killed
	return result
