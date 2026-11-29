extends RefCounted
const Impl := preload("res://addons/chomu_systems/debug/physics_recorder.gd")

# Independently observe live body state on the same ticks as the recorder.
class Probe:
	extends Impl
	var body: RigidBody3D
	var observed: Dictionary = {}

	func _physics_process(delta: float) -> void:
		super._physics_process(delta)
		if recording and not body.freeze:
			observed[frame_range().y] = {
				"transform": body.global_transform,
				"linear_velocity": body.linear_velocity,
				"angular_velocity": body.angular_velocity,
				"sleeping": body.sleeping,
			}

func run(t: Node) -> void:
	var body: RigidBody3D = RigidBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	body.add_child(collision)
	t.add_child(body)
	body.global_position = Vector3(0.0, 20.0, 0.0)
	body.angular_velocity = Vector3(0.0, 1.0, 0.0)
	var recorder: Probe = Probe.new()
	recorder.body = body
	recorder.capacity = 64
	t.add_child(recorder)
	recorder.track(body)
	recorder.track(body)
	t.check("F-80 empty history", recorder.frame_range() == Vector2i(-1, -1), "Empty range uses -1 endpoints")
	# physics_frame fires before _physics_process; allow the final callback to run.
	await t.physics_frames(30)
	await t.get_tree().process_frame
	var recorded: Vector2i = recorder.frame_range()
	t.check("F-80 records frames", recorded.x == 0 and recorded.y >= 29, "Recorded at least 30 physics ticks: %s" % str(recorded))
	var fifth: Dictionary = recorder.observed[5]
	var tenth: Dictionary = recorder.observed[10]
	var fifth_transform: Transform3D = fifth["transform"]
	var tenth_transform: Transform3D = tenth["transform"]
	t.check("F-80 falling box", body.global_position.y < fifth_transform.origin.y and fifth_transform.origin.y < 20.0, "Physics actually moved the box")
	recorder.scrub(5)
	t.check("F-80 scrub restores transform", body.freeze and body.global_transform.is_equal_approx(fifth_transform), "Frame 5 matches independently observed state")
	await t.physics_frames(3)
	await t.get_tree().process_frame
	t.check("F-80 inspection pauses capture", recorder.frame_range() == recorded and body.global_transform.is_equal_approx(fifth_transform), "Frozen state and history remain stable")
	recorder.resume(10)
	var expected_linear: Vector3 = tenth["linear_velocity"]
	var expected_angular: Vector3 = tenth["angular_velocity"]
	t.check("F-80 resume restores state", not body.freeze and body.global_transform.is_equal_approx(tenth_transform) and body.linear_velocity.is_equal_approx(expected_linear) and body.angular_velocity.is_equal_approx(expected_angular) and body.sleeping == tenth["sleeping"], "Transform, both velocities and sleeping restored")
	t.check("F-80 branches history", recorder.frame_range() == Vector2i(0, 10) and recorder.dump(11).contains("unavailable"), "Frames newer than 10 discarded")
	# Resize first to the exact existing count, then shrink and wrap the ring.
	recorder.capacity = 11
	recorder.capacity = 8
	await t.physics_frames(12)
	await t.get_tree().process_frame
	var bounded: Vector2i = recorder.frame_range()
	t.check("F-80 ring capacity", bounded.y > 10 and bounded.y - bounded.x + 1 == 8 and recorder.dump(bounded.x - 1).contains("unavailable"), "Recording resumes and retains exactly 8 frames")
	var report: String = recorder.dump(bounded.y)
	t.check("F-80 readable dump", report.contains("Frame %d" % bounded.y) and report.contains("transform=") and report.contains("linear_velocity=") and report.contains("angular_velocity=") and report.contains("sleeping="), report)
	recorder.scrub(bounded.x)
	recorder.resume()
	recorder.recording = false
	var latest_transform: Transform3D = body.global_transform
	recorder.scrub(-100)
	t.check("F-80 default resume and missing frame", not body.freeze and recorder.frame_range() == bounded and body.global_transform == latest_transform, "Default resumes latest; missing scrub leaves state alone")
	recorder.free()
	body.free()
