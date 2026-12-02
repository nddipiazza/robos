extends RefCounted

# Mission scripts use simulation time. Every attacker uses normal combat and
# navigation, including scripted waves. No presentation clock changes the rules.
var data: Dictionary
var kind: String
var completed := {}
var collected := {}
var samples := {}
var channel := {}
var collapses := {}
var fallen_platforms := {}
var heroes: Array[int] = []
var next_raid := 0
var next_event := 0
var nova_ready := 0
var research_brood := 0
var research_concord := 0
var secret_found := false
var archive_saved := false
var phase := 0
var fire_x := 0.0
var _difficulty := 1
var _elapsed := 0.0
var _escort_pause := 0
var _revenant_tag := 0
var _matriarch_tag := 0
var _remaining_threat := "tunnels"
var _landing_squads: Array[Dictionary] = []
var _arrivals: Array = []
var _evacuation_started := false
var _charge_ready := 0
var _tower_progress := {}
var _old_kills := 0
var production_definitions := {}
var incapacitated := {}
var _medic_rest := 0.0
var _medic_energy := 0.0
var _medic_hp := 0.0
var _sky_boss_tag := 0
var _sky_boss_spawned := false
var roadwarden_contract = preload("res://scripts/engine/RTSEvacuation.gd").new()

func _init(engine, campaign, mission: Dictionary) -> void:
	data = mission
	kind = str(data.kind)
	_difficulty = campaign.DIFFICULTIES.find(campaign.difficulty)
	# Targets absent on this difficulty were never destroyed or rescued.
	# Remove them from optional tasks before the normal collection logic runs.
	for key in ["sites", "bonus_targets", "recruits", "power_sites"]:
		if data.has(key):
			data[key] = data[key].filter(func(id): return not campaign._named(engine, id).is_empty())
	for worker_type in ["pioneer", "mote"]:
		var worker_definition: Dictionary = engine.get_node("/root/RTSData").get_unit_def(worker_type).duplicate(true)
		for structure in campaign.roster.structures:
			var id: String = "build_" + structure
			if not engine.get_node("/root/RTSData").get_ability_def(id).is_empty() and id not in worker_definition.abilities:
				worker_definition.abilities.append(id)
		production_definitions[worker_type] = worker_definition
	for producer in ["workshop", "airframe_hangar"]:
		var definition: Dictionary = engine.get_node("/root/RTSData").get_unit_def(producer).duplicate(true)
		for unit_type in (["cinder_runner", "rail_skimmer", "warden_walker", "howitzer", "atlas_walker"] if producer == "workshop" else ["kestrel_interceptor", "rampart_transport", "night_harrier", "dreadnought"]):
			if campaign.allows_training(unit_type) and unit_type not in definition.trains:
				definition.trains.append(unit_type)
				definition.abilities.append("train_" + unit_type)
		production_definitions[producer] = definition
	if kind in ["prisons", "tendrils", "last_stand"]:
		for type in ["robotics_foundry", "star_assembly", "prism_forge"]:
			var definition: Dictionary = engine.get_node("/root/RTSData").get_unit_def(type).duplicate(true)
			definition["requires"] = ["resonator"] if type == "prism_forge" else ["waystone"]
			if type == "prism_forge":
				definition.abilities = ["research_weapons", "research_armor", "research_concord_shields"]
			production_definitions[type] = definition
		var producers := {"waystone": ["sunblade", "skirmisher", "aegis_warden", "storm_scribe", "duskblade"],
			"robotics_foundry": ["farsight_wisp", "lumen_carrier", "bastion_walker", "spire_walker"],
			"star_assembly": ["dawn_interceptor", "prism_ray", "fleet_carrier", "crownspire"]}
		for producer in producers:
			var definition: Dictionary = production_definitions.get(producer, engine.get_node("/root/RTSData").get_unit_def(producer)).duplicate(true)
			definition.trains = producers[producer]
			definition.abilities = ["rally"]
			for type in producers[producer]:
				definition.abilities.append("train_" + type)
				if type in ["duskblade", "storm_scribe", "fleet_carrier", "spire_walker"]:
					var troop: Dictionary = engine.get_node("/root/RTSData").get_unit_def(type).duplicate(true)
					troop["requires"] = [producer]
					production_definitions[type] = troop
			production_definitions[producer] = definition
	next_raid = 120 * engine.TICK_RATE
	next_event = 180 * engine.TICK_RATE
	for unit in engine.units.values():
		configure_unit(engine, unit)
		if unit.owner == 1 and unit.unit_type in ["captain_vale", "commander_rook", "engineer_holt", "doctor_aster", "seer_neral"]:
			heroes.append(unit.tag)
			unit["name"] = engine.get_node("/root/RTSData").get_unit_def(unit.unit_type).name
			unit["voice_profile"] = {"captain_vale": "captain_vale", "commander_rook": "shade_rook", "engineer_holt": "pioneer", "doctor_aster": "triage_specialist", "seer_neral": "duskblade"}[unit.unit_type]
			if unit.unit_type == "seer_neral":
				unit["cloaked"] = true
		if unit.id in data.get("recruits", []) or unit.id in data.get("power_sites", []):
			campaign._reserve(engine, unit)
		if unit.unit_type in ["memory_shrine", "ancient_tendril", "seismic_charge"]:
			unit["campaign_shielded"] = true
		if kind == "broadcast" and unit.unit_type == "broadcast_tower":
			unit.owner = 0
			unit["campaign_shielded"] = true
		if kind == "broadcast" and unit.id == "source_1081":
			data["documents"] = [unit.pos.x, unit.pos.y]
		if unit.unit_type == "research_module":
			var parent := _nearest(engine, unit.pos, 1, true, ["muster_hall"])
			if not parent.is_empty() and unit.pos.distance_to(parent.pos) < 9:
				unit.pos = parent.pos + engine.ATTACHMENT_PAD_OFFSET
				engine._link_production_attachment(parent, unit)
	match kind:
		"escort":
			_escort_pause = 90 * engine.TICK_RATE
			var prototype: Dictionary = engine.get_node("/root/RTSData").get_unit_def("campaign_goliath").duplicate(true)
			prototype.abilities = []
			production_definitions["campaign_goliath"] = prototype
			for unit in engine.units.values():
				if unit.unit_type == "campaign_goliath":
					unit["campaign_autonomous"] = true
		"broadcast":
			next_event = 300 * engine.TICK_RATE
			next_raid = 360 * engine.TICK_RATE
			for unit in engine.units.values():
				if unit.owner == 1 and unit.unit_type != "campaign_goliath":
					_arrivals.append(unit.tag)
					campaign._reserve(engine, unit)
				if unit.owner == 2:
					unit["hold_fire"] = true
		"laboratory", "charges", "shrines":
			next_raid = 0
			if kind == "laboratory":
				for tag in heroes:
					var hero: Dictionary = engine.units[tag]
					hero.max_hp = [500.0, 500.0, 350.0, 250.0][_difficulty]
					hero.hp = hero.max_hp
					hero["campaign_weapon"] = engine.get_node("/root/RTSData").get_unit_def(hero.unit_type).weapon.duplicate(true)
					hero.campaign_weapon.merge({"damage": 16.0, "period": 0.8608, "range": 10.5, "damage_point": 0.05}, true)
				for unit in engine.units.values():
					if unit.owner == 1 and unit.has("support"):
						unit.energy = unit.support.max_energy
			if kind == "charges":
				for tag in heroes:
					var hero: Dictionary = engine.units[tag]
					hero.max_hp = 150.0 if hero.unit_type == "doctor_aster" else 200.0
					hero.hp = hero.max_hp
					hero.radius = 0.875
					hero.speed = 3.9375
					hero.sight_range = 17.5
					if engine.get_node("/root/RTSData").get_unit_def(hero.unit_type).has("weapon"):
						hero["campaign_weapon"] = engine.get_node("/root/RTSData").get_unit_def(hero.unit_type).weapon.duplicate(true)
						var profiles := {"captain_vale": {"damage": 30.0, "period": 1.5},
							"commander_rook": {"damage": 5.0, "period": 0.2, "splash_radius": 2.1875},
							"engineer_holt": {"damage": 25.0, "period": 1.2}}
						hero.campaign_weapon.merge(profiles[hero.unit_type], true)
						hero.campaign_weapon.merge({"range": 10.5, "damage_point": 0.05, "backswing": 0.15,
							"bonus": {}, "damage_per_upgrade": 0}, true)
					if hero.unit_type == "doctor_aster":
						hero.support = hero.support.duplicate(true)
						hero.support.merge({"max_energy": 250.0, "hp_per_energy": 3.0}, true)
						_medic_energy = hero.energy
						_medic_hp = hero.hp
				for id in data.objectives:
					var charge: Dictionary = campaign._named(engine, id)
					charge.owner = 1
					campaign._reserve(engine, charge)
		"prisons":
			next_event = 90 * engine.TICK_RATE
		"tendrils":
			for unit in engine.units.values():
				if unit.owner == 1 and unit.unit_type != "seer_neral":
					if unit.is_structure or unit.is_worker:
						unit.owner = 0
					_arrivals.append(unit.tag)
					campaign._reserve(engine, unit)
		"last_stand":
			next_raid = 40 * engine.TICK_RATE
			_old_kills = engine.players[1].units_killed
		"cores":
			next_event = 330 * engine.TICK_RATE
			for unit in engine.units.values():
				if unit.owner == 1 and unit.unit_type == "airframe_hangar":
					_spawn_force(engine, campaign, 1, unit.pos + Vector2(5, 6), {"rampart_transport": 2, "rifleman": 6, "triage_specialist": 2})
		"firestorm":
			fire_x = 6.0 * float(data.horizontal_scale)
		"fields":
			# Source starts with capital ships but no workers; a rescue flight arrives.
			var hub := _nearest(engine, _point(data.defend), 1, true, ["colony_hub"])
			if not hub.is_empty():
				_spawn_force(engine, campaign, 1, hub.pos + Vector2(8, 6), {"pioneer": 6})
		"landing":
			next_event = 60 * engine.TICK_RATE
			var marshal: Dictionary = engine.spawn_unit("marshal_arden", 0, engine._clamp_to_walkable(_point(data.marshal), 1.0))
			campaign._reserve(engine, marshal)
		"artifact":
			_remaining_threat = str(campaign.run_profile.get("final_threat", "tunnels"))
			next_event = 210 * engine.TICK_RATE
			_charge_ready = 1800 * engine.TICK_RATE
			nova_ready = 0
			for unit in engine.units.values():
				if unit.unit_type == "field_bunker" and unit.owner == 1:
					for _i in 4:
						engine.spawn_unit("rifleman", 1, unit.pos)
					engine._load_transport(unit)
	_announce(engine, campaign, campaign.MISSIONS[campaign.mission_index].brief)
	engine._recompute_supplies()
	engine.nav_dirty = true

func _spawn_force(engine, campaign, owner: int, origin: Vector2, composition: Dictionary) -> Array:
	var tags: Array = campaign._spawn_force(engine, owner, origin, composition)
	for tag in tags:
		var unit: Dictionary = engine.units[tag]
		if unit.flight_height <= 0:
			unit.pos = engine._clamp_to_walkable(unit.pos, unit.radius)
			unit.prev_pos = unit.pos
	engine._rebuild_spatial_grid()
	return tags

func configure_unit(engine, unit: Dictionary) -> void:
	# Detector data uses the ladder's 2.5-world-unit conversion; these measured
	# campaign maps use 1.75. Keep detection circles aligned with the terrain.
	var definition: Dictionary = engine.get_node("/root/RTSData").get_unit_def(unit.unit_type)
	unit.detection_radius = float(definition.get("detection_radius", 0.0)) * float(data.horizontal_scale) / 2.5

func _point(pair: Array) -> Vector2:
	return Vector2(float(pair[0]), float(pair[1]))

func _announce(engine, campaign, text: String, point: Vector2 = Vector2.INF) -> void:
	var id := "campaign_%s_%d" % [kind, campaign.cue_history.size()]
	campaign.cue = {"id": id, "speaker": "Seer Neral" if kind in ["shrines", "prisons", "tendrils", "last_stand"] else "Captain Vale",
		"text": text, "start_tick": engine.tick, "end_tick": engine.tick + 7 * engine.TICK_RATE, "point": point}
	campaign.cue_history.append(id)
	engine.notice.emit(1, text, "info")

func _nearest(engine, point: Vector2, owner: int, structures: bool = false, types: Array = []) -> Dictionary:
	var best := {}
	var distance := INF
	for unit in engine.units.values():
		if unit.owner != owner or unit.hp <= 0 or (structures and not unit.is_structure) or (not types.is_empty() and unit.unit_type not in types):
			continue
		var d: float = point.distance_squared_to(unit.pos)
		if d < distance:
			distance = d
			best = unit
	return best

func _near(engine, point: Vector2, radius: float = 6.0, hero: bool = false) -> bool:
	for unit in engine.units.values():
		if unit.owner == 1 and not unit.is_structure and unit.hp > 0 and unit.get("in_transport", 0) == 0 \
				and (not hero or unit.tag in heroes) and unit.pos.distance_to(point) <= radius:
			return true
	return false

func _alive(engine, campaign, id: String) -> Dictionary:
	return campaign._named(engine, id)

func _objective_count() -> int:
	return completed.size()

func step(engine, campaign) -> void:
	_elapsed = float(engine.tick) / engine.TICK_RATE
	if kind == "charges":
		_recover_specialists(engine, campaign)
		if campaign.status != "playing":
			return
	if kind != "last_stand" and heroes.any(func(tag): return not engine.units.has(tag)):
		campaign._finish(engine, false, "A mission specialist was lost.")
		return
	var has_army: bool = engine.units.values().any(func(unit): return unit.owner == 1 and unit.hp > 0)
	var has_buildings: bool = engine.units.values().any(func(unit): return unit.owner == 1 and unit.is_structure and unit.hp > 0)
	if kind == "last_stand":
		if not has_army:
			var quota: int = [1500, 1500, 2000, 2500][_difficulty]
			campaign._finish(engine, engine.players[1].units_killed - _old_kills >= quota,
				"The last defenders have fallen. Their memories survive." if engine.players[1].units_killed - _old_kills >= quota else "The defense fell before the swarm was held long enough.")
			return
	elif not has_army or (kind not in ["laboratory", "charges", "shrines", "tendrils"] and not has_buildings):
		campaign._finish(engine, false, "The expedition was destroyed.")
		return
	_collect(engine, campaign)
	for unit in engine.units.values():
		if unit.owner != 2 or not unit.get("burrowed", false):
			continue
		for ally in engine.query_units_in_radius(unit.pos, 6):
			if ally.owner == 1 and engine.can_see_unit(2, ally):
				engine._set_burrowed(unit, false)
				break
	match kind:
		"containment": _containment(engine, campaign)
		"escort": _escort(engine, campaign)
		"broadcast": _broadcast(engine, campaign)
		"laboratory": _laboratory(engine, campaign)
		"shrines", "tendrils": _memories(engine, campaign)
		"prisons": _prisons(engine, campaign)
		"last_stand": _last_stand(engine, campaign)
		"cores": _cores(engine, campaign)
		"firestorm": _firestorm(engine, campaign)
		"fields": _fields(engine, campaign)
		"landing": _landing(engine, campaign)
		"charges": _charges(engine, campaign)
		"platforms": _platforms(engine, campaign)
		"artifact": _artifact(engine, campaign)
	if campaign.status == "playing" and next_raid > 0 and engine.tick >= next_raid:
		_raid(engine, campaign)

func _collect(engine, campaign) -> void:
	for id in data.get("power_sites", []):
		var site := _alive(engine, campaign, id)
		if not samples.has(id) and not site.is_empty() and engine.is_powered(1, site.pos):
			samples[id] = true
			research_concord += 1
			campaign._release_reserves(engine, [site.tag], 1)
			_announce(engine, campaign, "The abandoned sanctuary is powered. Its knowledge is ours.", site.pos)
	for index in data.get("bonus", []).size():
		var sample: Dictionary = data.bonus[index]
		if not samples.has(index) and campaign._pickup_near(engine, _point(sample.point), 3.0):
			samples[index] = true
			if sample.get("track", "concord") == "brood":
				research_brood += 1
			else:
				research_concord += 1
	for index in data.get("caches", []).size():
		var cache: Dictionary = data.caches[index]
		if not collected.has(index) and campaign._pickup_near(engine, _point(cache.point), 2.8):
			collected[index] = true
			engine.players[1]["aether" if cache.gas else "crystal"] += 100
	for id in data.get("bonus_targets", []):
		if not samples.has(id) and _alive(engine, campaign, id).is_empty():
			samples[id] = true
			if kind in ["shrines", "cores", "platforms", "laboratory"]:
				research_brood += 1
			else:
				research_concord += 1
	for id in data.get("recruits", []):
		var recruit := _alive(engine, campaign, id)
		if not recruit.is_empty() and recruit.owner == 0 and _near(engine, recruit.pos, 6):
			campaign._release_reserves(engine, [recruit.tag], 1)
			collected["recruit:" + id] = true
			engine.militia_recruited.emit(1)
	for id in data.get("sites", []):
		if samples.has(id):
			continue
		var unit := _alive(engine, campaign, id)
		if unit.is_empty():
			if kind == "broadcast":
				# Destruction exposes documents. They must be physically recovered.
				continue
			if kind in ["escort", "containment"]:
				samples[id] = true
				if kind == "containment":
					research_brood = mini(3, research_brood + 1)
			continue
		if kind == "fields" and _near(engine, unit.pos, 6):
			samples[id] = true
			campaign._release_reserves(engine, [unit.tag], 1)
			_spawn_force(engine, campaign, 1, unit.pos + Vector2(3, 2), {"duskblade": 3})
			research_concord += 1
		if kind == "tendrils" and _near(engine, unit.pos, 7, true):
			samples[id] = true
			campaign._release_reserves(engine, [unit.tag], 1)
			research_concord += 1

func _destroy_objectives(engine, campaign) -> void:
	for id in data.objectives:
		if not completed.has(id) and _alive(engine, campaign, id).is_empty():
			completed[id] = true
	if not data.objectives.is_empty() and completed.size() == data.objectives.size():
		campaign._finish(engine, true, "Operation complete.")

func _containment(engine, campaign) -> void:
	_destroy_objectives(engine, campaign)
	if engine.tick >= next_event:
		next_event = engine.tick + [240, 210, 180, 150][_difficulty] * engine.TICK_RATE
		var carriers: Array = engine.units.values().filter(func(unit): return unit.unit_type == "infection_carrier" and unit.owner == 2)
		var settlements: Array = engine.units.values().filter(func(unit): return unit.unit_type == "civilian_habitat" and unit.owner == 0)
		if not carriers.is_empty() and not settlements.is_empty():
			var habitat: Dictionary = settlements[0]
			var carrier: Dictionary = carriers[0]
			_announce(engine, campaign, "Infection carriers are advancing on another settlement. Stop them before the colony turns.", habitat.pos)
			channel[habitat.id] = {"ready": engine.tick + 90 * engine.TICK_RATE, "carrier": carrier.tag}
	for id in channel.keys():
		var progress: Dictionary = channel[id]
		if not engine.units.has(progress.carrier):
			channel.erase(id)
		elif engine.tick >= progress.ready:
			var target := _alive(engine, campaign, id)
			if not target.is_empty():
				campaign._release_reserves(engine, [target.tag], 2)
				target.name = "Infested Settlement"
				data.objectives.append(target.id)
				_spawn_force(engine, campaign, 2, target.pos + Vector2(4, 0), {"blighted_colonist": 8 + _difficulty * 3})
			channel.erase(id)

func _escort(engine, campaign) -> void:
	var goliath := _nearest(engine, Vector2.ZERO, 1, false, ["campaign_goliath"])
	if goliath.is_empty():
		campaign._finish(engine, false, "The Goliath prototype was destroyed.")
		return
	for id in data.objectives:
		if _alive(engine, campaign, id).is_empty() and not completed.has(id):
			completed[id] = true
			_escort_pause = engine.tick + 60 * engine.TICK_RATE
			_announce(engine, campaign, "Base cleared. Repair crews, patch the Goliath before we move on.")
	if completed.size() == data.objectives.size():
		campaign._finish(engine, true, "The prototype reached the broadcast district.")
	elif engine.tick >= _escort_pause and engine.tick % (2 * engine.TICK_RATE) == 0:
		for id in data.objectives:
			var target := _alive(engine, campaign, id)
			if not target.is_empty():
				engine.issue_command([goliath.tag], "attack", target.pos, 0, "", false, false, true)
				break

func _broadcast(engine, campaign) -> void:
	if phase == 0 and engine.tick >= next_event:
		phase = 1
		campaign._release_reserves(engine, _arrivals)
		for unit in engine.units.values():
			if unit.owner == 2:
				unit.hold_fire = false
		_announce(engine, campaign, "Surprise is over. Secure each broadcast tower and hold it while we transmit.")
	for id in data.objectives:
		if completed.has(id):
			continue
		var tower := _alive(engine, campaign, id)
		if tower.is_empty():
			campaign._finish(engine, false, "A broadcast tower was destroyed before transmission.")
			return
		if phase == 1 and _near(engine, tower.pos, 7):
			_tower_progress[id] = float(_tower_progress.get(id, 0)) + 0.125
			if _tower_progress[id] >= 60:
				completed[id] = true
				campaign._release_reserves(engine, [tower.tag], 1)
				_announce(engine, campaign, "Broadcast complete. The next district is listening.", tower.pos)
	for id in data.sites:
		if id == "source_1081" and _alive(engine, campaign, id).is_empty():
			var documents := _point(data.documents)
			if not secret_found and campaign._pickup_near(engine, documents, 6):
				secret_found = true
				_announce(engine, campaign, "Secret laboratory coordinates recovered. We can investigate from the bridge.")
	if completed.size() == data.objectives.size():
		campaign._finish(engine, true, "The Directorate's secrets are on every channel.")

func _laboratory(engine, campaign) -> void:
	if phase == 0:
		for id in data.objectives:
			if _alive(engine, campaign, id).is_empty():
				completed[id] = true
		if completed.size() == data.objectives.size():
			phase = 1
			_relocate_squad(engine, _point(data.escape_start))
			var exit := _point(data.exit)
			var hero: Dictionary = engine.units[heroes[0]]
			var beast: Dictionary = engine.spawn_unit("revenant", 2, hero.pos + Vector2(15, 10))
			beast["campaign_shielded"] = true
			_revenant_tag = beast.tag
			_announce(engine, campaign, "The experiment is loose. Get Vale to extraction. Do not stand and fight it.", exit)
	elif _near(engine, _point(data.exit), 7, true):
		campaign._finish(engine, true, "The team escaped with the laboratory evidence.")
	elif engine.units.has(_revenant_tag) and engine.tick % engine.TICK_RATE == 0:
		var beast: Dictionary = engine.units[_revenant_tag]
		var target := _nearest(engine, beast.pos, 1)
		if not target.is_empty():
			engine.issue_command([beast.tag], "attack", target.pos)

func _memories(engine, campaign) -> void:
	if engine.vision != null and engine.tick % 32 == 0:
		for trigger in data.get("vision_triggers", []):
			var entered := false
			for tag in heroes:
				if engine.units.has(tag) and _inside_shapes(engine.units[tag].pos, trigger.enter):
					entered = true
			if not entered:
				continue
			for shape in trigger.reveal:
				var center: Vector2
				var radius: float
				if shape.has("circle"):
					center = Vector2(shape.circle[0], shape.circle[1])
					radius = shape.circle[2]
				else:
					var r: Array = shape.rect
					center = Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5)
					radius = Vector2(r[2], r[3]).length() * 0.5
				engine.vision.add_sweep(1, center, radius, engine.tick + engine.TICK_RATE, false)
	for index in data.get("reinforcements", []).size():
		var key := "reinforcement_%d" % index
		var site: Dictionary = data.reinforcements[index]
		if not collected.has(key) and _near(engine, _point(site.point), site.radius, true):
			collected[key] = true
			_spawn_force(engine, campaign, 1, _point(site.point), {"skirmisher": 3 if _difficulty == 3 else 4})
			engine.militia_recruited.emit(1)
			_announce(engine, campaign, "Our surviving skirmishers are joining Neral.", _point(site.point))
	if kind == "tendrils" and phase == 0:
		if _near(engine, _point(data.defend), 10, true):
			campaign._release_reserves(engine, _arrivals, 1)
			phase = 1
			_announce(engine, campaign, "The old base is ours. Gather the surviving machines and read the tendrils.")
	for id in data.objectives:
		var shrine := _alive(engine, campaign, id)
		if not completed.has(id) and not shrine.is_empty() and _near(engine, shrine.pos, 6, true):
			channel[id] = float(channel.get(id, 0)) + 0.125
			if channel[id] >= 3:
				completed[id] = true
				_announce(engine, campaign, "Another memory recovered.", shrine.pos)
	if completed.size() == data.objectives.size():
		if kind == "tendrils":
			campaign._finish(engine, true, "The swarm's memory is complete.")
		elif _near(engine, _point(data.exit), 7, true):
			campaign._finish(engine, true, "Neral escaped with the prophecy.")
		elif not _evacuation_started:
			_evacuation_started = true
			_announce(engine, campaign, "The prophecy is complete. Reach the extraction beacon.", _point(data.exit))

func _prisons(engine, campaign) -> void:
	_destroy_objectives(engine, campaign)
	if campaign.status != "playing":
		return
	if _revenant_tag != 0 and not engine.units.has(_revenant_tag):
		_revenant_tag = 0
		next_event = engine.tick + 60 * engine.TICK_RATE
	if _revenant_tag == 0 and engine.tick >= next_event:
		var target := _nearest(engine, _point(data.defend), 1, true, ["heartstone"])
		var point: Vector2 = _point(data.defend) + Vector2(65, 0)
		var revenant: Dictionary = engine.spawn_unit("revenant", 2, point)
		_revenant_tag = revenant.tag
		if not target.is_empty():
			engine.issue_command([revenant.tag], "attack", target.pos)
		_announce(engine, campaign, "The revenant has returned. Free the keepers to break its resurrection.", revenant.pos)

func _last_stand(engine, campaign) -> void:
	var archive := _nearest(engine, Vector2.ZERO, 1, true, ["memory_archive"])
	if not archive_saved and engine.tick >= 1500 * engine.TICK_RATE and not archive.is_empty():
		archive_saved = true
		research_concord += 3
		_announce(engine, campaign, "The archive is sealed. Hold until there is nothing left to give.")
	var quota: int = [1500, 1500, 2000, 2500][_difficulty]
	if engine.players[1].units_killed - _old_kills >= quota and research_brood == 0:
		research_brood = 3
		_announce(engine, campaign, "The swarm has paid dearly. The final defense is all that remains.")
	# Reinforcements arrive at real milestones, then pressure keeps increasing.
	if engine.tick >= next_event:
		phase += 1
		next_event = engine.tick + 300 * engine.TICK_RATE
		if phase <= 4:
			_spawn_force(engine, campaign, 1, _point(data.defend), {"crownspire": 1, "skirmisher": 6})
			_announce(engine, campaign, "Another Concord squadron has joined the last defense.")

func _cores(engine, campaign) -> void:
	for index in data.get("rescue_sites", []).size():
		var key := "crew_%d" % index
		var site: Dictionary = data.rescue_sites[index]
		if not samples.has(key) and _near(engine, _point(site.point), 7):
			samples[key] = true
			for type in site.units:
				engine.spawn_unit(type, 1, engine._clamp_to_walkable(_point(site.point), 0.7))
			engine.militia_recruited.emit(1)
	_destroy_objectives(engine, campaign)
	if campaign.status != "playing":
		return
	var target := {}
	for id in data.objectives:
		if not completed.has(id):
			target = _alive(engine, campaign, id)
			break
	if target.is_empty():
		return
	if _matriarch_tag == 0 and engine.tick >= next_event:
		var matriarch: Dictionary = engine.spawn_unit("brood_matriarch", 2, _point(data.get("matriarch_start", [100, 200])))
		matriarch["campaign_shielded"] = true
		_matriarch_tag = matriarch.tag
		_announce(engine, campaign, "The Matriarch has reached the archive district. Erase the remaining data cores.", target.pos)
	if engine.units.has(_matriarch_tag):
		var matriarch: Dictionary = engine.units[_matriarch_tag]
		if matriarch.pos.distance_to(target.pos) < 6:
			campaign._finish(engine, false, "The Brood Matriarch recovered the data before we could erase it.")
		elif engine.tick % engine.TICK_RATE == 0:
			engine.issue_command([matriarch.tag], "move", target.pos)

func _firestorm(engine, campaign) -> void:
	# Original Normal wall speed is 0.075 source units/game second.
	fire_x = (6.0 + _elapsed * [0.06, 0.075, 0.085, 0.105][_difficulty]) * float(data.horizontal_scale)
	for unit in engine.units.values().duplicate():
		if unit.pos.x < fire_x:
			engine._apply_mutation_damage(unit, unit.max_hp * 0.125)
	_destroy_objectives(engine, campaign)

func _fields(engine, campaign) -> void:
	if engine.tick % engine.TICK_RATE == 0:
		var generators: Array = engine.units.values().filter(func(unit): return unit.unit_type == "distortion_generator" and unit.hp > 0)
		for unit in engine.units.values().duplicate():
			if unit.owner != 1:
				continue
			if generators.any(func(generator): return unit.pos.distance_to(generator.pos) < 18 * float(data.horizontal_scale)):
				engine._apply_mutation_damage(unit, 10.0)
	_destroy_objectives(engine, campaign)

func _landing(engine, campaign) -> void:
	while phase < data.drops.size() and engine.tick >= int(data.drops[phase].at) * engine.TICK_RATE:
		var drop: Dictionary = data.drops[phase]
		var point := _point(drop.point)
		var tags: Array = _spawn_force(engine, campaign, 0, point, drop.units)
		for tag in tags:
			campaign._reserve(engine, engine.units[tag])
		_landing_squads.append({"point": point, "tags": tags, "expires": engine.tick + 120 * engine.TICK_RATE, "rescued": false})
		phase += 1
		_announce(engine, campaign, "A landing party is stranded. Reach their beacon before the Brood overruns them.", point)
	for squad in _landing_squads:
		if squad.rescued:
			continue
		if _near(engine, squad.point, 7):
			squad.rescued = true
			campaign._release_reserves(engine, squad.tags, 1)
			engine.militia_recruited.emit(1)
		elif engine.tick >= squad.expires:
			for tag in squad.tags:
				if engine.units.has(tag):
					var victim: Dictionary = engine.units[tag]
					victim.erase("campaign_shielded")
					engine._apply_mutation_damage(victim, victim.max_hp)
	for id in data.objectives:
		if _alive(engine, campaign, id).is_empty():
			completed[id] = true
	if completed.size() == data.objectives.size() and _near(engine, _point(data.marshal), 10):
		campaign._finish(engine, true, "Marshal Arden is safe and the siege tunnels are destroyed.")

func _charges(engine, campaign) -> void:
	if phase >= data.objectives.size():
		campaign._finish(engine, true, "The tunnel network is destroyed. The surface assault can begin.")
		return
	var id: String = data.objectives[phase]
	var charge := _alive(engine, campaign, id)
	if phase == 2 and _matriarch_tag == 0:
		var boss: Dictionary = engine.spawn_unit("brood_matriarch", 2, _point(data.boss))
		boss.max_hp = [2500.0, 3000.0, 3500.0, 4000.0][_difficulty]
		boss.hp = boss.max_hp
		_matriarch_tag = boss.tag
		_announce(engine, campaign, "The tunnel Matriarch is guarding the final charge. Bring her down.", boss.pos)
	if phase == 2 and engine.units.has(_matriarch_tag):
		return
	if charge.is_empty():
		campaign._finish(engine, false, "A seismic charge was destroyed before detonation.")
		return
	if phase == 2:
		if _near(engine, charge.pos, 7, true):
			completed[id] = true
			phase = 3
		return
	if not channel.has(id) and _near(engine, charge.pos, 7, true):
		channel[id] = engine.tick + 150 * engine.TICK_RATE
		charge.erase("campaign_shielded")
		_announce(engine, campaign, "Charge armed. Protect it until the timer completes.", charge.pos)
	if channel.has(id):
		if engine.tick % (20 * engine.TICK_RATE) == 0:
			var origin: Vector2 = charge.pos + Vector2(15, -10)
			for spoke in 12:
				var candidate: Vector2 = charge.pos + Vector2.from_angle(float(spoke) * TAU / 12.0) * 18
				if engine._is_point_blocked_by_static(candidate, 1.0):
					continue
				var route: Array = engine.compute_smooth_path(candidate, charge.pos, 1.0, false, 6.0)
				if not route.is_empty() and route.back().distance_to(charge.pos) < 7:
					origin = candidate
					break
			var tags: Array = _spawn_force(engine, campaign, 2, origin, {"skitterling": 5 + _difficulty, "blight_hurler": 1})
			engine.issue_command(tags, "attack", charge.pos, charge.tag)
		if engine.tick >= channel[id]:
			completed[id] = true
			charge["campaign_shielded"] = true
			phase += 1
			for hero_tag in heroes:
				if engine.units.has(hero_tag):
					var hero: Dictionary = engine.units[hero_tag]
					hero.hp = hero.max_hp
					hero.erase("campaign_incapacitated")
					hero.erase("campaign_shielded")
					hero.erase("campaign_scripted")
			incapacitated.clear()
			_announce(engine, campaign, "Charge secured. Move to the next chamber.")
			if phase <= data.handoffs.size():
				_relocate_squad(engine, _point(data.handoffs[phase - 1]))

func incapacitate(engine, unit: Dictionary) -> bool:
	if kind != "charges" or unit.tag not in heroes or incapacitated.has(unit.tag):
		return false
	unit.hp = 1.0
	unit.vel = Vector2.ZERO
	unit.orders.clear()
	unit.path.clear()
	unit["campaign_incapacitated"] = true
	unit["campaign_shielded"] = true
	unit["campaign_scripted"] = true
	incapacitated[unit.tag] = 0.0
	engine.notice.emit(1, unit.name + " is down. Bring a surviving ally nearby to revive them.", "warn")
	return true

func _recover_specialists(engine, campaign) -> void:
	if incapacitated.size() == heroes.size():
		campaign._finish(engine, false, "All four specialists are incapacitated.")
		return
	for tag in incapacitated.keys():
		var hero: Dictionary = engine.units.get(tag, {})
		if hero.is_empty():
			continue
		var rescuers: Array = engine.query_units_in_radius(hero.pos, 7.0 * float(data.horizontal_scale)).filter(func(unit):
			return unit.owner == 1 and not unit.is_structure and not unit.get("campaign_incapacitated", false) and unit.hp > 0)
		if rescuers.is_empty():
			continue
		incapacitated[tag] += 0.125
		if incapacitated[tag] >= 10:
			hero.hp = hero.max_hp * 0.5
			hero.erase("campaign_incapacitated")
			hero.erase("campaign_shielded")
			hero.erase("campaign_scripted")
			incapacitated.erase(tag)
			engine.militia_recruited.emit(1)
	# Aster's source counterpart rapidly recovers health and energy after resting.
	for tag in heroes:
		var hero: Dictionary = engine.units.get(tag, {})
		if hero.get("unit_type", "") != "doctor_aster" or incapacitated.has(tag):
			continue
		if hero.energy < _medic_energy - 0.01 or hero.hp < _medic_hp - 0.01:
			_medic_rest = 0.0
		else:
			_medic_rest += 0.125
		if _medic_rest >= 5:
			hero.energy = minf(hero.support.max_energy, hero.energy + 6.25)
			hero.hp = minf(hero.max_hp, hero.hp + 6.25)
		_medic_energy = hero.energy
		_medic_hp = hero.hp

func _relocate_squad(engine, landing: Vector2) -> void:
	var index := 0
	for unit in engine.units.values():
		if unit.owner != 1 or unit.is_structure:
			continue
		var old: Vector2 = unit.pos
		var position: Vector2 = engine._clamp_to_walkable(landing + Vector2(index % 3, index / 3) * 1.8, unit.radius)
		unit.pos = position
		unit.prev_pos = position
		unit.orders.clear()
		unit.path.clear()
		unit.has_home_pos = false
		engine.unit_phased.emit(old, position, unit.tag)
		index += 1
	engine._rebuild_spatial_grid()
	engine._refresh_vision()

func _platforms(engine, campaign) -> void:
	for id in data.objectives:
		if not collapses.has(id) and not completed.has(id) and _alive(engine, campaign, id).is_empty():
			# Last measured tower coordinates remain available after its destruction.
			collapses[id] = engine.tick + 60 * engine.TICK_RATE
			_announce(engine, campaign, "Cooling tower destroyed. Evacuate the platform within sixty seconds.")
		if collapses.has(id) and engine.tick >= collapses[id] and not completed.has(id):
			var shapes: Array = data.platforms[id]
			for unit in engine.units.values().duplicate():
				if unit.flight_height <= 0 and _inside_shapes(unit.pos, shapes):
					unit.erase("campaign_shielded")
					engine._apply_mutation_damage(unit, 100000.0)
			engine.terrain_grid.collapse_platform(shapes)
			engine.nav_dirty = true
			engine.terrain_changed.emit()
			completed[id] = true
	if completed.size() >= 2 and not _sky_boss_spawned:
		_sky_boss_spawned = true
		var boss: Dictionary = engine.spawn_unit("sky_devourer", 2, _point(data.sky_boss))
		boss.max_hp = [1500.0, 2500.0, 3000.0, 4000.0][_difficulty]
		boss.hp = boss.max_hp
		_sky_boss_tag = boss.tag
		engine.issue_command([boss.tag], "attack", _point(data.sky_guard))
		_announce(engine, campaign, "A Brood sky devourer is approaching. Destroy it if you can spare the fleet.", boss.pos)
	if _sky_boss_tag != 0 and not engine.units.has(_sky_boss_tag):
		samples["sky_devourer"] = true
	if completed.size() == data.objectives.size():
		campaign._finish(engine, true, "The Brood's sky platforms are destroyed.")

func _inside_shapes(point: Vector2, shapes: Array) -> bool:
	for shape in shapes:
		if shape.has("rect"):
			var r: Array = shape.rect
			if Rect2(r[0], r[1], r[2], r[3]).has_point(point):
				return true
		elif shape.has("circle"):
			var c: Array = shape.circle
			if point.distance_to(Vector2(c[0], c[1])) <= c[2]:
				return true
	return false

func _artifact(engine, campaign) -> void:
	var artifact := _nearest(engine, Vector2.ZERO, 1, true, ["charged_relic"])
	if artifact.is_empty():
		campaign._finish(engine, false, "The relic was destroyed before charging.")
		return
	if engine.tick >= _charge_ready:
		campaign._finish(engine, true, "The relic is fully charged. The long campaign is won.")
		return
	if engine.tick >= next_event:
		next_event = engine.tick + [300, 270, 240, 210][_difficulty] * engine.TICK_RATE
		phase += 1
		var origin: Vector2 = artifact.pos + Vector2(-80, -35)
		var matriarch: Dictionary = engine.spawn_unit("brood_matriarch", 2, origin)
		matriarch.max_hp = [600.0, 1000.0, 1250.0, 1500.0][_difficulty]
		matriarch.hp = matriarch.max_hp
		engine.issue_command([matriarch.tag], "attack", artifact.pos)
		_announce(engine, campaign, "The Matriarch is advancing on the relic. Focus the defense.", matriarch.pos)
		if _remaining_threat == "tunnels":
			var mouth: Vector2 = engine._clamp_to_walkable(artifact.pos + Vector2(-35, 12).rotated(phase * 0.7), 2.5)
			engine.spawn_unit("brood_tunnel_worm", 2, mouth)
			var tags: Array = _spawn_force(engine, campaign, 2, mouth, {"skitterling": 12, "blight_hurler": 4})
			engine.issue_command(tags, "attack", artifact.pos)
		else:
			var tags: Array = _spawn_force(engine, campaign, 2, origin, {"needlewing": 5 + _difficulty, "brood_siege_flyer": 1})
			engine.issue_command(tags, "attack", artifact.pos)

func cast_nova(engine, unit: Dictionary) -> bool:
	if kind != "artifact" or unit.unit_type != "charged_relic" or engine.tick < nova_ready:
		return false
	nova_ready = engine.tick + 210 * engine.TICK_RATE
	unit["relic_nova_ready"] = nova_ready
	for enemy in engine.units.values().duplicate():
		if enemy.owner == 2 and enemy.pos.distance_to(unit.pos) < 100:
			engine._apply_mutation_damage(enemy, 500.0 if enemy.unit_type == "brood_matriarch" else 10000.0)
	engine.projectile_fired.emit(unit.pos, unit.pos, "Relic Nova", true, 1)
	engine.ability_triggered.emit(unit, "relic_nova", unit.pos)
	return true

func cast_hero(engine, unit: Dictionary, ability: String, point: Vector2, target: Dictionary) -> bool:
	var allowed := {"commander_shot": "captain_vale", "commander_grenade": "commander_rook", "engineer_turret": "engineer_holt", "seer_prison": "seer_neral"}
	if allowed.get(ability, "") != unit.unit_type or engine.tick < int(unit.get(ability + "_ready", 0)):
		return false
	if ability in ["commander_shot", "seer_prison"]:
		if target.is_empty() or target.owner <= 1 or not engine.can_see_unit(1, target):
			return false
		point = target.pos
	if not point.is_finite() or not engine.can_see_position(1, point) or point.distance_to(unit.pos) > (10.0 if ability == "engineer_turret" else 18.0):
		return false
	match ability:
		"commander_shot":
			if kind == "charges":
				var end: Vector2 = unit.pos + unit.pos.direction_to(point) * 18
				for enemy in engine.query_units_in_radius(unit.pos, 21).duplicate():
					if enemy.owner > 1 and enemy.pos.distance_to(Geometry2D.get_closest_point_to_segment(enemy.pos, unit.pos, end)) < 2.2 + enemy.radius:
						engine._apply_damage_to_target(unit, enemy, 300.0, {}, 1.0, true)
			else:
				engine._apply_damage_to_target(unit, target, 200.0, {}, 1.0, true)
		"seer_prison": target["stasis_until"] = engine.tick + 12 * engine.TICK_RATE
		"commander_grenade":
			for enemy in engine.query_units_in_radius(point, 4.5).duplicate():
				if enemy.owner > 1:
					engine._apply_damage_to_target(unit, enemy, 100.0, {}, 1.0, true)
			engine.projectile_fired.emit(unit.pos, point, "Concussion Grenade", true, 1)
		"engineer_turret":
			if engine._is_point_blocked_by_static(point, 1.5):
				return false
			var turret: Dictionary = engine.spawn_unit("bastion_turret", 1, point)
			turret["expires_tick"] = engine.tick + 45 * engine.TICK_RATE
	var definition: Dictionary = engine.get_node("/root/RTSData").get_ability_def(ability)
	unit[ability + "_ready"] = engine.tick + int(definition.cooldown_seconds) * engine.TICK_RATE
	engine.ability_triggered.emit(unit, ability, point)
	return true

func _raid(engine, campaign) -> void:
	var origin := {}
	var structures: Array = engine.units.values().filter(func(unit): return unit.owner == 2 and unit.is_structure)
	if not structures.is_empty():
		origin = structures[campaign.waves_sent % structures.size()]
	var origin_point: Vector2
	if origin.is_empty():
		var entries: Array = data.get("raid_origins", [])
		if entries.is_empty():
			return
		origin_point = _point(entries[campaign.waves_sent % entries.size()])
	else:
		origin_point = origin.pos + Vector2(6, 0)
	origin_point = engine._clamp_to_walkable(origin_point, 1.0)
	var target := _nearest(engine, _point(data.defend), 1, true)
	if kind == "artifact":
		target = _nearest(engine, Vector2.ZERO, 1, true, ["charged_relic"])
	if target.is_empty():
		return
	var wave := {"skitterling": 5 + _difficulty * 2 + mini(15, campaign.waves_sent), "blight_hurler": 1 + _difficulty}
	if engine.players[2].faction == "humans":
		wave = {"rifleman": 4 + _difficulty * 2, "breacher": 1 + _difficulty}
	elif engine.players[2].faction == "aliens":
		wave = {"sunblade": 3 + _difficulty, "skirmisher": 2 + _difficulty}
	if kind == "last_stand":
		wave = {"skitterling": 12 + mini(30, campaign.waves_sent), "blight_hurler": 3 + _difficulty, "spore_seer": 1}
		if _elapsed > 1500:
			wave["carapace_bulwark"] = 2 + int((_elapsed - 1500) / 120)
	var tags: Array = _spawn_force(engine, campaign, 2, origin_point, wave)
	engine.issue_command(tags, "attack", target.pos)
	campaign.waves_sent += 1
	campaign.last_wave_size = tags.size()
	next_raid = engine.tick + ([40, 35, 30, 25][_difficulty] if kind == "last_stand" else [110, 95, 80, 65][_difficulty]) * engine.TICK_RATE

func objectives(engine, campaign) -> Dictionary:
	var markers: Array[Dictionary] = []
	var done := completed.size()
	var total: int = data.objectives.size()
	var primary: String = {
		"containment": "Destroy the infestation centers", "escort": "Escort the Goliath through the Directorate bases",
		"broadcast": "Capture and transmit from three towers", "laboratory": "Destroy the experiment core" if phase == 0 else "Escape to the extraction ship",
		"shrines": "Read the three shrines" if done < total else "Reach the extraction beacon",
		"prisons": "Free the three imprisoned keepers", "tendrils": "Read the four tendril memories",
		"last_stand": "Make the last stand", "cores": "Destroy the three data cores", "firestorm": "Recover the relic ahead of the firestorm",
		"fields": "Destroy the relic vault", "landing": "Rescue Marshal Arden and destroy the Brood bases",
		"charges": "Arm and protect three seismic charges", "platforms": "Destroy four cooling towers and evacuate",
		"artifact": "Protect the relic until fully charged",
	}[kind]
	if total > 1:
		primary += "  %d/%d" % [done, total]
	var note := "Keep the specialists alive" if not heroes.is_empty() else ""
	if kind == "broadcast" and phase == 0:
		note = "Surprise assault  %d:%02d" % [maxi(0, 300 - int(_elapsed)) / 60, maxi(0, 300 - int(_elapsed)) % 60]
	if kind == "last_stand":
		primary = "Defeat enemy forces  %d/%d" % [engine.players[1].units_killed - _old_kills, [1500, 1500, 2000, 2500][_difficulty]]
		note = "Protect the archive  %d:%02d" % [maxi(0, 1500 - int(_elapsed)) / 60, maxi(0, 1500 - int(_elapsed)) % 60]
	if kind == "artifact":
		primary += "  %.1f%%" % minf(100, _elapsed / 18.0)
		note = "Remaining threat: " + _remaining_threat
	if kind == "charges" and phase < 2 and channel.has(data.objectives[phase]):
		var seconds := maxi(0, ceili(float(channel[data.objectives[phase]] - engine.tick) / engine.TICK_RATE))
		note = "Protect charge %d  %d:%02d" % [phase + 1, seconds / 60, seconds % 60]
	if kind == "landing":
		markers.append(campaign._marker(_point(data.marshal), "Rescue Marshal Arden"))
	for id in data.objectives:
		var unit := _alive(engine, campaign, id)
		if not completed.has(id) and not unit.is_empty():
			markers.append(campaign._marker(unit.pos, unit.name))
	if kind in ["laboratory", "shrines"] and (phase > 0 or done == total):
		markers.append(campaign._marker(_point(data.exit), "Extraction"))
	for index in data.bonus.size():
		if not samples.has(index):
			markers.append(campaign._marker(_point(data.bonus[index].point), "Research sample", true,
				"brood_sample" if data.bonus[index].get("track", "concord") == "brood" else "artifact"))
	for index in data.get("caches", []).size():
		if not collected.has(index):
			var cache: Dictionary = data.caches[index]
			markers.append(campaign._marker(_point(cache.point), "Aether cache" if cache.gas else "Crystal cache", true,
				"aether_cache" if cache.gas else "crystal_cache"))
	for id in data.get("power_sites", []) + data.get("bonus_targets", []):
		var optional := _alive(engine, campaign, id)
		if not samples.has(id) and not optional.is_empty():
			markers.append(campaign._marker(optional.pos, "Power abandoned sanctuary" if id in data.get("power_sites", []) else optional.name, true))
	for id in data.sites:
		var optional := _alive(engine, campaign, id)
		if not samples.has(id) and not optional.is_empty():
			markers.append(campaign._marker(optional.pos, optional.name, true))
	for squad in _landing_squads:
		if not squad.rescued and engine.tick < squad.expires:
			markers.append(campaign._marker(squad.point, "Rescue landing party", true))
	for tag in incapacitated:
		if engine.units.has(tag):
			markers.append(campaign._marker(engine.units[tag].pos, "Revive " + engine.units[tag].name))
	if _sky_boss_tag != 0 and engine.units.has(_sky_boss_tag):
		markers.append(campaign._marker(engine.units[_sky_boss_tag].pos, "Destroy the sky devourer", true))
	if kind == "broadcast" and not secret_found and _alive(engine, campaign, "source_1081").is_empty():
		markers.append(campaign._marker(_point(data.documents), "Recover secret documents", true, "artifact"))
	var bonus_done := 0
	var bonus_total: int = data.bonus.size() + data.sites.size() + data.get("bonus_targets", []).size() + data.get("power_sites", []).size()
	for key in samples:
		if str(key) != "sky_devourer":
			bonus_done += 1
	if kind == "broadcast":
		bonus_done = int(secret_found)
		bonus_total = 1
	elif kind == "landing":
		bonus_done = _landing_squads.filter(func(squad): return squad.rescued).size()
		bonus_total = data.drops.size()
	elif kind == "last_stand":
		bonus_done = int(archive_saved)
		bonus_total = 1
	elif kind == "platforms":
		bonus_done = int(samples.has("sky_devourer"))
		bonus_total = 1
	elif kind in ["charges", "cores"]:
		bonus_total += data.recruits.size()
		for key in collected:
			if str(key).begins_with("recruit:"):
				bonus_done += 1
	return {"primary": primary, "note": note, "markers": markers, "bonus": str(preload("res://scripts/engine/RTSRemainingCampaignData.gd").INTEL[campaign.mission_index - 14]).trim_prefix("Optional: "),
		"bonus_done": bonus_done, "bonus_total": bonus_total, "extra": "", "extra_done": 0, "extra_total": 0}

func telemetry() -> Dictionary:
	return {"brood_research": research_brood, "concord_research": research_concord, "secret_found": secret_found,
		"mission_kind": kind, "objectives_completed": completed.keys(), "fire_front_x": fire_x,
		"artifact_charge": minf(100, _elapsed / 18.0) if kind == "artifact" else 0.0,
		"nova_ready_tick": nova_ready, "archive_preserved": archive_saved, "remaining_threat": _remaining_threat}
