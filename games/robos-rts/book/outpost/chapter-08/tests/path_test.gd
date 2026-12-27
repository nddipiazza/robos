extends SceneTree
## Sends units across the ridge and checks three things: they get there,
## none of them ever stands inside a rock, and they end up not overlapping.

const SimScript := preload("res://sim.gd")


func _initialize() -> void:
	var sim: Node = SimScript.new()
	sim.start(7)
	sim.ais.clear()   # only our units move in this test
	sim.step()   # the first tick builds the grid

	var route: Array[Vector2] = sim.nav.find_path(Vector2(30, 18), Vector2(50, 28))
	print("Route across the ridge: ", route)

	sim.issue_command({"type": "move", "team": 1, "ids": [1, 2, 3, 4, 5, 6, 7],
			"target": Vector2(50, 10), "queue": false})
	var ok := true
	for i in 400:
		sim.step()
		for id in sim.units:
			var unit: Dictionary = sim.units[id]
			for rock in sim.rocks:
				if unit.pos.distance_to(rock.pos) < rock.radius:
					print("FAIL: unit %d is inside a rock on tick %d" % [id, sim.tick])
					ok = false

	for id in sim.units:
		var unit: Dictionary = sim.units[id]
		if sim.is_building(unit) or unit.team != 1:
			continue
		if not unit.orders.is_empty() or unit.pos.distance_to(Vector2(50, 10)) > 4.0:
			print("FAIL: unit %d did not arrive, it is at %s" % [id, unit.pos])
			ok = false
		for other_id in sim.units:
			var other: Dictionary = sim.units[other_id]
			if sim.is_building(other) or other.team != 1:
				continue
			var min_dist: float = Defs.KINDS[unit.kind].radius + Defs.KINDS[other.kind].radius
			if other_id > id and unit.pos.distance_to(other.pos) < min_dist * 0.9:
				print("FAIL: units %d and %d overlap" % [id, other_id])
				ok = false

	print("PASS: every unit went around the rocks" if ok else "FAIL")
	sim.free()
	quit(0 if ok else 1)