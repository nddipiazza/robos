extends SceneTree

var sim: Node
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.rts_mode = "backend"
	sim._load_skirmish({"watch_ai": true, "online": true, "seed": 3, "player_faction": "aliens", "ai_faction": "humans",
		"unlimited_resources": false, "map": {"width": 256, "height": 128, "starts": [{"x": 50, "y": 45}, {"x": 205, "y": 45}]}})
	root.get_node("RTSCommanderAI").configure_from_scenario([])
	for unit in sim.units.values():
		if unit.is_worker:
			sim.issue_command([unit.tag], "stop")
	var bank: Dictionary = sim.players[1]
	bank.crystal = 1100
	bank.aether = 1000
	var hall := _find("heartstone")
	var mote := _find("mote")
	var base: Vector2 = hall.pos
	var pylon: Dictionary = sim.spawn_unit("resonator", 1, base + Vector2(0, 12))
	var forge_site := base + Vector2(-8, 13)
	var relay_site := Vector2.INF
	for offset in [Vector2(8, 13), Vector2(7, 19), Vector2(12, 13), Vector2(6, 22)]:
		var candidate: Vector2 = base + offset
		if sim.can_place_structure("aegis_relay", candidate):
			relay_site = candidate
			break
	if not relay_site.is_finite():
		_check(false, "Forge fixture has a clear Relay site")
		_finish()
		return
	sim._refresh_vision()
	_check(not sim.issue_command([mote.tag], "build_aegis_relay", relay_site).ok, "Relay requires a completed Forge")
	_check(sim.issue_command([mote.tag], "build_prism_forge", forge_site).ok, "Mote can start powered Forge construction")
	sim.step_ticks(ceili((sim.construction_time("prism_forge", 1) + 8.0) * sim.TICK_RATE))
	var forge := _find("prism_forge")
	if forge.is_empty() or forge.build_progress < 1.0:
		_check(false, "Forge completes at the build site")
		_finish()
		return
	_check(bank.crystal == 950, "Forge costs 150 crystal")
	_check(sim.issue_command([mote.tag], "build_aegis_relay", relay_site).ok, "Completed Forge unlocks Relay")
	_check(sim.issue_command([forge.tag], "research_concord_shields").ok
		and sim.issue_command([forge.tag], "research_concord_ground_armor").ok
		and sim.issue_command([forge.tag], "research_concord_ground_weapons").ok, "Forge queues all three paid research tracks")
	for i in range(3):
		sim.step_ticks(ceili(121.429 * sim.TICK_RATE))
	var relay := _find("aegis_relay")
	if relay.is_empty() or relay.build_progress < 1.0:
		_check(false, "Relay completes at the build site")
		_finish()
		return
	_check(bank.crystal == 450 and bank.aether == 650, "Relay and each level one research cost the ladder amounts")
	_check(not sim.issue_command([forge.tag], "research_concord_shields").ok, "Level two requires a Twilight Array")
	sim.spawn_unit("twilight_array", 1, base + Vector2(0, 22))
	_check(sim.issue_command([forge.tag], "research_concord_shields").ok and bank.aether == 450, "Twilight unlocks level two at 200 aether")
	var sunblade: Dictionary = sim.spawn_unit("sunblade", 1, base + Vector2(-5, 3))
	var air: Dictionary = sim.spawn_unit("kestrel_interceptor", 2, relay.pos + Vector2(11, 0))
	sim.step_ticks(24)
	_check(air.hp < air.max_hp and relay.armed_structure and not relay.has("support"), "The ladder Relay attacks air and leaves shield restoration to the Capacitor")
	var healthy: float = sunblade.hp
	sunblade.shields = 2.0
	sim._apply_damage_to_target(air, sunblade, 10.0, {}, 1.0)
	_check(sunblade.shields == 0.0 and sunblade.hp == healthy - 5.0, "Shield armor applies before overflow and ground armor reduces HP damage")
	_check(sim.unit_upgrade_level(relay, "shields") == 1 and sim.unit_upgrade_level(relay, "armor") == 0
		and sim.unit_upgrade_level(sunblade, "weapons") == 1, "Shield upgrades cover structures and ground upgrades cover infantry")
	sim._remove_destroyed_unit(pylon)
	var last_hp: float = air.hp
	var progress: float = forge.production_queue[0].progress
	sim.step_ticks(sim.TICK_RATE)
	_check(air.hp == last_hp and forge.production_queue[0].progress == progress, "Losing power disables Relay attacks and Forge research")
	sim.spawn_unit("resonator", 1, base + Vector2(0, 12))
	sim.step_ticks(ceili(144.643 * sim.TICK_RATE))
	_check(bank.upgrades.get("concord_shields", 0) == 2, "Power restores queued research and completes level two")
	_check(sim.issue_command([forge.tag], "research_concord_shields").ok and bank.aether == 200, "Level three costs 250 aether")
	sim.step_ticks(ceili(167.857 * sim.TICK_RATE))
	_check(sim.unit_upgrade_level(relay, "shields") == 3 and not sim.issue_command([forge.tag], "research_concord_shields").ok,
		"Shield armor stops at three completed levels")
	await _test_coop_placement()
	_finish()

func _test_coop_placement() -> void:
	var coop := root.get_node("RTSCoop")
	var battle = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	var commanders := {"1": {"commander_id": "hierarch_neral"}, "2": {"commander_id": "marshal_vale"}}
	if not coop.start_match("medium", 0, 501, false, commanders):
		_check(false, "Start Lantern Vault as Neral")
		battle.queue_free()
		await process_frame
		return
	sim.paused = true
	sim.players[1].crystal = 300
	var hall := _find("heartstone")
	var unpowered_site := Vector2.INF
	for i in range(16):
		var point: Vector2 = hall.pos + Vector2.from_angle(TAU * i / 16.0) * 12.0
		if sim.can_place_structure("prism_forge", point):
			unpowered_site = point
			break
	if unpowered_site.is_finite():
		_test_coop_build_clicks(battle, unpowered_site)
	else:
		_check(false, "Lantern Vault has a clear Forge site near Neral's base")
	coop.leave()
	battle.queue_free()
	await process_frame

func _test_coop_build_clicks(battle: Node, unpowered_site: Vector2) -> void:
	var mote := _find("mote")
	var hall := _find("heartstone")
	var source_pos: Vector2 = unpowered_site + (unpowered_site - hall.pos).normalized() * 24.0
	sim.spawn_unit("resonator", 1, source_pos)
	var powered_site: Vector2 = source_pos - (unpowered_site - hall.pos).normalized() * 10.0
	sim._refresh_vision()
	battle.selected_tags.assign([mote.tag])
	battle._trigger_card_button(_button(battle, "worker_basic"))
	var forge_button := _button(battle, "build_prism_forge")
	_check(not forge_button.is_empty() and forge_button.blocked.is_empty(), "Neral's build card offers the Prism Forge")
	if forge_button.is_empty() or not forge_button.blocked.is_empty():
		return
	battle._trigger_card_button(forge_button)
	_check(not battle.placement_for("prism_forge", unpowered_site).ok and battle.placement_for("prism_forge", powered_site).ok,
		"The two clear sites lie outside and inside the power field")
	battle._execute_pending_ability_at(unpowered_site, false)
	_check(battle.pending_ability == "build_prism_forge" and battle._power_overlay().get("visible", false)
		and sim.players[1].crystal == 300, "An unpowered click keeps the Forge preview and does not charge crystal")
	if battle.pending_ability.is_empty():
		battle._trigger_card_button(forge_button)
	battle._execute_pending_ability_at(powered_site, false)
	_check(battle.pending_ability.is_empty() and mote.orders.any(func(order): return order.get("structure_type") == "prism_forge")
		and sim.players[1].crystal == 150, "Neral's Mote accepts and pays for a Forge inside the displayed field")
	sim.step_ticks(ceili((sim.construction_time("prism_forge", 1) + 10.0) * sim.TICK_RATE))
	var forge := _find("prism_forge")
	_check(not forge.is_empty() and forge.build_progress == 1.0 and forge.pos == powered_site,
		"Neral completes the Forge at the selected powered site")

func _button(battle: Node, ability: String) -> Dictionary:
	for button in battle.get_card_buttons():
		if button.ability_id == ability:
			return button
	return {}

func _find(kind: String) -> Dictionary:
	for unit in sim.units.values():
		if unit.owner == 1 and unit.unit_type == kind:
			return unit
	return {}

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)

func _finish() -> void:
	print("Concord Forge checks: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)
