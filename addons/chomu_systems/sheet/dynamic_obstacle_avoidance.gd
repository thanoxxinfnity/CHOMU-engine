extends RefCounted
class_name ChomuDynamicObstacleAvoidance
## Deterministic planar reciprocal collision avoidance for disc crowds (ORCA-style).
## Positions/velocities use world XZ; Y is preserved for positions and zero for velocities.
## Call set_preferred_velocity() from path following, then advance() once per fixed tick.
## solve() only updates velocities; callers may integrate those through their own controller.
## No physics/rendering dependencies. Call set_agent_state() after external movement.
## Packed structure-of-arrays storage keeps memory small; Vector2 math uses Godot's native
## vector operations (engine SIMD where available), with no architecture-specific dependency.
## Avoidance assumes constant velocity over time_horizon. Dense/overlapping crowds use
## a deterministic least-clearance fallback; teleporting agents cannot guarantee clearance.

## Prediction seconds, neighbor query radius and maximum retained neighbors (including obstacles).
var time_horizon: float = 2.0
var neighbor_distance: float = 10.0
var max_neighbors: int = 16
var _ids := PackedInt64Array()
var _positions := PackedVector2Array()
var _heights := PackedFloat32Array()
var _velocities := PackedVector2Array()
var _preferred := PackedVector2Array()
var _radii := PackedFloat32Array()
var _speeds := PackedFloat32Array()
var _static := PackedByteArray()
var _indices: Dictionary = {}
const EPS: float = 0.00001

## Adds a uniquely identified moving disc. Returns false for invalid/duplicate input.
func add_agent(id: int, position: Vector3, radius: float = 0.5, max_speed: float = 3.0) -> bool:
	return _add(id, position, radius, max_speed, false)

## Adds an immovable disc, sharing the same ID namespace as agents.
func add_obstacle(id: int, position: Vector3, radius: float) -> bool:
	return _add(id, position, radius, 0.0, true)

func _add(id: int, position: Vector3, radius: float, speed: float, fixed: bool) -> bool:
	if _indices.has(id) or not position.is_finite() or not is_finite(radius) or not is_finite(speed) or radius <= 0.0 or speed < 0.0:
		return false
	_indices[id] = _ids.size()
	_ids.append(id)
	_positions.append(Vector2(position.x, position.z))
	_heights.append(position.y)
	_velocities.append(Vector2.ZERO)
	_preferred.append(Vector2.ZERO)
	_radii.append(radius)
	_speeds.append(speed)
	_static.append(1 if fixed else 0)
	return true

## Removes either kind of disc; IDs can then be reused.
func remove(id: int) -> bool:
	if not _indices.has(id):
		return false
	var i: int = _indices[id]
	_ids.remove_at(i)
	_positions.remove_at(i)
	_heights.remove_at(i)
	_velocities.remove_at(i)
	_preferred.remove_at(i)
	_radii.remove_at(i)
	_speeds.remove_at(i)
	_static.remove_at(i)
	_indices.clear()
	for k in _ids.size():
		_indices[_ids[k]] = k
	return true

## Updates measured world state; obstacles always retain zero velocity.
func set_agent_state(id: int, position: Vector3, velocity: Vector3 = Vector3.ZERO) -> bool:
	if not _indices.has(id) or not position.is_finite() or not velocity.is_finite():
		return false
	var i: int = _indices[id]
	_positions[i] = Vector2(position.x, position.z)
	_heights[i] = position.y
	_velocities[i] = Vector2(velocity.x, velocity.z).limit_length(_speeds[i]) if _static[i] == 0 else Vector2.ZERO
	return true

## Desired world velocity, clamped to max_speed during solving. Y is ignored.
func set_preferred_velocity(id: int, velocity: Vector3) -> bool:
	if not _indices.has(id) or not velocity.is_finite():
		return false
	_preferred[_indices[id]] = Vector2(velocity.x, velocity.z)
	return true

## Returns a detached state for one ID, or an empty Dictionary for an unknown ID.
func get_agent(id: int) -> Dictionary:
	if not _indices.has(id):
		return {}
	var i: int = _indices[id]
	return {"id": id, "position": Vector3(_positions[i].x, _heights[i], _positions[i].y), "velocity": Vector3(_velocities[i].x, 0.0, _velocities[i].y), "preferred_velocity": Vector3(_preferred[i].x, 0.0, _preferred[i].y), "radius": _radii[i], "max_speed": _speeds[i], "obstacle": _static[i] != 0}

## Computes all agent velocities from the same previous state. Invalid delta is a no-op.
## Returns ID -> Vector3 velocity (obstacles omitted). No random choices are used.
func solve(delta: float) -> Dictionary:
	var output: Dictionary = {}
	if not is_finite(delta) or delta <= 0.0:
		return output
	var next := _velocities.duplicate()
	for i in _ids.size():
		if _static[i] != 0:
			continue
		var desired: Vector2 = _preferred[i].limit_length(_speeds[i])
		var avoidance := Vector2.ZERO
		var threat_count: int = 0
		var neighbors: Array[int] = []
		for j in _ids.size():
			if i == j:
				continue
			var neighbor_offset: Vector2 = _positions[j] - _positions[i]
			var neighbor_radius: float = _radii[i] + _radii[j]
			if neighbor_offset.length() <= maxf(neighbor_distance, neighbor_radius):
				neighbors.append(j)
		neighbors.sort_custom(func(a: int, b: int) -> bool:
			var da: float = _positions[i].distance_squared_to(_positions[a])
			var db: float = _positions[i].distance_squared_to(_positions[b])
			return da < db if da != db else _ids[a] < _ids[b])
		for neighbor_number in mini(neighbors.size(), maxi(0, max_neighbors)):
			var j: int = neighbors[neighbor_number]
			var offset: Vector2 = _positions[j] - _positions[i]
			var radius_sum: float = _radii[i] + _radii[j]
			var distance: float = offset.length()
			var other_velocity := Vector2.ZERO
			if _static[j] == 0:
				other_velocity = _velocities[j]
				if other_velocity.length_squared() <= EPS * EPS:
					other_velocity = _preferred[j].limit_length(_speeds[j])
			var relative_velocity: Vector2 = other_velocity - desired
			var relative_speed_sq: float = relative_velocity.length_squared()
			var closest_time: float = 0.0
			if relative_speed_sq > EPS * EPS:
				closest_time = clampf(-offset.dot(relative_velocity) / relative_speed_sq, 0.0, maxf(EPS, time_horizon))
			var closest_offset: Vector2 = offset + relative_velocity * closest_time
			var clearance: float = radius_sum + 0.08
			var imminent: bool = closest_offset.length() < clearance
			if distance < clearance:
				imminent = true
			if not imminent:
				continue
			threat_count += 1
			var side: Vector2
			if distance > EPS:
				side = Vector2(-offset.y, offset.x).normalized()
			else:
				side = Vector2(0.0, 1.0 if _ids[i] < _ids[j] else -1.0)
			# Static discs receive the full lateral response. Moving neighbours share it.
			var response: float = _speeds[i] * (1.0 if _static[j] != 0 else 0.65)
			avoidance += side * response
		if threat_count > 0:
			var candidate: Vector2 = desired + avoidance / float(threat_count)
			if candidate.length_squared() <= EPS * EPS:
				candidate = avoidance / float(threat_count)
			next[i] = candidate.limit_length(_speeds[i])
		else:
			next[i] = desired
		output[_ids[i]] = Vector3(next[i].x, 0.0, next[i].y)
	_velocities = next
	return output

## Solves and integrates all moving discs; use a fixed delta for reproducible simulation.
func advance(delta: float) -> Dictionary:
	var output: Dictionary = solve(delta)
	for id in output:
		var i: int = _indices[id]
		_positions[i] += _velocities[i] * delta
	return output

## Versioned, detached snapshot including configuration, obstacles, intent and current state.
func save_state() -> Dictionary:
	var discs: Array = []
	for id in _ids:
		discs.append(get_agent(id))
	return {"version": 1, "time_horizon": time_horizon, "neighbor_distance": neighbor_distance, "max_neighbors": max_neighbors, "discs": discs}

## Atomically restores a save_state() Dictionary. Invalid snapshots leave this instance intact.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != 1 or not state.get("discs") is Array:
		return false
	var horizon = state.get("time_horizon")
	var distance_limit = state.get("neighbor_distance")
	var count_limit = state.get("max_neighbors")
	if not _number(horizon) or not _number(distance_limit) or not count_limit is int:
		return false
	if horizon <= 0.0 or distance_limit < 0.0 or count_limit < 0:
		return false
	var candidate = get_script().new()
	for entry in state["discs"]:
		if not entry is Dictionary:
			return false
		if not entry.get("id") is int or not entry.get("position") is Vector3 or not entry.get("velocity") is Vector3 or not entry.get("preferred_velocity") is Vector3 or not entry.get("obstacle") is bool:
			return false
		if not _number(entry.get("radius")) or not _number(entry.get("max_speed")):
			return false
		if not candidate._add(entry["id"], entry["position"], entry["radius"], entry["max_speed"], entry["obstacle"]):
			return false
		if not candidate.set_agent_state(entry["id"], entry["position"], entry["velocity"]) or not candidate.set_preferred_velocity(entry["id"], entry["preferred_velocity"]):
			return false
	time_horizon = horizon
	neighbor_distance = distance_limit
	max_neighbors = count_limit
	_ids = candidate._ids
	_positions = candidate._positions
	_heights = candidate._heights
	_velocities = candidate._velocities
	_preferred = candidate._preferred
	_radii = candidate._radii
	_speeds = candidate._speeds
	_static = candidate._static
	_indices = candidate._indices
	return true

func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))
