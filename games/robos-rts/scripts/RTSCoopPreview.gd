extends Control

# Tactical battlefield preview for the SC2-style Co-op Missions lobby & Home spotlight card.
# Renders the 480x480 Broken-Wheel RTSTerrainGrid (octagonal central plateau, 3 diagonal wheel spokes,
# perpendicular Rift Monolith pockets, NE broken bridge chasm, lane rocks, bases, and off-map surge vectors).

const TerrainGrid = preload("res://scripts/engine/RTSTerrainGrid.gd")
const BAKED_PREVIEW_PATH := "res://assets/ui/lantern-vault-map.webp"

var compact := false
var _scenario: Dictionary = {}
static var _cached_terrain_tex: ImageTexture = null

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var raw := FileAccess.get_file_as_string("res://scenarios/lantern-vault-ravine.jsonld")
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		_scenario = parsed
		_ensure_terrain_texture()

func _ensure_terrain_texture() -> void:
	if _cached_terrain_tex != null:
		return
	if ResourceLoader.exists(BAKED_PREVIEW_PATH):
		var baked_res := load(BAKED_PREVIEW_PATH) as Texture2D
		var src_img: Image = baked_res.get_image() if baked_res != null else null
		if src_img != null and not src_img.is_empty():
			var mip_img: Image = src_img.duplicate()
			if mip_img.is_compressed():
				mip_img.decompress()
			mip_img.generate_mipmaps()
			_cached_terrain_tex = ImageTexture.create_from_image(mip_img)
			return
	var disk_path := ProjectSettings.globalize_path(BAKED_PREVIEW_PATH)
	if FileAccess.file_exists(disk_path):
		var disk_img := Image.load_from_file(disk_path)
		if disk_img != null and not disk_img.is_empty():
			disk_img.generate_mipmaps()
			_cached_terrain_tex = ImageTexture.create_from_image(disk_img)
			return
	var map_cfg: Dictionary = _scenario.get("map", {})
	var grid_path := str(map_cfg.get("terrain_grid", ""))
	if grid_path.is_empty():
		return
	var mw := int(map_cfg.get("width", 480))
	var mh := int(map_cfg.get("height", 480))
	var grid := TerrainGrid.new()
	if not grid.load_grid(grid_path, Vector2i(mw, mh)):
		return
	var step := 2
	var iw := int(mw / step)
	var ih := int(mh / step)
	var img := Image.create(iw, ih, false, Image.FORMAT_RGB8)
	for iy in range(ih):
		var y := iy * step
		for ix in range(iw):
			var x := ix * step
			var pt := Vector2(x + 0.5, y + 0.5)
			var kind := grid.cell_at(x, y)
			var elev := grid.elevation_at(pt)
			var col := Color("#091125")
			if kind == grid.WATER:
				col = Color("#091125").lerp(Color("#152750"), clampf((elev + 3.2) / 1.8, 0.0, 1.0))
			else:
				col = Color("#2a4880").lerp(Color("#395d9c"), clampf(elev / 2.2, 0.0, 1.0))
				if grid.road_at(x, y):
					col = col.lightened(0.14)
				if kind == grid.CLIFF:
					col = Color("#0f1b38") if elev > 2.2 else Color("#172952")
			if not grid.bounds.has_point(pt):
				col = col.darkened(0.45)
			img.set_pixel(ix, iy, col)
	_cached_terrain_tex = ImageTexture.create_from_image(img)

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, Color("#07101c"))
	if _scenario.is_empty():
		draw_rect(rect, Color("#2c4c63"), false, 2.0)
		return
	var map_cfg: Dictionary = _scenario.get("map", {})
	var mw := maxf(1.0, float(map_cfg.get("width", 480.0)))
	var mh := maxf(1.0, float(map_cfg.get("height", 480.0)))
	var pad := 5.0 if compact else 10.0
	var inner := rect.grow(-pad)
	var scale_f := minf(inner.size.x / mw, inner.size.y / mh)
	var map_size := Vector2(mw, mh) * scale_f
	var origin := inner.position + (inner.size - map_size) * 0.5
	var map_rect := Rect2(origin, map_size)

	if _cached_terrain_tex != null:
		draw_rect(map_rect.grow(3.0), Color(0.01, 0.02, 0.05, 0.85))
		draw_texture_rect(_cached_terrain_tex, map_rect, false)
	else:
		draw_rect(map_rect, Color("#1f355e"))

	# Resource arcs
	for res in _scenario.get("resources", []):
		var rp := origin + Vector2(float(res.get("x", 0.0)), float(res.get("y", 0.0))) * scale_f
		var is_gas := str(res.get("type", "")) == "aether_vent"
		draw_circle(rp, (1.4 if compact else 2.2), Color("#46e38c") if is_gas else Color("#5bd7f8"))

	var temple_world := Vector2(252.0, 226.0)
	for u in _scenario.get("units", []):
		if str(u.get("type", "")) == "lantern_temple":
			temple_world = Vector2(float(u.get("x", 252.0)), float(u.get("y", 226.0)))
			break

	# Outer enemy spoke fortresses & off-map surge arrows
	var lanes: Dictionary = _scenario.get("raid_lanes", {})
	for lid in lanes:
		var lane: Dictionary = lanes[lid]
		var anchor: Array = lane.get("base_anchor", [])
		if anchor.size() == 2:
			var bp := origin + Vector2(float(anchor[0]), float(anchor[1])) * scale_f
			var er := 3.2 if compact else 5.0
			draw_rect(Rect2(bp - Vector2(er, er), Vector2(er * 2.0, er * 2.0)), Color("#dc3832"))
			draw_rect(Rect2(bp - Vector2(er, er), Vector2(er * 2.0, er * 2.0)), Color(0, 0, 0, 0.85), false, 1.0)
		if not compact:
			var entry: Array = lane.get("entry", [])
			if entry.size() == 2:
				var from_pt := origin + Vector2(float(entry[0]), float(entry[1])) * scale_f
				var to_pt := origin + temple_world * scale_f
				var dir := (to_pt - from_pt).normalized()
				var seg_a := from_pt + dir * 8.0
				var seg_b := from_pt + dir * 42.0
				var arrow_col := Color(0.55, 0.84, 1.0, 0.72) if bool(lane.get("air_only", false)) else Color(1.0, 0.44, 0.32, 0.72)
				draw_line(seg_a, seg_b, arrow_col, 2.2)
				var side := dir.orthogonal() * 4.5
				draw_colored_polygon(PackedVector2Array([seg_b + dir * 5.5, seg_b - dir * 3.0 + side, seg_b - dir * 3.0 - side]), arrow_col)

	# Key structures, rocks, monoliths, and commander hubs
	for u in _scenario.get("units", []):
		var utype := str(u.get("type", ""))
		var owner_id := int(u.get("owner", 0))
		var up := origin + Vector2(float(u.get("x", 0.0)), float(u.get("y", 0.0))) * scale_f
		if utype == "lantern_temple":
			var r := 5.0 if compact else 7.8
			var dia := PackedVector2Array([up + Vector2(0, -r), up + Vector2(r, 0), up + Vector2(0, r), up + Vector2(-r, 0)])
			draw_colored_polygon(dia, Color("#f5be4f"))
			dia.append(dia[0])
			draw_polyline(dia, Color("#fff3c4"), 1.5)
		elif utype == "basalt_debris":
			var hs := Vector2(2.8, 2.0) if compact else Vector2(4.4, 3.2)
			draw_rect(Rect2(up - hs, hs * 2.0), Color("#cbd5e1"))
			draw_rect(Rect2(up - hs, hs * 2.0), Color("#0f172a"), false, 1.0)
		elif utype == "rift_monolith":
			var d := 3.4 if compact else 5.2
			var dia := PackedVector2Array([up + Vector2(0, -d), up + Vector2(d, 0), up + Vector2(0, d), up + Vector2(-d, 0)])
			draw_colored_polygon(dia, Color("#a855f7"))
			dia.append(dia[0])
			draw_polyline(dia, Color("#facc15"), 1.2)
		elif utype == "colony_hub":
			var col := Color("#39d98a") if owner_id == 1 else Color("#e056fd")
			var br := 3.8 if compact else 5.6
			draw_rect(Rect2(up - Vector2(br, br), Vector2(br * 2.0, br * 2.0)), col)
			draw_rect(Rect2(up - Vector2(br, br), Vector2(br * 2.0, br * 2.0)), Color(0, 0, 0, 0.85), false, 1.0)

	draw_rect(map_rect, Color("#3a637c"), false, 1.5)
	draw_rect(rect, Color("#2b4d63"), false, 2.0)
