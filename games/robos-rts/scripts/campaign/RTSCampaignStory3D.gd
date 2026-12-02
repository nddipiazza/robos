extends RefCounted

# RTSCampaignStory3D.gd — Real-time Godot 4 3D Story & Branching Decision Cutscene Engine
# Implements all Act I–III, Colonist/Haven, Covert/Blackgate, Prophecy, Rebellion,
# Cantina Bar Fight, Cinderfall Vector, Fire & Fury, and Showdown Sunrise 3D shots.

const Models = preload("res://scripts/RTSModels.gd")
const IntroCrucible3D = preload("res://scripts/campaign/RTSIntroCrucible3D.gd")

static func is_story_shot(kind: String) -> bool:
	return kind.begins_with("story_")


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
		"cam_from": Vector3(0.0, 2.4, 5.8),
		"cam_mid": Vector3(0.0, 2.2, 5.0),
		"cam_to": Vector3(0.0, 2.0, 4.4),
		"cam_look": Vector3(0.0, 1.6, 0.0),
		"cam_look_to": Vector3(0.0, 1.7, 0.0),
		"fov_from": 36.0,
		"fov_to": 33.0,
		"roll_from": 0.0,
		"roll_to": 0.0,
		"rig": {},
	}
	if world_root == null:
		return state

	match shot_kind:
		# ---------------------------------------------------------------------
		# CUTSCENE 3: "OLD TIMES" (Post-Cut the Signal, Vesper Saloon Reunion)
		# ---------------------------------------------------------------------
		"story_oldtimes_1_enter":
			_setup_lighting(env, key_light, rim_light, Color("#1a100a"), Color("#382214"), 0.020, Color("#ba8e6a"), 0.54, Color("#ffbe72"), 1.25, Color("#5ce8ff"), 0.65)
			var sal := _build_saloon_room(world_root, fx_items, false)
			var rook := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook.root.position = Vector3(-2.65, 0.0, 1.35)
			rook.root.rotation.y = 0.72
			(rook.visor_pivot as Node3D).rotation_degrees.x = -52.0
			var vale := _build_character(world_root, "vale", 1.32)
			vale.root.position = Vector3(0.55, 0.0, -1.68)
			vale.root.rotation.y = -0.45
			(vale.glass as Node3D).visible = true
			state.rig = {"rook": rook, "vale": vale, "saloon": sal}
			state.cam_from = Vector3(1.65, 1.45, 2.65)
			state.cam_mid = Vector3(0.95, 1.62, 2.35)
			state.cam_to = Vector3(0.25, 1.78, 2.05)
			state.cam_look = Vector3(-1.85, 1.85, 0.65)
			state.cam_look_to = Vector3(-1.10, 1.92, 0.15)
			state.fov_from = 38.0
			state.fov_to = 34.0
			state.roll_from = -1.6
			state.roll_to = 0.8

		"story_oldtimes_2_holo":
			_setup_lighting(env, key_light, rim_light, Color("#140d09"), Color("#2c1c12"), 0.022, Color("#9c826c"), 0.48, Color("#ffb668"), 1.05, Color("#4ef2ff"), 0.92)
			_build_saloon_room(world_root, fx_items, true)
			var table := _build_booth_table_with_relic_holo(world_root, fx_items)
			var rook2 := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook2.root.position = Vector3(-1.18, 0.0, 0.25)
			rook2.root.rotation.y = 1.38
			(rook2.visor_pivot as Node3D).rotation_degrees.x = -52.0
			var vale2 := _build_character(world_root, "vale", 1.34)
			vale2.root.position = Vector3(1.12, 0.0, 0.28)
			vale2.root.rotation.y = -1.38
			(vale2.glass as Node3D).visible = true
			state.rig = {"rook": rook2, "vale": vale2, "holo": table}
			state.cam_from = Vector3(1.95, 2.08, 2.35)
			state.cam_mid = Vector3(0.15, 1.95, 2.48)
			state.cam_to = Vector3(-1.55, 1.88, 2.25)
			state.cam_look = Vector3(-0.05, 1.55, 0.22)
			state.cam_look_to = Vector3(0.05, 1.62, 0.22)
			state.fov_from = 36.0
			state.fov_to = 32.0

		"story_oldtimes_3_toast":
			_setup_lighting(env, key_light, rim_light, Color("#180f0a"), Color("#321f14"), 0.018, Color("#ad8868"), 0.50, Color("#ffc478"), 1.22, Color("#52f0ff"), 0.78)
			_build_saloon_room(world_root, fx_items, true)
			_build_booth_table_with_relic_holo(world_root, fx_items)
			var rook3 := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook3.root.position = Vector3(-0.98, 0.0, 0.22)
			rook3.root.rotation.y = 1.45
			(rook3.visor_pivot as Node3D).rotation_degrees.x = -52.0
			var vale3 := _build_character(world_root, "vale", 1.34)
			vale3.root.position = Vector3(0.96, 0.0, 0.24)
			vale3.root.rotation.y = -1.45
			(vale3.glass as Node3D).visible = true
			(vale3.rifle as Node3D).visible = false
			state.rig = {"rook": rook3, "vale": vale3}
			state.cam_from = Vector3(0.0, 1.82, 2.18)
			state.cam_mid = Vector3(0.18, 1.78, 1.92)
			state.cam_to = Vector3(0.32, 1.76, 1.72)
			state.cam_look = Vector3(0.0, 1.72, 0.22)
			state.cam_look_to = Vector3(0.12, 1.76, 0.22)
			state.fov_from = 32.0
			state.fov_to = 29.0

		# ---------------------------------------------------------------------
		# CUTSCENE 4: "ESCAPE FROM DAWN REACH" (Post-Hold for Dawn -> Starfall!)
		# ---------------------------------------------------------------------
		"story_escape_1_overrun":
			_setup_lighting(env, key_light, rim_light, Color("#1b0d0e"), Color("#3b1c18"), 0.020, Color("#a67c72"), 0.55, Color("#ff9858"), 1.35, Color("#62f09a"), 0.75)
			_build_terrain(world_root, Color("#624232"), false)
			_spawn_rts(world_root, "colony_hub", 1, Vector3(-4.2, 0.0, 1.2), -0.4, 0.95)
			var b1 := _spawn_rts(world_root, "field_bunker", 1, Vector3(-1.4, 0.0, 2.4), -0.5, 1.0)
			if b1:
				actors.append({"node": b1, "vel": Vector3.ZERO, "hover": false, "seed": 0.2, "fire_at": Vector3(4.5, 0.6, -1.6), "owner": 1})
			var rampart := _spawn_rts(world_root, "rampart_transport", 1, Vector3(-2.6, 1.2, -0.4), 0.45, 1.15)
			if rampart:
				_add_thruster_plume(rampart)
				actors.append({"node": rampart, "vel": Vector3(-0.85, 1.25, -0.65), "hover": true, "seed": 0.5, "fire_at": null})
			for i in 7:
				var u_type := "skitterling" if i < 4 else ("bile_crawler" if i < 6 else "carapace_bulwark")
				var bp := Vector3(3.2 + float(i % 3) * 1.6, 0.0, -2.6 + float(i / 3) * 1.9)
				var bm := _spawn_rts(world_root, u_type, 2, bp, 2.65, 1.02)
				if bm:
					actors.append({"node": bm, "vel": Vector3(-1.65, 0.0, 0.55), "stride": true, "seed": float(i), "fire_at": Vector3(-1.4, 0.8, 2.4) if u_type == "bile_crawler" else null, "owner": 2})
			for f_i in 3:
				var nw := _spawn_rts(world_root, "needlewing", 2, Vector3(4.2 + float(f_i) * 1.8, 3.2 + float(f_i) * 0.5, -1.8 + float(f_i) * 1.2), 2.7, 1.05)
				if nw:
					actors.append({"node": nw, "vel": Vector3(-1.95, 0.35, 0.25), "hover": true, "seed": float(f_i) * 1.3, "fire_at": Vector3(-2.6, 2.8, -0.8), "owner": 2})
			state.cam_from = Vector3(-8.4, 3.2, 8.8)
			state.cam_mid = Vector3(-6.2, 4.6, 7.6)
			state.cam_to = Vector3(-3.8, 6.2, 6.4)
			state.cam_look = Vector3(0.4, 1.2, -0.4)
			state.cam_look_to = Vector3(-2.8, 3.8, -1.6)
			state.fov_from = 40.0
			state.fov_to = 36.0
			state.roll_from = -2.5
			state.roll_to = 1.5

		"story_escape_2_starfall_warp":
			_setup_lighting(env, key_light, rim_light, Color("#0a1322"), Color("#1b2c44"), 0.012, Color("#88b4d8"), 0.62, Color("#ffdca8"), 1.42, Color("#4cf2ff"), 1.25)
			var starfall := _spawn_rts(world_root, "dreadnought", 1, Vector3(-1.2, 3.6, -3.2), -0.38, 1.68)
			if starfall:
				_add_thruster_plume(starfall)
				actors.append({"node": starfall, "vel": Vector3(0.85, -0.06, 0.28), "hover": true, "seed": 0.2, "fire_at": Vector3(5.4, 1.6, 1.4), "owner": 1, "warp_at": 0.12, "base_scale": 1.68})
			var esc_ship := _spawn_rts(world_root, "rampart_transport", 1, Vector3(2.8, 0.6, 2.6), 2.55, 0.88)
			if esc_ship:
				_add_thruster_plume(esc_ship)
				actors.append({"node": esc_ship, "vel": Vector3(-1.15, 0.55, -1.05), "hover": true, "seed": 1.1, "fire_at": null})
			for k_i in 3:
				var nw2 := _spawn_rts(world_root, "needlewing", 2, Vector3(5.2 + float(k_i) * 1.4, 1.4 + float(k_i) * 0.6, 1.8 - float(k_i) * 0.9), 2.5, 0.95)
				if nw2:
					actors.append({"node": nw2, "vel": Vector3(-1.2, 0.2, -0.6), "hover": true, "seed": float(k_i), "fire_at": null, "owner": 2})
			_add_laser_beam(world_root, Vector3(0.4, 3.2, -2.2), Vector3(5.2, 1.5, 1.8), Color("#58f4ff"))
			_add_explosion_sphere(world_root, fx_items, Vector3(5.2, 1.5, 1.8), Color("#ff8c2c"), 2.8)
			state.cam_from = Vector3(0.8, -0.8, 8.8)
			state.cam_mid = Vector3(-1.8, 0.6, 7.8)
			state.cam_to = Vector3(-4.2, 1.8, 6.8)
			state.cam_look = Vector3(0.4, 2.6, -1.8)
			state.cam_look_to = Vector3(0.2, 3.2, -2.4)
			state.fov_from = 44.0
			state.fov_to = 37.0
			state.roll_from = 3.2
			state.roll_to = -1.4

		"story_escape_3_bay_dock":
			_setup_lighting(env, key_light, rim_light, Color("#0b1218"), Color("#162430"), 0.018, Color("#7fa0b8"), 0.52, Color("#ffd498"), 1.25, Color("#4ce8ff"), 0.85)
			var hangar := _build_hangar_bay(world_root, fx_items)
			var dock_ship := _spawn_rts(world_root, "rampart_transport", 1, Vector3(0.0, 1.85, -1.2), PI * 0.5, 1.28)
			var vane := _build_character(world_root, "vane", 1.32)
			vane.root.position = Vector3(2.45, 0.0, 1.65)
			vane.root.rotation.y = -0.65
			state.rig = {"ship": dock_ship, "vane": vane, "hangar": hangar}
			state.cam_from = Vector3(4.2, 2.25, 5.4)
			state.cam_mid = Vector3(2.8, 1.95, 4.6)
			state.cam_to = Vector3(1.4, 1.75, 3.9)
			state.cam_look = Vector3(0.0, 1.55, -0.8)
			state.cam_look_to = Vector3(0.4, 1.35, 0.2)
			state.fov_from = 39.0
			state.fov_to = 34.0

		"story_escape_4_bridge_map", "story_bridge_brief":
			_setup_lighting(env, key_light, rim_light, Color("#07101c"), Color("#0f2034"), 0.016, Color("#7ba4c4"), 0.52, Color("#ffdfa8"), 1.08, Color("#4ef2ff"), 0.95)
			var br := _build_bridge_room(world_root, Color("#62c8ff"), fx_items, true)
			var vale_b := _build_character(world_root, "vale", 1.34)
			vale_b.root.position = Vector3(1.35, 0.0, 0.25)
			vale_b.root.rotation.y = -1.15
			var sable_b := _build_character(world_root, "sable", 1.28)
			sable_b.root.position = Vector3(-1.35, 0.0, 0.32)
			sable_b.root.rotation.y = 1.15
			state.rig = {"vale": vale_b, "sable": sable_b, "bridge": br}
			state.cam_from = Vector3(-2.85, 2.55, 4.85)
			state.cam_mid = Vector3(0.0, 2.32, 4.45)
			state.cam_to = Vector3(2.45, 2.15, 4.15)
			state.cam_look = Vector3(0.0, 1.52, -0.25)
			state.cam_look_to = Vector3(0.0, 1.62, -0.45)
			state.fov_from = 38.0
			state.fov_to = 33.0

		# ---------------------------------------------------------------------
		# DECISION BRANCH #1: HAVEN COLONIST ARC (Dilemma, Saved, Infested)
		# ---------------------------------------------------------------------
		"story_haven_dil_1_selene":
			_setup_lighting(env, key_light, rim_light, Color("#06101e"), Color("#0e223a"), 0.016, Color("#749cc0"), 0.48, Color("#ffe29a"), 1.18, Color("#54f4ff"), 0.92)
			_build_bridge_room(world_root, Color("#8ce07e"), fx_items, false)
			var selene_holo := _build_character(world_root, "selene", 1.48, true, Color("#ffd86b"))
			selene_holo.root.position = Vector3(0.0, 0.92, -0.35)
			selene_holo.root.rotation.y = 0.15
			var vale_hd := _build_character(world_root, "vale", 1.32)
			vale_hd.root.position = Vector3(-1.85, 0.0, 1.25)
			vale_hd.root.rotation.y = 2.35
			state.rig = {"selene": selene_holo, "vale": vale_hd}
			state.cam_from = Vector3(-2.65, 2.25, 3.85)
			state.cam_mid = Vector3(-1.45, 2.35, 3.45)
			state.cam_to = Vector3(-0.35, 2.42, 3.05)
			state.cam_look = Vector3(0.0, 2.15, -0.35)
			state.cam_look_to = Vector3(0.0, 2.28, -0.35)
			state.fov_from = 36.0
			state.fov_to = 31.0

		"story_haven_dil_2_lira":
			_setup_lighting(env, key_light, rim_light, Color("#07121e"), Color("#102438"), 0.016, Color("#7ea6c4"), 0.52, Color("#ffdca6"), 1.15, Color("#62f2a8"), 0.85)
			_build_bridge_room(world_root, Color("#8ce07e"), fx_items, false)
			var selene_bg := _build_character(world_root, "selene", 1.40, true, Color("#ffd86b"))
			selene_bg.root.position = Vector3(1.25, 0.92, -0.55)
			selene_bg.root.rotation.y = -0.55
			var lira := _build_character(world_root, "lira", 1.30)
			lira.root.position = Vector3(-1.15, 0.0, 0.45)
			lira.root.rotation.y = 0.85
			var aster := _build_character(world_root, "aster", 1.28)
			aster.root.position = Vector3(-2.05, 0.0, 0.15)
			aster.root.rotation.y = 0.95
			var vale_c := _build_character(world_root, "vale", 1.34)
			vale_c.root.position = Vector3(0.25, 0.0, 1.15)
			vale_c.root.rotation.y = -2.15
			state.rig = {"lira": lira, "vale": vale_c, "selene": selene_bg}
			state.cam_from = Vector3(1.65, 1.98, 3.25)
			state.cam_mid = Vector3(0.85, 1.92, 2.95)
			state.cam_to = Vector3(-0.05, 1.88, 2.65)
			state.cam_look = Vector3(-0.75, 1.72, 0.35)
			state.cam_look_to = Vector3(-0.95, 1.78, 0.40)
			state.fov_from = 35.0
			state.fov_to = 31.0

		"story_haven_save_1_orbit":
			_setup_lighting(env, key_light, rim_light, Color("#071528"), Color("#122c4c"), 0.012, Color("#8cbce0"), 0.62, Color("#ffebb8"), 1.35, Color("#6cf4ff"), 1.05)
			var purifier := _spawn_rts(world_root, "crownspire", 3, Vector3(2.8, 2.4, -3.2), 2.45, 1.45)
			if purifier:
				actors.append({"node": purifier, "vel": Vector3(0.55, 0.22, -0.45), "hover": true, "seed": 0.4, "fire_at": null})
			for k_i in 3:
				var kf := _spawn_rts(world_root, "kestrel_interceptor", 1, Vector3(-3.8 - float(k_i) * 1.5, 1.8 + float(k_i) * 0.55, 1.6 + float(k_i) * 1.1), -0.42, 1.08)
				if kf:
					_add_thruster_plume(kf)
					actors.append({"node": kf, "vel": Vector3(1.65, 0.08, -0.75), "hover": true, "seed": float(k_i), "fire_at": null})
			state.cam_from = Vector3(-7.5, 1.4, 7.6)
			state.cam_mid = Vector3(-5.2, 2.2, 6.2)
			state.cam_to = Vector3(-2.8, 2.8, 4.8)
			state.cam_look = Vector3(1.2, 2.2, -1.8)
			state.cam_look_to = Vector3(2.2, 2.5, -2.8)
			state.fov_from = 39.0
			state.fov_to = 34.0

		"story_haven_save_2_farewell":
			_setup_lighting(env, key_light, rim_light, Color("#0d1820"), Color("#1c323c"), 0.015, Color("#9cc0c8"), 0.58, Color("#ffdba0"), 1.28, Color("#72f8b8"), 0.82)
			_build_hangar_bay(world_root, fx_items)
			_spawn_rts(world_root, "rampart_transport", 1, Vector3(-2.8, 0.65, -3.4), 0.55, 1.12)
			var lira_ok := _build_character(world_root, "lira", 1.32)
			lira_ok.root.position = Vector3(-0.62, 0.0, 0.25)
			lira_ok.root.rotation.y = 1.28
			var vale_ok := _build_character(world_root, "vale", 1.34)
			vale_ok.root.position = Vector3(0.68, 0.0, 0.28)
			vale_ok.root.rotation.y = -1.28
			state.rig = {"lira": lira_ok, "vale": vale_ok}
			state.cam_from = Vector3(0.0, 1.88, 3.15)
			state.cam_mid = Vector3(-0.22, 1.84, 2.68)
			state.cam_to = Vector3(0.18, 1.80, 2.35)
			state.cam_look = Vector3(0.0, 1.72, 0.26)
			state.cam_look_to = Vector3(-0.08, 1.76, 0.26)
			state.fov_from = 33.0
			state.fov_to = 29.0

		"story_haven_fall_1_klaxon":
			_setup_lighting(env, key_light, rim_light, Color("#140508"), Color("#2c0a10"), 0.026, Color("#784852"), 0.36, Color("#ff4c4c"), 1.25, Color("#4ef278"), 0.85)
			_build_lab_room(world_root, true, 2, fx_items)
			var aster_k := _build_character(world_root, "aster", 1.30)
			aster_k.root.position = Vector3(1.55, 0.0, 0.85)
			aster_k.root.rotation.y = -0.85
			var vale_k := _build_character(world_root, "vale", 1.34)
			vale_k.root.position = Vector3(-1.35, 0.0, 1.25)
			vale_k.root.rotation.y = 2.75
			(vale_k.rifle as Node3D).visible = true
			state.rig = {"vale": vale_k, "aster": aster_k}
			state.cam_from = Vector3(-2.65, 2.15, 4.45)
			state.cam_mid = Vector3(-1.25, 1.98, 3.85)
			state.cam_to = Vector3(0.35, 1.85, 3.25)
			state.cam_look = Vector3(0.0, 1.62, -0.65)
			state.cam_look_to = Vector3(0.0, 1.58, -1.45)
			state.fov_from = 38.0
			state.fov_to = 33.0

		"story_haven_fall_2_tragedy":
			_setup_lighting(env, key_light, rim_light, Color("#100407"), Color("#24080e"), 0.028, Color("#6c424c"), 0.32, Color("#ff4242"), 1.08, Color("#5aff6e"), 1.15)
			_build_lab_room(world_root, true, 2, fx_items)
			var lira_inf := _build_character(world_root, "lira_infested", 1.36)
			lira_inf.root.position = Vector3(0.0, 0.12, -1.85)
			lira_inf.root.rotation.y = 0.08
			var vale_tr := _build_character(world_root, "vale", 1.34)
			vale_tr.root.position = Vector3(-0.78, 0.0, 0.65)
			vale_tr.root.rotation.y = 2.82
			(vale_tr.rifle as Node3D).visible = true
			state.rig = {"lira_inf": lira_inf, "vale": vale_tr}
			state.cam_from = Vector3(1.55, 1.82, 2.45)
			state.cam_mid = Vector3(1.15, 1.76, 2.15)
			state.cam_to = Vector3(0.75, 1.72, 1.92)
			state.cam_look = Vector3(-0.18, 1.65, -0.95)
			state.cam_look_to = Vector3(-0.32, 1.62, -0.45)
			state.fov_from = 34.0
			state.fov_to = 30.0

		# ---------------------------------------------------------------------
		# DECISION BRANCH #2: COVERT / BLACKGATE ARC (Dilemma, Voss, Kael)
		# ---------------------------------------------------------------------
		"story_cov_dil_1_kael":
			_setup_lighting(env, key_light, rim_light, Color("#090712"), Color("#1a132c"), 0.024, Color("#6e648c"), 0.40, Color("#ffb268"), 0.98, Color("#b866ff"), 1.12)
			_build_cantina_ship(world_root, fx_items, false)
			var kael := _build_character(world_root, "kael", 1.36)
			kael.root.position = Vector3(0.65, 0.0, -0.35)
			kael.root.rotation.y = -0.55
			(kael.knife as Node3D).visible = true
			var vale_cd := _build_character(world_root, "vale", 1.32)
			vale_cd.root.position = Vector3(-0.95, 0.0, 0.35)
			vale_cd.root.rotation.y = 1.15
			state.rig = {"kael": kael, "vale": vale_cd}
			state.cam_from = Vector3(-1.45, 1.92, 2.65)
			state.cam_mid = Vector3(-0.45, 1.86, 2.28)
			state.cam_to = Vector3(0.35, 1.82, 1.95)
			state.cam_look = Vector3(0.35, 1.72, -0.25)
			state.cam_look_to = Vector3(0.55, 1.78, -0.32)
			state.fov_from = 34.0
			state.fov_to = 29.5

		"story_cov_dil_2_voss":
			_setup_lighting(env, key_light, rim_light, Color("#050e1a"), Color("#0d2036"), 0.018, Color("#6c96b8"), 0.45, Color("#a8ecff"), 1.05, Color("#46f2ff"), 1.18)
			_build_bridge_room(world_root, Color("#66d8ff"), fx_items, false)
			var voss_holo := _build_character(world_root, "voss", 1.44, true, Color("#4af4ff"))
			voss_holo.root.position = Vector3(0.15, 0.92, -0.35)
			voss_holo.root.rotation.y = -0.18
			(voss_holo.rifle as Node3D).visible = true
			var vale_v := _build_character(world_root, "vale", 1.32)
			vale_v.root.position = Vector3(-1.55, 0.0, 0.95)
			vale_v.root.rotation.y = 2.18
			state.rig = {"voss": voss_holo, "vale": vale_v}
			state.cam_from = Vector3(1.95, 2.18, 3.45)
			state.cam_mid = Vector3(0.85, 2.22, 3.05)
			state.cam_to = Vector3(-0.25, 2.26, 2.75)
			state.cam_look = Vector3(0.0, 2.05, -0.25)
			state.cam_look_to = Vector3(0.10, 2.18, -0.35)
			state.fov_from = 35.0
			state.fov_to = 30.0

		"story_cov_voss_1_lunge":
			_setup_lighting(env, key_light, rim_light, Color("#080614"), Color("#18102e"), 0.025, Color("#685c88"), 0.38, Color("#c278ff"), 1.25, Color("#4ef2ff"), 0.95)
			_build_cantina_ship(world_root, fx_items, false)
			var kael_l := _build_character(world_root, "kael", 1.36)
			kael_l.root.position = Vector3(1.25, 0.0, -0.25)
			kael_l.root.rotation.y = -1.35
			(kael_l.knife as Node3D).visible = true
			var vale_vl := _build_character(world_root, "vale", 1.34)
			vale_vl.root.position = Vector3(-1.25, 0.0, 0.15)
			vale_vl.root.rotation.y = 1.45
			(vale_vl.revolver as Node3D).visible = true
			_add_omni_fx(world_root, fx_items, Vector3(0.65, 1.45, -0.15), Color("#b858ff"), 2.2, 5.5, 6.0)
			state.rig = {"kael": kael_l, "vale": vale_vl}
			state.cam_from = Vector3(-0.25, 1.45, 3.35)
			state.cam_mid = Vector3(0.35, 1.62, 2.95)
			state.cam_to = Vector3(0.95, 1.78, 2.55)
			state.cam_look = Vector3(0.15, 1.58, -0.10)
			state.cam_look_to = Vector3(0.45, 1.68, -0.18)
			state.fov_from = 38.0
			state.fov_to = 33.0
			state.roll_from = -2.4
			state.roll_to = 1.6

		"story_cov_voss_2_strike":
			_setup_lighting(env, key_light, rim_light, Color("#060c18"), Color("#101e34"), 0.022, Color("#6a88a8"), 0.44, Color("#7ae8ff"), 1.25, Color("#b868ff"), 0.72)
			var cant_s := _build_cantina_ship(world_root, fx_items, false)
			var voss_real := _build_character(world_root, "voss", 1.34)
			voss_real.root.position = Vector3(0.95, 0.0, -0.42)
			voss_real.root.rotation.y = -0.65
			(voss_real.rifle as Node3D).visible = true
			var kael_down := _build_character(world_root, "kael", 1.34)
			kael_down.root.position = Vector3(0.25, 0.0, 0.25)
			kael_down.root.rotation = Vector3(0.45, -0.95, 0.0)
			var vale_vs := _build_character(world_root, "vale", 1.34)
			vale_vs.root.position = Vector3(-1.25, 0.0, 0.25)
			vale_vs.root.rotation.y = 1.35
			# Impaled combat knife in booth table!
			var knife_prop := Node3D.new()
			knife_prop.position = Vector3(-0.18, 1.05, 0.35)
			knife_prop.rotation_degrees = Vector3(16.0, 24.0, -14.0)
			Models.box(knife_prop, Vector3(0.035, 0.32, 0.08), Models.mat("kn_blade", Color("#dce8f2"), Color("#5ef0ff"), 0.4, 0.65, 0.18), Vector3(0, 0.16, 0))
			Models.box(knife_prop, Vector3(0.055, 0.14, 0.09), Models.mat("kn_hilt", Color("#2a1e38")), Vector3(0, 0.34, 0))
			world_root.add_child(knife_prop)
			state.rig = {"voss": voss_real, "kael_down": kael_down, "vale": vale_vs, "cantina": cant_s}
			state.cam_from = Vector3(-1.55, 1.65, 2.75)
			state.cam_mid = Vector3(-0.35, 1.78, 2.45)
			state.cam_to = Vector3(0.65, 1.85, 2.15)
			state.cam_look = Vector3(0.25, 1.48, -0.05)
			state.cam_look_to = Vector3(0.65, 1.65, -0.28)
			state.fov_from = 36.0
			state.fov_to = 31.0

		"story_cov_free_1_gates":
			_setup_lighting(env, key_light, rim_light, Color("#0d1520"), Color("#1a2b3e"), 0.018, Color("#88a8c4"), 0.56, Color("#ffdca4"), 1.32, Color("#5cf2ff"), 0.88)
			_build_terrain(world_root, Color("#3a4652"), false)
			_spawn_rts(world_root, "fortified_hub", 2, Vector3(0.0, 0.0, -8.5), 0.0, 1.15)
			var r_ship := _spawn_rts(world_root, "rampart_transport", 1, Vector3(-3.8, 1.4, 1.2), -0.45, 1.12)
			if r_ship:
				_add_thruster_plume(r_ship)
				actors.append({"node": r_ship, "vel": Vector3(0.15, 0.18, 0.12), "hover": true, "seed": 0.4, "fire_at": null})
			for p_i in 6:
				var u_id := "pioneer" if p_i < 4 else "rifleman"
				var pm := _spawn_rts(world_root, u_id, 1, Vector3(-1.8 + float(p_i % 3) * 1.6, 0.0, -3.5 + float(p_i / 3) * 1.8), PI * 0.45, 1.02)
				if pm:
					actors.append({"node": pm, "vel": Vector3(-0.35, 0.0, 0.95), "stride": true, "seed": float(p_i), "fire_at": null})
			state.cam_from = Vector3(5.6, 3.6, 7.8)
			state.cam_mid = Vector3(2.4, 2.8, 6.8)
			state.cam_to = Vector3(-1.2, 2.2, 5.8)
			state.cam_look = Vector3(-0.8, 1.2, -2.2)
			state.cam_look_to = Vector3(-1.6, 1.4, 0.2)
			state.fov_from = 39.0
			state.fov_to = 34.0

		"story_cov_free_2_oath":
			_setup_lighting(env, key_light, rim_light, Color("#07121e"), Color("#102438"), 0.016, Color("#82aac8"), 0.54, Color("#ffe0a8"), 1.18, Color("#b278ff"), 0.88)
			_build_bridge_room(world_root, Color("#ffd478"), fx_items, true)
			var kael_o := _build_character(world_root, "kael", 1.36)
			kael_o.root.position = Vector3(1.15, 0.0, 0.35)
			kael_o.root.rotation.y = -1.25
			var vale_o := _build_character(world_root, "vale", 1.34)
			vale_o.root.position = Vector3(-0.95, 0.0, 0.35)
			vale_o.root.rotation.y = 1.25
			var sable_o := _build_character(world_root, "sable", 1.26)
			sable_o.root.position = Vector3(-2.05, 0.0, -0.15)
			sable_o.root.rotation.y = 0.95
			state.rig = {"kael": kael_o, "vale": vale_o}
			state.cam_from = Vector3(0.0, 2.05, 3.85)
			state.cam_mid = Vector3(0.35, 1.92, 3.25)
			state.cam_to = Vector3(-0.25, 1.85, 2.85)
			state.cam_look = Vector3(0.05, 1.72, 0.25)
			state.cam_look_to = Vector3(0.15, 1.78, 0.25)
			state.fov_from = 35.0
			state.fov_to = 30.0

		# ---------------------------------------------------------------------
		# CUTSCENES 7 & 8: PROPHECY VISION & EPILOGUE ("Echoes of Eternity")
		# ---------------------------------------------------------------------
		"story_neral_vision_apocalypse":
			_setup_lighting(env, key_light, rim_light, Color("#120514"), Color("#2c0b28"), 0.024, Color("#7a527c"), 0.44, Color("#ff5c48"), 1.35, Color("#b868ff"), 1.18)
			_build_terrain(world_root, Color("#362238"), true)
			_spawn_rts(world_root, "heartstone", 3, Vector3(-3.5, 0.0, -2.5), 0.3, 1.05)
			_spawn_rts(world_root, "spire_walker", 3, Vector3(-2.6, 0.0, -0.8), -0.4, 1.02)
			for b_i in 8:
				var bt := "carapace_bulwark" if b_i < 2 else ("bile_crawler" if b_i < 5 else "skitterling")
				var bm2 := _spawn_rts(world_root, bt, 2, Vector3(2.8 + float(b_i % 4) * 1.7, 0.0, -2.8 + float(b_i / 4) * 2.4), 2.75, 1.08)
				if bm2:
					actors.append({"node": bm2, "vel": Vector3(-1.35, 0.0, 0.35), "stride": true, "seed": float(b_i), "fire_at": Vector3(-2.6, 1.1, -0.8) if bt == "bile_crawler" else null, "owner": 2})
			_add_explosion_sphere(world_root, fx_items, Vector3(-2.6, 1.2, -1.8), Color("#b858ff"), 3.4)
			state.cam_from = Vector3(-7.4, 5.6, 9.6)
			state.cam_mid = Vector3(-3.8, 4.6, 8.2)
			state.cam_to = Vector3(0.4, 3.8, 7.0)
			state.cam_look = Vector3(0.4, 1.2, -0.8)
			state.cam_look_to = Vector3(-1.2, 1.4, -1.2)
			state.fov_from = 41.0
			state.fov_to = 36.0

		"story_proph_1_stand":
			_setup_lighting(env, key_light, rim_light, Color("#0c0a1e"), Color("#1e183c"), 0.018, Color("#8488ba"), 0.56, Color("#ffdf8e"), 1.42, Color("#5ef4ff"), 1.15)
			_build_terrain(world_root, Color("#3a3c58"), false)
			_spawn_rts(world_root, "canticle_archive", 3, Vector3(-3.6, 0.0, -1.8), -0.35, 1.12)
			var fc := _spawn_rts(world_root, "fleet_carrier", 3, Vector3(-2.8, 4.2, -2.4), -0.42, 1.18)
			if fc:
				actors.append({"node": fc, "vel": Vector3(0.25, -0.04, 0.08), "hover": true, "seed": 0.4, "fire_at": Vector3(4.5, 0.8, 0.6), "owner": 3})
			_add_laser_beam(world_root, Vector3(-1.8, 3.9, -2.1), Vector3(4.2, 0.6, 0.4), Color("#ffe27a"))
			for c_i in 4:
				var cu := "spire_walker" if c_i == 0 else "sunblade"
				var cm := _spawn_rts(world_root, cu, 3, Vector3(-1.4 + float(c_i % 2) * 1.4, 0.0, 0.4 + float(c_i / 2) * 1.5), -0.45, 1.08)
				if cm:
					actors.append({"node": cm, "vel": Vector3(0.35, 0.0, -0.12), "stride": true, "seed": float(c_i), "fire_at": Vector3(4.2, 0.8, 0.4), "owner": 3})
			for s_i in 7:
				var sm := _spawn_rts(world_root, "skitterling" if s_i < 5 else "carapace_bulwark", 2, Vector3(3.6 + float(s_i % 3) * 1.6, 0.0, -1.8 + float(s_i / 3) * 1.6), 2.68, 1.04)
				if sm:
					actors.append({"node": sm, "vel": Vector3(-1.45, 0.0, 0.25), "stride": true, "seed": float(s_i), "fire_at": null, "owner": 2})
			state.cam_from = Vector3(-7.8, 3.6, 8.2)
			state.cam_mid = Vector3(-4.6, 4.4, 7.4)
			state.cam_to = Vector3(-1.2, 5.2, 6.8)
			state.cam_look = Vector3(0.2, 1.4, -0.4)
			state.cam_look_to = Vector3(0.8, 1.8, -0.6)
			state.fov_from = 40.0
			state.fov_to = 35.0

		"story_proph_2_awaken", "story_lab_aster":
			_setup_lighting(env, key_light, rim_light, Color("#06121e"), Color("#0f2438"), 0.018, Color("#7aa6c4"), 0.52, Color("#a8f4ff"), 1.18, Color("#b87aff"), 0.95)
			_build_lab_room(world_root, false, 3, fx_items)
			var crystal_ped := _build_memory_crystal_pedestal(world_root, fx_items, Vector3(0.0, 0.0, 0.15))
			var vale_aw := _build_character(world_root, "vale", 1.34)
			vale_aw.root.position = Vector3(-1.05, 0.0, 0.45)
			vale_aw.root.rotation.y = 1.25
			var aster_aw := _build_character(world_root, "aster", 1.30)
			aster_aw.root.position = Vector3(1.12, 0.0, 0.45)
			aster_aw.root.rotation.y = -1.25
			state.rig = {"vale": vale_aw, "aster": aster_aw, "crystal": crystal_ped}
			state.cam_from = Vector3(-0.35, 1.98, 2.85)
			state.cam_mid = Vector3(0.15, 1.92, 2.55)
			state.cam_to = Vector3(0.45, 1.86, 2.35)
			state.cam_look = Vector3(0.0, 1.72, 0.25)
			state.cam_look_to = Vector3(-0.15, 1.76, 0.30)
			state.fov_from = 34.0
			state.fov_to = 29.5

		# ---------------------------------------------------------------------
		# CUTSCENE 9: "TRUTH ON THE AIRWAVES" (Post-Airwave Coup / Media Blitz)
		# ---------------------------------------------------------------------
		"story_blitz_1_studio":
			_setup_lighting(env, key_light, rim_light, Color("#080d18"), Color("#121e34"), 0.016, Color("#7e98b8"), 0.50, Color("#ffdca8"), 1.15, Color("#ff4c58"), 1.05)
			_build_frn_studio_3d(world_root, fx_items)
			var vance := _build_character(world_root, "vance", 1.34)
			vance.root.position = Vector3(-0.55, 0.0, 0.25)
			vance.root.rotation.y = 0.28
			state.rig = {"vance": vance}
			state.cam_from = Vector3(-2.15, 1.92, 3.65)
			state.cam_mid = Vector3(-0.65, 1.85, 3.15)
			state.cam_to = Vector3(0.85, 1.78, 2.85)
			state.cam_look = Vector3(0.15, 1.75, -0.85)
			state.cam_look_to = Vector3(0.45, 1.95, -1.65)
			state.fov_from = 37.0
			state.fov_to = 32.0

		"story_blitz_2_statue":
			_setup_lighting(env, key_light, rim_light, Color("#141018"), Color("#2a2230"), 0.018, Color("#a29488"), 0.58, Color("#ffd088"), 1.35, Color("#56f0ff"), 0.88)
			_build_terrain(world_root, Color("#484c56"), false)
			var statue := _spawn_rts(world_root, "propaganda_statue", 2, Vector3(0.0, 0.0, -1.5), 0.25, 1.45)
			_add_explosion_sphere(world_root, fx_items, Vector3(0.2, 0.65, -1.2), Color("#ff8a28"), 3.2)
			for s_i in 3:
				var sk := _spawn_rts(world_root, "rail_skimmer", 1, Vector3(-3.8 + float(s_i) * 2.2, 0.0, 2.8 - float(s_i) * 0.4), -0.35, 1.05)
				if sk:
					actors.append({"node": sk, "vel": Vector3(0.85, 0.0, -0.35), "hover": false, "seed": float(s_i), "fire_at": Vector3(0.0, 1.8, -1.5), "owner": 1})
			state.rig = {"statue": statue}
			state.cam_from = Vector3(-5.8, 2.2, 6.8)
			state.cam_mid = Vector3(-3.2, 2.8, 5.8)
			state.cam_to = Vector3(0.8, 3.4, 5.2)
			state.cam_look = Vector3(0.0, 2.2, -1.5)
			state.cam_look_to = Vector3(0.8, 1.2, -1.5)
			state.fov_from = 39.0
			state.fov_to = 34.0

		# ---------------------------------------------------------------------
		# CUTSCENE 10: "BAR FIGHT & DANGEROUS GAME" (Cantina Brawl + Arden!)
		# ---------------------------------------------------------------------
		"story_brawl_1_shout", "story_cantina_rook":
			_setup_lighting(env, key_light, rim_light, Color("#140c0a"), Color("#2c1a14"), 0.020, Color("#9c8270"), 0.48, Color("#ffbe72"), 1.18, Color("#4ef0ff"), 0.82)
			_build_cantina_ship(world_root, fx_items, false)
			var rook_b1 := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook_b1.root.position = Vector3(-0.92, 0.0, 0.25)
			rook_b1.root.rotation.y = 1.42
			(rook_b1.visor_pivot as Node3D).rotation_degrees.x = -52.0
			var vale_b1 := _build_character(world_root, "vale", 1.34)
			vale_b1.root.position = Vector3(0.95, 0.0, 0.25)
			vale_b1.root.rotation.y = -1.42
			state.rig = {"rook": rook_b1, "vale": vale_b1}
			state.cam_from = Vector3(0.15, 1.82, 2.85)
			state.cam_mid = Vector3(-0.25, 1.88, 2.45)
			state.cam_to = Vector3(0.25, 1.92, 2.15)
			state.cam_look = Vector3(-0.15, 1.85, 0.25)
			state.cam_look_to = Vector3(0.0, 1.88, 0.25)
			state.fov_from = 36.0
			state.fov_to = 31.0

		"story_brawl_2_swing":
			_setup_lighting(env, key_light, rim_light, Color("#160c0a"), Color("#301814"), 0.020, Color("#a0806e"), 0.48, Color("#ffb868"), 1.25, Color("#ff5a48"), 0.92)
			var cant2 := _build_cantina_ship(world_root, fx_items, true)
			var rook_b2 := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook_b2.root.position = Vector3(0.15, 0.0, 0.18)
			rook_b2.root.rotation.y = -1.15
			(rook_b2.visor_pivot as Node3D).rotation_degrees.x = -52.0
			var vale_b2 := _build_character(world_root, "vale", 1.34)
			vale_b2.root.position = Vector3(-1.35, 0.0, 0.45)
			vale_b2.root.rotation.y = 1.25
			state.rig = {"rook": rook_b2, "vale": vale_b2, "cantina": cant2}
			state.cam_from = Vector3(-2.45, 1.38, 2.85)
			state.cam_mid = Vector3(-1.25, 1.55, 2.65)
			state.cam_to = Vector3(0.35, 1.72, 2.55)
			state.cam_look = Vector3(-0.35, 1.52, 0.25)
			state.cam_look_to = Vector3(-0.55, 1.58, 0.30)
			state.fov_from = 39.0
			state.fov_to = 35.0
			state.roll_from = -3.2
			state.roll_to = 2.4

		"story_brawl_3_jukebox_zap":
			_setup_lighting(env, key_light, rim_light, Color("#08121e"), Color("#122842"), 0.022, Color("#789ec0"), 0.48, Color("#7af4ff"), 1.45, Color("#ffb458"), 0.78)
			_build_cantina_ship(world_root, fx_items, true)
			var rook_b3 := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook_b3.root.position = Vector3(0.68, -0.22, 0.18)
			rook_b3.root.rotation = Vector3(0.20, -0.55, 0.0)
			(rook_b3.visor_pivot as Node3D).rotation_degrees.x = -52.0
			var vale_b3 := _build_character(world_root, "vale", 1.34)
			vale_b3.root.position = Vector3(-0.82, 0.0, 0.28)
			vale_b3.root.rotation.y = 1.25
			(vale_b3.cable as Node3D).visible = true
			var zap_bolt := _build_electric_arc(world_root, fx_items, Vector3(-0.18, 1.66, 0.34), Vector3(0.54, 1.62, 0.28))
			state.rig = {"rook": rook_b3, "vale": vale_b3, "zap": zap_bolt}
			state.cam_from = Vector3(-0.35, 1.92, 3.95)
			state.cam_mid = Vector3(0.05, 1.85, 3.55)
			state.cam_to = Vector3(0.35, 1.78, 3.20)
			state.cam_look = Vector3(-0.05, 1.56, 0.24)
			state.cam_look_to = Vector3(0.18, 1.54, 0.24)
			state.fov_from = 36.0
			state.fov_to = 31.0
			state.roll_from = 2.2
			state.roll_to = -1.0

		"story_brawl_4_arden_bridge":
			_setup_lighting(env, key_light, rim_light, Color("#08101c"), Color("#122238"), 0.016, Color("#7ea2c2"), 0.52, Color("#ffdca6"), 1.18, Color("#ff7642"), 0.92)
			_build_bridge_room(world_root, Color("#ff8a48"), fx_items, false)
			var arden_h := _build_character(world_root, "arden", 1.48, true, Color("#56f2ff"))
			arden_h.root.position = Vector3(0.0, 0.92, -0.35)
			arden_h.root.rotation.y = 0.08
			var vale_b4 := _build_character(world_root, "vale", 1.34)
			vale_b4.root.position = Vector3(-1.35, 0.0, 0.75)
			vale_b4.root.rotation.y = 2.25
			var rook_b4 := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook_b4.root.position = Vector3(1.55, 0.0, 0.85)
			rook_b4.root.rotation.y = -2.25
			(rook_b4.visor_pivot as Node3D).rotation_degrees.x = -52.0
			state.rig = {"arden": arden_h, "vale": vale_b4, "rook": rook_b4}
			state.cam_from = Vector3(0.0, 2.35, 4.45)
			state.cam_mid = Vector3(-0.65, 2.22, 3.95)
			state.cam_to = Vector3(0.55, 2.15, 3.55)
			state.cam_look = Vector3(0.0, 1.88, -0.15)
			state.cam_look_to = Vector3(0.0, 1.98, -0.28)
			state.fov_from = 38.0
			state.fov_to = 33.0

		# ---------------------------------------------------------------------
		# DECISION BRANCH #3: CINDERFALL VECTOR (Dilemma, Tunnels, Sky)
		# ---------------------------------------------------------------------
		"story_cinder_dil_1_beachhead":
			_setup_lighting(env, key_light, rim_light, Color("#1a0906"), Color("#3c140c"), 0.022, Color("#9e6c5c"), 0.48, Color("#ff8642"), 1.35, Color("#54e8ff"), 0.78)
			_build_cinderfall_trench_set(world_root, fx_items, true)
			var arden_c := _build_character(world_root, "arden", 1.36)
			arden_c.root.position = Vector3(1.15, 0.0, 0.25)
			arden_c.root.rotation.y = -1.35
			var vale_cc := _build_character(world_root, "vale", 1.34)
			vale_cc.root.position = Vector3(-1.12, 0.0, 0.28)
			vale_cc.root.rotation.y = 1.35
			var rook_cc := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook_cc.root.position = Vector3(-0.05, 0.0, -0.95)
			rook_cc.root.rotation.y = 0.05
			(rook_cc.visor_pivot as Node3D).rotation_degrees.x = -52.0
			state.rig = {"arden": arden_c, "vale": vale_cc, "rook": rook_cc}
			state.cam_from = Vector3(-2.85, 2.45, 4.65)
			state.cam_mid = Vector3(-0.45, 2.25, 4.15)
			state.cam_to = Vector3(1.95, 2.15, 3.75)
			state.cam_look = Vector3(0.0, 1.65, -0.15)
			state.cam_look_to = Vector3(0.0, 1.72, -0.25)
			state.fov_from = 38.0
			state.fov_to = 33.0

		"story_cinder_dil_2_vectors":
			_setup_lighting(env, key_light, rim_light, Color("#180805"), Color("#36120a"), 0.020, Color("#986858"), 0.46, Color("#ff8c48"), 1.28, Color("#58f2ff"), 0.95)
			_build_cinderfall_trench_set(world_root, fx_items, true)
			_build_cinderfall_vector_holo(world_root, fx_items)
			var rook_v2 := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook_v2.root.position = Vector3(-1.25, 0.0, 0.25)
			rook_v2.root.rotation.y = 1.28
			(rook_v2.visor_pivot as Node3D).rotation_degrees.x = -52.0
			var arden_v2 := _build_character(world_root, "arden", 1.36)
			arden_v2.root.position = Vector3(1.25, 0.0, 0.25)
			arden_v2.root.rotation.y = -1.28
			state.rig = {"rook": rook_v2, "arden": arden_v2}
			state.cam_from = Vector3(0.0, 2.38, 3.55)
			state.cam_mid = Vector3(0.25, 2.18, 3.05)
			state.cam_to = Vector3(-0.22, 2.02, 2.65)
			state.cam_look = Vector3(0.0, 1.55, 0.0)
			state.cam_look_to = Vector3(0.0, 1.65, 0.0)
			state.fov_from = 36.0
			state.fov_to = 31.0

		"story_cinder_out_tunnels":
			_setup_lighting(env, key_light, rim_light, Color("#220703"), Color("#4c1206"), 0.022, Color("#b86848"), 0.54, Color("#ff9838"), 1.55, Color("#ffe068"), 1.15)
			_build_terrain(world_root, Color("#3a1812"), true)
			var esc_ram := _spawn_rts(world_root, "rampart_transport", 1, Vector3(-0.6, 1.2, 0.8), -0.35, 1.22)
			if esc_ram:
				_add_thruster_plume(esc_ram)
				actors.append({"node": esc_ram, "vel": Vector3(-0.65, 1.65, 0.85), "hover": true, "seed": 0.3, "fire_at": null})
			# Colossal erupting lava geyser column!
			var lava_mat := Models.mat("cine_lava_geyser", Color("#ff6818"), Color("#ff9c28"), 2.4, 0.0, 0.25)
			var geyser := Node3D.new()
			Models.cyl(geyser, 0.95, 2.45, 7.5, lava_mat, Vector3(0.8, 3.4, -1.8), Vector3(0, 0, -8), 16)
			world_root.add_child(geyser)
			_add_explosion_sphere(world_root, fx_items, Vector3(0.8, 1.5, -1.8), Color("#ff8820"), 4.6)
			state.rig = {"geyser": geyser}
			state.cam_from = Vector3(-5.8, 1.6, 7.8)
			state.cam_mid = Vector3(-3.6, 2.8, 6.8)
			state.cam_to = Vector3(-1.4, 4.2, 5.8)
			state.cam_look = Vector3(0.2, 2.2, -0.8)
			state.cam_look_to = Vector3(-0.8, 4.4, 0.6)
			state.fov_from = 42.0
			state.fov_to = 37.0
			state.roll_from = -3.0
			state.roll_to = 1.8

		"story_cinder_out_sky":
			_setup_lighting(env, key_light, rim_light, Color("#160a10"), Color("#341620"), 0.015, Color("#987882"), 0.56, Color("#ff9c54"), 1.45, Color("#5cf2ff"), 1.05)
			var plat_mat := Models.mat("cine_sky_plat", Color("#2e353e"), Color("#ff5418"), 0.35, 0.45, 0.42)
			var plat := Node3D.new()
			plat.position = Vector3(1.8, 2.6, -3.2)
			plat.rotation_degrees = Vector3(18.0, -24.0, -22.0)
			Models.box(plat, Vector3(5.6, 0.65, 4.2), plat_mat)
			Models.cyl(plat, 0.85, 1.1, 2.2, Models.mat("cine_cool_core", Color("#ff6828"), Color("#ff9a38"), 2.0), Vector3(0, 1.1, 0), Vector3.ZERO, 14)
			world_root.add_child(plat)
			actors.append({"node": plat, "vel": Vector3(0.25, -1.15, -0.15), "hover": false, "seed": 0.1, "fire_at": null})
			_add_explosion_sphere(world_root, fx_items, Vector3(1.8, 3.1, -2.8), Color("#ff8c28"), 4.2)
			for k_i in 3:
				var ks := _spawn_rts(world_root, "kestrel_interceptor", 1, Vector3(-3.6 - float(k_i) * 1.4, 2.2 + float(k_i) * 0.6, 1.4 + float(k_i) * 0.9), -0.45, 1.05)
				if ks:
					_add_thruster_plume(ks)
					actors.append({"node": ks, "vel": Vector3(1.85, 0.25, -0.65), "hover": true, "seed": float(k_i), "fire_at": null})
			for l_i in 2:
				var wyrm := _spawn_rts(world_root, "siphon_wyrm" if RTSData.units.has("siphon_wyrm") else "needlewing", 2, Vector3(3.4 + float(l_i) * 1.8, 1.6 - float(l_i) * 0.4, -1.6), 2.5, 1.15)
				if wyrm:
					actors.append({"node": wyrm, "vel": Vector3(0.15, -1.45, 0.0), "hover": false, "seed": float(l_i), "fire_at": null})
			state.cam_from = Vector3(-6.8, 1.8, 7.6)
			state.cam_mid = Vector3(-4.2, 2.6, 6.4)
			state.cam_to = Vector3(-1.6, 3.2, 5.4)
			state.cam_look = Vector3(1.2, 2.4, -2.4)
			state.cam_look_to = Vector3(1.8, 1.2, -2.8)
			state.fov_from = 41.0
			state.fov_to = 36.0

		# ---------------------------------------------------------------------
		# CUTSCENE 12A: "FIRE AND FURY" (Pre-The Last Charge Speech!)
		# ---------------------------------------------------------------------
		"story_fury_1_dogtags":
			_setup_lighting(env, key_light, rim_light, Color("#1a0907"), Color("#3a140e"), 0.020, Color("#9e7264"), 0.50, Color("#ffa258"), 1.32, Color("#56f4ff"), 1.12)
			_build_cinderfall_trench_set(world_root, fx_items, false)
			_build_assembled_relic_tower(world_root, fx_items, Vector3(1.85, 0.0, -3.45), 1.35)
			var vale_ff := _build_character(world_root, "vale", 1.38)
			vale_ff.root.position = Vector3(-0.35, 0.0, 0.35)
			vale_ff.root.rotation.y = 0.18
			(vale_ff.dogtags as Node3D).visible = true
			state.rig = {"vale": vale_ff}
			state.cam_from = Vector3(-1.35, 1.72, 2.45)
			state.cam_mid = Vector3(-0.45, 1.82, 2.15)
			state.cam_to = Vector3(0.35, 1.88, 1.95)
			state.cam_look = Vector3(-0.15, 1.78, 0.25)
			state.cam_look_to = Vector3(0.15, 1.92, -0.35)
			state.fov_from = 34.0
			state.fov_to = 30.0

		"story_fury_2_speech":
			_setup_lighting(env, key_light, rim_light, Color("#1c0a08"), Color("#3e1610"), 0.020, Color("#a47868"), 0.52, Color("#ffaa5c"), 1.38, Color("#5cf4ff"), 1.05)
			_build_cinderfall_trench_set(world_root, fx_items, false)
			_build_assembled_relic_tower(world_root, fx_items, Vector3(0.0, 0.0, -4.8), 1.45)
			var parapet_m := Models.mat("st_fury_parapet", Color("#2a3138"), Color("#d89828"), 0.2, 0.36, 0.45)
			Models.box(world_root, Vector3(1.85, 0.55, 1.35), parapet_m, Vector3(0.0, 0.275, -1.25))
			var vale_sp := _build_character(world_root, "vale", 1.38)
			vale_sp.root.position = Vector3(0.0, 0.55, -1.25)
			vale_sp.root.rotation.y = 0.0
			(vale_sp.rifle as Node3D).visible = true
			var rook_sp := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook_sp.root.position = Vector3(-1.85, 0.0, 0.55)
			rook_sp.root.rotation.y = 2.65
			(rook_sp.heavy_rifle as Node3D).visible = true
			var rally_xs := [-3.4, -2.1, 2.1, 3.4]
			for r_i in rally_xs.size():
				var u_t := "rifleman" if r_i % 2 == 0 else ("torchguard" if r_i == 1 else "breacher")
				_spawn_rts(world_root, u_t, 1, Vector3(float(rally_xs[r_i]), 0.0, 1.55 + float(r_i % 2) * 0.55), -PI * 0.5, 1.08)
			_spawn_rts(world_root, "atlas_walker", 1, Vector3(3.8, 0.0, -0.8), -2.2, 1.02)
			state.rig = {"vale": vale_sp, "rook": rook_sp}
			state.cam_from = Vector3(-3.65, 1.55, 3.95)
			state.cam_mid = Vector3(0.0, 1.72, 4.15)
			state.cam_to = Vector3(3.55, 1.88, 3.85)
			state.cam_look = Vector3(0.0, 2.05, -1.25)
			state.cam_look_to = Vector3(0.0, 2.15, -1.65)
			state.fov_from = 39.0
			state.fov_to = 35.0

		"story_fury_3_charge":
			_setup_lighting(env, key_light, rim_light, Color("#1e0a06"), Color("#42160c"), 0.018, Color("#a87866"), 0.56, Color("#ffb262"), 1.48, Color("#56f2ff"), 1.15)
			_build_terrain(world_root, Color("#4a2218"), true)
			_build_assembled_relic_tower(world_root, fx_items, Vector3(-6.2, 0.0, 0.0), 1.35)
			var bk := _spawn_rts(world_root, "field_bunker", 1, Vector3(-3.2, 0.0, 1.8), -0.35, 1.05)
			var hw := _spawn_rts(world_root, "howitzer_emplaced", 1, Vector3(-4.6, 0.0, -1.8), -0.25, 1.08)
			var sf := _spawn_rts(world_root, "dreadnought", 1, Vector3(-4.8, 4.4, -2.4), -0.35, 0.85)
			if bk:
				actors.append({"node": bk, "vel": Vector3.ZERO, "hover": false, "seed": 0.1, "fire_at": Vector3(4.8, 0.8, 0.6), "owner": 1})
			if hw:
				actors.append({"node": hw, "vel": Vector3.ZERO, "hover": false, "seed": 0.4, "fire_at": Vector3(5.6, 0.8, -1.2), "owner": 1})
			if sf:
				_add_thruster_plume(sf)
				actors.append({"node": sf, "vel": Vector3(0.35, 0.0, 0.0), "hover": true, "seed": 0.7, "fire_at": Vector3(5.4, 1.0, -0.6), "owner": 1})
			for m_i in 8:
				var mt := "carapace_bulwark" if m_i < 2 else ("bile_crawler" if m_i < 4 else "skitterling")
				var mm := _spawn_rts(world_root, mt, 2, Vector3(4.2 + float(m_i % 4) * 1.6, 0.0, -2.6 + float(m_i / 4) * 2.4), 2.75, 1.05)
				if mm:
					actors.append({"node": mm, "vel": Vector3(-1.45, 0.0, 0.18), "stride": true, "seed": float(m_i), "fire_at": null, "owner": 2})
			state.cam_from = Vector3(-8.8, 3.4, 8.8)
			state.cam_mid = Vector3(-4.2, 5.2, 10.4)
			state.cam_to = Vector3(1.2, 6.8, 11.2)
			state.cam_look = Vector3(0.4, 1.4, -0.2)
			state.cam_look_to = Vector3(0.8, 1.8, -0.4)
			state.fov_from = 38.0
			state.fov_to = 42.0

		# ---------------------------------------------------------------------
		# CUTSCENE 12B: "THE SHOWDOWN & SUNRISE" (Grand Campaign Finale!)
		# ---------------------------------------------------------------------
		"story_end_1_nova":
			_setup_lighting(env, key_light, rim_light, Color("#0c1828"), Color("#18324e"), 0.014, Color("#98c8e8"), 0.65, Color("#fff0b8"), 1.65, Color("#62f8ff"), 1.45)
			_build_terrain(world_root, Color("#4a362e"), false)
			var relic_n := _build_assembled_relic_tower(world_root, fx_items, Vector3(0.0, 0.0, 0.0), 1.65)
			var nova_wave := _build_nova_shockwave(world_root, Color("#6af8ff"))
			state.rig = {"relic": relic_n, "nova_wave": nova_wave}
			state.cam_from = Vector3(-4.2, 2.2, 6.4)
			state.cam_mid = Vector3(-1.2, 4.8, 8.6)
			state.cam_to = Vector3(2.8, 7.6, 10.8)
			state.cam_look = Vector3(0.0, 2.4, 0.0)
			state.cam_look_to = Vector3(0.0, 1.8, 0.0)
			state.fov_from = 38.0
			state.fov_to = 44.0

		"story_end_2_standoff":
			_setup_lighting(env, key_light, rim_light, Color("#180d0b"), Color("#321a16"), 0.024, Color("#98786e"), 0.46, Color("#ffb878"), 1.25, Color("#5ef0ff"), 0.92)
			_build_terrain(world_root, Color("#34221e"), true)
			var rook_end := IntroCrucible3D._build_rook_rig(world_root, fx_items, false, true, true, true)
			rook_end.root.position = Vector3(-0.88, 0.0, 0.18)
			rook_end.root.rotation.y = 1.38
			(rook_end.visor_pivot as Node3D).rotation_degrees.x = -52.0
			(rook_end.heavy_rifle as Node3D).visible = true
			var vale_end := _build_character(world_root, "vale", 1.36)
			vale_end.root.position = Vector3(0.88, 0.0, 0.22)
			vale_end.root.rotation.y = -1.38
			(vale_end.revolver as Node3D).visible = true
			state.rig = {"rook": rook_end, "vale": vale_end}
			state.cam_from = Vector3(0.0, 1.82, 2.65)
			state.cam_mid = Vector3(-0.18, 1.78, 2.25)
			state.cam_to = Vector3(0.18, 1.75, 1.98)
			state.cam_look = Vector3(0.0, 1.76, 0.20)
			state.cam_look_to = Vector3(-0.05, 1.80, 0.20)
			state.fov_from = 34.0
			state.fov_to = 29.0

		"story_end_3_sunrise":
			_setup_lighting(env, key_light, rim_light, Color("#2c1810"), Color("#6e3c22"), 0.015, Color("#d8a882"), 0.68, Color("#ffd28a"), 1.65, Color("#ffe8a8"), 1.25)
			_build_terrain(world_root, Color("#6e4c38"), false)
			# Glowing golden morning sun low on the horizon!
			var sun_mat := StandardMaterial3D.new()
			sun_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			sun_mat.albedo_color = Color("#ffdf8e")
			Models.sph(world_root, 5.2, sun_mat, Vector3(0.0, 5.4, -38.0))
			var starfall_dawn := _spawn_rts(world_root, "dreadnought", 1, Vector3(-2.4, 5.8, -14.5), 0.28, 1.45)
			if starfall_dawn:
				_add_thruster_plume(starfall_dawn)
				actors.append({"node": starfall_dawn, "vel": Vector3(0.32, 0.02, 0.08), "hover": true, "seed": 0.2, "fire_at": null})
			var ram_dawn := _spawn_rts(world_root, "rampart_transport", 1, Vector3(3.6, 1.6, -7.5), 2.45, 1.12)
			if ram_dawn:
				_add_thruster_plume(ram_dawn)
				actors.append({"node": ram_dawn, "vel": Vector3(-0.15, -0.08, 0.12), "hover": true, "seed": 0.8, "fire_at": null})
			var vale_walk := _build_character(world_root, "vale", 1.38)
			vale_walk.root.position = Vector3(0.0, 0.0, 1.65)
			vale_walk.root.rotation.y = PI
			state.rig = {"vale_walk": vale_walk}
			state.cam_from = Vector3(-1.85, 1.55, 5.45)
			state.cam_mid = Vector3(-0.45, 1.85, 6.15)
			state.cam_to = Vector3(1.25, 2.25, 6.85)
			state.cam_look = Vector3(0.0, 1.85, -4.5)
			state.cam_look_to = Vector3(0.0, 2.85, -12.0)
			state.fov_from = 37.0
			state.fov_to = 41.0

		# 3D Hub Armory intro shot (replaces 2D plate!)
		"story_armory_vane":
			_setup_lighting(env, key_light, rim_light, Color("#0a1218"), Color("#162430"), 0.018, Color("#82a0b8"), 0.52, Color("#ffd292"), 1.25, Color("#4ef0ff"), 0.88)
			_build_hangar_bay(world_root, fx_items)
			_spawn_rts(world_root, "warden_walker", 1, Vector3(-2.6, 0.0, -2.4), 0.45, 1.08)
			_spawn_rts(world_root, "rail_skimmer", 1, Vector3(2.8, 0.0, -2.8), -0.45, 1.08)
			var vane_a := _build_character(world_root, "vane", 1.36)
			vane_a.root.position = Vector3(0.35, 0.0, 0.45)
			vane_a.root.rotation.y = -0.25
			state.rig = {"vane": vane_a}
			state.cam_from = Vector3(-2.25, 2.05, 4.15)
			state.cam_mid = Vector3(-0.45, 1.92, 3.55)
			state.cam_to = Vector3(1.25, 1.82, 3.05)
			state.cam_look = Vector3(0.15, 1.65, -0.45)
			state.cam_look_to = Vector3(0.25, 1.72, 0.15)
			state.fov_from = 37.0
			state.fov_to = 32.0

	return state


static func animate_shot(state: Dictionary, _delta: float, progress: float, total_elapsed: float) -> float:
	var shake := 0.0
	var kind := str(state.get("shot_kind", ""))
	var rig: Dictionary = state.get("rig", {})

	# Subtle idle breathing on any character rigs present
	for k in ["vale", "sable", "aster", "lira", "selene", "kael", "voss", "arden", "vane", "vance"]:
		var ch: Dictionary = rig.get(k, {})
		if not ch.is_empty() and ch.has("torso") and is_instance_valid(ch.torso):
			(ch.torso as Node3D).position.y = 0.86 + sin(total_elapsed * 2.4 + float(k.hash() % 7)) * 0.012
			if ch.has("head") and is_instance_valid(ch.head):
				(ch.head as Node3D).rotation.y = sin(total_elapsed * 1.4) * 0.06

	match kind:
		"story_oldtimes_1_enter":
			var rook: Dictionary = rig.get("rook", {})
			if not rook.is_empty():
				var r_root: Node3D = rook.root
				var walk_u := smoothstep(0.0, 0.78, progress)
				r_root.position = Vector3(-2.85, 0.0, 1.55).lerp(Vector3(-1.15, 0.0, 0.25), walk_u)
				var ph := walk_u * PI * 4.0
				var w_amp := 1.0 - smoothstep(0.68, 0.82, progress)
				(rook.leg_l as Node3D).rotation.x = sin(ph) * 0.30 * w_amp
				(rook.leg_r as Node3D).rotation.x = -sin(ph) * 0.30 * w_amp
				if progress > 0.22 and progress < 0.26 or progress > 0.52 and progress < 0.56:
					shake = 0.06

		"story_oldtimes_3_toast":
			var vale3: Dictionary = rig.get("vale", {})
			var rook3: Dictionary = rig.get("rook", {})
			var clink := sin(clampf((progress - 0.18) / 0.56, 0.0, 1.0) * PI)
			if not vale3.is_empty():
				(vale3.arm_r as Node3D).rotation = Vector3(lerpf(-0.55, -1.18, clink), 0.22, 0.0)
			if not rook3.is_empty():
				(rook3.arm_l as Node3D).rotation = Vector3(lerpf(-0.25, -0.95, clink), -0.18, deg_to_rad(-18.0))

		"story_escape_3_bay_dock":
			var ship: Node3D = rig.get("ship")
			if ship and is_instance_valid(ship):
				var land_u := smoothstep(0.0, 0.68, progress)
				ship.position.y = lerpf(2.35, 0.58, land_u)
				if progress > 0.64 and progress < 0.72:
					shake = 0.12

		"story_haven_fall_2_tragedy":
			var lira_i: Dictionary = rig.get("lira_inf", {})
			var vale_t: Dictionary = rig.get("vale", {})
			if not lira_i.is_empty() and is_instance_valid(lira_i.root):
				(lira_i.root as Node3D).position.z = lerpf(-1.95, -1.35, smoothstep(0.0, 0.62, progress))
				(lira_i.arm_r as Node3D).rotation.x = lerpf(-0.45, -1.35, smoothstep(0.0, 0.60, progress))
			if not vale_t.is_empty() and progress > 0.68:
				(vale_t.head as Node3D).rotation.x = lerpf(0.0, 0.32, smoothstep(0.68, 0.92, progress))
			if progress > 0.64 and progress < 0.70:
				shake = 0.12

		"story_ blitz_2_statue", "story_blitz_2_statue":
			var st: Node3D = rig.get("statue")
			if st and is_instance_valid(st):
				var fall_u := smoothstep(0.18, 0.82, progress)
				st.rotation.z = lerpf(0.0, -1.28, fall_u * fall_u)
				if progress > 0.76 and progress < 0.86:
					shake = 0.15

		"story_brawl_2_swing":
			var rook_b2: Dictionary = rig.get("rook", {})
			var vale_b2: Dictionary = rig.get("vale", {})
			if not rook_b2.is_empty():
				var sw := smoothstep(0.15, 0.55, progress)
				(rook_b2.arm_r as Node3D).rotation = Vector3(lerpf(-0.3, -1.45, sw), lerpf(0.5, -0.85, sw), deg_to_rad(25.0))
			if not vale_b2.is_empty():
				var roll_u := smoothstep(0.22, 0.68, progress)
				(vale_b2.root as Node3D).position.x = lerpf(-0.85, -1.65, roll_u)
				(vale_b2.torso as Node3D).rotation.x = sin(roll_u * PI) * 0.45
			if progress > 0.45 and progress < 0.55:
				shake = 0.16

		"story_brawl_3_jukebox_zap":
			var rook_b3: Dictionary = rig.get("rook", {})
			var vale_b3: Dictionary = rig.get("vale", {})
			var zap_n: Node3D = rig.get("zap")
			var hit_u := smoothstep(0.14, 0.32, progress)
			if not vale_b3.is_empty():
				(vale_b3.arm_r as Node3D).rotation = Vector3(lerpf(-0.65, -1.38, hit_u), -0.15, 0.0)
			if not rook_b3.is_empty():
				var jitter := sin(total_elapsed * 52.0) * 0.08 * (1.0 if progress > 0.25 else 0.0)
				(rook_b3.torso as Node3D).rotation = Vector3(-0.18 * hit_u + jitter, jitter, 0.0)
				(rook_b3.root as Node3D).position.y = lerpf(0.0, -0.34, smoothstep(0.28, 0.68, progress))
			if zap_n and is_instance_valid(zap_n):
				zap_n.visible = progress >= 0.24
				zap_n.rotation.z = sin(total_elapsed * 40.0) * 0.25
			if progress > 0.24 and progress < 0.48:
				shake = 0.14

		"story_fury_1_dogtags":
			var vale_ff: Dictionary = rig.get("vale", {})
			if not vale_ff.is_empty():
				var lift := smoothstep(0.10, 0.65, progress)
				(vale_ff.arm_r as Node3D).rotation = Vector3(lerpf(-0.65, -1.12, lift), -0.22, 0.0)

		"story_fury_2_speech":
			var vale_sp: Dictionary = rig.get("vale", {})
			if not vale_sp.is_empty():
				var rally := smoothstep(0.20, 0.72, progress)
				(vale_sp.arm_l as Node3D).rotation = Vector3(lerpf(-0.35, -2.35, rally), 0.0, -0.25)

		"story_end_1_nova":
			var nw: Node3D = rig.get("nova_wave")
			if nw and is_instance_valid(nw):
				var exp_u := smoothstep(0.12, 0.96, progress)
				var s := lerpf(0.6, 26.0, exp_u)
				nw.scale = Vector3(s, 1.0 + exp_u * 2.5, s)
			if progress > 0.16 and progress < 0.35:
				shake = 0.18

		"story_end_2_standoff":
			var rook_e: Dictionary = rig.get("rook", {})
			var vale_e: Dictionary = rig.get("vale", {})
			var block_u := smoothstep(0.45, 0.72, progress)
			if not rook_e.is_empty():
				(rook_e.heavy_rifle as Node3D).rotation_degrees.y = lerpf(-12.0, 26.0, block_u)
			if not vale_e.is_empty():
				(vale_e.arm_r as Node3D).rotation = Vector3(lerpf(-0.55, -1.48, block_u), 0.25, 0.0)
			if progress > 0.66 and progress < 0.74:
				shake = 0.13

		"story_end_3_sunrise":
			var vw: Dictionary = rig.get("vale_walk", {})
			if not vw.is_empty():
				var wu := smoothstep(0.0, 1.0, progress)
				(vw.root as Node3D).position.z = lerpf(2.15, -2.45, wu)
				(vw.root as Node3D).position.y = absf(sin(wu * PI * 6.0)) * 0.05

	return shake


# =============================================================================
# SHARED CHARACTER RIGS & ENVIRONMENT HELPERS
# =============================================================================

static func _setup_lighting(
	env: Environment,
	key_light: DirectionalLight3D,
	rim_light: DirectionalLight3D,
	bg_col: Color,
	fog_col: Color,
	fog_dens: float,
	amb_col: Color,
	amb_energy: float,
	key_col: Color,
	key_energy: float,
	rim_col: Color,
	rim_energy: float
) -> void:
	env.background_mode = Environment.BG_COLOR
	env.background_color = bg_col
	env.fog_enabled = true
	env.fog_light_color = fog_col
	env.fog_density = fog_dens
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = amb_col
	env.ambient_light_energy = amb_energy
	env.glow_enabled = true
	env.glow_intensity = 0.56
	if key_light:
		key_light.rotation_degrees = Vector3(-42.0, -32.0, 0.0)
		key_light.light_color = key_col
		key_light.light_energy = key_energy
	if rim_light:
		rim_light.rotation_degrees = Vector3(-18.0, 146.0, 0.0)
		rim_light.light_color = rim_col
		rim_light.light_energy = rim_energy


static func _build_character(
	world_root: Node3D,
	role: String,
	scale_val: float = 1.32,
	as_hologram: bool = false,
	holo_color: Color = Color("#54f2ff")
) -> Dictionary:
	var root := Node3D.new()
	root.scale = Vector3.ONE * scale_val
	world_root.add_child(root)

	#Front specular fill light so every character reads crisply in gl_compatibility
	var fill := OmniLight3D.new()
	fill.position = Vector3(0.4, 1.95, 1.85)
	fill.light_color = holo_color if as_hologram else Color("#b8d8f0")
	fill.light_energy = 0.65 if as_hologram else 0.42
	fill.omni_range = 4.5
	root.add_child(fill)

	var skin_col := Color("#be9176")
	var hair_col := Color("#261d18")
	var coat_col := Color("#2e4d6c")
	var trim_col := Color("#edb84f")
	var leg_col := Color("#423024")
	var has_beard := false

	match role:
		"vale":
			has_beard = true
			coat_col = Color("#2e4d6c")
			trim_col = Color("#edb84f")
		"sable":
			skin_col = Color("#c89e84")
			hair_col = Color("#1e1614")
			coat_col = Color("#245868")
			trim_col = Color("#5ef0ff")
		"aster":
			skin_col = Color("#cfa890")
			hair_col = Color("#5c646e")
			coat_col = Color("#cfdce4")
			trim_col = Color("#48d8e8")
		"lira":
			skin_col = Color("#d4ab94")
			hair_col = Color("#8c5832")
			coat_col = Color("#c8b89e")
			trim_col = Color("#62e8a4")
		"lira_infested":
			skin_col = Color("#6e7c64")
			hair_col = Color("#2d2230")
			coat_col = Color("#483c4e")
			trim_col = Color("#5eff68")
		"selene":
			skin_col = Color("#7ea6c8")
			hair_col = Color("#1c2c48")
			coat_col = Color("#c89e3c")
			trim_col = Color("#58f4ff")
		"kael":
			skin_col = Color("#7c543c")
			hair_col = Color("#181416")
			coat_col = Color("#2c2238")
			trim_col = Color("#b864ff")
			has_beard = true
		"voss":
			skin_col = Color("#cfa690")
			hair_col = Color("#d8b25c")
			coat_col = Color("#1e2836")
			trim_col = Color("#4af4ff")
		"arden":
			skin_col = Color("#bc8e74")
			hair_col = Color("#747880")
			coat_col = Color("#6c2428")
			trim_col = Color("#f0c258")
			has_beard = true
		"vane":
			skin_col = Color("#b68468")
			hair_col = Color("#584c46")
			coat_col = Color("#6e4c28")
			trim_col = Color("#ff9c38")
			has_beard = true
		"vance":
			skin_col = Color("#caa088")
			hair_col = Color("#342822")
			coat_col = Color("#26364c")
			trim_col = Color("#e03c4c")

	var skin := Models.mat("st_skin_" + role, skin_col, Color.BLACK, 1.0, 0.04, 0.54)
	var hair := Models.mat("st_hair_" + role, hair_col, Color.BLACK, 1.0, 0.06, 0.84)
	var coat := Models.mat("st_coat_" + role, coat_col, coat_col.darkened(0.65), 0.14, 0.28, 0.36)
	var trim := Models.mat("st_trim_" + role, trim_col, trim_col.darkened(0.45), 0.45, 0.40, 0.24)
	var legs_m := Models.mat("st_legs_" + role, leg_col, Color.BLACK, 1.0, 0.18, 0.62)
	var steel := Models.mat("st_steel", Color("#8c9aa6"), Color("#182028"), 0.12, 0.42, 0.26)

	for sx in [-1.0, 1.0]:
		Models.cyl(root, 0.11, 0.095, 0.84, legs_m, Vector3(sx * 0.14, 0.42, 0.0), Vector3.ZERO, 12)
		Models.box(root, Vector3(0.17, 0.14, 0.27), hair, Vector3(sx * 0.14, 0.07, 0.04))
	Models.sph(root, 0.215, legs_m, Vector3(0.0, 0.86, 0.0), Vector3(1.14, 0.70, 0.84), 14)
	Models.cyl(root, 0.208, 0.218, 0.09, trim, Vector3(0.0, 0.93, 0.0), Vector3.ZERO, 14)

	var torso := Node3D.new()
	torso.position = Vector3(0, 0.86, 0)
	root.add_child(torso)
	Models.box(torso, Vector3(0.50, 0.52, 0.28), coat, Vector3(0, 0.28, 0))
	Models.box(torso, Vector3(0.20, 0.18, 0.30), trim, Vector3(0, 0.39, 0))
	for sx in [-1.0, 1.0]:
		Models.sph(torso, 0.155, coat, Vector3(sx * 0.28, 0.45, 0.0), Vector3(1.05, 0.95, 1.05), 14)
		Models.box(torso, Vector3(0.09, 0.04, 0.22), trim, Vector3(sx * 0.27, 0.55, 0.0))

	if role == "lira_infested":
		# Mutated glowing Gnarl Brood carapace spines erupting from shoulders & back!
		for sp_i in 5:
			var ang := float(sp_i - 2) * 22.0
			Models.cone(torso, 0.065, 0.42, trim, Vector3(float(sp_i - 2) * 0.11, 0.58, -0.14), Vector3(-35.0, 0.0, ang), 8)

	var head := Node3D.new()
	head.position = Vector3(0, 0.66, 0.02)
	torso.add_child(head)
	Models.cyl(head, 0.088, 0.102, 0.14, skin, Vector3(0, -0.08, 0), Vector3.ZERO, 12)
	Models.sph(head, 0.156, skin, Vector3(0, 0.03, 0), Vector3(0.90, 1.06, 1.0), 18)
	Models.sph(head, 0.162, hair, Vector3(0, 0.072, -0.024), Vector3(0.92, 0.92, 1.0), 16)
	Models.box(head, Vector3(0.032, 0.064, 0.052), skin, Vector3(0, 0.005, 0.152), Vector3(-14, 0, 0))

	if has_beard:
		Models.box(head, Vector3(0.195, 0.082, 0.16), hair, Vector3(0, -0.065, 0.046))
		Models.box(head, Vector3(0.082, 0.022, 0.04), hair, Vector3(0, -0.038, 0.150))
	if role == "kael":
		for d_i in 5:
			Models.cyl(head, 0.024, 0.018, 0.28, hair, Vector3(float(d_i - 2) * 0.055, -0.04, -0.14), Vector3(18, 0, 0), 8)
	if role == "selene":
		Models.ring(head, 0.19, 0.24, trim, Vector3(0, 0.14, -0.04), Vector3(65, 0, 0))
	if role == "voss":
		Models.box(head, Vector3(0.24, 0.042, 0.08), trim, Vector3(0, 0.032, 0.135))

	var eye_col := Color("#b868ff") if role == "kael" else (Color("#5eff68") if role == "lira_infested" else Color("#5ef4ff") if role == "selene" else Color("#cfd8e0"))
	var eye_mat := Models.mat("st_eye_" + role, eye_col, eye_col, 1.2 if role in ["kael", "lira_infested", "selene"] else 0.0)
	for sx in [-1.0, 1.0]:
		Models.box(head, Vector3(0.068, 0.016, 0.030), hair, Vector3(sx * 0.048, 0.046, 0.154), Vector3(0, 0, -sx * 8.0))
		Models.box(head, Vector3(0.030, 0.010, 0.012), eye_mat, Vector3(sx * 0.046, 0.024, 0.146))

	var arm_l := Node3D.new()
	arm_l.position = Vector3(-0.30, 0.45, 0.0)
	torso.add_child(arm_l)
	Models.cyl(arm_l, 0.084, 0.072, 0.42, coat, Vector3(0, -0.20, 0.06), Vector3(-22, 0, 0), 12)
	Models.sph(arm_l, 0.065, skin, Vector3(0, -0.39, 0.15))

	var arm_r := Node3D.new()
	arm_r.position = Vector3(0.30, 0.45, 0.0)
	torso.add_child(arm_r)
	Models.cyl(arm_r, 0.084, 0.072, 0.42, coat, Vector3(0, -0.20, 0.08), Vector3(-28, 0, 0), 12)
	var hand_r := Node3D.new()
	hand_r.position = Vector3(0, -0.39, 0.19)
	arm_r.add_child(hand_r)
	Models.sph(hand_r, 0.065, skin, Vector3.ZERO)

	# Optional hand props (hidden unless enabled by the shot!)
	var glass := Node3D.new()
	glass.visible = false
	hand_r.add_child(glass)
	Models.cyl(glass, 0.044, 0.038, 0.09, Models.mat("st_whiskey", Color("#e08419"), Color("#ff9d26"), 1.0, 0.2, 0.15, 0.88), Vector3(0, 0.03, 0.05), Vector3.ZERO, 12)

	var revolver := Node3D.new()
	revolver.visible = false
	hand_r.add_child(revolver)
	Models.cyl(revolver, 0.020, 0.022, 0.22, steel, Vector3(0, 0.03, 0.14), Vector3(90, 0, 0), 10)

	var rifle := Node3D.new()
	rifle.visible = false
	rifle.rotation_degrees = Vector3(10.0, -28.0, 0.0)
	hand_r.add_child(rifle)
	Models.box(rifle, Vector3(0.045, 0.085, 0.36), coat, Vector3(0, 0.01, 0.10))
	Models.cyl(rifle, 0.015, 0.016, 0.30, steel, Vector3(0, 0.03, 0.36), Vector3(90, 0, 0), 10)

	var knife := Node3D.new()
	knife.visible = false
	hand_r.add_child(knife)
	Models.box(knife, Vector3(0.024, 0.045, 0.26), trim, Vector3(0, 0.02, 0.16))

	var cable := Node3D.new()
	cable.visible = false
	hand_r.add_child(cable)
	Models.cyl(cable, 0.026, 0.026, 0.65, Models.mat("jb_cable", Color("#22d8ff"), Color("#18a8f0"), 1.6), Vector3(0.12, 0.02, 0.26), Vector3(82, 24, 0), 10)

	var dogtags := Node3D.new()
	dogtags.visible = false
	hand_r.add_child(dogtags)
	Models.box(dogtags, Vector3(0.036, 0.062, 0.010), steel, Vector3(0.0, -0.08, 0.06), Vector3(0, 18, 8))
	Models.box(dogtags, Vector3(0.036, 0.062, 0.010), steel, Vector3(0.018, -0.095, 0.068), Vector3(0, -14, -6))

	if as_hologram:
		var hmat := StandardMaterial3D.new()
		hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hmat.albedo_color = Color(holo_color.r, holo_color.g, holo_color.b, 0.72)
		for mi in root.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = hmat
		Models.ring(world_root, 0.78, 0.94, hmat, root.position + Vector3(0, 0.04, 0))

	return {
		"root": root,
		"torso": torso,
		"head": head,
		"arm_l": arm_l,
		"arm_r": arm_r,
		"glass": glass,
		"revolver": revolver,
		"rifle": rifle,
		"knife": knife,
		"cable": cable,
		"dogtags": dogtags,
	}


static func _spawn_rts(world_root: Node3D, uid: String, owner_id: int, pos: Vector3, yaw: float, scl: float) -> Node3D:
	if not RTSData.units.has(uid) and uid not in Models.BAKED_MODELS:
		return null
	var m: Node3D = Models.build(uid, owner_id)
	if m == null:
		return null
	m.position = pos
	m.rotation.y = yaw
	m.scale = Vector3.ONE * scl
	world_root.add_child(m)
	return m


static func _add_thruster_plume(ship: Node3D) -> void:
	var cone := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.05
	cyl.bottom_radius = 0.36
	cyl.height = 1.45
	cone.mesh = cyl
	cone.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	cone.position = Vector3(-1.3, 0.35, 0.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.36, 0.94, 1.0, 0.85)
	cone.material_override = mat
	ship.add_child(cone)


static func _add_laser_beam(world_root: Node3D, p0: Vector3, p1: Vector3, col: Color) -> void:
	var d := p1 - p0
	var len := d.length()
	if len < 0.05:
		return
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.14
	cm.bottom_radius = 0.20
	cm.height = len
	mi.mesh = cm
	mi.position = (p0 + p1) * 0.5
	mi.look_at_from_position(mi.position, p1, Vector3.UP)
	mi.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(col.r, col.g, col.b, 0.90)
	mi.material_override = mat
	world_root.add_child(mi)


static func _add_explosion_sphere(world_root: Node3D, fx_items: Array[Dictionary], pos: Vector3, col: Color, max_scl: float) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.55
	sm.height = 1.1
	mi.mesh = sm
	mi.position = pos
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(col.r, col.g, col.b, 0.88)
	mi.material_override = mat
	world_root.add_child(mi)
	fx_items.append({"kind": "expand_ring", "node": mi, "mat": mat, "life": 1.35, "max_life": 1.35, "max_scale": max_scl})


static func _add_omni_fx(world_root: Node3D, fx_items: Array[Dictionary], pos: Vector3, col: Color, energy: float, rng: float, speed: float) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	world_root.add_child(l)
	if speed > 0.0:
		fx_items.append({"kind": "pulse_light", "node": l, "base": energy, "speed": speed})


static func _build_terrain(world_root: Node3D, tint: Color, volcanic_lava: bool) -> void:
	var gmat := Models.mat("st_terr_" + str(tint.to_html()), tint, Color("#ff3b08") if volcanic_lava else Color.BLACK, 0.28 if volcanic_lava else 0.0, 0.08, 0.90)
	Models.box(world_root, Vector3(90.0, 0.2, 90.0), gmat, Vector3(0.0, -0.1, 0.0))
	var cliff_m := Models.mat("st_cliff_" + str(tint.to_html()), tint.darkened(0.35), Color.BLACK, 1.0, 0.05, 0.94)
	for c in [
		[Vector3(24.0, 5.5, 6.0), Vector3(-22.5, 2.4, -21.0), 0.22],
		[Vector3(26.0, 6.8, 6.5), Vector3(23.5, 2.8, -22.0), -0.25],
		[Vector3(18.0, 4.2, 5.0), Vector3(22.0, 1.8, -12.0), -0.48],
	]:
		Models.box(world_root, c[0], cliff_m, c[1], Vector3(0, rad_to_deg(float(c[2])), 0))
	if volcanic_lava:
		var lava_m := Models.mat("st_lava_riv", Color("#ff5c14"), Color("#ff8a24"), 2.1, 0.0, 0.25)
		Models.box(world_root, Vector3(36.0, 0.08, 2.6), lava_m, Vector3(0.0, 0.02, -6.4), Vector3(0, 8, 0))


static func _build_saloon_room(world_root: Node3D, fx_items: Array[Dictionary], shattered_tv: bool) -> Dictionary:
	var sal := IntroCrucible3D._build_saloon_set(world_root, "saloon_4_badge" if shattered_tv else "saloon_1_whiskey", fx_items)
	if sal.has("vale") and sal.vale is Dictionary and sal.vale.has("root") and is_instance_valid(sal.vale.root):
		(sal.vale.root as Node3D).visible = false
	return sal


static func _build_booth_table_with_relic_holo(world_root: Node3D, fx_items: Array[Dictionary]) -> Node3D:
	var oak := Models.mat("st_booth_oak", Color("#4a2d1b"), Color.BLACK, 1.0, 0.18, 0.62)
	var holo := Models.mat("st_relic_holo", Color("#52f4ff"), Color("#24c4f0"), 2.1, 0.0, 0.2)
	Models.cyl(world_root, 0.68, 0.68, 0.08, oak, Vector3(0.0, 1.02, 0.24), Vector3.ZERO, 18)
	Models.cyl(world_root, 0.12, 0.28, 1.00, oak, Vector3(0.0, 0.50, 0.24), Vector3.ZERO, 12)
	var relic := Node3D.new()
	relic.position = Vector3(0.0, 1.42, 0.24)
	Models.cone(relic, 0.18, 0.44, holo, Vector3(0, 0.14, 0), Vector3.ZERO, 6)
	Models.cone(relic, 0.18, 0.32, holo, Vector3(0, -0.18, 0), Vector3(180, 0, 0), 6)
	Models.ring(relic, 0.28, 0.34, holo, Vector3.ZERO, Vector3(24, 0, 18))
	world_root.add_child(relic)
	fx_items.append({"kind": "spin_holo", "node": relic, "speed": 1.25})
	_add_omni_fx(world_root, fx_items, Vector3(0.0, 1.48, 0.24), Color("#4ef2ff"), 1.35, 4.8, 3.2)
	return relic


static func _build_bridge_room(world_root: Node3D, viewport_tint: Color, fx_items: Array[Dictionary], show_arc_planets: bool) -> Node3D:
	var deck := Models.mat("st_br_deck", Color("#1b2634"), Color.BLACK, 1.0, 0.32, 0.48)
	var rib := Models.mat("st_br_rib", Color("#2a3a4c"), Color.BLACK, 1.0, 0.38, 0.36)
	var cyan := Models.mat("st_br_cyan", Color("#4af2ff"), Color("#1cb8e8"), 1.9, 0.0, 0.2)
	var planet_m := Models.mat("st_br_planet", viewport_tint.darkened(0.18), viewport_tint, 0.55, 0.1, 0.65)

	Models.box(world_root, Vector3(24.0, 0.2, 18.0), deck, Vector3(0, -0.1, 0))
	# Forward starship viewport ribs & 3D planet outside the glass!
	Models.sph(world_root, 4.6, planet_m, Vector3(0.0, 3.8, -16.5))
	for rx in [-5.2, -2.6, 0.0, 2.6, 5.2]:
		Models.box(world_root, Vector3(0.28, 6.8, 0.36), rib, Vector3(rx, 3.2, -6.8), Vector3(14, 0, 0))
	Models.box(world_root, Vector3(16.0, 0.55, 0.6), rib, Vector3(0.0, 0.35, -6.2))

	# Central Circular Holo Star Map Table
	var table := Node3D.new()
	table.position = Vector3(0.0, 0.0, -0.35)
	world_root.add_child(table)
	Models.cyl(table, 1.35, 1.58, 0.88, rib, Vector3(0, 0.44, 0), Vector3.ZERO, 24)
	Models.ring(table, 1.08, 1.28, cyan, Vector3(0, 0.90, 0))
	_add_omni_fx(world_root, fx_items, Vector3(0.0, 1.65, -0.35), Color("#4af2ff"), 1.35, 6.5, 2.5)

	if show_arc_planets:
		var arc_root := Node3D.new()
		arc_root.position = Vector3(0, 1.38, 0)
		table.add_child(arc_root)
		var cols := [Color("#6cf49a"), Color("#ff7c48"), Color("#58f0ff"), Color("#ffd264")]
		for i in 4:
			var a := float(i) * TAU * 0.25 + 0.4
			var pm := Models.mat("st_arc_p" + str(i), cols[i], cols[i], 1.4)
			Models.sph(arc_root, 0.18, pm, Vector3(cos(a) * 0.72, 0.08 * float(i % 2), sin(a) * 0.72))
		fx_items.append({"kind": "spin_holo", "node": arc_root, "speed": 0.65})

	return table


static func _build_cantina_ship(world_root: Node3D, fx_items: Array[Dictionary], smashed_table: bool) -> Node3D:
	var deck := Models.mat("st_cant_deck", Color("#221b18"), Color.BLACK, 1.0, 0.24, 0.58)
	var wall := Models.mat("st_cant_wall", Color("#2c2320"), Color.BLACK, 1.0, 0.30, 0.52)
	var oak := Models.mat("st_cant_oak", Color("#4e311e"), Color.BLACK, 1.0, 0.20, 0.52)
	var neon_c := Models.mat("st_cant_cyn", Color("#4af2ff"), Color("#1cb8e8"), 2.0)
	var neon_a := Models.mat("st_cant_amb", Color("#ffbe4c"), Color("#e08818"), 1.9)

	Models.box(world_root, Vector3(22.0, 0.2, 16.0), deck, Vector3(0, -0.1, 0))
	Models.box(world_root, Vector3(18.0, 6.2, 0.5), wall, Vector3(0, 3.1, -4.8))
	# Back bar + glowing Bloodlines Jukebox on left!
	Models.box(world_root, Vector3(5.8, 1.12, 0.9), oak, Vector3(1.2, 0.56, -2.8))
	var jb := Node3D.new()
	jb.position = Vector3(-2.45, 0.0, -1.65)
	jb.rotation_degrees.y = 28.0
	Models.box(jb, Vector3(1.18, 2.25, 0.78), oak, Vector3(0, 1.12, 0))
	Models.cyl(jb, 0.56, 0.56, 0.76, neon_a, Vector3(0, 2.22, 0), Vector3(90, 0, 0), 16)
	Models.box(jb, Vector3(0.78, 0.92, 0.82), neon_c, Vector3(0, 1.25, 0))
	world_root.add_child(jb)
	_add_omni_fx(world_root, fx_items, Vector3(-2.1, 1.8, -1.2), Color("#4af2ff"), 1.25, 6.2, 0.0)

	if smashed_table:
		for s_i in 4:
			Models.box(world_root, Vector3(0.48, 0.07, 0.28), oak, Vector3(-0.35 + float(s_i) * 0.28, 0.08, 0.55 + float(s_i % 2) * 0.25), Vector3(12, float(s_i) * 35.0, -18))
	else:
		Models.cyl(world_root, 0.62, 0.62, 0.08, oak, Vector3(-0.15, 0.96, 0.35), Vector3.ZERO, 16)
		Models.cyl(world_root, 0.10, 0.24, 0.94, oak, Vector3(-0.15, 0.47, 0.35), Vector3.ZERO, 12)
	return jb


static func _build_electric_arc(world_root: Node3D, fx_items: Array[Dictionary], p0: Vector3, p1: Vector3) -> Node3D:
	var arc_root := Node3D.new()
	world_root.add_child(arc_root)
	var arc_m := StandardMaterial3D.new()
	arc_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arc_m.albedo_color = Color("#7cf8ff")
	var prev := p0
	for i in range(1, 6):
		var t := float(i) / 5.0
		var pt := p0.lerp(p1, t) + Vector3(0, (0.11 if i % 2 == 1 else -0.09) * (1.0 if i < 5 else 0.0), 0.07 if i % 2 == 0 else -0.06)
		var d := pt - prev
		var seg := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.036
		cm.bottom_radius = 0.036
		cm.height = d.length()
		seg.mesh = cm
		seg.position = (prev + pt) * 0.5
		seg.look_at_from_position(seg.position, pt, Vector3.UP)
		seg.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		seg.material_override = arc_m
		arc_root.add_child(seg)
		prev = pt
	_add_omni_fx(world_root, fx_items, p1, Color("#56f4ff"), 2.8, 5.5, 18.0)
	return arc_root


static func _build_lab_room(world_root: Node3D, red_alert: bool, relic_count: int, fx_items: Array[Dictionary]) -> void:
	var deck := Models.mat("st_lab_deck", Color("#162430"), Color.BLACK, 1.0, 0.32, 0.44)
	var wall := Models.mat("st_lab_wall", Color("#1d2e3c"), Color.BLACK, 1.0, 0.36, 0.42)
	var glass := Models.mat("st_lab_glass", Color("#3cf298") if red_alert else Color("#4af2ff"), Color("#28c878") if red_alert else Color("#1cb8e8"), 0.55, 0.2, 0.15, 0.36)
	var crys := Models.mat("st_lab_relic", Color("#5ef4ff"), Color("#28c8f5"), 2.0)

	Models.box(world_root, Vector3(22.0, 0.2, 18.0), deck, Vector3(0, -0.1, 0))
	Models.box(world_root, Vector3(18.0, 6.4, 0.5), wall, Vector3(0, 3.2, -5.2))
	# Central Quarantine Biostasis Chamber
	Models.cyl(world_root, 1.15, 1.25, 0.28, wall, Vector3(0.0, 0.14, -1.85), Vector3.ZERO, 22)
	Models.cyl(world_root, 1.05, 1.05, 2.85, glass, Vector3(0.0, 1.65, -1.85), Vector3.ZERO, 22)
	Models.cyl(world_root, 1.18, 1.12, 0.28, wall, Vector3(0.0, 3.15, -1.85), Vector3.ZERO, 22)
	# Right Relic Containment Pedestal
	var rel_root := Node3D.new()
	rel_root.position = Vector3(2.85, 1.55, -1.65)
	for r_i in maxi(1, relic_count):
		Models.box(rel_root, Vector3(0.28, 0.38, 0.28), crys, Vector3(0, float(r_i - 1) * 0.44, 0), Vector3(0, float(r_i) * 28.0, 0))
	world_root.add_child(rel_root)
	fx_items.append({"kind": "spin_holo", "node": rel_root, "speed": 0.9})
	if red_alert:
		_add_omni_fx(world_root, fx_items, Vector3(0.0, 3.4, -0.8), Color("#ff2e38"), 2.4, 8.5, 5.5)


static func _build_memory_crystal_pedestal(world_root: Node3D, fx_items: Array[Dictionary], pos: Vector3) -> Node3D:
	var steel := Models.mat("st_mc_steel", Color("#223240"), Color.BLACK, 1.0, 0.38, 0.38)
	var violet := Models.mat("st_mc_vio", Color("#b87eff"), Color("#8842f5"), 2.1)
	var cyan := Models.mat("st_mc_cyn", Color("#54f4ff"), Color("#22c4f0"), 1.9)
	Models.cyl(world_root, 0.58, 0.72, 0.96, steel, pos + Vector3(0, 0.48, 0), Vector3.ZERO, 18)
	var c := Node3D.new()
	c.position = pos + Vector3(0, 1.52, 0)
	Models.cone(c, 0.24, 0.56, violet, Vector3(0, 0.18, 0), Vector3.ZERO, 6)
	Models.cone(c, 0.24, 0.42, cyan, Vector3(0, -0.22, 0), Vector3(180, 0, 0), 6)
	world_root.add_child(c)
	fx_items.append({"kind": "spin_holo", "node": c, "speed": 1.15})
	_add_omni_fx(world_root, fx_items, c.position, Color("#9c78ff"), 1.55, 5.5, 3.2)
	return c


static func _build_hangar_bay(world_root: Node3D, _fx_items: Array[Dictionary]) -> Node3D:
	var deck := Models.mat("st_hg_deck", Color("#1e2832"), Color.BLACK, 1.0, 0.30, 0.52)
	var steel := Models.mat("st_hg_steel", Color("#2a3846"), Color.BLACK, 1.0, 0.38, 0.38)
	var hazard := Models.mat("st_hg_haz", Color("#dba228"), Color("#7a520c"), 0.45, 0.25, 0.48)
	var root := Node3D.new()
	world_root.add_child(root)
	Models.box(root, Vector3(28.0, 0.2, 22.0), deck, Vector3(0, -0.1, 0))
	Models.ring(root, 2.4, 2.75, hazard, Vector3(0, 0.03, -1.2))
	for rx in [-5.8, 5.8]:
		Models.box(root, Vector3(0.65, 6.8, 0.85), steel, Vector3(rx, 3.4, -4.5))
	Models.box(root, Vector3(12.4, 0.65, 0.85), steel, Vector3(0, 6.4, -4.5))
	return root


static func _build_frn_studio_3d(world_root: Node3D, fx_items: Array[Dictionary]) -> void:
	var floor_m := Models.mat("st_frn_fl", Color("#141c28"), Color.BLACK, 1.0, 0.38, 0.32)
	var desk_m := Models.mat("st_frn_dsk", Color("#223248"), Color("#e03848"), 0.25, 0.35, 0.34)
	var scr_hijack := Models.mat("st_frn_scr", Color("#183c4e"), Color("#4ef2ff"), 1.65)
	var alert_red := Models.mat("st_frn_red", Color("#ff4652"), Color("#e02432"), 2.0)

	Models.box(world_root, Vector3(20.0, 0.2, 16.0), floor_m, Vector3(0, -0.1, 0))
	Models.cyl(world_root, 1.45, 1.55, 0.95, desk_m, Vector3(-0.45, 0.48, 0.45), Vector3.ZERO, 20)
	# Giant curved FRN studio wall screen hijacked by Vale's Dawn Reach evidence!
	Models.box(world_root, Vector3(6.4, 2.8, 0.22), scr_hijack, Vector3(0.45, 2.35, -2.45), Vector3(0, -8, 0))
	Models.box(world_root, Vector3(6.4, 0.34, 0.26), alert_red, Vector3(0.45, 3.55, -2.42), Vector3(0, -8, 0))
	Models.box(world_root, Vector3(6.4, 0.30, 0.26), alert_red, Vector3(0.45, 1.12, -2.42), Vector3(0, -8, 0))
	_add_omni_fx(world_root, fx_items, Vector3(0.45, 2.35, -1.65), Color("#4ef2ff"), 1.55, 6.8, 4.5)


static func _build_cinderfall_trench_set(world_root: Node3D, _fx_items: Array[Dictionary], include_table: bool) -> void:
	_build_terrain(world_root, Color("#3e2018"), true)
	var steel := Models.mat("st_cf_steel", Color("#282e34"), Color.BLACK, 1.0, 0.36, 0.46)
	var hazard := Models.mat("st_cf_haz", Color("#d89a28"), Color("#6e480c"), 0.35, 0.25, 0.5)
	for side in [-1.0, 1.0]:
		Models.box(world_root, Vector3(3.6, 1.15, 0.55), steel, Vector3(side * 3.2, 0.56, -2.4), Vector3(0, -side * 16.0, 0))
		Models.box(world_root, Vector3(3.4, 0.14, 0.58), hazard, Vector3(side * 3.2, 1.08, -2.4), Vector3(0, -side * 16.0, 0))
	_spawn_rts(world_root, "howitzer_emplaced", 1, Vector3(-4.8, 0.0, -4.2), 0.35, 1.02)
	if include_table:
		Models.cyl(world_root, 0.95, 1.12, 0.92, steel, Vector3(0.0, 0.46, 0.18), Vector3.ZERO, 18)


static func _build_cinderfall_vector_holo(world_root: Node3D, fx_items: Array[Dictionary]) -> void:
	var holo_red := Models.mat("st_vec_red", Color("#ff5c38"), Color("#e83818"), 2.0)
	var holo_cyn := Models.mat("st_vec_cyn", Color("#52f4ff"), Color("#22c4f0"), 2.0)
	var root := Node3D.new()
	root.position = Vector3(0.0, 1.38, 0.18)
	# Left hologram: subterranean magma tunnels; Right hologram: orbital sky platform
	Models.cyl(root, 0.22, 0.34, 0.42, holo_red, Vector3(-0.42, -0.10, 0.0), Vector3(0, 0, 18), 10)
	Models.box(root, Vector3(0.48, 0.12, 0.38), holo_cyn, Vector3(0.42, 0.24, 0.0), Vector3(12, 22, -8))
	Models.ring(root, 0.68, 0.78, holo_cyn, Vector3(0, -0.36, 0))
	world_root.add_child(root)
	fx_items.append({"kind": "spin_holo", "node": root, "speed": 0.75})
	_add_omni_fx(world_root, fx_items, root.position, Color("#52f4ff"), 1.45, 5.2, 3.0)


static func _build_assembled_relic_tower(world_root: Node3D, fx_items: Array[Dictionary], pos: Vector3, scl: float) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.scale = Vector3.ONE * scl
	world_root.add_child(root)
	var base_m := Models.mat("st_rel_base", Color("#263442"), Color.BLACK, 1.0, 0.42, 0.38)
	var gold_m := Models.mat("st_rel_gold", Color("#f0c254"), Color("#8c6414"), 0.55, 0.48, 0.22)
	var core_m := Models.mat("st_rel_core", Color("#64f8ff"), Color("#28d4ff"), 2.4)
	Models.cyl(root, 1.15, 1.45, 0.65, base_m, Vector3(0, 0.32, 0), Vector3.ZERO, 20)
	var spire := Node3D.new()
	spire.position = Vector3(0, 2.05, 0)
	for i in 5:
		var y_off := float(i - 2) * 0.52
		Models.cone(spire, 0.34 - absf(float(i - 2)) * 0.05, 0.46, core_m, Vector3(0, y_off, 0), Vector3(0, float(i) * 36.0, 0), 6)
		Models.ring(spire, 0.42, 0.50, gold_m, Vector3(0, y_off, 0), Vector3(18.0 * float(i % 2), float(i) * 30.0, 0))
	root.add_child(spire)
	fx_items.append({"kind": "spin_holo", "node": spire, "speed": 1.35})
	_add_omni_fx(world_root, fx_items, pos + Vector3(0, 2.4 * scl, 0), Color("#62f8ff"), 2.4, 11.0, 4.2)
	return root


static func _build_nova_shockwave(world_root: Node3D, col: Color) -> Node3D:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.82
	torus.outer_radius = 1.05
	mi.mesh = torus
	mi.position = Vector3(0.0, 1.25, 0.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(col.r, col.g, col.b, 0.88)
	mi.material_override = mat
	world_root.add_child(mi)
	return mi
