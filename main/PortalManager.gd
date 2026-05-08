extends Node

var portal_scene := preload("res://portal/portal.tscn")
const PORTAL_FLIP := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)

@export var portal_teleport_cooldown: float = 0.12
@export var traversal_distance_threshold: float = 0.2
@export var portal_entry_collision_window: float = 0.8

var left_portal: Portal = null
var right_portal: Portal = null
var left_surface_body: PhysicsBody3D = null
var right_surface_body: PhysicsBody3D = null
var _player: Player = null
var _teleport_cooldown_left: float = 0.0
var _last_left_distance: float = 0.0
var _last_right_distance: float = 0.0
var _distance_initialized: bool = false
var _ignored_bodies: Array[PhysicsBody3D] = []

func _ready() -> void:
	set_process(true)
	set_physics_process(true)


func _process(_delta: float) -> void:
	if left_portal == null or right_portal == null:
		return

	_ensure_player_ref()
	if _player == null or _player.player_camera == null:
		return

	_update_portal_cameras()


func open_portal(portal_transform: Transform3D, is_left: bool, surface_body: PhysicsBody3D = null) -> void:
	var side := "LEFT" if is_left else "RIGHT"
	var portal := _get_or_create_portal(is_left)
	if portal == null:
		push_error("PortalManager: failed to create %s portal." % side)
		return

	portal.global_transform = portal_transform
	portal.visible = true
	if is_left:
		left_surface_body = surface_body
	else:
		right_surface_body = surface_body
	print("PortalManager: opened %s portal at %s" % [side, portal_transform.origin])

	if left_portal != null and right_portal != null:
		left_portal.link_portal(right_portal)
		right_portal.link_portal(left_portal)
		print("PortalManager: linked LEFT <-> RIGHT portals")
		_distance_initialized = false


func _physics_process(delta: float) -> void:
	if left_portal == null or right_portal == null:
		_clear_collision_exceptions()
		return

	_ensure_player_ref()
	if _player == null or _player.player_camera == null:
		_clear_collision_exceptions()
		return

	if _teleport_cooldown_left > 0.0:
		_teleport_cooldown_left -= delta
	else:
		_try_traverse(left_portal, right_portal)
		_try_traverse(right_portal, left_portal)

	_update_portal_wall_holes()


func _update_portal_cameras() -> void:
	var src_camera := _player.player_camera.get_active_camera()
	if src_camera == null:
		return

	var src_transform := src_camera.get_global_transform_interpolated()

	left_portal.camera.fov = src_camera.fov
	left_portal.camera.near = src_camera.near
	left_portal.camera.far = src_camera.far
	left_portal.camera.cull_mask = src_camera.cull_mask
	right_portal.camera.fov = src_camera.fov
	right_portal.camera.near = src_camera.near
	right_portal.camera.far = src_camera.far
	right_portal.camera.cull_mask = src_camera.cull_mask

	left_portal.camera.global_transform = _transform_through_portal(
		src_transform,
		left_portal,
		right_portal
	)
	right_portal.camera.global_transform = _transform_through_portal(
		src_transform,
		right_portal,
		left_portal
	)


func _try_traverse(from_portal: Portal, to_portal: Portal) -> void:
	var player_pos := _player.global_transform.origin
	var current_distance := from_portal.signed_distance_to_plane(player_pos)

	if not _distance_initialized:
		_last_left_distance = left_portal.signed_distance_to_plane(player_pos)
		_last_right_distance = right_portal.signed_distance_to_plane(player_pos)
		_distance_initialized = true
		return

	var prev_distance := _last_left_distance if from_portal == left_portal else _last_right_distance
	var moving_into_portal := _player.velocity.dot(from_portal.get_surface_normal()) < -0.01
	var approaching_plane := current_distance < prev_distance
	var crossed_or_close := current_distance <= traversal_distance_threshold
	var in_bounds := from_portal.is_point_within_portal(player_pos)

	if crossed_or_close and approaching_plane and in_bounds and moving_into_portal:
		_teleport_player(from_portal, to_portal)
		return

	if from_portal == left_portal:
		_last_left_distance = current_distance
	else:
		_last_right_distance = current_distance


func _teleport_player(from_portal: Portal, to_portal: Portal) -> void:
	var new_transform := _transform_through_portal(_player.global_transform, from_portal, to_portal)
	new_transform.origin += to_portal.get_surface_normal() * 0.25
	var transformed_velocity := _transform_direction_through_portal(_player.velocity, from_portal, to_portal)
	_player.teleport_via_portal(new_transform, transformed_velocity)
	_teleport_cooldown_left = portal_teleport_cooldown
	_last_left_distance = left_portal.signed_distance_to_plane(_player.global_transform.origin)
	_last_right_distance = right_portal.signed_distance_to_plane(_player.global_transform.origin)
	print("PortalManager: player traversed from %s to %s vel=%s" % [from_portal.name, to_portal.name, transformed_velocity])


func _transform_through_portal(source: Transform3D, from_portal: Portal, to_portal: Portal) -> Transform3D:
	var local := from_portal.global_transform.affine_inverse() * source
	return to_portal.global_transform * local * PORTAL_FLIP


func _transform_direction_through_portal(direction: Vector3, from_portal: Portal, to_portal: Portal) -> Vector3:
	var local_dir := from_portal.global_transform.basis.inverse() * direction
	return to_portal.global_transform.basis * (PORTAL_FLIP.basis * local_dir)


func _ensure_player_ref() -> void:
	if _player != null and is_instance_valid(_player):
		return
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	_player = players[0] as Player


func _get_or_create_portal(is_left: bool) -> Portal:
	var existing := left_portal if is_left else right_portal
	if existing != null and is_instance_valid(existing):
		return existing

	var scene_root := get_tree().current_scene
	if scene_root == null:
		push_error("PortalManager: current_scene is null, cannot add portal.")
		return null

	var portal := portal_scene.instantiate() as Portal
	if portal == null:
		push_error("PortalManager: portal scene did not instantiate a Portal.")
		return null

	scene_root.add_child(portal)
	if is_left:
		left_portal = portal
	else:
		right_portal = portal

	print("PortalManager: created pooled %s portal node under %s" % [
		"LEFT" if is_left else "RIGHT",
		scene_root.name
	])
	return portal


func _update_portal_wall_holes() -> void:
	_clear_collision_exceptions()
	if _player == null:
		return

	var player_pos := _player.global_transform.origin
	_try_add_wall_exception(left_portal, left_surface_body, player_pos)
	_try_add_wall_exception(right_portal, right_surface_body, player_pos)


func _try_add_wall_exception(portal: Portal, wall_body: PhysicsBody3D, player_pos: Vector3) -> void:
	if portal == null or wall_body == null:
		return
	if not is_instance_valid(wall_body):
		return

	var distance := portal.signed_distance_to_plane(player_pos)
	var in_bounds := portal.is_point_within_portal(player_pos)
	var moving_into := _player.velocity.dot(portal.get_surface_normal()) < -0.01
	if in_bounds and distance > -0.2 and distance < portal_entry_collision_window and moving_into:
		_player.add_collision_exception_with(wall_body)
		_ignored_bodies.append(wall_body)


func _clear_collision_exceptions() -> void:
	if _player == null:
		_ignored_bodies.clear()
		return
	for body in _ignored_bodies:
		if body != null and is_instance_valid(body):
			_player.remove_collision_exception_with(body)
	_ignored_bodies.clear()
