extends SceneTree

const Mission = preload("res://scripts/engine/RTSCoopMission.gd")
const Wire = preload("res://scripts/network/RTSWire.gd")
var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")
	var coop := root.get_node("RTSCoop")
	var replay := root.get_node("RTSReplay")
	var scenario: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(coop.MISSION_PATH))
	scenario.merge({"difficulty": "brutal", "seed": 501, "paused": true}, true)
	if not sim.load_scenario_dict(scenario).ok:
		printerr("Could not load The Lantern Vault.")
		quit(1)
		return
	var temple: Dictionary = sim.units[sim.match_state.temple_tag]
	var initial_temple_hp: float = temple.hp
	sim.coop_mission._spawn_vault_borer(sim, "SW", 1, temple)
	var boss_tag: int = sim.coop_mission.active_boss_tags[0]
	var boss: Dictionary = sim.units[boss_tag]
	var boss_spawn_pos: Vector2 = boss.pos
	_check(boss.is_immobile and is_zero_approx(float(boss.speed)) and boss_spawn_pos.distance_to(sim.coop_mission.lanes["SW"].battery) < 1.0,
		"The Vault Borer spawns directly at its fixed spoke fissure spot with zero movement speed")
	_check(not sim.issue_command([boss_tag], "move", temple.pos).ok and boss.orders.is_empty(),
		"The Vault Borer rejects movement orders")
	sim.step_ticks(1)
	var warnings: Array = sim.pending_borer_blasts()
	if warnings.is_empty():
		printerr("The Vault Borer did not warn at spawn.")
		quit(1)
		return
	var first: Dictionary = warnings[0]
	_check(first.pos == temple.pos and first.get("temple_target", false) and int(first.starts) - sim.tick == Mission.BORER_WARNING_SECONDS * sim.TICK_RATE,
		"The first blast gives the Lantern Temple a full warning")
	_check(sim.active_borer_blasts().is_empty() and sim._active_weapon(boss).is_empty(), "The warning has no instant damage or ordinary weapon fire")
	var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	var live_borer_markers: Array = battle.active_vault_borers()
	_check(live_borer_markers.size() == 1 and int(live_borer_markers[0].tag) == boss_tag,
		"The special Vault Borer map indicator appears immediately when the Vault Borer spawns")
	if battle.world_3d:
		_check(battle._jump_to_attack_pin(battle.world_to_minimap(boss.pos))
			and battle.world_3d.get_focus().distance_to(boss.pos) < 1.0,
			"Clicking the Vault Borer indicator on the minimap focuses the camera on the boss")
	var markers: Array = battle._area_attack_warnings()
	_check(markers.size() == 1 and markers[0].remaining == Mission.BORER_WARNING_SECONDS
		and markers[0].radius == Mission.BORER_BLAST_RADIUS, "The battlefield shows the radius and countdown from the scheduled blast")
	var world: Node3D = battle.world_3d
	var snapshot: Dictionary = bytes_to_var(coop._pack_state().decompress_dynamic(32 * 1024 * 1024, FileAccess.COMPRESSION_DEFLATE))
	_check(snapshot.match.borer_blasts == warnings, "The co-op snapshot carries the blast position and timing to both players")

	var checkpoint: Dictionary = sim.capture_replay_checkpoint()
	if world:
		_check_temple_projectile(sim, world, first, temple, initial_temple_hp)
	else:
		sim.step_ticks(int(first.starts) - sim.tick - 1)
		_check(temple.hp == initial_temple_hp, "The temple takes no damage before impact")
		sim.step_ticks(1)
	var bolt_damage := 2.0 * float(boss.coop_damage_multiplier)
	_check(is_equal_approx(temple.hp, initial_temple_hp - bolt_damage), "The temple loses only one bolt's HP on impact")
	var impact_digest := Wire.digest(sim)
	sim.restore_replay_checkpoint(checkpoint)
	sim.step_ticks(int(first.starts) - sim.tick)
	_check(Wire.digest(sim) == impact_digest, "Rewinding through the warning reproduces the impact")

	boss = sim.units[boss_tag]
	_check((boss.pos as Vector2).is_equal_approx(boss_spawn_pos),
		"The Vault Borer never moves from its spawn spot across warning and storm cycles")
	temple = sim.units[sim.match_state.temple_tag]
	sim.step_ticks(int(boss.borer_blast_ready_tick) - sim.tick - 1)
	var temple_after_first: float = temple.hp
	_check(is_equal_approx(temple_after_first, initial_temple_hp - bolt_damage), "Later storm pulses do not drain additional temple HP")
	var spot: Vector2 = boss.pos + Vector2(14, 0)
	var attacker: Dictionary = sim.spawn_unit("howitzer", 1, spot)
	var idle: Dictionary = sim.spawn_unit("rifleman", 1, boss.pos + Vector2(2, 0))
	var ally_air: Dictionary = sim.spawn_unit("kestrel_interceptor", 2, spot + Vector2(0, 4))
	var building: Dictionary = sim.spawn_unit("silo", 2, spot + Vector2(0, -5))
	var raider: Dictionary = sim.spawn_unit("rift_reaver", 3, spot + Vector2(4, 0))
	for unit in [attacker, idle, ally_air, building, raider]:
		unit.hold_fire = true
	sim._apply_damage_to_target(attacker, boss, 10.0, {}, 1.0, true)
	sim.step_ticks(1)
	var retaliation: Dictionary = sim.pending_borer_blasts()[0]
	_check(retaliation.pos == attacker.pos and retaliation.pos != idle.pos and not retaliation.get("temple_target", false),
		"Retaliation targets the actual attacker without launching a Temple projectile")
	attacker.pos = spot + Vector2(24, 0)
	var unit_health := [attacker.hp, ally_air.hp, building.hp, raider.hp + raider.shields]
	sim.step_ticks(int(retaliation.starts) - sim.tick)
	_check(attacker.hp == unit_health[0] and temple.hp == temple_after_first, "The warning stays fixed and the attacker can dodge it")
	_check(ally_air.hp < unit_health[1] and building.hp < unit_health[2] and raider.hp + raider.shields < unit_health[3],
		"The impact damages air units, structures, and raiders in the marked area")
	var building_after_impact: float = building.hp
	sim.step_ticks(sim.TICK_RATE)
	_check(building.hp < building_after_impact, "The storm keeps dealing damage after the first pulse")
	sim.step_ticks(int(boss.borer_blast_ready_tick) - sim.tick)
	var next: Dictionary = sim.pending_borer_blasts()[0]
	_check(next.pos == temple.pos and next.get("temple_target", false), "The next blast returns to the temple once attacks stop")
	if world:
		world.set_focus(next.source.pos, 84.0)
		world._sync_flight_fx(0.0)
		_check(world._borer_projectile_nodes.any(func(node): return node.visible), "A later Temple attack launches another bolt")
	sim._apply_damage_to_target(attacker, boss, 20000.0, {}, 1.0, true)
	sim.step_ticks(1)
	_check(sim.pending_borer_blasts().is_empty() and sim.match_state.borer_blasts.is_empty(), "Destroying a Borer cancels its pending warning")
	_check(battle.active_vault_borers().is_empty() and Mission.active_vault_borers(sim.units).is_empty(),
		"The Vault Borer map indicator disappears as soon as the Vault Borer dies")
	if world:
		world._sync_flight_fx(0.0)
		_check(not world._borer_projectile_nodes.any(func(node): return node.visible), "Canceling a Borer attack hides its bolt")
	battle.free()
	_check_borer_targeting(sim, temple)

	var recorded: Dictionary = replay.build_replay_payload()
	var setup: Dictionary = recorded.get("setup", {})
	_check(setup.get("borer_storm_blasts", false) and setup.get("borer_air_targetable", false)
		and setup.get("side_borer_sites", false) and setup.get("borer_temple_impact_damage", false)
		and setup.get("expanded_borer_schedule", false), "New co-op replays record the Borer rules, sites, and schedule")
	var legacy_setup := setup.duplicate(true)
	legacy_setup.erase("side_borer_sites")
	legacy_setup.erase("borer_temple_impact_damage")
	legacy_setup.erase("expanded_borer_schedule")
	var legacy := {"kind": "coop", "setup": legacy_setup}
	if replay.start_playback(legacy).ok:
		var legacy_boss_events: Array = sim.coop_mission.schedule.filter(func(event): return event.has("bosses"))
		_check(legacy_boss_events.map(func(event): return event.at) == [495.0, 825.0, 1350.0],
			"An older co-op replay keeps its original three boss events")
		var legacy_temple: Dictionary = sim.units[sim.match_state.temple_tag]
		sim.coop_mission._spawn_vault_borer(sim, "NW", 1, legacy_temple)
		var legacy_borer: Dictionary = sim.units[sim.coop_mission.active_boss_tags.back()]
		_check(legacy_borer.pos == sim.coop_mission.lanes["NW"].battery, "Older replays with storm blasts keep the original Borer position")
		var legacy_hp: float = legacy_temple.hp
		sim.step_ticks(1 + (Mission.BORER_WARNING_SECONDS + Mission.BORER_STORM_SECONDS) * sim.TICK_RATE)
		_check(is_equal_approx(legacy_temple.hp, legacy_hp - 225.0 * float(legacy_borer.coop_damage_multiplier)),
			"Older replays still apply each storm pulse to the temple")
	else:
		_check(false, "The previous co-op replay loads")
	_check(replay.start_playback({"kind": "coop", "setup": {}}).ok and not sim.match_state.borer_storm_blasts
		and not sim.match_state.get("borer_air_targetable", true), "The oldest replays use the original Borer attacks")
	_check(replay.start_playback(recorded).ok and sim.match_state.side_borer_sites and sim.match_state.expanded_borer_schedule,
		"New replays restore the side sites and expanded schedule")
	replay.stop_playback()
	_check_side_borer_routes(sim)
	_check_borer_schedule(sim, scenario, 501, {495.0: ["SW"], 825.0: ["SE"], 1015.0: ["NW"], 1350.0: ["NW", "SE"]})
	_check_borer_schedule(sim, scenario, 502, {495.0: ["SW"], 825.0: ["SE"], 945.0: ["NW"], 1200.0: ["SW"], 1350.0: ["NW", "SE"]})
	print("Vault Borer blast checks: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _check_temple_projectile(sim: Node, world: Node3D, blast: Dictionary, temple: Dictionary, start_hp: float) -> void:
	world.set_focus(blast.source.pos, 84.0)
	world._sync_flight_fx(0.0)
	var shot: Node3D = world._borer_projectile_nodes[0] if not world._borer_projectile_nodes.is_empty() else null
	_check(shot != null and shot.visible and Vector2(shot.position.x, shot.position.z).distance_to(blast.source.pos) < 3.0,
		"The bolt launches from the Borer")
	var contact: Vector3 = world._temple_projectile_contact(temple.pos)
	sim.step_ticks(int(blast.starts) - sim.tick - sim.TICK_RATE)
	world.set_focus(temple.pos, 64.0)
	world._sync_flight_fx(0.0)
	_check(shot != null and shot.visible and shot.position.distance_to(contact) > 4.0,
		"The bolt is still in flight a second before impact")
	sim.step_ticks(sim.TICK_RATE - 1)
	world._sync_flight_fx(0.0)
	_check(shot != null and shot.visible and shot.position.distance_to(contact) < 0.2 and temple.hp == start_hp,
		"The bolt reaches the temple just before damage")
	sim.step_ticks(1)
	world._sync_flight_fx(0.0)
	var flash: bool = world.active_fx.any(func(fx): return fx.get("origin") == contact and fx.get("col") == world.BORER_IMPACT_COLOR)
	_check(shot != null and not shot.visible and flash, "The traveling bolt becomes a purple impact flash at the temple")

func _check_borer_targeting(sim: Node, temple: Dictionary) -> void:
	sim.coop_mission._spawn_vault_borer(sim, "SW", 1, temple)
	var borer: Dictionary = sim.units[sim.coop_mission.active_boss_tags.back()]
	var fighter: Dictionary = sim.spawn_unit("kestrel_interceptor", 1, borer.pos + Vector2(8.0, 0.0))
	var assault: Dictionary = sim.spawn_unit("kestrel_assault", 2, borer.pos + Vector2(0.0, -8.0))
	var ground: Dictionary = sim.spawn_unit("rift_reaver", 3, borer.pos + Vector2(8.0, 5.0))
	assault.hold_fire = true
	ground.hold_fire = true
	sim._refresh_vision()
	_check(borer.flight_height == 0.0 and not sim.can_attack(fighter, ground), "The Borer remains grounded and other ground units stay out of Kestrel fighter targeting")
	_check(sim.issue_command([fighter.tag], "attack_target", borer.pos, borer.tag).ok, "The airborne Kestrel accepts a direct attack order on the Borer")
	sim.step_ticks(sim.TICK_RATE)
	_check(fighter.damage_dealt > 0.0, "The airborne Kestrel's missiles damage the Borer")
	assault.hold_fire = false
	_check(sim.issue_command([assault.tag], "attack_target", borer.pos, borer.tag).ok, "Kestrel assault mode still accepts a direct attack on the Borer")
	sim.step_ticks(sim.TICK_RATE)
	_check(assault.damage_dealt > 0.0, "Kestrel assault mode still damages the Borer")

func _check_side_borer_routes(sim: Node) -> void:
	var temple: Dictionary = sim.units[sim.match_state.temple_tag]
	temple.max_hp = 100000.0
	temple.hp = temple.max_hp
	var routes := {
		"NW": [Vector2(78, 77), Vector2(166, 161)],
		"SE": [Vector2(420, 417), Vector2(322, 318)],
	}
	var squads := {}
	for lane_id in routes:
		var lane: Dictionary = sim.coop_mission.lanes[lane_id]
		# The causeway rocks are cleared by the time these bosses are scheduled.
		for unit in sim.units.values():
			if unit.get("id") == lane.rock_id:
				sim._remove_destroyed_unit(unit)
		for i in range(3):
			sim.coop_mission._spawn_vault_borer(sim, lane_id, 1, temple)
			var borer: Dictionary = sim.units[sim.coop_mission.active_boss_tags.back()]
			_check(borer.pos.distance_to(lane.battery) > 50.0
				and not sim._is_point_blocked_by_static(borer.pos, borer.radius, false, borer.tag),
				"%s Borer %d spawns on open ground farther down the lane" % [lane_id, i + 1])
		var squad: Array[Dictionary] = []
		for offset in [Vector2.ZERO, Vector2(2, 0), Vector2(0, 2), Vector2(2, 2)]:
			var raider: Dictionary = sim.spawn_unit("breacher", 3, routes[lane_id][0] + offset)
			raider.hold_fire = true
			squad.append(raider)
		sim.issue_command(squad.map(func(unit): return unit.tag), "move", routes[lane_id][1])
		squads[lane_id] = squad
	sim.step_ticks(42 * sim.TICK_RATE)
	for lane_id in routes:
		_check(squads[lane_id].all(func(unit): return unit.pos.distance_to(routes[lane_id][1]) < 10.0),
			"The %s ground squad reaches the far side with all Borers alive" % lane_id)
	_check(Mission.active_vault_borers(sim.units).size() == 6, "All side Borers are still alive while the squads pass")

func _check_borer_schedule(sim: Node, source: Dictionary, seed_value: int, expected: Dictionary) -> void:
	var scenario := source.duplicate(true)
	scenario.seed = seed_value
	if not sim.load_scenario_dict(scenario).ok:
		_check(false, "Load the Borer schedule for seed %d" % seed_value)
		return
	var mission: Mission = sim.coop_mission
	var boss_times: Array = mission.schedule.filter(func(event): return event.has("bosses")).map(func(event): return event.at)
	_check(boss_times == expected.keys(), "Pattern %s schedules exactly its expected Borer events" % sim.match_state.pattern)
	var lane_ids: Array = mission.lanes.keys()
	for seconds in expected:
		mission.seek_clock(sim, seconds - sim.TICK_DT)
		var first_tag: int = sim.next_tag
		sim.step_ticks(1)
		var spawned := Mission.active_vault_borers(sim.units).filter(func(borer): return borer.tag >= first_tag)
		var lanes := spawned.map(func(borer): return lane_ids[borer.coop_wave_front])
		_check(lanes == expected[seconds], "Pattern %s spawns %s together at %d:%02d" %
			[sim.match_state.pattern, expected[seconds], int(seconds) / 60, int(seconds) % 60])

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		printerr("FAIL: ", message)
