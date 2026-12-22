class_name EnemyAI
extends RefCounted
## A tiny computer player. It reads the game state, as anyone may, and it
## acts only through issue_command(), exactly like the player's mouse.
## It keeps no memory of its own: every decision comes from what it sees.

const THINK_TICKS := 20       # it decides once a second
const WORKERS_WANTED := 8
const WAVE_SIZE := 6          # soldiers it gathers before it attacks
const GUARD_RADIUS := 14.0    # enemies this close to its base get attacked
# Places to try for a new building, measured from the base.
# A positive x means "toward the middle of the map".
const SITES := [Vector2(4, -7), Vector2(4, 7), Vector2(8, -4), Vector2(8, 4), Vector2(0, -8), Vector2(0, 8)]

var sim: Node
var team: int


func _init(game: Node, my_team: int) -> void:
	sim = game
	team = my_team


func think() -> void:
	var mine := {}
	for kind in Defs.KINDS:
		mine[kind] = []
	for id in sim.units:
		var unit: Dictionary = sim.units[id]
		if unit.team == team:
			mine[unit.kind].append(unit)
	if mine.base.is_empty():
		return   # without a base there is nothing left to plan
	var base: Dictionary = mine.base[0]
	_keep_mining(mine.worker, base)
	_build(mine, base)
	_train(mine)
	_use_army(mine.soldier, base)


func _command(fields: Dictionary) -> void:
	fields.merge({"team": team, "queue": false})
	sim.issue_command(fields)


## Sends every idle worker to the crystal nearest the base.
func _keep_mining(workers: Array, base: Dictionary) -> void:
	var crystal: Dictionary = sim.crystals[0]
	for other in sim.crystals:
		if other.pos.distance_to(base.pos) < crystal.pos.distance_to(base.pos):
			crystal = other
	for worker in workers:
		if worker.orders.is_empty():
			_command({"type": "harvest", "ids": [worker.id], "target": crystal.pos, "crystal": crystal.id})


## Builds one thing at a time: a barracks first, then a depot whenever
## supply is about to run out.
func _build(mine: Dictionary, base: Dictionary) -> void:
	for worker in mine.worker:
		if not worker.orders.is_empty() and worker.orders[0].type == "build":
			return   # a worker is already on its way to build
	for building in mine.depot + mine.barracks:
		if not building.built:
			return   # something is already going up
	var me: Dictionary = sim.players[team]
	var kind := ""
	if mine.barracks.is_empty():
		kind = "barracks"
	elif me.supply_cap - me.supply_used < 2:
		kind = "depot"
	if kind == "" or mine.worker.is_empty() or me.crystal < Defs.KINDS[kind].cost:
		return
	var toward_middle := signf(Map.SIZE.x / 2 - base.pos.x)
	for spot in SITES:
		var site: Vector2 = base.pos + Vector2(spot.x * toward_middle, spot.y)
		if sim.site_is_clear(kind, site):
			_command({"type": "build", "ids": [mine.worker[0].id], "kind": kind, "target": site})
			return


func _train(mine: Dictionary) -> void:
	for base in mine.base:
		if base.built and base.queue.is_empty() and mine.worker.size() < WORKERS_WANTED:
			_command({"type": "train", "ids": [base.id], "kind": "worker"})
	for barracks in mine.barracks:
		if barracks.built and barracks.queue.is_empty():
			_command({"type": "train", "ids": [barracks.id], "kind": "soldier"})


## Idle soldiers defend the base first. Otherwise they wait at home until
## there are enough of them, then attack. Soldiers already out keep attacking.
func _use_army(soldiers: Array, base: Dictionary) -> void:
	var home := []
	var away := []
	for soldier in soldiers:
		if soldier.orders.is_empty():
			if soldier.pos.distance_to(base.pos) < GUARD_RADIUS:
				home.append(soldier.id)
			else:
				away.append(soldier.id)
	var threat := _enemy_near(base.pos)
	var goal := threat if not threat.is_empty() else _enemy_building()
	if goal.is_empty():
		return
	if threat.is_empty() and home.size() < WAVE_SIZE:
		home.clear()   # not enough of them to attack yet
	if not (home + away).is_empty():
		_command({"type": "attack_move", "ids": home + away, "target": goal.pos})


func _enemy_near(point: Vector2) -> Dictionary:
	for id in sim.units:
		var unit: Dictionary = sim.units[id]
		if unit.team != team and unit.pos.distance_to(point) < GUARD_RADIUS:
			return unit
	return {}


## The enemy building that was placed first: usually their base.
func _enemy_building() -> Dictionary:
	for id in sim.units:
		var unit: Dictionary = sim.units[id]
		if unit.team != team and sim.is_building(unit):
			return unit
	return {}
