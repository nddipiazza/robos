class_name Nav
extends RefCounted
## Finds walkable routes across the map with Godot's AStarGrid2D.
##
## The map is cut into 1 x 1 cells. A cell is solid when a unit standing on
## its centre would touch a rock.

const CLEARANCE := 0.6     # the radius of the widest unit
const SEARCH_LIMIT := 12   # how far to look for an open cell near a blocked one

var grid := AStarGrid2D.new()


func rebuild(rocks: Array[Dictionary]) -> void:
	grid = AStarGrid2D.new()
	grid.region = Rect2i(0, 0, int(Map.SIZE.x), int(Map.SIZE.y))
	grid.cell_size = Vector2.ONE
	grid.offset = Vector2(0.5, 0.5)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for rock in rocks:
		_mark_circle(rock.pos, rock.radius + CLEARANCE)


func _mark_circle(center: Vector2, reach: float) -> void:
	for x in range(floori(center.x - reach), ceili(center.x + reach) + 1):
		for y in range(floori(center.y - reach), ceili(center.y + reach) + 1):
			var cell := Vector2i(x, y)
			if grid.is_in_boundsv(cell) and grid.get_point_position(cell).distance_to(center) < reach:
				grid.set_point_solid(cell)


func is_walkable(point: Vector2) -> bool:
	var cell := Vector2i(point.floor())
	return grid.is_in_boundsv(cell) and not grid.is_point_solid(cell)


## A list of points from `from` to `to` that goes around rocks.
## The unit's own position is not included; the last point is where it stops.
func find_path(from: Vector2, to: Vector2) -> Array[Vector2]:
	var start := _nearest_open_cell(from)
	var goal := _nearest_open_cell(to)
	var path: Array[Vector2] = []
	for point in grid.get_point_path(start, goal, true):
		path.append(point)
	# Finish on the exact click, not on the centre of its cell.
	if not path.is_empty() and _cell_of(to) == goal and path.back() == grid.get_point_position(goal):
		path.append(to)
	return _smooth(from, path)


func _cell_of(point: Vector2) -> Vector2i:
	return Vector2i(
		clampi(floori(point.x), 0, grid.region.size.x - 1),
		clampi(floori(point.y), 0, grid.region.size.y - 1))


func _nearest_open_cell(point: Vector2) -> Vector2i:
	var center := _cell_of(point)
	for ring in SEARCH_LIMIT:
		var best := center
		var best_dist := INF
		for x in range(center.x - ring, center.x + ring + 1):
			for y in range(center.y - ring, center.y + ring + 1):
				var cell := Vector2i(x, y)
				if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell):
					continue
				var dist := grid.get_point_position(cell).distance_squared_to(point)
				if dist < best_dist:
					best = cell
					best_dist = dist
		if best_dist < INF:
			return best
	return center


## Skips every waypoint the unit can reach in a straight line anyway.
func _smooth(from: Vector2, points: Array[Vector2]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var anchor := from
	var i := 0
	while i < points.size():
		var furthest := i
		while furthest + 1 < points.size() and has_line_of_walk(anchor, points[furthest + 1]):
			furthest += 1
		result.append(points[furthest])
		anchor = points[furthest]
		i = furthest + 1
	return result


## True when every step along the straight line from a to b is walkable.
func has_line_of_walk(a: Vector2, b: Vector2) -> bool:
	var steps := ceili(a.distance_to(b) / 0.25)
	for i in range(1, steps + 1):
		if not is_walkable(a.lerp(b, float(i) / steps)):
			return false
	return true