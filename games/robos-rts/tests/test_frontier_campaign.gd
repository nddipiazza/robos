extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var _sim: Node
var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_sim = root.get_node("SimEngine")
	for index in range(Campaign.REDSTONE, Campaign.SANCTUARY + 1):
		_check(_sim.start_campaign(index).ok, "Mission %d loads" % (index + 1))
		var first_crystal: int = _sim.players[1].crystal
		_sim.step_ticks(30 * _sim.TICK_RATE)
		_check(_sim.players[1].crystal > first_crystal, "Mission %d opening miners deliver crystal" % (index + 1))
		for unit in _sim.units.values():
			if unit.owner == 1 and unit.is_structure:
				_check(not _sim.terrain_grid.overlaps(unit.pos, unit.radius, false, true),
					"Mission %d starting structure %s fits the terrain" % [index + 1, unit.id])
		match index:
			Campaign.REDSTONE: _redstone()
			Campaign.SHRINE: _shrine()
			Campaign.SANCTUARY: _sanctuary()
		_check(_sim.campaign.status == "victory", "Mission %d has a reachable victory trigger" % (index + 1))
	_sanctuary_brutal_raids()
	_sanctuary_purifier_combat()
	print("Frontier campaign: ", "passed" if _failures.is_empty() else _failures)
	quit(int(not _failures.is_empty()))

func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)

func _redstone() -> void:
	var campaign = _sim.campaign
	var mission = campaign.frontier
	var low: Dictionary = _sim.spawn_unit("pioneer", 1, Vector2(98, 119))
	var hub: Dictionary = campaign._named(_sim, "map_312")
	var high_hp: float = hub.hp
	_sim.tick = mission._lava_at - 1
	_sim.step_ticks(1)
	_check(mission.lava_active and low.hp < low.max_hp and hub.hp == high_hp, "Lava damages exposed workers and spares high ground")
	# Wait for the tested opening surge to clear before sending the rescue scout.
	_sim.tick = mission._lava_at - 1
	_sim.step_ticks(1)
	var rescued: Dictionary = campaign._named(_sim, "map_1")
	var scouts: Array = _sim.units.values().filter(func(unit):
		return unit.owner == 1 and unit.unit_type == "ridge_scout")
	_check(not scouts.is_empty(), "Redstone starts with a controllable Ridge Scout")
	if not scouts.is_empty():
		scouts.sort_custom(func(a, b): return a.pos.distance_squared_to(rescued.pos) < b.pos.distance_squared_to(rescued.pos))
		_check(_sim.issue_command([scouts[0].tag], "move", rescued.pos).ok, "Scout accepts a move order toward the missing hub")
		for _second in 20:
			if rescued.owner == 1:
				break
			_sim.step_ticks(_sim.TICK_RATE)
	_check(rescued.owner == 1, "An ordinary move order rescues the miners at the hub's walkable edge")
	var hall: Dictionary = campaign._named(_sim, "map_19")
	_check(_sim.issue_command([hall.tag], "train_ridge_scout").ok, "Muster Hall can train Ridge Scouts")
	_sim.players[1].crystal = 8000
	campaign.step(_sim)

func _shrine() -> void:
	var campaign = _sim.campaign
	var mission = campaign.frontier
	var hall: Dictionary = campaign._named(_sim, "map_100")
	_check(_sim.production_attachment(hall).get("unit_type") == "research_module", "Shrine starts with a functional Research Module")
	var west_relic := Vector2(mission._relics[1][0], mission._relics[1][1])
	var scout_radius: float = _sim.get_node("/root/RTSData").get_unit_def("ridge_scout").radius
	var route: Array = _sim.compute_smooth_path(hall.pos + Vector2(0, -5), west_relic, scout_radius, true, 2.9)
	_check(not route.is_empty() and route.back().distance_to(west_relic) <= 3.0,
		"A Ridge Scout can reach the western relic from the starting Muster Hall")
	_check(_sim._has_clear_line_of_walk(Vector2(147, 122), Vector2(184, 122), 0.6),
		"The southern light bridge connects both banks")
	_sim.spawn_unit("rifleman", 1, mission._artifact)
	_sim._rebuild_spatial_grid()
	_sim.tick = ceili(float(_sim.tick) / 8.0) * 8
	campaign.step(_sim)
	_check(mission._guardians_awake and campaign._any_named_alive(_sim, mission.SHRINE_GUARDIANS), "Approaching the artifact wakes the shrine guardians")
	for id in mission.SHRINE_GUARDIANS:
		var guardian: Dictionary = campaign._named(_sim, id)
		if not guardian.is_empty():
			_sim._remove_destroyed_unit(guardian)
	campaign.step(_sim)

func _sanctuary() -> void:
	var campaign = _sim.campaign
	var mission = campaign.frontier
	var raid_tag: int = _sim.next_tag
	var first_raid: int = 130 * _sim.TICK_RATE
	_sim.tick = first_raid - 9
	_sim.step_ticks(8)
	_check(_sim.next_tag == raid_tag, "No opening raid spawns before 2:10")
	var combat := {"attacked_defenders": false, "contact": {}}
	var base: Vector2 = campaign._named(_sim, "map_14").pos
	var on_attack := func(attacker: Dictionary, target: Dictionary, _weapon: Dictionary, _hit_shields: bool):
		if attacker.tag in [raid_tag, raid_tag + 1] and target.owner == 1 and target.pos.distance_to(base) < 35.0:
			combat.attacked_defenders = true
			combat.contact[attacker.tag] = true
		if target.tag in [raid_tag, raid_tag + 1] and attacker.owner == 1 and target.pos.distance_to(base) < 45.0:
			combat.contact[target.tag] = true
	_sim.weapon_attack.connect(on_attack)
	_sim.step_ticks(1)
	_check(_raid_roster(raid_tag) == ["sunblade", "aegis_warden"], "Normal opening raid spawns one Sunblade and one Aegis Warden at 2:10")
	for _second in range(75):
		if combat.attacked_defenders and combat.contact.size() == 2:
			break
		_sim.step_ticks(_sim.TICK_RATE)
	_sim.weapon_attack.disconnect(on_attack)
	_check(combat.contact.size() == 2 and combat.attacked_defenders,
		"The whole opening raid crosses the western approach and engages the base defenders")
	var boss: Dictionary = campaign._named(_sim, "map_765")
	var hp: float = boss.hp
	_sim._apply_mutation_damage(boss, 100.0)
	_check(boss.hp == hp, "The Purifier is protected while shield links stand")
	for id in mission.SHIELD_LINKS:
		var link: Dictionary = campaign._named(_sim, id)
		_check(not link.is_empty(), "All three shield links are present")
		if not link.is_empty():
			_sim._remove_destroyed_unit(link)
	_sim.tick = ceili(float(_sim.tick) / 8.0) * 8
	campaign.step(_sim)
	_sim._apply_mutation_damage(boss, hp)
	campaign.step(_sim)
	_check(mission._purifier_exposed, "Destroying the links exposes the Purifier")

func _raid_roster(first_tag: int) -> Array:
	return _sim.units.values().filter(func(unit): return unit.tag >= first_tag and unit.owner == 2).map(func(unit): return unit.unit_type)

func _sanctuary_brutal_raids() -> void:
	_check(_sim.start_campaign(Campaign.SANCTUARY, "brutal").ok, "Sanctuary Skies loads on Brutal")
	var campaign = _sim.campaign
	var mission = campaign.frontier
	var first_tag: int = _sim.next_tag
	_sim.tick = 130 * _sim.TICK_RATE - 1
	_sim.step_ticks(1)
	_check(_raid_roster(first_tag) == ["sunblade", "sunblade"], "Brutal uses a different opening roster")
	var colony: Dictionary = campaign._named(_sim, mission.COLONIES[0])
	var purifier: Dictionary = campaign._named(_sim, "map_765")
	purifier.pos = colony.pos
	purifier.orders.clear()
	_sim.step_ticks(8)
	_sim.tick = mission._charge_at - 1
	_sim.step_ticks(1)
	_check(campaign._named(_sim, mission.COLONIES[0]).is_empty(), "The Purifier strike advances the raid schedule")
	var east_link: Dictionary = campaign._named(_sim, mission.SHIELD_LINKS[2])
	_sim._remove_destroyed_unit(east_link)
	_sim.tick += 50 * _sim.TICK_RATE - 1
	_sim.step_ticks(1)
	_check(_raid_roster(first_tag + 4) == ["skirmisher", "skirmisher", "spire_walker"], "Brutal launches the heavier raid after the first strike")
	var walker: Dictionary = _sim.units.get(first_tag + 6, {})
	_check(not walker.is_empty() and walker.pos.distance_to(mission.SANCTUARY_GATHER_POINTS[0]) < 10.0,
		"The eastern raid reroutes through the southern staging point when its launch site is destroyed")

func _sanctuary_purifier_combat() -> void:
	_check(_sim.start_campaign(Campaign.SANCTUARY).ok, "Sanctuary Skies loads for the Purifier combat test")
	var campaign = _sim.campaign
	var mission = campaign.frontier
	var boss: Dictionary = campaign._named(_sim, "map_765")
	var origin := Vector2(95, 190)
	boss.pos = origin
	var fighter: Dictionary = _sim.spawn_unit("kestrel_interceptor", 1, origin + Vector2(-7, 0))
	_sim._rebuild_spatial_grid()
	_sim._refresh_vision()
	_sim.tick = 75 * _sim.TICK_RATE - 1
	_check(_sim.issue_command([fighter.tag], "attack_target", boss.pos, boss.tag).ok, "Kestrel can engage the Purifier")
	_sim.step_ticks(_sim.TICK_RATE)
	_check(boss.pos.distance_to(origin) > 1.0 and fighter.hp <= fighter.max_hp - 60.0,
		"The shielded Purifier hits the Kestrel with a heavy volley while flying its colony route")
	_check(boss.hp == boss.max_hp, "Kestrel fire cannot damage the shielded Purifier")
	for index in range(2):
		_sim._remove_destroyed_unit(campaign._named(_sim, mission.SHIELD_LINKS[index]))
	_sim.step_ticks(8)
	_check(boss.get("campaign_shielded", false), "The last surviving link keeps the Purifier shielded")
	_sim._remove_destroyed_unit(campaign._named(_sim, mission.SHIELD_LINKS[2]))
	_sim.step_ticks(_sim.TICK_RATE)
	_check(boss.hp < boss.max_hp and not boss.get("campaign_shielded", false),
		"The Kestrel's next volley damages the Purifier after the final link falls")
