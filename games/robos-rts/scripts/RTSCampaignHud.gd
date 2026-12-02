extends CanvasLayer

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const CutsceneData = preload("res://scripts/campaign/RTSCutsceneData.gd")
const CutsceneTheater = preload("res://scripts/campaign/RTSCutsceneTheater.gd")
const ConsoleTheme = preload("res://scripts/campaign/RTSConsoleTheme.gd")
const CYAN := Color("#86e6f1")
const GOLD := Color("#ffcd77")
const TRAIN_RED := Color("#ff565e")
const CAPTION_WIDTH := 1120.0
const CAPTION_X := (1920.0 - CAPTION_WIDTH) * 0.5
const CAPTION_GAMEPLAY_BOTTOM_Y := 794.0
const CAPTION_CINEMATIC_Y := 902.0

var battle: Node2D
var state: Dictionary = {}
var _objectives: VBoxContainer
var _primary: Label
var _optional: HBoxContainer
var _bonus: Label
var _extra: Label
var _note: Label
var _timing: Label
var _captions: VBoxContainer
var _speaker: Label
var _line: Label
var _skip: Label
var _top_bar: ColorRect
var _bottom_bar: ColorRect
var _result: PanelContainer
var _result_title: Label
var _result_reason: Label
var _result_bonus: Label
var _result_extra: Label
var _next: Button
var _retry: Button
var _restart_picker: PanelContainer
var _restart_heading: Label
var _restart_message: Label
var _restart_difficulty: OptionButton
var _restart_error: Label
var _restart_source: Control
var _restart_focus: Control
var _voice: AudioStreamPlayer
var _voice_started := false
var _cue_key := ""
var _camera_start := Vector2.ZERO
var _camera_height := 40.0
var _cinematic := false
var _skipped := false
var _reported_result := false
var _intro_movie_played := false
var _theater: Control

func _ready() -> void:
	layer = 9
	_objectives = VBoxContainer.new()
	_objectives.position = Vector2(20, 48)
	_objectives.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_objectives.add_theme_constant_override("separation", 2)
	add_child(_objectives)
	_primary = _label(_objectives, 18)
	_optional = HBoxContainer.new()
	_optional.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_optional.add_theme_constant_override("separation", 8)
	_objectives.add_child(_optional)
	var optional_heading := _label(_optional, 15, GOLD)
	optional_heading.text = "Optional"
	optional_heading.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var optional_list := _body(_optional)
	optional_list.add_theme_constant_override("separation", 1)
	_bonus = _label(optional_list, 15, GOLD)
	_extra = _label(optional_list, 15, GOLD)
	_note = _label(_objectives, 15)
	_timing = _label(_objectives, 15, CYAN)
	for label in [_primary, optional_heading, _bonus, _extra, _note, _timing]:
		label.add_theme_color_override("font_outline_color", Color("#071018"))
		label.add_theme_constant_override("outline_size", 3)
	_top_bar = _bar(Vector2.ZERO, Vector2(1920, 106))
	_bottom_bar = _bar(Vector2(0, 883), Vector2(1920, 197))
	_captions = VBoxContainer.new()
	_captions.position = Vector2(CAPTION_X, 728.0)
	_captions.custom_minimum_size = Vector2(CAPTION_WIDTH, 0.0)
	_captions.size = Vector2(CAPTION_WIDTH, 0.0)
	_captions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_captions.add_theme_constant_override("separation", 3)
	add_child(_captions)
	_speaker = _label(_captions, 17, Color("#7ceeff"))
	_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speaker.custom_minimum_size.x = CAPTION_WIDTH
	ConsoleTheme.style_caption_label(_speaker, 17, Color("#7ceeff"), true)
	_line = _label(_captions, 24, Color("#f6faff"))
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_line.custom_minimum_size.x = CAPTION_WIDTH
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ConsoleTheme.style_caption_label(_line, 24, Color("#f6faff"), false)
	_skip = _label(_captions, 15, Color("#b6cad8"))
	_skip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skip.custom_minimum_size.x = CAPTION_WIDTH
	ConsoleTheme.style_caption_label(_skip, 15, Color("#b6cad8"), false)
	_skip.text = "Space or Esc to skip"
	_result = _panel(Vector2(613, 345), 694, true)
	var result := _body(_result)
	_result_title = _label(result, 38, CYAN)
	_result_reason = _label(result, 24)
	_result_bonus = _label(result, 20, GOLD)
	_result_extra = _label(result, 20, GOLD)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	result.add_child(buttons)
	_next = _button(buttons, "Continue Campaign", _return_to_staging)
	_retry = _button(buttons, "Retry mission", open_restart_picker)
	_button(buttons, "Main menu", _to_title)
	_button(buttons, "Flagship hub", _to_flagship_hub)
	_build_restart_picker()
	_theater = CutsceneTheater.new()
	_theater.play_internal_voice = true
	_theater.movie_finished.connect(_on_movie_finished)
	add_child(_theater)
	_voice = AudioStreamPlayer.new()
	_voice.bus = "SFX"
	add_child(_voice)
	RTSMusic.watch_campaign_voice(_voice)
	reset()

func _build_restart_picker() -> void:
	_restart_picker = _panel(Vector2(680, 378), 560, true)
	var body := _body(_restart_picker)
	_restart_heading = _label(body, 30, CYAN)
	_restart_message = _label(body, 18)
	_restart_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_restart_difficulty = OptionButton.new()
	_restart_difficulty.custom_minimum_size.y = 44
	_restart_difficulty.add_theme_font_size_override("font_size", 20)
	for difficulty in Campaign.DIFFICULTIES:
		_restart_difficulty.add_item(difficulty.capitalize())
	body.add_child(_restart_difficulty)
	_restart_error = _label(body, 16, Color("#ff9b91"))
	_restart_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	body.add_child(buttons)
	_button(buttons, "Confirm restart", _restart_mission)
	_button(buttons, "Cancel", cancel_restart)

func _panel(at: Vector2, width: float, interactive: bool = false) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.position = at
	panel.custom_minimum_size.x = width
	panel.mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.056, 0.091, 0.94)
	style.border_color = Color("#386577")
	style.set_border_width_all(1)
	style.border_width_left = 4
	style.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	return panel

func _body(parent: Container) -> VBoxContainer:
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 8)
	parent.add_child(body)
	return body

func _label(parent: Container, font_size: int, color: Color = Color.WHITE) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _button(parent: Container, title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(140, 42)
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _bar(at: Vector2, size: Vector2) -> ColorRect:
	var bar := ColorRect.new()
	bar.color = Color("#070d16")
	bar.position = at
	bar.size = size
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)
	return bar

func reset() -> void:
	_voice.stop()
	if _theater:
		_theater.stop_all_media()
		_theater.is_playing = false
		_theater.hide()
	_cue_key = ""
	_voice_started = false
	_skipped = false
	_reported_result = false
	_intro_movie_played = false
	_set_cinematic(false, false)
	_objectives.hide()
	_captions.hide()
	_result.hide()
	_restart_picker.hide()
	_restart_source = null
	_restart_focus = null
	state = {}
	set_process(SimEngine.campaign != null)

func _process(_delta: float) -> void:
	if SimEngine.campaign == null:
		return
	if _theater and _theater.is_playing:
		SimEngine._accum_time = 0.0
	state = SimEngine.campaign.snapshot(SimEngine, battle.viewing_player())
	var finished: bool = state.status != "playing"
	battle.world_3d.sync_campaign_pickups([] if finished else state.markers)
	_update_cue(state.cue, finished)
	_objectives.visible = not _cinematic and not finished and not battle.hud_hidden
	_primary.text = state.primary
	_optional.visible = state.bonus_total > 0 or state.extra_total > 0
	_bonus.visible = state.bonus_total > 0
	_bonus.text = "%s  %d/%d" % [state.bonus, state.bonus_done, state.bonus_total]
	_extra.visible = state.extra_total > 0
	_extra.text = "%s  %d/%d" % [state.extra, state.extra_done, state.extra_total]
	_note.visible = not state.mission_note.is_empty()
	_note.text = state.mission_note
	_timing.visible = state.rescue_in >= 0 or state.has("quarantine_phase_in") or state.has("lava_in") or state.get("purifier_charge_in", -1) >= 0
	if state.has("quarantine_phase_in"):
		_timing.text = "%s %d  •  %s" % ["Night" if state.quarantine_night else "Day", state.quarantine_cycle, _clock(state.quarantine_phase_in)]
	elif state.has("lava_in"):
		_timing.text = "%s %s" % ["Lava recedes in" if state.lava_active else "Lava rises in", _clock(state.lava_in)]
	elif state.get("purifier_charge_in", -1) >= 0:
		_timing.text = "Purifier fires in %s" % _clock(state.purifier_charge_in)
	elif _timing.visible:
		_timing.text = "Rescue in %s" % _clock(state.rescue_in) if state.rescue_tag == 0 else "Rescue inbound"
	if finished and not _reported_result:
		_show_result()

func _clock(seconds: int) -> String:
	return "%d:%02d" % [seconds / 60, seconds % 60]

func _update_cue(cue: Dictionary, finished: bool) -> void:
	var key := "%s:%d" % [cue.id, cue.start_tick] if not cue.is_empty() else ""
	if key != _cue_key:
		if not (_theater and _theater.is_playing):
			_set_cinematic(false)
		_voice.stop()
		_voice_started = false
		_cue_key = key
		_skipped = false
		if not cue.is_empty():
			_speaker.text = cue.speaker.to_upper()
			_line.text = cue.text
			_captions.size = Vector2(CAPTION_WIDTH, 0.0)
			var skip_m0 := false
			if SimEngine.has_meta("skip_redundant_m0_movie"):
				skip_m0 = bool(SimEngine.get_meta("skip_redundant_m0_movie")) and SimEngine.campaign.mission_index == 0
				SimEngine.remove_meta("skip_redundant_m0_movie")
			var play_intro := not _intro_movie_played and not skip_m0 and not finished and CutsceneData.is_opening_cue(str(cue.id)) and SimEngine.tick < 64
			if skip_m0:
				_intro_movie_played = true
			if play_intro:
				_intro_movie_played = true
				_set_cinematic(true)
				if _theater and DisplayServer.get_name() != "headless":
					_theater.play_movie_spec(CutsceneData.mission_intro_movie(SimEngine.campaign.mission_index), true)
					_voice_started = _theater.voice_started
			else:
				_set_cinematic(not cue.point.is_empty() and not finished)
			var elapsed := float(SimEngine.tick - int(cue.start_tick)) * SimEngine.TICK_DT
			if (not play_intro or DisplayServer.get_name() == "headless") and elapsed < 1.0 and RTSAudio.can_play_campaign_voice():
				var voice := RTSAudio.load_campaign_voice(cue.id)
				if voice != null:
					_voice.stream = voice
					_voice.play()
					_voice_started = true
	_voice.stream_paused = SimEngine.paused and not finished and not (_theater and _theater.is_playing)
	var movie_active: bool = _theater != null and _theater.is_playing
	_top_bar.visible = _cinematic and not movie_active
	_bottom_bar.visible = _cinematic and not movie_active
	_captions.visible = not key.is_empty() and not _skipped and not movie_active
	_skip.visible = _cinematic and not movie_active
	if _cinematic and not movie_active and not cue.is_empty() and not cue.point.is_empty():
		_captions.position = Vector2(CAPTION_X, CAPTION_CINEMATIC_Y)
		var elapsed := float(SimEngine.tick - int(cue.start_tick)) * SimEngine.TICK_DT
		var blend := smoothstep(0.0, 1.35, elapsed)
		var target := Vector2(cue.point[0], cue.point[1])
		battle._focus_camera(_camera_start.lerp(target, blend), lerpf(_camera_height, 22.5, blend))
	elif not _cinematic:
		var cap_h := maxf(54.0, _captions.get_combined_minimum_size().y)
		var bottom_y := CAPTION_GAMEPLAY_BOTTOM_Y
		if battle and not battle.messages.is_empty():
			bottom_y = minf(bottom_y, 760.0 - 26.0 * float(maxi(0, battle.messages.size() - 1)))
		_captions.position = Vector2(CAPTION_X, bottom_y - cap_h)

func _on_movie_finished(_movie_id: String, skipped: bool) -> void:
	if SimEngine.campaign != null and battle:
		var pt := CutsceneData.landing_point(SimEngine.campaign.mission_index)
		_camera_start = pt
	if skipped:
		_skipped = true
		_voice.stop()
		_captions.hide()
	_set_cinematic(false)

func _set_cinematic(active: bool, restore: bool = true) -> void:
	if active and not _cinematic:
		_camera_start = battle.world_3d.get_focus()
		_camera_height = battle.world_3d.cam_height
		battle.is_box_selecting = false
		battle.mm_dragging = false
		battle.mid_dragging = false
	elif not active and _cinematic and restore:
		battle._focus_camera(_camera_start, _camera_height)
	_cinematic = active
	_top_bar.visible = active
	_bottom_bar.visible = active
	if battle and battle.hud:
		battle.hud.visible = not active

func blocks_battle_input() -> bool:
	return _cinematic or _result.visible or restart_picker_visible()

func restart_picker_visible() -> bool:
	return _restart_picker.visible

func open_restart_picker() -> void:
	if SimEngine.campaign == null or restart_picker_visible():
		return
	_restart_source = battle.match_menu.panel if battle.match_menu.panel.visible else _result
	_restart_focus = get_viewport().gui_get_focus_owner()
	_restart_source.hide()
	_restart_heading.text = "Restart %s" % Campaign.MISSIONS[SimEngine.campaign.mission_index].title
	_restart_message.text = "Choose a difficulty for this mission."
	if not SimEngine._scenario_finished():
		_restart_message.text += "\nRestarting will discard progress in the current attempt."
	_restart_difficulty.select(Campaign.DIFFICULTIES.find(SimEngine.campaign.difficulty))
	_restart_error.hide()
	_restart_picker.show()
	_restart_difficulty.grab_focus()

func cancel_restart() -> void:
	_restart_picker.hide()
	if _restart_source:
		_restart_source.show()
	if _restart_focus:
		_restart_focus.grab_focus()
	_restart_source = null
	_restart_focus = null

func _restart_mission() -> void:
	var difficulty: String = Campaign.DIFFICULTIES[_restart_difficulty.selected]
	var campaign := SimEngine.campaign
	var result := SimEngine.start_campaign(campaign.mission_index, difficulty, campaign.selected_mutators(), campaign.run_profile)
	if not result.ok:
		_restart_error.text = result.error
		_restart_error.show()

func cinematic() -> bool:
	return _cinematic

func skip_cinematic() -> void:
	if _theater and _theater.is_playing:
		_theater.skip()
		return
	if _cinematic:
		_skipped = true
		_voice.stop()
		_captions.hide()
		_set_cinematic(false)

func _show_result() -> void:
	_reported_result = true
	var won: bool = state.status == "victory"
	_result_title.text = "Mission complete" if won else "Mission failed"
	_result_title.modulate = Color.WHITE if won else Color("#ff9b91")
	_result_reason.text = state.reason
	_result_bonus.text = "%s  •  %d/%d" % [state.bonus, state.bonus_done, state.bonus_total]
	_result_extra.visible = state.extra_total > 0
	_result_extra.text = "%s  •  %d/%d" % [state.extra, state.extra_done, state.extra_total]
	_next.visible = won
	_retry.text = "Replay mission" if won else "Retry mission"
	if won:
		var campaign := SimEngine.campaign
		var saved := campaign.saved_result
		if campaign.run_profile.is_empty():
			saved = Campaign.save_completion(state.mission - 1, state.get("brood_research", 0), state.get("concord_research", 0), state)
		if saved != OK:
			_result_reason.text += "\nCampaign progress could not be saved."
	RTSAudio.play_mission_end()
	_result.show()
	(_next if _next.visible else _retry).grab_focus()

func _return_to_staging() -> void:
	SimEngine.campaign_staging_requested = true
	_to_title()

func _to_title() -> void:
	SimEngine.resume_from_title = false
	SimEngine.title_battle_view.clear()
	get_tree().change_scene_to_file("res://scenes/RTSStart.tscn")

func _to_flagship_hub() -> void:
	SimEngine.resume_from_title = false
	SimEngine.title_battle_view.clear()
	SimEngine.set_meta("open_campaign_hub", true)
	get_tree().change_scene_to_file("res://scenes/RTSStart.tscn")

func presentation_state() -> Dictionary:
	var movie_active: bool = _theater != null and _theater.is_playing
	return {
		"cinematic": _cinematic,
		"caption_visible": _captions.visible or movie_active,
		"movie_playing": movie_active,
		"movie_id": _theater.current_movie_id if movie_active else "",
		"voice_started": _voice_started, "result_visible": _result.visible,
		"restart_visible": restart_picker_visible(),
		"restart_difficulty": Campaign.DIFFICULTIES[_restart_difficulty.selected] if restart_picker_visible() else "",
	}
