extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/determinism_checker.gd")

func _trace(seed_value: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO
	var snapshots: Array[Dictionary] = []
	for tick in 12:
		velocity += Vector3(rng.randf_range(-1.0, 1.0), -9.81, rng.randf_range(-1.0, 1.0)) / 60.0
		position += velocity / 60.0
		snapshots.append({"body_1": {"transform": Transform3D(Basis.IDENTITY, position), "velocity": velocity}, "tick": tick})
	return snapshots

func run(t: Node) -> void:
	var checker := Impl.new()
	var golden := checker.fingerprint({})
	t.check("S-81 canonical golden bytes", golden == "62e6525f4945082e3708533599dbeabff3a54b97e2b82af7c921934d38cb5f58", golden)
	var a := {"z": [1, 2.0, "x"], "body": {"velocity": Vector3(1, 2, 3), "awake": true}}
	var b := {"body": {"awake": true, "velocity": Vector3(1, 2, 3)}, "z": [1, 2.0, "x"]}
	t.check("S-81 canonical ordering and type sensitivity", checker.fingerprint(a) == checker.fingerprint(b) and checker.fingerprint({"v": 1}) != checker.fingerprint({"v": 1.0}) and checker.fingerprint({"v": [1, 2]}) != checker.fingerprint({"v": [2, 1]}))
	checker.configure(0.01)
	t.check("S-81 quantization and signed zero", checker.fingerprint({"v": Vector3(1.001, 0, 0)}) == checker.fingerprint({"v": Vector3(1.002, 0, 0)}) and checker.fingerprint({"v": 1.001}) != checker.fingerprint({"v": 1.02}) and checker.fingerprint({"v": -0.0}) == checker.fingerprint({"v": 0.0}))
	checker.configure()
	var snapshots := _trace(81)
	for tick in snapshots.size():
		checker.record_tick(tick, snapshots[tick])
	var reference: Dictionary = checker.get_history()
	var replay := Impl.new()
	replay.set_reference(reference)
	var identical := true
	var repeated := _trace(81)
	for tick in repeated.size():
		identical = identical and replay.record_tick(tick, repeated[tick])["status"] == "match"
	t.check("S-81 seeded fixed-step golden replay", identical and reference.size() == 12)
	var signals_seen: Array[int] = []
	replay.divergence_detected.connect(func(tick: int, _expected: String, _actual: String): signals_seen.append(tick))
	replay.set_reference(reference)
	var altered := _trace(82)
	for tick in altered.size():
		replay.record_tick(tick, altered[tick])
	t.check("S-81 first divergence and signal", replay.get_first_divergence().get("tick") == 0 and signals_seen.size() == 12)
	replay.seed_random(12345)
	replay.random_u32()
	var saved: Dictionary = replay.save_state()
	var next_random: int = replay.random_u32()
	var restored := Impl.new()
	var loaded: bool = restored.load_state(saved)
	var next_snapshot := {"body": {"position": Vector3(1, 2, 3)}}
	t.check("S-81 state and RNG continuation", loaded and restored.random_u32() == next_random and restored.record_tick(12, next_snapshot) == replay.record_tick(12, next_snapshot) and restored.get_first_divergence() == replay.get_first_divergence())
	var rng_a := Impl.new()
	var rng_b := Impl.new()
	rng_a.seed_random(991)
	rng_b.seed_random(991)
	t.check("S-81 seeded random inputs repeat", rng_a.random_u32() == rng_b.random_u32() and rng_a.random_float_range(-2.0, 4.0) == rng_b.random_float_range(-2.0, 4.0))
	saved["history"].clear()
	var before: Dictionary = restored.save_state()
	var corrupt: Dictionary = before.duplicate(true)
	corrupt["capacity"] = 0
	t.check("S-81 invalid load is atomic", not restored.load_state(corrupt) and restored.save_state() == before and not restored.get_history().is_empty())
	var bounded := Impl.new()
	bounded.configure(0.0, 2)
	bounded.record_tick(0, {})
	bounded.record_tick(2, {"v": 2})
	bounded.record_tick(5, {"v": 5})
	var bounded_before: Dictionary = bounded.save_state()
	var invalid: Dictionary = bounded.record_tick(5, {})
	t.check("S-81 bounded history and tick validation", bounded.get_history().keys() == [2, 5] and not invalid["ok"] and not bounded.record_tick(-1, {})["ok"] and bounded.save_state() == bounded_before)
	var zones: Array = []
	bounded.profile_zone = func(zone: String, entering: bool): zones.append([zone, entering])
	var rejected: bool = bounded.fingerprint({"v": NAN}).is_empty() and bounded.fingerprint({"v": t}).is_empty() and bounded.fingerprint({1: "invalid key"}).is_empty()
	t.check("S-81 invalid snapshots and profiling scope", rejected and zones.size() == 6 and zones[0] == [Impl.PROFILE_ZONE, true] and zones[5] == [Impl.PROFILE_ZONE, false] and not bounded.record_tick(6, {"v": INF})["ok"] and bounded.save_state() == bounded_before)
	var body := RigidBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	body.add_child(shape)
	t.add_child(body)
	var physics_checker := Impl.new()
	await t.physics_frames(2)
	physics_checker.record_tick(0, {"body": {"transform": body.global_transform, "velocity": body.linear_velocity}})
	await t.physics_frames(6)
	physics_checker.record_tick(1, {"body": {"transform": body.global_transform, "velocity": body.linear_velocity}})
	t.check("S-81 real headless physics snapshot", body.linear_velocity.y < 0.0 and physics_checker.get_history()[0] != physics_checker.get_history()[1])
	body.free()
