extends SceneTree

const AIRBORNE := 1
const STRUCTURE := 2
const WALKABLE_STRUCTURE := 4
const BURROWED := 8
const BURROW_MOBILE := 16
const MINERAL_WALKER := 32
const MARCHING := 64
const REACH_SCALES := [0.92, 1.55, 2.0]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or GDExtensionManager.load_extension(args[0]) != GDExtensionManager.LOAD_STATUS_OK:
		push_error("Could not load the Starfall C++ extension")
		quit(1)
		return

	var sim := root.get_node("SimEngine")
	var crowd: Object = ClassDB.instantiate("StarfallCrowdGrid")
	var rng := RandomNumberGenerator.new()
	rng.seed = 917
	var queries := 0
	for phase in range(12):
		sim.tick = phase
		var tags := PackedInt64Array()
		var positions := PackedVector2Array()
		var radii := PackedFloat64Array()
		var flags := PackedInt32Array()
		var bodies: Array[Dictionary] = []
		var bins := [{}, {}]
		var max_radii := [0.0, 0.0]
		var mineral_walkers := {}
		var marching_tags := {}

		for index in range(400):
			# Mix ground and air in a crowded area that spans the origin.
			var tag := 1 + ((index * 73) % 400)
			var position := Vector2(rng.randf_range(-13.0, 13.0), rng.randf_range(-13.0, 13.0))
			var radius := rng.randf_range(0.25, 1.6)
			var layer := int(index % 13 == 0)
			var structure := index % 19 == 0
			var walkable := structure and index % 2 == 0
			var buried := layer == 0 and index % 11 == 0
			var burrow_mobile := buried and index % 2 == 0
			var mineral := layer == 0 and index % 7 == 0
			var marching := layer == 0 and index % 3 == 0
			var body := {
				"tag": tag, "pos": position, "radius": radius,
				"burrowed": buried, "burrow_mobile": burrow_mobile,
			}
			tags.append(tag)
			positions.append(position)
			radii.append(radius)
			flags.append(
				(AIRBORNE if layer else 0) | (STRUCTURE if structure else 0)
				| (WALKABLE_STRUCTURE if walkable else 0) | (BURROWED if buried else 0)
				| (BURROW_MOBILE if burrow_mobile else 0) | (MINERAL_WALKER if mineral else 0)
				| (MARCHING if marching else 0))
			bodies.append(body)
			max_radii[layer] = maxf(max_radii[layer], radius)
			if mineral:
				mineral_walkers[tag] = true
			if marching:
				marching_tags[tag] = true
			if not walkable:
				var cell := Vector2i((position / sim.COLLISION_CELL_SIZE).floor())
				if not bins[layer].has(cell):
					bins[layer][cell] = []
				var script_flags: int = sim.COLLISION_BURIED if buried else 0
				if structure:
					script_flags |= sim.COLLISION_STRUCTURE | sim.COLLISION_UNDERGROUND
				else:
					if mineral:
						script_flags |= sim.COLLISION_MINERAL
					if burrow_mobile:
						script_flags |= sim.COLLISION_UNDERGROUND
				bins[layer][cell].append([body, tag, radius, script_flags])

		if not crowd.rebuild(tags, positions, radii, flags):
			push_error("Native grid rejected a valid body batch")
			quit(1)
			return

		for index in range(bodies.size()):
			var body := bodies[index]
			var layer := int((flags[index] & AIRBORNE) != 0)
			if index % 5 == 0:
				# Move across a cell boundary while both indexes retain the original bins.
				body.pos += Vector2(4.25, -1.25)
				if not crowd.set_position(body.tag, body.pos):
					push_error("Native grid lost body %d" % body.tag)
					quit(1)
					return
			for reach_scale in REACH_SCALES:
				var expected := PackedInt64Array()
				for neighbor in sim._nearby_collision_bodies(body, bins[layer], max_radii[layer],
						reach_scale, mineral_walkers, marching_tags):
					expected.append(neighbor.tag)
				var actual: PackedInt64Array = crowd.neighbors(body.tag, body.pos, body.radius,
						flags[index], reach_scale, phase)
				if actual != expected:
					push_error("Collision query differed at tick %d, tag %d, reach %f\nC++: %s\nGDScript: %s"
							% [phase, body.tag, reach_scale, str(actual), str(expected)])
					quit(1)
					return
				queries += 1

	print("Native/GDScript collision parity passed %d ordered query comparisons" % queries)
	quit()
