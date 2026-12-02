extends Control

# Campaign stations live in their own world, independently of a paused battle.
const Models = preload("res://scripts/RTSModels.gd")
const TerrainGrid = preload("res://scripts/engine/RTSTerrainGrid.gd")
const ACCENT := Color("#7ddddd")
const STATIONS := {
	"cantina": [["vale", "Captain Vale", "Talk", Vector3(-4.1, 1.7, 0.9)],
		["operations", "Job Board", "Choose an operation", Vector3(0.0, 1.4, -0.4)],
		["quartermaster", "Quartermaster", "Talk", Vector3(4.2, 1.7, 0.5)],
		["dispatch", "Communications", "Contact Dispatch", Vector3(-5.4, 2.7, -3.0)]],
	"bridge": [["vale", "Captain Vale", "Talk", Vector3(-4.6, 1.7, 0.3)],
		["operations", "Star Map", "Choose an operation", Vector3(0.0, 1.4, -0.7)],
		["dispatch", "Flight Officer", "Talk to Dispatch", Vector3(4.5, 1.7, 0.3)],
		["archive", "Mission Archive", "Replay an operation", Vector3(5.7, 2.4, -3.0)]],
	"hangar": [["quartermaster", "Quartermaster", "Talk", Vector3(-4.6, 1.7, 1.2)],
		["roster", "Deployment Bay", "Inspect your units", Vector3(1.5, 1.4, -0.6)],
		["operations", "Flight Terminal", "Choose an operation", Vector3(5.1, 1.5, 1.0)]],
	"armory": [["quartermaster", "Quartermaster", "Talk", Vector3(-4.5, 1.7, 0.8)],
		["refits", "Equipment Bench", "Purchase permanent refits", Vector3(0.4, 1.4, 0.0)],
		["roster", "Armor Rack", "Inspect your units", Vector3(4.6, 2.1, -0.9)]],
	"lab": [["brood", "Brood Specimen", "Review research", Vector3(-3.7, 1.5, 0.5)],
		["scientist", "Science Officer", "Talk", Vector3(0.0, 1.7, -1.7)],
		["concord", "Concord Relic", "Review research", Vector3(3.7, 1.5, 0.5)]],
}

signal station_selected(id: String)

var room := ""
var selected := ""
var preview_mission := ""
var elapsed := 0.0
var _viewport: SubViewport
var _camera: Camera3D
var _world: Node3D
var _markers: Control
var _targets: Dictionary = {}
var _crew: Array[Dictionary] = []
var _rotors: Array[Node3D] = []
var _showcase: Node3D
var _showcase_position := Vector3.ZERO
var _camera_home := Vector3(0.0, 5.5, 14.6)
var _look_home := Vector3(0, 1.9, -0.8)
var _camera_goal := Vector3.ZERO
var _look_goal := Vector3.ZERO
var _look_current := Vector3.ZERO
var _transition: ColorRect
var _ambient: AudioStreamPlayer
var _interactive := true
var _map_model: Node3D
var _briefing: Node3D

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var image := SubViewportContainer.new()
	image.stretch = true
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(image)
	image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(1920, 1080)
	_viewport.own_world_3d = true
	_viewport.handle_input_locally = false
	_viewport.gui_disable_input = true
	image.add_child(_viewport)
	_camera = Camera3D.new()
	_camera.fov = 49
	_camera.near = 0.1
	_camera.far = 160
	_viewport.add_child(_camera)
	_markers = Control.new()
	_markers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_markers)
	_markers.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_transition = ColorRect.new()
	_transition.color = Color("#05090e")
	_transition.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_transition)
	_transition.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ambient = AudioStreamPlayer.new()
	_ambient.bus = "SFX"
	_ambient.volume_db = -33
	add_child(_ambient)
	visibility_changed.connect(_update_activity)
	_update_activity()

func enter(next_room: String, completed: Array, upgrades: Array) -> void:
	if room == next_room and is_instance_valid(_world):
		return_to_room()
		return
	room = next_room
	selected = ""
	preview_mission = ""
	_crew.clear()
	_rotors.clear()
	_targets.clear()
	_showcase = null
	_map_model = null
	_briefing = null
	for child in _markers.get_children():
		_markers.remove_child(child)
		child.queue_free()
	if is_instance_valid(_world):
		_viewport.remove_child(_world)
		_world.queue_free()
	_world = Node3D.new()
	_viewport.add_child(_world)
	if DisplayServer.get_name() != "headless":
		_environment()
		_room_geometry()
		match room:
			"cantina":
				_cantina()
			"bridge":
				_bridge(completed.size())
			"hangar":
				_hangar()
			"armory":
				_armory(upgrades)
			"lab":
				_lab()
	for station in STATIONS.get(room, []):
		if station[0] == "archive" and completed.is_empty():
			continue
		_add_target(station)
	_camera.position = _camera_home + Vector3(0, 0.1, 0.5)
	_look_current = _look_home
	_camera_goal = _camera_home
	_look_goal = _look_home
	_camera.look_at(_look_current)
	_transition.modulate.a = 1.0
	create_tween().tween_property(_transition, "modulate:a", 0.0, 0.55)
	_interactive = true
	_markers.show()
	_update_activity()

func focus_station(id: String) -> void:
	selected = id
	_interactive = false
	_markers.hide()
	var target: Vector3 = _targets[id].point if _targets.has(id) else Vector3.ZERO
	# Keep the person or equipment in the open center between the station panels.
	_look_goal = Vector3(target.x, 1.7, target.z)
	_camera_goal = _look_goal + Vector3(0.5, 2.5, 8.5)
	RTSAudio.play_ui("ui_select", -5)

func return_to_room() -> void:
	selected = ""
	_interactive = true
	if is_instance_valid(_markers):
		_markers.show()
	_camera_goal = _camera_home
	_look_goal = _look_home
	if is_instance_valid(_map_model):
		_map_model.show()
	if is_instance_valid(_briefing):
		_briefing.hide()

func preview_operation(id: String) -> void:
	preview_mission = id
	if not is_instance_valid(_map_model):
		return
	if is_instance_valid(_briefing):
		_world.remove_child(_briefing)
		_briefing.queue_free()
	_map_model.hide()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scenarios/%s.json" % id))
	var map: Dictionary = data.map
	var dimensions := Vector2i(map.width, map.height)
	var terrain := TerrainGrid.new()
	var has_grid := terrain.load_grid(map.get("terrain_grid", ""), dimensions)
	var outlines: Array[PackedVector2Array] = []
	for outline in map.get("ground_regions", []):
		var polygon := PackedVector2Array()
		for point in outline:
			polygon.append(Vector2(point[0], point[1]))
		outlines.append(polygon)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var resolution := 32
	var step := Vector2(dimensions) / resolution
	for z in resolution:
		for x in resolution:
			var point := Vector2(x + 0.5, z + 0.5) * step
			var flags := terrain.cell_at(mini(int(point.x), dimensions.x - 1), mini(int(point.y), dimensions.y - 1)) if has_grid else 0
			if flags == TerrainGrid.WATER:
				continue
			if not outlines.is_empty() and not outlines.any(func(polygon): return Geometry2D.is_point_in_polygon(point, polygon)):
				continue
			var elevation := terrain.elevation_at(point) if has_grid else 0.0
			var height := elevation * 0.08
			var ink := Color("#8ce5df") if flags == TerrainGrid.CLIFF else Color("#398c9c")
			if (x + z) % 2 == 0:
				ink = ink.lightened(0.16)
			var origin := Vector3((float(x) / resolution - 0.5) * 3.6, height, (float(z) / resolution - 0.5) * 3.6)
			var span := 3.6 / resolution * 0.93
			for offset in [Vector3.ZERO, Vector3(span, 0, span), Vector3(span, 0, 0),
					Vector3.ZERO, Vector3(0, 0, span), Vector3(span, 0, span)]:
				surface.set_color(ink)
				surface.add_vertex(origin + offset)
	_briefing = Node3D.new()
	_briefing.position = _map_model.position + Vector3(0, -0.25, 0)
	_world.add_child(_briefing)
	var map_mesh := MeshInstance3D.new()
	map_mesh.mesh = surface.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	map_mesh.material_override = material
	_briefing.add_child(map_mesh)

func show_unit(type: String, refit: String = "") -> void:
	if not is_instance_valid(_world) or DisplayServer.get_name() == "headless":
		return
	if is_instance_valid(_showcase):
		_world.remove_child(_showcase)
		_showcase.queue_free()
	_showcase = _game_model(type, _showcase_position, 2.3 if room != "hangar" else 3.0)
	_showcase.rotation.y = -0.65
	if not refit.is_empty():
		Models.add_upgrade_detail(_showcase.get_child(0), refit, 1)

func target_state() -> Array:
	var result := []
	for id in _targets:
		var entry: Dictionary = _targets[id]
		var button: Button = entry.button
		result.append({"id": id, "title": entry.title, "position": [
			button.position.x + button.size.x * 0.5, button.position.y + button.size.y * 0.5]})
	return result

func _update_activity() -> void:
	var active := is_visible_in_tree() and not room.is_empty()
	set_process(active)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	_viewport.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	if DisplayServer.get_name() == "headless":
		return
	if active and not _ambient.playing:
		if _ambient.stream == null:
			_ambient.stream = _room_tone()
		_ambient.play()
	_ambient.stream_paused = not active

func _room_tone() -> AudioStreamWAV:
	var rate := 22050
	var samples := rate * 4
	var bytes := PackedByteArray()
	bytes.resize(samples * 2)
	for index in samples:
		var time := float(index) / rate
		var value := sin(TAU * 55 * time) * 0.23 + sin(TAU * 82.5 * time) * 0.09 + sin(TAU * 110 * time) * 0.035
		bytes.encode_s16(index * 2, roundi(value * 32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = bytes
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = samples
	return stream

func _process(delta: float) -> void:
	elapsed += delta
	var weight := 1.0 - exp(-delta * 4.0)
	_camera.position = _camera.position.lerp(_camera_goal, weight)
	_look_current = _look_current.lerp(_look_goal, weight)
	var breath := Vector3(sin(elapsed * 0.23) * 0.035, cos(elapsed * 0.19) * 0.025, 0)
	_camera.look_at(_look_current + breath)
	for person in _crew:
		person.body.rotation.z = sin(elapsed * 0.7 + person.phase) * 0.012
		person.body.rotation.y = -PI * 0.45 + sin(elapsed * 0.32 + person.phase) * 0.035
		person.body.position.y = person.base.y + sin(elapsed * 1.4 + person.phase) * 0.012
	for rotor in _rotors:
		rotor.rotate_y(delta * 0.12)
	if is_instance_valid(_showcase) and selected == "roster":
		_showcase.rotate_y(delta * 0.13)
	if _interactive:
		for id in _targets:
			var entry: Dictionary = _targets[id]
			var point := _camera.unproject_position(entry.point)
			var viewport_scale := size / Vector2(_viewport.size)
			entry.button.position = point * viewport_scale - entry.button.size * 0.5

func _add_target(station: Array) -> void:
	var button := Button.new()
	button.tooltip_text = station[2]
	var person: bool = station[0] in ["vale", "quartermaster", "dispatch", "scientist"] and not (room == "cantina" and station[0] == "dispatch")
	button.custom_minimum_size = Vector2(220, 230 if person else 130)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", Color("#e0f1ef"))
	button.add_theme_color_override("font_hover_color", Color("#ffffff"))
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.07, 0.0)
	style.content_margin_left = 12
	style.content_margin_right = 12
	button.add_theme_stylebox_override("normal", style)
	var highlighted := style.duplicate() as StyleBoxFlat
	highlighted.bg_color = Color(0.16, 0.4, 0.45, 0.14)
	highlighted.border_color = Color("#9ae8df")
	highlighted.border_width_bottom = 2
	button.add_theme_stylebox_override("hover", highlighted)
	button.add_theme_stylebox_override("focus", highlighted)
	_markers.add_child(button)
	var caption := Label.new()
	caption.text = station[1]
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 21)
	caption.add_theme_color_override("font_color", Color("#e0f1ef"))
	caption.add_theme_color_override("font_shadow_color", Color.BLACK)
	caption.add_theme_constant_override("shadow_offset_x", 2)
	caption.add_theme_constant_override("shadow_offset_y", 2)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(caption)
	caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	caption.offset_top = -35
	caption.offset_bottom = 0
	var id: String = station[0]
	button.pressed.connect(func(): station_selected.emit(id))
	_targets[id] = {"button": button, "point": station[3], "title": station[1]}

func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#080e15")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#7c9eae")
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var atmosphere := WorldEnvironment.new()
	atmosphere.environment = env
	_world.add_child(atmosphere)
	_light(Vector3(-4, 5, 5), Color("#ffd8a4"), 1.25, 18)
	_light(Vector3(5, 5, 0), Color("#7fcbf4"), 0.85, 16)
	_light(Vector3(0, 1.6, -2), Color("#66d8dd"), 0.8, 9)

func _light(at: Vector3, color: Color, energy: float, radius: float) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.light_energy = energy
	light.omni_range = radius
	light.shadow_enabled = true
	light.shadow_bias = 0.03
	_world.add_child(light)

func _metal() -> Material:
	return Models.mat("campaign_room_steel", Color("#44515a"), Color.BLACK, 1.0, 0.35, 0.45)

func _dark() -> Material:
	return Models.mat("campaign_room_dark", Color("#101b24"), Color.BLACK, 1.0, 0.48, 0.54)

func _glow(color := ACCENT) -> Material:
	return Models.mat("campaign_room_glow_" + color.to_html(), color.darkened(0.2), color, 1.4, 0.1, 0.35)

func _room_geometry() -> void:
	# The original room artwork forms the deep set behind the modeled foreground.
	var backdrop := StandardMaterial3D.new()
	backdrop.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	backdrop.albedo_texture = load("res://assets/ui/campaign-%s.webp" % room)
	backdrop.albedo_color = Color("#cbd0d2")
	Models.quad(_world, Vector2(72, 40.5), backdrop, Vector3(0, 4.2, -16))

func _crew_member(id: String, point: Vector3, color: Color) -> void:
	var type: String = {"vale": "captain_vale", "quartermaster": "pioneer",
		"dispatch": "shade_rook", "scientist": "triage_specialist"}[id]
	var actor := _game_model(type, point, 2.8)
	actor.rotation.y = -PI * 0.45
	var tint := Models.mat("campaign_staff_" + id, color, color, 0.12, 0.3, 0.55)
	if id != "vale":
		for part in actor.find_children("*Surf_TEAM*", "MeshInstance3D", true, false):
			part.material_override = tint
	_crew.append({"id": id, "body": actor, "phase": float(_crew.size()) * 1.7, "base": point})

func _console(point: Vector3, color := ACCENT) -> void:
	Models.box(_world, Vector3(1.9, 0.9, 0.9), _metal(), point + Vector3(0, 0.45, 0))
	Models.box(_world, Vector3(2.05, 0.12, 1.25), _dark(), point + Vector3(0, 0.95, 0), Vector3(16, 0, 0))
	Models.box(_world, Vector3(1.55, 0.018, 0.65), _glow(color), point + Vector3(0, 1.03, -0.1), Vector3(16, 0, 0))
	for index in 6:
		Models.box(_world, Vector3(0.15, 0.03, 0.08), _glow(), point + Vector3(-0.6 + index * 0.23, 1.02, 0.43))

func _hologram(point: Vector3, progress: int) -> void:
	Models.cyl(_world, 1.5, 1.7, 0.9, _metal(), point + Vector3(0, 0.45, 0), Vector3.ZERO, 32)
	Models.ring(_world, 1.2, 1.42, _glow(), point + Vector3(0, 0.96, 0))
	var orbit := Node3D.new()
	orbit.position = point + Vector3(0, 1.6, 0)
	_world.add_child(orbit)
	_map_model = orbit
	_rotors.append(orbit)
	var glass := Models.mat("campaign_hologram", Color("#57b9d3"), Color("#42afdb"), 0.9, 0, 0.4, 0.38)
	Models.sph(orbit, 0.65, glass, Vector3.ZERO, Vector3.ONE, 24)
	for index in 6:
		var angle := TAU * index / 6.0
		var orbit_point := Vector3(cos(angle) * 1.25, sin(index * 1.7) * 0.25, sin(angle) * 1.25)
		Models.sph(orbit, 0.065, _glow(Color("#ecbc68") if index < progress else ACCENT), orbit_point)
		Models.box(orbit, Vector3(0.04, 0.3, 0.04), _glow(), orbit_point - Vector3(0, 0.16, 0))
	_light(point + Vector3(0, 1.5, 0), ACCENT, 0.7, 5)

func _cantina() -> void:
	_crew_member("vale", Vector3(-4.1, 0, 0.9), Color("#8c754b"))
	_crew_member("quartermaster", Vector3(4.2, 0, 0.5), Color("#68736b"))
	Models.box(_world, Vector3(5.5, 1.25, 1.1), _metal(), Vector3(4.4, 0.65, -1.8))
	Models.box(_world, Vector3(5.8, 0.15, 1.4), Models.mat("campaign_bar_top", Color("#6a4631")), Vector3(4.4, 1.35, -1.8))
	for index in 9:
		var point := Vector3(2.3 + index * 0.5, 1.65, -1.7)
		Models.cyl(_world, 0.07, 0.1, 0.45, _glow(Color("#9a794b")), point)
		Models.cyl(_world, 0.045, 0.065, 0.2, _metal(), point + Vector3(0, 0.3, 0))
	_hologram(Vector3(0, 0, -0.4), 1)
	_console(Vector3(-5.4, 1.15, -3.0))
	for x in [-2.3, 2.3]:
		Models.cyl(_world, 0.36, 0.36, 0.16, _metal(), Vector3(x, 0.92, 1))
		Models.cyl(_world, 0.08, 0.12, 0.85, _metal(), Vector3(x, 0.45, 1))

func _bridge(progress: int) -> void:
	_hologram(Vector3(0, 0, -0.7), progress)
	_crew_member("vale", Vector3(-4.6, 0, 0.3), Color("#8c754b"))
	_crew_member("dispatch", Vector3(4.5, 0, 0.3), Color("#385d75"))
	_console(Vector3(-4.7, 0, -1.5))
	_console(Vector3(4.7, 0, -1.5))
	_console(Vector3(5.7, 1.0, -3.0), Color("#cab984"))

func _hangar() -> void:
	_crew_member("quartermaster", Vector3(-4.6, 0, 1.2), Color("#68736b"))
	_console(Vector3(5.1, 0, 1))
	_showcase_position = Vector3(1.5, 0.2, -0.6)
	show_unit("rampart_transport")
	for x in [-2.1, 5.1]:
		for z in range(-3, 3):
			Models.box(_world, Vector3(0.09, 0.02, 0.8), _glow(Color("#d49f50")), Vector3(x, 0.01, z))
	Models.box(_world, Vector3(7.5, 0.15, 4.5), _metal(), Vector3(1.5, -0.02, -0.6))

func _armory(upgrades: Array) -> void:
	_crew_member("quartermaster", Vector3(-4.5, 0, 0.8), Color("#68736b"))
	Models.box(_world, Vector3(4.2, 0.3, 1.8), _metal(), Vector3(0.4, 1.0, 0))
	for x in [-1.3, 2.1]:
		Models.box(_world, Vector3(0.25, 1.0, 1.3), _dark(), Vector3(x, 0.5, 0))
	_showcase_position = Vector3(4.6, 0.2, -0.9)
	show_unit("rifleman")
	Models.box(_world, Vector3(2.5, 0.15, 2.5), _metal(), _showcase_position)
	Models.ring(_world, 0.95, 1.1, _glow(), _showcase_position + Vector3(0, 0.1, 0))
	_showcase = null
	_showcase_position = Vector3(0.4, 1.16, 0)
	Models.box(_world, Vector3(1.0, 0.2, 0.5), _dark(), Vector3(-0.3, 1.22, 0.2))
	Models.cyl(_world, 0.08, 0.08, 0.9, _metal(), Vector3(0.6, 1.22, 0.2), Vector3(0, 0, 90))
	for index in mini(6, upgrades.size()):
		Models.box(_world, Vector3(0.15, 0.07, 0.12), _glow(Color("#e2b66c")), Vector3(-0.9 + index * 0.36, 1.19, 0.7))
	_console(Vector3(0.4, 0, -1.7))

func _lab() -> void:
	_crew_member("scientist", Vector3(0, 0, -1.7), Color("#a8b6b1"))
	for x in [-3.7, 3.7]:
		Models.cyl(_world, 1.2, 1.3, 0.85, _metal(), Vector3(x, 0.43, 0.5), Vector3.ZERO, 32)
		Models.ring(_world, 1.0, 1.18, _glow(Color("#88c879") if x < 0 else ACCENT), Vector3(x, 0.9, 0.5))
		var glass := Models.mat("campaign_specimen_glass", Color("#6daab4"), Color("#68abb9"), 0.12, 0.1, 0.3, 0.12)
		Models.cyl(_world, 1.0, 1.0, 2.4, glass, Vector3(x, 2.1, 0.5), Vector3.ZERO, 32)
		Models.ring(_world, 1.0, 1.18, _metal(), Vector3(x, 3.3, 0.5))
	var specimen := _game_model("skitterling", Vector3(-3.7, 1.0, 0.5), 1.05)
	_rotors.append(specimen)
	var relic := Node3D.new()
	relic.position = Vector3(3.7, 2, 0.5)
	_world.add_child(relic)
	Models.cone(relic, 0.55, 1.4, _glow(), Vector3(0, 0.4, 0), Vector3.ZERO, 5)
	Models.cone(relic, 0.55, 0.7, _glow(), Vector3(0, -0.65, 0), Vector3(180, 0, 0), 5)
	_rotors.append(relic)
	_light(Vector3(-3.7, 1.7, 0.5), Color("#83bc6d"), 1.2, 5)
	_light(Vector3(3.7, 1.7, 0.5), ACCENT, 1.2, 5)

func _game_model(type: String, point: Vector3, height: float) -> Node3D:
	var model := Models.build(type, 1 if type != "skitterling" else 2)
	var bounds: Array = []
	_model_bounds(model, Transform3D.IDENTITY, bounds)
	var stand := Node3D.new()
	_world.add_child(stand)
	stand.position = point
	stand.add_child(model)
	var shadow := Models.mat("campaign_contact_shadow", Color("#050a10"), Color.BLACK, 1, 0, 1, 0.32)
	Models.sph(stand, 0.9, shadow, Vector3(0, 0.02, 0), Vector3(1.2, 0.02, 0.45))
	if not bounds.is_empty():
		var box: AABB = bounds[0]
		var scale_factor := height / maxf(box.size.y, 0.1)
		model.scale *= scale_factor
		model.position = Vector3(-box.get_center().x, -box.position.y, -box.get_center().z) * scale_factor
	return stand

func _model_bounds(node: Node3D, transform: Transform3D, bounds: Array) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var box: AABB = transform * node.mesh.get_aabb()
		if bounds.is_empty():
			bounds.append(box)
		else:
			bounds[0] = bounds[0].merge(box)
	for child in node.get_children():
		if child is Node3D:
			_model_bounds(child, transform * child.transform, bounds)
