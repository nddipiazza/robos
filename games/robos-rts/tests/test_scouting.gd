extends SceneTree

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
		printerr(label)

func _run() -> void:
	await process_frame
	var sim = root.get_node("SimEngine")
	sim.load_scenario_dict({"fog_of_war": true, "paused": true, "units": [
		{"id": "scout", "type": "pioneer", "owner": 1, "x": 16, "y": 20},
		{"id": "outpost", "type": "colony_hub", "owner": 2, "x": 72, "y": 20},
		{"id": "guard", "type": "pioneer", "owner": 2, "x": 76, "y": 20},
	]})
	var tags: Array = sim.units.keys()
	var scout: Dictionary = sim.units[tags[0]]
	var outpost: Dictionary = sim.units[tags[1]]
	var guard: Dictionary = sim.units[tags[2]]
	check(not sim.can_see_unit(1, outpost) and not sim.can_see_unit(2, scout), "Sight must start separately for both players")
	check(sim.get_observation(1).units.size() == 1 and sim.get_observation(0).units.size() == 3, "Player observation must omit hidden targets")
	sim.issue_command([scout.tag], "move", Vector2(24, 20))
	var rejected: Dictionary = sim.issue_command([scout.tag], "attack_target", Vector2.ZERO, guard.tag)
	check(rejected.accepted == 0 and scout.orders[0].type == "move", "Blind focus fire must fail without clearing orders")
	var ai = load("res://scripts/engine/RTSSkirmishAI.gd").new()
	var commander = root.get_node("RTSCommanderAI")
	var soldier: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(16, 24))
	sim.match_state.starts = [{"x": 40, "y": 32}, {"x": 72, "y": 20}]
	var ai_state := {}
	ai._attack(1, [soldier], ai_state, true)
	check(soldier.orders.is_empty(), "The commander must pan to select the army before giving it an order")
	sim.step_ticks(16)
	ai._attack(1, [soldier], ai_state, true)
	check(not soldier.orders.is_empty() and soldier.orders[0].target_pos == Vector2(40, 32), "AI may click unexplored ground to scout a candidate site")
	scout.pos = Vector2(64, 20)
	sim.vision.update(sim.units, sim.tick)
	check(sim.can_see_unit(1, outpost) and sim.can_see_unit(1, guard), "Scout must reveal both types of enemy")
	check(commander.observed_enemy_buildings(1).is_empty(), "Faction vision alone must not add off-camera intelligence")
	var camera_order: Dictionary = commander.issue_order([soldier.tag], "attack_target", outpost.pos, outpost.tag)
	check(not camera_order.ok and camera_order.get("camera_pending", false), "A visible contact outside the camera must wait for the pan")
	check(not commander.is_on_camera(1, outpost.pos), "The commander cannot act while its camera is panning")
	check(not commander.is_on_camera(2, outpost.pos), "The two commanders have independent cameras")
	sim.step_ticks(16)
	check(commander.observed_enemy_buildings(1).size() == 1, "The commander identifies the building once it is in view")
	ai._attack(1, [soldier], ai_state, true)
	var firing_reach: float = soldier.radius + outpost.radius + sim.weapon_range_against(soldier, outpost)
	check(soldier.orders[0].type == "attack_move" and soldier.orders[0].target_pos.distance_to(outpost.pos) <= firing_reach, "AI targets the base or its firing approach once an allied scout reveals it")
	var accepted: Dictionary = commander.issue_order([scout.tag], "attack_target", Vector2.ZERO, guard.tag)
	check(accepted.get("accepted", 0) == 1, "The AI can focus fire once both faction vision and camera focus are present")
	var last_position: Vector2 = guard.pos
	guard.pos = Vector2(108, 20)
	sim.vision.update(sim.units, sim.tick)
	check(not commander.issue_order([soldier.tag], "attack_target", guard.pos, guard.tag).ok, "An off-camera target that returns to fog cannot be targeted")
	var blind_cast: Dictionary = commander.issue_order([soldier.tag], "recon_sweep", guard.pos)
	check(not blind_cast.ok and not blind_cast.get("camera_pending", false), "Ground abilities require faction vision before requesting camera focus")
	sim.step_ticks(1)
	check(scout.orders[0].type == "attack_move" and scout.orders[0].target_pos == last_position, "Lost targets must fall back to their observed location")
	scout.pos = Vector2(16, 20)
	sim.vision.update(sim.units, sim.tick)
	check(sim.remembered_buildings(1).size() == 1, "Remember buildings only after scouting")
	sim.units.erase(outpost.tag)
	sim.vision.update(sim.units, sim.tick)
	check(sim.remembered_buildings(1).size() == 1, "A hidden demolition must not erase the scouting record")
	scout.pos = Vector2(64, 20)
	sim.vision.update(sim.units, sim.tick)
	check(sim.remembered_buildings(1).is_empty(), "Revisiting an empty site must clear the old marker")
	sim.load_scenario_file("frontier-hunters")
	check(sim.vision != null, "Frontier Hunters enables fog by default")
	check(sim.get_observation(1).match.assigned_starts.size() == 1, "The player view must not reveal the enemy spawn slot")
	check(sim.get_observation(1).vision.last_seen_buildings.is_empty(), "New matches must clear scouting history")
	sim.load_legacy_scenario()
	check(sim.vision == null and sim.get_observation(1).units.size() == sim.units.size(), "Legacy scenarios keep the original visibility")
	_test_building_snapshot(sim)
	_test_construction_in_fog(sim)
	_test_town_hall_placement(sim)
	print("Scouting integration checks: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)

func _test_building_snapshot(sim: Node) -> void:
	sim.load_scenario_dict({"fog_of_war": true, "paused": true, "map": {"width": 96, "height": 64}})
	var scout: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(60, 20))
	var turret: Dictionary = sim.spawn_unit("sentry_turret", 2, Vector2(64, 20), "", 0.5)
	var concealed: Dictionary = sim.spawn_unit("sentry_turret", 2, Vector2(68, 21))
	concealed["cloaked"] = true
	turret.facing = 0.7
	sim._refresh_vision()
	check(sim.can_see_unit(1, turret) and not sim.can_see_unit(1, concealed), "The scout sees the construction site and needs detection to see the cloaked turret")
	scout.pos = Vector2(16, 20)
	sim._refresh_vision()
	turret.build_progress = 1.0
	turret.facing = 1.2
	sim._refresh_vision()
	var memory: Array = sim.get_observation(1).vision.last_seen_buildings
	check(memory.size() == 1 and memory[0].tag == turret.tag and memory[0].build_progress == 0.5
		and memory[0].facing == 0.7 and memory[0].model_type == "sentry_turret", "Fog remembers only the visible structure and its last observed construction state")
	scout.pos = Vector2(60, 20)
	sim._refresh_vision()
	check(sim.remembered_buildings(1).is_empty(), "A visible building replaces its snapshot")
	scout.pos = Vector2(16, 20)
	sim._refresh_vision()
	memory = sim.remembered_buildings(1)
	check(memory.size() == 1 and memory[0].build_progress == 1.0 and memory[0].facing == 1.2, "Rescouting refreshes the snapshot")

func _test_construction_in_fog(sim: Node) -> void:
	var site := Vector2(64, 30)
	var occupied := Vector2(61, 40)
	var vent := Vector2(72, 24)
	var unknown := Vector2(99, 55)
	sim.load_scenario_dict({"fog_of_war": true, "paused": true, "decor": false, "map": {"width": 112, "height": 72},
		"players": {"1": {"crystal": 400}}, "resources": [{"type": "aether_vent", "x": vent.x, "y": vent.y}]})
	var builder: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(22, 27))
	var scout: Dictionary = sim.spawn_unit("pioneer", 1, site)
	sim._refresh_vision()
	check(sim.can_see_position(1, site) and sim.can_see_position(1, vent), "The scout sees the construction site and vent")
	scout.pos = Vector2(22, 40)
	sim._refresh_vision()
	check(not sim.can_see_position(1, site) and not sim.can_see_position(1, vent), "The sites are back under fog")
	var enemy: Dictionary = sim.spawn_unit("silo", 2, occupied)
	sim._refresh_vision()

	var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	check(battle.placement_for("silo", site).ok and not sim.is_build_tile_blocked(site, 1), "The build preview accepts explored ground in fog")
	var gas: Dictionary = battle.placement_for("aether_tap", vent + Vector2(1, 0))
	check(gas.ok and gas.pos == vent, "The preview snaps to an explored aether vent in fog")
	check(not battle.placement_for("silo", unknown).ok, "The build preview rejects unexplored ground")
	check(not sim.can_see_unit(1, enemy) and battle.placement_for("silo", occupied).ok, "The preview does not reveal a hidden enemy building")
	check(sim.issue_command([scout.tag], "build_silo", occupied).ok, "A worker can approach an explored site with a hidden blocker")

	battle.selected_tags.assign([builder.tag])
	battle.pending_ability = "build_silo"
	battle._execute_pending_ability_at(unknown, false)
	check(builder.orders.is_empty() and battle.pending_ability.is_empty(), "Clicking unexplored ground cancels placement and leaves the worker idle")
	battle.pending_ability = "build_silo"
	battle._execute_pending_ability_at(site, false)
	check(not builder.orders.is_empty() and builder.orders[0].target_pos == site, "Clicking explored ground sends the Pioneer to the site")
	sim.step_ticks(14 * sim.TICK_RATE)
	check(sim.units.values().any(func(unit): return unit.owner == 1 and unit.unit_type == "silo" and unit.pos == site),
		"The Pioneer places the foundation after reaching the site")
	check(scout.orders.is_empty() and not sim.units.values().any(func(unit): return unit.owner == 1 and unit.unit_type == "silo" and unit.pos == occupied)
		and sim.players[1].crystal == 300, "The hidden blocker prevents construction once discovered without spending crystal")
	battle.free()

func _test_town_hall_placement(sim: Node) -> void:
	sim.load_scenario_dict({"paused": true, "decor": false, "map": {"width": 112, "height": 80},
		"players": {"1": {"crystal": 1000}}})
	var mineral: Dictionary = sim.spawn_resource("crystal_field", Vector2(40, 25))
	var vent: Dictionary = sim.spawn_resource("aether_vent", Vector2(40, 58))
	var builder: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(55, 26))
	var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	battle.selected_tags.assign([builder.tag])
	battle.pending_ability = "build_colony_hub"

	var mineral_site := Vector2(50, 25)
	var gas_site := Vector2(50, 58)
	for point in [mineral_site, gas_site, Vector2(49.5, 34.5)]:
		var preview: Dictionary = battle.placement_for("colony_hub", point)
		check(not preview.ok and preview.reason.begins_with("Leave three tiles"),
			"The preview explains why the Hub footprint is too close to the deposit")
		battle.pending_ability = "build_colony_hub"
		battle._execute_pending_ability_at(point, false)
		check(not sim.issue_command([builder.tag], "build_colony_hub", point).ok and builder.orders.is_empty() and battle.pending_ability.is_empty(),
			"Neither the build click nor a direct command queues a Hub inside the buffer")
	check(sim.players[1].crystal == 1000, "Rejected Hub placements cost no crystal")
	check(sim.can_place_structure("silo", mineral_site) and sim.can_place_structure("aether_tap", vent.pos),
		"Silos and extractors retain their own placement rules")
	mineral.amount = 0
	check(sim.can_place_structure("colony_hub", mineral_site), "Depleted crystal fields release their buffer")
	mineral.amount = 1500

	var clear_site := Vector2(53, 25)
	check(battle.placement_for("colony_hub", clear_site).ok, "The preview accepts a Hub beyond the buffer")
	battle.pending_ability = "build_colony_hub"
	battle._execute_pending_ability_at(clear_site, false)
	sim.step_ticks(sim.TICK_RATE)
	check(sim.units.values().any(func(unit): return unit.unit_type == "colony_hub" and unit.pos == clear_site)
		and sim.players[1].crystal == 600, "A legal Hub build click starts a paid foundation")
	battle.free()
