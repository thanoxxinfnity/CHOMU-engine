extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/explosion_impulse_wave_calculator.gd")

func _body(t: Node, position: Vector3, body_mass: float = 1.0, layer: int = 1) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.mass = body_mass
	body.gravity_scale = 0.0
	body.linear_damp = 0.0
	body.angular_damp = 0.0
	body.collision_layer = layer
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.1
	collider.shape = sphere
	body.add_child(collider)
	t.add_child(body)
	body.global_position = position
	return body

func run(t: Node) -> void:
	var calculator := Impl.new()
	calculator.configure({"radius": 10.0, "strength": 20.0})
	t.check("S-28 radial direction and linear falloff", calculator.calculate_impulse(Vector3(1, 2, 3), Vector3(4, 6, 3)).is_equal_approx(Vector3(6, 8, 0)), "3-4-5 offset receives half strength")
	t.check("S-28 boundary and invalid input", calculator.calculate_impulse(Vector3.ZERO, Vector3(10, 0, 0)) == Vector3.ZERO and calculator.calculate_impulse(Vector3.ZERO, Vector3(20, 0, 0)) == Vector3.ZERO and calculator.calculate_impulse(Vector3(INF, 0, 0), Vector3.ZERO) == Vector3.ZERO)
	calculator.configure({"inner_radius": 2.0, "falloff_power": 2.0})
	t.check("S-28 core and shaped falloff", calculator.calculate_impulse(Vector3.ZERO, Vector3.ZERO) == Vector3.UP * 20.0 and calculator.calculate_impulse(Vector3.ZERO, Vector3(2, 0, 0)) == Vector3.RIGHT * 20.0 and calculator.calculate_impulse(Vector3.ZERO, Vector3(6, 0, 0)).is_equal_approx(Vector3.RIGHT * 5.0))
	var batch: PackedVector3Array = calculator.calculate_impulses(Vector3.ZERO, PackedVector3Array([Vector3(6, 0, 0), Vector3(0, -6, 0), Vector3(11, 0, 0)]))
	t.check("S-28 compact ordered batch", batch.size() == 3 and batch[0].is_equal_approx(Vector3(5, 0, 0)) and batch[1].is_equal_approx(Vector3(0, -5, 0)) and batch[2] == Vector3.ZERO)
	var saved: Dictionary = calculator.save_state()
	var invalid_rejected: bool = not calculator.configure({"radius": 1.0, "strength": 99.0}) and not calculator.configure({"strength": NAN}) and not calculator.configure({"typo": 1}) and not calculator.configure({"collision_mask": 1.5})
	t.check("S-28 configuration is atomic", invalid_rejected and calculator.save_state() == saved)
	var restored := Impl.new()
	var roundtrip: bool = restored.load_state(saved) and restored.save_state() == saved
	var invalid_save: Dictionary = saved.duplicate()
	invalid_save["version"] = 2
	t.check("S-28 state roundtrip and version rejection", roundtrip and not restored.load_state(invalid_save) and restored.save_state() == saved and restored.calculate_impulses(Vector3.ZERO, PackedVector3Array([Vector3(6, 0, 0)]))[0] == batch[0])
	calculator.configure({"inner_radius": 0.0, "falloff_power": 1.0, "strength": 10.0})
	var light: RigidBody3D = _body(t, Vector3(5, 0, 0))
	var heavy: RigidBody3D = _body(t, Vector3(-5, 0, 0), 2.0)
	var frozen: RigidBody3D = _body(t, Vector3(0, 5, 0))
	frozen.freeze = true
	var outside: RigidBody3D = _body(t, Vector3(0, 0, 12))
	await t.physics_frames(3)
	light.sleeping = true
	var affected: int = calculator.apply_to_bodies(Vector3.ZERO, [light, heavy, light, frozen, outside, null])
	await t.physics_frames(3)
	t.check("S-28 applies real mass-dependent velocity once", affected == 2 and light.linear_velocity.distance_to(Vector3(5, 0, 0)) < 0.1 and heavy.linear_velocity.distance_to(Vector3(-2.5, 0, 0)) < 0.1, "count %d; velocities %s and %s" % [affected, str(light.linear_velocity), str(heavy.linear_velocity)])
	t.check("S-28 skips frozen and outside bodies", frozen.linear_velocity == Vector3.ZERO and outside.linear_velocity == Vector3.ZERO and not light.sleeping)
	for body in [light, heavy, frozen, outside]:
		body.free()
	var included: RigidBody3D = _body(t, Vector3(0, 0, 5))
	var extra_shape := CollisionShape3D.new()
	var extra_sphere := SphereShape3D.new()
	extra_sphere.radius = 0.2
	extra_shape.shape = extra_sphere
	included.add_child(extra_shape)
	var excluded: RigidBody3D = _body(t, Vector3(0, 0, -5))
	var other_layer: RigidBody3D = _body(t, Vector3(0, 5, 0), 1.0, 2)
	calculator.configure({"collision_mask": 1})
	await t.physics_frames(3)
	var exclusions: Array[RID] = [excluded.get_rid()]
	var hit_count: int = calculator.apply_wave(t.get_world_3d().direct_space_state, Vector3.ZERO, 32, exclusions)
	await t.physics_frames(3)
	t.check("S-28 spatial query filters and deduplicates shapes", hit_count == 1 and included.linear_velocity.distance_to(Vector3(0, 0, 5)) < 0.1 and excluded.linear_velocity == Vector3.ZERO and other_layer.linear_velocity == Vector3.ZERO, "count %d; velocities %s, %s, %s" % [hit_count, str(included.linear_velocity), str(excluded.linear_velocity), str(other_layer.linear_velocity)])
	calculator.configure({"strength": 0.0})
	t.check("S-28 zero strength and invalid query budgets", calculator.apply_wave(t.get_world_3d().direct_space_state, Vector3.ZERO) == 0 and calculator.apply_wave(t.get_world_3d().direct_space_state, Vector3.ZERO, 0) == 0 and calculator.calculate_impulse(Vector3.ZERO, Vector3.ZERO) == Vector3.ZERO)
	for body in [included, excluded, other_layer]:
		body.free()
