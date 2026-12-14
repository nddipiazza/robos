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
		if prestige == 0:
			_test_bunker(sim, battle, workers[3], "Vale co-op")
		_test_workshop_roster(sim, battle, prestige)

	coop.leave()
	sim.load_scenario_dict({
		"ruleset": preload("res://scripts/engine/RTSLadderRules.gd").ID, "paused": true,
		"map": {"width": 96, "height": 80}, "players": {"1": {"crystal": 600}},
	})
	_test_bunker(sim, battle, sim.spawn_unit("pioneer", 1, Vector2(30, 30)), "Ladder")

	tech.free()
	battle.queue_free()
	await process_frame
	coop.leave()
	print("Vale construction prerequisites and Field Bunker placement: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _test_workshop_roster(sim: Node, battle: Node, prestige: int) -> void:
	var workshop: Dictionary = sim.spawn_unit("workshop", 1, Vector2(35, 384))
	battle.selected_tags.assign([workshop.tag])
	var training: Array = battle.get_card_buttons().filter(func(button): return button.ability_id.begins_with("train_"))
	training = training.map(func(button): return button.ability_id)
	_check(training == ["train_howitzer", "train_rail_skimmer"], "Vale P%d Workshop offers only Howitzers and Rail Skimmers" % prestige)
	sim.players[1].crystal = 1000
	sim.players[1].aether = 1000
	for command in ["train_sentinel_mine", "train_cinder_runner"]:
		_check(not sim.issue_command([workshop.tag], command).ok, "Vale P%d Workshop rejects %s" % [prestige, command])
	for command in ["train_howitzer", "train_rail_skimmer"]:
		_check(sim.issue_command([workshop.tag], command).ok, "Vale P%d Workshop accepts %s" % [prestige, command])
	_check(workshop.production_queue.map(func(job): return job.unit_type) == ["howitzer", "rail_skimmer"],
		"Vale P%d Workshop queues both permitted vehicles" % prestige)

func _test_bunker(sim: Node, battle: Node, worker: Dictionary, mode: String) -> void:
	battle.selected_tags.assign([worker.tag])
	battle._close_worker_build_page()
	var site := _find_site(sim, battle, worker, "field_bunker")
	_check(site.is_finite(), mode + " has a valid Field Bunker site")
	if not site.is_finite():
		return
	_check(not sim.issue_command([worker.tag], "build_field_bunker", site).ok, mode + " Field Bunker requires a Muster Hall")
	sim.spawn_unit("muster_hall", int(worker.owner), Vector2(15, 15))

	battle._trigger_card_button(_button(battle, "worker_basic"))
	var button := _button(battle, "build_field_bunker")
	_check(not button.is_empty() and button.get("blocked", "").is_empty(), mode + " command card offers the Field Bunker")
	if button.is_empty():
		return
	battle._trigger_card_button(button)
	_check(battle.pending_ability == "build_field_bunker", mode + " opens Field Bunker placement")
	if battle.world_3d:
		battle.world_3d.set_focus(site, 48.0)
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = battle.world_to_screen(site)
		battle._on_mouse_button(click)
	else:
		battle._execute_pending_ability_at(site, false)
	var accepted: bool = worker.orders.any(func(order): return order.get("structure_type") == "field_bunker")
	_check(accepted and battle.pending_ability.is_empty(), mode + " accepts a click on the Field Bunker preview")
	if accepted:
		sim.step_ticks(48 * sim.TICK_RATE)
		var finished: bool = sim.units.values().any(func(unit):
			return unit.unit_type == "field_bunker" and unit.pos.distance_to(site) < 0.1 and unit.owner == worker.owner and unit.build_progress == 1.0
		)
		_check(finished, mode + " Pioneer completes the Field Bunker")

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
