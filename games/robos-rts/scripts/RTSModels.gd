extends RefCounted

# RTSModels.gd — low-poly models for units, structures and resources.
# Shared by the world renderer and by the portrait renderer used in the HUD, so the
# portraits always match what is on the battlefield. Local +X is the facing direction.

static var _mats: Dictionary = {}
static var _model_scenes: Dictionary = {}
const BAKED_MODELS := [
	"rifleman", "pioneer", "triage_specialist", "breacher", "prospector", "ridge_scout",
	"shade_agent", "specter_academy",
	"cinder_runner", "cinder_guard", "sentinel_mine", "sentinel_mine_armed", "vortex_rover", "atlas_walker", "atlas_walker_precision",
	"ignition_core", "night_harrier", "sky_sentry", "sky_sentry_defender",
	"watchkeeper", "bastion_turret", "dreadnought", "operations_hub", "fortified_hub", "radar_beacon", "vehicle_armory",
	"howitzer", "howitzer_emplaced", "kestrel_interceptor", "kestrel_assault", "rampart_transport",
	"colony_hub", "muster_hall", "silo", "silo_retracted", "aether_tap", "workshop", "airframe_hangar",
	"field_bunker", "field_armory", "sentry_turret", "fabrication_module", "research_module",
	"forager", "skitterling", "sporeburst", "sporeburst_cocoon", "bile_crawler", "carapace_bulwark", "blight_hurler", "brood_keeper", "drift_sac", "needlewing",
	"spore_seer", "drift_hauler", "seer_cocoon", "hauler_cocoon",
	"corrosion_flyer", "brood_siege_flyer", "siege_flyer_cocoon", "greater_blight_spire", "broodling",
	"mireweaver", "locust_brooder", "locust_flying", "locust_landed", "siphon_wyrm",
	"brood_nest", "brood_pod", "brood_growth_node", "spore_tap", "spore_watch", "thorn_watch", "blight_spire", "tunnel_mouth", "brood_tunnel_worm",
	"hatchling_pool", "bile_warren",
	"concord_core", "transit_waystone", "aegis_capacitor", "twilight_array", "prism_forge", "robotics_foundry", "aegis_relay_ladder",
	"robotics_annex", "bastion_walker", "rift_engine", "mirage_adept", "mirage_shade",
	"storm_scribe", "canticle_archive", "duskblade", "veil_sanctum", "lattice_archon",
	"dawn_interceptor", "prism_ray", "horizon_lancer", "star_assembly", "fleet_spire", "fleet_carrier", "pursuit_fighter", "sunseer", "stasis_ward",
	"rupture_crawler", "rupture_cocoon",
	"brood_lair", "brood_hive", "infestation_pit", "spine_den", "adaptation_chamber", "ambusher_den", "spine_ambusher", "carapace_cavern",
	"brood_larva", "brood_egg",
	"mote", "sunblade", "skirmisher", "aegis_warden", "veilseeker", "farsight_wisp", "lumen_carrier", "spire_walker", "crownspire",
	"heartstone", "resonator", "waystone", "aegis_relay", "aether_prism",
	"propaganda_statue", "phase_barrier", "shale_barrier", "mineral_shield",
]
const LIVE_ANIMATED_MODELS := [
	"torchguard",
	"bastion_walker", "rift_engine", "mirage_adept", "storm_scribe", "duskblade", "lattice_archon",
	"rupture_crawler", "spine_ambusher", "carapace_bulwark_ladder", "mireweaver", "locust_brooder",
	"locust_flying", "locust_landed", "corrosion_flyer", "brood_siege_flyer", "siphon_wyrm", "dawn_interceptor", "prism_ray",
	"horizon_lancer", "fleet_carrier", "pursuit_fighter", "sunseer", "shade_agent", "specter_academy",
	"cinder_runner", "cinder_guard", "sentinel_mine", "sentinel_mine_armed", "vortex_rover", "atlas_walker",
	"atlas_walker_precision", "night_harrier", "sky_sentry", "sky_sentry_defender", "watchkeeper", "bastion_turret", "dreadnought",
	"operations_hub", "fortified_hub", "radar_beacon", "vehicle_armory", "ignition_core",
	"stasis_ward", "star_assembly", "fleet_spire", "matriarch_vaelis", "vault_borer", "flagship_starfall",
	"rift_reaver", "rift_destroyer", "rift_behemoth", "rift_dominator", "rift_nemesis",
]

# ---------------------------------------------------------------------------
# Palettes
# ---------------------------------------------------------------------------
const STEEL := Color("#8d98a6")
const STEEL_DARK := Color("#2c333d")
const STEEL_LIGHT := Color("#c7d0db")
const WORK_SUIT := Color("#d98a2b")
const VISOR := Color("#7dd3fc")
const VALE_GOLD := Color("#edb84f")
const HERO_BASE_MODELS := {
	"captain_vale": "rifleman",
	"shade_voss": "shade_agent",
	"shade_rook": "shade_agent",
}

const CHITIN := Color("#4b3a54")
const CHITIN_LIGHT := Color("#7b5a8c")
const CHITIN_DARK := Color("#2a2130")
const ACID := Color("#5f9a1a")

const IVORY := Color("#bdb297")
const GOLD := Color("#b68d2c")
const CRYSTAL := Color("#4fd1ff")
const GAS := Color("#28ff38")
const STONE_DARK := Color("#3a4150")

static var _shader_mats: Dictionary = {}

static func neon_gas_pool_mat(rich: bool = false) -> ShaderMaterial:
	var key := "neon_pool_rich" if rich else "neon_pool_std"
	if _shader_mats.has(key):
		return _shader_mats[key]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 rim_col : source_color;
uniform vec3 neon_col : source_color;
uniform vec3 core_col : source_color;
void fragment() {
	vec2 d = (UV - vec2(0.5)) * 2.0;
	float r = clamp(length(d), 0.0, 1.0);
	float ang = atan(d.y, d.x);
	float swirl = 0.5 + 0.5 * sin(r * 11.0 - TIME * 3.4 + sin(ang * 3.0 + TIME * 1.6) * 1.3);
	vec3 col = mix(neon_col, rim_col, smoothstep(0.58, 1.0, r));
	float hot = smoothstep(0.52, 0.0, r) * (0.65 + 0.35 * swirl);
	col = mix(col, core_col, clamp(hot + swirl * 0.25 * (1.0 - r), 0.0, 1.0));
	ALBEDO = col;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	if rich:
		sm.set_shader_parameter("rim_col", Color(0.10, 0.55, 0.02))
		sm.set_shader_parameter("neon_col", Color(0.38, 1.00, 0.05))
		sm.set_shader_parameter("core_col", Color(0.84, 1.00, 0.24))
	else:
		sm.set_shader_parameter("rim_col", Color(0.01, 0.42, 0.05))
		sm.set_shader_parameter("neon_col", Color(0.09, 1.00, 0.14))
		sm.set_shader_parameter("core_col", Color(0.58, 1.00, 0.22))
	_shader_mats[key] = sm
	return sm

static func neon_gas_bloom_mat(rich: bool = false, strength: float = 0.72, exp_k: float = 3.2) -> ShaderMaterial:
	var key := "neon_bloom_%s_%.2f_%.2f" % ["r" if rich else "s", strength, exp_k]
	if _shader_mats.has(key):
		return _shader_mats[key]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec3 glow_col : source_color;
uniform vec3 center_col : source_color;
uniform float strength = 0.72;
uniform float exp_k = 3.2;
void fragment() {
	vec2 d = (UV - vec2(0.5)) * 2.0;
	float r2 = dot(d, d);
	float r = sqrt(r2);
	float falloff = exp(-r2 * exp_k) * smoothstep(1.0, 0.08, r);
	float pulse = 0.90 + 0.10 * sin(TIME * 2.8);
	vec3 col = mix(glow_col, center_col, exp(-r2 * 6.5));
	float a = clamp(falloff * strength * pulse, 0.0, 1.0);
	ALBEDO = col;
	ALPHA = a;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.render_priority = 2
	if rich:
		sm.set_shader_parameter("glow_col", Color(0.34, 1.00, 0.06))
		sm.set_shader_parameter("center_col", Color(0.76, 1.00, 0.20))
	else:
		sm.set_shader_parameter("glow_col", Color(0.08, 1.00, 0.14))
		sm.set_shader_parameter("center_col", Color(0.46, 1.00, 0.20))
	sm.set_shader_parameter("strength", strength)
	sm.set_shader_parameter("exp_k", exp_k)
	_shader_mats[key] = sm
	return sm

static func neon_gas_sphere_glow_mat(rich: bool = false, strength: float = 0.56, power: float = 2.35) -> ShaderMaterial:
	var key := "neon_sph_%s_%.2f_%.2f" % ["r" if rich else "s", strength, power]
	if _shader_mats.has(key):
		return _shader_mats[key]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;
uniform vec3 outer_col : source_color;
uniform vec3 inner_col : source_color;
uniform float strength = 0.56;
uniform float power = 2.35;
void fragment() {
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float soft = pow(ndotv, power);
	float pulse = 0.90 + 0.10 * sin(TIME * 3.1);
	vec3 col = mix(outer_col, inner_col, pow(ndotv, 4.0));
	ALBEDO = col;
	ALPHA = clamp(soft * strength * pulse, 0.0, 1.0);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.render_priority = 3
	if rich:
		sm.set_shader_parameter("outer_col", Color(0.36, 1.00, 0.06))
		sm.set_shader_parameter("inner_col", Color(0.82, 1.00, 0.24))
	else:
		sm.set_shader_parameter("outer_col", Color(0.08, 1.00, 0.14))
		sm.set_shader_parameter("inner_col", Color(0.52, 1.00, 0.22))
	sm.set_shader_parameter("strength", strength)
	sm.set_shader_parameter("power", power)
	_shader_mats[key] = sm
	return sm

static func neon_extractor_core_mat() -> ShaderMaterial:
	var key := "neon_extractor_core"
	if _shader_mats.has(key):
		return _shader_mats[key]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_back;
void fragment() {
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float band = 0.5 + 0.5 * sin(UV.y * 18.0 - TIME * 4.2);
	vec3 rim = vec3(0.02, 0.50, 0.07);
	vec3 mid = vec3(0.11, 1.00, 0.16);
	vec3 hot = vec3(0.56, 1.00, 0.24);
	vec3 col = mix(rim, mid, smoothstep(0.05, 0.58, ndotv));
	col = mix(col, hot, pow(ndotv, 3.0) * (0.55 + 0.45 * band));
	ALBEDO = col;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	_shader_mats[key] = sm
	return sm

static func molten_fissure_pool_mat() -> ShaderMaterial:
	var key := "molten_fissure_pool"
	if _shader_mats.has(key):
		return _shader_mats[key]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec2 d = (UV - vec2(0.5)) * 2.0;
	float r = clamp(length(d), 0.0, 1.0);
	float ang = atan(d.y, d.x);
	float n1 = sin(ang * 5.0 + r * 8.0 - TIME * 2.3) * 0.5 + 0.5;
	float n2 = cos(ang * 9.0 - r * 12.0 + TIME * 1.7) * 0.5 + 0.5;
	float wave = 0.5 + 0.5 * sin(r * 13.0 - TIME * 3.4 + (n1 - 0.5) * 2.4);
	vec3 dark_slag = vec3(0.16, 0.02, 0.01);
	vec3 crimson_lava = vec3(0.78, 0.14, 0.02);
	vec3 fiery_orange = vec3(1.00, 0.36, 0.04);
	vec3 amber_highlight = vec3(1.00, 0.62, 0.14);
	// Organic fiery crater wall glow + darker churning magma center around the stalk
	float wall_glow = smoothstep(0.30, 0.76, r) * smoothstep(1.0, 0.84, r);
	vec3 col = mix(dark_slag, crimson_lava, clamp(0.30 + 0.55 * wave + 0.30 * n2, 0.0, 1.0));
	col = mix(col, fiery_orange, clamp(wall_glow * (0.68 + 0.32 * n1) + wave * 0.36 * (1.0 - r * 0.4), 0.0, 1.0));
	col = mix(col, amber_highlight, clamp(wall_glow * pow(n1 * wave, 1.35) * 0.72, 0.0, 1.0));
	ALBEDO = col;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	_shader_mats[key] = sm
	return sm

static func molten_fissure_bloom_mat(strength: float = 0.72, exp_k: float = 3.1) -> ShaderMaterial:
	var key := "molten_fissure_bloom_%.2f_%.2f" % [strength, exp_k]
	if _shader_mats.has(key):
		return _shader_mats[key]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform float strength = 0.72;
uniform float exp_k = 3.1;
void fragment() {
	vec2 d = (UV - vec2(0.5)) * 2.0;
	float r2 = dot(d, d);
	float r = sqrt(r2);
	float falloff = exp(-r2 * exp_k) * smoothstep(1.0, 0.06, r);
	float pulse = 0.90 + 0.10 * sin(TIME * 3.1);
	vec3 outer_col = vec3(0.92, 0.20, 0.02);
	vec3 inner_col = vec3(1.00, 0.46, 0.08);
	vec3 col = mix(outer_col, inner_col, exp(-r2 * 4.2));
	ALBEDO = col;
	ALPHA = clamp(falloff * strength * pulse, 0.0, 1.0);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.render_priority = 2
	sm.set_shader_parameter("strength", strength)
	sm.set_shader_parameter("exp_k", exp_k)
	_shader_mats[key] = sm
	return sm

static func mat(key: String, color: Color, emit: Color = Color.BLACK, emit_energy: float = 1.0, metallic: float = 0.15, rough: float = 0.7, alpha: float = 1.0) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.metallic = metallic
	m.roughness = rough
	if emit != Color.BLACK:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_energy
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m

static func team_mat(owner_id: int) -> StandardMaterial3D:
	var c: Color = RTSData.get_player_color(owner_id)
	var hex := c.to_html(false)
	return mat("team_%s" % hex, c, c, 0.44, 0.22, 0.45)

static func team_armor_mat(owner_id: int) -> StandardMaterial3D:
	var c: Color = RTSData.get_player_color(owner_id)
	var hex := c.to_html(false)
	var body := c.darkened(0.18)
	return mat("teamarmor_%s" % hex, body, c, 0.18, 0.28, 0.48)

static func team_trim_mat(owner_id: int) -> StandardMaterial3D:
	var c: Color = RTSData.get_player_color(owner_id)
	var hex := c.to_html(false)
	var hi := c.lightened(0.28)
	return mat("teamtrim_%s" % hex, hi, c, 0.12, 0.25, 0.42)

static func team_glow(owner_id: int) -> StandardMaterial3D:
	var c: Color = RTSData.get_player_color(owner_id)
	var hex := c.to_html(false)
	return mat("teamglow_%s" % hex, c.lightened(0.14), c, 2.35, 0.0, 0.28)

# ---------------------------------------------------------------------------
# Part helpers
# ---------------------------------------------------------------------------
static func _add(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, rot: Vector3, scl: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi

static func box(parent: Node3D, size: Vector3, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _add(parent, b, m, pos, rot, Vector3.ONE)

static func cyl(parent: Node3D, r_top: float, r_bot: float, h: float, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, seg: int = 14) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return _add(parent, c, m, pos, rot, Vector3.ONE)

static func sph(parent: Node3D, r: float, m: Material, pos: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE, seg: int = 16) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = seg
	s.rings = max(4, seg / 2)
	return _add(parent, s, m, pos, Vector3.ZERO, scl)

static func caps(parent: Node3D, r: float, h: float, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = 12
	c.rings = 4
	return _add(parent, c, m, pos, rot, Vector3.ONE)

static func cone(parent: Node3D, r: float, h: float, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, seg: int = 8) -> MeshInstance3D:
	return cyl(parent, 0.0, r, h, m, pos, rot, seg)

static func ring(parent: Node3D, inner: float, outer: float, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 24
	t.ring_segments = 8
	return _add(parent, t, m, pos, rot, Vector3.ONE)

static func quad(parent: Node3D, size: Vector2, m: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = size
	return _add(parent, q, m, pos, rot, Vector3.ONE)

# Six thin legs / spokes spread around Y; used by bugs and walkers.
static func _legs(parent: Node3D, m: Material, pairs: int, spread: float, leg_len: float, leg_r: float, y: float, x_off: float, tilt: float) -> void:
	for i in range(pairs):
		var x := x_off + (float(i) - float(pairs - 1) * 0.5) * spread
		for side in [-1.0, 1.0]:
			cyl(parent, leg_r * 0.6, leg_r, leg_len, m, Vector3(x, y, side * leg_len * 0.38), Vector3(side * tilt, 0.0, 0.0), 6)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------
static func build(model_id: String, owner_id: int) -> Node3D:
	var actor_models: Dictionary = preload("res://scripts/engine/RTSCampaignActors.gd").MODELS
	if actor_models.has(model_id) and not HERO_BASE_MODELS.has(model_id):
		var actor_model := build(actor_models[model_id], owner_id)
		if model_id in ["campaign_goliath", "experimental_skyship", "revenant", "brood_matriarch", "sky_devourer"]:
			actor_model.scale *= 1.35
		return actor_model
	var unit_type: String = HERO_BASE_MODELS.get(model_id, model_id)
	var is_vale := model_id == "captain_vale"
	if unit_type == "aegis_relay" and RTSData.ladder_active:
		var relay := _build_baked_model("aegis_relay_ladder", owner_id, false)
		if relay:
			return relay
	if unit_type == "carapace_bulwark" and RTSData.ladder_active:
		var bulwark := _build_baked_model("carapace_bulwark_ladder", owner_id, false)
		if bulwark:
			return bulwark
	if unit_type in BAKED_MODELS:
		var model := _build_baked_model(unit_type, owner_id, is_vale)
		if model:
			_add_hero_details(model, model_id)
			return model
	var root := Node3D.new()
	var d: Dictionary = RTSData.get_unit_def(unit_type)
	var r: float = float(d.get("radius", 0.85))
	var team := team_mat(owner_id)
	var glow := team_glow(owner_id)
	match unit_type:
		"pioneer": _pioneer(root, team)
		"prospector": _prospector(root, team, glow)
		"rifleman": _rifleman(root, team, is_vale)
		"ridge_scout": _rifleman(root, team, false)
		"shade_agent":
			var trim := _shade_hero_armor(model_id)
			_rifleman(root, trim if trim != null else team, false)
			box(root, Vector3(0.52, 0.68, 0.12), mat("shade_mantle", Color("#333a49")), Vector3(-0.13, 1.25, -0.18))
		"specter_academy":
			_waystone(root, r, team)
			box(root, Vector3(0.12, 2.7, 0.12), team, Vector3(-1.45, 3.5, 0.8))
		"resistance_civilian": _resistance_civilian(root)
		"evacuee": _resistance_civilian(root, false)
		"resistance_gate": _resistance_gate(root)
		"torchguard": _torchguard(root, team)
		"settlement_truck": _settlement_truck(root)
		"rail_freight", "rail_freight_car", "rail_freight_caboose":
			_rail_vehicle(root, unit_type, team)
		"rail_skimmer":
			var armor := mat("skimmer_armor", Color("#424e60"))
			box(root, Vector3(2.8, 0.55, 1.9), armor, Vector3(0, 0.68, 0))
			box(root, Vector3(1.5, 0.48, 1.1), team, Vector3(-0.28, 1.10, 0))
			box(root, Vector3(1.8, 0.15, 0.20), armor, Vector3(0.7, 1.32, 0))
			for side in [-1.0, 1.0]:
				box(root, Vector3(2.4, 0.14, 0.33), glow, Vector3(-0.1, 0.39, side * 0.8))
		"warden_walker":
			var armor := mat("warden_armor", Color("#424e60"))
			box(root, Vector3(1.35, 0.96, 1.5), team, Vector3(0, 1.61, 0))
			box(root, Vector3(0.35, 0.35, 0.8), glow, Vector3(0.67, 1.67, 0))
			for side in [-1.0, 1.0]:
				box(root, Vector3(0.45, 1.35, 0.35), armor, Vector3(-0.28, 0.74, side * 0.63))
				box(root, Vector3(0.85, 0.29, 0.52), armor, Vector3(0, 0.18, side * 0.63))
				box(root, Vector3(1.58, 0.35, 0.35), armor, Vector3(0.40, 1.65, side * 0.86))
		"gas_altar":
			var stone := mat("verdant_stone", Color("#3a4636"))
			cyl(root, 1.5, 1.7, 0.44, stone, Vector3(0, 0.22, 0), Vector3.ZERO, 8)
			cyl(root, 0.55, 0.97, 0.72, stone, Vector3(0, 0.70, 0), Vector3.ZERO, 8)
			var plume := sph(root, 0.62, neon_gas_sphere_glow_mat(false, 0.72, 2.0), Vector3(0, 1.25, 0), Vector3(0.95, 1.65, 0.95))
			plume.name = "VentPlume"
		"vault_drill":
			_field_armory(root, team, glow)
			box(root, Vector3(3.5, 0.9, 1.1), team, Vector3(0.55, 2.7, 0))
			box(root, Vector3(1.45, 0.4, 0.55), glow, Vector3(2.2, 2.7, 0))
		"vault_gate":
			var stone := mat("vault_stone", Color("#726956"))
			box(root, Vector3(1.9, 5.1, 6.6), stone, Vector3(0, 2.55, 0))
			box(root, Vector3(2.05, 3.1, 0.18), glow, Vector3(0, 1.55, 0))
			for side in [-1.0, 1.0]:
				box(root, Vector3(2.9, 5.75, 0.9), stone, Vector3(0, 2.85, side * 2.95))
		"contract_post":
			_field_armory(root, team, glow)
			box(root, Vector3(0.22, 1.76, 1.35), mat("contract_post_sign", Color("#ad7f42")), Vector3(1.9, 1.5, 0))
		"breacher": _breacher(root, team)
		"triage_specialist": _triage_specialist(root, team)
		"kestrel_interceptor": _kestrel_interceptor(root, team, glow)
		"kestrel_assault": _kestrel_assault(root, team, glow)
		"rampart_transport": _rampart_transport(root, team, glow)
		"howitzer": _howitzer(root, r, team, false)
		"howitzer_emplaced": _howitzer(root, r, team, true)
		"colony_hub": _colony_hub(root, r, team)
		"operations_hub":
			_colony_hub(root, 4.2, team)
			cyl(root, 0.45, 0.75, 1.5, team, Vector3(0.0, 3.1, 0.0))
			cyl(root, 1.1, 0.75, 0.3, glow, Vector3(0.0, 3.9, 0.0), Vector3(0.35, 0.0, 0.0))
		"fortified_hub":
			_colony_hub(root, r, team)
			_sentry_turret(root, 1.9, team, false)
		"silo": _silo(root, r, team, false)
		"silo_retracted": _silo(root, r, team, true)
		"aether_tap": _aether_tap(root, r, team)
		"muster_hall": _muster_hall(root, r, team)
		"fabrication_module": _fabrication_module(root, team)
		"research_module": _research_module(root, team, glow)
		"workshop": _workshop(root, r, team)
		"airframe_hangar": _airframe_hangar(root, team, glow)
		"sentry_turret": _sentry_turret(root, r, team)
		"field_bunker": _field_bunker(root, team)
		"field_armory": _field_armory(root, team, glow)
		"forager": _forager(root, glow)
		"skitterling": _skitterling(root, glow)
		"brood_larva":
			for i in range(3):
				sph(root, 0.2, glow, Vector3((i - 1) * 0.24, 0.20, 0.0), Vector3(1.1, 0.9, 0.85), 8)
		"brood_egg":
			sph(root, 0.44, glow, Vector3(0.0, 0.52, 0.0), Vector3(0.90, 1.18, 0.85), 10)
		"sporeburst", "sporeburst_cocoon": _sporeburst(root, glow, unit_type.ends_with("_cocoon"))
		"bile_crawler": _bile_crawler(root, glow)
		"rupture_crawler": _bile_crawler(root, glow)
		"spine_ambusher": _bile_crawler(root, glow)
		"mireweaver":
			_bile_crawler(root, glow)
			for side in [-1.0, 1.0]:
				sph(root, 0.56, glow, Vector3(0.28, 1.1, side * 0.75), Vector3(0.6, 1.5, 0.85))
		"locust_brooder":
			_bile_crawler(root, glow)
			for side in [-1.0, 1.0]:
				sph(root, 0.67, glow, Vector3(-0.67, 0.95, side * 0.86), Vector3(1.0, 1.12, 0.73))
		"locust_flying", "locust_landed":
			var body := Node3D.new()
			if unit_type == "locust_flying":
				_needlewing(body, glow)
			else:
				_skitterling(body, glow)
			body.scale *= 0.65
			root.add_child(body)
		"ambusher_cocoon":
			var cocoon := build("rupture_cocoon", owner_id)
			root.add_child(cocoon)
		"rupture_cocoon": _sporeburst(root, glow, true)
		"carapace_bulwark": _carapace_bulwark(root, glow)
		"blight_hurler": _blight_hurler(root, glow)
		"drift_sac": _drift_sac(root, glow)
		"spore_seer":
			_drift_sac(root, glow)
			sph(root, 0.64, glow, Vector3(1.1, 0.85, 0.0), Vector3(0.85, 0.72, 1.0))
		"drift_hauler":
			_drift_sac(root, glow)
			for side in [-1.0, 1.0]:
				sph(root, 0.62, glow, Vector3(0.15, 0.55, side * 0.98), Vector3(1.25, 1.05, 0.75))
		"seer_cocoon", "hauler_cocoon", "siege_flyer_cocoon":
			sph(root, 1.35, glow, Vector3(0, 1.1, 0), Vector3(1.15, 0.85, 0.90))
		"corrosion_flyer":
			_needlewing(root, glow)
			sph(root, 0.6, glow, Vector3(0.58, 0.86, 0), Vector3(0.8, 0.8, 1.4))
		"siphon_wyrm":
			_needlewing(root, glow)
			for index in range(4):
				sph(root, 0.42 - index * 0.05, glow, Vector3(-0.3 - index * 0.47, 0.65 + index * 0.23, 0.0))
		"brood_siege_flyer":
			_drift_sac(root, glow)
			for side in [-1.0, 1.0]:
				sph(root, 0.85, glow, Vector3(-0.2, 1.6, side * 1.45), Vector3(1.65, 0.75, 0.68))
		"broodling":
			var body := build("skitterling", owner_id)
			body.scale *= 0.7
			root.add_child(body)
		"needlewing": _needlewing(root, glow)
		"blight_spire": _blight_spire(root, glow)
		"greater_blight_spire":
			_blight_spire(root, glow)
			ring(root, 1.1, 1.35, glow, Vector3(0, 3.8, 0), Vector3.ZERO)
		"tunnel_mouth": _tunnel_mouth(root, glow)
		"brood_tunnel_worm":
			_tunnel_mouth(root, glow)
			sph(root, 1.5, glow, Vector3(0, 2.1, 0), Vector3(0.8, 1.6, 0.8))
		"brood_keeper": _brood_keeper(root, glow)
		"brood_nest": _brood_nest(root, r, glow)
		"brood_lair", "brood_hive":
			_brood_nest(root, r, glow)
			var height := 4.6 if unit_type == "brood_hive" else 3.3
			for angle in [0.0, TAU / 3.0, TAU * 2.0 / 3.0]:
				sph(root, 0.95, glow, Vector3(cos(angle) * 2.1, height * 0.5, sin(angle) * 2.1), Vector3(0.8, height * 0.48, 0.8))
		"infestation_pit", "spine_den", "adaptation_chamber", "ambusher_den", "carapace_cavern":
			_brood_fixture(root, r, glow, false)
			var height := 1.8 if unit_type == "infestation_pit" else 2.5
			for side in [-1.0, 1.0]:
				sph(root, 0.75, glow, Vector3(-0.4, height, side * 1.1), Vector3(0.8, 1.35, 0.75))
		"brood_pod", "spore_tap": _brood_fixture(root, r, glow, unit_type == "spore_tap")
		"brood_growth_node": _brood_growth_node(root, r, glow)
		"brood_mimic":
			sph(root, 0.56, glow, Vector3(0.0, 0.40, 0.0), Vector3(1.25, 0.75, 0.8))
			sph(root, 0.23, glow, Vector3(0.46, 0.62, 0.0), Vector3(1.0, 1.15, 1.0))
		"spore_nursery":
			_brood_fixture(root, r, glow, false)
			for side in [-1.0, 1.0]:
				sph(root, 0.72, mat("sporeburst_sac", ACID, Color("#6bcf1b"), 1.2), Vector3(-0.3, 1.5, side * 0.9), Vector3(1.1, 1.25, 0.8))
		"spore_watch":
			_brood_fixture(root, r, glow, false)
			ring(root, r * 0.45, r * 0.57, glow, Vector3(0, 1.65, 0), Vector3.ZERO)
		"thorn_watch":
			_brood_fixture(root, r, glow, false)
			sph(root, 0.5, glow, Vector3(0, 2.1, 0), Vector3(0.75, 2.8, 0.75))
		"mote": _mote(root, glow)
		"veilseeker": _veilseeker(root, team)
		"farsight_wisp": _farsight_wisp(root, team)
		"lumen_carrier": _lumen_carrier(root, team)
		"aegis_warden": _aegis_warden(root, team)
		"storm_scribe": _aegis_warden(root, team)
		"sunblade": _sunblade(root, team, true)
		"duskblade": _sunblade(root, team, true)
		"skirmisher": _skirmisher(root, team)
		"crownspire": _crownspire(root, team)
		"dawn_interceptor": _kestrel_interceptor(root, team, glow)
		"prism_ray": _crownspire(root, team)
		"horizon_lancer":
			_crownspire(root, team)
			sph(root, 0.65, glow, Vector3(1.7, 1.2, 0.0), Vector3(1.5, 0.7, 0.7))
		"fleet_carrier":
			_crownspire(root, team)
			for side in [-1.0, 1.0]:
				box(root, Vector3(3.7, 0.85, 0.92), team, Vector3(-0.15, 0.8, side * 1.15))
		"pursuit_fighter":
			var hull := Node3D.new()
			_kestrel_interceptor(hull, team, glow)
			hull.scale *= 0.42
			root.add_child(hull)
		"sunseer":
			_kestrel_interceptor(root, team, glow)
			sph(root, 0.72, glow, Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.55, 1.0))
		"stasis_ward":
			box(root, Vector3(1.4, 0.22, 1.4), team, Vector3(0.0, 0.11, 0.0))
			sph(root, 0.49, glow, Vector3(0.0, 0.6, 0.0), Vector3(1.0, 1.1, 1.0))
		"star_assembly", "fleet_spire":
			_waystone(root, r, glow)
			sph(root, 0.75, glow, Vector3(0.0, 3.8, 0.0), Vector3(1.05, 1.4, 1.05))
		"spire_walker": _spire_walker(root, team)
		"heartstone": _heartstone(root, r, team)
		"resonator": _resonator(root, team)
		"aegis_relay": _aegis_relay(root, r, glow)
		"shrine_cannon": _aegis_relay(root, r, glow)
		"waystone": _waystone(root, r, team)
		"canticle_archive": _waystone(root, r, team)
		"veil_sanctum": _waystone(root, r, team)
		"aether_prism": _aether_prism(root, r, glow)
		"propaganda_statue": _propaganda_statue(root, team)
		"shale_barrier": _shale_barrier(root)
		"quarantine_barricade":
			_shale_barrier(root)
			for child in root.get_children():
				child.transform = child.transform.scaled(Vector3(0.26, 0.35, 0.26))
		"quarantine_relay":
			cyl(root, 0.20, 0.48, 4.2, mat("relay_steel", STEEL), Vector3(0, 2.1, 0))
			box(root, Vector3(2.7, 0.22, 0.48), team, Vector3(0, 4.25, 0))
			sph(root, 0.25, glow, Vector3(0, 4.65, 0))
		"blighted_home", "blighted_complex":
			var siding := mat("blighted_siding", Color("#5b4a43"))
			var blight := mat("blighted_growth", Color("#56314b"), Color("#b17462"), 0.22)
			box(root, Vector3(r * 1.55, r, r * 1.35), siding, Vector3(0, r * 0.5, 0))
			box(root, Vector3(r * 1.78, r * 0.23, r * 1.55), mat("blighted_roof", Color("#312d36")), Vector3(0, r, 0))
			for patch in [Vector3(-0.63, 0.96, 0.31), Vector3(0.42, 1.12, -0.53), Vector3(0.71, 0.53, 0.44)]:
				sph(root, r * 0.42, blight, patch * r, Vector3(1.3, 0.62, 0.80), 7)
		"blighted_colonist", "blighted_rifleman":
			var blight := mat("blighted_uniform", Color("#716548"))
			if unit_type == "blighted_rifleman":
				_rifleman(root, blight, false)
			else:
				_triage_specialist(root, blight)
			sph(root, 0.36, mat("blighted_growth", Color("#56314b"), Color("#b17462"), 0.22), Vector3(-0.28, 1.56, 0.28))
		"mineral_shield":
			var shell := mat("mineral_shield_shell", Color("#ffd372"), Color("#ffac43"), 1.0, 0.0, 0.25, 0.30)
			var rim := mat("mineral_shield_rim", Color("#ffe7a3"), Color("#ffb951"), 1.2)
			sph(root, 2.25, shell, Vector3(0, 0.15, 0), Vector3(1.0, 1.12, 1.0), 24)
			ring(root, 1.88, 2.13, rim, Vector3(0, 0.16, 0))
		"phase_barrier": _phase_barrier(root, r)
		"rift_nova":
			sph(root, 0.43, mat("rift_nova_core", Color("#f4d5ff"), Color("#de89ff"), 2.2), Vector3(0.0, 0.62, 0.0))
			ring(root, 0.48, 0.62, mat("rift_nova_ring", Color("#d289ff"), Color("#be65ff"), 2.0), Vector3(0.0, 0.62, 0.0))
		"lattice_archon":
			var plasma := mat("archon_plasma", Color("#a3caff"), Color("#6e9fff"), 2.3, 0.0, 0.45, 0.44)
			sph(root, 1.25, plasma, Vector3(0, 1.8, 0))
			sph(root, 0.56, glow, Vector3(0, 2.15, 0))
			ring(root, 1.2, 1.38, glow, Vector3(0, 1.08, 0))
		"lantern_temple": _lantern_temple(root, r, team, glow)
		"basalt_debris": _basalt_debris(root, r)
		"aether_vent_rock": _basalt_debris(root, RTSData.RESOURCE_RADIUS.aether_vent)
		"rift_monolith": _rift_monolith(root, r, team, glow)
		"rift_reaver": _rift_reaver(root, team, glow)
		"rift_destroyer": _rift_destroyer(root, team, glow)
		"rift_behemoth": _rift_behemoth(root, team, glow)
		"rift_dominator": _rift_dominator(root, team, glow)
		"rift_nemesis": _rift_nemesis(root, team, glow)
		"void_skimmer": _void_skimmer(root, team, glow)
		"vault_borer": _vault_borer(root, r, glow)
		"dusk_harrier":
			var dh := build("night_harrier", owner_id)
			var trim_m := mat("dusk_gold_trim", VALE_GOLD, VALE_GOLD, 1.35, 0.45, 0.35)
			box(dh, Vector3(0.45, 0.14, 2.35), trim_m, Vector3(0.15, 0.92, 0.0))
			return dh
		"flagship_starfall":
			_flagship_starfall(root, owner_id, team, glow)
		"point_defense_drone":
			var pdd_body := mat("pdd_steel", STEEL_DARK, Color.BLACK, 1.0, 0.55, 0.4)
			cyl(root, 0.48, 0.58, 0.34, pdd_body, Vector3(0, 0.55, 0))
			ring(root, 0.62, 0.78, team, Vector3(0, 0.55, 0))
			sph(root, 0.24, glow, Vector3(0, 0.80, 0))
		"matriarch_vaelis":
			_matriarch_vaelis(root, team, glow)
		"projected_power_matrix":
			var pm_gold := mat("pm_gold", GOLD, Color("#ffd166"), 1.2, 0.55, 0.3)
			var pm_crystal := mat("pm_crystal", CRYSTAL, CRYSTAL, 2.4, 0.0, 0.2, 0.88)
			ring(root, 1.15, 1.42, pm_gold, Vector3(0, 0.22, 0))
			ring(root, 0.68, 0.84, glow, Vector3(0, 1.15, 0))
			cone(root, 0.46, 1.15, pm_crystal, Vector3(0, 2.05, 0))
			cone(root, 0.46, 0.95, pm_crystal, Vector3(0, 1.00, 0), Vector3(180, 0, 0))
		"unbound_fanatic":
			var uf := build("sunblade", owner_id)
			var aura_m := mat("fanatic_aura", Color("#7be3ff"), Color("#4ecbff"), 2.4, 0.0, 0.25, 0.55)
			ring(uf, 0.85, 1.08, aura_m, Vector3(0, 0.32, 0))
			sph(uf, 0.36, glow, Vector3(0, 1.85, 0))
			return uf
		_: box(root, Vector3(r * 1.5, 1.4, r * 1.5), mat("fallback", STEEL), Vector3(0, 0.7, 0))
	_tint_procedural_body(root, unit_type, owner_id, is_vale)
	return root

static func _flagship_starfall(root: Node3D, owner_id: int, _team: Material, _glow: Material) -> void:
	# 2x-scale Hammerhead Capital Battlecruiser ("The Starfall", ~13.3L x 12.3W):
	# Heavy dark gunmetal-charcoal battleship plating, beveled team-blue wing & hammerhead armor panels,
	# ribbed forward spinal neck with 3 pairs of broadside turret pods, towering stepped command bridge
	# with glowing cyan-blue visor & collar conduits, broad aft wings with dual-ring circular VTOL
	# repulsor turbines, twin-pronged outer wingtip weapon pods, and 4 glowing blue stern ion thrusters.
	var hull_obsidian := mat("sf_hull_obs", Color("#181d22"), Color.BLACK, 1.0, 0.20, 0.68)
	var hull_gunmetal := mat("sf_hull_gunmetal", Color("#343b41"), Color.BLACK, 1.0, 0.24, 0.54)
	var hull_bevel := mat("sf_hull_bevel", Color("#4b555e"), Color.BLACK, 1.0, 0.28, 0.46)
	var hull_steel := mat("sf_hull_steel", Color("#64717d"), Color.BLACK, 1.0, 0.34, 0.40)
	var team_panel: Material = team_armor_mat(owner_id) if owner_id > 0 else mat("sf_blue_panel", Color("#1e4fa8"), Color("#1d4ed8"), 0.24, 0.30, 0.44)

	var ion_blue := mat("sf_ion_blue", Color("#38bdf8"), Color("#0284c7"), 1.38, 0.0, 0.22)
	var ion_deep := mat("sf_ion_deep", Color("#1d7dfa"), Color("#1d4ed8"), 1.15, 0.0, 0.28)
	var plume_outer := mat("sf_plume_outer", Color("#2563eb"), Color("#1d4ed8"), 1.65, 0.0, 0.35, 0.56)
	var plume_core := mat("sf_plume_core", Color("#7dd3fc"), Color("#0ea5e9"), 2.15, 0.0, 0.18, 0.88)
	var nova_core_mat := mat("sf_nova_core", Color("#38bdf8"), Color("#0284c7"), 1.65, 0.0, 0.22)

	var hull := Node3D.new()
	hull.name = "StarfallHull"
	hull.position = Vector3(0.0, 0.85, 0.0)
	root.add_child(hull)

	# -----------------------------------------------------------------------
	# 1. Forward Ribbed Spinal Neck & Broadside Turret Outriggers (X = -0.6..+4.4)
	# -----------------------------------------------------------------------
	box(hull, Vector3(5.30, 1.32, 2.38), hull_gunmetal, Vector3(1.85, 0.14, 0.0))
	box(hull, Vector3(5.10, 0.42, 1.88), hull_obsidian, Vector3(1.88, -0.58, 0.0))
	# Recessed glowing spinal trench + twin heavy longitudinal dorsal armor rails
	box(hull, Vector3(4.75, 0.26, 1.48), hull_obsidian, Vector3(2.00, 0.84, 0.0))
	box(hull, Vector3(4.50, 0.08, 0.52), ion_deep, Vector3(2.05, 0.94, 0.0))
	for side in [-1.0, 1.0]:
		box(hull, Vector3(4.95, 0.34, 0.44), hull_bevel, Vector3(1.96, 1.00, side * 0.64))
		box(hull, Vector3(4.85, 0.22, 0.32), hull_bevel, Vector3(1.92, 0.64, side * 1.16))

	# 5 transverse armor rib arches & glowing cyan-blue rib vents down the forward neck
	for r_i in range(5):
		var rx := 0.20 + float(r_i) * 0.88
		box(hull, Vector3(0.42, 0.30, 2.48), hull_bevel, Vector3(rx, 0.88, 0.0))
		for side in [-1.0, 1.0]:
			box(hull, Vector3(0.32, 0.52, 0.26), hull_gunmetal, Vector3(rx, 0.48, side * 1.24), Vector3(side * -14.0, 0.0, 0.0))
			box(hull, Vector3(0.24, 0.11, 0.22), ion_blue, Vector3(rx + 0.40, 0.86, side * 0.94))

	# 3 Pairs of Articulated Broadside Laser Battery Pods jutting from the lower neck flanks
	for b_i in range(3):
		var bx := 0.45 + float(b_i) * 1.18
		for s_i in [-1, 1]:
			var side := float(s_i)
			var pod := Node3D.new()
			pod.name = ("BatteryPort_%d" if s_i < 0 else "BatteryStarboard_%d") % b_i
			pod.position = Vector3(bx, -0.08, side * 1.26)
			hull.add_child(pod)
			cyl(pod, 0.16, 0.22, 0.72, hull_obsidian, Vector3(0.0, -0.10, side * 0.26), Vector3(side * 64.0, 0.0, 0.0), 8)
			box(pod, Vector3(0.46, 0.34, 0.48), hull_bevel, Vector3(0.06, -0.22, side * 0.54), Vector3(side * 12.0, side * -10.0, 0.0))
			cyl(pod, 0.15, 0.18, 0.34, hull_gunmetal, Vector3(0.14, -0.30, side * 0.74), Vector3(side * 76.0, 0.0, -14.0), 10)
			ring(pod, 0.09, 0.17, ion_blue, Vector3(0.18, -0.34, side * 0.88), Vector3(side * 76.0, 0.0, 0.0))
			var muz := Node3D.new()
			muz.name = ("MuzzlePort_%d" if s_i < 0 else "MuzzleStarboard_%d") % b_i
			muz.position = Vector3(0.24, -0.34, side * 0.92)
			pod.add_child(muz)
			if b_i == 1:
				var compat := Node3D.new()
				compat.name = "MuzzleLeft" if s_i < 0 else "MuzzleRight"
				compat.position = muz.position
				pod.add_child(compat)

	# -----------------------------------------------------------------------
	# 2. Iconic Hammerhead Bow, Beveled Blue Cheek Sponsons & Nova Cannon Bore (X = +3.5..+6.85)
	# -----------------------------------------------------------------------
	# Central armored prow & recessed Yamato / Nova Cannon bore
	box(hull, Vector3(2.55, 1.48, 2.24), hull_gunmetal, Vector3(5.32, 0.18, 0.0))
	box(hull, Vector3(1.55, 1.16, 1.86), hull_bevel, Vector3(6.05, 0.12, 0.0), Vector3(0.0, 0.0, -12.0))
	box(hull, Vector3(0.95, 0.64, 1.62), hull_obsidian, Vector3(6.48, -0.18, 0.0))
	cyl(hull, 0.36, 0.46, 0.65, hull_obsidian, Vector3(6.46, 0.22, 0.0), Vector3(0.0, 0.0, -90.0), 14)
	var nova_core := sph(hull, 0.28, nova_core_mat, Vector3(6.52, 0.22, 0.0), Vector3(0.85, 1.0, 1.0), 12)
	nova_core.name = "NovaCore"
	var siege_muz := Node3D.new()
	siege_muz.name = "SiegeMuzzle"
	siege_muz.position = Vector3(6.88, 0.22, 0.0)
	hull.add_child(siege_muz)
	var main_muz := Node3D.new()
	main_muz.name = "Muzzle"
	main_muz.position = Vector3(6.72, 0.12, 0.0)
	hull.add_child(main_muz)

	# Forward prow sensor dome & lower glowing bumper slits
	sph(hull, 0.42, hull_obsidian, Vector3(5.68, 0.88, 0.0), Vector3(1.35, 0.55, 0.95), 12)
	for side in [-1.0, 1.0]:
		box(hull, Vector3(0.14, 0.10, 0.72), ion_blue, Vector3(6.62, 0.52, side * 0.58), Vector3(0.0, side * -14.0, 0.0))

	# Port & Starboard Hammerhead Cross-Wings with Beveled Team-Blue Armor Plates
	for s_i in [-1, 1]:
		var side := float(s_i)
		var cheek := Node3D.new()
		cheek.name = "HammerheadLeft" if s_i < 0 else "HammerheadRight"
		cheek.position = Vector3(4.85, 0.14, side * 2.38)
		hull.add_child(cheek)

		box(cheek, Vector3(2.15, 0.96, 2.65), hull_gunmetal, Vector3(0.0, 0.0, 0.0), Vector3(0.0, side * -12.0, 0.0))
		box(cheek, Vector3(1.65, 0.68, 1.25), hull_bevel, Vector3(0.18, -0.04, side * 1.18), Vector3(0.0, side * -18.0, 0.0))
		# Prominent beveled team-blue armor shield plate on top of each hammerhead wing!
		box(cheek, Vector3(1.52, 0.18, 1.82), team_panel, Vector3(0.06, 0.48, side * 0.18), Vector3(side * 6.0, side * -12.0, -4.0))
		box(cheek, Vector3(1.30, 0.14, 0.26), hull_bevel, Vector3(-0.56, 0.50, side * 0.08), Vector3(0.0, side * -12.0, 0.0))
		# Glowing forward laser/sensor strip along leading edge of hammerhead wing
		box(cheek, Vector3(0.16, 0.12, 1.65), ion_blue, Vector3(0.98, 0.02, side * 0.36), Vector3(0.0, side * -16.0, 0.0))
		var bow_muz := Node3D.new()
		bow_muz.name = "MuzzleBowL" if s_i < 0 else "MuzzleBowR"
		bow_muz.position = Vector3(1.12, 0.02, side * 0.65)
		cheek.add_child(bow_muz)

	# -----------------------------------------------------------------------
	# 3. Towering Central Command Bridge Citadel & Collar Conduits (X = -2.6..+0.4)
	# -----------------------------------------------------------------------
	box(hull, Vector3(3.45, 1.72, 3.25), hull_gunmetal, Vector3(-1.35, 0.42, 0.0))
	box(hull, Vector3(2.65, 1.18, 2.48), hull_bevel, Vector3(-1.25, 1.56, 0.0))
	# Heavy curved coolant collar pipes & twin grey radiator intakes in front of bridge
	for side in [-1.0, 1.0]:
		caps(hull, 0.24, 1.85, hull_obsidian, Vector3(-0.35, 1.48, side * 0.96), Vector3(side * 24.0, side * -28.0, -68.0))
		box(hull, Vector3(0.54, 0.36, 0.44), hull_steel, Vector3(0.12, 1.24, side * 0.32), Vector3(0.0, side * -14.0, -24.0))
	# Upper Command Bridge Tower + Overhanging Brow + Glowing Blue Bridge Visor
	box(hull, Vector3(1.95, 0.96, 1.78), hull_gunmetal, Vector3(-1.12, 2.46, 0.0))
	box(hull, Vector3(1.55, 0.32, 1.52), hull_bevel, Vector3(-1.05, 3.04, 0.0))
	box(hull, Vector3(0.42, 0.22, 1.62), hull_bevel, Vector3(-0.18, 2.84, 0.0), Vector3(0.0, 0.0, -12.0))
	# Iconic wide glowing cyan-blue command bridge window + illuminated lower deck grille
	box(hull, Vector3(0.18, 0.22, 1.28), ion_blue, Vector3(-0.16, 2.58, 0.0))
	box(hull, Vector3(0.24, 0.32, 1.08), hull_steel, Vector3(-0.22, 2.22, 0.0))
	box(hull, Vector3(1.08, 0.16, 0.38), hull_steel, Vector3(-1.05, 3.22, 0.0))

	# -----------------------------------------------------------------------
	# 4. Heavy Aft Reactor Deck & 4 Blazing Blue Stern Ion Thrusters (X = -6.3..-2.2)
	# -----------------------------------------------------------------------
	box(hull, Vector3(3.45, 1.66, 2.96), hull_gunmetal, Vector3(-3.85, 0.44, 0.0))
	box(hull, Vector3(2.85, 0.88, 2.16), hull_bevel, Vector3(-3.75, 1.52, 0.0))
	box(hull, Vector3(1.55, 0.36, 1.18), hull_obsidian, Vector3(-3.85, 2.02, 0.0))
	for side in [-1.0, 1.0]:
		box(hull, Vector3(1.18, 0.12, 0.16), ion_blue, Vector3(-3.85, 2.18, side * 0.36))

	var engine_specs := [
		{"idx": 0, "pos": Vector3(-5.55, 0.52, -0.84), "rad": 0.62, "len": 2.35},
		{"idx": 1, "pos": Vector3(-5.55, 0.52, 0.84), "rad": 0.62, "len": 2.35},
		{"idx": 2, "pos": Vector3(-5.25, 0.16, -2.28), "rad": 0.48, "len": 1.95},
		{"idx": 3, "pos": Vector3(-5.25, 0.16, 2.28), "rad": 0.48, "len": 1.95},
	]
	for espec in engine_specs:
		var ep: Vector3 = espec["pos"]
		var erad := float(espec["rad"])
		var elen := float(espec["len"])
		cyl(hull, erad * 0.92, erad * 1.08, 0.95, hull_obsidian, ep, Vector3(0.0, 0.0, 90.0), 16)
		ring(hull, erad * 0.68, erad * 0.94, hull_bevel, ep + Vector3(-0.46, 0.0, 0.0), Vector3(0.0, 0.0, 90.0))
		sph(hull, erad * 0.64, plume_core, ep + Vector3(-0.42, 0.0, 0.0), Vector3(0.55, 1.0, 1.0), 12).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var plume := Node3D.new()
		plume.name = "EnginePlume_%d" % int(espec["idx"])
		plume.position = ep + Vector3(-0.48, 0.0, 0.0)
		hull.add_child(plume)
		var outer_cone := cone(plume, erad * 0.88, elen, plume_outer, Vector3(-elen * 0.48, 0.0, 0.0), Vector3(0.0, 0.0, 90.0), 14)
		outer_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var inner_cone := cone(plume, erad * 0.46, elen * 0.66, plume_core, Vector3(-elen * 0.30, 0.0, 0.0), Vector3(0.0, 0.0, 90.0), 12)
		inner_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# -----------------------------------------------------------------------
	# 5. Mid-Aft Main Wings & Dual-Ring Glowing Circular VTOL Turbines (Z = ±1.5..±4.8)
	# -----------------------------------------------------------------------
	for s_i in [-1, 1]:
		var side := float(s_i)
		var wing := Node3D.new()
		wing.name = "MainWingLeft" if s_i < 0 else "MainWingRight"
		wing.position = Vector3(-2.45, 0.32, side * 3.10)
		hull.add_child(wing)

		# Heavy swept wing deck + beveled team-blue aft wing armor panel
		box(wing, Vector3(3.55, 0.76, 3.10), hull_gunmetal, Vector3(-0.20, 0.0, 0.0), Vector3(0.0, side * 10.0, 0.0))
		box(wing, Vector3(2.65, 0.48, 2.65), hull_bevel, Vector3(0.18, 0.24, side * -0.10), Vector3(0.0, side * 8.0, 0.0))
		box(wing, Vector3(1.38, 0.16, 1.48), team_panel, Vector3(-1.05, 0.46, side * 0.22), Vector3(side * 4.0, side * 12.0, 0.0))

		# Circular Dual-Ring Glowing Cyan-Blue VTOL / Repulsor Lift Turbine on forward wing deck
		var turb := Node3D.new()
		turb.name = "TurbineLeft" if s_i < 0 else "TurbineRight"
		turb.position = Vector3(0.58, 0.50, side * 0.14)
		wing.add_child(turb)
		cyl(turb, 0.96, 1.04, 0.22, hull_bevel, Vector3.ZERO, Vector3.ZERO, 20)
		cyl(turb, 0.80, 0.80, 0.25, hull_obsidian, Vector3(0.0, 0.02, 0.0), Vector3.ZERO, 20)
		ring(turb, 0.58, 0.76, ion_blue, Vector3(0.0, 0.14, 0.0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring(turb, 0.20, 0.34, ion_blue, Vector3(0.0, 0.15, 0.0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for v_i in range(4):
			box(turb, Vector3(1.42, 0.05, 0.10), hull_steel, Vector3(0.0, 0.13, 0.0), Vector3(0.0, float(v_i) * 45.0, 0.0))

		# -------------------------------------------------------------------
		# 6. Twin-Pronged Outer Wingtip Outrigger Pods (Z = ±4.9..±6.1)
		# -------------------------------------------------------------------
		var pod_out := Node3D.new()
		pod_out.name = "OutriggerPodLeft" if s_i < 0 else "OutriggerPodRight"
		pod_out.position = Vector3(0.08, 0.16, side * 2.28)
		wing.add_child(pod_out)

		# Heavy vertical & longitudinal outrigger pylon frame
		box(pod_out, Vector3(4.55, 1.24, 0.94), hull_gunmetal, Vector3(-0.22, 0.0, 0.0))
		box(pod_out, Vector3(4.85, 0.36, 0.74), hull_bevel, Vector3(-0.08, 0.68, 0.0))
		# Stacked upper & lower forward-jutting weapon/sensor prongs with glowing blue tips!
		for py in [0.56, -0.44]:
			caps(pod_out, 0.20, 1.55, hull_bevel, Vector3(2.38, py, 0.0), Vector3(0.0, 0.0, 90.0))
			box(pod_out, Vector3(0.36, 0.11, 0.16), ion_blue, Vector3(2.96, py, side * 0.12))
		# 3 Beveled Team-Blue Outer Side Armor Blocks along the outer pod wall (visible in reference art!)
		for blk_i in range(3):
			var blk_x := -1.45 + float(blk_i) * 1.28
			box(pod_out, Vector3(0.96, 0.72, 0.22), team_panel, Vector3(blk_x, 0.02, side * 0.48))
			box(pod_out, Vector3(1.04, 0.80, 0.12), hull_obsidian, Vector3(blk_x, 0.02, side * 0.41))

static func _matriarch_vaelis(root: Node3D, team: Material, glow: Material) -> void:
	var carapace := mat("vaelis_carapace", Color("#3b234a"), Color("#7c3aed"), 0.35, 0.3, 0.45)
	var dark_chitin := mat("vaelis_dark_chitin", Color("#1e102b"), Color("#581c87"), 0.28, 0.36, 0.36)
	var psi := mat("vaelis_psi", Color("#e9a8ff"), Color("#c026d3"), 2.7, 0.0, 0.22)
	var psi_edge := mat("vaelis_psi_edge", Color("#fdf4ff"), Color("#e879f9"), 3.2, 0.0, 0.16)
	var bone := mat("vaelis_bone", Color("#8a6ba3"), Color.BLACK, 1.0, 0.2, 0.55)
	var fury_mat := mat("vaelis_fury_orb", Color("#f0abfc"), Color("#a21caf"), 2.8, 0.0, 0.20, 0.78)
	var gold_aura := mat("vaelis_assim_gold", Color("#fde047"), Color("#f59e0b"), 2.5, 0.0, 0.24, 0.74)

	ring(root, 0.94, 1.12, glow, Vector3(0.0, 0.12, 0.0))

	# Articulated reverse-jointed chitin legs
	for side_i in [-1, 1]:
		var side := float(side_i)
		var leg := Node3D.new()
		leg.name = "LegLeft" if side_i < 0 else "LegRight"
		leg.position = Vector3(-0.04, 0.96, side * 0.23)
		root.add_child(leg)
		caps(leg, 0.135, 0.54, carapace, Vector3(0.05, -0.23, 0.0), Vector3(0.0, 0.0, -14.0))
		caps(leg, 0.105, 0.54, dark_chitin, Vector3(-0.02, -0.64, 0.0), Vector3(0.0, 0.0, 12.0))
		cone(leg, 0.105, 0.32, bone, Vector3(0.13, -0.88, 0.0), Vector3(0.0, 0.0, -82.0), 5)

	# Articulated waist / spine pivot
	var body := Node3D.new()
	body.name = "BodyPivot"
	body.position = Vector3(0.0, 0.96, 0.0)
	root.add_child(body)

	caps(body, 0.23, 0.52, dark_chitin, Vector3(0.0, 0.18, 0.0))
	caps(body, 0.29, 0.66, carapace, Vector3(0.06, 0.56, 0.0), Vector3(0.0, 0.0, -8.0))
	box(body, Vector3(0.46, 0.36, 0.58), team, Vector3(0.08, 0.56, 0.0), Vector3(0.0, 0.0, -6.0))
	# Glowing psionic sternum heart-core
	sph(body, 0.145, psi_edge, Vector3(0.28, 0.58, 0.0), Vector3(0.72, 1.12, 0.86))

	for side_p in [-1.0, 1.0]:
		box(body, Vector3(0.30, 0.26, 0.12), team, Vector3(0.02, 0.18, side_p * 0.28), Vector3(side_p * 18.0, 0.0, 0.0))
		sph(body, 0.19, carapace, Vector3(0.06, 0.74, side_p * 0.38), Vector3(1.15, 0.85, 1.0))
		cone(body, 0.075, 0.36, bone, Vector3(-0.02, 0.90, side_p * 0.46), Vector3(side_p * -34.0, 0.0, 18.0), 5)

	# Sculpted Sovereign head, psionic eyes & carapace dreadlock crest
	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.12, 1.00, 0.0)
	body.add_child(head)
	sph(head, 0.25, dark_chitin, Vector3(0.02, 0.10, 0.0), Vector3(1.10, 1.15, 0.94))
	box(head, Vector3(0.16, 0.085, 0.29), psi_edge, Vector3(0.21, 0.11, 0.0))
	for side_h in [-1.0, 1.0]:
		cone(head, 0.085, 0.56, bone, Vector3(-0.04, 0.38, side_h * 0.18), Vector3(side_h * -22.0, 0.0, 22.0), 5)
		cone(head, 0.065, 0.72, dark_chitin, Vector3(-0.26, 0.10, side_h * 0.16), Vector3(side_h * -12.0, 0.0, 58.0), 5)
		cone(head, 0.045, 0.36, psi, Vector3(-0.54, -0.08, side_h * 0.22), Vector3(side_h * -14.0, 0.0, 66.0), 4)
	cone(head, 0.075, 0.78, dark_chitin, Vector3(-0.28, 0.16, 0.0), Vector3(0.0, 0.0, 56.0), 5)

	# Articulated Skeletal Razor Bone-Wings (Queen-of-Blades dorsal scythes)
	for side_w in [-1, 1]:
		var sw := float(side_w)
		var wing := Node3D.new()
		wing.name = "WingLeft" if side_w < 0 else "WingRight"
		wing.position = Vector3(-0.14, 0.72, sw * 0.22)
		body.add_child(wing)
		caps(wing, 0.085, 0.88, bone, Vector3(-0.18, 0.42, sw * 0.34), Vector3(sw * -32.0, 0.0, 24.0))
		sph(wing, 0.115, psi, Vector3(-0.30, 0.82, sw * 0.60))
		# Primary sweeping forward/upward scythe spur + blazing psionic plasma edge
		cone(wing, 0.125, 1.82, bone, Vector3(0.20, 1.24, sw * 0.82), Vector3(sw * -18.0, sw * -12.0, -54.0), 5)
		box(wing, Vector3(1.52, 0.055, 0.13), psi_edge, Vector3(0.24, 1.16, sw * 0.86), Vector3(sw * -18.0, sw * -12.0, 36.0))
		# Secondary fanned dorsal wing blades
		cone(wing, 0.095, 1.38, dark_chitin, Vector3(-0.22, 0.76, sw * 0.88), Vector3(sw * -42.0, 0.0, -28.0), 5)
		box(wing, Vector3(1.08, 0.045, 0.10), psi, Vector3(-0.18, 0.70, sw * 0.92), Vector3(sw * -42.0, 0.0, 62.0))
		cone(wing, 0.08, 1.06, bone, Vector3(-0.32, 0.26, sw * 0.74), Vector3(sw * -52.0, 0.0, -48.0), 5)

	# Articulated Psionic Claw Arms + weapon/spell muzzle sockets
	for side_a in [-1, 1]:
		var sa := float(side_a)
		var arm := Node3D.new()
		arm.name = "ArmLeft" if side_a < 0 else "ArmRight"
		arm.position = Vector3(0.10, 0.62, sa * 0.38)
		body.add_child(arm)
		caps(arm, 0.085, 0.44, dark_chitin, Vector3(0.14, -0.10, sa * 0.07), Vector3(0.0, sa * -10.0, -56.0))
		box(arm, Vector3(0.46, 0.13, 0.15), carapace, Vector3(0.42, -0.20, sa * 0.11), Vector3(0.0, sa * -8.0, -12.0))
		cone(arm, 0.065, 0.76, psi_edge, Vector3(0.80, -0.23, sa * 0.09), Vector3(0.0, sa * -5.0, -92.0), 4)
		cone(arm, 0.05, 0.58, psi, Vector3(0.72, -0.26, sa * 0.19), Vector3(0.0, sa * -14.0, -92.0), 4)
		var tip := Node3D.new()
		tip.name = "ClawTipLeft" if side_a < 0 else "ClawTipRight"
		tip.position = Vector3(1.08, -0.24, sa * 0.10)
		arm.add_child(tip)

	# Live Fury Vortex (1..5 stacks, hidden by default for clean HUD portraits)
	var fury_vortex := Node3D.new()
	fury_vortex.name = "FuryVortex"
	fury_vortex.visible = false
	root.add_child(fury_vortex)
	var fr1 := ring(fury_vortex, 1.05, 1.20, fury_mat, Vector3(0.0, 0.34, 0.0), Vector3(12.0, 0.0, -10.0))
	fr1.name = "OuterRing"
	fr1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fr2 := ring(fury_vortex, 0.76, 0.88, psi, Vector3(0.0, 0.88, 0.0), Vector3(-14.0, 0.0, 12.0))
	fr2.name = "InnerRing"
	fr2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for f_idx in range(5):
		var ang := float(f_idx) * TAU / 5.0
		var shard := cone(fury_vortex, 0.10, 0.44, psi_edge, Vector3(cos(ang) * 1.18, 0.62 + float(f_idx % 2) * 0.24, sin(ang) * 1.18), Vector3(18.0, 0.0, -24.0), 4)
		shard.name = "FuryShard_%d" % f_idx
		shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Live Golden Assimilation Aura Halo (hidden by default for clean HUD portraits)
	var assim := Node3D.new()
	assim.name = "AssimilationHalo"
	assim.visible = false
	root.add_child(assim)
	var ar1 := ring(assim, 1.38, 1.56, gold_aura, Vector3(0.0, 0.20, 0.0))
	ar1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ar2 := ring(assim, 0.72, 0.84, gold_aura, Vector3(0.0, 1.48, 0.0), Vector3(15.0, 0.0, -12.0))
	ar2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for a_idx in range(4):
		var aang := float(a_idx) * TAU / 4.0
		var gem := box(assim, Vector3(0.16, 0.34, 0.16), gold_aura, Vector3(cos(aang) * 1.36, 0.76, sin(aang) * 1.36), Vector3(20.0, 35.0, 18.0))
		gem.name = "AssimGem_%d" % a_idx
		gem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _basalt_debris(root: Node3D, r: float) -> void:
	var stone_a := mat("debris_a", Color("#4e5b68"), Color.BLACK, 1.0, 0.12, 0.92)
	var stone_b := mat("debris_b", Color("#343f4c"), Color.BLACK, 1.0, 0.15, 0.94)
	var seam := mat("debris_seam", Color("#fbbf24"), Color("#f59e0b"), 1.5, 0.0, 0.35)
	var s := clampf(r / 3.8, 0.9, 2.2)
	cyl(root, r * 0.88, r * 0.96, 0.36 * s, stone_b, Vector3(0, 0.18 * s, 0), Vector3.ZERO, 9)
	var chunks := [
		[Vector3(-1.05 * s, 0.95 * s, -0.55 * s), Vector3(1.45 * s, 0.95 * s, 1.15 * s), Vector3(14, 22, -10), stone_a],
		[Vector3(1.15 * s, 0.88 * s, 0.45 * s), Vector3(1.35 * s, 0.88 * s, 1.25 * s), Vector3(-12, -35, 16), stone_b],
		[Vector3(0.05 * s, 1.32 * s, -0.1 * s), Vector3(1.55 * s, 1.2 * s, 1.3 * s), Vector3(8, 52, 9), stone_a],
		[Vector3(-0.65 * s, 0.7 * s, 1.15 * s), Vector3(1.15 * s, 0.72 * s, 1.05 * s), Vector3(-18, 15, -14), stone_b],
		[Vector3(0.85 * s, 0.68 * s, -1.1 * s), Vector3(1.1 * s, 0.7 * s, 0.95 * s), Vector3(16, -24, 12), stone_a],
	]
	for entry in chunks:
		var mi := sph(root, 1.0, entry[3], entry[0], entry[1], 7)
		mi.rotation_degrees = entry[2]
	box(root, Vector3(r * 1.1, 0.14 * s, 0.2 * s), seam, Vector3(0.0, 1.08 * s, 0.05 * s), Vector3(10, 32, -8))
	box(root, Vector3(0.18 * s, 0.14 * s, r * 0.95), seam, Vector3(-0.1 * s, 0.96 * s, 0.0), Vector3(-8, 18, 12))

static func _rift_destroyer(root: Node3D, team: Material, _glow: Material) -> void:
	_build_psionic_hybrid(root, team, false)

static func _rift_dominator(root: Node3D, team: Material, _glow: Material) -> void:
	_build_psionic_hybrid(root, team, true)

static func _build_psionic_hybrid(root: Node3D, team: Material, is_major: bool) -> void:
	# 2x-scale levitating SC2-inspired Psionic Hybrid (Dominator = pearlescent silver-indigo arch-hybrid;
	# Destroyer = cobalt-azure shocklance hybrid) with tapered hovering fused-leg spire, sculpted angular
	# crowned cowl, wide bowed blade-gauntlets, and 4 seamless sinuous radiant psionic energy tentacles!
	var s := 1.24 if is_major else 0.96
	var prefix := "rdom2" if is_major else "rdest2"
	var armor_hi := mat(prefix + "_hi", Color("#bccde6") if is_major else Color("#5b9bd5"), Color.BLACK, 0.0, 0.58, 0.26)
	var armor_mid := mat(prefix + "_mid", Color("#5c7099") if is_major else Color("#1d4ed8"), Color.BLACK, 0.0, 0.50, 0.34)
	var carapace_dark := mat(prefix + "_dark", Color("#191738") if is_major else Color("#0f172a"), Color.BLACK, 0.0, 0.36, 0.48)
	var psi_core := mat(prefix + "_core", Color("#d8f3ff") if is_major else Color("#7dd3fc"), Color("#38bdf8") if is_major else Color("#0ea5e9"), 1.75 if is_major else 1.55, 0.0, 0.18)
	var psi_tentacle := mat(prefix + "_tent", Color("#cceeff") if is_major else Color("#67e8f9"), Color("#38bdf8") if is_major else Color("#0284c7"), 1.65 if is_major else 1.45, 0.0, 0.20, 0.94)
	var psi_halo := mat(prefix + "_halo", Color("#7dd3fc") if is_major else Color("#38bdf8"), Color("#0284c7"), 1.15, 0.0, 0.28, 0.28)

	# Ground psionic levitation distortion rings
	var aura := Node3D.new()
	aura.name = "GroundAura"
	root.add_child(aura)
	ring(aura, 1.25 * s, 1.52 * s, psi_halo, Vector3(0.0, 0.08, 0.0), Vector3.ZERO).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring(aura, 0.72 * s, 0.88 * s, team, Vector3(0.0, 0.06, 0.0), Vector3.ZERO).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var hover := Node3D.new()
	hover.name = "HoverPivot"
	hover.position = Vector3(0.0, 0.85 * s, 0.0)
	root.add_child(hover)

	# Tapered levitating lower body & pointed downward fused-hoof spire (signature Image 2 floating silhouette!)
	cyl(hover, 0.60 * s, 0.30 * s, 1.35 * s, carapace_dark, Vector3(-0.04 * s, 1.65 * s, 0.0), Vector3(0.0, 0.0, -6.0), 8)
	for side in [-1.0, 1.0]:
		box(hover, Vector3(0.68 * s, 1.24 * s, 0.42 * s), armor_hi, Vector3(0.10 * s, 1.72 * s, side * 0.40 * s), Vector3(side * -12.0, 0.0, -8.0))
		box(hover, Vector3(0.50 * s, 1.12 * s, 0.30 * s), armor_mid, Vector3(0.02 * s, 0.92 * s, side * 0.22 * s), Vector3(side * 8.0, 0.0, 6.0))
		cone(hover, 0.19 * s, 0.96 * s, carapace_dark, Vector3(-0.04 * s, 0.18 * s, side * 0.12 * s), Vector3(side * 4.0, 0.0, 174.0), 6)

	# V-tapered crystalline ribcage, glowing psionic heart rift & layered dorsal plates
	cyl(hover, 1.12 * s, 0.54 * s, 1.72 * s, carapace_dark, Vector3(0.08 * s, 2.95 * s, 0.0), Vector3(0.0, 0.0, -10.0), 8)
	sph(hover, 0.44 * s, psi_core, Vector3(0.40 * s, 3.05 * s, 0.0), Vector3(0.95, 1.25, 0.88), 12)
	for rib_i in range(3):
		var ry := (2.45 + float(rib_i) * 0.42) * s
		var rw := (0.60 + float(rib_i) * 0.22) * s
		for side in [-1.0, 1.0]:
			box(hover, Vector3(0.82 * s, 0.22 * s, rw), armor_hi if rib_i == 2 else armor_mid, Vector3(0.18 * s, ry, side * rw * 0.56), Vector3(side * -16.0, side * -12.0, -10.0))

	# Sleek Multi-Faceted Angular Crowned Cowl & Recessed Glowing Psionic Visage (Image 2!)
	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.30 * s, 4.02 * s, 0.0)
	hover.add_child(head)
	sph(head, 0.48 * s, carapace_dark, Vector3(0.26 * s, -0.04 * s, 0.0), Vector3(1.18, 0.95, 0.92), 12)
	# Sculpted swept-back central crest ridge + angled side hood chevrons
	box(head, Vector3(1.42 * s, 0.26 * s, 0.72 * s), armor_hi, Vector3(-0.12 * s, 0.36 * s, 0.0), Vector3(0.0, 0.0, 14.0))
	cone(head, 0.28 * s, 1.15 * s, armor_mid, Vector3(-0.78 * s, 0.58 * s, 0.0), Vector3(0.0, 0.0, 62.0), 5)
	for side in [-1.0, 1.0]:
		box(head, Vector3(1.18 * s, 0.20 * s, 0.68 * s), armor_mid, Vector3(-0.08 * s, 0.26 * s, side * 0.58 * s), Vector3(side * -22.0, side * 16.0, 10.0))
		box(head, Vector3(0.18 * s, 0.10 * s, 0.28 * s), psi_core, Vector3(0.74 * s, 0.02 * s, side * 0.22 * s), Vector3(0.0, side * -18.0, side * -8.0))
		# Upturned crescent crown horns atop hood (Image 2 top horns!)
		cone(head, 0.18 * s, (1.18 if is_major else 0.88) * s, armor_hi, Vector3(-0.38 * s, 0.64 * s, side * 0.72 * s), Vector3(side * -28.0, 0.0, 28.0), 5)
		cone(head, 0.12 * s, 0.68 * s, psi_core, Vector3(-0.52 * s, 1.02 * s, side * 0.94 * s), Vector3(side * -34.0, 0.0, 16.0), 5)
	sph(head, 0.13 * s, team, Vector3(0.46 * s, 0.38 * s, 0.0))

	# Wide razor-layered shoulder pauldrons & sweeping bowed blade-gauntlets (ArmLeft / ArmRight)
	for s_idx in range(2):
		var side := -1.0 if s_idx == 0 else 1.0
		var s_name := "Left" if s_idx == 0 else "Right"
		box(hover, Vector3(1.26 * s, 0.22 * s, 1.28 * s), armor_hi, Vector3(-0.02 * s, 3.86 * s, side * 1.36 * s), Vector3(side * -14.0, side * 12.0, -8.0))
		cone(hover, 0.28 * s, 1.38 * s, armor_mid, Vector3(-0.14 * s, 3.94 * s, side * 2.08 * s), Vector3(side * -78.0, 0.0, 12.0), 4)
		box(hover, Vector3(0.82 * s, 0.09 * s, 0.88 * s), psi_core, Vector3(0.05 * s, 3.75 * s, side * 1.32 * s), Vector3(side * -14.0, side * 12.0, -8.0))

		var arm := Node3D.new()
		arm.name = "Arm" + s_name
		arm.position = Vector3(0.18 * s, 3.52 * s, side * 1.34 * s)
		hover.add_child(arm)
		caps(arm, 0.24 * s, 1.32 * s, carapace_dark, Vector3(0.24 * s, -0.56 * s, side * 0.36 * s), Vector3(side * -22.0, 0.0, -18.0))
		box(arm, Vector3(0.42 * s, 1.08 * s, 0.34 * s), armor_mid, Vector3(0.28 * s, -0.52 * s, side * 0.42 * s), Vector3(side * -22.0, 0.0, -18.0))
		var fore := Node3D.new()
		fore.name = "Forearm" + s_name
		fore.position = Vector3(0.50 * s, -1.16 * s, side * 0.64 * s)
		arm.add_child(fore)
		box(fore, Vector3(0.52 * s, 1.68 * s, 0.28 * s), armor_hi, Vector3(0.32 * s, -0.72 * s, -side * 0.16 * s), Vector3(side * 16.0, side * -12.0, -24.0))
		cone(fore, 0.28 * s, 1.48 * s, armor_mid, Vector3(0.66 * s, -1.52 * s, -side * 0.40 * s), Vector3(side * 24.0, 0.0, -142.0), 4)
		box(fore, Vector3(0.16 * s, 1.88 * s, 0.13 * s), psi_core, Vector3(0.46 * s, -0.88 * s, -side * 0.18 * s), Vector3(side * 16.0, side * -12.0, -24.0))
		var palm := Node3D.new()
		palm.name = "Palm" + s_name
		palm.position = Vector3(0.74 * s, -1.22 * s, -side * 0.24 * s)
		fore.add_child(palm)
		sph(palm, 0.18 * s, psi_core, Vector3.ZERO)

	# 4 Seamlessly-Jointed Multi-Segment Radiant Psionic Energy Tentacles streaming wide in S-curves!
	var tent_mounts := [
		Vector3(-0.28 * s, 3.82 * s, -0.76 * s),
		Vector3(-0.28 * s, 3.82 * s, 0.76 * s),
		Vector3(-0.34 * s, 3.02 * s, -0.60 * s),
		Vector3(-0.34 * s, 3.02 * s, 0.60 * s),
	]
	var seg_count := 5 if is_major else 4
	for t_i in range(4):
		var side := -1.0 if (t_i % 2 == 0) else 1.0
		var upper := t_i < 2
		var t_root := Node3D.new()
		t_root.name = "Tentacle_%d" % t_i
		t_root.position = tent_mounts[t_i]
		t_root.rotation_degrees = Vector3(
			0.0,
			side * (64.0 if upper else 48.0),
			20.0 if upper else -10.0
		)
		hover.add_child(t_root)
		var parent_seg: Node3D = t_root
		var seg_len := (1.12 if is_major else 0.96) * s
		for seg_i in range(seg_count):
			var seg := Node3D.new()
			seg.name = "Seg_%d" % seg_i
			if seg_i > 0:
				seg.position = Vector3(-seg_len * 0.94, 0.0, 0.0)
			parent_seg.add_child(seg)
			var r_a := lerpf(0.14, 0.035, float(seg_i) / float(seg_count)) * s
			var r_b := lerpf(0.14, 0.02, float(seg_i + 1) / float(seg_count)) * s
			sph(seg, r_a * 1.05, psi_tentacle, Vector3.ZERO, Vector3.ONE, 8).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var core_cyl := cyl(seg, r_b, r_a, seg_len, psi_tentacle, Vector3(-seg_len * 0.48, 0.0, 0.0), Vector3(0.0, 0.0, -90.0), 8)
			core_cyl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var halo_cyl := cyl(seg, r_b * 1.75, r_a * 1.65, seg_len * 1.02, psi_halo, Vector3(-seg_len * 0.48, 0.0, 0.0), Vector3(0.0, 0.0, -90.0), 8)
			halo_cyl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent_seg = seg

static func _rift_behemoth(root: Node3D, team: Material, _glow: Material) -> void:
	# 2x-scale SC2 Hybrid Behemoth / Maar Colossus (Reference Image 1):
	# Obsidian-charcoal ribbed chitin carapace, deep blood-crimson dorsal fissures, flared 3-pronged crimson
	# crescent shoulder horns, 4 seamlessly-jointed red-tipped whip tendrils, horizontal crimson cyclops eye
	# laser flare + downward tusks, secondary inner talons, 3-toed legs, and colossal molten-red dual scythe-claws!
	var obs_dark := mat("rbeh3_dark", Color("#191a22"), Color.BLACK, 0.0, 0.36, 0.50)
	var obs_plate := mat("rbeh3_plate", Color("#2c2e3b"), Color.BLACK, 0.0, 0.44, 0.40)
	var obs_hi := mat("rbeh3_hi", Color("#3f4254"), Color.BLACK, 0.0, 0.48, 0.34)
	var tusk_mat := mat("rbeh3_tusk", Color("#7c757d"), Color.BLACK, 0.0, 0.22, 0.50)
	var crim_vein := mat("rbeh3_vein", Color("#d91414"), Color("#e60f0f"), 1.38, 0.0, 0.22)
	var crim_blade := mat("rbeh3_blade", Color("#ee1d0e"), Color("#ff1e08"), 1.65, 0.0, 0.18)
	var crim_hot := mat("rbeh3_hot", Color("#ff4810"), Color("#ff3306"), 1.88, 0.0, 0.16)
	var eye_flare := mat("rbeh3_eye", Color("#ff6674"), Color("#ff172b"), 2.15, 0.0, 0.14, 0.92)

	# Heavy 3-toed digitigrade monster legs with ribbed thighs & rear heel spurs
	for l_idx in range(2):
		var side := -1.0 if l_idx == 0 else 1.0
		var l_name := "LegLeft" if l_idx == 0 else "LegRight"
		var leg := Node3D.new()
		leg.name = l_name
		leg.position = Vector3(-0.22, 2.38, side * 1.18)
		root.add_child(leg)
		# Ribbed upper thigh angling forward-outward
		caps(leg, 0.54, 1.72, obs_dark, Vector3(0.30, -0.58, side * 0.16), Vector3(side * -10.0, 0.0, 26.0))
		for band_i in range(3):
			var bt := float(band_i) * 0.36
			cyl(leg, 0.56 - bt * 0.12, 0.58 - bt * 0.12, 0.24, obs_plate, Vector3(0.14 + bt * 0.42, -0.28 - bt * 0.52, side * (0.08 + bt * 0.14)), Vector3(side * -10.0, 0.0, 26.0), 10)
		# Backward digitigrade hock + 2 sharp rear heel spurs
		caps(leg, 0.42, 1.48, obs_plate, Vector3(-0.18, -1.46, side * 0.24), Vector3(side * 6.0, 0.0, -28.0))
		cone(leg, 0.16, 0.68, tusk_mat, Vector3(-0.62, -1.24, side * 0.24), Vector3(0.0, 0.0, 102.0), 5)
		cone(leg, 0.13, 0.54, tusk_mat, Vector3(-0.56, -1.56, side * 0.24), Vector3(0.0, 0.0, 108.0), 5)
		# Heavy planted 3-toed clawed foot at y = -2.38 (world ground y = 0.0)
		box(leg, Vector3(1.12, 0.34, 0.92), obs_dark, Vector3(0.24, -2.21, side * 0.24))
		for toe_i in [-1, 0, 1]:
			var tyaw := float(toe_i) * -22.0
			var tz := side * 0.24 + float(toe_i) * 0.30
			cone(leg, 0.19, 0.82, tusk_mat, Vector3(0.92, -2.22, tz), Vector3(0.0, tyaw, -86.0), 5)
		cone(leg, 0.15, 0.58, tusk_mat, Vector3(-0.44, -2.22, side * 0.24), Vector3(0.0, 0.0, 86.0), 5)

	var body := Node3D.new()
	body.name = "BodyPivot"
	body.position = Vector3(0.0, 2.38, 0.0)
	root.add_child(body)

	# Ribbed armored abdomen & waist flaring into colossal hunched carapace torso
	cyl(body, 1.08, 0.84, 1.35, obs_dark, Vector3(-0.08, 0.52, 0.0), Vector3(0.0, 0.0, -14.0), 10)
	for ab_i in range(3):
		box(body, Vector3(1.42, 0.22, 1.56 + float(ab_i) * 0.18), obs_plate, Vector3(0.05 + float(ab_i) * 0.08, 0.24 + float(ab_i) * 0.34, 0.0), Vector3(0.0, 0.0, -12.0))
	sph(body, 1.48, obs_dark, Vector3(0.28, 1.88, 0.0), Vector3(1.22, 1.08, 1.18), 14)
	# Subtle team emblem collar at waist back so team ownership remains readable without painting carapace
	ring(body, 0.92, 1.08, team, Vector3(-0.12, 0.14, 0.0), Vector3(0.0, 0.0, -8.0))

	# 6 Overlapping V-Chevron Dorsal Hunchback Plates with Glowing Molten-Crimson Fissures!
	for dp_i in range(6):
		var df := float(dp_i) / 5.0
		var dx := lerpf(0.88, -1.05, df)
		var dy := lerpf(3.25, 1.45, df * df) + sin(df * PI) * 0.48
		var dw := lerpf(1.35, 2.15, sin(df * PI * 0.85))
		box(body, Vector3(0.68, 0.32, dw), obs_hi, Vector3(dx, dy, 0.0), Vector3(0.0, 0.0, 22.0 - df * 38.0))
		box(body, Vector3(0.52, 0.16, dw * 1.04), crim_vein, Vector3(dx - 0.10, dy - 0.10, 0.0), Vector3(0.0, 0.0, 22.0 - df * 38.0))
		cone(body, 0.24, 0.78, obs_plate, Vector3(dx - 0.12, dy + 0.32, 0.0), Vector3(0.0, 0.0, 28.0 + df * 18.0), 4)

	# Flared Crescent Shoulder Crest Horns (3 blazing-crimson jagged prongs per shoulder — Image 1!)
	for s_idx in range(2):
		var side := -1.0 if s_idx == 0 else 1.0
		var crest := Node3D.new()
		crest.name = "ShoulderCrest" + ("Left" if s_idx == 0 else "Right")
		crest.position = Vector3(0.18, 2.48, side * 1.38)
		body.add_child(crest)
		# Sweeping dark-chitin crescent horn arch
		box(crest, Vector3(1.75, 0.38, 1.65), obs_plate, Vector3(-0.08, 0.48, side * 0.68), Vector3(side * -24.0, side * 16.0, -10.0))
		box(crest, Vector3(1.82, 0.14, 1.52), crim_vein, Vector3(0.04, 0.42, side * 0.64), Vector3(side * -24.0, side * 16.0, -10.0))
		# Inner forward-sweeping crimson blade horn + 2 outer crescent crimson prongs
		cone(crest, 0.32, 2.05, crim_blade, Vector3(0.86, 0.92, side * 0.38), Vector3(side * -14.0, side * -22.0, -64.0), 4)
		cone(crest, 0.26, 1.65, obs_dark, Vector3(0.62, 0.84, side * 0.42), Vector3(side * -14.0, side * -22.0, -64.0), 4)
		cone(crest, 0.26, 1.52, crim_blade, Vector3(0.18, 0.96, side * 1.32), Vector3(side * -46.0, side * 8.0, -32.0), 4)
		cone(crest, 0.22, 1.28, crim_vein, Vector3(-0.48, 0.86, side * 1.56), Vector3(side * -56.0, side * 24.0, 12.0), 4)

		# Seamlessly-Jointed 3-Segment Red-Tipped Dorsal Whip Tendrils (top corners of Image 1!)
		var whip := Node3D.new()
		whip.name = "Tendril" + ("Left" if s_idx == 0 else "Right")
		whip.position = Vector3(-0.32, 2.68, side * 1.48)
		whip.rotation_degrees = Vector3(0.0, side * 72.0, 26.0)
		body.add_child(whip)
		var w_len := 1.42
		sph(whip, 0.22, obs_dark, Vector3.ZERO)
		cyl(whip, 0.15, 0.22, w_len, obs_dark, Vector3(-w_len * 0.48, 0.0, 0.0), Vector3(0.0, 0.0, -90.0), 8)
		var whip_mid := Node3D.new()
		whip_mid.name = "Mid"
		whip_mid.position = Vector3(-w_len * 0.94, 0.0, 0.0)
		whip_mid.rotation_degrees = Vector3(0.0, side * -18.0, -14.0)
		whip.add_child(whip_mid)
		sph(whip_mid, 0.15, crim_vein, Vector3.ZERO)
		cyl(whip_mid, 0.10, 0.15, w_len, obs_plate, Vector3(-w_len * 0.48, 0.0, 0.0), Vector3(0.0, 0.0, -90.0), 8)
		var whip_tip := Node3D.new()
		whip_tip.name = "Tip"
		whip_tip.position = Vector3(-w_len * 0.94, 0.0, 0.0)
		whip_tip.rotation_degrees = Vector3(0.0, side * -14.0, 18.0)
		whip_mid.add_child(whip_tip)
		sph(whip_tip, 0.12, crim_hot, Vector3.ZERO)
		cone(whip_tip, 0.20, 1.65, crim_blade, Vector3(-0.78, 0.0, 0.0), Vector3(0.0, 0.0, 90.0), 4)
		cone(whip_tip, 0.13, 1.15, crim_hot, Vector3(-1.02, 0.05, 0.0), Vector3(0.0, 0.0, 86.0), 4)

		# Secondary lower spine red-tipped barb tendril
		var low_t := Node3D.new()
		low_t.name = "LowerTendril" + ("Left" if s_idx == 0 else "Right")
		low_t.position = Vector3(-0.28, 1.78, side * 1.42)
		low_t.rotation_degrees = Vector3(0.0, side * 78.0, -6.0)
		body.add_child(low_t)
		cyl(low_t, 0.11, 0.18, 1.05, obs_dark, Vector3(-0.50, 0.0, 0.0), Vector3(0.0, 0.0, -90.0), 7)
		cone(low_t, 0.15, 1.08, crim_blade, Vector3(-1.45, 0.0, 0.0), Vector3(0.0, 0.0, 90.0), 4)

	# Recessed Horned Skull, Blazing Pink-Crimson Cyclops Eye Horizontal Laser Flare & Downward Tusks
	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(1.32, 1.88, 0.0)
	body.add_child(head)
	sph(head, 0.72, obs_dark, Vector3(0.0, 0.08, 0.0), Vector3(1.18, 0.96, 0.98), 12)
	cone(head, 0.28, 1.28, obs_hi, Vector3(0.36, 0.78, 0.0), Vector3(0.0, 0.0, -14.0), 5)
	# Cyclops eye core + iconic wide horizontal pink-red anamorphic flare bar (Image 1!)
	sph(head, 0.19, crim_hot, Vector3(0.76, 0.06, 0.0))
	var flare_bar := box(head, Vector3(0.07, 0.075, 2.35), eye_flare, Vector3(0.84, 0.06, 0.0))
	flare_bar.name = "EyeFlare"
	flare_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Snarling jaw & twin downward-curving tusks
	box(head, Vector3(0.68, 0.28, 0.76), obs_plate, Vector3(0.36, -0.34, 0.0))
	for side in [-1.0, 1.0]:
		cone(head, 0.15, 0.92, tusk_mat, Vector3(0.56, -0.68, side * 0.34), Vector3(side * -10.0, 0.0, -162.0), 6)
		box(head, Vector3(0.16, 0.08, 0.28), crim_vein, Vector3(0.42, -0.44, side * 0.24))

	# Secondary Four-Armed Inner Claws tucked beneath the chest
	for ia_idx in range(2):
		var side := -1.0 if ia_idx == 0 else 1.0
		var i_arm := Node3D.new()
		i_arm.name = "InnerArm" + ("Left" if ia_idx == 0 else "Right")
		i_arm.position = Vector3(0.66, 0.92, side * 0.88)
		body.add_child(i_arm)
		caps(i_arm, 0.20, 0.95, obs_plate, Vector3(0.36, -0.28, side * 0.18), Vector3(side * -14.0, 0.0, -54.0))
		cone(i_arm, 0.15, 0.92, crim_blade, Vector3(0.86, -0.64, side * 0.14), Vector3(side * 12.0, 0.0, -128.0), 4)
		cone(i_arm, 0.11, 0.68, crim_vein, Vector3(0.74, -0.74, side * 0.32), Vector3(side * 6.0, 0.0, -138.0), 4)

	# Colossal Primary Spiked Arms & Molten-Crimson Dual Scythe-Claws!
	for a_idx in range(2):
		var side := -1.0 if a_idx == 0 else 1.0
		var s_name := "Left" if a_idx == 0 else "Right"
		var arm := Node3D.new()
		arm.name = "Arm" + s_name
		arm.position = Vector3(0.52, 1.82, side * 1.56)
		body.add_child(arm)
		# Hulking muscular upper arm + elbow spikes
		caps(arm, 0.46, 1.55, obs_dark, Vector3(0.32, -0.46, side * 0.44), Vector3(side * -26.0, 0.0, -34.0))
		cone(arm, 0.16, 0.72, obs_hi, Vector3(0.26, -0.58, side * 0.96), Vector3(side * -76.0, 0.0, 18.0), 5)
		cone(arm, 0.14, 0.62, obs_hi, Vector3(0.42, -0.86, side * 0.92), Vector3(side * -82.0, 0.0, 24.0), 5)

		var fore := Node3D.new()
		fore.name = "Forearm" + s_name
		fore.position = Vector3(0.68, -0.94, side * 0.76)
		arm.add_child(fore)
		caps(fore, 0.42, 1.25, obs_plate, Vector3(0.42, -0.34, -side * 0.14), Vector3(side * 14.0, 0.0, -56.0))
		# 3 dark chitin knuckle talons gripping the colossal molten-crimson scythe blade
		for f_i in [-1, 0, 1]:
			cone(fore, 0.14, 0.74, obs_hi, Vector3(0.76, -0.52 + float(f_i) * 0.12, -side * 0.12 + float(f_i) * 0.22), Vector3(0.0, float(f_i) * 14.0, -118.0), 5)
		# Colossal 3.6-unit molten-crimson scythe blade (obsidian dorsal spine + glowing crimson core + hot molten tip!)
		box(fore, Vector3(2.35, 0.22, 0.46), obs_dark, Vector3(1.52, -0.82, -side * 0.26), Vector3(side * 14.0, side * -16.0, -28.0))
		box(fore, Vector3(2.55, 0.16, 0.62), crim_vein, Vector3(1.66, -0.94, -side * 0.30), Vector3(side * 14.0, side * -16.0, -28.0))
		cone(fore, 0.36, 1.95, crim_blade, Vector3(2.72, -1.42, -side * 0.54), Vector3(side * 18.0, side * -18.0, -118.0), 4)
		cone(fore, 0.22, 1.25, crim_hot, Vector3(3.02, -1.58, -side * 0.62), Vector3(side * 18.0, side * -18.0, -118.0), 4)
		var tip := Node3D.new()
		tip.name = "ScytheTip" + s_name
		tip.position = Vector3(3.35, -1.72, -side * 0.68)
		fore.add_child(tip)

static func _rift_reaver(root: Node3D, team: Material, _glow: Material) -> void:
	# 2x-scale SC2 Hybrid Reaver (Reference Image 3):
	# Deep bruised-violet/purple chitinous brute with glowing electric-cyan psionic circuit veins,
	# swept-back Hydralisk/Hybrid horned head crest, hanging biomechanical dreadlock cords, bone jaw tusks,
	# bone-spiked forearms, secondary inner mantis-scythes, heavy counterbalance tail, and 3-toed legs!
	var plum_dark := mat("rr2_dark", Color("#21192d"), Color.BLACK, 1.0, 0.34, 0.52)
	var plum_mid := mat("rr2_mid", Color("#372a4b"), Color.BLACK, 1.0, 0.38, 0.44)
	var plum_hi := mat("rr2_hi", Color("#4e3c69"), Color.BLACK, 1.0, 0.42, 0.38)
	var bone_mat := mat("rr2_bone", Color("#d4c7a9"), Color.BLACK, 1.0, 0.16, 0.54)
	var cyan_vein := mat("rr2_cyan", Color("#22d3ee"), Color("#06b6d4"), 2.7, 0.0, 0.18)
	var blade_dark := mat("rr2_blade", Color("#171821"), Color.BLACK, 1.0, 0.58, 0.32)

	# Heavy ribbed 3-toed digitigrade legs with ivory bone heel spurs & toe claws
	for l_idx in range(2):
		var side := -1.0 if l_idx == 0 else 1.0
		var leg := Node3D.new()
		leg.name = "LegLeft" if l_idx == 0 else "LegRight"
		leg.position = Vector3(-0.18, 1.98, side * 0.94)
		root.add_child(leg)
		caps(leg, 0.44, 1.46, plum_mid, Vector3(0.26, -0.48, side * 0.12), Vector3(side * -8.0, 0.0, 28.0))
		for band_i in range(3):
			var bt := float(band_i) * 0.32
			cyl(leg, 0.45 - bt * 0.08, 0.47 - bt * 0.08, 0.20, plum_hi, Vector3(0.12 + bt * 0.36, -0.24 - bt * 0.44, side * (0.06 + bt * 0.10)), Vector3(side * -8.0, 0.0, 28.0), 9)
		caps(leg, 0.35, 1.26, plum_dark, Vector3(-0.16, -1.24, side * 0.18), Vector3(side * 5.0, 0.0, -28.0))
		cone(leg, 0.12, 0.52, bone_mat, Vector3(-0.52, -1.06, side * 0.18), Vector3(0.0, 0.0, 104.0), 5)
		cone(leg, 0.10, 0.42, bone_mat, Vector3(-0.46, -1.34, side * 0.18), Vector3(0.0, 0.0, 110.0), 5)
		box(leg, Vector3(0.94, 0.28, 0.78), plum_dark, Vector3(0.22, -1.84, side * 0.18))
		for toe_i in [-1, 0, 1]:
			var tz := side * 0.18 + float(toe_i) * 0.25
			cone(leg, 0.16, 0.68, bone_mat, Vector3(0.78, -1.85, tz), Vector3(0.0, float(toe_i) * -20.0, -86.0), 5)

	var body := Node3D.new()
	body.name = "BodyPivot"
	body.position = Vector3(0.0, 1.98, 0.0)
	root.add_child(body)

	# Thick segmented counterbalance tail jutting behind pelvis (Image 3 left!)
	var tail := Node3D.new()
	tail.name = "Tail"
	tail.position = Vector3(-0.52, 0.12, 0.0)
	body.add_child(tail)
	caps(tail, 0.42, 1.25, plum_mid, Vector3(-0.48, -0.06, 0.0), Vector3(0.0, 0.0, 82.0))
	cone(tail, 0.36, 1.35, plum_dark, Vector3(-1.38, 0.08, 0.0), Vector3(0.0, 0.0, 74.0), 7)

	# Muscular hunched violet-chitin torso + cyan-veined shoulder carapaces
	cyl(body, 0.88, 0.68, 1.18, plum_dark, Vector3(-0.04, 0.48, 0.0), Vector3(0.0, 0.0, -16.0), 9)
	sph(body, 1.18, plum_mid, Vector3(0.26, 1.48, 0.0), Vector3(1.24, 1.02, 1.12), 12)
	ring(body, 0.74, 0.88, team, Vector3(-0.08, 0.12, 0.0), Vector3(0.0, 0.0, -10.0))
	for s_idx in range(2):
		var side := -1.0 if s_idx == 0 else 1.0
		box(body, Vector3(1.38, 0.30, 1.12), plum_hi, Vector3(0.18, 1.88, side * 1.08), Vector3(side * -18.0, side * 14.0, -14.0))
		# Electric-cyan circuit vein inlays across shoulder carapace
		box(body, Vector3(1.22, 0.09, 0.12), cyan_vein, Vector3(0.22, 2.02, side * 0.98), Vector3(side * -18.0, side * 14.0, -14.0))
		box(body, Vector3(0.86, 0.09, 0.10), cyan_vein, Vector3(0.12, 1.98, side * 1.26), Vector3(side * -18.0, side * 26.0, -14.0))

	# Swept-back Cyan-Veined Horned Crest, Dreadlock Nerve Cords & Tusked Fanged Jaw (Image 3!)
	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0.92, 1.96, 0.0)
	body.add_child(head)
	sph(head, 0.64, plum_mid, Vector3(0.18, -0.06, 0.0), Vector3(1.22, 0.94, 0.92), 12)
	# Massive swept-back curved chitinous crown arching backward into an upturned rear horn!
	box(head, Vector3(2.15, 0.42, 1.32), plum_hi, Vector3(-0.56, 0.56, 0.0), Vector3(0.0, 0.0, 16.0))
	cone(head, 0.48, 1.85, plum_dark, Vector3(-1.82, 0.86, 0.0), Vector3(0.0, 0.0, 68.0), 6)
	cone(head, 0.24, 0.95, plum_hi, Vector3(-2.46, 1.18, 0.0), Vector3(0.0, 0.0, 42.0), 5)
	# Branching glowing electric-cyan veins running from the brow back along the crest
	box(head, Vector3(2.10, 0.09, 0.13), cyan_vein, Vector3(-0.42, 0.78, 0.0), Vector3(0.0, 0.0, 16.0))
	for side in [-1.0, 1.0]:
		cone(head, 0.28, 1.45, plum_mid, Vector3(-1.18, 0.52, side * 0.72), Vector3(side * -24.0, side * 18.0, 58.0), 5)
		box(head, Vector3(1.55, 0.08, 0.11), cyan_vein, Vector3(-0.52, 0.72, side * 0.42), Vector3(side * -12.0, side * 16.0, 16.0))
		box(head, Vector3(0.75, 0.08, 0.10), cyan_vein, Vector3(0.28, 0.44, side * 0.30), Vector3(0.0, side * -28.0, -24.0))
		# Glowing cyan eyes, bone teeth & long downward-curving ivory jaw tusks!
		sph(head, 0.11, cyan_vein, Vector3(0.84, 0.06, side * 0.26))
		cone(head, 0.14, 0.88, bone_mat, Vector3(0.74, -0.58, side * 0.34), Vector3(side * -8.0, 0.0, -166.0), 6)
		for tooth_i in range(3):
			cone(head, 0.06, 0.24, bone_mat, Vector3(0.46 + float(tooth_i) * 0.14, -0.26, side * 0.24), Vector3(0.0, 0.0, -175.0), 4)
	# 6 Hanging Dark Biomechanical Dreadlock / Nerve-Cord Tendrils under the crest
	for c_i in range(6):
		var c_side := -1.0 if (c_i % 2 == 0) else 1.0
		var c_row := float(int(c_i / 2))
		var cord := cyl(head, 0.055, 0.095, 1.48 - c_row * 0.12, plum_dark,
			Vector3(-0.62 - c_row * 0.36, -0.34, c_side * (0.48 + c_row * 0.14)),
			Vector3(c_side * -8.0, 0.0, 10.0 + c_row * 4.0), 6)
		cord.name = "Cord_%d" % c_i

	# Secondary Lower Inner Mantis-Scythes (four-armed Hybrid Reaver anatomy!)
	for ia_idx in range(2):
		var side := -1.0 if ia_idx == 0 else 1.0
		var i_arm := Node3D.new()
		i_arm.name = "InnerArm" + ("Left" if ia_idx == 0 else "Right")
		i_arm.position = Vector3(0.54, 0.82, side * 0.74)
		body.add_child(i_arm)
		caps(i_arm, 0.18, 0.88, plum_mid, Vector3(0.32, -0.24, side * 0.12), Vector3(side * -12.0, 0.0, -56.0))
		box(i_arm, Vector3(1.35, 0.12, 0.28), blade_dark, Vector3(0.92, -0.62, -side * 0.08), Vector3(side * 12.0, side * -12.0, -32.0))
		box(i_arm, Vector3(1.15, 0.06, 0.08), cyan_vein, Vector3(0.96, -0.60, -side * 0.08), Vector3(side * 12.0, side * -12.0, -32.0))

	# Primary Bone-Spiked Forearms & Massive Cyan-Veined Dark Scythe-Blades!
	for a_idx in range(2):
		var side := -1.0 if a_idx == 0 else 1.0
		var s_name := "Left" if a_idx == 0 else "Right"
		var arm := Node3D.new()
		arm.name = "Arm" + s_name
		arm.position = Vector3(0.42, 1.54, side * 1.26)
		body.add_child(arm)
		caps(arm, 0.38, 1.32, plum_mid, Vector3(0.28, -0.42, side * 0.32), Vector3(side * -22.0, 0.0, -32.0))

		var fore := Node3D.new()
		fore.name = "Forearm" + s_name
		fore.position = Vector3(0.58, -0.82, side * 0.56)
		arm.add_child(fore)
		caps(fore, 0.34, 1.18, plum_hi, Vector3(0.42, -0.24, -side * 0.10), Vector3(side * 12.0, 0.0, -64.0))
		# 3 Ivory Bone Spikes along the forearm ridge (signature Image 3 detail!)
		for sp_i in range(3):
			cone(fore, 0.11, 0.52 - float(sp_i) * 0.06, bone_mat,
				Vector3(0.12 + float(sp_i) * 0.26, -0.18 - float(sp_i) * 0.08, side * 0.28),
				Vector3(side * -72.0, 0.0, 26.0), 5)
		# Massive curved dark-chitin scythe blade etched with glowing cyan lightning-circuit veins!
		box(fore, Vector3(2.15, 0.18, 0.48), blade_dark, Vector3(1.36, -0.86, -side * 0.22), Vector3(side * 12.0, side * -14.0, -36.0))
		cone(fore, 0.30, 1.65, blade_dark, Vector3(2.34, -1.48, -side * 0.44), Vector3(side * 16.0, side * -16.0, -124.0), 4)
		box(fore, Vector3(2.35, 0.08, 0.12), cyan_vein, Vector3(1.48, -0.92, -side * 0.25), Vector3(side * 12.0, side * -14.0, -36.0))
		box(fore, Vector3(0.95, 0.08, 0.10), cyan_vein, Vector3(1.22, -0.78, -side * 0.14), Vector3(side * 12.0, side * 12.0, -18.0))
		box(fore, Vector3(0.85, 0.08, 0.10), cyan_vein, Vector3(1.86, -1.18, -side * 0.34), Vector3(side * 12.0, side * -28.0, -48.0))
		var tip := Node3D.new()
		tip.name = "ScytheTip" + s_name
		tip.position = Vector3(2.88, -1.84, -side * 0.56)
		fore.add_child(tip)

static func _rift_nemesis(root: Node3D, team: Material, _glow: Material) -> void:
	# 2x-scale Airborne Void-Winged Hybrid Sovereign (crosses void chasms in Co-op!)
	var obs_hull := mat("rnem2_hull", Color("#1b192b"), Color.BLACK, 1.0, 0.44, 0.40)
	var wing_plate := mat("rnem2_plate", Color("#2e2647"), Color.BLACK, 1.0, 0.48, 0.36)
	var void_glow := mat("rnem2_void", Color("#e879f9"), Color("#9333ea"), 2.9, 0.0, 0.18)
	var void_halo := mat("rnem2_halo", Color("#d8b4fe"), Color("#7e22ce"), 2.0, 0.0, 0.24, 0.38)
	var tusk_mat := mat("rnem2_tusk", Color("#b8ad9e"), Color.BLACK, 1.0, 0.22, 0.50)

	var rig := Node3D.new()
	rig.name = "FlightRig"
	rig.position = Vector3(0.0, 0.65, 0.0)
	root.add_child(rig)

	# Predatory forward-pitched Hybrid Sovereign carapace torso + glowing void rift core
	caps(rig, 0.92, 3.65, obs_hull, Vector3(0.15, 0.42, 0.0), Vector3(0.0, 0.0, 80.0))
	sph(rig, 0.64, void_glow, Vector3(0.56, 0.38, 0.0), Vector3(1.25, 0.88, 1.05), 12)
	ring(rig, 1.18, 1.40, team, Vector3(-0.22, 0.42, 0.0), Vector3(16.0, 0.0, 0.0))
	for sp_i in range(4):
		var sx := 0.85 - float(sp_i) * 0.68
		box(rig, Vector3(0.56, 0.26, 1.48 - float(sp_i) * 0.16), wing_plate, Vector3(sx, 0.98 - float(sp_i) * 0.08, 0.0), Vector3(0.0, 0.0, 12.0))
		box(rig, Vector3(0.42, 0.12, 1.54 - float(sp_i) * 0.16), void_glow, Vector3(sx - 0.08, 0.88 - float(sp_i) * 0.08, 0.0), Vector3(0.0, 0.0, 12.0))

	# Crowned Hybrid skull, violet horizontal eye flare, tusks & twin forward Phase-Scythe Talons
	sph(rig, 0.62, wing_plate, Vector3(1.88, 0.62, 0.0), Vector3(1.25, 0.92, 0.96), 12)
	cone(rig, 0.32, 1.35, obs_hull, Vector3(1.52, 1.18, 0.0), Vector3(0.0, 0.0, 48.0), 5)
	box(rig, Vector3(0.08, 0.08, 1.85), void_glow, Vector3(2.54, 0.64, 0.0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for side in [-1.0, 1.0]:
		cone(rig, 0.13, 0.76, tusk_mat, Vector3(2.26, 0.18, side * 0.32), Vector3(0.0, 0.0, -148.0), 5)
		var s_name := "Left" if side < 0.0 else "Right"
		caps(rig, 0.24, 1.35, wing_plate, Vector3(1.52, 0.12, side * 0.98), Vector3(side * -18.0, side * -14.0, -76.0))
		cone(rig, 0.26, 1.85, void_glow, Vector3(2.68, 0.02, side * 0.84), Vector3(0.0, side * -12.0, -92.0), 4)
		var talon := Node3D.new()
		talon.name = "Talon" + s_name
		talon.position = Vector3(3.32, 0.0, side * 0.72)
		rig.add_child(talon)

	# Massive Articulated Biomechanical Chitin-and-Energy Swept Wings (7.6-unit wingspan!)
	for w_idx in range(2):
		var side := -1.0 if w_idx == 0 else 1.0
		var wing := Node3D.new()
		wing.name = "Wing" + ("Left" if w_idx == 0 else "Right")
		wing.position = Vector3(0.24, 0.68, side * 0.92)
		rig.add_child(wing)
		box(wing, Vector3(1.95, 0.20, 2.35), wing_plate, Vector3(-0.22, 0.18, side * 1.18), Vector3(side * 12.0, side * -16.0, 0.0))
		box(wing, Vector3(1.45, 0.14, 2.15), obs_hull, Vector3(-0.82, 0.34, side * 2.95), Vector3(side * 6.0, side * -28.0, 0.0))
		cone(wing, 0.24, 1.95, void_glow, Vector3(-1.35, 0.38, side * 3.85), Vector3(side * -82.0, side * -28.0, 18.0), 4)
		box(wing, Vector3(2.15, 0.09, 1.85), void_halo, Vector3(-0.56, 0.14, side * 1.85), Vector3(side * 10.0, side * -20.0, 0.0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 2 Trailing Articulated Void Energy Tail Tendrils
	for t_i in range(2):
		var side := -1.0 if t_i == 0 else 1.0
		var t_root := Node3D.new()
		t_root.name = "Tentacle_%d" % t_i
		t_root.position = Vector3(-1.55, 0.36, side * 0.42)
		t_root.rotation_degrees = Vector3(0.0, side * 16.0, 0.0)
		rig.add_child(t_root)
		var p_seg: Node3D = t_root
		for seg_i in range(3):
			var seg := Node3D.new()
			seg.name = "Seg_%d" % seg_i
			if seg_i > 0:
				seg.position = Vector3(-1.18, 0.0, 0.0)
			p_seg.add_child(seg)
			var ra := lerpf(0.18, 0.05, float(seg_i) / 3.0)
			var rb := lerpf(0.18, 0.03, float(seg_i + 1) / 3.0)
			cyl(seg, rb, ra, 1.24, void_glow, Vector3(-0.60, 0.0, 0.0), Vector3(0.0, 0.0, -90.0), 7).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			p_seg = seg

static func _rift_monolith(root: Node3D, r: float, team: Material, glow: Material) -> void:
	var obsidian := mat("mono_obs", Color("#1e1b2e"), Color.BLACK, 1.0, 0.35, 0.55)
	var trim := mat("mono_trim", Color("#9f7aea"), Color("#7c3aed"), 1.3, 0.25, 0.35)
	cyl(root, r * 0.9, r, 0.45, obsidian, Vector3(0, 0.22, 0), Vector3.ZERO, 8)
	cyl(root, r * 0.64, r * 0.78, 0.4, team, Vector3(0, 0.62, 0), Vector3.ZERO, 8)
	cyl(root, 0.52, 1.25, 5.4, obsidian, Vector3(0, 3.4, 0), Vector3.ZERO, 4)
	cone(root, 0.65, 1.6, glow, Vector3(0, 6.7, 0), Vector3.ZERO, 4)
	for i in range(4):
		var ang := TAU * float(i) / 4.0 + PI * 0.25
		var off := Vector3(cos(ang), 0, sin(ang)) * (r * 0.68)
		box(root, Vector3(0.45, 2.8, 0.45), obsidian, off + Vector3(0, 1.8, 0), Vector3(0, -rad_to_deg(ang), 10))
		var shard := Node3D.new()
		shard.name = "Shard%d" % i
		shard.position = Vector3(cos(ang) * 2.1, 3.0 + float(i % 2) * 0.7, sin(ang) * 2.1)
		root.add_child(shard)
		cone(shard, 0.24, 0.95, trim, Vector3.ZERO, Vector3.ZERO, 4)
	var halo := ring(root, 1.35, 1.55, trim, Vector3(0, 4.4, 0), Vector3.ZERO)
	halo.name = "Halo"

static func _void_skimmer(root: Node3D, team: Material, glow: Material) -> void:
	var m := _alien_mats()
	var hull := mat("vs_hull", Color("#312e54"), Color.BLACK, 1.0, 0.45, 0.38)
	var thruster := mat("vs_thrust", Color("#38bdf8"), Color("#0284c7"), 2.4, 0.0, 0.2)
	var rig := Node3D.new()
	rig.name = "FlightRig"
	rig.position = Vector3(0, 0.35, 0)
	root.add_child(rig)
	sph(rig, 0.72, hull, Vector3(0.1, 0, 0), Vector3(1.65, 0.42, 0.85), 16)
	sph(rig, 0.36, thruster, Vector3(0.42, 0.14, 0), Vector3(1.3, 0.55, 0.85), 12)
	ring(rig, 0.42, 0.56, m[1], Vector3(-0.15, 0.06, 0), Vector3.ZERO)
	for side in [-1.0, 1.0]:
		box(rig, Vector3(1.35, 0.1, 0.95), m[0], Vector3(-0.15, 0.0, side * 0.92), Vector3(side * -8.0, side * -28.0, 0))
		box(rig, Vector3(0.95, 0.08, 0.24), team, Vector3(-0.1, 0.07, side * 0.88), Vector3(0, side * -28.0, 0))
		cyl(rig, 0.05, 0.08, 1.25, m[1], Vector3(1.05, -0.05, side * 0.36), Vector3(0, 0, -90), 8)
		sph(rig, 0.14, glow, Vector3(-0.95, 0.0, side * 0.38))

static func _vault_borer(root: Node3D, r: float, _glow: Material) -> void:
	# Subterranean Void Thrasher boss aesthetic:
	# 1) Deep volcanic molten-orange ground crater with jagged scorched-basalt rim chunks
	# 2) Tall striated pink-rose/mauve subterranean muscular stalk rising from the molten pit
	# 3) Angular craggy dark charcoal-slate horned dorsal crest + downward twin fangs
	# 4) Two colossal wide-arching curved scythe-crusher forelimbs with dusty indigo-violet tips
	# 5) Four towering dorsal arachnid scythe-legs hooking downward into razor bone-lavender tips
	var scorched_rock := mat("vb_scorched_rock", Color("#191514"), Color("#2e0f02"), 0.14, 0.06, 0.94)
	var basalt_tooth := mat("vb_basalt_tooth", Color("#28211e"), Color("#5c1d06"), 0.20, 0.10, 0.88)
	var ember_rock := mat("vb_ember_rock", Color("#3b1c10"), Color("#c2410c"), 0.55, 0.08, 0.82)
	var magma_orange := mat("vb_magma_orange", Color("#ea580c"), Color("#dc2626"), 1.55, 0.0, 0.30)
	var magma_amber := mat("vb_magma_amber", Color("#fb923c"), Color("#f97316"), 1.85, 0.0, 0.24)

	var flesh_dark := mat("vb_flesh_dark", Color("#6b2848"), Color("#3f1028"), 0.24, 0.05, 0.68)
	var flesh_mid := mat("vb_flesh_mid", Color("#b85d80"), Color("#78254a"), 0.34, 0.05, 0.58)
	var flesh_bright := mat("vb_flesh_bright", Color("#e28eaa"), Color("#a83e68"), 0.44, 0.04, 0.50)
	var throat_core := mat("vb_throat_core", Color("#f0abfc"), Color("#a855f7"), 2.25, 0.0, 0.22)

	var chitin_obsidian := mat("vb_chitin_obs", Color("#161b19"), Color.BLACK, 1.0, 0.20, 0.58)
	var chitin_slate := mat("vb_chitin_slate", Color("#262f2b"), Color("#0d1210"), 0.10, 0.22, 0.50)
	var chitin_ridge := mat("vb_chitin_ridge", Color("#3c4842"), Color("#161e1b"), 0.12, 0.24, 0.44)

	var claw_violet_mid := mat("vb_claw_violet_mid", Color("#3d3163"), Color("#2b1e4f"), 0.32, 0.22, 0.40)
	var claw_violet_tip := mat("vb_claw_violet_tip", Color("#6f58b5"), Color("#563d9e"), 0.58, 0.18, 0.34)
	var dorsal_tip_ivory := mat("vb_dorsal_ivory", Color("#e4ddf5"), Color("#9f86e8"), 0.78, 0.14, 0.28)
	var eye_glare := mat("vb_eye_glare", Color("#fde68a"), Color("#f97316"), 2.6, 0.0, 0.18)

	# -----------------------------------------------------------------------
	# 1. Stationary Molten Ground Fissure Crater (stays planted in terrain)
	# -----------------------------------------------------------------------
	var crater := Node3D.new()
	crater.name = "FissureCrater"
	root.add_child(crater)

	var crater_r := maxf(3.0, r)
	var bloom_q := quad(crater, Vector2(crater_r * 3.4, crater_r * 3.4), molten_fissure_bloom_mat(0.74, 3.05), Vector3(0.0, 0.05, 0.0), Vector3(-90.0, 0.0, 0.0))
	bloom_q.name = "GroundBloom"
	bloom_q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Irregular torn volcanic caldera skirt + churning deep-orange molten fissure pool
	cyl(crater, crater_r * 0.84, crater_r * 1.18, 0.30, scorched_rock, Vector3(0.0, 0.15, 0.0), Vector3.ZERO, 20)
	var pool := cyl(crater, crater_r * 0.78, crater_r * 0.78, 0.16, molten_fissure_pool_mat(), Vector3(0.0, 0.23, 0.0), Vector3.ZERO, 28)
	pool.name = "MagmaPool"
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var outer_rim := ring(crater, crater_r * 0.68, crater_r * 0.84, magma_orange, Vector3(0.0, 0.32, 0.0))
	outer_rim.name = "OuterRim"
	outer_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var inner_rim := ring(crater, crater_r * 0.44, crater_r * 0.56, magma_amber, Vector3(0.0, 0.30, 0.0))
	inner_rim.name = "InnerRim"
	inner_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Organic jagged upturned basalt slabs & ember-heated inner boulders around crater lip
	for i in range(14):
		var ang := TAU * float(i) / 14.0 + sin(float(i) * 2.3) * 0.10
		var out_dir := Vector2(cos(ang), sin(ang))
		var slab_r := crater_r * (0.86 + 0.08 * float(i % 3))
		var slab_h := 0.62 + 0.32 * float((i * 7) % 3)
		var slab_w := 0.54 + 0.14 * float(i % 2)
		cyl(crater, 0.12, slab_w, slab_h, basalt_tooth if (i % 2 == 0) else scorched_rock,
			Vector3(out_dir.x * slab_r, slab_h * 0.38 + 0.08, out_dir.y * slab_r),
			Vector3(-out_dir.y * 28.0, rad_to_deg(-ang) + 18.0, out_dir.x * 28.0), 5)
		if i % 2 == 0:
			sph(crater, 0.36, ember_rock,
				Vector3(out_dir.x * (crater_r * 0.80), 0.28, out_dir.y * (crater_r * 0.80)),
				Vector3(1.25, 0.68, 0.92), 7)

	var crater_light := OmniLight3D.new()
	crater_light.name = "CraterLight"
	crater_light.position = Vector3(0.38, 1.05, 0.0)
	crater_light.light_color = Color("#ff5e14")
	crater_light.light_energy = 1.75
	crater_light.omni_range = 9.2
	crater.add_child(crater_light)

	# -----------------------------------------------------------------------
	# 2. Articulated Subterranean Void Thrasher Upper Body
	# -----------------------------------------------------------------------
	var body := Node3D.new()
	body.name = "ThrasherBody"
	root.add_child(body)

	# 2A. Tall striated pink-rose/mauve subterranean fleshy stalk rising clearly above the pit
	cyl(body, 0.96, 1.46, 2.35, flesh_dark, Vector3(0.04, 1.22, 0.0), Vector3(0.0, 0.0, -9.0), 16)
	cyl(body, 0.84, 1.22, 2.15, flesh_mid, Vector3(0.26, 1.38, 0.0), Vector3(0.0, 0.0, -12.0), 14)
	sph(body, 0.78, flesh_bright, Vector3(0.64, 1.62, 0.0), Vector3(0.92, 1.42, 0.86), 14)

	# Pronounced diagonal sinew muscle bundles & bone throat-spikes (clearly visible from RTS camera)
	for s_idx in range(7):
		var s_ang := lerpf(-1.18, 1.18, float(s_idx) / 6.0)
		var sx := cos(s_ang) * 0.88 + 0.24
		var sz := sin(s_ang) * 0.92
		caps(body, 0.16, 1.95, flesh_bright if (s_idx % 2 == 0) else flesh_mid,
			Vector3(sx, 1.34, sz), Vector3(sz * 10.0, 0.0, -13.0))
	for side in [-1.0, 1.0]:
		cone(body, 0.13, 0.72, dorsal_tip_ivory, Vector3(1.06, 1.86, side * 0.34), Vector3(0.0, side * -18.0, -58.0), 5)
		cone(body, 0.11, 0.58, dorsal_tip_ivory, Vector3(0.96, 1.28, side * 0.48), Vector3(0.0, side * -28.0, -68.0), 5)
		# Exposed pink-mauve muscle sinew at upper shoulder sockets flanking the head crest
		sph(body, 0.46, flesh_bright, Vector3(0.32, 2.74, side * 0.88), Vector3(1.12, 0.88, 0.86), 10)

	# 2B. Craggy angular dark charcoal-slate armored mantle & segmented dorsal plates (no round ball!)
	cyl(body, 0.98, 1.34, 1.45, chitin_slate, Vector3(-0.14, 2.72, 0.0), Vector3(0.0, 0.0, -18.0), 7)
	cyl(body, 0.74, 1.12, 1.28, chitin_obsidian, Vector3(-0.56, 2.42, 0.0), Vector3(0.0, 0.0, 24.0), 6)
	for p_i in range(4):
		var px := -0.10 - float(p_i) * 0.38
		var py := 3.32 - float(p_i) * 0.26
		cone(body, 0.54 - float(p_i) * 0.07, 0.95, chitin_ridge if (p_i % 2 == 0) else chitin_slate,
			Vector3(px, py, 0.0), Vector3(0.0, 0.0, 28.0 + float(p_i) * 7.0), 5)
	for side in [-1.0, 1.0]:
		# Angular armored deltoid / scapular hoods
		cyl(body, 0.36, 0.78, 1.18, chitin_slate, Vector3(0.18, 2.86, side * 1.08), Vector3(side * 34.0, 0.0, -14.0), 6)
		cone(body, 0.24, 0.92, chitin_ridge, Vector3(0.04, 3.36, side * 1.16), Vector3(side * -24.0, 0.0, 14.0), 5)

	# 2C. Towering Ridged Triangular Skull Crest, Slit Eyes & Long Downward Fangs
	var head := Node3D.new()
	head.name = "HeadCrest"
	head.position = Vector3(0.68, 2.82, 0.0)
	body.add_child(head)

	# Tall sharp 5-faceted rhino/shark-fin dorsal horn spire rising high above shoulders
	cyl(head, 0.44, 0.96, 1.28, chitin_slate, Vector3(0.12, 0.44, 0.0), Vector3(0.0, 0.0, 6.0), 5)
	cone(head, 0.66, 2.45, chitin_ridge, Vector3(-0.04, 1.96, 0.0), Vector3(0.0, 0.0, 9.0), 5)
	# Layered serrated front armor keel running down the face of the horn crest
	box(head, Vector3(0.24, 2.55, 0.22), chitin_obsidian, Vector3(0.20, 1.32, 0.0), Vector3(0.0, 0.0, 14.0))
	box(head, Vector3(0.18, 2.10, 0.36), chitin_ridge, Vector3(0.06, 1.38, 0.0), Vector3(0.0, 0.0, 11.0))
	cone(head, 0.40, 1.18, chitin_obsidian, Vector3(0.50, -0.18, 0.0), Vector3(0.0, 0.0, -148.0), 5)

	var maw_orb := sph(head, 0.28, throat_core, Vector3(0.46, -0.38, 0.0), Vector3(0.95, 1.10, 0.85), 10)
	maw_orb.name = "MawCore"
	var muzzle := Node3D.new()
	muzzle.name = "Muzzle_Blast"
	muzzle.position = Vector3(0.78, -0.24, 0.0)
	head.add_child(muzzle)

	for side in [-1.0, 1.0]:
		# Swept lateral skull horns & brow plates
		cone(head, 0.24, 1.12, chitin_ridge, Vector3(0.02, 0.32, side * 0.68), Vector3(side * -52.0, side * -16.0, 16.0), 5)
		cone(head, 0.18, 0.78, chitin_obsidian, Vector3(0.28, -0.04, side * 0.56), Vector3(side * -38.0, side * -12.0, -22.0), 5)
		# Glowing predatory slit eyes
		box(head, Vector3(0.28, 0.065, 0.16), eye_glare, Vector3(0.54, 0.02, side * 0.35), Vector3(side * 16.0, side * -24.0, -18.0))
		# Long downward-curving twin mandibles hanging over the pink fleshy throat
		var mand := Node3D.new()
		mand.name = "MandibleLeft" if side < 0.0 else "MandibleRight"
		mand.position = Vector3(0.50, -0.18, side * 0.28)
		head.add_child(mand)
		cone(mand, 0.19, 1.36, chitin_obsidian, Vector3(0.10, -0.60, side * -0.04), Vector3(side * 7.0, 0.0, -168.0), 5)
		cone(mand, 0.11, 0.68, claw_violet_tip, Vector3(0.16, -1.12, side * -0.08), Vector3(side * 10.0, 0.0, -160.0), 5)

	# 2D. Two Colossal Wide-Sweeping Scythe-Crusher Forelimbs Framing the Crater Rim
	for s_i in [-1, 1]:
		var side := float(s_i)
		var arm := Node3D.new()
		arm.name = "ForelimbLeft" if s_i < 0 else "ForelimbRight"
		arm.position = Vector3(0.22, 2.78, side * 1.12)
		body.add_child(arm)

		# Massive tapered chitin humerus sweeping wide outside the molten crater (no bead spheres!)
		var elbow_pt := Vector3(0.42, -0.62, side * 1.98)
		var hum_len := elbow_pt.length()
		var hum_mi := MeshInstance3D.new()
		var hum_mesh := CylinderMesh.new()
		hum_mesh.top_radius = 0.44
		hum_mesh.bottom_radius = 0.34
		hum_mesh.height = hum_len
		hum_mesh.radial_segments = 7
		hum_mi.mesh = hum_mesh
		hum_mi.material_override = chitin_slate
		arm.add_child(hum_mi)
		var h_dir := elbow_pt.normalized()
		var h_x := Vector3.UP.cross(h_dir).normalized()
		var h_z := h_dir.cross(h_x).normalized()
		hum_mi.transform = Transform3D(Basis(h_x, -h_dir, h_z), elbow_pt * 0.5)

		# Serrated outer humerus ridge & sharp elbow spike
		box(arm, Vector3(0.52, 0.26, 1.65), chitin_ridge, Vector3(0.20, -0.14, side * 1.04), Vector3(side * 20.0, side * -12.0, -10.0))
		cone(arm, 0.24, 0.96, chitin_ridge, elbow_pt + Vector3(-0.18, 0.16, side * 0.34), Vector3(side * -68.0, 0.0, 24.0), 5)

		# Colossal curved crusher-scythe forearm sweeping forward & inward around the crater front
		var forearm := Node3D.new()
		forearm.name = "Forearm"
		forearm.position = elbow_pt
		arm.add_child(forearm)

		var wrist_pt := Vector3(1.18, -1.05, side * -0.34)
		var fa_len := wrist_pt.length()
		var fa_mi := MeshInstance3D.new()
		var fa_mesh := CylinderMesh.new()
		fa_mesh.top_radius = 0.48
		fa_mesh.bottom_radius = 0.34
		fa_mesh.height = fa_len
		fa_mesh.radial_segments = 7
		fa_mi.mesh = fa_mesh
		fa_mi.material_override = chitin_slate
		forearm.add_child(fa_mi)
		var f_dir := wrist_pt.normalized()
		var f_x := Vector3.UP.cross(f_dir).normalized()
		var f_z := f_dir.cross(f_x).normalized()
		fa_mi.transform = Transform3D(Basis(f_x, -f_dir, f_z), wrist_pt * 0.5)

		# Broad armored outer scythe keel along the forearm
		box(forearm, Vector3(1.58, 0.34, 0.48), chitin_ridge, wrist_pt * 0.52 + Vector3(0.0, 0.10, side * 0.14), Vector3(side * -12.0, side * 16.0, -42.0))

		# Long inward-curving indigo-violet chitin scythe blade & razor tip
		var mid_tip_pt := Vector3(1.86, -1.52, side * -1.06)
		var mid_vec := mid_tip_pt - wrist_pt
		var mid_mi := MeshInstance3D.new()
		var mid_mesh := CylinderMesh.new()
		mid_mesh.top_radius = 0.34
		mid_mesh.bottom_radius = 0.18
		mid_mesh.height = mid_vec.length()
		mid_mesh.radial_segments = 6
		mid_mi.mesh = mid_mesh
		mid_mi.material_override = claw_violet_mid
		forearm.add_child(mid_mi)
		var m_dir := mid_vec.normalized()
		var m_x := Vector3.UP.cross(m_dir).normalized()
		var m_z := m_dir.cross(m_x).normalized()
		mid_mi.transform = Transform3D(Basis(m_x, -m_dir, m_z), wrist_pt + mid_vec * 0.5)

		var end_tip_pt := Vector3(2.34, -1.78, side * -1.84)
		var end_vec := end_tip_pt - mid_tip_pt
		var tip_mi := MeshInstance3D.new()
		var tip_mesh := CylinderMesh.new()
		tip_mesh.top_radius = 0.18
		tip_mesh.bottom_radius = 0.0
		tip_mesh.height = end_vec.length()
		tip_mesh.radial_segments = 6
		tip_mi.mesh = tip_mesh
		tip_mi.material_override = claw_violet_tip
		forearm.add_child(tip_mi)
		var t_dir := end_vec.normalized()
		var t_x := Vector3.UP.cross(t_dir).normalized()
		var t_z := t_dir.cross(t_x).normalized()
		tip_mi.transform = Transform3D(Basis(t_x, -t_dir, t_z), mid_tip_pt + end_vec * 0.5)

	# 2E. Four Towering Dorsal Arachnid / Mantis Scythe-Legs Arching High Behind Shoulders
	var dorsal_specs := [
		{"name": "DorsalLeg_0", "side": -1.0, "origin": Vector3(-0.28, 3.12, -0.58), "knee": Vector3(-0.36, 2.25, -1.24), "tip_base": Vector3(-0.10, 2.48, -2.18), "claw_len": 1.62},
		{"name": "DorsalLeg_1", "side": 1.0, "origin": Vector3(-0.28, 3.12, 0.58), "knee": Vector3(-0.36, 2.25, 1.24), "tip_base": Vector3(-0.10, 2.48, 2.18), "claw_len": 1.62},
		{"name": "DorsalLeg_2", "side": -1.0, "origin": Vector3(-0.46, 2.74, -0.96), "knee": Vector3(-0.44, 1.56, -2.08), "tip_base": Vector3(-0.08, 1.72, -3.14), "claw_len": 1.48},
		{"name": "DorsalLeg_3", "side": 1.0, "origin": Vector3(-0.46, 2.74, 0.96), "knee": Vector3(-0.44, 1.56, 2.08), "tip_base": Vector3(-0.08, 1.72, 3.14), "claw_len": 1.48},
	]
	for d_idx in range(dorsal_specs.size()):
		var spec: Dictionary = dorsal_specs[d_idx]
		var d_side := float(spec["side"])
		var d_leg := Node3D.new()
		d_leg.name = str(spec["name"])
		d_leg.position = spec["origin"]
		body.add_child(d_leg)

		var knee_pt: Vector3 = spec["knee"]
		var ankle_pt: Vector3 = spec["tip_base"]
		var claw_len := float(spec["claw_len"])

		# Segment 1: steeply rising dorsal femur (tapered bottom -> top)
		var seg1_len := knee_pt.length()
		var seg1 := MeshInstance3D.new()
		var seg1_mesh := CylinderMesh.new()
		seg1_mesh.top_radius = 0.25
		seg1_mesh.bottom_radius = 0.16
		seg1_mesh.height = seg1_len
		seg1_mesh.radial_segments = 7
		seg1.mesh = seg1_mesh
		seg1.material_override = chitin_slate
		d_leg.add_child(seg1)
		var dir1 := knee_pt.normalized()
		var up1 := Vector3.RIGHT if absf(dir1.dot(Vector3.UP)) > 0.96 else Vector3.UP
		var x1 := up1.cross(dir1).normalized()
		var z1 := dir1.cross(x1).normalized()
		seg1.transform = Transform3D(Basis(x1, -dir1, z1), knee_pt * 0.5)
		cone(d_leg, 0.14, 0.44, chitin_ridge, knee_pt + Vector3(-0.08, 0.14, d_side * 0.06), Vector3(d_side * -24.0, 0.0, 18.0), 5)

		# Segment 2: arching outer tibia
		var seg2_vec := ankle_pt - knee_pt
		var seg2 := MeshInstance3D.new()
		var seg2_mesh := CylinderMesh.new()
		seg2_mesh.top_radius = 0.16
		seg2_mesh.bottom_radius = 0.11
		seg2_mesh.height = seg2_vec.length()
		seg2_mesh.radial_segments = 7
		seg2.mesh = seg2_mesh
		seg2.material_override = chitin_obsidian
		d_leg.add_child(seg2)
		var dir2 := seg2_vec.normalized()
		var up2 := Vector3.RIGHT if absf(dir2.dot(Vector3.UP)) > 0.96 else Vector3.UP
		var x2 := up2.cross(dir2).normalized()
		var z2 := dir2.cross(x2).normalized()
		seg2.transform = Transform3D(Basis(x2, -dir2, z2), knee_pt + seg2_vec * 0.5)
		cone(d_leg, 0.11, 0.34, chitin_obsidian, ankle_pt + Vector3(0.0, 0.10, d_side * 0.06), Vector3(d_side * -30.0, 0.0, 0.0), 5)

		# Segment 3: long razor-sharp downward-hooking pale ivory-lavender spider claw
		var hook_dir := Vector3(0.18, -1.0, d_side * 0.12).normalized()
		var hook_mid := ankle_pt + hook_dir * (claw_len * 0.48)
		var claw_mi := MeshInstance3D.new()
		var claw_mesh := CylinderMesh.new()
		claw_mesh.top_radius = 0.125
		claw_mesh.bottom_radius = 0.0
		claw_mesh.height = claw_len
		claw_mesh.radial_segments = 6
		claw_mi.mesh = claw_mesh
		claw_mi.material_override = dorsal_tip_ivory
		d_leg.add_child(claw_mi)
		var up3 := Vector3.RIGHT if absf(hook_dir.dot(Vector3.UP)) > 0.96 else Vector3.UP
		var x3 := up3.cross(-hook_dir).normalized()
		var z3 := (-hook_dir).cross(x3).normalized()
		claw_mi.transform = Transform3D(Basis(x3, -hook_dir, z3), hook_mid)

static func _lantern_temple(root: Node3D, r: float, team: Material, glow: Material) -> void:
	var stone := mat("temple_stone", Color("#333f4e"), Color.BLACK, 1.0, 0.25, 0.85)
	cyl(root, r * 0.92, r, 0.85, stone, Vector3(0, 0.42, 0), Vector3.ZERO, 6)
	cyl(root, r * 0.63, r * 0.83, 0.52, team, Vector3(0, 1.03, 0), Vector3.ZERO, 6)
	cyl(root, r * 0.48, r * 0.65, 0.8, stone, Vector3(0, 1.6, 0), Vector3.ZERO, 6)
	for index in range(6):
		var angle := TAU * float(index) / 6.0
		var offset := Vector3(cos(angle), 0, sin(angle)) * r * 0.68
		box(root, Vector3(0.75, 3.0, 0.95), stone, offset + Vector3.UP * 2.3, Vector3(0, -rad_to_deg(angle), 12))
		box(root, Vector3(0.55, 0.45, 0.75), glow, offset + Vector3.UP * 3.84)
	cone(root, 1.12, 1.9, glow, Vector3(0, 4.15, 0), Vector3.ZERO, 6)
	cone(root, 1.12, 1.7, glow, Vector3(0, 2.35, 0), Vector3(180, 0, 0), 6)
	ring(root, 1.65, 1.87, team, Vector3(0, 3.19, 0))

static func _shade_hero_armor(model_id: String) -> StandardMaterial3D:
	match model_id:
		"shade_voss": return mat("voss_armor", Color("#27a89f"))
		"shade_rook": return mat("rook_armor", Color("#bc5940"))
	return null

static func _add_hero_details(root: Node3D, model_id: String) -> void:
	var armor := _shade_hero_armor(model_id)
	if armor == null:
		return
	var shoulders := root.find_child("MantleShoulders", true, false) as Node3D
	var neck := root.find_child("Neck", true, false) as Node3D
	var back := root.find_child("MantleBack", true, false) as Node3D
	if not shoulders or not neck or not back:
		return
	match model_id:
		"shade_voss":
			var lens := mat("voss_optics", Color("#9df7ea"), Color("#35d9c4"), 0.8)
			box(shoulders, Vector3(0.28, 0.10, 0.26), armor, Vector3(0.28, 0.12, 0))
			box(neck, Vector3(0.24, 0.085, 0.07), lens, Vector3(0, 0.25, 0.156))
			box(back, Vector3(0.30, 0.50, 0.13), armor, Vector3(0, -0.26, -0.21))
		"shade_rook":
			var lens := mat("rook_optics", Color("#ffc59c"), Color("#e68a56"), 0.8)
			for side in [-1.0, 1.0]:
				box(shoulders, Vector3(0.25, 0.16, 0.31), armor, Vector3(side * 0.29, 0.10, 0))
			box(neck, Vector3(0.17, 0.07, 0.08), lens, Vector3(0, 0.20, 0.155))
			box(back, Vector3(0.31, 0.42, 0.16), armor, Vector3(-0.11, -0.38, -0.22))

const GLB_ARMOR_MATS := {
	"graphite_primary": true, "meridianarmorlight": true, "meridianarmordark": true,
	"armormid": true, "armorslate": true, "armordark": true, "ballisticmantle": true,
	"darkbunkerplating": true, "charcoalarmor": true, "mat_graphitearmor": true,
	"mat_graphiteworn": true, "brusheddarkalloy": true, "radomecomposite": true,
	"chitinpurple": true, "chitinridge": true, "chitindark": true, "plumchitin_plates": true,
	"plumcarapace": true, "violetchitin": true, "deepchitin": true, "darkplum": true,
	"mat_chitin": true, "mat_chitinbody": true, "mat_chitinridge": true, "mat_chitindark": true,
	"mat_broodflesh": true, "cocoonsacbase": true,
	"ivoryhull": true, "concordivory": true, "mat_ivory": true, "mat_ivorylight": true,
	"mat_indigoarmor": true, "mat_hoodindigo": true, "mat_indigostone": true,
}
const GLB_TRIM_MATS := {
	"steellight": true, "steel_trim": true, "steelstructure": true, "machinedsteeltrim": true,
	"silveralloy": true, "mat_paletrim": true, "mat_palebright": true, "mat_vanewhite": true,
}
const GLB_GLOW_MATS := {
	"surf_glow": true, "surf_glow_accent": true, "teamcolor_glow": true,
	"amber_glow": true, "telemetryglow": true, "sensorglow": true,
}
const PROCEDURAL_UNTINTED_UNITS := {
	"resistance_civilian": true, "evacuee": true, "resistance_gate": true, "settlement_truck": true,
	"gas_altar": true, "vault_gate": true, "shale_barrier": true, "quarantine_barricade": true,
	"blighted_home": true, "blighted_complex": true, "blighted_colonist": true, "blighted_rifleman": true,
	"mineral_shield": true, "phase_barrier": true, "rift_nova": true, "basalt_debris": true,
	"lantern_temple": true, "projected_power_matrix": true, "vault_borer": true, "flagship_starfall": true,
	"rift_reaver": true, "rift_destroyer": true, "rift_behemoth": true, "rift_dominator": true, "rift_nemesis": true,
}

static func _tint_procedural_body(root: Node3D, unit_type: String, owner_id: int, is_vale: bool) -> void:
	if owner_id <= 0 or is_vale or PROCEDURAL_UNTINTED_UNITS.has(unit_type):
		return
	var armor_m := team_armor_mat(owner_id)
	var trim_m := team_trim_mat(owner_id)
	var armor_keys := [
		"h_suit", "h_armor", "h_armor_heavy", "torchguard_shell", "triage_shell",
		"skimmer_armor", "warden_armor", "kestrel_hull", "m_chitin", "sporeburst_shell",
		"a_ivory", "vaelis_carapace", "rr_shell", "rdest_shell", "rbeh_plate",
		"rd_plate", "rnem_hull", "vs_hull",
	]
	var trim_keys := ["h_helm", "m_chitin_light", "vaelis_bone"]
	var armor_refs: Array = []
	for k in armor_keys:
		if _mats.has(k):
			armor_refs.append(_mats[k])
	var trim_refs: Array = []
	for k in trim_keys:
		if _mats.has(k):
			trim_refs.append(_mats[k])
	for part in root.find_children("*", "MeshInstance3D", true, false):
		var mi := part as MeshInstance3D
		if mi == null or mi.material_override == null:
			continue
		if mi.material_override in armor_refs:
			mi.material_override = armor_m
		elif mi.material_override in trim_refs:
			mi.material_override = trim_m

static func _apply_baked_team_colors(root: Node3D, unit_type: String, owner_id: int, is_vale: bool) -> void:
	var team := _vale_armor() if is_vale else team_mat(owner_id)
	var armor_m := _vale_armor() if is_vale else (team_armor_mat(owner_id) if owner_id > 0 else team)
	var trim_m := _vale_armor() if is_vale else (team_trim_mat(owner_id) if owner_id > 0 else team)
	var glow := team_glow(owner_id)
	var tint_full_body := owner_id > 0 and unit_type not in ["phase_barrier", "shale_barrier", "mineral_shield"]
	for part_node in root.find_children("*", "MeshInstance3D", true, false):
		var part := part_node as MeshInstance3D
		if part == null:
			continue
		var n := part.name.to_lower()
		if "surf_gas" in n or "surf_lime" in n or "surf_plume" in n:
			continue
		if "surf_team" in n or "teamcolor" in n or "team_color" in n or "teamcrest" in n:
			part.material_override = team
			continue
		if "surf_glow" in n:
			part.material_override = glow
			continue
		if tint_full_body:
			if ("surf_armor" in n or "surf_heavy" in n or "surf_suit" in n or "surf_hull" in n
					or "surf_chit" in n or "surf_warm" in n or "surf_ivory" in n or "surf_slate" in n
					or "surf_shell" in n or "surf_slab" in n or "surf_mid" in n):
				part.material_override = armor_m
				continue
			if "surf_light" in n or "surf_white" in n or "surf_cap" in n or "surf_steel" in n:
				part.material_override = trim_m
				continue
		if part.material_override == null and part.mesh != null and DisplayServer.get_name() != "headless":
			var surf_count := part.mesh.get_surface_count()
			for s_idx in range(surf_count):
				var smat := part.mesh.surface_get_material(s_idx)
				if smat == null:
					continue
				var mname := smat.resource_name.to_lower()
				if mname.is_empty():
					continue
				var chosen: Material = null
				if GLB_GLOW_MATS.has(mname) or ("team" in mname and "glow" in mname):
					chosen = glow
				elif "team" in mname or mname in ["amber_caution", "hazardtrim"]:
					chosen = team
				elif tint_full_body and GLB_ARMOR_MATS.has(mname):
					chosen = armor_m
				elif tint_full_body and GLB_TRIM_MATS.has(mname):
					chosen = trim_m
				if chosen != null:
					if surf_count == 1:
						part.material_override = chosen
					else:
						part.set_surface_override_material(s_idx, chosen)

static func _build_baked_model(unit_type: String, owner_id: int, is_vale: bool) -> Node3D:
	var root := instantiate_model(unit_type)
	if root == null:
		return null
	if unit_type != "mirage_shade":
		_apply_baked_team_colors(root, unit_type, owner_id, is_vale)
		if unit_type in ["aether_tap", "spore_tap", "aether_prism"]:
			var gas_core := neon_extractor_core_mat()
			var gas_plume := neon_gas_sphere_glow_mat(false, 0.62, 2.15)
			for part in root.find_children("*Surf_gas*", "MeshInstance3D", true, false):
				part.material_override = gas_core
			for part in root.find_children("*Surf_lime*", "MeshInstance3D", true, false):
				part.material_override = gas_core
			for part in root.find_children("*Surf_plume*", "MeshInstance3D", true, false):
				part.material_override = gas_plume
			var aura_y := 2.25 if unit_type == "aether_tap" else (2.05 if unit_type == "spore_tap" else 2.15)
			var aura := sph(root, 2.35, neon_gas_sphere_glow_mat(false, 0.52, 2.55), Vector3(0.0, aura_y, 0.0), Vector3(1.0, 1.18, 1.0), 16)
			aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var top_puff := sph(root, 0.95, gas_plume, Vector3(0.0, aura_y + 1.55, 0.0), Vector3(0.88, 1.45, 0.88), 12)
			top_puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		for part in root.find_children("*", "MeshInstance3D", true, false):
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# glTF exports the carrier's deployable geometry in its visible state.
	var mast := root.get_node_or_null("PowerMast") as Node3D
	if mast:
		mast.hide()
	if unit_type in ["brood_larva", "brood_egg", "hatchling_pool", "bile_warren", "concord_core",
			"transit_waystone", "aegis_capacitor", "twilight_array", "prism_forge", "robotics_foundry", "aegis_relay_ladder", "robotics_annex",
			"canticle_archive", "veil_sanctum", "rupture_cocoon", "seer_cocoon", "hauler_cocoon", "siege_flyer_cocoon", "greater_blight_spire",
			"brood_lair", "brood_hive", "infestation_pit", "spine_den", "adaptation_chamber", "ambusher_den", "carapace_cavern"]:
		var player := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var clip: String = {"brood_larva": "wriggle", "brood_egg": "pulse", "rupture_cocoon": "pulse",
			"seer_cocoon": "pulse", "hauler_cocoon": "pulse", "siege_flyer_cocoon": "pulse"}.get(unit_type, "idle")
		if player and player.has_animation(clip):
			player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			player.play(clip)
	elif unit_type == "mirage_shade":
		var player := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if player and player.has_animation("drift"):
			player.get_animation("drift").loop_mode = Animation.LOOP_LINEAR
			player.play("drift")
	elif unit_type in LIVE_ANIMATED_MODELS:
		var player := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if player:
			for clip in ["idle", "walk", "hover"]:
				if player.has_animation(clip):
					player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			player.play("idle")
			root.set_meta("robotics_animation", player)
	elif unit_type == "ridge_scout":
		var player := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var wrapper := Node3D.new()
		root.scale = Vector3.ONE * 1.3
		wrapper.add_child(root)
		root = wrapper
		if player:
			for clip in ["idle", "run"]:
				if player.has_animation(clip):
					player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			player.play("idle")
			root.set_meta("scout_animation", player)
	return root

static func add_upgrade_detail(root: Node3D, detail: String, owner: int) -> void:
	var color := RTSData.get_player_color(owner)
	match detail:
		"combat_shield":
			var rim := mat("infantry_shield_rim", Color("#384550"))
			var plate := mat("infantry_shield_%s" % color.to_html(), color.darkened(0.20))
			box(root, Vector3(0.14, 0.81, 0.52), rim, Vector3(0.40, 0.99, -0.47))
			box(root, Vector3(0.07, 0.66, 0.42), plate, Vector3(0.48, 0.99, -0.47))
		"wings":
			var membrane := mat("skitterling_wing_%s" % color.to_html(), color.lightened(0.2), color, 0.17)
			for side in [-1.0, 1.0]:
				sph(root, 0.32, membrane, Vector3(-0.20, 0.58, side * 0.36), Vector3(1.2, 0.12, 1.25), 8)
		"rich_extractor":
			var gold := mat("rich_extractor_trim", Color("#d9a64c"), Color("#cf9036"), 0.12, 0.55)
			ring(root, 1.28, 1.45, gold, Vector3(0.0, 0.25, 0.0))

static func _vale_armor() -> StandardMaterial3D:
	return mat("vale_armor", VALE_GOLD, VALE_GOLD, 0.21, 0.3, 0.42)

static func instantiate_model(model_id: String) -> Node3D:
	if not _model_scenes.has(model_id):
		# A source launch can still have the imported Sunblade without its sword pivots.
		_model_scenes[model_id] = _load_model_scene("res://assets/models/%s.glb" % model_id, model_id == "sunblade")
	var scene: PackedScene = _model_scenes[model_id]
	return scene.instantiate() as Node3D if scene else null

static func _load_model_scene(path: String, prefer_source: bool = false) -> PackedScene:
	if ResourceLoader.exists(path, "PackedScene") and (not prefer_source or not FileAccess.file_exists(path)):
		return load(path) as PackedScene
	# The source launcher can run without an editor import.
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty() or document.append_from_buffer(bytes, path.get_base_dir(), state) != OK:
		return null
	var model := document.generate_scene(state)
	if model == null:
		return null
	var scene := PackedScene.new()
	var result := scene.pack(model)
	model.free()
	return scene if result == OK else null

static func _resistance_civilian(root: Node3D, armed: bool = true) -> void:
	var coat := mat("civilian_coat", Color("#967045"))
	var pants := mat("civilian_pants", Color("#39474d"))
	var boots := mat("civilian_boots", Color("#2d2523"))
	var skin := mat("civilian_skin", Color("#bd8967"))
	var band := mat("civilian_armband", Color("#38bdf8"), Color("#0284c7"), 0.55)
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.name = "LegLeft" if side < 0.0 else "LegRight"
		leg.position = Vector3(0.0, 0.72, side * 0.17)
		root.add_child(leg)
		caps(leg, 0.14, 0.68, pants, Vector3(0, -0.26, 0))
		box(leg, Vector3(0.34, 0.16, 0.25), boots, Vector3(0.09, -0.60, 0))
	box(root, Vector3(0.46, 0.55, 0.65), coat, Vector3(0, 0.98, 0))
	box(root, Vector3(0.48, 0.13, 0.65), boots, Vector3(0, 0.75, 0))
	sph(root, 0.22, skin, Vector3(0.06, 1.44, 0), Vector3(0.91, 1.16, 0.94))
	sph(root, 0.19, boots, Vector3(-0.02, 1.54, 0), Vector3(1, 0.62, 1))
	caps(root, 0.12, 0.59, coat, Vector3(0.07, 0.98, -0.39), Vector3(0, 0, 20))
	if armed:
		cyl(root, 0.132, 0.132, 0.11, band, Vector3(0.03, 1.08, -0.37), Vector3(0, 0, 20))
	var arm := Node3D.new()
	arm.name = "ThrowArm"
	arm.position = Vector3(0.02, 1.15, 0.36)
	root.add_child(arm)
	caps(arm, 0.12, 0.46, coat, Vector3(0.17, -0.1, 0), Vector3(0, 0, 65))
	sph(arm, 0.105, skin, Vector3(0.39, -0.12, 0))
	if not armed:
		return
	var bottle := cyl(arm, 0.09, 0.105, 0.32, mat("civilian_glass", Color("#6c4b2a")), Vector3(0.40, -0.02, 0.05))
	bottle.name = "Bottle"
	sph(bottle, 0.085, mat("civilian_ember", Color("#ffbe55"), Color("#ff671a"), 1.8), Vector3(0, 0.20, 0))
	var leader := Node3D.new()
	leader.name = "LeaderDetails"
	root.add_child(leader)
	cyl(leader, 0.18, 0.23, 0.15, mat("civilian_scarf", Color("#a3332a")), Vector3(0.03, 1.24, 0))
	box(leader, Vector3(0.022, 0.13, 0.045), mat("civilian_scar", Color("#763c37")),
		Vector3(0.242, 1.44, 0.07), Vector3(23, 0, -10))

static func _torchguard(root: Node3D, team: Material) -> void:
	var shell := mat("torchguard_shell", Color("#a44830"))
	var iron := mat("torchguard_iron", Color("#323842"))
	var visor := mat("torchguard_visor", Color("#ffc667"), Color("#fdb24e"), 0.75)
	box(root, Vector3(0.83, 0.82, 0.98), shell, Vector3(0, 0.97, 0))
	sph(root, 0.32, iron, Vector3(0.09, 1.63, 0))
	box(root, Vector3(0.11, 0.16, 0.46), visor, Vector3(0.36, 1.65, 0))
	for side in [-1.0, 1.0]:
		box(root, Vector3(0.54, 0.59, 0.39), iron, Vector3(-0.02, 0.40, side * 0.26))
		box(root, Vector3(0.69, 0.19, 0.43), shell, Vector3(0.08, 0.13, side * 0.26))
		sph(root, 0.32, team, Vector3(-0.05, 1.31, side * 0.61))
		cyl(root, 0.17, 0.18, 0.84, iron, Vector3(-0.51, 1.18, side * 0.26))
		cyl(root, 0.13, 0.19, 0.88, iron, Vector3(0.49, 0.96, side * 0.62), Vector3(0, 0, 90))
		box(root, Vector3(0.17, 0.18, 0.16), visor, Vector3(0.91, 0.96, side * 0.62))
		var muzzle := Node3D.new()
		muzzle.name = "Muzzle_Flame_L" if side < 0 else "Muzzle_Flame_R"
		muzzle.position = Vector3(0.99, 0.96, side * 0.62)
		root.add_child(muzzle)

static func _rail_vehicle(root: Node3D, kind: String, team: Material) -> void:
	var steel := mat("freight_steel", Color("#292c33"))
	var armor := mat("freight_armor", Color("#5b626a"))
	var glass := mat("freight_glass", Color("#7898ab"))
	var chassis := box(root, Vector3(3.5, 0.46, 2.1), steel, Vector3(0, 0.61, 0))
	chassis.name = "Chassis"
	for side in [-1.0, 1.0]:
		for x in [-1.06, 1.06]:
			cyl(root, 0.34, 0.34, 0.24, steel, Vector3(x, 0.35, side * 0.98), Vector3(90, 0, 0), 10)
	if kind == "rail_freight":
		box(root, Vector3(1.02, 1.4, 1.9), team, Vector3(0.32, 1.48, 0))
		box(root, Vector3(0.08, 0.43, 1.57), glass, Vector3(0.85, 1.88, 0))
		box(root, Vector3(0.88, 0.64, 1.65), armor, Vector3(1.25, 1.1, 0))
		box(root, Vector3(1.07, 1.03, 1.78), armor, Vector3(-0.75, 1.33, 0))
	elif kind == "rail_freight_caboose":
		box(root, Vector3(2.6, 1.13, 1.92), team, Vector3(-0.1, 1.42, 0))
		box(root, Vector3(0.97, 0.32, 1.6), armor, Vector3(-0.37, 2.11, 0))
		box(root, Vector3(0.09, 0.37, 1.26), glass, Vector3(-1.44, 1.59, 0))
	else:
		box(root, Vector3(3.12, 1.04, 1.94), armor, Vector3(0, 1.34, 0))
		for side in [-1.0, 1.0]:
			box(root, Vector3(3.05, 0.19, 0.06), team, Vector3(0, 1.58, side * 0.98))
		for x in [-1.37, -0.46, 0.46, 1.37]:
			box(root, Vector3(0.08, 0.11, 1.99), steel, Vector3(x, 1.89, 0))

static func _settlement_truck(root: Node3D) -> void:
	var hull := mat("settlement_truck_hull", Color("#c5ae78"))
	var armor := mat("settlement_truck_armor", Color("#535956"))
	var rubber := mat("settlement_truck_tires", Color("#292d2b"))
	var glass := mat("settlement_truck_glass", Color("#445a60"))
	var lights := mat("settlement_truck_lamps", Color("#ffdd93"), Color("#ffc870"), 1.0)
	box(root, Vector3(4.25, 0.45, 2.04), armor, Vector3(0, 0.7, 0))
	box(root, Vector3(2.58, 1.5, 2.08), hull, Vector3(-0.61, 1.62, 0))
	box(root, Vector3(1.19, 1.15, 1.94), hull, Vector3(1.35, 1.36, 0))
	box(root, Vector3(0.16, 0.48, 1.64), glass, Vector3(1.97, 1.63, 0))
	for side in [-1.0, 1.0]:
		box(root, Vector3(2.52, 0.12, 0.05), armor, Vector3(-0.61, 1.43, side * 1.06))
		box(root, Vector3(0.16, 0.25, 0.30), lights, Vector3(2.13, 1.01, side * 0.68))
		for x in [-1.45, -0.58, 1.36]:
			cyl(root, 0.43, 0.43, 0.29, rubber, Vector3(x, 0.44, side * 1.05), Vector3(90, 0, 0))
			cyl(root, 0.20, 0.20, 0.31, armor, Vector3(x, 0.44, side * 1.08), Vector3(90, 0, 0))

static func build_brood_sample() -> Node3D:
	var root := Node3D.new()
	var shell := mat("brood_sample_shell", Color("#61503e"))
	var tissue := mat("brood_sample_tissue", Color("#a2ce73"), Color("#6d913e"), 0.65)
	sph(root, 0.71, shell, Vector3(0, 0.62, 0), Vector3(1.05, 1.18, 1.05))
	sph(root, 0.44, tissue, Vector3(0, 1.05, 0), Vector3(0.86, 1.48, 0.86))
	for index in 5:
		var direction := Vector2.from_angle(TAU * index / 5.0)
		var point := Vector3(direction.x * 0.44, 0.66, direction.y * 0.44)
		sph(root, 0.31, shell, point, Vector3(0.70, 1.75, 0.70))
	return root

static func _resistance_gate(root: Node3D) -> void:
	var frame := mat("civilian_gate_frame", Color("#4e5459"))
	var panel := mat("civilian_gate_panel", Color("#775744"))
	for side in [-1.0, 1.0]:
		box(root, Vector3(0.42, 2.35, 0.38), frame, Vector3(0, 1.17, side * 1.55))
	box(root, Vector3(0.22, 1.95, 2.85), panel, Vector3(0, 1.09, 0))
	for height in [0.35, 1.1, 1.9]:
		box(root, Vector3(0.32, 0.14, 2.95), frame, Vector3(0, height, 0))

static func _propaganda_statue(root: Node3D, team: Material) -> void:
	var stone := mat("directorate_stone", Color("#778194"))
	var trim := mat("directorate_trim", Color("#343e50"))
	box(root, Vector3(3.5, 0.32, 3.5), trim, Vector3(0, 0.16, 0))
	box(root, Vector3(2.55, 0.92, 2.55), stone, Vector3(0, 0.76, 0))
	box(root, Vector3(1.25, 0.32, 0.12), team, Vector3(0, 0.79, 1.32))
	for side in [-1, 1]:
		box(root, Vector3(0.48, 1.32, 0.60), stone, Vector3(side * 0.37, 1.88, 0))
	box(root, Vector3(1.42, 1.2, 0.78), stone, Vector3(0, 3.05, 0))
	box(root, Vector3(0.42, 1.40, 0.53), stone, Vector3(-0.86, 2.99, 0))
	box(root, Vector3(0.45, 1.75, 0.55), stone, Vector3(0.90, 3.56, 0), Vector3(0, 0, -15))
	sph(root, 0.40, stone, Vector3(0, 3.99, 0), Vector3(0.93, 1.15, 0.90), 8)

static func _aegis_warden(root: Node3D, team: Material) -> void:
	var m := _alien_mats()
	cyl(root, 0.38, 0.69, 1.25, m[3], Vector3(0, 0.7, 0), Vector3.ZERO, 8)
	sph(root, 0.43, m[0], Vector3(0, 1.38, 0), Vector3(0.9, 1.15, 0.85))
	for side in [-1.0, 1.0]:
		cone(root, 0.33, 0.84, m[1], Vector3(side * 0.52, 1.22, 0), Vector3(0, 0, side * 28.0), 5)
	sph(root, 0.31, m[2], Vector3(0, 1.96, 0), Vector3(1, 1.2, 1), 12)
	ring(root, 0.45, 0.60, team, Vector3(0, 2.35, 0))

static func _phase_barrier(root: Node3D, radius: float) -> void:
	var color := Color("#78dfff")
	var shell := mat("phase_barrier_shell", color, color, 0.65, 0.0, 0.24, 0.23)
	var edge := mat("phase_barrier_edge", color, color, 1.7, 0.1, 0.3)
	cyl(root, radius * 0.95, radius, 1.65, shell, Vector3(0, 0.84, 0), Vector3.ZERO, 32)
	ring(root, radius * 0.95, radius, edge, Vector3(0, 0.09, 0))
	ring(root, radius * 0.90, radius * 0.96, edge, Vector3(0, 1.66, 0))

static func _shale_barrier(root: Node3D) -> void:
	var dark := mat("shale_dark", Color("#494449"))
	var light := mat("shale_light", Color("#80756c"))
	for offset in [-3.2, 0.0, 3.2]:
		var slab := sph(root, 2.3, dark, Vector3(offset * 0.38, 1.35, offset), Vector3(1.08, 0.9, 0.8), 7)
		slab.rotation_degrees = Vector3(12, offset * 12, 25)
		sph(root, 1.45, light, Vector3(offset * 0.38 - 0.7, 2.5, offset + 0.6), Vector3(0.95, 0.65, 1.2), 7)

static func _triage_specialist(root: Node3D, team: Material) -> void:
	var shell := mat("triage_shell", Color("#d7e0dc"))
	var mint := mat("triage_kit", Color("#65e6a2"), Color("#2a7452"))
	var boots := mat("triage_boots", Color("#263341"))
	sph(root, 0.36, shell, Vector3(0.12, 1.92, 0.0))
	box(root, Vector3(0.66, 0.78, 0.69), team, Vector3(0.0, 1.23, 0.0))
	box(root, Vector3(0.42, 0.78, 0.69), shell, Vector3(-0.42, 1.2, 0.0))
	box(root, Vector3(0.08, 0.46, 0.12), mint, Vector3(-0.66, 1.22, 0.0))
	box(root, Vector3(0.08, 0.12, 0.45), mint, Vector3(-0.66, 1.22, 0.0))
	for side in [-1.0, 1.0]:
		box(root, Vector3(0.42, 0.73, 0.23), boots, Vector3(0.1, 0.38, side * 0.21))
	box(root, Vector3(0.7, 0.22, 0.27), mint, Vector3(0.54, 1.18, 0.24))

static func _aegis_relay(root: Node3D, radius: float, glow: Material) -> void:
	var ceramic := mat("relay_ceramic", Color("#877dc6"), Color("#231d4d"))
	var crystal := mat("relay_crystal", Color("#84d8f8"), Color("#3d89a9"))
	cyl(root, radius * 0.66, radius, 0.52, ceramic, Vector3(0, 0.26, 0), Vector3.ZERO, 6)
	for i in range(3):
		var angle := TAU * float(i) / 3.0
		box(root, Vector3(0.24, 1.85, 0.42), glow, Vector3(cos(angle) * radius * 0.62, 1.12, sin(angle) * radius * 0.62), Vector3(0, -rad_to_deg(angle), 12))
	cone(root, 0.69, 1.18, crystal, Vector3(0, 2.18, 0), Vector3.ZERO, 6)
	cone(root, 0.69, 0.81, crystal, Vector3(0, 1.26, 0), Vector3(180, 0, 0), 6)

static func _kestrel_interceptor(root: Node3D, team: Material, glow: Material) -> void:
	var hull := mat("kestrel_hull", Color("#8a9aac"))
	var glass := mat("kestrel_canopy", Color("#16364c"), Color("#285876"))
	cyl(root, 0.13, 0.58, 2.65, hull, Vector3(0.12, 0.28, 0.0), Vector3(0, 0, -90), 6)
	sph(root, 0.43, glass, Vector3(0.44, 0.57, 0), Vector3(1.4, 0.64, 0.87))
	for side in [-1.0, 1.0]:
		box(root, Vector3(1.28, 0.16, 1.15), team, Vector3(-0.23, 0.27, side * 0.76), Vector3(0, side * 26.0, 0))
		cyl(root, 0.24, 0.32, 1.55, hull, Vector3(-0.36, 0.36, side * 0.84), Vector3(0, 0, -90), 8)
		sph(root, 0.20, glow, Vector3(-1.15, 0.36, side * 0.84), Vector3(0.48, 1, 1))

static func _rampart_transport(root: Node3D, team: Material, glow: Material) -> void:
	var hull := mat("rampart_hull", STEEL_DARK)
	var glass := mat("rampart_glass", Color("#183648"), Color("#3a6e84"))
	box(root, Vector3(2.8, 0.72, 1.48), hull, Vector3(-0.15, 0.37, 0))
	box(root, Vector3(1.82, 0.21, 1.5), team, Vector3(-0.27, 0.82, 0))
	box(root, Vector3(0.55, 0.43, 1.16), glass, Vector3(1.27, 0.49, 0), Vector3(0, 0, -13))
	box(root, Vector3(0.7, 0.1, 1.25), hull, Vector3(-1.43, 0.23, 0), Vector3(0, 0, 18))
	for side in [-1.0, 1.0]:
		box(root, Vector3(1.5, 0.16, 0.62), team, Vector3(-0.25, 0.51, side * 0.94))
		cyl(root, 0.33, 0.38, 1.75, hull, Vector3(-0.31, 0.48, side * 1.15), Vector3(0, 0, -90), 8)
		sph(root, 0.26, glow, Vector3(-1.24, 0.48, side * 1.15), Vector3(0.46, 1, 1))

static func _kestrel_assault(root: Node3D, team: Material, glow: Material) -> void:
	_kestrel_interceptor(root, team, glow)
	var strut := mat("kestrel_strut", STEEL_DARK)
	for side in [-1.0, 1.0]:
		box(root, Vector3(0.15, 0.34, 0.17), strut, Vector3(0.21, 0.16, side * 0.62))
		box(root, Vector3(0.57, 0.10, 0.25), team, Vector3(0.29, 0.06, side * 0.64))
		cyl(root, 0.11, 0.16, 0.82, strut, Vector3(0.94, 0.45, side * 0.69), Vector3(0, 0, -90), 8)

static func _airframe_hangar(root: Node3D, team: Material, glow: Material) -> void:
	var steel := mat("airframe_steel", STEEL_DARK)
	var door := mat("airframe_door", Color("#101d29"))
	box(root, Vector3(5.8, 0.26, 5.8), steel, Vector3(0, 0.13, 0))
	box(root, Vector3(4.5, 2.0, 4.8), steel, Vector3(-0.28, 1.14, 0))
	box(root, Vector3(4.56, 0.38, 5.03), team, Vector3(-0.28, 2.24, 0))
	box(root, Vector3(0.14, 1.54, 3.38), door, Vector3(2.0, 0.94, 0))
	for side in [-1.0, 1.0]:
		box(root, Vector3(4.8, 0.32, 0.28), team, Vector3(-0.17, 1.88, side * 2.3))
		box(root, Vector3(0.15, 1.56, 0.09), glow, Vector3(2.12, 0.94, side * 1.77))
		box(root, Vector3(0.56, 0.045, 0.11), glow, Vector3(2.56, 0.28, side * 0.82))

# ---------------------------------------------------------------------------
# Humans — Meridian Guard
# ---------------------------------------------------------------------------
static func _field_bunker(root: Node3D, team: Material) -> void:
	var slab := mat("field_bunker_slab", Color("#68716b"))
	var ports := mat("field_bunker_ports", STEEL_DARK)
	box(root, Vector3(3.8, 0.35, 3.6), ports, Vector3(0, 0.18, 0))
	box(root, Vector3(3.1, 1.45, 3.0), slab, Vector3(0, 0.9, 0))
	box(root, Vector3(2.65, 0.29, 2.65), team, Vector3(0, 1.76, 0))
	for side in [-1.0, 1.0]:
		box(root, Vector3(2.4, 0.36, 0.12), ports, Vector3(0, 1.22, side * 1.52))
		box(root, Vector3(0.12, 0.36, 2.3), ports, Vector3(side * 1.56, 1.22, 0))

static func _field_armory(root: Node3D, team: Material, glow: Material) -> void:
	var casing := mat("field_armory_case", Color("#647283"))
	var steel := mat("field_armory_steel", STEEL_DARK)
	box(root, Vector3(4.4, 0.4, 4.1), steel, Vector3(0, 0.2, 0))
	box(root, Vector3(3.9, 2.05, 3.5), casing, Vector3(0, 1.18, 0))
	box(root, Vector3(3.7, 0.31, 3.4), team, Vector3(0, 2.28, 0))
	for side in [-1.0, 1.0]:
		box(root, Vector3(0.36, 0.42, 2.7), steel, Vector3(side * 1.2, 2.6, 0))
		box(root, Vector3(0.72, 0.2, 0.1), glow, Vector3(side * 1.1, 1.65, 1.77))
	box(root, Vector3(1.1, 1.35, 0.15), steel, Vector3(0, 0.94, 1.78))

static func _pioneer(root: Node3D, team: Material) -> void:
	var suit := mat("h_suit", WORK_SUIT, Color.BLACK, 1.0, 0.1, 0.8)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	var helm := mat("h_helm", STEEL_LIGHT, Color.BLACK, 1.0, 0.3, 0.5)
	var visor := mat("h_visor", VISOR, VISOR, 1.6, 0.0, 0.2)
	caps(root, 0.34, 1.25, suit, Vector3(0, 0.72, 0))
	sph(root, 0.28, helm, Vector3(0.03, 1.5, 0))
	box(root, Vector3(0.16, 0.14, 0.34), visor, Vector3(0.24, 1.52, 0))
	box(root, Vector3(0.34, 0.62, 0.5), dark, Vector3(-0.3, 0.95, 0))
	box(root, Vector3(0.24, 0.12, 0.74), team, Vector3(0.0, 1.22, 0))
	box(root, Vector3(0.7, 0.13, 0.13), dark, Vector3(0.5, 0.95, 0.32), Vector3(0, -12, 0))
	var tip := mat("h_weld", Color("#ffb347"), Color("#ff8a1f"), 3.0, 0.0, 0.3)
	sph(root, 0.1, tip, Vector3(0.88, 0.95, 0.3))

static func _prospector(root: Node3D, team: Material, glow: Material) -> void:
	var steel := mat("prospector_chassis", STEEL_DARK, Color.BLACK, 1.0, 0.45, 0.48)
	for side in [-1.0, 1.0]:
		box(root, Vector3(1.44, 0.38, 0.36), steel, Vector3(-0.05, 0.23, 0.51 * side))
		for x in [-0.52, 0.0, 0.52]:
			cyl(root, 0.13, 0.13, 0.14, team, Vector3(x, 0.24, 0.69 * side), Vector3(90, 0, 0), 8)
	box(root, Vector3(1.16, 0.51, 0.96), team, Vector3(-0.15, 0.52, 0))
	box(root, Vector3(0.71, 0.24, 0.72), steel, Vector3(-0.31, 0.89, 0))
	cyl(root, 0.10, 0.27, 0.72, steel, Vector3(0.73, 0.57, 0), Vector3(0, 0, -90), 8)
	sph(root, 0.14, glow, Vector3(0.43, 0.88, 0))

static func _rifleman(root: Node3D, team: Material, is_vale: bool) -> void:
	var armor := _vale_armor() if is_vale else mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	if is_vale:
		team = armor
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	var visor := mat("h_visor", VISOR, VISOR, 1.6, 0.0, 0.2)
	caps(root, 0.3, 1.3, armor, Vector3(0, 0.75, 0))
	sph(root, 0.25, armor, Vector3(0.02, 1.52, 0))
	box(root, Vector3(0.14, 0.12, 0.3), visor, Vector3(0.22, 1.54, 0))
	box(root, Vector3(0.26, 0.22, 0.24), team, Vector3(0.0, 1.27, 0.36))
	box(root, Vector3(0.26, 0.22, 0.24), team, Vector3(0.0, 1.27, -0.36))
	box(root, Vector3(0.28, 0.55, 0.4), dark, Vector3(-0.28, 0.95, 0))
	box(root, Vector3(1.15, 0.12, 0.12), dark, Vector3(0.58, 1.02, 0.18))
	box(root, Vector3(0.3, 0.2, 0.14), armor, Vector3(0.28, 0.98, 0.18))
	box(root, Vector3(0.12, 0.08, 0.1), mat("h_muzzle", Color("#ffe29a"), Color("#ffcc55"), 1.5), Vector3(1.2, 1.02, 0.18))

static func _breacher(root: Node3D, team: Material) -> void:
	var armor := mat("h_armor_heavy", Color("#6f7b8a"), Color.BLACK, 1.0, 0.45, 0.5)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	var visor := mat("h_visor", VISOR, VISOR, 1.6, 0.0, 0.2)
	caps(root, 0.46, 1.55, armor, Vector3(0, 0.9, 0))
	sph(root, 0.3, armor, Vector3(0.04, 1.85, 0))
	box(root, Vector3(0.16, 0.14, 0.4), visor, Vector3(0.3, 1.88, 0))
	box(root, Vector3(0.46, 0.34, 0.42), team, Vector3(0.0, 1.55, 0.58))
	box(root, Vector3(0.46, 0.34, 0.42), team, Vector3(0.0, 1.55, -0.58))
	box(root, Vector3(0.4, 0.8, 0.7), dark, Vector3(-0.38, 1.1, 0))
	cyl(root, 0.17, 0.2, 1.25, dark, Vector3(0.6, 1.5, 0.52), Vector3(0, 0, -90), 10)
	cyl(root, 0.26, 0.26, 0.3, armor, Vector3(0.05, 1.5, 0.52), Vector3(90, 0, 0), 10)
	cyl(root, 0.1, 0.1, 0.9, dark, Vector3(0.2, 0.55, -0.48), Vector3(0, 0, -90), 8)

static func _howitzer(root: Node3D, r: float, team: Material, emplaced: bool) -> void:
	var armor := mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	var y0 := 0.0 if not emplaced else -0.15
	for side in [-1.0, 1.0]:
		box(root, Vector3(r * 1.9, 0.6, 0.55), dark, Vector3(0, 0.32 + y0, side * r * 0.62))
		for i in range(5):
			cyl(root, 0.17, 0.17, 0.62, armor, Vector3((float(i) - 2.0) * r * 0.42, 0.32 + y0, side * r * 0.62), Vector3(90, 0, 0), 8)
	box(root, Vector3(r * 1.6, 0.75, r * 1.05), armor, Vector3(0, 0.85 + y0, 0))
	box(root, Vector3(r * 1.2, 0.08, 0.34), team, Vector3(-0.15, 1.25 + y0, 0))
	var turret := Node3D.new()
	turret.name = "Turret"
	turret.position = Vector3(-0.1, 1.45 + y0, 0)
	root.add_child(turret)
	box(turret, Vector3(r * 0.95, 0.6, r * 0.85), armor, Vector3.ZERO)
	sph(turret, 0.42, armor, Vector3(-0.2, 0.32, 0), Vector3(1.3, 0.55, 1.0))
	var gun := Node3D.new()
	gun.name = "Gun"
	gun.position = Vector3(r * 0.4, 0.1, 0)
	gun.rotation_degrees = Vector3(0, 0, 4.0 if not emplaced else 26.0)
	turret.add_child(gun)
	var blen := 2.8 if not emplaced else 4.2
	cyl(gun, 0.17, 0.2, blen, dark, Vector3(blen * 0.5, 0, 0), Vector3(0, 0, -90), 10)
	cyl(gun, 0.3, 0.3, 0.45, armor, Vector3(blen, 0, 0), Vector3(0, 0, -90), 10)
	cyl(gun, 0.28, 0.28, 0.5, armor, Vector3(0.3, 0, 0), Vector3(0, 0, -90), 10)
	var muzzle := Node3D.new()
	muzzle.name = "Muzzle"
	muzzle.position.x = blen + 0.22
	gun.add_child(muzzle)
	if emplaced:
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				box(root, Vector3(0.28, 0.26, 1.7), dark, Vector3(sx * r * 0.78, 0.32, sz * r * 0.96), Vector3(0, -sx * sz * 18.0, 0))
				box(root, Vector3(0.7, 0.14, 0.7), armor, Vector3(sx * r * 0.92, 0.06, sz * r * 1.55))

static func _colony_hub(root: Node3D, r: float, team: Material) -> void:
	var armor := mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	var light := mat("h_win", Color("#ffe6a8"), Color("#ffd27a"), 1.6, 0.0, 0.4)
	var w := r * 1.8
	box(root, Vector3(w, 0.5, w), dark, Vector3(0, 0.25, 0))
	box(root, Vector3(w * 0.78, 2.7, w * 0.78), armor, Vector3(0, 1.85, 0))
	box(root, Vector3(w * 0.86, 0.35, w * 0.86), dark, Vector3(0, 3.35, 0))
	box(root, Vector3(w * 0.78, 0.12, 0.7), team, Vector3(0, 3.57, 0))
	sph(root, 1.7, armor, Vector3(0, 3.5, 0), Vector3(1, 0.6, 1), 18)
	cyl(root, 0.07, 0.1, 3.2, dark, Vector3(1.2, 5.4, -1.0), Vector3.ZERO, 6)
	sph(root, 0.2, team, Vector3(1.2, 7.1, -1.0))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			box(root, Vector3(0.9, 3.0, 0.9), dark, Vector3(sx * w * 0.42, 1.7, sz * w * 0.42))
			box(root, Vector3(0.98, 0.16, 0.98), team, Vector3(sx * w * 0.42, 3.15, sz * w * 0.42))
	box(root, Vector3(0.12, 1.9, 2.2), dark, Vector3(w * 0.4, 1.45, 0))
	for i in range(4):
		box(root, Vector3(0.1, 0.4, 0.5), light, Vector3(w * 0.4 + 0.04, 2.6, (float(i) - 1.5) * 1.3))
		box(root, Vector3(0.5, 0.4, 0.1), light, Vector3((float(i) - 1.5) * 1.3, 2.6, w * 0.4 + 0.04))

static func _silo(root: Node3D, r: float, team: Material, retracted: bool) -> void:
	var armor := mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	if retracted:
		cyl(root, r * 0.85, r * 0.9, 0.3, armor, Vector3(0, 0.15, 0), Vector3.ZERO, 20)
		ring(root, r * 0.55, r * 0.7, team, Vector3(0, 0.32, 0))
		cyl(root, r * 0.5, r * 0.5, 0.06, dark, Vector3(0, 0.33, 0), Vector3.ZERO, 16)
		return
	cyl(root, r * 0.72, r * 0.78, 2.4, armor, Vector3(0, 1.2, 0), Vector3.ZERO, 20)
	cyl(root, r * 0.8, r * 0.8, 0.22, team, Vector3(0, 0.55, 0), Vector3.ZERO, 20)
	cyl(root, r * 0.8, r * 0.8, 0.22, dark, Vector3(0, 1.6, 0), Vector3.ZERO, 20)
	sph(root, r * 0.72, armor, Vector3(0, 2.4, 0), Vector3(1, 0.4, 1), 18)
	cyl(root, 0.35, 0.35, 0.12, dark, Vector3(0, 2.72, 0), Vector3.ZERO, 10)
	for i in range(3):
		var a := TAU * float(i) / 3.0
		box(root, Vector3(0.22, 0.5, 0.22), dark, Vector3(cos(a) * r * 0.7, 0.25, sin(a) * r * 0.7))

const SENTRY_MUZZLE := Vector3(2.04, 2.25, 0.49)

static func _sentry_turret(root: Node3D, r: float, team: Material, missiles := true) -> void:
	var armor := mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	var sensor := mat("sentry_sensor", Color("#8cf2fc"), Color("#22d3ee"), 1.7)
	cyl(root, r * 0.85, r, 0.45, dark, Vector3(0, 0.23, 0), Vector3.ZERO, 12)
	cyl(root, 0.72, 1.03, 1.4, armor, Vector3(0, 1.0, 0), Vector3.ZERO, 10)
	box(root, Vector3(1.65, 0.68, 1.35), armor, Vector3(0, 1.9, 0))
	box(root, Vector3(1.3, 0.12, 1.2), team, Vector3(0, 2.26, 0))
	for side in [-1, 1]:
		if not missiles:
			box(root, Vector3(1.85, 0.24, 0.26), dark, Vector3(1.18, 1.92, side * 0.42))
			box(root, Vector3(0.16, 0.13, 0.16), sensor, Vector3(2.1, 1.92, side * 0.42))
			continue
		var muzzle := Vector3(SENTRY_MUZZLE.x, SENTRY_MUZZLE.y, SENTRY_MUZZLE.z * side)
		var axis := Vector3(cos(0.21), sin(0.21), 0)
		var tilt := Vector3(0, 0, 0.21 - PI * 0.5)
		cyl(root, 0.27, 0.30, 1.63, armor, muzzle - axis * 0.83, tilt, 10)
		cyl(root, 0.30, 0.29, 0.16, team, muzzle - axis * 0.10, tilt, 10)
		cyl(root, 0.22, 0.22, 0.04, dark, muzzle, tilt, 10)
	cyl(root, 0.06, 0.1, 0.5, dark, Vector3(-0.48, 2.5, 0), Vector3.ZERO, 8)
	sph(root, 0.24, sensor, Vector3(-0.48, 2.82, 0))

static func _aether_tap(root: Node3D, r: float, team: Material) -> void:
	var armor := mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	var core := neon_extractor_core_mat()
	cyl(root, r * 0.9, r * 1.0, 0.45, dark, Vector3(0, 0.22, 0), Vector3.ZERO, 18)
	for i in range(4):
		var a := TAU * float(i) / 4.0 + 0.4
		cyl(root, 0.1, 0.16, 3.6, armor, Vector3(cos(a) * 1.15, 1.9, sin(a) * 1.15), Vector3(-sin(a) * 14.0, 0, cos(a) * 14.0), 6)
	cyl(root, 0.42, 0.5, 3.4, armor, Vector3(0, 1.9, 0), Vector3.ZERO, 12)
	cyl(root, 0.5, 0.5, 0.28, team, Vector3(0, 2.4, 0), Vector3.ZERO, 12)
	sph(root, 0.55, core, Vector3(0, 3.75, 0))
	var aura := sph(root, 2.2, neon_gas_sphere_glow_mat(false, 0.50, 2.5), Vector3(0, 2.4, 0), Vector3(1.0, 1.2, 1.0), 14)
	aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sph(root, 0.9, armor, Vector3(1.55, 0.95, 0.3), Vector3.ONE, 14)
	cyl(root, 0.1, 0.1, 1.6, dark, Vector3(1.0, 1.4, 0.15), Vector3(0, 0, 70), 6)

static func _muster_hall(root: Node3D, r: float, team: Material) -> void:
	var armor := mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	var light := mat("h_win", Color("#ffe6a8"), Color("#ffd27a"), 1.6, 0.0, 0.4)
	box(root, Vector3(r * 1.75, 0.35, r * 1.5), dark, Vector3(0, 0.17, 0))
	box(root, Vector3(r * 1.55, 1.95, r * 1.25), armor, Vector3(0, 1.3, 0))
	box(root, Vector3(r * 1.7, 0.28, r * 1.4), dark, Vector3(0, 2.4, 0))
	box(root, Vector3(r * 1.5, 0.1, 0.55), team, Vector3(0, 2.58, 0))
	box(root, Vector3(0.1, 1.45, 1.7), dark, Vector3(r * 0.78, 1.1, 0))
	for i in range(3):
		box(root, Vector3(0.1, 0.3, 0.45), light, Vector3(r * 0.78 + 0.03, 1.9, (float(i) - 1.0) * 0.75))
	cyl(root, 0.06, 0.06, 3.4, dark, Vector3(-r * 0.6, 4.0, r * 0.5), Vector3.ZERO, 6)
	box(root, Vector3(0.05, 0.6, 1.0), team, Vector3(-r * 0.6, 5.3, r * 0.5 + 0.5))
	for i in range(4):
		sph(root, 0.28, mat("h_sand", Color("#b9a67a"), Color.BLACK, 1.0, 0.0, 0.95), Vector3(r * 0.95, 0.28, (float(i) - 1.5) * 0.7), Vector3(1.2, 0.8, 1.0), 8)

static func add_production_dock(module: Node3D, span: float, owner_id: int) -> Node3D:
	var dock := Node3D.new()
	dock.name = "ProductionDock"
	module.add_child(dock)
	# Inset both ends into the lower hulls so the dock reads as one solid join.
	var length := span - 1.95
	var center_x := -0.7 - length * 0.5
	var steel := mat("production_dock_steel", STEEL_DARK)
	var casing := mat("production_dock_casing", STEEL)
	box(dock, Vector3(length, 0.56, 1.36), steel, Vector3(center_x, 0.40, 0.0))
	box(dock, Vector3(length, 0.16, 1.16), casing, Vector3(center_x, 0.74, 0.0))
	for side in [-1.0, 1.0]:
		box(dock, Vector3(length, 0.12, 0.14), team_mat(owner_id), Vector3(center_x, 0.75, side * 0.59))
	return dock

static func _fabrication_module(root: Node3D, team: Material) -> void:
	var armor := mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	var light := mat("h_win", Color("#ffe6a8"), Color("#ffd27a"), 1.6, 0.0, 0.4)
	box(root, Vector3(2.55, 0.34, 2.3), dark, Vector3(0, 0.17, 0))
	box(root, Vector3(2.18, 1.0, 1.74), armor, Vector3(0, 0.82, 0))
	box(root, Vector3(0.3, 0.74, 1.2), team, Vector3(-1.06, 0.58, 0))
	for side in [-0.52, 0.52]:
		cyl(root, 0.3, 0.38, 0.85, dark, Vector3(0.24, 1.52, side), Vector3.ZERO, 10)
		cyl(root, 0.29, 0.29, 0.12, team, Vector3(0.24, 1.99, side), Vector3.ZERO, 10)
		box(root, Vector3(0.07, 0.18, 0.27), light, Vector3(1.1, 0.92, side))

static func _research_module(root: Node3D, team: Material, glow: Material) -> void:
	var armor := mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	box(root, Vector3(2.55, 0.34, 2.3), dark, Vector3(0, 0.17, 0))
	box(root, Vector3(2.0, 0.95, 1.72), armor, Vector3(0, 0.8, 0))
	box(root, Vector3(0.32, 0.66, 1.25), team, Vector3(-1.03, 0.57, 0))
	cyl(root, 0.2, 0.28, 0.65, dark, Vector3(0.32, 1.56, 0), Vector3.ZERO, 10)
	cyl(root, 0.62, 0.38, 0.23, team, Vector3(0.39, 1.96, 0), Vector3(0, 0, -30), 14)
	cyl(root, 0.045, 0.065, 0.42, dark, Vector3(0.52, 2.24, 0), Vector3(0, 0, -30), 7)
	sph(root, 0.1, glow, Vector3(0.62, 2.47, 0))

static func _workshop(root: Node3D, r: float, team: Material) -> void:
	var armor := mat("h_armor", STEEL, Color.BLACK, 1.0, 0.35, 0.55)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	box(root, Vector3(r * 1.8, 0.35, r * 1.6), dark, Vector3(0, 0.17, 0))
	box(root, Vector3(r * 1.6, 2.2, r * 1.35), armor, Vector3(0, 1.45, 0))
	for i in range(2):
		var roof := box(root, Vector3(r * 0.72, 0.9, r * 1.4), dark, Vector3((float(i) - 0.5) * r * 0.8, 2.85, 0))
		roof.rotation_degrees = Vector3(0, 0, 0)
	box(root, Vector3(r * 1.6, 0.1, 0.5), team, Vector3(0, 2.57, r * 0.45))
	for i in range(2):
		cyl(root, 0.26, 0.34, 2.4, dark, Vector3(-r * 0.55 + i * 0.9, 4.2, -r * 0.4), Vector3.ZERO, 10)
		cyl(root, 0.3, 0.3, 0.12, team, Vector3(-r * 0.55 + i * 0.9, 5.45, -r * 0.4), Vector3.ZERO, 10)
	cyl(root, 0.85, 0.85, 0.28, team, Vector3(r * 0.82, 1.6, 0), Vector3(0, 0, 90), 14)
	box(root, Vector3(0.1, 1.5, 2.0), dark, Vector3(r * 0.84, 0.95, r * 0.35))
	box(root, Vector3(2.2, 0.16, 0.16), dark, Vector3(0.4, 3.2, r * 0.8))
	cyl(root, 0.05, 0.05, 1.0, dark, Vector3(1.4, 2.7, r * 0.8), Vector3.ZERO, 6)

# ---------------------------------------------------------------------------
# Monsters — Gnarl Brood
# ---------------------------------------------------------------------------
static func _bug_mats() -> Array:
	return [
		mat("m_chitin", CHITIN, Color.BLACK, 1.0, 0.25, 0.45),
		mat("m_chitin_light", CHITIN_LIGHT, Color.BLACK, 1.0, 0.2, 0.5),
		mat("m_chitin_dark", CHITIN_DARK, Color.BLACK, 1.0, 0.3, 0.5),
		mat("m_acid", ACID, ACID, 0.22, 0.0, 0.55),
	]

static func _forager(root: Node3D, glow: Material) -> void:
	var m := _bug_mats()
	sph(root, 0.5, m[0], Vector3(0, 0.55, 0), Vector3(1.3, 0.72, 0.95))
	sph(root, 0.3, m[1], Vector3(0.68, 0.62, 0), Vector3(1.0, 0.85, 1.0))
	sph(root, 0.06, glow, Vector3(0.88, 0.72, 0.13))
	sph(root, 0.06, glow, Vector3(0.88, 0.72, -0.13))
	sph(root, 0.3, m[2], Vector3(-0.55, 0.75, 0), Vector3(1.2, 0.8, 0.9))
	_legs(root, m[2], 3, 0.38, 0.95, 0.06, 0.32, -0.05, 52.0)
	for side in [-1.0, 1.0]:
		cone(root, 0.08, 0.55, m[1], Vector3(0.95, 0.4, side * 0.24), Vector3(0, 0, -80), 6)

static func _skitterling(root: Node3D, glow: Material) -> void:
	var m := _bug_mats()
	sph(root, 0.42, m[0], Vector3(0, 0.5, 0), Vector3(1.5, 0.6, 0.8))
	sph(root, 0.26, m[1], Vector3(0.62, 0.52, 0), Vector3(1.0, 0.8, 1.0))
	sph(root, 0.05, glow, Vector3(0.8, 0.6, 0.1))
	sph(root, 0.05, glow, Vector3(0.8, 0.6, -0.1))
	for side in [-1.0, 1.0]:
		cone(root, 0.11, 1.05, m[1], Vector3(0.9, 0.65, side * 0.3), Vector3(side * 12.0, 0, -72), 6)
	_legs(root, m[2], 2, 0.5, 0.8, 0.05, 0.3, -0.05, 48.0)
	for i in range(3):
		cone(root, 0.07, 0.3, m[2], Vector3(-0.3 + i * 0.3, 0.9, 0), Vector3.ZERO, 5)

static func _sporeburst(root: Node3D, glow: Material, cocoon: bool) -> void:
	var shell := mat("sporeburst_shell", CHITIN_DARK)
	var sac := mat("sporeburst_sac", ACID, Color("#6bcf1b"), 1.2)
	var roll := Node3D.new()
	roll.name = "Roll"
	roll.position.y = 0.56
	root.add_child(roll)
	sph(roll, 0.53, shell, Vector3.ZERO, Vector3(1.28, 1.0, 0.8))
	if cocoon:
		for i in range(5):
			var angle := float(i) * TAU / 5.0
			sph(roll, 0.24, sac, Vector3(cos(angle) * 0.43, 0.13, sin(angle) * 0.33))
		return
	for side in [-1.0, 1.0]:
		for i in range(3):
			sph(roll, 0.30 - float(i) * 0.045, sac, Vector3(-0.46 + i * 0.31, 0.13, side * 0.28))
			var leg := cyl(roll, 0.035, 0.087, 0.51, shell, Vector3(-0.43 + i * 0.39, -0.23, side * 0.38), Vector3(side * -51.0, 0.0, 0.0), 6)
			leg.name = "Leg%s%d" % ["L" if side < 0 else "R", i]
	sph(roll, 0.24, shell, Vector3(0.52, -0.12, 0.0))
	for side in [-1.0, 1.0]:
		sph(roll, 0.06, glow, Vector3(0.68, -0.06, side * 0.13))

static func _bile_crawler(root: Node3D, glow: Material) -> void:
	var m := _bug_mats()
	sph(root, 0.8, m[0], Vector3(0, 0.8, 0), Vector3(1.4, 0.78, 1.05))
	sph(root, 0.42, m[1], Vector3(1.05, 0.78, 0), Vector3(1.1, 0.85, 1.0))
	sph(root, 0.07, glow, Vector3(1.38, 0.9, 0.17))
	sph(root, 0.07, glow, Vector3(1.38, 0.9, -0.17))
	sph(root, 0.5, m[3], Vector3(-0.3, 1.5, 0), Vector3(1.15, 1.0, 1.0))
	for i in range(3):
		sph(root, 0.34, m[1], Vector3(0.35 - i * 0.55, 1.35, 0), Vector3(0.9, 0.35, 1.4))
	_legs(root, m[2], 3, 0.7, 1.35, 0.09, 0.5, -0.05, 50.0)
	for side in [-1.0, 1.0]:
		cone(root, 0.08, 0.6, m[2], Vector3(1.4, 0.45, side * 0.22), Vector3(0, 0, -100), 6)

static func _carapace_bulwark(root: Node3D, glow: Material) -> void:
	var m := _bug_mats()
	sph(root, 0.89, m[0], Vector3(-0.17, 0.75, 0), Vector3(1.29, 0.78, 1.09))
	sph(root, 0.45, m[2], Vector3(0.72, 0.82, 0), Vector3(1.14, 0.88, 1.03))
	_legs(root, m[2], 3, 0.63, 1.21, 0.09, 0.48, -0.06, 53.0)
	for index in range(3):
		var x := 0.45 - index * 0.51
		sph(root, 0.5, m[1], Vector3(x, 1.31, 0), Vector3(0.84, 0.40, 1.76))
		cone(root, 0.10, 0.48, m[2], Vector3(x, 1.55, 0), Vector3(0, 0, 15), 6)
	for side in [-1.0, 1.0]:
		sph(root, 0.09, glow, Vector3(0.99, 0.94, side * 0.25))
		caps(root, 0.23, 0.96, m[2], Vector3(0.78, 0.59, side * 0.76), Vector3(0, 0, -68))
		cone(root, 0.16, 0.69, m[1], Vector3(1.27, 0.66, side * 0.66), Vector3(side * 11, 0, -98), 6)

static func _blight_hurler(root: Node3D, glow: Material) -> void:
	var m := _bug_mats()
	var blight := mat("m_blight", Color("#6aa81f"), Color("#5a9a14"), 0.25, 0.0, 0.55, 0.94)
	sph(root, 0.9, m[0], Vector3(0.1, 1.0, 0), Vector3(1.25, 0.85, 1.0))
	sph(root, 0.5, m[1], Vector3(1.2, 1.1, 0))
	sph(root, 0.07, glow, Vector3(1.55, 1.2, 0.2))
	sph(root, 0.07, glow, Vector3(1.55, 1.2, -0.2))
	sph(root, 1.0, blight, Vector3(-0.75, 1.95, 0), Vector3(1.0, 1.1, 1.0))
	for i in range(5):
		var a := TAU * float(i) / 5.0
		cone(root, 0.12, 0.7, m[2], Vector3(-0.75 + cos(a) * 0.55, 2.7, sin(a) * 0.55), Vector3(sin(a) * 30.0, 0, -cos(a) * 30.0), 5)
	cyl(root, 0.12, 0.26, 1.4, m[2], Vector3(0.7, 2.0, 0), Vector3(0, 0, -38), 8)
	_legs(root, m[2], 3, 0.8, 1.6, 0.1, 0.6, 0.0, 48.0)

static func _drift_sac(root: Node3D, glow: Material) -> void:
	var m := _bug_mats()
	sph(root, 1.04, m[0], Vector3(-0.15, 0.62, 0), Vector3(1.17, 0.87, 1.13))
	sph(root, 0.83, m[3], Vector3(-0.28, 0.32, 0), Vector3(1.14, 0.72, 1.16))
	sph(root, 0.48, m[1], Vector3(0.86, 0.53, 0), Vector3(1.03, 0.74, 0.87))
	for side in [-1.0, 1.0]:
		sph(root, 0.10, glow, Vector3(1.11, 0.62, side * 0.27))
		for segment in range(3):
			var x := 0.42 - float(segment) * 0.47
			cone(root, 0.15, 1.0 + segment * 0.12, m[2], Vector3(x, 0.06, side * 0.66), Vector3(-side * 18, 0, -34 - segment * 9), 6)
			sph(root, 0.17, m[1], Vector3(x, 1.24, side * 0.38), Vector3(1.0, 0.55, 1.17))

static func _needlewing(root: Node3D, glow: Material) -> void:
	var m := _bug_mats()
	sph(root, 0.42, m[0], Vector3(0.04, 0.39, 0), Vector3(1.63, 0.72, 0.91))
	sph(root, 0.25, m[1], Vector3(0.68, 0.41, 0))
	cone(root, 0.20, 1.12, m[2], Vector3(-0.76, 0.35, 0), Vector3(0, 0, 97), 6)
	for side in [-1.0, 1.0]:
		sph(root, 0.07, glow, Vector3(0.8, 0.48, side * 0.13))
		var wing := sph(root, 0.64, m[3], Vector3(-0.31, 0.39, side * 0.73), Vector3(1.22, 0.12, 1.45))
		wing.rotation_degrees.y = -side * 34.0
		cone(root, 0.12, 1.68, m[2], Vector3(-0.37, 0.44, side * 0.68), Vector3(side * 68.0, -side * 16.0, 28.0), 6)
		cone(root, 0.08, 0.54, m[1], Vector3(0.83, 0.32, side * 0.28), Vector3(0, 0, -84), 5)

static func _blight_spire(root: Node3D, glow: Material) -> void:
	var m := _bug_mats()
	sph(root, 2.3, m[0], Vector3(0, 0.28, 0), Vector3(1, 0.36, 1))
	cyl(root, 0.47, 0.91, 3.2, m[1], Vector3(0, 1.88, 0), Vector3.ZERO, 7)
	sph(root, 0.88, m[3], Vector3(0, 3.27, 0), Vector3(0.83, 1.0, 0.83))
	for index in range(5):
		var angle := TAU * index / 5.0
		var outward := Vector3(cos(angle), 0, sin(angle))
		cone(root, 0.25, 2.65, m[2], outward * 1.48 + Vector3(0, 1.6, 0), Vector3(18 * sin(angle), 0, -18 * cos(angle)), 6)
		sph(root, 0.15, glow, outward * 0.8 + Vector3(0, 3.3, 0))

static func _tunnel_mouth(root: Node3D, glow: Material) -> void:
	var m := _bug_mats()
	var shadow := mat("tunnel_interior", Color("#171022"))
	sph(root, 2.15, m[0], Vector3(0, 0.31, 0), Vector3(1.02, 0.48, 0.94))
	cyl(root, 1.24, 1.36, 0.27, shadow, Vector3(0.22, 1.24, 0), Vector3.ZERO, 9)
	for index in range(7):
		var angle := TAU * index / 7.0
		var radial := Vector3(cos(angle), 0, sin(angle))
		cone(root, 0.33, 1.42, m[2], radial * 1.41 + Vector3(0, 1.0, 0), Vector3(-21 * sin(angle), 0, 21 * cos(angle)), 6)
		sph(root, 0.14, glow, radial * 1.31 + Vector3(0, 1.36, 0))

static func _brood_keeper(root: Node3D, glow: Material) -> void:
	var materials := _bug_mats()
	sph(root, 0.87, materials[0], Vector3(-0.38, 0.8, 0), Vector3(1.32, 0.72, 0.96))
	sph(root, 0.59, materials[1], Vector3(0.53, 1.22, 0), Vector3(0.8, 1.25, 0.76))
	sph(root, 0.42, materials[2], Vector3(0.91, 1.65, 0), Vector3(0.95, 0.68, 0.84))
	_legs(root, materials[2], 3, 0.55, 1.15, 0.1, 0.40, -0.16, 58.0)
	for side in [-1.0, 1.0]:
		sph(root, 0.10, glow, Vector3(1.14, 1.76, side * 0.22))
		cone(root, 0.18, 0.88, materials[1], Vector3(0.27, 1.59, side * 0.57), Vector3(0, 0, 15), 6)
		for i in range(2):
			sph(root, 0.23, glow, Vector3(-0.46 - i * 0.44, 1.30, side * 0.42), Vector3(1, 1.24, 0.88), 8)

static func _brood_nest(root: Node3D, r: float, glow: Material) -> void:
	var m := _bug_mats()
	sph(root, r * 0.9, m[0], Vector3(0, 0.0, 0), Vector3(1, 0.6, 1), 24)
	sph(root, r * 0.55, m[1], Vector3(0, 0.8, 0), Vector3(1, 0.75, 1), 18)
	for i in range(11):
		var a := TAU * float(i) / 11.0
		var h := 2.2 + float(i % 3) * 0.7
		cone(root, 0.36, h, m[2], Vector3(cos(a) * r * 0.8, 0.9 + h * 0.4, sin(a) * r * 0.8), Vector3(sin(a) * 18.0, 0, -cos(a) * 18.0), 6)
	cone(root, 1.1, 3.8, m[1], Vector3(0, 3.0, 0), Vector3.ZERO, 8)
	sph(root, 1.05, m[3], Vector3(r * 0.82, 0.9, 0), Vector3(0.9, 1.0, 1.1))
	for i in range(5):
		var a2 := TAU * float(i) / 5.0 + 0.3
		sph(root, 0.45, glow, Vector3(cos(a2) * r * 0.55, 0.35, sin(a2) * r * 0.55), Vector3(1, 0.8, 1), 8)
	for i in range(6):
		var a3 := TAU * float(i) / 6.0
		cyl(root, 0.1, 0.2, 2.4, m[1], Vector3(cos(a3) * r * 0.98, 0.45, sin(a3) * r * 0.98), Vector3(sin(a3) * 80.0, 0, -cos(a3) * 80.0), 5)

static func _brood_growth_node(root: Node3D, radius: float, glow: Material) -> void:
	var materials := _bug_mats()
	sph(root, radius * 0.84, materials[0], Vector3.UP * 0.27, Vector3(1, 0.58, 1))
	sph(root, radius * 0.52, glow, Vector3.UP * 0.9, Vector3(1, 1.2, 1), 10)
	for i in range(5):
		var angle := TAU * float(i) / 5.0
		var radial := Vector3(cos(angle), 0, sin(angle))
		sph(root, radius * 0.42, materials[1], radial * radius * 0.72 + Vector3.UP * 0.24, Vector3(1, 0.5, 1), 8)
		cone(root, radius * 0.15, radius * 0.9, materials[2], radial * radius * 0.67 + Vector3.UP * 0.73, Vector3.ZERO, 5)

static func _brood_fixture(root: Node3D, radius: float, glow: Material, extractor: bool) -> void:
	var m := _bug_mats()
	sph(root, radius, m[0], Vector3(0, 0.25, 0), Vector3(1, 0.44, 1))
	for i in range(5):
		var angle := TAU * float(i) / 5.0
		var pos := Vector3(cos(angle), 0, sin(angle)) * (radius * 0.67)
		cone(root, 0.23, 1.3, m[2], pos + Vector3.UP * 0.85, Vector3.ZERO, 5)
		if not extractor:
			sph(root, 0.48, glow, pos * 0.8 + Vector3.UP * 0.83, Vector3(0.9, 1.35, 0.9))
	if extractor:
		var gas := mat("spore_aether", GAS, GAS, 0.8, 0.05, 0.55)
		cyl(root, 0.65, 0.95, 1.9, m[1], Vector3(0, 1.35, 0), Vector3.ZERO, 8)
		ring(root, 0.4, 0.71, gas, Vector3(0, 2.36, 0), Vector3.ZERO)
		sph(root, 0.35, gas, Vector3(0, 2.45, 0), Vector3(1, 0.65, 1))

# ---------------------------------------------------------------------------
# Aliens — Aurelian Concord
# ---------------------------------------------------------------------------
static func _alien_mats() -> Array:
	return [
		mat("a_ivory", IVORY, Color.BLACK, 1.0, 0.2, 0.4),
		mat("a_gold", GOLD, Color.BLACK, 1.0, 0.75, 0.3),
		mat("a_crystal", CRYSTAL, CRYSTAL, 1.1, 0.0, 0.2, 0.92),
		mat("a_stone", STONE_DARK, Color.BLACK, 1.0, 0.3, 0.6),
		mat("a_blade", Color("#f0dfa0"), Color("#ffd666"), 1.4, 0.0, 0.2),
	]

static func _mote(root: Node3D, team: Material) -> void:
	var m := _alien_mats()
	var hover := Node3D.new()
	hover.name = "Hover"
	hover.position = Vector3(0, 1.1, 0)
	root.add_child(hover)
	sph(hover, 0.3, m[2], Vector3.ZERO)
	ring(hover, 0.4, 0.5, m[1], Vector3.ZERO, Vector3(90, 0, 0))
	ring(hover, 0.5, 0.56, team, Vector3.ZERO, Vector3(60, 0, 20))
	for side in [-1.0, 1.0]:
		cone(hover, 0.12, 0.5, m[0], Vector3(-0.2, 0.0, side * 0.38), Vector3(side * 70.0, 0, 90), 4)
	cone(root, 0.3, 0.7, mat("a_beam", CRYSTAL, CRYSTAL, 1.2, 0.0, 0.5, 0.25), Vector3(0, 0.4, 0), Vector3(180, 0, 0), 10)

static func _veilseeker(root: Node3D, team: Material) -> void:
	var m := _alien_mats()
	var scan := mat("veilseeker_scan", Color("#6dffed"), Color("#19c2cc"), 1.65, 0.12, 0.25)
	var hover := Node3D.new()
	hover.name = "Hover"
	hover.position.y = 1.1
	root.add_child(hover)
	cyl(hover, 0.65, 0.92, 0.28, m[0], Vector3.ZERO, Vector3.ZERO, 6)
	cyl(hover, 0.38, 0.52, 0.47, m[1], Vector3(0, 0.23, 0), Vector3.ZERO, 6)
	ring(hover, 0.49, 0.60, team, Vector3(0.12, 0.62, 0), Vector3(0, 0, 52))
	ring(hover, 0.29, 0.36, scan, Vector3(0.18, 0.67, 0), Vector3(0, 0, 52))
	sph(hover, 0.24, scan, Vector3(0.22, 0.68, 0), Vector3(0.85, 0.80, 1.0), 8)
	for side in [-1.0, 1.0]:
		box(hover, Vector3(0.57, 0.16, 0.41), m[1], Vector3(-0.38, -0.03, side * 0.70), Vector3(0, side * 25.0, 0))
		sph(hover, 0.10, scan, Vector3(-0.45, -0.01, side * 0.88), Vector3.ONE, 6)

static func _farsight_wisp(root: Node3D, team: Material) -> void:
	var m := _alien_mats()
	var lens := mat("wisp_lens", Color("#dcfff4"), Color("#63ead5"), 2.3, 0.1, 0.2)
	sph(root, 0.36, m[0], Vector3(0, 0.5, 0), Vector3(1.15, 0.72, 0.95), 8)
	ring(root, 0.30, 0.42, team, Vector3(0.18, 0.52, 0), Vector3(0, 0, 80))
	sph(root, 0.23, lens, Vector3(0.34, 0.54, 0), Vector3(0.68, 1, 1), 8)
	for side in [-1.0, 1.0]:
		box(root, Vector3(0.74, 0.13, 0.22), m[1], Vector3(-0.15, 0.54, side * 0.36), Vector3(0, side * -29.0, side * 18.0))
		sph(root, 0.09, lens, Vector3(-0.40, 0.64, side * 0.58), Vector3.ONE, 6)

static func _lumen_carrier(root: Node3D, team: Material) -> void:
	var m := _alien_mats()
	var violet := mat("lumen_field", Color("#cda1ff"), Color("#a36bff"), 2.2, 0.1, 0.25)
	var hover := Node3D.new()
	hover.name = "Hover"
	hover.position.y = 1.1
	root.add_child(hover)
	cyl(hover, 0.90, 1.24, 0.34, m[0], Vector3.ZERO, Vector3.ZERO, 8)
	ring(hover, 0.92, 1.13, m[1], Vector3(0, 0.16, 0))
	sph(hover, 0.53, m[2], Vector3(0, 0.42, 0), Vector3(1.0, 0.8, 1.0), 10)
	for side in [-1.0, 1.0]:
		box(hover, Vector3(1.75, 0.22, 0.48), team, Vector3(-0.15, 0.0, side * 0.98), Vector3(0, side * 18.0, 0))
		cone(hover, 0.22, 0.65, m[1], Vector3(0.66, 0.02, side * 0.78), Vector3(0, 0, -90), 4)
	var mast := Node3D.new()
	mast.name = "PowerMast"
	root.add_child(mast)
	mast.hide()
	cyl(mast, 0.18, 0.34, 1.5, m[1], Vector3(0, 1.75, 0), Vector3.ZERO, 8)
	ring(mast, 0.68, 0.84, violet, Vector3(0, 2.66, 0), Vector3(0, 0, 20))
	ring(mast, 0.94, 1.03, m[1], Vector3(0, 2.66, 0), Vector3(0, 0, -20))
	sph(mast, 0.42, violet, Vector3(0, 2.66, 0), Vector3(0.7, 1.2, 0.7), 8)
	for side in [-1.0, 1.0]:
		box(mast, Vector3(0.38, 0.18, 1.08), m[0], Vector3(0, 0.20, side * 1.0))
		box(mast, Vector3(0.22, 0.95, 0.24), m[1], Vector3(0, 0.56, side * 0.95), Vector3(side * 24.0, 0, 0))

static func _sunblade(root: Node3D, team: Material, articulated: bool = false) -> void:
	var m := _alien_mats()
	caps(root, 0.3, 1.7, m[0], Vector3(0, 1.1, 0))
	sph(root, 0.24, m[0], Vector3(0.02, 2.0, 0))
	cone(root, 0.12, 0.7, m[1], Vector3(-0.12, 2.35, 0), Vector3(0, 0, 25), 5)
	sph(root, 0.1, team, Vector3(0.28, 1.5, 0))
	box(root, Vector3(0.5, 0.1, 0.55), team, Vector3(0.0, 1.55, 0), Vector3(0, 0, 18))
	for side in [-1.0, 1.0]:
		if articulated:
			_sunblade_arm(root, side, m[1])
		else:
			sph(root, 0.2, m[1], Vector3(0, 1.75, side * 0.42), Vector3(1, 0.7, 1))
			box(root, Vector3(1.5, 0.07, 0.2), m[4], Vector3(0.75, 1.2, side * 0.62), Vector3(0, side * -8.0, 0))
			box(root, Vector3(0.3, 0.12, 0.12), m[1], Vector3(0.1, 1.2, side * 0.58))
	box(root, Vector3(0.1, 1.3, 0.8), m[0], Vector3(-0.32, 0.9, 0), Vector3(0, 0, -6))
	for side2 in [-1.0, 1.0]:
		cyl(root, 0.07, 0.1, 0.8, m[1], Vector3(0, 0.4, side2 * 0.14), Vector3.ZERO, 6)

static func _sunblade_arm(root: Node3D, side: float, armor: Material) -> void:
	var side_name := "Left" if side < 0.0 else "Right"
	var arm := Node3D.new()
	arm.name = "Sunblade%sArm" % side_name
	arm.position = Vector3(0, 1.69, side * 0.50)
	root.add_child(arm)
	sph(arm, 0.25, armor, Vector3.ZERO, Vector3(1, 0.8, 1))
	var forearm := Node3D.new()
	forearm.name = "Sunblade%sForearm" % side_name
	forearm.position = Vector3(0.10, -0.22, side * 0.04)
	arm.add_child(forearm)
	box(forearm, Vector3(0.27, 0.40, 0.25), armor, Vector3(0.14, -0.16, side * 0.05), Vector3(0, 0, 27))
	var edge := mat("sunblade_edge", Color("#2ea8ff"), Color("#2384ff"), 1.7)
	var core := mat("sunblade_core", Color("#c8faff"), Color("#c8faff"), 1.65)
	var grip := Vector3(0.29, -0.29, side * 0.12)
	cone(forearm, 0.18, 1.64, edge, grip + Vector3(0.82, 0, 0), Vector3(0, 0, -90), 4)
	cone(forearm, 0.08, 1.53, core, grip + Vector3(0.77, 0.11, 0), Vector3(0, 0, -90), 4)
	for suffix in ["Base", "Tip"]:
		var marker := Marker3D.new()
		marker.name = side_name + "Blade" + suffix
		marker.position = grip + (Vector3(1.64, 0, 0) if suffix == "Tip" else Vector3.ZERO)
		forearm.add_child(marker)

static func _skirmisher(root: Node3D, team: Material) -> void:
	var m := _alien_mats()
	caps(root, 0.3, 1.7, m[0], Vector3(0, 1.45, 0), Vector3(0, 0, -8))
	sph(root, 0.26, m[0], Vector3(0.15, 2.45, 0))
	box(root, Vector3(0.12, 0.1, 0.3), m[2], Vector3(0.36, 2.48, 0))
	sph(root, 0.1, team, Vector3(0.28, 1.8, 0))
	for side in [-1.0, 1.0]:
		cyl(root, 0.08, 0.14, 1.4, m[1], Vector3(-0.05, 0.62, side * 0.24), Vector3(side * 8.0, 0, 14), 6)
		cyl(root, 0.06, 0.08, 0.6, m[1], Vector3(0.12, 0.12, side * 0.28), Vector3(0, 0, -50), 6)
		cone(root, 0.14, 0.9, m[1], Vector3(-0.35, 2.0, side * 0.2), Vector3(0, 0, 35), 4)
	cyl(root, 0.06, 0.08, 2.5, m[3], Vector3(1.0, 1.75, 0.3), Vector3(0, 0, -86), 8)
	sph(root, 0.1, m[2], Vector3(2.28, 1.72, 0.3))
	box(root, Vector3(0.5, 0.2, 0.18), m[1], Vector3(0.3, 1.72, 0.3))

static func _crownspire(root: Node3D, team: Material) -> void:
	var m := _alien_mats()
	var flux := mat("crown_flux", Color("#97fffd"), Color("#4bd9ed"), 2.15, 0.2, 0.22)
	var dark := mat("crown_inset", Color("#254052"), Color.BLACK, 1.0, 0.35, 0.55)
	cyl(root, 0.52, 1.01, 4.2, m[0], Vector3(-0.45, 0.65, 0), Vector3(0, 0, -90), 6)
	cyl(root, 0.33, 0.56, 2.0, dark, Vector3(1.52, 0.70, 0), Vector3(0, 0, -90), 8)
	ring(root, 0.49, 0.63, m[1], Vector3(1.26, 0.70, 0), Vector3(0, 0, 90))
	ring(root, 0.25, 0.36, flux, Vector3(2.47, 0.70, 0), Vector3(0, 0, 90))
	sph(root, 0.29, flux, Vector3(2.55, 0.70, 0), Vector3(0.60, 1.0, 1.0), 8)
	box(root, Vector3(1.2, 0.24, 0.76), team, Vector3(-0.51, 1.48, 0))
	sph(root, 0.29, flux, Vector3(-0.39, 1.63, 0), Vector3(1.48, 0.43, 0.8), 8)
	for side in [-1.0, 1.0]:
		box(root, Vector3(2.68, 0.34, 0.61), m[1], Vector3(-0.55, 0.76, side * 1.19), Vector3(0, side * -31.0, side * 8.0))
		cyl(root, 0.21, 0.44, 1.62, m[0], Vector3(-1.45, 0.62, side * 1.52), Vector3(0, 0, -90), 6)
		sph(root, 0.31, flux, Vector3(-2.20, 0.61, side * 1.52), Vector3(0.60, 1.0, 1.0), 8)
		box(root, Vector3(1.16, 0.24, 0.19), team, Vector3(-0.34, 0.87, side * 1.68), Vector3(0, side * -28.0, 0))

static func _spire_walker(root: Node3D, team: Material) -> void:
	var m := _alien_mats()
	for i in range(3):
		var a := TAU * float(i) / 3.0 + 0.5
		var dx := cos(a)
		var dz := sin(a)
		cyl(root, 0.1, 0.2, 4.2, m[1], Vector3(dx * 1.3, 2.1, dz * 1.3), Vector3(dz * 22.0, 0, -dx * 22.0), 6)
		cone(root, 0.18, 0.5, m[3], Vector3(dx * 1.9, 0.2, dz * 1.9), Vector3(180, 0, 0), 5)
	sph(root, 1.15, m[0], Vector3(0, 4.0, 0), Vector3(1.0, 0.8, 1.0), 20)
	ring(root, 1.0, 1.3, m[1], Vector3(0, 3.8, 0), Vector3.ZERO)
	ring(root, 0.95, 1.0, team, Vector3(0, 4.15, 0), Vector3.ZERO)
	sph(root, 0.55, m[2], Vector3(1.0, 4.0, 0), Vector3(0.8, 1.0, 1.0))
	for i in range(4):
		var a2 := TAU * float(i) / 4.0
		cone(root, 0.2, 1.3 + float(i % 2) * 0.5, m[2], Vector3(cos(a2) * 0.45 - 0.2, 5.0, sin(a2) * 0.45), Vector3(sin(a2) * 12.0, 0, -cos(a2) * 12.0), 5)

static func _heartstone(root: Node3D, r: float, team: Material) -> void:
	var m := _alien_mats()
	cyl(root, r * 0.98, r, 0.32, m[3], Vector3(0, 0.16, 0), Vector3.ZERO, 24)
	cyl(root, r * 0.8, r * 0.85, 0.32, m[0], Vector3(0, 0.48, 0), Vector3.ZERO, 24)
	cyl(root, r * 0.6, r * 0.64, 0.32, m[1], Vector3(0, 0.8, 0), Vector3.ZERO, 24)
	cyl(root, 0.0, 1.4, 6.0, m[2], Vector3(0, 3.8, 0), Vector3.ZERO, 6)
	for i in range(5):
		var a := TAU * float(i) / 5.0 + 0.3
		cyl(root, 0.0, 0.5, 2.4, m[2], Vector3(cos(a) * 2.3, 1.9, sin(a) * 2.3), Vector3(sin(a) * 18.0, 0, -cos(a) * 18.0), 5)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			box(root, Vector3(0.55, 3.1, 0.55), m[0], Vector3(sx * r * 0.72, 2.2, sz * r * 0.72))
			box(root, Vector3(0.7, 0.24, 0.7), m[1], Vector3(sx * r * 0.72, 3.85, sz * r * 0.72))
			sph(root, 0.16, team, Vector3(sx * r * 0.72, 4.15, sz * r * 0.72))
	for i in range(6):
		var a2 := TAU * float(i) / 6.0
		var shard := Node3D.new()
		shard.name = "Shard%d" % i
		shard.position = Vector3(cos(a2) * 3.3, 2.6 + float(i % 3) * 0.9, sin(a2) * 3.3)
		root.add_child(shard)
		cyl(shard, 0.0, 0.26, 1.0, m[2], Vector3.ZERO, Vector3.ZERO, 5)
		cyl(shard, 0.26, 0.0, 0.5, m[2], Vector3(0, 0.75, 0), Vector3.ZERO, 5)

static func _resonator(root: Node3D, team: Material) -> void:
	var m := _alien_mats()
	cyl(root, 0.9, 1.0, 0.3, m[3], Vector3(0, 0.15, 0), Vector3.ZERO, 16)
	cyl(root, 0.4, 0.62, 3.0, m[0], Vector3(0, 1.8, 0), Vector3.ZERO, 4)
	cyl(root, 0.62, 0.62, 0.22, m[1], Vector3(0, 0.55, 0), Vector3.ZERO, 4)
	cyl(root, 0.45, 0.45, 0.2, m[1], Vector3(0, 3.35, 0), Vector3.ZERO, 4)
	cyl(root, 0.0, 0.32, 1.0, m[2], Vector3(0, 3.95, 0), Vector3.ZERO, 5)
	cyl(root, 0.32, 0.0, 0.5, m[2], Vector3(0, 4.7, 0), Vector3.ZERO, 5)
	var halo := ring(root, 0.75, 0.82, team, Vector3(0, 2.7, 0), Vector3.ZERO)
	halo.name = "Halo"

static func _waystone(root: Node3D, r: float, team: Material) -> void:
	var m := _alien_mats()
	var portal := mat("a_portal", CRYSTAL, CRYSTAL, 0.9, 0.0, 0.2, 0.5)
	box(root, Vector3(r * 1.9, 0.35, r * 1.5), m[3], Vector3(0, 0.17, 0))
	box(root, Vector3(r * 1.7, 0.12, r * 1.3), m[0], Vector3(0, 0.42, 0))
	for side in [-1.0, 1.0]:
		box(root, Vector3(0.9, 4.0, 0.9), m[0], Vector3(side * r * 0.62, 2.4, 0))
		box(root, Vector3(1.05, 0.3, 1.05), m[1], Vector3(side * r * 0.62, 0.6, 0))
		box(root, Vector3(1.05, 0.3, 1.05), m[1], Vector3(side * r * 0.62, 4.35, 0))
		cone(root, 0.3, 0.9, m[2], Vector3(side * r * 0.62, 5.0, 0), Vector3.ZERO, 5)
	box(root, Vector3(r * 1.7, 0.8, 1.1), m[1], Vector3(0, 4.65, 0))
	sph(root, 0.26, team, Vector3(0, 4.65, 0.58))
	quad(root, Vector2(r * 1.05, 3.7), portal, Vector3(0, 2.4, 0), Vector3.ZERO)

static func _aether_prism(root: Node3D, radius: float, glow: Material) -> void:
	var m := _alien_mats()
	var gas := mat("prism_aether", GAS, GAS, 0.9, 0.1, 0.35)
	cyl(root, radius * 0.85, radius, 0.42, m[3], Vector3.UP * 0.23, Vector3.ZERO, 6)
	for i in range(3):
		var angle := TAU * float(i) / 3.0
		var pos := Vector3(cos(angle), 0, sin(angle)) * (radius * 0.62)
		cyl(root, 0.2, 0.33, 2.2, m[0], pos + Vector3.UP * 1.24, Vector3.ZERO, 4)
		sph(root, 0.18, glow, pos + Vector3.UP * 2.44)
	cyl(root, 0.0, 0.72, 1.35, gas, Vector3.UP * 2.35, Vector3.ZERO, 6)
	cyl(root, 0.72, 0.0, 0.8, gas, Vector3.UP * 1.28, Vector3.ZERO, 6)
	ring(root, 1.02, 1.12, m[1], Vector3.UP * 1.67, Vector3.ZERO)

# ---------------------------------------------------------------------------
# Resources
# ---------------------------------------------------------------------------
static func build_resource(res_type: String, seed_val: int, rich: bool = false) -> Node3D:
	var root := Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	if res_type == "crystal_field":
		var width_scale: float = RTSData.RESOURCE_RADIUS.crystal_field / 1.8
		var cm := [
			mat("res_crystal_a", Color("#2dd4bf"), Color("#14b8a6"), 1.6, 0.0, 0.2, 0.95),
			mat("res_crystal_b", Color("#38bdf8"), Color("#0ea5e9"), 1.6, 0.0, 0.2, 0.95),
		]
		if rich:
			cm = [
				mat("res_rich_gold", Color("#ffcf61"), Color("#f7a820"), 1.6, 0.0, 0.2, 0.95),
				mat("res_rich_amber", Color("#ffab42"), Color("#ee8426"), 1.6, 0.0, 0.2, 0.95),
			]
		var rock := mat("res_rock", Color("#4a4540"), Color.BLACK, 1.0, 0.1, 0.95)
		for i in range(3):
			var a := rng.randf() * TAU
			sph(root, 0.55 + rng.randf() * 0.3, rock, Vector3(cos(a) * width_scale, 0.18, sin(a) * width_scale), Vector3(width_scale, 0.45, width_scale), 8)
		for i in range(7):
			var a2 := TAU * float(i) / 7.0 + rng.randf() * 0.5
			var rad := (0.2 + rng.randf() * 0.9) * width_scale
			var h := 1.2 + rng.randf() * 1.7
			var c := cyl(root, 0.0, (0.3 + rng.randf() * 0.25) * width_scale, h, cm[i % 2],
				Vector3(cos(a2) * rad, h * 0.5, sin(a2) * rad),
				Vector3(rng.randf_range(-14, 14) * width_scale, rng.randf() * 360.0, rng.randf_range(-14, 14) * width_scale), 5)
			c.name = "Crystal%d" % i
	else:
		var basalt := mat("res_geyser_basalt", Color("#1d2420"), Color.BLACK, 1.0, 0.12, 0.90)
		var basalt_rim := mat("res_geyser_rim", Color("#2a342d"), Color.BLACK, 1.0, 0.18, 0.82)
		var fissure_key := "res_fissure_rich" if rich else "res_fissure_std"
		var fissure := _mats[fissure_key] as StandardMaterial3D if _mats.has(fissure_key) else null
		if fissure == null:
			fissure = StandardMaterial3D.new()
			fissure.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			fissure.albedo_color = Color("#8cff1a") if rich else Color("#24ff38")
			_mats[fissure_key] = fissure

		# 1. Wide soft additive neon-green ground bloom halo spilling onto surrounding terrain
		var ground_bloom := quad(root, Vector2(9.2, 9.2), neon_gas_bloom_mat(rich, 0.68, 3.1), Vector3(0.0, 0.05, 0.0), Vector3(-90.0, 0.0, 0.0))
		ground_bloom.name = "GroundBloom"
		ground_bloom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 2. Volcanic basalt caldera mound + jagged rock crags + glowing neon fissure cracks
		cyl(root, 1.62, 2.78, 0.46, basalt, Vector3(0.0, 0.23, 0.0), Vector3.ZERO, 20)
		ring(root, 1.42, 2.15, basalt_rim, Vector3(0.0, 0.48, 0.0))
		for i in range(8):
			var ang := TAU * float(i) / 8.0 + rng.randf_range(-0.14, 0.14)
			var crag_r := 1.92 + rng.randf_range(-0.12, 0.16)
			var crag_h := 0.68 + rng.randf_range(0.0, 0.42)
			var crag := cyl(root, 0.10, 0.46, crag_h, basalt_rim if i % 2 == 0 else basalt,
				Vector3(cos(ang) * crag_r, crag_h * 0.48 + 0.18, sin(ang) * crag_r),
				Vector3(-sin(ang) * 18.0, rad_to_deg(-ang), cos(ang) * 18.0), 5)
			crag.name = "Crag%d" % i
			var vein_a := ang + TAU / 16.0
			var vein := box(root, Vector3(0.92, 0.07, 0.11), fissure,
				Vector3(cos(vein_a) * 1.98, 0.40, sin(vein_a) * 1.98),
				Vector3(0.0, rad_to_deg(-vein_a), -14.0))
			vein.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 3. Boiling molten neon-green caldera pool + glowing inner collar
		var pool := cyl(root, 1.50, 1.50, 0.16, neon_gas_pool_mat(rich), Vector3(0.0, 0.34, 0.0), Vector3.ZERO, 24)
		pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var collar := ring(root, 1.34, 1.54, fissure, Vector3(0.0, 0.44, 0.0))
		collar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 4. Persistent 3D volumetric bloom aura hovering over the geyser mouth
		var core_aura := sph(root, 2.45, neon_gas_sphere_glow_mat(rich, 0.58, 2.45), Vector3(0.0, 1.05, 0.0), Vector3(1.0, 0.82, 1.0), 18)
		core_aura.name = "CoreBloom"
		core_aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		# 5. Real dynamic neon-green OmniLight3D illuminating rock crags, extractors, & workers
		var g_light := OmniLight3D.new()
		g_light.name = "GeyserLight"
		g_light.position = Vector3(0.0, 1.35, 0.0)
		g_light.light_color = Color("#7eff1f") if rich else Color("#22ff38")
		g_light.light_energy = 0.88
		g_light.omni_range = 7.6
		root.add_child(g_light)

		# 6. Rising volumetric neon gas jet & plumes (hidden when capped by an extractor)
		var jet := Node3D.new()
		jet.name = "UnboundJet"
		root.add_child(jet)
		var col_spire := sph(jet, 1.05, neon_gas_sphere_glow_mat(rich, 0.72, 2.05), Vector3(0.0, 1.65, 0.0), Vector3(0.82, 1.95, 0.82), 16)
		col_spire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in range(4):
			var plume_mat := neon_gas_sphere_glow_mat(rich, 0.62 - float(i) * 0.09, 2.15)
			var p := sph(jet, 0.88 + float(i) * 0.16, plume_mat, Vector3(0.0, 1.15 + float(i) * 0.88, 0.0), Vector3(1.0, 1.28, 1.0), 14)
			p.name = "Plume%d" % i
			p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root

static func footprint_half(unit_type: String) -> float:
	return float(RTSData.get_unit_def(unit_type).get("radius", 1.0))

static func _unset_subtree_owner(n: Node) -> void:
	if n == null:
		return
	n.owner = null
	for c in n.get_children():
		_unset_subtree_owner(c)

static func build_howitzer_transform_rig(owner_id: int) -> Node3D:
	var rig := Node3D.new()
	rig.name = "HowitzerTransformRig"

	var mob := build("howitzer", owner_id)
	var emp := build("howitzer_emplaced", owner_id)
	if mob == null or emp == null:
		return rig

	var mob_turret := mob.get_node_or_null("Turret") as Node3D
	var mob_gun: Node3D = null
	if mob_turret:
		mob_gun = mob_turret.get_node_or_null("Gun") as Node3D
		if mob_gun:
			mob_turret.remove_child(mob_gun)
			_unset_subtree_owner(mob_gun)
		mob.remove_child(mob_turret)
		_unset_subtree_owner(mob_turret)

	var emp_turret := emp.get_node_or_null("Turret") as Node3D
	var emp_gun: Node3D = null
	if emp_turret:
		emp_gun = emp_turret.get_node_or_null("Gun") as Node3D
		if emp_gun:
			emp_turret.remove_child(emp_gun)
			_unset_subtree_owner(emp_gun)
		emp.remove_child(emp_turret)
		_unset_subtree_owner(emp_turret)

	var dark_steel := mat("hw_xf_dark", STEEL_DARK, Color.BLACK, 1.0, 0.55, 0.45)
	var chrome := mat("hw_xf_chrome", Color("#dce6f2"), Color.BLACK, 1.0, 0.88, 0.18)
	var hazard := mat("hw_xf_hazard", Color("#f59e0b"), Color("#d97706"), 0.85, 0.2, 0.4)
	var team := team_mat(owner_id)

	# Central hydraulic lift jacks beneath the chassis
	var jack := Node3D.new()
	jack.name = "LiftJack"
	rig.add_child(jack)
	for sz in [-0.46, 0.46]:
		cyl(jack, 0.11, 0.13, 0.52, chrome, Vector3(-0.08, 0.26, sz), Vector3.ZERO, 10)
		cyl(jack, 0.16, 0.18, 0.18, dark_steel, Vector3(-0.08, 0.09, sz), Vector3.ZERO, 10)

	# Hull pivot + 4 articulated hydraulic outrigger stabilizer arms
	var hull_pivot := Node3D.new()
	hull_pivot.name = "HullPivot"
	rig.add_child(hull_pivot)

	mob.name = "MobileHull"
	mob.position = Vector3.ZERO
	mob.rotation = Vector3.ZERO
	hull_pivot.add_child(mob)

	emp.name = "EmplacedHull"
	emp.position = Vector3.ZERO
	emp.rotation = Vector3.ZERO
	hull_pivot.add_child(emp)

	var corners := [Vector2(1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, 1.0), Vector2(-1.0, -1.0)]
	for i in corners.size():
		var c: Vector2 = corners[i]
		var arm := Node3D.new()
		arm.name = "Outrigger_%d" % i
		arm.position = Vector3(c.x * 0.94, 0.54, c.y * 0.84)
		hull_pivot.add_child(arm)

		box(arm, Vector3(0.84, 0.22, 0.30), dark_steel, Vector3(0.42, 0.04, 0.0))
		box(arm, Vector3(0.48, 0.09, 0.32), team, Vector3(0.30, 0.16, 0.0))
		cyl(arm, 0.058, 0.058, 0.88, chrome, Vector3(0.56, -0.07, 0.0), Vector3(0.0, 0.0, 90.0), 10)
		box(arm, Vector3(0.22, 0.23, 0.31), hazard, Vector3(0.72, 0.04, 0.0))

		var spade := Node3D.new()
		spade.name = "Spade"
		spade.position = Vector3(1.12, -0.08, 0.0)
		arm.add_child(spade)
		box(spade, Vector3(0.46, 0.13, 0.44), dark_steel, Vector3(0.06, -0.06, 0.0))
		box(spade, Vector3(0.18, 0.22, 0.36), chrome, Vector3(0.22, -0.14, 0.0), Vector3(0.0, 0.0, -28.0))
		sph(spade, 0.075, hazard, Vector3(0.0, 0.06, 0.0))

	# Turret pivot + Gullwing Breech Blast Shields + Telescoping/Elevating Gun
	var turret_pivot := Node3D.new()
	turret_pivot.name = "TurretPivot"
	turret_pivot.position = Vector3(-0.12, 1.24, 0.0)
	rig.add_child(turret_pivot)

	if mob_turret:
		mob_turret.name = "MobileTurret"
		mob_turret.position = Vector3.ZERO
		mob_turret.rotation = Vector3.ZERO
		turret_pivot.add_child(mob_turret)
	if emp_turret:
		emp_turret.name = "EmplacedTurret"
		emp_turret.position = Vector3.ZERO
		emp_turret.rotation = Vector3.ZERO
		turret_pivot.add_child(emp_turret)

	for s_i in 2:
		var side := -1.0 if s_i == 0 else 1.0
		var shield := Node3D.new()
		shield.name = "BlastShield_%d" % s_i
		shield.position = Vector3(-0.16, 0.28, side * 0.68)
		turret_pivot.add_child(shield)
		box(shield, Vector3(0.92, 0.44, 0.10), team, Vector3(0.0, 0.14, side * 0.08))
		box(shield, Vector3(0.96, 0.12, 0.12), hazard, Vector3(0.0, 0.36, side * 0.08))

	var gun_pivot := Node3D.new()
	gun_pivot.name = "GunPivot"
	gun_pivot.position = Vector3(0.66, 0.28, 0.0)
	turret_pivot.add_child(gun_pivot)

	if mob_gun:
		mob_gun.name = "MobileGun"
		mob_gun.position = Vector3.ZERO
		mob_gun.rotation = Vector3.ZERO
		gun_pivot.add_child(mob_gun)
	if emp_gun:
		emp_gun.name = "EmplacedGun"
		emp_gun.position = Vector3.ZERO
		emp_gun.rotation = Vector3.ZERO
		gun_pivot.add_child(emp_gun)

	return rig
