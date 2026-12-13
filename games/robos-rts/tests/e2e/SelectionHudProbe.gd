extends "res://scripts/RTSHud.gd"

# Capture the actual font and bar geometry emitted by the rendered HUD.
var records: Array[Dictionary] = []
var tooltip_records: Array[String] = []
var inside_combat_tooltip := false
var inside_selection := false
var inside_bar := false
var test_fps := -1
var live_fps := 0
var fps_readout: Dictionary = {}
var inside_fps_meter := false

func _draw_fps_health(right: float, fps: int) -> void:
	live_fps = fps
	fps_readout.clear()
	inside_fps_meter = true
	super._draw_fps_health(right, test_fps if test_fps >= 0 else fps)
	inside_fps_meter = false

func _draw_single(unit: Dictionary) -> void:
	records.clear()
	inside_selection = true
	super._draw_single(unit)
	inside_selection = false

func _draw_unit_combat_tooltip(unit: Dictionary, card: Rect2) -> void:
	tooltip_records.clear()
	inside_combat_tooltip = true
	super._draw_unit_combat_tooltip(unit, card)
	inside_combat_tooltip = false

func _text(at: Vector2, value: String, size: int, color: Color = C_TEXT,
		align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	if inside_fps_meter and value.is_valid_int():
		fps_readout["value"] = value.to_int()
	if inside_combat_tooltip:
		tooltip_records.append(value)
	if inside_selection and not inside_bar and not value.is_empty():
		var extent := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var left := at.x
		if align == HORIZONTAL_ALIGNMENT_CENTER and width >= 0:
			left += (width - extent) * 0.5
		records.append({"label": value, "rect": Rect2(left, at.y - font.get_ascent(size), extent, font.get_height(size))})
	super._text(at, value, size, color, align, width)

func _bar(rect: Rect2, fraction: float, color: Color, label: String = "") -> void:
	if inside_fps_meter:
		fps_readout["color"] = color
		fps_readout["fill"] = clampf(fraction, 0.0, 1.0)
	if inside_selection:
		records.append({"label": "bar: " + label, "rect": rect, "fraction": fraction})
	inside_bar = true
	super._bar(rect, fraction, color, label)
	inside_bar = false
