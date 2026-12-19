extends RefCounted

# RTSCoopCommanders.gd — Playable Co-op Commanders, Top-Bar Calldowns, Revivable Hero Kit,
# Allied Global Passives, 90-Point Masteries, and P0-P3 Prestige State Mutators.
#
# Commanders (Original Starfall Command Lore):
# 1. marshal_vale     — Marshal Vale, Renegade Marshal (Meridian Guard / humans)
# 2. matriarch_vaelis — Brood Matriarch Vaelis, Sovereign of the Brood (Gnarl Brood / monsters)
# 3. hierarch_neral   — Hierarch Neral, Hierarch of the Concord (Aurelian Concord / aliens)

const PROFILE_PATH := "user://coop_commanders_profile.json"
const COMMANDER_ORDER := ["marshal_vale", "matriarch_vaelis", "hierarch_neral"]
const MASTERY_SET_COUNT := 3
const MASTERY_POINTS_PER_SET := 30
const MASTERY_MAX_POINTS := MASTERY_SET_COUNT * MASTERY_POINTS_PER_SET

const VAELIS_INITIAL_SPAWN_SECONDS := 240
const VAELIS_REVIVE_SECONDS := 60
const VAELIS_WAVE_INITIAL_SECONDS := 600
const VAELIS_GRIP_RADIUS := 4.375
const VAELIS_FURY_TARGETS := [1, 2, 3, 6, 12]
const VAELIS_RESEARCH := {
	"vaelis_chain_reaction": {"level": 1, "crystal": 150, "aether": 150, "supply": 0, "time": 90.0, "requires": ["brood_lair"]},
	"vaelis_ability_efficiency": {"level": 1, "crystal": 200, "aether": 200, "supply": 0, "time": 120.0, "requires": ["brood_hive"]},
}

const CALLDOWN_COMMANDS := [
	"calldown_harrier_strike",
	"calldown_flagship_starfall",
	"calldown_power_matrix",
	"calldown_orbital_lance",
	"calldown_aegis_overcharge",
	"calldown_solar_barrage",
]

const HERO_COMMANDS := [
	"vaelis_leaping_strike",
	"vaelis_psionic_shift",
	"vaelis_kinetic_blast",
	"vaelis_crushing_grip",
	"vaelis_assimilation_aura",
	"vaelis_immobilization_wave",
]

const UNIT_EXTRA_COMMANDS := [
	"deploy_point_defense_drone",
	"vale_afterburners",
	"plant_sentinel_mine",
	"research_vale_optics",
	"research_vale_afterburners",
	"crawler_frenzy",
	"bulwark_burrow_charge",
	"sunblade_whirlwind",
	"crownspire_disintegration",
]

const VALE_BIO_UNITS := ["rifleman", "torchguard", "triage_specialist", "breacher"]
const VALE_MECH_GROUND := ["rail_skimmer", "sentinel_mine", "howitzer", "howitzer_emplaced", "cinder_runner", "cinder_guard", "vortex_rover", "atlas_walker", "atlas_walker_precision"]
const VALE_STARSHIPS := ["kestrel_interceptor", "night_harrier", "dreadnought", "rampart_transport", "sky_sentry", "sky_sentry_defender", "dusk_harrier", "flagship_starfall"]
const VALE_HARRIER_RESEARCH := ["harrier_cloaking", "harrier_rotors"]
# Advanced Optics uses the SC2 co-op research time. Afterburners uses Vale's existing offer.
const VALE_ARMORY_RESEARCH_TIMES := {"vale_optics": 120.0, "vale_afterburners": 30.0}
const VALE_INFANTRY_RESEARCH := {
	"medic_injector": {"unit_type": "triage_specialist", "cost": 75, "time": 45.0},
	"medic_cells": {"unit_type": "triage_specialist", "cost": 75, "time": 45.0},
	"breacher_shells": {"unit_type": "breacher", "cost": 100, "time": 60.0},
	"breacher_foam": {"unit_type": "breacher", "cost": 75, "time": 45.0},
	"torch_nozzles": {"unit_type": "torchguard", "cost": 100, "time": 60.0},
	"torch_suit": {"unit_type": "torchguard", "cost": 75, "time": 60.0},
}
const HARRIER_APPROACH := Vector2(0.8, 0.6)
const HARRIER_APPROACH_DISTANCE := 27.0
const HARRIER_ENTRY_HEIGHT := 38.0
const HARRIER_DESCENT_TICKS := 112
const HARRIER_IMPACT_TICKS := [36, 60, 84]
const HARRIER_IMPACT_RADIUS := 9.0
const HARRIER_STRIKE_DAMAGE := 75.0

const COMMANDERS := {
	"marshal_vale": {
		"id": "marshal_vale",
		"name": "Marshal Vale",
		"short_name": "Vale",
		"title": "Renegade Marshal",
		"faction": "humans",
		"faction_label": "Meridian Guard",
		"accent": "#46cbe8",
		"archetype": "Orbital Drop-Pod Macro & Tactical Fleet",
		"summary": "Completes Orbital Silos when a Pioneer reaches the build site, drops combat units to the frontline in half the time, and calls down cloaked Dusk Harriers and the Flagship Starfall.",
		"allied_passive_title": "Frontier Munitions (Allied Global)",
		"allied_passive_desc": "+15% combat unit attack speed for BOTH allied commanders.",
		"kit_highlights": [
			"Orbital Drop Pods: -50% Muster Hall & unit train time; Orbital Silos finish on arrival",
			"Top-Bar: Dusk Harrier Airstrike (4 cloaked craft) & Flagship Starfall",
			"Stabilizer Medpacks: Triage Specialists heal Biological & Mechanical units",
		],
		"top_bar": {
			"name": "Orbital Command Deck",
			"resource_model": "cooldown_only",
			"max_energy": 0.0,
			"start_energy": 0.0,
			"regen_per_min": 0.0,
			"calldowns": [
				{
					"id": "calldown_harrier_strike",
					"name": "Harrier Strike",
					"full_name": "Dusk Harrier Airstrike",
					"hotkey": "Ctrl+X",
					"target": "point",
					"energy": 0.0,
					"cooldown": 240.0,
					"initial_coolup": 60.0,
					"desc": "Call down 4 cloaked Dusk Harriers (60s). Their orbital dive strafes enemy ground units in three waves for up to 75 damage.",
				},
				{
					"id": "calldown_flagship_starfall",
					"name": "The Starfall",
					"full_name": "Flagship Starfall",
					"hotkey": "Ctrl+Z",
					"target": "point",
					"energy": 0.0,
					"cooldown": 360.0,
					"initial_coolup": 120.0,
					"requires_vision": false,
					"desc": "Call down Vale's 1,500-HP Flagship (60s) anywhere on the map. It has Nova Cannon, Tactical Jump & PDD.",
				},
			],
		},
		"hero": {},
		"mastery_sets": [
			{
				"index": 1,
				"title": "Set 1 · Tech vs. Drop-Pod Haste",
				"opt_a": "Research Resource Cost",
				"opt_a_fmt": "-%d%% cost",
				"opt_a_mult": 2,
				"opt_b": "Drop-Pod Unit Speed (15s)",
				"opt_b_fmt": "+%d%% AS/MS",
				"opt_b_mult": 2,
			},
			{
				"index": 2,
				"title": "Set 2 · Orbital Calldown Cooldowns",
				"opt_a": "Flagship Starfall Cooldown",
				"opt_a_fmt": "-%ds CD",
				"opt_a_mult": 4,
				"opt_b": "Harrier Airstrike Cooldown",
				"opt_b_fmt": "-%ds CD",
				"opt_b_mult": 4,
			},
			{
				"index": 3,
				"title": "Set 3 · Triage Splash vs. Mech Haste",
				"opt_a": "Triage Secondary Heal",
				"opt_a_fmt": "+%d%% splash",
				"opt_a_mult": 3,
				"opt_b": "Mechanical Attack Speed",
				"opt_b_fmt": "+%d%% mech AS",
				"opt_b_mult": 1,
			},
		],
		"prestiges": [
			{
				"tier": 0,
				"name": "P0 · Renegade Marshal",
				"advantage": "Full Level-15 kit: Prospector drops, -20% Mech Aether cost, and Drop-Pod deployments.",
				"disadvantage": "None.",
			},
			{
				"tier": 1,
				"name": "P1 · Backwater Marshal",
				"advantage": "Biological combat units gain +100% maximum HP.",
				"disadvantage": "Colony Hubs cannot deploy orbital Prospectors.",
			},
			{
				"tier": 2,
				"name": "P2 · Rough Rider",
				"advantage": "Afterburners also grants +100% attack speed and recharges 50% faster.",
				"disadvantage": "Removes the 20% Mechanical Aether discount; Afterburners costs 10 HP.",
			},
			{
				"tier": 3,
				"name": "P3 · Rebel Raider",
				"advantage": "Workshop, Airframe Hangar, and Vehicle Armory need no tech prerequisites. Starships cost 30% less Aether and speed up Top-Bar cooldowns (+1% per supply).",
				"disadvantage": "All combat units cost +35% more Crystal.",
			},
		],
	},
	"matriarch_vaelis": {
		"id": "matriarch_vaelis",
		"name": "Brood Matriarch Vaelis",
		"short_name": "Vaelis",
		"title": "Sovereign of the Brood",
		"faction": "monsters",
		"faction_label": "Gnarl Brood",
		"accent": "#c074ff",
		"archetype": "Playable Apex Hero, Living Ground & Abyssal Tunnels",
		"summary": "Commands the battlefield personally as an auto-reviving psionic Hero while blanketing lanes in Virulent Living Ground and erupting zero-cost Abyssal Worms anywhere in sight.",
		"allied_passive_title": "Virulent Living Ground (Allied Global)",
		"allied_passive_desc": "+30% attack speed & +3.5 HP/s regen to BOTH commanders' ground units on living ground (+60% / +7 HP/s on P1).",
		"kit_highlights": [
			"Playable Hero Vaelis: Carapace Shields, Assimilation resource drops & 27r Stun Wave",
			"Abyssal Tunnel Network: 0-cost Abyssal Worms with Detector & shared ally transport",
			"Swarm Evolutions: Armor-zeroing Skitterlings, 5-bounce Needlewings & reviving Bulwarks",
		],
		"top_bar": {
			"name": "Matriarch Synaptic Link",
			"resource_model": "none",
			"max_energy": 0.0,
			"start_energy": 0.0,
			"regen_per_min": 0.0,
			"calldowns": [],
		},
		"hero": {
			"unit_type": "matriarch_vaelis",
			"name": "Matriarch Vaelis",
			"spawn_sec": VAELIS_INITIAL_SPAWN_SECONDS,
			"revive_sec": VAELIS_REVIVE_SECONDS,
		},
		"mastery_sets": [
			{
				"index": 1,
				"title": "Set 1 · Vaelis Energy vs. Claws",
				"opt_a": "Vaelis Energy Regeneration",
				"opt_a_fmt": "+%.1f%% regen",
				"opt_a_mult": 1.5,
				"opt_b": "Vaelis Base Attack Damage",
				"opt_b_fmt": "+%d dmg",
				"opt_b_mult": 1,
			},
			{
				"index": 2,
				"title": "Set 2 · Swarm Aether vs. Wave Damage",
				"opt_a": "Combat Unit Aether Cost",
				"opt_a_fmt": "-%d%% Aether",
				"opt_a_mult": 1,
				"opt_b": "Immobilization Wave Damage",
				"opt_b_fmt": "+%d%% dmg",
				"opt_b_mult": 3.3334,
			},
			{
				"index": 3,
				"title": "Set 3 · Evolutions vs. Hero Power",
				"opt_a": "Evolution Cost & Time",
				"opt_a_fmt": "-%d%% cost/time",
				"opt_a_mult": 2,
				"opt_b": "Vaelis Ability Power & Attack Speed",
				"opt_b_fmt": "+%d%% pwr/AS",
				"opt_b_mult": 1,
			},
		],
		"prestiges": [
			{
				"tier": 0,
				"name": "P0 · Sovereign of the Brood",
				"advantage": "Full Level-15 kit: Hero Vaelis, Virulent Living Ground, and 0-cost Abyssal Worms.",
				"disadvantage": "None.",
			},
			{
				"tier": 1,
				"name": "P1 · Malevolent Matriarch",
				"advantage": "Doubles Virulent Living Ground bonuses (+60% attack speed & +7.0 HP/s regen for both allies).",
				"disadvantage": "Tunnel Mouths and Abyssal Worms are unavailable.",
			},
			{
				"tier": 2,
				"name": "P2 · Fury Unbound",
				"advantage": "Leap or Shift spends Fury on lightning arcs that deal 50 damage per hit and stun for 3s.",
				"disadvantage": "Halves Mutating Carapace generation and the damage of Leap, Shift, and Immobilization Wave.",
			},
			{
				"tier": 3,
				"name": "P3 · Desolate Sovereign",
				"advantage": "Ranged air+ground Psionic Energy Blast attack, +100% Assimilation Aura drops, and ranged Kinetic Blast & Crushing Grip.",
				"disadvantage": "Replaces Leap and Shift, giving up their mobility.",
			},
		],
	},
	"hierarch_neral": {
		"id": "hierarch_neral",
		"name": "Hierarch Neral",
		"short_name": "Neral",
		"title": "Hierarch of the Concord",
		"faction": "aliens",
		"faction_label": "Aurelian Concord",
		"accent": "#f5c451",
		"archetype": "200-Supply Global Warp-In & Arkship Conduit",
		"summary": "Starts at 200/200 max supply with 3-charge instant warp-ins across all tech tiers, shields both armies from fatal blows via Aegis Ward, and fires orbital barrages from the Arkship Conduit.",
		"allied_passive_title": "Aegis Ward (Allied Global Death-Save)",
		"allied_passive_desc": "Intercepts lethal damage on ANY friendly unit of either commander, granting 5s invulnerability + 15%..30% HP/shield heal (240s unit CD).",
		"kit_highlights": [
			"Glory of the Concord: 200/200 supply at 0:00 + 3-charge universal warp-ins",
			"Arkship Conduit (200 Energy): Power Matrix, Orbital Strike, Aegis Overcharge & Solar Barrage",
			"High Archons & Plasma Surge Storms that heal friendly shields while burning foes",
		],
		"top_bar": {
			"name": "Arkship Conduit",
			"resource_model": "pooled_energy",
			"max_energy": 200.0,
			"start_energy": 50.0,
			"regen_per_min": 17.0,
			"calldowns": [
				{
					"id": "calldown_power_matrix",
					"name": "Power Matrix",
					"full_name": "Project Power Matrix",
					"requires_vision": false,
					"hotkey": "Alt+1",
					"target": "point",
					"energy": 0.0,
					"cooldown": 15.0,
					"initial_coolup": 0.0,
					"desc": "Project a movable 16-radius power & warp-in matrix anywhere on the map (P2: 25E, 0s CD + mass unit teleport).",
				},
				{
					"id": "calldown_orbital_lance",
					"name": "Orbital Strike",
					"full_name": "Orbital Strike",
					"hotkey": "Alt+2",
					"target": "point",
					"energy": 50.0,
					"cooldown": 5.0,
					"initial_coolup": 0.0,
					"desc": "Fire 5 orbital plasma lances dealing 50 AoE (+50 vs Armored) per shot (P3: spawns 5 Unbound Fanatics).",
				},
				{
					"id": "calldown_aegis_overcharge",
					"name": "Aegis Overcharge",
					"full_name": "Aegis Overcharge",
					"hotkey": "Alt+3",
					"target": "none",
					"energy": 50.0,
					"cooldown": 180.0,
					"initial_coolup": 0.0,
					"desc": "Grant a 200-damage absorption barrier for 20s to ALL friendly units of both commanders.",
				},
				{
					"id": "calldown_solar_barrage",
					"name": "Solar Barrage",
					"full_name": "Solar Bombardment",
					"hotkey": "Alt+4",
					"target": "point",
					"energy": 0.0,
					"cooldown": 300.0,
					"initial_coolup": 120.0,
					"desc": "Unleash 200 orbital siege shells across a 16-radius zone over 9 seconds.",
				},
			],
		},
		"hero": {},
		"mastery_sets": [
			{
				"index": 1,
				"title": "Set 1 · Overcharge vs. Aegis Ward",
				"opt_a": "Aegis Overcharge Barrier & Duration",
				"opt_a_fmt": "+%d%% shield/dur",
				"opt_a_mult": 3,
				"opt_b": "Aegis Ward Death-Save Heal",
				"opt_b_fmt": "+%.1f%% heal",
				"opt_b_mult": 0.5,
			},
			{
				"index": 2,
				"title": "Set 2 · Arkship Regen vs. Warp Haste",
				"opt_a": "Arkship Energy & Cooldown Speed",
				"opt_a_fmt": "+%.1f%% regen/CD",
				"opt_a_mult": 1.5,
				"opt_b": "Warp-In Unit Haste (20s)",
				"opt_b_fmt": "+%d%% AS/MS",
				"opt_b_mult": 2,
			},
			{
				"index": 3,
				"title": "Set 3 · Boost vs. Max Arkship Energy",
				"opt_a": "Production Boost Efficiency",
				"opt_a_fmt": "+%.1f%% boost",
				"opt_a_mult": 1.5,
				"opt_b": "Starting & Max Arkship Energy",
				"opt_b_fmt": "+%d energy",
				"opt_b_mult": 3,
			},
		],
		"prestiges": [
			{
				"tier": 0,
				"name": "P0 · Hierarch of the Concord",
				"advantage": "Full Level-15 kit: 200/200 supply, 3-charge warp-ins, allied Aegis Ward, and Arkship Conduit.",
				"disadvantage": "None.",
			},
			{
				"tier": 1,
				"name": "P1 · Valorous Inspirator",
				"advantage": "+100% combat unit active ability power (Whirlwind, Storm, Barrier, Rift Nova, Disintegration) & -50% Archon merge time.",
				"disadvantage": "All combat units cost +30% more Crystal and Aether.",
			},
			{
				"tier": 2,
				"name": "P2 · Matrix Legate",
				"advantage": "Project Power Matrix has 0s cooldown and teleports all of Neral's combat units inside the previous matrix with Warp Haste.",
				"disadvantage": "Project Power Matrix costs 25 Arkship Energy per cast.",
			},
			{
				"tier": 3,
				"name": "P3 · Arkship Commandant",
				"advantage": "Orbital Strike warps in 5 Unbound Fanatics (15s); cuts Aegis Overcharge cost (25E) and cooldown (90s) by 50%.",
				"disadvantage": "Disables Aegis Ward completely; Aegis Overcharge becomes a targeted 18-radius AoE.",
			},
		],
	},
}

# ---------------------------------------------------------------------------
# Profile & Config Normalization
# ---------------------------------------------------------------------------

static func get_commander_def(commander_id: String) -> Dictionary:
	return COMMANDERS.get(commander_id, COMMANDERS["marshal_vale"])

static func default_mastery() -> Array:
	return [[15, 15], [15, 15], [15, 15]]

static func normalize_mastery(raw_sets: Variant) -> Array:
	var out: Array = []
	var src: Array = raw_sets if raw_sets is Array else []
	for i in range(MASTERY_SET_COUNT):
		var pair: Array = src[i] if i < src.size() and src[i] is Array else []
		var a := clampi(int(pair[0]) if pair.size() > 0 else 0, 0, MASTERY_POINTS_PER_SET)
		var b := clampi(int(pair[1]) if pair.size() > 1 else 0, 0, MASTERY_POINTS_PER_SET - a)
		out.append([a, b])
	return out

static func normalize_seat_config(raw: Variant, fallback_id: String = "marshal_vale") -> Dictionary:
	var d: Dictionary = raw if raw is Dictionary else {}
	var cid: String = str(d.get("commander_id", fallback_id))
	if not COMMANDERS.has(cid):
		cid = fallback_id if COMMANDERS.has(fallback_id) else "marshal_vale"
	var prestige: int = clampi(int(d.get("prestige", 0)), 0, 3)
	# Older scenario and replay payloads could omit Masteries entirely.
	var mastery := normalize_mastery(d.get("mastery", default_mastery()))
	return {
		"commander_id": cid,
		"prestige": prestige,
		"mastery": mastery,
	}

static func normalize_match_commanders(raw: Dictionary) -> Dictionary:
	var seat2: Variant = raw.get("2", raw.get(2, {}))
	var seat2_pick := str(seat2.get("commander_id", "")) if seat2 is Dictionary else ""
	var cfg1 := normalize_seat_config(raw.get("1", raw.get(1, {})), "hierarch_neral" if seat2_pick == "marshal_vale" else "marshal_vale")
	var cfg2 := normalize_seat_config(seat2, "marshal_vale" if cfg1.commander_id == "hierarch_neral" else "hierarch_neral")
	return {"1": cfg1, "2": cfg2}

static func commander_conflict(raw: Variant) -> String:
	if not raw is Dictionary or raw.is_empty():
		return ""
	var commanders := normalize_match_commanders(raw)
	var cid: String = commanders["1"].commander_id
	if cid == commanders["2"].commander_id:
		return "%s is selected for both seats. Choose a different commander for one seat." % get_commander_def(cid).name
	return ""

static func _profile_commander_ids(profile: Dictionary) -> Array[String]:
	var s1 := str(profile.get("seat_1_commander", "marshal_vale"))
	var s2 := str(profile.get("seat_2_commander", "hierarch_neral"))
	if not COMMANDERS.has(s1):
		s1 = "marshal_vale"
	if not COMMANDERS.has(s2) or s1 == s2:
		s2 = "marshal_vale" if s1 == "hierarch_neral" else "hierarch_neral"
	return [s1, s2]

static func default_profile() -> Dictionary:
	var cfgs: Dictionary = {}
	for cid in COMMANDER_ORDER:
		cfgs[cid] = {
			"prestige": 0,
			"mastery": normalize_mastery([]),
		}
	return {
		"seat_1_commander": "marshal_vale",
		"seat_2_commander": "hierarch_neral",
		"difficulty": "medium",
		"intensity": 1,
		"configs": cfgs,
	}

static func load_profile() -> Dictionary:
	var base := default_profile()
	if not FileAccess.file_exists(PROFILE_PATH):
		return base
	var raw_text := FileAccess.get_file_as_string(PROFILE_PATH)
	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		return base
	var p: Dictionary = parsed
	base["difficulty"] = str(p.get("difficulty", base.difficulty))
	var intensity: Variant = p.get("intensity")
	if intensity is float or intensity is int:
		base["intensity"] = clampi(int(intensity), 1, 6)
	var picks := _profile_commander_ids(p)
	base["seat_1_commander"] = picks[0]
	base["seat_2_commander"] = picks[1]
	var raw_cfgs: Dictionary = p.get("configs", {}) if p.get("configs") is Dictionary else {}
	for cid in COMMANDER_ORDER:
		var cdict: Dictionary = raw_cfgs.get(cid, {}) if raw_cfgs.get(cid) is Dictionary else {}
		base["configs"][cid] = {
			"prestige": clampi(int(cdict.get("prestige", 0)), 0, 3),
			"mastery": normalize_mastery(cdict.get("mastery", [])),
		}
	return base

static func save_profile(profile: Dictionary) -> void:
	var f := FileAccess.open(PROFILE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(profile, "\t"))
		f.close()

static func build_lobby_payload(profile: Dictionary) -> Dictionary:
	var picks := _profile_commander_ids(profile)
	var s1_id := picks[0]
	var s2_id := picks[1]
	var cfgs: Dictionary = profile.get("configs", {})
	var c1: Dictionary = (cfgs.get(s1_id, {}) as Dictionary).duplicate(true)
	c1["commander_id"] = s1_id
	var c2: Dictionary = (cfgs.get(s2_id, {}) as Dictionary).duplicate(true)
	c2["commander_id"] = s2_id
	return {
		"1": normalize_seat_config(c1, "marshal_vale"),
		"2": normalize_seat_config(c2, "hierarch_neral"),
	}

# ---------------------------------------------------------------------------
# Runtime State Queries
# ---------------------------------------------------------------------------

static func is_active(sim) -> bool:
	if sim == null or not sim.is_coop():
		return false
	var rt: Dictionary = sim.match_state.get("commander_runtime", {})
	return not rt.is_empty() and rt.has("seats")

static func seat_runtime(sim, owner_id: int) -> Dictionary:
	if not is_active(sim):
		return {}
	var seats: Dictionary = sim.match_state.get("commander_runtime", {}).get("seats", {})
	return seats.get(str(owner_id), {})

static func seat_commander_id(sim, owner_id: int) -> String:
	return str(seat_runtime(sim, owner_id).get("commander_id", ""))

static func seat_prestige(sim, owner_id: int) -> int:
	return int(seat_runtime(sim, owner_id).get("prestige", 0))

static func has_commander(sim, owner_id: int, commander_id: String) -> bool:
	return seat_commander_id(sim, owner_id) == commander_id

static func uses_vale_research_tracks(sim, owner_id: int) -> bool:
	return sim.match_state.get("vale_separate_research_tracks", false) and has_commander(sim, owner_id, "marshal_vale")

static func any_allied_commander(sim, commander_id: String) -> int:
	if not is_active(sim):
		return 0
	for s in [1, 2]:
		if seat_commander_id(sim, s) == commander_id:
			return s
	return 0

static func mastery_points(sim, owner_id: int, set_idx_zero_based: int, opt_zero_based: int) -> int:
	var sr := seat_runtime(sim, owner_id)
	if sr.is_empty():
		return 0
	var sets: Array = sr.get("mastery", [])
	if set_idx_zero_based < 0 or set_idx_zero_based >= sets.size():
		return 0
	var pair: Array = sets[set_idx_zero_based]
	return int(pair[opt_zero_based]) if opt_zero_based >= 0 and opt_zero_based < pair.size() else 0

static func _vale_calldown_cooldown(cd: Dictionary, mastery_pair: Array) -> float:
	var option := 0 if cd["id"] == "calldown_flagship_starfall" else 1
	return maxf(60.0, float(cd["cooldown"]) - 4.0 * float(mastery_pair[option]))

static func calldown_effective_spec(sim, owner_id: int, cmd_id: String) -> Dictionary:
	var sr := seat_runtime(sim, owner_id)
	if sr.is_empty():
		return {}
	var cid := str(sr.get("commander_id", ""))
	var prestige := int(sr.get("prestige", 0))
	var cdef := get_commander_def(cid)
	var tb: Dictionary = cdef.get("top_bar", {})
	for raw_cd in tb.get("calldowns", []):
		var cd: Dictionary = raw_cd
		if str(cd.get("id", "")) != cmd_id:
			continue
		var out := cd.duplicate(true)
		if cid == "marshal_vale":
			out["cooldown"] = _vale_calldown_cooldown(cd, sr["mastery"][1])
		elif cid == "hierarch_neral":
			var cd_speed := 1.0 + 0.015 * float(mastery_points(sim, owner_id, 1, 0))
			out["cooldown"] = float(out["cooldown"]) / cd_speed
			if cmd_id == "calldown_power_matrix" and prestige == 2:
				out["cooldown"] = 0.0
				out["energy"] = 25.0
			elif cmd_id == "calldown_aegis_overcharge" and prestige == 3:
				out["energy"] = 25.0
				out["cooldown"] = 90.0 / cd_speed
				out["target"] = "point"
		return out
	return {}

static func calldown_block_reason(sim, owner_id: int, cmd_id: String) -> String:
	var sr := seat_runtime(sim, owner_id)
	if sr.is_empty():
		return "Co-op Commander Top-Bar is not active."
	var spec := calldown_effective_spec(sim, owner_id, cmd_id)
	if spec.is_empty():
		return "Calldown unavailable for this commander."
	var cds: Dictionary = sr.get("cooldowns", {})
	var rem_ticks: int = maxi(0, int(cds.get(cmd_id, 0)) - sim.tick)
	if rem_ticks > 0:
		return "%s ready in %.0fs." % [str(spec.get("name", "Calldown")), ceil(float(rem_ticks) / float(sim.TICK_RATE))]
	var e_cost := float(spec.get("energy", 0.0))
	if e_cost > 0.0 and float(sr.get("energy", 0.0)) < e_cost:
		return "Requires %d Arkship Energy." % int(round(e_cost))
	return ""

# ---------------------------------------------------------------------------
# Match Setup & Starting Base Conversion
# ---------------------------------------------------------------------------

static func setup_match(sim, raw_commanders: Variant, legacy_vale_surge: bool, vaelis_initial_spawn_seconds: int) -> void:
	if not (raw_commanders is Dictionary) or (raw_commanders as Dictionary).is_empty():
		return
	var commanders := normalize_match_commanders(raw_commanders)
	sim.match_state["coop_commanders"] = commanders
	sim.match_state["vaelis_initial_spawn_seconds"] = vaelis_initial_spawn_seconds

	var seats_rt: Dictionary = {}
	for seat in [1, 2]:
		var cfg: Dictionary = commanders[str(seat)]
		var cid: String = str(cfg["commander_id"])
		var prestige: int = int(cfg["prestige"])
		var mastery: Array = cfg["mastery"]
		var cdef := get_commander_def(cid)
		var tb: Dictionary = cdef.get("top_bar", {})
		var m3b: int = int(mastery[2][1])
		var m2a: int = int(mastery[1][0])
		var max_e: float = float(tb.get("max_energy", 0.0))
		var start_e: float = float(tb.get("start_energy", 0.0))
		var regen_per_sec: float = float(tb.get("regen_per_min", 0.0)) / 60.0
		if cid == "hierarch_neral":
			max_e += 3.0 * float(m3b)
			start_e += 3.0 * float(m3b)
			regen_per_sec *= (1.0 + 0.015 * float(m2a))
		var cooldowns: Dictionary = {}
		for cd in tb.get("calldowns", []):
			var init_sec := float(cd.get("initial_coolup", 0.0))
			if cid == "marshal_vale" and sim.match_state.get("vale_full_starting_cooldowns", true):
				init_sec = _vale_calldown_cooldown(cd, mastery[1])
			cooldowns[str(cd["id"])] = sim.tick + int(round(init_sec * float(sim.TICK_RATE)))
		seats_rt[str(seat)] = {
			"commander_id": cid,
			"prestige": prestige,
			"mastery": mastery.duplicate(true),
			"energy": start_e,
			"max_energy": max_e,
			"energy_regen_per_sec": regen_per_sec,
			"cooldowns": cooldowns,
			"cd_frac_accum": 0.0,
			"hero_tag": 0,
			"hero_respawn_tick": vaelis_initial_spawn_seconds * sim.TICK_RATE if cid == "matriarch_vaelis" else -1,
			"hero_initial_spawned": false,
			"power_matrix_tag": 0,
		}

	sim.match_state["commander_runtime"] = {
		"seats": seats_rt,
		"aegis_ward_cd": {},
		"assimilation_auras": [],
		"solar_barrages": [],
		"orbital_lances": [],
		"harrier_strikes": [],
		"vaelis_damage_pulses": [],
		"disintegrations": {},
		"whirlwinds": {},
		"chrysalis_cocoons": {},
	}

	sim.match_state["legacy_vale_surge"] = legacy_vale_surge
	for seat in [1, 2]:
		_convert_seat_starting_base(sim, seat, legacy_vale_surge)

	sim._rebuild_astar_grid()
	sim._recompute_supplies()

static func _convert_seat_starting_base(sim, seat: int, legacy_vale_surge: bool) -> void:
	var sr := seat_runtime(sim, seat)
	if sr.is_empty() or not sim.players.has(seat):
		return
	var cid := str(sr["commander_id"])
	var cdef := get_commander_def(cid)
	var faction := str(cdef["faction"])
	var p: Dictionary = sim.players[seat]
	p["faction"] = faction
	p["name"] = str(cdef["name"])
	var upg: Dictionary = p.get("upgrades", {})

	var hall_pos := Vector2(168, 226) if seat == 1 else Vector2(252, 312)
	var worker_positions: Array[Vector2] = []
	var remove_tags: Array[int] = []
	for u in sim.units.values():
		if int(u.get("owner", 0)) != seat:
			continue
		if bool(u.get("is_town_hall", false)) or str(u.get("unit_type", "")) == "colony_hub":
			hall_pos = u.pos
			if faction != "humans":
				remove_tags.append(int(u.tag))
		elif bool(u.get("is_worker", false)):
			worker_positions.append(u.pos)
			if faction != "humans":
				remove_tags.append(int(u.tag))

	if cid == "marshal_vale":
		p["surge_efficiency"] = legacy_vale_surge
		upg["concussive_shells"] = 1
		upg["combat_shields"] = 1
		for u in sim.units.values():
			if int(u.get("owner", 0)) == seat:
				modify_unit_spawn(sim, u)
		return

	# Remove default Meridian Colony Hub & Pioneers for Monster/Alien commanders
	for rtag in remove_tags:
		if sim.units.has(rtag):
			sim._release_mining_slot(sim.units[rtag])
			sim.units.erase(rtag)

	if cid == "matriarch_vaelis":
		upg["metabolic_boost"] = 1
		upg["adrenal_glands"] = 1
		upg["grooved_spines"] = 1
		upg["muscular_augments"] = 1
		upg["seismic_spines"] = 1
		upg["chitinous_plating"] = 1
		upg["anabolic_synthesis"] = 1
		upg["burrow"] = 1
		var nest: Dictionary = sim.spawn_unit("brood_nest", seat, hall_pos)
		if not nest.is_empty():
			nest["brood_slots"] = 3
			nest["living_ground_radius"] = 28.0
			_seed_living_ground_rings(sim, 6)
		var sac_offset := Vector2(-9.0, -9.0) if seat == 1 else Vector2(9.0, -9.0)
		sim.spawn_unit("drift_sac", seat, hall_pos + sac_offset)
		for idx in range(worker_positions.size()):
			var w: Dictionary = sim.spawn_unit("forager", seat, worker_positions[idx])
			if not w.is_empty():
				sim.issue_SmartHarvest(int(w.tag))
	elif cid == "hierarch_neral":
		upg["transit"] = 1
		upg["charge"] = 1
		upg["phase_step"] = 1
		upg["canticle_storm"] = 1
		upg["extended_prism"] = 1
		upg["wisp_thrusters"] = 1
		var nexus: Dictionary = sim.spawn_unit("heartstone", seat, hall_pos)
		if not nexus.is_empty():
			nexus["energy"] = 50.0
		for idx in range(worker_positions.size()):
			var m: Dictionary = sim.spawn_unit("mote", seat, worker_positions[idx])
			if not m.is_empty():
				sim.issue_SmartHarvest(int(m.tag))

# ---------------------------------------------------------------------------
# Unit Spawn Modifiers, Costs, Build/Train Speeds & Supply Rules
# ---------------------------------------------------------------------------

static func modify_unit_spawn(sim, u: Dictionary) -> void:
	if not is_active(sim) or u.is_empty():
		return
	var owner_id := int(u.get("owner", 0))
	if owner_id not in [1, 2]:
		return
	var cid := seat_commander_id(sim, owner_id)
	var prestige := seat_prestige(sim, owner_id)
	var utype := str(u.get("unit_type", ""))
	var base_abils: Array = sim.unit_definition_for(utype, owner_id).get("abilities", [])
	var abils: Array = (u.get("abilities", base_abils) as Array).duplicate()

	if cid == "marshal_vale":
		if utype == "muster_hall":
			u["build_total_time"] = maxf(2.0, float(u.get("build_total_time", 24.0)) * 0.5)
		if utype == "torchguard":
			u["max_hp"] = 200.0
			u["hp"] = 200.0
			u["armor"] = 3.0
			if "surge" not in abils:
				abils.append("surge")
			if u.has("weapon"):
				var w := (u["weapon"] as Dictionary).duplicate(true)
				w["range"] = float(w.get("range", 5.0)) * 1.35
				w["cone_angle"] = float(w.get("cone_angle", 55.0)) * 1.4
				u["weapon"] = w
		elif utype == "rifleman":
			u["max_hp"] = 55.0
			u["hp"] = 55.0
		if prestige == 1 and utype in VALE_BIO_UNITS and not bool(u.get("is_worker", false)):
			u["max_hp"] = float(u["max_hp"]) * 2.0
			u["hp"] = float(u["max_hp"])
		if utype in ["triage_specialist", "breacher", "torchguard"]:
			var upgrades: Dictionary = sim.players[owner_id].upgrades
			for upgrade in VALE_INFANTRY_RESEARCH:
				if upgrades.get(upgrade, 0):
					apply_vale_infantry_upgrade(u, upgrade, true)
		if utype == "colony_hub" and prestige == 1:
			abils.erase("deploy_prospector")
		if utype == "rail_skimmer" and "plant_sentinel_mine" not in abils:
			abils.append("plant_sentinel_mine")
		if _is_vale_armory_unit(utype) and "vale_afterburners" not in abils:
			abils.append("vale_afterburners")
		if utype == "workshop" and not sim.match_state.get("vale_limited_workshop_roster", true):
			for tr_w in ["train_rail_skimmer", "train_sentinel_mine"]:
				if tr_w not in abils and sim.get_node("/root/RTSData").abilities.has(tr_w):
					abils.append(tr_w)

	elif cid == "matriarch_vaelis":
		if utype == "spore_nursery":
			abils = base_abils.duplicate()
		elif utype == "matriarch_vaelis":
			u["shields"] = 0.0
			u["weapon"] = (sim.unit_definition_for("matriarch_vaelis", owner_id).get("weapon", {}) as Dictionary).duplicate(true)
			u["vaelis_fury_stacks"] = 0
			u["vaelis_fury_until"] = 0
			if sim.match_state.get("vaelis_combat_balance", false):
				u["vaelis_carapace"] = true
				u["max_shields"] = 200.0
				var regen := 7.5 + 0.075 * float(mastery_points(sim, owner_id, 0, 0))
				u["energy_profile"] = {"max": 100.0, "regen": regen}
				u["energy"] = 100.0
				var cooldowns: Dictionary = seat_runtime(sim, owner_id).cooldowns
				u["vaelis_wave_ready"] = int(cooldowns.get("vaelis_immobilization_wave", VAELIS_WAVE_INITIAL_SECONDS * sim.TICK_RATE))
				u["cd_vaelis_assimilation_aura"] = int(cooldowns.get("vaelis_assimilation_aura", 0))
			else:
				u["vaelis_wave_ready"] = maxi(120 * sim.TICK_RATE, sim.tick + 35 * sim.TICK_RATE)
			if prestige == 3:
				abils = ["move", "stop", "hold_position", "attack", "vaelis_kinetic_blast", "vaelis_crushing_grip", "vaelis_assimilation_aura", "vaelis_immobilization_wave"]
			else:
				abils = ["move", "stop", "hold_position", "attack", "vaelis_leaping_strike", "vaelis_psionic_shift", "vaelis_assimilation_aura", "vaelis_immobilization_wave"]
		elif utype == "skitterling":
			u["max_hp"] = float(u.get("max_hp", 35.0)) + 10.0
			u["hp"] = float(u["max_hp"])
			u["speed"] = float(u.get("speed", 8.0)) * 1.35
			u["coop_shredding_claws"] = true
		elif utype == "bile_crawler":
			if u.has("weapon"):
				var wc := (u["weapon"] as Dictionary).duplicate(true)
				wc["range"] = float(wc.get("range", 8.0)) + 2.0
				u["weapon"] = wc
			if "crawler_frenzy" not in abils:
				abils.append("crawler_frenzy")
			if "morph_spine_ambusher" not in abils:
				abils.append("morph_spine_ambusher")
		elif utype == "needlewing":
			if u.has("weapon"):
				var wn := (u["weapon"] as Dictionary).duplicate(true)
				wn["bounce_range"] = 7.5
				wn["bounce_falloff"] = [1.10, 1.21, 1.33, 1.46, 1.61]
				u["weapon"] = wn
			if "morph_brood_siege_flyer" not in abils:
				abils.append("morph_brood_siege_flyer")
		elif utype == "carapace_bulwark":
			u["armor"] = float(u.get("armor", 2.0)) + 2.0
			u["coop_life_leech"] = 0.40
			u["coop_chrysalis_rebirth"] = true
			if "bulwark_burrow_charge" not in abils:
				abils.append("bulwark_burrow_charge")
		elif utype == "tunnel_mouth":
			if "summon_brood_worm" not in abils:
				abils.append("summon_brood_worm")
			if "load_brood_tunnel" not in abils:
				abils.append("load_brood_tunnel")
			if "unload_brood_tunnel" not in abils:
				abils.append("unload_brood_tunnel")
		elif utype == "brood_tunnel_worm":
			u["is_detector"] = true
			u["detector_radius"] = 16.0
			u["detection_radius"] = 16.0
			u["living_ground_radius"] = 18.0
			if not sim._detectors.has(u):
				sim._detectors.append(u)
			_seed_living_ground_rings(sim, 3)
		elif utype == "forager" and prestige == 1:
			abils.erase("build_tunnel_mouth")

	elif cid == "hierarch_neral":
		if utype in ["sunblade", "unbound_fanatic"]:
			u["speed"] = maxf(float(u.get("speed", 6.2)), 7.6)
			if "sunblade_whirlwind" not in abils:
				abils.append("sunblade_whirlwind")
		elif utype == "skirmisher":
			u["max_hp"] = maxf(float(u.get("max_hp", 100.0)), 120.0)
			u["hp"] = float(u["max_hp"])
			u["coop_combat_shield_regen"] = true
		elif utype == "storm_scribe":
			u["energy_profile"] = {"start": 200.0, "max": 200.0, "regen": 1.0}
			u["energy"] = 200.0
			for sp in ["canticle_storm", "scribe_feedback", "merge_archon"]:
				if sp not in abils:
					abils.append(sp)
		elif utype == "lattice_archon":
			u["name"] = "High Archon"
			u["energy_profile"] = {"start": 200.0, "max": 200.0, "regen": 1.0}
			u["energy"] = 200.0
			for sp_a in ["canticle_storm", "scribe_feedback"]:
				if sp_a not in abils:
					abils.append(sp_a)
		elif utype == "crownspire":
			if "crownspire_disintegration" not in abils:
				abils.append("crownspire_disintegration")
		elif utype in ["waystone", "transit_waystone", "robotics_foundry", "star_assembly"]:
			u["coop_warp_charges"] = 3
			u["coop_warp_max_charges"] = 3
			u["coop_warp_recharge_accum"] = 0.0
			if utype in ["waystone", "transit_waystone"]:
				for tr_n in ["train_sunblade", "train_skirmisher", "train_storm_scribe"]:
					if tr_n not in abils:
						abils.append(tr_n)
			elif utype == "star_assembly":
				for tr_s in ["train_dawn_interceptor", "train_crownspire"]:
					if tr_s not in abils:
						abils.append(tr_s)

	u["abilities"] = abils

static func apply_vale_infantry_upgrade(unit: Dictionary, upgrade: String, newly_spawned: bool = false) -> void:
	if unit.unit_type != VALE_INFANTRY_RESEARCH[upgrade].unit_type:
		return
	match upgrade:
		"medic_injector":
			var config: Dictionary = unit.support.duplicate()
			config.rate *= 1.3
			unit.support = config
		"medic_cells":
			var config: Dictionary = unit.support.duplicate()
			config["hp_per_energy"] = float(config.get("hp_per_energy", 1.0)) / 0.75
			config.starting_energy = minf(config.max_energy, config.starting_energy + 25.0)
			unit.support = config
			if newly_spawned:
				unit.energy = config.starting_energy
		"breacher_foam":
			unit.max_hp += 25.0
			unit.hp += 25.0
		"torch_suit":
			unit.armor += 2.0
			unit["armor_refit_bonus"] = float(unit.get("armor_refit_bonus", 0.0)) + 2.0

static func _is_vale_armory_unit(unit_type: String) -> bool:
	return unit_type in VALE_MECH_GROUND or unit_type in VALE_STARSHIPS or unit_type == "kestrel_assault"

static func _uses_vale_armory_upgrades(sim) -> bool:
	return not sim.replay_playing or sim.replay_effective_vale_armory_upgrades

static func vale_afterburners_researched(sim, owner_id: int) -> bool:
	return not _uses_vale_armory_upgrades(sim) or bool(sim.players.get(owner_id, {}).get("upgrades", {}).get("vale_afterburners", 0))

static func vale_optics_range_bonus(sim, unit: Dictionary) -> float:
	if not _uses_vale_armory_upgrades(sim) or not sim.players.get(unit.owner, {}).get("upgrades", {}).get("vale_optics", 0):
		return 0.0
	return 1.5 if _is_vale_armory_unit(unit.unit_type) and has_commander(sim, unit.owner, "marshal_vale") else 0.0

static func unit_definition_override(sim, unit_type: String, owner_id: int, base_def: Dictionary) -> Dictionary:
	if owner_id not in [1, 2] or base_def.is_empty():
		return base_def
	if unit_type == "field_bunker" and sim != null and sim.is_coop() and base_def.get("campaign_only", false):
		var bunker := base_def.duplicate()
		bunker["campaign_only"] = false
		return bunker
	# Ordinary troops use their base definitions. Only structures, the Pioneer, and Vaelis can have overrides.
	if (not base_def.get("is_structure", false) and unit_type != "pioneer" and unit_type != "matriarch_vaelis") or not is_active(sim):
		return base_def
	var cid := seat_commander_id(sim, owner_id)
	if cid == "marshal_vale":
		if unit_type == "pioneer":
			var pioneer := base_def.duplicate()
			if not pioneer.abilities.has("build_vehicle_armory"):
				pioneer["abilities"] = pioneer.abilities + ["build_vehicle_armory"]
			return pioneer
		if unit_type == "field_armory":
			var armory := base_def.duplicate()
			armory["campaign_only"] = false
			if uses_vale_research_tracks(sim, owner_id):
				armory["abilities"] = ["research_infantry_weapons", "research_infantry_armor"]
			return armory
		if unit_type == "sentry_turret" and sim.match_state.get("vale_anti_air_turrets", false):
			var turret := base_def.duplicate()
			turret["blurb"] = "Fires missiles at aircraft and reveals cloaked enemies. Requires a Muster Hall."
			turret["weapon"] = base_def.weapon.merged({"targets_ground": false}, true)
			return turret
		if unit_type == "muster_hall":
			var hall := base_def.duplicate()
			hall.abilities = base_def.abilities.duplicate()
			for upgrade in VALE_INFANTRY_RESEARCH:
				hall.abilities.append("research_" + upgrade)
			return hall
		if unit_type in ["workshop", "airframe_hangar", "vehicle_armory"]:
			var rebel_raider := seat_prestige(sim, owner_id) == 3
			var structure := base_def.duplicate(true)
			if unit_type == "workshop":
				structure["trains"] = ["howitzer", "rail_skimmer", "sentinel_mine", "cinder_runner"]
				var abilities: Array = structure.abilities
				abilities.erase("research_weapons")
				abilities.erase("research_armor")
				abilities.append_array(["attach_research_module", "research_infernal_catalyst",
					"research_smart_servos", "research_drilling_claws"])
				if sim.match_state.get("vale_limited_workshop_roster", true):
					structure["trains"] = ["howitzer", "rail_skimmer"]
					structure["abilities"] = abilities.filter(func(id):
						return not id.begins_with("train_") or id.trim_prefix("train_") in structure.trains)
					if "train_rail_skimmer" not in structure.abilities:
						structure.abilities.append("train_rail_skimmer")
					structure["blurb"] = "Builds Howitzers and Rail Skimmers. Accepts a Research Module for vehicle upgrades."
				elif rebel_raider:
					structure["blurb"] = "Builds ground vehicles and accepts a Research Module for vehicle upgrades."
			elif unit_type == "airframe_hangar":
				structure["trains"] = ["kestrel_interceptor", "night_harrier", "dreadnought", "rampart_transport"]
				structure.abilities.append("attach_research_module")
				for upgrade in VALE_HARRIER_RESEARCH:
					structure.abilities.append("research_" + upgrade)
				for unit in structure.trains:
					var training := "train_" + str(unit)
					if not structure.abilities.has(training):
						structure.abilities.append(training)
				if rebel_raider:
					structure["blurb"] = "Builds Kestrel Interceptors, Night Harriers, Dreadnoughts, and Rampart Transports."
			elif unit_type == "vehicle_armory":
				if uses_vale_research_tracks(sim, owner_id):
					var research := ["research_vehicle_weapons", "research_vehicle_plating"]
					if not sim.match_state.get("vale_shared_vehicle_weapons", false):
						research.insert(1, "research_ship_weapons")
					structure["abilities"] = research
					structure["blurb"] = "Researches weapons and plating for vehicles and ships, plus Afterburners and Advanced Optics."
				for upgrade in VALE_ARMORY_RESEARCH_TIMES:
					structure.abilities.append("research_" + upgrade)
			if rebel_raider:
				structure["requires"] = []
				structure.erase("requires_any")
			return structure
	elif cid == "matriarch_vaelis":
		if unit_type == "brood_nest":
			var d3 := base_def.duplicate(true)
			d3["trains"] = ["forager", "brood_keeper", "skitterling", "bile_crawler", "blight_hurler", "drift_sac", "needlewing", "carapace_bulwark"]
			return d3
		if unit_type == "spore_nursery" and sim.match_state.get("vaelis_combat_balance", false):
			var nursery := base_def.duplicate(true)
			nursery.abilities.append_array(["research_vaelis_chain_reaction", "research_vaelis_ability_efficiency"])
			return nursery
		if unit_type == "matriarch_vaelis":
			var dv := base_def.duplicate(true)
			var wv: Dictionary = (dv.get("weapon", {}) as Dictionary).duplicate(true)
			wv["damage"] = 40.0 + float(mastery_points(sim, owner_id, 0, 1))
			if seat_prestige(sim, owner_id) == 3:
				wv["name"] = "Psionic Energy Blast"
				wv["sfx"] = "archon_shockwave"
				wv["attack_type"] = "ranged"
				wv["targets_air"] = true
				wv["targets_ground"] = true
				wv["range"] = 10.5
			if sim.match_state.get("vaelis_combat_balance", false):
				wv["bonus"] = {}
				wv["period"] = 1.5
				wv["range"] = 7.5
				wv["targets_air"] = true
			dv["weapon"] = wv
			return dv
	elif cid == "hierarch_neral":
		if unit_type in ["waystone", "transit_waystone"]:
			var d4 := base_def.duplicate(true)
			d4["trains"] = ["sunblade", "skirmisher", "aegis_warden", "storm_scribe"]
			return d4
		if unit_type == "robotics_foundry":
			var d5 := base_def.duplicate(true)
			d5["trains"] = ["farsight_wisp", "lumen_carrier", "bastion_walker", "spire_walker", "rift_engine"]
			return d5
		if unit_type == "star_assembly":
			var d6 := base_def.duplicate(true)
			d6["trains"] = ["dawn_interceptor", "prism_ray", "horizon_lancer", "fleet_carrier", "sunseer", "crownspire"]
			return d6
	return base_def

static func blocks_structure_build(sim, owner_id: int, structure_type: String) -> bool:
	if has_commander(sim, owner_id, "matriarch_vaelis") and seat_prestige(sim, owner_id) == 1:
		if structure_type in ["tunnel_mouth", "brood_tunnel_worm"]:
			return true
	return false

static func adjust_unit_costs_and_time(sim, owner_id: int, unit_type: String, u_def: Dictionary, crystal_cost: int, aether_cost: int, train_time: float) -> Dictionary:
	var out := {"crystal": crystal_cost, "aether": aether_cost, "time": train_time}
	if not is_active(sim) or owner_id not in [1, 2]:
		return out
	var cid := seat_commander_id(sim, owner_id)
	var prestige := seat_prestige(sim, owner_id)
	var is_worker := bool(u_def.get("is_worker", false))
	var is_mech := (u_def.get("attributes", []) as Array).has("Mechanical")

	if cid == "marshal_vale":
		if not is_worker:
			out["time"] = maxf(1.5, train_time * 0.5)
			if prestige == 3:
				out["crystal"] = int(round(float(out["crystal"]) * 1.35))
		if is_mech and prestige != 2 and out["aether"] > 0:
			out["aether"] = int(round(float(out["aether"]) * 0.80))
		if prestige == 3 and unit_type in VALE_STARSHIPS and out["aether"] > 0:
			out["aether"] = int(round(float(out["aether"]) * 0.70))

	elif cid == "matriarch_vaelis":
		if not is_worker and out["aether"] > 0:
			var m2a := float(mastery_points(sim, owner_id, 1, 0))
			out["aether"] = maxi(0, int(round(float(out["aether"]) * (1.0 - 0.01 * m2a))))

	elif cid == "hierarch_neral":
		if not is_worker:
			out["time"] = 2.0 # Swift Retribution rapid warp-in!
			if prestige == 1:
				out["crystal"] = int(round(float(out["crystal"]) * 1.30))
				out["aether"] = int(round(float(out["aether"]) * 1.30))

	return out

static func adjust_research_cost_and_time(sim, owner_id: int, crystal: int, aether: int, duration: float) -> Dictionary:
	var out := {"crystal": crystal, "aether": aether, "time": duration}
	if not is_active(sim) or owner_id not in [1, 2]:
		return out
	var cid := seat_commander_id(sim, owner_id)
	if cid == "marshal_vale":
		var m1a := float(mastery_points(sim, owner_id, 0, 0))
		var mult := maxf(0.40, 1.0 - 0.02 * m1a)
		out["crystal"] = int(round(float(crystal) * mult))
		out["aether"] = int(round(float(aether) * mult))
	elif cid == "matriarch_vaelis":
		var m3a := float(mastery_points(sim, owner_id, 2, 0))
		var mult_v := maxf(0.40, 1.0 - 0.02 * m3a)
		out["crystal"] = int(round(float(crystal) * mult_v))
		out["aether"] = int(round(float(aether) * mult_v))
		out["time"] = maxf(4.0, duration * mult_v)
	return out

static func adjust_construction_time(sim, owner_id: int, structure_type: String, base_time: float) -> float:
	if has_commander(sim, owner_id, "marshal_vale") and structure_type == "muster_hall":
		return base_time * 0.5
	return base_time

static func apply_supply_overrides(sim) -> void:
	if not is_active(sim):
		return
	for seat in [1, 2]:
		if has_commander(sim, seat, "hierarch_neral") and sim.players.has(seat):
			sim.players[seat]["supply_cap"] = 200

static func on_unit_trained_from_structure(sim, structure: Dictionary, new_unit: Dictionary) -> void:
	if not is_active(sim) or new_unit.is_empty() or bool(new_unit.get("is_worker", false)):
		return
	var owner_id := int(structure.get("owner", 0))
	var cid := seat_commander_id(sim, owner_id)
	if cid == "marshal_vale":
		# Orbital Drop-Pod deployment directly to structure rally point + Drop-Pod Haste (Mastery 1B)!
		var route: Array = structure.get("rally_route", [])
		if not route.is_empty():
			var dest: Vector2 = sim.rally_waypoint_position(route.front())
			if dest.is_finite() and dest.distance_to(structure.pos) <= 220.0:
				var drop_site: Vector2 = _find_drop_pod_landing(sim, dest, new_unit)
				if drop_site.is_finite():
					new_unit["pos"] = drop_site
					new_unit["prev_pos"] = drop_site
					new_unit["home_pos"] = drop_site
					new_unit["orders"].clear()
					new_unit["path"].clear()
					sim._refresh_vision()
					sim.ability_triggered.emit(new_unit, "orbital_drop_pod", drop_site)
		var m1b := float(mastery_points(sim, owner_id, 0, 1))
		if m1b > 0.0:
			new_unit["coop_haste_bonus"] = 0.02 * m1b
			new_unit["coop_haste_until"] = sim.tick + 15 * sim.TICK_RATE
	elif cid == "hierarch_neral":
		# Swift Retribution: warp directly to Projected Power Matrix if rallied nearby, and apply Warp-In Haste (Mastery 2B)!
		var sr := seat_runtime(sim, owner_id)
		var pm_tag := int(sr.get("power_matrix_tag", 0))
		if pm_tag > 0 and sim.units.has(pm_tag):
			var pm: Dictionary = sim.units[pm_tag]
			var route_n: Array = structure.get("rally_route", [])
			var target_pt: Vector2 = sim.rally_waypoint_position(route_n.front()) if not route_n.is_empty() else Vector2.INF
			if target_pt.is_finite() and target_pt.distance_to(pm.pos) <= 22.0:
				var empty_arr: Array[Dictionary] = []
				var warp_site: Vector2 = sim._rally_spawn_position(pm, target_pt, str(new_unit.unit_type), empty_arr)
				if warp_site.is_finite():
					new_unit["pos"] = warp_site
					new_unit["prev_pos"] = warp_site
		var m2b := float(mastery_points(sim, owner_id, 1, 1))
		if m2b > 0.0:
			new_unit["coop_haste_bonus"] = 0.02 * m2b
			new_unit["coop_haste_until"] = sim.tick + 20 * sim.TICK_RATE

static func _find_drop_pod_landing(sim, dest: Vector2, unit: Dictionary) -> Vector2:
	var rad: float = float(unit.get("radius", 1.0))
	var is_air: bool = float(unit.get("flight_height", 0.0)) > 0.0
	var utag: int = int(unit.get("tag", 0))
	var clamped: Vector2 = dest.clamp(Vector2(4.0, 4.0), Vector2(float(sim.map_width) - 4.0, float(sim.map_height) - 4.0))
	if is_air:
		return clamped
	if not sim._is_point_blocked_by_static(clamped, rad) and not sim._ground_mobile_overlaps(clamped, rad, utag):
		return clamped
	for ring in [1.8, 3.4, 5.2, 7.0]:
		for i in range(12):
			var cand: Vector2 = (clamped + Vector2.from_angle(float(i) * TAU / 12.0) * float(ring)).clamp(
				Vector2(4.0, 4.0), Vector2(float(sim.map_width) - 4.0, float(sim.map_height) - 4.0))
			if not sim._is_point_blocked_by_static(cand, rad) and not sim._ground_mobile_overlaps(cand, rad, utag):
				return cand
	return sim._find_nearest_walkable_cell(clamped, rad)

# ---------------------------------------------------------------------------
# Combat Speed, Movement Speed, Damage & Lethal-Damage Hooks
# ---------------------------------------------------------------------------

static func attack_speed_multiplier(sim, unit: Dictionary) -> float:
	var owner_id := int(unit.get("owner", 0))
	if owner_id not in [1, 2] or bool(unit.get("is_structure", false)) or not is_active(sim):
		return 1.0
	var seats: Dictionary = sim.match_state.commander_runtime.seats
	var seat_one: Dictionary = seats.get("1", {})
	var seat_two: Dictionary = seats.get("2", {})
	var commander_one: String = str(seat_one.get("commander_id", ""))
	var commander_two: String = str(seat_two.get("commander_id", ""))
	var commander := commander_one if owner_id == 1 else commander_two
	var mult := 1.0

	# Frontier Munitions boosts both commanders' non-worker units.
	if (commander_one == "marshal_vale" or commander_two == "marshal_vale") and not bool(unit.get("is_worker", false)):
		mult *= 1.15

	# Virulent Living Ground is stronger with Vaelis's first prestige.
	var vaelis_creep_bonus := 0.0
	if (commander_one == "matriarch_vaelis" or commander_two == "matriarch_vaelis") \
			and float(unit.get("flight_height", 0.0)) <= 0.0 and sim.has_living_ground(unit.pos):
		var vaelis: Dictionary = seat_one if commander_one == "matriarch_vaelis" else seat_two
		var creep_bonus := 0.60 if int(vaelis.get("prestige", 0)) == 1 else 0.30
		if unit.get("vaelis_carapace", false):
			vaelis_creep_bonus = creep_bonus
		else:
			mult *= 1.0 + creep_bonus

	# 3. Drop-Pod Haste / Warp-In Haste
	if int(unit.get("coop_haste_until", 0)) > sim.tick:
		mult *= (1.0 + float(unit.get("coop_haste_bonus", 0.0)))

	# 4. Marshal Vale Mastery 3B (Mech AS) & P2 Afterburners AS
	if commander == "marshal_vale":
		if (unit.get("attributes", []) as Array).has("Mechanical"):
			mult *= (1.0 + 0.01 * float(mastery_points(sim, owner_id, 2, 1)))
		if int(unit.get("afterburners_until", 0)) > sim.tick and seat_prestige(sim, owner_id) == 2:
			mult *= 2.0

	# 5. Matriarch Vaelis Fury stacks, Mastery 3B, Skitterling Adrenal & Bile Crawler Frenzy
	if commander == "matriarch_vaelis":
		var utype := str(unit.get("unit_type", ""))
		if utype == "matriarch_vaelis":
			var stacks: int = int(unit.get("vaelis_fury_stacks", 0)) if int(unit.get("vaelis_fury_until", 0)) > sim.tick else 0
			mult *= 1.0 + vaelis_creep_bonus + 0.10 * float(stacks) + 0.01 * float(mastery_points(sim, owner_id, 2, 1))
		elif utype == "skitterling":
			mult *= 1.40
		elif utype == "bile_crawler" and int(unit.get("frenzy_until", 0)) > sim.tick:
			mult *= 1.50

	return mult

static func move_speed_multiplier(sim, unit: Dictionary) -> float:
	if not is_active(sim):
		return 1.0
	var mult := 1.0
	if int(unit.get("coop_haste_until", 0)) > sim.tick:
		mult *= (1.0 + float(unit.get("coop_haste_bonus", 0.0)))
	if int(unit.get("afterburners_until", 0)) > sim.tick:
		var p2 := seat_prestige(sim, int(unit.get("owner", 0))) == 2
		mult *= (1.5 if p2 else 2.0)
	if int(unit.get("frenzy_until", 0)) > sim.tick:
		mult *= 1.35
	return mult

static func incoming_damage_multiplier(sim, attacker: Dictionary, target: Dictionary, weapon: Dictionary) -> float:
	if not is_active(sim):
		return 1.0
	if int(target.get("coop_invulnerable_until", 0)) > sim.tick:
		return 0.0
	var mult := 1.0
	var t_owner := int(target.get("owner", 0))
	if t_owner in [1, 2]:
		# Stabilizer Medpacks: -25% damage taken while actively healed by a Triage Specialist
		if int(target.get("stabilizer_medpack_until", 0)) > sim.tick:
			mult *= 0.75
		# Point Defense Drone: -50% ranged weapon damage within 16.0 radius of an active PDD
		if not weapon.is_empty() and sim.is_ranged_weapon(weapon) and sim.has_coop_aura_in_radius("point_defense_drone", target.pos, 16.0):
			mult *= 0.5
	# Flagship Starfall's Command Aura: +15% weapon damage to friendly units within 18.0 of The Starfall
	var a_owner := int(attacker.get("owner", 0))
	if a_owner in [1, 2] and not bool(attacker.get("is_structure", false)) \
			and sim.has_coop_aura_in_radius("flagship_starfall", attacker.pos, 18.0):
		mult *= 1.15
	return mult

static func absorb_overcharge_barrier(sim, target: Dictionary, dmg: float) -> float:
	if not is_active(sim) or dmg <= 0.0:
		return dmg
	if int(target.get("aegis_overcharge_until", 0)) > sim.tick:
		var barrier := float(target.get("aegis_overcharge_hp", 0.0))
		if barrier > 0.0:
			var absorbed := minf(dmg, barrier)
			target["aegis_overcharge_hp"] = barrier - absorbed
			return dmg - absorbed
	return dmg

static func on_weapon_hit(sim, attacker: Dictionary, target: Dictionary, dealt: float) -> void:
	if not is_active(sim):
		return
	var a_owner := int(attacker.get("owner", 0))
	var utype := str(attacker.get("unit_type", ""))
	if a_owner in [1, 2]:
		# Skitterling Shredding Claws: zeros target armor for 10s!
		if bool(attacker.get("coop_shredding_claws", false)) and not target.is_empty() and not bool(target.get("is_structure", false)):
			target["shredded_armor_until"] = sim.tick + 10 * sim.TICK_RATE
		# Matriarch Vaelis Fury + Mutating Carapace + Chain Reaction
		if utype == "matriarch_vaelis":
			var cur_stacks: int = int(attacker.get("vaelis_fury_stacks", 0)) if int(attacker.get("vaelis_fury_until", 0)) > sim.tick else 0
			attacker["vaelis_fury_stacks"] = mini(5, cur_stacks + 1)
			attacker["vaelis_fury_until"] = sim.tick + 5 * sim.TICK_RATE
			grant_vaelis_carapace_shields(sim, attacker, dealt)
			# Chain Reaction: sequential psionic lightning arcs bounce up to 4 times (10 dmg; 25 dmg on P2 Fury Unbound)
			var balanced := bool(attacker.get("vaelis_carapace", false))
			var chain_researched: bool = sim.players[a_owner].upgrades.get("vaelis_chain_reaction", 0) > 0
			if (not balanced or chain_researched) and not attacker.get("_in_chain_reaction", false):
				attacker["_in_chain_reaction"] = not balanced
				var bounce_dmg := 25.0 if not balanced and seat_prestige(sim, a_owner) == 2 else 10.0
				var visited: Dictionary = {int(target.get("tag", 0)): true}
				var prev_pt: Vector2 = target.get("pos", attacker.get("pos", Vector2.ZERO))
				for _bounce in range(4):
					var best_cand: Dictionary = {}
					var best_dist := INF
					for cand in sim.query_units_in_radius(prev_pt, 7.5):
						var ctag := int(cand.get("tag", 0))
						if visited.has(ctag) or int(cand.get("owner", 0)) != 3 or float(cand.get("hp", 0.0)) <= 0.0:
							continue
						var d := prev_pt.distance_to(cand.pos)
						if d < best_dist:
							best_dist = d
							best_cand = cand
					if best_cand.is_empty():
						break
					visited[int(best_cand.get("tag", 0))] = true
					var next_pt: Vector2 = best_cand.pos
					sim.projectile_fired.emit(prev_pt, next_pt, "Chain Reaction", false, a_owner)
					sim._apply_damage_to_target(attacker, best_cand, bounce_dmg, {}, 1.0, true, {}, not balanced)
					if not balanced:
						grant_vaelis_carapace_shields(sim, attacker, bounce_dmg)
					prev_pt = next_pt
				attacker["_in_chain_reaction"] = false
		# Sunblade / Unbound Fanatic auto-Whirlwind in melee
		elif utype in ["sunblade", "unbound_fanatic"] and has_commander(sim, a_owner, "hierarch_neral"):
			if sim.tick >= int(attacker.get("whirlwind_ready_tick", 0)):
				_start_sunblade_whirlwind(sim, attacker)

static func grant_vaelis_carapace_shields(sim, vaelis: Dictionary, damage_dealt: float) -> void:
	if damage_dealt <= 0.0 or float(vaelis.get("hp", 0.0)) <= 0.0:
		return
	var owner_id := int(vaelis.get("owner", 0))
	var ratio := 0.15 if seat_prestige(sim, owner_id) == 2 else 0.30
	var capacity := 200.0 if vaelis.get("vaelis_carapace", false) else 400.0
	vaelis["max_shields"] = capacity
	vaelis["shields"] = minf(capacity, float(vaelis.get("shields", 0.0)) + damage_dealt * ratio)

static func intercept_lethal_damage(sim, target: Dictionary) -> bool:
	if not is_active(sim) or target.is_empty() or bool(target.get("is_structure", false)) or bool(target.get("hallucinated", false)):
		return false
	var owner_id := int(target.get("owner", 0))
	if owner_id not in [1, 2]:
		return false

	# 1. Carapace Bulwark Chrysalis Rebirth (60s per-unit cooldown)
	if bool(target.get("coop_chrysalis_rebirth", false)) and sim.tick >= int(target.get("chrysalis_ready_tick", 0)):
		target["chrysalis_ready_tick"] = sim.tick + 60 * sim.TICK_RATE
		target["hp"] = float(target.get("max_hp", 500.0))
		target["stasis_until"] = sim.tick + 2 * sim.TICK_RATE
		target["coop_invulnerable_until"] = sim.tick + 3 * sim.TICK_RATE
		sim.ability_triggered.emit(target, "chrysalis_rebirth", target.pos)
		return true

	# 2. Hierarch Neral Allied Global Passive: Aegis Ward (disabled on P3)
	var neral_seat := any_allied_commander(sim, "hierarch_neral")
	if neral_seat > 0 and seat_prestige(sim, neral_seat) != 3:
		var rt: Dictionary = sim.match_state.get("commander_runtime", {})
		var ward_cds: Dictionary = rt.get("aegis_ward_cd", {})
		var tkey := str(target.get("tag", 0))
		if sim.tick >= int(ward_cds.get(tkey, 0)):
			ward_cds[tkey] = sim.tick + 240 * sim.TICK_RATE
			rt["aegis_ward_cd"] = ward_cds
			var heal_pct := 0.15 + 0.005 * float(mastery_points(sim, neral_seat, 0, 1))
			target["hp"] = maxf(15.0, float(target.get("max_hp", 100.0)) * heal_pct)
			if float(target.get("max_shields", 0.0)) > 0.0:
				target["shields"] = maxf(float(target.get("shields", 0.0)), float(target["max_shields"]) * heal_pct)
			target["coop_invulnerable_until"] = sim.tick + 5 * sim.TICK_RATE
			sim.ability_triggered.emit(target, "aegis_ward_save", target.pos)
			return true

	return false

static func on_unit_killed(sim, victim: Dictionary, _killer: Dictionary) -> void:
	if not is_active(sim) or victim.is_empty():
		return
	var v_owner := int(victim.get("owner", 0))
	var v_type := str(victim.get("unit_type", ""))

	# 1. Brood Matriarch Vaelis 60s Free Revival at Brood Nest
	if v_type == "matriarch_vaelis" and v_owner in [1, 2]:
		var sr := seat_runtime(sim, v_owner)
		if not sr.is_empty():
			sr["hero_tag"] = 0
			sr["hero_respawn_tick"] = sim.tick + VAELIS_REVIVE_SECONDS * sim.TICK_RATE
			sim.notice.emit(v_owner, "Brood Matriarch Vaelis fell in battle · Regenerating at Brood Nest (%ds)." % VAELIS_REVIVE_SECONDS, "warn")

	# 2. Vaelis Assimilation Aura Shared Resource Drops
	if v_owner == 3 and not bool(victim.get("is_structure", false)):
		var rt: Dictionary = sim.match_state.get("commander_runtime", {})
		var auras: Array = rt.get("assimilation_auras", [])
		for aura in auras:
			if sim.tick > int(aura.get("ends_tick", 0)):
				continue
			var hero_tag := int(aura.get("hero_tag", 0))
			var center: Vector2 = sim.units[hero_tag].pos if sim.units.has(hero_tag) else (aura.get("pos", Vector2.ZERO) as Vector2)
			if victim.pos.distance_to(center) <= 22.0:
				var aura_owner := int(aura.get("owner", 1))
				var mult := 2 if seat_prestige(sim, aura_owner) == 3 else 1
				var max_hp := float(victim.get("max_hp", 60.0))
				var c_drop := clampi(int(round(8.0 + max_hp * 0.035)), 10, 45) * mult
				var a_drop := clampi(int(round(4.0 + max_hp * 0.020)), 5, 25) * mult
				for ally_pid in [1, 2]:
					if sim.players.has(ally_pid):
						sim.players[ally_pid]["crystal"] += c_drop
						sim.players[ally_pid]["aether"] += a_drop
						sim.players[ally_pid]["crystal_collected"] = int(sim.players[ally_pid].get("crystal_collected", 0)) + c_drop
						sim.players[ally_pid]["aether_collected"] = int(sim.players[ally_pid].get("aether_collected", 0)) + a_drop
				sim.ability_triggered.emit(victim, "vaelis_assimilation_drop", center)
				break

# ---------------------------------------------------------------------------
# Command Execution (Top-Bar Calldowns, Vaelis Hero Abilities & Unit Abilities)
# ---------------------------------------------------------------------------

static func execute_command(sim, caster: Dictionary, cmd: String, target_pos: Vector2, target_tag: int) -> bool:
	if not is_active(sim) or caster.is_empty():
		return false
	var owner_id := int(caster.get("owner", 0))
	if owner_id not in [1, 2]:
		return false

	if cmd in CALLDOWN_COMMANDS:
		return _cast_topbar_calldown(sim, owner_id, caster, cmd, target_pos)
	if cmd in HERO_COMMANDS:
		return _cast_vaelis_ability(sim, owner_id, caster, cmd, target_pos)
	return _cast_unit_extra_ability(sim, owner_id, caster, cmd, target_pos, target_tag)

static func _cast_topbar_calldown(sim, owner_id: int, anchor: Dictionary, cmd: String, target_pos: Vector2) -> bool:
	var reason := calldown_block_reason(sim, owner_id, cmd)
	if not reason.is_empty():
		sim.notice.emit(owner_id, reason, "warn")
		return false
	var sr := seat_runtime(sim, owner_id)
	var spec := calldown_effective_spec(sim, owner_id, cmd)
	var prestige := int(sr.get("prestige", 0))
	var target_mode := str(spec.get("target", "point"))
	if target_mode == "point":
		if not target_pos.is_finite() or not Rect2(0, 0, sim.map_width, sim.map_height).has_point(target_pos):
			return false
		if spec.get("requires_vision", true) and not sim.can_see_position(owner_id, target_pos):
			sim.notice.emit(owner_id, "Requires visible target ground.", "warn")
			return false

	var e_cost := float(spec.get("energy", 0.0))
	var cd_sec := float(spec.get("cooldown", 60.0))

	match cmd:
		"calldown_harrier_strike":
			_launch_harrier_strike(sim, owner_id, anchor, target_pos)
			sim.notice.emit(owner_id, "Dusk Harrier wing inbound!", "info")

		"calldown_flagship_starfall":
			var pt_f := target_pos.clamp(Vector2(8, 8), Vector2(sim.map_width - 8, sim.map_height - 8))
			var flagship: Dictionary = sim.spawn_unit("flagship_starfall", owner_id, pt_f)
			if flagship.is_empty():
				return false
			sim.set_unit_lifetime(flagship, 60 * sim.TICK_RATE)
			sim.notice.emit(owner_id, "The Starfall has entered low orbit!", "info")

		"calldown_power_matrix":
			var prev_tag := int(sr.get("power_matrix_tag", 0))
			var teleported_units: Array[Dictionary] = []
			if prestige == 2 and prev_tag > 0 and sim.units.has(prev_tag):
				var prev_pm: Dictionary = sim.units[prev_tag]
				for friendly in sim.query_units_in_radius(prev_pm.pos, 16.0):
					if int(friendly.get("owner", 0)) == owner_id and not bool(friendly.get("is_structure", false)) and not bool(friendly.get("is_worker", false)) and float(friendly.get("hp", 0.0)) > 0.0:
						teleported_units.append(friendly)
			if prev_tag > 0 and sim.units.has(prev_tag):
				sim.units.erase(prev_tag)
			var pm_pos := target_pos.clamp(Vector2(6, 6), Vector2(sim.map_width - 6, sim.map_height - 6))
			var pm: Dictionary = sim.spawn_unit("projected_power_matrix", owner_id, pm_pos)
			if pm.is_empty():
				return false
			sr["power_matrix_tag"] = int(pm.tag)
			if not teleported_units.is_empty():
				var m2b := float(mastery_points(sim, owner_id, 1, 1))
				var arrivals: Array[Dictionary] = []
				for tu in teleported_units:
					var dest: Vector2 = sim._rally_spawn_position(pm, pm_pos, str(tu.unit_type), arrivals)
					if dest.is_finite():
						var old_pos: Vector2 = tu.pos
						tu["pos"] = dest
						tu["prev_pos"] = dest
						tu["path"].clear()
						arrivals.append(tu)
						if m2b > 0.0:
							tu["coop_haste_bonus"] = 0.02 * m2b
							tu["coop_haste_until"] = sim.tick + 20 * sim.TICK_RATE
						sim.unit_phased.emit(old_pos, dest, int(tu.tag))

		"calldown_orbital_lance":
			var rt_l: Dictionary = sim.match_state["commander_runtime"]
			var lances: Array = rt_l.get("orbital_lances", [])
			lances.append({
				"owner": owner_id,
				"anchor_tag": int(anchor.tag),
				"pos": target_pos,
				"next_shot_tick": sim.tick,
				"shots_left": 5,
				"spawn_fanatics": prestige == 3,
			})
			rt_l["orbital_lances"] = lances

		"calldown_aegis_overcharge":
			var m1a := float(mastery_points(sim, owner_id, 0, 0))
			var scale := 1.0 + 0.03 * m1a
			var shield_amt := 200.0 * scale
			var dur_ticks := int(round(20.0 * scale * float(sim.TICK_RATE)))
			for u in sim.units.values():
				if int(u.get("owner", 0)) not in [1, 2] or bool(u.get("is_structure", false)) or float(u.get("hp", 0.0)) <= 0.0:
					continue
				if prestige == 3 and target_pos.is_finite() and u.pos.distance_to(target_pos) > 18.0:
					continue
				u["aegis_overcharge_hp"] = shield_amt
				u["aegis_overcharge_max"] = shield_amt
				u["aegis_overcharge_until"] = sim.tick + dur_ticks
			sim.notice.emit(owner_id, "Aegis Overcharge barriers active!", "info")

		"calldown_solar_barrage":
			var rt_b: Dictionary = sim.match_state["commander_runtime"]
			var barrages: Array = rt_b.get("solar_barrages", [])
			barrages.append({
				"owner": owner_id,
				"anchor_tag": int(anchor.tag),
				"pos": target_pos,
				"ends_tick": sim.tick + 9 * sim.TICK_RATE,
				"next_shell_tick": sim.tick,
				"shells_left": 200,
			})
			rt_b["solar_barrages"] = barrages
			sim.notice.emit(owner_id, "Arkship Solar Bombardment unleashed!", "info")

	sr["energy"] = maxf(0.0, float(sr.get("energy", 0.0)) - e_cost)
	var cds: Dictionary = sr.get("cooldowns", {})
	cds[cmd] = sim.tick + int(round(cd_sec * float(sim.TICK_RATE)))
	sr["cooldowns"] = cds
	sim.ability_triggered.emit(anchor, cmd, target_pos if target_pos.is_finite() else anchor.pos)
	return true

static func _launch_harrier_strike(sim, owner_id: int, anchor: Dictionary, target_pos: Vector2) -> void:
	var orbital_entry := bool(sim.match_state.get("harrier_orbital_entry", true))
	if not orbital_entry:
		_damage_harrier_impact(sim, anchor, target_pos, HARRIER_STRIKE_DAMAGE)
	var low := Vector2(6, 6)
	var high := Vector2(sim.map_width - 6, sim.map_height - 6)
	var approach := HARRIER_APPROACH
	if target_pos.x < low.x + HARRIER_APPROACH_DISTANCE * approach.x:
		approach.x = -approach.x
	if target_pos.y < low.y + HARRIER_APPROACH_DISTANCE * approach.y:
		approach.y = -approach.y
	var tags: Array[int] = []
	for i in range(4):
		var destination := (target_pos + Vector2.from_angle(float(i) * TAU / 4.0 + 0.35) * 3.8).clamp(low, high)
		var origin := (destination - approach * HARRIER_APPROACH_DISTANCE).clamp(low, high) if orbital_entry else destination
		var harrier: Dictionary = sim.spawn_unit("dusk_harrier", owner_id, origin)
		if harrier.is_empty():
			continue
		sim.set_unit_lifetime(harrier, 60 * sim.TICK_RATE + (HARRIER_DESCENT_TICKS if orbital_entry else 0))
		if orbital_entry:
			harrier["harrier_descent"] = {"from": origin, "to": destination, "cruise_height": harrier.flight_height}
			harrier["flight_height"] = HARRIER_ENTRY_HEIGHT + float(i % 2) * 2.0
			harrier["facing"] = approach.angle()
			harrier["is_immobile"] = true
			harrier["nonblocking"] = true
			tags.append(int(harrier.tag))
	if orbital_entry:
		sim.match_state.commander_runtime.harrier_strikes.append({
			"tags": tags, "target": target_pos, "approach": approach, "start": sim.tick, "next_impact": 0,
		})

static func _step_harrier_strikes(sim, strikes: Array) -> void:
	for index in range(strikes.size() - 1, -1, -1):
		var strike: Dictionary = strikes[index]
		var elapsed: int = sim.tick - strike.start
		var progress := 1.0 - pow(1.0 - clampf(float(elapsed) / HARRIER_DESCENT_TICKS, 0.0, 1.0), 1.45)
		var firing_harrier: Dictionary = {}
		for i in range(strike.tags.size()):
			var harrier: Dictionary = sim.units.get(strike.tags[i], {})
			if harrier.is_empty():
				continue
			var descent: Dictionary = harrier.harrier_descent
			harrier.pos = (descent.from as Vector2).lerp(descent.to, progress)
			harrier.flight_height = lerpf(HARRIER_ENTRY_HEIGHT + float(i % 2) * 2.0, descent.cruise_height, progress)
			if elapsed >= HARRIER_DESCENT_TICKS:
				harrier.erase("harrier_descent")
				harrier.is_immobile = false
				harrier.erase("nonblocking")
				harrier.home_pos = descent.to
			if firing_harrier.is_empty() or i == int(strike.next_impact):
				firing_harrier = harrier
		if firing_harrier.is_empty() or elapsed >= HARRIER_DESCENT_TICKS:
			strikes.remove_at(index)
			continue
		var pulse: int = strike.next_impact
		if pulse < HARRIER_IMPACT_TICKS.size() and elapsed >= HARRIER_IMPACT_TICKS[pulse]:
			var point: Vector2 = strike.target + strike.approach * (float(pulse - 1) * 3.0)
			point = point.clamp(Vector2.ONE, Vector2(sim.map_width - 1.0, sim.map_height - 1.0))
			_damage_harrier_impact(sim, firing_harrier, point, HARRIER_STRIKE_DAMAGE / HARRIER_IMPACT_TICKS.size())
			sim.emit_harrier_impact(firing_harrier, point)
			strike.next_impact += 1

static func _damage_harrier_impact(sim, source: Dictionary, point: Vector2, damage: float) -> void:
	for enemy in sim.query_units_in_radius(point, HARRIER_IMPACT_RADIUS):
		if enemy.owner == 3 and enemy.hp > 0.0 and enemy.flight_height <= 0.0:
			sim._apply_damage_to_target(source, enemy, damage, {}, 1.0)

static func vaelis_ability_cost(sim, hero: Dictionary, cmd: String) -> float:
	if not hero.get("vaelis_carapace", false):
		return 0.0
	var cost := 75.0 if cmd == "vaelis_crushing_grip" else 50.0
	if cmd in ["vaelis_assimilation_aura", "vaelis_immobilization_wave"]:
		return 0.0
	return cost * _vaelis_efficiency(sim, hero.owner)

static func _vaelis_efficiency(sim, owner_id: int) -> float:
	return 0.8 if sim.players[owner_id].upgrades.get("vaelis_ability_efficiency", 0) else 1.0

static func vaelis_ability_ready_tick(hero: Dictionary, cmd: String) -> int:
	var ready := int(hero.get("cd_" + cmd, 0))
	return maxi(ready, int(hero.get("vaelis_wave_ready", 0))) if cmd == "vaelis_immobilization_wave" else ready

static func vaelis_ability_ready(sim, hero: Dictionary, cmd: String) -> bool:
	return sim.tick >= vaelis_ability_ready_tick(hero, cmd) and float(hero.energy) >= vaelis_ability_cost(sim, hero, cmd)

static func _vaelis_spell_damage(sim, hero: Dictionary, target: Dictionary, damage: float, bypass_armor: bool, carapace: bool = true) -> void:
	var before: float = target.hp + target.shields
	sim._apply_damage_to_target(hero, target, damage, {}, 1.0, bypass_armor, {}, false)
	if carapace:
		grant_vaelis_carapace_shields(sim, hero, before - target.hp - target.shields)

static func _cast_vaelis_ability(sim, owner_id: int, hero: Dictionary, cmd: String, target_pos: Vector2) -> bool:
	if str(hero.get("unit_type", "")) != "matriarch_vaelis" or float(hero.get("hp", 0.0)) <= 0.0:
		return false
	var prestige := seat_prestige(sim, owner_id)
	var balanced := bool(hero.get("vaelis_carapace", false))
	var cd_speed := 1.0 + 0.015 * float(mastery_points(sim, owner_id, 0, 0))
	var recovery := _vaelis_efficiency(sim, owner_id) if balanced else 1.0 / cd_speed
	var pwr_mult := 1.0 + 0.01 * float(mastery_points(sim, owner_id, 2, 1))
	var cd_key := "cd_" + cmd
	if not vaelis_ability_ready(sim, hero, cmd):
		if balanced and sim.tick >= vaelis_ability_ready_tick(hero, cmd):
			sim.notice.emit(owner_id, "Not enough energy.", "warn")
		return false
	var cost := vaelis_ability_cost(sim, hero, cmd)

	match cmd:
		"vaelis_leaping_strike":
			if prestige == 3 or not target_pos.is_finite() or not sim.can_see_position(owner_id, target_pos):
				return false
			var hero_pt_l: Vector2 = hero.pos
			var dest: Vector2 = hero_pt_l + (target_pos - hero_pt_l).limit_length(14.0)
			dest = dest.clamp(Vector2(4, 4), Vector2(sim.map_width - 4, sim.map_height - 4))
			var strike_point := dest
			if sim._is_point_blocked_by_static(dest, float(hero.radius)):
				var grid: AStarGrid2D = sim._navigation_grid(float(hero.radius))
				dest = grid.get_point_position(sim._find_nearest_walkable_cell(grid, dest, hero_pt_l, float(hero.radius)))
				if sim._is_point_blocked_by_static(dest, float(hero.radius)):
					return false
			var old_pt: Vector2 = hero_pt_l
			hero["vaelis_leap_from"] = old_pt
			hero["pos"] = dest
			hero["prev_pos"] = dest
			hero["path"].clear()
			var base_dmg := 300.0 * pwr_mult * (0.5 if prestige == 2 else 1.0)
			var primary := _closest_enemy_at(sim, strike_point if balanced else dest, 4.5, false)
			if balanced:
				hero.energy -= cost
				if not primary.is_empty():
					_vaelis_spell_damage(sim, hero, primary, base_dmg, true)
			else:
				if not primary.is_empty():
					sim._apply_damage_to_target(hero, primary, base_dmg, {}, 1.0, false)
					grant_vaelis_carapace_shields(sim, hero, base_dmg)
				for splash_e in sim.query_units_in_radius(dest, 3.6):
					if int(splash_e.get("owner", 0)) == 3 and int(splash_e.get("tag", 0)) != int(primary.get("tag", -1)) and float(splash_e.get("flight_height", 0.0)) <= 0.0:
						sim._apply_damage_to_target(hero, splash_e, 75.0 * pwr_mult, {}, 1.0, false)
				hero[cd_key] = sim.tick + roundi(10.0 * recovery * sim.TICK_RATE)
			_discharge_p2_fury_lightning(sim, owner_id, hero, dest)
			sim.unit_phased.emit(old_pt, dest, int(hero.tag))
			sim.ability_triggered.emit(hero, cmd, dest)
			return true

		"vaelis_psionic_shift":
			if prestige == 3 or not target_pos.is_finite():
				return false
			var start_pt: Vector2 = hero.pos
			var dir: Vector2 = start_pt.direction_to(target_pos)
			if dir.is_zero_approx():
				dir = Vector2.RIGHT
			var end_pt: Vector2 = (start_pt + dir * 14.0).clamp(Vector2(4, 4), Vector2(sim.map_width - 4, sim.map_height - 4))
			if sim._is_point_blocked_by_static(end_pt, float(hero.radius)):
				var grid: AStarGrid2D = sim._navigation_grid(float(hero.radius))
				end_pt = grid.get_point_position(sim._find_nearest_walkable_cell(grid, end_pt, start_pt, float(hero.radius)))
				if sim._is_point_blocked_by_static(end_pt, float(hero.radius)):
					return false
			var shift_dmg := 100.0 * pwr_mult * (0.5 if prestige == 2 else 1.0)
			for e in sim.query_units_in_radius((start_pt + end_pt) * 0.5, 11.0):
				if int(e.get("owner", 0)) != 3 or float(e.get("hp", 0.0)) <= 0.0 or float(e.get("flight_height", 0.0)) > 0.0:
					continue
				var closest := Geometry2D.get_closest_point_to_segment(e.pos, start_pt, end_pt)
				if closest.distance_to(e.pos) <= 3.8 + float(e.get("radius", 1.0)):
					if balanced:
						_vaelis_spell_damage(sim, hero, e, shift_dmg, true)
					else:
						sim._apply_damage_to_target(hero, e, shift_dmg, {}, 1.0, true)
						grant_vaelis_carapace_shields(sim, hero, shift_dmg)
			hero["vaelis_shift_from"] = start_pt
			hero["pos"] = end_pt
			hero["prev_pos"] = end_pt
			hero["path"].clear()
			_discharge_p2_fury_lightning(sim, owner_id, hero, end_pt)
			if balanced:
				hero.energy -= cost
			else:
				hero[cd_key] = sim.tick + roundi(10.0 * recovery * sim.TICK_RATE)
			sim.unit_phased.emit(start_pt, end_pt, int(hero.tag))
			sim.ability_triggered.emit(hero, cmd, end_pt)
			return true

		"vaelis_kinetic_blast":
			if prestige != 3 or not target_pos.is_finite() or hero.pos.distance_to(target_pos) > 18.0 or not sim.can_see_position(owner_id, target_pos):
				return false
			var victim := _closest_enemy_at(sim, target_pos, 5.5, true)
			if victim.is_empty():
				return false
			var kb_dmg := 300.0 * pwr_mult
			if balanced:
				hero.energy -= cost
				_vaelis_spell_damage(sim, hero, victim, kb_dmg, true)
			else:
				sim._apply_damage_to_target(hero, victim, kb_dmg, {}, 1.0, false)
				grant_vaelis_carapace_shields(sim, hero, kb_dmg)
				for near_e in sim.query_units_in_radius(victim.pos, 3.2):
					if int(near_e.get("owner", 0)) == 3 and int(near_e.get("tag", 0)) != int(victim.get("tag", 0)):
						sim._apply_damage_to_target(hero, near_e, 90.0 * pwr_mult, {}, 1.0, false)
				hero[cd_key] = sim.tick + roundi(10.0 * recovery * sim.TICK_RATE)
			sim.projectile_fired.emit(hero.pos, victim.pos, "Kinetic Blast", true, owner_id)
			sim.ability_triggered.emit(hero, cmd, victim.pos)
			return true

		"vaelis_crushing_grip":
			if prestige != 3 or not target_pos.is_finite() or hero.pos.distance_to(target_pos) > 16.0 or not sim.can_see_position(owner_id, target_pos):
				return false
			var cg_dmg := (50.0 if balanced else 120.0) * pwr_mult
			var radius := VAELIS_GRIP_RADIUS if balanced else 5.2
			for e in sim.query_units_in_radius(target_pos, radius):
				if int(e.get("owner", 0)) != 3 or float(e.get("hp", 0.0)) <= 0.0:
					continue
				if balanced and (e.is_structure or target_pos.distance_squared_to(e.pos) > radius * radius):
					continue
				_apply_vaelis_stun(sim, hero, e, cg_dmg, 5 if balanced else 3, "crushing_grip_until")
			if balanced:
				hero.energy -= cost
			else:
				hero[cd_key] = sim.tick + roundi(12.0 * recovery * sim.TICK_RATE)
			sim.ability_triggered.emit(hero, cmd, target_pos)
			return true

		"vaelis_assimilation_aura":
			var rt_a: Dictionary = sim.match_state["commander_runtime"]
			var auras: Array = rt_a.get("assimilation_auras", [])
			auras.append({
				"owner": owner_id,
				"hero_tag": int(hero.tag),
				"pos": hero.pos,
				"ends_tick": sim.tick + 15 * sim.TICK_RATE,
			})
			rt_a["assimilation_auras"] = auras
			hero["vaelis_assimilation_until"] = sim.tick + 15 * sim.TICK_RATE
			hero[cd_key] = sim.tick + roundi(120.0 * recovery * sim.TICK_RATE)
			if balanced:
				seat_runtime(sim, owner_id).cooldowns[cmd] = hero[cd_key]
			sim.ability_triggered.emit(hero, cmd, hero.pos)
			sim.notice.emit(owner_id, "Assimilation Aura active · Enemy kills drop resources for both allies!", "info")
			return true

		"vaelis_immobilization_wave":
			var m2b := float(mastery_points(sim, owner_id, 1, 1))
			var half_damage := prestige == (2 if balanced else 3)
			var mastered_damage := (100.0 + m2b * (100.0 / 30.0)) if balanced else 100.0 * (1.0 + 0.033334 * m2b)
			var wave_dmg := mastered_damage * (0.5 if half_damage else 1.0)
			var stun_seconds := 5 if not balanced and prestige == 3 else 10
			for e in sim.query_units_in_radius(hero.pos, 27.0):
				if int(e.get("owner", 0)) != 3 or float(e.get("hp", 0.0)) <= 0.0 or bool(e.get("is_structure", false)):
					continue
				_apply_vaelis_stun(sim, hero, e, wave_dmg, stun_seconds, "vaelis_immob_until")
				if not balanced and e.unit_type == "vault_borer" and e.hp > 0.0:
					e["slow_timer"] = maxf(float(e.get("slow_timer", 0.0)), float(stun_seconds))
			var next_ready: int = int(sim.tick) + roundi(180.0 * recovery * sim.TICK_RATE)
			hero[cd_key] = next_ready
			hero["vaelis_wave_ready"] = next_ready
			if balanced:
				seat_runtime(sim, owner_id).cooldowns[cmd] = next_ready
			sim.ability_triggered.emit(hero, cmd, hero.pos)
			sim.notice.emit(owner_id, "Immobilization Wave unleashed!", "info")
			return true

	return false

static func _discharge_p2_fury_lightning(sim, owner_id: int, hero: Dictionary, center: Vector2) -> void:
	var stacks: int = int(hero.get("vaelis_fury_stacks", 0)) if int(hero.get("vaelis_fury_until", 0)) > sim.tick else 0
	var balanced := bool(hero.get("vaelis_carapace", false))
	var has_fury_discharge := seat_prestige(sim, owner_id) == 2
	if not balanced or has_fury_discharge:
		hero["vaelis_fury_stacks"] = 0
	if not has_fury_discharge or stacks <= 0:
		return
	var targets: Array[Dictionary] = []
	var radius := 25.0 if balanced else 11.0
	for e in sim.query_units_in_radius(center, radius):
		if int(e.get("owner", 0)) == 3 and float(e.get("hp", 0.0)) > 0.0 and not bool(e.get("is_structure", false)):
			if not balanced or center.distance_squared_to(e.pos) <= radius * radius:
				targets.append(e)
	if targets.is_empty():
		return
	if balanced:
		targets.sort_custom(func(a, b):
			var a_dist := center.distance_squared_to(a.pos)
			var b_dist := center.distance_squared_to(b.pos)
			return a.tag < b.tag if a_dist == b_dist else a_dist < b_dist)
		for i in range(stacks):
			var hits: int = 0
			for victim in targets:
				if victim.hp <= 0.0:
					continue
				_vaelis_spell_damage(sim, hero, victim, 50.0, true, false)
				if victim.hp > 0.0 and not victim.attributes.has("Heroic") and victim.unit_type != "vault_borer":
					_set_vaelis_stun(victim, sim.tick + 3 * sim.TICK_RATE, "")
				sim.projectile_fired.emit(center, victim.pos, "Fury Lightning", false, owner_id)
				hits += 1
				if hits >= VAELIS_FURY_TARGETS[i]:
					break
		return
	for i in range(stacks):
		var victim: Dictionary = targets[i % targets.size()]
		if float(victim.get("hp", 0.0)) <= 0.0:
			continue
		_apply_vaelis_stun(sim, hero, victim, 50.0, 2, "", false)
		sim.projectile_fired.emit(center, victim.pos, "Fury Lightning", false, owner_id)

static func _apply_vaelis_stun(sim, hero: Dictionary, target: Dictionary, damage: float, seconds: int,
		effect_key: String, bonus_carapace := true) -> void:
	var balanced := bool(hero.get("vaelis_carapace", false))
	var heroic: bool = target.unit_type == "vault_borer" or (balanced and target.attributes.has("Heroic"))
	var can_stun: bool = not target.is_structure and not heroic
	var damage_over_time: bool = not target.is_structure and (can_stun or balanced) and sim.match_state.get("vaelis_damaging_stuns", false)
	var pulse_damage := damage / seconds if damage_over_time else damage
	if balanced:
		_vaelis_spell_damage(sim, hero, target, pulse_damage, true, bonus_carapace)
	else:
		sim._apply_damage_to_target(hero, target, pulse_damage, {}, 1.0, true)
		if bonus_carapace:
			grant_vaelis_carapace_shields(sim, hero, pulse_damage)
	if target.hp <= 0.0:
		return

	var until: int = sim.tick + seconds * sim.TICK_RATE
	if can_stun:
		if damage_over_time:
			_set_vaelis_stun(target, until, effect_key)
		else:
			target["stasis_until"] = maxi(int(target.get("stasis_until", 0)), until)
			if not effect_key.is_empty():
				target[effect_key] = maxi(int(target.get(effect_key, 0)), until)
	elif balanced and heroic:
		target.slow_timer = maxf(float(target.slow_timer), float(seconds))
	if damage_over_time:
		var source := {"tag": hero.tag, "owner": hero.owner, "pos": hero.pos, "hp": 0.0,
			"unit_type": hero.unit_type, "damage_dealt": 0.0, "kills": 0}
		sim.match_state.commander_runtime.vaelis_damage_pulses.append({
			"target": target.tag, "source": source, "damage": pulse_damage, "bonus_carapace": bonus_carapace,
			"next": sim.tick + sim.TICK_RATE, "until": until,
		})

static func _set_vaelis_stun(target: Dictionary, until: int, effect_key: String) -> void:
	target["vaelis_stun_until"] = maxi(int(target.get("vaelis_stun_until", 0)), until)
	if not effect_key.is_empty():
		target[effect_key] = maxi(int(target.get(effect_key, 0)), until)
	target.vel = Vector2.ZERO
	target.attack_state = "idle"
	target.attack_state_timer = 0.0

static func _step_vaelis_damage(sim, pulses: Array) -> void:
	for index in range(pulses.size() - 1, -1, -1):
		var pulse: Dictionary = pulses[index]
		var target: Dictionary = sim.units.get(pulse.target, {})
		if target.is_empty() or target.hp <= 0.0 or sim.tick >= pulse.until:
			pulses.remove_at(index)
			continue
		if sim.tick < pulse.next:
			continue
		var source: Dictionary = sim.units.get(pulse.source.tag, pulse.source)
		if sim.match_state.get("vaelis_combat_balance", false):
			_vaelis_spell_damage(sim, source, target, pulse.damage, true, pulse.bonus_carapace)
		else:
			var before: float = target.hp + target.shields
			sim._apply_damage_to_target(source, target, pulse.damage, {}, 1.0, true, {}, false)
			var damage_dealt: float = before - target.hp - target.shields
			grant_vaelis_carapace_shields(sim, source, damage_dealt + (float(pulse.damage) if pulse.bonus_carapace else 0.0))
		pulse.next += sim.TICK_RATE

static func _cast_unit_extra_ability(sim, owner_id: int, u: Dictionary, cmd: String, target_pos: Vector2, target_tag: int) -> bool:
	var utype := str(u.get("unit_type", ""))
	var prestige := seat_prestige(sim, owner_id)
	match cmd:
		"deploy_point_defense_drone":
			if utype != "flagship_starfall" or sim.tick < int(u.get("pdd_ready_tick", 0)):
				return false
			var u_pt_d: Vector2 = u.pos
			var pt: Vector2 = target_pos if target_pos.is_finite() and u_pt_d.distance_to(target_pos) <= 14.0 else u_pt_d + Vector2(2.5, 0.0)
			var pdd: Dictionary = sim.spawn_unit("point_defense_drone", owner_id, pt)
			if pdd.is_empty():
				return false
			sim.set_unit_lifetime(pdd, 35 * sim.TICK_RATE)
			u["pdd_ready_tick"] = sim.tick + 20 * sim.TICK_RATE
			sim.ability_triggered.emit(u, cmd, pt)
			return true

		"vale_afterburners":
			if not has_commander(sim, owner_id, "marshal_vale") or sim.tick < int(u.get("afterburners_ready_tick", 0)):
				return false
			if _uses_vale_armory_upgrades(sim) and (not _is_vale_armory_unit(utype) or not vale_afterburners_researched(sim, owner_id)):
				return false
			if prestige == 2:
				u["hp"] = maxf(1.0, float(u.get("hp", 100.0)) - 10.0)
			u["afterburners_until"] = sim.tick + 8 * sim.TICK_RATE
			u["afterburners_ready_tick"] = sim.tick + (8 if prestige == 2 else 16) * sim.TICK_RATE
			sim.ability_triggered.emit(u, cmd, u.pos)
			return true

		"plant_sentinel_mine":
			if utype != "rail_skimmer" or sim.tick < int(u.get("mine_plant_ready_tick", 0)):
				return false
			var u_pt_m: Vector2 = u.pos
			var mpt: Vector2 = u_pt_m + (target_pos - u_pt_m).limit_length(4.5) if target_pos.is_finite() else u_pt_m
			var mine: Dictionary = sim.spawn_unit("sentinel_mine_armed", owner_id, mpt)
			if mine.is_empty():
				return false
			mine["coop_expanded_mine"] = true
			u["mine_plant_ready_tick"] = sim.tick + 12 * sim.TICK_RATE
			sim.ability_triggered.emit(u, cmd, mpt)
			return true

		"research_vale_optics", "research_vale_afterburners":
			if utype != "vehicle_armory" or (_uses_vale_armory_upgrades(sim) and not has_commander(sim, owner_id, "marshal_vale")):
				return false
			var up_key := cmd.trim_prefix("research_")
			if sim.uses_reference_vehicle_armory_times():
				return sim._enqueue_research(u, up_key)
			var p: Dictionary = sim.players.get(owner_id, {})
			if int(p.get("upgrades", {}).get(up_key, 0)) > 0:
				return false
			var cost := adjust_research_cost_and_time(sim, owner_id, 100, 100, 30.0)
			if int(p.get("crystal", 0)) < int(cost["crystal"]) or int(p.get("aether", 0)) < int(cost["aether"]):
				return false
			p["crystal"] -= int(cost["crystal"])
			p["aether"] -= int(cost["aether"])
			p["upgrades"][up_key] = 1
			sim.notice.emit(owner_id, "%s research complete." % ("Advanced Optics" if up_key == "vale_optics" else "Afterburners"), "info")
			return true

		"crawler_frenzy":
			if utype != "bile_crawler" or sim.tick < int(u.get("frenzy_ready_tick", 0)):
				return false
			u["frenzy_until"] = sim.tick + 8 * sim.TICK_RATE
			u["frenzy_ready_tick"] = sim.tick + 18 * sim.TICK_RATE
			sim.ability_triggered.emit(u, cmd, u.pos)
			return true

		"bulwark_burrow_charge":
			if utype != "carapace_bulwark" or sim.tick < int(u.get("burrow_charge_ready_tick", 0)) or not target_pos.is_finite():
				return false
			var u_pt_c: Vector2 = u.pos
			var c_dest: Vector2 = (u_pt_c + (target_pos - u_pt_c).limit_length(13.0)).clamp(Vector2(4, 4), Vector2(sim.map_width - 4, sim.map_height - 4))
			if sim._is_point_blocked_by_static(c_dest, float(u.radius)):
				c_dest = sim._find_nearest_walkable_cell(c_dest, float(u.radius))
			var old_b: Vector2 = u.pos
			u["pos"] = c_dest
			u["prev_pos"] = c_dest
			u["path"].clear()
			for e in sim.query_units_in_radius(c_dest, 4.2):
				if int(e.get("owner", 0)) == 3 and float(e.get("hp", 0.0)) > 0.0 and float(e.get("flight_height", 0.0)) <= 0.0:
					sim._apply_damage_to_target(u, e, 50.0, {}, 1.0, false)
					if float(e.get("hp", 0.0)) > 0.0 and not bool(e.get("is_structure", false)) and str(e.get("unit_type", "")) != "vault_borer":
						e["stasis_until"] = maxi(int(e.get("stasis_until", 0)), sim.tick + 2 * sim.TICK_RATE)
			u["burrow_charge_ready_tick"] = sim.tick + 12 * sim.TICK_RATE
			sim.unit_phased.emit(old_b, c_dest, int(u.tag))
			sim.ability_triggered.emit(u, cmd, c_dest)
			return true

		"sunblade_whirlwind":
			if utype not in ["sunblade", "unbound_fanatic"] or sim.tick < int(u.get("whirlwind_ready_tick", 0)):
				return false
			_start_sunblade_whirlwind(sim, u)
			return true

		"crownspire_disintegration":
			if utype != "crownspire" or sim.tick < int(u.get("disintegration_ready_tick", 0)):
				return false
			var tgt: Dictionary = sim.units.get(target_tag, {})
			if tgt.is_empty() or int(tgt.get("owner", 0)) != 3 or float(tgt.get("hp", 0.0)) <= 0.0 or u.pos.distance_to(tgt.pos) > 24.0 or not sim.can_see_unit(owner_id, tgt):
				return false
			var total_dmg := 1000.0 if (has_commander(sim, owner_id, "hierarch_neral") and prestige == 1) else 500.0
			var rt_d: Dictionary = sim.match_state["commander_runtime"]
			var dis_map: Dictionary = rt_d.get("disintegrations", {})
			dis_map[str(tgt.tag)] = {
				"owner": owner_id,
				"source_tag": int(u.tag),
				"ends_tick": sim.tick + 20 * sim.TICK_RATE,
				"dmg_per_pulse": total_dmg / 80.0, # 4 pulses/sec * 20s = 80 pulses
			}
			rt_d["disintegrations"] = dis_map
			u["disintegration_ready_tick"] = sim.tick + 25 * sim.TICK_RATE
			sim.projectile_fired.emit(u.pos, tgt.pos, "Disintegration", false, owner_id)
			sim.ability_triggered.emit(u, cmd, tgt.pos)
			return true

	return false

static func _start_sunblade_whirlwind(sim, u: Dictionary) -> void:
	var owner_id := int(u.get("owner", 0))
	var mult := 2.0 if (has_commander(sim, owner_id, "hierarch_neral") and seat_prestige(sim, owner_id) == 1) else 1.0
	u["whirlwind_ready_tick"] = sim.tick + 10 * sim.TICK_RATE
	var rt_w: Dictionary = sim.match_state["commander_runtime"]
	var ww: Dictionary = rt_w.get("whirlwinds", {})
	ww[str(u.tag)] = {
		"ends_tick": sim.tick + int(round(2.5 * float(sim.TICK_RATE))),
		"dmg_per_pulse": (45.0 * mult) / 10.0,
	}
	rt_w["whirlwinds"] = ww
	sim.ability_triggered.emit(u, "sunblade_whirlwind", u.pos)

static func _closest_enemy_at(sim, pt: Vector2, radius: float, allow_air: bool) -> Dictionary:
	var best: Dictionary = {}
	var best_d := radius * radius
	for e in sim.query_units_in_radius(pt, radius):
		if int(e.get("owner", 0)) != 3 or float(e.get("hp", 0.0)) <= 0.0:
			continue
		if not allow_air and float(e.get("flight_height", 0.0)) > 0.0:
			continue
		var d := pt.distance_squared_to(e.pos)
		if d <= best_d:
			best_d = d
			best = e
	return best

# ---------------------------------------------------------------------------
# Per-Tick Simulation Update
# ---------------------------------------------------------------------------

static func step_tick(sim) -> void:
	if not is_active(sim):
		return
	var rt: Dictionary = sim.match_state["commander_runtime"]
	var seats: Dictionary = rt["seats"]
	_step_harrier_strikes(sim, rt.get("harrier_strikes", []))
	_step_vaelis_damage(sim, rt.get("vaelis_damage_pulses", []))

	# 1. Per-seat energy regeneration, P3 Vale air cooldown acceleration, & Vaelis Hero spawn/revival
	for seat in [1, 2]:
		var sr: Dictionary = seats.get(str(seat), {})
		if sr.is_empty():
			continue
		var cid := str(sr["commander_id"])
		var prestige := int(sr["prestige"])
		var max_e := float(sr.get("max_energy", 0.0))
		if max_e > 0.0:
			sr["energy"] = minf(max_e, float(sr.get("energy", 0.0)) + float(sr.get("energy_regen_per_sec", 0.0)) * sim.TICK_DT)

		# Marshal Vale P3 (Rebel Raider): +1% Top-Bar cooldown recovery per active starship supply
		if cid == "marshal_vale" and prestige == 3 and sim.tick % 16 == 0:
			var air_supply := 0.0
			for u in sim.units.values():
				if int(u.get("owner", 0)) == seat and str(u.get("unit_type", "")) in VALE_STARSHIPS and float(u.get("hp", 0.0)) > 0.0:
					air_supply += float(sim.get_node("/root/RTSData").get_unit_def(str(u.unit_type)).get("supply_cost", 2))
			if air_supply > 0.0:
				var bonus_ticks := float(16) * (0.01 * air_supply) + float(sr.get("cd_frac_accum", 0.0))
				var whole := int(floor(bonus_ticks))
				sr["cd_frac_accum"] = bonus_ticks - float(whole)
				if whole > 0:
					var cds: Dictionary = sr.get("cooldowns", {})
					for k in cds.keys():
						if int(cds[k]) > sim.tick:
							cds[k] = maxi(sim.tick, int(cds[k]) - whole)

		# Matriarch Vaelis Hero gestation & revival
		if cid == "matriarch_vaelis":
			var htag := int(sr.get("hero_tag", 0))
			if htag > 0 and not sim.units.has(htag):
				sr["hero_tag"] = 0
				sr["hero_respawn_tick"] = sim.tick + VAELIS_REVIVE_SECONDS * sim.TICK_RATE
			elif int(sr.get("hero_tag", 0)) == 0 and int(sr.get("hero_respawn_tick", -1)) >= 0 and sim.tick >= int(sr.get("hero_respawn_tick", 0)):
				var nest := _find_primary_brood_nest(sim, seat)
				if not nest.is_empty():
					var empty_arr: Array[Dictionary] = []
					var spawn_pt: Vector2 = sim._rally_spawn_position(nest, nest.pos + Vector2(5.0, 5.0), "matriarch_vaelis", empty_arr)
					if not spawn_pt.is_finite():
						spawn_pt = nest.pos + Vector2(4.5, 4.5)
					var hero: Dictionary = sim.spawn_unit("matriarch_vaelis", seat, spawn_pt)
					if not hero.is_empty():
						sr["hero_tag"] = int(hero.tag)
						var first_time := not bool(sr.get("hero_initial_spawned", false))
						sr["hero_initial_spawned"] = true
						sr["hero_respawn_tick"] = -1
						sim.ability_triggered.emit(hero, "vaelis_spawn", spawn_pt)
						var vaelis_notice: String = "Brood Matriarch Vaelis has emerged from the Brood Nest!" if first_time else "Brood Matriarch Vaelis has revived!"
						for notify_seat in [1, 2]:
							sim.notice.emit(notify_seat, vaelis_notice, "info")

	# 2. Virulent Living Ground Healing Pulse + Skirmisher In-Combat Shield Regen (every 16 ticks = 0.25s)
	if sim.tick % 16 == 0:
		var vaelis_seat := any_allied_commander(sim, "matriarch_vaelis")
		var creep_heal := (7.0 if seat_prestige(sim, vaelis_seat) == 1 else 3.5) * 0.25 if vaelis_seat > 0 else 0.0
		for u in sim.units.values():
			var u_owner := int(u.get("owner", 0))
			if u_owner not in [1, 2] or bool(u.get("is_structure", false)) or float(u.get("hp", 0.0)) <= 0.0:
				continue
			if creep_heal > 0.0 and float(u.get("flight_height", 0.0)) <= 0.0 and float(u["hp"]) < float(u["max_hp"]) and sim.has_living_ground(u.pos):
				u["hp"] = minf(float(u["max_hp"]), float(u["hp"]) + creep_heal)
			if bool(u.get("coop_combat_shield_regen", false)) and float(u.get("shields", 0.0)) < float(u.get("max_shields", 0.0)):
				u["shields"] = minf(float(u["max_shields"]), float(u["shields"]) + 3.0) # 12 shields/sec even in combat!

		# Sunblade / Fanatic Whirlwind pulses
		var ww: Dictionary = rt.get("whirlwinds", {})
		for raw_utag in ww.keys():
			var winfo: Dictionary = ww[raw_utag]
			var utag_i := int(raw_utag)
			if sim.tick > int(winfo.get("ends_tick", 0)) or not sim.units.has(utag_i):
				ww.erase(raw_utag)
				continue
			var spinner: Dictionary = sim.units[utag_i]
			var wdmg := float(winfo.get("dmg_per_pulse", 4.5))
			for enemy in sim.query_units_in_radius(spinner.pos, 3.8):
				if int(enemy.get("owner", 0)) == 3 and float(enemy.get("hp", 0.0)) > 0.0 and float(enemy.get("flight_height", 0.0)) <= 0.0:
					sim._apply_damage_to_target(spinner, enemy, wdmg, {}, 1.0, false)

		# Crownspire Disintegration DoT pulses
		var dis_map: Dictionary = rt.get("disintegrations", {})
		for raw_ttag in dis_map.keys():
			var dinfo: Dictionary = dis_map[raw_ttag]
			var ttag_i := int(raw_ttag)
			if sim.tick > int(dinfo.get("ends_tick", 0)) or not sim.units.has(ttag_i) or float(sim.units[ttag_i].get("hp", 0.0)) <= 0.0:
				dis_map.erase(raw_ttag)
				continue
			var victim_u: Dictionary = sim.units[ttag_i]
			var src_u: Dictionary = sim.units.get(int(dinfo.get("source_tag", 0)), {"owner": int(dinfo.get("owner", 1)), "damage_dealt": 0.0, "kills": 0})
			sim._apply_damage_to_target(src_u, victim_u, float(dinfo.get("dmg_per_pulse", 6.25)), {}, 1.0, true)

		# Expire finished Assimilation Auras
		var auras: Array = rt.get("assimilation_auras", [])
		for idx in range(auras.size() - 1, -1, -1):
			if sim.tick > int(auras[idx].get("ends_tick", 0)):
				auras.remove_at(idx)

	# 3. Step Arkship Orbital Lances (5 aimed plasma shots)
	var lances: Array = rt.get("orbital_lances", [])
	for idx in range(lances.size() - 1, -1, -1):
		var lance: Dictionary = lances[idx]
		if sim.tick < int(lance.get("next_shot_tick", 0)):
			continue
		var l_owner := int(lance.get("owner", 1))
		var center_l: Vector2 = lance.get("pos", Vector2.ZERO)
		var shot_idx: int = 5 - int(lance.get("shots_left", 1))
		var offset := Vector2.from_angle(float(shot_idx) * 1.2566) * (0.0 if shot_idx == 0 else 2.6)
		var impact := (center_l + offset).clamp(Vector2(4, 4), Vector2(sim.map_width - 4, sim.map_height - 4))
		var anchor_u: Dictionary = sim.units.get(int(lance.get("anchor_tag", 0)), {"owner": l_owner, "damage_dealt": 0.0, "kills": 0})
		for e in sim.query_units_in_radius(impact, 3.6):
			if int(e.get("owner", 0)) == 3 and float(e.get("hp", 0.0)) > 0.0:
				sim._apply_damage_to_target(anchor_u, e, 50.0, {"Armored": 50.0}, 1.0, false)
		if bool(lance.get("spawn_fanatics", false)):
			var fanatic: Dictionary = sim.spawn_unit("unbound_fanatic", l_owner, impact)
			if not fanatic.is_empty():
				sim.set_unit_lifetime(fanatic, 15 * sim.TICK_RATE)
				_start_sunblade_whirlwind(sim, fanatic)
		sim.projectile_fired.emit(impact + Vector2(-2.0, -14.0), impact, "Orbital Lance", true, l_owner)
		lance["shots_left"] = int(lance.get("shots_left", 1)) - 1
		lance["next_shot_tick"] = sim.tick + 16
		if int(lance["shots_left"]) <= 0:
			lances.remove_at(idx)

	# 4. Step Arkship Solar Bombardments (200 shells over 9s across 16-radius)
	var barrages: Array = rt.get("solar_barrages", [])
	for idx in range(barrages.size() - 1, -1, -1):
		var bar: Dictionary = barrages[idx]
		if int(bar.get("shells_left", 0)) <= 0 or sim.tick > int(bar.get("ends_tick", 0)) + 16:
			barrages.remove_at(idx)
			continue
		if sim.tick < int(bar.get("next_shell_tick", 0)):
			continue
		var b_owner := int(bar.get("owner", 1))
		var center_b: Vector2 = bar.get("pos", Vector2.ZERO)
		var anchor_b: Dictionary = sim.units.get(int(bar.get("anchor_tag", 0)), {"owner": b_owner, "damage_dealt": 0.0, "kills": 0})
		# Fire 3 shells every ~8 ticks (~24 shells/sec * 9s ≈ 200 shells)
		var batch := mini(3, int(bar.get("shells_left", 0)))
		for s_i in range(batch):
			var idx_seed := 200 - int(bar["shells_left"]) + s_i
			var golden_angle := float(idx_seed) * 2.3999632
			var rad := 15.0 * sqrt(float((idx_seed * 37) % 100) / 100.0)
			var pt_s := (center_b + Vector2.from_angle(golden_angle) * rad).clamp(Vector2(4, 4), Vector2(sim.map_width - 4, sim.map_height - 4))
			for e in sim.query_units_in_radius(pt_s, 3.4):
				if int(e.get("owner", 0)) == 3 and float(e.get("hp", 0.0)) > 0.0:
					sim._apply_damage_to_target(anchor_b, e, 30.0, {"Structure": 15.0}, 1.0, false)
			if s_i == 0:
				sim.projectile_fired.emit(pt_s + Vector2(-1.5, -12.0), pt_s, "Solar Bombardment", true, b_owner)
		bar["shells_left"] = int(bar["shells_left"]) - batch
		bar["next_shell_tick"] = sim.tick + 8

static func _find_primary_brood_nest(sim, owner_id: int) -> Dictionary:
	for u in sim.units.values():
		if int(u.get("owner", 0)) == owner_id and float(u.get("hp", 0.0)) > 0.0 and float(u.get("build_progress", 0.0)) >= 1.0:
			if str(u.get("unit_type", "")) in ["brood_nest", "brood_lair", "brood_hive"]:
				return u
	return {}

static func _seed_living_ground_rings(sim, rings: int) -> void:
	if sim.living_ground == null:
		return
	for r_i in range(rings):
		sim.living_ground.update(sim.units, sim.tick + r_i * 128, sim._can_spread_living_ground, 64)
	for src in sim.living_ground._sources.values():
		if src is Dictionary:
			src["next_tick"] = sim.tick + 64
