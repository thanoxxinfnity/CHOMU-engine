extends Node3D
class_name ChomuBoneChain

## T0/T1 cloth and hair fallback. T2+ soft bodies are selected, not implemented here.
enum JointMode { JOINTS_ARRAY, SKELETON_BONES }

@export var gravity: Vector3 = Vector3(0.0, -9.81, 0.0)
@export_range(0.0, 1.0) var damping: float = 0.02
@export_range(0.0, 1.0) var stiffness: float = 0.5
@export_range(1, 64) var constraint_iterations: int = 8
## The root follows its externally driven transform; only descendants simulate.
@export var anchor_root: bool = true

var _mode: JointMode = JointMode.JOINTS_ARRAY
var _joints: Array[Node3D] = []
var _skeleton: Skeleton3D = null
var _bone_names: Array[String] = []
var _bone_indices: Array[int] = []
var _rest_local_positions: Array[Vector3] = []
var _prev_positions: Array[Vector3] = []
var _curr_positions: Array[Vector3] = []
var _segment_lengths: Array[float] = []
var _colliders: Array[Dictionary] = []
var _initialized: bool = false

func _physics_process(delta: float) -> void:
	if not _targets_valid():
		return
	if not _initialized:
		_try_initialize()
	if not _initialized or delta <= 0.0:
		return
	var count: int = _get_joint_count()
	if anchor_root:
		_curr_positions[0] = _get_joint_global_position(0)
		_prev_positions[0] = _curr_positions[0]
	for i in range(1 if anchor_root else 0, count):
		var position_before: Vector3 = _curr_positions[i]
		var velocity: Vector3 = (position_before - _prev_positions[i]) * (1.0 - clampf(damping, 0.0, 1.0))
		_prev_positions[i] = position_before
		_curr_positions[i] += velocity + gravity * delta * delta
		if i > 0:
			var target: Vector3 = _curr_positions[i - 1] + _get_joint_global_basis(i - 1) * _rest_local_positions[i]
			_curr_positions[i] = _curr_positions[i].lerp(target, clampf(stiffness, 0.0, 1.0))
	for iteration in range(maxi(1, constraint_iterations)):
		for i in range(1, count):
			var separation: Vector3 = _curr_positions[i] - _curr_positions[i - 1]
			var distance: float = separation.length()
			var direction: Vector3 = separation / distance if distance > 0.000001 else (_get_joint_global_basis(i - 1) * _rest_local_positions[i]).normalized()
			var correction: Vector3 = direction * (distance - _segment_lengths[i - 1])
			if anchor_root and i == 1:
				_curr_positions[i] -= correction
			else:
				_curr_positions[i - 1] += correction * 0.5
				_curr_positions[i] -= correction * 0.5
		_project_colliders()
	_apply_positions()

func _project_colliders() -> void:
	for collider in _colliders:
		var center_node: Node3D = collider["center_node"]
		if not is_instance_valid(center_node) or not center_node.is_inside_tree():
			continue
		var radius: float = collider["radius"]
		var center: Vector3 = center_node.global_position
		for i in range(1 if anchor_root else 0, _curr_positions.size()):
			var offset: Vector3 = _curr_positions[i] - center
			if offset.length_squared() < radius * radius:
				# A coincident joint still needs a deterministic escape direction.
				var direction: Vector3 = offset.normalized() if offset.length_squared() > 0.000000000001 else Vector3.UP
				_curr_positions[i] = center + direction * radius

func _targets_valid() -> bool:
	if _get_joint_count() < 2:
		return false
	if _mode == JointMode.JOINTS_ARRAY:
		for joint in _joints:
			if not is_instance_valid(joint) or not joint.is_inside_tree():
				return false
	else:
		if not is_instance_valid(_skeleton) or not _skeleton.is_inside_tree():
			return false
		for bone_index in _bone_indices:
			if bone_index < 0 or bone_index >= _skeleton.get_bone_count():
				return false
	return true

func _try_initialize() -> void:
	if not _targets_valid():
		return
	_init_arrays(_get_joint_count())
	_initialized = true

func _init_arrays(count: int) -> void:
	_prev_positions.resize(count)
	_curr_positions.resize(count)
	_rest_local_positions.resize(count)
	_segment_lengths.resize(count - 1)
	for i in range(count):
		var joint_position: Vector3 = _get_joint_global_position(i)
		_curr_positions[i] = joint_position
		_prev_positions[i] = joint_position
		_rest_local_positions[i] = Vector3.ZERO
		if i > 0:
			var offset: Vector3 = joint_position - _curr_positions[i - 1]
			_rest_local_positions[i] = _get_joint_global_basis(i - 1).inverse() * offset
			_segment_lengths[i - 1] = offset.length()

func _get_joint_count() -> int:
	return _joints.size() if _mode == JointMode.JOINTS_ARRAY else _bone_indices.size()

func _get_joint_global_position(index: int) -> Vector3:
	if _mode == JointMode.JOINTS_ARRAY:
		return _joints[index].global_position
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(_bone_indices[index]).origin

func _get_joint_global_basis(index: int) -> Basis:
	if _mode == JointMode.JOINTS_ARRAY:
		return _joints[index].global_basis
	return _skeleton.global_basis * _skeleton.get_bone_global_pose(_bone_indices[index]).basis

func _apply_positions() -> void:
	for i in range(_get_joint_count()):
		if _mode == JointMode.JOINTS_ARRAY:
			_joints[i].global_position = _curr_positions[i]
		else:
			var bone_index: int = _bone_indices[i]
			var pose: Transform3D = _skeleton.get_bone_global_pose(bone_index)
			pose.origin = _skeleton.global_transform.affine_inverse() * _curr_positions[i]
			_skeleton.set_bone_global_pose(bone_index, pose)

## Ordered root-to-tip joints; captures the current pose on the next physics tick.
func set_joints(joints: Array[Node3D]) -> void:
	_joints = joints.duplicate()
	_mode = JointMode.JOINTS_ARRAY
	_skeleton = null
	_bone_names.clear()
	_bone_indices.clear()
	_initialized = false

## Bone names are ordered root-to-tip. Simulation and colliders use world space.
func set_skeleton(skeleton: Skeleton3D, bone_names: Array[String]) -> void:
	_skeleton = skeleton
	_bone_names = bone_names.duplicate()
	_mode = JointMode.SKELETON_BONES
	_joints.clear()
	_bone_indices.clear()
	for bone_name in bone_names:
		_bone_indices.append(skeleton.find_bone(bone_name) if is_instance_valid(skeleton) else -1)
	_initialized = false

## Radius is in world units; the anchored root is exempt from collisions.
func add_collider(center_node: Node3D, radius: float) -> void:
	if is_instance_valid(center_node) and radius > 0.0:
		_colliders.append({"center_node": center_node, "radius": radius})

func remove_collider(center_node: Node3D) -> void:
	for i in range(_colliders.size() - 1, -1, -1):
		if _colliders[i]["center_node"] == center_node:
			_colliders.remove_at(i)

func clear_colliders() -> void:
	_colliders.clear()

static func pick_mode(tier: int) -> String:
	return "bone_chain" if tier < 2 else "soft_body"

func get_joint_count() -> int:
	return _get_joint_count()

func get_joint_positions() -> Array[Vector3]:
	var result: Array[Vector3] = []
	if _initialized:
		return _curr_positions.duplicate()
	if _targets_valid():
		for i in range(_get_joint_count()):
			result.append(_get_joint_global_position(i))
	return result
