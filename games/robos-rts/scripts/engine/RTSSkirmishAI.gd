extends RefCounted

# Macro decisions use the same paid commands as the player. Difficulty changes
# cadence, worker targets and army size, never damage, income or starting assets.
func step_player(pid: int, cfg: Dictionary) -> void:
	if SimEngine.tick < int(cfg.get("next_tick", 0)):
		return
	var difficulty = str(cfg.get("difficulty", "normal"))
	var cadence = {"easy": 256, "normal": 128, "hard": 64}[difficulty]
	cfg["next_tick"] = SimEngine.tick + cadence
	var strategy = str(cfg.get("strategy", "balanced"))
	var mine: Array = []
	var workers: Array = []
	var army: Array = []
	var halls: Array = []
	var counts: Dictionary = {}
	for u in SimEngine.units.values():
		if u.owner != pid:
			continue
		mine.append(u)
		counts[u.unit_type] = int(counts.get(u.unit_type, 0)) + 1
		if u.is_worker:
			workers.append(u)
		elif not u.is_structure:
			army.append(u)
		if u.unit_type == "colony_hub":
			halls.append(u)
	if halls.is_empty():
		_attack(pid, army, cfg, true)
		return
	var base: Vector2 = halls[0].pos
	var p: Dictionary = SimEngine.players[pid]
	# Include pending construction orders to avoid repeatedly replacing builders.
	for worker in workers:
		for order in worker.orders:
			if order.type == "build" and int(order.get("structure_tag", 0)) == 0:
				counts[order.structure_type] = int(counts.get(order.structure_type, 0)) + 1
	var gas_workers = 0
	var gas_tap: Dictionary = {}
	for u in mine:
		if u.unit_type == "aether_tap" and u.build_progress >= 1.0:
			gas_tap = u
	for worker in workers:
		if not worker.orders.is_empty() and worker.orders[0].type == "build":
			continue
		if not gas_tap.is_empty() and gas_workers < 3:
			gas_workers += 1
			if worker.harvest_target_tag != gas_tap.tag:
				SimEngine.issue_command([worker.tag], "harvest", Vector2.ZERO, gas_tap.tag)
		elif worker.orders.is_empty():
			SimEngine.issue_SmartHarvest(worker.tag)
	var pending_supply = int(counts.get("silo", 0)) + int(counts.get("silo_retracted", 0))
	var finished_supply = 0
	for u in mine:
		if u.unit_type in ["silo", "silo_retracted"] and u.build_progress >= 1:
			finished_supply += 1
	if p.supply_cap < 200 and p.supply_cap - p.supply_used <= 4 and pending_supply == finished_supply:
		_build(workers, "silo", base)
		return
	if int(counts.get("muster_hall", 0)) == 0:
		_build(workers, "muster_hall", base)
		return
	if strategy != "rush" and int(counts.get("aether_tap", 0)) == 0:
		_build(workers, "aether_tap", base)
		return
	# Reserve the expansion cost instead of spending every income tick on units.
	if strategy == "economy" and int(counts.get("colony_hub", 0)) < 2 and workers.size() >= 18 and SimEngine.sim_time >= 90:
		var expansion = _expansion_position(base)
		if expansion != Vector2.ZERO:
			_build(workers, "colony_hub", expansion, true)
			_attack(pid, army, cfg, false)
			return
	if strategy == "siege" and int(counts.get("workshop", 0)) == 0:
		_build(workers, "workshop", base)
		# Keep paying for infantry while waiting for the technology requirement.
	var production_target = 3 if difficulty == "hard" or strategy == "rush" else 2
	if strategy == "siege":
		production_target = 1
	if int(counts.get("muster_hall", 0)) < production_target and p.crystal >= 150:
		_build(workers, "muster_hall", base)
	var worker_target = {"easy": 14, "normal": 20, "hard": 24}[difficulty]
	if strategy == "economy":
		worker_target += 8
	for hall in halls:
		if workers.size() < worker_target and hall.production_queue.is_empty():
			SimEngine.issue_command([hall.tag], "train_pioneer")
	for u in mine:
		if not u.is_structure or u.build_progress < 1.0 or not u.production_queue.is_empty():
			continue
		if u.unit_type == "workshop":
			SimEngine.issue_command([u.tag], "train_howitzer")
		elif u.unit_type == "muster_hall":
			var unit_type = "breacher" if strategy != "rush" and army.size() % 3 == 2 and p.aether >= 25 else "rifleman"
			SimEngine.issue_command([u.tag], "train_" + unit_type)
	_attack(pid, army, cfg, false)

func _build(workers: Array, structure_type: String, base: Vector2, exact: bool = false) -> void:
	if workers.is_empty():
		return
	var def = RTSData.get_unit_def(structure_type)
	var p: Dictionary = SimEngine.players[workers[0].owner]
	if p.crystal < int(def.get("crystal_cost", 0)) or p.aether < int(def.get("aether_cost", 0)):
		return
	var candidate = Vector2.ZERO
	if exact:
		candidate = base
	elif structure_type == "aether_tap":
		for res in SimEngine.resources.values():
			if res.resource_type == "aether_vent" and res.pos.distance_to(base) < 24 and SimEngine.can_place_structure(structure_type, res.pos):
				candidate = res.pos
				break
	else:
		for radius in [11.0, 20.0, 29.0, 38.0]:
			for i in range(16):
				var angle = TAU * float(i) / 16.0
				var pos = base + Vector2(cos(angle), sin(angle)) * radius
				if SimEngine.is_coop() and _near_coop_temple(pos, 17.0):
					continue
				if SimEngine.can_place_structure(structure_type, pos):
					candidate = pos
					break
			if candidate != Vector2.ZERO:
				break
	if candidate == Vector2.ZERO:
		return
	for worker in workers:
		if worker.orders.is_empty() or worker.orders[0].type == "harvest":
			SimEngine.issue_command([worker.tag], "build_" + structure_type, candidate)
			return

func _expansion_position(base: Vector2) -> Vector2:
	var best = Vector2.ZERO
	var distance = INF
	for start in SimEngine.match_state.get("starts", []) + SimEngine.match_state.get("expansions", []):
		var pos = Vector2(float(start.x), float(start.y))
		var occupied = false
		for u in SimEngine.units.values():
			if u.is_structure and u.pos.distance_to(pos) < 26:
				occupied = true
		if not occupied and pos.distance_to(base) < distance:
			best = pos
			distance = pos.distance_to(base)
	return best

func _attack(pid: int, army: Array, cfg: Dictionary, desperate: bool) -> void:
	var threshold = {"rush": 6, "balanced": 10, "siege": 12, "economy": 18}[str(cfg.get("strategy", "balanced"))]
	if cfg.get("difficulty", "normal") == "easy":
		threshold += 6
	if army.size() < threshold and not desperate and not bool(cfg.get("attacking", false)):
		return
	cfg["attacking"] = true
	for soldier in army:
		if not soldier.orders.is_empty():
			continue
		var closest: Dictionary = {}
		var distance = INF
		for enemy in SimEngine.units.values():
			if SimEngine.is_hostile(pid, enemy.owner) and enemy.is_structure and soldier.pos.distance_to(enemy.pos) < distance:
				closest = enemy
				distance = soldier.pos.distance_to(enemy.pos)
		if not closest.is_empty():
			SimEngine.issue_command([soldier.tag], "attack_move", closest.pos)

func _near_coop_temple(pos: Vector2, min_dist: float) -> bool:
	var temple_tag := int(SimEngine.match_state.get("temple_tag", 0))
	if not SimEngine.units.has(temple_tag):
		return false
	return pos.distance_to(SimEngine.units[temple_tag].pos) < min_dist

func step_coop_partner(pid: int, cfg: Dictionary) -> void:
	if SimEngine.tick < int(cfg.get("next_tick", 0)):
		return
	var difficulty := str(cfg.get("difficulty", "normal"))
	var cadence: int = {"easy": 96, "normal": 64, "hard": 32}.get(difficulty, 64)
	cfg["next_tick"] = SimEngine.tick + cadence
	var mine: Array = []
	var workers: Array = []
	var army: Array = []
	var halls: Array = []
	var counts: Dictionary = {}
	var finished_halls := 0
	for u in SimEngine.units.values():
		if u.owner != pid:
			continue
		mine.append(u)
		counts[u.unit_type] = int(counts.get(u.unit_type, 0)) + 1
		if u.is_worker:
			workers.append(u)
		elif not u.is_structure:
			army.append(u)
		if u.unit_type == "colony_hub":
			halls.append(u)
		elif u.unit_type == "muster_hall" and u.build_progress >= 1.0:
			finished_halls += 1
	_defend_coop_temple(pid, army)
	if halls.is_empty() or not SimEngine.players.has(pid):
		return
	var base: Vector2 = halls[0].pos
	var p: Dictionary = SimEngine.players[pid]
	for worker in workers:
		for order in worker.orders:
			if order.type == "build" and int(order.get("structure_tag", 0)) == 0:
				counts[order.structure_type] = int(counts.get(order.structure_type, 0)) + 1
	var gas_tap: Dictionary = {}
	for u in mine:
		if u.unit_type == "aether_tap" and u.build_progress >= 1.0:
			gas_tap = u
			break
	var desired_gas := 3 if p.aether < 300 else 2
	var gas_workers := 0
	for worker in workers:
		if not worker.orders.is_empty() and worker.orders[0].type == "build":
			continue
		if not gas_tap.is_empty() and gas_workers < desired_gas:
			gas_workers += 1
			if worker.harvest_target_tag != gas_tap.tag:
				SimEngine.issue_command([worker.tag], "harvest", Vector2.ZERO, gas_tap.tag)
		elif worker.orders.is_empty():
			SimEngine.issue_SmartHarvest(worker.tag)
	var pending_supply := int(counts.get("silo", 0)) + int(counts.get("silo_retracted", 0))
	var finished_supply := 0
	for u in mine:
		if u.unit_type in ["silo", "silo_retracted"] and u.build_progress >= 1.0:
			finished_supply += 1
	if p.supply_cap < 200 and p.supply_cap - p.supply_used <= 4 and pending_supply == finished_supply:
		_build(workers, "silo", base)
	elif int(counts.get("muster_hall", 0)) == 0:
		_build(workers, "muster_hall", base)
	elif int(counts.get("aether_tap", 0)) == 0 and p.crystal >= 75:
		_build(workers, "aether_tap", base)
	elif int(counts.get("workshop", 0)) == 0 and finished_halls >= 1 and p.crystal >= 150 and p.aether >= 100:
		_build(workers, "workshop", base)
	elif int(counts.get("muster_hall", 0)) < 2 and p.crystal >= 225:
		_build(workers, "muster_hall", base)
	elif int(counts.get("colony_hub", 0)) < 2 and p.crystal >= 400 and SimEngine.sim_time >= 140.0:
		var exp_site := Vector2(108.0, 64.0) if pid == 1 else Vector2(139.0, 97.0)
		if SimEngine.can_place_structure("colony_hub", exp_site):
			_build(workers, "colony_hub", exp_site, true)
	var worker_target: int = {"easy": 11, "normal": 14, "hard": 16}.get(difficulty, 14)
	if int(counts.get("colony_hub", 0)) >= 2:
		worker_target += 6
	for hall in halls:
		if workers.size() < worker_target and hall.production_queue.is_empty() and p.crystal >= 50:
			SimEngine.issue_command([hall.tag], "train_pioneer")
	var howitzer_count := int(counts.get("howitzer", 0)) + int(counts.get("howitzer_emplaced", 0))
	for u in mine:
		if not u.is_structure or u.build_progress < 1.0 or u.production_queue.size() >= 2:
			continue
		if u.unit_type == "workshop" and u.production_queue.is_empty() and howitzer_count < 4 and p.crystal >= 150 and p.aether >= 125:
			SimEngine.issue_command([u.tag], "train_howitzer")
		elif u.unit_type == "muster_hall":
			var want_breacher: bool = army.size() % 3 == 2 and int(p.aether) >= 25 and int(p.crystal) >= 100
			if want_breacher:
				SimEngine.issue_command([u.tag], "train_breacher")
			elif p.crystal >= 50:
				SimEngine.issue_command([u.tag], "train_rifleman")

func _defend_coop_temple(pid: int, army: Array) -> void:
	if army.is_empty():
		return
	var temple_tag := int(SimEngine.match_state.get("temple_tag", 0))
	if not SimEngine.units.has(temple_tag):
		return
	var temple: Dictionary = SimEngine.units[temple_tag]
	var guard_pos: Vector2 = temple.pos + (Vector2(-10.0, -4.0) if pid == 1 else Vector2(8.0, 10.0))
	var battery_target: Dictionary = {}
	var best_battery_d := INF
	var raider_target: Dictionary = {}
	var best_raider_d := INF
	for e in SimEngine.units.values():
		if e.hp <= 0.0 or not SimEngine.is_hostile(pid, e.owner):
			continue
		var d_temple: float = e.pos.distance_to(temple.pos)
		if d_temple > 56.0:
			continue
		if (e.unit_type == "vault_borer" or e.name == "Vault Borer") and d_temple < best_battery_d:
			best_battery_d = d_temple
			battery_target = e
		if d_temple < best_raider_d:
			best_raider_d = d_temple
			raider_target = e
	var priority: Dictionary = battery_target if not battery_target.is_empty() else raider_target
	if not priority.is_empty():
		for unit in army:
			if unit.unit_type == "howitzer_emplaced":
				if unit.pos.distance_to(priority.pos) > 36.0 and best_raider_d > 33.0:
					SimEngine.issue_command([unit.tag], "mobilize")
				continue
			if not battery_target.is_empty():
				if unit.orders.is_empty() or int(unit.orders[0].get("target_tag", 0)) != battery_target.tag:
					SimEngine.issue_command([unit.tag], "attack_target", battery_target.pos, battery_target.tag)
			else:
				if unit.orders.is_empty() or unit.pos.distance_to(priority.pos) > 16.0:
					SimEngine.issue_command([unit.tag], "attack_move", priority.pos)
		return
	# Between waves, clear our natural expansion rock if safe and we have a standing squad
	if SimEngine.sim_time >= 120.0 and army.size() >= 10:
		var exp_rock_id := "exp_north_rock" if pid == 1 else "exp_east_rock"
		var exp_rock: Dictionary = {}
		for u in SimEngine.units.values():
			if str(u.get("id", "")) == exp_rock_id and float(u.get("hp", 0.0)) > 0.0:
				exp_rock = u
				break
		if not exp_rock.is_empty():
			for unit in army:
				if unit.unit_type != "howitzer_emplaced" and unit.orders.is_empty():
					SimEngine.issue_command([unit.tag], "attack_target", exp_rock.pos, exp_rock.tag)
			return
	for unit in army:
		if unit.unit_type == "howitzer_emplaced":
			if unit.pos.distance_to(temple.pos) > 26.0:
				SimEngine.issue_command([unit.tag], "mobilize")
			continue
		if unit.unit_type == "howitzer" and unit.orders.is_empty() and unit.pos.distance_to(temple.pos) >= 8.0 and unit.pos.distance_to(temple.pos) <= 20.0:
			SimEngine.issue_command([unit.tag], "emplace")
			continue
		if unit.orders.is_empty() and unit.pos.distance_to(guard_pos) > 11.0:
			SimEngine.issue_command([unit.tag], "attack_move", guard_pos)
