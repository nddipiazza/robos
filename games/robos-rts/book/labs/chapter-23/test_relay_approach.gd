extends SceneTree

const SCENARIO := "res://book/labs/chapter-23/relay-approach.jsonld"

var sim: Node
var battle: Node
var fail: Array[String] = []
var capture_dir := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.rts_mode = "backend"
	var loaded: Dictionary = sim.load_scenario_file(SCENARIO)
	if not loaded.ok:
		printerr(loaded)
		quit(1)
		return
	var marksman := _unit("marksman")
	var guard := _unit("guard")
	var relay := _unit("relay")
	if marksman.get("unit_type") != "marksman" or guard.is_empty() or relay.is_empty():
		printerr("Expected the Chapter 12 Marksman and the Relay Approach scenario.")
		quit(1)
		return

	# Check the alternate route while the fixture is still at its starting state.
	var support := _unit("support")
	var low_ground := Vector2(41, 41)
	_check(not support.is_empty() and sim.get_elevation_at(support.pos) > 2.0,
		"Support starts on the plateau.")
	var exit_path: Array = sim.compute_smooth_path(support.pos, low_ground, support.radius)
	_check(not exit_path.is_empty() and exit_path.back().distance_to(low_ground) < 0.2,
		"The south ramp provides a complete route to low ground.")

	if not await _setup_view():
		quit(1)
		return
	var starting_position: Vector2 = marksman.pos
	sim.step_ticks(3 * sim.TICK_RATE)
	_check(guard.hp == 28.0 and relay.hp == 26.0, "Both targets are untouched out of range.")
	await _capture("01-ready")

	if battle != null:
		battle.inject_input({"type": "key", "key": "T", "pressed": true})
		battle.inject_input({"type": "key", "key": "T", "pressed": false})
	else:
		sim.issue_command([marksman.tag], "steady_aim")
	_check(int(marksman.get("steady_aim_ready", 0)) > sim.tick, "Steady Aim activates.")
	sim.step_ticks(sim.TICK_RATE)
	_check(guard.hp < 28.0 and sim.units.has(guard.tag), "The first long shot wounds the guard.")
	_check(marksman.pos.is_equal_approx(starting_position), "The Marksman fires from the ridge.")
	await _capture("02-first-shot")

	sim.step_ticks(5 * sim.TICK_RATE)
	var outcome: Dictionary = sim.match_state
	_check(not sim.units.has(guard.tag) and not sim.units.has(relay.tag),
		"The guard and relay are destroyed in the ability window.")
	_check(outcome.status == "finished" and outcome.winner == 1, "The relay loss wins the match.")
	_check(marksman.pos.is_equal_approx(starting_position) and marksman.hp == 40.0,
		"The Marksman wins without walking into return fire.")
	await _capture("03-victory")

	if fail.is_empty():
		print("PASS: Relay Approach won at tick ", outcome.finished_tick)
	else:
		for message in fail:
			printerr(message)
	quit(0 if fail.is_empty() else 1)


func _setup_view() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=")
	if DisplayServer.get_name() == "headless":
		return capture_dir.is_empty()
	if not capture_dir.is_empty():
		var error := DirAccess.make_dir_recursive_absolute(capture_dir)
		if error != OK:
			printerr("Cannot create capture directory: ", error_string(error))
			return false
	battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	battle.match_menu.edge_scroll = false
	battle._focus_camera(Vector2(31, 29), 46.0)
	await process_frame
	var point: Vector2 = battle.world_to_screen(_unit("marksman").pos, 1.0)
	battle.inject_input({"type": "mouse_button", "button": 1, "x": point.x, "y": point.y, "pressed": true})
	battle.inject_input({"type": "mouse_button", "button": 1, "x": point.x, "y": point.y, "pressed": false})
	_check(battle.selected_tags == [_unit("marksman").tag], "The click selects the Marksman.")
	return true


func _capture(name: String) -> void:
	if battle == null:
		return
	await process_frame
	await RenderingServer.frame_post_draw
	if not capture_dir.is_empty():
		var image := root.get_texture().get_image()
		_check(image.save_png(capture_dir.path_join(name + ".png")) == OK, "The frame can be saved.")


func _unit(id: String) -> Dictionary:
	for unit in sim.units.values():
		if unit.id == id:
			return unit
	return {}


func _check(ok: bool, message: String) -> void:
	if not ok:
		fail.append(message)
