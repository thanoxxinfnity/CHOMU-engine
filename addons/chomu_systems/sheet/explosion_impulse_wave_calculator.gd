extends RefCounted
class_name ChomuExplosionImpulseWaveCalculator
## Instantaneous spherical blast using world-space body centers and central impulses.
## Impulse is in N*s (mass affects velocity through Godot's physics solver).
## Full strength inside inner_radius; outside it, strength * (1 - t)^falloff_power.
## The outer boundary receives zero impulse. An exact-center target is pushed UP.
## Deterministic calculations, no rendering or random state. PackedVector3Array batches
## keep storage compact and use Godot's native vector math; no GDScript SIMD/NEON API.

var _radius: float = 10.0
var _inner_radius: float = 0.0
var _strength: float = 100.0
var _falloff_power: float = 1.0
var _collision_mask: int = 0xFFFFFFFF

## Atomically update any subset of radius, inner_radius, strength, falloff_power,
## collision_mask. Unknown keys or invalid values return false without changes.
func configure(settings: Dictionary) -> bool:
	for key in settings:
		if key not in ["radius", "inner_radius", "strength", "falloff_power", "collision_mask"]:
			return false
		var value = settings[key]
		if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
			return false
		if not is_finite(float(value)):
			return false
		if key == "collision_mask" and typeof(value) != TYPE_INT:
			return false
	var radius: float = settings.get("radius", _radius)
	var inner: float = settings.get("inner_radius", _inner_radius)
	var strength: float = settings.get("strength", _strength)
	var power: float = settings.get("falloff_power", _falloff_power)
	var mask: int = settings.get("collision_mask", _collision_mask)
	if radius <= 0.0 or inner < 0.0 or inner >= radius or strength < 0.0 or power <= 0.0:
		return false
	if mask < 0 or mask > 0xFFFFFFFF:
		return false
	_radius = radius
	_inner_radius = inner
	_strength = strength
	_falloff_power = power
	_collision_mask = mask
	return true

## Return an independent, versioned Dictionary containing all persistent settings.
func save_state() -> Dictionary:
	return {"version": 1, "radius": _radius, "inner_radius": _inner_radius,
		"strength": _strength, "falloff_power": _falloff_power, "collision_mask": _collision_mask}

## Restore a complete save_state() Dictionary atomically; reject unsupported versions.
func load_state(state: Dictionary) -> bool:
	if state.size() != 6 or typeof(state.get("version")) != TYPE_INT or state.get("version") != 1:
		return false
	var settings: Dictionary = state.duplicate()
	settings.erase("version")
	for key in ["radius", "inner_radius", "strength", "falloff_power", "collision_mask"]:
		if not settings.has(key):
			return false
	return configure(settings)

## Calculate a radial impulse without touching physics. Nonfinite points return ZERO.
func calculate_impulse(origin: Vector3, target: Vector3) -> Vector3:
	if not origin.is_finite() or not target.is_finite():
		return Vector3.ZERO
	var offset: Vector3 = target - origin
	var distance: float = offset.length()
	if not is_finite(distance) or distance >= _radius or _strength == 0.0:
		return Vector3.ZERO
	var attenuation: float = 1.0
	if distance > _inner_radius:
		attenuation = pow(1.0 - (distance - _inner_radius) / (_radius - _inner_radius), _falloff_power)
	var direction: Vector3 = offset / distance if distance > 0.0 else Vector3.UP
	return direction * (_strength * attenuation)

## Compact, ordered batch input/output; only the returned packed array is allocated.
func calculate_impulses(origin: Vector3, targets: PackedVector3Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	result.resize(targets.size())
	for index in targets.size():
		result[index] = calculate_impulse(origin, targets[index])
	return result

## Apply once per unique live, unfrozen body in the tree; return affected body count.
## Explicit lists bypass collision masks. Wakes sleeping bodies; applies no torque.
func apply_to_bodies(origin: Vector3, bodies: Array[RigidBody3D]) -> int:
	var seen: Dictionary = {}
	var affected: int = 0
	for body in bodies:
		if not is_instance_valid(body) or not body.is_inside_tree() or body.freeze:
			continue
		var body_id: int = body.get_instance_id()
		if seen.has(body_id):
			continue
		seen[body_id] = true
		var impulse: Vector3 = calculate_impulse(origin, body.global_position)
		if impulse == Vector3.ZERO:
			continue
		body.sleeping = false
		body.apply_central_impulse(impulse)
		affected += 1
	return affected

## Query nearby physics shapes, then apply by body center. Call during a physics tick
## when the space is accessible. Walls do not occlude this blast. Areas are ignored.
## max_results is a shape-hit budget (1..4096), NOT a body limit; saturation can omit
## bodies, with engine-dependent selection order. Raise it or use explicit batches.
func apply_wave(space: PhysicsDirectSpaceState3D, origin: Vector3, max_results: int = 128, exclude: Array[RID] = []) -> int:
	if space == null or not origin.is_finite() or max_results < 1 or max_results > 4096:
		return 0
	var sphere := SphereShape3D.new()
	sphere.radius = _radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, origin)
	query.collision_mask = _collision_mask
	query.exclude = exclude
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var hits: Array[Dictionary] = space.intersect_shape(query, max_results)
	var bodies: Array[RigidBody3D] = []
	for hit in hits:
		var body = hit.get("collider")
		if body is RigidBody3D:
			bodies.append(body)
	return apply_to_bodies(origin, bodies)
