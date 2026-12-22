extends SceneTree
## Plays a tiny economy with no window: four workers mine, the base trains
## a worker, and a worker builds a depot. Prints what happens along the way.

const SimScript := preload("res://sim.gd")


func _initialize() -> void:
	var sim: Node = SimScript.new()
	sim.start(7)
	sim.ais.clear()   # the computer stays out of this test
	var me: Dictionary = sim.players[1]
	var ok := true

	sim.issue_command({"type": "harvest", "team": 1, "ids": [1, 2, 3, 4],
			"target": Vector2(5, 20), "crystal": 3, "queue": false})
	_run(sim, sim.ticks_for(30.0))
	print("After 30 seconds of mining: %d crystal" % me.crystal)
	ok = ok and me.crystal > 100

	sim.issue_command({"type": "train", "team": 1, "ids": [8], "kind": "worker", "queue": false})
	sim.issue_command({"type": "build", "team": 1, "ids": [2], "kind": "depot",
			"target": Vector2(24, 27), "queue": false})
	print("Ordered a worker and a depot: supply %d / %d" % [me.supply_used, me.supply_cap])

	_run(sim, sim.ticks_for(25.0))
	var workers := 0
	var depots := 0
	for id in sim.units:
		var unit: Dictionary = sim.units[id]
		if unit.team != 1:
			continue
		if unit.kind == "worker":
			workers += 1
		elif unit.kind == "depot" and unit.built:
			depots += 1
	print("25 seconds later: %d workers, %d finished depot, supply %d / %d" % [
			workers, depots, me.supply_used, me.supply_cap])
	ok = ok and workers == 5 and depots == 1 and me.supply_cap == 18

	print("PASS: the economy works" if ok else "FAIL: something in the economy is off")
	sim.free()
	quit(0 if ok else 1)


func _run(sim: Node, ticks: int) -> void:
	for i in ticks:
		sim.step()