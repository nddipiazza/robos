extends RefCounted

# RTSCoopMission.gd — 26:00 "Broken Wheel" Sanctuary Holdout Director (The Lantern Vault)
#
# Implements:
# - 26:00 (1,560 game-second) holdout clock running at 1.4x Faster (~18m 34s real human time) across all difficulties
# - 1 rolled enemy race (Meridian Directorate, Gnarl Brood, or Aurelian Concord) + 1 fixed sub-composition archetype
# - Tech Level 1–7 & Strength Level 1–7 (600 -> 9,600 resource budget) wave synthesis
# - Pattern A / Pattern B wave & boss script:
#     * Waves 1–6 (3:00–8:15) surge up the SW Main Ramp, breaching its rocks (+ 1st Vault Borer at 8:15)
#     * 9:00 Side-Rock Breakers smash NW/SE 2,000-HP lane rocks & auto-reveal all 3 Rift Monoliths
#     * 13:45 SE Vault Borer, followed by NW at 15:45 (B) or 16:55 (A)
#     * 15:00–16:55 NE Broken Bridge chasm air/Nemesis assault + Central Hub drop phase
#     * 20:00 SW Vault Borer return in Pattern B
#     * 20:45–21:30 Mass Central Hub 4-zone drop / warp-in blitz
#     * 22:30 Simultaneous Double Vault Borer cross-fire (NW & SE)
#     * 24:40 Final Three-Front Climax Wave (Tech 5/6/7, Strength 5/5/7 + Major Hybrids)
#     * 26:00 Victory trigger (no early skip even if all 4 outer bases are razed)
# - Outer spoke bases matched to rolled enemy race with forward static-defense creep (halted per lane when cleared)
# - Rift Monoliths: hidden in fog until within 37.5 world units (15 tiles) or 9:00; cast psionic storms below 50% HP

const Mutators = preload("res://scripts/engine/RTSCoopMutators.gd")
const CoopCommanders = preload("res://scripts/engine/RTSCoopCommanders.gd")
const LadderRules = preload("res://scripts/engine/RTSLadderRules.gd")
const TEMPLE_TYPE := "lantern_temple"
const RAIDERS := 3
const MISSION_DURATION := 1560.0
const MONOLITH_REVEAL_TIME := 540.0
const MONOLITH_REVEAL_DIST := 37.5
const MONOLITH_STORM_RANGE := 23.0
const LANE_ROCK_BREAK_SECONDS := 4
const MAIN_RAMP_ROCK_IDS := ["sw_west_lane_rock", "sw_east_lane_rock"]
const CRYSTAL_GATHER_SECONDS := 3.0
const CRYSTAL_LEAVE_SECONDS := 1.1
const BORER_WARNING_SECONDS := 4
const BORER_STORM_SECONDS := 4
const BORER_BLAST_INTERVAL_SECONDS := 9
const BORER_BLAST_RADIUS := 8.0
const BORER_BLAST_DAMAGE := 225.0
# Temple of the Past's Co-op map overrides each siege missile to 2 base damage.
const BORER_TEMPLE_BOLT_DAMAGE := 2.0
const RAIDER_RESEARCH := [
	{"at": 0.0, "weapons": 1, "armor": 1, "infantry_armor": 1},
	{"at": 600.0, "weapons": 2, "armor": 1, "infantry_armor": 1},
	{"at": 900.0, "weapons": 2, "armor": 2, "infantry_armor": 2},
	{"at": 1200.0, "weapons": 3, "armor": 3, "infantry_armor": 2},
	{"at": 1800.0, "weapons": 3, "armor": 3, "infantry_armor": 3},
]
const RAIDER_WEAPON_TRACKS := ["infantry_weapons", "vehicle_weapons", "ship_weapons", "brood_melee",
	"brood_missiles", "brood_air_weapons", "concord_ground_weapons", "concord_air_weapons"]
const RAIDER_ARMOR_TRACKS := ["vehicle_plating", "ship_armor", "brood_carapace", "brood_air_armor",
	"concord_ground_armor", "concord_air_armor", "concord_shields"]

const DIFFICULTIES := {
	"easy": {
		"label": "Casual", "sim_speed": 1.4, "temple_hp": 5000.0, "monolith_hp": 2000.0,
		"tech_cap": 3, "str_cap": 3, "str_delta": -2, "early_shift": 90.0,
		"damage": 0.72, "health": 0.80, "hybrid_scale": 0.40, "boss_scale": 0.45, "max_upgrades": 0,
	},
	"medium": {
		"label": "Normal", "sim_speed": 1.4, "temple_hp": 5000.0, "monolith_hp": 2500.0,
		"tech_cap": 5, "str_cap": 4, "str_delta": -1, "early_shift": 60.0,
		"damage": 0.88, "health": 0.92, "hybrid_scale": 0.65, "boss_scale": 0.65, "max_upgrades": 1,
	},
	"hard": {
		"label": "Hard", "sim_speed": 1.4, "temple_hp": 5000.0, "monolith_hp": 3800.0,
		"tech_cap": 6, "str_cap": 6, "str_delta": 0, "early_shift": 30.0,
		"damage": 1.0, "health": 1.0, "hybrid_scale": 0.85, "boss_scale": 0.85, "max_upgrades": 2,
	},
	"brutal": {
		"label": "Brutal", "sim_speed": 1.4, "temple_hp": 5000.0, "monolith_hp": 6000.0,
		"tech_cap": 7, "str_cap": 7, "str_delta": 0, "early_shift": 0.0,
		"damage": 1.08, "health": 1.08, "hybrid_scale": 1.0, "boss_scale": 1.0, "max_upgrades": 3,
	},
}

const STRENGTH_BUDGETS := [0, 600, 1200, 2100, 3200, 5000, 7200, 9600]

const DEFAULT_LANES := {
	"SW": {
		"name": "Southwest Main Ramp", "entry": Vector2(24, 456), "battery": Vector2(146, 334),
		"formation": Vector2(0.707, 0.707), "rock_id": "", "air_only": false,
		"base_anchor": Vector2(52, 428),
		"creep_slots": [Vector2(96, 384), Vector2(116, 364), Vector2(138, 342), Vector2(154, 326)],
	},
	"NW": {
		"name": "Northwest Causeway", "entry": Vector2(24, 24), "battery": Vector2(148, 144),
		"formation": Vector2(0.707, -0.707), "rock_id": "nw_lane_rock", "air_only": false,
		"base_anchor": Vector2(52, 52),
		"creep_slots": [Vector2(88, 86), Vector2(106, 104), Vector2(122, 120)],
	},
	"SE": {
		"name": "Southeast Causeway", "entry": Vector2(456, 456), "battery": Vector2(336, 332),
		"formation": Vector2(0.707, -0.707), "rock_id": "se_lane_rock", "air_only": false,
		"base_anchor": Vector2(428, 428),
		"creep_slots": [Vector2(392, 388), Vector2(376, 372), Vector2(360, 356)],
	},
	"NE": {
		"name": "Northeast Broken Bridge", "entry": Vector2(454, 26), "battery": Vector2(380, 100),
		"formation": Vector2(0.707, 0.707), "rock_id": "", "air_only": true,
		"base_anchor": Vector2(426, 54), "creep_slots": [],
	},
}

const DEFAULT_DROP_ZONES := [
	Vector2(138, 226), # Behind P1 West mineral line
	Vector2(252, 344), # Behind P2 South mineral line
	Vector2(296, 184), # NE broken cliff lip behind Temple
	Vector2(208, 270), # Open Central Hub plaza between P1 & P2
]

const ARCHETYPES := [
	{
		"id": "directorate_bio", "faction": "humans", "name": "Directorate Bio Vanguard",
		"tiers": [
			["rifleman"],
			["rifleman", "triage_specialist"],
			["rifleman", "triage_specialist", "breacher"],
			["rifleman", "breacher", "torchguard"],
			["breacher", "torchguard", "triage_specialist", "shade_agent"],
			["breacher", "warden_walker", "triage_specialist", "night_harrier"],
			["breacher", "warden_walker", "dreadnought"],
		],
		"air": ["kestrel_interceptor", "night_harrier", "dreadnought"],
		"drop": ["rifleman", "breacher", "torchguard"],
	},
	{
		"id": "directorate_mech", "faction": "humans", "name": "Directorate Siege Armor",
		"tiers": [
			["rifleman", "cinder_runner"],
			["cinder_runner", "rail_skimmer"],
			["rail_skimmer", "warden_walker", "howitzer"],
			["rail_skimmer", "warden_walker", "howitzer"],
			["warden_walker", "howitzer", "atlas_walker"],
			["howitzer", "atlas_walker", "sky_sentry"],
			["atlas_walker", "howitzer", "dreadnought"],
		],
		"air": ["kestrel_interceptor", "sky_sentry", "dreadnought"],
		"drop": ["cinder_runner", "rail_skimmer", "warden_walker"],
	},
	{
		"id": "directorate_sky", "faction": "humans", "name": "Directorate Shadow Fleet",
		"tiers": [
			["rifleman"],
			["rifleman", "ridge_scout"],
			["breacher", "kestrel_interceptor"],
			["breacher", "kestrel_interceptor", "night_harrier"],
			["shade_agent", "kestrel_interceptor", "night_harrier"],
			["kestrel_interceptor", "night_harrier", "dreadnought"],
			["night_harrier", "dreadnought"],
		],
		"air": ["kestrel_interceptor", "night_harrier", "dreadnought"],
		"drop": ["rifleman", "ridge_scout", "shade_agent"],
	},
	{
		"id": "brood_swarm", "faction": "monsters", "name": "Ravaging Swarm Brood",
		"tiers": [
			["skitterling"],
			["skitterling", "sporeburst"],
			["skitterling", "sporeburst", "bile_crawler"],
			["skitterling", "sporeburst", "blight_hurler"],
			["skitterling", "sporeburst", "blight_hurler", "needlewing"],
			["skitterling", "sporeburst", "carapace_bulwark", "mireweaver"],
			["skitterling", "carapace_bulwark", "brood_siege_flyer"],
		],
		"air": ["needlewing", "corrosion_flyer", "brood_siege_flyer"],
		"drop": ["skitterling", "sporeburst", "bile_crawler"],
	},
	{
		"id": "brood_tunnel", "faction": "monsters", "name": "Subterranean Siege Brood",
		"tiers": [
			["skitterling"],
			["bile_crawler"],
			["bile_crawler", "blight_hurler"],
			["bile_crawler", "rupture_crawler", "blight_hurler"],
			["bile_crawler", "blight_hurler", "spine_ambusher"],
			["rupture_crawler", "blight_hurler", "spine_ambusher", "siphon_wyrm"],
			["carapace_bulwark", "spine_ambusher", "brood_siege_flyer"],
		],
		"air": ["needlewing", "corrosion_flyer", "brood_siege_flyer"],
		"drop": ["bile_crawler", "blight_hurler", "rupture_crawler"],
	},
	{
		"id": "brood_sky", "faction": "monsters", "name": "Devouring Sky Brood",
		"tiers": [
			["skitterling"],
			["skitterling", "bile_crawler"],
			["skitterling", "needlewing"],
			["needlewing", "corrosion_flyer"],
			["needlewing", "corrosion_flyer", "blight_hurler"],
			["needlewing", "corrosion_flyer", "siphon_wyrm", "brood_siege_flyer"],
			["corrosion_flyer", "brood_siege_flyer", "carapace_bulwark"],
		],
		"air": ["needlewing", "corrosion_flyer", "brood_siege_flyer"],
		"drop": ["skitterling", "bile_crawler", "blight_hurler"],
	},
	{
		"id": "concord_legion", "faction": "aliens", "name": "Concord Templar Legion",
		"tiers": [
			["sunblade"],
			["sunblade", "skirmisher"],
			["sunblade", "skirmisher", "aegis_warden"],
			["sunblade", "skirmisher", "mirage_adept"],
			["sunblade", "storm_scribe", "lattice_archon"],
			["sunblade", "bastion_walker", "storm_scribe", "lattice_archon"],
			["lattice_archon", "bastion_walker", "spire_walker"],
		],
		"air": ["dawn_interceptor", "prism_ray", "fleet_carrier"],
		"drop": ["sunblade", "skirmisher", "aegis_warden"],
	},
	{
		"id": "concord_robotics", "faction": "aliens", "name": "Concord Colossus Phalanx",
		"tiers": [
			["sunblade"],
			["skirmisher"],
			["skirmisher", "bastion_walker"],
			["skirmisher", "bastion_walker"],
			["skirmisher", "bastion_walker", "spire_walker"],
			["bastion_walker", "rift_engine", "spire_walker"],
			["bastion_walker", "rift_engine", "spire_walker", "crownspire"],
		],
		"air": ["void_skimmer", "prism_ray", "fleet_carrier"],
		"drop": ["sunblade", "skirmisher", "bastion_walker"],
	},
	{
		"id": "concord_armada", "faction": "aliens", "name": "Concord Celestial Armada",
		"tiers": [
			["sunblade"],
			["skirmisher"],
			["skirmisher", "dawn_interceptor"],
			["dawn_interceptor", "prism_ray"],
			["dawn_interceptor", "prism_ray", "void_skimmer"],
			["prism_ray", "fleet_carrier"],
			["prism_ray", "fleet_carrier", "crownspire"],
		],
		"air": ["dawn_interceptor", "prism_ray", "fleet_carrier"],
		"drop": ["sunblade", "skirmisher", "mirage_adept"],
	},
]

const MINOR_HYBRIDS := ["rift_reaver", "rift_destroyer"]
const MAJOR_HYBRIDS := ["rift_behemoth", "rift_dominator"]
const ALL_ELITE_TYPES := ["rift_reaver", "rift_destroyer", "rift_behemoth", "rift_dominator", "rift_nemesis", "vault_borer"]
const COOP_NON_ELIMINATION_STRUCTURES := ["brood_growth_node", "stasis_ward", "bastion_turret", "projected_power_matrix"]

static func qualifies_for_coop_survival(unit: Dictionary) -> bool:
	if not bool(unit.get("is_structure", false)) or float(unit.get("hp", 0.0)) <= 0.0:
		return false
	if str(unit.get("unit_type", "")) in COOP_NON_ELIMINATION_STRUCTURES:
		return false
	if int(unit.get("coop_expires_tick", 0)) > 0 or int(unit.get("timed_life_until", 0)) > 0:
		return false
	return true

static func commander_structure_counts(sim) -> Dictionary:
	var counts := {1: 0, 2: 0}
	for u in sim.units.values():
		var u_owner := int(u.get("owner", 0))
		if counts.has(u_owner) and qualifies_for_coop_survival(u):
			counts[u_owner] += 1
	return counts

var active: Dictionary = {}
var lanes: Dictionary = {}
var drop_zones: Array[Vector2] = []
var tuning: Dictionary = {}
var archetype: Dictionary = {}
var pattern_b: bool = false
var rng := RandomNumberGenerator.new()

var schedule: Array[Dictionary] = []
var event_cursor: int = 0
var warned_next: bool = false
var pending_drops: Array[Dictionary] = []
var bonus_tags: Array[int] = []
var active_boss_tags: Array[int] = []
var lane_rock_watch: Array[Dictionary] = []
var lane_creep_cursor: Dictionary = {"SW": 0, "NW": 0, "SE": 0}
var lane_cleared: Dictionary = {"SW": false, "NW": false, "SE": false}
var next_creep_at: float = 225.0
var next_ability_check: float = 2.0
var next_temple_alert_at: float = 0.0
var applied_upgrade_tier: int = 0
var units_db: Dictionary = {}

static func valid_settings(difficulty: String, intensity: int) -> bool:
	return (difficulty in DIFFICULTIES and intensity == 0) or (difficulty == "brutal_plus" and intensity >= 1 and intensity <= 6)

func sync_after_replica_promotion(sim) -> void:
	if sim.match_state.get("borer_storm_blasts", false):
		active_boss_tags.clear()
		for unit in sim.units.values():
			if unit.has("borer_blast_ready_tick"):
				active_boss_tags.append(int(unit.tag))
	while event_cursor < schedule.size() and float(schedule[event_cursor].at) <= sim.sim_time:
		event_cursor += 1
	warned_next = false
	if next_creep_at <= sim.sim_time:
		next_creep_at = sim.sim_time + 30.0

func seek_clock(sim, target_seconds: float) -> void:
	if target_seconds <= sim.sim_time:
		return
	sim.tick = int(round(target_seconds * float(sim.TICK_RATE)))
	sim.sim_time = float(sim.tick) * float(sim.TICK_DT)
	while event_cursor < schedule.size() and float(schedule[event_cursor].at) < target_seconds:
		if str(schedule[event_cursor].kind) in ["wave", "wave_drop"]:
			sim.match_state.wave = int(sim.match_state.wave) + 1
		event_cursor += 1
	warned_next = false
	var upcoming := _next_wave_summary(event_cursor)
	sim.match_state.next_wave_at = int(upcoming.at) if event_cursor < schedule.size() else 0
	sim.match_state.next_wave_lanes = str(upcoming.text) if event_cursor < schedule.size() else ""
	if next_creep_at < target_seconds:
		next_creep_at = target_seconds + 2.0
	if next_temple_alert_at > target_seconds:
		next_temple_alert_at = target_seconds

func begin(sim, difficulty: String, intensity: int, seed_value: int, scenario: Dictionary = {}) -> void:
	units_db = sim.get_node("/root/RTSData").units
	rng.seed = int(seed_value) ^ 0x51a7f411
	lanes = DEFAULT_LANES.duplicate(true)
	var configured: Dictionary = scenario.get("raid_lanes", {})
	for raw_id in configured:
		var id := str(raw_id)
		if not lanes.has(id):
			lanes[id] = {"name": id, "entry": Vector2(24, 456), "battery": Vector2(146, 334), "formation": Vector2(0.707, 0.707), "rock_id": "", "air_only": false, "base_anchor": Vector2(52, 428), "creep_slots": []}
		var lane: Dictionary = configured[raw_id]
		for key in ["entry", "battery", "formation", "base_anchor"]:
			var pt = lane.get(key, [])
			if pt is Array and pt.size() == 2:
				lanes[id][key] = Vector2(float(pt[0]), float(pt[1]))
		lanes[id]["name"] = str(lane.get("name", lanes[id].get("name", id)))
		if lane.has("rock_id"):
			lanes[id]["rock_id"] = str(lane.get("rock_id", ""))
		if lane.has("air_only"):
			lanes[id]["air_only"] = bool(lane.get("air_only", false))
		for key in ["creep_slots", "borer_sites"]:
			if not lane.has(key):
				continue
			var slots: Array[Vector2] = []
			for raw_pt in lane[key]:
				if raw_pt is Array and raw_pt.size() == 2:
					slots.append(Vector2(float(raw_pt[0]), float(raw_pt[1])))
			lanes[id][key] = slots

	drop_zones.clear()
	for raw_dz in scenario.get("map", {}).get("drop_zones", []):
		if raw_dz is Array and raw_dz.size() == 2:
			drop_zones.append(Vector2(float(raw_dz[0]), float(raw_dz[1])))
	if drop_zones.is_empty():
		drop_zones.assign(DEFAULT_DROP_ZONES)

	tuning = DIFFICULTIES["brutal" if intensity > 0 else difficulty]
	var roll := Mutators.roll(intensity, seed_value) if intensity > 0 else {"mutators": [], "score": 0}
	active.clear()
	for entry in roll.mutators:
		active[entry.id] = true

	archetype = ARCHETYPES[absi(int(seed_value) * 31 + 7) % ARCHETYPES.size()]
	pattern_b = (absi(int(seed_value) * 17 + 3) % 2) == 1

	event_cursor = 0
	warned_next = false
	pending_drops.clear()
	bonus_tags.clear()
	active_boss_tags.clear()
	lane_rock_watch.clear()
	lane_creep_cursor = {"SW": 0, "NW": 0, "SE": 0}
	lane_cleared = {"SW": false, "NW": false, "SE": false}
	next_creep_at = 225.0
	next_ability_check = 2.0
	next_temple_alert_at = 0.0
	applied_upgrade_tier = 0

	sim.sim_speed = float(tuning.sim_speed)
	sim.players[1].name = "Commander 1"
	sim.players[2].name = "Commander 2"
	sim.players[RAIDERS].name = "Riftbound Host"
	sim.players[RAIDERS].faction = str(archetype.faction)

	var objective_vision: Dictionary = scenario.get("objective_vision", {})
	var rock_sight := float(objective_vision.get("lane_rocks", 0.0))
	var temple: Dictionary = {}
	var main_ramp_rocks := false
	for unit in sim.units.values():
		if unit.unit_type == TEMPLE_TYPE and unit.owner == 0:
			temple = unit
		elif bool(unit.get("is_bonus_objective", false)):
			unit.max_hp = float(tuning.monolith_hp)
			unit.hp = unit.max_hp
			unit.max_shields = 0.0
			unit.shields = 0.0
			bonus_tags.append(int(unit.tag))
		elif bool(unit.get("is_destructible_rock", false)) and str(unit.get("id", "")).ends_with("_lane_rock"):
			var rid := str(unit.get("id", ""))
			var lane_id := rid.get_slice("_", 0).to_upper()
			var rlabel := str(lanes.get(lane_id, {}).get("name", "Lane"))
			main_ramp_rocks = main_ramp_rocks or rid in MAIN_RAMP_ROCK_IDS
			if rock_sight > 0.0:
				unit.sight_range = rock_sight
				unit["shares_coop_vision"] = true
				unit.vision_over_cliffs = true
			lane_rock_watch.append({"tag": int(unit.tag), "pos": Vector2(unit.pos), "label": rlabel})
	if not temple.is_empty():
		temple.max_hp = float(tuning.temple_hp)
		temple.hp = temple.max_hp
		temple.sight_range = float(objective_vision.get("temple", temple.sight_range))

	_populate_outer_enemy_bases_and_monoliths(sim, scenario)
	var expansion_vent_rocks := bool(scenario.get("expansion_vent_rocks", true))
	if expansion_vent_rocks:
		_spawn_expansion_vent_rocks(sim, difficulty, intensity)
	var expanded_borer_schedule := bool(scenario.get("expanded_borer_schedule", true))
	schedule = _build_wave_schedule(expanded_borer_schedule)

	var first_wave := _next_wave_summary(0)
	sim.match_state = {
		"mode": "coop", "status": "playing", "winner": 0, "reason": "",
		"difficulty": difficulty, "difficulty_label": str(tuning.label),
		"intensity": intensity, "seed": seed_value,
		"pattern": "B" if pattern_b else "A",
		"fast_lane_rock_breaking": bool(scenario.get("fast_lane_rock_breaking", true)),
		"main_ramp_rocks": main_ramp_rocks,
		"objective_vision": objective_vision,
		"auto_target_expansion_rocks": bool(scenario.get("auto_target_expansion_rocks", true)),
		"expansion_vent_rocks": expansion_vent_rocks,
		"harrier_orbital_entry": bool(scenario.get("harrier_orbital_entry", true)),
		"vale_full_starting_cooldowns": bool(scenario.get("vale_full_starting_cooldowns", true)),
		"monolith_cluster_storms": bool(scenario.get("monolith_cluster_storms", true)),
		"raider_medic_escort": bool(scenario.get("raider_medic_escort", true)),
		"vale_limited_workshop_roster": bool(scenario.get("vale_limited_workshop_roster", true)),
		"vale_separate_research_tracks": bool(scenario.get("vale_separate_research_tracks", true)),
		"vale_shared_vehicle_weapons": bool(scenario.get("vale_shared_vehicle_weapons", true)),
		"vale_anti_air_turrets": bool(scenario.get("vale_anti_air_turrets", true)),
		"vaelis_damaging_stuns": bool(scenario.get("vaelis_damaging_stuns", true)),
		"vaelis_combat_balance": bool(scenario.get("vaelis_combat_balance", true)),
		"longer_crystal_trips": bool(scenario.get("longer_crystal_trips", true)),
		"borer_storm_blasts": bool(scenario.get("borer_storm_blasts", true)),
		"borer_temple_impact_damage": bool(scenario.get("borer_temple_impact_damage", true)),
		"borer_air_targetable": bool(scenario.get("borer_air_targetable", true)),
		"side_borer_sites": bool(scenario.get("side_borer_sites", true)),
		"expanded_borer_schedule": expanded_borer_schedule,
		"timed_raider_research": bool(scenario.get("timed_raider_research", true)),
		"coop_keep_cooling_target": bool(scenario.get("coop_keep_cooling_target", true)),
		"borer_blasts": [],
		"enemy_faction": str(archetype.faction),
		"enemy_archetype": str(archetype.name),
		"mutators": roll.mutators, "mutation_score": roll.score, "ai_seats": [],
		"temple_tag": int(temple.get("tag", 0)), "temple_hp": float(temple.get("hp", 0.0)), "temple_max_hp": float(temple.get("max_hp", 0.0)),
		"bonus_destroyed": 0, "bonus_total": bonus_tags.size(),
		"revealed_monoliths": [],
		"active_bosses": 0,
		"wave": 0, "wave_count": _total_major_waves(),
		"next_wave_at": int(first_wave.at),
		"next_wave_lanes": str(first_wave.text),
		"hold_until": int(MISSION_DURATION),
	}
	if scenario.has("coop_commanders") and scenario["coop_commanders"] is Dictionary and not (scenario["coop_commanders"] as Dictionary).is_empty():
		var vaelis_initial_spawn_seconds := int(scenario.get("vaelis_initial_spawn_seconds", CoopCommanders.VAELIS_INITIAL_SPAWN_SECONDS))
		CoopCommanders.setup_match(sim, scenario["coop_commanders"], bool(scenario.get("legacy_vale_surge", false)), vaelis_initial_spawn_seconds)
	var init_structs := commander_structure_counts(sim)
	sim.match_state["commander_had_structures"] = {1: int(init_structs[1]) > 0, 2: int(init_structs[2]) > 0}
	sim.match_state["eliminated_seat"] = 0
	_update_enemy_upgrades(sim)

func _spawn_expansion_vent_rocks(sim, difficulty: String, intensity: int) -> void:
	var health := 1000.0 if intensity > 0 or difficulty in ["hard", "brutal"] else 500.0
	for vent in sim.resources.values():
		if vent.resource_type != "aether_vent" or not str(vent.id).begins_with("exp_"):
			continue
		var rock: Dictionary = sim.spawn_unit("basalt_debris", 4, vent.pos, str(vent.id) + "_rock")
		rock.name = "Aether Vent Rock"
		rock.radius = vent.radius
		rock.max_hp = health
		rock.hp = health
		rock["covered_vent_tag"] = int(vent.tag)
		vent["covering_rock_tag"] = int(rock.tag)

func _build_wave_schedule(expanded_borer_schedule: bool) -> Array[Dictionary]:
	var shift := float(tuning.early_shift)
	var b_side_first := "NW" if (rng.randi() % 2 == 0) else "SE"
	var b_side_second := "SE" if b_side_first == "NW" else "NW"
	var second_borer_lane := "NW" if pattern_b and not expanded_borer_schedule else "SE"
	var events: Array[Dictionary] = [
		# Waves 1–6 (3:00–8:15) use the SW Main Ramp.
		{"at": 180.0 + shift, "kind": "wave", "spawns": [{"lane": "SW", "tech": 1, "str": 1}]},
		{"at": (250.0 if pattern_b else 240.0) + shift * 0.75, "kind": "wave", "spawns": [{"lane": "SW", "tech": 2, "str": 2}]},
		{"at": 360.0 + shift * 0.4, "kind": "wave", "spawns": [{"lane": "SW", "tech": 2, "str": 2, "minor_hybrids": 1}]},
		{"at": 405.0 + shift * 0.25, "kind": "wave", "spawns": [{"lane": "SW", "tech": 1, "str": 2}]},
		{"at": 450.0 + shift * 0.15, "kind": "wave", "spawns": [{"lane": "SW", "tech": 2, "str": 2}]},
		{"at": 495.0, "kind": "wave", "spawns": [{"lane": "SW", "tech": 2, "str": 2}], "bosses": [{"lane": "SW", "tier": 1}]},

		# 9:00 Side-Rock Breakers (NW & SE rocks attacked + Rift Monoliths auto-reveal)
		{
			"at": 540.0, "kind": "wave",
			"spawns": (
				[{"lane": "NW", "tech": 3, "str": 3}, {"lane": "SE", "tech": 3, "str": 3}]
				if not pattern_b else
				[{"lane": b_side_first, "tech": 3, "str": 4}]
			),
		},
		# 10:00 Split Attack Wave + 1–2 Minor Hybrids
		{"at": 600.0, "kind": "wave", "spawns": [{"lane": "NW", "tech": 4, "str": 3, "minor_hybrids": 1}, {"lane": "SE", "tech": 2, "str": 3, "minor_hybrids": 1}]},
		# 11:00 Split or Double Opposite Side Wave
		{
			"at": 660.0, "kind": "wave",
			"spawns": (
				[{"lane": "NW", "tech": 4, "str": 3}, {"lane": "SE", "tech": 4, "str": 3}]
				if not pattern_b else
				[{"lane": b_side_second, "tech": 4, "str": 4}]
			),
		},
		# 12:00 Center Return Wave (SW)
		{"at": 720.0, "kind": "wave", "spawns": [{"lane": "SW", "tech": 3, "str": 4}]},
		# 12:30 Hybrid Push (SW)
		{"at": 750.0, "kind": "wave", "spawns": [{"lane": "SW", "tech": 4, "str": 4, "minor_hybrids": 3}]},
		# 13:35 Escort Wave + 13:45 Second Vault Borer
		{"at": 815.0, "kind": "wave", "spawns": [{"lane": second_borer_lane, "tech": 5, "str": 4}]},
		{"at": 825.0, "kind": "boss_only", "bosses": [{"lane": second_borer_lane, "tier": 2}]},

		# 15:00–16:55 NE Broken Bridge Air / Nemesis Phase + Central Hub Drop Pods / Warp-ins
		{"at": 900.0, "kind": "wave", "spawns": [{"lane": "NE", "tech": 3, "str": 3, "air": true, "nemeses": 1}]},
		{"at": 920.0, "kind": "air_followup", "spawns": [{"lane": "NE", "tech": 4, "str": 3, "air": true, "nemeses": 1}]},
		{"at": 940.0, "kind": "drop", "zones": [0, 2], "tech": 3, "str": 2},
		{"at": 975.0, "kind": "drop", "zones": [1, 3], "tech": 3, "str": 2},
		{"at": 1010.0, "kind": "drop", "zones": [2, 3], "tech": 4, "str": 3},

		# 18:00 Staggered Heavy Wave
		{"at": 1080.0, "kind": "wave", "spawns": [{"lane": "SW", "tech": 5, "str": 5, "minor_hybrids": 1}, {"lane": b_side_first, "tech": 3, "str": 5}]},
		# 19:15 & 20:05 Heavy Multi-Prong Waves (+3/+3 online)
		{"at": 1155.0, "kind": "wave", "spawns": [{"lane": "NW", "tech": 5, "str": 4, "major_hybrids": 1}, {"lane": "SE", "tech": 4, "str": 4, "minor_hybrids": 2}]},
		{"at": 1205.0, "kind": "wave", "spawns": [{"lane": "SW", "tech": 5, "str": 5, "major_hybrids": 1, "minor_hybrids": 1}]},

		# 20:45–21:30 Mass Base Drop / Warp-in Blitz across all 4 Central Hub Drop Zones!
		{"at": 1245.0, "kind": "wave_drop", "zones": [0, 1], "tech": 3, "str": 3},
		{"at": 1268.0, "kind": "drop", "zones": [2, 3], "tech": 4, "str": 3},
		{"at": 1290.0, "kind": "drop", "zones": [0, 1, 2, 3], "tech": 4, "str": 2},

		# 22:00 Heavy Capital Siege Wave (SW, Tech 6 / Str 5)
		{"at": 1320.0, "kind": "wave", "spawns": [{"lane": "SW", "tech": 6, "str": 5, "major_hybrids": 1}]},
		# 22:30 Simultaneous Double Vault Borer Cross-Fire (NW & SE) + Split Escort!
		{
			"at": 1350.0, "kind": "wave",
			"spawns": [{"lane": "NW", "tech": 4, "str": 5}, {"lane": "SE", "tech": 6, "str": 5}],
			"bosses": [{"lane": "NW", "tier": 3}, {"lane": "SE", "tier": 3}],
		},
		# 23:30 Elite Hybrid Escort (NE 2x Rift Nemesis + SW Major Hybrid)
		{
			"at": 1410.0, "kind": "wave",
			"spawns": [
				{"lane": "NE", "tech": 5, "str": 4, "air": true, "nemeses": 2},
				{"lane": "SW", "tech": 5, "str": 5, "major_hybrids": 1, "minor_hybrids": 1},
			],
		},
		# 24:40 Final Three-Front Climax Wave (NW + SE + SW simultaneously, Tech 5/6/7, Str 5/5/7 + Major Hybrids!)
		{
			"at": 1480.0, "kind": "wave",
			"spawns": [
				{"lane": "NW", "tech": 5, "str": 5, "major_hybrids": 1, "minor_hybrids": 1},
				{"lane": "SE", "tech": 6, "str": 5, "major_hybrids": 1, "minor_hybrids": 1},
				{"lane": "SW", "tech": 7, "str": 7, "major_hybrids": 2, "minor_hybrids": 2},
			],
		},
	]
	if expanded_borer_schedule:
		# Both patterns face the west Borer. Only Pattern B returns to the south ramp.
		events.append({"at": 945.0 if pattern_b else 1015.0, "kind": "boss_only", "bosses": [{"lane": "NW", "tier": 2}]})
		if pattern_b:
			events.append({"at": 1200.0, "kind": "boss_only", "bosses": [{"lane": "SW", "tier": 2}]})
		events.sort_custom(func(a, b): return a.at < b.at)
	return events

func _total_major_waves() -> int:
	var n := 0
	for ev in schedule:
		if str(ev.kind) in ["wave", "wave_drop"]:
			n += 1
	return n

func _next_wave_summary(from_cursor: int) -> Dictionary:
	for idx in range(from_cursor, schedule.size()):
		var ev: Dictionary = schedule[idx]
		if str(ev.kind) in ["wave", "wave_drop"]:
			return {"at": float(ev.at), "text": _describe_event(ev)}
	return {"at": MISSION_DURATION, "text": "Final Holdout"}

func _describe_event(ev: Dictionary) -> String:
	if str(ev.kind) == "wave_drop":
		return "Central Sanctuary Drop Blitz"
	var names := PackedStringArray()
	for sp in ev.get("spawns", []):
		var lname: String = str(lanes.get(str(sp.lane), {}).get("name", str(sp.lane)))
		if not (lname in names):
			names.append(lname)
	var txt := ", ".join(names)
	var b_list: Array = ev.get("bosses", [])
	if not b_list.is_empty():
		var b_names := PackedStringArray()
		for b in b_list:
			b_names.append(str(lanes.get(str(b.lane), {}).get("name", str(b.lane))))
		txt += (" · " if not txt.is_empty() else "") + "Vault Borer (" + "/".join(b_names) + ")"
	return txt

func before_tick(sim) -> void:
	var state: Dictionary = sim.match_state
	if str(state.get("status", "")) != "playing":
		return

	_update_enemy_upgrades(sim)
	_step_pending_drops(sim)
	_step_outer_base_creep(sim)
	_step_monolith_and_boss_abilities(sim)

	if event_cursor >= schedule.size():
		return

	var next_ev: Dictionary = schedule[event_cursor]
	var ev_time := float(next_ev.at)
	if not warned_next and str(next_ev.kind) in ["wave", "wave_drop"] and sim.sim_time >= ev_time - 14.0:
		warned_next = true
		_alert(sim, "Incoming assault · %s" % _describe_event(next_ev))

	if sim.sim_time < ev_time:
		return

	var temple: Dictionary = sim.units.get(int(state.temple_tag), {})
	if temple.is_empty():
		return

	_execute_scheduled_event(sim, next_ev, temple)
	if str(next_ev.kind) in ["wave", "wave_drop"]:
		state.wave = int(state.wave) + 1
	event_cursor += 1
	warned_next = false
	var upcoming := _next_wave_summary(event_cursor)
	state.next_wave_at = int(upcoming.at) if event_cursor < schedule.size() else 0
	state.next_wave_lanes = str(upcoming.text) if event_cursor < schedule.size() else ""

func after_tick(sim) -> void:
	var state: Dictionary = sim.match_state
	if str(state.get("status", "")) != "playing":
		return

	var temple: Dictionary = sim.units.get(int(state.temple_tag), {})
	if not temple.is_empty() and state.get("borer_storm_blasts", false):
		_step_borer_blasts(sim, temple)
		if state.status != "playing":
			return
	var cur_temple_hp := float(temple.get("hp", 0.0))
	if cur_temple_hp <= 0.0:
		on_temple_destroyed(sim)
		return

	_update_monolith_reveals_and_counts(sim, state)

	for i in range(lane_rock_watch.size() - 1, -1, -1):
		var rw: Dictionary = lane_rock_watch[i]
		var rtag := int(rw.tag)
		if not sim.units.has(rtag) or float(sim.units[rtag].get("hp", 0.0)) <= 0.0:
			var rpos: Vector2 = rw.pos
			var rlabel := str(rw.label)
			lane_rock_watch.remove_at(i)
			if not lane_rock_watch.any(func(rock): return rock.label == rlabel):
				sim.rock_attacked.emit(rtag, RAIDERS, rpos)
				_alert(sim, "%s rocks destroyed — approach open!" % rlabel)

	var live_bosses := 0
	for i in range(active_boss_tags.size() - 1, -1, -1):
		var btag := active_boss_tags[i]
		if sim.units.has(btag) and float(sim.units[btag].get("hp", 0.0)) > 0.0:
			live_bosses += 1
		else:
			active_boss_tags.remove_at(i)
			_alert(sim, "Vault Borer eliminated!")
	state["active_bosses"] = live_bosses

	var prev_temple_hp := float(state.get("temple_hp", 0.0))
	state.temple_hp = cur_temple_hp
	if cur_temple_hp < prev_temple_hp - 0.5 and sim.sim_time >= next_temple_alert_at:
		next_temple_alert_at = sim.sim_time + 24.0
		_alert(sim, "The Lantern Temple is under attack!")
	var struct_counts := commander_structure_counts(sim)
	var had_structs: Dictionary = state.get("commander_had_structures", {1: false, 2: false})
	for seat_id in [1, 2]:
		if int(struct_counts[seat_id]) > 0:
			had_structs[seat_id] = true
	state["commander_had_structures"] = had_structs
	var p1_lost_base: bool = bool(had_structs.get(1, had_structs.get("1", false))) and int(struct_counts[1]) == 0
	var p2_lost_base: bool = bool(had_structs.get(2, had_structs.get("2", false))) and int(struct_counts[2]) == 0
	if p1_lost_base or p2_lost_base:
		var elim_seat := 0 if (p1_lost_base and p2_lost_base) else (2 if p2_lost_base else 1)
		state["eliminated_seat"] = elim_seat
		if elim_seat == 2:
			sim.notice.emit(1, "Defeat — your partner lost all structures!", "danger")
			sim.notice.emit(2, "Defeat — all of your structures were destroyed!", "danger")
		elif elim_seat == 1:
			sim.notice.emit(1, "Defeat — all of your structures were destroyed!", "danger")
			sim.notice.emit(2, "Defeat — your partner lost all structures!", "danger")
		else:
			_alert(sim, "Defeat — all allied structures were destroyed!")
		sim._finish_match(RAIDERS, "partner_structures_destroyed" if elim_seat == 2 else "all_structures_destroyed")
	elif sim.sim_time >= float(state.hold_until):
		_stun_and_clear_remaining_raiders(sim)
		sim._finish_match(1, "temple_activated")

func on_temple_destroyed(sim) -> void:
	if sim.match_state.get("status") != "playing":
		return
	sim.match_state["temple_hp"] = 0.0
	sim._finish_match(RAIDERS, "temple_destroyed")

func _execute_scheduled_event(sim, ev: Dictionary, temple: Dictionary) -> void:
	var kind := str(ev.kind)
	for sp in ev.get("spawns", []):
		_spawn_archetype_force(sim, sp, temple)
	if active.has("underpass") and kind == "wave" and sim.sim_time >= 360.0:
		_spawn_archetype_force(sim, {"lane": "NE", "tech": 3, "str": 2, "air": true}, temple)

	var bosses: Array = ev.get("bosses", [])
	for b in bosses:
		var blane := str(b.lane)
		var btier := int(b.get("tier", 1))
		_spawn_vault_borer(sim, blane, btier, temple)
		if active.has("twin_sieges") and bosses.size() == 1:
			var alt := "NW" if blane != "NW" else "SE"
			_spawn_vault_borer(sim, alt, btier, temple)

	if kind in ["drop", "wave_drop"]:
		_queue_hub_drop(sim, ev)
	elif kind == "wave":
		_alert(sim, "Wave %d · %s" % [int(sim.match_state.wave) + 1, _describe_event(ev)])
	elif kind == "air_followup":
		_alert(sim, "Air assault · %s" % _describe_event(ev))
	elif kind == "boss_only":
		var warning := "storm blasts incoming!" if sim.match_state.get("borer_storm_blasts", false) else "bombarding the Lantern Temple!"
		_alert(sim, "Vault Borer detected in %s — %s" % [lanes[str(bosses[0].lane)].name, warning])

func _spawn_archetype_force(sim, spec: Dictionary, temple: Dictionary) -> void:
	var lane_id := str(spec.get("lane", "SW"))
	var is_air := bool(spec.get("air", false)) or bool(lanes.get(lane_id, {}).get("air_only", false))
	var tech := clampi(int(spec.get("tech", 1)), 1, int(tuning.tech_cap))
	var strength := clampi(int(spec.get("str", 1)) + int(tuning.str_delta), 1, int(tuning.str_cap))
	var budget := float(STRENGTH_BUDGETS[strength])
	if active.has("deeper_nests"):
		budget *= 1.22

	var pool: Array = []
	if is_air:
		var air_list: Array = archetype.get("air", ["void_skimmer"])
		var max_air_idx := clampi(int(ceil(float(tech) / 2.5)), 1, air_list.size())
		for i in range(max_air_idx):
			pool.append(str(air_list[i]))
	else:
		var tiers: Array = archetype.get("tiers", [["rifleman"]])
		pool = (tiers[clampi(tech - 1, 0, tiers.size() - 1)] as Array).duplicate()

	var chosen: Array[String] = _buy_units_from_pool(pool, budget, 26)
	var slot := 0
	for utype in chosen:
		_spawn_lane_unit(sim, lane_id, utype, slot, temple)
		slot += 1

	# Append Minor / Major / Air Hybrids on top of wave budget (Section 3 of spec)
	var minor_n := int(round(float(spec.get("minor_hybrids", 0)) * float(tuning.hybrid_scale)))
	if int(spec.get("minor_hybrids", 0)) > 0 and minor_n == 0 and float(tuning.hybrid_scale) >= 0.6:
		minor_n = 1
	for i in range(minor_n):
		var mtype: String = MINOR_HYBRIDS[(slot + i) % MINOR_HYBRIDS.size()]
		_spawn_lane_unit(sim, lane_id, mtype, slot, temple)
		slot += 1

	var major_n := int(round(float(spec.get("major_hybrids", 0)) * float(tuning.hybrid_scale)))
	if int(spec.get("major_hybrids", 0)) > 0 and major_n == 0 and float(tuning.hybrid_scale) >= 0.8:
		major_n = 1
	for j in range(major_n):
		var jtype: String = MAJOR_HYBRIDS[(slot + j) % MAJOR_HYBRIDS.size()]
		_spawn_lane_unit(sim, lane_id, jtype, slot, temple)
		slot += 1

	var nem_n := int(round(float(spec.get("nemeses", 0)) * maxf(0.5, float(tuning.hybrid_scale))))
	for _k in range(nem_n):
		_spawn_lane_unit(sim, lane_id, "rift_nemesis", slot, temple)
		slot += 1

func _buy_units_from_pool(pool: Array, budget: float, max_units: int) -> Array[String]:
	var out: Array[String] = []
	if pool.is_empty():
		return out
	var remaining := budget
	var cursor := pool.size() - 1
	var guard := 0
	while remaining >= 40.0 and out.size() < max_units and guard < 80:
		guard += 1
		# Bias purchases toward the highest unlocked tiers in `pool` so late Tech 6–7 waves field true capital squads
		var pick_idx := cursor if (guard % 3 != 0) else (rng.randi() % pool.size())
		cursor = (cursor - 1 + pool.size()) % pool.size()
		var utype := str(pool[pick_idx])
		if not units_db.has(utype):
			continue
		var udef: Dictionary = units_db[utype]
		var cost := maxf(50.0, float(udef.get("crystal_cost", 75)) + float(udef.get("aether_cost", 0)) * 1.35)
		if cost <= remaining or out.is_empty():
			out.append(utype)
			remaining -= cost
	return out

func _live_mobile_raider_count(sim) -> int:
	var count := 0
	for u in sim.units.values():
		if int(u.owner) == RAIDERS and not bool(u.is_structure) and not bool(u.is_worker) and float(u.hp) > 0.0:
			count += 1
	return count

static func active_wave_front_positions(units: Dictionary) -> Array[Vector2]:
	var fronts: Dictionary = {}
	for unit in units.values():
		var wave_id := int(unit.get("coop_wave_id", 0))
		if wave_id <= 0 or unit.owner != RAIDERS or unit.hp <= 0.0:
			continue
		var front := Vector2i(wave_id, int(unit.get("coop_wave_front", 0)))
		fronts[front] = fronts.get(front, Vector3.ZERO) + Vector3(unit.pos.x, unit.pos.y, 1.0)
	var keys := fronts.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i): return a.x > b.x if a.x != b.x else a.y < b.y)
	var positions: Array[Vector2] = []
	for key in keys:
		var sum: Vector3 = fronts[key]
		positions.append(Vector2(sum.x, sum.y) / sum.z)
	return positions

static func active_vault_borers(units: Dictionary) -> Array[Dictionary]:
	var borers: Array[Dictionary] = []
	for unit in units.values():
		if str(unit.get("unit_type", "")) == "vault_borer" and float(unit.get("hp", 0.0)) > 0.0:
			borers.append(unit)
	borers.sort_custom(func(a: Dictionary, b: Dictionary): return int(a.get("tag", 0)) < int(b.get("tag", 0)))
	return borers

func _spawn_lane_unit(sim, lane_id: String, utype: String, slot: int, temple: Dictionary) -> void:
	if not (utype in ALL_ELITE_TYPES) and _live_mobile_raider_count(sim) >= 140:
		return
	var lane: Dictionary = lanes[lane_id]
	var entry: Vector2 = lane.entry
	var t_pos: Vector2 = temple.pos
	var dir_to_temple: Vector2 = (t_pos - entry).normalized()
	var across: Vector2 = dir_to_temple.orthogonal()
	var col := float(slot % 6) - 2.5
	var row := floorf(float(slot) / 6.0)
	var spawn_pt: Vector2 = entry + across * (col * 2.4) + dir_to_temple * (row * 2.8)
	spawn_pt.x = clampf(spawn_pt.x, 16.0, float(sim.map_width) - 16.0)
	spawn_pt.y = clampf(spawn_pt.y, 16.0, float(sim.map_height) - 16.0)
	var raider := _spawn_raider(sim, utype, spawn_pt, event_cursor + 1, lanes.keys().find(lane_id))
	if raider.is_empty():
		return
	# Section 5 of spec: Attack waves use an Attack-Move (A-Move) command targeted directly at the Temple!
	# Attack-moving raiders acquire lane rocks as hostile targets en route.
	_order_raider_advance(sim, raider, t_pos)

func _order_raider_advance(sim, raider: Dictionary, goal: Vector2) -> void:
	var extra := ""
	if raider.unit_type == "triage_specialist" and sim.match_state.get("raider_medic_escort", true):
		extra = sim.AI_MEDIC_ESCORT
	sim.issue_command([raider.tag], "attack", goal, 0, extra)

func _spawn_vault_borer(sim, lane_id: String, tier: int, temple: Dictionary) -> void:
	var lane: Dictionary = lanes[lane_id]
	var battery_pt: Vector2 = lane.battery
	var t_pos: Vector2 = temple.pos
	var sites: Array = []
	if sim.match_state.get("side_borer_sites", false) and sim.match_state.get("borer_storm_blasts", false):
		sites = lane.get("borer_sites", [])
	if sites.is_empty():
		var dir_to_temple: Vector2 = (t_pos - battery_pt).normalized()
		if dir_to_temple.length_squared() < 0.001:
			dir_to_temple = Vector2.RIGHT
		var across := dir_to_temple.orthogonal()
		for offset in [0.0, 9.0, -9.0, 17.5, -17.5]:
			sites.append(battery_pt + across * float(offset))
	var spawn_pt: Vector2 = sites[0]
	for candidate: Vector2 in sites:
		var occupied := false
		for existing_tag in active_boss_tags:
			var existing: Dictionary = sim.units.get(existing_tag, {})
			if not existing.is_empty() and float(existing.get("hp", 0.0)) > 0.0 and (existing.pos as Vector2).distance_to(candidate) < 7.5:
				occupied = true
				break
		if not occupied:
			spawn_pt = candidate
			break
	var boss := _spawn_raider(sim, "vault_borer", spawn_pt, event_cursor + 1, lanes.keys().find(lane_id))
	if boss.is_empty():
		return
	var bscale := float(tuning.boss_scale) * (1.25 if active.has("seismic_rams") else 1.0)
	var base_hp := 3000.0 if tier == 1 else (3800.0 if tier == 2 else 5000.0)
	var base_sh := 1000.0 if tier == 1 else (1400.0 if tier == 2 else 2000.0)
	boss.max_hp = roundf(base_hp * bscale)
	boss.hp = boss.max_hp
	boss.max_shields = roundf(base_sh * bscale)
	boss.shields = boss.max_shields
	boss["is_immobile"] = true
	boss["speed"] = 0.0
	boss["vel"] = Vector2.ZERO
	boss["orders"].clear()
	boss["path"].clear()
	boss["home_pos"] = boss.pos
	boss["facing"] = (t_pos - (boss.pos as Vector2)).angle()
	boss["coop_siege_post"] = boss.pos
	boss["coop_temple_tag"] = int(temple.tag)
	active_boss_tags.append(int(boss.tag))
	sim.ability_triggered.emit(boss, "vault_borer_emerge", boss.pos)
	if sim.match_state.get("borer_storm_blasts", false):
		boss["borer_blast_ready_tick"] = sim.tick
		boss["borer_recent_hits"] = {}
	else:
		sim.issue_command([boss.tag], "attack", temple.pos, int(temple.tag), "", true)

func _queue_hub_drop(sim, ev: Dictionary) -> void:
	var zone_indices: Array = ev.get("zones", [0])
	var tech := clampi(int(ev.get("tech", 3)), 1, int(tuning.tech_cap))
	var strength := clampi(int(ev.get("str", 2)) + int(tuning.str_delta), 1, int(tuning.str_cap))
	var faction := str(archetype.faction)
	var warn_msg := "Drop pods incoming on Central Sanctuary!"
	if faction == "humans":
		warn_msg = "Directorate drop transports inbound across Northeast Chasm!"
	elif faction == "aliens":
		warn_msg = "Concord warp-in signatures detected inside Central Sanctuary!"
	_alert(sim, warn_msg)
	for z_idx in zone_indices:
		var zone := clampi(int(z_idx), 0, drop_zones.size() - 1)
		var pt: Vector2 = drop_zones[zone]
		sim.unit_damaged.emit(1, pt)
		sim.unit_damaged.emit(2, pt)
		pending_drops.append({
			"impact_at": sim.sim_time + 3.0, "pos": pt, "tech": tech, "str": strength,
			"wave_id": event_cursor + 1, "front": lanes.size() + zone,
		})

func _step_pending_drops(sim) -> void:
	if pending_drops.is_empty():
		return
	var temple: Dictionary = sim.units.get(int(sim.match_state.get("temple_tag", 0)), {})
	if temple.is_empty():
		return
	for i in range(pending_drops.size() - 1, -1, -1):
		var drop: Dictionary = pending_drops[i]
		if sim.sim_time < float(drop.impact_at):
			continue
		pending_drops.remove_at(i)
		var pt: Vector2 = drop.pos
		var wave_id: int = drop.wave_id
		var front: int = drop.front
		var faction := str(archetype.faction)
		if faction == "humans" and units_db.has("rampart_transport"):
			var tr := _spawn_raider(sim, "rampart_transport", pt + Vector2(6.0, -6.0), wave_id, front)
			if not tr.is_empty():
				sim.issue_command([tr.tag], "move", pt, 0)
		elif faction == "aliens" and units_db.has("aether_prism"):
			var pr := _spawn_raider(sim, "aether_prism", pt + Vector2(4.0, -4.0), wave_id, front)
			if not pr.is_empty():
				sim.issue_command([pr.tag], "move", pt, 0)
		var budget := float(STRENGTH_BUDGETS[int(drop.str)]) * 0.55
		var drop_pool: Array = archetype.get("drop", ["rifleman"])
		var squad := _buy_units_from_pool(drop_pool, budget, 8)
		for idx in range(squad.size()):
			var ang := TAU * float(idx) / maxf(1.0, float(squad.size()))
			var unit := _spawn_raider(sim, squad[idx], pt + Vector2(cos(ang), sin(ang)) * 3.2, wave_id, front)
			if not unit.is_empty():
				_order_raider_advance(sim, unit, temple.pos)

func _populate_outer_enemy_bases_and_monoliths(sim, scenario: Dictionary) -> void:
	var faction := str(archetype.faction)
	# 1. Standing guards around each of the 3 Rift Monoliths in their perpendicular spoke pockets
	var guard_type := "rifleman" if faction == "humans" else ("bile_crawler" if faction == "monsters" else "skirmisher")
	var elite_guard := "breacher" if faction == "humans" else ("blight_hurler" if faction == "monsters" else "sunblade")
	var static_def := "field_bunker" if faction == "humans" else ("thorn_watch" if faction == "monsters" else "shrine_cannon")
	for entry in scenario.get("monolith_guards", []):
		var mx := float(entry.get("x", 0.0))
		var my := float(entry.get("y", 0.0))
		var center := Vector2(mx, my)
		if faction == "aliens":
			sim.spawn_unit("resonator", RAIDERS, center + Vector2(-7.0, -6.0))
		if units_db.has(static_def):
			sim.spawn_unit(static_def, RAIDERS, center + Vector2(7.0, 6.0))
		for off in [Vector2(-8, 6), Vector2(8, -6), Vector2(-5, -9), Vector2(6, 9)]:
			var g := _spawn_raider(sim, guard_type if off.x < 0 else elite_guard, center + off)
			if not g.is_empty():
				sim.issue_command([g.tag], "hold_position", g.pos)

	# 2. 3 Ground Spoke Fortresses (SW, NW, SE) + 1 NE Air Staging Base matched to the rolled enemy race
	for lane_id in ["SW", "NW", "SE", "NE"]:
		var anchor: Vector2 = lanes[lane_id].base_anchor
		var to_center := (Vector2(242, 238) - anchor).normalized()
		var side := to_center.orthogonal()
		var air_base: bool = (str(lane_id) == "NE")
		if faction == "humans":
			sim.spawn_unit("colony_hub", RAIDERS, anchor)
			sim.spawn_unit("airframe_hangar" if air_base else "muster_hall", RAIDERS, anchor + to_center * 14.0 + side * 10.0)
			sim.spawn_unit("airframe_hangar" if air_base else "workshop", RAIDERS, anchor + to_center * 14.0 - side * 10.0)
			sim.spawn_unit("silo", RAIDERS, anchor - to_center * 11.0 + side * 8.0)
			sim.spawn_unit("sentry_turret", RAIDERS, anchor + to_center * 22.0 + side * 7.0)
			if not air_base:
				sim.spawn_unit("field_bunker", RAIDERS, anchor + to_center * 22.0 - side * 7.0)
			for w in range(3):
				sim.spawn_unit("pioneer", RAIDERS, anchor - to_center * 6.0 + side * float(w - 1) * 3.5)
		elif faction == "monsters":
			sim.spawn_unit("brood_lair", RAIDERS, anchor)
			sim.spawn_unit("blight_spire" if air_base else "hatchling_pool", RAIDERS, anchor + to_center * 14.0 + side * 10.0)
			sim.spawn_unit("spore_nursery" if air_base else "bile_warren", RAIDERS, anchor + to_center * 14.0 - side * 10.0)
			sim.spawn_unit("spore_watch", RAIDERS, anchor + to_center * 22.0 + side * 7.0)
			if not air_base:
				sim.spawn_unit("thorn_watch", RAIDERS, anchor + to_center * 22.0 - side * 7.0)
			for w in range(3):
				sim.spawn_unit("forager", RAIDERS, anchor - to_center * 6.0 + side * float(w - 1) * 3.5)
		else:
			sim.spawn_unit("heartstone", RAIDERS, anchor)
			sim.spawn_unit("resonator", RAIDERS, anchor + to_center * 12.0)
			sim.spawn_unit("resonator", RAIDERS, anchor + to_center * 20.0)
			sim.spawn_unit("star_assembly" if air_base else "waystone", RAIDERS, anchor + to_center * 14.0 + side * 11.0)
			sim.spawn_unit("star_assembly" if air_base else "robotics_foundry", RAIDERS, anchor + to_center * 14.0 - side * 11.0)
			if units_db.has("shrine_cannon"):
				sim.spawn_unit("shrine_cannon", RAIDERS, anchor + to_center * 23.0 + side * 6.0)
				sim.spawn_unit("shrine_cannon", RAIDERS, anchor + to_center * 23.0 - side * 6.0)
			for w in range(3):
				sim.spawn_unit("mote", RAIDERS, anchor - to_center * 6.0 + side * float(w - 1) * 3.5)

		if air_base:
			var air_guard: String = str(archetype.get("air", ["void_skimmer"])[0])
			for a in range(2):
				var ag := _spawn_raider(sim, air_guard, anchor + to_center * 18.0 + side * float(a * 2 - 1) * 6.0)
				if not ag.is_empty():
					sim.issue_command([ag.tag], "hold_position", ag.pos)
		else:
			for g_i in range(3):
				var bg := _spawn_raider(sim, guard_type, anchor + to_center * 25.0 + side * float(g_i - 1) * 4.0)
				if not bg.is_empty():
					sim.issue_command([bg.tag], "hold_position", bg.pos)

func _step_outer_base_creep(sim) -> void:
	if sim.sim_time < next_creep_at:
		return
	next_creep_at = sim.sim_time + 85.0
	var faction := str(archetype.faction)
	for lane_id in ["SW", "NW", "SE"]:
		if bool(lane_cleared.get(lane_id, false)):
			continue
		var anchor: Vector2 = lanes[lane_id].base_anchor
		var has_struct := false
		var has_worker := false
		for u in sim.units.values():
			if int(u.owner) != RAIDERS or float(u.hp) <= 0.0 or bool(u.get("is_bonus_objective", false)):
				continue
			if u.pos.distance_to(anchor) <= 72.0:
				if bool(u.is_structure):
					has_struct = true
				elif bool(u.is_worker):
					has_worker = true
		if not has_struct or not has_worker:
			lane_cleared[lane_id] = true
			continue
		var slots: Array = lanes[lane_id].get("creep_slots", [])
		var idx := int(lane_creep_cursor.get(lane_id, 0))
		if idx >= slots.size():
			continue
		var slot_pt: Vector2 = slots[idx]
		lane_creep_cursor[lane_id] = idx + 1
		if faction == "humans":
			sim.spawn_unit("sentry_turret" if (idx % 2 == 1) else "field_bunker", RAIDERS, slot_pt)
		elif faction == "monsters":
			sim.spawn_unit("spore_watch" if (idx % 2 == 1) else "thorn_watch", RAIDERS, slot_pt)
		else:
			sim.spawn_unit("resonator", RAIDERS, slot_pt + Vector2(-4.0, -3.0))
			if units_db.has("shrine_cannon"):
				sim.spawn_unit("shrine_cannon", RAIDERS, slot_pt + Vector2(3.0, 3.0))

func _step_monolith_and_boss_abilities(sim) -> void:
	if sim.sim_time < next_ability_check:
		return
	next_ability_check = sim.sim_time + 1.5

	# 1. Rift Monoliths damaged below 50% HP periodically cast Psionic / Canticle Storm within ~8–10 tiles (20–25 world units)
	for b_tag in bonus_tags:
		if not sim.units.has(b_tag):
			continue
		var mono: Dictionary = sim.units[b_tag]
		if float(mono.hp) <= 0.0 or float(mono.hp) >= float(mono.max_hp) * 0.5:
			continue
		var ready_at := float(mono.get("coop_storm_ready", 0.0))
		if sim.sim_time < ready_at:
			continue
		var target_pt := _monolith_storm_target(sim, mono.pos) if sim.match_state.get("monolith_cluster_storms", true) else _legacy_monolith_storm_target(sim, mono.pos)
		if not target_pt.is_finite():
			continue
		mono["coop_storm_ready"] = sim.sim_time + 4.5
		sim.canticle_storms.append({"pos": target_pt, "source": mono, "ends": sim.tick + int(4.0 * sim.TICK_RATE)})
		sim.ability_triggered.emit(mono, "canticle_storm", target_pt)

	# 2. Rift Dominator spellcasters & Vault Borer siege positioning / close-range ground slams
	var temple_tag := int(sim.match_state.get("temple_tag", 0))
	var temple: Dictionary = sim.units.get(temple_tag, {})
	for u in sim.units.values():
		if int(u.owner) != RAIDERS or float(u.hp) <= 0.0:
			continue
		if u.unit_type == "rift_dominator" and int(u.get("vaelis_stun_until", 0)) <= sim.tick:
			var dom_ready := float(u.get("coop_storm_ready", 0.0))
			if sim.sim_time >= dom_ready:
				var near_enemy := _nearest_player_unit(sim, u.pos, 22.0, false)
				if not near_enemy.is_empty():
					u["coop_storm_ready"] = sim.sim_time + 11.0
					sim.canticle_storms.append({"pos": near_enemy.pos, "source": u, "ends": sim.tick + int(4.0 * sim.TICK_RATE)})
					sim.ability_triggered.emit(u, "canticle_storm", near_enemy.pos)
		elif u.unit_type == "vault_borer" and not u.has("borer_blast_ready_tick"):
			# Keep Vault Borer anchored at its siege post bombarding the Lantern Temple
			var post: Vector2 = u.get("coop_siege_post", u.pos)
			if not temple.is_empty() and u.pos.distance_to(post) <= 14.0 and u.orders.is_empty():
				sim.issue_command([u.tag], "attack", temple.pos, temple_tag)
			# Small AoE ground slam when engaged by player armies in close range
			var slam_ready := float(u.get("coop_slam_ready", 0.0))
			if sim.sim_time >= slam_ready:
				var attackers: Array = sim.query_units_in_radius(u.pos, 12.0)
				var hit_any := false
				for t in attackers:
					if int(t.owner) in [1, 2] and not bool(t.is_structure) and float(t.flight_height) <= 0.0 and float(t.hp) > 0.0:
						sim._apply_damage_to_target(u, t, 22.0, {}, 1.0, true)
						hit_any = true
				if hit_any:
					u["coop_slam_ready"] = sim.sim_time + 5.0

func _step_borer_blasts(sim, temple: Dictionary) -> void:
	var blasts: Array = sim.match_state.borer_blasts
	var temple_impact_damage: bool = sim.match_state.borer_temple_impact_damage
	var pulse_damage := BORER_BLAST_DAMAGE / (BORER_STORM_SECONDS * 4.0)
	for i in range(blasts.size() - 1, -1, -1):
		var blast: Dictionary = blasts[i]
		var boss: Dictionary = sim.units.get(blast.source.tag, {})
		if sim.tick >= int(blast.ends) or (sim.tick <= int(blast.starts) and boss.is_empty()):
			blasts.remove_at(i)
			continue
		var age: int = sim.tick - int(blast.starts)
		if age < 0 or age % (sim.TICK_RATE / 4) != 0:
			continue
		var source: Dictionary = blast.source if boss.is_empty() else boss
		if age == 0:
			sim.emit_borer_blast_impact(source, blast)
		var targets: Array = sim.query_units_in_radius(blast.pos, BORER_BLAST_RADIUS)
		targets.sort_custom(func(a, b): return a.tag < b.tag)
		for target in targets:
			if (target.hp <= 0.0 or target.get("nonblocking", false)
					or (target.pos as Vector2).distance_squared_to(blast.pos) > BORER_BLAST_RADIUS ** 2):
				continue
			var damage := pulse_damage
			if temple_impact_damage and target.tag == temple.tag:
				if age != 0:
					continue
				damage = BORER_TEMPLE_BOLT_DAMAGE
			sim._apply_damage_to_target(source, target, damage, {}, 1.0, true)
			if sim.match_state.status != "playing":
				return

	for tag in active_boss_tags:
		var boss: Dictionary = sim.units.get(tag, {})
		if not boss.has("borer_blast_ready_tick") or sim.tick < int(boss.borer_blast_ready_tick) or sim.systems_jammed(boss):
			continue
		var target := _borer_blast_target(sim, boss, temple)
		var to_target: Vector2 = (target.pos as Vector2) - (boss.pos as Vector2)
		if to_target.length_squared() > 0.001:
			boss["facing"] = to_target.angle()
		var starts: int = sim.tick + BORER_WARNING_SECONDS * sim.TICK_RATE
		blasts.append({"pos": target.pos, "radius": BORER_BLAST_RADIUS, "starts": starts, "ends": starts + BORER_STORM_SECONDS * sim.TICK_RATE,
			"temple_target": target.tag == temple.tag,
			"source": {"tag": boss.tag, "owner": RAIDERS, "pos": boss.pos, "hp": 0.0, "unit_type": "vault_borer",
				"damage_dealt": 0.0, "kills": 0, "coop_damage_multiplier": boss.coop_damage_multiplier,
				"coop_objective_multiplier": boss.get("coop_objective_multiplier", 1.0)}})
		boss.borer_blast_ready_tick = sim.tick + BORER_BLAST_INTERVAL_SECONDS * sim.TICK_RATE
		sim.ability_triggered.emit(boss, "vault_borer_blast_cast", target.pos)

func _borer_blast_target(sim, boss: Dictionary, temple: Dictionary) -> Dictionary:
	var hits: Dictionary = boss.borer_recent_hits
	var earliest: int = sim.tick - BORER_WARNING_SECONDS * sim.TICK_RATE
	for tag in hits.keys():
		if int(hits[tag]) < earliest or not sim.units.has(tag):
			hits.erase(tag)
	var best := temple
	var best_distance := INF
	for unit in sim.units.values():
		if int(unit.owner) not in [1, 2] or float(unit.hp) <= 0.0:
			continue
		var winding_up: bool = unit.attack_state == "windup" and int(unit.attack_target_tag) == int(boss.tag)
		if not hits.has(unit.tag) and not winding_up:
			continue
		var distance: float = (unit.pos as Vector2).distance_squared_to(boss.pos)
		if distance < best_distance or (distance == best_distance and int(unit.tag) < int(best.tag)):
			best = unit
			best_distance = distance
	return best

func _monolith_storm_target(sim, origin: Vector2) -> Vector2:
	var points := PackedVector2Array()
	for unit in sim.query_units_in_radius(origin, MONOLITH_STORM_RANGE):
		if int(unit.owner) in [1, 2] and not unit.is_structure and unit.hp > 0.0 and not unit.get("nonblocking", false) \
				and origin.distance_squared_to(unit.pos) <= MONOLITH_STORM_RANGE ** 2:
			points.append(unit.pos)

	var radius_sq: float = sim.canticle_storm_radius() ** 2
	var best := Vector2.INF
	var best_hits := 0
	var best_distance := INF
	for anchor in points:
		# Units up to a storm diameter apart can share the same storm.
		var total := Vector2.ZERO
		var members := 0
		var anchor_hits := 0
		for point in points:
			var dist_sq := anchor.distance_squared_to(point)
			if dist_sq <= radius_sq * 4.0:
				total += point
				members += 1
				if dist_sq <= radius_sq:
					anchor_hits += 1
		var center := total / float(members)
		var hits := 0
		for point in points:
			if center.distance_squared_to(point) <= radius_sq:
				hits += 1
		# A sparse or curved group can have an empty middle.
		if anchor_hits > hits:
			center = anchor
			hits = anchor_hits
		var distance := origin.distance_squared_to(center)
		if hits > best_hits or (hits == best_hits and distance < best_distance):
			best = center
			best_hits = hits
			best_distance = distance
	if best_hits == 0:
		return best

	# Center the chosen footprint on the units it hits if they still fit.
	var covered := PackedVector2Array()
	var total := Vector2.ZERO
	for point in points:
		if best.distance_squared_to(point) <= radius_sq:
			covered.append(point)
			total += point
	var center := total / float(covered.size())
	for point in covered:
		if center.distance_squared_to(point) > radius_sq:
			return best
	return center

func _legacy_monolith_storm_target(sim, center: Vector2) -> Vector2:
	var radius := MONOLITH_STORM_RANGE
	var near := _nearest_player_unit(sim, center, radius, true)
	if not near.is_empty() and rng.randf() < 0.70:
		return near.pos + Vector2(rng.randf_range(-2.5, 2.5), rng.randf_range(-2.5, 2.5))
	var ang := rng.randf() * TAU
	var dist := rng.randf_range(5.0, radius)
	return center + Vector2(cos(ang), sin(ang)) * dist

func _nearest_player_unit(sim, center: Vector2, radius: float, ground_or_air: bool) -> Dictionary:
	var candidates: Array = sim.query_units_in_radius(center, radius)
	var best: Dictionary = {}
	var best_d2 := radius * radius
	for c in candidates:
		if not (int(c.owner) in [1, 2]) or bool(c.is_structure) or float(c.hp) <= 0.0:
			continue
		if not ground_or_air and float(c.flight_height) > 0.0:
			continue
		var d2 := center.distance_squared_to(c.pos)
		if d2 <= best_d2:
			best_d2 = d2
			best = c
	return best

func _update_monolith_reveals_and_counts(sim, state: Dictionary) -> void:
	if bonus_tags.is_empty():
		return
	var revealed: Array = state.get("revealed_monoliths", [])
	var newly_auto_revealed := false
	var cleared := 0
	for b_tag in bonus_tags:
		if not sim.units.has(b_tag) or float(sim.units[b_tag].get("hp", 0.0)) <= 0.0:
			cleared += 1
			if not (b_tag in revealed):
				revealed.append(b_tag)
			continue
		if not (b_tag in revealed):
			var mono_pos: Vector2 = sim.units[b_tag].pos
			if sim.sim_time >= MONOLITH_REVEAL_TIME:
				revealed.append(b_tag)
				newly_auto_revealed = true
			else:
				var near: Array = sim.query_units_in_radius(mono_pos, MONOLITH_REVEAL_DIST)
				for u in near:
					if int(u.owner) in [1, 2] and float(u.hp) > 0.0:
						revealed.append(b_tag)
						_alert(sim, "Rift Monolith discovered!")
						break
	state["revealed_monoliths"] = revealed
	if newly_auto_revealed:
		_alert(sim, "Rift Monoliths revealed on tactical map!")
	if cleared > int(state.get("bonus_destroyed", 0)):
		state["bonus_destroyed"] = cleared
		_alert(sim, "Rift Monolith shattered (%d/%d)" % [cleared, bonus_tags.size()])

static func raider_upgrade_level(unit: Dictionary, upgrades: Dictionary, upgrade: String, airborne: bool) -> int:
	var unit_type: String = unit.unit_type
	if unit_type in ALL_ELITE_TYPES:
		return 0
	if upgrade == "shields":
		return int(upgrades.get("concord_shields", 0)) if unit.faction == "aliens" else 0
	if unit.is_structure:
		return 0
	match unit.faction:
		"humans":
			if unit_type in LadderRules.MERIDIAN_INFANTRY or unit_type in CoopCommanders.VALE_BIO_UNITS or unit.is_worker:
				return int(upgrades.get("infantry_" + upgrade, 0)) if upgrade == "armor" or not unit.is_worker else 0
			if airborne or unit_type in CoopCommanders.VALE_STARSHIPS or unit_type == "kestrel_assault":
				return int(upgrades.get("ship_weapons" if upgrade == "weapons" else "ship_armor", 0))
			return int(upgrades.get("vehicle_weapons" if upgrade == "weapons" else "vehicle_plating", 0))
		"monsters":
			if airborne and unit_type != "locust_flying":
				return int(upgrades.get("brood_air_" + upgrade, 0))
			if upgrade == "weapons":
				return int(upgrades.get(LadderRules.BROOD_WEAPON_UPGRADE.get(unit_type, "brood_missiles"), 0))
			return int(upgrades.get("brood_carapace", 0))
		"aliens":
			return int(upgrades.get(("concord_air_" if airborne else "concord_ground_") + upgrade, 0))
	return 0

func _update_enemy_upgrades(sim) -> void:
	var max_u := int(tuning.max_upgrades)
	if sim.match_state.get("timed_raider_research", false):
		_update_raider_research(sim, max_u)
		return
	var target_tier := 0
	if sim.sim_time >= 1140.0:
		target_tier = mini(3, max_u)
	elif sim.sim_time >= 840.0:
		target_tier = mini(2, max_u)
	elif sim.sim_time >= 540.0:
		target_tier = mini(1, max_u)
	if target_tier <= applied_upgrade_tier:
		return
	applied_upgrade_tier = target_tier
	var upg: Dictionary = sim.players[RAIDERS].upgrades
	for key in ["infantry_weapons", "infantry_armor", "vehicle_weapons", "vehicle_plating", "ship_weapons", "brood_melee", "brood_missile", "brood_carapace", "brood_flyer_attack", "brood_flyer_carapace", "concord_weapons", "concord_armor", "concord_shields", "concord_air_weapons", "concord_air_armor"]:
		upg[key] = target_tier

func _update_raider_research(sim, max_level: int) -> void:
	var now: float = sim.sim_time
	if max_level == 0 or applied_upgrade_tier >= RAIDER_RESEARCH.size() or now < RAIDER_RESEARCH[applied_upgrade_tier].at:
		return
	while applied_upgrade_tier < RAIDER_RESEARCH.size() and now >= RAIDER_RESEARCH[applied_upgrade_tier].at:
		applied_upgrade_tier += 1
	var levels: Dictionary = RAIDER_RESEARCH[applied_upgrade_tier - 1]
	var weapons := mini(max_level, levels.weapons)
	var armor := mini(max_level, levels.armor)
	var upgrades: Dictionary = sim.players[RAIDERS].upgrades
	for key in RAIDER_WEAPON_TRACKS:
		upgrades[key] = weapons
	for key in RAIDER_ARMOR_TRACKS:
		upgrades[key] = armor
	upgrades["infantry_armor"] = mini(max_level, levels.infantry_armor)

func _stun_and_clear_remaining_raiders(sim) -> void:
	var to_remove: Array[int] = []
	for u in sim.units.values():
		if int(u.owner) == RAIDERS and not bool(u.is_structure):
			to_remove.append(int(u.tag))
	for tag in to_remove:
		sim.units.erase(tag)

func _spawn_raider(sim, unit_type: String, position: Vector2, wave_id: int = 0, front: int = 0) -> Dictionary:
	if not units_db.has(unit_type):
		return {}
	var unit: Dictionary = sim.spawn_unit(unit_type, RAIDERS, position)
	if wave_id > 0:
		unit["coop_wave_id"] = wave_id
		unit["coop_wave_front"] = front
	var health := float(tuning.health)
	var damage := float(tuning.damage)
	if active.has("iron_hulls") and unit_type in ALL_ELITE_TYPES:
		health *= 1.35
	if active.has("fleet_claws"):
		unit.speed *= 1.24
	if active.has("frenzy"):
		unit.coop_cooldown_multiplier = 0.82
	if active.has("siphon"):
		unit.coop_life_leech = 0.35
	if active.has("temple_breakers"):
		unit.coop_objective_multiplier = 1.35
	unit.max_hp = roundf(float(unit.max_hp) * health)
	unit.hp = unit.max_hp
	if float(unit.get("max_shields", 0.0)) > 0.0:
		unit.max_shields = roundf(float(unit.max_shields) * health)
		unit.shields = unit.max_shields
	unit.coop_damage_multiplier = damage
	return unit

func _alert(sim, message: String) -> void:
	for owner in [1, 2]:
		sim.notice.emit(owner, message, "warn")
