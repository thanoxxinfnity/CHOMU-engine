extends RefCounted
class_name ChomuCrouchProne

## Emitted after a pose transition completes.
signal pose_changed(pose: int)
## Emitted when an attempted pose change cannot fit in the available space.
signal pose_blocked(pose: int)

enum Pose { STANDING, CROUCHING, PRONE }

## Pose dimensions and movement multipliers. Capsule height includes its hemispheres.
var poses: Dictionary = {
	Pose.STANDING: {"height": 1.8, "radius": 0.35, "speed": 1.0},
	Pose.CROUCHING: {"height": 1.2, "radius": 0.35, "speed": 0.65},
	Pose.PRONE: {"height": 0.7, "radius": 0.35, "speed": 0.35}
}
## Duration in seconds for smooth pose changes; zero applies immediately.
var transition_time: float = 0.2
## Current interpolated capsule height.
var current_height: float = 1.8
## Current interpolated capsule radius.
var current_radius: float = 0.35
## Current interpolated movement speed multiplier.
var speed_multiplier: float = 1.0
## Currently requested/completed pose.
var current_pose: int = Pose.STANDING

var _body: CollisionObject3D
var _shape_node: CollisionShape3D
var _from_height: float = 1.8
var _from_radius: float = 0.35
var _from_speed: float = 1.0
var _target_height: float = 1.8
var _target_radius: float = 0.35
var _target_speed: float = 1.0
var _elapsed: float = 0.0
var _transitioning: bool = false

## Attach the system to a body and its capsule CollisionShape3D.
func setup(body: CollisionObject3D, capsule_node: CollisionShape3D) -> void:
	_body = body
	_shape_node = capsule_node
	_sync_shape()

## Request a pose. Rising to a taller pose is rejected when its capsule overlaps world geometry.
func request_pose(pose: int) -> bool:
	if not poses.has(pose):
		return false
	var data: Dictionary = poses[pose]
	var height: float = float(data.get("height", current_height))
	var radius: float = float(data.get("radius", current_radius))
	var speed: float = float(data.get("speed", speed_multiplier))
	if height > current_height and not _has_clearance(height, radius):
		pose_blocked.emit(pose)
		return false
	current_pose = pose
	_from_height = current_height
	_from_radius = current_radius
	_from_speed = speed_multiplier
	_target_height = height
	_target_radius = radius
	_target_speed = speed
	_elapsed = 0.0
	_transitioning = transition_time > 0.0
	if not _transitioning:
		current_height = height
		current_radius = radius
		speed_multiplier = speed
		_sync_shape()
		pose_changed.emit(pose)
	return true

## Advance an active transition by delta seconds.
func update(delta: float) -> void:
	if not _transitioning:
		return
	_elapsed = minf(_elapsed + maxf(delta, 0.0), transition_time)
	var alpha: float = clampf(_elapsed / transition_time, 0.0, 1.0)
	current_height = lerpf(_from_height, _target_height, alpha)
	current_radius = lerpf(_from_radius, _target_radius, alpha)
	speed_multiplier = lerpf(_from_speed, _target_speed, alpha)
	_sync_shape()
	if alpha >= 1.0:
		_transitioning = false
		pose_changed.emit(current_pose)

## Return a serializable snapshot of the pose and transition state.
func save_state() -> Dictionary:
	return {"pose": current_pose, "height": current_height, "radius": current_radius,
		"speed": speed_multiplier, "transitioning": _transitioning, "elapsed": _elapsed,
		"from_height": _from_height, "from_radius": _from_radius, "from_speed": _from_speed,
		"target_height": _target_height, "target_radius": _target_radius, "target_speed": _target_speed}

## Restore a snapshot produced by save_state.
func load_state(state: Dictionary) -> void:
	current_pose = int(state.get("pose", Pose.STANDING))
	current_height = float(state.get("height", 1.8))
	current_radius = float(state.get("radius", 0.35))
	speed_multiplier = float(state.get("speed", 1.0))
	_transitioning = bool(state.get("transitioning", false))
	_elapsed = float(state.get("elapsed", 0.0))
	var target: Dictionary = poses.get(current_pose, poses[Pose.STANDING])
	_target_height = float(state.get("target_height", target.get("height", current_height)))
	_target_radius = float(state.get("target_radius", target.get("radius", current_radius)))
	_target_speed = float(state.get("target_speed", target.get("speed", speed_multiplier)))
	_from_height = float(state.get("from_height", current_height))
	_from_radius = float(state.get("from_radius", current_radius))
	_from_speed = float(state.get("from_speed", speed_multiplier))
	_sync_shape()

func _sync_shape() -> void:
	if _shape_node == null or _shape_node.shape == null:
		return
	var capsule := _shape_node.shape as CapsuleShape3D
	if capsule == null:
		return
	capsule.height = maxf(current_height, current_radius * 2.0)
	capsule.radius = current_radius
	_shape_node.position.y = current_height * 0.5

func _has_clearance(height: float, radius: float) -> bool:
	if _body == null or _shape_node == null or not _body.is_inside_tree():
		return true
	var space := _body.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = maxf(height, radius * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	var shape_transform := _shape_node.global_transform
	shape_transform.origin.y += (height - current_height) * 0.5
	query.transform = shape_transform
	query.exclude = [_body.get_rid()]
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hits: Array[Dictionary] = space.intersect_shape(query, 1)
	return hits.is_empty()
