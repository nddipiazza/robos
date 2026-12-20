extends SceneTree

var sim: Node
var audio: Node
var data: Node

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	audio = root.get_node("RTSAudio")
	data = root.get_node("RTSData")
	audio.cooldown_enabled = false

	_test_all_wav_files_loaded()
	_test_unit_weapon_metadata()
	_test_ranged_gunfire_and_splash_sfx()
	_test_sentry_missile_timing()
	_test_melee_attack_strike_sfx()
	_test_all_gnarl_brood_biological_sfx()
	_test_abilities_and_deaths_sfx()
	_test_economy_and_ui_sfx()
	_test_human_unit_dialogues_and_voices()
	_test_asymmetric_worker_voices()
	_test_support_cues()
	_test_concord_support_cues()
	_test_ladder_dialogues()
	_test_transformed_unit_dialogues()
	_test_brood_support_cues()
	_test_campaign_voices()
	_test_captain_vale_voice()
	_test_shade_hero_voices()
	_test_mission_end_sfx()
	_test_coop_wave_audio_cues()
	_test_matriarch_vaelis_voice_and_spawn()
	await _test_combat_sound_burst()
	print("PASS test_audio_sfx (%d SFX and %d voice streams verified)" % [audio.SOUND_FILES.size(), audio.voice_streams.size()])
	quit(0)

func _test_all_wav_files_loaded() -> void:
	assert(audio != null, "RTSAudio autoload must be registered")
	assert(audio.SOUND_FILES.size() >= 46, "Expected at least 46 sound files in catalog")
	for key in audio.SOUND_FILES.keys():
		var path: String = str(audio.SOUND_FILES[key])
		assert(FileAccess.file_exists(path), "Missing WAV file on disk: %s" % path)
		assert(audio.has_sfx(key), "RTSAudio missing stream for key: %s" % key)
		var stream: AudioStreamWAV = audio.get_stream(key)
		assert(stream != null, "Null AudioStreamWAV for key: %s" % key)
		assert(stream.format == AudioStreamWAV.FORMAT_16_BITS, "Expected 16-bit PCM for %s" % key)
		assert(stream.mix_rate == 22050, "Expected 22050Hz mix rate for %s" % key)
		assert(stream.data.size() > 1000, "Unexpectedly small PCM buffer for %s (%d bytes)" % [key, stream.data.size()])

	assert(audio.has_sfx("gunfire"), "Alias 'gunfire' should resolve")
	assert(audio.has_sfx("melee_attack"), "Alias 'melee_attack' should resolve")
	assert(audio.has_sfx("melee_strike"), "Alias 'melee_strike' should resolve")

func _test_combat_sound_burst() -> void:
	sim.reset_state(101, 64.0, 64.0)
	audio.reset_stats()
	var previous_volume: int = audio.volume_percent
	audio.volume_percent = 100
	audio.force_headless_playback = true
	var accepted := 0
	for _shot in 2000:
		accepted += int(audio.play_at("rifle_fire", Vector2(32, 32)))
	assert(accepted > 0 and accepted <= audio.WORLD_SOUND_BURST, "Simultaneous shots fit within the audio mix budget")
	while Time.get_ticks_msec() < audio._world_sound_window_ms:
		await process_frame
	assert(audio.play_at("mortar_fire", Vector2(32, 32)), "New combat sounds play after a burst")
	audio.force_headless_playback = false
	audio.volume_percent = previous_volume

func _test_unit_weapon_metadata() -> void:
	var armed_units := [
		"pioneer", "rifleman", "breacher", "howitzer", "howitzer_emplaced", "kestrel_interceptor",
		"kestrel_assault", "forager", "skitterling", "sporeburst", "bile_crawler", "blight_hurler", "brood_keeper", "carapace_bulwark", "needlewing",
		"mote", "sunblade", "skirmisher", "spire_walker", "crownspire"
	]
	for utype in armed_units:
		var u_def: Dictionary = data.get_unit_def(utype)
		var wpn: Dictionary = u_def.get("weapon", {})
		assert(not wpn.is_empty(), "Expected weapon on %s" % utype)
		var sfx_key: String = str(wpn.get("sfx", ""))
		var atk_type: String = str(wpn.get("attack_type", ""))
		assert(sfx_key != "", "Missing weapon 'sfx' on %s" % utype)
		assert(atk_type in ["ranged", "melee"], "Invalid weapon 'attack_type' on %s: %s" % [utype, atk_type])
		assert(audio.has_sfx(sfx_key), "Weapon sfx '%s' on %s not found in RTSAudio" % [sfx_key, utype])

func _assert_combat_sfx(attacker_type: String, target_type: String, expected_sfx: Array, ladder: bool = false) -> void:
	sim.reset_state(101, 64.0, 64.0)
	sim.ladder_rules = ladder
	data.ladder_active = ladder
	audio.reset_stats()
	var attacker: Dictionary = sim.spawn_unit(attacker_type, 1, Vector2(20.0, 32.0))
	var dist := 8.0 if attacker_type == "howitzer_emplaced" else 1.5
	var target: Dictionary = sim.spawn_unit(target_type, 2, Vector2(20.0 + dist, 32.0))
	sim.issue_command([attacker["tag"]], "attack_target", target["pos"], target["tag"])
	sim.step_ticks(24)
	for key in expected_sfx:
		assert(int(audio.sfx_counts.get(key, 0)) > 0, "Expected '%s' to play when %s attacks %s (played: %s)" % [
			key, attacker_type, target_type, str(audio.sfx_counts)
		])

func _test_ranged_gunfire_and_splash_sfx() -> void:
	_assert_combat_sfx("rifleman", "bile_crawler", ["rifle_fire"])
	_assert_combat_sfx("breacher", "bile_crawler", ["breach_charge"])
	_assert_combat_sfx("howitzer", "bile_crawler", ["autocannon_fire"])
	_assert_combat_sfx("sentry_turret", "bile_crawler", ["sentry_fire", "sentry_impact"])
	_assert_combat_sfx("howitzer_emplaced", "bile_crawler", ["mortar_fire", "explosion_splash"])
	_assert_combat_sfx("bile_crawler", "rifleman", ["acid_spit", "acid_splat"])
	assert(int(audio.sfx_counts.get("explosion_splash", 0)) == 0, "Bile Crawler should not play mechanical explosion_splash")
	_assert_combat_sfx("blight_hurler", "rifleman", ["corrosive_lob", "acid_splash"])
	assert(int(audio.sfx_counts.get("explosion_splash", 0)) == 0, "Blight Hurler should play acid_splash instead of explosion_splash")
	_assert_combat_sfx("skirmisher", "rifleman", ["needler_fire"])
	_assert_combat_sfx("spire_walker", "skirmisher", ["prism_beam", "explosion_splash", "shield_hit"])
	_assert_combat_sfx("crownspire", "spire_walker", ["crown_lance", "shield_hit"])

func _test_sentry_missile_timing() -> void:
	for ladder in [false, true]:
		sim.reset_state(181, 64.0, 64.0)
		sim.ladder_rules = ladder
		data.ladder_active = ladder
		audio.reset_stats()
		var turret: Dictionary = sim.spawn_unit("sentry_turret", 1, Vector2(20, 32))
		var aircraft: Dictionary = sim.spawn_unit("needlewing", 2, Vector2(31, 32))
		turret.hold_fire = true
		var initial_hp: float = aircraft.hp
		assert(sim._execute_weapon_hit(turret, aircraft))
		assert(aircraft.hp == initial_hp and sim.sentry_missiles.size() == (2 if ladder else 1))
		assert(audio.sfx_counts.get("sentry_fire", 0) == 1 and not audio.sfx_counts.has("sentry_impact"))
		var impact_tick: int = sim.sentry_missiles[0].impact
		sim.step_ticks(impact_tick - sim.tick - 1)
		assert(aircraft.hp == initial_hp, "Sentry missiles must reach the target before applying damage")
		sim.step_ticks(1)
		assert(aircraft.hp < initial_hp and audio.sfx_counts.get("sentry_impact", 0) == 1)
		if ladder:
			var hp_after_first: float = aircraft.hp
			sim.step_ticks(1)
			assert(aircraft.hp < hp_after_first and audio.sfx_counts.get("sentry_fire", 0) == 1)
		assert(sim.sentry_missiles.is_empty())
	sim.reset_state(181, 64.0, 64.0)

func _test_melee_attack_strike_sfx() -> void:
	_assert_combat_sfx("skitterling", "rifleman", ["claw_slash", "bio_melee_hit"])
	assert(int(audio.sfx_counts.get("melee_hit", 0)) == 0, "Skitterling should play bio_melee_hit instead of metallic melee_hit")
	_assert_combat_sfx("sporeburst", "rifleman", ["volatile_burst"])
	assert(int(audio.sfx_counts.get("melee_hit", 0)) == 0 and int(audio.sfx_counts.get("explosion_splash", 0)) == 0, "Sporeburst should use biological volatile_burst")
	_assert_combat_sfx("sunblade", "rifleman", ["light_blade_strike", "melee_hit"])
	_assert_combat_sfx("forager", "rifleman", ["mandible_bite", "bio_melee_hit"])
	assert(int(audio.sfx_counts.get("melee_hit", 0)) == 0, "Forager should play bio_melee_hit instead of metallic melee_hit")
	_assert_combat_sfx("pioneer", "skitterling", ["arc_welder", "melee_hit"])
	_assert_combat_sfx("mote", "skitterling", ["mote_spark", "melee_hit"])

func _stream_rms_freq_hz(stream: AudioStreamWAV) -> float:
	var pcm: PackedByteArray = stream.data
	var sample_count: int = pcm.size() >> 1
	if sample_count < 8:
		return 0.0
	var energy: float = 0.0
	var diff_energy: float = 0.0
	var prev: float = float(pcm.decode_s16(0)) / 32768.0
	energy += prev * prev
	for idx in range(1, sample_count):
		var cur: float = float(pcm.decode_s16(idx * 2)) / 32768.0
		var d: float = cur - prev
		energy += cur * cur
		diff_energy += d * d
		prev = cur
	if energy <= 1e-9:
		return 0.0
	var half_chord: float = clampf(0.5 * sqrt(diff_energy / energy), 0.0, 1.0)
	return (float(stream.mix_rate) / PI) * asin(half_chord)

func _test_all_gnarl_brood_biological_sfx() -> void:
	# Verify non-repeating multi-variant organic foley streams are loaded, cycle without immediate repeats,
	# and stay in a deep low-mid biological register (never shrill >1.1 kHz cricket-chirp frequencies).
	var gnarl_multi_keys := ["acid_spit", "thorn_volley", "corrosive_lob", "claw_slash", "mandible_bite", "chitin_cleave", "bio_melee_hit", "thorn_impact", "acid_splat", "acid_splash"]
	for v_key in gnarl_multi_keys:
		assert(audio.sound_variant_streams.has(v_key), "Missing sound_variant_streams for %s" % v_key)
		var variants: Array = audio.sound_variant_streams[v_key]
		assert(variants.size() == 3, "Expected 3 organic foley variants for %s" % v_key)
		for v_idx in range(variants.size()):
			var v_stream: AudioStreamWAV = variants[v_idx]
			var rms_hz: float = _stream_rms_freq_hz(v_stream)
			assert(rms_hz > 120.0 and rms_hz < 950.0, "Expected low-pitched organic spectrum for %s variant %d, got %.1f Hz" % [v_key, v_idx + 1, rms_hz])
		var prev_stream: AudioStreamWAV = null
		for _pick in range(9):
			var picked: AudioStreamWAV = audio._pick_world_stream(v_key)
			assert(picked != null and picked.data.size() > 1000, "Invalid variant stream for %s" % v_key)
			if prev_stream != null:
				assert(picked != prev_stream, "Consecutive %s plays should not repeat the same variant stream" % v_key)
			prev_stream = picked

	var gnarl_single_keys := [
		"thorn_impale", "volatile_burst", "rupture_discharge", "rupture_launch", "rupture_impact",
		"spine_line", "corrosion_spore", "corrosion_spray", "broodling_launch", "locust_launch",
		"hatchling_pool_ready", "bile_warren_ready", "brood_inject", "brood_larva_ready",
		"brood_egg_morph", "brood_egg_hatch", "burrow_shift", "unit_death_monster"
	]
	for g_key in gnarl_single_keys:
		var g_stream: AudioStreamWAV = audio.get_stream(g_key)
		assert(g_stream != null, "Expected Gnarl Brood stream for %s" % g_key)
		var rms_hz: float = _stream_rms_freq_hz(g_stream)
		assert(rms_hz > 120.0 and rms_hz < 950.0, "Expected low-pitched organic spectrum for %s, got %.1f Hz" % [g_key, rms_hz])

	# Default / campaign Gnarl Brood combat cues
	_assert_combat_sfx("carapace_bulwark", "rifleman", ["chitin_cleave", "bio_melee_hit"])
	assert(int(audio.sfx_counts.get("melee_hit", 0)) == 0, "Carapace Bulwark should not play metallic melee_hit")
	_assert_combat_sfx("needlewing", "rifleman", ["thorn_volley", "acid_splat"])
	_assert_combat_sfx("brood_keeper", "rifleman", ["acid_spit", "acid_splat"])
	_assert_combat_sfx("blighted_colonist", "rifleman", ["claw_slash", "bio_melee_hit"])

	# Skirmish / Ladder Gnarl Brood combat & spell cues
	data._ladder_units.clear()
	_assert_combat_sfx("blight_hurler", "rifleman", ["thorn_volley", "thorn_impact"], true)
	assert(int(audio.sfx_counts.get("explosion_splash", 0)) == 0, "Ladder Blight Hurler Needle Volley must not play explosion_splash")
	_assert_combat_sfx("brood_keeper", "rifleman", ["thorn_volley", "thorn_impact"], true)
	_assert_combat_sfx("brood_keeper", "kestrel_interceptor", ["thorn_volley", "acid_splat"], true)
	_assert_combat_sfx("carapace_bulwark", "rifleman", ["chitin_cleave", "bio_melee_hit"], true)
	_assert_combat_sfx("rupture_crawler", "rifleman", ["rupture_discharge", "acid_splat"], true)
	_assert_combat_sfx("corrosion_flyer", "kestrel_interceptor", ["corrosion_spore", "acid_splat"], true)
	_assert_combat_sfx("brood_siege_flyer", "rifleman", ["broodling_launch", "bio_melee_hit"], true)
	_assert_combat_sfx("thorn_watch", "rifleman", ["thorn_impale", "bio_melee_hit"], true)
	_assert_combat_sfx("spore_watch", "kestrel_interceptor", ["acid_spit", "acid_splat"], true)

	# Spine Ambusher attacks while burrowed
	sim.reset_state(155, 64.0, 64.0)
	sim.ladder_rules = true
	data.ladder_active = true
	audio.reset_stats()
	var ambusher: Dictionary = sim.spawn_unit("spine_ambusher", 1, Vector2(20.0, 32.0))
	var _rifle_target: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(28.0, 32.0))
	assert(sim.issue_command([ambusher["tag"]], "burrow").ok)
	var down_ticks: int = int(ambusher.burrow_transition.finish) - sim.tick
	sim.step_ticks(down_ticks + 32)
	assert(int(audio.sfx_counts.get("burrow_shift", 0)) > 0, "Expected burrow_shift when burrowing")
	assert(int(audio.sfx_counts.get("spine_line", 0)) > 0, "Expected spine_line when burrowed Spine Ambusher attacks")
	assert(int(audio.sfx_counts.get("thorn_impact", 0)) > 0, "Expected thorn_impact on Spine Line hit")
	assert(int(audio.sfx_counts.get("explosion_splash", 0)) == 0, "Spine Ambusher must not play explosion_splash")

	# Mireweaver Fungal Grasp launches biologically and splashes with acid_splash (never explosion_splash)
	sim.reset_state(156, 64.0, 64.0)
	sim.ladder_rules = true
	data.ladder_active = true
	audio.reset_stats()
	var weaver: Dictionary = sim.spawn_unit("mireweaver", 1, Vector2(20.0, 32.0))
	weaver["energy"] = 100.0
	var enemy_group: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(26.0, 32.0))
	assert(sim.issue_command([weaver["tag"]], "fungal_grasp", enemy_group["pos"]).ok)
	sim.step_ticks(48)
	assert(int(audio.sfx_counts.get("rupture_launch", 0)) > 0, "Expected rupture_launch on Fungal Grasp cast")
	assert(int(audio.sfx_counts.get("acid_splash", 0)) > 0, "Expected acid_splash on Fungal Grasp impact")
	assert(int(audio.sfx_counts.get("explosion_splash", 0)) == 0, "Fungal Grasp must not play explosion_splash")

	sim.ladder_rules = false
	data.ladder_active = false
	data._ladder_units.clear()
	sim.reset_state(157, 64.0, 64.0)

func _test_abilities_and_deaths_sfx() -> void:
	sim.reset_state(202, 64.0, 64.0)
	audio.reset_stats()

	var rifle: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(14.0, 14.0))
	var sunblade: Dictionary = sim.spawn_unit("sunblade", 3, Vector2(20.0, 14.0))
	var skirm: Dictionary = sim.spawn_unit("skirmisher", 3, Vector2(26.0, 14.0))
	var howitzer: Dictionary = sim.spawn_unit("howitzer", 1, Vector2(32.0, 14.0))
	var silo: Dictionary = sim.spawn_unit("silo", 1, Vector2(40.0, 14.0))

	sim.issue_command([rifle["tag"]], "surge")
	sim.issue_command([sunblade["tag"]], "charge")
	sim.issue_command([skirm["tag"]], "phase_step", Vector2(26.0, 24.0))
	sim.issue_command([howitzer["tag"]], "emplace")
	sim.issue_command([silo["tag"]], "retract_silo")

	assert(int(audio.sfx_counts.get("surge_activate", 0)) > 0, "Expected surge_activate")
	assert(int(audio.sfx_counts.get("charge_activate", 0)) > 0, "Expected charge_activate")
	assert(int(audio.sfx_counts.get("phase_step", 0)) > 0, "Expected phase_step")
	assert(int(audio.sfx_counts.get("siege_transform", 0)) > 0, "Expected siege_transform")
	assert(int(audio.sfx_counts.get("silo_gate", 0)) > 0, "Expected silo_gate")

	# Verify unit & structure death sounds across all 3 factions
	audio.reset_stats()
	var walker: Dictionary = sim.spawn_unit("spire_walker", 3, Vector2(24.0, 40.0))
	var victim_human: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(28.0, 40.0))
	victim_human["hp"] = 5.0
	sim.issue_command([walker["tag"]], "attack_target", victim_human["pos"], victim_human["tag"])
	sim.step_ticks(20)
	assert(int(audio.sfx_counts.get("unit_death_human", 0)) > 0, "Expected unit_death_human")

	var victim_monster: Dictionary = sim.spawn_unit("skitterling", 2, Vector2(28.0, 40.0))
	victim_monster["hp"] = 5.0
	walker["weapon_cooldown"] = 0.0
	sim.issue_command([walker["tag"]], "attack_target", victim_monster["pos"], victim_monster["tag"])
	sim.step_ticks(20)
	assert(int(audio.sfx_counts.get("unit_death_monster", 0)) > 0, "Expected unit_death_monster")

	var victim_alien: Dictionary = sim.spawn_unit("mote", 1, Vector2(28.0, 40.0))
	victim_alien["shields"] = 0.0
	victim_alien["hp"] = 5.0
	walker["weapon_cooldown"] = 0.0
	sim.issue_command([walker["tag"]], "attack_target", victim_alien["pos"], victim_alien["tag"])
	sim.step_ticks(20)
	assert(int(audio.sfx_counts.get("unit_death_alien", 0)) > 0, "Expected unit_death_alien")

	var victim_struct: Dictionary = sim.spawn_unit("silo", 1, Vector2(30.0, 40.0))
	victim_struct["hp"] = 5.0
	walker["weapon_cooldown"] = 0.0
	sim.issue_command([walker["tag"]], "attack_target", victim_struct["pos"], victim_struct["tag"])
	sim.step_ticks(20)
	assert(int(audio.sfx_counts.get("structure_destroyed", 0)) > 0, "Expected structure_destroyed")

func _test_economy_and_ui_sfx() -> void:
	audio.reset_stats()
	audio.local_player_id = 1
	for ui_key in ["ui_select", "ui_command_move", "ui_command_attack", "ui_build_place", "ui_error", "alert_under_attack", "match_victory", "match_defeat", "mission_end"]:
		assert(audio.play_ui(ui_key), "Expected play_ui('%s') to succeed" % ui_key)
		assert(int(audio.sfx_counts.get(ui_key, 0)) == 1, "Expected count 1 for %s" % ui_key)

	# Verify quiet crystal drill sizzle on contact, and NO sound when returning minerals/gas
	sim.reset_state(303, 64.0, 64.0)
	audio.reset_stats()
	var _hub: Dictionary = sim.spawn_unit("colony_hub", 1, Vector2(12.0, 20.0))
	var crystal: Dictionary = sim.spawn_resource("crystal_field", Vector2(30.0, 20.0), 1500)
	var worker: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(27.8, 20.0))
	sim.issue_command([worker["tag"]], "harvest", crystal["pos"], crystal["tag"])
	# Step a few ticks so the worker's drill contacts the crystal
	sim.step_ticks(8)
	assert(int(audio.sfx_counts.get("harvest_hit", 0)) == 1, "Expected harvest_hit when drill first hits crystal")
	# Step until the worker finishes drilling and walks back to return the crystal to hub
	audio.reset_stats()
	for _i in range(240):
		sim.step_ticks(1)
		if int(sim.players[1]["crystal_collected"]) >= 5:
			break
	assert(int(sim.players[1]["crystal_collected"]) >= 5, "Expected worker to have returned crystal to hub")
	assert(audio.sfx_counts.is_empty(), "Expected NO sound when finishing & returning minerals/gas (got: %s)" % str(audio.sfx_counts))

func _test_human_unit_dialogues_and_voices() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/audio/voice/manifest.json"))
	var expected := {}
	var seen := {}
	for profile in manifest.values():
		for lines in profile.categories.values():
			for line in lines:
				assert(not seen.has(line.id), "Duplicate voice line ID: %s" % line.id)
				seen[line.id] = true
				if profile.has("fallback_unit") and not FileAccess.file_exists(line.path):
					continue
				expected[line.id] = line.text
	assert(not expected.is_empty() and audio.voice_streams.size() == expected.size(), "Voice catalog and manifest have different counts")
	for line_id in expected:
		var wav_path := "res://assets/audio/voice/%s.wav" % line_id
		assert(FileAccess.file_exists(wav_path), "Missing voice WAV file: %s" % wav_path)
		var stream: AudioStreamWAV = audio.voice_streams.get(line_id)
		assert(stream != null and stream.data.size() > 2000, "Invalid voice stream for %s" % line_id)
		assert(not str(expected[line_id]).is_empty() and audio.voice_texts.get(line_id) == expected[line_id], "Incorrect subtitle text for %s" % line_id)
	var prospector_minimums := {"select": 5, "move": 4, "ready": 2}
	for category in prospector_minimums:
		assert(data.get_unit_dialogues("prospector", category).size() >= prospector_minimums[category], "Missing Prospector %s variants" % category)

	# Verify Pioneer worker has >= 5 varieties for select, move, job_done, and attack, and cycles through all of them
	var pioneer_select: Array = data.get_unit_dialogues("pioneer", "select")
	var pioneer_job_done: Array = data.get_unit_dialogues("pioneer", "job_done")
	var pioneer_attack: Array = data.get_unit_dialogues("pioneer", "attack")
	assert(pioneer_select.size() >= 5, "Expected >= 5 pioneer select lines")
	assert(pioneer_job_done.size() >= 5, "Expected >= 5 pioneer job_done lines")
	assert(pioneer_attack.size() >= 5, "Expected >= 5 pioneer attack lines")

	audio.reset_stats()
	var seen_select: Dictionary = {}
	for _i in range(pioneer_select.size()):
		var res: Dictionary = audio.play_unit_dialogue("pioneer", "select", true)
		assert(not res.is_empty(), "Expected pioneer select dialogue to play")
		seen_select[res["id"]] = true
	assert(seen_select.size() == pioneer_select.size(), "Expected all %d pioneer select varieties to cycle" % pioneer_select.size())

	# Verify Rifleman, Breacher, and Howitzer each have >= 5 select and >= 5 witty attack dialogues
	for utype in ["rifleman", "breacher", "howitzer", "kestrel_interceptor"]:
		var sel_lines: Array = data.get_unit_dialogues(utype, "select")
		var atk_lines: Array = data.get_unit_dialogues(utype, "attack")
		assert(sel_lines.size() >= 5, "Expected >= 5 select lines for %s" % utype)
		assert(atk_lines.size() >= 5, "Expected >= 5 witty attack lines for %s" % utype)
		var seen_atk: Dictionary = {}
		for _i in range(atk_lines.size()):
			var res_atk: Dictionary = audio.play_unit_dialogue(utype, "attack", true)
			seen_atk[res_atk["id"]] = true
		assert(seen_atk.size() == atk_lines.size(), "Expected all %d %s attack varieties to cycle" % [atk_lines.size(), utype])

	# Verify completing construction triggers pioneer job_done dialogue with 5+ varieties
	sim.reset_state(404, 64.0, 64.0)
	audio.reset_stats()
	var seen_jobs: Dictionary = {}
	for i in range(5):
		var worker: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(16.0 + i * 8.0, 20.0))
		var silo: Dictionary = sim.spawn_unit("silo", 1, Vector2(16.0 + i * 8.0, 22.2), "", 0.99)
		worker["orders"] = [{
			"type": "build",
			"structure_type": "silo",
			"target_pos": silo["pos"],
			"structure_tag": silo["tag"]
		}]
		var remaining_seconds := (1.0 - float(silo.build_progress)) * float(silo.build_total_time)
		sim.step_ticks(ceili(remaining_seconds / sim.TICK_DT) + 1)
		seen_jobs[audio.last_spoken_line_id] = true
	assert(seen_jobs.size() == 5, "Expected 5 distinct pioneer job_done lines across 5 completed builds, got %s" % str(seen_jobs))

func _test_asymmetric_worker_voices() -> void:
	var minimums := {"select": 5, "move": 4, "attack": 5, "job_done": 5, "ready": 2}
	for worker in ["forager", "mote"]:
		for category in minimums:
			var lines: Array = data.get_unit_dialogues(worker, category)
			assert(lines.size() >= minimums[category], "Missing %s %s variants" % [worker, category])
			for line in lines:
				assert(audio.voice_streams.has(line.id), "Missing %s" % line.id)
			var played: Dictionary = audio.play_unit_dialogue(worker, category, true)
			assert(played.get("unit_type") == worker and played.get("category") == category)

func _test_support_cues() -> void:
	sim.reset_state(42, 96, 64)
	audio.reset_stats()
	for entry in [["triage_specialist", "support"], ["kestrel_interceptor", "attack"], ["brood_keeper", "attack"],
			["brood_keeper", "support"], ["carapace_bulwark", "attack"], ["needlewing", "attack"], ["crownspire", "attack"]]:
		var minimums := {"select": 5, "move": 4, "ready": 2}
		minimums[entry[1]] = 5
		for category in minimums:
			var lines: Array = data.get_unit_dialogues(entry[0], category)
			assert(lines.size() >= minimums[category], "Missing %s %s variants" % [entry[0], category])
			for line in lines:
				assert(audio.voice_streams.has(line.id), "Missing %s" % line.id)
	var medic: Dictionary = sim.spawn_unit("triage_specialist", 1, Vector2(20, 20))
	var soldier: Dictionary = sim.spawn_unit("breacher", 1, Vector2(23, 20))
	soldier.hp = 40
	sim.spawn_unit("resonator", 1, Vector2(40, 20))
	sim.spawn_unit("aegis_relay", 1, Vector2(46, 20))
	var patient: Dictionary = sim.spawn_unit("sunblade", 1, Vector2(51, 20))
	patient.shields = 2
	sim.step_ticks(16)
	assert(audio.sfx_counts.get("vital_restore", 0) == 1 and audio.sfx_counts.get("aegis_restore", 0) == 1)
	assert(audio.dialogue_counts.get("triage_specialist:support", 0) == 1)

func _test_concord_support_cues() -> void:
	sim.reset_state(42, 96, 64)
	audio.reset_stats()
	var minimums := {"select": 5, "move": 4, "ready": 2}
	for unit_type in ["lumen_carrier", "farsight_wisp", "veilseeker", "aegis_warden"]:
		for category in minimums:
			var lines: Array = data.get_unit_dialogues(unit_type, category)
			assert(lines.size() >= minimums[category], "Missing %s %s variants" % [unit_type, category])
			for line in lines:
				assert(audio.voice_streams.has(line.id), "Missing %s" % line.id)
			assert(audio.play_unit_dialogue(unit_type, category, true).get("category") == category)
	var carrier: Dictionary = sim.spawn_unit("lumen_carrier", 1, Vector2(25, 20))
	assert(sim.issue_command([carrier.tag], "deploy_power_field").ok)
	assert(sim.issue_command([carrier.tag], "retract_power_field").ok)
	assert(audio.sfx_counts.get("power_field_anchor", 0) == 1)
	assert(audio.sfx_counts.get("power_field_fold", 0) == 1)
	var warden: Dictionary = sim.spawn_unit("aegis_warden", 1, Vector2(40, 26))
	var cast_lines: Array = data.get_unit_dialogues("aegis_warden", "support")
	assert(cast_lines.size() >= 5, "Expected Warden cast callouts")
	for line in cast_lines:
		assert(audio.voice_streams.has(line.id), "Missing %s" % line.id)
	assert(sim.issue_command([warden.tag], "phase_barrier", Vector2(49, 26)).ok)
	assert(audio.sfx_counts.get("phase_barrier", 0) == 1)
	assert(audio.dialogue_counts.get("aegis_warden:support", 0) == 1)
	var second_warden: Dictionary = sim.spawn_unit("aegis_warden", 1, Vector2(54, 26))
	sim.step_ticks(25 * 64)
	assert(sim.issue_command([second_warden.tag], "lattice_burst", Vector2(62, 26)).ok)
	assert(audio.sfx_counts.get("lattice_burst", 0) == 1)
	assert(audio.dialogue_counts.get("aegis_warden:support", 0) == 1, "Burst uses its own cast sound")

func _test_brood_support_cues() -> void:
	sim.load_scenario_dict({"paused": true, "victory": "all_structures"})
	var nest: Dictionary = sim.spawn_unit("brood_nest", 1, Vector2(30, 30))
	sim.spawn_unit("colony_hub", 2, Vector2(70, 50))
	var keeper: Dictionary = sim.spawn_unit("brood_keeper", 1, Vector2(40, 30))
	audio.reset_stats()
	assert(sim.issue_command([keeper.tag], "inject_brood", nest.pos, nest.tag).ok)
	sim.step_ticks(1)
	assert(audio.sfx_counts.get("brood_inject", 0) == 1)
	assert(audio.dialogue_counts.get("brood_keeper:support", 0) == 1)

func _test_ladder_dialogues() -> void:
	for unit_type in ["bastion_walker", "rift_engine", "mirage_adept", "storm_scribe", "duskblade", "lattice_archon", "rupture_crawler"]:
		for category in ["select", "move", "attack", "ready"]:
			var lines: Array = data.get_unit_dialogues(unit_type, category)
			assert(not lines.is_empty(), "Missing %s %s dialogue" % [unit_type, category])
			for line in lines:
				assert(audio.voice_streams.has(line.id), "Missing %s" % line.id)

func _test_transformed_unit_dialogues() -> void:
	var transformations := {
		"atlas_walker_precision": "atlas_walker",
		"cinder_guard": "cinder_runner",
		"locust_landed": "locust_flying",
		"sentinel_mine_armed": "sentinel_mine",
		"sky_sentry_defender": "sky_sentry",
	}
	for form in transformations:
		for category in ["select", "move", "attack"]:
			var original: Array = data.get_unit_dialogues(transformations[form], category)
			assert(not original.is_empty(), "Missing base %s dialogue for %s" % [category, form])
			assert(data.get_unit_dialogues(form, category) == original, "Mismatched %s dialogue for %s" % [category, form])

func _test_campaign_voices() -> void:
	var campaign = preload("res://scripts/engine/RTSCampaign.gd")
	for cue_id in campaign.CUES:
		var stream: AudioStreamWAV = audio.load_campaign_voice(cue_id)
		assert(stream != null and stream.data.size() > 2000, "Missing campaign voice for %s" % cue_id)
		assert(stream.get_length() <= float(campaign.CUES[cue_id][2]), "Campaign voice outlasts cue %s" % cue_id)

	var hub_manifest_raw := FileAccess.get_file_as_string("res://assets/audio/campaign/hub/manifest.json")
	assert(not hub_manifest_raw.is_empty(), "Missing campaign hub voice manifest.json")
	var hub_manifest: Dictionary = JSON.parse_string(hub_manifest_raw)
	var hub_cues: Dictionary = hub_manifest.get("cues", {})
	assert(hub_cues.size() >= 170, "Expected >=170 pre-generated campaign hub & cutscene voice WAVs, got %d" % hub_cues.size())
	for cue_id in hub_cues.keys():
		var s: AudioStreamWAV = audio.load_campaign_voice(str(cue_id))
		assert(s != null and s.data.size() > 4000, "Missing or invalid hub voice WAV for %s" % cue_id)
		assert(s.mix_rate == 22050 and s.format == AudioStreamWAV.FORMAT_16_BITS, "Invalid PCM format on hub voice %s" % cue_id)

func _test_captain_vale_voice() -> void:
	assert(sim.start_campaign(0, "normal").ok)
	var vale: Dictionary = sim.units[sim.campaign.tags_by_id["captain_vale"]]
	var rifleman: Dictionary = sim.units.values().filter(func(unit):
		return unit.owner == 1 and unit.unit_type == "rifleman" and unit.tag != vale.tag
	).front()
	audio.reset_stats()
	for category in ["select", "move", "attack"]:
		assert(str(audio.play_character_dialogue(vale, category, true).get("id", "")).begins_with("captain_vale_" + category))
		assert(str(audio.play_character_dialogue(rifleman, category, true).get("id", "")).begins_with("rifleman_" + category))
	assert(data.named_voice_profiles["captain_vale"].unit_name == "Captain Vale")

func _test_shade_hero_voices() -> void:
	var campaign = preload("res://scripts/engine/RTSCampaign.gd")
	for mission in [campaign.COVERT, campaign.BREAKOUT]:
		assert(sim.start_campaign(mission, "normal").ok)
		var hero: Dictionary = sim.units[sim.campaign.tags_by_id["field_agent"]]
		var profile := "shade_voss" if mission == campaign.COVERT else "shade_rook"
		assert(hero.hero_profile == profile and hero.unit_type == "shade_agent")
		for category in ["select", "move", "attack", "agent_snipe", "agent_emp", "agent_strike"]:
			var lines: Array = data.get_unit_dialogues(profile, category)
			assert(not lines.is_empty())
			var recorded: bool = lines.any(func(line): return audio.voice_streams.has(line.id))
			var response: Dictionary = audio.play_character_dialogue(hero, category, true)
			if recorded:
				assert(str(response.get("id", "")).begins_with(profile + "_" + category))
			elif category.begins_with("agent_"):
				assert(response.is_empty())
			else:
				assert(str(response.get("id", "")).begins_with("shade_agent_" + category))

func _test_mission_end_sfx() -> void:
	var stream: AudioStreamWAV = audio.get_stream("mission_end")
	assert(stream != null and stream.get_length() >= 1.5, "Expected snare drum roll + splash cymbal mission_end stream")

	var old_progress := OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH")
	var tmp_progress := "user://test-mission-end-%d.cfg" % OS.get_process_id()
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", tmp_progress)

	# Campaign mission victory plays mission_end once (and deduplicates HUD follow-up)
	var campaign = preload("res://scripts/engine/RTSCampaign.gd")
	assert(sim.start_campaign(campaign.ASSAULT, "normal").ok)
	audio.reset_stats()
	sim.campaign._finish(sim, true, "Test mission victory.")
	assert(int(audio.sfx_counts.get("mission_end", 0)) == 1, "Expected mission_end SFX on mission victory")
	assert(int(audio.sfx_counts.get("match_victory", 0)) == 0, "Expected mission_end instead of match_victory")

	var hud: CanvasLayer = load("res://scripts/RTSCampaignHud.gd").new()
	root.add_child(hud)
	hud.set_process(false)
	hud.state = sim.campaign.snapshot(sim)
	hud._show_result()
	assert(hud._result.visible, "Expected mission result panel to be shown")
	assert(int(audio.sfx_counts.get("mission_end", 0)) == 1, "Expected HUD _show_result() not to double-play mission_end")

	# Direct HUD _show_result() after stats reset also triggers mission_end cleanly
	audio.reset_stats()
	hud._reported_result = false
	hud._show_result()
	assert(int(audio.sfx_counts.get("mission_end", 0)) == 1, "Expected HUD _show_result() to play mission_end")
	hud.free()

	# Starting a new campaign attempt resets deduplication and plays mission_end on defeat as well
	assert(sim.start_campaign(campaign.DEFENSE, "normal").ok)
	audio.reset_stats()
	sim.campaign._finish(sim, false, "Test mission defeat.")
	assert(int(audio.sfx_counts.get("mission_end", 0)) == 1, "Expected mission_end SFX on mission defeat")
	assert(int(audio.sfx_counts.get("match_defeat", 0)) == 0, "Expected mission_end instead of match_defeat")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_progress))
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", old_progress)

func _test_coop_wave_audio_cues() -> void:
	for sfx_key in ["coop_wave_warning", "coop_wave_incoming", "coop_drop_alert", "coop_boss_horn", "coop_objective_clear"]:
		var st: AudioStreamWAV = audio.get_stream(sfx_key)
		assert(st != null and st.data.size() > 8000, "Missing or truncated Co-op wave SFX stream: %s" % sfx_key)

	for cat in ["wave_warning", "wave_sw", "wave_nw", "wave_se", "wave_split", "wave_air", "wave_drop", "wave_final", "boss_spawn", "boss_down", "rocks_breached", "temple_damaged"]:
		var lines: Array = data.get_unit_dialogues("sanctuary_advisor", cat)
		assert(lines.size() >= 2, "Expected >= 2 Sanctuary Advisor voice lines for %s" % cat)
		for item in lines:
			assert(audio.voice_streams.has(str(item.id)), "Missing Sanctuary Advisor voice stream: %s" % str(item.id))

	var coop_scen: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scenarios/lantern-vault-ravine.jsonld"))
	coop_scen["difficulty"] = "brutal"
	coop_scen["intensity"] = 0
	coop_scen["seed"] = 82 # Pattern A
	audio.local_player_id = 1
	assert(sim.load_scenario_dict(coop_scen).ok, "Expected Brutal Co-op scenario to load")
	var temple: Dictionary = sim.units[int(sim.match_state.temple_tag)]
	temple["max_hp"] = 500000.0
	temple["hp"] = 500000.0
	for u in sim.units.values():
		if int(u.get("owner", 0)) in [1, 2] and bool(u.get("is_structure", false)):
			u["max_hp"] = 500000.0
			u["hp"] = 500000.0

	# 1. 14s Pre-Wave Warning (166s before 180s Wave 1)
	audio.reset_stats()
	sim.coop_mission.seek_clock(sim, 165.0)
	sim.step_ticks(2 * sim.TICK_RATE)
	assert(int(audio.sfx_counts.get("coop_wave_warning", 0)) == 1, "Expected coop_wave_warning SFX 14s before Wave 1")
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:wave_warning", 0)) == 1, "Expected Sanctuary Advisor wave_warning voice line")

	# 2. 3:00 (180s) Wave 1 Southwest Main Ramp spawn
	audio.reset_stats()
	sim.coop_mission.seek_clock(sim, 179.5)
	sim.step_ticks(2 * sim.TICK_RATE)
	assert(int(audio.sfx_counts.get("coop_wave_incoming", 0)) == 1, "Expected coop_wave_incoming SFX on Wave 1 spawn")
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:wave_sw", 0)) == 1, "Expected Sanctuary Advisor wave_sw voice line on SW wave")

	# 3. 8:15 (495s) Wave 6 + Vault Borer emergence & elimination
	audio.reset_stats()
	sim.coop_mission.seek_clock(sim, 494.5)
	sim.step_ticks(2 * sim.TICK_RATE)
	assert(int(audio.sfx_counts.get("coop_boss_horn", 0)) == 1, "Expected coop_boss_horn SFX on Vault Borer emergence")
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:boss_spawn", 0)) == 1, "Expected Sanctuary Advisor boss_spawn voice line")

	audio.reset_stats()
	for u in sim.units.values():
		if str(u.get("unit_type", "")) == "vault_borer":
			u["hp"] = 0.0
	sim.step_ticks(3 * sim.TICK_RATE) # > 2.5s after boss_spawn so non-priority boss_down voice plays
	assert(int(audio.sfx_counts.get("coop_objective_clear", 0)) == 1, "Expected coop_objective_clear SFX when Vault Borer is eliminated")
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:boss_down", 0)) == 1, "Expected Sanctuary Advisor boss_down voice line")

	# 4. 9:00 (540s, Pattern B single flank causeway) & 10:00 (600s, NW + SE split assault) + rock breach callout
	audio.reset_stats()
	sim.coop_mission.seek_clock(sim, 539.5)
	sim.step_ticks(2 * sim.TICK_RATE)
	assert(int(audio.sfx_counts.get("coop_wave_incoming", 0)) == 1, "Expected coop_wave_incoming SFX on 9:00 flank causeway wave")
	var flank_spoken: int = int(audio.dialogue_counts.get("sanctuary_advisor:wave_nw", 0)) + int(audio.dialogue_counts.get("sanctuary_advisor:wave_se", 0))
	assert(flank_spoken == 1, "Expected Sanctuary Advisor wave_nw or wave_se voice line on single causeway wave")

	audio.reset_stats()
	sim.coop_mission.seek_clock(sim, 599.5)
	sim.step_ticks(2 * sim.TICK_RATE)
	assert(int(audio.sfx_counts.get("coop_wave_incoming", 0)) == 1, "Expected coop_wave_incoming SFX on 10:00 NW+SE split wave")
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:wave_split", 0)) == 1, "Expected Sanctuary Advisor wave_split voice line on NW+SE split wave")

	sim.step_ticks(3 * sim.TICK_RATE)
	audio.reset_stats()
	for u in sim.units.values():
		if str(u.get("id", "")) == "nw_lane_rock":
			u["hp"] = 0.0
	sim.step_ticks(2)
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:rocks_breached", 0)) == 1, "Expected Sanctuary Advisor rocks_breached voice line when causeway rocks collapse")

	# 5. 15:00 (900s) NE Broken Bridge airborne wave & 15:40 (940s) Central Sanctuary Drop Blitz
	audio.reset_stats()
	sim.coop_mission.seek_clock(sim, 899.5)
	sim.step_ticks(2 * sim.TICK_RATE)
	assert(int(audio.sfx_counts.get("coop_drop_alert", 0)) == 1, "Expected coop_drop_alert SFX on NE airborne wave")
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:wave_air", 0)) == 1, "Expected Sanctuary Advisor wave_air voice line")

	audio.reset_stats()
	sim.coop_mission.seek_clock(sim, 939.5)
	sim.step_ticks(2 * sim.TICK_RATE)
	assert(int(audio.sfx_counts.get("coop_drop_alert", 0)) == 1, "Expected coop_drop_alert SFX on Central Sanctuary drop blitz")
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:wave_drop", 0)) == 1, "Expected Sanctuary Advisor wave_drop voice line")

	# 6. Lantern Temple under direct attack & 24:40 (1,480s) Final Three-Front Climax Wave
	sim.step_ticks(3 * sim.TICK_RATE)
	audio.reset_stats()
	temple["hp"] = float(temple["hp"]) - 120.0
	sim.step_ticks(2)
	assert(int(audio.sfx_counts.get("alert_under_attack", 0)) >= 1, "Expected alert_under_attack SFX when Lantern Temple takes fire")
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:temple_damaged", 0)) == 1, "Expected Sanctuary Advisor temple_damaged voice line")

	audio.reset_stats()
	sim.coop_mission.seek_clock(sim, 1479.5)
	sim.step_ticks(2 * sim.TICK_RATE)
	assert(int(audio.sfx_counts.get("coop_wave_incoming", 0)) >= 1, "Expected coop_wave_incoming SFX on 24:40 Final Climax Wave")
	assert(int(audio.dialogue_counts.get("sanctuary_advisor:wave_final", 0)) == 1, "Expected Sanctuary Advisor wave_final voice line")

	# 7. 26:00 Co-op Victory (for Guest Seat 2 as well!) & Co-op Defeat stingers
	audio.reset_stats()
	audio.local_player_id = 2
	sim.coop_mission.seek_clock(sim, 1559.5)
	sim.step_ticks(2 * sim.TICK_RATE)
	assert(int(audio.sfx_counts.get("match_victory", 0)) == 1, "Expected match_victory SFX on Co-op 26:00 victory for Seat 2")

	assert(sim.load_scenario_dict(coop_scen).ok)
	audio.reset_stats()
	audio.local_player_id = 1
	sim.surrender(1)
	assert(int(audio.sfx_counts.get("match_defeat", 0)) == 1, "Expected match_defeat SFX on Co-op defeat")
	sim.reset_state(515, 64.0, 64.0)

func _test_matriarch_vaelis_voice_and_spawn() -> void:
	var minimums := {
		"spawn": 3,
		"revive": 3,
		"ready": 2,
		"select": 6,
		"move": 5,
		"attack": 6,
		"ability": 4,
		"vaelis_assimilation_aura": 2,
		"vaelis_immobilization_wave": 3,
	}
	for cat in minimums.keys():
		var lines: Array = data.get_unit_dialogues("matriarch_vaelis", cat)
		assert(lines.size() >= int(minimums[cat]), "Expected >= %d matriarch_vaelis '%s' lines, got %d" % [int(minimums[cat]), cat, lines.size()])
		audio.reset_stats()
		var seen_cat: Dictionary = {}
		for _i in range(lines.size()):
			var res: Dictionary = audio.play_unit_dialogue("matriarch_vaelis", cat, true)
			assert(not res.is_empty(), "Expected matriarch_vaelis '%s' dialogue to play" % cat)
			seen_cat[str(res["id"])] = true
		assert(seen_cat.size() == lines.size(), "Expected all %d matriarch_vaelis '%s' lines to cycle" % [lines.size(), cat])

	# Verify 4:00 (240s) Brood Matriarch Vaelis emergence announces "Your Queen has arisen!" globally
	var coop: Node = root.get_node("RTSCoop")
	var cfg_vaelis := {
		"1": {"commander_id": "matriarch_vaelis", "prestige": 0, "mastery": [[15, 15], [15, 15], [15, 15]]},
		"2": {"commander_id": "marshal_vale", "prestige": 0, "mastery": [[15, 15], [15, 15], [15, 15]]},
	}
	audio.local_player_id = 1
	assert(coop.start_match("medium", 0, 612, false, cfg_vaelis), "Expected Vaelis Co-op match to start")
	for u in sim.units.values():
		if int(u.get("owner", 0)) in [1, 2] and bool(u.get("is_structure", false)):
			u["max_hp"] = 500000.0
			u["hp"] = 500000.0
	audio.reset_stats()
	sim.coop_mission.seek_clock(sim, 239.5)
	sim.step_ticks(8)
	assert(int(audio.dialogue_counts.get("matriarch_vaelis:spawn", 0)) == 0, "Vaelis should not announce spawn before 4:00")
	sim.step_ticks(sim.TICK_RATE)
	assert(int(audio.dialogue_counts.get("matriarch_vaelis:spawn", 0)) == 1, "Expected Vaelis spawn announcement at 4:00")
	assert(audio.last_spoken_line_id == "matriarch_vaelis_spawn_1", "Expected first emergence line matriarch_vaelis_spawn_1, got %s" % audio.last_spoken_line_id)
	assert(audio.last_spoken_text == "Your Queen has arisen!", "Expected 'Your Queen has arisen!', got '%s'" % audio.last_spoken_text)
	assert(int(audio.sfx_counts.get("brood_egg_hatch", 0)) == 1, "Expected brood_egg_hatch emergence stinger")
	assert(int(audio.sfx_counts.get("archon_ready", 0)) == 1, "Expected archon_ready psionic emergence stinger")

	var vaelis_unit: Dictionary = {}
	for u in sim.units.values():
		if str(u.get("unit_type", "")) == "matriarch_vaelis":
			vaelis_unit = u
			break
	assert(not vaelis_unit.is_empty(), "Expected spawned Brood Matriarch Vaelis unit")

	# Verify commanding Vaelis (select, move, attack) & casting Q/W/E/R hero abilities play her voice lines
	audio.reset_stats()
	var sel_res: Dictionary = audio.play_character_dialogue(vaelis_unit, "select", true)
	assert(str(sel_res.get("id", "")).begins_with("matriarch_vaelis_select_"), "Expected Vaelis select line")
	var mov_res: Dictionary = audio.play_character_dialogue(vaelis_unit, "move", true)
	assert(str(mov_res.get("id", "")).begins_with("matriarch_vaelis_move_"), "Expected Vaelis move line")
	var atk_res: Dictionary = audio.play_character_dialogue(vaelis_unit, "attack", true)
	assert(str(atk_res.get("id", "")).begins_with("matriarch_vaelis_attack_"), "Expected Vaelis attack line")

	# Verify mixed army selection (Skitterling/Drift Sac spawned before Vaelis) prioritizes Hero Vaelis for primary_type & voice_unit
	var skit: Dictionary = sim.spawn_unit("skitterling", 1, (vaelis_unit["pos"] as Vector2) + Vector2(2.5, 0.0))
	var sac: Dictionary = sim.spawn_unit("drift_sac", 1, (vaelis_unit["pos"] as Vector2) + Vector2(-2.5, 0.0))
	var battle_ui: Node = load("res://scenes/RTSMain.tscn").instantiate()
	battle_ui.local_player = 1
	var typed_sel: Array[int] = [int(skit["tag"]), int(sac["tag"]), int(vaelis_unit["tag"])]
	battle_ui.selected_tags = typed_sel
	assert(battle_ui.primary_type() == "matriarch_vaelis", "Expected hero matriarch_vaelis to lead mixed selection command card")
	assert(str(battle_ui.voice_unit("move").get("unit_type", "")) == "matriarch_vaelis", "Expected voice_unit to pick matriarch_vaelis in mixed army")
	battle_ui.active_type = "drift_sac"
	assert(str(battle_ui.voice_unit("attack").get("unit_type", "")) == "matriarch_vaelis", "Expected voice_unit fallback to matriarch_vaelis when active subgroup has no attack voice")
	battle_ui.free()

	audio.reset_stats()
	var leap_pt: Vector2 = (vaelis_unit["pos"] as Vector2) + Vector2(6.0, 0.0)
	assert(sim.issue_command([int(vaelis_unit["tag"])], "vaelis_leaping_strike", leap_pt).ok, "Expected Rending Leap cast to succeed")
	assert(int(audio.dialogue_counts.get("matriarch_vaelis:ability", 0)) == 1, "Expected Vaelis ability voice line on Rending Leap")

	assert(sim.issue_command([int(vaelis_unit["tag"])], "vaelis_assimilation_aura").ok, "Expected Assimilation Aura cast to succeed")
	assert(int(audio.dialogue_counts.get("matriarch_vaelis:vaelis_assimilation_aura", 0)) == 1, "Expected Vaelis assimilation aura voice line")

	vaelis_unit["vaelis_wave_ready"] = 0
	vaelis_unit["cd_vaelis_immobilization_wave"] = 0
	assert(sim.issue_command([int(vaelis_unit["tag"])], "vaelis_immobilization_wave").ok, "Expected Immobilization Wave cast to succeed")
	assert(int(audio.dialogue_counts.get("matriarch_vaelis:vaelis_immobilization_wave", 0)) == 1, "Expected Vaelis Immobilization Wave ultimate voice line")

	# Verify 60s Revival also announces her revival voice line to allied Seat 2 as well!
	audio.local_player_id = 2
	audio.reset_stats()
	sim._remove_destroyed_unit(vaelis_unit)
	sim.step_ticks(2)
	sim.coop_mission.seek_clock(sim, sim.sim_time + 59.5)
	sim.step_ticks(sim.TICK_RATE)
	assert(int(audio.dialogue_counts.get("matriarch_vaelis:revive", 0)) == 1, "Expected Vaelis 60s revival voice announcement audible to allied Seat 2")
	assert(audio.last_spoken_line_id == "matriarch_vaelis_revive_1", "Expected matriarch_vaelis_revive_1 on revival")
	coop.leave()
	audio.local_player_id = 1
	sim.reset_state(516, 64.0, 64.0)
