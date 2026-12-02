extends "res://tests/e2e/record_cut_the_signal.gd"

const MUSTER := Vector2(88, 105)
const RIDGE_APPROACH := Vector2(32, 74)
const ARTIFACT_STAGING := Vector2(37, 44)
var tracking_goal := Vector2.INF
var picker := 0
var exchanges: Array[Dictionary] = []

func _run() -> void:
	if not await _setup(Campaign.RECOVERY, "casual"):
		quit(2)
		return
	var hall: Dictionary = sim.campaign._named(sim, "recovery_hall")
	var camp: Dictionary = sim.campaign._named(sim, "camp_hall")
	sim.structure_construction_finished.connect(_watch_construction)
	_face(Vector2(92, 125), 34.0)
	_log("economy")
	sim.issue_command([hall.tag], "rally", Vector2(91, 99))
	sim.issue_command([hall.tag], "train_rifleman")
	await _follow_cache(0, 12)
	await _follow_cache(1, 8)
	_face(hall.pos, 30.0)
	_log("module_order")
	_key_command(hall, "X", "attach_research_module", "BUILD RESEARCH MODULE")
	sim.issue_command(_army().map(func(unit): return unit.tag), "attack_move", Vector2(58, 84))
	await _advance(3)
	_face(Vector2(68, 87), 36.0)
	await _advance(8)
	_face(Vector2(39, 115), 38.0)
	_log("rescue_order")
	_order(Campaign.CAMP_BEACON)
	for second in 38:
		if second % 25 == 0:
			sim.issue_command([hall.tag], "train_rifleman")
		await _advance(1)
		if sim.campaign.camp_rescued and not events.any(func(event): return event.event == "rescue"):
			_log("rescue")
	_face(hall.pos, 30.0)
	sim.issue_command([camp.tag], "train_rifleman")
	_log("triage_order")
	_key_command(hall, "E", "train_triage_specialist", "TRAIN TRIAGE SPECIALIST")
	_log("muster")
	sim.issue_command([hall.tag], "rally", MUSTER)
	sim.issue_command([camp.tag], "rally", MUSTER)
	sim.issue_command(_army().map(func(unit): return unit.tag), "attack_move", MUSTER)
	for second in 100:
		if second % 5 == 0:
			_reinforce(hall, camp)
		if second == 2:
			_face(MUSTER, 33.0)
		if second < 5:
			await _advance(1)
		else:
			_skip_capture(1)
		if second % 20 == 0:
			_log("staging", {"army": _army().size(), "crystal": sim.players[1].crystal,
				"supply": sim.players[1].supply_used, "cap": sim.players[1].supply_cap})
		if sim.campaign.status != "playing" or (second >= 31 and _army().size() >= 19):
			break
	_face(MUSTER, 37.0)
	_log("expedition", {"army": _army().size()})
	_order(Vector2(39, 96))
	await _advance(5)
	_skip_capture(18)
	_face(RIDGE_APPROACH, 37.0)
	_order(RIDGE_APPROACH)
	await _advance(22)
	_face(ARTIFACT_STAGING, 38.0)
	_order(ARTIFACT_STAGING)
	await _advance(16)
	for id in Campaign.DIG_TARGETS:
		var target: Dictionary = sim.campaign._named(sim, id)
		if not target.is_empty():
			_face(target.pos.lerp(_army_center(), 0.36), 38.0)
			_order(target.pos, target.tag if sim.can_see_unit(1, target) else 0)
			for _second in 20:
				await _advance(1)
				if not sim.units.has(target.tag) or sim.campaign.status != "playing":
					break
			if sim.campaign.status != "playing":
				break
	var artifact_revealed := false
	if sim.campaign.status == "playing":
		_face(Campaign.DIG_SITE, 30.0)
		artifact_revealed = _artifact_mesh_visible()
		_log("artifact_reveal", {"mesh_visible": artifact_revealed})
		await _advance(2)
		_log("artifact_order", {"exposed": sim.campaign.stage == 1})
		_pickup()
		for _second in 25:
			await _advance(1)
			if sim.campaign.status != "playing":
				break
	await _advance(4)
	var result: Dictionary = sim.campaign.snapshot(sim, 1)
	_log("result", {"status": result.status, "difficulty": result.difficulty, "militia": result.bonus_done, "recruits": result.troops_joined,
		"caches": result.caches_claimed, "army": _army().size(), "artifact_on_ground": _artifact_mesh_visible()})
	_write_events()
	var pickup_visual_ok := battle == null or (artifact_revealed and not _artifact_mesh_visible())
	quit(int(result.status != "victory" or result.bonus_done != 1 or result.caches_claimed < 2 or not pickup_visual_ok))

func _artifact_mesh_visible() -> bool:
	if battle == null:
		return false
	var world: Node = battle.world_3d
	var kind: int = world.CAMPAIGN_PICKUP_KINDS.find("artifact")
	var model: Node3D = world._campaign_pickups.get(Vector3(Campaign.DIG_SITE.x, kind, Campaign.DIG_SITE.y))
	return is_instance_valid(model) and model.is_visible_in_tree()

func _reinforce(hall: Dictionary, camp: Dictionary) -> void:
	for producer in [hall, camp]:
		if sim.units.has(producer.tag) and producer.production_queue.is_empty():
			sim.issue_command([producer.tag], "train_rifleman")
	if sim.players[1].supply_cap - sim.players[1].supply_used > 4 or sim.players[1].crystal < 100:
		return
	var workers: Array = sim.units.values().filter(func(unit):
		return unit.owner == 1 and unit.is_worker and not unit.orders.any(func(order): return order.type == "build"))
	if workers.is_empty() or sim.units.values().any(func(unit): return unit.owner == 1 and unit.unit_type == "silo" and unit.build_progress < 1.0):
		return
	for point in [Vector2(98, 138), Vector2(114, 121), Vector2(106, 145)]:
		if sim.can_place_structure("silo", point) and sim.issue_command([workers.front().tag], "build_silo", point).ok:
			break

func _follow_cache(index: int, seconds: int) -> void:
	var point: Vector2 = Campaign.CACHE_SITES[index].point
	if index != 0:
		_face(point.lerp(_army_center(), 0.27), 34.0)
	_log("cache_order", {"index": index})
	_order(point)
	if index == 0:
		tracking_goal = Vector2.INF
	var claimed: int = sim.campaign.cache_claimed.size()
	for second in seconds:
		if index == 0 and second == 2:
			_face(point.lerp(_army_center(), 0.27), 34.0)
			tracking_goal = point
		await _advance(1)
		if sim.campaign.cache_claimed.size() != claimed and claimed != -1:
			_log("cache_collected", {"index": index})
			claimed = -1

func _key_command(producer: Dictionary, key: String, ability: String, label: String) -> void:
	if battle == null:
		sim.issue_command([producer.tag], ability)
		return
	battle._select_tags([producer.tag])
	battle._handle_hotkey(InputEvents.from_request({"type": "key", "key": key}))
	overlay.target = producer.pos
	overlay.label = key + "     " + label
	overlay.age = 0.0
	_log("input", {"key": key, "action": ability})

func _pickup() -> void:
	var army := _army()
	army.sort_custom(func(a, b): return a.pos.distance_squared_to(Campaign.DIG_SITE) < b.pos.distance_squared_to(Campaign.DIG_SITE))
	if army.is_empty():
		return
	if battle == null:
		sim.issue_command([army.front().tag], "move", Campaign.DIG_SITE)
		return
	battle._select_tags([army.front().tag])
	battle._issue_smart_right_click(Campaign.DIG_SITE, false)
	picker = army.front().tag
	tracking_goal = Campaign.DIG_SITE
	overlay.target = Campaign.DIG_SITE
	overlay.label = "RIGHT CLICK     RECOVER ARTIFACT"
	overlay.age = 0.0
	_log("input", {"button": "right", "action": "recover_artifact"})

func _order(point: Vector2, target: int = 0) -> void:
	super._order(point, target)
	tracking_goal = point

func _face(point: Vector2, height: float) -> void:
	super._face(point, height)
	tracking_goal = Vector2.INF
	exchanges.clear()

func _watch_fire(attacker: Dictionary, target: Dictionary, weapon: Dictionary, _shield: bool) -> void:
	if not tracking_goal.is_finite() or picker != 0 or (attacker.owner != 1 and target.owner != 1):
		return
	var enemy := target if attacker.owner == 1 else attacker
	if enemy.owner != 2 or not sim.can_see_position(1, enemy.pos):
		return
	var impact: Vector2 = target.pos
	exchanges.append({"impact": impact, "center": impact.lerp(attacker.pos, 0.45),
		"weight": clampf(weapon.get("damage", 8.0), 4.0, 45.0), "tick": sim.tick})

func _update_capture_camera() -> void:
	if not tracking_goal.is_finite() or overlay.age <= 0.25:
		super._update_capture_camera()
		return
	var leaders := _army()
	leaders.sort_custom(func(a, b):
		return a.pos.distance_squared_to(tracking_goal) < b.pos.distance_squared_to(tracking_goal))
	if not leaders.is_empty():
		var front := Vector2.ZERO
		var count := mini(leaders.size(), 6)
		for unit in leaders.slice(0, count):
			front += unit.pos / count
		var carrier: Dictionary = sim.units.get(picker, {})
		if not carrier.is_empty():
			front = carrier.pos
		var look_ahead := (tracking_goal - front).limit_length(8.0) * 0.64
		var focus: Vector2 = battle.world_3d.get_focus()
		var exchange := _active_exchange(front)
		var destination := exchange if exchange.is_finite() else front + look_ahead
		battle._focus_camera(focus.lerp(destination, 0.12), camera_height)

func _active_exchange(front: Vector2) -> Vector2:
	var lifetime: float = 1.6 * sim.TICK_RATE
	while not exchanges.is_empty() and sim.tick - exchanges.front().tick > lifetime:
		exchanges.pop_front()
	var recent := exchanges.filter(func(shot): return shot.impact.distance_squared_to(front) < 32.0 ** 2)
	if recent.is_empty():
		return Vector2.INF
	recent.sort_custom(func(a, b):
		return _exchange_weight(a, front, lifetime) > _exchange_weight(b, front, lifetime))
	var lead: Dictionary = recent.front()
	var position := Vector2.ZERO
	var total := 0.0
	for shot in recent:
		if shot.impact.distance_squared_to(lead.impact) > 14.0 ** 2:
			continue
		var weight := _exchange_weight(shot, front, lifetime)
		position += shot.center * weight
		total += weight
	return position / total

func _exchange_weight(shot: Dictionary, front: Vector2, lifetime: float) -> float:
	return shot.weight / (1.0 + float(sim.tick - shot.tick) / (lifetime * 0.55) + front.distance_to(shot.impact) / 26.0)

func _watch_destroyed(unit: Dictionary) -> void:
	if unit.id in Campaign.DIG_TARGETS:
		_log("dig_destroyed", {"id": unit.id, "point": [unit.pos.x, unit.pos.y]})

func _watch_construction(unit: Dictionary) -> void:
	if unit.owner == 1 and unit.unit_type == "research_module":
		_log("module_complete")
