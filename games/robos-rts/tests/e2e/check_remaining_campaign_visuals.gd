extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	root.size = Vector2i(1600, 900)
	var output := "res://tests/e2e/reports/full-campaign/visuals"
	DirAccess.make_dir_recursive_absolute(output)
	var battle: Node
	for index in range(Campaign.CONTAINMENT, Campaign.FINALE + 1):
		sim.start_campaign(index, "normal")
		sim.paused = true
		if battle == null:
			battle = load("res://scenes/RTSMain.tscn").instantiate()
			root.add_child(battle)
			current_scene = battle
		await process_frame
		var own: Array = sim.units.values().filter(func(unit): return unit.owner == 1 and not unit.get("campaign_scripted", false))
		var bases: Array = own.filter(func(unit): return unit.unit_type in ["colony_hub", "heartstone"])
		var focus: Dictionary = bases[0] if not bases.is_empty() else own[0]
		battle._focus_camera(focus.pos + Vector2(5, 1), 40)
		battle._select_tags([focus.tag])
		for frame in 12:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output.path_join(Campaign.MISSIONS[index].id + ".png"))
		print("Captured ", Campaign.MISSIONS[index].title)
	quit()
