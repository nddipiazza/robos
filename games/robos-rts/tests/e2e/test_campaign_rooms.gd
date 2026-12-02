extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var _failures: Array[String] = []
var _title: Control

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	var fixture := "user://campaign-rooms-test-%d.cfg" % OS.get_process_id()
	var previous := OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH")
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", fixture)
	for index in [Campaign.ASSAULT, Campaign.RECOVERY, Campaign.DEFENSE]:
		Campaign.save_completion(index, 0, 2 if index == Campaign.DEFENSE else 0)
	_title = load("res://scenes/RTSStart.tscn").instantiate()
	root.add_child(_title)
	current_scene = _title
	_title._open_campaign()
	_title._enter_staging()
	await _settle()
	_check(_title.ui_state().campaign_room == "bridge", "Continue enters the ship")
	for entry in [["bridge", "operations"], ["cantina", "vale"], ["hangar", "roster"], ["armory", "refits"], ["lab", "concord"]]:
		_title._show_campaign_room(entry[0])
		await _settle()
		await _capture(entry[0])
		_check(not _title._campaign_scroll.visible, "The room overview leaves the world open")
		var targets: Array = _title.ui_state().campaign_hotspots
		var matches := targets.filter(func(target): return target.id == entry[1])
		_check(matches.size() == 1, "The room has an interaction target for " + entry[1])
		if matches.size() != 1:
			continue
		var at := Vector2(matches[0].position[0], matches[0].position[1])
		await _click(at)
		_check(_title.ui_state().campaign_station == entry[1], "Clicking the world opens " + entry[1])
		if entry[0] == "bridge":
			_title._select_operation(Campaign.EVACUATION, false)
			_check(_title.ui_state().campaign_preview == Campaign.MISSIONS[Campaign.EVACUATION].id,
				"The star map previews the selected operation's authored terrain")
		if entry[0] == "armory":
			_title._inspect_upgrade("rifle_shields", "50000 credits")
		await _settle()
		await _capture(entry[0] + "-station")
		_check(_title._campaign_side.get_rect().end.x <= 1880,
			"The station detail panel fits within the screen: " + str(_title._campaign_side.get_rect()))
		_title._campaign_back()
		_check(_title.ui_state().campaign_station.is_empty() and not _title._campaign_scroll.visible,
			"Escape returns from a station to its room")
	_title._show_campaign_room("armory")
	_title._open_campaign_station("refits")
	_title._inspect_upgrade("rifle_shields", "50000 credits")
	_title._confirm_upgrade("rifle_shields", "50000 credits")
	_title._leave_confirmation.confirmed.emit()
	_check("rifle_shields" in Campaign.profile().upgrades
		and _title.ui_state().campaign_station == "refits", "Installing equipment keeps the bench open")
	_title._show_campaign_room("lab")
	_title._open_campaign_station("concord")
	_title._inspect_upgrade("concord_infantry", "2 Concord research required")
	_title._confirm_upgrade("concord_infantry", "2 Concord research required")
	_title._leave_confirmation.confirmed.emit()
	_check("concord_infantry" in Campaign.profile().upgrades, "A specimen station installs a research project")
	_title._show_campaign_room("bridge")
	_title._open_campaign_station("archive")
	_title._select_operation(Campaign.ASSAULT, true)
	_check(_title.ui_state().campaign_deploy == "Replay Mission", "The archive prepares completed missions")
	_title.free()
	DirAccess.remove_absolute(fixture)
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", previous)
	print("Campaign rooms: ", "passed" if _failures.is_empty() else _failures)
	quit(0 if _failures.is_empty() else 1)

func _settle() -> void:
	for frame in 40:
		await process_frame

func _click(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	root.push_input(motion)
	await process_frame
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at
		event.pressed = pressed
		root.push_input(event)
		await process_frame

func _capture(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or args.is_empty():
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0].path_join("campaign-room-" + name + ".png"))

func _check(passed: bool, message: String) -> void:
	if not passed:
		_failures.append(message)
