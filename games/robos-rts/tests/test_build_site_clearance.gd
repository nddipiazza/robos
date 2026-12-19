extends SceneTree

const SITE := Vector2(55, 50)

var sim: Node
var failures: Array[String] = []
var canceled: Array[Dictionary] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.notice.connect(func(owner, message, kind):
		if kind == sim.BUILD_SITE_BLOCKED:
			canceled.append({"owner": owner, "message": message, "tick": sim.tick})
	)
	_allies_clear_on_arrival()
	_worker_clears_own_footprint()
	_blocked_site_times_out()
	_blocker_leaves_before_timeout()
	print(JSON.stringify({"failures": failures}))
	quit(0 if failures.is_empty() else 1)

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _silo() -> Dictionary:
	for unit in sim.units.values():
		if unit.unit_type == "silo":
			return unit
	return {}

func _allies_clear_on_arrival() -> void:
	sim.reset_state()
	var builder: Dictionary = sim.spawn_unit("pioneer", 1, SITE - Vector2(15, 0))
	var guard: Dictionary = sim.spawn_unit("rifleman", 1, SITE)
	var helper: Dictionary = sim.spawn_unit("pioneer", 1, SITE + Vector2(0, 1.5))
	var flyer: Dictionary = sim.spawn_unit("void_skimmer", 1, SITE)
	sim.issue_command([guard.tag], "hold_position")
	_check(sim.issue_command([builder.tag], "build_silo", SITE).ok, "Mobile units must allow placement.")
	sim.step_ticks(8)
	_check(guard.orders[0].type == "hold_position" and helper.orders.is_empty(), "Blockers must wait for the builder to arrive before yielding.")
	_check(builder.pos.x > SITE.x - 15 and _silo().is_empty() and sim.players[1].crystal == 400, "The builder must travel without paying for construction.")
	var saw_clearance_moves := false
	for _i in range(5 * sim.TICK_RATE):
		sim.step_ticks()
		if not guard.orders.is_empty() and not helper.orders.is_empty():
			saw_clearance_moves = saw_clearance_moves or (guard.orders[0].type == "move" and helper.orders[0].type == "move")
		if not _silo().is_empty():
			break
	var silo := _silo()
	_check(saw_clearance_moves, "Each ground blocker should receive a move order.")
	_check(not silo.is_empty() and silo.pos == SITE and sim.players[1].crystal == 300, "The silo should start at the planned location and charge once.")
	for blocker in [guard, helper]:
		_check(blocker.pos.distance_to(SITE) > 1.8 + blocker.radius, "The silo should start only once ground units clear its footprint.")
	sim.step_ticks(3 * sim.TICK_RATE)
	_check(guard.orders.size() == 1 and guard.orders[0].type == "hold_position", "A unit should resume its previous order after yielding.")
	_check(flyer.pos == SITE and flyer.orders.is_empty(), "Air units do not block ground construction.")
	_check(canceled.is_empty(), "A cleared site should not produce a failure notice.")

func _worker_clears_own_footprint() -> void:
	sim.reset_state()
	var builder: Dictionary = sim.spawn_unit("pioneer", 1, SITE)
	sim.issue_command([builder.tag], "build_silo", SITE)
	sim.step_ticks()
	_check(_silo().is_empty(), "The worker must step out of the footprint before building.")
	sim.step_ticks(2 * sim.TICK_RATE)
	_check(not _silo().is_empty() and builder.pos.distance_to(SITE) >= 1.8 + builder.radius, "A worker already on the site should step aside and build.")

func _blocked_site_times_out() -> void:
	sim.reset_state()
	var builder: Dictionary = sim.spawn_unit("pioneer", 1, SITE - Vector2(3.5, 0))
	sim.spawn_unit("howitzer_emplaced", 1, SITE)
	sim.spawn_unit("pioneer", 2, SITE + Vector2(1, 0))
	sim.issue_command([builder.tag], "build_silo", SITE)
	sim.issue_command([builder.tag], "move", SITE - Vector2(12, 0), 0, "", true)
	sim.step_ticks(sim.BUILD_CLEAR_TIMEOUT_TICKS)
	_check(canceled.is_empty() and builder.orders[0].type == "build", "Wait the full clearance window.")
	sim.step_ticks()
	_check(canceled == [{"owner": 1, "message": "Could not build there.", "tick": sim.tick}], "The timeout should emit one owner-specific cancellation notice.")
	_check(_silo().is_empty() and sim.players[1].crystal == 400 and builder.orders[0].type == "move", "Cancel without payment and keep the worker's next order.")
	sim.step_ticks(sim.TICK_RATE)
	_check(canceled.size() == 1, "The canceled order must not emit another notice.")

func _blocker_leaves_before_timeout() -> void:
	sim.reset_state()
	canceled.clear()
	var builder: Dictionary = sim.spawn_unit("pioneer", 1, SITE - Vector2(3.5, 0))
	var enemy: Dictionary = sim.spawn_unit("pioneer", 2, SITE)
	sim.issue_command([builder.tag], "build_silo", SITE)
	sim.step_ticks()
	_check(enemy.orders.is_empty() and _silo().is_empty(), "An enemy blocker should wait for its own player's commands.")
	sim.issue_command([enemy.tag], "move", SITE + Vector2(8, 0))
	sim.step_ticks(2 * sim.TICK_RATE)
	_check(not _silo().is_empty() and canceled.is_empty(), "Build if an enemy leaves before the deadline.")
