extends Control

# RTSStart.gd — StarCraft II-inspired Launch Stage & Top Mode Navigation Bar
# Persistent top navigation deck: HOME (Emblem) | CAMPAIGN | CO-OP | VERSUS | CUSTOM
# Right system cluster: RESUME (when paused) | CINEMATIC | OPTIONS | QUIT
# Home launch stage keeps the orbital planet & capital ship vista open, with
# sculpted StarCraft II spotlight cards, primary PLAY button, and status ticker.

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
const CoopPreview = preload("res://scripts/RTSCoopPreview.gd")
const CoopMutators = preload("res://scripts/engine/RTSCoopMutators.gd")
const CoopCommanders = preload("res://scripts/engine/RTSCoopCommanders.gd")

const SCENARIOS := [
	["starfall-canyon", "Starfall Canyon", "Three-faction showcase across canyon bridges"],
	["colony-macro-economy", "Colony Economy", "Gather crystal & aether, expand, and field an army"],
	["stutter-step-micro", "Rifleman Maneuvers", "Practice movement between carbine volleys"],
	["riflemen-vs-sporebursts", "Riflemen vs Sporebursts", "Split infantry lines before the Brood closes in"],
	["howitzer-canyon-defense", "Canyon Defense", "Hold a narrow canyon approach with emplaced Howitzers"],
	["phase-step-spire-walker-vs-monsters", "Aurelian Assault", "Master Phase Step teleports and Spire Walker cliff-striding"],
	["crowd-push-priority", "Choke Maneuvers", "Push heavy walkers and squads through tight ground"],
]

const COOP_DIFFICULTIES := [
	["easy", "CASUAL", "26:00 Clock (1.4× Faster · 18m 34s) · 5,000 HP Temple · 4:30 First Wave · Tech 1–3"],
	["medium", "NORMAL", "26:00 Clock (1.4× Faster · 18m 34s) · 5,000 HP Temple · 4:00 First Wave · +1/+1 Enemy"],
	["hard", "HARD", "26:00 Clock (1.4× Faster · 18m 34s) · 5,000 HP Temple · 3:30 First Wave · +2/+2 Enemy"],
	["brutal", "BRUTAL", "26:00 Clock (1.4× Faster · 18m 34s) · 5,000 HP Temple · 3:00 First Wave · Full Tech 7 & +3/+3"],
	["brutal_plus", "BRUTAL+", "26:00 Clock (1.4× Faster · 18m 34s) · Brutal Schedule + Random Mutators (Intensity 1–6)"],
]

class HeroAtmosphere extends Control:
	var _t := 0.0
	var _motes: Array[Dictionary] = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rng := RandomNumberGenerator.new()
		rng.seed = 90421
		for _i in range(44):
			_motes.append({
				"pos": Vector2(rng.randf_range(0.0, 1920.0), rng.randf_range(80.0, 980.0)),
				"vel": Vector2(rng.randf_range(4.0, 16.0), rng.randf_range(-5.0, 3.0)),
				"r": rng.randf_range(1.0, 2.4),
				"phase": rng.randf_range(0.0, TAU),
				"warm": rng.randf() < 0.28,
			})

	func _process(delta: float) -> void:
		_t += delta
		for m in _motes:
			var p: Vector2 = m["pos"] + m["vel"] * delta
			if p.x > 1940.0:
				p.x = -20.0
			if p.y < 70.0:
				p.y = 980.0
			elif p.y > 990.0:
				p.y = 75.0
			m["pos"] = p
		queue_redraw()

	func _draw() -> void:
		# Subtle orbital horizon bloom on the right stage
		var pulse := 0.85 + 0.15 * sin(_t * 0.9)
		draw_circle(Vector2(1380.0, 410.0), 340.0, Color(0.16, 0.56, 0.78, 0.045 * pulse))
		draw_circle(Vector2(1420.0, 395.0), 185.0, Color(0.42, 0.82, 0.98, 0.04 * pulse))
		for m in _motes:
			var tw := 0.35 + 0.65 * (0.5 + 0.5 * sin(_t * 1.8 + float(m["phase"])))
			var c := Color(1.0, 0.78, 0.42, 0.30 * tw) if bool(m["warm"]) else Color(0.62, 0.90, 1.0, 0.34 * tw)
			draw_circle(m["pos"], float(m["r"]), c)

var _bypassing := false
var _leaving := false
var _page := "main"
var _display_font: SystemFont

var _top_bar: Control
var _nav_tabs: Dictionary = {}
var _top_resume_btn: Button

var _home: Control
var _home_primary_btn: Button
var _campaign_card_caption: Label
var _coop_card_caption: Label

var _coop: Control
var _coop_diff_id := "medium"
var _coop_intensity := 1
var _coop_diff_buttons: Dictionary = {}
var _coop_diff_detail: Label
var _coop_mutator_row: HBoxContainer
var _coop_intensity_buttons: Array[Button] = []
var _coop_mutator_detail: Label
var _coop_partner_mode := "solo"
var _coop_partner_tabs: Dictionary = {}
var _coop_solo_box: Control
var _coop_watch_box: Control
var _coop_lan_box: Control
var _coop_hosted_box: Control
var _coop_address: LineEdit
var _coop_port: SpinBox
var _coop_invite: LineEdit
var _coop_host_btn: Button
var _coop_join_btn: Button
var _coop_join_hosted_btn: Button
var _coop_leave_btn: Button
var _coop_play_btn: Button
var _coop_status_label: Label
var _coop_seat_summary: Label
var _coop_profile: Dictionary = {}
var _coop_editing_seat: int = 1
var _coop_seat_tabs: Dictionary = {}
var _coop_cmd_cards: Dictionary = {}
var _coop_prestige_buttons: Array[Button] = []
var _coop_cmd_kit_label: Label
var _coop_prestige_adv_label: Label
var _coop_prestige_dis_label: Label
var _coop_masteries_btn: Button
var _coop_mastery_modal: Control
var _coop_mastery_cmd_id: String = "marshal_vale"
var _coop_mastery_cmd_tabs: Dictionary = {}
var _coop_mastery_rows: Array[Dictionary] = []
var _coop_mastery_left: Label

var _versus_bar: Control
var _versus_tabs: Dictionary = {}
var _scenarios: Control
var _scenario_desc: Label
var _selected_scenario_slug := "starfall-canyon"

var _replays: Control
var _replays_entries: Array[Dictionary] = []
var _selected_replay_idx: int = -1
var _selected_replay_data: Dictionary = {}
var _replay_list: ItemList
var _replay_meta_title: Label
var _replay_meta_detail: Label
var _replay_action_log: RichTextLabel
var _replay_watch_btn: Button
var _replay_delete_btn: Button
var _replay_browser_filter: String = "key"
var _replay_filter_btns: Dictionary = {}

var _campaign: Control
var _campaign_entry: Control
var _campaign_continue: Button
var _campaign_archive: Button
var _campaign_new: Button
var _campaign_status_label: Label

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
var _bottom_bar: Control
var _status_ticker: Label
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

	_display_font = SystemFont.new()
	_display_font.font_names = PackedStringArray(["Bahnschrift", "DIN Alternate", "Segoe UI Semibold", "DejaVu Sans"])
	_display_font.font_weight = 700

	_build_background()
	_build_top_bar()
	_build_main_page()
	_build_coop_page()
	_build_versus_bar()
	_build_scenario_page()
	_build_replays_page()
	if not OS.has_feature("web"):
		_build_online_page()
		RTSNetwork.status_changed.connect(_update_online_status)
	RTSCoop.changed.connect(_refresh_coop_state)
	_build_campaign_page()
	_build_bottom_bar()

	_leave_confirmation = LeaveConfirmation.new()
	add_child(_leave_confirmation)

	_refresh_nav_state()
	_refresh_coop_state()
	if _first_button:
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
	if DisplayServer.get_name() == "headless" or SimEngine.rts_mode in ["backend", "dedicated"]:
		return true
	for arg in OS.get_cmdline_user_args():
		if arg == "--skip-title" or arg.begins_with("--scenario="):
			return true
	return false

# ---------------------------------------------------------------------------
# Background & Atmospheric Orbital Stage
# ---------------------------------------------------------------------------
func _build_background() -> void:
	var background := ColorRect.new()
	background.color = Color("#050b14")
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

	# Left cinematic shadow gradient so hero emblem & cards read crisply while keeping the planet open
	var left_shade := TextureRect.new()
	var left_grad := Gradient.new()
	left_grad.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	left_grad.colors = PackedColorArray([
		Color(0.015, 0.035, 0.065, 0.78),
		Color(0.015, 0.035, 0.065, 0.28),
		Color(0.01, 0.02, 0.04, 0.04),
	])
	var left_tex := GradientTexture2D.new()
	left_tex.gradient = left_grad
	left_tex.fill_to = Vector2(1.0, 0.0)
	left_shade.texture = left_tex
	left_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	left_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(left_shade)
	left_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Bottom deck vignette for SC2 spotlight cards & status bar
	var bottom_shade := TextureRect.new()
	var bot_grad := Gradient.new()
	bot_grad.offsets = PackedFloat32Array([0.0, 0.58, 1.0])
	bot_grad.colors = PackedColorArray([
		Color(0.01, 0.02, 0.04, 0.0),
		Color(0.015, 0.03, 0.055, 0.22),
		Color(0.015, 0.03, 0.055, 0.88),
	])
	var bot_tex := GradientTexture2D.new()
	bot_tex.gradient = bot_grad
	bot_tex.fill_to = Vector2(0.0, 1.0)
	bottom_shade.texture = bot_tex
	bottom_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bottom_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bottom_shade)
	bottom_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var atmosphere := HeroAtmosphere.new()
	add_child(atmosphere)
	atmosphere.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

# ---------------------------------------------------------------------------
# StarCraft II Persistent Top Mode Navigation Bar
# ---------------------------------------------------------------------------
func _build_top_bar() -> void:
	_top_bar = Control.new()
	_top_bar.position = Vector2.ZERO
	_top_bar.size = Vector2(1920, 82)
	add_child(_top_bar)

	var deck := Panel.new()
	deck.position = Vector2.ZERO
	deck.size = Vector2(1920, 78)
	deck.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var deck_style := StyleBoxFlat.new()
	deck_style.bg_color = Color(0.03, 0.065, 0.105, 0.94)
	deck_style.border_width_bottom = 2
	deck_style.border_color = Color("#2e617d")
	deck_style.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	deck_style.shadow_size = 10
	deck.add_theme_stylebox_override("panel", deck_style)
	_top_bar.add_child(deck)

	var top_trim := ColorRect.new()
	top_trim.position = Vector2(0, 0)
	top_trim.size = Vector2(1920, 2)
	top_trim.color = Color("#58b9d6")
	top_trim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar.add_child(top_trim)

	# Home Crest Button (far left, like SC2's emblem button)
	var home_btn := _nav_tab_button("home", "◈  STARFALL", Vector2(24, 10), Vector2(214, 58), _show_home, true)
	_top_bar.add_child(home_btn)
	_nav_tabs["home"] = home_btn
	_menu_buttons["nav_home"] = home_btn

	# Primary Mode Tabs: CAMPAIGN | CO-OP | VERSUS | CUSTOM | REPLAYS
	var tab_defs := [
		["campaign", "CAMPAIGN", _open_campaign],
		["coop", "CO-OP", _open_coop],
		["skirmish", "VERSUS", _open_versus],
		["scenarios", "CUSTOM", _open_scenarios],
		["replays", "REPLAYS", _open_replays],
	]
	var x := 250.0
	for entry in tab_defs:
		var tab_id: String = entry[0]
		var tab := _nav_tab_button(tab_id, entry[1], Vector2(x, 10), Vector2(168, 58), entry[2], false)
		_top_bar.add_child(tab)
		_nav_tabs[tab_id] = tab
		_menu_buttons["nav_" + tab_id] = tab
		x += 176.0

	# Right Utility Cluster: RESUME (when available) | CINEMATIC | SETTINGS | QUIT
	_top_resume_btn = _utility_button("RESUME BATTLE", Vector2(1176, 15), Vector2(208, 48), _resume, true)
	_top_bar.add_child(_top_resume_btn)
	_menu_buttons["top_resume"] = _top_resume_btn

	var cine_btn := _utility_button("CINEMATIC", Vector2(1400, 15), Vector2(156, 48), _play_standalone_intro, false)
	_top_bar.add_child(cine_btn)
	_menu_buttons["intro_movie"] = cine_btn

	var opt_btn := _utility_button("SETTINGS", Vector2(1568, 15), Vector2(156, 48), func(): _open_options(MatchMenu.Layout.SETTINGS, "settings"), false)
	_top_bar.add_child(opt_btn)
	_menu_buttons["settings"] = opt_btn
	_nav_tabs["settings"] = opt_btn

	var quit_btn := _utility_button("QUIT", Vector2(1736, 15), Vector2(156, 48), func():
		_confirm_replacing_battle("Quit Starfall Command?", func(): get_tree().quit()), false)
	_top_bar.add_child(quit_btn)
	_menu_buttons["quit"] = quit_btn

func _nav_tab_button(id: String, title: String, pos: Vector2, sz: Vector2, callback: Callable, is_emblem: bool) -> Button:
	var b := Button.new()
	b.text = title
	b.position = pos
	b.size = sz
	b.custom_minimum_size = sz
	b.add_theme_font_override("font", _display_font)
	b.add_theme_font_size_override("font_size", 19 if is_emblem else 22)
	b.pressed.connect(callback)
	_nav_tabs[id] = b
	return b

func _utility_button(title: String, pos: Vector2, sz: Vector2, callback: Callable, gold_accent: bool) -> Button:
	var b := Button.new()
	b.text = title
	b.position = pos
	b.size = sz
	b.custom_minimum_size = sz
	b.add_theme_font_override("font", _display_font)
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_color_override("font_color", Color("#fff3d1") if gold_accent else Color("#d2e7f4"))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	var fill := Color(0.28, 0.18, 0.05, 0.94) if gold_accent else Color(0.06, 0.12, 0.19, 0.90)
	var edge := Color("#f5b841") if gold_accent else Color("#355c73")
	var hover_fill := Color(0.40, 0.25, 0.07, 0.98) if gold_accent else Color(0.11, 0.22, 0.32, 0.96)
	b.add_theme_stylebox_override("normal", _sc2_box(fill, edge, 1, 2 if gold_accent else 1, 4))
	b.add_theme_stylebox_override("hover", _sc2_box(hover_fill, Color("#ffd470") if gold_accent else Color("#74d4ea"), 1, 3, 4))
	b.add_theme_stylebox_override("pressed", _sc2_box(hover_fill.lightened(0.08), Color.WHITE, 1, 3, 4))
	b.add_theme_stylebox_override("focus", _focus_box(Color("#ffd470") if gold_accent else Color("#74d4ea")))
	b.pressed.connect(callback)
	return b

func _refresh_nav_state() -> void:
	var hub_fullscreen := _campaign != null and _campaign.visible
	if _top_bar:
		_top_bar.visible = not hub_fullscreen
	if _bottom_bar:
		_bottom_bar.visible = not hub_fullscreen
	if _top_resume_btn:
		_top_resume_btn.visible = SimEngine.resume_from_title
		_top_resume_btn.text = "RESUME MISSION" if SimEngine.campaign != null else "RESUME BATTLE"
	var active_tab := _page
	if active_tab == "main":
		active_tab = "home"
	elif active_tab == "online":
		active_tab = "skirmish"
	for id in ["home", "campaign", "coop", "skirmish", "scenarios", "replays"]:
		if not _nav_tabs.has(id):
			continue
		var btn: Button = _nav_tabs[id]
		var is_active: bool = (str(id) == active_tab)
		var is_home: bool = (str(id) == "home")
		var normal := StyleBoxFlat.new()
		normal.bg_color = Color(0.10, 0.23, 0.34, 0.96) if is_active else (Color(0.05, 0.11, 0.18, 0.88) if is_home else Color(0.045, 0.095, 0.155, 0.82))
		normal.border_color = Color("#7be3f8") if is_active else Color("#284c61")
		normal.set_border_width_all(1)
		normal.border_width_bottom = 4 if is_active else 1
		normal.border_width_top = 2 if is_active else 1
		normal.set_corner_radius_all(3)
		var hover := normal.duplicate() as StyleBoxFlat
		hover.bg_color = Color(0.14, 0.30, 0.43, 0.98)
		hover.border_color = Color("#9cf0ff")
		hover.border_width_bottom = 4
		btn.add_theme_stylebox_override("normal", normal)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_stylebox_override("pressed", hover)
		btn.add_theme_stylebox_override("focus", _focus_box(Color("#8be9fd")))
		btn.add_theme_color_override("font_color", Color("#ffffff") if is_active else (Color("#9ee7f5") if is_home else Color("#cde2f0")))
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
	if _versus_bar:
		_versus_bar.visible = _page in ["skirmish", "online"]
		for sub_id in _versus_tabs:
			var sbtn: Button = _versus_tabs[sub_id]
			var on: bool = (str(sub_id) == _page)
			sbtn.add_theme_stylebox_override("normal", _sc2_box(
				Color(0.11, 0.25, 0.36, 0.96) if on else Color(0.05, 0.10, 0.16, 0.88),
				Color("#7be3f8") if on else Color("#2d5268"), 1, 3 if on else 1, 4))
			sbtn.add_theme_color_override("font_color", Color.WHITE if on else Color("#b5cfdf"))

# ---------------------------------------------------------------------------
# Original SC2-Style Main Launch Stage ("main")
# ---------------------------------------------------------------------------
func _build_main_page() -> void:
	_home = Control.new()
	_home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_home)

	# Upper-left sculpted Starfall Command hero crest (leaves center/right planet & starship wide open)
	var overline := _label(_home, "ROBOS  ·  SECTOR COMMAND", 16, Color("#7fd6ea"))
	overline.add_theme_font_override("font", _display_font)
	overline.position = Vector2(96, 128)

	var headline := _label(_home, "STARFALL COMMAND", 68, Color("#eef7ff"))
	headline.add_theme_font_override("font", _display_font)
	headline.add_theme_color_override("font_shadow_color", Color(0.02, 0.08, 0.15, 0.92))
	headline.add_theme_constant_override("shadow_offset_x", 0)
	headline.add_theme_constant_override("shadow_offset_y", 4)
	headline.position = Vector2(92, 148)

	var subtitle := _label(_home, "R E A L - T I M E   S T R A T E G Y", 21, Color("#7cd8eb"))
	subtitle.add_theme_font_override("font", _display_font)
	subtitle.position = Vector2(98, 250)

	var crest_rule := ColorRect.new()
	crest_rule.position = Vector2(98, 292)
	crest_rule.size = Vector2(516, 2)
	crest_rule.color = Color("#4687a3")
	crest_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home.add_child(crest_rule)

	var tagline := _label(_home, "Three Asymmetric Factions  ·  29-Mission Campaign  ·  2-Commander Co-op Defense", 17, Color("#c3daea"))
	tagline.position = Vector2(98, 308)

	# SC2 Left Primary Action Cluster (oversized glowing amber PLAY button + quick launch)
	if SimEngine.resume_from_title:
		var resume_title := "RESUME MISSION" if SimEngine.campaign != null else "RESUME MATCH"
		_home_primary_btn = _primary_play_button(_home, resume_title, "Return to paused battlefield", Vector2(96, 566), Vector2(364, 78), _resume)
		_menu_buttons["resume"] = _home_primary_btn
		_first_button = _home_primary_btn
	else:
		_home_primary_btn = _primary_play_button(_home, "CO-OP: LANTERN VAULT", "Launch or configure 2-Commander Defense", Vector2(96, 566), Vector2(364, 78), _open_coop)
		_first_button = _home_primary_btn
	_menu_buttons["home_primary"] = _home_primary_btn

	var quick_campaign := _secondary_stage_button(_home, "ENTER CAMPAIGN", Vector2(476, 566), Vector2(228, 78), _open_campaign)
	var quick_editor := _secondary_stage_button(_home, "MAP EDITOR", Vector2(718, 566), Vector2(196, 78), func(): _change_scene(EDITOR_SCENE))
	_menu_buttons["editor"] = quick_editor
	if not _first_button:
		_first_button = quick_campaign

	# SC2 Lower-Stage Spotlight Cards (3 sculpted Battle.net-style mode cards docked along y=668..982)
	var card_cam := _build_spotlight_card(
		_home,
		"campaign",
		Vector2(96, 668),
		Vector2(548, 312),
		"STORY CAMPAIGN",
		"ASHFALL SIGNAL",
		Color("#f5b841"),
		"Command the Meridian cruiser across 29 operations, unlock armory refits, and replay missions from the archive.",
		"OPEN CAMPAIGN  ▸",
		_open_campaign
	)
	_campaign_card_caption = card_cam["status"]

	var card_coop := _build_spotlight_card(
		_home,
		"coop",
		Vector2(668, 668),
		Vector2(584, 312),
		"CO-OP DEFENSE  ·  1–2 COMMANDERS",
		"THE LANTERN VAULT",
		Color("#49d6f2"),
		"Defend the 5,000 HP Lantern Temple for 26:00 across three wheel spokes & a void chasm against a rolled enemy race, Hybrid elites, Hub drop blitzes, and Vault Borer bosses.",
		"OPEN CO-OP LOBBY  ▸",
		_open_coop,
		true
	)
	_coop_card_caption = card_coop["status"]

	var card_vs := _build_spotlight_card(
		_home,
		"skirmish",
		Vector2(1276, 668),
		Vector2(548, 312),
		"COMPETITIVE & SANDBOX",
		"VERSUS",
		Color("#f0645a"),
		"Battle customizable AI strategies across Frontier Hunters & skirmish maps, join Online 1v1 matches, or practice micro showcases.",
		"OPEN VERSUS  ▸",
		_open_versus
	)
	card_vs["status"].text = "Meridian Guard  ·  Gnarl Brood  ·  Aurelian Concord"
	if not OS.has_feature("web"):
		var online_pill := _utility_button("ONLINE 1v1", Vector2(1684, 701), Vector2(120, 36), _open_online, false)
		online_pill.add_theme_font_size_override("font_size", 15)
		_home.add_child(online_pill)
		_menu_buttons["online"] = online_pill
	var scen_pill := _utility_button("SCENARIOS", Vector2(1552, 701), Vector2(124, 36), _open_scenarios, false)
	scen_pill.add_theme_font_size_override("font_size", 15)
	_home.add_child(scen_pill)
	_menu_buttons["scenarios"] = scen_pill
	var rep_pill := _utility_button("REPLAYS", Vector2(1432, 701), Vector2(112, 36), _open_replays, false)
	rep_pill.add_theme_font_size_override("font_size", 15)
	_home.add_child(rep_pill)
	_menu_buttons["replays"] = rep_pill

	_refresh_home_cards()

func _build_spotlight_card(parent: Control, id: String, pos: Vector2, sz: Vector2, category: String, title: String, accent: Color, body_text: String, cta: String, callback: Callable, with_coop_map: bool = false) -> Dictionary:
	var card := Panel.new()
	card.position = pos
	card.size = sz
	card.clip_contents = true
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.035, 0.075, 0.125, 0.90)
	st.border_color = Color(accent.r, accent.g, accent.b, 0.62)
	st.set_border_width_all(1)
	st.border_width_top = 4
	st.set_corner_radius_all(5)
	st.shadow_color = Color(0, 0, 0, 0.50)
	st.shadow_size = 10
	card.add_theme_stylebox_override("panel", st)
	parent.add_child(card)

	var text_w := sz.x - (214.0 if with_coop_map else 44.0)

	var cat := _label(card, category, 14, accent)
	cat.add_theme_font_override("font", _display_font)
	cat.position = Vector2(22, 18)

	var head := _label(card, title, 31, Color("#f1f8ff"))
	head.add_theme_font_override("font", _display_font)
	head.position = Vector2(22, 40)

	_wrapped_label(card, body_text, 15, Color("#b8cede"), Vector2(22, 86), Vector2(text_w, 108))

	if with_coop_map:
		var mini := CoopPreview.new()
		mini.compact = true
		mini.position = Vector2(sz.x - 180.0, 48.0)
		mini.size = Vector2(158.0, 150.0)
		mini.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(mini)

	var status := _label(card, "", 15, Color("#8ad7ea"))
	status.position = Vector2(22, 206)
	status.size = Vector2(sz.x - 44.0, 24)

	var action := Button.new()
	action.text = cta
	action.position = Vector2(22, 244)
	action.size = Vector2(sz.x - 44.0, 48)
	action.add_theme_font_override("font", _display_font)
	action.add_theme_font_size_override("font_size", 19)
	action.add_theme_color_override("font_color", Color("#f4fbff"))
	action.add_theme_color_override("font_hover_color", Color.WHITE)
	action.add_theme_stylebox_override("normal", _sc2_box(Color(0.08, 0.17, 0.26, 0.95), accent.darkened(0.15), 1, 3, 4))
	action.add_theme_stylebox_override("hover", _sc2_box(Color(0.14, 0.28, 0.40, 0.98), accent.lightened(0.2), 1, 4, 4))
	action.add_theme_stylebox_override("pressed", _sc2_box(Color(0.18, 0.34, 0.48, 1.0), Color.WHITE, 1, 4, 4))
	action.add_theme_stylebox_override("focus", _focus_box(accent))
	action.pressed.connect(callback)
	card.add_child(action)
	_menu_buttons[id] = action
	return {"card": card, "button": action, "status": status}

func _refresh_home_cards() -> void:
	if _campaign_card_caption:
		var profile := Campaign.profile()
		var done: int = profile.get("completed", []).size()
		if bool(profile.get("started", false)):
			_campaign_card_caption.text = "Active Campaign  ·  %d / %d Operations Completed" % [done, Campaign.MISSIONS.size()]
		else:
			_campaign_card_caption.text = "Ready to Deploy  ·  %d Operations Available" % Campaign.MISSIONS.size()
	if _coop_card_caption:
		if RTSCoop.active():
			_coop_card_caption.text = RTSCoop.status
		else:
			_coop_card_caption.text = "Solo + AI Partner  ·  Watch AI Play  ·  2-Player LAN & Hosted"

# ---------------------------------------------------------------------------
# StarCraft II Dedicated Co-op Missions Screen ("coop")
# ---------------------------------------------------------------------------
func _build_coop_page() -> void:
	_coop = Control.new()
	_coop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_coop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_coop)

	# Left Dossier Panel: The Lantern Vault Tactical Map + Mission Objectives
	var left_panel := _sc2_panel(_coop, Vector2(96, 108), Vector2(616, 796), Color("#46cbe8"))
	var over := _label(left_panel, "CO-OP MISSION  ·  DEFENSIVE BASIN", 15, Color("#67dbef"))
	over.add_theme_font_override("font", _display_font)
	over.position = Vector2(26, 20)

	var mtitle := _label(left_panel, "THE LANTERN VAULT", 38, Color("#f2f8ff"))
	mtitle.add_theme_font_override("font", _display_font)
	mtitle.position = Vector2(26, 42)

	var preview := CoopPreview.new()
	preview.position = Vector2(26, 96)
	preview.size = Vector2(564, 384)
	left_panel.add_child(preview)

	var legend := _wrapped_label(left_panel, "⬢ Lantern Temple   ·   ● Hubs (9:00 & 6:00)   ·   ■ Basalt Rocks   ·   ◆ Rift Monoliths", 14, Color("#9ec0d4"), Vector2(26, 488), Vector2(564, 28))
	legend.clip_text = false

	var obj_head := _label(left_panel, "PRIMARY & BONUS OBJECTIVES", 17, Color("#f5b841"))
	obj_head.add_theme_font_override("font", _display_font)
	obj_head.position = Vector2(26, 522)

	_wrapped_label(left_panel,
		"• Defend the 5,000 HP Lantern Temple for 26:00 against a rolled enemy race.\n" +
		"• Hold the open SW Main Ramp early; brace for 9:00 NW & SE rock-breakers.\n" +
		"• Repel NE Chasm flyers, Central Hub drop blitzes, and Vault Borer bosses.\n" +
		"• Bonus: Shatter the 3 storm-defended Rift Monoliths off the wheel spokes.",
		14, Color("#d4e6f2"), Vector2(26, 548), Vector2(564, 172))

	_coop_seat_summary = _wrapped_label(left_panel, "", 15, Color("#8fe8c8"), Vector2(26, 720), Vector2(564, 62))

	_coop_profile = CoopCommanders.load_profile()
	RTSCoop.configured_commanders = CoopCommanders.build_lobby_payload(_coop_profile)

	# Right Setup Panel: Commanders + Prestige + Masteries, Difficulty & Partner Mode
	var right_panel := _sc2_panel(_coop, Vector2(736, 108), Vector2(1088, 796), Color("#3b6e8c"))

	var cmd_head := _label(right_panel, "1. CO-OP COMMANDERS, PRESTIGE & MASTERIES (LEVEL 15)", 17, Color("#8adbf0"))
	cmd_head.add_theme_font_override("font", _display_font)
	cmd_head.position = Vector2(28, 14)

	# Seat 1 / Seat 2 selector tabs + Masteries button
	for s_idx in [1, 2]:
		var sbtn := Button.new()
		sbtn.position = Vector2(28 + (s_idx - 1) * 356, 42)
		sbtn.size = Vector2(344, 38)
		sbtn.add_theme_font_override("font", _display_font)
		sbtn.add_theme_font_size_override("font_size", 15)
		sbtn.pressed.connect(_select_coop_editing_seat.bind(s_idx))
		right_panel.add_child(sbtn)
		_coop_seat_tabs[s_idx] = sbtn
		_menu_buttons["coop_seat_%d" % s_idx] = sbtn

	_coop_masteries_btn = Button.new()
	_coop_masteries_btn.text = "★ MASTERIES"
	_coop_masteries_btn.position = Vector2(760, 42)
	_coop_masteries_btn.size = Vector2(300, 38)
	_coop_masteries_btn.add_theme_font_override("font", _display_font)
	_coop_masteries_btn.add_theme_font_size_override("font_size", 15)
	_coop_masteries_btn.add_theme_stylebox_override("normal", _sc2_box(Color(0.20, 0.14, 0.04, 0.96), Color("#f5b841"), 1, 3, 4))
	_coop_masteries_btn.add_theme_stylebox_override("hover", _sc2_box(Color(0.28, 0.20, 0.06, 1.0), Color("#ffd875"), 1, 3, 4))
	_coop_masteries_btn.add_theme_color_override("font_color", Color("#fff2cc"))
	_coop_masteries_btn.pressed.connect(_open_coop_mastery_modal)
	right_panel.add_child(_coop_masteries_btn)
	_menu_buttons["coop_masteries"] = _coop_masteries_btn

	# 3 Playable Commander Cards (Marshal Vale, Brood Matriarch Vaelis, Hierarch Neral)
	var card_row := HBoxContainer.new()
	card_row.position = Vector2(28, 88)
	card_row.add_theme_constant_override("separation", 15)
	right_panel.add_child(card_row)
	for cid in CoopCommanders.COMMANDER_ORDER:
		var cdef := CoopCommanders.get_commander_def(cid)
		var cbtn := Button.new()
		cbtn.custom_minimum_size = Vector2(334, 128)
		cbtn.clip_contents = true
		cbtn.pressed.connect(_select_coop_commander.bind(cid))
		card_row.add_child(cbtn)
		_coop_cmd_cards[cid] = cbtn
		_menu_buttons["coop_cmd_" + cid] = cbtn

		var fac_lbl := _label(cbtn, str(cdef["faction_label"]).to_upper() + "  ·  LVL 15", 12, Color(str(cdef["accent"])).lightened(0.25))
		fac_lbl.name = "Faction"
		fac_lbl.add_theme_font_override("font", _display_font)
		fac_lbl.position = Vector2(14, 10)
		fac_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var cname := _label(cbtn, str(cdef["name"]).to_upper(), 20, Color("#f4faff"))
		cname.add_theme_font_override("font", _display_font)
		cname.position = Vector2(14, 28)
		cname.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var arch_lbl := _wrapped_label(cbtn, str(cdef["archetype"]), 13, Color("#c7dceb"), Vector2(14, 56), Vector2(306, 22))
		arch_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var syn_lbl := _wrapped_label(cbtn, "Allied: " + str(cdef["allied_passive_desc"]), 12, Color("#9fe6c8"), Vector2(14, 80), Vector2(306, 40))
		syn_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Active Commander Kit & Prestige Talent Card (P0-P3)
	var prestige_card := Panel.new()
	prestige_card.position = Vector2(28, 224)
	prestige_card.size = Vector2(1032, 150)
	prestige_card.add_theme_stylebox_override("panel", _sc2_box(Color(0.04, 0.08, 0.13, 0.95), Color("#355c75"), 1, 2, 4))
	right_panel.add_child(prestige_card)

	_coop_cmd_kit_label = _wrapped_label(prestige_card, "", 13, Color("#d4e7f5"), Vector2(16, 10), Vector2(1000, 38))

	var p_lbl := _label(prestige_card, "PRESTIGE TALENT:", 14, Color("#f5b841"))
	p_lbl.add_theme_font_override("font", _display_font)
	p_lbl.position = Vector2(16, 56)

	var prow := HBoxContainer.new()
	prow.position = Vector2(174, 49)
	prow.add_theme_constant_override("separation", 10)
	prestige_card.add_child(prow)
	_coop_prestige_buttons.clear()
	for ptier in range(4):
		var pr_btn := Button.new()
		pr_btn.custom_minimum_size = Vector2(202, 34)
		pr_btn.add_theme_font_override("font", _display_font)
		pr_btn.add_theme_font_size_override("font_size", 14)
		pr_btn.pressed.connect(_select_coop_prestige.bind(ptier))
		prow.add_child(pr_btn)
		_coop_prestige_buttons.append(pr_btn)
		_menu_buttons["coop_prestige_%d" % ptier] = pr_btn

	_coop_prestige_adv_label = _wrapped_label(prestige_card, "", 13, Color("#89ebb8"), Vector2(16, 91), Vector2(1000, 24))
	_coop_prestige_dis_label = _wrapped_label(prestige_card, "", 13, Color("#ff9c8a"), Vector2(16, 116), Vector2(1000, 24))

	# Section 2: Difficulty & Brutal+ Mutators
	var diff_head := _label(right_panel, "2. MISSION DIFFICULTY & BRUTAL+ MUTATORS", 16, Color("#8adbf0"))
	diff_head.add_theme_font_override("font", _display_font)
	diff_head.position = Vector2(28, 384)

	var diff_row := HBoxContainer.new()
	diff_row.position = Vector2(28, 410)
	diff_row.add_theme_constant_override("separation", 12)
	right_panel.add_child(diff_row)
	for entry in COOP_DIFFICULTIES:
		var did: String = entry[0]
		var dbtn := Button.new()
		dbtn.text = entry[1]
		dbtn.custom_minimum_size = Vector2(196, 40)
		dbtn.add_theme_font_override("font", _display_font)
		dbtn.add_theme_font_size_override("font_size", 17)
		dbtn.pressed.connect(_select_coop_difficulty.bind(did))
		diff_row.add_child(dbtn)
		_coop_diff_buttons[did] = dbtn
		_menu_buttons["coop_diff_" + did] = dbtn

	_coop_diff_detail = _label(right_panel, "", 14, Color("#dcecf7"))
	_coop_diff_detail.position = Vector2(28, 456)

	var mut_card := Panel.new()
	mut_card.position = Vector2(28, 480)
	mut_card.size = Vector2(1032, 74)
	mut_card.add_theme_stylebox_override("panel", _sc2_box(Color(0.05, 0.09, 0.14, 0.92), Color("#38586e"), 1, 2, 4))
	right_panel.add_child(mut_card)

	_coop_mutator_row = HBoxContainer.new()
	_coop_mutator_row.position = Vector2(14, 8)
	_coop_mutator_row.add_theme_constant_override("separation", 10)
	mut_card.add_child(_coop_mutator_row)
	for lvl in range(1, 7):
		var ibtn := Button.new()
		ibtn.text = "Brutal+ %d" % lvl
		ibtn.custom_minimum_size = Vector2(155, 32)
		ibtn.add_theme_font_override("font", _display_font)
		ibtn.add_theme_font_size_override("font_size", 15)
		ibtn.pressed.connect(_select_coop_intensity.bind(lvl))
		_coop_mutator_row.add_child(ibtn)
		_coop_intensity_buttons.append(ibtn)

	_coop_mutator_detail = _wrapped_label(mut_card, "", 12, Color("#b9d0e0"), Vector2(16, 46), Vector2(1000, 22))

	# Section 3: Partner & Session Mode
	var part_head := _label(right_panel, "3. PARTNER & NETWORK SESSION", 16, Color("#8adbf0"))
	part_head.add_theme_font_override("font", _display_font)
	part_head.position = Vector2(28, 564)

	var ptab_row := HBoxContainer.new()
	ptab_row.position = Vector2(28, 590)
	ptab_row.add_theme_constant_override("separation", 12)
	right_panel.add_child(ptab_row)
	for pdef in [
		["solo", "SOLO + AI PARTNER"],
		["watch_ai", "WATCH AI PLAY"],
		["lan", "2-PLAYER (LAN / IP)"],
		["hosted", "HOSTED SERVER"],
	]:
		var pid: String = pdef[0]
		var pbtn := Button.new()
		pbtn.text = pdef[1]
		pbtn.custom_minimum_size = Vector2(249, 38)
		pbtn.add_theme_font_override("font", _display_font)
		pbtn.add_theme_font_size_override("font_size", 15)
		pbtn.pressed.connect(_select_coop_partner_mode.bind(pid))
		ptab_row.add_child(pbtn)
		_coop_partner_tabs[pid] = pbtn
		_menu_buttons["coop_mode_" + pid] = pbtn

	var session_card := Panel.new()
	session_card.position = Vector2(28, 636)
	session_card.size = Vector2(1032, 108)
	session_card.clip_contents = true
	session_card.add_theme_stylebox_override("panel", _sc2_box(Color(0.04, 0.08, 0.13, 0.94), Color("#2f556d"), 1, 2, 4))
	right_panel.add_child(session_card)

	# Sub-panel A: Solo with AI Commander
	_coop_solo_box = Control.new()
	_coop_solo_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	session_card.add_child(_coop_solo_box)
	var solo_title := _label(_coop_solo_box, "Deploy Seat 1 Commander with Seat 2 AI Partner", 19, Color("#eef7ff"))
	solo_title.add_theme_font_override("font", _display_font)
	solo_title.position = Vector2(20, 12)
	_wrapped_label(_coop_solo_box,
		"Command Outpost West (9:00) with your chosen commander, prestige, and masteries while the camera-gated AI Partner plays your chosen Seat 2 commander at Outpost South (6:00).",
		14, Color("#bfd5e5"), Vector2(20, 44), Vector2(988, 54))

	# Sub-panel A2: Watch AI Play
	_coop_watch_box = Control.new()
	_coop_watch_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	session_card.add_child(_coop_watch_box)
	var watch_title := _label(_coop_watch_box, "Spectate Two Autonomous AI Commanders (Seats 1 & 2)", 19, Color("#eef7ff"))
	watch_title.add_theme_font_override("font", _display_font)
	watch_title.position = Vector2(20, 12)
	_wrapped_label(_coop_watch_box,
		"Watch two camera-gated AI Commanders play your selected Seat 1 & Seat 2 commanders — casting Top-Bar calldowns, microing Hero Vaelis, and expanding across rockfalls (C camera follow, O vision, +/- speed).",
		14, Color("#bfd5e5"), Vector2(20, 44), Vector2(988, 54))

	# Sub-panel B: Direct 2-Player Host / Join
	_coop_lan_box = Control.new()
	_coop_lan_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	session_card.add_child(_coop_lan_box)
	_label(_coop_lan_box, "Partner IP", 14, Color("#b8d0e0")).position = Vector2(20, 12)
	_coop_address = LineEdit.new()
	_coop_address.text = "127.0.0.1"
	_coop_address.placeholder_text = "Partner IP or hostname"
	_coop_address.position = Vector2(20, 36)
	_coop_address.size = Vector2(280, 40)
	_coop_lan_box.add_child(_coop_address)

	_label(_coop_lan_box, "UDP port", 14, Color("#b8d0e0")).position = Vector2(316, 12)
	_coop_port = SpinBox.new()
	_coop_port.min_value = 1
	_coop_port.max_value = 65535
	_coop_port.value = RTSCoop.DEFAULT_PORT
	_coop_port.position = Vector2(316, 36)
	_coop_port.size = Vector2(150, 40)
	_coop_lan_box.add_child(_coop_port)

	_coop_host_btn = _secondary_stage_button(_coop_lan_box, "HOST LOBBY", Vector2(492, 34), Vector2(236, 44), func():
		RTSCoop.host(int(_coop_port.value)))
	_coop_join_btn = _secondary_stage_button(_coop_lan_box, "JOIN PARTNER", Vector2(744, 34), Vector2(236, 44), func():
		RTSCoop.join(_coop_address.text, int(_coop_port.value)))

	# Sub-panel C: RobOS Game Server Seat Invite
	_coop_hosted_box = Control.new()
	_coop_hosted_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	session_card.add_child(_coop_hosted_box)
	_label(_coop_hosted_box, "RobOS Game Server Seat Invite (host:port/32-hex-ticket)", 14, Color("#b8d0e0")).position = Vector2(20, 12)
	_coop_invite = LineEdit.new()
	_coop_invite.placeholder_text = "e.g. 192.168.1.25:18200/0123456789abcdef0123456789abcdef"
	_coop_invite.position = Vector2(20, 38)
	_coop_invite.size = Vector2(700, 42)
	_coop_invite.max_length = 320
	_coop_hosted_box.add_child(_coop_invite)

	_coop_join_hosted_btn = _secondary_stage_button(_coop_hosted_box, "JOIN HOSTED ROOM", Vector2(736, 36), Vector2(272, 46), func():
		RTSCoop.join_hosted(_coop_invite.text))

	# Session Status & Leave Button
	_coop_status_label = _wrapped_label(right_panel, "", 15, Color("#ffd470"), Vector2(28, 750), Vector2(790, 38))

	_coop_leave_btn = _utility_button("LEAVE SESSION", Vector2(836, 748), Vector2(224, 38), func():
		RTSCoop.leave(), false)
	right_panel.add_child(_coop_leave_btn)

	# Bottom-Left Iconic SC2 PLAY Action Bar for Co-op
	_coop_play_btn = _primary_play_button(_coop, "PLAY CO-OP", "Start with AI Commander Partner", Vector2(96, 922), Vector2(416, 78), _launch_coop)
	_menu_buttons["coop_play"] = _coop_play_btn

	var back_btn := _secondary_stage_button(_coop, "BACK TO HOME", Vector2(530, 922), Vector2(220, 78), _show_home)
	_menu_buttons["coop_back"] = back_btn

	_build_coop_mastery_modal()
	_refresh_coop_commander_ui()
	_coop_intensity = int(_coop_profile.intensity)
	_select_coop_difficulty(str(_coop_profile.difficulty), false)
	_select_coop_partner_mode("solo")
	_coop.hide()

func _select_coop_difficulty(diff_id: String, save_choice: bool = true) -> void:
	if not _coop_diff_buttons.has(diff_id):
		diff_id = "medium"
	_coop_diff_id = diff_id
	if save_choice:
		_coop_profile["difficulty"] = _coop_diff_id
		_coop_profile["intensity"] = _coop_intensity
		_persist_coop_profile()
	for entry in COOP_DIFFICULTIES:
		var id: String = entry[0]
		var btn: Button = _coop_diff_buttons[id]
		var selected := (id == diff_id)
		var accent := Color("#f5b841") if id == "brutal_plus" else Color("#5ad6f0")
		btn.add_theme_stylebox_override("normal", _sc2_box(
			Color(0.13, 0.27, 0.39, 0.98) if selected else Color(0.05, 0.10, 0.16, 0.90),
			accent if selected else Color("#2f5369"), 1, 4 if selected else 1, 4))
		btn.add_theme_stylebox_override("hover", _sc2_box(Color(0.16, 0.32, 0.45, 1.0), accent.lightened(0.2), 1, 4, 4))
		btn.add_theme_stylebox_override("pressed", _sc2_box(Color(0.19, 0.36, 0.50, 1.0), Color.WHITE, 1, 4, 4))
		btn.add_theme_stylebox_override("focus", _focus_box(accent))
		btn.add_theme_color_override("font_color", Color.WHITE if selected else Color("#bfd6e6"))
		if selected and _coop_diff_detail:
			_coop_diff_detail.text = entry[2]
	_update_coop_mutator_ui()
	_refresh_coop_state()

func _select_coop_intensity(level: int) -> void:
	_coop_intensity = clampi(level, 1, 6)
	_select_coop_difficulty("brutal_plus")

func _update_coop_mutator_ui() -> void:
	var bp := (_coop_diff_id == "brutal_plus")
	for i in range(_coop_intensity_buttons.size()):
		var lvl := i + 1
		var btn := _coop_intensity_buttons[i]
		var active := bp and (_coop_intensity == lvl)
		btn.modulate = Color.WHITE if bp else Color(0.68, 0.76, 0.84, 0.72)
		btn.add_theme_stylebox_override("normal", _sc2_box(
			Color(0.28, 0.18, 0.05, 0.96) if active else Color(0.06, 0.11, 0.17, 0.88),
			Color("#f5b841") if active else Color("#2f4f63"), 1, 3 if active else 1, 4))
		btn.add_theme_color_override("font_color", Color("#fff4d2") if active else Color("#b5ccdc"))
	if _coop_mutator_detail:
		if bp:
			var bracket: Vector2i = CoopMutators.BUDGETS[_coop_intensity - 1]
			var max_m: int = CoopMutators.MAX_MUTATORS[_coop_intensity - 1]
			_coop_mutator_detail.text = "Active Intensity: Brutal+ %d  ·  Mutation Budget %d–%d pts (2–%d random mutators rolled per seed: Fleet Claws, Twin Sieges, Underpass, Seismic Rams, Living Carapace…)" % [_coop_intensity, bracket.x, bracket.y, max_m]
		else:
			_coop_mutator_detail.text = "Select BRUTAL+ above (or click any Brutal+ 1–6 button) to enable randomized mutator combinations."

func _select_coop_partner_mode(mode_id: String) -> void:
	_coop_partner_mode = mode_id
	for id in _coop_partner_tabs:
		var btn: Button = _coop_partner_tabs[id]
		var on: bool = (str(id) == mode_id)
		btn.add_theme_stylebox_override("normal", _sc2_box(
			Color(0.11, 0.25, 0.36, 0.96) if on else Color(0.05, 0.10, 0.16, 0.88),
			Color("#67dbef") if on else Color("#2d5268"), 1, 3 if on else 1, 4))
		btn.add_theme_color_override("font_color", Color.WHITE if on else Color("#b6cfdf"))
	if _coop_solo_box:
		_coop_solo_box.visible = (mode_id == "solo")
	if _coop_watch_box:
		_coop_watch_box.visible = (mode_id == "watch_ai")
	if _coop_lan_box:
		_coop_lan_box.visible = (mode_id == "lan")
	if _coop_hosted_box:
		_coop_hosted_box.visible = (mode_id == "hosted")
	_refresh_coop_state()

func _refresh_coop_state() -> void:
	_refresh_home_cards()
	if not _coop:
		return
	var net_active := RTSCoop.active()
	var can_launch := RTSCoop.can_start()
	var watch_selected := (not net_active) and (_coop_partner_mode == "watch_ai")
	if _coop_host_btn:
		_coop_host_btn.disabled = net_active
	if _coop_join_btn:
		_coop_join_btn.disabled = net_active
	if _coop_join_hosted_btn:
		_coop_join_hosted_btn.disabled = net_active
	if _coop_leave_btn:
		_coop_leave_btn.visible = net_active
	if _coop_status_label:
		if watch_selected:
			_coop_status_label.text = "Spectator Mode Ready  ·  Both Seats 1 & 2 controlled by AI Commanders (full map vision & speed control)."
		elif not RTSCoop.status.is_empty():
			_coop_status_label.text = RTSCoop.status
		elif not net_active:
			_coop_status_label.text = "Ready  ·  Solo AI Commander active by default, or choose Watch AI Play / 2-Player above."
	if _coop_seat_summary:
		var s1_id := str(_coop_profile.get("seat_1_commander", "marshal_vale"))
		var s2_id := str(_coop_profile.get("seat_2_commander", "hierarch_neral"))
		var c1_def := CoopCommanders.get_commander_def(s1_id)
		var c2_def := CoopCommanders.get_commander_def(s2_id)
		var p1_t := int(_coop_profile.get("configs", {}).get(s1_id, {}).get("prestige", 0))
		var p2_t := int(_coop_profile.get("configs", {}).get(s2_id, {}).get("prestige", 0))
		if watch_selected:
			_coop_seat_summary.text = "Seat 1 (9:00): AI · %s (P%d)   |   Seat 2 (6:00): AI · %s (P%d)" % [str(c1_def["name"]), p1_t, str(c2_def["name"]), p2_t]
		elif not net_active:
			_coop_seat_summary.text = "Seat 1 (9:00): You · %s (P%d)   |   Seat 2 (6:00): AI · %s (P%d)" % [str(c1_def["name"]), p1_t, str(c2_def["name"]), p2_t]
		elif RTSCoop.has_human_partner():
			_coop_seat_summary.text = "Seat %d: You · %s (P%d)   |   Partner Connected (%s P%d)" % [RTSCoop.seat(), str(c1_def["name"]), p1_t, str(c2_def["name"]), p2_t]
		else:
			_coop_seat_summary.text = "Seat %d Reserved (%s P%d)   |   Waiting for Partner or AI" % [RTSCoop.seat(), str(c1_def["name"]), p1_t]
	if _coop_play_btn:
		_coop_play_btn.disabled = not can_launch
		var sub_label: Label = _coop_play_btn.get_node_or_null("SubLabel")
		if watch_selected:
			_coop_play_btn.text = "WATCH AI CO-OP"
			if sub_label:
				sub_label.text = "Spectate 2 AI Commanders (Full Vision & Speed Control)"
		elif not net_active:
			_coop_play_btn.text = "PLAY CO-OP"
			if sub_label:
				sub_label.text = "Deploy with AI Commander Partner"
		elif RTSCoop.has_human_partner():
			_coop_play_btn.text = "START MISSION" if can_launch else "WAITING FOR HOST"
			if sub_label:
				sub_label.text = "2-Commander Session Ready" if can_launch else "Host selects difficulty & launches"
		else:
			_coop_play_btn.text = "START WITH AI" if can_launch else "CONNECTING…"
			if sub_label:
				sub_label.text = "AI Commander fills open seat" if can_launch else "Verifying co-op session"
	if _status_ticker:
		_update_status_ticker()

func _active_editing_commander_id() -> String:
	var key := "seat_1_commander" if _coop_editing_seat == 1 else "seat_2_commander"
	return str(_coop_profile.get(key, "marshal_vale"))

func _persist_coop_profile() -> void:
	CoopCommanders.save_profile(_coop_profile)
	RTSCoop.configured_commanders = CoopCommanders.build_lobby_payload(_coop_profile)

func _select_coop_editing_seat(seat_num: int) -> void:
	_coop_editing_seat = clampi(seat_num, 1, 2)
	_refresh_coop_commander_ui()
	_refresh_coop_state()

func _select_coop_commander(commander_id: String) -> void:
	var other_key := "seat_%d_commander" % (3 - _coop_editing_seat)
	if not CoopCommanders.COMMANDERS.has(commander_id) or commander_id == _coop_profile.get(other_key):
		return
	var key := "seat_1_commander" if _coop_editing_seat == 1 else "seat_2_commander"
	_coop_profile[key] = commander_id
	_persist_coop_profile()
	_refresh_coop_commander_ui()
	_refresh_coop_state()

func _select_coop_prestige(tier: int) -> void:
	var cid := _active_editing_commander_id()
	var cfgs: Dictionary = _coop_profile.get("configs", {})
	if not cfgs.has(cid):
		cfgs[cid] = {"prestige": 0, "mastery": CoopCommanders.normalize_mastery([])}
	cfgs[cid]["prestige"] = clampi(tier, 0, 3)
	_coop_profile["configs"] = cfgs
	_persist_coop_profile()
	_refresh_coop_commander_ui()
	_refresh_coop_state()

func _refresh_coop_commander_ui() -> void:
	if _coop_profile.is_empty():
		return
	var s1_id := str(_coop_profile.get("seat_1_commander", "marshal_vale"))
	var s2_id := str(_coop_profile.get("seat_2_commander", "hierarch_neral"))
	for s_idx in [1, 2]:
		var sbtn: Button = _coop_seat_tabs.get(s_idx)
		if sbtn == null:
			continue
		var sid := s1_id if s_idx == 1 else s2_id
		var sdef := CoopCommanders.get_commander_def(sid)
		var sp := int(_coop_profile.get("configs", {}).get(sid, {}).get("prestige", 0))
		var role_lbl := "SEAT 1 (YOU)" if s_idx == 1 else "SEAT 2 (ALLY / AI)"
		if _coop_partner_mode == "watch_ai" and not RTSCoop.active():
			role_lbl = "SEAT %d (AI)" % s_idx
		sbtn.text = "%s: %s (P%d)" % [role_lbl, str(sdef["short_name"]), sp]
		var on: bool = (_coop_editing_seat == s_idx)
		var acc := Color(str(sdef["accent"]))
		sbtn.add_theme_stylebox_override("normal", _sc2_box(
			Color(0.12, 0.24, 0.34, 0.98) if on else Color(0.05, 0.09, 0.15, 0.88),
			acc if on else Color("#2f5066"), 1, 3 if on else 1, 4))
		sbtn.add_theme_color_override("font_color", Color.WHITE if on else Color("#b6cfdf"))

	var active_cid: String = _active_editing_commander_id()
	var other_seat := 3 - _coop_editing_seat
	var reserved_cid := s2_id if other_seat == 2 else s1_id
	var active_def: Dictionary = CoopCommanders.get_commander_def(active_cid)
	var active_cfg: Dictionary = _coop_profile.get("configs", {}).get(active_cid, {"prestige": 0})
	var active_prestige: int = clampi(int(active_cfg.get("prestige", 0)), 0, 3)

	for cid in CoopCommanders.COMMANDER_ORDER:
		var cbtn: Button = _coop_cmd_cards.get(cid)
		if cbtn == null:
			continue
		var cdef: Dictionary = CoopCommanders.get_commander_def(str(cid))
		var acc_c := Color(str(cdef["accent"]))
		var sel: bool = (str(cid) == active_cid)
		var taken: bool = str(cid) == reserved_cid
		cbtn.disabled = taken
		cbtn.tooltip_text = "Already selected for Seat %d." % other_seat if taken else ""
		var faction_label := cbtn.get_node("Faction") as Label
		faction_label.text = str(cdef["faction_label"]).to_upper() + ("  ·  SEAT %d PICK" % other_seat if taken else "  ·  LVL 15")
		cbtn.add_theme_stylebox_override("disabled", _sc2_box(Color("#121820"), Color("#33424c"), 1, 1, 5))
		cbtn.add_theme_stylebox_override("normal", _sc2_box(
			Color(acc_c.r * 0.22, acc_c.g * 0.22, acc_c.b * 0.28, 0.96) if sel else Color(0.04, 0.08, 0.13, 0.90),
			acc_c if sel else Color("#2b4b60"), 1, 4 if sel else 1, 5))
		cbtn.add_theme_stylebox_override("hover", _sc2_box(
			Color(acc_c.r * 0.28, acc_c.g * 0.28, acc_c.b * 0.34, 1.0), acc_c.lightened(0.25), 1, 4, 5))
		cbtn.add_theme_stylebox_override("pressed", _sc2_box(
			Color(acc_c.r * 0.32, acc_c.g * 0.32, acc_c.b * 0.38, 1.0), Color.WHITE, 1, 4, 5))

	if _coop_cmd_kit_label:
		var highlights: Array = active_def.get("kit_highlights", [])
		_coop_cmd_kit_label.text = "%s (%s)  ·  %s" % [
			str(active_def["name"]), str(active_def["title"]),
			"   |   ".join(PackedStringArray(highlights.slice(0, 2))),
		]

	var prestiges: Array = active_def.get("prestiges", [])
	for ptier in range(_coop_prestige_buttons.size()):
		var pbtn := _coop_prestige_buttons[ptier]
		var pinfo: Dictionary = prestiges[ptier] if ptier < prestiges.size() else {"name": "P%d" % ptier}
		pbtn.text = str(pinfo.get("name", "P%d" % ptier))
		var p_sel := (ptier == active_prestige)
		var p_acc := Color("#f5b841") if ptier > 0 else Color("#67dbef")
		pbtn.add_theme_stylebox_override("normal", _sc2_box(
			Color(0.20, 0.15, 0.05, 0.96) if (p_sel and ptier > 0) else (Color(0.10, 0.24, 0.35, 0.96) if p_sel else Color(0.05, 0.09, 0.14, 0.88)),
			p_acc if p_sel else Color("#2c4a5e"), 1, 3 if p_sel else 1, 4))
		pbtn.add_theme_color_override("font_color", Color.WHITE if p_sel else Color("#b6ccdc"))

	if active_prestige < prestiges.size():
		var cur_p: Dictionary = prestiges[active_prestige]
		if _coop_prestige_adv_label:
			_coop_prestige_adv_label.text = "▲ ADVANTAGE:  " + str(cur_p.get("advantage", ""))
		if _coop_prestige_dis_label:
			_coop_prestige_dis_label.text = "▼ TRADE-OFF:  " + str(cur_p.get("disadvantage", "None."))

func _build_coop_mastery_modal() -> void:
	_coop_mastery_modal = Control.new()
	_coop_mastery_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_coop_mastery_modal.hide()
	_coop.add_child(_coop_mastery_modal)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.01, 0.03, 0.06, 0.82)
	_coop_mastery_modal.add_child(backdrop)

	var box := _sc2_panel(_coop_mastery_modal, Vector2(440, 196), Vector2(1040, 636), Color("#f5b841"))
	var mhead := _label(box, "COMMANDER MASTERIES", 22, Color("#ffe49c"))
	mhead.add_theme_font_override("font", _display_font)
	mhead.position = Vector2(28, 20)
	_coop_mastery_left = _label(box, "", 17, Color("#ffe49c"))
	_coop_mastery_left.position = Vector2(680, 25)
	_coop_mastery_left.size = Vector2(332, 28)
	_coop_mastery_left.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var hint := _label(box, "Share %d points between the two bonuses in each set. Hold Shift to change up to 5 at once." % CoopCommanders.MASTERY_POINTS_PER_SET, 15, Color("#b6ccdc"))
	hint.position = Vector2(28, 51)

	var tab_row := HBoxContainer.new()
	tab_row.position = Vector2(28, 82)
	tab_row.add_theme_constant_override("separation", 14)
	box.add_child(tab_row)
	for cid in CoopCommanders.COMMANDER_ORDER:
		var cdef := CoopCommanders.get_commander_def(cid)
		var tbtn := Button.new()
		tbtn.text = str(cdef["name"]).to_upper()
		tbtn.custom_minimum_size = Vector2(318, 40)
		tbtn.add_theme_font_override("font", _display_font)
		tbtn.add_theme_font_size_override("font_size", 16)
		tbtn.pressed.connect(_select_mastery_modal_commander.bind(cid))
		tab_row.add_child(tbtn)
		_coop_mastery_cmd_tabs[cid] = tbtn
		_menu_buttons["coop_mastery_tab_" + cid] = tbtn

	_coop_mastery_rows.clear()
	for set_idx in range(CoopCommanders.MASTERY_SET_COUNT):
		var card := Panel.new()
		card.position = Vector2(28, 138 + set_idx * 134)
		card.size = Vector2(984, 122)
		card.add_theme_stylebox_override("panel", _sc2_box(Color(0.04, 0.08, 0.13, 0.96), Color("#375a73"), 1, 2, 4))
		box.add_child(card)

		var heading := _label(card, "", 15, Color("#8adbf0"))
		heading.add_theme_font_override("font", _display_font)
		heading.position = Vector2(18, 10)
		var left := _label(card, "", 15, Color("#ffe49c"))
		left.position = Vector2(710, 10)
		left.size = Vector2(256, 24)
		left.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_coop_mastery_rows.append({
			"heading": heading,
			"left": left,
			"options": [
				_build_mastery_option(card, 18, set_idx, 0, Color("#8adbf0")),
				_build_mastery_option(card, 500, set_idx, 1, Color("#ffe39a")),
			],
		})

	var reset_btn := _secondary_stage_button(box, "RESET POINTS", Vector2(28, 562), Vector2(220, 50), func():
		_coop_profile["configs"][_coop_mastery_cmd_id]["mastery"] = CoopCommanders.normalize_mastery([])
		_persist_coop_profile()
		_refresh_mastery_modal_ui())
	_menu_buttons["coop_mastery_reset"] = reset_btn

	var done_btn := _secondary_stage_button(box, "DONE", Vector2(792, 562), Vector2(220, 50), func():
		_coop_mastery_modal.hide())
	_menu_buttons["coop_mastery_done"] = done_btn

func _build_mastery_option(card: Panel, x: int, set_idx: int, option_idx: int, accent: Color) -> Dictionary:
	var title := _label(card, "", 16, accent)
	title.position = Vector2(x, 42)
	var amount := _label(card, "", 21, Color("#eef7ff"))
	amount.position = Vector2(x + 48, 75)
	amount.size = Vector2(48, 34)
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var subtract := _secondary_stage_button(card, "-", Vector2(x, 75), Vector2(48, 34),
		_change_mastery_points.bind(set_idx, option_idx, -1))
	subtract.tooltip_text = "Refund one point"
	var add := _secondary_stage_button(card, "+", Vector2(x + 96, 75), Vector2(48, 34),
		_change_mastery_points.bind(set_idx, option_idx, 1))
	add.tooltip_text = "Spend one point"
	var bonus := _label(card, "", 15, Color("#b6ccdc"))
	bonus.position = Vector2(x + 158, 80)
	return {"title": title, "amount": amount, "bonus": bonus, "subtract": subtract, "add": add}

func _open_coop_mastery_modal() -> void:
	_coop_mastery_cmd_id = _active_editing_commander_id()
	_refresh_mastery_modal_ui()
	_coop_mastery_modal.show()

func _select_mastery_modal_commander(cid: String) -> void:
	_coop_mastery_cmd_id = cid
	_refresh_mastery_modal_ui()

func _change_mastery_points(set_idx: int, option_idx: int, direction: int) -> void:
	var cfg: Dictionary = _coop_profile["configs"][_coop_mastery_cmd_id]
	var allocation := CoopCommanders.normalize_mastery(cfg.get("mastery", []))
	var pair: Array = allocation[set_idx]
	var limit := CoopCommanders.MASTERY_POINTS_PER_SET - int(pair[1 - option_idx])
	var step := 5 if Input.is_key_pressed(KEY_SHIFT) else 1
	var points := clampi(int(pair[option_idx]) + direction * step, 0, limit)
	if points == pair[option_idx]:
		return
	pair[option_idx] = points
	cfg["mastery"] = allocation
	_persist_coop_profile()
	_refresh_mastery_modal_ui()

func _format_mastery_bonus(fmt: String, mult: float, pts: int) -> String:
	if "%.1f" in fmt:
		return fmt % (mult * float(pts))
	return fmt % int(round(mult * float(pts)))

func _refresh_mastery_modal_ui() -> void:
	var cdef: Dictionary = CoopCommanders.get_commander_def(str(_coop_mastery_cmd_id))
	for cid in _coop_mastery_cmd_tabs.keys():
		var tbtn: Button = _coop_mastery_cmd_tabs[cid]
		var on: bool = (str(cid) == str(_coop_mastery_cmd_id))
		var acc := Color(str(CoopCommanders.get_commander_def(str(cid))["accent"]))
		tbtn.add_theme_stylebox_override("normal", _sc2_box(
			Color(0.12, 0.24, 0.35, 0.98) if on else Color(0.05, 0.09, 0.14, 0.88),
			acc if on else Color("#2f4f63"), 1, 3 if on else 1, 4))
		tbtn.add_theme_color_override("font_color", Color.WHITE if on else Color("#b6ccdc"))
	var allocation := CoopCommanders.normalize_mastery(_coop_profile["configs"][_coop_mastery_cmd_id].get("mastery", []))
	var msets: Array = cdef["mastery_sets"]
	var total_left := 0
	for set_idx in range(_coop_mastery_rows.size()):
		var row: Dictionary = _coop_mastery_rows[set_idx]
		var set_def: Dictionary = msets[set_idx]
		var pair: Array = allocation[set_idx]
		var left := CoopCommanders.MASTERY_POINTS_PER_SET - int(pair[0]) - int(pair[1])
		total_left += left
		row.heading.text = str(set_def["title"]).to_upper()
		row.left.text = "%d of %d points left" % [left, CoopCommanders.MASTERY_POINTS_PER_SET]
		for option_idx in range(2):
			var option: Dictionary = row.options[option_idx]
			var key := "opt_a" if option_idx == 0 else "opt_b"
			var points: int = pair[option_idx]
			option.title.text = str(set_def[key])
			option.amount.text = str(points)
			option.bonus.text = _format_mastery_bonus(str(set_def[key + "_fmt"]), float(set_def[key + "_mult"]), points) if points > 0 else "No bonus"
			option.subtract.disabled = points == 0
			option.add.disabled = left == 0
	_coop_mastery_left.text = "%d of %d points unspent" % [total_left, CoopCommanders.MASTERY_MAX_POINTS]

func _launch_coop() -> void:
	var intensity := _coop_intensity if _coop_diff_id == "brutal_plus" else 0
	var diff := _coop_diff_id
	var watch_mode := (not RTSCoop.active()) and (_coop_partner_mode == "watch_ai")
	var cmd_payload := CoopCommanders.build_lobby_payload(_coop_profile)
	RTSCoop.configured_commanders = cmd_payload
	var prompt_title := "Watch AI Play The Lantern Vault?" if watch_mode else "Launch The Lantern Vault?"
	_confirm_replacing_battle(prompt_title, func():
		RTSCoop.start_match(diff, intensity, -1, watch_mode, cmd_payload))

func _open_coop() -> void:
	_close_transient_views(true)
	_back_focus = _menu_buttons.get("coop", _first_button)
	_page = "coop"
	_coop.show()
	_refresh_nav_state()
	_refresh_coop_state()
	_coop_play_btn.grab_focus()

# ---------------------------------------------------------------------------
# SC2 Versus Mode Bar ("skirmish" & "online")
# ---------------------------------------------------------------------------
func _build_versus_bar() -> void:
	_versus_bar = Control.new()
	_versus_bar.position = Vector2(128, 106)
	_versus_bar.size = Vector2(960, 118)
	add_child(_versus_bar)

	var vtitle := _label(_versus_bar, "VERSUS  ·  COMPETITIVE MATCHMAKING & SKIRMISH", 15, Color("#7cd8eb"))
	vtitle.add_theme_font_override("font", _display_font)
	vtitle.position = Vector2(0, 0)

	var row := HBoxContainer.new()
	row.position = Vector2(0, 28)
	row.add_theme_constant_override("separation", 12)
	_versus_bar.add_child(row)

	var btn_ai := Button.new()
	btn_ai.text = "1v1 vs. AI"
	btn_ai.custom_minimum_size = Vector2(220, 48)
	btn_ai.add_theme_font_override("font", _display_font)
	btn_ai.add_theme_font_size_override("font_size", 19)
	btn_ai.pressed.connect(_open_versus)
	row.add_child(btn_ai)
	_versus_tabs["skirmish"] = btn_ai
	_menu_buttons["versus_ai"] = btn_ai

	if not OS.has_feature("web"):
		var btn_on := Button.new()
		btn_on.text = "ONLINE 1v1 & AI THEATER"
		btn_on.custom_minimum_size = Vector2(290, 48)
		btn_on.add_theme_font_override("font", _display_font)
		btn_on.add_theme_font_size_override("font_size", 19)
		btn_on.pressed.connect(_open_online)
		row.add_child(btn_on)
		_versus_tabs["online"] = btn_on
		_menu_buttons["versus_online"] = btn_on

	_versus_bar.hide()

func _open_versus() -> void:
	_open_options(MatchMenu.Layout.SKIRMISH, "skirmish")

func _build_online_page() -> void:
	_online = Control.new()
	_online.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_online.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_online)

	var left_card := _sc2_panel(_online, Vector2(128, 210), Vector2(620, 690), Color("#46cbe8"))
	var title := _label(left_card, "ONLINE 1v1", 34, Color("#ecf5ff"))
	title.add_theme_font_override("font", _display_font)
	title.position = Vector2(28, 22)

	var form := _stack(left_card, Vector2(28, 82), 560)
	_label(form, "Server address", 18, Color("#b7cbd9"))
	_online_address = LineEdit.new()
	_online_address.text = "127.0.0.1"
	_online_address.placeholder_text = "Hostname or IP address"
	_online_address.custom_minimum_size.y = 44
	_online_address.max_length = 253
	form.add_child(_online_address)
	_label(form, "UDP port", 18, Color("#b7cbd9"))
	_online_port = SpinBox.new()
	_online_port.min_value = 1
	_online_port.max_value = 65535
	_online_port.value = RTSNetwork.DEFAULT_PORT
	_online_port.custom_minimum_size.y = 44
	form.add_child(_online_port)
	_label(form, "Your faction", 18, Color("#b7cbd9"))
	_online_faction = OptionButton.new()
	_online_faction.custom_minimum_size.y = 44
	_online_factions = RTSData.faction_info.keys() + ["random"]
	for faction in _online_factions:
		_online_faction.add_item(RTSData.get_faction_name(faction))
	form.add_child(_online_faction)
	_label(form, "Room code", 18, Color("#b7cbd9"))
	_online_code = LineEdit.new()
	_online_code.placeholder_text = "Optional"
	_online_code.secret = true
	_online_code.max_length = 64
	_online_code.custom_minimum_size.y = 44
	form.add_child(_online_code)
	_online_connect = _menu_button(form, "Join Match", "", _join_online)
	_menu_button(form, "Back", "", _show_home)
	_online_status = _label(form, "", 18, Color("#a4c4d4"))
	_online_status.custom_minimum_size.x = 550
	_online_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var right_card := _sc2_panel(_online, Vector2(780, 210), Vector2(620, 520), Color("#3b6e8c"))
	var ai_head := _label(right_card, "AI vs AI · FRONTIER HUNTERS", 28, Color("#ecf5ff"))
	ai_head.add_theme_font_override("font", _display_font)
	ai_head.position = Vector2(28, 24)
	var ai_form := _stack(right_card, Vector2(28, 84), 560)
	var picks: Array[OptionButton] = []
	for label_text in ["Commander 1", "Commander 2"]:
		_label(ai_form, label_text, 18, Color("#b7cbd9"))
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
	if OS.has_feature("web") or not _online:
		return
	_close_transient_views(false)
	_back_focus = _menu_buttons.get("online", _first_button)
	_page = "online"
	_online.show()
	_refresh_nav_state()
	_update_online_status(RTSNetwork.status_message)
	_online_address.grab_focus()

func _join_online() -> void:
	_confirm_replacing_battle("Join an online match?", func():
		RTSNetwork.join_match(_online_address.text, int(_online_port.value), _online_factions[_online_faction.selected], _online_code.text))

func _update_online_status(message: String) -> void:
	if not _online_status:
		return
	_online_status.text = message
	var idle := RTSNetwork.state == "idle"
	var can_launch := RTSNetwork.hosting_ai and RTSNetwork.state == "waiting"
	_online_connect.disabled = not idle
	_online_ai_watch.disabled = not idle
	_online_ai_host.disabled = not idle and not can_launch
	_online_ai_host.text = "Start AI match" if can_launch else "Create AI lobby"
	_update_status_ticker()

# ---------------------------------------------------------------------------
# SC2 Custom Games & Map Editor Screen ("scenarios")
# ---------------------------------------------------------------------------
func _build_scenario_page() -> void:
	_scenarios = Control.new()
	_scenarios.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scenarios.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_scenarios)

	var left_panel := _sc2_panel(_scenarios, Vector2(96, 108), Vector2(980, 868), Color("#46cbe8"))
	var over := _label(left_panel, "CUSTOM GAMES  ·  TACTICAL SHOWCASES & MICRO CHALLENGES", 15, Color("#7cd8eb"))
	over.add_theme_font_override("font", _display_font)
	over.position = Vector2(28, 20)

	var title := _label(left_panel, "SCENARIOS", 38, Color("#ecf5ff"))
	title.add_theme_font_override("font", _display_font)
	title.position = Vector2(28, 42)

	var buttons := _stack(left_panel, Vector2(28, 104), 924)
	for entry in SCENARIOS:
		var slug: String = entry[0]
		var btn := _menu_button(buttons, entry[1], entry[2], _play_scenario.bind(slug))
		btn.mouse_entered.connect(func(): _select_scenario_info(entry[0], entry[1], entry[2]))
		btn.focus_entered.connect(func(): _select_scenario_info(entry[0], entry[1], entry[2]))
		_scenario_buttons[slug] = btn
	_menu_button(buttons, "Back", "", _show_home)
	_error = _label(buttons, "", 18, Color("#ff948c"))

	var right_panel := _sc2_panel(_scenarios, Vector2(1104, 108), Vector2(720, 868), Color("#f5b841"))
	var ed_over := _label(right_panel, "BATTLEFIELD AUTHORING SUITE", 15, Color("#f5b841"))
	ed_over.add_theme_font_override("font", _display_font)
	ed_over.position = Vector2(28, 22)

	var ed_title := _label(right_panel, "STARFALL MAP EDITOR", 34, Color("#f2f8ff"))
	ed_title.add_theme_font_override("font", _display_font)
	ed_title.position = Vector2(28, 46)

	var ed_desc := _label(right_panel,
		"Sculpt custom skirmish and scenario battlefields with plateaus, ramps, water channels, bridges, crystal & aether lines, AI directives, and instant live playtesting.",
		18, Color("#c6dbe9"))
	ed_desc.position = Vector2(28, 106)
	ed_desc.size = Vector2(664, 110)
	ed_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var open_ed := _primary_play_button(right_panel, "LAUNCH MAP EDITOR", "Create or edit JSON-LD battlefields", Vector2(28, 232), Vector2(408, 74), func(): _change_scene(EDITOR_SCENE))
	_menu_buttons["custom_editor"] = open_ed

	var sep := ColorRect.new()
	sep.position = Vector2(28, 344)
	sep.size = Vector2(664, 1)
	sep.color = Color("#345970")
	right_panel.add_child(sep)

	var sel_over := _label(right_panel, "SELECTED SHOWCASE BRIEFING", 15, Color("#7cd8eb"))
	sel_over.add_theme_font_override("font", _display_font)
	sel_over.position = Vector2(28, 370)

	_scenario_desc = _label(right_panel, "", 20, Color("#e8f4fc"))
	_scenario_desc.position = Vector2(28, 404)
	_scenario_desc.size = Vector2(664, 180)
	_scenario_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_select_scenario_info(SCENARIOS[0][0], SCENARIOS[0][1], SCENARIOS[0][2])

	_scenarios.hide()

func _select_scenario_info(slug: String, title: String, detail: String) -> void:
	_selected_scenario_slug = slug
	if _scenario_desc:
		_scenario_desc.text = "%s\n\n%s\n\nClick the scenario on the left to deploy immediately." % [title, detail]

# ---------------------------------------------------------------------------
# SC2 Replays Browser & Timestamped Action Log Inspector ("replays")
# ---------------------------------------------------------------------------
func _build_replays_page() -> void:
	_replays = Control.new()
	_replays.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_replays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_replays)

	var left_panel := _sc2_panel(_replays, Vector2(88, 104), Vector2(692, 876), Color("#57d4ec"))
	var l_over := _label(left_panel, "MISSION & MATCH ARCHIVE", 15, Color("#7cd8eb"))
	l_over.add_theme_font_override("font", _display_font)
	l_over.position = Vector2(26, 22)

	var l_title := _label(left_panel, "SAVED REPLAYS", 32, Color("#f2f8fd"))
	l_title.add_theme_font_override("font", _display_font)
	l_title.position = Vector2(26, 44)

	var refresh_btn := _utility_button("REFRESH", Vector2(534, 34), Vector2(132, 42), _refresh_replays_list, false)
	left_panel.add_child(refresh_btn)
	_menu_buttons["replays_refresh"] = refresh_btn

	_replay_list = ItemList.new()
	_replay_list.position = Vector2(26, 98)
	_replay_list.size = Vector2(640, 624)
	_replay_list.add_theme_font_size_override("font_size", 18)
	_replay_list.add_theme_stylebox_override("panel", _sc2_box(Color(0.03, 0.065, 0.11, 0.94), Color("#2d536b"), 1, 1, 4))
	_replay_list.item_selected.connect(_on_replay_selected)
	_replay_list.item_activated.connect(func(idx: int):
		_on_replay_selected(idx)
		_watch_selected_replay())
	left_panel.add_child(_replay_list)

	_replay_watch_btn = _primary_play_button(
		left_panel,
		"WATCH REPLAY",
		"Open 3D Replay Viewer with timeline seek & live action feed",
		Vector2(26, 742),
		Vector2(448, 86),
		_watch_selected_replay
	)
	_menu_buttons["watch_replay"] = _replay_watch_btn

	_replay_delete_btn = _utility_button("DELETE", Vector2(490, 762), Vector2(176, 48), _delete_selected_replay, false)
	left_panel.add_child(_replay_delete_btn)
	_menu_buttons["delete_replay"] = _replay_delete_btn

	var right_panel := _sc2_panel(_replays, Vector2(804, 104), Vector2(1028, 876), Color("#f5b841"))
	var r_over := _label(right_panel, "REPLAY SUMMARY & TIMESTAMPED ACTION LOG", 15, Color("#ffd470"))
	r_over.add_theme_font_override("font", _display_font)
	r_over.position = Vector2(28, 22)

	_replay_meta_title = _label(right_panel, "Select a Replay", 30, Color("#f4f9fd"))
	_replay_meta_title.add_theme_font_override("font", _display_font)
	_replay_meta_title.position = Vector2(28, 46)

	_replay_meta_detail = _label(right_panel, "", 16, Color("#b9d2e3"))
	_replay_meta_detail.position = Vector2(28, 88)
	_replay_meta_detail.size = Vector2(972, 72)
	_replay_meta_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var filter_row := HBoxContainer.new()
	filter_row.position = Vector2(28, 166)
	filter_row.add_theme_constant_override("separation", 8)
	right_panel.add_child(filter_row)
	var flbl := _label(filter_row, "Action Filter:", 15, Color("#8eb4ca"))
	flbl.custom_minimum_size = Vector2(108, 34)
	flbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for fdef in [["key", "KEY ORDERS"], ["all", "ALL ACTIONS"], ["macro", "BUILD & TRAIN"], ["combat", "COMBAT"], ["p1", "COMMANDER 1"], ["p2", "COMMANDER 2"]]:
		var fid: String = str(fdef[0])
		var fbtn := Button.new()
		fbtn.text = str(fdef[1])
		fbtn.custom_minimum_size = Vector2(132, 34)
		fbtn.add_theme_font_override("font", _display_font)
		fbtn.add_theme_font_size_override("font_size", 14)
		fbtn.pressed.connect(func(): _set_replay_browser_filter(fid))
		filter_row.add_child(fbtn)
		_replay_filter_btns[fid] = fbtn

	_replay_action_log = RichTextLabel.new()
	_replay_action_log.bbcode_enabled = true
	_replay_action_log.scroll_following = false
	_replay_action_log.selection_enabled = true
	_replay_action_log.position = Vector2(28, 212)
	_replay_action_log.size = Vector2(972, 636)
	_replay_action_log.add_theme_font_size_override("normal_font_size", 15)
	_replay_action_log.add_theme_stylebox_override("normal", _sc2_box(Color(0.025, 0.055, 0.095, 0.95), Color("#2b4e65"), 1, 1, 4))
	right_panel.add_child(_replay_action_log)

	_update_replay_filter_styles()
	_replays.hide()

func _set_replay_browser_filter(fid: String) -> void:
	_replay_browser_filter = fid
	_update_replay_filter_styles()
	_refresh_replay_action_preview()

func _update_replay_filter_styles() -> void:
	for fid in _replay_filter_btns:
		var btn: Button = _replay_filter_btns[fid]
		var on: bool = (str(fid) == _replay_browser_filter)
		btn.add_theme_stylebox_override("normal", _sc2_box(
			Color(0.12, 0.27, 0.39, 0.96) if on else Color(0.05, 0.10, 0.16, 0.88),
			Color("#67dbef") if on else Color("#2d5268"), 1, 2 if on else 1, 3))
		btn.add_theme_color_override("font_color", Color.WHITE if on else Color("#b6cfdf"))

func _open_replays() -> void:
	_close_transient_views(false)
	_back_focus = _menu_buttons.get("nav_replays", _first_button)
	_page = "replays"
	_replays.show()
	_refresh_nav_state()
	_refresh_replays_list()
	if _replay_watch_btn and not _replay_watch_btn.disabled:
		_replay_watch_btn.grab_focus()

func _refresh_replays_list() -> void:
	if not _replay_list:
		return
	_replay_list.clear()
	_replays_entries = RTSReplay.list_replays()
	for entry in _replays_entries:
		var summary: Dictionary = entry.get("summary", {})
		var dur: String = str(summary.get("duration_text", "00:00"))
		var acts: int = int(summary.get("action_count", 0))
		var status: String = str(summary.get("status", "playing"))
		var winner: int = int(summary.get("winner", 0))
		var tag_str: String = "IN PROGRESS"
		if status == "finished":
			tag_str = "VICTORY" if winner in [1, 2] else ("DRAW" if winner == 0 else "DEFEAT")
		var badge: String = "[FEATURED] " if bool(entry.get("bundled", false)) else ""
		_replay_list.add_item("%s%s   ·   %s   ·   %s   ·   %d actions" % [
			badge, str(entry.get("title", "Replay")), dur, tag_str, acts
		])
	if _replays_entries.is_empty():
		_selected_replay_idx = -1
		_selected_replay_data = {}
		_replay_meta_title.text = "No Saved Replays Yet"
		_replay_meta_detail.text = "Complete or save any Co-op mission, Watch AI run, Campaign mission, or Skirmish match to record its deterministic timestamped action log."
		_replay_action_log.text = "[color=#88a8be]No actions recorded yet.[/color]"
		_replay_watch_btn.disabled = true
		_replay_delete_btn.disabled = true
	else:
		var pick: int = clampi(_selected_replay_idx if _selected_replay_idx >= 0 else 0, 0, _replays_entries.size() - 1)
		_replay_list.select(pick)
		_on_replay_selected(pick)

func _on_replay_selected(index: int) -> void:
	if index < 0 or index >= _replays_entries.size():
		return
	_selected_replay_idx = index
	var entry: Dictionary = _replays_entries[index]
	var path: String = str(entry.get("path", ""))
	_selected_replay_data = RTSReplay.load_replay_file(path)
	var summary: Dictionary = _selected_replay_data.get("summary", {})
	var setup: Dictionary = _selected_replay_data.get("setup", {})
	_replay_meta_title.text = str(_selected_replay_data.get("title", "Mission Replay"))
	var pmeta: Dictionary = setup.get("players", {})
	var p1_name: String = str(pmeta.get("1", {}).get("name", "Commander 1"))
	var p2_name: String = str(pmeta.get("2", {}).get("name", "Commander 2"))
	var arch: String = str(setup.get("enemy_archetype", ""))
	var arch_part: String = ("   ·   Enemy: %s" % arch) if not arch.is_empty() else ""
	_replay_meta_detail.text = "Recorded: %s   ·   Duration: %s (%d ticks)   ·   Logged Actions: %d\nCommanders: %s & %s   ·   Seed: %d%s" % [
		str(_selected_replay_data.get("created_at", "Unknown")),
		str(summary.get("duration_text", "00:00")),
		int(summary.get("duration_ticks", 0)),
		int(summary.get("action_count", 0)),
		p1_name, p2_name, int(setup.get("seed", 0)), arch_part,
	]
	_replay_watch_btn.disabled = _selected_replay_data.is_empty()
	_replay_delete_btn.disabled = bool(entry.get("bundled", false))
	_refresh_replay_action_preview()

func _refresh_replay_action_preview() -> void:
	if not _replay_action_log:
		return
	if _selected_replay_data.is_empty():
		_replay_action_log.text = ""
		return
	var lines := PackedStringArray()
	var milestones: Array = _selected_replay_data.get("milestones", [])
	if not milestones.is_empty():
		lines.append("[color=#ffd470]── MISSION MILESTONES ──[/color]")
		for m in milestones:
			if m is Dictionary:
				lines.append("[color=#ffd470]%s[/color]  [color=#7e9cb2][Tick %d][/color]  [color=#f0f7fc]%s[/color]" % [
					str(m.get("timestamp", "00:00")), int(m.get("tick", 0)), str(m.get("label", ""))
				])
		lines.append("")
	lines.append("[color=#67dbef]── CHRONOLOGICAL ACTION + TIMESTAMP LOG ──[/color]")
	var raw_actions: Array = _selected_replay_data.get("actions", [])
	var shown: int = 0
	var total_matching: int = 0
	for raw_a in raw_actions:
		if not (raw_a is Dictionary):
			continue
		var act: Dictionary = raw_a
		var cat: String = str(act.get("category", ""))
		if cat == "internal":
			continue
		var pid: int = int(act.get("player", 0))
		var keep: bool = true
		match _replay_browser_filter:
			"key": keep = (cat != "harvest")
			"macro": keep = (cat in ["build", "train", "research"])
			"combat": keep = (cat in ["combat", "ability"])
			"p1": keep = (pid == 1 and cat != "harvest")
			"p2": keep = (pid == 2 and cat != "harvest")
		if not keep:
			continue
		total_matching += 1
		if shown < 450:
			var pcol: String = "#69b7ff" if pid == 1 else ("#3ee6c5" if pid == 2 else "#ff8e85")
			lines.append("[color=#ffd36e]%s[/color]  [color=#7392a8][T%05d][/color]  [color=%s]%s[/color]  [color=#e6f3fb]%s[/color]" % [
				str(act.get("timestamp", "00:00.0")),
				int(act.get("tick", 0)),
				pcol,
				str(act.get("actor", "Commander %d" % pid)),
				str(act.get("short_label", act.get("label", act.get("cmd", "")))),
			])
			shown += 1
	if total_matching > shown:
		lines.append("[color=#89a8be]… +%d more logged actions (open Watch Replay to scrub the full live action stream).[/color]" % (total_matching - shown))
	elif total_matching == 0:
		lines.append("[color=#89a8be]No actions match this filter.[/color]")
	_replay_action_log.text = "\n".join(lines)

func _watch_selected_replay() -> void:
	if _selected_replay_idx < 0 or _selected_replay_idx >= _replays_entries.size():
		return
	var path: String = str(_replays_entries[_selected_replay_idx].get("path", ""))
	if path.is_empty():
		return
	_confirm_replacing_battle("Watch Mission Replay?", func():
		var res: Dictionary = RTSReplay.start_playback(path)
		if not bool(res.get("ok", false)) and _error:
			_error.text = str(res.get("error", "Could not start replay.")))

func _delete_selected_replay() -> void:
	if _selected_replay_idx < 0 or _selected_replay_idx >= _replays_entries.size():
		return
	var entry: Dictionary = _replays_entries[_selected_replay_idx]
	if bool(entry.get("bundled", false)):
		return
	var path: String = str(entry.get("path", ""))
	if RTSReplay.delete_replay(path):
		_refresh_replays_list()

# ---------------------------------------------------------------------------
# SC2 Campaign Screen & 3D Hub Integration ("campaign")
# ---------------------------------------------------------------------------
func _build_campaign_page() -> void:
	_campaign = CampaignHub.new()
	_campaign.launch_mission.connect(_play_mission)
	_campaign.back_to_title.connect(_open_campaign)
	add_child(_campaign)
	if _campaign:
		_campaign.stop_all_audio()
		_campaign.hide()

	_campaign_entry = Control.new()
	_campaign_entry.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_campaign_entry.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_campaign_entry)

	var dossier := _sc2_panel(_campaign_entry, Vector2(96, 118), Vector2(880, 816), Color("#f5b841"))
	var over := _label(dossier, "STORY CAMPAIGN  ·  MERIDIAN EXPEDITIONARY FORCE", 15, Color("#f5b841"))
	over.add_theme_font_override("font", _display_font)
	over.position = Vector2(34, 24)

	var heading := _label(dossier, "ASHFALL SIGNAL", 58, Color("#ecf5ff"))
	heading.add_theme_font_override("font", _display_font)
	heading.position = Vector2(34, 48)

	var summary := _label(dossier,
		"Step aboard the Meridian command cruiser between missions: visit the Cantina, Armory, Lab, and Bridge Console to choose operations, unlock permanent unit refits, and watch 3D story cinematics.",
		18, Color("#c3d9e8"))
	summary.position = Vector2(34, 128)
	summary.size = Vector2(812, 86)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_campaign_status_label = _label(dossier, "", 17, Color("#8ce0f5"))
	_campaign_status_label.position = Vector2(34, 218)

	var buttons := _stack(dossier, Vector2(34, 266), 812)
	_campaign_continue = _menu_button(buttons, "Begin Campaign", "Enter 3D Command Hub", _on_campaign_primary_pressed)
	_menu_buttons["campaign_continue"] = _campaign_continue
	_campaign_archive = _menu_button(buttons, "Mission Archive", "Replay completed operations", _open_archive)
	_menu_buttons["campaign_archive"] = _campaign_archive
	_campaign_new = _menu_button(buttons, "New Campaign", "Start again with a fresh campaign", _confirm_new_campaign)
	_menu_buttons["campaign_new"] = _campaign_new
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

func _build_bottom_bar() -> void:
	_bottom_bar = Control.new()
	_bottom_bar.position = Vector2(0, 1024)
	_bottom_bar.size = Vector2(1920, 56)
	add_child(_bottom_bar)

	var strip := ColorRect.new()
	strip.size = Vector2(1920, 56)
	strip.color = Color(0.025, 0.055, 0.09, 0.92)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_bar.add_child(strip)

	var line := ColorRect.new()
	line.size = Vector2(1920, 1)
	line.color = Color("#2b566e")
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_bar.add_child(line)

	var credit_panel := PanelContainer.new()
	credit_panel.position = Vector2(96, 9)
	credit_panel.add_theme_stylebox_override("panel", _button_style(Color("#0d1e2c"), Color("#355f73"), 2))
	_bottom_bar.add_child(credit_panel)
	var credit := LinkButton.new()
	credit.name = "SoundtrackCredit"
	credit.text = "Soundtrack  ·  " + RTSMusic.CREDIT
	credit.uri = RTSMusic.ARTIST_CHANNEL_URL
	credit.tooltip_text = "Open Mattowarrior777 on YouTube"
	credit.custom_minimum_size.y = 36
	credit.add_theme_font_size_override("font_size", 18)
	credit.add_theme_color_override("font_color", Color("#d1eef7"))
	credit_panel.add_child(credit)

	_status_ticker = _label(_bottom_bar, "", 16, Color("#95b8cc"))
	_status_ticker.position = Vector2(560, 17)

	var keys := _label(_bottom_bar, "Top Bar: Switch Mode     Enter: Select     Esc: Back", 16, Color("#8ea9bc"))
	keys.position = Vector2(1468, 17)
	_update_status_ticker()

func _update_status_ticker() -> void:
	if not _status_ticker:
		return
	if RTSCoop.active():
		_status_ticker.text = "Co-op Session  ·  " + RTSCoop.status
	elif RTSNetwork.state != "idle":
		_status_ticker.text = "Online 1v1  ·  " + RTSNetwork.status_message
	else:
		_status_ticker.text = "Starfall Command Ready  ·  Campaign, Co-op (The Lantern Vault), Versus & Map Editor"

# ---------------------------------------------------------------------------
# Navigation & Mode Transitions
# ---------------------------------------------------------------------------
func _close_transient_views(keep_coop_session: bool = false) -> void:
	if _menu_theater:
		_menu_theater.stop_all_media()
		_menu_theater.is_playing = false
		_menu_theater.hide()
	if _home:
		_home.hide()
	if _coop and not keep_coop_session:
		_coop.hide()
	if _campaign_entry:
		_campaign_entry.hide()
	if _campaign:
		_campaign.stop_all_audio()
		_campaign.hide()
	if _online and _online.visible:
		RTSNetwork.leave_match()
		_online.hide()
	if _options:
		_options.panel.hide()
		_options.queue_free()
		_options = null
	if _scenarios:
		_scenarios.hide()
	if _replays:
		_replays.hide()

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
	_close_transient_views(false)
	_back_focus = _menu_buttons.get("campaign", _first_button)
	_page = "campaign"
	_campaign_entry.show()
	var profile := Campaign.profile()
	_campaign_continue.text = "Continue Campaign" if profile.started else "Begin Campaign"
	_campaign_archive.visible = not profile.completed.is_empty()
	_campaign_new.visible = profile.started
	if _campaign_status_label:
		_campaign_status_label.text = "Completed Operations: %d / %d   ·   Available Credits: %d" % [
			profile.completed.size(), Campaign.MISSIONS.size(), HubData.credits_available()]
	_refresh_nav_state()
	_campaign_continue.grab_focus()

func _enter_campaign(play_opening: bool = false) -> void:
	if Campaign.remember_start() != OK:
		_error.text = "Could not save campaign progress."
		return
	_campaign_entry.hide()
	_campaign.show()
	_refresh_nav_state()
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

func _open_scenarios() -> void:
	_close_transient_views(false)
	_back_focus = _menu_buttons.get("scenarios", _first_button)
	_page = "scenarios"
	_scenarios.show()
	_error.text = ""
	_refresh_nav_state()
	_scenario_buttons[SCENARIOS[0][0]].grab_focus()

func _open_options(layout: int, page: String) -> void:
	_close_transient_views(false)
	_back_focus = _menu_buttons.get(page, _first_button)
	_page = page
	_options = MatchMenu.new()
	_options.layout = layout
	_options.back_requested.connect(_show_home)
	add_child(_options)
	_options.open_title_panel()
	_refresh_nav_state()

func _show_home() -> void:
	_close_transient_views(true)
	if _coop:
		_coop.hide()
	_page = "main"
	_home.show()
	_refresh_home_cards()
	_refresh_nav_state()
	if _back_focus and _back_focus.is_visible_in_tree():
		_back_focus.grab_focus()
	elif _first_button:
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

# ---------------------------------------------------------------------------
# SC2 UI Styling Helpers
# ---------------------------------------------------------------------------
func _sc2_box(fill: Color, edge: Color, border_w: int, accent_bottom: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = edge
	s.set_border_width_all(border_w)
	s.border_width_bottom = accent_bottom
	s.set_corner_radius_all(radius)
	s.content_margin_left = 16.0
	s.content_margin_right = 16.0
	return s

func _focus_box(edge: Color) -> StyleBoxFlat:
	var f := StyleBoxFlat.new()
	f.draw_center = false
	f.border_color = edge
	f.set_border_width_all(2)
	f.set_corner_radius_all(4)
	return f

func _sc2_panel(parent: Control, pos: Vector2, sz: Vector2, top_accent: Color) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = sz
	p.clip_contents = true
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.035, 0.072, 0.12, 0.92)
	st.border_color = Color("#2d536b")
	st.set_border_width_all(1)
	st.border_width_top = 3
	st.set_corner_radius_all(5)
	st.shadow_color = Color(0, 0, 0, 0.52)
	st.shadow_size = 12
	p.add_theme_stylebox_override("panel", st)
	parent.add_child(p)
	var bar := ColorRect.new()
	bar.position = Vector2(0, 0)
	bar.size = Vector2(sz.x, 3)
	bar.color = top_accent
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(bar)
	return p

func _primary_play_button(parent: Control, title: String, subtitle_text: String, pos: Vector2, sz: Vector2, callback: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.position = pos
	b.size = sz
	b.custom_minimum_size = sz
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override("font", _display_font)
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_color_override("font_color", Color("#fff8e6"))
	b.add_theme_color_override("font_hover_color", Color.WHITE)

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#b86b11")
	normal.border_color = Color("#ffd479")
	normal.set_border_width_all(2)
	normal.border_width_left = 6
	normal.set_corner_radius_all(5)
	normal.content_margin_left = 22.0
	normal.content_margin_bottom = 18.0 if not subtitle_text.is_empty() else 0.0
	normal.shadow_color = Color(0.96, 0.62, 0.12, 0.34)
	normal.shadow_size = 12

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#d48119")
	hover.border_color = Color("#fff0b8")

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("#9c580c")

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.18, 0.20, 0.24, 0.85)
	disabled.border_color = Color("#4b5563")
	disabled.shadow_size = 0

	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_stylebox_override("focus", _focus_box(Color("#ffe299")))
	b.pressed.connect(callback)
	parent.add_child(b)

	if not subtitle_text.is_empty():
		var sub := _label(b, subtitle_text, 14, Color("#ffe9b8"))
		sub.name = "SubLabel"
		sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub.position = Vector2(22, sz.y - 26.0)
	return b

func _secondary_stage_button(parent: Control, title: String, pos: Vector2, sz: Vector2, callback: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.position = pos
	b.size = sz
	b.custom_minimum_size = sz
	b.add_theme_font_override("font", _display_font)
	b.add_theme_font_size_override("font_size", 19)
	b.add_theme_color_override("font_color", Color("#dff1fc"))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", _sc2_box(Color(0.05, 0.12, 0.19, 0.92), Color("#3c6e8a"), 1, 3, 5))
	b.add_theme_stylebox_override("hover", _sc2_box(Color(0.10, 0.23, 0.34, 0.98), Color("#7ee2f7"), 1, 4, 5))
	b.add_theme_stylebox_override("pressed", _sc2_box(Color(0.14, 0.29, 0.42, 1.0), Color.WHITE, 1, 4, 5))
	b.add_theme_stylebox_override("focus", _focus_box(Color("#7ee2f7")))
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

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

func _wrapped_label(parent: Control, title: String, font_size: int, color: Color, pos: Vector2, box_size: Vector2) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = true
	label.text = title
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	label.position = pos
	label.size = box_size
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

func _menu_button(parent: VBoxContainer, title: String, detail: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = 60
	button.add_theme_font_override("font", _display_font)
	button.add_theme_font_size_override("font_size", 24)
	button.add_theme_color_override("font_color", Color("#e8f3fc"))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_focus_color", Color.WHITE)
	button.add_theme_stylebox_override("normal", _button_style(Color(0.045, 0.095, 0.15, 0.90), Color("#2c5268"), 3))
	button.add_theme_stylebox_override("hover", _button_style(Color("#133143"), Color("#63c5dc"), 5))
	button.add_theme_stylebox_override("pressed", _button_style(Color("#1c4053"), Color("#9ae7f5"), 5))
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

# ---------------------------------------------------------------------------
# Keyboard & Automation / E2E UI State
# ---------------------------------------------------------------------------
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

func _control_centers() -> Dictionary:
	var out := {}
	for key in _menu_buttons:
		var btn: Control = _menu_buttons[key]
		if is_instance_valid(btn) and btn.is_visible_in_tree():
			var gr := btn.get_global_rect()
			out[key] = [gr.get_center().x, gr.get_center().y]
	return out

func ui_state() -> Dictionary:
	return {
		"screen": "title",
		"page": _page,
		"top_bar_visible": _top_bar.visible if _top_bar else false,
		"nav_modes": ["campaign", "coop", "skirmish", "scenarios", "replays"],
		"replays_count": _replays_entries.size(),
		"selected_replay_title": str(_selected_replay_data.get("title", "")),
		"selected_replay_actions": int(_selected_replay_data.get("summary", {}).get("action_count", 0)),
		"menu_controls": _control_centers(),
		"resume_available": SimEngine.resume_from_title,
		"confirmation": _confirmation_title(),
		"coop_difficulty": _coop_diff_id,
		"coop_intensity": _coop_intensity if _coop_diff_id == "brutal_plus" else 0,
		"coop_partner_mode": _coop_partner_mode,
		"coop_editing_seat": _coop_editing_seat,
		"coop_seat_1_commander": str(_coop_profile.get("seat_1_commander", "marshal_vale")),
		"coop_seat_2_commander": str(_coop_profile.get("seat_2_commander", "hierarch_neral")),
		"coop_mastery_modal_visible": _coop_mastery_modal.visible if _coop_mastery_modal else false,
		"coop_watching_ai": RTSCoop.watching_ai,
		"coop_active": RTSCoop.active(),
		"coop_status": RTSCoop.status,
		"online_status": RTSNetwork.state,
		"online_seat": RTSNetwork.seat,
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
	var target_page := str(request.get("page", ""))
	if target_page != "" and target_page != _page:
		match target_page:
			"main": _show_home()
			"campaign": _open_campaign()
			"coop": _open_coop()
			"skirmish": _open_versus()
			"online": _open_online()
			"scenarios": _open_scenarios()
			"replays": _open_replays()
			"settings": _open_options(MatchMenu.Layout.SETTINGS, "settings")
	if _page == "replays":
		if request.has("replay_filter"):
			_set_replay_browser_filter(str(request.get("replay_filter")))
		if request.has("select_replay"):
			var ridx: int = int(request.get("select_replay"))
			if _replay_list and ridx >= 0 and ridx < _replays_entries.size():
				_replay_list.select(ridx)
				_on_replay_selected(ridx)
		if bool(request.get("watch_replay", false)):
			_watch_selected_replay()
	if _page == "coop":
		if request.has("coop_editing_seat"):
			_select_coop_editing_seat(int(request.get("coop_editing_seat")))
		if request.has("coop_commander"):
			_select_coop_commander(str(request.get("coop_commander")))
		if request.has("coop_prestige"):
			_select_coop_prestige(int(request.get("coop_prestige")))
		if request.has("coop_masteries_open"):
			if bool(request.get("coop_masteries_open")):
				_open_coop_mastery_modal()
			elif _coop_mastery_modal:
				_coop_mastery_modal.hide()
		if request.has("coop_difficulty"):
			_select_coop_difficulty(str(request.get("coop_difficulty")))
		if request.has("coop_intensity"):
			_select_coop_intensity(int(request.get("coop_intensity")))
		if request.has("coop_partner_mode"):
			_select_coop_partner_mode(str(request.get("coop_partner_mode")))
		if bool(request.get("launch_coop", false)):
			_launch_coop()
	if _campaign and _page == "campaign":
		if request.has("hub_room") or request.has("hub_console") or request.has("hub_mission") or request.has("play_cutscene"):
			if not _campaign.visible:
				_enter_campaign()
		_campaign.apply_control(request)
	return ui_state()
