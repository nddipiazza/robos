extends Node3D
## Chapter 3: show where on the map the player clicked.

@onready var camera_rig: CameraRig = $CameraRig
@onready var marker: MeshInstance3D = $Marker


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var map_point := camera_rig.screen_to_map(event.position)
			marker.position = Map.to_world(map_point)
			print("You clicked map point ", map_point)
