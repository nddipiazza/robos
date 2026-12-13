extends SceneTree
# Run with a native display. Sending a synthetic hover skips the fullscreen border.

const FOCUS := Vector2(128, 128)
const DELTA := 0.1

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("The camera edge scroll test requires a native game window.")
		quit(1)
		return

	await process_frame
	var saved_cursor := DisplayServer.mouse_get_position()
	var sim = root.get_node("SimEngine")
	sim.load_scenario_dict({"name": "Camera edge scroll", "paused": true, "decor": false, "map": {"width": 256, "height": 256}})
	var battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	battle.set_process(false)
	if not battle.icons.is_ready:
		await battle.icons.icons_ready
	battle.match_menu.edge_scroll = true
	root.mode = Window.MODE_FULLSCREEN
	root.grab_focus()
	await create_timer(0.25).timeout
	if not root.has_focus():
		printerr("The test game window could not take focus.")
		quit(1)
		return

	var monitor := root.current_screen
	var origin := DisplayServer.screen_get_position(monitor)
	var size := DisplayServer.screen_get_size(monitor)
	var settings: Array = battle.match_menu.PAN_SPEEDS
	var map_bottom: Vector2 = root.get_screen_transform() * Vector2(0.0, battle.HUD_TOP)
	var bottom_edge := roundi(map_bottom.y) - 4
	for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		var at := origin + Vector2i(
			0 if direction.x < 0 else (size.x - 1 if direction.x > 0 else size.x / 2),
			0 if direction.y < 0 else (bottom_edge - origin.y if direction.y > 0 else size.y / 2))
		_check_pan(battle, at, Vector2(direction).normalized(), float(settings[1]))
	var middle_x := origin.x + size.x / 2
	_check_pan(battle, Vector2i(middle_x, bottom_edge - 30), Vector2.ZERO, float(settings[1]))
	_check_pan(battle, Vector2i(middle_x, bottom_edge + 12), Vector2.ZERO, float(settings[1]))
	_check_pan(battle, Vector2i(middle_x, origin.y + size.y - 1), Vector2.ZERO, float(settings[1]))
	_check_pan(battle, origin + size / 2, Vector2.ZERO, float(settings[1]))
	_check_pan(battle, origin, Vector2(-1, -1).normalized(), float(settings[0]))
	_check_pan(battle, origin, Vector2(-1, -1).normalized(), float(settings[2]))
	battle.match_menu.edge_scroll = false
	_check_pan(battle, origin, Vector2.ZERO, float(settings[2]))
	DisplayServer.warp_mouse(saved_cursor - root.position)
	battle.queue_free()
	await process_frame

	if failures == 0:
		print("PASS: Native fullscreen edges and corners pan at the configured speed, with bottom panning above the HUD.")
	quit(0 if failures == 0 else 1)

func _check_pan(battle, cursor: Vector2i, direction: Vector2, speed: float) -> void:
	battle.world_3d.set_focus(FOCUS, 50.0)
	battle.match_menu.pan_speed = speed
	DisplayServer.warp_mouse(cursor - root.position)
	battle._handle_camera_pan(DELTA)
	var movement: Vector2 = battle.world_3d.get_focus() - FOCUS
	var expected := direction * DELTA * speed
	if DisplayServer.mouse_get_position() != cursor or not movement.is_equal_approx(expected):
		failures += 1
		printerr("Cursor %s: expected camera movement %s, got %s." % [cursor, expected, movement])
