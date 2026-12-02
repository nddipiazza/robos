extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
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
	print("Selection HUD layout: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		printerr("FAIL: ", label)
