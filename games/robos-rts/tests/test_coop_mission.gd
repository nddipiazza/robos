extends SceneTree

const Mission = preload("res://scripts/engine/RTSCoopMission.gd")
const Mutators = preload("res://scripts/engine/RTSCoopMutators.gd")
const TEMPLATE = "res://scenarios/lantern-vault-ravine.jsonld"

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")
	var siege_seed := -1
	for intensity in range(1, 7):
		var seen: Dictionary = {}
		var bracket: Vector2i = Mutators.BUDGETS[intensity - 1]
		for sample in 32:
			var roll := Mutators.roll(intensity, sample * 101)
			var ids: Array = []
			var base_points := 0
			for effect in roll.mutators:
				check(effect.id not in ids, "A roll never repeats the same mutator.")
				ids.append(effect.id)
				base_points += effect.rating
			seen[",".join(ids)] = true
			check(ids.size() >= 2 and ids.size() <= Mutators.MAX_MUTATORS[intensity - 1], "Intensity should cap the number of effects.")
			check(Mutators.score(ids) == roll.score and roll.score >= base_points, "Roll score must include pair interactions.")
			check(roll.score >= bracket.x and roll.score <= bracket.y, "Rolled challenge must fit its intensity.")
			if intensity == 6 and "underpass" in ids and "twin_sieges" in ids:
				siege_seed = sample * 101
		check(seen.size() > 1, "Every tier should have multiple possible rolls.")
		check(Mutators.roll(intensity, 947) == Mutators.roll(intensity, 947), "Seed should reproduce the roll.")
	check(Mutators.score(["seismic_rams", "twin_sieges"]) == 11, "Objective threats compound their individual ratings.")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEMPLATE))
	data.seed = 81
	var previous_hp := INF
	var previous_count := -1
	for difficulty in Mission.DIFFICULTIES:
		data.difficulty = difficulty
		check(sim.load_scenario_dict(data).ok, "Scenario should load on " + difficulty)
		var state: Dictionary = sim.match_state
		if difficulty == "easy":
			_check_ravine_routes(sim)
		check(state.mutators.is_empty(), "Base tiers should have no mutations.")
		check(state.bonus_total == 3 and state.bonus_destroyed == 0, "Mission tracks three Rift Monolith bonus shrines.")
		check(state.temple_hp < previous_hp, "Temple loses maximum health at each difficulty.")
		previous_hp = state.temple_hp
		sim.step_ticks(30 * sim.TICK_RATE)
		var raid_count: int = sim.units.values().filter(func(unit): return unit.owner == 3).size()
		check(state.wave == 1 and raid_count > previous_count, "First waves should grow at each difficulty.")
		previous_count = raid_count
		check(sim.players[1].crystal_collected > 0 and sim.players[2].crystal_collected > 0, "Both bases can harvest independently.")
		check(sim.units[state.temple_tag].hp == state.temple_max_hp, "Allies do not fire at the temple.")
		var ally: Dictionary = sim.units.values().filter(func(unit): return unit.owner == 1 and unit.unit_type == "rifleman")[0]
		var partner: Dictionary = sim.units.values().filter(func(unit): return unit.owner == 2 and unit.unit_type == "rifleman")[0]
		check(not sim.issue_command([ally.tag], "attack_target", partner.pos, partner.tag).ok, "Cannot target a teammate.")
		check(not sim.issue_command([ally.tag], "attack_target", sim.units[state.temple_tag].pos, state.temple_tag).ok, "Cannot target the temple.")
	check(not sim.is_hostile(1, 2) and sim.is_hostile(3, 2) and sim.is_hostile(3, 0) and not sim.is_hostile(1, 4) and not sim.is_hostile(3, 4), "Co-op teams are shared only against raiders while debris rocks stay neutral until targeted.")
	# With no orders or reinforcements the Brutal assault should reach and destroy the temple.
	sim.step_ticks(int(sim.match_state.hold_until) * sim.TICK_RATE)
	check(sim.match_state.reason == "temple_destroyed", "Unattended Brutal should end in a real temple defeat. Got %s" % sim.match_state.reason)
	check(sim.match_state.temple_hp <= 0, "Defeat comes from actual damage.")
	var finished_tick: int = sim.tick
	sim.step_ticks(128)
	check(sim.tick == finished_tick, "Completed co-op freezes the simulation.")
	data.difficulty = "brutal_plus"
	data.intensity = 6
	data.seed = siege_seed
	check(sim.load_scenario_dict(data).ok and sim.match_state.mutators.size() >= 2, "Brutal+ applies a seeded loadout.")
	check(sim.match_state.wave == 0 and sim.match_state.status == "playing", "A new run starts from a fresh state.")
	if siege_seed >= 0:
		# Keep the unattended fixture alive long enough to inspect Hybrids, NE chasm flyers, rocks, bonus monoliths, and twin sieges.
		var temple: Dictionary = sim.units[sim.match_state.temple_tag]
		temple.hp = 100000.0
		temple.max_hp = temple.hp
		var interval: int = Mission.DIFFICULTIES.brutal.interval
		sim.step_ticks((30 + 2 * interval) * sim.TICK_RATE)
		var entry: Vector2 = sim.coop_mission.lanes["Rear"].entry
		var rear_flyers: Array = sim.units.values().filter(func(unit): return unit.owner == 3 and unit.unit_type == "void_skimmer" and unit.pos.distance_to(entry) < 12)
		var reavers: Array = sim.units.values().filter(func(unit): return unit.owner == 3 and unit.unit_type == "rift_reaver")
		check(sim.match_state.wave == 3 and not rear_flyers.is_empty(), "Underpass spawns chasm-crossing Void Skimmers from Northeast Chasm on wave 3.")
		check(not reavers.is_empty(), "Wave 3 introduces the first Rift Reaver hybrid.")
		check("Siege Northwest Causeway/Southwest Split" in sim.match_state.next_wave_lanes, "The next-wave forecast identifies both batteries. Got: " + str(sim.match_state.next_wave_lanes))
		sim.step_ticks(interval * sim.TICK_RATE)
		var batteries: Array = sim.units.values().filter(func(unit): return unit.unit_type == "vault_borer")
		check(sim.match_state.wave == 4 and batteries.size() == 2, "Twin Sieges should spawn both Vault Borers. Wave %d, batteries %d." % [sim.match_state.wave, batteries.size()])
		sim.step_ticks(interval * sim.TICK_RATE)
		var dominators: Array = sim.units.values().filter(func(unit): return unit.owner == 3 and unit.unit_type == "rift_dominator")
		var skimmers: Array = sim.units.values().filter(func(unit): return unit.owner == 3 and unit.unit_type == "void_skimmer")
		check(sim.match_state.wave == 5 and not dominators.is_empty() and not skimmers.is_empty(), "Wave 5 launches Northeast Chasm flyers alongside the first Rift Dominator.")
		# Verify bonus objective tracking when a Rift Monolith falls
		var monolith: Dictionary = sim.units.values().filter(func(unit): return bool(unit.get("is_bonus_objective", false)))[0]
		sim.units.erase(monolith.tag)
		sim.step_ticks(2)
		check(int(sim.match_state.get("bonus_destroyed", 0)) == 1, "Destroying a Rift Monolith updates bonus_destroyed.")
	else:
		check(false, "Intensity 6 must be able to roll two interacting siege modifiers.")
	var valid_seed: int = sim.rng_seed
	data.intensity = 7
	check(not sim.load_scenario_dict(data).ok and sim.rng_seed == valid_seed, "Invalid lobby settings do not overwrite a running match.")
	var coop := root.get_node("RTSCoop")
	var ai := root.get_node("RTSCommanderAI")
	check(coop.can_start() and coop.start_match("easy", 0, 512), "A single commander can start The Lantern Vault with an AI partner.")
	check(sim.match_state.get("ai_seats") == [2] and ai.is_coop_partner(2), "Seat 2 is assigned to the RTS AI engine when starting solo.")
	var initial_p2_units: int = sim.units.values().filter(func(u): return u.owner == 2).size()
	sim.step_ticks(36 * sim.TICK_RATE)
	var after_p2_units: int = sim.units.values().filter(func(u): return u.owner == 2).size()
	check(sim.match_state.status == "playing" and sim.match_state.wave == 1, "Solo co-op with AI partner runs live waves.")
	check(after_p2_units > initial_p2_units or sim.players[2].structures_built > 0, "The AI partner builds structures and trains reinforcements with paid commands.")
	check(sim.surrender(1).ok and sim.match_state.status == "finished", "Solo commander surrender ends the match.")
	sim.load_default_scenario()
	check(sim.is_hostile(1, 2) and sim.match_state.mode == "1p_vs_ai", "Returning to skirmish restores enemy ownership.")
	if failures.is_empty():
		print("PASS: reference-matched Lantern Vault map, rock-gated expansions & bridges, NE chasm flyers, Rift Reavers & Dominators, Vault Borers, Rift Monoliths, and AI partner.")
	quit(0 if failures.is_empty() else 1)

func _check_ravine_routes(sim) -> void:
	var temple: Vector2 = sim.units[sim.match_state.temple_tag].pos
	check(sim.map_width == 208.0 and sim.map_height == 200.0, "Map matches the nearly square 208x200 Temple_of_the_Past proportions.")
	check(sim.terrain_style == "basalt" and sim.cliff_polygons.size() >= 8 and sim.water_polygons.is_empty(), "The defensive plateau uses connected basalt cliff massifs and chasm islands without a river.")
	for cliff_probe in [Vector2(115, 20), Vector2(140, 35), Vector2(20, 80), Vector2(110, 175)]:
		check(sim.is_cliff_at(cliff_probe) and sim._is_point_blocked_by_static(cliff_probe, 0.8), "Connected chasm cliffs block ground movement at %s." % cliff_probe)
	# Verify 9:00 and 6:00 starting Colony Hubs
	var hubs: Dictionary = {}
	var halls: Array[Dictionary] = []
	for unit in sim.units.values():
		if unit.unit_type == "colony_hub" and unit.owner in [1, 2]:
			hubs[unit.owner] = unit.pos
		elif unit.unit_type == "muster_hall" and unit.owner in [1, 2]:
			halls.append(unit)
			var route: Array = sim.compute_smooth_path(unit.rally_pos, temple, 0.8)
			check(not route.is_empty() and route[-1].distance_to(temple) < 15, "Both bases can reinforce the shared temple.")
	check(hubs.has(1) and hubs[1].distance_to(Vector2(72, 92)) < 4.0 and hubs.has(2) and hubs[2].distance_to(Vector2(112, 129)) < 4.0, "Commander 1 sits at 9 o'clock and Commander 2 sits at 6 o'clock.")
	check(halls.size() == 2, "Both commanders start with a Muster Hall.")
	if halls.size() == 2:
		var cross_route: Array = sim.compute_smooth_path(halls[0].rally_pos, halls[1].rally_pos, 0.8)
		check(not cross_route.is_empty() and cross_route[-1].distance_to(halls[1].rally_pos) < 6, "Both allied bases connect openly across the central diamond plateau.")
	check(sim.can_place_structure("silo", Vector2(83, 93)) and sim.can_place_structure("silo", Vector2(111, 117)), "Both allied bases have open buildable ground.")

	# Verify 12:00 and 3:00 natural expansions are blocked by destructible rocks until cleared!
	var north_exp := Vector2(108, 64)
	var east_exp := Vector2(139, 97)
	check(not sim.can_place_structure("colony_hub", north_exp) and not sim.can_place_structure("colony_hub", east_exp), "12 o'clock and 3 o'clock expansion sites are initially blocked by Collapsed Basalt.")
	var north_rock: Dictionary = sim.units.values().filter(func(u): return str(u.get("id", "")) == "exp_north_rock")[0]
	var p1_rifle: Dictionary = sim.units.values().filter(func(u): return u.owner == 1 and u.unit_type == "rifleman")[0]
	check(sim.issue_command([p1_rifle.tag], "attack_target", north_rock.pos, north_rock.tag).ok, "Allied units can explicitly target destructible expansion rocks.")
	p1_rifle["orders"].clear()

	# Verify SW & SE outer bypasses work at tick 0, while NE island has NO ground bridge!
	var ne_entry: Vector2 = sim.coop_mission.lanes["Rear"].entry
	var ne_cell := Vector2i(int(ne_entry.x / sim.PATH_CELL_SIZE), int(ne_entry.y / sim.PATH_CELL_SIZE))
	var temple_cell: Vector2i = sim._find_nearest_walkable_cell(Vector2i(int(temple.x / sim.PATH_CELL_SIZE), int(temple.y / sim.PATH_CELL_SIZE)))
	check(sim.astar_grid.get_point_path(ne_cell, temple_cell).is_empty(), "Northeast Chasm has no ground bridge to the central plateau.")

	for id in ["West", "North", "East", "Rear"]:
		var lane: Dictionary = sim.coop_mission.lanes[id]
		var tangent: Vector2 = lane.formation.normalized()
		var depth: Vector2 = tangent.orthogonal()
		if depth.dot(temple - lane.entry) < 0.0:
			depth = -depth
		for row in range(3):
			for index in range(-3, 4):
				var spawn: Vector2 = lane.entry + tangent * index * 2.15 + depth * row * 2.5
				check(not sim._is_point_blocked_by_static(spawn, 0.8), "%s spawn footprint (%d,%d) is on clear ground." % [lane.name, row, index])
		if id in ["West", "East"]:
			var bypass_cells: PackedVector2Array = sim.astar_grid.get_point_path(Vector2i(int(lane.entry.x / sim.PATH_CELL_SIZE), int(lane.entry.y / sim.PATH_CELL_SIZE)), temple_cell)
			check(not bypass_cells.is_empty(), "%s split approach reaches the temple at tick 0 via its open outer bypass." % lane.name)
		if lane.has("battery"):
			check(not sim._is_point_blocked_by_static(lane.battery, 2.05), "%s siege position is traversable." % lane.name)
			var siege_route: Array = sim.compute_smooth_path(lane.battery, temple, 2.05)
			check(not siege_route.is_empty() and siege_route[-1].distance_to(temple) < 15, "%s siege battery can advance to the temple." % lane.name)
			for hall in halls:
				var intercept: Array = sim.compute_smooth_path(hall.rally_pos, lane.battery, 0.8)
				check(not intercept.is_empty() and intercept[-1].distance_to(lane.battery) < 5, "Commander %d can reach %s siege position." % [hall.owner, lane.name])

	# Temporarily clear rocks in a scratch check on a cloned state? No — verify rock destruction opens NW bridge & both expansions cleanly, then restore!
	var saved_rocks: Array[Dictionary] = []
	for u in sim.units.values().duplicate():
		if bool(u.get("is_destructible_rock", false)):
			saved_rocks.append(u.duplicate(true))
			sim.units.erase(u.tag)
	sim._rebuild_astar_grid()
	check(sim.can_place_structure("colony_hub", north_exp) and sim.can_place_structure("colony_hub", east_exp), "Clearing expansion rocks makes both 12 o'clock and 3 o'clock Colony Hub sites buildable.")
	var nw_entry: Vector2 = sim.coop_mission.lanes["North"].entry
	var nw_open_cells: PackedVector2Array = sim.astar_grid.get_point_path(Vector2i(int(nw_entry.x / sim.PATH_CELL_SIZE), int(nw_entry.y / sim.PATH_CELL_SIZE)), temple_cell)
	check(not nw_open_cells.is_empty(), "Clearing nw_bridge_rock opens the Northwest Causeway ground route to the temple.")
	for monolith in sim.units.values():
		if bool(monolith.get("is_bonus_objective", false)):
			var m_cell: Vector2i = sim._find_nearest_walkable_cell(Vector2i(int(monolith.pos.x / sim.PATH_CELL_SIZE), int(monolith.pos.y / sim.PATH_CELL_SIZE)))
			check(not sim.astar_grid.get_point_path(temple_cell, m_cell).is_empty(), "Rift Monolith %s is reachable on foot from the central plateau." % monolith.id)
	for rk in saved_rocks:
		sim.units[rk.tag] = rk
	sim._rebuild_astar_grid()
