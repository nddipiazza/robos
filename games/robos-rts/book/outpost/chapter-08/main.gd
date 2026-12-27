extends Node3D
## Chapter 8: input, selection and drawing. The game itself lives in Sim.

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
const ENEMY_TINT := Color(0.9, 0.15, 0.1)
const PLAYER_TEAM := 1
const ENEMY_TEAM := 2
const MATCH_SEED := 12345
const DRAG_THRESHOLD := 8.0  # pixels the mouse must move before a click becomes a box
const MESSAGE_SECONDS := 2.5
const TRACER_MS := 120       # how long a shot's line stays on screen
const BAR_HEIGHT := 2.4      # how far above the ground health bars float
const MINIMAP_SCALE := 3.0   # minimap pixels per map unit

@onready var camera_rig: CameraRig = $CameraRig
@onready var marker: MeshInstance3D = $Marker
@onready var selection_box: ColorRect = $UI/SelectionBox
@onready var path_lines: MeshInstance3D = $PathLines
@onready var tracers: MeshInstance3D = $Tracers
@onready var ghost: MeshInstance3D = $Ghost
@onready var hud: Label = $UI/Hud
@onready var health_bars: Control = $UI/HealthBars
@onready var minimap: Control = $UI/Minimap
@onready var command_card: HBoxContainer = $UI/CommandCard
@onready var banner: Label = $UI/Banner

var unit_views := {}       # unit id -> the node that draws it
var selected: Array[int] = []
var groups := {}           # number key -> Array[int] of unit ids
var placing := ""          # the building kind waiting for a left-click, or ""
var aiming := false        # true after A, until the next left-click

var _press_pos := Vector2.ZERO
var _left_held := false
var _message := ""
var _message_until := 0
var _shots: Array[Dictionary] = []   # tracers still on screen


func _ready() -> void:
	Sim.unit_spawned.connect(_on_unit_spawned)
	Sim.unit_removed.connect(_on_unit_removed)
	Sim.shot_fired.connect(_on_shot_fired)
	Sim.match_over.connect(_on_match_over)
	Sim.rock_added.connect(_on_rock_added)
	Sim.crystal_added.connect(_on_crystal_added)
	Sim.rejected.connect(_on_rejected)
	health_bars.draw.connect(_draw_health_bars)
	minimap.draw.connect(_draw_minimap)
	minimap.gui_input.connect(_on_minimap_input)
	Sim.start(MATCH_SEED)


func _on_unit_spawned(unit: Dictionary) -> void:
	var scene := BUILDING_SCENE if Sim.is_building(unit) else UNIT_SCENE
	var view := scene.instantiate()
	add_child(view)
	var color: Color = COLORS[unit.kind]
	if unit.team != PLAYER_TEAM:
		color = color.lerp(ENEMY_TINT, 0.6)
	view.setup(color, Defs.KINDS[unit.kind].radius)
	view.position = Map.to_world(unit.pos)
	unit_views[unit.id] = view


## A unit or building died. Forget it everywhere before its node goes.
func _on_unit_removed(id: int) -> void:
	if selected.has(id):
		selected.erase(id)
		set_selection(selected.duplicate())
	for number in groups:
		groups[number].erase(id)
	unit_views[id].queue_free()
	unit_views.erase(id)


func _on_shot_fired(attacker: Dictionary, target: Dictionary) -> void:
	var until := Time.get_ticks_msec() + TRACER_MS
	_shots.append({"from": attacker.pos, "to": target.pos, "until": until})


func _on_match_over(winner: int) -> void:
	banner.text = "Victory!" if winner == PLAYER_TEAM else "Defeat"
	banner.visible = true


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
	_draw_tracers()
	_update_ghost()
	_update_hud()
	health_bars.queue_redraw()
	minimap.queue_redraw()
	Input.set_default_cursor_shape(Input.CURSOR_CROSS if aiming else Input.CURSOR_ARROW)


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


## Each shot is a short line from the shooter to the target that fades fast.
func _draw_tracers() -> void:
	var lines: ImmediateMesh = tracers.mesh
	lines.clear_surfaces()
	var now := Time.get_ticks_msec()
	_shots = _shots.filter(func(shot): return shot.until > now)
	if _shots.is_empty():
		return   # an ImmediateMesh surface can't be empty
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	for shot in _shots:
		lines.surface_add_vertex(Map.to_world(shot.from, 1.0))
		lines.surface_add_vertex(Map.to_world(shot.to, 1.0))
	lines.surface_end()


## A bar over every unit that is hurt or selected: red when nearly dead.
func _draw_health_bars() -> void:
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var full: int = Defs.KINDS[unit.kind].hp
		if unit.hp >= full and not selected.has(id):
			continue
		var above: Vector3 = unit_views[id].position + Vector3.UP * BAR_HEIGHT
		if camera_rig.camera.is_position_behind(above):
			continue
		var center := camera_rig.camera.unproject_position(above)
		var width: float = 16.0 + Defs.KINDS[unit.kind].radius * 16.0
		var bar := Rect2(center.x - width / 2, center.y, width, 5)
		health_bars.draw_rect(bar, Color(0, 0, 0, 0.7))
		var left := float(unit.hp) / full
		bar.size.x *= left
		health_bars.draw_rect(bar, Color.RED.lerp(Color.GREEN, left))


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


## One line about a unit or building: its health and what it is doing.
func _describe(unit: Dictionary) -> String:
	var kind: Dictionary = Defs.KINDS[unit.kind]
	var line := "%s   %d / %d" % [unit.kind.capitalize(), unit.hp, kind.hp]
	if Sim.is_building(unit) and not unit.built:
		line += "   (building, %d%%)" % (Sim.progress_fraction(unit) * 100)
	elif Sim.is_building(unit) and not unit.queue.is_empty():
		line += "   (training %s, %d in queue)" % [unit.queue[0], unit.queue.size()]
	elif unit.cargo > 0:
		line += "   (carrying %d crystal)" % unit.cargo
	return line


## The whole map, small, in the corner: rocks, crystals, every unit as a dot,
## and a white outline around the part the camera can see.
func _draw_minimap() -> void:
	minimap.draw_rect(Rect2(Vector2.ZERO, minimap.size), Color(0.12, 0.17, 0.1))
	for rock in Sim.rocks:
		minimap.draw_circle(rock.pos * MINIMAP_SCALE, rock.radius * MINIMAP_SCALE, ROCK_COLOR)
	for crystal in Sim.crystals:
		minimap.draw_circle(crystal.pos * MINIMAP_SCALE, 2.0, CRYSTAL_COLOR)
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var color := Color.LIME if unit.team == PLAYER_TEAM else Color.RED
		var size := maxf(Defs.KINDS[unit.kind].radius * MINIMAP_SCALE, 2.0)
		minimap.draw_circle(unit.pos * MINIMAP_SCALE, size, color)
	var screen := get_viewport().get_visible_rect().size
	var view := PackedVector2Array()
	for corner in [Vector2.ZERO, Vector2(screen.x, 0), screen, Vector2(0, screen.y), Vector2.ZERO]:
		var seen := camera_rig.screen_to_map(corner).clamp(Vector2.ZERO, Map.SIZE)
		view.append(seen * MINIMAP_SCALE)
	minimap.draw_polyline(view, Color.WHITE)


# --- Input ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and placing != "":
				_place_building(event.position, event.shift_pressed)
			elif event.pressed and aiming:
				_aim_at(event.position, event.shift_pressed)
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
	if placing != "" or aiming:
		placing = ""   # right-click cancels, as in StarCraft
		aiming = false
		return
	if selected.is_empty():
		return
	var target := camera_rig.screen_to_map(screen_pos)
	_order_at(target, shift)
	marker.position = Map.to_world(target)


## The "smart" order for a spot: attack the enemy there, mine the crystal
## there, or else just move there.
func _order_at(target: Vector2, shift: bool) -> void:
	var command := {
		"type": "move",
		"team": PLAYER_TEAM,
		"ids": selected.duplicate(),
		"target": target,
		"queue": shift,
	}
	var enemy := _unit_at(target, ENEMY_TEAM)
	var crystal := _crystal_at(target)
	if enemy != 0:
		command.type = "attack"
		command.enemy = enemy
	elif crystal != -1:
		command.type = "harvest"
		command.crystal = crystal
	Sim.issue_command(command)


## The left-click after A: attack the enemy under the mouse, or, on empty
## ground, attack-move there and fight anything met on the way.
func _aim_at(screen_pos: Vector2, shift: bool) -> void:
	aiming = false
	var target := camera_rig.screen_to_map(screen_pos)
	var command := {
		"type": "attack_move",
		"team": PLAYER_TEAM,
		"ids": selected.duplicate(),
		"target": target,
		"queue": shift,
	}
	var enemy := _unit_at(target, ENEMY_TEAM)
	if enemy != 0:
		command.type = "attack"
		command.enemy = enemy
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


func _unit_at(map_point: Vector2, team := PLAYER_TEAM) -> int:
	var best_id := 0
	var best_dist := INF
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var dist: float = unit.pos.distance_to(map_point)
		if unit.team == team and dist < Defs.KINDS[unit.kind].radius + 0.4 and dist < best_dist:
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
	_fill_command_card()


## One button for each order the first selected unit understands.
## A button does exactly what its key does.
func _fill_command_card() -> void:
	for button in command_card.get_children():
		button.queue_free()
	if selected.is_empty():
		return
	var kind: Dictionary = Defs.KINDS[Sim.units[selected[0]].kind]
	if not kind.building:
		_add_button("A", "Attack")
	for option in kind.builds + kind.trains:
		_add_button(Defs.KINDS[option].hotkey, "%s\n%d" % [option.capitalize(), Defs.KINDS[option].cost])


func _add_button(key: String, label: String) -> void:
	var button := Button.new()
	button.text = "[%s] %s" % [key, label]
	button.custom_minimum_size = Vector2(110, 64)
	button.focus_mode = Control.FOCUS_NONE   # leave the keyboard to the game
	button.pressed.connect(_use_hotkey.bind(key))
	command_card.add_child(button)


## Left-click or drag on the minimap moves the camera there.
## Right-click gives the selected units the same order as on the map.
func _on_minimap_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var map_point: Vector2 = event.position / MINIMAP_SCALE
		if event.button_index == MOUSE_BUTTON_LEFT:
			camera_rig.position = Map.to_world(map_point)
		elif event.button_index == MOUSE_BUTTON_RIGHT and not selected.is_empty():
			_order_at(map_point, event.shift_pressed)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		camera_rig.position = Map.to_world(event.position / MINIMAP_SCALE)


# --- Keys -------------------------------------------------------------------

func _handle_key(event: InputEventKey) -> void:
	if event.keycode == KEY_ESCAPE:
		placing = ""
		aiming = false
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


## The first selected unit decides what a letter key does. A starts aiming
## an attack; a key for a building starts placing it; a key for a unit
## orders it trained.
func _use_hotkey(key: String) -> void:
	var first: Dictionary = Sim.units[selected[0]]
	var kind: Dictionary = Defs.KINDS[first.kind]
	if key == "A" and not kind.building:
		aiming = true
		placing = ""
		return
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
