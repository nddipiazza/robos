extends Node
## The game itself: every unit, building, rock and crystal, and every rule.
## It moves forward in fixed ticks, and the only way to change it from
## outside is issue_command().

signal unit_spawned(unit: Dictionary)
signal rock_added(rock: Dictionary)
signal crystal_added(crystal: Dictionary)
signal rejected(team: int, reason: String)
signal shot_fired(attacker: Dictionary, target: Dictionary)
signal unit_removed(id: int)
signal match_over(winner: int)

const TICK_RATE := 20
const TICK_DT := 1.0 / TICK_RATE
const MAX_STEPS_PER_FRAME := 5

const START_CRYSTAL := 50
const CRYSTAL_RADIUS := 0.8
const CARGO := 5             # crystal a worker carries per trip
const MINE_TICKS := 40       # two seconds of mining per trip
const MAX_QUEUE := 5         # units a building can have waiting
const SIGHT := 8.0           # how far an attack-moving unit looks for a fight

var running := false
var winner := 0               # the team that won, or 0 while the match goes on
var tick := 0
var units := {}               # id -> unit or building dictionary
var next_id := 1
var command_queue: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var players := {}             # team -> {crystal, supply_used, supply_cap}

var rocks: Array[Dictionary] = []
var crystals: Array[Dictionary] = []
var nav := Nav.new()
var nav_dirty := true         # true when something solid changed
var ais: Array[EnemyAI] = []  # the computer players

var _accumulator := 0.0


func start(match_seed: int) -> void:
	running = true
	winner = 0
	tick = 0
	units.clear()
	next_id = 1
	command_queue.clear()
	rng.seed = match_seed
	players = {
		1: {"crystal": START_CRYSTAL, "supply_used": 0, "supply_cap": 0},
		2: {"crystal": START_CRYSTAL, "supply_used": 0, "supply_cap": 0},
	}
	ais = [EnemyAI.new(self, 2)]
	rocks.clear()
	crystals.clear()
	nav_dirty = true
	_accumulator = 0.0
	_setup_map()
	_count_supply()


func _setup_map() -> void:
	# A ridge of rocks from the top edge to the bottom, with one gap in it.
	for y in range(0, 41, 2):
		if y != 20 and y != 22:
			add_rock(Vector2(40, y), 1.2)
	# A few loose boulders, and the four corner posts.
	add_rock(Vector2(20, 30), 2.0)
	add_rock(Vector2(14, 12), 1.5)
	add_rock(Vector2(52, 12), 2.5)
	for corner in [Vector2(2, 2), Vector2(62, 2), Vector2(2, 38), Vector2(62, 38)]:
		add_rock(corner, 0.7)
	# A curve of crystals west of where the base stands.
	for i in 7:
		add_crystal(Vector2(5.0 + absf(i - 3) * 0.7, 14 + i * 2))
	for i in 4:
		spawn_unit("worker", 1, Vector2(19, 17 + i * 2))
	for i in 3:
		spawn_unit("soldier", 1, Vector2(24, 18 + i * 2))
	spawn_unit("base", 1, Vector2(15, 20))
	# The computer's start, east of the ridge: a mirror image, minus the soldiers.
	for i in 7:
		add_crystal(Vector2(59.0 - absf(i - 3) * 0.7, 14 + i * 2))
	for i in 4:
		spawn_unit("worker", 2, Vector2(45, 17 + i * 2))
	spawn_unit("base", 2, Vector2(49, 20))


func add_rock(pos: Vector2, radius: float) -> void:
	var rock := {"pos": pos, "radius": radius}
	rocks.append(rock)
	nav_dirty = true
	rock_added.emit(rock)


func add_crystal(pos: Vector2) -> void:
	var crystal := {"id": crystals.size(), "pos": pos, "radius": CRYSTAL_RADIUS}
	crystals.append(crystal)
	nav_dirty = true
	crystal_added.emit(crystal)


# --- Time -------------------------------------------------------------------

func _process(delta: float) -> void:
	if not running:
		return
	_accumulator += delta
	var steps := 0
	while _accumulator >= TICK_DT and steps < MAX_STEPS_PER_FRAME:
		step()
		_accumulator -= TICK_DT
		steps += 1
	# After a long stall, forget the time we couldn't catch up on.
	_accumulator = minf(_accumulator, TICK_DT)


## How far we are between the last tick and the next one, from 0.0 to 1.0.
func alpha() -> float:
	return _accumulator / TICK_DT


func ticks_for(seconds: float) -> int:
	return roundi(seconds * TICK_RATE)


func step() -> void:
	if nav_dirty:
		nav.rebuild(_blockers())
		nav_dirty = false
		for id in units:
			units[id].path = []   # old routes may cross the new obstacles

	if tick % EnemyAI.THINK_TICKS == 0:
		for ai in ais:
			ai.think()
	for command in command_queue:
		_apply_command(command)
	command_queue.clear()

	var ids := units.keys()
	ids.sort()
	for id in ids:
		var unit: Dictionary = units[id]
		if unit.hp <= 0:
			continue   # killed earlier in this tick
		unit.prev_pos = unit.pos
		if is_building(unit):
			_step_building(unit)
		else:
			_step_unit(unit)
	_remove_dead()
	ids = units.keys()
	ids.sort()
	_separate(ids)
	_count_supply()
	_check_victory()
	tick += 1


## Every circle units have to walk around: rocks, crystals and buildings.
func _blockers() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.append_array(rocks)
	result.append_array(crystals)
	for id in units:
		var unit: Dictionary = units[id]
		if is_building(unit):
			result.append({"pos": unit.pos, "radius": Defs.KINDS[unit.kind].radius})
	return result


# --- Commands ---------------------------------------------------------------

func issue_command(command: Dictionary) -> void:
	command_queue.append(command)


func _apply_command(command: Dictionary) -> void:
	match command.type:
		"move", "attack_move":
			_order_move(command, command.target)
		"attack":
			_order_attack(command)
		"harvest":
			_order_harvest(command)
		"build":
			_order_build(command)
		"train":
			_order_train(command)


## True when the unit exists and belongs to the team that sent the command.
func _owns(command: Dictionary, id: int) -> bool:
	return units.has(id) and units[id].team == command.team


## Gives a unit a new order. Without queue, the old orders are dropped, and
## any building it had been paid to place is refunded.
func _give_order(unit: Dictionary, order: Dictionary, queue: bool) -> void:
	if not queue:
		for old in unit.orders:
			if old.type == "build":
				players[unit.team].crystal += Defs.KINDS[old.kind].cost
		unit.orders.clear()
		unit.path = []
		unit.windup = 0   # a new order cancels a shot that hasn't landed yet
	unit.orders.append(order)


func _reject(team: int, reason: String) -> void:
	rejected.emit(team, reason)


func _pay(team: int, cost: int) -> bool:
	if players[team].crystal < cost:
		_reject(team, "Not enough crystal")
		return false
	players[team].crystal -= cost
	return true


func _order_move(command: Dictionary, target: Vector2) -> void:
	# Spread a group over a small disc so they don't all aim at one point.
	var spread := 0.0 if command.ids.size() == 1 else 0.7 * sqrt(command.ids.size())
	for id in command.ids:
		if not _owns(command, id):
			continue
		var unit: Dictionary = units[id]
		var offset := Vector2.from_angle(rng.randf() * TAU) * spread * sqrt(rng.randf())
		if is_building(unit):
			unit.rally = target   # a building can't move, so it moves its rally point
		else:
			_give_order(unit, {"type": command.type, "target": target + offset}, command.queue)


func _order_attack(command: Dictionary) -> void:
	for id in command.ids:
		if _owns(command, id) and not is_building(units[id]):
			_give_order(units[id], {"type": "attack", "enemy": command.enemy}, command.queue)


func _order_harvest(command: Dictionary) -> void:
	for id in command.ids:
		if not _owns(command, id) or is_building(units[id]):
			continue
		var unit: Dictionary = units[id]
		if unit.kind == "worker":
			var order := {"type": "harvest", "crystal": command.crystal, "phase": "to_crystal", "timer": 0}
			_give_order(unit, order, command.queue)
		else:
			_give_order(unit, {"type": "move", "target": command.target}, command.queue)


func _order_build(command: Dictionary) -> void:
	var builder_id: int = command.ids[0]
	if not _owns(command, builder_id) or units[builder_id].kind != "worker":
		return
	if not site_is_clear(command.kind, command.target, builder_id):
		_reject(command.team, "Can't build there")
		return
	if not _pay(command.team, Defs.KINDS[command.kind].cost):
		return
	var order := {"type": "build", "kind": command.kind, "target": command.target}
	_give_order(units[builder_id], order, command.queue)


func _order_train(command: Dictionary) -> void:
	# Of the selected buildings that can train this kind, use the least busy one.
	var best := {}
	for id in command.ids:
		if not _owns(command, id):
			continue
		var building: Dictionary = units[id]
		if is_building(building) and building.built and Defs.KINDS[building.kind].trains.has(command.kind):
			if best.is_empty() or building.queue.size() < best.queue.size():
				best = building
	if best.is_empty():
		return
	var player: Dictionary = players[command.team]
	var supply: int = Defs.KINDS[command.kind].supply
	if best.queue.size() >= MAX_QUEUE:
		_reject(command.team, "The queue is full")
	elif player.supply_used + supply > player.supply_cap:
		_reject(command.team, "Not enough supply: build a depot")
	elif _pay(command.team, Defs.KINDS[command.kind].cost):
		best.queue.append(command.kind)
		player.supply_used += supply   # so a second order this tick sees it


# --- Units ------------------------------------------------------------------

func is_building(unit: Dictionary) -> bool:
	return Defs.KINDS[unit.kind].building


func spawn_unit(kind: String, team: int, pos: Vector2, built := true) -> int:
	var id := next_id
	next_id += 1
	var unit := {
		"id": id, "kind": kind, "team": team,
		"pos": pos, "prev_pos": pos, "orders": [], "path": [], "cargo": 0,
		"hp": Defs.KINDS[kind].hp,
	}
	if Defs.KINDS[kind].building:
		var rally := pos + Vector2(0, Defs.KINDS[kind].radius + 2.0)
		unit.merge({"built": built, "progress": 0, "queue": [], "rally": rally})
		nav_dirty = true
	else:
		unit.merge({"goal": pos, "cooldown": 0, "windup": 0, "aim": 0})
	units[id] = unit
	unit_spawned.emit(unit)
	return id


func _step_unit(unit: Dictionary) -> void:
	if unit.cooldown > 0:
		unit.cooldown -= 1
	if unit.windup > 0:
		_wind_up(unit)
		return   # a unit stands still while it aims
	if unit.orders.is_empty():
		# Idle units shoot at anything in range, but don't chase it.
		var target := _nearest_enemy(unit, Defs.KINDS[unit.kind].range)
		if not target.is_empty():
			_fight(unit, target)
		return
	var order: Dictionary = unit.orders[0]
	match order.type:
		"move":
			if _walk(unit, order.target, 0.0):
				unit.orders.pop_front()
		"attack":
			if units.has(order.enemy) and units[order.enemy].hp > 0:
				_fight(unit, units[order.enemy])
			else:
				unit.orders.pop_front()   # it's dead: the order is done
		"attack_move":
			var enemy := _nearest_enemy(unit, SIGHT)
			if not enemy.is_empty():
				_fight(unit, enemy)
			elif _walk(unit, order.target, 0.0):
				unit.orders.pop_front()
		"harvest":
			_step_harvest(unit, order)
		"build":
			if _walk(unit, order.target, Defs.KINDS[order.kind].radius + 1.5):
				unit.orders.pop_front()
				_place_building(unit, order)


## Moves the unit one tick along its route to target. Returns true once it is
## within reach of the target, or has gone as close as the route allows.
func _walk(unit: Dictionary, target: Vector2, reach: float) -> bool:
	if unit.pos.distance_to(target) <= reach:
		unit.path = []
		return true
	if unit.path.is_empty() or unit.goal.distance_to(target) > 1.0:
		# No route yet, or the target has moved since this route was planned.
		unit.path = nav.find_path(unit.pos, target)
		unit.goal = target
		if unit.path.is_empty():
			return true   # nowhere to go
	var waypoint: Vector2 = unit.path[0]
	unit.pos = unit.pos.move_toward(waypoint, Defs.KINDS[unit.kind].speed * TICK_DT)
	# Corners only need to be passed near; in a crowded gap, nobody can
	# stand exactly on one. The last point is where the unit stops.
	var close_enough: float = 0.01 if unit.path.size() == 1 else Defs.KINDS[unit.kind].radius
	if unit.pos.distance_to(waypoint) < close_enough:
		unit.path.pop_front()
		return unit.path.is_empty()
	return false


## A harvest order goes round three phases for as long as it lasts:
## walk to the crystal, mine it, carry the crystal home.
func _step_harvest(unit: Dictionary, order: Dictionary) -> void:
	var crystal: Dictionary = crystals[order.crystal]
	match order.phase:
		"to_crystal":
			if _walk(unit, crystal.pos, CRYSTAL_RADIUS + 1.5):
				order.phase = "mining"
				order.timer = MINE_TICKS
		"mining":
			order.timer -= 1
			if order.timer <= 0:
				unit.cargo = CARGO
				order.phase = "to_base"
		"to_base":
			var base := _nearest_base(unit)
			if base.is_empty():
				return   # nowhere to drop it off, so wait
			if _walk(unit, base.pos, Defs.KINDS.base.radius + 1.5):
				players[unit.team].crystal += unit.cargo
				unit.cargo = 0
				order.phase = "to_crystal"


func _nearest_base(unit: Dictionary) -> Dictionary:
	var best := {}
	for id in units:
		var other: Dictionary = units[id]
		if other.kind == "base" and other.team == unit.team and other.built:
			if best.is_empty() or unit.pos.distance_to(other.pos) < unit.pos.distance_to(best.pos):
				best = other
	return best


# --- Combat -----------------------------------------------------------------

## Walks until the target is in range, then starts a shot, as long as the
## weapon has cooled down.
func _fight(unit: Dictionary, target: Dictionary) -> void:
	var kind: Dictionary = Defs.KINDS[unit.kind]
	if _gap(unit, target) > kind.range:
		var reach: float = kind.range + kind.radius + Defs.KINDS[target.kind].radius
		_walk(unit, target.pos, reach)
		return
	unit.path = []
	if unit.cooldown == 0:
		unit.windup = maxi(ticks_for(kind.windup), 1)
		unit.aim = target.id


## Counts the windup down. When it reaches zero the hit lands (if the target
## is still alive) and the cooldown starts.
func _wind_up(unit: Dictionary) -> void:
	unit.windup -= 1
	if unit.windup > 0:
		return
	var kind: Dictionary = Defs.KINDS[unit.kind]
	unit.cooldown = ticks_for(kind.cooldown)
	if units.has(unit.aim) and units[unit.aim].hp > 0:
		var target: Dictionary = units[unit.aim]
		target.hp -= kind.damage
		shot_fired.emit(unit, target)


## The space between two units' edges: centre distance minus both radii.
func _gap(a: Dictionary, b: Dictionary) -> float:
	return a.pos.distance_to(b.pos) - Defs.KINDS[a.kind].radius - Defs.KINDS[b.kind].radius


## The closest living enemy no further than reach from the unit, edge to edge.
func _nearest_enemy(unit: Dictionary, reach: float) -> Dictionary:
	var best := {}
	var best_gap := INF
	for id in units:
		var other: Dictionary = units[id]
		if other.team == unit.team or other.hp <= 0:
			continue
		var gap := _gap(unit, other)
		if gap <= reach and gap < best_gap:
			best = other
			best_gap = gap
	return best


## Takes away everything that died this tick.
func _remove_dead() -> void:
	for id in units.keys():
		var unit: Dictionary = units[id]
		if unit.hp > 0:
			continue
		units.erase(id)
		if is_building(unit):
			nav_dirty = true   # its ground is walkable again
		unit_removed.emit(id)


## The match ends when only one team still has buildings.
func _check_victory() -> void:
	var standing := {}
	for id in units:
		if is_building(units[id]):
			standing[units[id].team] = true
	if standing.size() == 1 and winner == 0:
		winner = standing.keys()[0]
		running = false
		match_over.emit(winner)


# --- Buildings --------------------------------------------------------------

## True when a building of this kind fits at pos: inside the map, and not
## touching any rock, crystal, building or unit (except the builder).
func site_is_clear(kind: String, pos: Vector2, builder_id := 0) -> bool:
	var radius: float = Defs.KINDS[kind].radius
	if not Rect2(Vector2.ZERO, Map.SIZE).grow(-radius).has_point(pos):
		return false
	for blocker in _blockers():
		if pos.distance_to(blocker.pos) < radius + blocker.radius + 0.5:
			return false
	for id in units:
		var unit: Dictionary = units[id]
		if id != builder_id and not is_building(unit):
			if pos.distance_to(unit.pos) < radius + Defs.KINDS[unit.kind].radius:
				return false
	return true


func _place_building(worker: Dictionary, order: Dictionary) -> void:
	if site_is_clear(order.kind, order.target, worker.id):
		spawn_unit(order.kind, worker.team, order.target, false)
	else:
		players[worker.team].crystal += Defs.KINDS[order.kind].cost
		_reject(worker.team, "The site is blocked")


## A building first builds itself, then trains whatever is in its queue.
## One counter, progress, times both jobs.
func _step_building(building: Dictionary) -> void:
	if not building.built:
		building.progress += 1
		if building.progress >= ticks_for(Defs.KINDS[building.kind].seconds):
			building.built = true
			building.progress = 0
		return
	if building.queue.is_empty():
		return
	building.progress += 1
	var kind: String = building.queue[0]
	if building.progress >= ticks_for(Defs.KINDS[kind].seconds):
		building.queue.pop_front()
		building.progress = 0
		_spawn_from(building, kind)


func _spawn_from(building: Dictionary, kind: String) -> void:
	var toward: Vector2 = (building.rally - building.pos).normalized()
	if toward == Vector2.ZERO:
		toward = Vector2.DOWN
	var edge: float = Defs.KINDS[building.kind].radius + 1.0
	var pos: Vector2 = building.pos + toward.rotated(rng.randf_range(-0.5, 0.5)) * edge
	var id := spawn_unit(kind, building.team, pos)
	_give_order(units[id], {"type": "move", "target": building.rally}, false)


## How far along a building's current job is, from 0.0 to 1.0.
func progress_fraction(building: Dictionary) -> float:
	var job: String = building.kind
	if building.built:
		if building.queue.is_empty():
			return 0.0
		job = building.queue[0]
	return float(building.progress) / ticks_for(Defs.KINDS[job].seconds)


## Counts supply from scratch: finished buildings provide it, and every unit,
## alive or still waiting in a queue, uses it.
func _count_supply() -> void:
	for team in players:
		players[team].supply_used = 0
		players[team].supply_cap = 0
	for id in units:
		var unit: Dictionary = units[id]
		var player: Dictionary = players[unit.team]
		if not is_building(unit):
			player.supply_used += Defs.KINDS[unit.kind].supply
			continue
		if unit.built:
			player.supply_cap += Defs.KINDS[unit.kind].supply
		for kind in unit.queue:
			player.supply_used += Defs.KINDS[kind].supply


# --- Crowds -----------------------------------------------------------------

## Buildings never get pushed. Workers on a harvest run slide through everyone,
## as they do in StarCraft; without that, a crystal field jams in seconds.
func _pushable(unit: Dictionary) -> bool:
	if is_building(unit):
		return false
	return unit.orders.is_empty() or unit.orders[0].type != "harvest"


## Pushes apart any two units that overlap. A unit with orders shoves an idle
## unit out of its way; two moving (or two idle) units share the push.
func _separate(ids: Array) -> void:
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Dictionary = units[ids[i]]
			var b: Dictionary = units[ids[j]]
			if not _pushable(a) or not _pushable(b):
				continue
			var min_dist: float = Defs.KINDS[a.kind].radius + Defs.KINDS[b.kind].radius
			var offset: Vector2 = b.pos - a.pos
			var dist := offset.length()
			if dist >= min_dist:
				continue
			var away := offset / dist if dist > 0.001 else Vector2.RIGHT
			var overlap := min_dist - dist
			var a_share := 0.5
			if a.orders.is_empty() != b.orders.is_empty():
				a_share = 1.0 if a.orders.is_empty() else 0.0
			_nudge(a, -away * overlap * a_share)
			_nudge(b, away * overlap * (1.0 - a_share))


func _nudge(unit: Dictionary, by: Vector2) -> void:
	var to: Vector2 = unit.pos + by
	if nav.is_walkable(to):
		unit.pos = to


## One number that sums up the whole game state: the tick, the winner, every
## player's crystal and supply, and every field of every unit and building.
func state_hash() -> int:
	var ids := units.keys()
	ids.sort()
	var parts := [tick, winner, players]
	for id in ids:
		parts.append(units[id])
	return hash(parts)
