extends SceneTree

var sim: Node
var session: Node

func _initialize() -> void:
	call_deferred("_run")

func _wait(condition: Callable, description: String, seconds: int = 15) -> bool:
	var limit := Time.get_ticks_msec() + seconds * 1000
	while not condition.call():
		if Time.get_ticks_msec() >= limit:
			push_error(description)
			return false
		await process_frame
	return true

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	session = root.get_node("RTSCoop")
	var invite := OS.get_environment("ROBOS_TEST_GAME_INVITE")
	var args := OS.get_cmdline_user_args()
	var expected_seat := int(args[0]) if not args.is_empty() else 0
	if not session.join_hosted(invite):
		push_error("Hosted test needs a validly formatted invite.")
		quit(1)
		return
	if expected_seat == 0:
		var rejected := await _wait(func(): return not session.active(), "The worker did not reject an invalid invite.")
		rejected = rejected and "Seat invite is invalid" in session.status
		if rejected:
			print("PASS: dedicated worker rejected an invalid seat invite.")
		quit(0 if rejected else 1)
		return
	var ok := await _play(expected_seat)
	session.leave()
	quit(0 if ok else 1)

func _play(expected_seat: int) -> bool:
	if not await _wait(func(): return session.ready_to_play and sim.tick > 0, "The server never started an authoritative match."):
		return false
	if session.seat() != expected_seat or not sim.remote_replica or sim.match_state.intensity != 6:
		push_error("The worker did not assign the requested seat and host settings.")
		return false
	if sim.terrain_style != "basalt" or sim.cliff_polygons.size() < 4 or not sim.water_polygons.is_empty():
		push_error("The hosted client did not load the revised defensive basin layout.")
		return false
	var halls: Dictionary = {}
	for unit in sim.units.values():
		if unit.unit_type == "muster_hall":
			halls[unit.owner] = unit.tag
	session.issue_order(halls.values(), "train_rifleman", Vector2.ZERO, 0, "", false)
	var both_paid := func(): return halls.values().all(func(tag): return sim.units[tag].production_queue.size() == 1)
	if not await _wait(both_paid, "Both seats should train exactly one unit from independently validated commands."):
		return false
	if not await _wait(func(): return sim.match_state.wave >= 1, "The dedicated server never launched the first wave.", 45):
		return false
	if expected_seat == 2:
		session.surrender()
	if not await _wait(func(): return sim.match_state.get("reason") == "surrender", "Both clients should receive the shared result."):
		return false
	print("PASS: dedicated seat %d validated commands, replicated wave %d and received surrender." % [expected_seat, sim.match_state.wave])
	return true
