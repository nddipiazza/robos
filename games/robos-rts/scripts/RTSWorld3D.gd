extends Node3D

# Mirrors SimEngine's map and entities. All motion and effects here are visual.
const Models = preload("res://scripts/RTSModels.gd")
const PRESENTATION_PATH := "res://config/world-presentation.json"
const CRYSTAL_FIELD := "crystal_field"
const BASALT := "basalt"
const LANTERN_TEMPLE := "lantern_temple"
const PROJECTION_PASSES := 3
const RAY_PARALLEL_EPSILON := 0.0001
const MIN_WALL_EDGE_SQUARED := 0.0001

enum EffectKind { BURST, SCORCH, BEAM }

var camera_3d: Camera3D
var dir_light: DirectionalLight3D
var world_env: WorldEnvironment

var terrain_root: Node3D
var decor_root: Node3D
var resources_root: Node3D
var units_root: Node3D
var fx_root: Node3D

var unit_nodes: Dictionary = {} # Unit tag -> visual root.
var resource_nodes: Dictionary = {} # Resource tag -> visual root.
var active_fx: Array[Dictionary] = []
var cam_height: float
var anim_time := 0.0
var sync_ms := 0.0

var _camera_settings: Dictionary
var _lighting: Dictionary
var _materials: Dictionary
var _terrain: Dictionary
var _decor: Dictionary
var _resources: Dictionary
var _units: Dictionary
var _effects: Dictionary
var _batching: Dictionary
var _focus_inset: Vector2
var _camera_z_per_height: float
var _material_cache: Dictionary = {}
var _last_position: Dictionary = {} # Unit tag -> position at the last visible update.
var _unit_mesh_cache: Dictionary = {} # Unit type and owner -> shared mesh parts.
var _unit_batches: Dictionary = {} # Unit type and owner -> MultiMesh instances.
var _own_ring: StandardMaterial3D
var _foe_ring: StandardMaterial3D


func _ready() -> void:
	if not _load_presentation():
		return
	_setup_lighting()
	_setup_camera()
	terrain_root = _add_layer("TerrainRoot")
	decor_root = _add_layer("DecorRoot")
	resources_root = _add_layer("ResourcesRoot")
	units_root = _add_layer("UnitsRoot")
	fx_root = _add_layer("FXRoot")
	_own_ring = _solid_material("ring_own")
	_foe_ring = _solid_material("ring_foe")

	SimEngine.scenario_loaded.connect(_on_scenario_loaded)
	SimEngine.projectile_fired.connect(_on_projectile_fired)
	SimEngine.unit_phased.connect(_on_unit_phased)
	SimEngine.unit_destroyed.connect(_on_unit_destroyed)
	SimEngine.paused_step.connect(_on_paused_step)
	_rebuild_static_3d_map()


func _load_presentation() -> bool:
	var file := FileAccess.open(PRESENTATION_PATH, FileAccess.READ)
	if file == null:
		push_error("Cannot open world presentation settings at %s: %s" % [
			PRESENTATION_PATH, error_string(FileAccess.get_open_error())
		])
		return false

	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("%s:%d: %s" % [PRESENTATION_PATH, json.get_error_line(), json.get_error_message()])
		return false
	if not json.data is Dictionary:
		push_error("%s must contain a JSON object" % PRESENTATION_PATH)
		return false

	var settings: Dictionary = json.data
	for section in ["camera", "lighting", "materials", "terrain", "decor", "resources", "units", "effects", "batching"]:
		if not settings.get(section) is Dictionary:
			push_error("%s requires a '%s' object" % [PRESENTATION_PATH, section])
			return false

	_camera_settings = settings.camera
	_lighting = settings.lighting
	_materials = settings.materials
	_terrain = settings.terrain
	_decor = settings.decor
	_resources = settings.resources
	_units = settings.units
	_effects = settings.effects
	_batching = settings.batching
	return true


func _add_layer(layer_name: String) -> Node3D:
	var layer := Node3D.new()
	layer.name = layer_name
	add_child(layer)
	return layer


func _setup_lighting() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(_lighting.background)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(_lighting.ambient_color)
	environment.ambient_light_energy = _lighting.ambient_energy
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = _lighting.exposure
	world_env = WorldEnvironment.new()
	world_env.environment = environment
	add_child(world_env)

	dir_light = DirectionalLight3D.new()
	dir_light.rotation_degrees = _vector3(_lighting.sun_rotation_degrees)
	dir_light.light_color = Color(_lighting.sun_color)
	dir_light.light_energy = _lighting.sun_energy
	dir_light.shadow_enabled = _lighting.sun_shadows
	dir_light.shadow_bias = _lighting.shadow_bias
	dir_light.shadow_blur = _lighting.shadow_blur
	add_child(dir_light)


# Camera and coordinate conversion

func _setup_camera() -> void:
	var pitch: float = _camera_settings.pitch_degrees
	# Ground-plane focus is this many units ahead per unit of camera height.
	_camera_z_per_height = 1.0 / tan(deg_to_rad(pitch))
	_focus_inset = Vector2(_camera_settings.focus_inset[0], _camera_settings.focus_inset[1])
	cam_height = _camera_settings.initial_height
	camera_3d = Camera3D.new()
	camera_3d.fov = _camera_settings.field_of_view_degrees
	camera_3d.near = _camera_settings.near_clip
	camera_3d.far = _camera_settings.far_clip
	camera_3d.rotation_degrees.x = -pitch
	camera_3d.current = true
	add_child(camera_3d)
	set_focus(_map_size() * 0.5, cam_height)


func get_focus() -> Vector2:
	if camera_3d == null:
		return Vector2.ZERO
	var position_3d := camera_3d.position
	return Vector2(position_3d.x, position_3d.z - position_3d.y * _camera_z_per_height)


func set_focus(focus: Vector2, height: float = -1.0) -> void:
	if camera_3d == null:
		return
	if height > 0.0:
		cam_height = clampf(height, _camera_settings.min_height, _camera_settings.max_height)
	dir_light.directional_shadow_max_distance = maxf(
		_lighting.min_shadow_distance, cam_height * _lighting.shadow_height_multiplier
	)
	var max_focus := (_map_size() - _focus_inset).max(_focus_inset)
	var clamped_focus := focus.clamp(_focus_inset, max_focus)
	camera_3d.position = _at_height(clamped_focus, cam_height)
	camera_3d.position.z += cam_height * _camera_z_per_height


func pan(delta_world: Vector2) -> void:
	set_focus(get_focus() + delta_world)


func zoom_by(step: float) -> void:
	set_focus(get_focus(), cam_height + step)


func world_to_screen(world_position: Vector2, y_offset: float = 0.0) -> Vector2:
	return camera_3d.unproject_position(_at_terrain(world_position, y_offset))


func screen_to_world(screen_position: Vector2) -> Vector2:
	var ray_origin := camera_3d.project_ray_origin(screen_position)
	var ray_direction := camera_3d.project_ray_normal(screen_position)
	if absf(ray_direction.y) < RAY_PARALLEL_EPSILON:
		return Vector2(ray_origin.x, ray_origin.z)

	# First intersect the ground plane, then refine against the height at the
	# hit point. Repeating the projection helps on raised terrain and ramps.
	var hit := Vector2.ZERO
	var elevation := 0.0
	for _pass in range(PROJECTION_PASSES):
		var distance := (elevation - ray_origin.y) / ray_direction.y
		var point := ray_origin + ray_direction * distance
		hit = Vector2(point.x, point.z)
		elevation = SimEngine.get_elevation_at(hit)
	return hit


func _visibility_radius_squared() -> float:
	# Include edge shadows and tall models when culling units and effects.
	var radius: float = cam_height * _camera_settings.visibility_height_multiplier + _camera_settings.visibility_margin
	return radius * radius


func _effect_near_view(position_2d: Vector2) -> bool:
	return get_focus().distance_squared_to(position_2d) <= _visibility_radius_squared()


# Shared render primitives. Simulation (x, y) maps to Godot (x, height, z).

func _map_size() -> Vector2:
	return Vector2(SimEngine.map_width, SimEngine.map_height)


func _at_height(position_2d: Vector2, height: float) -> Vector3:
	return Vector3(position_2d.x, height, position_2d.y)


func _at_terrain(position_2d: Vector2, offset: float = 0.0) -> Vector3:
	return _at_height(position_2d, SimEngine.get_elevation_at(position_2d) + offset)


func _vector3(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


func _rgba(values: Array) -> Color:
	return Color(values[0], values[1], values[2], values[3])


func _random_range(rng: RandomNumberGenerator, limits: Array) -> float:
	return rng.randf_range(limits[0], limits[1])


func _add_mesh(parent: Node3D, mesh: Mesh, material: Material, center: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = center
	parent.add_child(instance)
	return instance


func _terrain_slab(footprint: Rect2, thickness: float, center_y: float, material: Material) -> void:
	Models.box(terrain_root, _at_height(footprint.size, thickness), material, _at_height(footprint.get_center(), center_y))


func _sphere_mesh(radius: float, height: float, segments: int, rings: int) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = rings
	return mesh


# Materials are cached so compatible meshes share a material and can be batched.

func _solid_material(key: String) -> StandardMaterial3D:
	if not _material_cache.has(key):
		var spec: Dictionary = _materials.solid[key]
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(Color(spec.color), spec.get("alpha", 1.0))
		material.metallic = spec.metallic
		material.roughness = spec.roughness
		if spec.has("emission"):
			material.emission_enabled = true
			material.emission = Color(spec.emission)
			material.emission_energy_multiplier = spec.emission_energy
		if material.albedo_color.a < 1.0:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material_cache[key] = material
	return _material_cache[key]


func _terrain_material(key: String) -> StandardMaterial3D:
	if _material_cache.has(key):
		return _material_cache[key]
	var spec: Dictionary = _materials.textured[key]
	var defaults: Dictionary = _materials.noise
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = spec.frequency
	noise.fractal_octaves = spec.get("octaves", defaults.octaves)
	noise.fractal_gain = spec.get("gain", defaults.gain)
	# The stable material ID also seeds its procedural texture.
	noise.seed = hash(key) & 0xffff
	var gradient := Gradient.new()
	gradient.set_color(0, Color(spec.dark))
	gradient.set_color(1, Color(spec.light))
	var texture := NoiseTexture2D.new()
	texture.width = defaults.texture_size
	texture.height = defaults.texture_size
	texture.seamless = true
	texture.noise = noise
	texture.color_ramp = gradient

	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE / float(spec.tile_size)
	material.roughness = spec.get("roughness", defaults.roughness)
	if spec.get("double_sided", false):
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material_cache[key] = material
	return material


# Static terrain

func _on_scenario_loaded(_scenario_name: String) -> void:
	_rebuild_static_3d_map()


func _rebuild_static_3d_map() -> void:
	_clear_map_layers()

	var palette: Dictionary = _palette_for_map(_materials.terrain_palettes)
	var map := Rect2(Vector2.ZERO, _map_size())
	var ground := _terrain_material(palette.ground)
	var rock := _terrain_material(palette.rock)
	var plateau := _terrain_material(palette.plateau)
	var ramp := _terrain_material(palette.ramp)
	_terrain_slab(map, _terrain.floor_thickness, -float(_terrain.floor_thickness) * 0.5, ground)
	_build_waterways(palette, ground, ramp)
	_build_map_rim(map, rock)
	_build_plateaus_and_ramps(rock, plateau, ramp)
	_build_cliffs(palette, rock)
	if SimEngine.terrain_style == BASALT and SimEngine.is_coop() and not SimEngine.cliff_polygons.is_empty():
		_build_sanctuary_plaza(plateau, ramp)

	_scatter_decor()
	_batch_static_geometry(decor_root)
	_batch_static_geometry(terrain_root)
	_batch_unlimited_crystal_fields()


func _palette_for_map(palettes: Dictionary) -> Dictionary:
	return palettes.get(SimEngine.terrain_style, palettes.default)


func _clear_map_layers() -> void:
	for layer in [terrain_root, decor_root, resources_root, units_root, fx_root]:
		for child in layer.get_children():
			# Detach immediately so a same-frame reload cannot batch the old map.
			layer.remove_child(child)
			child.queue_free()
	unit_nodes.clear()
	_unit_batches.clear()
	resource_nodes.clear()
	active_fx.clear()
	_last_position.clear()


func _build_waterways(palette: Dictionary, ground: Material, ramp: Material) -> void:
	var water := _terrain_material(palette.water)
	var shore := _terrain_material(palette.shore)
	for polygon in SimEngine.water_polygons:
		for bank in Geometry2D.offset_polygon(polygon, _terrain.shore_width, Geometry2D.JOIN_ROUND):
			_add_terrain_cap(bank, _terrain.shore_height, shore)
		_add_terrain_cap(polygon, _terrain.water_height, water)

	var overlay_height: float = _terrain.land_overlay_height
	for bridge in SimEngine.land_bridges:
		if SimEngine.terrain_style == BASALT:
			_build_ravine_crossing(bridge, ramp)
		else:
			_terrain_slab(bridge, overlay_height, overlay_height * 0.5, ramp)
	for land in SimEngine.merged_terrain_rects("land"):
		_terrain_slab(land, overlay_height, overlay_height * 0.5, ground)


func _build_ravine_crossing(bridge: Rect2, deck: Material) -> void:
	var spec: Dictionary = _terrain.crossing
	var edge := _solid_material("crossing_edge")
	var joint := _solid_material("crossing_joint")
	_terrain_slab(bridge, spec.deck_thickness, spec.deck_center_y, deck)

	var edge_width: float = spec.edge_size[0]
	for edge_z in [bridge.position.y, bridge.end.y - edge_width]:
		var strip := Rect2(bridge.position.x, edge_z, bridge.size.x, edge_width)
		_terrain_slab(strip, spec.edge_size[1], spec.edge_center_y, edge)

	var section_count := maxi(spec.min_sections, roundi(bridge.size.x / float(spec.section_spacing)))
	var joint_width: float = spec.joint_size[0]
	for index in range(1, section_count):
		var x := bridge.position.x + float(index) / section_count * bridge.size.x
		var strip := Rect2(x - joint_width * 0.5, bridge.position.y + edge_width, joint_width, bridge.size.y - 2.0 * edge_width)
		_terrain_slab(strip, spec.joint_size[1], spec.joint_center_y, joint)


func _build_map_rim(map: Rect2, rock: Material) -> void:
	# The rim conceals the edge of the floor when the camera is zoomed out.
	var width: float = _terrain.rim_width
	var size := map.size
	var rim_sections := [
		Rect2(-width, -width, size.x + 2.0 * width, width),
		Rect2(-width, size.y, size.x + 2.0 * width, width),
		Rect2(-width, 0.0, width, size.y),
		Rect2(size.x, 0.0, width, size.y)
	]
	for section in rim_sections:
		_terrain_slab(section, _terrain.rim_height, _terrain.rim_center_y, rock)

	var rng := RandomNumberGenerator.new()
	rng.seed = _terrain.rim_seed
	var spec: Dictionary = _terrain.rim_boulder
	for side in range(rim_sections.size()):
		var horizontal := side < 2
		var length := size.x if horizontal else size.y
		var count := int(length / float(spec.spacing))
		for index in range(count):
			var along := (float(index) + rng.randf()) / count * length
			var depth := _random_range(rng, _terrain.rim_boulder_depth)
			var point: Vector2
			if horizontal:
				point = Vector2(along, -depth if side == 0 else size.y + depth)
			else:
				point = Vector2(-depth if side == 2 else size.x + depth, along)
			_add_boulder(point, rock, spec, rng)


func _build_plateaus_and_ramps(rock: Material, plateau: Material, ramp: Material) -> void:
	var top: float = SimEngine.HIGH_GROUND_ELEVATION
	var core_height := top - float(_terrain.plateau_core_inset_y)
	var cap_thickness: float = _terrain.plateau_cap_thickness
	for zone in SimEngine.high_ground_zones:
		# Cut each ramp footprint out of the shelf so the slope stays exposed.
		var pieces: Array[Rect2] = [zone]
		for ramp_rect in SimEngine.ramps:
			var remaining: Array[Rect2] = []
			for piece in pieces:
				remaining.append_array(_subtract_rect(piece, ramp_rect))
			pieces = remaining
		for piece in pieces:
			if minf(piece.size.x, piece.size.y) < float(_terrain.plateau_min_size):
				continue
			_terrain_slab(piece, core_height, core_height * 0.5, rock)
			var cap := piece.grow(float(_terrain.plateau_cap_overhang) * 0.5)
			_terrain_slab(cap, cap_thickness, top - cap_thickness * 0.5, plateau)

	# The wedge matches the sim's west-to-east slope and plateau height.
	for ramp_rect in SimEngine.ramps:
		var mesh := PrismMesh.new()
		mesh.size = _at_height(ramp_rect.size, top)
		mesh.left_to_right = 0.0
		_add_mesh(terrain_root, mesh, ramp, _at_height(ramp_rect.get_center(), top * 0.5))


func _subtract_rect(area: Rect2, cutout: Rect2) -> Array[Rect2]:
	var overlap := area.intersection(cutout)
	if not overlap.has_area():
		return [area]
	# Left and right strips use the full height. The middle strips fill only
	# the remaining width so that the pieces never overlap.
	var strips: Array[Rect2] = [
		Rect2(area.position, Vector2(overlap.position.x - area.position.x, area.size.y)),
		Rect2(overlap.end.x, area.position.y, area.end.x - overlap.end.x, area.size.y),
		Rect2(overlap.position.x, area.position.y, overlap.size.x, overlap.position.y - area.position.y),
		Rect2(overlap.position.x, overlap.end.y, overlap.size.x, area.end.y - overlap.end.y)
	]
	var remainder: Array[Rect2] = []
	for strip in strips:
		if strip.has_area():
			remainder.append(strip)
	return remainder


func _build_cliffs(palette: Dictionary, rock: Material) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _terrain.cliff_seed
	for obstacle in SimEngine.terrain_obstacles:
		_build_obstacle_cliff(obstacle, rock, rng)
	if SimEngine.cliff_polygons.is_empty():
		return

	var ledge := _terrain_material(palette.ledge)
	var upper := _terrain_material(palette.upper)
	var curb := _solid_material("basalt_cliff_curb")
	for polygon in SimEngine.cliff_polygons:
		_build_cliff_tiers(polygon, rock, ledge, upper, curb, rng)


func _build_obstacle_cliff(obstacle: Rect2, rock: Material, rng: RandomNumberGenerator) -> void:
	var height: float = _terrain.obstacle_height
	_terrain_slab(obstacle, height, height * 0.5, rock)

	var spec: Dictionary = _terrain.obstacle_boulder
	var center := obstacle.get_center()
	var runs_north_south := obstacle.size.y >= obstacle.size.x
	var length := obstacle.size.y if runs_north_south else obstacle.size.x
	var count := int(length / float(spec.spacing))
	var spread: float = _terrain.obstacle_boulder_spread
	for index in range(count):
		var along := ((float(index) + rng.randf()) / count - 0.5) * length
		var across := rng.randf_range(-spread, spread)
		var offset := Vector2(across * obstacle.size.x, along) if runs_north_south else Vector2(along, across * obstacle.size.y)
		_add_boulder(center + offset, rock, spec, rng)


func _build_cliff_tiers(
	polygon: PackedVector2Array, rock: Material, ledge: Material, upper: Material,
	curb: Material, rng: RandomNumberGenerator
) -> void:
	var tiers: Dictionary = _terrain.cliff_tiers
	_extrude_polygon(polygon, tiers.curb, curb, curb)
	_extrude_polygon(polygon, tiers.base, rock, ledge)
	# Insetting can split concave cliffs into multiple contours. Build all of them.
	for shelf in Geometry2D.offset_polygon(polygon, -float(tiers.shelf.inset), Geometry2D.JOIN_SQUARE):
		_extrude_polygon(shelf, tiers.shelf, rock, upper)
	for ridge in Geometry2D.offset_polygon(polygon, -float(tiers.ridge.inset), Geometry2D.JOIN_SQUARE):
		_extrude_polygon(ridge, tiers.ridge, rock, ledge)
		_place_contour_boulders(ridge, upper, _terrain.ridge_boulder, rng)
	for ledge_path in Geometry2D.offset_polygon(polygon, -float(_terrain.ledge_boulder_inset), Geometry2D.JOIN_SQUARE):
		_place_contour_boulders(ledge_path, rock, _terrain.ledge_boulder, rng)


func _place_contour_boulders(
	contour: PackedVector2Array, material: Material, spec: Dictionary, rng: RandomNumberGenerator
) -> void:
	for index in range(contour.size()):
		var start := contour[index]
		var end := contour[(index + 1) % contour.size()]
		var count := int(start.distance_to(end) / float(spec.spacing))
		for sample in range(count):
			var fraction := (float(sample) + _random_range(rng, spec.jitter)) / count
			_add_boulder(start.lerp(end, fraction), material, spec, rng)


func _add_boulder(point: Vector2, material: Material, spec: Dictionary, rng: RandomNumberGenerator) -> void:
	var radius := _random_range(rng, spec.radius)
	var mesh := _sphere_mesh(radius, radius * float(spec.height_multiplier), spec.segments, spec.rings)
	var height := float(spec.base_y) + _random_range(rng, spec.rise)
	var tilt: float = spec.tilt_degrees
	var instance := _add_mesh(terrain_root, mesh, material, _at_height(point, height))
	instance.rotation_degrees = Vector3(rng.randf() * tilt, rng.randf() * rad_to_deg(TAU), rng.randf() * tilt)


func _extrude_polygon(polygon: PackedVector2Array, tier: Dictionary, wall: Material, cap: Material) -> void:
	if polygon.size() < 3:
		return
	# Use a consistent winding so every wall faces out from the tier.
	var contour := polygon.duplicate()
	if not Geometry2D.is_polygon_clockwise(contour):
		contour.reverse()

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(contour.size()):
		var start := contour[index]
		var end := contour[(index + 1) % contour.size()]
		var edge := end - start
		if edge.length_squared() < MIN_WALL_EDGE_SQUARED:
			continue
		var normal := Vector3(edge.y, 0.0, -edge.x).normalized()
		var bottom_start := _at_height(start, tier.bottom)
		var bottom_end := _at_height(end, tier.bottom)
		var top_start := _at_height(start, tier.top)
		var top_end := _at_height(end, tier.top)
		for vertex in [bottom_start, bottom_end, top_end, bottom_start, top_end, top_start]:
			surface.set_normal(normal)
			surface.add_vertex(vertex)
	_add_mesh(terrain_root, surface.commit(), wall)
	_add_terrain_cap(contour, tier.top, cap)


func _add_terrain_cap(polygon: PackedVector2Array, height: float, material: Material) -> void:
	var indices := Geometry2D.triangulate_polygon(polygon)
	if indices.is_empty():
		return
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in indices:
		surface.set_normal(Vector3.UP)
		surface.add_vertex(_at_height(polygon[index], height))
	_add_mesh(terrain_root, surface.commit(), material)


func _build_sanctuary_plaza(shelf: Material, trim: Material) -> void:
	var spec: Dictionary = _terrain.plaza
	var center := _map_size() * Vector2(spec.fallback_map_fraction[0], spec.fallback_map_fraction[1])
	for unit in SimEngine.units.values():
		if unit.get("unit_type") == LANTERN_TEMPLE:
			center = unit.pos
			break
	for layer in ["outer", "inner"]:
		var tier: Dictionary = spec[layer]
		var polygon := PackedVector2Array()
		for index in range(int(spec.sides)):
			var angle := deg_to_rad(spec.rotation_degrees) + TAU * index / float(spec.sides)
			polygon.append(center + Vector2.from_angle(angle) * float(tier.radius))
		var material := trim if layer == "outer" else shelf
		_extrude_polygon(polygon, tier, material, material)


# Decorative props use a map-size-dependent seed so repeated loads look the same.

func _scatter_decor() -> void:
	if not SimEngine.decor_enabled:
		return
	var map := _map_size()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_decor.seed) + int(map.x) * int(_decor.seed_width_multiplier) + int(map.y)
	var basalt := SimEngine.terrain_style == BASALT
	var clearance_zones := _decor_clearance_zones(basalt)
	var palette := _palette_for_map(_decor.palettes)
	var bounds := Rect2(Vector2.ZERO, map).grow(-float(_decor.map_inset))
	var map_area := map.x * map.y
	var attempts := int(map_area / float(_decor.area_per_attempt))
	var max_props := int(map_area / float(_decor.area_per_prop))
	var placed := 0

	for _attempt in range(attempts):
		if placed >= max_props:
			break
		var point := Vector2(rng.randf_range(bounds.position.x, bounds.end.x), rng.randf_range(bounds.position.y, bounds.end.y))
		if not _can_place_decor(point, clearance_zones, basalt, rng):
			continue
		_add_decor(point, palette, basalt, rng)
		placed += 1


func _decor_clearance_zones(basalt: bool) -> Array[Vector3]:
	var zones: Array[Vector3] = []
	for unit in SimEngine.units.values():
		var radius := float(unit.radius) + float(_decor.unit_clearance)
		if basalt and unit.get("unit_type") == LANTERN_TEMPLE:
			radius = _decor.temple_clearance
		zones.append(_at_height(unit.pos, radius))
	for deposit in SimEngine.resources.values():
		zones.append(_at_height(deposit.pos, float(deposit.radius) + float(_decor.resource_clearance)))
	return zones


func _can_place_decor(point: Vector2, zones: Array[Vector3], basalt: bool, rng: RandomNumberGenerator) -> bool:
	if SimEngine.is_water_at(point, _decor.water_clearance):
		return false
	if _near_rectangles(point, SimEngine.land_bridges, _decor.crossing_clearance):
		return false
	for zone in zones:
		if point.distance_to(Vector2(zone.x, zone.z)) < zone.y:
			return false
	if SimEngine.is_cliff_at(point, _decor.cliff_clearance):
		return false
	# Thin the props away from basalt cliffs to keep the ravine floor open.
	if basalt and not SimEngine.cliff_polygons.is_empty() and not SimEngine.is_cliff_at(point, _decor.basalt_cliff_band):
		if rng.randf() < float(_decor.basalt_open_ground_skip_chance):
			return false
	return not (
		_near_rectangles(point, SimEngine.terrain_obstacles, _decor.obstacle_clearance)
		or _near_rectangles(point, SimEngine.ramps, _decor.ramp_clearance)
	)


func _near_rectangles(point: Vector2, rectangles: Array, clearance: float) -> bool:
	for rect in rectangles:
		if rect.grow(clearance).has_point(point):
			return true
	return false


func _add_decor(point: Vector2, palette: Dictionary, basalt: bool, rng: RandomNumberGenerator) -> void:
	var roll := rng.randf()
	var node := Node3D.new()
	node.position = _at_terrain(point)
	node.rotation.y = rng.randf() * TAU
	if not basalt and node.position.y < float(_decor.pine.max_elevation) and roll < float(_decor.pine.roll_below):
		_add_pine(node, rng)
	elif roll < float(_decor.rock.roll_below):
		_add_decor_rocks(node, palette, basalt, rng)
	elif roll < float(_decor.shrub.roll_below):
		var shrub: Dictionary = _decor.shrub
		var radius := _random_range(rng, shrub.radius)
		var center := Vector3.UP * radius * float(shrub.center_y_multiplier)
		Models.sph(node, radius, _solid_material(palette.shrub), center, _vector3(shrub.scale), shrub.segments)
	else:
		_add_decor_crystals(node, rng)
	decor_root.add_child(node)


func _add_pine(node: Node3D, rng: RandomNumberGenerator) -> void:
	var pine: Dictionary = _decor.pine
	var size := _random_range(rng, pine.scale)
	var trunk: Dictionary = pine.trunk
	Models.cyl(
		node, trunk.top_radius * size, trunk.base_radius * size, trunk.height * size,
		_solid_material("pine_trunk"), Vector3.UP * trunk.center_y * size, Vector3.ZERO, trunk.segments
	)
	for layer in pine.foliage:
		Models.cone(
			node, layer.radius * size, layer.height * size, _solid_material(layer.material),
			Vector3.UP * layer.center_y * size, Vector3.ZERO, layer.segments
		)


func _add_decor_rocks(node: Node3D, palette: Dictionary, basalt: bool, rng: RandomNumberGenerator) -> void:
	var spec: Dictionary = _decor.rock
	var radius := _random_range(rng, spec.basalt_radius if basalt else spec.radius)
	var material := _solid_material(palette.rock if rng.randf() < float(spec.light_chance) else palette.dark_rock)
	var center := Vector3.UP * radius * float(spec.center_y_multiplier)
	Models.sph(node, radius, material, center, _vector3(spec.scale), spec.segments)
	if rng.randf() < float(spec.companion_chance):
		Models.sph(
			node, radius * spec.companion_radius_multiplier, _solid_material(palette.dark_rock),
			_vector3(spec.companion_offset) * radius, _vector3(spec.companion_scale), spec.companion_segments
		)


func _add_decor_crystals(node: Node3D, rng: RandomNumberGenerator) -> void:
	var spec: Dictionary = _decor.crystal
	var material := _solid_material("decor_crystal")
	for _index in range(int(spec.count)):
		var height := _random_range(rng, spec.height)
		var center := Vector3(_random_range(rng, spec.jitter), height * 0.5, _random_range(rng, spec.jitter))
		var rotation := Vector3(_random_range(rng, spec.tilt_degrees), 0.0, _random_range(rng, spec.tilt_degrees))
		Models.cone(node, spec.radius, height, material, center, rotation, spec.segments)


# Static and dynamic batching

func _batch_static_geometry(layer: Node3D, chunked: bool = true) -> void:
	# Group by material and shadow mode within each chunk. This cuts draw calls
	# while leaving the renderer free to cull chunks outside the camera frustum.
	var batches: Dictionary = {}
	var pending: Array[Node] = [layer]
	var sources: Array[MeshInstance3D] = []
	var chunk_size: float = _batching.chunk_size
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		pending.append_array(node.get_children())
		if not node is MeshInstance3D or node.mesh == null:
			continue
		var instance := node as MeshInstance3D
		var transform := _transform_relative_to(instance, layer)
		var chunk := Vector2i.ZERO
		if chunked:
			chunk = Vector2i(floori(transform.origin.x / chunk_size), floori(transform.origin.z / chunk_size))
		for surface in range(instance.mesh.get_surface_count()):
			var material := instance.get_active_material(surface)
			var material_id := material.get_instance_id() if material else 0
			var key := "%s:%s:%s" % [chunk, material_id, instance.cast_shadow]
			if not batches.has(key):
				var tool := SurfaceTool.new()
				tool.begin(Mesh.PRIMITIVE_TRIANGLES)
				batches[key] = {"tool": tool, "material": material, "shadow": instance.cast_shadow}
			batches[key].tool.append_from(instance.mesh, surface, transform)
		sources.append(instance)

	for batch in batches.values():
		var instance := _add_mesh(layer, batch.tool.commit(), batch.material)
		instance.cast_shadow = batch.shadow
	for source in sources:
		source.get_parent().remove_child(source)
		source.queue_free()


func _transform_relative_to(instance: Node3D, layer: Node3D) -> Transform3D:
	# Some models are baked before entering the scene tree, so compose their
	# local transforms instead of reading global_transform.
	var transform := instance.transform
	var parent := instance.get_parent_node_3d()
	while parent != layer:
		transform = parent.transform * transform
		parent = parent.get_parent_node_3d()
	return transform


func _batch_unlimited_crystal_fields() -> void:
	if not SimEngine.unlimited_resources:
		return
	# Unlimited crystal facets are static. Finite fields need separate meshes
	# so each deposit can shrink as it is mined.
	for tag in SimEngine.resources:
		var deposit: Dictionary = SimEngine.resources[tag]
		if deposit.resource_type == CRYSTAL_FIELD:
			_create_resource_node(tag, deposit)
	_batch_static_geometry(resources_root)


func _sync_human_batches(transforms: Dictionary) -> void:
	for key in transforms:
		if not _unit_batches.has(key):
			_unit_batches[key] = _create_unit_batches(_unit_mesh_cache[key])

	for key in _unit_batches:
		var poses: Array = transforms.get(key, [])
		for instance in _unit_batches[key]:
			var mesh: MultiMesh = instance.multimesh
			if mesh.instance_count < poses.size():
				# Grow geometrically to avoid reallocating GPU storage per recruit.
				mesh.instance_count = maxi(_batching.min_unit_capacity, nearest_po2(poses.size()))
			mesh.visible_instance_count = poses.size()
			for index in range(poses.size()):
				mesh.set_instance_transform(index, poses[index])


func _create_unit_batches(parts: Array) -> Array[MultiMeshInstance3D]:
	var batches: Array[MultiMeshInstance3D] = []
	for part in parts:
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.mesh = part.mesh
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = mesh
		instance.material_override = part.material
		instance.cast_shadow = part.shadow
		units_root.add_child(instance)
		batches.append(instance)
	return batches


# Per-frame synchronization

func sync_3d_entities(selected_tags: Array[int], delta: float, local_player: int = 1) -> void:
	if camera_3d == null:
		return
	var started := Time.get_ticks_usec()
	anim_time += delta
	_sync_resource_views()
	_sync_unit_views(selected_tags, local_player)
	_update_effects(delta)
	sync_ms = (Time.get_ticks_usec() - started) / 1000.0


func _sync_resource_views() -> void:
	for tag in SimEngine.resources:
		var deposit: Dictionary = SimEngine.resources[tag]
		var node: Node3D = resource_nodes.get(tag)
		if node == null:
			node = _create_resource_node(tag, deposit)
		node.position = _at_terrain(deposit.pos)
		if deposit.resource_type == CRYSTAL_FIELD:
			var fraction := clampf(
				float(deposit.amount) / float(_resources.crystal_full_amount),
				_resources.crystal_min_fraction, 1.0
			)
			node.scale.y = lerpf(_resources.crystal_base_scale_y, 1.0, fraction)
		else:
			_animate_vent(node)
	_prune_views(resource_nodes, SimEngine.resources)


func _create_resource_node(tag: int, deposit: Dictionary) -> Node3D:
	var node := Models.build_resource(deposit.resource_type, tag)
	node.position = _at_terrain(deposit.pos)
	resources_root.add_child(node)
	resource_nodes[tag] = node
	return node


func _animate_vent(node: Node3D) -> void:
	for index in range(int(_resources.vent_plume_count)):
		var plume := node.get_node_or_null("Plume%d" % index) as Node3D
		if plume:
			plume.position.y = _animated_height(_resources.vent_plume, index) + float(index) * _resources.vent_plume_spacing


func _sync_unit_views(selected_tags: Array[int], local_player: int) -> void:
	var human_transforms: Dictionary = {}
	var focus := get_focus()
	var view_radius_squared := _visibility_radius_squared()
	for tag in SimEngine.units:
		var unit: Dictionary = SimEngine.units[tag]
		var node := _unit_view(tag, unit)
		node.visible = focus.distance_squared_to(unit.pos) <= view_radius_squared
		if not node.visible:
			continue

		_update_unit_pose(node, tag, unit)
		_update_unit_indicators(node, unit, selected_tags.has(tag), local_player)
		if unit.faction == "humans":
			var key := _unit_batch_key(unit)
			if not human_transforms.has(key):
				human_transforms[key] = []
			human_transforms[key].append(node.transform)

	_prune_views(unit_nodes, SimEngine.units, _last_position)
	_sync_human_batches(human_transforms)


func _unit_view(tag: int, unit: Dictionary) -> Node3D:
	var node: Node3D = unit_nodes.get(tag)
	if node != null:
		if node.get_meta("unit_type") == unit.unit_type:
			return node
		# The sim can switch a unit's type while keeping its tag (e.g. a Howitzer).
		node.queue_free()
	node = _create_unit_node(unit)
	units_root.add_child(node)
	unit_nodes[tag] = node
	return node


func _prune_views(views: Dictionary, live_entities: Dictionary, positions: Dictionary = {}) -> void:
	for tag in views.keys():
		if not live_entities.has(tag):
			views[tag].queue_free()
			views.erase(tag)
			positions.erase(tag)


func _update_unit_pose(node: Node3D, tag: int, unit: Dictionary) -> void:
	var bob := _walking_bob(tag, unit)
	node.position = _at_terrain(unit.pos, bob)
	node.rotation.y = -float(unit.facing)
	if unit.is_structure:
		_animate_structure(node, unit.build_progress)

	var hover := node.get_node_or_null("Hover") as Node3D
	if hover:
		hover.position.y = _animated_height(_units.hover, tag)
	var flight := node.get_node_or_null("FlightRig") as Node3D
	if flight:
		flight.position.y = _animated_height(_units.flight, tag)


func _walking_bob(tag: int, unit: Dictionary) -> float:
	var position_2d: Vector2 = unit.pos
	var previous: Vector2 = _last_position.get(tag, position_2d)
	_last_position[tag] = position_2d
	if unit.is_structure or unit.get("is_flying", false) or unit.unit_type in _units.bob_excluded_types:
		return 0.0
	if position_2d.distance_to(previous) <= float(_units.movement_epsilon):
		return 0.0
	return absf(sin(anim_time * float(_units.walk_bob.speed) + tag)) * float(_units.walk_bob.amplitude)


func _animate_structure(node: Node3D, build_progress: float) -> void:
	var progress := clampf(build_progress, 0.0, 1.0)
	node.scale.y = lerpf(_units.construction_start_scale_y, 1.0, progress)
	for index in range(int(_units.shard_count)):
		var shard := node.get_node_or_null("Shard%d" % index) as Node3D
		if shard:
			var level := index % int(_units.shard_height_levels)
			shard.position.y = _animated_height(_units.shard, index) + float(level) * _units.shard_spacing
			shard.rotation.y = anim_time * float(_units.shard_rotation_speed) + index
	var halo := node.get_node_or_null("Halo") as Node3D
	if halo:
		halo.rotation.y = anim_time * float(_units.halo_rotation_speed)


func _animated_height(spec: Dictionary, phase: float) -> float:
	return float(spec.center_y) + sin(anim_time * float(spec.speed) + phase) * float(spec.amplitude)


func _update_unit_indicators(node: Node3D, unit: Dictionary, selected: bool, local_player: int) -> void:
	var ring := node.get_node("SelectionRing") as MeshInstance3D
	ring.visible = selected
	ring.material_override = _foe_ring if SimEngine.is_hostile(local_player, unit.owner) else _own_ring
	var shield := node.get_node_or_null("ShieldBubble") as MeshInstance3D
	if shield:
		var spec: Dictionary = _units.shield
		var has_shields: bool = unit.shields > spec.min_visible_amount
		var recently_hit: bool = unit.out_of_combat_timer < spec.visible_seconds
		shield.visible = has_shields and recently_hit


func _unit_batch_key(unit: Dictionary) -> String:
	return "%s:%s" % [unit.unit_type, unit.owner]


func _create_unit_node(unit: Dictionary) -> Node3D:
	var node: Node3D
	if unit.faction == "humans":
		# The lightweight root holds each unit's pose and overlays. A shared
		# MultiMesh draws the body for every visible unit of this type and owner.
		node = Node3D.new()
		_cache_unit_meshes(unit)
	else:
		node = Models.build(unit.unit_type, unit.owner)
	node.set_meta("unit_type", unit.unit_type)
	_add_selection_ring(node, unit.radius)
	if unit.max_shields > 0.0:
		_add_shield_bubble(node, unit)
	return node


func _cache_unit_meshes(unit: Dictionary) -> void:
	var key := _unit_batch_key(unit)
	if _unit_mesh_cache.has(key):
		return
	var model := Models.build(unit.unit_type, unit.owner)
	_batch_static_geometry(model, false)
	var parts: Array[Dictionary] = []
	for child in model.get_children():
		if child is MeshInstance3D:
			parts.append({"mesh": child.mesh, "material": child.material_override, "shadow": child.cast_shadow})
	_unit_mesh_cache[key] = parts
	model.free()


func _add_selection_ring(node: Node3D, radius: float) -> void:
	var spec: Dictionary = _units.selection_ring
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius + float(spec.inner_padding)
	mesh.outer_radius = radius + float(spec.outer_padding)
	mesh.rings = spec.rings
	mesh.ring_segments = spec.segments
	var ring := _add_indicator(node, "SelectionRing", mesh, _own_ring, spec.height)
	ring.scale.y = spec.scale_y


func _add_shield_bubble(node: Node3D, unit: Dictionary) -> void:
	var spec: Dictionary = _units.shield
	var radius: float = unit.radius
	var mesh := SphereMesh.new()
	mesh.radius = radius * float(spec.radius_multiplier)
	mesh.height = radius * float(spec.structure_height_multiplier if unit.is_structure else spec.unit_height_multiplier)
	var center_y: float = spec.flying_center_y
	if not unit.get("is_flying", false):
		center_y = radius * float(spec.structure_center_y_multiplier if unit.is_structure else spec.unit_center_y_multiplier)
	_add_indicator(node, "ShieldBubble", mesh, _solid_material("shield_bubble"), center_y)


func _add_indicator(node: Node3D, indicator_name: String, mesh: Mesh, material: Material, center_y: float) -> MeshInstance3D:
	var indicator := _add_mesh(node, mesh, material, Vector3.UP * center_y)
	indicator.name = indicator_name
	indicator.visible = false
	indicator.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return indicator


# Combat effects

func _add_effect(
	kind: EffectKind, mesh: Mesh, position_3d: Vector3, color: Color, lifetime: float, end_scale: float = 1.0
) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	var node := _add_mesh(fx_root, mesh, material, position_3d)
	var remaining := lifetime
	if kind == EffectKind.BURST and SimEngine.paused:
		# A paused capture starts part-way through the burst so it is legible.
		remaining *= float(_effects.paused_burst_remaining_fraction)
	active_fx.append({
		"node": node, "material": material, "kind": kind, "color": color,
		"lifetime": lifetime, "remaining": remaining, "end_scale": end_scale
	})
	return node


func _effect_budget_reached() -> bool:
	return active_fx.size() >= int(_effects.max_active)


func _spawn_burst(position_3d: Vector3, color: Color, radius: float, spec: Dictionary) -> void:
	if _effect_budget_reached():
		return
	var shape: Dictionary = _effects.burst_mesh
	var mesh := _sphere_mesh(radius, radius * 2.0, shape.segments, shape.rings)
	_add_effect(EffectKind.BURST, mesh, position_3d, color, spec.lifetime, spec.end_scale)


func _spawn_scorch(position_3d: Vector3, radius: float) -> void:
	if _effect_budget_reached():
		return
	var spec: Dictionary = _effects.scorch
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = spec.thickness
	mesh.radial_segments = spec.segments
	_add_effect(EffectKind.SCORCH, mesh, position_3d + Vector3.UP * spec.height, _rgba(spec.color), spec.lifetime)


func _skip_transient_fx() -> bool:
	return SimEngine.paused and SimEngine.last_step_count > int(_effects.max_paused_step_ticks)


func _on_paused_step() -> void:
	# The next manual step replaces its predecessor's transient effects.
	# Scorch marks still fade in real time.
	for index in range(active_fx.size() - 1, -1, -1):
		if active_fx[index].kind != EffectKind.SCORCH:
			_remove_effect(index)


func _remove_effect(index: int) -> void:
	var node = active_fx[index].node
	if is_instance_valid(node):
		node.queue_free()
	active_fx.remove_at(index)


func _update_effects(delta: float) -> void:
	for index in range(active_fx.size() - 1, -1, -1):
		var effect := active_fx[index]
		if not SimEngine.paused or effect.kind == EffectKind.SCORCH:
			effect.remaining -= delta
		if effect.remaining <= 0.0 or not is_instance_valid(effect.node):
			_remove_effect(index)
			continue
		_animate_effect(effect)


func _animate_effect(effect: Dictionary) -> void:
	var fraction_left: float = effect.remaining / effect.lifetime
	var color: Color = effect.color
	match effect.kind:
		EffectKind.BURST:
			color.a *= fraction_left
			var size := lerpf(_effects.burst_mesh.start_scale, effect.end_scale, 1.0 - fraction_left)
			effect.node.scale = Vector3.ONE * size
		EffectKind.SCORCH:
			color.a *= clampf(fraction_left / float(_effects.scorch.fade_fraction), 0.0, 1.0)
		EffectKind.BEAM:
			color.a = fraction_left
	effect.material.albedo_color = color


func _projectile_color(spec: Dictionary, weapon: Dictionary, owner_id: int, is_splash: bool) -> Color:
	if weapon.has("color"):
		return Color(weapon.color)

	var owner_key := str(owner_id)
	if SimEngine.is_coop():
		if spec.coop_colors.has(owner_key):
			return Color(spec.coop_colors[owner_key])
		return RTSData.get_player_color(owner_id).lightened(spec.coop_lighten)
	var palette: Dictionary = spec.splash_colors if is_splash else spec.player_colors
	return Color(palette.get(owner_key, palette.default))


func _on_projectile_fired(from_pos: Vector2, to_pos: Vector2, weapon_name: String, is_splash: bool, owner_id: int) -> void:
	if _skip_transient_fx() or _effect_budget_reached():
		return
	if not _effect_near_view(from_pos) and not _effect_near_view(to_pos):
		return

	var spec: Dictionary = _effects.projectile
	var weapon: Dictionary = spec.weapons.get(weapon_name, {})
	var start := _at_terrain(from_pos, weapon.get("launch_height", spec.default_launch_height))
	var target := _at_terrain(to_pos, spec.impact_height)
	var length := start.distance_to(target)
	if length < float(spec.min_length):
		return

	var color := _projectile_color(spec, weapon, owner_id, is_splash)
	var width: float = spec.splash_width if is_splash else spec.beam_width
	var mesh := BoxMesh.new()
	mesh.size = Vector3(width, width, length)
	var center := start.lerp(target, 0.5)
	var beam := _add_effect(EffectKind.BEAM, mesh, center, color, spec.lifetime)
	beam.look_at_from_position(center, target, Vector3.UP)

	var impact: Dictionary = spec.splash_impact if is_splash else spec.impact
	_spawn_burst(start, Color(color, spec.muzzle.alpha), spec.muzzle.radius, spec.muzzle)
	_spawn_burst(target, Color(color, impact.alpha), impact.radius, impact)


func _on_unit_phased(from_pos: Vector2, to_pos: Vector2, _tag: int) -> void:
	if _skip_transient_fx():
		return
	var spec: Dictionary = _effects.phase
	var color := _rgba(spec.color)
	for point in [from_pos, to_pos]:
		_spawn_burst(_at_terrain(point, spec.height), color, spec.radius, spec)


func _on_unit_destroyed(unit: Dictionary) -> void:
	if not _effect_near_view(unit.pos):
		return
	var spec: Dictionary = _effects.destruction
	var base := _at_terrain(unit.pos)
	var radius: float = unit.radius
	if not _skip_transient_fx():
		_spawn_destruction_bursts(base, radius, unit, spec)
	var scorch_size: float = (
		spec.structure_scorch_radius_multiplier if unit.is_structure else spec.unit_scorch_radius_multiplier
	)
	_spawn_scorch(base, radius * scorch_size)


func _spawn_destruction_bursts(base: Vector3, radius: float, unit: Dictionary, spec: Dictionary) -> void:
	var main: Dictionary = spec.main
	var colors: Dictionary = spec.faction_colors
	var color := _rgba(colors.get(unit.get("faction"), colors.default))
	var multiplier: float = main.structure_radius_multiplier if unit.is_structure else main.unit_radius_multiplier
	var center := base + Vector3.UP * radius * float(main.height_multiplier)
	_spawn_burst(center, color, radius * multiplier, main)
	if unit.is_structure:
		var secondary: Dictionary = spec.secondary
		var offset := _vector3(secondary.offset_multiplier) * radius
		_spawn_burst(base + offset, _rgba(secondary.color), radius * secondary.radius_multiplier, secondary)
