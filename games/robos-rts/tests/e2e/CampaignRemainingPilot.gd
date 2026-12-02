extends "res://tests/e2e/CampaignFrontierPilot.gd"

const BlinkRoute = preload("res://tests/e2e/CampaignBlinkRoute.gd")
const TerrainRoute = preload("res://tests/e2e/CampaignTerrainRoute.gd")
var mission
var _blink_goal := Vector2.INF
var _blink_points: Array[Vector2] = []
var _objective := ""
var _walk_goal := Vector2.INF
var _walk_points: Array[Vector2] = []
var _movement := {}
var _recover_until := {}
var navigation_recoveries: Array[Dictionary] = []

func _init(engine: Node, selected: int) -> void:
	super(engine, selected)
	mission = sim.campaign.remaining

func play(second: int) -> void:
	game_second = second
	if second % 2 != 0:
		return
	var own := _own()
	_recover_stalled_movement(own)
	_hero_powers(own)
	if mission.kind in ["shrines", "tendrils"]:
		_seer(own)
		if mission.kind == "tendrils" and mission.phase > 0:
			_macro(own)
		return
	if mission.kind in ["laboratory", "charges"]:
		var point := _objective_point()
		if mission.kind == "charges" and not mission.incapacitated.is_empty():
			point = sim.units[mission.incapacitated.keys()[0]].pos
		elif mission.kind == "charges" and mission.phase < mission.data.objectives.size():
			var id: String = mission.data.objectives[mission.phase]
			if mission.channel.has(id):
				var threats := _fight_near(point, 30)
				if not threats.is_empty():
					point = threats[0].pos
		if mission.kind == "laboratory" and mission.phase > 0:
			_go(_ground(own), point, "move")
		else:
			var fighters := _ground(own).filter(func(unit): return not unit.has("support"))
			_march(fighters, point)
			if not fighters.is_empty():
				for medic in _ground(own).filter(func(unit): return unit.has("support")):
					_go([medic], fighters[0].pos, "follow", fighters[0].tag)
		return
	_macro(own)
	var army := own.filter(func(unit): return not unit.is_structure and not unit.is_worker and not unit.get("campaign_autonomous", false))
	if mission.kind == "escort":
		var walkers := _kind(own, "campaign_goliath")
		if not walkers.is_empty():
			_go(army, walkers[0].pos)
			var workers := _near(_kind(own, "pioneer"), walkers[0].pos).slice(0, 3)
			for worker in workers:
				if walkers[0].hp < walkers[0].max_hp and (worker.orders.is_empty() or worker.orders[0].type != "repair"):
					_order_units([worker], "repair", walkers[0].pos, walkers[0].tag)
		return
	if mission.kind in ["last_stand", "artifact"]:
		var target: Vector2 = Vector2(mission.data.defend[0], mission.data.defend[1])
		var relics := _kind(own, "charged_relic")
		if not relics.is_empty():
			target = relics[0].pos
			var enemies := _fight_near(target, 70)
			if enemies.size() >= 14 or enemies.any(func(unit): return unit.unit_type == "brood_matriarch"):
				_order_units([relics[0]], "relic_nova")
		var threats := _fight_near(target, 60)
		_go(army, threats[0].pos if not threats.is_empty() else target + Vector2(-8, 0))
		return
	if mission.kind == "broadcast" and mission.phase == 0:
		var prototype := _kind(own, "campaign_goliath")
		_go(prototype, _objective_point())
		return
	var goal := _objective_point()
	if mission.kind == "cores":
		_ferry(own, goal)
	if mission.kind in ["cores", "firestorm", "fields", "platforms"]:
		for ship in army:
			if ship.unit_type == "kestrel_interceptor" and ship.pos.distance_to(goal) < 16:
				_order_units([ship], "fighter_assault")
			elif ship.unit_type == "kestrel_assault" and ship.pos.distance_to(goal) > 22:
				_order_units([ship], "fighter_intercept")
	var danger := _fight_near(hub.get("pos", goal), 24)
	if not danger.is_empty() and army.size() < 20:
		goal = danger[0].pos
	if army.size() >= 14 or game_second > 150:
		_go(army, goal)
	elif not hub.is_empty():
		_go(army, hub.pos + Vector2(8, 5))

func _objective_point() -> Vector2:
	if mission.kind == "broadcast" and not mission.secret_found:
		return Vector2(mission.data.documents[0], mission.data.documents[1])
	if mission.kind == "laboratory" and mission.phase > 0:
		return Vector2(mission.data.exit[0], mission.data.exit[1])
	if mission.kind == "fields":
		var generators: Array = sim.units.values().filter(func(unit): return unit.unit_type == "distortion_generator")
		if not generators.is_empty():
			return _near(generators, hub.pos)[0].pos
	if mission.kind == "charges" and mission.phase == 2 and sim.units.has(mission._matriarch_tag):
		return sim.units[mission._matriarch_tag].pos
	var targets: Array = []
	for id in mission.data.objectives:
		if not mission.completed.has(id):
			var target := _named(id)
			if not target.is_empty():
				targets.append(target)
	if targets.is_empty():
		return hub.get("pos", Vector2.ZERO)
	if mission.kind == "shrines":
		return targets[0].pos
	if mission.kind == "charges":
		return _named(mission.data.objectives[mini(mission.phase, mission.data.objectives.size() - 1)]).pos
	var own := _own()
	var army := _ground(own)
	var center: Vector2 = army[0].pos if not army.is_empty() else hub.get("pos", Vector2.ZERO)
	if _objective.is_empty() or _named(_objective).is_empty() or mission.completed.has(_objective):
		_objective = _near(targets, center)[0].id
	return _named(_objective).pos

func _march(fighters: Array, destination: Vector2) -> void:
	fighters = fighters.filter(func(unit): return game_second >= int(_recover_until.get(unit.tag, 0)))
	if fighters.is_empty():
		return
	var leader: Dictionary = fighters[0]
	if _walk_goal.distance_to(destination) > 4:
		_walk_goal = destination
		var clearance: float = fighters.map(func(unit): return unit.radius).max()
		_walk_points = TerrainRoute.route(sim, leader.pos, destination, clearance)
	while not _walk_points.is_empty() and fighters.all(func(unit): return unit.pos.distance_to(_walk_points[0]) < 8):
		_walk_points.pop_front()
	var goal: Vector2 = destination if _walk_points.is_empty() else _walk_points[0]
	var doors: Array = sim.query_units_in_radius(leader.pos, 18).filter(func(unit):
		return unit.unit_type == "campaign_bulkhead" and sim.can_see_unit(1, unit))
	if not doors.is_empty():
		_go(fighters, doors[0].pos, "attack_target", doors[0].tag)
	else:
		_go(fighters, goal)

func _recover_stalled_movement(own: Array) -> void:
	if _walk_points.is_empty() or mission.kind not in ["laboratory", "charges"]:
		return
	var goal: Vector2 = _walk_points[0]
	for unit in own:
		if unit.is_structure or unit.has("support") or game_second < int(_recover_until.get(unit.tag, 0)):
			continue
		var sample: Dictionary = _movement.get(unit.tag, {"position": unit.pos, "second": game_second})
		if unit.pos.distance_to(sample.position) > 1 or unit.pos.distance_to(goal) < 6:
			sample = {"position": unit.pos, "second": game_second}
		_movement[unit.tag] = sample
		if game_second - int(sample.second) < 12 or not _fight_near(unit.pos, 20).is_empty():
			continue
		var forward: Vector2 = unit.pos.direction_to(goal)
		for side in [1.0, -1.0]:
			var point: Vector2 = unit.pos + forward.orthogonal() * side * 4 - forward * 2
			if not sim.can_see_position(1, point):
				continue
			var path: Array = sim.compute_smooth_path(unit.pos, point, unit.radius)
			if path.is_empty() or path.back().distance_to(point) > 2:
				continue
			if _order_units([unit], "move", point):
				_recover_until[unit.tag] = game_second + 4
				_movement[unit.tag] = {"position": unit.pos, "second": game_second}
				navigation_recoveries.append({"second": game_second, "tag": unit.tag, "command": "move", "x": point.x, "y": point.y})
				break

func _seer(own: Array) -> void:
	var seers := _kind(own, "seer_neral")
	if seers.is_empty():
		return
	var seer: Dictionary = seers[0]
	var escort := own.filter(func(unit): return not unit.is_structure and not unit.is_worker and unit.tag != seer.tag)
	_go(escort, seer.pos)
	var point: Vector2
	if mission.kind == "tendrils" and mission.phase == 0:
		point = Vector2(mission.data.defend[0], mission.data.defend[1])
	elif mission.completed.size() == mission.data.objectives.size():
		point = Vector2(mission.data.exit[0], mission.data.exit[1]) if mission.data.has("exit") else seer.pos
	else:
		point = _objective_point()
	if seer.pos.distance_to(point) < 5.5:
		return
	var approach := point
	for angle in 16:
		var at := point + Vector2.from_angle(angle * TAU / 16) * 4.5
		if not sim._is_point_blocked_by_static(at, seer.radius):
			approach = at
			break
	if _blink_goal.distance_to(approach) > 3:
		_blink_goal = approach
		_blink_points = BlinkRoute.route(sim, seer.pos, approach, seer.radius, mission.data.get("vision_triggers", []))
	while not _blink_points.is_empty() and seer.pos.distance_to(_blink_points[0]) < 2:
		_blink_points.pop_front()
	if _blink_points.is_empty():
		_precise_move(seer, approach)
		return
	var next: Vector2 = _blink_points[0]
	if sim._has_clear_line_of_walk(seer.pos, next, seer.radius):
		# Cloak-and-Blink traversal uses deliberate move clicks. Attack-move can
		# stop the melee hero to chase a ranged defender on another cliff.
		_precise_move(seer, next)
	elif seer.pos.distance_to(next) <= 18 and sim.can_see_position(1, next) and seer.phase_cooldown <= 0:
		_order_units([seer], "phase_step", next)
	elif not sim.can_see_position(1, next) and _approach_blink_reveal(seer, next):
		pass
	else:
		_precise_move(seer, next)

func _approach_blink_reveal(seer: Dictionary, landing: Vector2) -> bool:
	# Use the authored cliff-edge lookout regions, never grant extra vision.
	# Walking into a region lets the normal mission trigger reveal the landing.
	var approaches: Array[Vector2] = []
	for trigger in mission.data.get("vision_triggers", []):
		var reveals := false
		for shape in trigger.reveal:
			if shape.has("circle"):
				reveals = reveals or landing.distance_to(Vector2(shape.circle[0], shape.circle[1])) <= float(shape.circle[2])
			else:
				var r: Array = shape.rect
				var center := Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5)
				reveals = reveals or landing.distance_to(center) <= Vector2(r[2], r[3]).length() * 0.5
		if not reveals:
			continue
		for shape in trigger.enter:
			if shape.has("circle"):
				approaches.append(Vector2(shape.circle[0], shape.circle[1]))
			else:
				var r: Array = shape.rect
				approaches.append(Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5))
	approaches.sort_custom(func(a, b): return seer.pos.distance_squared_to(a) < seer.pos.distance_squared_to(b))
	for point in approaches:
		if seer.pos.distance_to(point) < 1:
			continue
		var path: Array = sim.compute_smooth_path(seer.pos, point, seer.radius)
		if not path.is_empty() and path.back().distance_to(point) < 2:
			_precise_move(seer, point)
			return true
	return false

func _precise_move(unit: Dictionary, point: Vector2) -> void:
	# The army helper accepts a four-unit arrival radius. Blink route nodes are
	# four units apart, so that tolerance can leave a solo hero idle forever.
	var order: Dictionary = unit.orders.front() if not unit.orders.is_empty() else {}
	if order.get("type") != "move" or order.get("target_pos", Vector2.INF).distance_to(point) > 1:
		_order_units([unit], "move", point)

func _hero_powers(own: Array) -> void:
	for hero in own.filter(func(unit): return unit.tag in mission.heroes):
		var enemies := _fight_near(hero.pos, 18)
		if enemies.is_empty():
			continue
		match hero.unit_type:
			"captain_vale": _order_units([hero], "commander_shot", enemies[0].pos, enemies[0].tag)
			"commander_rook": _order_units([hero], "commander_grenade", enemies[0].pos)
			"engineer_holt": _order_units([hero], "engineer_turret", hero.pos + Vector2(4, 1))
			"seer_neral":
				var detectors := enemies.filter(func(unit): return sim.detector_is_active(unit))
				if not detectors.is_empty():
					_order_units([hero], "seer_prison", detectors[0].pos, detectors[0].tag)

func _macro(own: Array) -> void:
	var bases := own.filter(func(unit): return unit.unit_type in ["colony_hub", "heartstone"])
	if bases.is_empty():
		return
	hub = bases[0]
	var workers := own.filter(func(unit): return unit.is_worker)
	var concord: bool = hub.unit_type == "heartstone"
	var player: Dictionary = sim.players[1]
	if mission.kind == "last_stand" and player.units_killed >= [1500, 1500, 2000, 2500][mission._difficulty]:
		return
	for base in bases:
		if workers.size() < 28 and base.production_queue.is_empty():
			_order_units([base], "train_mote" if concord else "train_pioneer")
	for worker in workers:
		if worker.orders.is_empty():
			sim.issue_SmartHarvest(worker.tag)
	var taps := _kind(own, "aether_prism" if concord else "aether_tap")
	if taps.size() < 2:
		for vent in sim.resources.values():
			if vent.resource_type == "aether_vent" and sim.can_see_position(1, vent.pos) and vent.pos.distance_to(hub.pos) < 35 \
					and not taps.any(func(tap): return tap.pos.distance_to(vent.pos) < 3):
				_build(workers, "aether_prism" if concord else "aether_tap", [vent.pos])
	if game_second % 12 == 0:
		for tap in taps:
			if tap.build_progress >= 1:
				_order_units(workers, "fill_gas", tap.pos, tap.tag)
	if player.supply_cap - player.supply_used < 12 and player.supply_cap < 200:
		_build(workers, "resonator" if concord else "silo", _build_sites(""))
	var halls := _kind(own, "waystone" if concord else "muster_hall")
	if halls.size() < 5:
		_build(workers, "waystone" if concord else "muster_hall", _build_sites(""))
	if concord:
		for hall in halls:
			if hall.build_progress >= 1 and hall.production_queue.is_empty():
				_order_units([hall], "train_skirmisher" if player.aether >= 50 else "train_sunblade")
		return
	if _kind(own, "field_armory").is_empty():
		_build(workers, "field_armory", _build_sites(""))
	for armory in _kind(own, "field_armory"):
		if armory.build_progress >= 1 and armory.production_queue.is_empty():
			_order_units([armory], "research_weapons" if player.upgrades.weapons <= player.upgrades.armor else "research_armor")
	var infantry := _ground(own)
	for hall in halls:
		if hall.build_progress < 1 or not hall.production_queue.is_empty():
			continue
		var attachment: Dictionary = sim.production_attachment(hall, false)
		if attachment.is_empty() and player.aether >= 50 and _kind(own, "triage_specialist").size() * 8 < infantry.size():
			if _order_units([hall], "attach_research_module"):
				continue
		var train := "rifleman"
		if not attachment.is_empty() and attachment.build_progress >= 1 and player.aether >= 25:
			train = "triage_specialist" if _kind(own, "triage_specialist").size() * 8 < infantry.size() else "breacher" if _kind(own, "breacher").size() * 6 < infantry.size() else "rifleman"
		_order_units([hall], "train_" + train)
	if mission.kind in ["cores", "firestorm", "fields", "platforms", "artifact"]:
		if _kind(own, "workshop").is_empty():
			_build(workers, "workshop", _build_sites(""))
		if sim.campaign.allows_training("dreadnought") and _kind(own, "ignition_core").is_empty():
			_build(workers, "ignition_core", _build_sites(""))
		var hangars := _kind(own, "airframe_hangar")
		if hangars.size() < 3:
			_build(workers, "airframe_hangar", _build_sites(""))
		for hangar in hangars:
			if hangar.build_progress < 1 or not hangar.production_queue.is_empty():
				continue
			var train := "dreadnought" if sim.campaign.allows_training("dreadnought") else "night_harrier" if sim.campaign.allows_training("night_harrier") else "kestrel_interceptor"
			if sim.get_node("/root/RTSData").get_unit_def(train).get("attachment_required", "") == "research_module" \
					and sim.production_attachment(hangar, false).is_empty():
				_order_units([hangar], "attach_research_module")
				continue
			if _kind(own, "rampart_transport").size() < 2 and mission.kind == "cores":
				train = "rampart_transport"
			_order_units([hangar], "train_" + train)

func _build_sites(_type: String) -> Array:
	var result: Array = []
	for radius in [10, 14, 18, 22, 26, 30]:
		for angle in 24:
			result.append((hub.pos + Vector2.from_angle(angle * TAU / 24) * radius).snapped(Vector2(0.5, 0.5)))
	return result

func _ferry(own: Array, goal: Vector2) -> void:
	for ship in _kind(own, "rampart_transport"):
		if ship.get("passengers", []).is_empty():
			if ship.pos.distance_to(hub.pos) < 14:
				_order_units([ship], "load_transport")
			else:
				_go([ship], hub.pos, "move")
		else:
			var landing: Vector2 = sim._project_destination(ship.pos, goal, 1.0, false)
			if ship.pos.distance_to(landing) > 5:
				_go([ship], landing, "move")
			elif sim.can_see_position(1, landing):
				_order_units([ship], "unload_transport", landing)
