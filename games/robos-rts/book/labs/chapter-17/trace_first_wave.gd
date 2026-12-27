extends SceneTree

const SCENARIO := "res://scenarios/lantern-vault-ravine.jsonld"

var sim: Node
var warning_ticks := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.rts_mode = "backend"
	var scenario: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCENARIO))
	scenario.merge({"paused": true, "seed": 81, "difficulty": "brutal", "intensity": 0}, true)
	var loaded: Dictionary = sim.load_scenario_dict(scenario)
	if not loaded.ok:
		printerr(loaded)
		quit(1)
		return

	var director = sim.coop_mission
	var event: Dictionary = director.schedule[director.event_cursor]
	var at: float = event.at
	var lane := str(event.spawns[0].lane)
	var expected_lead := 14.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--warning-lead="):
			expected_lead = float(arg.trim_prefix("--warning-lead="))
	sim.notice.connect(_record_warning)
	print("Scheduled: ", at, " seconds, lane ", lane)
	director.seek_clock(sim, at - maxf(expected_lead, 14.0) - 1.0)

	while sim.sim_time < at + 1.0 and sim.match_state.wave == 0:
		sim.step_ticks(1)

	var wave_tick: int = roundi(at * sim.TICK_RATE)
	var warning_tick: int = roundi((at - expected_lead) * sim.TICK_RATE)
	var temple: Dictionary = sim.units.get(sim.match_state.temple_tag, {})
	var raider: Dictionary = _first_attacking_raider()
	var order: Dictionary = {} if raider.is_empty() else raider.orders[0]
	if not raider.is_empty():
		print("First tracked raider: ", raider.unit_type, " #", raider.tag,
			", ", order.type, " toward ", order.target_pos)
	var ok: bool = lane == "SW" and sim.match_state.wave == 1 and sim.tick == wave_tick
	ok = ok and warning_ticks == {1: [warning_tick], 2: [warning_tick]}
	ok = ok and not order.is_empty() and order.target_pos == temple.get("pos", Vector2.INF)
	if ok:
		print("PASS: both seats warned once, wave spawned on schedule and raider marched toward temple.")
	else:
		printerr({"expected_warning_tick": warning_tick, "warnings": warning_ticks,
			"expected_wave_tick": wave_tick, "tick": sim.tick, "lane": lane, "order": order})
	quit(0 if ok else 1)


func _record_warning(seat: int, message: String, _kind: String) -> void:
	if message.begins_with("Incoming assault"):
		if not warning_ticks.has(seat):
			warning_ticks[seat] = []
		warning_ticks[seat].append(sim.tick)
		print("Warning: seat ", seat, ", tick ", sim.tick, ", ", message)


func _first_attacking_raider() -> Dictionary:
	for unit in sim.units.values():
		if unit.get("coop_wave_id", 0) == 1 and not unit.orders.is_empty() and unit.orders[0].type == "attack_move":
			return unit
	return {}
