extends Node2D

const VW := 512
const VH := 480

const BASE_CLASSES := ["Fighter", "Thief", "Black Belt", "Red Mage", "White Mage", "Black Mage"]
const CLASS_SLUGS := {
	"Fighter": "fighter",
	"Thief": "thief",
	"Black Belt": "black_belt",
	"Red Mage": "red_mage",
	"White Mage": "white_mage",
	"Black Mage": "black_mage"
}
const DEFAULT_NAMES := ["ZEST", "SAIL", "ROBO", "MAGE"]
const NAME_MAX := 4

## NES-style name keyboard. Row 4 holds three wide keys spread over the 10 columns.
const KB_ROWS := [
	["A", "B", "C", "D", "E", "F", "G", "H", "I", "J"],
	["K", "L", "M", "N", "O", "P", "Q", "R", "S", "T"],
	["U", "V", "W", "X", "Y", "Z", "-", ".", "!", "?"],
	["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"],
]
const KB_COLS := 10
const KB_WIDE_KEYS := [["SPC", 0, 3], ["DEL", 4, 6], ["END", 7, 9]]
const KB_END_COL := 8
const KB_CELL := Vector2(44, 22)
const KB_ORIGIN := Vector2(20, 34)

var _step_mode: String = "class_select"
var _active_slot: int = 0
var _slot_class_indices: Array[int] = [0, 1, 4, 5] # Fighter, Thief, White Mage, Black Mage
var _slot_names: Array[String] = ["ZEST", "SAIL", "ROBO", "MAGE"]
var _slot_confirmed: Array[bool] = [false, false, false, false]

var _kb_row: int = 4
var _kb_col: int = KB_END_COL
var _name_buffer: String = ""
var _buffer_fresh: bool = true # first typed letter replaces the preset name

var _cards: Array[Panel] = []
var _class_labels: Array[Label] = []
var _name_labels: Array[Label] = []
var _stat_labels: Array[Label] = []
var _sprites: Array[TextureRect] = []
var _status_banner: Label
var _kb_panel: Panel
var _kb_title: Label
var _kb_cursor: ColorRect
var _kb_labels: Array[Label] = []
var _music: AudioStreamPlayer

func _ready() -> void:
	_build_ui()
	_refresh_ui()
	_start_music()

func _start_music() -> void:
	var path := "res://assets/music/12_-_menu_screen.mp3"
	if ResourceLoader.exists(path):
		_music = AudioStreamPlayer.new()
		_music.stream = load(path)
		_music.volume_db = -6.0
		add_child(_music)
		_music.play()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.12, 1.0)
	bg.size = Vector2(VW, VH)
	add_child(bg)

	var hdr_panel := NESWindow.make_panel(Vector2(16, 12), Vector2(VW - 32, 48), NESWindow.NES_BLUE)
	add_child(hdr_panel)
	var hdr_lbl := NESWindow.make_label("CREATE YOUR 4 LIGHT WARRIORS", Vector2(0, 12), Vector2(VW - 32, 24), 18, NESWindow.NES_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	hdr_panel.add_child(hdr_lbl)

	var positions := [
		Vector2(16, 70),
		Vector2(264, 70),
		Vector2(16, 244),
		Vector2(264, 244)
	]

	for i in range(4):
		var card := NESWindow.make_panel(positions[i], Vector2(232, 162), NESWindow.NES_BLUE)
		add_child(card)
		_cards.append(card)

		var slot_hdr := NESWindow.make_label("WARRIOR %d" % (i + 1), Vector2(12, 8), Vector2(120, 20), 12, NESWindow.NES_DIM)
		card.add_child(slot_hdr)

		var cls_lbl := NESWindow.make_label("◄ FIGHTER ►", Vector2(12, 30), Vector2(208, 24), 16, NESWindow.NES_GOLD)
		card.add_child(cls_lbl)
		_class_labels.append(cls_lbl)

		var spr := TextureRect.new()
		spr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		spr.position = Vector2(22, 64)
		spr.size = Vector2(48, 72)
		card.add_child(spr)
		_sprites.append(spr)

		var nm_lbl := NESWindow.make_label("NAME: ZEST", Vector2(84, 62), Vector2(138, 22), 14, NESWindow.NES_WHITE)
		card.add_child(nm_lbl)
		_name_labels.append(nm_lbl)

		var st_lbl := NESWindow.make_label("", Vector2(84, 86), Vector2(138, 68), 11, NESWindow.NES_DIM)
		card.add_child(st_lbl)
		_stat_labels.append(st_lbl)

	var footer_panel := NESWindow.make_panel(Vector2(16, 418), Vector2(VW - 32, 48), NESWindow.NES_DARK)
	add_child(footer_panel)
	_status_banner = NESWindow.make_label("", Vector2(8, 12), Vector2(VW - 48, 24), 13, NESWindow.NES_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	footer_panel.add_child(_status_banner)
	_build_keyboard()

func _build_keyboard() -> void:
	_kb_panel = NESWindow.make_panel(Vector2(16, 244), Vector2(VW - 32, 162), NESWindow.NES_BLUE)
	_kb_panel.visible = false
	add_child(_kb_panel)
	_kb_title = NESWindow.make_label("", Vector2(12, 6), Vector2(VW - 56, 22), 14, NESWindow.NES_GOLD)
	_kb_panel.add_child(_kb_title)
	_kb_cursor = ColorRect.new()
	_kb_cursor.color = Color(1.0, 0.85, 0.3, 0.35)
	_kb_panel.add_child(_kb_cursor)
	for r in range(KB_ROWS.size()):
		for c in range(KB_COLS):
			_add_key_label(KB_ROWS[r][c], r, c, c)
	for wk in KB_WIDE_KEYS:
		_add_key_label(wk[0], KB_ROWS.size(), wk[1], wk[2])

func _add_key_label(txt: String, row: int, c0: int, c1: int) -> void:
	var pos := KB_ORIGIN + Vector2(c0 * KB_CELL.x, row * (KB_CELL.y + 2))
	var w := (c1 - c0 + 1) * KB_CELL.x
	var l := NESWindow.make_label(txt, pos, Vector2(w, KB_CELL.y), 14, NESWindow.NES_WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_kb_panel.add_child(l)
	_kb_labels.append(l)

func _kb_key_at(row: int, col: int) -> String:
	if row < KB_ROWS.size():
		return KB_ROWS[row][col]
	for wk in KB_WIDE_KEYS:
		if col >= wk[1] and col <= wk[2]:
			return wk[0]
	return "END"

func _kb_span(row: int, col: int) -> Vector2i:
	if row < KB_ROWS.size():
		return Vector2i(col, col)
	for wk in KB_WIDE_KEYS:
		if col >= wk[1] and col <= wk[2]:
			return Vector2i(wk[1], wk[2])
	return Vector2i(col, col)

func _refresh_keyboard() -> void:
	var on := _step_mode == "name_entry"
	_kb_panel.visible = on
	if not on:
		return
	# Cover the row of cards the active hero is not in.
	_kb_panel.position = Vector2(16, 244) if _active_slot < 2 else Vector2(16, 70)
	var shown := _name_buffer
	if shown.length() < NAME_MAX:
		shown += "_"
	_kb_title.text = "WARRIOR %d NAME:  %s" % [_active_slot + 1, shown]
	var span := _kb_span(_kb_row, _kb_col)
	_kb_cursor.position = KB_ORIGIN + Vector2(span.x * KB_CELL.x, _kb_row * (KB_CELL.y + 2)) - Vector2(0, 1)
	_kb_cursor.size = Vector2((span.y - span.x + 1) * KB_CELL.x, KB_CELL.y + 2)
	var sel := _kb_key_at(_kb_row, _kb_col)
	for i in range(_kb_labels.size()):
		var row_i := i / KB_COLS if i < KB_ROWS.size() * KB_COLS else KB_ROWS.size()
		var hit := row_i == _kb_row and _kb_labels[i].text == sel
		_kb_labels[i].add_theme_color_override("font_color", NESWindow.NES_GOLD if hit else NESWindow.NES_WHITE)

func _refresh_ui() -> void:
	var gs := get_node_or_null("/root/GameState")
	for i in range(4):
		var cname: String = BASE_CLASSES[_slot_class_indices[i]]
		var is_active := (i == _active_slot and _step_mode != "ready")
		var prefix := "◄ " if (is_active and _step_mode == "class_select") else "  "
		var suffix := " ►" if (is_active and _step_mode == "class_select") else ""
		_class_labels[i].text = "%s%s%s" % [prefix, cname.to_upper(), suffix]
		_class_labels[i].add_theme_color_override("font_color", NESWindow.NES_GOLD if is_active else NESWindow.NES_WHITE)

		var name_prefix := "▶ NAME: " if (is_active and _step_mode == "name_entry") else "  NAME: "
		var confirmed_tag := " ✓" if _slot_confirmed[i] else ""
		var shown_name: String = _name_buffer if (is_active and _step_mode == "name_entry") else _slot_names[i]
		_name_labels[i].text = "%s%s%s" % [name_prefix, shown_name, confirmed_tag]
		_name_labels[i].add_theme_color_override("font_color", NESWindow.NES_GOLD if (is_active and _step_mode == "name_entry") else NESWindow.NES_WHITE)

		var slug: String = CLASS_SLUGS.get(cname, "fighter")
		var spr_path := "res://assets/sprites/classes/%s_battle.png" % slug
		var abs_p := ProjectSettings.globalize_path(spr_path)
		if FileAccess.file_exists(abs_p):
			var im := Image.load_from_file(abs_p)
			if im != null:
				_sprites[i].texture = ImageTexture.create_from_image(im)
		elif ResourceLoader.exists(spr_path):
			_sprites[i].texture = load(spr_path)

		if gs:
			var tpl: Dictionary = gs.get_class_template(cname)
			var st: Dictionary = tpl.get("startingStats", {})
			_stat_labels[i].text = "HP:%d  MP:%d\nSTR:%d AGI:%d\nINT:%d VIT:%d LCK:%d" % [
				int(st.get("hp", 30)), int(st.get("mpLv1", 0)),
				int(st.get("str", 10)), int(st.get("agi", 10)),
				int(st.get("int", 10)), int(st.get("vit", 10)), int(st.get("luck", 10))
			]

	if _step_mode == "class_select":
		var back := "   B PREV HERO" if _active_slot > 0 else ""
		_status_banner.text = "WARRIOR %d: ◄► CLASS   A OK%s" % [_active_slot + 1, back]
	elif _step_mode == "name_entry":
		_status_banner.text = "A TYPE   X DEL   START DONE   B BACK"
	else:
		_status_banner.text = "PARTY READY!  A BEGIN ADVENTURE   B BACK"
	_refresh_keyboard()

func _open_name_entry() -> void:
	_step_mode = "name_entry"
	_name_buffer = _slot_names[_active_slot]
	_buffer_fresh = true
	_kb_row = KB_ROWS.size()
	_kb_col = KB_END_COL
	_refresh_ui()

func _go_back_one_hero() -> void:
	if _active_slot <= 0:
		return
	_active_slot -= 1
	_slot_confirmed[_active_slot] = false
	_open_name_entry()

func _type_char(ch: String) -> void:
	if _buffer_fresh:
		_name_buffer = ""
		_buffer_fresh = false
	if _name_buffer.length() >= NAME_MAX:
		return
	_name_buffer += ch
	if _name_buffer.length() >= NAME_MAX:
		_kb_row = KB_ROWS.size()
		_kb_col = KB_END_COL
	_refresh_ui()

func _delete_char() -> void:
	_buffer_fresh = false
	if _name_buffer.length() > 0:
		_name_buffer = _name_buffer.substr(0, _name_buffer.length() - 1)
	_refresh_ui()

func _confirm_name() -> void:
	var nm := _name_buffer.strip_edges()
	if nm == "":
		nm = DEFAULT_NAMES[_active_slot]
	_slot_names[_active_slot] = nm
	_slot_confirmed[_active_slot] = true
	if _active_slot < 3:
		_active_slot += 1
		_step_mode = "class_select"
	else:
		_step_mode = "ready"
	_refresh_ui()

func _move_kb_cursor(dx: int, dy: int) -> void:
	var rows := KB_ROWS.size() + 1
	if dy != 0:
		_kb_row = (_kb_row + dy + rows) % rows
	if dx != 0:
		if _kb_row == KB_ROWS.size():
			# Jump whole wide keys instead of single columns.
			var span := _kb_span(_kb_row, _kb_col)
			var nxt := span.y + 1 if dx > 0 else span.x - 1
			_kb_col = (nxt + KB_COLS) % KB_COLS
			var ns := _kb_span(_kb_row, _kb_col)
			_kb_col = int((ns.x + ns.y) / 2.0)
		else:
			_kb_col = (_kb_col + dx + KB_COLS) % KB_COLS
	_refresh_ui()

func _press_kb_key() -> void:
	var key := _kb_key_at(_kb_row, _kb_col)
	match key:
		"END":
			_confirm_name()
		"DEL":
			_delete_char()
		"SPC":
			_type_char(" ")
		_:
			_type_char(key)

func _handle_name_key(event: InputEventKey) -> bool:
	if not event.pressed:
		return false
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			_confirm_name()
			return true
		KEY_BACKSPACE:
			_delete_char()
			return true
		KEY_ESCAPE:
			_step_mode = "class_select"
			_refresh_ui()
			return true
	if event.echo or event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return false
	var ch := String.chr(event.unicode).to_upper() if event.unicode > 0 else ""
	if ch.length() == 1 and (ch == " " or "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-.!?".contains(ch)):
		_type_char(ch)
		return true
	return false

func _name_entry_input(event: InputEvent) -> void:
	if event is InputEventKey and _handle_name_key(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton and event.pressed and event.button_index in [JOY_BUTTON_X, JOY_BUTTON_Y]:
		_delete_char()
		return
	if event.is_action_pressed("move_right") or event.is_action_pressed("ui_right"):
		_move_kb_cursor(1, 0)
	elif event.is_action_pressed("move_left") or event.is_action_pressed("ui_left"):
		_move_kb_cursor(-1, 0)
	elif event.is_action_pressed("move_down") or event.is_action_pressed("ui_down"):
		_move_kb_cursor(0, 1)
	elif event.is_action_pressed("move_up") or event.is_action_pressed("ui_up"):
		_move_kb_cursor(0, -1)
	elif event.is_action_pressed("ui_accept"):
		_press_kb_key()
	elif event.is_action_pressed("cmd_menu"):
		_confirm_name()
	elif event.is_action_pressed("ui_cancel"):
		_step_mode = "class_select"
		_refresh_ui()

func _unhandled_input(event: InputEvent) -> void:
	if _step_mode == "name_entry":
		_name_entry_input(event)
	elif _step_mode == "class_select":
		if event.is_action_pressed("move_right") or event.is_action_pressed("ui_right"):
			_slot_class_indices[_active_slot] = (_slot_class_indices[_active_slot] + 1) % BASE_CLASSES.size()
			_refresh_ui()
		elif event.is_action_pressed("move_left") or event.is_action_pressed("ui_left"):
			_slot_class_indices[_active_slot] = (_slot_class_indices[_active_slot] - 1 + BASE_CLASSES.size()) % BASE_CLASSES.size()
			_refresh_ui()
		elif event.is_action_pressed("ui_accept"):
			_open_name_entry()
		elif event.is_action_pressed("ui_cancel"):
			_go_back_one_hero()
	elif _step_mode == "ready":
		if event.is_action_pressed("ui_accept"):
			_finalize_party_and_start()
		elif event.is_action_pressed("ui_cancel"):
			_active_slot = 3
			_slot_confirmed[3] = false
			_open_name_entry()

func configure_slot(slot_idx: int, class_name_str: String, char_name: String) -> void:
	if slot_idx < 0 or slot_idx >= 4:
		return
	for idx in range(BASE_CLASSES.size()):
		if BASE_CLASSES[idx].to_lower() == class_name_str.to_lower():
			_slot_class_indices[slot_idx] = idx
			break
	if char_name.strip_edges() != "":
		_slot_names[slot_idx] = char_name.strip_edges().substr(0, 4).to_upper()
	_slot_confirmed[slot_idx] = true
	_refresh_ui()

func _finalize_party_and_start() -> void:
	if _music:
		_music.stop()
	var gs := get_node_or_null("/root/GameState")
	if gs:
		gs.party = []
		for i in range(4):
			var cname: String = BASE_CLASSES[_slot_class_indices[i]]
			var nstr: String = _slot_names[i]
			gs.party.append(gs.make_party_member(nstr, cname))
		gs.gold = 400
		gs.party_created = true
		gs.spawn_tile = Vector2i(16, 21)
		gs.spawn_facing = "up"
	get_tree().change_scene_to_file.call_deferred("res://scenes/Coneria.tscn")

func get_party_create_state() -> Dictionary:
	var slots: Array = []
	for i in range(4):
		slots.append({
			"slot": i + 1,
			"class": BASE_CLASSES[_slot_class_indices[i]],
			"name": _slot_names[i],
			"confirmed": _slot_confirmed[i]
		})
	return {
		"step_mode": _step_mode,
		"active_slot": _active_slot,
		"slots": slots,
		"name_buffer": _name_buffer,
		"keyboard_key": _kb_key_at(_kb_row, _kb_col) if _step_mode == "name_entry" else "",
		"keyboard_cursor": {"row": _kb_row, "col": _kb_col}
	}
