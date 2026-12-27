extends SceneTree
## Plays the same short match twice, at two different frame rates,
## and checks that both runs end in exactly the same state.

const SimScript := preload("res://sim.gd")
const END_TICK := 900

# The player's commands, and the tick each one is given on. Unit 8 is the base.
const COMMANDS := {
	10: {"type": "harvest", "team": 1, "ids": [1, 2, 3, 4], "target": Vector2(5, 20), "crystal": 3, "queue": false},
	20: {"type": "train", "team": 1, "ids": [8], "kind": "worker", "queue": false},
	30: {"type": "move", "team": 1, "ids": [5, 6, 7], "target": Vector2(50, 30), "queue": false},
	45: {"type": "move", "team": 1, "ids": [5, 6, 7], "target": Vector2(30, 8), "queue": true},
	400: {"type": "build", "team": 1, "ids": [2], "kind": "depot", "target": Vector2(24, 27), "queue": false},
	420: {"type": "move", "team": 1, "ids": [8], "target": Vector2(9, 20), "queue": false},
}


func _initialize() -> void:
	var slow := _play(1.0 / 30.0)
	var fast := _play(1.0 / 144.0)
	print("30 fps:  tick %d, state %d" % [slow.tick, slow.state_hash()])
	print("144 fps: tick %d, state %d" % [fast.tick, fast.state_hash()])
	var same: bool = slow.state_hash() == fast.state_hash()
	print("PASS: both runs match" if same else "FAIL: the runs drifted apart")
	slow.free()
	fast.free()
	quit(0 if same else 1)


func _play(frame_time: float) -> Node:
	var sim: Node = SimScript.new()
	sim.start(7)
	var last_tick := -1
	while sim.tick < END_TICK:
		# Give each command once, just before its tick runs.
		if sim.tick != last_tick:
			last_tick = sim.tick
			if COMMANDS.has(sim.tick):
				sim.issue_command(COMMANDS[sim.tick])
		sim._process(frame_time)
	return sim