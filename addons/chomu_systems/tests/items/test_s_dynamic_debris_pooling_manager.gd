extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/dynamic_debris_pooling_manager.gd")

func run(t: Node) -> void:
	var template := RigidBody3D.new()
	template.gravity_scale = 0.0
	template.linear_damp = 0.0
	template.angular_damp = 0.0
	template.collision_layer = 4
	template.collision_mask = 8
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	template.add_child(collider)
	collider.owner = template
	var scene := PackedScene.new()
	var packed_ok: bool = scene.pack(template) == OK
	template.free()
	var pool := Impl.new()
	t.add_child(pool)
	var configured: bool = pool.configure(scene, 2, 84, false)
	t.check("S-84 prewarms bounded inactive physics bodies", packed_ok and configured and pool.get_child_count() == 2 and pool.get_active_count() == 0 and (pool.get_child(0) as RigidBody3D).freeze, "Two bodies are allocated before use")
	var pose := Transform3D(Basis.IDENTITY, Vector3(0.0, 10.0, 0.0))
	var first: int = pool.acquire(pose, Vector3(3.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0), 1.0)
	var body: RigidBody3D = pool.get_body(first)
	var instance_id: int = body.get_instance_id()
	var second: int = pool.acquire(Transform3D(Basis.IDENTITY, Vector3(0.0, 20.0, 0.0)), Vector3.ZERO, Vector3.ZERO, 2.0)
	var before: Dictionary = pool.save_state()
	var rejected: int = pool.acquire_scattered(pose, 1.0, 2.0)
	t.check("S-84 exhaustion is bounded and preserves RNG", rejected == -1 and pool.get_active_count() == 2 and pool.get_child_count() == 2 and pool.save_state()["rng_state"] == before["rng_state"])
	await t.physics_frames(6)
	t.check("S-84 leased fragments participate in headless physics", body.global_position.x > 0.05 and body.collision_layer == 4 and body.collision_mask == 8 and not body.freeze)
	var released: bool = pool.release(first)
	var reset_ok: bool = body.freeze and body.sleeping and not body.visible and body.collision_layer == 0 and body.collision_mask == 0 and body.linear_velocity == Vector3.ZERO and body.angular_velocity == Vector3.ZERO
	var reused: int = pool.acquire(pose, Vector3.ZERO, Vector3.ZERO, 0.25)
	t.check("S-84 release resets and reuses without stale leases", released and reset_ok and reused != first and pool.get_body(first) == null and not pool.release(first) and pool.get_body(reused).get_instance_id() == instance_id)
	pool.advance(0.25)
	var expiry_ok: bool = pool.get_body(reused) == null and pool.get_body(second) != null and pool.get_active_count() == 1
	pool.advance(2.0)
	t.check("S-84 timed expiry handles swap removal and boundaries", expiry_ok and pool.get_active_count() == 0)
	var twin := Impl.new()
	t.add_child(twin)
	twin.configure(scene, 2, 84, false)
	var scattered: int = pool.acquire_scattered(pose, 2.0, 4.0, 3.0, 2.0)
	var twin_handle: int = twin.acquire_scattered(pose, 2.0, 4.0, 3.0, 2.0)
	var scatter_body: RigidBody3D = pool.get_body(scattered)
	t.check("S-84 seeded isotropic scatter is reproducible and bounded", scatter_body.linear_velocity == twin.get_body(twin_handle).linear_velocity and scatter_body.angular_velocity == twin.get_body(twin_handle).angular_velocity and scatter_body.linear_velocity.length() >= 2.0 and scatter_body.linear_velocity.length() <= 4.0 and is_equal_approx(scatter_body.angular_velocity.length(), 2.0))
	var snapshot: Dictionary = pool.save_state()
	var expected_next: int = pool.acquire_scattered(pose, 1.0, 5.0)
	var expected_velocity: Vector3 = pool.get_body(expected_next).linear_velocity
	pool.advance(10.0)
	var loaded: bool = pool.load_state(snapshot)
	var restored: RigidBody3D = pool.get_body(scattered)
	var restored_ok: bool = loaded and restored != null and restored.global_transform == pose and restored.linear_velocity == twin.get_body(twin_handle).linear_velocity and pool.get_active_count() == 1
	var actual_next: int = pool.acquire_scattered(pose, 1.0, 5.0)
	t.check("S-84 snapshot restores leases free order and RNG continuation", restored_ok and actual_next == expected_next and pool.get_body(actual_next).linear_velocity == expected_velocity)
	var malformed: Dictionary = snapshot.duplicate(true)
	malformed["free"] = malformed["active"].duplicate()
	var invalid_load: bool = pool.load_state(malformed)
	var invalid_spawn: int = pool.acquire(pose, Vector3.ZERO, Vector3.ZERO, -1.0)
	pool.advance(-1.0)
	t.check("S-84 invalid input is rejected without mutating leases", not invalid_load and invalid_spawn == -1 and pool.get_active_count() == 2 and pool.get_body(actual_next) != null)
	pool.clear()
	var auto_pool := Impl.new()
	t.add_child(auto_pool)
	auto_pool.configure(scene, 1)
	auto_pool.acquire(pose, Vector3.ZERO, Vector3.ZERO, 0.01)
	await t.physics_frames(4)
	t.check("S-84 automatic physics ticking expires fragments", auto_pool.get_active_count() == 0 and pool.get_active_count() == 0)
	auto_pool.free()
	twin.free()
	pool.free()
