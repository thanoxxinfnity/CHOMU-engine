extends RefCounted
class_name ChomuMaterialBasedFootstepDetector
## Call detect_step from an animation event or stride controller with a world-space foot point.
## Tag PhysicsMaterial resources with metadata "footstep_material_id" (String or StringName).
## Banks share AudioStream resources; this class allocates no players, buffers, or scene nodes.
## Saved state contains deterministic RNG/history only; configure the same banks before loading.

## Emitted once for each accepted step with the same event dictionary returned by detect_step.
signal footstep_detected(event: Dictionary)

const MATERIAL_ID_META: StringName = &"footstep_material_id"

## Used for untagged materials. Unknown tags remain in event.material_id and use this bank.
var default_material_id: StringName = &"default"
## Ray starts this far above foot_position; ray_length extends below foot_position (metres).
var ray_start_height: float = 0.05
var ray_length: float = 0.6
var collision_mask: int = 0xFFFFFFFF
## Ray direction and ground-normal reference; supports nonstandard gravity directions.
var up_direction: Vector3 = Vector3.UP
## Reject contacts whose normal dot up_direction is below this value.
var minimum_ground_dot: float = 0.25
## Speeds below this threshold (metres/second) produce no event.
var minimum_speed: float = 0.05
## Volume uses clamp(speed / reference_speed, 0, 1) times the bank gain.
var reference_speed: float = 4.0

var _banks: Dictionary = {}
var _last_clips: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func _init(seed_value: int = 1) -> void:
	reset_seed(seed_value)

## Reset clip/pitch randomness and clear the per-bank no-repeat clip history.
func reset_seed(seed_value: int) -> void:
	_rng.seed = seed_value
	_last_clips.clear()

## Register a bank with {clips: Array[AudioStream], gain, pitch_min, pitch_max}.
## The clip array is copied while AudioStream resources are shared. Invalid data preserves old bank.
## Consecutive selection avoids the previous entry when a bank has multiple clips.
func set_bank(material_id: StringName, clips: Array, gain: float = 1.0, pitch_min: float = 0.95, pitch_max: float = 1.05) -> bool:
	if material_id == &"" or clips.is_empty():
		return false
	if not is_finite(gain) or gain < 0.0 or not is_finite(pitch_min) or not is_finite(pitch_max):
		return false
	if pitch_min <= 0.0 or pitch_max < pitch_min:
		return false
	var copied_clips: Array[AudioStream] = []
	for clip: Variant in clips:
		if not (clip is AudioStream):
			return false
		copied_clips.append(clip as AudioStream)
	_banks[material_id] = {"clips": copied_clips, "gain": gain, "pitch_min": pitch_min, "pitch_max": pitch_max}
	_last_clips.erase(material_id)
	return true

## Remove a sound bank and its repeat history.
func remove_bank(material_id: StringName) -> bool:
	_last_clips.erase(material_id)
	return _banks.erase(material_id)

## Read metadata from a body physics-material override or the hit CollisionShape3D.
## shape_index is the `shape` field returned by intersect_ray; -1 checks only the body override.
func resolve_material_id(collider: Object, shape_index: int = -1) -> StringName:
	var material: PhysicsMaterial = null
	if collider is PhysicsBody3D:
		material = (collider as PhysicsBody3D).physics_material_override
	var result: StringName = _material_id(material)
	if result != default_material_id:
		return result
	if shape_index >= 0 and collider is CollisionObject3D:
		var owner_id: int = (collider as CollisionObject3D).shape_find_owner(shape_index)
		if owner_id >= 0:
			var owner_node: Node = (collider as CollisionObject3D).shape_owner_get_owner(owner_id)
			if owner_node != null:
				var shape_tag: Variant = owner_node.get_meta(MATERIAL_ID_META, default_material_id)
				if (shape_tag is String or shape_tag is StringName) and not str(shape_tag).is_empty():
					return StringName(shape_tag)
	return default_material_id

func _material_id(material: PhysicsMaterial) -> StringName:
	if material == null:
		return default_material_id
	var tag: Variant = material.get_meta(MATERIAL_ID_META, default_material_id)
	if (tag is String or tag is StringName) and not str(tag).is_empty():
		return StringName(tag)
	return default_material_id

## Raycast during a physics tick; exclude the character's RID to avoid self hits.
## Returns {} for misses, too-slow steps, invalid parameters, steep contacts, or missing banks.
## Successful event: material_id, bank_id, clip_index, stream, position, normal, collider_rid,
## speed, volume_linear, pitch_scale. Emits footstep_detected(event); playback is caller-owned.
func detect_step(space: PhysicsDirectSpaceState3D, foot_position: Vector3, speed: float, exclude: Array[RID] = []) -> Dictionary:
	if space == null or not foot_position.is_finite() or not is_finite(speed) or speed <= 0.0:
		return {}
	if not is_finite(minimum_speed) or minimum_speed < 0.0 or speed < minimum_speed:
		return {}
	if not is_finite(reference_speed) or reference_speed <= 0.0:
		return {}
	if not is_finite(ray_length) or ray_length <= 0.0 or not is_finite(ray_start_height) or ray_start_height < 0.0:
		return {}
	if not up_direction.is_finite() or up_direction.length_squared() < 0.000001:
		return {}
	if not is_finite(minimum_ground_dot) or minimum_ground_dot < 0.0 or minimum_ground_dot > 1.0:
		return {}
	var up: Vector3 = up_direction.normalized()
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		foot_position + up * ray_start_height, foot_position - up * ray_length, collision_mask, exclude)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return {}
	var normal: Vector3 = hit["normal"]
	if normal.dot(up) < minimum_ground_dot:
		return {}
	var collider: Object = hit["collider"]
	var material_id: StringName = resolve_material_id(collider, hit["shape"])
	var bank_id: StringName = material_id if _banks.has(material_id) else default_material_id
	if not _banks.has(bank_id):
		return {}
	var bank: Dictionary = _banks[bank_id]
	var clips: Array[AudioStream] = bank["clips"]
	var previous: int = _last_clips.get(bank_id, -1)
	var clip_index: int = 0
	if clips.size() > 1:
		if previous >= 0 and previous < clips.size():
			clip_index = _rng.randi_range(0, clips.size() - 2)
			if clip_index >= previous:
				clip_index += 1
		else:
			clip_index = _rng.randi_range(0, clips.size() - 1)
	_last_clips[bank_id] = clip_index
	var gain: float = bank["gain"]
	var pitch_min: float = bank["pitch_min"]
	var pitch_max: float = bank["pitch_max"]
	var event: Dictionary = {
		"material_id": material_id, "bank_id": bank_id, "clip_index": clip_index,
		"stream": clips[clip_index], "position": hit["position"], "normal": normal,
		"collider_rid": hit["rid"], "speed": speed,
		"volume_linear": gain * clampf(speed / reference_speed, 0.0, 1.0),
		"pitch_scale": _rng.randf_range(pitch_min, pitch_max)
	}
	footstep_detected.emit(event)
	return event

## Snapshot plain state values. Bank configuration/resources are owned by the caller.
func save_state() -> Dictionary:
	var history: Dictionary = {}
	for material_id: Variant in _last_clips:
		history[str(material_id)] = _last_clips[material_id]
	return {"version": 1, "rng_seed": _rng.seed, "rng_state": _rng.state, "last_clips": history}

## Restore a snapshot atomically; unknown bank IDs are valid for configure-after-load workflows.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != 1 or not (state.get("rng_seed") is int) or not (state.get("rng_state") is int):
		return false
	if not (state.get("last_clips") is Dictionary):
		return false
	var history: Dictionary = state["last_clips"]
	var restored: Dictionary = {}
	for material_id: Variant in history:
		if not (material_id is String or material_id is StringName) or str(material_id).is_empty():
			return false
		var index: Variant = history[material_id]
		if not (index is int) or index < 0:
			return false
		restored[StringName(material_id)] = index
	_rng.seed = state["rng_seed"]
	_rng.state = state["rng_state"]
	_last_clips = restored
	return true
