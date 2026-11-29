extends RefCounted
const Impl := preload("res://addons/chomu_systems/physics/motor_ragdoll.gd")

func run(t: Node) -> void:
	var rig := Node3D.new()
	t.add_child(rig)
	var motor := Impl.new()
	rig.add_child(motor)
	t.check("F-54 empty chain", is_zero_approx(motor.pose_error()), "No links reports zero radians")
	var body_a := RigidBody3D.new()
	body_a.freeze = true
	body_a.gravity_scale = 0.0
	rig.add_child(body_a)
	var body_b := RigidBody3D.new()
	body_b.gravity_scale = 0.0
	body_b.angular_damp = 0.1
	rig.add_child(body_b)
	for body in [body_a, body_b]:
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.25, 0.25, 0.25)
		collider.shape = shape
		body.add_child(collider)
	var joint := Generic6DOFJoint3D.new()
	rig.add_child(joint)
	joint.node_a = joint.get_path_to(body_a)
	joint.node_b = joint.get_path_to(body_b)
	joint.exclude_nodes_from_collision = true
	# A Y-axis hinge: lock translation and the other two angular axes.
	joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
	joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
	joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
	joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -PI)
	joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, PI)
	joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	motor.max_speed = 2.0
	motor.force_limit = 50.0
	motor.add_link(body_a, body_b, joint, Basis(Vector3.UP, deg_to_rad(45.0)))
	var start_error: float = motor.pose_error()
	t.check("F-54 target error", absf(start_error - PI / 4.0) < 0.001, "45 degree target measured in radians")
	await t.physics_frames(2)
	var velocity: float = joint.get_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_TARGET_VELOCITY)
	t.check("F-54 speed clamp", absf(velocity) <= 2.001 and absf(velocity) > 1.0, "Motor velocity is active and clamped")
	t.check("F-54 force limit", is_equal_approx(joint.get_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_FORCE_LIMIT), 50.0), "Configured force reaches joint")
	await t.physics_frames(118)
	var final_error: float = motor.pose_error()
	t.check("F-54 convergence", final_error < start_error * 0.5, "120 ticks: %.4f -> %.4f rad" % [start_error, final_error])
	motor.strength = 0.0
	await t.physics_frames(2)
	t.check("F-54 limp", not joint.get_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_MOTOR) and not joint.get_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_MOTOR) and not joint.get_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_MOTOR), "Zero strength disables all angular motors")
	t.check("F-54 limp force", is_zero_approx(joint.get_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_FORCE_LIMIT)) and is_zero_approx(joint.get_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_TARGET_VELOCITY)), "Limp has zero force and target velocity")
	body_b.global_basis = Basis(Vector3.UP, deg_to_rad(-30.0))
	body_b.angular_velocity = Vector3.ZERO
	await t.physics_frames(2)
	var disturbed_error: float = motor.pose_error()
	motor.strength = 0.5
	await t.physics_frames(2)
	t.check("F-54 strength blend", joint.get_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_MOTOR) and is_equal_approx(joint.get_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_FORCE_LIMIT), 25.0), "Half strength re-enables motors at half force")
	await t.physics_frames(118)
	t.check("F-54 recovery", disturbed_error > 0.5 and motor.pose_error() < disturbed_error * 0.5, "Recovers after a limp disturbance")
	# A's local X maps to the joint's world Y. This catches world/local errors.
	motor.free()
	body_a.global_basis = Basis(Vector3.BACK, PI / 2.0)
	body_b.global_basis = body_a.global_basis
	body_b.angular_velocity = Vector3.ZERO
	# Rebind joint frames after moving A; its Y axis remains the hinge axis.
	joint.node_b = NodePath()
	joint.node_b = joint.get_path_to(body_b)
	motor = Impl.new()
	rig.add_child(motor)
	motor.add_link(body_a, body_b, joint, Basis(Vector3.RIGHT, deg_to_rad(45.0)))
	var rotated_start: float = motor.pose_error()
	await t.physics_frames(120)
	t.check("F-54 joint frame", motor.pose_error() < rotated_start * 0.5, "Rotated A tracks a target expressed in A's local frame")
	body_b.free()
	await t.physics_frames(2)
	rig.queue_free()
	await t.get_tree().process_frame
