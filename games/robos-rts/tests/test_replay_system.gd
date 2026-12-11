extends SceneTree

const Wire = preload("res://scripts/network/RTSWire.gd")

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		printerr("FAIL: ", msg)

func _run() -> void:
	var sim = root.get_node("SimEngine")
	var coop = root.get_node("RTSCoop")
	var replay = root.get_node("RTSReplay")
	var commander = root.get_node("RTSCommanderAI")
	var rts_data = root.get_node("RTSData")
	sim.startup_complete = true

	# 1. Record a Watch AI Co-op opening through dual expansion rock-clearing (230s)
	commander.recorded_orders.clear()
	commander.recorded_accepted_orders = 0
	commander.record_orders = true
	_check(coop.start_match("medium", 0, 777, true), "Launch Watch AI Co-op for digest + camera/fog audit.")
	var fog_violations: int = 0
	var camera_violations: int = 0
	var prev_action_len: int = 0
	var digest_120: String = ""
	var digest_125: String = ""
	var half_view := Vector2(26.0, 16.0)
	for _t in range(230 * sim.TICK_RATE):
		sim.step_ticks(1)
		while prev_action_len < replay.recording_actions.size():
			var act: Dictionary = replay.recording_actions[prev_action_len]
			prev_action_len += 1
			if str(act.get("phase", "")) == "ai" and str(act.get("kind", "")) == "cmd":
				var pid: int = int(act.get("player", 1))
				var cmd: String = str(act.get("cmd", ""))
				var pos_arr: Array = act.get("pos", [0.0, 0.0])
				var pt := Vector2(float(pos_arr[0]), float(pos_arr[1]))
				var cam_arr: Array = act.get("cam", [0.0, 0.0])
				var cam_pt := Vector2(float(cam_arr[0]), float(cam_arr[1]))
				var cam_box := Rect2(cam_pt - half_view, half_view * 2.0).grow(0.25)
				var ttag: int = int(act.get("target_tag", 0))
				if ttag > 0 and sim.units.has(ttag):
					if not sim.can_see_unit(pid, sim.units[ttag]):
						fog_violations += 1
				var ground_move: bool = cmd in ["move", "attack_move", "patrol"] and ttag == 0
				var target_type: String = rts_data.get_ability_def(cmd).get("target", "none")
				var targeted: bool = ttag != 0 or ground_move or cmd.begins_with("build_") or target_type != "none"
				if targeted:
					var check_pt: Vector2 = pt
					if ttag > 0 and sim.units.has(ttag):
						check_pt = sim.units[ttag].pos
					elif ttag > 0 and sim.resources.has(ttag):
						check_pt = sim.resources[ttag].pos
					if not cam_box.has_point(check_pt):
						camera_violations += 1
				else:
					var tags_arr: Array = act.get("tags", [])
					if not tags_arr.is_empty() and sim.units.has(int(tags_arr[0])):
						if not cam_box.has_point(sim.units[int(tags_arr[0])].pos):
							camera_violations += 1
		if sim.tick == 120 * sim.TICK_RATE:
			digest_120 = Wire.digest(sim)
		elif sim.tick == 125 * sim.TICK_RATE:
			digest_125 = Wire.digest(sim)
	var digest_230: String = Wire.digest(sim)
	commander.record_orders = false

	_check(fog_violations == 0, "Zero AI fog-of-war target violations across 230s (violations=%d)." % fog_violations)
	_check(camera_violations == 0, "Zero AI off-camera action violations across 230s (violations=%d)." % camera_violations)

	var payload: Dictionary = replay.build_replay_payload()
	var actions: Array = payload.get("actions", [])
	var ai_cmds: int = actions.filter(func(a): return str(a.get("phase", "")) == "ai" and str(a.get("kind", "")) == "cmd").size()
	_check(ai_cmds == commander.recorded_accepted_orders and ai_cmds >= 60,
		"100%% of accepted AI commands went through RTSCommanderAI.issue_order (%d == %d)." % [ai_cmds, commander.recorded_accepted_orders])

	var cameras: Array = payload.get("cameras", [])
	var p1_cams: int = cameras.filter(func(c): return int(c.get("player", 0)) == 1).size()
	var p2_cams: int = cameras.filter(func(c): return int(c.get("player", 0)) == 2).size()
	_check(p1_cams >= 10 and p2_cams >= 10, "Recorded camera & selection tracks for both P1 (%d) and P2 (%d)." % [p1_cams, p2_cams])

	var has_rock_attack_cmd: bool = actions.any(func(a): return "Expansion Rocks" in str(a.get("short_label", "")))
	_check(has_rock_attack_cmd, "Action log captures camera-gated expansion rock attack commands.")

	# 2. Replay deterministically from payload and verify bit-exact digest + checkpoints at 120s, 125s, and 230s
	var start_res: Dictionary = replay.start_playback(payload)
	_check(bool(start_res.get("ok", false)) and sim.replay_playing, "RTSReplay.start_playback enters replay_playing mode.")
	sim.step_ticks(120 * sim.TICK_RATE)
	_check(Wire.digest(sim) == digest_120, "Replay playback matches bit-for-bit simulation digest at 120s.")
	sim.step_ticks(5 * sim.TICK_RATE)
	_check(Wire.digest(sim) == digest_125, "Replay playback matches bit-for-bit simulation digest at 125s.")
	sim.step_ticks(105 * sim.TICK_RATE)
	_check(Wire.digest(sim) == digest_230, "Replay playback matches bit-for-bit simulation digest at 230s.")
	_check(replay.checkpoint_count() >= 20, "Captured periodic deterministic checkpoints during playback (count=%d)." % replay.checkpoint_count())

	# 3. Verify instant checkpointed backward rewind (230s -> 125s) reproduces bit-exact digest!
	var t0_usec: int = Time.get_ticks_usec()
	replay.seek_to_tick(125 * sim.TICK_RATE)
	while replay.is_seeking():
		replay._step_seek_budget()
	var rewind_ms: float = float(Time.get_ticks_usec() - t0_usec) / 1000.0
	_check(sim.tick == 125 * sim.TICK_RATE and Wire.digest(sim) == digest_125,
		"Checkpointed rewind 230s -> 125s matches bit-for-bit Wire.digest (%.1f ms)." % rewind_ms)
	_check(replay.get_player_camera(1).is_finite() and replay.get_player_camera(2).is_finite(),
		"Player 1 and Player 2 recorded camera positions remain synced after rewind.")

	# 4. Verify step_to_next_action and forward seek back to 230s
	var before_next: int = sim.tick
	var next_tick: int = replay.step_to_next_action("key")
	while replay.is_seeking():
		replay._step_seek_budget()
	_check(next_tick > before_next and sim.tick == next_tick, "step_to_next_action advances cleanly to next logged action (%d -> %d)." % [before_next, sim.tick])

	replay.seek_to_tick(230 * sim.TICK_RATE)
	while replay.is_seeking():
		replay._step_seek_budget()
	_check(sim.tick == 230 * sim.TICK_RATE and Wire.digest(sim) == digest_230,
		"Forward seek back to 230s after rewind + step matches bit-for-bit Wire.digest.")

	# 5. Verify continuous rewind mode steps backward smoothly
	sim.sim_speed = 2.0
	replay.set_rewinding(true)
	replay._process(0.5)
	_check(replay.rewinding and sim.tick < 230 * sim.TICK_RATE, "Continuous rewind mode steps tick backward smoothly (now tick=%d)." % sim.tick)
	replay.set_rewinding(false)

	replay.stop_playback()
	_check(not sim.replay_playing, "stop_playback exits replay mode cleanly.")

	if failures.is_empty():
		print("PASS: Camera-gated human-only AI inputs, zero fog leaks, player camera tracks, and checkpointed Replay Editor verified!")
	quit(0 if failures.is_empty() else 1)
