extends Node2D
## SaveSelect — the Adventure Log. Lists every way to start playing:
##   • BEGIN A NEW QUEST, with a RAPID MODE on/off toggle and a MUTATORS submenu
##   • the logs King Lorik recorded (user://saves/*.json, newest first)
##   • the chapter presets bundled with the game (res://data/v1/save-states/level-*.json)
## The highlighted entry's hero, location, equipment and quest progress are shown in a
## card beside the list. Both save spellings (camelCase logs and snake_case presets) are
## read through GameState.normalize_save_keys, the same path the game uses to load them.

const VW := 512
const VH := 480
const USER_SAVES_DIR := "user://saves"
const PRESET_DIR := "res://data/v1/save-states"
const PRESET_PREFIX := "level-"   # skip stair-*.json transition fixtures — not real "saves"
const MUSIC_PATH := "res://assets/music/mp3/overture.mp3"

const LIST_X := 16
const LIST_W := 212
const CARD_X := 236
const CARD_W := 260
const TOP := 72

var _entries: Array = []   # rows for MenuKit.render_list; selectable rows carry "kind" and "data"
var _index := 0
var _scroll := 0
var _music: AudioStreamPlayer
var _list_panel: Panel
var _card_panel: Panel
var _title_label: Label
var _hint_label: Label

# New-quest options. They start from GameState so --rapid / --mutators and the
# previous game's choices carry over.
var _rapid := false
var _mutators: Array = []
var _in_mutators := false      # the MUTATORS submenu replaces the list while open
var _log_entries: Array = []
var _log_index := 0
var _log_scroll := 0


func _ready() -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs:
		_rapid = bool(gs.get("rapid_mode"))
		_mutators = (gs.get("mutators") as Array).duplicate()
	_entries = _build_entries()
	_index = MenuKit.step_index(_entries, -1, 1)
	_build_ui()
	_refresh()
	_start_music()


# ── Save discovery ───────────────────────────────────────────────────────────
func _build_entries() -> Array:
	var rows: Array = [
		{"text": "BEGIN A NEW QUEST", "kind": "new", "data": {}},
		{"text": "RAPID MODE", "value": "ON" if _rapid else "OFF", "kind": "toggle_rapid", "data": {}},
		{"text": "MUTATORS", "value": _mutator_count_text(), "kind": "mutators", "data": {}},
	]
	var logs := _scan_dir(USER_SAVES_DIR, "")
	logs.sort_custom(func(a, b): return int(a["mtime"]) > int(b["mtime"]))
	if not logs.is_empty():
		rows.append({"text": "ADVENTURE LOGS", "header": true})
		for e in logs:
			rows.append(e)
	var presets := _scan_dir(PRESET_DIR, PRESET_PREFIX)
	presets.sort_custom(func(a, b): return String(a["file"]) < String(b["file"]))
	if not presets.is_empty():
		rows.append({"text": "CHAPTER PRESETS", "header": true})
		for e in presets:
			rows.append(e)
	return rows


func _scan_dir(dir_path: String, prefix_filter: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".json") and (prefix_filter == "" or fname.begins_with(prefix_filter)):
			var full := dir_path.path_join(fname)
			var f := FileAccess.open(full, FileAccess.READ)
			if f:
				var parsed: Variant = JSON.parse_string(f.get_as_text())
				if parsed is Dictionary:
					var data: Dictionary = GameState.normalize_save_keys(parsed)
					var is_log := dir_path == USER_SAVES_DIR
					out.append({
						"text": _entry_title(data, fname, is_log),
						"value": "Lv %d" % int(data.get("heroLevel", 1)),
						"kind": "log" if is_log else "preset",
						"file": fname,
						"path": full,
						"mtime": FileAccess.get_modified_time(full),
						"data": data,
					})
		fname = dir.get_next()
	dir.list_dir_end()
	return out


func _entry_title(data: Dictionary, fname: String, is_log: bool) -> String:
	if is_log:
		return str(data.get("heroName", "ERDRICK")).to_upper()
	# Presets are named "Level 10 - Rimuldar": the level is already in the value column.
	var nm := str(data.get("name", fname.get_basename()))
	var dash := nm.find(" - ")
	return nm.substr(dash + 3) if dash >= 0 else nm


# ── UI ────────────────────────────────────────────────────────────────────────
func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.1)
	bg.size = Vector2(VW, VH)
	add_child(bg)

	var game := MenuKit.label("QUEST: WARRIOR DRAGON", 12, MenuKit.DESC)
	game.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game.size = Vector2(VW, 18)
	game.position = Vector2(0, 14)
	add_child(game)

	_title_label = MenuKit.label("ADVENTURE LOG", 20, MenuKit.TITLE)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.size = Vector2(VW, 28)
	_title_label.position = Vector2(0, 32)
	add_child(_title_label)

	_list_panel = Panel.new()
	MenuKit.skin(_list_panel)
	_list_panel.position = Vector2(LIST_X, TOP)
	add_child(_list_panel)

	_card_panel = Panel.new()
	MenuKit.skin(_card_panel)
	_card_panel.position = Vector2(CARD_X, TOP)
	add_child(_card_panel)

	_hint_label = MenuKit.label("", 12, MenuKit.DESC)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.size = Vector2(VW, 20)
	_hint_label.position = Vector2(0, VH - 30)
	add_child(_hint_label)


func _refresh() -> void:
	_scroll = MenuKit.render_list(_list_panel, {"rows": _entries, "index": _index, "width": LIST_W,
		"max_rows": 18, "scroll": _scroll})
	_title_label.text = "MUTATORS" if _in_mutators else "ADVENTURE LOG"
	var kind := str(_current().get("kind", ""))
	if _in_mutators:
		_hint_label.text = "▲▼ CHOOSE   ◀▶/ENTER TOGGLE   ESC DONE"
	elif kind == "toggle_rapid":
		_hint_label.text = "▲▼ CHOOSE     ◀▶/ENTER ON/OFF"
	elif kind == "mutators":
		_hint_label.text = "▲▼ CHOOSE     ENTER PICK MUTATORS"
	else:
		_hint_label.text = "▲▼ CHOOSE     ENTER BEGIN"
	_refresh_card()


func _current() -> Dictionary:
	return _entries[_index] if _index >= 0 and _index < _entries.size() else {}


# ── New-quest options ────────────────────────────────────────────────────────
func _mutator_defs() -> Array:
	var gs := get_node_or_null("/root/GameState")
	return gs.call("mutator_defs") if gs else []


func _mutator_count_text() -> String:
	return "NONE" if _mutators.is_empty() else "%d ON" % _mutators.size()


func _mutator_names() -> String:
	var names: Array = []
	for d in _mutator_defs():
		if _mutators.has(str(d.get("id", ""))):
			names.append(str(d.get("name", "")))
	return ", ".join(names)


func _build_mutator_entries() -> Array:
	var rows: Array = [{"text": "DONE", "kind": "mutators_done"}]
	var last_cat := ""
	var cats: Array = []
	for d in _mutator_defs():
		if not cats.has(str(d.get("category", ""))):
			cats.append(str(d.get("category", "")))
	var defs: Array = _mutator_defs().duplicate()
	# Group by category (first-seen order) so each heading appears once; stable within a group.
	var keyed: Array = []
	for i in defs.size():
		keyed.append([cats.find(str(defs[i].get("category", ""))), i, defs[i]])
	keyed.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	for k in keyed:
		var d: Dictionary = k[2]
		var cat := str(d.get("category", ""))
		if cat != last_cat:
			rows.append({"text": cat.to_upper(), "header": true})
			last_cat = cat
		var id := str(d.get("id", ""))
		rows.append({"text": str(d.get("name", id)).to_upper(), "value": "ON" if _mutators.has(id) else "OFF",
			"kind": "mutator", "id": id, "def": d})
	return rows


func _open_mutators() -> void:
	_log_entries = _entries
	_log_index = _index
	_log_scroll = _scroll
	_in_mutators = true
	_entries = _build_mutator_entries()
	_index = 0
	_scroll = 0
	_refresh()


func _close_mutators() -> void:
	_in_mutators = false
	_entries = _log_entries
	_index = _log_index
	_scroll = _log_scroll
	for row in _entries:
		if str(row.get("kind", "")) == "mutators":
			row["value"] = _mutator_count_text()
	_refresh()


func _toggle_mutator(id: String) -> void:
	if _mutators.has(id):
		_mutators.erase(id)
	else:
		for d in _mutator_defs():
			if str(d.get("id", "")) == id:
				for ex in d.get("excludes", []):
					_mutators.erase(ex)
		_mutators.append(id)
	for row in _entries:
		if str(row.get("kind", "")) == "mutator":
			row["value"] = "ON" if _mutators.has(str(row.get("id", ""))) else "OFF"
	_refresh()


func _toggle_rapid() -> void:
	_rapid = not _rapid
	for row in _entries:
		if str(row.get("kind", "")) == "toggle_rapid":
			row["value"] = "ON" if _rapid else "OFF"
	_refresh()


func _render_new_quest_card(kind: String) -> void:
	var rows: Array = []
	var footer := ""
	match kind:
		"toggle_rapid":
			rows = [["PACE", "Rapid" if _rapid else "Classic"], ["FIGHTS", "~10x fewer" if _rapid else "Classic"],
				["FOES", "Hit harder" if _rapid else "Classic"], ["GOLD", "More per fight" if _rapid else "Classic"],
				["BONUS", "Matched foes" if _rapid else "—"], ["GAMBLE", "x2 - x6 XP" if _rapid else "—"]]
			footer = ("Modern pacing: far fewer fights, but outgrown foes teach nothing, so the quest still has to be travelled."
				if _rapid else "The original pacing. Turn on for modern pacing with far less grinding.")
			MenuKit.render_table(_card_panel, "RAPID MODE: " + ("ON" if _rapid else "OFF"), rows, CARD_W, "")
		"mutators":
			for d in _mutator_defs():
				if _mutators.has(str(d.get("id", ""))):
					rows.append([str(d.get("glyph", "")), str(d.get("name", ""))])
			if rows.is_empty():
				rows = [["—", "None chosen"]]
			footer = "Optional rule changes from the Dragon Warrior Randomizer. Press ENTER to choose."
			MenuKit.render_table(_card_panel, "MUTATORS", rows.slice(0, 12), CARD_W, "")
		_:
			rows = [["HERO", "ERDRICK"], ["LEVEL", "1"], ["HP", "15 / 15"], ["GOLD", "0"], ["START", "Tantegel Castle"],
				["PACE", "Rapid" if _rapid else "Classic"], ["MUTATORS", _mutator_count_text()]]
			footer = _mutator_names() if not _mutators.is_empty() else "King Lorik awaits thee."
			MenuKit.render_table(_card_panel, "A NEW QUEST", rows, CARD_W, "")
	_add_card_footer(footer, 80.0)


func _render_mutator_card(e: Dictionary) -> void:
	if str(e.get("kind", "")) == "mutators_done":
		_render_new_quest_card("mutators")
		return
	var d: Dictionary = e.get("def", {})
	var id := str(d.get("id", ""))
	var on := _mutators.has(id)
	var rows: Array = [["STATUS", "ON" if on else "OFF"], ["TYPE", str(d.get("category", ""))],
		["ICON", str(d.get("glyph", ""))]]
	var excl: Array = []
	for ex in d.get("excludes", []):
		for dd in _mutator_defs():
			if str(dd.get("id", "")) == str(ex):
				excl.append(str(dd.get("name", ex)))
	if not excl.is_empty():
		rows.append(["NOT WITH", ", ".join(excl)])
	MenuKit.render_table(_card_panel, str(d.get("name", id)).to_upper(), rows, CARD_W, "")
	_add_card_footer(str(d.get("long", "")) + "\n\n" + str(d.get("source", "")), 150.0)


func _add_card_footer(footer: String, max_h: float = 44.0) -> void:
	if footer == "":
		return
	var inner := CARD_W - MenuKit.PAD * 2
	var y := _card_panel.size.y - MenuKit.PAD + 4
	var fh := minf(MenuKit.text_height(footer, inner, 11), max_h)
	var fl := MenuKit.wrapped(footer, 11, MenuKit.DIM, Vector2(inner, fh))
	fl.position = Vector2(MenuKit.PAD, y)
	_card_panel.add_child(fl)
	_card_panel.size.y = y + fh + MenuKit.PAD - 2


func _refresh_card() -> void:
	var e := _current()
	if _in_mutators:
		_render_mutator_card(e)
		return
	var kind := str(e.get("kind", ""))
	if kind in ["new", "toggle_rapid", "mutators"]:
		_render_new_quest_card(kind)
		return
	var d: Dictionary = e.get("data", {})
	var rows: Array = [
		["HERO", str(d.get("heroName", "ERDRICK")).to_upper()],
		["LEVEL", str(int(d.get("heroLevel", 1)))],
		["HP", "%d / %d" % [int(d.get("heroHp", 0)), int(d.get("heroHpMax", 0))]],
		["MP", "%d / %d" % [int(d.get("heroMp", 0)), int(d.get("heroMpMax", 0))]],
		["GOLD", str(int(d.get("gold", 0)))],
		["EXP", str(int(d.get("heroExp", 0)))],
		["WHERE", _place_name(str(d.get("scene", "ThroneRoom")))],
		["WEAPON", _gear_name(str(d.get("heroWeapon", "")))],
		["ARMOR", _gear_name(str(d.get("heroArmor", "")))],
		["SHIELD", _gear_name(str(d.get("heroShield", "")))],
		["SPELLS", str((d.get("heroSpells", []) as Array).size()) if d.get("heroSpells", []) is Array else "0"],
		["QUEST", _quest_progress(d)],
		["PACE", "Rapid" if bool(d.get("rapidMode", false)) else "Classic"],
		["MUTATORS", str((d.get("mutators") as Array).size()) if d.get("mutators") is Array and not (d.get("mutators") as Array).is_empty() else "None"],
	]
	var footer := ""
	if str(e.get("kind", "")) == "log":
		footer = "Recorded " + Time.get_datetime_string_from_unix_time(int(e.get("mtime", 0)), true)
	else:
		footer = str(d.get("description", ""))
	MenuKit.render_table(_card_panel, str(e.get("text", "")).to_upper(), rows, CARD_W, "")
	_add_card_footer(footer)


func _gear_name(id: String) -> String:
	if id == "":
		return "—"
	var gs := get_node_or_null("/root/GameState")
	if gs and gs.has_method("equipment_info"):
		var info: Dictionary = gs.equipment_info(id)
		if info.has("name"):
			return str(info["name"])
	return id.replace("_", " ").capitalize()


func _place_name(scene: String) -> String:
	match scene:
		"ThroneRoom": return "Tantegel Throne Room"
		"Castle1F": return "Tantegel Castle"
		"TantegelBasement": return "Tantegel Basement"
		"WorldMap": return "Alefgard"
		"CharlockThroneRoom": return "Charlock Throne"
	var out := ""
	for i in range(scene.length()):
		var ch := scene[i]
		if i > 0 and ch == ch.to_upper() and ch != ch.to_lower() and scene[i - 1] == scene[i - 1].to_lower():
			out += " "
		out += ch
	return out


func _quest_progress(d: Dictionary) -> String:
	if bool(d.get("dragonlordDefeated", false)):
		return "Dragonlord slain"
	if bool(d.get("bridgeBuilt", false)):
		return "Rainbow Bridge"
	if bool(d.get("golemDefeated", false)):
		return "Golem defeated"
	if bool(d.get("gwaelinReturned", false)):
		return "Gwaelin home"
	if bool(d.get("gwaelinRescued", false)):
		return "Gwaelin rescued"
	return "Just begun"


func _start_music() -> void:
	_music = AudioStreamPlayer.new()
	var bgm := load(MUSIC_PATH) as AudioStream
	if bgm:
		_music.stream = bgm
		if _music.stream is AudioStreamMP3:
			(_music.stream as AudioStreamMP3).loop = true
		_music.volume_db = -6.0
		add_child(_music)
		_music.play()


# ── Input ────────────────────────────────────────────────────────────────────
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("move_up") or event.is_action_pressed("ui_up"):
		_index = MenuKit.step_index(_entries, _index, -1)
		_refresh()
	elif event.is_action_pressed("move_down") or event.is_action_pressed("ui_down"):
		_index = MenuKit.step_index(_entries, _index, 1)
		_refresh()
	elif event.is_action_pressed("move_left") or event.is_action_pressed("ui_left") \
			or event.is_action_pressed("move_right") or event.is_action_pressed("ui_right"):
		var kind := str(_current().get("kind", ""))
		if kind == "toggle_rapid":
			_toggle_rapid()
		elif kind == "mutator":
			_toggle_mutator(str(_current().get("id", "")))
	elif event.is_action_pressed("ui_cancel") and _in_mutators:
		_close_mutators()
	elif event.is_action_pressed("ui_accept"):
		_confirm_selection()


## Menu snapshot for the GameControlServer /state endpoint (e2e tests).
func get_menu_state() -> Dictionary:
	var rows: Array = []
	for e in _entries:
		rows.append({"text": str(e.get("text", "")), "value": str(e.get("value", "")),
			"kind": str(e.get("kind", "")), "id": str(e.get("id", "")), "header": bool(e.get("header", false))})
	return {"in_mutators": _in_mutators, "index": _index, "rows": rows,
		"rapid": _rapid, "mutators": _mutators.duplicate()}


func _confirm_selection() -> void:
	if _index < 0 or _index >= _entries.size():
		return
	var entry: Dictionary = _entries[_index]
	if bool(entry.get("header", false)):
		return
	match str(entry.get("kind", "")):
		"toggle_rapid":
			_toggle_rapid()
			return
		"mutators":
			_open_mutators()
			return
		"mutators_done":
			_close_mutators()
			return
		"mutator":
			_toggle_mutator(str(entry.get("id", "")))
			return
	if _music:
		_music.stop()
	var gs := get_node_or_null("/root/GameState")
	var kind := str(entry.get("kind", ""))
	if kind == "new":
		if gs:
			gs.call("reset_to_new_game", _rapid, _mutators.duplicate())
		get_tree().change_scene_to_file.call_deferred("res://scenes/ThroneRoom.tscn")
		return
	var data: Dictionary = entry.get("data", {})
	if gs:
		gs.call("reset_to_new_game")
		gs.call("load_state_dict", data)
	var scene_name := str(data.get("scene", "ThroneRoom"))
	get_tree().change_scene_to_file.call_deferred("res://scenes/%s.tscn" % scene_name)
