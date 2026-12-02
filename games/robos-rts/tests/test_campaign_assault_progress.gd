extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node
var failures: Array[String] = []
var runs: Array = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	var old_path := OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH")
	var path := "user://assault-progress-%d.cfg" % OS.get_process_id()
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", path)
	_test_ranged_clear_fixture()
	_test_late_story_fixture()
	_test_difficulty_separation()
	_test_first_checkpoint_cannot_be_skipped()
	_test_no_bypass_and_ally_escort()
	_play_normal(false)
	_play_normal(true)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", old_path)
	print("Assault Normal playthroughs: ", JSON.stringify(runs))
	print("Assault progression: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)

func _army() -> Array:
	return sim.units.values().filter(sim.campaign._is_ground_squad).map(func(unit): return unit.tag)

func _named(id: String) -> Dictionary:
	return sim.campaign._named(sim, id)

func _remove_guards(ids: Array) -> void:
	# Explicit trigger fixture only; the playthroughs below use normal combat.
	for id in ids:
		var guard := _named(id)
		if not guard.is_empty():
			sim._remove_destroyed_unit(guard)

func _test_ranged_clear_fixture() -> void:
	sim.start_campaign(Campaign.ASSAULT, "normal")
	var objective: Dictionary = Campaign.CHECKPOINTS[0]
	_check(not sim.campaign._squad_near(sim, objective.point, 6.0), "Fixture begins outside the old completion radius")
	_remove_guards(objective.guards)
	sim.step_ticks(8)
	_check(sim.campaign.stage == 1 and sim.campaign.troops_joined == 3, "Defeating roadblock guards triggers reinforcements without a center click")
	sim.step_ticks(64)
	_check(sim.campaign.stage == 1 and sim.campaign.troops_joined == 3, "An uncleared checkpoint still blocks advancement and reinforcements do not duplicate")
	sim.start_campaign(Campaign.ASSAULT, "hard")
	_remove_guards(Campaign.CHECKPOINTS[0].guards)
	sim.step_ticks(8)
	_check(sim.campaign.stage == 0, "Hard checkpoint still requires its additional guard to be defeated")

func _test_late_story_fixture() -> void:
	sim.start_campaign(Campaign.ASSAULT, "normal")
	var hostiles: Array = sim.units.values().filter(func(unit): return unit.owner == 2)
	for unit in hostiles:
		sim._remove_destroyed_unit(unit)
	sim.step_ticks(2 * sim.TICK_RATE)
	_check(sim.campaign.stage == 4 and sim.campaign.troops_joined == 5, "Cleared checkpoints catch up when the army has already moved past")
	sim.step_ticks(8 * sim.TICK_RATE)
	_check(sim.campaign.cue_history.has("uprising"), "An already destroyed HQ cannot prevent the final story trigger")
	sim.step_ticks(30 * sim.TICK_RATE)
	_check(sim.campaign.status == "victory", "Late story catch-up can finish without revisiting the destroyed HQ")
	_check(sim.campaign.cue_history.count("square") == 1 and sim.campaign.cue_history.count("uprising") == 1, "Story scenes trigger exactly once")

func _test_difficulty_separation() -> void:
	var counts: Array[int] = []
	for difficulty in Campaign.DIFFICULTIES:
		sim.start_campaign(Campaign.ASSAULT, difficulty)
		counts.append(sim.units.values().filter(func(unit): return unit.owner == 2).size())
		var vale := _named("captain_vale")
		_check(vale.unit_type == "captain_vale" and sim._active_weapon(vale).damage == 12.0, "Vale uses his hero weapon on " + difficulty)
		_check(_named("checkpoint_1").hp == (22.0 if difficulty == "casual" else 45.0), "Enemy HP scaling on " + difficulty)
	_check(counts[0] == counts[1] and counts[2] == counts[1] + 4 and counts[3] == counts[1] + 8, "Normal does not spawn Hard or Brutal guard additions")

func _play_normal(detours: bool) -> void:
	sim.start_campaign(Campaign.ASSAULT, "normal")
	var trace: Array = []
	var detour_indices := [[0], [1, 2], [3], [4, 5], []]
	for idx in Campaign.CHECKPOINTS.size():
		var accepted: Dictionary = sim.issue_command(_army(), "attack_move", Campaign.CHECKPOINTS[idx].point)
		_check(accepted.ok, "Normal accepts checkpoint attack-move")
		for _second in 120:
			sim.step_ticks(sim.TICK_RATE)
			if sim.campaign.stage > idx or sim.campaign.status != "playing":
				break
		trace.append({"checkpoint": idx, "stage": sim.campaign.stage, "troops": _army().size(), "vale_hp": _named("captain_vale").get("hp", 0)})
		print("Normal checkpoint: ", JSON.stringify(trace.back()), " detours=", detours)
		if sim.campaign.stage <= idx or sim.campaign.status == "defeat":
			break
		if detours:
			for statue_idx in detour_indices[idx]:
				var statue := _named(Campaign.STATUES[statue_idx])
				if statue.is_empty():
					continue
				sim.issue_command(_army(), "attack_move", statue.pos)
				for _second in 60:
					sim.step_ticks(sim.TICK_RATE)
					var visible_statue := _named(Campaign.STATUES[statue_idx])
					if not visible_statue.is_empty() and sim.can_see_unit(1, visible_statue):
						sim.issue_command(_army(), "attack_target", visible_statue.pos, visible_statue.tag)
						break
				for _second in 30:
					sim.step_ticks(sim.TICK_RATE)
					if _named(Campaign.STATUES[statue_idx]).is_empty() or sim.campaign.status != "playing":
						break
	var state: Dictionary = sim.campaign.snapshot(sim)
	runs.append({"detours": detours, "status": state.status, "statues": state.bonus_done, "joined": state.troops_joined, "seconds": sim.sim_time, "trace": trace})
	_check(state.status == "victory" and state.troops_joined == 5, "Normal wins through real combat, detours=" + str(detours))
	if detours:
		_check(state.bonus_done == state.bonus_total, "Normal can complete every optional statue")

func _test_first_checkpoint_cannot_be_skipped() -> void:
	sim.start_campaign(Campaign.ASSAULT, "normal")
	var start_pos: Vector2 = _named("captain_vale").pos
	var cp0: Vector2 = Campaign.CHECKPOINTS[0].point
	for target_idx in range(1, Campaign.CHECKPOINTS.size()):
		var goal: Vector2 = Campaign.CHECKPOINTS[target_idx].point
		var path: Array[Vector2] = sim.compute_smooth_path(start_pos, goal, 0.55)
		var min_dist := INF
		var prev := start_pos
		for wp in path:
			var closest := Geometry2D.get_closest_point_to_segment(cp0, prev, wp)
			min_dist = minf(min_dist, closest.distance_to(cp0))
			prev = wp
		_check(not path.is_empty() and min_dist <= 5.0,
			"Path from start to checkpoint %d must pass straight through Checkpoint 0 (min_dist=%.2f)" % [target_idx, min_dist])
	# Attempting to skip Checkpoint 0 by attack-moving straight toward Checkpoint 1 still clears Checkpoint 0 first.
	sim.issue_command(_army(), "attack_move", Campaign.CHECKPOINTS[1].point)
	for _sec in 25:
		sim.step_ticks(sim.TICK_RATE)
		if sim.campaign.stage >= 1:
			break
	_check(sim.campaign.stage >= 1 and sim.campaign.troops_joined == 3,
		"Attempting to walk straight to Checkpoint 1 still triggers Checkpoint 0 and its survivors")

func _test_no_bypass_and_ally_escort() -> void:
	sim.start_campaign(Campaign.ASSAULT, "normal")
	# Even if a player aims straight at the final Relay HQ instead of clicking checkpoints, the urban blocks route through every checkpoint in order.
	var stages_seen: Array[int] = [sim.campaign.stage]
	var last_joined := 0
	sim.issue_command(_army(), "attack_move", Campaign.CHECKPOINTS.back().point)
	for _step in 110:
		sim.step_ticks(sim.TICK_RATE)
		if sim.campaign.troops_joined != last_joined:
			last_joined = sim.campaign.troops_joined
			sim.issue_command(_army(), "attack_move", Campaign.CHECKPOINTS.back().point)
		if stages_seen.back() != sim.campaign.stage:
			stages_seen.append(sim.campaign.stage)
		if sim.campaign.status != "playing":
			break
	_check(stages_seen == [0, 1, 2, 3, 4, 5], "Direct march to Relay HQ cannot bypass any checkpoint: saw stages " + str(stages_seen))
	var civilians: Array = sim.units.values().filter(func(u): return u.unit_type == "resistance_civilian")
	_check(not civilians.is_empty() and civilians.all(func(u): return not sim.issue_command([u.tag], "move", Vector2(95, 45)).ok), "Allied citizens cannot be directly commanded by the player")
