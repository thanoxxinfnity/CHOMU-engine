extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/look_at_damped_tracking_constraint.gd")

func run(t: Node) -> void:
	var tracker = Impl.new()
	var configured: bool = tracker.configure({"half_life": 0.0, "target_offset": Vector3(1, 0, 0)})
	var rotation: Quaternion = tracker.step(Vector3(1, 0, 0), Vector3(0, 0, -5), 0.1)
	t.check("S-24 world origin and target offset", configured and (-Basis(rotation).z).is_equal_approx(Vector3.FORWARD), "Camera -Z aims at the offset target")

	tracker.configure({"half_life": 0.5, "target_offset": Vector3.ZERO})
	tracker.reset()
	rotation = tracker.step(Vector3.ZERO, Vector3.RIGHT, 0.5)
	var halfway: Vector3 = Vector3(1, 0, -1).normalized()
	t.check("S-24 half-life damping", (-Basis(rotation).z).distance_to(halfway) < 0.0001, "90 degree error reduces to 45 degrees without snapping")

	var subdivided = Impl.new()
	subdivided.configure({"half_life": 0.5})
	for tick in 10:
		subdivided.step(Vector3.ZERO, Vector3.RIGHT, 0.05)
	t.check("S-24 tick subdivision", _same_rotation(rotation, subdivided.get_rotation()), "Ten small steps match one large step for a fixed target")

	tracker.configure({"half_life": 0.0, "max_angular_speed": 1.0})
	tracker.reset()
	rotation = tracker.step(Vector3.ZERO, Vector3.RIGHT, 0.1)
	var turned: float = acos(clampf(Vector3.FORWARD.dot(-Basis(rotation).z), -1.0, 1.0))
	t.check("S-24 angular speed limit", absf(turned - 0.1) < 0.0001, "Instant aim still respects radians per second cap")

	tracker.configure({"max_angular_speed": 0.0})
	var poles_valid: bool = true
	for pole in [Vector3.UP, Vector3.DOWN]:
		rotation = tracker.step(Vector3.ZERO, pole, 0.1)
		poles_valid = poles_valid and rotation.is_finite() and (-Basis(rotation).z).distance_to(pole) < 0.0001
	t.check("S-24 vertical targets", poles_valid, "Parallel up vectors produce finite accurate rotations")

	var held: Quaternion = tracker.get_rotation()
	tracker.step(Vector3.ZERO, Vector3.ZERO, 1.0)
	tracker.step(Vector3.ZERO, Vector3.RIGHT, 0.0)
	tracker.step(Vector3.ZERO, Vector3.RIGHT, -1.0)
	tracker.step(Vector3(INF, 0, 0), Vector3.RIGHT, 1.0)
	tracker.step(Vector3.ZERO, Vector3.RIGHT, NAN)
	t.check("S-24 invalid samples hold state", _same_rotation(held, tracker.get_rotation()), "Coincident, paused, negative, and nonfinite inputs are safe")

	tracker.configure({"half_life": 0.2, "max_angular_speed": 2.0, "target_offset": Vector3(0.2, 0, 0), "up_direction": Vector3(0, 2, 0)})
	var restored = Impl.new()
	var snapshot: Dictionary = tracker.save_state()
	var loaded: bool = restored.load_state(snapshot)
	var continuation_matches: bool = loaded
	for tick in 30:
		var target: Vector3 = Vector3(sin(float(tick) * 0.1), 0.3, -1.0)
		var original: Quaternion = tracker.step(Vector3.ZERO, target, 0.016)
		var resumed: Quaternion = restored.step(Vector3.ZERO, target, 0.016)
		continuation_matches = continuation_matches and _same_rotation(original, resumed)
	t.check("S-24 save load moving continuation", continuation_matches and restored.get_config() == tracker.get_config(), "Restored damping follows the same moving trajectory")

	var before: Dictionary = tracker.save_state()
	var rejected: bool = not tracker.configure({"half_life": 10.0, "up_direction": Vector3.ZERO})
	var broken: Dictionary = tracker.save_state()
	broken["rotation"] = Quaternion(0, 0, 0, 0)
	rejected = rejected and not tracker.load_state(broken)
	broken = tracker.save_state()
	broken["config"]["half_life"] = -1.0
	rejected = rejected and not tracker.load_state(broken)
	t.check("S-24 atomic validation", rejected and tracker.save_state() == before, "Rejected updates preserve all state")

	tracker.configure({"half_life": 0.1, "max_angular_speed": 0.0, "target_offset": Vector3.ZERO})
	tracker.reset(Quaternion(Vector3.UP, deg_to_rad(170.0)))
	var desired: Quaternion = Quaternion(Vector3.UP, deg_to_rad(-170.0))
	rotation = tracker.step(Vector3.ZERO, desired * Vector3.FORWARD, 0.1)
	t.check("S-24 shortest arc across wrap", (-Basis(rotation).z).distance_to(Vector3.BACK) < 0.0001 and absf(rotation.length() - 1.0) < 0.00001, "Tracks through 180 degrees along the short arc")

func _same_rotation(first: Quaternion, second: Quaternion) -> bool:
	return absf(first.dot(second)) > 0.999999
