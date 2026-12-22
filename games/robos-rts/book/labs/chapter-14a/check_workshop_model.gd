extends SceneTree

const SCENARIO := "res://book/labs/chapter-14a/workshop-yard.jsonld"

var models: Script
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var edited := "--edited" in args
	var capture := ""
	for arg in args:
		if arg.begins_with("--capture="):
			capture = arg.trim_prefix("--capture=")
	var rendered := DisplayServer.get_name() != "headless"
	if not capture.is_empty() and not rendered:
		printerr("Omit --headless when capturing a frame.")
		quit(1)
		return

	await process_frame
	models = load("res://scripts/RTSModels.gd")
	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	sim.rts_mode = "human" if rendered else "backend"
	var loaded: Dictionary = sim.load_scenario_file(SCENARIO)
	if not loaded.ok:
		printerr("Could not load the Workshop yard: ", loaded)
		quit(1)
		return

	var battle: Node
	if rendered:
		battle = load("res://scenes/RTSMain.tscn").instantiate()
		root.add_child(battle)
		current_scene = battle
		battle.match_menu.edge_scroll = false
		battle.set_process(false)

	var workshop: Dictionary = sim.units.values().filter(func(unit): return unit.id == "workshop_demo").front()
	var model: Node3D = models.build("workshop", 1)
	_check_model(model, edited, 1)
	model.free()
	if edited:
		var opponent: Node3D = models.build("workshop", 2)
		_check_model(opponent, true, 2)
		opponent.free()

	if rendered:
		var world: Node = battle.world_3d
		battle.selected_tags.assign([int(workshop.tag)])
		battle.banner_ttl = 0.0
		battle._focus_camera(workshop.pos, 27.0)
		world.sync_3d_entities(battle.selected_tags, 0.0)
		var view: Node3D = world.unit_nodes.get(workshop.tag)
		_check(view != null and view.get_meta("model_type", "") == "workshop", "Workshop has a world instance")
		var bounds: AABB = world._unit_pick_bounds.get("workshop", AABB())
		var expected_height := 3.04 if edited else 4.13
		_check(absf(bounds.size.y - expected_height) < 0.02, "World renderer uses the expected Workshop geometry")
		if not battle.icons.is_ready:
			await battle.icons.icons_ready
		_check(battle.icons.get_icon("workshop") != null, "Workshop thumbnail renders")
		if not capture.is_empty():
			battle.hud.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			_check(frame.save_png(capture) == OK, "Saved the gameplay frame")

	var definition: Dictionary = root.get_node("RTSData").get_unit_def("workshop")
	_check(definition.footprint == Vector2i(3, 3) and workshop.hp == 1250.0, "Workshop footprint and HP")
	var gun: Dictionary = root.get_node("RTSData").get_unit_def("howitzer")
	var accepted: Dictionary = sim.issue_command([workshop.tag], "train_howitzer")
	_check(accepted.ok, "Workshop accepts Train Howitzer")
	_check(sim.players[1].crystal == 350 and sim.players[1].aether == 375, "Howitzer costs 150 crystal and 125 aether")
	sim.step_ticks(ceili((gun.build_time + 1.0) * sim.TICK_RATE))
	_check(sim.units.values().any(func(unit): return unit.owner == 1 and unit.unit_type == "howitzer"), "Paid Howitzer reaches the map")
	if battle:
		battle.queue_free()
		await process_frame
	print("Workshop model lab (%s): %s" % ["edited" if edited else "stock", "passed" if failures.is_empty() else failures])
	quit(0 if failures.is_empty() else 1)

func _check_model(model: Node3D, edited: bool, owner_id: int) -> void:
	var roof := model.find_child("Surf_team_roof", true, false) as MeshInstance3D
	_check((roof != null) == edited, "Expected Workshop roof variant")
	if edited:
		var shell := model.find_child("WorkshopShell", true, false) as MeshInstance3D
		var palette: StandardMaterial3D
		if shell and shell.mesh and shell.mesh.get_surface_count() > 0:
			palette = shell.mesh.surface_get_material(0) as StandardMaterial3D
		_check(palette != null and palette.albedo_texture != null, "Garage palette texture is embedded")
		if roof:
			_check(roof.material_override == models.team_mat(owner_id), "Roof uses owner %d team material" % owner_id)
	var rally := model.find_child("RallyPoint", true, false) as Node3D
	_check(rally != null and rally.position.is_equal_approx(Vector3(0.24, 0.0, 3.096)), "Imported rally marker keeps its position")

func _check(condition: bool, description: String) -> void:
	if not condition:
		failures.append(description)
		printerr("FAIL: ", description)
