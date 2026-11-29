extends Node
class_name ChomuLightExposure

## F-41 (Partial): CPU light estimates, not GPU luminance readback.
## Evaluates one marker/BoneAttachment3D per physics tick and publishes its
## result on the following tick. A full refresh takes targets.size() ticks.
const LightProbe := preload("res://addons/chomu_systems/core/light_probe.gd")

@export var targets: Array[Node3D] = []
## Compatibility alias for existing scenes and callers.
@export var sample_points: Array[Node3D]:
	get:
		return targets
	set(value):
		targets = value
@export var ambient_level: float = 0.02
## True: (mean + maximum) / 2; false: ordinary mean.
@export var weight_max: bool = true

var _current_index: int = 0
var _point_values: Array[float] = []
var _tracked_targets: Array[Node3D] = []
var _cached_exposure: float = 0.02
var _pending_index: int = -1
var _pending_value: float = 0.0
var _samples_this_frame: int = 0
var _total_samples: int = 0

func _ready() -> void:
	_initialize_values()

func _initialize_values() -> void:
	_tracked_targets = targets.duplicate()
	_point_values.clear()
	for i in targets.size():
		_point_values.append(ambient_level)
	_current_index = 0
	_pending_index = -1
	_cached_exposure = ambient_level

func _physics_process(_delta: float) -> void:
	_samples_this_frame = 0
	# Identity comparison also handles replacements/reordering at the same size.
	if _tracked_targets != targets:
		_initialize_values()
	if targets.is_empty():
		_cached_exposure = ambient_level
		return
	if _pending_index >= 0:
		_point_values[_pending_index] = _pending_value
		_pending_index = -1
	for i in targets.size():
		if not is_instance_valid(targets[i]) or not targets[i].is_inside_tree():
			_point_values[i] = ambient_level
	_calculate_exposure()
	_update_single_sample()

func _update_single_sample() -> void:
	var target: Node3D = targets[_current_index]
	if is_instance_valid(target) and target.is_inside_tree():
		_pending_value = LightProbe.estimate(get_tree(), target.global_position,
			target.get_world_3d().direct_space_state, ambient_level)
		_pending_index = _current_index
		_samples_this_frame += 1
		_total_samples += 1
	_current_index = (_current_index + 1) % targets.size()

func _calculate_exposure() -> void:
	var peak: float = _point_values[0]
	var total: float = 0.0
	for value in _point_values:
		peak = maxf(peak, value)
		total += value
	var mean: float = total / float(_point_values.size())
	_cached_exposure = (mean + peak) * 0.5 if weight_max else mean

## Latest published aggregate; readings can be up to N physics ticks old.
func exposure() -> float:
	return _cached_exposure

func visibility_for(observer_dist: float) -> float:
	return exposure() / (1.0 + maxf(observer_dist, 0.0) * 0.1)
