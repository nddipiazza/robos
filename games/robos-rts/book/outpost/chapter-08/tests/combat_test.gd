extends SceneTree
## Two small fights with no window and no computer player. One soldier
## shoots an enemy worker, and we check the time between hits. Then three
## soldiers attack-move into the enemy base, and we check that we win.

const SimScript := preload("res://sim.gd")


func _initialize() -> void:
	var sim: Node = SimScript.new()
	sim.start(7)
	sim.ais.clear()   # the enemy stands still, so the test stays simple
	var ok := true

	var hits: Array[int] = []
	var on_hit := func(_attacker, target):
		hits.append(sim.tick)
		print("Tick %d: the worker is hit, %d hp left" % [sim.tick, target.hp])
	sim.shot_fired.connect(on_hit)
	sim.issue_command({"type": "attack", "team": 1, "ids": [5], "enemy": 9,
			"target": sim.units[9].pos, "queue": false})
	while sim.units.has(9) and sim.tick < 600:
		sim.step()
	var soldier: Dictionary = Defs.KINDS.soldier
	var period: int = sim.ticks_for(soldier.windup) + sim.ticks_for(soldier.cooldown)
	for i in range(1, hits.size()):
		if hits[i] - hits[i - 1] != period:
			print("FAIL: hits %d ticks apart, expected %d" % [hits[i] - hits[i - 1], period])
			ok = false
	ok = ok and not sim.units.has(9) and hits.size() == 7
	sim.shot_fired.disconnect(on_hit)

	sim.issue_command({"type": "attack_move", "team": 1, "ids": [5, 6, 7],
			"target": Vector2(49, 20), "queue": false})
	while sim.winner == 0 and sim.tick < 4000:
		sim.step()
	print("Winner: team %d on tick %d" % [sim.winner, sim.tick])
	ok = ok and sim.winner == 1

	print("PASS: soldiers fight and win" if ok else "FAIL")
	sim.free()
	quit(0 if ok else 1)