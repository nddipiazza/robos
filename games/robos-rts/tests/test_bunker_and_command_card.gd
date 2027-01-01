extends SceneTree

var sim: Node
var battle: Node
var audio: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	sim = root.get_node("SimEngine")
	audio = root.get_node("RTSAudio")
	audio.cooldown_enabled = false
	sim.rts_mode = "human"
	sim.load_scenario_dict({"paused": true, "decor": false, "map": {"width": 96, "height": 80},
		"units": [{"type": "colony_hub", "owner": 1, "x": 20, "y": 14}]})
	battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	if battle.icons and not battle.icons.is_ready:
		await battle.icons.icons_ready
		await process_frame
	_test_bunker()
	_test_command_card()
	_test_left_selection_controls()
	_test_structure_card_rows()
	_test_production_rally_slot()
	_test_hub_power_rows()
	_test_rally_during_construction()
	await _test_group_research_modules()
	_test_unit_ability_rows()
	_test_field_armory_hotkeys()
	_test_coop_silo_toggle()
	_test_neral_waystone_roster()
	battle.queue_free()
	await process_frame
	print("Bunker click and command card checks: ", "passed" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)

func _test_bunker() -> void:
	var center := Vector2(55, 40)
	var bunker: Dictionary = sim.spawn_unit("field_bunker", 1, center)
	for i in range(3):
		sim.spawn_unit("rifleman", 1, center + Vector2(-2 + i * 2, -4))
	sim.issue_command([bunker.tag], "load_transport")
	_check(bunker.passengers.size() == 3, "Fixture leaves one bunker slot open")
	var boarder: Dictionary = sim.spawn_unit("rifleman", 1, center + Vector2(-18, 0))
	battle.selected_tags.assign([boarder.tag])
	_click_bunker(bunker, false)
	sim.step_ticks(300)
	_check(sim.is_embarked(boarder.tag, 1) and bunker.passengers.size() == 4, "An open bunker still boards infantry")

	var squad: Array[Dictionary] = [
		sim.spawn_unit("rifleman", 1, center + Vector2(-28, 0)),
		sim.spawn_unit("rifleman", 1, center + Vector2(-15, -18)),
		sim.spawn_unit("pioneer", 1, center + Vector2(-14, 17)),
	]
	var tags := squad.map(func(unit): return unit.tag)
	var waypoint := center + Vector2(-9, 0)
	sim.issue_command(tags, "move", waypoint)
	battle.selected_tags.assign(tags)
	_click_bunker(bunker, true)
	for unit in squad:
		_check(unit.orders.size() == 2 and unit.orders[0].target_pos == waypoint
			and unit.orders[1].type == "move" and unit.orders[1].target_pos == center,
			"Shift-right-click queues a move to the full bunker for %s" % unit.unit_type)
	sim.step_ticks(800)
	_check(bunker.passengers.size() == 4, "The full bunker keeps its garrison")
	for i in range(squad.size()):
		var unit := squad[i]
		_check(unit.orders.is_empty() and unit.pos.distance_to(center) < 10.0,
			"%s settles near the bunker" % unit.unit_type)
		_check(not sim._is_point_blocked_by_static(unit.pos, unit.radius), "Units stop outside the bunker footprint")
		for j in range(i):
			_check(unit.pos.distance_to(squad[j].pos) >= unit.radius + squad[j].radius, "Units spread out around the bunker")

	_test_bunker_destruction(bunker)

func _test_bunker_destruction(bunker: Dictionary) -> void:
	var garrison: Array = bunker.passengers.duplicate()
	if not garrison.is_empty():
		garrison[0].hp *= 0.5
	var tags := garrison.map(func(unit): return unit.tag)
	var health := garrison.map(func(unit): return unit.hp)
	var supply: float = sim.players[1].supply_used
	var losses: int = sim.players[1].units_lost
	var kills: int = sim.players[2].units_killed
	sim.step_ticks(1)
	var attacker: Dictionary = sim.spawn_unit("howitzer", 2, bunker.pos + Vector2(9, 0))
	sim.issue_command([attacker.tag], "hold_fire")
	var blasts: int = audio.sfx_counts.get("structure_destroyed", 0)
	sim._apply_damage_to_target(attacker, bunker, bunker.max_hp * 2.0, {}, 1.0)
	_check(not sim.units.has(bunker.tag), "Lethal damage destroys the bunker")
	_check(int(audio.sfx_counts.get("structure_destroyed", 0)) == blasts + 1, "The bunker plays the structure explosion sound")
	if battle.world_3d:
		_check(battle.world_3d.active_fx.any(func(effect): return effect.kind == "burst"), "The bunker has a visible explosion")
	_check(bunker.passengers.is_empty(), "The destroyed bunker releases the entire garrison")
	for i in range(garrison.size()):
		var unit: Dictionary = garrison[i]
		_check(sim.units.has(unit.tag) and unit.hp == health[i], "The same infantry emerge alive at their previous health")
	_check(sim.players[1].supply_used == supply and sim.players[1].units_lost == losses + 1
		and sim.players[2].units_killed == kills + 1, "Only the bunker counts as a loss")
	sim.step_ticks(1)
	for unit in garrison:
		_check(not sim._is_point_blocked_by_static(unit.pos, unit.radius), "The garrison emerges on clear ground")
	sim.step_ticks(sim.TICK_RATE * 2)
	_check(sim.recent_events.any(func(event): return tags.has(event.get("attacker_tag")) and event.get("target_tag") == attacker.tag),
		"The released troops automatically resume fighting")

func _test_command_card() -> void:
	var workshop: Dictionary = sim.spawn_unit("workshop", 1, Vector2(28, 14))
	battle.selected_tags.assign([workshop.tag])
	sim.players[1].crystal = 0
	sim.players[1].aether = 1000
	_check_shortage(workshop, "Not enough crystal.")
	sim.players[1].crystal = 1000
	sim.players[1].aether = 0
	_check_shortage(workshop, "Not enough aether.")

	var empty_bunker: Dictionary = sim.spawn_unit("field_bunker", 1, Vector2(41, 14))
	battle.selected_tags.assign([empty_bunker.tag])
	var unload := _card_button("unload_bunker")
	_check(not unload.is_empty() and unload.get("dimmed", false), "An empty bunker still dims its Unload button")

	battle.selected_tags.assign([workshop.tag])
	sim.players[1].aether = 1000
	_click_card(_card_button("train_howitzer"))
	_check(workshop.production_queue.size() == 1, "The same button queues the unit once both resources are available")

func _test_left_selection_controls() -> void:
	sim.load_scenario_dict({"paused": true, "decor": false, "map": {"width": 112, "height": 80}})
	var first: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(24, 32))
	var second: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(28, 32))
	var busy: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(32, 32))
	var rifleman: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(36, 32))
	var hall: Dictionary = sim.spawn_unit("muster_hall", 1, Vector2(44, 32))
	sim.issue_command([busy.tag], "move", Vector2(32, 42))
	var idle_center: Vector2 = battle.IDLE_BTN.get_center()
	var army_center: Vector2 = battle.ALL_ARMY_BTN.get_center()
	_check(idle_center.x < army_center.x and idle_center.x >= battle.MINIMAP.position.x and army_center.x <= battle.MINIMAP.end.x,
		"Idle Workers and Select All Army share the left strip above the minimap")
	battle.selected_tags.clear()
	_click(MOUSE_BUTTON_LEFT, idle_center, false)
	_check(battle.selected_tags == [first.tag], "Clicking the leftmost button selects an idle worker")
	_click(MOUSE_BUTTON_LEFT, idle_center, false, true)
	_check(battle.selected_tags == [first.tag, second.tag], "Ctrl-click selects all idle workers and skips the busy worker")
	_click(MOUSE_BUTTON_LEFT, army_center, false)
	_check(battle.selected_tags == [rifleman.tag], "Clicking the adjacent button selects the army")
	if battle.hud:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		_check(not battle._hud_hit(click, Vector2(1533, 818)) and not battle._hud_hit(click, Vector2(1623, 818)),
			"The old right-side button locations contain no selection controls")
	var comma := InputEventKey.new()
	comma.keycode = KEY_COMMA
	comma.pressed = true
	battle._handle_hotkey(comma)
	_check(battle.selected_tags == [hall.tag], "Comma still finds idle production")

func _test_structure_card_rows() -> void:
	sim.load_scenario_dict({"ruleset": battle.LadderRules.ID, "paused": true, "decor": false,
		"map": {"width": 112, "height": 80}, "players": {"1": {"crystal": 1000, "aether": 1000}}})
	var temporary_menu := battle.match_menu == null
	if temporary_menu:
		battle.match_menu = battle.MatchMenu.new()
	var old_grid: bool = battle.match_menu.grid_hotkeys
	var producers := ["muster_hall", "workshop", "airframe_hangar", "colony_hub"]
	var bottom_y: float = battle.CARD_ORIGIN.y + 2 * (battle.CARD_BTN + battle.CARD_GAP)
	for i in range(producers.size()):
		var type: String = producers[i]
		var building: Dictionary = sim.spawn_unit(type, 1, Vector2(20 + 16 * i, 30))
		battle.selected_tags.assign([building.tag])
		var commands := ["attach_research_module", "attach_fabrication_module", "lift"]
		var standard_keys := ["X", "C", "L"]
		var grid_keys := ["Z", "X", "B"]
		if type == "colony_hub":
			commands = ["upgrade_hub", "fortify_hub"]
			standard_keys = ["B", "P"]
			grid_keys = ["Z", "X"]
		for grid in [false, true]:
			battle.match_menu.grid_hotkeys = grid
			var keys := grid_keys if grid else standard_keys
			for j in range(commands.size()):
				var button := _card_button(commands[j])
				_check(not button.is_empty() and button.rect.position.y == bottom_y and button.hotkey == keys[j],
					"%s places %s on the bottom row with %s" % [type, commands[j], keys[j]])
		var training: Array = battle.get_card_buttons().filter(func(button): return button.def.has("unit"))
		_check(not training.is_empty() and training.all(func(button): return button.rect.position.y < bottom_y),
			"%s keeps unit creation above the bottom row" % type)
		if type == "muster_hall":
			_click_card(_card_button("attach_research_module"))
			_check(not sim.production_attachment(building, false).is_empty(), "The bottom-row Research Module button starts an attachment")
		elif type == "colony_hub":
			_click_card(_card_button("upgrade_hub"))
			_check(building.production_queue.any(func(job): return job.get("upgrade") == "hub_operations"),
				"The bottom-row Hub Operations button starts the upgrade")
	battle.match_menu.grid_hotkeys = old_grid
	if temporary_menu:
		battle.match_menu.free()
		battle.match_menu = null

func _test_production_rally_slot() -> void:
	sim.load_scenario_dict({"ruleset": battle.LadderRules.ID, "paused": true, "decor": false,
		"map": {"width": 112, "height": 80}})
	var data := root.get_node("RTSData")
	var temporary_menu := battle.match_menu == null
	if temporary_menu:
		battle.match_menu = battle.MatchMenu.new()
	var old_grid: bool = battle.match_menu.grid_hotkeys
	for unit_type in data.units:
		var definition: Dictionary = data.get_unit_def(unit_type)
		if not definition.get("is_structure", false) or not definition.has("trains") or "rally" not in definition.get("abilities", []):
			continue
		var building: Dictionary = sim.spawn_unit(unit_type, 1, Vector2(40, 30))
		battle.selected_tags.assign([building.tag])
		for grid in [false, true]:
			battle.match_menu.grid_hotkeys = grid
			var rally := _card_button("rally")
			_check(not rally.is_empty() and rally.rect.position == battle.CARD_ORIGIN + Vector2(4, 1) * (rally.rect.size.x + battle.CARD_GAP)
				and rally.hotkey == ("G" if grid else "Y"),
				"%s has Rally Point at the far right of the second row" % unit_type)
	battle.match_menu.grid_hotkeys = old_grid
	if temporary_menu:
		battle.match_menu.free()
		battle.match_menu = null

func _test_hub_power_rows() -> void:
	var temporary_menu := battle.match_menu == null
	if temporary_menu:
		battle.match_menu = battle.MatchMenu.new()
	var old_grid: bool = battle.match_menu.grid_hotkeys
	var bottom_y: float = battle.CARD_ORIGIN.y + 2 * (battle.CARD_BTN + battle.CARD_GAP)
	for ruleset in ["", battle.LadderRules.ID]:
		sim.load_scenario_dict({"ruleset": ruleset, "paused": true, "decor": false, "fog_of_war": true,
			"map": {"width": 112, "height": 80}, "players": {"1": {"crystal": 150, "aether": 0}}})
		var hub: Dictionary = sim.spawn_unit("colony_hub", 1, Vector2(24, 30))
		sim.spawn_unit("muster_hall", 1, Vector2(40, 30))
		battle.selected_tags.assign([hub.tag])
		_check(_card_button("recon_sweep").is_empty() and _card_button("reinforce_supply").is_empty(),
			"A basic Hub hides both powers")
		var upgrade := _card_button("upgrade_hub")
		_check(not upgrade.is_empty() and upgrade.blocked.is_empty() and upgrade.cost.crystal == 150 and upgrade.cost.aether == 0,
			"The card offers Hub Operations for 150 crystal and no aether")
		_click_card(upgrade)
		_check(_card_button("recon_sweep").is_empty() and _card_button("reinforce_supply").is_empty(),
			"Both powers stay hidden while the upgrade is queued")
		sim.step_ticks(35 * sim.TICK_RATE)
		for grid in [false, true]:
			battle.match_menu.grid_hotkeys = grid
			var sweep := _card_button("recon_sweep")
			var supply := _card_button("reinforce_supply")
			_check(not sweep.is_empty() and not supply.is_empty() and sweep.rect.position.y == bottom_y and supply.rect.position.y == bottom_y,
				"The completed upgrade unlocks both powers on the bottom row")
			_check(sweep.get("hotkey") == "C" and supply.get("hotkey") == "X",
				"Recon Sweep and Reinforce Supply use C and X")
			for key in [KEY_C, KEY_X]:
				var event := InputEventKey.new()
				event.keycode = key
				event.pressed = true
				battle._handle_hotkey(event)
				var ability := "recon_sweep" if key == KEY_C else "reinforce_supply"
				_check(battle.pending_ability == ability, "Pressing %s starts targeting %s" % [OS.get_keycode_string(key), ability])
			battle.pending_ability = ""
	battle.match_menu.grid_hotkeys = old_grid
	if temporary_menu:
		battle.match_menu.free()
		battle.match_menu = null

func _test_rally_during_construction() -> void:
	sim.load_scenario_dict({"paused": true, "decor": false, "map": {"width": 112, "height": 80},
		"players": {"1": {"crystal": 1000}}, "units": [{"type": "colony_hub", "owner": 1, "x": 14, "y": 18},
			{"type": "silo", "owner": 1, "x": 25, "y": 20}]})
	var site := Vector2(40, 30)
	var builder: Dictionary = sim.spawn_unit("pioneer", 1, site - Vector2(4, 0))
	sim.issue_command([builder.tag], "build_muster_hall", site)
	sim.step_ticks(2)
	var hall: Dictionary = sim.units.get(builder.orders.front().get("structure_tag", 0), {}) if not builder.orders.is_empty() else {}
	_check(not hall.is_empty() and hall.get("build_progress", 1.0) < 1.0, "The fixture has a Muster Hall under construction")
	if hall.is_empty():
		return
	battle.selected_tags.assign([hall.tag])
	var rally := _card_button("rally")
	_check(not rally.is_empty() and rally.get("blocked") == "" and rally.rect.position == battle.CARD_ORIGIN + Vector2(4, 1) * (battle.CARD_BTN + battle.CARD_GAP),
		"The foundation offers an enabled rally button in the production rally slot")
	_check(not _card_button("cancel_construction").is_empty() and _card_button("train_rifleman").is_empty(),
		"The foundation still offers Cancel Construction and cannot train units")

	var first := Vector2(55, 30)
	var goal := Vector2(63, 36)
	if battle.world_3d:
		battle.world_3d.set_focus(Vector2(51, 33), 50.0)
		_click(MOUSE_BUTTON_RIGHT, battle.world_to_screen(first), false)
	else:
		battle._issue_smart_right_click(first, false)
	_check(hall.rally_route.size() == 1 and hall.rally_route[0].pos.distance_to(first) < 0.25,
		"Right-click sets the unfinished hall's rally")
	_click_card(rally)
	_check(battle.pending_ability == "rally", "Clicking the rally button lets the player choose a destination")
	if battle.world_3d:
		_click(MOUSE_BUTTON_LEFT, battle.world_to_screen(goal), true)
	else:
		battle._execute_pending_ability_at(goal, true)
	battle.pending_ability = ""
	_check(hall.rally_route.size() == 2 and hall.rally_route[1].pos.distance_to(goal) < 0.25,
		"Shift-click adds a rally waypoint before construction finishes")
	_check(not sim.issue_command([hall.tag], "train_rifleman").ok, "Early rally does not unlock early training")
	sim.step_ticks(ceili(hall.build_total_time * sim.TICK_RATE) + 1)
	_check(hall.build_progress == 1.0 and sim.issue_command([hall.tag], "train_rifleman").ok,
		"The finished hall can train its first Rifleman")
	sim.step_ticks(50 * sim.TICK_RATE)
	_check(sim.units.values().any(func(unit): return unit.unit_type == "rifleman" and unit.pos.distance_to(goal) < 2.0),
		"The first trained unit reaches the rally set during construction")

func _test_group_research_modules() -> void:
	sim.load_scenario_dict({"ruleset": battle.LadderRules.ID, "paused": true, "decor": false,
		"map": {"width": 112, "height": 80}, "players": {"1": {"crystal": 1000, "aether": 1000}}})
	var temporary_menu := battle.match_menu == null
	if temporary_menu:
		battle.match_menu = battle.MatchMenu.new()
		battle.add_child(battle.match_menu)
	var old_grid: bool = battle.match_menu.grid_hotkeys
	battle.match_menu.grid_hotkeys = false
	var blocked: Dictionary = sim.spawn_unit("muster_hall", 1, Vector2(20, 30))
	sim.spawn_unit("silo", 1, sim.production_attachment_pad(blocked))
	var producers: Array[Dictionary] = [
		sim.spawn_unit("muster_hall", 1, Vector2(40, 30)),
		sim.spawn_unit("workshop", 1, Vector2(60, 30)),
		sim.spawn_unit("airframe_hangar", 1, Vector2(80, 30)),
	]
	var tags: Array = [blocked.tag] + producers.map(func(producer): return producer.tag)
	battle.selected_tags.assign(tags)
	var key := InputEventKey.new()
	key.keycode = KEY_X
	key.pressed = true
	var cost: Dictionary = root.get_node("RTSData").get_unit_def("research_module")

	for order in range(3):
		if order == 2:
			_click_card(_card_button("attach_research_module"))
		else:
			battle._unhandled_input(key)
			key.pressed = false
			battle._input(key)
			key.pressed = true
		var attached := producers.filter(func(producer): return not sim.production_attachment(producer, false).is_empty())
		_check(attached.size() == order + 1, "Each Tech Lab input starts one more attachment")
		_check(sim.players[1].crystal == 1000 - cost.crystal_cost * (order + 1)
			and sim.players[1].aether == 1000 - cost.aether_cost * (order + 1), "Each Tech Lab input pays for one module")
	_check(sim.production_attachment(blocked, false).is_empty(), "The blocked pad is skipped")
	battle._handle_hotkey(key)
	_check(sim.players[1].crystal == 1000 - cost.crystal_cost * 3, "Tech Lab input with no free pad makes no purchase")
	_check(battle.selected_tags == tags, "Research Module orders preserve the group selection")

	var halls: Array[Dictionary] = []
	for i in range(4):
		halls.append(sim.spawn_unit("muster_hall", 1, Vector2(20 + 20 * i, 56)))
	var hall_tags := halls.map(func(hall): return hall.tag)
	battle.selected_tags.assign(hall_tags)
	var errors: int = audio.sfx_counts.get("ui_error", 0)
	battle._unhandled_input(key)
	await create_timer(0.7).timeout
	key.pressed = false
	battle._input(key)
	_check(halls.all(func(hall): return not sim.production_attachment(hall, false).is_empty()),
		"Holding X rapidly attaches a Research Module to every selected Muster Hall")
	_check(audio.sfx_counts.get("ui_error", 0) == errors and battle.selected_tags == hall_tags,
		"Holding X stops at the last eligible Hall without dinging or changing selection")

	var open_halls: Array[Dictionary] = [
		sim.spawn_unit("muster_hall", 1, Vector2(20, 69)),
		sim.spawn_unit("muster_hall", 1, Vector2(40, 69)),
	]
	battle.selected_tags.assign(open_halls.map(func(hall): return hall.tag))
	key.pressed = true
	battle._unhandled_input(key)
	key.pressed = false
	battle._input(key)
	await create_timer(0.45).timeout
	_check(not sim.production_attachment(open_halls[0], false).is_empty()
		and sim.production_attachment(open_halls[1], false).is_empty(), "Releasing X stops the repeat before the next Hall")
	battle.match_menu.grid_hotkeys = old_grid
	if temporary_menu:
		battle.match_menu.free()
		battle.match_menu = null

func _test_unit_ability_rows() -> void:
	sim.load_scenario_dict({"ruleset": battle.LadderRules.ID, "paused": true, "decor": false,
		"map": {"width": 112, "height": 80}})
	var temporary_menu := battle.match_menu == null
	if temporary_menu:
		battle.match_menu = battle.MatchMenu.new()
	var old_grid: bool = battle.match_menu.grid_hotkeys
	var bottom_y: float = battle.CARD_ORIGIN.y + 2 * (battle.CARD_BTN + battle.CARD_GAP)
	var cases := [
		["rifleman", "surge", "T", "Z"],
		["kestrel_interceptor", "fighter_assault", "D", "Z"],
		["brood_keeper", "inject_brood", "V", "Z"],
		["lumen_carrier", "deploy_power_field", "E", "C"],
		["locust_flying", "locust_swoop", "Z", "Z"],
		["pioneer", "repair", "R", "C"],
		["forager", "burrow", "D", "C"],
		["blight_hurler", "hurler_lunge", "L", "X"],
	]
	for i in range(cases.size()):
		var entry: Array = cases[i]
		var unit: Dictionary = sim.spawn_unit(entry[0], 1, Vector2(15 + 12 * i, 30))
		battle.selected_tags.assign([unit.tag])
		for grid in [false, true]:
			battle.match_menu.grid_hotkeys = grid
			var button := _card_button(entry[1])
			var move := _card_button("move")
			var expected_hotkey: String = entry[3 if grid else 2]
			_check(not button.is_empty() and button.rect.position.y == bottom_y and button.hotkey == expected_hotkey,
				"%s places %s in the bottom row with the correct shortcut" % [entry[0], entry[1]])
			_check(not move.is_empty() and move.rect.position.y < bottom_y, "%s keeps Move above its special abilities" % entry[0])
			var shown_keys: Array = battle.get_card_buttons().map(func(card_button): return card_button.hotkey)
			_check(shown_keys.count(expected_hotkey) == 1, "%s has a unique shortcut for %s" % [entry[0], entry[1]])
		if unit.unit_type == "locust_flying":
			battle.match_menu.grid_hotkeys = false
			var key := InputEventKey.new()
			key.keycode = KEY_Z
			key.pressed = true
			battle._handle_hotkey(key)
			_check(battle.pending_ability == "locust_swoop" and _card_button("stop").hotkey == "S",
				"Z targets Swoop while S is still Stop")
			battle.pending_ability = ""
	battle.match_menu.grid_hotkeys = old_grid
	if temporary_menu:
		battle.match_menu.free()
		battle.match_menu = null

	var specials := ["surge", "emplace", "fighter_assault", "ridge_charge", "vale_afterburners", "vortex_lock"]
	var expanded: Array = battle._unit_card_slots(["move", "attack"] + specials)
	_check(expanded.slice(15) == specials.slice(0, 5) and expanded[14] == specials[5],
		"An expanded card fits extra abilities above its bottom row")

func _test_field_armory_hotkeys() -> void:
	for ruleset in ["", battle.LadderRules.ID]:
		var upgrades := ["weapons", "armor"] if ruleset.is_empty() else ["infantry_weapons", "infantry_armor"]
		for grid in [false, true]:
			sim.load_scenario_dict({"ruleset": ruleset, "paused": true, "decor": false,
				"map": {"width": 96, "height": 80}, "players": {"1": {"crystal": 1000, "aether": 1000}}})
			var temporary_menu := battle.match_menu == null
			if temporary_menu:
				battle.match_menu = battle.MatchMenu.new()
			var old_grid: bool = battle.match_menu.grid_hotkeys
			battle.match_menu.grid_hotkeys = grid
			var armory: Dictionary = sim.spawn_unit("field_armory", 1, Vector2(31, 26))
			battle.selected_tags.assign([armory.tag])
			var displayed: Array = battle.get_card_buttons().map(func(button): return button.hotkey)
			_check(displayed.count("E") == 1 and displayed.count("A") == 1, "Field Armory shortcuts are unique")
			for keycode in [KEY_E, KEY_A]:
				var event := InputEventKey.new()
				event.keycode = keycode
				event.pressed = true
				battle._handle_hotkey(event)
			_check(armory.production_queue.map(func(job): return job.get("upgrade")) == upgrades,
				"Field Armory E queues weapons and A queues armor with Grid %s under ruleset %s" % [grid, ruleset])
			battle.match_menu.grid_hotkeys = old_grid
			if temporary_menu:
				battle.match_menu.free()
				battle.match_menu = null

func _test_coop_silo_toggle() -> void:
	var coop := root.get_node("RTSCoop")
	sim.startup_complete = true
	var commanders := {"1": {"commander_id": "marshal_vale"}, "2": {"commander_id": "hierarch_neral"}}
	if not coop.start_match("medium", 0, 501, false, commanders):
		_check(false, "The co-op Silo fixture can start a match")
		return
	sim.paused = true
	_test_coop_worker_rally()
	var silo: Dictionary = sim.spawn_unit("silo", 1, Vector2(208, 400))
	var raised_abilities: Array = silo.abilities.duplicate()
	battle.selected_tags.assign([silo.tag])
	_click_card(_card_button("retract_silo"))
	sim.step_ticks(sim.SILO_LOWER_TICKS)
	_check(silo.unit_type == "silo_retracted" and silo.abilities.has("extend_silo"), "Lowering a co-op Silo updates its abilities")
	var raise := _card_button("extend_silo")
	_check(not raise.is_empty() and not raise.blocked.is_empty() and _card_button("retract_silo").is_empty(),
		"The lowered Silo shows Raise during its cooldown")
	sim.step_ticks(sim.SILO_TOGGLE_COOLDOWN_TICKS)
	# Simulate a lowered Silo from an older co-op snapshot.
	silo.abilities = raised_abilities
	if battle.world_3d:
		battle.world_3d.set_focus(silo.pos, 48.0)
		battle.selected_tags.clear()
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = battle.world_to_screen(silo.pos)
		for pressed in [true, false]:
			event.pressed = pressed
			battle._unhandled_input(event)
		_check(battle.selected_tags.has(silo.tag), "The lowered Silo remains selectable on the battlefield")
	_click_card(_card_button("extend_silo"))
	sim.step_ticks(sim.SILO_RAISE_TICKS)
	_check(silo.unit_type == "silo" and silo.abilities.has("retract_silo") and not silo.is_walkable_structure,
		"Clicking Raise closes the gate even with stale co-op abilities")
	_test_coop_fighter_switching()
	_test_coop_infantry_research()
	coop.leave()

func _test_coop_worker_rally() -> void:
	var hub: Dictionary = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "colony_hub").front()
	var deposit: Dictionary = sim.default_worker_deposit(hub)
	if deposit.is_empty():
		_check(false, "The co-op hub has a default mining rally")
		return
	battle._worker_rally_previews.erase(hub.tag)
	_check(battle._production_rally_routes(hub).is_empty(), "No ground rally flashes before the mining preview is ready")
	battle._worker_rally_previews[hub.tag] = deposit
	var routes: Array = battle._production_rally_routes(hub)
	_check(routes.size() == 1 and routes[0].waypoints[0].kind == "harvest" and routes[0].waypoints[0].target_tag == deposit.tag,
		"The starting hub displays just the mining rally")
	var exits: Array[Dictionary] = []
	var record_exit := func(unit: Dictionary, producer: Dictionary):
		if producer.tag == hub.tag:
			exits.append({"pos": unit.pos, "unit": unit})
	sim.unit_production_finished.connect(record_exit)
	for rally in ["starting", "manual"]:
		if rally == "manual":
			_check(sim.issue_command([hub.tag], "rally", deposit.pos, deposit.tag).ok,
				"The player can rally to the same patch explicitly")
		var result: Dictionary = sim.issue_command([hub.tag], "train_pioneer")
		_check(result.ok, "Train a Pioneer at the co-op hub with the %s rally" % rally)
		if not result.ok:
			break
		var train_time: float = hub.production_queue[0].total_time
		sim.step_ticks(ceili(train_time * sim.TICK_RATE) + 1)
		if exits.is_empty():
			_check(false, "The Pioneer deploys with the %s rally" % rally)
			continue
		var arrival: Dictionary = exits.pop_front()
		var offset: Vector2 = arrival.pos - hub.pos
		_check(offset.dot(deposit.pos - hub.pos) > 0.0,
			"The Pioneer emerges on the mineral-facing side with the %s rally (exit %s, patch %s)" % [rally, offset, deposit.pos - hub.pos])
		_check(arrival.unit.harvest_target_tag == deposit.tag, "The Pioneer follows the %s mining rally" % rally)
	sim.unit_production_finished.disconnect(record_exit)

	var destination: Vector2 = sim.default_rally_position(hub)
	_check(sim.issue_command([hub.tag], "rally", destination).ok, "A player can replace the default mining rally")
	routes = battle._production_rally_routes(hub)
	_check(routes.size() == 1 and routes[0].waypoints[0].kind == "move" and routes[0].waypoints[0].pos == destination,
		"An explicit move rally replaces the cached mining preview immediately")

func _test_coop_infantry_research() -> void:
	sim.players[1].crystal = 2000
	sim.players[1].aether = 2000
	var hall: Dictionary = sim.spawn_unit("muster_hall", 1, Vector2(190, 249))
	sim._build_production_attachment(hall, "research_module")
	var lab: Dictionary = sim.production_attachment(hall, false)
	lab.build_progress = 1.0
	lab.hp = lab.max_hp
	var medic: Dictionary = sim.spawn_unit("triage_specialist", 1, Vector2(190, 260))
	var torchguard: Dictionary = sim.spawn_unit("torchguard", 1, Vector2(196, 260))
	var breacher: Dictionary = sim.spawn_unit("breacher", 1, Vector2(202, 260))
	var bunker: Dictionary = sim.spawn_unit("field_bunker", 1, Vector2(206, 260))
	bunker["passengers"] = []
	sim._embark_ground_unit(bunker.passengers, breacher)
	var base_hp: float = breacher.max_hp
	var base_armor: float = torchguard.armor
	var upgrades := ["medic_injector", "medic_cells", "breacher_shells", "breacher_foam", "torch_nozzles", "torch_suit"]
	for upgrade in upgrades:
		var command := "research_" + str(upgrade)
		battle.selected_tags.assign([hall.tag])
		_check(_card_button(command).is_empty() and not sim.issue_command([hall.tag], command).ok,
			"Only the Tech Lab can research " + str(upgrade))
		battle.selected_tags.assign([lab.tag])
		var button := _card_button(command)
		_check(not button.is_empty() and button.get("blocked", "").is_empty(), "Tech Lab offers " + str(upgrade))
		_click_card(button)
		if lab.production_queue.is_empty():
			_check(false, "Clicking queues " + str(upgrade) + " on the Tech Lab")
			continue
		var job: Dictionary = lab.production_queue.front()
		_check(job.upgrade == upgrade and hall.production_queue.is_empty(), "Research uses the Tech Lab's queue")
		job.progress = float(job.total_time)
		sim.step_ticks(1)
		_check(sim.players[1].upgrades.get(upgrade) == 1 and sim.research_offer(1, upgrade).is_empty(),
			"Research completes once: " + str(upgrade))

	_check(is_equal_approx(medic.support.rate, 14.0 * 1.3) and is_equal_approx(medic.support.get("hp_per_energy", 0.0), 1.0 / 0.75),
		"Medics in the field gain faster, more efficient healing")
	var new_medic: Dictionary = sim.spawn_unit("triage_specialist", 1, Vector2(186, 261))
	_check(is_equal_approx(new_medic.energy, 70.0) and new_medic.support == medic.support,
		"New Medics start with extra energy and the same healing upgrades")
	_check(breacher.max_hp == base_hp + 25.0 and breacher.hp == breacher.max_hp, "Garrisoned Breachers get the health upgrade")
	_check(torchguard.armor == base_armor + 2.0, "Existing Torchguards get the armor upgrade")
	_test_coop_infantry_splash()

func _test_coop_infantry_splash() -> void:
	var origin := Vector2(72, 72)
	var breacher: Dictionary = sim.spawn_unit("breacher", 1, origin)
	var torchguard: Dictionary = sim.spawn_unit("torchguard", 1, origin)
	var primary: Dictionary = sim.spawn_unit("rifleman", 3, origin + Vector2(5, 0))
	var nearby: Dictionary = sim.spawn_unit("rifleman", 3, origin + Vector2(5, 1.25))
	nearby.pos.y += nearby.radius
	var ally: Dictionary = sim.spawn_unit("sunblade", 2, origin + Vector2(5, -2))
	sim._rebuild_spatial_grid()
	var nearby_hp: float = nearby.hp
	_check(sim._execute_weapon_hit(breacher, primary) and nearby.slow_timer == 2.0 and ally.slow_timer == 0.0
		and nearby.hp == nearby_hp, "Shockwave Sabots slow nearby enemies without splash damage")
	_check(sim._execute_weapon_hit(torchguard, primary) and nearby.hp < nearby_hp, "Wider flame jets hit units outside the original splash width")

func _test_coop_fighter_switching() -> void:
	var fighter: Dictionary = sim.spawn_unit("kestrel_interceptor", 1, Vector2(190, 266))
	_check(sim.fighter_mode_block_reason(fighter, "fighter_assault").is_empty(), "The co-op fixture has a clear landing site")
	battle.selected_tags.assign([fighter.tag])
	var key := InputEventKey.new()
	key.pressed = true
	for _cycle in range(2):
		for landing in [true, false]:
			var ability := "fighter_assault" if landing else "fighter_intercept"
			var button := _card_button(ability)
			_check(not button.is_empty() and button.blocked.is_empty(),
				"Vale's selected Kestrel can use %s immediately (%s)" % [ability, button.get("blocked", "button absent")])
			key.keycode = KEY_D if landing else KEY_E
			battle._handle_hotkey(key)
			_check(fighter.get("fighter_mode_until") == sim.tick + 16, "Co-op mode shifts take a quarter second")
			sim.step_ticks(16)
			_check(fighter.unit_type == ("kestrel_assault" if landing else "kestrel_interceptor")
				and fighter.abilities.has("vale_afterburners"), "Mode switch preserves the Kestrel tag and Vale's Afterburners")

func _test_neral_waystone_roster() -> void:
	var coop := root.get_node("RTSCoop")
	var commanders := {"1": {"commander_id": "hierarch_neral"}, "2": {"commander_id": "marshal_vale"}}
	if not coop.start_match("medium", 0, 501, false, commanders):
		_check(false, "The Waystone fixture can start a Neral co-op match")
		return
	sim.paused = true
	var bank: Dictionary = sim.players[1]
	bank.crystal = 1000
	bank.aether = 1000
	sim.spawn_unit("resonator", 1, Vector2(203, 400))
	sim.spawn_unit("canticle_archive", 1, Vector2(203, 407))
	sim.spawn_unit("aegis_relay", 1, Vector2(212, 407))
	var waystone: Dictionary = sim.spawn_unit("waystone", 1, Vector2(208, 400))
	battle.selected_tags.assign([waystone.tag])
	var expected := ["sunblade", "skirmisher", "aegis_warden", "storm_scribe"]
	var unsupported := ["spire_walker", "lumen_carrier", "farsight_wisp", "veilseeker", "crownspire"]
	var stock := Vector2i(bank.crystal, bank.aether)
	for unit in unsupported:
		_check(not sim.issue_command([waystone.tag], "train_" + unit).ok, "Neral's Waystone rejects " + unit)
	_check(waystone.production_queue.is_empty() and Vector2i(bank.crystal, bank.aether) == stock,
		"Rejected Waystone orders leave the queue and resources alone")
	var roster := expected.duplicate()
	roster.sort()
	for stale in [false, true]:
		if stale:
			waystone.abilities = ["train_spire_walker", "train_crownspire", "rally"]
		var training: Array = battle.get_card_buttons().filter(func(button): return button.ability_id.begins_with("train_"))
		var visible := training.map(func(button): return button.def.unit)
		visible.sort()
		_check(visible == roster, "Neral's Waystone shows only its Co-op roster (stale abilities: %s)" % stale)
		_check(not _card_button("rally").is_empty(), "Neral's Waystone retains its rally command")
	for unit in expected:
		_click_card(_card_button("train_" + unit))
	var queued: Array = waystone.production_queue.map(func(job): return job.unit_type)
	_check(queued == expected, "All four Neral Waystone units can be queued from the command card")
	coop.leave()

func _check_shortage(workshop: Dictionary, message: String) -> void:
	var button := _card_button("train_howitzer")
	_check(not button.is_empty() and not button.get("dimmed", true), "The unit button stays bright with " + message)
	var error_dings: int = audio.sfx_counts.get("ui_error", 0)
	_click_card(button)
	_check(int(audio.sfx_counts.get("ui_error", 0)) == error_dings + 1, "A shortage plays the error ding")
	_check(workshop.production_queue.is_empty(), "A shortage leaves the production queue empty")
	_check(battle.messages.any(func(entry): return entry.text == message and entry.kind == "error"), message)

func _card_button(id: String) -> Dictionary:
	for button in battle.get_card_buttons():
		if button.ability_id == id:
			return button
	return {}

func _click_card(button: Dictionary) -> void:
	if button.is_empty():
		return
	if battle.hud:
		_click(MOUSE_BUTTON_LEFT, button.rect.get_center(), false)
	else:
		battle._trigger_card_button(button)

func _click_bunker(bunker: Dictionary, shift: bool) -> void:
	if battle.world_3d:
		battle.world_3d.set_focus(bunker.pos, 46.0)
		_click(MOUSE_BUTTON_RIGHT, battle.world_to_screen(bunker.pos, battle.unit_height(bunker) * 0.4), shift)
	else:
		battle._issue_smart_right_click(bunker.pos, shift)

func _click(button: MouseButton, point: Vector2, shift: bool, ctrl: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = point
	event.pressed = true
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	battle._unhandled_input(event)

func _check(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
