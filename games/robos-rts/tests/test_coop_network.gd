extends SceneTree

const FIRST_SEED := 723
const SECOND_SEED := 145
const THIRD_SEED := 707

var sim: Node
var session: Node
var deadline: int

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	session = root.get_node("RTSCoop")
	var args := OS.get_cmdline_user_args()
	var port := int(args[1]) if args.size() == 2 else 18197
	var ok := false
	if args.has("--host"):
		ok = await _host(port)
	elif args.has("--guest"):
		ok = await _guest(port)
	elif args.has("--host-drop"):
		ok = await _host_drop(port)
	elif args.has("--guest-survive"):
		ok = await _guest_survive(port)
	else:
		push_error("Pass --host, --guest, --host-drop, or --guest-survive and an optional port.")
	session.leave()
	quit(0 if ok else 1)

func _wait(condition: Callable, message: String, timeout := 15000) -> bool:
	deadline = Time.get_ticks_msec() + timeout
	while not bool(condition.call()):
		if Time.get_ticks_msec() > deadline:
			push_error(message + " " + session.status)
			return false
		await process_frame
	return true

func _check(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
	return condition

func _tag(owner: int, type: String) -> int:
	for unit in sim.units.values():
		if unit.owner == owner and unit.unit_type == type:
			return unit.tag
	return 0

func _host(port: int) -> bool:
	if not _check(session.host(port), "Could not start the two-seat host."):
		return false
	if not _check(session.can_start() and session.guest_id == 0, "Host must be able to start immediately with an AI partner if desired."):
		return false
	if not await _wait(func(): return session.guest_id > 0, "Guest did not join lobby."):
		return false
	if not _check(session.start_match("brutal_plus", 6, FIRST_SEED), "Could not start the first match."):
		return false
	if not await _wait(func(): return session.ready_to_play, "Guest did not finish loading."):
		return false
	var host_hub := _tag(1, "colony_hub")
	var guest_hub := _tag(2, "colony_hub")
	if not _check(session.issue_order([host_hub], "train_pioneer", Vector2.ZERO, 0, "", false).ok, "Host cannot use its Colony Hub."):
		return false
	if not _check(not session.issue_order([guest_hub], "train_pioneer", Vector2.ZERO, 0, "", false).ok, "Host must not control the guest's Colony Hub through the player input path."):
		return false
	if not await _wait(func(): return sim.units[guest_hub].production_queue.size() == 1, "Guest order never reached the host."):
		return false
	if not _check(sim.units[host_hub].production_queue.size() == 1, "The guest queued a unit at the host's hub."):
		return false
	if not _check(sim.players[1].crystal == 0 and sim.players[2].crystal == 0, "Production must charge each seat's 50 starting crystal independently."):
		return false
	if not await _wait(func(): return sim.match_state.get("reason") == "surrender", "Guest surrender did not reach the host."):
		return false
	await create_timer(0.3).timeout
	if not _check(session.start_match("easy", 0, SECOND_SEED), "Could not restart with the same partner."):
		return false
	if not await _wait(func(): return session.ready_to_play, "Guest did not load the new match."):
		return false
	deadline = Time.get_ticks_msec() + 120000
	var last_orders := -1
	var sought_endgame := false
	while sim.match_state.status == "playing" and Time.get_ticks_msec() < deadline:
		if not sought_endgame and sim.sim_time >= 335.0 and sim.match_state.wave >= 1:
			sought_endgame = true
			sim.coop_mission.seek_clock(sim, 1554.0)
		var interval := floori(sim.sim_time / 6.0)
		if interval != last_orders:
			last_orders = interval
			_defend(1)
		sim.step_ticks(256)
		await process_frame
	if not _check(sim.match_state.reason == "temple_activated" and sim.sim_time >= 1560.0, "Both commanders must hold the 26:00 Easy mission. Result %s, wave %d, temple HP %.1f." % [sim.match_state.reason, sim.match_state.wave, sim.match_state.temple_hp]):
		return false
	var surviving_hp: float = sim.match_state.temple_hp
	await create_timer(0.3).timeout
	if not _check(session.start_match("medium", 0, THIRD_SEED), "The lobby could not start another match after victory."):
		return false
	if not await _wait(func(): return session.ready_to_play, "Guest did not enter the third match before dropping."):
		return false
	if not await _wait(func(): return session.guest_id == 0, "Guest did not drop from the third match."):
		return false
	if not _check(sim.match_state.status == "playing" and not sim.paused and session.active(), "Single partner drop must keep the match running for the remaining commander."):
		return false
	var ai := root.get_node("RTSCommanderAI")
	if not _check(ai.is_coop_partner(2) and sim.match_state.get("ai_seats") == [2], "AI engine must take over Seat 2 when the guest drops."):
		return false
	sim.step_ticks(16 * sim.TICK_RATE)
	var p2_units: int = sim.units.values().filter(func(u): return u.owner == 2).size()
	if not _check(sim.match_state.status == "playing" and (p2_units >= 13 and sim.players[2].crystal_collected > 0), "Remaining commander continues alongside the AI partner."):
		return false
	session.leave()
	if not _check(sim.match_state.status == "finished" and sim.match_state.reason == "all_players_disconnected", "When the second partner also drops, the match ends immediately."):
		return false
	print("PASS: two seats defended the full 26:00 holdout with %.1f temple HP, AI took over on partner drop, and game ended when both dropped." % surviving_hp)
	return true

func _guest(port: int) -> bool:
	if not _check(session.join("127.0.0.1", port), "Could not connect to the host."):
		return false
	if not await _wait(func(): return sim.match_state.get("seed") == FIRST_SEED and session.ready_to_play, "First match did not load."):
		return false
	if not _check(session.seat() == 2 and sim.remote_replica and sim.match_state.intensity == 6, "Guest must have seat 2 and the host's Brutal+ settings."):
		return false
	var host_hub := _tag(1, "colony_hub")
	var guest_hub := _tag(2, "colony_hub")
	session.issue_order([host_hub, guest_hub], "train_pioneer", Vector2.ZERO, 0, "", false)
	if not await _wait(func(): return sim.units[host_hub].production_queue.size() == 1 and sim.units[guest_hub].production_queue.size() == 1, "Guest did not receive both production queues."):
		return false
	session.surrender()
	if not await _wait(func(): return sim.match_state.get("reason") == "surrender", "Guest did not receive the same-tick surrender."):
		return false
	if not await _wait(func(): return sim.match_state.get("seed") == SECOND_SEED and session.ready_to_play, "Second match did not load."):
		return false
	if not _check(sim.match_state.mutators.is_empty() and sim.match_state.wave == 0, "The next round must start clean on Easy."):
		return false
	deadline = Time.get_ticks_msec() + 120000
	var last_orders := -1
	while sim.match_state.status == "playing" and Time.get_ticks_msec() < deadline:
		var interval := floori(sim.sim_time / 8.0)
		if interval != last_orders:
			last_orders = interval
			_defend(2)
		await process_frame
	if not _check(sim.match_state.reason == "temple_activated" and sim.player_won(2), "Guest did not receive the shared 26:00 victory."):
		return false
	if not await _wait(func(): return sim.match_state.get("seed") == THIRD_SEED and session.ready_to_play, "Guest did not receive the final lobby restart."):
		return false
	print("PASS: guest orders, restart, state replication and shared victory.")
	return true

func _defend(owner: int) -> void:
	var temple: Vector2 = sim.units[sim.match_state.temple_tag].pos
	var focus: Vector2 = Vector2(198, 280) if sim.sim_time < 525.0 else (temple + (Vector2(-32, -20) if owner == 1 else Vector2(28, 32)))
	var workers: Array = []
	var defenders: Array = []
	var halls: Array = []
	var hub: Dictionary = {}
	var building_supply := false
	var building_hall := false
	for unit in sim.units.values():
		if unit.owner != owner:
			continue
		if unit.is_worker:
			workers.append(unit)
			building_supply = building_supply or unit.orders.any(func(o): return o.get("structure_type") == "silo")
			building_hall = building_hall or unit.orders.any(func(o): return o.get("structure_type") == "muster_hall")
		elif not unit.is_structure:
			defenders.append(unit.tag)
		elif unit.unit_type == "colony_hub":
			hub = unit
		elif unit.unit_type == "muster_hall":
			halls.append(unit)
			if unit.build_progress < 1.0:
				building_hall = true
		elif unit.unit_type == "silo" and unit.build_progress < 1.0:
			building_supply = true

	var player: Dictionary = sim.players[owner]
	if not hub.is_empty() and workers.size() < 16 and hub.production_queue.is_empty() and player.crystal >= 50:
		session.issue_order([hub.tag], "train_pioneer", Vector2.ZERO, 0, "", false)

	var build_anchor := Vector2(192, 226) if owner == 1 else Vector2(252, 286)
	if player.supply_cap < 200 and player.supply_cap - player.supply_used <= 4 and player.crystal >= 100 and not building_supply and not workers.is_empty():
		for offset in [Vector2.ZERO, Vector2(10, 0), Vector2(0, -10), Vector2(-10, -10), Vector2(10, -10), Vector2(20, 0), Vector2(0, -20), Vector2(20, -10)]:
			if sim.can_place_structure("silo", build_anchor + offset):
				session.issue_order([workers[0].tag], "build_silo", build_anchor + offset, 0, "", false)
				break
	elif halls.size() < 3 and player.crystal >= 150 and not building_hall and not workers.is_empty():
		for offset in [Vector2(14, -14), Vector2(26, -14), Vector2(14, 14), Vector2(26, 14), Vector2(-14, 14)]:
			if sim.can_place_structure("muster_hall", build_anchor + offset):
				session.issue_order([workers[0].tag], "build_muster_hall", build_anchor + offset, 0, "", false)
				break

	for h in halls:
		if h.build_progress >= 1.0 and h.production_queue.size() < 2 and player.crystal >= 50:
			session.issue_order([h.tag], "train_rifleman", Vector2.ZERO, 0, "", false)

	if defenders.size() > 0:
		var urgent_target: Dictionary = {}
		var best_d := INF
		for unit in sim.units.values():
			if unit.owner != 3 or unit.hp <= 0.0 or unit.is_structure:
				continue
			var dt: float = unit.pos.distance_to(temple)
			if dt > 170.0:
				continue
			var score := dt - (45.0 if unit.unit_type == "vault_borer" else 0.0)
			if score < best_d:
				best_d = score
				urgent_target = unit
		if not urgent_target.is_empty():
			session.issue_order(defenders, "attack", urgent_target.pos, 0, "", false)
		else:
			session.issue_order(defenders, "attack", focus, 0, "", false)

func _host_drop(port: int) -> bool:
	if not _check(session.host(port), "Could not start host for host-drop test."):
		return false
	if not await _wait(func(): return session.guest_id > 0, "Guest did not join host-drop lobby."):
		return false
	if not _check(session.start_match("easy", 0, SECOND_SEED), "Could not start match before host drop."):
		return false
	if not await _wait(func(): return session.ready_to_play, "Match did not become ready before host drop."):
		return false
	sim.step_ticks(128)
	await create_timer(0.25).timeout
	session.leave()
	print("PASS: host dropped mid-match cleanly.")
	return true

func _guest_survive(port: int) -> bool:
	if not _check(session.join("127.0.0.1", port), "Guest could not join host-drop lobby."):
		return false
	if not await _wait(func(): return session.ready_to_play and sim.tick > 0, "Guest did not enter match before host drop."):
		return false
	if not await _wait(func(): return not session.active(), "Guest did not detect host drop."):
		return false
	var ai := root.get_node("RTSCommanderAI")
	if not _check(not sim.remote_replica and not sim.paused and sim.match_state.status == "playing", "Guest must promote to live local play when host drops."):
		return false
	if not _check(session.seat() == 2 and ai.is_coop_partner(1) and sim.match_state.get("ai_seats") == [1], "AI engine must take over Seat 1 when the host drops."):
		return false
	sim.step_ticks(16 * sim.TICK_RATE)
	var p1_units: int = sim.units.values().filter(func(u): return u.owner == 1).size()
	if not _check(sim.match_state.status == "playing" and (p1_units >= 13 and sim.players[1].crystal_collected > 0), "Guest continues playing alongside AI Seat 1."):
		return false
	if not _check(sim.surrender(session.seat()).ok and sim.match_state.status == "finished", "Match ends when the remaining guest also quits."):
		return false
	print("PASS: guest continued playing Seat 2 with AI Seat 1 after host dropped.")
	return true
