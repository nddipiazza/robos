extends CanvasLayer

var panel: PanelContainer
var difficulty: OptionButton
var strategy: OptionButton
var speed: OptionButton
var was_paused: bool = false
var tabs: TabContainer
var coop_difficulty: OptionButton
var coop_intensity: OptionButton
var address: LineEdit
var port: SpinBox
var host_button: Button
var join_button: Button
var hosted_row: HBoxContainer
var seat_invite: LineEdit
var start_coop_button: Button
var leave_button: Button
var surrender_button: Button
var network_status: Label
var mutator_details: Label
var resume: Button
var editor_button: Button
var displayed_run := 0

func _ready() -> void:
	layer = 10
	panel = PanelContainer.new()
	panel.position = Vector2(610, 195)
	panel.custom_minimum_size = Vector2(700, 0)
	var style = StyleBoxFlat.new()
	style.bg_color = Color("#111b27")
	style.border_color = Color("#426578")
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var margin = MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	panel.add_child(margin)
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	var title = Label.new()
	title.text = "STARFALL COMMAND"
	title.add_theme_font_size_override("font_size", 32)
	box.add_child(title)
	tabs = TabContainer.new()
	box.add_child(tabs)
	var skirmish := _tab("Skirmish")
	_label(skirmish, "Frontier Hunters", 23)
	_label(skirmish, "1 player vs AI  ·  Destroy every opposing structure.", 16)
	difficulty = _option(skirmish, "AI difficulty", ["Easy", "Normal", "Hard"], 1)
	strategy = _option(skirmish, "AI strategy", ["Rush", "Balanced", "Economy", "Siege"], 1)
	speed = _option(skirmish, "Game speed", ["1×", "2×", "4×", "8×"], 0)
	_button(skirmish, "Start new match", _start)

	var coop := _tab("Co-op")
	_label(coop, "The Lantern Vault", 23)
	_label(coop, "2 players  ·  Hold the temple through nine Gnarl raids.", 16)
	coop_difficulty = _option(coop, "Difficulty", ["Easy", "Medium", "Hard", "Brutal", "Brutal+"], 1)
	coop_intensity = _option(coop, "Mutator intensity", ["1", "2", "3", "4", "5", "6"], 0)
	coop_difficulty.item_selected.connect(func(_index): _refresh())
	var connection := HBoxContainer.new()
	connection.add_theme_constant_override("separation", 8)
	coop.add_child(connection)
	address = LineEdit.new()
	address.placeholder_text = "Host address"
	address.tooltip_text = "Enter your partner's IP address or hostname"
	address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	address.max_length = 253
	connection.add_child(address)
	_label(connection, "UDP port", 15)
	port = SpinBox.new()
	port.min_value = 1
	port.max_value = 65535
	port.value = RTSCoop.DEFAULT_PORT
	connection.add_child(port)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	coop.add_child(actions)
	host_button = _button(actions, "Host", func(): RTSCoop.host(int(port.value)))
	join_button = _button(actions, "Join", func(): RTSCoop.join(address.text, int(port.value)))
	start_coop_button = _button(actions, "Start mission", _start_coop)
	leave_button = _button(actions, "Leave co-op", RTSCoop.leave)
	hosted_row = HBoxContainer.new()
	hosted_row.add_theme_constant_override("separation", 8)
	coop.add_child(hosted_row)
	seat_invite = LineEdit.new()
	seat_invite.placeholder_text = "Paste your RobOS Game Server seat invite"
	seat_invite.max_length = 300
	seat_invite.secret = true
	seat_invite.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hosted_row.add_child(seat_invite)
	var hosted_button := _button(hosted_row, "Join hosted room", _join_hosted)
	hosted_button.size_flags_horizontal = Control.SIZE_FILL
	seat_invite.text_submitted.connect(func(_text): _join_hosted())
	network_status = _label(coop, "", 16)
	network_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mutator_details = _label(coop, "", 15)
	mutator_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mutator_details.add_theme_color_override("font_color", Color("#efbd62"))
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	box.add_child(footer)
	resume = _button(footer, "Resume (F8)", toggle)
	surrender_button = _button(footer, "Surrender", _surrender)
	editor_button = _button(footer, "Map editor", func(): get_tree().change_scene_to_file("res://scenes/MapEditor.tscn"))
	RTSCoop.changed.connect(_refresh)
	_refresh()
	panel.hide()
	var explicit_scenario = false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario="):
			explicit_scenario = true
	if not explicit_scenario and SimEngine.rts_mode != "backend" and not SimEngine.editor_session.has("doc"):
		call_deferred("toggle")

func _tab(title: String) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.name = title
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	tabs.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)
	return box

func _label(parent: Control, value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

func _button(parent: Control, value: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size.y = 36
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _option(box: VBoxContainer, label_text: String, choices: Array, selected: int) -> OptionButton:
	var row = HBoxContainer.new()
	var label = Label.new()
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var option = OptionButton.new()
	option.custom_minimum_size.x = 210
	for choice in choices:
		option.add_item(choice)
	option.selected = selected
	row.add_child(option)
	box.add_child(row)
	return option

func toggle() -> void:
	if panel.visible:
		if not _can_resume():
			return
		panel.hide()
		if not RTSCoop.active():
			if not SimEngine.is_coop():
				SimEngine.sim_speed = float(1 << speed.selected)
			SimEngine.paused = was_paused
	else:
		if not RTSCoop.active():
			was_paused = SimEngine.paused
			SimEngine.paused = true
		panel.show()
		_refresh()

func _start() -> void:
	if RTSCoop.active():
		return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scenarios/frontier-hunters.jsonld"))
	data["difficulty"] = ["easy", "normal", "hard"][difficulty.selected]
	data["strategy"] = ["rush", "balanced", "economy", "siege"][strategy.selected]
	SimEngine.load_scenario_dict(data)
	SimEngine.sim_speed = float(1 << speed.selected)
	panel.hide()
	SimEngine.paused = false

func _start_coop() -> void:
	var mode: String = ["easy", "medium", "hard", "brutal", "brutal_plus"][coop_difficulty.selected]
	var intensity := coop_intensity.selected + 1 if mode == "brutal_plus" else 0
	if RTSCoop.start_match(mode, intensity) and not RTSCoop.active():
		was_paused = false
		panel.hide()

func _join_hosted() -> void:
	if RTSCoop.join_hosted(seat_invite.text):
		seat_invite.clear()

func _surrender() -> void:
	if RTSCoop.active():
		RTSCoop.surrender()
	else:
		SimEngine.surrender(RTSCoop.seat())
		SimEngine.paused = false
	panel.hide()

func _can_resume() -> bool:
	return not RTSCoop.active() or RTSCoop.ready_to_play or (RTSCoop.run_id > 0 and SimEngine.match_state.get("status") == "finished")

func _refresh() -> void:
	var connected := RTSCoop.active()
	if not connected:
		displayed_run = 0
	elif RTSCoop.ready_to_play and RTSCoop.run_id != displayed_run:
		displayed_run = RTSCoop.run_id
		panel.hide()
	var playing: bool = SimEngine.match_state.get("status") == "playing"
	var can_choose: bool = not connected or (RTSCoop.role == "host" and (RTSCoop.run_id == 0 or SimEngine.match_state.get("status") == "finished"))
	tabs.set_tab_disabled(0, connected)
	if connected:
		tabs.current_tab = 1
	address.editable = not connected
	port.editable = not connected
	coop_difficulty.get_parent().visible = can_choose
	coop_intensity.get_parent().visible = can_choose and coop_difficulty.selected == 4
	address.get_parent().visible = not connected
	host_button.visible = not connected
	join_button.visible = not connected
	hosted_row.visible = not connected
	start_coop_button.visible = RTSCoop.can_start()
	start_coop_button.text = "Start mission" if (connected and RTSCoop.has_human_partner()) else "Start with AI partner"
	leave_button.visible = connected
	resume.disabled = not _can_resume()
	editor_button.visible = not connected
	surrender_button.visible = playing and (not connected or RTSCoop.ready_to_play)
	network_status.text = RTSCoop.status if RTSCoop.status != "" else "Start solo with an AI partner, host a game, or join by address."
	var applied: PackedStringArray = []
	if SimEngine.is_coop() and not SimEngine.match_state.mutators.is_empty():
		applied.append("%d mutation points" % SimEngine.match_state.mutation_score)
		for entry in SimEngine.match_state.mutators:
			applied.append("%s (%d)  %s" % [entry.name, entry.rating, entry.detail])
	mutator_details.text = "\n".join(applied)
	mutator_details.visible = not applied.is_empty()
	if panel.visible:
		_fit_panel.call_deferred()

func _fit_panel() -> void:
	if panel.visible:
		panel.reset_size()
