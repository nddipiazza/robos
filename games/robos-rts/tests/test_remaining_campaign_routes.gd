extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var sim := root.get_node("SimEngine")
	for index in [Campaign.LABORATORY, Campaign.PROPHECY, Campaign.MEMORY, Campaign.TUNNELS]:
		sim.start_campaign(index)
		var mission = sim.campaign.remaining
		var hero: Dictionary = sim.units[mission.heroes[0]]
		var from: Vector2 = hero.pos
		var destinations: Array = []
		if index == Campaign.MEMORY:
			destinations.append(Vector2(mission.data.defend[0], mission.data.defend[1]))
		for id in mission.data.objectives:
			var target: Dictionary = sim.campaign._named(sim, id)
			destinations.append(target.pos)
		if mission.data.has("exit"):
			destinations.append(Vector2(mission.data.exit[0], mission.data.exit[1]))
		for unit in sim.units.values().duplicate():
			if unit.is_structure:
				sim._remove_destroyed_unit(unit)
		sim._rebuild_astar_grid()
		for destination_index in destinations.size():
			var to: Vector2 = destinations[destination_index]
			if index == Campaign.LABORATORY and destination_index == destinations.size()-1:
				from = Vector2(mission.data.escape_start[0], mission.data.escape_start[1])
			if index == Campaign.TUNNELS and destination_index > 0:
				from = Vector2(mission.data.handoffs[destination_index-1][0], mission.data.handoffs[destination_index-1][1])
			var path: Array = sim.compute_smooth_path(from, to, hero.radius, false, 6.0)
			var reached: bool = not path.is_empty() and path.back().distance_to(to) <= 9.0
			if not reached and index in [Campaign.PROPHECY, Campaign.MEMORY]:
				path = preload("res://tests/e2e/CampaignBlinkRoute.gd").route(sim, from, to, hero.radius, mission.data.get("vision_triggers", []))
				reached = not path.is_empty() and path.back().distance_to(to) <= 2.0
			if not reached:
				failures.append("%s from %s to %s stops at %s" % [Campaign.MISSIONS[index].title, from, to, path.back() if not path.is_empty() else from])
			else:
				from = path.back()
		print(Campaign.MISSIONS[index].title, " objective routes checked")
	print("Remaining campaign routes: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)
