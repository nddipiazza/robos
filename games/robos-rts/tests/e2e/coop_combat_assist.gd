extends SceneTree

## Fixed-tick co-op combat fixtures. Use --write-movie and --fixed-fps 30 for video.
const FPS := 30
const LEAD_FRAMES := FPS
const TAIL_FRAMES := FPS
const BATTLE_SECONDS := 14
const FRONT := Vector2(54, 40)
const ENEMY := Vector2(67, 40)

var sim: Node
var battle: Node
var caption: Label
var label := "Baseline"
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.startup_complete = true
	sim.rts_mode = "human"
	root.get_node("RTSAudio").muted = true
	root.get_node("RTSMusic").volume_percent = 0
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		label = args[0]
	if DisplayServer.get_name() != "headless":
		battle = load("res://scenes/RTSMain.tscn").instantiate()
		root.add_child(battle)
		current_scene = battle
		battle.hover_override = Vector2(root.size) * 0.5
		battle.hud.free()
		battle.hud = null
		battle.health_bar_mode = 1
		var overlay := CanvasLayer.new()
		overlay.layer = 110
		root.add_child(overlay)
		caption = Label.new()
		caption.position = Vector2(26, 21)
		caption.add_theme_font_size_override("font_size", 30)
		caption.add_theme_constant_override("outline_size", 9)
		caption.add_theme_color_override("font_outline_color", Color("#111722"))
		overlay.add_child(caption)

	for scenario in ["melee-reserves", "allied-reinforcements", "shielded-vanguard", "orders-and-distance", "dense-firing-line"]:
		await _run_fixture(scenario)
	for failure in failures:
		printerr(failure)
	quit(0 if failures.is_empty() else 1)

func _lineup(scenario: String) -> Array[Dictionary]:
	var setup: Array[Dictionary] = []
	match scenario:
		"melee-reserves":
			_add_rank(setup, "front", "rifleman", 1, FRONT, 3)
			_add_rank(setup, "reserve", "sunblade", 1, FRONT - Vector2(8, 0), 6)
			_add_rank(setup, "enemy", "rifleman", 3, ENEMY, 5)
		"allied-reinforcements":
			_add_rank(setup, "front", "rifleman", 1, FRONT, 3)
			_add_rank(setup, "partner", "sunblade", 2, FRONT - Vector2(8, 0), 5)
			_add_rank(setup, "enemy", "rifleman", 3, ENEMY, 5)
		"shielded-vanguard":
			_add_rank(setup, "front", "sunblade", 2, FRONT, 3, "hold_position")
			_add_rank(setup, "reserve", "sunblade", 2, FRONT - Vector2(8, 0), 6)
			_add_rank(setup, "enemy", "breacher", 3, ENEMY + Vector2(2, 0), 4)
		"orders-and-distance":
			_add_rank(setup, "front", "rifleman", 1, FRONT, 3)
			_add_rank(setup, "reserve", "sunblade", 2, FRONT - Vector2(8, 0), 3)
			_add_rank(setup, "hold", "sunblade", 2, FRONT - Vector2(6, 5), 2, "hold_position")
			_add_rank(setup, "move", "sunblade", 2, FRONT - Vector2(6, -5), 2, "move")
			_add_rank(setup, "distant", "sunblade", 2, FRONT - Vector2(19, 0), 2)
			_add_rank(setup, "enemy", "rifleman", 3, ENEMY, 5)
		"dense-firing-line":
			_add_rank(setup, "front", "rifleman", 1, FRONT, 12)
			_add_rank(setup, "reserve", "sunblade", 1, FRONT - Vector2(8, 0), 14)
			_add_rank(setup, "partner", "sunblade", 2, FRONT - Vector2(8, 0) + Vector2(0, 2), 13)
			_add_rank(setup, "enemy", "rifleman", 3, ENEMY - Vector2(1, 0), 18)
	return setup

func _add_rank(setup: Array[Dictionary], group: String, kind: String, owner: int, center: Vector2,
		count: int, command := "") -> void:
	var rows := mini(count, 7)
	for index in range(count):
		var position := center + Vector2(index / rows * 2.8 * (-1 if owner < 3 else 1),
			(index % rows - (rows - 1) * 0.5) * 3.0)
		setup.append({"id": "%s-%02d" % [group, index + 1], "type": kind, "owner": owner,
			"x": position.x, "y": position.y, "command": command if owner < 3 else "hold_position"})

func _run_fixture(scenario: String) -> void:
	var setup := _lineup(scenario)
	sim.load_scenario_dict({
		"name": scenario.capitalize(), "seed": 501, "paused": true, "fog_of_war": false, "decor": false,
		"map": {"width": 112, "height": 80}, "units": setup,
		"players": {"1": {"faction": "humans"}, "2": {"faction": "aliens"}, "3": {"faction": "humans"}},
	})
	# Use co-op allegiances on an isolated map with no mission win or loss trigger.
	sim.match_state = {"mode": "coop", "status": "fixture"}
	var roster: Array[Dictionary] = []
	for unit: Dictionary in sim.units.values():
		roster.append({"unit": unit, "last_pos": unit.pos, "idle_ticks": 0, "alive_ticks": 0})
	for index in range(setup.size()):
		var command: String = setup[index].command
		if command.is_empty():
			continue
		var unit: Dictionary = roster[index].unit
		if not sim.issue_command([unit.tag], command, unit.pos - Vector2(22, 0)).ok:
			failures.append("%s rejected %s for %s" % [scenario, command, unit.id])

	var first_frame := Engine.get_frames_drawn()
	if battle != null:
		battle.world_3d.set_focus(Vector2(52, 41), 49.0 if scenario == "dense-firing-line" else 42.0)
		battle.banner_ttl = 0.0
		_update_caption(scenario, 0, [0, 0])
		for frame in range(LEAD_FRAMES):
			await process_frame
	for frame in range(BATTLE_SECONDS * FPS):
		var target_tick := (frame + 1) * 64 / FPS
		while sim.tick < target_tick:
			sim.step_ticks(1)
			_measure_tick(roster)
		if battle != null:
			_update_caption(scenario, sim.tick, _losses(roster))
			await process_frame

	var losses := _losses(roster)
	var damage := [0.0, 0.0]
	var units_out: Array[Dictionary] = []
	for entry in roster:
		var unit: Dictionary = entry.unit
		var side := 1 if int(unit.owner) == 3 else 0
		damage[side] += float(unit.damage_dealt)
		units_out.append({"id": unit.id, "type": unit.unit_type, "owner": unit.owner, "side": "B" if side else "A",
			"lost": not sim.units.has(unit.tag), "damage": unit.damage_dealt, "idle_ticks": entry.idle_ticks,
			"alive_ticks": entry.alive_ticks, "distance": entry.get("distance", 0.0)})
	if sim.tick != BATTLE_SECONDS * 64 or damage[1] <= 0.0:
		failures.append("%s did not complete the fixed battle window under fire" % scenario)
	if battle != null:
		for frame in range(TAIL_FRAMES):
			await process_frame
	print("ASSIST_FIXTURE ", JSON.stringify({"scenario": scenario, "start_frame": first_frame,
		"frames": LEAD_FRAMES + BATTLE_SECONDS * FPS + TAIL_FRAMES, "tick_rate": 64,
		"ticks": sim.tick, "losses": losses, "damage": damage, "units": units_out}))

func _measure_tick(roster: Array[Dictionary]) -> void:
	for entry in roster:
		var unit: Dictionary = entry.unit
		if not sim.units.has(unit.tag):
			continue
		entry.alive_ticks += 1
		var movement: float = unit.pos.distance_to(entry.last_pos)
		entry["distance"] = entry.get("distance", 0.0) + movement
		if movement < 0.015 and unit.attack_state == "idle":
			entry.idle_ticks += 1
		entry.last_pos = unit.pos

func _losses(roster: Array[Dictionary]) -> Array:
	var losses := [0, 0]
	for entry in roster:
		if not sim.units.has(entry.unit.tag):
			losses[1 if int(entry.unit.owner) == 3 else 0] += 1
	return losses

func _update_caption(scenario: String, tick: int, losses: Array) -> void:
	caption.text = "%s  /  %s\nA (starts left) lost %d   •   B (starts right) lost %d   •   %.1f s" % [
		label, scenario.capitalize(), losses[0], losses[1], float(tick) / 64.0]
