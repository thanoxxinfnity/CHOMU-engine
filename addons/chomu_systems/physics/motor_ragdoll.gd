extends Node3D
class_name ChomuMotorRagdoll
## Tracks body-relative target orientations through Generic6DOFJoint3D motors.
## Add links after their bodies and joints have entered the physics world.
## Configure joint limits separately; GodotPhysics needs angular limits enabled
## (use -PI to PI on free axes) for its angular motors to operate.

@export_range(0.0, 1.0) var strength: float = 1.0:
	set(value):
		strength = clampf(value, 0.0, 1.0)
		if strength == 0.0:
			for link in _links:
				_drive(link, Vector3.ZERO)
@export var gain: float = 10.0
@export var max_speed: float = 8.0
@export var force_limit: float = 100.0

class MotorLink:
	var body_a: RigidBody3D
	var body_b: RigidBody3D
	var joint: Generic6DOFJoint3D
	var target: Basis
	var joint_in_a: Basis

var _links: Array[MotorLink] = []

func add_link(body_a: RigidBody3D, body_b: RigidBody3D, joint: Generic6DOFJoint3D, target_basis: Basis) -> void:
	var link := MotorLink.new()
	link.body_a = body_a
	link.body_b = body_b
	link.joint = joint
	link.target = target_basis.orthonormalized()
	link.joint_in_a = body_a.global_basis.orthonormalized().inverse() * joint.global_basis.orthonormalized()
	_links.append(link)
	_drive(link, Vector3.ZERO)

func _valid(link: MotorLink) -> bool:
	return is_instance_valid(link.body_a) and is_instance_valid(link.body_b) and is_instance_valid(link.joint)

func _error(link: MotorLink) -> Vector3:
	var relative: Basis = link.body_a.global_basis.orthonormalized().inverse() * link.body_b.global_basis.orthonormalized()
	var rotation: Quaternion = (link.target * relative.inverse()).get_rotation_quaternion().normalized()
	if rotation.w < 0.0:
		rotation = -rotation
	var sine: float = Vector3(rotation.x, rotation.y, rotation.z).length()
	if sine < 0.000001:
		return Vector3.ZERO
	return Vector3(rotation.x, rotation.y, rotation.z) * (2.0 * atan2(sine, rotation.w) / sine)

func _physics_process(_delta: float) -> void:
	for link in _links:
		if not _valid(link):
			continue
		# Joint motors specify A's angular velocity relative to B, in joint axes.
		var velocity: Vector3 = -(link.joint_in_a.inverse() * _error(link)) * maxf(gain, 0.0) * strength
		var limit: float = maxf(max_speed, 0.0)
		velocity = velocity.clamp(Vector3.ONE * -limit, Vector3.ONE * limit)
		_drive(link, velocity)

func _drive(link: MotorLink, velocity: Vector3) -> void:
	if not is_instance_valid(link.joint):
		return
	var enabled: bool = strength > 0.0
	var force: float = maxf(force_limit, 0.0) * strength
	link.joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_MOTOR, enabled)
	link.joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_MOTOR, enabled)
	link.joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_MOTOR, enabled)
	link.joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_TARGET_VELOCITY, velocity.x)
	link.joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_TARGET_VELOCITY, velocity.y)
	link.joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_TARGET_VELOCITY, velocity.z)
	link.joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_FORCE_LIMIT, force)
	link.joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_FORCE_LIMIT, force)
	link.joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_MOTOR_FORCE_LIMIT, force)
	if enabled and _valid(link):
		link.body_a.sleeping = false
		link.body_b.sleeping = false

## Mean shortest orientation error across live links, in radians (zero if empty).
func pose_error() -> float:
	var total: float = 0.0
	var count: int = 0
	for link in _links:
		if _valid(link):
			total += _error(link).length()
			count += 1
	return total / float(count) if count > 0 else 0.0
