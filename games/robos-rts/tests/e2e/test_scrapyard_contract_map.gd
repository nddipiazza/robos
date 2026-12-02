extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	sim = root.get_node("SimEngine")
	if not sim.start_campaign(Campaign.CONTRACT, "normal").ok:
		printerr("Scrapyard Contract failed to load")
		quit(1)
		return
	var contract = sim.campaign.contract
	var hub := _unit("operation_hub")
	var camp := _unit("mercenary_hub")
	var fortress := _unit("rival_fortress")
	_check(sim.terrain_grid.size == Vector2i(204, 252), "uses the reference map proportions and Starfall scale")
	_check(hub.pos.is_equal_approx(Vector2(167.25, 134.25)) and camp.pos.is_equal_approx(Vector2(35.25, 206.25))
		and fortress.pos.is_equal_approx(Vector2(86.25, 51.75)), "east opening, southwest mercenary base, northwest fortress")
	for unit in sim.units.values():
		_check(not sim.terrain_grid.overlaps(unit.pos, unit.radius, false, unit.is_structure),
			"%s fits its terrain footprint" % unit.id)
		if unit.owner == 2:
			unit.hold_fire = true
	_check(sim.resources.size() == 42, "all reference mineral fields and geysers are placed")
	for deposit in sim.resources.values():
		_check(not sim.terrain_grid.overlaps(deposit.pos, deposit.radius, false, true),
			"deposit at %s fits the ground" % deposit.pos)
	var bike: Dictionary = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "rail_skimmer")[0]
	_check(contract._data.relics.size() == 3, "all three relic sites are present")
	for relic in contract._data.relics:
		var point := Vector2(relic[0], relic[1])
		_check(_reaches(bike.pos, point, bike.radius, 3.9), "a Rail Skimmer can approach relic at %s" % point)
	_check(contract._data.salvage_sites.size() == 8, "the four paired salvage sites are present")
	for site in contract._data.salvage_sites:
		var point := Vector2(site[0], site[1])
		_check(_reaches(bike.pos, point, 0.85, 3.7), "infantry can approach salvage site %s" % point)
	_check(contract._data.raid_musters.size() == 3, "each rival base has a raid muster point")
	for id in contract._data.raid_musters:
		var muster: Array = contract._data.raid_musters[id]
		for slot in range(9):
			var from := Vector2(muster[0], muster[1]) + Vector2(float(slot % 5 - 2), float(slot / 5)) * 2.1
			_check(not sim._is_point_blocked_by_static(from, 1.25) and _reaches(from, hub.pos, 1.25, 8.0),
				"%s raid slot %d can reach the starting base" % [id, slot])
	sim.step_ticks(10 * sim.TICK_RATE)
	_check(sim.players[1].crystal_collected > 0, "starting Pioneers make real crystal deliveries")
	_check(camp.owner == 0 and fortress.get("campaign_shielded", false), "the camp starts neutral and the fortress is protected")
	# Isolate the purchase and vehicle path from the economic race covered by the playthrough.
	sim.players[1].crystal = contract.CONTRACT_PRICE
	sim.step_ticks(8)
	_check(camp.owner == 1 and sim.campaign.stage == 1 and not fortress.get("campaign_shielded", false),
		"payment transfers the southwest camp and opens the fortress assault")
	var tanks: Array = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "howitzer")
	_check(tanks.size() == 2, "the contract hands over the two placed Howitzers")
	for tank in tanks:
		tank.hold_fire = true
		_check(_reaches(tank.pos, Vector2(85, 72), tank.radius, 2.0), "a Howitzer can reach the northwest siege approach")
	if not tanks.is_empty():
		var tank: Dictionary = tanks.front()
		var exit := Vector2(67, 182.5)
		_check(sim.issue_command([tank.tag], "move", exit).ok, "a Howitzer accepts a move through the mercenary ramp")
		for _second in range(22):
			if tank.pos.distance_to(exit) < 3.5:
				break
			sim.step_ticks(sim.TICK_RATE)
		_check(tank.pos.distance_to(exit) < 3.5,
			"a Howitzer physically crosses the mercenary ramp (ended at %s, path %s)" % [tank.pos, tank.path])
	sim._remove_destroyed_unit(hub)
	sim.step_ticks(8)
	_check(sim.campaign.status == "playing", "the acquired camp stays playable if the east base falls")
	sim._remove_destroyed_unit(camp)
	sim.step_ticks(8)
	_check(sim.campaign.status == "defeat", "losing both bases ends the mission")
	print("Scrapyard Contract map: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _unit(id: String) -> Dictionary:
	return sim.campaign._named(sim, id)

func _reaches(from: Vector2, to: Vector2, radius: float, reach: float) -> bool:
	var path: Array = sim.compute_smooth_path(from, to, radius, false, reach)
	return not path.is_empty() and path.back().distance_to(to) <= reach

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
