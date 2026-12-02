extends SceneTree

var sim: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	root.get_node("RTSCommanderAI").configure_from_scenario([])
	_test_retreating_target()
	_test_idle_guard_post()
	_test_wide_guard_vision_and_return()
	print("Attack-move pursuit checks: ", "passed" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)

func _test_idle_guard_post() -> void:
	sim.reset_state(42, 112, 64)
	var guards: Array[Dictionary] = []
	var posts := [Vector2(26, 28), Vector2(26, 31), Vector2(26, 34)]
	for post in posts:
		guards.append(sim.spawn_unit("rifleman", 1, post))
	var bait: Array[Dictionary] = []
	for x in [43.0, 49.0, 55.0, 61.0, 67.0]:
		var infected: Dictionary = sim.spawn_unit("blighted_colonist", 2, Vector2(x, 31))
		infected.hold_fire = true
		infected.hp = 5.0
		bait.append(infected)
	var furthest := 0.0
	var returned_by_move := false
	for _step in range(420):
		sim.step_ticks(1)
		for index in guards.size():
			furthest = maxf(furthest, guards[index].pos.distance_to(posts[index]))
			returned_by_move = returned_by_move or (not guards[index].orders.is_empty() and guards[index].orders[0].get("_guard_return", false))
	_check(furthest > 6.0 and furthest < sim.GUARD_CHASE_RADIUS + 0.5, "Idle guards engage farther away but keep a fixed leash (furthest %.2f)" % furthest)
	_check(not sim.units.has(bait[0].tag) and not sim.units.has(bait[1].tag) and sim.units.has(bait[2].tag), "Guards engage the wider perimeter without chaining into distant targets")
	_check(returned_by_move, "Guards issue a background move back to their post")
	for index in guards.size():
		_check(guards[index].pos.distance_to(posts[index]) < 0.5 and guards[index].home_pos == posts[index],
			"Idle guards return to their original posts")
	var tags := guards.map(func(unit): return unit.tag)
	_check(sim.issue_command(tags, "attack_move", Vector2(79, 31)).ok, "The guard squad accepts an explicit Attack Move")
	sim.step_ticks(1024)
	for guard in guards:
		_check(guard.pos.x > 75 and guard.orders.is_empty() and guard.has_home_pos and guard.home_pos.x > 75,
			"Explicit Attack Move advances past the guard radius and sets a new post")

func _test_retreating_target() -> void:
	sim.reset_state(42, 128, 112)
	var starts := [Vector2(20, 60), Vector2(22, 61), Vector2(18, 61)]
	var squad: Array[Dictionary] = []
	var tags: Array[int] = []
	for start in starts:
		var soldier: Dictionary = sim.spawn_unit("rifleman", 1, start)
		squad.append(soldier)
		tags.append(soldier.tag)
	var hold_point := Vector2(30, 51)
	var guard: Dictionary = sim.spawn_unit("rifleman", 1, hold_point)
	var enemy: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(20, 42))
	var destination := Vector2(104, 60)
	var queued_destination := Vector2(104, 88)
	var retreat := Vector2(20, 8)
	_check(sim.issue_command(tags, "attack_move", destination).accepted == tags.size(), "The squad accepts its attack-move")
	_check(sim.issue_command(tags, "move", queued_destination, 0, "", true).accepted == tags.size(), "The squad accepts a queued move")
	sim.issue_command([guard.tag], "hold_position")
	sim.issue_command([enemy.tag], "move", retreat)

	sim.step_ticks(32)
	for i in range(squad.size()):
		_check(squad[i].pos.y < starts[i].y - 2.0, "Soldier %d initially pursues the retreat" % i)
	var resumed := {}
	var held: bool = guard.pos.is_equal_approx(hold_point)
	for _tick in range(220):
		sim.step_ticks(1)
		held = held and guard.pos.is_equal_approx(hold_point)
		for i in range(squad.size()):
			var soldier := squad[i]
			var acquisition_range: float = soldier.sight_range + 2.5 + enemy.radius
			if soldier.pos.x > starts[i].x + 3.0 and soldier.pos.distance_to(enemy.pos) < acquisition_range:
				resumed[soldier.tag] = true
	_check(resumed.size() == squad.size(), "The squad turns toward its destination while the retreating enemy is still nearby")
	for soldier in squad:
		_check(soldier.orders.size() == 2 and soldier.orders[0].target_pos == destination, "The chase preserves the active attack-move and its queue")
	_check(held and guard.orders[0].type == "hold_position", "The guard holds its position throughout the same encounter")
	_check(enemy.hp < enemy.max_hp and enemy.hp > 0.0, "The guard fires in range and the target survives to retreat")

	var completed_original := {}
	for _tick in range(1100):
		sim.step_ticks(1)
		for soldier in squad:
			if soldier.orders.size() == 1 and soldier.orders[0].type == "move" and not completed_original.has(soldier.tag):
				completed_original[soldier.tag] = soldier.pos.distance_to(destination) < 2.5
	for soldier in squad:
		_check(completed_original.get(soldier.tag, false), "The queued move starts only after arrival at the original destination")
		_check(soldier.orders.is_empty() and soldier.pos.distance_to(queued_destination) < 5.0, "The squad completes the original leg and then the queued move")

func _test_wide_guard_vision_and_return() -> void:
	sim.load_scenario_dict({"fog_of_war": true, "paused": true, "map": {"width": 128, "height": 96}})
	var post := Vector2(24, 36)
	var guard: Dictionary = sim.spawn_unit("rifleman", 1, post)
	var enemy: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(49.5, 36))
	enemy.hold_fire = true
	enemy.hp = 2000.0
	enemy.max_hp = 2000.0
	sim.step_ticks(64)
	_check(not sim.can_see_unit(1, enemy) and guard.pos.distance_to(post) < 0.1, "The wider aggro radius never targets enemies hidden by fog")
	var scout: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(47, 44))
	scout.hold_fire = true
	sim.step_ticks(80)
	_check(sim.can_see_unit(1, enemy) and guard.pos.distance_to(post) > 6.0, "Shared vision lets guards engage the expanded perimeter")
	sim.issue_command([enemy.tag], "move", Vector2(112, 36))
	var returning := false
	var furthest: float = guard.pos.distance_to(post)
	for _tick in 180:
		sim.step_ticks(1)
		furthest = maxf(furthest, guard.pos.distance_to(post))
		if not guard.orders.is_empty() and guard.orders[0].get("_guard_return", false):
			returning = true
			break
	_check(returning and furthest < sim.GUARD_CHASE_RADIUS + 0.5, "A fleeing target triggers a bounded return move")
	if not returning:
		return
	var second_bait: Dictionary = sim.spawn_unit("rifleman", 2, guard.pos + Vector2(0, 5))
	second_bait.hold_fire = true
	var ignored_bait := true
	for _tick in 180:
		if guard.orders.is_empty():
			break
		sim.step_ticks(1)
		ignored_bait = ignored_bait and second_bait.hp == second_bait.max_hp
	_check(ignored_bait and guard.pos.distance_to(post) < 0.5 and guard.home_pos == post, "Return moves ignore new bait until the unit reaches its original post")
	# Ordinary player orders remain authoritative over automatic guard movement.
	sim.issue_command([guard.tag], "move", Vector2(24, 65))
	sim.issue_command([guard.tag], "move", Vector2(60, 65), 0, "", true)
	sim.step_ticks(32)
	_check(guard.orders.size() == 2 and guard.orders[0].target_pos == Vector2(24, 65) and not guard.orders[0].get("_guard_return", false), "Manual movement replaces defense automation and preserves the player's queue")
