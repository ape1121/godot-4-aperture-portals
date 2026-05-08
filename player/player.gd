extends CharacterBody3D
class_name Player

@export var player_camera: PlayerCamera

@export_group("Movement")
@export_range(0.1, 30.0, 0.1) var walk_speed: float = 6.5
@export_range(0.1, 40.0, 0.1) var acceleration: float = 18.0
@export_range(0.1, 40.0, 0.1) var deceleration: float = 22.0
@export_range(0.1, 15.0, 0.1) var jump_velocity: float = 5.4
@export var gravity_scale: float = 1.0

@export_group("Interaction")
@export_range(0.5, 10.0, 0.1) var interact_distance: float = 3.0
@export_flags_3d_physics var interact_collision_mask: int = 1

@export_group("Portals")
@export_range(1.0, 200.0, 0.5) var portal_cast_distance: float = 80.0
@export_flags_3d_physics var portal_collision_mask: int = 1
@export var portal_debug_logs: bool = true

var _hovered_interactable: Interactable

func _ready() -> void:
	if player_camera == null:
		player_camera = get_node_or_null("Camera3D") as PlayerCamera

	if player_camera == null:
		push_error("Player requires a PlayerCamera reference.")
		return

	add_to_group("player")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player_camera.consume_mouse_motion(event.relative)
		return

	if event.is_action_pressed("ui_cancel"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	if event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT:
			if portal_debug_logs:
				print("Player: left click -> try open LEFT portal")
			_try_open_portal(true)
			return
		if mouse_event.button_index == MOUSE_BUTTON_RIGHT:
			if portal_debug_logs:
				print("Player: right click -> try open RIGHT portal")
			_try_open_portal(false)
			return


func _process(_delta: float) -> void:
	_update_hover_target()

	if Input.is_action_just_pressed("SwapCameraView"):
		player_camera.toggle_view_mode()

	if Input.is_action_just_pressed("Interact"):
		_try_interact()


func _physics_process(delta: float) -> void:
	_apply_gravity(delta)
	_handle_jump()
	_handle_movement(delta)
	move_and_slide()


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		return

	velocity += get_gravity() * gravity_scale * delta


func _handle_jump() -> void:
	if Input.is_action_just_pressed("Jump") and is_on_floor():
		velocity.y = jump_velocity


func _handle_movement(delta: float) -> void:
	var input_dir := Input.get_vector("MoveLeft", "MoveRight", "MoveForward", "MoveBack")
	var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)

	if input_dir.length_squared() > 0.0:
		var move_basis := player_camera.get_move_basis()
		var move_dir := (move_basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
		var target_velocity := move_dir * walk_speed
		horizontal_velocity = horizontal_velocity.move_toward(target_velocity, acceleration * delta)
	else:
		horizontal_velocity = horizontal_velocity.move_toward(Vector3.ZERO, deceleration * delta)

	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z


func _update_hover_target() -> void:
	if player_camera == null:
		_set_hovered_interactable(null)
		return

	var camera := player_camera.get_active_camera()
	if camera == null:
		_set_hovered_interactable(null)
		return

	var viewport := get_viewport()
	if viewport == null:
		_set_hovered_interactable(null)
		return

	var center := viewport.get_visible_rect().size * 0.5
	var origin := camera.project_ray_origin(center)
	var direction := camera.project_ray_normal(center)
	var hit := PortalManager.raycast_through_portals(
		origin,
		direction,
		interact_distance,
		interact_collision_mask,
		[self],
		4
	)
	if hit.is_empty():
		_set_hovered_interactable(null)
		return

	var collider := hit.get("collider") as Node
	var target := _find_interactable(collider)
	_set_hovered_interactable(target)


func _find_interactable(node: Node) -> Interactable:
	var current := node
	while current != null:
		if current is Interactable:
			return current as Interactable
		current = current.get_parent()
	return null


func _set_hovered_interactable(next_target: Interactable) -> void:
	if next_target == _hovered_interactable:
		return

	if _hovered_interactable != null:
		_hovered_interactable.on_hover_ended(self)

	_hovered_interactable = next_target

	if _hovered_interactable != null:
		_hovered_interactable.on_hover_started(self)


func _try_interact() -> void:
	if _hovered_interactable == null:
		return

	if not _hovered_interactable.can_interact(self):
		return

	_hovered_interactable.interact(self)


func _try_open_portal(is_left: bool) -> void:
	if player_camera == null:
		if portal_debug_logs:
			print("Player: portal open aborted, player_camera is null")
		return

	var camera := player_camera.get_active_camera()
	if camera == null:
		if portal_debug_logs:
			print("Player: portal open aborted, active camera is null")
		return

	var viewport := get_viewport()
	if viewport == null:
		if portal_debug_logs:
			print("Player: portal open aborted, viewport is null")
		return

	var center := viewport.get_visible_rect().size * 0.5
	var origin := camera.project_ray_origin(center)
	var direction := camera.project_ray_normal(center)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * portal_cast_distance)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.collision_mask = portal_collision_mask
	query.exclude = [self]

	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		if portal_debug_logs:
			print("Player: portal raycast missed. origin=%s dir=%s mask=%d dist=%.2f" % [
				origin, direction, portal_collision_mask, portal_cast_distance
			])
		return

	var hit_position: Vector3 = hit.get("position", Vector3.ZERO)
	var hit_normal: Vector3 = hit.get("normal", Vector3.UP)
	var collider := hit.get("collider") as Node
	if portal_debug_logs:
		print("Player: portal raycast hit %s at %s with normal %s" % [collider, hit_position, hit_normal])

	# Build a basis that is flush with the wall and faces outward (toward the shooter side).
	# Avoid post-placement Euler rotations, which break alignment on rotated walls.
	# Convention:
	# - Portal front/entry normal is -basis.z
	# - We want front normal to match hit_normal, so basis.z must be -hit_normal.
	var portal_z := -hit_normal.normalized()
	var up_hint := Vector3.UP
	if abs(portal_z.dot(up_hint)) > 0.98:
		up_hint = Vector3.FORWARD
	var portal_x := up_hint.cross(portal_z).normalized()
	var portal_y := portal_z.cross(portal_x).normalized()
	var portal_basis := Basis(portal_x, portal_y, portal_z).orthonormalized()
	var portal_transform := Transform3D(portal_basis, hit_position + hit_normal * 0.02)
	if portal_debug_logs:
		print("Player: sending portal transform to PortalManager (%s side)" % ["LEFT" if is_left else "RIGHT"])
	var wall_body := collider as PhysicsBody3D
	PortalManager.register_portal_surface(is_left, wall_body)
	PortalManager.open_portal(portal_transform, is_left)


func teleport_via_portal(new_transform: Transform3D, new_velocity: Vector3) -> void:
	global_transform = new_transform
	velocity = new_velocity
	if player_camera != null:
		player_camera.sync_after_teleport()


func get_portal_probe_point() -> Vector3:
	if player_camera != null:
		var camera := player_camera.get_active_camera()
		if camera != null:
			return camera.global_position
	return global_transform.origin + Vector3.UP * 1.2


func get_portal_probe_points() -> Array[Vector3]:
	var head := get_portal_probe_point()
	var feet := global_transform.origin + Vector3.UP * 0.4
	return [head, feet]
