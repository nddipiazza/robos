class_name CameraRig
extends Node3D
## A point on the ground that the camera looks at. Move the rig to pan,
## change the camera's height to zoom.

@export var pan_speed := 30.0
@export var zoom_step := 3.0
@export var min_height := 10.0
@export var max_height := 50.0
@export var height := 26.0

const GROUND := Plane(Vector3.UP, 0.0)

@onready var camera: Camera3D = $Camera3D


func _ready() -> void:
	_apply_height()


func _process(delta: float) -> void:
	var dir := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	_pan(dir * pan_speed * delta)


func _pan(offset: Vector2) -> void:
	position += Vector3(offset.x, 0.0, offset.y)
	position.x = clampf(position.x, 0.0, Map.SIZE.x)
	position.z = clampf(position.z, 0.0, Map.SIZE.y)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			height -= zoom_step
			_apply_height()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			height += zoom_step
			_apply_height()


func _apply_height() -> void:
	height = clampf(height, min_height, max_height)
	# Keep the same viewing angle: back off 0.7 units for every unit of height.
	camera.position = Vector3(0.0, height, height * 0.7)


## Which map point is under this screen position?
func screen_to_map(screen_pos: Vector2) -> Vector2:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var hit = GROUND.intersects_ray(from, dir)
	if hit == null:
		return Map.to_map(position)  # Looking at the sky: use the rig's point.
	return Map.to_map(hit)
