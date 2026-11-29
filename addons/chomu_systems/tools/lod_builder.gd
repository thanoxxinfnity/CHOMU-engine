extends RefCounted
class_name ChomuLODBuilder
## Built-in meshoptimizer LOD generation and spatial median triangle clusters.
## No custom attribute weights or SAH cost evaluation are applied.

static func build_lods(mesh: ArrayMesh, normal_merge_angle: float = 25.0) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() == 0:
		return ArrayMesh.new()
	var importer := ImporterMesh.new()
	importer.set_blend_shape_mode(mesh.get_blend_shape_mode())
	for blend_index in mesh.get_blend_shape_count():
		importer.add_blend_shape(mesh.get_blend_shape_name(blend_index))
	for surface_index in mesh.get_surface_count():
		importer.add_surface(
			mesh.surface_get_primitive_type(surface_index),
			mesh.surface_get_arrays(surface_index),
			mesh.surface_get_blend_shape_arrays(surface_index), {},
			mesh.surface_get_material(surface_index), mesh.surface_get_name(surface_index),
			mesh.surface_get_format(surface_index))
	importer.generate_lods(normal_merge_angle, 60.0, [])
	return importer.get_mesh()

## Maximum level count across surfaces, including the base level; empty = 0.
static func lod_count(mesh: ArrayMesh) -> int:
	var levels: int = 0
	if mesh == null:
		return levels
	for surface_index in mesh.get_surface_count():
		var surface: Dictionary = RenderingServer.mesh_get_surface(mesh.get_rid(), surface_index)
		var lods: Array = surface.get("lods", [])
		levels = maxi(levels, 1 + lods.size())
	return levels

## Triangle surfaces only. Indices address vertices concatenated in surface order.
## Non-indexed surfaces are supported; invalid max_tris is clamped to one.
static func build_clusters(mesh: ArrayMesh, max_tris: int = 64) -> Array:
	var clusters: Array = []
	if mesh == null:
		return clusters
	var vertices := PackedVector3Array()
	var triangles: Array = []
	for surface_index in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface_index)
		var surface_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var vertex_offset: int = vertices.size()
		vertices.append_array(surface_vertices)
		if mesh.surface_get_primitive_type(surface_index) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			for vertex_index in surface_vertices.size():
				indices.append(vertex_index)
		for triangle_index in int(indices.size() / 3):
			var offset: int = triangle_index * 3
			triangles.append(PackedInt32Array([
				indices[offset] + vertex_offset,
				indices[offset + 1] + vertex_offset,
				indices[offset + 2] + vertex_offset]))
	_split_clusters(triangles, vertices, maxi(1, max_tris), clusters)
	return clusters

static func _centroid(triangle: PackedInt32Array, vertices: PackedVector3Array) -> Vector3:
	return (vertices[triangle[0]] + vertices[triangle[1]] + vertices[triangle[2]]) / 3.0

static func _split_clusters(triangles: Array, vertices: PackedVector3Array, limit: int, clusters: Array) -> void:
	if triangles.is_empty():
		return
	if triangles.size() <= limit:
		var indices := PackedInt32Array()
		var bounds := AABB(vertices[triangles[0][0]], Vector3.ZERO)
		for triangle: PackedInt32Array in triangles:
			indices.append_array(triangle)
			for vertex_index in triangle:
				bounds = bounds.expand(vertices[vertex_index])
		clusters.append({"indices": indices, "aabb": bounds})
		return
	var centroid_bounds := AABB(_centroid(triangles[0], vertices), Vector3.ZERO)
	for triangle: PackedInt32Array in triangles:
		centroid_bounds = centroid_bounds.expand(_centroid(triangle, vertices))
	var axis: int = centroid_bounds.get_longest_axis_index()
	triangles.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool:
		return _centroid(a, vertices)[axis] < _centroid(b, vertices)[axis])
	var midpoint: int = int(triangles.size() / 2)
	_split_clusters(triangles.slice(0, midpoint), vertices, limit, clusters)
	_split_clusters(triangles.slice(midpoint), vertices, limit, clusters)
