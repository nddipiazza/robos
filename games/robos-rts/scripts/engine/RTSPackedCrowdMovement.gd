extends RefCounted
## Transfers a tick's movement state between GDScript and the managed solver.

# Low bits match the crowd grid's flags. The other bits describe the actor's orders.
enum Body {
	AIRBORNE = 1 << 0,
	STRUCTURE = 1 << 1,
	WALKABLE = 1 << 2,
	BURROWED = 1 << 3,
	BURROW_MOBILE = 1 << 4,
	MINERAL_WALKER = 1 << 5,
	MARCHING = 1 << 6,
	NONBLOCKING = 1 << 7,
	IMMOBILE = 1 << 8,
	STUNNED = 1 << 9,
	CLIFF_WALK = 1 << 10,
	IDLE = 1 << 11,
	ORDERS_EMPTY = 1 << 12,
	BUILD_SITE_YIELD = 1 << 13,
	GAS = 1 << 14,
	EFFECT_ONLY = 1 << 15,
	HAS_PATH = 1 << 16,
}

enum Change {
	POSITION = 1 << 0,
	VELOCITY = 1 << 1,
	MARCH_STEER = 1 << 2,
	PUSHED = 1 << 3,
	CLEAR_PATH = 1 << 4,
}

# Each row holds tag, flags, owner, priority, then four vectors and two scalars
# in separate packed arrays. CrowdStepper reads the rows in tag order.
const BODY_INTS := 4
const BODY_VECTORS := 4
const BODY_SCALARS := 2
const CHANGE_VECTORS := 3

var _solver: RefCounted
var _movement_speed: Callable
var _units: Dictionary
var _body_data := PackedInt64Array()
var _vectors := PackedVector2Array()
var _scalars := PackedFloat64Array()

func _init(solver: RefCounted) -> void:
	_solver = solver

func configure(open_cell: Callable, ground_clip: Callable, air_clip: Callable, blocked: Callable,
		clear_line: Callable, movement_speed: Callable) -> void:
	_movement_speed = movement_speed
	_solver.configure(open_cell, ground_clip, air_clip, blocked, clear_line, _speed_for_tag)

func _speed_for_tag(tag: int, position: Vector2) -> float:
	return _movement_speed.call(_units[tag], position)

func step(tags: Array, units: Dictionary, mineral_walkers: Dictionary, footprints: Dictionary,
		tick: int, dt: float, coop: bool, ladder: bool, terrain_epoch: int, navigation_dirty: bool) -> bool:
	var capacity := tags.size()
	if _body_data.size() < capacity * BODY_INTS:
		_body_data.resize(capacity * BODY_INTS)
		_vectors.resize(capacity * BODY_VECTORS)
		_scalars.resize(capacity * BODY_SCALARS)

	var count := 0
	for tag: int in tags:
		if not units.has(tag):
			continue
		var unit: Dictionary = units[tag]
		if unit.has("construction_hop"):
			return false
		if unit.has("construction_roof_tag") or unit.get("campaign_road_vehicle", false):
			continue
		var airborne: bool = unit.flight_height > 0.0
		var structure: bool = unit.is_structure
		if structure and not airborne and not unit.get("crawler_uprooted", false):
			continue
		var buried: bool = unit.get("burrowed", false)
		if unit.has("choke_yield") or (ladder and not airborne and not buried and "Massive" in unit.attributes):
			return false

		var nonblocking: bool = unit.get("nonblocking", false)
		var orders: Array = unit.orders
		var orders_empty := orders.is_empty()
		var marching: bool = not airborne and not nonblocking and not orders_empty and orders[0].has("_march_lane")
		var path: Array = unit.path
		var has_path := not path.is_empty()
		var kind: String = unit.unit_type
		var flags := (Body.AIRBORNE if airborne else 0) \
			| (Body.STRUCTURE if structure else 0) \
			| (Body.WALKABLE if unit.is_walkable_structure else 0) \
			| (Body.BURROWED if buried else 0) \
			| (Body.BURROW_MOBILE if unit.get("burrow_mobile", false) else 0) \
			| (Body.MINERAL_WALKER if mineral_walkers.has(tag) else 0) \
			| (Body.MARCHING if marching else 0) \
			| (Body.NONBLOCKING if nonblocking else 0) \
			| (Body.IMMOBILE if unit.is_immobile else 0) \
			| (Body.STUNNED if int(unit.get("vaelis_stun_until", 0)) > tick else 0) \
			| (Body.CLIFF_WALK if unit.get("cliff_walk", false) else 0) \
			| (Body.IDLE if unit.attack_state == "idle" else 0) \
			| (Body.ORDERS_EMPTY if orders_empty else 0) \
			| (Body.BUILD_SITE_YIELD if unit.has("build_site_yield") else 0) \
			| (Body.GAS if unit.get("gas_extracting", false) else 0) \
			| (Body.EFFECT_ONLY if kind == "rift_nova" or kind == "mirage_shade" else 0) \
			| (Body.HAS_PATH if has_path else 0)
		var row := count * BODY_INTS
		_body_data[row] = tag
		_body_data[row + 1] = flags
		_body_data[row + 2] = unit.owner
		_body_data[row + 3] = unit.push_priority
		var vector_row := count * BODY_VECTORS
		_vectors[vector_row] = unit.pos
		_vectors[vector_row + 1] = unit.vel
		_vectors[vector_row + 2] = unit.get("_march_steer", Vector2.ZERO)
		_vectors[vector_row + 3] = path[0] if has_path else Vector2.ZERO
		var scalar_row := count * BODY_SCALARS
		_scalars[scalar_row] = unit.radius
		_scalars[scalar_row + 1] = unit.speed
		count += 1

	_units = units
	var result: Array = _solver.step_packed(count, _body_data, _vectors, _scalars, footprints,
		tick, dt, coop, terrain_epoch, navigation_dirty)
	if result.is_empty():
		return false

	# The solver may decline a whole tick. Apply the patch only after it succeeds.
	var changes: PackedInt32Array = result[0]
	var changed_vectors: PackedVector2Array = result[1]
	for i in range(count):
		var changed := changes[i]
		if changed == 0:
			continue
		var unit: Dictionary = units[_body_data[i * BODY_INTS]]
		var vector_row := i * CHANGE_VECTORS
		if changed & Change.POSITION:
			unit.pos = changed_vectors[vector_row]
		if changed & Change.VELOCITY:
			unit.vel = changed_vectors[vector_row + 1]
		if changed & Change.MARCH_STEER:
			unit["_march_steer"] = changed_vectors[vector_row + 2]
		if changed & Change.PUSHED:
			unit["pushed_timer"] = 0.35
		if changed & Change.CLEAR_PATH:
			unit.path.clear()
	return true
