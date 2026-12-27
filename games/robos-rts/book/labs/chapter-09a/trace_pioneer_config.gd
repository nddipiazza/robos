extends SceneTree

var first_pioneer: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var data := root.get_node("RTSData")
	var sim := root.get_node("SimEngine")
	sim.rts_mode = "backend"
	var worker_id: String = data.faction_info.humans.worker
	var definition: Dictionary = data.get_unit_def(worker_id)
	print("Catalog: id=%s speed=%.1f crystal_cost=%d cost_type=%s" % [
		definition.id, definition.speed, definition.crystal_cost, type_string(typeof(definition.crystal_cost))])

	sim.unit_spawned.connect(_remember_first_pioneer)
	var match_result: Dictionary = sim.start_skirmish("frontier-hunters", {
		"seed": 81, "player_faction": "humans", "ai_faction": "humans",
	})
	if not match_result.ok or first_pioneer.is_empty():
		printerr("The Frontier Hunters skirmish did not spawn a player-one Pioneer.")
		quit(1)
		return

	var unit: Dictionary = sim.units[first_pioneer.tag]
	var order: Dictionary = unit.orders[0] if not unit.orders.is_empty() else {}
	print("Spawn signal: id=%s tag=%d owner=%d tick=%d" % [
		first_pioneer.id, first_pioneer.tag, first_pioneer.owner, first_pioneer.tick])
	print("Live: %s speed=%.1f hp=%.0f radius=%.2f order=%s" % [
		unit.id, unit.speed, unit.hp, unit.radius, order.get("type", "none")])
	var ok: bool = unit.speed == definition.speed and unit.hp == definition.max_hp and order.get("type") == "harvest"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture=") and ok:
			ok = await _capture(sim, unit, arg.trim_prefix("--capture="))
	print("PASS" if ok else "FAIL: Live Pioneer did not match the catalog and startup order.")
	quit(0 if ok else 1)


func _remember_first_pioneer(unit: Dictionary) -> void:
	if first_pioneer.is_empty() and unit.owner == 1 and unit.unit_type == "pioneer":
		first_pioneer = {"id": unit.id, "tag": unit.tag, "owner": unit.owner, "tick": root.get_node("SimEngine").tick}


func _capture(sim: Node, unit: Dictionary, path: String) -> bool:
	if DisplayServer.get_name() == "headless":
		printerr("Use graphical Godot for --capture.")
		return false
	sim.paused = true
	var battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	battle.match_menu.edge_scroll = false
	battle._focus_camera(unit.pos, 28.0)
	battle._select_tags([unit.tag])
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image().save_png(path) == OK
