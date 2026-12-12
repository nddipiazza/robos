extends SceneTree

const Commanders = preload("res://scripts/engine/RTSCoopCommanders.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")
	var coop := root.get_node("RTSCoop")
	sim.startup_complete = true
	var commanders := Commanders.build_lobby_payload(Commanders.default_profile())
	if not coop.start_match("medium", 0, 501, false, commanders):
		printerr("Could not start Marshal Vale co-op.")
		quit(1)
		return
	sim.paused = true
	sim.players[1].crystal = 600
	var worker: Dictionary = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "pioneer").front()
	var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	if battle.icons and not battle.icons.is_ready:
		await battle.icons.icons_ready
	await process_frame

	battle.selected_tags.assign([worker.tag])
	var basic := _find_button(battle, "worker_basic")
	if not basic.is_empty():
		battle._trigger_card_button(basic)
	var armory := _find_button(battle, "build_field_armory")
	_check(not armory.is_empty() and armory.get("blocked") == "", "The Field Armory is buildable from the Pioneer command card")
	var site := Vector2.INF
	for spoke in range(16):
		var offset := Vector2.from_angle(spoke * TAU / 16.0) * 8.0
		var candidate: Vector2 = worker.pos + offset
		if battle.placement_for("field_armory", candidate).ok and sim._has_clear_line_of_walk(worker.pos, candidate, worker.radius):
			site = candidate
			break
	_check(site.is_finite(), "A visible, clear Field Armory site is available")
	if site.is_finite() and not armory.is_empty():
		battle._trigger_card_button(armory)
		_check(battle.pending_ability == "build_field_armory", "The command card opens the Field Armory preview")
		if battle.world_3d:
			battle.world_3d.set_focus(site, 48.0)
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = battle.world_to_screen(site)
			click.pressed = true
			battle._on_mouse_button(click)
		else:
			battle._execute_pending_ability_at(site, false)
		_check(battle.pending_ability.is_empty() and worker.orders.any(func(order): return order.get("structure_type") == "field_armory"),
			"Clicking the preview issues a Field Armory build order")
		sim.step_ticks(48 * sim.TICK_RATE)
		_check(sim.units.values().any(func(unit): return unit.owner == 1 and unit.unit_type == "field_armory" and unit.build_progress == 1.0),
			"The Pioneer completes the Field Armory")

	battle.queue_free()
	await process_frame
	coop.leave()
	print("Co-op Field Armory: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _find_button(battle: Node, ability: String) -> Dictionary:
	for button in battle.get_card_buttons():
		if button.ability_id == ability:
			return button
	return {}

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
