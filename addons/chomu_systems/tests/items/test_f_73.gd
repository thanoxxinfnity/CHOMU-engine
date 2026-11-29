extends RefCounted
const Impl := preload("res://addons/chomu_systems/terrain/clipmap_terrain.gd")


func run(t: Node) -> void:
	var terrain := Impl.new()
	var source: Image = Image.create(129, 129, false, Image.FORMAT_RF)
	for row in 129:
		for column in 129:
			source.set_pixel(column, row, Color(float(column) * 0.01 + float(row) * 0.02, 0.0, 0.0))
	terrain.heightmap = source
	terrain.height_scale = 10.0
	t.add_child(terrain)
	var expected: float = 12.25 * 0.1 + 17.75 * 0.2
	t.check("F-73 bilinear RF heights", absf(terrain.height_at(12.25, 17.75) - expected) < 0.0001, "Fractional samples on an asymmetric slope")
	t.check("F-73 heightmap boundary clamping", absf(terrain.height_at(-5.0, 200.0) - 25.6) < 0.0001)
	var geometry_ok: bool = terrain.level_meshes.size() == 4
	var previous_extent: float = 0.0
	for level_index in terrain.level_meshes.size():
		var mesh: ArrayMesh = terrain.level_meshes[level_index].mesh as ArrayMesh
		var extent: float = mesh.get_aabb().size.x
		var arrays: Array = mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		geometry_ok = geometry_ok and vertices.size() == 32 * 32 and extent > previous_extent
		geometry_ok = geometry_ok and is_equal_approx(extent, 31.0 * pow(2.0, level_index))
		if level_index > 0:
			geometry_ok = geometry_ok and indices.size() < 31 * 31 * 6
		previous_extent = extent
	t.check("F-73 four expanding clipmap meshes", geometry_ok, "32 vertices per side, hollow outer levels, doubled spacing")
	var initial_rebuilds: int = terrain.rebuild_count
	var initial_collision: int = terrain.collision_rebuild_count
	var first_mesh: Mesh = terrain.level_meshes[0].mesh
	terrain.update_center(Vector3(0.2, 100.0, 0.2))
	t.check("F-73 unchanged snapped centers reuse meshes", terrain.rebuild_count == initial_rebuilds and terrain.collision_rebuild_count == initial_collision and terrain.level_meshes[0].mesh == first_mesh)
	terrain.update_center(Vector3(1.1, 0.0, 0.0))
	t.check("F-73 only moved levels rebuild", terrain.rebuild_count == initial_rebuilds + 2 and terrain.level_rebuilds[2] == 1 and terrain.level_rebuilds[3] == 1 and terrain.collision_rebuild_count == initial_collision + 1)
	var before_far: int = terrain.rebuild_count
	terrain.update_center(Vector3(48.0, 0.0, 48.0))
	t.check("F-73 distant center rebuilds every level", terrain.rebuild_count == before_far + 4 and terrain.collision_body.position == Vector3(48.0, 0.0, 48.0))
	await t.physics_frames(3)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(50.25, 100.0, 45.75), Vector3(50.25, -100.0, 45.75))
	var hit: Dictionary = t.get_world_3d().direct_space_state.intersect_ray(query)
	var ray_ok: bool = false
	if not hit.is_empty():
		var point: Vector3 = hit["position"]
		ray_ok = hit["collider"] == terrain.collision_body and absf(point.y - terrain.height_at(point.x, point.z)) < 0.001
	t.check("F-73 ray hits refreshed heightfield", ray_ok, "Physics height agrees with bilinear slope after moving")
	terrain.queue_free()
	await t.get_tree().process_frame
	var l8_terrain := Impl.new()
	var l8: Image = Image.create(2, 2, false, Image.FORMAT_L8)
	l8.set_pixel(0, 0, Color.BLACK)
	l8.set_pixel(1, 0, Color.WHITE)
	l8.set_pixel(0, 1, Color.BLACK)
	l8.set_pixel(1, 1, Color.WHITE)
	l8_terrain.heightmap = l8
	l8_terrain.height_scale = 4.0
	t.check("F-73 L8 interpolation", absf(l8_terrain.height_at(0.25, 0.5) - 1.0) < 0.0001)
	l8_terrain.free()
