extends SceneTree

var sim: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	root.get_node("RTSCommanderAI").configure_from_scenario([])
	_test_target_preferences()
	_test_emplaced_splash()
	_test_splash_boundaries()
	_test_other_splash()
	_test_coop_combat_help()
	_test_dense_coop_targeting()
	print("Roadmap combat checks: ", "passed" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)

func _test_target_preferences() -> void:
	sim.reset_state(42, 96, 64)
	var shooter: Dictionary = sim.spawn_unit("breacher", 1, Vector2(20, 24))
	var light: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(26, 24))
	var armor: Dictionary = sim.spawn_unit("bile_crawler", 2, Vector2(33, 24))
	sim.step_ticks(1)
	_check(shooter.attack_target_tag == armor.tag, "Breachers acquire an in-range armored threat over a nearer light target")

	sim.reset_state(42, 96, 64)
	shooter = sim.spawn_unit("breacher", 1, Vector2(20, 24))
	light = sim.spawn_unit("rifleman", 2, Vector2(26, 24))
	armor = sim.spawn_unit("bile_crawler", 2, Vector2(33, 24))
	sim.issue_command([shooter.tag], "attack_target", light.pos, light.tag)
	sim.step_ticks(1)
	_check(shooter.attack_target_tag == light.tag, "Explicit targeting takes precedence")

	sim.reset_state(42, 96, 64)
	shooter = sim.spawn_unit("blight_hurler", 1, Vector2(20, 24))
	light = sim.spawn_unit("rifleman", 2, Vector2(27, 24))
	var building: Dictionary = sim.spawn_unit("muster_hall", 2, Vector2(32, 24))
	sim.step_ticks(1)
	_check(shooter.attack_target_tag == building.tag, "Blight Hurlers favor structures that they can hit")

func _test_emplaced_splash() -> void:
	sim.reset_state(42, 96, 64)
	var gun: Dictionary = sim.spawn_unit("howitzer_emplaced", 1, Vector2(20, 24))
	var target: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(42, 24))
	var inner_enemy: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(42, 25))
	var inner_friend: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(42, 23))
	var outer_friend: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(42, 21))
	var outside: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(42, 19))
	sim._rebuild_spatial_grid()
	sim._execute_weapon_hit(gun, target)
	_check(target.max_hp - target.hp == 40.0, "Primary target takes full damage")
	_check(inner_enemy.max_hp - inner_enemy.hp == 20.0, "Enemy inner splash retains its full strength")
	_check(inner_friend.max_hp - inner_friend.hp == 10.0, "Friendly inner splash is halved")
	_check(outer_friend.max_hp - outer_friend.hp == 5.0, "Friendly outer splash is halved")
	_check(outside.max_hp == outside.hp, "Friendly troops outside the radius are safe")
	inner_friend.hp = 1.0
	sim._execute_weapon_hit(gun, target)
	_check(not sim.units.has(inner_friend.tag) and sim.players[1].units_killed == 1, "Only the hostile death counts as a kill")

	sim.reset_state(42, 96, 64)
	gun = sim.spawn_unit("howitzer_emplaced", 1, Vector2(20, 24))
	target = sim.spawn_unit("rifleman", 2, Vector2(25, 24))
	sim.issue_command([gun.tag], "attack_target", target.pos, target.tag)
	sim.step_ticks(25)
	_check(target.hp == target.max_hp and gun.attack_state == "idle", "Explicit fire still respects the minimum range")

func _test_splash_boundaries() -> void:
	sim.reset_state(42, 96, 64)
	var gun: Dictionary = sim.spawn_unit("howitzer_emplaced", 1, Vector2(20, 24))
	var target: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(42, 24))
	var inner_edge: Dictionary = sim.spawn_unit("howitzer", 2, Vector2(45.5, 24))
	var after_inner: Dictionary = sim.spawn_unit("howitzer", 2, Vector2(42, 27.55))
	var outer_edge: Dictionary = sim.spawn_unit("howitzer", 2, Vector2(36.75, 24))
	var after_outer: Dictionary = sim.spawn_unit("howitzer", 2, Vector2(42, 18.7))
	sim._rebuild_spatial_grid()
	sim._execute_weapon_hit(gun, target)
	_check(inner_edge.max_hp - inner_edge.hp == 34.0, "Touching the inner band takes inner damage")
	_check(after_inner.max_hp - after_inner.hp == 16.5, "A footprint beyond the inner band takes outer damage")
	_check(outer_edge.max_hp - outer_edge.hp == 16.5, "Touching the outer band takes outer damage")
	_check(after_outer.max_hp == after_outer.hp, "A footprint beyond the outer band is safe")

func _test_other_splash() -> void:
	sim.reset_state(42, 96, 64)
	var hurler: Dictionary = sim.spawn_unit("blight_hurler", 1, Vector2(20, 24))
	var target: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(32, 24))
	var friend: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(32, 25))
	sim._rebuild_spatial_grid()
	sim._execute_weapon_hit(hurler, target)
	_check(friend.max_hp == friend.hp, "Other splash weapons retain their friendly immunity")


func _test_coop_combat_help() -> void:
	sim.reset_state(42, 112, 80)
	sim.match_state = {"mode": "coop"}
	var front: Dictionary = sim.spawn_unit("sunblade", 1, Vector2(54, 40))
	var reserve: Dictionary = sim.spawn_unit("sunblade", 1, Vector2(46, 40))
	var partner: Dictionary = sim.spawn_unit("sunblade", 2, Vector2(46, 43))
	var distant: Dictionary = sim.spawn_unit("sunblade", 2, Vector2(39, 40))
	var holding: Dictionary = sim.spawn_unit("sunblade", 2, Vector2(48, 36))
	var moving: Dictionary = sim.spawn_unit("sunblade", 2, Vector2(48, 45))
	var foe: Dictionary = sim.spawn_unit("rifleman", 3, Vector2(67, 40))
	sim.issue_command([front.tag, holding.tag, foe.tag], "hold_position")
	sim.issue_command([moving.tag], "move", Vector2(30, 45))
	sim._rebuild_spatial_grid()
	foe.cloaked = true
	sim._execute_weapon_hit(foe, front)
	_check(not reserve.has("_combat_help_target"), "A call for help does not reveal a cloaked attacker")
	front.erase("_next_combat_help_tick")
	foe.cloaked = false
	sim._execute_weapon_hit(foe, front)
	_check(front.shields > 0 and reserve.get("_combat_help_target") == foe.tag
		and partner.get("_combat_help_target") == foe.tag, "Shield hits call nearby idle fighters from either commander")
	_check(not distant.has("_combat_help_target") and not moving.has("_combat_help_target")
		and not holding.has("_combat_help_target"), "The call respects distance, Move and Hold Position")
	sim.issue_command([partner.tag], "move", Vector2(30, 43), 0, "", true)
	_check(not partner.has("_combat_help_target") and partner.orders[0].type == "move",
		"A fresh player command takes precedence over the call")
	sim.step_ticks(16)
	_check(reserve.pos.x > 47.0, "An alerted reserve advances beyond normal guard acquisition")
	reserve.pushed_timer = 0.2
	sim.step_ticks(4)
	_check(reserve.get("_combat_help_target") == foe.tag and reserve.orders.is_empty(),
		"Yielding to a friendly unit pauses an assist without sending the reserve home")
	var yielding_x: float = reserve.pos.x
	sim.step_ticks(28)
	_check(reserve.pos.x > yielding_x + 1.0, "The reserve resumes its pursuit after yielding")
	var replacement: Dictionary = sim.spawn_unit("rifleman", 3, Vector2(69, 43))
	sim.issue_command([replacement.tag], "hold_position")
	sim.units.erase(foe.tag)
	sim.step_ticks(1)
	_check(reserve.get("_combat_help_target") == replacement.tag and reserve.orders.is_empty(),
		"The reserve can switch to another nearby hostile when its original target is gone")
	var post: Vector2 = reserve.home_pos
	replacement.pos = Vector2(92, 43)
	sim.step_ticks(1)
	_check(not reserve.has("_combat_help_target") and not reserve.orders.is_empty()
		and reserve.orders[0].get("_guard_return", false) and reserve.orders[0].target_pos == post,
		"A foe beyond the fixed leash makes the reserve return to its original post")

func _test_dense_coop_targeting() -> void:
	var coop := root.get_node("RTSCoop")
	var ai := root.get_node("RTSCommanderAI")
	if not coop.start_match("medium", 0, 501, false, {
		"1": {"commander_id": "marshal_vale"}, "2": {"commander_id": "hierarch_neral"}
	}):
		_check(false, "The co-op combat fixture loads")
		return
	sim.paused = true
	ai.set_coop_partner(2, false, "medium")
	var direct: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(35, 384))
	var automatic: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(35, 389))
	var foe: Dictionary = sim.spawn_unit("rifleman", 3, Vector2(84, 386))
	sim.issue_command([foe.tag], "hold_fire")
	# The benchmark exercises real armies. Set supply here to isolate target
	# acquisition timing from steering and collisions.
	sim.players[1].supply_used = 200
	sim.players[2].supply_used = 200
	sim.step_ticks(1)
	_check(sim._stagger_coop_targeting and direct.get("_auto_target_tag", -1) == 0,
		"High co-op supply enables staggered automatic targeting")
	foe.pos = Vector2(40, 386)
	foe.prev_pos = foe.pos
	sim._refresh_vision()
	var attack: Dictionary = sim.issue_command([direct.tag], "attack_target", foe.pos, foe.tag)
	sim.step_ticks(1)
	_check(attack.ok and direct.attack_state == "windup" and direct.attack_target_tag == foe.tag,
		"Direct attacks bypass the automatic scan cadence")
	sim.step_ticks(sim.COOP_TARGET_SCAN_TICKS)
	_check(automatic.attack_target_tag == foe.tag,
		"Automatic acquisition reacts to a new enemy within one scan interval")

	var closer: Dictionary = sim.spawn_unit("rifleman", 3, automatic.pos + Vector2(3, 0))
	closer.target_priority = 1000
	sim._rebuild_spatial_grid()
	sim._refresh_vision()
	automatic["_auto_target_tag"] = foe.tag
	automatic["_auto_target_scan_tick"] = sim.tick
	automatic.weapon_cooldown = 0.25
	_check(sim._acquire_automatic_target(automatic, true, {}).get("tag") == foe.tag,
		"A cooling weapon keeps tracking its valid in-range target")
	automatic.weapon_cooldown = 0.0
	_check(sim._acquire_automatic_target(automatic, true, {}).get("tag") == closer.tag,
		"A ready weapon can acquire a higher-priority target on schedule")
