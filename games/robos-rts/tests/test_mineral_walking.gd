extends SceneTree

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr(message)

func _run() -> void:
	await process_frame
	var sim = root.get_node("SimEngine")
	sim.reset_state(42, 96, 64)
	sim.spawn_unit("colony_hub", 1, Vector2(16, 24))
	var patch: Dictionary = sim.spawn_resource("crystal_field", Vector2(42, 24), 43)
	var workers: Array = []
	for x in [25, 28, 31, 34]:
		var worker: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(x, 24))
		workers.append(worker)
		sim.issue_command([worker.tag], "harvest", patch.pos, patch.tag)
	var overlapping_trips := false
	var most_simultaneous_miners := 0
	var collected := 0
	for tick in range(2000):
		sim.step_ticks(1)
		var drilling := 0
		for worker in workers:
			if worker.harvest_timer > 0.0:
				drilling += 1
		most_simultaneous_miners = maxi(most_simultaneous_miners, drilling)
		for i in range(workers.size()):
			var worker: Dictionary = workers[i]
			for j in range(i + 1, workers.size()):
				var other: Dictionary = workers[j]
				if (worker.cargo_amount > 0) != (other.cargo_amount > 0):
					if worker.pos.distance_to(other.pos) < (worker.radius + other.radius) * 0.4:
						overlapping_trips = true
		collected = sim.players[1].crystal_collected
		if collected == 43:
			break
	check(overlapping_trips, "Loaded and outbound workers must pass through each other")
	check(most_simultaneous_miners == 1, "A patch must serve one drilling worker at a time")
	check(collected == 43 and patch.amount == 0, "The whole patch, including its last partial load, must be delivered")

	# Stop restores normal body blocking even if two workers were stacked.
	var first: Dictionary = workers[0]
	var second: Dictionary = workers[1]
	sim.issue_command([first.tag, second.tag], "stop")
	first.pos = Vector2(30, 40)
	second.pos = first.pos
	sim.step_ticks(1)
	check(first.pos.distance_to(second.pos) >= (first.radius + second.radius) * 0.9, "Stopped workers must separate")

	sim.reset_state(42, 96, 64)
	patch = sim.spawn_resource("crystal_field", Vector2(42, 24), 50)
	first = sim.spawn_unit("pioneer", 1, Vector2(39, 24))
	second = sim.spawn_unit("pioneer", 1, Vector2(39, 24))
	sim.issue_command([first.tag, second.tag], "harvest", patch.pos, patch.tag)
	sim.step_ticks(64)
	check(patch.mining_worker == first.tag and first.harvest_timer > 0.0, "The first arriving worker must hold the mining slot")
	sim.issue_command([first.tag], "stop")
	sim.step_ticks(1)
	check(patch.mining_worker == second.tag and first.harvest_timer == 0.0, "Stopping mid-drill must free the slot for a waiting worker")

	sim.reset_state(42, 96, 64)
	sim.spawn_unit("colony_hub", 1, Vector2(16, 24))
	var neighbor: Dictionary = sim.spawn_resource("crystal_field", Vector2(32, 24), 50)
	patch = sim.spawn_resource("crystal_field", Vector2(35.6, 24), 50)
	var miner: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(25, 24))
	sim.issue_command([miner.tag], "harvest", patch.pos, patch.tag)
	var minimum_clearance := INF
	for i in range(600):
		sim.step_ticks(1)
		for deposit in [patch, neighbor]:
			minimum_clearance = minf(minimum_clearance, miner.pos.distance_to(deposit.pos) - miner.radius - deposit.radius)
	check(patch.amount < 50 and neighbor.amount == 50 and sim.players[1].crystal_collected > 0, "Workers must get around a neighboring field to reach their assigned patch")
	check(minimum_clearance >= -0.01, "Gathering workers must stay outside the deposits")
	_check_mining_gap(sim)
	_check_360_dropoff_and_pylon_gas_route(sim)

	var scenario: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scenarios/frontier-hunters.jsonld"))
	var covered := {}
	var ai := root.get_node("RTSCommanderAI")
	for seed in [0, 2, 3, 4, 6]:
		scenario.seed = seed
		sim.load_scenario_dict(scenario)
		ai.set_directive(2, "idle", false)
		for player in [1, 2]:
			var slot: int = sim.match_state.assigned_starts[str(player)]
			covered[slot] = true
			var assignments := {}
			for worker in sim.units.values():
				if worker.owner == player and worker.is_worker:
					var target: int = worker.orders[0].target_tag
					var patch_id: String = sim.resources[target].id
					check(patch_id.begins_with("start_%d_crystal_" % slot), "Opening workers must stay in their own mineral line")
					assignments[target] = int(assignments.get(target, 0)) + 1
			check(assignments.size() == 8 and assignments.values().max() <= 2, "The 12 opening workers must spread across all eight local patches")
			var saturation: Dictionary = sim.worker_saturation(player).values().front()
			check(saturation.assigned == 12 and saturation.ideal == 16, "The starting base must show 12/16 workers")
		var miners_with_cargo := {}
		for _sample in range(96):
			sim.step_ticks(32)
			for worker in sim.units.values():
				if worker.is_worker and worker.cargo_amount > 0:
					miners_with_cargo[worker.tag] = true
			if miners_with_cargo.size() == 24:
				break
		check(miners_with_cargo.size() == 24, "All 24 opening workers must reach a patch for seed %d (got %d)" % [seed, miners_with_cargo.size()])
	check(covered.size() == 8, "The fixture must exercise all eight starts")

	print("Mineral walking checks: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)

func _check_mining_gap(sim: Node) -> void:
	for skew in [0.0, 2.0]:
		sim.reset_state(42, 96, 64)
		sim.spawn_unit("colony_hub", 1, Vector2(18, 24 + skew))
		var upper: Dictionary = sim.spawn_resource("crystal_field", Vector2(36, 22.05), 50)
		var lower: Dictionary = sim.spawn_resource("crystal_field", Vector2(36, 25.95), 50)
		var far_patch: Dictionary = sim.spawn_resource("crystal_field", Vector2(44, 24), 50)
		var miner: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(27, 24 + skew))
		check(sim.issue_command([miner.tag], "harvest", far_patch.pos, far_patch.tag).ok,
			"The Pioneer accepts an order to mine the third patch")
		var crossed_to_patch := false
		var crossed_to_hub := false
		var outside_deposits := true
		for _tick in range(600):
			sim.step_ticks(1)
			for deposit in [upper, lower, far_patch]:
				outside_deposits = outside_deposits and miner.pos.distance_to(deposit.pos) >= miner.radius + deposit.radius - 0.01
			if absf(miner.pos.x - 36.0) < 0.2 and absf(miner.pos.y - 24.0) < 0.25:
				crossed_to_patch = crossed_to_patch or miner.cargo_amount == 0
				crossed_to_hub = crossed_to_hub or miner.cargo_amount > 0
			if sim.players[1].crystal_collected > 0:
				break
		check(crossed_to_patch and crossed_to_hub and sim.players[1].crystal_collected == 5,
			"The Pioneer mines the third patch and uses the gap on both legs (offset %.1f)" % skew)
		check(outside_deposits and upper.amount == 50 and lower.amount == 50,
			"The Pioneer stays outside both neighboring patches and mines only the designated patch")

func _check_360_dropoff_and_pylon_gas_route(sim: Node) -> void:
	# 1. All 8 directions around a Town Hall (360-degree mineral deposit on the facing side)
	for faction_pair in [["heartstone", "mote"], ["colony_hub", "pioneer"], ["brood_nest", "forager"]]:
		var hall_type: String = faction_pair[0]
		var worker_type: String = faction_pair[1]
		for dir_idx in range(8):
			sim.reset_state(77 + dir_idx, 96, 96)
			var center := Vector2(48.0, 48.0)
			var hall: Dictionary = sim.spawn_unit(hall_type, 1, center)
			var ang := float(dir_idx) * (TAU / 8.0)
			var dir := Vector2.from_angle(ang)
			var patch: Dictionary = sim.spawn_resource("crystal_field", center + dir * 16.0, 25)
			var miner: Dictionary = sim.spawn_unit(worker_type, 1, center + dir * 9.0)
			check(sim.issue_command([miner.tag], "harvest", patch.pos, patch.tag).ok,
				"%s accepts harvest on side %d of %s" % [worker_type, dir_idx, hall_type])
			var prev_cargo: int = 0
			var deposit_pos: Vector2 = Vector2.INF
			for _t in range(420):
				sim.step_ticks(1)
				var cur_cargo: int = int(miner.cargo_amount)
				if prev_cargo > 0 and cur_cargo == 0:
					deposit_pos = Vector2(miner.pos)
					break
				prev_cargo = cur_cargo
			check(deposit_pos.is_finite() and int(sim.players[1].crystal_collected) == 5,
				"%s deposits crystal from side %d of %s" % [worker_type, dir_idx, hall_type])
			if deposit_pos.is_finite():
				var deposit_dir: Vector2 = (deposit_pos - center).normalized()
				check(deposit_dir.dot(dir) >= 0.88,
					"%s deposits directly on the facing side %d of %s (dot=%.3f)" % [worker_type, dir_idx, hall_type, deposit_dir.dot(dir)])

	# 2. Gas geyser right of Nexus/Heartstone with a Pylon (Resonator) blocking the straight horizontal ray:
	#    Worker (even when initially entering from above the geyser!) must deposit on the RIGHT side of the
	#    Heartstone rather than detouring above the Pylon to the TOP of the Heartstone.
	for pylon_x in [35.4, 37.6]:
		sim.reset_state(199, 96, 96)
		var nexus: Dictionary = sim.spawn_unit("heartstone", 1, Vector2(28.0, 48.0))
		var _pylon: Dictionary = sim.spawn_unit("resonator", 1, Vector2(pylon_x, 47.4))
		var vent: Dictionary = sim.spawn_resource("aether_vent", Vector2(44.0, 48.0), 300)
		var prism: Dictionary = sim.spawn_unit("aether_prism", 1, vent.pos)
		var mote: Dictionary = sim.spawn_unit("mote", 1, Vector2(45.0, 42.0)) # Starts above the geyser!
		check(sim.issue_command([mote.tag], "harvest", prism.pos, prism.tag).ok, "Mote accepts gas harvest right of Heartstone")

		var prev_gas_cargo := 0
		var deliveries := 0
		var min_delivery_y := INF
		var deposit_sides_ok := true
		for _t in range(1100):
			sim.step_ticks(1)
			var cur_cargo := int(mote.cargo_amount)
			if cur_cargo > 0:
				min_delivery_y = minf(min_delivery_y, float(mote.pos.y))
			if prev_gas_cargo > 0 and cur_cargo == 0:
				deliveries += 1
				# Must deposit on the right hemisphere of the Heartstone, never at the top (x ~ 28, y ~ 42)
				if float(mote.pos.x) < float(nexus.pos.x) + float(nexus.radius) * 0.55:
					deposit_sides_ok = false
				if deliveries >= 3:
					break
			prev_gas_cargo = cur_cargo

		check(deliveries >= 3 and int(sim.players[1].aether_collected) >= 12,
			"Gas worker right of Heartstone completes 3+ gas trips around Pylon at x=%.1f (collected=%d)" % [pylon_x, int(sim.players[1].aether_collected)])
		check(deposit_sides_ok and min_delivery_y > float(nexus.pos.y) - float(nexus.radius) - 0.35,
			"Gas worker deposits on the right side of Heartstone instead of climbing above Pylon (x=%.1f) to top of Heartstone (min_y=%.2f vs top=%.2f)"
			% [pylon_x, min_delivery_y, float(nexus.pos.y) - float(nexus.radius) - float(mote.radius)])
