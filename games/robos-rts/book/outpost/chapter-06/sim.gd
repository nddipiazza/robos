extends Node
## The game itself: every unit, every rock and every rule. It moves forward in
## fixed ticks, and the only way to change it from outside is issue_command().

signal unit_spawned(unit: Dictionary)
signal rock_added(rock: Dictionary)

const TICK_RATE := 20
const TICK_DT := 1.0 / TICK_RATE
const MAX_STEPS_PER_FRAME := 5

const UNIT_CATALOG = preload("res://units.json")
static var KINDS := _load_kinds()

static func _load_kinds() -> Dictionary:
	var kinds := {}
	for record in UNIT_CATALOG.data["@graph"]:
		kinds[record.id] = record
	return kinds

var running := false
var tick := 0
var units := {}               # unit id -> unit dictionary
var next_id := 1
var command_queue: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()

var rocks: Array[Dictionary] = []
var nav := Nav.new()
var nav_dirty := true         # true when rocks changed and the grid is out of date

var _accumulator := 0.0


func start(match_seed: int) -> void:
	running = true
	tick = 0
	units.clear()
	next_id = 1
	command_queue.clear()
	rng.seed = match_seed
	rocks.clear()
	nav_dirty = true
	_accumulator = 0.0
	_setup_map()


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
	for i in 4:
		spawn_unit("worker", 1, Vector2(26 + i * 2, 18))
	for i in 3:
		spawn_unit("soldier", 1, Vector2(27 + i * 2, 22))


func add_rock(pos: Vector2, radius: float) -> void:
	var rock := {"pos": pos, "radius": radius}
	rocks.append(rock)
	nav_dirty = true
	rock_added.emit(rock)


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


func step() -> void:
	if nav_dirty:
		nav.rebuild(rocks)
		nav_dirty = false
		for id in units:
			units[id].path = []   # old routes may cross the new rocks

	for command in command_queue:
		_apply_command(command)
	command_queue.clear()

	var ids := units.keys()
	ids.sort()
	for id in ids:
		var unit: Dictionary = units[id]
		unit.prev_pos = unit.pos
		_step_unit(unit)
	_separate(ids)
	tick += 1


# --- Commands ---------------------------------------------------------------

func issue_command(command: Dictionary) -> void:
	command_queue.append(command)


func _apply_command(command: Dictionary) -> void:
	match command.type:
		"move":
			_order_move(command, command.target)


func _order_move(command: Dictionary, target: Vector2) -> void:
	# Spread a group over a small disc so they don't all aim at one point.
	var spread := 0.0 if command.ids.size() == 1 else 0.7 * sqrt(command.ids.size())
	for id in command.ids:
		if not units.has(id) or units[id].team != command.team:
			continue
		var unit: Dictionary = units[id]
		var offset := Vector2.from_angle(rng.randf() * TAU) * spread * sqrt(rng.randf())
		var order := {"type": "move", "target": target + offset}
		if command.queue:
			unit.orders.append(order)
		else:
			unit.orders = [order]
			unit.path = []


# --- Units ------------------------------------------------------------------

func spawn_unit(kind: String, team: int, pos: Vector2) -> int:
	var id := next_id
	next_id += 1
	var unit := {
		"id": id, "kind": kind, "team": team,
		"pos": pos, "prev_pos": pos, "orders": [], "path": [],
	}
	units[id] = unit
	unit_spawned.emit(unit)
	return id


func _step_unit(unit: Dictionary) -> void:
	if unit.orders.is_empty():
		return
	var order: Dictionary = unit.orders[0]
	if unit.path.is_empty():
		unit.path = nav.find_path(unit.pos, order.target)
		if unit.path.is_empty():
			unit.orders.pop_front()   # nowhere to go
			return
	var waypoint: Vector2 = unit.path[0]
	var speed: float = KINDS[unit.kind].speed
	unit.pos = unit.pos.move_toward(waypoint, speed * TICK_DT)
	if unit.pos.distance_to(waypoint) < 0.01:
		unit.path.pop_front()
		if unit.path.is_empty():
			unit.orders.pop_front()   # arrived; the next order plans its own path


## Pushes apart any two units that overlap. A unit with orders shoves an idle
## unit out of its way; two moving (or two idle) units share the push.
func _separate(ids: Array) -> void:
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Dictionary = units[ids[i]]
			var b: Dictionary = units[ids[j]]
			var min_dist: float = KINDS[a.kind].radius + KINDS[b.kind].radius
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


## One number that sums up the whole game state. Two runs that agree on every
## unit's id, kind, team, position and orders get the same number.
func state_hash() -> int:
	var ids := units.keys()
	ids.sort()
	var parts := [tick]
	for id in ids:
		var unit: Dictionary = units[id]
		parts.append([id, unit.kind, unit.team, unit.pos, unit.orders])
	return hash(parts)