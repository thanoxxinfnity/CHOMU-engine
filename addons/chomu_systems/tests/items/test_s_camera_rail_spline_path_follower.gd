extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/camera_rail_spline_path_follower.gd")

func _rail(mode: int = 0) -> Dictionary:
	return {"points": PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -10)]),
		"speed": 2.0, "mode": mode, "bake_interval": 0.05}

func run(t: Node) -> void:
	var follower = Impl.new()
	var events: Array[int] = [0, 0]
	follower.finished.connect(func(): events[0] += 1)
	follower.pose_changed.connect(func(_pose: Transform3D): events[1] += 1)
	var configured: bool = follower.configure(_rail())
	follower.play()
	var pose: Transform3D = follower.advance(1.5)
	t.check("S-25 distance driven pose", configured and is_equal_approx(follower.get_length(), 10.0) and pose.origin.is_equal_approx(Vector3(0, 0, -3)) and (-pose.basis.z).is_equal_approx(Vector3.FORWARD) and events[1] == 2, "Speed is local units per second; -Z follows the tangent")

	follower.pause()
	follower.advance(5.0)
	follower.play()
	follower.advance(-1.0)
	follower.advance(NAN)
	follower.advance(INF)
	t.check("S-25 pause and invalid time", is_equal_approx(follower.get_distance(), 3.0) and follower.is_playing(), "Pause and invalid deltas preserve distance")

	follower.advance(100.0)
	follower.advance(100.0)
	var completed_state: Dictionary = follower.save_state()
	t.check("S-25 once completion", is_equal_approx(follower.get_distance(), 10.0) and not follower.is_playing() and events[0] == 1 and completed_state["completed"], "Overshoot clamps and emits finished exactly once")

	follower.reset(10.0, false)
	follower.play()
	pose = follower.advance(2.0)
	follower.advance(100.0)
	t.check("S-25 reverse playback", pose.origin.is_equal_approx(Vector3(0, 0, -6)) and is_zero_approx(follower.get_distance()) and events[0] == 2 and follower.get_direction() == -1, "Reverse reaches the starting endpoint")

	follower.configure(_rail(Impl.PlaybackMode.LOOP))
	follower.play()
	follower.advance(16.0)
	var wrapped: float = follower.get_distance()
	follower.reset(1.0, false)
	follower.play()
	follower.advance(16.0)
	t.check("S-25 loop multiple laps", is_equal_approx(wrapped, 2.0) and is_equal_approx(follower.get_distance(), 9.0) and follower.is_playing() and events[0] == 2, "Positive modulo handles both travel directions")

	follower.configure(_rail(Impl.PlaybackMode.PING_PONG))
	follower.play()
	follower.advance(17.5)
	var partitioned = Impl.new()
	partitioned.configure(_rail(Impl.PlaybackMode.PING_PONG))
	partitioned.play()
	for index: int in 70:
		partitioned.advance(0.25)
	var reflected: bool = is_equal_approx(follower.get_distance(), 5.0) and follower.get_direction() == -1 and is_equal_approx(partitioned.get_distance(), follower.get_distance()) and partitioned.get_direction() == -1
	follower.advance(2.5)
	var at_start: bool = is_zero_approx(follower.get_distance()) and follower.get_direction() == 1
	follower.advance(5.0)
	t.check("S-25 ping pong reflection", reflected and at_start and is_equal_approx(follower.get_distance(), 10.0) and follower.get_direction() == -1, "Large and subdivided ticks agree, including exact endpoints")

	var curved: Dictionary = {"points": PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0)]),
		"out_handles": PackedVector3Array([Vector3(0, 0, -8), Vector3.ZERO]),
		"in_handles": PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -8)]), "bake_interval": 0.02}
	follower.configure(curved)
	pose = follower.sample(follower.get_length() * 0.5)
	var curve_ok: bool = follower.get_length() > 13.0 and absf(pose.origin.x - 5.0) < 0.05 and pose.origin.z < -5.5 and (-pose.basis.z).dot(Vector3.RIGHT) > 0.99
	follower.seek(2.0)
	follower.sample(8.0)
	curved["points"][1] = Vector3.ZERO
	t.check("S-25 custom Bezier and pure sampling", curve_ok and is_equal_approx(follower.get_distance(), 2.0) and follower.get_length() > 13.0, "Handles bend the rail; sampling and caller mutations do not change playback")

	follower.configure({"points": PackedVector3Array([Vector3.ZERO, Vector3(0, 10, 0)])})
	pose = follower.sample(5.0)
	var vertical_ok: bool = pose.is_finite() and is_equal_approx(pose.basis.determinant(), 1.0) and (-pose.basis.z).dot(Vector3.UP) > 0.999
	follower.seek(100.0)
	var clamped_end: bool = is_equal_approx(follower.get_distance(), 10.0)
	follower.seek(-100.0)
	t.check("S-25 vertical orientation and seeking", vertical_ok and clamped_end and is_zero_approx(follower.get_distance()), "Parallel up vector stays finite and orthonormal; seeks clamp")

	follower.configure(_rail(Impl.PlaybackMode.PING_PONG))
	follower.play()
	follower.advance(7.0)
	var snapshot: Dictionary = follower.save_state()
	var restored = Impl.new()
	var loaded: bool = restored.load_state(snapshot)
	snapshot["config"]["points"][1] = Vector3(0, 0, -100)
	var continued: bool = true
	for delta: float in [0.25, 10.0, 0.75]:
		var original_pose: Transform3D = follower.advance(delta)
		var restored_pose: Transform3D = restored.advance(delta)
		continued = continued and original_pose.is_equal_approx(restored_pose) and follower.get_direction() == restored.get_direction()
	var empty = Impl.new()
	var empty_loaded: bool = restored.load_state(empty.save_state())
	t.check("S-25 state restoration", loaded and continued and empty_loaded and not restored.play() and restored.get_transform() == Transform3D.IDENTITY, "Full snapshot restores reverse continuation and supports unconfigured state")

	var before: Dictionary = follower.save_state()
	var bad: Dictionary = before.duplicate(true)
	bad["distance"] = INF
	var rejects: bool = not follower.load_state(bad)
	bad = before.duplicate(true)
	bad["distance"] = 999999.0
	rejects = rejects and not follower.load_state(bad)
	rejects = rejects and not follower.configure({"points": PackedVector3Array([Vector3.ZERO, Vector3.ZERO])})
	var bad_config: Dictionary = _rail()
	bad_config["speed"] = -1.0
	rejects = rejects and not follower.configure(bad_config)
	bad_config = _rail()
	bad_config["out_handles"] = PackedVector3Array([Vector3.ZERO])
	rejects = rejects and not follower.configure(bad_config)
	bad_config = _rail()
	bad_config["points"] = PackedVector3Array([Vector3.ZERO, Vector3(NAN, 0, 0)])
	rejects = rejects and not follower.configure(bad_config)
	t.check("S-25 invalid data is atomic", rejects and follower.save_state() == before, "Malformed geometry, playback data and snapshots leave the previous rail intact")
