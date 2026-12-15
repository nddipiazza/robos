extends RefCounted

# One byte per height vertex and per pathing cell, encoded by row in the
# scenario asset. Heights are signed sixteenths biased by 128.
const CLIFF := 1
const WATER := 2
const NO_BUILD := 3
const ROAD := 4
const WATER_SURFACE := -3.0
const CLIFF_FACE_NORMAL_Y := 0.76
const CLIFF_SLOPE_SQUARED := 1.0 / (CLIFF_FACE_NORMAL_Y * CLIFF_FACE_NORMAL_Y) - 1.0

var size: Vector2i
var bounds: Rect2
var heights := PackedByteArray()
var cells := PackedByteArray()
var blocked_rows: Array[Array] = []
var _blocked_area := PackedInt32Array()

func load_grid(path: String, dimensions: Vector2i) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return false
	size = dimensions
	var region: Array = data.get("playable_bounds", [])
	if region.size() != 4:
		return false
	bounds = Rect2(region[0], region[1], region[2], region[3])
	if not bounds.has_area() or not Rect2(Vector2.ZERO, Vector2(size)).encloses(bounds):
		return false
	heights = _decode_rows(data.get("height_rows", []), size + Vector2i.ONE)
	cells = _decode_rows(data.get("pathing_rows", []), size)
	if heights.is_empty() or cells.is_empty():
		return false
	# A horizontal resize can move steep triangles into adjacent open cells.
	# Explicitly painted roads and ramps keep their authored permissions.
	if data.get("align_cliff_edges", false):
		_align_cliff_edges()
	_rebuild_collision_index()
	return true

func _align_cliff_edges() -> void:
	var painted := cells.duplicate()
	for y in range(1, size.y - 1):
		for x in range(1, size.x - 1):
			var index := y * size.x + x
			var flags := painted[index]
			if (flags & ROAD) != 0 or (flags & 3) in [CLIFF, WATER]:
				continue
			var touches_edge := false
			for offset in [-size.x, -1, 1, size.x]:
				if (painted[index + offset] & 3) in [CLIFF, WATER]:
					touches_edge = true
					break
			if not touches_edge:
				continue
			var a := vertex_height(x, y)
			var b := vertex_height(x + 1, y)
			var c := vertex_height(x, y + 1)
			var d := vertex_height(x + 1, y + 1)
			if Vector2(b - a, c - a).length_squared() > CLIFF_SLOPE_SQUARED \
					or Vector2(d - c, d - b).length_squared() > CLIFF_SLOPE_SQUARED:
				cells[index] = CLIFF

func _decode_rows(rows: Array, dimensions: Vector2i) -> PackedByteArray:
	var bytes := PackedByteArray()
	if rows.size() != dimensions.y:
		return bytes
	for row in rows:
		var decoded := Marshalls.base64_to_raw(row)
		if decoded.size() != dimensions.x:
			return PackedByteArray()
		bytes.append_array(decoded)
	return bytes

func cell_at(x: int, y: int) -> int:
	return cells[y * size.x + x] & 3

# A cooling-platform failure changes the same geometry used by rendering,
# collision, placement, and pathfinding. Flying units retain their escape route.
func collapse_platform(shapes: Array) -> void:
	for y in size.y:
		for x in size.x:
			var point := Vector2(x + 0.5, y + 0.5)
			var affected := false
			for shape in shapes:
				if shape.has("rect"):
					var r: Array = shape.rect
					affected = affected or Rect2(r[0], r[1], r[2], r[3]).has_point(point)
				elif shape.has("circle"):
					var c: Array = shape.circle
					affected = affected or point.distance_to(Vector2(c[0], c[1])) <= c[2]
			if affected:
				cells[y * size.x + x] = WATER
				for offset in [0, 1, size.x + 1, size.x + 2]:
					heights[y * (size.x + 1) + x + offset] = 80
	_rebuild_collision_index()

func _rebuild_collision_index() -> void:
	blocked_rows.clear()
	var stride := size.x + 1
	_blocked_area.resize(stride * (size.y + 1))
	_blocked_area.fill(0)
	for y in size.y:
		var runs: Array = []
		var row_total := 0
		var x := 0
		while x < size.x:
			var kind := cell_at(x, y)
			var end := x + 1
			while end < size.x and cell_at(end, y) == kind:
				end += 1
			if kind != 0:
				runs.append([Rect2(x, y, end - x, 1), kind])
			for column in range(x + 1, end + 1):
				row_total += int(kind != 0)
				_blocked_area[(y + 1) * stride + column] = _blocked_area[y * stride + column] + row_total
			x = end
		blocked_rows.append(runs)

# Reject an open rectangle with four table reads. The detailed row-run checks
# still decide what blocks and whether a unit can move away from a cliff edge.
func may_contain_blocker(rect: Rect2) -> bool:
	return _has_blocked_cells(rect.position.x, rect.position.y, rect.end.x, rect.end.y)


func _has_blocked_cells(left: float, top: float, right: float, bottom: float) -> bool:
	var x0 := maxi(0, ceili(left) - 1)
	var x1 := mini(size.x, floori(right) + 1)
	var y0 := maxi(0, floori(top))
	var y1 := mini(size.y, floori(bottom) + 1)
	if x0 >= x1 or y0 >= y1:
		return false
	var stride := size.x + 1
	var through_bottom := _blocked_area[y1 * stride + x1] - _blocked_area[y1 * stride + x0]
	var through_top := _blocked_area[y0 * stride + x1] - _blocked_area[y0 * stride + x0]
	return through_bottom > through_top

func road_at(x: int, y: int) -> bool:
	return (cells[y * size.x + x] & ROAD) != 0

func vertex_height(x: int, y: int) -> float:
	return (float(heights[y * (size.x + 1) + x]) - 128.0) / 16.0

func elevation_at(position: Vector2) -> float:
	var point := position.clamp(Vector2.ZERO, Vector2(size))
	var x := mini(floori(point.x), size.x - 1)
	var y := mini(floori(point.y), size.y - 1)
	var u := point.x - x
	var v := point.y - y
	var a := vertex_height(x, y)
	var b := vertex_height(x + 1, y)
	var c := vertex_height(x, y + 1)
	var d := vertex_height(x + 1, y + 1)
	# Match the diagonal used by the terrain mesh.
	if u + v <= 1.0:
		return a + (b - a) * u + (c - a) * v
	return d + (c - d) * (1.0 - u) + (b - d) * (1.0 - v)

func blocks(kind: int, ignore_cliffs: bool, building: bool = false) -> bool:
	return kind == WATER or (kind == CLIFF and not ignore_cliffs) or (kind == NO_BUILD and building)

func overlaps(point: Vector2, radius: float, ignore_cliffs: bool, building: bool = false, water_only: bool = false) -> bool:
	if not _has_blocked_cells(point.x - radius, point.y - radius, point.x + radius, point.y + radius):
		return false
	for y in range(maxi(0, floori(point.y - radius)), mini(size.y, floori(point.y + radius) + 1)):
		for run in blocked_rows[y]:
			var rect: Rect2 = run[0]
			if rect.position.x > point.x + radius:
				break
			var kind: int = run[1]
			if (kind == WATER if water_only else blocks(kind, ignore_cliffs, building)) and rect.grow(radius).has_point(point):
				return true
	return false

func blocks_segment(from: Vector2, to: Vector2, radius: float, ignore_cliffs: bool, enters_rect: Callable) -> bool:
	var left := minf(from.x, to.x) - radius
	var right := maxf(from.x, to.x) + radius
	var top := minf(from.y, to.y) - radius
	var bottom := maxf(from.y, to.y) + radius
	if not _has_blocked_cells(left, top, right, bottom):
		return false
	var motion := to - from
	for y in range(maxi(0, floori(top)), mini(size.y, floori(bottom) + 1)):
		var row_left := left
		var row_right := right
		if not is_zero_approx(motion.y):
			# Restrict each row to the part of the segment that can touch it.
			var begin := clampf((y - radius - from.y) / motion.y, 0.0, 1.0)
			var end := clampf((y + 1.0 + radius - from.y) / motion.y, 0.0, 1.0)
			var entry := from.x + begin * motion.x
			var exit := from.x + end * motion.x
			row_left = minf(entry, exit) - radius - 0.001
			row_right = maxf(entry, exit) + radius + 0.001
		for run in blocked_rows[y]:
			var rect: Rect2 = run[0]
			if rect.position.x > row_right:
				break
			if rect.end.x < row_left or not blocks(run[1], ignore_cliffs):
				continue
			var margin := rect.grow(radius)
			if not enters_rect.call(from, to, margin):
				continue
			# A unit placed against the lip can move away on its own side.
			if margin.has_point(from) and not rect.has_point(from) and not enters_rect.call(from, to, rect):
				if to.distance_squared_to(to.clamp(rect.position, rect.end)) > from.distance_squared_to(from.clamp(rect.position, rect.end)):
					continue
			return true
	return false
