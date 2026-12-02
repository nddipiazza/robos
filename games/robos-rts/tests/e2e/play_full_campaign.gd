extends "res://tests/e2e/play_campaign_opening.gd"

# One saved campaign, real combat and paid commands, with room interactions between wins.
const HubData = preload("res://scripts/engine/RTSCampaignHubData.gd")
const EvacuationPilot = preload("res://tests/e2e/EvacuationPilot.gd")

var _report_path := ""
var _passed := true
var _command_count := 0
var _mission_started := 0

func _play() -> void:
	await process_frame
	started_at = Time.get_ticks_msec()
	sim = root.get_node("SimEngine")
	sim.startup_complete = true
	root.get_node("GameControlServer").process_mode = Node.PROCESS_MODE_ALWAYS
	root.size = Vector2i(1920, 1080)
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH").is_empty():
		printerr("Pass a report path after -- and set an isolated RTS_CAMPAIGN_PROGRESS_PATH.")
		quit(2)
		return
	_report_path = args[0]
	if not FileAccess.file_exists(Campaign._progress_path()):
		_passed = Campaign.start_new() == OK
	for index in Campaign.MISSIONS.size():
		if not _passed:
			break
		if Campaign.MISSIONS[index].id in Campaign.completed_missions():
			continue
		await _staging_round()
		if not _passed:
			break
		if not _deploy(index):
			_passed = false
			break
		_mission_started = Time.get_ticks_msec()
		_command_count = 0
		match index:
			Campaign.ASSAULT:
				for stage in Campaign.CHECKPOINTS.size():
					_order(_army(), "attack_move", Campaign.CHECKPOINTS[stage].point)
					for second in 75:
						_advance(1)
						if sim.campaign.stage > stage or sim.campaign.status != "playing":
							break
					if sim.campaign.stage <= stage:
						break
			Campaign.RECOVERY:
				_play_white_ridge()
			Campaign.DEFENSE:
				_play_hold_for_dawn()
			Campaign.EVACUATION:
				_play_last_road()
			_:
				await _play_later_mission(index)
		_passed = _passed and _victory()
		_log("mission_proof", {"status": sim.campaign.status, "opening_pilot_command_count": _command_count, "player_statistics": sim.players[1].duplicate(true),
			"wall_seconds_for_mission": (Time.get_ticks_msec() - _mission_started) / 1000.0,
			"profile": Campaign.profile()})
		_write_full_report()
	if _passed:
		await _staging_round()
		_passed = Campaign.completed_missions().size() == Campaign.MISSIONS.size()
	_write_full_report()
	if title != null:
		title.free()
	print("Full campaign: ", "passed" if _passed else "failed")
	quit(0 if _passed else 1)

func _staging_round() -> void:
	_visit_staging(sim.campaign != null)
	current_scene = title
	await process_frame
	await process_frame
	var profile := Campaign.profile()
	var rooms := ["cantina", "bridge"]
	if Campaign.MISSIONS[Campaign.DEFENSE].id in profile.completed:
		rooms.append_array(["hangar", "armory", "lab"])
	for room in rooms:
		title._show_campaign_room(room)
		await process_frame
		await process_frame
		var targets: Array = title.ui_state().campaign_hotspots
		for target in targets:
			if target.id not in ["vale", "quartermaster", "dispatch", "scientist", "roster"]:
				continue
			await _click_station(target.id)
			for button in title._campaign_body.get_children():
				if button is Button:
					button.pressed.emit()
					await process_frame
					_log("room_activity", {"room": room, "station": target.id,
						"selection": button.tooltip_text, "detail": title.ui_state().campaign_detail})
			title._close_campaign_station()
			await process_frame
		if room in ["armory", "lab"]:
			for id in HubData.UPGRADES:
				var offer: Dictionary = HubData.UPGRADES[id]
				if offer.has("track") != (room == "lab") or not Campaign.upgrade_lock_reason(id, Campaign.profile()).is_empty():
					continue
				await _click_station(offer.get("track", "refits"))
				var price := "%d credits" % offer.get("cost", 0)
				title._inspect_upgrade(id, price)
				title._confirm_upgrade(id, price)
				title._leave_confirmation.confirmed.emit()
				await process_frame
				if id not in Campaign.profile().upgrades:
					_passed = false
					_log("purchase_failed", {"id": id})
				else:
					_log("purchased", {"id": id, "profile": Campaign.profile()})
				title._close_campaign_station()
				await process_frame
	title._show_campaign_room("bridge")
	await process_frame
	_log("staging_complete", {"available": title.ui_state().campaign_operations, "profile": Campaign.profile()})
	_write_full_report()

func _click_station(id: String) -> void:
	await process_frame
	var matches: Array = title.ui_state().campaign_hotspots.filter(func(station): return station.id == id)
	if matches.is_empty():
		_passed = false
		_log("missing_station", {"id": id})
		return
	var at := Vector2(matches[0].position[0], matches[0].position[1])
	for pressed in [true, false]:
		var input := InputEventMouseButton.new()
		input.position = at
		input.button_index = MOUSE_BUTTON_LEFT
		input.pressed = pressed
		root.push_input(input)
		await process_frame
	if title.ui_state().campaign_station != id:
		_passed = false
		_log("station_failed", {"id": id, "actual": title.ui_state().campaign_station})

func _play_last_road() -> void:
	var pilot := EvacuationPilot.new()
	var route: Array = sim.campaign.evacuation.INSERTION_ROAD
	for index in range(1, route.size()):
		sim.issue_command(_army().map(func(unit): return unit.tag), "attack_move", route[index], 0, "", index > 1)
	for second in range(0, 2100, 2):
		if sim.campaign.status != "playing":
			break
		if sim.campaign.stage == 1 and second % 4 == 0:
			pilot.play(sim)
		_advance(2)
		if second % 120 == 0:
			_log("convoy_progress", {"safe": sim.campaign.evacuation.safe, "lost": sim.campaign.evacuation.lost,
				"convoys": sim.campaign.evacuation.convoys_sent, "supply": sim.players[1].supply_used})

func _play_later_mission(index: int) -> void:
	if index >= Campaign.CONTAINMENT:
		var pilot = load("res://tests/e2e/CampaignRemainingPilot.gd").new(sim, index)
		for second in 4200:
			if sim.campaign.status != "playing":
				break
			pilot.play(second)
			_advance(1)
			if second % 120 == 0:
				_log("remaining_progress", {"objective": sim.campaign.snapshot(sim, 1).primary,
					"supply": sim.players[1].supply_used, "statistics": sim.players[1]})
	elif index == Campaign.QUARANTINE:
		var battle := load("res://scripts/RTSMain.gd").new() as Node
		root.add_child(battle)
		var pilot = load("res://tests/e2e/AshfallPilot.gd").new(sim, battle)
		for second in 4200:
			if sim.campaign.status != "playing":
				break
			pilot.step(second)
			_advance(1)
			if second % 120 == 0:
				_log("quarantine_progress", {"cleared": sim.campaign.quarantine.cleared,
					"supply": sim.players[1].supply_used, "nights_defended": pilot._nights_defended})
		pilot.finish()
		battle.free()
	elif index in [Campaign.RAIL, Campaign.GAS, Campaign.DRILL]:
		var pilot = load("res://tests/e2e/CampaignOperationsPilot.gd").new(sim, index)
		for second in range(0, 2400, 2):
			if sim.campaign.status != "playing":
				break
			pilot.play(second)
			_advance(2)
			if second % 120 == 0:
				_log("operation_progress", {"objective": sim.campaign.snapshot(sim, 1).primary,
					"supply": sim.players[1].supply_used})
		pilot.finish()
	elif index in [Campaign.CONTRACT, Campaign.COVERT, Campaign.BREAKOUT]:
		var pilot = load("res://tests/e2e/CampaignContractsPilot.gd").new(sim, index)
		for second in range(0, 1200, 2):
			if sim.campaign.status != "playing":
				break
			pilot.play(second)
			_advance(2)
			if second % 120 == 0:
				_log("contract_progress", {"objective": sim.campaign.snapshot(sim, 1).primary,
					"supply": sim.players[1].supply_used})
	else:
		var pilot = load("res://tests/e2e/CampaignFrontierPilot.gd").new(sim, index)
		for second in range(0, 2400, 2):
			if sim.campaign.status != "playing":
				break
			pilot.play(second)
			_advance(2)
			if second % 120 == 0:
				_log("frontier_progress", {"objective": sim.campaign.snapshot(sim, 1).primary,
					"supply": sim.players[1].supply_used, "workers": sim.units.values().filter(func(unit): return unit.owner == 1 and unit.is_worker).map(func(unit): return {"tag": unit.tag, "position": [unit.pos.x,unit.pos.y], "order": unit.orders.front() if not unit.orders.is_empty() else {}})})

func _order(group: Array, command: String, position := Vector2.ZERO, target := 0) -> bool:
	var accepted := super._order(group, command, position, target)
	if accepted:
		_command_count += 1
	return accepted

func _log(event: String, details: Dictionary = {}) -> void:
	var entry := details.merged({"event": event,
		"mission": sim.campaign.mission_index + 1 if sim.campaign != null else 0,
		"game_seconds": sim.sim_time, "wall_seconds": (Time.get_ticks_msec() - started_at) / 1000.0})
	events.append(entry)
	print(JSON.stringify(entry))
	if event.ends_with("progress"):
		_write_full_report()

func _write_full_report() -> void:
	var file := FileAccess.open(_report_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"passed": _passed and Campaign.completed_missions().size() == Campaign.MISSIONS.size(),
			"completed": Campaign.completed_missions(), "profile": Campaign.profile(), "events": events,
			"wall_seconds": (Time.get_ticks_msec() - started_at) / 1000.0}, "  "))
