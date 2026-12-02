extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")

var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var saved_path := OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH")
	var path := "user://campaign-staging-test-%d.cfg" % OS.get_process_id()
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", path)
	var sim := root.get_node("SimEngine")

	_check(not Campaign.profile().started, "A clean profile begins fresh")
	_check(Campaign.remember_start() == OK and Campaign.profile().started, "Entering the cantina persists Begin -> Continue")
	_check(not Campaign.mission_available(Campaign.RECOVERY, Campaign.completed_missions()), "White Ridge requires the opening mission")
	_check(not Campaign.purchase_upgrade("rifle_shields").is_empty(), "The Armory is locked before Hold for Dawn")
	for index in [Campaign.ASSAULT, Campaign.RECOVERY, Campaign.DEFENSE]:
		_check(Campaign.save_completion(index) == OK, "The opening mission result was saved")

	var completed := Campaign.completed_missions()
	_check(Campaign.mission_available(Campaign.EVACUATION, completed)
		and Campaign.mission_available(Campaign.SHRINE, completed), "Both the colonies and relic routes can start after Hold for Dawn")
	_check(not Campaign.mission_available(Campaign.QUARANTINE, completed)
		and not Campaign.mission_available(Campaign.REDSTONE, completed), "Each operation needs its own prerequisite")
	_check(not sim.start_campaign(Campaign.RAIL, "normal", [], Campaign.profile()).ok, "Deployment enforces the branch prerequisites")
	_check(Campaign.mission_available(Campaign.ASSAULT, completed), "Completed missions remain playable")
	_check(Campaign.profile().credits == 100000, "First wins award credits")
	_check(Campaign.save_completion(Campaign.RECOVERY) == OK and Campaign.profile().credits == 100000, "Replay cannot duplicate mission credits")
	_check(Campaign.purchase_upgrade("rifle_shields").is_empty(), "The Armory sells Combat Shields")
	_check(Campaign.profile().credits == 50000 and Campaign.purchase_upgrade("rifle_shields") == "Installed", "Refits persist and cannot charge twice")
	_check(Campaign.purchase_upgrade("pioneer_harness").is_empty(), "The Armory sells Powered Work Harnesses")
	_check(not Campaign.purchase_upgrade("concord_turret").is_empty(), "The Lab requires earned research")

	_check(sim.start_campaign(Campaign.SHRINE, "normal", [], Campaign.profile()).ok, "The relic operation can start before the colonies")
	_check(not sim.campaign.allows_training("torchguard"), "An unfinished parallel branch cannot unlock its roster")
	var own: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(70, 70))
	var enemy: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(75, 70))
	_check(is_equal_approx(own.max_hp, enemy.max_hp + 10.0), "New Riflemen receive the refit and enemies keep their base stats")
	var reserve: Dictionary = sim.spawn_unit("pioneer", 0, Vector2(75, 75))
	sim.campaign._release_reserves(sim, [reserve.tag], 1)
	_check(is_equal_approx(sim.effective_move_speed(reserve), reserve.speed * 1.10), "A recruited Pioneer receives the mobility refit")
	sim.campaign._finish(sim, true, "Fixture victory")
	completed = Campaign.completed_missions()
	_check(Campaign.MISSIONS[Campaign.SHRINE].id in completed and Campaign.mission_available(Campaign.REDSTONE, completed)
		and not Campaign.mission_available(Campaign.QUARANTINE, completed), "A relic operation victory counts toward a frontier threshold without advancing the colony branch")
	_check(Campaign.save_completion(Campaign.SHRINE, 0, 4) == OK
		and Campaign.save_completion(Campaign.SHRINE, 0, 2) == OK, "Both replay results can be saved")
	_check(Campaign.profile().concord == 4, "The best research result persists without farming replays")
	_check(Campaign.purchase_upgrade("concord_infantry").is_empty()
		and Campaign.purchase_upgrade("concord_turret") == "Tier already chosen", "The Lab choice excludes its alternative")

	_check(sim.start_campaign(Campaign.EVACUATION, "normal", [], Campaign.profile()).ok, "The colonies route stays open")
	own = sim.spawn_unit("rifleman", 1, Vector2(70, 70))
	enemy = sim.spawn_unit("rifleman", 2, Vector2(75, 70))
	_check(is_equal_approx(own.armor, enemy.armor + 1.0), "Research changes actual combat armor")
	_check(sim.start_campaign(Campaign.ASSAULT, "normal", [], Campaign.profile()).ok, "The opening can be replayed")
	var definition: Dictionary = root.get_node("RTSData").get_unit_def("rifleman")
	own = sim.spawn_unit("rifleman", 1, Vector2(70, 70))
	_check(is_equal_approx(own.max_hp, definition.max_hp), "The opening arc keeps its original balance")

	# Walk the unlock graph from the saved state to detect cycles or unreachable missions.
	while true:
		completed = Campaign.completed_missions()
		var progressed := false
		for index in Campaign.MISSIONS.size():
			if Campaign.MISSIONS[index].id not in completed and Campaign.mission_available(index, completed):
				progressed = Campaign.save_completion(index, 0, 0, {"secret_found": index == Campaign.BROADCAST}) == OK or progressed
		if not progressed:
			break
	_check(Campaign.completed_missions().size() == Campaign.MISSIONS.size(), "All authored missions are reachable")

	_check(Campaign.start_new() == OK, "Starting over replaces the existing campaign save")
	var fresh := Campaign.profile()
	_check(fresh.started and fresh.completed.is_empty() and fresh.upgrades.is_empty()
		and fresh.credits == 0 and fresh.brood == 0 and fresh.concord == 0, "A fresh campaign clears every progression field")
	_check(sim.start_campaign(Campaign.ASSAULT, "normal", [], fresh).ok
		and not sim.start_campaign(Campaign.RECOVERY, "normal", [], fresh).ok, "Starting over unlocks only Cut the Signal")

	DirAccess.remove_absolute(path)
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", saved_path)
	print("Campaign staging: ", "passed" if _failures.is_empty() else _failures)
	quit(0 if _failures.is_empty() else 1)

func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
