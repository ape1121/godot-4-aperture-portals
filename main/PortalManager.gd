extends Node

var portal_scene := preload("res://portal/portal.tscn")
const PORTAL_FLIP := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)

@export var portal_teleport_cooldown: float = 0.12
@export var traversal_distance_threshold: float = 0.0
@export var portal_entry_collision_window: float = 0.8
@export var portal_reentry_clear_distance: float = 0.35
@export_range(1, 4, 1) var portal_render_depth: int = 2
@export_range(0.25, 1.0, 0.05) var portal_render_scale: float = 0.5
@export_range(0.0, 0.25, 0.005) var portal_clip_bias: float = 0.04

var left_portal: Portal = null
var right_portal: Portal = null
var left_surface_body: PhysicsBody3D = null
var right_surface_body: PhysicsBody3D = null
var _left_viewports: Array[SubViewport] = []
var _right_viewports: Array[SubViewport] = []
var _left_cameras: Array[Camera3D] = []
var _right_cameras: Array[Camera3D] = []
var _player: Player = null
var _teleport_cooldown_left: float = 0.0
var _last_left_probe_distances: Array[float] = []
var _last_right_probe_distances: Array[float] = []
var _distance_initialized: bool = false
var _ignored_bodies: Array[PhysicsBody3D] = []
var _reentry_block_portal: Portal = null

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


func register_portal_surface(is_left: bool, surface_body: PhysicsBody3D) -> void:
	if is_left:
		left_surface_body = surface_body
	else:
		right_surface_body = surface_body


func open_portal(portal_transform: Transform3D, is_left: bool) -> void:
	var side := "LEFT" if is_left else "RIGHT"
	var portal := _get_or_create_portal(is_left)
	if portal == null:
		push_error("PortalManager: failed to create %s portal." % side)
		return

	portal.global_transform = portal_transform
	portal.visible = true
	print("PortalManager: opened %s portal at %s" % [side, portal_transform.origin])

	if left_portal != null and right_portal != null:
		_ensure_portal_render_stack()
		_apply_source_camera_portal_layers()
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

	var render_depth := clampi(portal_render_depth, 1, Portal.PORTAL_MAX_RENDER_DEPTH)
	_ensure_portal_render_stack()

	var scene_cull_mask := _apply_source_camera_portal_layers(src_camera, render_depth)

	var should_render := _is_portal_visible_to_camera(src_camera, left_portal) or _is_portal_visible_to_camera(src_camera, right_portal)
	if not should_render:
		_set_portal_viewports_active(render_depth, false)
		return

	_sync_portal_viewport_sizes(render_depth)
	_update_render_stack_textures(render_depth)

	var src_transform := src_camera.get_global_transform_interpolated()
	var through_left: Array[Transform3D] = []
	var through_right: Array[Transform3D] = []
	through_left.resize(render_depth)
	through_right.resize(render_depth)
	through_left[0] = _transform_through_portal(src_transform, left_portal, right_portal)
	through_right[0] = _transform_through_portal(src_transform, right_portal, left_portal)

	for depth in range(1, render_depth):
		through_left[depth] = _transform_through_portal(through_left[depth - 1], left_portal, right_portal)
		through_right[depth] = _transform_through_portal(through_right[depth - 1], right_portal, left_portal)

	for depth in range(render_depth):
		var next_portal_layer := Portal.get_render_layer_mask(depth + 1) if depth + 1 < render_depth else 0
		_configure_portal_camera(
			_right_cameras[depth],
			src_camera,
			through_left[depth],
			scene_cull_mask,
			next_portal_layer,
			right_portal
		)
		_configure_portal_camera(
			_left_cameras[depth],
			src_camera,
			through_right[depth],
			scene_cull_mask,
			next_portal_layer,
			left_portal
		)

	_set_portal_viewports_active(render_depth, true)


func _apply_source_camera_portal_layers(camera: Camera3D = null, render_depth: int = -1) -> int:
	if camera == null:
		_ensure_player_ref()
		if _player == null or _player.player_camera == null:
			return 0
		camera = _player.player_camera.get_active_camera()
		if camera == null:
			return 0

	if render_depth < 0:
		render_depth = clampi(portal_render_depth, 1, Portal.PORTAL_MAX_RENDER_DEPTH)

	var portal_layers := Portal.get_all_render_layers_mask(render_depth)
	var scene_cull_mask := camera.cull_mask & ~portal_layers
	camera.cull_mask = scene_cull_mask | Portal.get_render_layer_mask(0)
	return scene_cull_mask


func _ensure_portal_render_stack() -> void:
	if left_portal == null or right_portal == null:
		return

	var render_depth := clampi(portal_render_depth, 1, Portal.PORTAL_MAX_RENDER_DEPTH)
	left_portal.ensure_render_layers(render_depth)
	right_portal.ensure_render_layers(render_depth)
	_ensure_portal_viewports(left_portal, true, "Left", render_depth)
	_ensure_portal_viewports(right_portal, false, "Right", render_depth)
	_update_render_stack_textures(render_depth)


func _ensure_portal_viewports(
	portal: Portal,
	is_left: bool,
	label: String,
	render_depth: int
) -> void:
	var viewports: Array[SubViewport] = _left_viewports if is_left else _right_viewports
	var cameras: Array[Camera3D] = _left_cameras if is_left else _right_cameras
	viewports.resize(render_depth)
	cameras.resize(render_depth)
	viewports[0] = portal.viewport
	cameras[0] = portal.camera
	var shared_world := get_viewport().world_3d
	if viewports[0] != null:
		viewports[0].world_3d = shared_world
	if cameras[0] != null:
		cameras[0].current = true

	for depth in range(1, render_depth):
		if viewports[depth] != null and is_instance_valid(viewports[depth]):
			continue

		var viewport := SubViewport.new()
		viewport.name = "%sPortalViewportDepth%d" % [label, depth]
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		viewport.world_3d = shared_world
		portal.add_child(viewport)

		var camera := Camera3D.new()
		camera.name = "Camera3D"
		viewport.add_child(camera)
		camera.current = true

		viewports[depth] = viewport
		cameras[depth] = camera

	if is_left:
		_left_viewports = viewports
		_left_cameras = cameras
	else:
		_right_viewports = viewports
		_right_cameras = cameras


func _update_render_stack_textures(render_depth: int) -> void:
	if _left_viewports.size() < render_depth or _right_viewports.size() < render_depth:
		return

	for depth in range(render_depth):
		left_portal.set_render_texture(depth, _right_viewports[depth].get_texture())
		right_portal.set_render_texture(depth, _left_viewports[depth].get_texture())


func _sync_portal_viewport_sizes(render_depth: int) -> void:
	var visible_rect := get_viewport().get_visible_rect()
	var target_size := Vector2i(
		maxi(1, int(visible_rect.size.x * portal_render_scale)),
		maxi(1, int(visible_rect.size.y * portal_render_scale))
	)

	for depth in range(render_depth):
		_set_viewport_size(_left_viewports[depth], target_size)
		_set_viewport_size(_right_viewports[depth], target_size)


func _set_viewport_size(viewport: SubViewport, target_size: Vector2i) -> void:
	if viewport != null and viewport.size != target_size:
		viewport.size = target_size


func _set_portal_viewports_active(render_depth: int, active: bool) -> void:
	var update_mode := SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	for depth in range(render_depth):
		_set_viewport_update_mode(_left_viewports[depth], update_mode)
		_set_viewport_update_mode(_right_viewports[depth], update_mode)


func _set_viewport_update_mode(viewport: SubViewport, update_mode: int) -> void:
	if viewport != null and viewport.render_target_update_mode != update_mode:
		viewport.render_target_update_mode = update_mode


func _is_portal_visible_to_camera(camera: Camera3D, portal: Portal) -> bool:
	if portal == null or not portal.visible:
		return false

	var half_size := portal.get_bounds()
	if camera.global_position.distance_to(portal.global_transform.origin) < half_size.length() + 0.5:
		return true

	if camera.is_position_in_frustum(portal.global_transform.origin):
		return true

	var local_corners := [
		Vector3(-half_size.x, -half_size.y, 0.0),
		Vector3(half_size.x, -half_size.y, 0.0),
		Vector3(-half_size.x, half_size.y, 0.0),
		Vector3(half_size.x, half_size.y, 0.0),
	]
	for corner in local_corners:
		if camera.is_position_in_frustum(portal.to_global(corner)):
			return true

	return false


func _copy_camera_projection(source: Camera3D, target: Camera3D) -> void:
	target.projection = source.projection
	target.keep_aspect = source.keep_aspect
	target.fov = source.fov
	target.size = source.size
	target.frustum_offset = source.frustum_offset
	target.h_offset = source.h_offset
	target.v_offset = source.v_offset
	target.near = source.near
	target.far = source.far
	target.cull_mask = source.cull_mask


func _configure_portal_camera(
	target: Camera3D,
	source: Camera3D,
	camera_transform: Transform3D,
	scene_cull_mask: int,
	visible_portal_layer: int,
	exit_portal: Portal
) -> void:
	if target == null:
		return

	target.global_transform = camera_transform
	_copy_camera_projection(source, target)
	target.near = _get_portal_clip_near(source, camera_transform, exit_portal)
	target.cull_mask = scene_cull_mask | visible_portal_layer


func _get_portal_clip_near(source: Camera3D, camera_transform: Transform3D, exit_portal: Portal) -> float:
	var base_near := maxf(source.near, 0.01)
	if exit_portal == null:
		return base_near

	var forward := (-camera_transform.basis.z).normalized()
	var plane_normal := exit_portal.get_surface_normal()
	var denom := plane_normal.dot(forward)
	if absf(denom) < 0.001:
		return base_near

	var distance_to_plane := plane_normal.dot(exit_portal.global_transform.origin - camera_transform.origin) / denom
	if distance_to_plane <= base_near:
		return base_near

	var max_near := maxf(base_near, source.far - 0.01)
	return clampf(distance_to_plane + portal_clip_bias, base_near, max_near)


func _try_traverse(from_portal: Portal, to_portal: Portal) -> void:
	var probe_points := _player.get_portal_probe_points()
	if probe_points.is_empty():
		return

	if not _distance_initialized:
		_sync_probe_distance_buffers(probe_points)
		_distance_initialized = true
		return

	var is_from_left := (from_portal == left_portal)
	var previous_distances := _last_left_probe_distances if is_from_left else _last_right_probe_distances
	if previous_distances.size() != probe_points.size():
		_sync_probe_distance_buffers(probe_points)
		return

	var reentry_blocked := (from_portal == _reentry_block_portal)
	var crossed_with_any_probe := false

	for i in probe_points.size():
		var probe := probe_points[i]
		var prev_distance := previous_distances[i]
		var current_distance := from_portal.signed_distance_to_plane(probe)
		var crossed_plane := prev_distance > traversal_distance_threshold and current_distance <= traversal_distance_threshold
		var in_bounds := from_portal.is_point_within_portal(probe)
		if crossed_plane and in_bounds:
			crossed_with_any_probe = true
		previous_distances[i] = current_distance

	if crossed_with_any_probe and not reentry_blocked:
		_teleport_player(from_portal, to_portal)
		return

	if is_from_left:
		_last_left_probe_distances = previous_distances
	else:
		_last_right_probe_distances = previous_distances


func _teleport_player(from_portal: Portal, to_portal: Portal) -> void:
	var new_transform := _transform_through_portal(_player.global_transform, from_portal, to_portal)
	new_transform.origin += to_portal.get_surface_normal() * 0.04
	var transformed_velocity := _transform_direction_through_portal(_player.velocity, from_portal, to_portal)
	_player.teleport_via_portal(new_transform, transformed_velocity)
	_teleport_cooldown_left = portal_teleport_cooldown
	_reentry_block_portal = to_portal
	_sync_probe_distance_buffers(_player.get_portal_probe_points())
	print("PortalManager: player traversed from %s to %s vel=%s" % [from_portal.name, to_portal.name, transformed_velocity])


func _transform_through_portal(source: Transform3D, from_portal: Portal, to_portal: Portal) -> Transform3D:
	var local := from_portal.global_transform.affine_inverse() * source
	return to_portal.global_transform * PORTAL_FLIP * local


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

	var probe_pos := _player.get_portal_probe_point()
	_update_reentry_clear(probe_pos)
	_try_add_wall_exception(left_portal, left_surface_body, probe_pos)
	_try_add_wall_exception(right_portal, right_surface_body, probe_pos)


func _try_add_wall_exception(portal: Portal, wall_body: PhysicsBody3D, probe_pos: Vector3) -> void:
	if portal == null or wall_body == null:
		return
	if not is_instance_valid(wall_body):
		return

	var distance := portal.signed_distance_to_plane(probe_pos)
	var in_bounds := portal.is_point_within_portal(probe_pos)
	# Keep the wall collision disabled while the probe is inside the portal aperture
	# and close to the portal plane from either side. This prevents snap-back when
	# the player slows/stops while partially inside the portal.
	if in_bounds and abs(distance) < portal_entry_collision_window:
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


func _update_reentry_clear(probe_pos: Vector3) -> void:
	if _reentry_block_portal == null:
		return
	var dist := _reentry_block_portal.signed_distance_to_plane(probe_pos)
	if abs(dist) > portal_reentry_clear_distance or not _reentry_block_portal.is_point_within_portal(probe_pos):
		_reentry_block_portal = null


func _sync_probe_distance_buffers(probe_points: Array[Vector3]) -> void:
	_last_left_probe_distances.clear()
	_last_right_probe_distances.clear()
	if left_portal == null or right_portal == null:
		return
	for probe in probe_points:
		_last_left_probe_distances.append(left_portal.signed_distance_to_plane(probe))
		_last_right_probe_distances.append(right_portal.signed_distance_to_plane(probe))


func raycast_through_portals(
	origin: Vector3,
	direction: Vector3,
	max_distance: float,
	collision_mask: int,
	exclude: Array = [],
	max_hops: int = 4
) -> Dictionary:
	var current_origin := origin
	var current_direction := direction.normalized()
	var remaining_distance := max_distance
	var local_exclude := exclude.duplicate()
	var space := get_tree().root.world_3d.direct_space_state

	for _i in max_hops + 1:
		if remaining_distance <= 0.0:
			return {}

		var query := PhysicsRayQueryParameters3D.create(
			current_origin,
			current_origin + current_direction * remaining_distance
		)
		query.collide_with_areas = true
		query.collide_with_bodies = true
		query.collision_mask = collision_mask
		query.exclude = local_exclude

		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return {}

		var collider := hit.get("collider") as Node
		var hit_portal := _find_portal_from_collider(collider)
		if hit_portal == null:
			return hit

		var linked := _get_linked_portal(hit_portal)
		if linked == null:
			return {}

		var hit_pos: Vector3 = hit.get("position", current_origin)
		var traveled := current_origin.distance_to(hit_pos)
		remaining_distance -= traveled
		if remaining_distance <= 0.0:
			return {}

		current_origin = _transform_point_through_portal(hit_pos, hit_portal, linked) + linked.get_surface_normal() * 0.03
		current_direction = _transform_direction_through_portal(current_direction, hit_portal, linked).normalized()
		local_exclude.append(collider)

	return {}


func _find_portal_from_collider(node: Node) -> Portal:
	var current := node
	while current != null:
		if current == left_portal:
			return left_portal
		if current == right_portal:
			return right_portal
		current = current.get_parent()
	return null


func _get_linked_portal(portal: Portal) -> Portal:
	if portal == left_portal:
		return right_portal
	if portal == right_portal:
		return left_portal
	return null


func _transform_point_through_portal(point: Vector3, from_portal: Portal, to_portal: Portal) -> Vector3:
	var local_point := from_portal.global_transform.affine_inverse() * point
	return to_portal.global_transform * (PORTAL_FLIP * local_point)
