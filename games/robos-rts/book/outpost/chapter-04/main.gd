extends Node3D
## Chapter 4: units you can select and send around the map.

const UNIT_SCENE := preload("res://unit.tscn")

const UNIT_CATALOG = preload("res://units.json")
static var KINDS := _load_kinds()

static func _load_kinds() -> Dictionary:
	var kinds := {}
	for record in UNIT_CATALOG.data["@graph"]:
		var kind: Dictionary = record.duplicate()
		var rgb: Array = kind.color
		kind.color = Color(rgb[0], rgb[1], rgb[2])
		kinds[kind.id] = kind
	return kinds
const PLAYER_TEAM := 1
const DRAG_THRESHOLD := 8.0  # pixels the mouse must move before a click becomes a box

@onready var camera_rig: CameraRig = $CameraRig
@onready var marker: MeshInstance3D = $Marker
@onready var selection_box: ColorRect = $UI/SelectionBox

var units := {}            # unit id -> unit dictionary
var next_id := 1
var unit_views := {}       # unit id -> the node that draws it
var selected: Array[int] = []
var groups := {}           # number key -> Array[int] of unit ids

var _press_pos := Vector2.ZERO
var _left_held := false


func _ready() -> void:
	for i in 4:
		spawn_unit("worker", PLAYER_TEAM, Vector2(26 + i * 2, 18))
	for i in 3:
		spawn_unit("soldier", PLAYER_TEAM, Vector2(27 + i * 2, 22))


func spawn_unit(kind: String, team: int, pos: Vector2) -> int:
	var id := next_id
	next_id += 1
	units[id] = {"id": id, "kind": kind, "team": team, "pos": pos, "orders": []}

	var view := UNIT_SCENE.instantiate()
	add_child(view)
	view.setup(KINDS[kind].color, KINDS[kind].radius)
	view.position = Map.to_world(pos)
	unit_views[id] = view
	return id


# --- Moving -----------------------------------------------------------------

func _process(delta: float) -> void:
	for id in units:
		var unit: Dictionary = units[id]
		_move_unit(unit, delta)
		unit_views[id].position = Map.to_world(unit.pos)


func _move_unit(unit: Dictionary, delta: float) -> void:
	if unit.orders.is_empty():
		return
	var order: Dictionary = unit.orders[0]
	var speed: float = KINDS[unit.kind].speed
	unit.pos = unit.pos.move_toward(order.target, speed * delta)
	if unit.pos.distance_to(order.target) < 0.01:
		unit.orders.pop_front()  # Arrived: start the next order, if any.


# --- Orders -----------------------------------------------------------------

func order_move(ids: Array[int], target: Vector2, queue: bool) -> void:
	for id in ids:
		var unit: Dictionary = units[id]
		var order := {"type": "move", "target": target}
		if queue:
			unit.orders.append(order)
		else:
			unit.orders = [order]


# --- Input ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_pos = event.position
				_left_held = true
			else:
				_left_held = false
				_finish_left_click(event.position, event.shift_pressed)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_right_click(event.position, event.shift_pressed)
	elif event is InputEventMouseMotion and _left_held:
		_update_box(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event)


func _right_click(screen_pos: Vector2, shift: bool) -> void:
	if selected.is_empty():
		return
	var target := camera_rig.screen_to_map(screen_pos)
	order_move(selected, target, shift)
	marker.position = Map.to_world(target)


# --- Selecting --------------------------------------------------------------

func _finish_left_click(screen_pos: Vector2, shift: bool) -> void:
	var picked: Array[int] = []
	if selection_box.visible:
		picked = _units_in_box(selection_box.get_rect())
		selection_box.visible = false
	else:
		var id := _unit_at(camera_rig.screen_to_map(screen_pos))
		if id != 0:
			picked.append(id)
	if shift:
		for id in selected:
			if not picked.has(id):
				picked.append(id)
	set_selection(picked)


func _update_box(mouse_pos: Vector2) -> void:
	if _press_pos.distance_to(mouse_pos) < DRAG_THRESHOLD:
		return
	selection_box.visible = true
	selection_box.position = _press_pos.min(mouse_pos)
	selection_box.size = (_press_pos - mouse_pos).abs()


func _unit_at(map_point: Vector2) -> int:
	var best_id := 0
	var best_dist := INF
	for id in units:
		var unit: Dictionary = units[id]
		var dist: float = unit.pos.distance_to(map_point)
		if unit.team == PLAYER_TEAM and dist < KINDS[unit.kind].radius + 0.4 and dist < best_dist:
			best_id = id
			best_dist = dist
	return best_id


func _units_in_box(box: Rect2) -> Array[int]:
	var result: Array[int] = []
	for id in units:
		var unit: Dictionary = units[id]
		var screen_pos := camera_rig.camera.unproject_position(Map.to_world(unit.pos))
		if unit.team == PLAYER_TEAM and box.has_point(screen_pos):
			result.append(id)
	return result


func set_selection(ids: Array[int]) -> void:
	for id in selected:
		unit_views[id].set_selected(false)
	selected = ids
	for id in selected:
		unit_views[id].set_selected(true)


# --- Control groups ---------------------------------------------------------

func _handle_key(event: InputEventKey) -> void:
	if event.keycode < KEY_1 or event.keycode > KEY_9:
		return
	var number: int = event.keycode - KEY_0
	if event.ctrl_pressed:
		groups[number] = selected.duplicate()
	elif groups.has(number):
		set_selection(groups[number].duplicate())
