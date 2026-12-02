extends SceneTree

# Declared pickup fixtures: enemy attacks are suppressed and research guards
# are removed. This checks collection rules, not full mission victories.
const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node
var failures: Array[String] = []
var checked := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	_dawn_contact()
	for index in range(Campaign.EVACUATION, Campaign.MISSIONS.size()):
		sim.start_campaign(index, "normal")
		sim.paused = true
		for unit in sim.units.values():
			if unit.owner == 2:
				unit.hold_fire = true
		var campaign = sim.campaign
		var point := Vector2.INF
		var track := "concord_research"
		if index == Campaign.EVACUATION:
			point = campaign.Evacuation.SAMPLES[0]
			track = "brood_research"
		elif index == Campaign.SHRINE:
			var relic: Array = campaign.frontier._relics[0]
			point = Vector2(relic[0], relic[1])
		elif campaign.operation != null and not campaign.operation._data.samples.is_empty():
			var sample: Dictionary = campaign.operation._data.samples[0]
			point = Vector2(sample.point[0], sample.point[1])
			track = "brood_research" if index == Campaign.RAIL else "concord_research"
			var guard: Dictionary = campaign._named(sim, sample.get("guard", ""))
			if not guard.is_empty():
				sim._remove_destroyed_unit(guard)
		elif campaign.contract != null and not campaign.contract._data.get("relics", []).is_empty():
			var relic: Array = campaign.contract._data.relics[0]
			point = Vector2(relic[0], relic[1])
		elif campaign.remaining != null and not campaign.remaining.data.bonus.is_empty():
			var sample: Dictionary = campaign.remaining.data.bonus[0]
			point = Vector2(sample.point[0], sample.point[1])
			track = "brood_research" if sample.get("track", "concord") == "brood" else "concord_research"
		if point.is_finite():
			_check_pickup(point, track, Campaign.MISSIONS[index].title)
	print("Campaign pickups: ", "passed" if failures.is_empty() else failures, " • ", checked, " missions checked")
	quit(int(not failures.is_empty()))

func _check_pickup(point: Vector2, track: String, title: String) -> void:
	var before: int = sim.campaign.snapshot(sim).get(track, 0)
	var worker: Dictionary = sim.spawn_unit("pioneer", 1, sim._clamp_to_walkable(point, 0.6))
	sim._rebuild_spatial_grid()
	sim.step_ticks(8)
	_check(sim.campaign.snapshot(sim).get(track, 0) == before + 1, title + " credits a research pickup on contact")
	_check(not _has_marker(point),
		title + " removes the collected pickup marker")
	sim._remove_destroyed_unit(worker)
	sim.step_ticks(16)
	_check(sim.campaign.snapshot(sim).get(track, 0) == before + 1, title + " keeps research after the collecting unit is lost")
	checked += 1

func _dawn_contact() -> void:
	sim.start_campaign(Campaign.DEFENSE, "normal")
	sim.paused = true
	for unit in sim.units.values().duplicate():
		if unit.owner == 2:
			sim._remove_destroyed_unit(unit)
	var point: Vector2 = Campaign.RELICS[0]
	var artifact: Dictionary = sim.campaign.artifacts[0]
	var worker: Dictionary = sim.spawn_unit("pioneer", 1, point + Vector2(6, 0))
	sim._rebuild_spatial_grid()
	_check(not sim.campaign._pickup_near(sim, point, Campaign.ARTIFACT_PICKUP_RADIUS), "An out-of-range worker cannot collect a relic")
	_check(sim.issue_command([worker.tag], "move", point).ok, "A normal move order can approach the relic")
	var next_point: Vector2 = worker.pos
	_check(sim.issue_command([worker.tag], "move", next_point, 0, "", true).ok, "A player can queue another move after the pickup")
	for tick in 10 * sim.TICK_RATE:
		sim.step_ticks(1)
		if artifact.collected:
			break
	_check(artifact.collected and sim.campaign.snapshot(sim).get("concord_research", 0) == 1,
		"Hold for Dawn credits the artifact before the worker returns to base")
	_check(not artifact.has("carrier") and artifact.point == point, "A research artifact has no carrier state or moving position")
	_check(not worker.orders.is_empty() and worker.orders.back().get("target_pos") == next_point,
		"Collecting research preserves the unit's queued commands")
	_check(not _has_marker(point), "The collected relic disappears immediately")
	sim._remove_destroyed_unit(worker)
	sim.step_ticks(16)
	_check(artifact.collected and sim.campaign.snapshot(sim).concord_research == 1, "Losing the collector cannot drop the artifact")
	var replacement: Dictionary = sim.spawn_unit("rifleman", 1, point)
	sim._rebuild_spatial_grid()
	sim.step_ticks(16)
	_check(sim.campaign.snapshot(sim).concord_research == 1, "Revisiting a collected artifact cannot award it twice")
	replacement["embarked_in"] = 999
	_check(not sim.campaign._pickup_near(sim, point, Campaign.ARTIFACT_PICKUP_RADIUS), "Embarked troops cannot collect from their stored position")
	checked += 1

func _has_marker(point: Vector2) -> bool:
	return sim.campaign.snapshot(sim).markers.any(func(marker):
		return Vector2(marker.point[0], marker.point[1]).distance_to(point) < 0.1)

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr("FAIL: ", message)
