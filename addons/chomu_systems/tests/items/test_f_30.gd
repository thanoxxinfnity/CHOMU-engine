extends RefCounted

const Impl := preload("res://addons/chomu_systems/tools/variant_tracer.gd")

func run(t: Node) -> void:
	var material_paths: Array[String] = []
	var cleanup_paths: Array[String] = []
	var materials: Array[Material] = []
	var shader := Shader.new()
	shader.code = "shader_type spatial; uniform float strength = 0.5; void fragment() { ALBEDO = vec3(strength); }"
	var shader_path := "user://f30_shader.tres"
	var saved: bool = ResourceSaver.save(shader, shader_path) == OK
	shader = load(shader_path) as Shader
	cleanup_paths.append(shader_path)
	for index in 3:
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter("strength", 0.25)
		var material_path := "user://f30_material_%d.tres" % index
		saved = ResourceSaver.save(material, material_path) == OK and saved
		material_paths.append(material_path)
		cleanup_paths.append(material_path)
		materials.append(load(material_path) as Material)
	t.check("F-30 saves fixture resources", saved, "Three material files and a shader in user://")

	var root := Node3D.new()
	t.add_child(root)
	var tracer := Impl.new()
	root.add_child(tracer)
	for index in 3:
		var instance := MeshInstance3D.new()
		instance.mesh = BoxMesh.new()
		instance.material_override = materials[0 if index == 0 else 1]
		root.add_child(instance)
	tracer.trace(root)
	var missing: Array[String] = tracer.unused(material_paths)
	t.check("F-30 traces two materials across three meshes", missing.size() == 1 and missing.has(material_paths[2]), "Only the third material is unused")

	var first_trace := "user://f30_first.json"
	var second_trace := "user://f30_second.json"
	cleanup_paths.append(first_trace)
	cleanup_paths.append(second_trace)
	tracer.save_trace(first_trace)
	var first_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(first_trace))
	var signature: Dictionary = JSON.parse_string(first_data[material_paths[0]][0])
	t.check("F-30 records shader path and parameter values", signature.get("shader") == shader_path and signature.get("parameters", {}).get("strength") == "0.25", "Signature persists shader identity and uniform values")

	var merged := Impl.new()
	root.add_child(merged)
	merged.load_trace([first_trace])
	t.check("F-30 round trip restores coverage", merged.unused(material_paths) == missing, "Saved JSON reloads")
	var extra := MeshInstance3D.new()
	extra.mesh = BoxMesh.new()
	extra.material_override = materials[2]
	root.add_child(extra)
	tracer.clear()
	tracer.trace(extra)
	tracer.save_trace(second_trace)
	merged.load_trace([first_trace, second_trace, second_trace])
	t.check("F-30 merges trace union", merged.unused(material_paths).is_empty(), "Both files contribute; repeated loads are safe")

	tracer.clear()
	var surface_instance := MeshInstance3D.new()
	var surface_mesh := BoxMesh.new()
	surface_mesh.material = materials[0]
	surface_instance.mesh = surface_mesh
	root.add_child(surface_instance)
	tracer.trace(surface_instance)
	var found_mesh_material: bool = not tracer.unused(material_paths).has(material_paths[0])
	surface_instance.set_surface_override_material(0, materials[1])
	tracer.clear()
	tracer.trace(surface_instance)
	t.check("F-30 traces mesh and surface overrides", found_mesh_material and tracer.unused(material_paths).has(material_paths[0]) and not tracer.unused(material_paths).has(material_paths[1]), "Surface override replaces the mesh default")

	var canvas := Polygon2D.new()
	var canvas_material := CanvasItemMaterial.new()
	var canvas_path := "user://f30_canvas.tres"
	ResourceSaver.save(canvas_material, canvas_path)
	cleanup_paths.append(canvas_path)
	canvas.material = load(canvas_path) as Material
	root.add_child(canvas)
	var geometry := Label3D.new()
	geometry.material_override = materials[2]
	root.add_child(geometry)
	tracer.clear()
	tracer.trace(canvas)
	tracer.trace(geometry)
	var mixed_paths: Array[String] = [canvas_path, material_paths[2]]
	t.check("F-30 handles canvas and non-mesh geometry", tracer.unused(mixed_paths).is_empty(), "CanvasItem.material and GeometryInstance3D.material_override")

	tracer.clear()
	tracer.trace(extra)
	(materials[2] as ShaderMaterial).set_shader_parameter("strength", 0.75)
	tracer.trace(extra)
	tracer.trace(extra)
	tracer.save_trace(second_trace)
	var variants: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(second_trace))
	var signatures: Array = variants[material_paths[2]]
	t.check("F-30 distinguishes values and deduplicates signatures", signatures.size() == 2 and signatures[0] != signatures[1], "Changing a uniform creates a second signature")

	var invalid_path := "user://f30_invalid.json"
	cleanup_paths.append(invalid_path)
	var invalid_file := FileAccess.open(invalid_path, FileAccess.WRITE)
	invalid_file.store_string('{"bad": 42, "also_bad": [false]}')
	invalid_file.close()
	merged.load_trace([invalid_path, "user://f30_missing.json", 42])
	invalid_file = FileAccess.open(invalid_path, FileAccess.WRITE)
	invalid_file.store_string("invalid JSON")
	invalid_file.close()
	merged.load_trace([invalid_path])
	var bad_paths: Array[String] = ["bad", "also_bad"]
	t.check("F-30 preserves coverage across skipped inputs", merged.unused(material_paths).is_empty() and merged.unused(bad_paths) == bad_paths, "Existing coverage stays intact and unsupported entries add no materials")
	merged.clear()
	merged.trace(null)
	t.check("F-30 clear resets accumulated coverage", merged.unused(material_paths) == material_paths, "Null roots are harmless")

	root.free()
	for cleanup_path in cleanup_paths:
		if FileAccess.file_exists(cleanup_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(cleanup_path))
