extends RefCounted

const Impl := preload("res://addons/chomu_systems/anim/motion_matching.gd")

func run(t: Node) -> void:
	var matcher := Impl.new()
	var frames: Array = [{"features": PackedFloat32Array([0, 0, 7])}, {"features": PackedFloat32Array([2, 200, 7])}]
	matcher.add_clip("walk", frames)
	# Database owns its inputs, including packed feature arrays.
	frames[1]["features"][0] = 99.0
	matcher.normalize()
	var result: Dictionary = matcher.query(PackedFloat32Array([2, 200, 7]))
	t.check("F-75 exact stored frame and owned database", result.clip == "walk" and result.frame == 1 and absf(result.cost) < 1e-6 and matcher.get_current_clip_idx() == 0 and matcher.get_current_frame_idx() == 1, str(result))
	matcher.set_transition_cost(0.0)
	result = matcher.query(PackedFloat32Array([1, 100, 7]))
	t.check("F-75 population normalization and constant dimension", absf(result.cost - 2.0) < 1e-5, str(result))
	matcher.add_clip("run", [{"features": PackedFloat32Array([0, 200, 7])}])
	var x_only: Dictionary = matcher.query(PackedFloat32Array([0.2, 190, 7]), PackedFloat32Array([1, 0, 0]))
	var y_only: Dictionary = matcher.query(PackedFloat32Array([0.2, 190, 7]), PackedFloat32Array([0, 1, 0]))
	t.check("F-75 weights select different frames after database growth", x_only.frame == 0 and y_only.frame == 1 and is_finite(y_only.cost), "%s / %s" % [x_only, y_only])
	var biased := Impl.new()
	biased.add_clip("left", [{"features": PackedFloat32Array([0])}])
	biased.add_clip("right", [{"features": PackedFloat32Array([2])}])
	biased.query(PackedFloat32Array([0]))
	biased.transition_cost = 0.1
	var continued: Dictionary = biased.query(PackedFloat32Array([1.01]))
	biased.set_transition_cost(0.0)
	var switched: Dictionary = biased.query(PackedFloat32Array([1.01]))
	t.check("F-75 continuation bias changes a genuine near tie", continued.clip == "left" and switched.clip == "right", "%s / %s" % [continued, switched])
	var empty := Impl.new()
	var missing: Dictionary = empty.query(PackedFloat32Array([1]))
	var invalid: Dictionary = biased.query(PackedFloat32Array([1, 2]))
	t.check("F-75 unavailable queries preserve current state", missing.frame == -1 and is_inf(missing.cost) and invalid.frame == -1 and biased.get_current_clip_idx() == 1, str(invalid))

	var root := Vector3(3, -2, 1)
	var mid: Vector3 = root + Vector3.RIGHT
	var end: Vector3 = root + Vector3.RIGHT * 2.0
	var target: Vector3 = root + Vector3(1.2, 0.7, 0)
	var solved: Array[Vector3] = Impl.two_bone_ik(root, mid, end, target, root + Vector3.BACK)
	t.check("F-75 reachable IK preserves lengths and follows pole", _lengths_match(root, mid, end, solved) and solved[1].distance_to(target) < 1e-3 and solved[0].z > root.z, str(solved))
	target = root + Vector3(3, 4, 0)
	solved = Impl.two_bone_ik(root, mid, end, target, root)
	var direction: Vector3 = (target - root).normalized()
	t.check("F-75 distant IK fully extends toward target", _lengths_match(root, mid, end, solved) and solved[0].distance_to(root + direction) < 1e-3 and solved[1].distance_to(root + direction * 2.0) < 1e-3, str(solved))
	solved = Impl.two_bone_ik(root, mid, end, root, root)
	t.check("F-75 equal bones fold to target at root", _lengths_match(root, mid, end, solved) and solved[1].distance_to(root) < 1e-3, str(solved))
	mid = root + Vector3.RIGHT * 2.0
	end = root + Vector3.RIGHT * 3.0
	target = root + Vector3.RIGHT * 0.25
	solved = Impl.two_bone_ik(root, mid, end, target, root + Vector3.RIGHT)
	t.check("F-75 inner unreachable IK folds to nearest reach", _lengths_match(root, mid, end, solved) and solved[1].distance_to(root + Vector3.RIGHT) < 1e-3, str(solved))
	var zero_first: Array[Vector3] = Impl.two_bone_ik(root, root, root + Vector3.RIGHT, root, root)
	var zero_second: Array[Vector3] = Impl.two_bone_ik(root, root + Vector3.RIGHT, root + Vector3.RIGHT, root, root)
	var collinear: Array[Vector3] = Impl.two_bone_ik(root, root + Vector3.RIGHT, root + Vector3.RIGHT * 2.0, root + Vector3.RIGHT, root + Vector3.RIGHT * 3.0)
	t.check("F-75 degenerate bones and collinear pole remain valid", _lengths_match(root, root, root + Vector3.RIGHT, zero_first) and _lengths_match(root, root + Vector3.RIGHT, root + Vector3.RIGHT, zero_second) and _lengths_match(root, root + Vector3.RIGHT, root + Vector3.RIGHT * 2.0, collinear) and collinear[1].distance_to(root + Vector3.RIGHT) < 1e-3, str(collinear))

func _lengths_match(root: Vector3, mid: Vector3, end: Vector3, solved: Array[Vector3]) -> bool:
	return absf(root.distance_to(solved[0]) - root.distance_to(mid)) < 1e-3 and absf(solved[0].distance_to(solved[1]) - mid.distance_to(end)) < 1e-3
