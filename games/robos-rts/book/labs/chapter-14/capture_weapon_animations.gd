extends SceneTree

var sim: Node
var world: Node
var battle: Node
var output := ""
var proof: Dictionary = {}
var failures: Array[String] = []
var selected: Array[int] = []
var source_tag := 0
var launched := 0
var weapon: Dictionary

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			output = arg.trim_prefix("--capture-dir=")
	if DisplayServer.get_name() == "headless" or output.is_empty():
		printerr("Use a graphical Godot run and supply --capture-dir with an absolute path.")
		quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		printerr("Cannot create capture directory: ", output)
		quit(1)
		return
	await process_frame
	sim = root.get_node("SimEngine")
	sim.startup_complete = true
	sim.rts_mode = "human"
	sim.weapon_attack.connect(_on_shot)
	battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	battle.match_menu.edge_scroll = false
	battle.set_process(false)
	battle.banner_ttl = 0.0
	world = battle.world_3d
	await process_frame
	await _blade()
	await _rifle()
	await _flame()
	await _sentry()
	var f := FileAccess.open(output.path_join("checkpoints.json"), FileAccess.WRITE)
	if f == null:
		printerr("Cannot write checkpoints.json.")
		quit(1)
		return
	f.store_string(JSON.stringify(proof, "  "))
	f.close()
	print("Evidence: ", output, ", failures: ", failures)
	quit(1 if not failures.is_empty() else 0)

func _spawn(id: String, kind: String, owner: int, x: float, y: float) -> Dictionary:
	return {"id": id, "type": kind, "owner": owner, "x": x, "y": y}

func _setup(label: String, faction: String, entries: Array, focus: Vector2) -> Dictionary:
	var result: Dictionary = sim.load_scenario_dict({
		"name": label, "seed": 42, "paused": true, "decor": false, "fog_of_war": false,
		"map": {"width": 72, "height": 60},
		"players": {"1": {"faction": faction}, "2": {"faction": "humans"}}, "units": entries
	})
	_check(result.ok, label + " fixture loaded")
	battle._focus_camera(focus, 28)
	var units: Dictionary = {}
	for unit: Dictionary in sim.units.values():
		units[unit.id] = unit
		if unit.owner == 2:
			unit.hold_fire = true
			unit.facing = PI
	source_tag = int(units.actor.tag)
	launched = 0
	weapon = {}
	_sync(0.0)
	return units

func _begin(units: Dictionary) -> void:
	var a: Dictionary = units.actor
	var target: Dictionary = units.target
	_check(sim.issue_command([a.tag], "attack_target", target.pos, target.tag).ok, "Attack target accepted")

func _sync(delta: float) -> void:
	sim.paused = false
	world.sync_3d_entities(selected, delta)
	sim.paused = true

func _step() -> void:
	sim.paused = false
	sim.step_ticks(1)
	world.sync_3d_entities(selected, sim.TICK_DT)
	sim.paused = true

func _until_shot() -> bool:
	for _tick in 48:
		if launched > 0:
			return true
		_step()
	_check(false, "Expected to see the first weapon event")
	return false

func _blade() -> void:
	var u := _setup("Sunblade sweep", "aliens", [
		_spawn("actor", "sunblade", 1, 34, 30), _spawn("target", "pioneer", 2, 36.9, 30)
	], Vector2(35, 30))
	var actor: Node3D = world.unit_nodes[source_tag]
	var rig: Dictionary = actor.get_meta("blade_rig", {})
	_check(not rig.is_empty(), "Sunblade uses the live blade rig")
	await _capture("blade-ready", u)
	_begin(u)
	for _tick in 4:
		_step()
	_check(u.actor.attack_state == "windup" and launched == 0, "Coil before the hit")
	await _capture("blade-coil", u)
	if not _until_shot():
		return
	_sync(0.047)
	_check(rig.has("trail") and rig.trail.visible and not rig.samples.is_empty(), "The live swing emits a fan")
	await _capture("blade-sweep", u)
	_sync(0.235)
	await _capture("blade-recover", u)

func _rifle() -> void:
	var u := _setup("R-9 Carbine", "humans", [
		_spawn("actor", "rifleman", 1, 32, 30), _spawn("target", "silo", 2, 39, 30)
	], Vector2(35, 30))
	var actor: Node3D = world.unit_nodes[source_tag]
	_check(actor.get_meta("attack_anchors", []).size() == 1, "Rifleman resolved one muzzle socket")
	_begin(u)
	_step()
	await _capture("rifle-windup", u)
	if not _until_shot():
		return
	_check(float(u.target.hp) == 395.0, "Rifle damage is already applied when the tracer appears")
	_check(_count_fx("beam") == 1, "Rifle uses one visible tracer")
	await _capture("rifle-flash", u)
	_sync(0.080)
	_check(_count_fx("beam") == 0 and float(u.target.hp) == 395.0, "The tracer expires without applying another hit")
	await _capture("rifle-fade", u)

func _flame() -> void:
	var u := _setup("Twin Flame Jets", "humans", [
		_spawn("actor", "torchguard", 1, 32, 30),
		_spawn("target", "rifleman", 2, 36, 30),
		_spawn("behind", "rifleman", 2, 39, 30),
		_spawn("flank", "rifleman", 2, 39, 33)
	], Vector2(35, 31))
	var actor: Node3D = world.unit_nodes[source_tag]
	_check(actor.find_child("Muzzle_Flame_L", true, false) != null
		and actor.find_child("Muzzle_Flame_R", true, false) != null, "Torchguard has both flame sockets")
	await _capture("flame-ready", u)
	_begin(u)
	if not _until_shot():
		return
	_check(_count_fx("beam") == 2, "Torchguard spawns two flame streaks")
	_check(u.target.hp < 45.0 and u.behind.hp < 45.0 and u.flank.hp == 45.0,
		"The line hit reaches the unit behind the target and misses the flank")
	_sync(0.025)
	await _capture("flame-pulse", u)

func _sentry() -> void:
	var u := _setup("Longbow Missile", "humans", [
		_spawn("actor", "sentry_turret", 1, 31, 30),
		_spawn("target", "needlewing", 2, 42, 30)
	], Vector2(36, 30))
	var initial_hp: float = u.target.hp
	_begin(u)
	if not _until_shot():
		return
	if sim.sentry_missiles.is_empty():
		_check(false, "The Sentry schedules a missile impact")
		return
	var impact_tick: int = sim.sentry_missiles[0].impact
	_check(u.target.hp == initial_hp and _count_fx("sentry_missile") == 1,
		"Sentry launch creates a flight effect and leaves HP unchanged")
	await _capture("missile-launch", u)
	var sample_tick: int = sim.tick + 11
	while sim.tick < sample_tick:
		_step()
	await _capture("missile-flight", u)
	while sim.tick < impact_tick:
		_step()
	_check(u.target.hp < initial_hp, "Missile changes HP at its impact tick")
	await _capture("missile-impact", u)

func _count_fx(kind: String) -> int:
	return world.active_fx.filter(func(fx): return fx.kind == kind).size()

func _capture(name: String, units: Dictionary) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.save_png(output.path_join(name + ".png")) == OK, "Capture " + name)
	var hp := {}
	var pixels := {}
	for id in units:
		var unit: Dictionary = units[id]
		hp[id] = unit.hp
		var screen: Vector2 = world.world_to_screen(unit.pos, 1.0)
		var pixel := screen * Vector2(image.get_size()) / root.get_visible_rect().size
		pixels[id] = [pixel.x, pixel.y]
	proof[name] = {"tick": sim.tick, "hp": hp, "pixels": pixels, "weapon": weapon.get("name", ""),
		"windup": units.actor.attack_state, "effects": world.active_fx.map(func(fx): return fx.kind)}

func _on_shot(attacker: Dictionary, _target: Dictionary, fired_weapon: Dictionary, _hit_shields: bool) -> void:
	if attacker.tag == source_tag:
		launched += 1
		weapon = fired_weapon

func _check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok:
		failures.append(message)
