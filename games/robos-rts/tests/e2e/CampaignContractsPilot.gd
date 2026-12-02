extends RefCounted

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node
var mission_index: int
var hub: Dictionary
var agent: Dictionary
var failed_geometry := false
var raid_stage := -1
var scout_tag := 0
var strike_stage := -1
var home_defenders: Array[int] = []
var assault_waypoint := 0

func _init(engine: Node, selected: int) -> void:
	sim = engine
	mission_index = selected
	hub = _named("operation_hub")
	agent = _named("field_agent")
	if not agent.is_empty():
		sim.issue_command([agent.tag], "hold_fire")
	_check_opening_layout()

func play(second: int) -> void:
	match mission_index:
		Campaign.CONTRACT: _contract(second)
		Campaign.COVERT: _covert(second)
		Campaign.BREAKOUT: _breakout(second)

func _check_opening_layout() -> void:
	for unit in sim.units.values():
		if sim.terrain_grid.overlaps(unit.pos, unit.radius, false, unit.is_structure):
			printerr("Opening unit overlaps blocked terrain: %s at %s" % [unit.id, unit.pos])
			failed_geometry = true
	for deposit in sim.resources.values():
		if sim.terrain_grid.overlaps(deposit.pos, deposit.radius, false, true):
			printerr("Resource overlaps blocked terrain: %s" % deposit.pos)
			failed_geometry = true

func _named(id: String) -> Dictionary:
	return sim.campaign._named(sim, id)

func _army() -> Array:
	return sim.units.values().filter(func(unit): return unit.owner == 1 and not unit.is_worker and not unit.is_structure and not unit.get("campaign_agent", false))

func _order(squad: Array, command: String, point: Vector2) -> void:
	if not squad.is_empty():
		sim.issue_command(squad.map(func(unit): return unit.tag), command, point)

func _contract(second: int) -> void:
	if not sim.units.has(hub.get("tag", 0)):
		hub = _named("mercenary_hub")
		if hub.is_empty() or hub.owner != 1:
			return
	var people: Array = sim.units.values().filter(func(unit): return unit.owner == 1)
	var workers := people.filter(func(unit): return unit.is_worker)
	var units := _army()
	var stats: Dictionary = sim.players[1]
	var bought: bool = sim.campaign.stage > 0
	if not bought and second < 115 and workers.size() < 17 and hub.production_queue.is_empty():
		sim.issue_command([hub.tag], "train_pioneer")
	if bought:
		_reinforce_contract(people, workers, units, second)
	elif second < 92:
		var hall := _named("operation_hall")
		if not hall.is_empty() and hall.production_queue.is_empty():
			sim.issue_command([hall.tag], "train_rifleman")
	if (bought or stats.supply_cap < 39) and stats.supply_cap - stats.supply_used < 8 and stats.crystal >= 100:
		var builders := workers.filter(func(unit): return not unit.orders.any(func(order): return order.type == "build"))
		for point in [Vector2(155,116), Vector2(154,121), Vector2(149,126), Vector2(154,145), Vector2(38,215)]:
			if not builders.is_empty() and sim.can_place_structure("silo", point):
				sim.issue_command([builders[0].tag], "build_silo", point)
				break
	for worker in workers:
		if worker.orders.is_empty():
			sim.issue_SmartHarvest(worker.tag)
	if not bought:
		if not sim.units.has(scout_tag):
			var riders := units.filter(func(unit): return unit.unit_type == "rail_skimmer")
			if not riders.is_empty():
				scout_tag = riders[0].tag
		var scout: Dictionary = sim.units.get(scout_tag, {})
		if not scout.is_empty() and (scout.orders.is_empty() or second % 12 == 0):
			_collect_visible_salvage(scout)
		_defend_opening_base(units.filter(func(unit): return unit.tag != scout_tag), workers)
		return
	if hub.id == "operation_hub":
		_defend_opening_base(units, workers)
	_advance_mercenaries(units)

func _reinforce_contract(people: Array, workers: Array, units: Array, second: int) -> void:
	var stats: Dictionary = sim.players[1]
	var medics := units.filter(func(unit): return unit.unit_type == "triage_specialist")
	var cannons := units.filter(func(unit): return unit.unit_type in ["howitzer", "howitzer_emplaced"])
	for building in people:
		if not building.is_structure or building.build_progress < 1.0 or not building.production_queue.is_empty():
			continue
		match building.unit_type:
			"muster_hall":
				var recruit := "triage_specialist" if medics.size() < 3 and stats.aether >= 25 else "rifleman"
				if not sim.issue_command([building.tag], "train_" + recruit).ok and recruit != "rifleman":
					sim.issue_command([building.tag], "train_rifleman")
			"workshop":
				if cannons.size() < 4 and stats.aether >= 125:
					sim.issue_command([building.tag], "train_howitzer")
				elif stats.crystal >= 180 and stats.aether >= 50:
					sim.issue_command([building.tag], "train_warden_walker")
			"aether_tap":
				if second % 12 == 0:
					sim.issue_command(workers.map(func(unit): return unit.tag), "fill_gas", building.pos, building.tag)

func _defend_opening_base(units: Array, workers: Array) -> void:
	var defend := Vector2(156, 138)
	home_defenders = home_defenders.filter(func(tag): return sim.units.has(tag))
	var local := units.filter(func(unit):
		return unit.pos.distance_to(hub.pos) < 28.0 and unit.unit_type not in ["howitzer", "howitzer_emplaced"])
	for unit in local:
		if home_defenders.size() < 12 and not home_defenders.has(unit.tag):
			home_defenders.append(unit.tag)
	var bunker := _named("operation_hall")
	for unit in sim.units.values():
		if unit.owner == 1 and unit.unit_type == "field_bunker" and unit.pos.distance_to(defend) < 8.0:
			bunker = unit
			break
	if bunker.get("unit_type") != "field_bunker" and sim.players[1].crystal >= 175:
		var builder := workers.filter(func(unit): return unit.pos.distance_to(defend) < 26 and not unit.orders.any(func(order): return order.type == "build"))
		if not builder.is_empty() and sim.can_place_structure("field_bunker", Vector2(155, 136)):
			sim.issue_command([builder[0].tag], "build_field_bunker", Vector2(155, 136))
	elif bunker.get("unit_type") == "field_bunker" and bunker.build_progress >= 1.0:
		var garrison := local.filter(func(unit):
			return unit.unit_type == "rifleman" and home_defenders.has(unit.tag) and not unit.has("embarked_in"))
		var open_slots: int = 4 - bunker.get("passengers", []).size()
		for defender in garrison.slice(0, open_slots):
			if not defender.orders.any(func(order): return order.type == "enter_bunker"):
				sim.issue_command([defender.tag], "enter_bunker", bunker.pos, bunker.tag)
	var defenders := local.filter(func(unit):
		return home_defenders.has(unit.tag) and not unit.has("embarked_in") and unit.orders.is_empty())
	_order(defenders, "attack_move", defend)

func _advance_mercenaries(units: Array) -> void:
	var fortress := _named("rival_fortress")
	if fortress.is_empty():
		return
	var artillery := units.filter(func(unit): return unit.unit_type in ["howitzer", "howitzer_emplaced"])
	var escort := units.filter(func(unit):
		return not home_defenders.has(unit.tag) and not artillery.has(unit) and not unit.has("embarked_in"))
	var waypoints := [Vector2(60, 178), Vector2(60, 151), Vector2(62, 127), Vector2(86, 105), Vector2(85, 72)]
	var point: Vector2 = waypoints[assault_waypoint]
	var ready := artillery if not artillery.is_empty() else escort
	if assault_waypoint < waypoints.size() - 1 and ready.any(func(unit): return unit.pos.distance_to(point) < 6.0):
		assault_waypoint += 1
		point = waypoints[assault_waypoint]
	for gun in artillery:
		var enemies: Array = sim.query_units_in_radius(gun.pos, 28.0).filter(func(unit):
			return unit.owner == 2 and unit.flight_height <= 0.0 and unit.pos.distance_to(gun.pos) > 7.0 and sim.can_see_unit(1, unit))
		if gun.unit_type == "howitzer" and not enemies.is_empty():
			sim.issue_command([gun.tag], "emplace")
		elif gun.unit_type == "howitzer_emplaced" and enemies.is_empty():
			sim.issue_command([gun.tag], "mobilize")
		elif gun.unit_type == "howitzer" and gun.orders.is_empty():
			_order([gun], "attack_move", point)
	var leader: Dictionary = artillery[0] if not artillery.is_empty() else {}
	var line: Vector2 = point
	if not leader.is_empty() and leader.pos.distance_to(point) > 12.0:
		line = leader.pos.move_toward(point, 9.0)
	if assault_waypoint == waypoints.size() - 1 and ready.any(func(unit): return unit.pos.distance_to(point) < 7.0):
		line = fortress.pos
	_order(escort.filter(func(unit): return unit.orders.is_empty() or unit.orders.front().target_pos.distance_to(line) > 5.0),
		"attack_move", line)

func _collect_visible_salvage(scout: Dictionary) -> void:
	var candidates: Array = sim.campaign.snapshot(sim, 1).markers.filter(func(marker):
		return marker.label in ["Salvage scrap", "Salvage site"])
	candidates.sort_custom(func(a, b):
		return scout.pos.distance_squared_to(Vector2(a.point[0], a.point[1])) < scout.pos.distance_squared_to(Vector2(b.point[0], b.point[1])))
	for marker in candidates:
		var point := Vector2(marker.point[0], marker.point[1])
		var route: Array = sim.compute_smooth_path(scout.pos, point, scout.radius, false, 3.0)
		if not route.is_empty() and route.back().distance_to(point) < 4.0:
			_order([scout], "move", route.back())
			return
	var route := [Vector2(148, 148), Vector2(127, 150), Vector2(152, 103), Vector2(165, 87)]
	var point: Vector2 = route[int(sim.tick / (32 * sim.TICK_RATE)) % route.size()]
	_order([scout], "move", point)

func _covert(second: int) -> void:
	if not sim.units.has(agent.tag):
		return
	var stage: int = sim.campaign.stage
	var sites := ["relay_array", "holding_lab", "weapons_core"]
	var stands := [Vector2(54,76), Vector2(106,80), Vector2(167,87)]
	var target := _named(sites[stage])
	var stand: Vector2 = stands[stage]
	if not target.is_empty() and not agent.has("agent_strike"):
		var strike: Vector2 = target.pos + Vector2(0,-3)
		if agent.campaign_strikes > 0 and agent.pos.distance_to(strike) <= 29.5 and sim.can_see_position(1, strike):
			sim.issue_command([agent.tag], "agent_strike", strike)
		elif agent.campaign_strikes > 0 and agent.pos.distance_to(stand) > 2.5:
			if agent.orders.is_empty() or raid_stage != stage:
				_order([agent], "move", stand)
	if second % 10 == 0 and agent.campaign_strikes == 0 and not agent.has("agent_strike"):
		_order(_army(), "attack_move", target.get("pos", stand))
	raid_stage = stage

func _breakout(second: int) -> void:
	if not sim.units.has(agent.tag):
		return
	var stage: int = sim.campaign.stage
	var sites := ["prison_entry","security_hub","main_prison"]
	var stands := [Vector2(32,80), Vector2(87,80), Vector2(159,84)]
	var target := _named(sites[stage])
	var stand: Vector2 = stands[stage]
	var cells := ["west_block", "east_block"]
	if stage >= 1 and stage <= 2 and not _named(cells[stage - 1]).is_empty():
		var block := _named(cells[stage - 1])
		if second % 10 == 0:
			_order(_army(), "attack_move", block.pos)
	else:
		if second % 10 == 0:
			_order(_army(), "attack_move", target.get("pos", stand))
	if not agent.has("agent_strike"):
		if stage != 0 and strike_stage != stage and agent.campaign_strikes > 0 and not target.is_empty() and agent.pos.distance_to(target.pos) <= 29.5 and sim.can_see_position(1, target.pos):
			if sim.issue_command([agent.tag], "agent_strike", target.pos).ok:
				strike_stage = stage
		elif agent.pos.distance_to(stand) > 2.5:
			if agent.orders.is_empty() or raid_stage != stage:
				_order([agent], "move", stand)
	raid_stage = stage
