extends SceneTree

const Mutators = preload("res://scripts/engine/RTSCoopMutators.gd")
const Commanders = preload("res://scripts/engine/RTSCoopCommanders.gd")

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Mutator HUD test requires a rendered window.")
		quit(1)
		return
	await process_frame
	var sim := root.get_node("SimEngine")
	var coop := root.get_node("RTSCoop")
	sim.startup_complete = true
	var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	var hud: Node = battle.hud
	var commanders := {"1": {"commander_id": "marshal_vale", "prestige": 3}, "2": {"commander_id": "hierarch_neral"}}
	_check(coop.start_match("brutal_plus", 1, 501, false, commanders), "Launch a real Brutal+1 match with Vale P3")
	if not sim.is_coop():
		printerr(coop.status)
		quit(1)
		return
	sim.paused = true
	var initial: Array = hud.coop_mutator_badges()
	_check(initial.size() == 1, "The reveal starts with one icon at the bottom")
	battle.hover_override = battle.FACTION_CARD.get_center()
	var expected: Dictionary = Commanders.get_commander_def("marshal_vale").prestiges[3]
	_check(hud.hovered_commander_prestige() == expected, "Hovering Marshal Vale's card shows Rebel Raider's advantage and trade-off")
	await process_frame
	await RenderingServer.frame_post_draw
	battle.hover_override = Vector2(360, 220)
	_check(hud.hovered_commander_prestige().is_empty(), "Moving off the commander card dismisses the prestige tooltip")
	battle.hover_override = null
	await create_timer(0.85).timeout
	var badges: Array = _check_stack(sim, battle, 2, 3)
	var snapshot: Dictionary = bytes_to_var(coop._pack_state().decompress_dynamic(32 * 1024 * 1024, FileAccess.COMPRESSION_DEFLATE))
	_check(snapshot.match.mutators == sim.match_state.mutators, "Both co-op seats receive the same rolled mutations")
	if not initial.is_empty() and not badges.is_empty():
		_check(initial[0].rect.position.y > badges[0].rect.position.y, "The first icon slides up into place")
		var center: Vector2 = badges[0].rect.get_center()
		battle.hover_override = center
		battle.pending_ability = "ping"
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = center
		battle._on_mouse_button(click)
		_check(battle.pending_ability == "ping", "Clicking the icon does not place a ping on the map")
		battle.pending_ability = ""
		await process_frame
		await RenderingServer.frame_post_draw
		var output := OS.get_environment("RTS_MUTATOR_HUD_SCREENSHOT")
		if not output.is_empty():
			root.get_texture().get_image().save_png(output)
		battle.hover_override = null

	var four_seed := -1
	for seed in range(64):
		if Mutators.roll(6, seed).mutators.size() == 4:
			four_seed = seed
			break
	_check(four_seed >= 0 and coop.start_match("brutal_plus", 6, four_seed), "Launch Brutal+6 with four rolled mutations")
	sim.paused = true
	await create_timer(0.85).timeout
	_check_stack(sim, battle, 4, 4)
	commanders["1"]["prestige"] = 0
	_check(coop.start_match("brutal", 0, 501, false, commanders), "Start a regular Brutal match with base Vale")
	_check(hud.coop_mutator_badges().is_empty(), "Regular Brutal clears the previous stack")
	battle.hover_override = battle.FACTION_CARD.get_center()
	_check(hud.hovered_commander_prestige().is_empty(), "The base commander has no prestige tooltip")
	_check_vale_calldown_shortcuts(sim, battle)
	coop.leave()
	battle.queue_free()
	await process_frame
	print("Co-op mutator HUD: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _check_vale_calldown_shortcuts(sim: Node, battle: Node) -> void:
	sim.paused = true
	sim.coop_mission.seek_clock(sim, 361.0)
	var buttons: Array = battle.coop_topbar_buttons()
	var shortcuts := [
		{"id": "calldown_harrier_strike", "keycode": KEY_X, "label": "Ctrl+X"},
		{"id": "calldown_flagship_starfall", "keycode": KEY_Z, "label": "Ctrl+Z"},
	]
	for shortcut in shortcuts:
		_check(buttons.any(func(button): return button.id == shortcut.id and button.hotkey == shortcut.label),
			"The top bar shows " + str(shortcut.label) + " for " + str(shortcut.id))
		var event := InputEventKey.new()
		event.keycode = shortcut.keycode
		event.pressed = true
		battle.pending_ability = ""
		battle._unhandled_input(event)
		_check(battle.pending_ability.is_empty(), "The unmodified key does not target a calldown")
		event.ctrl_pressed = true
		battle._unhandled_input(event)
		_check(battle.pending_ability == shortcut.id, str(shortcut.label) + " targets " + str(shortcut.id))
		battle._unhandled_input(event)
		_check(battle.pending_ability.is_empty(), "Pressing the shortcut again cancels targeting")

func _check_stack(sim: Node, battle: Node, minimum: int, maximum: int) -> Array:
	var effects: Array = sim.match_state.get("mutators", [])
	var badges: Array = battle.hud.coop_mutator_badges()
	_check(effects.size() >= minimum and effects.size() <= maximum and badges.size() == effects.size(),
		"Every rolled mutation gets exactly one badge")
	var lower_edge: float = battle.HUD_APM_RECT.position.y
	for i in range(badges.size()):
		var badge: Dictionary = badges[i]
		var rect: Rect2 = badge.rect
		_check(i < effects.size() and badge.effect == effects[i] and not str(badge.effect.detail).is_empty(),
			"Each icon keeps the rolled name and description")
		_check(rect.end.x == battle.HUD_APM_RECT.end.x and rect.end.y < lower_edge,
			"Each additional icon fits above the previous one on the right")
		lower_edge = rect.position.y
	return badges

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
