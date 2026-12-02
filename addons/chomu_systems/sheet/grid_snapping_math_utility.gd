extends RefCounted
class_name ChomuGridSnappingMathUtility
## Allocation-free world-space grid math for editor gizmos and pointer dragging.
## Grid layout: origin + integer cell coordinates * per-axis step. Zero steps
## and unset axis bits preserve that coordinate. Uses Godot's nearest `snapped`
## rounding, including its half-step tie behavior. Input positions must be finite.
## Vector3 math uses Godot's native implementation; no rendering or Nodes needed.

const AXIS_X: int = 1
const AXIS_Y: int = 2
const AXIS_Z: int = 4
const ALL_AXES: int = 7
const STATE_VERSION: int = 1

var _step: Vector3 = Vector3.ONE
var _origin: Vector3 = Vector3.ZERO
var _axes: int = ALL_AXES
var _dragging: bool = false
var _grab_offset: Vector3 = Vector3.ZERO

## Sets world units per axis, grid origin, and axis bitmask. Zero disables an
## axis. Rejects negative/nonfinite steps, nonfinite origins, or unknown bits
## without changing state. A successful configuration ends the current drag.
func configure(step: Vector3, origin: Vector3 = Vector3.ZERO, axes: int = ALL_AXES) -> bool:
	if not _valid_grid(step, origin, axes):
		return false
	_step = step
	_origin = origin
	_axes = axes
	end_drag()
	return true

## Returns the closest world grid point on enabled axes. Disabled coordinates
## are copied directly, avoiding origin-subtraction roundoff on those axes.
func snap_position(position: Vector3) -> Vector3:
	var result: Vector3 = position
	if (_axes & AXIS_X) != 0 and _step.x > 0.0:
		result.x = _origin.x + snappedf(position.x - _origin.x, _step.x)
	if (_axes & AXIS_Y) != 0 and _step.y > 0.0:
		result.y = _origin.y + snappedf(position.y - _origin.y, _step.y)
	if (_axes & AXIS_Z) != 0 and _step.z > 0.0:
		result.z = _origin.z + snappedf(position.z - _origin.z, _step.z)
	return result

## Quantizes a displacement about zero, ignoring the grid origin. Apply the
## same result to a group of objects to preserve their relative spacing.
func snap_delta(delta: Vector3) -> Vector3:
	var result: Vector3 = delta
	if (_axes & AXIS_X) != 0 and _step.x > 0.0:
		result.x = snappedf(delta.x, _step.x)
	if (_axes & AXIS_Y) != 0 and _step.y > 0.0:
		result.y = snappedf(delta.y, _step.y)
	if (_axes & AXIS_Z) != 0 and _step.z > 0.0:
		result.z = snappedf(delta.z, _step.z)
	return result

## Captures object-minus-pointer offset from a caller-provided world-space
## pick point. A new call replaces the previous drag. Invalid input is rejected.
func begin_drag(object_position: Vector3, pointer_position: Vector3) -> bool:
	var offset: Vector3 = object_position - pointer_position
	if not object_position.is_finite() or not pointer_position.is_finite() or not offset.is_finite():
		return false
	_grab_offset = offset
	_dragging = true
	return true

## Returns the snapped object position using the captured grab offset. The
## caller applies it to objects. Without an active drag, snaps the pointer.
## Snapping is absolute, so off-grid objects can move on the first update.
func drag_to(pointer_position: Vector3) -> Vector3:
	return snap_position(pointer_position + _grab_offset) if _dragging else snap_position(pointer_position)

## Clears the captured pointer offset; safe to call repeatedly.
func end_drag() -> void:
	_dragging = false
	_grab_offset = Vector3.ZERO

## Whether a pointer offset is currently captured.
func is_dragging() -> bool:
	return _dragging

## Returns an independent, versioned Variant Dictionary, suitable for
## FileAccess.store_var(): version:int, step/origin/grab_offset:Vector3,
## axes:int, dragging:bool. Includes an in-progress drag for exact resumption.
func save_state() -> Dictionary:
	return {"version": STATE_VERSION, "step": _step, "origin": _origin,
		"axes": _axes, "dragging": _dragging, "grab_offset": _grab_offset}

## Restores a complete save_state Dictionary atomically. Returns false for
## missing fields, wrong types, unsupported versions, or invalid grid values.
func load_state(state: Dictionary) -> bool:
	if typeof(state.get("version")) != TYPE_INT or state.get("version") != STATE_VERSION:
		return false
	if typeof(state.get("step")) != TYPE_VECTOR3 or typeof(state.get("origin")) != TYPE_VECTOR3:
		return false
	if typeof(state.get("axes")) != TYPE_INT or typeof(state.get("dragging")) != TYPE_BOOL:
		return false
	if typeof(state.get("grab_offset")) != TYPE_VECTOR3:
		return false
	var step: Vector3 = state["step"]
	var origin: Vector3 = state["origin"]
	var axes: int = state["axes"]
	var offset: Vector3 = state["grab_offset"]
	var dragging: bool = state["dragging"]
	if not _valid_grid(step, origin, axes) or not offset.is_finite():
		return false
	if not dragging and offset != Vector3.ZERO:
		return false
	_step = step
	_origin = origin
	_axes = axes
	_dragging = dragging
	_grab_offset = offset
	return true

static func _valid_grid(step: Vector3, origin: Vector3, axes: int) -> bool:
	return step.is_finite() and origin.is_finite() and step.x >= 0.0 and step.y >= 0.0 and step.z >= 0.0 and axes >= 0 and axes <= ALL_AXES
