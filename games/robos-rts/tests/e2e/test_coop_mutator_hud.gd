extends SceneTree

const Mutators = preload("res://scripts/engine/RTSCoopMutators.gd")
const Commanders = preload("res://scripts/engine/RTSCoopCommanders.gd")

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Mutator HUD test requires a rendered window.")
		quit(1)
		return
	await process_frame
	var sim := root.get_node("SimEngine")
	var coop := root.get_node("RTSCoop")
	sim.startup_complete = true
	var battle: Node = load("res://scenes/RTSMain.tscn").instantiate()
	root.add_child(battle)
	var hud: Node = battle.hud
	var commanders := {"1": {"commander_id": "marshal_vale", "prestige": 3}, "2": {"commander_id": "hierarch_neral"}}
	_check(coop.start_match("brutal_plus", 1, 501, false, commanders), "Launch a real Brutal+1 match with Vale P3")
	if not sim.is_coop():
		printerr(coop.status)
		quit(1)
		return
	sim.paused = true
	var cards := _check_stack(sim, battle, 2, 3, false)
	if not cards.is_empty():
		var text_point: Vector2 = cards[0].rect.position + Vector2(38.0, 48.0)
		_check_click_does_not_ping(battle, text_point)
	battle.hover_override = battle.FACTION_CARD.get_center()
	var expected: Dictionary = Commanders.get_commander_def("marshal_vale").prestiges[3]
	_check(hud.hovered_commander_prestige() == expected, "Hovering Marshal Vale's card shows Rebel Raider's advantage and trade-off")
	await process_frame
	await RenderingServer.frame_post_draw
	battle.hover_override = Vector2(360, 220)
	_check(hud.hovered_commander_prestige().is_empty(), "Moving off the commander card dismisses the prestige tooltip")
	battle.hover_override = null
	sim.coop_mission.seek_clock(sim, 15.0 - sim.TICK_DT)
	_check_stack(sim, battle, 2, 3, false)
	sim.coop_mission.seek_clock(sim, 15.2)
	var collapsing: Array = hud.coop_mutator_badges()
	if not cards.is_empty() and not collapsing.is_empty():
		var width: float = collapsing[0].rect.size.x
		_check(width > 48.0 and width < cards[0].rect.size.x and collapsing[0].description_alpha == 0.0,
			"At 15 seconds, the description fades and the card shrinks into its icon")
	sim.coop_mission.seek_clock(sim, 15.5)
	var badges := _check_stack(sim, battle, 2, 3, true)
	var snapshot: Dictionary = bytes_to_var(coop._pack_state().decompress_dynamic(32 * 1024 * 1024, FileAccess.COMPRESSION_DEFLATE))
	_check(snapshot.match.mutators == sim.match_state.mutators, "Both co-op seats receive the same rolled mutations")
	if not badges.is_empty():
		var center: Vector2 = badges[0].rect.get_center()
		_check_click_does_not_ping(battle, center)
		battle.hover_override = center
		await process_frame
		await RenderingServer.frame_post_draw
		var output := OS.get_environment("RTS_MUTATOR_HUD_SCREENSHOT")
		if not output.is_empty():
			root.get_texture().get_image().save_png(output)
		battle.hover_override = null

	var four_seed := -1
	for seed in range(64):
		if Mutators.roll(6, seed).mutators.size() == 4:
			four_seed = seed
			break
	_check(four_seed >= 0 and coop.start_match("brutal_plus", 6, four_seed), "Launch Brutal+6 with four rolled mutations")
	sim.paused = true
	_check_stack(sim, battle, 4, 4, false)
	await process_frame
	await RenderingServer.frame_post_draw
	var cards_output := OS.get_environment("RTS_MUTATOR_CARDS_SCREENSHOT")
	if not cards_output.is_empty():
		root.get_texture().get_image().save_png(cards_output)
	sim.coop_mission.seek_clock(sim, 15.5)
	_check_stack(sim, battle, 4, 4, true)
	commanders["1"]["prestige"] = 0
	_check(coop.start_match("brutal", 0, 501, false, commanders), "Start a regular Brutal match with base Vale")
	_check(hud.coop_mutator_badges().is_empty(), "Regular Brutal clears the previous stack")
	battle.hover_override = battle.FACTION_CARD.get_center()
	_check(hud.hovered_commander_prestige().is_empty(), "The base commander has no prestige tooltip")
	_check_vale_calldown_shortcuts(sim, battle)
	await _check_minimap_warnings(sim, battle)
	coop.leave()
	battle.queue_free()
	await process_frame
	print("Co-op mutator HUD: ", "passed" if failures.is_empty() else failures)
	quit(int(not failures.is_empty()))

func _check_vale_calldown_shortcuts(sim: Node, battle: Node) -> void:
	sim.paused = true
	sim.coop_mission.seek_clock(sim, 361.0)
	var buttons: Array = battle.coop_topbar_buttons()
	var shortcuts := [
		{"id": "calldown_harrier_strike", "keycode": KEY_X, "label": "Ctrl+X"},
		{"id": "calldown_flagship_starfall", "keycode": KEY_Z, "label": "Ctrl+Z"},
	]
	for shortcut in shortcuts:
		_check(buttons.any(func(button): return button.id == shortcut.id and button.hotkey == shortcut.label),
			"The top bar shows " + str(shortcut.label) + " for " + str(shortcut.id))
		var event := InputEventKey.new()
		event.keycode = shortcut.keycode
		event.pressed = true
		battle.pending_ability = ""
		battle._unhandled_input(event)
		_check(battle.pending_ability.is_empty(), "The unmodified key does not target a calldown")
		event.ctrl_pressed = true
		battle._unhandled_input(event)
		_check(battle.pending_ability == shortcut.id, str(shortcut.label) + " targets " + str(shortcut.id))
		battle._unhandled_input(event)
		_check(battle.pending_ability.is_empty(), "Pressing the shortcut again cancels targeting")

func _check_minimap_warnings(sim: Node, battle: Node) -> void:
	battle.alerts.clear()
	battle._spawn_coop_wave_pings("Incoming assault · Northwest Causeway")
	var incoming: Array = battle.alerts.filter(func(alert): return alert.get("kind") == "wave_warn")
	_check(incoming.size() == 1, "Incoming assault creates one minimap warning")
	if not incoming.is_empty():
		await _hover_minimap_point(battle, incoming[0].pos)
		_check(battle.hud._minimap_warning == {"title": "Incoming attack wave", "detail": "Northwest Causeway"},
			"Hovering the early warning identifies the incoming wave's route")
	battle.alerts.clear()
	var raider: Dictionary = sim.spawn_unit("rifleman", 3, Vector2(310, 115))
	raider["coop_wave_id"] = 100
	await _hover_minimap_point(battle, raider.pos)
	_check(battle.hud._minimap_warning.get("title") == "Enemy attack wave", "The red diamond identifies an active wave")
	raider.pos += Vector2(0, 60)
	await process_frame
	await RenderingServer.frame_post_draw
	_check(battle.hud._minimap_warning.is_empty(), "The old pin position stops showing the wave tooltip")
	await _hover_minimap_point(battle, raider.pos)
	_check(battle.hud._minimap_warning.get("title") == "Enemy attack wave", "The tooltip follows the moving wave pin")
	sim.units.erase(raider.tag)
	await process_frame
	await RenderingServer.frame_post_draw
	_check(battle.hud._minimap_warning.is_empty(), "Defeating the final wave member clears the tooltip")

	var rock: Dictionary = sim.units.values().filter(func(unit): return unit.id == "nw_lane_rock").front()
	battle._on_rock_attacked(rock.tag, 3, rock.pos)
	await _hover_minimap_point(battle, rock.pos)
	_check(battle.hud._minimap_warning.get("title") == "Rocks under attack"
		and "Northwest Causeway" in battle.hud._minimap_warning.get("detail", ""), "The rock warning identifies the threatened rocks")
	battle.alerts.clear()

	var temple: Dictionary = sim.units[sim.match_state.temple_tag]
	sim.coop_mission._spawn_vault_borer(sim, "SW", 1, temple)
	sim.step_ticks(1)
	await _hover_minimap_point(battle, temple.pos)
	_check(battle.hud._minimap_warning.get("title") == "Vault Borer blast"
		and "Hits the Lantern Temple in" in battle.hud._minimap_warning.get("detail", ""), "The blast tooltip gives the temple impact countdown")
	battle.hover_override = Vector2(400, 500)
	await process_frame
	await RenderingServer.frame_post_draw
	_check(battle.hud._minimap_warning.is_empty(), "Moving off the minimap dismisses the warning")
	battle.hover_override = null

func _hover_minimap_point(battle: Node, point: Vector2) -> void:
	battle.hover_override = battle.world_to_minimap(point)
	await process_frame
	await RenderingServer.frame_post_draw

func _check_click_does_not_ping(battle: Node, pos: Vector2) -> void:
	battle.hover_override = pos
	battle.pending_ability = "ping"
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = pos
	battle._on_mouse_button(click)
	_check(battle.pending_ability == "ping", "The mutation display consumes clicks before they reach the map")
	battle.pending_ability = ""
	battle.hover_override = null

func _check_stack(sim: Node, battle: Node, minimum: int, maximum: int, compact: bool) -> Array:
	var effects: Array = sim.match_state.get("mutators", [])
	var badges: Array = battle.hud.coop_mutator_badges()
	_check(effects.size() >= minimum and effects.size() <= maximum and badges.size() == effects.size(),
		"Every rolled mutation gets exactly one card or icon")
	var lower_edge: float = battle.HUD_APM_RECT.position.y
	for i in range(badges.size()):
		var badge: Dictionary = badges[i]
		var rect: Rect2 = badge.rect
		_check(i < effects.size() and badge.effect == effects[i] and not str(badge.effect.detail).is_empty(),
			"Each card or icon keeps the rolled name and full description")
		_check(badge.compact == compact and badge.description_alpha == (0.0 if compact else 1.0),
			"The mission clock selects full cards or compact hover icons")
		_check(rect.end.x == battle.HUD_APM_RECT.end.x and rect.end.y < lower_edge and rect.position.y >= 0.0,
			"Each additional card or icon fits above the previous one on the right")
		_check(rect.size == Vector2(48.0, 48.0) if compact else rect.size.x >= 350.0 and rect.size.y > 48.0,
			"The mutation display uses the appropriate size")
		lower_edge = rect.position.y
	return badges

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
