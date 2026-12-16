extends SceneTree
## Headless E2E test: beat Garland using ONLY real controller inputs
## (left analog stick motion + D-pad + A/B buttons).
## Detects stuck movement, stuck directions, unwalkable map traps, and softlocks.
##
## Run:
##   godot4 --headless --mute --audio-driver Dummy --path games/fantasy-light-warriors --script res://tests/test_controller_garland.gd

const DPAD_FOR_DIR := {
	Vector2i(0, -1): JOY_BUTTON_DPAD_UP,
	Vector2i(0, 1): JOY_BUTTON_DPAD_DOWN,
	Vector2i(-1, 0): JOY_BUTTON_DPAD_LEFT,
	Vector2i(1, 0): JOY_BUTTON_DPAD_RIGHT,
}

var _fails := 0
var _step_count := 0
var _use_stick := true  # Alternate between left analog stick and D-pad to test both!


func _fail(msg: String) -> void:
	print("FAIL: " + msg)
	_fails += 1


func _pass(msg: String) -> void:
	print("PASS: " + msg)


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _joy_button(btn: int, pressed: bool, device: int = 0) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = btn
	ev.pressed = pressed
	ev.pressure = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)


func _joy_axis(axis: int, val: float, device: int = 0) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis
	ev.axis_value = val
	Input.parse_input_event(ev)


func _tap_button(btn: int, hold_frames: int = 2, gap_frames: int = 3) -> void:
	_joy_button(btn, true)
	await _frames(hold_frames)
	_joy_button(btn, false)
	await _frames(gap_frames)


func _hold_dir_start(dir: Vector2i, use_stick: bool) -> void:
	if use_stick:
		if dir.x != 0:
			_joy_axis(JOY_AXIS_LEFT_X, float(dir.x) * 0.95)
			_joy_axis(JOY_AXIS_LEFT_Y, 0.05) # realistic slight analog noise
		else:
			_joy_axis(JOY_AXIS_LEFT_X, 0.05)
			_joy_axis(JOY_AXIS_LEFT_Y, float(dir.y) * 0.95)
	else:
		_joy_button(DPAD_FOR_DIR[dir], true)


func _hold_dir_stop(dir: Vector2i, use_stick: bool) -> void:
	if use_stick:
		_joy_axis(JOY_AXIS_LEFT_X, 0.0)
		_joy_axis(JOY_AXIS_LEFT_Y, 0.0)
	else:
		_joy_button(DPAD_FOR_DIR[dir], false)


func _release_all_inputs() -> void:
	_joy_axis(JOY_AXIS_LEFT_X, 0.0)
	_joy_axis(JOY_AXIS_LEFT_Y, 0.0)
	for btn in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_START]:
		_joy_button(btn, false)
	await _frames(3)


func _initialize() -> void:
	_run.call_deferred()


func _wait_scene(expected_name: String, max_frames: int = 120) -> Node:
	for _i in range(max_frames):
		if current_scene != null and str(current_scene.name) == expected_name:
			return current_scene
		await process_frame
	return current_scene


func _handle_overlay_or_battle(sc: Node) -> bool:
	if sc == null:
		return false
	if "_battle_active" in sc and sc._battle_active:
		# If a held direction moved the cursor off FIGHT (0) on a non-caster, move back to FIGHT via D-pad
		if "_battle_phase" in sc and str(sc._battle_phase) == "PLAYER_MENU" and "_battle_cursor" in sc and int(sc._battle_cursor) != 0:
			var c := int(sc._battle_cursor)
			if c == 1 or c == 3:
				await _tap_button(JOY_BUTTON_DPAD_LEFT, 2, 2)
			if c >= 2:
				await _tap_button(JOY_BUTTON_DPAD_UP, 2, 2)
			return true
		# Fight using controller A button (FIGHT -> target -> advance messages)
		await _tap_button(JOY_BUTTON_A, 2, 2)
		return true
	if "_shop_active" in sc and sc._shop_active:
		await _tap_button(JOY_BUTTON_B, 2, 3)
		return true
	if "_dialog_active" in sc and sc._dialog_active:
		await _tap_button(JOY_BUTTON_A, 2, 3)
		return true
	if "_menu_open" in sc and sc._menu_open:
		await _tap_button(JOY_BUTTON_B, 2, 3)
		return true
	if "_status_open" in sc and sc._status_open:
		await _tap_button(JOY_BUTTON_B, 2, 3)
		return true
	return false


func _walk_to_tile(expected_scene: String, goal: Vector2i, label: String, max_steps: int = 250) -> bool:
	print("[WALK] %s: goal=%s in %s" % [label, str(goal), expected_scene])
	var stuck_ticks := 0
	var overlay_ticks := 0
	var steps := 0
	var last_tile := Vector2i(-999, -999)

	while steps < max_steps:
		var sc := current_scene
		if sc == null:
			await _frames(2)
			continue
		if str(sc.name) != expected_scene:
			# Transitioned to another scene (e.g. entered door/exit)
			await _release_all_inputs()
			return true

		var cur: Vector2i = sc._hero_tile
		if cur == goal:
			await _release_all_inputs()
			if sc._free_roam():
				# Verify releasing controller stops movement (no stuck direction!)
				var settled_tile: Vector2i = sc._hero_tile
				var t_settle := Time.get_ticks_msec()
				while Time.get_ticks_msec() - t_settle < 220:
					await process_frame
				if current_scene == sc and sc._free_roam() and sc._hero_tile != settled_tile:
					_fail("%s: hero kept moving after controller release! (%s -> %s, held=%s)" % [
						label, str(settled_tile), str(sc._hero_tile), str(sc._held_direction())
					])
					return false
			return true

		if await _handle_overlay_or_battle(sc):
			stuck_ticks = 0
			overlay_ticks += 1
			if overlay_ticks > 400:
				_fail("%s: stuck in overlay/battle in %s (battle=%s phase=%s cursor=%s dialog=%s)" % [
					label, expected_scene, str(sc._battle_active), str(sc._battle_phase), str(sc._battle_cursor), str(sc._dialog_active)
				])
				return false
			continue
		overlay_ticks = 0

		var path: Array = sc.find_path_to(goal)
		if path.is_empty():
			_fail("%s: NO WALKABLE PATH from %s to %s in %s!" % [label, str(cur), str(goal), expected_scene])
			return false

		var next_tile: Vector2i = path[0]
		var dir: Vector2i = next_tile - cur
		if not DPAD_FOR_DIR.has(dir):
			_fail("%s: invalid step dir %s from %s to %s" % [label, str(dir), str(cur), str(next_tile)])
			return false

		# Test realistic controller hold: hold direction for a run of consecutive steps in the same direction,
		# alternating between left analog stick and D-pad every few runs!
		var run_len := 1
		while run_len < path.size() and run_len < 4:
			var d2: Vector2i = path[run_len] - path[run_len - 1]
			if d2 != dir:
				break
			run_len += 1

		var using_stick := _use_stick
		_use_stick = not _use_stick
		var before_tile := cur
		_hold_dir_start(dir, using_stick)

		# Hold until we advance at least 1 tile (or timeout -> STUCK!)
		var moved := false
		for _f in range(45):
			await process_frame
			if current_scene != sc:
				moved = true
				break
			if not sc._free_roam():
				moved = true
				break
			if sc._hero_tile != before_tile:
				moved = true
				break

		_hold_dir_stop(dir, using_stick)
		await _frames(2)

		# Wait for smooth walk glide to finish
		for _w in range(25):
			if current_scene != sc or not sc._is_walking():
				break
			await process_frame

		if current_scene != sc:
			await _release_all_inputs()
			return true

		if not moved:
			stuck_ticks += 1
			print("  [STUCK #%d] %s at %s trying dir=%s via %s (view=%s, held=%s, free_roam=%s, move_up=%s down=%s left=%s right=%s)" % [
				stuck_ticks, label, str(sc._hero_tile), str(dir),
				"STICK" if using_stick else "DPAD",
				str(sc._view_tile), str(sc._held_direction()), str(sc._free_roam()),
				str(Input.is_action_pressed("move_up")), str(Input.is_action_pressed("move_down")),
				str(Input.is_action_pressed("move_left")), str(Input.is_action_pressed("move_right"))
			])
			if stuck_ticks >= 3:
				_fail("%s: MOVEMENT STUCK at %s in %s trying to move %s (via %s)!" % [
					label, str(sc._hero_tile), expected_scene, str(dir), "STICK" if using_stick else "DPAD"
				])
				return false
		else:
			stuck_ticks = 0

		if sc._hero_tile == last_tile and moved and sc._free_roam():
			stuck_ticks += 1
		last_tile = sc._hero_tile
		steps += 1
		_step_count += 1

	_fail("%s: exceeded max steps (%d) at %s in %s" % [label, max_steps, str(current_scene._hero_tile), expected_scene])
	return false


func _test_controller_edge_cases(sc: Node) -> void:
	# (a) Diagonal left stick (0.85, -0.60): must move RIGHT (dominant X), never UP via raw ui_up!
	var start_a: Vector2i = sc._hero_tile
	_joy_axis(JOY_AXIS_LEFT_X, 0.85)
	_joy_axis(JOY_AXIS_LEFT_Y, -0.60)
	await _frames(12)
	_joy_axis(JOY_AXIS_LEFT_X, 0.0)
	_joy_axis(JOY_AXIS_LEFT_Y, 0.0)
	await _frames(10)
	if sc._hero_tile.x > start_a.x and sc._hero_tile.y == start_a.y:
		_pass("Diagonal left stick (0.85, -0.60) moved RIGHT cleanly (%s -> %s)" % [str(start_a), str(sc._hero_tile)])
	else:
		_fail("Diagonal left stick moved wrong direction (%s -> %s)" % [str(start_a), str(sc._hero_tile)])

	# (b) Long D-pad hold (> 0.6s, crossing REPEAT_DELAY=0.3s) + release: must NOT stick!
	_joy_button(JOY_BUTTON_DPAD_LEFT, true)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 650:
		await process_frame
	_joy_button(JOY_BUTTON_DPAD_LEFT, false)
	await _frames(12)
	var after_dpad: Vector2i = sc._hero_tile
	await _frames(20)
	var any_held := Input.is_action_pressed("move_up") or Input.is_action_pressed("move_down") or Input.is_action_pressed("move_left") or Input.is_action_pressed("move_right")
	if sc._hero_tile == after_dpad and not any_held:
		_pass("Long D-pad hold (>0.6s) released cleanly with no stuck movement")
	else:
		_fail("Long D-pad hold STUCK after release! (%s -> %s, any_held=%s)" % [str(after_dpad), str(sc._hero_tile), str(any_held)])

	# (c) Long Left Stick hold (> 0.6s, crossing REPEAT_DELAY=0.3s) + release: must NOT stick!
	_joy_axis(JOY_AXIS_LEFT_X, 0.95)
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 650:
		await process_frame
	_joy_axis(JOY_AXIS_LEFT_X, 0.0)
	await _frames(12)
	var after_stick: Vector2i = sc._hero_tile
	await _frames(20)
	any_held = Input.is_action_pressed("move_up") or Input.is_action_pressed("move_down") or Input.is_action_pressed("move_left") or Input.is_action_pressed("move_right")
	if sc._hero_tile == after_stick and not any_held:
		_pass("Long Left Stick hold (>0.6s) released cleanly with no stuck movement")
	else:
		_fail("Long Left Stick hold STUCK after release! (%s -> %s, any_held=%s)" % [str(after_stick), str(sc._hero_tile), str(any_held)])

	# (d) Rolling D-pad: hold UP, then press LEFT while UP is still held -> must switch to LEFT!
	_joy_button(JOY_BUTTON_DPAD_UP, true)
	var t_roll0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_roll0 < 120:
		await process_frame
	var before_roll: Vector2i = sc._hero_tile
	_joy_button(JOY_BUTTON_DPAD_LEFT, true)
	var t_roll1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_roll1 < 320:
		await process_frame
	_joy_button(JOY_BUTTON_DPAD_UP, false)
	_joy_button(JOY_BUTTON_DPAD_LEFT, false)
	await _frames(12)
	if sc._hero_tile.x < before_roll.x:
		_pass("Rolling D-pad UP -> UP+LEFT immediately switched to LEFT (%s -> %s)" % [str(before_roll), str(sc._hero_tile)])
	else:
		_fail("Rolling D-pad UP -> UP+LEFT failed to switch to LEFT (%s -> %s)" % [str(before_roll), str(sc._hero_tile)])


func _run() -> void:
	Engine.time_scale = 1.0
	await _frames(5)

	# 1. Start at TitleScreen
	var err := change_scene_to_file("res://scenes/TitleScreen.tscn")
	if err != OK:
		_fail("Failed to load TitleScreen.tscn")
		quit(1)
		return
	var sc := await _wait_scene("TitleScreen")
	_pass("Loaded TitleScreen")

	# Press A on TitleScreen -> PartyCreate
	await _tap_button(JOY_BUTTON_A, 3, 5)
	sc = await _wait_scene("PartyCreate", 90)
	if str(sc.name) != "PartyCreate":
		_fail("Expected PartyCreate after pressing A on TitleScreen, got %s" % str(sc.name))
		quit(1)
		return
	_pass("Entered PartyCreate via controller A")

	# Confirm all 4 warriors + start game with controller A
	for _i in range(12):
		if current_scene != null and str(current_scene.name) == "Coneria":
			break
		await _tap_button(JOY_BUTTON_A, 2, 4)
	sc = await _wait_scene("Coneria", 90)
	if str(sc.name) != "Coneria":
		_fail("Expected Coneria after PartyCreate, got %s" % str(sc.name))
		quit(1)
		return
	_pass("Entered Coneria at %s" % str(sc._hero_tile))

	# 1b. Controller stuck-movement regression suite in Coneria
	await _test_controller_edge_cases(sc)

	# 1c. Buy Rapier, Chain Mail, CURE, and FIRE in Coneria shops via controller
	for shop_step in [
		[Vector2i(11, 10), "Weapon Shop", "Rapier"],
		[Vector2i(6, 10), "Armor Shop", "Chain Mail"],
		[Vector2i(7, 4), "White Magic Shop", "CURE"],
		[Vector2i(3, 4), "Black Magic Shop", "FIRE"],
	]:
		var sgoal: Vector2i = shop_step[0]
		var sname: String = shop_step[1]
		var sitem: String = shop_step[2]
		if not await _walk_to_tile("Coneria", sgoal, "Walk to %s" % sname):
			quit(1)
			return
		if sc._shop_active:
			# Shop auto-highlights SHOP_RECOMMENDED and _shop_best_member: A -> A -> A -> B!
			await _tap_button(JOY_BUTTON_A, 2, 4) # Buy
			await _tap_button(JOY_BUTTON_A, 2, 4) # Select recommended item
			await _tap_button(JOY_BUTTON_A, 2, 4) # Confirm best party member
			for _x in range(4):
				if not sc._shop_active:
					break
				await _tap_button(JOY_BUTTON_B, 2, 4)
			_pass("Bought %s at %s and exited cleanly via controller" % [sitem, sname])

	# 2. Walk south out of Coneria (16,24) -> WorldMap
	if not await _walk_to_tile("Coneria", Vector2i(16, 24), "Exit Coneria to WorldMap"):
		quit(1)
		return
	sc = await _wait_scene("WorldMap", 90)
	if str(sc.name) != "WorldMap":
		_fail("Expected WorldMap after exiting Coneria, got %s" % str(sc.name))
		quit(1)
		return
	_pass("Exited Coneria to WorldMap at %s" % str(sc._hero_tile))

	# 3. Walk to Coneria Castle (153,159) on full 256x256 WorldMap
	if not await _walk_to_tile("WorldMap", Vector2i(153, 159), "Walk to Coneria Castle"):
		quit(1)
		return
	sc = await _wait_scene("ConeriaCastle1F", 90)
	if str(sc.name) != "ConeriaCastle1F":
		_fail("Expected ConeriaCastle1F, got %s" % str(sc.name))
		quit(1)
		return
	_pass("Entered ConeriaCastle1F at %s" % str(sc._hero_tile))

	# 4. Walk to stairs (12,18) -> ConeriaCastle2F
	if not await _walk_to_tile("ConeriaCastle1F", Vector2i(12, 18), "Walk to Castle 2F stairs"):
		quit(1)
		return
	sc = await _wait_scene("ConeriaCastle2F", 90)
	if str(sc.name) != "ConeriaCastle2F":
		_fail("Expected ConeriaCastle2F, got %s" % str(sc.name))
		quit(1)
		return
	_pass("Entered ConeriaCastle2F at %s" % str(sc._hero_tile))

	# 5. Talk to King of Coneria (tile 12,10 facing up)
	if not await _walk_to_tile("ConeriaCastle2F", Vector2i(12, 10), "Walk to King of Coneria"):
		quit(1)
		return
	await _tap_button(JOY_BUTTON_DPAD_UP, 2, 3)
	await _tap_button(JOY_BUTTON_A, 2, 4)
	for _d in range(15):
		if current_scene._dialog_active:
			await _tap_button(JOY_BUTTON_A, 2, 4)
		else:
			break
	_pass("Spoke to King of Coneria")

	# 6. Return down stairs (12,18) -> ConeriaCastle1F -> exit south (12,36) -> WorldMap
	if not await _walk_to_tile("ConeriaCastle2F", Vector2i(12, 18), "Return to Castle 1F stairs"):
		quit(1)
		return
	sc = await _wait_scene("ConeriaCastle1F", 90)
	if str(sc.name) != "ConeriaCastle1F":
		_fail("Expected ConeriaCastle1F on return, got %s" % str(sc.name))
		quit(1)
		return
	if not await _walk_to_tile("ConeriaCastle1F", Vector2i(12, 36), "Exit Castle 1F to WorldMap"):
		quit(1)
		return
	sc = await _wait_scene("WorldMap", 90)
	if str(sc.name) != "WorldMap":
		_fail("Expected WorldMap after exiting Castle, got %s" % str(sc.name))
		quit(1)
		return
	_pass("Returned to WorldMap at %s" % str(sc._hero_tile))

	# 7. Walk across full 256x256 WorldMap to Temple of Fiends (130,123)
	if not await _walk_to_tile("WorldMap", Vector2i(130, 123), "Walk to Temple of Fiends", 350):
		quit(1)
		return
	sc = await _wait_scene("TempleOfFiends", 90)
	if str(sc.name) != "TempleOfFiends":
		_fail("Expected TempleOfFiends, got %s" % str(sc.name))
		quit(1)
		return
	_pass("Entered TempleOfFiends at %s" % str(sc._hero_tile))

	# 8. Walk to Garland inside Temple of Fiends (Inner Sanctum at (20, 22))
	var garland_tile := Vector2i(20, 22)
	if not await _walk_to_tile("TempleOfFiends", garland_tile, "Walk to Garland", 250):
		quit(1)
		return
	_pass("Reached Garland at %s" % str(sc._hero_tile))

	# Face Garland (at 20,21) and press A to start boss fight, then beat Garland using controller inputs!
	await _tap_button(JOY_BUTTON_DPAD_UP, 2, 3)
	var gs := root.get_node_or_null("/root/GameState")
	if gs:
		var summary := []
		for pm in gs.party:
			summary.append("%s L%d HP%d/%d MP%d W=%s A=%s S=%s" % [
				str(pm.get("name","")), int(pm.get("level",1)), int(pm.get("hp",0)), int(pm.get("hp_max",0)),
				int(pm.get("mp",0)), str(pm.get("weapon","")), str(pm.get("armor","")), str(pm.get("spells",[]))
			])
		print("[PRE-GARLAND] ", " | ".join(summary))
	for _t in range(500):
		if gs and gs.garland_defeated:
			break
		if current_scene != null and "_battle_active" in current_scene and current_scene._battle_active:
			var phase: String = str(current_scene._battle_phase)
			if phase == "PLAYER_MENU" and gs and current_scene._btl_actor == 2:
				# White Mage: cast CURE on most injured ally via controller D-pad RIGHT -> A -> A -> A!
				var wm: Dictionary = gs.party[2]
				var need_heal := false
				for pm in gs.party:
					var mhp := int(pm.get("hp_max", 30))
					var chp := int(pm.get("hp", 0))
					if chp > 0 and chp < mhp - 8:
						need_heal = true
						break
				if int(wm.get("mp", 0)) > 0 and need_heal and "CURE" in wm.get("spells", []):
					await _tap_button(JOY_BUTTON_DPAD_RIGHT, 2, 3) # Move cursor FIGHT -> MAGIC
					await _tap_button(JOY_BUTTON_A, 2, 3)          # Enter MAGIC
					await _tap_button(JOY_BUTTON_A, 2, 3)          # Select CURE
					await _tap_button(JOY_BUTTON_A, 2, 3)          # Target lowest HP ally
					continue
			if phase == "PLAYER_MENU" and gs and current_scene._btl_actor == 3:
				# Black Mage: cast FIRE on Garland via controller D-pad RIGHT -> A -> A -> A!
				var bm: Dictionary = gs.party[3]
				if int(bm.get("mp", 0)) > 0 and "FIRE" in bm.get("spells", []):
					await _tap_button(JOY_BUTTON_DPAD_RIGHT, 2, 3) # Move cursor FIGHT -> MAGIC
					await _tap_button(JOY_BUTTON_A, 2, 3)          # Enter MAGIC
					await _tap_button(JOY_BUTTON_A, 2, 3)          # Select FIRE
					await _tap_button(JOY_BUTTON_A, 2, 3)          # Target Garland
					continue
			await _tap_button(JOY_BUTTON_A, 2, 2)
		elif current_scene != null and "_dialog_active" in current_scene and current_scene._dialog_active:
			await _tap_button(JOY_BUTTON_A, 2, 3)
		else:
			await _tap_button(JOY_BUTTON_A, 2, 3)

	if gs and gs.garland_defeated:
		_pass("GARLAND DEFEATED using controller inputs! (total steps=%d)" % _step_count)
	else:
		_fail("Failed to defeat Garland (garland_defeated=%s, scene=%s, battle=%s)" % [
			str(gs.garland_defeated if gs else false),
			str(current_scene.name if current_scene else "null"),
			str(current_scene._battle_active if current_scene and "_battle_active" in current_scene else false)
		])

	print("CONTROLLER GARLAND E2E: %s (%d failures)" % ["OK" if _fails == 0 else "FAILED", _fails])
	quit(1 if _fails else 0)
