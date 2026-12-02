extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const Pilot = preload("res://tests/e2e/CampaignRemainingPilot.gd")

func _initialize() -> void:
	call_deferred("_play")

func _play() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		printerr("Pass the mission index and a report path after --.")
		quit(2)
		return
	var index := int(args[0]) - 1
	if not root.has_node("SimEngine"):
		quit(2)
		return
	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	if not sim.start_campaign(index, "normal").ok:
		quit(2)
		return
	sim.paused = true
	var pilot := Pilot.new(sim, index)
	sim.weapon_attack.connect(func(attacker, target, _weapon, _shield):
		if target.tag in pilot.mission.heroes and sim.tick < 60 * sim.TICK_RATE:
			print(JSON.stringify({"hit_by": attacker.unit_type, "at": sim.tick, "target_hp": target.hp, "enemy_id": attacker.id, "hero_x": target.pos.x, "hero_y": target.pos.y})))
	var events := []
	var started := Time.get_ticks_msec()
	for second in 4200:
		if sim.campaign.status != "playing":
			break
		pilot.play(second)
		sim.step_ticks(sim.TICK_RATE)
		if second % 60 == 0:
			var event := {"seconds": second, "objective": sim.campaign.snapshot(sim, 1).primary,
				"army": pilot._ground(pilot._own()).size(), "crystal": sim.players[1].crystal,
				"supply": sim.players[1].supply_used, "hero_positions": pilot._own().filter(func(unit): return unit.tag in pilot.mission.heroes).map(func(unit): return [unit.unit_type, unit.pos.x, unit.pos.y, unit.hp]),
				"wall_seconds": (Time.get_ticks_msec() - started) / 1000.0}
			if not pilot._blink_points.is_empty() and not pilot.mission.heroes.is_empty():
				var next: Vector2 = pilot._blink_points[0]
				event["blink_next"] = [next.x, next.y, sim.can_see_position(1, next)]
			events.append(event)
			print(JSON.stringify(event))
		await process_frame
	var result: Dictionary = sim.campaign.snapshot(sim)
	var file := FileAccess.open(args[1], FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed": result.status == "victory", "result": result, "statistics": sim.players[1], "events": events,
		"navigation_recoveries": pilot.navigation_recoveries}, "  "))
	print("Mission playthrough: ", result.status, " • ", result.reason)
	quit(0 if result.status == "victory" else 1)
