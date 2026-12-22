extends Node3D

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/world-presentation.json"))
static var BATCHED_SWARM_MODELS: Array = _catalog["BATCHED_SWARM_MODELS"]
static var HYBRID_RIGS: Array = _catalog["HYBRID_RIGS"]

# RTSWorld3D.gd — angled-perspective renderer for the 64Hz SimEngine world.
# The sim is the source of truth; this node only mirrors it in 3D:
# - textured low ground, sandstone plateaus, wedge ramps, rock cliffs and a rock rim around the map
# - composite models from RTSModels.gd (one silhouette per unit, team color on panels and gems)
# - animated crystal fields and aether vents, shield flashes, tracers, impact bursts, scorch marks

const Models = preload("res://scripts/RTSModels.gd")
const LadderRules = preload("res://scripts/engine/RTSLadderRules.gd")
const TerrainGrid = preload("res://scripts/engine/RTSTerrainGrid.gd")

const CAM_PITCH_DEG := 56.0
const CAM_MIN_H := 28.0
const CAM_MAX_H := 320.0
const GROUND_TOP := 2.2
const MAX_ACTIVE_FX := 192
const UNIT_VIEW_MARGIN := 12.0
const BORER_IMPACT_COLOR := Color("#c069ff")
const DESTRUCTION_SMOKE := Color(0.15, 0.17, 0.19, 0.32)
const FOG_ALPHA := [255, 152, 0]
const CAMPAIGN_PICKUP_KINDS := ["crystal_cache", "aether_cache", "artifact", "brood_sample"]
# These swarm models use whole-body poses, so all their geometry can share batches.
const WALK_LEGS := [&"LeftLeg", &"RightLeg"]
const AttackMotion = preload("res://scripts/RTSAttackMotion.gd")
const BladeMelee = preload("res://scripts/RTSBladeMelee.gd")
const SIEGE_RECOIL_KICK := 0.048
const SIEGE_RECOIL_END := 0.22
var _campaign_lava: MeshInstance3D
var _campaign_firewall: MeshInstance3D

var camera_3d: Camera3D
var dir_light: DirectionalLight3D
var world_env: WorldEnvironment

var terrain_root: Node3D
var decor_root: Node3D
var resources_root: Node3D
var units_root: Node3D
var fx_root: Node3D

class UnitView:
	var model: Node3D
	var hover: Node3D
	var ring: MeshInstance3D
	var shield: MeshInstance3D

	func _init(node: Node3D) -> void:
		model = node.get_node_or_null("AttackModel") as Node3D
		hover = (model if model else node).get_node_or_null("Hover") as Node3D
		ring = node.get_node_or_null("SelectionRing") as MeshInstance3D
		shield = node.get_node_or_null("ShieldBubble") as MeshInstance3D

var _unit_views: Dictionary = {}
var unit_nodes: Dictionary = {}     # tag -> Node3D
var _howitzer_transforms: Dictionary = {} # tag -> Dictionary
var _vaelis_motions: Dictionary = {} # tag -> Dictionary
var _building_memory_nodes: Dictionary = {}
var _building_memory_materials: Dictionary = {}
var resource_nodes: Dictionary = {} # tag -> Node3D
var _campaign_pickups: Dictionary = {}
var _campaign_beacons: Dictionary = {}
var build_blueprints: Dictionary = {} # position -> Node3D
var _blueprint_material: StandardMaterial3D
var _blueprint_outline: StandardMaterial3D
var landing_orders: Dictionary = {} # producer tag -> persistent destination silhouette
var _landing_order_material: StandardMaterial3D
var _landing_model: Node3D
var _landing_material: StandardMaterial3D
var active_fx: Array[Dictionary] = []
var _firebomb_nodes: Array[Node3D] = []
var _firebomb_bottle_mesh: CylinderMesh
var _firebomb_flame_mesh: SphereMesh
var _borer_projectile_nodes: Array[Node3D] = []
var _borer_motions: Dictionary = {}
const MAX_MINERAL_SPARKS := 768
var _mineral_sparks: Array[Dictionary] = []
var _mineral_contact_glints: Array[Dictionary] = []
var _mineral_spark_emit_at: Dictionary = {}
var _mineral_spark_rng := RandomNumberGenerator.new()
var _mineral_spark_batch: MultiMeshInstance3D
var _mineral_spark_mesh: BoxMesh
var _mineral_spark_mat: StandardMaterial3D
var _wreck_char_dark: StandardMaterial3D
var _wreck_char_ash: StandardMaterial3D
var _wreck_ember_breach: StandardMaterial3D
var _wreck_bio_char: StandardMaterial3D
var _wreck_bio_ichor: StandardMaterial3D
var _wreck_fire_mesh: SphereMesh
var _wreck_fire_outer_mat: StandardMaterial3D
var _wreck_fire_core_mat: StandardMaterial3D
var _wreck_bio_fire_mat: StandardMaterial3D
var _wreck_smoke_mat: StandardMaterial3D
var _flight_fx_last_tick := -1
var _flight_fx_subtick := 0.0
var _sentry_dart_mesh: CapsuleMesh
var _sentry_plume_mesh: CylinderMesh
var cam_height: float = 50.0
var anim_time: float = 0.0
var sync_ms: float = 0.0
var fog_sync_ms: float = 0.0

var mat_cache: Dictionary = {}
var _last_pos: Dictionary = {}
var _unit_mesh_cache: Dictionary = {}
var _unit_pick_bounds: Dictionary = {}
var _unit_batches: Dictionary = {}
var _last_unit_batch_transforms: Dictionary = {}
var _selection_ring_meshes: Dictionary = {}
const SELECTION_RING_BATCH_MIN := 24
var _crystal_cargo_mesh: BoxMesh
var _burst_mesh: SphereMesh
var _projectile_mesh: SphereMesh
var _glaive_mesh: TorusMesh
var _streak_mesh := BoxMesh.new()
var _pooled_weapon_effects: Array[MeshInstance3D] = []
var fog_texture: ImageTexture
var _fog_quad: MeshInstance3D
var _fog_material: ShaderMaterial
var _fog_revision := -1
var _fog_cells := PackedByteArray()
var living_ground_texture: ImageTexture
var living_ground_visible_count := 0
var _living_ground_mesh: MeshInstance3D
var _living_ground_material: ShaderMaterial
var _living_ground_revision := -1
var _living_ground_sight_revision := -1
var _living_ground_cells: Array[Vector2i] = []
var _viewing_player := 1
var _storm_visual_pulse := -1
var _tether_visual_pulse := -1

func _ready() -> void:
	_setup_environment_and_camera()
	if DisplayServer.get_name() != "headless":
		_setup_fog()
		_setup_living_ground()
	for n in ["TerrainRoot", "DecorRoot", "ResourcesRoot", "UnitsRoot", "FXRoot"]:
		var node := Node3D.new()
		node.name = n
		add_child(node)
	terrain_root = get_node("TerrainRoot")
	decor_root = get_node("DecorRoot")
	resources_root = get_node("ResourcesRoot")
	units_root = get_node("UnitsRoot")
	fx_root = get_node("FXRoot")

	SimEngine.scenario_loaded.connect(_on_scenario_loaded)
	SimEngine.terrain_changed.connect(_rebuild_static_3d_map)
	SimEngine.weapon_attack.connect(_on_weapon_attack)
	SimEngine.projectile_fired.connect(_on_projectile_fired)
	SimEngine.unit_phased.connect(_on_unit_phased)
	SimEngine.unit_destroyed.connect(_on_unit_destroyed)
	SimEngine.ability_triggered.connect(_on_visual_ability)
	SimEngine.paused_step.connect(_on_paused_step)
	_rebuild_static_3d_map()

func _setup_fog() -> void:
	_fog_quad = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_fog_quad.mesh = quad
	_fog_quad.extra_cull_margin = 4096.0
	_fog_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fog_material = ShaderMaterial.new()
	_fog_material.shader = preload("res://scripts/rts_fog.gdshader")
	_fog_material.render_priority = 127
	_fog_quad.material_override = _fog_material
	_fog_quad.hide()
	add_child(_fog_quad)

func _sync_fog(local_player: int) -> void:
	if _fog_quad == null:
		return
	var sight = SimEngine.vision
	if sight == null or local_player == 0:
		_fog_quad.hide()
		fog_texture = null
		_fog_cells.clear()
		_fog_revision = -1
		return
	if _fog_revision == sight.revision and _viewing_player == local_player:
		return
	var cells: PackedByteArray = sight.cells_for(local_player)
	_fog_revision = sight.revision
	if fog_texture != null and fog_texture.get_size() == Vector2(sight.size) and _fog_cells == cells:
		return
	_fog_cells = cells.duplicate()
	var pixels := PackedByteArray()
	pixels.resize(sight.size.x * sight.size.y * 4)
	for index in range(sight.size.x * sight.size.y):
		var state: int = cells[index] if index < cells.size() else 0
		pixels[index * 4 + 3] = FOG_ALPHA[state]
	var mask := Image.create_from_data(sight.size.x, sight.size.y, false, Image.FORMAT_RGBA8, pixels)
	if fog_texture == null or fog_texture.get_size() != Vector2(sight.size):
		fog_texture = ImageTexture.create_from_image(mask)
		_fog_material.set_shader_parameter("sight_mask", fog_texture)
		_fog_material.set_shader_parameter("grid_extent", Vector2(sight.size) * SimEngine.Vision.CELL_SIZE)
	else:
		fog_texture.update(mask)
	_fog_quad.show()

func _setup_living_ground() -> void:
	_living_ground_mesh = MeshInstance3D.new()
	_living_ground_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_living_ground_material = ShaderMaterial.new()
	_living_ground_material.shader = preload("res://scripts/rts_living_ground.gdshader")
	var pattern := _noise_mat("living_ground", Color("#251626"), Color("#704465"), 0.024, 15.0, 4)
	_living_ground_material.set_shader_parameter("ground_pattern", pattern.albedo_texture)
	_living_ground_mesh.material_override = _living_ground_material
	add_child(_living_ground_mesh)

func _sync_living_ground(local_player: int) -> void:
	if _living_ground_mesh == null:
		return
	var ground := SimEngine.living_ground
	var sight_revision: int = SimEngine.vision.revision if SimEngine.vision != null else 0
	if ground.revision == _living_ground_revision and sight_revision == _living_ground_sight_revision and _viewing_player == local_player:
		return
	_living_ground_revision = ground.revision
	_living_ground_sight_revision = sight_revision
	var visible_cells := SimEngine.visible_living_ground_cells(local_player)
	if visible_cells == _living_ground_cells:
		return
	_living_ground_cells = visible_cells
	living_ground_visible_count = visible_cells.size()
	if visible_cells.is_empty():
		_living_ground_mesh.mesh = null
		living_ground_texture = null
		return
	var mask := Image.create(ground.size.x, ground.size.y, false, Image.FORMAT_RGBA8)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for cell in visible_cells:
		mask.set_pixelv(cell, Color("#9a5a91"))
		var rect := ground.cell_rect(cell)
		var top_right := Vector2(rect.end.x, rect.position.y)
		var bottom_left := Vector2(rect.position.x, rect.end.y)
		for point in [rect.position, top_right, bottom_left, top_right, rect.end, bottom_left]:
			var elevation := SimEngine.get_elevation_at(point.lerp(rect.get_center(), 0.001))
			surface.add_vertex(Vector3(point.x, elevation + 0.18, point.y))
	surface.generate_normals()
	_living_ground_mesh.mesh = surface.commit()
	if living_ground_texture == null:
		living_ground_texture = ImageTexture.create_from_image(mask)
		_living_ground_material.set_shader_parameter("ground_mask", living_ground_texture)
		_living_ground_material.set_shader_parameter("grid_extent", Vector2(ground.size) * SimEngine.LivingGround.CELL_SIZE)
	else:
		living_ground_texture.update(mask)

func _setup_environment_and_camera() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#070e1c") if SimEngine.terrain_style == "basalt" else Color("#2b241f")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#c9d3e3")
	env.ambient_light_energy = 0.30
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	world_env.environment = env
	add_child(world_env)

	dir_light = DirectionalLight3D.new()
	dir_light.rotation_degrees = Vector3(-52.0, -38.0, 0.0)
	dir_light.light_energy = 0.6
	dir_light.light_color = Color("#fff0d8")
	dir_light.shadow_enabled = true
	dir_light.directional_shadow_max_distance = 190.0
	dir_light.shadow_bias = 0.06
	dir_light.shadow_blur = 1.4
	add_child(dir_light)

	camera_3d = Camera3D.new()
	camera_3d.fov = 28.0 if SimEngine.is_coop() else 42.0
	camera_3d.near = 1.0
	camera_3d.far = 1200.0
	camera_3d.rotation_degrees = Vector3(-CAM_PITCH_DEG, 0.0, 0.0)
	camera_3d.current = true
	add_child(camera_3d)
	set_focus(Vector2(SimEngine.map_width * 0.5, SimEngine.map_height * 0.5), cam_height)

# ---------------------------------------------------------------------------
# Camera
# ---------------------------------------------------------------------------
func _z_offset(h: float) -> float:
	return h / tan(deg_to_rad(CAM_PITCH_DEG))

func get_focus() -> Vector2:
	return Vector2(camera_3d.position.x, camera_3d.position.z - _z_offset(cam_height))

func set_focus(focus: Vector2, height: float = -1.0) -> void:
	if height > 0.0:
		cam_height = clampf(height, CAM_MIN_H, CAM_MAX_H)
	if camera_3d and SimEngine.is_coop():
		camera_3d.fov = lerpf(28.0, 54.0, clampf((cam_height - 120.0) / 200.0, 0.0, 1.0))
	var f := Vector2(
		clampf(focus.x, 12.0, maxf(12.0, SimEngine.map_width - 12.0)),
		clampf(focus.y, 8.0, maxf(8.0, SimEngine.map_height - 8.0))
	)
	var ground := 0.0
	if SimEngine.terrain_grid:
		var bounds := SimEngine.terrain_grid.bounds
		f = f.clamp(bounds.position, bounds.end)
		ground = maxf(SimEngine.get_elevation_at(f), SimEngine.terrain_grid.WATER_SURFACE)
	camera_3d.position = Vector3(f.x, cam_height + ground, f.y + _z_offset(cam_height))

func pan(delta_world: Vector2) -> void:
	set_focus(get_focus() + delta_world)

func zoom_by(step: float) -> void:
	set_focus(get_focus(), cam_height + step)

# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------
func _get_mat(key: String, albedo: Color, emission: Color = Color.BLACK, metallic: float = 0.2, roughness: float = 0.6) -> StandardMaterial3D:
	if mat_cache.has(key):
		return mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = roughness
	if emission != Color.BLACK:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = 1.4
	mat_cache[key] = m
	return m

func _noise_mat(key: String, c_dark: Color, c_light: Color, freq: float, tile: float, octaves: int = 5, gain: float = 0.55) -> StandardMaterial3D:
	if mat_cache.has(key):
		return mat_cache[key]
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_octaves = octaves
	n.fractal_gain = gain
	n.seed = hash(key) & 0xffff
	var g := Gradient.new()
	g.set_color(0, c_dark)
	g.set_color(1, c_light)
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.noise = n
	t.color_ramp = g
	var m := StandardMaterial3D.new()
	m.albedo_texture = t
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / tile
	m.roughness = 0.95
	m.metallic = 0.0
	mat_cache[key] = m
	return m

# ---------------------------------------------------------------------------
# Static terrain
# ---------------------------------------------------------------------------
func _on_scenario_loaded(_name: String) -> void:
	if is_instance_valid(_campaign_firewall):
		_campaign_firewall.queue_free()
		_campaign_firewall = null
	if is_instance_valid(_campaign_lava):
		_campaign_lava.queue_free()
		_campaign_lava = null
	dir_light.light_energy = 0.6
	dir_light.light_color = Color("#fff0d8")
	world_env.environment.ambient_light_energy = 0.30
	world_env.environment.background_color = Color("#070e1c") if SimEngine.terrain_style == "basalt" else Color("#2b241f")
	if camera_3d:
		camera_3d.fov = 28.0 if SimEngine.is_coop() else 42.0
	_fog_revision = -1
	_living_ground_revision = -1
	_living_ground_sight_revision = -1
	_living_ground_cells.clear()
	living_ground_visible_count = 0
	living_ground_texture = null
	if _living_ground_mesh != null:
		_living_ground_mesh.mesh = null
	_rebuild_static_3d_map()

func _clear_children(n: Node) -> void:
	for c in n.get_children():
		# Rebuilds may happen twice in one frame. Detach immediately so batching
		# cannot bake a queued-for-deletion map into its replacement.
		n.remove_child(c)
		c.queue_free()

func _terrain_box(size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = pos
	mi.material_override = m
	terrain_root.add_child(mi)
	return mi

func _terrain_polygon(polygon: PackedVector2Array, height: float, material: Material, uv_transform := Transform2D.IDENTITY) -> void:
	var indices = Geometry2D.triangulate_polygon(polygon)
	if indices.is_empty():
		return
	var surface = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in indices:
		var point = polygon[index]
		surface.set_normal(Vector3.UP)
		surface.set_uv(uv_transform * point)
		surface.add_vertex(Vector3(point.x, height, point.y))
	var mesh = MeshInstance3D.new()
	mesh.mesh = surface.commit()
	mesh.material_override = material
	terrain_root.add_child(mesh)

func _campaign_bridge_uv(deck: PackedVector2Array) -> Transform2D:
	var axis := Vector2.RIGHT
	var longest := 0.0
	for i in deck.size():
		var edge := deck[(i + 1) % deck.size()] - deck[i]
		if edge.length_squared() > longest:
			longest = edge.length_squared()
			axis = edge.normalized()
	var across := axis.orthogonal()
	var left := INF
	var right := -INF
	for point in deck:
		var offset := point.dot(across)
		left = minf(left, offset)
		right = maxf(right, offset)
	var width := maxf(1.0, right - left)
	across /= width
	return Transform2D(Vector2(across.x, axis.x), Vector2(across.y, axis.y),
		Vector2(-left / width, -deck[0].dot(axis)))

func _campaign_texture(path: String) -> Texture2D:
	var art := Image.new()
	# Source launches can run without an editor import. Exports use the packed texture.
	if not FileAccess.file_exists(path):
		var imported := load(path) as Texture2D
		if imported == null:
			return null
		art = imported.get_image()
		if art.has_mipmaps():
			return imported
		if art.is_compressed() and art.decompress() != OK:
			return imported
	elif art.load_webp_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		return null
	art.generate_mipmaps()
	return ImageTexture.create_from_image(art)

func _campaign_paving() -> StandardMaterial3D:
	var key := "campaign_paving"
	if mat_cache.has(key):
		return mat_cache[key]
	var material := StandardMaterial3D.new()
	material.albedo_texture = _campaign_texture("res://assets/terrain/military-paving.webp")
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3(1.0 / 44.0, 1.0 / 39.0, 1.0 / 39.0)
	material.roughness = 0.95
	mat_cache[key] = material
	return material

func _campaign_badlands(assault: bool) -> ShaderMaterial:
	var key := "vesper_badlands" if assault else "frontier_badlands"
	if mat_cache.has(key):
		return mat_cache[key]
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/rts_campaign_badlands.gdshader")
	material.set_shader_parameter("sandstone", _campaign_texture("res://assets/terrain/badlands.webp"))
	material.set_shader_parameter("shade", 0.9 if assault else 0.72)
	mat_cache[key] = material
	return material

func _campaign_bridge(paving: Texture2D) -> ShaderMaterial:
	var key := "campaign_bridge"
	if mat_cache.has(key):
		return mat_cache[key]
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/rts_campaign_bridge.gdshader")
	material.set_shader_parameter("paving", paving)
	mat_cache[key] = material
	return material

func _subtract_rect(r: Rect2, hole: Rect2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var inter := r.intersection(hole)
	if inter.size.x <= 0.0 or inter.size.y <= 0.0:
		out.append(r)
		return out
	if inter.position.x > r.position.x:
		out.append(Rect2(r.position.x, r.position.y, inter.position.x - r.position.x, r.size.y))
	if inter.end.x < r.end.x:
		out.append(Rect2(inter.end.x, r.position.y, r.end.x - inter.end.x, r.size.y))
	if inter.position.y > r.position.y:
		out.append(Rect2(inter.position.x, r.position.y, inter.size.x, inter.position.y - r.position.y))
	if inter.end.y < r.end.y:
		out.append(Rect2(inter.position.x, inter.end.y, inter.size.x, r.end.y - inter.end.y))
	return out

func _rebuild_static_3d_map() -> void:
	_clear_children(terrain_root)
	_clear_children(decor_root)
	_clear_children(resources_root)
	_clear_children(units_root)
	_clear_children(fx_root)
	unit_nodes.clear()
	_unit_views.clear()
	_howitzer_transforms.clear()
	_building_memory_nodes.clear()
	_unit_batches.clear()
	_last_unit_batch_transforms.clear()
	resource_nodes.clear()
	_campaign_pickups.clear()
	_campaign_beacons.clear()
	build_blueprints.clear()
	landing_orders.clear()
	active_fx.clear()
	_pooled_weapon_effects.clear()
	_firebomb_nodes.clear()
	_borer_projectile_nodes.clear()
	_borer_motions.clear()
	_mineral_sparks.clear()
	_mineral_contact_glints.clear()
	_mineral_spark_emit_at.clear()
	_mineral_spark_batch = null
	_flight_fx_last_tick = -1
	_flight_fx_subtick = 0.0
	_last_pos.clear()

	var mw := SimEngine.map_width
	var mh := SimEngine.map_height
	var campaign := SimEngine.campaign != null
	var assault := campaign and SimEngine.campaign.mission_index == SimEngine.Campaign.ASSAULT
	var ground_material: Material
	var low: Material
	var high: StandardMaterial3D
	var rock: StandardMaterial3D
	var path: StandardMaterial3D
	var water: StandardMaterial3D
	var shore: StandardMaterial3D
	if campaign:
		ground_material = _campaign_badlands(assault)
		low = ground_material
		rock = _noise_mat("campaign_cliff", Color("#39291f"), Color("#85634d"), 0.047, 14.0, 5, 0.64)
		high = _campaign_paving()
		path = high
		water = _noise_mat("campaign_water", Color("#242e3e"), Color("#364353"), 0.014, 25.0, 3, 0.38)
		water.uv1_scale = Vector3(0.4, 1.0, 1.0) / 25.0
		shore = _noise_mat("campaign_shore", Color("#3a2c25"), Color("#786658"), 0.075, 9.0)
		if assault:
			low = high
		elif SimEngine.campaign.mission_index == SimEngine.Campaign.RECOVERY:
			low = _noise_mat("white_ridge_ground", Color("#5a4430"), Color("#a4845c"), 0.027, 32.0, 5, 0.64)
		elif SimEngine.campaign.mission_index == SimEngine.Campaign.EVACUATION:
			low = _noise_mat("bracken_grass", Color("#35442a"), Color("#798452"), 0.027, 29.0, 5, 0.6)
			rock = _noise_mat("bracken_cliff", Color("#423d35"), Color("#857b63"), 0.046, 13.0)
	else:
		var basalt := SimEngine.terrain_style == "basalt"
		low = _noise_mat("basalt_ground", Color("#32454d"), Color("#66787b"), 0.019, 44.0) if basalt else _noise_mat("low_ground", Color("#33452a"), Color("#617243"), 0.012, 46.0)
		high = _noise_mat("basalt_shelf", Color("#465761"), Color("#829396"), 0.014, 40.0) if basalt else _noise_mat("high_ground", Color("#625640"), Color("#b0a283"), 0.014, 40.0)
		rock = _noise_mat("basalt_cliff", Color("#232c38"), Color("#4c5b68"), 0.034, 17.0, 4, 0.6) if basalt else _noise_mat("rock", Color("#3a3029"), Color("#5d4e42"), 0.03, 14.0, 4, 0.6)
		path = _noise_mat("basalt_crossing", Color("#545b61"), Color("#828583"), 0.03, 19.0) if basalt else _noise_mat("ramp", Color("#7d6b4b"), Color("#a08c64"), 0.02, 24.0)
		water = _noise_mat("basalt_water", Color("#0d3743"), Color("#3295a0"), 0.04, 19.0) if basalt else _noise_mat("river_water", Color("#102c4b"), Color("#39718b"), 0.04, 16.0)
		shore = _noise_mat("basalt_bank", Color("#253f44"), Color("#567276"), 0.07, 10.0) if basalt else _noise_mat("river_bank", Color("#34352f"), Color("#8c8772"), 0.08, 10.0)
		if not SimEngine.ground_regions.is_empty():
			ground_material = _noise_mat("campaign_badlands", Color("#261e1d"), Color("#5b3729"), 0.022, 34.0)

	# Low ground
	if SimEngine.ground_regions.is_empty():
		ground_material = low
	else:
		if low is StandardMaterial3D:
			low.cull_mode = BaseMaterial3D.CULL_DISABLED
		for region in SimEngine.ground_regions:
			_terrain_polygon(region, 0.012, low)
	if SimEngine.terrain_grid:
		var road := _noise_mat("bracken_road", Color("#534937"), Color("#84765a"), 0.06, 16.0, 4)
		if SimEngine.terrain_style == "basalt":
			ground_material = _noise_mat("ulnar_basalt_deck", Color("#283954"), Color("#4b648b"), 0.042, 24.0)
			rock = _noise_mat("ulnar_basalt_cliff", Color("#111a2c"), Color("#283956"), 0.048, 15.0)
			road = _noise_mat("ulnar_basalt_road", Color("#3b5276"), Color("#637ea9"), 0.045, 18.0, 4)
			water = _get_mat("ulnar_void_chasm", Color("#081022"))
		if SimEngine.campaign != null and SimEngine.campaign.remaining != null:
			var tileset: String = SimEngine.campaign.remaining.data.get("tileset", "")
			if tileset in ["Castanar", "Valhalla", "Korhal", "BraxisAlpha", "Ulnar"]:
				ground_material = _noise_mat("campaign_deck_" + tileset, Color("#26313b"), Color("#535b62"), 0.055, 18.0)
				rock = _noise_mat("campaign_bulkhead", Color("#19232d"), Color("#465464"), 0.04, 16.0)
				road = _noise_mat("campaign_deck_lane", Color("#3b4850"), Color("#65727a"), 0.05, 16.0)
			elif tileset == "Haven":
				ground_material = _noise_mat("haven_meadow", Color("#3a4832"), Color("#758158"), 0.03, 25.0)
			elif tileset in ["Char", "Typhon"]:
				ground_material = _noise_mat("volcanic_campaign", Color("#34201c"), Color("#905237"), 0.04, 23.0)
				if tileset == "Char":
					var lava := _get_mat("char_lava", Color("#a82e08"))
					lava.emission_enabled = true
					lava.emission = Color("#b93808")
					lava.emission_energy_multiplier = 1.3
					water = lava
			elif tileset in ["Aiur", "ZhakulDas", "Ulaan", "Shakuras"]:
				ground_material = _noise_mat("concord_ruins_" + tileset, Color("#34423f"), Color("#737d64"), 0.035, 26.0)
		if SimEngine.campaign != null and SimEngine.campaign.mission_index == SimEngine.Campaign.GAS:
			ground_material = _noise_mat("verdant_ground", Color("#293b2b"), Color("#546449"), 0.045, 28.0)
		elif SimEngine.campaign != null and SimEngine.campaign.mission_index == SimEngine.Campaign.CONTRACT:
			ground_material = _noise_mat("scrapyard_deck", Color("#303a39"), Color("#58615b"), 0.04, 22.0)
			rock = _noise_mat("scrapyard_bulkhead", Color("#222829"), Color("#49504e"), 0.06, 11.0)
			road = _noise_mat("scrapyard_ramp", Color("#464238"), Color("#737168"), 0.05, 18.0, 4)
			water = _get_mat("scrapyard_void", Color("#181e24"))
		_build_terrain_grid(ground_material, rock, road, water)
	else:
		_terrain_box(Vector3(mw, 1.0, mh), Vector3(mw * 0.5, -0.5, mh * 0.5), ground_material)
	water.cull_mode = BaseMaterial3D.CULL_DISABLED
	water.roughness = 0.35
	shore.cull_mode = BaseMaterial3D.CULL_DISABLED
	for polygon in SimEngine.water_polygons:
		for bank in Geometry2D.offset_polygon(polygon, 1.1, Geometry2D.JOIN_ROUND):
			_terrain_polygon(bank, 0.025, shore)
		_terrain_polygon(polygon, 0.055, water)
	for bridge in SimEngine.land_bridges:
		_terrain_box(Vector3(bridge.size.x, 0.16, bridge.size.y), Vector3(bridge.get_center().x, 0.08, bridge.get_center().y), path)
	if not SimEngine.bridge_decks.is_empty():
		path.cull_mode = BaseMaterial3D.CULL_DISABLED
		for deck in SimEngine.bridge_decks:
			if campaign:
				_terrain_polygon(deck, 0.085, _campaign_bridge(high.albedo_texture), _campaign_bridge_uv(deck))
			else:
				_terrain_polygon(deck, 0.085, path)
	for rect in SimEngine.merged_terrain_rects("land"):
		_terrain_box(Vector3(rect.size.x, 0.16, rect.size.y), Vector3(rect.get_center().x, 0.08, rect.get_center().y), low)
	_build_brush_cover()
	if not SimEngine.watch_stations.is_empty():
		var platform := _get_mat("watch_platform", Color("#37414d"))
		var transmitter := _get_mat("watch_transmitter", Color("#8eafc1"), Color("#223e4a"))
		for station in SimEngine.watch_stations:
			var pos: Vector2 = station.pos
			var elevation := SimEngine.get_elevation_at(pos)
			_terrain_box(Vector3(3.4, 0.2, 3.4), Vector3(pos.x, elevation + 0.18, pos.y), platform)
			_terrain_box(Vector3(0.42, 3.1, 0.42), Vector3(pos.x - 1.2, elevation + 1.65, pos.y - 1.2), platform)
			_terrain_box(Vector3(1.4, 0.35, 0.65), Vector3(pos.x - 1.2, elevation + 3.18, pos.y - 1.2), transmitter)

	# Rock rim around the map so the camera never sees the void
	var rim := 18.0
	_terrain_box(Vector3(mw + rim * 2.0, 6.0, rim), Vector3(mw * 0.5, 2.0, -rim * 0.5), rock)
	_terrain_box(Vector3(mw + rim * 2.0, 6.0, rim), Vector3(mw * 0.5, 2.0, mh + rim * 0.5), rock)
	_terrain_box(Vector3(rim, 6.0, mh), Vector3(-rim * 0.5, 2.0, mh * 0.5), rock)
	_terrain_box(Vector3(rim, 6.0, mh), Vector3(mw + rim * 0.5, 2.0, mh * 0.5), rock)
	var rim_rng := RandomNumberGenerator.new()
	rim_rng.seed = 991
	for side in range(4):
		var n_b := int((mw if side < 2 else mh) / 2.6)
		for i in range(n_b):
			var along := (float(i) + rim_rng.randf()) / float(n_b) * (mw if side < 2 else mh)
			var depth := rim_rng.randf_range(0.5, 7.0)
			var bp := Vector3.ZERO
			match side:
				0: bp = Vector3(along, 0, -depth)
				1: bp = Vector3(along, 0, mh + depth)
				2: bp = Vector3(-depth, 0, along)
				3: bp = Vector3(mw + depth, 0, along)
			var bs := rim_rng.randf_range(1.8, 3.8)
			var b_mi := MeshInstance3D.new()
			var b_sph := SphereMesh.new()
			b_sph.radius = bs
			b_sph.height = bs * 1.6
			b_sph.radial_segments = 9
			b_sph.rings = 5
			b_mi.mesh = b_sph
			b_mi.material_override = rock
			b_mi.position = Vector3(bp.x, 4.4 + rim_rng.randf() * 0.8, bp.z)
			b_mi.rotation_degrees = Vector3(rim_rng.randf() * 40.0, rim_rng.randf() * 360.0, rim_rng.randf() * 40.0)
			terrain_root.add_child(b_mi)

	# Plateaus: carve the ramp footprints out so the ramp meets the lip cleanly
	for hg in SimEngine.high_ground_zones:
		var pieces: Array[Rect2] = [hg]
		for rmp in SimEngine.ramps:
			var next: Array[Rect2] = []
			for pc in pieces:
				next.append_array(_subtract_rect(pc, rmp))
			pieces = next
		for pc in pieces:
			if pc.size.x < 0.1 or pc.size.y < 0.1:
				continue
			var cx := pc.position.x + pc.size.x * 0.5
			var cz := pc.position.y + pc.size.y * 0.5
			_terrain_box(Vector3(pc.size.x, GROUND_TOP - 0.3, pc.size.y), Vector3(cx, (GROUND_TOP - 0.3) * 0.5, cz), rock)
			_terrain_box(Vector3(pc.size.x, 0.34, pc.size.y), Vector3(cx, GROUND_TOP - 0.17, cz), high)

	# The wedge's high end meets the plateau used by simulation elevation.
	for rmp in SimEngine.ramps:
		var prism := PrismMesh.new()
		prism.size = Vector3(rmp.size.x, GROUND_TOP, rmp.size.y)
		prism.left_to_right = 0.0
		var rmi := MeshInstance3D.new()
		rmi.mesh = prism
		rmi.material_override = path
		rmi.position = Vector3(rmp.position.x + rmp.size.x * 0.5, GROUND_TOP * 0.5, rmp.position.y + rmp.size.y * 0.5)
		if SimEngine.ramp_rises_east(rmp, SimEngine.high_ground_zones):
			rmi.rotation.y = PI
		terrain_root.add_child(rmi)

	# Cliff walls: dark rock core, ragged boulders on top
	var rng := RandomNumberGenerator.new()
	rng.seed = 7731
	for obs in SimEngine.terrain_obstacles:
		if assault:
			_vesper_block(obs)
			continue
		var h := 5.2
		var cx2 := obs.position.x + obs.size.x * 0.5
		var cz2 := obs.position.y + obs.size.y * 0.5
		_terrain_box(Vector3(obs.size.x, h, obs.size.y), Vector3(cx2, h * 0.5, cz2), rock)
		var long_axis_z := obs.size.y >= obs.size.x
		var length := obs.size.y if long_axis_z else obs.size.x
		var count := int(length / 2.2)
		for i in range(count):
			var t := (float(i) + rng.randf()) / float(maxi(1, count))
			var px := cx2 + (rng.randf_range(-0.35, 0.35) * obs.size.x if long_axis_z else (t - 0.5) * length)
			var pz := cz2 + ((t - 0.5) * length if long_axis_z else rng.randf_range(-0.35, 0.35) * obs.size.y)
			var s := rng.randf_range(1.5, 3.0)
			var boulder := MeshInstance3D.new()
			var sph := SphereMesh.new()
			sph.radius = s
			sph.height = s * 1.7
			sph.radial_segments = 9
			sph.rings = 5
			boulder.mesh = sph
			boulder.material_override = rock
			boulder.position = Vector3(px, h - 0.4 + rng.randf() * 0.5, pz)
			boulder.rotation_degrees = Vector3(rng.randf() * 40.0, rng.randf() * 360.0, rng.randf() * 40.0)
			terrain_root.add_child(boulder)

	if not SimEngine.cliff_polygons.is_empty():
		var is_basalt := SimEngine.terrain_style == "basalt"
		var cliff_ledge := _noise_mat("basalt_cliff_ledge", Color("#2a3746"), Color("#566977"), 0.028, 22.0, 4, 0.55) if is_basalt else rock
		var cliff_upper := _noise_mat("basalt_cliff_upper", Color("#19222e"), Color("#374655"), 0.032, 18.0, 4, 0.6) if is_basalt else rock
		var cliff_curb := _get_mat("basalt_cliff_curb", Color("#1c2530"), Color.BLACK, 0.08, 0.92)
		for poly in SimEngine.cliff_polygons:
			_build_cliff_massif(poly, rock, cliff_ledge, cliff_upper, cliff_curb, rng)
	if SimEngine.terrain_style == "basalt" and SimEngine.is_coop():
		_build_sanctuary_plaza(high, path)

	if SimEngine.campaign != null:
		_campaign_landmark(assault)
	_scatter_decor()
	_batch_static_geometry(decor_root)
	_batch_static_geometry(terrain_root)
	if SimEngine.unlimited_resources:
		# Unlimited crystal fields never shrink or disappear. Bake their facets
		# into the same spatial batches; finite deposits retain independent meshes.
		for tag in SimEngine.resources:
			var resource: Dictionary = SimEngine.resources[tag]
			if resource.resource_type != "crystal_field":
				continue
			_add_resource_node(resource)
		_batch_static_geometry(resources_root)

func _add_resource_node(resource: Dictionary) -> Node3D:
	var node := Models.build_resource(resource.resource_type, resource.tag, resource.rich)
	if resource.resource_type == "crystal_field":
		var shards: Array[AABB] = []
		var cluster := AABB()
		for child in node.get_children():
			if child is MeshInstance3D and child.name.begins_with("Crystal"):
				var bounds: AABB = child.transform * child.get_aabb()
				cluster = cluster.merge(bounds) if not shards.is_empty() else bounds
				shards.append(bounds)
		# Keep these local bounds when the crystal meshes are baked into a batch.
		node.set_meta("crystal_pick_bounds", shards)
		node.set_meta("crystal_center_height", cluster.get_center().y)
	resources_root.add_child(node)
	node.position = Vector3(resource.pos.x, SimEngine.get_elevation_at(resource.pos), resource.pos.y)
	resource_nodes[resource.tag] = node
	return node

func crystal_at_screen(screen: Vector2, player: int) -> int:
	var origin := camera_3d.project_ray_origin(screen)
	var direction := camera_3d.project_ray_normal(screen)
	var best_tag := 0
	var best_depth := INF
	for tag in resource_nodes:
		var node: Node3D = resource_nodes[tag]
		if not node.has_meta("crystal_pick_bounds"):
			continue
		var resource: Dictionary = SimEngine.resources.get(tag, {})
		if resource.is_empty() or not SimEngine.deposit_present(resource) or not SimEngine.can_see_position(player, resource.pos):
			continue
		var transform := node.global_transform
		var local := transform.affine_inverse()
		var local_origin := local * origin
		var local_direction := local.basis * direction
		for bounds: AABB in node.get_meta("crystal_pick_bounds"):
			var hit: Variant = bounds.intersects_ray(local_origin, local_direction)
			if hit is Vector3:
				var depth := origin.distance_squared_to(transform * hit)
				if depth < best_depth:
					best_depth = depth
					best_tag = tag
	return best_tag

func crystal_center_height(tag: int) -> float:
	var node: Node3D = resource_nodes.get(tag)
	return float(node.get_meta("crystal_center_height", 0.0)) * node.scale.y if node else 0.0

func _vesper_block(footprint: Rect2) -> void:
	var center := footprint.get_center()
	var width := footprint.size.x
	var depth := footprint.size.y
	var wall := _get_mat("vesper_wall", Color("#555b68"))
	var steel := _get_mat("vesper_roof", Color("#2a3445"))
	var windows := _get_mat("vesper_windows", Color("#6bced6"), Color("#397883"))
	_terrain_box(Vector3(width, 5.2, depth), Vector3(center.x, 2.6, center.y), wall)
	_terrain_box(Vector3(width + 0.15, 0.32, depth + 0.15), Vector3(center.x, 5.3, center.y), steel)
	_terrain_box(Vector3(width * 0.35, 1.4, depth * 0.44), Vector3(center.x + width * 0.19, 6.12, center.y - depth * 0.1), steel)
	for offset in [-1, 1]:
		_terrain_box(Vector3(width - 1.7, 0.32, 0.14), Vector3(center.x, 3.55, center.y + offset * depth * 0.5), windows)
		_terrain_box(Vector3(0.14, 0.32, depth - 1.7), Vector3(center.x + offset * width * 0.5, 3.55, center.y), windows)

func _campaign_landmark(assault: bool) -> void:
	var steel := _get_mat("campaign_pad", Color("#2c3a48"))
	var lights := _get_mat("campaign_lights", Color("#8ceef1"), Color("#63b6c0"))
	var mission = SimEngine.campaign
	if assault:
		var hq: Vector2 = mission.CHECKPOINTS.back().point
		_terrain_box(Vector3(9, 0.12, 8), Vector3(hq.x, 0.06, hq.y), steel)
		_campaign_road(PackedVector2Array([
			Vector2(121, 114), Vector2(122, 132), Vector2(117, 142), Vector2(95, 141),
			Vector2(60, 140), Vector2(36, 129), Vector2(32, 118), Vector2(41, 104),
			Vector2(55, 95), Vector2(48, 82), Vector2(37, 75), Vector2(34, 69), Vector2(37, 59),
			Vector2(47, 46), Vector2(72, 38), Vector2(90, 32), Vector2(91, 22), Vector2(94, 11),
		]), Color("#333730"))
	elif mission.mission_index == mission.RECOVERY:
		var dig: Vector2 = mission.DIG_SITE
		_terrain_box(Vector3(9, 0.12, 7), Vector3(dig.x, 0.06, dig.y), steel)
		for offset in [-3.7, 3.7]:
			_terrain_box(Vector3(0.24, 0.17, 5.6), Vector3(dig.x + offset, 0.14, dig.y), lights)
		_campaign_road(PackedVector2Array([
			Vector2(106, 136), Vector2(114, 116), Vector2(113, 102), Vector2(105, 89),
			Vector2(88, 87), Vector2(70, 81), Vector2(59, 82), Vector2(49, 87),
			Vector2(36, 86), Vector2(34, 72), Vector2(32, 55), Vector2(39, 29),
		]), Color("#6f6250"))
		_campaign_road(PackedVector2Array([
			Vector2(31, 129), Vector2(41, 109), Vector2(42, 98), Vector2(49, 87),
		]), Color("#6f6250"))
	elif mission.mission_index == mission.EVACUATION:
		_bracken_landmarks(steel, lights)
	elif mission.mission_index == mission.RAIL:
		for track in mission.operation.tracks:
			_build_freight_track(track, steel)
	elif mission.mission_index == mission.REDSTONE:
		var bounds := SimEngine.terrain_grid.bounds
		var plane := PlaneMesh.new()
		plane.size = bounds.size
		var magma := ShaderMaterial.new()
		magma.shader = preload("res://scripts/rts_campaign_lava.gdshader")
		_campaign_lava = MeshInstance3D.new()
		_campaign_lava.mesh = plane
		_campaign_lava.material_override = magma
		_campaign_lava.position = Vector3(bounds.get_center().x, mission.frontier.lava_level, bounds.get_center().y)
		_campaign_lava.hide()
		add_child(_campaign_lava)
	elif mission.mission_index in [mission.DEFENSE, mission.QUARANTINE]:
		var pad: Vector2 = mission.Quarantine.LANDING if mission.quarantine != null else mission.LANDING_ZONE
		var height := SimEngine.get_elevation_at(pad)
		_terrain_box(Vector3(8.0, 0.14, 8.0), Vector3(pad.x, height + 0.07, pad.y), steel)
		for offset in [-3.7, 3.7]:
			_terrain_box(Vector3(0.24, 0.17, 6.9), Vector3(pad.x + offset, height + 0.14, pad.y), lights)
		_terrain_box(Vector3(2.2, 0.17, 0.24), Vector3(pad.x, height + 0.14, pad.y), lights)

func _build_terrain_grid(grass: Material, rock: Material, road: Material, water: Material) -> void:
	var grid := SimEngine.terrain_grid
	var materials := [grass, rock, road, water]
	for start_y in range(0, grid.size.y, 32):
		for start_x in range(0, grid.size.x, 32):
			var chunk := Vector3(start_x, 0.0, start_y)
			var surfaces := {}
			for y in range(start_y, mini(start_y + 32, grid.size.y)):
				for x in range(start_x, mini(start_x + 32, grid.size.x)):
					var a := Vector3(x, grid.vertex_height(x, y), y)
					var b := Vector3(x + 1, grid.vertex_height(x + 1, y), y)
					var c := Vector3(x, grid.vertex_height(x, y + 1), y + 1)
					var d := Vector3(x + 1, grid.vertex_height(x + 1, y + 1), y + 1)
					var surface := 2 if grid.road_at(x, y) else 0
					var kind := grid.cell_at(x, y)
					if kind == grid.CLIFF:
						surface = 1
					if kind == grid.WATER:
						var level := grid.WATER_SURFACE
						_grid_face(surfaces, 3, Vector3(a.x, level, a.z) - chunk, Vector3(b.x, level, b.z) - chunk, Vector3(c.x, level, c.z) - chunk)
						_grid_face(surfaces, 3, Vector3(d.x, level, d.z) - chunk, Vector3(c.x, level, c.z) - chunk, Vector3(b.x, level, b.z) - chunk)
					_grid_face(surfaces, surface, a - chunk, b - chunk, c - chunk)
					_grid_face(surfaces, surface, d - chunk, c - chunk, b - chunk)
			for surface in surfaces:
				var instance := MeshInstance3D.new()
				instance.position = chunk
				instance.mesh = surfaces[surface].commit()
				instance.material_override = materials[surface]
				terrain_root.add_child(instance)

func _grid_face(surfaces: Dictionary, material_index: int, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (c - a).cross(b - a).normalized()
	if normal.y < TerrainGrid.CLIFF_FACE_NORMAL_Y:
		material_index = 1
	if not surfaces.has(material_index):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surfaces[material_index] = surface
	var tool: SurfaceTool = surfaces[material_index]
	for vertex in [a, b, c]:
		tool.set_normal(normal)
		tool.add_vertex(vertex)

func _bracken_landmarks(steel: Material, lights: Material) -> void:
	var dock := Vector2(157.5, 52.5)
	var dock_height := SimEngine.get_elevation_at(dock)
	_terrain_box(Vector3(25.5, 0.16, 19.5), Vector3(dock.x, dock_height + 0.1, dock.y), steel)
	for offset in [-13.5, 13.5]:
		_terrain_box(Vector3(0.20, 0.1, 18.0), Vector3(dock.x + offset, dock_height + 0.22, dock.y), lights)
	for center in [Vector2(163.5, 57), Vector2(154.5, 46.5)]:
		var ship := Models.build("rampart_transport", 1)
		ship.position = Vector3(center.x, dock_height + 1.1, center.y)
		ship.rotation.y = PI
		terrain_root.add_child(ship)
	var soil := _noise_mat("bracken_field", Color("#4f4530"), Color("#7e6b41"), 0.08, 17.0)
	var crops := _get_mat("bracken_crops", Color("#72834f"))
	for field in [Rect2(66, 241.5, 24, 15), Rect2(126, 183, 15, 15)]:
		for row in range(1, int(field.size.y), 2):
			for col in range(1, int(field.size.x), 2):
				var point: Vector2 = field.position + Vector2(col, row)
				if SimEngine._is_point_blocked_by_static(point, 0.55):
					continue
				var height := SimEngine.get_elevation_at(point)
				_terrain_box(Vector3(1.8, 0.025, 1.8), Vector3(point.x, height + 0.035, point.y), soil)
				_terrain_box(Vector3(1.5, 0.15, 0.36), Vector3(point.x, height + 0.12, point.y), crops)

func _build_freight_track(points: PackedVector2Array, steel: Material) -> void:
	var parts := BoxMesh.new()
	parts.material = steel
	var ties := BoxMesh.new()
	ties.material = Models.mat("freight_ties", Color("#45372c"))
	var rail_transforms: Array[Transform3D] = []
	var tie_transforms: Array[Transform3D] = []
	for index in range(1, points.size()):
		var start := points[index - 1]
		var end := points[index]
		var angle := (end - start).angle()
		var distance := start.distance_to(end)
		var basis := Basis(Vector3.UP, -angle)
		var rail_basis := basis * Basis.from_scale(Vector3(distance + 0.04, 0.13, 0.13))
		var tie_basis := basis * Basis.from_scale(Vector3(0.27, 0.08, 2.45))
		for offset in [-0.78, 0.78]:
			var center: Vector2 = (start + end) * 0.5 + (end - start).normalized().orthogonal() * offset
			rail_transforms.append(Transform3D(rail_basis, Vector3(center.x, 0.15, center.y)))
		for step in range(1, floori(distance / 2.1) + 1):
			var point := start.lerp(end, step * 2.1 / distance)
			tie_transforms.append(Transform3D(tie_basis, Vector3(point.x, 0.05, point.y)))
	for batch in [[parts, rail_transforms], [ties, tie_transforms]]:
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.mesh = batch[0]
		mesh.instance_count = batch[1].size()
		for index in mesh.instance_count:
			mesh.set_instance_transform(index, batch[1][index])
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = mesh
		terrain_root.add_child(instance)

func _campaign_road(points: PackedVector2Array, color: Color) -> void:
	var road := _noise_mat("campaign_road_%s" % color.to_html(false), color.darkened(0.22), color.lightened(0.10), 0.065, 16.0, 4, 0.62)
	road.cull_mode = BaseMaterial3D.CULL_DISABLED
	for polygon in Geometry2D.offset_polyline(points, 3.7, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
		_terrain_polygon(polygon, 0.035, road)

func _build_brush_cover() -> void:
	var tiles := SimEngine.terrain_tiles.filter(func(tile): return tile.terrain == "brush")
	if tiles.is_empty():
		return
	var ground := _get_mat("brush_ground", Color("#284937"), Color.BLACK, 0.0, 1.0)
	var blades := CylinderMesh.new()
	blades.top_radius = 0.0
	blades.bottom_radius = 0.62
	blades.height = 1.0
	blades.radial_segments = 3
	blades.rings = 0
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_colors = true
	instances.mesh = blades
	instances.instance_count = tiles.size() * 7
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	var rng := RandomNumberGenerator.new()
	var index := 0
	for tile in tiles:
		var corner := Vector2(tile.x, tile.y)
		var center := corner + Vector2(2, 2)
		var elevation := SimEngine.get_elevation_at(center)
		_terrain_box(Vector3(4.0, 0.13, 4.0), Vector3(center.x, elevation + 0.065, center.y), ground)
		rng.seed = hash(Vector2i(corner))
		for _tuft in range(7):
			var point := corner + Vector2(rng.randf_range(0.45, 3.55), rng.randf_range(0.45, 3.55))
			var height := rng.randf_range(0.6, 1.7)
			var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(1.0, height, 1.0))
			var origin := Vector3(point.x, SimEngine.get_elevation_at(point) + height * 0.5 + 0.12, point.y)
			instances.set_instance_transform(index, Transform3D(basis, origin))
			instances.set_instance_color(index, Color("#376d47").lerp(Color("#7a9b58"), rng.randf()))
			index += 1
	var cover := MultiMeshInstance3D.new()
	cover.multimesh = instances
	cover.material_override = mat
	cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	terrain_root.add_child(cover)

func _batch_static_geometry(root: Node3D, chunked: bool = true) -> void:
	# Merge static surfaces by material in small world chunks. Hundreds of tiny
	# boulders/trees previously submitted separate draws in every shadow pass.
	# Chunks retain frustum culling, unlike a single mesh for the entire 256 map.
	var batches: Dictionary = {}
	var pending: Array[Node] = [root]
	var sources: Array[MeshInstance3D] = []
	while not pending.is_empty():
		var node = pending.pop_back()
		pending.append_array(node.get_children())
		if not node is MeshInstance3D or not node.mesh:
			continue
		var instance: MeshInstance3D = node
		var transform = instance.transform
		var parent = instance.get_parent()
		while parent != root:
			transform = parent.transform * transform
			parent = parent.get_parent()
		var chunk = Vector2i(int(floor(transform.origin.x / 32.0)), int(floor(transform.origin.z / 32.0))) if chunked else Vector2i.ZERO
		for surface in range(instance.mesh.get_surface_count()):
			var material = instance.get_active_material(surface)
			var key = "%s:%s:%s" % [chunk, material.get_instance_id() if material else 0, instance.cast_shadow]
			if not batches.has(key):
				var tool = SurfaceTool.new()
				tool.begin(Mesh.PRIMITIVE_TRIANGLES)
				batches[key] = {"tool": tool, "material": material, "shadow": instance.cast_shadow}
			batches[key].tool.append_from(instance.mesh, surface, transform)
		sources.append(instance)
	for batch in batches.values():
		var instance = MeshInstance3D.new()
		instance.mesh = batch.tool.commit()
		instance.material_override = batch.material
		instance.cast_shadow = batch.shadow
		root.add_child(instance)
	for instance in sources:
		instance.get_parent().remove_child(instance)
		instance.queue_free()

func _extrude_polygon_tier(polygon: PackedVector2Array, y0: float, y1: float, wall_mat: Material, cap_mat: Material) -> void:
	if polygon.size() < 3:
		return
	var ring := polygon.duplicate()
	if not Geometry2D.is_polygon_clockwise(ring):
		ring.reverse()
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := ring.size()
	for i in range(n):
		var p0: Vector2 = ring[i]
		var p1: Vector2 = ring[(i + 1) % n]
		var edge := p1 - p0
		if edge.length_squared() < 0.0001:
			continue
		var out_n := Vector3(edge.y, 0.0, -edge.x).normalized()
		var bl := Vector3(p0.x, y0, p0.y)
		var br := Vector3(p1.x, y0, p1.y)
		var tr := Vector3(p1.x, y1, p1.y)
		var tl := Vector3(p0.x, y1, p0.y)
		for v in [bl, br, tr, bl, tr, tl]:
			walls.set_normal(out_n)
			walls.add_vertex(v)
	var wall_mi := MeshInstance3D.new()
	wall_mi.mesh = walls.commit()
	wall_mi.material_override = wall_mat
	terrain_root.add_child(wall_mi)

	var indices := Geometry2D.triangulate_polygon(ring)
	if not indices.is_empty():
		var cap := SurfaceTool.new()
		cap.begin(Mesh.PRIMITIVE_TRIANGLES)
		for idx in indices:
			var pt: Vector2 = ring[idx]
			cap.set_normal(Vector3.UP)
			cap.add_vertex(Vector3(pt.x, y1, pt.y))
		var cap_mi := MeshInstance3D.new()
		cap_mi.mesh = cap.commit()
		cap_mi.material_override = cap_mat
		terrain_root.add_child(cap_mi)

func _build_cliff_massif(polygon: PackedVector2Array, rock: Material, ledge: Material, upper: Material, curb: Material, rng: RandomNumberGenerator) -> void:
	_extrude_polygon_tier(polygon, 0.0, 0.42, curb, curb)
	_extrude_polygon_tier(polygon, 0.40, 3.6, rock, ledge)
	for inner in Geometry2D.offset_polygon(polygon, -3.4, Geometry2D.JOIN_SQUARE):
		_extrude_polygon_tier(inner, 3.58, 5.9, rock, upper)
	for ridge in Geometry2D.offset_polygon(polygon, -11.5, Geometry2D.JOIN_SQUARE):
		_extrude_polygon_tier(ridge, 5.88, 7.2, rock, ledge)
		var r_len := ridge.size()
		for i in range(r_len):
			var ra: Vector2 = ridge[i]
			var rb: Vector2 = ridge[(i + 1) % r_len]
			var r_steps := int(ra.distance_to(rb) / 7.5)
			for rs_i in range(r_steps):
				var rt := (float(rs_i) + rng.randf_range(0.2, 0.8)) / float(maxi(1, r_steps))
				var rp := ra.lerp(rb, rt)
				var r_rad := rng.randf_range(1.8, 3.1)
				var crag := MeshInstance3D.new()
				var csph := SphereMesh.new()
				csph.radius = r_rad
				csph.height = r_rad * 1.35
				csph.radial_segments = 7
				csph.rings = 4
				crag.mesh = csph
				crag.material_override = upper
				crag.position = Vector3(rp.x, 7.05 + rng.randf_range(-0.2, 0.45), rp.y)
				crag.rotation_degrees = Vector3(rng.randf() * 25.0, rng.randf() * 360.0, rng.randf() * 25.0)
				terrain_root.add_child(crag)
	for rim_ring in Geometry2D.offset_polygon(polygon, -2.5, Geometry2D.JOIN_SQUARE):
		var rn := rim_ring.size()
		for i in range(rn):
			var a: Vector2 = rim_ring[i]
			var b: Vector2 = rim_ring[(i + 1) % rn]
			var seg_len := a.distance_to(b)
			var steps := int(seg_len / 5.2)
			for s_idx in range(steps):
				var t := (float(s_idx) + rng.randf_range(0.15, 0.85)) / float(maxi(1, steps))
				var pos2 := a.lerp(b, t)
				var rad := rng.randf_range(1.15, 1.75)
				var boulder := MeshInstance3D.new()
				var sph := SphereMesh.new()
				sph.radius = rad
				sph.height = rad * 1.45
				sph.radial_segments = 7
				sph.rings = 4
				boulder.mesh = sph
				boulder.material_override = rock
				boulder.position = Vector3(pos2.x, 3.55 + rng.randf_range(-0.15, 0.35), pos2.y)
				boulder.rotation_degrees = Vector3(rng.randf() * 28.0, rng.randf() * 360.0, rng.randf() * 28.0)
				terrain_root.add_child(boulder)

func _build_sanctuary_plaza(shelf_mat: Material, trim_mat: Material) -> void:
	var temple_pos := Vector2(SimEngine.map_width * 0.5, SimEngine.map_height * 0.45)
	for u in SimEngine.units.values():
		if u.get("unit_type", "") == "lantern_temple":
			temple_pos = u["pos"]
			break
	var elev := SimEngine.get_elevation_at(temple_pos)
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in range(8):
		var ang := PI * 0.125 + TAU * float(i) / 8.0
		outer.append(temple_pos + Vector2(cos(ang), sin(ang)) * 14.2)
		inner.append(temple_pos + Vector2(cos(ang), sin(ang)) * 8.6)
	_extrude_polygon_tier(outer, elev + 0.01, elev + 0.04, trim_mat, trim_mat)
	_extrude_polygon_tier(inner, elev + 0.035, elev + 0.075, shelf_mat, shelf_mat)

func _scatter_decor() -> void:
	if not SimEngine.decor_enabled:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242 + int(SimEngine.map_width) * 31 + int(SimEngine.map_height)
	var keep_out: Array[Vector3] = []
	for u in SimEngine.units.values():
		var extra_clear := 20.5 if (SimEngine.terrain_style == "basalt" and u.get("unit_type", "") == "lantern_temple") else float(u["radius"]) + 4.5
		keep_out.append(Vector3(u["pos"].x, u["pos"].y, extra_clear))
	for r in SimEngine.resources.values():
		keep_out.append(Vector3(r["pos"].x, r["pos"].y, float(r["radius"]) + 3.5))

	var pine_trunk := _get_mat("pine_trunk", Color("#4b3626"), Color.BLACK, 0.0, 0.9)
	var pine_a := _get_mat("pine_a", Color("#2f5233"), Color.BLACK, 0.0, 0.85)
	var pine_b := _get_mat("pine_b", Color("#3b6a3f"), Color.BLACK, 0.0, 0.85)
	var rock_m := _get_mat("decor_rock", Color("#6e665c"), Color.BLACK, 0.05, 0.95)
	var rock_d := _get_mat("decor_rock_dark", Color("#4d463f"), Color.BLACK, 0.05, 0.95)
	var shrub := _get_mat("shrub", Color("#46602f"), Color.BLACK, 0.0, 0.9)
	var glow := Models.mat("decor_crystal", Color("#4fd1ff"), Color("#38bdf8"), 1.0, 0.0, 0.2, 0.92)
	if SimEngine.terrain_style == "basalt":
		rock_m = _get_mat("basalt_decor", Color("#60707b"), Color.BLACK, 0.05, 0.95)
		rock_d = _get_mat("basalt_decor_dark", Color("#404e5b"), Color.BLACK, 0.05, 0.95)
		shrub = _get_mat("basalt_moss", Color("#415f59"), Color.BLACK, 0.0, 0.9)

	var attempts := int(SimEngine.map_width * SimEngine.map_height / 10.0)
	var max_decor := int(SimEngine.map_width * SimEngine.map_height / 75.0)
	var placed := 0
	for _i in range(attempts):
		if placed >= max_decor:
			break
		var p := Vector2(rng.randf_range(2.0, SimEngine.map_width - 2.0), rng.randf_range(2.0, SimEngine.map_height - 2.0))
		if SimEngine.is_water_at(p, 3.0) or SimEngine.is_cliff_at(p, 3.0):
			continue
		if SimEngine.terrain_grid and (SimEngine.terrain_grid.overlaps(p, 3.2, false, true) or SimEngine.terrain_grid.road_at(clampi(floori(p.x), 0, SimEngine.terrain_grid.size.x - 1), clampi(floori(p.y), 0, SimEngine.terrain_grid.size.y - 1))):
			continue
		var on_crossing = false
		for bridge in SimEngine.land_bridges:
			if bridge.grow(1.0).has_point(p):
				on_crossing = true
		if on_crossing:
			continue
		var blocked := false
		for o in keep_out:
			if p.distance_to(Vector2(o.x, o.y)) < o.z:
				blocked = true
				break
		if blocked:
			continue
		for obs in SimEngine.terrain_obstacles:
			if obs.grow(2.4).has_point(p):
				blocked = true
				break
		if blocked:
			continue
		for rmp in SimEngine.ramps:
			if rmp.grow(3.0).has_point(p):
				blocked = true
				break
		if blocked:
			continue
		var elev := SimEngine.get_elevation_at(p)
		var kind := rng.randf()
		var node := Node3D.new()
		node.position = Vector3(p.x, elev, p.y)
		node.rotation_degrees.y = rng.randf() * 360.0
		if SimEngine.terrain_style != "basalt" and elev < 1.0 and kind < 0.4:
			var s := rng.randf_range(0.5, 0.95)
			Models.cyl(node, 0.2 * s, 0.28 * s, 1.2 * s, pine_trunk, Vector3(0, 0.6 * s, 0), Vector3.ZERO, 6)
			Models.cone(node, 1.5 * s, 2.4 * s, pine_a, Vector3(0, 2.0 * s, 0), Vector3.ZERO, 7)
			Models.cone(node, 1.1 * s, 2.0 * s, pine_b, Vector3(0, 3.1 * s, 0), Vector3.ZERO, 7)
		elif kind < 0.78:
			var rs := rng.randf_range(0.6, 1.6)
			Models.sph(node, rs, rock_m if rng.randf() < 0.6 else rock_d, Vector3(0, rs * 0.3, 0), Vector3(1.0, 0.55, 0.8), 8)
			if rng.randf() < 0.5:
				Models.sph(node, rs * 0.55, rock_d, Vector3(rs * 0.9, rs * 0.15, rs * 0.3), Vector3(1.0, 0.6, 0.9), 7)
		elif kind < 0.9:
			var bs := rng.randf_range(0.4, 0.8)
			Models.sph(node, bs, shrub, Vector3(0, bs * 0.45, 0), Vector3(1.2, 0.7, 1.0), 8)
		else:
			for j in range(3):
				var h2 := rng.randf_range(0.9, 2.0)
				Models.cyl(node, 0.0, 0.26, h2, glow, Vector3(rng.randf_range(-0.5, 0.5), h2 * 0.5, rng.randf_range(-0.5, 0.5)), Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-12, 12)), 5)
		decor_root.add_child(node)
		placed += 1

# ---------------------------------------------------------------------------
# Per-frame sync with the sim
# ---------------------------------------------------------------------------
func sync_campaign_pickups(markers: Array) -> void:
	var visible := {}
	var beacon_visible := {}
	for marker in markers:
		if marker.get("kind", "") == "checkpoint":
			var b_pt := Vector2(marker.point[0], marker.point[1])
			beacon_visible[b_pt] = true
			if not _campaign_beacons.has(b_pt):
				var beacon := _build_checkpoint_beacon()
				beacon.position = Vector3(b_pt.x, SimEngine.get_elevation_at(b_pt) + 0.07, b_pt.y)
				fx_root.add_child(beacon)
				_campaign_beacons[b_pt] = beacon
			continue
		var kind: String = marker.get("pickup", marker.kind)
		var kind_index := CAMPAIGN_PICKUP_KINDS.find(kind)
		if kind_index < 0:
			continue
		var point := Vector2(marker.point[0], marker.point[1])
		var key := Vector3(point.x, kind_index, point.y)
		visible[key] = true
		if not _campaign_pickups.has(key):
			var model := Models.build_brood_sample() if kind == "brood_sample" else Models.instantiate_model("campaign_pickups/" + kind)
			if model == null:
				continue
			model.position = Vector3(point.x, SimEngine.get_elevation_at(point), point.y)
			resources_root.add_child(model)
			_campaign_pickups[key] = model
	for key in _campaign_pickups.keys():
		if not visible.has(key):
			var model: Node3D = _campaign_pickups[key]
			model.hide()
			model.queue_free()
			_campaign_pickups.erase(key)
	for b_pt in _campaign_beacons.keys():
		if not beacon_visible.has(b_pt):
			var beacon: Node3D = _campaign_beacons[b_pt]
			if is_instance_valid(beacon):
				beacon.hide()
				beacon.queue_free()
			_campaign_beacons.erase(b_pt)

func _build_checkpoint_beacon() -> Node3D:
	var root := Node3D.new()
	root.name = "CheckpointBeacon"
	var disc_mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 6.2
	disc.bottom_radius = 6.2
	disc.height = 0.03
	disc.radial_segments = 36
	disc_mi.mesh = disc
	var disc_mat := _fx_mat(Color(0.14, 0.88, 1.0, 0.16))
	disc_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	disc_mi.material_override = disc_mat
	disc_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc_mi)

	var outer_mat := _fx_mat(Color(0.38, 0.96, 1.0, 0.96))
	outer_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var outer := Models.ring(root, 5.65, 6.28, outer_mat, Vector3(0, 0.03, 0))
	outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var inner_mat := _fx_mat(Color(1.0, 0.84, 0.38, 0.85))
	inner_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var inner := Models.ring(root, 3.65, 4.05, inner_mat, Vector3(0, 0.04, 0))
	inner.name = "InnerRing"
	inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pulse_mat := _fx_mat(Color(0.52, 0.98, 1.0, 0.85))
	pulse_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var pulse := Models.ring(root, 5.5, 6.0, pulse_mat, Vector3(0, 0.06, 0))
	pulse.name = "PulseRing"
	pulse.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pillar_mi := MeshInstance3D.new()
	pillar_mi.name = "BeaconColumn"
	var col_mesh := CylinderMesh.new()
	col_mesh.top_radius = 5.85
	col_mesh.bottom_radius = 6.05
	col_mesh.height = 2.2
	col_mesh.radial_segments = 32
	col_mesh.cap_top = false
	col_mesh.cap_bottom = false
	pillar_mi.mesh = col_mesh
	var col_mat := _fx_mat(Color(0.22, 0.90, 1.0, 0.13))
	col_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pillar_mi.material_override = col_mat
	pillar_mi.position = Vector3(0, 1.1, 0)
	pillar_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(pillar_mi)
	return root

func _animate_campaign_beacons() -> void:
	if _campaign_beacons.is_empty():
		return
	var wave := fposmod(anim_time * 0.85, 1.0)
	var bob := 0.95 + 0.22 * sin(anim_time * 3.2)
	for beacon: Node3D in _campaign_beacons.values():
		if not is_instance_valid(beacon):
			continue
		var pulse := beacon.get_node_or_null("PulseRing") as MeshInstance3D
		if pulse:
			var s := lerpf(0.24, 1.02, wave)
			pulse.scale = Vector3(s, 0.25, s)
			var mat := pulse.material_override as StandardMaterial3D
			if mat:
				mat.albedo_color = Color(0.52, 0.98, 1.0, (1.0 - wave) * 0.88)
		var inner := beacon.get_node_or_null("InnerRing") as MeshInstance3D
		if inner:
			var s2 := 0.96 + 0.06 * sin(anim_time * 4.0)
			inner.scale = Vector3(s2, 0.25, s2)
		var col := beacon.get_node_or_null("BeaconColumn") as MeshInstance3D
		if col:
			col.scale.y = bob

func _sync_remaining_hazards() -> void:
	if SimEngine.campaign == null or SimEngine.campaign.remaining == null or SimEngine.campaign.remaining.kind != "firestorm":
		return
	if not is_instance_valid(_campaign_firewall):
		_campaign_firewall = MeshInstance3D.new()
		var wall := BoxMesh.new()
		wall.size = Vector3(3.5, 14, SimEngine.map_height)
		_campaign_firewall.mesh = wall
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(1, 0.3, 0.04, 0.65)
		material.emission_enabled = true
		material.emission = Color(1, 0.16, 0.01)
		material.emission_energy_multiplier = 2.3
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_campaign_firewall.material_override = material
		add_child(_campaign_firewall)
	_campaign_firewall.position = Vector3(SimEngine.campaign.remaining.fire_x, 4.0, SimEngine.map_height * 0.5)

func sync_3d_entities(selected_tags: Array[int], delta: float, local_player: int = 1) -> void:
	_sync_remaining_hazards()
	if is_instance_valid(_campaign_lava):
		_campaign_lava.visible = SimEngine.campaign != null and SimEngine.campaign.mission_index == SimEngine.Campaign.REDSTONE and SimEngine.campaign.frontier.lava_active
	var sync_started = Time.get_ticks_usec()
	if SimEngine.campaign != null and SimEngine.campaign.quarantine != null:
		var daylight := SimEngine.campaign.quarantine.daylight(SimEngine)
		dir_light.light_energy = lerpf(0.24, 0.6, daylight)
		dir_light.light_color = Color("#8099d9").lerp(Color("#fff0d8"), daylight)
		world_env.environment.ambient_light_energy = lerpf(0.22, 0.30, daylight)
	_sync_fog(local_player)
	fog_sync_ms = (Time.get_ticks_usec() - sync_started) / 1000.0
	_sync_living_ground(local_player)
	anim_time += delta
	_viewing_player = local_player
	_sync_building_memory(local_player)

	var focus := get_focus()
	var view_reach := cam_height * 1.5 + UNIT_VIEW_MARGIN
	var view_reach_squared := view_reach * view_reach
	var clip_planes := camera_3d.get_frustum()

	# Resources
	var capped_vents: Array[Vector2] = []
	for u_chk in SimEngine.units.values():
		if bool(u_chk.get("is_extractor", false)):
			capped_vents.append(u_chk["pos"] as Vector2)

	for r_tag in SimEngine.resources.keys():
		var r: Dictionary = SimEngine.resources[r_tag]
		if not SimEngine.deposit_present(r):
			continue
		var rn: Node3D = resource_nodes[r_tag] if resource_nodes.has(r_tag) else _add_resource_node(r)
		var r_pos: Vector2 = r["pos"]
		rn.position = Vector3(r_pos.x, SimEngine.get_elevation_at(r_pos), r_pos.y)
		if r["resource_type"] == "crystal_field":
			if not SimEngine.unlimited_resources:
				var frac := clampf(float(r["amount"]) / 1500.0, 0.25, 1.0)
				rn.scale = Vector3(1.0, 0.45 + 0.55 * frac, 1.0)
		else:
			rn.visible = not SimEngine.units.has(r.get("covering_rock_tag", 0))
			if not rn.visible or focus.distance_squared_to(r_pos) > view_reach_squared:
				continue
			var is_capped := false
			for cv in capped_vents:
				if cv.distance_squared_to(r_pos) <= 1.25:
					is_capped = true
					break
			var depleted_gas: bool = (not SimEngine.unlimited_resources) and int(r.get("amount", 0)) <= 0
			var jet := rn.get_node_or_null("UnboundJet") as Node3D
			if jet:
				jet.visible = (not is_capped) and (not depleted_gas)
				if jet.visible:
					for i in range(4):
						var pl := jet.get_node_or_null("Plume%d" % i) as Node3D
						if pl:
							var cyc := fposmod(anim_time * 0.52 + float(i) * 0.25, 1.0)
							pl.position.y = 0.85 + cyc * 3.15
							pl.position.x = sin(anim_time * 1.9 + float(i) * 1.7) * (0.12 + cyc * 0.22)
							pl.position.z = cos(anim_time * 1.7 + float(i) * 2.1) * (0.12 + cyc * 0.22)
							var s_pl := (0.72 + cyc * 0.58) * sin(cyc * PI) + 0.38
							pl.scale = Vector3(s_pl, s_pl * 1.28, s_pl)
			var g_light := rn.get_node_or_null("GeyserLight") as OmniLight3D
			if g_light:
				g_light.visible = not depleted_gas
				g_light.light_energy = (0.55 if is_capped else 0.92) + 0.16 * sin(anim_time * 2.9 + float(int(r_tag)))
			var g_bloom := rn.get_node_or_null("GroundBloom") as Node3D
			if g_bloom:
				g_bloom.visible = not depleted_gas
			var c_bloom := rn.get_node_or_null("CoreBloom") as Node3D
			if c_bloom:
				c_bloom.visible = not depleted_gas
	for r_tag in resource_nodes.keys():
		if not SimEngine.resources.has(r_tag) or not SimEngine.deposit_present(SimEngine.resources[r_tag]):
			resource_nodes[r_tag].queue_free()
			resource_nodes.erase(r_tag)

	_sync_landing_orders(local_player)

	# Units and structures
	var own_ring := Models.mat("ring_own", Color("#22e568"), Color("#16a34a"), 0.55, 0.0, 0.45)
	var ally_ring := Models.mat("ring_ally", Color("#14e09b"), Color("#0ea5e9"), 0.55, 0.0, 0.45)
	var neutral_ring := Models.mat("ring_neutral", Color("#f5b841"), Color("#d97706"), 0.50, 0.0, 0.48)
	var foe_ring := Models.mat("ring_foe", Color("#ff282e"), Color("#dc2626"), 0.60, 0.0, 0.45)
	var batch_selection := selected_tags.size() >= SELECTION_RING_BATCH_MIN
	var selected_by_tag: Dictionary = {}
	for tag in selected_tags:
		selected_by_tag[tag] = true
	var batch_transforms: Dictionary = {}
	var team_colors: Dictionary = {}
	var to_batch_space := units_root.global_transform.affine_inverse()
	var planned_sites: Dictionary = {}
	_mineral_contact_glints.clear()
	# Keep a camera margin for edge shadows, and defer building distant models.
	for u_tag in SimEngine.units:
		var u: Dictionary = SimEngine.units[u_tag]
		var position: Vector2 = u.pos
		if local_player > 0 and u.owner == local_player and u.is_worker:
			for order in u.orders:
				if order.type == "build" and int(order.structure_tag) == 0:
					var point: Vector2 = order.target_pos
					if not planned_sites.has(point):
						planned_sites[point] = true
						_sync_build_blueprint(u, order)
		if focus.distance_squared_to(position) > view_reach_squared:
			_hide_unit_view(u_tag)
			continue
		var elev := unit_model_elevation(u)
		var origin := Vector3(position.x, elev, position.y)
		if _outside_unit_view(origin, float(u.radius), clip_planes) or not SimEngine.can_see_unit(local_player, u):
			_hide_unit_view(u_tag)
			continue
		var u_node: Node3D
		var model_type := SimEngine.unit_model_type(u)
		var model_owner: int = u.get("disguise_owner", u.owner)
		if not team_colors.has(model_owner):
			team_colors[model_owner] = RTSData.get_player_color(model_owner).to_html(false)
		var team_hex: String = team_colors[model_owner]
		var detail := SimEngine.unit_upgrade_detail(u)
		if (not unit_nodes.has(u_tag) or unit_nodes[u_tag].get_meta("model_type", "") != model_type
				or unit_nodes[u_tag].get_meta("model_owner", 0) != model_owner
				or unit_nodes[u_tag].get_meta("model_color", "") != team_hex
				or unit_nodes[u_tag].get_meta("upgrade_detail", "") != detail):
			if unit_nodes.has(u_tag):
				unit_nodes[u_tag].queue_free()
			u_node = _create_unit_node_3d(u)
			units_root.add_child(u_node)
			unit_nodes[u_tag] = u_node
			_unit_views[u_tag] = UnitView.new(u_node)
		else:
			u_node = unit_nodes[u_tag]
			if u_node.get_meta("unit_type") != u.unit_type:
				u_node.set_meta("unit_type", u.unit_type)

		var view: UnitView = _unit_views[u_tag]
		u_node.show()

		var silo_depth := _silo_depth(SimEngine.silo_lowered_fraction(u)) if u.has("silo_transition") else 0.0
		var travel: float = 0.0 if u.has("construction_hop") else position.distance_to(_last_pos.get(u_tag, position))
		var moving := travel > 0.004
		_last_pos[u_tag] = position

		var bob := 0.0
		var ut := str(u["unit_type"])
		if u.get("crawler_uprooted", false):
			bob = 0.55 + (absf(sin(anim_time * 11.0 + float(u_tag))) * 0.18 if moving else 0.0)
		if u.has("crawler_transition"):
			var transition: Dictionary = u.crawler_transition
			var progress := clampf(inverse_lerp(float(transition.start), float(transition.finish), float(SimEngine.tick)), 0.0, 1.0)
			bob = 0.55 * (1.0 - progress if transition.rooted else progress)
		if moving and not u_node.has_meta("scout_animation") and not u_node.has_meta("robotics_animation") and not u_node.has_meta("leg_pivots") and not u["is_structure"] and ut != "howitzer" and ut != "spire_walker" and ut != "mote" and ut != "lumen_carrier":
			bob = absf(sin(anim_time * 13.0 + float(u_tag))) * 0.09
		origin.y += bob - silo_depth
		u_node.position = origin
		u_node.rotation.y = -float(u["facing"])
		if ut == "dusk_harrier":
			_sync_harrier_reentry(u_node, u)
		if u.unit_type in ["captain_vale", "commander_rook", "engineer_holt", "doctor_aster"]:
			u_node.rotation.z = PI * 0.5 if u.get("campaign_incapacitated", false) else 0.0
		if u.has("attachment_parent_tag") or u_node.has_node("ProductionDock"):
			_sync_production_dock(u_node, u, local_player)
		if u_node.has_meta("relay_turret"):
			var turret: Node3D = u_node.get_meta("relay_turret")
			u_node.rotation.y = 0.0
			turret.rotation.y = -float(u.facing)
		if ut == "ridge_scout" and u_node.has_meta("scout_animation"):
			var player: AnimationPlayer = u_node.get_meta("scout_animation")
			var crossing_cliff: bool = moving and SimEngine.terrain_grid != null and SimEngine.terrain_grid.overlaps(u.pos, u.radius, false)
			if moving and (crossing_cliff or absf(elev - float(u_node.get_meta("scout_elevation", elev))) > 1.0):
				if not player.is_playing() or player.current_animation != "jump":
					player.play("jump", 0.04)
			elif not player.is_playing() or player.current_animation in ["idle", "run"]:
				var clip := "run" if moving else "idle"
				if player.current_animation != clip:
					player.play(clip, 0.09)
			u_node.set_meta("scout_elevation", elev)
		if u_node.has_meta("robotics_animation"):
			var player: AnimationPlayer = u_node.get_meta("robotics_animation")
			var burrow_clip := "burrow" if u.get("burrow_transition", {}).get("down", false) else "surface"
			if u.has("burrow_transition") and player.has_animation(burrow_clip):
				var transition: Dictionary = u.burrow_transition
				if u_node.get_meta("burrow_animation_tick", -1) != transition.start:
					u_node.set_meta("burrow_animation_tick", transition.start)
					var remaining: float = (transition.finish - SimEngine.tick) * SimEngine.TICK_DT
					player.play(burrow_clip, 0.0, player.get_animation(burrow_clip).length / maxf(0.05, remaining))
			elif u.has("archon_warp_finish") and player.has_animation("warp"):
				if player.current_animation != "warp":
					var remaining: float = (u.archon_warp_finish - SimEngine.tick) * SimEngine.TICK_DT
					player.play("warp", 0.0, player.get_animation("warp").length / maxf(0.05, remaining))
			elif not player.is_playing() or player.current_animation in ["idle", "walk", "hover", "warp"]:
				var clip := ("hover" if player.has_animation("hover") else "walk") if moving else "idle"
				if player.has_animation(clip) and player.current_animation != clip:
					player.play(clip, 0.10)
		if ut == "resistance_civilian":
			var arm := u_node.get_node("ThrowArm") as Node3D
			var since_throw := (SimEngine.tick - int(u.get("uprising_throw_tick", -1000))) * SimEngine.TICK_DT
			if u.attack_state == "windup":
				var windup_t := 1.0 - clampf(float(u.attack_state_timer) / maxf(0.05, float(u.attack_windup_duration)), 0.0, 1.0)
				arm.rotation.z = lerpf(0.25, 1.72, windup_t)
			elif since_throw < 0.55:
				arm.rotation.z = lerpf(1.72, -0.42, smoothstep(0.0, 0.28, since_throw))
			else:
				arm.rotation.z = 0.22 * sin(anim_time * 10.5 + float(u_tag)) if moving else 0.07 * sin(anim_time * 2.6 + float(u_tag))
			arm.get_node("Bottle").visible = u.attack_state == "windup" or since_throw >= 1.1
			var leg_l := u_node.get_node_or_null("LegLeft") as Node3D
			var leg_r := u_node.get_node_or_null("LegRight") as Node3D
			if leg_l and leg_r:
				var stride := sin(anim_time * 11.5 + float(u_tag)) * 0.52 if moving else 0.0
				leg_l.rotation.z = stride
				leg_r.rotation.z = -stride
		if ut == "sporeburst" and u_node.has_meta("sporeburst_roll"):
			var roll: Node3D = u_node.get_meta("sporeburst_roll")
			var rolling: bool = u.get("rolling_spores", false) and moving and not u.get("burrowed", false)
			roll.rotation.z = fposmod(roll.rotation.z - travel / 0.56, TAU) if rolling else lerp_angle(roll.rotation.z, 0.0, 0.22)
			var legs: Array = u_node.get_meta("sporeburst_legs")
			for i in range(legs.size()):
				var leg: Node3D = legs[i]
				var rest: Vector3 = leg.get_meta("scuttle_rest")
				var stride := sin(anim_time * 24.0 + float(i) * PI + float(u_tag))
				leg.rotation = rest + Vector3(0.0, 0.12 * stride, 0.15 * stride) if moving and not rolling else rest
				leg.visible = not rolling
		if u_node.has_meta("siege_shot_time"):
			_sync_siege_recoil(u_node)

		if u["is_structure"]:
			u_node.scale = _structure_scale(u.build_progress)
			for i in range(6):
				var sh := u_node.get_node_or_null("Shard%d" % i)
				if sh:
					sh.position.y = 2.6 + float(i % 3) * 0.9 + sin(anim_time * 1.3 + float(i)) * 0.25
					sh.rotation.y = anim_time * 0.6 + float(i)
			var halo := u_node.get_node_or_null("Halo")
			if halo:
				halo.rotation.y = anim_time * 0.8
			if u.has("flight_transition") or u_node.has_node("FlightThrusters"):
				_sync_production_thrusters(u_node, u, elev)
		elif u.has("burrow_transition"):
			var transition: Dictionary = u.burrow_transition
			var progress := clampf(inverse_lerp(float(transition.start), float(transition.finish), float(SimEngine.tick)), 0.0, 1.0)
			var depth := progress if transition.down else 1.0 - progress
			u_node.scale = Vector3(1.0, lerpf(1.0, 0.28, depth), 1.0) * SimEngine.mobile_unit_scale
		elif u.has("burrowed") or (SimEngine.ladder_rules and u_node.scale.y < SimEngine.mobile_unit_scale):
			var depth_scale := 0.28 if u.get("burrowed", false) and u.unit_type != "sentinel_mine_armed" else 1.0
			u_node.scale = Vector3(1.0, depth_scale, 1.0) * SimEngine.mobile_unit_scale
		if u_node.has_node("TransitRing"):
			var transit_ring := u_node.get_node("TransitRing") as MeshInstance3D
			transit_ring.visible = u.has("transit_finish")
			if transit_ring.visible:
				var pulse := 1.0 + 0.08 * sin(anim_time * 7.0)
				transit_ring.scale = Vector3(pulse, 0.4, pulse)
		var model := view.model
		if ut == "gas_altar":
			var plume := (model if model else u_node).find_child("VentPlume", true, false) as Node3D
			if plume:
				plume.visible = not u.get("campaign_vent_sealed", false)
		var hover := view.hover
		if hover:
			hover.position.y = 1.1 + sin(anim_time * 2.4 + float(u_tag)) * 0.12
		if ut == "lumen_carrier":
			var field_active := SimEngine.carrier_power_active(u)
			u_node.get_node("PowerMast").visible = field_active
			if field_active:
				hover.position.y = 0.92
		if u.is_worker:
			var cargo := u_node.get_node("ResourceCargo") as MeshInstance3D
			cargo.visible = u.cargo_amount > 0 or u.has("campaign_canister")
			if cargo.visible:
				cargo.material_override = Models.mat("verdant_canister", Color("#ac82ed"), Color("#b98bf6"), 0.7) if u.has("campaign_canister") else cargo.get_meta(u.cargo_type)
			_emit_mineral_harvest_sparks(u, u_tag, elev)

		var sel_ring := view.ring
		var ring_material: Material
		if sel_ring:
			var u_owner := int(u["owner"])
			var passive_ally: bool = u_owner == local_player and (u.get("campaign_ally", false) or u.get("campaign_autonomous", false))
			var show_ring := selected_by_tag.has(u_tag) or passive_ally
			sel_ring.visible = show_ring and not batch_selection
			if show_ring:
				var coop_ally: bool = u_owner > 0 and u_owner != local_player and local_player > 0 and not SimEngine.is_hostile(local_player, u_owner)
				sel_ring.position.y = 0.08 + silo_depth
				ring_material = neutral_ring if u_owner == 0 else (ally_ring if (passive_ally or coop_ally) else (own_ring if u_owner == local_player else foe_ring))
				if not batch_selection:
					sel_ring.material_override = ring_material

		var shield_sphere := view.shield
		if shield_sphere:
			var barrier: bool = int(u.get("bastion_barrier_until", 0)) > SimEngine.tick and u.get("bastion_barrier_hp", 0.0) > 0.0
			barrier = barrier or (int(u.get("mutation_barrier_until", 0)) > SimEngine.tick and u.get("mutation_barrier_hp", 0.0) > 0.0)
			shield_sphere.visible = barrier or (u["shields"] > 0.5 and float(u["out_of_combat_timer"]) < 1.4)
		var attack_pose := Transform3D.IDENTITY
		if u_node.has_meta("blade_rig"):
			BladeMelee.sync(u_node, u, u_node.get_meta("blade_rig"), anim_time)
			if model and u_node.has_meta("mesh_batch"):
				attack_pose = model.transform
		elif u_node.has_meta("attack_profile") and not u_node.has_meta("robotics_animation"):
			var profile: Dictionary = u_node.get_meta("attack_profile")
			var age := anim_time - float(u_node.get_meta("attack_time", -100.0))
			if age < float(profile.recover) or u.attack_state == "windup":
				attack_pose = AttackMotion.pose(u, profile, age)
			if model:
				model.transform = attack_pose
			elif u_node.has_meta("siege_gun"):
				var gun := u_node.get_node("SiegeGun") as Node3D
				var rig: Dictionary = u_node.get_meta("siege_gun")
				gun.transform = rig.rest * attack_pose
				attack_pose = Transform3D.IDENTITY
		var transforming_howitzer := ut in ["howitzer", "howitzer_emplaced"] and _sync_howitzer_transform(u_node, u, u_tag, model_owner)
		if ut == "matriarch_vaelis":
			_sync_vaelis_state(u_node, u, u_tag, moving, elev)
		elif ut == "vault_borer":
			_sync_vault_borer_state(u_node, u, u_tag)
		elif ut == "flagship_starfall":
			_sync_flagship_starfall_state(u_node, u, u_tag, moving)
		elif ut in HYBRID_RIGS:
			_sync_hybrid_state(u_node, u, u_tag, moving)
			_sync_vaelis_crowd_control(u_node, u, u_tag)
		elif not bool(u.get("is_structure", false)):
			_sync_vaelis_crowd_control(u_node, u, u_tag)
		if batch_selection and ring_material:
			_append_selection_ring(batch_transforms, u_node, sel_ring, ring_material)
		var key: String = u_node.get_meta("mesh_batch", "")
		if not key.is_empty() and not transforming_howitzer:
			var rig_pivots: Array = u_node.get_meta("batch_rig_pivots", [])
			if not batch_transforms.has(key):
				var groups: Array = []
				for _group in maxi(3, rig_pivots.size()):
					groups.append([])
				batch_transforms[key] = groups
			var poses: Array = batch_transforms[key]
			if not rig_pivots.is_empty():
				for group in rig_pivots.size():
					var pivot: Node3D = rig_pivots[group]
					poses[group].append(to_batch_space * pivot.global_transform)
			elif u_node.has_meta("leg_pivots"):
				_append_walk_pose(poses, u_node, u_tag, travel, delta, attack_pose)
			else:
				poses[0].append(u_node.transform * attack_pose)

	for u_tag in unit_nodes.keys():
		if not SimEngine.units.has(u_tag):
			unit_nodes[u_tag].queue_free()
			unit_nodes.erase(u_tag)
			_unit_views.erase(u_tag)
			_howitzer_transforms.erase(u_tag)
			_vaelis_motions.erase(u_tag)
			_borer_motions.erase(u_tag)
			_mineral_spark_emit_at.erase(u_tag)
			_last_pos.erase(u_tag)
	for point in build_blueprints.keys():
		if not planned_sites.has(point):
			build_blueprints[point].hide()
			build_blueprints[point].queue_free()
			build_blueprints.erase(point)

	_sync_unit_batches(batch_transforms)
	_animate_campaign_beacons()
	_update_canticle_fx()
	_update_neural_tether_fx()
	_sync_flight_fx(delta)
	_sync_mineral_sparks(delta)
	_update_fx(delta)
	sync_ms = (Time.get_ticks_usec() - sync_started) / 1000.0

func _hide_unit_view(tag: int) -> void:
	var node: Node3D = unit_nodes.get(tag)
	if node and node.visible:
		node.hide()
	_last_pos.erase(tag)

func _outside_unit_view(origin: Vector3, radius: float, planes: Array[Plane]) -> bool:
	# Keep room for models, attack poses and shadows at the camera edges.
	# get_frustum() starts with near/far; the broad distance check covers those.
	if planes.size() < 6:
		return false
	var margin := UNIT_VIEW_MARGIN + 2.0 * radius
	return planes[2].distance_to(origin) > margin or planes[3].distance_to(origin) > margin \
		or planes[4].distance_to(origin) > margin or planes[5].distance_to(origin) > margin


func unit_model_elevation(unit: Dictionary) -> float:
	if not unit.has("construction_hop") and not unit.has("construction_roof_tag"):
		return SimEngine.unit_visual_elevation(unit)
	var hop: Dictionary = unit.get("construction_hop", {})
	var takeoff := -1.0
	var landing := -1.0
	if unit.has("construction_roof_tag"):
		takeoff = _construction_model_roof_height(unit.construction_roof_tag, hop.get("from", unit.pos))
	if hop.get("roof_landing", false):
		landing = _construction_model_roof_height(hop.site_tag, hop.landing)
	return SimEngine.unit_visual_elevation(unit, takeoff, landing)

func _construction_model_roof_height(site_tag: int, point: Vector2) -> float:
	var site: Dictionary = SimEngine.units.get(site_tag, {})
	var model: Node3D = unit_nodes.get(site_tag)
	if site.is_empty() or not is_instance_valid(model) or not model.has_meta("mesh_batch"):
		return -1.0
	var offset := (point - (site.pos as Vector2)).rotated(-float(site.facing))
	var roof_samples: Dictionary = model.get_meta("construction_roof_samples", {})
	if not roof_samples.has(offset):
		# Sample the unscaled model once per work spot, then follow the growing mesh.
		var height := -1.0
		for part in _unit_mesh_cache[model.get_meta("mesh_batch")].parts:
			if part.shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				continue
			var mesh: Mesh = part.mesh
			var bounds := mesh.get_aabb()
			if not Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z)).has_point(offset):
				continue
			var start := Vector3(offset.x, bounds.end.y + 1.0, offset.y)
			var end := Vector3(offset.x, bounds.position.y - 1.0, offset.y)
			var faces := mesh.get_faces()
			for index in range(0, faces.size(), 3):
				var hit: Variant = Geometry3D.segment_intersects_triangle(start, end, faces[index], faces[index + 1], faces[index + 2])
				if hit is Vector3:
					height = maxf(height, hit.y)
		roof_samples[offset] = height
		model.set_meta("construction_roof_samples", roof_samples)
	var surface: float = roof_samples[offset]
	return surface * _structure_scale(site.build_progress).y if surface >= 0.0 else -1.0

func _structure_scale(progress: float) -> Vector3:
	return Vector3(1.0, lerpf(0.2, 1.0, clampf(progress, 0.0, 1.0)), 1.0)

func _silo_depth(lowered: float) -> float:
	var bounds: AABB = _unit_pick_bounds.get("silo", AABB())
	return maxf(0.0, bounds.end.y - 0.25) * lowered

func _sync_building_memory(player: int) -> void:
	var retained := {}
	for building in SimEngine.remembered_buildings(player):
		var model: Node3D = _building_memory_nodes.get(building.tag)
		var in_view := _effect_near_view(building.pos)
		retained[building.tag] = true
		if model != null and (not in_view or is_same(model.get_meta("snapshot"), building)):
			model.visible = in_view
			continue
		if not in_view:
			continue
		if model != null:
			model.hide()
			model.queue_free()
		_building_memory_nodes[building.tag] = _make_building_memory(building)
	for tag in _building_memory_nodes.keys():
		if not retained.has(tag):
			_building_memory_nodes[tag].hide()
			_building_memory_nodes[tag].queue_free()
			_building_memory_nodes.erase(tag)

func _make_building_memory(building: Dictionary) -> Node3D:
	var model_type: String = building.get("model_type", building.unit_type)
	var model := Models.build(model_type, building.owner)
	Models.add_upgrade_detail(model, building.get("upgrade_detail", ""), building.owner)
	if building.has("dock_span"):
		Models.add_production_dock(model, building.dock_span, building.owner)
	var position: Vector2 = building.pos
	var elevation: float = building.get("elevation", SimEngine.get_elevation_at(position))
	if building.get("silo_lowered", 0.0) > 0.0:
		_cache_pick_bounds(model_type, model)
		elevation -= _silo_depth(building.silo_lowered)
	model.position = Vector3(position.x, elevation, position.y)
	model.rotation.y = -float(building.facing)
	model.scale = _structure_scale(building.build_progress)
	model.set_meta("snapshot", building)
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if part.material_override != null:
			part.material_override = _building_memory_material(part.material_override)
		elif part.mesh != null:
			for surface in range(part.mesh.get_surface_count()):
				part.set_surface_override_material(surface, _building_memory_material(part.get_active_material(surface)))
	units_root.add_child(model)
	for animation: AnimationPlayer in model.find_children("*", "AnimationPlayer", true, false):
		animation.pause()
	return model

func _building_memory_material(source: Material) -> BaseMaterial3D:
	if not _building_memory_materials.has(source):
		var gray: BaseMaterial3D = source.duplicate() as BaseMaterial3D if source is BaseMaterial3D else StandardMaterial3D.new()
		var value := lerpf(0.24, 0.82, gray.albedo_color.get_luminance())
		gray.albedo_color = Color(value, value, value, gray.albedo_color.a)
		gray.emission_enabled = false
		_building_memory_materials[source] = gray
	return _building_memory_materials[source]

func sync_landing_preview(preview: Dictionary, owner: int) -> void:
	if preview.is_empty():
		if is_instance_valid(_landing_model):
			_landing_model.hide()
		return
	var key := "%s:%s:%s" % [owner, preview.unit_type, preview.attachment]
	if not is_instance_valid(_landing_model) or _landing_model.get_meta("landing_key") != key:
		if is_instance_valid(_landing_model):
			_landing_model.hide()
			_landing_model.queue_free()
		if _landing_material == null:
			_landing_material = _fx_mat(Color.WHITE)
			_landing_material.cull_mode = BaseMaterial3D.CULL_BACK
		_landing_model = _make_landing_silhouette(preview.unit_type, preview.attachment, owner, _landing_material)
		_landing_model.set_meta("landing_key", key)
		add_child(_landing_model)
	var site: Vector2 = preview.pos
	_landing_model.position = Vector3(site.x, SimEngine.get_elevation_at(site), site.y)
	_landing_material.albedo_color = Color(0.31, 0.89, 0.47, 0.32) if preview.ok else Color(0.94, 0.38, 0.34, 0.32)
	_landing_model.show()

func _make_landing_silhouette(unit_type: String, attachment: String, owner: int, material: Material) -> Node3D:
	var model := Node3D.new()
	var producer := Models.build(unit_type, owner)
	producer.rotation.y = 0.0 if owner == 1 else PI
	model.add_child(producer)
	if not attachment.is_empty():
		var module := Models.build(attachment, owner)
		var offset: Vector2 = SimEngine.ATTACHMENT_PAD_OFFSET
		module.position = Vector3(offset.x, 0.0, offset.y)
		model.add_child(module)
		Models.add_production_dock(module, offset.length(), owner)
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		part.material_override = material
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model

func _sync_landing_orders(local_player: int) -> void:
	var active := {}
	for unit in SimEngine.units.values():
		if unit.owner != local_player or not unit.is_structure or unit.flight_height <= 0.0:
			continue
		for order in unit.orders:
			if order.type != "land":
				continue
			active[unit.tag] = true
			var attachment: String = order.get("attachment_type", "")
			var key := "%s:%s" % [unit.unit_type, attachment]
			var model: Node3D = landing_orders.get(unit.tag)
			if model == null or model.get_meta("landing_key") != key:
				if model != null:
					model.hide()
					model.queue_free()
				if _landing_order_material == null:
					_landing_order_material = _fx_mat(Color(0.28, 0.85, 1.0, 0.30))
					_landing_order_material.cull_mode = BaseMaterial3D.CULL_BACK
				model = _make_landing_silhouette(unit.unit_type, attachment, unit.owner, _landing_order_material)
				model.set_meta("landing_key", key)
				units_root.add_child(model)
				landing_orders[unit.tag] = model
			var site: Vector2 = order.target_pos
			model.position = Vector3(site.x, SimEngine.get_elevation_at(site), site.y)
			break
	for tag in landing_orders.keys():
		if not active.has(tag):
			landing_orders[tag].hide()
			landing_orders[tag].queue_free()
			landing_orders.erase(tag)

func _sync_build_blueprint(worker: Dictionary, order: Dictionary) -> void:
	var point: Vector2 = order.target_pos
	var structure_type: String = order.structure_type
	var existing: Node3D = build_blueprints.get(point)
	if existing != null and is_same(existing.get_meta("build_order"), order):
		return
	if existing != null:
		existing.hide()
		existing.queue_free()
	if _blueprint_material == null:
		_blueprint_material = _fx_mat(Color(0.28, 0.85, 1.0, 0.30))
		_blueprint_material.cull_mode = BaseMaterial3D.CULL_BACK
		_blueprint_outline = _fx_mat(Color(0.55, 0.93, 1.0, 0.83))
	var model := Models.build(structure_type, worker.owner)
	for part in model.find_children("*", "MeshInstance3D", true, false):
		part.material_override = _blueprint_material
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var radius: float = RTSData.get_unit_def(structure_type).get("radius", 2.0)
	var edge := radius * 2.0
	for side in [-radius, radius]:
		Models.box(model, Vector3(edge, 0.05, 0.10), _blueprint_outline, Vector3(0, 0.07, side)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Models.box(model, Vector3(0.10, 0.05, edge), _blueprint_outline, Vector3(side, 0.07, 0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.position = Vector3(point.x, SimEngine.get_elevation_at(point), point.y)
	model.set_meta("structure_type", structure_type)
	model.set_meta("build_order", order)
	model.set_meta("worker_tag", worker.tag)
	_cache_pick_bounds("blueprint:" + structure_type, model)
	units_root.add_child(model)
	build_blueprints[point] = model

func build_blueprint_at_screen(screen: Vector2, blocking_unit: Dictionary) -> Node3D:
	var origin := camera_3d.project_ray_origin(screen)
	var direction := camera_3d.project_ray_normal(screen)
	var nearest := unit_pick_distance(blocking_unit, origin, direction) if not blocking_unit.is_empty() else INF
	var best: Node3D
	for blueprint: Node3D in build_blueprints.values():
		if not blueprint.visible:
			continue
		var bounds: AABB = _unit_pick_bounds.get("blueprint:" + str(blueprint.get_meta("structure_type")), AABB())
		var depth := _model_pick_distance(blueprint, bounds, origin, direction)
		if depth < nearest:
			nearest = depth
			best = blueprint
	return best

func _append_walk_pose(poses: Array, node: Node3D, tag: int, travel: float, delta: float, attack_pose: Transform3D) -> void:
	# Stable per-unit offsets vary breathing and weight shifts across a squad.
	var seed := fposmod(float(tag) * 2.399963, TAU)
	var gait: Vector2 = node.get_meta("gait", Vector2(seed, 0.0))
	var stride := clampf(travel / maxf(0.01, delta * 5.0), 0.0, 1.0)
	gait.y = lerpf(gait.y, stride, 1.0 - exp(-14.0 * delta))
	# Advance by distance so a faster unit takes steps faster. Limit jumps
	# from teleports or a unit becoming visible between frames.
	gait.x = fposmod(gait.x + minf(travel, 0.6) * TAU / 1.85, TAU)
	node.set_meta("gait", gait)
	var idle := 1.0 - gait.y
	var sway := sin(anim_time * (1.2 + float(tag % 7) * 0.11) + seed)
	var breath := sin(anim_time * 2.6 + seed * 1.8)
	var swing := sin(gait.x)
	var lift := cos(gait.x)
	var body_turn := Vector3(0.028 * sway * idle, 0.048 * swing * gait.y + 0.025 * sway * idle, -0.075 * gait.y + 0.016 * breath * idle)
	var body_offset := Vector3(0.0, 0.075 * absf(lift) * gait.y + 0.023 * breath * idle, 0.022 * sway * idle)
	var body := Transform3D(Basis.from_euler(body_turn), body_offset) * attack_pose
	poses[0].append(node.transform * body)
	var pivots: Array = node.get_meta("leg_pivots")
	for leg in range(WALK_LEGS.size()):
		var direction := 1.0 if leg == 0 else -1.0
		var angle := 0.39 * swing * direction * gait.y
		var offset: Vector3 = pivots[leg] + Vector3.UP * (0.13 * maxf(0.0, lift * direction) * gait.y)
		poses[leg + 1].append(node.transform * Transform3D(Basis(Vector3.BACK, angle), offset))
	var cargo := node.get_node_or_null("ResourceCargo") as Node3D
	if cargo:
		cargo.position = body * Vector3(-0.59, 0.96, 0.0)

func _sync_production_dock(node: Node3D, module: Dictionary, local_player: int) -> void:
	var dock := node.get_node_or_null("ProductionDock") as Node3D
	var producer: Dictionary = SimEngine.units.get(module.get("attachment_parent_tag", 0), {})
	if producer.has("flight_transition") or SimEngine.production_attachment(producer, false).get("tag", 0) != module.tag \
			or not SimEngine.can_see_unit(local_player, producer):
		if dock:
			dock.hide()
		return
	var offset: Vector2 = module.pos - producer.pos
	node.rotation.y = -offset.angle()
	if dock == null:
		dock = Models.add_production_dock(node, offset.length(), module.owner)
	dock.show()

func _sync_production_thrusters(node: Node3D, unit: Dictionary, elevation: float) -> void:
	var thrusters := node.get_node_or_null("FlightThrusters") as Node3D
	if thrusters == null:
		thrusters = Node3D.new()
		thrusters.name = "FlightThrusters"
		node.add_child(thrusters)
		var glow := Models.mat("production_thruster", Color("#61bff9"), Color("#38aefa"), 1.4, 0.0, 0.38)
		var spacing: float = unit.radius * 0.47
		for x in [-spacing, spacing]:
			for z in [-spacing, spacing]:
				var jet := Models.cyl(thrusters, 0.25, 0.04, 1.0, glow, Vector3(x, -0.5, z), Vector3.ZERO, 7)
				jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	thrusters.visible = unit.flight_height > 0.0 or unit.has("flight_transition")
	if thrusters.visible:
		var clearance := elevation - SimEngine.get_elevation_at(unit.pos)
		var flicker := 0.90 + 0.10 * sin(anim_time * 27.0 + float(unit.tag))
		thrusters.scale.y = clampf(clearance, 0.04, 1.0) * flicker

func _append_selection_ring(transforms: Dictionary, unit: Node3D, ring: MeshInstance3D, material: Material) -> void:
	var key := "selection:%d:%d" % [ring.mesh.get_instance_id(), material.get_instance_id()]
	if not _unit_mesh_cache.has(key):
		_unit_mesh_cache[key] = {"parts": [{"mesh": ring.mesh, "material": material,
			"shadow": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "group": 0}]}
	if not transforms.has(key):
		transforms[key] = [[]]
	transforms[key][0].append(unit.transform * ring.transform)

func _sync_unit_batches(transforms: Dictionary) -> void:
	for key in transforms:
		if not _unit_batches.has(key):
			var batches: Array = []
			for part in _unit_mesh_cache[key].parts:
				var instance = MultiMeshInstance3D.new()
				var mesh = MultiMesh.new()
				mesh.transform_format = MultiMesh.TRANSFORM_3D
				mesh.mesh = part.mesh
				instance.multimesh = mesh
				instance.material_override = part.material
				instance.cast_shadow = part.shadow
				units_root.add_child(instance)
				batches.append(instance)
			_unit_batches[key] = batches
	for key in _unit_batches:
		var groups: Array = transforms.get(key, [])
		var previous: Array = _last_unit_batch_transforms.get(key, [])
		var unchanged: Array[bool] = []
		# Materials on the same rigid part all use the same transforms.
		for group in groups.size():
			unchanged.append(group < previous.size() and groups[group] == previous[group])
		for index in range(_unit_batches[key].size()):
			var instance: MultiMeshInstance3D = _unit_batches[key][index]
			var group: int = _unit_mesh_cache[key].parts[index].group
			var poses: Array = groups[group] if group < groups.size() else []
			var mesh: MultiMesh = instance.multimesh
			if (group < unchanged.size() and unchanged[group]) or (poses.is_empty() and mesh.visible_instance_count == 0):
				continue
			if mesh.instance_count < poses.size():
				# Grow geometrically rather than reallocating GPU storage per recruit.
				mesh.instance_count = maxi(16, int(pow(2, ceil(log(float(poses.size())) / log(2.0)))))
			mesh.visible_instance_count = poses.size()
			for i in range(poses.size()):
				mesh.set_instance_transform(i, poses[i])
	_last_unit_batch_transforms = transforms

func _attack_model_type(unit: Dictionary) -> String:
	var model_type: String = SimEngine.unit_model_type(unit)
	return Models.HERO_BASE_MODELS.get(model_type,
		preload("res://scripts/engine/RTSCampaignActors.gd").MODELS.get(model_type, model_type))

func _create_unit_node_3d(u: Dictionary) -> Node3D:
	var model_scale := 1.0 if u.is_structure else SimEngine.mobile_unit_scale
	var rad := float(u["radius"]) / model_scale
	var model_type := SimEngine.unit_model_type(u)
	var model_owner: int = u.get("disguise_owner", u.owner)
	var team_hex := RTSData.get_player_color(model_owner).to_html(false)
	var detail := SimEngine.unit_upgrade_detail(u)
	var cache_key = "%s:%s:%s:%s" % [model_type, model_owner, team_hex, detail]
	var base_model := _attack_model_type(u)
	var attack := AttackMotion.profile(u.unit_type)
	if attack.is_empty():
		attack = AttackMotion.profile(base_model)
	var attack_anchors: Array[Vector3] = []
	var root: Node3D
	var batchable: bool = (u.faction == "humans" and u.unit_type not in ["resistance_civilian", "ridge_scout"]) \
		or base_model in BATCHED_SWARM_MODELS
	if batchable and base_model not in Models.LIVE_ANIMATED_MODELS:
		root = Node3D.new()
		root.set_meta("mesh_batch", cache_key)
		if not _unit_mesh_cache.has(cache_key):
			var model = Models.build(model_type, model_owner)
			Models.add_upgrade_detail(model, detail, model_owner)
			_cache_pick_bounds(model_type, model)
			attack_anchors = AttackMotion.anchors(model, attack)
			var parts: Array = []
			var pivots: Array[Vector3] = []
			var siege_gun := _cache_siege_gun(model) if u.unit_type in ["howitzer", "howitzer_emplaced"] else {}
			var legs: Array[Node3D] = []
			for leg_name in WALK_LEGS:
				var leg := model.get_node_or_null(NodePath(leg_name)) as Node3D
				if leg:
					legs.append(leg)
			if legs.size() == WALK_LEGS.size():
				for leg in legs:
					pivots.append(leg.position)
					model.remove_child(leg)
					_cache_unit_mesh_parts(leg, parts, pivots.size())
					leg.free()
			_cache_unit_mesh_parts(model, parts, 0, not pivots.is_empty())
			_unit_mesh_cache[cache_key] = {
				"parts": parts, "pivots": pivots, "siege_gun": siege_gun, "attack_anchors": attack_anchors,
			}
			model.free()
		attack_anchors = _unit_mesh_cache[cache_key].attack_anchors
		if base_model in BATCHED_SWARM_MODELS and BladeMelee.supports(base_model, attack):
			# The claw animation poses an empty pivot while the body stays batched.
			var pose := Node3D.new()
			pose.name = "AttackModel"
			root.add_child(pose)
			root.set_meta("blade_rig", BladeMelee.bind(pose, base_model, rad, attack))
		if _unit_mesh_cache[cache_key].pivots.size() == WALK_LEGS.size():
			root.set_meta("leg_pivots", _unit_mesh_cache[cache_key].pivots)
		var siege_gun: Dictionary = _unit_mesh_cache[cache_key].siege_gun
		if not siege_gun.is_empty():
			var gun := Node3D.new()
			gun.name = "SiegeGun"
			gun.transform = siege_gun.rest
			root.add_child(gun)
			for part in siege_gun.parts:
				var mesh := MeshInstance3D.new()
				mesh.mesh = part.mesh
				mesh.material_override = part.material
				mesh.cast_shadow = part.shadow
				gun.add_child(mesh)
			root.set_meta("siege_gun", siege_gun)
	else:
		root = Models.build(model_type, model_owner)
		Models.add_upgrade_detail(root, detail, model_owner)
		_cache_pick_bounds(model_type, root)
		if u.unit_type == "aegis_relay" and SimEngine.ladder_rules:
			var turret := root.find_child("Turret", true, false) as Node3D
			var muzzle := root.find_child("Muzzle", true, false) as Node3D
			if turret and muzzle:
				root.set_meta("relay_turret", turret)
				root.set_meta("relay_muzzle", muzzle)
		if u.unit_type == "lumen_carrier":
			_cache_pick_bounds("lumen_carrier_anchored", root, true)
		if not attack.is_empty():
			attack_anchors = AttackMotion.anchors(root, attack)
			var model := root
			root = Node3D.new()
			model.name = "AttackModel"
			if model.has_meta("scout_animation"):
				root.set_meta("scout_animation", model.get_meta("scout_animation"))
			if model.has_meta("robotics_animation"):
				root.set_meta("robotics_animation", model.get_meta("robotics_animation"))
			root.add_child(model)
			if BladeMelee.supports(base_model, attack):
				var rig := BladeMelee.bind(model, base_model, rad, attack)
				if not rig.is_empty():
					root.set_meta("blade_rig", rig)
					if model_type == "sunblade":
						root.set_meta("sunblade_rig", rig)
						_batch_sunblade_rig(root, model, rig, cache_key)
			if model_type in HYBRID_RIGS:
				_batch_hybrid_rig(root, model, cache_key)
	if not attack.is_empty():
		root.set_meta("attack_profile", attack)
		root.set_meta("attack_anchors", attack_anchors)
	root.set_meta("unit_type", u["unit_type"])
	root.set_meta("model_type", model_type)
	root.set_meta("model_owner", model_owner)
	root.set_meta("model_color", team_hex)
	root.set_meta("upgrade_detail", detail)
	root.scale = Vector3.ONE * model_scale
	if u.unit_type == "resistance_civilian":
		root.get_node("LeaderDetails").visible = u.get("uprising_leader", false)
	if u.unit_type == "sporeburst":
		var roll := root.find_child("Roll", true, false) as Node3D
		if roll:
			var legs := root.find_children("Leg*", "MeshInstance3D", true, false)
			for leg in legs:
				leg.set_meta("scuttle_rest", leg.rotation)
			root.set_meta("sporeburst_roll", roll)
			root.set_meta("sporeburst_legs", legs)

	if u.is_worker:
		if _crystal_cargo_mesh == null:
			_crystal_cargo_mesh = BoxMesh.new()
			_crystal_cargo_mesh.size = Vector3(0.52, 0.66, 0.50)
		var cargo := MeshInstance3D.new()
		cargo.name = "ResourceCargo"
		cargo.mesh = _crystal_cargo_mesh
		cargo.position = Vector3(-0.59, 0.96, 0.0)
		cargo.rotation = Vector3(0.2, 0.45, 0.4)
		cargo.set_meta("crystal", Models.mat("worker_crystal_cargo", Color("#5eead4"), Color("#0d9488"), 0.9, 0.1, 0.35))
		cargo.set_meta("aether", Models.neon_extractor_core_mat())
		cargo.material_override = cargo.get_meta("crystal")
		cargo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cargo.hide()
		root.add_child(cargo)

	var sel_mi := MeshInstance3D.new()
	sel_mi.name = "SelectionRing"
	if not _selection_ring_meshes.has(rad):
		var torus := TorusMesh.new()
		torus.inner_radius = rad + 0.18
		torus.outer_radius = rad + 0.5
		torus.rings = 32
		torus.ring_segments = 4
		_selection_ring_meshes[rad] = torus
	sel_mi.mesh = _selection_ring_meshes[rad]
	sel_mi.scale = Vector3(1.0, 0.25, 1.0)
	sel_mi.position = Vector3(0.0, 0.08, 0.0)
	sel_mi.visible = false
	sel_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sel_mi)
	if u.has("transit_finish"):
		var violet := Models.mat("transit_projection", Color("#d5bdff"), Color("#a080f5"), 1.8, 0.0, 0.45)
		var transit_ring := Models.ring(root, rad + 0.60, rad + 0.81, violet, Vector3(0.0, 0.09, 0.0))
		transit_ring.name = "TransitRing"
		transit_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mutation_barrier: bool = u.owner == 2 and not u.is_structure and SimEngine.campaign != null \
		and SimEngine.campaign.mutators != null and SimEngine.campaign.mutators.has("barrier")
	if u["max_shields"] > 0.0 or mutation_barrier:
		var sh_mi := MeshInstance3D.new()
		sh_mi.name = "ShieldBubble"
		var ssph := SphereMesh.new()
		ssph.radius = rad * 1.2
		ssph.height = rad * (2.4 if not u["is_structure"] else 2.0)
		sh_mi.mesh = ssph
		sh_mi.position = Vector3(0.0, rad * (1.1 if not u["is_structure"] else 0.6), 0.0)
		sh_mi.material_override = Models.mat("shield_bubble", Color("#7dd3fc"), Color("#38bdf8"), 0.9, 0.0, 0.2, 0.2)
		sh_mi.visible = false
		sh_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(sh_mi)
	return root

func _batch_sunblade_rig(node: Node3D, model: Node3D, rig: Dictionary, key: String) -> void:
	# Bake each rigid part into its own shared mesh. Keep the animated pivots
	# and blade tips so the original strike poses and trails still run.
	var pivots: Array[Node3D] = [model]
	for arm in rig.arms:
		pivots.append(arm.shoulder)
		pivots.append(arm.forearm)
	if not _unit_mesh_cache.has(key):
		var parts: Array = []
		for group in range(pivots.size() - 1, -1, -1):
			var pivot := pivots[group]
			_cache_unit_mesh_parts(pivot, parts, group)
			for child in pivot.get_children():
				if child is MeshInstance3D:
					child.free()
		_unit_mesh_cache[key] = {"parts": parts}
	else:
		for mesh in model.find_children("*", "MeshInstance3D", true, false):
			mesh.free()
	node.set_meta("mesh_batch", key)
	node.set_meta("batch_rig_pivots", pivots)

func _batch_hybrid_rig(node: Node3D, model: Node3D, key: String) -> void:
	# Keep the animated hierarchy. Only the geometry below each rigid pivot
	# is shared, so strike, stride, tentacle and wing poses remain independent.
	var pivots: Array[Node3D] = []
	var pending: Array[Node3D] = [model]
	var new_batch := not _unit_mesh_cache.has(key)
	var parts: Array = []
	while not pending.is_empty():
		var pivot: Node3D = pending.pop_back()
		var meshes: Array[MeshInstance3D] = []
		for child in pivot.get_children():
			if child is MeshInstance3D:
				# The Behemoth animates this mesh directly.
				if child.name != &"EyeFlare" and child.mesh and child.visible and child.get_child_count() == 0:
					meshes.append(child)
			elif child is Node3D:
				pending.append(child)
		if meshes.is_empty():
			continue
		if new_batch:
			var rigid := Node3D.new()
			for mesh in meshes:
				pivot.remove_child(mesh)
				rigid.add_child(mesh)
			_cache_unit_mesh_parts(rigid, parts, pivots.size())
			rigid.free()
		else:
			for mesh in meshes:
				mesh.free()
		pivots.append(pivot)
	if new_batch:
		_unit_mesh_cache[key] = {"parts": parts}
	if not pivots.is_empty():
		node.set_meta("mesh_batch", key)
		node.set_meta("batch_rig_pivots", pivots)

func _cache_siege_gun(model: Node3D) -> Dictionary:
	var gun := model.get_node_or_null("Turret/Gun") as Node3D
	if gun == null:
		return {}
	var muzzle := gun.get_node_or_null("Muzzle") as Node3D
	if muzzle == null:
		return {}
	var turret := gun.get_parent() as Node3D
	var rest := turret.transform * gun.transform
	var muzzle_pos := muzzle.position
	var parts: Array = []
	# The hull and turret housing stay in the human MultiMeshes.
	turret.remove_child(gun)
	_cache_unit_mesh_parts(gun, parts, 0)
	gun.free()
	return {"rest": rest, "muzzle": muzzle_pos, "parts": parts}

func _sync_siege_recoil(unit: Node3D) -> void:
	var gun := unit.get_node("SiegeGun") as Node3D
	var rig: Dictionary = unit.get_meta("siege_gun")
	var elapsed := anim_time - float(unit.get_meta("siege_shot_time"))
	var pose: Transform3D = rig.rest
	if elapsed >= SIEGE_RECOIL_END:
		unit.remove_meta("siege_shot_time")
	else:
		var kick := smoothstep(0.0, SIEGE_RECOIL_KICK, elapsed)
		var return_progress := smoothstep(0.065, SIEGE_RECOIL_END, elapsed)
		var recoil := kick * (1.0 - return_progress)
		# The breech contacts the turret housing at 0.38 units of travel.
		pose.origin -= pose.basis.x.normalized() * (0.32 * recoil)
		pose.basis = pose.basis.rotated(Vector3.BACK, 0.045 * recoil)
	gun.transform = pose

func _cache_unit_mesh_parts(model: Node3D, parts: Array, group: int, animated_body: bool = true) -> void:
	_batch_static_geometry(model, false)
	# A rigid limb shares one instance transform across all its materials.
	var combined: ArrayMesh = ArrayMesh.new() if animated_body else null
	for child in model.get_children():
		if not child is MeshInstance3D:
			continue
		if combined and child.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, child.mesh.surface_get_arrays(0))
			combined.surface_set_material(combined.get_surface_count() - 1, child.material_override)
		else:
			parts.append({"mesh": child.mesh, "material": child.material_override, "shadow": child.cast_shadow, "group": group})
	if combined and combined.get_surface_count() > 0:
		parts.append({"mesh": combined, "material": null, "shadow": GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "group": group})

func _sync_howitzer_transform(u_node: Node3D, u: Dictionary, u_tag: int, model_owner: int) -> bool:
	var transition: Dictionary = u.get("howitzer_transition", {})
	var state: Dictionary = _howitzer_transforms.get(u_tag, {})
	if not transition.is_empty() and state.get("start_tick", -1) != transition.start:
		state = {"emplacing": u.unit_type == "howitzer", "start_tick": transition.start, "steam_done": false, "slam_done": false}
		_howitzer_transforms[u_tag] = state
	if state.is_empty():
		var stale := u_node.get_node_or_null("HowitzerTransformRig") as Node3D
		if stale:
			stale.queue_free()
			var sg_restore := u_node.get_node_or_null("SiegeGun") as Node3D
			if sg_restore:
				sg_restore.visible = true
		return false

	var progress := 1.0
	if not transition.is_empty():
		progress = clampf(inverse_lerp(float(transition.start), float(transition.finish), float(SimEngine.tick)), 0.0, 0.999)
	elif not state.has("start_tick"):
		progress = (anim_time - float(state.start)) / float(state.duration)
	if progress >= 1.0:
		var done_rig := u_node.get_node_or_null("HowitzerTransformRig") as Node3D
		if done_rig:
			done_rig.queue_free()
		var sg_done := u_node.get_node_or_null("SiegeGun") as Node3D
		if sg_done:
			sg_done.visible = true
		_howitzer_transforms.erase(u_tag)
		return false

	var sg := u_node.get_node_or_null("SiegeGun") as Node3D
	if sg:
		sg.visible = false

	var rig := u_node.get_node_or_null("HowitzerTransformRig") as Node3D
	if rig == null:
		rig = Models.build_howitzer_transform_rig(model_owner)
		u_node.add_child(rig)

	var emplacing := bool(state.emplacing)
	var deploy_u := smoothstep(0.12, 0.76, progress) if emplacing else (1.0 - smoothstep(0.14, 0.76, progress))

	# 1. Hydraulic chassis lift & heavy suspension slam/drop bounce
	var lift_y := 0.0
	var hull_pitch := 0.0
	if emplacing:
		if progress < 0.63:
			lift_y = 0.36 * smoothstep(0.0, 0.26, progress)
			hull_pitch = 0.045 * smoothstep(0.05, 0.35, progress)
		else:
			var st := (progress - 0.63) / 0.37
			lift_y = 0.36 * (1.0 - smoothstep(0.0, 0.16, st)) - 0.065 * sin(st * PI * 3.2) * exp(-st * 4.5)
			hull_pitch = -0.055 * sin(st * PI * 2.4) * exp(-st * 4.2)
	else:
		if progress < 0.70:
			lift_y = 0.26 * sin(clampf(progress / 0.70, 0.0, 1.0) * PI)
			hull_pitch = -0.035 * sin(clampf(progress / 0.70, 0.0, 1.0) * PI)
		else:
			var dt := (progress - 0.70) / 0.30
			lift_y = -0.055 * sin(dt * PI * 2.6) * exp(-dt * 4.2)
			hull_pitch = 0.045 * sin(dt * PI * 2.2) * exp(-dt * 4.0)

	var jack := rig.get_node_or_null("LiftJack") as Node3D
	if jack:
		jack.visible = lift_y > 0.03
		jack.scale.y = clampf((lift_y + 0.16) / 0.52, 0.25, 1.15)

	var hull_pivot := rig.get_node_or_null("HullPivot") as Node3D
	if hull_pivot:
		hull_pivot.position = Vector3(0.0, maxf(-0.06, lift_y), 0.0)
		hull_pivot.rotation = Vector3(0.0, 0.0, hull_pitch)
		var mob_hull := hull_pivot.get_node_or_null("MobileHull") as Node3D
		var emp_hull := hull_pivot.get_node_or_null("EmplacedHull") as Node3D
		var show_emp_hull := deploy_u >= 0.58
		if mob_hull:
			mob_hull.visible = not show_emp_hull
			mob_hull.scale = Vector3(1.0, 1.0, 1.0 + 0.09 * deploy_u)
		if emp_hull:
			emp_hull.visible = show_emp_hull
			emp_hull.scale = Vector3(1.0, 1.0, 0.94 + 0.06 * deploy_u)

		# 2. Four articulated hydraulic outrigger stabilizer arms + spade claws
		var swing_u := smoothstep(0.06, 0.46, progress) if emplacing else (1.0 - smoothstep(0.24, 0.68, progress))
		var plant_u := smoothstep(0.48, 0.64, progress) if emplacing else (1.0 - smoothstep(0.02, 0.24, progress))
		var corners := [Vector2(1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, 1.0), Vector2(-1.0, -1.0)]
		for i in corners.size():
			var arm := hull_pivot.get_node_or_null("Outrigger_%d" % i) as Node3D
			if arm == null:
				continue
			var c: Vector2 = corners[i]
			var tucked_yaw := 0.0 if c.x > 0.0 else PI
			var deploy_yaw := atan2(-c.y * 0.95, c.x * 0.90)
			arm.rotation.y = lerp_angle(tucked_yaw, deploy_yaw, swing_u)
			arm.rotation.z = lerpf(1.02, -0.40, plant_u)
			arm.scale = Vector3(lerpf(0.52, 1.06, swing_u), 1.0, 1.0)
			var spade := arm.get_node_or_null("Spade") as Node3D
			if spade:
				spade.rotation.z = lerpf(-0.65, 0.38, plant_u)

	# 3. Mechanical gear-driven turret slew & gullwing blast shields
	var turret_pivot := rig.get_node_or_null("TurretPivot") as Node3D
	if turret_pivot:
		turret_pivot.position = Vector3(-0.12, 1.24, 0.0).lerp(Vector3(-0.18, 1.08, 0.0), deploy_u) + Vector3(0.0, maxf(-0.05, lift_y), 0.0)
		var slew_wave := 0.0
		if emplacing:
			if progress < 0.34:
				slew_wave = -0.48 * smoothstep(0.04, 0.34, progress)
			elif progress < 0.72:
				slew_wave = lerpf(-0.48, 0.16, smoothstep(0.34, 0.72, progress))
			else:
				slew_wave = lerpf(0.16, 0.0, smoothstep(0.72, 0.92, progress))
		else:
			slew_wave = 0.36 * sin(smoothstep(0.06, 0.76, progress) * PI)
		turret_pivot.rotation = Vector3(0.0, slew_wave, hull_pitch * 0.65)

		var mob_tur := turret_pivot.get_node_or_null("MobileTurret") as Node3D
		var emp_tur := turret_pivot.get_node_or_null("EmplacedTurret") as Node3D
		if mob_tur:
			mob_tur.visible = deploy_u < 0.52
		if emp_tur:
			emp_tur.visible = deploy_u >= 0.52

		for s_i in 2:
			var sh_node := turret_pivot.get_node_or_null("BlastShield_%d" % s_i) as Node3D
			if sh_node:
				var side := -1.0 if s_i == 0 else 1.0
				sh_node.visible = deploy_u > 0.08
				sh_node.rotation.x = side * deg_to_rad(lerpf(0.0, 38.0, deploy_u))
				sh_node.scale = Vector3.ONE * lerpf(0.45, 1.0, deploy_u)

		# 4. Telescoping & elevating 180mm Siege Cannon + breech lock recoil
		var gun_pivot := turret_pivot.get_node_or_null("GunPivot") as Node3D
		if gun_pivot:
			var elev_u := smoothstep(0.20, 0.78, progress) if emplacing else (1.0 - smoothstep(0.12, 0.68, progress))
			var lock_kick := 0.0
			if emplacing and progress >= 0.78:
				var kt := (progress - 0.78) / 0.22
				lock_kick = 0.18 * sin(kt * PI)
			gun_pivot.position = Vector3(0.66, 0.28, 0.0).lerp(Vector3(0.14, 0.36, 0.0), elev_u) - Vector3(lock_kick, 0.0, 0.0)
			var overshoot := 0.075 * sin(elev_u * PI) if emplacing else 0.0
			gun_pivot.rotation = Vector3(0.0, 0.0, lerpf(0.0698, 0.4712, elev_u) + overshoot)

			var mob_gun := gun_pivot.get_node_or_null("MobileGun") as Node3D
			var emp_gun := gun_pivot.get_node_or_null("EmplacedGun") as Node3D
			if mob_gun:
				mob_gun.visible = elev_u < 0.78
				mob_gun.scale = Vector3(lerpf(1.0, 0.65, elev_u), 1.0, 1.0)
			if emp_gun:
				emp_gun.visible = elev_u > 0.14
				var tele := smoothstep(0.14, 0.82, elev_u)
				emp_gun.position = Vector3(lerpf(-1.15, 0.0, tele), 0.0, 0.0)
				emp_gun.scale = Vector3(lerpf(0.48, 1.0, tele), lerpf(0.82, 1.0, tele), lerpf(0.82, 1.0, tele))

	# 5. Synchronized hydraulic steam vents & ground anchor slam shockwave FX
	if not _skip_transient_fx() and _effect_near_view(u.pos) and SimEngine.can_see_unit(_viewing_player, u):
		var base := u_node.position
		var heading := Basis(Vector3.UP, u_node.rotation.y)
		if not bool(state.steam_done) and progress >= 0.06:
			state.steam_done = true
			for side_z in [-1.0, 1.0]:
				var vent_pos := base + heading * Vector3(-0.2, 0.65, side_z * 1.15)
				_spawn_burst(vent_pos, Color(0.84, 0.90, 0.96, 0.52), 0.34, 0.38, 2.6, heading * Vector3(-0.4, 0.5, side_z * 2.2))
		var slam_trigger := 0.63 if emplacing else 0.70
		if not bool(state.slam_done) and progress >= slam_trigger:
			state.slam_done = true
			if emplacing:
				for cx in [-1.0, 1.0]:
					for cz in [-1.0, 1.0]:
						var foot := base + heading * Vector3(cx * 1.68, 0.10, cz * 1.62)
						_spawn_burst(foot, Color(0.68, 0.60, 0.48, 0.68), 0.42, 0.42, 2.8, heading * Vector3(cx * 1.6, 0.65, cz * 1.6))
				_spawn_burst(base + Vector3(0.0, 0.12, 0.0), Color(1.0, 0.76, 0.28, 0.55), 1.35, 0.24, 2.6, Vector3.UP, true)
			else:
				for side_z in [-1.0, 1.0]:
					var tread := base + heading * Vector3(0.0, 0.10, side_z * 1.05)
					_spawn_burst(tread, Color(0.64, 0.58, 0.48, 0.58), 0.38, 0.34, 2.4, heading * Vector3(0.0, 0.45, side_z * 1.4))

	return true

func _cache_pick_bounds(unit_type: String, model: Node3D, include_hidden: bool = false) -> void:
	if _unit_pick_bounds.has(unit_type):
		return
	var bounds := AABB()
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		var local := mesh.transform
		var parent := mesh.get_parent() as Node3D
		var visible_part := mesh.visible
		while parent != model:
			visible_part = visible_part and parent.visible
			local = parent.transform * local
			parent = parent.get_parent() as Node3D
		if not visible_part and not include_hidden:
			continue
		var part := local * mesh.get_aabb()
		bounds = bounds.merge(part) if bounds.has_volume() else part
	_unit_pick_bounds[unit_type] = bounds

func unit_pick_distance(unit: Dictionary, ray_origin: Vector3, ray_direction: Vector3) -> float:
	var node: Node3D = unit_nodes.get(unit.tag)
	var body_type: String = "lumen_carrier_anchored" if unit.unit_type == "lumen_carrier" and unit.is_immobile else SimEngine.unit_model_type(unit)
	var bounds: AABB = _unit_pick_bounds.get(body_type, AABB())
	if node == null or not node.visible or node.get_meta("unit_type") != unit.unit_type:
		return INF
	# Use the body transform without the selection ring, shields, or other effects.
	return _model_pick_distance(node, bounds, ray_origin, ray_direction)

func _model_pick_distance(node: Node3D, bounds: AABB, ray_origin: Vector3, ray_direction: Vector3) -> float:
	if not bounds.has_volume():
		return INF
	var local := node.global_transform.affine_inverse()
	var hit: Variant = bounds.intersects_ray(local * ray_origin, local.basis * ray_direction)
	return ray_origin.distance_squared_to(node.global_transform * hit) if hit is Vector3 else INF

# ---------------------------------------------------------------------------
# Effects
# ---------------------------------------------------------------------------
func _fx_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _take_weapon_effect(mesh: Mesh, color: Color, additive: bool = false) -> MeshInstance3D:
	var node: MeshInstance3D
	if _pooled_weapon_effects.is_empty():
		node = MeshInstance3D.new()
		node.material_override = _fx_mat(Color.WHITE)
		fx_root.add_child(node)
	else:
		node = _pooled_weapon_effects.pop_back()
	var material := node.material_override as StandardMaterial3D
	material.albedo_color = color
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	node.mesh = mesh
	node.show()
	return node

func _retire_fx(effect: Dictionary) -> void:
	var node: Node3D = effect.node
	if not is_instance_valid(node):
		return
	if effect.kind in ["burst", "beam"]:
		node.hide()
		_pooled_weapon_effects.append(node)
	else:
		node.queue_free()

func _spawn_burst(
	pos: Vector3, col: Color, radius: float, ttl: float,
	grow: float = 2.6, drift: Vector3 = Vector3.ZERO, additive: bool = false
) -> void:
	if active_fx.size() >= MAX_ACTIVE_FX:
		return
	if _burst_mesh == null:
		_burst_mesh = SphereMesh.new()
		_burst_mesh.radius = 1.0
		_burst_mesh.height = 2.0
		_burst_mesh.radial_segments = 10
		_burst_mesh.rings = 5
	var mi := _take_weapon_effect(_burst_mesh, col, additive)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.rotation = Vector3.ZERO
	mi.scale = Vector3.ONE * radius
	mi.position = pos
	# While paused (scripted captures) the effect is held still, so begin it part-way through.
	var start_ttl := ttl * (0.55 if SimEngine.paused else 1.0)
	active_fx.append({"node": mi, "mat": mi.material_override, "ttl": start_ttl, "max": ttl, "kind": "burst",
		"col": col, "grow": grow, "base_scale": radius, "origin": pos, "drift": drift})

func _spawn_scorch(pos: Vector3, radius: float) -> void:
	if active_fx.size() >= MAX_ACTIVE_FX:
		return
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = 0.03
	c.radial_segments = 14
	mi.mesh = c
	var col := Color(0.05, 0.04, 0.03, 0.55)
	var m := _fx_mat(col)
	mi.material_override = m
	mi.position = pos + Vector3(0, 0.05, 0)
	fx_root.add_child(mi)
	active_fx.append({"node": mi, "mat": m, "ttl": 16.0, "max": 16.0, "kind": "scorch", "col": col, "grow": 0.0})

# While the sim is paused (scripted captures) transient effects hold still, so a frame taken after a
# small step shows them; every further paused step clears the previous ones. Scorch marks always fade in real time.
func _skip_transient_fx() -> bool:
	return SimEngine.paused and SimEngine.last_step_count > 6

func _on_paused_step() -> void:
	_mineral_sparks.clear()
	_mineral_spark_emit_at.clear()
	for i in range(active_fx.size() - 1, -1, -1):
		if active_fx[i]["kind"] != "scorch":
			_retire_fx(active_fx[i])
			active_fx.remove_at(i)

func _update_fx(delta: float) -> void:
	for i in range(active_fx.size() - 1, -1, -1):
		var fx: Dictionary = active_fx[i]
		if fx.kind == "sentry_missile":
			if not _update_sentry_missile(fx, delta):
				active_fx.remove_at(i)
			continue
		if not (SimEngine.paused and fx["kind"] != "scorch"):
			fx["ttl"] -= delta
		if fx["ttl"] <= 0.0 or not is_instance_valid(fx["node"]):
			_retire_fx(fx)
			active_fx.remove_at(i)
			if fx.kind == "projectile" and fx.ttl <= 0.0 and float(fx.impact) > 0.0:
				_spawn_burst(fx.end, fx.col, fx.impact, 0.17, 2.0)
			continue
		var t: float = 1.0 - float(fx["ttl"]) / float(fx["max"])
		var col: Color = fx["col"]
		match str(fx["kind"]):
			"burst":
				fx["mat"].albedo_color = Color(col.r, col.g, col.b, (1.0 - t) * col.a)
				fx["node"].scale = Vector3.ONE * (float(fx.get("base_scale", 1.0)) * lerpf(0.5, float(fx["grow"]), t))
				if fx["drift"] != Vector3.ZERO:
					fx["node"].position = fx["origin"] + fx["drift"] * t
			"scorch":
				fx["mat"].albedo_color = Color(col.r, col.g, col.b, col.a * clampf((1.0 - t) * 2.0, 0.0, 1.0))
			"beam":
				fx["mat"].albedo_color = Color(col.r, col.g, col.b, 1.0 - t)
			"spine":
				var rise := sin(clampf((t - float(fx.delay)) / (1.0 - float(fx.delay)), 0.0, 1.0) * PI)
				fx.node.scale.y = maxf(0.01, rise)
				fx.node.position.y = float(fx.ground) + rise * 0.95
			"projectile":
				var start: Vector3 = fx.start
				var end: Vector3 = fx.end
				fx.node.position = start.lerp(end, t) + Vector3.UP * (float(fx.arc) * 4.0 * t * (1.0 - t))
			"tumble":
				fx.node.position = fx.origin + fx.drift * t + Vector3.UP * (sin(t * PI) * 2.4)
				fx.node.rotation.z = -1.65 * t
			"psionic_wave":
				var max_s: float = float(fx.get("grow", 27.0))
				var cur_s: float = lerpf(1.0, max_s, 1.0 - pow(1.0 - t, 2.1))
				fx["node"].scale = Vector3(cur_s, 1.0 + 0.35 * (1.0 - t), cur_s)
				fx["mat"].albedo_color = Color(col.r, col.g, col.b, pow(1.0 - t, 1.25) * col.a)
			"afterimage":
				fx["node"].position = (fx["origin"] as Vector3) + (fx["drift"] as Vector3) * t
				fx["mat"].albedo_color = Color(col.r, col.g, col.b, (1.0 - t) * col.a)
				fx["node"].scale = Vector3.ONE * (float(fx.get("base_scale", 1.0)) * lerpf(1.0, 1.12, t))
			"ship_crash":
				_update_ship_crash(fx, t)

func _weapon_color(owner_id: int, is_splash: bool) -> Color:
	var pcol: Color = RTSData.get_player_color(owner_id)
	return pcol.lightened(0.26) if is_splash else pcol.lightened(0.42)

func _on_weapon_attack(attacker: Dictionary, target: Dictionary, weapon: Dictionary, _hit_shields: bool) -> void:
	if not SimEngine.can_see_unit(_viewing_player, attacker):
		return
	var from_pos: Vector2 = attacker.pos
	var to_pos: Vector2 = target.pos
	var is_splash := float(weapon.get("splash_radius", 0.0)) > 0.0
	if _skip_transient_fx() or (not _effect_near_view(from_pos) and not _effect_near_view(to_pos)):
		return
	if weapon.has("sentry_flight_ticks"):
		_render_sentry_volley(attacker, target, weapon)
		return
	if weapon.has("firebomb_flight_ticks"):
		var throw_origin: Vector3 = weapon.get("firebomb_origin", Vector3(from_pos.x, SimEngine.unit_visual_elevation(attacker) + 1.15, from_pos.y))
		_spawn_burst(throw_origin, Color("#ffc36b"), 0.18, 0.11, 1.7, Vector3.UP * 0.35, true)
		return
	if attacker.unit_type == "ridge_scout":
		_play_scout_animation(attacker.tag, "fire")
	elif attacker.unit_type == "spine_ambusher":
		_play_robotics_clip(attacker.tag, "attack")
		_render_spine_line(attacker, target)
		return
	elif attacker.unit_type in ["bastion_walker", "mirage_adept", "storm_scribe", "lattice_archon",
			"rupture_crawler", "corrosion_flyer", "brood_siege_flyer", "locust_landed",
			"dawn_interceptor", "prism_ray", "horizon_lancer", "pursuit_fighter", "shade_agent", "sunseer"]:
		_play_robotics_clip(attacker.tag, "attack")
	if attacker.unit_type == "aegis_relay" and SimEngine.ladder_rules:
		_render_relay_fire(attacker, target)
		return
	if attacker.unit_type == "matriarch_vaelis":
		_render_vaelis_basic_attack(attacker, target, weapon)
		return
	var p1 := Vector3(from_pos.x, SimEngine.unit_visual_elevation(attacker) + 1.3, from_pos.y)
	var siege_shot: bool = attacker.unit_type == "howitzer_emplaced"
	var profile := AttackMotion.profile(attacker.unit_type)
	if profile.is_empty():
		profile = AttackMotion.profile(_attack_model_type(attacker))
	if siege_shot:
		p1 = _fire_siege_gun(attacker)
	elif not profile.is_empty():
		_render_profiled_attack(attacker, target, profile, is_splash, weapon)
		return
	if not SimEngine.can_see_unit(_viewing_player, target) or active_fx.size() >= MAX_ACTIVE_FX:
		return
	var p2 := Vector3(to_pos.x, SimEngine.unit_visual_elevation(target) + 1.0, to_pos.y)
	if attacker.unit_type in ["torchguard", "cinder_runner", "cinder_guard", "sentinel_mine_armed", "vortex_rover", "atlas_walker", "atlas_walker_precision"]:
		_render_workshop_attack(attacker, weapon, p1, p2)
		return
	if attacker.unit_type in ["night_harrier", "sky_sentry", "sky_sentry_defender", "dreadnought", "flagship_starfall", "bastion_turret", "fortified_hub"]:
		_render_meridian_air_attack(attacker, p1, p2)
		return
	if attacker.unit_type == "shade_agent":
		var muzzle := _shade_muzzle(attacker)
		_spawn_weapon_streak(muzzle, p2, Color("#efbb80"), 0.09, 0.12)
		_spawn_burst(muzzle, Color("#ffc278"), 0.28, 0.10, 1.9)
		return
	if attacker.unit_type in ["dawn_interceptor", "prism_ray", "horizon_lancer", "sunseer"]:
		var hull := unit_nodes.get(attacker.tag) as Node3D
		var emitters := ["LeftEmitter", "RightEmitter"] if attacker.unit_type == "dawn_interceptor" else ["BeamOrigin"]
		var tint := Color("#d7f1ff")
		if attacker.unit_type == "sunseer":
			tint = Color("#7beacc")
		if int(attacker.get("alignment_until", 0)) > SimEngine.tick:
			tint = Color("#f8d880")
		for emitter in emitters:
			var anchor := hull.find_child(emitter, true, false) as Node3D if hull else null
			var origin := anchor.global_position if anchor else p1
			_spawn_weapon_streak(origin, p2, tint, 0.32 if attacker.unit_type == "prism_ray" else 0.13, 0.19)
		_spawn_burst(p2, tint, 0.42, 0.18, 1.45)
		return
	if attacker.unit_type in ["corrosion_flyer", "brood_siege_flyer"]:
		var flight := 0.22 if attacker.unit_type == "corrosion_flyer" else 0.36
		var anchors := ["Muzzle"] if attacker.unit_type == "corrosion_flyer" else ["LeftLauncher", "RightLauncher"]
		var model := unit_nodes.get(attacker.tag) as Node3D
		for anchor_name in anchors:
			var anchor := model.find_child(anchor_name, true, false) as Node3D if model else null
			var origin := anchor.global_position if anchor else p1
			_spawn_attack_projectile(origin, p2, Color("#d3e17d"), flight, "lob", 0.0, 0.6)
		_spawn_burst(p2, Color("#d3e17d"), 0.65, 0.24, 1.7)
		return
	var dist := p1.distance_to(p2)
	if dist < 0.2:
		return
	var col := Color("#ffc074") if siege_shot else _weapon_color(attacker.owner, is_splash)
	if attacker.unit_type == "mireweaver" and attacker.has("campaign_weapon"):
		col = Color("#bde46a")
	var width := float(weapon.get("beam_width", 0.22 if is_splash else 0.12))
	_spawn_weapon_streak(p1, p2, col, width * (0.6 if siege_shot else 1.0), 0.075 if siege_shot else 0.16)
	if not siege_shot:
		_spawn_burst(p1, Color(col.r, col.g, col.b, 0.9), 0.35, 0.1, 1.6)
	_spawn_burst(p2, Color(col.r, col.g, col.b, 0.8), 1.4 if is_splash else 0.45, 0.22, 2.4 if is_splash else 1.8)

func _render_spine_line(attacker: Dictionary, target: Dictionary) -> void:
	var origin: Vector2 = attacker.pos
	var direction := origin.direction_to(target.pos)
	var reach := SimEngine.weapon_range_against(attacker, target) + float(attacker.radius)
	var material := _fx_mat(Color("#cf824e"))
	for distance in range(2, ceili(reach), 2):
		if active_fx.size() >= MAX_ACTIVE_FX:
			break
		var point := origin + direction * float(distance)
		if not SimEngine.can_see_position(_viewing_player, point):
			continue
		var spike := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.42
		cone.height = 1.9
		cone.radial_segments = 5
		spike.mesh = cone
		spike.material_override = material
		var ground := SimEngine.get_elevation_at(point)
		spike.position = Vector3(point.x, ground, point.y)
		spike.scale.y = 0.01
		fx_root.add_child(spike)
		active_fx.append({"node": spike, "kind": "spine", "ttl": 0.45, "max": 0.45, "ground": ground,
			"delay": float(distance) / reach * 0.42, "col": Color.WHITE})

func _render_sentry_volley(turret: Dictionary, target: Dictionary, weapon: Dictionary) -> void:
	if not SimEngine.can_see_unit(_viewing_player, target):
		return
	if _sentry_dart_mesh == null:
		_sentry_dart_mesh = CapsuleMesh.new()
		_sentry_dart_mesh.radius = 0.14
		_sentry_dart_mesh.height = 0.85
		_sentry_dart_mesh.radial_segments = 8
		_sentry_dart_mesh.rings = 3
		_sentry_plume_mesh = CylinderMesh.new()
		_sentry_plume_mesh.top_radius = 0.015
		_sentry_plume_mesh.bottom_radius = 0.12
		_sentry_plume_mesh.height = 1.75
		_sentry_plume_mesh.radial_segments = 6
	var origin := Vector3(turret.pos.x, SimEngine.unit_visual_elevation(turret), turret.pos.y)
	var heading := Basis(Vector3.UP, -float(turret.facing))
	for index in range(int(weapon.sentry_volley_size)):
		if active_fx.size() >= MAX_ACTIVE_FX:
			break
		var side := -1.0 if (int(weapon.sentry_first_tube) + index) % 2 == 0 else 1.0
		var muzzle := Models.SENTRY_MUZZLE
		muzzle.z *= side
		var start := origin + heading * muzzle
		var shot := Node3D.new()
		shot.position = start
		shot.visible = false
		fx_root.add_child(shot)
		var body := MeshInstance3D.new()
		body.mesh = _sentry_dart_mesh
		body.rotation.x = PI * 0.5
		body.material_override = Models.mat("sentry_dart", Color("#fff2ca"), Color("#ffb962"), 1.0)
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shot.add_child(body)
		var trail := MeshInstance3D.new()
		trail.mesh = _sentry_plume_mesh
		trail.rotation.x = PI * 0.5
		trail.position.z = 1.04
		trail.material_override = Models.mat("sentry_exhaust", Color("#ffc574"), Color("#ff8f42"), 1.15, 0.0, 0.8, 0.65)
		trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shot.add_child(trail)
		var launches := SimEngine.tick + index
		active_fx.append({"kind": "sentry_missile", "node": shot, "start": start, "end": _sentry_impact_point(target),
			"curve": Vector3.UP * 1.9 + heading * Vector3(0, 0, side * 0.9), "target": target.tag,
			"launches": launches, "ticks": int(weapon.sentry_flight_ticks), "last_tick": SimEngine.tick, "fraction": 0.0})

func _sentry_impact_point(target: Dictionary) -> Vector3:
	return Vector3(target.pos.x, SimEngine.unit_visual_elevation(target) + minf(1.1, target.radius), target.pos.y)

func _update_sentry_missile(fx: Dictionary, delta: float) -> bool:
	var shot: Node3D = fx.node
	if not is_instance_valid(shot):
		return false
	var elapsed_ticks: int = SimEngine.tick - int(fx.launches)
	if elapsed_ticks >= int(fx.ticks):
		shot.queue_free()
		return false
	if elapsed_ticks < 0:
		return true
	if int(fx.last_tick) != SimEngine.tick:
		fx.last_tick = SimEngine.tick
		fx.fraction = 0.0
	elif not SimEngine.paused:
		fx.fraction = minf(float(fx.fraction) + delta * SimEngine.TICK_RATE * SimEngine.sim_speed, 1.0)
	var target: Dictionary = SimEngine.units.get(fx.target, {})
	if not target.is_empty() and SimEngine.can_see_unit(_viewing_player, target):
		fx.end = _sentry_impact_point(target)
	var t := pow((elapsed_ticks + float(fx.fraction)) / float(fx.ticks), 1.30)
	var start: Vector3 = fx.start
	var finish: Vector3 = fx.end
	var curve: Vector3 = fx.curve
	var position := start.lerp(finish, t) + curve * (4.0 * t * (1.0 - t))
	var tangent := (finish - start) + curve * (4.0 - 8.0 * t)
	if not shot.visible:
		_spawn_burst(start, Color("#ffd897"), 0.24, 0.10, 2.0)
	shot.visible = true
	if tangent.length_squared() > 0.01:
		var up := Vector3.RIGHT if absf(tangent.normalized().y) > 0.98 else Vector3.UP
		shot.look_at_from_position(position, position + tangent, up)
	else:
		shot.global_position = position
	return true

func _render_relay_fire(relay: Dictionary, target: Dictionary) -> void:
	var start := Vector3(relay.pos.x, SimEngine.unit_visual_elevation(relay) + 2.26, relay.pos.y)
	var node := unit_nodes.get(relay.tag) as Node3D
	if node and node.has_meta("relay_muzzle"):
		var turret: Node3D = node.get_meta("relay_turret")
		var muzzle: Node3D = node.get_meta("relay_muzzle")
		turret.rotation.y = -float(relay.facing)
		start = muzzle.global_position
	var color := Color("#9ee9ff")
	_spawn_burst(start, color, 0.48, 0.095, 1.7, Vector3.ZERO, true)
	if SimEngine.can_see_unit(_viewing_player, target):
		var end := Vector3(target.pos.x, SimEngine.unit_visual_elevation(target) + 0.8, target.pos.y)
		_spawn_attack_projectile(start, end, color, 0.24, "missile", 0.35)

func _spawn_weapon_streak(p1: Vector3, p2: Vector3, col: Color, width: float, duration: float) -> void:
	var distance := p1.distance_to(p2)
	if distance < 0.2 or active_fx.size() >= MAX_ACTIVE_FX:
		return
	var beam := _take_weapon_effect(_streak_mesh, col)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var up := Vector3.RIGHT if absf((p2 - p1).y) / distance > 0.999 else Vector3.UP
	beam.look_at_from_position((p1 + p2) * 0.5, p2, up)
	beam.scale = Vector3(width, width, distance)
	active_fx.append({"node": beam, "mat": beam.material_override, "ttl": duration, "max": duration, "kind": "beam", "col": col})

func _spawn_attack_projectile(
	start: Vector3, end: Vector3, col: Color, radius: float, kind: String, impact: float, travel_time: float = 0.0
) -> void:
	if active_fx.size() >= MAX_ACTIVE_FX:
		return
	var shot := MeshInstance3D.new()
	if kind == "glaive":
		if _glaive_mesh == null:
			_glaive_mesh = TorusMesh.new()
			_glaive_mesh.inner_radius = 0.55
			_glaive_mesh.outer_radius = 1.5
			_glaive_mesh.rings = 12
			_glaive_mesh.ring_segments = 6
		shot.mesh = _glaive_mesh
	else:
		if _projectile_mesh == null:
			_projectile_mesh = SphereMesh.new()
			_projectile_mesh.radius = 1.0
			_projectile_mesh.height = 2.0
			_projectile_mesh.radial_segments = 8
			_projectile_mesh.rings = 4
		shot.mesh = _projectile_mesh
	shot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shot.material_override = _fx_mat(col)
	shot.position = start
	fx_root.add_child(shot)
	if kind == "missile" and start.distance_squared_to(end) > 0.01:
		var aim := (end - start).normalized()
		var up := Vector3.RIGHT if absf(aim.y) > 0.99 else Vector3.UP
		shot.look_at(end, up)
		shot.scale = Vector3(0.65, 0.65, 2.7) * radius
	else:
		shot.scale = Vector3.ONE * radius
	var duration := travel_time if travel_time > 0.0 else (0.17 if kind == "lob" else 0.115)
	var arc := minf(3.5, start.distance_to(end) * 0.19) if kind == "lob" else 0.4
	active_fx.append({
		"node": shot, "ttl": duration, "max": duration, "kind": "projectile", "col": col,
		"start": start, "end": end, "arc": arc, "impact": impact,
	})

func _render_profiled_attack(attacker: Dictionary, target: Dictionary, profile: Dictionary, splash: bool, weapon: Dictionary = {}) -> void:
	var node := unit_nodes.get(attacker.tag) as Node3D
	if node and node.has_meta("blade_rig"):
		var rig: Dictionary = node.get_meta("blade_rig")
		BladeMelee.strike(rig, anim_time, int(weapon.get("attacks", 1)))
		node.set_meta("attack_time", anim_time)
		if SimEngine.can_see_unit(_viewing_player, target):
			var to_target: Vector2 = target.pos - attacker.pos
			var dir2 := to_target.normalized() if to_target.length_squared() > 0.001 else Vector2.from_angle(float(attacker.facing))
			var contact_2d: Vector2 = target.pos - dir2 * maxf(0.0, float(target.radius) - 0.35)
			var impact_y := SimEngine.unit_visual_elevation(target) + clampf(float(target.radius) * 0.9, 0.55, 1.35)
			var impact := Vector3(contact_2d.x, impact_y, contact_2d.y)
			var tint := BladeMelee.impact_color(rig)
			var flash_r := clampf(float(profile.get("flash", 0.44)) * 0.85, 0.24, 0.92)
			_spawn_burst(impact, tint, flash_r, 0.14, 2.15, Vector3.ZERO, true)
			var a_type := str(attacker.get("unit_type", ""))
			if a_type == "rift_behemoth":
				var g_pt := Vector3(contact_2d.x, SimEngine.get_elevation_at(contact_2d) + 0.14, contact_2d.y)
				_spawn_psionic_ring(g_pt, Color(1.0, 0.14, 0.22, 0.90), 0.72, 1.04, 0.30, 3.6)
				_spawn_burst(impact, Color(1.0, 0.28, 0.16, 0.88), 1.05, 0.22, 2.35, Vector3.UP * 0.6, true)
			elif a_type == "rift_reaver":
				var g_pt_r := Vector3(contact_2d.x, SimEngine.get_elevation_at(contact_2d) + 0.14, contact_2d.y)
				_spawn_psionic_ring(g_pt_r, Color(0.14, 0.88, 1.0, 0.84), 0.60, 0.86, 0.24, 2.7)
		return
	var offsets: Array[Vector3] = []
	if node and node.has_meta("attack_anchors"):
		node.set_meta("attack_time", anim_time)
		offsets.assign(node.get_meta("attack_anchors"))
	if offsets.is_empty():
		offsets.append(Vector3(float(attacker.radius) * 0.78, float(attacker.radius) * 0.76, 0))
	var heading := Basis(Vector3.UP, -float(attacker.facing))
	var origin := Vector3(attacker.pos.x, SimEngine.unit_visual_elevation(attacker), attacker.pos.y)
	var end := Vector3(target.pos.x, SimEngine.unit_visual_elevation(target) + minf(2.0, float(target.radius)), target.pos.y)
	var color := Color(str(profile.color))
	var flash := float(profile.flash)
	var kind := str(profile.kind)
	var visible_target := SimEngine.can_see_unit(_viewing_player, target)
	var impact_radius := maxf(0.75, flash * 1.7) if splash else flash * 0.73
	var has_flight := kind in ["acid", "lob", "missile", "glaive"]
	for offset in offsets:
		var start := origin + heading * offset
		match kind:
			"ballistic", "cannon":
				_spawn_burst(start, color, flash, 0.078, 1.25, heading.x * 0.45, true)
				if kind == "cannon":
					_spawn_burst(start, Color(0.31, 0.28, 0.25, 0.48), flash * 0.65, 0.29, 2.0, Vector3.UP * 0.65)
				if visible_target:
					_spawn_weapon_streak(start, end, color, flash * 0.28, 0.062)
			"acid", "lob", "missile", "glaive":
				_spawn_burst(start, color, flash * 0.66, 0.095, 1.5)
				if visible_target:
					_spawn_attack_projectile(start, end, color, flash * 0.72, kind, impact_radius if offset == offsets[0] else 0.0)
			"beam", "arc":
				_spawn_burst(start, color, flash, 0.12, 1.4, Vector3.ZERO, true)
				if visible_target:
					_spawn_weapon_streak(start, end, color, flash * 0.66, 0.19 if kind == "beam" else 0.075)
			"shockwave":
				_spawn_burst(start, color, flash, 0.12, 1.7, Vector3.ZERO, true)
				if visible_target:
					_spawn_archon_lightning(start, end, color)
			"melee":
				if visible_target:
					var side := heading.z * flash * 1.6
					_spawn_weapon_streak(end - side - Vector3.UP * flash, end + side + Vector3.UP * flash, color, flash * 0.35, 0.09)
	if visible_target and not has_flight:
		_spawn_burst(end, Color(color.r, color.g, color.b, 0.78), impact_radius, 0.17, 2.0)

func _spawn_archon_lightning(start: Vector3, end: Vector3, color: Color) -> void:
	var sideways := (end - start).cross(Vector3.UP).normalized()
	var previous := start
	for segment in range(1, 6):
		var fraction := float(segment) / 5.0
		var bend := sin(fraction * PI) * 0.68
		var angle := SimEngine.tick * 0.81 + segment * 2.47
		var point := start.lerp(end, fraction) + (sideways * cos(angle) + Vector3.UP * sin(angle)) * bend
		_spawn_weapon_streak(previous, point, color, 0.18, 0.17)
		previous = point

func _fire_siege_gun(attacker: Dictionary) -> Vector3:
	var base := Vector3(attacker.pos.x, SimEngine.unit_visual_elevation(attacker), attacker.pos.y)
	var heading := Basis(Vector3.UP, -float(attacker.facing))
	var direction := heading * Vector3(0.9, 0.44, 0.0)
	var muzzle := base + heading * Vector3(3.7, 3.3, 0.0)
	var unit := unit_nodes.get(attacker.tag) as Node3D
	if unit and unit.has_meta("siege_gun"):
		var rig: Dictionary = unit.get_meta("siege_gun")
		var rest: Transform3D = rig.rest
		muzzle = base + heading * (rest * rig.muzzle)
		direction = heading * rest.basis.x.normalized()
		unit.set_meta("siege_shot_time", anim_time)
	if _effect_near_view(attacker.pos):
		_spawn_burst(muzzle, Color(1.0, 0.96, 0.79, 1.0), 0.83, 0.085, 1.4, direction * 0.25, true)
		_spawn_burst(muzzle + direction * 0.46, Color(1.0, 0.45, 0.09, 0.62), 0.88, 0.135, 1.9, direction * 0.9, true)
		_spawn_burst(muzzle, Color(0.30, 0.27, 0.24, 0.54), 0.44, 0.58, 3.2, direction * 1.8 + Vector3.UP * 0.8)
		var side := direction.cross(Vector3.UP).normalized()
		var brake := muzzle - direction * 0.4
		var jet := Color(1.0, 0.66, 0.24, 0.88)
		for lateral in [side, -side]:
			_spawn_burst(brake + lateral * 0.28, jet, 0.35, 0.095, 1.3, lateral * 1.6 - direction * 0.35, true)
	return muzzle

func _on_unit_phased(from_pos: Vector2, to_pos: Vector2, tag: int) -> void:
	if _skip_transient_fx():
		return
	var unit: Dictionary = SimEngine.units.get(tag, {})
	if unit.is_empty() or str(unit.get("unit_type", "")) == "matriarch_vaelis":
		return
	var endpoint := unit.duplicate()
	for p in [from_pos, to_pos]:
		endpoint.pos = p
		if not SimEngine.can_see_unit(_viewing_player, endpoint):
			continue
		_spawn_burst(Vector3(p.x, SimEngine.get_elevation_at(p) + 1.3, p.y), Color(0.4, 0.85, 1.0, 0.9), 0.9, 0.4, 2.6)

func _update_canticle_fx() -> void:
	if (SimEngine.canticle_storms.is_empty() and SimEngine.match_state.get("borer_blasts", []).is_empty()) or _skip_transient_fx():
		_storm_visual_pulse = -1
		return
	var pulse := floori(SimEngine.tick / 9.0)
	if pulse == _storm_visual_pulse:
		return
	_storm_visual_pulse = pulse
	var radius := SimEngine.canticle_storm_radius()
	for zone in SimEngine.visible_canticle_storms(_viewing_player):
		if not _effect_near_view(zone.pos):
			continue
		for strike in range(3):
			var angle := pulse * 2.4 + strike * TAU / 3.0
			var point: Vector2 = zone.pos + Vector2.from_angle(angle) * float(zone.get("radius", radius)) * (0.3 + 0.2 * strike)
			var base := Vector3(point.x, SimEngine.get_elevation_at(point) + 0.15, point.y)
			var elbow := base + Vector3(cos(angle) * 0.52, 1.1, sin(angle) * 0.52)
			var tip := base + Vector3(sin(angle) * 0.7, 3.1, cos(angle) * 0.7)
			var tint := Color("#d8a9ff") if zone.has("starts") else Color(0.55, 0.75, 1.0, 0.84)
			_spawn_weapon_streak(base, elbow, tint, 0.11, 0.13)
			_spawn_weapon_streak(elbow, tip, tint, 0.085, 0.13)

func _update_neural_tether_fx() -> void:
	if SimEngine.neural_tethers.is_empty() or _skip_transient_fx():
		return
	var pulse := floori(SimEngine.tick / 9.0)
	if pulse == _tether_visual_pulse:
		return
	_tether_visual_pulse = pulse
	for tag in SimEngine.neural_tethers:
		var caster: Dictionary = SimEngine.units.get(tag, {})
		var target: Dictionary = SimEngine.units.get(SimEngine.neural_tethers[tag].target, {})
		if (caster.is_empty() or target.is_empty() or not _effect_near_view(caster.pos)
				or not SimEngine.can_see_unit(_viewing_player, caster) or not SimEngine.can_see_unit(_viewing_player, target)):
			continue
		var origin := Vector3(caster.pos.x, SimEngine.unit_visual_elevation(caster) + 1.0, caster.pos.y)
		var endpoint := Vector3(target.pos.x, SimEngine.unit_visual_elevation(target) + 1.0, target.pos.y)
		_spawn_weapon_streak(origin, endpoint, Color("#cda2f2"), 0.14, 0.15)

func _render_workshop_attack(unit: Dictionary, weapon: Dictionary, from: Vector3, to: Vector3) -> void:
	_play_robotics_clip(unit.tag, "attack")
	var model := unit_nodes.get(unit.tag) as Node3D
	var muzzle_names := ["Muzzle_Main"]
	match unit.unit_type:
		"torchguard", "cinder_runner", "cinder_guard":
			muzzle_names = ["Muzzle_Flame_L", "Muzzle_Flame_R"]
		"sentinel_mine_armed":
			muzzle_names = ["Muzzle_Launch"]
		"atlas_walker", "atlas_walker_precision":
			match weapon.name:
				"Javelin Rack": muzzle_names = ["Muzzle_Missile_L1", "Muzzle_Missile_L2", "Muzzle_Missile_R1", "Muzzle_Missile_R2"]
				"Precision Punisher": muzzle_names = ["Muzzle_HeavyGun_L", "Muzzle_HeavyGun_R"]
				_: muzzle_names = ["Muzzle_Cannon_L", "Muzzle_Cannon_R"]
	for muzzle in muzzle_names:
		var anchor := model.find_child(muzzle, true, false) as Node3D if model else null
		var origin := anchor.global_position if anchor else from
		if unit.unit_type in ["torchguard", "cinder_runner", "cinder_guard"]:
			var direction := (to - origin).normalized()
			var reach := minf(origin.distance_to(to) + 2.0, float(weapon.get("line_splash_length", 7.0)))
			var end := origin + direction * reach
			_spawn_weapon_streak(origin, end, Color("#ff9e46"), 0.42, 0.23)
			_spawn_burst(end, Color("#ff782c"), 0.7, 0.28, 2.25, Vector3.UP, true)
		elif unit.unit_type == "sentinel_mine_armed":
			var travel := LadderRules.MINE_MISSILE_RISE_SECONDS + _missile_travel_time(origin.distance_to(to),
				LadderRules.MINE_MISSILE_ACCELERATION, LadderRules.MINE_MISSILE_MAX_SPEED)
			_spawn_attack_projectile(origin, to, Color("#ffcf86"), 0.22, "lob", 0.0, travel)
		else:
			_spawn_attack_projectile(origin, to, Color("#ffcf86"), 0.14, "missile", 0.7, 0.18)

func _shade_muzzle(unit: Dictionary) -> Vector3:
	var fallback := Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 1.2, unit.pos.y)
	return _model_anchor(unit.tag, "Muzzle", fallback)

func _model_anchor(tag: int, name: String, fallback: Vector3) -> Vector3:
	var model := unit_nodes.get(tag) as Node3D
	var anchor := model.find_child(name, true, false) as Node3D if model else null
	return anchor.global_position if anchor else fallback

func _missile_travel_time(distance: float, acceleration: float, max_speed: float) -> float:
	var accel_distance := max_speed * max_speed / (2.0 * acceleration)
	return sqrt(2.0 * distance / acceleration) if distance <= accel_distance \
		else max_speed / acceleration + (distance - accel_distance) / max_speed

func _render_meridian_air_attack(unit: Dictionary, from: Vector3, to: Vector3) -> void:
	_play_robotics_clip(unit.tag, "attack")
	match unit.unit_type:
		"night_harrier", "sky_sentry":
			var tint := Color("#ffc27a") if unit.unit_type == "night_harrier" else Color("#a6ddff")
			for muzzle in ["MuzzleLeft", "MuzzleRight"]:
				var origin := _model_anchor(unit.tag, muzzle, from)
				_spawn_burst(origin, tint, 0.34, 0.10, 1.8, Vector3.ZERO, true)
				_spawn_attack_projectile(origin, to, tint, 0.17, "missile", 0.55, 0.20)
		"dreadnought", "bastion_turret":
			var muzzle := "MuzzleLeft" if posmod(SimEngine.tick, 2) == 0 else "MuzzleRight"
			var tint := Color("#ffb76a") if unit.unit_type == "dreadnought" else Color("#a3e5ff")
			var origin := _model_anchor(unit.tag, muzzle, from)
			_spawn_weapon_streak(origin, to, tint, 0.15, 0.10)
			_spawn_burst(origin, tint, 0.35, 0.11, 1.65)
		"flagship_starfall":
			var muzzles := [
				"MuzzleBowL", "MuzzleBowR",
				"MuzzlePort_0", "MuzzleStarboard_0",
				"MuzzlePort_1", "MuzzleStarboard_1",
				"MuzzlePort_2", "MuzzleStarboard_2",
			]
			var pair_idx := posmod(SimEngine.tick + int(unit.get("tag", 0)), 4) * 2
			for offset in [0, 1]:
				var m_name: String = muzzles[pair_idx + offset]
				var origin := _model_anchor(unit.tag, m_name, from)
				_spawn_weapon_streak(origin, to, Color("#ffb84d"), 0.22, 0.12)
				_spawn_weapon_streak(origin, to, Color("#fff3c4"), 0.10, 0.10)
				_spawn_burst(origin, Color("#7dd3fc"), 0.42, 0.11, 1.75, Vector3.ZERO, true)
			_spawn_burst(to, Color("#ffbe5c"), 0.62, 0.15, 1.9, Vector3.UP * 0.3, true)
		_:
			var origin := _model_anchor(unit.tag, "Muzzle", from)
			var tint := Color("#ffdbad")
			_spawn_weapon_streak(origin, to, tint, 0.27, 0.13)
			_spawn_burst(origin, tint, 0.63, 0.16, 2.0, Vector3.ZERO, true)
			_spawn_burst(to, tint, 0.77, 0.23, 2.35, Vector3.UP)

func _render_meridian_capital_ability(unit: Dictionary, ability: String, point: Vector2) -> void:
	var visible := SimEngine.can_see_unit(_viewing_player, unit)
	var from := Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 0.8, unit.pos.y)
	if visible and ability in ["systems_jammer", "armor_breaker", "deploy_bastion_turret", "dreadnought_jump", "dreadnought_beam"]:
		_play_robotics_clip(unit.tag, "cast")
	if _skip_transient_fx() or not _effect_near_view(point) or not SimEngine.can_see_position(_viewing_player, point):
		return
	var to := Vector3(point.x, SimEngine.get_elevation_at(point) + 0.8, point.y)
	var target_tag: int = unit.get("visual_target_tag", unit.get("dread_beam", {}).get("target", 0))
	var target: Dictionary = SimEngine.units.get(target_tag, {})
	if not target.is_empty() and SimEngine.can_see_unit(_viewing_player, target):
		to.y = SimEngine.unit_visual_elevation(target) + 0.8
	match ability:
		"systems_jammer", "armor_breaker":
			if visible:
				var color := Color("#76dbff") if ability == "systems_jammer" else Color("#f2b154")
				var muzzle := _model_anchor(unit.tag, "Muzzle", from)
				var distance: float = unit.pos.distance_to(point)
				var acceleration: float = LadderRules.WATCHKEEPER_MISSILE_ACCELERATION[ability]
				var max_speed: float = LadderRules.WATCHKEEPER_MISSILE_MAX_SPEED[ability]
				var travel := _missile_travel_time(distance, acceleration, max_speed)
				_spawn_attack_projectile(muzzle, to, color, 0.25, "missile", 0.0, maxf(travel, SimEngine.TICK_DT))
		"systems_jammer_impact":
			_spawn_burst(to, Color("#7aebff"), 1.15, 0.42, 2.1, Vector3.UP, true)
		"armor_breaker_impact":
			_spawn_burst(to, Color("#ff9b3c"), 2.8, 0.52, 2.6, Vector3.UP, true)
		"sentinel_impact":
			_spawn_burst(to, Color("#ffb556"), 1.7, 0.38, 2.6, Vector3.UP, true)
		"deploy_bastion_turret":
			_spawn_burst(to, Color("#a7e6ff"), 0.9, 0.45, 2.0, Vector3.UP)
		"dreadnought_jump", "dreadnought_arrival":
			if visible:
				_spawn_burst(from, Color("#a7dcff"), 2.6, 0.68, 2.9, Vector3.ZERO, true)
		"dreadnought_beam":
			if visible:
				var is_sf: bool = str(unit.get("unit_type", "")) == "flagship_starfall"
				_spawn_burst(_model_anchor(unit.tag, "SiegeMuzzle", from), Color("#7dd3fc") if is_sf else Color("#ffe1a2"), 1.45 if is_sf else 0.85, 0.8, 1.85, Vector3.ZERO, true)
		"dreadnought_beam_hit":
			var is_sf_hit: bool = str(unit.get("unit_type", "")) == "flagship_starfall"
			if visible:
				var s_muz := _model_anchor(unit.tag, "SiegeMuzzle", from)
				_spawn_weapon_streak(s_muz, to, Color("#ffb732") if is_sf_hit else Color("#ffd896"), 1.05 if is_sf_hit else 0.68, 0.34 if is_sf_hit else 0.28)
				if is_sf_hit:
					_spawn_weapon_streak(s_muz, to, Color("#fffbeb"), 0.46, 0.30)
			_spawn_burst(to, Color("#ff9e2c") if is_sf_hit else Color("#ffbc59"), 2.65 if is_sf_hit else 1.8, 0.55, 2.8, Vector3.UP, true)

func _sync_harrier_reentry(node: Node3D, unit: Dictionary) -> void:
	var plume := node.get_node_or_null("ReentryPlume") as Node3D
	var dive := smoothstep(3.4, 30.0, float(unit.flight_height))
	node.rotation.z = -0.72 * dive
	if not plume and dive > 0.0:
		plume = Node3D.new()
		plume.name = "ReentryPlume"
		plume.position = Vector3(-1.5, 0.65, 0.0)
		node.add_child(plume)
		var exhaust := Models.mat("harrier_reentry", Color("#fd9d48"), Color("#ff8734"), 1.8, 0.0, 0.55, 0.55)
		var core := Models.mat("harrier_reentry_core", Color("#effbff"), Color("#79d8ff"), 2.4)
		for side in [-1.0, 1.0]:
			var trail := Models.cone(plume, 0.28, 4.6, exhaust, Vector3(-2.3, 0.0, side * 0.59), Vector3(0.0, 0.0, PI * 0.5))
			var flame := Models.cone(plume, 0.15, 1.8, core, Vector3(-0.9, 0.0, side * 0.59), Vector3(0.0, 0.0, PI * 0.5))
			trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if plume:
		plume.visible = dive > 0.0
		plume.scale.x = maxf(0.01, dive) * (0.92 + sin(anim_time * 34.0) * 0.08)

func _render_harrier_impact(unit: Dictionary, point: Vector2) -> void:
	if _skip_transient_fx() or not _effect_near_view(point) or not SimEngine.can_see_position(_viewing_player, point):
		return
	var ground := Vector3(point.x, SimEngine.get_elevation_at(point), point.y)
	var source := Vector3(unit.pos.x, unit.flight_height + 0.45, unit.pos.y)
	_spawn_weapon_streak(source, ground, Color("#ffdd99"), 0.22, 0.18)
	_spawn_burst(ground + Vector3.UP * 0.55, Color("#ffb25b"), 1.3, 0.32, 2.45, Vector3.UP, true)
	_spawn_scorch(ground, 2.4)
	if active_fx.size() < MAX_ACTIVE_FX:
		var tint := Color(1.0, 0.68, 0.32, 0.8)
		var radius := SimEngine.CoopMission.CoopCommanders.HARRIER_IMPACT_RADIUS
		var wave := Models.ring(fx_root, radius - 0.42, radius, _fx_mat(tint), ground + Vector3.UP * 0.13)
		wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		active_fx.append({"node": wave, "mat": wave.material_override, "ttl": 0.36, "max": 0.36,
			"kind": "burst", "col": tint, "grow": 1.0, "drift": Vector3.ZERO})

func _on_visual_ability(unit: Dictionary, ability: String, p: Vector2) -> void:
	if ability.begins_with("vaelis_"):
		_render_vaelis_ability(unit, ability, p)
		return
	if ability == "harrier_strike_impact":
		_render_harrier_impact(unit, p)
		return
	if ability in ["emplace", "mobilize", "mobile_mode"]:
		if unit.has("howitzer_transition"):
			return
		var emplacing := ability == "emplace"
		_howitzer_transforms[int(unit.tag)] = {
			"emplacing": emplacing,
			"start": anim_time,
			"duration": 1.32 if emplacing else 1.12,
			"steam_done": false,
			"slam_done": false,
		}
		return
	if ability == "vault_drill_beam":
		if not _skip_transient_fx() and _effect_near_view(p) and SimEngine.can_see_position(_viewing_player, p):
			var origin := Vector3(unit.pos.x, SimEngine.get_elevation_at(unit.pos) + 2.7, unit.pos.y)
			var impact := Vector3(p.x, SimEngine.get_elevation_at(p) + 1.0, p.y)
			_spawn_weapon_streak(origin, impact, Color("#6af1fc"), 0.66, 0.57)
		return
	if ability == "sanctuary_purification":
		if not _skip_transient_fx() and _effect_near_view(p) and SimEngine.can_see_position(_viewing_player, p):
			var origin := Vector3(unit.pos.x, unit.flight_height, unit.pos.y)
			var impact := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.4, p.y)
			_spawn_weapon_streak(origin, impact, Color("#ffe1a2"), 2.0, 0.85)
			_spawn_burst(impact, Color("#ffb553"), 4.0, 0.65, 3.0, Vector3.UP, true)
		return
	if ability == "sentry_missile_impact":
		if not _skip_transient_fx() and _effect_near_view(p) and SimEngine.can_see_position(_viewing_player, p):
			_spawn_burst(_sentry_impact_point(unit), Color("#ffdbaa"), 0.52, 0.15, 2.15)
		return
	if ability in ["mutation_nuclear_impact", "mutation_death_impact"]:
		if _skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_position(_viewing_player, p):
			return
		var nuclear := ability == "mutation_nuclear_impact"
		var center := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.5, p.y)
		_spawn_burst(center, Color("#ffe8a3"), 9.0 if nuclear else 4.0, 0.7 if nuclear else 0.4, 3.2, Vector3.UP, true)
		_spawn_scorch(center - Vector3.UP * 0.5, 7.0 if nuclear else 3.0)
		return
	if ability in ["systems_jammer", "systems_jammer_impact", "armor_breaker", "armor_breaker_impact", "deploy_bastion_turret", "sentinel_impact",
			"dreadnought_jump", "dreadnought_arrival", "dreadnought_beam", "dreadnought_beam_hit"]:
		_render_meridian_capital_ability(unit, ability, p)
		return
	if ability in ["revelation", "seed_stasis_ward", "stasis_ward_detonate"]:
		if _skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_position(_viewing_player, p):
			return
		var origin := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.45, p.y)
		if ability == "revelation":
			_spawn_burst(origin, Color("#a4f6d3"), 2.45, 0.50, 3.1, Vector3.UP, true)
		elif ability == "stasis_ward_detonate":
			_spawn_burst(origin, Color("#b7eaff"), 1.65, 0.55, 2.5, Vector3.UP, true)
		elif SimEngine.can_see_unit(_viewing_player, unit):
			_spawn_burst(origin, Color("#94e6d5"), 0.45, 0.36, 2.0, Vector3.UP)
		return
	if LadderRules.VEHICLE_MODES.has(ability) or ability in ["sky_defender_mode", "sky_fighter_mode", "harrier_cloak", "vortex_lock", "mine_lock", "rampart_boost"]:
		if not SimEngine.can_see_unit(_viewing_player, unit) or not _effect_near_view(unit.pos):
			return
		if LadderRules.VEHICLE_MODES.has(ability) or ability.begins_with("sky_"):
			_play_robotics_clip(unit.tag, "morph")
		else:
			_play_robotics_clip(unit.tag, "cast")
		if ability == "rampart_boost" and not _skip_transient_fx():
			var center := Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 0.4, unit.pos.y)
			var rear := Vector2.from_angle(float(unit.facing)) * -2.2
			_spawn_burst(center + Vector3(rear.x, 0.0, rear.y), Color("#82dbff"), 0.7, 0.33, 2.4, Vector3(rear.x, 0.0, rear.y), true)
		return
	if ability in ["agent_cloak", "agent_snipe", "agent_snipe_hit", "agent_emp", "agent_emp_impact", "agent_strike", "agent_strike_impact"]:
		var can_see_agent := SimEngine.can_see_unit(_viewing_player, unit)
		if can_see_agent and ability in ["agent_cloak", "agent_snipe", "agent_emp", "agent_strike"]:
			_play_robotics_clip(unit.tag, "cast")
		if _skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_position(_viewing_player, p):
			return
		var center := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.5, p.y)
		match ability:
			"agent_snipe_hit":
				if can_see_agent:
					_play_robotics_clip(unit.tag, "attack")
					_spawn_weapon_streak(_shade_muzzle(unit), center, Color("#ffe2a0"), 0.18, 0.18)
				_spawn_burst(center, Color("#f4bd64"), 0.55, 0.22, 2.3)
			"agent_emp":
				if can_see_agent:
					_spawn_attack_projectile(_shade_muzzle(unit), center, Color("#81dfff"), 0.24, "direct", 0.0,
						unit.pos.distance_to(p) / LadderRules.AGENT_EMP_PROJECTILE_SPEED)
			"agent_emp_impact":
				_spawn_burst(center, Color("#85e2ff"), 2.5, 0.48, 2.5, Vector3.UP, true)
			"agent_strike_impact":
				_spawn_burst(center, Color("#ffe8a3"), 7.5, 0.68, 3.4, Vector3.UP, true)
				_spawn_burst(center, Color("#df601a"), 4.5, 1.0, 3.0, Vector3.UP)
				_spawn_scorch(center - Vector3.UP * 0.5, 8.0)
		return
	if ability == "pursuit_fighter_launch":
		if SimEngine.can_see_unit(_viewing_player, unit):
			_play_robotics_clip(unit.tag, "attack")
		return
	if ability == "rift_nova_cast":
		if SimEngine.can_see_unit(_viewing_player, unit):
			_play_robotics_clip(unit.tag, "cast")
		return
	if ability in ["mirage_transfer", "mirage_arrival"]:
		if _skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_unit(_viewing_player, unit):
			return
		if ability == "mirage_transfer":
			_play_robotics_clip(unit.tag, "cast")
		var center := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.75, p.y)
		_spawn_burst(center, Color("#91ecff"), 0.8, 0.35, 2.25, Vector3.UP, true)
		return
	if ability == "borer_temple_impact":
		if not _skip_transient_fx() and _effect_near_view(p):
			_spawn_burst(_temple_projectile_contact(p), BORER_IMPACT_COLOR, 1.5, 0.38, 2.35, Vector3.UP, true)
		return
	if ability in ["vault_borer_emerge", "vault_borer_blast_cast"]:
		_render_vault_borer_ability(unit, ability, p)
		return
	if ability in ["canticle_storm", "scribe_feedback"]:
		if SimEngine.can_see_unit(_viewing_player, unit):
			_play_robotics_clip(unit.tag, "cast")
		if not _skip_transient_fx() and _effect_near_view(p) and SimEngine.can_see_position(_viewing_player, p):
			var center := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.65, p.y)
			_spawn_burst(center, Color("#a1c7ff"), 0.75, 0.29, 2.05, Vector3.UP, true)
		return
	if ability in ["shadow_stride", "archon_warp", "archon_ready"]:
		if not SimEngine.can_see_unit(_viewing_player, unit):
			return
		if ability == "shadow_stride":
			_play_robotics_clip(unit.tag, "cast")
		if not _skip_transient_fx() and _effect_near_view(p):
			var center := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.75, p.y)
			var tint := Color("#d5bdff") if ability == "shadow_stride" else Color("#c5e8ff")
			_spawn_burst(center, tint, 0.72 if ability == "shadow_stride" else 1.5, 0.42, 2.25, Vector3.UP, true)
		return
	if ability in ["caustic_barrage", "caustic_impact"]:
		if _skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_position(_viewing_player, p):
			return
		var point := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.25, p.y)
		var tint := Color("#e6ae51")
		if ability == "caustic_impact":
			_spawn_burst(point, tint, SimEngine.caustic_barrage_radius(), 0.48, 2.8, Vector3.UP, true)
		elif SimEngine.can_see_unit(_viewing_player, unit):
			_play_robotics_clip(unit.tag, "cast")
			var start := Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 2.65, unit.pos.y)
			var model := unit_nodes.get(unit.tag) as Node3D
			var origin := model.find_child("BileOrigin", true, false) as Node3D if model else null
			if origin:
				start = origin.global_position
			_spawn_attack_projectile(start, point, tint, 0.39, "lob", 0.0, 2.5)
		return
	if ability in ["caustic_spray", "caustic_spray_pulse"]:
		if _skip_transient_fx() or not SimEngine.can_see_unit(_viewing_player, unit) or not SimEngine.can_see_position(_viewing_player, p):
			return
		var start := Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 0.7, unit.pos.y)
		if ability == "caustic_spray":
			_play_robotics_clip(unit.tag, "cast")
		var model := unit_nodes.get(unit.tag) as Node3D
		var nozzle := model.find_child("Muzzle", true, false) as Node3D if model else null
		if nozzle:
			start = nozzle.global_position
		var target := Vector3(p.x, SimEngine.get_elevation_at(p) + 1.2, p.y)
		_spawn_weapon_streak(start, target, Color("#c4e677"), 0.35, 0.42)
		_spawn_burst(target, Color("#c4e677"), 0.7, 0.30, 1.5)
		return
	if ability in ["fungal_grasp", "fungal_impact", "microbial_shroud"]:
		if _skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_position(_viewing_player, p):
			return
		var target := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.3, p.y)
		var tint := Color("#a4da74")
		if ability == "fungal_grasp":
			if SimEngine.can_see_unit(_viewing_player, unit):
				_play_robotics_clip(unit.tag, "cast")
				var start := Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 1.5, unit.pos.y)
				var flight: float = maxf(SimEngine.TICK_DT, unit.pos.distance_to(p) / LadderRules.FUNGAL_GRASP_PROJECTILE_SPEED)
				_spawn_attack_projectile(start, target, tint, flight, "lob", 0.0, 1.8)
		else:
			var radius := LadderRules.FUNGAL_GRASP_RADIUS if ability == "fungal_impact" else LadderRules.MICROBIAL_SHROUD_RADIUS
			_spawn_burst(target, tint, radius, 0.55, 2.1, Vector3.UP, true)
		return
	if ability in ["launch_locusts", "locust_swoop", "brood_worm_open"]:
		if not SimEngine.can_see_position(_viewing_player, p) or _skip_transient_fx() or not _effect_near_view(p):
			return
		_play_robotics_clip(unit.tag, "swoop" if ability == "locust_swoop" else "cast")
		var origin := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.5, p.y)
		_spawn_burst(origin, Color("#b9c66b"), 1.2, 0.45, 1.8, Vector3.UP)
		return
	if ability in ["siphon_structure", "wyrm_grasp", "blinding_cloud", "parasitic_cloud"]:
		if (_skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_unit(_viewing_player, unit)
				or not SimEngine.can_see_position(_viewing_player, p)):
			return
		_play_robotics_clip(unit.tag, "cast")
		var start := Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 0.9, unit.pos.y)
		var endpoint := Vector3(p.x, SimEngine.get_elevation_at(p) + 1.2, p.y)
		_spawn_weapon_streak(start, endpoint, Color("#b5d47e"), 0.14, 0.33)
		_spawn_burst(endpoint, Color("#b5d47e"), 1.2, 0.38, 1.8, Vector3.UP)
		return
	if ability in ["gravity_lift", "prism_alignment"]:
		if _skip_transient_fx() or not SimEngine.can_see_unit(_viewing_player, unit) or not _effect_near_view(p):
			return
		_play_robotics_clip(unit.tag, "cast")
		var position := Vector3(p.x, SimEngine.get_elevation_at(p) + 1.0, p.y)
		if ability == "gravity_lift":
			var origin := Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 0.8, unit.pos.y)
			_spawn_weapon_streak(origin, position, Color("#d3b6f6"), 0.22, 0.45)
		else:
			position.y = SimEngine.unit_visual_elevation(unit) + 0.8
		_spawn_burst(position, Color("#d9f0ff"), 1.25, 0.5, 2.0, Vector3.UP, true)
		return
	if ability == "rift_nova_blast":
		if _skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_position(_viewing_player, p):
			return
		var center := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.5, p.y)
		_spawn_burst(center, Color("#f5b4ff"), SimEngine.rift_nova_radius() * 0.45, 0.35, 2.3, Vector3.UP, true)
		return
	if ability in ["transit_start", "transit_ready", "transit_mode_ready", "energy_recharge"]:
		if _skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_unit(_viewing_player, unit):
			return
		var center := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.8, p.y)
		var radius := 1.8 if ability == "transit_mode_ready" else 0.7
		var tint := Color("#93ffcf") if ability == "energy_recharge" else Color("#d2baff")
		_spawn_burst(center, tint, radius, 0.33, 2.0, Vector3.UP, true)
		return
	if ability in ["ridge_charge", "ridge_charge_impact"]:
		if _skip_transient_fx() or not _effect_near_view(p) or not SimEngine.can_see_position(_viewing_player, p):
			return
		var ground := Vector3(p.x, SimEngine.get_elevation_at(p), p.y)
		if ability == "ridge_charge":
			_play_scout_animation(unit.tag, "throw")
			var start := Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 1.0, unit.pos.y)
			_spawn_attack_projectile(start, ground + Vector3.UP * 0.15, Color("#ffc278"), 0.13, "lob", 0.0, 0.34)
		else:
			_spawn_burst(ground + Vector3.UP * 0.24, Color("#ffbe75"), 0.9, 0.3, 2.6, Vector3.ZERO, true)
			_spawn_burst(ground + Vector3.UP * 0.55, Color(0.34, 0.28, 0.21, 0.6), 1.0, 0.7, 1.3, Vector3.UP)
		return
	if ability in ["firebomb_impact", "uprising_impact"]:
		_render_firebomb_impact(unit, p)
		return
	if ability != "detonate_sporeburst" or _skip_transient_fx() or not _effect_near_view(p):
		return
	if unit.owner != _viewing_player and not SimEngine.can_see_position(_viewing_player, p):
		return
	var center := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.48, p.y)
	_spawn_burst(center, Color(0.75, 1.0, 0.22, 0.88), 0.88, 0.2, 2.5, Vector3.ZERO, true)
	_spawn_burst(center, Color(0.22, 0.52, 0.05, 0.66), 0.9, 0.58, 1.8, Vector3(0, 0.6, 0))
	for i in range(8):
		var heading := float(i) * TAU / 8.0 + float(unit.tag)
		_spawn_burst(center, Color(0.38, 0.85, 0.08, 0.85), 0.19, 0.43, 0.28,
			Vector3(cos(heading) * 4.5, 0.9 + float(i % 3) * 0.85, sin(heading) * 4.5))
	_spawn_scorch(center - Vector3.UP * 0.48, 1.25)

func _play_scout_animation(tag: int, clip: String) -> void:
	var node: Node3D = unit_nodes.get(tag)
	if node and node.has_meta("scout_animation"):
		var player: AnimationPlayer = node.get_meta("scout_animation")
		player.stop()
		player.play(clip, 0.04)

func _play_robotics_clip(tag: int, clip: String) -> void:
	var node: Node3D = unit_nodes.get(tag)
	if node and node.has_meta("robotics_animation"):
		var player: AnimationPlayer = node.get_meta("robotics_animation")
		if player.has_animation(clip) and (not player.is_playing() or player.current_animation != clip):
			player.stop()
			player.play(clip, 0.04)

func _build_firebomb_node() -> Node3D:
	if _firebomb_bottle_mesh == null:
		_firebomb_bottle_mesh = CylinderMesh.new()
		_firebomb_bottle_mesh.top_radius = 0.085
		_firebomb_bottle_mesh.bottom_radius = 0.115
		_firebomb_bottle_mesh.height = 0.36
		_firebomb_bottle_mesh.radial_segments = 8
		_firebomb_flame_mesh = SphereMesh.new()
		_firebomb_flame_mesh.radius = 0.13
		_firebomb_flame_mesh.height = 0.28
		_firebomb_flame_mesh.radial_segments = 8
		_firebomb_flame_mesh.rings = 4
	var root := Node3D.new()
	root.name = "FirebombProjectile"
	var glass := MeshInstance3D.new()
	glass.mesh = _firebomb_bottle_mesh
	glass.material_override = Models.mat("firebomb_glass", Color("#8a5828"), Color("#d97706"), 0.55)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glass)
	var flame := MeshInstance3D.new()
	flame.mesh = _firebomb_flame_mesh
	var flame_mat := _fx_mat(Color(1.0, 0.72, 0.24, 0.95))
	flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flame.material_override = flame_mat
	flame.position = Vector3(0.0, 0.22, 0.0)
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(flame)
	return root

func _sync_flight_fx(delta: float) -> void:
	if _flight_fx_last_tick != SimEngine.tick or SimEngine.paused:
		_flight_fx_last_tick = SimEngine.tick
		_flight_fx_subtick = 0.0
	else:
		var tick_speed := SimEngine.TICK_RATE * SimEngine.sim_speed
		var frame_limit := RTSCoop.SNAPSHOT_INTERVAL * tick_speed if SimEngine.remote_replica else 1.0
		_flight_fx_subtick = minf(_flight_fx_subtick + delta * tick_speed, frame_limit)
	var render_tick := float(SimEngine.tick) + _flight_fx_subtick
	_sync_borer_projectiles(render_tick)
	_sync_firebombs(render_tick)

func _temple_projectile_contact(point: Vector2) -> Vector3:
	return Vector3(point.x, SimEngine.get_elevation_at(point) + 4.1, point.y)

func _build_borer_projectile() -> Node3D:
	var shot := Node3D.new()
	shot.name = "VaultBorerProjectile"
	var core := Models.mat("vault_borer_projectile_core", Color("#dcb4ff"), Color("#a460ff"), 1.2)
	var trail := Models.mat("vault_borer_projectile_trail", Color("#6e25d2"), Color("#8037ec"), 0.9, 0.0, 0.5, 0.68)
	Models.sph(shot, 0.82, core, Vector3.ZERO, Vector3.ONE, 12).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Models.sph(shot, 0.96, trail, Vector3(0, 0, 1.9), Vector3(0.78, 0.78, 2.9), 12).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx_root.add_child(shot)
	_borer_projectile_nodes.append(shot)
	return shot

func _sync_borer_projectiles(render_tick: float) -> void:
	if _borer_projectile_nodes.is_empty() and SimEngine.match_state.get("borer_blasts", []).is_empty():
		return
	var visible_count := 0
	var flight_ticks := float(SimEngine.CoopMission.BORER_WARNING_SECONDS * SimEngine.TICK_RATE)
	for blast in SimEngine.pending_borer_blasts():
		if not blast.get("temple_target", false):
			continue
		var origin: Vector2 = blast.source.pos
		var target: Vector2 = blast.pos
		var muzzle := origin + origin.direction_to(target) * 1.8
		var start := Vector3(muzzle.x, SimEngine.get_elevation_at(origin) + 3.3, muzzle.y)
		var end := _temple_projectile_contact(target)
		var elapsed := clampf(1.0 - (float(blast.starts) - render_tick) / flight_ticks, 0.0, 1.0)
		# Slow the approach so the incoming bolt is readable near the temple at gameplay zoom.
		var progress := elapsed * (2.0 - elapsed)
		var arc := clampf(start.distance_to(end) * 0.1, 2.0, 13.0)
		var position := start.lerp(end, progress) + Vector3.UP * (4.0 * arc * progress * (1.0 - progress))
		if not _effect_near_view(Vector2(position.x, position.z)):
			continue
		var node: Node3D = _borer_projectile_nodes[visible_count] if visible_count < _borer_projectile_nodes.size() else _build_borer_projectile()
		visible_count += 1
		var direction := (end - start + Vector3.UP * (4.0 * arc * (1.0 - 2.0 * progress))).normalized()
		var up := Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP
		node.look_at_from_position(position, position + direction, up)
		node.show()
	for index in range(visible_count, _borer_projectile_nodes.size()):
		_borer_projectile_nodes[index].hide()

func _sync_firebombs(render_tick: float) -> void:
	var flights: Array = SimEngine.firebombs
	while _firebomb_nodes.size() < flights.size():
		var node := _build_firebomb_node()
		node.hide()
		fx_root.add_child(node)
		_firebomb_nodes.append(node)
	for idx in _firebomb_nodes.size():
		var node: Node3D = _firebomb_nodes[idx]
		if idx >= flights.size():
			node.hide()
			continue
		var shot: Dictionary = flights[idx]
		var point: Vector2 = shot.aim_pos
		var target: Dictionary = SimEngine.units.get(shot.target, {})
		if not target.is_empty() and target.hp > 0.0 and target.pos.distance_to(point) <= 2.2 + float(target.radius):
			point = target.pos
		var start: Vector3 = shot.origin
		var finish := Vector3(point.x, SimEngine.get_elevation_at(point) + 0.25, point.y)
		var total_ticks := maxf(1.0, float(int(shot.impact) - int(shot.launched_at)))
		var elapsed := render_tick - float(shot.launched_at)
		var progress := clampf(elapsed / total_ticks, 0.0, 1.0)
		var arc := clampf(start.distance_to(finish) * 0.24, 1.15, 3.2)
		var position := start.lerp(finish, progress) + Vector3.UP * (arc * 4.0 * progress * (1.0 - progress))
		var ground := Vector2(position.x, position.z)
		if not _effect_near_view(ground) or not SimEngine.can_see_position(_viewing_player, ground):
			node.hide()
			continue
		node.position = position
		node.rotation = Vector3(progress * TAU * 1.8, -start.direction_to(finish).signed_angle_to(Vector3.FORWARD, Vector3.UP), 0.35)
		node.show()

func _render_firebomb_impact(unit: Dictionary, point: Vector2) -> void:
	if _skip_transient_fx() or not _effect_near_view(point) or not SimEngine.can_see_position(_viewing_player, point):
		return
	var ground := Vector3(point.x, SimEngine.get_elevation_at(point), point.y)
	var center := ground + Vector3.UP * 0.36
	_spawn_burst(center, Color(1.0, 0.64, 0.18, 0.94), 0.85, 0.26, 2.35, Vector3.ZERO, true)
	_spawn_burst(center + Vector3.UP * 0.2, Color(0.28, 0.23, 0.20, 0.62), 0.78, 0.68, 1.9, Vector3(0, 1.35, 0))
	_spawn_scorch(ground, 1.45)
	for index in 4:
		var angle := float(index) * TAU / 4.0 + float(unit.get("tag", 0))
		var scatter := Vector3(cos(angle) * 2.6, 0.35 + float(index % 2) * 0.35, sin(angle) * 2.6)
		_spawn_burst(center, Color(1.0, 0.42, 0.10, 0.82), 0.20, 0.38, 0.4, scatter, true)
	if active_fx.size() < MAX_ACTIVE_FX:
		var wave := Models.ring(fx_root, 0.55, 0.68, _fx_mat(Color(1.0, 0.68, 0.28, 0.75)), ground + Vector3.UP * 0.10)
		wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		active_fx.append({"node": wave, "mat": wave.material_override, "ttl": 0.26, "max": 0.26,
			"kind": "burst", "col": Color(1.0, 0.68, 0.28, 0.75), "grow": 3.1, "drift": Vector3.ZERO})

func _on_unit_destroyed(dead: Dictionary) -> void:
	var p: Vector2 = dead["pos"]
	if dead.unit_type in ["phase_barrier", "sporeburst"] or not _effect_near_view(p) or not SimEngine.can_see_unit(_viewing_player, dead):
		return
	var ground := SimEngine.get_elevation_at(p)
	var height := SimEngine.unit_visual_elevation(dead)
	var airborne := height > ground + 0.05
	var base := Vector3(p.x, height, p.y)
	var rad := float(dead["radius"])
	var col := Color(1.0, 0.7, 0.3, 0.9)
	match str(dead.get("faction", "humans")):
		"monsters": col = Color(0.65, 0.92, 0.2, 0.9)
		"aliens": col = Color(0.5, 0.9, 1.0, 0.9)
		"neutral": col = Color(0.78, 0.7, 0.62, 0.8)
	if not _skip_transient_fx():
		if airborne and dead.unit_type not in ["point_defense_drone", "farsight_wisp", "rift_nova"] and _spawn_ship_crash(dead, base, ground, rad, col):
			return
		_keep_robotics_death_animation(dead.tag)
		_spawn_burst(base + Vector3(0, rad * 0.8, 0), col, rad * (1.2 if dead["is_structure"] else 0.9), 0.55, 2.8)
		if dead["is_structure"]:
			_spawn_burst(base + Vector3(rad * 0.3, rad * 1.2, 0), Color(1.0, 0.85, 0.5, 0.8), rad * 0.8, 0.8, 2.2)
			_spawn_burst(base + Vector3(0, rad * 1.55, 0), DESTRUCTION_SMOKE, rad * 0.6, 1.2, 2.7)
	if dead["unit_type"] != "shale_barrier" and not airborne:
		_spawn_scorch(base, rad * (1.1 if dead["is_structure"] else 0.8))

func _ensure_ship_wreck_materials() -> void:
	if _wreck_char_dark != null:
		return
	_wreck_char_dark = StandardMaterial3D.new()
	_wreck_char_dark.albedo_color = Color("#1d2024")
	_wreck_char_dark.metallic = 0.18
	_wreck_char_dark.roughness = 0.88

	_wreck_char_ash = StandardMaterial3D.new()
	_wreck_char_ash.albedo_color = Color("#32373d")
	_wreck_char_ash.metallic = 0.22
	_wreck_char_ash.roughness = 0.80

	_wreck_ember_breach = StandardMaterial3D.new()
	_wreck_ember_breach.albedo_color = Color("#261510")
	_wreck_ember_breach.roughness = 0.82
	_wreck_ember_breach.emission_enabled = true
	_wreck_ember_breach.emission = Color("#c2410c")
	_wreck_ember_breach.emission_energy_multiplier = 0.34

	_wreck_bio_char = StandardMaterial3D.new()
	_wreck_bio_char.albedo_color = Color("#1c2017")
	_wreck_bio_char.roughness = 0.90

	_wreck_bio_ichor = StandardMaterial3D.new()
	_wreck_bio_ichor.albedo_color = Color("#2c3e12")
	_wreck_bio_ichor.roughness = 0.75
	_wreck_bio_ichor.emission_enabled = true
	_wreck_bio_ichor.emission = Color("#65a30d")
	_wreck_bio_ichor.emission_energy_multiplier = 0.35

	_wreck_fire_mesh = SphereMesh.new()
	_wreck_fire_mesh.radius = 1.0
	_wreck_fire_mesh.height = 2.0
	_wreck_fire_mesh.radial_segments = 10
	_wreck_fire_mesh.rings = 5

	_wreck_fire_outer_mat = _fx_mat(Color(1.0, 0.44, 0.06, 0.88))
	_wreck_fire_core_mat = _fx_mat(Color(1.0, 0.84, 0.24, 0.94))
	_wreck_bio_fire_mat = _fx_mat(Color(0.58, 0.94, 0.14, 0.86))
	_wreck_smoke_mat = _fx_mat(Color(0.19, 0.18, 0.18, 0.72))

func _prepare_crashed_ship_hull(wreck_model: Node3D, is_bio: bool, seed_val: int) -> void:
	_ensure_ship_wreck_materials()
	# 1. Stop any idle/hover/death AnimationPlayer so the dying ship never keeps hovering upright
	for ap_node in wreck_model.find_children("*", "AnimationPlayer", true, false):
		var ap := ap_node as AnimationPlayer
		if ap:
			ap.stop()
	# 2. Cut engine plumes, shields, selection rings, and active thrusters; char all hull surfaces dark
	for overlay_name in ["SelectionRing", "ShieldBubble", "TransitRing", "ReentryPlume", "PowerMast", "FlightThrusters"]:
		var ov := wreck_model.find_child(overlay_name, true, false) as Node3D
		if ov:
			ov.hide()
	var part_idx := 0
	for mi_node in wreck_model.find_children("*", "MeshInstance3D", true, false):
		var mi := mi_node as MeshInstance3D
		if mi == null:
			continue
		var n := mi.name.to_lower()
		var pn := mi.get_parent().name.to_lower() if mi.get_parent() != null else ""
		if ("plume" in n or "plume" in pn or "thruster" in n or "reentry" in n
				or "selectionring" in n or "shieldbubble" in n or "transitring" in n
				or "halo" in n or "portal" in n):
			mi.hide()
			continue
		var bucket := posmod(part_idx + seed_val, 7)
		part_idx += 1
		var span := mi.mesh.get_aabb().size.length() if mi.mesh != null else 1.0
		if is_bio:
			mi.material_override = _wreck_bio_ichor if (bucket == 0 and span < 1.8) else _wreck_bio_char
		else:
			if bucket == 0 and span < 1.7:
				mi.material_override = _wreck_ember_breach
			elif bucket <= 2:
				mi.material_override = _wreck_char_ash
			else:
				mi.material_override = _wreck_char_dark
	# 3. Buckle wings, sponsons, and turret assemblies askew so the hull looks structurally broken
	var sub_idx := 0
	for child in wreck_model.find_children("*", "Node3D", true, false):
		var cn := child as Node3D
		if cn == null or cn is MeshInstance3D:
			continue
		var cname := cn.name.to_lower()
		if ("wing" in cname or "hammerhead" in cname or "outrigger" in cname
				or "battery" in cname or "turret" in cname or "shard" in cname):
			var sgn := -1.0 if posmod(sub_idx + seed_val, 2) == 0 else 1.0
			cn.rotation_degrees += Vector3(sgn * 17.0, sgn * -10.0, -13.0)
			sub_idx += 1

func _spawn_ship_crash(dead: Dictionary, base: Vector3, start_ground: float, rad: float, burst_col: Color) -> bool:
	if active_fx.size() >= MAX_ACTIVE_FX:
		return false
	var tag := int(dead.get("tag", 0))
	var utype := str(dead.get("unit_type", ""))
	var is_bio := str(dead.get("faction", "humans")) == "monsters"
	var is_capital := rad >= 2.6 or utype in ["dreadnought", "flagship_starfall", "crownspire", "fleet_carrier", "horizon_lancer"]
	var facing_rad := float(dead.get("facing", 0.0))

	# Mid-air fatal hull breach explosion + flak smoke at the exact kill altitude
	var air_blast_r := clampf(rad * 0.55, 0.55, 1.45)
	_spawn_burst(base + Vector3(0.0, 0.35, 0.0), Color(1.0, 0.62, 0.18, 0.94) if not is_bio else burst_col, air_blast_r, 0.38, 2.2, Vector3.ZERO, not is_bio)
	_spawn_burst(base + Vector3(0.0, 0.55, 0.0), Color(0.14, 0.13, 0.12, 0.72), air_blast_r * 0.85, 0.75, 2.1, Vector3(0.0, 1.35, 0.0))

	if active_fx.size() >= MAX_ACTIVE_FX:
		return false

	var crash_root := Node3D.new()
	crash_root.name = "ShipCrash_%d" % tag
	var wreck_pivot := Node3D.new()
	wreck_pivot.name = "WreckPivot"
	crash_root.add_child(wreck_pivot)

	var existing := unit_nodes.get(tag) as Node3D
	var wreck_model: Node3D = null
	if existing != null and existing.visible and not existing.has_meta("mesh_batch"):
		unit_nodes.erase(tag)
		_last_pos.erase(tag)
		_howitzer_transforms.erase(tag)
		_vaelis_motions.erase(tag)
		_borer_motions.erase(tag)
		existing.reparent(wreck_pivot, false)
		existing.position = Vector3.ZERO
		existing.rotation = Vector3.ZERO
		wreck_model = existing
	else:
		var m_owner := int(dead.get("disguise_owner", dead.get("owner", 1)))
		wreck_model = Models.build(SimEngine.unit_model_type(dead), m_owner)
		var m_scale := 1.0 if bool(dead.get("is_structure", false)) else SimEngine.mobile_unit_scale
		wreck_model.scale = Vector3.ONE * m_scale
		wreck_pivot.add_child(wreck_model)

	# Rest StarfallHull lower to its origin so its central spine & hammerhead bow hug the crash crater
	var sf_hull := wreck_model.find_child("StarfallHull", true, false) as Node3D
	if sf_hull:
		sf_hull.position.y = 0.34

	_prepare_crashed_ship_hull(wreck_model, is_bio, tag)

	# Compute unrotated central belly clearance so the fuselage slams directly onto the terrain
	# (never floating high on a wingtip and never burying a fighter hull underground)
	var roll_sign := -1.0 if posmod(tag, 2) == 0 else 1.0
	var settle_pitch := deg_to_rad(8.5 if is_capital else 13.0)
	var settle_bank := deg_to_rad(20.0 if is_capital else 25.0)
	var min_belly_y := INF
	var max_belly_y := -INF
	for child in wreck_model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or not mi.visible or mi.mesh == null:
			continue
		var xf := mi.transform
		var p_node := mi.get_parent() as Node3D
		var vis := true
		while p_node != null and p_node != wreck_pivot:
			vis = vis and p_node.visible
			xf = p_node.transform * xf
			p_node = p_node.get_parent() as Node3D
		if not vis:
			continue
		var part_aabb := xf * mi.get_aabb()
		min_belly_y = minf(min_belly_y, part_aabb.position.y)
		max_belly_y = maxf(max_belly_y, part_aabb.end.y)
	if not is_finite(min_belly_y):
		min_belly_y = -0.25
		max_belly_y = 0.75
	var hull_h := maxf(0.5, max_belly_y - min_belly_y)
	var rest_offset_y := clampf(-min_belly_y - (0.08 if is_capital else -0.04), 0.06, 0.44)

	# Attach lightweight persistent breach flames & smoke plumes inside crash_root (0 extra active_fx slots!)
	var fire_rig := Node3D.new()
	fire_rig.name = "WreckFires"
	crash_root.add_child(fire_rig)
	var fire_nodes: Array[MeshInstance3D] = []
	var smoke_nodes: Array[MeshInstance3D] = []
	var breach_spots := 2 if is_capital else 1
	for b_i in range(breach_spots):
		var outer_f := MeshInstance3D.new()
		outer_f.mesh = _wreck_fire_mesh
		outer_f.material_override = _wreck_bio_fire_mat if is_bio else _wreck_fire_outer_mat
		outer_f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fire_rig.add_child(outer_f)
		fire_nodes.append(outer_f)
		if not is_bio:
			var core_f := MeshInstance3D.new()
			core_f.mesh = _wreck_fire_mesh
			core_f.material_override = _wreck_fire_core_mat
			core_f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			fire_rig.add_child(core_f)
			fire_nodes.append(core_f)
	for s_i in range(3 if is_capital else 2):
		var smk := MeshInstance3D.new()
		smk.mesh = _wreck_fire_mesh
		smk.material_override = _wreck_smoke_mat
		smk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fire_rig.add_child(smk)
		smoke_nodes.append(smk)

	# Blow 2-4 spinning charred hull fragments off into the air at breach moment
	if not is_bio:
		var frag_count := 4 if is_capital else 2
		for f_i in range(frag_count):
			if active_fx.size() + 1 >= MAX_ACTIVE_FX:
				break
			var fang := facing_rad + float(f_i) * (TAU / float(frag_count)) + 0.65
			var frag := MeshInstance3D.new()
			var fbox := BoxMesh.new()
			var fs := clampf(rad * 0.18, 0.20, 0.62)
			fbox.size = Vector3(fs * 1.4, fs * 0.26, fs * 0.82)
			frag.mesh = fbox
			frag.material_override = _wreck_char_dark if (f_i % 2 == 0) else _wreck_char_ash
			frag.position = base + Vector3(cos(fang) * rad * 0.4, 0.3, sin(fang) * rad * 0.4)
			frag.rotation = Vector3(float(f_i) * 0.7, -fang, 0.4)
			fx_root.add_child(frag)
			var f_ttl := 0.78
			active_fx.append({
				"node": frag, "kind": "tumble", "ttl": f_ttl * (0.55 if SimEngine.paused else 1.0), "max": f_ttl,
				"col": Color.WHITE, "origin": frag.position,
				"drift": Vector3(cos(fang) * (3.2 + rad * 0.65), -maxf(1.2, (base.y - start_ground) * 0.65), sin(fang) * (3.2 + rad * 0.65)),
			})

	var start_xz := Vector2(base.x, base.z)
	var fwd_2d := Vector2.from_angle(facing_rad)
	var side_2d := Vector2(-fwd_2d.y, fwd_2d.x)
	var fall_h := maxf(1.6, base.y - start_ground)
	var fwd_travel := clampf(fall_h * (0.52 if is_capital else 0.78), 2.4, 7.2)
	var side_drift := clampf(rad * 0.60, 1.0, 2.4) * roll_sign
	var map_min := Vector2(3.0, 3.0)
	var map_max := Vector2(maxf(6.0, float(SimEngine.map_width) - 3.0), maxf(6.0, float(SimEngine.map_height) - 3.0))
	var impact_xz := (start_xz + fwd_2d * fwd_travel + side_2d * side_drift).clamp(map_min, map_max)
	var impact_ground_y := SimEngine.get_elevation_at(impact_xz)
	var skid_dist := 2.1 if is_capital else 1.2
	var skid_xz := (impact_xz + fwd_2d * skid_dist + side_2d * (0.35 * roll_sign)).clamp(map_min, map_max)
	var skid_ground_y := SimEngine.get_elevation_at(skid_xz)

	var fall_dur := clampf(0.54 + sqrt(fall_h) * 0.14 + (0.26 if is_capital else 0.0), 0.64, 1.25)
	var wreck_dur := 3.40 if is_capital else (1.35 if is_bio else 2.65)
	var total_dur := fall_dur + wreck_dur

	crash_root.position = base
	crash_root.rotation.y = -facing_rad
	fx_root.add_child(crash_root)

	var start_ttl := total_dur * (0.48 if SimEngine.paused else 1.0)
	var fx_entry := {
		"node": crash_root,
		"pivot": wreck_pivot,
		"fire_rig": fire_rig,
		"fire_nodes": fire_nodes,
		"smoke_nodes": smoke_nodes,
		"kind": "ship_crash",
		"ttl": start_ttl,
		"max": total_dur,
		"col": burst_col,
		"is_bio": is_bio,
		"is_capital": is_capital,
		"rad": rad,
		"hull_h": hull_h,
		"roll_sign": roll_sign,
		"settle_pitch": settle_pitch,
		"settle_bank": settle_bank,
		"rest_offset_y": rest_offset_y,
		"start_yaw": -facing_rad,
		"start_pos": base,
		"start_xz": start_xz,
		"impact_xz": impact_xz,
		"impact_y": impact_ground_y,
		"skid_xz": skid_xz,
		"skid_y": skid_ground_y,
		"fall_dur": fall_dur,
		"wreck_dur": wreck_dur,
		"crashed": false,
		"mid_blast_done": false,
		"next_smoke": 0.04,
		"next_wreck_smoke": 0.12,
	}
	active_fx.append(fx_entry)
	_update_ship_crash(fx_entry, 1.0 - start_ttl / total_dur)
	return true

func _update_ship_crash(fx: Dictionary, t: float) -> void:
	var crash_root := fx.get("node") as Node3D
	var pivot := fx.get("pivot") as Node3D
	if crash_root == null or pivot == null or not is_instance_valid(crash_root):
		return
	var total_dur := float(fx["max"])
	var elapsed := clampf(t * total_dur, 0.0, total_dur)
	var fall_dur := float(fx["fall_dur"])
	var wreck_dur := maxf(0.1, float(fx["wreck_dur"]))
	var rad := float(fx["rad"])
	var is_capital := bool(fx["is_capital"])
	var is_bio := bool(fx["is_bio"])
	var roll_sign := float(fx["roll_sign"])
	var start_yaw := float(fx["start_yaw"])
	var start_pos: Vector3 = fx["start_pos"]
	var start_xz: Vector2 = fx["start_xz"]
	var impact_xz: Vector2 = fx["impact_xz"]
	var impact_y := float(fx["impact_y"])
	var skid_xz: Vector2 = fx["skid_xz"]
	var skid_y := float(fx["skid_y"])
	var rest_offset_y := float(fx["rest_offset_y"])
	var settle_pitch := float(fx["settle_pitch"])
	var settle_bank := float(fx["settle_bank"])
	var hull_h := float(fx["hull_h"])
	var fire_rig := fx.get("fire_rig") as Node3D
	var fire_nodes: Array = fx.get("fire_nodes", [])
	var smoke_nodes: Array = fx.get("smoke_nodes", [])

	var dive_pitch := deg_to_rad(36.0 if is_capital else 50.0)
	var dive_bank := deg_to_rad(38.0 if is_capital else 96.0)
	var yaw_spin := roll_sign * (0.38 if is_capital else 1.32)

	# Keep WreckFires aligned in world-up coordinates regardless of crash_root yaw
	if fire_rig != null:
		fire_rig.rotation.y = -crash_root.rotation.y

	# Stage 1: Flaming, smoking out-of-control nosedive from flight altitude to terrain
	if elapsed < fall_dur:
		var u := clampf(elapsed / maxf(0.05, fall_dur), 0.0, 1.0)
		var xz := start_xz.lerp(impact_xz, u)
		var y := lerpf(start_pos.y, impact_y + rest_offset_y + 0.14, u * u)
		crash_root.position = Vector3(xz.x, y, xz.y)
		crash_root.rotation.y = start_yaw + yaw_spin * u
		if fire_rig != null:
			fire_rig.rotation.y = -crash_root.rotation.y
		var ease_rot := smoothstep(0.0, 0.88, u)
		pivot.rotation = Vector3(roll_sign * dive_bank * u, 0.0, -dive_pitch * ease_rot)

		var f_base := clampf(rad * 0.24, 0.22, 0.72)
		for f_idx in range(fire_nodes.size()):
			var fn := fire_nodes[f_idx] as MeshInstance3D
			if fn == null:
				continue
			var pulse := 1.0 + 0.24 * sin(elapsed * 29.0 + float(f_idx) * 2.1)
			var is_core := (not is_bio) and (f_idx % 2 == 1)
			var spot_i := f_idx if is_bio else int(f_idx / 2)
			var spot_off := Vector3(-0.35 + float(spot_i) * rad * 0.52, 0.32 + float(spot_i) * 0.18, float(spot_i) * -0.45)
			fn.position = spot_off + (Vector3(0.0, 0.06, 0.0) if is_core else Vector3.ZERO)
			var fs := f_base * (0.58 if is_core else 1.0) * pulse
			fn.scale = Vector3(fs, fs * 1.35, fs)
		for s_idx in range(smoke_nodes.size()):
			var sn := smoke_nodes[s_idx] as MeshInstance3D
			if sn == null:
				continue
			var trail_k := float(s_idx + 1)
			sn.position = Vector3(-0.4 * trail_k, 0.55 * trail_k, -0.25 * trail_k)
			var ss := f_base * (1.05 + 0.36 * trail_k)
			sn.scale = Vector3(ss, ss * 0.92, ss)

		if not SimEngine.paused:
			if is_capital and not bool(fx["mid_blast_done"]) and u >= 0.46:
				fx["mid_blast_done"] = true
				_spawn_burst(crash_root.position + Vector3(0.0, 0.6, 0.0), Color(1.0, 0.54, 0.14, 0.92), clampf(rad * 0.42, 0.45, 1.15), 0.32, 2.0, Vector3.UP * 0.5, true)
			if elapsed >= float(fx["next_smoke"]):
				fx["next_smoke"] = elapsed + 0.065
				var tail_pos := crash_root.position + Vector3(0.0, 0.35, 0.0)
				_spawn_burst(tail_pos, Color(0.18, 0.17, 0.17, 0.72), clampf(rad * 0.28, 0.28, 0.78), 0.58, 2.1, Vector3(0.45, 1.45, -0.35))
				var flame_col := Color(0.58, 0.90, 0.16, 0.84) if is_bio else Color(1.0, 0.48, 0.10, 0.88)
				_spawn_burst(tail_pos, flame_col, clampf(rad * 0.20, 0.18, 0.55), 0.22, 1.75, Vector3.ZERO, not is_bio)
		return

	# Stage 2: Violent ground crash detonation, shockwave & scorch crater
	if not bool(fx["crashed"]):
		fx["crashed"] = true
		var hit_3d := Vector3(impact_xz.x, impact_y, impact_xz.y)
		var crater_3d := Vector3(skid_xz.x, skid_y, skid_xz.y)
		_spawn_scorch(crater_3d, clampf(rad * 0.92, 1.05, 3.60))
		if not _skip_transient_fx():
			var fire_col := Color(0.62, 0.94, 0.18, 0.90) if is_bio else Color(1.0, 0.55, 0.12, 0.94)
			var blast_r := clampf(rad * 0.58, 0.65, 1.55)
			_spawn_burst(hit_3d + Vector3.UP * 0.45, fire_col, blast_r, 0.44, 2.35, Vector3.UP * 0.7, not is_bio)
			_spawn_burst(hit_3d + Vector3.UP * 0.65, Color(0.18, 0.17, 0.16, 0.74), blast_r * 0.78, 1.05, 2.25, Vector3(0.75, 2.05, -0.55))
			if not is_bio:
				_spawn_psionic_ring(hit_3d + Vector3.UP * 0.12, Color(1.0, 0.42, 0.08, 0.76), rad * 0.36, rad * 0.56, 0.26, 2.05)
				for e_i in range(4):
					var e_ang := float(e_i) * (TAU / 4.0) + start_yaw
					_spawn_burst(hit_3d + Vector3.UP * 0.30, Color(1.0, 0.48, 0.10, 0.88), clampf(rad * 0.15, 0.16, 0.34), 0.38, 0.45,
						Vector3(cos(e_ang) * (2.6 + rad * 0.55), 1.3 + float(e_i % 2) * 0.6, sin(e_ang) * (2.6 + rad * 0.55)), true)

	# Stage 3: Ground dirt skid + full broken fuselage resting crooked & burning on the terrain
	var w_age := elapsed - fall_dur
	var w_u := clampf(w_age / wreck_dur, 0.0, 1.0)
	var skid_u := smoothstep(0.0, 0.18, w_u)
	var cur_xz := impact_xz.lerp(skid_xz, skid_u)
	var cur_ground_y := lerpf(impact_y, skid_y, skid_u)
	var sink_u := smoothstep(0.82, 1.0, w_u)
	var rest_y := lerpf(rest_offset_y + 0.14, rest_offset_y, skid_u)

	crash_root.position = Vector3(cur_xz.x, cur_ground_y + rest_y - sink_u * (hull_h * 0.85 + 0.45), cur_xz.y)
	crash_root.rotation.y = start_yaw + yaw_spin + roll_sign * 0.18 * skid_u
	if fire_rig != null:
		fire_rig.rotation.y = -crash_root.rotation.y
	pivot.rotation = Vector3(
		roll_sign * lerpf(fmod(dive_bank, TAU), settle_bank, skid_u),
		0.0,
		-lerpf(dive_pitch, settle_pitch, skid_u)
	)
	pivot.scale = Vector3.ONE * lerpf(1.0, 0.80, sink_u)

	var burn_fade := 1.0 - smoothstep(0.68, 0.96, w_u)
	var wf_base := clampf(rad * 0.21, 0.20, 0.64) * burn_fade
	var deck_y := clampf(hull_h * 0.36, 0.22, 0.95) - rest_offset_y * 0.15
	for f_idx in range(fire_nodes.size()):
		var fn := fire_nodes[f_idx] as MeshInstance3D
		if fn == null:
			continue
		fn.visible = burn_fade > 0.03
		var flicker := 1.0 + 0.26 * sin(elapsed * 24.0 + float(f_idx) * 2.3)
		var is_core := (not is_bio) and (f_idx % 2 == 1)
		var spot_i := f_idx if is_bio else int(f_idx / 2)
		var spot_pos := Vector3(
			(-0.25 + float(spot_i) * 0.72) * clampf(rad * 0.65, 0.5, 2.4),
			deck_y + float(spot_i) * 0.16 + (0.07 if is_core else 0.0),
			(-0.18 + float(spot_i) * 0.54) * clampf(rad * 0.45, 0.4, 1.6)
		)
		fn.position = spot_pos
		var fs := wf_base * (0.56 if is_core else 1.0) * flicker
		fn.scale = Vector3(fs, fs * 1.45, fs)
	for s_idx in range(smoke_nodes.size()):
		var sn := smoke_nodes[s_idx] as MeshInstance3D
		if sn == null:
			continue
		sn.visible = burn_fade > 0.03
		var cyc := fmod(w_age * 0.75 + float(s_idx) * 0.34, 1.0)
		var rise := 0.45 + cyc * (1.8 + clampf(rad * 0.35, 0.4, 1.5))
		sn.position = Vector3(0.75 * cyc, deck_y + rise, -0.55 * cyc)
		var ss := wf_base * (0.95 + cyc * 1.45) * sin(clampf(cyc, 0.05, 0.95) * PI)
		sn.scale = Vector3(ss * 1.15, ss * 0.92, ss * 1.15)

	if not SimEngine.paused and w_u < 0.82 and w_age >= float(fx["next_wreck_smoke"]):
		fx["next_wreck_smoke"] = w_age + (0.22 if is_capital else 0.28)
		var smoke_origin := crash_root.position + Vector3(
			sin(w_age * 7.3) * rad * 0.28,
			maxf(0.32, hull_h * 0.38),
			cos(w_age * 5.9) * rad * 0.28
		)
		_spawn_burst(smoke_origin, Color(0.20, 0.19, 0.19, 0.66), clampf(rad * 0.26, 0.24, 0.68), 0.95, 2.25, Vector3(0.95, 2.05, -0.65))
		if not is_bio:
			_spawn_burst(smoke_origin + Vector3(0.0, 0.12, 0.0), Color(1.0, 0.52, 0.12, 0.86), clampf(rad * 0.14, 0.13, 0.30), 0.22, 1.5, Vector3(0.0, 0.85, 0.0), true)

func _keep_robotics_death_animation(tag: int) -> void:
	var model: Node3D = unit_nodes.get(tag)
	if not model or not model.visible or not model.has_meta("robotics_animation") or active_fx.size() >= MAX_ACTIVE_FX:
		return
	var player: AnimationPlayer = model.get_meta("robotics_animation")
	if not player.has_animation("death"):
		return
	var duration := player.get_animation("death").length
	_play_robotics_clip(tag, "death")
	for name in ["SelectionRing", "ShieldBubble"]:
		var overlay := model.get_node_or_null(name) as Node3D
		if overlay:
			overlay.hide()
	model.reparent(fx_root, true)
	unit_nodes.erase(tag)
	_last_pos.erase(tag)
	active_fx.append({"node": model, "kind": "robotics_death", "ttl": duration, "max": duration, "col": Color.WHITE})

func _effect_near_view(pos: Vector2) -> bool:
	# Conservative margin includes beams crossing the view and tall structures.
	# Offscreen combat still runs fully in the simulation, without allocating FX.
	return get_focus().distance_squared_to(pos) <= pow(cam_height * 1.5 + 12.0, 2)

# ---------------------------------------------------------------------------
# Brood Matriarch Vaelis — SC2 Queen-of-Blades Articulation, Lightning & Ability VFX
# ---------------------------------------------------------------------------
func _spawn_psionic_lightning(
	start: Vector3, finish: Vector3, core_col: Color, edge_col: Color,
	width: float = 0.16, duration: float = 0.19, segments: int = 5
) -> void:
	var span := start.distance_to(finish)
	if span < 0.25 or active_fx.size() >= MAX_ACTIVE_FX:
		return
	var dir := (finish - start).normalized()
	var ortho_a := dir.cross(Vector3.UP)
	if ortho_a.length_squared() < 0.001:
		ortho_a = dir.cross(Vector3.RIGHT)
	ortho_a = ortho_a.normalized()
	var ortho_b := dir.cross(ortho_a).normalized()
	var jitter_amp := clampf(span * 0.11, 0.24, 0.88)
	var prev_main := start
	var prev_fork := start
	var seed_base := float(SimEngine.tick) * 1.37 + start.x * 0.41 + finish.z * 0.53
	for seg in range(1, maxi(2, segments) + 1):
		var frac := float(seg) / float(maxi(2, segments))
		var env := sin(frac * PI)
		var ang1 := seed_base + float(seg) * 2.51
		var ang2 := seed_base * 1.3 - float(seg) * 3.17
		var pt_main := finish if seg == segments else (start.lerp(finish, frac) + (ortho_a * cos(ang1) + ortho_b * sin(ang1)) * (jitter_amp * env))
		var pt_fork := finish if seg == segments else (start.lerp(finish, frac) + (ortho_a * cos(ang2) + ortho_b * sin(ang2)) * (jitter_amp * 1.35 * env))
		_spawn_weapon_streak(prev_main, pt_main, Color(core_col.r, core_col.g, core_col.b, 0.55), width * 1.85, duration * 1.05)
		_spawn_weapon_streak(prev_main, pt_main, edge_col, width, duration)
		_spawn_weapon_streak(prev_fork, pt_fork, core_col, width * 0.72, duration * 0.95)
		prev_main = pt_main
		prev_fork = pt_fork

func _spawn_psionic_ring(center: Vector3, col: Color, inner_r: float, outer_r: float, ttl: float, max_grow: float) -> void:
	if active_fx.size() >= MAX_ACTIVE_FX:
		return
	var mat_r := _fx_mat(col)
	mat_r.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var ring_mi := Models.ring(fx_root, inner_r, outer_r, mat_r, center)
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var start_ttl := ttl * (0.55 if SimEngine.paused else 1.0)
	active_fx.append({
		"node": ring_mi, "mat": mat_r, "ttl": start_ttl, "max": ttl,
		"kind": "psionic_wave", "col": col, "grow": max_grow,
	})

func _on_projectile_fired(from_pos: Vector2, to_pos: Vector2, weapon_name: String, _is_splash: bool, _owner_id: int) -> void:
	if _skip_transient_fx() or (not _effect_near_view(from_pos) and not _effect_near_view(to_pos)):
		return
	if not SimEngine.can_see_position(_viewing_player, from_pos) and not SimEngine.can_see_position(_viewing_player, to_pos):
		return
	if weapon_name == "Chain Reaction":
		var p1 := Vector3(from_pos.x, SimEngine.get_elevation_at(from_pos) + 1.05, from_pos.y)
		var p2 := Vector3(to_pos.x, SimEngine.get_elevation_at(to_pos) + 1.05, to_pos.y)
		for u in SimEngine.query_units_in_radius(to_pos, 1.2):
			if u.pos.distance_squared_to(to_pos) < 0.25:
				p2.y = SimEngine.unit_visual_elevation(u) + 0.95
				break
		_spawn_psionic_lightning(p1, p2, Color("#d946ef"), Color("#fdf4ff"), 0.26, 0.32, 4)
		_spawn_burst(p2, Color(0.96, 0.56, 1.0, 0.95), 0.72, 0.24, 2.25, Vector3.ZERO, true)
		_spawn_psionic_ring(Vector3(to_pos.x, SimEngine.get_elevation_at(to_pos) + 0.14, to_pos.y), Color(0.90, 0.40, 1.0, 0.84), 0.35, 0.52, 0.24, 2.4)
	elif weapon_name == "Fury Lightning":
		var f1 := Vector3(from_pos.x, SimEngine.get_elevation_at(from_pos) + 1.45, from_pos.y)
		var f2 := Vector3(to_pos.x, SimEngine.get_elevation_at(to_pos) + 1.05, to_pos.y)
		for u2 in SimEngine.query_units_in_radius(to_pos, 1.4):
			if u2.pos.distance_squared_to(to_pos) < 0.35:
				f2.y = SimEngine.unit_visual_elevation(u2) + 0.95
				break
		_spawn_psionic_lightning(f1, f2, Color("#a855f7"), Color("#fdf4ff"), 0.22, 0.26, 5)
		_spawn_burst(f2, Color(0.92, 0.42, 1.0, 0.95), 0.85, 0.22, 2.35, Vector3.ZERO, true)
		_spawn_psionic_ring(Vector3(to_pos.x, SimEngine.get_elevation_at(to_pos) + 0.16, to_pos.y), Color(0.88, 0.42, 1.0, 0.85), 0.38, 0.54, 0.24, 2.6)
	elif weapon_name == "Kinetic Blast":
		var k1 := Vector3(from_pos.x, SimEngine.get_elevation_at(from_pos) + 1.55, from_pos.y)
		var k2 := Vector3(to_pos.x, SimEngine.get_elevation_at(to_pos) + 1.15, to_pos.y)
		for u3 in SimEngine.query_units_in_radius(to_pos, 1.6):
			if u3.pos.distance_squared_to(to_pos) < 0.45:
				k2.y = SimEngine.unit_visual_elevation(u3) + 1.0
				break
		_spawn_psionic_lightning(k1, k2, Color("#7c3aed"), Color("#f5d0fe"), 0.28, 0.24, 6)
		_spawn_weapon_streak(k1, k2, Color(0.95, 0.78, 1.0, 0.95), 0.20, 0.20)
		_spawn_burst(k1, Color(0.90, 0.52, 1.0, 0.95), 0.55, 0.14, 1.9, Vector3.ZERO, true)

func _render_vaelis_basic_attack(attacker: Dictionary, target: Dictionary, weapon: Dictionary) -> void:
	var a_tag := int(attacker.get("tag", 0))
	var u_node := unit_nodes.get(a_tag) as Node3D
	var visible_target := SimEngine.can_see_unit(_viewing_player, target)
	var p1 := Vector3(attacker.pos.x, SimEngine.unit_visual_elevation(attacker) + 1.38, attacker.pos.y)
	var p2 := Vector3(target.pos.x, SimEngine.unit_visual_elevation(target) + clampf(float(target.get("radius", 1.0)) * 0.85, 0.65, 1.45), target.pos.y)
	var is_ranged := str(weapon.get("attack_type", "melee")) == "ranged"
	var fury_stacks: int = int(attacker.get("vaelis_fury_stacks", 0)) if int(attacker.get("vaelis_fury_until", 0)) > SimEngine.tick else 0

	if is_ranged:
		var hand_idx: int = posmod(SimEngine.tick + a_tag, 2)
		var socket_name := "ClawTipRight" if hand_idx == 1 else "ClawTipLeft"
		var muzzle := _model_anchor(a_tag, socket_name, p1)
		var dur := 0.26 / (1.0 + 0.08 * float(fury_stacks))
		_vaelis_motions[a_tag] = {"kind": "bolt", "start": anim_time, "duration": dur, "hand": hand_idx}
		_spawn_burst(muzzle, Color(0.96, 0.68, 1.0, 0.96), 0.36 + 0.04 * float(fury_stacks), 0.12, 1.85, Vector3.ZERO, true)
		if visible_target:
			_spawn_psionic_lightning(muzzle, p2, Color("#a855f7"), Color("#fdf4ff"), 0.18 + 0.015 * float(fury_stacks), 0.19, 5)
			_spawn_burst(p2, Color(0.90, 0.44, 1.0, 0.92), 0.68, 0.18, 2.2, Vector3.ZERO, true)
			_spawn_psionic_ring(Vector3(target.pos.x, SimEngine.get_elevation_at(target.pos) + 0.14, target.pos.y), Color(0.84, 0.38, 1.0, 0.78), 0.34, 0.48, 0.18, 2.3)
		return

	# Close-range Psionic Wing-Claw Slash (P0 / P1 / P2)
	var profile := AttackMotion.profile("matriarch_vaelis")
	_render_profiled_attack(attacker, target, profile, false, weapon)
	if visible_target and active_fx.size() < MAX_ACTIVE_FX:
		var to_t: Vector2 = target.pos - attacker.pos
		var dir2 := to_t.normalized() if to_t.length_squared() > 0.001 else Vector2.from_angle(float(attacker.facing))
		var fwd := Vector3(dir2.x, 0.0, dir2.y)
		var side := Vector3(-dir2.y, 0.0, dir2.x)
		var contact := p2 - fwd * maxf(0.0, float(target.get("radius", 1.0)) * 0.45)
		# Criss-cross glowing psionic wing-claw gashes + ground shock ripple
		var slash_a1 := contact - side * 1.45 + Vector3.UP * 0.92
		var slash_a2 := contact + side * 1.45 - Vector3.UP * 0.78
		var slash_b1 := contact + side * 1.25 + Vector3.UP * 0.86
		var slash_b2 := contact - side * 1.25 - Vector3.UP * 0.72
		_spawn_weapon_streak(slash_a1, slash_a2, Color("#fdf4ff"), 0.25, 0.24)
		_spawn_weapon_streak(slash_b1, slash_b2, Color("#e879f9"), 0.21, 0.26)
		if p1.distance_to(contact) > 1.15:
			var claw_origin := _model_anchor(a_tag, "ClawTipRight" if (u_node and u_node.has_meta("blade_rig") and int((u_node.get_meta("blade_rig") as Dictionary).get("last_hand", 1)) == 1) else "ClawTipLeft", p1)
			_spawn_psionic_lightning(claw_origin, contact, Color("#c026d3"), Color("#fdf4ff"), 0.22, 0.24, 4)
		_spawn_burst(contact, Color(0.94, 0.42, 1.0, 0.95), 0.84 + 0.06 * float(fury_stacks), 0.24, 2.45, Vector3.ZERO, true)
		_spawn_psionic_ring(Vector3(target.pos.x, SimEngine.get_elevation_at(target.pos) + 0.14, target.pos.y), Color(0.90, 0.36, 1.0, 0.85), 0.44, 0.62, 0.26, 2.9)

func _spawn_vaelis_afterimage(world_pt: Vector2, facing_rad: float, scale_mult: float, alpha: float) -> void:
	if active_fx.size() >= MAX_ACTIVE_FX:
		return
	var ghost := Models.build("matriarch_vaelis", 0)
	var g_col := Color(0.88, 0.38, 1.0, alpha)
	var g_mat := _fx_mat(g_col)
	g_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	for child in ghost.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi:
			mi.material_override = g_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for aura_name in ["FuryVortex", "AssimilationHalo"]:
		var an := ghost.get_node_or_null(aura_name) as Node3D
		if an:
			an.hide()
	var bp := ghost.get_node_or_null("BodyPivot") as Node3D
	if bp:
		bp.rotation_degrees = Vector3(0.0, 0.0, -38.0)
		var wl := bp.get_node_or_null("WingLeft") as Node3D
		var wr := bp.get_node_or_null("WingRight") as Node3D
		if wl:
			wl.rotation_degrees = Vector3(24.0, -36.0, 22.0)
		if wr:
			wr.rotation_degrees = Vector3(-24.0, 36.0, 22.0)
	var origin := Vector3(world_pt.x, SimEngine.get_elevation_at(world_pt), world_pt.y)
	ghost.position = origin
	ghost.rotation.y = -facing_rad
	ghost.scale = Vector3.ONE * (SimEngine.mobile_unit_scale * scale_mult)
	fx_root.add_child(ghost)
	var ttl := 0.54
	var start_ttl := ttl * (0.55 if SimEngine.paused else 1.0)
	active_fx.append({
		"node": ghost, "mat": g_mat, "ttl": start_ttl, "max": ttl,
		"kind": "afterimage", "col": g_col, "origin": origin,
		"drift": Vector3(0.0, 0.65, 0.0), "base_scale": SimEngine.mobile_unit_scale * scale_mult,
	})

func _render_vaelis_ability(unit: Dictionary, ability: String, p: Vector2) -> void:
	var u_tag := int(unit.get("tag", 0))
	var visible_pos := SimEngine.can_see_position(_viewing_player, p) or SimEngine.can_see_unit(_viewing_player, unit)
	if not visible_pos:
		return

	if ability == "vaelis_assimilation_drop":
		if _skip_transient_fx() or (not _effect_near_view(unit.pos) and not _effect_near_view(p)):
			return
		var src_pt: Vector2 = unit.get("pos", p)
		var from_v := Vector3(src_pt.x, SimEngine.get_elevation_at(src_pt) + 0.65, src_pt.y)
		var to_v := Vector3(p.x, SimEngine.get_elevation_at(p) + 1.45, p.y)
		_spawn_burst(from_v, Color(1.0, 0.86, 0.28, 0.92), 0.44, 0.22, 1.9, Vector3.UP * 0.6, true)
		_spawn_attack_projectile(from_v + Vector3(0.18, 0.15, 0.0), to_v, Color("#fde047"), 0.20, "lob", 0.38, 0.42)
		_spawn_attack_projectile(from_v + Vector3(-0.18, 0.25, 0.14), to_v, Color("#d946ef"), 0.17, "lob", 0.32, 0.48)
		return

	match ability:
		"vaelis_spawn":
			_vaelis_motions[u_tag] = {"kind": "spawn", "start": anim_time, "duration": 0.60}
			if _skip_transient_fx() or not _effect_near_view(p):
				return
			var g_sp := Vector3(p.x, SimEngine.get_elevation_at(p), p.y)
			_spawn_weapon_streak(g_sp + Vector3.UP * 8.5, g_sp + Vector3.UP * 0.2, Color(0.92, 0.52, 1.0, 0.95), 1.05, 0.48)
			_spawn_burst(g_sp + Vector3.UP * 0.9, Color(0.88, 0.34, 1.0, 0.95), 1.65, 0.46, 2.8, Vector3.UP * 0.8, true)
			_spawn_psionic_ring(g_sp + Vector3.UP * 0.14, Color(0.95, 0.48, 1.0, 0.92), 0.72, 0.96, 0.48, 5.2)
			_spawn_psionic_ring(g_sp + Vector3.UP * 0.22, Color(1.0, 0.84, 0.38, 0.85), 0.50, 0.68, 0.42, 3.8)

		"vaelis_leaping_strike":
			var leap_from: Vector2 = unit.get("vaelis_leap_from", p)
			_vaelis_motions[u_tag] = {"kind": "leap", "start": anim_time, "duration": 0.38, "from": leap_from, "to": p, "slam_fx_done": SimEngine.paused}
			if _skip_transient_fx() or (not _effect_near_view(leap_from) and not _effect_near_view(p)):
				return
			var g_from := Vector3(leap_from.x, SimEngine.get_elevation_at(leap_from), leap_from.y)
			var g_to := Vector3(p.x, SimEngine.get_elevation_at(p), p.y)
			# Launch shock ring + high parabolic psionic vault ribbon
			_spawn_psionic_ring(g_from + Vector3.UP * 0.12, Color(0.86, 0.36, 1.0, 0.88), 0.62, 0.84, 0.34, 3.4)
			_spawn_burst(g_from + Vector3.UP * 0.75, Color(0.92, 0.46, 1.0, 0.92), 0.90, 0.28, 2.3, Vector3.UP * 1.5, true)
			var prev_arc := g_from + Vector3.UP * 1.1
			for step_i in range(1, 8):
				var ft := float(step_i) / 7.0
				var arc_pt := g_from.lerp(g_to, ft) + Vector3.UP * (1.1 * (1.0 - ft) + 5.8 * 4.0 * ft * (1.0 - ft) + 0.6 * ft)
				_spawn_weapon_streak(prev_arc, arc_pt, Color(0.95, 0.56, 1.0, 0.94), 0.34, 0.42)
				prev_arc = arc_pt
			if SimEngine.paused:
				_spawn_vaelis_leap_slam_fx(g_to)

		"vaelis_psionic_shift":
			var shift_from: Vector2 = unit.get("vaelis_shift_from", p)
			var dash_dir := shift_from.direction_to(p)
			if dash_dir.is_zero_approx():
				dash_dir = Vector2.from_angle(float(unit.get("facing", 0.0)))
			var dash_angle := dash_dir.angle()
			_vaelis_motions[u_tag] = {"kind": "shift", "start": anim_time, "duration": 0.24, "from": shift_from, "to": p}
			if _skip_transient_fx() or (not _effect_near_view(shift_from) and not _effect_near_view(p)):
				return
			var s1 := Vector3(shift_from.x, SimEngine.get_elevation_at(shift_from) + 0.85, shift_from.y)
			var s2 := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.85, p.y)
			var perp := Vector2(-dash_dir.y, dash_dir.x)
			# Central psionic cleave wake + twin outer 3.8-width razor rails + 4 translucent afterimages!
			_spawn_weapon_streak(s1, s2, Color(0.98, 0.76, 1.0, 0.96), 0.92, 0.42)
			_spawn_psionic_lightning(s1, s2, Color("#a855f7"), Color("#fdf4ff"), 0.28, 0.42, 6)
			for side_r in [-1.0, 1.0]:
				var off3 := Vector3(perp.x * 2.2 * side_r, -0.45, perp.y * 2.2 * side_r)
				_spawn_weapon_streak(s1 + off3, s2 + off3, Color(0.86, 0.28, 1.0, 0.92), 0.30, 0.38)
			for clone_i in range(4):
				var cf := 0.18 + float(clone_i) * 0.22
				_spawn_vaelis_afterimage(shift_from.lerp(p, cf), dash_angle, 1.06 + 0.04 * float(clone_i), 0.78 - 0.09 * float(clone_i))
			_spawn_burst(s2, Color(0.94, 0.46, 1.0, 0.95), 1.45, 0.36, 2.6, Vector3.ZERO, true)
			_spawn_psionic_ring(Vector3(p.x, SimEngine.get_elevation_at(p) + 0.14, p.y), Color(0.92, 0.42, 1.0, 0.92), 0.72, 0.96, 0.36, 4.2)

		"vaelis_kinetic_blast":
			_vaelis_motions[u_tag] = {"kind": "cast_blast", "start": anim_time, "duration": 0.34}
			if _skip_transient_fx() or not _effect_near_view(p):
				return
			var kb_pos := Vector3(p.x, SimEngine.get_elevation_at(p) + 0.95, p.y)
			for uk in SimEngine.query_units_in_radius(p, 1.8):
				if int(uk.get("owner", 0)) == 3 and uk.pos.distance_squared_to(p) < 0.6:
					kb_pos.y = SimEngine.unit_visual_elevation(uk) + 0.95
					break
			_spawn_burst(kb_pos, Color(0.98, 0.82, 1.0, 0.98), 1.15, 0.24, 2.8, Vector3.ZERO, true)
			_spawn_burst(kb_pos, Color(0.58, 0.18, 0.98, 0.90), 1.85, 0.38, 2.3, Vector3.UP * 0.4, true)
			_spawn_psionic_ring(Vector3(p.x, SimEngine.get_elevation_at(p) + 0.15, p.y), Color(0.76, 0.36, 1.0, 0.92), 0.65, 0.90, 0.34, 4.2)
			for sp_i in range(6):
				var ang_k := float(sp_i) * TAU / 6.0
				var spike_end := kb_pos + Vector3(cos(ang_k) * 3.1, 0.65 + float(sp_i % 2) * 0.75, sin(ang_k) * 3.1)
				_spawn_weapon_streak(kb_pos, spike_end, Color("#f5d0fe"), 0.16, 0.24)
			_spawn_scorch(Vector3(p.x, SimEngine.get_elevation_at(p), p.y), 2.4)

		"vaelis_crushing_grip":
			_vaelis_motions[u_tag] = {"kind": "cast_grip", "start": anim_time, "duration": 0.44}
			if _skip_transient_fx() or not _effect_near_view(p):
				return
			var cg_g := Vector3(p.x, SimEngine.get_elevation_at(p), p.y)
			var caster_hand := _model_anchor(u_tag, "ClawTipRight", Vector3(unit.pos.x, SimEngine.unit_visual_elevation(unit) + 1.6, unit.pos.y))
			_spawn_psionic_lightning(caster_hand, cg_g + Vector3.UP * 1.6, Color("#7e22ce"), Color("#e879f9"), 0.18, 0.28, 5)
			_spawn_psionic_ring(cg_g + Vector3.UP * 0.14, Color(0.68, 0.18, 0.96, 0.94), 0.90, 1.15, 0.50, 5.2)
			_spawn_psionic_ring(cg_g + Vector3.UP * 1.45, Color(0.90, 0.45, 1.0, 0.86), 0.75, 0.95, 0.55, 4.6)
			_spawn_burst(cg_g + Vector3.UP * 1.35, Color(0.54, 0.12, 0.88, 0.82), 1.6, 0.48, 2.2, Vector3.UP * 0.6, true)
			# Swirling cage of 6 dark-psionic distortion pillars hoisting victims upward
			for bar_i in range(6):
				var a1 := float(bar_i) * TAU / 6.0
				var a2 := a1 + 0.62
				var b_bot := cg_g + Vector3(cos(a1) * 4.4, 0.15, sin(a1) * 4.4)
				var b_top := cg_g + Vector3(cos(a2) * 2.8, 3.35, sin(a2) * 2.8)
				_spawn_weapon_streak(b_bot, b_top, Color(0.86, 0.42, 1.0, 0.92), 0.18, 0.52)

		"vaelis_assimilation_aura":
			_vaelis_motions[u_tag] = {"kind": "cast_assim", "start": anim_time, "duration": 0.42}
			if _skip_transient_fx() or not _effect_near_view(p):
				return
			var as_g := Vector3(p.x, SimEngine.get_elevation_at(p), p.y)
			_spawn_burst(as_g + Vector3.UP * 1.2, Color(1.0, 0.86, 0.26, 0.92), 1.45, 0.36, 2.4, Vector3.UP * 0.5, true)
			_spawn_psionic_ring(as_g + Vector3.UP * 0.16, Color(1.0, 0.84, 0.24, 0.92), 0.85, 1.10, 0.52, 14.5)
			_spawn_psionic_ring(as_g + Vector3.UP * 0.24, Color(0.94, 0.52, 1.0, 0.80), 0.65, 0.85, 0.40, 7.5)

		"vaelis_immobilization_wave":
			_vaelis_motions[u_tag] = {"kind": "immob_wave", "start": anim_time, "duration": 0.64}
			if _skip_transient_fx() or not _effect_near_view(p):
				return
			var iw_g := Vector3(p.x, SimEngine.get_elevation_at(p), p.y)
			# Towering Sovereign nova pillar + twin supersonic 27-radius expanding shockwaves + 12 radial lightning spokes!
			_spawn_weapon_streak(iw_g + Vector3.UP * 0.2, iw_g + Vector3.UP * 9.5, Color(0.96, 0.72, 1.0, 0.96), 1.35, 0.52)
			_spawn_burst(iw_g + Vector3.UP * 1.4, Color(0.86, 0.38, 1.0, 0.95), 2.8, 0.55, 4.2, Vector3.ZERO, true)
			_spawn_psionic_ring(iw_g + Vector3.UP * 0.18, Color(0.88, 0.44, 1.0, 0.96), 0.86, 1.04, 0.68, 27.0)
			_spawn_psionic_ring(iw_g + Vector3.UP * 0.30, Color(0.56, 0.86, 1.0, 0.88), 0.74, 0.92, 0.58, 23.5)
			_spawn_psionic_ring(iw_g + Vector3.UP * 0.42, Color(1.0, 0.72, 1.0, 0.84), 0.60, 0.78, 0.46, 16.0)
			for spoke_i in range(12):
				var s_ang := float(spoke_i) * TAU / 12.0
				var spoke_end_2d := p + Vector2.from_angle(s_ang) * 22.0
				var sp_end := Vector3(spoke_end_2d.x, SimEngine.get_elevation_at(spoke_end_2d) + 0.55, spoke_end_2d.y)
				_spawn_psionic_lightning(iw_g + Vector3.UP * 1.1, sp_end, Color("#7e22ce"), Color("#f5d0fe"), 0.19, 0.46, 5)

func _spawn_vaelis_leap_slam_fx(g_to: Vector3) -> void:
	_spawn_burst(g_to + Vector3.UP * 0.85, Color(0.94, 0.42, 1.0, 0.96), 1.45, 0.32, 2.7, Vector3.UP * 0.5, true)
	_spawn_psionic_ring(g_to + Vector3.UP * 0.14, Color(0.92, 0.38, 1.0, 0.95), 0.70, 0.94, 0.36, 4.2)
	_spawn_psionic_ring(g_to + Vector3.UP * 0.22, Color(1.0, 0.78, 1.0, 0.88), 0.48, 0.66, 0.28, 2.9)
	_spawn_scorch(g_to, 2.6)
	for deb_i in range(8):
		if active_fx.size() >= MAX_ACTIVE_FX:
			break
		var d_ang := float(deb_i) * TAU / 8.0
		var chunk := MeshInstance3D.new()
		var box_m := BoxMesh.new()
		box_m.size = Vector3(0.28, 0.22, 0.32)
		chunk.mesh = box_m
		var c_col := Color("#c084fc") if (deb_i % 2 == 0) else Color("#4a365c")
		var c_mat := _fx_mat(c_col)
		if deb_i % 2 == 0:
			c_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		chunk.material_override = c_mat
		chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var orig := g_to + Vector3(cos(d_ang) * 0.65, 0.22, sin(d_ang) * 0.65)
		chunk.position = orig
		fx_root.add_child(chunk)
		var ttl_d := 0.42
		active_fx.append({
			"node": chunk, "mat": c_mat, "ttl": ttl_d * (0.55 if SimEngine.paused else 1.0), "max": ttl_d,
			"kind": "tumble", "col": c_col, "origin": orig,
			"drift": Vector3(cos(d_ang) * 3.4, 0.0, sin(d_ang) * 3.4),
		})

func _sync_vaelis_state(u_node: Node3D, u: Dictionary, u_tag: int, moving: bool, base_elev: float) -> void:
	var model := u_node.get_node_or_null("AttackModel") as Node3D
	var rig_root: Node3D = model if model != null else u_node
	var body := rig_root.get_node_or_null("BodyPivot") as Node3D
	var leg_l := rig_root.get_node_or_null("LegLeft") as Node3D
	var leg_r := rig_root.get_node_or_null("LegRight") as Node3D
	var wing_l := body.get_node_or_null("WingLeft") as Node3D if body else null
	var wing_r := body.get_node_or_null("WingRight") as Node3D if body else null
	var arm_l := body.get_node_or_null("ArmLeft") as Node3D if body else null
	var arm_r := body.get_node_or_null("ArmRight") as Node3D if body else null

	# 1. Fury Stacks Vortex (1..5 stacks -> swirling psionic aura + ignited orbiting shards)
	var fury_stacks: int = int(u.get("vaelis_fury_stacks", 0)) if int(u.get("vaelis_fury_until", 0)) > SimEngine.tick else 0
	var fury_node := rig_root.get_node_or_null("FuryVortex") as Node3D
	if fury_node:
		fury_node.visible = fury_stacks > 0
		if fury_node.visible:
			var f_ratio := clampf(float(fury_stacks) / 5.0, 0.2, 1.0)
			var spin_speed := lerpf(3.2, 11.5, f_ratio)
			fury_node.rotation.y = anim_time * spin_speed
			fury_node.scale = Vector3.ONE * (lerpf(0.88, 1.48, f_ratio) + 0.05 * sin(anim_time * 14.0))
			var inner_r := fury_node.get_node_or_null("InnerRing") as Node3D
			if inner_r:
				inner_r.rotation.y = -anim_time * spin_speed * 1.6
			for s_idx in range(5):
				var sh := fury_node.get_node_or_null("FuryShard_%d" % s_idx) as Node3D
				if sh:
					sh.visible = s_idx < fury_stacks

	# 2. Golden Assimilation Aura Halo (15s active window)
	var assim_active: bool = int(u.get("vaelis_assimilation_until", 0)) > SimEngine.tick
	var assim_node := rig_root.get_node_or_null("AssimilationHalo") as Node3D
	if assim_node:
		assim_node.visible = assim_active
		if assim_active:
			assim_node.rotation.y = anim_time * 2.4
			var pulse_a := 1.0 + 0.07 * sin(anim_time * 6.5)
			assim_node.scale = Vector3(pulse_a, 1.0, pulse_a)
			for g_idx in range(4):
				var gem := assim_node.get_node_or_null("AssimGem_%d" % g_idx) as Node3D
				if gem:
					gem.position.y = 0.78 + 0.22 * sin(anim_time * 4.5 + float(g_idx) * 1.57)
					gem.rotation.y = anim_time * 3.8 + float(g_idx)

	# 3. Walk stride & baseline idle wing breathing (when not in melee swing or ability motion)
	var blade_swinging := false
	if u_node.has_meta("blade_rig"):
		blade_swinging = bool((u_node.get_meta("blade_rig") as Dictionary).get("active", false))

	if leg_l and leg_r:
		var stride := sin(anim_time * (14.5 + float(fury_stacks) * 1.1) + float(u_tag)) * 0.56 if moving else 0.0
		leg_l.rotation.z = stride
		leg_r.rotation.z = -stride

	if body and not _vaelis_motions.has(u_tag):
		var lean := -0.18 if moving else 0.03 * sin(anim_time * 2.8 + float(u_tag))
		body.position = Vector3(0.0, 0.96 + (0.04 * absf(sin(anim_time * 14.5)) if moving else 0.03 * sin(anim_time * 2.8)), 0.0)
		body.rotation = Vector3(0.0, 0.0, lean)
		if not blade_swinging:
			var wing_breath := 8.0 * sin(anim_time * (3.2 + float(fury_stacks) * 0.9))
			var fury_flare := float(fury_stacks) * 3.5
			if wing_l:
				wing_l.rotation_degrees = Vector3(6.0 + wing_breath * 0.4, -(10.0 + fury_flare + wing_breath), 6.0)
			if wing_r:
				wing_r.rotation_degrees = Vector3(-(6.0 + wing_breath * 0.4), (10.0 + fury_flare + wing_breath), 6.0)
			if arm_l:
				arm_l.rotation_degrees = Vector3(0.0, -8.0, 6.0 * sin(anim_time * 2.8))
			if arm_r:
				arm_r.rotation_degrees = Vector3(0.0, 8.0, -6.0 * sin(anim_time * 2.8))

	# 4. Active Hero Ability & P3 Energy Blast Full-Body Choreography
	if not _vaelis_motions.has(u_tag):
		return
	var m: Dictionary = _vaelis_motions[u_tag]
	var dur := maxf(0.05, float(m.get("duration", 0.3)))
	var prog := 0.48 if SimEngine.paused else clampf((anim_time - float(m.get("start", 0.0))) / dur, 0.0, 1.0)
	if not SimEngine.paused and prog >= 1.0:
		if str(m.get("kind", "")) == "leap" and not bool(m.get("slam_fx_done", false)):
			var to_end: Vector2 = m.get("to", u.pos)
			if not _skip_transient_fx() and _effect_near_view(to_end) and SimEngine.can_see_position(_viewing_player, to_end):
				_spawn_vaelis_leap_slam_fx(Vector3(to_end.x, SimEngine.get_elevation_at(to_end), to_end.y))
		_vaelis_motions.erase(u_tag)
		return

	var mkind := str(m.get("kind", ""))
	match mkind:
		"leap":
			var p_from: Vector2 = m.get("from", u.pos)
			var p_to: Vector2 = m.get("to", u.pos)
			var cur_2d := p_from.lerp(p_to, prog)
			var h_from := SimEngine.get_elevation_at(p_from)
			var h_to := SimEngine.get_elevation_at(p_to)
			var arc_y := lerpf(h_from, h_to, prog) + sin(prog * PI) * 5.2
			u_node.position = Vector3(cur_2d.x, arc_y, cur_2d.y)
			if p_from.distance_squared_to(p_to) > 0.05:
				u_node.rotation.y = -p_from.direction_to(p_to).angle()
			if body:
				# Acrobatic front-flip through the apex, slamming wings & claws down on impact!
				var flip := -TAU * smoothstep(0.06, 0.86, prog)
				body.rotation = Vector3(0.0, 0.0, flip)
				var flare := sin(prog * PI) * 38.0
				if wing_l:
					wing_l.rotation_degrees = Vector3(24.0, -flare, 28.0)
				if wing_r:
					wing_r.rotation_degrees = Vector3(-24.0, flare, 28.0)
				if arm_l:
					arm_l.rotation_degrees = Vector3(0.0, -22.0, lerpf(55.0, -45.0, prog))
				if arm_r:
					arm_r.rotation_degrees = Vector3(0.0, 22.0, lerpf(55.0, -45.0, prog))
			if prog >= 0.90 and not bool(m.get("slam_fx_done", false)):
				m["slam_fx_done"] = true
				if not _skip_transient_fx() and _effect_near_view(p_to) and SimEngine.can_see_position(_viewing_player, p_to):
					_spawn_vaelis_leap_slam_fx(Vector3(p_to.x, h_to, p_to.y))

		"shift":
			var s_from: Vector2 = m.get("from", u.pos)
			var s_to: Vector2 = m.get("to", u.pos)
			var s_cur := s_from.lerp(s_to, smoothstep(0.0, 1.0, prog))
			u_node.position = Vector3(s_cur.x, SimEngine.get_elevation_at(s_cur) + 0.25, s_cur.y)
			if s_from.distance_squared_to(s_to) > 0.05:
				u_node.rotation.y = -s_from.direction_to(s_to).angle()
			if body:
				var blitz := sin(prog * PI)
				body.rotation = Vector3(0.0, 0.0, deg_to_rad(-44.0 * blitz))
				if wing_l:
					wing_l.rotation_degrees = Vector3(26.0 * blitz, -42.0 * blitz, 24.0 * blitz)
				if wing_r:
					wing_r.rotation_degrees = Vector3(-26.0 * blitz, 42.0 * blitz, 24.0 * blitz)
				if arm_l:
					arm_l.rotation_degrees = Vector3(0.0, -35.0 * blitz, 32.0 * blitz)
				if arm_r:
					arm_r.rotation_degrees = Vector3(0.0, 35.0 * blitz, 32.0 * blitz)

		"bolt", "cast_blast":
			if body:
				var env_b := sin(prog * PI)
				var h_side := 1.0 if int(m.get("hand", 1)) == 1 else -1.0
				var big := 1.35 if mkind == "cast_blast" else 1.0
				body.rotation = Vector3(0.0, deg_to_rad(18.0 * h_side * env_b * big), deg_to_rad(-14.0 * env_b * big))
				body.position = Vector3(0.18 * env_b * big, 0.96, 0.0)
				var cast_arm: Node3D = arm_r if h_side > 0.0 else arm_l
				var back_arm: Node3D = arm_l if h_side > 0.0 else arm_r
				if cast_arm:
					cast_arm.rotation_degrees = Vector3(0.0, 16.0 * h_side * env_b, 38.0 * env_b * big)
				if back_arm:
					back_arm.rotation_degrees = Vector3(0.0, -28.0 * h_side * env_b, -18.0 * env_b)
				if wing_l:
					wing_l.rotation_degrees = Vector3(16.0 * env_b, -28.0 * env_b * big, 18.0 * env_b)
				if wing_r:
					wing_r.rotation_degrees = Vector3(-16.0 * env_b, 28.0 * env_b * big, 18.0 * env_b)

		"cast_grip":
			if body:
				var env_g := sin(prog * PI)
				u_node.position.y = base_elev + 0.32 * env_g
				body.rotation = Vector3(0.0, 0.0, deg_to_rad(14.0 * env_g))
				if arm_l:
					arm_l.rotation_degrees = Vector3(0.0, -18.0 * env_g, 68.0 * env_g)
				if arm_r:
					arm_r.rotation_degrees = Vector3(0.0, 18.0 * env_g, 68.0 * env_g)
				if wing_l:
					wing_l.rotation_degrees = Vector3(22.0 * env_g, -34.0 * env_g, 24.0 * env_g)
				if wing_r:
					wing_r.rotation_degrees = Vector3(-22.0 * env_g, 34.0 * env_g, 24.0 * env_g)

		"immob_wave", "spawn", "cast_assim":
			var env_w := sin(prog * PI)
			var lift_h := 1.05 if mkind == "immob_wave" else 0.45
			u_node.position.y = base_elev + lift_h * env_w
			if body:
				body.rotation = Vector3(0.0, 0.0, deg_to_rad(20.0 * env_w))
				if wing_l:
					wing_l.rotation_degrees = Vector3(32.0 * env_w, -54.0 * env_w, 34.0 * env_w)
				if wing_r:
					wing_r.rotation_degrees = Vector3(-32.0 * env_w, 54.0 * env_w, 34.0 * env_w)
				if arm_l:
					arm_l.rotation_degrees = Vector3(18.0 * env_w, -52.0 * env_w, 42.0 * env_w)
				if arm_r:
					arm_r.rotation_degrees = Vector3(-18.0 * env_w, 52.0 * env_w, 42.0 * env_w)

func _sync_vaelis_crowd_control(u_node: Node3D, u: Dictionary, u_tag: int) -> void:
	var gripped: bool = int(u.get("crushing_grip_until", 0)) > SimEngine.tick
	var immob: bool = int(u.get("vaelis_immob_until", 0)) > SimEngine.tick
	var cage := u_node.get_node_or_null("VaelisStasisFX") as Node3D
	if not gripped and not immob:
		if cage and cage.visible:
			cage.hide()
			if str(u.get("unit_type", "")) not in ["dusk_harrier", "captain_vale", "commander_rook", "engineer_holt", "doctor_aster"]:
				u_node.rotation.z = 0.0
		return
	if cage == null:
		cage = Node3D.new()
		cage.name = "VaelisStasisFX"
		var c_mat := Models.mat("vaelis_cc_ring", Color("#d946ef"), Color("#a21caf"), 2.6, 0.0, 0.2, 0.78)
		var rad := clampf(float(u.get("radius", 1.0)) * 1.15, 0.75, 2.8)
		var r1 := Models.ring(cage, rad * 0.84, rad, c_mat, Vector3(0.0, 0.65, 0.0), Vector3(16.0, 0.0, -14.0))
		r1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var r2 := Models.ring(cage, rad * 0.72, rad * 0.88, c_mat, Vector3(0.0, 1.15, 0.0), Vector3(-18.0, 0.0, 16.0))
		r2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		u_node.add_child(cage)
	cage.show()
	cage.rotation.y = anim_time * (5.2 if gripped else 2.6) + float(u_tag)
	if gripped:
		u_node.position.y += 1.35 + 0.18 * sin(anim_time * 7.5 + float(u_tag))
		u_node.rotation.z = 0.20 * sin(anim_time * 5.4 + float(u_tag))

# ---------------------------------------------------------------------------
# Stationary Subterranean Vault Borer (Void Thrasher) — Crater & Body Sync
# ---------------------------------------------------------------------------
func _render_vault_borer_ability(unit: Dictionary, ability: String, p: Vector2) -> void:
	var u_tag := int(unit.get("tag", 0))
	var b_pos: Vector2 = unit.get("pos", p)
	if ability == "vault_borer_emerge":
		_borer_motions[u_tag] = {"kind": "emerge", "start": anim_time, "duration": 0.90}
		if _skip_transient_fx() or not _effect_near_view(b_pos) or not SimEngine.can_see_position(_viewing_player, b_pos):
			return
		var g := Vector3(b_pos.x, SimEngine.get_elevation_at(b_pos), b_pos.y)
		_spawn_burst(g + Vector3.UP * 1.15, Color(1.0, 0.44, 0.08, 0.96), 2.35, 0.55, 2.8, Vector3.UP * 1.6, true)
		_spawn_burst(g + Vector3.UP * 2.10, Color(0.76, 0.32, 0.98, 0.88), 1.45, 0.48, 2.4, Vector3.UP * 2.1, true)
		_spawn_psionic_ring(g + Vector3.UP * 0.18, Color(1.0, 0.52, 0.12, 0.94), 1.45, 1.85, 0.58, 3.4)
		_spawn_psionic_ring(g + Vector3.UP * 0.24, Color(1.0, 0.82, 0.28, 0.88), 0.90, 1.24, 0.46, 2.8)
		for i in range(8):
			var ang := TAU * float(i) / 8.0 + float(u_tag)
			_spawn_burst(g + Vector3.UP * 0.55, Color(1.0, 0.56, 0.14, 0.92), 0.28, 0.52, 0.45,
				Vector3(cos(ang) * 5.2, 2.4 + float(i % 3) * 0.9, sin(ang) * 5.2), true)
	elif ability == "vault_borer_blast_cast":
		if not _borer_motions.has(u_tag) or str(_borer_motions[u_tag].get("kind", "")) != "emerge":
			_borer_motions[u_tag] = {"kind": "blast", "start": anim_time, "duration": 0.82}
		if _skip_transient_fx() or not _effect_near_view(b_pos) or not SimEngine.can_see_position(_viewing_player, b_pos):
			return
		var g_cast := Vector3(b_pos.x, SimEngine.get_elevation_at(b_pos), b_pos.y)
		var fallback_muzzle := g_cast + Vector3.UP * 3.15
		var muzzle := _model_anchor(u_tag, "Muzzle_Blast", fallback_muzzle)
		_spawn_burst(muzzle, Color(0.92, 0.48, 1.0, 0.95), 0.95, 0.28, 2.35, Vector3.UP * 0.6, true)
		_spawn_psionic_ring(g_cast + Vector3.UP * 0.20, Color(1.0, 0.48, 0.10, 0.86), 1.65, 2.05, 0.36, 2.3)

func _sync_vault_borer_state(u_node: Node3D, u: Dictionary, u_tag: int) -> void:
	var rig_root := u_node.get_node_or_null("AttackModel") as Node3D
	if rig_root == null:
		rig_root = u_node

	# 1. Keep the molten ground crater fixed in world orientation even when upper torso aims at targets
	var crater := rig_root.get_node_or_null("FissureCrater") as Node3D
	if crater:
		crater.rotation.y = -u_node.rotation.y
		var c_light := crater.get_node_or_null("CraterLight") as OmniLight3D
		if c_light:
			c_light.light_energy = 1.60 + 0.32 * sin(anim_time * 4.3 + float(u_tag))
		var outer_rim := crater.get_node_or_null("OuterRim") as Node3D
		if outer_rim:
			var s_out := 1.0 + 0.032 * sin(anim_time * 3.6 + float(u_tag))
			outer_rim.scale = Vector3(s_out, 1.0, s_out)
		var inner_rim := crater.get_node_or_null("InnerRim") as Node3D
		if inner_rim:
			var s_in := 1.0 + 0.055 * cos(anim_time * 5.1 + float(u_tag))
			inner_rim.scale = Vector3(s_in, 1.0, s_in)

	var body := rig_root.get_node_or_null("ThrasherBody") as Node3D
	if body == null:
		return
	var head := body.get_node_or_null("HeadCrest") as Node3D
	var arm_l := body.get_node_or_null("ForelimbLeft") as Node3D
	var arm_r := body.get_node_or_null("ForelimbRight") as Node3D
	var fore_l := arm_l.get_node_or_null("Forearm") as Node3D if arm_l else null
	var fore_r := arm_r.get_node_or_null("Forearm") as Node3D if arm_r else null
	var mand_l := head.get_node_or_null("MandibleLeft") as Node3D if head else null
	var mand_r := head.get_node_or_null("MandibleRight") as Node3D if head else null
	var maw_core := head.get_node_or_null("MawCore") as Node3D if head else null

	# 2. Baseline subterranean breathing, mandible flex & arachnid dorsal-leg ripple
	var t_phase := anim_time * 2.25 + float(u_tag) * 0.7
	var breath := sin(t_phase)
	body.position = Vector3(0.0, 0.07 * breath, 0.0)
	body.rotation_degrees = Vector3(0.0, 2.2 * sin(t_phase * 0.65), -2.8 + 2.4 * breath)

	if head:
		head.rotation_degrees = Vector3(0.0, 0.0, 3.8 * sin(t_phase - 0.5))
	if mand_l and mand_r:
		var m_flare := 6.5 + 5.0 * sin(anim_time * 3.4 + float(u_tag))
		mand_l.rotation_degrees = Vector3(-m_flare, 0.0, 3.0 * breath)
		mand_r.rotation_degrees = Vector3(m_flare, 0.0, 3.0 * breath)
	if maw_core:
		var maw_s := 0.88 + 0.16 * (0.5 + 0.5 * sin(anim_time * 6.4 + float(u_tag)))
		maw_core.scale = Vector3(0.95, 1.10, 0.85) * maw_s

	if arm_l and arm_r:
		var sway := 4.5 * sin(t_phase + 0.8)
		arm_l.rotation_degrees = Vector3(-sway * 0.6, -sway, 3.5 * breath)
		arm_r.rotation_degrees = Vector3(sway * 0.6, sway, 3.5 * breath)
	if fore_l and fore_r:
		var grip := 4.0 * cos(t_phase * 1.2)
		fore_l.rotation_degrees = Vector3(0.0, -grip, grip * 0.6)
		fore_r.rotation_degrees = Vector3(0.0, grip, grip * 0.6)

	for d_i in range(4):
		var d_leg := body.get_node_or_null("DorsalLeg_%d" % d_i) as Node3D
		if d_leg:
			var side_sign := -1.0 if (d_i % 2 == 0) else 1.0
			var twitch := sin(anim_time * (2.9 + float(d_i) * 0.35) + float(d_i) * 1.45 + float(u_tag))
			d_leg.rotation_degrees = Vector3(side_sign * 5.8 * twitch, side_sign * -4.2 * cos(t_phase + float(d_i)), 4.6 * twitch)

	# 3. Check active blast heave from either transient motion or freshly-launched pending storm blast
	var blast_prog := -1.0
	var flight_ticks := float(SimEngine.CoopMission.BORER_WARNING_SECONDS * SimEngine.TICK_RATE)
	for blast in SimEngine.pending_borer_blasts():
		if int(blast.get("source", {}).get("tag", 0)) == u_tag:
			var ticks_since_launch := flight_ticks - float(int(blast.starts) - SimEngine.tick)
			if ticks_since_launch >= 0.0 and ticks_since_launch <= 0.85 * float(SimEngine.TICK_RATE):
				blast_prog = clampf(ticks_since_launch / (0.85 * float(SimEngine.TICK_RATE)), 0.0, 1.0)
				break

	if _borer_motions.has(u_tag):
		var m: Dictionary = _borer_motions[u_tag]
		var dur := maxf(0.08, float(m.get("duration", 0.8)))
		var mkind := str(m.get("kind", ""))
		var prog := 1.0 if (SimEngine.paused and mkind == "emerge") else (0.42 if SimEngine.paused else clampf((anim_time - float(m.get("start", 0.0))) / dur, 0.0, 1.0))
		if not SimEngine.paused and prog >= 1.0:
			_borer_motions.erase(u_tag)
		elif mkind == "emerge" and prog < 1.0:
			var rise := smoothstep(0.0, 0.78, prog)
			var settle := sin(clampf((prog - 0.65) / 0.35, 0.0, 1.0) * PI) * 0.22
			body.position.y = lerpf(-3.25, 0.0, rise) + settle
			body.rotation_degrees.z = lerpf(16.0, -4.0, rise)
			if arm_l and arm_r:
				var slam := sin(prog * PI) * 26.0
				arm_l.rotation_degrees = Vector3(-slam * 0.7, -slam * 0.5, slam)
				arm_r.rotation_degrees = Vector3(slam * 0.7, slam * 0.5, slam)
			return
		elif mkind == "blast":
			blast_prog = maxf(blast_prog, prog)

	if blast_prog >= 0.0:
		# Rear horned crest back (0..0.32), then violently lunge & slam giant scythe-arms onto crater rim (0.32..0.72), then recover!
		var coil := sin(clampf(blast_prog / 0.34, 0.0, 1.0) * PI * 0.5) if blast_prog < 0.34 else 0.0
		var strike := sin(clampf((blast_prog - 0.28) / 0.52, 0.0, 1.0) * PI) if blast_prog >= 0.28 else 0.0
		body.position.y += 0.24 * coil - 0.18 * strike
		body.rotation_degrees.z = 18.0 * coil - 19.0 * strike
		if head:
			head.rotation_degrees.z = 14.0 * coil - 16.0 * strike
		if mand_l and mand_r:
			var roar_open := 18.0 * maxf(coil, strike)
			mand_l.rotation_degrees = Vector3(-roar_open, -roar_open * 0.4, 8.0 * strike)
			mand_r.rotation_degrees = Vector3(roar_open, roar_open * 0.4, 8.0 * strike)
		if maw_core:
			maw_core.scale = Vector3(1.45, 1.55, 1.35) * (1.0 + 0.45 * maxf(coil, strike))
		if arm_l and arm_r:
			arm_l.rotation_degrees = Vector3(-(18.0 * coil - 22.0 * strike), -(14.0 * coil - 16.0 * strike), 24.0 * coil - 26.0 * strike)
			arm_r.rotation_degrees = Vector3((18.0 * coil - 22.0 * strike), (14.0 * coil - 16.0 * strike), 24.0 * coil - 26.0 * strike)
		for d_j in range(4):
			var dl := body.get_node_or_null("DorsalLeg_%d" % d_j) as Node3D
			if dl:
				var sgn := -1.0 if (d_j % 2 == 0) else 1.0
				dl.rotation_degrees += Vector3(sgn * 16.0 * strike, 0.0, 14.0 * coil - 18.0 * strike)

func _sync_flagship_starfall_state(u_node: Node3D, u: Dictionary, u_tag: int, moving: bool) -> void:
	var rig_root := u_node.get_node_or_null("AttackModel") as Node3D
	if rig_root == null:
		rig_root = u_node
	var hull := rig_root.get_node_or_null("StarfallHull") as Node3D
	if hull == null:
		return

	var afterburners := int(u.get("afterburners_until", 0)) > SimEngine.tick
	var charging_nova := u.has("dread_beam")
	var phase := anim_time * 1.45 + float(u_tag) * 0.6

	# Heavy capital-ship hover float & slight forward pitch under thrust
	hull.position.y = 0.85 + 0.14 * sin(phase)
	var pitch_deg := (-2.6 if afterburners else (-1.4 if moving else 0.6 * sin(phase * 0.8)))
	var roll_deg := 1.5 * cos(phase * 0.72)
	hull.rotation_degrees = Vector3(roll_deg, 0.0, pitch_deg)

	# Spin embedded wing VTOL repulsor turbines
	var spin_rate := 5.8 if afterburners else 2.8
	for t_name in ["MainWingLeft/TurbineLeft", "MainWingRight/TurbineRight"]:
		var turb := hull.get_node_or_null(t_name) as Node3D
		if turb:
			turb.rotation.y = anim_time * spin_rate

	# Pulse 4 stern blue ion engine plumes (flare long & intense during Afterburners!)
	var base_thrust := 1.62 if afterburners else (1.16 if moving else 0.86)
	for e_i in range(4):
		var plume := hull.get_node_or_null("EnginePlume_%d" % e_i) as Node3D
		if plume:
			var flicker := 1.0 + 0.11 * sin(anim_time * (28.0 + float(e_i) * 3.7) + float(u_tag))
			var s_len := base_thrust * flicker
			var s_rad := (1.18 if afterburners else 1.0) * (0.94 + 0.08 * flicker)
			plume.scale = Vector3(s_len, s_rad, s_rad)

	# Charge hammerhead bow Nova Cannon core when channeling dreadnought_beam
	var nova := hull.get_node_or_null("NovaCore") as Node3D
	if nova:
		var n_scale := (1.85 + 0.35 * sin(anim_time * 24.0)) if charging_nova else (0.92 + 0.08 * sin(anim_time * 4.0))
		nova.scale = Vector3(0.85, 1.0, 1.0) * n_scale

func _sync_hybrid_state(u_node: Node3D, u: Dictionary, u_tag: int, moving: bool) -> void:
	var rig_root := u_node.get_node_or_null("AttackModel") as Node3D
	if rig_root == null:
		rig_root = u_node
	var ut := str(u.get("unit_type", ""))
	var phase := anim_time * 2.4 + float(u_tag) * 0.83
	var blade_rig: Dictionary = u_node.get_meta("blade_rig", {})
	var melee_active := not blade_rig.is_empty() and bool(blade_rig.get("active", false))
	var atk_age := anim_time - float(u_node.get_meta("attack_time", -100.0))

	# 1. Ground Melee Hybrids: Rift Behemoth & Rift Reaver
	if ut in ["rift_behemoth", "rift_reaver"]:
		var body := rig_root.get_node_or_null("BodyPivot") as Node3D
		var leg_l := rig_root.get_node_or_null("LegLeft") as Node3D
		var leg_r := rig_root.get_node_or_null("LegRight") as Node3D
		var is_beh := ut == "rift_behemoth"
		var base_y := 2.38 if is_beh else 1.98

		if moving:
			var stride_rate := 6.8 if is_beh else 8.4
			var w_phase := anim_time * stride_rate + float(u_tag) * 0.7
			var swing := sin(w_phase) * (24.0 if is_beh else 28.0)
			if leg_l:
				leg_l.rotation_degrees = Vector3(0.0, 0.0, swing)
			if leg_r:
				leg_r.rotation_degrees = Vector3(0.0, 0.0, -swing)
			if body:
				body.position.y = base_y + absf(cos(w_phase)) * (0.20 if is_beh else 0.16)
				if not melee_active:
					body.rotation_degrees = Vector3(sin(w_phase) * 3.5, -sin(w_phase) * 5.0, -7.5)
		else:
			if leg_l:
				leg_l.rotation_degrees = leg_l.rotation_degrees.lerp(Vector3.ZERO, 0.2)
			if leg_r:
				leg_r.rotation_degrees = leg_r.rotation_degrees.lerp(Vector3.ZERO, 0.2)
			if body:
				body.position.y = base_y + 0.08 * sin(phase)
				if not melee_active:
					body.rotation_degrees = Vector3(0.0, 2.2 * sin(phase * 0.7), -2.5 + 1.6 * cos(phase))

		if body and not melee_active:
			for s_i in range(2):
				var sgn := -1.0 if s_i == 0 else 1.0
				var s_name := "Left" if s_i == 0 else "Right"
				var arm := body.get_node_or_null("Arm" + s_name) as Node3D
				var in_arm := body.get_node_or_null("InnerArm" + s_name) as Node3D
				var sway := sin(phase * (2.2 if moving else 1.0) + sgn * 1.1)
				if arm:
					arm.rotation_degrees = Vector3(sgn * 4.5 * sway, sgn * -6.0 * sway, (10.0 if moving else 4.0) * sway)
				if in_arm:
					in_arm.rotation_degrees = Vector3(0.0, sgn * 8.0 * cos(phase * 1.3), 6.0 * sway)

		if is_beh and body:
			# Undulate the Behemoth's 4 seamlessly-jointed red-tipped dorsal whip tendrils & pulse cyclops eye flare!
			for s_i in range(2):
				var sgn := -1.0 if s_i == 0 else 1.0
				var s_name := "Left" if s_i == 0 else "Right"
				var whip := body.get_node_or_null("Tendril" + s_name) as Node3D
				if whip:
					whip.rotation_degrees = Vector3(
						0.0,
						sgn * (72.0 + 12.0 * sin(phase * 1.45 + sgn)),
						26.0 + 9.0 * cos(phase * 1.25)
					)
					var mid := whip.get_node_or_null("Mid") as Node3D
					if mid:
						mid.rotation_degrees = Vector3(
							0.0,
							sgn * (-18.0 + 15.0 * sin(phase * 1.85 - 0.8 + sgn)),
							-14.0 + 11.0 * cos(phase * 1.6 - 0.6)
						)
						var tip_w := mid.get_node_or_null("Tip") as Node3D
						if tip_w:
							tip_w.rotation_degrees = Vector3(
								0.0,
								sgn * (-14.0 + 18.0 * sin(phase * 2.1 - 1.5 + sgn)),
								18.0 + 12.0 * cos(phase * 1.9 - 1.2)
							)
				var low_w := body.get_node_or_null("LowerTendril" + s_name) as Node3D
				if low_w:
					low_w.rotation_degrees = Vector3(0.0, sgn * (78.0 + 11.0 * sin(phase * 1.7 + sgn)), -6.0 + 7.0 * cos(phase * 1.4))
			var flare := body.get_node_or_null("Head/EyeFlare") as Node3D
			if flare:
				var f_pulse := 1.0 + (0.42 if melee_active else 0.15 * sin(anim_time * 9.5 + float(u_tag)))
				flare.scale = Vector3(1.0, f_pulse, 0.92 + 0.22 * f_pulse)
		elif body:
			# Sway the Reaver's heavy counterbalance tail & hanging dreadlock nerve cords
			var tail := body.get_node_or_null("Tail") as Node3D
			if tail:
				tail.rotation_degrees = Vector3(0.0, 12.0 * sin(phase * (2.4 if moving else 1.1)), 4.0 * cos(phase))
			var head := body.get_node_or_null("Head") as Node3D
			if head:
				for c_i in range(6):
					var cord := head.get_node_or_null("Cord_%d" % c_i) as Node3D
					if cord:
						var c_side := -1.0 if (c_i % 2 == 0) else 1.0
						cord.rotation_degrees.z = 12.0 + float(c_i) * 1.5 + 7.0 * sin(phase * 1.8 + float(c_i) * 0.9)
						cord.rotation_degrees.x = c_side * (-8.0 + 5.0 * cos(phase * 1.5 + float(c_i)))
		return

	# 2. Levitating Psionic Hybrids: Rift Dominator & Rift Destroyer (Image 2 writhing energy tentacles!)
	if ut in ["rift_dominator", "rift_destroyer"]:
		var is_major := ut == "rift_dominator"
		var s := 1.24 if is_major else 0.96
		var hover := rig_root.get_node_or_null("HoverPivot") as Node3D
		var aura := rig_root.get_node_or_null("GroundAura") as Node3D
		var casting := atk_age >= 0.0 and atk_age < 0.38
		if aura:
			aura.rotation.y = anim_time * (2.1 if is_major else 2.6)
			var a_pulse := 1.0 + 0.08 * sin(phase * 1.8) + (0.22 if casting else 0.0)
			aura.scale = Vector3(a_pulse, 1.0, a_pulse)
		if hover == null:
			return
		hover.position.y = (0.85 + 0.18 * sin(phase * 1.15)) * s
		hover.rotation_degrees = Vector3(
			2.8 * cos(phase * 0.85),
			0.0,
			(-9.5 if moving else -2.5) + (-6.0 if casting else 1.8 * sin(phase * 0.9))
		)
		for s_i in range(2):
			var sgn := -1.0 if s_i == 0 else 1.0
			var s_name := "Left" if s_i == 0 else "Right"
			var arm := hover.get_node_or_null("Arm" + s_name) as Node3D
			if arm:
				var cast_lift := 1.0 - clampf(atk_age / 0.38, 0.0, 1.0) if casting else 0.0
				arm.rotation_degrees = Vector3(
					sgn * (-6.0 * sin(phase) - 18.0 * cast_lift),
					sgn * (-14.0 * cast_lift),
					-22.0 * cast_lift + 4.5 * cos(phase + sgn)
				)
		# Flowing S-wave writhing across all 4 multi-segment glowing psionic energy tentacles!
		var wave_speed := (4.8 if casting else 2.75)
		for t_i in range(4):
			var side := -1.0 if (t_i % 2 == 0) else 1.0
			var upper := t_i < 2
			var t_node := hover.get_node_or_null("Tentacle_%d" % t_i) as Node3D
			if t_node == null:
				continue
			var t_phase := anim_time * wave_speed + float(u_tag) * 0.9 + float(t_i) * 1.15
			t_node.rotation_degrees = Vector3(
				0.0,
				side * ((64.0 if upper else 48.0) + 14.0 * sin(t_phase)),
				(20.0 if upper else -10.0) + 10.0 * cos(t_phase * 0.85)
			)
			var cur: Node3D = t_node
			for seg_i in range(5 if is_major else 4):
				var seg := cur.get_node_or_null("Seg_%d" % seg_i) as Node3D
				if seg == null:
					break
				if seg_i > 0:
					var lag := t_phase - float(seg_i) * 0.82
					seg.rotation_degrees = Vector3(
						0.0,
						side * 19.0 * sin(lag),
						14.0 * cos(lag * 0.92)
					)
				cur = seg
		return

	# 3. Airborne Void-Winged Hybrid Sovereign: Rift Nemesis
	if ut == "rift_nemesis":
		var flight := rig_root.get_node_or_null("FlightRig") as Node3D
		if flight == null:
			return
		var flap_phase := anim_time * (5.6 if moving else 3.6) + float(u_tag) * 0.7
		flight.position.y = 0.65 + 0.18 * sin(flap_phase)
		flight.rotation_degrees = Vector3(3.0 * cos(flap_phase * 0.6), 0.0, -7.0 if moving else -2.0)
		for w_i in range(2):
			var sgn := -1.0 if w_i == 0 else 1.0
			var wing := flight.get_node_or_null("Wing" + ("Left" if w_i == 0 else "Right")) as Node3D
			if wing:
				wing.rotation_degrees = Vector3(sgn * 18.0 * sin(flap_phase), sgn * -5.0 * cos(flap_phase), 0.0)
		for t_i in range(2):
			var side := -1.0 if t_i == 0 else 1.0
			var t_node := flight.get_node_or_null("Tentacle_%d" % t_i) as Node3D
			if t_node == null:
				continue
			var cur_n: Node3D = t_node
			for seg_i in range(3):
				var seg_n := cur_n.get_node_or_null("Seg_%d" % seg_i) as Node3D
				if seg_n == null:
					break
				var lag_n := flap_phase * 0.9 - float(seg_i) * 0.85 + float(t_i)
				seg_n.rotation_degrees = Vector3(0.0, side * 18.0 * sin(lag_n), 13.0 * cos(lag_n))
				cur_n = seg_n

# ---------------------------------------------------------------------------
# Worker Mineral Harvesting Sparks — Single-Draw MultiMesh Ballistic Emitter
# ---------------------------------------------------------------------------
func visible_mineral_spark_count() -> int:
	if _mineral_spark_batch == null or _mineral_spark_batch.multimesh == null:
		return 0
	return _mineral_spark_batch.multimesh.visible_instance_count

func _active_crystal_patch(u: Dictionary) -> Dictionary:
	if bool(u.get("gas_extracting", false)) or int(u.get("cargo_amount", 0)) > 0:
		return {}
	if float(u.get("harvest_timer", 0.0)) <= 0.0:
		return {}
	var orders: Array = u.get("orders", [])
	if orders.is_empty() or str(orders[0].get("type", "")) != "harvest":
		return {}
	var src_tag := int(u.get("mining_source_tag", 0))
	if src_tag <= 0:
		src_tag = int(orders[0].get("target_tag", u.get("harvest_target_tag", 0)))
	var patch: Dictionary = SimEngine.resources.get(src_tag, {})
	if patch.is_empty() or str(patch.get("resource_type", "")) != "crystal_field" or not SimEngine.deposit_present(patch):
		return {}
	var u_pos: Vector2 = u.get("pos", Vector2.ZERO)
	var p_pos: Vector2 = patch.get("pos", u_pos)
	var reach := float(u.get("radius", 0.55)) + float(patch.get("radius", 1.8)) + 1.55
	if u_pos.distance_squared_to(p_pos) > reach * reach:
		return {}
	return patch

func _active_construction_site(u: Dictionary) -> Dictionary:
	if u.has("construction_hop") or u.get("burrowed", false) or float(u.get("hp", 0.0)) <= 0.0:
		return {}
	var orders: Array = u.get("orders", [])
	if orders.is_empty():
		return {}
	var ord: Dictionary = orders[0]
	var otype := str(ord.get("type", ""))
	if otype == "build":
		var site_tag := int(ord.get("structure_tag", 0))
		if site_tag <= 0:
			return {}
		var site: Dictionary = SimEngine.units.get(site_tag, {})
		if site.is_empty() or not bool(site.get("is_structure", false)) or float(site.get("build_progress", 1.0)) >= 1.0 or bool(site.get("auto_summon", false)):
			return {}
		if int(u.get("construction_roof_tag", 0)) == site_tag:
			return site
		var edge_d := (u.pos as Vector2).distance_to(site.pos) - float(u.get("radius", 0.5)) - float(site.get("radius", 2.0))
		return site if edge_d <= SimEngine.CONSTRUCTION_WORK_REACH + 0.15 else {}
	elif otype == "repair":
		var rep_tag := int(ord.get("target_tag", 0))
		var rep_site: Dictionary = SimEngine.units.get(rep_tag, {})
		if rep_site.is_empty() or not bool(rep_site.get("is_structure", false)) or float(rep_site.get("hp", 0.0)) >= float(rep_site.get("max_hp", 0.0)):
			return {}
		var rep_edge := (u.pos as Vector2).distance_to(rep_site.pos) - float(u.get("radius", 0.5)) - float(rep_site.get("radius", 2.0))
		return rep_site if rep_edge <= 1.25 else {}
	return {}

func _emit_mineral_harvest_sparks(u: Dictionary, u_tag: int, elev: float) -> void:
	var patch := _active_crystal_patch(u)
	var site := {} if not patch.is_empty() else _active_construction_site(u)
	if patch.is_empty() and site.is_empty():
		_mineral_spark_emit_at.erase(u_tag)
		return

	var u_pos: Vector2 = u.pos
	var phase := anim_time * 14.0 + float(u_tag) * 1.73
	var u_rad := float(u.get("radius", 0.5))
	var ut := str(u.get("unit_type", "pioneer"))
	var rich := false
	var to_target: Vector2
	var contact_3d: Vector3
	var tool_3d: Vector3
	var floor_y: float

	if not patch.is_empty():
		var p_pos: Vector2 = patch.pos
		to_target = (p_pos - u_pos).normalized() if p_pos.distance_squared_to(u_pos) > 0.001 else Vector2.from_angle(float(u.get("facing", 0.0)))
		var tangent := Vector2(-to_target.y, to_target.x)
		var sweep := sin(phase) * 0.28
		rich = bool(patch.get("rich", false))
		var p_rad := float(patch.get("radius", 1.8))
		# Anchor the cutting point directly on the crystal cluster's near facet facing the worker!
		var contact_2d := p_pos - to_target * (p_rad * 0.50) + tangent * sweep
		floor_y = maxf(elev, SimEngine.get_elevation_at(contact_2d))
		contact_3d = Vector3(contact_2d.x, floor_y + 0.72 + 0.16 * cos(phase * 1.25), contact_2d.y)
		var tool_2d := u_pos + to_target * (u_rad * 0.82) + tangent * (sweep * 0.25)
		tool_3d = Vector3(tool_2d.x, elev + 0.74, tool_2d.y)
	else:
		var s_pos: Vector2 = site.pos
		var s_rad := float(site.get("radius", 2.0))
		var on_roof := int(u.get("construction_roof_tag", 0)) == int(site.get("tag", -1))
		var sweep_c := sin(phase) * 0.32
		if on_roof:
			# Pioneer perched on the rising structure roof welds downward onto the deck plates!
			to_target = Vector2.from_angle(float(u.get("facing", 0.0)))
			var r_tan := Vector2(-to_target.y, to_target.x)
			var roof_contact_2d := u_pos + to_target * (u_rad + 0.44) + r_tan * sweep_c
			floor_y = elev
			contact_3d = Vector3(roof_contact_2d.x, elev + 0.16 + 0.08 * absf(cos(phase * 1.2)), roof_contact_2d.y)
			var r_tool_2d := u_pos + to_target * (u_rad * 0.82) + r_tan * (sweep_c * 0.25)
			tool_3d = Vector3(r_tool_2d.x, elev + 0.68, r_tool_2d.y)
		else:
			# Worker on the perimeter welds across the rising structure's outer armor plates!
			to_target = (s_pos - u_pos).normalized() if s_pos.distance_squared_to(u_pos) > 0.001 else Vector2.from_angle(float(u.get("facing", 0.0)))
			var w_tan := Vector2(-to_target.y, to_target.x)
			var wall_reach := clampf(u_pos.distance_to(s_pos) - s_rad * 0.72, u_rad + 0.36, u_rad + 0.94)
			var wall_2d := u_pos + to_target * wall_reach + w_tan * sweep_c
			floor_y = maxf(elev, SimEngine.get_elevation_at(wall_2d))
			var struct_top_y := SimEngine.get_elevation_at(s_pos) + maxf(0.45, SimEngine.construction_roof_height(site))
			var weld_y := clampf(elev + 0.72 + 0.18 * cos(phase * 1.25), floor_y + 0.20, maxf(floor_y + 0.24, struct_top_y - 0.06))
			contact_3d = Vector3(wall_2d.x, weld_y, wall_2d.y)
			var w_tool_2d := u_pos + to_target * (u_rad * 0.82) + w_tan * (sweep_c * 0.25)
			tool_3d = Vector3(w_tool_2d.x, elev + 0.74, w_tool_2d.y)

	var beam_col := Color(1.0, 0.68, 0.12, 0.82)
	if ut == "mote":
		beam_col = Color(0.12, 0.88, 1.0, 0.85)
	elif ut == "forager":
		beam_col = Color(0.95, 0.76, 0.18, 0.72)

	var flash_pulse := 0.5 + 0.5 * sin(anim_time * 38.0 + float(u_tag) * 3.1)
	_mineral_contact_glints.append({
		"contact": contact_3d,
		"tool": tool_3d,
		"draw_beam": ut != "forager",
		"beam_col": beam_col,
		"flash_col": Color(1.0, 0.86, 0.28, 0.92 + 0.08 * flash_pulse) if not rich else Color(1.0, 0.78, 0.16, 0.96),
		"flash_scale": 0.12 + 0.06 * flash_pulse,
	})

	if SimEngine.paused:
		var has_worker_sparks := false
		for sp in _mineral_sparks:
			if int(sp.get("worker", 0)) == u_tag:
				has_worker_sparks = true
				break
		if not has_worker_sparks:
			_mineral_spark_rng.seed = int(SimEngine.tick) * 131 + u_tag * 977
			for s_i in range(8):
				_spawn_single_mineral_spark(u_tag, contact_3d, to_target, floor_y, rich, ut, 0.03 + float(s_i) * 0.042)
		return

	var next_at := float(_mineral_spark_emit_at.get(u_tag, 0.0))
	if anim_time < next_at:
		return
	_mineral_spark_emit_at[u_tag] = anim_time + _mineral_spark_rng.randf_range(0.038, 0.066)
	var burst_count := _mineral_spark_rng.randi_range(2, 4)
	for _i in range(burst_count):
		_spawn_single_mineral_spark(u_tag, contact_3d, to_target, floor_y, rich, ut, 0.0)

func _spawn_single_mineral_spark(
	u_tag: int, origin: Vector3, to_patch: Vector2, floor_y: float,
	rich: bool, unit_type: String, pre_age: float
) -> void:
	if _mineral_sparks.size() >= MAX_MINERAL_SPARKS:
		_mineral_sparks.pop_front()
	var back_angle := (-to_patch).angle() + _mineral_spark_rng.randf_range(-1.35, 1.35)
	var h_speed := _mineral_spark_rng.randf_range(2.4, 5.8)
	var v_speed := _mineral_spark_rng.randf_range(2.6, 5.4)
	var vel := Vector3(cos(back_angle) * h_speed, v_speed, sin(back_angle) * h_speed)
	var ttl := _mineral_spark_rng.randf_range(0.24, 0.42)
	var roll := _mineral_spark_rng.randf()
	var col: Color
	if roll < 0.38:
		# Bright golden-yellow welding spark
		col = Color(1.0, 0.84, 0.16, 1.0)
	elif roll < 0.72:
		# Fiery welding orange-amber spark
		col = Color(1.0, 0.46, 0.04, 1.0)
	else:
		# Saturated glittering crystal chip (rich gold vs electric cyan)
		if rich:
			col = Color(1.0, 0.72, 0.06, 1.0)
		elif unit_type == "mote":
			col = Color(0.16, 0.92, 1.0, 1.0)
		else:
			col = Color(0.08, 0.86, 1.0, 1.0)
	var pos := origin + Vector3(
		_mineral_spark_rng.randf_range(-0.09, 0.09),
		_mineral_spark_rng.randf_range(-0.08, 0.12),
		_mineral_spark_rng.randf_range(-0.09, 0.09)
	)
	var spark := {
		"worker": u_tag,
		"pos": pos,
		"vel": vel,
		"floor_y": floor_y + 0.05,
		"age": 0.0,
		"ttl": ttl,
		"col": col,
		"width": _mineral_spark_rng.randf_range(0.046, 0.074),
		"length": _mineral_spark_rng.randf_range(0.18, 0.36),
	}
	if pre_age > 0.0:
		_step_mineral_spark_physics(spark, minf(pre_age, ttl * 0.88))
	_mineral_sparks.append(spark)

func _step_mineral_spark_physics(spark: Dictionary, dt: float) -> void:
	var pos: Vector3 = spark["pos"]
	var vel: Vector3 = spark["vel"]
	var floor_y := float(spark["floor_y"])
	vel.y -= 15.2 * dt
	pos += vel * dt
	if pos.y <= floor_y and vel.y < 0.0:
		pos.y = floor_y
		vel.y = -vel.y * 0.44
		vel.x *= 0.74
		vel.z *= 0.74
	spark["pos"] = pos
	spark["vel"] = vel
	spark["age"] = float(spark["age"]) + dt

func _ensure_mineral_spark_batch(required_count: int) -> MultiMesh:
	if _mineral_spark_mesh == null:
		_mineral_spark_mesh = BoxMesh.new()
		_mineral_spark_mesh.size = Vector3.ONE
		_mineral_spark_mat = StandardMaterial3D.new()
		_mineral_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mineral_spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mineral_spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		_mineral_spark_mat.vertex_color_use_as_albedo = true
		_mineral_spark_mat.vertex_color_is_srgb = true
		_mineral_spark_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _mineral_spark_batch == null or not is_instance_valid(_mineral_spark_batch):
		_mineral_spark_batch = MultiMeshInstance3D.new()
		_mineral_spark_batch.name = "MineralHarvestSparks"
		_mineral_spark_batch.material_override = _mineral_spark_mat
		_mineral_spark_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mm_new := MultiMesh.new()
		mm_new.transform_format = MultiMesh.TRANSFORM_3D
		mm_new.use_colors = true
		mm_new.mesh = _mineral_spark_mesh
		mm_new.instance_count = maxi(128, required_count)
		mm_new.visible_instance_count = 0
		_mineral_spark_batch.multimesh = mm_new
		fx_root.add_child(_mineral_spark_batch)
	var mm := _mineral_spark_batch.multimesh
	if mm.instance_count < required_count:
		mm.instance_count = maxi(128, int(pow(2.0, ceil(log(float(required_count)) / log(2.0)))))
	return mm

func _sync_mineral_sparks(delta: float) -> void:
	if not SimEngine.paused and delta > 0.0:
		var sim_dt := delta * clampf(SimEngine.sim_speed, 0.5, 4.0)
		for i in range(_mineral_sparks.size() - 1, -1, -1):
			var sp: Dictionary = _mineral_sparks[i]
			_step_mineral_spark_physics(sp, sim_dt)
			if float(sp["age"]) >= float(sp["ttl"]):
				_mineral_sparks.remove_at(i)

	var total_needed := _mineral_sparks.size() + _mineral_contact_glints.size() * 2
	if total_needed <= 0:
		if _mineral_spark_batch != null and is_instance_valid(_mineral_spark_batch) and _mineral_spark_batch.multimesh != null:
			_mineral_spark_batch.multimesh.visible_instance_count = 0
		return

	var mm := _ensure_mineral_spark_batch(total_needed)
	var cursor := 0

	# 1. Cutter-to-crystal contact beams & hot impact glints
	for glint in _mineral_contact_glints:
		var c_pos: Vector3 = glint["contact"]
		var t_pos: Vector3 = glint["tool"]
		var span := t_pos.distance_to(c_pos)
		if bool(glint.get("draw_beam", true)) and span > 0.04:
			var b_dir := (c_pos - t_pos) / span
			var b_up := Vector3.RIGHT if absf(b_dir.y) > 0.96 else Vector3.UP
			var b_x := b_up.cross(b_dir).normalized()
			var b_y := b_dir.cross(b_x).normalized()
			var beam_basis := Basis(b_x * 0.042, b_y * 0.042, b_dir * span)
			mm.set_instance_transform(cursor, Transform3D(beam_basis, (t_pos + c_pos) * 0.5))
			mm.set_instance_color(cursor, glint["beam_col"])
			cursor += 1
		var fs := float(glint["flash_scale"])
		var flash_basis := Basis.from_scale(Vector3(fs, fs, fs)).rotated(Vector3.UP, anim_time * 9.0)
		mm.set_instance_transform(cursor, Transform3D(flash_basis, c_pos))
		mm.set_instance_color(cursor, glint["flash_col"])
		cursor += 1

	# 2. Ballistic velocity-aligned flying sparks
	for sp in _mineral_sparks:
		var t := clampf(float(sp["age"]) / maxf(0.01, float(sp["ttl"])), 0.0, 1.0)
		var fade := 1.0 - t * t
		var vel: Vector3 = sp["vel"]
		var speed := vel.length()
		var dir := (vel / speed) if speed > 0.05 else Vector3.UP
		var up_ref := Vector3.RIGHT if absf(dir.y) > 0.96 else Vector3.UP
		var sx := up_ref.cross(dir).normalized()
		var sy := dir.cross(sx).normalized()
		var w := float(sp["width"]) * (1.0 - 0.45 * t)
		var l := float(sp["length"]) * clampf(0.55 + speed * 0.14, 0.45, 1.35) * (1.0 - 0.35 * t)
		var spark_basis := Basis(sx * w, sy * w, dir * l)
		mm.set_instance_transform(cursor, Transform3D(spark_basis, sp["pos"]))
		var col: Color = sp["col"]
		mm.set_instance_color(cursor, Color(col.r, col.g, col.b, col.a * fade))
		cursor += 1

	mm.visible_instance_count = cursor

# ---------------------------------------------------------------------------
# Projection helpers
# ---------------------------------------------------------------------------
func world_to_screen(wpos: Vector2, y_offset: float = 0.0) -> Vector2:
	var elev := SimEngine.get_elevation_at(wpos) + y_offset
	return camera_3d.unproject_position(Vector3(wpos.x, elev, wpos.y))

func screen_to_world(spos: Vector2) -> Vector2:
	var orig := camera_3d.project_ray_origin(spos)
	var dir := camera_3d.project_ray_normal(spos)
	if absf(dir.y) < 0.0001:
		return Vector2(orig.x, orig.z)
	if SimEngine.terrain_grid:
		var near := maxf(0.0, (8.0 - orig.y) / dir.y)
		var limit := (-8.1 - orig.y) / dir.y
		var step := 0.5 / maxf(0.5, Vector2(dir.x, dir.z).length())
		var t := near
		while t <= limit + step:
			var hit := orig + dir * t
			if hit.y <= _terrain_pick_height(Vector2(hit.x, hit.z)):
				var lo := maxf(near, t - step)
				var hi := t
				for _probe in 8:
					var middle := (lo + hi) * 0.5
					hit = orig + dir * middle
					if hit.y > _terrain_pick_height(Vector2(hit.x, hit.z)):
						lo = middle
					else:
						hi = middle
				hit = orig + dir * hi
				return Vector2(hit.x, hit.z)
			t += step
	var guess := Vector2.ZERO
	var elev := 0.0
	for _i in range(3):
		var t := (elev - orig.y) / dir.y
		var hit := orig + dir * t
		guess = Vector2(hit.x, hit.z)
		elev = SimEngine.get_elevation_at(guess)
	return guess

func _terrain_pick_height(point: Vector2) -> float:
	var height := SimEngine.get_elevation_at(point)
	return maxf(height, TerrainGrid.WATER_SURFACE) if SimEngine.is_water_at(point) else height

func clicked_surface_offset(point: Vector2) -> float:
	return _terrain_pick_height(point) - SimEngine.get_elevation_at(point) if SimEngine.terrain_grid else 0.0
