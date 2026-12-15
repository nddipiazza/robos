extends SceneTree

const Wire = preload("res://scripts/network/RTSWire.gd")
const CoopCommanders = preload("res://scripts/engine/RTSCoopCommanders.gd")

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		printerr("FAIL: ", msg)

func _run() -> void:
	await process_frame
	var sim = root.get_node("SimEngine")
	var coop = root.get_node("RTSCoop")
	var replay = root.get_node("RTSReplay")
	var commander = root.get_node("RTSCommanderAI")
	var rts_data = root.get_node("RTSData")
	sim.startup_complete = true

	# 1. Profile & 90-Point Mastery Normalization
	var norm_m: Array = CoopCommanders.normalize_mastery([[40, 20], [-5, 99], [12, 18]])
	_check(norm_m == [[30, 0], [0, 30], [12, 18]], "Mastery normalization strictly enforces 3 x 30 = 90 point cap.")
	_check(CoopCommanders.normalize_mastery([[12, 6], [7], []]) == [[12, 6], [7, 0], [0, 0]], "Partial allocations keep their points unspent.")
	var new_profile := CoopCommanders.build_lobby_payload(CoopCommanders.default_profile())
	_check(new_profile["1"].mastery == [[0, 0], [0, 0], [0, 0]] and new_profile["2"].mastery == new_profile["1"].mastery,
		"New profiles leave mastery points unspent for both commanders.")
	_check_unique_commander_picks(sim, coop, replay)
	_check_vaelis_gestation(sim, coop, replay)
	_check_vaelis_prestige_combat(sim, coop, commander)

	# 2. Marshal Vale (P0) + Hierarch Neral (P2 Matrix Legate): Starting Bases, Supply, Orbital Silos, Drop Pods, Top-Bars & Allied Passives
	var cfg_vale_neral := {
		"1": {"commander_id": "marshal_vale", "prestige": 0, "mastery": [[20, 10], [15, 15], [15, 15]]},
		"2": {"commander_id": "hierarch_neral", "prestige": 2, "mastery": [[20, 10], [10, 20], [0, 30]]},
	}
	_check(coop.start_match("medium", 0, 501, false, cfg_vale_neral), "Start Co-op match with Marshal Vale (P0) + Hierarch Neral (P2).")
	_check(CoopCommanders.is_active(sim), "CoopCommanders runtime is active on match_state.")
	_check(sim.players[1].faction == "humans" and sim.players[2].faction == "aliens", "Seat 1 is Meridian Guard (humans) and Seat 2 is Aurelian Concord (aliens).")
	_check(int(sim.players[2].supply_cap) == 200, "Hierarch Neral Glory of the Concord grants 200/200 supply at 0:00.")

	var sr_neral: Dictionary = CoopCommanders.seat_runtime(sim, 2)
	_check(is_equal_approx(float(sr_neral.get("max_energy", 0.0)), 290.0) and is_equal_approx(float(sr_neral.get("energy", 0.0)), 140.0),
		"Neral Mastery 3B (30 pts) scales starting/max Arkship Energy to 140 / 290.")

	# Instant Orbital Provision Silo for Marshal Vale
	var vale_pioneer: Dictionary = {}
	var vale_hub: Dictionary = {}
	var neral_hall: Dictionary = {}
	for u in sim.units.values():
		if int(u.owner) == 1 and bool(u.is_worker) and vale_pioneer.is_empty():
			vale_pioneer = u
		elif int(u.owner) == 1 and bool(u.get("is_town_hall", false)):
			vale_hub = u
		elif int(u.owner) == 2 and bool(u.get("is_town_hall", false)):
			neral_hall = u
	var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
	var vale_buttons: Array = battle.coop_topbar_buttons()
	_check(vale_buttons.size() == 2 and not vale_buttons[0].ready and not vale_buttons[1].ready
		and vale_buttons[0].rem_sec == 180.0 and vale_buttons[1].rem_sec == 300.0
		and vale_buttons[0].cd_frac == 1.0 and vale_buttons[1].cd_frac == 1.0,
		"Vale's top bar starts both powers at full cooldown with mastery applied.")
	for cmd in ["calldown_harrier_strike", "calldown_flagship_starfall"]:
		_check(not sim.issue_command([vale_hub.tag], cmd, vale_hub.pos).ok, "Vale cannot cast %s at match start." % cmd)
	_check(replay.build_replay_payload().setup.get("vale_full_starting_cooldowns", false), "New replays preserve Vale's starting cooldown rule.")
	var cap_before: int = int(sim.players[1].supply_cap)
	sim.players[1]["crystal"] = 600
	var silo_pt := (vale_hub.pos as Vector2) + Vector2(14.0, 10.0)
	for ang_i in range(16):
		var cand_s := (vale_hub.pos as Vector2) + Vector2.from_angle(float(ang_i) * TAU / 16.0) * 14.0
		if sim.can_see_position(1, cand_s) and sim.can_place_structure("silo", cand_s):
			silo_pt = cand_s
			break
	var reach: float = float(rts_data.get_unit_def("silo").radius) + float(vale_pioneer.radius) + 1.5
	_check(vale_pioneer.pos.distance_to(silo_pt) > reach, "The construction site starts out of the Pioneer's reach.")
	var silo_res: Dictionary = sim.issue_command([vale_pioneer.tag], "build_silo", silo_pt)
	_check(silo_res.ok and vale_pioneer.orders.front().type == "build", "Orbital Silo placement orders the Pioneer to travel.")
	sim.step_ticks(1)
	_check(sim.players[1].supply_cap == cap_before and sim.players[1].crystal == 600,
		"An Orbital Silo spends no crystal and gives no supply before the Pioneer arrives.")
	for _tick in range(10 * sim.TICK_RATE):
		if vale_pioneer.pos.distance_to(silo_pt) <= reach:
			break
		sim.step_ticks(1)
	_check(vale_pioneer.pos.distance_to(silo_pt) <= reach, "The Pioneer reaches the Orbital Silo site.")
	sim.step_ticks(1)
	var silos: Array = sim.units.values().filter(func(unit): return unit.unit_type == "silo" and unit.pos == silo_pt)
	_check(silos.size() == 1 and silos[0].build_progress == 1.0 and silos[0].build_total_time == 0.0,
		"The Orbital Silo completes on the first tick in construction range.")
	_check(sim.players[1].supply_cap == cap_before + 8 and sim.players[1].crystal == 600 - rts_data.get_unit_def("silo").crystal_cost
		and vale_pioneer.orders.is_empty(), "The completed Silo grants supply, charges once, and releases its builder.")

	# Orbital Drop-Pod Deployment directly to Rally Point + Drop-Pod Haste + Frontier Munitions Allied Passive
	var hall_pt := (vale_hub.pos as Vector2) + Vector2(15.0, -10.0)
	for ang_m in range(16):
		var cand_m := (vale_hub.pos as Vector2) + Vector2.from_angle(float(ang_m) * TAU / 16.0) * 18.0
		if sim.can_place_structure("muster_hall", cand_m):
			hall_pt = cand_m
			break
	var hall_m: Dictionary = sim.spawn_unit("muster_hall", 1, hall_pt, "", 1.0)
	var drop_rally := Vector2(190.0, 266.0)
	sim.issue_command([hall_m.tag], "rally", drop_rally)
	sim.players[1]["crystal"] = 600
	_check(bool(sim.issue_command([hall_m.tag], "train_rifleman").get("ok", false)), "Queue Rifleman at Vale's Muster Hall.")
	sim.step_ticks(14 * sim.TICK_RATE)
	var dropped_rifleman: Dictionary = {}
	for u in sim.units.values():
		if int(u.owner) == 1 and str(u.unit_type) == "rifleman":
			dropped_rifleman = u
			break
	_check(not dropped_rifleman.is_empty() and (dropped_rifleman.pos as Vector2).distance_to(drop_rally) <= 8.0,
		"Vale combat units deploy directly to the frontline rally point via Orbital Drop Pod.")
	_check(int(dropped_rifleman.get("coop_haste_until", 0)) > sim.tick, "Orbital Drop-Pod applies Mastery 1B Drop-Pod Haste.")

	var neral_sunblade: Dictionary = sim.spawn_unit("sunblade", 2, (neral_hall.pos as Vector2) + Vector2(-10.0, -8.0))
	_check(CoopCommanders.attack_speed_multiplier(sim, neral_sunblade) >= 1.149,
		"Vale's Frontier Munitions Allied Global Passive grants +15% attack speed to Seat 2's units too.")

	# Stabilizer Medpacks: Triage Specialist heals Mechanical units & grants -25% damage taken
	var vale_tank: Dictionary = sim.spawn_unit("howitzer", 1, (vale_hub.pos as Vector2) + Vector2(8.0, 12.0))
	vale_tank["hp"] = 70.0
	var vale_medic: Dictionary = sim.spawn_unit("triage_specialist", 1, (vale_tank.pos as Vector2) + Vector2(2.0, 0.0))
	_check(sim.can_restore(vale_medic, vale_tank), "Vale's Triage Specialist can heal friendly Mechanical vehicles.")
	sim.issue_command([vale_medic.tag], "restore_vitals", vale_tank.pos, int(vale_tank.tag))
	sim.step_ticks(2 * sim.TICK_RATE)
	_check(float(vale_tank.hp) > 70.0 and int(vale_tank.get("stabilizer_medpack_until", 0)) > sim.tick,
		"Stabilizer Medpacks restores Mechanical HP and applies -25% incoming damage reduction.")

	# Aegis Ward Allied Global Death-Save (Seat 2 Neral saves Seat 1 Vale's Rifleman from lethal blow!)
	var dummy_foe: Dictionary = sim.spawn_unit("skirmisher", 3, (dropped_rifleman.pos as Vector2) + Vector2(2.0, 0.0))
	sim._apply_damage_to_target(dummy_foe, dropped_rifleman, 999.0, {}, 1.0, true)
	_check(float(dropped_rifleman.hp) > 0.0 and int(dropped_rifleman.get("coop_invulnerable_until", 0)) > sim.tick,
		"Neral's Aegis Ward Allied Global Passive intercepts lethal damage on Seat 1's unit and grants 5s invulnerability.")
	sim.units.erase(dummy_foe.tag)

	# Hierarch Neral P2 Matrix Legate Mass Teleport + Aegis Overcharge + Solar Barrage + Vale Top-Bar Calldowns
	var pm1_pos := (neral_sunblade.pos as Vector2) + Vector2(1.5, 0.0)
	_check(bool(sim.issue_command([neral_hall.tag], "calldown_power_matrix", pm1_pos).get("ok", false)), "Neral casts initial Project Power Matrix.")
	_check(sim.is_powered(2, pm1_pos), "Projected Power Matrix powers nearby ground.")
	var pm2_pos := Vector2(204.0, 286.0)
	_check(bool(sim.issue_command([neral_hall.tag], "calldown_power_matrix", pm2_pos).get("ok", false)), "Neral P2 recasts Project Power Matrix with 0s cooldown.")
	_check((neral_sunblade.pos as Vector2).distance_to(pm2_pos) <= 9.0, "Neral P2 Matrix Legate teleports combat units from previous matrix to new matrix.")

	sim.coop_mission.seek_clock(sim, 180.0 - sim.TICK_DT)
	_check(not sim.issue_command([vale_hub.tag], "calldown_harrier_strike", vale_hub.pos).ok, "Harrier Strike stays blocked one tick before expiry.")
	sim.step_ticks(1)
	vale_buttons = battle.coop_topbar_buttons()
	_check(vale_buttons.size() == 2 and vale_buttons[0].ready and not vale_buttons[1].ready,
		"Harrier Strike unlocks independently when its starting cooldown expires.")

	sim.coop_mission.seek_clock(sim, 300.0 - sim.TICK_DT)
	_check(not sim.issue_command([vale_hub.tag], "calldown_flagship_starfall", vale_hub.pos).ok, "The Starfall stays blocked one tick before expiry.")
	sim.step_ticks(1)
	vale_buttons = battle.coop_topbar_buttons()
	_check(vale_buttons.size() == 2 and vale_buttons[0].ready and vale_buttons[1].ready, "The Starfall also unlocks when its starting cooldown expires.")
	battle.free()
	var spotter_vale: Dictionary = sim.spawn_unit("rifleman", 1, drop_rally)
	var target_foe: Dictionary = sim.spawn_unit("carapace_bulwark", 3, drop_rally + Vector2(3.0, 0.0))
	target_foe["max_hp"] = 2500.0
	target_foe["hp"] = 2500.0
	sim.step_ticks(1)
	var strike_point: Vector2 = target_foe.pos
	var unexplored := Vector2(14.0, 14.0)
	var fog_cell: Vector2i = sim.vision._cell(unexplored)
	# Lantern Vault starts with mapped terrain. Make this cell unknown for the calldown test.
	sim.vision._players[1].cells[fog_cell.y * sim.vision.size.x + fog_cell.x] = sim.vision.UNEXPLORED
	_check(not sim.has_explored_position(1, unexplored) and not sim.can_see_position(1, unexplored),
		"The Starfall fixture targets fully unexplored terrain.")
	_check(not sim.issue_command([vale_hub.tag], "calldown_harrier_strike", unexplored).ok,
		"Harrier Strike still requires vision.")
	var before_strike: float = target_foe.hp
	var impact_heights: Array[float] = []
	var on_harrier_impact := func(source: Dictionary, ability: String, _point: Vector2) -> void:
		if ability == "harrier_strike_impact":
			impact_heights.append(float(source.flight_height))
	_check(bool(sim.issue_command([vale_hub.tag], "calldown_harrier_strike", target_foe.pos).get("ok", false)), "Vale casts Dusk Harrier Airstrike.")
	var harriers: Array = sim.units.values().filter(func(u): return int(u.owner) == 1 and str(u.unit_type) == "dusk_harrier" and bool(u.get("cloaked", false)))
	_check(harriers.size() == 4 and harriers.all(func(u): return u.flight_height > 30.0 and u.pos.distance_to(strike_point) > 20.0),
		"Four cloaked Harriers enter from high altitude outside the strike zone.")
	_check(is_equal_approx(target_foe.hp, before_strike), "Harrier Strike waits for the incoming wing before dealing damage.")
	sim.units.erase(spotter_vale.tag)

	_check(sim.issue_command([vale_hub.tag], "calldown_flagship_starfall", unexplored).ok, "Vale calls down Flagship Starfall through unexplored fog.")
	var flagship: Dictionary = {}
	for u in sim.units.values():
		if int(u.owner) == 1 and str(u.unit_type) == "flagship_starfall":
			flagship = u
			break
	_check(not flagship.is_empty() and flagship.pos.is_equal_approx(unexplored) and is_equal_approx(float(flagship.max_hp), 1500.0),
		"Flagship Starfall arrives at the target with 1,500 HP.")
	var fs_abils: Array = flagship.get("abilities", [])
	_check(fs_abils.has("move") and fs_abils.has("dreadnought_beam") and fs_abils.has("dreadnought_jump") and fs_abils.has("deploy_point_defense_drone") and fs_abils.has("vale_afterburners"),
		"Flagship Starfall retains full base + commander abilities on its Command Card.")
	_check(bool(sim.issue_command([flagship.tag], "deploy_point_defense_drone", flagship.pos).get("ok", false)), "The Starfall deploys Point Defense Drone.")
	var drones: Array = sim.units.values().filter(func(u): return int(u.owner) == 1 and u.unit_type == "point_defense_drone")
	_check(sim.unit_lifetime_fraction(flagship) == 1.0 and harriers.all(func(u): return sim.unit_lifetime_fraction(u) == 1.0)
		and drones.size() == 1 and sim.unit_lifetime_fraction(drones[0]) == 1.0,
		"Vale's calldowns start with full lifetime bars.")
	_check(sim.unit_lifetime_fraction(dropped_rifleman) == 0.0, "Permanent reinforcements have no lifetime bar.")

	_check(bool(sim.issue_command([neral_hall.tag], "calldown_aegis_overcharge").get("ok", false)), "Neral casts global Aegis Overcharge.")
	_check(float(dropped_rifleman.get("aegis_overcharge_hp", 0.0)) >= 300.0 and float(neral_sunblade.get("aegis_overcharge_hp", 0.0)) >= 300.0,
		"Aegis Overcharge shields both allied commanders' units (scaled by Mastery 1A).")
	sim.ability_triggered.connect(on_harrier_impact)
	sim.step_ticks(45)
	_check(impact_heights.size() == 1 and target_foe.hp < before_strike and harriers.all(func(u): return u.has("harrier_descent")),
		"The first ground impact lands while the wing is still descending.")
	sim.step_ticks(sim.TICK_RATE * 2 - 45)
	_check(is_equal_approx(sim.unit_lifetime_fraction(flagship), 58.0 / 60.0)
		and harriers.all(func(u): return sim.unit_lifetime_fraction(u) < 1.0),
		"Lifetime bars drain with the simulation clock, including during orbital descent.")
	sim.ability_triggered.disconnect(on_harrier_impact)
	_check(impact_heights.size() == 3 and impact_heights[0] > impact_heights[1] and impact_heights[1] > impact_heights[2],
		"The wing strafes three times at decreasing altitude.")
	_check(harriers.all(func(u): return not u.has("harrier_descent") and not u.is_immobile and is_equal_approx(u.flight_height, 3.4) and u.pos.distance_to(strike_point) < 9.0),
		"All four Harriers finish at combat altitude and can take orders.")
	_check(bool(sim.issue_command([neral_hall.tag], "calldown_solar_barrage", target_foe.pos).get("ok", false)), "Neral unleashes Solar Bombardment.")
	coop.leave()

	# 3. Brood Matriarch Vaelis (P0) + Hierarch Neral (P3): Hero Gestation, Kit, Assimilation Drops, Virulent Living Ground, 0-Cost Abyssal Worm & Free Revival
	var cfg_vaelis_p3 := {
		"1": {"commander_id": "matriarch_vaelis", "prestige": 0, "mastery": [[15, 15], [15, 15], [15, 15]]},
		"2": {"commander_id": "hierarch_neral", "prestige": 3, "mastery": [[15, 15], [15, 15], [15, 15]]},
	}
	_check(coop.start_match("medium", 0, 502, false, cfg_vaelis_p3), "Start Co-op match with Brood Matriarch Vaelis (P0) + Hierarch Neral (P3).")
	# Keep Neral's calldowns available for manual ability checks when the first wave arrives.
	commander.set_coop_partner(2, false)
	_check(sim.players[1].faction == "monsters", "Seat 1 starts as Gnarl Brood (monsters) with Brood Nest & Living Ground.")
	sim.coop_mission.seek_clock(sim, 240.0 - 2.0 * sim.TICK_DT)
	sim.step_ticks(1)
	var sr_vaelis: Dictionary = CoopCommanders.seat_runtime(sim, 1)
	_check(int(sr_vaelis.get("hero_tag", 0)) == 0, "Vaelis stays in gestation until 4:00.")
	sim.step_ticks(1)
	var hero_tag: int = int(sr_vaelis.get("hero_tag", 0))
	_check(hero_tag > 0 and sim.units.has(hero_tag), "Brood Matriarch Vaelis emerges from Brood Nest at 4:00.")
	var vaelis: Dictionary = sim.units[hero_tag]
	var vaelis_wpn: Dictionary = vaelis.get("weapon", {})
	_check(vaelis_wpn.damage == 55.0 and vaelis_wpn.bonus.is_empty() and vaelis_wpn.period == 1.5 and vaelis_wpn.targets_air,
		"Vaelis attacks for 40 plus mastery every 1.5 seconds with no armor bonus.")
	_check(vaelis.energy == 100.0 and vaelis.max_shields == 200.0 and vaelis.vaelis_wave_ready == 600 * sim.TICK_RATE,
		"Vaelis spawns with 100 energy, a 200-point Carapace cap, and Wave locked until 10:00.")

	# Verify Basic Attack Fury ramp + 4-bounce sequential Chain Reaction psionic lightning forks
	var saved_vpos: Vector2 = vaelis.pos
	var open_arena := Vector2(204.0, 250.0)
	vaelis["pos"] = open_arena
	vaelis["prev_pos"] = open_arena
	var chain_arc_hits: Array[Vector2] = []
	var on_chain_arc := func(_from_p: Vector2, to_p: Vector2, wname: String, _sp: bool, _oid: int) -> void:
		if wname == "Chain Reaction":
			chain_arc_hits.append(to_p)
	sim.projectile_fired.connect(on_chain_arc)
	var chain_foes: Array[Dictionary] = []
	for ci in range(5):
		var cf: Dictionary = sim.spawn_unit("rifleman", 3, open_arena + Vector2(3.0 + float(ci) * 2.2, 0.25 * float(ci)))
		cf["max_hp"] = 500.0
		cf["hp"] = 500.0
		cf["hold_fire"] = true
		chain_foes.append(cf)
	sim.step_ticks(1)
	var nest: Dictionary = sim.units.values().filter(func(u): return u.owner == 1 and u.unit_type == "brood_nest").front()
	var nursery: Dictionary = sim.spawn_unit("spore_nursery", 1, nest.pos + Vector2(7, 0))
	sim.players[1].crystal = 800
	sim.players[1].aether = 800
	_check(not sim.issue_command([nursery.tag], "research_vaelis_chain_reaction").ok, "Chain Reaction requires a Brood Lair.")
	nest["structure_form"] = "brood_lair"
	_check(nursery.abilities.has("research_vaelis_chain_reaction") and sim.issue_command([nursery.tag], "research_vaelis_chain_reaction").ok,
		"The Spore Nursery can research Chain Reaction.")
	if not nursery.production_queue.is_empty():
		nursery.production_queue[0].progress = nursery.production_queue[0].total_time
		sim.step_ticks(1)
	sim.issue_command([hero_tag], "attack_target", chain_foes[0].pos, int(chain_foes[0].tag))
	for _atk_t in range(2 * sim.TICK_RATE):
		sim.step_ticks(1)
		if chain_arc_hits.size() >= 4:
			break
	sim.projectile_fired.disconnect(on_chain_arc)
	_check(int(vaelis.get("vaelis_fury_stacks", 0)) == 1 and chain_arc_hits.size() == 4 and is_equal_approx(float(chain_foes[4].hp), 490.0),
		"One basic attack grants one Fury stack and forks four 10-damage Chain Reaction arcs (arcs=%d)." % chain_arc_hits.size())
	for cf_clean in chain_foes:
		sim.units.erase(int(cf_clean.tag))
	sim.issue_command([hero_tag], "stop")
	vaelis["pos"] = saved_vpos
	vaelis["prev_pos"] = saved_vpos
	sim._refresh_vision()

	# Virulent Living Ground Allied Global Passive on Seat 2 ground unit
	var ally_on_creep: Dictionary = sim.spawn_unit("sunblade", 2, (vaelis.pos as Vector2) + Vector2(2.5, 0.0))
	ally_on_creep["hp"] = 50.0
	_check(sim.has_living_ground(ally_on_creep.pos) and CoopCommanders.attack_speed_multiplier(sim, ally_on_creep) >= 1.29,
		"Virulent Living Ground grants +30% attack speed to allied ground units on living ground.")
	sim.step_ticks(2 * sim.TICK_RATE)
	_check(float(ally_on_creep.hp) > 54.0, "Virulent Living Ground regenerates allied ground unit HP.")

	# Hero Active Kit + Mutating Carapace Shields + Shared Assimilation Aura Resource Drops
	var victim1: Dictionary = sim.spawn_unit("rifleman", 3, (vaelis.pos as Vector2) + Vector2(6.0, 0.0))
	var victim2: Dictionary = sim.spawn_unit("breacher", 3, (vaelis.pos as Vector2) + Vector2(7.5, 1.0))
	sim.step_ticks(1)
	var c1_before: int = int(sim.players[1].crystal)
	var c2_before: int = int(sim.players[2].crystal)
	var a2_before: int = int(sim.players[2].aether)
	_check(bool(sim.issue_command([hero_tag], "vaelis_assimilation_aura").get("ok", false)), "Vaelis activates Assimilation Aura.")
	_check(bool(sim.issue_command([hero_tag], "vaelis_leaping_strike", victim1.pos).get("ok", false)), "Vaelis casts Rending Leap onto enemy.")
	_check(vaelis.energy == 50.0 and vaelis.get("cd_vaelis_leaping_strike", 0) <= sim.tick and sim.units.has(victim2.tag),
		"Leap spends 50 energy with no fixed cooldown and leaves nearby enemies intact.")
	var before_shift: float = vaelis.shields
	_check(before_shift > 0.0, "Mutating Carapace converts Vaelis ability damage into temporary shields.")
	_check(sim.issue_command([hero_tag], "vaelis_psionic_shift", victim2.pos).ok and vaelis.energy == 0.0,
		"Vaelis can cast Shift immediately after Leap and spends the remaining 50 energy.")
	_check(not sim.issue_command([hero_tag], "vaelis_leaping_strike", vaelis.pos).ok, "A primary ability rejects a cast without energy.")
	_check(vaelis.cd_vaelis_assimilation_aura == sim.tick + 120 * sim.TICK_RATE, "Assimilation Aura recharges in 120 seconds.")
	_check(int(sim.players[1].crystal) > c1_before and int(sim.players[2].crystal) > c2_before and int(sim.players[2].aether) > a2_before,
		"Assimilation Aura enemy kills grant bonus Crystal and Aether to BOTH allied commanders.")

	_check(not sim.issue_command([hero_tag], "vaelis_immobilization_wave").ok, "Wave cannot fire before 10:00.")
	nest["structure_form"] = "brood_hive"
	_check(sim.issue_command([nursery.tag], "research_vaelis_ability_efficiency").ok, "The Spore Nursery can research Ability Efficiency at Hive tech.")
	if not nursery.production_queue.is_empty():
		nursery.production_queue[0].progress = nursery.production_queue[0].total_time
		sim.step_ticks(1)
	_check(CoopCommanders.vaelis_ability_cost(sim, vaelis, "vaelis_leaping_strike") == 40.0, "Ability Efficiency lowers the energy cost by 20%.")
	sim.coop_mission.seek_clock(sim, 600.0 - sim.TICK_DT)
	var stun_foe: Dictionary = sim.spawn_unit("skirmisher", 3, (vaelis.pos as Vector2) + Vector2(10.0, 0.0))
	stun_foe["max_hp"] = 600.0
	stun_foe["hp"] = 600.0
	vaelis["hold_fire"] = true
	var ally_shooter: Dictionary = sim.spawn_unit("rifleman", 2, stun_foe.pos + Vector2(4, 0))
	ally_shooter["hold_fire"] = true
	sim.step_ticks(1)
	var durability: float = stun_foe.hp + stun_foe.shields
	_check(bool(sim.issue_command([hero_tag], "vaelis_immobilization_wave").get("ok", false)), "Vaelis unleashes Immobilization Wave at 10:00.")
	var next_wave_ready: int = vaelis.vaelis_wave_ready
	_check(next_wave_ready == sim.tick + 144 * sim.TICK_RATE, "Ability Efficiency reduces Wave's 180-second cooldown to 144 seconds.")
	_check(stun_foe.hp + stun_foe.shields < durability and stun_foe.get("vaelis_stun_until", 0) == sim.tick + 10 * sim.TICK_RATE,
		"Immobilization Wave starts dealing damage and stuns for 10s.")
	var after_cast: float = stun_foe.hp + stun_foe.shields
	_check(sim.can_attack(ally_shooter, stun_foe) and sim._execute_weapon_hit(ally_shooter, stun_foe)
		and stun_foe.hp + stun_foe.shields < after_cast, "Allied weapons damage enemies stunned by Vaelis.")
	var dealt: float = vaelis.damage_dealt
	var pinned_position: Vector2 = stun_foe.pos
	_check(not sim.issue_command([stun_foe.tag], "move", pinned_position + Vector2(8, 0)).ok, "Enemies cannot take orders while stunned.")
	sim.step_ticks(sim.TICK_RATE)
	_check(vaelis.damage_dealt > dealt and stun_foe.pos.is_equal_approx(pinned_position),
		"Immobilization Wave continues damaging its pinned target.")
	sim.units.erase(ally_shooter.tag)
	sim.units.erase(stun_foe.tag)
	vaelis["hold_fire"] = false

	# 0-Cost Abyssal Worm Detector & Shared 2-Player Ground Transport
	var tm_pos := (vaelis.pos as Vector2) + Vector2(-7.0, 6.0)
	var tm: Dictionary = sim.spawn_unit("tunnel_mouth", 1, tm_pos, "", 1.0)
	var worm_pt := Vector2(184.0, 232.0)
	for wi in range(16):
		var cand_w := (vaelis.pos as Vector2) + Vector2.from_angle(float(wi) * TAU / 16.0) * 18.0
		if sim.can_place_structure("brood_tunnel_worm", cand_w) and not sim._ground_mobile_overlaps(cand_w, 4.0):
			worm_pt = cand_w
			break
	var spotter_v: Dictionary = sim.spawn_unit("skitterling", 1, worm_pt + Vector2(8.5, 0.0))
	sim.step_ticks(1)
	var worm_c_before: int = int(sim.players[1].crystal)
	var worm_a_before: int = int(sim.players[1].aether)
	_check(bool(sim.issue_command([tm.tag], "summon_brood_worm", worm_pt).get("ok", false)), "Vaelis erupts an Abyssal Worm in visible territory.")
	_check(int(sim.players[1].crystal) == worm_c_before and int(sim.players[1].aether) == worm_a_before, "Vaelis Abyssal Worms cost 0 Crystal and 0 Aether.")
	var worm: Dictionary = {}
	for u in sim.units.values():
		if int(u.owner) == 1 and str(u.unit_type) == "brood_tunnel_worm":
			worm = u
			break
	_check(not worm.is_empty() and bool(worm.get("is_detector", false)), "Abyssal Worm is an active Detector and living ground source.")
	_check(sim.can_enter_brood_tunnel(ally_on_creep, tm), "Allied Seat 2 ground units can enter Vaelis's shared Abyssal Tunnel Network.")

	# Neral P3 Orbital Strike spawns Unbound Fanatics & disables Aegis Ward
	var neral_h3: Dictionary = {}
	for u in sim.units.values():
		if int(u.owner) == 2 and bool(u.get("is_town_hall", false)):
			neral_h3 = u
			break
	var spotter_n3: Dictionary = sim.spawn_unit("sunblade", 2, worm_pt + Vector2(-3.0, 2.0))
	sim._refresh_vision()
	_check(bool(sim.issue_command([neral_h3.tag], "calldown_orbital_lance", spotter_n3.pos).get("ok", false)), "Neral P3 casts Orbital Strike.")
	sim.step_ticks(2 * sim.TICK_RATE)
	var fanatics: int = sim.units.values().filter(func(u): return int(u.owner) == 2 and str(u.unit_type) == "unbound_fanatic").size()
	_check(fanatics >= 3, "Neral P3 Arkship Commandant spawns Unbound Fanatics at Orbital Strike impacts (count=%d)." % fanatics)

	# Slay Vaelis -> verify P3 disables Aegis Ward AND Vaelis auto-revives for free in 60s
	var boss_killer: Dictionary = sim.spawn_unit("skirmisher", 3, (vaelis.pos as Vector2) + Vector2(2.0, 0.0))
	sim._apply_damage_to_target(boss_killer, vaelis, 5000.0, {}, 1.0, true)
	sim.units.erase(boss_killer.tag)
	sim.units.erase(spotter_v.tag)
	_check(int(sr_vaelis.get("hero_tag", 0)) == 0 and int(sr_vaelis.get("hero_respawn_tick", -1)) > sim.tick,
		"Slain Vaelis enters 60s free Brood Nest regeneration (and Neral P3 properly disabled Aegis Ward).")
	sim.step_ticks(61 * sim.TICK_RATE)
	_check(int(sr_vaelis.get("hero_tag", 0)) > 0 and sim.units.has(int(sr_vaelis.get("hero_tag", 0))),
		"Brood Matriarch Vaelis revives automatically at her Brood Nest after 60s.")
	var revived: Dictionary = sim.units.get(int(sr_vaelis.get("hero_tag", 0)), {})
	_check(revived.get("vaelis_wave_ready", 0) == next_wave_ready,
		"Reviving before the next Wave does not reset its cooldown.")
	coop.leave()

	# 4. 100% Camera-Gated, Fog-Compliant AI Brain + Deterministic Replay & Checkpointed Rewind Audit Across All 3 Commanders
	var ai_pair_1 := {
		"1": {"commander_id": "matriarch_vaelis", "prestige": 0, "mastery": [[15, 15], [15, 15], [15, 15]]},
		"2": {"commander_id": "hierarch_neral", "prestige": 0, "mastery": [[15, 15], [15, 15], [15, 15]]},
	}
	commander.recorded_orders.clear()
	commander.recorded_accepted_orders = 0
	commander.record_orders = true
	_check(coop.start_match("medium", 0, 909, true, ai_pair_1), "Launch Watch AI Co-op with Vaelis (Seat 1) + Neral (Seat 2).")

	var audit_1 := _audit_ai_window(sim, replay, rts_data, 96, 48)
	var digest_48: String = str(audit_1["digest_mid"])
	var digest_96: String = Wire.digest(sim)
	commander.record_orders = false

	_check(int(audit_1["fog_violations"]) == 0, "Zero AI fog-of-war violations for Vaelis + Neral (violations=%d)." % int(audit_1["fog_violations"]))
	_check(int(audit_1["camera_violations"]) == 0, "Zero AI off-camera violations for Vaelis + Neral (violations=%d)." % int(audit_1["camera_violations"]))

	var payload: Dictionary = replay.build_replay_payload()
	var actions: Array = payload.get("actions", [])
	var ai_cmds: int = actions.filter(func(a): return str(a.get("phase", "")) == "ai" and str(a.get("kind", "")) == "cmd").size()
	_check(ai_cmds == commander.recorded_accepted_orders and ai_cmds >= 20,
		"100%% of accepted Vaelis + Neral AI commands went through RTSCommanderAI.issue_order (%d == %d)." % [ai_cmds, commander.recorded_accepted_orders])
	var p1_built_pool: bool = actions.any(func(a): return int(a.get("player", 0)) == 1 and str(a.get("cmd", "")) == "build_hatchling_pool")
	var p2_cast_matrix_or_gate: bool = actions.any(func(a): return int(a.get("player", 0)) == 2 and str(a.get("cmd", "")) in ["calldown_power_matrix", "build_resonator", "build_waystone"])
	_check(p1_built_pool and p2_cast_matrix_or_gate, "Vaelis and Neral AI execute faction-specific camera-gated openings.")

	# Verify spacious SimCity layout & zero trapped ground units across both AI bases!
	var trapped_units := _count_trapped_ai_ground_units(sim, [1, 2], Vector2(204.0, 290.0))
	_check(trapped_units == 0, "Zero AI ground units are trapped inside base structure pockets (trapped=%d)." % trapped_units)

	# Deterministic Replay + Checkpointed Rewind Verification with Co-op Commanders
	_check(int(payload.setup.get("vaelis_initial_spawn_seconds", -1)) == 240 and payload.setup.get("vaelis_combat_balance", false),
		"Co-op recordings store Vaelis's spawn time and combat rules.")
	var play_res: Dictionary = replay.start_playback(payload)
	_check(bool(play_res.get("ok", false)), "Start Replay Playback for Vaelis + Neral Co-op Commander match.")
	sim.step_ticks(96 * sim.TICK_RATE)
	_check(Wire.digest(sim) == digest_96, "Replay playback to 96s reproduces bit-exact simulation + commander_runtime digest.")
	replay.seek_to_tick(48 * sim.TICK_RATE)
	while replay.is_seeking():
		replay._step_seek_budget()
	_check(Wire.digest(sim) == digest_48, "Checkpointed backward rewind to 48s reproduces bit-exact simulation + commander_runtime digest.")
	replay.stop_playback()

	# Also audit Marshal Vale (P3 Rebel Raider) AI camera & fog compliance
	var ai_pair_2 := {
		"1": {"commander_id": "marshal_vale", "prestige": 3, "mastery": [[15, 15], [15, 15], [15, 15]]},
		"2": {"commander_id": "matriarch_vaelis", "prestige": 1, "mastery": [[15, 15], [15, 15], [15, 15]]},
	}
	commander.recorded_orders.clear()
	commander.recorded_accepted_orders = 0
	commander.record_orders = true
	_check(coop.start_match("medium", 0, 910, true, ai_pair_2), "Launch Watch AI Co-op with Vale (P3) + Vaelis (P1).")
	var audit_2 := _audit_ai_window(sim, replay, rts_data, 60, 30)
	commander.record_orders = false
	_check(int(audit_2["fog_violations"]) == 0 and int(audit_2["camera_violations"]) == 0,
		"Zero fog (%d) or off-camera (%d) violations for Vale P3 + Vaelis P1 AI." % [int(audit_2["fog_violations"]), int(audit_2["camera_violations"])])
	coop.leave()

	if failures.is_empty():
		print("PASS: All Co-op Commander simulation, Prestige, Mastery, Top-Bar, Hero, AI camera/fog & replay checks succeeded!")
		quit(0)
	else:
		printerr("FAILED %d Co-op Commander checks." % failures.size())
		quit(1)

func _check_unique_commander_picks(sim, coop, replay) -> void:
	var duplicate := {"1": {"commander_id": "marshal_vale", "prestige": 1}, 2: {"commander_id": "marshal_vale", "prestige": 3}}
	var previous_units: int = sim.units.size()
	_check(not coop.start_match("medium", 0, 501, false, duplicate) and coop.status.contains("both seats"),
		"The lobby rejects matching commander IDs even at different prestige tiers.")
	var scenario: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(coop.MISSION_PATH))
	scenario["coop_commanders"] = duplicate
	var result: Dictionary = sim.load_scenario_dict(scenario)
	_check(not result.ok and result.error.contains("both seats") and sim.units.size() == previous_units,
		"Direct scenario loads reject a duplicate pair before replacing the existing battle.")

	var profile := CoopCommanders.default_profile()
	profile.seat_1_commander = "hierarch_neral"
	profile.configs.marshal_vale.prestige = 2
	profile.configs.marshal_vale.mastery = [[12, 8], [0, 0], [2, 5]]
	var restored := CoopCommanders.build_lobby_payload(profile)
	_check(restored["1"].commander_id == "hierarch_neral" and restored["2"].commander_id == "marshal_vale" and restored["2"].prestige == 2,
		"An old duplicate profile retains Seat 1 and uses the alternate commander's saved prestige for Seat 2.")
	_check(restored["2"].mastery == [[12, 8], [0, 0], [2, 5]], "The lobby uses the saved split even when a set has points left.")
	var partial := CoopCommanders.normalize_match_commanders({2: {"commander_id": "marshal_vale"}})
	_check(partial["1"].commander_id == "hierarch_neral" and partial["2"].commander_id == "marshal_vale",
		"A partial loadout fills the open seat with a different commander.")

	var saved := {"kind": "coop", "setup": {"coop_commanders": {"1": duplicate["1"], "2": duplicate[2]}}}
	_check(replay.start_playback(saved).ok and CoopCommanders.seat_commander_id(sim, 1) == "marshal_vale" and CoopCommanders.seat_commander_id(sim, 2) == "marshal_vale",
		"Older replays retain their recorded mirrored commanders.")
	var legacy_cooldowns: Dictionary = CoopCommanders.seat_runtime(sim, 1).get("cooldowns", {})
	_check(legacy_cooldowns.get("calldown_harrier_strike") == 60 * sim.TICK_RATE
		and legacy_cooldowns.get("calldown_flagship_starfall") == 120 * sim.TICK_RATE,
		"Older replays retain Vale's original 60- and 120-second opening timers.")
	replay.stop_playback()

func _check_vaelis_gestation(sim, coop, replay) -> void:
	var commanders := {"1": {"commander_id": "matriarch_vaelis"}, "2": {"commander_id": "hierarch_neral"}}
	for difficulty in ["easy", "hard", "brutal", "brutal_plus"]:
		var intensity := 1 if difficulty == "brutal_plus" else 0
		_check(coop.start_match(difficulty, intensity, 502, false, commanders), "Start %s with Vaelis." % difficulty)
		var sr := CoopCommanders.seat_runtime(sim, 1)
		sim.coop_mission.seek_clock(sim, 240.0 - 2.0 * sim.TICK_DT)
		sim.step_ticks(1)
		_check(int(sr.get("hero_tag", 0)) == 0, "Vaelis remains in gestation before 4:00 on %s." % difficulty)
		sim.step_ticks(1)
		_check(sim.units.has(int(sr.get("hero_tag", 0))), "Vaelis emerges at 4:00 on %s." % difficulty)

	var legacy := {"kind": "coop", "setup": {"coop_commanders": commanders}}
	_check(replay.start_playback(legacy).ok, "Load a replay recorded before the Vaelis spawn delay.")
	var sr := CoopCommanders.seat_runtime(sim, 1)
	_check(int(sr.get("hero_respawn_tick", -1)) == 30 * sim.TICK_RATE, "Older replays retain the 0:30 arrival.")
	var old_weapon: Dictionary = sim.unit_definition_for("matriarch_vaelis", 1).weapon
	_check(old_weapon.period == 1.15 and old_weapon.bonus.get("Armored", 0) == 12.0,
		"Older replays retain Vaelis's original weapon settings.")
	replay.stop_playback()

func _check_vaelis_prestige_combat(sim, coop, commander) -> void:
	for prestige in [2, 3]:
		var picks := {"1": {"commander_id": "matriarch_vaelis", "prestige": prestige, "mastery": []}, "2": {"commander_id": "hierarch_neral"}}
		_check(coop.start_match("brutal", 0, 501, false, picks), "Start the Vaelis prestige combat fixture.")
		commander.set_coop_partner(2, false)
		sim.coop_mission.seek_clock(sim, 240.0 - sim.TICK_DT)
		sim.step_ticks(1)
		var hero: Dictionary = sim.units.get(CoopCommanders.seat_runtime(sim, 1).hero_tag, {})
		if hero.is_empty():
			_check(false, "Vaelis appears for prestige %d." % prestige)
			continue
		hero.hold_fire = true
		var center: Vector2 = hero.pos + Vector2(6, 0)
		var target: Dictionary = sim.spawn_unit("rifleman", 3, center)
		var bystander: Dictionary = sim.spawn_unit("rifleman", 3, center + Vector2(0, 2.5))
		for unit in [target, bystander]:
			unit.hp = 1000.0
			unit.max_hp = 1000.0
			unit.hold_fire = true
		sim.step_ticks(1)
		if prestige == 2:
			hero["vaelis_fury_stacks"] = 2
			hero["vaelis_fury_until"] = sim.tick + 5 * sim.TICK_RATE
			_check(sim.issue_command([hero.tag], "vaelis_leaping_strike", target.pos).ok
				and is_equal_approx(target.hp, 750.0) and is_equal_approx(bystander.hp, 950.0)
				and target.vaelis_stun_until == sim.tick + 3 * sim.TICK_RATE and hero.vaelis_fury_stacks == 0,
				"P2 halves Leap damage and spends Fury in separate 50-damage arcs with a three-second stun.")
		else:
			_check(sim.issue_command([hero.tag], "vaelis_kinetic_blast", target.pos).ok and hero.energy == 50.0
				and is_equal_approx(target.hp, 700.0) and is_equal_approx(bystander.hp, 1000.0),
				"P3 Kinetic Blast spends 50 energy and strikes only the clicked target for 300.")
			_check(not sim.issue_command([hero.tag], "vaelis_crushing_grip", bystander.pos).ok,
				"P3 Crushing Grip requires 75 energy.")
			hero.energy = 100.0
			_check(sim.issue_command([hero.tag], "vaelis_crushing_grip", bystander.pos).ok and hero.energy == 25.0
				and bystander.vaelis_stun_until == sim.tick + 5 * sim.TICK_RATE,
				"Crushing Grip spends 75 energy and stuns for five seconds.")
			sim.step_ticks(5 * sim.TICK_RATE)
			_check(is_equal_approx(bystander.hp, 950.0), "Crushing Grip deals 50 damage across its full duration.")
		sim.coop_mission.seek_clock(sim, 600.0)
		var before_wave: float = target.hp
		_check(sim.issue_command([hero.tag], "vaelis_immobilization_wave").ok, "Wave is available at 10:00.")
		_check(hero.vaelis_wave_ready == sim.tick + 180 * sim.TICK_RATE and target.vaelis_stun_until == sim.tick + 10 * sim.TICK_RATE,
			"Wave stuns for ten seconds and has its full 180-second cooldown.")
		sim.step_ticks(10 * sim.TICK_RATE)
		_check(is_equal_approx(target.hp, before_wave - (50.0 if prestige == 2 else 100.0)), "Wave damage applies the P2 penalty only.")
		coop.leave()

func _audit_ai_window(sim, replay, rts_data, seconds: int, mid_sec: int = 48) -> Dictionary:
	var fog_violations: int = 0
	var camera_violations: int = 0
	var prev_len: int = 0
	var digest_mid: String = ""
	var half_view := Vector2(26.0, 16.0)
	var mid_tick: int = mid_sec * int(sim.TICK_RATE)
	for _t in range(seconds * int(sim.TICK_RATE)):
		sim.step_ticks(1)
		while prev_len < replay.recording_actions.size():
			var act: Dictionary = replay.recording_actions[prev_len]
			prev_len += 1
			if str(act.get("phase", "")) == "ai" and str(act.get("kind", "")) == "cmd":
				var pid: int = int(act.get("player", 1))
				var cmd: String = str(act.get("cmd", ""))
				var pos_arr: Array = act.get("pos", [0.0, 0.0])
				var pt := Vector2(float(pos_arr[0]), float(pos_arr[1]))
				var cam_arr: Array = act.get("cam", [0.0, 0.0])
				var cam_pt := Vector2(float(cam_arr[0]), float(cam_arr[1]))
				var cam_box := Rect2(cam_pt - half_view, half_view * 2.0).grow(0.25)
				var ttag: int = int(act.get("target_tag", 0))
				if ttag > 0 and sim.units.has(ttag):
					if not sim.can_see_unit(pid, sim.units[ttag]):
						fog_violations += 1
				var ground_move: bool = cmd in ["move", "attack_move", "patrol"] and ttag == 0
				var target_type: String = str(rts_data.get_ability_def(cmd).get("target", "none"))
				if cmd == "calldown_aegis_overcharge" and pt != Vector2.ZERO:
					target_type = "point"
				var targeted: bool = ttag != 0 or ground_move or cmd.begins_with("build_") or target_type != "none"
				if targeted:
					var check_pt: Vector2 = pt
					if ttag > 0 and sim.units.has(ttag):
						check_pt = sim.units[ttag].pos
					elif ttag > 0 and sim.resources.has(ttag):
						check_pt = sim.resources[ttag].pos
					if not cam_box.has_point(check_pt):
						camera_violations += 1
				else:
					var tags_arr: Array = act.get("tags", [])
					if not tags_arr.is_empty() and sim.units.has(int(tags_arr[0])):
						if not cam_box.has_point(sim.units[int(tags_arr[0])].pos):
							camera_violations += 1
		if int(sim.tick) == mid_tick:
			digest_mid = Wire.digest(sim)
	return {
		"fog_violations": fog_violations,
		"camera_violations": camera_violations,
		"digest_mid": digest_mid,
	}

func _count_trapped_ai_ground_units(sim, seats: Array, frontline_pt: Vector2) -> int:
	var trapped := 0
	for u in sim.units.values():
		var u_owner := int(u.get("owner", 0))
		if not (u_owner in seats) or float(u.get("hp", 0.0)) <= 0.0:
			continue
		if bool(u.get("is_structure", false)) or float(u.get("flight_height", 0.0)) > 0.0 or bool(u.get("nonblocking", false)):
			continue
		var rad := float(u.get("radius", 1.0))
		var cliff_walk := bool(u.get("cliff_walk", false))
		var grid: AStarGrid2D = sim._navigation_grid(rad, cliff_walk)
		if grid == null:
			continue
		var s_cell: Vector2i = sim._find_nearest_walkable_cell(grid, u.pos, u.pos, rad, cliff_walk)
		var e_cell: Vector2i = sim._find_nearest_walkable_cell(grid, frontline_pt, u.pos)
		if grid.is_point_solid(s_cell) or grid.is_point_solid(e_cell) or grid.get_point_path(s_cell, e_cell, false).is_empty():
			trapped += 1
	return trapped
