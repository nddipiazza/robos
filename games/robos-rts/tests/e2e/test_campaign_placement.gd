extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const MOVE_TOLERANCE := 1.6
const LANE_REACH := 4.5
const BASE_RESOURCES := Vector2i(1200, 300)
# Each row gives a production pad, a choke center, and its direction.
const LAYOUTS := {
	Campaign.RECOVERY: [Vector2(89, 122), Vector2(98, 138), Vector2.DOWN],
	Campaign.DEFENSE: [Vector2(132, 120), Vector2(119, 112), Vector2.RIGHT],
	Campaign.EVACUATION: [Vector2(81, 213), Vector2(72, 221), Vector2.RIGHT],
	Campaign.QUARANTINE: [Vector2(107, 125), Vector2(132, 122), Vector2.LEFT],
	Campaign.REDSTONE: [Vector2(68, 129), Vector2(75, 125), Vector2(-0.707107, 0.707107)],
	Campaign.SHRINE: [Vector2(116, 146), Vector2(128, 127), Vector2.RIGHT],
	Campaign.SANCTUARY: [Vector2(108, 75), Vector2(99, 82), Vector2.DOWN],
	Campaign.RAIL: [Vector2(110, 140), Vector2(130, 107), Vector2.UP],
	Campaign.GAS: [Vector2(183, 163), Vector2(173, 158), Vector2.UP],
	Campaign.DRILL: [Vector2(57, 138), Vector2(66, 137), Vector2.RIGHT],
	Campaign.CONTRACT: [Vector2(158.25, 114.25), Vector2(153.25, 142), Vector2.LEFT],
}
const EXTRA_CHOKES := {
	Campaign.QUARANTINE: [
		[Vector2(105, 108), Vector2.UP],
		[Vector2(148, 117), Vector2.RIGHT],
	],
}

var _sim: Node
var _failures: Array[String] = []
var _title := ""
var _built := 0
var _crossings := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_sim = root.get_node("SimEngine")
	if DisplayServer.get_name() != "headless":
		change_scene_to_file("res://scenes/RTSMain.tscn")
		await process_frame
		await process_frame
	# The remaining arc has a separate source-map placement suite, including
	# Concord power requirements and scripted starting-base handoffs.
	for index in Campaign.CONTAINMENT:
		if not OS.get_cmdline_user_args().is_empty() and str(index + 1) not in OS.get_cmdline_user_args():
			continue
		_title = Campaign.MISSIONS[index].title
		_built = 0
		_crossings = 0
		var prior_failures := _failures.size()
		if not _check(_sim.start_campaign(index, "normal").ok, "loads"):
			continue
		_sim.paused = true
		_remove_combat_pressure(index)
		if index == Campaign.REDSTONE:
			_check_redstone_geyser_access()
		if index in [Campaign.ASSAULT, Campaign.COVERT, Campaign.BREAKOUT]:
			_check_squad_mission()
		elif _check(LAYOUTS.has(index), "has a placement and choke fixture"):
			_check_layout(index, LAYOUTS[index])
		if index == Campaign.QUARANTINE:
			_check_ashfall_mineral_lane()
		if index == Campaign.RAIL:
			_check_iron_intercept_expansion()
		_check(not _sim.units.values().any(func(unit): return unit.owner > 1 and not unit.hold_fire),
			"no active attackers entered the fixture")
		print(_title, ": ", "passed (%d paid builds, %d squad crossings)" % [_built, _crossings]
			if _failures.size() == prior_failures else _failures.slice(prior_failures))
	print("Campaign building placement: ", "passed" if _failures.is_empty() else _failures)
	quit(int(not _failures.is_empty()))

func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failures.append("%s: %s" % [_title, message])
	return condition

func _remove_combat_pressure(index: int) -> void:
	for unit in _sim.units.values().duplicate():
		if unit.owner > 1:
			if unit.is_structure or unit.id == "map_765":
				unit.hold_fire = true
			else:
				_sim._remove_destroyed_unit(unit)
	var campaign = _sim.campaign
	# Hold the encounter schedules past this test. The normal campaign
	# roster, construction, harvesting, placement and movement stay active.
	var after_test: int = 1800 * _sim.TICK_RATE
	match index:
		Campaign.RECOVERY:
			campaign.camp_siege_tags.append(-1)
			campaign.waves_sent = campaign.RAIDS.size()
		Campaign.DEFENSE:
			campaign.waves_sent = campaign.WAVES.size()
			for squad in campaign.squads:
				squad.state = "rescued"
		Campaign.EVACUATION:
			var squad: Array = _sim.units.values().filter(func(unit): return unit.owner == 1).map(func(unit): return unit.tag)
			for point in campaign.evacuation.INSERTION_ROAD.slice(1):
				_sim.issue_command(squad, "move", point, 0, "", true)
			_sim.step_ticks(45 * _sim.TICK_RATE)
			_check(campaign.stage == 1, "escort claims the settlement")
			campaign.evacuation._depart_at = after_test
		Campaign.QUARANTINE:
			campaign.quarantine._phase_end = after_test
		Campaign.REDSTONE, Campaign.SHRINE, Campaign.SANCTUARY:
			campaign.frontier._next_attack = after_test
			if index == Campaign.REDSTONE:
				campaign.frontier._lava_at = after_test
			if index == Campaign.SANCTUARY:
				campaign.frontier._sanctuary_raid = campaign.frontier.SANCTUARY_RAIDS.size()
		Campaign.RAIL, Campaign.GAS, Campaign.DRILL:
			campaign.operation._next_event = after_test
			campaign.operation._next_raid = after_test
		Campaign.CONTRACT, Campaign.BREAKOUT:
			campaign.contract._next_raid = after_test
	# Keep static objectives in missions whose completion depends on their survival.
	_sim._rebuild_astar_grid()
	_sim._rebuild_spatial_grid()
	_sim._refresh_vision()

func _check_squad_mission() -> void:
	var squad: Array = _sim.units.values().filter(func(unit): return unit.owner == 1)
	_check(not squad.any(func(unit): return unit.is_worker), "opens with a fixed squad")
	_check(not _sim.campaign_allows_ability(1, "build_silo"), "construction is unavailable")
	if _check(not squad.is_empty(), "has a playable squad"):
		_check(not _sim.issue_command([squad[0].tag], "build_silo", squad[0].pos + Vector2(3, 0)).ok,
			"construction order is rejected")

func _check_ashfall_mineral_lane() -> void:
	var hub: Dictionary = _sim.campaign._named(_sim, "settlement_117")
	var patches: Array = _sim.resources.values().filter(func(deposit):
		return deposit.resource_type == "crystal_field" and deposit.pos.distance_to(hub.pos) < 24.0)
	_check(patches.size() == 7, "all seven patches remain in the starting mineral line")
	for patch in patches:
		var clearance: float = hub.pos.distance_to(patch.pos) - hub.radius - patch.radius
		_check(clearance >= 11.0, "mineral patch %s leaves at least 11 units between footprints" % patch.pos)
		_check(not _sim.terrain_grid.overlaps(patch.pos, patch.radius + 0.85, false, true),
			"mineral patch %s and its mining edge fit on the plateau" % patch.pos)
	_check(_sim.players[1].crystal_collected > 0, "starting workers deliver crystal to the Colony Hub")

func _check_redstone_geyser_access() -> void:
	var hub: Dictionary = _sim.campaign._named(_sim, "map_312")
	# Two extra refinery builds lengthen this peaceful placement fixture. Keep the
	# finite opening line from depleting before the final mining-access assertion.
	for deposit in _sim.resources.values():
		if deposit.resource_type == "crystal_field" and deposit.pos.distance_to(hub.pos) < 30.0:
			deposit.amount = maxi(deposit.amount, 1500)
	var vents: Array = _sim.resources.values().filter(func(deposit):
		return deposit.resource_type == "aether_vent" and deposit.pos.distance_to(hub.pos) < 30.0)
	var silos: Array = _sim.units.values().filter(func(unit):
		return unit.owner == 1 and unit.id in ["map_318", "map_319", "map_1070"])
	_check(vents.size() == 2 and silos.size() == 3, "starting geysers and depots remain present")
	for silo in silos:
		_check(not _sim.terrain_grid.overlaps(silo.pos, silo.radius, false, true), "starting depot %s fits entirely on the plateau" % silo.id)
	var tap_radius: float = _sim.get_node("/root/RTSData").get_unit_def("aether_tap").radius
	for vent in vents:
		for silo in silos:
			_check(silo.pos.distance_to(vent.pos) - silo.radius - tap_radius >= 2.2,
				"starting depot %s leaves a worker lane beside the refinery at %s" % [silo.id, vent.pos])
	var workers: Array = _sim.units.values().filter(func(unit): return unit.owner == 1 and unit.is_worker)
	_sim.players[1].crystal = maxi(_sim.players[1].crystal, 500)
	for vent in vents:
		if not _check(_sim.can_place_structure("aether_tap", vent.pos), "starting geyser at %s accepts its refinery" % vent.pos):
			continue
		workers.sort_custom(func(a, b): return a.pos.distance_squared_to(vent.pos) < b.pos.distance_squared_to(vent.pos))
		var definition: Dictionary = _sim.get_node("/root/RTSData").get_unit_def("aether_tap")
		# The vent itself is unwalkable; the worker must reach its edge, not its center.
		var tap := _issue_build(workers.front(), "aether_tap", vent.pos, Vector2i(definition.crystal_cost, definition.aether_cost))
		if tap.is_empty():
			continue
		# The shared build helper returns workers to crystal; exercise the gas route explicitly.
		_sim.issue_command([workers.front().tag], "harvest", tap.pos, tap.tag)
		var income: int = _sim.players[1].aether_collected
		for _second in 90:
			if _sim.players[1].aether_collected > income:
				break
			_sim.step_ticks(_sim.TICK_RATE)
		_check(_sim.players[1].aether_collected > income, "workers build and gather from the geyser at %s" % vent.pos)

	for worker in workers:
		_sim.issue_SmartHarvest(worker.tag)

func _check_iron_intercept_expansion() -> void:
	var site := Vector2(36, 137)
	var patches: Array = _sim.resources.values().filter(func(deposit):
		return deposit.resource_type == "crystal_field" and deposit.pos.distance_to(site) < 22.0)
	var vents: Array = _sim.resources.values().filter(func(deposit): return deposit.id == "western_expansion_aether")
	if not _check(patches.size() == 6 and vents.size() == 1, "the western site has six crystal patches and one aether vent"):
		return
	for patch in patches:
		_check(not _sim.terrain_grid.overlaps(patch.pos, patch.radius + 0.85, false, true),
			"the expansion crystal patch at %s has room for a worker" % patch.pos)
	var workers: Array = _sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "pioneer")
	var hub := _build(workers, "colony_hub", site)
	if hub.is_empty():
		return
	workers.sort_custom(func(a, b): return a.pos.distance_squared_to(site) < b.pos.distance_squared_to(site))
	var pioneer: Dictionary = workers.front()
	var patch: Dictionary = patches[2]
	_check(_sim.issue_command([pioneer.tag], "harvest", patch.pos, patch.tag).ok, "a Pioneer can mine at the expansion")
	var starting_amount: int = patch.amount
	_sim.step_ticks(10 * _sim.TICK_RATE)
	_check(patch.amount < starting_amount and _sim._find_nearest_town_hall(1, patch.pos).get("tag") == hub.tag,
		"expansion crystal is mined beside the new Colony Hub")
	var vent: Dictionary = vents.front()
	var aether: int = _sim.players[1].aether_collected
	if not _check(_sim.issue_command([pioneer.tag], "build_aether_tap", vent.pos).ok, "the western vent accepts an Aether Tap"):
		return
	for _second in range(ceili(_sim.construction_time("aether_tap")) + 25):
		if _sim.players[1].aether_collected > aether:
			break
		_sim.step_ticks(_sim.TICK_RATE)
	if _check(_sim.players[1].aether_collected > aether, "the Pioneer builds the tap and returns aether from the western vent"):
		_built += 1

func _check_layout(index: int, layout: Array) -> void:
	var production: Vector2 = layout[0]
	var lanes: Array = [[layout[1], layout[2]]]
	lanes.append_array(EXTRA_CHOKES.get(index, []))
	var hubs: Array = _sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "colony_hub")
	if not _check(not hubs.is_empty(), "has a Colony Hub to support the new layout"):
		return
	hubs.sort_custom(func(a, b): return a.pos.distance_squared_to(production) < b.pos.distance_squared_to(production))
	var hub: Dictionary = hubs.front()
	# Provide a construction budget so this measures available land and traffic.
	# Each build still pays its normal price, and the workers must keep mining.
	_sim.players[1].crystal = maxi(_sim.players[1].crystal, BASE_RESOURCES.x)
	_sim.players[1].aether = maxi(_sim.players[1].aether, BASE_RESOURCES.y)
	_sim.step_ticks(2 * _sim.TICK_RATE)
	var workers: Array = _sim.units.values().filter(func(unit): return unit.owner == 1 and unit.is_worker)
	if not _check(not workers.is_empty(), "has workers for construction"):
		return
	_check_silo_gate(workers, lanes.front())
	_build(workers, "muster_hall", production)
	if _sim.campaign_allows_ability(1, "build_field_armory"):
		_build_near(workers, "field_armory", hub.pos, lanes)
	for lane in lanes:
		_build_choke_defenses(workers, lane, lanes)
	_build_near(workers, "silo", hub.pos, lanes)
	for lane in lanes:
		_check_choke_traffic(lane)
	var starting_crystal: int = _sim.players[1].crystal_collected
	_sim.step_ticks(25 * _sim.TICK_RATE)
	_check(_sim.players[1].crystal_collected > starting_crystal, "workers still deliver crystal after filling out the base")

func _build_near(workers: Array, type: String, center: Vector2, lanes: Array) -> void:
	var candidates: Array[Vector2] = []
	for x in range(-21, 22):
		for y in range(-21, 22):
			var offset := Vector2(x, y)
			if offset.length_squared() <= 21.0 * 21.0:
				candidates.append(center + offset)
	candidates.sort_custom(func(a, b): return a.distance_squared_to(center) < b.distance_squared_to(center))
	_build_at_available_site(workers, type, candidates, lanes, center)

func _build_choke_defenses(workers: Array, lane: Array, lanes: Array) -> void:
	var choke: Vector2 = lane[0]
	var direction: Vector2 = lane[1]
	var lateral := direction.orthogonal()
	var candidates: Array[Vector2] = []
	for distance in [6.0, 7.5, 9.0, 10.5, 4.5]:
		for advance in [0.0, 2.5, -2.5, 5.0, -5.0, 7.5, -7.5]:
			for side in [-1, 1]:
				candidates.append(choke + lateral * (side * distance) + direction * advance)
	for type in ["sentry_turret", "field_bunker"]:
		if _sim.campaign_allows_ability(1, "build_" + type):
			_build_at_available_site(workers, type, candidates, lanes, choke)

func _build_at_available_site(workers: Array, type: String, candidates: Array[Vector2], lanes: Array, center: Vector2) -> void:
	var clearance := _radius(type) + _radius("pioneer") + 1.0
	var definition: Dictionary = _sim.get_node("/root/RTSData").get_unit_def(type)
	for point in candidates:
		if not _sim.can_place_structure(type, point):
			continue
		if lanes.any(func(lane): return _intersects_lane(point, lane, clearance)):
			continue
		# Neutral recruits are fixed in place until claimed, so choose a free pad.
		if _sim.query_units_in_radius(point, _radius(type)).any(func(unit):
				return not unit.is_structure and not unit.nonblocking and unit.flight_height <= 0.0 and (
					unit.owner != 1 or unit.is_immobile or unit.get("campaign_scripted", false) or unit.get("campaign_road_vehicle", false))):
			continue
		if _reachable_workers(workers, point).is_empty():
			continue
		_build(workers, type, point)
		return
	_check(false, "%s (footprint %.1f) has a reachable pad near %s that preserves traffic lanes" % [type, definition.radius, center])

func _intersects_lane(point: Vector2, lane: Array, clearance: float) -> bool:
	var offset: Vector2 = lane[1] * (LANE_REACH + 1.0)
	var closest := Geometry2D.get_closest_point_to_segment(point, lane[0] - offset, lane[0] + offset)
	return point.distance_to(closest) < clearance

func _radius(type: String) -> float:
	return _sim.unit_footprint_radius(_sim.get_node("/root/RTSData").get_unit_def(type))

func _check_silo_gate(workers: Array, lane: Array) -> void:
	var choke: Vector2 = lane[0]
	var direction: Vector2 = lane[1]
	var from := choke - direction * LANE_REACH
	var to := choke + direction * LANE_REACH
	var radius := _radius("rifleman")
	_check(_sim._has_clear_line_of_walk(from, to, radius), "the authored lane at %s starts open" % choke)
	var wall := _build(workers, "silo", choke)
	if wall.is_empty():
		return
	_check(not _sim._has_clear_line_of_walk(from, to, radius), "raised Silo blocks the direct lane")
	var detour: Array[Vector2] = _sim.compute_smooth_path(from, to, radius)
	_check(detour.is_empty() or detour.front().distance_to(to) > MOVE_TOLERANCE, "pathing stops or detours around the raised Silo")
	_check(_sim.issue_command([wall.tag], "retract_silo").ok, "can lower the Silo")
	_sim.step_ticks(_sim.SILO_LOWER_TICKS)
	_check(_sim._has_clear_line_of_walk(from, to, radius), "lowering the Silo opens the same lane")

func _check_choke_traffic(lane: Array) -> void:
	var choke: Vector2 = lane[0]
	var direction: Vector2 = lane[1]
	var from := choke - direction * LANE_REACH
	var to := choke + direction * LANE_REACH
	var radius := maxf(_radius("pioneer"), _radius("rifleman"))
	_check(_sim._has_clear_line_of_walk(from, to, radius), "construction on the flanks leaves the choke at %s open" % choke)
	var advance := _find_squad_destination(choke, direction, radius)
	var retreat := _find_squad_destination(choke, -direction, radius)
	if not _check(advance.is_finite() and retreat.is_finite(), "the lane at %s has staging room on both sides (advance %s, retreat %s)" % [choke, advance, retreat]):
		return
	var squad: Array[Dictionary] = []
	for type in ["pioneer", "rifleman", "rifleman", "rifleman", "rifleman"]:
		var spawn := _find_staging_point(from, direction, _radius(type))
		if not spawn.is_finite():
			break
		var unit: Dictionary = _sim.spawn_unit(type, 1, spawn)
		unit.hold_fire = true
		squad.append(unit)
		_sim._rebuild_spatial_grid()
	if _check(squad.size() == 5, "a Pioneer and four Riflemen can stage at the choke %s" % choke):
		_drive_through_choke(squad, "attack_move", advance, choke, direction)
		_drive_through_choke(squad, "move", retreat, choke, -direction)
	for unit in squad:
		_sim._remove_destroyed_unit(unit)
	_sim._rebuild_spatial_grid()

func _find_squad_destination(choke: Vector2, direction: Vector2, radius: float) -> Vector2:
	var exit := choke + direction * LANE_REACH
	for depth in [12.0, 10.5, 9.0, 7.5]:
		for offset in [0.0, -2.0, 2.0, -4.0, 4.0, -6.0, 6.0, -8.0, 8.0, -10.0, 10.0]:
			var point: Vector2 = choke + direction * depth + direction.orthogonal() * offset
			if not _sim._is_point_blocked_by_static(point, radius) and _sim._has_clear_line_of_walk(exit, point, radius):
				return point
	# Some authored exits bend as soon as they leave the lane.
	for depth in [12.0, 10.0, 8.0]:
		for offset in [0.0, -4.0, 4.0, -8.0, 8.0, -12.0, 12.0]:
			var point: Vector2 = choke + direction * depth + direction.orthogonal() * offset
			if _sim._is_point_blocked_by_static(point, radius):
				continue
			var path: Array[Vector2] = _sim.compute_smooth_path(exit, point, radius)
			if _ends_near(path, point) and _path_length(exit, path) <= exit.distance_to(point) + 4.0:
				return point
	return Vector2.INF

func _find_staging_point(from: Vector2, direction: Vector2, radius: float) -> Vector2:
	for depth in [0.0, 2.0, 4.0, 6.0]:
		for offset in [0.0, -2.0, 2.0, -4.0, 4.0]:
			var point: Vector2 = from - direction * depth + direction.orthogonal() * offset
			if not _sim._is_point_blocked_by_static(point, radius) and not _sim._ground_mobile_overlaps(point, radius):
				return point
	return Vector2.INF

func _drive_through_choke(squad: Array[Dictionary], order: String, destination: Vector2, choke: Vector2, direction: Vector2) -> void:
	var tags := squad.map(func(unit): return unit.tag)
	if not _check(_sim.issue_command(tags, order, destination).ok, "squad accepts %s at choke %s" % [order, choke]):
		return
	var observed_in_lane := {}
	var crossed := {}
	for _sample in range(100):
		_sim.step_ticks(ceili(_sim.TICK_RATE * 0.25))
		for unit in squad:
			var relative: Vector2 = unit.pos - choke
			var progress := relative.dot(direction)
			if absf(progress) <= 1.5 and absf(relative.cross(direction)) <= LANE_REACH + 2.0:
				observed_in_lane[unit.tag] = true
			if progress > 1.5 and observed_in_lane.has(unit.tag):
				crossed[unit.tag] = true
		if crossed.size() == squad.size():
			break
	var remaining := squad.filter(func(unit): return not crossed.has(unit.tag))
	if _check(remaining.is_empty(), "%s through choke %s toward %s, stalled units: %s" % [order, choke, destination,
		remaining.map(func(unit): return [unit.unit_type, unit.pos, unit.path])]):
		_crossings += 1

func _build(workers: Array, type: String, point: Vector2) -> Dictionary:
	if not _check(_sim.can_place_structure(type, point), "%s fits at %s" % [type, point]):
		return {}
	var reachable := _reachable_workers(workers, point)
	if not _check(not reachable.is_empty(), "a worker can route to %s at %s" % [type, point]):
		return {}
	var worker: Dictionary = reachable.front()
	var definition: Dictionary = _sim.get_node("/root/RTSData").get_unit_def(type)
	var cost := Vector2i(definition.crystal_cost, definition.get("aether_cost", 0))
	return _issue_build(worker, type, point, cost)

func _reachable_workers(workers: Array, point: Vector2) -> Array:
	var approaches := {}
	for candidate in workers:
		var path: Array[Vector2] = _sim.compute_smooth_path(candidate.pos, point, candidate.radius)
		var starts_clear: bool = not _sim._is_point_blocked_by_static(candidate.pos, candidate.radius)
		approaches[candidate.tag] = _path_length(candidate.pos, path) + (0.0 if starts_clear else 50.0) if _ends_near(path, point) else INF
	var reachable := workers.filter(func(unit): return is_finite(approaches[unit.tag]))
	reachable.sort_custom(func(a, b): return approaches[a.tag] < approaches[b.tag])
	return reachable

func _ends_near(path: Array[Vector2], target: Vector2) -> bool:
	return not path.is_empty() and path.back().distance_to(target) < 2.0

func _path_length(start: Vector2, path: Array[Vector2]) -> float:
	var distance := 0.0
	var previous := start
	for point in path:
		distance += previous.distance_to(point)
		previous = point
	return distance

func _issue_build(worker: Dictionary, type: String, point: Vector2, cost: Vector2i) -> Dictionary:
	var notices: Array[String] = []
	var capture := func(owner: int, message: String, _severity: String):
		if owner == 1:
			notices.append(message)
	_sim.notice.connect(capture)
	var result: Dictionary
	if current_scene != null:
		current_scene._focus_camera(point, 50.0)
		current_scene._select_tags([worker.tag])
		var screen: Vector2 = current_scene.world_3d.world_to_screen(point)
		var picked: Vector2 = current_scene.world_3d.screen_to_world(screen)
		current_scene.pending_ability = "build_" + type
		current_scene._execute_pending_ability_at(picked, false, false, false, screen)
	else:
		result = _sim.issue_command([worker.tag], "build_" + type, point)
	if not _check(not worker.orders.is_empty() and worker.orders.front().type == "build",
			"accepts the %s build order at %s (%s; worker at %s)" % [type, point, result, worker.pos]):
		_sim.notice.disconnect(capture)
		return {}
	var progress := 0.0
	for _second in maxi(85, ceili(_sim.construction_time(type)) + 25):
		_sim.step_ticks(_sim.TICK_RATE)
		for site in _sim.units.values():
			if site.owner == 1 and site.unit_type == type and site.pos.distance_to(point) <= 0.1:
				progress = site.build_progress
				if progress < 1.0:
					continue
				if _check(site.construction_cost == cost, "charged the listed cost for %s" % type):
					_built += 1
				_sim.issue_SmartHarvest(worker.tag)
				_sim.notice.disconnect(capture)
				return site
		if worker.orders.is_empty():
			break
	_sim.notice.disconnect(capture)
	_check(false, "worker reached and completed %s at %s (worker at %s, path %s, progress %.0f%%, notices %s)"
		% [type, point, worker.pos, worker.path, 100.0 * progress, notices])
	return {}
