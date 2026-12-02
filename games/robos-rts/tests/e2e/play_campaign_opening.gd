extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const WHITE_RIDGE_RALLY := Vector2(88, 105)
const WHITE_RIDGE_HALLS := [Vector2(111, 131), Vector2(112, 119), Vector2(101, 146),
	Vector2(116, 123), Vector2(80, 131), Vector2(81, 121)]
const WHITE_RIDGE_SILOS := [Vector2(112, 118), Vector2(113, 127), Vector2(105, 144),
	Vector2(114, 140), Vector2(96, 145), Vector2(80, 133), Vector2(79, 141)]
const DAWN_HUB := Vector2(124, 120)
const DAWN_FRONT := Vector2(104, 114)
const DAWN_SILOS := [Vector2(116, 141), Vector2(113, 145), Vector2(107, 147),
	Vector2(120, 150), Vector2(127, 151), Vector2(135, 151), Vector2(144, 150), Vector2(150, 144),
	Vector2(154, 137), Vector2(153, 129), Vector2(154, 121), Vector2(151, 113)]
const DAWN_TURRETS := [Vector2(99, 113), Vector2(102, 138), Vector2(117, 121), Vector2(121, 112.5),
	Vector2(130, 126), Vector2(130, 114), Vector2(118, 134.5), Vector2(97, 106),
	Vector2(105, 124), Vector2(106, 102), Vector2(149, 109), Vector2(144, 140),
	Vector2(128, 137), Vector2(107, 119), Vector2(146, 106), Vector2(116, 146)]
const DAWN_HALLS := [Vector2(139, 139), Vector2(135, 100), Vector2(112, 140), Vector2(131, 130)]

var sim: Node
var title: Control
var events: Array[Dictionary] = []
var started_at: int
var artifact_expedition: Array = []

func _initialize() -> void:
	call_deferred("_play")

func _play() -> void:
	started_at = Time.get_ticks_msec()
	sim = root.get_node("SimEngine")
	sim.startup_complete = true
	var previous := OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH")
	var fixture := "user://campaign-opening-e2e-%d.cfg" % OS.get_process_id()
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", fixture)
	var passed := _campaign()
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var report := FileAccess.open(args[0], FileAccess.WRITE)
		if report:
			report.store_string(JSON.stringify({
				"passed": passed, "wall_seconds": (Time.get_ticks_msec() - started_at) / 1000.0,
				"events": events,
			}, "  "))
	DirAccess.remove_absolute(fixture)
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", previous)
	print("Campaign opening: ", "passed" if passed else "failed")
	quit(0 if passed else 1)

func _campaign() -> bool:
	_visit_staging(false)
	if not _deploy(Campaign.ASSAULT):
		return false
	for stage in Campaign.CHECKPOINTS.size():
		_order(_army(), "attack_move", Campaign.CHECKPOINTS[stage].point)
		for second in 75:
			_advance(1)
			if sim.campaign.stage > stage or sim.campaign.status != "playing":
				break
		if sim.campaign.stage <= stage:
			break
	if not _victory():
		return false
	_visit_staging(true)
	if not _deploy(Campaign.RECOVERY):
		return false
	_play_white_ridge()
	if not _victory():
		return false
	_visit_staging(true)
	if not _deploy(Campaign.DEFENSE):
		return false
	_play_hold_for_dawn()
	if not _victory():
		return false
	_visit_staging(true)
	if not _choose_refit("armory", "rifle_shields", "50000 credits"):
		return false
	if not _choose_refit("armory", "field_kits", "45000 credits"):
		return false
	if Campaign.profile().concord >= 2 and not _choose_refit("lab", "concord_infantry", "2 Concord research required"):
		return false
	if not _deploy(Campaign.EVACUATION):
		return false
	var data := root.get_node("RTSData")
	var medics := _owned("triage_specialist")
	var medic_bonus: float = 0.0 if medics.is_empty() else medics.front().max_hp - data.get_unit_def("triage_specialist").max_hp
	var progress := Campaign.profile()
	_log("verified refits", {"completed": progress.completed, "upgrades": progress.upgrades,
		"credits_left": progress.credits, "concord": progress.concord, "starting_medic_bonus_hp": medic_bonus})
	return progress.completed.size() == 3 and medic_bonus == 20.0 and "rifle_shields" in sim.campaign.run_profile.upgrades

func _visit_staging(returning: bool) -> void:
	sim.campaign_staging_requested = returning
	title = load("res://scenes/RTSStart.tscn").instantiate()
	root.add_child(title)
	# Exercise the campaign menu and paid deployment without loading the rendered battlefield.
	sim.scenario_loaded.disconnect(title._on_scenario_loaded)
	if not returning:
		title._open_campaign()
		title._enter_staging()

func _deploy(index: int) -> bool:
	title._show_campaign_room("bridge")
	if index not in title._campaign_missions(false):
		_log("locked", {"expected": Campaign.MISSIONS[index].title})
		return false
	title._select_operation(index, false)
	title._deploy_selected()
	title.free()
	title = null
	var launched: bool = sim.campaign != null and sim.campaign.mission_index == index
	if launched:
		sim.paused = true
		_log("deployment", {"difficulty": sim.campaign.difficulty})
	return launched

func _victory() -> bool:
	var state: Dictionary = sim.campaign.snapshot(sim, 1)
	_log("result", {"status": state.status, "reason": state.reason, "stage": state.stage,
		"bonus": state.bonus_done, "caches": state.caches_claimed, "roster": _army().size(),
		"waves": state.waves_sent, "concord": state.get("concord_research", 0)})
	return state.status == "victory" and Campaign.MISSIONS[sim.campaign.mission_index].id in Campaign.completed_missions()

func _play_white_ridge() -> void:
	var hall := _named("recovery_hall")
	_order([hall], "rally", WHITE_RIDGE_RALLY)
	_order([hall], "train_rifleman")
	_build("muster_hall", WHITE_RIDGE_HALLS)
	var scouts := _army().slice(0, 4)
	_order(_army().slice(4), "attack_move", WHITE_RIDGE_RALLY)
	for index in 2:
		_order(scouts, "attack_move", Campaign.CACHE_SITES[index].point)
		_advance([12, 8][index])
	_order([hall], "attach_research_module")
	_order(scouts, "attack_move", WHITE_RIDGE_RALLY)
	var expedition: Array = []
	var camp := _named("camp_hall")
	var waypoints := [Vector2(58, 84), Vector2(42, 94), Vector2(33, 91), Vector2(32, 74), Vector2(32, 60), Vector2(37, 45)]
	var waypoint := 0
	var attack_started := false
	for elapsed in range(20, 660, 2):
		if sim.campaign.status != "playing":
			return
		var army := _army()
		var home := army.filter(func(u): return u.tag not in expedition)
		var away := army.filter(func(u): return u.tag in expedition)
		if sim.campaign.camp_rescued:
			for unit in home.duplicate():
				if unit.pos.distance_to(Campaign.CAMP_BEACON) < 24.0:
					expedition.append(unit.tag)
					home.erase(unit)
					away.append(unit)
		if elapsed % 8 == 4:
			var threat := _visible_threat(WHITE_RIDGE_RALLY, 37.0)
			_order(home, "attack_move", WHITE_RIDGE_RALLY if threat.is_empty() else threat.pos)
			_repair_home(_named("recovery_hub"))
		_white_ridge_macro(camp)
		if not attack_started and army.size() >= 20 and elapsed >= 235:
			attack_started = true
			_log("expedition", {"size": army.size()})
		if attack_started and home.size() >= 10:
			home.sort_custom(func(a, b): return a.pos.distance_squared_to(waypoints[0]) < b.pos.distance_squared_to(waypoints[0]))
			for unit in home.slice(0, home.size() - 7):
				expedition.append(unit.tag)
				away.append(unit)
		if attack_started and elapsed % 6 == 4:
			army = away
			if sim.campaign.stage == 1:
				_order(army, "move", Campaign.DIG_SITE)
			elif waypoint < waypoints.size():
				var point: Vector2 = waypoints[waypoint]
				if army.any(func(u): return u.pos.distance_to(point) < 9.0):
					waypoint += 1
				else:
					_order(army, "attack_move", point)
			else:
				for id in ["dig_hall", "dig_workshop", "dig_hub"]:
					var target := _named(id)
					if not target.is_empty():
						var seen: bool = sim.can_see_unit(1, target)
						_order(army, "attack_target" if seen else "attack_move", target.pos, target.tag if seen else 0)
						break
		if elapsed % 30 == 26:
			_log("army", {"size": army.size(), "at_base": home.size(), "expedition": away.size(),
				"crystal": sim.players[1].crystal, "aether": sim.players[1].aether,
				"supply": sim.players[1].supply_used, "cap": sim.players[1].supply_cap, "waypoint": waypoint,
				"halls": _owned("muster_hall").map(func(u): return [u.build_progress, u.production_queue.size()])})
		_advance(2)

func _white_ridge_macro(camp: Dictionary) -> void:
	var player: Dictionary = sim.players[1]
	var workers := _owned("pioneer")
	var from_hub := _named("recovery_hub")
	if (_owned("muster_hall").size() < 3 and player.crystal >= 200 and not workers.any(func(u):
			return u.orders.any(func(o): return o.type == "build" and o.structure_type == "muster_hall"))):
		var options := WHITE_RIDGE_HALLS.duplicate()
		for y in range(108, 141, 3):
			for x in range(78, 122, 3):
				options.append(Vector2(x, y))
		_build("muster_hall", options)
	if workers.size() < 16 and not from_hub.is_empty() and from_hub.production_queue.is_empty() and player.crystal >= 150:
		_order([from_hub], "train_pioneer")
	if player.supply_cap - player.supply_used <= 7 and not _owned("silo").any(func(u): return u.build_progress < 1.0):
		_build("silo", WHITE_RIDGE_SILOS)
	var tap := _owned("aether_tap")
	if tap.is_empty() and player.crystal >= 100 and _army().size() >= 10:
		_build("aether_tap", [Vector2(93, 111)])
	elif not tap.is_empty() and tap.front().build_progress == 1.0 and player.aether < 200:
		_order(workers, "fill_gas", tap.front().pos, tap.front().tag)
	var medics := _owned("triage_specialist").size()
	for producer in _owned("muster_hall"):
		if producer.build_progress < 1.0:
			continue
		_order([producer], "rally", Campaign.CAMP_BEACON if producer.tag == camp.get("tag", 0) else WHITE_RIDGE_RALLY)
		if producer.production_queue.size() >= 1:
			continue
		if (medics * 5 < _army().size() and player.aether >= 25
				and _order([producer], "train_triage_specialist")):
			continue
		_order([producer], "train_rifleman")

func _play_hold_for_dawn() -> void:
	var hub := _named("evac_hub")
	var research_started := {}
	_build("aether_tap", [Vector2(130, 104)])
	for elapsed in range(0, 1300, 4):
		if sim.campaign.status != "playing":
			return
		var workers := _owned("pioneer")
		var rifles := _owned("rifleman").filter(func(u): return not u.has("embarked_in"))
		var medics := _owned("triage_specialist")
		var bank: Dictionary = sim.players[1]
		if workers.size() < 18 and hub.production_queue.is_empty():
			_order([hub], "train_pioneer")
		var tap := _owned("aether_tap")
		if not tap.is_empty() and tap.front().build_progress >= 1.0:
			_order(workers, "fill_gas", tap.front().pos, tap.front().tag)
		if bank.supply_cap - bank.supply_used < 9 and not _construction_pending("silo"):
			_build("silo", DAWN_SILOS)
		if elapsed >= 70 and _owned("muster_hall").size() < 4 and bank.crystal >= 260 and not _construction_pending("muster_hall"):
			_build("muster_hall", DAWN_HALLS)
		if (_owned("sentry_turret").size() < (5 if elapsed < 320 else 10) and bank.crystal >= 155
				and not _construction_pending("sentry_turret")):
			_build("sentry_turret", DAWN_TURRETS)
		var halls := _owned("muster_hall").filter(func(u): return u.build_progress >= 1.0)
		if not halls.is_empty() and not halls.any(func(u): return u.get("attachment_tag", 0) != 0):
			_order([halls.front()], "attach_research_module")
		for hall in halls:
			if elapsed % 20 == 0:
				_order([hall], "rally", DAWN_FRONT)
			if hall.production_queue.is_empty():
				if medics.size() < maxi(4, rifles.size() / 8) and _order([hall], "train_triage_specialist"):
					continue
				_order([hall], "train_rifleman")
		for upgrade in ["weapons", "armor"]:
			if not research_started.has(upgrade) and _order(_owned("field_armory"), "research_" + upgrade):
				research_started[upgrade] = true
		if elapsed % 8 == 0:
			_dawn_defend(rifles, medics, workers)
		if elapsed >= 112 and elapsed % 8 == 0:
			_dawn_artifacts(rifles, medics)
		if elapsed % 120 == 0:
			_log("holdout", {"wave": sim.campaign.waves_sent, "hub_hp": hub.hp, "rifles": rifles.size(),
				"medics": medics.size(), "workers": workers.size(), "turrets": _owned("sentry_turret").size(),
				"artifacts": sim.campaign.artifacts.filter(func(a): return a.collected).size()})
		_advance(4)

func _construction_pending(type: String) -> bool:
	return _owned("pioneer").any(func(u):
		return u.orders.any(func(o): return o.type == "build" and o.structure_type == type))

func _dawn_defend(rifles: Array, medics: Array, workers: Array) -> void:
	var line := rifles.filter(func(u): return u.tag not in artifact_expedition)
	for bunker in _owned("field_bunker"):
		var en_route := line.filter(func(u): return u.orders.any(func(o): return o.type == "enter_bunker"))
		var space: int = maxi(0, 4 - bunker.get("passengers", []).size() - en_route.filter(func(u):
			return u.orders.front().get("target_tag") == bunker.tag).size())
		line = line.filter(func(u): return u not in en_route)
		if space > 0:
			line.sort_custom(func(a, b): return a.pos.distance_squared_to(bunker.pos) < b.pos.distance_squared_to(bunker.pos))
			if _order(line.slice(0, space), "enter_bunker", bunker.pos, bunker.tag):
				line = line.slice(space)
		if bunker.max_hp - bunker.hp > 35.0:
			var repairers := workers.filter(func(u):
				return not u.orders.any(func(o): return o.type in ["build", "repair"]))
			repairers.sort_custom(func(a, b): return a.pos.distance_squared_to(bunker.pos) < b.pos.distance_squared_to(bunker.pos))
			_order(repairers.slice(0, 2), "repair", bunker.pos, bunker.tag)
	var threat := _visible_threat(DAWN_FRONT, 32.0)
	_order(line + medics.filter(func(u): return u.tag not in artifact_expedition),
		"attack_move", DAWN_FRONT if threat.is_empty() else threat.pos)
	_repair_home(_named("evac_hub"))

func _dawn_artifacts(rifles: Array, medics: Array) -> void:
	for artifact in sim.campaign.artifacts:
		if artifact.collected:
			continue
		var expedition := _army().filter(func(u): return u.tag in artifact_expedition)
		if expedition.size() < 8 and rifles.size() >= 20:
			expedition = rifles.filter(func(u):
				return not u.orders.any(func(o): return o.type == "enter_bunker")).slice(0, 14) + medics.slice(0, 2)
			artifact_expedition = expedition.map(func(u): return u.tag)
		if expedition.size() >= 8:
			_order(expedition, "attack_move", artifact.point)
		return
	artifact_expedition.clear()

func _choose_refit(room: String, id: String, cost: String) -> bool:
	title._show_campaign_room(room)
	title._inspect_upgrade(id, cost)
	title._confirm_upgrade(id, cost)
	title._leave_confirmation.confirmed.emit()
	var progress := Campaign.profile()
	if id not in progress.upgrades:
		_log("refit unavailable", {"id": id, "reason": Campaign.upgrade_lock_reason(id, progress)})
		return false
	_log("purchased", {"id": id, "credits_left": progress.credits})
	return true

func _visible_threat(point: Vector2, radius: float) -> Dictionary:
	var enemies: Array = sim.units.values().filter(func(u):
		return u.owner == 2 and u.pos.distance_to(point) < radius and sim.can_see_unit(1, u))
	enemies.sort_custom(func(a, b): return a.pos.distance_squared_to(point) < b.pos.distance_squared_to(point))
	return enemies.front() if not enemies.is_empty() else {}

func _repair_home(hub: Dictionary) -> void:
	if hub.is_empty() or hub.max_hp - hub.hp <= 100.0:
		return
	var workers := _owned("pioneer").filter(func(u):
		return u.pos.distance_to(hub.pos) < 15.0 and not u.orders.any(func(o): return o.type in ["build", "repair"]))
	_order(workers.slice(0, 2), "repair", hub.pos, hub.tag)

func _build(type: String, sites: Array) -> bool:
	for point in sites:
		if not sim.can_place_structure(type, point):
			continue
		var workers := _owned("pioneer").filter(func(u): return not u.orders.any(func(o): return o.type == "build"))
		workers.sort_custom(func(a, b): return a.pos.distance_squared_to(point) < b.pos.distance_squared_to(point))
		if not workers.is_empty() and _order([workers.front()], "build_" + type, point):
			return true
	return false

func _named(id: String) -> Dictionary:
	return sim.campaign._named(sim, id)

func _owned(type: String) -> Array:
	return sim.units.values().filter(func(u): return u.owner == 1 and u.unit_type == type and not u.get("campaign_scripted", false))

func _army() -> Array:
	return sim.units.values().filter(sim.campaign._is_ground_squad)

func _order(units: Array, command: String, position := Vector2.ZERO, target := 0) -> bool:
	var tags := units.filter(func(u): return not u.is_empty() and u.owner == 1 and sim.units.has(u.tag)).map(func(u): return u.tag)
	return not tags.is_empty() and sim.issue_command(tags, command, position, target).ok

func _advance(seconds: int) -> void:
	sim.step_ticks(seconds * sim.TICK_RATE)

func _log(event: String, details: Dictionary = {}) -> void:
	var entry := details.merged({"event": event, "mission": sim.campaign.mission_index + 1,
		"game_seconds": sim.sim_time, "wall_seconds": (Time.get_ticks_msec() - started_at) / 1000.0})
	events.append(entry)
	print(JSON.stringify(entry))
