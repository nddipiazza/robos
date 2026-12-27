extends SceneTree
## Two computers show the same two seconds of play. Their frames arrive at
## slightly different times. Does the unit end up in the same place?

const STEADY := [1.0 / 60.0]
const BUMPY := [0.012, 0.021, 0.017, 0.033]


func _initialize() -> void:
	print("Moving a little every frame:")
	print("  steady 60 fps: ", _walk_per_frame(STEADY))
	print("  bumpy frames:  ", _walk_per_frame(BUMPY))
	print("Moving in fixed ticks:")
	print("  steady 60 fps: ", _walk_fixed_ticks(STEADY))
	print("  bumpy frames:  ", _walk_fixed_ticks(BUMPY))
	quit()


# A unit walks east at 6 units per second. Half a second in, the player
# orders it north. After two seconds, where is it?
func _walk_per_frame(frame_times: Array) -> Vector2:
	var pos := Vector2.ZERO
	var target := Vector2(100, 0)
	var time := 0.0
	var turned := false
	var i := 0
	while time < 2.0:
		var delta: float = frame_times[i % frame_times.size()]
		i += 1
		if time >= 0.5 and not turned:
			target = Vector2(pos.x, -100)
			turned = true
		pos = pos.move_toward(target, 6.0 * delta)
		time += delta
	return pos


func _walk_fixed_ticks(frame_times: Array) -> Vector2:
	const TICK_DT := 1.0 / 20.0
	var pos := Vector2.ZERO
	var target := Vector2(100, 0)
	var accumulator := 0.0
	var tick := 0
	var i := 0
	while tick < 40:
		accumulator += frame_times[i % frame_times.size()]
		i += 1
		while accumulator >= TICK_DT and tick < 40:
			if tick == 10:
				target = Vector2(pos.x, -100)
			pos = pos.move_toward(target, 6.0 * TICK_DT)
			accumulator -= TICK_DT
			tick += 1
	return pos
