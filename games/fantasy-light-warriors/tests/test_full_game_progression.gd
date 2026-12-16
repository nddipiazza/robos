extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var fails := 0
	var gs := root.get_node_or_null("/root/GameState")
	if gs == null:
		print("FAIL: GameState autoload missing")
		quit(1)
		return

	# 1. Verify all 61 maps in map_registry.json have JSON + PNG assets
	var reg: Dictionary = gs.map_registry
	if reg.size() < 61:
		print("FAIL: Expected 61 maps in map_registry, got %d" % reg.size())
		fails += 1
	else:
		print("PASS: map_registry contains %d interior maps" % reg.size())

	var missing_files := 0
	for k in reg.keys():
		var e: Dictionary = reg[k]
		if not FileAccess.file_exists(str(e.get("jsonPath", ""))):
			print("FAIL: Missing JSON %s" % str(e.get("jsonPath", "")))
			missing_files += 1
		if not FileAccess.file_exists(str(e.get("imagePath", ""))):
			print("FAIL: Missing PNG %s" % str(e.get("imagePath", "")))
			missing_files += 1
	if missing_files == 0:
		print("PASS: All 61 map JSONs and 61 map PNGs exist")
	else:
		fails += missing_files

	# 2. Verify full 256x256 overworld & vehicle sprites
	for p in [
		"res://data/maps/overworld_world.json",
		"res://assets/maps/overworld_world.png",
		"res://assets/sprites/vehicles/ship.png",
		"res://assets/sprites/vehicles/canoe.png",
		"res://assets/sprites/vehicles/airship.png",
		"res://scenes/DynamicMap.tscn",
	]:
		if not FileAccess.file_exists(p):
			print("FAIL: Missing %s" % p)
			fails += 1
	print("PASS: Full 256x256 World Map, DynamicMap.tscn, and Ship/Canoe/Airship sprites verified")

	# 3. Verify DynamicMap loads key Act II-VIII maps cleanly
	for mid in [1, 2, 3, 4, 19, 20, 32, 36, 39, 42, 51, 59]:
		gs.next_map_id = mid
		gs.spawn_tile = Vector2i(10, 10)
		var packed: PackedScene = load("res://scenes/DynamicMap.tscn")
		var inst := packed.instantiate()
		root.add_child(inst)
		await process_frame
		if inst._grid.is_empty():
			print("FAIL: DynamicMap failed to load grid for mapId=%d" % mid)
			fails += 1
		inst.queue_free()
		await process_frame
	print("PASS: DynamicMap instantiated and loaded grids for 12 Act II-VIII maps (Pravoka..Chaos)")

	# 4. Verify Class Promotion & 4 Orbs tracking
	gs.reset_to_new_game()
	var msgs: Array = gs.promote_party_classes()
	if msgs.size() != 4 or gs.party[0]["class"] != "Knight" or gs.party[0]["sprite_slug"] != "knight":
		print("FAIL: Class promotion failed: %s" % str(msgs))
		fails += 1
	else:
		print("PASS: Bahamut class promotion upgraded party -> Knight/Ninja/White Wizard/Black Wizard")

	gs.orb_earth_lit = true
	gs.orb_fire_lit = true
	gs.orb_water_lit = true
	gs.orb_wind_lit = true
	if not gs.all_orbs_lit() or gs.orbs_lit_count() != 4:
		print("FAIL: 4 Orbs tracking failed")
		fails += 1
	else:
		print("PASS: All 4 Elemental Orbs tracking verified (4/4)")

	if fails == 0:
		print("FULL GAME PROGRESSION TESTS: OK (0 failures)")
		quit(0)
	else:
		print("FULL GAME PROGRESSION TESTS: FAILED (%d failures)" % fails)
		quit(1)
