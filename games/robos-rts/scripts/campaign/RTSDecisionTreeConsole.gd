extends Control

# RTSDecisionTreeConsole.gd — Interactive Starfall Command Play Decision Tree &
# Wings of Liberty-Style Split-Choice Deck ("Choose Your Side" + Cutscene Theater Router).

signal play_cutscene_requested(cutscene_id: String, return_branch_id: String)
signal stage_mission_requested(mission_index: int)
signal open_archive_requested
signal closed

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const ConsoleTheme = preload("res://scripts/campaign/RTSConsoleTheme.gd")
const CutsceneData = preload("res://scripts/campaign/RTSCutsceneData.gd")

var showcase: Node
var selected_node_id := "branch:haven"

var _graph_canvas: Control
var _node_buttons: Dictionary = {}
var _deck_holder: Control
var _status_banner: Label

const DAG_NODES := [
	{"id": "story:intro_cinematic", "col": 0, "row": 0, "title": "Opening: The Deal", "sub": "+ Saloon Whiskey", "kind": "story", "cutscene": "intro_cinematic", "req": ""},
	{"id": "story:arc_1_vesper", "col": 0, "row": 1, "title": "Act I: Old Times", "sub": "Trychus Reunion", "kind": "story", "cutscene": "arc_1_vesper", "req": "campaign-cut-the-signal"},
	{"id": "story:arc_2_dawn", "col": 0, "row": 2, "title": "Escape Dawn Reach", "sub": "Board Starfall", "kind": "story", "cutscene": "arc_2_dawn", "req": "campaign-hold-for-dawn"},

	{"id": "branch:haven", "col": 1, "row": 0, "title": "CHOICE I: HAVEN", "sub": "Save vs. Purge", "kind": "branch", "branch": "haven", "req": "campaign-ashfall"},
	{"id": "story:neral_crystal_arrival", "col": 1, "row": 2, "title": "Neral's Warning", "sub": "Memory Crystal", "kind": "story", "cutscene": "neral_crystal_arrival", "req": "campaign-vaultbreaker"},

	{"id": "branch:covert", "col": 2, "row": 0, "title": "CHOICE II: COVERT", "sub": "Voss vs. Kael", "kind": "branch", "branch": "covert", "req": "campaign-verdant-pressure"},
	{"id": "story:prophecy_epilogue", "col": 2, "row": 2, "title": "Echoes of Eternity", "sub": "Prophecy 4/4", "kind": "story", "cutscene": "prophecy_epilogue", "req": "campaign-last-light"},

	{"id": "story:rebellion_media_blitz", "col": 3, "row": 0, "title": "Media Blitz", "sub": "FRN Override", "kind": "story", "cutscene": "rebellion_media_blitz", "req": "campaign-airwave-coup"},
	{"id": "story:cantina_bar_fight", "col": 3, "row": 2, "title": "Cantina Bar Fight", "sub": "& Arden Pact", "kind": "story", "cutscene": "cantina_bar_fight", "req": "campaign-rift-silence"},

	{"id": "branch:cinderfall", "col": 4, "row": 1, "title": "CHOICE III: VECTOR", "sub": "Tunnels vs. Sky", "kind": "branch", "branch": "cinderfall", "req": "campaign-cinderfall"},

	{"id": "story:finale_fire_and_fury", "col": 5, "row": 0, "title": "Fire and Fury", "sub": "Relic Speech", "kind": "story", "cutscene": "finale_fire_and_fury", "req": "campaign-cinderfall"},
	{"id": "story:arc_4_victory", "col": 5, "row": 2, "title": "The Showdown", "sub": "Cinderfall Dawn", "kind": "story", "cutscene": "arc_4_victory", "req": "campaign-last-charge"},
]

const DAG_EDGES := [
	["story:intro_cinematic", "story:arc_1_vesper"],
	["story:arc_1_vesper", "story:arc_2_dawn"],
	["story:arc_2_dawn", "branch:haven"],
	["story:arc_2_dawn", "story:neral_crystal_arrival"],
	["branch:haven", "branch:covert"],
	["story:neral_crystal_arrival", "story:prophecy_epilogue"],
	["branch:covert", "story:rebellion_media_blitz"],
	["story:prophecy_epilogue", "story:cantina_bar_fight"],
	["story:rebellion_media_blitz", "story:cantina_bar_fight"],
	["story:rebellion_media_blitz", "branch:cinderfall"],
	["story:cantina_bar_fight", "branch:cinderfall"],
	["branch:cinderfall", "story:finale_fire_and_fury"],
	["story:finale_fire_and_fury", "story:arc_4_victory"],
]

const STORY_DESCRIPTIONS := {
	"intro_cinematic": "Six-shot 3D Blackgate Penitentiary power-armor suit-up ('The Deal'), chained into Vesper Outpost Saloon ('Public Enemy') to kick off Operation 01.",
	"arc_1_vesper": "After toppling the Vesper Gate relay, Corporal Trychus strides into the saloon in Mk-IV Breacher armor with a lucrative Aurelian Relic contract at White Ridge.",
	"arc_2_dawn": "As Gnarl Brood swarms overrun Dawn Reach, MSV Starfall drops out of FTL overhead to clear the skies and welcome Vale's crew aboard the flagship.",
	"neral_crystal_arrival": "Deck lights cut out aboard MSV Starfall as ancient Prelate Seer Neral delivers the Memory Crystal, revealing the apocalyptic fate awaiting a divided sector.",
	"prophecy_epilogue": "Completing all four Memory Crystal visions reveals the Concord's glorious final stand and cements the Aurelian Relic as the sector's sole salvation.",
	"rebellion_media_blitz": "Recovering Directorate broadcasts overrides FRN Studio 01 live on air, exposing Chancellor Morrow's betrayal of Dawn Reach and sparking capital uprisings.",
	"cantina_bar_fight": "Tensions boil over in Deck 04 Cantina until Captain Vale short-circuits Trychus's armor with the Jukebox power conduit and seals the Cinderfall alliance with Marshal Arden.",
	"finale_fire_and_fury": "Holding a fallen soldier's dog tags beside the towering 5-piece Aurelian Relic, Captain Vale rallies every outlaw and trooper for thirty minutes of fire and fury.",
	"arc_4_victory": "The fully charged Aurelian Relic unleashes a planetary nova across Cinderfall; Vale breaks Morrow's kill-order standoff in the crater and walks out into a golden sunrise.",
}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.03, 0.06, 0.90)
	add_child(dim)

	var chassis := ConsoleTheme.MonitorChassis.new()
	chassis.mode = ConsoleTheme.MonitorChassis.Mode.TECH_ARMORY
	chassis.header_title = "CAMPAIGN DECISION TREE"
	chassis.position = Vector2(68, 22)
	chassis.size = Vector2(1784, 1036)
	chassis.screen_rect = Rect2(104, 96, 1576, 864)
	add_child(chassis)

	var screen_bg := ColorRect.new()
	screen_bg.position = Vector2(172, 118)
	screen_bg.size = Vector2(1576, 864)
	screen_bg.color = Color("#050c14")
	screen_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen_bg)

	var hdr := Label.new()
	hdr.text = "ASHFALL SIGNAL  //  STORY CUTSCENE & PLAY DECISION MATRIX"
	hdr.position = Vector2(202, 132)
	hdr.add_theme_font_override("font", ConsoleTheme.title_font())
	hdr.add_theme_font_size_override("font_size", 16)
	hdr.add_theme_color_override("font_color", Color("#72ecff"))
	add_child(hdr)

	_status_banner = Label.new()
	_status_banner.position = Vector2(820, 132)
	_status_banner.size = Vector2(900, 24)
	_status_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_banner.add_theme_font_override("font", ConsoleTheme.body_font())
	_status_banner.add_theme_font_size_override("font_size", 14)
	_status_banner.add_theme_color_override("font_color", Color("#8ff2b2"))
	add_child(_status_banner)

	_graph_canvas = Control.new()
	_graph_canvas.position = Vector2(188, 164)
	_graph_canvas.size = Vector2(1544, 344)
	_graph_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_graph_canvas.draw.connect(_draw_dag)
	add_child(_graph_canvas)

	_build_dag_buttons()

	_deck_holder = Control.new()
	_deck_holder.position = Vector2(198, 520)
	_deck_holder.size = Vector2(1524, 392)
	add_child(_deck_holder)

	var footer := HBoxContainer.new()
	footer.position = Vector2(198, 922)
	footer.size = Vector2(1524, 48)
	footer.add_theme_constant_override("separation", 14)
	add_child(footer)

	var tip := Label.new()
	tip.text = "Select any⚡Decision Split to watch its Dilemma 3D Cutscene, commit your canonical branch, or launch its Operation."
	tip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip.add_theme_font_override("font", ConsoleTheme.body_font())
	tip.add_theme_font_size_override("font_size", 15)
	tip.add_theme_color_override("font_color", Color("#98bfd0"))
	footer.add_child(tip)

	var arch_btn := Button.new()
	arch_btn.text = "ALL CUTSCENES ARCHIVE"
	arch_btn.custom_minimum_size = Vector2(246, 44)
	ConsoleTheme.apply_teal_tab_button(arch_btn, 15)
	arch_btn.pressed.connect(func(): open_archive_requested.emit())
	footer.add_child(arch_btn)

	var close_btn := Button.new()
	close_btn.text = "CLOSE"
	close_btn.custom_minimum_size = Vector2(168, 44)
	ConsoleTheme.apply_emerald_button(close_btn, 18, false)
	close_btn.pressed.connect(func(): closed.emit())
	footer.add_child(close_btn)


func _node_pos(col: int, row: int) -> Vector2:
	return Vector2(26.0 + float(col) * 252.0, 18.0 + float(row) * 112.0)


func _build_dag_buttons() -> void:
	for nd_v in DAG_NODES:
		var nd: Dictionary = nd_v
		var nid := str(nd.id)
		var pt := _node_pos(int(nd.col), int(nd.row))
		var btn := Button.new()
		btn.toggle_mode = true
		btn.position = _graph_canvas.position + pt
		btn.size = Vector2(222, 78)
		ConsoleTheme.apply_teal_tab_button(btn, 14)
		btn.pressed.connect(func(): select_node(nid))
		add_child(btn)
		_node_buttons[nid] = btn


func _is_node_unlocked(nd: Dictionary, completed: Array[String]) -> bool:
	var req := str(nd.get("req", ""))
	if req.is_empty():
		return true
	if req in completed:
		return true
	if str(nd.get("cutscene", "")) == "cantina_bar_fight" and (completed.size() >= 18 or "campaign-fireline" in completed):
		return true
	return false


func open_tree(focus_branch_or_node: String = "") -> void:
	var completed := Campaign.completed_missions()
	if not focus_branch_or_node.is_empty():
		if focus_branch_or_node.begins_with("branch:") or focus_branch_or_node.begins_with("story:"):
			selected_node_id = focus_branch_or_node
		else:
			selected_node_id = "branch:" + focus_branch_or_node
	else:
		# Default to the furthest unlocked decision branch, or haven!
		if "campaign-cinderfall" in completed:
			selected_node_id = "branch:cinderfall"
		elif "campaign-verdant-pressure" in completed:
			selected_node_id = "branch:covert"
		else:
			selected_node_id = "branch:haven"
	show()
	refresh_tree()


func select_node(node_id: String) -> void:
	selected_node_id = node_id
	refresh_tree()


func refresh_tree() -> void:
	var completed := Campaign.completed_missions()
	var hc := CutsceneData.decision_choice("haven")
	var cc := CutsceneData.decision_choice("covert")
	var fc := CutsceneData.decision_choice("cinderfall")
	_status_banner.text = "ACTIVE DECISIONS  ·  Haven: %s   |   Covert: %s   |   Cinderfall: %s" % [
		hc.to_upper() if not hc.is_empty() else "UNDECIDED",
		cc.to_upper() if not cc.is_empty() else "UNDECIDED",
		fc.to_upper() if not fc.is_empty() else "UNDECIDED",
	]

	for nd_v in DAG_NODES:
		var nd: Dictionary = nd_v
		var nid := str(nd.id)
		var btn: Button = _node_buttons[nid]
		var unlocked := _is_node_unlocked(nd, completed)
		var sel := (nid == selected_node_id)
		btn.set_pressed_no_signal(sel)
		var badge := "✓ " if unlocked else "🔒 "
		if str(nd.kind) == "branch":
			var b_choice := CutsceneData.decision_choice(str(nd.branch))
			badge = "★ " if not b_choice.is_empty() else ("⚡ " if unlocked else "🔒 ")
		btn.text = "%s%s\n%s" % [badge, str(nd.title), str(nd.sub)]
		if str(nd.kind) == "branch":
			ConsoleTheme.apply_emerald_button(btn, 14, sel)
			if unlocked and not sel:
				btn.add_theme_color_override("font_color", Color("#ffe47a"))
		else:
			ConsoleTheme.apply_teal_tab_button(btn, 14)
			if sel:
				btn.add_theme_color_override("font_color", Color("#ffffff"))
			elif not unlocked:
				btn.add_theme_color_override("font_color", Color("#6d8594"))

	if _graph_canvas:
		_graph_canvas.queue_redraw()
	_rebuild_deck(completed)


func _draw_dag() -> void:
	var completed := Campaign.completed_missions()
	var pos_map := {}
	var unlock_map := {}
	for nd_v in DAG_NODES:
		var nd: Dictionary = nd_v
		var nid := str(nd.id)
		pos_map[nid] = _node_pos(int(nd.col), int(nd.row)) + Vector2(111.0, 39.0)
		unlock_map[nid] = _is_node_unlocked(nd, completed)

	_graph_canvas.draw_rect(Rect2(Vector2.ZERO, _graph_canvas.size), Color(0.03, 0.07, 0.11, 0.85), true)
	_graph_canvas.draw_rect(Rect2(Vector2.ZERO, _graph_canvas.size), Color("#255364"), false, 1.5)

	for edge in DAG_EDGES:
		var a_id: String = edge[0]
		var b_id: String = edge[1]
		var p0: Vector2 = pos_map[a_id] + Vector2(111.0, 0.0)
		var p1: Vector2 = pos_map[b_id] - Vector2(111.0, 0.0)
		var active: bool = bool(unlock_map[a_id]) and bool(unlock_map[b_id])
		var col := Color(0.35, 0.95, 0.68, 0.85) if active else Color(0.22, 0.40, 0.48, 0.45)
		var mid_x := (p0.x + p1.x) * 0.5
		_graph_canvas.draw_line(p0, Vector2(mid_x, p0.y), col, 2.6, true)
		_graph_canvas.draw_line(Vector2(mid_x, p0.y), Vector2(mid_x, p1.y), col, 2.6, true)
		_graph_canvas.draw_line(Vector2(mid_x, p1.y), p1, col, 2.6, true)


func _rebuild_deck(completed: Array[String]) -> void:
	for c in _deck_holder.get_children():
		_deck_holder.remove_child(c)
		c.queue_free()

	if selected_node_id.begins_with("branch:"):
		var b_id := selected_node_id.trim_prefix("branch:")
		for b_v in CutsceneData.DECISION_BRANCHES:
			var b: Dictionary = b_v
			if str(b.id) == b_id:
				_build_branch_split_deck(b, completed)
				return

	var c_id := selected_node_id.trim_prefix("story:")
	_build_story_cutscene_deck(c_id, completed)


func _build_branch_split_deck(branch: Dictionary, completed: Array[String]) -> void:
	var b_id := str(branch.id)
	var chosen := CutsceneData.decision_choice(b_id)
	var dilemma_id := str(branch.dilemma_cutscene)
	var dilemma_unlocked: bool = str(branch.unlock_mission) in completed

	var root_v := VBoxContainer.new()
	root_v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_v.add_theme_constant_override("separation", 10)
	_deck_holder.add_child(root_v)

	# Top Dilemma Bar
	var top_bar := PanelContainer.new()
	top_bar.add_theme_stylebox_override("panel", ConsoleTheme.style_box(Color(0.04, 0.11, 0.16, 0.95), Color("#42b8d4"), 2, 3, 16, 8))
	root_v.add_child(top_bar)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 16)
	top_bar.add_child(top_row)

	var title_v := VBoxContainer.new()
	title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_v.add_theme_constant_override("separation", 2)
	top_row.add_child(title_v)

	var t_lbl := Label.new()
	t_lbl.text = str(branch.title)
	t_lbl.add_theme_font_override("font", ConsoleTheme.title_font())
	t_lbl.add_theme_font_size_override("font_size", 21)
	t_lbl.add_theme_color_override("font_color", Color("#ffe680"))
	title_v.add_child(t_lbl)

	var s_lbl := Label.new()
	s_lbl.text = str(branch.subtitle)
	s_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	s_lbl.add_theme_font_override("font", ConsoleTheme.body_font())
	s_lbl.add_theme_font_size_override("font_size", 15)
	s_lbl.add_theme_color_override("font_color", Color("#d2eaf6"))
	title_v.add_child(s_lbl)

	var dil_btn := Button.new()
	dil_btn.text = "🎬 WATCH DILEMMA 3D CUTSCENE ▸"
	dil_btn.custom_minimum_size = Vector2(316, 48)
	ConsoleTheme.apply_emerald_button(dil_btn, 16, dilemma_unlocked)
	dil_btn.pressed.connect(func(): play_cutscene_requested.emit(dilemma_id, b_id))
	top_row.add_child(dil_btn)

	# Side-by-Side Path A vs Path B "Choose Your Side" Cards!
	var split_row := HBoxContainer.new()
	split_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split_row.add_theme_constant_override("separation", 16)
	root_v.add_child(split_row)

	for opt_key in ["option_a", "option_b"]:
		var opt: Dictionary = branch[opt_key]
		split_row.add_child(_build_option_card(b_id, opt, chosen, completed))


func _build_option_card(branch_id: String, opt: Dictionary, chosen: String, completed: Array[String]) -> PanelContainer:
	var c_key := str(opt.choice_key)
	var m_id := str(opt.mission_id)
	var m_idx := CutsceneData.mission_index_by_id(m_id)
	var is_chosen := (chosen == c_key)
	var is_done: bool = m_id in completed
	var is_avail := m_idx >= 0 and Campaign.mission_available(m_idx, completed)
	var accent: Color = opt.color

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bg_col := Color(0.05, 0.14, 0.12, 0.96) if is_chosen else Color(0.03, 0.08, 0.12, 0.95)
	var border_col := accent if (is_chosen or is_avail or is_done) else Color("#2f4c58")
	card.add_theme_stylebox_override("panel", ConsoleTheme.style_box(bg_col, border_col, 3 if is_chosen else 2, 4, 16, 12))

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)

	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 12)
	col.add_child(head_row)

	if showcase:
		var p_box := PanelContainer.new()
		p_box.custom_minimum_size = Vector2(68, 68)
		p_box.add_theme_stylebox_override("panel", ConsoleTheme.style_box(Color("#071319"), border_col, 1, 2, 2, 2))
		var p_tex := TextureRect.new()
		p_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		p_tex.texture = showcase.load_art_texture("res://assets/ui/campaign/portrait_%s.webp" % str(opt.portrait))
		p_box.add_child(p_tex)
		head_row.add_child(p_box)

	var h_text := VBoxContainer.new()
	h_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h_text.add_theme_constant_override("separation", 2)
	head_row.add_child(h_text)

	var badge_txt := "★ CHOSEN CAMPAIGN PATH" if is_chosen else ("✓ OPERATION COMPLETED" if is_done else ("READY TO DEPLOY" if is_avail else "LOCKED BRANCH"))
	var badge := Label.new()
	badge.text = "%s  ·  ALLY: %s" % [badge_txt, str(opt.ally).to_upper()]
	badge.add_theme_font_override("font", ConsoleTheme.title_font())
	badge.add_theme_font_size_override("font_size", 13)
	badge.add_theme_color_override("font_color", accent if (is_chosen or is_done or is_avail) else Color("#7f9ead"))
	h_text.add_child(badge)

	var title := Label.new()
	title.text = "%s  —  %s" % [str(opt.label), str(opt.mission_title).to_upper()]
	title.add_theme_font_override("font", ConsoleTheme.title_font())
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#f2fbff"))
	h_text.add_child(title)

	var sum_lbl := Label.new()
	sum_lbl.text = str(opt.summary)
	sum_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sum_lbl.add_theme_font_override("font", ConsoleTheme.body_font())
	sum_lbl.add_theme_font_size_override("font_size", 15)
	sum_lbl.add_theme_color_override("font_color", Color("#d6eaf5"))
	col.add_child(sum_lbl)

	var cons_lbl := Label.new()
	cons_lbl.text = "▸ " + str(opt.consequence)
	cons_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cons_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cons_lbl.add_theme_font_override("font", ConsoleTheme.body_font())
	cons_lbl.add_theme_font_size_override("font_size", 14)
	cons_lbl.add_theme_color_override("font_color", Color("#8ef2b4"))
	col.add_child(cons_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	col.add_child(btn_row)

	var choose_btn := Button.new()
	choose_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choose_btn.custom_minimum_size.y = 44
	if m_idx >= 0 and is_avail:
		choose_btn.text = "★ COMMIT & OPEN MISSION ▸" if not is_done else "★ SET CANONICAL & REPLAY ▸"
		ConsoleTheme.apply_emerald_button(choose_btn, 15, true)
		choose_btn.pressed.connect(func():
			CutsceneData.set_decision_choice(branch_id, c_key)
			refresh_tree()
			stage_mission_requested.emit(m_idx))
	else:
		choose_btn.text = "★ PRE-COMMIT THIS SIDE" if chosen != c_key else "★ PATH COMMITTED"
		ConsoleTheme.apply_teal_tab_button(choose_btn, 15)
		choose_btn.pressed.connect(func():
			CutsceneData.set_decision_choice(branch_id, c_key)
			refresh_tree())
	btn_row.add_child(choose_btn)

	var out_btn := Button.new()
	out_btn.custom_minimum_size = Vector2(246, 44)
	out_btn.text = "🎬 OUTCOME CUTSCENE ▸"
	ConsoleTheme.apply_teal_tab_button(out_btn, 14)
	out_btn.pressed.connect(func(): play_cutscene_requested.emit(str(opt.outcome_cutscene), branch_id))
	btn_row.add_child(out_btn)

	return card


func _build_story_cutscene_deck(cutscene_id: String, completed: Array[String]) -> void:
	var spec := CutsceneData.hub_cutscene(cutscene_id)
	var shots: Array = spec.get("shots", [])
	var unlocked := true
	for nd_v in DAG_NODES:
		var nd: Dictionary = nd_v
		if str(nd.get("cutscene", "")) == cutscene_id:
			unlocked = _is_node_unlocked(nd, completed)
			break

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", ConsoleTheme.style_box(Color(0.03, 0.09, 0.14, 0.96), Color("#3ea8c2"), 2, 4, 24, 20))
	_deck_holder.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)

	var badge := Label.new()
	badge.text = ("UNLOCKED IN CAMPAIGN  ·  %d REAL-TIME 3D SHOTS" % shots.size()) if unlocked else ("CAMPAIGN MILESTONE PREVIEW  ·  %d REAL-TIME 3D SHOTS" % shots.size())
	badge.add_theme_font_override("font", ConsoleTheme.title_font())
	badge.add_theme_font_size_override("font_size", 15)
	badge.add_theme_color_override("font_color", Color("#64f5a2") if unlocked else Color("#ffd878"))
	col.add_child(badge)

	var title := Label.new()
	title.text = str(spec.get("title", cutscene_id.to_upper()))
	title.add_theme_font_override("font", ConsoleTheme.title_font())
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color("#f0faff"))
	col.add_child(title)

	var desc := Label.new()
	desc.text = str(STORY_DESCRIPTIONS.get(cutscene_id, "Real-time 3D Godot 4 campaign story sequence."))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc.add_theme_font_override("font", ConsoleTheme.body_font())
	desc.add_theme_font_size_override("font_size", 19)
	desc.add_theme_color_override("font_color", Color("#d8ecf7"))
	col.add_child(desc)

	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 16)
	col.add_child(act_row)

	var play_btn := Button.new()
	play_btn.text = "🎬 PLAY 3D CUTSCENE ▸"
	play_btn.custom_minimum_size = Vector2(290, 52)
	ConsoleTheme.apply_emerald_button(play_btn, 18, true)
	play_btn.pressed.connect(func(): play_cutscene_requested.emit(cutscene_id, "story:" + cutscene_id))
	act_row.add_child(play_btn)

	if cutscene_id == "intro_cinematic":
		var sal_btn := Button.new()
		sal_btn.text = "🎬 PLAY OPENING II: VESPER SALOON ▸"
		sal_btn.custom_minimum_size = Vector2(340, 52)
		ConsoleTheme.apply_teal_tab_button(sal_btn, 16)
		sal_btn.pressed.connect(func(): play_cutscene_requested.emit("saloon_whiskey_intro", "story:intro_cinematic"))
		act_row.add_child(sal_btn)
