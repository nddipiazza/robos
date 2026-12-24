extends SceneTree

const SCENARIO := "res://book/labs/chapter-14b/material-yard.jsonld"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var output := ""
	for arg in args:
		if arg.begins_with("--capture="):
			output = arg.trim_prefix("--capture=")
	if output.is_empty() or DisplayServer.get_name() == "headless":
		printerr("Run with graphics and pass -- --capture=material-yard.png.")
		quit(1)
		return

	await process_frame
	AudioServer.set_bus_mute(0, true)
	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	sim.rts_mode = "human"
	var loaded: Dictionary = sim.load_scenario_file(SCENARIO)
	if not loaded.ok:
		printerr("Could not load the material yard: ", loaded)
		quit(1)
		return

	var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	battle.set_process(false)
	battle.banner_ttl = 0.0
	battle._focus_camera(Vector2(46, 37), 28.0)
	var world: Node = battle.world_3d
	world.sync_3d_entities(battle.selected_tags, 0.25, 1)

	for resource in sim.resources.values():
		var vent: Node3D = world.resource_nodes[resource.tag]
		var halo: MeshInstance3D = vent.get_node("GroundBloom")
		var jet: Node3D = vent.get_node("UnboundJet")
		var expected_open: bool = resource.id != "capped"
		if not halo.material_override is ShaderMaterial or jet.visible != expected_open:
			printerr("Expected a shader halo and the correct jet state for ", resource.id)
			quit(1)
			return
		if "--hide-halos" in args:
			halo.hide()
	if not battle.icons.is_ready:
		await battle.icons.icons_ready
	battle.hud.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image().save_png(output)
	battle.queue_free()
	await process_frame
	print("Material Yard capture: ", error_string(result))
	quit(0 if result == OK else 1)
