extends SceneTree

const Mission = preload("res://scripts/engine/RTSCoopMission.gd")
const Mutators = preload("res://scripts/engine/RTSCoopMutators.gd")
const TEMPLATE = "res://scenarios/lantern-vault-ravine.jsonld"

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")

	# 1. Brutal+ Mutator Budget & Pair Score Verification
	for intensity in range(1, 7):
		var seen: Dictionary = {}
		var bracket: Vector2i = Mutators.BUDGETS[intensity - 1]
		for sample in 32:
			var roll := Mutators.roll(intensity, sample * 101)
			var ids: Array = []
			var base_points := 0
			for effect in roll.mutators:
				check(effect.id not in ids, "A roll never repeats the same mutator.")
				ids.append(effect.id)
				base_points += effect.rating
			seen[",".join(ids)] = true
			check(ids.size() >= 2 and ids.size() <= Mutators.MAX_MUTATORS[intensity - 1], "Intensity should cap the number of effects.")
			check(Mutators.score(ids) == roll.score and roll.score >= base_points, "Roll score must include pair interactions.")
			check(roll.score >= bracket.x and roll.score <= bracket.y, "Rolled challenge must fit its intensity.")
		check(seen.size() > 1, "Every tier should have multiple possible rolls.")
		check(Mutators.roll(intensity, 947) == Mutators.roll(intensity, 947), "Seed should reproduce the roll.")
	check(Mutators.score(["seismic_rams", "twin_sieges"]) == 11, "Objective threats compound their individual ratings.")

	# 2. 480x480 Broken-Wheel Geometry, Starting Economy, & Difficulty Scaling
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEMPLATE))
	data.seed = 81
	var expected_first_wave := {"easy": 270, "medium": 240, "hard": 210, "brutal": 180}
	var expected_speed := {"easy": 1.4, "medium": 1.4, "hard": 1.4, "brutal": 1.4}
	data.difficulty = "brutal_plus"
	data.intensity = 1
	check(sim.load_scenario_dict(data).ok, "Brutal+ scenario loads with gas rocks.")
	_check_expansion_vent_rocks(sim, 1000.0)
	_check_objective_vision(sim)
	var objective_vision: Dictionary = data.objective_vision
	data.objective_vision = {}
	data.expansion_vent_rocks = false
	check(sim.load_scenario_dict(data).ok, "Legacy replay setup can load without gas rocks.")
	check(sim.units.values().all(func(u): return not u.has("covered_vent_tag")), "Legacy setup preserves the original expansion layout.")
	check(not sim.can_see_position(1, Vector2(252, 164)) and not sim.can_see_position(2, Vector2(120, 116)),
		"Legacy setup retains the earlier fog coverage.")
	data.objective_vision = objective_vision
	data.erase("expansion_vent_rocks")
	for difficulty in ["easy", "medium", "hard", "brutal"]:
		data.difficulty = difficulty
		data.intensity = 0
		check(sim.load_scenario_dict(data).ok, "Scenario should load on " + difficulty)
		var state: Dictionary = sim.match_state
		check(is_equal_approx(sim.sim_speed, float(expected_speed[difficulty])), "Engine speed matches SC2 Co-op spec on " + difficulty)
		check(int(state.hold_until) == 1560, "Every difficulty uses the 26:00 (1,560s) mission clock.")
		check(int(state.next_wave_at) == int(expected_first_wave[difficulty]), "First wave timestamp matches difficulty on " + difficulty)
		check(is_equal_approx(float(state.temple_max_hp), 5000.0), "Lantern Temple has 5,000 HP baseline.")
		check(state.bonus_total == 3 and state.bonus_destroyed == 0 and (state.revealed_monoliths as Array).is_empty(), "Three Rift Monoliths start hidden in fog of war.")
		_check_expansion_vent_rocks(sim, 1000.0 if difficulty in ["hard", "brutal"] else 500.0)
		if difficulty == "easy":
			_check_broken_wheel_geometry_and_starts(sim)
			_check_lane_rock_breaches(sim)
		elif difficulty == "brutal":
			_check_lane_rock_breaches(sim, true)

	# 3. Brutal 26:00 Script Verification (SW Waves, 8:15 Vault Borer, 9:00 NW/SE Rock Breakers + Monolith Reveal, Storm Defense, Creep, NE Chasm + Drops, 22:30 Double Boss, 24:40 Tech 7 Climax, 26:00 Victory)
	data.difficulty = "brutal"
	data.intensity = 0
	data.seed = 82 # Pattern B
	check(sim.load_scenario_dict(data).ok, "Brutal scenario loads cleanly.")
	var temple: Dictionary = sim.units[sim.match_state.temple_tag]
	var enemy_faction := str(sim.match_state.get("enemy_faction", ""))
	check(enemy_faction in ["humans", "monsters", "aliens"] and sim.players[3].faction == enemy_faction, "Single enemy race rolled at 0:00.")

	# 3a. Rift Monolith proximity discovery (< 37.5 world units = 15 tiles) & <50% HP Psionic Storm defense
	var mono_sw: Dictionary = sim.units.values().filter(func(u): return str(u.get("id", "")) == "monolith_sw")[0]
	check(is_equal_approx(float(mono_sw.max_hp), 6000.0) and is_equal_approx(float(mono_sw.max_shields), 0.0), "Brutal Rift Monolith has 6,000 HP and 0 shields.")
	var scout: Dictionary = sim.spawn_unit("kestrel_interceptor", 1, mono_sw.pos + Vector2(14.0, 0.0))
	sim.step_ticks(2 * sim.TICK_RATE)
	check(int(mono_sw.tag) in (sim.match_state.revealed_monoliths as Array) and (sim.match_state.revealed_monoliths as Array).size() == 1, "Approaching within 15 tiles reveals that Rift Monolith on the minimap.")
	check(sim.canticle_storms.is_empty(), "Rift Monolith stays passive above 50% HP.")
	var storm_center: Vector2 = mono_sw.pos - Vector2(13.0, 0.0)
	scout.pos = mono_sw.pos + Vector2(6.0, 0.0)
	scout.hold_fire = true
	var squad_tags: Array[int] = []
	var offsets := [Vector2(-4, 0), Vector2(4, 0), Vector2(0, -3), Vector2(0, 3)]
	for i in offsets.size():
		var soldier: Dictionary = sim.spawn_unit("kestrel_interceptor", 1 + i % 2, storm_center + offsets[i])
		soldier.hold_fire = true
		squad_tags.append(soldier.tag)
	mono_sw.hp = 2400.0
	sim.step_ticks(3 * sim.TICK_RATE)
	var storms: Array = sim.canticle_storms
	check(storms.size() == 1 and storms[0].source.tag == mono_sw.tag
		and storms[0].pos.is_equal_approx(storm_center), "The wounded Rift Monolith centers its storm on the clustered squads from both players.")
	check(not storms.is_empty() and scout.pos.distance_to(storms[0].pos) > sim.canticle_storm_radius(), "The isolated scout is outside the storm.")
	sim.units.erase(scout.tag)
	for tag in squad_tags:
		sim.units.erase(tag)
	sim.step_ticks(6 * sim.TICK_RATE)
	check(sim.canticle_storms.is_empty(), "The Monolith holds its next storm while no player units are in range.")
	mono_sw.hp = 6000.0

	temple.max_hp = 500000.0
	temple.hp = temple.max_hp

	# 3b. 3:00 (180s) Wave 1 enters on the SW Main Ramp; the side rocks remain untouched.
	sim.coop_mission.seek_clock(sim, 178.0)
	sim.step_ticks(5 * sim.TICK_RATE)
	var nw_rock: Dictionary = sim.units.values().filter(func(u): return str(u.get("id", "")) == "nw_lane_rock")[0]
	var se_rock: Dictionary = sim.units.values().filter(func(u): return str(u.get("id", "")) == "se_lane_rock")[0]
	check(sim.match_state.wave == 1 and is_equal_approx(float(nw_rock.hp), 2000.0) and is_equal_approx(float(se_rock.hp), 2000.0), "Wave 1 comes up SW while NW and SE 2,000 HP lane rocks stay untouched.")
	check(sim.players[1].crystal_collected > 0 and sim.players[2].crystal_collected > 0, "Both main bases harvest crystal smoothly.")
	_check_moving_wave_marker(sim)

	# 3c. Outer enemy spoke base static-defense creep (and halting when cleared)
	var before_sw_creep := int(sim.coop_mission.lane_creep_cursor["SW"])
	sim.coop_mission.seek_clock(sim, 224.0)
	sim.step_ticks(4 * sim.TICK_RATE)
	check(int(sim.coop_mission.lane_creep_cursor["SW"]) > before_sw_creep, "Living outer enemy spoke bases creep static defenses forward along the lane.")

	# 3d. 8:15 (495s) Wave 6 + First Vault Borer (1,000 Shields / 3,000 HP)
	_clear_mobile_raiders(sim)
	sim.coop_mission.seek_clock(sim, 493.0)
	sim.step_ticks(4 * sim.TICK_RATE)
	var borers_815: Array = sim.units.values().filter(func(u): return u.unit_type == "vault_borer" and u.hp > 0.0)
	check(not borers_815.is_empty() and is_equal_approx(float(borers_815[0].max_hp), 3000.0) and is_equal_approx(float(borers_815[0].max_shields), 1000.0), "8:15 spawns the 1st Vault Borer with 1,000 Shields / 3,000 HP.")

	# 3e. 9:00 (540s) Side-Rock Breakers attack NW/SE 2,000 HP lane rocks (emitting rock_attacked red ping!), +1/+1 upgrades activate, and all 3 Rift Monoliths auto-reveal!
	_clear_mobile_raiders(sim)
	var rock_pings: Array[int] = [0]
	var rock_cb := func(_rtag: int, atk_owner: int, _rpos: Vector2) -> void:
		if atk_owner == 3:
			rock_pings[0] += 1
	sim.rock_attacked.connect(rock_cb)
	sim.coop_mission.seek_clock(sim, 538.0)
	sim.step_ticks(26 * sim.TICK_RATE)
	sim.rock_attacked.disconnect(rock_cb)
	check((sim.match_state.revealed_monoliths as Array).size() == 3, "All 3 Rift Monoliths auto-reveal on the minimap at 9:00.")
	check(int(sim.players[3].upgrades.get("infantry_weapons", 0)) >= 1, "Enemy +1/+1 upgrades come online at 9:00.")
	var nw_damaged: bool = not sim.units.has(nw_rock.tag) or float(sim.units[nw_rock.tag].hp) < 2000.0
	var se_damaged: bool = not sim.units.has(se_rock.tag) or float(sim.units[se_rock.tag].hp) < 2000.0
	check(nw_damaged or se_damaged, "9:00 Side-Rock Breaker waves automatically engage the 2,000 HP NW/SE lane rocks.")
	check(rock_pings[0] > 0, "Enemy rock-breaker waves emit rock_attacked signal for red minimap & world pings (count=%d)." % rock_pings[0])

	# 3f. 15:00 (900s) NE Broken Bridge chasm flyers + flying Rift Nemesis + 15:40 (940s) Central Hub drop pods/transports/warp-ins
	_clear_mobile_raiders(sim)
	sim.coop_mission.seek_clock(sim, 898.0)
	sim.step_ticks(6 * sim.TICK_RATE)
	var nemeses: Array = sim.units.values().filter(func(u): return u.unit_type == "rift_nemesis" and u.hp > 0.0)
	check(not nemeses.is_empty() and float(nemeses[0].flight_height) > 0.0, "15:00 NE Broken Bridge phase launches airborne Rift Nemesis hybrids across the void chasm.")
	sim.coop_mission.seek_clock(sim, 938.0)
	var first_drop_tag: int = sim.next_tag
	sim.step_ticks(7 * sim.TICK_RATE)
	var hub_drops: Array = sim.units.values().filter(func(u): return u.tag >= first_drop_tag and u.owner == 3 and not u.is_structure and u.pos.distance_to(Vector2(242, 238)) < 130.0)
	check(not hub_drops.is_empty(), "15:40 Central Hub drop phase deploys enemy drop squads directly onto the plateau drop zones.")
	check(not hub_drops.is_empty() and hub_drops.all(func(u): return u.get("coop_wave_id", 0) > 0 and u.get("coop_wave_front", -1) >= sim.coop_mission.lanes.size()),
		"Delayed drop squads and transports retain their event and landing-zone assignments.")

	# 3g. 22:30 (1,350s) Simultaneous Double Vault Borer cross-fire (2,000 Shields / 5,000 HP)
	_clear_mobile_raiders(sim)
	sim.coop_mission.seek_clock(sim, 1348.0)
	sim.step_ticks(5 * sim.TICK_RATE)
	var double_borers: Array = sim.units.values().filter(func(u): return u.unit_type == "vault_borer" and u.hp > 0.0)
	check(double_borers.size() >= 2 and is_equal_approx(float(double_borers[0].max_hp), 5000.0) and is_equal_approx(float(double_borers[0].max_shields), 2000.0), "22:30 spawns simultaneous double Vault Borers (2,000 Shields / 5,000 HP) on NW and SE.")

	check(Mission.active_wave_front_positions(sim.units).size() == 2,
		"Two sides of the same wave receive individual pins for their escorts and bosses.")

	# 3h. 24:40 (1,480s) Three-Front Climax + Major Hybrids, then 26:00 (1,560s) Victory Trigger!
	_clear_mobile_raiders(sim)
	sim.coop_mission.seek_clock(sim, 1478.0)
	sim.step_ticks(5 * sim.TICK_RATE)
	var majors: Array = sim.units.values().filter(func(u): return u.unit_type in ["rift_behemoth", "rift_dominator"] and u.hp > 0.0)
	check(majors.size() >= 2, "24:40 Final Three-Front Climax Wave includes multiple Major Hybrids.")
	sim.coop_mission.seek_clock(sim, 1558.0)
	sim.step_ticks(4 * sim.TICK_RATE)
	check(sim.match_state.status == "finished" and sim.match_state.reason == "temple_activated" and sim.player_won(1) and sim.player_won(2), "Surviving to 26:00 triggers shared victory.")
	_check_temple_defeat(sim, data)

	# 4. Solo Launch + AI Partner Macro From (1 Hub, 12 Pioneers, 50 Crystal, 0 Aether)
	var coop := root.get_node("RTSCoop")
	var ai := root.get_node("RTSCommanderAI")
	check(coop.can_start() and coop.start_match("easy", 0, 512), "Solo commander can launch The Lantern Vault with an AI partner.")
	check(sim.match_state.get("ai_seats") == [2] and ai.is_coop_partner(2), "Seat 2 is controlled by the RTS AI engine.")
	sim.step_ticks(110 * sim.TICK_RATE)
	var p2_structs: Array = sim.units.values().filter(func(u): return u.owner == 2 and u.is_structure)
	var p2_army: Array = sim.units.values().filter(func(u): return u.owner == 2 and not u.is_structure and not u.is_worker)
	check(p2_structs.size() >= 2 and (not p2_army.is_empty() or sim.players[2].units_trained > 0), "AI Partner expands from 1 Hub + 12 Pioneers + 50 Crystal to build structures and train troops.")

	# 4b. Verify AI Partner Howitzers emplace at their guard post and do NOT oscillate siege/unsiege!
	var test_gun: Dictionary = sim.spawn_unit("howitzer", 2, Vector2(202.0, 288.0))
	var gun_tag: int = int(test_gun.tag)
	var siege_toggles: Array[int] = [0]
	var toggle_cb := func(u: Dictionary, abil: String, _pos: Vector2) -> void:
		if int(u.get("tag", 0)) == gun_tag and abil in ["emplace", "mobilize"]:
			siege_toggles[0] += 1
	sim.ability_triggered.connect(toggle_cb)
	sim.step_ticks(45 * sim.TICK_RATE)
	sim.ability_triggered.disconnect(toggle_cb)
	check(sim.units.has(gun_tag) and sim.units[gun_tag].unit_type == "howitzer_emplaced" and siege_toggles[0] == 1,
		"AI Partner Howitzer emplaces once at its defensive post and stays emplaced without siege/unsiege oscillation (toggles=%d)." % siege_toggles[0])

	check(sim.surrender(1).ok and sim.match_state.status == "finished", "Solo commander surrender ends the match.")

	# 5. Watch AI Play Mode (Dual Autonomous AI Commanders + Spectator State)
	check(coop.start_match("medium", 0, 615, true), "Spectator can launch The Lantern Vault in Watch AI Play mode.")
	check(coop.watching_ai and bool(sim.match_state.get("watching_ai", false)), "Watch AI Play sets watching_ai flag on RTSCoop and match_state.")
	check(sim.match_state.get("ai_seats") == [1, 2] and ai.is_coop_partner(1) and ai.is_coop_partner(2), "Both Seat 1 and Seat 2 are controlled by autonomous AI Commanders.")
	sim.step_ticks(120 * sim.TICK_RATE)
	for pid in [1, 2]:
		var ai_structs: Array = sim.units.values().filter(func(u): return u.owner == pid and u.is_structure)
		var ai_army: Array = sim.units.values().filter(func(u): return u.owner == pid and not u.is_structure and not u.is_worker)
		check(ai_structs.size() >= 2 and (not ai_army.is_empty() or sim.players[pid].units_trained > 0), "Watch AI Commander %d builds structures and trains combat troops autonomously." % pid)

	# Advance to 5:30 (330s) and verify both AI Commanders clear their expansion rocks and build their natural expansion Colony Hub!
	sim.step_ticks(210 * sim.TICK_RATE)
	var remaining_exp_rocks: Array = sim.units.values().filter(func(u): return str(u.get("id", "")) in ["exp_north_rock", "exp_east_rock"] and float(u.get("hp", 0.0)) > 0.0)
	check(remaining_exp_rocks.is_empty(), "Both AI Commanders clear exp_north_rock and exp_east_rock (remaining=%d)." % remaining_exp_rocks.size())
	for pid in [1, 2]:
		var exp_site := Vector2(246.0, 152.0) if pid == 1 else Vector2(328.0, 234.0)
		var ai_hubs: Array = sim.units.values().filter(func(u): return u.owner == pid and u.unit_type == "colony_hub")
		var has_expo_hub: bool = ai_hubs.any(func(h): return (h.pos as Vector2).distance_to(exp_site) < 6.0)
		check(ai_hubs.size() >= 2 and has_expo_hub, "AI Commander %d builds its natural expansion Colony Hub at %s (hubs=%d)." % [pid, exp_site, ai_hubs.size()])

	sim.sim_speed = 4.0
	check(coop.can_restart() and coop.restart_mission(616), "Restart mission reloads Watch AI Play mid-mission.")
	check(sim.tick == 0 and coop.watching_ai and is_equal_approx(sim.sim_speed, 4.0) and ai.is_coop_partner(1) and ai.is_coop_partner(2), "Restart mission in Watch AI Play resets tick to 0 while preserving watching_ai, speed, and both AI Commanders.")

	check(coop.start_match("hard", 0, 617, false), "Commander can launch Hard Co-op with AI Partner.")
	sim.step_ticks(30 * sim.TICK_RATE)
	check(sim.tick > 0 and coop.restart_mission(618), "Restart mission reloads playable Co-op mid-mission.")
	check(sim.tick == 0 and not coop.watching_ai and str(sim.match_state.get("difficulty", "")) == "hard" and not ai.is_coop_partner(1) and ai.is_coop_partner(2), "Restart mission in playable Co-op resets tick to 0 while preserving difficulty and AI Partner seat.")

	# 6. Partner / Commander Structure Elimination Game Over
	# Spawn non-elimination structures (projected_power_matrix, brood_growth_node) for Seat 2, then destroy Seat 2's real structures -> immediate Game Over!
	sim.spawn_unit("projected_power_matrix", 2, Vector2(246.0, 292.0))
	sim.spawn_unit("brood_growth_node", 2, Vector2(252.0, 296.0))
	for u in sim.units.values():
		if int(u.owner) == 2 and Mission.qualifies_for_coop_survival(u):
			u.hp = 0.0
	sim.step_ticks(2)
	check(sim.match_state.status == "finished" and int(sim.match_state.winner) == 3
		and str(sim.match_state.reason) == "partner_structures_destroyed"
		and int(sim.match_state.get("eliminated_seat", 0)) == 2
		and not sim.player_won(1) and not sim.player_won(2),
		"Losing all partner qualifying structures ends Co-op immediately in Defeat even when Temple and Player 1 base survive.")

	# Symmetry check: Seat 1 losing all structures also ends the Co-op match in Defeat (Seat 1 is Seat 2's partner).
	check(coop.restart_mission(619), "Restart Co-op after partner structure elimination defeat.")
	for u in sim.units.values():
		if int(u.owner) == 1 and Mission.qualifies_for_coop_survival(u):
			u.hp = 0.0
	sim.step_ticks(2)
	check(sim.match_state.status == "finished" and int(sim.match_state.winner) == 3
		and str(sim.match_state.reason) == "all_structures_destroyed"
		and int(sim.match_state.get("eliminated_seat", 0)) == 1
		and not sim.player_won(1) and not sim.player_won(2),
		"Losing all Player 1 qualifying structures also ends Co-op immediately in Defeat.")

	sim.load_default_scenario()
	check(not coop.watching_ai and sim.is_hostile(1, 2) and sim.match_state.mode == "1p_vs_ai", "Returning to skirmish resets watching_ai and restores standard 1v1 hostility.")
	if failures.is_empty():
		print("PASS: 480x480 Broken-Wheel terrain grid, 12-worker/50-crystal start, rock-gated SW/NW/SE spokes, 3 storm-defended Rift Monoliths, 26:00 race-archetype director, Hub drops, escalating Vault Borers, AI Partner, and Watch AI Play verified!")
	quit(0 if failures.is_empty() else 1)

func _check_temple_defeat(sim, scenario: Dictionary) -> void:
	check(sim.load_scenario_dict(scenario).ok, "Reload The Lantern Vault for the temple defeat check.")
	var temple: Dictionary = sim.units[sim.match_state.temple_tag]
	var raider: Dictionary = sim.spawn_unit("rifleman", 3, temple.pos + Vector2(8, 0))
	var results := [0]
	var on_finished := func() -> void: results[0] += 1
	sim.match_finished.connect(on_finished)

	check(sim._execute_weapon_hit(raider, temple) and sim.match_state.status == "playing", "A nonlethal hit leaves the mission running.")
	temple.hp = 1.0
	var impact_tick: int = sim.tick
	check(sim._execute_weapon_hit(raider, temple) and not sim.units.has(temple.tag), "The lethal weapon hit removes the temple.")
	check(sim.match_state.status == "finished" and sim.match_state.reason == "temple_destroyed"
		and sim.match_state.finished_tick == impact_tick and sim.match_state.temple_hp == 0.0
		and sim.match_state.winner == 3 and not sim.player_won(1) and not sim.player_won(2) and results[0] == 1,
		"Destroying the temple immediately signals defeat for both commanders.")
	sim.step_ticks(4)
	check(sim.tick == impact_tick and results[0] == 1, "Temple defeat stops the clock and emits a single result.")
	sim.match_finished.disconnect(on_finished)

	check(sim.load_scenario_dict(scenario).ok, "Reload The Lantern Vault for the activation cutoff check.")
	sim.coop_mission.seek_clock(sim, float(sim.match_state.hold_until) - sim.TICK_DT)
	sim.units.erase(sim.match_state.temple_tag)
	sim.step_ticks(1)
	check(sim.match_state.status == "finished" and sim.match_state.reason == "temple_destroyed",
		"A missing temple takes priority over activation at the hold timer cutoff.")

func _check_objective_vision(sim) -> void:
	var outside_side_ramp := Vector2(120, 116)
	var outer_base := Vector2(52, 52)
	var rock: Dictionary = sim.units.values().filter(func(unit): return unit.id == "nw_lane_rock")[0]
	var scout: Dictionary = sim.spawn_unit("rifleman", 3, outside_side_ramp)
	sim._refresh_vision()
	for player in [1, 2]:
		check(sim.can_see_position(player, Vector2(252, 164)) and sim.can_see_position(player, Vector2(173, 307)),
			"The temple shares live sight beyond the sanctuary and down the main ramp.")
		check(sim.can_see_unit(player, scout) and sim.can_see_position(player, Vector2(361, 355)),
			"The intact side ramps share live sight with both commanders.")
		check(sim.has_explored_position(player, outer_base) and not sim.can_see_position(player, outer_base),
			"Outer enemy bases remain under fog on the explored terrain.")
	scout.cloaked = true
	check(not sim.can_see_unit(1, scout), "Landmark sight does not reveal cloaked enemies.")
	scout.cloaked = false
	sim._apply_mutation_damage(rock, rock.hp)
	sim._refresh_vision()
	for player in [1, 2]:
		check(sim.has_explored_position(player, outside_side_ramp) and not sim.can_see_unit(player, scout),
			"The northwest approach returns to explored fog when its rocks break.")
		check(not sim.remembered_buildings(player).any(func(building): return building.tag == rock.tag),
			"Destroyed rocks do not leave a ghost model in the fog.")
		check(sim.can_see_position(player, Vector2(361, 355)), "The intact southeast rocks still grant sight.")

func _check_expansion_vent_rocks(sim, expected_hp: float) -> void:
	var rocks: Array = sim.units.values().filter(func(u): return u.has("covered_vent_tag"))
	check(rocks.size() == 4, "Each expansion has two independently covered vents.")
	var covered_tags: Dictionary = {}
	for rock in rocks:
		var vent: Dictionary = sim.resources.get(rock.covered_vent_tag, {})
		check(vent.get("resource_type") == "aether_vent" and str(vent.get("id", "")).begins_with("exp_") and rock.pos == vent.get("pos"), "Gas rocks sit on expansion vents.")
		check(rock.hp == expected_hp and rock.max_hp == expected_hp, "An expansion vent rock starts with %.0f HP on %s." % [expected_hp, sim.match_state.difficulty])
		check(not sim.can_place_structure("aether_tap", rock.pos), "An intact rock blocks its vent.")
		covered_tags[rock.covered_vent_tag] = true
	check(covered_tags.size() == 4, "The blocked vents are distinct.")
	var starting_vents: Array = sim.resources.values().filter(func(r): return r.resource_type == "aether_vent" and not str(r.id).begins_with("exp_"))
	check(starting_vents.size() == 4 and starting_vents.all(func(r): return sim.can_place_structure("aether_tap", r.pos)), "Both starting bases have two clear vents.")
	if sim.match_state.difficulty != "medium":
		return
	var allied_unit: Dictionary = sim.units.values().filter(func(u): return u.owner == 1 and u.is_worker)[0]
	for index in rocks.size():
		var rock: Dictionary = rocks[index]
		sim._apply_damage_to_target(allied_unit, rock, expected_hp, {}, 1.0, true)
		check(not sim.units.has(rock.tag) and sim.can_place_structure("aether_tap", rock.pos), "Clearing %s opens its vent for extraction." % rock.id)
		if index + 1 < rocks.size():
			check(not sim.can_place_structure("aether_tap", rocks[index + 1].pos), "Clearing one rock leaves the next vent covered.")

func _check_broken_wheel_geometry_and_starts(sim) -> void:
	check(sim.map_width == 480.0 and sim.map_height == 480.0 and sim.terrain_grid != null, "Map uses the 480x480 (192x192 SC2 tile) RTSTerrainGrid.")
	var temple: Dictionary = sim.units[sim.match_state.temple_tag]
	check(is_equal_approx(sim.get_elevation_at(temple.pos), 2.0), "Central Sanctuary Hub sits on Cliff Level 2 (+2.0 elevation).")
	check(is_equal_approx(sim.get_elevation_at(Vector2(100, 380)), 0.0), "Wheel spokes sit on Cliff Level 1 (0.0 elevation, 2.0 units below plateau).")
	check(sim.is_water_at(Vector2(342, 138)), "Northeast Broken Bridge gap is a Cliff Level 0 void chasm blocking ground units.")
	check(not sim.can_place_structure("silo", temple.pos + Vector2(9.0, 0.0)), "Decorative sanctuary plaza around the Lantern Temple blocks building placement.")
	check(sim.can_place_structure("silo", Vector2(188, 226)) and sim.can_place_structure("silo", Vector2(252, 290)), "Both main bases have wide open buildable plateau ground.")

	for pid in [1, 2]:
		check(sim.players[pid].crystal == 50 and sim.players[pid].aether == 0, "Player %d starts with 50 Crystal and 0 Aether." % pid)
		var hubs: Array = sim.units.values().filter(func(u): return u.owner == pid and u.unit_type == "colony_hub")
		var workers: Array = sim.units.values().filter(func(u): return u.owner == pid and u.is_worker)
		var combat: Array = sim.units.values().filter(func(u): return u.owner == pid and not u.is_structure and not u.is_worker)
		check(hubs.size() == 1 and workers.size() == 12 and combat.is_empty(), "Player %d starts with only 1 Colony Hub, 12 Pioneers, and 0 pre-built combat units." % pid)

	var temple_cell: Vector2i = sim._find_nearest_walkable_cell(sim.astar_grid, temple.pos, temple.pos)
	var sw_cell := Vector2i(int(24.0 / sim.PATH_CELL_SIZE), int(456.0 / sim.PATH_CELL_SIZE))
	check(sim.astar_grid.get_point_path(sw_cell, temple_cell).is_empty(), "The main ramp rocks seal the southwest ground route at mission start.")
	var nw_cell := Vector2i(int(24.0 / sim.PATH_CELL_SIZE), int(24.0 / sim.PATH_CELL_SIZE))
	var se_cell := Vector2i(int(456.0 / sim.PATH_CELL_SIZE), int(456.0 / sim.PATH_CELL_SIZE))
	var ne_cell := Vector2i(int(454.0 / sim.PATH_CELL_SIZE), int(26.0 / sim.PATH_CELL_SIZE))
	check(sim.astar_grid.get_point_path(nw_cell, temple_cell).is_empty(), "NW Spoke is sealed by nw_lane_rock (2,000 HP) at 0:00.")
	check(sim.astar_grid.get_point_path(se_cell, temple_cell).is_empty(), "SE Spoke is sealed by se_lane_rock (2,000 HP) at 0:00.")
	check(sim.astar_grid.get_point_path(ne_cell, temple_cell).is_empty(), "NE Broken Bridge chasm has no ground path to the Central Hub.")

	for pair in [[Vector2(114, 110), Vector2(174, 56)], [Vector2(124, 356), Vector2(70, 316)], [Vector2(368, 364), Vector2(440, 344)]]:
		var branch_path: Array = sim.compute_smooth_path(pair[0], pair[1], 0.85)
		check(not branch_path.is_empty() and branch_path[-1].distance_to(pair[1]) < 14.0, "Perpendicular spoke branch reaches Rift Monolith pocket at %s." % pair[1])

func _check_moving_wave_marker(sim) -> void:
	var raiders: Array = sim.units.values().filter(func(u): return u.get("coop_wave_id", 0) == 1)
	var initial := Mission.active_wave_front_positions(sim.units)
	check(raiders.size() > 1 and initial.size() == 1, "The first wave has unit membership and one pin despite the standing raider garrisons.")
	if raiders.size() < 2 or initial.size() != 1:
		return
	sim.step_ticks(3 * sim.TICK_RATE)
	var moving := Mission.active_wave_front_positions(sim.units)
	check(moving.size() == 1 and moving[0].distance_to(initial[0]) > 2.0, "The pin moves as the first wave marches toward the temple.")
	var survivor: Dictionary = raiders.pop_back()
	for raider in raiders:
		raider.hp = 0.0
		sim._remove_destroyed_unit(raider)
	var last := Mission.active_wave_front_positions(sim.units)
	check(last.size() == 1 and last[0].is_equal_approx(survivor.pos), "The pin follows the last survivor after the other wave members die.")
	survivor.hp = 0.0
	sim._remove_destroyed_unit(survivor)
	check(Mission.active_wave_front_positions(sim.units).is_empty(), "The last death removes the pin even though the raider garrisons remain alive.")

func _check_lane_rock_breaches(sim, main_ramp: bool = false) -> void:
	var first_hits := {}
	var destroyed_at := {}
	var on_rock_hit := func(tag: int, owner: int, _pos: Vector2) -> void:
		if owner == 3 and sim.units.has(tag) and not first_hits.has(tag):
			first_hits[tag] = sim.sim_time
	var on_destroyed := func(unit: Dictionary) -> void:
		if first_hits.has(unit.tag):
			destroyed_at[unit.tag] = sim.sim_time
	sim.rock_attacked.connect(on_rock_hit)
	sim.unit_destroyed.connect(on_destroyed)
	var rocks: Array = sim.units.values().filter(func(unit):
		var id := str(unit.get("id", ""))
		return id.ends_with("_lane_rock") and (id in Mission.MAIN_RAMP_ROCK_IDS) == main_ramp)
	check(rocks.size() == 2, "The breach test starts with two rock piles.")
	var start := float(sim.match_state.next_wave_at) - 1.0 if main_ramp else 538.0
	sim.coop_mission.seek_clock(sim, start)
	sim.step_ticks((48 if main_ramp else 31) * sim.TICK_RATE)
	sim.rock_attacked.disconnect(on_rock_hit)
	sim.unit_destroyed.disconnect(on_destroyed)

	for rock in rocks:
		var duration := float(destroyed_at.get(rock.tag, INF)) - float(first_hits.get(rock.tag, 0.0))
		check(duration > 0.0 and duration <= 6.0, "Raiders break %s within six game seconds of their first hit (%.2fs)." % [rock.id, duration])
	var temple: Dictionary = sim.units[sim.match_state.temple_tag]
	if main_ramp:
		check(sim.match_state.wave == 1 and sim.units.values().any(func(unit):
			return unit.get("coop_wave_id", 0) == 1 and unit.pos.distance_to(temple.pos) < 78.0),
			"The first wave alone breaches the rocks and advances up the main ramp.")
	var entries := [Vector2(24, 456)] if main_ramp else [Vector2(24, 24), Vector2(456, 456)]
	for entry in entries:
		var path: Array = sim.compute_smooth_path(entry, temple.pos, 0.85)
		check(not path.is_empty() and path[-1].distance_to(temple.pos) < 18.0, "Destroyed lane rocks open a path from %s to the Lantern Temple." % entry)

func _clear_mobile_raiders(sim) -> void:
	var tags: Array[int] = []
	for u in sim.units.values():
		if int(u.owner) == 3 and not bool(u.is_structure) and not bool(u.is_worker):
			tags.append(int(u.tag))
	for t in tags:
		sim.units.erase(t)
