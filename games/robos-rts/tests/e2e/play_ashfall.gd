extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const Pilot = preload("res://tests/e2e/AshfallPilot.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var budget := 3000
	var difficulty := "normal"
	var report_path := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--report="):
			report_path = argument.trim_prefix("--report=")
		elif argument.begins_with("--seconds="):
			budget = int(argument.trim_prefix("--seconds="))
		elif argument.begins_with("--difficulty="):
			difficulty = argument.trim_prefix("--difficulty=")
	var sim := root.get_node("SimEngine")
	if not sim.start_campaign(Campaign.QUARANTINE, difficulty).ok:
		quit(2)
		return
	sim.paused = true
	var battle := load("res://scripts/RTSMain.gd").new() as Node
	root.add_child(battle)
	var pilot := Pilot.new(sim, battle)
	for second in budget:
		if sim.campaign.status != "playing":
			break
		pilot.step(second)
		sim.step_ticks(sim.TICK_RATE)
		pilot.play.sample_movement()
	pilot.finish()
	var result: Dictionary = sim.campaign.snapshot(sim, 1)
	pilot.play.mark("result", {"status": result.status, "reason": result.reason,
		"cleared": result.infestation_cleared, "nights_defended": pilot._nights_defended,
		"combat_at_chokes": pilot._night_contacts})
	var reported := report_path.is_empty() or pilot.play.write_report(report_path)
	quit(int(not reported or result.status != "victory" or pilot._nights_defended == 0 or pilot._night_contacts.size() < 2))
