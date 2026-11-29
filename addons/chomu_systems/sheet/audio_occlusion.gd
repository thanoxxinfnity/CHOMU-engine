extends RefCounted
class_name ChomuAudioOcclusion
## Physics-based, multi-ray audio obstruction with independent smoothed source state.
## Call query_source during _physics_process with world-space endpoints. Each ray
## contributes one blocked/clear vote; geometry thickness does not multiply loss.
## Assign each emitter a stable source_id. No scene nodes or audio buses are owned.

signal occlusion_changed(source_id: StringName, occlusion: float)

const TRACE_ZONE := "Audio occlusion/Core implementation"
const DEFAULTS := {
	"ray_count": 5,
	"aperture_radius": 0.25,
	"collision_mask": 1,
	"collide_with_areas": false,
	"occluded_volume_db": -24.0,
	"clear_cutoff_hz": 20000.0,
	"occluded_cutoff_hz": 800.0,
	"attack_seconds": 0.08,
	"release_seconds": 0.3,
}

var _config: Dictionary = DEFAULTS.duplicate(true)
var _sources: Dictionary = {}
var _trace_begin: Callable
var _trace_end: Callable

## Updates recognized settings, retaining unspecified values and clamping limits.
## ray_count: 1..33; aperture_radius: meters; collision_mask: physics layers.
## attack/release_seconds are exponential time constants; zero means immediate.
func configure(settings: Dictionary) -> void:
	for key in DEFAULTS:
		if settings.has(key) and _numeric(settings[key]) and key != "collide_with_areas":
			_config[key] = settings[key]
	if settings.get("collide_with_areas") is bool:
		_config["collide_with_areas"] = settings["collide_with_areas"]
	_config["ray_count"] = clampi(int(_config["ray_count"]), 1, 33)
	_config["collision_mask"] = int(_config["collision_mask"]) & 0xFFFFFFFF
	_config["aperture_radius"] = maxf(0.0, float(_config["aperture_radius"]))
	_config["occluded_volume_db"] = clampf(float(_config["occluded_volume_db"]), -80.0, 0.0)
	_config["clear_cutoff_hz"] = clampf(float(_config["clear_cutoff_hz"]), 20.0, 20500.0)
	_config["occluded_cutoff_hz"] = clampf(float(_config["occluded_cutoff_hz"]), 20.0, float(_config["clear_cutoff_hz"]))
	for key in ["attack_seconds", "release_seconds"]:
		_config[key] = maxf(0.0, float(_config[key]))

## Returns a detached copy of all effective settings.
func get_configuration() -> Dictionary:
	return _config.duplicate(true)

## Optional Tracy adapter: begin receives TRACE_ZONE; end receives no arguments.
## Both callbacks must be valid to enable tracing. Query calls are synchronous.
func set_trace_callbacks(begin: Callable, end: Callable) -> void:
	_trace_begin = begin
	_trace_end = end

## Returns the blocked-ray fraction without changing source state. Rays run from
## listener to a deterministic center-plus-disk pattern around the emitter.
## Exclude listener/emitter collision RIDs to prevent self-occlusion. Bodies are
## enabled; Areas are opt-in. Zero-distance endpoints are always unobstructed.
func sample_geometry(space: PhysicsDirectSpaceState3D, listener: Vector3, emitter: Vector3, exclude: Array[RID] = []) -> float:
	if space == null or not listener.is_finite() or not emitter.is_finite():
		return 0.0
	var offset := emitter - listener
	if offset.length_squared() < 0.00000001:
		return 0.0
	var forward := offset.normalized()
	var reference := Vector3.UP if absf(forward.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var side := forward.cross(reference).normalized()
	var up := side.cross(forward).normalized()
	var ray_count: int = _config["ray_count"]
	var radius: float = _config["aperture_radius"]
	var blocked := 0
	var parameters := PhysicsRayQueryParameters3D.new()
	parameters.from = listener
	parameters.collision_mask = int(_config["collision_mask"])
	parameters.exclude = exclude
	parameters.collide_with_areas = bool(_config["collide_with_areas"])
	parameters.collide_with_bodies = true
	parameters.hit_from_inside = true
	for ray_index in ray_count:
		var target := emitter
		if ray_index > 0:
			var angle := TAU * float(ray_index - 1) / float(ray_count - 1)
			target += radius * (side * cos(angle) + up * sin(angle))
		parameters.to = target
		if not space.intersect_ray(parameters).is_empty():
			blocked += 1
	return float(blocked) / float(ray_count)

## Measures and updates one emitter; delta_seconds is elapsed simulation time.
## First observation initializes immediately, avoiding a clear-audio startup leak.
func query_source(source_id: StringName, space: PhysicsDirectSpaceState3D, listener: Vector3, emitter: Vector3, delta_seconds: float, exclude: Array[RID] = []) -> Dictionary:
	var tracing := _trace_begin.is_valid() and _trace_end.is_valid()
	if tracing:
		_trace_begin.call(TRACE_ZONE)
	var measured := sample_geometry(space, listener, emitter, exclude)
	var output := update_source(source_id, measured, delta_seconds)
	if tracing:
		_trace_end.call()
	return output

## Updates from an externally supplied blocked fraction (e.g. a cached physics
## query). Output layout: measured, occlusion (0..1), volume_db, linear_gain,
## cutoff_hz. Filtering interpolates logarithmically; attenuation is linear in dB.
## Negative/nonfinite time freezes established state. No RNG or rendering needed.
func update_source(source_id: StringName, measured: float, delta_seconds: float) -> Dictionary:
	var previous: float = _sources.get(String(source_id), 0.0)
	var target := clampf(measured, 0.0, 1.0) if is_finite(measured) else previous
	var current := target
	if _sources.has(String(source_id)):
		var seconds: float = _config["attack_seconds"] if target > previous else _config["release_seconds"]
		var elapsed := maxf(delta_seconds, 0.0) if is_finite(delta_seconds) else 0.0
		var weight := 0.0
		if elapsed > 0.0:
			weight = 1.0 - exp(-elapsed / seconds) if seconds > 0.0 else 1.0
		current = lerpf(previous, target, weight)
	_sources[String(source_id)] = current
	var decibels := float(_config["occluded_volume_db"]) * current
	var cutoff := exp(lerpf(log(float(_config["clear_cutoff_hz"])), log(float(_config["occluded_cutoff_hz"])), current))
	if not is_equal_approx(previous, current):
		occlusion_changed.emit(source_id, current)
	return {"measured": target, "occlusion": current, "volume_db": decibels, "linear_gain": db_to_linear(decibels), "cutoff_hz": cutoff}

## Applies output relative to a fixed dry volume, never accumulating attenuation.
## low_pass must be installed on the player's dedicated audio bus by the caller;
## sharing that resource/bus intentionally shares its filtering across players.
func apply_output(player: AudioStreamPlayer3D, low_pass: AudioEffectLowPassFilter, output: Dictionary, dry_volume_db: float = 0.0) -> void:
	if is_instance_valid(player):
		player.volume_db = dry_volume_db + float(output.get("volume_db", 0.0))
	if low_pass != null:
		low_pass.cutoff_hz = float(output.get("cutoff_hz", _config["clear_cutoff_hz"]))

## Removes a retired emitter; reset clears all smoothing history.
func remove_source(source_id: StringName) -> bool:
	return _sources.erase(String(source_id))

func reset() -> void:
	_sources.clear()

## Versioned, detached, JSON-compatible snapshot: configuration and source_id ->
## smoothed fraction. Physics objects, callbacks and audio resources are not saved.
func save_state() -> Dictionary:
	return {"version": 1, "configuration": get_configuration(), "sources": _sources.duplicate(true)}

## Atomically restores a snapshot; rejects malformed/nonfinite source state.
## Trace adapters and signal connections remain attached to this instance.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != 1 or not state.get("configuration") is Dictionary or not state.get("sources") is Dictionary:
		return false
	var settings: Dictionary = state["configuration"]
	for key in DEFAULTS:
		if not settings.has(key):
			return false
		if key == "collide_with_areas":
			if not settings[key] is bool:
				return false
		elif not _numeric(settings[key]):
			return false
	var restored: Dictionary = state["sources"]
	for key in restored:
		if not key is String or not _numeric(restored[key]):
			return false
		var amount: float = restored[key]
		if amount < 0.0 or amount > 1.0:
			return false
	_config = DEFAULTS.duplicate(true)
	configure(settings)
	_sources = restored.duplicate(true)
	return true

func _numeric(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))
