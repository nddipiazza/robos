extends SceneTree

# Small declared trigger fixtures. These deliberately arrange units and time;
# genuine paid-command playthroughs live under tests/e2e/play_* instead.
const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var sim: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	_landing()
	_broadcast()
	_laboratory()
	_charges()
	_specialist_weapons()
	_reviving()
	_platforms()
	_visibility()
	_difficulty_placements()
	_power_and_rescue()
	_victory_rules()
	_defeat_rules()
	print("Remaining campaign rules: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _start(index: int):
	sim.start_campaign(index, "normal")
	sim.paused = true
	return sim.campaign.remaining

func _unit(type: String, owner: int = 1) -> Dictionary:
	for unit in sim.units.values():
		if unit.unit_type == type and unit.owner == owner:
			return unit
	return {}

func _landing() -> void:
	var mission = _start(Campaign.LANDING)
	_check(mission.data.drops.size() == 10, "Ten source-timed landing parties are defined")
	mission._landing(sim, sim.campaign)
	_check(mission.phase == 1, "The first landing party arrives immediately")
	sim.tick = 166 * sim.TICK_RATE
	mission._landing(sim, sim.campaign)
	_check(mission.phase == 1, "The second pod does not arrive early")
	sim.tick = 167 * sim.TICK_RATE
	mission._landing(sim, sim.campaign)
	_check(mission.phase == 2, "The second pod arrives at 2:47")
	var squad: Dictionary = mission._landing_squads[-1]
	var pioneer := _unit("pioneer")
	pioneer.pos = squad.point + Vector2(2, 0)
	mission._landing(sim, sim.campaign)
	_check(squad.rescued and squad.tags.all(func(tag): return sim.units[tag].owner == 1), "Proximity transfers a whole landing party")
	_check(mission.research_brood == 0, "Landing rescues do not invent research rewards")

func _broadcast() -> void:
	var mission = _start(Campaign.BROADCAST)
	_check(not mission._arrivals.is_empty(), "The post-surprise base is staged")
	_check(mission.next_raid > 300 * sim.TICK_RATE, "Scripted attack waves respect the five-minute surprise phase")
	sim.tick = 300 * sim.TICK_RATE
	mission._broadcast(sim, sim.campaign)
	_check(mission.phase == 1 and mission._arrivals.all(func(tag): return not sim.units[tag].get("campaign_reserve", false)), "The surprise timer releases the base and workers")
	var prototype := _unit("campaign_goliath")
	var tower: Dictionary = sim.campaign._named(sim, mission.data.objectives[0])
	prototype.pos = tower.pos + Vector2(3, 0)
	for tick in 479:
		mission._broadcast(sim, sim.campaign)
	_check(not mission.completed.has(tower.id), "A broadcast requires a full uninterrupted minute of presence")
	mission._broadcast(sim, sim.campaign)
	_check(mission.completed.has(tower.id), "A held tower transmits successfully")
	var lab: Dictionary = sim.campaign._named(sim, "source_1081")
	prototype.pos = lab.pos + Vector2(3, 0)
	sim._remove_destroyed_unit(lab)
	sim._rebuild_spatial_grid()
	mission._broadcast(sim, sim.campaign)
	_check(mission.secret_found, "Destroyed science facility exposes recoverable secret documents")

func _laboratory() -> void:
	var mission = _start(Campaign.LABORATORY)
	var party: Array = sim.units.values().filter(func(unit): return unit.owner == 1)
	_check(party.size() == 8 and party.filter(func(unit): return unit.unit_type == "rifleman").size() == 5
		and party.filter(func(unit): return unit.unit_type == "triage_specialist").size() == 2,
		"The laboratory starts with Vale, five Riflemen and two Medics")
	_check(_unit("captain_vale").max_hp == 500, "Normal laboratory Vale has the source mission's 500 health")
	for id in mission.data.objectives:
		sim._remove_destroyed_unit(sim.campaign._named(sim, id))
	mission._laboratory(sim, sim.campaign)
	_check(mission.phase == 1 and sim.units.has(mission._revenant_tag), "Destroying the reactor starts the authored escape handoff and pursuit")
	var hero: Dictionary = sim.units[mission.heroes[0]]
	hero.pos = Vector2(mission.data.exit[0], mission.data.exit[1])
	mission._laboratory(sim, sim.campaign)
	_check(sim.campaign.status == "victory", "Reaching extraction completes the laboratory mission")

func _charges() -> void:
	var mission = _start(Campaign.TUNNELS)
	var charge: Dictionary = sim.campaign._named(sim, mission.data.objectives[0])
	var hero: Dictionary = sim.units[mission.heroes[0]]
	hero.pos = charge.pos + Vector2(3, 0)
	mission._charges(sim, sim.campaign)
	_check(mission.channel.has(charge.id), "A specialist arms the first seismic charge")
	_check(mission.channel.get(charge.id, 0) == 150 * sim.TICK_RATE, "The source holdout lasts two and a half game minutes")
	_check(mission.objectives(sim, sim.campaign).get("note", "").contains("2:30"), "An armed charge exposes its defense countdown")
	sim.tick = mission.channel[charge.id] - 1
	mission._charges(sim, sim.campaign)
	_check(mission.phase == 0, "A charge does not complete before its holdout ends")
	sim.tick += 1
	mission._charges(sim, sim.campaign)
	_check(mission.phase == 1 and hero.pos.distance_to(Vector2(mission.data.handoffs[0][0], mission.data.handoffs[0][1])) < 8, "A defended charge advances the team to the next authored chamber")

func _platforms() -> void:
	var mission = _start(Campaign.SKYBREAK)
	var id: String = mission.data.objectives[0]
	var tower: Dictionary = sim.campaign._named(sim, id)
	var point: Vector2 = tower.pos
	var shapes: Array = mission.data.platforms[id]
	_check(mission._inside_shapes(point, shapes), "Cooling tower lies on its measured platform")
	sim._remove_destroyed_unit(tower)
	mission._platforms(sim, sim.campaign)
	_check(mission.collapses.has(id) and not mission.completed.has(id), "Destroying a cooler starts an evacuation grace period")
	var infantry: Dictionary = sim.spawn_unit("rifleman", 1, point)
	var aircraft: Dictionary = sim.spawn_unit("night_harrier", 1, point)
	sim.tick = mission.collapses[id]
	mission._platforms(sim, sim.campaign)
	_check(not sim.units.has(infantry.tag) and sim.units.has(aircraft.tag), "Platform collapse kills stranded ground troops and spares aircraft")
	_check(sim.terrain_grid.overlaps(point, 0.5, false), "The collapsed platform becomes physically unwalkable")

func _specialist_weapons() -> void:
	_start(Campaign.TUNNELS)
	var rook := _unit("commander_rook")
	_check(rook.campaign_weapon.bonus.is_empty(), "Rook does not inherit the Breacher's armored damage bonus")
	var point: Vector2 = rook.pos + Vector2(5, 0)
	var direct: Dictionary = sim.spawn_unit("skitterling", 2, point)
	var nearby: Dictionary = sim.spawn_unit("skitterling", 2, point + Vector2(0, 1))
	sim._rebuild_spatial_grid()
	var before: float = nearby.hp
	sim._execute_weapon_hit(rook, direct)
	_check(nearby.hp < before, "Rook's rapid-fire weapon applies real area damage to nearby enemies")

func _reviving() -> void:
	var mission = _start(Campaign.TUNNELS)
	var hero: Dictionary = sim.units[mission.heroes[0]]
	var rescuer: Dictionary = sim.units[mission.heroes[1]]
	hero.hp = 0
	sim._remove_destroyed_unit(hero)
	_check(sim.units.has(hero.tag) and hero.get("campaign_incapacitated", false), "A specialist falls incapacitated instead of dying")
	rescuer.pos = hero.pos + Vector2(2, 0)
	sim._rebuild_spatial_grid()
	for tick in 80:
		mission._recover_specialists(sim, sim.campaign)
	_check(not hero.get("campaign_incapacitated", false) and hero.hp == hero.max_hp * 0.5, "A nearby survivor revives a fallen specialist")
	for tag in mission.heroes:
		var unit: Dictionary = sim.units[tag]
		unit.hp = 0
		sim._remove_destroyed_unit(unit)
	mission._recover_specialists(sim, sim.campaign)
	_check(sim.campaign.status == "defeat", "Four incapacitated specialists trigger defeat")

func _visibility() -> void:
	var mission = _start(Campaign.PROPHECY)
	_check(mission.data.vision_triggers.size() == 18, "The authored Blink vision triggers are present")
	var hero := _unit("seer_neral")
	var detector: Dictionary = sim.spawn_unit("spore_seer", 2, hero.pos + Vector2(5, 0))
	sim._rebuild_spatial_grid()
	_check(sim.detector_is_active(detector), "A live detector can reveal Neral")
	_check(is_equal_approx(detector.detection_radius, 19.25), "New campaign detectors use the measured map's scale")
	for other in sim.units.values():
		if other.owner == 2 and other.tag != detector.tag:
			other.detection_radius = 0.0
	detector.pos = hero.pos + Vector2(22, 0)
	_check(not sim._position_detected(2, hero.pos), "A detector cannot reveal a cloaked hero outside its measured radius")
	detector.pos = hero.pos + Vector2(18, 0)
	_check(sim._position_detected(2, hero.pos), "A detector reveals the hero inside its measured radius")
	detector.stasis_until = sim.tick + 12 * sim.TICK_RATE
	_check(not sim.detector_is_active(detector), "Prismatic Prison also suspends detection")
	var point := Vector2(10, 10)
	sim.vision.add_sweep(1, point, 5, sim.tick + sim.TICK_RATE, false)
	_check(not sim.vision.sweep_detects(1, point), "A scripted vision reveal does not grant cloak detection")

func _defeat_rules() -> void:
	for index in range(Campaign.CONTAINMENT, Campaign.FINALE + 1):
		_start(index)
		for unit in sim.units.values().duplicate():
			if unit.owner == 1:
				sim._remove_destroyed_unit(unit)
		sim.campaign.remaining.step(sim, sim.campaign)
		_check(sim.campaign.status == "defeat", "%s detects complete expedition loss" % Campaign.MISSIONS[index].title)
	var mission = _start(Campaign.LAST_STAND)
	sim.players[1].units_killed = 1500
	for unit in sim.units.values().duplicate():
		if unit.owner == 1:
			sim._remove_destroyed_unit(unit)
	mission.step(sim, sim.campaign)
	_check(sim.campaign.status == "victory", "The prophecy last stand wins after the kill quota and final overrun")

func _difficulty_placements() -> void:
	_start(Campaign.PROPHECY)
	_check(sim.campaign._named(sim, "source_1843").is_empty(), "Normal excludes the source's Hard-only Mutalisk placement")
	sim.campaign.remaining._collect(sim, sim.campaign)
	_check(sim.campaign.remaining.research_brood == 0, "Inactive defenders do not count as destroyed research objectives")
	var normal_enemies: int = sim.units.values().filter(func(unit): return unit.owner == 2).size()
	sim.start_campaign(Campaign.PROPHECY, "brutal")
	sim.paused = true
	_check(not sim.campaign._named(sim, "source_1843").is_empty(), "Brutal includes that source defender")
	_check(sim.units.values().filter(func(unit): return unit.owner == 2).size() > normal_enemies,
		"Difficulty changes the authored enemy count, in addition to scripted waves")

func _power_and_rescue() -> void:
	var mission = _start(Campaign.REVENANT)
	_check(mission.data.power_sites.size() == 2, "Both original abandoned research structures are present")
	mission._collect(sim, sim.campaign)
	_check(mission.research_concord == 0, "Approaching an unpowered sanctuary does not grant research")
	var site: Dictionary = sim.campaign._named(sim, mission.data.power_sites[0])
	sim.spawn_unit("resonator", 1, site.pos + Vector2(5, 0))
	mission._collect(sim, sim.campaign)
	_check(site.owner == 1 and mission.research_concord == 1, "Powering an abandoned structure rescues it and grants research")
	var gate := _unit("waystone")
	sim.players[1].crystal = 1000
	sim.players[1].aether = 1000
	sim.spawn_unit("resonator", 1, gate.pos + Vector2(4, 0))
	_check(sim.issue_command([gate.tag], "train_duskblade").ok, "The campaign Waystone can train its unlocked stealth fighters")
	var forge: Dictionary = sim.spawn_unit("prism_forge", 1, gate.pos + Vector2(0, 5))
	_check(sim.issue_command([forge.tag], "research_weapons").ok
		and sim.issue_command([forge.tag], "research_concord_shields").ok, "The campaign forge queues paid weapon and shield research")
	_check(forge.production_queue.size() == 2, "Both research jobs remain in the forge's queue")
	if forge.production_queue.size() == 2:
		forge.production_queue[0].progress = 1000.0
		sim.step_ticks(1)
		forge.production_queue[0].progress = 1000.0
		sim.step_ticks(1)
		var fighter := _unit("sunblade")
		_check(sim.unit_upgrade_level(fighter, "weapons") == 1 and sim.unit_upgrade_level(fighter, "shields") == 1,
			"Completed Concord campaign research affects weapon and shield armor calculations")
	mission = _start(Campaign.RIFT)
	_check(mission.data.sites.size() == 4, "All four measured prisoner sites survive terrain conversion")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr(message)

func _victory_rules() -> void:
	# These are explicit state-arranged rule fixtures, not playthrough victories.
	for index in range(Campaign.CONTAINMENT, Campaign.FINALE + 1):
		var mission = _start(index)
		if mission.kind in ["containment", "escort", "prisons", "cores", "firestorm", "fields"]:
			for id in mission.data.objectives:
				sim._remove_destroyed_unit(sim.campaign._named(sim, id))
			mission.step(sim, sim.campaign)
		elif mission.kind == "broadcast":
			sim.tick = 300 * sim.TICK_RATE
			mission._broadcast(sim, sim.campaign)
			var prototype := _unit("campaign_goliath")
			for id in mission.data.objectives:
				prototype.pos = sim.campaign._named(sim, id).pos
				for tick in 480:
					mission._broadcast(sim, sim.campaign)
		elif mission.kind == "laboratory":
			for id in mission.data.objectives:
				sim._remove_destroyed_unit(sim.campaign._named(sim, id))
			mission._laboratory(sim, sim.campaign)
			sim.units[mission.heroes[0]].pos = Vector2(mission.data.exit[0], mission.data.exit[1])
			mission._laboratory(sim, sim.campaign)
		elif mission.kind in ["shrines", "tendrils"]:
			var hero: Dictionary = sim.units[mission.heroes[0]]
			if mission.kind == "tendrils":
				hero.pos = Vector2(mission.data.defend[0], mission.data.defend[1])
				mission._memories(sim, sim.campaign)
			for id in mission.data.objectives:
				hero.pos = sim.campaign._named(sim, id).pos + Vector2(3, 0)
				for tick in 24:
					mission._memories(sim, sim.campaign)
			if mission.kind == "shrines":
				hero.pos = Vector2(mission.data.exit[0], mission.data.exit[1])
				mission._memories(sim, sim.campaign)
		elif mission.kind == "last_stand":
			sim.players[1].units_killed = 1500
			for unit in sim.units.values().duplicate():
				if unit.owner == 1:
					sim._remove_destroyed_unit(unit)
			mission.step(sim, sim.campaign)
		elif mission.kind == "landing":
			for id in mission.data.objectives:
				sim._remove_destroyed_unit(sim.campaign._named(sim, id))
			_unit("rifleman").pos = Vector2(mission.data.marshal[0], mission.data.marshal[1])
			mission._landing(sim, sim.campaign)
		elif mission.kind == "charges":
			var hero: Dictionary = sim.units[mission.heroes[0]]
			for phase in 2:
				var id: String = mission.data.objectives[phase]
				hero.pos = sim.campaign._named(sim, id).pos + Vector2(3, 0)
				mission._charges(sim, sim.campaign)
				sim.tick = mission.channel[id]
				mission._charges(sim, sim.campaign)
			mission._charges(sim, sim.campaign)
			sim._remove_destroyed_unit(sim.units[mission._matriarch_tag])
			hero.pos = sim.campaign._named(sim, mission.data.objectives[2]).pos
			mission._charges(sim, sim.campaign)
			mission._charges(sim, sim.campaign)
		elif mission.kind == "platforms":
			for id in mission.data.objectives:
				sim._remove_destroyed_unit(sim.campaign._named(sim, id))
			mission._platforms(sim, sim.campaign)
			sim.tick = 60 * sim.TICK_RATE
			mission._platforms(sim, sim.campaign)
		elif mission.kind == "artifact":
			sim.tick = 1800 * sim.TICK_RATE
			mission._artifact(sim, sim.campaign)
		_check(sim.campaign.status == "victory", "%s has a reachable objective victory transition" % Campaign.MISSIONS[index].title)
