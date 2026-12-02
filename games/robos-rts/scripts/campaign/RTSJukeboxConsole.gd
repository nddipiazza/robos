extends Control

signal closed
const ConsoleTheme = preload("res://scripts/campaign/RTSConsoleTheme.gd")
var song_title: Label
var lyrics: Label
var pause_button: Button
var next_button: Button
var close_button: Button
var _scroll: ScrollContainer
var _shown_track := -1

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.01, 0.025, 0.03, 0.88)
	add_child(shade)
	var panel := PanelContainer.new()
	panel.position = Vector2(300, 100)
	panel.size = Vector2(1320, 870)
	panel.add_theme_stylebox_override("panel", ConsoleTheme.style_box(ConsoleTheme.PANEL_BG, ConsoleTheme.TEAL_LINE, 2, 4, 36, 26))
	add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	panel.add_child(body)
	var heading_row := HBoxContainer.new()
	body.add_child(heading_row)
	var heading := _label("CANTINA JUKEBOX", 18, ConsoleTheme.TEAL_BRIGHT)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_row.add_child(heading)
	close_button = _button(heading_row, "Close", func(): closed.emit())
	song_title = _label("", 32, Color.WHITE)
	song_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(song_title)
	body.add_child(_label("Pathless Land · Bloodlines · Original recordings", 19, Color("#a4c2cf")))
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(_scroll)
	lyrics = _label("", 23, Color("#e2edf0"))
	lyrics.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lyrics.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lyrics.add_theme_constant_override("line_spacing", 7)
	_scroll.add_child(lyrics)
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 12)
	body.add_child(controls)
	_button(controls, "Previous", func(): RTSMusic.previous_jukebox_song())
	pause_button = _button(controls, "Pause", func(): RTSMusic.toggle_jukebox_pause())
	next_button = _button(controls, "Next song", func(): RTSMusic.cycle_jukebox())
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(spacer)
	_button(controls, "Album & lyrics", func(): OS.shell_open(RTSMusic.jukebox_state().lyrics_url))
	_button(controls, "Artist channel", func(): OS.shell_open(RTSMusic.ARTIST_CHANNEL_URL))
	body.add_child(_label("Songs continue automatically. Scroll to read the full lyric sheet.", 16, Color("#8aa9b5")))
	RTSMusic.jukebox_changed.connect(_refresh_song)

func open_player() -> void:
	if not RTSMusic.jukebox_state().active:
		RTSMusic.cycle_jukebox()
	_refresh_song()
	show()
	next_button.grab_focus()

func _refresh_song() -> void:
	var state := RTSMusic.jukebox_state()
	song_title.text = state.title
	lyrics.text = state.lyrics
	pause_button.text = "Resume" if state.paused else "Pause"
	if _shown_track != state.track:
		_scroll.scroll_vertical = 0
		_shown_track = state.track

func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(130, 48)
	ConsoleTheme.apply_emerald_button(button, 18)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", ConsoleTheme.body_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
