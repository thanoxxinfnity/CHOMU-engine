extends Node
class_name ChomuVariantTracer

## Playtest resource coverage, not Godot's internal GPU shader variant cache.
## Saved traces map material paths to arrays of shader/parameter signatures.
var _traced_variants: Dictionary = {}

## Accumulates materials in this subtree, including the root itself.
func trace(root: Node) -> void:
	if not is_instance_valid(root):
		return
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is GeometryInstance3D:
			var geometry := current as GeometryInstance3D
			_record_material(geometry.material_override)
			_record_material(geometry.material_overlay)
			if geometry is MeshInstance3D:
				var instance := geometry as MeshInstance3D
				if instance.mesh != null:
					for surface_index in instance.mesh.get_surface_count():
						_record_material(instance.get_active_material(surface_index))
		elif current is CanvasItem:
			_record_material((current as CanvasItem).material)
		for child in current.get_children():
			stack.append(child)

func _record_material(material: Material) -> void:
	# A next_pass chain can share materials; guard against cycles.
	var visited: Dictionary = {}
	while material != null and not visited.has(material):
		visited[material] = true
		var material_path: String = material.resource_path
		if not material_path.is_empty():
			if not _traced_variants.has(material_path):
				_traced_variants[material_path] = {}
			_traced_variants[material_path][_signature(material)] = true
		material = material.next_pass

func _signature(material: Material) -> String:
	if not material is ShaderMaterial:
		return "default"
	var shader_material := material as ShaderMaterial
	var shader: Shader = shader_material.shader
	var shader_path: String = shader.resource_path if shader != null else ""
	var parameter_names: Array[String] = []
	for property in shader_material.get_property_list():
		var property_name: String = property["name"]
		if property_name.begins_with("shader_parameter/"):
			parameter_names.append(property_name.trim_prefix("shader_parameter/"))
	parameter_names.sort()
	var parameters: Dictionary = {}
	for parameter_name in parameter_names:
		var value: Variant = shader_material.get_shader_parameter(parameter_name)
		# Resource paths survive reloading traces; var_to_str preserves scalar types
		# and supports vectors, colors, matrices and packed arrays beyond JSON types.
		parameters[parameter_name] = value.resource_path if value is Resource and not value.resource_path.is_empty() else var_to_str(value)
	return JSON.stringify({"shader": shader_path, "parameters": parameters})

func save_trace(path: String) -> void:
	var data: Dictionary = {}
	var material_paths: Array = _traced_variants.keys()
	material_paths.sort()
	for material_path in material_paths:
		var signatures: Array = _traced_variants[material_path].keys()
		signatures.sort()
		data[material_path] = signatures
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data))
		file.close()

## Unions traces with current coverage. Legacy arrays of signatures still load.
func load_trace(paths: Array) -> void:
	for path in paths:
		if not path is String or not FileAccess.file_exists(path):
			continue
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			continue
		var parser := JSON.new()
		var result: Error = parser.parse(file.get_as_text())
		file.close()
		if result != OK or not parser.data is Dictionary:
			continue
		var data: Dictionary = parser.data
		for material_path in data:
			if not material_path is String or material_path.is_empty() or not data[material_path] is Array:
				continue
			for signature in data[material_path]:
				if not signature is String:
					continue
				if not _traced_variants.has(material_path):
					_traced_variants[material_path] = {}
				_traced_variants[material_path][signature] = true

## Candidates absent from coverage; input order is preserved.
func unused(all_material_paths: Array[String]) -> Array[String]:
	var unused_paths: Array[String] = []
	for material_path in all_material_paths:
		if not _traced_variants.has(material_path):
			unused_paths.append(material_path)
	return unused_paths

func clear() -> void:
	_traced_variants.clear()
