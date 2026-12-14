extends Node

var skirmish_ai = preload("res://scripts/engine/RTSSkirmishAI.gd").new()
const CommanderView = preload("res://scripts/engine/RTSCommanderView.gd")
const HOWITZER_REDEPLOY_TICKS := 2 * 64
const HOWITZER_IDLE_TICKS := 4 * 64
const ENEMY_MEMORY_TTL_TICKS := 28 * 64
const ALERT_MEMORY_TTL_TICKS := 14 * 64

var _views := {}
var _enemy_memory: Dictionary = {}
var _recent_alerts: Dictionary = {}
var record_orders := false
var recorded_orders: Array = []
var recorded_accepted_orders: int = 0

func _ready() -> void:
	if not SimEngine.unit_damaged.is_connected(_on_unit_damaged):
		SimEngine.unit_damaged.connect(_on_unit_damaged)
	if not SimEngine.rock_attacked.is_connected(_on_rock_attacked):
		SimEngine.rock_attacked.connect(_on_rock_attacked)
	if not SimEngine.scenario_loaded.is_connected(_on_scenario_loaded):
		SimEngine.scenario_loaded.connect(_on_scenario_loaded)

func _on_scenario_loaded(_scenario_name: String) -> void:
	_views.clear()
	_enemy_memory.clear()
	_recent_alerts.clear()

func _push_alert(pid: int, pos: Vector2, kind: String) -> void:
	if pid <= 0:
		return
	var arr: Array = _recent_alerts.get(pid, [])
	for idx in range(arr.size() - 1, -1, -1):
		var prev: Dictionary = arr[idx]
		if SimEngine.tick - int(prev.get("tick", 0)) > ALERT_MEMORY_TTL_TICKS:
			arr.remove_at(idx)
		elif (prev.get("pos", Vector2.ZERO) as Vector2).distance_to(pos) <= 16.0 and str(prev.get("kind", "")) == kind:
			prev["tick"] = SimEngine.tick
			prev["pos"] = pos
			_recent_alerts[pid] = arr
			return
	arr.append({"pos": pos, "tick": SimEngine.tick, "kind": kind})
	_recent_alerts[pid] = arr

func _on_unit_damaged(owner_id: int, pos: Vector2) -> void:
	if SimEngine.is_coop():
		if owner_id in [1, 2, 4]:
			_push_alert(1, pos, "damage")
			_push_alert(2, pos, "damage")
	elif owner_id in [1, 2, 3]:
		_push_alert(owner_id, pos, "damage")

func _on_rock_attacked(_rock_tag: int, attacker_owner: int, pos: Vector2) -> void:
	if SimEngine.is_coop():
		if attacker_owner == 3:
			_push_alert(1, pos, "rock_breach")
			_push_alert(2, pos, "rock_breach")
	else:
		for pid in [1, 2, 3]:
			if pid != attacker_owner and SimEngine.can_see_position(pid, pos):
				_push_alert(pid, pos, "rock_breach")

func recent_alerts_for(pid: int) -> Array:
	var arr: Array = _recent_alerts.get(pid, [])
	for idx in range(arr.size() - 1, -1, -1):
		if SimEngine.tick - int(arr[idx].get("tick", 0)) > ALERT_MEMORY_TTL_TICKS:
			arr.remove_at(idx)
	_recent_alerts[pid] = arr
	return arr

func _notify_replay_camera(pid: int) -> void:
	if SimEngine.replay_playing or not has_node("/root/RTSReplay"):
		return
	var view := _view(pid)
	if view.center.is_finite():
		get_node("/root/RTSReplay").record_camera_state(pid, view.center, view.active_selection)

func _view(pid: int) -> RefCounted:
	if not _views.has(pid):
		_views[pid] = CommanderView.new()
	return _views[pid]

func look_at(pid: int, point: Vector2) -> bool:
	var difficulty: String = player_directives.get(pid, {}).get("difficulty", "hard")
	var view := _view(pid)
	var prev_center: Vector2 = view.center
	var ok: bool = view.focus(point, SimEngine.tick, {"easy": 256, "normal": 128, "hard": 64}[difficulty])
	if view.center != prev_center:
		_notify_replay_camera(pid)
	return ok

func sees_enemy(pid: int, enemy: Dictionary) -> bool:
	# A visible minimap contact can prompt a pan. Read its details on screen.
	return SimEngine.is_hostile_contact(pid, enemy) and SimEngine.can_see_unit(pid, enemy) and look_at(pid, enemy.pos)

func is_on_camera(pid: int, point: Vector2) -> bool:
	return _view(pid).contains(point, SimEngine.tick)

func camera_center(pid: int) -> Vector2:
	return _view(pid).center

func camera_rect(pid: int) -> Rect2:
	var c: Vector2 = camera_center(pid)
	if not c.is_finite():
		return Rect2()
	return Rect2(c - CommanderView.HALF_VIEW, CommanderView.HALF_VIEW * 2.0)

func active_selection_for(pid: int) -> Array:
	return _view(pid).active_selection

func release_completed_pan(pid: int) -> void:
	var view := _view(pid)
	if SimEngine.tick >= view.ready_tick:
		view.acted(SimEngine.tick)

func update_sc2_intel(pid: int, _interest_points: Array = []) -> Dictionary:
	var mem: Dictionary = _enemy_memory.get(pid, {})
	for raw_tag in mem.keys():
		var t: int = int(raw_tag)
		var entry: Dictionary = mem[raw_tag]
		if SimEngine.tick - int(entry.get("tick", 0)) > ENEMY_MEMORY_TTL_TICKS:
			mem.erase(raw_tag)
			continue
		var last_pt: Vector2 = entry.get("pos", Vector2.ZERO)
		if SimEngine.can_see_position(pid, last_pt):
			var live_u: Dictionary = SimEngine.units.get(t, {})
			if live_u.is_empty() or float(live_u.get("hp", 0.0)) <= 0.0 or not SimEngine.can_see_unit(pid, live_u):
				mem.erase(raw_tag)
	for e in SimEngine.units.values():
		if float(e.get("hp", 0.0)) <= 0.0 or bool(e.get("is_destructible_rock", false)):
			continue
		if not SimEngine.is_hostile_contact(pid, e) or not SimEngine.can_see_unit(pid, e):
			continue
		var epos: Vector2 = e.pos
		var on_cam: bool = is_on_camera(pid, epos)
		var prev_entry: Dictionary = mem.get(int(e.tag), {})
		if on_cam:
			var w: Dictionary = SimEngine._active_weapon(e)
			var w_dmg: float = float(w.get("damage", 6.0))
			var w_per: float = maxf(0.15, float(w.get("period", 1.0)))
			var dps_est: float = maxf(2.5, w_dmg / w_per)
			var ehp_est: float = maxf(20.0, float(e.get("hp", 1.0)) + float(e.get("shields", 0.0)) + float(e.get("armor", 0.0)) * 12.0)
			var utype: String = str(e.get("unit_type", ""))
			mem[int(e.tag)] = {
				"tag": int(e.tag),
				"pos": epos,
				"unit_type": utype,
				"attributes": (e.get("attributes", []) as Array).duplicate(),
				"flight_height": float(e.get("flight_height", 0.0)),
				"is_borer": (utype == "vault_borer"),
				"is_structure": bool(e.get("is_structure", false)),
				"is_worker": bool(e.get("is_worker", false)),
				"cloaked": bool(e.get("cloaked", false)) or bool(e.get("burrowed", false)),
				"combat_value": dps_est * ehp_est,
				"detailed": true,
				"tick": SimEngine.tick,
			}
		else:
			var entry_out: Dictionary = prev_entry.duplicate() if not prev_entry.is_empty() else {
				"tag": int(e.tag),
				"unit_type": "unknown",
				"attributes": [],
				"flight_height": 0.0,
				"is_borer": false,
				"is_structure": false,
				"is_worker": false,
				"cloaked": false,
				"combat_value": 180.0,
				"detailed": false,
			}
			entry_out["pos"] = epos
			entry_out["tick"] = SimEngine.tick
			mem[int(e.tag)] = entry_out
	_enemy_memory[pid] = mem

	var contacts: Array[Dictionary] = []
	var spotted_borer: Dictionary = {}
	var air_weight: float = 0.0
	var armored_weight: float = 0.0
	var light_weight: float = 0.0
	var total_threat: float = 0.0
	var air_count: int = 0
	var armored_count: int = 0
	var light_count: int = 0
	var stealth_alert: bool = false
	var stealth_pos: Vector2 = Vector2.ZERO
	for raw_entry in mem.values():
		var item: Dictionary = (raw_entry as Dictionary).duplicate()
		var itag: int = int(item.get("tag", 0))
		var live_unit: Dictionary = SimEngine.units.get(itag, {})
		var live_vis: bool = not live_unit.is_empty() and float(live_unit.get("hp", 0.0)) > 0.0 and SimEngine.can_see_unit(pid, live_unit)
		item["live_visible"] = live_vis
		if live_vis:
			item["pos"] = live_unit.pos
		if bool(item.get("is_structure", false)) or bool(item.get("is_worker", false)):
			continue
		contacts.append(item)
		var val: float = float(item.get("combat_value", 180.0))
		total_threat += val
		if bool(item.get("is_borer", false)):
			if spotted_borer.is_empty() or (live_vis and not bool(spotted_borer.get("live_visible", false))):
				spotted_borer = item
		if float(item.get("flight_height", 0.0)) > 0.0:
			air_weight += val
			air_count += 1
		else:
			var attrs: Array = item.get("attributes", [])
			if "Armored" in attrs or "Massive" in attrs:
				armored_weight += val
				armored_count += 1
			if "Light" in attrs:
				light_weight += val
				light_count += 1
		if bool(item.get("cloaked", false)):
			stealth_alert = true
			stealth_pos = item.get("pos", Vector2.ZERO)
	var unseen_clue: Dictionary = SimEngine.unseen_weapon_hits.get(pid, {})
	if not unseen_clue.is_empty() and SimEngine.tick - int(unseen_clue.get("tick", -9999)) <= 6 * 64:
		var cpos: Vector2 = unseen_clue.get("pos", Vector2.ZERO)
		if SimEngine.can_see_position(pid, cpos):
			stealth_alert = true
			stealth_pos = cpos
	return {
		"contacts": contacts,
		"spotted_borer": spotted_borer,
		"air_weight": air_weight,
		"armored_weight": armored_weight,
		"light_weight": light_weight,
		"total_threat": total_threat,
		"air_count": air_count,
		"armored_count": armored_count,
		"light_count": light_count,
		"stealth_alert": stealth_alert,
		"stealth_pos": stealth_pos,
		"alerts": recent_alerts_for(pid),
	}

func observed_enemy_buildings(pid: int) -> Array:
	var view := _view(pid)
	var live := {}
	for tag in view.buildings.keys():
		var point: Vector2 = view.buildings[tag].pos
		if view.contains(point, SimEngine.tick) and SimEngine.can_see_position(pid, point):
			view.buildings.erase(tag)
	for unit in SimEngine.units.values():
		if unit.owner == 0 or unit.owner == pid or not SimEngine.can_see_unit(pid, unit):
			continue
		if view.contains(unit.pos, SimEngine.tick) and unit.is_structure:
			view.buildings[unit.tag] = {"tag": unit.tag, "pos": unit.pos, "radius": unit.radius}
			live[unit.tag] = unit
	var result := live.values()
	for tag in view.buildings:
		if not live.has(tag):
			result.append(view.buildings[tag])
	return result

func issue_order(tags: Array, command: String, point := Vector2.ZERO, target_tag := 0,
		extra := "", queued := false, stay_on_route := false) -> Dictionary:
	var actor: Dictionary = {}
	for raw_tag in tags:
		var cand: Dictionary = SimEngine.units.get(int(raw_tag), {})
		if not cand.is_empty() and float(cand.get("hp", 0.0)) > 0.0:
			actor = cand
			break
	if actor.is_empty():
		return {"ok": false}
	var pid: int = actor.owner
	var view := _view(pid)
	var ground_move := command in ["move", "attack_move", "patrol"] and target_tag == 0
	var target_type: String = RTSData.get_ability_def(command).get("target", "none")
	if command == "calldown_aegis_overcharge" and point != Vector2.ZERO:
		target_type = "point"
	var targeted := target_tag != 0 or ground_move or command.begins_with("build_") or target_type != "none"
	var visible_unit_target := false
	if target_tag != 0:
		var target: Dictionary = SimEngine.units.get(target_tag, {})
		if not target.is_empty():
			if not SimEngine.can_see_unit(pid, target):
				return {"ok": false}
			point = target.pos
			visible_unit_target = target.owner != pid
		else:
			var resource: Dictionary = SimEngine.resources.get(target_tag, {})
			if resource.is_empty():
				return {"ok": false}
			point = resource.pos
	if targeted and not ground_move and not visible_unit_target and not SimEngine.can_see_position(pid, point):
		return {"ok": false}
	var chosen: Array = []
	for tag in tags:
		var unit: Dictionary = SimEngine.units.get(int(tag), {})
		if unit.is_empty() or unit.owner != pid or not SimEngine.can_see_unit(pid, unit):
			continue
		var on_screen: bool = view.contains(unit.pos, SimEngine.tick)
		if on_screen:
			view.selected[tag] = true
		if on_screen or (targeted and view.selected.has(tag)):
			chosen.append(tag)
	if chosen.is_empty():
		look_at(pid, actor.pos)
		return {"ok": false, "camera_pending": true}
	view.active_selection = chosen.duplicate()
	if targeted and not view.contains(point, SimEngine.tick):
		if view.contains(actor.pos, SimEngine.tick) and not view.selection_pan:
			view.acted(SimEngine.tick)
			view.selection_pan = true
		look_at(pid, point)
		return {"ok": false, "camera_pending": true}
	var order_extra := extra
	if extra.is_empty() and command in ["attack", "attack_move", "attack_target"] \
			and chosen.any(func(tag): return SimEngine.units[tag].unit_type == "triage_specialist"):
		order_extra = SimEngine.AI_MEDIC_ESCORT
	var result := SimEngine.issue_command(chosen, command, point, target_tag, order_extra, queued, stay_on_route)
	if record_orders:
		recorded_orders.append([chosen, command, point.x, point.y, target_tag, order_extra, queued, stay_on_route])
	if result.ok:
		if record_orders:
			recorded_accepted_orders += 1
		view.acted(SimEngine.tick)
		_notify_replay_camera(pid)
	return result

func set_defense_intercept(soldier: Dictionary, center: Vector2, radius_squared: float) -> void:
	soldier.orders[0]["_defense_intercept"] = {"origin": soldier.pos, "center": center, "radius_squared": radius_squared}
	if record_orders:
		recorded_orders.append(["intercept", soldier.tag, center.x, center.y, radius_squared])
	if SimEngine._sim_tick_phase == "ai" and not SimEngine.replay_playing and has_node("/root/RTSReplay"):
		get_node("/root/RTSReplay").record_ai_modifier("intercept", int(soldier.tag), center, radius_squared)

func set_attack_arrival(soldier: Dictionary) -> void:
	soldier.orders[0]["arrival_radius"] = 0.45
	if record_orders:
		recorded_orders.append(["arrival", soldier.tag])
	if SimEngine._sim_tick_phase == "ai" and not SimEngine.replay_playing and has_node("/root/RTSReplay"):
		get_node("/root/RTSReplay").record_ai_modifier("arrival", int(soldier.tag))

func harvest(worker: Dictionary, preferred: Dictionary = {}) -> Dictionary:
	var patch := SimEngine._worker_crystal(worker, preferred)
	if patch.is_empty() or not SimEngine.can_see_position(worker.owner, patch.pos):
		return {"ok": false}
	return issue_order([worker.tag], "harvest", patch.pos, patch.tag)

func set_skirmish_directive(pid: int, difficulty: String, strategy: String) -> void:
	player_directives[pid] = {"enabled": true, "mode": "skirmish", "difficulty": difficulty, "strategy": strategy}

func set_coop_partner(pid: int, enabled: bool, difficulty: String = "medium") -> void:
	var mapped := "easy" if difficulty == "easy" else ("hard" if difficulty in ["hard", "brutal", "brutal_plus"] else "normal")
	player_directives[pid] = {
		"enabled": enabled,
		"mode": "coop_partner" if enabled else "idle",
		"difficulty": mapped,
		"strategy": "balanced",
		"use_surge": true,
	}
	if SimEngine.is_coop():
		var seats: Array = []
		for s in [1, 2]:
			if is_coop_partner(s):
				seats.append(s)
		SimEngine.match_state["ai_seats"] = seats

func is_coop_partner(pid: int) -> bool:
	var cfg: Dictionary = player_directives.get(pid, {})
	return bool(cfg.get("enabled", false)) and str(cfg.get("mode", "")) == "coop_partner"

# RTSCommanderAI.gd — Built-in scripted AI director (the same directives are exposed over the bot API)
# Supports all 3 Factions (Player 1 = Humans, Player 2 = Monsters, Player 3 = Aliens):
# - "stutter_step_kite": Humans Riflemen/Breachers fire (`damage_point`), immediately cancel `backswing` (recovery) by stepping
#   away from melee Skitterlings while `weapon_cooldown` ticks down, then fire again!
# - "phase_skirmisher_micro": Aliens Skirmishers & Sunblades engage; when a Skirmisher's Aegis Shields drop to 0,
#   it immediately casts `phase_step` backward 10 units behind the healthy front line so enemy focus-fire resets!
# - "swarm_rush": Monsters Skitterling/Bile Crawler/Blight Hurler aggressive surround & attack-move
# - "macro_build": Harvest crystal/gas, auto-train units from Muster Hall/Waystone/Brood Nest
# - "emplace_defend": Automatically morph Howitzers into Emplaced Mode and hold choke point

var player_directives: Dictionary = {
	1: {"enabled": false, "mode": "idle", "target_pos": Vector2(64.0, 48.0)},
	2: {"enabled": false, "mode": "idle", "target_pos": Vector2(36.0, 48.0)},
	3: {"enabled": false, "mode": "idle", "target_pos": Vector2(64.0, 48.0)}
}

func configure_from_scenario(directives: Array) -> void:
	_views.clear()
	_enemy_memory.clear()
	_recent_alerts.clear()
	player_directives = {
		1: {"enabled": false, "mode": "idle", "target_pos": Vector2(64.0, 48.0)},
		2: {"enabled": false, "mode": "idle", "target_pos": Vector2(36.0, 48.0)},
		3: {"enabled": false, "mode": "idle", "target_pos": Vector2(64.0, 48.0)}
	}
	for d in directives:
		var pid = int(d.get("player", d.get("owner", 2)))
		var mode = str(d.get("mode", d.get("strategy", "swarm_rush"))).to_lower()
		var tx = float(d.get("target_x", 64.0 if pid != 2 else 36.0))
		var ty = float(d.get("target_y", 48.0))
		player_directives[pid] = {
			"enabled": bool(d.get("enabled", true)),
			"mode": mode,
			"target_pos": Vector2(tx, ty),
			"use_surge": bool(d.get("use_surge", true))
		}

func set_directive(player_id: int, mode: String, enabled: bool = true, target_pos: Vector2 = Vector2(64.0, 48.0)) -> void:
	player_directives[player_id] = {
		"enabled": enabled,
		"mode": mode.to_lower(),
		"target_pos": target_pos,
		"use_surge": true
	}

func step_ai(_dt: float) -> void:
	for pid in [1, 2, 3]:
		var cfg = player_directives.get(pid, {})
		if not bool(cfg.get("enabled", false)):
			continue
		var view := _view(pid)
		if not view.center.is_finite():
			# Start at the seat's base, or at its first controlled unit in a scenario.
			var start: Dictionary = SimEngine.match_state.get("assigned_starts", {})
			if start.has(str(pid)):
				var site: Dictionary = SimEngine.match_state.starts[start[str(pid)]]
				view.center = Vector2(site.x, site.y)
			else:
				var fallback_pos: Vector2 = Vector2.INF
				for unit in SimEngine.units.values():
					if unit.owner == pid:
						if bool(unit.is_structure):
							view.center = unit.pos
							break
						elif not fallback_pos.is_finite():
							fallback_pos = unit.pos
				if not view.center.is_finite() and fallback_pos.is_finite():
					view.center = fallback_pos
			if view.center.is_finite():
				_notify_replay_camera(pid)
		var mode = str(cfg.get("mode", "idle"))
		match mode:
			"skirmish":
				if SimEngine.tick % 16 == 0:
					_run_howitzer_micro(pid, false)
				skirmish_ai.step_player(pid, cfg)
			"coop_partner":
				var pending_pan: bool = (cfg as Dictionary).has("pending_order")
				if SimEngine.tick % 16 == 0 and not pending_pan:
					_run_coop_howitzer_breach_escape(pid)
					_run_stutter_step_kite(pid, true, true)
				skirmish_ai.step_coop_partner(pid, cfg)
			"stutter_step_kite", "kiting":
				_run_stutter_step_kite(pid, bool(cfg.get("use_surge", true)))
			"phase_skirmisher_micro", "alien_micro", "phase_micro":
				_run_phase_skirmisher_micro(pid, cfg.get("target_pos", Vector2(64.0, 48.0)))
			"swarm_rush", "attack_all":
				_run_swarm_rush(pid, cfg.get("target_pos", Vector2(36.0, 48.0)))
			"macro_build", "colony_macro":
				_run_macro_build(pid)
				_run_stutter_step_kite(pid, true)
			"emplace_defend":
				_run_howitzer_micro(pid, true)

func _run_stutter_step_kite(pid: int, use_surge: bool, current_screen_only: bool = false) -> void:
	var my_ranged: Array[Dictionary] = []
	for u in SimEngine.units.values():
		if u["hp"] > 0.0 and u["owner"] == pid and u["unit_type"] in ["rifleman", "breacher"]:
			if not current_screen_only or is_on_camera(pid, u["pos"]):
				my_ranged.append(u)
	if my_ranged.is_empty():
		return

	var enemies: Array[Dictionary] = []
	for e in SimEngine.units.values():
		if e["hp"] <= 0.0 or e["owner"] == pid or e["is_structure"]:
			continue
		if not SimEngine.is_hostile_contact(pid, e) or not SimEngine.can_see_unit(pid, e):
			continue
		var near_bio: bool = false
		for bio in my_ranged:
			if (bio["pos"] as Vector2).distance_squared_to(e["pos"]) <= 25.0 * 25.0:
				near_bio = true
				break
		if not near_bio:
			continue
		var visible_on_screen: bool = is_on_camera(pid, e["pos"]) if current_screen_only else sees_enemy(pid, e)
		if visible_on_screen:
			enemies.append(e)

	if enemies.is_empty():
		return

	for u in my_ranged:
		var closest_e: Dictionary = {}
		var closest_d: float = 999999.0
		for e in enemies:
			var d = u["pos"].distance_to(e["pos"])
			if d < closest_d:
				closest_d = d
				closest_e = e
		if closest_e.is_empty() or closest_d > 24.0:
			continue
		if not is_on_camera(pid, u["pos"]):
			continue

		if use_surge and closest_d <= 15.0 and u["surge_timer"] <= 0.0 and u["hp"] > 20.0:
			issue_order([u["tag"]], "surge")

		if (u["attack_state"] == "backswing" or u["weapon_cooldown"] > 0.08) and closest_d < 9.5:
			var away_dir = (u["pos"] - closest_e["pos"]).normalized()
			if away_dir.length_squared() < 0.01:
				away_dir = Vector2.LEFT if pid == 1 else Vector2.RIGHT
			var kite_pos = u["pos"] + away_dir * 5.0
			issue_order([u["tag"]], "move", kite_pos)
		elif u["weapon_cooldown"] <= 0.05 and u["attack_state"] == "idle":
			var already_targeting: bool = int(u.get("attack_target_tag", 0)) == int(closest_e["tag"]) or (not u["orders"].is_empty() and int(u["orders"][0].get("target_tag", 0)) == int(closest_e["tag"]))
			if not already_targeting:
				issue_order([u["tag"]], "attack_target", closest_e["pos"], closest_e["tag"])

func _run_phase_skirmisher_micro(pid: int, fallback_target: Vector2) -> void:
	var enemies: Array[Dictionary] = []
	var my_aliens: Array[Dictionary] = []
	for u in SimEngine.units.values():
		if u["hp"] <= 0.0:
			continue
		if u["owner"] != pid and sees_enemy(pid, u) and not u["is_structure"]:
			enemies.append(u)
		elif u["owner"] == pid and not u["is_structure"] and not u["is_worker"]:
			my_aliens.append(u)

	if my_aliens.is_empty():
		return

	for u in my_aliens:
		var closest_e: Dictionary = {}
		var closest_d: float = 999999.0
		for e in enemies:
			var d = u["pos"].distance_to(e["pos"])
			if d < closest_d:
				closest_d = d
				closest_e = e

		if closest_e.is_empty():
			if u["orders"].is_empty():
				issue_order([u["tag"]], "attack_move", fallback_target)
			continue

		# Sunblade Charge burst when closing into melee
		if u["unit_type"] == "sunblade" and closest_d <= 12.0 and u["charge_timer"] <= 0.0:
			issue_order([u["tag"]], "charge")

		# Phase Step Skirmisher micro:
		# When a Skirmisher's Aegis Shields are depleted (`shields <= 10.0`) and `phase_cooldown <= 0.0`,
		# Phase Step 11 units away from the enemy so shields can regenerate while healthy Skirmishers tank!
		if u["unit_type"] == "skirmisher" and u["shields"] <= 10.0 and u["phase_cooldown"] <= 0.0:
			var retreat_dir = (u["pos"] - closest_e["pos"]).normalized()
			if retreat_dir.length_squared() < 0.01:
				retreat_dir = Vector2.RIGHT
			var phase_dest = u["pos"] + retreat_dir * 11.0
			issue_order([u["tag"]], "phase_step", phase_dest)
			continue

		if u["weapon_cooldown"] <= 0.05 and u["attack_state"] == "idle":
			issue_order([u["tag"]], "attack_target", closest_e["pos"], closest_e["tag"])

func _run_swarm_rush(pid: int, fallback_target: Vector2) -> void:
	var enemy_targets: Array[Dictionary] = []
	var attackers: Array[int] = []
	for u in SimEngine.units.values():
		if u.owner != 0 and u.owner != pid and sees_enemy(pid, u) and u.hp > 0.0:
			enemy_targets.append(u)
		elif u["owner"] == pid and not u["is_structure"] and not u["is_worker"]:
			if u["orders"].is_empty():
				attackers.append(u["tag"])

	if attackers.is_empty():
		return

	var target_pos = fallback_target
	if enemy_targets.size() > 0:
		enemy_targets.sort_custom(func(a, b): return a["is_structure"] == false and b["is_structure"] == true)
		target_pos = enemy_targets[0]["pos"]

	issue_order(attackers, "attack_move", target_pos)

func _run_macro_build(pid: int) -> void:
	var p = SimEngine.players.get(pid, {})
	if p.is_empty():
		return

	for u in SimEngine.units.values():
		if u["owner"] == pid and u["is_worker"] and u["orders"].is_empty():
			harvest(u)

	for u in SimEngine.units.values():
		if u["owner"] == pid and u["build_progress"] >= 1.0 and u["production_queue"].size() < 2:
			if u["unit_type"] == "muster_hall" and p["crystal"] >= 50 and p["supply_used"] < p["supply_cap"]:
				issue_order([u["tag"]], "train_rifleman")
			elif u["unit_type"] == "waystone" and p["crystal"] >= 125 and p["aether"] >= 50 and p["supply_used"] + 2 <= p["supply_cap"]:
				issue_order([u["tag"]], "train_skirmisher")
			elif u["unit_type"] == "brood_nest" and p["crystal"] >= 25 and p["supply_used"] < p["supply_cap"]:
				issue_order([u["tag"]], "train_skitterling")

func controls_howitzers(pid: int) -> bool:
	var directive: Dictionary = player_directives.get(pid, {})
	return directive.get("enabled", false) and directive.get("mode") in ["skirmish", "emplace_defend"]

func _run_howitzer_micro(pid: int, defend: bool) -> void:
	var mortar: Dictionary = RTSData.get_unit_def("howitzer_emplaced").weapon
	for gun in SimEngine.units.values():
		if gun.owner == pid and gun.unit_type in ["howitzer", "howitzer_emplaced"] and not gun.get("hold_fire", false):
			_evaluate_howitzer(gun, mortar, defend)

func _run_coop_howitzer_breach_escape(pid: int) -> void:
	# In Co-op defense, RTSSkirmishAI._step_coop_tactical_sc2 manages Howitzer emplacement posts;
	# only intervene here if an already-emplaced Howitzer on the active screen is overrun inside mortar minimum range.
	var mortar: Dictionary = RTSData.get_unit_def("howitzer_emplaced").weapon
	for gun in SimEngine.units.values():
		if gun.owner == pid and gun.unit_type == "howitzer_emplaced" and not gun.get("hold_fire", false):
			if is_on_camera(pid, gun.pos) and SimEngine.tick - int(gun.get("last_siege_toggle_tick", -9999)) >= 6 * 64:
				_evaluate_howitzer(gun, mortar, true)

func _evaluate_howitzer(gun: Dictionary, mortar: Dictionary, defend: bool) -> void:
	if gun.has("howitzer_transition"):
		return
	var deployed: bool = gun.unit_type == "howitzer_emplaced"
	var mobile_weapon: Dictionary = RTSData.get_unit_def("howitzer").weapon
	var minimum := float(mortar.min_range)
	var maximum := float(mortar.range)
	var health: float = gun.hp + gun.shields
	var horizon := clampf(float(gun.weapon_cooldown) + float(mortar.damage_point), 0.7, 1.2)
	var allies := SimEngine.query_units_in_radius(gun.pos, maximum)
	var breach: Dictionary = {}
	var incoming_dps := 0.0
	var worst_threat := 0.0
	var safe_target := false
	var committed_support := {}
	for enemy in SimEngine.query_units_in_radius(gun.pos, maximum + float(gun.radius), gun.owner):
		if enemy.owner == 0 or enemy.hp <= 0.0 or not sees_enemy(gun.owner, enemy):
			continue
		var distance := SimEngine._edge_distance(gun, enemy)
		var offset: Vector2 = enemy.pos + enemy.vel * horizon - gun.pos
		var projected := maxf(0.0, offset.length() - float(gun.radius) - float(enemy.radius))
		if distance >= minimum and projected >= minimum and distance <= maximum and SimEngine._weapon_can_hit(mortar, enemy):
			safe_target = safe_target or SimEngine._howitzer_splash_is_safe(gun, enemy, mortar)
		if minf(distance, projected) >= minimum or not SimEngine.can_attack(enemy, gun):
			continue
		var weapon := SimEngine._active_weapon(enemy)
		if minf(distance, projected) > float(weapon.get("range", 0.0)):
			continue
		var pressure := _weapon_dps(enemy, gun, weapon)
		if pressure <= 0.0 or _howitzer_has_cover(gun, enemy, allies, minf(2.0, health / pressure * 0.5), committed_support):
			continue
		incoming_dps += pressure
		if pressure > worst_threat or (is_equal_approx(pressure, worst_threat) and enemy.tag < breach.get("tag", 0)):
			breach = enemy
			worst_threat = pressure
	if safe_target:
		gun["howitzer_contact_tick"] = SimEngine.tick
	elif not gun.has("howitzer_contact_tick"):
		gun["howitzer_contact_tick"] = SimEngine.tick
	if not deployed:
		if not breach.is_empty() or SimEngine.tick < int(gun.get("howitzer_redeploy_tick", 0)) or gun.attack_state == "windup":
			return
		if defend or safe_target:
			issue_order([gun.tag], "emplace")
			gun["howitzer_contact_tick"] = SimEngine.tick
		return
	if breach.is_empty():
		if defend or safe_target or SimEngine.tick - int(gun.howitzer_contact_tick) < HOWITZER_IDLE_TICKS:
			return
	elif gun.attack_state == "windup" and safe_target and health > incoming_dps * 1.5:
		var target: Dictionary = SimEngine.units.get(gun.attack_target_tag, {})
		if not target.is_empty() and sees_enemy(gun.owner, target):
			var impact: Vector2 = target.pos + target.vel * float(gun.attack_state_timer)
			var impact_range: float = gun.pos.distance_to(impact) - float(gun.radius) - float(target.radius)
			if impact_range >= minimum and impact_range <= maximum and SimEngine._howitzer_splash_is_safe(gun, target, mortar):
				return
	if not issue_order([gun.tag], "mobilize").ok:
		return
	gun["howitzer_redeploy_tick"] = SimEngine.tick + HOWITZER_REDEPLOY_TICKS
	if not breach.is_empty():
		if incoming_dps > _weapon_dps(gun, breach, mobile_weapon) or health < incoming_dps * 1.5:
			if _retreat_howitzer(gun, breach, minimum + float(mortar.splash_radius)):
				return
		issue_order([gun.tag], "attack_target", breach.pos, breach.tag)

func _howitzer_has_cover(
	gun: Dictionary, enemy: Dictionary, nearby: Array[Dictionary], seconds: float, committed: Dictionary
) -> bool:
	var remaining: float = enemy.hp + enemy.shields
	var allocation := {}
	for ally in nearby:
		if ally.owner != gun.owner or ally.tag == gun.tag or ally.hp <= 0.0 or ally.build_progress < 1.0 or not is_on_camera(gun.owner, ally.pos):
			continue
		if ally.get("hold_fire", false) or not SimEngine.can_attack(ally, enemy):
			continue
		var weapon := SimEngine._active_weapon(ally)
		var distance := SimEngine._edge_distance(ally, enemy)
		if distance < float(weapon.get("min_range", 0.0)) or distance > float(weapon.get("range", 0.0)):
			continue
		if float(weapon.get("friendly_splash", 0.0)) > 0.0 and not SimEngine._howitzer_splash_is_safe(ally, enemy, weapon):
			continue
		var dps := _weapon_dps(ally, enemy, weapon)
		if dps <= 0.0:
			continue
		var occupied := float(committed.get(ally.tag, 0.0))
		var available := maxf(0.0, seconds - float(ally.weapon_cooldown) - occupied)
		var used := minf(available, remaining / dps)
		allocation[ally.tag] = occupied + used
		remaining -= used * dps
		if remaining <= 0.01:
			committed.merge(allocation, true)
			return true
	return false

func _weapon_dps(attacker: Dictionary, target: Dictionary, weapon: Dictionary) -> float:
	if weapon.is_empty():
		return 0.0
	var damage := float(weapon.damage) + float(SimEngine.unit_upgrade_level(attacker, "weapons"))
	var bonus: Dictionary = weapon.get("bonus", {})
	for attribute in bonus:
		if attribute in target.attributes:
			damage += float(bonus[attribute])
	if target.shields <= 0.0:
		damage -= float(target.armor) + float(SimEngine.unit_upgrade_level(target, "armor"))
	return maxf(0.5, damage) / maxf(0.1, float(weapon.period))

func _retreat_howitzer(gun: Dictionary, threat: Dictionary, distance: float) -> bool:
	var away: Vector2 = gun.pos.direction_to(threat.pos) * -1.0
	if away.is_zero_approx():
		away = Vector2.from_angle(float(gun.facing) + PI)
	for turn in [0.0, PI / 4.0, -PI / 4.0]:
		var goal: Vector2 = gun.pos + away.rotated(turn) * distance
		var path := SimEngine.compute_smooth_path(gun.pos, goal, gun.radius, false, 1.0)
		if not path.is_empty() and path.back().distance_to(goal) <= 1.0:
			return issue_order([gun.tag], "move", goal).ok
	return false
