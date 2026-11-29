extends RefCounted
class_name ChomuAudioOcclusionObstruction
## Per-emitter, deterministic acoustic visibility controller. All distances are metres,
## losses are amplitude dB, frequencies Hz, and time seconds. No rendering is used.
## Call sample() during physics ticks, then apply_to() with a dedicated emitter bus
## low-pass effect. Sharing that effect between emitters shares their filtering.
## Pure GDScript schedules bounded rays; Godot's native audio effect performs DSP.
## There is no GDScript NEON intrinsic path or per-sample GDScript audio processing.
## Attach a `chomu_acoustics` Dictionary to collision objects to override loss_db
## and cutoff_hz. Each object contributes once per ray, including thick objects.
## This transmission/parallel-path model approximates obstruction, not diffraction
## or reverb. Central blockage is obstruction; blocked-ray coverage is occlusion.

const DEFAULTS: Dictionary = {
	"ray_count": 5, "max_layers": 4, "radius": 0.25,
	"collision_mask": 0xFFFFFFFF, "loss_db": 12.0, "cutoff_hz": 1200.0,
	"open_cutoff_hz": 20000.0, "attack_seconds": 0.05, "release_seconds": 0.2,
}
const OFFSETS: Array[Vector2] = [Vector2.ZERO, Vector2.RIGHT, Vector2.LEFT,
	Vector2.UP, Vector2.DOWN, Vector2(0.707107, 0.707107),
	Vector2(-0.707107, 0.707107), Vector2(0.707107, -0.707107),
	Vector2(-0.707107, -0.707107)]

var _settings: Dictionary = DEFAULTS.duplicate()
var _current: Dictionary = {}
var _target: Dictionary = {}

func _init(settings: Dictionary = {}) -> void:
	configure(settings)
	reset()

## Merge settings. Work is bounded to 1..9 rays and 1..8 collision objects/ray.
## Changing settings resets the envelope; configure before starting a voice.
func configure(settings: Dictionary) -> void:
	for key: String in DEFAULTS:
		if settings.has(key):
			_settings[key] = _number(settings[key], float(DEFAULTS[key]))
	_settings["ray_count"] = clampi(int(_settings["ray_count"]), 1, 9)
	_settings["max_layers"] = clampi(int(_settings["max_layers"]), 1, 8)
	_settings["collision_mask"] = int(_settings["collision_mask"]) & 0xFFFFFFFF
	_settings["radius"] = clampf(float(_settings["radius"]), 0.0, 100.0)
	_settings["loss_db"] = clampf(float(_settings["loss_db"]), 0.0, 80.0)
	_settings["open_cutoff_hz"] = clampf(float(_settings["open_cutoff_hz"]), 20.0, 20000.0)
	_settings["cutoff_hz"] = clampf(float(_settings["cutoff_hz"]), 20.0, float(_settings["open_cutoff_hz"]))
	for key: String in ["attack_seconds", "release_seconds"]:
		_settings[key] = clampf(float(_settings[key]), 0.0, 60.0)
	reset()

## Returns a detached settings Dictionary; callers cannot mutate internal state.
func get_settings() -> Dictionary:
	return _settings.duplicate(true)

## Reset to unoccluded audio, including the smoothing target.
func reset() -> void:
	_current = {"gain": 1.0, "cutoff_hz": float(_settings["open_cutoff_hz"]),
		"occlusion": 0.0, "obstruction": 0.0}
	_target = _current.duplicate()

## Query static/dynamic physics bodies. Exclude the listener and emitter RIDs.
## Layers add dB loss and take the lowest cutoff; parallel rays mix amplitudes.
## At the layer budget, the last measured transmission is retained conservatively.
## Coincident endpoints immediately reset to neutral without normalizing zero.
func sample(space: PhysicsDirectSpaceState3D, listener: Vector3, emitter: Vector3,
		delta: float, exclude: Array[RID] = []) -> Dictionary:
	var direction: Vector3 = emitter - listener
	if direction.length_squared() <= 0.00000001:
		reset()
		return get_state()
	if space == null or not listener.is_finite() or not emitter.is_finite():
		return get_state()
	direction = direction.normalized()
	var reference: Vector3 = Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var side: Vector3 = direction.cross(reference).normalized()
	var up: Vector3 = side.cross(direction).normalized()
	var paths: Array[Dictionary] = []
	for ray_index: int in int(_settings["ray_count"]):
		var offset: Vector2 = OFFSETS[ray_index] * float(_settings["radius"])
		var endpoint: Vector3 = emitter + side * offset.x + up * offset.y
		var skipped: Array[RID] = exclude.duplicate()
		var loss: float = 0.0
		var cutoff: float = float(_settings["open_cutoff_hz"])
		var blocked: bool = false
		for layer_index: int in int(_settings["max_layers"]):
			var query := PhysicsRayQueryParameters3D.create(listener, endpoint, int(_settings["collision_mask"]), skipped)
			query.hit_from_inside = true
			var hit: Dictionary = space.intersect_ray(query)
			if hit.is_empty():
				break
			blocked = true
			var material: Dictionary = {}
			var collider: Object = hit.get("collider")
			if is_instance_valid(collider):
				var metadata: Variant = collider.get_meta("chomu_acoustics", {})
				if metadata is Dictionary:
					material = metadata
			loss += clampf(_number(material.get("loss_db"), float(_settings["loss_db"])), 0.0, 80.0)
			cutoff = minf(cutoff, clampf(_number(material.get("cutoff_hz"), float(_settings["cutoff_hz"])), 20.0, float(_settings["open_cutoff_hz"])))
			skipped.append(hit["rid"])
		paths.append({"blocked": blocked, "loss_db": loss, "cutoff_hz": cutoff})
	return advance(paths, delta)

## Deterministic injection API for portals, cached visibility, or tests. Each path
## is {blocked: bool, loss_db: float, cutoff_hz: float}; path 0 is the direct ray.
## Empty input means clear. At most nine paths are consumed. Gain averages in
## linear amplitude; cutoff averages logarithmically weighted by transmitted gain.
## delta <= 0 freezes the envelope; zero attack/release snaps on positive delta.
func advance(paths: Array[Dictionary], delta: float) -> Dictionary:
	var count: int = mini(paths.size(), 9)
	var gain_sum: float = 0.0
	var log_sum: float = 0.0
	var blocked_count: int = 0
	var open_cutoff: float = float(_settings["open_cutoff_hz"])
	for index: int in count:
		var path: Dictionary = paths[index]
		var blocked: bool = bool(path.get("blocked", false))
		var gain: float = 1.0
		var cutoff: float = open_cutoff
		if blocked:
			blocked_count += 1
			gain = db_to_linear(clampf(-_number(path.get("loss_db"), float(_settings["loss_db"])), -80.0, 0.0))
			cutoff = clampf(_number(path.get("cutoff_hz"), float(_settings["cutoff_hz"])), 20.0, open_cutoff)
		gain_sum += gain
		log_sum += gain * log(cutoff)
	_target = {"gain": gain_sum / float(count) if count > 0 else 1.0,
		"cutoff_hz": exp(log_sum / gain_sum) if count > 0 else open_cutoff,
		"occlusion": float(blocked_count) / float(count) if count > 0 else 0.0,
		"obstruction": 1.0 if count > 0 and bool(paths[0].get("blocked", false)) else 0.0}
	var seconds: float = maxf(_number(delta, 0.0), 0.0)
	var closing: bool = float(_target["gain"]) < float(_current["gain"]) or float(_target["cutoff_hz"]) < float(_current["cutoff_hz"]) - 0.001
	var tau: float = float(_settings["attack_seconds"] if closing else _settings["release_seconds"])
	var weight: float = (1.0 - exp(-seconds / tau) if tau > 0.0 else 1.0) if seconds > 0.0 else 0.0
	for key: String in ["gain", "occlusion", "obstruction"]:
		_current[key] = lerpf(float(_current[key]), float(_target[key]), weight)
	_current["cutoff_hz"] = exp(lerpf(log(float(_current["cutoff_hz"])), log(float(_target["cutoff_hz"])), weight))
	return get_state()

## Current envelope: gain [0.0001,1], cutoff_hz, occlusion and obstruction [0,1].
func get_state() -> Dictionary:
	return _current.duplicate()

## Apply to an existing player and its dedicated AudioEffectLowPassFilter.
## dry_volume_db is supplied each call, so attenuation never accumulates.
func apply_to(player: AudioStreamPlayer3D, low_pass: AudioEffectLowPassFilter,
		dry_volume_db: float = 0.0) -> void:
	if is_instance_valid(player):
		player.volume_db = _number(dry_volume_db, 0.0) + linear_to_db(float(_current["gain"]))
	if low_pass != null:
		low_pass.cutoff_hz = float(_current["cutoff_hz"])

## Versioned, detached, JSON-compatible snapshot including pending smoothing.
func save_state() -> Dictionary:
	return {"version": 1, "settings": get_settings(), "current": get_state(), "target": _target.duplicate()}

## Transactional restore. Malformed/unsupported snapshots return false unchanged.
func load_state(data: Dictionary) -> bool:
	if data.get("version") != 1 or not data.get("settings") is Dictionary:
		return false
	var settings: Dictionary = data["settings"]
	for key: String in DEFAULTS:
		if not settings.has(key) or not _valid_number(settings[key]):
			return false
	var ceiling: float = float(settings["open_cutoff_hz"])
	if ceiling < 20.0 or ceiling > 20000.0:
		return false
	for label: String in ["current", "target"]:
		if not data.get(label) is Dictionary:
			return false
		var envelope: Dictionary = data[label]
		for key: String in ["gain", "cutoff_hz", "occlusion", "obstruction"]:
			if not envelope.has(key) or not _valid_number(envelope[key]):
				return false
		if float(envelope["gain"]) < 0.000099 or float(envelope["gain"]) > 1.000001:
			return false
		if float(envelope["cutoff_hz"]) < 19.999 or float(envelope["cutoff_hz"]) > ceiling + 0.001:
			return false
		for key: String in ["occlusion", "obstruction"]:
			if float(envelope[key]) < 0.0 or float(envelope[key]) > 1.0:
				return false
	configure(settings)
	_current = data["current"].duplicate()
	_target = data["target"].duplicate()
	return true

static func _valid_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))

static func _number(value: Variant, fallback: float) -> float:
	return float(value) if _valid_number(value) else fallback
