extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var sim = root.get_node("SimEngine")
	sim.reset_state(42, 256, 256)
	var rng = RandomNumberGenerator.new()
	rng.seed = 1024
	for tag in range(160):
		sim.units[tag] = {"tag": tag, "owner": tag % 3 + 1, "unit_type": "rifleman",
			"pos": Vector2(rng.randf_range(0, 256), rng.randf_range(0, 256)), "radius": rng.randf_range(0.5, 8.0)}
	sim._rebuild_spatial_grid()
	var failures: Array = []
	for i in range(250):
		var center = Vector2(rng.randf_range(-5, 261), rng.randf_range(-5, 261))
		var radius = rng.randf_range(0, 40)
		var actual: Array = []
		for unit in sim.query_units_in_radius(center, radius):
			actual.append(unit.tag)
		var expected: Array = []
		for unit in sim.units.values():
			if center.distance_to(unit.pos) <= radius + unit.radius:
				expected.append(unit.tag)
		actual.sort()
		expected.sort()
		if actual != expected:
			failures.append({"center": str(center), "radius": radius, "actual": actual, "expected": expected})
		var owner_id = i % 3 + 1
		var hostile: Array = []
		for unit in sim.query_units_in_radius(center, radius, owner_id):
			hostile.append(unit.tag)
		var expected_hostile = expected.filter(func(tag): return sim.units[tag].owner != owner_id)
		hostile.sort()
		if hostile != expected_hostile:
			failures.append("Hostile spatial query disagreed with brute force")
	_test_coop_hostile_candidates(sim, failures)
	_test_coop_expansion_rock_attacks(sim, failures)
	print(JSON.stringify({"queries_checked": 250, "failures": failures}))
	quit(0 if failures.is_empty() else 1)

func _test_coop_hostile_candidates(sim: Node, failures: Array) -> void:
	sim.reset_state(42, 128, 128)
	sim.match_state["mode"] = "coop"
	var center := Vector2(40, 40)
	var contacts := [
		{"owner": 0, "unit_type": "shale_barrier", "is_destructible_rock": true, "id": "east_lane_rock"},
		{"owner": 0, "unit_type": "basalt_debris", "is_destructible_rock": true, "id": "exp_north_rock"},
		{"owner": 4, "unit_type": "basalt_debris", "is_destructible_rock": true, "id": "exp_east_rock"},
		{"owner": 1, "unit_type": "skitterling"},
		{"owner": 2, "unit_type": "sunblade"},
		{"owner": 3, "unit_type": "rift_reaver"},
		{"owner": 4, "unit_type": "lantern_temple"},
	]
	for i in range(contacts.size()):
		var unit: Dictionary = contacts[i]
		unit.merge({"tag": i + 1, "pos": center + Vector2(i, 0), "radius": 1.0})
		sim.units[unit.tag] = unit
	sim._rebuild_spatial_grid()
	for owner in [1, 2, 3, 4]:
		var expected: Array = sim.query_units_in_radius(center, 8.0, owner).filter(func(unit): return sim.is_hostile_contact(owner, unit))
		var actual: Array = sim.query_units_in_radius(center, 8.0, owner, true).filter(func(unit): return sim.is_hostile_contact(owner, unit))
		if actual != expected:
			failures.append("Co-op acquisition lost or reordered hostile contacts for player %s" % owner)

func _test_coop_expansion_rock_attacks(sim: Node, failures: Array) -> void:
	sim.load_scenario_dict({"paused": true, "decor": false, "map": {"width": 160, "height": 100}})
	sim.match_state = {"mode": "coop", "status": "playing", "auto_target_expansion_rocks": false}
	sim.spawn_unit("colony_hub", 1, Vector2(12, 45))
	sim.spawn_unit("colony_hub", 2, Vector2(146, 45))
	var idle: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(22, 18))
	var moving: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(72, 65))
	var north: Dictionary = sim.spawn_unit("basalt_debris", 4, Vector2(33, 18), "exp_north_rock")
	var east: Dictionary = sim.spawn_unit("basalt_debris", 4, Vector2(92, 65), "exp_east_vent_1_rock")
	var causeway: Dictionary = sim.spawn_unit("basalt_debris", 4, Vector2(22, 8), "nw_lane_rock")
	north.hp = 30.0
	east.hp = 30.0
	var causeway_hp: float = causeway.hp
	sim.step_ticks(1)
	if idle.attack_target_tag != 0:
		failures.append("Legacy co-op rules keep expansion rocks out of automatic attacks")

	sim.match_state.auto_target_expansion_rocks = true
	var raider: Dictionary = sim.spawn_unit("rift_reaver", 3, Vector2(22, 31))
	raider.hold_fire = true
	sim.step_ticks(1)
	if idle.attack_target_tag != raider.tag:
		failures.append("An in-range raider takes priority over the closer expansion rocks")
	sim._remove_destroyed_unit(raider)

	var goal := Vector2(119, 65)
	if not sim.issue_command([moving.tag], "attack_move", goal).ok:
		failures.append("The fixture could not issue an attack-move order")
	sim.step_ticks(10 * sim.TICK_RATE)
	if sim.units.has(north.tag) or sim.units.has(east.tag):
		failures.append("Idle and attack-moving troops from both co-op seats clear their expansion rocks")
	if moving.pos.x <= east.pos.x:
		failures.append("The attack-moving unit resumes its route after clearing the rocks")
	if not sim.units.has(causeway.tag) or causeway.hp != causeway_hp:
		failures.append("Allied troops leave the wave-blocking causeway rocks alone")
	if not sim.is_hostile_contact(3, causeway) or sim.is_hostile_contact(3, east):
		failures.append("Raiders still recognize causeway rocks and ignore base expansion rocks")
