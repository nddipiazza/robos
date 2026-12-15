extends SceneTree

var sim: Node
var battle: Node
var squads: Array[Array] = [[], []]
var movers: Array[Dictionary] = []
var staged: Array[Vector2] = []
var capture_dir := ""
var fixed_late_wave := false
var managed_backend := ""
const Wire = preload("res://scripts/network/RTSWire.gd")
const PackedCrowdMovement = preload("res://scripts/engine/RTSPackedCrowdMovement.gd")
const LANES := [384.0, 420.0]
const EAST_LINE := 416.0
const CROSSING_TIMEOUT_USEC := 180_000_000
const MOVEMENT_START_DISTANCE_SQUARED := 0.0625

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var managed_vision := args.has("--managed-vision")
	if managed_vision:
		args.remove_at(args.find("--managed-vision"))
	var combat_manifest := ""
	for arg in args.duplicate():
		if arg.begins_with("--native-combat="):
			combat_manifest = arg.trim_prefix("--native-combat=")
			args.remove_at(args.find(arg))
	var managed_modes := {"--managed-movement": "csharp_batch", "--managed-packed-movement": "csharp_packed",
		"--managed-dictionary-copy": "csharp_dictionary_copy"}
	for flag in managed_modes:
		if not args.has(flag):
			continue
		if not managed_backend.is_empty():
			printerr("Choose one movement backend.")
			quit(1)
			return
		managed_backend = managed_modes[flag]
		args.remove_at(args.find(flag))
	var use_managed := not managed_backend.is_empty()
	var native_movement_arg := args.find("--native-movement")
	var native_grid_arg := args.find("--native-crowd")
	if (native_movement_arg >= 0 and native_grid_arg >= 0) or (use_managed and maxi(native_movement_arg, native_grid_arg) >= 0):
		printerr("Choose one movement backend.")
		quit(1)
		return
	var native_arg := maxi(native_grid_arg, native_movement_arg)
	var native_manifest := ""
	if native_arg >= 0:
		if native_arg + 1 >= args.size() or args[native_arg + 1].is_empty():
			printerr("Native mode requires a path to starfall_native.gdextension.")
			quit(1)
			return
		native_manifest = args[native_arg + 1]
		args.remove_at(native_arg + 1)
		args.remove_at(native_arg)
	fixed_late_wave = args.has("--fixed-late-wave")
	if fixed_late_wave:
		args.remove_at(args.find("--fixed-late-wave"))
	var late_wave := args.has("--late-wave")
	if late_wave:
		args.remove_at(args.find("--late-wave"))
	var cross_map := args.has("--cross-map")
	var selected := args.has("--selected")
	var fixed := args.has("--fixed-crossing")
	if fixed:
		args.remove_at(args.find("--fixed-crossing"))
	if selected:
		args.remove_at(args.find("--selected"))
	if cross_map:
		args.remove_at(args.find("--cross-map"))
	var total_supply := int(args[0]) if not args.is_empty() else 200
	var valid_supply := (cross_map and total_supply == 1) or (total_supply >= 20 and total_supply <= 200 and total_supply % 2 == 0)
	if not valid_supply or (selected and not cross_map) or (fixed and (not cross_map or selected)) \
			or (late_wave and (cross_map or total_supply != 200)) or (fixed_late_wave and not late_wave) \
			or (DisplayServer.get_name() == "headless" and not fixed and not fixed_late_wave):
		printerr("Use even supply from 20 to 200 and a rendered window. Add --fixed-crossing to --cross-map or --fixed-late-wave to 200 --late-wave for headless parity.")
		quit(1)
		return
	if args.size() > 1:
		capture_dir = args[1]
		if DirAccess.make_dir_recursive_absolute(capture_dir) != OK:
			printerr("Could not create the capture directory.")
			quit(1)
			return
	sim = root.get_node("SimEngine")
	if managed_vision and not sim.enable_managed_vision():
		push_error("Build Starfall.Managed.csproj and run Godot .NET for managed vision.")
		quit(1)
		return
	if not combat_manifest.is_empty() and not sim.enable_native_combat(combat_manifest):
		push_error("Could not load the native combat module.")
		quit(1)
		return
	if use_managed:
		if not ClassDB.class_exists("CSharpScript"):
			push_error("Use the .NET build of Godot for managed movement.")
			quit(1)
			return
		var managed_script: Script = load("res://managed/CrowdStepper.cs")
		if managed_script == null or not managed_script.can_instantiate():
			push_error("Build Starfall.Managed.csproj before running the managed benchmark.")
			quit(1)
			return
		var stepper: RefCounted = managed_script.new()
		if not stepper:
			push_error("Could not create the managed movement solver.")
			quit(1)
			return
		var packed := managed_backend == "csharp_packed"
		if packed and not stepper.has_method("step_packed"):
			push_error("Rebuild Starfall.Managed.csproj to enable packed movement.")
			quit(1)
			return
		if managed_backend == "csharp_dictionary_copy":
			if not stepper.has_method("enable_dictionary_copy"):
				push_error("Rebuild Starfall.Managed.csproj to enable the dictionary copy benchmark.")
				quit(1)
				return
			stepper.enable_dictionary_copy()
		sim.native_movement = PackedCrowdMovement.new(stepper) if packed else stepper
	if not native_manifest.is_empty():
		if not GDExtensionManager.is_extension_loaded(native_manifest) \
				and GDExtensionManager.load_extension(native_manifest) != GDExtensionManager.LOAD_STATUS_OK:
			push_error("Could not load the C++ crowd grid from " + native_manifest)
			quit(1)
			return
		sim.native_crowd_grid = ClassDB.instantiate("StarfallCrowdGrid")
		if not sim.native_crowd_grid:
			push_error("The extension did not register StarfallCrowdGrid")
			quit(1)
			return
		if native_movement_arg >= 0:
			if not ClassDB.class_exists("StarfallCrowdStepper"):
				push_error("Rebuild the native extension to enable batched movement.")
				quit(1)
				return
			sim.native_movement = ClassDB.instantiate("StarfallCrowdStepper")
	var coop := root.get_node("RTSCoop")
	var ai := root.get_node("RTSCommanderAI")
	root.get_node("RTSAudio").muted = true
	sim.startup_complete = true
	var commanders := {"1":{"commander_id":"marshal_vale"}, "2":{"commander_id":"hierarch_neral"}}
	if not coop.start_match("brutal" if late_wave else "medium", 0, 501, false, commanders):
		quit(2)
		return
	sim.paused = true
	sim.sim_speed = 1.0
	ai.set_coop_partner(1, false, "medium")
	ai.set_coop_partner(2, false, "medium")
	if late_wave:
		await _run_late_wave()
		return
	sim.coop_mission.schedule.clear()
	for unit in sim.units.values():
		if unit.get("is_destructible_rock", false):
			sim.units.erase(unit.tag)
		elif int(unit.owner) == 3:
			unit["hold_fire"] = true
			unit.orders.clear()
	for i in range(24):
		sim.spawn_unit("silo", 1, Vector2(6.0 + 6.0 * (i % 6), 100.0 + 7.0 * (i / 6)))
		if cross_map and total_supply > 1:
			sim.spawn_unit("resonator", 2, Vector2(6.0 + 6.0 * (i % 6), 145.0 + 7.0 * (i / 6)))
	sim._rebuild_astar_grid()
	sim.nav_dirty = false
	for seat in range(1 if total_supply == 1 else 2):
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
	if cross_map and total_supply > 1 and (sim.players[1].supply_used != total_supply
			or sim.players[2].supply_used != total_supply or sim.players[2].supply_cap < total_supply):
		push_error("Cross-map fixture did not reach %d supply per player" % total_supply)
		quit(3)
		return
	if fixed:
		_run_fixed_crossing()
		return
	await _load_battle(Vector2(42, 402), 105.0)
	print("FIXTURE ", JSON.stringify({"mission":sim.scenario_name,"supply":[sim.players[1].supply_used,sim.players[2].supply_used],"caps":[sim.players[1].supply_cap,sim.players[2].supply_cap],"troops":[squads[0].size(),squads[1].size()],"speed":sim.sim_speed,"viewport":str(root.size),"crowd_grid":_grid_backend(),"movement":_movement_backend()}))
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

func _load_battle(focus: Vector2, height: float) -> void:
	battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	battle.hover_override = Vector2(root.size) * 0.5
	battle.world_3d.set_focus(focus, height)
	battle.banner_ttl = 0.0
	await process_frame
	if not battle.icons.is_ready:
		await battle.icons.icons_ready
	for i in range(30):
		await RenderingServer.frame_post_draw

func _run_late_wave() -> void:
	var mission = sim.coop_mission
	var temple: Dictionary = sim.units[int(sim.match_state.temple_tag)]
	var temple_pos: Vector2 = temple.pos
	for unit in sim.units.values():
		var id := str(unit.get("id", ""))
		if unit.get("is_destructible_rock", false) and id.ends_with("_lane_rock"):
			sim.units.erase(unit.tag)
	for i in range(24):
		sim.spawn_unit("silo", 1, Vector2(6.0 + 6.0 * (i % 6), 100.0 + 7.0 * (i / 6)))
		sim.spawn_unit("resonator", 2, Vector2(6.0 + 6.0 * (i % 6), 145.0 + 7.0 * (i / 6)))
	sim._rebuild_astar_grid()
	sim.nav_dirty = false
	var lanes := ["NW", "SW", "SE"]
	var staged_supply := [0, 0]
	for seat in range(2):
		var owner := seat + 1
		var kind := "rifleman" if seat == 0 else "sunblade"
		var definition: Dictionary = root.get_node("RTSData").get_unit_def(kind)
		var needed := (200 - int(sim.players[owner].supply_used)) / int(definition.supply_cost)
		var deployed := 0
		for i in range(lanes.size()):
			var entry: Vector2 = mission.lanes[lanes[i]].entry
			var approach := (entry - temple_pos).normalized()
			var front := temple_pos + approach * (40.0 + 20.0 * seat)
			var desired := ((i + 1) * needed) / lanes.size()
			var slots: Array[Vector2] = []
			for row in range(-4, 5):
				for column in range(-7, 8):
					var spot := front + approach * (row * 2.15) + approach.orthogonal() * (column * 2.15)
					if not sim._is_point_blocked_by_static(spot, float(definition.radius)):
						slots.append(spot)
			slots.sort_custom(func(a, b): return a.distance_squared_to(front) < b.distance_squared_to(front))
			var count := mini(desired - deployed, slots.size())
			for pos in slots.slice(0, count):
				sim.spawn_unit(kind, owner, pos)
			deployed += count
		staged_supply[seat] = deployed
	sim._rebuild_spatial_grid()
	sim._recompute_supplies()
	sim._refresh_vision()
	if sim.players[1].supply_used != 200 or sim.players[2].supply_used != 200 \
			or sim.players[1].supply_cap != 200 or sim.players[2].supply_cap != 200:
		push_error("Could not stage two 200-supply armies: " + str(staged_supply))
		quit(3)
		return

	# Use the mission's own clock seek, director, attack orders, and end condition.
	var final_wave_id := int(mission.schedule.size())
	var final_event: Dictionary = mission.schedule.back()
	mission.seek_clock(sim, float(final_event.at) - 2.0)
	var shots := [0, 0, 0]
	sim.weapon_attack.connect(func(attacker, target, _weapon, _shield):
		var owner := int(attacker.owner)
		if owner in [1, 2] and int(target.get("coop_wave_id", 0)) == final_wave_id:
			shots[owner - 1] += 1
		elif int(attacker.get("coop_wave_id", 0)) == final_wave_id and int(target.owner) in [0, 1, 2]:
			shots[2] += 1)
	if fixed_late_wave:
		_run_fixed_late_wave(shots)
		return
	await _load_battle(temple_pos + Vector2(-8, 14), 152.0)
	print("LATE_SETUP ", JSON.stringify({"mission":sim.scenario_name, "movement":_movement_backend(),
		"difficulty":sim.match_state.difficulty, "wave_at":final_event.at, "supply":[200, 200],
		"roster":staged_supply, "viewport":str(root.size)}))
	sim.rts_mode = "realtime"
	sim.paused = false

	# Measure a fixed stretch of simulated time once both defenders and the final wave are shooting.
	var deadline := Time.get_ticks_usec() + CROSSING_TIMEOUT_USEC
	while mini(shots[0], mini(shots[1], shots[2])) < 8 and sim.match_state.status == "playing" \
			and Time.get_ticks_usec() < deadline:
		await RenderingServer.frame_post_draw
	if mini(shots[0], mini(shots[1], shots[2])) < 8:
		push_error("The final wave did not engage both defenders: " + str(shots))
		quit(6)
		return

	var frames: Array[float] = []
	var opening_shots := shots.duplicate()
	var sim_frames: Array[float] = []
	var world_frames: Array[float] = []
	var hud_frames: Array[float] = []
	var overlay_frames: Array[float] = []
	var draw_calls: Array[float] = []
	var initial_tick: int = sim.tick
	var initial_native: int = sim.native_movement_ticks
	var initial_fallback: int = sim.native_movement_fallbacks
	var initial_steering: int = sim.profile_usec.steering
	var initial_orders: int = sim.profile_usec.orders
	var initial_vision: int = sim.profile_usec.vision
	var initial_native_turns: int = sim.native_combat_turns
	var initial_vision_updates := _managed_vision_updates()
	var target_tick: int = initial_tick + 12 * sim.TICK_RATE
	var start := Time.get_ticks_usec()
	var last := start
	while sim.tick < target_tick and sim.match_state.status == "playing" and Time.get_ticks_usec() < deadline:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		sim_frames.append(sim.frame_sim_usec / 1000.0)
		world_frames.append(battle.world_3d.sync_ms)
		hud_frames.append(battle.hud.draw_ms)
		overlay_frames.append(battle.overlay_draw_ms)
		draw_calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		last = now
	if sim.tick < target_tick:
		push_error("The mission ended before the live-combat sample completed.")
		quit(6)
		return
	var elapsed := (last - start) / 1000000.0
	var ticks := int(sim.tick) - initial_tick
	var native_ticks := int(sim.native_movement_ticks) - initial_native
	var fallback_ticks := int(sim.native_movement_fallbacks) - initial_fallback
	print("LATE_COMBAT ", JSON.stringify({"movement":_movement_backend(), "start_tick":initial_tick,
		"fps":frames.size() / elapsed, "p95_ms":_percentile(frames, 0.95), "wall_s":elapsed,
		"game_s":float(ticks) / float(sim.TICK_RATE), "native_ticks":native_ticks, "fallback_ticks":fallback_ticks,
		"shots":[shots[0] - opening_shots[0], shots[1] - opening_shots[1], shots[2] - opening_shots[2]],
		"steering_ms_tick":float(sim.profile_usec.steering - initial_steering) / ticks / 1000.0,
		"orders_ms_tick":float(sim.profile_usec.orders - initial_orders) / ticks / 1000.0,
		"sim_frame_p50_ms":_percentile(sim_frames, 0.50), "world_p50_ms":_percentile(world_frames, 0.50),
		"hud_p50_ms":_percentile(hud_frames, 0.50), "overlay_p50_ms":_percentile(overlay_frames, 0.50),
		"vision_ms_tick":float(sim.profile_usec.vision - initial_vision) / ticks / 1000.0,
		"draw_calls_p50":_percentile(draw_calls, 0.50),
		"native_combat_turns":sim.native_combat_turns - initial_native_turns,
		"managed_vision_updates":_managed_vision_updates() - initial_vision_updates}))
	await _capture("late-wave")
	while sim.match_state.status == "playing" and Time.get_ticks_usec() < deadline:
		await RenderingServer.frame_post_draw
	_print_late_outcome(shots)
	sim.paused = true
	root.get_node("RTSAudio").world_3d = null
	var exercised := native_ticks > 0 if sim.native_movement else true
	quit(0 if exercised and sim.match_state.status == "finished" else 6)


func _run_fixed_late_wave(shots: Array) -> void:
	var limit: int = sim.tick + sim.TICK_RATE * 90
	while mini(shots[0], mini(shots[1], shots[2])) < 8 and sim.match_state.status == "playing" and sim.tick < limit:
		sim.step_ticks(1)
	if mini(shots[0], mini(shots[1], shots[2])) < 8:
		push_error("The final wave did not engage both defenders: " + str(shots))
		quit(6)
		return

	var ticks: int = 12 * sim.TICK_RATE
	var start_tick: int = sim.tick
	var initial_orders: int = sim.profile_usec.orders
	var initial_native_turns: int = sim.native_combat_turns
	var initial_vision_updates := _managed_vision_updates()
	var initial_fallbacks: int = sim.native_movement_fallbacks
	var initial_native: int = sim.native_movement_ticks
	var start := Time.get_ticks_usec()
	sim.step_ticks(ticks)
	var elapsed := Time.get_ticks_usec() - start
	if sim.tick != start_tick + ticks:
		push_error("The mission ended before the fixed combat sample completed.")
		quit(6)
		return

	print("FIXED_COMBAT ", JSON.stringify({"tick":sim.tick, "state":Wire.digest(sim), "shots":shots,
		"vision":_vision_digest(), "native_combat_turns":sim.native_combat_turns - initial_native_turns,
		"managed_vision_updates":_managed_vision_updates() - initial_vision_updates,
		"elapsed_s":float(elapsed) / 1000000.0, "orders_ms_tick":float(sim.profile_usec.orders - initial_orders) / ticks / 1000.0,
		"native_ticks":sim.native_movement_ticks - initial_native, "fallback_ticks":sim.native_movement_fallbacks - initial_fallbacks}))
	sim.step_ticks(limit - int(sim.tick))
	_print_late_outcome(shots)
	quit(0 if sim.match_state.status == "finished" else 6)


func _managed_vision_updates() -> int:
	return sim.vision.coverage_kernel_updates if sim.vision else 0


func _vision_digest() -> String:
	if not sim.vision:
		return ""
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	for pid in [1, 2, 3]:
		var sight = sim.vision._players.get(pid)
		if sight:
			digest.update(sight.cells)
			digest.update(sight.last_seen.to_byte_array())
	return digest.finish().hex_encode()


func _print_late_outcome(shots: Array) -> void:
	print("LATE_OUTCOME ", JSON.stringify({"movement":_movement_backend(), "status":sim.match_state.status,
		"reason":sim.match_state.get("reason", ""), "temple_hp":sim.match_state.temple_hp, "shots":shots,
		"tick":sim.tick, "state":Wire.digest(sim)}))


func _grid_backend() -> String:
	if not managed_backend.is_empty():
		return "csharp"
	return "cpp" if sim.native_crowd_grid else "gdscript"

func _movement_backend() -> String:
	if not managed_backend.is_empty():
		return managed_backend
	if sim.native_movement:
		return "cpp_batch"
	return "cpp_grid" if sim.native_crowd_grid else "gdscript"


func _issue_crossing_orders() -> bool:
	for seat in range(squads.size()):
		if squads[seat].is_empty():
			continue
		var result: Dictionary = sim.issue_command(squads[seat], "move", Vector2(448, LANES[seat]))
		if result.accepted != squads[seat].size():
			push_error("Cross-map move rejected for player %d" % (seat + 1))
			return false
	return true


func _run_fixed_crossing() -> void:
	if not _issue_crossing_orders():
		quit(4)
		return
	var previous := 0
	for checkpoint in [24, 128, 512, 1536, 3072, 4704]:
		sim.step_ticks(checkpoint - previous)
		previous = checkpoint
		var tags: Array = sim.units.keys()
		tags.sort()
		var positions := PackedVector2Array()
		for tag in tags:
			positions.append(sim.units[tag].pos)
		print("FIXED ", JSON.stringify({"tick":sim.tick,
			"positions":positions.to_byte_array().hex_encode().sha256_text(), "state":Wire.digest(sim),
			"native_ticks":sim.native_movement_ticks, "fallback_ticks":sim.native_movement_fallbacks}))
	quit(0 if sim.tick == previous and (not sim.native_movement or sim.native_movement_ticks > 0) else 5)


func _run_crossing() -> void:
	var native_requested: bool = sim.native_crowd_grid != null
	var initial_tick: int = sim.tick
	var steering_usec: int = sim.profile_usec.steering
	var start := Time.get_ticks_usec()
	if not _issue_crossing_orders():
		quit(4)
		return
	var order_ms := (Time.get_ticks_usec() - start) / 1000.0
	var moved := {}
	var crossed := {}
	var movement_seconds := [[], []]
	var arrival_seconds := [[], []]
	var arrival_game_seconds := [[], []]
	var frames: Array[float] = []
	var world: Array[float] = []
	var hud: Array[float] = []
	var calls: Array[float] = []
	var last := Time.get_ticks_usec()
	var now := last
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
		var seconds := (now - start) / 1000000.0
		for index in movers.size():
			var unit := movers[index]
			center += unit.pos
			var seat: int = unit.owner - 1
			if not moved.has(unit.tag) and unit.vel.length_squared() > 0.05 \
					and staged[index].distance_squared_to(unit.pos) >= MOVEMENT_START_DISTANCE_SQUARED:
				moved[unit.tag] = true
				movement_seconds[seat].append(seconds)
			if unit.pos.x >= EAST_LINE and not crossed.has(unit.tag):
				crossed[unit.tag] = true
				arrival_seconds[seat].append(seconds)
				arrival_game_seconds[seat].append(float(sim.tick - initial_tick) / sim.TICK_RATE)
		battle.world_3d.set_focus(center / float(movers.size()), 105.0)
	var elapsed := (now - start) / 1000000.0
	var ticks: int = sim.tick - initial_tick
	var armies: Array[Dictionary] = []
	for seat in range(squads.size()):
		var size := squads[seat].size()
		if size == 0:
			continue
		var half := ceili(size * 0.5) - 1
		var tail := ceili(size * 0.9) - 1
		var started: Array = movement_seconds[seat]
		var arrivals: Array = arrival_seconds[seat]
		armies.append({"player":seat + 1, "troops":size, "started":started.size(), "crossed":arrivals.size(),
			"median_start_s":started[half] if half < started.size() else null,
			"median_s":arrivals[half] if half < arrivals.size() else null,
			"median_game_s":arrival_game_seconds[seat][half] if half < arrivals.size() else null,
			"p90_s":arrivals[tail] if tail < arrivals.size() else null,
			"last_s":arrivals.back() if arrivals.size() == size else null})
	var native_ok: bool = (not native_requested or sim.native_crowd_grid != null) \
		and (not sim.native_movement or sim.native_movement_ticks > 0)
	var steady_frames: Array[float] = []
	var frame_end := order_ms
	var over_budget := 0
	var steady_ms := 0.0
	for frame_ms in frames:
		frame_end += frame_ms
		if frame_end >= 5000.0 and frame_end <= 65000.0:
			steady_frames.append(frame_ms)
			steady_ms += frame_ms
			if frame_ms > 1000.0 / 60.0:
				over_budget += 1
	print("CROSSING ", JSON.stringify({"crowd_grid":_grid_backend(),
		"native_ok":native_ok, "movement":_movement_backend(), "troops":movers.size(),
		"native_ticks":sim.native_movement_ticks, "fallback_ticks":sim.native_movement_fallbacks,
		"supply":[sim.players[1].supply_used,sim.players[2].supply_used], "armies":armies,
		"east_line_x":EAST_LINE, "crossed":crossed.size(), "order_ms":order_ms, "wall_s":elapsed,
		"fps":frames.size() / (elapsed - order_ms / 1000.0),
		"p95_ms":_percentile(frames, 0.95),
		"steady_fps":steady_frames.size() * 1000.0 / maxf(1.0, steady_ms),
		"steady_p95_ms":_percentile(steady_frames, 0.95) if not steady_frames.is_empty() else null,
		"steady_over_budget_pct":over_budget * 100.0 / maxi(1, steady_frames.size()),
		"ticks_s":ticks / elapsed, "selected":battle.selected_tags.size(),
		"steering_ms_tick":float(sim.profile_usec.steering - steering_usec) / maxi(ticks, 1) / 1000.0,
		"world_p50":_percentile(world, 0.5), "hud_p50":_percentile(hud, 0.5),
		"draw_calls_p50":_percentile(calls, 0.5)}))
	await _capture("cross-map")
	sim.paused = true
	root.get_node("RTSAudio").world_3d = null
	quit(0 if native_ok and crossed.size() == movers.size() else 5)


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
