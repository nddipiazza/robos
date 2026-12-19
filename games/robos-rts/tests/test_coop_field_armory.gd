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
		_test_sentry_turret(sim, site)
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
		_test_research_modules(sim, battle, site)

	battle.queue_free()
	await process_frame
	coop.leave()
	_test_brood_carapace_times(sim, coop)
	print("Co-op Field Armory: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _test_sentry_turret(sim: Node, site: Vector2) -> void:
	var turret: Dictionary = sim.spawn_unit("sentry_turret", 1, site)
	var ground: Dictionary = sim.spawn_unit("rifleman", 3, site + Vector2(5, 0))
	var aircraft: Dictionary = sim.spawn_unit("kestrel_interceptor", 3, site + Vector2(8, 0))
	ground.hold_fire = true
	aircraft.hold_fire = true
	sim._rebuild_spatial_grid()
	sim._refresh_vision()
	_check(not sim.can_attack(turret, ground) and not sim.issue_command([turret.tag], "attack_target", ground.pos, ground.tag).ok,
		"Vale's turret rejects a ground target in range")
	_check(sim.can_attack(turret, aircraft), "Vale's turret can target aircraft")
	_check(sim._find_best_attack_target(turret, true).get("tag") == aircraft.tag,
		"Vale's turret automatically selects the aircraft over the closer ground unit")
	sim.step_ticks(2 * sim.TICK_RATE)
	_check(turret.damage_dealt > 0.0 and aircraft.hp < aircraft.max_hp, "Vale's turret missiles damage the aircraft")
	_check(ground.hp == ground.max_hp, "Vale's turret leaves the ground unit unhurt")
	for unit in [turret, ground, aircraft]:
		unit.hp = 0.0
		sim._remove_destroyed_unit(unit)
	sim.step_ticks(1)

func _test_research_modules(sim: Node, battle: Node, base: Vector2) -> void:
	_check(not sim.players[1].surge_efficiency, "Efficient Surge must be researched in a new co-op match")
	sim.players[1].crystal = 2000
	sim.players[1].aether = 2000
	var modules: Array[Dictionary] = []
	var abilities := ["research_surge_efficiency", "research_infernal_catalyst", "research_harrier_cloaking"]
	for i in range(abilities.size()):
		var type: String = ["muster_hall", "workshop", "airframe_hangar"][i]
		var ability: String = abilities[i]
		var producer := _spawn_with_room_for_module(sim, type, base)
		if producer.is_empty():
			_check(false, "Fixture has a clear pad for the " + type)
			return
		battle.selected_tags.assign([producer.tag])
		if type == "airframe_hangar":
			var harrier := _find_button(battle, "train_night_harrier")
			_check(not harrier.is_empty() and harrier.get("blocked") == "Requires an attached Research Module.",
				"Night Harrier training requires a Research Module on the Hangar")
		var attach := _find_button(battle, "attach_research_module")
		_check(not attach.is_empty() and attach.get("blocked") == "", "The building offers its Research Module")
		if type == "airframe_hangar":
			_open_hangar_module_with_hotkey(battle)
		elif not attach.is_empty():
			battle._trigger_card_button(attach)
		var module: Dictionary = sim.production_attachment(producer, false)
		if module.is_empty():
			_check(false, "The building starts its attached Research Module")
			return
		modules.append(module)
		sim.step_ticks(ceili(float(module.build_total_time) * sim.TICK_RATE) + 1)
		_check(_find_button(battle, ability).is_empty() and not sim.issue_command([producer.tag], ability).ok,
			"The production building cannot initiate the module upgrade")
		if type == "workshop":
			_check(_find_button(battle, "research_weapons").is_empty() and not sim.issue_command([producer.tag], "research_weapons").ok,
				"Global weapons research does not belong to the Workshop")
		battle.selected_tags.assign([module.tag])
		if type == "airframe_hangar":
			var rotors := _find_button(battle, "research_harrier_rotors")
			_check(not rotors.is_empty() and rotors.blocked.is_empty(), "The Hangar's Research Module also offers Hyperflight Rotors")
		var research := _find_button(battle, ability)
		_check(not research.is_empty() and research.get("blocked") == "", "The attached module offers " + ability)
		if not research.is_empty():
			battle._trigger_card_button(research)
		_check(module.production_queue.size() == 1 and producer.production_queue.is_empty(),
			"%s queues on the selected module independently of the production building" % ability)
		_check(_find_button(battle, ability).get("blocked") == "Research already queued.",
			"%s remains visible while queued" % ability)
		if type == "airframe_hangar":
			battle.selected_tags.assign([producer.tag])
			var train := _find_button(battle, "train_night_harrier")
			_check(not train.is_empty() and train.get("blocked") == "", "The finished module enables Night Harrier training")
			if not train.is_empty():
				battle._trigger_card_button(train)
			_check(producer.production_queue.any(func(job): return job.get("unit_type") == "night_harrier"),
				"The command card queues a Night Harrier at the Hangar")
	_check(not sim.issue_command([modules[0].tag], abilities[1]).ok, "The Hall's module cannot run Workshop research")
	var armory: Dictionary = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "field_armory").front()
	battle.selected_tags.assign([armory.tag])
	for ability in ["research_infantry_weapons", "research_infantry_armor"]:
		_check(not _find_button(battle, ability).is_empty(), "The Field Armory offers " + ability)
	for ability in ["research_weapons", "research_armor", "research_vehicle_weapons", "research_vehicle_plating", "research_ship_weapons"]:
		_check(_find_button(battle, ability).is_empty() and not sim.issue_command([armory.tag], ability).ok,
			"The Field Armory cannot start " + ability)
	sim.step_ticks(100 * sim.TICK_RATE)
	_check(sim.players[1].surge_efficiency and sim.players[1].upgrades.get("infernal_catalyst") == 1,
		"The Hall and Workshop upgrades complete")
	var harriers: Array = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "night_harrier")
	_check(harriers.size() == 1, "The Hangar completes Night Harrier training")
	var harrier: Dictionary = harriers.front() if not harriers.is_empty() else {}
	_check(not harrier.is_empty() and sim.players[1].upgrades.get("harrier_cloaking") == 1
		and sim.issue_command([harrier.tag], "harrier_cloak").ok and harrier.get("cloaked", false),
		"The Hangar's Research Module unlocks cloaking for Vale's Night Harrier")
	for i in abilities.size():
		battle.selected_tags.assign([modules[i].tag])
		_check(_find_button(battle, abilities[i]).is_empty(), "%s disappears when complete" % abilities[i])
	_test_higher_upgrade_requirements(sim, battle, armory)

	_test_vehicle_armory_upgrades(sim, battle, base)


func _test_vehicle_armory_upgrades(sim: Node, battle: Node, base: Vector2) -> void:
	var vehicle_armory: Dictionary = sim.spawn_unit("vehicle_armory", 1, base + Vector2(0, -15))
	var vehicle: Dictionary = sim.spawn_unit("rail_skimmer", 1, base + Vector2(0, -22))
	var aircraft: Dictionary = sim.spawn_unit("kestrel_interceptor", 1, base + Vector2(2, -22))
	var infantry: Dictionary = sim.spawn_unit("torchguard", 1, base + Vector2(0, -26))
	var tank: Dictionary = sim.spawn_unit("howitzer_emplaced", 1, base + Vector2(2, -26))
	var landed_fighter: Dictionary = sim.spawn_unit("kestrel_assault", 1, base + Vector2(4, -26))
	var allied_vehicle: Dictionary = sim.spawn_unit("rail_skimmer", 2, base + Vector2(6, -26))
	_check(sim.unit_upgrade_level(infantry, "weapons") == 3 and sim.unit_upgrade_level(infantry, "armor") == 3
		and sim.unit_upgrade_level(vehicle, "weapons") == 0 and sim.unit_upgrade_level(aircraft, "armor") == 0,
		"Completed infantry research affects infantry and leaves vehicles and ships unchanged")
	sim.players[1].crystal = 3000
	sim.players[1].aether = 3000
	var speed: float = sim.effective_move_speed(vehicle)
	var vehicle_range: float = sim.weapon_range_against(vehicle)
	var aircraft_range: float = sim.weapon_range_against(aircraft)
	battle.selected_tags.assign([vehicle.tag])
	var ability := _find_button(battle, "vale_afterburners")
	_check(not ability.is_empty() and ability.blocked == "Requires Afterburners research at the Vehicle Armory."
		and not sim.issue_command([vehicle.tag], "vale_afterburners").ok, "Afterburners requires the armory research")
	battle.selected_tags.assign([vehicle_armory.tag])
	var upgrades := ["research_vale_afterburners", "research_vale_optics"]
	var special_times := [35.0, 140.0] # Normal uses the reference 1.2× clock.
	_test_armory_difficulty_times(sim)
	for i in upgrades.size():
		var button := _find_button(battle, upgrades[i])
		_check(not button.is_empty() and button.blocked.is_empty()
			and button.rect.position == battle.CARD_ORIGIN + Vector2(i, 1) * (battle.CARD_BTN + battle.CARD_GAP),
			"The Vehicle Armory offers %s in the second row" % upgrades[i])
		if button.is_empty():
			return
		battle._trigger_card_button(button)
		var upgrade: String = upgrades[i].trim_prefix("research_")
		var job: Dictionary = vehicle_armory.production_queue.back() if not vehicle_armory.production_queue.is_empty() else {}
		if not _check_research_job(job, upgrade, 1):
			return
		_check(is_equal_approx(job.total_time, special_times[i]) and is_equal_approx(button.cost.time, special_times[i])
			and not sim.players[1].upgrades.get(upgrade, 0), upgrades[i] + " uses the advertised duration and waits for completion")
		_check(not sim.issue_command([vehicle_armory.tag], upgrades[i]).ok, "An Armory upgrade already in the queue cannot be purchased twice")
	for i in upgrades.size():
		var job: Dictionary = vehicle_armory.production_queue.front()
		var upgrade: String = upgrades[i].trim_prefix("research_")
		_check(job.upgrade == upgrade and job.progress == 0.0, "Armory research runs in queue order")
		job.progress = job.total_time - 2.0 * sim.TICK_DT
		sim.step_ticks(1)
		_check(not sim.players[1].upgrades.get(upgrade, 0), upgrades[i] + " stays locked before the last tick")
		sim.step_ticks(1)
		_check(_find_button(battle, upgrades[i]).is_empty(), upgrades[i] + " disappears when complete")
	_check(sim.issue_command([vehicle.tag], "vale_afterburners").ok
		and sim.effective_move_speed(vehicle) > speed, "Research unlocks a usable speed boost")
	_check(is_equal_approx(sim.weapon_range_against(vehicle), vehicle_range + 1.5)
		and is_equal_approx(sim.weapon_range_against(aircraft), aircraft_range + 1.5),
		"Advanced Optics extends the effective range of vehicles and aircraft already in play")
	var newcomer: Dictionary = sim.spawn_unit("rail_skimmer", 1, base + Vector2(4, -22))
	_check(is_equal_approx(sim.weapon_range_against(newcomer), vehicle_range + 1.5),
		"Vehicles produced after Advanced Optics inherit the range bonus")

	var tracks := ["vehicle_weapons", "vehicle_plating"]
	_check(_find_button(battle, "research_ship_weapons").is_empty() and not sim.issue_command([vehicle_armory.tag], "research_ship_weapons").ok,
		"Ship weapons research is part of Vehicle Weapons in Vale co-op")
	_check(not sim.issue_command([vehicle_armory.tag], "research_infantry_armor").ok,
		"The Vehicle Armory cannot start infantry armor research")
	for level in range(1, 4):
		for i in tracks.size():
			var upgrade: String = tracks[i]
			var ability_id := "research_" + upgrade
			var button := _find_button(battle, ability_id)
			_check(not button.is_empty() and button.get("blocked") == "" and button.cost.level == level
				and button.rect.position == battle.CARD_ORIGIN + Vector2(i, 0) * (battle.CARD_BTN + battle.CARD_GAP),
				"The Vehicle Armory shows %s level %d in the first row" % [upgrade, level])
			if button.is_empty():
				return
			battle._trigger_card_button(button)
			var job: Dictionary = vehicle_armory.production_queue.front() if not vehicle_armory.production_queue.is_empty() else {}
			if not _check_research_job(job, upgrade, level):
				return
			var expected := (160.0 + 30.0 * (level - 1)) * 1.4 / 1.2
			_check(is_equal_approx(job.total_time, expected) and is_equal_approx(button.cost.time, expected),
				"Co-op %s level %d uses the full duration in the queue and command card" % [upgrade, level])
			job.progress = job.total_time
			sim.step_ticks(1)
			_check(sim.players[1].upgrades.get(upgrade) == level, "%s level %d completes" % [upgrade, level])
			if upgrade == "vehicle_weapons":
				_check(sim.unit_upgrade_level(vehicle, "weapons") == level and sim.unit_upgrade_level(tank, "weapons") == level
					and sim.unit_upgrade_level(aircraft, "weapons") == level and sim.unit_upgrade_level(landed_fighter, "weapons") == level
					and sim.unit_upgrade_level(infantry, "weapons") == 3 and sim.unit_upgrade_level(allied_vehicle, "weapons") == 0,
					"Vehicle Weapons upgrades owned Workshop and Airframe Hangar units in all modes")
			if upgrade == "vehicle_plating":
				_check(sim.unit_upgrade_level(vehicle, "armor") == level and sim.unit_upgrade_level(aircraft, "armor") == level
					and sim.unit_upgrade_level(infantry, "armor") == 3 and sim.unit_upgrade_level(allied_vehicle, "armor") == 0,
					"Shared plating improves owned vehicles and aircraft independently from infantry armor")
			if level == 3:
				_check(_find_button(battle, ability_id).is_empty(), "%s disappears after the final level" % upgrade)

func _test_armory_difficulty_times(sim: Node) -> void:
	var difficulty: String = sim.match_state.difficulty
	var reference_speeds := {"easy": 1.2, "medium": 1.2, "hard": 1.4, "brutal": 1.4, "brutal_plus": 1.4}
	for option in reference_speeds:
		sim.match_state.difficulty = option
		for level in range(3):
			for upgrade in ["vehicle_weapons", "vehicle_plating"]:
				sim.players[1].upgrades[upgrade] = level
				var offer: Dictionary = sim.research_purchase_offer(1, upgrade)
				_check(is_equal_approx(float(offer.time) / 1.4, (160.0 + 30.0 * level) / reference_speeds[option]),
					"%s level %d matches elapsed research time on %s" % [upgrade, level + 1, option])
		for upgrade in ["vehicle_weapons", "vehicle_plating"]:
			sim.players[1].upgrades[upgrade] = 0
		for upgrade in ["vale_optics", "vale_afterburners"]:
			var offer: Dictionary = sim.research_purchase_offer(1, upgrade)
			var base_seconds := 120.0 if upgrade == "vale_optics" else 30.0
			_check(is_equal_approx(float(offer.time) / 1.4, base_seconds / reference_speeds[option]),
				"%s matches elapsed research time on %s" % [upgrade, option])
	sim.match_state.difficulty = difficulty
	sim.replay_playing = true
	sim.replay_reference_armor_times = true
	_check(sim.research_offer(1, "vehicle_weapons").time == 40.0 and sim.research_offer(1, "vehicle_plating").time == 160.0
		and sim.research_offer(1, "vale_optics").time == 0.0, "Existing replays keep their original Armory durations")
	sim.replay_reference_armor_times = false
	sim.replay_playing = false

func _check_research_job(job: Dictionary, upgrade: String, level: int) -> bool:
	var queued: bool = job.get("upgrade") == upgrade and job.get("level") == level
	_check(queued, "The Vehicle Armory queues %s level %d" % [upgrade, level])
	return queued

func _test_higher_upgrade_requirements(sim: Node, battle: Node, field_armory: Dictionary) -> void:
	battle.selected_tags.assign([field_armory.tag])
	sim.players[1].crystal = 2000
	sim.players[1].aether = 2000
	var upgrades := ["infantry_weapons", "infantry_armor"]
	var base: Vector2 = field_armory.pos
	sim.spawn_unit("vehicle_armory", 2, base + Vector2(0, 14))
	for level in range(1, 4):
		var vehicle_armory: Dictionary = {}
		if level > 1:
			vehicle_armory = sim.spawn_unit("vehicle_armory", 1, base + Vector2(14, 0), "", 0.5)
			var crystal: int = sim.players[1].crystal
			var aether: int = sim.players[1].aether
			for upgrade in upgrades:
				var ability := "research_" + str(upgrade)
				var button := _find_button(battle, ability)
				_check(button.get("blocked") == "Requires a completed Vehicle Armory." and not sim.issue_command([field_armory.tag], ability).ok,
					"%s %d stays locked with an allied and an unfinished friendly Vehicle Armory" % [upgrade, level])
			_check(field_armory.production_queue.is_empty() and sim.players[1].crystal == crystal and sim.players[1].aether == aether,
				"Blocked research leaves the queue and resources unchanged")
			vehicle_armory.build_progress = 1.0
			vehicle_armory.hp = vehicle_armory.max_hp
		for upgrade in upgrades:
			var button := _find_button(battle, "research_" + str(upgrade))
			_check(not button.is_empty() and button.get("blocked") == "" and button.cost.level == level,
				"The Field Armory offers %s %d when eligible" % [upgrade, level])
			if button.is_empty():
				continue
			battle._trigger_card_button(button)
			var job: Dictionary = field_armory.production_queue.back() if not field_armory.production_queue.is_empty() else {}
			if job.get("upgrade") == upgrade and job.get("level") == level:
				if upgrade == "infantry_armor":
					var expected := 160.0 + 30.0 * (level - 1)
					_check(is_equal_approx(job.total_time, expected) and is_equal_approx(button.cost.time, expected),
						"Co-op infantry armor level %d uses the full duration in the queue and command card" % level)
				job.progress = float(job.total_time)
			else:
				_check(false, "The Field Armory did not queue %s %d" % [upgrade, level])
		if not vehicle_armory.is_empty():
			vehicle_armory.hp = 0.0
			sim._remove_destroyed_unit(vehicle_armory)
		sim.step_ticks(upgrades.size())
		for upgrade in upgrades:
			_check(sim.players[1].upgrades.get(upgrade) == level, "Queued %s %d completes" % [upgrade, level])
			var button := _find_button(battle, "research_" + str(upgrade))
			if level == 3:
				_check(button.is_empty(), "%s disappears after the final level" % upgrade)
			else:
				_check(not button.is_empty() and button.cost.level == level + 1, "%s still offers the next level" % upgrade)

func _test_brood_carapace_times(sim: Node, coop: Node) -> void:
	var commanders := {
		"1": {"commander_id": "matriarch_vaelis", "mastery": [[0, 0], [0, 0], [20, 0]]},
		"2": {"commander_id": "hierarch_neral"},
	}
	if not coop.start_match("brutal", 0, 501, false, commanders):
		_check(false, "Could not start the Brutal carapace research fixture")
		return
	sim.paused = true
	sim.players[1].crystal = 3000
	sim.players[1].aether = 3000
	var nursery: Dictionary = sim.spawn_unit("spore_nursery", 1, Vector2(45, 45))
	sim.spawn_unit("blight_spire", 1, Vector2(51, 45))
	for level in range(1, 4):
		var expected := 160.0 + 30.0 * (level - 1)
		var base: Dictionary = sim.research_offer(1, "brood_carapace")
		_check(is_equal_approx(base.get("time", 0.0), expected), "Brutal carapace level %d uses the co-op baseline" % level)
		if not sim.issue_command([nursery.tag], "research_brood_carapace").ok:
			_check(false, "Vaelis can queue carapace level %d" % level)
			break
		var job: Dictionary = nursery.production_queue.front()
		_check(is_equal_approx(job.total_time, expected * 0.6),
			"Vaelis's mastery reduces the corrected carapace level %d time" % level)
		job.progress = job.total_time
		sim.step_ticks(1)
	coop.leave()


func _open_hangar_module_with_hotkey(battle: Node) -> void:
	var temporary_menu: bool = battle.match_menu == null
	if temporary_menu:
		battle.match_menu = battle.MatchMenu.new()
	var old_grid: bool = battle.match_menu.grid_hotkeys
	var bottom_y: float = battle.CARD_ORIGIN.y + 2 * (battle.CARD_BTN + battle.CARD_GAP)
	for grid in [true, false]:
		battle.match_menu.grid_hotkeys = grid
		var button := _find_button(battle, "attach_research_module")
		_check(not button.is_empty() and button.rect.position.y == bottom_y and button.hotkey == ("Z" if grid else "X"),
			"The Hangar shows the Research Module in the bottom row with the correct hotkey")
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = KEY_X
	battle._handle_hotkey(event)
	battle.match_menu.grid_hotkeys = old_grid
	if temporary_menu:
		battle.match_menu.free()
		battle.match_menu = null

func _spawn_with_room_for_module(sim: Node, type: String, base: Vector2) -> Dictionary:
	for distance in [10.0, 15.0, 20.0, 25.0]:
		for spoke in range(16):
			var point := base + Vector2.from_angle(spoke * TAU / 16.0) * float(distance)
			if not sim.can_place_structure(type, point) or not sim.can_place_structure("research_module", point + sim.ATTACHMENT_PAD_OFFSET):
				continue
			var producer: Dictionary = sim.spawn_unit(type, 1, point)
			sim._refresh_vision()
			if sim.attachment_block_reason(producer, "research_module").is_empty():
				return producer
			sim._remove_destroyed_unit(producer)
	return {}

func _find_button(battle: Node, ability: String) -> Dictionary:
	for button in battle.get_card_buttons():
		if button.ability_id == ability:
			return button
	return {}

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
