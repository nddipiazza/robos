extends RefCounted

# Campaign-road planning uses the authored terrain, never enemy unit positions.
# Short attack-move clicks then discover and fight blockers through normal vision.
static func route(sim: Node, from: Vector2, to: Vector2, radius: float) -> Array[Vector2]:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, ceili(sim.map_width / 2), ceili(sim.map_height / 2))
	grid.cell_size = Vector2(2, 2)
	grid.offset = Vector2(1, 1)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for y in grid.region.size.y:
		for x in grid.region.size.x:
			var at := Vector2(x * 2 + 1, y * 2 + 1)
			grid.set_point_solid(Vector2i(x, y), sim.terrain_grid.overlaps(at, radius, false))
	var start := Vector2i((from / 2).floor()).clamp(Vector2i.ZERO, grid.region.size - Vector2i.ONE)
	var goal := Vector2i((to / 2).floor()).clamp(Vector2i.ZERO, grid.region.size - Vector2i.ONE)
	grid.set_point_solid(start, false)
	grid.set_point_solid(goal, false)
	var path := grid.get_point_path(start, goal)
	var result: Array[Vector2] = []
	if path.is_empty():
		return result
	var previous := from
	var index := 1
	while index < path.size():
		var last := index
		while last + 1 < path.size() and previous.distance_to(path[last + 1]) <= 12 \
				and not sim.terrain_grid.blocks_segment(previous, path[last + 1], radius, false, sim._walk_segment_enters_rect):
			last += 1
		result.append(path[last])
		previous = path[last]
		index = last + 1
	return result
