extends Node3D
class_name Portal

@export var mesh : MeshInstance3D
@export var viewport : SubViewport
@export var camera : Camera3D
@export_range(0.1, 10.0, 0.1) var traversal_padding: float = 0.35
@export_range(0.01, 2.0, 0.01) var traversal_depth: float = 0.75

func _ready() -> void:
	_make_material_unique_per_instance()
	if viewport != null:
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	print("Portal ready: node=%s viewport_id=%d camera_id=%d" % [
		name,
		viewport.get_instance_id() if viewport != null else -1,
		camera.get_instance_id() if camera != null else -1
	])


func _make_material_unique_per_instance() -> void:
	if mesh == null or mesh.mesh == null:
		return

	var base_material := mesh.material_override
	if base_material == null:
		base_material = mesh.mesh.surface_get_material(0)
	if base_material == null:
		return

	var unique_material := base_material.duplicate(true)
	mesh.material_override = unique_material
	print("Portal: assigned unique material_id=%d to %s" % [
		unique_material.get_instance_id(),
		name
	])


func get_surface_normal() -> Vector3:
	# Front side of the portal surface (the side the player enters from).
	return (-global_transform.basis.z).normalized()


func get_bounds() -> Vector2:
	if mesh == null or mesh.mesh == null:
		return Vector2(0.5, 1.0)
	var aabb := mesh.mesh.get_aabb()
	return Vector2(abs(aabb.size.x) * 0.5, abs(aabb.size.y) * 0.5)


func is_point_within_portal(point: Vector3, padding: float = traversal_padding) -> bool:
	var local := to_local(point)
	var half_size := get_bounds()
	if abs(local.x) > half_size.x + padding:
		return false
	if abs(local.y) > half_size.y + padding:
		return false
	if abs(local.z) > traversal_depth:
		return false
	return true


func signed_distance_to_plane(point: Vector3) -> float:
	var normal := get_surface_normal()
	return normal.dot(point - global_transform.origin)


func link_portal(other: Portal) -> void:
	if camera == null:
		push_error("Portal: camera is null, cannot link portal.")
		return
	if mesh == null:
		push_error("Portal: mesh is null, cannot link portal.")
		return
	if mesh.mesh == null:
		push_error("Portal: mesh.mesh is null, cannot link portal.")
		return
	var portal_material := mesh.material_override
	if portal_material == null:
		portal_material = mesh.mesh.surface_get_material(0)
	if portal_material == null:
		push_error("Portal: mesh material is null, cannot assign portal texture.")
		return
	if other == null or other.viewport == null:
		push_error("Portal: other portal or its viewport is null, cannot link.")
		return

	portal_material.set_shader_parameter("portal_tex", other.viewport.get_texture())
	print("Portal: linked texture from viewport_id=%d to material_id=%d on %s" % [
		other.viewport.get_instance_id(),
		portal_material.get_instance_id(),
		name
	])
