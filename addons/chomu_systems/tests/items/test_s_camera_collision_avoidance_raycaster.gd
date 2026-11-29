extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/camera_collision_avoidance_raycaster.gd")

func run(t: Node) -> void:
	var solver := Impl.new()
	var focus := Vector3.ZERO
	var desired := Vector3(0.0, 0.0, 4.0)
	var wall := StaticBody3D.new()
	wall.position = Vector3(0.0, 0.0, 2.0)
	wall.collision_layer = 2
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 4.0, 0.2)
	collider.shape = box
	wall.add_child(collider)
	t.add_child(wall)
	await t.physics_frames(3)
	var space: PhysicsDirectSpaceState3D = t.get_world_3d().direct_space_state
	var clear: Vector3 = solver.solve(space, focus, desired, 0.016)
	t.check("S-26 mask filters wall", clear.is_equal_approx(desired), str(clear))
	solver.configure({"collision_mask": 2, "wall_margin": 0.1})
	var blocked: Vector3 = solver.solve(space, focus, desired, 0.0)
	t.check("S-26 immediate wall retraction", absf(blocked.z - 1.8) < 0.002 and blocked.x == 0.0 and blocked.y == 0.0, str(blocked))
	var excluded: Array[RID] = [wall.get_rid()]
	solver.reset()
	var ignored: Vector3 = solver.solve(space, focus, desired, 0.016, excluded)
	t.check("S-26 player RID exclusion", ignored.is_equal_approx(desired), str(ignored))
	# Re-block before removing the wall from the ray, so recovery starts at 1.8.
	solver.solve(space, focus, desired, 0.016)
	wall.position.x = 10.0
	await t.physics_frames(3)
	var before: float = solver.get_distance()
	var recovered: Vector3 = solver.solve(space, focus, desired, 0.1)
	var expected: float = lerpf(before, 4.0, 1.0 - exp(-8.0 * 0.1))
	t.check("S-26 smooth pull-back", recovered.z > before and recovered.z < 4.0 and absf(recovered.z - expected) < 0.0001, "%f -> %f" % [before, recovered.z])
	var snapshot: Dictionary = solver.save_state()
	var restored := Impl.new()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
	var loaded: bool = restored.load_state(decoded)
	var resumed: Vector3 = restored.solve(space, focus, desired, 0.1)
	var continued: Vector3 = solver.solve(space, focus, desired, 0.1)
	t.check("S-26 portable state continuation", loaded and resumed.is_equal_approx(continued), str(resumed))
	# Exponential recovery composes exactly across split time steps in clear space.
	var split := Impl.new()
	split.load_state(snapshot)
	split.solve(space, focus, desired, 0.04)
	var split_result: Vector3 = split.solve(space, focus, desired, 0.06)
	t.check("S-26 recovery timestep invariance", split_result.is_equal_approx(continued), str(split_result))
	var old_settings: Dictionary = solver.get_settings()
	var bad_state: Dictionary = solver.save_state()
	bad_state["distance"] = -1.0
	var invalid_config: bool = solver.configure({"wall_margin": -1.0})
	var invalid_state: bool = solver.load_state(bad_state)
	t.check("S-26 atomic invalid input rejection", not invalid_config and not invalid_state and solver.get_settings() == old_settings and is_equal_approx(solver.get_distance(), continued.z))
	# A narrow obstacle misses the center ray but intersects the footprint's side.
	wall.position = Vector3(0.2, 0.0, 2.0)
	box.size = Vector3(0.08, 0.08, 0.2)
	await t.physics_frames(3)
	solver.configure({"camera_radius": 0.0})
	solver.reset()
	var center_only: Vector3 = solver.solve(space, focus, desired, 0.016)
	solver.configure({"camera_radius": 0.2})
	var footprint: Vector3 = solver.solve(space, focus, desired, 0.0)
	t.check("S-26 footprint catches off-axis wall", center_only.is_equal_approx(desired) and absf(footprint.z - 1.8) < 0.002, str(footprint))
	# The vertical direction must produce a valid perpendicular sampling basis.
	wall.position = Vector3(0.0, 2.0, 0.0)
	box.size = Vector3(4.0, 0.2, 4.0)
	await t.physics_frames(3)
	solver.reset()
	var vertical: Vector3 = solver.solve(space, focus, Vector3(0.0, 4.0, 0.0), 0.016)
	var zero: Vector3 = solver.solve(space, focus, focus, 0.016)
	var inside: Vector3 = solver.solve(space, wall.position, wall.position + desired, 0.016)
	t.check("S-26 vertical zero and inside casts", absf(vertical.y - 1.8) < 0.002 and zero == focus and inside.is_equal_approx(wall.position), str(vertical))
	wall.free()
	# Areas are opt-in, independently from physical bodies.
	var area := Area3D.new()
	area.collision_layer = 2
	area.position = Vector3(0.0, 0.0, 2.0)
	var area_collider := CollisionShape3D.new()
	var area_box := BoxShape3D.new()
	area_box.size = Vector3(4.0, 4.0, 0.2)
	area_collider.shape = area_box
	area.add_child(area_collider)
	t.add_child(area)
	await t.physics_frames(3)
	solver.reset()
	var area_ignored: Vector3 = solver.solve(space, focus, desired, 0.016)
	solver.configure({"collide_with_bodies": false, "collide_with_areas": true})
	var area_hit: Vector3 = solver.solve(space, focus, desired, 0.0)
	t.check("S-26 area filtering", area_ignored.is_equal_approx(desired) and absf(area_hit.z - 1.8) < 0.002, str(area_hit))
	area.free()
