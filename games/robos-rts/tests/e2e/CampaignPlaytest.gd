extends RefCounted

# Shared player input and movement diagnostics for campaign playthroughs.
var sim: Node
var battle: Node
var events: Array[Dictionary] = []
var _movement := {}

func _init(engine: Node, controller: Node) -> void:
	sim = engine
	battle = controller

func mark(kind: String, details: Dictionary = {}) -> void:
	var event := details.merged({"event": kind, "seconds": float(sim.tick) / sim.TICK_RATE})
	events.append(event)
	if kind in ["phase", "progress", "result"]:
		print(JSON.stringify(event))

func units() -> Array:
	return sim.units.values().filter(func(unit): return unit.owner == 1 and not unit.get("campaign_scripted", false))

func visible_enemies() -> Array:
	return sim.units.values().filter(func(unit): return unit.owner > 1 and sim.can_see_unit(1, unit))

func command(group: Array, action: String, point := Vector2.ZERO, target := 0) -> bool:
	var tags := group.filter(func(unit): return unit.owner == 1 and sim.units.has(unit.tag)).map(func(unit): return unit.tag)
	if tags.is_empty():
		return false
	var result: Dictionary = sim.issue_command(tags, action, point, target)
	if result.ok:
		mark("command", {"action": action, "tags": tags, "point": [point.x, point.y], "target": target})
	return result.ok

func click(group: Array, point: Vector2, attack: bool) -> void:
	var tags := group.filter(func(unit): return unit.owner == 1 and sim.units.has(unit.tag)).map(func(unit): return unit.tag)
	if tags.is_empty():
		return
	battle.selected_tags.assign(tags)
	if attack:
		battle.pending_ability = "attack"
		battle._execute_pending_ability_at(point, false)
	else:
		battle._issue_smart_right_click(point, false)
	# The manual clock does not advance marker animations between commands.
	battle.click_markers.clear()
	mark("click", {"action": "attack" if attack else "right_click", "tags": tags, "point": [point.x, point.y]})

func sample_movement() -> void:
	for tag in _movement.keys():
		if not sim.units.has(tag):
			_movement.erase(tag)
	for unit in units():
		if unit.is_worker or unit.is_structure or unit.orders.is_empty():
			_movement.erase(unit.tag)
			continue
		var order: Dictionary = unit.orders.front()
		if order.type not in ["move", "attack_move", "attack_target"] or unit.attack_state != "idle" or unit.has("choke_yield"):
			_movement.erase(unit.tag)
			continue
		var goal: Vector2 = order.get("target_pos", unit.pos)
		var distance: float = unit.pos.distance_to(goal)
		if distance < 7.0:
			_movement.erase(unit.tag)
			continue
		var previous: Dictionary = _movement.get(unit.tag, {})
		if previous.is_empty() or previous.type != order.type or previous.goal.distance_to(goal) > 2.0:
			_movement[unit.tag] = {"type": order.type, "goal": goal, "anchor": unit.pos,
				"since": sim.tick, "best": distance, "reported_stall": false, "reported_backtrack": false}
			continue
		if unit.pos.distance_to(previous.anchor) > 2.0:
			previous.anchor = unit.pos
			previous.since = sim.tick
			previous.reported_stall = false
		if not previous.reported_stall and sim.tick - previous.since >= 8 * sim.TICK_RATE:
			previous.reported_stall = true
			_movement_event("stall", unit, goal, distance)
		previous.best = minf(previous.best, distance)
		if not previous.reported_backtrack and distance - previous.best >= 12.0:
			previous.reported_backtrack = true
			_movement_event("backtrack", unit, goal, distance)

func _movement_event(kind: String, unit: Dictionary, goal: Vector2, distance: float) -> void:
	var nav_goal: Vector2 = unit.get("nav_goal", Vector2.INF)
	mark(kind, {"tag": unit.tag, "unit": unit.unit_type, "position": [unit.pos.x, unit.pos.y],
		"goal": [goal.x, goal.y], "distance": distance,
		"navigation_goal": [nav_goal.x, nav_goal.y] if nav_goal.is_finite() else [],
		"path": unit.path.map(func(point): return [point.x, point.y])})

func write_report(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write playthrough report to " + path)
		return false
	file.store_string(JSON.stringify(events, "  "))
	return true
