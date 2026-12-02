extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	for difficulty in ["casual", "normal", "hard", "brutal"]:
		sim.start_campaign(Campaign.REDSTONE, difficulty)
		var mission = sim.campaign.frontier
		sim.tick = 30 * sim.TICK_RATE - 1
		sim.step_ticks(1)
		check("redstone_warning" in sim.campaign.cue_history and not mission.lava_active, "%s: warning precedes the opening surge" % difficulty)
		sim.tick = 60 * sim.TICK_RATE - 9
		sim.step_ticks(8)
		check(not mission.lava_active, "%s: low ground stays safe until 1:00" % difficulty)
		sim.step_ticks(1)
		check(mission.lava_active, "%s: first surge begins at 1:00" % difficulty)
		sim.tick = 85 * sim.TICK_RATE - 1
		sim.step_ticks(1)
		check(not mission.lava_active, "%s: opening surge clears after 25 seconds" % difficulty)
		var interval: int = {"casual": 300, "normal": 300, "hard": 270, "brutal": 240}[difficulty]
		check(mission._lava_at == (85 + interval) * sim.TICK_RATE, "%s: repeat interval is preserved" % difficulty)
	_test_waves()
	_test_cache_routes()
	if DisplayServer.get_name() != "headless":
		await _test_jetpack_render()
	print("Redstone mission: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _test_waves() -> void:
	sim.start_campaign(Campaign.REDSTONE, "normal")
	var base: Dictionary = sim.campaign._named(sim, "map_312")
	var first_tag: int = sim.next_tag
	var combat := {"contact": false}
	var on_attack := func(attacker: Dictionary, target: Dictionary, _weapon: Dictionary, _shields: bool):
		if attacker.tag >= first_tag and attacker.owner == 2 and target.owner == 1:
			combat.contact = true
	sim.weapon_attack.connect(on_attack)
	for seconds in [60, 85]:
		sim.tick = seconds * sim.TICK_RATE - 1
		sim.step_ticks(1)
	sim.tick = 125 * sim.TICK_RATE - 1
	sim.step_ticks(1)
	var raiders: Array = sim.units.values().filter(func(unit): return unit.tag >= first_tag and unit.owner == 2)
	check(raiders.size() == 4, "Normal opening raid spawns four enemies")
	for _second in 65:
		if combat.contact:
			break
		sim.step_ticks(sim.TICK_RATE)
	check(combat.contact, "Opening raid reaches and attacks the player's defenders")
	sim.weapon_attack.disconnect(on_attack)
	var next_tag: int = sim.next_tag
	sim.tick = 265 * sim.TICK_RATE - 1
	sim.step_ticks(1)
	check(sim.units.values().filter(func(unit): return unit.tag >= next_tag and unit.owner == 2).size() == 4, "A second Normal raid launches after the repeat delay")
	sim.tick = 385 * sim.TICK_RATE - 1
	sim.step_ticks(1)
	next_tag = sim.next_tag
	sim.tick = 405 * sim.TICK_RATE - 1
	sim.step_ticks(1)
	check(sim.next_tag == next_tag, "Raid launch waits while low ground is flooded")
	sim.tick = 410 * sim.TICK_RATE - 1
	sim.step_ticks(1)
	check(sim.units.values().filter(func(unit): return unit.tag >= next_tag and unit.owner == 2).size() == 4, "The delayed raid launches when lava clears")

func _test_cache_routes() -> void:
	sim.start_campaign(Campaign.REDSTONE, "normal")
	var mission = sim.campaign.frontier
	mission._jetpack_intro = true
	for unit in sim.units.values().duplicate():
		if unit.owner == 1 and unit.unit_type == "ridge_scout":
			sim._remove_destroyed_unit(unit)
	var origin := Vector2(76, 123)
	var near: Array[int] = []
	for index in mission._caches.size():
		var cache: Array = mission._caches[index]
		var point := Vector2(cache[0][0], cache[0][1])
		if point.distance_to(Vector2(63, 121)) <= 30.0:
			near.append(index)
	check(near.size() == 2, "Both opening resource caches remain near the base")
	var walkers: Array[int] = []
	for kind in ["rifleman", "pioneer"]:
		var unit: Dictionary = sim.spawn_unit(kind, 1, origin)
		walkers.append(unit.tag)
	for index in near:
		var point := Vector2(mission._caches[index][0][0], mission._caches[index][0][1])
		check(sim.issue_command(walkers, "move", point).ok, "Ordinary troops can attempt to approach the rock shelf")
		sim.step_ticks(10 * sim.TICK_RATE)
		check(not mission._claimed.has(index), "Ordinary troops cannot collect cliff cache %d from below" % index)
	var scout: Dictionary = sim.spawn_unit("ridge_scout", 1, origin)
	for index in near:
		var point := Vector2(mission._caches[index][0][0], mission._caches[index][0][1])
		check(sim.issue_command([scout.tag], "move", point).ok, "Scout accepts an ordinary move onto the cache shelf")
		for _second in 12:
			if mission._claimed.has(index):
				break
			sim.step_ticks(sim.TICK_RATE)
		check(mission._claimed.has(index), "Jetpack Scout crosses the cliff and collects the cache")
	sim.start_campaign(Campaign.REDSTONE, "normal")
	mission = sim.campaign.frontier
	sim.step_ticks(20 * sim.TICK_RATE)
	check("redstone_jetpacks" in sim.campaign.cue_history, "Engineer introduces jetpacks before the lava warning")
	check(sim.campaign.cue_history.count("redstone_jetpacks") == 1, "Jetpack introduction plays once")
	check(mission._claimed.has(18) and mission._claimed.has(37), "Opening demonstration shows both cache pickups")

func _test_jetpack_render() -> void:
	var battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	await process_frame
	sim.start_campaign(Campaign.REDSTONE, "normal")
	sim.paused = true
	await process_frame
	for pressed in [true, false]:
		root.push_input(preload("res://scripts/RTSGameInput.gd").from_request({"type": "key", "key": "Space", "pressed": pressed}), true)
	await process_frame
	var selected: Array[int] = []
	var jumping := false
	for _frame in 192:
		sim.step_ticks(4)
		battle.world_3d.sync_3d_entities(selected, 0.0625)
		for unit in sim.units.values():
			if unit.owner == 1 and unit.unit_type == "ridge_scout":
				var model: Node3D = battle.world_3d.unit_nodes.get(unit.tag)
				if model != null and model.has_meta("scout_animation"):
					jumping = jumping or model.get_meta("scout_animation").current_animation == "jump"
		await process_frame
		if sim.tick == 10 * sim.TICK_RATE:
			var path := OS.get_environment("RTS_REDSTONE_SCREENSHOT")
			if not path.is_empty():
				root.get_texture().get_image().save_png(path)
	check(jumping, "Rendered demonstration plays the jetpack jump animation over the cliff")
	check(FileAccess.file_exists("res://assets/audio/campaign/redstone_jetpacks.wav"), "Engineer introduction has its own spoken narration")
	battle.queue_free()
	await process_frame
