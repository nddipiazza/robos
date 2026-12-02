extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const HubData = preload("res://scripts/engine/RTSCampaignHubData.gd")
const Cutscenes = preload("res://scripts/campaign/RTSCutsceneData.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)

func _run() -> void:
	await process_frame
	var old_path := OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH")
	var fixture := "user://campaign-hub-test-%d.cfg" % OS.get_process_id()
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", fixture)
	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	var title: Control = load("res://scenes/RTSStart.tscn").instantiate()
	root.add_child(title)
	await process_frame
	var state: Dictionary = title.apply_ui_state({"page": "campaign"})
	_check(state.campaign_room == "" and state.campaign_action == "Begin Campaign", "Fresh campaign has a Begin entry")
	title._campaign_continue.pressed.emit()
	state = title.ui_state()
	_check(state.campaign_room == "cantina", "Opening missions stage in the cantina")
	for room in ["armory", "laboratory"]:
		var tab: Button = title._campaign._nav_buttons[room]
		_check(tab.disabled and tab.tooltip_text.contains("Hold for Dawn"), "Locked room tab is disabled and explains its prerequisite: " + room)
	_check(state.campaign_credits == 0 and HubData.research_totals() == {"brood": 0, "concord": 0}, "No invented credits or research")
	_check(not HubData.purchase_tech("rifle_shields").ok, "Early missions cannot purchase flagship upgrades")
	for idx in [0, 1, 2, 3, 4]:
		_check(Campaign.save_completion(idx, 2 if idx == 4 else 0, 2 if idx == 2 else 0) == OK, "Fixture completion is saved")
	title._enter_campaign()
	state = title.ui_state()
	_check(state.campaign_room == "bridge" and state.campaign_credits == 310000, "Flagship uses canonical campaign rewards")
	_check(not title._campaign._nav_buttons.armory.disabled and not title._campaign._nav_buttons.laboratory.disabled, "Completed prerequisite enables both room tabs")
	for room in ["armory", "cantina", "laboratory", "bridge"]:
		state = title.apply_ui_state({"hub_room": room})
		_check(state.campaign_room == room, "Room opens: " + room)
	for index in Campaign.MISSIONS.size():
		_check(Cutscenes.mission_intro_movie(index).shots.size() == 3, "Movie metadata supports campaign operation " + str(index))
	for movie_id in ["intro_cinematic", "frn_broadcast", "cantina_rook", "bridge_vale", "hub_prologue", "tech_unlock", "merc_arrival", "lab_breakthrough"]:
		state = title.apply_ui_state({"play_cutscene": movie_id})
		_check(state.campaign_cutscene_playing and state.campaign_cutscene_id == movie_id, "Hub movie starts: " + movie_id)
		state = title.apply_ui_state({"skip_cutscene": true})
		_check(not state.campaign_cutscene_playing, "Hub movie skips: " + movie_id)
	state = title.apply_ui_state({"hub_console": "cutscenes"})
	_check(state.campaign_console == "cutscenes", "Cinema Archive opens")
	title.apply_ui_state({"hub_console": "none"})
	state = title.apply_ui_state({"hub_console": "mission_select"})
	_check(state.campaign_console == "mission_select", "Mission console opens")
	var mission_console = title._campaign.mission_console
	var available: Array = []
	for idx in Campaign.MISSIONS.size():
		if mission_console.mission_buttons[idx].visible:
			available.append(Campaign.MISSIONS[idx].title)
	_check(available == ["Redstone Claim", "The Shattered Shrine", "Cinder Haven"], "Only unplayed available branches appear")
	mission_console.archive_mode = true
	mission_console.refresh_progress()
	_check(mission_console.mission_buttons[0].visible and not mission_console.mission_buttons[5].visible, "Archive separates completed operations")
	mission_console.archive_mode = false
	mission_console.refresh_progress()
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	title._unhandled_key_input(esc)
	_check(title.ui_state().campaign_console == "", "Escape closes the console")
	title._unhandled_key_input(esc)
	_check(title.ui_state().campaign_room == "", "Escape returns to campaign entry")
	_check(HubData.purchase_tech("rifle_shields").ok, "Armory purchases the actual permanent refit")
	_check(HubData.credits_available() == 260000 and "rifle_shields" in Campaign.profile().upgrades, "Purchase persists in mission profile and deducts once")
	_check(not HubData.purchase_tech("rifle_shields").ok and HubData.credits_available() == 260000, "Duplicate purchase does not charge")
	_check(HubData.select_lab_perk("concord", 0, "concord_infantry").ok, "Lab installs earned research")
	_check(not HubData.select_lab_perk("concord", 0, "concord_turret").ok, "Lab choice remains exclusive")
	_check(not HubData.select_lab_perk("brood", 1, "brood_medic").ok, "Locked research cannot be bought")
	for idx in Campaign.MISSIONS.size():
		_check(HubData.mission_meta(idx).credits == Campaign.HubData.CREDITS[idx], "All mission metadata uses actual rewards")
	sim.scenario_loaded.disconnect(title._on_scenario_loaded)
	_check(sim.start_campaign(Campaign.SHRINE, "normal", [], Campaign.profile()).ok, "Hub profile launches an available branch")
	var unit: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(70, 70))
	var enemy: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(75, 70))
	_check(is_equal_approx(unit.max_hp, enemy.max_hp + 10.0) and unit.armor == enemy.armor + 1, "Purchased refit and research affect actual troops")
	title._start_new_campaign()
	_check(Campaign.completed_missions().is_empty() and Campaign.profile().upgrades.is_empty() and HubData.credits_available() == 0, "New Campaign clears wins, purchases and credits")
	_check(HubData.research_totals() == {"brood": 0, "concord": 0}, "New Campaign clears research")
	_check(title._campaign._nav_buttons.armory.disabled and title._campaign._nav_buttons.laboratory.disabled, "New Campaign greys out locked rooms again")
	if DisplayServer.get_name() != "headless":
		await create_timer(3.0).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://campaign-locked-tabs.png")
		title.apply_ui_state({"hub_console": "mission_select"})
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://flagship-campaign-hub.png")
		print("Screenshot: ", ProjectSettings.globalize_path("user://flagship-campaign-hub.png"))
	title.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(fixture))
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", old_path)
	print("Campaign Hub: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)
