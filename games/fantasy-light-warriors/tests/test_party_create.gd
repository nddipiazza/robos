extends SceneTree
## Headless check of controller name entry and B-to-go-back on PartyCreate.
## godot4 --headless --audio-driver Dummy --path <game> --script res://tests/test_party_create.gd

var _fails := 0
var _pc: Node


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_fails += 1


func _act(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	_pc._unhandled_input(ev)


func _pad(button: int) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.pressed = true
	_pc._unhandled_input(ev)


func _key(code: int, uni: int = 0) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.unicode = uni
	ev.pressed = true
	_pc._unhandled_input(ev)


func _st() -> Dictionary:
	return _pc.get_party_create_state()


func _initialize() -> void:
	_pc = load("res://scenes/PartyCreate.tscn").instantiate()
	root.add_child.call_deferred(_pc)
	await process_frame
	await process_frame

	# Accept-only path still confirms the preset names.
	_act("ui_accept")
	_check(_st().step_mode == "name_entry" and _st().keyboard_key == "END", "keyboard opens with cursor on END")
	_act("ui_accept")
	_check(_st().active_slot == 1 and _st().slots[0].name == "ZEST", "A on END keeps preset name")

	# B in class select goes back to the previous hero's name.
	_act("ui_cancel")
	_check(_st().active_slot == 0 and _st().step_mode == "name_entry" and not _st().slots[0].confirmed, "B returns to previous hero")
	_act("ui_cancel")
	_check(_st().step_mode == "class_select" and _st().active_slot == 0, "B in name entry returns to class")
	_act("ui_cancel")
	_check(_st().active_slot == 0 and _st().step_mode == "class_select", "B on first hero stays put")

	# Type "BO" with the D-pad: up from END lands on row 3, up again row 2... go to row 0.
	_act("ui_accept")
	for i in 4:
		_act("move_up") # END row -> row 0
	_check(_st().keyboard_cursor.row == 0, "D-pad moves cursor to top row")
	while int(_st().keyboard_cursor.col) != 1:
		_act("move_left")
	_act("ui_accept") # B replaces the preset
	_check(_st().name_buffer == "B", "first letter replaces preset name")
	_act("move_down") # K..T row, col 1 = L
	_act("move_right")
	_act("move_right")
	_act("move_right") # O
	_act("ui_accept")
	_act("ui_accept")
	_check(_st().name_buffer == "BOO", "A types the selected letter")
	_pad(JOY_BUTTON_X)
	_check(_st().name_buffer == "BO", "X deletes a letter")
	_key(KEY_B, 98)
	_key(KEY_Z, 122)
	_check(_st().name_buffer == "BOBZ" and _st().keyboard_key == "END", "keyboard letters type, full name jumps to END")
	_act("cmd_menu")
	_check(_st().slots[0].name == "BOBZ" and _st().active_slot == 1, "START confirms the name")

	# Finish the party, then B from READY reopens warrior 4.
	for i in 6:
		_act("ui_accept")
	_check(_st().step_mode == "ready", "accept-only reaches READY")
	_act("ui_cancel")
	_check(_st().active_slot == 3 and _st().step_mode == "name_entry" and not _st().slots[3].confirmed, "B in READY returns to warrior 4")
	_key(KEY_BACKSPACE)
	_key(KEY_BACKSPACE)
	_key(KEY_BACKSPACE)
	_key(KEY_BACKSPACE)
	_key(KEY_ENTER)
	_check(_st().step_mode == "ready" and _st().slots[3].name == "MAGE", "empty name falls back to default")

	print("PARTY CREATE TEST %s (%d failures)" % ["PASSED" if _fails == 0 else "FAILED", _fails])
	quit(1 if _fails else 0)
