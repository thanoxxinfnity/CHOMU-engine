extends RefCounted
class_name ChomuCameraCollisionAvoidanceRaycaster
## Physics-only third-person camera boom collision solver. Call solve() during a
## physics tick with the player focus and the unobstructed camera world position.
## Retraction is immediate; recovery uses frame-rate independent exponential damping.
## Nine parallel rays sample a circular camera footprint (not a swept sphere).
## Thin objects between samples can be missed; increase world collision thickness
## or reduce the footprint for tight spaces. No scene nodes or random state are owned.

const STATE_VERSION: int = 1
const RAY_OFFSETS: Array[Vector2] = [
	Vector2.ZERO, Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN,
	Vector2(0.70710678, 0.70710678), Vector2(-0.70710678, 0.70710678),
	Vector2(0.70710678, -0.70710678), Vector2(-0.70710678, -0.70710678),
]

var _settings: Dictionary = {
	"collision_mask": 1,
	"camera_radius": 0.15,
	"wall_margin": 0.05,
	"return_speed": 8.0,
	"collide_with_bodies": true,
	"collide_with_areas": false,
}
var _initialized: bool = false
var _distance: float = 0.0
var _query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()

## Merge settings atomically. Keys: collision_mask (u32), camera_radius and
## wall_margin (world units >= 0), return_speed (1/seconds >= 0), and booleans
## collide_with_bodies / collide_with_areas. Unknown or invalid keys reject the edit.
## A zero radius casts only the center ray; zero return_speed freezes recovery.
func configure(settings: Dictionary) -> bool:
	var candidate: Dictionary = _settings.duplicate()
	for key: Variant in settings:
		if not candidate.has(key):
			return false
		candidate[key] = settings[key]
	if not _valid_settings(candidate):
		return false
	_settings = candidate
	return true

## Return an independent copy of the effective configuration.
func get_settings() -> Dictionary:
	return _settings.duplicate()

## Forget recovery history, e.g. after teleportation or switching camera rigs.
## The next solve snaps to the newly measured safe distance.
func reset() -> void:
	_initialized = false
	_distance = 0.0

## Current boom length after the last solve, in world units.
func get_distance() -> float:
	return _distance

## Return a safe camera world position along focus -> desired_position. Exclude
## the player's collision RIDs on every call. The mask and area/body flags apply
## to every ray. A focus inside a collider retracts to the focus (no depenetration).
## Collision clearance overrides recovery smoothing, even for zero delta.
## Negative delta is treated as zero. Inputs must be finite; a null space or bad
## inputs return the finite focus (or zero) and reset history. Run on physics ticks.
func solve(space: PhysicsDirectSpaceState3D, focus: Vector3, desired_position: Vector3,
		delta: float, exclusions: Array[RID] = []) -> Vector3:
	if space == null or not focus.is_finite() or not desired_position.is_finite() or not is_finite(delta):
		reset()
		return focus if focus.is_finite() else Vector3.ZERO
	var boom: Vector3 = desired_position - focus
	var desired_distance: float = boom.length()
	if desired_distance <= 0.000001:
		_initialized = true
		_distance = 0.0
		return focus
	var direction: Vector3 = boom / desired_distance
	var reference: Vector3 = Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var horizontal: Vector3 = direction.cross(reference).normalized()
	var vertical: Vector3 = horizontal.cross(direction).normalized()
	var radius: float = _settings["camera_radius"]
	var margin: float = _settings["wall_margin"]
	var safe_distance: float = desired_distance
	_query.collision_mask = int(_settings["collision_mask"])
	_query.collide_with_bodies = bool(_settings["collide_with_bodies"])
	_query.collide_with_areas = bool(_settings["collide_with_areas"])
	_query.hit_from_inside = true
	_query.hit_back_faces = true
	_query.exclude = exclusions
	var ray_count: int = 1 if radius == 0.0 else RAY_OFFSETS.size()
	for index: int in ray_count:
		var offset: Vector2 = RAY_OFFSETS[index]
		var origin: Vector3 = focus + radius * (horizontal * offset.x + vertical * offset.y)
		_query.from = origin
		_query.to = origin + boom
		var hit: Dictionary = space.intersect_ray(_query)
		if not hit.is_empty():
			var hit_position: Vector3 = hit["position"]
			var hit_distance: float = (hit_position - origin).dot(direction)
			safe_distance = minf(safe_distance, maxf(0.0, hit_distance - margin))
	# RIDs belong to the caller/world and must not be retained between solves.
	_query.exclude = []
	if not _initialized or safe_distance <= _distance:
		_distance = safe_distance
	else:
		var speed: float = _settings["return_speed"]
		var weight: float = 1.0 - exp(-speed * maxf(delta, 0.0))
		_distance = minf(safe_distance, lerpf(_distance, safe_distance, weight))
	_initialized = true
	return focus + direction * _distance

## Portable state: version, settings, initialized, distance. No nodes, RIDs, or
## query objects are serialized. The next solve rechecks physics before recovery.
func save_state() -> Dictionary:
	return {
		"version": STATE_VERSION,
		"settings": get_settings(),
		"initialized": _initialized,
		"distance": _distance,
	}

## Restore a save_state Dictionary atomically. Also accepts JSON-decoded state.
## Returns false for unsupported versions, missing keys, or invalid numeric data.
func load_state(state: Dictionary) -> bool:
	var version: Variant = state.get("version")
	if not _is_number(version) or float(version) != float(STATE_VERSION):
		return false
	var settings: Variant = state.get("settings")
	if not settings is Dictionary or not _valid_settings(settings):
		return false
	var initialized: Variant = state.get("initialized")
	var distance: Variant = state.get("distance")
	if not initialized is bool or not _is_number(distance):
		return false
	if not is_finite(float(distance)) or float(distance) < 0.0:
		return false
	_settings = settings.duplicate()
	_initialized = initialized
	_distance = float(distance)
	return true

func _valid_settings(settings: Dictionary) -> bool:
	if settings.size() != _settings.size():
		return false
	for key: Variant in _settings:
		if not settings.has(key):
			return false
	for key: String in ["camera_radius", "wall_margin", "return_speed"]:
		var value: Variant = settings[key]
		if not _is_number(value) or not is_finite(float(value)) or float(value) < 0.0:
			return false
	var mask: Variant = settings["collision_mask"]
	if not _is_number(mask) or not is_finite(float(mask)):
		return false
	if float(mask) < 0.0 or float(mask) > 4294967295.0 or float(mask) != floor(float(mask)):
		return false
	return settings["collide_with_bodies"] is bool and settings["collide_with_areas"] is bool

func _is_number(value: Variant) -> bool:
	return value is int or value is float
