extends SceneTree
## Mega-Fast Headless Full-Game Walk Test (Acts I through VIII — Coneria to Chaos!)
##
## Proves that using real directional steps, interactions, teleports, Bridge, Ship,
## Canal, Canoe, and Airship (with random encounters disabled, unlimited gold, and
## auto-completed story boss battles), a player can walk to EVERY objective in the
## FF1 walkthrough and complete the entire game from TitleScreen to Chaos Victory!

var _gs: Node
var _total_steps: int = 0
var _milestones: Array = []
var _trace_frames: Array = []

func _init() -> void:
	call_deferred("_run")

func _record_trace_frame(banner: String = "", hold: int = 1) -> void:
	var sc := _sc()
	if sc == null or _gs == null:
		return
	var slug := "fighter"
	if not _gs.party.is_empty():
		slug = str(_gs.party[0].get("sprite_slug", "fighter"))
	var veh := "walk"
	if sc.map_key_id == "overworld":
		if _gs.in_airship:
			veh = "airship"
		elif _gs.in_ship:
			veh = "ship"
		elif _gs.canoe_obtained and sc._is_river_tile(sc._hero_tile.x, sc._hero_tile.y):
			veh = "canoe"
	_trace_frames.append({
		"map_id": _gs.current_map_id,
		"map": sc.map_key_id,
		"x": sc._hero_tile.x,
		"y": sc._hero_tile.y,
		"veh": veh,
		"slug": slug,
		"steps": _total_steps,
		"orbs": _gs.orbs_lit_count(),
		"banner": banner,
		"hold": hold,
	})

func _sc() -> Node:
	return current_scene

func _wait_frames(n: int = 2) -> void:
	for _i in range(n):
		await process_frame

func _wait_scene_change(prev_sc: Node, max_frames: int = 30) -> Node:
	for _i in range(max_frames):
		await process_frame
		if current_scene != null and current_scene != prev_sc:
			await _wait_frames(2)
			return current_scene
	return current_scene

func _auto_clear_dialogs_and_battles() -> void:
	for _guard in range(60):
		var sc := _sc()
		if sc == null:
			await _wait_frames(1)
			continue
		if sc.get("_battle_active"):
			# Auto-win required story boss battle immediately!
			for e in sc._btl_enemies:
				if e is Dictionary:
					e["hp"] = 0
			sc._btl_victory()
			await _wait_frames(1)
			for _p in range(10):
				if sc.get("_battle_active"):
					sc._btl_next_end_page()
					await _wait_frames(1)
				else:
					break
			continue
		if sc.get("_dialog_active"):
			sc._advance_dialog()
			await _wait_frames(1)
			continue
		break

func _find_path_avoiding_teleports(sc: Node, goal: Vector2i, avoid_tps: bool = true) -> Array[Vector2i]:
	var start: Vector2i = sc._hero_tile
	if start == goal:
		return []
	var tp_set: Dictionary = {}
	if avoid_tps:
		for tp in sc._teleports:
			if tp is Dictionary:
				tp_set[Vector2i(int(tp.get("x", -1)), int(tp.get("y", -1)))] = true
		for tr in sc._doors_shops:
			if tr is Dictionary and tr.get("shopId") != null and int(tr.get("shopId", 0)) > 0:
				tp_set[Vector2i(int(tr.get("x", -1)), int(tr.get("y", -1)))] = true

	var queue: Array[Vector2i] = [start]
	var came_from: Dictionary = {start: Vector2i(-1, -1)}
	var head := 0
	var found := false
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if cur == goal:
			found = true
			break
		for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var nxt: Vector2i = sc._wrap_tile(cur + d)
			if came_from.has(nxt):
				continue
			if nxt != goal and tp_set.has(nxt):
				continue
			if nxt == goal or sc._is_walkable(nxt.x, nxt.y):
				came_from[nxt] = cur
				queue.append(nxt)
	if not found:
		return []
	var rev: Array[Vector2i] = []
	var p: Vector2i = goal
	while p != start:
		rev.append(p)
		p = came_from[p]
	rev.reverse()
	return rev

func _walk_to(goal: Vector2i, label: String, expect_scene_change: bool = false, adjacent: bool = false) -> bool:
	var sc := _sc()
	var target := goal
	if adjacent:
		var best_path: Array[Vector2i] = []
		var tp_avoid: Dictionary = {}
		for tp in sc._teleports:
			if tp is Dictionary:
				tp_avoid[Vector2i(int(tp.get("x", -1)), int(tp.get("y", -1)))] = true
		for d: Vector2i in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var cand: Vector2i = goal + d
			if tp_avoid.has(cand):
				continue
			if sc._is_walkable(cand.x, cand.y):
				var p := _find_path_avoiding_teleports(sc, cand, true)
				if not p.is_empty() or cand == sc._hero_tile:
					if best_path.is_empty() or p.size() < best_path.size():
						best_path = p
						target = cand
		if target == goal and sc._hero_tile.distance_to(Vector2(goal)) > 1.5:
			print("FAIL [%s]: No walkable tile adjacent to %s from %s on %s" % [label, str(goal), str(sc._hero_tile), sc.map_key_id])
			return false

	var path := _find_path_avoiding_teleports(sc, target, true)
	if path.is_empty() and sc._hero_tile != target:
		path = _find_path_avoiding_teleports(sc, target, false)
	if path.is_empty() and sc._hero_tile != target:
		print("FAIL [%s]: No path from %s to %s on %s (mapId=%d, ship=%s, canoe=%s, air=%s)" % [
			label, str(sc._hero_tile), str(target), sc.map_key_id, _gs.current_map_id,
			str(_gs.in_ship), str(_gs.canoe_obtained), str(_gs.in_airship)
		])
		return false

	var start_sc := sc
	for step_tile in path:
		var dir: Vector2i = step_tile - sc._hero_tile
		if dir.x > 1: dir.x = -1
		elif dir.x < -1: dir.x = 1
		if dir.y > 1: dir.y = -1
		elif dir.y < -1: dir.y = 1
		sc._step_direction(dir)
		sc._view_tile = Vector2(sc._hero_tile)
		_total_steps += 1
		if _total_steps % 35 == 0:
			_record_trace_frame("", 1)
		if sc.get("_dialog_active") or sc.get("_battle_active"):
			await _auto_clear_dialogs_and_battles()
		if current_scene != start_sc:
			break
	if expect_scene_change:
		await _wait_scene_change(start_sc, 20)
	else:
		await _wait_frames(1)
	return true

func _walk_and_talk_oid(oid: int, label: String) -> bool:
	var sc := _sc()
	var npc_pos := Vector2i(-1, -1)
	for n in sc._npcs:
		if n is Dictionary and int(n.get("objectId", -1)) == oid:
			npc_pos = Vector2i(int(n["x"]), int(n["y"]))
			break
	if npc_pos == Vector2i(-1, -1):
		print("FAIL [%s]: NPC oid=%d not found on %s" % [label, oid, sc.map_key_id])
		return false
	return await _walk_and_talk(npc_pos, label)

func _walk_and_talk(npc_pos: Vector2i, label: String) -> bool:
	if not await _walk_to(npc_pos, label, false, true):
		return false
	var sc := _sc()
	sc._hero_facing = npc_pos - sc._hero_tile
	sc._cmd_talk()
	await _wait_frames(1)
	await _auto_clear_dialogs_and_battles()
	await _wait_frames(2)
	return true

func _walk_and_open_chest(chest_pos: Vector2i, label: String) -> bool:
	if not await _walk_to(chest_pos, label, false, true):
		return false
	var sc := _sc()
	sc._hero_facing = chest_pos - sc._hero_tile
	sc._cmd_search()
	await _wait_frames(1)
	await _auto_clear_dialogs_and_battles()
	return true

func _record(step_name: String) -> void:
	var sc := _sc()
	_record_trace_frame(step_name, 14)
	var rec := {
		"milestone": step_name,
		"map": sc.map_key_id if sc else "",
		"map_id": _gs.current_map_id,
		"tile": [sc._hero_tile.x, sc._hero_tile.y] if sc else [0, 0],
		"total_steps": _total_steps,
		"orbs_lit": _gs.orbs_lit_count(),
	}
	_milestones.append(rec)
	print("PASS [%02d] %-48s | map=%-22s pos=%-9s steps=%d orbs=%d/4" % [
		_milestones.size(), step_name, rec["map"], str(sc._hero_tile), _total_steps, _gs.orbs_lit_count()
	])

func _disembark_ship() -> void:
	var sc := _sc()
	if not _gs.in_ship:
		return
	for d: Vector2i in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var nxt: Vector2i = sc._hero_tile + d
		if nxt.y >= 0 and nxt.y < sc._grid.size() and nxt.x >= 0 and nxt.x < (sc._grid[nxt.y] as Array).size():
			var tid := int(sc._grid[nxt.y][nxt.x]) & 0x7F
			var td: Dictionary = sc._tile_defs.get(tid, {})
			if bool(td.get("walkable", false)) and not bool(td.get("dock", false)) and not bool(td.get("ship", false)):
				sc._step_direction(d)
				sc._view_tile = Vector2(sc._hero_tile)
				_total_steps += 1
				return

func _sail_to_dock(dock_pos: Vector2i, label: String) -> bool:
	if not _gs.in_ship:
		if not await _walk_to(_gs.ship_pos, "Board Ship", false):
			return false
	if not await _walk_to(dock_pos, label, false):
		return false
	_disembark_ship()
	await _wait_frames(1)
	return true

func _fly_and_land_near(dest: Vector2i, label: String) -> bool:
	var sc := _sc()
	if not _gs.in_airship:
		if sc._hero_tile == _gs.airship_pos:
			sc._interact_in_front()
			await _wait_frames(1)
		else:
			if not await _walk_to(_gs.airship_pos, "Board Airship", false):
				return false
	sc = _sc()
	# Find nearest landable tile (grass, not a town/cave entrance) around dest
	var tp_set: Dictionary = {}
	for tp in sc._teleports:
		if tp is Dictionary:
			tp_set[Vector2i(int(tp.get("x", -1)), int(tp.get("y", -1)))] = true
	var land_tile := Vector2i(-1, -1)
	var best_d := 999999
	for dy in range(-12, 13):
		for dx in range(-12, 13):
			var tx := clampi(dest.x + dx, 0, 255)
			var ty := clampi(dest.y + dy, 0, 255)
			var pt := Vector2i(tx, ty)
			if tp_set.has(pt):
				continue
			var tid := int(sc._grid[ty][tx]) & 0x7F
			var td: Dictionary = sc._tile_defs.get(tid, {})
			if bool(td.get("airshipLanding", false)) or (bool(td.get("walkable", false)) and not bool(td.get("forest", false))):
				var dist: int = absi(dx) + absi(dy)
				if dist < best_d and pt != dest:
					best_d = dist
					land_tile = pt
	if land_tile == Vector2i(-1, -1):
		print("FAIL [%s]: No landable grass near %s" % [label, str(dest)])
		return false
	if not await _walk_to(land_tile, label, false):
		return false
	sc._interact_in_front()
	await _wait_frames(1)
	if _gs.in_airship:
		print("FAIL [%s]: Could not land Airship at %s" % [label, str(land_tile)])
		return false
	return true

func _exit_to_worldmap(label: String) -> bool:
	var sc := _sc()
	var cands: Array = []
	for tp in sc._teleports:
		if tp is Dictionary and str(tp.get("type", "")) in ["exit_to_overworld", "warp_previous_floor"]:
			var pt := Vector2i(int(tp["x"]), int(tp["y"]))
			cands.append({"pt": pt, "dist": abs(pt.x - sc._hero_tile.x) + abs(pt.y - sc._hero_tile.y)})
	cands.sort_custom(func(a, b): return int(a["dist"]) < int(b["dist"]))
	for i in range(min(20, cands.size())):
		var pt: Vector2i = cands[i]["pt"]
		var p := _find_path_avoiding_teleports(sc, pt, false)
		if not p.is_empty() or pt == sc._hero_tile:
			return await _walk_to(pt, label, true, false)
	print("FAIL [%s]: No exit teleport found on %s" % [label, sc.map_key_id])
	return false

func _take_stairs_to(target_map_id: int, label: String, prefer_pos: Vector2i = Vector2i(-1, -1)) -> bool:
	var sc := _sc()
	if prefer_pos != Vector2i(-1, -1):
		if await _walk_to(prefer_pos, label, true, false):
			if _gs.current_map_id == target_map_id or _sc().map_key_id != sc.map_key_id:
				return true
	for tp in sc._teleports:
		if tp is Dictionary and str(tp.get("type", "")) == "normal_teleport" and int(tp.get("targetMapId", -1)) == target_map_id:
			var pt := Vector2i(int(tp["x"]), int(tp["y"]))
			if await _walk_to(pt, label, true, false):
				if _gs.current_map_id == target_map_id or _sc().map_key_id != sc.map_key_id:
					return true
	print("FAIL [%s]: Could not take stairs to mapId=%d from %s" % [label, target_map_id, sc.map_key_id])
	return false

func _run() -> void:
	_gs = root.get_node_or_null("/root/GameState")
	_gs.reset_to_new_game()
	_gs.encounters_enabled = false
	_gs.gold = 999999
	_gs.set_party_level(30)
	_gs.first_encounter_won = true

	# Start in Coneria
	change_scene_to_file("res://scenes/Coneria.tscn")
	await _wait_frames(4)
	_record("ACT I: Start in Coneria Town")

	# 1. Exit Coneria -> WorldMap -> Coneria Castle 1F -> 2F -> King of Coneria
	if not await _walk_to(Vector2i(16, 24), "Exit Coneria", true): quit(1); return
	if not await _walk_to(Vector2i(153, 159), "Enter Coneria Castle 1F", true): quit(1); return
	if not await _take_stairs_to(24, "Climb to Coneria Castle 2F"): quit(1); return
	if not await _walk_and_talk(Vector2i(12, 4), "Talk to King of Coneria"): quit(1); return
	_record("ACT I: King of Coneria Quest Accepted")

	# 2. Exit Castle -> Walk to Temple of Fiends -> Defeat Garland & Rescue Princess Sara
	if not await _take_stairs_to(8, "Descend to Coneria Castle 1F"): quit(1); return
	if not await _walk_to(Vector2i(12, 36), "Exit Castle 1F", true): quit(1); return
	if not await _walk_to(Vector2i(130, 123), "Enter Temple of Fiends", true): quit(1); return
	if not await _walk_and_talk(Vector2i(20, 21), "Defeat Garland & Rescue Sara"): quit(1); return
	if not _gs.garland_defeated or not _gs.princess_rescued:
		print("FAIL: Garland not defeated"); quit(1); return
	_record("ACT I: Garland Defeated & Princess Sara Rescued")

	# 3. Return to Coneria Castle 2F -> King builds North Bridge + Princess Sara gives Lute
	if not await _walk_to(Vector2i(20, 30), "Exit Temple of Fiends", true): quit(1); return
	if not await _walk_to(Vector2i(153, 159), "Re-enter Coneria Castle 1F", true): quit(1); return
	if not await _take_stairs_to(24, "Climb to Castle 2F"): quit(1); return
	if not await _walk_and_talk(Vector2i(12, 4), "King builds North Bridge"): quit(1); return
	if not await _walk_and_talk(Vector2i(11, 5), "Princess Sara gives Lute"): quit(1); return
	if not _gs.bridge_built or not _gs.lute_obtained:
		print("FAIL: Bridge or Lute missing"); quit(1); return
	_record("ACT I: North Bridge Built & Lute Obtained")

	# 4. Cross North Bridge -> Walk to Pravoka -> Defeat Bikke -> Obtain SHIP!
	if not await _take_stairs_to(8, "Descend Castle 1F"): quit(1); return
	if not await _walk_to(Vector2i(12, 36), "Exit Castle 1F", true): quit(1); return
	if not await _walk_to(Vector2i(210, 149), "Cross North Bridge to Pravoka", true): quit(1); return
	if not await _walk_and_talk(Vector2i(5, 7), "Defeat Bikke the Pirate"): quit(1); return
	if not _gs.ship_obtained:
		print("FAIL: Ship not obtained"); quit(1); return
	_record("ACT II: Crossed Bridge -> Pravoka -> SHIP Won!")

	# 5. Exit Pravoka -> Board SHIP -> Sail Aldi Sea to Elfland Dock -> Marsh Cave -> CROWN!
	if not await _exit_to_worldmap("Exit Pravoka"): quit(1); return
	if not await _sail_to_dock(Vector2i(140, 210), "Sail Ship to Elfland Dock"): quit(1); return
	if not await _walk_to(Vector2i(102, 236), "Walk to Marsh Cave B1", true): quit(1); return
	if not await _take_stairs_to(27, "Descend Marsh Cave B2 (south stairs)", Vector2i(32, 52)): quit(1); return
	if not await _take_stairs_to(28, "Descend Marsh Cave B3"): quit(1); return
	if not await _walk_and_open_chest(Vector2i(23, 39), "Loot CROWN in Marsh Cave B3"): quit(1); return
	if not _gs.crown_obtained:
		print("FAIL: CROWN not obtained"); quit(1); return
	_record("ACT II: Sailed to Elfland -> Marsh Cave -> CROWN!")

	# 6. Northwest Castle -> Defeat Astos -> CRYSTAL -> Matoya's Cave -> HERB -> Elfland Castle -> MYSTIC KEY!
	if not await _exit_to_worldmap("Exit Marsh Cave"): quit(1); return
	if not await _walk_to(Vector2i(102, 186), "Walk to Northwest Castle", true): quit(1); return
	if not await _walk_and_talk_oid(7, "Defeat Astos for CRYSTAL"): quit(1); return
	if not _gs.crystal_obtained:
		print("FAIL: CRYSTAL not obtained"); quit(1); return
	_record("ACT II: Northwest Castle -> Astos -> CRYSTAL!")

	if not await _exit_to_worldmap("Exit Northwest Castle"): quit(1); return
	if not await _sail_to_dock(Vector2i(157, 141), "Sail to Matoya Dock"): quit(1); return
	if not await _walk_to(Vector2i(168, 117), "Walk to Matoya's Cave", true): quit(1); return
	if not await _walk_and_talk_oid(10, "Trade CRYSTAL for HERB"): quit(1); return
	if not _gs.herb_obtained:
		print("FAIL: HERB not obtained"); quit(1); return
	_record("ACT II: Matoya's Cave -> HERB Obtained!")

	if not await _exit_to_worldmap("Exit Matoya's Cave"): quit(1); return
	if not await _sail_to_dock(Vector2i(140, 210), "Sail to Elfland Dock"): quit(1); return
	if not await _walk_to(Vector2i(135, 221), "Enter Elfland Castle", true): quit(1); return
	if not await _walk_and_talk_oid(5, "Wake Elf Prince -> MYSTIC KEY"): quit(1); return
	if not _gs.mystic_key_obtained:
		print("FAIL: MYSTIC KEY not obtained"); quit(1); return
	_record("ACT II: Elfland Castle -> MYSTIC KEY Obtained!")

	# 7. Coneria Castle 1F Treasury (unlock Mystic Key door!) -> TNT -> Dwarf Cave -> Blast CANAL!
	if not await _exit_to_worldmap("Exit Elfland Castle"): quit(1); return
	if not await _sail_to_dock(Vector2i(152, 168), "Sail to Coneria Dock"): quit(1); return
	if not await _walk_to(Vector2i(153, 159), "Enter Coneria Castle 1F", true): quit(1); return
	if not await _walk_and_open_chest(Vector2i(13, 11), "Loot TNT in Castle Treasury"): quit(1); return
	if not _gs.tnt_obtained:
		print("FAIL: TNT not obtained"); quit(1); return
	_record("ACT II: Coneria Castle Treasury -> TNT Looted!")

	if not await _walk_to(Vector2i(12, 36), "Exit Castle 1F", true): quit(1); return
	if not await _sail_to_dock(Vector2i(121, 138), "Sail to Dwarf Cave Dock"): quit(1); return
	if not await _walk_to(Vector2i(100, 155), "Enter Dwarf Cave", true): quit(1); return
	if not await _walk_and_talk_oid(8, "Give TNT to Nerrick -> CANAL!"): quit(1); return
	if not _gs.canal_opened:
		print("FAIL: Canal not opened"); quit(1); return
	_record("ACT II: Dwarf Cave -> CANAL Opened!")

	# 8. Sail SHIP through CANAL -> Melmond -> Earth Cave -> Vampire (RUBY) -> Titan -> Sarda (ROD) -> LICH (Earth Orb)!
	if not await _exit_to_worldmap("Exit Dwarf Cave"): quit(1); return
	if not await _sail_to_dock(Vector2i(79, 159), "Sail through CANAL to Melmond Dock"): quit(1); return
	if not await _walk_to(Vector2i(65, 186), "Walk to Earth Cave B1", true): quit(1); return
	if not await _take_stairs_to(29, "Earth Cave B2"): quit(1); return
	if not await _take_stairs_to(30, "Earth Cave B3"): quit(1); return
	if not await _walk_and_talk(Vector2i(26, 38), "Defeat Vampire -> RUBY"): quit(1); return
	if not _gs.ruby_obtained:
		print("FAIL: RUBY not obtained"); quit(1); return
	_record("ACT III: Sailed Canal -> Earth Cave -> Vampire -> RUBY!")

	if not await _exit_to_worldmap("Exit Earth Cave"): quit(1); return
	if not await _walk_to(Vector2i(42, 174), "Enter Titan's Tunnel (East)", true): quit(1); return
	if not await _walk_and_talk(Vector2i(8, 7), "Feed RUBY to Titan"): quit(1); return
	if not await _walk_to(Vector2i(5, 3), "Exit Titan's Tunnel (West)", true): quit(1); return
	if not await _walk_to(Vector2i(30, 190), "Enter Sarda's Cave", true): quit(1); return
	if not await _walk_and_talk(Vector2i(2, 2), "Receive ROD from Sarda"): quit(1); return
	if not _gs.rod_obtained:
		print("FAIL: ROD not obtained"); quit(1); return
	_record("ACT III: Titan's Tunnel -> Sarda's Cave -> ROD!")

	if not await _exit_to_worldmap("Exit Sarda's Cave"): quit(1); return
	if not await _walk_to(Vector2i(30, 175), "Re-enter Titan's Tunnel (West)", true): quit(1); return
	if not await _walk_to(Vector2i(11, 14), "Exit Titan's Tunnel (East)", true): quit(1); return
	if not await _walk_to(Vector2i(65, 186), "Return to Earth Cave B1", true): quit(1); return
	if not await _take_stairs_to(29, "Earth Cave B2"): quit(1); return
	if not await _take_stairs_to(30, "Earth Cave B3"): quit(1); return
	if not await _take_stairs_to(31, "Earth Cave B4"): quit(1); return
	if not await _take_stairs_to(32, "Earth Cave B5"): quit(1); return
	if not await _walk_and_talk(Vector2i(12, 42), "Defeat LICH -> EARTH ORB!"): quit(1); return
	if not _gs.orb_earth_lit:
		print("FAIL: Earth Orb not lit"); quit(1); return
	_record("ACT III: Earth Cave B5 -> LICH Defeated -> EARTH ORB (1/4)!")

	# 9. Sail to Crescent Lake -> Lukahn (CANOE) -> Paddle CANOE to Gurgu Volcano -> KARY (Fire Orb)!
	if not await _exit_to_worldmap("Exit Earth Cave B5"): quit(1); return
	if not await _sail_to_dock(Vector2i(245, 207), "Sail to Crescent Lake Dock"): quit(1); return
	if not await _walk_to(Vector2i(219, 216), "Walk to Crescent Lake", true): quit(1); return
	if not await _walk_and_talk(Vector2i(42, 10), "Receive CANOE from Lukahn"): quit(1); return
	if not _gs.canoe_obtained:
		print("FAIL: CANOE not obtained"); quit(1); return
	_record("ACT IV: Crescent Lake -> CANOE Obtained!")

	if not await _exit_to_worldmap("Exit Crescent Lake"): quit(1); return
	if not await _walk_to(Vector2i(188, 203), "Paddle CANOE to Gurgu Volcano B1", true): quit(1); return
	if not await _take_stairs_to(33, "Gurgu Volcano B2"): quit(1); return
	if not await _take_stairs_to(34, "Gurgu Volcano B3"): quit(1); return
	if not await _take_stairs_to(35, "Gurgu Volcano B4 (west)", Vector2i(49, 7)): quit(1); return
	if not await _take_stairs_to(34, "Gurgu Volcano B3 (south half)", Vector2i(23, 45)): quit(1); return
	if not await _take_stairs_to(35, "Gurgu Volcano B4 (east)", Vector2i(5, 44)): quit(1); return
	if not await _take_stairs_to(36, "Gurgu Volcano B5", Vector2i(40, 45)): quit(1); return
	if not await _walk_and_talk(Vector2i(7, 55), "Defeat KARY -> FIRE ORB!"): quit(1); return
	if not _gs.orb_fire_lit:
		print("FAIL: Fire Orb not lit"); quit(1); return
	_record("ACT IV: Canoe -> Gurgu Volcano -> KARY -> FIRE ORB (2/4)!")

	# 10. Sail north to Ice Cave River Dock -> Paddle CANOE to Ice Cave -> FLOATER -> Ryukahn Desert -> AIRSHIP!
	if not await _exit_to_worldmap("Exit Gurgu Volcano"): quit(1); return
	if not await _sail_to_dock(Vector2i(242, 175), "Sail to Ice Cave River Dock"): quit(1); return
	if not await _walk_to(Vector2i(197, 183), "Paddle CANOE to Ice Cave B1", true): quit(1); return
	if not await _take_stairs_to(37, "Ice Cave B2 (north)", Vector2i(30, 11)): quit(1); return
	if not await _take_stairs_to(38, "Ice Cave B3 (west)", Vector2i(1, 30)): quit(1); return
	if not await _take_stairs_to(37, "Ice Cave B2 (pitfall room)", Vector2i(5, 4)): quit(1); return
	if not await _take_stairs_to(38, "Drop through pitfall to Ice Cave B3", Vector2i(50, 8)): quit(1); return
	if not await _take_stairs_to(15, "Climb to Ice Cave B1 (east wing)", Vector2i(59, 33)): quit(1); return
	if not await _take_stairs_to(37, "Descend to Ice Cave B2 (Floater chamber!)", Vector2i(21, 22)): quit(1); return
	if not await _walk_and_open_chest(Vector2i(50, 9), "Loot FLOATER in Ice Cave B2"): quit(1); return
	if not _gs.floater_obtained:
		print("FAIL: FLOATER not obtained"); quit(1); return
	_record("ACT V: Canoe -> Ice Cave -> FLOATER Looted!")

	if not await _exit_to_worldmap("Exit Ice Cave"): quit(1); return
	if not await _sail_to_dock(Vector2i(245, 207), "Sail back to Crescent Lake Dock"): quit(1); return
	if not await _walk_to(Vector2i(216, 235), "Walk to Ryukahn Desert -> Raise AIRSHIP", false): quit(1); return
	if not _gs.airship_obtained or not _gs.in_airship:
		print("FAIL: Airship not raised"); quit(1); return
	_record("ACT V: Ryukahn Desert -> AIRSHIP Raised!")

	# 11. Fly AIRSHIP to Castle of Ordeals -> 2F Pillar Maze -> 3F RAT TAIL -> Bahamut -> CLASS PROMOTION!
	if not await _walk_to(Vector2i(129, 46), "Fly Airship to Castle of Ordeals", false): quit(1); return
	_sc()._interact_in_front() # Land Airship
	await _wait_frames(1)
	if not await _walk_to(Vector2i(129, 45), "Enter Castle of Ordeals 1F", true): quit(1); return
	if not await _take_stairs_to(25, "Castle of Ordeals 2F"): quit(1); return
	for pillar: Vector2i in [Vector2i(16, 15), Vector2i(15, 9), Vector2i(8, 10), Vector2i(9, 15), Vector2i(4, 22), Vector2i(4, 18), Vector2i(3, 2), Vector2i(18, 16)]:
		if not await _walk_to(pillar, "Ordeals 2F Pillar %s" % str(pillar), true): quit(1); return
	if not await _take_stairs_to(26, "Castle of Ordeals 3F", Vector2i(20, 20)): quit(1); return
	if not await _walk_and_open_chest(Vector2i(15, 18), "Loot RAT TAIL"): quit(1); return
	if not _gs.tail_obtained:
		print("FAIL: TAIL not obtained"); quit(1); return
	_record("ACT V: Castle of Ordeals -> RAT TAIL Looted!")

	if not await _exit_to_worldmap("Exit Castle of Ordeals"): quit(1); return
	if not await _fly_and_land_near(Vector2i(96, 51), "Fly to Bahamut's Island"): quit(1); return
	if not await _walk_to(Vector2i(96, 51), "Enter Bahamut's Room B1", true): quit(1); return
	if not await _take_stairs_to(39, "Bahamut's Room B2"): quit(1); return
	if not await _walk_and_talk(Vector2i(21, 3), "Bahamut -> CLASS PROMOTION!"): quit(1); return
	if not _gs.class_promoted:
		print("FAIL: Class promotion failed"); quit(1); return
	_record("ACT V: Bahamut -> CLASS PROMOTION (Knight/Ninja/Wizards)!")

	# 12. Fly to Caravan (BOTTLE) -> Gaia (OXYALE) -> Onrac Submarine -> Sea Shrine (SLAB + KRAKEN Water Orb)!
	if not await _exit_to_worldmap("Exit Bahamut's Room"): quit(1); return
	if not await _fly_and_land_near(Vector2i(29, 49), "Fly to Desert Caravan"): quit(1); return
	if not await _walk_to(Vector2i(29, 49), "Buy BOTTLE at Caravan", false): quit(1); return
	if not _gs.bottle_obtained:
		print("FAIL: BOTTLE not bought"); quit(1); return
	if not await _fly_and_land_near(Vector2i(222, 28), "Fly to Gaia"): quit(1); return
	if not await _walk_to(Vector2i(222, 28), "Enter Gaia", true): quit(1); return
	if not await _walk_and_talk(Vector2i(49, 19), "Release Fairy -> OXYALE"): quit(1); return
	if not _gs.oxyale_obtained:
		print("FAIL: OXYALE not obtained"); quit(1); return
	_record("ACT VI: Caravan BOTTLE -> Gaia Fairy -> OXYALE!")

	if not await _exit_to_worldmap("Exit Gaia"): quit(1); return
	if not await _fly_and_land_near(Vector2i(61, 58), "Fly to Onrac"): quit(1); return
	if not await _walk_to(Vector2i(61, 58), "Enter Onrac", true): quit(1); return
	if not await _walk_and_talk(Vector2i(45, 30), "Onrac Submarine -> Sea Shrine B3"): quit(1); return
	await _wait_frames(4)
	if not await _take_stairs_to(45, "Sea Shrine B2", Vector2i(31, 7)): quit(1); return
	if not await _take_stairs_to(46, "Sea Shrine B1"): quit(1); return
	if not await _walk_and_open_chest(Vector2i(27, 4), "Loot SLAB in Sea Shrine B1"): quit(1); return
	if not _gs.slab_obtained:
		print("FAIL: SLAB not obtained"); quit(1); return
	if not await _exit_to_worldmap("Exit Sea Shrine B1"): quit(1); return
	if not await _walk_to(Vector2i(61, 58), "Re-enter Onrac", true): quit(1); return
	if not await _walk_and_talk(Vector2i(45, 30), "Submarine -> Sea Shrine B3"): quit(1); return
	await _wait_frames(4)
	if not await _take_stairs_to(43, "Sea Shrine B4 (east wing)", Vector2i(2, 2)): quit(1); return
	if not await _take_stairs_to(44, "Sea Shrine B3 (east)", Vector2i(63, 6)): quit(1); return
	if not await _take_stairs_to(45, "Sea Shrine B2 (south)", Vector2i(49, 37)): quit(1); return
	if not await _take_stairs_to(44, "Sea Shrine B3 (inner sanctum)", Vector2i(61, 49)): quit(1); return
	if not await _take_stairs_to(43, "Sea Shrine B4 (Kraken descent)", Vector2i(47, 29)): quit(1); return
	if not await _take_stairs_to(42, "Sea Shrine B5", Vector2i(18, 3)): quit(1); return
	if not await _walk_and_talk(Vector2i(12, 8), "Defeat KRAKEN -> WATER ORB!"): quit(1); return
	if not _gs.orb_water_lit:
		print("FAIL: Water Orb not lit"); quit(1); return
	_record("ACT VI: Onrac Sub -> Sea Shrine -> SLAB + KRAKEN (3/4)!")

	# 13. Melmond Dr. Unne (Lefeinish) -> Lefein (CHIME) -> Waterfall (CUBE) -> Mirage Tower -> Sky Castle -> TIAMAT (Wind Orb)!
	if not await _exit_to_worldmap("Exit Sea Shrine B5"): quit(1); return
	if not await _fly_and_land_near(Vector2i(81, 160), "Fly to Melmond"): quit(1); return
	if not await _walk_to(Vector2i(81, 160), "Enter Melmond", true): quit(1); return
	if not await _walk_and_talk(Vector2i(26, 1), "Dr. Unne teaches Lefeinish"): quit(1); return
	if not _gs.lefeinish_learned:
		print("FAIL: Lefeinish not learned"); quit(1); return
	if not await _exit_to_worldmap("Exit Melmond"): quit(1); return
	if not await _fly_and_land_near(Vector2i(235, 99), "Fly to Lefein"): quit(1); return
	if not await _walk_to(Vector2i(235, 99), "Enter Lefein", true): quit(1); return
	if not await _walk_and_talk_oid(187, "Receive CHIME in Lefein"): quit(1); return
	if not _gs.chime_obtained:
		print("FAIL: CHIME not obtained"); quit(1); return
	if not await _exit_to_worldmap("Exit Lefein"): quit(1); return
	if not await _fly_and_land_near(Vector2i(61, 58), "Fly to Onrac River for Waterfall Cave"): quit(1); return
	if not await _walk_to(Vector2i(54, 29), "Paddle CANOE up river to Waterfall Cave", true): quit(1); return
	if not await _walk_and_talk(Vector2i(20, 53), "Receive CUBE from Robot"): quit(1); return
	if not _gs.cube_obtained:
		print("FAIL: CUBE not obtained"); quit(1); return
	_record("ACT VII: Dr. Unne -> Lefein CHIME -> Waterfall CUBE!")

	if not await _exit_to_worldmap("Exit Waterfall"): quit(1); return
	if not await _fly_and_land_near(Vector2i(194, 58), "Fly to Mirage Tower"): quit(1); return
	if not await _walk_to(Vector2i(194, 58), "Enter Mirage Tower 1F", true): quit(1); return
	if not await _take_stairs_to(40, "Mirage Tower 2F"): quit(1); return
	if not await _take_stairs_to(41, "Mirage Tower 3F"): quit(1); return
	if not await _take_stairs_to(47, "Teleport to Sky Castle 1F"): quit(1); return
	if not await _take_stairs_to(48, "Sky Castle 2F"): quit(1); return
	if not await _take_stairs_to(49, "Sky Castle 3F"): quit(1); return
	if not await _take_stairs_to(50, "Sky Castle 4F"): quit(1); return
	if not await _take_stairs_to(51, "Sky Castle 5F"): quit(1); return
	if not await _walk_and_talk(Vector2i(7, 5), "Defeat TIAMAT -> WIND ORB!"): quit(1); return
	if not _gs.orb_wind_lit or not _gs.all_orbs_lit():
		print("FAIL: Wind Orb not lit"); quit(1); return
	_record("ACT VII: Mirage Tower -> Sky Castle -> TIAMAT (4/4 ORBS)!")

	# 14. Temple of Fiends Present -> Black Orb Time Gate -> Temple of Fiends Revisited 1F..B5 -> CHAOS!
	if not await _exit_to_worldmap("Exit Sky Castle 5F"): quit(1); return
	if not await _fly_and_land_near(Vector2i(130, 123), "Fly to Temple of Fiends"): quit(1); return
	if not await _walk_to(Vector2i(130, 123), "Enter Temple of Fiends Present", true): quit(1); return
	if not await _walk_and_talk(Vector2i(20, 17), "Black Orb Time Gate -> 2000 Years Past!"): quit(1); return
	await _wait_frames(4)
	if not await _take_stairs_to(53, "ToFR 2F (ascent)", Vector2i(40, 35)): quit(1); return
	if not await _take_stairs_to(54, "ToFR 3F (Lute Plate)", Vector2i(24, 15)): quit(1); return
	if not await _take_stairs_to(53, "ToFR 2F (west wing)", Vector2i(20, 16)): quit(1); return
	if not await _take_stairs_to(52, "ToFR 1F (north sanctum)", Vector2i(1, 1)): quit(1); return
	if not await _take_stairs_to(55, "ToFR B1 (Earth)", Vector2i(1, 1)): quit(1); return
	if not await _take_stairs_to(56, "ToFR B2 (Fire)"): quit(1); return
	if not await _take_stairs_to(57, "ToFR B3 (Water)"): quit(1); return
	if not await _take_stairs_to(58, "ToFR B4 (Air)"): quit(1); return
	if not await _take_stairs_to(59, "ToFR B5 (Chaos)"): quit(1); return
	if not await _walk_and_talk(Vector2i(15, 19), "Defeat CHAOS — FINAL BOSS!"): quit(1); return
	if not _gs.chaos_defeated or not _gs.game_completed:
		print("FAIL: Chaos not defeated"); quit(1); return
	_record("ACT VIII: ToFR B5 -> CHAOS DEFEATED — GAME COMPLETED!!")

	# Save walkthrough trace report
	var rep := {
		"status": "PASSED",
		"total_steps_walked": _total_steps,
		"milestones_completed": _milestones.size(),
		"orbs_lit": _gs.orbs_lit_count(),
		"class_promoted": _gs.class_promoted,
		"game_completed": _gs.game_completed,
		"milestones": _milestones,
		"trace_frames": _trace_frames,
	}
	var f := FileAccess.open("res://tests/e2e/reports/walkthrough_no_battles_trace.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(rep, "  "))
		f.close()
	print("=================================================================")
	print("FULL FF1 WALKTHROUGH TEST: PASSED! (%d milestones, %d total steps walked)" % [_milestones.size(), _total_steps])
	print("=================================================================")
	quit(0)
