extends SceneTree

const SITE := Vector2(34, 30)
const SECOND_SITE := Vector2(38, 44)
const MOVE_TO := Vector2(60, 30)
const ATTACK_TO := Vector2(60, 44)
var sim: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	root.get_node("RTSCommanderAI").configure_from_scenario([])
	_test_automatic_queue()
	_test_construction_movement()
	_test_worker_tasks()
	_test_gather_after_build()
	_test_mixed_selection()
	_test_cancel_active()
	_test_cancel_pending()
	_test_replace_pending()
	_test_pending_build_payment()
	await _test_group_placement()
	if DisplayServer.get_name() != "headless":
		await _test_cancel_input()
	print("Builder command queue: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)

func _fixture(start: bool = true, ladder: bool = false) -> Dictionary:
	if ladder:
		sim.load_scenario_dict({"ruleset": preload("res://scripts/engine/RTSLadderRules.gd").ID, "paused": true, "map": {"width": 96, "height": 80}})
		sim.players[1].crystal = 2000
	else:
		sim.reset_state(42, 96, 80)
	sim.paused = true
	var worker: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(30, 30))
	if start:
		_check(sim.issue_command([worker.tag], "build_silo", SITE).ok, "Pioneer accepts construction")
		sim.step_ticks(2)
		_check(worker.orders.size() == 1 and worker.orders[0].get("structure_tag", 0) != 0, "Foundation is actively being constructed")
	return worker

func _test_automatic_queue() -> void:
	var worker := _fixture()
	var site: Dictionary = sim.units[worker.orders[0].structure_tag]
	var progress: float = site.build_progress
	_check(sim.issue_command([worker.tag], "build_silo", SECOND_SITE, 0, "", true).ok, "Another building queues normally")
	_check(sim.issue_command([worker.tag], "move", MOVE_TO, 0, "", true).ok, "Shift-Move appends to the queue")
	_check(worker.orders.map(func(order): return order.type) == ["build", "build", "move"], "Explicit queue commands append behind construction")
	_check(not sim.issue_command([worker.tag], "repair", MOVE_TO).ok and worker.orders.size() == 3, "A rejected command preserves the queue")
	_check(sim.issue_command([worker.tag], "move", MOVE_TO).ok, "Move accepted without Shift")
	_check(worker.orders.map(func(order): return order.type) == ["build", "move"], "A regular Move replaces all waiting orders")
	_check(sim.issue_command([worker.tag], "attack_move", ATTACK_TO).ok, "Attack-move accepted without Shift")
	_check(worker.orders.map(func(order): return order.type) == ["build", "attack_move"], "Attack-move replaces the previous destination")
	_check(sim.construction_builder(site).get("tag") == worker.tag, "Pioneer remains assigned to the foundation")
	sim.step_ticks(sim.TICK_RATE)
	_check(site.build_progress > progress and worker.orders[0].type == "build", "Construction continues after both movement commands")
	sim.step_ticks(40 * sim.TICK_RATE)
	_check(site.build_progress == 1.0 and _site(SECOND_SITE).is_empty(), "Only the active building finishes")
	_check(worker.orders.is_empty() and worker.pos.distance_to(ATTACK_TO) < 2.0, "The latest order executes once construction finishes")
	_check(sim.issue_command([worker.tag], "move", MOVE_TO).ok and worker.orders.size() == 1, "Idle Pioneer keeps normal immediate movement")

func _test_construction_movement() -> void:
	var first := _construction_trace(42)
	_check(first == _construction_trace(42), "A seed reproduces the builder's work movements")
	_check(first != _construction_trace(501), "A different seed changes when or where the builder moves")
	_check(first.any(func(point): return Vector2(point.x, point.z).distance_to(SITE) < 1.0 and point.y > 1.0),
		"A working Pioneer flies over the foundation on the way to another work spot")
	var constrained_landings: Array[bool] = []
	_construction_trace(42, true, "silo", constrained_landings)
	_check(constrained_landings.has(true), "A blocked far side still allows roof work (%s)" % [constrained_landings])
	var landings: Array[bool] = []
	for seed in range(40, 56):
		_construction_trace(seed, false, "silo", landings)
	var roof_count := landings.count(true)
	_check(roof_count > landings.size() / 4.0 and roof_count < landings.size() * 0.75,
		"Across seeds, the builder lands on both the roof and the ground (%d of %d on the roof)" % [roof_count, landings.size()])
	var extractor := _construction_trace(42, false, "aether_tap")
	_check(extractor.any(func(point): return Vector2(point.x, point.z).distance_to(SITE) < 1.0 and point.y > 1.0),
		"A Pioneer can hop across an extractor and the vent underneath it")

func _construction_trace(seed: int, constrained: bool = false, structure_type: String = "silo", landings: Array[bool] = []) -> Array[Vector3]:
	var map := {"width": 96, "height": 80}
	if constrained:
		map["obstacles"] = [
			{"x": 27, "y": 25, "w": 13, "h": 3.1},
			{"x": 27, "y": 31.9, "w": 13, "h": 3.1},
			{"x": 37, "y": 28.1, "w": 5, "h": 3.8},
		]
	sim.load_scenario_dict({"seed": seed, "paused": true, "map": map})
	if structure_type == "aether_tap":
		sim.spawn_resource("aether_vent", SITE)
	var worker: Dictionary = sim.spawn_unit("pioneer", 1, SITE - Vector2(4, 0))
	if not _check(sim.issue_command([worker.tag], "build_" + structure_type, SITE).ok, "The worker accepts the movement test's build site"):
		return []
	sim.step_ticks(2)
	var site: Dictionary = sim.units.get(worker.orders[0].get("structure_tag", 0), {}) if not worker.orders.is_empty() else {}
	if not _check(not site.is_empty(), "The movement test's foundation was placed"):
		return []
	var positions: Array[Vector3] = [Vector3(worker.pos.x, 0.0, worker.pos.y)]
	var clearance: float = worker.radius + site.radius
	var build_ticks := ceili(site.build_total_time * sim.TICK_RATE)
	var shift_inside_reach := true
	for _tick in range(build_ticks - 2):
		var was_hopping: bool = worker.has("construction_hop")
		sim.step_ticks(1)
		var radius: float = worker.pos.distance_to(SITE)
		var height: float = sim.unit_visual_elevation(worker) - sim.get_elevation_at(worker.pos)
		var on_roof: bool = worker.has("construction_roof_tag")
		if was_hopping and not worker.has("construction_hop"):
			landings.append(on_roof)
		shift_inside_reach = shift_inside_reach and radius <= clearance + sim.CONSTRUCTION_WORK_REACH \
			and (radius >= clearance - 0.01 or height > 0.0) and worker.flight_height == 0.0
		if on_roof and not worker.has("construction_hop"):
			shift_inside_reach = shift_inside_reach and radius < site.radius and is_equal_approx(height, sim.construction_roof_height(site))
		positions.append(Vector3(worker.pos.x, height, worker.pos.y))
	_check(shift_inside_reach, "The worker stays within build reach and stands at roof height while working on top")
	_check(site.build_progress < 1.0, "The building does not finish early while the worker moves")
	sim.step_ticks(1)
	_check(site.build_progress == 1.0, "The builder finishes on time whether or not there is space to move")
	sim.step_ticks(2 * sim.TICK_RATE)
	var harvest_started: bool = structure_type == "aether_tap" and worker.get("gas_extracting", false)
	_check(not worker.has("construction_roof_tag") and not worker.has("construction_hop")
		and (harvest_started or not sim._is_point_blocked_by_static(worker.pos, worker.radius)),
		"The worker leaves the roof after finishing %s at seed %d" % [structure_type, seed])
	return positions

func _test_mixed_selection() -> void:
	var worker := _fixture()
	var soldier: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(28, 34))
	sim.issue_command([soldier.tag], "move", Vector2(20, 34))
	_check(sim.issue_command([worker.tag, soldier.tag], "move", MOVE_TO).accepted == 2, "Mixed selection accepts movement for both units")
	_check(worker.orders.size() == 2 and worker.orders[0].type == "build", "Builder queues the group's move")
	_check(soldier.orders.size() == 1 and soldier.orders[0].target_pos == MOVE_TO, "Soldier replaces its old move immediately")

func _test_worker_tasks() -> void:
	for task in ["harvest", "gas", "fill_gas", "return_cargo", "repair", "follow", "patrol", "stop", "hold_position", "attack", "attack_target", "force_attack", "build_silo", "resume_construction", "enter_rampart"]:
		var worker := _fixture(true, task == "enter_rampart")
		var site: Dictionary = sim.units[worker.orders[0].structure_tag]
		var crystal: Dictionary = sim.spawn_resource("crystal_field", Vector2(46, 42))
		var vent: Dictionary = sim.spawn_resource("aether_vent", Vector2(54, 44))
		var tap: Dictionary = sim.spawn_unit("aether_tap", 1, vent.pos)
		var hub: Dictionary = sim.spawn_unit("colony_hub", 1, Vector2(18, 24))
		var ally: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(28, 40))
		var damaged: Dictionary = sim.spawn_unit("silo", 1, Vector2(54, 20))
		damaged.hp -= 10
		var enemy: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(40, 30))
		enemy.hold_fire = true
		enemy.is_immobile = true
		var transport: Dictionary = sim.spawn_unit("rampart_transport", 1, Vector2(60, 48))
		var unfinished: Dictionary = sim.spawn_unit("silo", 1, Vector2(54, 60), "", 0.3)
		worker.cargo_type = "crystal"
		worker.cargo_amount = 5
		sim.step_ticks(1)
		var command: String = task
		var point := MOVE_TO
		var target := 0
		var expected: String = task
		match task:
			"harvest":
				point = crystal.pos
				target = crystal.tag
			"gas", "fill_gas":
				command = "harvest" if task == "gas" else "fill_gas"
				point = tap.pos
				target = tap.tag
				expected = "harvest"
			"return_cargo": target = hub.tag
			"repair": target = damaged.tag
			"follow": target = ally.tag
			"attack", "attack_target":
				target = enemy.tag
				expected = "attack_target"
			"force_attack": target = ally.tag
			"build_silo":
				point = SECOND_SITE
				expected = "build"
			"resume_construction":
				point = unfinished.pos
				target = unfinished.tag
				expected = "build"
			"enter_rampart": target = transport.tag
		sim.issue_command([worker.tag], "move", MOVE_TO, 0, "", true)
		_check(sim.issue_command([worker.tag], command, point, target).ok, "Task is accepted without Shift: " + task)
		_check(worker.orders.size() == 2 and worker.orders[0].get("structure_tag", 0) == site.tag and worker.orders[1].type == expected,
			"Task replaces the waiting move and runs after construction: " + task)
		var progress: float = site.build_progress
		sim.step_ticks(sim.TICK_RATE)
		_check(site.build_progress > progress and sim.construction_builder(site).get("tag") == worker.tag, "Task leaves construction running: " + task)

func _test_gather_after_build() -> void:
	for gas in [false, true]:
		var worker := _fixture()
		var site: Dictionary = sim.units[worker.orders[0].structure_tag]
		sim.spawn_unit("colony_hub", 1, Vector2(18, 24))
		var deposit: Dictionary = sim.spawn_resource("aether_vent" if gas else "crystal_field", Vector2(46, 42))
		var target: Dictionary = sim.spawn_unit("aether_tap", 1, deposit.pos) if gas else deposit
		_check(sim.issue_command([worker.tag], "harvest", target.pos, target.tag).ok, "Gather order queues after construction")
		sim.step_ticks(100 * sim.TICK_RATE)
		_check(site.build_progress == 1.0 and sim.players[1]["aether_collected" if gas else "crystal_collected"] > 0, "Pioneer finishes building, then gathers and delivers " + ("aether" if gas else "crystal"))

func _test_cancel_active() -> void:
	var worker := _fixture()
	var site: Dictionary = sim.units[worker.orders[0].structure_tag]
	for _tick in range(sim.CONSTRUCTION_SHIFT_MAX_TICKS + 1):
		if worker.has("construction_hop"):
			break
		sim.step_ticks(1)
	sim.step_ticks(12)
	_check(worker.has("construction_hop"), "Cancel is tested while the builder is in the air")
	sim.issue_command([worker.tag], "build_silo", SECOND_SITE, 0, "", true)
	sim.issue_command([worker.tag], "move", MOVE_TO, 0, "", true)
	var tail: Array = worker.orders.slice(1).duplicate(true)
	var crystal: int = sim.players[1].crystal
	var coop := root.get_node("RTSCoop")
	_check(coop._apply_order(1, [worker.tag], "cancel_construction", Vector2.ZERO, 0, "", false).ok,
		"Selected worker can explicitly cancel its building through the co-op command path")
	_check(not sim.units.has(site.tag) and worker.orders == tail, "Cancel removes only the active construction, preserving later buildings and movement")
	_check(sim.players[1].crystal == crystal + 75, "Explicit cancellation refunds 75 percent once")
	sim.step_ticks(120 * sim.TICK_RATE)
	_check(_site(SECOND_SITE).get("build_progress", 0) == 1.0 and worker.pos.distance_to(MOVE_TO) < 2.0, "Later queued construction and movement still finish after cancellation")
	_check(not sim.issue_command([worker.tag], "cancel_construction").ok, "Idle worker cannot cancel a finished building or get another refund")
	worker = _fixture()
	site = sim.units[worker.orders[0].structure_tag]
	sim.issue_command([worker.tag], "move", MOVE_TO)
	_check(sim.issue_command([site.tag], "cancel_construction").ok, "Foundation's existing Cancel still works")
	_check(worker.orders.size() == 1 and worker.orders[0].type == "move", "Cancelling the foundation immediately releases its builder to the queued move")

func _test_cancel_pending() -> void:
	var worker := _fixture(false)
	var crystal: int = sim.players[1].crystal
	sim.issue_command([worker.tag], "build_silo", Vector2(75, 60))
	sim.issue_command([worker.tag], "move", MOVE_TO, 0, "", true)
	_check(worker.orders.map(func(order): return order.type) == ["build", "move"],
		"Shift-queued movement waits for a not-yet-started building")
	_check(sim.players[1].crystal == crystal - 100, "The unstarted building has already been paid for")
	_check(sim.issue_command([worker.tag], "cancel_construction").ok and sim.players[1].crystal == crystal, "Cancelling an unstarted building refunds all of its cost")
	_check(worker.orders.size() == 1 and worker.orders[0].type == "move", "Pending-site cancellation retains the queued destination")

func _test_replace_pending() -> void:
	var worker := _fixture(false)
	var distant_site := Vector2(75, 60)
	var crystal: int = sim.players[1].crystal
	_check(sim.issue_command([worker.tag], "build_silo", distant_site, 0, "", true).ok, "The Pioneer accepts a queued foundation")
	sim.step_ticks(8)
	_check(worker.orders.size() == 1 and worker.orders[0].get("structure_tag", 0) == 0, "The Pioneer is still on the way to the foundation")
	_check(sim.issue_command([worker.tag], "move", MOVE_TO).ok and worker.orders.size() == 1 and worker.orders[0].type == "move",
		"A normal move replaces construction before the foundation starts")
	sim.step_ticks(10 * sim.TICK_RATE)
	_check(_site(distant_site).is_empty() and sim.players[1].crystal == crystal, "Replacing a pending build leaves no foundation and costs nothing")
	_check(worker.orders.is_empty() and worker.pos.distance_to(MOVE_TO) < 2.0, "The Pioneer reaches the new destination")

func _test_pending_build_payment() -> void:
	var worker := _fixture(false)
	var distant_hub := Vector2(65, 57)
	var hall: Dictionary = sim.spawn_unit("muster_hall", 1, Vector2(12, 20))
	sim.spawn_unit("colony_hub", 1, Vector2(18, 44))
	sim.players[1].crystal = 450
	_check(sim.issue_command([worker.tag], "build_colony_hub", distant_hub).ok and sim.players[1].crystal == 50,
		"Accepting the expansion charges crystal before the Pioneer walks")
	_check(sim.issue_command([hall.tag], "train_rifleman").ok and sim.players[1].crystal == 0,
		"Training can spend the remaining crystal")
	_check(not sim.issue_command([hall.tag], "train_rifleman").ok, "Training cannot spend the expansion payment")
	sim.step_ticks(36 * sim.TICK_RATE)
	_check(not _site(distant_hub, "colony_hub").is_empty() and sim.players[1].crystal == 0,
		"The expansion starts even when nothing remains in the bank")

	worker = _fixture(false)
	var stock: Dictionary = sim.players[1]
	stock.crystal = 150
	stock.aether = 100
	sim.spawn_unit("muster_hall", 1, Vector2(12, 20))
	var workshop_site := Vector2(65, 57)
	_check(sim.issue_command([worker.tag], "build", workshop_site, 0, "workshop").ok
		and stock.crystal == 0 and stock.aether == 0, "A generic build order pays both resources immediately")
	_check(not sim.issue_command([worker.tag], "build_colony_hub", SECOND_SITE).ok
		and worker.orders.size() == 1 and worker.orders[0].target_pos == workshop_site
		and stock.crystal == 0 and stock.aether == 0, "Rejected replacement keeps the existing payment and order")
	_check(sim.issue_command([worker.tag], "build_workshop", SECOND_SITE).ok
		and stock.crystal == 0 and stock.aether == 0, "An affordable replacement can use the refunded payment")
	_check(sim.issue_command([worker.tag], "cancel_queued_build", SECOND_SITE, 0, "workshop").ok
		and stock.crystal == 150 and stock.aether == 100, "Removing the paid placement refunds both resources")
	_check(not sim.issue_command([worker.tag], "cancel_queued_build", SECOND_SITE, 0, "workshop").ok
		and stock.crystal == 150 and stock.aether == 100, "Repeating the cancellation cannot refund it twice")
	_check(sim.issue_command([worker.tag], "build_workshop", SECOND_SITE).ok, "Worker can reserve a new Workshop")
	sim._remove_destroyed_unit(worker)
	_check(stock.crystal == 150 and stock.aether == 100, "Losing the worker refunds an unstarted Workshop")

func _test_group_placement() -> void:
	sim.reset_state(42, 96, 80)
	sim.paused = true
	sim.players[1].crystal = 1000
	var workers: Array[Dictionary] = []
	for index in range(5):
		var start := Vector2(33 - index * 3, 28)
		var worker: Dictionary = sim.spawn_unit("pioneer", 1, start)
		sim.issue_command([worker.tag], "move", start + Vector2(0, 6))
		workers.append(worker)
	sim.step_ticks(1)
	var battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	if battle.icons and not battle.icons.is_ready:
		await battle.icons.icons_ready
	if battle.world_3d:
		battle.world_3d.set_focus(Vector2(38, 28), 50.0)
	await process_frame
	battle.selected_tags.assign(workers.map(func(worker): return worker.tag))
	battle.pending_ability = "build_silo"
	var sites := [Vector2(38, 22), Vector2(45, 22), Vector2(51, 26), Vector2(38, 30), Vector2(45, 30)]
	_send_input({"type": "key", "key": "Alt"})
	for site in sites:
		_place_building(battle, site, true, false)
	_send_input({"type": "key", "key": "Alt", "pressed": false})
	_check(battle.pending_ability.is_empty(), "Releasing Alt exits repeated build placement")
	var assigned_sites: Array[Vector2] = []
	for worker in workers:
		var types: Array = worker.orders.map(func(order): return order.type)
		_check(types == ["move", "build"], "Each Pioneer gets one site behind its current task")
		if types == ["move", "build"]:
			assigned_sites.append(worker.orders[1].target_pos)
	for site in sites:
		_check(assigned_sites.any(func(assigned): return assigned.distance_to(site) < 0.1), "Each Alt-click is assigned once")

	battle.pending_ability = "build_silo"
	_send_input({"type": "key", "key": "Shift"})
	_place_building(battle, Vector2(51, 34), false, true)
	_send_input({"type": "key", "key": "Shift", "pressed": false})
	_check(workers.filter(func(worker): return worker.orders.size() == 3).size() == 1,
		"A sixth site queues behind one of the already assigned workers")
	sim.step_ticks(12 * sim.TICK_RATE)
	for entry in assigned_sites:
		var progress: float = _site(entry).get("build_progress", 0.0)
		_check(progress > 0.0 and progress < 1.0, "All five assigned sites build in parallel")
	battle.queue_free()
	await process_frame

func _place_building(battle: Node, site: Vector2, alt: bool, shift: bool) -> void:
	var screen: Vector2 = battle.world_to_screen(site)
	for pressed in [true, false]:
		_send_input({"type": "mouse_button", "button": MOUSE_BUTTON_LEFT, "x": screen.x, "y": screen.y,
			"pressed": pressed, "alt": alt, "shift": shift})

func _test_cancel_input() -> void:
	var worker := _fixture()
	var mineral: Dictionary = sim.spawn_resource("crystal_field", Vector2(42, 38))
	var battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	await process_frame
	battle.selected_tags.assign([worker.tag])
	battle._center_selection()
	await process_frame
	for key in ["M", "A"]:
		_send_input({"type": "key", "key": key})
		_send_input({"type": "key", "key": key, "pressed": false})
		var target: Vector2 = battle.world_to_screen(Vector2(42, 38))
		for pressed in [true, false]:
			_send_input({"type": "mouse_button", "button": MOUSE_BUTTON_LEFT, "x": target.x, "y": target.y, "pressed": pressed})
	_check(worker.orders.map(func(order): return order.type) == ["build", "attack_move"], "A + left click replaces the deferred Move behind construction")
	var mineral_screen: Vector2 = battle.world_to_screen(mineral.pos)
	for pressed in [true, false]:
		_send_input({"type": "mouse_button", "button": MOUSE_BUTTON_RIGHT, "x": mineral_screen.x, "y": mineral_screen.y, "pressed": pressed})
	_check(worker.orders.map(func(order): return order.type) == ["build", "harvest"] and worker.orders.back().target_tag == mineral.tag,
		"Right-clicking a mineral patch replaces the deferred Attack-Move")
	var orders_before_cancel: Array = worker.orders.duplicate(true)
	var placement_cancels := [
		{"button": MOUSE_BUTTON_LEFT, "screen": mineral_screen, "shift": false, "label": "Invalid placement"},
		{"button": MOUSE_BUTTON_RIGHT, "screen": mineral_screen, "shift": true, "label": "Shift-right click during repeated placement"},
		{"button": MOUSE_BUTTON_RIGHT, "screen": battle.MINIMAP.get_center(), "shift": false, "label": "Minimap right click"},
		{"button": MOUSE_BUTTON_LEFT, "screen": battle.MINIMAP.get_center(), "shift": false, "label": "Minimap left click"},
		{"button": MOUSE_BUTTON_LEFT, "screen": battle.IDLE_BTN.get_center(), "shift": false, "label": "Idle worker button click"},
	]
	for click in placement_cancels:
		battle.pending_ability = "build_silo"
		battle._worker_build_page = "basic"
		battle._repeating_target = click.shift
		var focus_before: Vector2 = battle.world_3d.get_focus()
		for pressed in [true, false]:
			_send_input({"type": "mouse_button", "button": click.button, "x": click.screen.x, "y": click.screen.y,
				"pressed": pressed, "shift": click.shift})
		_check(battle.pending_ability.is_empty() and battle._worker_build_page.is_empty() and not battle._repeating_target
			and worker.orders == orders_before_cancel and battle.selected_tags == [worker.tag]
			and battle.world_3d.get_focus().is_equal_approx(focus_before),
			str(click.label) + " only cancels placement")
	var buttons: Array = battle.get_card_buttons().filter(func(button): return button.ability_id == "cancel_construction")
	_check(buttons.size() == 1 and buttons[0].hotkey == "Esc" and buttons[0].blocked.is_empty(), "Building Pioneer has an enabled Cancel Construction (Esc) command-card button")
	var old_grid: bool = battle.match_menu.grid_hotkeys
	battle.match_menu.grid_hotkeys = true
	var grid_buttons: Array = battle.get_card_buttons().filter(func(button): return button.ability_id == "cancel_construction")
	_check(grid_buttons.size() == 1 and grid_buttons[0].hotkey == "Esc", "Grid layout also keeps construction cancellation on Escape")
	battle.match_menu.grid_hotkeys = old_grid
	var site_tag: int = worker.orders[0].structure_tag
	if not buttons.is_empty():
		var point: Vector2 = buttons[0].rect.get_center()
		for pressed in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.position = point
			event.global_position = point
			event.pressed = pressed
			root.push_input(event, true)
	_check(not sim.units.has(site_tag) and worker.orders.map(func(order): return order.type) == ["harvest"], "Clicking Cancel leaves the latest order ready to run")
	worker = _fixture()
	battle.selected_tags.assign([worker.tag])
	site_tag = worker.orders[0].structure_tag
	_send_input({"type": "key", "key": "X"})
	_send_input({"type": "key", "key": "X", "pressed": false})
	_check(sim.units.has(site_tag) and worker.orders[0].type == "build", "X does not cancel construction")
	_send_input({"type": "key", "key": "M"})
	_send_input({"type": "key", "key": "M", "pressed": false})
	_send_input({"type": "key", "key": "Escape"})
	_send_input({"type": "key", "key": "Escape", "pressed": false})
	_check(battle.pending_ability.is_empty() and sim.units.has(site_tag), "Escape first closes targeting without cancelling the building")
	_send_input({"type": "key", "key": "Escape"})
	_send_input({"type": "key", "key": "Escape", "pressed": false})
	_check(not sim.units.has(site_tag) and worker.orders.is_empty(), "Escape explicitly cancels the selected Pioneer's active construction")
	worker = _fixture()
	site_tag = worker.orders[0].structure_tag
	battle.selected_tags.assign([site_tag])
	buttons = battle.get_card_buttons()
	_check(buttons.size() == 1 and buttons[0].hotkey == "Esc", "Foundation's Cancel button also uses Escape")
	_send_input({"type": "key", "key": "X"})
	_send_input({"type": "key", "key": "X", "pressed": false})
	_check(sim.units.has(site_tag), "X does not cancel a selected foundation")
	_send_input({"type": "key", "key": "Escape"})
	_send_input({"type": "key", "key": "Escape", "pressed": false})
	_check(not sim.units.has(site_tag), "Escape cancels a selected foundation")
	if not battle.icons.is_ready:
		await battle.icons.icons_ready
	battle.queue_free()
	await process_frame

func _send_input(request: Dictionary) -> void:
	root.push_input(preload("res://scripts/RTSGameInput.gd").from_request(request), true)

func _site(point: Vector2, structure_type: String = "silo") -> Dictionary:
	for unit in sim.units.values():
		if unit.unit_type == structure_type and unit.pos == point:
			return unit
	return {}

func _check(ok: bool, message: String) -> bool:
	if not ok:
		failures.append(message)
	return ok
