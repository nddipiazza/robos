extends Control

const BATTLE_SCENE := "res://scenes/RTSMain.tscn"
const EDITOR_SCENE := "res://scenes/MapEditor.tscn"
const BACKDROP := "res://assets/ui/starfall-orbit.webp"
const MatchMenu = preload("res://scripts/RTSMatchMenu.gd")
const LeaveConfirmation = preload("res://scripts/RTSLeaveConfirmation.gd")
const GameInput = preload("res://scripts/RTSGameInput.gd")
const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const HubData = preload("res://scripts/engine/RTSCampaignHubData.gd")
const CampaignHub = preload("res://scripts/campaign/RTSCampaignHub.gd")
const CutsceneData = preload("res://scripts/campaign/RTSCutsceneData.gd")
const CutsceneTheater = preload("res://scripts/campaign/RTSCutsceneTheater.gd")
const SCENARIOS := [
	["starfall-canyon", "Starfall Canyon", "Three-faction showcase"],
	["colony-macro-economy", "Colony Economy", "Gather, build, and train an army"],
	["stutter-step-micro", "Rifleman Maneuvers", "Practice movement between volleys"],
	["riflemen-vs-sporebursts", "Riflemen vs Sporebursts", "Spread your infantry before the Brood closes in"],
	["howitzer-canyon-defense", "Canyon Defense", "Hold a choke with Howitzers"],
	["phase-step-spire-walker-vs-monsters", "Aurelian Assault", "Practice Phase Step and cliff-walking"],
	["crowd-push-priority", "Choke Maneuvers", "Move mixed squads through tight ground"],
]

var _bypassing := false
var _leaving := false
var _page := "main"
var _home: Control
var _scenarios: Control
var _campaign: Control
var _campaign_entry: Control
var _campaign_continue: Button
var _campaign_archive: Button
var _campaign_new: Button
var _online: Control
var _online_address: LineEdit
var _online_port: SpinBox
var _online_faction: OptionButton
var _online_code: LineEdit
var _online_connect: Button
var _online_ai_host: Button
var _online_ai_watch: Button
var _online_status: Label
var _online_factions: Array = []
var _options: CanvasLayer
var _first_button: Button
var _back_focus: Button
var _menu_buttons: Dictionary = {}
var _scenario_buttons: Dictionary = {}
var _error: Label
var _leave_confirmation: LeaveConfirmation
var _menu_theater: Control

func _ready() -> void:
	if not SimEngine.startup_complete and _direct_launch():
		_bypassing = true
		_change_scene(BATTLE_SCENE)
		return
	SimEngine.paused = true
	SimEngine.scenario_loaded.connect(_on_scenario_loaded)
	_leave_confirmation = LeaveConfirmation.new()
	add_child(_leave_confirmation)
	_build_background()
	var brand := _label(self, "ROBOS  /  REAL-TIME STRATEGY", 18, Color("#8bd5e0"))
	brand.position = Vector2(130, 104)
	var keys := _label(self, "↑ ↓  Navigate     Enter  Select     Esc  Back", 17, Color("#a4b5c6"))
	keys.position = Vector2(130, 972)
	_build_main_page()
	_build_scenario_page()
	if not OS.has_feature("web"):
		_build_online_page()
		RTSNetwork.status_changed.connect(_update_online_status)
	_build_campaign_page()
	_first_button.grab_focus()
	if SimEngine.campaign_staging_requested or (SimEngine.has_meta("open_campaign_hub") and bool(SimEngine.get_meta("open_campaign_hub"))):
		SimEngine.campaign_staging_requested = false
		if SimEngine.has_meta("open_campaign_hub"):
			SimEngine.remove_meta("open_campaign_hub")
		_open_campaign()
		_enter_campaign()
		_campaign.check_milestone_cutscene()

func waiting_on_title() -> bool:
	return not _bypassing

func _direct_launch() -> bool:
	if DisplayServer.get_name() == "headless" or SimEngine.rts_mode == "backend":
		return true
	for arg in OS.get_cmdline_user_args():
		if arg == "--skip-title" or arg.begins_with("--scenario="):
			return true
	return false

func _build_background() -> void:
	var background := ColorRect.new()
	background.color = Color("#060d17")
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var picture := TextureRect.new()
	if ResourceLoader.exists(BACKDROP, "Texture2D"):
		picture.texture = load(BACKDROP)
	else:
		var art := Image.new()
		if art.load_webp_from_buffer(FileAccess.get_file_as_bytes(BACKDROP)) == OK:
			picture.texture = ImageTexture.create_from_image(art)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(picture)
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := TextureRect.new()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.01, 0.03, 0.05, 0.54))
	gradient.set_color(1, Color(0.01, 0.03, 0.05, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_to = Vector2(0.57, 0.0)
	shade.texture = texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _build_main_page() -> void:
	_home = Control.new()
	add_child(_home)
	var headline := _label(_home, "STARFALL", 104, Color("#ecf5ff"))
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Bahnschrift", "DIN Alternate", "DejaVu Sans"])
	font.font_weight = 700
	headline.add_theme_font_override("font", font)
	headline.position = Vector2(124, 128)
	var subtitle := _label(_home, "C O M M A N D", 44, Color("#82d7e6"))
	subtitle.add_theme_font_override("font", font)
	subtitle.position = Vector2(130, 252)
	var rule := ColorRect.new()
	rule.position = Vector2(130, 333)
	rule.size = Vector2(510, 1)
	rule.color = Color("#3a6577")
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home.add_child(rule)
	var buttons := _stack(_home, Vector2(130, 366), 510)
	if SimEngine.resume_from_title:
		var resume_label := "Resume Mission" if SimEngine.campaign != null else "Resume Match"
		_first_button = _add_menu_button(buttons, "resume", resume_label, "Paused battlefield", _resume)
	var campaign := _add_menu_button(buttons, "campaign", "Campaign", "Ashfall Signal", _open_campaign)
	if not _first_button:
		_first_button = campaign
	_add_menu_button(buttons, "skirmish", "Skirmish", "1 vs. AI", func(): _open_options(MatchMenu.Layout.SKIRMISH, "skirmish"))
	var side_col := _stack(_home, Vector2(660, 366), 430)
	_add_menu_button(side_col, "intro_movie", "Intro Cinematic", "Opening movie", _play_standalone_intro)
	if not OS.has_feature("web"):
		_add_menu_button(side_col, "online", "Online 1v1", "", _open_online)
	_add_menu_button(buttons, "scenarios", "Scenarios", "Practice and showcases", _open_scenarios)
	_add_menu_button(buttons, "editor", "Map Editor", "Create a battlefield", func(): _change_scene(EDITOR_SCENE))
	var gap := Control.new()
	gap.custom_minimum_size.y = 10
	buttons.add_child(gap)
	_add_menu_button(buttons, "settings", "Settings", "Sound and display", func(): _open_options(MatchMenu.Layout.SETTINGS, "settings"))
	_add_menu_button(buttons, "quit", "Quit", "", func():
		_confirm_replacing_battle("Quit Starfall Command?", func(): get_tree().quit()))
	var credit_panel := PanelContainer.new()
	credit_panel.position = Vector2(130, 920)
	credit_panel.add_theme_stylebox_override("panel", _button_style(Color("#102331"), Color("#3a6577"), 2))
	_home.add_child(credit_panel)
	var credit := LinkButton.new()
	credit.name = "SoundtrackCredit"
	credit.text = "Soundtrack  ·  " + RTSMusic.CREDIT
	credit.uri = RTSMusic.ARTIST_CHANNEL_URL
	credit.tooltip_text = "Open Mattowarrior777 on YouTube"
	credit.custom_minimum_size.y = 38
	credit.add_theme_font_size_override("font_size", 20)
	credit.add_theme_color_override("font_color", Color("#d1eef7"))
	credit_panel.add_child(credit)

func _build_online_page() -> void:
	_online = Control.new()
	add_child(_online)
	var title := _label(_online, "Online 1v1", 54, Color("#ecf5ff"))
	title.position = Vector2(126, 156)
	var form := _stack(_online, Vector2(130, 255), 550)
	_label(form, "Server address", 19, Color("#b7cbd9"))
	_online_address = LineEdit.new()
	_online_address.text = "127.0.0.1"
	_online_address.placeholder_text = "Hostname or IP address"
	_online_address.custom_minimum_size.y = 44
	_online_address.max_length = 253
	form.add_child(_online_address)
	_label(form, "UDP port", 19, Color("#b7cbd9"))
	_online_port = SpinBox.new()
	_online_port.min_value = 1
	_online_port.max_value = 65535
	_online_port.value = RTSNetwork.DEFAULT_PORT
	_online_port.custom_minimum_size.y = 44
	form.add_child(_online_port)
	_label(form, "Your faction", 19, Color("#b7cbd9"))
	_online_faction = OptionButton.new()
	_online_faction.custom_minimum_size.y = 44
	_online_factions = RTSData.faction_info.keys() + ["random"]
	for faction in _online_factions:
		_online_faction.add_item(RTSData.get_faction_name(faction))
	form.add_child(_online_faction)
	_label(form, "Room code", 19, Color("#b7cbd9"))
	_online_code = LineEdit.new()
	_online_code.placeholder_text = "Optional"
	_online_code.secret = true
	_online_code.max_length = 64
	_online_code.custom_minimum_size.y = 44
	form.add_child(_online_code)
	_online_connect = _menu_button(form, "Join match", "", _join_online)
	_menu_button(form, "Back", "", _show_home)
	_online_status = _label(form, "", 19, Color("#a4c4d4"))
	_online_status.custom_minimum_size.x = 550
	_online_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var ai_form := _stack(_online, Vector2(760, 255), 550)
	_label(ai_form, "AI vs AI · Frontier Hunters", 28, Color("#ecf5ff"))
	var picks: Array[OptionButton] = []
	for label_text in ["Commander 1", "Commander 2"]:
		_label(ai_form, label_text, 19, Color("#b7cbd9"))
		var pick := OptionButton.new()
		pick.custom_minimum_size.y = 44
		for faction in _online_factions:
			pick.add_item(RTSData.get_faction_name(faction))
		pick.select(_online_factions.find("random"))
		ai_form.add_child(pick)
		picks.append(pick)
	_online_ai_host = _menu_button(ai_form, "Create AI lobby", "", func():
		if RTSNetwork.hosting_ai and RTSNetwork.state == "waiting":
			RTSNetwork.launch_ai_match()
		else:
			_confirm_replacing_battle("Create an AI lobby?", func():
				RTSNetwork.join_match(_online_address.text, int(_online_port.value), _online_factions[picks[0].selected],
					_online_code.text, "host_ai", _online_factions[picks[1].selected])))
	_online_ai_watch = _menu_button(ai_form, "Join as viewer", "", func():
		_confirm_replacing_battle("Join as viewer?", func():
			RTSNetwork.join_match(_online_address.text, int(_online_port.value), "random", _online_code.text, "watch")))
	_online.hide()

func _open_online() -> void:
	_back_focus = _menu_buttons.online
	_page = "online"
	_home.hide()
	_online.show()
	_update_online_status(RTSNetwork.status_message)
	_online_address.grab_focus()

func _join_online() -> void:
	_confirm_replacing_battle("Join an online match?", func():
		RTSNetwork.join_match(_online_address.text, int(_online_port.value), _online_factions[_online_faction.selected], _online_code.text))

func _update_online_status(message: String) -> void:
	_online_status.text = message
	var idle := RTSNetwork.state == "idle"
	var can_launch := RTSNetwork.hosting_ai and RTSNetwork.state == "waiting"
	_online_connect.disabled = not idle
	_online_ai_watch.disabled = not idle
	_online_ai_host.disabled = not idle and not can_launch
	_online_ai_host.text = "Start AI match" if can_launch else "Create AI lobby"

func _build_scenario_page() -> void:
	_scenarios = Control.new()
	add_child(_scenarios)
	var title := _label(_scenarios, "Scenarios", 54, Color("#ecf5ff"))
	title.position = Vector2(126, 156)
	var buttons := _stack(_scenarios, Vector2(130, 255), 590)
	for entry in SCENARIOS:
		var slug: String = entry[0]
		_scenario_buttons[slug] = _menu_button(buttons, entry[1], entry[2], _play_scenario.bind(slug))
	_menu_button(buttons, "Back", "", _show_home)
	_error = _label(buttons, "", 18, Color("#ff948c"))
	_scenarios.hide()

func _build_campaign_page() -> void:
	_campaign = CampaignHub.new()
	_campaign.launch_mission.connect(_play_mission)
	_campaign.back_to_title.connect(_open_campaign)
	add_child(_campaign)
	if _campaign:
		_campaign.stop_all_audio()
		_campaign.hide()
	_campaign_entry = Control.new()
	add_child(_campaign_entry)
	var heading := _label(_campaign_entry, "Ashfall Signal", 62, Color("#ecf5ff"))
	heading.position = Vector2(126, 177)
	var buttons := _stack(_campaign_entry, Vector2(130, 342), 800)
	_campaign_continue = _menu_button(buttons, "Begin Campaign", "", _on_campaign_primary_pressed)
	_campaign_archive = _menu_button(buttons, "Mission Archive", "Replay completed operations", _open_archive)
	_campaign_new = _menu_button(buttons, "New Campaign", "Start again with a fresh campaign", _confirm_new_campaign)
	_menu_button(buttons, "Intro Cinematic", "Watch 3D opening movie", _play_standalone_intro)
	_menu_button(buttons, "Back", "", _show_home)
	_campaign_entry.hide()
	_menu_theater = CutsceneTheater.new()
	_menu_theater.play_internal_voice = true
	_menu_theater.movie_finished.connect(func(id: String, _sk: bool):
		_menu_theater.set_skip_label("SKIP MOVIE ▸")
		if id == "intro_cinematic" and bool(_menu_theater.get_meta("chain_saloon", false)):
			_menu_theater.set_meta("chain_saloon", false)
			_menu_theater.play_movie_spec(CutsceneData.hub_cutscene("saloon_whiskey_intro"), true)
			return
		if _page == "campaign" and _campaign_entry.visible and _campaign_continue:
			_campaign_continue.grab_focus()
		elif _page == "main" and _first_button:
			_first_button.grab_focus())
	add_child(_menu_theater)

func _play_standalone_intro() -> void:
	if _menu_theater:
		_menu_theater.set_meta("chain_saloon", true)
		_menu_theater.play_movie_spec(CutsceneData.hub_cutscene("intro_cinematic"), true)
		_menu_theater.set_skip_label("NEXT SCENE ▸")

func _on_campaign_primary_pressed() -> void:
	var profile := Campaign.profile()
	var play_opening: bool = not bool(profile.started) or (profile.completed.is_empty() and not CutsceneData.has_seen("intro_cinematic"))
	_enter_campaign(play_opening)

func _open_campaign() -> void:
	_back_focus = _menu_buttons.campaign
	_page = "campaign"
	_home.hide()
	_campaign.hide()
	_campaign_entry.show()
	var profile := Campaign.profile()
	_campaign_continue.text = "Continue Campaign" if profile.started else "Begin Campaign"
	_campaign_archive.visible = not profile.completed.is_empty()
	_campaign_new.visible = profile.started
	_campaign_continue.grab_focus()

func _enter_campaign(play_opening: bool = false) -> void:
	if Campaign.remember_start() != OK:
		_error.text = "Could not save campaign progress."
		return
	_campaign_entry.hide()
	_campaign.show()
	_campaign.open_hub()
	if play_opening:
		_campaign.begin_opening_sequence()
	elif Campaign.MISSIONS[Campaign.DEFENSE].id not in Campaign.completed_missions():
		_campaign.switch_room("cantina")

func _open_archive() -> void:
	_enter_campaign(false)
	_campaign.mission_console.archive_mode = true
	_campaign.open_console("mission_select")

func _confirm_new_campaign() -> void:
	_leave_confirmation.ask("Start a new campaign?",
		"Clear completed missions, credits, research, upgrades, and any paused campaign mission?", _start_new_campaign_and_play_opening)

func _start_new_campaign_and_play_opening() -> void:
	_start_new_campaign()
	if _campaign and _campaign.visible:
		_campaign.begin_opening_sequence()

func _start_new_campaign() -> void:
	if Campaign.start_new() != OK:
		_error.text = "Could not reset campaign progress."
		return
	CutsceneData.reset_seen()
	SimEngine.resume_from_title = false
	SimEngine.title_battle_view.clear()
	if SimEngine.campaign != null:
		SimEngine.reset_state()
		SimEngine.paused = true
		RTSCommanderAI.configure_from_scenario([])
	_campaign.mission_console.difficulty_picker.select(Campaign.DIFFICULTIES.find("normal"))
	for button in _campaign.tech_console._mutator_buttons.values():
		button.set_pressed_no_signal(false)
	_enter_campaign(false)

func _play_mission(index: int, difficulty: String, mutators: Array) -> void:
	_confirm_replacing_battle("Start a campaign mission?", _start_mission.bind(index, difficulty, mutators))

func _start_mission(index: int, difficulty: String, mutators: Array) -> void:
	if _campaign:
		_campaign.stop_all_audio()
	var result := SimEngine.start_campaign(index, difficulty, mutators, Campaign.profile())
	if not result.ok:
		_campaign.set_launch_error(result.error)

func _stack(parent: Control, at: Vector2, width: float) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.position = at
	stack.custom_minimum_size.x = width
	stack.add_theme_constant_override("separation", 10)
	parent.add_child(stack)
	return stack

func _label(parent: Control, title: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _button_style(fill: Color, edge: Color, accent_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.border_width_left = accent_width
	style.content_margin_left = 22.0
	style.content_margin_right = 22.0
	return style

func _add_menu_button(parent: VBoxContainer, id: String, title: String, detail: String, callback: Callable) -> Button:
	var button := _menu_button(parent, title, detail, callback)
	_menu_buttons[id] = button
	return button

func _menu_button(parent: VBoxContainer, title: String, detail: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = 64
	button.add_theme_font_size_override("font_size", 26)
	button.add_theme_color_override("font_color", Color("#e8f3fc"))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_focus_color", Color.WHITE)
	button.add_theme_stylebox_override("normal", _button_style(Color(0.035, 0.075, 0.12, 0.87), Color("#294757"), 2))
	button.add_theme_stylebox_override("hover", _button_style(Color("#133143"), Color("#529cac"), 4))
	button.add_theme_stylebox_override("pressed", _button_style(Color("#1c4053"), Color("#8adce6"), 4))
	var focus := _button_style(Color.TRANSPARENT, Color("#83d7e5"), 4)
	focus.draw_center = false
	button.add_theme_stylebox_override("focus", focus)
	button.pressed.connect(callback)
	parent.add_child(button)
	if not detail.is_empty():
		var caption := _label(button, detail, 16, Color("#a4c4d4"))
		caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		caption.offset_right = -22.0
	return button

func _open_scenarios() -> void:
	_back_focus = _menu_buttons.scenarios
	_page = "scenarios"
	_home.hide()
	_scenarios.show()
	_error.text = ""
	_scenario_buttons[SCENARIOS[0][0]].grab_focus()

func _open_options(layout: int, page: String) -> void:
	_back_focus = _menu_buttons[page]
	_page = page
	_home.hide()
	_options = MatchMenu.new()
	_options.layout = layout
	_options.back_requested.connect(_show_home)
	add_child(_options)
	_options.open_title_panel()

func _show_home() -> void:
	if _menu_theater:
		_menu_theater.stop_all_media()
		_menu_theater.is_playing = false
		_menu_theater.hide()
	if _campaign_entry:
		_campaign_entry.hide()
	if _online and _online.visible:
		RTSNetwork.leave_match()
		_online.hide()
	if _options:
		_options.panel.hide()
		_options.queue_free()
		_options = null
	_scenarios.hide()
	if _campaign:
		_campaign.stop_all_audio()
		_campaign.hide()
	_page = "main"
	_home.show()
	if _back_focus:
		_back_focus.grab_focus()
	else:
		_first_button.grab_focus()

func _play_scenario(slug: String) -> void:
	_confirm_replacing_battle("Start a scenario?", _start_scenario.bind(slug))

func _start_scenario(slug: String) -> void:
	if slug == "starfall-canyon":
		SimEngine.load_legacy_scenario()
		RTSCommanderAI.configure_from_scenario([])
		return
	var result := SimEngine.load_scenario_file(slug)
	if not result.ok:
		_error.text = result.error

func _on_scenario_loaded(_name: String) -> void:
	if SimEngine.editor_session.has("doc"):
		SimEngine.editor_session["menu_doc"] = SimEngine.editor_session["doc"]
		SimEngine.editor_session.erase("doc")
	_change_scene(BATTLE_SCENE)

func _resume() -> void:
	SimEngine.resume_from_title = false
	SimEngine.paused = false
	_change_scene(BATTLE_SCENE)

func _change_scene(path: String) -> void:
	if _menu_theater:
		_menu_theater.stop_all_media()
	if not _leaving:
		_leaving = true
		get_tree().call_deferred("change_scene_to_file", path)

func _confirm_replacing_battle(heading: String, action: Callable) -> void:
	if SimEngine.resume_from_title:
		var message := "Progress in the paused match will be lost."
		if SimEngine.campaign != null:
			message = "Progress in the paused mission will be lost."
		_leave_confirmation.ask(heading, message, action)
	else:
		action.call()

func _confirmation_title() -> String:
	if _leave_confirmation and _leave_confirmation.visible:
		return _leave_confirmation.title
	return _options.confirmation_title() if _options else ""

func _unhandled_key_input(event: InputEvent) -> void:
	if _menu_theater and _menu_theater.is_playing:
		return
	if not _confirmation_title().is_empty():
		return
	if event.pressed and _page == "campaign" and _campaign and _campaign.visible:
		if event.keycode == KEY_ESCAPE and _campaign.handle_escape():
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_ESCAPE:
			_open_campaign()
			get_viewport().set_input_as_handled()
			return
		if _campaign.handle_shortcut(event.keycode):
			get_viewport().set_input_as_handled()
			return
	if event.pressed and event.keycode == KEY_ESCAPE and _page != "main":
		_show_home()
		get_viewport().set_input_as_handled()

func inject_input(request: Dictionary) -> void:
	var event := GameInput.from_request(request)
	if event:
		get_viewport().push_input(event)

func ui_state() -> Dictionary:
	return {
		"screen": "title", "page": _page, "resume_available": SimEngine.resume_from_title,
		"confirmation": _confirmation_title(),
		"online_status": RTSNetwork.state, "online_seat": RTSNetwork.seat,
		"campaign_unlocked": _campaign.unlocked_missions() if _campaign else [],
		"campaign_mutators": _campaign.selected_mutators() if _campaign else [],
		"campaign_difficulty": _campaign.current_difficulty() if _campaign else "normal",
		"campaign_room": _campaign.current_room if _campaign and _campaign.visible else "",
		"campaign_console": _campaign.active_console if _campaign else "",
		"campaign_cutscene_playing": _campaign.cutscene_theater.is_playing if _campaign and _campaign.cutscene_theater else false,
		"campaign_cutscene_id": _campaign.cutscene_theater.current_movie_id if _campaign and _campaign.cutscene_theater and _campaign.cutscene_theater.is_playing else "",
		"campaign_selected_mission": _campaign.mission_console.selected_index if _campaign and _campaign.mission_console else 0,
		"campaign_credits": HubData.credits_available(),
		"campaign_action": _campaign_continue.text if _campaign_continue else "Begin Campaign",
		"campaign_upgrades": Campaign.profile().upgrades,
		"fullscreen": RTSDisplay.is_fullscreen(),
	}

func apply_ui_state(request: Dictionary) -> Dictionary:
	if request.get("page", "") == "campaign" and _page != "campaign":
		_open_campaign()
	if _campaign and _page == "campaign":
		if request.has("hub_room") or request.has("hub_console") or request.has("hub_mission") or request.has("play_cutscene"):
			if not _campaign.visible:
				_enter_campaign()
		_campaign.apply_control(request)
	return ui_state()
