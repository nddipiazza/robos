extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	_check(Campaign.MISSIONS.size() == 29, "All 29 mission counterparts are registered")
	_check(Campaign.ROSTER_UNLOCKS.size() == 29 and Campaign.HubData.CREDITS.size() == 29, "Rewards and rosters cover every operation")
	var definitions: Node = root.get_node("RTSData")
	for index in range(Campaign.CONTAINMENT, Campaign.FINALE + 1):
		var path := "res://scenarios/%s.json" % Campaign.MISSIONS[index].id
		var scenario: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		for unit in scenario.units:
			_check(not definitions.get_unit_def(unit.type).is_empty(), "%s defines %s" % [Campaign.MISSIONS[index].title, unit.type])
		var result: Dictionary = sim.start_campaign(index, "normal")
		if not _check(result.ok, "%s loads" % Campaign.MISSIONS[index].title):
			continue
		sim.paused = true
		_check(sim.campaign.remaining != null, "Mission controller is present")
		for id in sim.campaign.remaining.data.objectives:
			_check(not sim.campaign._named(sim, id).is_empty(), "%s has its required objective %s on Normal" % [Campaign.MISSIONS[index].title, id])
		_check(not sim.campaign.snapshot(sim, 1).primary.is_empty(), "Mission has a player objective")
		var stuck := []
		for unit in sim.units.values():
			if unit.owner == 1 and unit.flight_height <= 0 and sim.terrain_grid.overlaps(unit.pos, unit.radius, false, unit.is_structure):
				stuck.append(unit.id)
		_check(stuck.is_empty(), "%s starting actors fit terrain: %s" % [Campaign.MISSIONS[index].title, stuck])
		sim.step_ticks(16)
		_check(sim.campaign.status == "playing", "Mission survives its opening ticks")
		print("Loaded ", Campaign.MISSIONS[index].title, " • ", sim.units.size(), " actors • ", sim.campaign.snapshot(sim).primary)
	_test_rules()
	print("Remaining campaign: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)

func _test_rules() -> void:
	sim.start_campaign(Campaign.FINALE, "normal")
	var relic: Dictionary = sim.units.values().filter(func(unit): return unit.unit_type == "charged_relic")[0]
	var enemy: Dictionary = sim.spawn_unit("skitterling", 2, relic.pos + Vector2(8, 0))
	var mission = sim.campaign.remaining
	_check(mission.cast_nova(sim, relic), "Relic Nova can fire when ready")
	_check(not sim.units.has(enemy.tag), "Nova kills nearby ordinary Brood")
	_check(not mission.cast_nova(sim, relic), "Nova cannot bypass its recharge")
	_check(mission.nova_ready == 210 * sim.TICK_RATE, "Nova has its campaign recharge time")
	_check(mission._charge_ready == 1800 * sim.TICK_RATE, "Final relic takes thirty game minutes")
	sim.start_campaign(Campaign.LAST_STAND, "normal")
	_check(sim.campaign.remaining.kind == "last_stand", "Prophecy finale uses last-stand rules")
	_check(sim.campaign.roster.units.has("mote") and not sim.campaign.roster.units.has("pioneer"), "Prophecy uses the Concord economy")
	var finished: Array[String] = []
	for index in range(26):
		finished.append(Campaign.MISSIONS[index].id)
	_check(not Campaign.mission_available(Campaign.FINALE, finished), "Finale requires a Char branch")
	finished.append(Campaign.MISSIONS[Campaign.TUNNELS].id)
	_check(Campaign.mission_available(Campaign.FINALE, finished), "Either Char branch opens finale")

func _check(value: bool, message: String) -> bool:
	if not value:
		failures.append(message)
		printerr("FAIL: ", message)
	return value
