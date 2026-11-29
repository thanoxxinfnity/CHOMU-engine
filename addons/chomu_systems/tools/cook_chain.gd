extends RefCounted
class_name ChomuCookChain

const _DEFAULT_WELD_EPSILON: float = 0.0001

static func count_degenerate(mesh: ArrayMesh) -> int:
	var total: int = 0
	if mesh == null:
		return total
	for surface_index in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(surface_index) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays: Array = mesh.surface_get_arrays(surface_index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			for vertex_index in int(vertices.size() / 3):
				if _triangle_is_degenerate(vertices[vertex_index * 3], vertices[vertex_index * 3 + 1], vertices[vertex_index * 3 + 2]):
					total += 1
		else:
			for triangle_index in int(indices.size() / 3):
				var offset: int = triangle_index * 3
				var a: int = indices[offset]
				var b: int = indices[offset + 1]
				var c: int = indices[offset + 2]
				if a == b or b == c or a == c or _triangle_is_degenerate(vertices[a], vertices[b], vertices[c]):
					total += 1
	return total

static func cook(mesh: ArrayMesh, options: Dictionary = {}) -> Dictionary:
	var log: Array = []
	var cooked: ArrayMesh = mesh if mesh != null else ArrayMesh.new()
	var epsilon: float = float(options.get("weld_epsilon", _DEFAULT_WELD_EPSILON))
	var before_degenerate: int = count_degenerate(cooked)
	cooked = _cleanup(cooked, maxf(epsilon, 0.00000001))
	var after_degenerate: int = count_degenerate(cooked)
	_add_log(log, "cleanup", after_degenerate == 0, "welded vertices; removed %d degenerate/duplicate triangles" % (before_degenerate - after_degenerate))

	var simplified: ArrayMesh = _simplify(cooked)
	if simplified != null:
		cooked = simplified
	_add_log(log, "simplify/LOD", true, "ImporterMesh.generate_lods")

	var uv_ok: bool = false
	if cooked.has_method("lightmap_unwrap"):
		var unwrap_result: int = cooked.lightmap_unwrap(Transform3D.IDENTITY, float(options.get("texel_scale", 1.0)))
		uv_ok = unwrap_result == OK
	_add_log(log, "uv2", uv_ok, "lightmap_unwrap" if uv_ok else "lightmap_unwrap unavailable or failed")

	var collision: Shape3D = null
	var collision_mode: String = str(options.get("collision", "convex"))
	if collision_mode == "static" or collision_mode == "trimesh":
		collision = cooked.create_trimesh_shape()
	else:
		collision = cooked.create_convex_shape()
	_add_log(log, "collision", collision != null, collision_mode)
	_add_log(log, "report", true, "surfaces=%d triangles=%d" % [_triangle_surface_count(cooked), _triangle_count(cooked)])
	return {"mesh": cooked, "collision": collision, "log": log}

static func _add_log(log: Array, step: String, ok: bool, info: String) -> void:
	log.append({"step": step, "ok": ok, "info": info})

static func _triangle_is_degenerate(a: Vector3, b: Vector3, c: Vector3) -> bool:
	return a == b or b == c or a == c or (b - a).cross(c - a).length_squared() <= 0.000000000001

static func _cleanup(mesh: ArrayMesh, epsilon: float) -> ArrayMesh:
	var output := ArrayMesh.new()
	for surface_index in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface_index)
		if mesh.surface_get_primitive_type(surface_index) != Mesh.PRIMITIVE_TRIANGLES:
			output.add_surface_from_arrays(mesh.surface_get_primitive_type(surface_index), arrays)
			continue
		var source_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var source_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var vertices := PackedVector3Array()
		var remap := PackedInt32Array()
		for source_vertex in source_vertices:
			var found: int = -1
			for existing_index in vertices.size():
				if vertices[existing_index].distance_squared_to(source_vertex) <= epsilon * epsilon:
					found = existing_index
					break
			if found < 0:
				found = vertices.size()
				vertices.append(source_vertex)
			remap.append(found)
		var source_triangles := PackedInt32Array()
		if source_indices.is_empty():
			for vertex_index in source_vertices.size():
				source_triangles.append(vertex_index)
		else:
			source_triangles = source_indices
		var clean_indices := PackedInt32Array()
		var seen: Dictionary = {}
		for triangle_index in int(source_triangles.size() / 3):
			var offset: int = triangle_index * 3
			var a: int = remap[source_triangles[offset]]
			var b: int = remap[source_triangles[offset + 1]]
			var c: int = remap[source_triangles[offset + 2]]
			if _triangle_is_degenerate(vertices[a], vertices[b], vertices[c]):
				continue
			var key: String = "%d:%d:%d" % [mini(a, mini(b, c)), maxi(a, maxi(b, c)), a + b + c - mini(a, mini(b, c)) - maxi(a, maxi(b, c))]
			if seen.has(key):
				continue
			seen[key] = true
			clean_indices.append(a)
			clean_indices.append(b)
			clean_indices.append(c)
		if clean_indices.is_empty():
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for vertex in vertices:
			st.add_vertex(vertex)
		for index_value in clean_indices:
			st.add_index(index_value)
		st.generate_normals()
		var rebuilt: ArrayMesh = st.commit(output)
		if rebuilt == null:
			continue
		var material: Material = mesh.surface_get_material(surface_index)
		if material != null and output.get_surface_count() > 0:
			output.surface_set_material(output.get_surface_count() - 1, material)
	return output

static func _simplify(mesh: ArrayMesh) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() == 0:
		return mesh
	var importer := ImporterMesh.new()
	for surface_index in mesh.get_surface_count():
		importer.add_surface(mesh.surface_get_primitive_type(surface_index), mesh.surface_get_arrays(surface_index), mesh.surface_get_blend_shape_arrays(surface_index), {}, mesh.surface_get_material(surface_index), mesh.surface_get_name(surface_index), mesh.surface_get_format(surface_index))
	importer.generate_lods(25.0, 60.0, [])
	return importer.get_mesh()

static func _triangle_surface_count(mesh: ArrayMesh) -> int:
	var count: int = 0
	for surface_index in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(surface_index) == Mesh.PRIMITIVE_TRIANGLES:
			count += 1
	return count

static func _triangle_count(mesh: ArrayMesh) -> int:
	var count: int = 0
	for surface_index in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(surface_index) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays: Array = mesh.surface_get_arrays(surface_index)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		count += int((indices.size() if not indices.is_empty() else vertices.size()) / 3)
	return count
