extends SceneTree

func _initialize() -> void:
	if not ClassDB.class_exists("CSharpScript"):
		printerr("Run this lab with Godot .NET.")
		quit(1)
		return

	var script: Script = load("res://managed/lab/BoundaryProbe.cs")
	if script == null or not script.can_instantiate():
		printerr("Build Starfall.Managed.csproj before running the lab.")
		quit(1)
		return

	var probe = script.new()
	var player := {"crystal": 50}
	probe.touch_dictionary(player)
	print("Dictionary after the call: ", player)
	var bytes := PackedByteArray([0, 0, 0])
	probe.touch_bytes(bytes)
	print("Packed bytes after the call: ", bytes)
	var returned: PackedByteArray = probe.touch_and_return(bytes)
	print("Packed bytes returned: ", returned)

	var ok: bool = player.crystal == 9999 and bytes[0] == 0 and returned[0] == 7
	quit(0 if ok else 1)
