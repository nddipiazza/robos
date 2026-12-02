extends SceneTree

# record_cutscene.gd — Standalone 1920x1080 widescreen cutscene & Decision Tree
# renderer for Starfall Command. Runs against an isolated campaign/display prefs
# fixture so user saves are never touched.

const FPS := 30

var Campaign: GDScript
var CutsceneData: GDScript
var _finished := false
var _finished_id := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	Campaign = load("res://scripts/engine/RTSCampaign.gd")
	CutsceneData = load("res://scripts/campaign/RTSCutsceneData.gd")
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH").is_empty():
		printerr("Requires output directory and isolated RTS_CAMPAIGN_PROGRESS_PATH.")
		quit(2)
		return

	var out_dir := args[0]
	var cutscene_id := "intro_cinematic"
	var capture_tree := false
	for a in args:
		if a.begins_with("--cutscene="):
			cutscene_id = a.trim_prefix("--cutscene=")
		elif a == "--capture-tree":
			capture_tree = true

	var sim := root.get_node("SimEngine")
	sim.startup_complete = true
	sim.paused = true

	root.content_scale_size = Vector2i(1920, 1080)
	var audio := root.get_node("RTSAudio")
	audio.force_headless_playback = true
	audio.muted = false
	audio.volume_percent = 100
	audio.set_bus_percent("SFX", 100)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), false)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), 0.0)

	if capture_tree:
		await _capture_decision_tree(out_dir)
		return

	var stage := Control.new()
	stage.size = Vector2(1920, 1080)
	root.add_child(stage)

	var theater_script: GDScript = load("res://scripts/campaign/RTSCutsceneTheater.gd")
	var theater: Control = theater_script.new()
	stage.add_child(theater)
	theater.movie_finished.connect(func(mid: String, _skipped: bool):
		_finished = true
		_finished_id = mid
	)

	await process_frame
	await process_frame

	var spec: Dictionary = CutsceneData.hub_cutscene(cutscene_id)
	var shots: Array = spec.get("shots", [])
	var missing_voices: Array[String] = []
	for s in shots:
		var cue := str(s.get("voice_cue", ""))
		if not cue.is_empty() and audio.load_campaign_voice(cue) == null:
			missing_voices.append(cue)

	theater.play_movie_spec(spec, false)

	# Hide interactive skip affordances so exported 16:9 cinema MP4s are clean.
	for child in theater.get_children():
		if child is Button or (child is Label and "skip" in child.text.to_lower()):
			child.hide()

	var poster_saved := false
	var poster_time := maxf(1.2, float(theater._total_duration) * 0.38)
	var safety_frames := int((float(theater._total_duration) + 10.0) * FPS)
	var frames := 0

	while not _finished and frames < safety_frames:
		await process_frame
		frames += 1
		if not poster_saved and theater._total_elapsed >= poster_time:
			poster_saved = true
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			if img != null and not img.is_empty():
				img.save_png(out_dir.path_join("poster.png"))

	# Hold a brief clean tail frame before MovieWriter closes.
	for _i in range(6):
		await process_frame

	var report := {
		"passed": _finished and missing_voices.is_empty(),
		"cutscene_id": cutscene_id,
		"title": str(spec.get("title", cutscene_id)),
		"shots": shots.size(),
		"frames": frames,
		"duration_seconds": float(frames) / float(FPS),
		"missing_voices": missing_voices,
		"poster_saved": poster_saved,
	}
	FileAccess.open(out_dir.path_join("report.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "  "))
	quit(0 if bool(report.passed) else 1)


func _capture_decision_tree(out_dir: String) -> void:
	# Populate isolated test campaign save with completed missions & canonical choices
	var cfg := ConfigFile.new()
	var all_ids: Array[String] = []
	for m in Campaign.MISSIONS:
		all_ids.append(str(m.id))
	cfg.set_value("ashfall_signal", "completed_ids", all_ids)
	cfg.set_value("ashfall_signal", "final_threat", "air")
	cfg.set_value("decision_tree", "haven", "sanctuary")
	cfg.set_value("decision_tree", "covert", "voss")
	cfg.set_value("decision_tree", "cinderfall", "tunnels")
	cfg.save(Campaign._progress_path())

	var host := Control.new()
	host.size = Vector2(1920, 1080)
	root.add_child(host)

	var showcase_script: GDScript = load("res://scripts/campaign/RTSUnitShowcase3D.gd")
	var showcase: Node = showcase_script.new()
	host.add_child(showcase)
	while not showcase.ready_done:
		await process_frame

	var tree_script: GDScript = load("res://scripts/campaign/RTSDecisionTreeConsole.gd")
	var tree_ui: Control = tree_script.new()
	tree_ui.showcase = showcase
	host.add_child(tree_ui)
	tree_ui.open_tree("branch:haven")

	for _i in range(8):
		await process_frame
	await RenderingServer.frame_post_draw
	var img_branch := root.get_texture().get_image()
	img_branch.save_png(out_dir.path_join("decision-tree-haven.png"))

	tree_ui.select_node("story:intro_cinematic")
	for _i in range(6):
		await process_frame
	await RenderingServer.frame_post_draw
	var img_story := root.get_texture().get_image()
	img_story.save_png(out_dir.path_join("decision-tree-opening.png"))

	FileAccess.open(out_dir.path_join("report.json"), FileAccess.WRITE).store_string(
		JSON.stringify({"passed": true, "captured": ["decision-tree-haven.png", "decision-tree-opening.png"]}, "  ")
	)
	quit(0)
