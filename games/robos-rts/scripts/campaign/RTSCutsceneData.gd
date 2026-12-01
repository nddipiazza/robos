extends RefCounted

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const HubData = preload("res://scripts/engine/RTSCampaignHubData.gd")
const HubState = preload("res://scripts/campaign/RTSHubState.gd")

const MISSION_LANDING_POINTS := [
	Vector2(121, 119),   # 01 Cut the Signal
	Vector2(100, 124),   # 02 The White Ridge Job
	Vector2(120, 120),   # 03 Hold for Dawn
	Vector2(169.95, 225),# 04 The Last Road
	Vector2(108, 144.5), # 05 Ashfall Quarantine
	Vector2(70, 122),    # 06 Redstone Claim
	Vector2(104, 147),   # 07 The Shattered Shrine
	Vector2(92, 74),     # 08 Sanctuary Skies
	Vector2(108, 111),   # 09 Iron Intercept
	Vector2(183, 179),   # 10 Verdant Pressure
	Vector2(58, 169),    # 11 Vaultbreaker
]

const OPENING_CUES := [
	"arrival", "dig_brief", "siege", "evac_arrival", "quarantine_start",
	"redstone_start", "shrine_start", "sanctuary_start",
	"iron_intercept_start", "verdant_pressure_start", "vaultbreaker_start",
]

const DIORAMA_SPECS := {
	"m0_vesper": {
		"ground": Color("#2a323a"), "sky": Color("#0b1522"), "fog": Color("#152436"),
		"actors": [
			{"unit": "rampart_transport", "owner": 1, "pos": Vector3(-5.5, 4.2, -3.5), "vel": Vector3(1.1, -0.45, 0.6), "yaw": 0.45},
			{"unit": "rifleman", "owner": 1, "pos": Vector3(-2.4, 0.0, 2.6), "vel": Vector3(1.15, 0.0, -0.75), "yaw": -0.6, "fire_at": Vector3(4.5, 0.8, -2.2)},
			{"unit": "rifleman", "owner": 1, "pos": Vector3(-3.8, 0.0, 3.4), "vel": Vector3(1.15, 0.0, -0.75), "yaw": -0.6, "fire_at": Vector3(5.2, 0.8, -1.5)},
			{"unit": "rifleman", "owner": 1, "pos": Vector3(-1.2, 0.0, 3.6), "vel": Vector3(1.15, 0.0, -0.75), "yaw": -0.6, "fire_at": Vector3(4.0, 0.8, -2.8)},
			{"unit": "propaganda_statue", "owner": 2, "pos": Vector3(5.2, 0.0, -2.8), "vel": Vector3.ZERO, "yaw": 2.4},
			{"unit": "rifleman", "owner": 2, "pos": Vector3(4.2, 0.0, -1.6), "vel": Vector3.ZERO, "yaw": 2.5, "fire_at": Vector3(-2.0, 0.8, 2.4)},
			{"unit": "rifleman", "owner": 2, "pos": Vector3(5.6, 0.0, -1.0), "vel": Vector3.ZERO, "yaw": 2.5, "fire_at": Vector3(-3.0, 0.8, 3.0)},
		],
		"cam_from": Vector3(-8.5, 4.6, 9.2), "cam_to": Vector3(-4.2, 3.4, 6.4), "look": Vector3(1.2, 1.0, -0.4),
	},
	"m1_ridge": {
		"ground": Color("#6d7b88"), "sky": Color("#0f1c29"), "fog": Color("#1e3142"),
		"actors": [
			{"unit": "colony_hub", "owner": 1, "pos": Vector3(-4.6, 0.0, 1.8), "vel": Vector3.ZERO, "yaw": 0.2},
			{"unit": "pioneer", "owner": 1, "pos": Vector3(-1.6, 0.0, 2.8), "vel": Vector3(0.5, 0.0, -0.3), "yaw": -0.4},
			{"unit": "rifleman", "owner": 1, "pos": Vector3(-0.4, 0.0, 1.2), "vel": Vector3(0.95, 0.0, -0.45), "yaw": -0.5, "fire_at": Vector3(5.0, 0.8, -2.0)},
			{"unit": "triage_specialist", "owner": 1, "pos": Vector3(-1.8, 0.0, 1.6), "vel": Vector3(0.85, 0.0, -0.4), "yaw": -0.5},
			{"unit": "breacher", "owner": 2, "pos": Vector3(4.8, 0.0, -2.0), "vel": Vector3.ZERO, "yaw": 2.6, "fire_at": Vector3(-0.4, 0.8, 1.2)},
			{"unit": "aether_prism", "owner": 3, "pos": Vector3(6.4, 0.3, -3.2), "vel": Vector3.ZERO, "yaw": 0.8},
		],
		"cam_from": Vector3(-8.8, 5.2, 8.8), "cam_to": Vector3(-3.6, 3.8, 6.2), "look": Vector3(1.0, 1.1, -0.6),
	},
	"m2_bridges": {
		"ground": Color("#543828"), "sky": Color("#1a0f12"), "fog": Color("#2e1916"),
		"actors": [
			{"unit": "field_bunker", "owner": 1, "pos": Vector3(-3.4, 0.0, 1.4), "vel": Vector3.ZERO, "yaw": -0.5, "fire_at": Vector3(3.8, 0.5, -1.6)},
			{"unit": "sentry_turret", "owner": 1, "pos": Vector3(-5.2, 0.0, -0.8), "vel": Vector3.ZERO, "yaw": -0.4, "fire_at": Vector3(4.2, 2.8, -2.5)},
			{"unit": "rampart_transport", "owner": 1, "pos": Vector3(-6.5, 4.8, 3.0), "vel": Vector3(0.9, -0.35, -0.4), "yaw": -0.4},
			{"unit": "skitterling", "owner": 2, "pos": Vector3(3.4, 0.0, -1.2), "vel": Vector3(-1.5, 0.0, 0.65), "yaw": 2.7},
			{"unit": "skitterling", "owner": 2, "pos": Vector3(4.6, 0.0, -2.2), "vel": Vector3(-1.5, 0.0, 0.65), "yaw": 2.7},
			{"unit": "bile_crawler", "owner": 2, "pos": Vector3(5.5, 0.0, -0.6), "vel": Vector3(-1.0, 0.0, 0.45), "yaw": 2.7, "fire_at": Vector3(-3.4, 0.8, 1.4)},
			{"unit": "needlewing", "owner": 2, "pos": Vector3(4.4, 3.2, -2.6), "vel": Vector3(-1.1, -0.1, 0.5), "yaw": 2.6},
		],
		"cam_from": Vector3(-8.4, 4.8, 8.6), "cam_to": Vector3(-4.8, 3.6, 5.8), "look": Vector3(0.8, 1.0, -0.5),
	},
	"m3_convoy": {
		"ground": Color("#4b5836"), "sky": Color("#0e1a14"), "fog": Color("#1b2e22"),
		"actors": [
			{"unit": "settlement_truck", "owner": 1, "pos": Vector3(-4.5, 0.0, 2.2), "vel": Vector3(1.35, 0.0, -0.65), "yaw": -0.45},
			{"unit": "settlement_truck", "owner": 1, "pos": Vector3(-7.4, 0.0, 3.6), "vel": Vector3(1.35, 0.0, -0.65), "yaw": -0.45},
			{"unit": "torchguard", "owner": 1, "pos": Vector3(-1.8, 0.0, 0.6), "vel": Vector3(1.1, 0.0, -0.5), "yaw": -0.35, "flame": true},
			{"unit": "torchguard", "owner": 1, "pos": Vector3(-2.6, 0.0, 2.8), "vel": Vector3(1.1, 0.0, -0.5), "yaw": -0.55, "flame": true},
			{"unit": "skitterling", "owner": 2, "pos": Vector3(3.2, 0.0, -1.4), "vel": Vector3(-1.4, 0.0, 0.6), "yaw": 2.6},
			{"unit": "skitterling", "owner": 2, "pos": Vector3(4.2, 0.0, -0.2), "vel": Vector3(-1.4, 0.0, 0.6), "yaw": 2.6},
		],
		"cam_from": Vector3(-7.6, 4.4, 8.8), "cam_to": Vector3(-2.4, 3.3, 6.0), "look": Vector3(-0.2, 0.9, 0.4),
	},
	"m4_ashfall": {
		"ground": Color("#2d2628"), "sky": Color("#12090d"), "fog": Color("#291418"),
		"actors": [
			{"unit": "cinder_runner", "owner": 1, "pos": Vector3(-4.2, 0.0, 2.0), "vel": Vector3(1.8, 0.0, -0.8), "yaw": -0.42, "flame": true},
			{"unit": "cinder_runner", "owner": 1, "pos": Vector3(-5.8, 0.0, 0.4), "vel": Vector3(1.8, 0.0, -0.8), "yaw": -0.42, "flame": true},
			{"unit": "blighted_home", "owner": 2, "pos": Vector3(3.6, 0.0, -2.2), "vel": Vector3.ZERO, "yaw": 0.3},
			{"unit": "blighted_colonist", "owner": 2, "pos": Vector3(1.8, 0.0, -0.6), "vel": Vector3(-1.1, 0.0, 0.5), "yaw": 2.6},
			{"unit": "blighted_rifleman", "owner": 2, "pos": Vector3(2.9, 0.0, 0.8), "vel": Vector3(-0.9, 0.0, 0.4), "yaw": 2.6},
		],
		"cam_from": Vector3(-8.2, 4.2, 8.2), "cam_to": Vector3(-3.0, 3.1, 5.6), "look": Vector3(0.6, 0.9, -0.6),
	},
	"m5_redstone": {
		"ground": Color("#4a1b12"), "sky": Color("#1f0804"), "fog": Color("#471509"), "lava_glow": true,
		"actors": [
			{"unit": "ridge_scout", "owner": 1, "pos": Vector3(-3.2, 0.6, 1.8), "vel": Vector3(1.4, 0.35, -0.7), "yaw": -0.45, "fire_at": Vector3(3.6, 0.8, -1.6)},
			{"unit": "ridge_scout", "owner": 1, "pos": Vector3(-4.6, 0.2, 2.8), "vel": Vector3(1.4, 0.42, -0.7), "yaw": -0.45},
			{"unit": "pioneer", "owner": 1, "pos": Vector3(-1.4, 0.0, 3.0), "vel": Vector3(-0.9, 0.0, 0.5), "yaw": 2.4},
			{"unit": "carapace_bulwark", "owner": 2, "pos": Vector3(4.2, 0.0, -1.8), "vel": Vector3(-0.8, 0.0, 0.3), "yaw": 2.6},
		],
		"cam_from": Vector3(-8.0, 5.0, 8.6), "cam_to": Vector3(-3.8, 3.6, 5.8), "look": Vector3(0.5, 1.0, -0.4),
	},
	"m6_shrine": {
		"ground": Color("#24423b"), "sky": Color("#08171c"), "fog": Color("#133036"),
		"actors": [
			{"unit": "aether_prism", "owner": 3, "pos": Vector3(0.8, 0.2, -1.6), "vel": Vector3.ZERO, "yaw": 0.5},
			{"unit": "spire_walker", "owner": 3, "pos": Vector3(3.6, 0.0, -2.4), "vel": Vector3(-0.4, 0.0, 0.2), "yaw": 2.5, "fire_at": Vector3(-2.6, 0.9, 1.8)},
			{"unit": "breacher", "owner": 1, "pos": Vector3(-3.2, 0.0, 2.2), "vel": Vector3(0.95, 0.0, -0.55), "yaw": -0.5, "fire_at": Vector3(3.6, 1.2, -2.4)},
			{"unit": "breacher", "owner": 1, "pos": Vector3(-4.6, 0.0, 1.2), "vel": Vector3(0.95, 0.0, -0.55), "yaw": -0.5, "fire_at": Vector3(3.6, 1.2, -2.4)},
			{"unit": "skitterling", "owner": 2, "pos": Vector3(5.2, 0.0, 1.8), "vel": Vector3(-1.3, 0.0, -0.6), "yaw": -2.6},
		],
		"cam_from": Vector3(-8.2, 4.8, 8.4), "cam_to": Vector3(-3.8, 3.5, 5.6), "look": Vector3(0.8, 1.1, -1.2),
	},
	"m7_sanctuary": {
		"ground": Color("#1d3345"), "sky": Color("#071324"), "fog": Color("#112844"),
		"actors": [
			{"unit": "crownspire", "owner": 3, "pos": Vector3(4.2, 3.8, -2.4), "vel": Vector3(-0.35, 0.0, 0.15), "yaw": 2.6, "beam_to": Vector3(1.5, 0.0, 1.2)},
			{"unit": "colony_hub", "owner": 1, "pos": Vector3(1.5, 0.0, 1.2), "vel": Vector3.ZERO, "yaw": 0.2},
			{"unit": "kestrel_interceptor", "owner": 1, "pos": Vector3(-5.4, 4.2, 2.2), "vel": Vector3(1.9, -0.05, -0.85), "yaw": -0.45, "fire_at": Vector3(4.2, 3.8, -2.4)},
			{"unit": "kestrel_interceptor", "owner": 1, "pos": Vector3(-6.8, 4.7, 0.6), "vel": Vector3(1.9, -0.05, -0.85), "yaw": -0.45, "fire_at": Vector3(4.2, 3.8, -2.4)},
			{"unit": "kestrel_interceptor", "owner": 1, "pos": Vector3(-4.6, 3.7, 3.6), "vel": Vector3(1.9, -0.05, -0.85), "yaw": -0.45, "fire_at": Vector3(4.2, 3.8, -2.4)},
		],
		"cam_from": Vector3(-8.8, 5.8, 8.6), "cam_to": Vector3(-3.6, 4.8, 5.4), "look": Vector3(1.6, 2.8, -1.0),
	},
	"m8_trains": {
		"ground": Color("#694c31"), "sky": Color("#1c120a"), "fog": Color("#382414"),
		"actors": [
			{"unit": "rail_freight", "owner": 2, "pos": Vector3(-5.0, 0.0, -1.2), "vel": Vector3(2.2, 0.0, 0.0), "yaw": 0.0},
			{"unit": "rail_skimmer", "owner": 1, "pos": Vector3(-4.2, 0.0, 2.6), "vel": Vector3(2.1, 0.0, -0.15), "yaw": -0.1, "fire_at": Vector3(0.5, 0.8, -1.2)},
			{"unit": "rail_skimmer", "owner": 1, "pos": Vector3(-6.8, 0.0, 3.2), "vel": Vector3(2.1, 0.0, -0.15), "yaw": -0.1, "fire_at": Vector3(-1.2, 0.8, -1.2)},
			{"unit": "breacher", "owner": 2, "pos": Vector3(1.8, 0.0, -2.8), "vel": Vector3(1.2, 0.0, 0.0), "yaw": 1.4, "fire_at": Vector3(-3.0, 0.7, 2.6)},
		],
		"cam_from": Vector3(-7.5, 4.4, 8.5), "cam_to": Vector3(-1.0, 3.4, 6.2), "look": Vector3(0.5, 0.8, -0.8),
	},
	"m9_verdant": {
		"ground": Color("#1f472a"), "sky": Color("#071a10"), "fog": Color("#113320"),
		"actors": [
			{"unit": "gas_altar", "owner": 0, "pos": Vector3(0.4, 0.0, -1.2), "vel": Vector3.ZERO, "yaw": 0.0},
			{"unit": "pioneer", "owner": 1, "pos": Vector3(-1.2, 0.0, -0.4), "vel": Vector3.ZERO, "yaw": -0.4},
			{"unit": "warden_walker", "owner": 1, "pos": Vector3(-3.4, 0.0, 1.8), "vel": Vector3(0.75, 0.0, -0.35), "yaw": -0.45, "fire_at": Vector3(4.4, 3.2, -2.2)},
			{"unit": "warden_walker", "owner": 1, "pos": Vector3(-1.6, 0.0, 2.6), "vel": Vector3(0.75, 0.0, -0.35), "yaw": -0.45, "fire_at": Vector3(4.0, 0.6, -1.0)},
			{"unit": "prism_ray", "owner": 3, "pos": Vector3(4.4, 3.2, -2.2), "vel": Vector3(-0.85, 0.0, 0.35), "yaw": 2.6, "beam_to": Vector3(-3.4, 1.2, 1.8)},
			{"unit": "sunblade", "owner": 3, "pos": Vector3(4.0, 0.0, -1.0), "vel": Vector3(-1.2, 0.0, 0.5), "yaw": 2.6},
		],
		"cam_from": Vector3(-8.0, 4.8, 8.4), "cam_to": Vector3(-3.8, 3.6, 5.6), "look": Vector3(0.8, 1.3, -0.8),
	},
	"m10_vault": {
		"ground": Color("#383547"), "sky": Color("#0b0a17"), "fog": Color("#1c1930"),
		"actors": [
			{"unit": "vault_drill", "owner": 1, "pos": Vector3(-3.8, 0.0, 1.6), "vel": Vector3.ZERO, "yaw": -0.48, "beam_to": Vector3(5.2, 1.8, -3.2)},
			{"unit": "vault_gate", "owner": 3, "pos": Vector3(5.2, 0.0, -3.2), "vel": Vector3.ZERO, "yaw": 2.6},
			{"unit": "howitzer_emplaced", "owner": 1, "pos": Vector3(-5.6, 0.0, -0.6), "vel": Vector3.ZERO, "yaw": -0.4, "fire_at": Vector3(2.8, 0.8, -0.8)},
			{"unit": "spire_walker", "owner": 3, "pos": Vector3(2.8, 0.0, -0.8), "vel": Vector3(-0.9, 0.0, 0.45), "yaw": 2.6, "fire_at": Vector3(-3.8, 1.2, 1.6)},
			{"unit": "sunblade", "owner": 3, "pos": Vector3(1.8, 0.0, 0.8), "vel": Vector3(-1.2, 0.0, 0.4), "yaw": 2.6},
		],
		"cam_from": Vector3(-8.8, 5.4, 8.8), "cam_to": Vector3(-4.4, 4.0, 5.8), "look": Vector3(1.2, 1.4, -1.2),
	},
}

const DIORAMA_KEYS := [
	"m0_vesper", "m1_ridge", "m2_bridges", "m3_convoy", "m4_ashfall",
	"m5_redstone", "m6_shrine", "m7_sanctuary", "m8_trains", "m9_verdant", "m10_vault",
]

static func _load_config() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(Campaign._progress_path())
	return cfg

static func seen_cutscenes() -> Array[String]:
	var cfg := _load_config()
	var res: Array[String] = []
	for item in cfg.get_value("hub_cutscenes", "seen", []):
		res.append(str(item))
	return res

const INTRO_SEEN_KEY := "intro_cinematic_v3"

static func has_seen(id: String) -> bool:
	var key := INTRO_SEEN_KEY if id == "intro_cinematic" else id
	return key in seen_cutscenes()

static func mark_seen(id: String) -> void:
	var key := INTRO_SEEN_KEY if id == "intro_cinematic" else id
	var seen := seen_cutscenes()
	if key in seen:
		return
	seen.append(key)
	var cfg := _load_config()
	cfg.set_value("hub_cutscenes", "seen", seen)
	cfg.save(Campaign._progress_path())

static func reset_seen() -> void:
	var cfg := _load_config()
	cfg.set_value("hub_cutscenes", "seen", [])
	cfg.save(Campaign._progress_path())

static func is_opening_cue(cue_id: String) -> bool:
	return cue_id in OPENING_CUES

static func landing_point(mission_index: int) -> Vector2:
	return MISSION_LANDING_POINTS[clampi(mission_index, 0, MISSION_LANDING_POINTS.size() - 1)]

const SURFACE_CALLOUTS := [
	"Lead Vale's squad through Vesper Gate and bring that Directorate relay down.",
	"Build up our base, hold off the Directorate raids, and seize the artifact at White Ridge.",
	"Defend the bridges and keep the Colony Hub standing until my rescue ship arrives.",
	"Escort Bracken's colonist trucks up the northern road to the evacuation ships.",
	"Clear the infected settlement while we have daylight, and defend the barricades after dark.",
	"Stockpile crystal between lava surges, pull crews to high ground on my mark, and find the missing miners.",
	"Push to the sunken shrine ahead of the Brood and break the relic's Concord guardians.",
	"Shatter all three orbital shield links so our interceptors can bring down the Purifier warship.",
	"Recover those abandoned Rail Skimmers and stop eight Directorate freight trains across the depot lines.",
	"Escort Pioneers to the jungle vents and bring seven Aether canisters safely back to the Hub.",
	"Reclaim the Helix laser drill and hold every approach while it cuts open the Concord vault.",
]

const FRN_SPOKEN_REPORTS := [
	"Directorate forces have imposed a total communications blackout over Vesper Gate, as Captain Vale's renegade flotilla drops out of warp in high orbit.",
	"Breaking news from Vesper Gate: the central Directorate relay tower has fallen, and colonial resistance fighters are rallying to the Meridian Guard banner.",
	"Sources confirm a Directorate excavation at White Ridge has been overrun following a fierce raid, with an ancient Aurelian Concord relic reported missing.",
	"Pilot Sable has executed a daring twilight extraction at Dawn Reach, pulling the Meridian garrison out moments before Gnarl Brood swarms overran the outer bridges.",
	"Over fifty colonist transports have safely cleared the Bracken corridor tonight, escaping off-world despite relentless Gnarl Brood ambushes along the northern highway.",
	"Quarantine protocols have been lifted over Ashfall Haven after Meridian Guard containment teams completed a multi-day purge of the blighted districts.",
	"Tectonic instability has peaked across Redstone Basin, yet Meridian prospectors managed to haul out a record crystal stockpile between lethal magma surges.",
	"A Meridian strike team has recovered a second sunken relic on Talion, defeating ancient Concord war-constructs just ahead of advancing Brood packs.",
	"Celebrations are erupting across Sanctuary tonight after Kestrel squadrons shattered a Concord Purifier's shield links and brought the warship down in flames.",
	"Directorate supply lines on Tarsus are in ruins after Rail Skimmer outriders intercepted and destroyed eight armored freight trains across three depot tracks.",
	"Dr. Aster's science teams on Bel'Verdant have secured seven high-purity Aether canisters from the jungle vents despite heavy Aurelian air patrols.",
	"Historic bulletin from Aurelia Prime: the Helix laser drill has breached the sealed vault, breaking the Directorate's grip and uniting the free frontier.",
]

const VALE_BRIDGE_OVERRIDES := {
	2: ["vale_bridge_03", "Gnarl Brood packs are converging on Dawn Reach. Hold those bridges until Sable's Rampart can pull everyone out."],
	3: ["vale_bridge_04", "Bracken's colonists are out of time. Get down to the highway and escort Dr. Aster's convoy to the evac ships."],
	7: ["vale_bridge_08", "A Concord Purifier warship is moving over the Sanctuary colonies. Crack its three shield links and clear the sky."],
	9: ["vale_bridge_10", "We need high-purity Aether from Bel'Verdant's jungle vents before we push on Aurelia Prime. Cover our Pioneers."],
}

static func _portrait_for_speaker(speaker_name: String) -> String:
	var low := speaker_name.to_lower()
	if "vale" in low:
		return "vale"
	if "sable" in low:
		return "sable"
	if "aster" in low:
		return "aster"
	if "rook" in low:
		return "rook"
	return ""

static func mission_intro_movie(mission_index: int) -> Dictionary:
	var idx := clampi(mission_index, 0, Campaign.MISSIONS.size() - 1)
	var mission: Dictionary = Campaign.MISSIONS[idx]
	var meta := HubData.mission_meta(idx)
	var bay_cue_id: String = OPENING_CUES[idx] if idx < OPENING_CUES.size() else str(meta.voice_cue)
	var bay_cue_line: Array = Campaign.CUES.get(bay_cue_id, [meta.contact, mission.brief, 7.5])
	var bay_speaker := str(bay_cue_line[0])
	var bay_portrait := _portrait_for_speaker(bay_speaker)
	var bay_text := str(bay_cue_line[1])
	var diorama_key: String = DIORAMA_KEYS[idx] if idx < DIORAMA_KEYS.size() else ""
	var num_code := "%02d" % (idx + 1)

	var pre_flagship := idx <= 2
	var vesper_flyover_lines := [
		"Skimming low under Directorate radar. Vesper Gate outskirts right ahead—prepare for combat drop.",
		"Approaching the White Ridge excavation zone. Pioneers and base rigs are touching down at the staging camp.",
		"Gnarl Brood signatures closing on Dawn Reach from every canyon! Hold that outpost until my Rampart can get back for extraction!",
	]
	var first_shot: Dictionary = {
		"kind": "vesper_flyover" if pre_flagship else "orbital_fleet",
		"mission_index": idx,
		"duration": 4.5 if pre_flagship else 4.2,
		"voice_cue": ("intro_vesper_%s" % num_code) if pre_flagship else ("intro_m%s_orbit" % num_code),
		"telemetry": ("VESPER IV LOW APPROACH  //  %s" % str(meta.sector).to_upper()) if pre_flagship else ("MSV STARFALL  //  ORBITAL INSERTION  //  %s" % str(meta.planet_name)),
		"speaker": "PILOT SABLE" if pre_flagship else "STARFALL HELM",
		"portrait": "sable" if pre_flagship else "",
		"line": vesper_flyover_lines[idx] if pre_flagship else ("Entering %s high orbit. Strike group cleared for atmospheric descent." % str(meta.sector)),
	}

	return {
		"id": "mission_intro_%s" % num_code,
		"title": "OPERATION %s  ·  %s" % [num_code, str(mission.title).to_upper()],
		"voice_cue": str(first_shot.voice_cue),
		"planet": meta.planet,
		"portrait": str(meta.portrait),
		"shots": [
			first_shot,
			{
				"kind": "plate",
				"plate": "res://assets/ui/campaign/dropship_launch_bay.webp",
				"zoom_from": 1.0,
				"zoom_to": 1.10,
				"pan": Vector2(0.0, 14.0),
				"duration": 5.2,
				"voice_cue": bay_cue_id,
				"telemetry": ("VESPER DROP PAD  //  %s" % str(mission.title).to_upper()) if pre_flagship else ("LAUNCH BAY 02  //  %s" % str(mission.title).to_upper()),
				"speaker": bay_speaker.to_upper(),
				"portrait": bay_portrait,
				"line": bay_text,
			},
			{
				"kind": "diorama_3d" if not diorama_key.is_empty() else "unit_trial_3d",
				"diorama": diorama_key,
				"unit_id": str(meta.tech_unit) if not str(meta.tech_unit).is_empty() else "rifleman",
				"duration": 5.0,
				"voice_cue": "intro_m%s_surface" % num_code,
				"telemetry": "SURFACE CONTACT  //  %s" % str(meta.sector).to_upper(),
				"speaker": str(meta.contact).to_upper(),
				"portrait": str(meta.portrait),
				"line": SURFACE_CALLOUTS[idx] if idx < SURFACE_CALLOUTS.size() else str(mission.brief),
			},
		],
	}

static func hub_cutscene(id: String, ctx: Dictionary = {}) -> Dictionary:
	var completed := Campaign.completed_missions()
	var next_idx := mini(completed.size(), Campaign.MISSIONS.size() - 1)
	var next_code := "%02d" % (next_idx + 1)
	var meta := HubData.mission_meta(next_idx)

	match id:
		"intro_cinematic":
			return {
				"id": "intro_cinematic",
				"title": "STARFALL COMMAND  ·  THE DEAL",
				"voice_cue": "intro_deal_1",
				"planet": HubData.mission_meta(0).planet,
				"shots": [
					{
						"kind": "deal_1_chamber",
						"duration": 7.0,
						"voice_cue": "intro_deal_1",
						"sfx_cues": [[0.65, "silo_gate"], [2.80, "siege_mobilize"]],
						"telemetry": "BLACKGATE PENITENTIARY  ·  SUB-LEVEL 09 CRUCIBLE",
						"speaker": "CHANCELLOR MORROW",
						"portrait": "",
						"line": "They say a man never truly knows himself... until his freedom's been taken away. I wonder, Prisoner 626—how well do you know yourself?",
					},
					{
						"kind": "deal_2_walk",
						"duration": 5.8,
						"voice_cue": "intro_deal_2",
						"sfx_cues": [[0.20, "silo_gate"], [3.85, "siege_transform"]],
						"telemetry": "CELL BLOCK 626  ·  AUTOMATED BINDING PLATFORM",
						"speaker": "PENITENTIARY ADJUTANT",
						"portrait": "",
						"line": "Prisoner 626, step forward onto the crucible platform. Stand clear for neural binding.",
					},
					{
						"kind": "deal_3_torso",
						"duration": 7.0,
						"voice_cue": "intro_deal_3",
						"sfx_cues": [[1.15, "surge_activate"], [3.10, "siege_transform"], [4.15, "arc_welder"]],
						"telemetry": "NEURAL INTERFACE  ·  CMC-IV TORSO CUIRASS",
						"speaker": "CHANCELLOR MORROW",
						"portrait": "",
						"line": "Convict 626. Murderer. Pirate. Traitor. Today, Corporal Rook, you go free. Though as you'll soon learn... even freedom has a price.",
					},
					{
						"kind": "deal_4_pauldrons",
						"duration": 7.0,
						"voice_cue": "intro_deal_4",
						"sfx_cues": [[0.45, "arc_welder"], [2.35, "siege_transform"], [3.65, "arc_welder"]],
						"telemetry": "EXOSKELETON FORGE  ·  PERMANENT PENAL SEAL",
						"speaker": "CHANCELLOR MORROW",
						"portrait": "",
						"line": "You'll carry your prison with you. That armor will be your new cell. Make no mistake—war is coming to Vesper Gate, with all its glory, and all its horror.",
					},
					{
						"kind": "deal_5_seal",
						"duration": 3.8,
						"voice_cue": "intro_deal_5",
						"sfx_cues": [[0.25, "siege_mobilize"], [2.05, "silo_gate"]],
						"telemetry": "ATMOSPHERIC LOCK  ·  HELMET BAYONET SEALED",
						"speaker": "PENITENTIARY ADJUTANT",
						"portrait": "",
						"line": "Combat suit sealed... and locked.",
					},
					{
						"kind": "deal_6_time",
						"duration": 5.0,
						"voice_cue": "intro_deal_6",
						"sfx_cues": [[3.55, "silo_gate"], [3.85, "beacon_ready"]],
						"telemetry": "CONVICT 626  ·  CORPORAL ROOK",
						"speaker": "CORPORAL ROOK",
						"portrait": "",
						"line": "Hell... it's about damn time.",
					},
				],
			}
		"saloon_whiskey_intro":
			return {
				"id": "saloon_whiskey_intro",
				"title": "VESPER OUTPOST SALOON  ·  PUBLIC ENEMY",
				"voice_cue": "saloon_open_1",
				"planet": HubData.mission_meta(0).planet,
				"shots": [
					{
						"kind": "saloon_1_whiskey",
						"duration": 6.4,
						"voice_cue": "saloon_open_1",
						"sfx_cues": [[0.35, "vital_restore"]],
						"telemetry": "VESPER IV  ·  BACKWATER FRONTIER SALOON",
						"speaker": "CAPTAIN VALE",
						"portrait": "",
						"line": "Three weeks since the Directorate locked down Vesper Gate. Every convoy grounded, every subspace channel dead... and nothing left in this dustbowl but warm rye whiskey.",
					},
					{
						"kind": "saloon_2_broadcast",
						"duration": 6.8,
						"voice_cue": "saloon_open_2",
						"sfx_cues": [[0.18, "radar_ping"]],
						"telemetry": "FRN SPECIAL BULLETIN  ·  DIRECTORATE SECURITY WARRANT",
						"speaker": "ANCHOR KADE VANCE  ·  FRN BROADCAST",
						"portrait": "",
						"line": "Directorate Security reminds all Vesper citizens: insurgent leader Captain Vale remains a wanted fugitive. All outer settlements will report to the Vesper Gate relay for mandatory relocation.",
					},
					{
						"kind": "saloon_3_shot_tv",
						"duration": 6.4,
						"voice_cue": "saloon_open_3",
						"sfx_cues": [[0.55, "silo_gate"], [2.65, "shade_snipe_fire"], [2.85, "arc_welder"]],
						"telemetry": "SALOON BAR  ·  INTERCEPTED HIGHWAY PATROL ALERT",
						"speaker": "PILOT SABLE",
						"portrait": "sable",
						"line": "Vale! Sorry to spoil a good glass of whiskey, boss, but Directorate patrols are marching detainees down the Vesper highway right now! If we don't hit that relay today, nobody gets off-world!",
					},
					{
						"kind": "saloon_4_badge",
						"duration": 6.0,
						"voice_cue": "saloon_open_4",
						"sfx_cues": [[1.65, "siege_mobilize"], [3.10, "beacon_ready"]],
						"telemetry": "VESPER TACTICAL CONSOLE  ·  OPERATION 01 READY",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Broadcast's over. Pull up the Vesper Gate sector map, Sable, and rally the rifles. It's time we cut their signal.",
					},
				],
			}
		"hub_prologue":
			return {
				"id": "hub_prologue",
				"title": "PROLOGUE  ·  THE ASHFALL SIGNAL",
				"voice_cue": "prologue_1",
				"planet": HubData.mission_meta(0).planet,
				"shots": [
					{
						"kind": "orbital_fleet",
						"duration": 5.5,
						"voice_cue": "prologue_1",
						"telemetry": "OUTER RIM  //  VESPER SECTOR BLOCKADE",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Three weeks ago the Directorate cut every subspace relay along the Rim and left the outer colonies in the dark.",
					},
					{
						"kind": "frn_broadcast",
						"diorama": "m0_vesper",
						"duration": 5.8,
						"voice_cue": "prologue_2",
						"headline": "VESPER SECTOR UNDER MARTIAL BLACKOUT",
						"ticker": "FRN SPECIAL REPORT  ·  DIRECTORATE GARRISONS LOCK DOWN VESPER GATE  ·  COLONIAL SHIPPING HALTED",
						"telemetry": "FRN INTERSTELLAR  //  EMERGENCY TRANSMISSION",
						"speaker": "ANCHOR KADE VANCE",
						"line": "Directorate High Command insists the Vesper comms shutdown is routine maintenance—even as renegade flotillas gather in orbit.",
					},
					{
						"kind": "plate",
						"plate": "res://assets/ui/campaign/bridge_deck.webp",
						"zoom_from": 1.08,
						"zoom_to": 1.0,
						"pan": Vector2(-18.0, 0.0),
						"duration": 5.4,
						"voice_cue": "prologue_3",
						"telemetry": "MSV STARFALL  //  COMMAND BRIDGE",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Prep the Ramparts. We break the relay at Vesper Gate first—then we bring every stranded colony home.",
					},
				],
			}
		"frn_broadcast":
			var news_idx := mini(completed.size(), HubData.NEWS_HEADLINES.size() - 1)
			var headline_pair: Array = HubState.latest_news_pair()
			var feed_idx := clampi(completed.size() - 1, 0, DIORAMA_KEYS.size() - 1)
			var feed_code := "%02d" % (feed_idx + 1)
			var news_code := "%02d" % news_idx
			return {
				"id": "frn_broadcast",
				"title": "FRN INTERSTELLAR  ·  SECTOR BROADCAST",
				"voice_cue": "frn_news_%s" % news_code,
				"planet": HubData.mission_meta(feed_idx).planet,
				"shots": [
					{
						"kind": "frn_broadcast",
						"diorama": DIORAMA_KEYS[feed_idx],
						"duration": 6.2,
						"voice_cue": "frn_news_%s" % news_code,
						"headline": str(headline_pair[0]),
						"ticker": str(headline_pair[1]),
						"telemetry": "FRN STUDIO 01  //  LIVE SECTOR FEED",
						"speaker": "ANCHOR KADE VANCE  ·  FRN LIVE",
						"line": FRN_SPOKEN_REPORTS[news_idx] if completed.size() <= 11 and news_idx < FRN_SPOKEN_REPORTS.size() else (str(headline_pair[0]) + " — " + FRN_SPOKEN_REPORTS[news_idx]),
					},
					{
						"kind": "diorama_3d",
						"diorama": DIORAMA_KEYS[feed_idx],
						"duration": 5.6,
						"voice_cue": "frn_drone_%s" % feed_code,
						"telemetry": "RECON DRONE FEED  //  %s" % str(HubData.mission_meta(feed_idx).sector).to_upper(),
						"speaker": "ANCHOR KADE VANCE  ·  FRN LIVE",
						"line": "Orbital drone footage confirms heavy engagements across %s as Meridian Guard forces press deeper into the sector." % str(HubData.mission_meta(feed_idx).sector),
					},
				],
			}
		"cantina_rook":
			return {
				"id": "cantina_rook",
				"title": "CANTINA  ·  CORPORAL ROOK",
				"voice_cue": "cantina_rook_1",
				"planet": meta.planet,
				"shots": [
					{
						"kind": "plate",
						"plate": "res://assets/ui/campaign/cantina_lounge.webp",
						"zoom_from": 1.02,
						"zoom_to": 1.14,
						"pan": Vector2(-12.0, -10.0),
						"duration": 5.4,
						"voice_cue": "cantina_rook_1",
						"telemetry": "MSV STARFALL  //  DECK 04 CANTINA",
						"speaker": "CORPORAL ROOK",
						"portrait": "rook",
						"line": "Half the frontier mercs on this deck owe Vale their lives. Put credits on the table and they'll drop into hell beside us.",
					},
					{
						"kind": "diorama_3d",
						"diorama": DIORAMA_KEYS[clampi(next_idx, 0, DIORAMA_KEYS.size() - 1)],
						"duration": 5.2,
						"voice_cue": "rook_sector_%s" % next_code,
						"telemetry": "TACTICAL PROJECTION  //  %s" % str(meta.sector).to_upper(),
						"speaker": "CORPORAL ROOK",
						"portrait": "rook",
						"line": "Next drop at %s won't be a parade. Hit Bay 07 for plating upgrades before we launch." % str(meta.sector),
					},
				],
			}
		"bridge_vale":
			var vale_cue: String = str(OPENING_CUES[next_idx]) if next_idx < OPENING_CUES.size() else str(meta.voice_cue)
			var vale_line: String = str(Campaign.CUES.get(vale_cue, ["Captain Vale", Campaign.MISSIONS[next_idx].brief])[1])
			if VALE_BRIDGE_OVERRIDES.has(next_idx):
				vale_cue = str(VALE_BRIDGE_OVERRIDES[next_idx][0])
				vale_line = str(VALE_BRIDGE_OVERRIDES[next_idx][1])
			return {
				"id": "bridge_vale",
				"title": "COMMAND BRIDGE  ·  STRATEGIC BRIEFING",
				"voice_cue": vale_cue,
				"planet": meta.planet,
				"shots": [
					{
						"kind": "plate",
						"plate": "res://assets/ui/campaign/bridge_deck.webp",
						"zoom_from": 1.0,
						"zoom_to": 1.12,
						"pan": Vector2(18.0, -8.0),
						"duration": 5.4,
						"voice_cue": vale_cue,
						"telemetry": "MSV STARFALL  //  TACTICAL HOLO-TABLE",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": vale_line,
					},
					{
						"kind": "orbital_fleet",
						"duration": 5.2,
						"voice_cue": "sable_course_%s" % next_code,
						"telemetry": "TARGET SECTOR  //  %s" % str(meta.planet_name),
						"speaker": "PILOT SABLE",
						"portrait": "sable",
						"line": "Course plotted for %s. Dropships are fueled and awaiting your launch order on the Mission Console." % str(meta.sector),
					},
				],
			}
		"armory_intro":
			return {
				"id": "armory_intro",
				"title": "BAY 07  ·  CHIEF QUARTERMASTER VANE",
				"voice_cue": "armory_intro_1",
				"planet": meta.planet,
				"shots": [
					{
						"kind": "plate",
						"plate": "res://assets/ui/campaign/armory_bay.webp",
						"zoom_from": 1.10,
						"zoom_to": 1.0,
						"pan": Vector2(0.0, -14.0),
						"duration": 5.6,
						"voice_cue": "armory_intro_1",
						"telemetry": "MSV STARFALL  //  ORDNANCE BAY 07",
						"speaker": "QUARTERMASTER VANE",
						"line": "Welcome to Bay 07, Commander. Every credit you pull off Directorate contracts goes straight into heavier steel and hotter barrels.",
					},
					{
						"kind": "diorama_3d",
						"diorama": "m8_trains",
						"duration": 5.0,
						"voice_cue": "armory_intro_2",
						"telemetry": "ARMORY PROVING SIMULATION  //  MERIDIAN HARDWARE",
						"speaker": "QUARTERMASTER VANE",
						"line": "Step up to the Armory Console whenever you're ready to refit infantry suits, walkers, or starfighters.",
					},
				],
			}
		"cantina_intro":
			var early_vesper: bool = Campaign.MISSIONS[Campaign.DEFENSE].id not in completed
			return {
				"id": "cantina_intro",
				"title": "VESPER OUTPOST  ·  RESISTANCE SAFEHOUSE" if early_vesper else "DECK 04  ·  THE RUST & THRUSTER",
				"voice_cue": "cantina_early_1" if early_vesper else "cantina_intro_1",
				"planet": meta.planet,
				"shots": [
					{
						"kind": "plate",
						"plate": "res://assets/ui/campaign/cantina_lounge.webp",
						"zoom_from": 1.10,
						"zoom_to": 1.0,
						"pan": Vector2(16.0, 0.0),
						"duration": 5.6,
						"voice_cue": "cantina_early_1" if early_vesper else "cantina_intro_1",
						"telemetry": "VESPER IV  //  OUTSKIRTS RESISTANCE SAFEHOUSE" if early_vesper else "MSV STARFALL  //  CREW LOUNGE & CONTRACT BOARD",
						"speaker": "CORPORAL ROOK",
						"portrait": "rook",
						"line": "Welcome to the Vesper safehouse, Commander. Check the Job Board or hit Deploy whenever you're ready to roll out." if early_vesper else "Jukebox is warm, FRN's spinning propaganda on the screen, and the Rim's best mercenary crews are waiting at the holo-table.",
					},
				],
			}
		"lab_intro":
			return {
				"id": "lab_intro",
				"title": "XENOBIOLOGY & RELIC LABORATORY",
				"voice_cue": "lab_intro_1",
				"planet": meta.planet,
				"shots": [
					{
						"kind": "plate",
						"plate": "res://assets/ui/campaign/laboratory_deck.webp",
						"zoom_from": 1.0,
						"zoom_to": 1.11,
						"pan": Vector2(-14.0, -6.0),
						"duration": 6.4,
						"voice_cue": "lab_intro_1",
						"telemetry": "MSV STARFALL  //  SCIENCE DECK",
						"speaker": "DR. ASTER",
						"portrait": "aster",
						"line": "Gnarl Brood tissue adapts under fire, and Concord crystal matrices store immense harmonic energy. Bring me samples from the field and we'll turn both to our advantage.",
					},
				],
			}
		"tech_unlock":
			var upg_id := str(ctx.get("upg_id", "rifle_shield"))
			var u_id := str(ctx.get("unit_id", "rifleman"))
			var upg_name := str(ctx.get("title", "Ballistic Riot Shield"))
			var summary := str(ctx.get("summary", "Riflemen gain +10 permanent maximum HP."))
			return {
				"id": "tech_unlock",
				"title": "ARMORY REFIT  ·  %s" % upg_name.to_upper(),
				"voice_cue": "tech_%s" % upg_id,
				"planet": meta.planet,
				"shots": [
					{
						"kind": "unit_trial_3d",
						"unit_id": u_id,
						"duration": 5.0,
						"voice_cue": "tech_%s" % upg_id,
						"telemetry": "BAY 07 FIELD TRIAL  //  %s ONLINE" % upg_name.to_upper(),
						"speaker": "QUARTERMASTER VANE",
						"line": "%s installed across the fleet. %s" % [upg_name, summary],
					},
				],
			}
		"merc_arrival":
			var merc_id := str(ctx.get("merc_id", "merc_ashhounds"))
			var m_unit := str(ctx.get("unit_id", "torchguard"))
			var m_name := str(ctx.get("title", "Ashfall Hellhounds"))
			return {
				"id": "merc_arrival",
				"title": "CHARTER SIGNED  ·  %s" % m_name.to_upper(),
				"voice_cue": "hire_%s" % merc_id,
				"planet": meta.planet,
				"shots": [
					{
						"kind": "unit_trial_3d",
						"unit_id": m_unit,
						"dropship_entry": true,
						"duration": 5.4,
						"voice_cue": "hire_%s" % merc_id,
						"telemetry": "DOCKING RING 03  //  %s ABOARD" % m_name.to_upper(),
						"speaker": "CORPORAL ROOK",
						"portrait": "rook",
						"line": "%s just docked in Bay 07. Their dropships are standing by on our Contract Post frequency." % m_name,
					},
				],
			}
		"lab_breakthrough":
			var perk_id := str(ctx.get("perk_id", "brood_t1_bunker"))
			var l_unit := str(ctx.get("unit_id", "field_bunker"))
			var l_name := str(ctx.get("title", "Chitin-Lined Bunkers"))
			return {
				"id": "lab_breakthrough",
				"title": "LAB BREAKTHROUGH  ·  %s" % l_name.to_upper(),
				"voice_cue": "lab_%s" % perk_id,
				"planet": meta.planet,
				"shots": [
					{
						"kind": "unit_trial_3d",
						"unit_id": l_unit,
						"duration": 5.0,
						"voice_cue": "lab_%s" % perk_id,
						"telemetry": "SCIENCE DECK  //  ADAPTATION VERIFIED",
						"speaker": "DR. ASTER",
						"portrait": "aster",
						"line": "Synthesis complete: %s is now integrated into all Meridian deployments." % l_name,
					},
				],
			}
		"arc_1_vesper":
			return {
				"id": "arc_1_vesper",
				"title": "ACT I  ·  THE SIGNAL BREAKS",
				"voice_cue": "arc1_1",
				"planet": HubData.mission_meta(1).planet,
				"shots": [
					{
						"kind": "frn_broadcast",
						"diorama": "m0_vesper",
						"duration": 5.8,
						"voice_cue": "arc1_1",
						"headline": "VESPER GATE RELAY DESTROYED",
						"ticker": "COLONIAL UPRISING SPREADS ACROSS VESPER  ·  DIRECTORATE EXCAVATION REVEALED AT WHITE RIDGE",
						"telemetry": "FRN BREAKING REPORT  //  VESPER UPRISING",
						"speaker": "ANCHOR KADE VANCE",
						"line": "Subspace traffic is pouring out of Vesper Gate tonight after Captain Vale's raiders toppled the central Directorate relay tower.",
					},
					{
						"kind": "plate",
						"plate": "res://assets/ui/campaign/bridge_deck.webp",
						"zoom_from": 1.0,
						"zoom_to": 1.10,
						"pan": Vector2(12.0, -6.0),
						"duration": 5.8,
						"voice_cue": "arc1_2",
						"telemetry": "MSV STARFALL  //  INTERCEPTED TRANSMISSION",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "With the blackout broken, we intercepted Directorate traffic from White Ridge. They've dug up an ancient artifact—and something else is waking up.",
					},
				],
			}
		"arc_2_dawn":
			return {
				"id": "arc_2_dawn",
				"title": "ACT II  ·  SHADOW OF THE BROOD",
				"voice_cue": "arc2_1",
				"planet": HubData.mission_meta(3).planet,
				"shots": [
					{
						"kind": "orbital_fleet",
						"duration": 5.8,
						"voice_cue": "arc2_1",
						"telemetry": "EMERGENCY EXTRACTION  //  DAWN REACH ORBIT",
						"speaker": "PILOT SABLE",
						"portrait": "sable",
						"line": "Last Rampart is aboard, Commander! Dawn Reach has fallen to the Gnarl Brood—distress beacons are lighting up all along the Bracken corridor.",
					},
					{
						"kind": "plate",
						"plate": "res://assets/ui/campaign/laboratory_deck.webp",
						"zoom_from": 1.08,
						"zoom_to": 1.0,
						"pan": Vector2(-10.0, 0.0),
						"duration": 5.8,
						"voice_cue": "arc2_2",
						"telemetry": "MSV STARFALL  //  EMERGENCY TRIAGE",
						"speaker": "DR. ASTER",
						"portrait": "aster",
						"line": "Dr. Aster here—thousands of colonists at Bracken and Ashfall will be overrun unless we escort their convoys out immediately.",
					},
				],
			}
		"arc_3_sanctuary":
			return {
				"id": "arc_3_sanctuary",
				"title": "ACT III  ·  SPEAR OF SANCTUARY",
				"voice_cue": "arc3_1",
				"planet": HubData.mission_meta(8).planet,
				"shots": [
					{
						"kind": "diorama_3d",
						"diorama": "m7_sanctuary",
						"duration": 5.6,
						"voice_cue": "arc3_1",
						"telemetry": "SANCTUARY ORBIT  //  PURIFIER DOWN",
						"speaker": "PILOT SABLE",
						"portrait": "sable",
						"line": "Direct hit on the Concord Purifier core! Outer colony fleets are rallying to the Starfall's transponder.",
					},
					{
						"kind": "plate",
						"plate": "res://assets/ui/campaign/bridge_deck.webp",
						"zoom_from": 1.0,
						"zoom_to": 1.10,
						"pan": Vector2(-14.0, -6.0),
						"duration": 5.6,
						"voice_cue": "arc3_2",
						"telemetry": "MSV STARFALL  //  FINAL CAMPAIGN PUSH",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Only Tarsus, Bel'Verdant, and the sealed vault on Aurelia Prime stand between the Rim and lasting freedom.",
					},
				],
			}
		"arc_4_victory":
			return {
				"id": "arc_4_victory",
				"title": "FINALE  ·  DAWN OVER AURELIA",
				"voice_cue": "arc4_1",
				"planet": HubData.mission_meta(10).planet,
				"shots": [
					{
						"kind": "diorama_3d",
						"diorama": "m10_vault",
						"duration": 5.8,
						"voice_cue": "arc4_1",
						"telemetry": "AURELIA PRIME  //  VAULT BREACHED",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "The vault seal is down, the Directorate line is broken, and the frontier worlds answer to no one but themselves.",
					},
					{
						"kind": "orbital_fleet",
						"duration": 5.6,
						"voice_cue": "arc4_2",
						"telemetry": "FREE FRONTIER CHARTER  //  MSV STARFALL",
						"speaker": "PILOT SABLE",
						"portrait": "sable",
						"line": "All colonies reporting clear skies, Commander. It was an honor flying the Ashfall Signal with you.",
					},
				],
			}
		"neral_crystal_arrival":
			return {
				"id": "neral_crystal_arrival",
				"title": "MSV STARFALL  ·  SHADOW OF PROPHECY",
				"voice_cue": "neral_crystal_1",
				"planet": HubData.mission_meta(10).planet,
				"shots": [
					{
						"kind": "neral_arrival_3d",
						"duration": 6.2,
						"voice_cue": "neral_crystal_1",
						"sfx_cues": [[0.10, "phase_burst"], [1.60, "archon_warp"]],
						"telemetry": "MSV STARFALL  //  POWER GRID ANOMALY — DECK LIGHTS OUT",
						"speaker": "SEER NERAL",
						"portrait": "",
						"line": "From the shadow between stars I bring this Memory Crystal, Captain Vale. Look within, before the Brood extinguishes every world.",
					},
					{
						"kind": "neral_pedestal_3d",
						"duration": 5.6,
						"voice_cue": "neral_crystal_2",
						"sfx_cues": [[0.15, "beacon_ready"]],
						"telemetry": "LAB 01 CONTAINMENT  //  MEMORY CRYSTAL ONLINE",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Aster, secure that crystal on the lab pedestal. Whatever Neral saw at the end of time, we need to know how to stop it.",
					},
				],
			}
		"arden_bridge_comm":
			return {
				"id": "arden_bridge_comm",
				"title": "BRIDGE COMMUNICATOR  ·  ALLIED FLEET STAGING",
				"voice_cue": "arden_comm_1",
				"planet": HubData.mission_meta(10).planet,
				"shots": [
					{
						"kind": "arden_comm_3d",
						"duration": 6.2,
						"voice_cue": "arden_comm_1",
						"sfx_cues": [[0.12, "radar_ping"]],
						"telemetry": "MSV STARFALL BRIDGE  //  ENCRYPTED FLEET HOLOLINK",
						"speaker": "MARSHAL ARDEN",
						"portrait": "",
						"line": "Captain Vale, this is Marshal Arden. Our fleet is staging above Cinderfall, and once your crew finishes assembling that Aurelian Relic, we drop straight into the fire.",
					},
					{
						"kind": "orbital_fleet",
						"duration": 4.8,
						"voice_cue": "arden_comm_2",
						"telemetry": "CINDERFALL INVASION CORRIDOR  //  FINAL PREPARATIONS",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Copy that, Marshal. Finish your refits and research, everyone. Next stop is Cinderfall.",
					},
				],
			}
	return hub_cutscene("hub_prologue")

static func pending_milestone_cutscene() -> String:
	var completed := Campaign.completed_missions()
	var milestones := [
		["campaign-last-charge", "arc_4_victory"],
		["campaign-vaultbreaker", "neral_crystal_arrival"],
		["campaign-sanctuary-skies", "arc_3_sanctuary"],
		["campaign-hold-for-dawn", "arc_2_dawn"],
		["campaign-cut-the-signal", "arc_1_vesper"],
	]
	for pair in milestones:
		if pair[0] in completed and not has_seen(pair[1]):
			return pair[1]
	return ""

static func archive_entries() -> Array[Dictionary]:
	var completed := Campaign.completed_missions()
	var items: Array[Dictionary] = [
		{"id": "intro_cinematic", "title": "Opening I: The Deal (Blackgate Suit-Up)", "category": "Opening 3D Movie", "unlocked": true},
		{"id": "saloon_whiskey_intro", "title": "Opening II: Public Enemy (Vesper Saloon)", "category": "Opening 3D Movie", "unlocked": true},
		{"id": "hub_prologue", "title": "Prologue: The Ashfall Signal", "category": "Story Cutscene", "unlocked": true},
		{"id": "bridge_vale", "title": "Command Bridge: Strategic Briefing", "category": "Bridge Cutscene", "unlocked": true},
		{"id": "armory_intro", "title": "Bay 07: Quartermaster Vane", "category": "Armory Cutscene", "unlocked": true},
		{"id": "cantina_rook", "title": "Cantina: Corporal Rook's Briefing", "category": "Cantina Cutscene", "unlocked": true},
		{"id": "frn_broadcast", "title": "FRN Live: Sector News Broadcast", "category": "News Cutscene", "unlocked": true},
		{"id": "lab_intro", "title": "Science Deck: Dr. Aster's Lab", "category": "Laboratory Cutscene", "unlocked": true},
		{"id": "arc_1_vesper", "title": "Act I: The Signal Breaks", "category": "Milestone Cutscene", "unlocked": "campaign-cut-the-signal" in completed},
		{"id": "arc_2_dawn", "title": "Act II: Boarding MSV Starfall", "category": "Milestone Cutscene", "unlocked": "campaign-hold-for-dawn" in completed},
		{"id": "arc_3_sanctuary", "title": "Act III: Spear of Sanctuary", "category": "Milestone Cutscene", "unlocked": "campaign-sanctuary-skies" in completed},
		{"id": "neral_crystal_arrival", "title": "Prophecy: Seer Neral & Memory Crystal", "category": "Lab Cutscene", "unlocked": "campaign-vaultbreaker" in completed},
		{"id": "arden_bridge_comm", "title": "Bridge Comm: Marshal Arden", "category": "Bridge Cutscene", "unlocked": completed.size() >= 18 or "campaign-fireline" in completed},
		{"id": "arc_4_victory", "title": "Finale: Dawn Over Cinderfall", "category": "Milestone Cutscene", "unlocked": "campaign-last-charge" in completed},
	]
	for idx in Campaign.MISSIONS.size():
		var avail := Campaign.mission_available(idx, completed)
		items.append({
			"id": "mission_intro_%d" % idx,
			"mission_index": idx,
			"title": "Mission Movie: %s" % Campaign.MISSIONS[idx].title,
			"category": "Pre-Mission Movie",
			"unlocked": avail,
		})
	return items
