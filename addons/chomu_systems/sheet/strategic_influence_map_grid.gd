extends RefCounted
class_name ChomuStrategicInfluenceMapGrid
## Rendering-independent tactical influence field on a world XY (or projected XZ) plane.
## Three row-major PackedFloat32Array planes, index = y * width + x (12 bytes/cell).
## Sources add linearly decaying radial influence, sampled at cell centers. No diffusion,
## obstacles, or randomness: source IDs are sorted for reproducible float accumulation.
## Dirty queries rebuild by clearing planes and stamping only each source's bounding box.
## Packed storage and tight scalar loops suit mobile; GDScript has no explicit NEON API.

enum Channel { SAFE, DANGER, HOTSPOT }
enum Zone { NEUTRAL, SAFE, DANGER, HOTSPOT }

const MAX_CELLS: int = 262144
const MAX_SOURCES: int = 1024
const MAX_STRENGTH: float = 1.0e20

var _width: int = 0
var _height: int = 0
var _cell_size: float = 1.0
var _origin: Vector2 = Vector2.ZERO
var _safe := PackedFloat32Array()
var _danger := PackedFloat32Array()
var _hotspot := PackedFloat32Array()
var _sources: Dictionary = {}
var _dirty: bool = false

## Allocate a grid; origin is its minimum corner. Clears sources on success.
## Invalid configuration returns false and leaves the existing state untouched.
func configure(width: int, height: int, cell_size: float = 1.0, origin: Vector2 = Vector2.ZERO) -> bool:
	if not _valid_grid(width, height, cell_size, origin):
		return false
	_width = width
	_height = height
	_cell_size = cell_size
	_origin = origin
	_sources.clear()
	_safe.resize(width * height)
	_danger.resize(width * height)
	_hotspot.resize(width * height)
	_safe.fill(0.0)
	_danger.fill(0.0)
	_hotspot.fill(0.0)
	_dirty = false
	return true

## Dimensions in cells. Unconfigured instances have zero dimensions.
func get_dimensions() -> Vector2i:
	return Vector2i(_width, _height)

## Insert or move a stable nonnegative ID. Radius is in world units; strength >= 0.
## Each source affects one Channel. Invalid input returns false without mutation.
func set_source(source_id: int, position: Vector2, radius: float, strength: float, channel: int) -> bool:
	if _width == 0 or not _valid_source(source_id, position, radius, strength, channel):
		return false
	if not _sources.has(source_id) and _sources.size() >= MAX_SOURCES:
		return false
	_sources[source_id] = {"x": position.x, "y": position.y, "radius": radius, "strength": strength, "channel": channel}
	_dirty = true
	return true

## Remove a source; returns whether the ID existed.
func remove_source(source_id: int) -> bool:
	if not _sources.erase(source_id):
		return false
	_dirty = true
	return true

## Remove every source. The next query observes zero influence.
func clear_sources() -> void:
	_sources.clear()
	_dirty = true

## Convert world coordinates to a cell using floor; outside points return (-1, -1).
func world_to_cell(position: Vector2) -> Vector2i:
	if not position.is_finite():
		return Vector2i(-1, -1)
	var px: float = floor((position.x - _origin.x) / _cell_size)
	var py: float = floor((position.y - _origin.y) / _cell_size)
	if px < 0.0 or py < 0.0 or px >= _width or py >= _height:
		return Vector2i(-1, -1)
	return Vector2i(int(px), int(py))

## Return the world center of a cell, including extrapolation outside the grid.
func cell_to_world(cell: Vector2i) -> Vector2:
	return _origin + (Vector2(cell) + Vector2(0.5, 0.5)) * _cell_size

## Explicitly refresh dirty data; ordinary queries call this automatically.
func rebuild() -> void:
	if not _dirty:
		return
	_safe.fill(0.0)
	_danger.fill(0.0)
	_hotspot.fill(0.0)
	var source_ids: Array = _sources.keys()
	source_ids.sort()
	for source_id in source_ids:
		var source: Dictionary = _sources[source_id]
		var plane: PackedFloat32Array
		match int(source["channel"]):
			Channel.SAFE:
				plane = _safe
			Channel.DANGER:
				plane = _danger
			Channel.HOTSPOT:
				plane = _hotspot
		_stamp(plane, source)
	_dirty = false

func _stamp(plane: PackedFloat32Array, source: Dictionary) -> void:
	var sx: float = source["x"]
	var sy: float = source["y"]
	var radius: float = source["radius"]
	var strength: float = source["strength"]
	# Clamp before converting to integers, also for far-away/very large sources.
	var first_x: int = int(clampf(ceil((sx - radius - _origin.x) / _cell_size - 0.5), 0.0, float(_width)))
	var last_x: int = int(clampf(floor((sx + radius - _origin.x) / _cell_size - 0.5), -1.0, float(_width - 1)))
	var first_y: int = int(clampf(ceil((sy - radius - _origin.y) / _cell_size - 0.5), 0.0, float(_height)))
	var last_y: int = int(clampf(floor((sy + radius - _origin.y) / _cell_size - 0.5), -1.0, float(_height - 1)))
	for cy in range(first_y, last_y + 1):
		var dy: float = (_origin.y + (cy + 0.5) * _cell_size - sy) / radius
		for cx in range(first_x, last_x + 1):
			var dx: float = (_origin.x + (cx + 0.5) * _cell_size - sx) / radius
			var distance_squared: float = dx * dx + dy * dy
			if distance_squared < 1.0:
				var offset: int = cy * _width + cx
				plane[offset] += strength * (1.0 - sqrt(distance_squared))

## Read one channel. Invalid cells/channels return zero.
func get_influence(cell: Vector2i, channel: int) -> float:
	if not _contains(cell) or channel < Channel.SAFE or channel > Channel.HOTSPOT:
		return 0.0
	rebuild()
	var offset: int = cell.y * _width + cell.x
	match channel:
		Channel.SAFE:
			return _safe[offset]
		Channel.DANGER:
			return _danger[offset]
		Channel.HOTSPOT:
			return _hotspot[offset]
	return 0.0

## Return an owned row-major channel snapshot, safe for caller mutation.
func get_plane(channel: int) -> PackedFloat32Array:
	rebuild()
	match channel:
		Channel.SAFE:
			return _safe.duplicate()
		Channel.DANGER:
			return _danger.duplicate()
		Channel.HOTSPOT:
			return _hotspot.duplicate()
	return PackedFloat32Array()

## Classify using positive inclusive thresholds; danger has priority, then hotspot, safe.
## Safety requires net safety (safe - danger), preventing weak safety from hiding threats.
func classify(cell: Vector2i, danger_threshold: float = 1.0, safe_threshold: float = 1.0, hotspot_threshold: float = 1.0) -> int:
	if not _contains(cell) or not _positive(danger_threshold) or not _positive(safe_threshold) or not _positive(hotspot_threshold):
		return Zone.NEUTRAL
	var danger_value: float = get_influence(cell, Channel.DANGER)
	if danger_value >= danger_threshold:
		return Zone.DANGER
	if get_influence(cell, Channel.HOTSPOT) >= hotspot_threshold:
		return Zone.HOTSPOT
	if get_influence(cell, Channel.SAFE) - danger_value >= safe_threshold:
		return Zone.SAFE
	return Zone.NEUTRAL

## Maximize dot(safe, danger, hotspot; weights). Default favors safe retreat.
## Equal scores choose the first row-major cell. Empty grid/invalid weights => (-1, -1).
func find_best_cell(weights: Vector3 = Vector3(1.0, -1.0, 0.0)) -> Vector2i:
	if _width == 0 or not weights.is_finite():
		return Vector2i(-1, -1)
	rebuild()
	var best_offset: int = 0
	var best_score: float = -INF
	for offset in range(_safe.size()):
		var score: float = _safe[offset] * weights.x + _danger[offset] * weights.y + _hotspot[offset] * weights.z
		if score > best_score:
			best_score = score
			best_offset = offset
	return Vector2i(best_offset % _width, int(best_offset / _width))

## Versioned, independent, JSON-compatible authoritative state; cached planes are rebuilt.
func save_state() -> Dictionary:
	var entries: Array = []
	var source_ids: Array = _sources.keys()
	source_ids.sort()
	for source_id in source_ids:
		var entry: Dictionary = _sources[source_id].duplicate()
		entry["id"] = source_id
		entries.append(entry)
	return {"version": 1, "width": _width, "height": _height, "cell_size": _cell_size, "origin_x": _origin.x, "origin_y": _origin.y, "sources": entries}

## Atomically restore validated state (including JSON-decoded numbers); false on failure.
## The unconfigured zero-by-zero state is supported. Unknown extra keys are ignored.
func load_state(state: Dictionary) -> bool:
	for key in ["version", "width", "height", "cell_size", "origin_x", "origin_y"]:
		if not _numeric(state.get(key)):
			return false
	var width_value: float = state["width"]
	var height_value: float = state["height"]
	if state["version"] != 1 or width_value != floor(width_value) or height_value != floor(height_value):
		return false
	if width_value < 0 or height_value < 0 or width_value > MAX_CELLS or height_value > MAX_CELLS:
		return false
	var width: int = int(width_value)
	var height: int = int(height_value)
	var cell_size: float = state["cell_size"]
	var origin := Vector2(state["origin_x"], state["origin_y"])
	var empty: bool = width == 0 and height == 0
	if not _valid_grid(width, height, cell_size, origin) and not (empty and cell_size >= 0.000001 and origin.is_finite()):
		return false
	if not state.get("sources") is Array:
		return false
	var entries: Array = state["sources"]
	if entries.size() > MAX_SOURCES or (empty and not entries.is_empty()):
		return false
	var restored: Dictionary = {}
	for value in entries:
		if not value is Dictionary:
			return false
		var entry: Dictionary = value
		for key in ["id", "x", "y", "radius", "strength", "channel"]:
			if not _numeric(entry.get(key)):
				return false
		var id_value: float = entry["id"]
		var channel_value: float = entry["channel"]
		if id_value < 0 or id_value > 2147483647 or id_value != floor(id_value) or channel_value != floor(channel_value) or channel_value < 0 or channel_value > 2:
			return false
		var source_id: int = int(id_value)
		var position := Vector2(entry["x"], entry["y"])
		if restored.has(source_id) or not _valid_source(source_id, position, entry["radius"], entry["strength"], int(channel_value)):
			return false
		restored[source_id] = {"x": position.x, "y": position.y, "radius": float(entry["radius"]), "strength": float(entry["strength"]), "channel": int(channel_value)}
	if empty:
		_width = 0
		_height = 0
		_cell_size = cell_size
		_origin = origin
		_safe.clear()
		_danger.clear()
		_hotspot.clear()
	else:
		configure(width, height, cell_size, origin)
	_sources = restored
	_dirty = true
	return true

func _contains(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < _width and cell.y < _height

static func _numeric(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func _positive(value: float) -> bool:
	return is_finite(value) and value > 0.0

static func _valid_grid(width: int, height: int, cell_size: float, origin: Vector2) -> bool:
	return width > 0 and height > 0 and width <= MAX_CELLS and height <= MAX_CELLS and width * height <= MAX_CELLS and is_finite(cell_size) and cell_size >= 0.000001 and origin.is_finite()

static func _valid_source(source_id: int, position: Vector2, radius: float, strength: float, channel: int) -> bool:
	return source_id >= 0 and source_id <= 2147483647 and position.is_finite() and _positive(radius) and is_finite(strength) and strength >= 0.0 and strength <= MAX_STRENGTH and channel >= Channel.SAFE and channel <= Channel.HOTSPOT
