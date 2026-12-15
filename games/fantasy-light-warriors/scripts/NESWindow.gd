class_name NESWindow
extends RefCounted

const NES_BLUE := Color(0.0, 0.12, 0.56, 1.0)
const NES_DARK := Color(0.02, 0.03, 0.12, 1.0)
const NES_BORDER := Color(0.92, 0.93, 0.96, 1.0)
const NES_GOLD := Color(1.0, 0.86, 0.25, 1.0)
const NES_WHITE := Color(0.96, 0.97, 0.98, 1.0)
const NES_DIM := Color(0.68, 0.74, 0.88, 1.0)

static func make_panel(pos: Vector2, sz: Vector2, bg_col: Color = NES_BLUE) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = sz
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = NES_BORDER
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(3)
	p.add_theme_stylebox_override("panel", sb)
	return p

static func make_battle_box(pos: Vector2, sz: Vector2) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = sz
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 1.0)
	sb.border_color = Color(0.88, 0.90, 0.94, 1.0)
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(6)
	sb.anti_aliasing = false
	p.add_theme_stylebox_override("panel", sb)
	return p

static func make_horizon_strip(pos: Vector2, sz: Vector2, is_dungeon: bool = false) -> Control:
	var strip := Control.new()
	strip.position = pos
	strip.size = sz
	strip.clip_contents = true

	var sky := ColorRect.new()
	sky.position = Vector2.ZERO
	sky.size = Vector2(sz.x, sz.y)
	sky.color = Color(0.14, 0.16, 0.24, 1.0) if is_dungeon else Color(0.36, 0.62, 1.0, 1.0)
	strip.add_child(sky)

	if is_dungeon:
		# Stone cavern wall ribs + dark floor lip
		var x := 8.0
		while x < sz.x:
			var col := ColorRect.new()
			col.position = Vector2(x, 6)
			col.size = Vector2(14, sz.y - 16)
			col.color = Color(0.24, 0.27, 0.36, 1.0)
			strip.add_child(col)
			x += 28.0
		var lip := ColorRect.new()
		lip.position = Vector2(0, sz.y - 12)
		lip.size = Vector2(sz.x, 12)
		lip.color = Color(0.34, 0.36, 0.44, 1.0)
		strip.add_child(lip)
	else:
		# Classic NES pixel clouds (stepped white + pale-blue undersides)
		var cloud_specs := [
			[0.06, 0.42, 0.22, 0.20],
			[0.14, 0.28, 0.14, 0.16],
			[0.34, 0.46, 0.20, 0.18],
			[0.44, 0.32, 0.12, 0.16],
			[0.64, 0.40, 0.24, 0.22],
			[0.74, 0.26, 0.14, 0.16],
		]
		for c in cloud_specs:
			var cx := float(c[0]) * sz.x
			var cy := float(c[1]) * sz.y
			var cw := float(c[2]) * sz.x
			var ch := float(c[3]) * sz.y
			var shade := ColorRect.new()
			shade.position = Vector2(cx, cy + ch * 0.65)
			shade.size = Vector2(cw, ch * 0.45)
			shade.color = Color(0.68, 0.86, 1.0, 1.0)
			strip.add_child(shade)
			var puff := ColorRect.new()
			puff.position = Vector2(cx, cy)
			puff.size = Vector2(cw, ch * 0.72)
			puff.color = Color(0.96, 0.98, 1.0, 1.0)
			strip.add_child(puff)

		# Bright cyan/mint horizon water/plains band along the bottom of the sky
		var horizon_mid := ColorRect.new()
		horizon_mid.position = Vector2(0, sz.y - 14)
		horizon_mid.size = Vector2(sz.x, 6)
		horizon_mid.color = Color(0.56, 0.88, 0.96, 1.0)
		strip.add_child(horizon_mid)

		var horizon_bot := ColorRect.new()
		horizon_bot.position = Vector2(0, sz.y - 8)
		horizon_bot.size = Vector2(sz.x, 8)
		horizon_bot.color = Color(0.74, 0.98, 0.98, 1.0)
		strip.add_child(horizon_bot)

	return strip

static func make_label(txt: String, pos: Vector2, sz: Vector2, font_sz: int = 13, col: Color = NES_WHITE, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = txt
	l.position = pos
	l.size = sz
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", font_sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l
