extends RefCounted

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const Playtest = preload("res://tests/e2e/CampaignPlaytest.gd")
const NORTH := Vector2(104, 112)
const EAST := Vector2(133, 122)
const WEST := Vector2(86, 141)
const BUNKERS := [Vector2(104, 108), Vector2(138, 118), Vector2(87, 141)]
const HALLS := [Vector2(107, 125), Vector2(94, 143), Vector2(122, 141)]
const SILOS := [Vector2(96, 119), Vector2(115, 113), Vector2(117, 105), Vector2(104, 137),
	Vector2(94, 145), Vector2(91, 145), Vector2(100, 145), Vector2(124, 137), Vector2(124, 144),
	Vector2(120, 139), Vector2(107, 121), Vector2(112, 123), Vector2(111, 119), Vector2(93, 138)]
# Public map coordinates for a road-by-road sweep. Targets are acquired from sight.
const SWEEP := [
	Vector2(153, 121), Vector2(178, 117), Vector2(188, 135), Vector2(185, 158),
	Vector2(170, 178), Vector2(159, 195), Vector2(171, 221), Vector2(183, 239),
	Vector2(147, 240), Vector2(113, 239), Vector2(82, 232), Vector2(55, 226),
	Vector2(38, 204), Vector2(48, 182), Vector2(70, 163), Vector2(60, 143),
	Vector2(50, 118), Vector2(39, 87), Vector2(63, 72), Vector2(84, 63),
	Vector2(107, 60), Vector2(131, 59), Vector2(155, 52), Vector2(181, 56),
	Vector2(174, 79), Vector2(156, 91), Vector2(128, 84), Vector2(104, 84),
]
var sim: Node
var play: Playtest
var _phase := ""
var _assigned := {}
var _sweep_index := 0
var _advance := Vector2.INF
var _advanced_at := 0
var _target := 0
var _target_hp := 0.0
var _retry_after := {}
var _night_contacts := {}
var _nights_defended := 0
var _report_path := ""

func _init(engine: Node, battle: Node) -> void:
	sim = engine
	play = Playtest.new(sim, battle)
	sim.weapon_attack.connect(_watch_defense)

func step(second: int) -> void:
	var view: Dictionary = sim.campaign.snapshot(sim, 1)
	var phase := "night" if view.quarantine_night else "day"
	var own := play.units()
	var army := own.filter(func(unit): return not unit.is_worker and not unit.is_structure and not unit.has("embarked_in"))
	if _phase != phase:
		_change_phase(phase, view)
	if second % 4 == 0:
		_macro(own, second)
		if _nights_defended == 0 or _phase == "night" or view.quarantine_phase_in <= 36:
			_defend(own, army)
		else:
			_sweep(army, second)
	if second % 60 == 0:
		play.mark("progress", {"cleared": view.infestation_cleared, "supply": sim.players[1].supply_used, "army": army.size()})

func finish() -> void:
	sim.weapon_attack.disconnect(_watch_defense)

func _change_phase(phase: String, view: Dictionary) -> void:
	if _phase == "night":
		_nights_defended += 1
	_phase = phase
	_assigned.clear()
	_retry_after.clear()
	_advance = Vector2.INF
	_target = 0
	play.mark("phase", {"phase": phase, "cycle": view.quarantine_cycle, "cleared": view.infestation_cleared,
		"action": "Hold the settlement chokes" if phase == "night" or _nights_defended == 0 else "Sweep for infested buildings"})

func _watch_defense(attacker: Dictionary, target: Dictionary, _weapon: Dictionary, _shield: bool) -> void:
	if _phase != "night" or attacker.owner != 1 or target.owner != 2:
		return
	for lane in [NORTH, EAST, WEST]:
		if target.pos.distance_to(lane) <= 23.0:
			var key := "%d,%d" % [lane.x, lane.y]
			_night_contacts[key] = int(_night_contacts.get(key, 0)) + 1
			return

func _defend(own: Array, army: Array) -> void:
	var posts := [NORTH, EAST, WEST] if sim.campaign.snapshot(sim, 1).quarantine_cycle >= 3 else [NORTH, EAST]
	for unit in army:
		if not unit.orders.is_empty() and unit.orders.front().type == "enter_bunker":
			continue
		if not _assigned.has(unit.tag):
			var slot := _assigned.size() % posts.size()
			_assigned[unit.tag] = slot
			play.click([unit], posts[slot], false)
		var point: Vector2 = posts[_assigned[unit.tag]]
		if unit.pos.distance_to(point) < 7.0 and (unit.orders.is_empty() or unit.orders.front().type != "hold_position"):
			play.command([unit], "hold_position")
		elif unit.pos.distance_to(point) >= 7.0 and unit.orders.is_empty():
			play.click([unit], point, false)
	for bunker in own.filter(func(unit): return unit.unit_type == "field_bunker" and unit.build_progress >= 1.0):
		var infantry := army.filter(func(unit):
			return unit.unit_type == "rifleman" and unit.pos.distance_to(bunker.pos) < 9.0 and sim.can_enter_bunker(unit, bunker))
		if not infantry.is_empty():
			play.command([infantry.front()], "enter_bunker", bunker.pos, bunker.tag)

func _sweep(army: Array, second: int) -> void:
	if army.size() < 5:
		return
	var center := Vector2.ZERO
	for unit in army:
		center += unit.pos / army.size()
	var active := army.filter(func(unit): return not unit.orders.is_empty()).size()
	var fresh_order := _advance.is_finite() and second - _advanced_at < 15 and active > army.size() / 3
	if fresh_order:
		return
	var targets := play.visible_enemies().filter(func(unit): return unit.id.begins_with("infected_"))
	if _target != 0 and second - _advanced_at >= 24:
		for enemy in targets:
			if enemy.tag != _target:
				continue
			if enemy.hp < _target_hp:
				_target_hp = enemy.hp
				_advanced_at = second
				return
			_retry_after[_target] = second + 60
			play.mark("target_unreached", {"target": _target, "point": [_advance.x, _advance.y]})
			break
		_target = 0
	targets = targets.filter(func(unit): return second >= _retry_after.get(unit.tag, 0))
	targets.sort_custom(func(a, b): return a.pos.distance_squared_to(center) < b.pos.distance_squared_to(center))
	if not targets.is_empty() and targets[0].pos.distance_to(center) < 39.0:
		var enemy: Dictionary = targets.front()
		if _target != enemy.tag or second - _advanced_at >= 24:
			_target = enemy.tag
			_target_hp = enemy.hp
			_advance = enemy.pos
			_advanced_at = second
			play.click(army, _advance, true)
		return
	if _advance.is_finite() and active > army.size() / 3 and second - _advanced_at < 30 and center.distance_to(_advance) > 14:
		return
	_advance = SWEEP[_sweep_index % SWEEP.size()]
	_sweep_index += 1
	_advanced_at = second
	_target = 0
	play.click(army, _advance, true)

func _macro(own: Array, second: int) -> void:
	var workers := own.filter(func(unit): return unit.is_worker)
	var hubs := own.filter(func(unit): return unit.unit_type == "colony_hub" and unit.build_progress >= 1.0)
	if hubs.is_empty():
		return
	var stats: Dictionary = sim.players[1]
	var hub: Dictionary = hubs.front()
	var taps := own.filter(func(unit): return unit.unit_type == "aether_tap" and unit.build_progress >= 1.0)
	if not taps.is_empty() and second % 12 == 0:
		play.command(workers.filter(func(worker): return worker.orders.all(func(order): return order.type != "build")),
			"fill_gas", taps.front().pos, taps.front().tag)
	for worker in workers:
		if worker.orders.is_empty():
			sim.issue_SmartHarvest(worker.tag)
	var halls := own.filter(func(unit): return unit.unit_type == "muster_hall")
	var bunkers := own.filter(func(unit): return unit.unit_type == "field_bunker")
	if workers.any(func(worker): return (not worker.orders.is_empty() and worker.orders.front().type == "build"
		and worker.orders.front().get("structure_tag", 0) == 0)):
		return
	if bunkers.size() < (3 if second > 700 else 2) and _build(workers, "field_bunker", BUNKERS):
		return
	if stats.supply_cap - stats.supply_used < 11 and _build(workers, "silo", SILOS):
		return
	if halls.size() < 5 and second > 60 and stats.crystal >= 210 and _build(workers, "muster_hall", HALLS):
		return
	if workers.size() < 18 and hub.production_queue.is_empty():
		play.command([hub], "train_pioneer")
	var medics := own.filter(func(unit): return unit.unit_type == "triage_specialist").size()
	var flames := own.filter(func(unit): return unit.unit_type == "torchguard").size()
	for structure in own:
		if structure.build_progress < 1.0 or not structure.production_queue.is_empty():
			continue
		if structure.unit_type == "workshop":
			play.command([structure], "train_cinder_runner")
		elif structure.unit_type == "muster_hall":
			if sim.production_attachment(structure).is_empty() and stats.crystal >= 125 and stats.aether >= 50:
				if play.command([structure], "attach_research_module"):
					continue
			var trained := false
			if medics * 7 < stats.supply_used and sim.production_attachment(structure).get("unit_type") == "research_module":
				trained = play.command([structure], "train_triage_specialist")
			if not trained and flames * 5 < stats.supply_used:
				trained = play.command([structure], "train_torchguard")
			if not trained:
				play.command([structure], "train_rifleman")

func _build(workers: Array, kind: String, pads: Array) -> bool:
	if workers.is_empty() or workers.any(func(worker): return worker.orders.any(func(order): return order.type == "build")):
		return false
	var definition: Dictionary = sim.get_node("/root/RTSData").get_unit_def(kind)
	if sim.players[1].crystal < definition.crystal_cost or sim.players[1].aether < definition.aether_cost:
		return false
	for point in pads:
		if not sim.can_see_position(1, point) or not sim.can_place_structure(kind, point):
			continue
		workers.sort_custom(func(a,b): return a.pos.distance_squared_to(point) < b.pos.distance_squared_to(point))
		if play.command([workers.front()], "build_" + kind, point):
			return true
	return false
