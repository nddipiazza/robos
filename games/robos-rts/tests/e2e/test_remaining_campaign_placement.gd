extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node
var failures: Array[String] = []
var title := ""
var _builder_tag := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	for index in range(Campaign.CONTAINMENT, Campaign.FINALE + 1):
		if not OS.get_cmdline_user_args().is_empty() and str(index + 1) not in OS.get_cmdline_user_args():
			continue
		title = Campaign.MISSIONS[index].title
		sim.start_campaign(index)
		var mission = sim.campaign.remaining
		mission.next_raid = 1000000 * sim.TICK_RATE
		mission.next_event = 1000000 * sim.TICK_RATE
		mission._escort_pause = 1000000 * sim.TICK_RATE
		for unit in sim.units.values().duplicate():
			if unit.owner > 1 and not unit.is_structure:
				sim._remove_destroyed_unit(unit)
			else:
				unit.hold_fire = true
		if index in [Campaign.LABORATORY, Campaign.PROPHECY, Campaign.TUNNELS]:
			_check(sim.units.values().filter(func(unit): return unit.owner == 1 and unit.is_worker).is_empty(), "fixed squad has no construction crew")
			continue
		if index in [Campaign.BROADCAST, Campaign.MEMORY]:
			sim.campaign._release_reserves(sim, mission._arrivals, 1)
			mission.phase = 1
		var bases: Array = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type in ["colony_hub", "heartstone"])
		if not _check(not bases.is_empty(), "has a starting base"):
			continue
		var base: Dictionary = bases[0]
		var concord: bool = base.unit_type == "heartstone"
		var workers: Array = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.is_worker)
		if not _check(not workers.is_empty(), "has construction workers"):
			continue
		# This is a peaceful land-capacity fixture, with a declared test budget.
		# Build orders still pay costs and complete at their normal game durations.
		sim.players[1].crystal = 3000
		sim.players[1].aether = 1500
		var builds := 0
		for type in (["resonator", "waystone", "prism_forge", "shrine_cannon"] if concord else ["silo", "muster_hall", "field_armory", "field_bunker", "sentry_turret"]):
			var site := _site(type, base.pos, workers)
			if not _check(site.is_finite(), "%s has a reachable building pad" % type):
				continue
			var builder: Dictionary = sim.units[_builder_tag]
			if not _check(sim.issue_command([builder.tag], "build_" + type, site).ok, "%s accepts a paid construction order" % type):
				continue
			var structure := {}
			for second in 110:
				sim.step_ticks(sim.TICK_RATE)
				for unit in sim.units.values():
					if unit.owner == 1 and unit.unit_type == type and unit.pos.distance_to(site) < 1.0:
						structure = unit
				if not structure.is_empty() and structure.build_progress >= 1:
					break
			if _check(not structure.is_empty() and structure.build_progress >= 1, "%s construction completes" % type):
				builds += 1
			else:
				print(JSON.stringify({"type": type, "builder": [builder.pos.x, builder.pos.y], "orders": builder.orders,
					"site": [site.x, site.y], "status": sim.campaign.status, "reason": sim.campaign.reason,
					"progress": structure.get("build_progress", -1), "crystal": sim.players[1].crystal}))
		_check(builds == (4 if concord else 5), "the required production and defense footprint fits")
		var before: int = sim.players[1].crystal_collected
		for worker in workers:
			if worker.orders.is_empty():
				sim.issue_SmartHarvest(worker.tag)
		sim.step_ticks(30 * sim.TICK_RATE)
		_check(sim.players[1].crystal_collected > before, "workers continue mining after construction")
		print(title, " peaceful placement: ", builds, " completed buildings")
	print("Remaining campaign placement: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)

func _site(type: String, origin: Vector2, workers: Array) -> Vector2:
	# Try the open base pads before routing a builder around existing buildings.
	for direct in [true, false]:
		for radius in [9.0, 12.0, 15.0, 18.0, 22.0, 26.0, 30.0]:
			for direction in 24:
				var at: Vector2 = (origin + Vector2.from_angle(direction * TAU / 24) * radius).snapped(Vector2(0.5, 0.5))
				if not sim.can_see_position(1, at) or not sim.can_place_structure(type, at):
					continue
				if sim.requires_power(type) and not sim.is_powered(1, at):
					continue
				var footprint: float = sim.get_node("/root/RTSData").get_unit_def(type).radius
				if sim.query_units_in_radius(at, footprint + 2).any(func(unit):
						return not unit.is_structure and unit.flight_height <= 0 and unit.pos.distance_to(at) < footprint + unit.radius + 0.5):
					continue
				var candidates := workers.duplicate()
				candidates.sort_custom(func(a, b): return a.pos.distance_squared_to(at) < b.pos.distance_squared_to(at))
				for worker in candidates:
					var reachable: bool = sim._has_clear_line_of_walk(worker.pos, at, worker.radius)
					if not direct:
						var path: Array = sim.compute_smooth_path(worker.pos, at, worker.radius, false, 5.0)
						reachable = not path.is_empty() and path.back().distance_to(at) < 5.1
					if reachable:
						_builder_tag = worker.tag
						return at
	return Vector2.INF

func _check(value: bool, message: String) -> bool:
	if not value:
		failures.append(title + ": " + message)
		printerr(failures[-1])
	return value

