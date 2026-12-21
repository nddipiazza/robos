extends SceneTree

# Focused, paused version of the co-op mission's SW breach check. Running with a
# window records the battlefield. In headless mode it still checks the trace.
const SCENARIO := "res://scenarios/lantern-vault-ravine.jsonld"
const REPORT := "res://tests/e2e/reports/lantern-vault-sw-ramp"
const ROCK_IDS := ["sw_west_lane_rock", "sw_east_lane_rock"]
const ENTRY := Vector2(24, 456)
const GATE_CENTER := Vector2(173, 307)
const PLATEAU_PROBE := Vector2(189, 291)

var sim: Node
var failures: Array[String] = []
var gates: Dictionary = {}
var first_hits: Dictionary = {}
var destroyed: Dictionary = {}
var samples: Array[Dictionary] = []
var checkpoints: Dictionary = {}
var lead_tag := 0
var lead_type := ""
var lead_weapon := ""

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.startup_complete = true
	var scenario: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCENARIO))
	scenario.merge({"seed": 81, "difficulty": "brutal", "intensity": 0, "paused": true}, true)
	var result: Dictionary = sim.load_scenario_dict(scenario)
	if not result.ok:
		printerr(result)
		quit(1)
		return
	for unit: Dictionary in sim.units.values():
		if unit.id in ROCK_IDS:
			gates[unit.id] = unit.tag
	if gates.size() != ROCK_IDS.size():
		printerr("Expected both southwest rock piles: ", gates)
		quit(1)
		return

	var rendered := DisplayServer.get_name() != "headless"
	if rendered:
		var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
		root.add_child(battle)
		current_scene = battle
		battle.match_menu.edge_scroll = false
		battle._focus_camera(GATE_CENTER, 86.0)
		await process_frame
	var output := ProjectSettings.globalize_path(REPORT)
	var directory_error := DirAccess.make_dir_recursive_absolute(output)
	if directory_error != OK:
		printerr("Cannot create trace report directory: ", error_string(directory_error))
		quit(1)
		return

	sim.rock_attacked.connect(_on_rock_attacked)
	sim.weapon_attack.connect(_on_weapon_attack)
	sim.unit_destroyed.connect(_on_unit_destroyed)

	var temple: Dictionary = sim.units[sim.match_state.temple_tag]
	var wave_at := int(sim.match_state.next_wave_at)
	sim.coop_mission.seek_clock(sim, float(wave_at) - 1.0)
	var before := _route_to(temple.pos)
	_check(not before.connected, "The live rock footprints close the SW ground path")
	await _checkpoint("sealed", rendered, output)

	var route_open := false
	var first_gap_route: Dictionary = {}
	var open_route: Dictionary = {}
	var finish_tick: int = sim.tick + 48 * sim.TICK_RATE
	while sim.tick < finish_tick:
		sim.step_ticks(1)
		var sample := _sample()
		if sim.tick % 8 == 0:
			samples.append(sample)
		if first_hits.size() > 0 and not checkpoints.has("first-hit"):
			await _checkpoint("first-hit", rendered, output)
		if destroyed.size() == 1 and not checkpoints.has("first-fall"):
			await _checkpoint("first-fall", rendered, output)
		if destroyed.size() == 1 and first_gap_route.is_empty() and not sim.nav_dirty:
			first_gap_route = _route_to(temple.pos)
			first_gap_route["tick"] = sim.tick
		if destroyed.size() == ROCK_IDS.size() and not route_open and not sim.nav_dirty:
			open_route = _route_to(temple.pos)
			route_open = open_route.connected
			if route_open:
				await _checkpoint("route-open", rendered, output)
		if route_open and sample.lead != null and sample.lead.gate_distance >= GATE_CENTER.distance_to(PLATEAU_PROBE):
			await _checkpoint("crossed", rendered, output)
			break

	sim.rock_attacked.disconnect(_on_rock_attacked)
	sim.weapon_attack.disconnect(_on_weapon_attack)
	sim.unit_destroyed.disconnect(_on_unit_destroyed)
	for id in ROCK_IDS:
		_check(first_hits.has(id) and destroyed.has(id), "%s took damage and was destroyed" % id)
		if first_hits.has(id) and destroyed.has(id):
			var elapsed: int = destroyed[id] - first_hits[id]
			_check(elapsed > 0 and elapsed <= 6 * sim.TICK_RATE,
				"%s broke within six game seconds of first contact" % id)
	_check(route_open, "A ground route from the SW entry reaches the temple after the breach")
	_check(checkpoints.has("crossed") and sim.match_state.wave == 1,
		"The raider that first hit a gate reaches the plateau during Wave 1")

	var report := {
		"seed": scenario.seed, "difficulty": scenario.difficulty, "tick_rate": sim.TICK_RATE,
		"wave_at": wave_at, "lead_tag": lead_tag, "lead_type": lead_type, "lead_weapon": lead_weapon,
		"first_hits": first_hits, "destroyed": destroyed, "checkpoints": checkpoints,
		"route_before": before, "route_after_first_fall": first_gap_route, "route_after": open_route,
		"samples": samples, "failures": failures,
	}
	var file := FileAccess.open(output.path_join("trace.json"), FileAccess.WRITE)
	if file == null:
		printerr("Cannot write trace.json: ", FileAccess.get_open_error())
		quit(1)
		return
	file.store_string(JSON.stringify(report, "  ") + "\n")
	file.close()
	print("Southwest ramp trace: ", output)
	quit(0 if failures.is_empty() else 1)

func _route_to(goal: Vector2) -> Dictionary:
	var grid: AStarGrid2D = sim.astar_grid
	var first: Vector2i = sim._find_nearest_walkable_cell(grid, ENTRY, goal)
	var last: Vector2i = sim._find_nearest_walkable_cell(grid, goal, goal)
	var complete := grid.get_point_path(first, last)
	var smoothed: Array = sim.compute_smooth_path(ENTRY, goal, 0.85)
	var end_gap: Variant = null if smoothed.is_empty() else goal.distance_to(smoothed[-1])
	return {
		"connected": not complete.is_empty(), "grid_points": complete.size(),
		"smoothed_points": smoothed.size(), "endpoint_gap": end_gap,
	}

func _sample() -> Dictionary:
	var hp: Dictionary = {}
	for id in ROCK_IDS:
		hp[id] = float(sim.units.get(gates[id], {}).get("hp", 0.0))
	var lead: Dictionary = sim.units.get(lead_tag, {})
	var lead_sample: Variant = null
	if not lead.is_empty():
		var pos: Vector2 = lead.pos
		var order: Dictionary = {} if lead.orders.is_empty() else lead.orders[0]
		var goal: Vector2 = order.get("target_pos", Vector2.ZERO)
		lead_sample = {
			"x": pos.x, "y": pos.y, "height": sim.get_elevation_at(pos),
			"gate_distance": (pos - GATE_CENTER).dot(Vector2(1, -1).normalized()),
			"order": order.get("type", ""), "goal": [goal.x, goal.y],
		}
	return {
		"tick": sim.tick, "hp": hp, "lead": lead_sample, "nav_revision": sim._navigation_revision,
	}

func _checkpoint(name: String, rendered: bool, output: String) -> void:
	checkpoints[name] = _sample()
	if rendered:
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var lead: Dictionary = sim.units.get(lead_tag, {})
		if not lead.is_empty():
			var screen: Vector2 = current_scene.world_to_screen(lead.pos, 0.8)
			var pixel := screen * Vector2(image.get_size()) / root.get_visible_rect().size
			checkpoints[name]["lead_pixel"] = [pixel.x, pixel.y]
		var error := image.save_png(output.path_join(name + ".png"))
		_check(error == OK, "Saved %s screenshot" % name)

func _on_rock_attacked(tag: int, owner: int, _position: Vector2) -> void:
	var id: Variant = gates.find_key(tag)
	if owner == 3 and id != null and sim.units.has(tag) and not first_hits.has(id):
		first_hits[id] = sim.tick

func _on_weapon_attack(attacker: Dictionary, target: Dictionary, weapon: Dictionary, _hit_shields: bool) -> void:
	if lead_tag == 0 and attacker.get("coop_wave_id", 0) == 1 and target.id in ROCK_IDS:
		lead_tag = attacker.tag
		lead_type = attacker.unit_type
		lead_weapon = str(weapon.get("name", ""))

func _on_unit_destroyed(unit: Dictionary) -> void:
	if unit.id in ROCK_IDS:
		destroyed[unit.id] = sim.tick

func _check(condition: bool, message: String) -> void:
	print(("%s " % ("PASS" if condition else "FAIL")) + message)
	if not condition:
		failures.append(message)
