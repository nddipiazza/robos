extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const InputEvents = preload("res://scripts/RTSGameInput.gd")
const DETOURS := [[0], [1, 2], [3], [4, 5], []]
const FPS := 30

class InputOverlay extends Node2D:
	var battle: Node
	var target := Vector2.ZERO
	var label := ""
	var age := 3.0

	func _process(delta: float) -> void:
		age += delta
		queue_redraw()

	func _draw() -> void:
		if age >= 1.5:
			return
		var point: Vector2 = battle.world_to_screen(target, 0.4)
		var fade := minf(1.0, (1.5 - age) * 3.0)
		var ink := Color(0.44, 0.95, 0.88, fade)
		draw_arc(point, 8.0 + minf(age, 0.55) * 24.0, 0, TAU, 32, ink, 2.0, true)
		draw_circle(point, 3.0, ink)
		var font := ThemeDB.fallback_font
		var size := 31
		var badge_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 32.0
		var badge := Vector2(960.0 - badge_width / 2.0, 937)
		draw_rect(Rect2(badge, Vector2(badge_width, 52)), Color(0.019, 0.044, 0.072, fade * 0.93))
		draw_rect(Rect2(badge, Vector2(badge_width, 2)), ink)
		draw_string(font, badge + Vector2(16, 36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.93, 0.98, 1.0, fade))

var sim: Node
var battle: Node
var overlay: InputOverlay
var voice: AudioStreamPlayer
var events: Array[Dictionary] = []
var frame := 0
var ticks_due := 0
var camera_set := false
var subject := Vector2.ZERO
var camera_height := 35.0
var last_cue := ""

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if not await _setup(Campaign.ASSAULT):
		quit(2)
		return
	_face(Vector2(119, 121), 31.0)
	_log("opening")
	await _advance(2)
	for index in Campaign.CHECKPOINTS.size():
		if sim.campaign.status != "playing":
			break
		var goal: Vector2 = Campaign.CHECKPOINTS[index].point
		_log("checkpoint_order", {"index": index})
		_face(goal if index == 0 else _army_center(), 36.0)
		_order(goal)
		var time_limit := 75 if index == Campaign.CHECKPOINTS.size() - 1 else 45
		for _second in time_limit:
			await _advance(1)
			if sim.campaign.stage > index or sim.campaign.status != "playing":
				break
		_log("checkpoint", {"index": index, "stage": sim.campaign.stage})
		if sim.campaign.stage <= index:
			break
		for statue_index in DETOURS[index]:
			await _detour(statue_index)
	_face(Vector2(100, 19), 32.0)
	await _advance(3)
	var result: Dictionary = sim.campaign.snapshot(sim, 1)
	_log("result", {"status": result.status, "statues": result.bonus_done, "recruits": result.troops_joined})
	_write_events()
	quit(int(result.status != "victory" or result.bonus_done != 6 or result.troops_joined != 5))

func _setup(mission: int, difficulty: String = "normal") -> bool:
	sim = root.get_node("SimEngine")
	var rendered := DisplayServer.get_name() != "headless"
	if rendered:
		change_scene_to_file("res://scenes/RTSMain.tscn")
		await process_frame
		await process_frame
		battle = current_scene
	if not sim.start_campaign(mission, difficulty).ok:
		return false
	sim.paused = true
	if rendered:
		battle.hud.hide()
		battle.campaign_hud.hide()
		battle.campaign_hud.set_process(false)
		var layer := CanvasLayer.new()
		layer.layer = 20
		root.add_child(layer)
		overlay = InputOverlay.new()
		overlay.battle = battle
		layer.add_child(overlay)
		voice = AudioStreamPlayer.new()
		root.add_child(voice)
		var audio: Node = root.get_node("RTSAudio")
		# Movie Maker advances a paused backend, but the rendered movie needs its game audio.
		audio.force_headless_playback = true
		audio.volume_percent = 100
		audio.set_bus_percent("SFX", 100)
		sim.weapon_attack.connect(_watch_fire)
		sim.ability_triggered.connect(_watch_uprising)
	sim.unit_destroyed.connect(_watch_destroyed)
	return true

func _write_events() -> void:
	for arg in OS.get_cmdline_user_args():
		var file := FileAccess.open(arg, FileAccess.WRITE)
		if file:
			file.store_string(JSON.stringify(events, "\t"))

func _army() -> Array:
	return sim.units.values().filter(sim.campaign._is_ground_squad)

func _army_center() -> Vector2:
	var army := _army()
	if army.is_empty():
		return subject
	var center := Vector2.ZERO
	for unit in army:
		center += unit.pos
	return center / army.size()

func _detour(index: int) -> void:
	var statue: Dictionary = sim.campaign._named(sim, Campaign.STATUES[index])
	if statue.is_empty():
		return
	var destination: Vector2 = statue.pos
	_face(_army_center().lerp(destination, 0.5), 35.0)
	_order(destination)
	for _second in 35:
		if not sim.units.has(statue.tag) or sim.can_see_unit(1, statue):
			break
		await _advance(1)
	if sim.units.has(statue.tag):
		_face(destination, 30.0)
		_log("statue_order", {"index": index})
		_order(destination, statue.tag)
	await _advance(13)

func _order(point: Vector2, target: int = 0) -> void:
	var tags := _army().map(func(unit): return unit.tag)
	if battle == null:
		sim.issue_command(tags, "attack_target" if target else "attack_move", point, target)
		return
	battle._select_tags(tags)
	var key: InputEventKey = InputEvents.from_request({"type": "key", "key": "A"})
	battle._handle_hotkey(key)
	if battle.pending_ability != "attack":
		push_error("Attack hotkey did not arm the targeting cursor")
		return
	# Ground orders and entity clicks take the same attack handler as player input.
	# Explicit ground intent keeps a distant waypoint from selecting an entity.
	battle._execute_pending_ability_at(point, false, target == 0)
	overlay.target = point
	overlay.label = "A  +  LEFT CLICK     " + ("ATTACK" if target else "ATTACK MOVE")
	overlay.age = 0.0
	_log("input", {"point": [point.x, point.y], "target": target})

func _face(point: Vector2, height: float) -> void:
	subject = point
	camera_height = height
	if battle:
		battle._focus_camera(point, height)
	camera_set = true

func _advance(seconds: int) -> void:
	if battle == null:
		sim.step_ticks(seconds * sim.TICK_RATE)
		frame += seconds * FPS
		return
	for _sample in range(seconds * FPS):
		ticks_due += sim.TICK_RATE
		var ticks := floori(float(ticks_due) / FPS)
		ticks_due %= FPS
		if ticks:
			sim.step_ticks(ticks)
		# The hidden HUD normally owns pickup synchronization.
		var view: Dictionary = sim.campaign.snapshot(sim, battle.viewing_player())
		battle.world_3d.sync_campaign_pickups(view.markers if view.status == "playing" else [])
		var cue: Dictionary = sim.campaign.cue
		var cue_id: String = cue.get("id", "")
		if cue_id != last_cue:
			last_cue = cue_id
			_log("cue", {"id": cue_id})
			var audio: Node = root.get_node("RTSAudio")
			var track: AudioStreamWAV = audio.load_campaign_voice(cue_id)
			if track != null:
				voice.stream = track
				voice.play()
		_update_capture_camera()
		frame += 1
		await process_frame

func _update_capture_camera() -> void:
	if camera_set and overlay.age > 1.5:
		var focus: Vector2 = battle.world_3d.get_focus()
		battle._focus_camera(focus.lerp(subject, 0.09), camera_height)

func _skip_capture(seconds: int) -> void:
	if battle == null:
		sim.step_ticks(seconds * sim.TICK_RATE)
		return
	var audio: Node = root.get_node("RTSAudio")
	var was_muted: bool = audio.muted
	audio.muted = true
	sim.step_ticks(seconds * sim.TICK_RATE)
	audio.muted = was_muted

func _watch_fire(attacker: Dictionary, target: Dictionary, _weapon: Dictionary, _shield: bool) -> void:
	if attacker.owner != 1 or overlay.age <= 1.5:
		return
	var point: Vector2 = attacker.pos.lerp(target.pos, 0.53)
	if subject.distance_squared_to(point) < 44.0 ** 2 or sim.campaign.stage >= 4:
		subject = subject.lerp(point, 0.12)

func _watch_uprising(_unit: Dictionary, ability: String, point: Vector2) -> void:
	if ability in ["firebomb_impact", "uprising_impact"]:
		subject = point.lerp(Vector2(94, 24), 0.4)
		_log("impact")

func _watch_destroyed(unit: Dictionary) -> void:
	if unit.id.begins_with("statue_"):
		_log("statue_destroyed", {"id": unit.id})
	elif unit.id in ["convoy_transport", "relay_hq"]:
		_log("destroyed", {"id": unit.id})

func _log(event: String, detail: Dictionary = {}) -> void:
	events.append(detail.merged({"event": event, "frame": frame, "time": float(frame) / FPS, "tick": sim.tick}))
	if event == "result":
		print(JSON.stringify(events.back()))
