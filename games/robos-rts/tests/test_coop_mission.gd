extends SceneTree

const Mission = preload("res://scripts/engine/RTSCoopMission.gd")
const Mutators = preload("res://scripts/engine/RTSCoopMutators.gd")
const TEMPLATE = "res://scenarios/lantern-vault.jsonld"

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
		check(state.mutators.is_empty(), "Base tiers should have no mutations.")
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
		check(not sim.issue_command([ally.tag], "attack_target", Vector2(80, 54), state.temple_tag).ok, "Cannot target the temple.")
	check(not sim.is_hostile(1, 2) and sim.is_hostile(3, 2) and sim.is_hostile(3, 0), "Co-op teams are shared only against raiders.")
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
		# Keep the unattended fixture alive long enough to inspect wave scheduling.
		var temple: Dictionary = sim.units[sim.match_state.temple_tag]
		temple.hp = 100000.0
		temple.max_hp = temple.hp
		var interval: int = Mission.DIFFICULTIES.brutal.interval
		sim.step_ticks((30 + 2 * interval) * sim.TICK_RATE)
		var rear_raiders: Array = sim.units.values().filter(func(unit): return unit.owner == 3 and unit.pos.y >= 89.0)
		check(sim.match_state.wave == 3 and not rear_raiders.is_empty(), "Underpass spawns an extra column behind the temple on wave 3.")
		check("Siege West/East" in sim.match_state.next_wave_lanes, "The next-wave forecast identifies both batteries.")
		sim.step_ticks(interval * sim.TICK_RATE)
		var batteries: Array = sim.units.values().filter(func(unit): return unit.name == "Vault Borer")
		check(sim.match_state.wave == 4 and batteries.size() == 2, "Twin Sieges should spawn both batteries. Wave %d, batteries %d." % [sim.match_state.wave, batteries.size()])
	else:
		check(false, "Intensity 6 must be able to roll two interacting siege modifiers.")
	var valid_seed: int = sim.rng_seed
	data.intensity = 7
	check(not sim.load_scenario_dict(data).ok and sim.rng_seed == valid_seed, "Invalid lobby settings do not overwrite a running match.")
	sim.load_default_scenario()
	check(sim.is_hostile(1, 2) and sim.match_state.mode == "1p_vs_ai", "Returning to skirmish restores enemy ownership.")
	if failures.is_empty():
		print("PASS: six Brutal+ brackets, four base tiers, allied ownership, mutated waves and temple defeat.")
	quit(0 if failures.is_empty() else 1)
