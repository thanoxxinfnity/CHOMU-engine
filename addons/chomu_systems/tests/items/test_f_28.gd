extends RefCounted
const Impl := preload("res://addons/chomu_systems/tools/lod_builder.gd")

func run(t: Node) -> void:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 64
	sphere.rings = 32
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sphere.get_mesh_arrays())
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var original: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var clusters: Array = Impl.build_clusters(mesh, 64)
	var expected: Dictionary = _triangle_counts(original)
	var combined := PackedInt32Array()
	var bounded: bool = true
	var enclosed: bool = true
	for cluster: Dictionary in clusters:
		var indices: PackedInt32Array = cluster["indices"]
		var bounds: AABB = cluster["aabb"]
		bounded = bounded and indices.size() > 0 and indices.size() % 3 == 0 and indices.size() <= 64 * 3
		combined.append_array(indices)
		for vertex_index in indices:
			enclosed = enclosed and bounds.grow(0.00001).has_point(vertices[vertex_index])
	t.check("F-28 clusters cover each sphere triangle exactly once", _triangle_counts(combined) == expected, str(clusters.size()) + " clusters")
	t.check("F-28 cluster triangle limit", bounded and clusters.size() > 1)
	t.check("F-28 cluster AABBs enclose their geometry", enclosed)
	var lod_mesh: ArrayMesh = Impl.build_lods(mesh)
	t.check("F-28 LOD build preserves surface count", lod_mesh != null and lod_mesh.get_surface_count() == mesh.get_surface_count())
	var result_arrays: Array = lod_mesh.surface_get_arrays(0)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var result_normals: PackedVector3Array = result_arrays[Mesh.ARRAY_NORMAL]
	var normals_preserved: bool = normals.size() == result_normals.size()
	if normals_preserved:
		for vertex_index in normals.size():
			# Packed normal encoding may round differently on a second round trip.
			normals_preserved = normals_preserved and normals[vertex_index].distance_to(result_normals[vertex_index]) < 0.001
	t.check("F-28 base geometry and attributes preserved", result_arrays[Mesh.ARRAY_INDEX] == original and result_arrays[Mesh.ARRAY_VERTEX] == vertices and normals_preserved and result_arrays[Mesh.ARRAY_TEX_UV] == arrays[Mesh.ARRAY_TEX_UV])
	var surface: Dictionary = RenderingServer.mesh_get_surface(lod_mesh.get_rid(), 0)
	var lods: Array = surface.get("lods", [])
	var reduced: bool = true
	var index_width: int = 2 if vertices.size() <= 65536 else 4
	for lod: Dictionary in lods:
		var index_data: PackedByteArray = lod["index_data"]
		reduced = reduced and not index_data.is_empty() and index_data.size() < original.size() * index_width
	t.check("F-28 generated LODs reduce index counts", reduced, str(lods.size()) + " generated LODs")
	var known_lods := ArrayMesh.new()
	known_lods.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {1.0: PackedInt32Array([0, 1, 2])})
	t.check("F-28 LOD count reads actual surface data", Impl.lod_count(known_lods) == 2 and Impl.lod_count(mesh) == 1 and Impl.lod_count(lod_mesh) == lods.size() + 1)
	var empty := ArrayMesh.new()
	t.check("F-28 empty meshes", Impl.build_clusters(empty).is_empty() and Impl.lod_count(empty) == 0 and Impl.build_lods(empty).get_surface_count() == 0)
	var small_arrays: Array = []
	small_arrays.resize(Mesh.ARRAY_MAX)
	small_arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP, Vector3.ZERO, Vector3.UP, Vector3.BACK])
	var small := ArrayMesh.new()
	small.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, small_arrays)
	small.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, small_arrays)
	var small_clusters: Array = Impl.build_clusters(small, 0)
	var small_indices := PackedInt32Array()
	var single_triangles: bool = small_clusters.size() == 4
	for cluster: Dictionary in small_clusters:
		var indices: PackedInt32Array = cluster["indices"]
		single_triangles = single_triangles and indices.size() == 3
		small_indices.append_array(indices)
	t.check("F-28 non-indexed multiple surfaces and clamped limit", single_triangles and _triangle_counts(small_indices) == _triangle_counts(PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11])))
	var multi_lods: ArrayMesh = Impl.build_lods(small)
	t.check("F-28 LOD build handles multiple surfaces", multi_lods.get_surface_count() == 2)

func _triangle_counts(indices: PackedInt32Array) -> Dictionary:
	var counts: Dictionary = {}
	for offset in range(0, indices.size(), 3):
		var key: String = "%d,%d,%d" % [indices[offset], indices[offset + 1], indices[offset + 2]]
		counts[key] = int(counts.get(key, 0)) + 1
	return counts
