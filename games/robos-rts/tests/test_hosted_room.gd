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
	var solo_start := args.size() >= 2 and args[0] == "solo"
	var expected_seat := int(args[1] if solo_start else (args[0] if not args.is_empty() else "0"))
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
	var ok := false
	if solo_start:
		ok = await _play_solo_hosted(expected_seat)
	else:
		ok = await _play(expected_seat)
	session.leave()
	quit(0 if ok else 1)

func _play_solo_hosted(expected_seat: int) -> bool:
	if not await _wait(func(): return session.seat() == expected_seat and session.can_start(), "Reserved hosted seat could not request an AI-partner start."):
		return false
	if not session.start_match("brutal_plus", 6):
		push_error("Could not request a solo hosted start with AI partner.")
		return false
	if not await _wait(func(): return session.ready_to_play and sim.tick > 0, "The server never started the solo hosted match."):
		return false
	var ai_seat := 3 - expected_seat
	if sim.match_state.get("ai_seats") != [ai_seat]:
		push_error("Hosted worker did not assign AI engine to empty seat %d." % ai_seat)
		return false
	print("PASS: dedicated seat %d started hosted Brutal+ match immediately with AI partner in seat %d." % [expected_seat, ai_seat])
	return true

func _play(expected_seat: int) -> bool:
	if not await _wait(func(): return session.ready_to_play and sim.tick > 0, "The server never started an authoritative match."):
		return false
	if session.seat() != expected_seat or not sim.remote_replica or sim.match_state.intensity != 6:
		push_error("The worker did not assign the requested seat and host settings.")
		return false
	if sim.terrain_style != "basalt" or sim.map_width != 208.0 or sim.map_height != 200.0 or sim.cliff_polygons.size() < 8 or not sim.water_polygons.is_empty() or int(sim.match_state.get("bonus_total", 0)) != 3:
		push_error("The hosted client did not load the rebuilt 208x200 Lantern Vault layout.")
		return false
	var halls: Dictionary = {}
	for unit in sim.units.values():
		if unit.unit_type == "muster_hall":
			halls[unit.owner] = unit.tag
	session.issue_order(halls.values(), "train_rifleman", Vector2.ZERO, 0, "", false)
	var both_paid := func(): return halls.values().all(func(tag): return sim.units[tag].production_queue.size() == 1)
	if not await _wait(both_paid, "Both seats should train exactly one unit from independently validated commands."):
		return false
	if expected_seat == 2:
		# Seat 2 drops mid-game; Seat 1 must be able to keep playing with AI taking over Seat 2!
		print("PASS: dedicated seat 2 validated commands and disconnected mid-match.")
		return true
	if not await _wait(func(): return sim.match_state.get("ai_seats") == [2] and sim.match_state.status == "playing", "Dedicated server did not keep match running with AI taking over dropped seat 2."):
		return false
	if not await _wait(func(): return sim.match_state.wave >= 1 and sim.match_state.status == "playing", "Remaining seat 1 could not continue playing through wave 1 after partner drop.", 45):
		return false
	print("PASS: dedicated seat 1 continued playing through wave %d with AI partner after seat 2 dropped." % sim.match_state.wave)
	return true
