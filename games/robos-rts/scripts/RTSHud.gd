extends Node2D

# RTSHud.gd — screen-space HUD, laid out like a conventional RTS:
#   top-right   resources for the viewed player (crystal, aether, supply) and the game clock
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
var _supply_region := Rect2()
var _speed_region := Rect2()
var _resource_regions: Dictionary = {}
var technology_bounds := Rect2(12.0, 64.0, 760.0, 725.0)

const LadderRules = preload("res://scripts/engine/RTSLadderRules.gd")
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

func _draw() -> void:
	var started = Time.get_ticks_usec()
	if main == null:
		return
	font = ThemeDB.fallback_font
	_draw_resource_bar()
	_draw_faction_label()
	_draw_banner()
	_draw_messages()
	_draw_idle_worker_button()
	_draw_idle_production_button()
	_draw_group_tabs()
	_speed_region = Rect2()
	_draw_bottom_panel()
	if main.technology_open:
		_draw_technology_panel()
	_draw_tooltip()
	_draw_caption()
	_draw_match_status()
	if main.pending_ability == "ping":
		_text(Vector2(740, 76), "Place a map ping   ·   Esc to cancel", 20, Color("#b093ff"))
	elif main.pending_ability == "fill_gas":
		_text(Vector2(740, 76), "Select a friendly extractor   ·   Esc to cancel", 20, C_AETHER)
	elif main.pending_ability == "energy_recharge":
		_text(Vector2(740, 76), "Select a friendly Concord energy user   ·   Esc to cancel", 20, C_AETHER)
	elif RTSData.get_ability_def(main.pending_ability).has("transit_unit"):
		_draw_transit_target()
	if SimEngine.paused and SimEngine.match_state.get("status") != "finished" and not main.match_menu.panel.visible:
		_text(Vector2(790, 48), "PAUSED   ·   Pause / F12 to resume", 20, C_GOLD)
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
	var perspective: int = main.viewing_player() if RTSNetwork.watching_ai else main.local_player
	if perspective == 0:
		_text_r(1896.0, 31.0, _fmt_time(SimEngine.sim_time), 20, C_MUTED)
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

func _draw_faction_label() -> void:
	if RTSNetwork.watching_ai:
		var start := 16.0
		for player in [1, 2]:
			var title := RTSData.get_faction_name(SimEngine.players[player].faction)
			draw_rect(Rect2(start, 17, 9, 9), RTSData.get_player_color(player))
			_text(Vector2(start + 17.0, 27), title, 17)
			start += _text_w(title, 17) + 40.0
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
	_text(Vector2(34, 27), RTSData.get_faction_name(str(p.get("faction", "humans"))), 17, C_TEXT)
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
	var pos := Vector2(960.0 - w * 0.5, 110.0)
	var band := Rect2(960.0 - w * 0.5 - 60.0, 70.0, w + 120.0, 70.0)
	var mid := Rect2(band.position.x + 40.0, band.position.y, band.size.x - 80.0, band.size.y)
	var fill := Color(0.03, 0.04, 0.06, 0.62 * a)
	var clear := Color(0.03, 0.04, 0.06, 0.0)
	draw_rect(mid, fill)
	draw_polygon(PackedVector2Array([band.position, mid.position, Vector2(mid.position.x, mid.end.y), Vector2(band.position.x, band.end.y)]), PackedColorArray([clear, fill, fill, clear]))
	draw_polygon(PackedVector2Array([Vector2(mid.end.x, mid.position.y), Vector2(band.end.x, band.position.y), band.end, mid.end]), PackedColorArray([fill, clear, clear, fill]))
	draw_string(font, pos + Vector2(2, 2), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color(0, 0, 0, 0.6 * a))
	draw_string(font, pos, name, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color(C_TEXT.r, C_TEXT.g, C_TEXT.b, a))
	draw_line(Vector2(960.0 - w * 0.5, 124.0), Vector2(960.0 + w * 0.5, 124.0), Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, a * 0.9), 2.0)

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
# Idle workers and control groups
# ---------------------------------------------------------------------------
func _draw_idle_worker_button() -> void:
	var idle: Array[Dictionary] = main.idle_workers()
	if idle.is_empty():
		return
	var r: Rect2 = main.IDLE_BTN
	_frame(r, 0.92)
	var worker_id := str(RTSData.faction_info.get(str(SimEngine.players[main.local_player].get("faction", "humans")), {}).get("worker", "pioneer"))
	var tex := _icon_for(worker_id)
	if tex:
		draw_texture_rect(tex, Rect2(r.position + Vector2(4, 3), Vector2(40, 40)), false)
	_text(Vector2(r.position.x + 52, r.position.y + 31), str(idle.size()), 24, C_GOLD)

func group_tab_rects() -> Dictionary:
	var out := {}
	for i in range(main.CONTROL_GROUP_KEYS.size()):
		var g: int = main.CONTROL_GROUP_KEYS[i]
		out[g] = Rect2(main.SEL_PANEL.position.x + float(i) * 78.0, main.HUD_TOP - 38.0, 72.0, 30.0)
	return out

func _draw_idle_production_button() -> void:
	var idle: Array = main.idle_producers()
	if idle.is_empty():
		return
	var r: Rect2 = main.IDLE_PRODUCTION_BTN
	_frame(r, 0.92)
	_text(r.position + Vector2(12, 20), "Idle production", 15)
	_text(r.position + Vector2(12, 38), "%d  ·  ," % idle.size(), 14, C_GOLD)

func _draw_group_tabs() -> void:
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
	draw_rect(mm.grow(6.0), Color("#07090c"))
	draw_rect(mm.grow(6.0), C_EDGE_HI, false, 1.5)
	draw_texture_rect(_minimap_texture(), mm, false)
	var map_cells := Vector2(SimEngine.map_width, SimEngine.map_height) / SimEngine.Vision.CELL_SIZE
	if main.world_3d.living_ground_texture:
		draw_texture_rect_region(main.world_3d.living_ground_texture, mm, Rect2(Vector2.ZERO, map_cells), Color(1.0, 1.0, 1.0, 0.72))
	if main.world_3d.fog_texture:
		draw_texture_rect_region(main.world_3d.fog_texture, mm, Rect2(Vector2.ZERO, map_cells))
	_draw_minimap_units()
	minimap_draw_ms = (Time.get_ticks_usec() - started) / 1000.0

func _draw_minimap_terrain(canvas: Node2D) -> void:
	var mm: Rect2 = main.MINIMAP
	var sx := mm.size.x / SimEngine.map_width
	var sy := mm.size.y / SimEngine.map_height
	canvas.draw_rect(mm, Color("#56683a"))
	if SimEngine.terrain_grid:
		if not _terrain_grid_minimap:
			_terrain_grid_minimap = _make_terrain_grid_minimap()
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
		canvas.draw_rect(Rect2(mm.position + obs.position * Vector2(sx, sy), obs.size * Vector2(sx, sy)), Color("#3a3029"))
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
	var image := Image.create(grid.size.x, grid.size.y, false, Image.FORMAT_RGB8)
	for y in grid.size.y:
		for x in grid.size.x:
			var point := Vector2(x + 0.5, y + 0.5)
			var kind := grid.cell_at(x, y)
			var color := Color("#16364f")
			if kind != grid.WATER:
				color = Color("#a79b76") if grid.road_at(x, y) else Color("#56683a").lerp(Color("#9e9362"), clampf(grid.elevation_at(point) / 5.0, 0.0, 1.0))
				if kind == grid.CLIFF:
					color = color.darkened(0.38)
			if not grid.bounds.has_point(point):
				color = color.darkened(0.55)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)

func _draw_minimap_units() -> void:
	var mm: Rect2 = main.MINIMAP
	var viewer: int = main.viewing_player()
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
		if not SimEngine.can_see_unit(viewer, u):
			continue
		var up: Vector2 = main.world_to_minimap(u["pos"])
		var passive_ally: bool = int(u["owner"]) == viewer and (u.get("campaign_ally", false) or u.get("campaign_autonomous", false))
		var col := Color("#38bdf8") if passive_ally else RTSData.get_player_color(int(u["owner"]))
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
		draw_arc(ap, 5.0 + t * 16.0, 0.0, TAU, 24, Color(1.0, 0.25, 0.2, 1.0 - t), 2.0, true)
	for i in range(main.attack_history.size()):
		var ap: Vector2 = main.world_to_minimap(main.attack_history[i])
		var diamond := PackedVector2Array([ap + Vector2(0, -5), ap + Vector2(5, 0), ap + Vector2(0, 5), ap + Vector2(-5, 0), ap + Vector2(0, -5)])
		draw_polyline(diamond, C_GOLD if i == main._attack_cursor else C_RED, 1.5, true)
	for marker in main.click_markers:
		if marker.kind == "ping":
			var pos: Vector2 = main.world_to_minimap(marker.pos)
			var fraction: float = marker.ttl / marker.max
			draw_arc(pos, lerpf(14.0, 5.0, fraction), 0.0, TAU, 20, Color(0.69, 0.58, 1.0, fraction), 2.0, true)

	# Camera frustum
	var corners := [Vector2(0, 46), Vector2(1920, 46), Vector2(1920, main.HUD_TOP), Vector2(0, main.HUD_TOP)]
	var poly := PackedVector2Array()
	for c in corners:
		var w: Vector2 = main.screen_to_world(c)
		var mp: Vector2 = main.world_to_minimap(w)
		poly.append(Vector2(clampf(mp.x, mm.position.x, mm.end.x), clampf(mp.y, mm.position.y, mm.end.y)))
	poly.append(poly[0])
	draw_polyline(poly, Color(1, 1, 1, 0.92), 1.5)

# ---------------------------------------------------------------------------
# Selection panel
# ---------------------------------------------------------------------------
func selection_cells() -> Array:
	var cells: Array = []
	if main.selected_tags.size() < 2:
		return cells
	var tags: Array = main.selected_tags.duplicate()
	tags.sort_custom(func(a, b):
		var ua: Dictionary = SimEngine.units.get(a, {})
		var ub: Dictionary = SimEngine.units.get(b, {})
		var ta := str(ua.get("unit_type", ""))
		var tb := str(ub.get("unit_type", ""))
		if ta == tb:
			return a < b
		return ta < tb
	)
	var cols := 14
	for i in range(mini(tags.size(), cols * 2)):
		var rx: float = main.SEL_PANEL.position.x + 16.0 + float(i % cols) * 86.0
		var ry: float = main.SEL_PANEL.position.y + 16.0 + float(i / cols) * 86.0
		cells.append({"tag": tags[i], "rect": Rect2(rx, ry, 80.0, 80.0)})
	return cells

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
		if u.owner == main.local_player and not queue.is_empty():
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

func _draw_single(u: Dictionary) -> void:
	var sp: Rect2 = main.SEL_PANEL
	var def := SimEngine.unit_definition_for(u.unit_type, u.owner)
	var is_own: bool = u["owner"] == main.local_player
	var passive_ally: bool = is_own and (u.get("campaign_ally", false) or u.get("campaign_autonomous", false))
	var reactor := is_own and SimEngine.has_fabrication_module(u)
	var show_garrison: bool = is_own and u.unit_type == "field_bunker" and u.build_progress >= 1.0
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
	if passive_ally:
		sub = "Ally  ·  " + sub
	elif not is_own and u.owner != 0:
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
	if is_own and energy_limit > 0.0:
		by += 17.0
		_bar(Rect2(x0, by, 360, 15), u.energy / energy_limit, Color("#6d8fe3"), "Energy  %d / %d" % [int(u.energy), int(energy_limit)])
	by += 26.0

	# Stats: two columns, labels muted, values bright
	var wpn: Dictionary = {} if show_garrison else u.get("campaign_weapon", def.get("weapon", {}))
	var col_a: Array = []
	var col_b: Array = []
	if wpn.get("carrier_launch", false):
		col_a.append(["Fighters", "%d / 8" % SimEngine.carrier_fighter_count(u)])
		col_a.append(["Launch range", "%.1f" % SimEngine.weapon_range_against(u)])
	elif not wpn.is_empty():
		var dmg := float(wpn.get("damage", 0)) + SimEngine.unit_upgrade_level(u, "weapons") * float(wpn.get("damage_per_upgrade", 1))
		var atk := int(wpn.get("attacks", 1))
		var dps := dmg * float(atk) / maxf(0.1, float(wpn.get("period", 1.0)))
		col_a.append(["Damage", "%d" % int(dmg) if atk == 1 else "%d x %d" % [int(dmg), atk]])
		col_b.append(["DPS", "%.1f" % dps])
		col_a.append(["Range", "%.1f" % SimEngine.weapon_range_against(u)])
	col_a.append(["Armor", "%d" % (int(u["armor"]) + SimEngine.unit_upgrade_level(u, "armor"))])
	if float(def.get("speed", 0.0)) > 0.0 or u.flight_height > 0.0:
		if u.has("living_ground_speed_bonus"):
			_speed_region = Rect2(x0 + 193.0, by - 11.0 + float(col_b.size()) * 27.0, 122.0, 28.0)
		col_b.append(["Speed", "%.1f" % (0.0 if u.is_immobile else SimEngine.effective_move_speed(u))])
	if u.detection_radius > 0.0:
		col_b.append(["Detect", "%.1f" % u.detection_radius])
	for i in range(col_a.size()):
		var py := by + 8.0 + float(i) * 27.0
		_text(Vector2(x0, py), str(col_a[i][0]), 15, C_MUTED)
		_text(Vector2(x0 + 100.0, py), str(col_a[i][1]), 17, C_TEXT)
	for i in range(col_b.size()):
		var py2 := by + 8.0 + float(i) * 27.0
		_text(Vector2(x0 + 200.0, py2), str(col_b[i][0]), 15, C_MUTED)
		_text(Vector2(x0 + 258.0, py2), str(col_b[i][1]), 17, C_TEXT)
	# Right column: production, status, blurb
	var ry := sp.position.y + 22.0
	var building: bool = u["is_structure"] and float(u["build_progress"]) < 1.0
	if building:
		_text(Vector2(rx, ry + 14), "Under construction", 18, C_TEXT)
		if is_own and not u.get("auto_summon", false):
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
		if not passengers.is_empty() and not u.has("salvage_finish"):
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
	elif is_own and (not def.get("trains", []).is_empty() or not u.production_queue.is_empty() or u.unit_type in ["field_armory", "vehicle_armory", "ignition_core", "specter_academy",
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
			_text(Vector2(rx + 100.0, ry + 12), "Two lines active  ·  Click a slot to cancel", 15, C_GOLD)
		elif active_slots < 2 and queue.size() > 1 and queue[1].progress > 0.0:
			_text(Vector2(rx + 100.0, ry + 12), "Second job paused", 15, C_GOLD)
		elif not queue.is_empty():
			_text(Vector2(rx + 100.0, ry + 12), "Click a slot to cancel and refund", 15, C_MUTED)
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
	if u.has("expires_tick"):
		var label := "Flight time %.0fs" if u.unit_type == "farsight_wisp" else "Deployment ends in %.0fs"
		status.append(label % ceilf(maxi(0, int(u.expires_tick) - SimEngine.tick) * SimEngine.TICK_DT))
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
		status.append("Shield armor %d" % shield_armor)
	if u.unit_type == "bastion_walker" and int(u.get("bastion_barrier_until", 0)) > SimEngine.tick:
		status.append("Barrier %d" % ceili(float(u.get("bastion_barrier_hp", 0.0))))
	if u.get("burrowed", false):
		status.append("Burrowed")
	if is_own and u.unit_type == "workshop" and not building:
		var upgrades: Dictionary = SimEngine.players[u.owner].upgrades
		status.append("Weapons %d/%d   ·   Armor %d/%d" % [upgrades.weapons, SimEngine.MAX_UPGRADE_LEVEL, upgrades.armor, SimEngine.MAX_UPGRADE_LEVEL])
	if is_own and u.has("attachment_tag"):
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
		for attribute in bonus:
			weapon_label += "   +%d vs %s" % [int(bonus[attribute]), str(attribute)]
		if float(wpn.get("splash_radius", 0.0)) > 0.0:
			weapon_label += "   splash"
		ry = _selection_text(weapon_label, rx, ry + 2.0, detail_width, detail_bottom, 14, C_MUTED)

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
	var rows: int = 4 if buttons.size() > 15 else 3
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
		var blocked: bool = str(btn["blocked"]) != ""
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
		if blocked:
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
			_text(Vector2(badge.position.x, badge.position.y + 15), hk, 14, C_GOLD if not blocked else C_MUTED, HORIZONTAL_ALIGNMENT_CENTER, badge.size.x)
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
		"halt_construction":
			for x in [-12, 5]:
				draw_rect(Rect2(c + Vector2(x, -14) * u, Vector2(7, 28) * u), Color("#e06a5e"))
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
		"agent_snipe", "vortex_lock", "sentinel_missiles", "sky_defender_mode", "dreadnought_beam":
			var reticle := Color("#ffbd7a")
			draw_arc(c, 13.0 * u, 0.0, TAU, 24, reticle, 2.6 * u, true)
			for direction in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
				draw_line(c + direction * 8.0 * u, c + direction * 19.0 * u, col, 2.2 * u, true)
			draw_circle(c, 2.5 * u, reticle)
		"agent_emp", "systems_jammer", "armor_breaker":
			draw_arc(c, 18.0 * u, 0.0, TAU, 24, C_AETHER, 2.5 * u, true)
			draw_polyline(P.call([[-13, 2], [-7, 2], [-3, -11], [3, 11], [7, -2], [13, -2]]), col, 2.7 * u, true)
		"agent_strike", "train_tactical_charge":
			draw_colored_polygon(P.call([[0, -19], [18, 15], [-18, 15]]), Color("#cf673e"))
			draw_line(c + Vector2(0, -8) * u, c + Vector2(0, 3) * u, col, 3.5 * u, true)
			draw_circle(c + Vector2(0, 8) * u, 2.3 * u, col)
		"phase_barrier", "deploy_bastion_turret":
			draw_colored_polygon(P.call([[-17, -10], [0, -17], [17, -10], [17, 10], [0, 17], [-17, 10]]), Color("#315979"))
			draw_polyline(P.call([[-17, -10], [0, -17], [17, -10], [17, 10], [0, 17], [-17, 10], [-17, -10]]), Color("#78dfff"), 2.7 * u, true)
			draw_line(c - Vector2(12, 0) * u, c + Vector2(12, 0) * u, col, 2.6 * u, true)
		"lattice_burst":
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
				"research_reinforced_structure_armor", "research_combat_shields":
			draw_colored_polygon(P.call([[-16, -16], [16, -16], [16, 5], [0, 20], [-16, 5]]), Color("#6688b7"))
			draw_polyline(P.call([[-8, 1], [-2, 7], [9, -6]]), col, 3.0 * u, true)
		"research_concord_shields", "bastion_barrier", "guardian_shield":
			var cyan := Color("#89eaff")
			draw_arc(c, 19.0 * u, 0.0, TAU, 24, cyan, 2.6 * u, true)
			draw_colored_polygon(P.call([[0, -11], [10, -4], [7, 9], [0, 13], [-7, 9], [-10, -4]]), cyan)
		"morph_carapace", "morph_rupture_crawler":
			draw_colored_polygon(P.call([[-17, -14], [17, -14], [14, 8], [0, 19], [-14, 8]]), Color("#985987"))
			draw_polyline(P.call([[-10, 5], [0, -8], [10, 5]]), C_GOLD, 3.0 * u, true)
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
		"restore_vitals", "restore_aegis":
			draw_rect(Rect2(c - Vector2(6, 18) * u, Vector2(12, 36) * u), Color("#a6f2ba"))
			draw_rect(Rect2(c - Vector2(18, 6) * u, Vector2(36, 12) * u), Color("#a6f2ba"))
		"inject_brood":
			draw_circle(c + Vector2(-8, 5) * u, 7 * u, accent)
			draw_circle(c + Vector2(8, 5) * u, 7 * u, accent)
			draw_circle(c - Vector2(0, 8) * u, 8 * u, col)
		"burrow", "surface", "mine_burrow", "mine_surface":
			var direction := 1.0 if id in ["burrow", "mine_burrow"] else -1.0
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
		"energy_recharge":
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
		"charge", "research_charge":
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
	_text(r.position + Vector2(14, 104), "+%d capacity under construction" % mini(building, 200 - p.supply_cap), 16, C_MUTED)

func speed_tooltip() -> String:
	var unit: Dictionary = main.primary_unit()
	if not _speed_region.has_point(main.hover_pos()) or not unit.has("living_ground_speed_bonus"):
		return ""
	var bonus := int(roundf(float(unit.living_ground_speed_bonus) * 100.0))
	var active := SimEngine.active_living_ground_speed_bonus(unit) > 0.0
	return "Base %.1f   ·   Living ground +%d%% (%s)" % [unit.speed, bonus, "active" if active else "inactive"]

func _draw_tooltip() -> void:
	var hover: Vector2 = main.hover_pos()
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
	var r := Rect2(card_right - w, main.CARD_ORIGIN.y - 16.0 - h, w, h)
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
			var scale := SimEngine.research_time_scale(main.local_player) if adef.has("upgrade") else 1.0
			var secs: float = float(cost["time"]) * scale
			_text_r(r.end.x - 14, y, "%.0f s" % secs, 16, C_MUTED)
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
	_text(r.position + Vector2(28, 622), "Alt+G Ping   ·   Alt+R Weapon ranges   ·   Alt+Y Reset rally   ·   Ctrl+Backspace Undo queued order", 16, C_GOLD)
	_text(r.position + Vector2(28, 644), "Home Center on selection   ·   PgUp/PgDn Zoom   ·   , Idle production   ·   Ctrl+, Select all idle production", 16, C_MUTED)
	for i in range(left.size()):
		var y := r.position.y + 106.0 + float(i) * 56.0
		_text(Vector2(r.position.x + 28, y), str(left[i][0]), 19, C_GOLD)
		_text(Vector2(r.position.x + 28, y + 24), str(left[i][1]), 16, C_MUTED)
		_text(Vector2(r.position.x + 548, y), str(right[i][0]), 19, C_GOLD)
		_text(Vector2(r.position.x + 548, y + 24), str(right[i][1]), 16, C_MUTED)
