extends Node
## Plug-and-play gamepad support.
##
## Buttons are mapped in project.godot ([input], device -1), so any controller in
## Godot's built-in SDL controller database (Xbox, PlayStation, Switch Pro, 8BitDo,
## Logitech, generic USB pads, ...) works the moment it is plugged in:
##   A / Cross      -> ui_accept      B / Circle -> ui_cancel
##   Start, Y / △   -> cmd_menu       D-pad      -> move_*
## This autoload adds what the input map alone cannot do well:
##   * strips raw left-stick InputEventJoypadMotion from built-in ui_* actions so
##     diagonal stick tilts or analog drift never fight the digital 4-way direction;
##   * converts the left stick into a clean 4-way digital direction with hysteresis;
##   * tracks physical D-pad presses (most-recently-pressed wins when rolling
##     diagonally) without ever injecting fake InputEventJoypadButton events that
##     could latch Input.is_joy_button_pressed() stuck;
##   * optional hold-to-repeat for directions ([gamepad] repeat_directions=true)
##     using InputEventAction pulses so physical button state is never corrupted;
##   * a short on-screen notice when a controller is connected or disconnected.
## Shared by Quest: Warrior Dragon and Fantasy: Light Warriors (keep both copies identical).

const PRESS_THRESHOLD := 0.5
const RELEASE_THRESHOLD := 0.3
const REPEAT_DELAY := 0.3
const REPEAT_INTERVAL := 0.16
const TOAST_SECONDS := 3.0
const DPAD := {
	Vector2i(0, -1): JOY_BUTTON_DPAD_UP,
	Vector2i(0, 1): JOY_BUTTON_DPAD_DOWN,
	Vector2i(-1, 0): JOY_BUTTON_DPAD_LEFT,
	Vector2i(1, 0): JOY_BUTTON_DPAD_RIGHT,
}
const BUTTON_TO_DIR := {
	JOY_BUTTON_DPAD_UP: Vector2i(0, -1),
	JOY_BUTTON_DPAD_DOWN: Vector2i(0, 1),
	JOY_BUTTON_DPAD_LEFT: Vector2i(-1, 0),
	JOY_BUTTON_DPAD_RIGHT: Vector2i(1, 0),
}
const DIR_ACTIONS := {
	Vector2i(0, -1): ["move_up", "ui_up"],
	Vector2i(0, 1): ["move_down", "ui_down"],
	Vector2i(-1, 0): ["move_left", "ui_left"],
	Vector2i(1, 0): ["move_right", "ui_right"],
}

var repeat_directions := false

var _axes := {}        # device -> Vector2 (left stick)
var _stick_dir := {}   # device -> Vector2i
var _dpad_stack := {}  # device -> Array[Vector2i] (physical D-pad buttons held, most recent last)
var _connected := {}   # device -> true (Godot also re-reports pads present at startup)
var _repeat_device := -1
var _repeat_dir := Vector2i.ZERO
var _repeat_left := 0.0
var _action_repeat_dir := Vector2i.ZERO
var _toast_layer: CanvasLayer
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_left := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	repeat_directions = bool(ProjectSettings.get_setting("gamepad/repeat_directions", false))
	_strip_raw_stick_from_ui_actions()
	_build_toast()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	for device in Input.get_connected_joypads():
		_on_joy_connection_changed(device, true)


func _strip_raw_stick_from_ui_actions() -> void:
	for act in ["ui_up", "ui_down", "ui_left", "ui_right"]:
		if not InputMap.has_action(act):
			continue
		for ev in InputMap.action_get_events(act).duplicate():
			if ev is InputEventJoypadMotion:
				InputMap.action_erase_event(act, ev)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		var btn := event as InputEventJoypadButton
		if BUTTON_TO_DIR.has(btn.button_index):
			var dir: Vector2i = BUTTON_TO_DIR[btn.button_index]
			var stack: Array = _dpad_stack.get(btn.device, [])
			stack.erase(dir)
			if btn.pressed:
				stack.append(dir)
			else:
				if _action_repeat_dir == dir:
					_emit_dir_actions(dir, false)
					_action_repeat_dir = Vector2i.ZERO
			_dpad_stack[btn.device] = stack
		return

	if not (event is InputEventJoypadMotion):
		return
	var motion := event as InputEventJoypadMotion
	if motion.axis != JOY_AXIS_LEFT_X and motion.axis != JOY_AXIS_LEFT_Y:
		return
	var v: Vector2 = _axes.get(motion.device, Vector2.ZERO)
	if motion.axis == JOY_AXIS_LEFT_X:
		v.x = motion.axis_value
	else:
		v.y = motion.axis_value
	_axes[motion.device] = v
	var current: Vector2i = _stick_dir.get(motion.device, Vector2i.ZERO)
	var next := stick_direction(v, current)
	if next != current:
		_stick_dir[motion.device] = next
		if current != Vector2i.ZERO:
			_emit_dir_actions(current, false)
		if next != Vector2i.ZERO:
			_emit_dir_actions(next, true)
	# Raw stick motion would otherwise hit the built-in ui_* actions on every tiny
	# movement and scroll menus uncontrollably; scenes see the digital actions instead.
	get_viewport().set_input_as_handled()


## Returns the single active 4-way direction from any controller (physical D-pad
## most-recent direction or hysteresis-filtered left stick), or Vector2i.ZERO.
func current_direction() -> Vector2i:
	return _held_direction()[1]


## 4-way direction for a stick vector, keeping the current direction until the
## stick falls back under the release threshold (prevents jitter at the edge).
static func stick_direction(v: Vector2, current: Vector2i) -> Vector2i:
	if current != Vector2i.ZERO:
		var along := Vector2(current).dot(v)
		var across := absf(Vector2(current.y, current.x).dot(v))
		if along >= RELEASE_THRESHOLD and across <= along:
			return current
	if v.length() < PRESS_THRESHOLD:
		return Vector2i.ZERO
	if absf(v.x) > absf(v.y):
		return Vector2i(int(signf(v.x)), 0)
	return Vector2i(0, int(signf(v.y)))


func _process(delta: float) -> void:
	if _toast_left > 0.0:
		_toast_left -= delta
		_toast_panel.modulate.a = clampf(_toast_left / 0.5, 0.0, 1.0)
		_toast_panel.visible = _toast_left > 0.0
	if not repeat_directions:
		return
	var held := _held_direction()
	var device: int = held[0]
	var dir: Vector2i = held[1]
	if dir != _repeat_dir or device != _repeat_device:
		if _action_repeat_dir != Vector2i.ZERO and _action_repeat_dir != dir:
			_emit_dir_actions(_action_repeat_dir, false)
			_action_repeat_dir = Vector2i.ZERO
		_repeat_dir = dir
		_repeat_device = device
		_repeat_left = REPEAT_DELAY
		return
	if dir == Vector2i.ZERO:
		return
	_repeat_left -= delta
	if _repeat_left <= 0.0:
		_repeat_left += REPEAT_INTERVAL
		# Emit a fresh action pulse without touching physical joypad button state.
		_emit_dir_actions(dir, false)
		_emit_dir_actions(dir, true)
		_action_repeat_dir = dir


func _held_direction() -> Array:
	for device in _dpad_stack:
		var stack: Array = _dpad_stack[device]
		# Prune any direction no longer physically held if joypad is connected.
		while not stack.is_empty():
			var top: Vector2i = stack[stack.size() - 1]
			if Input.is_joy_button_pressed(device, DPAD[top]):
				return [device, top]
			stack.pop_back()
	for device in _stick_dir:
		if _stick_dir[device] != Vector2i.ZERO:
			return [device, _stick_dir[device]]
	for device in Input.get_connected_joypads():
		for dir in DPAD:
			if Input.is_joy_button_pressed(device, DPAD[dir]):
				return [device, dir]
	return [-1, Vector2i.ZERO]


func _emit_dir_actions(dir: Vector2i, pressed: bool) -> void:
	var actions: Array = DIR_ACTIONS.get(dir, [])
	for act in actions:
		var ev := InputEventAction.new()
		ev.action = act
		ev.pressed = pressed
		ev.strength = 1.0 if pressed else 0.0
		Input.parse_input_event(ev)
		if pressed:
			Input.action_press.call_deferred(act, 1.0)
		else:
			Input.action_release.call_deferred(act)


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	var pad_name := Input.get_joy_name(device)
	if pad_name.is_empty():
		pad_name = "Controller %d" % device
	if connected == _connected.has(device):
		return
	if connected:
		_connected[device] = true
		print("[Gamepad] connected #%d: %s (%s)" % [device, pad_name, Input.get_joy_guid(device)])
		show_toast("Controller connected: %s" % pad_name)
	else:
		print("[Gamepad] disconnected #%d: %s" % [device, pad_name])
		var prev_stick: Vector2i = _stick_dir.get(device, Vector2i.ZERO)
		if prev_stick != Vector2i.ZERO:
			_emit_dir_actions(prev_stick, false)
		_connected.erase(device)
		_axes.erase(device)
		_stick_dir.erase(device)
		_dpad_stack.erase(device)
		show_toast("Controller disconnected")


func show_toast(text: String) -> void:
	if _toast_label == null:
		return
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_panel.modulate.a = 1.0
	_toast_left = TOAST_SECONDS


func _build_toast() -> void:
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = 120
	add_child(_toast_layer)
	_toast_panel = PanelContainer.new()
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 8)
	_toast_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0.2, 0.9)
	style.border_color = Color(1, 1, 1)
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	_toast_panel.add_theme_stylebox_override("panel", style)
	_toast_label = Label.new()
	_toast_label.add_theme_font_size_override("font_size", 12)
	_toast_panel.add_child(_toast_label)
	_toast_layer.add_child(_toast_panel)
