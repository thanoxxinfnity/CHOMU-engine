extends RefCounted

const Impl := preload("res://addons/chomu_systems/rendering/hlod.gd")

func run(t: Node) -> void:
	var hlod = Impl.new()
	hlod.position = Vector3(20.0, 3.0, -9.0)
	hlod.rotation.y = 0.4
	var nested: Node3D = Node3D.new()
	nested.position = Vector3(2.0, 1.0, -3.0)
	nested.rotation.y = 0.7
	nested.scale = Vector3(1.5, 2.0, 0.75)
	hlod.add_child(nested)
	var material_a: StandardMaterial3D = StandardMaterial3D.new()
	var material_b: StandardMaterial3D = StandardMaterial3D.new()
	var originals: Array[MeshInstance3D] = []
	var expected_count: int = 0
	var expected_vertices: Dictionary = {material_a: [], material_b: []}
	for index in range(3):
		var instance: MeshInstance3D = MeshInstance3D.new()
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(2.0, 2.0, 2.0)
		instance.mesh = box
		instance.position = Vector3(float(index) * 4.0, 0.0, 0.0)
		var material: Material = material_a if index < 2 else material_b
		if index == 0:
			instance.material_override = material
		else:
			instance.set_surface_override_material(0, material)
		nested.add_child(instance)
		originals.append(instance)
		var arrays: Array = box.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		expected_count += vertices.size()
		for vertex in vertices:
			expected_vertices[material].append(nested.transform * instance.transform * vertex)
	t.add_child(hlod)
	var proxy: MeshInstance3D = hlod.get_node("HLODProxy")
	t.check("F-16 merge vertex count and effective materials", hlod.get_proxy_vertex_count() == expected_count and proxy.mesh.get_surface_count() == 2, "%d merged vertices" % hlod.get_proxy_vertex_count())
	var transforms_match: bool = true
	for surface_index in range(proxy.mesh.get_surface_count()):
		var material: Material = proxy.mesh.surface_get_material(surface_index)
		var arrays: Array = proxy.mesh.surface_get_arrays(surface_index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var expected: Array = expected_vertices.get(material, [])
		transforms_match = transforms_match and vertices.size() == expected.size()
		for vertex in vertices:
			var found: bool = false
			for expected_vertex: Vector3 in expected:
				if vertex.is_equal_approx(expected_vertex):
					found = true
					break
			transforms_match = transforms_match and found
	t.check("F-16 nested geometry in HLOD local space", transforms_match, "translated, rotated and scaled descendants")
	hlod.update_lod(hlod.global_position)
	t.check("F-16 originals initially visible", hlod.level() == 0 and _originals_visible(originals, true) and not proxy.visible, "proxy hidden by default")
	hlod.update_lod(hlod.global_position + Vector3(100.0, 0.0, 0.0))
	t.check("F-16 middle distance uses proxy", hlod.level() == 1 and proxy.visible and _originals_visible(originals, false), "originals hidden")
	hlod.build_proxy()
	hlod.build_proxy()
	proxy = hlod.get_node("HLODProxy")
	t.check("F-16 rebuild excludes generated geometry", hlod.get_child_count() == 2 and hlod.get_proxy_vertex_count() == expected_count and hlod.level() == 1 and proxy.visible, "one proxy, stable vertices and active level")
	hlod.update_lod(hlod.global_position + Vector3(300.0, 0.0, 0.0))
	t.check("F-16 far distance without texture falls back", hlod.level() == 1 and proxy.visible, "proxy fallback")
	var image: Image = Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	hlod.impostor_texture = ImageTexture.create_from_image(image)
	var impostor: MeshInstance3D = hlod.get_node("HLODImpostor")
	var billboard: StandardMaterial3D = impostor.material_override as StandardMaterial3D
	hlod.update_lod(hlod.global_position)
	hlod.update_lod(hlod.global_position + Vector3(300.0, 0.0, 0.0))
	t.check("F-16 camera jump selects textured billboard", hlod.level() == 2 and impostor.visible and not proxy.visible and _originals_visible(originals, false) and impostor.mesh is QuadMesh and billboard.albedo_texture == hlod.impostor_texture and billboard.billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED and impostor.position.is_equal_approx(proxy.mesh.get_aabb().get_center()), "direct level 0 to 2 with camera-facing quad")
	hlod.update_lod(hlod.global_position + Vector3(195.0, 0.0, 0.0))
	var far_holds: bool = hlod.level() == 2
	hlod.update_lod(hlod.global_position + Vector3(189.0, 0.0, 0.0))
	far_holds = far_holds and hlod.level() == 1
	hlod.update_lod(hlod.global_position + Vector3(205.0, 0.0, 0.0))
	far_holds = far_holds and hlod.level() == 1
	hlod.update_lod(hlod.global_position + Vector3(211.0, 0.0, 0.0))
	t.check("F-16 impostor boundary hysteresis both ways", far_holds and hlod.level() == 2, "holds inside 190..210 and crosses outside")
	hlod.update_lod(hlod.global_position)
	var near_holds: bool = hlod.level() == 0
	hlod.update_lod(hlod.global_position + Vector3(51.0, 0.0, 0.0))
	near_holds = near_holds and hlod.level() == 0
	hlod.update_lod(hlod.global_position + Vector3(53.0, 0.0, 0.0))
	near_holds = near_holds and hlod.level() == 1
	hlod.update_lod(hlod.global_position + Vector3(49.0, 0.0, 0.0))
	near_holds = near_holds and hlod.level() == 1
	hlod.update_lod(hlod.global_position + Vector3(47.0, 0.0, 0.0))
	t.check("F-16 originals boundary hysteresis both ways", near_holds and hlod.level() == 0 and _originals_visible(originals, true), "direct 2 to 0 jump and 47.5..52.5 band")
	hlod.update_lod(hlod.global_position + Vector3(300.0, 0.0, 0.0))
	hlod.impostor_texture = null
	t.check("F-16 removing texture restores proxy immediately", hlod.level() == 1 and proxy.visible and not hlod.has_node("HLODImpostor"), "no invisible far representation")
	hlod.free()
	await t.physics_frames(1)

func _originals_visible(originals: Array[MeshInstance3D], expected: bool) -> bool:
	for instance in originals:
		if instance.visible != expected:
			return false
	return true
