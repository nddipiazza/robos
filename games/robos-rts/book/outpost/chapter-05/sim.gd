extends Node
## The game itself: every unit and every rule. It moves forward in fixed ticks,
## and the only way to change it from outside is issue_command().

signal unit_spawned(unit: Dictionary)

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

var _accumulator := 0.0


func start(match_seed: int) -> void:
	running = true
	tick = 0
	units.clear()
	next_id = 1
	command_queue.clear()
	rng.seed = match_seed
	_accumulator = 0.0
	_setup_map()


func _setup_map() -> void:
	for i in 4:
		spawn_unit("worker", 1, Vector2(26 + i * 2, 18))
	for i in 3:
		spawn_unit("soldier", 1, Vector2(27 + i * 2, 22))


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
	for command in command_queue:
		_apply_command(command)
	command_queue.clear()

	var ids := units.keys()
	ids.sort()
	for id in ids:
		var unit: Dictionary = units[id]
		unit.prev_pos = unit.pos
		_step_unit(unit)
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


# --- Units ------------------------------------------------------------------

func spawn_unit(kind: String, team: int, pos: Vector2) -> int:
	var id := next_id
	next_id += 1
	var unit := {"id": id, "kind": kind, "team": team, "pos": pos, "prev_pos": pos, "orders": []}
	units[id] = unit
	unit_spawned.emit(unit)
	return id


func _step_unit(unit: Dictionary) -> void:
	if unit.orders.is_empty():
		return
	var order: Dictionary = unit.orders[0]
	var speed: float = KINDS[unit.kind].speed
	unit.pos = unit.pos.move_toward(order.target, speed * TICK_DT)
	if unit.pos.distance_to(order.target) < 0.01:
		unit.orders.pop_front()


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
