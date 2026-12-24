extends Node2D

const MOVE_DURATION: float = 0.12

var _hero_tile: Vector2i = Vector2i.ZERO
var _hero_moving: bool = false
var _move_t: float = 0.0
var _cam_from: Vector2 = Vector2.ZERO
var _cam_to: Vector2 = Vector2.ZERO
var _cam_world: Vector2 = Vector2.ZERO


func _movement_direction(include_ui_actions: bool = false) -> Vector2i:
	if Input.is_action_pressed("move_up") or (include_ui_actions and Input.is_action_pressed("ui_up")):
		return Vector2i.UP
	if Input.is_action_pressed("move_down") or (include_ui_actions and Input.is_action_pressed("ui_down")):
		return Vector2i.DOWN
	if Input.is_action_pressed("move_left") or (include_ui_actions and Input.is_action_pressed("ui_left")):
		return Vector2i.LEFT
	if Input.is_action_pressed("move_right") or (include_ui_actions and Input.is_action_pressed("ui_right")):
		return Vector2i.RIGHT
	return Vector2i.ZERO


## The map supplies the candidate cell, its walkability rule, and the camera target.
func _try_grid_step(target: Vector2i, can_enter: Callable, camera_target: Vector2) -> bool:
	if _hero_moving or not can_enter.call(target):
		return false
	_hero_tile = target
	_cam_from = _cam_world
	_cam_to = camera_target
	_move_t = 0.0
	_hero_moving = true
	return true


## Return true once, on the frame the camera reaches the accepted cell.
func _advance_grid_step(progress_delta: float) -> bool:
	if not _hero_moving:
		return false
	_move_t = minf(_move_t + progress_delta, 1.0)
	_cam_world = _cam_from.lerp(_cam_to, _move_t)
	if _move_t < 1.0:
		return false
	_hero_moving = false
	return true
