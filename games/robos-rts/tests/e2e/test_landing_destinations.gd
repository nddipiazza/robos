extends SceneTree

var sim: Node
var battle: Node
var failures: Array[String] = []
var selected: Array[int] = []

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	# Campaign rules enable Colony Hub relocation.
	sim.start_campaign(sim.Campaign.REDSTONE, "normal")
	sim.load_scenario_dict({"paused": true, "map": {"width": 100, "height": 80},
		"players": {"1": {"crystal": 1000, "aether": 1000}},
		"units": [{"id": "hub", "type": "colony_hub", "x": 20, "y": 25},
			{"id": "hall", "type": "muster_hall", "x": 20, "y": 50},
			{"type": "rifleman", "x": 55, "y": 25}, {"type": "rifleman", "x": 55, "y": 50}]})
	var hub: Dictionary = sim.units.values().filter(func(unit): return unit.id == "hub")[0]
	var hall: Dictionary = sim.units.values().filter(func(unit): return unit.id == "hall")[0]
	var mineral: Dictionary = sim.spawn_resource("crystal_field", Vector2(60, 16))
	sim._rebuild_astar_grid()
	sim._refresh_vision()
	check(sim.issue_command([hub.tag, hall.tag], "lift").ok, "Both structures lift off")
	sim.step_ticks(128)
	var tight: Vector2 = mineral.pos + Vector2(0, hub.radius + mineral.radius + 1.0)
	var clear_site := Vector2(60, 28)
	check(not sim.can_place_structure("colony_hub", tight), "New hubs preserve the mineral worker lane")
	check(sim.can_place_structure("silo", tight), "Mineral exclusion is specific to resource depots")
	check(not sim.issue_command([hub.tag], "land", tight).ok and hub.orders.is_empty(), "Hubs reject landing too close to minerals")
	check(sim.issue_command([hub.tag], "land", clear_site).ok, "A properly spaced Hub landing is accepted")
	var hall_site := Vector2(60, 50)
	check(sim.issue_command([hall.tag], "land_research_module", hall_site).ok, "Hall accepts a landing with a Research Module")
	if DisplayServer.get_name() != "headless":
		battle = load("res://scenes/RTSMain.tscn").instantiate()
		root.add_child(battle)
		await process_frame
		await process_frame
		battle._focus_camera(Vector2(52, 37), 58)
		battle.selected_tags.clear()
		battle.pending_ability = ""
		battle._update_landing_preview()
		battle.world_3d.sync_3d_entities(selected, 0.016)
		var ghosts: Dictionary = battle.world_3d.landing_orders
		check(ghosts.size() == 2, "Committed silhouettes persist without a selected building or targeting cursor")
		for unit in [hub, hall]:
			check(ghosts.has(unit.tag) and ghosts[unit.tag].visible, "Each relocating structure has a visible destination")
			if ghosts.has(unit.tag):
				var point: Vector2 = unit.orders[0].target_pos
				check(ghosts[unit.tag].position.is_equal_approx(Vector3(point.x, 0, point.y)), "Silhouette stays at its destination, not under the flying structure")
		if ghosts.has(hall.tag):
			check(ghosts[hall.tag].get_child_count() == 2, "Attachment landing includes both hull and attachment")
		await process_frame
		var output := OS.get_environment("RTS_LANDING_SCREENSHOT")
		if not output.is_empty():
			await process_frame
			root.get_texture().get_image().save_png(output)
	sim.issue_command([hall.tag], "stop")
	if battle != null:
		battle.world_3d.sync_3d_entities(selected, 0.016)
		check(not battle.world_3d.landing_orders.has(hall.tag), "Stop removes the canceled landing silhouette")
	for _tick in 2000:
		if hub.flight_height <= 0.0:
			break
		sim.step_ticks(1)
	check(hub.flight_height == 0.0 and hub.pos.distance_to(clear_site) < 0.1, "The Hub completes a valid landing")
	if battle != null:
		battle.world_3d.sync_3d_entities(selected, 0.016)
		check(battle.world_3d.landing_orders.is_empty(), "Touchdown removes the completed silhouette")
		battle.queue_free()
		await process_frame
	print("Landing destinations: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))
