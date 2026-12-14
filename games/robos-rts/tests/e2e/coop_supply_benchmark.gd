extends SceneTree

var sim: Node
var battle: Node
var squads: Array[Array] = [[], []]
var movers: Array[Dictionary] = []
var staged: Array[Vector2] = []
var capture_dir := ""
const LANES := [384.0, 420.0]
const EAST_LINE := 416.0
const CROSSING_TIMEOUT_USEC := 120_000_000

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var cross_map := args.has("--cross-map")
	var selected := args.has("--selected")
	if selected:
		args.remove_at(args.find("--selected"))
	if cross_map:
		args.remove_at(args.find("--cross-map"))
	var total_supply := int(args[0]) if not args.is_empty() else 200
	var valid_supply := total_supply in [1, 200] if cross_map else (total_supply >= 20 and total_supply <= 200 and total_supply % 2 == 0)
	if DisplayServer.get_name() == "headless" or not valid_supply or (selected and not cross_map):
		printerr("Use a rendered window and even supply between 20 and 200. Cross-map mode accepts 1 or 200 and optionally --selected.")
		quit(1)
		return
	if args.size() > 1:
		capture_dir = args[1]
		if DirAccess.make_dir_recursive_absolute(capture_dir) != OK:
			printerr("Could not create the capture directory.")
			quit(1)
			return
	sim = root.get_node("SimEngine")
	var coop := root.get_node("RTSCoop")
	var ai := root.get_node("RTSCommanderAI")
	root.get_node("RTSAudio").muted = true
	sim.startup_complete = true
	var commanders := {"1":{"commander_id":"marshal_vale"}, "2":{"commander_id":"hierarch_neral"}}
	if not coop.start_match("medium", 0, 501, false, commanders):
		quit(2)
		return
	sim.paused = true
	sim.sim_speed = 1.0
	ai.set_coop_partner(1, false, "medium")
	ai.set_coop_partner(2, false, "medium")
	sim.coop_mission.schedule.clear()
	for unit in sim.units.values():
		if unit.get("is_destructible_rock", false):
			sim.units.erase(unit.tag)
		elif int(unit.owner) == 3:
			unit["hold_fire"] = true
			unit.orders.clear()
	for i in range(24):
		sim.spawn_unit("silo", 1, Vector2(6.0 + 6.0 * (i % 6), 100.0 + 7.0 * (i / 6)))
	sim._rebuild_astar_grid()
	sim.nav_dirty = false
	for seat in range(1 if cross_map else 2):
		var needed := 1 if total_supply == 1 else total_supply - int(sim.players[seat + 1].supply_used)
		var kind := "rifleman" if seat == 0 else "sunblade"
		var radius := 0.85 if seat == 0 else 1.0
		var y: float = LANES[seat]
		var candidates: Array[Vector2] = []
		for row in range(-8, 9):
			for column in range(-7, 8):
				var pos := Vector2(31.0 + column * 2.25, y + row * 2.05)
				if not sim._is_point_blocked_by_static(pos, radius):
					candidates.append(pos)
		candidates.sort_custom(func(a, b): return a.distance_squared_to(Vector2(31, y)) < b.distance_squared_to(Vector2(31, y)))
		var count := needed if seat == 0 else needed / 2
		if candidates.size() < count:
			push_error("Insufficient spawn positions for seat %d (%d needed, %d slots)" % [seat + 1, count, candidates.size()])
			quit(3)
			return
		for pos in candidates.slice(0, count):
			var unit: Dictionary = sim.spawn_unit(kind, seat + 1, pos)
			staged.append(pos)
			unit["hold_fire"] = true
			squads[seat].append(unit.tag)
			movers.append(unit)
	sim._rebuild_spatial_grid()
	sim._recompute_supplies()
	sim._refresh_vision()
	battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	battle.hover_override = Vector2(root.size) * 0.5
	battle.world_3d.set_focus(Vector2(42, 402), 105.0)
	battle.banner_ttl = 0.0
	await process_frame
	if not battle.icons.is_ready:
		await battle.icons.icons_ready
	for i in range(30):
		await RenderingServer.frame_post_draw
	print("FIXTURE ", JSON.stringify({"mission":sim.scenario_name,"supply":[sim.players[1].supply_used,sim.players[2].supply_used],"caps":[sim.players[1].supply_cap,sim.players[2].supply_cap],"troops":[squads[0].size(),squads[1].size()],"speed":sim.sim_speed,"viewport":str(root.size)}))
	sim.rts_mode = "realtime"
	if cross_map:
		if selected:
			battle._select_tags(squads[0])
		await _run_crossing()
		return
	sim.paused = false
	await _sample("parked", 4.0)
	await _capture("parked")
	for seat in range(2):
		var result: Dictionary = sim.issue_command(squads[seat], "move", Vector2(448, LANES[seat]))
		if result.accepted != squads[seat].size():
			push_error("Move rejected")
			quit(4)
			return
	await _sample("march", 10.0)
	await _capture("march")
	sim.paused = true
	var focus := Vector2(42, 402)
	battle.world_3d.set_focus(focus, 105.0)
	for index in movers.size():
		var unit: Dictionary = movers[index]
		unit.pos = staged[index]
		unit.prev_pos = unit.pos
		unit.home_pos = unit.pos
		unit.vel = Vector2.ZERO
	var raiders: Array[int] = []
	for row in range(20):
		for col in range(10):
			var p := focus + Vector2(18.0 + col * 2.2, (row - 9.5) * 2.35)
			if sim._is_point_blocked_by_static(p, 0.85):
				continue
			var unit: Dictionary = sim.spawn_unit("rifleman", 3, p)
			unit.max_hp = 240.0
			unit.hp = 240.0
			raiders.append(unit.tag)
			if raiders.size() >= 100:
				break
		if raiders.size() >= 100:
			break
	for seat in range(2):
		sim.issue_command(squads[seat], "stop")
	for unit in movers:
		unit.hold_fire = false
		unit.max_hp = 220.0
		unit.hp = 220.0
	sim._rebuild_spatial_grid()
	sim._refresh_vision()
	sim.issue_command(raiders, "attack_move", focus - Vector2(14, 0))
	var hits := [0]
	sim.weapon_attack.connect(func(_a, _t, _w, _s): hits[0] += 1)
	sim.paused = false
	await _sample("battle", 8.0)
	print("BATTLE ", JSON.stringify({"shots": hits[0], "raiders": raiders.size()}))
	await _capture("battle")
	if not capture_dir.is_empty():
		battle.world_3d.set_focus(Vector2(53, 402), 68.0)
		await _capture("battle-detail")
		battle.world_3d.set_focus(Vector2(250, 233), 96.0)
		await _capture("temple")
	sim.paused = true
	root.get_node("RTSAudio").world_3d = null
	quit(0)

func _run_crossing() -> void:
	var finish := Vector2(448, LANES[0])
	var initial_tick: int = sim.tick
	var start := Time.get_ticks_usec()
	var result: Dictionary = sim.issue_command(squads[0], "move", finish)
	if result.accepted != squads[0].size():
		push_error("Cross-map move rejected")
		quit(4)
		return
	var order_ms := (Time.get_ticks_usec() - start) / 1000.0
	var crossed := {}
	var arrival_seconds: Array[float] = []
	var arrival_game_seconds: Array[float] = []
	var frames: Array[float] = []
	var world: Array[float] = []
	var hud: Array[float] = []
	var calls: Array[float] = []
	var last := start
	var now := start
	sim.paused = false
	while crossed.size() < movers.size() and now - start < CROSSING_TIMEOUT_USEC:
		await RenderingServer.frame_post_draw
		now = Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		world.append(battle.world_3d.sync_ms)
		hud.append(battle.hud.draw_ms)
		calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		last = now
		var center := Vector2.ZERO
		for unit in movers:
			center += unit.pos
			if unit.pos.x >= EAST_LINE and not crossed.has(unit.tag):
				crossed[unit.tag] = true
				arrival_seconds.append((now - start) / 1000000.0)
				arrival_game_seconds.append(float(sim.tick - initial_tick) / sim.TICK_RATE)
		battle.world_3d.set_focus(center / float(movers.size()), 105.0)
	var elapsed := (now - start) / 1000000.0
	var median_index := ceili(movers.size() * 0.5) - 1
	var tail_index := ceili(movers.size() * 0.9) - 1
	print("CROSSING ", JSON.stringify({"troops":movers.size(),"supply":sim.players[1].supply_used,
		"east_line_x":EAST_LINE,"crossed":crossed.size(),"order_ms":order_ms,"wall_s":elapsed,
		"median_s":arrival_seconds[median_index] if median_index < crossed.size() else null,
		"median_game_s":arrival_game_seconds[median_index] if median_index < crossed.size() else null,
		"p90_s":arrival_seconds[tail_index] if tail_index < crossed.size() else null,
		"last_s":arrival_seconds.back() if crossed.size() == movers.size() else null,
		"fps":frames.size() / elapsed,"p95_ms":_percentile(frames, 0.95),
		"ticks_s":(sim.tick - initial_tick) / elapsed, "selected":battle.selected_tags.size(),
		"world_p50":_percentile(world, 0.5), "hud_p50":_percentile(hud, 0.5),
		"draw_calls_p50":_percentile(calls, 0.5)}))
	await _capture("cross-map")
	sim.paused = true
	root.get_node("RTSAudio").world_3d = null
	quit(0 if crossed.size() == movers.size() else 5)

func _sample(label: String, seconds: float) -> void:
	var old_phases: Dictionary = sim.profile_usec.duplicate()
	var frames: Array[float] = []
	var sim_frames: Array[float] = []
	var world: Array[float] = []
	var hud: Array[float] = []
	var calls: Array[float] = []
	var initial_tick: int = sim.tick
	var start := Time.get_ticks_usec()
	var last := start
	var now := start
	while now - start < seconds * 1000000.0:
		await RenderingServer.frame_post_draw
		now = Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		sim_frames.append(sim.frame_sim_usec / 1000.0)
		world.append(battle.world_3d.sync_ms)
		hud.append(battle.hud.draw_ms)
		calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		last = now
		if label == "march":
			var center := Vector2.ZERO
			for unit in movers:
				center += unit.pos
			battle.world_3d.set_focus(center / float(movers.size()), 105.0)
	var elapsed := float(now - start) / 1000000.0
	var stepped := maxi(1, int(sim.tick) - initial_tick)
	var phases := {}
	for key in old_phases:
		phases[key] = float(sim.profile_usec[key] - old_phases[key]) / stepped / 1000.0
	print("PERF ", JSON.stringify({"phase":label,"fps":frames.size()/elapsed,"ticks_s":stepped/elapsed,
		"p50_ms":_percentile(frames,0.50),"p95_ms":_percentile(frames,0.95),"p99_ms":_percentile(frames,0.99),"sim_p95":_percentile(sim_frames,0.95),"world_p50":_percentile(world,0.5),
		"hud_p50":_percentile(hud,0.5),"draw_calls_p50":_percentile(calls,0.5),"sim_tick_ms":phases}))

func _capture(label: String) -> void:
	if capture_dir.is_empty():
		return
	var was_paused: bool = sim.paused
	sim.paused = true
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var path := capture_dir.path_join(label + ".jpg")
	if root.get_texture().get_image().save_jpg(path, 0.92) != OK:
		push_error("Could not save " + path)
	sim.paused = was_paused

func _percentile(samples: Array[float], fraction: float) -> float:
	samples.sort()
	return samples[int((samples.size() - 1) * fraction)]
