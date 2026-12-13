extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const LadderRules = preload("res://scripts/engine/RTSLadderRules.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Selection HUD layout check needs a rendered window")
		quit(1)
		return
	await process_frame
	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	sim.start_campaign(Campaign.PROPHECY, "normal")
	sim.paused = true
	sim.campaign.cue = {}
	var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	await process_frame
	battle.campaign_hud.skip_cinematic()
	var old: Node = battle.hud
	battle.remove_child(old)
	old.free()
	var hud = load("res://tests/e2e/SelectionHudProbe.gd").new()
	hud.main = battle
	battle.hud = hud
	battle.add_child(hud)
	var hero: Dictionary = sim.units.values().filter(func(unit): return unit.unit_type == "seer_neral")[0]
	hero.hp = 162
	hero.shields = 91
	var cases: Array[Dictionary] = [{"name": "neral", "unit": hero}]
	for type in ["triage_specialist", "farsight_wisp", "colony_hub", "muster_hall", "field_bunker", "fleet_carrier"]:
		cases.append({"name": type, "unit": sim.spawn_unit(type, 1, hero.pos + Vector2(12, 8))})
	var hall: Dictionary = cases[4].unit
	var attachment: Dictionary = sim.spawn_unit("fabrication_module", 1, hall.pos + sim.ATTACHMENT_PAD_OFFSET)
	sim._link_production_attachment(hall, attachment)
	for index in 5:
		hall.production_queue.append({"unit_type": "rifleman", "progress": 4.0 if index < 2 else 0.0, "total_time": 25.0})
	var stressed: Dictionary = hero.duplicate(true)
	stressed.tag = -999
	stressed.id = "layout_stress"
	stressed.name = "Seer Neral with an unusually long expedition title"
	stressed["support"] = cases[1].unit.support.duplicate(true)
	stressed.support.max_energy = 200.0
	stressed["support_target_tag"] = 0
	stressed.energy = 100
	stressed.detection_radius = 20
	stressed.hold_fire = true
	stressed.systems_jammed_until = sim.tick + 640
	stressed.armor_breaker_until = sim.tick + 640
	stressed.phase_cooldown = 12.0
	sim.units[stressed.tag] = stressed
	cases.append({"name": "neral_statuses", "unit": stressed})
	var output := "res://tests/e2e/reports/selection-hud-layout"
	DirAccess.make_dir_recursive_absolute(output)
	for resolution in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		root.size = resolution
		for fixture in cases:
			battle._select_tags([fixture.unit.tag])
			battle._focus_camera(hero.pos, 40)
			for frame in 16:
				await process_frame
			await RenderingServer.frame_post_draw
			var context := "%s at %dx%d" % [fixture.name, resolution.x, resolution.y]
			_check(not hud.records.is_empty(), context + " rendered its selection")
			for index in hud.records.size():
				var record: Dictionary = hud.records[index]
				_check(battle.SEL_PANEL.encloses(record.rect), context + " clips: " + record.label)
				for other in hud.records.slice(index + 1):
					_check(not record.rect.grow(-0.5).intersects(other.rect.grow(-0.5)),
						context + " overlaps: " + record.label + " / " + other.label)
			if fixture.name.begins_with("neral"):
				_check(not hud.records.any(func(record): return record.label in ["Production", "Research"]), context + " has no production UI")
				_check(hud.records.any(func(record): return record.label.begins_with("Cloaked expedition")), context + " retains the hero description")
			if fixture.name in ["neral", "neral_statuses", "muster_hall"]:
				root.get_texture().get_image().save_png(output.path_join("%s-%dx%d.png" % [fixture.name, resolution.x, resolution.y]))
	await _check_fps_health(hud)
	await _check_combat_upgrades(sim, battle, hud)
	await _check_coop_partner_progress(sim, battle, hud)
	print("Selection HUD layout: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _check_fps_health(hud: Node) -> void:
	_check(hud.fps_readout.get("value", -1) == hud.live_fps, "The resource bar shows the live render frame rate")
	_check(hud._fps_region.end.x < hud._resource_regions.crystal.position.x, "The FPS meter sits beside the crystal counter")
	var readings := [
		{"fps": 55, "color": Color("#4ade80"), "fill": 55.0 / 60.0},
		{"fps": 54, "color": hud.C_GOLD, "fill": 0.9},
		{"fps": 30, "color": hud.C_GOLD, "fill": 0.5},
		{"fps": 29, "color": hud.C_RED, "fill": 29.0 / 60.0},
		{"fps": 144, "color": Color("#4ade80"), "fill": 1.0},
	]
	for reading in readings:
		hud.test_fps = reading.fps
		await process_frame
		await RenderingServer.frame_post_draw
		_check(hud.fps_readout.get("value") == reading.fps and hud.fps_readout.get("color") == reading.color
			and is_equal_approx(float(hud.fps_readout.get("fill", -1.0)), reading.fill),
			"The FPS meter displays the expected reading, color, and fill at %d FPS" % reading.fps)
	hud.test_fps = -1

func _check_combat_upgrades(sim: Node, battle: Node, hud: Node) -> void:
	sim.load_scenario_dict({"ruleset": LadderRules.ID, "paused": true, "decor": false, "map": {"width": 100, "height": 80}})
	var breacher: Dictionary = sim.spawn_unit("breacher", 1, Vector2(35, 40))
	var atlas: Dictionary = sim.spawn_unit("atlas_walker", 1, Vector2(40, 40))
	var workshop: Dictionary = sim.spawn_unit("workshop", 1, Vector2(50, 40))
	battle._select_tags([breacher.tag])
	await process_frame
	await RenderingServer.frame_post_draw
	_check(hud.records.any(func(record): return record.label == "Attack · Lv 0"), "Unupgraded attack shows level zero")
	_check(hud.records.any(func(record): return record.label == "10 +0"), "Unupgraded attack shows its base damage")
	var upgrades: Dictionary = sim.players[1].upgrades
	upgrades.merge({"infantry_weapons": 2, "infantry_armor": 3, "vehicle_weapons": 1, "vehicle_plating": 2,
		"reinforced_structure_armor": 1}, true)
	var cases := [
		{"unit": breacher, "labels": ["Attack · Lv 2", "10 +2", "Armor · Lv 3", "1 +3", "Breach Charges +12 vs Armored"]},
		{"unit": atlas, "labels": ["Attack · Lv 1", "(30 +3) ×2", "Armor · Lv 2", "1 +2", "Air attack · Lv 1 (6 +1) ×4"]},
		{"unit": workshop, "labels": ["Armor · Lv 1", "%d +2" % int(workshop.armor)]},
	]
	for fixture in cases:
		battle._select_tags([fixture.unit.tag])
		await process_frame
		await RenderingServer.frame_post_draw
		var labels: Array = hud.records.map(func(record): return record.label)
		for label in fixture.labels:
			_check(labels.has(label), "%s displays %s" % [fixture.unit.name, label])
	battle._select_tags([breacher.tag, atlas.tag])
	for cell in hud.selection_cells():
		if cell.tag == breacher.tag:
			battle.hover_override = cell.rect.get_center()
	await process_frame
	await RenderingServer.frame_post_draw
	_check(hud.tooltip_records.has("Attack · Lv 2   10 +2") and hud.tooltip_records.has("Armor · Lv 3   1 +3"),
		"Hovering a portrait in a group shows that unit's attack and armor")
	battle.hover_override = null
	var coop := root.get_node("RTSCoop")
	var commanders := {"1": {"commander_id": "marshal_vale"}, "2": {"commander_id": "hierarch_neral"}}
	var started: bool = coop.start_match("medium", 0, 501, false, commanders)
	_check(started, "Start Vale co-op for the armor refit readout")
	if not started:
		return
	sim.paused = true
	sim.players[1].upgrades.merge({"armor": 1, "torch_suit": 1, "weapons": 2}, true)
	var torchguard: Dictionary = sim.spawn_unit("torchguard", 1, Vector2(190, 265))
	battle._select_tags([torchguard.tag])
	await process_frame
	await RenderingServer.frame_post_draw
	var labels: Array = hud.records.map(func(record): return record.label)
	_check(labels.has("Armor · Lv 1") and labels.has("3 +3"), "Torchguard armor separates regular research and the Tech Lab refit from its base")
	_check(labels.has("Attack · Lv 2") and labels.has("8 +2"), "Co-op Torchguard shows its damage per attack")
	coop.leave()

func _check_coop_partner_progress(sim: Node, battle: Node, hud: Node) -> void:
	var scenario: Dictionary = sim.load_scenario_file("lantern-vault-ravine")
	_check(scenario.ok and sim.is_coop(), "Load the co-op mission for partner inspection")
	if not scenario.ok:
		return
	sim.paused = true
	var hall: Dictionary = sim.spawn_unit("muster_hall", 2, Vector2(221, 264))
	var armory: Dictionary = sim.spawn_unit("field_armory", 1, Vector2(211, 265))
	var site: Dictionary = sim.spawn_unit("workshop", 2, Vector2(225, 277), "ally_construction", 0.6)
	var enemy: Dictionary = sim.spawn_unit("muster_hall", 3, Vector2(209, 277))
	hall.production_queue.append({"unit_type": "rifleman", "progress": 10.0, "total_time": 25.0})
	armory.production_queue.append({"upgrade": "infantry_weapons", "level": 1, "progress": 15.0, "total_time": 30.0})
	enemy.production_queue.assign(hall.production_queue.duplicate(true))
	sim._refresh_vision()
	var cases := [
		{"unit": hall, "viewer": 1, "label": "Production", "fraction": 0.4},
		{"unit": armory, "viewer": 2, "label": "Research", "fraction": 0.5},
		{"unit": site, "viewer": 1, "label": "Under construction", "fraction": 0.6},
		{"unit": enemy, "viewer": 1, "label": "", "fraction": -1.0},
	]
	for fixture in cases:
		var unit: Dictionary = fixture.unit
		battle.local_player = fixture.viewer
		battle._focus_camera(unit.pos, 32.0)
		await process_frame
		var click: Vector2 = battle._unit_screen(unit, battle.unit_height(unit) * 0.4)
		battle._complete_box_selection(click, click, false, false)
		await RenderingServer.frame_post_draw
		_check(battle.selected_tags == [unit.tag], "World click selects %s for seat %d" % [unit.name, fixture.viewer])
		_check(battle.get_card_buttons().is_empty(), "Seat %d has no commands for %s" % [fixture.viewer, unit.name])
		if fixture.label.is_empty():
			_check(not hud.records.any(func(record): return record.label == "Production"), "Enemy production remains hidden")
		else:
			_check(hud.records.any(func(record): return record.label == fixture.label), "Partner HUD shows " + fixture.label)
			_check(hud.records.any(func(record): return is_equal_approx(float(record.get("fraction", -1.0)), fixture.fraction)),
				"Partner HUD shows the actual progress for " + fixture.label)
			if not unit.production_queue.is_empty():
				var cancel_click := InputEventMouseButton.new()
				cancel_click.pressed = true
				cancel_click.button_index = MOUSE_BUTTON_LEFT
				battle._hud_hit(cancel_click, hud._production_rect(0).get_center())
				_check(unit.production_queue.size() == 1, "Clicking the partner's visible queue cannot cancel its job")

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		printerr("FAIL: ", label)
