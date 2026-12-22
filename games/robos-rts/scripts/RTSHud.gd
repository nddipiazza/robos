extends Node2D

# RTSHud.gd — screen-space HUD, laid out like a conventional RTS:
#   top-right   frame rate, resources for the viewed player, and the game clock
#   bottom-left minimap with the camera frustum and under-attack pings
#   bottom-mid  selection panel: portrait + stats for one unit, an icon grid for a squad,
#               production queue for structures
#   bottom-right 5x3 command card with hotkeys, costs and tooltips
# Nothing here is decorative filler: every element reads live sim state.

var main: Node2D
var font: Font
var draw_ms: float = 0.0
var minimap_draw_ms: float = 0.0
var _minimap_viewport: SubViewport
var _terrain_grid_minimap: ImageTexture
var _minimap_hover := Vector2.INF
var _minimap_warning: Dictionary = {}
var _minimap_warning_distance := INF
var _supply_region := Rect2()
var _speed_region := Rect2()
var _resource_regions: Dictionary = {}
var _fps_region := Rect2()
var _selection_cell_tags: Array = []
var _selection_cell_types: Dictionary = {}
var _selection_cells: Array = []
var technology_bounds := Rect2(12.0, 64.0, 760.0, 725.0)

const LadderRules = preload("res://scripts/engine/RTSLadderRules.gd")
const CoopCommanders = preload("res://scripts/engine/RTSCoopCommanders.gd")
const CampaignHud = preload("res://scripts/RTSCampaignHud.gd")
const ConsoleTheme = preload("res://scripts/campaign/RTSConsoleTheme.gd")

class MinimapTerrain extends Node2D:
	var hud: Node2D
	func _draw() -> void:
		hud._draw_minimap_terrain(self)

func _ready() -> void:
	SimEngine.scenario_loaded.connect(_invalidate_minimap)
	SimEngine.terrain_changed.connect(_invalidate_minimap)
	SimEngine.resource_depleted.connect(func(_owner, type):
		if type == "crystal_field":
			_invalidate_minimap())

func _invalidate_minimap(_scenario_name: String = "") -> void:
	_terrain_grid_minimap = null
	if _minimap_viewport:
		remove_child(_minimap_viewport)
		_minimap_viewport.queue_free()
		_minimap_viewport = null

func _minimap_texture() -> Texture2D:
	if not _minimap_viewport:
		_minimap_viewport = SubViewport.new()
		_minimap_viewport.size = Vector2i(main.MINIMAP.size)
		_minimap_viewport.disable_3d = true
		_minimap_viewport.transparent_bg = true
		_minimap_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(_minimap_viewport)
		var terrain = MinimapTerrain.new()
		terrain.hud = self
		terrain.position = -main.MINIMAP.position
		_minimap_viewport.add_child(terrain)
	return _minimap_viewport.get_texture()

const C_TOP := Color("#1b2029")
const C_BOT := Color("#0e1217")
const C_EDGE := Color("#3a4350")
const C_EDGE_HI := Color("#5b687b")
const C_TEXT := Color("#e9eef4")
const C_MUTED := Color("#95a2b3")
const C_GOLD := Color("#e6b83e")
const C_CRYSTAL := Color("#35d3c0")
const C_AETHER := Color("#2eff3c")
const C_RED := Color("#f0645a")
const FPS_TARGET := 60.0
const FPS_HEALTHY := 55
const FPS_LOW := 30
const COOP_MUTATOR_ICON_SIZE := 48.0
const COOP_MUTATOR_ICON_GAP := 8.0
const COOP_MUTATOR_INTRO_SECONDS := 15.0
const COOP_MUTATOR_FADE_SECONDS := 0.10
const COOP_MUTATOR_COLLAPSE_SECONDS := 0.35
const COOP_MUTATOR_CARD_WIDTH := 388.0
const COOP_MUTATOR_CARD_PADDING := 14.0
const COOP_MUTATOR_DETAIL_TOP := 36.0
const COOP_MUTATOR_DETAIL_SIZE := 18
const COOP_MUTATOR_TEXT_WIDTH := COOP_MUTATOR_CARD_WIDTH - COOP_MUTATOR_ICON_SIZE - 2.0 * COOP_MUTATOR_CARD_PADDING
const COOP_MUTATOR_ACCENT := Color("#ffbe73")

func _draw() -> void:
	var started = Time.get_ticks_usec()
	if main == null:
		return
	font = ThemeDB.fallback_font
	_draw_resource_bar()
	_draw_faction_label()
	_draw_banner()
	_draw_messages()
	_draw_battle_strip()
	_draw_group_tabs()
	_speed_region = Rect2()
	_draw_bottom_panel()
	if main.technology_open:
		_draw_technology_panel()
	var mutator_badges := coop_mutator_badges()
	_draw_coop_mutator_badges(mutator_badges)
	_draw_tooltip(mutator_badges)
	_draw_caption()
	_draw_match_status()
	var topbar_shown: bool = CoopCommanders.is_active(SimEngine) and not main.coop_topbar_buttons().is_empty()
	if CoopCommanders.is_active(SimEngine):
		_draw_coop_topbar()
		_draw_coop_hero_card()
	if SimEngine.replay_playing and main.replay_log_open:
		_draw_replay_action_log()
	var cam_banner_shown: bool = (SimEngine.replay_playing or RTSCoop.watching_ai) and int(main.replay_follow_player) in [1, 2]
	if cam_banner_shown:
		_draw_player_camera_banner(topbar_shown)
	var prompt_y: float = 104.0 if topbar_shown else 76.0
	if main.pending_ability == "ping":
		_text(Vector2(740, prompt_y), "Place a map ping   ·   Esc to cancel", 20, Color("#b093ff"))
	elif main.pending_ability == "fill_gas":
		_text(Vector2(740, prompt_y), "Select a friendly extractor   ·   Esc to cancel", 20, C_AETHER)
	elif main.pending_ability == "energy_recharge":
		_text(Vector2(740, prompt_y), "Select a friendly Concord energy user   ·   Esc to cancel", 20, C_AETHER)
	elif main.pending_ability in CoopCommanders.CALLDOWN_COMMANDS:
		_draw_coop_calldown_target(prompt_y)
	elif RTSData.get_ability_def(main.pending_ability).has("transit_unit"):
		_draw_transit_target()
	var status_y: float = (138.0 if topbar_shown else 124.0) if cam_banner_shown else (106.0 if topbar_shown else 82.0)
	if main.banner_ttl > 0.0:
		status_y = maxf(status_y, 190.0 if topbar_shown else 160.0)
	if RTSReplay.rewinding:
		_text(Vector2(770, status_y), "« REWINDING   ·   Press R or Play to resume", 20, Color("#ff7e6b"))
	elif SimEngine.paused and not RTSReplay.is_seeking() and SimEngine.match_state.get("status") != "finished" and not main.match_menu.panel.visible:
		_text(Vector2(812, status_y), "PAUSED   ·   Pause / F12 to resume", 20, C_GOLD)
	var tracked: Dictionary = SimEngine.units.get(main._tracked_tag, {})
	if not tracked.is_empty():
		_text(Vector2(32, 78), "Tracking %s · Ctrl+F" % tracked.name, 17, C_MUTED)
	if main.show_help:
		_draw_help()
	draw_ms = (Time.get_ticks_usec() - started) / 1000.0

func _draw_transit_target() -> void:
	var screen: Vector2 = main.hover_pos()
	var point: Vector2 = main.screen_to_world(screen)
	var unit_type: String = RTSData.get_ability_def(main.pending_ability).transit_unit
	var valid := SimEngine._fast_deployment_site_valid(main.local_player, point, unit_type)
	var duration := SimEngine.transit_field_time(main.local_player, point) if valid else 0.0
	var tint := Color("#d2baff") if duration > 0.0 else C_RED
	var label := "Field deployment · %.2fs" % duration if duration > 0.0 else "Choose visible ground in a friendly power field"
	_text(Vector2(740, 76), label + "   ·   Esc to cancel", 20, tint)
	draw_arc(screen, 15.0, 0.0, TAU, 24, tint, 2.0, true)

# ---------------------------------------------------------------------------
# Drawing helpers
# ---------------------------------------------------------------------------
func _text(pos: Vector2, s: String, size: int, col: Color = C_TEXT, align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	draw_string(font, pos + Vector2(1, 1), s, align, width, size, Color(0, 0, 0, 0.7))
	draw_string(font, pos, s, align, width, size, col)

func _draw_match_status() -> void:
	var state: Dictionary = SimEngine.match_state
	if state.is_empty():
		return
	if SimEngine.is_coop():
		_draw_coop_objective(state)
		if state.status == "finished":
			_frame(Rect2(650, 345, 620, 180))
			var result := "VICTORY" if SimEngine.player_won(main.local_player) else ("DRAW" if int(state.winner) == 0 else "DEFEAT")
			_text(Vector2(650, 410), result, 42, C_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 620)
			var reasons := {
				"surrender": "Surrender", "temple_activated": "The lantern is lit",
				"temple_destroyed": "The temple fell", "partner_disconnected": "Co-op connection ended",
				"all_players_disconnected": "Both commanders disconnected",
				"partner_structures_destroyed": "Your partner lost all structures",
				"all_structures_destroyed": "All structures were destroyed",
			}
			var reason_label: String = str(reasons.get(state.reason, "The lantern is lit"))
			if str(state.reason) in ["partner_structures_destroyed", "all_structures_destroyed"]:
				var elim := int(state.get("eliminated_seat", 0))
				if RTSCoop.watching_ai and elim in [1, 2]:
					reason_label = "Commander %d lost all structures" % elim
				elif elim in [1, 2]:
					reason_label = "Your partner lost all structures" if elim != main.local_player else "All of your structures were destroyed"
			_text(Vector2(650, 455), reason_label, 20, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 620)
			_text(Vector2(650, 494), "F8 — Match menu & scorecard", 19, C_MUTED, HORIZONTAL_ALIGNMENT_CENTER, 620)
		return
	var draw_countdown := SimEngine.stalemate_seconds_remaining()
	if draw_countdown > 0:
		_text(Vector2(32, 82), "Stalemate draw in %s" % _fmt_time(draw_countdown), 18, C_GOLD)
	if main.observer_player >= 0:
		var perspective: String = ["All units", "Your vision", "AI vision"][main.observer_player]
		if RTSNetwork.watching_ai and main.observer_player > 0:
			perspective = "Commander %d camera" % main.observer_player
		_text(Vector2(32, 55), "Observer  ·  %s  ·  O switches view" % perspective, 17, C_GOLD)
		return
	if state.status == "finished":
		var outcome := "Victory" if state.winner == main.local_player else ("Draw" if state.winner == 0 else "Defeat")
		_text(Vector2(32, 55), "%s  ·  F8 Match menu" % outcome, 17, C_GOLD)
		return
	if state.mode == "online_1v1":
		_text(Vector2(32, 55), "Online 1v1  ·  F8 Match menu", 17, C_MUTED)
		return
	_text(Vector2(32, 55), "1 vs AI · %s · %s · %.0f×   |   F8 Match menu" % [str(state.get("difficulty", "normal")).capitalize(), str(state.get("strategy", "balanced")).capitalize(), SimEngine.sim_speed], 17, C_MUTED)

func _draw_coop_objective(state: Dictionary) -> void:
	var base_label: String = str(state.get("difficulty_label", str(state.get("difficulty", "medium")).capitalize()))
	var difficulty_label: String = "Brutal+ %d" % state.intensity if int(state.intensity) > 0 else base_label
	var ai_tag := " · AI partner" if not state.get("ai_seats", []).is_empty() else ""
	var watching_coop_ai: bool = RTSCoop.watching_ai or int(main.observer_player) >= 0
	if SimEngine.replay_playing:
		var r_view_lbl: String = ["All vision", "P1 vision", "P2 vision"][clampi(int(main.observer_player), 0, 2)]
		var r_cam_lbl: String = ["Free Cam", "P1 Cam", "P2 Cam"][clampi(int(main.replay_follow_player), 0, 2)]
		ai_tag = " · REPLAY EDITOR (%s · %s · C cam · R rew · [ ] ±30s)" % [r_cam_lbl, r_view_lbl]
	elif watching_coop_ai:
		var view_lbl: String = ["All vision", "AI 1 vision", "AI 2 vision"][clampi(int(main.observer_player), 0, 2)]
		var w_cam_lbl: String = ["Free Cam", "P1 Cam", "P2 Cam"][clampi(int(main.replay_follow_player), 0, 2)]
		ai_tag = " · Watch AI (%s · %s · C cam · O view · +/- speed)" % [w_cam_lbl, view_lbl]
	var arch_tag := (" · " + str(state.get("enemy_archetype", ""))) if not str(state.get("enemy_archetype", "")).is_empty() else ""
	var sub_line := "Co-op · %s (%s)%s%s  |  F8 Menu" % [difficulty_label, main.format_speed_label(SimEngine.sim_speed), ai_tag, arch_tag]
	var max_sub_w: float = 616.0 if (CoopCommanders.is_active(SimEngine) and not main.coop_topbar_buttons().is_empty()) else 1200.0
	_text(Vector2(26, 55), _elided_text(sub_line, max_sub_w, 15), 15, C_GOLD if (watching_coop_ai or SimEngine.replay_playing) else C_MUTED)
	var active_bosses := int(state.get("active_bosses", 0))
	var bonus_total: int = int(state.get("bonus_total", 0))
	var has_bonus: bool = bonus_total > 0
	var remaining := _fmt_time(maxf(0, ceilf(float(state.hold_until) - SimEngine.sim_time)))
	_text(Vector2(40, 94), "Lantern Temple", 20, C_GOLD)
	_text_r(624, 94, "%s to activation  ·  F3 focus" % remaining, 16, C_TEXT)
	var hp: float = float(state.temple_hp)
	var ratio := clampf(hp / maxf(1.0, float(state.temple_max_hp)), 0.0, 1.0)
	_bar(Rect2(40, 106, 584, 20), ratio, C_GOLD if ratio > 0.35 else C_RED, "%d / %d" % [ceili(hp), int(state.temple_max_hp)])
	var next: String = "Final holdout until 26:00"
	if int(state.next_wave_at) > 0:
		next = "%s in %s" % [str(state.next_wave_lanes), _fmt_time(maxf(0, ceilf(float(state.next_wave_at) - SimEngine.sim_time)))]
	_text(Vector2(40, 154), next, 15, C_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 584)
	var row_y := 178
	if active_bosses > 0:
		var warning := "active. Move clear of marked blasts." if state.get("borer_storm_blasts", false) else "bombarding the Lantern Temple!"
		_text(Vector2(40, row_y), "ALERT  ·  %d Vault Borer%s %s" % [active_bosses, "s" if active_bosses > 1 else "", warning], 15, C_RED)
		row_y += 24
	if has_bonus:
		var bonus_done: int = int(state.get("bonus_destroyed", 0))
		var rev_count: int = (state.get("revealed_monoliths", []) as Array).size()
		var rev_hint := "" if rev_count >= bonus_total else "  (%d/%d located)" % [rev_count, bonus_total]
		_text(Vector2(40, row_y), "Bonus  ·  Rift Monoliths %d/%d%s" % [bonus_done, bonus_total, rev_hint], 15, C_GOLD if bonus_done >= bonus_total else C_MUTED)

func _text_r(right: float, y: float, s: String, size: int, col: Color = C_TEXT) -> void:
	_text(Vector2(right - _text_w(s, size), y), s, size, col)

func _text_w(s: String, size: int) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

func _elided_text(value: String, width: float, size: int) -> String:
	if _text_w(value, size) <= width:
		return value
	var shortened := value
	while not shortened.is_empty() and _text_w(shortened + "…", size) > width:
		shortened = shortened.left(shortened.length() - 1)
	return shortened.strip_edges() + "…" if width >= _text_w("…", size) else ""

func _selection_text(value: String, x: float, y: float, width: float, bottom: float,
		size: int, color: Color, max_lines: int = 1) -> float:
	# y is the top of a flowing text block, rather than an independent baseline.
	# Everything, including the final ellipsis, is measured with the draw font.
	var line_height := ceilf(font.get_height(size)) + 2.0
	var capacity := mini(max_lines, floori((bottom - y) / line_height))
	if capacity <= 0 or value.is_empty() or width <= 0:
		return y
	var words := value.replace("\n", " ").split(" ", false)
	var lines: Array[String] = []
	var line := ""
	for word in words:
		var candidate := word if line.is_empty() else line + " " + word
		if not line.is_empty() and _text_w(candidate, size) > width and lines.size() < capacity - 1:
			lines.append(_elided_text(line, width, size))
			line = word
		else:
			line = candidate
	lines.append(_elided_text(line, width, size))
	for index in lines.size():
		_text(Vector2(x, y + font.get_ascent(size) + index * line_height), lines[index], size, color)
	return y + lines.size() * line_height

func _vgrad(r: Rect2, top: Color, bot: Color) -> void:
	draw_polygon(
		PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([top, top, bot, bot])
	)

func _frame(r: Rect2, fill_alpha: float = 0.9) -> void:
	_vgrad(r, Color(C_TOP.r, C_TOP.g, C_TOP.b, fill_alpha), Color(C_BOT.r, C_BOT.g, C_BOT.b, fill_alpha))
	draw_rect(r, C_EDGE, false, 1.0)
	draw_line(r.position + Vector2(1, 1), Vector2(r.end.x - 1, r.position.y + 1), Color(1, 1, 1, 0.07), 1.0)

func _bar(r: Rect2, frac: float, col: Color, label: String = "") -> void:
	draw_rect(r, Color(0.05, 0.06, 0.08, 0.95))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(frac, 0.0, 1.0), r.size.y)), col)
	draw_line(r.position, Vector2(r.end.x, r.position.y), Color(1, 1, 1, 0.18), 1.0)
	draw_rect(r, Color(0, 0, 0, 0.9), false, 1.0)
	if label != "":
		_text(Vector2(r.position.x, r.position.y + r.size.y - 3.0), label, int(r.size.y - 3.0), C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

func _icon_for(type_id: String) -> Texture2D:
	if main.icons == null:
		return null
	return main.icons.get_icon(type_id)

func _unit_portrait(unit: Dictionary) -> Texture2D:
	var portrait := _icon_for(str(unit.get("hero_profile", unit.unit_type)))
	return portrait if portrait != null else _icon_for(unit.unit_type)

func _player_color() -> Color:
	return RTSData.get_player_color(main.local_player)

func _fmt_time(sec: float) -> String:
	var s := int(sec)
	return "%d:%02d" % [s / 60, s % 60]

# ---------------------------------------------------------------------------
# Resource glyphs
# ---------------------------------------------------------------------------
func _gem(c: Vector2, s: float) -> void:
	var pts := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.8, -s * 0.3), c + Vector2(s * 0.62, s * 0.7), c + Vector2(0, s), c + Vector2(-s * 0.62, s * 0.7), c + Vector2(-s * 0.8, -s * 0.3)])
	draw_colored_polygon(pts, C_CRYSTAL)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.8, -s * 0.3), c + Vector2(0, s * 0.05), c + Vector2(-s * 0.8, -s * 0.3)]), Color("#8af2e6"))
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, s * 0.05), c + Vector2(s * 0.8, -s * 0.3), c + Vector2(s * 0.62, s * 0.7), c + Vector2(0, s)]), Color("#1ba698"))
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[4], pts[5], pts[0]]), Color(0, 0, 0, 0.55), 1.0)

func _drop(c: Vector2, s: float) -> void:
	draw_circle(c + Vector2(0, s * 0.08), s * 1.38, Color(0.14, 1.0, 0.22, 0.16))
	draw_circle(c + Vector2(0, s * 0.08), s * 0.98, Color(0.18, 1.0, 0.24, 0.24))
	var pts := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.62, s * 0.15), c + Vector2(s * 0.5, s * 0.62), c + Vector2(0, s), c + Vector2(-s * 0.5, s * 0.62), c + Vector2(-s * 0.62, s * 0.15)])
	draw_colored_polygon(pts, C_AETHER)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.2, -s * 0.2), c + Vector2(0, -s * 0.7), c + Vector2(-s * 0.05, s * 0.2)]), Color("#c8ff78"))
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[4], pts[5], pts[0]]), Color(0, 0, 0, 0.5), 1.0)

func _person(c: Vector2, s: float, col: Color) -> void:
	draw_circle(c + Vector2(0, -s * 0.55), s * 0.38, col)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.7, s * 0.9), c + Vector2(-s * 0.5, -s * 0.05), c + Vector2(s * 0.5, -s * 0.05), c + Vector2(s * 0.7, s * 0.9)]), col)

# ---------------------------------------------------------------------------
# Top-right resources, faction label, banner, messages
# ---------------------------------------------------------------------------
func _draw_resource_bar() -> void:
	_supply_region = Rect2()
	_resource_regions.clear()
	_fps_region = Rect2()
	var fps := roundi(Engine.get_frames_per_second())
	var perspective: int = main.viewing_player() if (RTSNetwork.watching_ai or RTSCoop.watching_ai) else main.local_player
	if perspective == 0:
		if RTSCoop.watching_ai:
			var strip0 := Rect2(1010.0, 0.0, 910.0, 46.0)
			draw_polygon(
				PackedVector2Array([strip0.position, Vector2(strip0.end.x, 0), strip0.end, Vector2(strip0.position.x, strip0.end.y)]),
				PackedColorArray([Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.72), Color(0, 0, 0, 0.72), Color(0, 0, 0, 0.0)])
			)
			var p1: Dictionary = SimEngine.players.get(1, {})
			var p2: Dictionary = SimEngine.players.get(2, {})
			var summary := "AI 1: %dC  %dA  %d/%d   ·   AI 2: %dC  %dA  %d/%d   ·   %s" % [
				int(p1.get("crystal", 0)), int(p1.get("aether", 0)), ceili(float(p1.get("supply_used", 0))), int(p1.get("supply_cap", 0)),
				int(p2.get("crystal", 0)), int(p2.get("aether", 0)), ceili(float(p2.get("supply_used", 0))), int(p2.get("supply_cap", 0)),
				_fmt_time(SimEngine.sim_time),
			]
			_text_r(1896.0, 30.0, summary, 17, C_TEXT)
			_draw_fps_health(1878.0 - _text_w(summary, 17), fps)
			return
		var observer_clock := _fmt_time(SimEngine.sim_time)
		_text_r(1896.0, 31.0, observer_clock, 20, C_MUTED)
		_draw_fps_health(1878.0 - _text_w(observer_clock, 20), fps)
		return
	var p: Dictionary = SimEngine.players.get(perspective, {})
	if p.is_empty():
		return
	var strip := Rect2(1180.0, 0.0, 740.0, 46.0)
	draw_polygon(
		PackedVector2Array([strip.position, Vector2(strip.end.x, 0), strip.end, Vector2(strip.position.x, strip.end.y)]),
		PackedColorArray([Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.72), Color(0, 0, 0, 0.72), Color(0, 0, 0, 0.0)])
	)
	var x := 1896.0
	var y := 31.0
	var clock := _fmt_time(SimEngine.sim_time)
	_text(Vector2(x - _text_w(clock, 20), y), clock, 20, C_MUTED)
	x -= _text_w(clock, 20) + 40.0

	var supply_used := ceili(float(p.get("supply_used", 0)))
	var supply_cap := int(p.get("supply_cap", 0))
	var sup_txt := "%d/%d" % [supply_used, supply_cap]
	var blocked := supply_cap > 0 and supply_used >= supply_cap
	var sup_col := C_RED if blocked else C_TEXT
	_supply_region = Rect2(x - _text_w(sup_txt, 24) - 43, 3, _text_w(sup_txt, 24) + 55, 39)
	_text(Vector2(x - _text_w(sup_txt, 24), y), sup_txt, 24, sup_col)
	x -= _text_w(sup_txt, 24) + 24.0
	_person(Vector2(x, y - 8.0), 11.0, sup_col)
	x -= 50.0

	var aether_txt := str(int(p.get("aether", 0)))
	_resource_regions["aether"] = Rect2(x - _text_w(aether_txt, 24) - 42, 3, _text_w(aether_txt, 24) + 48, 39)
	_text(Vector2(x - _text_w(aether_txt, 24), y), aether_txt, 24)
	x -= _text_w(aether_txt, 24) + 24.0
	_drop(Vector2(x, y - 9.0), 13.0)
	x -= 52.0

	var crystal_txt := str(int(p.get("crystal", 0)))
	_resource_regions["crystal"] = Rect2(x - _text_w(crystal_txt, 24) - 42, 3, _text_w(crystal_txt, 24) + 48, 39)
	_text(Vector2(x - _text_w(crystal_txt, 24), y), crystal_txt, 24)
	x -= _text_w(crystal_txt, 24) + 24.0
	_gem(Vector2(x, y - 9.0), 13.0)
	_draw_fps_health(x - 30.0, fps)

func _draw_fps_health(right: float, fps: int) -> void:
	const WIDTH := 92.0
	_fps_region = Rect2(right - WIDTH, 4.0, WIDTH, 38.0)
	var color := Color("#4ade80") if fps >= FPS_HEALTHY else (C_GOLD if fps >= FPS_LOW else C_RED)
	_text(_fps_region.position + Vector2(0, 21), "FPS", 14, C_MUTED)
	_text_r(right, _fps_region.position.y + 21.0, str(fps), 19, color)
	_bar(Rect2(_fps_region.position + Vector2(0, 28), Vector2(WIDTH, 6)), fps / FPS_TARGET, color)

func _draw_faction_label() -> void:
	if RTSNetwork.watching_ai or RTSCoop.watching_ai:
		var start := 16.0
		for player in [1, 2]:
			var p_info: Dictionary = SimEngine.players.get(player, {})
			if p_info.is_empty():
				continue
			var fac_title := RTSData.get_faction_name(str(p_info.get("faction", "humans")))
			var title := ("AI Commander %d (%s)" % [player, fac_title]) if RTSCoop.watching_ai else fac_title
			if CoopCommanders.is_active(SimEngine):
				var cid_w: String = CoopCommanders.seat_commander_id(SimEngine, player)
				var cdef_w: Dictionary = CoopCommanders.get_commander_def(cid_w)
				var pr_w: int = CoopCommanders.seat_prestige(SimEngine, player)
				title = "P%d: %s [P%d]" % [player, str(cdef_w.get("name", fac_title)), pr_w]
			var active_view: bool = int(main.observer_player) == player
			draw_rect(Rect2(start, 17, 10, 10), RTSData.get_player_color(player))
			_text(Vector2(start + 17.0, 27), title, 16, C_GOLD if active_view else C_TEXT)
			start += _text_w(title, 16) + 28.0
		return
	var p: Dictionary = SimEngine.players.get(main.local_player, {})
	if p.is_empty():
		return
	var col := _player_color()
	var card: Rect2 = main.FACTION_CARD
	_vgrad(card, C_TOP, C_BOT)
	var edge := C_GOLD if main.technology_open else (C_EDGE_HI if card.has_point(main.hover_pos()) else C_EDGE)
	draw_rect(card, edge, false, 1.0)
	draw_rect(Rect2(17, 17, 9, 9), col)
	var card_title: String = RTSData.get_faction_name(str(p.get("faction", "humans")))
	if CoopCommanders.is_active(SimEngine):
		var cid_l: String = CoopCommanders.seat_commander_id(SimEngine, main.local_player)
		var cdef_l: Dictionary = CoopCommanders.get_commander_def(cid_l)
		var pr_l: int = CoopCommanders.seat_prestige(SimEngine, main.local_player)
		card_title = "%s · P%d" % [str(cdef_l.get("name", card_title)), pr_l]
	_text(Vector2(34, 27), _elided_text(card_title, card.size.x - 82.0, 16), 16, C_TEXT)
	_text_r(card.end.x - 10, 27, "TECH", 13, C_GOLD)

func technology_state() -> Dictionary:
	var owner: int = main.local_player
	var player: Dictionary = SimEngine.players.get(owner, {})
	var faction: String = player.get("faction", "humans")
	var roster: Dictionary = RTSData.faction_info.get(faction, {})
	if roster.is_empty():
		return {"visible": true, "faction": faction, "rows": []}
	var worker: Dictionary = RTSData.get_unit_def(roster.worker)
	var structures := SimEngine.units.values().filter(func(unit): return unit.owner == owner and unit.is_structure and not unit.get("campaign_reserve", false))
	var states := {}
	var rows: Array[Dictionary] = []
	for ability_id in worker.abilities:
		var ability := RTSData.get_ability_def(ability_id)
		if not ability.has("structure") or not SimEngine.campaign_allows_ability(owner, ability_id):
			continue
		var type: String = ability.structure
		var definition := SimEngine.unit_definition_for(type, owner)
		var requirement := _technology_requirement(owner, type, structures, states)
		var requirements: Array[Dictionary] = []
		for prerequisite in definition.get("requires", []):
			requirements.append(_technology_requirement(owner, prerequisite, structures, states))
		if SimEngine.requires_power(type):
			var power := _technology_requirement(owner, "resonator", structures, states).duplicate()
			power.name = "Resonator field"
			requirements.append(power)
		if definition.get("is_extractor", false):
			requirements.append({"id": "vent", "name": "Aether vent", "state": "Site"})
		var state: String = requirement.state
		if state == "Missing":
			state = "Locked" if requirements.any(func(req): return req.state in ["Missing", "Building"]) else "Available"
		rows.append({"id": type, "section": "Construction", "name": definition.name, "state": state,
			"requirements": requirements, "cost": main.ability_cost(ability)})

		var producer_state := _technology_production_state(owner, type, structures)
		var producer_requirements: Array[Dictionary] = [requirement]
		if SimEngine.requires_power(type):
			var power_state := "Missing" if producer_state == "Unpowered" else ("Complete" if requirement.state == "Complete" else "Site")
			producer_requirements.append({"id": "power", "name": "Power field", "state": power_state})
		for trainee in definition.get("trains", []):
			if not SimEngine.campaign_allows_ability(owner, "train_" + trainee):
				continue
			var train: Dictionary = RTSData.get_unit_def(trainee)
			var train_requirements := producer_requirements.duplicate()
			var train_state := producer_state
			for prerequisite in train.get("requires", []):
				var needed := _technology_requirement(owner, prerequisite, structures, states)
				train_requirements.append(needed)
				if needed.state != "Complete":
					train_state = "Locked"
			if SimEngine.campaign != null and owner == 1 and trainee == "triage_specialist":
				var equipped := structures.any(func(producer): return producer.unit_type == type and SimEngine.campaign_training_block_reason(producer, trainee).is_empty())
				train_requirements.append({"id": "research_module", "name": "Attached Research Module", "state": "Complete" if equipped else "Missing"})
				if not equipped:
					train_state = "Locked"
			rows.append({"id": trainee, "section": "Production", "name": train.name, "state": train_state,
				"requirements": train_requirements, "cost": main.ability_cost({"unit": trainee})})
		for action in definition.get("abilities", []):
			var research := RTSData.get_ability_def(action)
			if not research.has("upgrade") or not SimEngine.campaign_allows_ability(owner, action):
				continue
			var offer: Dictionary = main.ability_cost(research)
			var research_state := producer_state
			var name: String = research.name.trim_prefix("Research ")
			if offer.is_empty():
				research_state = "Complete" if research.upgrade == "fast_deployment" else "Max level"
			else:
				if research.upgrade != "fast_deployment":
					name += " · L%d" % offer.level
				if not SimEngine.research_block_reason(owner, research.upgrade).is_empty():
					research_state = "Queued"
			rows.append({"id": action, "section": "Research", "name": name, "state": research_state,
				"requirements": producer_requirements, "cost": offer})
	return {"visible": true, "faction": faction, "rows": rows}

func _technology_requirement(owner: int, type: String, structures: Array, states: Dictionary) -> Dictionary:
	if not states.has(type):
		var state := "Complete" if SimEngine.has_tech_structure(owner, type) else "Missing"
		if state == "Missing" and structures.any(func(unit): return unit.unit_type == type or unit.unit_type == type + "_retracted"):
			state = "Building"
		states[type] = {"id": type, "name": RTSData.get_unit_def(type).get("name", type), "state": state}
	return states[type]

func _technology_production_state(owner: int, type: String, structures: Array) -> String:
	var finished := structures.filter(func(unit): return unit.unit_type == type and unit.build_progress >= 1.0)
	if finished.is_empty():
		return "Locked"
	if SimEngine.requires_power(type):
		finished = finished.filter(func(unit): return SimEngine.is_powered(owner, unit.pos))
		if finished.is_empty():
			return "Unpowered"
	var open := finished.filter(func(unit): return unit.production_queue.size() < 5)
	if open.is_empty():
		return "Queue full"
	if not open.any(func(unit): return not SimEngine.uses_brood_slots(unit) or unit.brood_slots > 0):
		return "No brood slots"
	return "Unlocked"

func _draw_technology_panel() -> void:
	var state := technology_state()
	var rows: Array = state.rows
	var sections := ["Construction", "Production", "Research"]
	var height := 66.0 + rows.size() * 31.0
	for section in sections:
		if rows.any(func(row): return row.section == section):
			height += 30.0
	technology_bounds.size.y = height
	var origin := technology_bounds.position
	_frame(technology_bounds)
	_text(origin + Vector2(15, 29), RTSData.get_faction_name(state.faction) + " technology", 22)
	_text(origin + Vector2(15, 52), "C  Crystal     A  Aether     S  Supply", 14, C_MUTED)
	_text_r(origin.x + 745, origin.y + 52, "Esc to close", 14, C_MUTED)
	var y := origin.y + 61.0
	for section in sections:
		var branch := rows.filter(func(row): return row.section == section)
		if branch.is_empty():
			continue
		draw_rect(Rect2(origin.x + 9, y, 742, 24), C_TOP)
		_text(Vector2(origin.x + 15, y + 17), section, 15, C_GOLD)
		_text(Vector2(origin.x + 237, y + 17), "Prerequisites", 13, C_MUTED)
		_text(Vector2(origin.x + 534, y + 17), "Cost", 13, C_MUTED)
		_text(Vector2(origin.x + 644, y + 17), "Status", 13, C_MUTED)
		y += 28.0
		for row in branch:
			var requirements: Array = row.requirements.map(func(req):
				if req.state == "Site":
					return req.name
				return "%s %s" % [req.name, "ready" if req.state == "Complete" else req.state.to_lower()])
			var cost: Dictionary = row.cost
			var price := "—" if cost.is_empty() else "%dC %dA" % [cost.crystal, cost.aether]
			if int(cost.get("supply", 0)) > 0:
				price += " %dS" % cost.supply
			var color := Color("#73dca1") if row.state in ["Available", "Complete", "Unlocked"] else C_MUTED
			if row.state in ["Building", "Queued"]:
				color = C_GOLD
			_text(Vector2(origin.x + 15, y + 20), row.name, 16, C_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 215)
			_text(Vector2(origin.x + 237, y + 20), " · ".join(requirements) if not requirements.is_empty() else "—", 14, C_MUTED, HORIZONTAL_ALIGNMENT_LEFT, 288)
			_text(Vector2(origin.x + 534, y + 20), price, 14)
			_text(Vector2(origin.x + 644, y + 20), row.state, 14, color)
			draw_line(Vector2(origin.x + 14, y + 26), Vector2(origin.x + 746, y + 26), C_EDGE, 1.0)
			y += 31.0

func _draw_banner() -> void:
	if main.banner_ttl <= 0.0:
		return
	var a := clampf(main.banner_ttl / 1.2, 0.0, 1.0)
	var name := SimEngine.scenario_name
	var w := _text_w(name, 34)
	var y_off: float = 28.0 if (CoopCommanders.is_active(SimEngine) and not main.coop_topbar_buttons().is_empty()) else 0.0
	var pos := Vector2(960.0 - w * 0.5, 110.0 + y_off)
	var band := Rect2(960.0 - w * 0.5 - 60.0, 70.0 + y_off, w + 120.0, 70.0)
	var mid := Rect2(band.position.x + 40.0, band.position.y, band.size.x - 80.0, band.size.y)
	var fill := Color(0.03, 0.04, 0.06, 0.62 * a)
	var clear := Color(0.03, 0.04, 0.06, 0.0)
	draw_rect(mid, fill)
	draw_polygon(PackedVector2Array([band.position, mid.position, Vector2(mid.position.x, mid.end.y), Vector2(band.position.x, band.end.y)]), PackedColorArray([clear, fill, fill, clear]))
	draw_polygon(PackedVector2Array([Vector2(mid.end.x, mid.position.y), Vector2(band.end.x, band.position.y), band.end, mid.end]), PackedColorArray([fill, clear, clear, fill]))
	draw_string(font, pos + Vector2(2, 2), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color(0, 0, 0, 0.6 * a))
	draw_string(font, pos, name, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color(C_TEXT.r, C_TEXT.g, C_TEXT.b, a))
	draw_line(Vector2(960.0 - w * 0.5, 124.0 + y_off), Vector2(960.0 + w * 0.5, 124.0 + y_off), Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, a * 0.9), 2.0)

func _draw_messages() -> void:
	var y: float = main.HUD_TOP - 56.0 - 26.0 * float(maxi(0, main.messages.size() - 1))
	for m in main.messages:
		var a := clampf(float(m["ttl"]), 0.0, 1.0)
		var col := C_TEXT
		match str(m["kind"]):
			"error": col = C_RED
			"warn": col = C_GOLD
		_text(Vector2(310, y), str(m["text"]), 19, Color(col.r, col.g, col.b, a))
		y += 26.0

func _draw_caption() -> void:
	if GameControlServer.bdd_step_text == "" and GameControlServer.bdd_proof_text == "":
		return
	var cap_font := ConsoleTheme.caption_font()
	var width := 1280.0
	var x := (1920.0 - width) * 0.5
	var step_y: float = main.HUD_TOP - 74.0
	var proof_y: float = main.HUD_TOP - 48.0
	if GameControlServer.bdd_step_text != "":
		draw_string_outline(cap_font, Vector2(x, step_y + 2.0), GameControlServer.bdd_step_text, HORIZONTAL_ALIGNMENT_CENTER, width, 21, 6, Color(0, 0, 0, 0.85))
		draw_string_outline(cap_font, Vector2(x, step_y), GameControlServer.bdd_step_text, HORIZONTAL_ALIGNMENT_CENTER, width, 21, 6, Color(0.015, 0.03, 0.055, 0.98))
		draw_string(cap_font, Vector2(x, step_y), GameControlServer.bdd_step_text, HORIZONTAL_ALIGNMENT_CENTER, width, 21, Color("#f6faff"))
	if GameControlServer.bdd_proof_text != "":
		draw_string_outline(cap_font, Vector2(x, proof_y + 2.0), GameControlServer.bdd_proof_text, HORIZONTAL_ALIGNMENT_CENTER, width, 16, 5, Color(0, 0, 0, 0.85))
		draw_string_outline(cap_font, Vector2(x, proof_y), GameControlServer.bdd_proof_text, HORIZONTAL_ALIGNMENT_CENTER, width, 16, 5, Color(0.015, 0.03, 0.055, 0.98))
		draw_string(cap_font, Vector2(x, proof_y), GameControlServer.bdd_proof_text, HORIZONTAL_ALIGNMENT_CENTER, width, 16, Color("#8ff2ae"))

# ---------------------------------------------------------------------------
# Selection controls, match stats, and control groups
# ---------------------------------------------------------------------------
func _fmt_match_clock(sec: float) -> String:
	var s := maxi(0, int(sec))
	if s >= 3600:
		return "%d:%02d:%02d" % [s / 3600, (s % 3600) / 60, s % 60]
	return "%02d:%02d" % [s / 60, s % 60]

func _draw_army_emblem(c: Vector2, col: Color) -> void:
	var shield := PackedVector2Array([
		c + Vector2(0.0, -11.5),
		c + Vector2(9.5, -7.0),
		c + Vector2(8.0, 4.0),
		c + Vector2(0.0, 11.5),
		c + Vector2(-8.0, 4.0),
		c + Vector2(-9.5, -7.0),
	])
	draw_colored_polygon(shield, Color(col.r * 0.28, col.g * 0.32, col.b * 0.38, 0.92))
	var border := shield.duplicate()
	border.append(shield[0])
	draw_polyline(border, col, 1.6)
	draw_line(c + Vector2(-4.5, 1.5), c + Vector2(0.0, -3.5), Color.WHITE, 1.8)
	draw_line(c + Vector2(0.0, -3.5), c + Vector2(4.5, 1.5), Color.WHITE, 1.8)
	draw_line(c + Vector2(-3.5, 5.5), c + Vector2(0.0, 1.5), col, 1.5)
	draw_line(c + Vector2(0.0, 1.5), c + Vector2(3.5, 5.5), col, 1.5)

func _draw_battle_strip() -> void:
	var hover: Vector2 = main.hover_pos()

	var idle: Array[Dictionary] = main.display_idle_workers()
	var idle_count := idle.size()
	var r_idle: Rect2 = main.IDLE_BTN
	_frame(r_idle, 0.94)
	if idle_count > 0:
		draw_rect(r_idle, C_GOLD, false, 2.0 if r_idle.has_point(hover) else 1.5)
	elif r_idle.has_point(hover):
		draw_rect(r_idle, C_EDGE_HI, false, 1.5)
	var hat := r_idle.position + Vector2(20, 20)
	var idle_accent := C_GOLD if idle_count > 0 else C_MUTED
	draw_arc(hat + Vector2(0, 2), 8.5, PI, TAU, 18, idle_accent, 1.8, true)
	draw_line(hat + Vector2(-11, 2), hat + Vector2(11, 2), idle_accent, 1.8, true)
	draw_line(hat + Vector2(-8, 5), hat + Vector2(8, 5), idle_accent, 1.8, true)
	draw_line(hat + Vector2(0, -8), hat + Vector2(0, -2), idle_accent, 2.0, true)
	_text_r(r_idle.end.x - 10.0, r_idle.position.y + 27.0, str(idle_count), 20, idle_accent)

	var army: Array[Dictionary] = main.army_units()
	var army_count := army.size()
	var sel_arr: Array = main.selected_tags
	var army_selected: bool = army_count > 0 and army_count == sel_arr.size() and army.all(func(u): return sel_arr.has(int(u.tag)))
	var r_army: Rect2 = main.ALL_ARMY_BTN
	_frame(r_army, 0.94)
	var army_accent := C_GOLD if army_selected else (Color("#67dbef") if army_count > 0 else C_MUTED)
	if army_selected:
		draw_rect(r_army, C_GOLD, false, 2.0)
	elif r_army.has_point(hover):
		draw_rect(r_army, Color("#67dbef") if army_count > 0 else C_EDGE_HI, false, 1.5)
	_draw_army_emblem(r_army.position + Vector2(20.0, 20.0), army_accent)
	_text_r(r_army.end.x - 10.0, r_army.position.y + 27.0, str(army_count), 20, army_accent)

	var r_timer: Rect2 = main.HUD_TIMER_RECT
	_frame(r_timer, 0.94)
	if r_timer.has_point(hover):
		draw_rect(r_timer, C_EDGE_HI, false, 1.5)
	var cc := r_timer.position + Vector2(18.0, 20.0)
	draw_arc(cc, 10.0, 0.0, TAU, 24, C_GOLD if not SimEngine.paused else C_RED, 1.8, true)
	var sec_ang := -PI * 0.5 + fmod(SimEngine.sim_time, 60.0) / 60.0 * TAU
	var min_ang := -PI * 0.5 + fmod(SimEngine.sim_time / 60.0, 60.0) / 60.0 * TAU
	draw_line(cc, cc + Vector2.from_angle(min_ang) * 5.2, C_TEXT, 1.6, true)
	draw_line(cc, cc + Vector2.from_angle(sec_ang) * 7.4, C_GOLD, 1.3, true)
	draw_circle(cc, 1.5, C_TEXT)
	_text_r(r_timer.end.x - 10.0, r_timer.position.y + 27.0, _fmt_match_clock(SimEngine.sim_time), 20, C_TEXT)

	var apm: Dictionary = main.apm_stats()
	var cur_apm := int(apm.get("current", 0))
	var buckets: Array = apm.get("buckets", [])
	var r_apm: Rect2 = main.HUD_APM_RECT
	_frame(r_apm, 0.94)
	if r_apm.has_point(hover):
		draw_rect(r_apm, C_EDGE_HI, false, 1.5)
	var pulse := r_apm.position + Vector2(19, 19)
	draw_polyline(PackedVector2Array([
		pulse + Vector2(-10, 0), pulse + Vector2(-5, 0), pulse + Vector2(-2, -7),
		pulse + Vector2(2, 7), pulse + Vector2(5, 0), pulse + Vector2(10, 0),
	]), C_AETHER, 2.0, true)
	var apm_col := C_AETHER if cur_apm >= 90 else (C_TEXT if cur_apm > 0 else C_MUTED)
	_text_r(r_apm.end.x - 10.0, r_apm.position.y + 25.0, str(cur_apm), 20, apm_col)
	var bar_x := r_apm.position.x + 10.0
	var bar_w := (r_apm.size.x - 20.0 - 7.0 * 2.0) / 8.0
	for bi in range(8):
		var b_val := int(buckets[bi]) if bi < buckets.size() else 0
		var frac := clampf(float(b_val) / 5.0, 0.0, 1.0)
		var bx := bar_x + float(bi) * (bar_w + 2.0)
		draw_rect(Rect2(bx, r_apm.end.y - 6.0, bar_w, 3.0), Color(1, 1, 1, 0.08))
		if frac > 0.0:
			var bh := lerpf(1.5, 4.5, frac)
			var bcol := C_GOLD if frac > 0.7 else Color("#46cbe8")
			draw_rect(Rect2(bx, r_apm.end.y - 3.0 - bh, bar_w, bh), bcol)

func group_tab_rects() -> Dictionary:
	var out := {}
	for i in range(main.CONTROL_GROUP_KEYS.size()):
		var g: int = main.CONTROL_GROUP_KEYS[i]
		out[g] = Rect2(main.SEL_PANEL.position.x + float(i) * 78.0, main.HUD_TOP - 38.0, 72.0, 30.0)
	return out

func _draw_group_tabs() -> void:
	if SimEngine.replay_playing:
		_draw_replay_transport_bar()
		return
	var rects := group_tab_rects()
	var selected_tags := {}
	for t in main.selected_tags:
		selected_tags[t] = true
	for g in rects.keys():
		var r: Rect2 = rects[g]
		var members: Array = main.control_groups.get(g, [])
		_frame(r, 0.92)
		var selected: bool = not members.is_empty() and members.size() == selected_tags.size() and members.all(func(t): return selected_tags.has(t))
		if selected:
			draw_rect(r, C_GOLD, false, 2.0)
		_text(Vector2(r.position.x + 7, r.position.y + 22), str(g), 18, C_GOLD if not members.is_empty() else C_MUTED)
		if members.is_empty():
			continue
		var first: Dictionary = SimEngine.units.get(members[0], {})
		if not first.is_empty():
			var tex := _unit_portrait(first)
			if tex:
				draw_texture_rect(tex, Rect2(r.position + Vector2(22, 2), Vector2(26, 26)), false)
		_text(Vector2(r.position.x + 52, r.position.y + 22), str(members.size()), 15, C_TEXT)

func _draw_replay_button(r: Rect2, label_text: String, hover: Vector2, active: bool = false, gold: bool = false) -> void:
	var hovered: bool = r.has_point(hover)
	var bg := Color(0.11, 0.24, 0.35, 0.96) if active else (Color(0.08, 0.16, 0.25, 0.96) if hovered else Color(0.04, 0.09, 0.15, 0.92))
	if gold and active:
		bg = Color(0.28, 0.19, 0.05, 0.96)
	draw_rect(r, bg, true)
	var edge := C_GOLD if (gold and (active or hovered)) else (Color("#67dbef") if (active or hovered) else Color("#2f536b"))
	draw_rect(r, edge, false, 1.5 if (active or hovered) else 1.0)
	_text(Vector2(r.position.x, r.position.y + 20.0), label_text, 13, Color.WHITE if (active or hovered) else C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

func _draw_player_camera_banner(topbar_shown: bool = false) -> void:
	var fpid: int = int(main.replay_follow_player)
	if not (fpid in [1, 2]):
		return
	var pname: String = str(SimEngine.players.get(fpid, {}).get("name", "Player %d" % fpid))
	var accent: Color = Color("#69b7ff") if fpid == 1 else Color("#3ee6c5")
	var badge := Rect2(666.0, 84.0 if topbar_shown else 68.0, 588.0, 34.0)
	draw_rect(badge, Color(0.03, 0.08, 0.14, 0.92), true)
	draw_rect(badge, accent, false, 1.8)
	draw_circle(badge.position + Vector2(18.0, 17.0), 5.0, accent)
	var cam_pt: Vector2 = RTSReplay.get_player_camera(fpid) if SimEngine.replay_playing else RTSCommanderAI.camera_center(fpid)
	var coord_str: String = " @ (%d, %d)" % [roundi(cam_pt.x), roundi(cam_pt.y)] if cam_pt.is_finite() else ""
	var title: String = "PLAYER %d CAMERA · %s%s   [C] Switch · [Arrows] Free" % [fpid, pname, coord_str]
	_text(Vector2(badge.position.x + 28.0, badge.position.y + 22.0), title, 13, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, badge.size.x - 36.0)

func _draw_coop_topbar() -> void:
	var btns: Array[Dictionary] = main.coop_topbar_buttons()
	if btns.is_empty():
		return
	var deck: Rect2 = main.coop_topbar_deck_rect()
	var seat: int = int(btns[0].get("seat", 1))
	var sr: Dictionary = CoopCommanders.seat_runtime(SimEngine, seat)
	var cid: String = str(sr.get("commander_id", ""))
	var cdef: Dictionary = CoopCommanders.get_commander_def(cid)
	var accent := Color(str(cdef.get("accent", "#46cbe8")))
	var hover: Vector2 = main.hover_pos()

	_vgrad(deck, Color(0.05, 0.09, 0.15, 0.95), Color(0.02, 0.04, 0.08, 0.96))
	draw_rect(deck, Color(accent.r, accent.g, accent.b, 0.65), false, 1.4)
	draw_line(deck.position + Vector2(1, 1), Vector2(deck.end.x - 1, deck.position.y + 1), Color(1, 1, 1, 0.12), 1.0)

	var max_e: float = float(sr.get("max_energy", 0.0))
	if max_e > 0.0:
		var prestige: int = int(sr.get("prestige", 0))
		var tb_info: Dictionary = cdef.get("top_bar", {})
		var deck_title: String = "%s · P%d" % [str(cdef.get("short_name", cdef.get("name", "Commander"))).to_upper(), prestige]
		_text(deck.position + Vector2(12.0, 20.0), "%s  ·  %s" % [deck_title, str(tb_info.get("name", "Conduit")).to_upper()], 12, accent)
		var bar_w: float = minf(156.0, deck.size.x * 0.36)
		var e_rect := Rect2(deck.end.x - bar_w - 12.0, deck.position.y + 7.0, bar_w, 15.0)
		var cur_e: float = float(sr.get("energy", 0.0))
		_bar(e_rect, clampf(cur_e / max_e, 0.0, 1.0), Color("#3ea8ff"), "%d / %d E" % [int(floor(cur_e)), int(round(max_e))])

	for btn in btns:
		var r: Rect2 = btn["rect"]
		var cmd_id: String = str(btn["id"])
		var spec: Dictionary = btn["spec"]
		var ready: bool = bool(btn["ready"])
		var pending: bool = main.pending_ability == cmd_id
		var hov: bool = r.has_point(hover)
		var rem_sec: float = float(btn["rem_sec"])
		var cd_frac: float = float(btn["cd_frac"])
		var e_cost: float = float(btn["energy_cost"])
		var e_ok: bool = bool(btn["energy_ok"])

		var top_col := Color(0.11, 0.19, 0.28, 0.96) if ready else Color(0.07, 0.09, 0.13, 0.94)
		var bot_col := Color(0.05, 0.09, 0.15, 0.96) if ready else Color(0.03, 0.04, 0.07, 0.94)
		if pending:
			top_col = Color(0.28, 0.21, 0.06, 0.98)
			bot_col = Color(0.14, 0.10, 0.03, 0.98)
		_vgrad(r, top_col, bot_col)

		var icon_box := Rect2(r.position.x + 4.0, r.position.y + 8.0, 28.0, 28.0)
		_glyph(cmd_id, icon_box)

		if cd_frac > 0.0:
			draw_rect(Rect2(r.position, Vector2(r.size.x * cd_frac, r.size.y)), Color(0.0, 0.0, 0.0, 0.56), true)

		var b_edge := C_GOLD if pending else (accent if (ready and hov) else (Color(accent.r, accent.g, accent.b, 0.72) if ready else C_EDGE))
		draw_rect(r, b_edge, false, 2.2 if pending else (1.6 if hov else 1.0))

		var name_col := Color.WHITE if (ready or pending) else C_MUTED
		_text(Vector2(r.position.x + 34.0, r.position.y + 18.0), _elided_text(str(spec.get("name", cmd_id)), r.size.x - 38.0, 12), 12, name_col)
		_text(Vector2(r.position.x + 34.0, r.position.y + 36.0), str(btn["hotkey"]), 11, C_GOLD if ready else C_MUTED)

		if rem_sec > 0.05:
			_text_r(r.end.x - 6.0, r.position.y + 36.0, "%ds" % ceili(rem_sec), 12, Color("#ff9d7a"))
		elif e_cost > 0.0:
			_text_r(r.end.x - 6.0, r.position.y + 36.0, "%dE" % int(round(e_cost)), 12, Color("#67dbef") if e_ok else C_RED)
		else:
			_text_r(r.end.x - 6.0, r.position.y + 36.0, "READY", 11, Color("#73dca1"))

func _draw_coop_hero_card() -> void:
	var h_seat: int = main.coop_hero_seat()
	if h_seat <= 0:
		return
	var sr: Dictionary = CoopCommanders.seat_runtime(SimEngine, h_seat)
	if sr.is_empty():
		return
	var r: Rect2 = main.HERO_CARD_RECT
	var hover: Vector2 = main.hover_pos()
	var hov: bool = r.has_point(hover)
	var htag: int = int(sr.get("hero_tag", 0))
	var alive: bool = htag > 0 and SimEngine.units.has(htag) and float(SimEngine.units[htag].get("hp", 0.0)) > 0.0
	var is_selected: bool = alive and main.selected_tags.has(htag)
	var accent := Color("#c074ff")

	_vgrad(r, Color(0.11, 0.07, 0.18, 0.95) if alive else Color(0.07, 0.06, 0.10, 0.94), Color(0.04, 0.03, 0.08, 0.96))
	var border := C_GOLD if is_selected else (Color("#dfa8ff") if hov else Color(accent.r, accent.g, accent.b, 0.78 if alive else 0.45))
	draw_rect(r, border, false, 2.2 if is_selected else (1.6 if hov else 1.2))

	var port_r := Rect2(r.position.x + 8.0, r.position.y + 16.0, 56.0, 56.0)
	draw_rect(port_r, Color(0.04, 0.03, 0.07, 0.95), true)
	var tex := _icon_for("matriarch_vaelis")
	if tex != null:
		draw_texture_rect(tex, port_r.grow(-2.0), false, Color.WHITE if alive else Color(0.55, 0.45, 0.65, 0.75))
	draw_rect(port_r, accent if alive else C_EDGE, false, 1.0)

	_text(r.position + Vector2(72.0, 20.0), "MATRIARCH VAELIS", 13, Color("#e9d2ff") if alive else C_MUTED)
	_text_r(r.end.x - 8.0, r.position.y + 20.0, "[F5]", 11, C_GOLD)

	if alive:
		var hero: Dictionary = SimEngine.units[htag]
		var hp: float = float(hero.get("hp", 1000.0))
		var max_hp: float = maxf(1.0, float(hero.get("max_hp", 1000.0)))
		var sh: float = float(hero.get("shields", 0.0))
		var max_sh: float = maxf(1.0, float(hero.get("max_shields", 400.0)))
		_bar(Rect2(r.position.x + 72.0, r.position.y + 27.0, 170.0, 14.0), clampf(hp / max_hp, 0.0, 1.0), Color("#4ade80") if hp / max_hp > 0.35 else C_RED, "%d / %d HP" % [ceili(hp), int(max_hp)])
		_bar(Rect2(r.position.x + 72.0, r.position.y + 44.0, 170.0, 13.0), clampf(sh / max_sh, 0.0, 1.0), Color("#69b7ff"), "Carapace %d" % int(round(sh)))

		var stacks: int = int(hero.get("vaelis_fury_stacks", 0)) if int(hero.get("vaelis_fury_until", 0)) > SimEngine.tick else 0
		var hero_status := "FURY ×%d" % stacks
		if hero.has("energy_profile"):
			hero_status = "%d E  ·  ×%d" % [int(hero.energy), stacks]
		_text(r.position + Vector2(72.0, 75.0), hero_status, 11, Color("#d59cff") if stacks > 0 else C_MUTED)

		var prestige: int = int(sr.get("prestige", 0))
		var q_id: String = "vaelis_kinetic_blast" if prestige == 3 else "vaelis_leaping_strike"
		var w_id: String = "vaelis_crushing_grip" if prestige == 3 else "vaelis_psionic_shift"
		var slots := [["Q", q_id], ["W", w_id], ["E", "vaelis_assimilation_aura"], ["R", "vaelis_immobilization_wave"]]
		for si in range(slots.size()):
			var key_lbl: String = str(slots[si][0])
			var aid: String = str(slots[si][1])
			var cd_ok := CoopCommanders.vaelis_ability_ready(SimEngine, hero, aid)
			var pip := Rect2(r.position.x + 138.0 + float(si) * 26.5, r.position.y + 61.0, 23.0, 18.0)
			draw_rect(pip, Color(0.18, 0.11, 0.28, 0.96) if cd_ok else Color(0.06, 0.06, 0.09, 0.94), true)
			draw_rect(pip, accent if cd_ok else C_EDGE, false, 1.0)
			_text(Vector2(pip.position.x, pip.position.y + 13.5), key_lbl, 11, Color.WHITE if cd_ok else C_MUTED, HORIZONTAL_ALIGNMENT_CENTER, pip.size.x)
	else:
		var initial_done: bool = bool(sr.get("hero_initial_spawned", false))
		var spawn_sec: int = int(SimEngine.match_state.get("vaelis_initial_spawn_seconds", CoopCommanders.VAELIS_INITIAL_SPAWN_SECONDS))
		var total_sec: float = float(CoopCommanders.VAELIS_REVIVE_SECONDS if initial_done else spawn_sec)
		var resp_tick: int = int(sr.get("hero_respawn_tick", 0))
		var rem_s: float = maxf(0.0, float(resp_tick - SimEngine.tick) / float(SimEngine.TICK_RATE))
		var prog: float = clampf(1.0 - rem_s / maxf(1.0, total_sec), 0.0, 1.0)
		var state_lbl: String = "REVIVING AT NEST" if initial_done else "GESTATING AT NEST"
		_text(r.position + Vector2(72.0, 42.0), state_lbl, 12, C_GOLD)
		_bar(Rect2(r.position.x + 72.0, r.position.y + 50.0, 170.0, 16.0), prog, accent, "%s remaining" % _fmt_time(ceilf(rem_s)))

func coop_mutator_badges() -> Array[Dictionary]:
	var badges: Array[Dictionary] = []
	if not SimEngine.is_coop():
		return badges
	var chosen: Array = SimEngine.match_state.get("mutators", [])
	if chosen.is_empty():
		return badges
	var elapsed := maxf(0.0, SimEngine.sim_time - COOP_MUTATOR_INTRO_SECONDS)
	var collapse := smoothstep(COOP_MUTATOR_FADE_SECONDS, COOP_MUTATOR_COLLAPSE_SECONDS, elapsed)
	var description_alpha := 1.0 - clampf(elapsed / COOP_MUTATOR_FADE_SECONDS, 0.0, 1.0)
	var compact := elapsed >= COOP_MUTATOR_COLLAPSE_SECONDS
	var anchor := Vector2(main.HUD_APM_RECT.end.x, main.HUD_APM_RECT.position.y - 16.0)
	var icon_size := Vector2.ONE * COOP_MUTATOR_ICON_SIZE
	for effect in chosen:
		var size := icon_size
		if not compact:
			var body_height := ThemeDB.fallback_font.get_multiline_string_size(
				str(effect.detail), HORIZONTAL_ALIGNMENT_LEFT, COOP_MUTATOR_TEXT_WIDTH, COOP_MUTATOR_DETAIL_SIZE).y
			var card_height := maxf(icon_size.y + 2.0 * COOP_MUTATOR_CARD_PADDING,
				COOP_MUTATOR_DETAIL_TOP + ceilf(body_height) + COOP_MUTATOR_CARD_PADDING)
			size = Vector2(COOP_MUTATOR_CARD_WIDTH, card_height).lerp(icon_size, collapse)
		var rect := Rect2(anchor - size, size)
		badges.append({"effect": effect, "rect": rect, "compact": compact, "description_alpha": description_alpha})
		anchor.y = rect.position.y - COOP_MUTATOR_ICON_GAP
	return badges

func _draw_coop_mutator_badges(badges: Array[Dictionary]) -> void:
	var hover: Vector2 = main.hover_pos()
	for badge in badges:
		var r: Rect2 = badge.rect
		var hovering := r.has_point(hover)
		_vgrad(r, Color("#312539"), Color("#15131e"))
		draw_rect(r, COOP_MUTATOR_ACCENT if hovering else Color("#997350"), false, 2.0 if hovering else 1.5)
		var icon_size := Vector2.ONE * COOP_MUTATOR_ICON_SIZE
		var icon := Rect2(Vector2(r.end.x - icon_size.x, r.get_center().y - icon_size.y * 0.5), icon_size)
		_glyph(str(badge.effect.id), icon.grow(-1.0))
		var alpha: float = badge.description_alpha
		if alpha > 0.0:
			var x := r.position.x + COOP_MUTATOR_CARD_PADDING
			draw_string(font, Vector2(x, r.position.y + 27.0), str(badge.effect.name),
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, 21, Color(COOP_MUTATOR_ACCENT, alpha))
			var baseline := r.position.y + COOP_MUTATOR_DETAIL_TOP + font.get_ascent(COOP_MUTATOR_DETAIL_SIZE)
			draw_multiline_string(font, Vector2(x, baseline), str(badge.effect.detail),
				HORIZONTAL_ALIGNMENT_LEFT, COOP_MUTATOR_TEXT_WIDTH, COOP_MUTATOR_DETAIL_SIZE, -1, Color(C_TEXT, alpha))

func _draw_coop_mutator_tooltip(badge: Dictionary) -> void:
	var icon: Rect2 = badge.rect
	var effect: Dictionary = badge.effect
	var detail := str(effect.detail)
	var width := 292.0
	var text_height: float = font.get_multiline_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, width - 28.0, 15).y
	var height := 46.0 + text_height
	var top := minf(icon.get_center().y - height * 0.5, main.HUD_TIMER_RECT.position.y - height - 8.0)
	var r := Rect2(icon.position.x - width - 10.0, top, width, height)
	_frame(r, 0.97)
	_text(r.position + Vector2(14.0, 26.0), str(effect.name), 18, COOP_MUTATOR_ACCENT)
	draw_multiline_string(font, r.position + Vector2(14.0, 48.0), detail, HORIZONTAL_ALIGNMENT_LEFT, width - 28.0, 15, -1, C_TEXT)

func _draw_coop_calldown_target(prompt_y: float) -> void:
	var cmd_id: String = main.pending_ability
	var spec: Dictionary = CoopCommanders.calldown_effective_spec(SimEngine, main.local_player, cmd_id)
	var screen: Vector2 = main.hover_pos()
	var wpos: Vector2 = main.screen_to_world(screen)
	var visible_ok: bool = not spec.get("requires_vision", true) or SimEngine.can_see_position(main.local_player, wpos)
	var tint := C_GOLD if visible_ok else C_RED
	var title: String = str(spec.get("full_name", spec.get("name", "Calldown")))
	var msg: String = ("Deploy %s   ·   Left-click target   ·   Esc to cancel" % title) if visible_ok else "Requires visible ground   ·   Esc to cancel"
	_text(Vector2(690.0, prompt_y), msg, 19, tint)
	if screen.y < main.HUD_TOP:
		var rad_px: float = 42.0 if cmd_id in ["calldown_solar_barrage", "calldown_power_matrix", "calldown_aegis_overcharge"] else 26.0
		draw_arc(screen, rad_px, 0.0, TAU, 32, tint, 2.0, true)
		draw_line(screen + Vector2(-10, 0), screen + Vector2(10, 0), tint, 1.5)
		draw_line(screen + Vector2(0, -10), screen + Vector2(0, 10), tint, 1.5)

func _draw_replay_transport_bar() -> void:
	var hover: Vector2 = main.hover_pos()
	var bar_r: Rect2 = main.REPLAY_BAR_RECT
	_frame(bar_r, 0.95)
	_draw_replay_button(main.REPLAY_RESTART_BTN, "0:00", hover)
	_draw_replay_button(main.REPLAY_REW_BTN, "« Rew", hover, RTSReplay.rewinding, true)
	_draw_replay_button(main.REPLAY_BACK_BTN, "-10s", hover)
	var is_paused: bool = (SimEngine.paused and not RTSReplay.is_seeking()) or RTSReplay.rewinding
	_draw_replay_button(main.REPLAY_PLAY_BTN, "PLAY" if is_paused else "PAUSE", hover, not is_paused, true)
	_draw_replay_button(main.REPLAY_FWD10_BTN, "+10s", hover)
	_draw_replay_button(main.REPLAY_FWD_BTN, "+30s", hover)
	_draw_replay_button(main.REPLAY_NEXT_BTN, "Next▸", hover)
	_draw_replay_button(main.REPLAY_SLOW_BTN, "−", hover)
	var spd_txt: String = main.format_speed_label(SimEngine.sim_speed)
	_draw_replay_button(main.REPLAY_SPEED_BTN, spd_txt, hover, absf(SimEngine.sim_speed - 1.0) > 0.04)
	_draw_replay_button(main.REPLAY_FAST_BTN, "+", hover)

	# Interactive Click-and-Drag Timeline Scrubber
	var scrub: Rect2 = main.REPLAY_SCRUB_RECT
	draw_rect(scrub, Color(0.02, 0.05, 0.09, 0.95), true)
	var tot_ticks: int = maxi(1, RTSReplay.total_ticks())
	var cur_frac: float = clampf(float(SimEngine.tick) / float(tot_ticks), 0.0, 1.0)
	if cur_frac > 0.0:
		var fill_col := Color(0.72, 0.28, 0.22, 0.65) if RTSReplay.rewinding else Color(0.18, 0.52, 0.72, 0.65)
		draw_rect(Rect2(scrub.position, Vector2(scrub.size.x * cur_frac, scrub.size.y)), fill_col, true)
	for ms in RTSReplay.playback_milestones:
		if ms is Dictionary:
			var m_frac: float = clampf(float(ms.get("tick", 0)) / float(tot_ticks), 0.0, 1.0)
			var mx: float = scrub.position.x + scrub.size.x * m_frac
			var m_col := C_RED if str(ms.get("kind", "")) == "rock_alert" else C_GOLD
			draw_line(Vector2(mx, scrub.position.y + 3.0), Vector2(mx, scrub.end.y - 3.0), Color(m_col.r, m_col.g, m_col.b, 0.85), 2.0)
	var playhead_x: float = scrub.position.x + scrub.size.x * cur_frac
	draw_line(Vector2(playhead_x, scrub.position.y), Vector2(playhead_x, scrub.end.y), C_GOLD, 2.5)
	var scrub_hot: bool = scrub.has_point(hover) or bool(main.replay_scrub_dragging)
	draw_rect(scrub, C_GOLD if bool(main.replay_scrub_dragging) else (Color("#67dbef") if scrub_hot else Color("#335972")), false, 1.4 if scrub_hot else 1.2)
	var cur_clk: String = RTSReplay.format_clock(SimEngine.sim_time, false)
	var tot_clk: String = RTSReplay.format_clock(RTSReplay.total_seconds(), false)
	var scrub_lbl: String = "%s / %s" % [cur_clk, tot_clk]
	if RTSReplay.rewinding:
		scrub_lbl = "« %s / %s" % [cur_clk, tot_clk]
	elif RTSReplay.is_seeking():
		var target_sec: float = float(RTSReplay.seeking_target_tick) * SimEngine.TICK_DT
		scrub_lbl = "Seek %s (%s)" % [RTSReplay.format_clock(target_sec, false), cur_clk]
	elif scrub.has_point(hover):
		var h_frac: float = clampf((hover.x - scrub.position.x) / maxf(1.0, scrub.size.x), 0.0, 1.0)
		var h_sec: float = h_frac * RTSReplay.total_seconds()
		scrub_lbl = "%s -> %s" % [cur_clk, RTSReplay.format_clock(h_sec, false)]
	_text(Vector2(scrub.position.x, scrub.position.y + 20.0), scrub_lbl, 12, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, scrub.size.x)

	var cam_idx: int = clampi(int(main.replay_follow_player), 0, 2)
	var cam_lbl: String = ["Cam: Free", "Cam: P1", "Cam: P2"][cam_idx]
	_draw_replay_button(main.REPLAY_CAM_BTN, cam_lbl, hover, cam_idx > 0, cam_idx > 0)
	var v_idx: int = clampi(int(main.observer_player), 0, 2)
	var v_lbl: String = ["Vis: All", "Vis: P1", "Vis: P2"][v_idx]
	_draw_replay_button(main.REPLAY_VISION_BTN, v_lbl, hover, v_idx > 0)
	var log_open: bool = bool(main.replay_log_open)
	_draw_replay_button(main.REPLAY_LOG_BTN, "Log [L]", hover, log_open, true)

func _draw_replay_action_log() -> void:
	var hover: Vector2 = main.hover_pos()
	var panel_r: Rect2 = main.REPLAY_LOG_PANEL
	_frame(panel_r, 0.93)
	var act_total: int = RTSReplay.playback_actions.size()
	_text(panel_r.position + Vector2(14.0, 25.0), "REPLAY ACTION + TIMESTAMP LOG", 15, C_GOLD)
	_text_r(panel_r.end.x - 14.0, panel_r.position.y + 25.0, "%d actions" % act_total, 13, C_MUTED)

	var chip_labels: Dictionary = {"key": "KEY", "all": "ALL", "macro": "MACRO", "combat": "COMBAT", "p1": "CMD 1", "p2": "CMD 2"}
	var chips: Dictionary = main.replay_filter_chip_rects()
	var cur_filter: String = str(main.replay_log_filter)
	for fid in main.REPLAY_FILTERS:
		var cr: Rect2 = chips[fid]
		_draw_replay_button(cr, str(chip_labels.get(fid, fid)), hover, cur_filter == str(fid))

	var rows: Array = RTSReplay.recent_feed_window(cur_filter, 9, 3)
	if rows.is_empty():
		_text(panel_r.position + Vector2(16.0, 96.0), "No actions recorded for this filter yet.", 14, C_MUTED)
		return
	for ri in range(rows.size()):
		var row: Dictionary = rows[ri]
		var rr: Rect2 = main.replay_log_row_rect(ri)
		var is_future: bool = bool(row.get("is_future", false))
		var is_latest: bool = bool(row.get("is_latest", false))
		var r_hover: bool = rr.has_point(hover)
		if is_latest:
			draw_rect(rr, Color(0.24, 0.18, 0.05, 0.72), true)
			draw_rect(Rect2(rr.position, Vector2(3.0, rr.size.y)), C_GOLD, true)
		elif r_hover:
			draw_rect(rr, Color(0.10, 0.22, 0.33, 0.78), true)
		elif ri % 2 == 1:
			draw_rect(rr, Color(1.0, 1.0, 1.0, 0.03), true)
		var pid: int = int(row.get("player", 1))
		var p_badge: String = "C%d" % pid
		var p_col := Color("#69b7ff") if pid == 1 else (Color("#3ee6c5") if pid == 2 else C_RED)
		var ts_col := Color("#8ca3b5") if is_future else C_GOLD
		var txt_col := Color("#859eb2") if is_future else (Color.WHITE if (is_latest or r_hover) else C_TEXT)
		if is_future:
			p_col = Color(p_col.r, p_col.g, p_col.b, 0.55)
		_text(rr.position + Vector2(8.0, 17.0), str(row.get("timestamp", "00:00.0")), 12, ts_col)
		_text(rr.position + Vector2(68.0, 17.0), p_badge, 12, p_col)
		var action_txt: String = str(row.get("short_label", row.get("label", row.get("cmd", ""))))
		if is_future:
			action_txt = "▸ " + action_txt
		_text(rr.position + Vector2(96.0, 17.0), action_txt, 12, txt_col, HORIZONTAL_ALIGNMENT_LEFT, rr.size.x - 102.0)

# ---------------------------------------------------------------------------
# Bottom panel
# ---------------------------------------------------------------------------
func _draw_bottom_panel() -> void:
	var top: float = main.HUD_TOP
	_vgrad(Rect2(0, top, 1920, 1080 - top), Color("#181d25"), Color("#0b0e12"))
	draw_line(Vector2(0, top), Vector2(1920, top), C_EDGE_HI, 2.0)
	draw_line(Vector2(0, top + 2), Vector2(1920, top + 2), Color(0, 0, 0, 0.6), 1.0)
	_draw_minimap()
	_frame(main.SEL_PANEL)
	_draw_selection_panel()
	_draw_command_card()

func _draw_minimap() -> void:
	var started := Time.get_ticks_usec()
	var mm: Rect2 = main.MINIMAP
	var cursor: Vector2 = main.hover_pos()
	_minimap_hover = cursor if mm.has_point(cursor) else Vector2.INF
	_minimap_warning.clear()
	_minimap_warning_distance = INF
	draw_rect(mm.grow(6.0), Color("#07090c"))
	draw_rect(mm.grow(6.0), C_EDGE_HI, false, 1.5)
	draw_texture_rect(_minimap_texture(), mm, false)
	var map_cells := Vector2(SimEngine.map_width, SimEngine.map_height) / SimEngine.Vision.CELL_SIZE
	if main.world_3d.living_ground_texture:
		draw_texture_rect_region(main.world_3d.living_ground_texture, mm, Rect2(Vector2.ZERO, map_cells), Color(1.0, 1.0, 1.0, 0.72))
	if main.world_3d.fog_texture:
		draw_texture_rect_region(main.world_3d.fog_texture, mm, Rect2(Vector2.ZERO, map_cells))
	_draw_minimap_units()
	for blast in SimEngine.pending_borer_blasts():
		var center: Vector2 = main.world_to_minimap(blast.pos)
		var radius := maxf(4.0, float(blast.radius) * mm.size.x / SimEngine.map_width)
		var seconds: float = (int(blast.starts) - SimEngine.tick) * SimEngine.TICK_DT
		var remaining: float = seconds / SimEngine.CoopMission.BORER_WARNING_SECONDS
		draw_circle(center, radius, Color(1.0, 0.28, 0.15, 0.35))
		draw_arc(center, radius, -PI / 2.0, -PI / 2.0 + TAU * remaining, 24, Color("#ffb276"), 2.0, true)
		if _minimap_hover.is_finite():
			var impact := "Hits the Lantern Temple in %.1fs." if blast.get("temple_target", false) else "Hits this area in %.1fs."
			_consider_minimap_warning(center, radius, "Vault Borer blast", impact % seconds)
	minimap_draw_ms = (Time.get_ticks_usec() - started) / 1000.0

func _consider_minimap_warning(center: Vector2, radius: float, title: String, detail: String) -> void:
	if not _minimap_hover.is_finite():
		return
	var distance := _minimap_hover.distance_squared_to(center)
	if distance > maxf(7.0, radius + 2.0) ** 2 or distance > _minimap_warning_distance:
		return
	_minimap_warning_distance = distance
	_minimap_warning = {"title": title, "detail": detail}

func _draw_minimap_warning_tooltip() -> void:
	var width := 316.0
	var title: String = _minimap_warning.title
	var detail: String = _minimap_warning.detail
	var line_height := font.get_multiline_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, width - 28.0, 15).y
	var height := 47.0 + line_height
	var bottom: float = main.HERO_CARD_RECT.position.y if main.coop_hero_seat() > 0 else main.TOP_HUD_STRIP_Y
	var rect := Rect2(main.MINIMAP.position.x, bottom - height - 8.0, width, height)
	_frame(rect, 0.97)
	_text(rect.position + Vector2(14, 25), title, 18, C_GOLD)
	draw_multiline_string(font, rect.position + Vector2(14, 48), detail, HORIZONTAL_ALIGNMENT_LEFT, width - 28.0, 15, -1, C_TEXT)

func _draw_minimap_vault_borers(mm: Rect2) -> void:
	var borers: Array[Dictionary] = main.active_vault_borers()
	if borers.is_empty():
		return
	var now_s := float(Time.get_ticks_msec()) * 0.001
	var sonar := fposmod(now_s * 0.85, 1.0)
	var breath := 0.5 + 0.5 * sin(now_s * 4.2)
	for borer in borers:
		var wpos: Vector2 = borer.get("pos", Vector2.INF)
		if not wpos.is_finite():
			continue
		var bp: Vector2 = main.world_to_minimap(wpos)
		bp.x = clampf(bp.x, mm.position.x + 7.0, mm.end.x - 7.0)
		bp.y = clampf(bp.y, mm.position.y + 7.0, mm.end.y - 7.0)

		# Pulsing molten-crimson sonar ring & outer aura
		draw_arc(bp, 7.2 + sonar * 7.8, 0.0, TAU, 26, Color(1.0, 0.30, 0.10, (1.0 - sonar) * 0.82), 1.9, true)
		draw_circle(bp, 7.8 + breath * 1.1, Color(1.0, 0.22, 0.10, 0.26 + 0.14 * breath))

		# Cardinal siege crosshair ticks + obsidian boss medallion
		var tick_col := Color("#ff6b1a").lerp(Color("#ffd166"), breath * 0.45)
		for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(bp + dir * 6.5, bp + dir * 10.2, Color(0, 0, 0, 0.9), 3.0, true)
			draw_line(bp + dir * 6.5, bp + dir * 9.8, tick_col, 1.8, true)
		draw_circle(bp, 6.6, Color(0.06, 0.02, 0.04, 0.96))
		draw_arc(bp, 6.6, 0.0, TAU, 24, Color(0.38, 0.10, 0.12, 0.95), 1.3, true)

		# Live combined HP + Shields vitality arc around the boss medallion
		var cur_hp := float(borer.get("hp", 0.0))
		var max_hp := maxf(1.0, float(borer.get("max_hp", 3000.0)))
		var cur_sh := float(borer.get("shields", 0.0))
		var max_sh := float(borer.get("max_shields", 1000.0))
		var vit_ratio := clampf((cur_hp + cur_sh) / maxf(1.0, max_hp + max_sh), 0.0, 1.0)
		draw_arc(bp, 6.6, -PI * 0.5, -PI * 0.5 + TAU * vit_ratio, 24, Color("#ff2e43").lerp(Color("#ff922b"), 0.45 * breath), 2.1, true)

		# Horned Void-Thrasher boss crest & glowing core inside the medallion
		var crest := PackedVector2Array([
			bp + Vector2(0.0, -4.8),
			bp + Vector2(4.2, -1.0),
			bp + Vector2(2.4, 3.8),
			bp + Vector2(0.0, 1.7),
			bp + Vector2(-2.4, 3.8),
			bp + Vector2(-4.2, -1.0),
		])
		draw_colored_polygon(crest, Color("#ff851b").lerp(Color("#ffd166"), 0.35 * breath))
		draw_polyline(PackedVector2Array([crest[0], crest[1], crest[2], crest[3], crest[4], crest[5], crest[0]]), Color("#3b0712"), 1.0, true)
		draw_circle(bp + Vector2(0.0, 0.3), 1.45, Color("#f0abfc"))

		if _minimap_hover.is_finite():
			var detail := "%d / %d HP · %d / %d Shields. Stationary siege boss — click to focus." % [
				ceili(cur_hp), int(max_hp), ceili(cur_sh), int(max_sh),
			]
			_consider_minimap_warning(bp, 9.5, "Vault Borer (Active Boss)", detail)

func _draw_minimap_terrain(canvas: Node2D) -> void:
	var mm: Rect2 = main.MINIMAP
	var sx := mm.size.x / SimEngine.map_width
	var sy := mm.size.y / SimEngine.map_height
	var basalt := SimEngine.terrain_style == "basalt"
	canvas.draw_rect(mm, Color("#657981") if basalt else Color("#56683a"))
	if basalt and SimEngine.is_coop():
		for u in SimEngine.units.values():
			if u.get("unit_type", "") == "lantern_temple":
				var ring := PackedVector2Array()
				for i in range(8):
					var ang := PI * 0.125 + TAU * float(i) / 8.0
					ring.append(mm.position + (u["pos"] + Vector2(cos(ang), sin(ang)) * 18.5) * Vector2(sx, sy))
				canvas.draw_colored_polygon(ring, Color("#566973"))
				break
	if SimEngine.terrain_grid:
		if not _terrain_grid_minimap:
			_terrain_grid_minimap = _make_terrain_grid_minimap()
		canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		canvas.draw_texture_rect(_terrain_grid_minimap, mm, false)
	if not SimEngine.ground_regions.is_empty():
		canvas.draw_rect(mm, Color("#3f2c28"))
		for region in SimEngine.ground_regions:
			var polygon := PackedVector2Array()
			for point in region:
				polygon.append(mm.position + point * Vector2(sx, sy))
			canvas.draw_colored_polygon(polygon, Color("#8f8067"))
	for water in SimEngine.water_polygons:
		var points = PackedVector2Array()
		for point in water:
			points.append(mm.position + point * Vector2(sx, sy))
		canvas.draw_colored_polygon(points, Color("#16364f"))
	for bridge in SimEngine.land_bridges:
		canvas.draw_rect(Rect2(mm.position + bridge.position * Vector2(sx, sy), bridge.size * Vector2(sx, sy)), Color("#94815d"))
	for deck in SimEngine.bridge_decks:
		var polygon := PackedVector2Array()
		for point in deck:
			polygon.append(mm.position + point * Vector2(sx, sy))
		canvas.draw_colored_polygon(polygon, Color("#94815d"))
	for tile in SimEngine.terrain_tiles:
		var color: Color = {"land": Color("#56683a"), "water": Color("#16364f"), "cliff": Color("#3a3029"), "plateau": Color("#a8946b"), "brush": Color("#295f48")}.get(str(tile.terrain), Color.WHITE)
		canvas.draw_rect(Rect2(mm.position + Vector2(float(tile.x), float(tile.y)) * Vector2(sx, sy), Vector2(4, 4) * Vector2(sx, sy)), color)
	for hg in SimEngine.high_ground_zones:
		canvas.draw_rect(Rect2(mm.position + hg.position * Vector2(sx, sy), hg.size * Vector2(sx, sy)), Color("#a8946b"))
	for rmp in SimEngine.ramps:
		canvas.draw_rect(Rect2(mm.position + rmp.position * Vector2(sx, sy), rmp.size * Vector2(sx, sy)), Color("#bba97d"))
	for obs in SimEngine.terrain_obstacles:
		canvas.draw_rect(Rect2(mm.position + obs.position * Vector2(sx, sy), obs.size * Vector2(sx, sy)), Color("#2b3541") if basalt else Color("#3a3029"))
	for poly in SimEngine.cliff_polygons:
		var points := PackedVector2Array()
		for pt in poly:
			points.append(mm.position + pt * Vector2(sx, sy))
		canvas.draw_colored_polygon(points, Color("#2b3541") if basalt else Color("#3a3029"))
		if basalt:
			for inner in Geometry2D.offset_polygon(poly, -3.4, Geometry2D.JOIN_SQUARE):
				var inner_pts := PackedVector2Array()
				for pt in inner:
					inner_pts.append(mm.position + pt * Vector2(sx, sy))
				canvas.draw_colored_polygon(inner_pts, Color("#1b232e"))
			points.append(points[0])
			canvas.draw_polyline(points, Color("#415262"), 1.2)
	for r in SimEngine.resources.values():
		if not SimEngine.deposit_present(r):
			continue
		var p: Vector2 = main.world_to_minimap(r["pos"])
		var color := C_CRYSTAL if r.resource_type == "crystal_field" else C_AETHER
		if r.rich:
			color = C_GOLD if r.resource_type == "crystal_field" else Color("#a3e635")
		canvas.draw_circle(p, 2.4, color)

func _make_terrain_grid_minimap() -> ImageTexture:
	var grid := SimEngine.terrain_grid
	var basalt := SimEngine.terrain_style == "basalt"
	if basalt and SimEngine.is_coop() and ResourceLoader.exists("res://assets/ui/lantern-vault-map.webp"):
		var baked := load("res://assets/ui/lantern-vault-map.webp") as Texture2D
		var b_img: Image = baked.get_image() if baked != null else null
		if b_img != null and not b_img.is_empty():
			var m_img: Image = b_img.duplicate()
			if m_img.is_compressed():
				m_img.decompress()
			m_img.generate_mipmaps()
			return ImageTexture.create_from_image(m_img)
	var image := Image.create(grid.size.x, grid.size.y, false, Image.FORMAT_RGB8)
	for y in grid.size.y:
		for x in grid.size.x:
			var point := Vector2(x + 0.5, y + 0.5)
			var kind := grid.cell_at(x, y)
			var elev := grid.elevation_at(point)
			var color := Color("#0b142b") if basalt else Color("#16364f")
			if basalt:
				if kind == grid.WATER:
					color = Color("#091125").lerp(Color("#152750"), clampf((elev + 3.2) / 1.8, 0.0, 1.0))
				else:
					var high_t := clampf(elev / 2.2, 0.0, 1.0)
					color = Color("#2a4880").lerp(Color("#395d9c"), high_t)
					if grid.road_at(x, y):
						color = color.lightened(0.14)
					if kind == grid.CLIFF:
						color = Color("#0f1b38") if elev > 2.2 else Color("#172952")
			elif kind != grid.WATER:
				color = Color("#a79b76") if grid.road_at(x, y) else Color("#56683a").lerp(Color("#9e9362"), clampf(elev / 5.0, 0.0, 1.0))
				if kind == grid.CLIFF:
					color = color.darkened(0.38)
			if not grid.bounds.has_point(point):
				color = color.darkened(0.45)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)

func _draw_minimap_units() -> void:
	var mm: Rect2 = main.MINIMAP
	var viewer: int = main.viewing_player()
	var revealed_monos: Array = SimEngine.match_state.get("revealed_monoliths", [])
	for station in SimEngine.watch_stations:
		var pos: Vector2 = main.world_to_minimap(station.pos)
		var owner := SimEngine.visible_watch_station_owner(station, viewer)
		var color := Color("#d7e6ec") if owner == 0 else RTSData.get_player_color(owner)
		var marker := PackedVector2Array([pos + Vector2(0, -4), pos + Vector2(4, 0), pos + Vector2(0, 4), pos + Vector2(-4, 0)])
		draw_colored_polygon(marker, color)
	for building in SimEngine.remembered_buildings(viewer):
		var up: Vector2 = main.world_to_minimap(building.pos)
		draw_rect(Rect2(up - Vector2(3, 3), Vector2(6, 6)), C_MUTED, false, 1.0)
	for u in SimEngine.units.values():
		if str(u.get("unit_type", "")) == "vault_borer":
			continue
		var is_rock := bool(u.get("is_destructible_rock", false))
		var is_bonus := bool(u.get("is_bonus_objective", false))
		var visible_to_viewer := SimEngine.can_see_unit(viewer, u)
		if is_bonus:
			if not visible_to_viewer and not (int(u["tag"]) in revealed_monos):
				continue
		elif not is_rock and not visible_to_viewer:
			continue
		var up: Vector2 = main.world_to_minimap(u["pos"])
		var passive_ally: bool = int(u["owner"]) == viewer and (u.get("campaign_ally", false) or u.get("campaign_autonomous", false))
		var col := Color("#38bdf8") if passive_ally else RTSData.get_player_color(int(u["owner"]))
		if is_rock:
			var hit_age: int = SimEngine.tick - int(u.get("last_rock_hit_tick", -99999))
			var hit_owner: int = int(u.get("last_rock_attacker_owner", 0))
			var obs_p: int = int(main.observer_player)
			var loc_p: int = int(main.local_player)
			var rock_under_attack: bool = hit_age >= 0 and hit_age <= 3 * SimEngine.TICK_RATE and (
				(SimEngine.is_coop() and hit_owner == 3)
				or (not SimEngine.is_coop() and hit_owner > 0 and (obs_p >= 0 or hit_owner != loc_p))
			)
			if rock_under_attack:
				var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.016)
				var radius := 8.0 + pulse * 3.0
				draw_circle(up, radius, Color(1.0, 0.14, 0.12, 0.30 + 0.20 * pulse))
				if _minimap_hover.is_finite():
					_consider_minimap_warning(up, radius, "Rocks under attack", main.rock_attack_message(u.tag))
				var rock_col := Color("#ff2419").lerp(Color("#ffb0a8"), pulse)
				draw_rect(Rect2(up - Vector2(4.2, 3.2), Vector2(8.4, 6.4)), rock_col)
				draw_rect(Rect2(up - Vector2(4.2, 3.2), Vector2(8.4, 6.4)), Color("#550505"), false, 1.3)
			else:
				draw_rect(Rect2(up - Vector2(3.5, 2.5), Vector2(7.0, 5.0)), Color("#c2c7ce"))
				draw_rect(Rect2(up - Vector2(3.5, 2.5), Vector2(7.0, 5.0)), Color(0, 0, 0, 0.85), false, 1.0)
			continue
		if is_bonus:
			var pts := PackedVector2Array([up + Vector2(0, -4.5), up + Vector2(4.5, 0), up + Vector2(0, 4.5), up + Vector2(-4.5, 0)])
			draw_colored_polygon(pts, Color("#a855f7"))
			draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), C_GOLD, 1.2)
			continue
		if u.unit_type == "shale_barrier":
			draw_circle(up, 4.5, Color("#302b2b"))
			draw_line(up + Vector2(-3, -3), up + Vector2(3, 3), Color("#f3c697"), 1.5, true)
			draw_line(up + Vector2(-3, 3), up + Vector2(3, -3), Color("#f3c697"), 1.5, true)
		elif u.flight_height > 0.0:
			var marker := PackedVector2Array([up + Vector2(0, -3), up + Vector2(3, 0), up + Vector2(0, 3), up + Vector2(-3, 0)])
			draw_colored_polygon(marker, col)
		elif u["is_structure"]:
			draw_rect(Rect2(up - Vector2(3, 3), Vector2(6, 6)), col)
			draw_rect(Rect2(up - Vector2(3, 3), Vector2(6, 6)), Color(0, 0, 0, 0.8), false, 1.0)
		else:
			draw_rect(Rect2(up - Vector2(1.5, 1.5), Vector2(3, 3)), col)
	for contact in SimEngine.radar_contacts(viewer):
		var marker: Vector2 = main.world_to_minimap(contact)
		draw_line(marker - Vector2(0, 4), marker, C_RED, 1.5, true)
		draw_circle(marker + Vector2(0, 2), 1.0, C_RED)
		_consider_minimap_warning(marker, 4.0, "Radar contact", "Enemy presence detected by radar.")

	if main.campaign_hud and main.campaign_hud.state.get("status") == "playing":
		for objective in main.campaign_hud.state.markers:
			if objective.get("pickup_only", false):
				continue
			var point := Vector2(objective.point[0], objective.point[1])
			var pos: Vector2 = main.world_to_minimap(point)
			if objective.kind == "train":
				var freight := PackedVector2Array([pos + Vector2(0, -8), pos + Vector2(8, 0), pos + Vector2(0, 8), pos + Vector2(-8, 0)])
				draw_colored_polygon(freight, CampaignHud.TRAIN_RED)
				freight.append(freight[0])
				draw_polyline(freight, Color.BLACK, 2.0, true)
				continue
			var color := CampaignHud.GOLD if objective.bonus else CampaignHud.CYAN
			if objective.kind == "checkpoint":
				var pulse := fposmod(float(Time.get_ticks_msec()) * 0.0011, 1.0)
				draw_arc(pos, 5.5 + pulse * 9.0, 0.0, TAU, 24, Color(color.r, color.g, color.b, (1.0 - pulse) * 0.9), 2.0, true)
				var cp_diamond := PackedVector2Array([pos + Vector2(0, -6.5), pos + Vector2(6.5, 0), pos + Vector2(0, 6.5), pos + Vector2(-6.5, 0), pos + Vector2(0, -6.5)])
				draw_colored_polygon(PackedVector2Array([pos + Vector2(0, -6), pos + Vector2(6, 0), pos + Vector2(0, 6), pos + Vector2(-6, 0)]), color)
				draw_polyline(cp_diamond, Color.BLACK, 2.2, true)
				continue
			var diamond := PackedVector2Array([pos + Vector2(0, -5), pos + Vector2(5, 0), pos + Vector2(0, 5), pos + Vector2(-5, 0), pos + Vector2(0, -5)])
			draw_polyline(diamond, Color.BLACK, 4.0, true)
			draw_polyline(diamond, color, 2.0, true)
	for a in main.alerts:
		var t: float = 1.0 - float(a["ttl"]) / float(a["max"])
		var ap: Vector2 = main.world_to_minimap(a["pos"])
		var akind: String = str(a.get("kind", ""))
		var title := "Under attack"
		var radius := 5.0 + t * 16.0
		if akind == "rock":
			title = "Rocks under attack"
			var outer := 5.0 + t * 22.0
			var t2 := fposmod(t + 0.45, 1.0)
			var inner := 4.5 + t2 * 18.0
			radius = maxf(11.5, maxf(outer, inner))
			draw_arc(ap, outer, 0.0, TAU, 28, Color(1.0, 0.14, 0.12, (1.0 - t) * 0.98), 2.6, true)
			draw_arc(ap, inner, 0.0, TAU, 24, Color(1.0, 0.28, 0.22, (1.0 - t2) * 0.88), 2.0, true)
			var tick_a := clampf((1.0 - t) * 1.25, 0.0, 1.0)
			var tick_col := Color(1.0, 0.20, 0.16, tick_a)
			for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(ap + dir * 6.5, ap + dir * 11.5, tick_col, 2.0)
		elif akind == "wave_warn":
			title = "Incoming attack wave"
			var outer := 4.5 + t * 18.0
			var tw2 := fposmod(t + 0.5, 1.0)
			var inner := 4.0 + tw2 * 14.0
			radius = maxf(outer, inner)
			draw_arc(ap, outer, 0.0, TAU, 26, Color(1.0, 0.78, 0.18, (1.0 - t) * 0.92), 2.2, true)
			draw_arc(ap, inner, 0.0, TAU, 22, Color(1.0, 0.86, 0.36, (1.0 - tw2) * 0.76), 1.6, true)
		elif akind == "boss":
			title = "Objective under attack"
			var c_outer := Color(1.0, 0.16, 0.38, (1.0 - t) * 0.98)
			var tb2 := fposmod(t + 0.45, 1.0)
			var c_inner := Color(1.0, 0.42, 0.58, (1.0 - tb2) * 0.88)
			var outer := 5.5 + t * 26.0
			var inner := 4.5 + tb2 * 20.0
			radius = maxf(11.5, maxf(outer, inner))
			draw_arc(ap, outer, 0.0, TAU, 30, c_outer, 2.8, true)
			draw_arc(ap, inner, 0.0, TAU, 24, c_inner, 2.1, true)
			var cross_a := clampf((1.0 - t) * 1.3, 0.0, 1.0)
			var cross_col := Color(c_outer.r, c_outer.g, c_outer.b, cross_a)
			for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(ap + dir * 5.5, ap + dir * 11.5, cross_col, 2.2)
		elif akind == "hero_spawn":
			title = "Commander arrived"
			var h_outer := Color(0.84, 0.34, 1.0, (1.0 - t) * 0.96)
			var th2 := fposmod(t + 0.48, 1.0)
			var h_inner := Color(1.0, 0.84, 0.36, (1.0 - th2) * 0.86)
			var outer := 5.0 + t * 23.0
			var inner := 4.0 + th2 * 17.0
			radius = maxf(outer, inner)
			draw_arc(ap, outer, 0.0, TAU, 28, h_outer, 2.6, true)
			draw_arc(ap, inner, 0.0, TAU, 24, h_inner, 1.9, true)
		elif akind == "borer_spawn":
			title = "Vault Borer erupted"
			var b_outer := Color(1.0, 0.30, 0.08, (1.0 - t) * 0.98)
			var tb_s := fposmod(t + 0.45, 1.0)
			var b_inner := Color(0.92, 0.38, 1.0, (1.0 - tb_s) * 0.90)
			var outer := 6.0 + t * 26.0
			var inner := 4.5 + tb_s * 19.0
			radius = maxf(12.0, maxf(outer, inner))
			draw_arc(ap, outer, 0.0, TAU, 30, b_outer, 2.8, true)
			draw_arc(ap, inner, 0.0, TAU, 24, b_inner, 2.1, true)
		else:
			draw_arc(ap, radius, 0.0, TAU, 24, Color(1.0, 0.25, 0.2, 1.0 - t), 2.0, true)
		if _minimap_hover.is_finite():
			_consider_minimap_warning(ap, radius, title, str(a.get("message", "Friendly forces are under attack here.")))
	var attack_pins: Array[Vector2] = main.attack_pin_positions()
	var wave_pin := SimEngine.is_coop()
	for i in range(attack_pins.size()):
		var ap: Vector2 = main.world_to_minimap(attack_pins[i])
		var diamond := PackedVector2Array([ap + Vector2(0, -5), ap + Vector2(5, 0), ap + Vector2(0, 5), ap + Vector2(-5, 0), ap + Vector2(0, -5)])
		draw_polyline(diamond, C_GOLD if i == main._attack_cursor else C_RED, 1.5, true)
		if _minimap_hover.distance_squared_to(ap) < _minimap_warning_distance:
			var title := "Enemy attack wave" if wave_pin else "Recent attack"
			var detail := "Tracks the advancing enemy force. Click to focus." if wave_pin else "Click to return to this fight."
			_consider_minimap_warning(ap, 5.0, title, detail)
	_draw_minimap_vault_borers(mm)
	for marker in main.click_markers:
		if marker.kind == "ping":
			var pos: Vector2 = main.world_to_minimap(marker.pos)
			var fraction: float = marker.ttl / marker.max
			var radius := lerpf(14.0, 5.0, fraction)
			draw_arc(pos, radius, 0.0, TAU, 20, Color(0.69, 0.58, 1.0, fraction), 2.0, true)
			_consider_minimap_warning(pos, radius, "Map ping", "Marked location.")

	# Recorded / Live Player Camera Viewport Boxes (P1 Blue, P2 Teal)
	if SimEngine.replay_playing or RTSCoop.watching_ai:
		var half_cam := Vector2(26.0, 16.0)
		for cpid in [1, 2]:
			if not SimEngine.players.has(cpid):
				continue
			var pcam: Vector2 = RTSReplay.get_player_camera(cpid) if SimEngine.replay_playing else RTSCommanderAI.camera_center(cpid)
			if not pcam.is_finite():
				continue
			var tl_w := Vector2(clampf(pcam.x - half_cam.x, 0.0, SimEngine.map_width), clampf(pcam.y - half_cam.y, 0.0, SimEngine.map_height))
			var br_w := Vector2(clampf(pcam.x + half_cam.x, 0.0, SimEngine.map_width), clampf(pcam.y + half_cam.y, 0.0, SimEngine.map_height))
			var tl_m: Vector2 = main.world_to_minimap(tl_w)
			var br_m: Vector2 = main.world_to_minimap(br_w)
			var cam_r := Rect2(tl_m, Vector2(maxf(8.0, br_m.x - tl_m.x), maxf(6.0, br_m.y - tl_m.y)))
			var is_followed: bool = (int(main.replay_follow_player) == cpid)
			var p_col: Color = Color("#69b7ff") if cpid == 1 else Color("#3ee6c5")
			p_col.a = 0.98 if is_followed else 0.72
			draw_rect(cam_r, p_col, false, 2.0 if is_followed else 1.2)
			var tag_bg := Rect2(cam_r.position.x, maxf(mm.position.y, cam_r.position.y - 11.0), 17.0, 11.0)
			draw_rect(tag_bg, Color(0.02, 0.05, 0.09, 0.88), true)
			_text(tag_bg.position + Vector2(2.0, 9.0), "P%d" % cpid, 9, p_col)

	# Camera frustum
	var corners := [Vector2(0, 46), Vector2(1920, 46), Vector2(1920, main.HUD_TOP), Vector2(0, main.HUD_TOP)]
	var poly := PackedVector2Array()
	for c in corners:
		var w: Vector2 = main.screen_to_world(c)
		var mp: Vector2 = main.world_to_minimap(w)
		poly.append(Vector2(clampf(mp.x, mm.position.x, mm.end.x), clampf(mp.y, mm.position.y, mm.end.y)))
	poly.append(poly[0])
	var frustum_col := Color(1, 1, 1, 0.92)
	if int(main.replay_follow_player) == 1:
		frustum_col = Color("#69b7ff")
	elif int(main.replay_follow_player) == 2:
		frustum_col = Color("#3ee6c5")
	draw_polyline(poly, frustum_col, 1.5)

# ---------------------------------------------------------------------------
# Selection panel
# ---------------------------------------------------------------------------
func selection_cells() -> Array:
	var selected: Array = main.selected_tags
	if selected.size() < 2:
		return []
	if selected == _selection_cell_tags:
		var changed := false
		for tag in selected:
			if _selection_cell_types[tag] != str(SimEngine.units.get(tag, {}).get("unit_type", "")):
				changed = true
				break
		if not changed:
			return _selection_cells
	_selection_cell_tags = selected.duplicate()
	_selection_cell_types.clear()
	for tag in selected:
		_selection_cell_types[tag] = str(SimEngine.units.get(tag, {}).get("unit_type", ""))
	var tags: Array = selected.duplicate()
	tags.sort_custom(func(a, b):
		var ta: String = _selection_cell_types[a]
		var tb: String = _selection_cell_types[b]
		return a < b if ta == tb else ta < tb
	)
	var cells: Array = []
	var cols := 14
	for i in range(mini(tags.size(), cols * 2)):
		var rx: float = main.SEL_PANEL.position.x + 16.0 + float(i % cols) * 86.0
		var ry: float = main.SEL_PANEL.position.y + 16.0 + float(i / cols) * 86.0
		cells.append({"tag": tags[i], "rect": Rect2(rx, ry, 80.0, 80.0)})
	_selection_cells = cells
	return _selection_cells

func _draw_selection_panel() -> void:
	var sp: Rect2 = main.SEL_PANEL
	var tags: Array = main.selected_tags
	if tags.is_empty():
		var deposit: Dictionary = main.inspected_deposit()
		if not deposit.is_empty():
			_draw_deposit(deposit, sp)
			return
		_text_r(sp.end.x - 16, sp.end.y - 12, "F1  Controls", 14, Color(C_MUTED.r, C_MUTED.g, C_MUTED.b, 0.7))
		return
	if tags.size() == 1:
		var u: Dictionary = SimEngine.units.get(tags[0], {})
		if not u.is_empty():
			_draw_single(u)
		return
	_draw_multi()

func _draw_deposit(deposit: Dictionary, panel: Rect2) -> void:
	var is_aether: bool = deposit.resource_type == "aether_vent"
	var icon_pos := panel.position + Vector2(56, 65)
	var color := C_AETHER if is_aether else C_CRYSTAL
	if deposit.rich:
		color = Color("#a3e635") if is_aether else C_GOLD
	if is_aether:
		_drop(icon_pos, 24)
	else:
		_gem(icon_pos, 24)
	var title := "Aether Vent" if is_aether else "Crystal Field"
	_text(panel.position + Vector2(108, 58), ("Rich " if deposit.rich else "") + title, 28, color)
	var depleted: bool = not SimEngine.unlimited_resources and deposit.amount <= 0
	var reserves := "Unlimited reserves" if SimEngine.unlimited_resources else ("%d remaining" % deposit.amount if not depleted else "Depleted")
	_text(panel.position + Vector2(108, 96), reserves, 20)
	if not depleted:
		var hint := "Build your faction's extractor to harvest." if is_aether else "Right-click with workers to gather."
		_text(panel.position + Vector2(108, 132), "%d per trip  ·  %s" % [SimEngine.deposit_yield(deposit), hint], 16, C_MUTED)

func _draw_multi() -> void:
	var cells := selection_cells()
	var prim: String = main.primary_type()
	for c in cells:
		var u: Dictionary = SimEngine.units.get(c["tag"], {})
		if u.is_empty():
			continue
		var r: Rect2 = c["rect"]
		_vgrad(r, Color("#252c37"), Color("#141920"))
		var is_prim: bool = str(u["unit_type"]) == prim
		draw_rect(r, C_GOLD if is_prim else C_EDGE, false, 2.0 if is_prim else 1.0)
		var tex := _unit_portrait(u)
		if tex:
			draw_texture_rect(tex, Rect2(r.position + Vector2(4, 2), Vector2(72, 70)), false)
		var queue: Array = u.production_queue
		if (u.owner == main.local_player or (u.is_structure and _is_coop_partner(u.owner))) and not queue.is_empty():
			var badge := Rect2(r.end.x - 24, r.position.y + 4, 20, 20)
			draw_rect(badge, Color("#111923"))
			_text(badge.position + Vector2(0, 15), str(queue.size()), 14, C_GOLD, HORIZONTAL_ALIGNMENT_CENTER, badge.size.x)
			var current: Dictionary = queue.front()
			_bar(Rect2(r.position.x + 4, r.position.y + 4, r.size.x - 34, 4), current.progress / maxf(0.1, current.total_time), C_GOLD)
		var ratio := clampf(u["hp"] / maxf(1.0, u["max_hp"]), 0.0, 1.0)
		var col := Color("#4ade80") if ratio > 0.5 else (Color("#f5b941") if ratio > 0.25 else Color("#ef4444"))
		if u["max_shields"] > 0.0:
			_bar(Rect2(r.position.x + 4, r.end.y - 11, r.size.x - 8, 3), clampf(u["shields"] / u["max_shields"], 0.0, 1.0), Color("#5ab8f5"))
		_bar(Rect2(r.position.x + 4, r.end.y - 7, r.size.x - 8, 4), ratio, col)
	if main.selected_tags.size() > cells.size():
		_text_r(main.SEL_PANEL.end.x - 14, main.SEL_PANEL.end.y - 14, "+%d more" % (main.selected_tags.size() - cells.size()), 15, C_MUTED)

func _order_label(u: Dictionary) -> String:
	if u["orders"].is_empty():
		return "Engaging" if u.attack_state != "idle" else "Idle"
	var active: Dictionary = u.orders.front()
	if active.get("waiting_for_route", false):
		return "Waiting for route"
	match str(active.type):
		"move": return "Moving"
		"attack_move": return "Attack-moving"
		"patrol": return "Patrolling"
		"follow": return "Following"
		"enter_bunker": return "Entering bunker"
		"attack_target": return "Attacking"
		"force_attack": return "Force-firing"
		"harvest": return "Gathering"
		"extract_canister": return "Extracting gas canister"
		"deliver_canister": return "Returning gas canister"
		"return_cargo": return "Returning cargo"
		"build": return "Constructing"
		"repair": return "Repairing"
		"restore_vitals": return "Treating wounds" if u.support_target_tag > 0 else "Approaching wounded ally"
		"inject_brood": return "Approaching Brood Nest"
		"hold_position": return "Holding position"
		"unload_transport": return "Deploying troops"
	return "Active"

func _production_rect(index: int) -> Rect2:
	return Rect2(main.SEL_PANEL.position + Vector2(600.0 + index * 72.0, 42.0), Vector2(66, 66))

func production_slot_at(position: Vector2, count: int) -> int:
	for index in range(mini(count, 5)):
		if _production_rect(index).has_point(position):
			return index
	return -1

func _reactor_lane_rect(lane: int) -> Rect2:
	return Rect2(main.SEL_PANEL.position + Vector2(664.0, 42.0 + lane * 52.0), Vector2(46, 46))

func _reactor_has_second_job(queue: Array, active_slots: int) -> bool:
	return queue.size() > 1 and (active_slots > 1 or queue[1].progress > 0.0)

func _reactor_job_rect(index: int, second_job: bool) -> Rect2:
	var lane_count := 2 if second_job else 1
	if index < lane_count:
		return _reactor_lane_rect(index)
	return Rect2(main.SEL_PANEL.position + Vector2(830.0 + (index - lane_count) * 52.0, 42.0), Vector2(46, 46))

func production_job_at(position: Vector2, producer: Dictionary) -> int:
	var queue: Array = producer.production_queue
	if not SimEngine.has_fabrication_module(producer):
		return production_slot_at(position, queue.size())
	var second_job := _reactor_has_second_job(queue, SimEngine.active_production_slots(producer))
	for index in range(queue.size()):
		if _reactor_job_rect(index, second_job).has_point(position):
			return index
	return -1

func _draw_production_job(rect: Rect2, job: Dictionary, active: bool) -> void:
	_vgrad(rect, Color("#252c37"), Color("#12161c"))
	draw_rect(rect, C_EDGE if job.is_empty() else C_EDGE_HI, false, 1.0)
	if job.is_empty():
		return
	if job.has("upgrade"):
		_glyph("upgrade_hub" if job.upgrade == "hub_operations" else "research_" + job.upgrade, rect)
		if job.upgrade != "hub_operations":
			_text_r(rect.end.x - 5, rect.position.y + 16, str(job.level), 14, C_GOLD)
	else:
		var portrait := _icon_for(str(job.unit_type))
		if portrait:
			draw_texture_rect(portrait, rect.grow(-3.0), false)
	if not job.get("supply_blocked", false) and (active or float(job.progress) > 0.0):
		var progress := clampf(float(job.progress) / maxf(0.1, float(job.total_time)), 0.0, 1.0)
		var bar_height := roundf(rect.size.y / 11.0)
		_bar(Rect2(rect.position.x, rect.end.y + bar_height * 0.5, rect.size.x, bar_height), progress, Color("#e5e7eb") if active else C_MUTED)

func _draw_reactor_production(queue: Array, active_slots: int) -> void:
	var second_job := _reactor_has_second_job(queue, active_slots)
	var lane_jobs := 2 if second_job else mini(1, queue.size())
	for lane in range(2):
		var rect := _reactor_lane_rect(lane)
		_text(rect.position + Vector2(-64.0, 28.0), "Lane %d" % (lane + 1), 15, C_MUTED)
		var job: Dictionary = queue[lane] if lane < lane_jobs else {}
		_draw_production_job(rect, job, lane < active_slots)
	if queue.size() > lane_jobs:
		var first := _reactor_job_rect(lane_jobs, second_job)
		_text(first.position + Vector2(-72.0, 28.0), "Queued", 15, C_MUTED)
	for index in range(lane_jobs, queue.size()):
		_draw_production_job(_reactor_job_rect(index, second_job), queue[index], false)

func _is_coop_partner(owner: int) -> bool:
	return SimEngine.is_coop() and main.local_player in [1, 2] and owner in [1, 2] and owner != main.local_player

func _combat_number(value: float) -> String:
	return ("%.2f" % value).rstrip("0").trim_suffix(".")

func _combat_value(base: float, bonus: float, hits: int = 1) -> String:
	var value := "%s +%s" % [_combat_number(base), _combat_number(bonus)]
	return "(%s) ×%d" % [value, hits] if hits > 1 else value

func _unit_combat_stats(unit: Dictionary, definition: Dictionary) -> Dictionary:
	var weapon: Dictionary = {} if unit.unit_type == "field_bunker" else unit.get("campaign_weapon", definition.get("weapon", {}))
	var damage_weapon := weapon
	if weapon.get("carrier_launch", false):
		damage_weapon = RTSData.get_unit_def("pursuit_fighter").weapon
	damage_weapon = SimEngine._mercenary_weapon(unit, damage_weapon)
	var weapon_level := SimEngine.unit_upgrade_level(unit, "weapons")
	var armor_level := SimEngine.unit_upgrade_level(unit, "armor", false)
	var armor_refit := float(unit.get("armor_refit_bonus", 0.0))
	var armor_bonus := SimEngine.unit_upgrade_level(unit, "armor") + armor_refit
	var damage := float(damage_weapon.get("damage", 0.0))
	var damage_bonus := weapon_level * float(damage_weapon.get("damage_per_upgrade", 1.0))
	var hits := SimEngine.weapon_hit_count(unit, damage_weapon)
	var attack := ["Attack", "—"]
	if not weapon.is_empty():
		var label := "Fighter" if weapon.get("carrier_launch", false) else "Attack"
		attack = ["%s · Lv %d" % [label, weapon_level], _combat_value(damage, damage_bonus, hits)]
	var air_attack := ""
	if definition.has("air_weapon") and not unit.has("campaign_weapon"):
		var air := SimEngine._mercenary_weapon(unit, definition.air_weapon)
		air_attack = "Air attack · Lv %d   %s" % [weapon_level, _combat_value(float(air.damage),
			weapon_level * float(air.get("damage_per_upgrade", 1.0)), SimEngine.weapon_hit_count(unit, air))]
	return {"weapon": weapon, "weapon_level": weapon_level, "attack": attack,
		"armor": ["Armor · Lv %d" % armor_level, _combat_value(float(unit.armor) - armor_refit, armor_bonus)],
		"air_attack": air_attack, "dps": (damage + damage_bonus) * hits / maxf(0.1, float(damage_weapon.get("period", 1.0)))}

func _draw_single(u: Dictionary) -> void:
	var sp: Rect2 = main.SEL_PANEL
	var def := SimEngine.unit_definition_for(u.unit_type, u.owner)
	var is_own: bool = u["owner"] == main.local_player and main.observer_player < 0
	var can_inspect: bool = is_own or (main.observer_player >= 0 and int(u["owner"]) in [1, 2])
	var is_partner := _is_coop_partner(u.owner)
	var can_inspect_production: bool = can_inspect or (is_partner and u.is_structure)
	var passive_ally: bool = is_own and (u.get("campaign_ally", false) or u.get("campaign_autonomous", false))
	var reactor := can_inspect_production and SimEngine.has_fabrication_module(u)
	var show_garrison: bool = can_inspect and u.unit_type == "field_bunker" and u.build_progress >= 1.0
	var pcol := Color("#38bdf8") if passive_ally else RTSData.get_player_color(int(u["owner"]))

	# Portrait
	var pr := Rect2(sp.position + Vector2(16, 16), Vector2(160, 160))
	_vgrad(pr, Color("#2b3340"), Color("#10141a"))
	var tex := _unit_portrait(u)
	if tex:
		draw_texture_rect(tex, pr.grow(-4.0), false)
	draw_rect(pr, pcol, false, 3.0)
	draw_rect(pr.grow(1.0), Color(0, 0, 0, 0.8), false, 1.0)
	if int(u["kills"]) > 0:
		_text(Vector2(pr.position.x, pr.end.y + 22), "Kills  %d" % int(u["kills"]), 16, C_MUTED)

	var x0 := pr.end.x + 20.0
	var y0 := sp.position.y + 20.0
	var rx := sp.position.x + 600.0
	_text(Vector2(x0, y0 + 20), _elided_text(str(u["name"]), rx - x0 - 16.0, 28), 28, C_TEXT)
	var attrs: Array = u["attributes"]
	var sub := RTSData.get_faction_name(str(u["faction"]))
	if not attrs.is_empty():
		sub += "  ·  " + "  ·  ".join(PackedStringArray(attrs))
	if RTSCoop.watching_ai and int(u["owner"]) in [1, 2]:
		sub = "AI Commander %d  ·  %s" % [int(u["owner"]), sub]
	elif passive_ally or is_partner:
		sub = "Ally  ·  " + sub
	elif not is_own and u.owner != 0 and SimEngine.is_hostile(main.local_player, u.owner):
		sub = "Enemy  ·  " + sub
	var sub_width := rx - x0 - 12.0
	var sub_size := clampi(floori(15.0 * sub_width / maxf(sub_width, _text_w(sub, 15))), 11, 15)
	_text(Vector2(x0, y0 + 48), _elided_text(sub, sub_width, sub_size), sub_size, C_MUTED)

	# Health / shield bars
	var by := y0 + 52.0
	if u["max_shields"] > 0.0:
		_bar(Rect2(x0, by, 360, 15), clampf(u["shields"] / u["max_shields"], 0.0, 1.0), Color("#4fa8f0"), "Shield  %d / %d" % [int(ceil(u["shields"])), int(u["max_shields"])])
		by += 17.0
	var ratio := clampf(u["hp"] / maxf(1.0, u["max_hp"]), 0.0, 1.0)
	var hcol := Color("#3fcf6a") if ratio > 0.5 else (Color("#f0b232") if ratio > 0.25 else Color("#ee4b3f"))
	_bar(Rect2(x0, by, 360, 15), ratio, hcol, "Health  %d / %d" % [int(ceil(u["hp"])), int(u["max_hp"])])
	var energy_limit := float(u.get("support", {}).get("max_energy", u.get("energy_profile", {}).get("max", 0.0)))
	if u.unit_type in ["colony_hub", "heartstone"]:
		energy_limit = SimEngine.HUB_ENERGY_MAX
	elif u.unit_type == "skirmisher":
		energy_limit = SimEngine.CLOAK_ENERGY_MAX
	if can_inspect and energy_limit > 0.0:
		by += 17.0
		_bar(Rect2(x0, by, 360, 15), u.energy / energy_limit, Color("#6d8fe3"), "Energy  %d / %d" % [int(u.energy), int(energy_limit)])
	by += 26.0

	# Stats: two columns, labels muted, values bright
	var combat := _unit_combat_stats(u, def)
	var wpn: Dictionary = combat.weapon
	var col_a: Array = [combat.attack, combat.armor]
	var col_b: Array = []
	if wpn.get("carrier_launch", false):
		col_a.append(["Fighters", "%d / 8" % SimEngine.carrier_fighter_count(u)])
		col_b.append(["Range", "%.1f" % SimEngine.weapon_range_against(u)])
	elif not wpn.is_empty():
		col_b.append(["DPS", "%.1f" % combat.dps])
		col_a.append(["Range", "%.1f" % SimEngine.weapon_range_against(u)])
	if float(def.get("speed", 0.0)) > 0.0 or u.flight_height > 0.0:
		if u.has("living_ground_speed_bonus"):
			_speed_region = Rect2(x0 + 193.0, by - 11.0 + float(col_b.size()) * 27.0, 122.0, 28.0)
		col_b.append(["Speed", "%.1f" % (0.0 if u.is_immobile else SimEngine.effective_move_speed(u))])
	if u.detection_radius > 0.0:
		col_b.append(["Detect", "%.1f" % u.detection_radius])
	for i in range(col_a.size()):
		var py := by + 8.0 + float(i) * 27.0
		_text(Vector2(x0, py), str(col_a[i][0]), 15, C_MUTED)
		var value: String = col_a[i][1]
		var size := clampi(floori(17.0 * 94.0 / maxf(94.0, _text_w(value, 17))), 12, 17)
		_text(Vector2(x0 + 100.0, py), value, size, C_TEXT)
	for i in range(col_b.size()):
		var py2 := by + 8.0 + float(i) * 27.0
		_text(Vector2(x0 + 200.0, py2), str(col_b[i][0]), 15, C_MUTED)
		_text(Vector2(x0 + 258.0, py2), str(col_b[i][1]), 17, C_TEXT)
	# Right column: production, status, blurb
	var ry := sp.position.y + 22.0
	var building: bool = u["is_structure"] and float(u["build_progress"]) < 1.0
	if building:
		_text(Vector2(rx, ry + 14), "Under construction", 18, C_TEXT)
		if can_inspect_production and not u.get("auto_summon", false):
			var builder := SimEngine.construction_builder(u)
			var status := "Needs a builder" if builder.is_empty() else "Assigned builder: %s" % builder.name
			_text(Vector2(rx + 177, ry + 14), status, 15, C_GOLD if builder.is_empty() else C_MUTED)
		_bar(Rect2(rx, ry + 24, 420, 18), float(u["build_progress"]), C_GOLD, "%d%%" % int(float(u["build_progress"]) * 100.0))
		ry += 62.0
	elif u.has("transit_finish"):
		_text(Vector2(rx, ry + 14), "Deploying", 18, C_TEXT)
		var remaining := float(maxi(0, int(u.transit_finish) - SimEngine.tick)) * SimEngine.TICK_DT
		_bar(Rect2(rx, ry + 24, 420, 18), float(u.build_progress), Color("#b093ff"), "%.1fs" % remaining)
		ry += 62.0
	elif show_garrison:
		var passengers: Array = u.get("passengers", [])
		var capacity: int = def.transport_capacity
		var label := "Garrison  %d / %d" % [passengers.size(), capacity]
		if u.has("salvage_finish"):
			label += "  ·  Salvaging %.1fs" % (maxi(0, int(u.salvage_finish) - SimEngine.tick) * SimEngine.TICK_DT)
		if SimEngine.ladder_rules:
			label = "Garrison  %d troops  ·  %d / %d slots" % [passengers.size(), SimEngine.transport_slots_used(u), capacity]
		_text(Vector2(rx, ry + 12), label, 17, C_TEXT)
		if is_own and not passengers.is_empty() and not u.has("salvage_finish"):
			_text(Vector2(rx + 260.0, ry + 12), "Click a portrait to unload", 15, C_MUTED)
		for i in range(capacity):
			var slot := _production_rect(i)
			_vgrad(slot, Color("#252c37"), Color("#12161c"))
			draw_rect(slot, C_EDGE_HI if i < passengers.size() else C_EDGE, false, 1.0)
			if i < passengers.size():
				var portrait := _icon_for(passengers[i].unit_type)
				if portrait:
					draw_texture_rect(portrait, slot.grow(-3.0), false)
		ry += 78.0
	elif can_inspect_production and (not def.get("trains", []).is_empty() or not u.production_queue.is_empty() or u.unit_type in ["field_armory", "vehicle_armory", "ignition_core", "specter_academy",
			"concord_core", "twilight_array", "prism_forge", "robotics_annex", "transit_waystone", "canticle_archive", "veil_sanctum",
			"research_module", "spine_den", "adaptation_chamber", "carapace_cavern", "infestation_pit", "blight_spire"]):
		_text(Vector2(rx, ry + 12), "Production" if not def.get("trains", []).is_empty() or u.unit_type == "transit_waystone" else "Research", 15, C_MUTED)
		var queue: Array = u["production_queue"]
		var timers: Array[String] = []
		var boost := SimEngine.production_boost_ticks(u)
		if boost > 0:
			timers.append("Boost %.1fs" % (boost * SimEngine.TICK_DT))
		if u.unit_type == "heartstone" and SimEngine.ladder_rules:
			var cooldown := SimEngine.energy_recharge_ticks(u.owner)
			if cooldown > 0:
				timers.append("Recharge %.1fs" % (cooldown * SimEngine.TICK_DT))
		if u.has("transit_morph"):
			timers.append("Transforming %.1fs" % (int(u.transit_morph.ticks) * SimEngine.TICK_DT))
		elif u.unit_type == "transit_waystone":
			var charge := float(u.get("transit_charge", 0.0))
			timers.append("Deploy %.1fs" % charge if charge > 0.0 else "Deploy ready")
		if u.unit_type == "waystone" and SimEngine.players[u.owner].get("fast_deployment", false):
			var cooldown := SimEngine.fast_deployment_ticks(u)
			if cooldown > 0:
				timers.append("Deploy %.1fs" % (cooldown * SimEngine.TICK_DT))
			elif not queue.is_empty() and queue[0].has("deployment_pos"):
				timers.append("Deployment set")
			elif SimEngine.fast_deployment_block_reason(u).is_empty():
				timers.append("Deploy ready")
		if not timers.is_empty():
			_text_r(sp.end.x - 16.0, ry + 12, " · ".join(timers), 15, Color("#b093ff"))
		var brood := SimEngine.uses_brood_slots(u)
		var active_slots := SimEngine.active_production_slots(u)
		var exit_blocked := queue.any(func(item): return item.has("exit_retry_tick"))
		var supply_blocked := queue.any(func(item): return item.get("supply_blocked", false))
		if SimEngine.tick < int(u.get("contaminated_until", 0)):
			_text(Vector2(rx + 100.0, ry + 12), "Contaminated  ·  Production paused", 15, C_RED)
		elif u.flight_height > 0.0:
			_text(Vector2(rx + 100.0, ry + 12), "Airborne  ·  Production paused", 15, C_GOLD)
		elif SimEngine.attachment_under_construction(u):
			_text(Vector2(rx + 100.0, ry + 12), "Building attachment  ·  Production paused", 15, C_GOLD)
		elif brood:
			var brood_label := "Larvae" if SimEngine.ladder_rules else "Brood slots"
			_text(Vector2(rx + 100.0, ry + 12), "%s  %d/%d" % [brood_label, u.brood_slots, SimEngine.brood_slot_cap()], 15, C_GOLD)
			var clutch := SimEngine.brood_inject_remaining(u)
			if supply_blocked:
				_text(Vector2(rx + 235.0, ry + 12), "Waiting for supply", 15, C_GOLD)
			elif exit_blocked:
				_text(Vector2(rx + 235.0, ry + 12), "Exit blocked", 15, C_GOLD)
			if clutch > 0.0:
				_text(Vector2(rx + (380.0 if supply_blocked else (348.0 if exit_blocked else 235.0)), ry + 12), "Clutch  %.1fs" % clutch, 15, C_GOLD)
		elif SimEngine.requires_power(u.unit_type) and not SimEngine.is_powered(u.owner, u.pos):
			_text(Vector2(rx + 100.0, ry + 12), "Unpowered  ·  Production paused", 15, C_RED)
		elif supply_blocked:
			_text(Vector2(rx + 100.0, ry + 12), "Waiting for supply", 15, C_GOLD)
		elif active_slots == 0 and not queue.is_empty() and queue[0].has("requires_attachment"):
			_text(Vector2(rx + 100.0, ry + 12), "Research paused  ·  Module required", 15, C_RED)
		elif exit_blocked:
			_text(Vector2(rx + 100.0, ry + 12), "Exit blocked", 15, C_GOLD)
		elif active_slots > 1 and not reactor:
			_text(Vector2(rx + 100.0, ry + 12), "Two lines active" + ("  ·  Click a slot to cancel" if is_own else ""), 15, C_GOLD)
		elif active_slots < 2 and queue.size() > 1 and queue[1].progress > 0.0:
			_text(Vector2(rx + 100.0, ry + 12), "Second job paused", 15, C_GOLD)
		elif not queue.is_empty():
			if is_own:
				_text(Vector2(rx + 100.0, ry + 12), "Click a slot to cancel and refund", 15, C_MUTED)
			else:
				var q_unit_id := str(queue[0].get("unit_type", queue[0].get("upgrade", "")))
				var q_name := str(RTSData.get_unit_def(q_unit_id).get("name", q_unit_id.capitalize()))
				_text(Vector2(rx + 100.0, ry + 12), "Queued: %s" % q_name, 15, C_MUTED)
		if reactor:
			_draw_reactor_production(queue, active_slots)
			ry += 124.0
		else:
			for i in range(5):
				_draw_production_job(_production_rect(i), queue[i] if i < queue.size() else {}, i < active_slots)
			ry += 98.0
	else:
		ry += 4.0

	var status: Array = []
	if passive_ally:
		status.append("Allied  ·  Autonomous")
	if is_own and u.get("hold_fire", false):
		status.append("Holding fire")
	if u.get("cloaked", false):
		status.append("Cloaked")
	if SimEngine.systems_jammed(u):
		status.append("Systems jammed %.1fs" % ((int(u.systems_jammed_until) - SimEngine.tick) * SimEngine.TICK_DT))
	if int(u.get("armor_breaker_until", 0)) > SimEngine.tick:
		status.append("Armor −2 for %.1fs" % ((int(u.armor_breaker_until) - SimEngine.tick) * SimEngine.TICK_DT))
	if int(u.get("stasis_until", 0)) > SimEngine.tick:
		status.append("In stasis %.1fs" % ((int(u.stasis_until) - SimEngine.tick) * SimEngine.TICK_DT))
	elif int(u.get("vaelis_stun_until", 0)) > SimEngine.tick:
		status.append("Stunned %.1fs" % ((int(u.vaelis_stun_until) - SimEngine.tick) * SimEngine.TICK_DT))
	if u.has("expires_tick"):
		var label := "Flight time %.0fs" if u.unit_type == "farsight_wisp" else "Deployment ends in %.0fs"
		status.append(label % ceilf(maxi(0, int(u.expires_tick) - SimEngine.tick) * SimEngine.TICK_DT))
	if u.has("howitzer_transition"):
		var action := "Packing up" if SimEngine.howitzer_mobilizing(u) else "Deploying"
		var remaining := maxi(0, int(u.howitzer_transition.finish) - SimEngine.tick)
		status.append("%s %.1fs" % [action, remaining * SimEngine.TICK_DT])
	if u.has("fighter_mode_until"):
		status.append("%s %.1fs" % ["Landing" if u.flight_height > 0.0 else "Taking off", maxf(0.0, (u.fighter_mode_until - SimEngine.tick) * SimEngine.TICK_DT)])
	elif u.unit_type in ["kestrel_interceptor", "kestrel_assault"]:
		status.append("Interceptor Mode · Air only" if u.flight_height > 0.0 else "Assault Mode · Ground only")
	if u.has("flight_transition"):
		var transition: Dictionary = u.flight_transition
		var label: String = {"lift": "Taking off", "land": "Landing", "abort": "Climbing away"}[transition.kind]
		status.append("%s %.1fs" % [label, (transition.end - SimEngine.tick) * SimEngine.TICK_DT])
	if u.has("silo_transition"):
		var transition: Dictionary = u.silo_transition
		status.append("%s %.1fs" % ["Raising" if transition.raising else "Lowering", (transition.finish - SimEngine.tick) * SimEngine.TICK_DT])
	elif int(u.get("silo_ready_tick", 0)) > SimEngine.tick:
		status.append("Silo ready in %.1fs" % ((u.silo_ready_tick - SimEngine.tick) * SimEngine.TICK_DT))
	if u.has("carapace_morph_until"):
		status.append("Evolving %.1fs" % ((u.carapace_morph_until - SimEngine.tick) * SimEngine.TICK_DT))
	if u.has("sporeburst_morph_until"):
		status.append("Evolving %.1fs" % ((u.sporeburst_morph_until - SimEngine.tick) * SimEngine.TICK_DT))
	if is_own and u.unit_type != "field_bunker" and def.has("transport_capacity"):
		status.append("Cargo %d / %d" % [SimEngine.transport_slots_used(u), def.transport_capacity])
	if is_own and not building and SimEngine._is_brood_tunnel_endpoint(u):
		status.append("%d in shared tunnel cargo" % SimEngine.brood_tunnel_cargo_count(u))
	elif is_own and u.unit_type == "tunnel_mouth" and not building:
		var partner := SimEngine.linked_tunnel(u)
		var entrance := u if u.has("tunnel_arrival") else partner
		if entrance.has("tunnel_arrival"):
			var ticks := int(entrance.tunnel_arrival) - SimEngine.tick
			var remaining := "%.1fs" % (ticks * SimEngine.TICK_DT) if ticks > 0 else "Exit blocked"
			status.append("%d in transit  ·  %s" % [entrance.passengers.size(), remaining])
		else:
			status.append("Unlinked" if partner.is_empty() else "Linked  ·  Six troop capacity")
	if is_own and not u.is_structure and int(def.get("supply_provided", 0)) > 0:
		status.append("Provides %d supply" % int(def.supply_provided))
	if is_own and u.unit_type == "lumen_carrier":
		var field_time := SimEngine.carrier_power_ticks(u) * SimEngine.TICK_DT
		var rearm_time := SimEngine.carrier_rearm_ticks(u) * SimEngine.TICK_DT
		if u.has("power_field_transition"):
			status.append("Transforming %.1fs" % ((int(u.power_field_transition.finish) - SimEngine.tick) * SimEngine.TICK_DT))
		elif u.get("carrier_anchored", false):
			status.append("Anchored  ·  Fast deployment field active")
		elif field_time > 0.0:
			status.append("Anchored  ·  Power field %.1fs" % field_time)
		elif rearm_time > 0.0:
			status.append("Mobile  ·  Field recharges %.1fs" % rearm_time)
		else:
			status.append("Mobile  ·  Field ready")
	if is_own and u.unit_type == "farsight_wisp" and SimEngine.ladder_rules:
		status.append("Surveillance  ·  Revealed" if u.is_immobile else "Mobile  ·  Cloaked")
	var shield_armor := SimEngine.unit_upgrade_level(u, "shields")
	if u.max_shields > 0.0 and shield_armor > 0:
		status.append("Shield armor 0 +%d" % shield_armor)
	if u.unit_type == "bastion_walker" and int(u.get("bastion_barrier_until", 0)) > SimEngine.tick:
		status.append("Barrier %d" % ceili(float(u.get("bastion_barrier_hp", 0.0))))
	if u.get("burrowed", false):
		status.append("Burrowed")
	if is_own and u.unit_type == "workshop" and not building:
		var upgrades: Dictionary = SimEngine.players[u.owner].upgrades
		status.append("Weapons %d/%d   ·   Armor %d/%d" % [upgrades.weapons, SimEngine.MAX_UPGRADE_LEVEL, upgrades.armor, SimEngine.MAX_UPGRADE_LEVEL])
	if can_inspect_production and u.has("attachment_tag"):
		var attachment := SimEngine.production_attachment(u, false)
		if not attachment.is_empty():
			var label: String = attachment.name
			if attachment.build_progress < 1.0:
				label += "  %d%%" % int(attachment.build_progress * 100.0)
			status.append(label)
	if is_own and def.has("attachment_for") and not building:
		status.append("Attached" if u.has("attachment_parent_tag") else "Detached")
	if is_own and u.has("support") and not building:
		if u.is_structure:
			if not SimEngine.is_powered(u.owner, u.pos):
				status.append("Unpowered")
			else:
				status.append("Restoring shields" if u.support_target_tag > 0 else "Ready to restore shields")
		elif u.orders.is_empty() and u.support_target_tag > 0:
			status.append("Treating wounds")
	if is_own and not u["is_structure"]:
		if u.has("archon_warp_finish"):
			status.append("Forming  %.1fs" % ((u.archon_warp_finish - SimEngine.tick) * SimEngine.TICK_DT))
		elif u.has("brood_morph"):
			status.append("Morphing  %.1fs" % ((u.brood_morph.finish - SimEngine.tick) * SimEngine.TICK_DT))
		elif not (u.unit_type == "lumen_carrier" and u.is_immobile) and (not u.has("support") or not u.orders.is_empty() or u.support_target_tag == 0):
			status.append(_order_label(u))
		if u.get("auto_repair", false):
			status.append("Auto-repair on")
		if int(u["cargo_amount"]) > 0:
			status.append("Carrying %d %s" % [int(u["cargo_amount"]), str(u["cargo_type"])])
		if float(u["surge_timer"]) > 0.0:
			status.append("Surge  %.0fs" % float(u["surge_timer"]))
		if float(u["phase_cooldown"]) > 0.0:
			status.append("%s  %.0fs" % ["Shadow Stride" if u.unit_type == "duskblade" else "Phase Step", float(u.phase_cooldown)])
		var guardian_ticks := SimEngine.guardian_shield_ticks(u)
		if guardian_ticks > 0:
			status.append("Guardian Shield  %.1fs" % (guardian_ticks * SimEngine.TICK_DT))
	if SimEngine.can_identify_hallucination(main.viewing_player(), u):
		status.append("Hallucination")
	if u["is_structure"] and not building:
		var prov := SimEngine.supply_from(u)
		if prov > 0:
			status.append("Provides  +%d supply" % prov)
		if u.get("salvage_finish", 0) > SimEngine.tick:
			status.append("Salvage  %.1fs" % ((u.salvage_finish - SimEngine.tick) * SimEngine.TICK_DT))
	var detail_width := sp.end.x - rx - 16.0
	var detail_bottom := sp.end.y - 8.0
	ry = _selection_text("  ·  ".join(PackedStringArray(status)), rx, ry + 2.0, detail_width,
		detail_bottom, 16, C_TEXT, 1 if reactor else 2)

	var timing: Dictionary = {} if show_garrison else main.selected_weapon_timing()
	if not timing.is_empty():
		var label := str(timing.state)
		if timing.remaining > 0.0:
			label += "  %.2fs" % timing.remaining
		var color := C_GOLD if timing.state == "Wind-up" else Color("#6d8fe3")
		if ry + 24.0 <= detail_bottom:
			_bar(Rect2(rx, ry + 4.0, minf(275.0, detail_width), 18.0), timing.progress, color, label)
			ry += 28.0
		var domains := "Ground"
		if wpn.get("targets_air", false):
			domains = "Ground and air" if wpn.get("targets_ground", true) else "Air"
		var friendly_splash := float(wpn.get("friendly_splash", 0.0))
		var details := "Targets  %s" % domains
		if friendly_splash > 0.0:
			details += "   ·   Friendly splash  %d%%" % roundi(friendly_splash * 100.0)
		ry = _selection_text(details, rx, ry + 2.0, detail_width, detail_bottom, 15,
			C_GOLD if friendly_splash > 0.0 else C_MUTED)
	if not wpn.is_empty():
		var weapon_label := str(wpn.get("name", ""))
		var bonus: Dictionary = wpn.get("bonus", {})
		var bonus_per_upgrade: Dictionary = wpn.get("bonus_per_upgrade", {})
		for attribute in bonus:
			var amount := float(bonus[attribute]) + int(combat.weapon_level) * float(bonus_per_upgrade.get(attribute, 0.0))
			weapon_label += "   +%s vs %s" % [_combat_number(amount), str(attribute)]
		if float(wpn.get("splash_radius", 0.0)) > 0.0:
			weapon_label += "   splash"
		ry = _selection_text(weapon_label, rx, ry + 2.0, detail_width, detail_bottom, 14, C_MUTED)

	if not combat.air_attack.is_empty():
		ry = _selection_text(combat.air_attack, rx, ry + 2.0, detail_width, detail_bottom, 14, C_TEXT)

	var blurb := str(def.get("blurb", ""))
	if u.unit_type == "mireweaver" and u.has("campaign_weapon"):
		blurb = "Burrows by day and spits acid at ground units after dark. Calls in Blighted Riflemen when a squad approaches."
	if blurb != "":
		_selection_text(blurb, rx, ry + 6.0, detail_width, detail_bottom, 15, C_MUTED, 3)

# ---------------------------------------------------------------------------
# Command card
# ---------------------------------------------------------------------------
func _draw_command_card() -> void:
	var origin: Vector2 = main.CARD_ORIGIN
	var buttons: Array = main.get_card_buttons()
	var button_size: float = main.CARD_BTN if buttons.is_empty() else buttons[0].rect.size.x
	var rows: int = 4 if button_size < main.CARD_BTN else 3
	var step: float = button_size + main.CARD_GAP
	var card_w: float = 5.0 * step - main.CARD_GAP
	var card_h: float = rows * step - main.CARD_GAP
	_frame(Rect2(origin - Vector2(8, 8), Vector2(card_w + 16, card_h + 16)))
	var hover: Vector2 = main.hover_pos()
	var pu: Dictionary = main.primary_unit()
	for i in range(rows * 5):
		var er := Rect2(origin + Vector2(float(i % 5), float(i / 5)) * step, Vector2(button_size, button_size))
		draw_rect(er, Color(0.05, 0.06, 0.08, 0.7))
		draw_rect(er, Color(C_EDGE.r, C_EDGE.g, C_EDGE.b, 0.55), false, 1.0)
	for btn in buttons:
		var r: Rect2 = btn["rect"]
		var dimmed: bool = btn.dimmed
		var pending: bool = main.pending_ability == btn["ability_id"]
		var hov := r.has_point(hover)
		_vgrad(r, Color("#2c3441"), Color("#161b22"))
		var adef: Dictionary = btn["def"]
		var def_id := str(adef.get("unit", adef.get("transit_unit", adef.get("hallucination_unit", adef.get("structure", "")))))
		def_id = str(adef.get("icon_unit", def_id))
		var tex: Texture2D = _icon_for(def_id) if def_id != "" else null
		if tex:
			draw_texture_rect(tex, r.grow(-3.0), false)
		else:
			_glyph(str(btn["ability_id"]), r)
		# cooldown sweep
		var ready_tick: int = pu.get(str(btn.ability_id) + "_ready", 0)
		if ready_tick > SimEngine.tick:
			var cooldown: float = RTSData.get_ability_def(btn.ability_id).get("cooldown_seconds", 210)
			var fraction := clampf(float(ready_tick - SimEngine.tick) / (cooldown * SimEngine.TICK_RATE), 0, 1)
			draw_rect(Rect2(r.position, Vector2(r.size.x, r.size.y * fraction)), Color(0, 0, 0, 0.6))
		if btn.ability_id in ["phase_step", "shadow_stride"] and not pu.is_empty() and float(pu.phase_cooldown) > 0.0:
			var duration := LadderRules.SHADOW_STRIDE_COOLDOWN if btn.ability_id == "shadow_stride" else 7.0
			var f := clampf(float(pu.phase_cooldown) / duration, 0.0, 1.0)
			draw_rect(Rect2(r.position, Vector2(r.size.x, r.size.y * f)), Color(0, 0, 0, 0.6))
		if btn.ability_id == "mirage_transfer" and not pu.is_empty():
			var remaining := SimEngine.mirage_transfer_ticks(pu)
			if remaining > 0:
				var f := float(remaining) / (LadderRules.MIRAGE_SHADE_COOLDOWN * SimEngine.TICK_RATE)
				draw_rect(Rect2(r.position, Vector2(r.size.x, r.size.y * f)), Color(0, 0, 0, 0.6))
		if dimmed:
			draw_rect(r, Color(0.03, 0.04, 0.06, 0.55))
		var border := C_EDGE
		var bw := 1.0
		if hov:
			border = C_EDGE_HI
			bw = 2.0
		if pending:
			border = C_GOLD
			bw = 3.0
		var autocast: String = main.AUTOCAST_COMMANDS.get(btn.ability_id, "")
		var autocast_enabled: bool = not autocast.is_empty() and pu.get(autocast, false)
		if autocast_enabled:
			draw_rect(r.grow(3.0), Color(C_AETHER, 0.3), false, 2.0)
		if not pu.is_empty() and (autocast_enabled or (btn.ability_id == "salvage" and pu.get("salvage_finish", 0) > SimEngine.tick) or (btn.ability_id == "hold_fire" and pu.get("hold_fire", false)) or (btn.ability_id == "phase_cloak" and pu.get("cloaked", false))):
			border = C_AETHER
			bw = 3.0
		draw_rect(r, border, false, bw)
		var hk: String = btn.hotkey
		if hk != "":
			var badge := Rect2(r.position + Vector2(3, 3), Vector2(31 if hk.length() > 1 else 19, 19))
			draw_rect(badge, Color(0, 0, 0, 0.72))
			_text(Vector2(badge.position.x, badge.position.y + 15), hk, 14, C_MUTED if dimmed else C_GOLD, HORIZONTAL_ALIGNMENT_CENTER, badge.size.x)
		if btn.has("squads_left"):
			var badge := Rect2(r.end - Vector2(22, 22), Vector2(19, 19))
			draw_rect(badge, Color(0, 0, 0, 0.72))
			_text(badge.position + Vector2(0, 15), str(btn.squads_left), 14, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, badge.size.x)
			if btn.cooldown_seconds > 0:
				_text(Vector2(r.position.x + 5.0, r.end.y - 7.0), _fmt_time(btn.cooldown_seconds), 14, C_TEXT)

func _glyph(id: String, r: Rect2) -> void:
	var c := r.get_center()
	var u := r.size.x / 64.0
	var col := Color("#dbe4ee")
	var accent := Color("#6fb6ff")
	var P := func(pts: Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		for p in pts:
			out.append(c + Vector2(p[0], p[1]) * u)
		return out
	match id:
		"worker_basic", "worker_advanced":
			var bright := accent if id == "worker_basic" else C_GOLD
			draw_colored_polygon(P.call([[-20, 16], [-20, -4], [0, -17], [20, -4], [20, 16]]), Color("#354c65"))
			draw_polyline(P.call([[-20, 16], [-20, -4], [0, -17], [20, -4], [20, 16], [-20, 16]]), bright, 2.0 * u, true)
			draw_polyline(P.call([[-8, 15], [-8, 1], [8, 1], [8, 15]]), col, 2.0 * u, true)
			if id == "worker_advanced":
				draw_polyline(P.call([[-11, -10], [0, -23], [11, -10]]), bright, 2.0 * u, true)
		"worker_back":
			draw_polyline(P.call([[-5, -15], [-20, 0], [-5, 15]]), col, 4.0 * u, true)
			draw_polyline(P.call([[-19, 0], [18, 0]]), col, 4.0 * u, true)
		"train_pioneer":
			_person(c, 17.0 * u, Color("#f0a24c"))
			draw_arc(c + Vector2(0, -8) * u, 8.0 * u, PI, TAU, 16, col, 3.0 * u, true)
		"move":
			draw_colored_polygon(P.call([[-20, -6], [3, -6], [3, -17], [22, 0], [3, 17], [3, 6], [-20, 6]]), accent)
		"patrol":
			var route := Color("#b9a3ef")
			draw_polyline(P.call([[-19, -7], [19, -7], [10, -16]]), route, 4.0 * u, true)
			draw_polyline(P.call([[19, 7], [-19, 7], [-10, 16]]), route, 4.0 * u, true)
		"stop":
			draw_rect(Rect2(c - Vector2(15, 15) * u, Vector2(30, 30) * u), Color("#e06a5e"))
			draw_rect(Rect2(c - Vector2(15, 15) * u, Vector2(30, 30) * u), Color(0, 0, 0, 0.5), false, 1.0)
		"hold_position":
			draw_colored_polygon(P.call([[-16, -17], [16, -17], [16, 3], [0, 19], [-16, 3]]), Color("#8aa0b8"))
			draw_colored_polygon(P.call([[-10, -11], [10, -11], [10, 1], [0, 12], [-10, 1]]), Color("#3a4a5e"))
		"attack":
			draw_line(c + Vector2(-17, 17) * u, c + Vector2(15, -15) * u, col, 5.0 * u)
			draw_line(c + Vector2(-17, -17) * u, c + Vector2(15, 15) * u, col, 5.0 * u)
			draw_line(c + Vector2(-20, 11) * u, c + Vector2(-11, 20) * u, Color("#e0b24a"), 4.0 * u)
			draw_line(c + Vector2(-20, -11) * u, c + Vector2(-11, -20) * u, Color("#e0b24a"), 4.0 * u)
		"hold_fire":
			draw_arc(c, 18.0 * u, 0.0, TAU, 24, C_RED, 3.0 * u, true)
			draw_line(c - Vector2(13, 13) * u, c + Vector2(13, 13) * u, C_RED, 3.0 * u)
		"phase_cloak", "agent_cloak", "harrier_cloak", "research_agent_cloak", "research_harrier_cloaking":
			draw_arc(c, 18.0 * u, -2.8, 2.8, 24, accent, 3.0 * u, true)
			draw_arc(c, 11.0 * u, 0.8, 5.4, 18, col, 2.0 * u, true)
		"agent_snipe", "vortex_lock", "sentinel_missiles", "sky_defender_mode", "dreadnought_beam", "rapid_salvos":
			var reticle := Color("#ffbd7a")
			draw_arc(c, 13.0 * u, 0.0, TAU, 24, reticle, 2.6 * u, true)
			for direction in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
				draw_line(c + direction * 8.0 * u, c + direction * 19.0 * u, col, 2.2 * u, true)
			draw_circle(c, 2.5 * u, reticle)
		"agent_emp", "systems_jammer", "armor_breaker":
			draw_arc(c, 18.0 * u, 0.0, TAU, 24, C_AETHER, 2.5 * u, true)
			draw_polyline(P.call([[-13, 2], [-7, 2], [-3, -11], [3, 11], [7, -2], [13, -2]]), col, 2.7 * u, true)
		"agent_strike", "train_tactical_charge", "seismic_rams":
			draw_colored_polygon(P.call([[0, -19], [18, 15], [-18, 15]]), Color("#cf673e"))
			draw_line(c + Vector2(0, -8) * u, c + Vector2(0, 3) * u, col, 3.5 * u, true)
			draw_circle(c + Vector2(0, 8) * u, 2.3 * u, col)
		"phase_barrier", "deploy_bastion_turret":
			draw_colored_polygon(P.call([[-17, -10], [0, -17], [17, -10], [17, 10], [0, 17], [-17, 10]]), Color("#315979"))
			draw_polyline(P.call([[-17, -10], [0, -17], [17, -10], [17, 10], [0, 17], [-17, 10], [-17, -10]]), Color("#78dfff"), 2.7 * u, true)
			draw_line(c - Vector2(12, 0) * u, c + Vector2(12, 0) * u, col, 2.6 * u, true)
		"lattice_burst", "research_breacher_shells":
			draw_circle(c, 17.0 * u, Color("#392953"))
			draw_arc(c, 17.0 * u, 0.0, TAU, 32, Color("#c59aff"), 2.2 * u, true)
			draw_polyline(P.call([[5, -12], [-6, 0], [3, 0], [-5, 12]]), Color("#ffd095"), 2.8 * u, true)
		"ridge_charge":
			draw_colored_polygon(P.call([[-11, -5], [-6, -13], [6, -13], [11, -5], [9, 13], [-9, 13]]), Color("#819479"))
			draw_line(c + Vector2(-3, -13) * u, c + Vector2(5, -19) * u, col, 2.7 * u, true)
			draw_line(c + Vector2(-9, 3) * u, c + Vector2(9, 3) * u, Color("#f7b04c"), 3.0 * u, true)
		"research_weapons", "research_concord_ground_weapons", "research_infantry_weapons", "research_vehicle_weapons", \
				"research_ship_weapons", "research_sky_ballistics", "research_precision_tracking", "upgrade_hub":
			draw_polyline(P.call([[-19, 12], [-7, 0], [0, 7], [20, -13]]), C_GOLD, 4.0 * u, true)
			draw_polyline(P.call([[10, -13], [20, -13], [20, -3]]), C_GOLD, 4.0 * u, true)
		"research_armor", "research_concord_ground_armor", "research_infantry_armor", "research_vehicle_plating", \
				"research_reinforced_structure_armor", "research_combat_shields", "research_torch_suit":
			draw_colored_polygon(P.call([[-16, -16], [16, -16], [16, 5], [0, 20], [-16, 5]]), Color("#6688b7"))
			draw_polyline(P.call([[-8, 1], [-2, 7], [9, -6]]), col, 3.0 * u, true)
		"research_infernal_catalyst":
			draw_colored_polygon(P.call([[2, -22], [10, -11], [8, -4], [15, -8], [19, 3],
				[15, 13], [7, 20], [-7, 20], [-16, 12], [-19, 2], [-14, -9], [-9, -2]]), Color("#ff884a"))
			draw_colored_polygon(P.call([[2, -5], [5, 4], [10, 8], [7, 15], [0, 17],
				[-7, 14], [-9, 8], [-4, 4]]), Color("#ffe19a"))
		"research_smart_servos":
			draw_polyline(P.call([[-14, 14], [13, -13]]), col, 6.0 * u, true)
			draw_colored_polygon(P.call([[-11, 3], [0, -8], [8, 0], [-3, 11]]), Color("#447cb0"))
			draw_polyline(P.call([[-11, 3], [0, -8], [8, 0], [-3, 11], [-11, 3]]), accent, 2.5 * u, true)
			for joint in [Vector2(-15, 15), Vector2(14, -14)]:
				draw_circle(c + joint * u, 6.5 * u, accent)
				draw_circle(c + joint * u, 3.0 * u, Color("#243b54"))
		"research_drilling_claws":
			draw_colored_polygon(P.call([[-17, -11], [-10, -16], [11, -16], [17, -10], [14, -2], [-15, -2]]), Color("#876544"))
			for x in [-12, 0, 12]:
				draw_colored_polygon(P.call([[x - 5, -7], [x + 5, -7], [x + 4, 4], [x - 3, 17], [x - 5, 5]]), C_GOLD)
			draw_polyline(P.call([[-19, 13], [-10, 19], [0, 16], [10, 19], [19, 13]]), Color("#ad9a81"), 2.3 * u, true)
		"research_mag_accelerator":
			var coil := Color("#c59aff")
			draw_polyline(P.call([[-18, -10], [-12, -14], [8, -14], [14, -8]]), coil, 2.8 * u, true)
			draw_polyline(P.call([[-18, 10], [-12, 14], [8, 14], [14, 8]]), coil, 2.8 * u, true)
			for x in [-11, -4, 3]:
				draw_line(c + Vector2(x, -14) * u, c + Vector2(x, -7) * u, coil, 2.0 * u, true)
				draw_line(c + Vector2(x, 14) * u, c + Vector2(x, 7) * u, coil, 2.0 * u, true)
			draw_colored_polygon(P.call([[-16, -3], [9, -3], [9, -6], [21, 0], [9, 6], [9, 3], [-16, 3]]), col)
		"research_concord_shields", "bastion_barrier", "guardian_shield":
			var cyan := Color("#89eaff")
			draw_arc(c, 19.0 * u, 0.0, TAU, 24, cyan, 2.6 * u, true)
			draw_colored_polygon(P.call([[0, -11], [10, -4], [7, 9], [0, 13], [-7, 9], [-10, -4]]), cyan)
		"morph_carapace", "morph_rupture_crawler", "shroud_carapace":
			draw_colored_polygon(P.call([[-17, -14], [17, -14], [14, 8], [0, 19], [-14, 8]]), Color("#985987"))
			draw_polyline(P.call([[-10, 5], [0, -8], [10, 5]]), C_GOLD, 3.0 * u, true)
		"spiked_shells":
			draw_colored_polygon(P.call([[-18, -8], [-18, -19], [-8, -13], [0, -22], [8, -13], [18, -19], [18, -8], [13, 8], [0, 19], [-13, 8]]), Color("#b27c5f"))
			draw_polyline(P.call([[-12, 0], [0, 9], [12, 0]]), Color("#ffd39a"), 3.0 * u, true)
		"fractured_deposits":
			_gem(c, 19.0 * u)
			draw_polyline(P.call([[3, -15], [-6, -3], [5, -1], [-3, 15]]), Color("#122c32"), 4.0 * u, true)
		"twin_sieges":
			for x in [-11.0, 7.0]:
				draw_rect(Rect2(c + Vector2(x - 6, 0) * u, Vector2(16, 13) * u), Color("#a47b69"))
				draw_line(c + Vector2(x, 2) * u, c + Vector2(x + 7, -14) * u, Color("#ffd39a"), 4.0 * u, true)
		"cancel_carapace_morph", "cancel_sporeburst_morph", "cancel_mirage_transfer", "cancel_rupture_morph":
			draw_line(c - Vector2(12, 12) * u, c + Vector2(12, 12) * u, C_RED, 4.0 * u, true)
			draw_line(c + Vector2(-12, 12) * u, c + Vector2(12, -12) * u, C_RED, 4.0 * u, true)
		"harvest", "deploy_prospector":
			_gem(c, 17.0 * u)
		"return_cargo":
			_gem(c + Vector2(5, -3) * u, 12.0 * u)
			draw_polyline(P.call([[19, 15], [-19, 15], [-11, 7]]), accent, 3.0 * u, true)
		"corrosive_miasma", "caustic_barrage":
			draw_arc(c, 17.0 * u, 0.0, TAU, 28, Color("#bcf264"), 2.7 * u, true)
			for offset in [Vector2(-7, 5), Vector2(1, -6), Vector2(8, 7)]:
				draw_circle(c + offset * u, 3.0 * u, Color("#e8c27a"))
		"rift_nova_cast", "mirage_transfer", "research_resonant_glaives", "canticle_storm", "research_canticle_storm", "scribe_feedback", "merge_archon":
			draw_arc(c, 18.0 * u, 0.0, TAU, 24, Color("#cf84ff"), 2.8 * u, true)
			draw_circle(c, 8.0 * u, Color("#f6beff"))
		"link_tunnel", "send_tunnel_squad":
			draw_arc(c - Vector2(12, 0) * u, 8 * u, 0, TAU, 14, Color("#a3d270"), 2.4 * u, true)
			draw_arc(c + Vector2(12, 0) * u, 8 * u, 0, TAU, 14, Color("#a3d270"), 2.4 * u, true)
			draw_line(c - Vector2(5, 0) * u, c + Vector2(5, 0) * u, col, 3.2 * u)
		"load_transport", "unload_transport", "unload_bunker", "fighter_assault", "fighter_intercept", "sky_fighter_mode", \
				"cinder_guard_mode", "cinder_runner_mode", "atlas_precision_mode", "atlas_airburst_mode":
			var direction := -1.0 if id in ["load_transport", "fighter_intercept", "sky_fighter_mode", "cinder_runner_mode", "atlas_airburst_mode"] else 1.0
			draw_rect(Rect2(c - Vector2(16, 16) * u, Vector2(32, 14) * u), accent, false, 3.0 * u)
			draw_line(c + Vector2(0, 7 - 10 * direction) * u, c + Vector2(0, 7 + 10 * direction) * u, col, 3.0 * u)
			draw_polyline(P.call([[-7, 7 + 3 * direction], [0, 7 + 10 * direction], [7, 7 + 3 * direction]]), col, 3.0 * u, true)
		"restore_vitals", "restore_aegis", "living_carapace", "research_medic_injector", "research_breacher_foam":
			draw_rect(Rect2(c - Vector2(6, 18) * u, Vector2(12, 36) * u), Color("#a6f2ba"))
			draw_rect(Rect2(c - Vector2(18, 6) * u, Vector2(36, 12) * u), Color("#a6f2ba"))
		"inject_brood", "deeper_nests":
			draw_circle(c + Vector2(-8, 5) * u, 7 * u, accent)
			draw_circle(c + Vector2(8, 5) * u, 7 * u, accent)
			draw_circle(c - Vector2(0, 8) * u, 8 * u, col)
		"burrow", "surface", "mine_burrow", "mine_surface", "underpass":
			var direction := 1.0 if id in ["burrow", "mine_burrow", "underpass"] else -1.0
			draw_line(c - Vector2(17, -13) * u, c + Vector2(17, 13) * u, accent, 3.0 * u)
			draw_polyline(P.call([[-9, 2 * direction], [0, 10 * direction], [9, 2 * direction]]), col, 3.0 * u, true)
			draw_line(c - Vector2(0, 12 * direction) * u, c + Vector2(0, 8 * direction) * u, col, 3.0 * u)
		"repair", "auto_repair":
			draw_line(c - Vector2(13, 0) * u, c + Vector2(13, 0) * u, C_AETHER, 5.0 * u)
			draw_line(c - Vector2(0, 13) * u, c + Vector2(0, 13) * u, C_AETHER, 5.0 * u)
			if id == "auto_repair":
				draw_arc(c, 20.0 * u, 0.0, TAU, 24, C_AETHER, 2.5 * u, true)
		"recon_sweep":
			draw_arc(c, 19.0 * u, 0.0, TAU, 24, accent, 3.0 * u, true)
			draw_arc(c, 9.0 * u, 0.0, TAU, 16, accent, 2.5 * u, true)
			draw_line(c, c + Vector2(14, -14) * u, col, 3.0 * u)
		"reinforce_supply":
			draw_rect(Rect2(c - Vector2(17, 15) * u, Vector2(34, 30) * u), C_GOLD, false, 3.0 * u)
			draw_line(c - Vector2(9, 0) * u, c + Vector2(9, 0) * u, C_GOLD, 3.0 * u)
			draw_line(c - Vector2(0, 9) * u, c + Vector2(0, 9) * u, C_GOLD, 3.0 * u)
		"production_boost", "rampart_boost", "research_harrier_rotors", "research_stim_injectors", "dreadnought_jump":
			draw_polyline(P.call([[-19, -13], [-5, 0], [-19, 13]]), Color("#b093ff"), 4.0 * u, true)
			draw_polyline(P.call([[-2, -13], [12, 0], [-2, 13]]), Color("#b093ff"), 4.0 * u, true)
		"energy_recharge", "research_medic_cells":
			draw_arc(c, 18.0 * u, -PI * 0.82, PI * 0.82, 24, C_AETHER, 2.7 * u, true)
			draw_colored_polygon(P.call([[3, -15], [-8, 1], [0, 1], [-3, 15], [8, -3], [0, -3]]), C_AETHER)
		"defensive_recall":
			var mint := Color("#71f4b5")
			draw_arc(c, 16.0 * u, -PI * 0.75, PI * 0.76, 22, mint, 3.0 * u, true)
			draw_polyline(P.call([[-17, -14], [-10, -16], [-10, -8]]), mint, 3.0 * u, true)
			draw_circle(c, 3.0 * u, mint)
		"research_fast_deployment", "fast_deploy", "research_transit", "open_transit", "close_transit":
			draw_arc(c + Vector2(8, 0) * u, 13.0 * u, -1.25, 1.25, 20, Color("#b093ff"), 3.0 * u, true)
			draw_polyline(P.call([[1, -9], [11, 0], [1, 9]]), Color("#b093ff"), 3.0 * u, true)
			draw_line(c - Vector2(20, 0) * u, c + Vector2(10, 0) * u, Color("#b093ff"), 3.0 * u)
		"deploy_power_field", "retract_power_field":
			var direction := 1.0 if id == "deploy_power_field" else -1.0
			var violet := Color("#e2c2ff")
			draw_arc(c, 17.0 * u, 0.0, TAU, 24, violet, 2.0 * u, true)
			draw_polyline(P.call([[-7, -4 * direction], [0, 5 * direction], [7, -4 * direction]]), violet, 3.0 * u, true)
		"surveillance_mode", "research_wisp_thrusters":
			draw_arc(c, 18.0 * u, 0.0, TAU, 24, accent, 2.5 * u, true)
			draw_circle(c, 6.0 * u, Color("#a9efff"))
			draw_line(c, c + Vector2(13, -13) * u, accent, 2.5 * u)
		"research_lumen_drive":
			draw_polyline(P.call([[-20, 12], [-8, -10], [0, 4], [8, -10], [20, 12]]), accent, 4.0 * u, true)
		"research_extended_prism":
			draw_line(c - Vector2(18, 0) * u, c + Vector2(18, 0) * u, accent, 4.0 * u)
			draw_circle(c + Vector2(18, 0) * u, 4.0 * u, col)
		"salvage":
			draw_polyline(P.call([[-17, -7], [0, 10], [17, -7]]), C_GOLD, 4.0 * u, true)
			draw_line(c - Vector2(16, -17) * u, c + Vector2(16, 17) * u, C_GOLD, 3.0 * u)
		"cancel_construction":
			draw_line(c - Vector2(13, 13) * u, c + Vector2(13, 13) * u, C_RED, 5.0 * u)
			draw_line(c - Vector2(-13, 13) * u, c + Vector2(-13, 13) * u, C_RED, 5.0 * u)
		"lift", "land":
			var direction := -1.0 if id == "lift" else 1.0
			draw_line(c + Vector2(-18, 17) * u, c + Vector2(18, 17) * u, col, 4.0 * u)
			draw_line(c + Vector2(0, -11 * direction) * u, c + Vector2(0, 11 * direction) * u, accent, 5.0 * u)
			draw_colored_polygon(P.call([[-10, 7 * direction], [0, 17 * direction], [10, 7 * direction]]), accent)
		"surge", "research_surge_efficiency":
			draw_colored_polygon(P.call([[5, -22], [-13, 3], [-2, 3], [-6, 22], [14, -5], [2, -5]]), Color("#ffd24a"))
		"phase_step", "research_phase_step", "shadow_stride", "research_shadow_stride":
			draw_arc(c + Vector2(-10, 0) * u, 12.0 * u, 0.0, TAU, 24, Color(0.45, 0.8, 1.0, 0.55), 3.0 * u, true)
			draw_circle(c + Vector2(11, 0) * u, 12.0 * u, Color("#59c5ff"))
			draw_circle(c + Vector2(11, 0) * u, 6.0 * u, Color("#d9f3ff"))
		"charge", "research_charge", "fleet_claws":
			for i in range(3):
				draw_polyline(P.call([[-20 + i * 12, -13], [-8 + i * 12, 0], [-20 + i * 12, 13]]), Color("#ffd24a") if i == 2 else Color("#caa43a"), 5.0 * u)
		"emplace":
			draw_colored_polygon(P.call([[-20, 16], [20, 16], [13, 6], [-13, 6]]), Color("#8d98a6"))
			draw_line(c + Vector2(-4, 4) * u, c + Vector2(16, -14) * u, col, 7.0 * u)
			draw_colored_polygon(P.call([[-4, -20], [4, -20], [0, -12]]), Color("#e6b83e"))
		"mobilize":
			draw_rect(Rect2(c + Vector2(-18, -6) * u, Vector2(36, 12) * u), Color("#8d98a6"))
			draw_circle(c + Vector2(-12, 10) * u, 7.0 * u, Color("#3a4350"))
			draw_circle(c + Vector2(12, 10) * u, 7.0 * u, Color("#3a4350"))
			draw_line(c + Vector2(4, -6) * u, c + Vector2(22, -14) * u, col, 4.0 * u)
		"retract_silo":
			draw_rect(Rect2(c + Vector2(-14, -4) * u, Vector2(28, 18) * u), Color("#8d98a6"))
			draw_colored_polygon(P.call([[-8, -20], [8, -20], [8, -12], [14, -12], [0, -4], [-14, -12], [-8, -12]]), accent)
		"extend_silo":
			draw_rect(Rect2(c + Vector2(-14, -2) * u, Vector2(28, 18) * u), Color("#8d98a6"))
			draw_colored_polygon(P.call([[-8, -2], [8, -2], [8, -10], [14, -10], [0, -22], [-14, -10], [-8, -10]]), accent)
		"rally", "rally_worker":
			draw_line(c + Vector2(-8, 18) * u, c + Vector2(-8, -18) * u, col, 3.0 * u)
			draw_colored_polygon(P.call([[-8, -18], [16, -10], [-8, -2]]), Color("#fbbf24"))
		"calldown_harrier_strike":
			draw_colored_polygon(P.call([[0, -20], [18, 12], [0, 4], [-18, 12]]), Color("#46cbe8"))
			draw_line(c + Vector2(-12, -16) * u, c + Vector2(-4, -4) * u, C_GOLD, 3.0 * u)
			draw_line(c + Vector2(12, -16) * u, c + Vector2(4, -4) * u, C_GOLD, 3.0 * u)
		"calldown_flagship_starfall":
			draw_colored_polygon(P.call([[0, -22], [14, -4], [20, 14], [6, 10], [0, 20], [-6, 10], [-20, 14], [-14, -4]]), Color("#69b7ff"))
			draw_circle(c, 5.5 * u, C_GOLD)
		"calldown_power_matrix":
			draw_arc(c, 18.0 * u, 0.0, TAU, 24, Color("#67dbef"), 2.5 * u, true)
			draw_colored_polygon(P.call([[0, -14], [12, 0], [0, 14], [-12, 0]]), Color("#a9efff"))
		"calldown_orbital_lance":
			for lx in [-11.0, 0.0, 11.0]:
				draw_line(c + Vector2(lx, -20.0) * u, c + Vector2(lx, 12.0) * u, Color("#ffd24a"), 3.5 * u)
				draw_circle(c + Vector2(lx, 14.0) * u, 4.0 * u, Color("#69b7ff"))
		"calldown_aegis_overcharge":
			draw_colored_polygon(P.call([[0, -20], [17, -10], [14, 10], [0, 21], [-14, 10], [-17, -10]]), Color("#3ea8ff"))
			draw_arc(c, 10.0 * u, 0.0, TAU, 20, Color.WHITE, 2.5 * u, true)
		"calldown_solar_barrage":
			draw_arc(c, 17.0 * u, 0.0, TAU, 24, C_GOLD, 2.5 * u, true)
			for pt_b in [Vector2(-7, -6), Vector2(8, -4), Vector2(-3, 8), Vector2(6, 7)]:
				draw_circle(c + pt_b * u, 4.2 * u, Color("#ff7e6b"))
		"vaelis_leaping_strike", "bulwark_burrow_charge":
			draw_arc(c + Vector2(0, 6) * u, 16.0 * u, PI, TAU, 18, Color("#c074ff"), 4.0 * u, true)
			draw_colored_polygon(P.call([[10, 2], [20, 14], [6, 14]]), Color("#ffd24a"))
		"vaelis_psionic_shift":
			draw_colored_polygon(P.call([[-20, -8], [8, -8], [8, -16], [22, 0], [8, 16], [8, 8], [-20, 8]]), Color("#c074ff"))
		"vaelis_kinetic_blast":
			draw_circle(c, 15.0 * u, Color(0.75, 0.45, 1.0, 0.45))
			draw_colored_polygon(P.call([[0, -20], [6, -6], [20, 0], [6, 6], [0, 20], [-6, 6], [-20, 0], [-6, -6]]), Color("#f0abfc"))
		"vaelis_crushing_grip":
			draw_arc(c, 16.0 * u, 0.3, PI - 0.3, 14, Color("#c074ff"), 4.0 * u, true)
			draw_arc(c, 16.0 * u, PI + 0.3, TAU - 0.3, 14, Color("#c074ff"), 4.0 * u, true)
			draw_circle(c, 6.0 * u, C_RED)
		"vaelis_assimilation_aura":
			draw_arc(c, 18.0 * u, 0.0, TAU, 24, Color("#2eff3c"), 2.8 * u, true)
			draw_colored_polygon(P.call([[0, -11], [9, 0], [0, 11], [-9, 0]]), C_CRYSTAL)
		"vaelis_immobilization_wave":
			draw_arc(c, 19.0 * u, 0.0, TAU, 28, Color("#c074ff"), 3.2 * u, true)
			draw_arc(c, 11.0 * u, 0.0, TAU, 22, Color("#f0abfc"), 2.4 * u, true)
			draw_circle(c, 4.0 * u, Color.WHITE)
		"deploy_point_defense_drone":
			draw_circle(c, 8.0 * u, Color("#46cbe8"))
			draw_arc(c, 17.0 * u, -PI * 0.8, -PI * 0.2, 16, C_GOLD, 3.0 * u, true)
		"vale_afterburners", "research_vale_afterburners", "crawler_frenzy", "research_torch_nozzles":
			draw_colored_polygon(P.call([[-18, -10], [4, 0], [-18, 10]]), Color("#ff7e6b"))
			draw_colored_polygon(P.call([[-4, -14], [20, 0], [-4, 14]]), C_GOLD)
		"plant_sentinel_mine":
			draw_circle(c, 12.0 * u, Color("#475569"))
			draw_circle(c, 5.0 * u, C_RED)
		"research_vale_optics":
			draw_arc(c, 16.0 * u, 0.0, TAU, 24, Color("#46cbe8"), 2.8 * u, true)
			draw_line(c + Vector2(-21, 0) * u, c + Vector2(21, 0) * u, C_GOLD, 2.0 * u)
			draw_line(c + Vector2(0, -21) * u, c + Vector2(0, 21) * u, C_GOLD, 2.0 * u)
		"sunblade_whirlwind":
			draw_arc(c, 16.0 * u, 0.2, PI * 1.5, 20, C_GOLD, 4.0 * u, true)
			draw_arc(c, 10.0 * u, PI * 0.5, TAU, 16, Color("#ffd24a"), 3.0 * u, true)
		"crownspire_disintegration":
			draw_line(c + Vector2(-18, -16) * u, c + Vector2(14, 14) * u, Color("#ff645a"), 5.0 * u)
			draw_circle(c + Vector2(14, 14) * u, 7.0 * u, C_GOLD)
		_:
			draw_circle(c, 14.0 * u, Color("#5b687b"))

# ---------------------------------------------------------------------------
# Tooltip
# ---------------------------------------------------------------------------
func _draw_supply_tooltip() -> void:
	var p: Dictionary = SimEngine.players[main.local_player]
	var reserved := 0.0
	var building := 0
	for unit in SimEngine.units.values():
		if unit.owner != main.local_player or not (unit.is_structure or unit.unit_type == "brood_egg"):
			continue
		if unit.build_progress < 1.0:
			building += SimEngine.supply_from(unit)
		for item in unit.production_queue:
			reserved += SimEngine.production_supply_reserved(item)
	var r := Rect2(1582, 54, 312, 122)
	_frame(r, 0.97)
	_text(r.position + Vector2(14, 27), "Supply  %d / %d" % [ceili(p.supply_used), p.supply_cap], 19, C_GOLD)
	_text(r.position + Vector2(14, 54), "%s deployed  ·  %s reserved" % [str(p.supply_used - reserved), str(reserved)], 16)
	_text(r.position + Vector2(14, 79), "%s free now" % str(maxf(0, p.supply_cap - p.supply_used)), 16)
	_text(r.position + Vector2(14, 104), "+%d capacity under construction" % mini(building, SimEngine.MAX_PLAYER_SUPPLY - p.supply_cap), 16, C_MUTED)

func speed_tooltip() -> String:
	var unit: Dictionary = main.primary_unit()
	if not _speed_region.has_point(main.hover_pos()) or not unit.has("living_ground_speed_bonus"):
		return ""
	var bonus := int(roundf(float(unit.living_ground_speed_bonus) * 100.0))
	var active := SimEngine.active_living_ground_speed_bonus(unit) > 0.0
	return "Base %.1f   ·   Living ground +%d%% (%s)" % [unit.speed, bonus, "active" if active else "inactive"]

func hovered_commander_prestige() -> Dictionary:
	if RTSNetwork.watching_ai or RTSCoop.watching_ai or not main.FACTION_CARD.has_point(main.hover_pos()):
		return {}
	var seat: Dictionary = CoopCommanders.seat_runtime(SimEngine, main.local_player)
	var tier := int(seat.get("prestige", 0))
	if tier <= 0:
		return {}
	var commander: Dictionary = CoopCommanders.get_commander_def(str(seat.get("commander_id", "")))
	var prestiges: Array = commander.get("prestiges", [])
	return prestiges[tier] if tier < prestiges.size() else {}

func _draw_commander_prestige_tooltip(prestige: Dictionary) -> void:
	var card: Rect2 = main.FACTION_CARD
	var width := 392.0
	var text_width := width - 28.0
	var advantage := "Advantage · %s" % str(prestige.advantage)
	var tradeoff := "Trade-off · %s" % str(prestige.disadvantage)
	var advantage_height := font.get_multiline_string_size(advantage, HORIZONTAL_ALIGNMENT_LEFT, text_width, 15).y
	var tradeoff_height := font.get_multiline_string_size(tradeoff, HORIZONTAL_ALIGNMENT_LEFT, text_width, 15).y
	var r := Rect2(card.position.x, card.end.y + 8.0, width, 58.0 + advantage_height + tradeoff_height)
	_frame(r, 0.97)
	_text(r.position + Vector2(14.0, 26.0), str(prestige.name), 18, C_GOLD)
	draw_multiline_string(font, r.position + Vector2(14.0, 50.0), advantage, HORIZONTAL_ALIGNMENT_LEFT, text_width, 15, -1, C_TEXT)
	draw_multiline_string(font, r.position + Vector2(14.0, 60.0 + advantage_height), tradeoff, HORIZONTAL_ALIGNMENT_LEFT, text_width, 15, -1, C_MUTED)

func _draw_tooltip(mutator_badges: Array[Dictionary]) -> void:
	var hover: Vector2 = main.hover_pos()
	if not _minimap_warning.is_empty():
		_draw_minimap_warning_tooltip()
		return
	var prestige := hovered_commander_prestige()
	if not prestige.is_empty():
		_draw_commander_prestige_tooltip(prestige)
		return
	for badge in mutator_badges:
		if badge.compact and badge.rect.has_point(hover):
			_draw_coop_mutator_tooltip(badge)
			return
	var speed_detail := speed_tooltip()
	if not speed_detail.is_empty():
		var r := Rect2(Vector2(_speed_region.position.x, main.SEL_PANEL.position.y - 85.0), Vector2(310, 75))
		_frame(r, 0.97)
		_text(r.position + Vector2(12, 27), "Move speed   %.1f" % SimEngine.effective_move_speed(main.primary_unit()), 18, C_GOLD)
		_text(r.position + Vector2(12, 55), speed_detail, 15)
		return
	if _supply_region.has_point(hover):
		_draw_supply_tooltip()
		return
	if _fps_region.has_point(hover):
		var width := 328.0
		var panel := Rect2(minf(_fps_region.position.x, 1904.0 - width), _fps_region.end.y + 10.0, width, 69.0)
		_frame(panel, 0.97)
		_text(panel.position + Vector2(14, 25), "FPS Health", 18, C_TEXT)
		_text(panel.position + Vector2(14, 52), "Green %d+   ·   Amber %d–%d   ·   Red below %d" % [
			FPS_HEALTHY, FPS_LOW, FPS_HEALTHY - 1, FPS_LOW], 14, C_MUTED)
		return
	for resource in _resource_regions:
		var bounds: Rect2 = _resource_regions[resource]
		if bounds.has_point(hover):
			var income := SimEngine.recent_income(main.local_player)
			var r := Rect2(bounds.end.x - 245, 54, 245, 75)
			_frame(r, 0.97)
			_text(r.position + Vector2(12, 27), "%s income" % resource.capitalize(), 18, C_GOLD)
			_text(r.position + Vector2(12, 55), "%d delivered in the last 60s" % income[resource], 16)
			return
	for g in group_tab_rects():
		var tab: Rect2 = group_tab_rects()[g]
		if tab.has_point(hover):
			var r := Rect2(tab.position.x, tab.position.y - 176.0, 460.0, 168.0)
			_frame(r, 0.97)
			_text(r.position + Vector2(14, 26), "Control group %d" % g, 19, C_GOLD)
			_text(r.position + Vector2(14, 50), "Number or click   ·   Recall", 16)
			_text(r.position + Vector2(14, 72), "Ctrl + number or click   ·   Replace group", 16)
			_text(r.position + Vector2(14, 94), "Shift + number or click   ·   Add selection to group", 16)
			_text(r.position + Vector2(14, 116), "Alt + number or click   ·   Replace and steal", 16)
			_text(r.position + Vector2(14, 138), "Alt + Shift + number or click   ·   Add and steal", 16)
			_text(r.position + Vector2(14, 160), "Double tap / click: center camera", 16, C_MUTED)
			return
	var r_idle_tip: Rect2 = main.IDLE_BTN
	if r_idle_tip.has_point(hover):
		var ic := (main.display_idle_workers() as Array).size()
		var bottom: float = main.HERO_CARD_RECT.position.y if main.coop_hero_seat() > 0 else r_idle_tip.position.y
		var rt := Rect2(r_idle_tip.position.x, bottom - 104.0, 340.0, 96.0)
		_frame(rt, 0.97)
		_text(rt.position + Vector2(14, 26), "Idle Workers  (%d)" % ic, 18, C_GOLD)
		_text(rt.position + Vector2(14, 52), "Click or [.]   ·   Select & focus next idle worker", 15)
		_text(rt.position + Vector2(14, 76), "Ctrl + Click or Ctrl + [.]   ·   Select all idle workers", 15, C_MUTED)
		return
	var r_army_tip: Rect2 = main.ALL_ARMY_BTN
	if r_army_tip.has_point(hover):
		var ac := (main.army_units() as Array).size()
		var bottom: float = main.HERO_CARD_RECT.position.y if main.coop_hero_seat() > 0 else r_army_tip.position.y
		var rt := Rect2(r_army_tip.position.x, bottom - 126.0, 368.0, 118.0)
		_frame(rt, 0.97)
		_text(rt.position + Vector2(14, 26), "Select All Army  (%d units)" % ac, 18, C_GOLD)
		_text(rt.position + Vector2(14, 52), "Click or [F2]   ·   Select all combat units", 15)
		_text(rt.position + Vector2(14, 76), "Shift + Click or Shift + [F2]   ·   Ungrouped only", 15)
		_text(rt.position + Vector2(14, 100), "Click again when selected   ·   Center camera", 15, C_MUTED)
		return
	var r_timer_tip: Rect2 = main.HUD_TIMER_RECT
	if r_timer_tip.has_point(hover):
		var rt := Rect2(1574.0, r_timer_tip.position.y - 104.0, 330.0, 96.0)
		_frame(rt, 0.97)
		_text(rt.position + Vector2(14, 26), "Match Timer   ·   %s" % _fmt_match_clock(SimEngine.sim_time), 18, C_GOLD)
		_text(rt.position + Vector2(14, 52), "Simulation speed: %.1f×   ·   Tick %d" % [SimEngine.sim_speed, SimEngine.tick], 15)
		_text(rt.position + Vector2(14, 76), "+ / - or F8 Match menu adjusts local speed", 15, C_MUTED)
		return
	var r_apm_tip: Rect2 = main.HUD_APM_RECT
	if r_apm_tip.has_point(hover):
		var apm_info: Dictionary = main.apm_stats()
		var ai_pair: Array = apm_info.get("ai_pair", [])
		var extra_h := 24.0 if ai_pair.size() == 2 else 0.0
		var rt := Rect2(1564.0, r_apm_tip.position.y - 126.0 - extra_h, 340.0, 118.0 + extra_h)
		_frame(rt, 0.97)
		_text(rt.position + Vector2(14, 26), "Actions Per Minute (APM)", 18, C_GOLD)
		_text(rt.position + Vector2(14, 52), "Current (15s rolling): %d APM" % int(apm_info.get("current", 0)), 15)
		_text(rt.position + Vector2(14, 76), "Match Average: %d APM   ·   Peak: %d" % [int(apm_info.get("average", 0)), int(apm_info.get("peak", 0))], 15)
		_text(rt.position + Vector2(14, 100), "Total Actions: %d" % int(apm_info.get("total", 0)), 15, C_MUTED)
		if ai_pair.size() == 2:
			_text(rt.position + Vector2(14, 124), "AI 1: %d APM   ·   AI 2: %d APM" % [int(ai_pair[0]), int(ai_pair[1])], 15, Color("#67dbef"))
		return
	if CoopCommanders.is_active(SimEngine):
		for tb_btn in main.coop_topbar_buttons():
			var tb_r: Rect2 = tb_btn["rect"]
			if tb_r.has_point(hover):
				var spec_t: Dictionary = tb_btn["spec"]
				var tw := 364.0
				var desc_t := str(spec_t.get("desc", ""))
				var dh := font.get_multiline_string_size(desc_t, HORIZONTAL_ALIGNMENT_LEFT, tw - 28.0, 14).y
				var th := 76.0 + dh + (24.0 if not str(tb_btn["blocked"]).is_empty() else 0.0)
				var tr := Rect2(clampf(tb_r.position.x - 80.0, 24.0, 1920.0 - tw - 24.0), tb_r.end.y + 10.0, tw, th)
				_frame(tr, 0.97)
				_text(tr.position + Vector2(14, 25), str(spec_t.get("full_name", spec_t.get("name", ""))), 18, C_GOLD)
				_text_r(tr.end.x - 14, tr.position.y + 25, "[%s]" % str(tb_btn["hotkey"]), 15, Color("#67dbef"))
				var meta_line := "Cooldown %.0fs" % float(spec_t.get("cooldown", 0.0))
				if float(tb_btn["energy_cost"]) > 0.0:
					meta_line = "%d Arkship Energy   ·   %s" % [int(round(float(tb_btn["energy_cost"]))), meta_line]
				_text(tr.position + Vector2(14, 48), meta_line, 14, C_TEXT)
				draw_multiline_string(font, tr.position + Vector2(14, 70), desc_t, HORIZONTAL_ALIGNMENT_LEFT, tw - 28.0, 14, -1, C_MUTED)
				if not str(tb_btn["blocked"]).is_empty():
					_text(tr.position + Vector2(14, tr.size.y - 12.0), str(tb_btn["blocked"]), 14, C_RED)
				return
		if main.coop_hero_seat() > 0 and main.HERO_CARD_RECT.has_point(hover):
			var hr := Rect2(main.HERO_CARD_RECT.position.x, main.HERO_CARD_RECT.position.y - 106.0, 356.0, 98.0)
			_frame(hr, 0.97)
			_text(hr.position + Vector2(14, 25), "Brood Matriarch Vaelis   [F5 / ~]", 18, Color("#dfa8ff"))
			_text(hr.position + Vector2(14, 50), "Click or press F5 to select; press again to center camera.", 14, C_TEXT)
			_text(hr.position + Vector2(14, 72), "Mutating Carapace converts 30% of damage dealt into shields.", 13, C_MUTED)
			_text(hr.position + Vector2(14, 90), "Auto-revives for free at your Brood Nest (60s) if slain.", 13, C_GOLD)
			return
	if main.selected_tags.size() > 1 and main.SEL_PANEL.has_point(hover):
		for cell in selection_cells():
			if not cell.rect.has_point(hover):
				continue
			var unit: Dictionary = SimEngine.units.get(cell.tag, {})
			if not unit.is_empty():
				_draw_unit_combat_tooltip(unit, cell.rect)
				return
	var hit: Dictionary = {}
	for btn in main.get_card_buttons():
		if btn["rect"].has_point(hover):
			hit = btn
			break
	if hit.is_empty():
		return
	var adef: Dictionary = hit["def"]
	var cost: Dictionary = hit["cost"]
	var w := 372.0
	var inner_w := w - 28.0
	var desc := str(adef.get("desc", ""))
	var stats := ""
	if desc == "" and cost.has("def_id"):
		var d := SimEngine.unit_definition_for(str(cost["def_id"]), main.local_player)
		desc = str(d.get("blurb", ""))
		var wp: Dictionary = d.get("weapon", {})
		stats = "Health %d" % int(d.get("max_hp", 0))
		if float(d.get("max_shields", 0.0)) > 0.0:
			stats += "   Shield %d" % int(d["max_shields"])
		if not wp.is_empty():
			stats += "   Damage %d   Range %.1f" % [int(wp.get("damage", 0)), float(wp.get("range", 0))]
	var desc_h := font.get_multiline_string_size(desc, HORIZONTAL_ALIGNMENT_LEFT, inner_w, 15).y if desc != "" else 0.0
	var h := 14.0 + 24.0
	if not cost.is_empty():
		h += 30.0
	if stats != "":
		h += 24.0
	h += desc_h + (10.0 if desc_h > 0.0 else 0.0)
	if str(hit["blocked"]) != "":
		h += 26.0
	h += 12.0
	var card_right: float = main.CARD_ORIGIN.x + 5.0 * main.CARD_BTN + 4.0 * main.CARD_GAP
	var strip_top: float = (main.HUD_TIMER_RECT as Rect2).position.y
	var r := Rect2(card_right - w, strip_top - 10.0 - h, w, h)
	draw_rect(Rect2(r.position + Vector2(3, 3), r.size), Color(0, 0, 0, 0.45))
	draw_rect(r, Color("#10141a", 0.97))
	draw_rect(r, C_EDGE_HI, false, 1.5)
	var y := r.position.y + 28.0
	var title := str(adef.get("name", ""))
	if cost.has("level"):
		title += " %d" % int(cost.level)
	_text(Vector2(r.position.x + 14, y), title, 20, C_TEXT)
	var hk: String = hit.hotkey
	if hk != "":
		_text_r(r.end.x - 14, y, "[%s]" % hk, 18, C_GOLD)
	y += 10.0
	if not cost.is_empty():
		var x := r.position.x + 14.0
		y += 22.0
		var p: Dictionary = SimEngine.players.get(main.local_player, {})
		if int(cost["crystal"]) > 0:
			_gem(Vector2(x + 8, y - 6), 8.0)
			var cc := C_RED if int(p.get("crystal", 0)) < int(cost["crystal"]) else C_TEXT
			_text(Vector2(x + 22, y), str(cost["crystal"]), 17, cc)
			x += 22.0 + _text_w(str(cost["crystal"]), 17) + 18.0
		if int(cost["aether"]) > 0:
			_drop(Vector2(x + 8, y - 6), 9.0)
			var ac := C_RED if int(p.get("aether", 0)) < int(cost["aether"]) else C_TEXT
			_text(Vector2(x + 22, y), str(cost["aether"]), 17, ac)
			x += 22.0 + _text_w(str(cost["aether"]), 17) + 18.0
		if int(cost["supply"]) > 0:
			_person(Vector2(x + 8, y - 6), 7.0, C_TEXT)
			_text(Vector2(x + 22, y), str(cost["supply"]), 17, C_TEXT)
			x += 22.0 + _text_w(str(cost["supply"]), 17) + 18.0
		if float(cost["time"]) > 0.0:
			_text_r(r.end.x - 14, y, "%.0f s" % float(cost["time"]), 16, C_MUTED)
		y += 8.0
	if stats != "":
		y += 22.0
		_text(Vector2(r.position.x + 14, y), stats, 15, Color("#b9c4d2"))
	if desc != "":
		y += 12.0
		draw_multiline_string(font, Vector2(r.position.x + 14, y + 16.0), desc, HORIZONTAL_ALIGNMENT_LEFT, inner_w, 15, -1, C_MUTED)
		y += desc_h
	if str(hit["blocked"]) != "":
		y += 28.0
		_text(Vector2(r.position.x + 14, y), str(hit["blocked"]), 16, C_RED)

func _draw_unit_combat_tooltip(unit: Dictionary, card: Rect2) -> void:
	var stats := _unit_combat_stats(unit, SimEngine.unit_definition_for(unit.unit_type, unit.owner))
	var width := 294.0
	var height := 92.0 if stats.air_attack.is_empty() else 114.0
	var rect := Rect2(minf(card.position.x, main.SEL_PANEL.end.x - width), main.SEL_PANEL.position.y - height - 8.0, width, height)
	_frame(rect, 0.97)
	_text(rect.position + Vector2(14, 25), _elided_text(unit.name, width - 28.0, 18), 18, C_GOLD)
	_text(rect.position + Vector2(14, 51), "%s   %s" % stats.attack, 15)
	_text(rect.position + Vector2(14, 74), "%s   %s" % stats.armor, 15)
	if not stats.air_attack.is_empty():
		_text(rect.position + Vector2(14, 96), stats.air_attack, 15)

# ---------------------------------------------------------------------------
# Help overlay
# ---------------------------------------------------------------------------
func _draw_help() -> void:
	var r := Rect2(430.0, 92.0, 1060.0, 656.0)
	draw_rect(Rect2(0, 0, 1920, 1080), Color(0, 0, 0, 0.45))
	_frame(r, 0.97)
	_text(Vector2(r.position.x + 28, r.position.y + 48), "Controls", 32)
	draw_line(r.position + Vector2(28, 64), r.position + Vector2(r.size.x - 28, 64), C_EDGE_HI, 1.0)
	var left := [
		["Left click / drag", "Select units, drag a box for a squad"],
		["Ctrl + click / double click", "Select friendly units of that type on screen"],
		["Right click", "Move, attack, gather or set a rally point"],
		["Shift + click", "Queue orders, add to or remove from selection"],
		["Mouse wheel / Alt", "Zoom / show overhead health bars while held"],
		["Middle drag / screen edge", "Pan the camera. Adjust edge scrolling and pan speed in Settings or F8."],
		["Minimap", "Pan or place a targeted move, attack, patrol or rally"],
		["Command card", "Click or press the hotkey. Shift trains up to five."],
		["Backspace", "Cycle through your completed bases"],
	]
	var right := [
		["Arrow keys / Pause or F12", "Pan the camera / pause or resume the battle"],
		["Ctrl / Shift / Alt + 1–0", "Replace / add / steal group members"],
		["Tab / Shift + Tab", "Cycle unit types forward or backward"],
		[". / Ctrl + .", "Cycle idle workers or select them all"],
		["Space / Ctrl + F", "Cycle attack alerts / track a friendly unit"],
		["Esc / Ctrl+M", "Cancel targeting · Mute or unmute sound"],
		["F2 / Ctrl + F2", "Select army or switch viewed faction in showcases"],
		["F5  F6  F7", "Toggle the built-in AI for each faction"],
		["F3 · F4 · F9 · F11", "Jump to a saved view. Hold Ctrl to save."],
	]
	if not SimEngine.match_state.is_empty():
		right[6] = ["F2 / Shift + F2", "Select the army / only ungrouped combat units"]
		right[7] = ["F8", "Match setup, speed, restart and surrender"]
	if RTSNetwork.match_active:
		right[0] = ["Arrow keys", "Pan the camera"]
		right[7] = ["F8", "Online match settings and surrender"]
	if SimEngine.is_coop():
		right[7] = ["F8", "Co-op session, mutator details and scorecard"]
		right[8] = ["F3", "Focus the Lantern Temple (Ctrl+F3 saves bookmark)"]
	_text(r.position + Vector2(28, 622), "Alt+G Ping   ·   Alt+R Weapon ranges   ·   Alt+Y Reset rally   ·   Ctrl+Backspace Undo queued order", 16, C_GOLD)
	_text(r.position + Vector2(28, 644), "Home Center on selection   ·   PgUp/PgDn Zoom   ·   , Idle production   ·   Ctrl+, Select all idle production", 16, C_MUTED)
	for i in range(left.size()):
		var y := r.position.y + 106.0 + float(i) * 56.0
		_text(Vector2(r.position.x + 28, y), str(left[i][0]), 19, C_GOLD)
		_text(Vector2(r.position.x + 28, y + 24), str(left[i][1]), 16, C_MUTED)
		_text(Vector2(r.position.x + 548, y), str(right[i][0]), 19, C_GOLD)
		_text(Vector2(r.position.x + 548, y + 24), str(right[i][1]), 16, C_MUTED)
