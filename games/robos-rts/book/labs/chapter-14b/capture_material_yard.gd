extends SceneTree

const SCENARIO := "res://book/labs/chapter-14b/material-yard.jsonld"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var closeup := "--closeup" in args
	var output := ""
	for arg in args:
		if arg.begins_with("--capture="):
			output = arg.trim_prefix("--capture=")
	if output.is_empty() or DisplayServer.get_name() == "headless":
		printerr("Run with graphics and pass -- --capture=material-yard.png.")
		quit(1)
		return
	if closeup and "--hide-halos" in args:
		printerr("--closeup captures the normal halo and its footprint. Run it separately from --hide-halos.")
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
	battle._focus_camera(Vector2(35, 36.7) if closeup else Vector2(46, 37), 28.0)
	var world: Node = battle.world_3d
	if closeup:
		world.camera_3d.fov = 25.0
	world.sync_3d_entities(battle.selected_tags, 0.25, 1)

	var regular_halo: MeshInstance3D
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
		if resource.id == "regular":
			regular_halo = halo
		elif closeup:
			vent.hide()
	if closeup and regular_halo == null:
		printerr("Could not find the regular vent for the close-up.")
		quit(1)
		return
	if not battle.icons.is_ready:
		await battle.icons.icons_ready
	battle.hud.queue_redraw()
	var result := await _capture(output)
	if closeup and result == OK:
		_show_footprint(regular_halo, world.camera_3d)
		result = await _capture(output.get_basename() + "-footprint.png")
	battle.queue_free()
	await process_frame
	print("Material Yard capture: ", error_string(result))
	quit(0 if result == OK else 1)

func _capture(output: String) -> Error:
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image().save_png(output)

func _show_footprint(halo: MeshInstance3D, camera: Camera3D) -> void:
	# Keep the real mesh in place and turn only its additive contribution off.
	var material := halo.material_override.duplicate() as ShaderMaterial
	material.set_shader_parameter("strength", 0.0)
	halo.material_override = material

	var half_size := (halo.mesh as QuadMesh).size * 0.5
	var points := PackedVector2Array()
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var offset: Vector2 = corner * half_size
		points.append(camera.unproject_position(halo.to_global(Vector3(offset.x, offset.y, 0))))
	var layer := CanvasLayer.new()
	layer.layer = 10
	current_scene.add_child(layer)
	var outline := Line2D.new()
	outline.points = points
	outline.closed = true
	outline.width = 3.0
	outline.default_color = Color("#fff3a8")
	outline.antialiased = true
	layer.add_child(outline)
