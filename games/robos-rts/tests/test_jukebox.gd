extends SceneTree

var Music: Script
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)

func _run() -> void:
	await process_frame
	var music = root.get_node("RTSMusic")
	Music = music.get_script()
	var sim := root.get_node("SimEngine")
	sim.rts_mode = "human"
	var scene := Node.new()
	scene.scene_file_path = Music.TITLE_SCENE
	root.add_child(scene)
	current_scene = scene
	music.set_process(false)
	# Headless audio harness; streams and playlist transitions are real.
	if music._players.is_empty():
		for index in 2:
			var deck := AudioStreamPlayer.new()
			deck.bus = "Music"
			music.add_child(deck)
			music._players.append(deck)
	music._process(0.1)
	_check(music._track == 1 and music._playlist == Music.ALBUM_DIR, "Landing page retains its special theme")
	var result: Dictionary = music.cycle_jukebox()
	_check(result.ok and result.track == 2 and result.title == "Light Years Collide", "First jukebox click starts the next original song")
	_check(music._players[music._active_player].stream.resource_path.ends_with("bloodlines/02.ogg"), "Jukebox uses the original recording, not the stem-removed edit")
	result = music.cycle_jukebox()
	_check(result.ok and result.track == 3, "Next click advances rather than seeking the same recording")
	var console = load("res://scripts/campaign/RTSJukeboxConsole.gd").new()
	scene.add_child(console)
	console.open_player()
	_check(console.song_title.text == music.jukebox_state().title and console.lyrics.text.length() > 50, "Player shows the current song's lyric sheet")
	console.next_button.pressed.emit()
	_check(music._track == 4 and console.song_title.text == music.jukebox_state().title, "Next button updates vocals and displayed lyrics together")
	console.pause_button.pressed.emit()
	music._process(0.1)
	_check(music.jukebox_state().paused and console.pause_button.text == "Resume" and music._players[music._active_player].stream_paused, "Pause holds the recording and updates the control")
	console.pause_button.pressed.emit()
	for track in range(1, Music.BLOODLINES_TRACK_COUNT + 1):
		_check(not str(music._lyrics_catalog.tracks.get(str(track), {}).get("text", "")).is_empty(), "Every album recording has a lyric sheet or instrumental label")
	music._jukebox_next_track = 12
	music.cycle_jukebox()
	music._players[music._active_player].stop()
	music._process(0.1)
	_check(music._track == 2, "Finished songs automatically wrap to the next jukebox song")
	music.stop_jukebox()
	music._process(0.1)
	_check(music._playlist == Music.ALBUM_DIR and music._track == 1, "Leaving the jukebox restores the landing theme")
	music.cycle_jukebox()
	scene.scene_file_path = Music.BATTLE_SCENE
	music._process(0.1)
	_check(music._playlist == Music.GAMEPLAY_DIR and not music._jukebox_enabled and music._track != 1, "Starting a mission restores gameplay music and excludes the landing theme")
	for player in music._players:
		player.stop()
		player.stream = null
	scene.queue_free()
	await process_frame
	Music = null
	print("Jukebox: ", "passed" if failures.is_empty() else failures)
	call_deferred("quit", 0 if failures.is_empty() else 1)
