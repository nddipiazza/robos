extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _vertex_count(node: Node) -> int:
	var count = 0
	if node is MeshInstance3D and node.mesh:
		for surface in range(node.mesh.get_surface_count()):
			count += node.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX].size()
	for child in node.get_children():
		count += _vertex_count(child)
	return count

func _run() -> void:
	await process_frame
	var sim = root.get_node("SimEngine")
	sim.load_scenario_file("frontier-hunters")
	sim.units.clear()
	var world = load("res://scripts/RTSWorld3D.gd").new()
	root.add_child(world)
	var baseline = _vertex_count(world)
	var failures: Array = []
	# No frame is allowed to flush queue_free between these loads. Retaining the
	# previous mesh used to duplicate geometry and preserve obsolete map borders.
	for i in range(3):
		world._rebuild_static_3d_map()
		if _vertex_count(world) != baseline:
			failures.append("Map geometry accumulated on reload %s" % i)
	var rifleman: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(120, 120))
	world.set_focus(Vector2(120, 120), 50)
	var selected: Array[int] = []
	world.sync_3d_entities(selected, 0.016)
	var batch_key: String = world.unit_nodes[rifleman.tag].get_meta("mesh_batch", "")
	var single_draws: int = world._unit_batches.get(batch_key, []).size()
	for i in range(79):
		sim.spawn_unit("rifleman", 1, Vector2(112 + i % 10, 112 + i / 10))
	world.sync_3d_entities(selected, 0.016)
	var army_batches: Array = world._unit_batches.get(batch_key, [])
	var army_draws := army_batches.size()
	if army_draws != single_draws or single_draws <= 0:
		failures.append("Army geometry did not retain a constant batch count")
	for batch in army_batches:
		if batch.multimesh.visible_instance_count != 80:
			failures.append("Missing army instances")
	_test_selection_ring_batch(sim, world, rifleman, failures)
	_test_unit_camera_culling(sim, world, failures)
	_test_weapon_effect_reuse(sim, world, failures)
	_test_swarm_batches(sim, world, failures)
	_test_production_dock(sim, world, failures)
	_test_campaign_pickups(sim, world, failures)
	_test_uprising_grenade(sim, world, failures)
	_test_sunblade_swings(sim, world, failures)
	_test_shade_hero_models(sim, world, failures)
	_test_expansion_vent_cover(sim, world, failures)
	_test_mineral_harvest_sparks(sim, world, failures)
	_test_structure_construction_sparks(sim, world, failures)
	_test_ship_crash_deaths(sim, world, failures)
	_test_hybrid_2x_models(sim, world, failures)
	print(JSON.stringify({"map_vertices": baseline, "same_frame_reloads": 3, "army_units": 80, "body_batches": army_draws, "failures": failures}))
	world.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _test_unit_camera_culling(sim: Node, world: Node3D, failures: Array) -> void:
	var outside: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(195, 120))
	var selected: Array[int] = []
	world.sync_3d_entities(selected, 0.016)
	if world.unit_nodes.has(outside.tag):
		failures.append("Outside-camera unit was created inside the coarse distance check")
	world.set_focus(outside.pos, 50)
	world.sync_3d_entities(selected, 0.016)
	var node: Node3D = world.unit_nodes.get(outside.tag)
	if not node or not node.visible:
		failures.append("Panning onto a culled unit did not show its model")
	world.set_focus(Vector2(120, 120), 50)
	world.sync_3d_entities(selected, 0.016)
	if (node and node.visible) or not sim.units.has(outside.tag):
		failures.append("Panning away must hide the model and preserve the simulation unit")
	sim.units.erase(outside.tag)
	world.sync_3d_entities(selected, 0.016)


func _test_selection_ring_batch(sim: Node, world: Node3D, rifleman: Dictionary, failures: Array) -> void:
	var selected: Array[int] = [rifleman.tag]
	world.sync_3d_entities(selected, 0.016)
	var unit: Node3D = world.unit_nodes[rifleman.tag]
	var ring := unit.get_node("SelectionRing") as MeshInstance3D
	var expected := unit.transform * ring.transform
	var material := ring.material_override
	selected.assign(sim.units.keys())
	world.sync_3d_entities(selected, 0.016)
	var selection_batches: Array = world._unit_batches.keys().filter(func(key): return key.begins_with("selection:"))
	if selection_batches.size() != 1:
		failures.append("The selected riflemen should share one selection ring batch")
		return
	var batch: MultiMeshInstance3D = world._unit_batches[selection_batches[0]][0]
	if batch.multimesh.visible_instance_count != selected.size() or not batch.multimesh.get_instance_transform(0).is_equal_approx(expected) \
			or batch.material_override != material or ring.visible:
		failures.append("Batched rings must match the single-unit ring without drawing it twice")
	selected.assign([rifleman.tag])
	world.sync_3d_entities(selected, 0.016)
	if batch.multimesh.visible_instance_count != 0 or not ring.visible:
		failures.append("Reducing selection to one unit must retire the ring batch")

func _test_weapon_effect_reuse(sim: Node, world: Node3D, failures: Array) -> void:
	var was_paused: bool = sim.paused
	sim.paused = false
	var start := Vector3(120, 5, 120)
	world._spawn_weapon_streak(start, start + Vector3.RIGHT * 5.0, Color.RED, 0.08, 0.12)
	var old_streak: MeshInstance3D = world.active_fx.back().node
	world._update_fx(0.2)
	if not world.active_fx.is_empty() or old_streak.visible:
		failures.append("An expired tracer stayed visible or counted against the effects budget")
	world._spawn_burst(start, Color.BLUE, 0.2, 0.2, 1.5, Vector3.ZERO, true)
	var burst: MeshInstance3D = world.active_fx.back().node
	if burst != old_streak or not burst.visible or burst.material_override.albedo_color != Color.BLUE:
		failures.append("A recycled tracer did not take on the new burst's color and visibility")
	world._on_paused_step()
	sim.paused = was_paused

func _test_expansion_vent_cover(sim: Node, world: Node3D, failures: Array) -> void:
	var path := "res://scenarios/lantern-vault-ravine.jsonld"
	sim.load_scenario_dict(JSON.parse_string(FileAccess.get_file_as_string(path)))
	var rocks: Array = sim.units.values().filter(func(u): return u.has("covered_vent_tag"))
	if rocks.is_empty():
		failures.append("The co-op map has no vent cover to render")
		return
	var rock: Dictionary = rocks[0]
	var selected: Array[int] = []
	world.set_focus(rock.pos, 35.0)
	world.sync_3d_entities(selected, 0.016, 1)
	var cover: Node3D = world.unit_nodes.get(rock.tag)
	var vent: Node3D = world.resource_nodes.get(rock.covered_vent_tag)
	if cover == null or not cover.visible or _vertex_count(cover) <= 0 or vent == null or vent.visible:
		failures.append("The rock must render where the vent is covered")
		return
	sim._apply_mutation_damage(rock, rock.hp)
	world.sync_3d_entities(selected, 0.016, 1)
	if world.unit_nodes.has(rock.tag) or not vent.visible:
		failures.append("Destroying vent cover must reveal the geyser model")

func _test_swarm_batches(sim: Node, world: Node3D, failures: Array) -> void:
	sim.load_scenario_dict({"paused": true, "decor": false, "map": {"width": 320, "height": 180}})
	var near := Vector2(40, 40)
	var far := Vector2(270, 130)
	var first: Dictionary = sim.spawn_unit("skitterling", 1, near)
	var distant: Dictionary = sim.spawn_unit("skitterling", 1, far)
	var selected: Array[int] = []
	world.set_focus(near, 35)
	world.sync_3d_entities(selected, sim.TICK_DT)
	var model: Node3D = world.unit_nodes.get(first.tag)
	var key: String = model.get_meta("mesh_batch", "") if model else ""
	var batches: Array = world._unit_batches.get(key, [])
	if batches.is_empty() or not model.has_meta("blade_rig"):
		failures.append("A Skitterling must share body geometry and keep its claw animation")
		return
	if world.unit_nodes.has(distant.tag):
		failures.append("A distant Skitterling allocated a model before entering the camera margin")
	for i in range(79):
		sim.spawn_unit("skitterling", 1, near + Vector2(i % 10, i / 10) * 2.0)
	world.sync_3d_entities(selected, sim.TICK_DT)
	if world._unit_batches.get(key, []).size() != batches.size():
		failures.append("A swarm added draw batches as it grew")
	for batch in batches:
		if batch.multimesh.visible_instance_count != 80:
			failures.append("A swarm batch is missing visible Skitterlings")
	world.set_focus(far, 35)
	world.sync_3d_entities(selected, sim.TICK_DT)
	for batch in batches:
		if batch.multimesh.visible_instance_count != 1:
			failures.append("A swarm batch retained instances outside the camera margin")
	if not world.unit_nodes.has(distant.tag) or model.visible:
		failures.append("Moving the camera did not reveal the distant Skitterling and hide the swarm")

func _test_shade_hero_models(sim: Node, world: Node3D, failures: Array) -> void:
	sim.load_scenario_dict({"paused": true, "map": {"width": 72, "height": 64}})
	var site := Vector2(32, 32)
	var agent: Dictionary = sim.spawn_unit("shade_agent", 1, site)
	var voss: Dictionary = sim.spawn_unit("shade_agent", 1, site + Vector2(3, 0))
	var rook: Dictionary = sim.spawn_unit("shade_agent", 1, site + Vector2(0, 3))
	voss["hero_profile"] = "shade_voss"
	rook["hero_profile"] = "shade_rook"
	var selected: Array[int] = []
	world.set_focus(site, 50)
	sim._refresh_vision()
	world.sync_3d_entities(selected, 0.016)
	var shapes: Array = []
	for unit in [agent, voss, rook]:
		var node: Node3D = world.unit_nodes.get(unit.tag)
		if node == null or node.get_meta("model_type", "") != unit.get("hero_profile", "shade_agent"):
			failures.append("Incorrect Shade Agent model for %s" % unit.get("hero_profile", "standard agent"))
			return
		shapes.append(_vertex_count(node))
	if not (shapes[0] > 0 and shapes[0] < shapes[1] and shapes[1] < shapes[2]):
		failures.append("Shade Agent hero geometry is missing or shared: %s" % str(shapes))

func _test_production_dock(sim: Node, world: Node3D, failures: Array) -> void:
	sim.load_scenario_dict({"paused": true, "map": {"width": 72, "height": 64},
		"players": {"1": {"crystal": 200, "aether": 200}}})
	var site := Vector2(32, 32)
	var hall: Dictionary = sim.spawn_unit("muster_hall", 1, site)
	sim._refresh_vision()
	if not sim.issue_command([hall.tag], "attach_research_module").ok:
		failures.append("Could not build a Research Module for the dock check")
		return
	var module: Dictionary = sim.production_attachment(hall, false)
	var selected: Array[int] = []
	world.set_focus(site, 50)
	world.sync_3d_entities(selected, 0.016)
	var dock: Node3D = world.unit_nodes[module.tag].get_node_or_null("ProductionDock")
	if dock == null or not dock.visible:
		failures.append("An attached Research Module has no visible dock")
		return
	sim.step_ticks(ceili(module.build_total_time / sim.TICK_DT) + 1)
	sim.issue_command([hall.tag], "lift")
	world.sync_3d_entities(selected, 0.016)
	if dock.visible:
		failures.append("The dock remains visible after liftoff starts")
	sim.step_ticks(128)
	sim.issue_command([hall.tag], "land", site)
	sim.step_ticks(256)
	world.sync_3d_entities(selected, 0.016)
	if not dock.visible:
		failures.append("The dock remains hidden after the Hall reconnects")

func _test_campaign_pickups(sim: Node, world: Node3D, failures: Array) -> void:
	var campaign = sim.Campaign
	sim.start_campaign(campaign.DEFENSE)
	sim.paused = true
	var mineral: Vector2 = campaign.DEFENSE_CACHE_SITES[0].point
	var aether: Vector2 = campaign.DEFENSE_CACHE_SITES[1].point
	var artifact: Vector2 = campaign.RELICS[0]
	world.sync_campaign_pickups(sim.campaign.snapshot(sim, 1).markers)
	if not world._campaign_pickups.is_empty():
		failures.append("Unscouted pickups were rendered through fog")
	for point in [mineral, aether, artifact]:
		sim.vision.add_sweep(1, point, 5.0, sim.tick + 24)
	sim.step_ticks(8)
	world.sync_campaign_pickups(sim.campaign.snapshot(sim, 1).markers)
	var keys := [Vector3(mineral.x, 0, mineral.y), Vector3(aether.x, 1, aether.y), Vector3(artifact.x, 2, artifact.y)]
	for key in keys:
		var model: Node3D = world._campaign_pickups.get(key)
		if model == null or _vertex_count(model) == 0:
			failures.append("Missing 3D pickup mesh at %s" % key)
		elif not is_equal_approx(model.position.y, sim.get_elevation_at(Vector2(key.x, key.z))):
			failures.append("Pickup mesh is not grounded at %s" % key)
	var collector: Dictionary = sim.spawn_unit("rifleman", 1, mineral)
	sim.spawn_unit("rifleman", 1, artifact)
	sim.step_ticks(8)
	world.sync_campaign_pickups(sim.campaign.snapshot(sim, 1).markers)
	if world._campaign_pickups.has(keys[0]) or world._campaign_pickups.has(keys[2]):
		failures.append("A collected pickup still has a ground model")
	sim._remove_destroyed_unit(collector)
	sim.step_ticks(8)
	world.sync_campaign_pickups(sim.campaign.snapshot(sim, 1).markers)
	if world._campaign_pickups.has(keys[1]):
		failures.append("A pickup model remained after vision was lost")

func _test_uprising_grenade(sim: Node, world: Node3D, failures: Array) -> void:
	sim.start_campaign(sim.Campaign.ASSAULT)
	sim.paused = true
	var mission = sim.campaign
	world.sync_campaign_pickups(mission.snapshot(sim, 1).markers)
	if world._campaign_beacons.is_empty():
		failures.append("Mission 1 checkpoint ground beacon renders in 3D through fog of war")
	mission.stage = mission.CHECKPOINTS.size() - 1
	mission._start_uprising(sim)
	var selected: Array[int] = []
	var close_view := Vector2(92, 26)
	world.set_focus(close_view, 34)
	var flight: Dictionary = {}
	for _tick in range(3 * sim.TICK_RATE):
		sim.step_ticks(1)
		if not sim.firebombs.is_empty():
			flight = sim.firebombs[0]
			break
	world.sync_3d_entities(selected, 0.016, 0)
	var grenade: Node3D = world._firebomb_nodes[0] if not world._firebomb_nodes.is_empty() else null
	if flight.is_empty() or grenade == null or not grenade.visible:
		failures.append("The citizen Firebomb projectile is visible after launching")
		return
	var start: Vector3 = flight.origin
	if not grenade.position.is_equal_approx(start):
		failures.append("The Firebomb begins at the civilian's hand")
	var half: int = maxi(1, (int(flight.impact) - int(flight.launched_at)) >> 1)
	sim.step_ticks(half)
	world.sync_3d_entities(selected, 0.016, 0)
	var midpoint := grenade.position
	var target: Vector2 = flight.aim_pos
	var target_unit: Dictionary = sim.units.get(flight.target, {})
	if not target_unit.is_empty() and target_unit.hp > 0.0 and target_unit.pos.distance_to(target) <= 2.2 + float(target_unit.radius):
		target = target_unit.pos
	var frac := float(sim.tick - int(flight.launched_at)) / float(int(flight.impact) - int(flight.launched_at))
	if Vector2(midpoint.x, midpoint.z).distance_to(Vector2(start.x, start.z).lerp(target, frac)) > 0.05:
		failures.append("The Firebomb advances during a stepped capture")
	if midpoint.y <= lerpf(start.y, sim.get_elevation_at(target) + 0.25, frac):
		failures.append("The Firebomb follows an arc above the line to its landing point")
	world.set_focus(Vector2(15, 132), 34)
	world.sync_3d_entities(selected, 0.2, 0)
	if grenade.visible:
		failures.append("The Firebomb is culled off camera")
	world.set_focus(close_view, 34)
	world.sync_3d_entities(selected, 0.2, 0)
	if not grenade.visible or not grenade.position.is_equal_approx(midpoint):
		failures.append("Reframing restores the Firebomb at its actual in-flight position")
	var remaining_ticks: int = int(flight.impact) - sim.tick
	sim.step_ticks(remaining_ticks)
	world.sync_3d_entities(selected, 0.016, 0)
	if sim.firebombs.any(func(f): return int(f.launched_at) == int(flight.launched_at) and is_same(f.source, flight.source)):
		failures.append("The completed throw is removed at impact")
	sim.start_campaign(sim.Campaign.ASSAULT)
	if not world._firebomb_nodes.is_empty() or grenade.is_inside_tree():
		failures.append("Restart clears in-flight Firebomb nodes")

func _test_sunblade_swings(sim: Node, world: Node3D, failures: Array) -> void:
	sim.load_scenario_dict({"paused": true, "decor": false, "map": {"width": 72, "height": 64}})
	var blade: Dictionary = sim.spawn_unit("sunblade", 1, Vector2(30, 30))
	var target: Dictionary = sim.spawn_unit("howitzer_emplaced", 2, Vector2(33, 30))
	sim.issue_command([target.tag], "hold_fire")
	world.set_focus(blade.pos, 50)
	var selected: Array[int] = []
	world.sync_3d_entities(selected, sim.TICK_DT)
	var node: Node3D = world.unit_nodes[blade.tag]
	var rig: Dictionary = node.get_meta("sunblade_rig", {})
	if rig.is_empty():
		failures.append("Sunblade model has no articulated sword rig")
		return
	var key: String = node.get_meta("mesh_batch", "")
	var parts: Array = world._unit_mesh_cache.get(key, {}).get("parts", [])
	var initial_batches: int = world._unit_batches.get(key, []).size()
	if initial_batches == 0 or not parts.any(func(part): return part.group == 4):
		failures.append("Sunblade body and sword pivots must share mesh batches")
	for i in 12:
		var extra: Dictionary = sim.spawn_unit("sunblade", 1, Vector2(20 + i % 4 * 2.5, 42 + i / 4 * 2.5))
		extra.hold_fire = true
	world.sync_3d_entities(selected, sim.TICK_DT)
	var batches: Array = world._unit_batches.get(key, [])
	if batches.size() != initial_batches or not batches.all(func(batch): return batch.multimesh.visible_instance_count == 13):
		failures.append("More Sunblades should add instances to the same articulated batches")
	var rest_tip: Vector3 = rig.arms[1].tip.global_position
	var hit_hands: Array[int] = []
	var last_hit: float = rig.strike_at
	var trail_visible := false
	var tip_travel := 0.0
	sim.issue_command([blade.tag], "attack_target", target.pos, target.tag)
	for _tick in range(120):
		sim.step_ticks(1)
		world.sync_3d_entities(selected, sim.TICK_DT)
		if rig.strike_at > last_hit:
			last_hit = rig.strike_at
			hit_hands.append(rig.last_hand)
		tip_travel = maxf(tip_travel, rest_tip.distance_to(rig.arms[1].tip.global_position))
		var trail: MeshInstance3D = rig.get("trail")
		trail_visible = trail_visible or (trail != null and trail.visible and trail.mesh.get_surface_count() == 1)
		if hit_hands.size() >= 2:
			break
	if hit_hands != [1, 0] or tip_travel < 1.0 or not trail_visible:
		failures.append("Live Sunblade hits did not alternate hands, swing through an arc, and leave a trail")
	sim.issue_command([blade.tag], "hold_fire")
	for _tick in range(20):
		world.sync_3d_entities(selected, sim.TICK_DT)
	if not rig.samples.is_empty() or (rig.has("trail") and rig.trail.visible):
		failures.append("Sunblade trail did not fade after the swing")

func _test_mineral_harvest_sparks(sim: Node, world: Node3D, failures: Array) -> void:
	sim.load_scenario_dict({"paused": false, "decor": false, "map": {"width": 96, "height": 96}})
	var _hub: Dictionary = sim.spawn_unit("colony_hub", 1, Vector2(36, 48))
	var patch: Dictionary = sim.spawn_resource("crystal_field", Vector2(54, 48), 1500)
	var worker: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(40, 48))
	var selected: Array[int] = []
	world.set_focus(patch.pos, 30.0)
	sim.step_ticks(1)
	sim.issue_command([worker.tag], "harvest", patch.pos, patch.tag)
	world.sync_3d_entities(selected, sim.TICK_DT, 1)
	if world.visible_mineral_spark_count() != 0:
		failures.append("Approaching worker emitted mineral sparks before reaching the crystal patch")
		return
	var saw_sparks := false
	for _t in range(260):
		sim.step_ticks(1)
		world.anim_time += sim.TICK_DT
		world.sync_3d_entities(selected, sim.TICK_DT, 1)
		if float(worker.get("harvest_timer", 0.0)) > 0.0 and int(worker.get("cargo_amount", 0)) == 0:
			if world.visible_mineral_spark_count() >= 3:
				saw_sparks = true
				break
	if not saw_sparks:
		failures.append("Actively mining worker did not emit batched 3D mineral sparks")
		return
	sim.issue_command([worker.tag], "stop")
	for _t2 in range(45):
		sim.step_ticks(1)
		world.anim_time += 0.02
		world.sync_3d_entities(selected, 0.02, 1)
	if world.visible_mineral_spark_count() != 0:
		failures.append("Mineral sparks did not fade out after worker stopped harvesting")

func _test_structure_construction_sparks(sim: Node, world: Node3D, failures: Array) -> void:
	sim.load_scenario_dict({"paused": false, "decor": false, "map": {"width": 96, "height": 96}, "players": {"1": {"crystal": 800, "aether": 200}}})
	var worker: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(30, 48))
	var site_pos := Vector2(52, 48)
	var selected: Array[int] = []
	world.set_focus(Vector2(44, 48), 32.0)
	sim.step_ticks(1)
	sim.issue_command([worker.tag], "build_silo", site_pos)
	world.sync_3d_entities(selected, sim.TICK_DT, 1)
	if world.visible_mineral_spark_count() != 0:
		failures.append("Approaching builder emitted construction sparks before placing the structure foundation")
		return
	var saw_build_sparks := false
	for _t in range(360):
		sim.step_ticks(1)
		world.anim_time += sim.TICK_DT
		world.sync_3d_entities(selected, sim.TICK_DT, 1)
		var building_now: bool = sim.units.values().any(func(u): return u.unit_type == "silo" and float(u.build_progress) > 0.0 and float(u.build_progress) < 1.0)
		if building_now and not worker.has("construction_hop") and world.visible_mineral_spark_count() >= 3:
			saw_build_sparks = true
			break
	if not saw_build_sparks:
		failures.append("Pioneer actively building a structure did not emit batched 3D welding sparks")
		return
	sim.issue_command([worker.tag], "cancel_construction")
	for _t2 in range(45):
		sim.step_ticks(1)
		world.anim_time += 0.02
		world.sync_3d_entities(selected, 0.02, 1)
	if world.visible_mineral_spark_count() != 0:
		failures.append("Construction sparks did not fade out after builder stopped constructing")

func _test_ship_crash_deaths(sim: Node, world: Node3D, failures: Array) -> void:
	sim.load_scenario_dict({"paused": false, "decor": false, "map": {"width": 120, "height": 120}})
	var flagship: Dictionary = sim.spawn_unit("flagship_starfall", 1, Vector2(54, 60))
	var kestrel: Dictionary = sim.spawn_unit("kestrel_interceptor", 1, Vector2(64, 60))
	var attacker: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(58, 66))
	attacker.hold_fire = true
	var selected: Array[int] = []
	world.set_focus(Vector2(60, 60), 40.0)
	sim.step_ticks(1)
	world.sync_3d_entities(selected, sim.TICK_DT, 1)
	var start_altitude := float(flagship.flight_height)
	sim._apply_damage_to_target(attacker, flagship, 9999.0, {}, 1.0, true)
	sim._apply_damage_to_target(attacker, kestrel, 9999.0, {}, 1.0, true)
	var crashes: Array = world.active_fx.filter(func(fx): return str(fx.get("kind", "")) == "ship_crash")
	if crashes.size() != 2:
		failures.append("Destroyed ships (live capital + batched fighter) must spawn ship_crash wreck sequences")
		return
	var cap_crash: Dictionary = crashes[0]
	var cap_node := cap_crash["node"] as Node3D
	var cap_pivot := cap_crash["pivot"] as Node3D
	# Advance into mid-dive and verify the hull plummets & pitches nose-down
	for _i in range(18):
		world.sync_3d_entities(selected, 0.03, 1)
	if cap_node.position.y >= start_altitude - 0.5 or absf(cap_pivot.rotation.z) < 0.15:
		failures.append("Dying ship did not nosedive downward out of flight posture")
		return
	# Advance past ground impact into crashed wreckage stage and verify ground resting altitude + scorch crater
	for _j in range(30):
		world.sync_3d_entities(selected, 0.04, 1)
	var ground_y: float = sim.get_elevation_at(Vector2(cap_node.position.x, cap_node.position.z))
	var has_scorch: bool = world.active_fx.any(func(fx): return str(fx.get("kind", "")) == "scorch")
	if not bool(cap_crash.get("crashed", false)) or cap_node.position.y > ground_y + 0.5 or not has_scorch:
		failures.append("Crashed ship did not slam onto ground elevation and leave a scorch crater")
		return
	# Advance past smolder cleanup and verify zero lingering ship_crash FX
	for _k in range(95):
		world.sync_3d_entities(selected, 0.05, 1)
	if world.active_fx.any(func(fx): return str(fx.get("kind", "")) == "ship_crash"):
		failures.append("Smoldering ship wreck did not clean up after finishing")

func _test_hybrid_2x_models(sim: Node, world: Node3D, failures: Array) -> void:
	sim.load_scenario_dict({"paused": false, "decor": false, "map": {"width": 120, "height": 120}})
	var types := ["rift_behemoth", "rift_reaver", "rift_dominator", "rift_destroyer", "rift_nemesis"]
	var spawned: Dictionary = {}
	for i in range(types.size()):
		var ut: String = types[i]
		spawned[ut] = sim.spawn_unit(ut, 1, Vector2(36.0 + float(i) * 11.0, 60.0))
	var rifle: Dictionary = sim.spawn_unit("rifleman", 1, Vector2(30.0, 60.0))
	var selected: Array[int] = []
	world.set_focus(Vector2(58.0, 60.0), 48.0)
	sim.step_ticks(1)
	world.anim_time += 0.25
	world.sync_3d_entities(selected, 0.03, 1)

	for ut in types:
		var u: Dictionary = spawned[ut]
		var node: Node3D = world.unit_nodes.get(u.tag)
		if node == null or not node.has_meta("batch_rig_pivots"):
			failures.append("Hybrid %s did not keep live pivots for its batched rig" % ut)
			return
		var key: String = node.get_meta("mesh_batch")
		var batches: Array = world._unit_batches[key]
		if batches.is_empty() or not batches.all(func(batch): return batch.multimesh.visible_instance_count == 1):
			failures.append("Hybrid %s did not submit all animated parts" % ut)
			return
		var vertices := _vertex_count(node)
		for part in world._unit_mesh_cache[key].parts:
			for surface in part.mesh.get_surface_count():
				vertices += part.mesh.surface_get_array_len(surface)
		if vertices < 250:
			failures.append("Hybrid %s lost geometry from its live 3D rig" % ut)
			return
		var b: AABB = world._unit_pick_bounds.get(ut, AABB())
		if float(u.radius) < 2.8 or b.size.length() < 5.5:
			failures.append("Hybrid %s was not scaled to 2x boss dimensions (r=%.2f, span=%.2f)" % [ut, float(u.radius), b.size.length()])
			return
	if float(spawned["rift_behemoth"].radius) < float(rifle.radius) * 4.0:
		failures.append("Rift Behemoth radius is not towering 2x colossus scale over infantry")
	var beh_node: Node3D = world.unit_nodes[spawned["rift_behemoth"].tag]
	var rea_node: Node3D = world.unit_nodes[spawned["rift_reaver"].tag]
	if not beh_node.has_meta("blade_rig") or not rea_node.has_meta("blade_rig"):
		failures.append("Melee Hybrids (Rift Behemoth & Rift Reaver) must bind articulated scythe blade_rig sweeps")
	var dom_node: Node3D = world.unit_nodes[spawned["rift_dominator"].tag]
	if dom_node.find_child("Tentacle_3", true, false) == null:
		failures.append("Rift Dominator is missing articulated psionic energy tentacles")
