extends SceneTree
## Headless check of plug-and-play gamepad support.
## godot4 --headless --audio-driver Dummy --path <game> --script res://tests/test_gamepad.gd

const SUPPORT_PATHS := ["res://scripts/GamepadSupport.gd", "res://src/systems/GamepadSupport.gd"]

var _fails := 0
var _presses := {}


class PressCounter extends Node:
	var counts := {}
	func _unhandled_input(event: InputEvent) -> void:
		for act in ["move_up", "move_down", "ui_up", "ui_accept"]:
			if event.is_action_pressed(act):
				counts[act] = int(counts.get(act, 0)) + 1


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_fails += 1


func _has_button(action: String, button: int) -> bool:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and ev.button_index == button and ev.device == -1:
			return true
	return false


func _motion(axis: int, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = 0
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)


func _button(button: int, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = 0
	ev.button_index = button
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var script: Script = null
	for p in SUPPORT_PATHS:
		if ResourceLoader.exists(p):
			script = load(p)
	_check(script != null, "GamepadSupport script exists")
	var support: Node = root.get_node_or_null("GamepadSupport")
	if support == null:
		support = script.new()
		support.name = "GamepadSupport"
		root.add_child(support)
	var counter := PressCounter.new()
	root.add_child(counter)
	await _frames(2)

	_check(_has_button("ui_accept", JOY_BUTTON_A), "A/Cross -> ui_accept")
	_check(_has_button("ui_cancel", JOY_BUTTON_B), "B/Circle -> ui_cancel")
	_check(_has_button("cmd_menu", JOY_BUTTON_START), "Start -> cmd_menu")
	_check(_has_button("cmd_menu", JOY_BUTTON_Y), "Y/Triangle -> cmd_menu")
	_check(_has_button("move_up", JOY_BUTTON_DPAD_UP) and _has_button("move_down", JOY_BUTTON_DPAD_DOWN)
		and _has_button("move_left", JOY_BUTTON_DPAD_LEFT) and _has_button("move_right", JOY_BUTTON_DPAD_RIGHT), "D-pad -> move_*")

	_button(JOY_BUTTON_A, true)
	await _frames(2)
	_check(Input.is_action_pressed("ui_accept"), "pressing A holds ui_accept")
	_button(JOY_BUTTON_A, false)
	await _frames(2)
	_check(not Input.is_action_pressed("ui_accept"), "releasing A releases ui_accept")

	var sd = support.get_script()
	_check(sd.stick_direction(Vector2(0.1, -0.2), Vector2i.ZERO) == Vector2i.ZERO, "stick deadzone")
	_check(sd.stick_direction(Vector2(0.8, -0.3), Vector2i.ZERO) == Vector2i(1, 0), "stick dominant axis")
	_check(sd.stick_direction(Vector2(0.0, -0.35), Vector2i(0, -1)) == Vector2i(0, -1), "stick hysteresis keeps direction")
	_check(sd.stick_direction(Vector2(0.0, -0.2), Vector2i(0, -1)) == Vector2i.ZERO, "stick release")

	support.repeat_directions = false
	counter.counts.clear()
	for v in [-0.3, -0.6, -0.8, -0.95, -0.9, -0.7]:
		_motion(JOY_AXIS_LEFT_Y, v)
		await _frames(1)
	await _frames(2)
	_check(Input.is_action_pressed("move_up"), "stick up holds move_up")
	_check(int(counter.counts.get("move_up", 0)) == 1, "stick tilt gives exactly one move_up press (got %d)" % int(counter.counts.get("move_up", 0)))
	_check(int(counter.counts.get("ui_up", 0)) == 1, "stick tilt gives exactly one ui_up press (got %d)" % int(counter.counts.get("ui_up", 0)))
	_motion(JOY_AXIS_LEFT_Y, 0.0)
	await _frames(2)
	_check(not Input.is_action_pressed("move_up"), "centring the stick releases move_up")

	support.repeat_directions = true
	counter.counts.clear()
	_button(JOY_BUTTON_DPAD_DOWN, true)
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < 900:
		await process_frame
	_button(JOY_BUTTON_DPAD_DOWN, false)
	await _frames(2)
	var n := int(counter.counts.get("move_down", 0))
	_check(n >= 3 and n <= 8, "holding D-pad down repeats move_down (got %d)" % n)

	print("GAMEPAD TESTS: %s (%d failures)" % ["OK" if _fails == 0 else "FAILED", _fails])
	quit(1 if _fails else 0)
