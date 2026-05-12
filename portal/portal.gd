extends Node3D
class_name Portal

const PORTAL_RENDER_LAYER_START := 16
const PORTAL_MAX_RENDER_DEPTH := 4

@export var mesh : MeshInstance3D
@export var viewport : SubViewport
@export var camera : Camera3D
@export_range(0.1, 10.0, 0.1) var traversal_padding: float = 0.35
@export_range(0.01, 2.0, 0.01) var traversal_depth: float = 0.75

var _render_meshes: Array[MeshInstance3D] = []

func _ready() -> void:
	_make_material_unique_per_instance()
	ensure_render_layers(1)
	if viewport != null:
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	print("Portal ready: node=%s viewport_id=%d camera_id=%d" % [
		name,
		viewport.get_instance_id() if viewport != null else -1,
		camera.get_instance_id() if camera != null else -1
	])


static func get_render_layer_mask(depth: int) -> int:
	return 1 << (PORTAL_RENDER_LAYER_START + depth)


static func get_all_render_layers_mask(depth_count: int = PORTAL_MAX_RENDER_DEPTH) -> int:
	var mask := 0
	for depth in range(clampi(depth_count, 1, PORTAL_MAX_RENDER_DEPTH)):
		mask = mask | get_render_layer_mask(depth)
	return mask


func ensure_render_layers(depth_count: int) -> void:
	if mesh == null or mesh.mesh == null:
		return

	depth_count = clampi(depth_count, 1, PORTAL_MAX_RENDER_DEPTH)
	if _render_meshes.is_empty():
		_render_meshes.append(mesh)

	while _render_meshes.size() < depth_count:
		var depth := _render_meshes.size()
		var render_mesh := MeshInstance3D.new()
		render_mesh.name = "PortalMeshDepth%d" % depth
		render_mesh.mesh = mesh.mesh
		render_mesh.transform = mesh.transform
		render_mesh.material_override = _duplicate_portal_material()
		add_child(render_mesh)
		_render_meshes.append(render_mesh)

	for depth in _render_meshes.size():
		var render_mesh := _render_meshes[depth]
		render_mesh.visible = depth < depth_count
		render_mesh.layers = get_render_layer_mask(depth) if depth < depth_count else 0


func set_render_texture(depth: int, texture: Texture2D) -> void:
	if depth < 0 or depth >= _render_meshes.size():
		return

	var portal_material := _render_meshes[depth].material_override as ShaderMaterial
	if portal_material == null:
		return

	portal_material.set_shader_parameter("portal_tex", texture)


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


func _duplicate_portal_material() -> Material:
	var base_material := mesh.material_override
	if base_material == null and mesh.mesh != null:
		base_material = mesh.mesh.surface_get_material(0)
	if base_material == null:
		return null
	return base_material.duplicate(true)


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
