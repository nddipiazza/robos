extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)

func _run() -> void:
	await process_frame
	var old_path := OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH")
	var fixture := "user://campaign-audio-ui-%d.cfg" % OS.get_process_id()
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", fixture)
	for idx in [0, 1, 2]:
		Campaign.save_completion(idx)
	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	var title: Control = load("res://scenes/RTSStart.tscn").instantiate()
	root.add_child(title)
	current_scene = title
	title.apply_ui_state({"page": "campaign", "hub_room": "cantina", "hub_console": "mercenaries"})
	var tech = title._campaign.tech_console
	tech._merc_index = 2
	tech._rebuild_upper_deck()
	await process_frame
	_check(tech._buy_button.disabled and tech._buy_button.text == "LOCKED", "Locked charter cannot be purchased")
	_check(tech._detail_desc.text.contains("The Shattered Shrine"), "Contract explains its mission requirement")
	await create_timer(2.0).timeout
	await _capture("mercenary-unlocks.png")
	title._campaign._pulse_jukebox()
	var jukebox = title._campaign.jukebox_console
	await process_frame
	_check(jukebox.visible and not jukebox.lyrics.text.is_empty(), "Jukebox opens with the song's lyrics")
	_check(jukebox._scroll.get_v_scroll_bar().max_value > jukebox._scroll.get_v_scroll_bar().page, "Full lyric sheet scrolls within its panel")
	var previous: String = jukebox.song_title.text
	jukebox.next_button.pressed.emit()
	_check(jukebox.song_title.text != previous, "Next song refreshes the displayed lyrics and title")
	await _capture("jukebox-lyrics.png")
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	title._unhandled_key_input(esc)
	_check(not jukebox.visible and title.ui_state().campaign_room == "cantina", "Escape closes lyrics back to the cantina")
	title._campaign.switch_room("bridge")
	_check(not root.get_node("RTSMusic").jukebox_state().active, "Leaving the cantina restores normal menu music")
	title.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(fixture))
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", old_path)
	print("Campaign audio UI: ", "passed" if failures.is_empty() else failures)
	call_deferred("quit", 0 if failures.is_empty() else 1)

func _capture(filename: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var path := "user://" + filename
	root.get_texture().get_image().save_png(path)
	print("Screenshot: ", ProjectSettings.globalize_path(path))
