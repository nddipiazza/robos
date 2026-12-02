extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	root.get_node("RTSCommanderAI").configure_from_scenario([])
	_check(sim.start_campaign(Campaign.DEFENSE, "normal").ok, "Campaign fixture loads")
	sim.paused = true
	for worker in sim.units.values():
		if worker.owner == 1 and worker.is_worker:
			sim.issue_command([worker.tag], "stop")
			worker.auto_repair = false
	var bunker: Dictionary = sim.campaign._named(sim, Campaign.DEFENSE_BUNKERS[0])
	var tags: Array = bunker.passengers.map(func(unit): return unit.tag)
	_check(tags.size() == 4, "Campaign bunker begins with four occupants")
	_check(root.get_node("RTSData").get_unit_def("field_bunker").abilities.has("salvage"), "Campaign bunker exposes Salvage")
	var unfinished: Dictionary = sim.spawn_unit("field_bunker", 1, Vector2(100, 100), "", 0.25)
	_check(not sim.issue_command([unfinished.tag], "salvage").ok, "Unfinished bunker cannot salvage")
	var turret: Dictionary = sim.spawn_unit("sentry_turret", 1, Vector2(110, 100))
	_check(not root.get_node("RTSData").get_unit_def("sentry_turret").abilities.has("salvage") and not sim.issue_command([turret.tag], "salvage").ok, "WoL campaign turret has no salvage command")
	var stock: int = sim.players[1].crystal
	_check(sim.issue_command([bunker.tag], "salvage").ok, "Campaign bunker can salvage")
	var finish: int = bunker.salvage_finish
	_check(finish - sim.tick == 3 * sim.TICK_RATE, "Campaign salvage takes three game seconds")
	_check(not sim.issue_command([bunker.tag], "salvage").ok and bunker.salvage_finish == finish, "Repeated command cannot cancel or restart committed salvage")
	var attacker: Dictionary = sim.spawn_unit("rifleman", 2, bunker.pos + Vector2(18, 0))
	attacker.is_immobile = true
	attacker.hold_fire = true
	sim._apply_damage_to_target(attacker, bunker, 5.0, {}, 1.0)
	_check(bunker.salvage_finish == finish and not sim.can_attack(bunker, attacker), "Damage does not cancel campaign salvage and garrison fire is suspended")
	sim.step_ticks(3 * sim.TICK_RATE - 1)
	_check(sim.units.has(bunker.tag) and sim.players[1].crystal == stock, "Salvage does not refund or remove the bunker early")
	sim.step_ticks(1)
	_check(not sim.units.has(bunker.tag) and sim.players[1].crystal == stock + 100, "Campaign salvage returns the full 100-crystal bunker cost")
	_check(tags.all(func(tag): return sim.units.has(tag) and sim.units[tag].owner == 1 and sim.units[tag].hp > 0.0), "All four garrison troops survive salvage")
	var after: int = sim.players[1].crystal
	_check(not sim.issue_command([bunker.tag], "salvage").ok and sim.players[1].crystal == after, "Removed bunker cannot refund twice")
	if DisplayServer.get_name() != "headless":
		await _test_input()
	print("Campaign salvage: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)

func _test_input() -> void:
	var bunker: Dictionary = sim.campaign._named(sim, Campaign.DEFENSE_BUNKERS[1])
	var battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	await process_frame
	for pressed in [true, false]:
		root.push_input(preload("res://scripts/RTSGameInput.gd").from_request({"type": "key", "key": "Space", "pressed": pressed}), true)
	await process_frame
	battle.selected_tags.assign([bunker.tag])
	var buttons: Array = battle.get_card_buttons().filter(func(button): return button.ability_id == "salvage")
	_check(buttons.size() == 1 and buttons[0].hotkey == "V" and buttons[0].blocked.is_empty(), "Completed campaign bunker shows enabled Salvage (V)")
	if not buttons.is_empty():
		_check(buttons[0].def.desc.contains("100%") and buttons[0].def.desc.contains("3 seconds"), "Tooltip describes the campaign refund and timer")
	for pressed in [true, false]:
		root.push_input(preload("res://scripts/RTSGameInput.gd").from_request({"type": "key", "key": "V", "pressed": pressed}), true)
	_check(bunker.has("salvage_finish"), "V starts salvage through the normal input handler")
	buttons = battle.get_card_buttons().filter(func(button): return button.ability_id == "salvage")
	_check(not buttons[0].blocked.is_empty(), "Active salvage shows its non-cancellable countdown")
	battle.queue_free()
	await process_frame

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
