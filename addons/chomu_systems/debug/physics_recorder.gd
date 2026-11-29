extends Node
class_name ChomuPhysicsRecorder
## Records physics ticks locally, starting at frame 0. Scrubbing pauses capture.
## Resuming branches the timeline at the selected frame, discarding later ticks.

@export var recording: bool = true
@export var capacity: int = 300:
	set(value):
		capacity = maxi(1, value)
		_rebuild(_ordered_history())

var _tracked: Dictionary = {}
var _history: Array[Dictionary] = []
var _write_index: int = 0
var _next_frame: int = 0
var _scrubbing: bool = false

func track(body: RigidBody3D) -> void:
	if is_instance_valid(body):
		_tracked[body.get_instance_id()] = weakref(body)
		if _scrubbing:
			body.freeze = true

func _physics_process(_delta: float) -> void:
	if not recording or _scrubbing:
		return
	var states: Dictionary = {}
	for body_id in _tracked.keys():
		var body: RigidBody3D = _tracked[body_id].get_ref()
		if not is_instance_valid(body):
			_tracked.erase(body_id)
			continue
		states[body_id] = {
			"transform": body.global_transform,
			"linear_velocity": body.linear_velocity,
			"angular_velocity": body.angular_velocity,
			"sleeping": body.sleeping,
		}
	var snapshot: Dictionary = {"frame": _next_frame, "bodies": states}
	if _history.size() < capacity:
		_history.append(snapshot)
	else:
		_history[_write_index] = snapshot
	_write_index = (_write_index + 1) % capacity
	_next_frame += 1

func scrub(frame: int) -> void:
	var snapshot: Dictionary = _find_frame(frame)
	if snapshot.is_empty():
		return
	_scrubbing = true
	var states: Dictionary = snapshot["bodies"]
	for body_id in _tracked.keys():
		var body: RigidBody3D = _tracked[body_id].get_ref()
		if not is_instance_valid(body):
			continue
		body.freeze = true
		if states.has(body_id):
			body.global_transform = states[body_id]["transform"]

func resume(from_frame: int = -1) -> void:
	var target: int = frame_range().y if from_frame == -1 else from_frame
	var snapshot: Dictionary = _find_frame(target)
	if snapshot.is_empty():
		return
	var states: Dictionary = snapshot["bodies"]
	for body_id in _tracked.keys():
		var body: RigidBody3D = _tracked[body_id].get_ref()
		if not is_instance_valid(body):
			continue
		if states.has(body_id):
			var state: Dictionary = states[body_id]
			body.global_transform = state["transform"]
			body.freeze = false
			body.linear_velocity = state["linear_velocity"]
			body.angular_velocity = state["angular_velocity"]
			body.sleeping = state["sleeping"]
		else:
			body.freeze = false
	var retained: Array[Dictionary] = []
	for entry in _ordered_history():
		if int(entry["frame"]) <= target:
			retained.append(entry)
	_rebuild(retained)
	_next_frame = target + 1
	_scrubbing = false

## Returns (-1, -1) when empty; both endpoints are inclusive otherwise.
func frame_range() -> Vector2i:
	if _history.is_empty():
		return Vector2i(-1, -1)
	var oldest: int = _write_index if _history.size() == capacity else 0
	return Vector2i(int(_history[oldest]["frame"]), _next_frame - 1)

func dump(frame: int) -> String:
	var snapshot: Dictionary = _find_frame(frame)
	if snapshot.is_empty():
		return "Frame %d: unavailable" % frame
	var lines: PackedStringArray = PackedStringArray(["Frame %d" % frame])
	var states: Dictionary = snapshot["bodies"]
	for body_id in states:
		var state: Dictionary = states[body_id]
		lines.append("Body %s: transform=%s linear_velocity=%s angular_velocity=%s sleeping=%s" % [
			str(body_id), str(state["transform"]), str(state["linear_velocity"]),
			str(state["angular_velocity"]), str(state["sleeping"])])
	return "\n".join(lines)

func _find_frame(frame: int) -> Dictionary:
	for entry in _history:
		if int(entry["frame"]) == frame:
			return entry
	return {}

func _ordered_history() -> Array[Dictionary]:
	var ordered: Array[Dictionary] = []
	var total: int = _history.size()
	var oldest: int = 0
	# During a capacity change, locate the oldest entry independently of capacity.
	if total > 0:
		for index in total:
			if int(_history[index]["frame"]) < int(_history[oldest]["frame"]):
				oldest = index
	for offset in total:
		ordered.append(_history[(oldest + offset) % total])
	return ordered

func _rebuild(entries: Array[Dictionary]) -> void:
	_history = []
	for index in range(maxi(0, entries.size() - capacity), entries.size()):
		_history.append(entries[index])
	_write_index = _history.size() % capacity
