extends Camera3D
class_name PlayerCamera

enum ViewMode {
	FIRST_PERSON,
	THIRD_PERSON,
}

signal view_mode_changed(new_mode: int)

@export var default_mode: ViewMode = ViewMode.FIRST_PERSON
@export_range(0.0001, 0.01, 0.0001) var mouse_sensitivity: float = 0.0025
@export_range(-89.0, 0.0, 0.1) var min_pitch_degrees: float = -80.0
@export_range(0.0, 89.0, 0.1) var max_pitch_degrees: float = 80.0
@export var fps_eye_height: float = 1.6
@export var tps_pivot_height: float = 1.6
@export var tps_distance: float = 3.2
@export var tps_shoulder_offset: float = 0.4

var current_mode: ViewMode = ViewMode.FIRST_PERSON

var _yaw: float = 0.0
var _pitch: float = 0.0
var _player: CharacterBody3D


func _ready() -> void:
	_player = get_parent() as CharacterBody3D
	if _player == null:
		push_error("PlayerCamera must be a child of CharacterBody3D.")
		return

	_setup_rig()
	_yaw = _player.rotation.y
	_pitch = rotation.x
	_apply_view_mode(default_mode)
	_apply_look_rotation()


func consume_mouse_motion(relative: Vector2) -> void:
	_yaw -= relative.x * mouse_sensitivity
	_pitch -= relative.y * mouse_sensitivity
	var min_pitch := deg_to_rad(min_pitch_degrees)
	var max_pitch := deg_to_rad(max_pitch_degrees)
	_pitch = clamp(_pitch, min_pitch, max_pitch)
	_apply_look_rotation()


func toggle_view_mode() -> void:
	if current_mode == ViewMode.FIRST_PERSON:
		set_view_mode(ViewMode.THIRD_PERSON)
	else:
		set_view_mode(ViewMode.FIRST_PERSON)


func set_view_mode(mode: ViewMode) -> void:
	if current_mode == mode:
		return

	_apply_view_mode(mode)
	view_mode_changed.emit(current_mode)


func get_move_basis() -> Basis:
	return Basis(Vector3.UP, _yaw)


func get_active_camera() -> Camera3D:
	return self


func sync_after_teleport() -> void:
	if _player == null:
		return
	_yaw = _player.rotation.y
	_apply_look_rotation()


func _setup_rig() -> void:
	top_level = false
	if get_parent() != _player:
		reparent(_player, true)


func _apply_look_rotation() -> void:
	if _player == null:
		return

	_player.rotation = Vector3(0.0, _yaw, 0.0)

	if current_mode == ViewMode.FIRST_PERSON:
		rotation = Vector3(_pitch, 0.0, 0.0)
		return

	var pivot_local := Vector3(0.0, tps_pivot_height, 0.0)
	var offset := Vector3(tps_shoulder_offset, 0.0, tps_distance).rotated(Vector3.RIGHT, _pitch)
	position = pivot_local + offset
	look_at(_player.to_global(pivot_local), Vector3.UP)


func _apply_view_mode(mode: ViewMode) -> void:
	current_mode = mode

	match current_mode:
		ViewMode.FIRST_PERSON:
			position = Vector3(0.0, fps_eye_height, 0.0)
			rotation.z = 0.0
			rotation.y = 0.0
			rotation.x = _pitch
		ViewMode.THIRD_PERSON:
			var pivot_local := Vector3(0.0, tps_pivot_height, 0.0)
			var offset := Vector3(tps_shoulder_offset, 0.0, tps_distance).rotated(Vector3.RIGHT, _pitch)
			position = pivot_local + offset
			rotation.z = 0.0
			rotation.y = 0.0
			look_at(_player.to_global(pivot_local), Vector3.UP)
	current = true
