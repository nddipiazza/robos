extends SceneTree

const SCENARIO := "res://book/labs/chapter-14b/fog-ridge.jsonld"
const Vision = preload("res://scripts/engine/RTSVision.gd")
const ROAD_HOME := Vector2(40, 49)
const UNSEEN := Vector2(90, 48)

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var capture := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			capture = arg.trim_prefix("--capture=")
	var rendered := DisplayServer.get_name() != "headless"
	if not capture.is_empty() and not rendered:
		printerr("Omit --headless to capture a viewport.")
		quit(1)
		return

	await process_frame
	AudioServer.set_bus_mute(0, true)
	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	sim.rts_mode = "human" if rendered else "backend"
	var loaded: Dictionary = sim.load_scenario_file(SCENARIO)
	if not loaded.ok:
		printerr("Could not load Fog Ridge: ", loaded)
		quit(1)
		return

	var scout: Dictionary = sim.units.values().filter(func(unit): return unit.id == "scout").front()
	var guard: Dictionary = sim.units.values().filter(func(unit): return unit.id == "guard").front()
	_check(sim.vision.state_at(1, guard.pos) == Vision.VISIBLE, "The scout starts with sight of the guard.")
	_check(_observes_guard(sim.get_observation(1), guard.tag), "The guard appears in player 1's initial observation.")
	_check(sim.issue_command([scout.tag], "move", ROAD_HOME).ok, "The scout accepts a normal Move order.")
	sim.step_ticks(10 * sim.TICK_RATE)
	_check(scout.pos.distance_to(ROAD_HOME) < 2.0, "The Pioneer reaches the friendly road.")
	_check(sim.vision.state_at(1, scout.pos) == Vision.VISIBLE, "The road is currently visible.")
	_check(sim.vision.state_at(1, guard.pos) == Vision.EXPLORED, "The guard's position is explored.")
	_check(sim.vision.state_at(1, UNSEEN) == Vision.UNEXPLORED, "The far east stays unexplored.")
	_check(_observes_guard(sim.get_observation(0), guard.tag), "The guard is still alive.")
	_check(not _observes_guard(sim.get_observation(1), guard.tag), "Player 1 no longer observes the guard.")

	if rendered:
		var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
		root.add_child(battle)
		current_scene = battle
		battle.set_process(false)
		battle.banner_ttl = 0.0
		battle._focus_camera(Vector2(54, 42), 48.0)
		var world: Node = battle.world_3d
		world.sync_3d_entities(battle.selected_tags, 0.0, 1)
		var mask: Image = world.fog_texture.get_image()
		_check(_alpha_byte(mask, scout.pos) == 0, "Visible cell uploads alpha 0.")
		_check(_alpha_byte(mask, guard.pos) == 152, "Explored cell uploads alpha 152.")
		_check(_alpha_byte(mask, UNSEEN) == 255, "Unexplored cell uploads alpha 255.")
		if not battle.icons.is_ready:
			await battle.icons.icons_ready
		battle.hud.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw
		if not capture.is_empty():
			_check(root.get_texture().get_image().save_png(capture) == OK, "Save the gameplay screenshot.")
		battle.queue_free()
		await process_frame

	print("Fog Ridge lab: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)

func _observes_guard(observation: Dictionary, guard_tag: int) -> bool:
	return observation.units.any(func(unit): return unit.tag == guard_tag)

func _alpha_byte(mask: Image, position: Vector2) -> int:
	var cell := Vector2i((position / Vision.CELL_SIZE).floor())
	return roundi(mask.get_pixelv(cell).a * 255.0)

func _check(condition: bool, description: String) -> void:
	if not condition:
		failures.append(description)
		printerr("FAIL: ", description)
