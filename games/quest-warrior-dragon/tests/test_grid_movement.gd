extends SceneTree

const GridMovement = preload("res://scripts/GridMovement.gd")

var _failures: int = 0


func _initialize() -> void:
	var mover := GridMovement.new()
	var start := Vector2i(5, 7)
	var destination := Vector2i(5, 8)
	var next_cell := Vector2i(5, 9)
	var start_camera := Vector2(88, 120)
	var target_camera := Vector2(88, 136)
	var can_enter := func(tile: Vector2i) -> bool: return tile == destination or tile == next_cell
	mover._hero_tile = start
	mover._cam_world = start_camera

	_check(not mover._try_grid_step(start + Vector2i.LEFT, can_enter, Vector2(72, 120)), "Reject a blocked tile")
	_check(mover._hero_tile == start and mover._cam_world == start_camera, "A rejected step leaves the position unchanged")
	_check(not mover._advance_grid_step(1.0), "A rejected step never finishes")

	_check(mover._try_grid_step(destination, can_enter, target_camera), "Accept a walkable tile")
	_check(mover._hero_tile == destination and mover._hero_moving, "Commit the cell before interpolating")
	_check(not mover._try_grid_step(next_cell, can_enter, Vector2(88, 152)), "Reject a second step while moving")
	_check(not mover._advance_grid_step(0.5), "Half a step has not finished")
	_check(mover._cam_world.is_equal_approx(start_camera.lerp(target_camera, 0.5)), "Interpolate toward the map-supplied camera target")
	_check(mover._advance_grid_step(1.0), "Complete an accepted step")
	_check(mover._cam_world == target_camera and not mover._hero_moving, "Clamp to the target and release movement")
	_check(not mover._advance_grid_step(1.0), "Report completion only once")
	_check(mover._try_grid_step(next_cell, can_enter, Vector2(88, 152)), "Allow a new step after arrival")

	mover.free()
	for map_name in ["ThroneRoom", "Castle1F", "WorldMap", "CharlockCastleB4", "GarinhamB4"]:
		var scene: PackedScene = load("res://scenes/%s.tscn" % map_name)
		var map := scene.instantiate()
		_check(map is GridMovement, "%s inherits the shared grid movement" % map_name)
		map.free()
	quit(1 if _failures else 0)


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS ", message)
	else:
		push_error(message)
		_failures += 1
