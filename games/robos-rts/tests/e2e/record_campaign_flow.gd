extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const HubData = preload("res://scripts/engine/RTSCampaignHubData.gd")
const Outcome = preload("res://tests/e2e/CampaignFlowOutcome.gd")
const Cutscenes = preload("res://scripts/campaign/RTSCutsceneData.gd")
const FPS := 30

class ClickProof extends Control:
	var target := Vector2.ZERO
	var age := 2.0
	func _process(delta: float) -> void:
		age += delta
		queue_redraw()
	func _draw() -> void:
		if age < 0.8:
			draw_circle(target, 5, Color("#ffd36e"))
			draw_arc(target, 14 + age * 22, 0, TAU, 40, Color(1, 0.84, 0.43, 1 - age), 3, true)

var sim: Node
var title: Control
var caption: Label
var pointer: ClickProof
var events: Array[Dictionary] = []
var failures: Array[String] = []
var output := ""
var frame := 0
var fast := false
var mask := 0
var finale := "air"
var launch_count := 0
var purchasing := ""
var screenshots := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH").is_empty():
		printerr("Requires output directory and isolated RTS_CAMPAIGN_PROGRESS_PATH.")
		quit(2)
		return
	output = args[0]
	fast = "--fast" in args
	for arg in args:
		if arg.begins_with("--mask="): mask = int(arg.trim_prefix("--mask="))
		if arg.begins_with("--finale="): finale = arg.trim_prefix("--finale=")
	_check(mask >= 0 and mask < 16 and finale in ["air", "tunnels"], "Valid branch configuration")
	_check(not FileAccess.file_exists(Campaign._progress_path()), "Run begins with a fresh isolated save")
	sim = root.get_node("SimEngine")
	sim.startup_complete = true
	sim.paused = true
	sim.scenario_loaded.connect(_award_launched_mission)
	root.content_scale_size = Vector2i(1920, 1080)
	root.get_node("RTSAudio").force_headless_playback = true
	_build_overlay()
	change_scene_to_file("res://scenes/RTSStart.tscn")
	await process_frame
	await process_frame
	await _hold(0.2)
	title = current_scene
	# Portrait generation rebuilds console buttons asynchronously. Settle it first.
	while not title._campaign.showcase.ready_done:
		await _hold(0.033)
	_note("Campaign flow pilot · missions auto-completed · Normal", "start")
	await _press(title._menu_buttons.campaign, "Open campaign")
	_check(title._campaign_continue.text == "Begin Campaign", "Fresh save shows Begin Campaign")
	await _press(title._campaign_continue, "Begin a fresh campaign")
	# Opening cinematic normally deploys the first mission itself.
	await _movies()
	if launch_count == 0:
		await _deploy(0)
	await _result_and_return(0)
	var route: Array = range(1, Campaign.LANDING + 1)
	route.append(Campaign.TUNNELS if finale == "air" else Campaign.SKYBREAK)
	route.append(Campaign.FINALE)
	for idx in route:
		if not failures.is_empty(): break
		await _between_missions()
		if not failures.is_empty(): break
		await _deploy(idx)
		if not failures.is_empty(): break
		await _result_and_return(idx)
	if failures.is_empty():
		await _between_missions()
		await _press(title._campaign._nav_buttons.bridge, "Return to the bridge")
		title._campaign._show_service_record()
		_note("Campaign complete · %d missions · all bonuses · %d permanent upgrades" % [launch_count, Campaign.profile().upgrades.size()], "ending")
		await _hold(5)
		await _capture("ending")
	_check(Campaign.MISSIONS[Campaign.FINALE].id in Campaign.completed_missions(), "Final mission completion persists")
	_check(Campaign.profile().final_threat == finale, "Finale remembers selected threat")
	_check(Campaign.profile().upgrades.size() == HubData.purchased_techs().size() + 4, "Four exclusive research tiers selected")
	_check(launch_count == 28, "Entire selected route launched through the mission UI")
	var report := {"passed": failures.is_empty(), "scope": "Campaign UI/progression only; mission victories and all bonuses injected",
		"mask": mask, "final_threat": finale, "mission_launches": launch_count, "frames": frame,
		"duration_seconds": Engine.get_process_frames() / float(FPS), "profile": Campaign.profile(), "failures": failures, "events": events}
	FileAccess.open(output.path_join("report.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "  "))
	print("CAMPAIGN_FLOW ", JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)

func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	pointer = ClickProof.new()
	pointer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pointer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(pointer)
	var badge := Label.new()
	badge.text = "CAMPAIGN FLOW TEST  ·  MISSIONS AUTO-COMPLETED"
	badge.position = Vector2(16, 9)
	badge.add_theme_font_size_override("font_size", 16)
	badge.add_theme_color_override("font_color", Color("#ffd36e"))
	badge.add_theme_constant_override("outline_size", 5)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(badge)
	caption = Label.new()
	caption.position = Vector2(450, 1038)
	caption.size = Vector2(1100, 32)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 20)
	caption.add_theme_constant_override("outline_size", 7)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(caption)

func _award_launched_mission(_name: String) -> void:
	if sim.campaign == null: return
	sim.paused = true
	var prior = sim.campaign
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scenarios/%s.json" % Campaign.MISSIONS[prior.mission_index].id))
	var awarded = Outcome.new(sim, prior.mission_index, prior.difficulty, data.get("mission", {}).duplicate(true), prior.run_profile)
	sim.campaign = awarded
	awarded.award_all(sim)
	launch_count += 1
	var state: Dictionary = awarded.snapshot(sim)
	_check(awarded.saved_result == OK, "Victory saves through the real campaign result path")
	_check(state.bonus_done == state.bonus_total and state.extra_done == state.extra_total, "All authored bonuses awarded")
	var profile := Campaign.profile()
	_check(profile.credits == prior.run_profile.credits + Campaign.HubData.CREDITS[awarded.mission_index], "Mission awards its exact credit reward")
	_check(profile.brood == prior.run_profile.brood + state.brood_research and profile.concord == prior.run_profile.concord + state.concord_research, "Mission research rewards persist exactly")
	_check(profile.upgrades == prior.run_profile.upgrades, "Permanent upgrades survive deployment and victory")
	Campaign.save_completion(awarded.mission_index, state.brood_research, state.concord_research, state)
	_check(Campaign.profile() == profile, "Repeated result save does not duplicate rewards")
	_note("%s · immediate win + all bonuses" % Campaign.MISSIONS[awarded.mission_index].title, "mission_awarded", {"mission_index": awarded.mission_index, "result": state, "profile": Campaign.profile()})

func _deploy(index: int) -> void:
	_check(Campaign.mission_available(index, Campaign.completed_missions()), "Mission is unlocked: " + Campaign.MISSIONS[index].title)
	if not failures.is_empty(): return
	await _press(_find_button(title._campaign, "Mission Select (M)"), "Open the star map")
	var console = title._campaign.mission_console
	var button: Button = console.mission_buttons[index]
	var scroll = button.get_parent().get_parent()
	scroll.ensure_control_visible(button)
	await _hold(0.15)
	await _press(button, "Select " + Campaign.MISSIONS[index].title)
	_check(console.selected_index == index, "Actual mission selection changed")
	await _capture("mission-" + str(index))
	if not fast and not str(HubData.mission_meta(index).voice_cue).is_empty():
		await _press(console._briefing_btn, "Listen to the mission briefing")
		while console._voice_player.playing:
			await _hold(0.033)
	await _hold(3.2)
	await _press(console.launch_button, "Launch " + Campaign.MISSIONS[index].title)
	await _hold(0.2)

func _result_and_return(index: int) -> void:
	for attempt in 120:
		if current_scene != null and current_scene.scene_file_path.ends_with("RTSMain.tscn"): break
		await _hold(0.033)
	var battle = current_scene
	_check(battle != null and battle.scene_file_path.ends_with("RTSMain.tscn"), "Real mission scene opened")
	if not failures.is_empty(): return
	await _hold(0.2)
	var hud = battle.campaign_hud
	_check(hud != null and hud._result.visible, "Victory screen appears")
	_check(sim.campaign.mission_index == index and sim.campaign.status == "victory", "Correct mission was auto-completed")
	await _capture("result-" + str(index))
	await _hold(4.5)
	await _press(hud._next, "Continue Campaign · retain rewards and upgrades")
	await _hold(0.2)
	title = current_scene
	_check(title != null and title.scene_file_path.ends_with("RTSStart.tscn"), "Continue returns to the actual campaign hub")
	while not title._campaign.showcase.ready_done:
		await _hold(0.033)
	await _movies()
	_check(Campaign.MISSIONS[index].id in Campaign.completed_missions(), "Completed mission persists after scene transition")
	_check(not title._campaign.mission_console.mission_buttons[index].visible, "Completed mission is hidden from active operations")
	await _capture("hub-" + str(index))

func _between_missions() -> void:
	await _movies()
	var hub = title._campaign
	if Campaign.MISSIONS[Campaign.DEFENSE].id not in Campaign.completed_missions():
		_check(hub._nav_buttons.armory.disabled and hub._nav_buttons.laboratory.disabled, "Early facilities remain gated")
		return
	for room in ["armory", "laboratory", "cantina"]:
		await _press(hub._nav_buttons[room], "Visit " + room.capitalize())
		await _movies()
		await _hold(1.0)
		if room == "armory": await _buy_armory()
		elif room == "laboratory": await _buy_research()
		else: await _hire_contracts()
		await _escape_console()
		if room == "cantina" and Campaign.completed_missions().size() <= 11:
			await _press(_find_hotspot(hub._rooms.cantina, "frontier news"), "Watch the sector news")
			await _movies()
	await _press(hub._nav_buttons.bridge, "Review the next operation on the bridge")

func _buy_armory() -> void:
	var hub = title._campaign
	# Open the real visible world hotspot; all purchase actions use actual buttons.
	await _press(_find_hotspot(hub._rooms.armory, "armory console"), "Open equipment refits")
	var tech = hub.tech_console
	for cat_idx in HubData.ARMORY_CATEGORIES.size():
		for unit_idx in HubData.ARMORY_CATEGORIES[cat_idx].units.size():
			var entry: Dictionary = HubData.ARMORY_CATEGORIES[cat_idx].units[unit_idx]
			var id: String = entry.upgrades[0].id
			if not Campaign.upgrade_lock_reason(id, Campaign.profile()).is_empty(): continue
			await _press(tech._cat_buttons[cat_idx], "Browse " + HubData.ARMORY_CATEGORIES[cat_idx].label)
			var glyphs := _find_glyphs(tech._upper_area)
			_check(glyphs.size() == HubData.ARMORY_CATEGORIES[cat_idx].units.size(), "An upgrade icon exists for each unit")
			if glyphs.size() <= unit_idx: return
			await _press(glyphs[unit_idx], "Inspect " + HubData.UPGRADES[id].title)
			await _purchase(tech, id, "upgrade")

func _buy_research() -> void:
	var hub = title._campaign
	var bit := 0
	for track in ["brood", "concord"]:
		for tier_idx in HubData.LAB_TRACKS[track].tiers.size():
			var choice_idx := (mask >> bit) & 1
			bit += 1
			var choice: Dictionary = HubData.LAB_TRACKS[track].tiers[tier_idx].choices[choice_idx]
			if not Campaign.upgrade_lock_reason(choice.id, Campaign.profile()).is_empty(): continue
			await _escape_console()
			var hotspot_id := "brood_tank" if track == "brood" else "concord_tank"
			# The authored hotspot invokes open_console with the correct track.
			var target = _find_hotspot(hub._rooms.laboratory, track)
			await _press(target, "Open " + track.capitalize() + " research")
			var tech = hub.tech_console
			var glyphs: Array = _find_glyphs(tech._upper_area)
			_check(glyphs.size() == 4, "Two choices appear in each of two research tiers")
			if glyphs.size() != 4: return
			await _press(glyphs[tier_idx * 2 + choice_idx], "Choose " + choice.name)
			await _purchase(tech, choice.id, "research")
			var other: String = HubData.LAB_TRACKS[track].tiers[tier_idx].choices[1 - choice_idx].id
			_check(Campaign.upgrade_lock_reason(other, Campaign.profile()) == "Tier already chosen", "Opposite research choice is locked")

func _hire_contracts() -> void:
	var hub = title._campaign
	for idx in HubData.MERCENARIES.size():
		var offer: Dictionary = HubData.MERCENARIES[idx]
		var profile := Campaign.profile()
		if offer.id in profile.mercenaries or not Campaign.mercenary_lock_reason(offer.id, profile).is_empty() or profile.credits < offer.cost: continue
		await _escape_console()
		await _press(_find_hotspot(hub._rooms.cantina, "merc"), "Open mercenary contracts")
		var tech = hub.tech_console
		# Mercenary portrait buttons are ordered in the authored contract row.
		var cards: Array = _find_merc_cards(tech._upper_area)
		_check(cards.size() == HubData.MERCENARIES.size(), "All contract portraits are present")
		if cards.size() != HubData.MERCENARIES.size(): return
		await _press(cards[idx], "Inspect " + offer.name)
		await _purchase(tech, offer.id, "contract")

func _purchase(tech: Control, id: String, kind: String) -> void:
	var before := Campaign.profile()
	_check(not tech._buy_button.disabled, "Purchase button enabled for %s (selected: %s; %s)" % [id, tech._detail_title.text, tech._detail_desc.text])
	if tech._buy_button.disabled:
		root.get_texture().get_image().save_png(output.path_join("failed-selection.png"))
		return
	await _hold(4.0)
	await _press(tech._buy_button, "Install " + str(tech._detail_title.text))
	var after := Campaign.profile()
	_check(id in (after.mercenaries if kind == "contract" else after.upgrades), "Purchase persists: " + id)
	var cost: int = Campaign.Mercenaries.find(id).cost if kind == "contract" else int(HubData.UPGRADES[id].get("cost", 0))
	_check(after.credits == before.credits - cost, "Purchase charges the exact displayed cost once")
	_note("Installed " + id.replace("_", " "), "purchased", {"id": id, "kind": kind, "cost": cost, "profile": after})
	await _movies()
	await _capture("purchase-" + id)

func _movies() -> void:
	for guard in 12000:
		var theater: Control
		if current_scene != null and current_scene.scene_file_path.ends_with("RTSStart.tscn"):
			var hub = current_scene._campaign
			if hub.cutscene_theater.is_playing: theater = hub.cutscene_theater
			elif current_scene._menu_theater.is_playing: theater = current_scene._menu_theater
		if theater == null: return
		if fast:
			theater.skip()
		await _hold(0.033)
	_check(false, "Cinematic finishes without a soft lock")

func _escape_console() -> void:
	if title._campaign.active_console.is_empty(): return
	_note("Esc · return to the room", "key", {"key": "Escape"})
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_ESCAPE
		key.pressed = pressed
		root.push_input(key, true)
		await _hold(0.033)
	_check(title._campaign.active_console.is_empty(), "Escape closes the active console")

func _press(button: BaseButton, label: String) -> void:
	if button == null or not is_instance_valid(button):
		_check(false, "Visible button exists: " + label)
		return
	_check(button.is_visible_in_tree() and not button.disabled, "Clickable control: " + label)
	if not button.is_visible_in_tree() or button.disabled: return
	var point := button.get_global_rect().get_center()
	var emitted := [false]
	button.pressed.connect(func(): emitted[0] = true, CONNECT_ONE_SHOT)
	_check(Rect2(Vector2.ZERO, Vector2(1920, 1080)).has_point(point), "Click remains inside the viewport: " + label)
	_note(label, "click", {"position": [point.x, point.y]})
	pointer.target = point
	pointer.age = 0
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	await _hold(0.067)
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point
		click.pressed = pressed
		root.push_input(click, true)
		await _hold(0.033)
	await _hold(0.23)
	if not emitted[0]:
		var hovered: Control = root.gui_get_hovered_control()
		_check(false, "Click reached %s instead of %s" % [str(hovered.get_path()) if hovered != null else "nothing", label])

func _find_button(node: Node, text: String) -> Button:
	if node is Button and node.text == text and node.is_visible_in_tree(): return node
	for child in node.get_children():
		var found := _find_button(child, text)
		if found != null: return found
	return null

func _find_hotspot(node: Node, hint: String = "") -> BaseButton:
	if node is BaseButton and node.is_visible_in_tree() and (hint.is_empty() or hint in str(node.get("callout_title")).to_lower()): return node
	for child in node.get_children():
		var found := _find_hotspot(child, hint)
		if found != null: return found
	return null

func _find_glyphs(node: Node) -> Array:
	var result: Array = []
	if node is BaseButton and node.get_script() == preload("res://scripts/campaign/RTSConsoleTheme.gd").TechIconGlyph: result.append(node)
	for child in node.get_children(): result.append_array(_find_glyphs(child))
	return result

func _find_merc_cards(node: Node) -> Array:
	var result: Array = []
	if node is Button and node.flat and node.text.is_empty() and node.get_child_count() > 0: result.append(node)
	for child in node.get_children(): result.append_array(_find_merc_cards(child))
	return result

func _note(text: String, event: String, detail: Dictionary = {}) -> void:
	caption.text = text
	var entry := detail.merged({"event": event, "caption": text, "frame": Engine.get_process_frames(), "seconds": Engine.get_process_frames() / float(FPS)})
	events.append(entry)
	print("FLOW_STEP ", JSON.stringify(entry))

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr("FLOW_FAIL ", message)

func _hold(seconds: float) -> void:
	var count := 1 if fast else maxi(1, ceili(seconds * FPS))
	for idx in count:
		await process_frame
		frame += 1

func _capture(label: String) -> void:
	if fast or DisplayServer.get_name() == "headless": return
	if label.begins_with("mission-") and int(label.trim_prefix("mission-")) not in [3, 14, 25, 28]: return
	if label.begins_with("result-") and int(label.trim_prefix("result-")) not in [0, 2, 26, 28]: return
	if label.begins_with("hub-") and int(label.trim_prefix("hub-")) not in [2, 10, 28]: return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output.path_join(label + ".png"))
	screenshots += 1
