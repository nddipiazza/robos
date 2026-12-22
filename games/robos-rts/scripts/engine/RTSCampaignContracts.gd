extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/campaign-contracts.json"))
static var SALVAGE_RENEW_SECONDS: Array = _catalog["SALVAGE_RENEW_SECONDS"]

const CONTRACT_PRICE := 6000
const AGENT_ID := "field_agent"
var workshop_definition: Dictionary
var roadwarden_contract = preload("res://scripts/engine/RTSEvacuation.gd").new()
var _data: Dictionary
var _difficulty: int
var _enemy_stock := 0
var _next_income := 0
var _next_raid := 0
var _raid := 0
var _contract_bought := false
var _collected := {}
var _mercenary_tags: Array[int] = []
var _salvage_renew_at := {}

func _init(engine, campaign, data: Dictionary) -> void:
	_data = data
	_difficulty = campaign.DIFFICULTIES.find(campaign.difficulty)
	if campaign.mission_index == campaign.CONTRACT:
		workshop_definition = engine.get_node("/root/RTSData").get_unit_def("workshop").duplicate(true)
		workshop_definition.trains.append_array(["cinder_runner", "rail_skimmer", "warden_walker"])
		workshop_definition.abilities.append_array(["train_cinder_runner", "train_rail_skimmer", "train_warden_walker"])
		engine._link_production_attachment(campaign._named(engine, "operation_hall"), campaign._named(engine, "operation_module"))
		for id in _data.mercenaries:
			var unit: Dictionary = campaign._named(engine, id)
			if not unit.is_empty():
				campaign._reserve(engine, unit)
				_mercenary_tags.append(unit.tag)
		var fortress: Dictionary = campaign._named(engine, "rival_fortress")
		if not fortress.is_empty():
			fortress["campaign_shielded"] = true
		_next_income = engine.tick + engine.TICK_RATE
		_next_raid = engine.tick + [104, 80, 65, 55][_difficulty] * engine.TICK_RATE
		campaign._speak(engine, "scrapyard_contract_start")
		return
	var agent: Dictionary = campaign._named(engine, AGENT_ID)
	agent.name = "Shade Agent Voss" if campaign.mission_index == campaign.COVERT else "Shade Agent Trychus"
	agent["hero_profile"] = "shade_voss" if campaign.mission_index == campaign.COVERT else "shade_rook"
	agent["campaign_agent"] = true
	agent["campaign_strikes"] = 1 if campaign.mission_index == campaign.COVERT else 2
	agent.cloaked = true
	agent.max_hp = 175.0 if campaign.mission_index == campaign.COVERT else 220.0
	agent.hp = agent.max_hp
	if campaign.mission_index == campaign.COVERT:
		for index in range(1, _data.objectives.size()):
			var target: Dictionary = campaign._named(engine, _data.objectives[index])
			target["campaign_shielded"] = true
		campaign._speak(engine, "glass_knife_start")
	else:
		_next_raid = engine.tick + 14 * engine.TICK_RATE
		campaign._speak(engine, "blackgate_start")

func step(engine, campaign) -> void:
	if campaign.mission_index == campaign.CONTRACT:
		_step_contract(engine, campaign)
		return
	var agent: Dictionary = campaign._named(engine, AGENT_ID)
	if agent.is_empty():
		campaign._finish(engine, false, "The Shade Agent was lost.")
		return
	if campaign.mission_index == campaign.COVERT:
		_step_covert(engine, campaign, agent)
	else:
		_step_breakout(engine, campaign)

func _point(pair: Array) -> Vector2:
	return Vector2(float(pair[0]), float(pair[1]))

func _step_contract(engine, campaign) -> void:
	var base: Dictionary = campaign._named(engine, "operation_hub")
	if base.is_empty() and _contract_bought:
		base = campaign._named(engine, "mercenary_hub")
	if base.is_empty():
		campaign._finish(engine, false, "Your scrapyard bases were destroyed.")
		return
	var fortress: Dictionary = campaign._named(engine, "rival_fortress")
	if fortress.is_empty():
		campaign._finish(engine, true, "The Directorate lost control of the scrapyard.")
		return
	for index in _data.caches.size():
		var entry: Array = _data.caches[index]
		if not _collected.has(index) and campaign._squad_near(engine, _point(entry), 4.0):
			_collected[index] = true
			var resource: String = entry[3] if entry.size() > 3 else "crystal"
			engine.players[1][resource] += int(entry[2])
			engine.notice.emit(1, "+%d %s from salvage." % [int(entry[2]), resource.capitalize()], "info")
	for index in _data.salvage_sites.size():
		var point := _point(_data.salvage_sites[index])
		if _salvage_renew_at.has(index):
			if engine.tick >= _salvage_renew_at[index] and not campaign._squad_near(engine, point, 12.0):
				_salvage_renew_at.erase(index)
		elif campaign._squad_near(engine, point, 3.75):
			_salvage_renew_at[index] = engine.tick + SALVAGE_RENEW_SECONDS[_difficulty] * engine.TICK_RATE
			engine.players[1].crystal += 150
			engine.notice.emit(1, "+150 Crystal from a salvage site.", "info")
	_collect_relics(engine, campaign)
	if not _contract_bought and engine.players[1].crystal >= CONTRACT_PRICE:
		engine.players[1].crystal -= CONTRACT_PRICE
		_contract_bought = true
		campaign.stage = 1
		fortress.erase("campaign_shielded")
		campaign._release_reserves(engine, _mercenary_tags, 1)
		for tag in _mercenary_tags:
			if engine.units.has(tag) and engine.units[tag].is_worker:
				engine.issue_SmartHarvest(tag)
		var camp: Dictionary = campaign._named(engine, "mercenary_hub")
		if not camp.is_empty():
			engine.set_starting_mineral_rally(camp)
		engine.notice.emit(1, "Contract secured. The mercenary company has joined your army.", "info")
	if not _contract_bought and engine.tick >= _next_income:
		var yards := 0
		for id in _data.yards:
			if not campaign._named(engine, id).is_empty():
				yards += 1
		_enemy_stock += yards * [3, 5, 7, 9][_difficulty]
		_next_income += engine.TICK_RATE
		if _enemy_stock >= CONTRACT_PRICE:
			campaign._finish(engine, false, "The Directorate bought the contract first.")
			return
	if engine.tick >= _next_raid:
		for id in _data.yards:
			var yard: Dictionary = campaign._named(engine, id)
			if not yard.is_empty():
				var attackers: Array[int] = campaign._spawn_force(engine, 2, _point(_data.raid_musters[id]),
					{"rifleman": 2 + _difficulty, "breacher": 1 + int(_raid / 3)})
				engine.issue_command(attackers, "attack_move", base.pos)
				break
		_raid += 1
		_next_raid = engine.tick + [90, 76, 65, 56][_difficulty] * engine.TICK_RATE

func _collect_relics(engine, campaign) -> void:
	for index in _data.relics.size():
		var key := "relic_%d" % index
		if not _collected.has(key) and campaign._pickup_near(engine, _point(_data.relics[index]), 4.0):
			_collected[key] = true
			engine.notice.emit(1, "Concord relic recovered.", "info")

func _step_covert(engine, campaign, agent: Dictionary) -> void:
	for id in _data.operatives:
		if campaign._named(engine, id).is_empty():
			_collected[id] = true
	if not campaign._named(engine, _data.objectives[campaign.stage]).is_empty():
		return
	campaign.stage += 1
	if campaign.stage == _data.objectives.size():
		campaign._finish(engine, true, "The Directorate weapons program has been dismantled.")
		return
	var target: Dictionary = campaign._named(engine, _data.objectives[campaign.stage])
	target.erase("campaign_shielded")
	agent.campaign_strikes += 1
	var rally := _point(_data.reinforcements[campaign.stage - 1])
	campaign.troops_joined += campaign._spawn_force(engine, 1, rally, {"rifleman": 3, "triage_specialist": 1}).size()
	engine.notice.emit(1, "Support squad ready. A field strike charge is available.", "info")

func _step_breakout(engine, campaign) -> void:
	for index in _data.cells.size():
		var cell: Dictionary = _data.cells[index]
		if not _collected.has(cell.id) and campaign._named(engine, cell.id).is_empty():
			_collected[cell.id] = true
			campaign.troops_joined += campaign._spawn_force(engine, 1, _point(cell.release), {"rifleman": 3, "triage_specialist": 1}).size()
			engine.notice.emit(1, "Cell block opened. Freed captives have joined the fight.", "info")
	while campaign.stage < _data.objectives.size() and campaign._named(engine, _data.objectives[campaign.stage]).is_empty():
		campaign.stage += 1
	if campaign.stage == _data.objectives.size():
		campaign._finish(engine, true, "Blackgate prison has fallen.")
		return
	if engine.tick >= _next_raid:
		var entry := _point(_data.reinforcements[campaign.stage])
		var target: Dictionary = campaign._named(engine, _data.objectives[campaign.stage])
		var squad: Array[int] = campaign._spawn_force(engine, 1, entry,
			{"rifleman": [5, 4, 3, 3][_difficulty], "breacher": 1, "triage_specialist": 1})
		campaign.troops_joined += squad.size()
		engine.issue_command(squad, "attack_move", target.pos)
		_next_raid = engine.tick + [40, 48, 54, 60][_difficulty] * engine.TICK_RATE

func _mark(campaign, result: Dictionary, unit: Dictionary, bonus: bool = false) -> void:
	if not unit.is_empty():
		result.markers.append(campaign._marker(unit.pos, unit.name, bonus))

func _mark_salvage(campaign, result: Dictionary, point: Vector2, aether: bool = false, major: bool = false) -> void:
	var label := "Aether cache" if aether else "Salvage site" if major else "Salvage scrap"
	var marker: Dictionary = campaign._marker(point, label, true, "cache")
	marker["pickup"] = "aether_cache" if aether else "crystal_cache"
	marker["pickup_only"] = not major
	result.markers.append(marker)

func objectives(engine, campaign) -> Dictionary:
	var result := {"primary": "", "note": "", "bonus": "", "bonus_done": 0, "bonus_total": 0,
		"extra": "", "extra_done": 0, "extra_total": 0, "markers": []}
	match campaign.mission_index:
		campaign.CONTRACT:
			result.primary = "Destroy the Directorate fortress" if _contract_bought else "Fund the contract (%d/%d Crystal)" % [engine.players[1].crystal, CONTRACT_PRICE]
			for index in _data.caches.size():
				if not _collected.has(index):
					var entry: Array = _data.caches[index]
					_mark_salvage(campaign, result, _point(entry), entry.size() > 3 and entry[3] == "aether")
			for index in _data.salvage_sites.size():
				if not _salvage_renew_at.has(index):
					_mark_salvage(campaign, result, _point(_data.salvage_sites[index]), false, true)
			if not _contract_bought:
				result.note = "Directorate stockpile %d/%d" % [_enemy_stock, CONTRACT_PRICE]
				for id in _data.yards:
					_mark(campaign, result, campaign._named(engine, id), true)
				var camp: Dictionary = campaign._named(engine, "mercenary_hub")
				if not camp.is_empty():
					result.markers.append(campaign._marker(camp.pos, "Mercenary camp"))
			_mark(campaign, result, campaign._named(engine, "rival_fortress"))
			result.bonus = "Recover Concord relics"
			result.bonus_total = _data.relics.size()
			for index in _data.relics.size():
				if _collected.has("relic_%d" % index):
					result.bonus_done += 1
				else:
					var marker: Dictionary = campaign._marker(_point(_data.relics[index]), "Concord relic", true)
					marker["pickup"] = "artifact"
					result.markers.append(marker)
		campaign.COVERT, campaign.BREAKOUT:
			var stage: int = mini(campaign.stage, _data.objectives.size() - 1)
			result.primary = _data.titles[stage]
			var agent: Dictionary = campaign._named(engine, AGENT_ID)
			if not agent.is_empty():
				result.note = "Keep the Shade Agent alive  •  Field strikes %d" % agent.campaign_strikes
			_mark(campaign, result, campaign._named(engine, _data.objectives[stage]))
			var goals: Array = _data.operatives if campaign.mission_index == campaign.COVERT else _data.cells.map(func(cell): return cell.id)
			result.bonus = "Eliminate rival operatives" if campaign.mission_index == campaign.COVERT else "Free cell blocks"
			result.bonus_total = goals.size()
			result.bonus_done = _collected.size()
			for id in goals:
				_mark(campaign, result, campaign._named(engine, id), true)
	return result

func telemetry(campaign) -> Dictionary:
	if campaign.mission_index == campaign.CONTRACT:
		var relics := _collected.keys().filter(func(key): return key is String and key.begins_with("relic_"))
		return {"concord_research": relics.size(), "contract_bought": _contract_bought, "rival_crystal": _enemy_stock}
	return {"stage_total": _data.objectives.size()}
