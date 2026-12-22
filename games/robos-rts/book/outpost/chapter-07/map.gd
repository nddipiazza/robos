class_name Map
## Converts between map points (Vector2) and world points (Vector3).
##
## The map is a flat rectangle. A map point (x, y) sits on the ground at
## world (x, 0, y), so map "y" becomes world "z".

const SIZE := Vector2(64, 40)


static func to_world(map_point: Vector2, height := 0.0) -> Vector3:
	return Vector3(map_point.x, height, map_point.y)


static func to_map(world_point: Vector3) -> Vector2:
	return Vector2(world_point.x, world_point.z)
