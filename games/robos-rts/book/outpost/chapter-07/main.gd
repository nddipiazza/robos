extends Node3D
## Chapter 7: input, selection and drawing. The game itself lives in Sim.

const UNIT_SCENE := preload("res://unit.tscn")
const BUILDING_SCENE := preload("res://building.tscn")

const COLORS := {
	"worker": Color(0.95, 0.8, 0.3),
	"soldier": Color(0.35, 0.6, 1.0),
	"base": Color(0.55, 0.6, 0.75),
	"depot": Color(0.45, 0.5, 0.6),
	"barracks": Color(0.4, 0.45, 0.7),
}
const ROCK_COLOR := Color(0.5, 0.47, 0.43)
const CRYSTAL_COLOR := Color(0.3, 0.9, 1.0)
const GHOST_OK := Color(0.3, 1.0, 0.4, 0.4)
const GHOST_BLOCKED := Color(1.0, 0.3, 0.3, 0.4)
const PLAYER_TEAM := 1
const MATCH_SEED := 12345
const DRAG_THRESHOLD := 8.0  # pixels the mouse must move before a click becomes a box
const MESSAGE_SECONDS := 2.5

@onready var camera_rig: CameraRig = $CameraRig
@onready var marker: MeshInstance3D = $Marker
@onready var selection_box: ColorRect = $UI/SelectionBox
@onready var path_lines: MeshInstance3D = $PathLines
@onready var ghost: MeshInstance3D = $Ghost
@onready var hud: Label = $UI/Hud

var unit_views := {}       # unit id -> the node that draws it
var selected: Array[int] = []
var groups := {}           # number key -> Array[int] of unit ids
var placing := ""          # the building kind waiting for a left-click, or ""

var _press_pos := Vector2.ZERO
var _left_held := false
var _message := ""
var _message_until := 0


func _ready() -> void:
	Sim.unit_spawned.connect(_on_unit_spawned)
	Sim.rock_added.connect(_on_rock_added)
	Sim.crystal_added.connect(_on_crystal_added)
	Sim.rejected.connect(_on_rejected)
	Sim.start(MATCH_SEED)


func _on_unit_spawned(unit: Dictionary) -> void:
	var scene := BUILDING_SCENE if Sim.is_building(unit) else UNIT_SCENE
	var view := scene.instantiate()
	add_child(view)
	view.setup(COLORS[unit.kind], Defs.KINDS[unit.kind].radius)
	view.position = Map.to_world(unit.pos)
	unit_views[unit.id] = view


func _on_rock_added(rock: Dictionary) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = rock.radius
	mesh.top_radius = rock.radius * 0.7
	mesh.height = 1.5
	_add_prop(mesh, ROCK_COLOR, Map.to_world(rock.pos, 0.75))


func _on_crystal_added(crystal: Dictionary) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = crystal.radius
	mesh.top_radius = 0.15
	mesh.height = 1.8
	mesh.radial_segments = 5
	_add_prop(mesh, CRYSTAL_COLOR, Map.to_world(crystal.pos, 0.9))


func _add_prop(mesh: PrimitiveMesh, color: Color, where: Vector3) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.position = where
	add_child(view)


func _on_rejected(team: int, reason: String) -> void:
	if team == PLAYER_TEAM:
		_message = reason
		_message_until = Time.get_ticks_msec() + int(MESSAGE_SECONDS * 1000)


# --- Drawing ----------------------------------------------------------------

func _process(_delta: float) -> void:
	var alpha := Sim.alpha()
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var drawn_pos: Vector2 = unit.prev_pos.lerp(unit.pos, alpha)
		unit_views[id].position = Map.to_world(drawn_pos)
		if Sim.is_building(unit):
			unit_views[id].set_built_fraction(1.0 if unit.built else Sim.progress_fraction(unit))
	_draw_paths()
	_update_ghost()
	_update_hud()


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


## While placing a building, a see-through copy follows the mouse:
## green where it fits, red where it doesn't.
func _update_ghost() -> void:
	ghost.visible = placing != ""
	if placing == "":
		return
	var site := camera_rig.screen_to_map(get_viewport().get_mouse_position())
	var radius: float = Defs.KINDS[placing].radius
	ghost.position = Map.to_world(site, 0.5)
	ghost.scale = Vector3(radius, 1.0, radius)
	var fits := Sim.site_is_clear(placing, site, _nearest_worker(site))
	ghost.mesh.material.albedo_color = GHOST_OK if fits else GHOST_BLOCKED


func _update_hud() -> void:
	var me: Dictionary = Sim.players[PLAYER_TEAM]
	var text := "Crystal %d      Supply %d / %d" % [me.crystal, me.supply_used, me.supply_cap]
	if not selected.is_empty():
		text += "\n" + _describe(Sim.units[selected[0]])
	if Time.get_ticks_msec() < _message_until:
		text += "\n" + _message
	hud.text = text


## One line about a unit or building, and the keys that give it orders.
func _describe(unit: Dictionary) -> String:
	var kind: Dictionary = Defs.KINDS[unit.kind]
	var line: String = unit.kind.capitalize()
	if Sim.is_building(unit) and not unit.built:
		line += " (building, %d%%)" % (Sim.progress_fraction(unit) * 100)
	elif Sim.is_building(unit) and not unit.queue.is_empty():
		line += " (training %s, %d in queue)" % [unit.queue[0], unit.queue.size()]
	elif unit.cargo > 0:
		line += " (carrying %d crystal)" % unit.cargo
	for option in kind.builds + kind.trains:
		var cost: int = Defs.KINDS[option].cost
		line += "     [%s] %s %d" % [Defs.KINDS[option].hotkey, option.capitalize(), cost]
	return line


# --- Input ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and placing != "":
				_place_building(event.position, event.shift_pressed)
			elif event.pressed:
				_press_pos = event.position
				_left_held = true
			elif _left_held:
				_left_held = false
				_finish_left_click(event.position, event.shift_pressed)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_right_click(event.position, event.shift_pressed)
	elif event is InputEventMouseMotion and _left_held:
		_update_box(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event)


func _right_click(screen_pos: Vector2, shift: bool) -> void:
	if placing != "":
		placing = ""   # right-click cancels placement, as in StarCraft
		return
	if selected.is_empty():
		return
	var target := camera_rig.screen_to_map(screen_pos)
	var command := {
		"type": "move",
		"team": PLAYER_TEAM,
		"ids": selected.duplicate(),
		"target": target,
		"queue": shift,
	}
	var crystal := _crystal_at(target)
	if crystal != -1:
		command.type = "harvest"
		command.crystal = crystal
	Sim.issue_command(command)
	marker.position = Map.to_world(target)


func _crystal_at(map_point: Vector2) -> int:
	for crystal in Sim.crystals:
		if crystal.pos.distance_to(map_point) < crystal.radius + 0.4:
			return crystal.id
	return -1


func _place_building(screen_pos: Vector2, shift: bool) -> void:
	var site := camera_rig.screen_to_map(screen_pos)
	var builder := _nearest_worker(site)
	if builder != 0:
		Sim.issue_command({
			"type": "build",
			"team": PLAYER_TEAM,
			"ids": [builder],
			"kind": placing,
			"target": site,
			"queue": shift,
		})
	if not shift:
		placing = ""   # hold Shift to place several


## The selected worker closest to a building site, or 0 if none is selected.
func _nearest_worker(site: Vector2) -> int:
	var best_id := 0
	var best_dist := INF
	for id in selected:
		var unit: Dictionary = Sim.units[id]
		if unit.kind == "worker" and unit.pos.distance_to(site) < best_dist:
			best_id = id
			best_dist = unit.pos.distance_to(site)
	return best_id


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
		if unit.team == PLAYER_TEAM and dist < Defs.KINDS[unit.kind].radius + 0.4 and dist < best_dist:
			best_id = id
			best_dist = dist
	return best_id


## Box selection picks units only, never buildings, as in StarCraft.
func _units_in_box(box: Rect2) -> Array[int]:
	var result: Array[int] = []
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var screen_pos := camera_rig.camera.unproject_position(Map.to_world(unit.pos))
		if unit.team == PLAYER_TEAM and not Sim.is_building(unit) and box.has_point(screen_pos):
			result.append(id)
	return result


func set_selection(ids: Array[int]) -> void:
	for id in selected:
		unit_views[id].set_selected(false)
	selected = ids
	for id in selected:
		unit_views[id].set_selected(true)


# --- Keys -------------------------------------------------------------------

func _handle_key(event: InputEventKey) -> void:
	if event.keycode == KEY_ESCAPE:
		placing = ""
	elif event.keycode >= KEY_1 and event.keycode <= KEY_9:
		_handle_group_key(event)
	elif not selected.is_empty():
		_use_hotkey(OS.get_keycode_string(event.keycode))


func _handle_group_key(event: InputEventKey) -> void:
	var number: int = event.keycode - KEY_0
	if event.ctrl_pressed:
		groups[number] = selected.duplicate()
	elif groups.has(number):
		set_selection(groups[number].duplicate())


## The first selected unit decides what a letter key does. A key for a
## building starts placing it; a key for a unit orders it trained.
func _use_hotkey(key: String) -> void:
	var first: Dictionary = Sim.units[selected[0]]
	var kind: Dictionary = Defs.KINDS[first.kind]
	for option in kind.builds:
		if Defs.KINDS[option].hotkey == key:
			placing = option
	for option in kind.trains:
		if Defs.KINDS[option].hotkey == key:
			Sim.issue_command({
				"type": "train",
				"team": PLAYER_TEAM,
				"ids": selected.duplicate(),
				"kind": option,
				"queue": false,
			})
