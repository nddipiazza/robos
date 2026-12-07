extends CanvasLayer
## MutatorHUD — shows each active mutator (and Rapid Mode) as a small icon in the
## bottom-right corner of the game screen. Hovering an icon with the mouse opens a
## panel describing it. Also applies the two mutators that act on the whole screen:
## Noir Mode (a greyscale pass over everything below this layer) and No Music
## (looping AudioStreamPlayers, i.e. background music, are silenced; one-shot SFX play).

const VW := 512
const VH := 480
const ICON := 20
const GAP := 3
const MARGIN := 4
const PANEL_W := 236
const HIDDEN_SCENES := ["TitleScreen", "SaveSelect", "DebugLaunch", "Ending", "Credits"]
const MUSIC_SWEEP_S := 0.25
const SILENT_DB := -80.0

const CAT_COLORS := {
	"Rapid": Color(1.0, 0.55, 0.2),
	"Pace": Color(0.4, 0.85, 1.0),
	"Convenience": Color(0.5, 1.0, 0.55),
	"Challenge": Color(1.0, 0.4, 0.4),
	"Cosmetic": Color(0.85, 0.6, 1.0),
}

const NOIR_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(vec3(g), 1.0);
}
"""

var _icons_root: Control
var _panel: Panel
var _noir_layer: CanvasLayer
var _noir_rect: ColorRect
var _shown_ids: Array = []
var _hovered := ""
var _players: Array = []
var _sweep_t := 0.0
var _last_scene: Node = null


func _ready() -> void:
	layer = 86
	process_mode = Node.PROCESS_MODE_ALWAYS
	_noir_layer = CanvasLayer.new()
	_noir_layer.layer = 85
	add_child(_noir_layer)
	_noir_rect = ColorRect.new()
	_noir_rect.size = Vector2(VW, VH)
	_noir_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = NOIR_SHADER
	mat.shader = sh
	_noir_rect.material = mat
	_noir_rect.visible = false
	_noir_layer.add_child(_noir_rect)

	_icons_root = Control.new()
	_icons_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icons_root.size = Vector2(VW, VH)
	add_child(_icons_root)

	_panel = Panel.new()
	MenuKit.skin(_panel)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.visible = false
	add_child(_panel)

	get_tree().node_added.connect(_on_node_added)
	var bus := get_node_or_null("/root/EventBus")
	if bus and bus.has_signal("mutators_changed"):
		bus.mutators_changed.connect(func(_ids: Array) -> void: _rebuild())
	_rebuild()


func _gs() -> Node:
	return get_node_or_null("/root/GameState")


## Ids shown as icons, in display order ("rapid" first when Rapid Mode is on).
func active_ids() -> Array:
	var gs := _gs()
	if gs == null:
		return []
	var out: Array = []
	if bool(gs.get("rapid_mode")):
		out.append("rapid")
	for id in gs.get("mutators"):
		out.append(str(id))
	return out


func _def(id: String) -> Dictionary:
	if id == "rapid":
		return {"id": "rapid", "name": "Rapid Mode", "glyph": "R", "category": "Rapid",
			"long": "Modern pacing: far fewer fights to level, foes hit harder and drop more gold, matched foes give bonus XP and victories can gamble XP. Foes the hero has outgrown teach nothing, so the quest still has to be travelled.",
			"source": "Quest: Warrior Dragon — data/v1/rapid_mode.json"}
	var gs := _gs()
	return gs.call("mutator_def", id) if gs else {}


func _scene_hidden() -> bool:
	var sc := get_tree().current_scene
	return sc == null or HIDDEN_SCENES.has(str(sc.name))


func _process(delta: float) -> void:
	var sc := get_tree().current_scene
	if sc != _last_scene:
		_last_scene = sc
		_rebuild()
	var ids := active_ids()
	if ids != _shown_ids:
		_rebuild()
	_sweep_t += delta
	if _sweep_t >= MUSIC_SWEEP_S:
		_sweep_t = 0.0
		_sweep_music()


func _rebuild() -> void:
	_shown_ids = active_ids()
	for c in _icons_root.get_children():
		c.queue_free()
	var hidden := _scene_hidden()
	var gs := _gs()
	_noir_rect.visible = gs != null and bool(gs.call("has_mutator", "noir_mode")) and not hidden
	_icons_root.visible = not hidden
	if hidden or _shown_ids.is_empty():
		_hide_panel()
		return
	var per_row := int((VW - MARGIN * 2) / (ICON + GAP))
	for i in range(_shown_ids.size()):
		var id := str(_shown_ids[i])
		var col := i % per_row
		var row := int(i / per_row)
		var n_in_row := mini(per_row, _shown_ids.size() - row * per_row)
		var x := VW - MARGIN - (n_in_row - col) * (ICON + GAP) + GAP
		var y := VH - MARGIN - (row + 1) * (ICON + GAP) + GAP
		_icons_root.add_child(_make_icon(id, Vector2(x, y)))
	if _hovered != "" and not _shown_ids.has(_hovered):
		_hide_panel()


func _make_icon(id: String, pos: Vector2) -> Panel:
	var d := _def(id)
	var col: Color = CAT_COLORS.get(str(d.get("category", "")), MenuKit.DESC)
	var icon := Panel.new()
	icon.name = "Mutator_" + id
	icon.position = pos
	icon.size = Vector2(ICON, ICON)
	icon.mouse_filter = Control.MOUSE_FILTER_STOP
	icon.tooltip_text = ""
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.15, 0.88)
	sb.border_color = col
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	icon.add_theme_stylebox_override("panel", sb)
	var glyph := str(d.get("glyph", "?"))
	var lbl := MenuKit.label(glyph, 9 if glyph.length() > 2 else 10, col)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size = Vector2(ICON, ICON)
	icon.add_child(lbl)
	icon.mouse_entered.connect(show_panel.bind(id))
	icon.mouse_exited.connect(func() -> void:
		if _hovered == id:
			_hide_panel())
	return icon


## Opens the description panel for `id` above the icon row (also used by tests).
func show_panel(id: String) -> void:
	var d := _def(id)
	if d.is_empty():
		return
	_hovered = id
	for c in _panel.get_children():
		c.queue_free()
	var col: Color = CAT_COLORS.get(str(d.get("category", "")), MenuKit.DESC)
	var inner := PANEL_W - MenuKit.PAD * 2
	var y := float(MenuKit.PAD) - 2.0
	var name_lbl := MenuKit.label(str(d.get("name", id)).to_upper(), 13, MenuKit.TITLE)
	name_lbl.position = Vector2(MenuKit.PAD, y)
	_panel.add_child(name_lbl)
	var cat := MenuKit.label(str(d.get("category", "")).to_upper(), 10, col)
	cat.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cat.size = Vector2(inner, 16)
	cat.position = Vector2(MenuKit.PAD, y + 2)
	_panel.add_child(cat)
	y += 20.0
	var sep := ColorRect.new()
	sep.color = Color(col, 0.6)
	sep.size = Vector2(inner, 1)
	sep.position = Vector2(MenuKit.PAD, y)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(sep)
	y += 6.0
	var body := str(d.get("long", d.get("short", "")))
	var bh := MenuKit.text_height(body, inner, 11)
	var bl := MenuKit.wrapped(body, 11, MenuKit.TEXT, Vector2(inner, bh))
	bl.position = Vector2(MenuKit.PAD, y)
	_panel.add_child(bl)
	y += bh + 6.0
	var src := str(d.get("source", ""))
	if src != "":
		var sh := MenuKit.text_height(src, inner, 10)
		var sl := MenuKit.wrapped(src, 10, MenuKit.DIM, Vector2(inner, sh))
		sl.position = Vector2(MenuKit.PAD, y)
		_panel.add_child(sl)
		y += sh
	_panel.size = Vector2(PANEL_W, y + MenuKit.PAD - 2)
	var rows := int(ceil(float(_shown_ids.size()) / float(int((VW - MARGIN * 2) / (ICON + GAP)))))
	_panel.position = Vector2(VW - MARGIN - PANEL_W, VH - MARGIN - rows * (ICON + GAP) - _panel.size.y - 2)
	_panel.visible = true


func _hide_panel() -> void:
	_hovered = ""
	if _panel:
		_panel.visible = false


func hovered_id() -> String:
	return _hovered if _panel and _panel.visible else ""


# ── No Music ─────────────────────────────────────────────────────────────────
func _on_node_added(n: Node) -> void:
	if n is AudioStreamPlayer or n is AudioStreamPlayer2D:
		_players.append(weakref(n))


static func _is_music(stream: AudioStream) -> bool:
	if stream == null:
		return false
	if stream is AudioStreamWAV:
		return (stream as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED
	if "loop" in stream:
		return bool(stream.get("loop"))
	return false


func _sweep_music() -> void:
	var gs := _gs()
	var mute := gs != null and bool(gs.call("has_mutator", "disable_music"))
	var alive: Array = []
	for ref in _players:
		var p: Node = ref.get_ref()
		if p == null:
			continue
		alive.append(ref)
		var music := _is_music(p.get("stream"))
		if mute and music:
			if not p.has_meta("mutator_db"):
				p.set_meta("mutator_db", p.get("volume_db"))
			p.set("volume_db", SILENT_DB)
		elif p.has_meta("mutator_db"):
			p.set("volume_db", p.get_meta("mutator_db"))
			p.remove_meta("mutator_db")
	_players = alive


## Snapshot for GameControlServer /state.
func get_state() -> Dictionary:
	var rects: Dictionary = {}
	if _icons_root:
		for c in _icons_root.get_children():
			if c is Control and str(c.name).begins_with("Mutator_"):
				var r := (c as Control).get_rect()
				rects[str(c.name).substr(8)] = [r.position.x, r.position.y, r.size.x, r.size.y]
	return {"icons": _shown_ids.duplicate(), "visible": _icons_root.visible if _icons_root else false,
		"hovered": hovered_id(), "noir": _noir_rect.visible if _noir_rect else false, "icon_rects": rects}
