extends RefCounted

# RTSIntroCrucible3D.gd — High-detail 3D Blackgate Penitentiary Forge Crucible
# and articulated Prisoner 626 (Corporal Trychus) CMC-style Power-Armor Suit-Up Rig
# for the 7-shot Opening Cinematic ("The Deal").

const Models = preload("res://scripts/RTSModels.gd")

static func stage_shot(
	shot_kind: String,
	world_root: Node3D,
	env: Environment,
	key_light: DirectionalLight3D,
	rim_light: DirectionalLight3D,
	fx_items: Array[Dictionary],
	actors: Array[Dictionary]
) -> Dictionary:
	var state := {
		"shot_kind": shot_kind,
		"use_bezier": true,
		"cam_from": Vector3(0, 4, 8),
		"cam_mid": Vector3(0, 3, 6),
		"cam_to": Vector3(0, 2, 5),
		"cam_look": Vector3(0, 1.8, 0),
		"cam_look_to": Vector3(0, 1.8, 0),
		"fov_from": 36.0,
		"fov_to": 34.0,
		"roll_from": 0.0,
		"roll_to": 0.0,
		"rig": {},
	}
	if world_root == null:
		return state

	if shot_kind.begins_with("saloon_"):
		return _stage_saloon_shot(shot_kind, state, world_root, env, key_light, rim_light, fx_items)

	_setup_crucible_lighting(shot_kind, env, key_light, rim_light)
	var chamber := _build_chamber_set(world_root, shot_kind, fx_items)

	match shot_kind:
		"deal_1_chamber":
			# Shot 1 (matches 1.jpg): High overhead crane looking down into the dark slate-green
			# subterranean Crucible Pit with 4 crouched yellow-lit robotic gantry arms & parting cell door
			var rook1 := _build_rook_rig(world_root, fx_items, false, false, false, false)
			rook1.root.position = Vector3(0.0, 0.08, -7.25)
			state.rig = {"chamber": chamber, "rook": rook1}
			state.cam_from = Vector3(0.0, 7.85, 8.65)
			state.cam_mid = Vector3(0.18, 6.45, 7.15)
			state.cam_to = Vector3(0.0, 5.15, 5.75)
			state.cam_look = Vector3(0.0, 0.85, -2.65)
			state.cam_look_to = Vector3(0.0, 1.35, -4.45)
			state.fov_from = 44.0
			state.fov_to = 37.0
			state.roll_from = -1.2
			state.roll_to = 0.6

		"deal_2_walk":
			# Shot 2: Prisoner 626 strides calmly out of the cell shadow clenching a glowing cigar
			# onto the central crucible grate; security gates & ankle clamps slam shut!
			var rook2 := _build_rook_rig(world_root, fx_items, false, false, false, false)
			rook2.root.position = Vector3(0.0, 0.08, -4.2)
			state.rig = {"chamber": chamber, "rook": rook2}
			state.cam_from = Vector3(-2.35, 1.18, 3.85)
			state.cam_mid = Vector3(-1.65, 1.42, 3.35)
			state.cam_to = Vector3(1.45, 1.68, 3.10)
			state.cam_look = Vector3(0.0, 1.85, -2.85)
			state.cam_look_to = Vector3(0.0, 1.95, 0.0)
			state.fov_from = 38.0
			state.fov_to = 33.0
			state.roll_from = -2.0
			state.roll_to = 1.0

		"deal_3_torso":
			# Shot 3 (matches hqdefault.jpg & 2.jpg): Tight 3/4 torso close-up with dangling hydraulic hoses,
			# bionic shoulder needles punching in, and chrome/gunmetal chest & back cuirass slamming shut!
			var rook3 := _build_rook_rig(world_root, fx_items, true, true, false, false)
			rook3.root.position = Vector3(0.0, 0.08, 0.0)
			state.rig = {"chamber": chamber, "rook": rook3}
			state.cam_from = Vector3(2.25, 2.15, 2.65)
			state.cam_mid = Vector3(1.92, 2.05, 2.35)
			state.cam_to = Vector3(1.48, 1.98, 2.18)
			state.cam_look = Vector3(-0.04, 1.96, 0.04)
			state.cam_look_to = Vector3(0.0, 2.02, 0.02)
			state.fov_from = 33.0
			state.fov_to = 30.0
			state.roll_from = 2.2
			state.roll_to = -1.2

		"deal_4_pauldrons":
			# Shot 4: Dynamic low-angle orbit as leg greaves lock and massive domed CMC shoulder pauldrons
			# + power-gauntlets descend on robotic arms and slam-bolt onto his frame in a shower of sparks!
			var rook4 := _build_rook_rig(world_root, fx_items, false, true, true, false)
			rook4.root.position = Vector3(0.0, 0.08, 0.0)
			state.rig = {"chamber": chamber, "rook": rook4}
			state.cam_from = Vector3(-2.65, 1.62, 2.95)
			state.cam_mid = Vector3(0.05, 1.92, 3.25)
			state.cam_to = Vector3(2.55, 2.22, 2.85)
			state.cam_look = Vector3(0.0, 1.92, 0.0)
			state.cam_look_to = Vector3(0.0, 2.12, 0.0)
			state.fov_from = 37.0
			state.fov_to = 34.0
			state.roll_from = -2.8
			state.roll_to = 1.8

		"deal_5_seal":
			# Shot 5: Overhead hydraulic helmet press drives the heavy domed combat helmet & collar ring
			# down over Rook's head and twist-locks the bayonet seal ("Combat suit sealed... and locked.")
			var rook5 := _build_rook_rig(world_root, fx_items, false, true, true, true)
			rook5.root.position = Vector3(0.0, 0.08, 0.0)
			state.rig = {"chamber": chamber, "rook": rook5}
			state.cam_from = Vector3(-1.45, 2.82, 2.25)
			state.cam_mid = Vector3(-0.62, 2.60, 1.92)
			state.cam_to = Vector3(0.58, 2.48, 1.78)
			state.cam_look = Vector3(0.0, 2.44, 0.04)
			state.cam_look_to = Vector3(0.0, 2.40, 0.08)
			state.fov_from = 33.0
			state.fov_to = 28.0

		"deal_6_time":
			# Shot 6 (matches 3.jpg!): Symmetrical ultra-tight macro close-up inside the dark blue-steel
			# armored collar & raised gold-rimmed visor — cigar flares orange on inhale, "Hell... it's about damn time.",
			# and the heavy gold visor SLAMS shut!
			var rook6 := _build_rook_rig(world_root, fx_items, false, true, true, true)
			rook6.root.position = Vector3(0.0, 0.08, 0.0)
			state.rig = {"chamber": chamber, "rook": rook6}
			state.cam_from = Vector3(0.0, 2.43, 1.48)
			state.cam_mid = Vector3(0.0, 2.42, 1.36)
			state.cam_to = Vector3(0.0, 2.41, 1.26)
			state.cam_look = Vector3(0.0, 2.395, 0.16)
			state.cam_look_to = Vector3(0.0, 2.395, 0.16)
			state.fov_from = 26.5
			state.fov_to = 24.0

		"deal_7_launch":
			# Shot 7: Heroic low-angle wide shot — sealed Mk-IV Rook flexes his power-gauntlets, locks his
			# twin-barrel assault cannon, and marches toward parting Hangar Blast Doors as Sable's Rampart hovers outside!
			var rook7 := _build_rook_rig(world_root, fx_items, false, true, true, true)
			rook7.root.position = Vector3(0.0, 0.08, 0.35)
			rook7.root.rotation.y = PI # Facing toward the parting Vesper exit doors (-Z) -> wait: face camera (+Z) then turn, or face +Z with parting doors behind?
			# Facing +Z toward camera while Sable's Rampart descends in sunlit Vesper canyon right behind him through giant open doors (-Z), OR camera in front-low as Rook strides forward toward camera (+Z) out of the crucible while Rampart swoops overhead!
			rook7.root.rotation.y = 0.0
			_add_vesper_exit_backdrop(world_root, actors)
			state.rig = {"chamber": chamber, "rook": rook7}
			state.cam_from = Vector3(-1.85, 1.15, 4.15)
			state.cam_mid = Vector3(-0.65, 1.45, 4.85)
			state.cam_to = Vector3(1.25, 1.95, 5.55)
			state.cam_look = Vector3(0.0, 1.95, -0.4)
			state.cam_look_to = Vector3(0.0, 2.15, -1.8)
			state.fov_from = 36.0
			state.fov_to = 40.0
			state.roll_from = -2.5
			state.roll_to = 1.0

	return state


static func animate_shot(state: Dictionary, delta: float, progress: float, total_elapsed: float) -> float:
	var shake := 0.0
	var kind := str(state.get("shot_kind", ""))
	if kind.begins_with("saloon_"):
		return _animate_saloon_shot(state, delta, progress, total_elapsed)
	var rig: Dictionary = state.get("rig", {})
	var chamber: Dictionary = rig.get("chamber", {})
	var rook: Dictionary = rig.get("rook", {})
	if rook.is_empty():
		return 0.0

	var root: Node3D = rook.get("root")
	if root == null or not is_instance_valid(root):
		return 0.0

	# Subtle breathing & cigar smoke rise across all shots
	var smoke_nodes: Array = rook.get("smoke_puffs", [])
	for i in smoke_nodes.size():
		var sp: MeshInstance3D = smoke_nodes[i]
		if is_instance_valid(sp):
			var cyc := fmod(total_elapsed * 0.55 + float(i) * 0.33, 1.0)
			sp.position = Vector3(-0.075 - cyc * 0.04 + sin(total_elapsed * 3.0 + float(i)) * 0.015, -0.04 + cyc * 0.24, 0.27 + cyc * 0.03)
			var sc := lerpf(0.45, 1.65, cyc)
			sp.scale = Vector3(sc, sc * 0.85, sc)
			var smat := sp.material_override as StandardMaterial3D
			if smat:
				smat.albedo_color.a = sin(cyc * PI) * 0.28

	var gantries: Array = chamber.get("gantries", [])

	match kind:
		"deal_1_chamber":
			# Cell 626 blast doors part slowly; Rook steps slightly forward in silhouette; gantry arms breathe/track
			var door_u := smoothstep(0.14, 0.78, progress)
			_set_cell_doors(chamber, door_u)
			root.position.z = lerpf(-7.55, -6.35, smoothstep(0.38, 0.96, progress))
			_pose_gantries(gantries, lerpf(0.0, 0.22, progress), total_elapsed)

		"deal_2_walk":
			_set_cell_doors(chamber, 1.0)
			var walk_u := smoothstep(0.0, 0.72, progress)
			root.position.z = lerpf(-4.35, 0.0, walk_u)
			var stride_phase := walk_u * PI * 5.0
			var walking := 1.0 - smoothstep(0.64, 0.76, progress)
			root.position.y = 0.08 + absf(sin(stride_phase)) * 0.055 * walking
			(rook.leg_l as Node3D).rotation.x = sin(stride_phase) * 0.34 * walking
			(rook.leg_r as Node3D).rotation.x = -sin(stride_phase) * 0.34 * walking
			(rook.arm_l as Node3D).rotation.x = -sin(stride_phase) * 0.20 * walking
			(rook.arm_r as Node3D).rotation.x = sin(stride_phase) * 0.20 * walking
			# Security gates & ankle clamps slam up at progress 0.74!
			var clamp_u := smoothstep(0.70, 0.86, progress)
			_set_ankle_clamps(chamber, clamp_u)
			_pose_gantries(gantries, lerpf(0.22, 0.65, smoothstep(0.45, 0.95, progress)), total_elapsed)
			if progress > 0.74 and progress < 0.80:
				shake = 0.09

		"deal_3_torso":
			_set_cell_doors(chamber, 0.15)
			_set_ankle_clamps(chamber, 1.0)
			# Arms held out in hydraulic restraints (like hqdefault.jpg & 2.jpg!)
			(rook.arm_l as Node3D).rotation.z = deg_to_rad(-52.0)
			(rook.arm_r as Node3D).rotation.z = deg_to_rad(52.0)
			# Phase A (0.12 -> 0.28): Bionic shoulder needles punch in!
			var needle_u := smoothstep(0.10, 0.24, progress) - 0.35 * smoothstep(0.42, 0.58, progress)
			var nl: Node3D = rook.get("needle_l")
			var nr: Node3D = rook.get("needle_r")
			if nl and nr:
				nl.position = Vector3(lerpf(-1.05, -0.34, clampf(needle_u, 0.0, 1.0)), 1.48, 0.08)
				nr.position = Vector3(lerpf(1.05, 0.34, clampf(needle_u, 0.0, 1.0)), 1.48, 0.08)
			# Torso flinch when needles punch in
			var flinch := sin(clampf((progress - 0.18) / 0.16, 0.0, 1.0) * PI)
			(rook.torso as Node3D).rotation.x = -0.11 * flinch
			(rook.head as Node3D).rotation.x = -0.18 * flinch
			if progress > 0.19 and progress < 0.25:
				shake = 0.11

			# Phase B (0.42 -> 0.66): Front Chest Cuirass & Rear Dorsal Reactor SLAM shut!
			var cuirass_u := smoothstep(0.40, 0.62, progress)
			var chest_shell: Node3D = rook.get("chest_shell")
			var back_shell: Node3D = rook.get("back_shell")
			if chest_shell and back_shell:
				chest_shell.visible = progress >= 0.32
				back_shell.visible = progress >= 0.32
				chest_shell.position.z = lerpf(0.95, 0.0, cuirass_u)
				back_shell.position.z = lerpf(-0.95, 0.0, cuirass_u)
			if progress > 0.59 and progress < 0.67:
				shake = 0.15
			_pose_gantries(gantries, lerpf(0.75, 1.0, cuirass_u), total_elapsed)

		"deal_4_pauldrons":
			_set_ankle_clamps(chamber, 1.0)
			# Arms held wide as pauldrons & gauntlets clamp on, then flex down powerfully!
			var flex_u := smoothstep(0.68, 0.96, progress)
			(rook.arm_l as Node3D).rotation = Vector3(lerpf(0.0, -0.35, flex_u), 0.0, deg_to_rad(lerpf(-50.0, -18.0, flex_u)))
			(rook.arm_r as Node3D).rotation = Vector3(lerpf(0.0, -0.35, flex_u), 0.0, deg_to_rad(lerpf(50.0, 18.0, flex_u)))

			var greave_u := smoothstep(0.04, 0.28, progress)
			for side_idx in 2:
				var gr: Node3D = rook.greaves[side_idx]
				gr.scale = Vector3(lerpf(1.35, 1.0, greave_u), 1.0, lerpf(1.35, 1.0, greave_u))

			var paul_u := smoothstep(0.26, 0.54, progress)
			var pl: Node3D = rook.get("pauldron_l")
			var pr: Node3D = rook.get("pauldron_r")
			var gl: Node3D = rook.get("gauntlet_l")
			var gr_arm: Node3D = rook.get("gauntlet_r")
			if pl and pr:
				pl.position = Vector3(lerpf(-0.68, 0.0, paul_u), lerpf(0.42, 0.0, paul_u), 0.0)
				pr.position = Vector3(lerpf(0.68, 0.0, paul_u), lerpf(0.42, 0.0, paul_u), 0.0)
			if gl and gr_arm:
				gl.position.y = lerpf(-0.48, 0.0, paul_u)
				gr_arm.position.y = lerpf(-0.48, 0.0, paul_u)
			if progress > 0.51 and progress < 0.59:
				shake = 0.14
			_pose_gantries(gantries, 1.0 - 0.55 * smoothstep(0.60, 0.95, progress), total_elapsed)

		"deal_5_seal":
			# Overhead press drives the domed combat helmet down over Rook's head; visor remains raised!
			(rook.arm_l as Node3D).rotation.z = deg_to_rad(-18.0)
			(rook.arm_r as Node3D).rotation.z = deg_to_rad(18.0)
			var helm_u := smoothstep(0.06, 0.62, progress)
			var helm: Node3D = rook.get("helmet_dome")
			var visor: Node3D = rook.get("visor_pivot")
			var press: Node3D = chamber.get("helmet_press")
			if helm:
				helm.position.y = lerpf(0.62, 0.0, helm_u)
				# Slight bayonet twist-lock as it seats on the collar!
				helm.rotation.y = lerpf(0.32, 0.0, smoothstep(0.48, 0.78, progress))
			if visor:
				visor.rotation.x = deg_to_rad(-52.0)
			if press:
				var retract_u := smoothstep(0.76, 0.98, progress)
				press.position.y = lerpf(4.15, 3.08, helm_u) + retract_u * 0.95
			if progress > 0.58 and progress < 0.66:
				shake = 0.08

		"deal_6_time":
			# THE ICONIC 3.jpg SHOT:
			# Helmet seated, gold-rimmed visor raised (-52 deg) until u = 0.74, then SLAMS shut (0 deg)!
			var helm6: Node3D = rook.get("helmet_dome")
			var visor6: Node3D = rook.get("visor_pivot")
			var hud_glow: MeshInstance3D = rook.get("visor_hud_glow")
			var ember_light: OmniLight3D = rook.get("ember_light")
			var ember_mat: StandardMaterial3D = rook.get("ember_mat")
			if helm6:
				helm6.position.y = 0.0
				helm6.rotation.y = 0.0
			# Cigar drag flare (0.08 -> 0.48): bright orange glow illuminates Rook's jaw & cheek!
			var drag_flare := sin(clampf((progress - 0.06) / 0.44, 0.0, 1.0) * PI)
			if ember_light:
				ember_light.light_energy = 0.55 + 2.15 * drag_flare
			if ember_mat:
				ember_mat.albedo_color = Color("#ff5a14").lerp(Color("#ffdf7a"), drag_flare)
			# Subtle defiant chin lift right before "Hell... it's about time."
			(rook.head as Node3D).rotation.x = lerpf(0.06, -0.03, smoothstep(0.18, 0.55, progress))

			# Heavy gold-rimmed visor SLAMS down at progress 0.75 -> 0.86!
			var slam_u := smoothstep(0.75, 0.86, progress)
			var cigar6: Node3D = rook.get("cigar_root")
			if cigar6:
				cigar6.position.z = lerpf(0.158, 0.085, slam_u)
			if ember_light and slam_u > 0.01:
				ember_light.light_energy *= lerpf(1.0, 0.35, slam_u)
			if visor6:
				visor6.rotation.x = deg_to_rad(lerpf(-52.0, 0.0, slam_u * slam_u))
			if hud_glow:
				hud_glow.visible = progress >= 0.84
				var hmat := hud_glow.material_override as StandardMaterial3D
				if hmat:
					hmat.albedo_color.a = smoothstep(0.84, 0.96, progress) * 0.72
			if progress > 0.84 and progress < 0.91:
				shake = 0.12

		"deal_7_launch":
			# Visor sealed, weapon in hands, Rook marches powerfully forward as outer blast doors open!
			var visor7: Node3D = rook.get("visor_pivot")
			var hud7: MeshInstance3D = rook.get("visor_hud_glow")
			var gun7: Node3D = rook.get("heavy_rifle")
			if visor7:
				visor7.rotation.x = 0.0
			if hud7:
				hud7.visible = true
			if gun7:
				gun7.visible = true
			_set_ankle_clamps(chamber, 0.0)
			_set_cell_doors(chamber, 1.0)
			var march_u := smoothstep(0.12, 0.95, progress)
			root.position.z = lerpf(0.15, 2.35, march_u)
			var m_phase := march_u * PI * 4.0
			root.position.y = 0.08 + absf(sin(m_phase)) * 0.06
			(rook.leg_l as Node3D).rotation.x = sin(m_phase) * 0.30
			(rook.leg_r as Node3D).rotation.x = -sin(m_phase) * 0.30
			(rook.arm_l as Node3D).rotation = Vector3(-0.55, 0.25, deg_to_rad(-14.0))
			(rook.arm_r as Node3D).rotation = Vector3(-0.62, -0.22, deg_to_rad(14.0))

	return shake


static func _setup_crucible_lighting(
	shot_kind: String,
	env: Environment,
	key_light: DirectionalLight3D,
	rim_light: DirectionalLight3D
) -> void:
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#060b09")
	env.fog_enabled = true
	env.fog_light_color = Color("#111e18")
	env.fog_density = 0.032 if shot_kind != "deal_6_time" else 0.012
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#4d685c")
	env.ambient_light_energy = 0.44 if shot_kind != "deal_6_time" else 0.34
	env.glow_enabled = true
	env.glow_intensity = 0.58

	if key_light:
		if shot_kind == "deal_6_time":
			# Dramatic top-down tungsten light grazing brow, nose bridge, and cigar (exact 3.jpg lighting!)
			key_light.rotation_degrees = Vector3(-68.0, -8.0, 0.0)
			key_light.light_color = Color("#ffe0b2")
			key_light.light_energy = 0.66
		elif shot_kind == "deal_5_seal":
			key_light.rotation_degrees = Vector3(-58.0, -18.0, 0.0)
			key_light.light_color = Color("#ffdba6")
			key_light.light_energy = 0.92
		else:
			key_light.rotation_degrees = Vector3(-54.0, -28.0, 0.0)
			key_light.light_color = Color("#ffdba6")
			key_light.light_energy = 1.32

	if rim_light:
		rim_light.rotation_degrees = Vector3(-22.0, 152.0, 0.0)
		rim_light.light_color = Color("#58c9a2") if shot_kind != "deal_7_launch" else Color("#ff9d4c")
		rim_light.light_energy = 0.88 if shot_kind != "deal_6_time" else 0.52


static func _add_catenary_hose(parent: Node3D, p0: Vector3, p1: Vector3, sag: float, radius: float, mat: Material) -> void:
	var segs := 8
	var prev := p0
	for i in range(1, segs + 1):
		var t := float(i) / float(segs)
		var pt := p0.lerp(p1, t)
		pt.y -= sag * 4.0 * t * (1.0 - t)
		var d := pt - prev
		var len := d.length()
		if len > 0.005:
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = radius
			cm.bottom_radius = radius
			cm.height = len * 1.06
			cm.radial_segments = 8
			mi.mesh = cm
			mi.material_override = mat
			mi.position = (prev + pt) * 0.5
			var up := d.normalized()
			var ref := Vector3.FORWARD if absf(up.dot(Vector3.UP)) > 0.95 else Vector3.UP
			var right := ref.cross(up).normalized()
			var fwd := up.cross(right).normalized()
			mi.basis = Basis(right, up, fwd)
			parent.add_child(mi)
		prev = pt


static func _build_chamber_set(world_root: Node3D, shot_kind: String, fx_items: Array[Dictionary]) -> Dictionary:
	var dark_iron := Models.mat("cruc_iron", Color("#18201d"), Color.BLACK, 1.0, 0.68, 0.42)
	var slate_wall := Models.mat("cruc_wall", Color("#121917"), Color.BLACK, 1.0, 0.25, 0.82)
	var oiled_steel := Models.mat("cruc_oiled", Color("#2a3532"), Color.BLACK, 1.0, 0.78, 0.30)
	var chrome := Models.mat("cruc_chrome", Color("#cfdbe0"), Color.BLACK, 1.0, 0.92, 0.16)
	var hazard := Models.mat("cruc_hazard", Color("#c78d20"), Color("#6e4808"), 0.5, 0.25, 0.48)
	var work_lamp := Models.mat("cruc_work_lamp", Color("#ffe680"), Color("#ffbe30"), 2.2, 0.0, 0.2)
	var pit_glow := Models.mat("cruc_pit_glow", Color("#286e4c"), Color("#1f8a58"), 1.35, 0.0, 0.4)
	var hose_mat := Models.mat("cruc_hose", Color("#101414"), Color.BLACK, 1.0, 0.35, 0.55)

	# 1. Deep Sunken Sump Floor (y = -2.2) + eerie green-slate coolant glow beneath the catwalk
	Models.box(world_root, Vector3(36.0, 0.4, 36.0), slate_wall, Vector3(0.0, -2.4, -2.0))
	Models.cyl(world_root, 5.2, 5.8, 0.12, pit_glow, Vector3(0.0, -2.15, -1.5), Vector3.ZERO, 24)
	var sump_light := OmniLight3D.new()
	sump_light.position = Vector3(0.0, -1.2, -1.2)
	sump_light.light_color = Color("#46b884")
	sump_light.light_energy = 1.15
	sump_light.omni_range = 11.5
	world_root.add_child(sump_light)

	# Overhead warm crucible spotlight + front specular fill so dark armor gleams cleanly in gl_compatibility!
	var spot := SpotLight3D.new()
	spot.position = Vector3(0.0, 6.8, 0.9)
	spot.rotation_degrees = Vector3(-78.0, 0.0, 0.0)
	spot.light_color = Color("#ffdfa4")
	spot.light_energy = 2.4 if not (shot_kind in ["deal_5_seal", "deal_6_time"]) else (1.35 if shot_kind == "deal_5_seal" else 0.62)
	spot.spot_range = 14.0
	spot.spot_angle = 38.0
	world_root.add_child(spot)

	var front_fill := OmniLight3D.new()
	front_fill.position = Vector3(0.6, 2.45, 2.65)
	front_fill.light_color = Color("#88b8d6")
	front_fill.light_energy = 0.85 if not (shot_kind in ["deal_5_seal", "deal_6_time"]) else (0.45 if shot_kind == "deal_5_seal" else 0.16)
	front_fill.omni_range = 7.5
	world_root.add_child(front_fill)

	# 2. Central Circular Crucible Platform & Perforated Catwalk Bridge (z = -8.0 .. 0.0)
	Models.cyl(world_root, 2.35, 2.75, 0.55, dark_iron, Vector3(0.0, -0.20, 0.0), Vector3.ZERO, 28)
	Models.ring(world_root, 1.95, 2.32, oiled_steel, Vector3(0.0, 0.08, 0.0))
	Models.cyl(world_root, 1.92, 1.92, 0.08, dark_iron, Vector3(0.0, 0.04, 0.0), Vector3.ZERO, 24)
	for b_i in 8:
		var ba := float(b_i) * TAU / 8.0
		Models.box(world_root, Vector3(0.28, 0.06, 0.14), hazard, Vector3(cos(ba) * 2.12, 0.09, sin(ba) * 2.12), Vector3(0, rad_to_deg(-ba), 0))

	# Catwalk grate bridge leading back to Cell 626
	for side in [-1.0, 1.0]:
		Models.box(world_root, Vector3(0.22, 0.34, 6.8), oiled_steel, Vector3(side * 1.28, -0.06, -5.1))
		Models.box(world_root, Vector3(0.08, 0.06, 6.6), hazard, Vector3(side * 1.22, 0.12, -5.1))
	for r_i in 18:
		var rz := -2.0 - float(r_i) * 0.36
		Models.box(world_root, Vector3(2.36, 0.05, 0.16), dark_iron, Vector3(0.0, 0.05, rz))

	# 4 Articulated Ankle/Platform Lockdown Gates around the Crucible
	var ankle_clamps: Array[Node3D] = []
	for c_i in 4:
		var ca := deg_to_rad(45.0 + float(c_i) * 90.0)
		var gate := Node3D.new()
		gate.position = Vector3(cos(ca) * 1.65, 0.08, sin(ca) * 1.65)
		gate.rotation.y = -ca + PI * 0.5
		Models.box(gate, Vector3(0.68, 0.72, 0.14), oiled_steel, Vector3(0.0, 0.36, 0.0))
		Models.box(gate, Vector3(0.62, 0.12, 0.16), hazard, Vector3(0.0, 0.66, 0.0))
		Models.cyl(gate, 0.05, 0.05, 0.55, chrome, Vector3(0.0, 0.28, -0.12), Vector3(22, 0, 0), 8)
		world_root.add_child(gate)
		ankle_clamps.append(gate)

	# 3. Curved Concrete-and-Iron Penitentiary Pit Walls & Cell 626 Blast Door (z = -8.4)
	for w_i in 9:
		var wa := lerpf(-PI * 0.82, -PI * 0.18, float(w_i) / 8.0)
		var wx := cos(wa) * 9.6
		var wz := sin(wa) * 9.2 - 1.2
		if absf(wx) < 2.3 and wz < -7.0:
			continue
		Models.box(world_root, Vector3(3.4, 9.5, 0.9), slate_wall, Vector3(wx, 2.4, wz), Vector3(0, rad_to_deg(-wa) + 90.0, 0))
		Models.box(world_root, Vector3(0.45, 9.5, 1.15), dark_iron, Vector3(wx * 0.94, 2.4, wz * 0.94), Vector3(0, rad_to_deg(-wa) + 90.0, 0))

	# Cell 626 doorframe & twin sliding blast doors (tall lintel so Prisoner 626 stands cleanly framed!)
	Models.box(world_root, Vector3(5.6, 4.8, 0.8), dark_iron, Vector3(0.0, 5.5, -8.55))
	Models.box(world_root, Vector3(1.6, 5.8, 0.85), dark_iron, Vector3(-2.45, 2.5, -8.55))
	Models.box(world_root, Vector3(1.6, 5.8, 0.85), dark_iron, Vector3(2.45, 2.5, -8.55))
	Models.box(world_root, Vector3(4.2, 5.6, 2.6), Models.mat("cell_dark", Color("#050807")), Vector3(0.0, 2.5, -10.1))

	var cell_backlight := OmniLight3D.new()
	cell_backlight.position = Vector3(0.0, 2.6, -9.2)
	cell_backlight.light_color = Color("#8fd8c0") if shot_kind != "deal_7_launch" else Color("#ffae52")
	cell_backlight.light_energy = 1.65 if shot_kind != "deal_7_launch" else 3.4
	cell_backlight.omni_range = 7.5
	world_root.add_child(cell_backlight)

	var cell_doors: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var dnode := Node3D.new()
		dnode.position = Vector3(side * 0.84, 2.05, -8.42)
		Models.box(dnode, Vector3(1.68, 4.1, 0.34), oiled_steel)
		Models.box(dnode, Vector3(0.16, 3.8, 0.38), hazard, Vector3(-side * 0.72, 0.0, 0.0))
		for rib in [-1.1, 0.0, 1.1]:
			Models.box(dnode, Vector3(1.42, 0.16, 0.40), dark_iron, Vector3(0.0, rib, 0.0))
		world_root.add_child(dnode)
		cell_doors.append(dnode)

	# 4. Four Towering Multi-Jointed Robotic Suit-Assembly Gantries (matches 1.jpg!)
	var gantries: Array[Dictionary] = []
	var g_coords := [
		Vector3(-3.15, 0.0, -2.55),
		Vector3(3.15, 0.0, -2.55),
		Vector3(-3.25, 0.0, 2.15),
		Vector3(3.25, 0.0, 2.15),
	]
	for g_i in g_coords.size():
		var gp: Vector3 = g_coords[g_i]
		var g_root := Node3D.new()
		g_root.position = gp
		g_root.rotation.y = atan2(-gp.x, -gp.z)
		world_root.add_child(g_root)

		Models.cyl(g_root, 0.68, 0.86, 0.75, dark_iron, Vector3(0, 0.36, 0), Vector3.ZERO, 14)
		var boom := Node3D.new()
		boom.position = Vector3(0, 0.72, 0)
		g_root.add_child(boom)
		Models.box(boom, Vector3(0.46, 2.35, 0.52), oiled_steel, Vector3(0, 1.12, -0.15), Vector3(-16, 0, 0))
		Models.cyl(boom, 0.085, 0.095, 1.95, chrome, Vector3(0.22, 1.05, 0.18), Vector3(-10, 0, 0), 10)
		Models.cyl(boom, 0.085, 0.095, 1.95, chrome, Vector3(-0.22, 1.05, 0.18), Vector3(-10, 0, 0), 10)

		var forearm := Node3D.new()
		forearm.position = Vector3(0, 2.18, -0.45)
		boom.add_child(forearm)
		Models.sph(forearm, 0.34, dark_iron, Vector3.ZERO)
		Models.box(forearm, Vector3(0.36, 0.38, 1.85), oiled_steel, Vector3(0, 0.08, 0.92))
		Models.cyl(forearm, 0.065, 0.065, 1.65, chrome, Vector3(0, -0.16, 0.85), Vector3(90, 0, 0), 10)
		# Signature yellow-amber gantry work floodlight (just like 1.jpg!)
		Models.box(forearm, Vector3(0.42, 0.22, 0.24), dark_iron, Vector3(0, 0.34, 0.55))
		Models.box(forearm, Vector3(0.34, 0.14, 0.08), work_lamp, Vector3(0, 0.34, 0.68))
		var glight := OmniLight3D.new()
		glight.position = Vector3(0, 0.34, 0.85)
		glight.light_color = Color("#ffd46b")
		glight.light_energy = 0.85 if shot_kind != "deal_6_time" else 0.25
		glight.omni_range = 5.8
		forearm.add_child(glight)

		# Pincer claw + rotary torque driver
		var claw := Node3D.new()
		claw.position = Vector3(0, 0.04, 1.88)
		forearm.add_child(claw)
		Models.cyl(claw, 0.16, 0.20, 0.32, chrome, Vector3.ZERO, Vector3(90, 0, 0), 12)
		for jaw in [-1.0, 1.0]:
			Models.box(claw, Vector3(0.09, 0.22, 0.44), dark_iron, Vector3(jaw * 0.20, 0.0, 0.24), Vector3(0, -jaw * 18.0, 0))

		_add_catenary_hose(boom, Vector3(0.24, 0.35, -0.1), Vector3(0.22, 2.15, 0.45), 0.48, 0.042, hose_mat)
		_add_catenary_hose(boom, Vector3(-0.24, 0.35, -0.1), Vector3(-0.22, 2.15, 0.45), 0.56, 0.036, hose_mat)

		gantries.append({"root": g_root, "boom": boom, "forearm": forearm, "claw": claw})

	# 5. Overhead Hydraulic Helmet Press Carriage (high resting clearance above Shot 1 doorway!)
	var helmet_press := Node3D.new()
	helmet_press.position = Vector3(0.0, 5.45 if shot_kind == "deal_1_chamber" else 4.35, 0.0)
	world_root.add_child(helmet_press)
	Models.cyl(helmet_press, 0.72, 0.84, 0.36, dark_iron, Vector3(0, 0.42, 0), Vector3.ZERO, 18)
	Models.ring(helmet_press, 0.56, 0.70, hazard, Vector3(0, 0.22, 0))
	for pr_i in 4:
		var pa := float(pr_i) * PI * 0.5 + PI * 0.25
		Models.cyl(helmet_press, 0.055, 0.055, 1.85, chrome, Vector3(cos(pa) * 0.52, 1.15, sin(pa) * 0.52), Vector3.ZERO, 8)

	# 6. Spark & Steam FX emitters for active mechanical assembly shots (Shots 3 & 4)
	if shot_kind in ["deal_3_torso", "deal_4_pauldrons"]:
		var spark_mat := StandardMaterial3D.new()
		spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		spark_mat.albedo_color = Color("#ffde7a")
		for s_i in 18:
			var sp := MeshInstance3D.new()
			var sb := SphereMesh.new()
			sb.radius = 0.028
			sb.height = 0.056
			sp.mesh = sb
			sp.material_override = spark_mat
			var side_s := -1.0 if (s_i % 2 == 0) else 1.0
			var origin := Vector3(side_s * 0.48, 1.92, 0.28)
			var vel := Vector3(side_s * (0.65 + float(s_i % 5) * 0.26), 0.95 + float(s_i % 3) * 0.35, 0.55 + float(s_i % 4) * 0.22)
			world_root.add_child(sp)
			fx_items.append({"kind": "spark", "node": sp, "origin": origin, "vel": vel, "age": float(s_i) * 0.06, "period": 0.58})

	return {
		"cell_doors": cell_doors,
		"ankle_clamps": ankle_clamps,
		"gantries": gantries,
		"helmet_press": helmet_press,
	}


static func _set_cell_doors(chamber: Dictionary, open_u: float) -> void:
	var doors: Array = chamber.get("cell_doors", [])
	if doors.size() == 2:
		(doors[0] as Node3D).position.x = lerpf(-0.84, -2.35, open_u)
		(doors[1] as Node3D).position.x = lerpf(0.84, 2.35, open_u)


static func _set_ankle_clamps(chamber: Dictionary, lock_u: float) -> void:
	var clamps: Array = chamber.get("ankle_clamps", [])
	for c_i in clamps.size():
		var ca := deg_to_rad(45.0 + float(c_i) * 90.0)
		var g: Node3D = clamps[c_i]
		var r := lerpf(1.92, 1.48, lock_u)
		g.position = Vector3(cos(ca) * r, lerpf(-0.56, 0.08, lock_u), sin(ca) * r)


static func _pose_gantries(gantries: Array, reach_u: float, t: float) -> void:
	for i in gantries.size():
		var g: Dictionary = gantries[i]
		var boom: Node3D = g.boom
		var forearm: Node3D = g.forearm
		var claw: Node3D = g.claw
		var hum := sin(t * 2.4 + float(i) * 1.3) * 1.4
		boom.rotation_degrees.x = lerpf(-14.0, 18.0, reach_u) + hum * 0.4
		forearm.rotation_degrees.x = lerpf(28.0, -8.0, reach_u) - hum * 0.5
		claw.rotation_degrees.z = t * 95.0 * reach_u


static func _build_rook_rig(
	world_root: Node3D,
	_fx_items: Array[Dictionary],
	show_needles: bool,
	show_cuirass: bool,
	show_pauldrons: bool,
	show_helmet: bool
) -> Dictionary:
	# Hero-scale (1.42x) articulated Convict 626 + CMC-style Mk-IV Power-Armor Assembly
	var root := Node3D.new()
	root.scale = Vector3.ONE * 1.42
	world_root.add_child(root)

	var skin := Models.mat("rook_skin", Color("#b4876c"), Color("#24120a"), 0.06, 0.04, 0.52)
	var skin_dark := Models.mat("rook_skin_shadow", Color("#7c533e"), Color.BLACK, 1.0, 0.04, 0.65)
	var beard := Models.mat("rook_stubble", Color("#322925"), Color.BLACK, 1.0, 0.02, 0.88)
	var pants := Models.mat("rook_prison_pants", Color("#705d38"), Color.BLACK, 1.0, 0.05, 0.86)
	var pants_rib := Models.mat("rook_prison_rib", Color("#524326"), Color.BLACK, 1.0, 0.08, 0.82)
	var boot_mat := Models.mat("rook_boots", Color("#1d2124"), Color.BLACK, 1.0, 0.28, 0.52)
	var suit_navy := Models.mat("cmc_suit_navy", Color("#2c4a6b"), Color("#0a1624"), 0.18, 0.34, 0.32)
	var suit_gun := Models.mat("cmc_suit_gunmetal", Color("#465564"), Color("#0d131a"), 0.12, 0.38, 0.28)
	var suit_chrome := Models.mat("cmc_suit_chrome", Color("#d2dfe8"), Color("#1e2830"), 0.15, 0.52, 0.18)
	var visor_gold_rim := Models.mat("cmc_visor_rim", Color("#ebb844"), Color("#78520e"), 0.35, 0.48, 0.22)
	var visor_glass := Models.mat("cmc_visor_glass", Color("#4a2d10"), Color("#ff9e2c"), 0.65, 0.55, 0.12)
	var hose_mat := Models.mat("cmc_hose", Color("#181e22"), Color.BLACK, 1.0, 0.25, 0.52)
	var port_glow := Models.mat("cmc_port_glow", Color("#52f2ff"), Color("#1cb8e8"), 1.8, 0.0, 0.2)

	# 1. Pelvis & Ribbed Tan Prison Trousers (clean belt transition matching hqdefault.jpg!)
	Models.sph(root, 0.235, pants, Vector3(0.0, 0.86, 0.0), Vector3(1.16, 0.72, 0.86), 14)
	Models.cyl(root, 0.228, 0.236, 0.08, pants_rib, Vector3(0.0, 0.95, 0.0), Vector3.ZERO, 16)
	Models.box(root, Vector3(0.11, 0.075, 0.04), suit_chrome, Vector3(0.0, 0.95, 0.225))

	var greaves: Array[Node3D] = []
	var leg_nodes: Array[Node3D] = []
	for side_i in 2:
		var sx := -1.0 if side_i == 0 else 1.0
		var leg := Node3D.new()
		leg.position = Vector3(sx * 0.16, 0.84, 0.0)
		root.add_child(leg)
		leg_nodes.append(leg)

		# Thigh & calf in olive-tan prison trousers + horizontal quilted ribs
		Models.cyl(leg, 0.125, 0.108, 0.44, pants, Vector3(0, -0.22, 0), Vector3.ZERO, 12)
		for r_i in 4:
			Models.cyl(leg, 0.128, 0.128, 0.024, pants_rib, Vector3(0, -0.07 - float(r_i) * 0.075, 0), Vector3.ZERO, 12)
		Models.cyl(leg, 0.105, 0.092, 0.40, pants, Vector3(0, -0.60, 0), Vector3.ZERO, 12)
		Models.box(leg, Vector3(0.20, 0.15, 0.31), boot_mat, Vector3(0, -0.78, 0.05))

		# Power-Armor Leg Greave & Mag-Boot Shell
		var greave := Node3D.new()
		greave.visible = show_pauldrons or show_helmet
		leg.add_child(greave)
		Models.cyl(greave, 0.165, 0.150, 0.42, suit_navy, Vector3(0, -0.22, 0), Vector3.ZERO, 14)
		Models.cyl(greave, 0.175, 0.195, 0.44, suit_navy, Vector3(0, -0.60, 0.01), Vector3.ZERO, 14)
		Models.box(greave, Vector3(0.24, 0.16, 0.12), suit_gun, Vector3(0, -0.42, 0.14))
		Models.box(greave, Vector3(0.28, 0.19, 0.39), suit_gun, Vector3(0, -0.77, 0.06))
		greaves.append(greave)

	# 2. Muscular Bare Convict Torso + Bionic Neural Socket Ports (matches hqdefault.jpg & 2.jpg!)
	var torso := Node3D.new()
	torso.position = Vector3(0.0, 0.96, 0.0)
	root.add_child(torso)

	# Waist, broad V-taper lats, sculpted left/right pectorals, traps, & scarred skin details
	Models.cyl(torso, 0.26, 0.225, 0.34, skin, Vector3(0, 0.16, 0), Vector3.ZERO, 16)
	Models.sph(torso, 0.28, skin, Vector3(0, 0.38, 0.0), Vector3(1.24, 0.92, 0.82), 16)
	for sx in [-1.0, 1.0]:
		# Sculpted pectoral muscle mounds + clavicle ridge + traps
		Models.sph(torso, 0.155, skin, Vector3(sx * 0.125, 0.41, 0.105), Vector3(1.12, 0.82, 0.72), 14)
		Models.sph(torso, 0.135, skin, Vector3(sx * 0.14, 0.53, -0.02), Vector3(1.18, 0.65, 0.85), 12)
		# Bionic neural socket port on upper chest & dorsal shoulder
		Models.cyl(torso, 0.036, 0.042, 0.03, suit_chrome, Vector3(sx * 0.17, 0.46, 0.175), Vector3(76, 0, -sx * 18.0), 12)
		Models.sph(torso, 0.018, port_glow, Vector3(sx * 0.17, 0.46, 0.188))
		Models.cyl(torso, 0.038, 0.044, 0.03, suit_chrome, Vector3(sx * 0.16, 0.45, -0.185), Vector3(-78, 0, 0), 12)
	# Abdominal muscle definition
	for row in 2:
		for sx in [-1.0, 1.0]:
			Models.sph(torso, 0.068, skin, Vector3(sx * 0.062, 0.22 - float(row) * 0.085, 0.165), Vector3(1.05, 0.68, 0.52), 10)

	# 3. Muscular Arms + Bionic Deltoid Ports + Power-Armor Pauldrons & Gauntlets
	var arm_nodes: Array[Node3D] = []
	var pauldron_nodes: Array[Node3D] = []
	var gauntlet_nodes: Array[Node3D] = []
	for side_i in 2:
		var sx := -1.0 if side_i == 0 else 1.0
		var arm := Node3D.new()
		arm.position = Vector3(sx * 0.34, 0.49, 0.0)
		torso.add_child(arm)
		arm_nodes.append(arm)

		# Sculpted deltoid, bicep, forearm, and clenched fist
		Models.sph(arm, 0.135, skin, Vector3(sx * 0.03, 0.0, 0.0), Vector3(1.05, 1.08, 0.98), 14)
		Models.cyl(arm, 0.038, 0.044, 0.032, suit_chrome, Vector3(sx * 0.135, 0.02, 0.02), Vector3(0, 0, -sx * 82.0), 12)
		Models.sph(arm, 0.018, port_glow, Vector3(sx * 0.148, 0.02, 0.02))
		Models.sph(arm, 0.108, skin, Vector3(sx * 0.04, -0.19, 0.01), Vector3(0.95, 1.45, 0.95), 12)
		Models.cyl(arm, 0.096, 0.078, 0.28, skin, Vector3(sx * 0.05, -0.40, 0.04), Vector3(-12, 0, 0), 12)
		Models.sph(arm, 0.082, skin_dark, Vector3(sx * 0.05, -0.55, 0.08), Vector3(1.0, 0.95, 1.15), 10)

		# Iconic Domed CMC Terran/Meridian Shoulder Pauldron
		var pauldron := Node3D.new()
		pauldron.visible = show_pauldrons or show_helmet
		arm.add_child(pauldron)
		Models.sph(pauldron, 0.285, suit_navy, Vector3(sx * 0.08, 0.07, 0.0), Vector3(1.12, 1.05, 1.16), 18)
		Models.ring(pauldron, 0.24, 0.295, suit_chrome, Vector3(sx * 0.08, -0.04, 0.0), Vector3(0, 0, -sx * 22.0))
		Models.box(pauldron, Vector3(0.14, 0.18, 0.34), suit_gun, Vector3(sx * 0.26, 0.08, 0.0))
		pauldron_nodes.append(pauldron)

		# Heavy Articulated Power-Gauntlet
		var gauntlet := Node3D.new()
		gauntlet.visible = show_pauldrons or show_helmet
		arm.add_child(gauntlet)
		Models.cyl(gauntlet, 0.148, 0.132, 0.32, suit_navy, Vector3(sx * 0.05, -0.39, 0.04), Vector3(-12, 0, 0), 14)
		Models.box(gauntlet, Vector3(0.21, 0.20, 0.25), suit_gun, Vector3(sx * 0.05, -0.55, 0.09))
		Models.cyl(gauntlet, 0.045, 0.045, 0.24, suit_chrome, Vector3(sx * 0.16, -0.38, 0.02), Vector3(-12, 0, 0), 8)
		gauntlet_nodes.append(gauntlet)

	# 4. Bionic Pneumatic Neural Injector Arms (Shot 3!)
	var needle_l := Node3D.new()
	var needle_r := Node3D.new()
	needle_l.visible = show_needles
	needle_r.visible = show_needles
	root.add_child(needle_l)
	root.add_child(needle_r)
	for n_idx in 2:
		var sx := -1.0 if n_idx == 0 else 1.0
		var nd := needle_l if n_idx == 0 else needle_r
		nd.position = Vector3(sx * 0.85, 1.48, 0.08)
		Models.cyl(nd, 0.055, 0.065, 0.46, suit_gun, Vector3(sx * 0.24, 0.0, 0.0), Vector3(0, 0, 90), 10)
		Models.cyl(nd, 0.016, 0.028, 0.26, suit_chrome, Vector3(-sx * 0.06, 0.0, 0.0), Vector3(0, 0, 90), 10)
		Models.cyl(nd, 0.026, 0.026, 0.16, port_glow, Vector3(sx * 0.22, 0.07, 0.0), Vector3(0, 0, 90), 8)
		_add_catenary_hose(nd, Vector3(sx * 0.42, -0.02, 0.0), Vector3(sx * 0.95, -0.55, -0.25), 0.28, 0.026, hose_mat)

	# 5. Front Chest Cuirass & Rear Dorsal Reactor Shell (matches hqdefault.jpg chrome clamps + hoses!)
	var chest_shell := Node3D.new()
	chest_shell.visible = show_cuirass
	torso.add_child(chest_shell)
	# Heavy contoured blue-steel breastplate + beveled sternum armor + glowing status core
	Models.box(chest_shell, Vector3(0.66, 0.42, 0.26), suit_navy, Vector3(0.0, 0.33, 0.14))
	Models.box(chest_shell, Vector3(0.46, 0.28, 0.09), suit_gun, Vector3(0.0, 0.34, 0.27))
	Models.box(chest_shell, Vector3(0.18, 0.045, 0.11), port_glow, Vector3(0.0, 0.41, 0.28))
	# Chrome hydraulic chest-latch struts & dangling umbilical hoses (exact hqdefault.jpg detail!)
	for sx in [-1.0, 1.0]:
		Models.box(chest_shell, Vector3(0.10, 0.38, 0.09), suit_chrome, Vector3(sx * 0.23, 0.33, 0.27), Vector3(0, 0, sx * 14.0))
		Models.cyl(chest_shell, 0.028, 0.028, 0.36, suit_chrome, Vector3(sx * 0.33, 0.28, 0.18), Vector3(12, 0, -sx * 16.0), 10)
		_add_catenary_hose(chest_shell, Vector3(sx * 0.26, 0.14, 0.27), Vector3(sx * 0.38, -0.18, 0.12), 0.18, 0.022, hose_mat)
		_add_catenary_hose(chest_shell, Vector3(sx * 0.18, 0.12, 0.28), Vector3(sx * 0.22, -0.22, 0.18), 0.22, 0.018, hose_mat)
		# Curved high armored collar cheeks framing LEFT & RIGHT of Rook's face in 3.jpg (open in front!)
		Models.box(chest_shell, Vector3(0.13, 0.30, 0.38), suit_navy, Vector3(sx * 0.275, 0.64, -0.01), Vector3(0, sx * 16.0, -sx * 10.0))
		Models.box(chest_shell, Vector3(0.05, 0.26, 0.34), suit_gun, Vector3(sx * 0.225, 0.64, 0.02), Vector3(0, sx * 16.0, -sx * 10.0))
	# Lower front chin-guard gorget lip (sits at y=0.49 BELOW chin & cigar so face is 100% clear in 3.jpg!)
	Models.cyl(chest_shell, 0.27, 0.32, 0.11, suit_gun, Vector3(0.0, 0.48, 0.02), Vector3.ZERO, 20)
	Models.ring(chest_shell, 0.235, 0.29, suit_chrome, Vector3(0.0, 0.535, 0.02))

	var back_shell := Node3D.new()
	back_shell.visible = show_cuirass
	torso.add_child(back_shell)
	Models.box(back_shell, Vector3(0.68, 0.52, 0.30), suit_navy, Vector3(0.0, 0.38, -0.19))
	for sx in [-1.0, 1.0]:
		Models.cyl(back_shell, 0.12, 0.14, 0.48, suit_gun, Vector3(sx * 0.20, 0.46, -0.32), Vector3(-10, 0, 0), 12)
		Models.sph(back_shell, 0.065, port_glow, Vector3(sx * 0.20, 0.68, -0.36))

	# 6. Chiseled Hero Head, Scarred Face & Lit Cigar (built for extreme macro close-up in 3.jpg!)
	var head := Node3D.new()
	head.position = Vector3(0.0, 0.69, 0.02)
	torso.add_child(head)

	Models.cyl(head, 0.102, 0.118, 0.16, skin_dark, Vector3(0, -0.09, -0.01), Vector3.ZERO, 14)
	Models.sph(head, 0.168, skin, Vector3(0, 0.035, 0.0), Vector3(0.90, 1.06, 1.02), 20)
	# Cropped dark buzzcut cap (set slightly back so forehead & brow catch top light cleanly)
	Models.sph(head, 0.170, beard, Vector3(0, 0.068, -0.028), Vector3(0.89, 0.92, 0.96), 18)
	# Chiseled angular jaw, cheekbones, & dark 5-o'clock stubble
	Models.box(head, Vector3(0.22, 0.12, 0.18), skin, Vector3(0, -0.045, 0.048))
	Models.box(head, Vector3(0.215, 0.088, 0.175), beard, Vector3(0, -0.072, 0.056))
	Models.box(head, Vector3(0.105, 0.048, 0.065), skin, Vector3(0, -0.102, 0.132))
	# Deep shadowed eye-socket recess + heavy furrowed brow ridge (exact moody 3.jpg shadow!)
	Models.box(head, Vector3(0.20, 0.038, 0.045), skin_dark, Vector3(0.0, 0.024, 0.138))
	Models.box(head, Vector3(0.215, 0.036, 0.075), skin, Vector3(0.0, 0.052, 0.142), Vector3(10, 0, 0))
	for sx in [-1.0, 1.0]:
		Models.box(head, Vector3(0.085, 0.020, 0.035), beard, Vector3(sx * 0.054, 0.048, 0.174), Vector3(0, 0, -sx * 10.0))
		Models.box(head, Vector3(0.068, 0.058, 0.065), skin, Vector3(sx * 0.082, -0.012, 0.128), Vector3(0, sx * 14.0, 0))
		# Narrow squinting intense eyes (NOT round spheres!) + sharp catchlight
		Models.box(head, Vector3(0.036, 0.011, 0.012), Models.mat("eye_sclera", Color("#cfd8e0")), Vector3(sx * 0.052, 0.022, 0.156))
		Models.box(head, Vector3(0.014, 0.011, 0.014), Models.mat("eye_iris", Color("#182228")), Vector3(sx * 0.050, 0.022, 0.158))
		Models.box(head, Vector3(0.005, 0.004, 0.015), Models.mat("eye_spec", Color.WHITE, Color.WHITE, 1.4), Vector3(sx * 0.047, 0.024, 0.160))

	# Chiseled nose bridge, tip, scar, and grimacing mouth
	Models.box(head, Vector3(0.036, 0.068, 0.058), skin, Vector3(0.0, 0.004, 0.166), Vector3(-16, 0, 0))
	Models.box(head, Vector3(0.046, 0.028, 0.042), skin, Vector3(0.0, -0.024, 0.182))
	Models.box(head, Vector3(0.008, 0.075, 0.012), Models.mat("rook_scar", Color("#82483b")), Vector3(0.076, 0.002, 0.156), Vector3(0, 22, 14))
	Models.box(head, Vector3(0.084, 0.015, 0.028), Models.mat("rook_lip", Color("#6e443a")), Vector3(0.0, -0.062, 0.158))
	Models.box(head, Vector3(0.078, 0.016, 0.028), Models.mat("rook_lip2", Color("#7c5045")), Vector3(0.0, -0.077, 0.154))

	# Signature Clenched Cigar + Gray Ash + Glowing Orange Ember + Rising Smoke! (exact 3.jpg!)
	var cigar_root := Node3D.new()
	cigar_root.position = Vector3(-0.038, -0.070, 0.164)
	cigar_root.rotation_degrees = Vector3(10.0, -20.0, -6.0)
	head.add_child(cigar_root)
	var cigar_leaf := Models.mat("cigar_tobacco", Color("#4d301c"), Color.BLACK, 1.0, 0.05, 0.85)
	var cigar_ash := Models.mat("cigar_ash", Color("#94989c"), Color.BLACK, 1.0, 0.0, 0.95)
	var ember_mat := StandardMaterial3D.new()
	ember_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ember_mat.albedo_color = Color("#ff6818")
	Models.cyl(cigar_root, 0.013, 0.014, 0.105, cigar_leaf, Vector3(0, 0, 0.052), Vector3(90, 0, 0), 10)
	Models.cyl(cigar_root, 0.0125, 0.013, 0.016, cigar_ash, Vector3(0, 0, 0.110), Vector3(90, 0, 0), 10)
	Models.sph(cigar_root, 0.013, ember_mat, Vector3(0, 0, 0.120), Vector3(1.0, 1.0, 0.65), 10)

	var ember_light := OmniLight3D.new()
	ember_light.position = Vector3(0, 0.01, 0.135)
	ember_light.light_color = Color("#ff6b1a")
	ember_light.light_energy = 0.65
	ember_light.omni_range = 0.75
	cigar_root.add_child(ember_light)

	var smoke_puffs: Array[MeshInstance3D] = []
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.albedo_color = Color(0.76, 0.82, 0.86, 0.20)
	for sm_i in 3:
		var sm := MeshInstance3D.new()
		var sp_m := SphereMesh.new()
		sp_m.radius = 0.018
		sp_m.height = 0.036
		sm.mesh = sp_m
		sm.material_override = smoke_mat.duplicate()
		head.add_child(sm)
		smoke_puffs.append(sm)

	# 7. OPEN-FRONT Domed Combat Helmet + Hinged Gold-Rimmed Visor (100% open front viewport until visor slams!)
	var helmet_dome := Node3D.new()
	helmet_dome.visible = show_helmet
	head.add_child(helmet_dome)

	# Top crown dome, rear occiput shell, & side armored temple/cheek plates — leaving +Z face 100% open!
	Models.sph(helmet_dome, 0.235, suit_navy, Vector3(0, 0.135, -0.025), Vector3(1.08, 0.62, 1.05), 20)
	Models.box(helmet_dome, Vector3(0.46, 0.34, 0.18), suit_navy, Vector3(0, 0.01, -0.15))
	for sx in [-1.0, 1.0]:
		Models.box(helmet_dome, Vector3(0.085, 0.30, 0.28), suit_navy, Vector3(sx * 0.215, -0.01, 0.03), Vector3(0, sx * 12.0, 0))
		Models.cyl(helmet_dome, 0.058, 0.058, 0.045, suit_chrome, Vector3(sx * 0.258, 0.02, 0.02), Vector3(0, 0, 90), 12)
	# Lower chin breather bar BELOW Rook's chin & cigar (y = -0.155)
	Models.box(helmet_dome, Vector3(0.34, 0.068, 0.12), suit_gun, Vector3(0.0, -0.158, 0.135), Vector3(-12, 0, 0))

	# Warm interior helmet brow light illuminating Rook's nose, brow, & cigar inside the helmet cavity!
	var brow_lamp := OmniLight3D.new()
	brow_lamp.position = Vector3(0.0, 0.115, 0.235)
	brow_lamp.light_color = Color("#ffd28a")
	brow_lamp.light_energy = 0.34
	brow_lamp.omni_range = 0.58
	helmet_dome.add_child(brow_lamp)

	# Hinged Curved Front Gold-Rimmed Armored Visor (ONLY covers +Z arc, so at -52 deg it sits high above Rook's brow!)
	var visor_pivot := Node3D.new()
	visor_pivot.position = Vector3(0.0, 0.012, 0.02)
	visor_pivot.rotation_degrees.x = -54.0
	helmet_dome.add_child(visor_pivot)

	for seg_i in range(-2, 3):
		var ang_deg := float(seg_i) * 20.0
		var ang_rad := deg_to_rad(ang_deg)
		var vx := sin(ang_rad) * 0.252
		var vz := cos(ang_rad) * 0.252
		Models.box(visor_pivot, Vector3(0.106, 0.215, 0.022), visor_glass, Vector3(vx, -0.012, vz), Vector3(0, ang_deg, 0))
		Models.box(visor_pivot, Vector3(0.110, 0.028, 0.032), visor_gold_rim, Vector3(vx, 0.098, vz), Vector3(0, ang_deg, 0))
		Models.box(visor_pivot, Vector3(0.110, 0.028, 0.032), visor_gold_rim, Vector3(vx, -0.122, vz), Vector3(0, ang_deg, 0))

	var hud_glow := MeshInstance3D.new()
	var hq := BoxMesh.new()
	hq.size = Vector3(0.24, 0.036, 0.018)
	hud_glow.mesh = hq
	hud_glow.position = Vector3(0.0, 0.010, 0.268)
	var hmat := StandardMaterial3D.new()
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hmat.albedo_color = Color(1.0, 0.72, 0.26, 0.0)
	hud_glow.material_override = hmat
	hud_glow.visible = false
	visor_pivot.add_child(hud_glow)

	# 8. Heavy Twin-Barrel Gauss/Breacher Assault Cannon (shown in Shot 7 rollout!)
	var heavy_rifle := Node3D.new()
	heavy_rifle.position = Vector3(0.04, 1.18, 0.42)
	heavy_rifle.rotation_degrees = Vector3(6.0, -28.0, 0.0)
	heavy_rifle.visible = false
	root.add_child(heavy_rifle)
	Models.box(heavy_rifle, Vector3(0.16, 0.22, 0.92), suit_gun, Vector3(0, 0, 0.12))
	Models.cyl(heavy_rifle, 0.035, 0.035, 0.72, suit_chrome, Vector3(-0.035, 0.04, 0.62), Vector3(90, 0, 0), 10)
	Models.cyl(heavy_rifle, 0.035, 0.035, 0.72, suit_chrome, Vector3(0.035, 0.04, 0.62), Vector3(90, 0, 0), 10)

	return {
		"root": root,
		"torso": torso,
		"head": head,
		"leg_l": leg_nodes[0],
		"leg_r": leg_nodes[1],
		"arm_l": arm_nodes[0],
		"arm_r": arm_nodes[1],
		"greaves": greaves,
		"pauldron_l": pauldron_nodes[0],
		"pauldron_r": pauldron_nodes[1],
		"gauntlet_l": gauntlet_nodes[0],
		"gauntlet_r": gauntlet_nodes[1],
		"needle_l": needle_l,
		"needle_r": needle_r,
		"chest_shell": chest_shell,
		"back_shell": back_shell,
		"helmet_dome": helmet_dome,
		"visor_pivot": visor_pivot,
		"visor_hud_glow": hud_glow,
		"cigar_root": cigar_root,
		"ember_light": ember_light,
		"ember_mat": ember_mat,
		"smoke_puffs": smoke_puffs,
		"heavy_rifle": heavy_rifle,
	}


static func _add_vesper_exit_backdrop(world_root: Node3D, actors: Array[Dictionary]) -> void:
	# Pilot Sable's Rampart Dropship hovering just beyond the open crucible blast portal!
	if RTSData.units.has("rampart_transport"):
		var ship: Node3D = Models.build("rampart_transport", 1)
		if ship:
			ship.position = Vector3(0.0, 2.85, -13.5)
			ship.rotation = Vector3(0.08, 0.28, -0.05)
			ship.scale = Vector3.ONE * 1.32
			world_root.add_child(ship)
			actors.append({"node": ship, "vel": Vector3(0.18, -0.12, 0.55), "hover": true, "seed": 0.4, "fire_at": null})
	for side in [-1.0, 1.0]:
		if RTSData.units.has("rifleman"):
			var guard: Node3D = Models.build("rifleman", 1)
			if guard:
				guard.position = Vector3(side * 1.95, 0.08, -3.6)
				guard.rotation.y = -PI * 0.5
				guard.scale = Vector3.ONE * 1.18
				world_root.add_child(guard)
				actors.append({"node": guard, "vel": Vector3(0.0, 0.0, 0.45), "stride": true, "seed": side + 1.5, "fire_at": null})


# =============================================================================
# CUTSCENE #2: VESPER OUTPOST SALOON — WHISKEY & SHOOTING THE TV ("PUBLIC ENEMY")
# =============================================================================

static func _stage_saloon_shot(
	shot_kind: String,
	state: Dictionary,
	world_root: Node3D,
	env: Environment,
	key_light: DirectionalLight3D,
	rim_light: DirectionalLight3D,
	fx_items: Array[Dictionary]
) -> Dictionary:
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#180f0a")
	env.fog_enabled = true
	env.fog_light_color = Color("#342014")
	env.fog_density = 0.022
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#b88c68")
	env.ambient_light_energy = 0.54
	env.glow_enabled = true
	env.glow_intensity = 0.62

	if key_light:
		key_light.rotation_degrees = Vector3(-34.0, 44.0, 0.0)
		key_light.light_color = Color("#ffbe72")
		key_light.light_energy = 1.28
	if rim_light:
		rim_light.rotation_degrees = Vector3(-18.0, -142.0, 0.0)
		rim_light.light_color = Color("#4ad8ff") if shot_kind == "saloon_4_badge" else Color("#ff5c38")
		rim_light.light_energy = 0.72

	var saloon := _build_saloon_set(world_root, shot_kind, fx_items)
	state.rig = saloon

	match shot_kind:
		"saloon_1_whiskey":
			# Bar-top macro slider gliding past Marshal Star badge, framed photo, & Vesper Rye bottle
			# as Captain Vale pours & raises a glass of amber whiskey in dusty frontier sunlight
			state.cam_from = Vector3(-1.35, 1.78, 1.25)
			state.cam_mid = Vector3(-0.45, 1.82, 1.18)
			state.cam_to = Vector3(0.42, 1.86, 1.12)
			state.cam_look = Vector3(0.05, 1.66, -1.15)
			state.cam_look_to = Vector3(0.22, 1.78, -1.32)
			state.fov_from = 33.0
			state.fov_to = 29.0
			state.roll_from = -1.0
			state.roll_to = 0.5

		"saloon_2_broadcast":
			# Over-the-shoulder push-in past Vale's whiskey glass toward the glowing FRN Flatscreen TV
			# broadcasting Directorate "PUBLIC ENEMY: CAPTAIN VALE" propaganda
			state.cam_from = Vector3(-0.88, 1.78, 0.95)
			state.cam_mid = Vector3(-0.45, 2.02, 0.45)
			state.cam_to = Vector3(0.12, 2.38, -0.35)
			state.cam_look = Vector3(1.15, 2.85, -4.45)
			state.cam_look_to = Vector3(1.55, 3.45, -4.85)
			state.fov_from = 36.0
			state.fov_to = 29.0

		"saloon_3_shot_tv":
			# Heroic 3/4 saloon angle: Vale slams his glass down, whips out his frontier revolver,
			# and SHOOTS the FRN TV screen into a smoking spark-spitting crater as Sable rushes in!
			state.cam_from = Vector3(-2.45, 1.52, 1.55)
			state.cam_mid = Vector3(-2.10, 1.64, 1.38)
			state.cam_to = Vector3(-1.65, 1.78, 1.22)
			state.cam_look = Vector3(0.75, 2.15, -2.35)
			state.cam_look_to = Vector3(1.05, 2.55, -2.95)
			state.fov_from = 39.0
			state.fov_to = 35.0
			state.roll_from = -2.2
			state.roll_to = 1.2

		"saloon_4_badge":
			# Vale sweeps his gold Marshal Star badge off the oak counter, racks his rifle, and steps
			# to the glowing cyan Vesper Gate Mission Console to set up Mission 01!
			state.cam_from = Vector3(1.85, 1.88, 2.25)
			state.cam_mid = Vector3(0.55, 1.98, 2.45)
			state.cam_to = Vector3(-0.75, 2.08, 2.40)
			state.cam_look = Vector3(0.05, 1.72, -1.15)
			state.cam_look_to = Vector3(-0.65, 1.75, -0.65)
			state.fov_from = 38.0
			state.fov_to = 35.0

	return state


static func _build_saloon_set(world_root: Node3D, shot_kind: String, fx_items: Array[Dictionary]) -> Dictionary:
	var oak_dark := Models.mat("sal_oak", Color("#3c2416"), Color.BLACK, 1.0, 0.14, 0.72)
	var oak_top := Models.mat("sal_oak_top", Color("#563520"), Color.BLACK, 1.0, 0.22, 0.44)
	var rust_wall := Models.mat("sal_wall", Color("#2d241f"), Color.BLACK, 1.0, 0.35, 0.74)
	var brass := Models.mat("sal_brass", Color("#d8ac48"), Color("#6e4c10"), 0.25, 0.85, 0.24)
	var glass_amber := Models.mat("sal_whiskey", Color("#d97e1a"), Color("#ff9c24"), 0.95, 0.25, 0.15, 0.88)
	var bottle_glass := Models.mat("sal_bottle", Color("#6e441c"), Color("#b86b18"), 0.45, 0.55, 0.12, 0.82)
	var neon_red := Models.mat("sal_neon_red", Color("#ff4636"), Color("#e82214"), 2.0, 0.0, 0.2)
	var neon_amber := Models.mat("sal_neon_amb", Color("#ffbe46"), Color("#e89218"), 1.8, 0.0, 0.2)
	var neon_cyan := Models.mat("sal_neon_cyn", Color("#4af2ff"), Color("#1cb8e8"), 1.9, 0.0, 0.2)

	# Floor, Saloon Walls, & Desert Sunlight Window Slats
	Models.box(world_root, Vector3(24.0, 0.2, 20.0), Models.mat("sal_floor", Color("#342419"), Color.BLACK, 1.0, 0.1, 0.82), Vector3(0, -0.1, -1.0))
	Models.box(world_root, Vector3(20.0, 6.8, 0.5), rust_wall, Vector3(0.0, 3.4, -5.35))
	Models.box(world_root, Vector3(0.5, 6.8, 16.0), rust_wall, Vector3(-8.4, 3.4, -1.0))
	Models.box(world_root, Vector3(0.5, 6.8, 16.0), rust_wall, Vector3(8.4, 3.4, -1.0))
	for s_i in 5:
		Models.box(world_root, Vector3(0.12, 0.20, 3.0), neon_amber, Vector3(-8.08, 2.2 + float(s_i) * 0.40, -1.4))
	var sun_spill := OmniLight3D.new()
	sun_spill.position = Vector3(-4.8, 2.9, -0.8)
	sun_spill.light_color = Color("#ffb25c")
	sun_spill.light_energy = 1.45
	sun_spill.omni_range = 10.5
	world_root.add_child(sun_spill)

	# Classic Glowing Jukebox (Back-Left) + Neon-Wrapped Gnarl Skull Trophy + Wanted Posters
	Models.box(world_root, Vector3(1.35, 2.45, 0.88), oak_dark, Vector3(-5.2, 1.22, -4.1), Vector3(0, 22, 0))
	Models.cyl(world_root, 0.64, 0.64, 0.86, neon_amber, Vector3(-5.2, 2.45, -4.1), Vector3(90, 22, 0), 18)
	Models.box(world_root, Vector3(0.88, 0.98, 0.92), neon_cyan, Vector3(-5.2, 1.38, -4.1), Vector3(0, 22, 0))

	Models.box(world_root, Vector3(1.9, 1.45, 0.16), oak_dark, Vector3(-2.6, 3.65, -5.02))
	Models.ring(world_root, 0.66, 0.76, neon_red, Vector3(-2.6, 3.65, -4.90), Vector3(90, 0, 0))
	if RTSData.units.has("skitterling"):
		var sk: Node3D = Models.build("skitterling", 2)
		if sk:
			sk.position = Vector3(-2.6, 3.35, -4.58)
			sk.rotation = Vector3(0.24, -PI * 0.5, 0.0)
			sk.scale = Vector3.ONE * 0.82
			world_root.add_child(sk)
	# Wanted Posters Board (Vale & Rook silhouettes!)
	Models.box(world_root, Vector3(1.55, 1.15, 0.10), oak_dark, Vector3(-0.45, 3.25, -5.05))
	Models.box(world_root, Vector3(0.46, 0.62, 0.12), Models.mat("sal_post1", Color("#d8c6a4")), Vector3(-0.80, 3.28, -5.01))
	Models.box(world_root, Vector3(0.46, 0.62, 0.12), Models.mat("sal_post2", Color("#cbb692")), Vector3(-0.12, 3.22, -5.01))

	# Wall-Mounted FRN Flatscreen TV (live Directorate broadcast -> shattered bullet crater!)
	var tv_root := Node3D.new()
	tv_root.position = Vector3(1.55, 3.45, -4.85)
	tv_root.rotation_degrees = Vector3(11.0, -12.0, 0.0)
	world_root.add_child(tv_root)
	Models.box(tv_root, Vector3(2.85, 1.68, 0.20), Models.mat("tv_bezel", Color("#1b2024"), Color.BLACK, 1.0, 0.65, 0.35))

	var tv_live := Node3D.new()
	tv_root.add_child(tv_live)
	Models.box(tv_live, Vector3(2.58, 1.42, 0.22), Models.mat("tv_scr_blue", Color("#102536"), Color("#194564"), 0.85))
	Models.box(tv_live, Vector3(2.58, 0.26, 0.24), neon_red, Vector3(0, -0.52, 0.0))
	Models.box(tv_live, Vector3(2.58, 0.14, 0.24), neon_red, Vector3(0, 0.62, 0.0))
	# News anchor silhouette on left + Vesper Relay jammer graphic on right!
	Models.sph(tv_live, 0.15, Models.mat("tv_anchor_hd", Color("#cfa68c"), Color("#6c4e3c"), 0.35), Vector3(-0.62, 0.14, 0.115), Vector3(0.9, 1.1, 0.3))
	Models.box(tv_live, Vector3(0.52, 0.36, 0.02), Models.mat("tv_anchor_suit", Color("#2a3c4e"), Color("#162432"), 0.3), Vector3(-0.62, -0.18, 0.115))
	Models.box(tv_live, Vector3(0.88, 0.72, 0.02), Models.mat("tv_inset", Color("#0b1824")), Vector3(0.52, 0.08, 0.115))
	Models.cyl(tv_live, 0.03, 0.08, 0.44, neon_red, Vector3(0.52, 0.04, 0.125), Vector3.ZERO, 8)
	Models.ring(tv_live, 0.18, 0.23, neon_red, Vector3(0.52, 0.20, 0.125), Vector3(90, 0, 0))
	Models.ring(tv_live, 0.30, 0.34, neon_cyan, Vector3(0.52, 0.20, 0.125), Vector3(90, 0, 0))

	var tv_dead := Node3D.new()
	tv_dead.visible = (shot_kind == "saloon_4_badge")
	tv_root.add_child(tv_dead)
	Models.box(tv_dead, Vector3(2.58, 1.42, 0.22), Models.mat("tv_scr_dead", Color("#0a0d10"), Color.BLACK, 1.0, 0.8, 0.25))
	Models.cyl(tv_dead, 0.14, 0.18, 0.25, Models.mat("tv_hole", Color("#030405")), Vector3(0.08, 0.06, 0.01), Vector3(90, 0, 0), 12)
	for cr_i in 6:
		var ang := float(cr_i) * 32.0 - 75.0
		Models.box(tv_dead, Vector3(0.95, 0.018, 0.25), neon_cyan, Vector3(0.08, 0.06, 0.01), Vector3(0, 0, ang))

	var tv_light := OmniLight3D.new()
	tv_light.position = Vector3(1.45, 3.25, -4.1)
	tv_light.light_color = Color("#ff4c3b") if not tv_dead.visible else Color("#4ad8ff")
	tv_light.light_energy = 1.35 if not tv_dead.visible else 0.35
	tv_light.omni_range = 6.2
	world_root.add_child(tv_light)

	var tv_sparks: Array[MeshInstance3D] = []
	var sp_mat := StandardMaterial3D.new()
	sp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sp_mat.albedo_color = Color("#ffe27a")
	for s_i in 16:
		var sp := MeshInstance3D.new()
		var sb := SphereMesh.new()
		sb.radius = 0.032
		sb.height = 0.064
		sp.mesh = sb
		sp.material_override = sp_mat
		sp.visible = (shot_kind == "saloon_4_badge")
		var side_s := -1.0 if (s_i % 2 == 0) else 1.0
		var origin := Vector3(1.58, 3.48, -4.65)
		var vel := Vector3(side_s * (0.45 + float(s_i % 5) * 0.25), 0.65 + float(s_i % 3) * 0.32, 0.75 + float(s_i % 4) * 0.25)
		world_root.add_child(sp)
		tv_sparks.append(sp)
		fx_items.append({"kind": "spark", "node": sp, "origin": origin, "vel": vel, "age": float(s_i) * 0.07, "period": 0.62})

	# Worn Oak Saloon Bar Counter + Whiskey Bottle + Framed Photo + Gold Marshal Star Badge!
	Models.box(world_root, Vector3(6.4, 1.16, 0.96), oak_dark, Vector3(0.4, 0.58, -1.15))
	Models.box(world_root, Vector3(6.7, 0.10, 1.18), oak_top, Vector3(0.4, 1.21, -1.15))
	Models.cyl(world_root, 0.035, 0.035, 6.4, brass, Vector3(0.4, 0.22, -0.56), Vector3(0, 0, 90), 10)
	# Backbar bottle shelf
	Models.box(world_root, Vector3(4.8, 0.10, 0.38), oak_dark, Vector3(1.2, 1.75, -4.85))
	for b_i in 8:
		Models.cyl(world_root, 0.065, 0.08, 0.38, glass_amber if b_i % 2 == 0 else neon_cyan, Vector3(-0.8 + float(b_i) * 0.56, 1.98, -4.85), Vector3.ZERO, 10)

	# Foreground Hero Props on the Oak Counter:
	# 1) Square Vesper Rye Whiskey Bottle
	var bottle := Node3D.new()
	bottle.position = Vector3(-0.18, 1.26, -0.88)
	world_root.add_child(bottle)
	Models.box(bottle, Vector3(0.11, 0.22, 0.11), bottle_glass, Vector3(0, 0.11, 0))
	Models.box(bottle, Vector3(0.095, 0.14, 0.095), glass_amber, Vector3(0, 0.08, 0))
	Models.box(bottle, Vector3(0.098, 0.065, 0.114), Models.mat("rye_lbl", Color("#e5d5b5")), Vector3(0, 0.12, 0))
	Models.cyl(bottle, 0.026, 0.034, 0.09, bottle_glass, Vector3(0, 0.255, 0), Vector3.ZERO, 10)
	Models.cyl(bottle, 0.028, 0.028, 0.025, oak_dark, Vector3(0, 0.305, 0), Vector3.ZERO, 10)

	# 2) Framed Weathered Photograph
	var photo := Node3D.new()
	photo.position = Vector3(-0.62, 1.38, -0.96)
	photo.rotation_degrees = Vector3(-16.0, 26.0, 0.0)
	world_root.add_child(photo)
	Models.box(photo, Vector3(0.24, 0.30, 0.03), oak_dark)
	Models.box(photo, Vector3(0.19, 0.25, 0.034), Models.mat("sal_photo_pic", Color("#b89c82"), Color("#5c4838"), 0.25))

	# 3) Gleaming 6-Point Gold Marshal Star Badge
	var badge := Node3D.new()
	badge.position = Vector3(-0.38, 1.275, -0.74)
	world_root.add_child(badge)
	Models.cyl(badge, 0.085, 0.085, 0.018, brass, Vector3.ZERO, Vector3.ZERO, 6)
	Models.ring(badge, 0.045, 0.065, brass, Vector3(0, 0.012, 0))

	# 4) Glowing Vesper Gate Tactical Holomap Console (foreground-left for Shot 4!)
	var holo_console := Node3D.new()
	holo_console.position = Vector3(-1.35, 0.0, 0.55)
	world_root.add_child(holo_console)
	Models.cyl(holo_console, 0.62, 0.76, 0.92, Models.mat("sal_con_steel", Color("#262c30"), Color.BLACK, 1.0, 0.55, 0.45), Vector3(0, 0.46, 0), Vector3.ZERO, 18)
	var holo_ring := Node3D.new()
	holo_ring.position = Vector3(0, 0.96, 0)
	holo_ring.visible = (shot_kind == "saloon_4_badge")
	holo_console.add_child(holo_ring)
	Models.ring(holo_ring, 0.44, 0.54, neon_cyan, Vector3.ZERO)
	Models.box(holo_ring, Vector3(0.18, 0.24, 0.18), neon_red, Vector3(0.08, 0.16, -0.06))
	Models.cyl(holo_ring, 0.03, 0.07, 0.36, neon_red, Vector3(0.08, 0.38, -0.06), Vector3.ZERO, 8)
	fx_items.append({"kind": "spin_holo", "node": holo_ring, "speed": 0.75})

	# Hero-Scale Unhelmeted Captain Vale at the Saloon Bar!
	var vale := _build_vale_saloon_rig(world_root)
	vale.root.position = Vector3(0.32, 0.0, -1.72)

	# Pilot Sable entering on the right during Shots 3 & 4
	if shot_kind in ["saloon_3_shot_tv", "saloon_4_badge"] and RTSData.units.has("rifleman"):
		var sable: Node3D = Models.build("rifleman", 1)
		if sable:
			sable.position = Vector3(2.35, 0.0, 0.35)
			sable.rotation.y = PI * 0.82
			sable.scale = Vector3.ONE * 1.18
			world_root.add_child(sable)

	return {
		"vale": vale,
		"bottle": bottle,
		"badge": badge,
		"tv_live": tv_live,
		"tv_dead": tv_dead,
		"tv_light": tv_light,
		"tv_sparks": tv_sparks,
		"holo_ring": holo_ring,
	}


static func _build_vale_saloon_rig(world_root: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.scale = Vector3.ONE * 1.34
	world_root.add_child(root)

	var skin := Models.mat("vale_skin", Color("#be9176"), Color("#28150e"), 0.06, 0.04, 0.52)
	var hair := Models.mat("vale_hair", Color("#261d18"), Color.BLACK, 1.0, 0.05, 0.85)
	var coat := Models.mat("vale_coat", Color("#2e4d6c"), Color("#0d1b2a"), 0.15, 0.26, 0.38)
	var leather := Models.mat("vale_leather", Color("#4a3121"), Color.BLACK, 1.0, 0.16, 0.62)
	var gold := Models.mat("vale_gold_trim", Color("#edb84f"), Color("#785210"), 0.30, 0.45, 0.24)
	var gun_steel := Models.mat("vale_revolver", Color("#8c9aa6"), Color("#182028"), 0.12, 0.45, 0.24)
	var glass_clear := Models.mat("vale_tumbler", Color("#d8e8f2"), Color("#88b4cc"), 0.15, 0.35, 0.12, 0.55)
	var whiskey := Models.mat("vale_whiskey_liq", Color("#e08419"), Color("#ff9d26"), 1.05, 0.2, 0.12, 0.90)

	# Legs & Frontier Boots
	for sx in [-1.0, 1.0]:
		Models.cyl(root, 0.115, 0.10, 0.82, leather, Vector3(sx * 0.14, 0.42, 0.0), Vector3.ZERO, 12)
		Models.box(root, Vector3(0.18, 0.14, 0.28), hair, Vector3(sx * 0.14, 0.07, 0.04))

	# Rebel Commander Coat / Light Carapace Chestplate with Gold Trim
	var torso := Node3D.new()
	torso.position = Vector3(0, 0.86, 0)
	root.add_child(torso)
	Models.box(torso, Vector3(0.54, 0.52, 0.30), coat, Vector3(0, 0.28, 0))
	Models.box(torso, Vector3(0.46, 0.26, 0.33), leather, Vector3(0, 0.18, 0))
	Models.box(torso, Vector3(0.20, 0.18, 0.32), gold, Vector3(0, 0.40, 0.0))
	for sx in [-1.0, 1.0]:
		Models.sph(torso, 0.165, coat, Vector3(sx * 0.30, 0.46, 0.0), Vector3(1.05, 0.95, 1.08), 14)
		Models.box(torso, Vector3(0.10, 0.04, 0.24), gold, Vector3(sx * 0.28, 0.56, 0.0))

	# Unhelmeted Sculpted Head (chiseled brows, narrow squinting eyes, beard & swept hair)
	var head := Node3D.new()
	head.position = Vector3(0, 0.66, 0.02)
	torso.add_child(head)
	Models.cyl(head, 0.09, 0.105, 0.14, skin, Vector3(0, -0.08, 0), Vector3.ZERO, 12)
	Models.sph(head, 0.160, skin, Vector3(0, 0.03, 0), Vector3(0.90, 1.06, 1.0), 18)
	Models.sph(head, 0.165, hair, Vector3(0, 0.072, -0.024), Vector3(0.92, 0.92, 1.0), 16)
	Models.box(head, Vector3(0.22, 0.042, 0.12), hair, Vector3(0, 0.155, 0.05), Vector3(-10, 0, 0))
	Models.box(head, Vector3(0.20, 0.085, 0.165), hair, Vector3(0, -0.065, 0.048))
	Models.box(head, Vector3(0.085, 0.022, 0.04), hair, Vector3(0, -0.038, 0.152))
	Models.box(head, Vector3(0.034, 0.066, 0.055), skin, Vector3(0, 0.005, 0.155), Vector3(-14, 0, 0))
	for sx in [-1.0, 1.0]:
		Models.box(head, Vector3(0.072, 0.018, 0.032), hair, Vector3(sx * 0.050, 0.046, 0.158), Vector3(0, 0, -sx * 8.0))
		Models.box(head, Vector3(0.032, 0.010, 0.012), Models.mat("vale_eye", Color("#cfd8e0")), Vector3(sx * 0.048, 0.024, 0.148))
		Models.box(head, Vector3(0.012, 0.010, 0.014), hair, Vector3(sx * 0.048, 0.024, 0.150))

	# Left & Right Articulated Arms
	var arm_l := Node3D.new()
	arm_l.position = Vector3(-0.31, 0.46, 0.0)
	torso.add_child(arm_l)
	Models.cyl(arm_l, 0.088, 0.076, 0.44, coat, Vector3(0, -0.20, 0.06), Vector3(-24, 0, 0), 12)
	Models.sph(arm_l, 0.068, skin, Vector3(0, -0.40, 0.16))

	var arm_r := Node3D.new()
	arm_r.position = Vector3(0.31, 0.46, 0.0)
	torso.add_child(arm_r)
	Models.cyl(arm_r, 0.088, 0.076, 0.44, coat, Vector3(0, -0.20, 0.08), Vector3(-32, 0, 0), 12)
	var hand_r := Node3D.new()
	hand_r.position = Vector3(0, -0.40, 0.20)
	arm_r.add_child(hand_r)
	Models.sph(hand_r, 0.068, skin, Vector3.ZERO)

	# Heavy Rocks Whiskey Tumbler in Right Hand (with glowing amber whiskey!)
	var glass := Node3D.new()
	glass.position = Vector3(-0.02, 0.03, 0.06)
	hand_r.add_child(glass)
	Models.cyl(glass, 0.046, 0.040, 0.095, glass_clear, Vector3.ZERO, Vector3.ZERO, 14)
	Models.cyl(glass, 0.041, 0.037, 0.055, whiskey, Vector3(0, -0.012, 0), Vector3.ZERO, 14)

	# Frontier Heavy Six-Shooter Revolver + Muzzle Flash in Right Hand (for Shot 3!)
	var revolver := Node3D.new()
	revolver.visible = false
	revolver.position = Vector3(0.0, 0.02, 0.08)
	hand_r.add_child(revolver)
	Models.box(revolver, Vector3(0.042, 0.085, 0.11), leather, Vector3(0, -0.03, -0.02), Vector3(18, 0, 0))
	Models.cyl(revolver, 0.036, 0.036, 0.08, gun_steel, Vector3(0, 0.02, 0.04), Vector3(90, 0, 0), 10)
	Models.cyl(revolver, 0.018, 0.020, 0.20, gun_steel, Vector3(0, 0.035, 0.16), Vector3(90, 0, 0), 10)

	var muzzle_flash := MeshInstance3D.new()
	var mf_m := SphereMesh.new()
	mf_m.radius = 0.11
	mf_m.height = 0.34
	muzzle_flash.mesh = mf_m
	muzzle_flash.position = Vector3(0, 0.035, 0.34)
	muzzle_flash.rotation_degrees = Vector3(90, 0, 0)
	var mf_mat := StandardMaterial3D.new()
	mf_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mf_mat.albedo_color = Color("#ffe278")
	muzzle_flash.material_override = mf_mat
	muzzle_flash.visible = false
	revolver.add_child(muzzle_flash)

	var muzzle_light := OmniLight3D.new()
	muzzle_light.position = Vector3(0, 0.05, 0.36)
	muzzle_light.light_color = Color("#ffae38")
	muzzle_light.light_energy = 0.0
	muzzle_light.omni_range = 5.5
	revolver.add_child(muzzle_light)

	# Sleek R-9 Gauss Carbine (for Shot 4!)
	var rifle := Node3D.new()
	rifle.visible = false
	rifle.position = Vector3(-0.04, -0.02, 0.12)
	rifle.rotation_degrees = Vector3(12.0, -32.0, 0.0)
	hand_r.add_child(rifle)
	Models.box(rifle, Vector3(0.045, 0.085, 0.34), coat, Vector3(0, 0.01, 0.08))
	Models.box(rifle, Vector3(0.038, 0.075, 0.14), leather, Vector3(0, -0.02, -0.12))
	Models.box(rifle, Vector3(0.032, 0.095, 0.055), gun_steel, Vector3(0, -0.06, 0.10), Vector3(14, 0, 0))
	Models.cyl(rifle, 0.014, 0.016, 0.28, gun_steel, Vector3(0, 0.028, 0.34), Vector3(90, 0, 0), 10)
	Models.box(rifle, Vector3(0.028, 0.028, 0.11), gold, Vector3(0, 0.065, 0.08))

	return {
		"root": root,
		"torso": torso,
		"head": head,
		"arm_l": arm_l,
		"arm_r": arm_r,
		"glass": glass,
		"revolver": revolver,
		"muzzle_flash": muzzle_flash,
		"muzzle_light": muzzle_light,
		"rifle": rifle,
	}


static func _animate_saloon_shot(state: Dictionary, _delta: float, progress: float, _total_elapsed: float) -> float:
	var shake := 0.0
	var kind := str(state.get("shot_kind", ""))
	var sal: Dictionary = state.get("rig", {})
	var vale: Dictionary = sal.get("vale", {})
	if vale.is_empty():
		return 0.0

	var v_root: Node3D = vale.root
	var head: Node3D = vale.head
	var arm_r: Node3D = vale.arm_r
	var arm_l: Node3D = vale.arm_l
	var glass: Node3D = vale.glass
	var revolver: Node3D = vale.revolver
	var muzzle_flash: MeshInstance3D = vale.muzzle_flash
	var muzzle_light: OmniLight3D = vale.muzzle_light
	var rifle: Node3D = vale.rifle

	match kind:
		"saloon_1_whiskey":
			# Vale leans at the oak bar, swirls his amber whiskey glass, and lifts it to drink!
			v_root.rotation.y = 0.0
			var sip_u := sin(clampf((progress - 0.18) / 0.66, 0.0, 1.0) * PI)
			arm_r.rotation = Vector3(lerpf(-0.42, -1.28, sip_u), lerpf(-0.18, -0.45, sip_u), 0.0)
			arm_l.rotation = Vector3(-0.35, 0.18, 0.0)
			head.rotation = Vector3(lerpf(0.14, -0.18, sip_u), -0.12, 0.0)

		"saloon_2_broadcast":
			# Vale turns from the bar to glare up at the wall-mounted FRN TV broadcast!
			v_root.rotation.y = lerpf(0.25, 2.55, smoothstep(0.0, 0.45, progress))
			arm_r.rotation = Vector3(-0.55, -0.15, 0.0)
			head.rotation = Vector3(-0.26, 0.12, 0.0)

		"saloon_3_shot_tv":
			# 0.0 -> 0.20: Slams whiskey glass onto bar; 0.22 -> 0.42: Draws revolver & aims at TV;
			# 0.44: BLAM! Shoots the FRN TV into smoking sparks!
			var turn_u := smoothstep(0.18, 0.38, progress)
			v_root.rotation.y = lerpf(0.15, 2.68, turn_u)
			glass.visible = progress < 0.20
			revolver.visible = progress >= 0.20
			if progress < 0.20:
				var slam := smoothstep(0.0, 0.18, progress)
				arm_r.rotation = Vector3(lerpf(-0.75, -0.28, slam), 0.0, 0.0)
			else:
				var aim := smoothstep(0.20, 0.40, progress)
				var kick := sin(clampf((progress - 0.43) / 0.12, 0.0, 1.0) * PI)
				arm_r.rotation = Vector3(lerpf(-0.25, -1.62, aim) - kick * 0.28, 0.08, 0.0)
				head.rotation = Vector3(-0.24, 0.05, 0.0)

			var fired := progress >= 0.44
			(sal.tv_live as Node3D).visible = not fired
			(sal.tv_dead as Node3D).visible = fired
			for sp in sal.tv_sparks:
				(sp as MeshInstance3D).visible = fired
			(sal.tv_light as OmniLight3D).light_color = Color("#4ad8ff") if fired else Color("#ff4c3b")
			(sal.tv_light as OmniLight3D).light_energy = 1.85 if (progress >= 0.44 and progress < 0.56) else (0.45 if fired else 1.35)

			var flash_on := progress >= 0.43 and progress <= 0.49
			muzzle_flash.visible = flash_on
			muzzle_light.light_energy = 3.8 if flash_on else 0.0
			if flash_on:
				shake = 0.16

		"saloon_4_badge":
			# Vale sweeps his gold Marshal Star badge off the counter, racks his rifle, and steps to the Mission Console!
			glass.visible = false
			revolver.visible = false
			rifle.visible = progress >= 0.32
			var badge_node: Node3D = sal.badge
			if badge_node:
				badge_node.visible = progress < 0.28
			var step_u := smoothstep(0.28, 0.88, progress)
			v_root.position = Vector3(0.32, 0.0, -1.76).lerp(Vector3(-0.48, 0.0, -1.72), step_u)
			v_root.rotation.y = lerpf(0.15, -0.45, step_u)
			arm_r.rotation = Vector3(-0.58, -0.22, 0.0)
			arm_l.rotation = Vector3(lerpf(-0.72, -0.52, step_u), 0.28, 0.0)
			head.rotation = Vector3(0.08, -0.15, 0.0)

	return shake

