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
	if cfg.has_section("decision_tree"):
		cfg.erase_section("decision_tree")
	cfg.save(Campaign._progress_path())

static func is_opening_cue(cue_id: String) -> bool:
	return cue_id in OPENING_CUES

static func landing_point(mission_index: int) -> Vector2:
	return MISSION_LANDING_POINTS[clampi(mission_index, 0, MISSION_LANDING_POINTS.size() - 1)]

const SURFACE_CALLOUTS := [
	"Lead Vale's squad through Vesper Gate and bring that Directorate relay down.",
	"Build up our base, hold off the Directorate raids, and seize the artifact at White Ridge.",
	"Defend the bridges. Keep at least one building standing until my rescue ship lands.",
	"Escort Bracken's colonist trucks up the northern road to the evacuation ships.",
	"Clear the infected settlement while we have daylight, and defend the barricades after dark.",
	"Stockpile crystal between lava surges, pull crews to high ground on my mark, and find the missing miners.",
	"Push to the sunken shrine ahead of the Brood and break the relic's Concord guardians.",
	"Shatter all three orbital shield links so our interceptors can bring down the Purifier warship.",
	"Hotwire them big ol' Rail Skimmers, boys, and let's derail eight Directorate freight trains in a blaze of screamin' steel!",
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
	if "trychus" in low or "rook" in low:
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
	if str(mission.id) == "campaign-last-charge":
		return hub_cutscene("finale_fire_and_fury")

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
		"voice_cue": ("intro_vesper_%s" % num_code) if pre_flagship else ("intro_m%s_orbit" % num_code if idx < 11 else "intro_m01_orbit"),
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
				"kind": "story_escape_3_bay_dock",
				"duration": 5.2,
				"voice_cue": bay_cue_id,
				"telemetry": ("VESPER DROP PAD  //  %s" % str(mission.title).to_upper()) if pre_flagship else ("LAUNCH BAY 07  //  %s" % str(mission.title).to_upper()),
				"speaker": bay_speaker.to_upper(),
				"portrait": bay_portrait,
				"line": bay_text,
			},
			{
				"kind": "diorama_3d" if not diorama_key.is_empty() else "unit_trial_3d",
				"diorama": diorama_key,
				"unit_id": str(meta.tech_unit) if not str(meta.tech_unit).is_empty() else "rifleman",
				"duration": 5.0,
				"voice_cue": ("intro_m%s_surface" % num_code) if idx < 11 else str(meta.voice_cue),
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
						"line": "Convict 626. Murderer. Pirate. Traitor. Today, Corporal Trychus, you go free. Though as you'll soon learn... even freedom has a price.",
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
						"telemetry": "CONVICT 626  ·  CORPORAL TRYCHUS",
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "",
						"line": "Hell... it's about damn time I got to kill somethin' again.",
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
						"kind": "story_bridge_brief",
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
		"cantina_rook", "cantina_trychus":
			return {
				"id": id,
				"title": "CANTINA  ·  CORPORAL TRYCHUS",
				"voice_cue": "cantina_rook_1",
				"planet": meta.planet,
				"shots": [
					{
						"kind": "story_cantina_rook",
						"duration": 5.4,
						"voice_cue": "cantina_rook_1",
						"telemetry": "MSV STARFALL  //  DECK 04 CANTINA",
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "Half the meanest killers on this deck owe Vale their hides. Slap some cold hard cash on the table, brother, and we'll paint the whole sector red for ya!",
					},
					{
						"kind": "diorama_3d",
						"diorama": DIORAMA_KEYS[clampi(next_idx, 0, DIORAMA_KEYS.size() - 1)],
						"duration": 5.2,
						"voice_cue": "rook_sector_%s" % ("%02d" % (clampi(next_idx, 0, 10) + 1)),
						"telemetry": "TACTICAL PROJECTION  //  %s" % str(meta.sector).to_upper(),
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "Next drop at %s is gonna be a real sweet bloodbath, Hoss! Swing by Bay 07 for thicker iron before we go crackin' skulls!" % str(meta.sector),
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
						"kind": "story_bridge_brief",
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
						"voice_cue": "sable_course_%s" % ("%02d" % (clampi(next_idx, 0, 10) + 1)),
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
						"kind": "story_armory_vane",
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
						"kind": "saloon_1_whiskey" if early_vesper else "story_cantina_rook",
						"duration": 5.6,
						"voice_cue": "cantina_early_1" if early_vesper else "cantina_intro_1",
						"telemetry": "VESPER IV  //  OUTSKIRTS RESISTANCE SAFEHOUSE" if early_vesper else "MSV STARFALL  //  CREW LOUNGE & CONTRACT BOARD",
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "Welcome to the Vesper hideout, Hoss! Grab a bounty off the Job Board or hit Deploy so I can start turnin' Directorate boys into red mist!" if early_vesper else "Jukebox is thumpin', whiskey's burnin', and the meanest cutthroats on the Rim are lined up at my table ready to stack bodies for cash!",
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
						"kind": "story_lab_aster",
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
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "%s just slammed into Bay 07, locked, loaded, and mean as hell! Give the word on the Contract Post and let 'em loose!" % m_name,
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
		"arc_1_vesper", "saloon_old_times":
			return {
				"id": id,
				"title": "ACT I  ·  OLD TIMES",
				"voice_cue": "old_times_1",
				"planet": HubData.mission_meta(1).planet,
				"shots": [
					{
						"kind": "story_oldtimes_1_enter",
						"duration": 6.4,
						"voice_cue": "old_times_1",
						"sfx_cues": [[0.25, "silo_gate"], [1.85, "siege_mobilize"]],
						"telemetry": "VESPER OUTPOST SALOON  ·  REUNION",
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "Well, butter my butt and call me a biscuit! Look who's still kickin' up dust on Vesper Four! Damn good to see ya, Vale—been nine long years in a cage without killin' nobody fun!",
					},
					{
						"kind": "story_oldtimes_2_holo",
						"duration": 6.6,
						"voice_cue": "old_times_2",
						"sfx_cues": [[0.20, "beacon_ready"]],
						"telemetry": "WHITE RIDGE ARTIFACT CONTRACT  ·  RELIC HOLO-SCAN",
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "Feast your eyes on this here holo-scan, brother. Some egghead foundation's payin' fat stacks for every Aurelian Relic we rip outta Directorate hands—startin' with a bloodbath at White Ridge!",
					},
					{
						"kind": "story_oldtimes_3_toast",
						"duration": 5.8,
						"voice_cue": "old_times_3",
						"sfx_cues": [[0.45, "vital_restore"], [2.65, "silo_gate"]],
						"telemetry": "MERIDIAN PARTNERSHIP  ·  NEXT DROP: WHITE RIDGE",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Same old Trychus—always walking in with a loaded cannon and a half-crazy contract. Pour yourself a glass. Tomorrow we hit White Ridge.",
					},
				],
			}
		"arc_2_dawn", "escape_vesper_starfall":
			return {
				"id": id,
				"title": "ACT II  ·  ESCAPE FROM DAWN REACH",
				"voice_cue": "escape_dawn_1",
				"planet": HubData.mission_meta(2).planet,
				"shots": [
					{
						"kind": "story_escape_1_overrun",
						"duration": 5.8,
						"voice_cue": "escape_dawn_1",
						"sfx_cues": [[0.35, "howitzer_fire"], [1.65, "siege_mobilize"]],
						"telemetry": "DAWN REACH PERIMETER  ·  GNARL BROOD OVERRUN",
						"speaker": "PILOT SABLE",
						"portrait": "sable",
						"line": "Hold on! Gnarl Brood swarms just tore through the outer perimeter! All squads on the Rampart—we are lifting off right now!",
					},
					{
						"kind": "story_escape_2_starfall_warp",
						"duration": 6.0,
						"voice_cue": "escape_dawn_2",
						"sfx_cues": [[0.14, "archon_warp"], [1.75, "howitzer_fire"]],
						"telemetry": "UPPER ATMOSPHERE  ·  MSV STARFALL FTL INTERCEPT",
						"speaker": "STARFALL HELM",
						"portrait": "",
						"line": "MSV Starfall dropping out of FTL! Point-defense batteries locked on pursuing Needlewings—clearing an approach corridor for you, Captain!",
					},
					{
						"kind": "story_escape_3_bay_dock",
						"duration": 5.2,
						"voice_cue": "escape_dawn_3",
						"sfx_cues": [[1.45, "siege_transform"], [2.45, "arc_welder"]],
						"telemetry": "MSV STARFALL  ·  ORDNANCE BAY 07 RECOVERY",
						"speaker": "QUARTERMASTER VANE",
						"portrait": "",
						"line": "Touchdown confirmed in Bay 07! Seal the main hangar blast doors—welcome back aboard the Starfall, boss!",
					},
					{
						"kind": "story_escape_4_bridge_map",
						"duration": 6.2,
						"voice_cue": "escape_dawn_4",
						"sfx_cues": [[0.30, "beacon_ready"]],
						"telemetry": "COMMAND BRIDGE  ·  FOUR CAMPAIGN ARCS UNLOCKED",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Good save, Sable. Put the sector star map on deck. Distress calls, relic leads, and Directorate convoys are lighting up the whole Rim—the real war starts now.",
					},
				],
			}
		"dilemma_haven":
			return {
				"id": "dilemma_haven",
				"title": "DECISION I  ·  THE HAVEN DILEMMA",
				"voice_cue": "dilemma_haven_1",
				"planet": HubData.mission_meta(7).planet,
				"shots": [
					{
						"kind": "story_haven_dil_1_selene",
						"duration": 6.8,
						"voice_cue": "dilemma_haven_1",
						"sfx_cues": [[0.15, "phase_burst"]],
						"telemetry": "CONCORD FLEET HAIL  ·  PURIFIER PROTOCOL",
						"speaker": "HIGH EXECUTOR SELENE",
						"portrait": "",
						"line": "Captain Vale, I am High Executor Selene of the Aurelian Concord. Your refugee colony at Haven carries latent Gnarl spores. Stand clear while our Purifier warship cleanses the surface in fire.",
					},
					{
						"kind": "story_haven_dil_2_lira",
						"duration": 6.8,
						"voice_cue": "dilemma_haven_2",
						"sfx_cues": [[0.20, "radar_ping"]],
						"telemetry": "PLAY DECISION TREE  ·  SANCTUARY SKIES VS. CINDER HAVEN",
						"speaker": "DR. LIRA",
						"portrait": "aster",
						"line": "No! Vale, those are innocent families down there, not monsters! I am hours away from a cure—if you shatter Selene's shield links, we can save everyone! The choice is yours!",
					},
				],
			}
		"arc_3_sanctuary", "outcome_haven_saved":
			return {
				"id": id,
				"title": "HAVEN SAVED  ·  A GOOD MAN",
				"voice_cue": "haven_saved_1",
				"planet": HubData.mission_meta(7).planet,
				"shots": [
					{
						"kind": "story_haven_save_1_orbit",
						"duration": 6.0,
						"voice_cue": "haven_saved_1",
						"sfx_cues": [[0.25, "beacon_ready"]],
						"telemetry": "SANCTUARY ORBIT  ·  CONCORD FLEET WITHDRAWS",
						"speaker": "HIGH EXECUTOR SELENE",
						"portrait": "",
						"line": "Your interceptors fought with rare valor, Captain Vale. You stake your honor on Dr. Lira's cure—our fleet will withdraw and respect your vigil.",
					},
					{
						"kind": "story_haven_save_2_farewell",
						"duration": 6.0,
						"voice_cue": "haven_saved_2",
						"sfx_cues": [[0.35, "vital_restore"]],
						"telemetry": "BAY 07 DEPARTURE  ·  HAVEN COLONIES CURED",
						"speaker": "DR. LIRA",
						"portrait": "aster",
						"line": "The antiserum worked, Vale! Every settlement on Haven is clear! Our people will never forget what you risked for us today.",
					},
				],
			}
		"outcome_haven_infested":
			return {
				"id": "outcome_haven_infested",
				"title": "HAVEN'S FALL  ·  INFESTED",
				"voice_cue": "haven_infested_1",
				"planet": HubData.mission_meta(4).planet,
				"shots": [
					{
						"kind": "story_haven_fall_1_klaxon",
						"duration": 6.2,
						"voice_cue": "haven_infested_1",
						"sfx_cues": [[0.15, "radar_ping"], [1.45, "silo_gate"]],
						"telemetry": "LAB 01 BIOHAZARD LOCKDOWN  ·  CONTAINMENT BREACH",
						"speaker": "DR. ASTER",
						"portrait": "aster",
						"line": "Captain, seal Lab 01! Dr. Lira locked herself inside containment when the Haven purge began—bioscans show the spore virus was already in her bloodstream!",
					},
					{
						"kind": "story_haven_fall_2_tragedy",
						"duration": 6.2,
						"voice_cue": "haven_infested_2",
						"sfx_cues": [[3.65, "shade_snipe_fire"]],
						"telemetry": "QUARANTINE CHAMBER  ·  SOLEMN FAREWELL",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Easy, Lira... I'm right here. Damn this war, and damn the Brood for what it took from Haven. Rest easy, Doc.",
					},
				],
			}
		"dilemma_covert":
			return {
				"id": "dilemma_covert",
				"title": "DECISION II  ·  GHOST VS. SPECTER",
				"voice_cue": "dilemma_covert_1",
				"planet": HubData.mission_meta(9).planet,
				"shots": [
					{
						"kind": "story_cov_dil_1_kael",
						"duration": 6.4,
						"voice_cue": "dilemma_covert_1",
						"sfx_cues": [[0.35, "surge_activate"]],
						"telemetry": "DECK 04 SHADOW BOOTH  ·  BLACKGATE PRISON PITCH",
						"speaker": "WARDEN KAEL",
						"portrait": "",
						"line": "Time to settle an old score, Captain. Help me crack open Blackgate Prison—we free hundreds of political prisoners, and my Aether-trained Specters fight under your banner.",
					},
					{
						"kind": "story_cov_dil_2_voss",
						"duration": 6.8,
						"voice_cue": "dilemma_covert_2",
						"sfx_cues": [[0.18, "phase_burst"]],
						"telemetry": "PLAY DECISION TREE  ·  GLASS KNIFE VS. BLACKGATE BREAKOUT",
						"speaker": "SHADE AGENT VOSS",
						"portrait": "",
						"line": "Don't trust him, Vale. Shade Agent Voss on encrypted link—Kael's Specters are unstable psionic killers fueled by raw Aether gas. Help me dismantle his facilities before they turn on your crew.",
					},
				],
			}
		"outcome_covert_voss":
			return {
				"id": "outcome_covert_voss",
				"title": "COVERT RESOLUTION  ·  PHANTOM STRIKE",
				"voice_cue": "covert_voss_1",
				"planet": HubData.mission_meta(9).planet,
				"shots": [
					{
						"kind": "story_cov_voss_1_lunge",
						"duration": 5.6,
						"voice_cue": "covert_voss_1",
						"sfx_cues": [[0.30, "archon_warp"]],
						"telemetry": "DECK 04 AMBUSH  ·  PSIONIC BACKLASH",
						"speaker": "WARDEN KAEL",
						"portrait": "",
						"line": "You sold out your own kind to a Directorate assassin, Vale! Let's see how your hull holds up against real psionic fury!",
					},
					{
						"kind": "story_cov_voss_2_strike",
						"duration": 5.8,
						"voice_cue": "covert_voss_2",
						"sfx_cues": [[0.20, "phase_burst"], [1.15, "shade_snipe_fire"]],
						"telemetry": "SHADE CORPS ALLIANCE  ·  TARGET NEUTRALIZED",
						"speaker": "SHADE AGENT VOSS",
						"portrait": "",
						"line": "Target neutralized, Captain. Kael won't be troubling the Starfall again—and my Shade Agents are permanently at your disposal.",
					},
				],
			}
		"outcome_covert_blackgate":
			return {
				"id": "outcome_covert_blackgate",
				"title": "BLACKGATE LIBERATED  ·  A BETTER TOMORROW",
				"voice_cue": "covert_blackgate_1",
				"planet": HubData.mission_meta(9).planet,
				"shots": [
					{
						"kind": "story_cov_free_1_gates",
						"duration": 6.2,
						"voice_cue": "covert_blackgate_1",
						"sfx_cues": [[0.25, "beacon_ready"]],
						"telemetry": "BLACKGATE PENITENTIARY  ·  CELL BLOCKS OPENED",
						"speaker": "PILOT SABLE",
						"portrait": "sable",
						"line": "Look at the FRN feed, Captain! Poets, scientists, and colonial dissidents walking free out of Blackgate for the first time in a decade! The whole sector is cheering!",
					},
					{
						"kind": "story_cov_free_2_oath",
						"duration": 5.8,
						"voice_cue": "covert_blackgate_2",
						"sfx_cues": [[0.35, "silo_gate"]],
						"telemetry": "MSV STARFALL BRIDGE  ·  SPECTER PACT",
						"speaker": "WARDEN KAEL",
						"portrait": "",
						"line": "You kept your word when nobody else would, brother. Every Specter walking out of those cells owes their breath to the Meridian Guard.",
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
						"kind": "story_neral_vision_apocalypse",
						"duration": 6.4,
						"voice_cue": "neral_vision_2",
						"sfx_cues": [[0.25, "howitzer_fire"]],
						"telemetry": "MEMORY CRYSTAL FLASH  //  END OF STARS",
						"speaker": "SEER NERAL",
						"portrait": "",
						"line": "Behold the dark future I witnessed among dead stars: if the Brood Matriarch falls before the Relic's true light awakens, a fallen shadow consumes all creation.",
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
		"prophecy_epilogue":
			return {
				"id": "prophecy_epilogue",
				"title": "PROPHECY COMPLETE  ·  ECHOES OF ETERNITY",
				"voice_cue": "prophecy_epilogue_1",
				"planet": HubData.mission_meta(10).planet,
				"shots": [
					{
						"kind": "story_proph_1_stand",
						"duration": 6.4,
						"voice_cue": "prophecy_epilogue_1",
						"sfx_cues": [[0.25, "archon_warp"], [1.85, "howitzer_fire"]],
						"telemetry": "FINAL PROPHECY VISION  ·  LAST LIGHT OF THE CONCORD",
						"speaker": "SEER NERAL",
						"portrait": "",
						"line": "The last Concord archive falls in glorious defiance, yet its final message endures within you, Captain Vale. Assemble the Aurelian Relic—hope must not die.",
					},
					{
						"kind": "story_proph_2_awaken",
						"duration": 5.8,
						"voice_cue": "prophecy_epilogue_2",
						"sfx_cues": [[0.20, "beacon_ready"]],
						"telemetry": "LAB 01 AWAKENING  ·  RELIC DIRECTIVE",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "I saw how everything ends if we fail, Aster. No more detours—we track down every remaining piece of that Relic before Cinderfall.",
					},
				],
			}
		"rebellion_media_blitz":
			return {
				"id": "rebellion_media_blitz",
				"title": "AIRWAVE COUP  ·  TRUTH ON THE AIRWAVES",
				"voice_cue": "media_blitz_1",
				"planet": HubData.mission_meta(8).planet,
				"shots": [
					{
						"kind": "story_blitz_1_studio",
						"duration": 6.2,
						"voice_cue": "media_blitz_1",
						"sfx_cues": [[0.18, "radar_ping"], [1.35, "arc_welder"]],
						"telemetry": "FRN STUDIO 01  ·  PIRATE SIGNAL OVERRIDE",
						"speaker": "ANCHOR KADE VANCE",
						"portrait": "",
						"line": "Wait—our studio teleprompters are being overridden! Security! That's Chancellor Morrow's own classified recording ordering the abandonment of Dawn Reach!",
					},
					{
						"kind": "story_blitz_2_statue",
						"duration": 6.0,
						"voice_cue": "media_blitz_2",
						"sfx_cues": [[0.45, "howitzer_fire"], [2.85, "siege_transform"]],
						"telemetry": "DIRECTORATE CAPITAL  ·  CITIZEN UPRISING",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Every world in the Directorate just heard the truth from Morrow's own mouth. Watch those statues fall, Sable—the capital is waking up.",
					},
				],
			}
		"cantina_bar_fight", "arden_bridge_comm":
			return {
				"id": id,
				"title": "STAGE 6  ·  BAR FIGHT & DANGEROUS GAME",
				"voice_cue": "bar_fight_1",
				"planet": HubData.mission_meta(10).planet,
				"shots": [
					{
						"kind": "story_brawl_1_shout",
						"duration": 6.0,
						"voice_cue": "bar_fight_1",
						"sfx_cues": [[0.35, "silo_gate"]],
						"telemetry": "DECK 04 CANTINA  ·  CREW CONFRONTATION",
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "Have you lost your ever-lovin' mind, Vale?! Shackin' up with Marshal Arden's brasshats and droppin' straight into Cinderfall?! Hell, I love a good slaughter, boy, even when it's ours!",
					},
					{
						"kind": "story_brawl_2_swing",
						"duration": 5.6,
						"voice_cue": "bar_fight_2",
						"sfx_cues": [[1.65, "siege_transform"], [2.25, "arc_welder"]],
						"telemetry": "THE RUST & THRUSTER  ·  CANTINA BRAWL",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Stand down, Trychus! You've had too much rye and you're tearing up my cantina—don't make me unplug that tin suit of yours!",
					},
					{
						"kind": "story_brawl_3_jukebox_zap",
						"duration": 6.0,
						"voice_cue": "bar_fight_3",
						"sfx_cues": [[1.10, "arc_welder"], [1.55, "surge_activate"]],
						"telemetry": "HIGH-VOLTAGE JUKEBOX CONDUIT  ·  SUIT SHORT-CIRCUIT",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Fifty thousand volts off the jukebox main line says brawl's over! Cool off on the deckplates, Corporal—we're finishing what we started.",
					},
					{
						"kind": "story_brawl_4_arden_bridge",
						"duration": 6.0,
						"voice_cue": "bar_fight_4",
						"sfx_cues": [[0.20, "radar_ping"]],
						"telemetry": "MSV STARFALL BRIDGE  ·  CINDERFALL INVASION PACT",
						"speaker": "MARSHAL ARDEN",
						"portrait": "",
						"line": "Your crew certainly has fire, Captain Vale. All five Relic shards are aboard, and my fleet awaits your jump coordinates to Cinderfall.",
					},
				],
			}
		"dilemma_cinderfall":
			return {
				"id": "dilemma_cinderfall",
				"title": "DECISION III  ·  GATES OF HELL",
				"voice_cue": "dilemma_cinder_1",
				"planet": HubData.mission_meta(5).planet,
				"shots": [
					{
						"kind": "story_cinder_dil_1_beachhead",
						"duration": 6.2,
						"voice_cue": "dilemma_cinder_1",
						"sfx_cues": [[0.35, "howitzer_fire"]],
						"telemetry": "CINDERFALL FORWARD TRENCH CAMP  ·  WAR COUNCIL",
						"speaker": "MARSHAL ARDEN",
						"portrait": "",
						"line": "We hold the volcanic beachhead, Vale, but the Brood will crush the Relic before it reaches full charge unless we cripple one of their main assault vectors today.",
					},
					{
						"kind": "story_cinder_dil_2_vectors",
						"duration": 6.8,
						"voice_cue": "dilemma_cinder_2",
						"sfx_cues": [[0.20, "beacon_ready"]],
						"telemetry": "PLAY DECISION TREE  ·  INTO THE DEEP VS. SKYBREAKER",
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "Two ways to butcher these bugs, Hoss! Take my boys Into the Deep and drown 'em boilin' alive in magma, or run Skybreaker and rain flaming meat from the clouds! Pick your poison!",
					},
				],
			}
		"outcome_cinderfall_tunnels":
			return {
				"id": "outcome_cinderfall_tunnels",
				"title": "BELLY OF THE BEAST  ·  FIRE IN THE BELLY",
				"voice_cue": "cinder_tunnels_1",
				"planet": HubData.mission_meta(5).planet,
				"shots": [
					{
						"kind": "story_cinder_out_tunnels",
						"duration": 6.6,
						"voice_cue": "cinder_tunnels_1",
						"sfx_cues": [[0.25, "howitzer_fire"], [1.45, "siege_mobilize"]],
						"telemetry": "SUBTERRANEAN MAGMA FLOOD  ·  BROOD TUNNELS NEUTRALIZED",
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "Seismic charges popped—punch it, darlin'! Woo-wee, listen to 'em sizzle! Half the planet's magma just cooked every creepy-crawly bastard under Cinderfall!",
					},
				],
			}
		"outcome_cinderfall_sky":
			return {
				"id": "outcome_cinderfall_sky",
				"title": "SKYBREAKER  ·  SHATTERED SKIES",
				"voice_cue": "cinder_sky_1",
				"planet": HubData.mission_meta(5).planet,
				"shots": [
					{
						"kind": "story_cinder_out_sky",
						"duration": 6.6,
						"voice_cue": "cinder_sky_1",
						"sfx_cues": [[0.25, "howitzer_fire"], [1.65, "arc_welder"]],
						"telemetry": "UPPER ATMOSPHERE  ·  BROOD SKY PLATFORMS DESTROYED",
						"speaker": "PILOT SABLE",
						"portrait": "sable",
						"line": "Reactor cores critical—pulling clear! All four orbital platforms are burning up through the clouds, taking the Brood's heavy leviathans straight down with them!",
					},
				],
			}
		"finale_fire_and_fury":
			return {
				"id": "finale_fire_and_fury",
				"title": "OPERATION 29  ·  FIRE AND FURY",
				"voice_cue": "fire_fury_1",
				"planet": HubData.mission_meta(5).planet,
				"shots": [
					{
						"kind": "story_fury_1_dogtags",
						"duration": 5.8,
						"voice_cue": "fire_fury_1",
						"sfx_cues": [[0.25, "beacon_ready"]],
						"telemetry": "CINDERFALL RELIC RIDGE  ·  FINAL STAND",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Look around you! Half of us started this war as outlaws, refugees, and Directorate enemies—yet here we stand together at the edge of hell!",
					},
					{
						"kind": "story_fury_2_speech",
						"duration": 6.4,
						"voice_cue": "fire_fury_2",
						"sfx_cues": [[0.35, "silo_gate"]],
						"telemetry": "AURELIAN RELIC CHARGING  ·  HOLD THE LINE",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "Every colony from Vesper Gate to Sanctuary is counting on that Relic behind us! Hold these trenches, cover your brothers and sisters, and give me thirty minutes of fire and fury!",
					},
					{
						"kind": "story_fury_3_charge",
						"duration": 5.6,
						"voice_cue": "fire_fury_3",
						"sfx_cues": [[0.25, "howitzer_fire"], [1.45, "howitzer_fire"]],
						"telemetry": "SWARM CONVERGENCE  ·  ALL BATTERIES OPEN FIRE",
						"speaker": "MARSHAL ARDEN",
						"portrait": "",
						"line": "All batteries, lock onto the crater rim! Swarm signatures breaching the ash cloud—for the free frontier, open fire!",
					},
				],
			}
		"arc_4_victory", "epilogue_showdown":
			return {
				"id": id,
				"title": "FINALE  ·  THE SHOWDOWN & DAWN OVER CINDERFALL",
				"voice_cue": "showdown_end_1",
				"planet": HubData.mission_meta(10).planet,
				"shots": [
					{
						"kind": "story_end_1_nova",
						"duration": 5.8,
						"voice_cue": "showdown_end_1",
						"sfx_cues": [[0.35, "archon_warp"], [1.25, "beacon_ready"]],
						"telemetry": "100% HARMONIC RESONANCE  ·  RELIC NOVA DETONATION",
						"speaker": "DR. ASTER",
						"portrait": "aster",
						"line": "Harmonic charge at one hundred percent! Triggering the Aurelian Relic nova—everyone brace for shockwave!",
					},
					{
						"kind": "story_end_2_standoff",
						"duration": 6.8,
						"voice_cue": "showdown_end_2",
						"sfx_cues": [[2.85, "silo_gate"], [3.65, "shade_snipe_fire"]],
						"telemetry": "CRATER CAVERN  ·  BREAKING MORROW'S DEAL",
						"speaker": "CORPORAL TRYCHUS",
						"portrait": "rook",
						"line": "Chancellor Morrow wired a kill-switch right into my chestplate, boss... one squeeze on your trigger and this big dumb redneck's free to paint hell red. Funny thing, Vale... they told me freedom had a price.",
					},
					{
						"kind": "story_end_3_sunrise",
						"duration": 6.6,
						"voice_cue": "showdown_end_3",
						"sfx_cues": [[0.35, "vital_restore"]],
						"telemetry": "CINDERFALL SUNRISE  ·  FREE FRONTIER CHARTER",
						"speaker": "CAPTAIN VALE",
						"portrait": "vale",
						"line": "We choose our own fate, Trychus—nobody owns us anymore. Sun's finally breaking through the ash, Sable. Bring the Ramparts down... we're going home.",
					},
				],
			}
	return hub_cutscene("hub_prologue")


# =============================================================================
# PLAY DECISION TREE MODEL & MILESTONE / DILEMMA / OUTCOME ROUTING
# =============================================================================

const DECISION_BRANCHES := [
	{
		"id": "haven",
		"title": "CHOICE I  ·  FATE OF THE HAVEN COLONIES",
		"subtitle": "After Ashfall Quarantine, Concord High Executor Selene moves to glass Haven while Dr. Lira begs for time to finish a cure.",
		"dilemma_cutscene": "dilemma_haven",
		"unlock_mission": "campaign-ashfall",
		"option_a": {
			"choice_key": "sanctuary",
			"mission_id": "campaign-sanctuary-skies",
			"mission_title": "Sanctuary Skies",
			"ally": "Dr. Lira & Dr. Aster",
			"label": "PROTECT THE COLONISTS",
			"portrait": "aster",
			"color": Color("#52eb94"),
			"summary": "Shatter the Concord Purifier's three orbital shield links before it can incinerate the Haven settlements.",
			"consequence": "Unlocks Kestrel Interceptor · Mounts Sanctuary Banner in Cantina · Plays 'A Good Man' 3D Cutscene.",
			"outcome_cutscene": "outcome_haven_saved",
		},
		"option_b": {
			"choice_key": "purge",
			"mission_id": "campaign-cinder-haven",
			"mission_title": "Cinder Haven",
			"ally": "High Executor Selene",
			"label": "PURGE THE INFESTATION",
			"portrait": "vale",
			"color": Color("#ff7c52"),
			"summary": "Enforce Concord containment protocol and burn out the spore-infected settlements yourself before the Brood spreads.",
			"consequence": "+125,000 Credits · Mounts Purification Plaque in Cantina · Plays tragic Lab 01 'Infested' 3D Cutscene.",
			"outcome_cutscene": "outcome_haven_infested",
		},
	},
	{
		"id": "covert",
		"title": "CHOICE II  ·  COVERT ALLEGIANCE",
		"subtitle": "Warden Kael asks to storm Blackgate Prison, while Shade Agent Voss warns his Aether-fueled Specters are unstable killers.",
		"dilemma_cutscene": "dilemma_covert",
		"unlock_mission": "campaign-verdant-pressure",
		"option_a": {
			"choice_key": "voss",
			"mission_id": "campaign-glass-knife",
			"mission_title": "Glass Knife",
			"ally": "Shade Agent Voss",
			"label": "SIDE WITH AGENT VOSS",
			"portrait": "sable",
			"color": Color("#54efff"),
			"summary": "Guide Shade Agent Voss through three Directorate shadow facilities to shut down Kael's rogue Specter weapons program.",
			"consequence": "Spawns Cloaked Shade Gear in Armory · Impales Combat Knife Trophy in Cantina · Plays 'Phantom Strike' 3D Cutscene.",
			"outcome_cutscene": "outcome_covert_voss",
		},
		"option_b": {
			"choice_key": "blackgate",
			"mission_id": "campaign-blackgate",
			"mission_title": "Blackgate Breakout",
			"ally": "Warden Kael",
			"label": "SIDE WITH WARDEN KAEL",
			"portrait": "rook",
			"color": Color("#b876ff"),
			"summary": "Breach Blackgate Penitentiary to free hundreds of political dissidents and bind Kael's Specter brotherhood to your cause.",
			"consequence": "Spawns Psionic Specter Rig in Armory · Mounts Blackgate Sign in Cantina · Plays 'A Better Tomorrow' 3D Cutscene.",
			"outcome_cutscene": "outcome_covert_blackgate",
		},
	},
	{
		"id": "cinderfall",
		"title": "CHOICE III  ·  CINDERFALL ASSAULT VECTOR",
		"subtitle": "Before charging the Aurelian Relic in the finale, you can neutralize either the Brood's subterranean lava worms or their orbital sky fleet.",
		"dilemma_cutscene": "dilemma_cinderfall",
		"unlock_mission": "campaign-cinderfall",
		"option_a": {
			"choice_key": "tunnels",
			"mission_id": "campaign-into-deep",
			"mission_title": "Into the Deep",
			"ally": "Corporal Trychus",
			"label": "FLOOD BROOD TUNNELS",
			"portrait": "rook",
			"color": Color("#ff9848"),
			"summary": "Lead Vale, Trychus, and two specialists underground to arm seismic charges and drown the Brood's subterranean worm network.",
			"consequence": "FINALE MODIFIER: Eliminates subterranean tunnel ambushes in 'The Last Charge' · Plays 'Fire in the Belly' 3D Cutscene.",
			"outcome_cutscene": "outcome_cinderfall_tunnels",
		},
		"option_b": {
			"choice_key": "sky",
			"mission_id": "campaign-skybreaker",
			"mission_title": "Skybreaker",
			"ally": "Marshal Arden & Sable",
			"label": "SHATTER ORBITAL PLATFORMS",
			"portrait": "sable",
			"color": Color("#5ef4ff"),
			"summary": "Destroy four orbital cooling towers above Cinderfall to burn the Brood's heavy air Leviathans out of the upper atmosphere.",
			"consequence": "FINALE MODIFIER: Eliminates heavy Brood air waves in 'The Last Charge' · Plays 'Shattered Skies' 3D Cutscene.",
			"outcome_cutscene": "outcome_cinderfall_sky",
		},
	},
]

const DIRECT_POST_MISSION_CUTSCENE := {
	"campaign-cut-the-signal": "arc_1_vesper",
	"campaign-hold-for-dawn": "arc_2_dawn",
	"campaign-ashfall": "dilemma_haven",
	"campaign-sanctuary-skies": "arc_3_sanctuary",
	"campaign-cinder-haven": "outcome_haven_infested",
	"campaign-verdant-pressure": "dilemma_covert",
	"campaign-glass-knife": "outcome_covert_voss",
	"campaign-blackgate": "outcome_covert_blackgate",
	"campaign-vaultbreaker": "neral_crystal_arrival",
	"campaign-last-light": "prophecy_epilogue",
	"campaign-airwave-coup": "rebellion_media_blitz",
	"campaign-rift-silence": "cantina_bar_fight",
	"campaign-cinderfall": "dilemma_cinderfall",
	"campaign-into-deep": "outcome_cinderfall_tunnels",
	"campaign-skybreaker": "outcome_cinderfall_sky",
	"campaign-last-charge": "arc_4_victory",
}

static func mission_index_by_id(mission_id: String) -> int:
	for i in Campaign.MISSIONS.size():
		if str(Campaign.MISSIONS[i].id) == mission_id:
			return i
	return -1

static func decision_choice(branch_id: String) -> String:
	var cfg := _load_config()
	var saved := str(cfg.get_value("decision_tree", branch_id, ""))
	var completed := Campaign.completed_missions()
	for b_v in DECISION_BRANCHES:
		var b: Dictionary = b_v
		if str(b.id) != branch_id:
			continue
		var a_id := str(b.option_a.mission_id)
		var b_id := str(b.option_b.mission_id)
		if branch_id == "cinderfall" and (a_id in completed or b_id in completed):
			var ft := str(cfg.get_value("ashfall_signal", "final_threat", ""))
			if ft == "air" and a_id in completed:
				return "tunnels"
			if ft == "tunnels" and b_id in completed:
				return "sky"
		if not saved.is_empty():
			return saved
		if a_id in completed and b_id not in completed:
			return str(b.option_a.choice_key)
		if b_id in completed and a_id not in completed:
			return str(b.option_b.choice_key)
		if a_id in completed:
			return str(b.option_a.choice_key)
	return saved

static func set_decision_choice(branch_id: String, choice_key: String) -> void:
	var cfg := _load_config()
	cfg.set_value("decision_tree", branch_id, choice_key)
	cfg.save(Campaign._progress_path())

static func branch_for_mission_id(mission_id: String) -> Dictionary:
	for b_v in DECISION_BRANCHES:
		var b: Dictionary = b_v
		if str(b.option_a.mission_id) == mission_id or str(b.option_b.mission_id) == mission_id:
			return b
	return {}

static func dilemma_branch_for_cutscene(cutscene_id: String) -> String:
	for b_v in DECISION_BRANCHES:
		var b: Dictionary = b_v
		if str(b.dilemma_cutscene) == cutscene_id:
			return str(b.id)
	return ""

static func pending_milestone_cutscene() -> String:
	var completed := Campaign.completed_missions()
	if completed.is_empty():
		return ""
	var cfg := _load_config()
	var last_id := str(cfg.get_value("hub_state", "last_completed_id", ""))
	if last_id.is_empty():
		last_id = str(completed.back())
	if DIRECT_POST_MISSION_CUTSCENE.has(last_id):
		var direct_c := str(DIRECT_POST_MISSION_CUTSCENE[last_id])
		if not has_seen(direct_c):
			return direct_c
	var milestones := [
		["campaign-last-charge", "arc_4_victory"],
		["campaign-skybreaker", "outcome_cinderfall_sky"],
		["campaign-into-deep", "outcome_cinderfall_tunnels"],
		["campaign-cinderfall", "dilemma_cinderfall"],
		["campaign-rift-silence", "cantina_bar_fight"],
		["campaign-airwave-coup", "rebellion_media_blitz"],
		["campaign-last-light", "prophecy_epilogue"],
		["campaign-vaultbreaker", "neral_crystal_arrival"],
		["campaign-blackgate", "outcome_covert_blackgate"],
		["campaign-glass-knife", "outcome_covert_voss"],
		["campaign-cinder-haven", "outcome_haven_infested"],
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
		{"id": "arc_1_vesper", "title": "Act I: Old Times (Saloon Reunion)", "category": "Act I Cutscene", "unlocked": "campaign-cut-the-signal" in completed},
		{"id": "arc_2_dawn", "title": "Act II: Escape from Dawn Reach", "category": "Act II Cutscene", "unlocked": "campaign-hold-for-dawn" in completed},
		{"id": "dilemma_haven", "title": "Choice I Dilemma: Fate of Haven", "category": "Decision Dilemma", "unlocked": "campaign-ashfall" in completed},
		{"id": "arc_3_sanctuary", "title": "Choice I Outcome A: A Good Man (Saved)", "category": "Branch Outcome", "unlocked": "campaign-sanctuary-skies" in completed},
		{"id": "outcome_haven_infested", "title": "Choice I Outcome B: Infested (Purged)", "category": "Branch Outcome", "unlocked": "campaign-cinder-haven" in completed},
		{"id": "dilemma_covert", "title": "Choice II Dilemma: Ghost vs. Specter", "category": "Decision Dilemma", "unlocked": "campaign-verdant-pressure" in completed},
		{"id": "outcome_covert_voss", "title": "Choice II Outcome A: Phantom Strike (Voss)", "category": "Branch Outcome", "unlocked": "campaign-glass-knife" in completed},
		{"id": "outcome_covert_blackgate", "title": "Choice II Outcome B: A Better Tomorrow (Kael)", "category": "Branch Outcome", "unlocked": "campaign-blackgate" in completed},
		{"id": "neral_crystal_arrival", "title": "Prophecy I: Shadow of Prophecy (Neral)", "category": "Prophecy Cutscene", "unlocked": "campaign-vaultbreaker" in completed},
		{"id": "prophecy_epilogue", "title": "Prophecy II: Echoes of Eternity", "category": "Prophecy Cutscene", "unlocked": "campaign-last-light" in completed},
		{"id": "rebellion_media_blitz", "title": "Rebellion: Truth on the Airwaves", "category": "Rebellion Cutscene", "unlocked": "campaign-airwave-coup" in completed},
		{"id": "cantina_bar_fight", "title": "Stage 6: Bar Fight & Dangerous Game", "category": "Flagship Cutscene", "unlocked": completed.size() >= 18 or "campaign-rift-silence" in completed or "campaign-fireline" in completed},
		{"id": "dilemma_cinderfall", "title": "Choice III Dilemma: Gates of Hell", "category": "Decision Dilemma", "unlocked": "campaign-cinderfall" in completed},
		{"id": "outcome_cinderfall_tunnels", "title": "Choice III Outcome A: Fire in the Belly", "category": "Branch Outcome", "unlocked": "campaign-into-deep" in completed},
		{"id": "outcome_cinderfall_sky", "title": "Choice III Outcome B: Shattered Skies", "category": "Branch Outcome", "unlocked": "campaign-skybreaker" in completed},
		{"id": "finale_fire_and_fury", "title": "Finale I: Fire and Fury (Trench Speech)", "category": "Finale Cutscene", "unlocked": "campaign-into-deep" in completed or "campaign-skybreaker" in completed or "campaign-last-charge" in completed},
		{"id": "arc_4_victory", "title": "Finale II: The Showdown & Sunrise", "category": "Finale Cutscene", "unlocked": "campaign-last-charge" in completed},
		{"id": "frn_broadcast", "title": "FRN Live: Sector News Broadcast", "category": "News Cutscene", "unlocked": true},
		{"id": "bridge_vale", "title": "Command Bridge: Strategic Briefing", "category": "Hub Cutscene", "unlocked": true},
		{"id": "armory_intro", "title": "Bay 07: Quartermaster Vane", "category": "Hub Cutscene", "unlocked": true},
		{"id": "cantina_rook", "title": "Cantina: Corporal Trychus", "category": "Hub Cutscene", "unlocked": true},
		{"id": "lab_intro", "title": "Science Deck: Dr. Aster's Lab", "category": "Hub Cutscene", "unlocked": true},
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
