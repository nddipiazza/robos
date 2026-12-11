extends SceneTree

const Mission = preload("res://scripts/engine/RTSCoopMission.gd")

func _initialize() -> void:
	call_deferred("_serve")

func _serve() -> void:
	await process_frame
	var room = JSON.parse_string(OS.get_environment("ROBOS_GAME_ROOM"))
	OS.unset_environment("ROBOS_GAME_ROOM")
	if room is not Dictionary or room.get("tickets") is not Array or room.get("settings") is not Dictionary:
		push_error("A managed RobOS game room is required.")
		quit(1)
		return
	var settings: Dictionary = room.settings
	if settings.get("mission") != "lantern-vault" or not Mission.valid_settings(str(settings.get("difficulty")), int(settings.get("intensity", -1))):
		push_error("The game server supplied unsupported RTS settings.")
		quit(1)
		return
	var session := root.get_node("RTSCoop")
	var sim := root.get_node("SimEngine")
	session.room_event.connect(_report)
	sim.rts_mode = "dedicated"
	if not session.serve(int(room.get("port", 0)), room.tickets, settings):
		push_error("The RTS room could not open its UDP port.")
		quit(1)

func _report(kind: String, data: Dictionary) -> void:
	var event := data.duplicate()
	event["type"] = kind
	print("ROBOS_GAME_EVENT " + JSON.stringify(event))
