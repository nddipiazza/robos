extends Node3D
## Chapter 6: input, selection and drawing. The game itself lives in Sim.

const UNIT_SCENE := preload("res://unit.tscn")

const COLORS := {
	"worker": Color(0.95, 0.8, 0.3),
	"soldier": Color(0.35, 0.6, 1.0),
}
const ROCK_COLOR := Color(0.5, 0.47, 0.43)
const PLAYER_TEAM := 1
const MATCH_SEED := 12345
const DRAG_THRESHOLD := 8.0  # pixels the mouse must move before a click becomes a box

@onready var camera_rig: CameraRig = $CameraRig
@onready var marker: MeshInstance3D = $Marker
@onready var selection_box: ColorRect = $UI/SelectionBox
@onready var path_lines: MeshInstance3D = $PathLines

var unit_views := {}       # unit id -> the node that draws it
var selected: Array[int] = []
var groups := {}           # number key -> Array[int] of unit ids

var _press_pos := Vector2.ZERO
var _left_held := false


func _ready() -> void:
	Sim.unit_spawned.connect(_on_unit_spawned)
	Sim.rock_added.connect(_on_rock_added)
	Sim.start(MATCH_SEED)


func _on_unit_spawned(unit: Dictionary) -> void:
	var view := UNIT_SCENE.instantiate()
	add_child(view)
	view.setup(COLORS[unit.kind], Sim.KINDS[unit.kind].radius)
	view.position = Map.to_world(unit.pos)
	unit_views[unit.id] = view


func _on_rock_added(rock: Dictionary) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = rock.radius
	mesh.top_radius = rock.radius * 0.7
	mesh.height = 1.5
	var material := StandardMaterial3D.new()
	material.albedo_color = ROCK_COLOR
	mesh.material = material
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.position = Map.to_world(rock.pos, 0.75)
	add_child(view)


# --- Drawing ----------------------------------------------------------------

func _process(_delta: float) -> void:
	var alpha := Sim.alpha()
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var drawn_pos: Vector2 = unit.prev_pos.lerp(unit.pos, alpha)
		unit_views[id].position = Map.to_world(drawn_pos)
	_draw_paths()


## Draws the route each selected unit is following, as a line on the ground.
func _draw_paths() -> void:
	var lines: ImmediateMesh = path_lines.mesh
	lines.clear_surfaces()
	for id in selected:
		var unit: Dictionary = Sim.units[id]
		if unit.path.is_empty():
			continue
		lines.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		lines.surface_add_vertex(Map.to_world(unit.pos, 0.1))
		for point in unit.path:
			lines.surface_add_vertex(Map.to_world(point, 0.1))
		lines.surface_end()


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
	Sim.issue_command({
		"type": "move",
		"team": PLAYER_TEAM,
		"ids": selected.duplicate(),
		"target": target,
		"queue": shift,
	})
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
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var dist: float = unit.pos.distance_to(map_point)
		if unit.team == PLAYER_TEAM and dist < Sim.KINDS[unit.kind].radius + 0.4 and dist < best_dist:
			best_id = id
			best_dist = dist
	return best_id


func _units_in_box(box: Rect2) -> Array[int]:
	var result: Array[int] = []
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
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
