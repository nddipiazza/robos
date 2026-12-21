extends Node

signal replay_saved(path: String)
signal playback_changed

const FORMAT_VERSION: String = "robos.rts.replay.v2"
const USER_REPLAY_DIR: String = "user://replays"
const BUNDLED_REPLAY_DIR: String = "res://replays"
const SEEK_BUDGET_USEC: int = 24000
const CHECKPOINT_INTERVAL_TICKS: int = 320

var loading_replay: bool = false
var recording_active: bool = false
var recording_saved: bool = false
var last_saved_path: String = ""
var recording_header: Dictionary = {}
var recording_actions: Array[Dictionary] = []
var recording_milestones: Array[Dictionary] = []
var recording_cameras: Array[Dictionary] = []
var _last_recorded_cam: Dictionary = {}
var _recording_seq: int = 0

var active_replay_path: String = ""
var playback_header: Dictionary = {}
var playback_actions: Array[Dictionary] = []
var playback_milestones: Array[Dictionary] = []
var playback_cameras: Array[Dictionary] = []
var _playback_pre: Array[Dictionary] = []
var _playback_ai: Array[Dictionary] = []
var _cursor_pre: int = 0
var _cursor_ai: int = 0
var _cursor_display: int = 0
var _cursor_cam: int = 0
var _filter_cache: Dictionary = {}
var _checkpoints: Dictionary = {}

var player_cameras: Dictionary = {1: Vector2.INF, 2: Vector2.INF, 3: Vector2.INF}
var player_selections: Dictionary = {1: [], 2: [], 3: []}

var seeking_target_tick: int = -1
var _seek_resume_paused: bool = false
var _seek_resume_speed: float = 1.0
var rewinding: bool = false
var _rewind_accum_ticks: float = 0.0

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USER_REPLAY_DIR))
	SimEngine.rock_attacked.connect(_on_rock_attacked)

func _process(delta: float) -> void:
	if not SimEngine.replay_playing:
		seeking_target_tick = -1
		rewinding = false
		return
	if rewinding:
		if SimEngine.tick <= 0:
			rewinding = false
			SimEngine.paused = true
			playback_changed.emit()
		else:
			var rate_mult: float = maxf(0.5, SimEngine.sim_speed) * 2.0
			_rewind_accum_ticks += delta * float(SimEngine.TICK_RATE) * rate_mult
			var back_ticks: int = int(floor(_rewind_accum_ticks))
			if back_ticks >= 4:
				_rewind_accum_ticks -= float(back_ticks)
				var dest: int = maxi(0, SimEngine.tick - back_ticks)
				_seek_immediate_with_checkpoint(dest)
				if dest == 0:
					rewinding = false
					SimEngine.paused = true
					playback_changed.emit()
	elif seeking_target_tick >= 0:
		_step_seek_budget()
	_advance_display_cursor()
	_sync_cameras_to_tick(SimEngine.tick)

static func format_clock(seconds: float, tenths: bool = false) -> String:
	var s: float = maxf(0.0, seconds)
	var mins: int = int(floor(s / 60.0))
	var secs: int = int(floor(s)) % 60
	if tenths:
		var dec: int = int(floor(fmod(s, 1.0) * 10.0))
		return "%02d:%02d.%d" % [mins, secs, dec]
	return "%02d:%02d" % [mins, secs]

func is_seeking() -> bool:
	return SimEngine.replay_playing and seeking_target_tick >= 0

func total_ticks() -> int:
	if not SimEngine.replay_playing:
		return SimEngine.tick
	var summary: Dictionary = playback_header.get("summary", {})
	var recorded_end: int = int(summary.get("duration_ticks", 0))
	if recorded_end <= 0 and not playback_actions.is_empty():
		recorded_end = int(playback_actions[-1].get("tick", 0))
	return maxi(recorded_end, SimEngine.tick)

func total_seconds() -> float:
	return float(total_ticks()) * SimEngine.TICK_DT

func stop_playback() -> void:
	seeking_target_tick = -1
	rewinding = false
	_rewind_accum_ticks = 0.0
	active_replay_path = ""
	playback_header.clear()
	playback_actions.clear()
	playback_milestones.clear()
	playback_cameras.clear()
	_playback_pre.clear()
	_playback_ai.clear()
	_checkpoints.clear()
	_cursor_pre = 0
	_cursor_ai = 0
	_cursor_display = 0
	_cursor_cam = 0
	player_cameras = {1: Vector2.INF, 2: Vector2.INF, 3: Vector2.INF}
	player_selections = {1: [], 2: [], 3: []}
	_filter_cache.clear()
	if SimEngine.replay_playing:
		SimEngine.replay_playing = false
		playback_changed.emit()

func on_scenario_initialized(kind: String, source_data: Dictionary, extra_meta: Dictionary = {}) -> void:
	if loading_replay:
		return
	if SimEngine.replay_playing:
		stop_playback()
	if SimEngine.remote_replica or kind == "title_empty":
		recording_active = false
		return
	if recording_active and not recording_saved and _recording_seq >= 8 and SimEngine.tick >= 15 * SimEngine.TICK_RATE:
		save_current_replay()
	recording_active = true
	recording_saved = false
	last_saved_path = ""
	_recording_seq = 0
	recording_actions.clear()
	recording_milestones.clear()
	recording_cameras.clear()
	_last_recorded_cam.clear()
	var now_str: String = Time.get_datetime_string_from_system(false, true)
	recording_header = {
		"format": FORMAT_VERSION,
		"created_at": now_str,
		"kind": kind,
		"title": SimEngine.scenario_name if not SimEngine.scenario_name.is_empty() else "Starfall Command Mission",
		"setup": {
			"kind": kind,
			"source_data": source_data.duplicate(true),
			"extra": extra_meta.duplicate(true),
			"seed": SimEngine.rng_seed,
			"rapid_fighter_switching": true,
			"timed_howitzer_switching": true,
			"staggered_coop_targeting": true,
			"shared_march_routes": true,
			"coop_combat_help": true,
			"coop_combat_help_continuity": true,
			"nearest_rally_exit": true,
			"default_worker_rally_exit": true,
			"construction_roof_landings": true,
			"upfront_construction_payment": true,
			"requires_hub_operations": true,
			"requires_armory_for_upgrades": true,
			"effective_vale_armory_upgrades": true,
			"reference_armor_times": true,
			"reference_vehicle_armory_times": true,
		},
		"summary": {},
	}
	sync_recording_metadata()

func sync_recording_metadata() -> void:
	if not recording_active:
		return
	var players_meta: Dictionary = {}
	for pid in [1, 2, 3]:
		if SimEngine.players.has(pid):
			var pd: Dictionary = SimEngine.players[pid]
			players_meta[str(pid)] = {
				"name": str(pd.get("name", "Commander %d" % pid)),
				"faction": str(pd.get("faction", "humans")),
			}
	var setup: Dictionary = recording_header.get("setup", {})
	setup["seed"] = SimEngine.rng_seed
	setup["players"] = players_meta
	if SimEngine.is_coop():
		var diff: String = str(SimEngine.match_state.get("difficulty", "medium"))
		var intensity: int = int(SimEngine.match_state.get("intensity", 0))
		var watch_ai: bool = bool(SimEngine.match_state.get("watching_ai", RTSCoop.watching_ai))
		setup["difficulty"] = diff
		setup["intensity"] = intensity
		setup["watching_ai"] = watch_ai
		setup["ai_seats"] = SimEngine.match_state.get("ai_seats", []).duplicate()
		setup["enemy_archetype"] = str(SimEngine.match_state.get("enemy_archetype", ""))
		if SimEngine.match_state.has("coop_commanders"):
			setup["coop_commanders"] = (SimEngine.match_state["coop_commanders"] as Dictionary).duplicate(true)
			setup["legacy_vale_surge"] = bool(SimEngine.match_state.get("legacy_vale_surge", false))
			setup["vale_full_starting_cooldowns"] = bool(SimEngine.match_state.get("vale_full_starting_cooldowns", false))
			setup["vaelis_initial_spawn_seconds"] = int(SimEngine.match_state["vaelis_initial_spawn_seconds"])
		setup["enemy_faction"] = str(SimEngine.match_state.get("enemy_faction", ""))
		setup["fast_lane_rock_breaking"] = bool(SimEngine.match_state.get("fast_lane_rock_breaking", false))
		setup["main_ramp_rocks"] = bool(SimEngine.match_state.get("main_ramp_rocks", false))
		setup["objective_vision"] = SimEngine.match_state.get("objective_vision", {}).duplicate()
		setup["auto_target_expansion_rocks"] = bool(SimEngine.match_state.get("auto_target_expansion_rocks", false))
		setup["expansion_vent_rocks"] = bool(SimEngine.match_state.get("expansion_vent_rocks", false))
		setup["harrier_orbital_entry"] = bool(SimEngine.match_state.get("harrier_orbital_entry", false))
		setup["monolith_cluster_storms"] = bool(SimEngine.match_state.get("monolith_cluster_storms", false))
		setup["raider_medic_escort"] = bool(SimEngine.match_state.get("raider_medic_escort", false))
		setup["vale_limited_workshop_roster"] = bool(SimEngine.match_state.get("vale_limited_workshop_roster", false))
		setup["vale_separate_research_tracks"] = bool(SimEngine.match_state.get("vale_separate_research_tracks", false))
		setup["vale_shared_vehicle_weapons"] = bool(SimEngine.match_state.get("vale_shared_vehicle_weapons", false))
		setup["vale_anti_air_turrets"] = bool(SimEngine.match_state.get("vale_anti_air_turrets", false))
		setup["vaelis_damaging_stuns"] = bool(SimEngine.match_state.get("vaelis_damaging_stuns", false))
		setup["vaelis_combat_balance"] = bool(SimEngine.match_state.get("vaelis_combat_balance", false))
		setup["longer_crystal_trips"] = bool(SimEngine.match_state.get("longer_crystal_trips", false))
		setup["borer_storm_blasts"] = bool(SimEngine.match_state.get("borer_storm_blasts", false))
		setup["borer_temple_impact_damage"] = bool(SimEngine.match_state.get("borer_temple_impact_damage", false))
		setup["borer_air_targetable"] = bool(SimEngine.match_state.get("borer_air_targetable", false))
		setup["side_borer_sites"] = bool(SimEngine.match_state.get("side_borer_sites", false))
		setup["expanded_borer_schedule"] = bool(SimEngine.match_state.get("expanded_borer_schedule", false))
		setup["timed_raider_research"] = bool(SimEngine.match_state.get("timed_raider_research", false))
		setup["coop_keep_cooling_target"] = bool(SimEngine.match_state.get("coop_keep_cooling_target", false))
		var diff_label: String = ("Brutal+ %d" % intensity) if intensity > 0 else diff.capitalize()
		recording_header["title"] = "The Lantern Vault — %s (%s)" % [
			"Watch AI Co-op" if watch_ai else "Co-op Mission",
			diff_label,
		]
	elif SimEngine.campaign != null:
		recording_header["title"] = "Campaign — %s (%s)" % [SimEngine.scenario_name, str(SimEngine.campaign.difficulty).capitalize()]
	elif str(SimEngine.match_state.get("mode", "")) == "1p_vs_ai":
		recording_header["title"] = "%s — 1v1 vs AI (%s)" % [
			SimEngine.scenario_name,
			str(SimEngine.match_state.get("difficulty", "normal")).capitalize(),
		]
	recording_header["setup"] = setup

func _categorize_command(cmd: String) -> String:
	var c: String = cmd.to_lower()
	if c == "harvest" or c == "return_cargo" or c == "fill_gas":
		return "harvest"
	if c.begins_with("build_") or c == "build" or c == "cancel_construction" or c == "resume_construction" or c.begins_with("attach_"):
		return "build"
	if c.begins_with("train_") or c.begins_with("morph_") or c == "larva_morph_unit" or c == "cancel_training":
		return "train"
	if c.begins_with("research_") or c == "upgrade_hub" or c == "fortify_hub" or c.begins_with("evolve_"):
		return "research"
	if c in ["attack", "attack_move", "attack_target", "force_attack", "patrol", "hold_position", "stop"]:
		return "combat"
	if c in ["move", "follow"]:
		return "move"
	return "ability"

func _describe_command(owner_id: int, actor_name: String, unit_type: String, unit_count: int, cmd: String, target_pos: Vector2, target_tag: int, extra: String) -> Dictionary:
	var c: String = cmd.to_lower()
	var focus_pt: Vector2 = target_pos
	var first_u_pos: Vector2 = Vector2.ZERO
	var unit_label: String = str(RTSData.get_unit_def(unit_type).get("name", unit_type.replace("_", " ").capitalize()))
	if unit_count > 1:
		unit_label = "%d %s" % [unit_count, unit_label]
	var verb: String = c.replace("_", " ").capitalize()
	if c.begins_with("build_"):
		var stype: String = c.trim_prefix("build_")
		var sname: String = str(RTSData.get_unit_def(stype).get("name", stype.replace("_", " ").capitalize()))
		verb = "Build %s @ (%d, %d)" % [sname, roundi(target_pos.x), roundi(target_pos.y)]
	elif c == "build" and not extra.is_empty():
		var sname2: String = str(RTSData.get_unit_def(extra).get("name", extra.replace("_", " ").capitalize()))
		verb = "Build %s @ (%d, %d)" % [sname2, roundi(target_pos.x), roundi(target_pos.y)]
	elif c.begins_with("train_"):
		var utype: String = c.trim_prefix("train_")
		var uname: String = str(RTSData.get_unit_def(utype).get("name", utype.replace("_", " ").capitalize()))
		verb = "Train %s (%s)" % [uname, unit_label]
	elif c.begins_with("research_"):
		var rname: String = c.trim_prefix("research_").replace("_", " ").capitalize()
		verb = "Research %s" % rname
	elif c == "emplace":
		verb = "Emplace %s (Siege Mode)" % unit_label
	elif c == "mobilize":
		verb = "Mobilize %s" % unit_label
	elif c == "surge":
		verb = "Activate Surge (%s)" % unit_label
	elif c.begins_with("calldown_"):
		var cd_name: String = str(RTSData.get_ability_def(c).get("name", c.trim_prefix("calldown_").replace("_", " ").capitalize()))
		if target_pos != Vector2.ZERO and target_pos.is_finite():
			verb = "Top-Bar: %s @ (%d, %d)" % [cd_name, roundi(target_pos.x), roundi(target_pos.y)]
		else:
			verb = "Top-Bar: %s" % cd_name
	elif c.begins_with("vaelis_"):
		var h_name: String = str(RTSData.get_ability_def(c).get("name", c.trim_prefix("vaelis_").replace("_", " ").capitalize()))
		if target_pos != Vector2.ZERO and target_pos.is_finite():
			verb = "Vaelis: %s @ (%d, %d)" % [h_name, roundi(target_pos.x), roundi(target_pos.y)]
		else:
			verb = "Vaelis: %s" % h_name
	elif c in ["attack", "attack_move", "attack_target", "force_attack"]:
		if target_tag > 0 and SimEngine.units.has(target_tag):
			var tgt: Dictionary = SimEngine.units[target_tag]
			focus_pt = tgt.get("pos", target_pos)
			var tname: String = str(tgt.get("name", tgt.get("unit_type", "target")))
			var tid: String = str(tgt.get("id", ""))
			if tid == "exp_north_rock":
				tname = "North Expansion Rocks"
			elif tid == "exp_east_rock":
				tname = "East Expansion Rocks"
			elif tid == "nw_lane_rock":
				tname = "NW Causeway Rocks"
			elif tid == "se_lane_rock":
				tname = "SE Causeway Rocks"
			verb = "Attack %s (%s)" % [tname, unit_label]
		else:
			verb = "Attack-Move (%d, %d) (%s)" % [roundi(target_pos.x), roundi(target_pos.y), unit_label]
	elif c == "harvest":
		if target_tag > 0 and SimEngine.units.has(target_tag):
			var gtap: Dictionary = SimEngine.units[target_tag]
			focus_pt = gtap.get("pos", target_pos)
			verb = "Harvest Aether (%s)" % unit_label
		elif target_tag > 0 and SimEngine.resources.has(target_tag):
			var res: Dictionary = SimEngine.resources[target_tag]
			focus_pt = res.get("pos", target_pos)
			verb = "Harvest Crystal @ (%d, %d)" % [roundi(focus_pt.x), roundi(focus_pt.y)]
		else:
			verb = "Harvest Resources (%s)" % unit_label
	elif c == "move":
		verb = "Move (%d, %d) (%s)" % [roundi(target_pos.x), roundi(target_pos.y), unit_label]
	if focus_pt == Vector2.ZERO:
		focus_pt = first_u_pos
	return {
		"label": "%s: %s" % [actor_name, verb],
		"short_label": verb,
		"focus": [snappedf(focus_pt.x, 0.1), snappedf(focus_pt.y, 0.1)],
	}

func record_camera_state(pid: int, center: Vector2, selected_tags: Array = [], force: bool = false) -> void:
	if not recording_active or loading_replay or SimEngine.replay_playing or pid <= 0 or not center.is_finite():
		return
	var clean_sel: Array[int] = []
	for raw_t in selected_tags:
		clean_sel.append(int(raw_t))
		if clean_sel.size() >= 36:
			break
	var prev: Dictionary = _last_recorded_cam.get(pid, {})
	if not prev.is_empty() and not force:
		var prev_pos: Vector2 = prev.get("pos", Vector2.INF)
		var prev_sel: Array = prev.get("sel", [])
		var prev_tick: int = int(prev.get("tick", -999))
		var same_sel: bool = (prev_sel.size() == clean_sel.size())
		if same_sel:
			for si in range(clean_sel.size()):
				if int(prev_sel[si]) != clean_sel[si]:
					same_sel = false
					break
		if same_sel and prev_pos.is_finite() and prev_pos.distance_to(center) < 1.2:
			return
		if same_sel and SimEngine.tick - prev_tick < 4:
			return
	_last_recorded_cam[pid] = {"tick": SimEngine.tick, "pos": center, "sel": clean_sel.duplicate()}
	recording_cameras.append({
		"tick": SimEngine.tick,
		"player": pid,
		"pos": [snappedf(center.x, 0.1), snappedf(center.y, 0.1)],
		"sel": clean_sel,
	})

func record_command(sim_phase: String, unit_tags: Array, cmd_type: String, target_pos: Vector2, target_tag: int, extra: String, queue: bool, stay_on_route: bool, campaign_order: bool) -> void:
	if not recording_active or loading_replay or SimEngine.replay_playing or unit_tags.is_empty():
		return
	var phase: String = "ai" if sim_phase == "ai" else "pre"
	var clean_tags: Array[int] = []
	var owner_id: int = 1
	var primary_utype: String = ""
	var fallback_focus: Vector2 = target_pos
	for raw_t in unit_tags:
		var t: int = int(raw_t)
		clean_tags.append(t)
		if primary_utype.is_empty() and SimEngine.units.has(t):
			var u: Dictionary = SimEngine.units[t]
			owner_id = int(u.get("owner", 1))
			primary_utype = str(u.get("unit_type", "unit"))
			if fallback_focus == Vector2.ZERO:
				fallback_focus = u.get("pos", Vector2.ZERO)
	var actor_name: String = str(SimEngine.players.get(owner_id, {}).get("name", "Commander %d" % owner_id))
	var desc: Dictionary = _describe_command(owner_id, actor_name, primary_utype, clean_tags.size(), cmd_type, target_pos, target_tag, extra)
	var focus_arr: Array = desc["focus"]
	if float(focus_arr[0]) == 0.0 and float(focus_arr[1]) == 0.0 and fallback_focus != Vector2.ZERO:
		focus_arr = [snappedf(fallback_focus.x, 0.1), snappedf(fallback_focus.y, 0.1)]
	var cam_vec: Vector2 = RTSCommanderAI.camera_center(owner_id) if phase == "ai" else Vector2.INF
	if not cam_vec.is_finite():
		var last_c: Dictionary = _last_recorded_cam.get(owner_id, {})
		cam_vec = last_c.get("pos", Vector2(float(focus_arr[0]), float(focus_arr[1])))
	var cam_arr: Array = [snappedf(cam_vec.x, 0.1), snappedf(cam_vec.y, 0.1)]
	var cat: String = _categorize_command(cmd_type)
	_recording_seq += 1
	var cur_time: float = float(SimEngine.tick) * SimEngine.TICK_DT
	var entry: Dictionary = {
		"seq": _recording_seq,
		"tick": SimEngine.tick,
		"time": snappedf(cur_time, 0.001),
		"timestamp": format_clock(cur_time, true),
		"phase": phase,
		"kind": "cmd",
		"player": owner_id,
		"actor": actor_name,
		"unit_type": primary_utype,
		"category": cat,
		"cmd": cmd_type,
		"tags": clean_tags,
		"pos": [target_pos.x, target_pos.y],
		"target_tag": target_tag,
		"extra": extra,
		"queue": queue,
		"stay_on_route": stay_on_route,
		"campaign_order": campaign_order,
		"label": str(desc["label"]),
		"short_label": str(desc["short_label"]),
		"focus": focus_arr,
		"cam": cam_arr,
	}
	recording_actions.append(entry)
	recording_saved = false
	if cmd_type.to_lower() in ["build_colony_hub", "build_brood_nest", "build_heartstone"]:
		record_milestone("expo", "%s started Natural Expansion" % actor_name, Vector2(float(focus_arr[0]), float(focus_arr[1])))
	elif cmd_type.to_lower().begins_with("calldown_") or cmd_type.to_lower() == "vaelis_immobilization_wave":
		record_milestone("calldown", "%s: %s" % [actor_name, str(desc["short_label"])], Vector2(float(focus_arr[0]), float(focus_arr[1])))

func record_ai_modifier(mod_kind: String, unit_tag: int, center: Vector2 = Vector2.ZERO, radius_sq: float = 0.0) -> void:
	if not recording_active or loading_replay or SimEngine.replay_playing:
		return
	_recording_seq += 1
	var cur_time: float = float(SimEngine.tick) * SimEngine.TICK_DT
	recording_actions.append({
		"seq": _recording_seq,
		"tick": SimEngine.tick,
		"time": snappedf(cur_time, 0.001),
		"timestamp": format_clock(cur_time, true),
		"phase": "ai",
		"kind": "ai_mod",
		"mod": mod_kind,
		"unit_tag": unit_tag,
		"pos": [center.x, center.y],
		"radius_sq": radius_sq,
		"category": "internal",
	})

func record_surrender(player_id: int) -> void:
	if not recording_active or loading_replay or SimEngine.replay_playing:
		return
	_recording_seq += 1
	var cur_time: float = float(SimEngine.tick) * SimEngine.TICK_DT
	var actor_name: String = str(SimEngine.players.get(player_id, {}).get("name", "Commander %d" % player_id))
	recording_actions.append({
		"seq": _recording_seq,
		"tick": SimEngine.tick,
		"time": snappedf(cur_time, 0.001),
		"timestamp": format_clock(cur_time, true),
		"phase": "pre",
		"kind": "surrender",
		"player": player_id,
		"actor": actor_name,
		"category": "combat",
		"cmd": "surrender",
		"label": "%s: Surrendered" % actor_name,
		"short_label": "Surrendered",
		"focus": [SimEngine.map_width * 0.5, SimEngine.map_height * 0.5],
	})

func record_milestone(kind: String, label_text: String, pos: Vector2 = Vector2.ZERO) -> void:
	if not recording_active or loading_replay or SimEngine.replay_playing:
		return
	var cooldown_ticks: int = (180 if kind == "rock_clear" else 35) * SimEngine.TICK_RATE
	for prev in recording_milestones:
		if str(prev.get("label", "")) == label_text and SimEngine.tick - int(prev.get("tick", 0)) < cooldown_ticks:
			return
	var cur_time: float = float(SimEngine.tick) * SimEngine.TICK_DT
	recording_milestones.append({
		"tick": SimEngine.tick,
		"time": snappedf(cur_time, 0.1),
		"timestamp": format_clock(cur_time, false),
		"kind": kind,
		"label": label_text,
		"focus": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)],
	})

func _on_rock_attacked(rock_tag: int, attacker_owner: int, pos: Vector2) -> void:
	if not recording_active or SimEngine.replay_playing:
		return
	var rock: Dictionary = SimEngine.units.get(rock_tag, {})
	var rid: String = str(rock.get("id", ""))
	if attacker_owner == 3 and rid.ends_with("_lane_rock"):
		var lane_lbl: String = "NW Causeway Rocks" if rid == "nw_lane_rock" else "SE Causeway Rocks"
		if rid in SimEngine.CoopMission.MAIN_RAMP_ROCK_IDS:
			lane_lbl = "Southwest Main Ramp Rocks"
		record_milestone("rock_alert", "Enemy attacking %s" % lane_lbl, pos)
	elif attacker_owner in [1, 2] and rid.begins_with("exp_"):
		var exp_lbl: String = str(rock.get("name", "Expansion Rocks"))
		if rid == "exp_north_rock":
			exp_lbl = "North Expansion Rocks"
		elif rid == "exp_east_rock":
			exp_lbl = "East Expansion Rocks"
		record_milestone("rock_clear", "Clearing %s" % exp_lbl, pos)

func on_match_finished() -> void:
	if not recording_active or SimEngine.replay_playing:
		return
	record_milestone("finish", "Mission Finished (%s)" % str(SimEngine.match_state.get("reason", "complete")).replace("_", " ").capitalize())
	save_current_replay()

func build_replay_payload() -> Dictionary:
	sync_recording_metadata()
	var visible_action_count: int = 0
	for a in recording_actions:
		if str(a.get("category", "")) != "internal":
			visible_action_count += 1
	var state: Dictionary = SimEngine.match_state
	var summary: Dictionary = {
		"duration_ticks": SimEngine.tick,
		"duration_seconds": snappedf(float(SimEngine.tick) * SimEngine.TICK_DT, 0.1),
		"duration_text": format_clock(float(SimEngine.tick) * SimEngine.TICK_DT, false),
		"status": str(state.get("status", "playing")),
		"winner": int(state.get("winner", 0)),
		"reason": str(state.get("reason", "")),
		"action_count": visible_action_count,
		"raw_event_count": recording_actions.size(),
	}
	var payload: Dictionary = recording_header.duplicate(true)
	payload["summary"] = summary
	payload["milestones"] = recording_milestones.duplicate(true)
	payload["cameras"] = recording_cameras.duplicate(true)
	payload["actions"] = recording_actions.duplicate(true)
	return payload

func save_current_replay(custom_path: String = "") -> String:
	if not recording_active or recording_actions.is_empty():
		return ""
	if recording_saved and custom_path.is_empty() and not last_saved_path.is_empty():
		return last_saved_path
	var payload: Dictionary = build_replay_payload()
	var out_path: String = custom_path
	if out_path.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USER_REPLAY_DIR))
		var stamp: String = str(payload.get("created_at", "replay")).replace(":", "-").replace(" ", "_").replace("T", "_")
		var slug: String = str(payload.get("kind", "mission")).to_lower()
		out_path = "%s/%s-%s.rtsreplay.json" % [USER_REPLAY_DIR, stamp, slug]
	var fp := FileAccess.open(out_path, FileAccess.WRITE)
	if fp == null:
		return ""
	fp.store_string(JSON.stringify(payload, "\t"))
	fp.close()
	if custom_path.is_empty():
		recording_saved = true
		last_saved_path = out_path
	replay_saved.emit(out_path)
	return out_path

func list_replays() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var seen_titles := {}
	for dir_info in [[USER_REPLAY_DIR, false], [BUNDLED_REPLAY_DIR, true]]:
		var dir_path: String = str(dir_info[0])
		var bundled: bool = bool(dir_info[1])
		var dir := DirAccess.open(dir_path)
		if dir == null:
			continue
		dir.list_dir_begin()
		var fname: String = dir.get_next()
		while not fname.is_empty():
			if not dir.current_is_dir() and (fname.ends_with(".rtsreplay.json") or fname.ends_with(".replay.json")):
				var full_path: String = "%s/%s" % [dir_path, fname]
				var header: Dictionary = read_replay_summary(full_path)
				if not header.is_empty():
					header["path"] = full_path
					header["bundled"] = bundled
					var dedup_key: String = "%s|%s|%s" % [header.get("title", ""), header.get("created_at", ""), str(header.get("summary", {}).get("duration_ticks", 0))]
					if not seen_titles.has(dedup_key):
						seen_titles[dedup_key] = true
						entries.append(header)
			fname = dir.get_next()
		dir.list_dir_end()
	entries.sort_custom(func(a, b):
		if bool(a.get("bundled", false)) != bool(b.get("bundled", false)):
			return not bool(a.get("bundled", false))
		return str(a.get("created_at", "")) > str(b.get("created_at", ""))
	)
	return entries

func read_replay_summary(path: String) -> Dictionary:
	var data: Dictionary = load_replay_file(path)
	if data.is_empty():
		return {}
	return {
		"title": str(data.get("title", "Mission Replay")),
		"created_at": str(data.get("created_at", "")),
		"kind": str(data.get("kind", "coop")),
		"setup": data.get("setup", {}),
		"summary": data.get("summary", {}),
		"milestones": data.get("milestones", []),
	}

func load_replay_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var raw: String = FileAccess.get_file_as_string(path)
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary and str(parsed.get("format", "")).begins_with("robos.rts.replay"):
		return parsed
	return {}

func delete_replay(path: String) -> bool:
	if not path.begins_with(USER_REPLAY_DIR) or not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK

func start_playback(path_or_data: Variant) -> Dictionary:
	var data: Dictionary = {}
	var src_path: String = ""
	if path_or_data is String:
		src_path = str(path_or_data)
		data = load_replay_file(src_path)
	elif path_or_data is Dictionary:
		data = path_or_data
	if data.is_empty():
		return {"ok": false, "error": "Could not load replay file."}

	if recording_active and not recording_saved and _recording_seq >= 8 and SimEngine.tick >= 15 * SimEngine.TICK_RATE:
		save_current_replay()
	recording_active = false

	if RTSCoop.active():
		RTSCoop.leave()
	if RTSNetwork.match_active:
		RTSNetwork.leave_match()

	active_replay_path = src_path
	playback_header = {
		"format": str(data.get("format", FORMAT_VERSION)),
		"created_at": str(data.get("created_at", "")),
		"kind": str(data.get("kind", "coop")),
		"title": str(data.get("title", "Mission Replay")),
		"setup": data.get("setup", {}).duplicate(true),
		"summary": data.get("summary", {}).duplicate(true),
	}
	playback_milestones.clear()
	for m in data.get("milestones", []):
		if m is Dictionary:
			playback_milestones.append(m)
	playback_actions.clear()
	_playback_pre.clear()
	_playback_ai.clear()
	for raw_act in data.get("actions", []):
		if not (raw_act is Dictionary):
			continue
		var act: Dictionary = raw_act
		if str(act.get("phase", "pre")) == "ai":
			_playback_ai.append(act)
		else:
			_playback_pre.append(act)
		if str(act.get("category", "")) != "internal":
			playback_actions.append(act)
	playback_cameras.clear()
	for raw_cam in data.get("cameras", []):
		if raw_cam is Dictionary:
			playback_cameras.append(raw_cam)
	if playback_cameras.is_empty():
		for act_c in playback_actions:
			var cam_pt: Array = act_c.get("cam", act_c.get("focus", []))
			if cam_pt.size() >= 2 and (float(cam_pt[0]) != 0.0 or float(cam_pt[1]) != 0.0):
				playback_cameras.append({
					"tick": int(act_c.get("tick", 0)),
					"player": int(act_c.get("player", 1)),
					"pos": [float(cam_pt[0]), float(cam_pt[1])],
					"sel": act_c.get("tags", []),
				})
	_filter_cache.clear()
	_checkpoints.clear()
	seeking_target_tick = -1
	rewinding = false
	_rewind_accum_ticks = 0.0

	var load_res: Dictionary = _reload_playback_scenario()
	if not bool(load_res.get("ok", false)):
		stop_playback()
		return load_res
	_capture_checkpoint_at_current_tick()
	_sync_cameras_to_tick(0)
	SimEngine.paused = false
	playback_changed.emit()
	return {"ok": true, "title": playback_header["title"], "actions": playback_actions.size(), "cameras": playback_cameras.size()}

func _reset_initial_player_cameras() -> void:
	_cursor_cam = 0
	player_cameras = {1: Vector2.INF, 2: Vector2.INF, 3: Vector2.INF}
	player_selections = {1: [], 2: [], 3: []}
	for u in SimEngine.units.values():
		var opid: int = int(u.get("owner", 0))
		if opid in [1, 2, 3]:
			if bool(u.get("is_town_hall", false)) or (bool(u.get("is_structure", false)) and not (player_cameras[opid] as Vector2).is_finite()):
				player_cameras[opid] = u.pos
	for pid in [1, 2, 3]:
		if not (player_cameras[pid] as Vector2).is_finite():
			for u2 in SimEngine.units.values():
				if int(u2.get("owner", 0)) == pid:
					player_cameras[pid] = u2.pos
					break

func _sync_cameras_to_tick(target_tick: int) -> void:
	if playback_cameras.is_empty():
		return
	if _cursor_cam > 0 and int(playback_cameras[_cursor_cam - 1].get("tick", 0)) > target_tick:
		_reset_initial_player_cameras()
	while _cursor_cam < playback_cameras.size():
		var ev: Dictionary = playback_cameras[_cursor_cam]
		if int(ev.get("tick", 0)) > target_tick:
			break
		_cursor_cam += 1
		var pid: int = int(ev.get("player", 0))
		if pid in [1, 2, 3]:
			var pos_arr: Array = ev.get("pos", [])
			if pos_arr.size() >= 2:
				player_cameras[pid] = Vector2(float(pos_arr[0]), float(pos_arr[1]))
			if ev.has("sel"):
				player_selections[pid] = (ev["sel"] as Array).duplicate()

func get_player_camera(pid: int) -> Vector2:
	_sync_cameras_to_tick(SimEngine.tick)
	return player_cameras.get(pid, Vector2.INF)

func get_player_selection(pid: int) -> Array:
	_sync_cameras_to_tick(SimEngine.tick)
	var out: Array = []
	for raw_t in player_selections.get(pid, []):
		var t: int = int(raw_t)
		if SimEngine.units.has(t) and float(SimEngine.units[t].get("hp", 0.0)) > 0.0:
			out.append(t)
	return out

func checkpoint_count() -> int:
	return _checkpoints.size()

func _capture_checkpoint_at_current_tick() -> void:
	if not SimEngine.replay_playing or not SimEngine.can_checkpoint_replay():
		return
	var cur_t: int = SimEngine.tick
	if _checkpoints.has(cur_t):
		return
	_checkpoints[cur_t] = {
		"tick": cur_t,
		"cursor_pre": _cursor_pre,
		"cursor_ai": _cursor_ai,
		"sim": SimEngine.capture_replay_checkpoint(),
	}

func _find_nearest_checkpoint(max_tick: int) -> Dictionary:
	var best_t: int = -1
	for k in _checkpoints.keys():
		var ct: int = int(k)
		if ct <= max_tick and ct > best_t:
			best_t = ct
	if best_t < 0:
		return {}
	return _checkpoints[best_t]

func _restore_from_checkpoint(cp: Dictionary) -> void:
	SimEngine.restore_replay_checkpoint(cp["sim"])
	_cursor_pre = int(cp["cursor_pre"])
	_cursor_ai = int(cp["cursor_ai"])
	_advance_display_cursor()
	_sync_cameras_to_tick(SimEngine.tick)

func _reload_playback_scenario() -> Dictionary:
	_cursor_pre = 0
	_cursor_ai = 0
	_cursor_display = 0
	loading_replay = true
	SimEngine.replay_playing = true
	var setup: Dictionary = playback_header.get("setup", {})
	SimEngine.replay_nearest_rally_exit = bool(setup.get("nearest_rally_exit", false))
	SimEngine.replay_default_worker_rally_exit = bool(setup.get("default_worker_rally_exit", false))
	SimEngine.replay_construction_roof_landings = bool(setup.get("construction_roof_landings", false))
	SimEngine.replay_upfront_construction_payment = bool(setup.get("upfront_construction_payment", false))
	SimEngine.replay_requires_hub_operations = bool(setup.get("requires_hub_operations", false))
	SimEngine.replay_requires_armory_for_upgrades = bool(setup.get("requires_armory_for_upgrades", false))
	SimEngine.replay_effective_vale_armory_upgrades = bool(setup.get("effective_vale_armory_upgrades", false))
	SimEngine.replay_reference_armor_times = bool(setup.get("reference_armor_times", false))
	SimEngine.replay_reference_vehicle_armory_times = bool(setup.get("reference_vehicle_armory_times", false))
	SimEngine.replay_timed_howitzer_switching = bool(setup.get("timed_howitzer_switching", false))
	SimEngine.replay_staggered_coop_targeting = bool(setup.get("staggered_coop_targeting", false))
	SimEngine.replay_shared_march_routes = bool(setup.get("shared_march_routes", false))
	SimEngine.replay_coop_combat_help = bool(setup.get("coop_combat_help", false))
	SimEngine.replay_coop_combat_help_continuity = bool(setup.get("coop_combat_help_continuity", false))
	var kind: String = str(setup.get("kind", playback_header.get("kind", "coop")))
	var res: Dictionary = {"ok": false, "error": "Unsupported replay mode."}

	if kind == "coop":
		var mission_json: Variant = JSON.parse_string(FileAccess.get_file_as_string(RTSCoop.MISSION_PATH))
		if mission_json is Dictionary:
			var mdata: Dictionary = mission_json
			var diff: String = str(setup.get("difficulty", "medium"))
			var intensity: int = int(setup.get("intensity", 0))
			var seed_val: int = int(setup.get("seed", 42))
			var watch_ai: bool = bool(setup.get("watching_ai", true))
			RTSCoop.watching_ai = true
			mdata.merge({"difficulty": diff, "intensity": intensity, "seed": seed_val, "paused": true}, true)
			mdata["fast_lane_rock_breaking"] = bool(setup.get("fast_lane_rock_breaking", false))
			if not bool(setup.get("main_ramp_rocks", false)):
				mdata["units"] = mdata.get("units", []).filter(func(unit):
					return str(unit.get("id", "")) not in SimEngine.CoopMission.MAIN_RAMP_ROCK_IDS)
			mdata["objective_vision"] = setup.get("objective_vision", {})
			mdata["auto_target_expansion_rocks"] = bool(setup.get("auto_target_expansion_rocks", false))
			mdata["expansion_vent_rocks"] = bool(setup.get("expansion_vent_rocks", false))
			mdata["harrier_orbital_entry"] = bool(setup.get("harrier_orbital_entry", false))
			mdata["monolith_cluster_storms"] = bool(setup.get("monolith_cluster_storms", false))
			mdata["raider_medic_escort"] = bool(setup.get("raider_medic_escort", false))
			mdata["vale_limited_workshop_roster"] = bool(setup.get("vale_limited_workshop_roster", false))
			mdata["vale_separate_research_tracks"] = bool(setup.get("vale_separate_research_tracks", false))
			mdata["vale_shared_vehicle_weapons"] = bool(setup.get("vale_shared_vehicle_weapons", false))
			mdata["vale_anti_air_turrets"] = bool(setup.get("vale_anti_air_turrets", false))
			mdata["vaelis_damaging_stuns"] = bool(setup.get("vaelis_damaging_stuns", false))
			mdata["vaelis_combat_balance"] = bool(setup.get("vaelis_combat_balance", false))
			mdata["longer_crystal_trips"] = bool(setup.get("longer_crystal_trips", false))
			mdata["borer_storm_blasts"] = bool(setup.get("borer_storm_blasts", false))
			mdata["borer_temple_impact_damage"] = bool(setup.get("borer_temple_impact_damage", false))
			mdata["borer_air_targetable"] = bool(setup.get("borer_air_targetable", false))
			mdata["side_borer_sites"] = bool(setup.get("side_borer_sites", false))
			mdata["expanded_borer_schedule"] = bool(setup.get("expanded_borer_schedule", false))
			mdata["timed_raider_research"] = bool(setup.get("timed_raider_research", false))
			mdata["coop_keep_cooling_target"] = bool(setup.get("coop_keep_cooling_target", false))
			if setup.has("coop_commanders") and setup["coop_commanders"] is Dictionary:
				mdata["coop_commanders"] = (setup["coop_commanders"] as Dictionary).duplicate(true)
				mdata["legacy_vale_surge"] = bool(setup.get("legacy_vale_surge", true))
				mdata["vale_full_starting_cooldowns"] = bool(setup.get("vale_full_starting_cooldowns", false))
				mdata["vaelis_initial_spawn_seconds"] = int(setup.get("vaelis_initial_spawn_seconds", 30))
			res = SimEngine.load_scenario_dict(mdata)
			if bool(res.get("ok", false)):
				SimEngine.match_state["watching_ai"] = watch_ai
				SimEngine.match_state["ai_seats"] = setup.get("ai_seats", [1, 2] if watch_ai else [2]).duplicate()
				var pmeta: Dictionary = setup.get("players", {})
				for pid in [1, 2]:
					RTSCommanderAI.set_directive(pid, "idle", false)
					if pmeta.has(str(pid)) and SimEngine.players.has(pid):
						SimEngine.players[pid]["name"] = str(pmeta[str(pid)].get("name", SimEngine.players[pid]["name"]))
	elif kind == "skirmish":
		RTSCoop.watching_ai = false
		var sk_src: Dictionary = setup.get("source_data", {}).duplicate(true)
		sk_src["seed"] = int(setup.get("seed", sk_src.get("seed", 42)))
		res = SimEngine._load_skirmish(sk_src)
		for pid in [1, 2]:
			RTSCommanderAI.set_directive(pid, "idle", false)
	elif kind == "campaign":
		RTSCoop.watching_ai = false
		var extra: Dictionary = setup.get("extra", {})
		res = SimEngine.start_campaign(
			int(extra.get("mission_index", 0)),
			str(extra.get("difficulty", "normal")),
			extra.get("mutations", []),
			extra.get("campaign_profile", {})
		)
	else:
		RTSCoop.watching_ai = false
		var sc_src: Dictionary = setup.get("source_data", {}).duplicate(true)
		res = SimEngine.load_scenario_dict(sc_src)
		for pid in [1, 2, 3]:
			RTSCommanderAI.set_directive(pid, "idle", false)

	loading_replay = false
	SimEngine.replay_playing = bool(res.get("ok", false))
	if SimEngine.replay_playing:
		_reset_initial_player_cameras()
	return res

func apply_tick_phase(current_tick: int, phase: String) -> void:
	if not SimEngine.replay_playing:
		return
	if phase == "pre":
		if current_tick % CHECKPOINT_INTERVAL_TICKS == 0:
			_capture_checkpoint_at_current_tick()
		while _cursor_pre < _playback_pre.size():
			var act: Dictionary = _playback_pre[_cursor_pre]
			var atick: int = int(act.get("tick", 0))
			if atick > current_tick:
				break
			_cursor_pre += 1
			if atick == current_tick:
				_execute_recorded_action(act)
	elif phase == "ai":
		while _cursor_ai < _playback_ai.size():
			var act_ai: Dictionary = _playback_ai[_cursor_ai]
			var atick_ai: int = int(act_ai.get("tick", 0))
			if atick_ai > current_tick:
				break
			_cursor_ai += 1
			if atick_ai == current_tick:
				_execute_recorded_action(act_ai)

func _execute_recorded_action(act: Dictionary) -> void:
	var kind: String = str(act.get("kind", "cmd"))
	if kind == "cmd":
		var pos_arr: Array = act.get("pos", [0.0, 0.0])
		var pt := Vector2(float(pos_arr[0]), float(pos_arr[1])) if pos_arr.size() >= 2 else Vector2.ZERO
		SimEngine.issue_command(
			act.get("tags", []),
			str(act.get("cmd", "")),
			pt,
			int(act.get("target_tag", 0)),
			str(act.get("extra", "")),
			bool(act.get("queue", false)),
			bool(act.get("stay_on_route", false)),
			bool(act.get("campaign_order", false))
		)
	elif kind == "ai_mod":
		var utag: int = int(act.get("unit_tag", 0))
		if SimEngine.units.has(utag):
			var u: Dictionary = SimEngine.units[utag]
			if not u.orders.is_empty():
				var mod_name: String = str(act.get("mod", ""))
				if mod_name == "intercept":
					var p2: Array = act.get("pos", [0.0, 0.0])
					RTSCommanderAI.set_defense_intercept(u, Vector2(float(p2[0]), float(p2[1])), float(act.get("radius_sq", 0.0)))
				elif mod_name == "arrival":
					RTSCommanderAI.set_attack_arrival(u)
	elif kind == "surrender":
		SimEngine.surrender(int(act.get("player", 1)))

func set_rewinding(enable: bool) -> void:
	if not SimEngine.replay_playing:
		rewinding = false
		return
	rewinding = enable and SimEngine.tick > 0
	_rewind_accum_ticks = 0.0
	if rewinding:
		seeking_target_tick = -1
		SimEngine._accum_time = 0.0
	playback_changed.emit()

func toggle_rewind() -> void:
	set_rewinding(not rewinding)

func _seek_immediate_with_checkpoint(clamped: int) -> void:
	if clamped < SimEngine.tick:
		var cp: Dictionary = _find_nearest_checkpoint(clamped) if SimEngine.can_checkpoint_replay() else {}
		if not cp.is_empty():
			_restore_from_checkpoint(cp)
		else:
			var saved_cam: Vector2 = Vector2.INF
			var saved_h: float = -1.0
			var main_scene: Node = get_tree().current_scene
			if main_scene and "world_3d" in main_scene and main_scene.world_3d:
				saved_cam = main_scene.world_3d.get_focus()
				saved_h = main_scene.world_3d.cam_height
			_reload_playback_scenario()
			_capture_checkpoint_at_current_tick()
			if saved_cam.is_finite() and main_scene and "world_3d" in main_scene and main_scene.world_3d:
				main_scene.world_3d.set_focus(saved_cam, saved_h)
	var rem: int = clamped - SimEngine.tick
	if rem > 0:
		SimEngine.step_ticks(rem)
	_advance_display_cursor()
	_sync_cameras_to_tick(SimEngine.tick)

func seek_to_tick(target_tick: int) -> void:
	if not SimEngine.replay_playing:
		return
	rewinding = false
	_rewind_accum_ticks = 0.0
	var clamped: int = clampi(target_tick, 0, total_ticks())
	if seeking_target_tick < 0:
		_seek_resume_paused = SimEngine.paused
		_seek_resume_speed = SimEngine.sim_speed
	SimEngine.paused = true
	SimEngine._accum_time = 0.0
	if clamped < SimEngine.tick:
		var cp: Dictionary = _find_nearest_checkpoint(clamped) if SimEngine.can_checkpoint_replay() else {}
		if not cp.is_empty():
			_restore_from_checkpoint(cp)
		else:
			var saved_cam: Vector2 = Vector2.INF
			var saved_h: float = -1.0
			var main_scene: Node = get_tree().current_scene
			if main_scene and "world_3d" in main_scene and main_scene.world_3d:
				saved_cam = main_scene.world_3d.get_focus()
				saved_h = main_scene.world_3d.cam_height
			_reload_playback_scenario()
			_capture_checkpoint_at_current_tick()
			SimEngine.paused = true
			if saved_cam.is_finite() and main_scene and "world_3d" in main_scene and main_scene.world_3d:
				main_scene.world_3d.set_focus(saved_cam, saved_h)
	if clamped == SimEngine.tick:
		seeking_target_tick = -1
		SimEngine.sim_speed = _seek_resume_speed
		SimEngine.paused = _seek_resume_paused
		_advance_display_cursor()
		_sync_cameras_to_tick(SimEngine.tick)
		playback_changed.emit()
		return
	seeking_target_tick = clamped
	_step_seek_budget()

func step_to_next_action(filter_id: String = "key") -> int:
	if not SimEngine.replay_playing:
		return SimEngine.tick
	var list: Array = filtered_actions(filter_id)
	for act in list:
		var at: int = int(act.get("tick", 0))
		if at > SimEngine.tick:
			seek_to_tick(at)
			return at
	return SimEngine.tick

func step_to_prev_action(filter_id: String = "key") -> int:
	if not SimEngine.replay_playing:
		return SimEngine.tick
	var list: Array = filtered_actions(filter_id)
	var best: int = 0
	for act in list:
		var at: int = int(act.get("tick", 0))
		if at >= SimEngine.tick - 4:
			break
		best = at
	seek_to_tick(best)
	return best

func _step_seek_budget() -> void:
	if seeking_target_tick < 0 or not SimEngine.replay_playing:
		return
	var start_usec: int = Time.get_ticks_usec()
	while SimEngine.tick < seeking_target_tick and not SimEngine._scenario_finished():
		var next_cp_boundary: int = (int(SimEngine.tick / CHECKPOINT_INTERVAL_TICKS) + 1) * CHECKPOINT_INTERVAL_TICKS
		var limit_tick: int = mini(seeking_target_tick, next_cp_boundary)
		var batch: int = mini(64, maxi(1, limit_tick - SimEngine.tick))
		SimEngine.step_ticks(batch)
		if SimEngine.tick % CHECKPOINT_INTERVAL_TICKS == 0:
			_capture_checkpoint_at_current_tick()
		if Time.get_ticks_usec() - start_usec >= SEEK_BUDGET_USEC:
			break
	_advance_display_cursor()
	_sync_cameras_to_tick(SimEngine.tick)
	if SimEngine.tick >= seeking_target_tick or SimEngine._scenario_finished():
		seeking_target_tick = -1
		SimEngine._accum_time = 0.0
		SimEngine.sim_speed = _seek_resume_speed
		SimEngine.paused = _seek_resume_paused
		playback_changed.emit()

func _advance_display_cursor() -> void:
	if playback_actions.is_empty():
		_cursor_display = 0
		return
	while _cursor_display > 0 and int(playback_actions[_cursor_display - 1].get("tick", 0)) > SimEngine.tick:
		_cursor_display -= 1
	while _cursor_display < playback_actions.size() and int(playback_actions[_cursor_display].get("tick", 0)) <= SimEngine.tick:
		_cursor_display += 1

func filtered_actions(filter_id: String = "all") -> Array:
	if _filter_cache.has(filter_id):
		return _filter_cache[filter_id]
	var out: Array = []
	for act in playback_actions:
		var cat: String = str(act.get("category", ""))
		var pid: int = int(act.get("player", 0))
		var keep: bool = false
		match filter_id:
			"all":
				keep = true
			"key":
				keep = cat != "harvest"
			"macro":
				keep = cat in ["build", "train", "research"]
			"combat":
				keep = cat in ["combat", "ability"]
			"p1":
				keep = (pid == 1 and cat != "harvest")
			"p2":
				keep = (pid == 2 and cat != "harvest")
			_:
				keep = true
		if keep:
			out.append(act)
	_filter_cache[filter_id] = out
	return out

func recent_feed_window(filter_id: String = "key", past_rows: int = 9, future_rows: int = 3) -> Array:
	var list: Array = filtered_actions(filter_id)
	if list.is_empty():
		return []
	var cur_tick: int = SimEngine.tick
	var lo: int = 0
	var hi: int = list.size()
	while lo < hi:
		var mid: int = (lo + hi) >> 1
		if int(list[mid].get("tick", 0)) <= cur_tick:
			lo = mid + 1
		else:
			hi = mid
	var split_idx: int = lo
	var start_idx: int = maxi(0, split_idx - past_rows)
	var end_idx: int = mini(list.size(), split_idx + future_rows)
	var window: Array = []
	for i in range(start_idx, end_idx):
		var item: Dictionary = list[i].duplicate()
		item["is_future"] = (i >= split_idx)
		item["is_latest"] = (i == split_idx - 1)
		window.append(item)
	return window
