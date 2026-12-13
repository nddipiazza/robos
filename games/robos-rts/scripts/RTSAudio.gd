extends Node

# RTSAudio.gd — Spatial & UI Sound Effects Manager for RobOS RTS: Starfall Command
# Loads 16-bit 22050Hz mono PCM .wav assets directly via FileAccess (no .import dependency)
# and connects to SimEngine combat, melee, ability, production, harvesting, and UI events.

signal sfx_triggered(sfx_key: String, world_pos: Vector2, is_ui: bool)
signal dialogue_spoken(unit_type: String, category: String, line_id: String, text: String)

const DEFAULT_SAMPLE_RATE: int = 22050
const WORLD_VOICE_LIMIT := 6
const WORLD_SOUND_WINDOW_MS := 100
const WORLD_SOUND_BURST := 3
const WORLD_MIX_HEADROOM_DB := -7.0
const UI_PLAYER_POOL_SIZE: int = 4
const MAX_RECENT_SFX: int = 32

const SOUND_FILES: Dictionary = {
	# Ranged Gunfire, Beams & Artillery
	"rifle_fire": "res://assets/audio/sfx/rifle_fire.wav",
	"shade_rifle": "res://assets/audio/sfx/shade_rifle.wav",
	"shade_snipe_lock": "res://assets/audio/sfx/shade_snipe_lock.wav",
	"shade_snipe_fire": "res://assets/audio/sfx/shade_snipe_fire.wav",
	"shade_emp_launch": "res://assets/audio/sfx/shade_emp_launch.wav",
	"shade_emp_burst": "res://assets/audio/sfx/shade_emp_burst.wav",
	"shade_strike_warning": "res://assets/audio/sfx/shade_strike_warning.wav",
	"shade_strike_blast": "res://assets/audio/sfx/shade_strike_blast.wav",
	"workshop_flame": "res://assets/audio/sfx/workshop_flame.wav",
	"sentinel_missile": "res://assets/audio/sfx/sentinel_missile.wav",
	"vortex_missile": "res://assets/audio/sfx/vortex_missile.wav",
	"atlas_airburst": "res://assets/audio/sfx/atlas_airburst.wav",
	"atlas_precision": "res://assets/audio/sfx/atlas_precision.wav",
	"harrier_rockets": "res://assets/audio/sfx/harrier_rockets.wav",
	"sky_airburst": "res://assets/audio/sfx/sky_airburst.wav",
	"sky_defender_cannon": "res://assets/audio/sfx/sky_defender_cannon.wav",
	"bastion_railgun": "res://assets/audio/sfx/bastion_railgun.wav",
	"dreadnought_laser": "res://assets/audio/sfx/dreadnought_laser.wav",
	"fortified_hub_cannon": "res://assets/audio/sfx/fortified_hub_cannon.wav",
	"watchkeeper_jam_launch": "res://assets/audio/sfx/watchkeeper_jam_launch.wav",
	"systems_jammer_impact": "res://assets/audio/sfx/systems_jammer_impact.wav",
	"watchkeeper_armor_launch": "res://assets/audio/sfx/watchkeeper_armor_launch.wav",
	"armor_breaker_impact": "res://assets/audio/sfx/armor_breaker_impact.wav",
	"bastion_deploy": "res://assets/audio/sfx/bastion_deploy.wav",
	"dreadnought_beam": "res://assets/audio/sfx/dreadnought_beam.wav",
	"dreadnought_beam_hit": "res://assets/audio/sfx/dreadnought_beam_hit.wav",
	"dreadnought_jump": "res://assets/audio/sfx/dreadnought_jump.wav",
	"dreadnought_arrival": "res://assets/audio/sfx/dreadnought_arrival.wav",
	"sunseer_pulsar": "res://assets/audio/sfx/sunseer_pulsar.wav",
	"sunseer_revelation": "res://assets/audio/sfx/sunseer_revelation.wav",
	"stasis_seed": "res://assets/audio/sfx/stasis_seed.wav",
	"stasis_ward_detonate": "res://assets/audio/sfx/stasis_ward_detonate.wav",
	"breach_charge": "res://assets/audio/sfx/breach_charge.wav",
	"autocannon_fire": "res://assets/audio/sfx/autocannon_fire.wav",
	"sentry_fire": "res://assets/audio/sfx/sentry_fire.wav",
	"sentry_impact": "res://assets/audio/sfx/sentry_impact.wav",
	"mortar_fire": "res://assets/audio/sfx/mortar_fire.wav",
	"acid_spit": "res://assets/audio/sfx/acid_spit.wav",
	"thorn_volley": "res://assets/audio/sfx/thorn_volley.wav",
	"thorn_impale": "res://assets/audio/sfx/thorn_impale.wav",
	"corrosive_lob": "res://assets/audio/sfx/corrosive_lob.wav",
	"needler_fire": "res://assets/audio/sfx/needler_fire.wav",
	"prism_beam": "res://assets/audio/sfx/prism_beam.wav",
	"crown_lance": "res://assets/audio/sfx/crown_lance.wav",

	# Melee Attack Strikes & Workers
	"claw_slash": "res://assets/audio/sfx/claw_slash.wav",
	"mandible_bite": "res://assets/audio/sfx/mandible_bite.wav",
	"chitin_cleave": "res://assets/audio/sfx/chitin_cleave.wav",
	"bio_melee_hit": "res://assets/audio/sfx/bio_melee_hit.wav",
	"light_blade_strike": "res://assets/audio/sfx/light_blade_strike.wav",
	"arc_welder": "res://assets/audio/sfx/arc_welder.wav",
	"mote_spark": "res://assets/audio/sfx/mote_spark.wav",
	"melee_hit": "res://assets/audio/sfx/melee_hit.wav",

	# Combat Impacts & Shields
	"shield_hit": "res://assets/audio/sfx/shield_hit.wav",
	"explosion_splash": "res://assets/audio/sfx/explosion_splash.wav",
	"thorn_impact": "res://assets/audio/sfx/thorn_impact.wav",
	"acid_splat": "res://assets/audio/sfx/acid_splat.wav",
	"acid_splash": "res://assets/audio/sfx/acid_splash.wav",
	"volatile_burst": "res://assets/audio/sfx/volatile_burst.wav",

	# Unit Abilities & Transforms
	"surge_activate": "res://assets/audio/sfx/surge_activate.wav",
	"charge_activate": "res://assets/audio/sfx/charge_activate.wav",
	"phase_step": "res://assets/audio/sfx/phase_step.wav",
	"phase_barrier": "res://assets/audio/sfx/phase_barrier.wav",
	"lattice_burst": "res://assets/audio/sfx/lattice_burst.wav",
	"ridge_pistols": "res://assets/audio/sfx/ridge_pistols.wav",
	"ridge_charge_throw": "res://assets/audio/sfx/ridge_charge_throw.wav",
	"ridge_charge_impact": "res://assets/audio/sfx/ridge_charge_impact.wav",
	"hatchling_pool_ready": "res://assets/audio/sfx/hatchling_pool_ready.wav",
	"transit_start": "res://assets/audio/sfx/transit_start.wav",
	"transit_ready": "res://assets/audio/sfx/transit_ready.wav",
	"transit_mode_ready": "res://assets/audio/sfx/transit_mode_ready.wav",
	"forge_relay_fire": "res://assets/audio/sfx/forge_relay_fire.wav",
	"bastion_phase_fire": "res://assets/audio/sfx/bastion_phase_fire.wav",
	"bastion_barrier": "res://assets/audio/sfx/bastion_barrier.wav",
	"rift_nova_launch": "res://assets/audio/sfx/rift_nova_launch.wav",
	"rift_nova_blast": "res://assets/audio/sfx/rift_nova_blast.wav",
	"mirage_glaive_fire": "res://assets/audio/sfx/mirage_glaive_fire.wav",
	"mirage_transfer": "res://assets/audio/sfx/mirage_transfer.wav",
	"mirage_arrival": "res://assets/audio/sfx/mirage_arrival.wav",
	"canticle_spark": "res://assets/audio/sfx/canticle_spark.wav",
	"scribe_feedback": "res://assets/audio/sfx/scribe_feedback.wav",
	"canticle_storm": "res://assets/audio/sfx/canticle_storm.wav",
	"duskblade_slash": "res://assets/audio/sfx/duskblade_slash.wav",
	"archon_shockwave": "res://assets/audio/sfx/archon_shockwave.wav",
	"archon_warp": "res://assets/audio/sfx/archon_warp.wav",
	"archon_ready": "res://assets/audio/sfx/archon_ready.wav",
	"rupture_discharge": "res://assets/audio/sfx/rupture_discharge.wav",
	"spine_line": "res://assets/audio/sfx/spine_line.wav",
	"corrosion_spore": "res://assets/audio/sfx/corrosion_spore.wav",
	"corrosion_spray": "res://assets/audio/sfx/corrosion_spray.wav",
	"broodling_launch": "res://assets/audio/sfx/broodling_launch.wav",
	"locust_launch": "res://assets/audio/sfx/locust_launch.wav",
	"rupture_launch": "res://assets/audio/sfx/rupture_launch.wav",
	"rupture_impact": "res://assets/audio/sfx/rupture_impact.wav",
	"bile_warren_ready": "res://assets/audio/sfx/bile_warren_ready.wav",
	"power_field_anchor": "res://assets/audio/sfx/power_field_anchor.wav",
	"power_field_fold": "res://assets/audio/sfx/power_field_fold.wav",
	"siege_transform": "res://assets/audio/sfx/siege_transform.wav",
	"siege_mobilize": "res://assets/audio/sfx/siege_mobilize.wav",
	"silo_gate": "res://assets/audio/sfx/silo_gate.wav",
	"vital_restore": "res://assets/audio/sfx/vital_restore.wav",
	"aegis_restore": "res://assets/audio/sfx/aegis_restore.wav",
	"brood_inject": "res://assets/audio/sfx/brood_inject.wav",
	"brood_larva_ready": "res://assets/audio/sfx/brood_larva_ready.wav",
	"brood_egg_morph": "res://assets/audio/sfx/brood_egg_morph.wav",
	"brood_egg_hatch": "res://assets/audio/sfx/brood_egg_hatch.wav",
	"burrow_shift": "res://assets/audio/sfx/burrow_shift.wav",

	# Destruction & Unit Deaths
	"unit_death_human": "res://assets/audio/sfx/unit_death_human.wav",
	"unit_death_monster": "res://assets/audio/sfx/unit_death_monster.wav",
	"unit_death_alien": "res://assets/audio/sfx/unit_death_alien.wav",
	"structure_destroyed": "res://assets/audio/sfx/structure_destroyed.wav",

	# Economy, Production & Tactical UI
	"harvest_hit": "res://assets/audio/sfx/harvest_hit.wav",
	"structure_complete": "res://assets/audio/sfx/structure_complete.wav",
	"unit_ready": "res://assets/audio/sfx/unit_ready.wav",
	"ui_select": "res://assets/audio/sfx/ui_select.wav",
	"ui_command_move": "res://assets/audio/sfx/ui_command_move.wav",
	"ui_command_attack": "res://assets/audio/sfx/ui_command_attack.wav",
	"ui_build_place": "res://assets/audio/sfx/ui_build_place.wav",
	"ui_error": "res://assets/audio/sfx/ui_error.wav",
	"alert_under_attack": "res://assets/audio/sfx/alert_under_attack.wav",
	"alert_supply_required": "res://assets/audio/sfx/alert_supply_required.wav",
	"coop_wave_warning": "res://assets/audio/sfx/coop_wave_warning.wav",
	"coop_wave_incoming": "res://assets/audio/sfx/coop_wave_incoming.wav",
	"coop_drop_alert": "res://assets/audio/sfx/coop_drop_alert.wav",
	"coop_boss_horn": "res://assets/audio/sfx/coop_boss_horn.wav",
	"coop_objective_clear": "res://assets/audio/sfx/coop_objective_clear.wav",
	"match_victory": "res://assets/audio/sfx/match_victory.wav",
	"match_defeat": "res://assets/audio/sfx/match_defeat.wav",
	"mission_end": "res://assets/audio/sfx/mission_end.wav"
}

const SOUND_ALIASES: Dictionary = {
	"gunfire": "rifle_fire",
	"melee_attack": "claw_slash",
	"melee_strike": "melee_hit",
	"surge_inject": "surge_activate",
	"howitzer_fire": "mortar_fire"
}

const SOUND_VARIANTS: Dictionary = {
	"acid_spit": ["res://assets/audio/sfx/acid_spit.wav", "res://assets/audio/sfx/acid_spit_2.wav", "res://assets/audio/sfx/acid_spit_3.wav"],
	"thorn_volley": ["res://assets/audio/sfx/thorn_volley.wav", "res://assets/audio/sfx/thorn_volley_2.wav", "res://assets/audio/sfx/thorn_volley_3.wav"],
	"corrosive_lob": ["res://assets/audio/sfx/corrosive_lob.wav", "res://assets/audio/sfx/corrosive_lob_2.wav", "res://assets/audio/sfx/corrosive_lob_3.wav"],
	"claw_slash": ["res://assets/audio/sfx/claw_slash.wav", "res://assets/audio/sfx/claw_slash_2.wav", "res://assets/audio/sfx/claw_slash_3.wav"],
	"mandible_bite": ["res://assets/audio/sfx/mandible_bite.wav", "res://assets/audio/sfx/mandible_bite_2.wav", "res://assets/audio/sfx/mandible_bite_3.wav"],
	"chitin_cleave": ["res://assets/audio/sfx/chitin_cleave.wav", "res://assets/audio/sfx/chitin_cleave_2.wav", "res://assets/audio/sfx/chitin_cleave_3.wav"],
	"bio_melee_hit": ["res://assets/audio/sfx/bio_melee_hit.wav", "res://assets/audio/sfx/bio_melee_hit_2.wav", "res://assets/audio/sfx/bio_melee_hit_3.wav"],
	"thorn_impact": ["res://assets/audio/sfx/thorn_impact.wav", "res://assets/audio/sfx/thorn_impact_2.wav", "res://assets/audio/sfx/thorn_impact_3.wav"],
	"acid_splat": ["res://assets/audio/sfx/acid_splat.wav", "res://assets/audio/sfx/acid_splat_2.wav", "res://assets/audio/sfx/acid_splat_3.wav"],
	"acid_splash": ["res://assets/audio/sfx/acid_splash.wav", "res://assets/audio/sfx/acid_splash_2.wav", "res://assets/audio/sfx/acid_splash_3.wav"]
}

const WEAPON_NAME_TO_SFX: Dictionary = {
	"Arc Welder": "arc_welder",
	"Burst Rifle": "rifle_fire",
	"Breach Charge": "breach_charge",
	"Mobile Autocannon": "autocannon_fire",
	"Sentry Coilgun": "sentry_fire",
	"Longbow Missile": "sentry_fire",
	"Longbow Missiles": "sentry_fire",
	"155mm Siege Mortar": "mortar_fire",
	"Mandibles": "mandible_bite",
	"Razor Claws": "claw_slash",
	"Needle Claws": "claw_slash",
	"Claws": "claw_slash",
	"Plate Splitter": "chitin_cleave",
	"Chitin Blades": "chitin_cleave",
	"Caustic Spit": "acid_spit",
	"Locust Acid Spit": "acid_spit",
	"Airborne Acid": "acid_spit",
	"Needle Volley": "thorn_volley",
	"Venom Needles": "thorn_volley",
	"Brood Talons": "thorn_volley",
	"Caustic Spines": "thorn_volley",
	"Impaling Thorn": "thorn_impale",
	"Corrosive Lob": "corrosive_lob",
	"Caustic Discharge": "rupture_discharge",
	"Spine Line": "spine_line",
	"Parasitic Spore": "corrosion_spore",
	"Broodling Strike": "broodling_launch",
	"Volatile Burst": "volatile_burst",
	"Mote Spark": "mote_spark",
	"Light Blades": "light_blade_strike",
	"Lattice Needlers": "needler_fire",
	"Prism Beams": "prism_beam",
	"Psionic Wing-Claws": "chitin_cleave",
	"Psionic Energy Blast": "archon_shockwave",
	"Kinetic Blast": "crown_lance",
	"Fury Lightning": "archon_shockwave"
}

const WEAPON_NAME_TO_IMPACT_SFX: Dictionary = {
	"Mandibles": "bio_melee_hit",
	"Razor Claws": "bio_melee_hit",
	"Needle Claws": "bio_melee_hit",
	"Claws": "bio_melee_hit",
	"Plate Splitter": "bio_melee_hit",
	"Chitin Blades": "bio_melee_hit",
	"Impaling Thorn": "bio_melee_hit",
	"Broodling Strike": "bio_melee_hit",
	"Caustic Spit": "acid_splat",
	"Locust Acid Spit": "acid_splat",
	"Airborne Acid": "acid_splat",
	"Venom Needles": "acid_splat",
	"Caustic Spines": "acid_splat",
	"Caustic Discharge": "acid_splat",
	"Parasitic Spore": "acid_splat",
	"Needle Volley": "thorn_impact",
	"Brood Talons": "thorn_impact",
	"Spine Line": "thorn_impact",
	"Corrosive Lob": "acid_splash",
	"Volatile Burst": "acid_splash",
	"Fungal Grasp": "",
	"Chain Reaction": ""
}

const MELEE_WEAPONS: Dictionary = {
	"Arc Welder": true,
	"Mandibles": true,
	"Razor Claws": true,
	"Needle Claws": true,
	"Claws": true,
	"Plate Splitter": true,
	"Chitin Blades": true,
	"Mote Spark": true,
	"Light Blades": true
}

const SOUND_VOLUME_OFFSET_DB: Dictionary = {
	"rifle_fire": -2.0,
	"breach_charge": -1.0,
	"autocannon_fire": -1.5,
	"mortar_fire": -3.0,
	"acid_spit": -1.5,
	"thorn_volley": -1.5,
	"thorn_impale": -1.0,
	"corrosive_lob": -1.0,
	"rupture_discharge": -1.5,
	"rupture_launch": -1.0,
	"rupture_impact": 0.5,
	"spine_line": -1.0,
	"corrosion_spore": -1.5,
	"corrosion_spray": -1.5,
	"broodling_launch": -1.0,
	"locust_launch": -1.5,
	"needler_fire": -2.0,
	"prism_beam": -0.5,
	"crown_lance": 0.0,
	"claw_slash": -1.5,
	"mandible_bite": -2.0,
	"chitin_cleave": -1.0,
	"bio_melee_hit": -2.0,
	"light_blade_strike": -1.0,
	"arc_welder": -3.5,
	"mote_spark": -3.0,
	"melee_hit": -2.0,
	"shield_hit": -2.5,
	"explosion_splash": 1.0,
	"thorn_impact": -2.0,
	"acid_splat": -1.5,
	"acid_splash": 0.5,
	"volatile_burst": 1.0,
	"brood_inject": -1.5,
	"burrow_shift": -1.5,
	"surge_activate": -1.0,
	"charge_activate": -1.0,
	"phase_step": -0.5,
	"phase_barrier": -1.5,
	"lattice_burst": -0.5,
	"power_field_anchor": -1.5,
	"power_field_fold": -2.0,
	"siege_transform": 1.0,
	"siege_mobilize": 1.0,
	"silo_gate": -1.5,
	"unit_death_human": -1.0,
	"unit_death_monster": -1.0,
	"unit_death_alien": -1.0,
	"structure_destroyed": 2.0,
	"harvest_hit": -16.0,
	"structure_complete": -1.0,
	"unit_ready": -2.0,
	"ui_select": -4.0,
	"ui_command_move": -3.5,
	"ui_command_attack": -2.5,
	"ui_build_place": -2.0,
	"ui_error": -2.0,
	"alert_under_attack": 0.5,
	"alert_supply_required": 1.0,
	"coop_wave_warning": 0.5,
	"coop_wave_incoming": 1.0,
	"coop_drop_alert": 1.0,
	"coop_boss_horn": 1.5,
	"coop_objective_clear": 0.5,
	"match_victory": 1.0,
	"match_defeat": 0.5,
	"mission_end": 1.0
}

const SOUND_MIN_INTERVAL_SEC: Dictionary = {
	"alert_supply_required": 2.0,
	"coop_wave_warning": 0.45,
	"coop_wave_incoming": 0.45,
	"coop_drop_alert": 0.45,
	"coop_boss_horn": 0.60,
	"coop_objective_clear": 0.35,
	"sentry_fire": 0.085,
	"sentry_impact": 0.08,
	"rifle_fire": 0.035,
	"breach_charge": 0.045,
	"autocannon_fire": 0.045,
	"mortar_fire": 0.06,
	"acid_spit": 0.04,
	"thorn_volley": 0.035,
	"thorn_impale": 0.05,
	"corrosive_lob": 0.05,
	"rupture_discharge": 0.045,
	"rupture_launch": 0.055,
	"rupture_impact": 0.055,
	"spine_line": 0.05,
	"corrosion_spore": 0.045,
	"corrosion_spray": 0.06,
	"broodling_launch": 0.055,
	"locust_launch": 0.06,
	"needler_fire": 0.04,
	"prism_beam": 0.055,
	"crown_lance": 0.08,
	"claw_slash": 0.032,
	"mandible_bite": 0.04,
	"chitin_cleave": 0.045,
	"bio_melee_hit": 0.032,
	"light_blade_strike": 0.04,
	"arc_welder": 0.055,
	"mote_spark": 0.055,
	"melee_hit": 0.035,
	"shield_hit": 0.04,
	"explosion_splash": 0.055,
	"thorn_impact": 0.035,
	"acid_splat": 0.038,
	"acid_splash": 0.05,
	"volatile_burst": 0.035,
	"harvest_hit": 0.45,
	"ui_select": 0.04,
	"ui_command_move": 0.045,
	"ui_command_attack": 0.045
}

var sound_effects: Dictionary = {}
var sound_streams: Dictionary = {}
var sound_variant_streams: Dictionary = {}
var voice_streams: Dictionary = {}
var voice_texts: Dictionary = {}

var _world_players: Array[AudioStreamPlayer] = []
var _ui_players: Array[AudioStreamPlayer] = []
var _voice_player: AudioStreamPlayer = null
var _recording: AudioEffectRecord
var _recording_gain: AudioEffectAmplify
var _world_player_cursor: int = 0
var _world_sound_window_ms := 0
var _world_sounds_in_window := 0
var _ui_player_cursor: int = 0

var world_3d: Node = null
var local_player_id: int = 1
var muted: bool = false
var volume_percent: int = 100
var cooldown_enabled: bool = true
var force_headless_playback: bool = false

var _last_play_time_sec: Dictionary = {}
var _last_voice_time_sec: float = -999.0
var _last_auto_attack_voice_sec: float = -999.0
var _dialogue_cursors: Dictionary = {}
var _variant_cursors: Dictionary = {}
var _pitch_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _last_weapon_attack_tick: int = -1
var _last_weapon_attack_pos: Vector2 = Vector2.INF
var _last_match_outcome_tick: int = -1
var _last_coop_cue_tick: int = -1
var _last_coop_cue_text: String = ""
var _last_coop_voice_tick: int = -1
var _played_mission_end_campaign: Variant = null

var sfx_counts: Dictionary = {}
var last_played_sfx: String = ""
var recent_sfx: Array[Dictionary] = []
var dialogue_counts: Dictionary = {}
var last_spoken_line_id: String = ""
var last_spoken_text: String = ""
var recent_dialogues: Array[Dictionary] = []

func _ready() -> void:
	var prefs := ConfigFile.new()
	prefs.load(prefs_path())
	volume_percent = clampi(int(prefs.get_value("audio", "sfx_volume", 100)), 0, 100)
	set_bus_percent("SFX", volume_percent)
	_pitch_rng.seed = 9001
	_init_sound_catalog()
	_init_voice_catalog()
	_init_player_pools()
	_connect_sim_signals()

func _init_sound_catalog() -> void:
	sound_effects.clear()
	sound_streams.clear()
	sound_variant_streams.clear()
	for key in SOUND_FILES.keys():
		var path: String = str(SOUND_FILES[key])
		sound_effects[key] = path
		sound_streams[key] = _load_wav_stream(path, key)
	for v_key in SOUND_VARIANTS.keys():
		var list: Array[AudioStreamWAV] = []
		for v_path in SOUND_VARIANTS[v_key]:
			var s := _load_wav_stream(str(v_path), str(v_key))
			if s != null:
				list.append(s)
		if not list.is_empty():
			sound_variant_streams[v_key] = list
	for alias_key in SOUND_ALIASES.keys():
		var target_key: String = str(SOUND_ALIASES[alias_key])
		sound_effects[alias_key] = sound_effects.get(target_key, "")
		if sound_streams.has(target_key):
			sound_streams[alias_key] = sound_streams[target_key]

func _init_voice_catalog() -> void:
	voice_streams.clear()
	voice_texts.clear()
	if RTSData == null:
		return
	for utype in RTSData.units.keys():
		var u_def: Dictionary = RTSData.units[utype]
		_register_dialogues(u_def.get("dialogues", {}))
	for profile in RTSData.named_voice_profiles.values():
		_register_dialogues(profile.get("categories", {}), profile.has("fallback_unit"))

func _register_dialogues(categories: Dictionary, require_recording: bool = false) -> void:
	for lines in categories.values():
		for item in lines:
			var line_id: String = str(item.get("id", "")).strip_edges().to_lower()
			if line_id.is_empty():
				continue
			var wav_path := "res://assets/audio/voice/%s.wav" % line_id
			if require_recording:
				var recording := _parse_riff_wav(FileAccess.get_file_as_bytes(wav_path)) if FileAccess.file_exists(wav_path) else null
				if recording == null or recording.data.is_empty():
					continue
				voice_streams[line_id] = recording
				sound_streams[line_id] = recording
			voice_texts[line_id] = str(item.get("text", ""))
			sound_effects[line_id] = wav_path
			if not voice_streams.has(line_id):
				var stream := _load_wav_stream(wav_path, line_id)
				voice_streams[line_id] = stream
				sound_streams[line_id] = stream

func _init_player_pools() -> void:
	for p in _world_players:
		if is_instance_valid(p):
			p.queue_free()
	for p in _ui_players:
		if is_instance_valid(p):
			p.queue_free()
	if _voice_player != null and is_instance_valid(_voice_player):
		_voice_player.queue_free()
	_world_players.clear()
	_ui_players.clear()

	for i in range(WORLD_VOICE_LIMIT):
		var player := AudioStreamPlayer.new()
		player.name = "WorldSFXPlayer_%d" % i
		player.bus = "SFX"
		add_child(player)
		_world_players.append(player)

	for i in range(UI_PLAYER_POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "UISFXPlayer_%d" % i
		player.bus = "SFX"
		add_child(player)
		_ui_players.append(player)

	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "UnitVoicePlayer"
	_voice_player.bus = "SFX"
	add_child(_voice_player)

func _connect_sim_signals() -> void:
	if SimEngine == null:
		return
	if not SimEngine.weapon_attack.is_connected(_on_weapon_attack):
		SimEngine.weapon_attack.connect(_on_weapon_attack)
	if not SimEngine.projectile_fired.is_connected(_on_projectile_fired):
		SimEngine.projectile_fired.connect(_on_projectile_fired)
	if not SimEngine.ability_triggered.is_connected(_on_ability_triggered):
		SimEngine.ability_triggered.connect(_on_ability_triggered)
	if not SimEngine.unit_phased.is_connected(_on_unit_phased):
		SimEngine.unit_phased.connect(_on_unit_phased)
	if not SimEngine.unit_destroyed.is_connected(_on_unit_destroyed):
		SimEngine.unit_destroyed.connect(_on_unit_destroyed)
	if not SimEngine.resource_gathered.is_connected(_on_resource_gathered):
		SimEngine.resource_gathered.connect(_on_resource_gathered)
	if not SimEngine.unit_production_finished.is_connected(_on_unit_production_finished):
		SimEngine.unit_production_finished.connect(_on_unit_production_finished)
	if not SimEngine.militia_recruited.is_connected(_on_militia_recruited):
		SimEngine.militia_recruited.connect(_on_militia_recruited)
	if not SimEngine.structure_construction_finished.is_connected(_on_structure_construction_finished):
		SimEngine.structure_construction_finished.connect(_on_structure_construction_finished)
	if not SimEngine.notice.is_connected(_on_sim_notice):
		SimEngine.notice.connect(_on_sim_notice)
	if not SimEngine.scenario_loaded.is_connected(_on_scenario_loaded):
		SimEngine.scenario_loaded.connect(_on_scenario_loaded)
	if not SimEngine.mission_ended.is_connected(_on_mission_ended):
		SimEngine.mission_ended.connect(_on_mission_ended)

func can_play_campaign_voice() -> bool:
	return _should_output_audio()

func unit_voice_playing() -> bool:
	return volume_percent > 0 and is_instance_valid(_voice_player) and _voice_player.playing and not _voice_player.stream_paused

func record_mix(action: String) -> Dictionary:
	var path := OS.get_environment("RTS_RECORD_AUDIO_PATH")
	if path.is_empty() or DisplayServer.get_name() == "headless":
		return {"ok": false, "error": "Audio recording is disabled"}
	var master := AudioServer.get_bus_index("Master")
	if action == "start" and _recording == null:
		# Leave headroom in the recording for simultaneous effects.
		_recording_gain = AudioEffectAmplify.new()
		_recording_gain.volume_db = -12.0
		AudioServer.add_bus_effect(master, _recording_gain)
		_recording = AudioEffectRecord.new()
		_recording.format = AudioStreamWAV.FORMAT_16_BITS
		AudioServer.add_bus_effect(master, _recording)
		_recording.set_recording_active(true)
		return {"ok": true}
	if action != "stop" or _recording == null:
		return {"ok": false, "error": "Invalid audio recording operation"}
	_recording.set_recording_active(false)
	var stream := _recording.get_recording()
	for index in range(AudioServer.get_bus_effect_count(master) - 1, -1, -1):
		var effect := AudioServer.get_bus_effect(master, index)
		if effect == _recording or effect == _recording_gain:
			AudioServer.remove_bus_effect(master, index)
	_recording = null
	_recording_gain = null
	if stream == null or stream.get_length() <= 0.0:
		return {"ok": false, "error": "The audio mixer did not produce a recording"}
	var error := stream.save_to_wav(path)
	return {"ok": error == OK, "error": error_string(error), "seconds": stream.get_length()}

func load_campaign_voice(cue_id: String) -> AudioStreamWAV:
	if cue_id.is_empty():
		return null
	var direct_path := "res://assets/audio/campaign/%s.wav" % cue_id
	if FileAccess.file_exists(direct_path):
		return _parse_riff_wav(FileAccess.get_file_as_bytes(direct_path))
	var hub_path := "res://assets/audio/campaign/hub/%s.wav" % cue_id
	if FileAccess.file_exists(hub_path):
		return _parse_riff_wav(FileAccess.get_file_as_bytes(hub_path))
	return null

func _load_wav_stream(path: String, fallback_key: String = "") -> AudioStreamWAV:
	if FileAccess.file_exists(path):
		var raw: PackedByteArray = FileAccess.get_file_as_bytes(path)
		var parsed := _parse_riff_wav(raw)
		if parsed != null and parsed.data.size() > 0:
			return parsed
	if ResourceLoader.exists(path):
		var loaded := ResourceLoader.load(path)
		if loaded is AudioStreamWAV:
			return loaded
	return _build_fallback_stream(fallback_key)

func _parse_riff_wav(raw: PackedByteArray) -> AudioStreamWAV:
	if raw.size() < 44:
		return null
	if raw.slice(0, 4).get_string_from_ascii() != "RIFF":
		return null
	if raw.slice(8, 12).get_string_from_ascii() != "WAVE":
		return null

	var mix_rate: int = DEFAULT_SAMPLE_RATE
	var channels: int = 1
	var bits_per_sample: int = 16
	var pcm_data: PackedByteArray = PackedByteArray()

	var offset: int = 12
	var total_len: int = raw.size()
	while offset + 8 <= total_len:
		var chunk_id: String = raw.slice(offset, offset + 4).get_string_from_ascii()
		var chunk_size: int = raw.decode_u32(offset + 4)
		var data_start: int = offset + 8
		var data_end: int = mini(total_len, data_start + chunk_size)
		if chunk_id == "fmt " and data_end - data_start >= 16:
			channels = max(1, raw.decode_u16(data_start + 2))
			mix_rate = max(8000, raw.decode_u32(data_start + 4))
			bits_per_sample = raw.decode_u16(data_start + 14)
		elif chunk_id == "data" and data_end > data_start:
			pcm_data = raw.slice(data_start, data_end)
			break
		offset = data_start + chunk_size + (chunk_size & 1)

	if pcm_data.is_empty():
		return null

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS if bits_per_sample >= 16 else AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = mix_rate
	stream.stereo = (channels >= 2)
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = pcm_data
	return stream

func _build_fallback_stream(sfx_key: String) -> AudioStreamWAV:
	var sample_count: int = int(DEFAULT_SAMPLE_RATE * 0.12)
	var bytes := PackedByteArray()
	bytes.resize(sample_count * 2)
	var base_freq: float = 440.0 + float(abs(sfx_key.hash()) % 360)
	for i in range(sample_count):
		var t: float = float(i) / float(DEFAULT_SAMPLE_RATE)
		var env: float = exp(-t * 24.0)
		var sample_val: float = sin(TAU * base_freq * t) * env * 0.45
		var s16: int = clampi(int(round(sample_val * 32767.0)), -32768, 32767)
		bytes.encode_s16(i * 2, s16)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = DEFAULT_SAMPLE_RATE
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = bytes
	return stream

func resolve_sfx_key(sfx_key: String) -> String:
	var key := sfx_key.strip_edges().to_lower()
	if SOUND_ALIASES.has(key):
		return str(SOUND_ALIASES[key])
	return key

func has_sfx(sfx_key: String) -> bool:
	var resolved := resolve_sfx_key(sfx_key)
	return sound_streams.has(resolved) and sound_streams[resolved] != null

func get_stream(sfx_key: String) -> AudioStreamWAV:
	var resolved := resolve_sfx_key(sfx_key)
	return sound_streams.get(resolved, null)

func set_volume_percent(pct: int) -> void:
	pct = clampi(pct, 0, 100)
	if pct == volume_percent:
		return
	volume_percent = pct
	set_bus_percent("SFX", pct)
	save_volume("sfx_volume", pct)

func set_bus_percent(bus: String, percent: int) -> void:
	var index := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxi(1, percent) / 100.0))
	AudioServer.set_bus_mute(index, percent == 0)

func save_volume(key: String, percent: int) -> void:
	var path := prefs_path()
	var prefs := ConfigFile.new()
	prefs.load(path)
	prefs.set_value("audio", key, percent)
	prefs.save(path)

func prefs_path() -> String:
	var override := OS.get_environment("RTS_DISPLAY_PREFS")
	return "user://rts-display.cfg" if override.is_empty() else override

func toggle_mute() -> bool:
	muted = not muted
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), muted)
	return muted

func reset_stats() -> void:
	sfx_counts.clear()
	last_played_sfx = ""
	recent_sfx.clear()
	dialogue_counts.clear()
	last_spoken_line_id = ""
	last_spoken_text = ""
	recent_dialogues.clear()
	_last_play_time_sec.clear()
	_dialogue_cursors.clear()
	_variant_cursors.clear()
	_world_sound_window_ms = 0
	_world_sounds_in_window = 0
	_last_voice_time_sec = -999.0
	_last_auto_attack_voice_sec = -999.0
	_last_weapon_attack_tick = -1
	_last_weapon_attack_pos = Vector2.INF
	_last_match_outcome_tick = -1
	_last_coop_cue_tick = -1
	_last_coop_cue_text = ""
	_last_coop_voice_tick = -1
	_dialogue_cursors.erase("matriarch_vaelis:spawn")
	_played_mission_end_campaign = null

func play_character_dialogue(unit: Dictionary, category: String, force: bool = false) -> Dictionary:
	return play_unit_dialogue(_voice_profile_for(unit), category, force)

func _voice_profile_for(unit: Dictionary) -> String:
	return str(unit.get("hero_profile", unit.get("voice_profile", unit.get("unit_type", ""))))

func play_unit_dialogue(unit_type: String, category: String, force: bool = false) -> Dictionary:
	if RTSData == null:
		return {}
	var utype: String = unit_type.to_lower()
	var cat: String = category.to_lower()
	var lines: Array = RTSData.get_unit_dialogues(utype, cat)
	var fallback_unit: String = RTSData.named_voice_profiles.get(utype, {}).get("fallback_unit", "")
	if not fallback_unit.is_empty():
		lines = lines.filter(func(item): return voice_streams.has(item.id))
		if lines.is_empty():
			utype = fallback_unit
			lines = RTSData.get_unit_dialogues(utype, cat)
	if lines.is_empty():
		return {}

	var now_sec: float = float(Time.get_ticks_msec()) * 0.001
	if cooldown_enabled and not force and (now_sec - _last_voice_time_sec < 0.22):
		return {}

	var cursor_key: String = "%s:%s" % [utype, cat]
	var idx: int = int(_dialogue_cursors.get(cursor_key, 0)) % lines.size()
	_dialogue_cursors[cursor_key] = (idx + 1) % lines.size()

	var item: Dictionary = lines[idx]
	var line_id: String = str(item.get("id", "")).strip_edges().to_lower()
	var text: String = str(item.get("text", ""))
	if line_id == "" or not voice_streams.has(line_id):
		return {}

	_last_voice_time_sec = now_sec
	sfx_counts[line_id] = int(sfx_counts.get(line_id, 0)) + 1
	dialogue_counts[line_id] = int(dialogue_counts.get(line_id, 0)) + 1
	dialogue_counts[cursor_key] = int(dialogue_counts.get(cursor_key, 0)) + 1
	last_played_sfx = line_id
	last_spoken_line_id = line_id
	last_spoken_text = text

	var entry := {
		"unit_type": utype,
		"category": cat,
		"id": line_id,
		"text": text,
		"tick": SimEngine.tick if SimEngine != null else 0
	}
	recent_dialogues.append(entry)
	if recent_dialogues.size() > MAX_RECENT_SFX:
		recent_dialogues.pop_front()

	emit_signal("dialogue_spoken", utype, cat, line_id, text)

	if _should_output_audio() and _voice_player != null:
		var stream: AudioStreamWAV = voice_streams[line_id]
		if stream != null:
			_voice_player.stop()
			_voice_player.stream = stream
			_voice_player.volume_db = 1.5
			_voice_player.pitch_scale = 1.0
			_voice_player.play()

	return entry

func play_ui(sfx_key: String, volume_offset_db: float = 0.0, pitch_scale: float = 1.0) -> bool:
	var resolved := resolve_sfx_key(sfx_key)
	if not sound_streams.has(resolved):
		return false
	if not _check_and_stamp_cooldown(resolved):
		return false

	_record_sfx_trigger(resolved, Vector2.ZERO, true)

	if not _should_output_audio():
		return true

	var stream: AudioStreamWAV = sound_streams[resolved]
	if stream == null or _ui_players.is_empty():
		return false

	var base_db: float = float(SOUND_VOLUME_OFFSET_DB.get(resolved, 0.0))
	var final_db: float = clampf(base_db + volume_offset_db, -60.0, 6.0)
	var player := _acquire_ui_player()
	player.stream = stream
	player.volume_db = final_db
	player.pitch_scale = clampf(pitch_scale, 0.5, 2.0)
	player.play()
	return true

func play_mission_end() -> bool:
	var active_campaign: Variant = SimEngine.campaign if SimEngine != null else null
	if active_campaign != null and _played_mission_end_campaign == active_campaign:
		return false
	_played_mission_end_campaign = active_campaign
	return play_ui("mission_end")

func _pick_world_stream(resolved_key: String) -> AudioStreamWAV:
	if sound_variant_streams.has(resolved_key):
		var variants: Array = sound_variant_streams[resolved_key]
		if variants.size() > 1:
			var prev: int = int(_variant_cursors.get(resolved_key, -1))
			var step: int = _pitch_rng.randi_range(1, variants.size() - 1)
			var next_idx: int = (prev + step) % variants.size() if prev >= 0 else 0
			_variant_cursors[resolved_key] = next_idx
			return variants[next_idx]
	return sound_streams.get(resolved_key, null)

func play_at(sfx_key: String, world_pos: Vector2, volume_offset_db: float = 0.0, pitch_jitter: float = 0.05) -> bool:
	if not SimEngine.can_see_position(local_player_id, world_pos):
		return false
	var resolved := resolve_sfx_key(sfx_key)
	if not sound_streams.has(resolved):
		return false

	var spatial_db: float = _compute_spatial_db(world_pos)
	if spatial_db <= -79.0:
		return false

	if not _check_and_stamp_cooldown(resolved):
		return false

	if not _should_output_audio():
		_record_sfx_trigger(resolved, world_pos, false)
		return true

	var stream: AudioStreamWAV = _pick_world_stream(resolved)
	if stream == null or _world_players.is_empty():
		return false
	var now := Time.get_ticks_msec()
	if now >= _world_sound_window_ms:
		_world_sound_window_ms = now + WORLD_SOUND_WINDOW_MS
		_world_sounds_in_window = 0
	if _world_sounds_in_window >= WORLD_SOUND_BURST:
		return false
	var player := _acquire_world_player()
	if player == null:
		return false
	_world_sounds_in_window += 1
	_record_sfx_trigger(resolved, world_pos, false)

	var base_db: float = float(SOUND_VOLUME_OFFSET_DB.get(resolved, 0.0))
	var final_db: float = clampf(base_db + volume_offset_db + spatial_db + WORLD_MIX_HEADROOM_DB, -60.0, 0.0)
	var pitch: float = 1.0
	if pitch_jitter > 0.0:
		pitch = _pitch_rng.randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)

	player.stream = stream
	player.volume_db = final_db
	player.pitch_scale = clampf(pitch, 0.5, 2.0)
	player.play()
	return true

func _should_output_audio() -> bool:
	if muted or volume_percent <= 0:
		return false
	if SimEngine != null and SimEngine.rts_mode == "backend" and not force_headless_playback:
		return false
	if DisplayServer.get_name() == "headless" and not force_headless_playback:
		return false
	return true

func _check_and_stamp_cooldown(resolved_key: String) -> bool:
	if not cooldown_enabled:
		return true
	var min_interval: float = float(SOUND_MIN_INTERVAL_SEC.get(resolved_key, 0.025))
	var now_sec: float = float(Time.get_ticks_msec()) * 0.001
	var prev_sec: float = float(_last_play_time_sec.get(resolved_key, -999.0))
	if now_sec - prev_sec < min_interval:
		return false
	_last_play_time_sec[resolved_key] = now_sec
	return true

func _compute_spatial_db(world_pos: Vector2) -> float:
	if world_3d == null or not is_instance_valid(world_3d):
		return 0.0
	if not world_3d.has_method("get_focus"):
		return 0.0
	var focus: Vector2 = world_3d.get_focus()
	var cam_h: float = float(world_3d.get("cam_height")) if world_3d.get("cam_height") != null else 58.0
	var max_audible_dist: float = maxf(68.0, cam_h * 1.35)
	var dist: float = focus.distance_to(world_pos)
	if dist > max_audible_dist:
		return -80.0
	var dist_ratio: float = clampf(dist / max_audible_dist, 0.0, 1.0)
	var dist_atten_db: float = -18.0 * (dist_ratio * dist_ratio)
	var zoom_ratio: float = clampf((cam_h - 45.0) / 180.0, 0.0, 1.0)
	var zoom_atten_db: float = -6.0 * zoom_ratio
	return dist_atten_db + zoom_atten_db

func _record_sfx_trigger(resolved_key: String, world_pos: Vector2, is_ui: bool) -> void:
	sfx_counts[resolved_key] = int(sfx_counts.get(resolved_key, 0)) + 1
	last_played_sfx = resolved_key
	var tick_val: int = SimEngine.tick if SimEngine != null else 0
	recent_sfx.append({
		"sfx": resolved_key,
		"pos": world_pos,
		"ui": is_ui,
		"tick": tick_val
	})
	if recent_sfx.size() > MAX_RECENT_SFX:
		recent_sfx.pop_front()
	emit_signal("sfx_triggered", resolved_key, world_pos, is_ui)

func _acquire_world_player() -> AudioStreamPlayer:
	for i in range(_world_players.size()):
		var idx: int = (_world_player_cursor + i) % _world_players.size()
		var p: AudioStreamPlayer = _world_players[idx]
		if not p.playing:
			_world_player_cursor = (idx + 1) % _world_players.size()
			return p
	return null

func _acquire_ui_player() -> AudioStreamPlayer:
	for i in range(_ui_players.size()):
		var idx: int = (_ui_player_cursor + i) % _ui_players.size()
		var p: AudioStreamPlayer = _ui_players[idx]
		if not p.playing:
			_ui_player_cursor = (idx + 1) % _ui_players.size()
			return p
	var fallback: AudioStreamPlayer = _ui_players[_ui_player_cursor]
	_ui_player_cursor = (_ui_player_cursor + 1) % _ui_players.size()
	return fallback

func get_weapon_sfx(weapon: Dictionary, unit_type: String = "") -> String:
	var explicit_sfx: String = str(weapon.get("sfx", ""))
	if explicit_sfx != "" and has_sfx(explicit_sfx):
		return resolve_sfx_key(explicit_sfx)
	var wpn_name: String = str(weapon.get("name", ""))
	if WEAPON_NAME_TO_SFX.has(wpn_name):
		return str(WEAPON_NAME_TO_SFX[wpn_name])
	if unit_type != "":
		var u_def: Dictionary = RTSData.get_unit_def(unit_type)
		var def_wpn: Dictionary = u_def.get("weapon", {})
		var def_sfx: String = str(def_wpn.get("sfx", ""))
		if def_sfx != "" and has_sfx(def_sfx):
			return resolve_sfx_key(def_sfx)
	var wpn_range: float = float(weapon.get("range", 5.0))
	return "claw_slash" if wpn_range <= 2.5 else "rifle_fire"

func is_melee_weapon(weapon: Dictionary) -> bool:
	var attack_type: String = str(weapon.get("attack_type", ""))
	if attack_type != "":
		return attack_type == "melee"
	var wpn_name: String = str(weapon.get("name", ""))
	if MELEE_WEAPONS.has(wpn_name):
		return true
	return float(weapon.get("range", 5.0)) <= 2.5

# =============================================================================
# SimEngine Signal Handlers
# =============================================================================

func _on_weapon_attack(attacker: Dictionary, target: Dictionary, weapon: Dictionary, hit_shields: bool) -> void:
	var attacker_pos: Vector2 = attacker.get("pos", Vector2.ZERO)
	var target_pos: Vector2 = target.get("pos", attacker_pos)
	var unit_type: String = str(attacker.get("unit_type", ""))

	_last_weapon_attack_tick = SimEngine.tick if SimEngine != null else -1
	_last_weapon_attack_pos = attacker_pos

	if SimEngine.can_see_unit(local_player_id, attacker):
		var launch_db := -5.0 if weapon.has("sentry_flight_ticks") else (-2.0 if weapon.has("firebomb_flight_ticks") else 0.0)
		play_at(get_weapon_sfx(weapon, unit_type), attacker_pos, launch_db, 0.055)
	if weapon.has("sentry_flight_ticks") or weapon.has("firebomb_flight_ticks"):
		return

	if SimEngine.can_see_unit(local_player_id, target):
		var is_monster := str(attacker.get("faction", "")) == RTSData.FACTION_MONSTERS
		var impact_sfx: String = str(weapon.get("impact_sfx", ""))
		if impact_sfx == "":
			var wpn_name: String = str(weapon.get("name", ""))
			if WEAPON_NAME_TO_IMPACT_SFX.has(wpn_name):
				impact_sfx = str(WEAPON_NAME_TO_IMPACT_SFX[wpn_name])
		if impact_sfx != "" and has_sfx(impact_sfx):
			# Keep headroom when the siege report and splash play on the same tick.
			var impact_db := -9.5 if unit_type == "howitzer_emplaced" else -1.5
			play_at(impact_sfx, target_pos, impact_db, 0.05)
		elif is_melee_weapon(weapon):
			if str(weapon.get("sfx", "")) != "volatile_burst":
				play_at("bio_melee_hit" if is_monster else "melee_hit", target_pos, -2.5, 0.06)
		elif float(weapon.get("splash_radius", 0.0)) > 0.0:
			play_at("acid_splash" if is_monster else "explosion_splash", target_pos, -1.5, 0.05)
		if hit_shields or float(target.get("shields", 0.0)) > 0.0:
			play_at("shield_hit", target_pos, -2.0, 0.05)

	var voice_profile := _voice_profile_for(attacker)
	if not attacker.is_structure and int(attacker.get("owner", 0)) == local_player_id and not RTSData.get_unit_dialogues(voice_profile, "attack").is_empty():
		var now_sec: float = float(Time.get_ticks_msec()) * 0.001
		if not cooldown_enabled or (now_sec - _last_auto_attack_voice_sec >= 7.0 and now_sec - _last_voice_time_sec >= 2.5):
			if _compute_spatial_db(attacker_pos) > -79.0:
				_last_auto_attack_voice_sec = now_sec
				play_unit_dialogue(voice_profile, "attack", true)

func _on_projectile_fired(from_pos: Vector2, to_pos: Vector2, weapon_name: String, is_splash: bool, _owner_id: int) -> void:
	if SimEngine != null and _last_weapon_attack_tick == SimEngine.tick and _last_weapon_attack_pos.distance_squared_to(from_pos) < 0.05:
		return
	# Ability projectiles can have their own cue without a matching weapon report.
	var sfx_key: String = str(WEAPON_NAME_TO_SFX.get(weapon_name, ""))
	if not sfx_key.is_empty():
		play_at(sfx_key, from_pos, 0.0, 0.055)
	if WEAPON_NAME_TO_IMPACT_SFX.has(weapon_name):
		var mapped_impact: String = str(WEAPON_NAME_TO_IMPACT_SFX[weapon_name])
		if not mapped_impact.is_empty():
			play_at(mapped_impact, to_pos, -1.5, 0.05)
		return
	if MELEE_WEAPONS.has(weapon_name):
		play_at("melee_hit", to_pos, -2.5, 0.06)
	if is_splash:
		play_at("explosion_splash", to_pos, -1.5, 0.05)

func _on_ability_triggered(unit: Dictionary, ability_id: String, pos: Vector2) -> void:
	var ab_id: String = ability_id.to_lower()
	if ab_id in ["vaelis_spawn", "vaelis_assimilation_drop"]:
		return
	if ab_id == "harrier_strike_impact":
		if SimEngine.can_see_position(local_player_id, pos):
			play_at("explosion_splash", pos, -3.0, 0.05)
		return
	if ab_id == "sentry_missile_impact":
		play_at("sentry_impact", pos, -6.5, 0.04)
		return
	if ab_id == "sanctuary_purification":
		play_at("crown_lance", pos, -2.0)
		return
	if ab_id == "vault_drill_beam":
		if SimEngine.can_see_position(local_player_id, pos):
			play_at("prism_beam", pos, -11.0, 0.025)
		return
	if ab_id == "mutation_nuclear_warning":
		play_at("shade_strike_warning", pos)
		return
	if ab_id in ["mutation_nuclear_impact", "mutation_death_impact"]:
		if SimEngine.can_see_position(local_player_id, pos):
			play_at("shade_strike_blast" if ab_id == "mutation_nuclear_impact" else "explosion_splash", pos)
		return
	if ab_id == "ridge_charge_impact":
		if SimEngine.can_see_position(local_player_id, pos):
			play_at(ab_id, pos, -3.0, 0.05)
		return
	if ab_id == "uprising_throw":
		play_at("ridge_charge_throw", unit.pos, -1.0, 0.05)
		return
	if ab_id in ["firebomb_impact", "uprising_impact"]:
		if SimEngine.can_see_position(local_player_id, pos):
			play_at("explosion_splash", pos, -2.5, 0.06)
		return
	if ab_id == "detonate_sporeburst":
		if unit.owner == local_player_id or SimEngine.can_see_position(local_player_id, pos):
			play_at("volatile_burst", pos, -2.0, 0.05)
		return
	var cue_unit: Dictionary = unit
	if ab_id in ["restore_vitals", "restore_aegis"]:
		cue_unit = SimEngine.units.get(unit.get("support_target_tag", 0), unit)
	var ground_cue := ab_id in ["canticle_storm", "scribe_feedback", "caustic_impact", "fungal_impact", "agent_emp_impact", "agent_strike_impact", "agent_snipe_hit",
		"systems_jammer_impact", "armor_breaker_impact", "dreadnought_beam_hit", "sentinel_impact", "stasis_ward_detonate"]
	var visible := SimEngine.can_see_position(local_player_id, pos) if ground_cue else SimEngine.can_see_unit(local_player_id, cue_unit)
	if not visible:
		return
	var ab_def: Dictionary = RTSData.get_ability_def(ab_id)
	var sfx_key: String = str(ab_def.get("sfx", ""))
	if ab_id in ["mobilize", "mobile_mode"]:
		sfx_key = "siege_mobilize"
	if sfx_key == "":
		match ab_id:
			"agent_snipe_hit":
				sfx_key = "shade_snipe_fire"
			"agent_emp_impact":
				sfx_key = "shade_emp_burst"
			"agent_strike_impact":
				sfx_key = "shade_strike_blast"
			"systems_jammer_impact", "armor_breaker_impact", "dreadnought_beam_hit", "dreadnought_arrival", "stasis_ward_detonate":
				sfx_key = ab_id
			"sentinel_impact":
				sfx_key = "explosion_splash"
			"surge":
				sfx_key = "surge_activate"
			"charge":
				sfx_key = "charge_activate"
			"phase_step":
				sfx_key = "phase_step"
			"energy_recharge":
				sfx_key = "aegis_restore"
			"rift_nova_blast", "mirage_arrival", "archon_warp", "archon_ready":
				sfx_key = ab_id
			"caustic_impact":
				sfx_key = "rupture_impact"
			"fungal_impact":
				sfx_key = "acid_splash"
			"rupture_ready", "ambusher_ready", "seer_ready", "hauler_ready", "siege_flyer_ready":
				sfx_key = "brood_egg_hatch"
			"emplace":
				sfx_key = "siege_transform"
			"mobilize", "mobile_mode":
				sfx_key = "siege_mobilize"
			"retract_silo", "extend_silo":
				sfx_key = "silo_gate"
			"brood_larva_ready", "brood_egg_morph", "brood_egg_hatch", "transit_start", "transit_ready", "transit_mode_ready":
				sfx_key = ab_id
	if sfx_key != "":
		play_at(sfx_key, pos, 0.0, 0.035)
	var can_hear_vaelis_ability: bool = (int(unit.get("owner", 0)) == local_player_id) or (local_player_id == 0 and int(unit.get("owner", 0)) in [1, 2] and _compute_spatial_db(pos) > -79.0)
	if str(unit.get("unit_type", "")) == "matriarch_vaelis" and can_hear_vaelis_ability:
		if ab_id == "vaelis_immobilization_wave":
			play_unit_dialogue("matriarch_vaelis", "vaelis_immobilization_wave", true)
			return
		elif ab_id == "vaelis_assimilation_aura":
			play_unit_dialogue("matriarch_vaelis", "vaelis_assimilation_aura", true)
			return
		elif ab_id in ["vaelis_leaping_strike", "vaelis_psionic_shift", "vaelis_kinetic_blast", "vaelis_crushing_grip"]:
			var now_ab_sec: float = float(Time.get_ticks_msec()) * 0.001
			if not cooldown_enabled or (now_ab_sec - _last_voice_time_sec >= 1.35):
				play_unit_dialogue("matriarch_vaelis", "ability", not cooldown_enabled)
			return
	if unit.get("campaign_agent", false) and unit.owner == local_player_id and ab_id in ["agent_snipe", "agent_emp", "agent_strike"]:
		play_character_dialogue(unit, ab_id)
	if ab_id in ["restore_vitals", "inject_brood", "phase_barrier"] and unit.owner == local_player_id:
		play_unit_dialogue(unit.unit_type, "support")
	elif ab_id in ["systems_jammer", "armor_breaker", "dreadnought_beam"] and unit.owner == local_player_id:
		play_unit_dialogue(unit.unit_type, "attack")
	elif ab_id == "rift_nova_cast" and unit.owner == local_player_id:
		play_unit_dialogue(unit.unit_type, "attack")
	elif ab_id in ["carapace_ready", "sporeburst_ready", "archon_ready", "rupture_ready", "ambusher_ready"] and unit.owner == local_player_id:
		play_unit_dialogue(unit.unit_type, "ready")

func _on_unit_phased(_from_pos: Vector2, to_pos: Vector2, unit_tag: int) -> void:
	var unit: Dictionary = SimEngine.units.get(unit_tag, {})
	if not unit.is_empty() and SimEngine.can_see_unit(local_player_id, unit):
		play_at("phase_step", to_pos, 0.0, 0.035)

func _on_unit_destroyed(dead: Dictionary) -> void:
	if dead.unit_type in ["phase_barrier", "sporeburst"] or not SimEngine.can_see_unit(local_player_id, dead):
		return
	var pos: Vector2 = dead.get("pos", Vector2.ZERO)
	if bool(dead.get("is_structure", false)):
		play_at("structure_destroyed", pos, 0.0, 0.04)
		return
	var faction: String = str(dead.get("faction", RTSData.FACTION_HUMANS))
	match faction:
		RTSData.FACTION_MONSTERS:
			play_at("unit_death_monster", pos, 0.0, 0.05)
		RTSData.FACTION_ALIENS:
			play_at("unit_death_alien", pos, 0.0, 0.05)
		_:
			play_at("unit_death_human", pos, 0.0, 0.05)

func _on_resource_gathered(unit: Dictionary, resource_type: String, pos: Vector2) -> void:
	if int(unit.get("owner", 0)) == local_player_id and resource_type in ["crystal", "crystal_field"]:
		play_at("harvest_hit", pos, -4.0, 0.06)

func _on_unit_production_finished(unit: Dictionary, _structure: Dictionary) -> void:
	if int(unit.get("owner", 0)) == local_player_id:
		play_at("unit_ready", unit.get("pos", Vector2.ZERO), -1.0, 0.03)
		play_unit_dialogue(str(unit.get("unit_type", "")), "ready")

func _on_structure_construction_finished(structure: Dictionary) -> void:
	var owner := int(structure.get("owner", 0))
	var position: Vector2 = structure.pos
	var type: String = structure.unit_type
	if type in ["hatchling_pool", "bile_warren"] and (owner == local_player_id or SimEngine.can_see_position(local_player_id, position)):
		play_at(type + "_ready", position, -2.0, 0.02)
	if owner == local_player_id:
		if type not in ["hatchling_pool", "bile_warren"]:
			play_at("structure_complete", position, 0.0, 0.02)
		var worker: String = RTSData.faction_info.get(structure.faction, {}).get("worker", "")
		play_unit_dialogue(worker, "job_done", true)

func _on_militia_recruited(owner_id: int) -> void:
	if owner_id == local_player_id:
		play_ui("unit_ready")

func _on_sim_notice(owner_id: int, text: String, kind: String) -> void:
	if has_node("/root/RTSReplay") and bool(get_node("/root/RTSReplay").call("is_seeking")):
		return
	var lower_text: String = text.to_lower()
	var cur_tick: int = SimEngine.tick if SimEngine != null else 0
	var matches_listener: bool = (owner_id == 1) if local_player_id == 0 else (owner_id == local_player_id)
	var is_campaign: bool = SimEngine != null and SimEngine.campaign != null
	if not is_campaign:
		if lower_text.find("wins by") != -1:
			if _last_match_outcome_tick == cur_tick:
				return
			_last_match_outcome_tick = cur_tick
			var winner_id: int = int(SimEngine.match_state.get("winner", 0)) if SimEngine != null else 0
			var local_won: bool = (winner_id in [1, 2]) if (SimEngine != null and SimEngine.is_coop()) else (winner_id == local_player_id)
			play_ui("match_victory" if local_won else "match_defeat")
			return
		if matches_listener and (lower_text == "victory" or lower_text == "defeat" or lower_text == "draw" or lower_text.begins_with("defeat —")):
			if _last_match_outcome_tick == cur_tick:
				return
			_last_match_outcome_tick = cur_tick
			play_ui("match_victory" if lower_text == "victory" else "match_defeat")
			return
	if matches_listener and _handle_coop_wave_notice(text, cur_tick):
		return
	if owner_id == local_player_id:
		if text == SimEngine.SUPPLY_REQUIRED_NOTICE:
			play_ui("alert_supply_required")
		elif kind == "error":
			play_ui("ui_error")

func _speak_coop_advisor(category: String, cur_tick: int, high_priority: bool) -> void:
	if not high_priority and _last_coop_voice_tick >= 0 and (cur_tick - _last_coop_voice_tick) >= 0 and (cur_tick - _last_coop_voice_tick) < 160:
		return
	var entry: Dictionary = play_unit_dialogue("sanctuary_advisor", category, true)
	if not entry.is_empty() and high_priority:
		_last_coop_voice_tick = cur_tick

func _handle_coop_wave_notice(text: String, cur_tick: int) -> bool:
	var is_vaelis_spawn: bool = text.begins_with("Brood Matriarch Vaelis has emerged")
	var is_vaelis_revive: bool = (text == "Brood Matriarch Vaelis has revived!")
	var is_wave_warning: bool = text.begins_with("Incoming assault · ")
	var is_wave_spawn: bool = text.begins_with("Wave ") or text.begins_with("Air assault · ")
	var is_boss_only: bool = text.begins_with("Vault Borer detected")
	var is_drop_alert: bool = (
		text.find("Drop pods incoming") != -1
		or text.find("drop transports inbound") != -1
		or text.find("warp-in signatures detected") != -1
	)
	var is_boss_down: bool = (text == "Vault Borer eliminated!")
	var is_rocks_breached: bool = text.find("rocks destroyed — approach open!") != -1
	var is_temple_attack: bool = (text == "The Lantern Temple is under attack!")
	var is_monolith_down: bool = text.begins_with("Rift Monolith shattered")
	var is_monolith_found: bool = (text == "Rift Monolith discovered!" or text == "Rift Monoliths revealed on tactical map!")

	if not (
		is_vaelis_spawn or is_vaelis_revive
		or is_wave_warning or is_wave_spawn or is_boss_only or is_drop_alert
		or is_boss_down or is_rocks_breached or is_temple_attack
		or is_monolith_down or is_monolith_found
	):
		return false

	if _last_coop_cue_tick == cur_tick and _last_coop_cue_text == text:
		return true
	_last_coop_cue_tick = cur_tick
	_last_coop_cue_text = text

	if is_vaelis_spawn or is_vaelis_revive:
		play_ui("brood_egg_hatch", 0.5)
		play_ui("archon_ready", -2.0)
		var v_entry: Dictionary = play_unit_dialogue("matriarch_vaelis", "spawn" if is_vaelis_spawn else "revive", true)
		if not v_entry.is_empty():
			_last_coop_voice_tick = cur_tick
		return true

	if is_wave_warning:
		play_ui("coop_wave_warning")
		_speak_coop_advisor("wave_warning", cur_tick, false)
		return true

	if is_wave_spawn:
		var has_boss: bool = text.find("Vault Borer") != -1
		var has_sw: bool = text.find("Southwest Main Ramp") != -1
		var has_nw: bool = text.find("Northwest Causeway") != -1
		var has_se: bool = text.find("Southeast Causeway") != -1
		var has_ne: bool = text.find("Northeast Broken Bridge") != -1
		var lane_count: int = int(has_sw) + int(has_nw) + int(has_se) + int(has_ne)
		if has_boss:
			play_ui("coop_boss_horn")
			_speak_coop_advisor("boss_spawn", cur_tick, true)
		elif has_sw and has_nw and has_se:
			play_ui("coop_wave_incoming")
			_speak_coop_advisor("wave_final", cur_tick, true)
		elif text.begins_with("Air assault · ") or (has_ne and lane_count == 1):
			play_ui("coop_drop_alert")
			_speak_coop_advisor("wave_air", cur_tick, true)
		elif lane_count >= 2:
			play_ui("coop_wave_incoming")
			_speak_coop_advisor("wave_split", cur_tick, true)
		elif has_nw:
			play_ui("coop_wave_incoming")
			_speak_coop_advisor("wave_nw", cur_tick, true)
		elif has_se:
			play_ui("coop_wave_incoming")
			_speak_coop_advisor("wave_se", cur_tick, true)
		else:
			play_ui("coop_wave_incoming")
			_speak_coop_advisor("wave_sw", cur_tick, true)
		return true

	if is_boss_only:
		play_ui("coop_boss_horn")
		_speak_coop_advisor("boss_spawn", cur_tick, true)
		return true

	if is_drop_alert:
		play_ui("coop_drop_alert")
		_speak_coop_advisor("wave_drop", cur_tick, true)
		return true

	if is_boss_down:
		play_ui("coop_objective_clear")
		_speak_coop_advisor("boss_down", cur_tick, false)
		return true

	if is_rocks_breached:
		play_ui("coop_wave_incoming")
		_speak_coop_advisor("rocks_breached", cur_tick, false)
		return true

	if is_temple_attack:
		play_ui("alert_under_attack")
		_speak_coop_advisor("temple_damaged", cur_tick, false)
		return true

	if is_monolith_down:
		play_ui("coop_objective_clear")
		return true

	if is_monolith_found:
		if _last_coop_voice_tick != cur_tick:
			play_ui("coop_wave_warning", -2.5)
		return true

	return false

func _on_scenario_loaded(_scenario_name: String) -> void:
	for player in _world_players:
		player.stop()
	_world_sound_window_ms = 0
	_world_sounds_in_window = 0
	_last_weapon_attack_tick = -1
	_last_weapon_attack_pos = Vector2.INF
	_played_mission_end_campaign = null
	_last_match_outcome_tick = -1
	_last_coop_cue_tick = -1
	_last_coop_cue_text = ""
	_last_coop_voice_tick = -1
	_dialogue_cursors.erase("matriarch_vaelis:spawn")

func _on_mission_ended(_won: bool) -> void:
	play_mission_end()
