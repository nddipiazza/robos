extends RefCounted

class BlinkGraph extends AStar2D:
	var simulation: Node
	var footprint: float
	var reveals: Array = []
	func can_traverse(a: Vector2, b: Vector2) -> bool:
		if simulation.get_elevation_at(a) >= 1.1 or simulation.get_elevation_at(b) < 1.1 \
				or simulation.can_see_position(1, b) or simulation._has_clear_line_of_walk(a, b, footprint):
			return true
		# An uphill Blink needs vision. A future lookout can supply that vision
		# only after walking into its authored entry region.
		for trigger in reveals:
			if _inside(a, trigger.enter) and _inside(b, trigger.reveal):
				return true
		return false
	func _inside(point: Vector2, shapes: Array) -> bool:
		for shape in shapes:
			if shape.has("circle"):
				if point.distance_to(Vector2(shape.circle[0], shape.circle[1])) <= float(shape.circle[2]):
					return true
			else:
				var r: Array = shape.rect
				if Rect2(r[0], r[1], r[2], r[3]).has_point(point):
					return true
		return false
	func _compute_cost(from_id: int, to_id: int) -> float:
		var a := get_point_position(from_id)
		var b := get_point_position(to_id)
		# Prefer walking around a bend to jumping onto an unseen cliff.
		return a.distance_to(b) + (0.0 if simulation._has_clear_line_of_walk(a, b, footprint) else 80.0)
	func _estimate_cost(from_id: int, to_id: int) -> float:
		return get_point_position(from_id).distance_to(get_point_position(to_id))

# Terrain-only planning for a hero who can Blink. This never chooses an enemy
# target. The pilot still checks current player vision before casting each step.
static func route(sim: Node, from: Vector2, to: Vector2, radius: float, reveals: Array = []) -> Array[Vector2]:
	var graph := BlinkGraph.new()
	graph.simulation = sim
	graph.footprint = radius
	graph.reveals = reveals
	var cells := {}
	var id := 0
	for y in range(2, int(sim.map_height), 4):
		for x in range(2, int(sim.map_width), 4):
			var at := Vector2(x, y)
			if sim._is_point_blocked_by_static(at, radius):
				continue
			graph.add_point(id, at)
			cells[Vector2i(x, y)] = id
			id += 1
	for cell in cells:
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				if dx * dx + dy * dy > 19:
					continue
				var other: Vector2i = cell + Vector2i(dx, dy) * 4
				if cells.has(other) and cells[other] > cells[cell]:
					if graph.can_traverse(Vector2(cell), Vector2(other)):
						graph.connect_points(cells[cell], cells[other], false)
					if graph.can_traverse(Vector2(other), Vector2(cell)):
						graph.connect_points(cells[other], cells[cell], false)
	var start := id
	graph.add_point(start, from)
	graph.add_point(start + 1, to)
	for cell in cells:
		var point := Vector2(cell)
		if point.distance_to(from) <= 17.5:
			if graph.can_traverse(from, point):
				graph.connect_points(start, cells[cell], false)
		if point.distance_to(to) <= 17.5:
			if graph.can_traverse(point, to):
				graph.connect_points(cells[cell], start + 1, false)
	var result: Array[Vector2] = []
	for point in graph.get_point_path(start, start + 1):
		result.append(point)
	return result
