extends SceneTree

var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")
	var coop := root.get_node("RTSCoop")
	sim.startup_complete = true
	var battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	var tech = load("res://scripts/RTSHud.gd").new()
	tech.main = battle

	for prestige in [0, 3]:
		var commanders := {"1": {"commander_id": "marshal_vale", "prestige": prestige}, "2": {"commander_id": "hierarch_neral"}}
		if not coop.start_match("medium", 0, 501, false, commanders):
			failures.append("Cannot start Vale P%d." % prestige)
			break
		sim.paused = true
		sim.players[1].crystal = 1000
		sim.players[1].aether = 1000
		var workers: Array = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "pioneer")
		var bypass: bool = prestige == 3
		battle.selected_tags.assign([workers[0].tag])
		battle._close_worker_build_page()
		var advanced := _button(battle, "worker_advanced")
		_check(not advanced.is_empty() and advanced.get("blocked", "").is_empty() == bypass, "P%d Advanced Build availability" % prestige)
		if not bypass:
			battle._worker_build_page = "advanced"

		var buildings := ["airframe_hangar", "workshop", "vehicle_armory"]
		var tech_rows: Array = tech.technology_state().rows
		for i in range(buildings.size()):
			var type: String = buildings[i]
			if type != "vehicle_armory":
				var rows := tech_rows.filter(func(row): return row.section == "Construction" and row.id == type)
				_check(rows.size() == 1 and rows[0].state == ("Available" if bypass else "Locked"), "P%d tech tree for %s" % [prestige, type])
			_test_build(sim, battle, workers[i], type, bypass)

	tech.free()
	battle.queue_free()
	await process_frame
	coop.leave()
	print("Vale construction prerequisites: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _test_build(sim: Node, battle: Node, worker: Dictionary, type: String, bypass: bool) -> void:
	battle.selected_tags.assign([worker.tag])
	if bypass:
		var advanced := _button(battle, "worker_advanced")
		if not advanced.is_empty():
			battle._trigger_card_button(advanced)
	var command := "build_" + type
	var button := _button(battle, command)
	_check(not button.is_empty() and button.get("blocked", "").is_empty() == bypass, "Command card prerequisite for " + type)
	var site := _find_site(sim, battle, worker, type)
	_check(site.is_finite(), "A valid site for " + type)
	if button.is_empty() or not site.is_finite():
		return
	if not bypass:
		_check(not sim.issue_command([worker.tag], command, site).ok, "P0 build order is rejected for " + type)
		return

	battle._trigger_card_button(button)
	_check(battle.pending_ability == command, "P3 opens placement for " + type)
	battle._execute_pending_ability_at(site, false)
	for _tick in range(6 * sim.TICK_RATE):
		if sim.units.values().any(func(unit): return unit.owner == 1 and unit.unit_type == type):
			return
		sim.step_ticks(1)
	_check(false, "P3 Pioneer starts construction on " + type)

func _find_site(sim: Node, battle: Node, worker: Dictionary, type: String) -> Vector2:
	for distance in [8.0, 12.0, 16.0]:
		for spoke in range(16):
			var point: Vector2 = worker.pos + Vector2.from_angle(spoke * TAU / 16.0) * distance
			if battle.placement_for(type, point).ok and sim._has_clear_line_of_walk(worker.pos, point, worker.radius):
				return point
	return Vector2.INF

func _button(battle: Node, id: String) -> Dictionary:
	for button in battle.get_card_buttons():
		if button.ability_id == id:
			return button
	return {}

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		printerr("FAIL: ", message)
