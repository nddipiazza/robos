extends SceneTree

const Mission = preload("res://scripts/engine/RTSCoopMission.gd")

var sim: Node
var coop: Node
var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	coop = root.get_node("RTSCoop")
	sim.startup_complete = true
	if not _load("brutal"):
		quit(1)
		return

	var rifle: Dictionary = sim.spawn_unit("rifleman", Mission.RAIDERS, Vector2(252, 246))
	var target: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(255, 246))
	var army: Array[Dictionary] = [rifle]
	for type in ["howitzer", "kestrel_interceptor", "kestrel_assault", "skitterling", "bile_crawler", "needlewing", "sunblade", "prism_ray"]:
		army.append(sim.spawn_unit(type, Mission.RAIDERS, Vector2(250, 240)))
	var concord: Dictionary = army.back()
	for unit in army + [target]:
		unit.hold_fire = true
	_check_levels(army, 1, 1, 1, "Brutal starts at level one")
	_check(sim.unit_upgrade_level(concord, "shields") == 1 and sim.unit_upgrade_level(target, "weapons") == 0,
		"Enemy Concord shields and player weapons use their own upgrades")
	var early_damage := _hit(rifle, target)
	var early_armor_damage := _hit(target, rifle)

	_advance_to(599.0)
	_check_levels(army, 1, 1, 1, "Weapons stay at one before 10:00")
	_advance_to(600.0)
	_check_levels(army, 2, 1, 1, "Only weapons advance at 10:00")
	var later_damage := _hit(rifle, target)
	_check(later_damage > early_damage, "An existing Rifleman deals more damage after research")
	var late_ship: Dictionary = sim.spawn_unit("kestrel_interceptor", Mission.RAIDERS, Vector2(254, 245))
	_check(sim.unit_upgrade_level(late_ship, "weapons") == 2, "Reinforcements inherit already completed research")

	_advance_to(899.0)
	_check_levels(army, 2, 1, 1, "Armor stays at one before 15:00")
	var checkpoint: Dictionary = sim.capture_replay_checkpoint()
	_advance_to(900.0)
	_check_levels(army, 2, 2, 2, "Armor advances at 15:00")
	_check(_hit(target, rifle) < early_armor_damage and sim.unit_upgrade_level(concord, "shields") == 2,
		"Research improves damage reduction and Concord shield armor")
	sim.restore_replay_checkpoint(checkpoint)
	_advance_to(900.0)
	_check(sim.players[Mission.RAIDERS].upgrades.infantry_armor == 2, "Rewinding preserves the research schedule")
	_advance_to(1200.0)
	_check(sim.players[Mission.RAIDERS].upgrades.infantry_armor == 2
		and sim.players[Mission.RAIDERS].upgrades.ship_armor == 3
		and sim.players[Mission.RAIDERS].upgrades.concord_shields == 3
		and sim.players[Mission.RAIDERS].upgrades.brood_missiles == 3, "At 20:00 weapons, shields and other armor reach three")

	_check_replays()
	_check_difficulty("easy", 0)
	_check_difficulty("medium", 1)
	_check_difficulty("hard", 2)
	_check_difficulty("brutal_plus", 3, 1)
	print("Co-op enemy upgrades: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _load(difficulty: String, intensity := 0) -> bool:
	var ok: bool = coop.start_match(difficulty, intensity, 501, false)
	_check(ok, "Starts " + difficulty)
	sim.paused = true
	return ok

func _check_difficulty(difficulty: String, cap: int, intensity := 0) -> void:
	if not _load(difficulty, intensity):
		return
	_advance_to(1200.0)
	var ship: Dictionary = sim.spawn_unit("kestrel_interceptor", Mission.RAIDERS, Vector2(250, 240))
	_check(sim.unit_upgrade_level(ship, "weapons") == cap and sim.unit_upgrade_level(ship, "armor") == cap,
		"%s caps weapons and armor at %d" % [difficulty, cap])

func _check_replays() -> void:
	var replay := root.get_node("RTSReplay")
	var recorded: Dictionary = replay.build_replay_payload()
	_check(recorded.setup.get("timed_raider_research", false), "The new research rule is recorded")
	if replay.start_playback(recorded).ok:
		var unit: Dictionary = sim.spawn_unit("rifleman", Mission.RAIDERS, Vector2(250, 240))
		_check(sim.unit_upgrade_level(unit, "weapons") == 1, "New replays start with the timed research rule")
	else:
		_check(false, "The recorded mission loads")
	replay.stop_playback()
	recorded.setup.erase("timed_raider_research")
	if replay.start_playback(recorded).ok:
		var unit: Dictionary = sim.spawn_unit("rifleman", Mission.RAIDERS, Vector2(250, 240))
		_check(sim.unit_upgrade_level(unit, "weapons") == 0, "Older replays keep the old combat modifiers")
	else:
		_check(false, "The legacy replay loads")
	replay.stop_playback()

func _advance_to(seconds: float) -> void:
	sim.coop_mission.seek_clock(sim, seconds - sim.TICK_DT)
	sim.step_ticks(1)

func _hit(attacker: Dictionary, target: Dictionary) -> float:
	target.hp = target.max_hp
	var before: float = target.hp
	_check(sim._execute_weapon_hit(attacker, target), "The test attack hits")
	return before - float(target.hp)

func _check_levels(army: Array[Dictionary], weapons: int, armor: int, infantry_armor: int, message: String) -> void:
	for unit in army:
		var expected_armor: int = infantry_armor if unit.unit_type == "rifleman" else armor
		_check(sim.unit_upgrade_level(unit, "weapons") == weapons and sim.unit_upgrade_level(unit, "armor") == expected_armor,
			"%s (%s)" % [message, unit.unit_type])

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		printerr("FAIL: ", message)
