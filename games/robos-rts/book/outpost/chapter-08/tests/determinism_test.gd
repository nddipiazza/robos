extends SceneTree
## Lets two computer players fight a whole match, twice, at two different
## frame rates, and checks that both matches end in exactly the same state.

const SimScript := preload("res://sim.gd")
const MAX_TICKS := 20 * 60 * 20   # give up after 20 minutes of game time


func _initialize() -> void:
	var slow := _play(1.0 / 30.0)
	var fast := _play(1.0 / 144.0)
	for run in [slow, fast]:
		print("Team %d won on tick %d (%d:%02d), state %d" % [run.winner, run.tick,
				run.tick / 20 / 60, run.tick / 20 % 60, run.state_hash()])
	var same: bool = slow.winner != 0 and slow.state_hash() == fast.state_hash()
	print("PASS: both matches ended the same way" if same else "FAIL: the matches drifted apart")
	slow.free()
	fast.free()
	quit(0 if same else 1)


func _play(frame_time: float) -> Node:
	var sim: Node = SimScript.new()
	sim.start(7)
	sim.ais.append(EnemyAI.new(sim, 1))   # the same AI can play your side too
	while sim.running and sim.tick < MAX_TICKS:
		sim._process(frame_time)
	return sim