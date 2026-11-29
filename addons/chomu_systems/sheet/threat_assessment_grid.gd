extends RefCounted
class_name ChomuThreatAssessmentGrid
## CPU-only, agent-centered XZ influence map. Threats add numerical danger with
## strength * pow(1 - distance / radius, falloff); outside radius contributes zero.
## Heights are ignored. Values use row-major PackedFloat32Array[z * width + x].
## Packed storage and source-bounded raster loops keep mobile RAM and work bounded;
## GDScript exposes no explicit NEON intrinsics. No scene, physics or renderer needed.
## Source changes take effect on rebuild(). Ties use distance to center, then index.

const MAX_CELLS: int = 65536
const MAX_SOURCES: int = 1024
const STATE_VERSION: int = 1

var _width: int = 17
var _depth: int = 17
var _cell_size: float = 1.0
var _center: Vector3 = Vector3.ZERO
var _origin: Vector3 = Vector3(-8.0, 0.0, -8.0)
var _values: PackedFloat32Array = PackedFloat32Array()
var _sources: Dictionary = {}

func _init() -> void:
	_values.resize(_width * _depth)

## Configure cell-center dimensions and spacing in world units. Invalid input
## returns false without changes. Existing sources are retained and rasterized.
func configure(width: int, depth: int, cell_size: float) -> bool:
	if not _valid_layout(width, depth, cell_size):
		return false
	_width = width
	_depth = depth
	_cell_size = cell_size
	_values.resize(width * depth)
	rebuild(_center)
	return true

## Insert/update a stable integer source ID. Radius/strength use world units and
## danger units respectively. Falloff 1 is linear, 2 quadratic (allowed: 1..8).
## Invalid input leaves the source unchanged. Call rebuild() after batch edits.
func set_source(source_id: int, position: Vector3, radius: float, strength: float, falloff: float = 1.0) -> bool:
	if not _valid_source(position, radius, strength, falloff):
		return false
	if not _sources.has(source_id) and _sources.size() >= MAX_SOURCES:
		return false
	_sources[source_id] = {"position": position, "radius": radius, "strength": strength, "falloff": falloff}
	return true

## Remove a source; return whether it existed. Call rebuild() to update the map.
func remove_source(source_id: int) -> bool:
	return _sources.erase(source_id)

## Remove every source and immediately zero the field.
func clear_sources() -> void:
	_sources.clear()
	_values.fill(0.0)

## Recenter at the exact agent position and recompute danger. Sources are summed
## in sorted ID order for reproducible results independent of insertion order.
## Returns false for a nonfinite center, leaving the existing field unchanged.
func rebuild(agent_position: Vector3) -> bool:
	if not agent_position.is_finite():
		return false
	_center = agent_position
	_origin = _center - Vector3(float(_width - 1) * _cell_size * 0.5, 0.0, float(_depth - 1) * _cell_size * 0.5)
	_values.fill(0.0)
	var ids: Array = _sources.keys()
	ids.sort()
	for source_id: int in ids:
		var source: Dictionary = _sources[source_id]
		var position: Vector3 = source["position"]
		var radius: float = source["radius"]
		var strength: float = source["strength"]
		var falloff: float = source["falloff"]
		var local_x: float = (position.x - _origin.x) / _cell_size
		var local_z: float = (position.z - _origin.z) / _cell_size
		var reach: float = radius / _cell_size
		# Reject off-grid sources before converting potentially large floats to ints.
		if local_x + reach < 0.0 or local_z + reach < 0.0 or local_x - reach > float(_width - 1) or local_z - reach > float(_depth - 1):
			continue
		var first_x: int = int(ceil(clampf(local_x - reach, 0.0, float(_width - 1))))
		var last_x: int = int(floor(clampf(local_x + reach, 0.0, float(_width - 1))))
		var first_z: int = int(ceil(clampf(local_z - reach, 0.0, float(_depth - 1))))
		var last_z: int = int(floor(clampf(local_z + reach, 0.0, float(_depth - 1))))
		for z: int in range(first_z, last_z + 1):
			var dz: float = (_origin.z + float(z) * _cell_size - position.z) / radius
			var row_offset: int = z * _width
			for x: int in range(first_x, last_x + 1):
				var dx: float = (_origin.x + float(x) * _cell_size - position.x) / radius
				var distance_squared: float = dx * dx + dz * dz
				if distance_squared < 1.0:
					var contribution: float = strength * pow(1.0 - sqrt(distance_squared), falloff)
					_values[row_offset + x] = minf(_values[row_offset + x] + contribution, 1.0e30)
	return true

## Return cell-center world position (Y equals agent Y). Coordinates are not clamped.
func cell_to_world(cell: Vector2i) -> Vector3:
	return _origin + Vector3(float(cell.x) * _cell_size, 0.0, float(cell.y) * _cell_size)

## Nearest cell; returns (-1, -1) outside the half-cell outer border or for NaN/Inf.
func world_to_cell(position: Vector3) -> Vector2i:
	if not position.is_finite():
		return Vector2i(-1, -1)
	var x: float = (position.x - _origin.x) / _cell_size
	var z: float = (position.z - _origin.z) / _cell_size
	if x < -0.5 or z < -0.5 or x >= float(_width) - 0.5 or z >= float(_depth) - 0.5:
		return Vector2i(-1, -1)
	return Vector2i(int(floor(x + 0.5)), int(floor(z + 0.5)))

## Return danger, or INF for an invalid cell so unknown space is never safe.
func get_cell_threat(cell: Vector2i) -> float:
	if cell.x < 0 or cell.y < 0 or cell.x >= _width or cell.y >= _depth:
		return INF
	return _values[cell.y * _width + cell.x]

## Nearest-cell danger at a world position. Out-of-grid positions return INF.
func get_threat_at(position: Vector3) -> float:
	return get_cell_threat(world_to_cell(position))

## Lowest-danger cell within max_distance of the agent (negative means all).
## Equal danger prefers nearest cell, then row-major order. No candidate => (-1,-1).
## This is a tactical score only; callers must separately check navigation reachability.
func find_safest_cell(max_distance: float = -1.0) -> Vector2i:
	if not is_finite(max_distance):
		return Vector2i(-1, -1)
	var best: Vector2i = Vector2i(-1, -1)
	var best_threat: float = INF
	var best_distance: float = INF
	for z: int in range(_depth):
		for x: int in range(_width):
			var cell: Vector2i = Vector2i(x, z)
			var distance_squared: float = cell_to_world(cell).distance_squared_to(_center)
			if max_distance >= 0.0 and distance_squared > max_distance * max_distance:
				continue
			var danger: float = _values[z * _width + x]
			if danger < best_threat or (danger == best_threat and distance_squared < best_distance):
				best = cell
				best_threat = danger
				best_distance = distance_squared
	return best

## Detached row-major field snapshot; modifying it cannot mutate this instance.
func get_values() -> PackedFloat32Array:
	return _values.duplicate()

## Detached metadata: dimensions, spacing, center, origin and current source count.
func get_layout() -> Dictionary:
	return {"width": _width, "depth": _depth, "cell_size": _cell_size, "center": _center, "origin": _origin, "source_count": _sources.size()}

## Versioned authoritative state. Store using Godot Variant serialization to retain
## Vector3 values. Derived field is rebuilt on load; pending source edits are included.
func save_state() -> Dictionary:
	return {"version": STATE_VERSION, "width": _width, "depth": _depth, "cell_size": _cell_size, "center": _center, "sources": _sources.duplicate(true)}

## Validate completely before applying. Invalid/unsupported state returns false
## atomically. No caller-owned dictionary or array is retained.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != STATE_VERSION or typeof(state.get("width")) != TYPE_INT or typeof(state.get("depth")) != TYPE_INT:
		return false
	if not _is_number(state.get("cell_size")) or typeof(state.get("center")) != TYPE_VECTOR3 or typeof(state.get("sources")) != TYPE_DICTIONARY:
		return false
	var width: int = state["width"]
	var depth: int = state["depth"]
	var cell_size: float = state["cell_size"]
	var center: Vector3 = state["center"]
	var sources: Dictionary = state["sources"]
	if not _valid_layout(width, depth, cell_size) or not center.is_finite() or sources.size() > MAX_SOURCES:
		return false
	for source_id: Variant in sources:
		if typeof(source_id) != TYPE_INT or typeof(sources[source_id]) != TYPE_DICTIONARY:
			return false
		var source: Dictionary = sources[source_id]
		if typeof(source.get("position")) != TYPE_VECTOR3 or not _is_number(source.get("radius")) or not _is_number(source.get("strength")) or not _is_number(source.get("falloff")):
			return false
		if not _valid_source(source["position"], source["radius"], source["strength"], source["falloff"]):
			return false
	_width = width
	_depth = depth
	_cell_size = cell_size
	_sources = sources.duplicate(true)
	_values.resize(width * depth)
	return rebuild(center)

func _valid_layout(width: int, depth: int, cell_size: float) -> bool:
	return width > 0 and depth > 0 and width <= MAX_CELLS and depth <= MAX_CELLS and width * depth <= MAX_CELLS and is_finite(cell_size) and cell_size >= 0.001 and cell_size <= 1.0e9

func _valid_source(position: Vector3, radius: float, strength: float, falloff: float) -> bool:
	return position.is_finite() and is_finite(radius) and radius >= 0.001 and radius <= 1.0e9 and is_finite(strength) and strength >= 0.0 and strength <= 1.0e20 and is_finite(falloff) and falloff >= 1.0 and falloff <= 8.0

func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
