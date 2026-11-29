extends Node3D
class_name ChomuHLOD

## Partial HLOD: CPU mesh merge and an optional supplied billboard texture.
## Octahedral texture baking requires a separate GPU cook step.
@export var hlod_distance: float = 50.0
@export var impostor_distance: float = 200.0
@export var impostor_texture: Texture2D:
	set(value):
		impostor_texture = value
		if is_node_ready():
			_build_impostor()

const HYSTERESIS: float = 0.05

var _originals: Array[MeshInstance3D] = []
var _proxy: MeshInstance3D
var _impostor: MeshInstance3D
var _current_level: int = 0
var _last_distance: float = -1.0

func _ready() -> void:
	build_proxy()

## Recollect descendants and rebuild generated geometry, retaining the active LOD.
func build_proxy() -> void:
	_build_proxy()
	_build_impostor()
	_set_visibility(_current_level)

func _collect_originals() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for child in get_children():
		_collect_recursive(child, result)
	return result

func _collect_recursive(node: Node, out: Array[MeshInstance3D]) -> void:
	if node == _proxy or node == _impostor:
		return
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		_collect_recursive(child, out)

func _build_proxy() -> void:
	_originals = _collect_originals()
	if is_instance_valid(_proxy):
		remove_child(_proxy)
		_proxy.free()
		_proxy = null
	var tools_by_material: Dictionary = {}
	for instance in _originals:
		var source_mesh: Mesh = instance.mesh
		if source_mesh == null:
			continue
		# Compose local transforms so explicit builds also work outside the tree.
		var xform: Transform3D = instance.transform
		var ancestor: Node = instance.get_parent()
		while ancestor != null and ancestor != self:
			if ancestor is Node3D:
				xform = ancestor.transform * xform
			ancestor = ancestor.get_parent()
		if is_inside_tree():
			xform = global_transform.affine_inverse() * instance.global_transform
		for surface_index in range(source_mesh.get_surface_count()):
			var material: Material = instance.get_active_material(surface_index)
			if not tools_by_material.has(material):
				var surface_tool: SurfaceTool = SurfaceTool.new()
				surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
				surface_tool.set_material(material)
				tools_by_material[material] = surface_tool
			var surface_tool: SurfaceTool = tools_by_material[material]
			surface_tool.append_from(source_mesh, surface_index, xform)
	var proxy_mesh: ArrayMesh = ArrayMesh.new()
	for material in tools_by_material:
		var surface_tool: SurfaceTool = tools_by_material[material]
		surface_tool.commit(proxy_mesh)
	_proxy = MeshInstance3D.new()
	_proxy.name = "HLODProxy"
	_proxy.mesh = proxy_mesh
	_proxy.visible = false
	add_child(_proxy)

func _build_impostor() -> void:
	if is_instance_valid(_impostor):
		remove_child(_impostor)
		_impostor.free()
		_impostor = null
	if impostor_texture != null:
		var bounds: AABB = AABB(Vector3.ZERO, Vector3.ONE)
		if is_instance_valid(_proxy) and _proxy.mesh.get_surface_count() > 0:
			bounds = _proxy.mesh.get_aabb()
		var quad: QuadMesh = QuadMesh.new()
		quad.size = Vector2(maxf(maxf(bounds.size.x, bounds.size.z), 0.001), maxf(bounds.size.y, 0.001))
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		material.albedo_texture = impostor_texture
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_impostor = MeshInstance3D.new()
		_impostor.name = "HLODImpostor"
		_impostor.mesh = quad
		_impostor.position = bounds.get_center()
		_impostor.material_override = material
		_impostor.visible = false
		add_child(_impostor)
	elif _current_level == 2:
		_current_level = 1
	_set_visibility(_current_level)

## camera_pos is in world space. Both boundaries have a 5% hysteresis band.
func update_lod(camera_pos: Vector3) -> void:
	var distance: float = global_position.distance_to(camera_pos)
	var near_boundary: float = hlod_distance
	var far_boundary: float = maxf(impostor_distance, hlod_distance)
	if _last_distance >= 0.0:
		near_boundary *= 1.0 + HYSTERESIS if _current_level == 0 else 1.0 - HYSTERESIS
		far_boundary *= 1.0 - HYSTERESIS if _current_level == 2 else 1.0 + HYSTERESIS
	if distance < near_boundary:
		_current_level = 0
	elif distance >= far_boundary and is_instance_valid(_impostor):
		_current_level = 2
	else:
		_current_level = 1
	_set_visibility(_current_level)
	_last_distance = distance

func _set_visibility(lod_level: int) -> void:
	for instance in _originals:
		if is_instance_valid(instance):
			instance.visible = lod_level == 0
	if is_instance_valid(_proxy):
		_proxy.visible = lod_level == 1
	if is_instance_valid(_impostor):
		_impostor.visible = lod_level == 2

func level() -> int:
	return _current_level

func get_proxy_vertex_count() -> int:
	if not is_instance_valid(_proxy) or _proxy.mesh == null:
		return 0
	var total: int = 0
	for surface_index in range(_proxy.mesh.get_surface_count()):
		var arrays: Array = _proxy.mesh.surface_get_arrays(surface_index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		total += vertices.size()
	return total
