extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const Pilot = preload("res://tests/e2e/CampaignContractsPilot.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["12", "13", "14"]:
		printerr("Choose mission 12, 13 or 14 after --")
		quit(2)
		return
	var index := int(args[0]) - 1
	if not sim.start_campaign(index, "normal").ok:
		quit(1)
		return
	sim.paused = true
	var pilot := Pilot.new(sim, index)
	for second in range(0, 900 if index == Campaign.CONTRACT else 720, 2):
		if sim.campaign.status != "playing":
			break
		pilot.play(second)
		sim.step_ticks(2 * sim.TICK_RATE)
		if second % 60 == 0:
			print(second, "s ", sim.campaign.snapshot(sim, 1).primary)
	print(JSON.stringify(sim.campaign.snapshot(sim, 1)))
	quit(int(sim.campaign.status != "victory" or pilot.failed_geometry))
