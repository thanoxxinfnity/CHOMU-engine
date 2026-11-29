extends RefCounted
const Impl := preload("res://addons/chomu_systems/physics/bone_chain.gd")

func run(t: Node) -> void:
	t.check("F-55 tier selection", Impl.pick_mode(-1) == "bone_chain" and Impl.pick_mode(0) == "bone_chain" and Impl.pick_mode(1) == "bone_chain" and Impl.pick_mode(2) == "soft_body" and Impl.pick_mode(4) == "soft_body", "T0/T1 fallback; T2+ soft body selection")
	var chain = Impl.new()
	t.add_child(chain)
	var joints: Array[Node3D] = []
	for i in range(5):
		var joint: Node3D = Node3D.new()
		if i == 0:
			t.add_child(joint)
			joint.position = Vector3(0.0, 5.0, 0.0)
		else:
			joints[i - 1].add_child(joint)
			joint.position = Vector3.RIGHT
		joints.append(joint)
	chain.set_joints(joints)
	t.check("F-55 initial public positions", chain.get_joint_count() == 5 and chain.get_joint_positions().size() == 5, "safe before first physics tick")
	chain.stiffness = 0.0
	await t.physics_frames(120)
	var positions: Array[Vector3] = chain.get_joint_positions()
	t.check("F-55 gravity drives visible joints", joints[4].global_position.y < 3.0 and joints[4].global_position.distance_to(positions[4]) < 0.0001, "horizontal chain falls and drives Node3D transforms")
	t.check("F-55 root anchored", positions[0].distance_to(Vector3(0.0, 5.0, 0.0)) < 0.0001, "root stays fixed")
	var max_error: float = _length_error(positions)
	t.check("F-55 segment lengths within 2%", max_error < 0.02, "maximum relative error: %f" % max_error)
	chain.stiffness = 1.0
	await t.physics_frames(5)
	var rest_ok: bool = true
	for i in range(5):
		rest_ok = rest_ok and joints[i].global_position.distance_to(Vector3(float(i), 5.0, 0.0)) < 0.001
	t.check("F-55 stiffness one restores rest", rest_ok, "returns from fallen pose despite gravity")
	joints[0].position += Vector3(2.0, 1.0, 0.0)
	joints[0].rotation.z = PI * 0.5
	await t.physics_frames(5)
	rest_ok = joints[0].global_position.distance_to(Vector3(2.0, 6.0, 0.0)) < 0.001
	for i in range(1, 5):
		rest_ok = rest_ok and joints[i].global_position.distance_to(Vector3(2.0, 6.0 + float(i), 0.0)) < 0.001
	t.check("F-55 parent relative rest and moving anchor", rest_ok, "translated root and rotated parent carry the rest pose")
	var sphere: Node3D = Node3D.new()
	t.add_child(sphere)
	sphere.global_position = joints[2].global_position
	chain.add_collider(sphere, 0.4)
	await t.physics_frames(5)
	var outside: bool = true
	for i in range(1, 5):
		outside = outside and joints[i].global_position.distance_to(sphere.global_position) >= 0.3999
	t.check("F-55 sphere excludes coincident joints", outside, "sphere starts exactly at a rest joint")
	chain.remove_collider(sphere)
	chain.add_collider(sphere, 0.4)
	chain.clear_colliders()
	await t.physics_frames(5)
	t.check("F-55 collider removal restores rest", joints[2].global_position.distance_to(sphere.global_position) < 0.001, "removed colliders stop projecting joints")
	chain.free()
	joints[0].free()
	sphere.free()

	var skeleton: Skeleton3D = Skeleton3D.new()
	t.add_child(skeleton)
	skeleton.position = Vector3(8.0, 3.0, -2.0)
	skeleton.rotation.y = PI * 0.5
	var bone_names: Array[String] = []
	for i in range(5):
		var bone_name: String = "strand_%d" % i
		bone_names.append(bone_name)
		skeleton.add_bone(bone_name)
		if i > 0:
			skeleton.set_bone_parent(i, i - 1)
			var rest: Transform3D = Transform3D(Basis.IDENTITY, Vector3.RIGHT)
			skeleton.set_bone_rest(i, rest)
			skeleton.set_bone_pose_position(i, Vector3.RIGHT)
	var bone_chain = Impl.new()
	t.add_child(bone_chain)
	bone_chain.stiffness = 0.0
	bone_chain.set_skeleton(skeleton, bone_names)
	var initial_tip: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(4).origin
	await t.physics_frames(90)
	positions = bone_chain.get_joint_positions()
	var actual_tip: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(4).origin
	var skeleton_ok: bool = actual_tip.y < initial_tip.y - 1.0 and actual_tip.distance_to(positions[4]) < 0.001
	skeleton_ok = skeleton_ok and positions[0].distance_to(skeleton.global_position) < 0.001 and _length_error(positions) < 0.02
	bone_chain.stiffness = 1.0
	await t.physics_frames(5)
	actual_tip = skeleton.global_transform * skeleton.get_bone_global_pose(4).origin
	skeleton_ok = skeleton_ok and actual_tip.distance_to(initial_tip) < 0.001
	t.check("F-55 skeleton world space simulation and rest", skeleton_ok, "fall/lengths: %s; restored tip error: %f" % [str(skeleton_ok), actual_tip.distance_to(initial_tip)])
	bone_chain.free()
	skeleton.free()

func _length_error(positions: Array[Vector3]) -> float:
	var max_error: float = 0.0
	for i in range(1, positions.size()):
		max_error = maxf(max_error, absf(positions[i].distance_to(positions[i - 1]) - 1.0))
	return max_error
