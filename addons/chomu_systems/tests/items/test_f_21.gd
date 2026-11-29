extends RefCounted

const Impl := preload("res://addons/chomu_systems/tools/cook_chain.gd")

func run(t: Node) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vertices := [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 0)]
	for vertex in vertices:
		st.add_vertex(vertex)
	st.add_index(0)
	st.add_index(1)
	st.add_index(2)
	st.add_index(0)
	st.add_index(1)
	st.add_index(2)
	st.add_index(3)
	st.add_index(3)
	st.add_index(2)
	var mesh: ArrayMesh = st.commit()
	t.check("F-21 cleanup removes degenerates", Impl.count_degenerate(mesh) == 1, "input has one zero-area triangle")
	var result: Dictionary = Impl.cook(mesh)
	var cooked: ArrayMesh = result["mesh"]
	t.check("F-21 triangle count", _triangle_count(cooked) == 1, "clean mesh has one unique triangle")
	t.check("F-21 collision type", result["collision"] is ConvexPolygonShape3D, "convex collision requested by default")
	var log: Array = result["log"]
	t.check("F-21 ordered cook log", log.size() == 5 and log[0]["step"] == "cleanup" and log[1]["step"] == "simplify/LOD" and log[2]["step"] == "uv2" and log[3]["step"] == "collision" and log[4]["step"] == "report", "all steps logged in order")
	t.check("F-21 no degenerate output", Impl.count_degenerate(cooked) == 0, "post-cook mesh is valid")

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
