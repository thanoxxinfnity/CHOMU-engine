extends RefCounted
class_name ChomuCrowdSimulationSteeringBehaviors
## Deterministic planar boids: shared flow/arrival plus separation, alignment and cohesion.
## Packed Vector2 arrays keep agent data compact and use Godot's native vector math.
## Supply a fixed timestep for repeatable results. No scene, physics or rendering is needed.
## Spatial hashing bounds searches to nine cells; candidate_limit bounds dense-cell work.
## Dense crowds use the first candidates in stable cell/insertion order, not nearest N.

const DEFAULTS: Dictionary = {
	"max_speed": 5.0, "max_acceleration": 12.0, "neighbor_radius": 3.0,
	"separation_radius": 1.0, "arrival_radius": 4.0,
	"flow_weight": 1.0, "separation_weight": 2.0,
	"alignment_weight": 0.5, "cohesion_weight": 0.25, "candidate_limit": 64,
}
var _settings: Dictionary = DEFAULTS.duplicate()
var _positions := PackedVector2Array()
var _velocities := PackedVector2Array()
var _next := PackedInt32Array()
var _pending := PackedVector2Array()
var _cells: Dictionary = {}
var _direction := Vector2.RIGHT
var _goal := Vector2.ZERO
var _arriving: bool = false
var _rng := RandomNumberGenerator.new()

## Seeds deterministic spawn_disk placement. No global RNG is used.
func _init(seed_value: int = 1) -> void:
	_rng.seed = seed_value

## Atomically applies known settings. Radii/speeds must be positive, weights nonnegative.
## separation_radius must not exceed neighbor_radius; candidate_limit is 1..4096.
func configure(options: Dictionary) -> bool:
	var candidate: Dictionary = _settings.duplicate()
	for key in options:
		if not DEFAULTS.has(key):
			return false
		var value = options[key]
		if not (value is float or value is int) or not is_finite(float(value)):
			return false
		if key == "candidate_limit":
			if float(value) != floor(float(value)) or value < 1 or value > 4096:
				return false
			candidate[key] = int(value)
		else:
			if float(value) < 0.0 or (not str(key).ends_with("weight") and float(value) == 0.0):
				return false
			candidate[key] = float(value)
	if candidate["separation_radius"] > candidate["neighbor_radius"]:
		return false
	_settings = candidate
	return true

## Returns a detached settings snapshot.
func get_settings() -> Dictionary:
	return _settings.duplicate()

## Adds an agent and returns its dense index, or -1 for nonfinite input.
func add_agent(position: Vector2, velocity: Vector2 = Vector2.ZERO) -> int:
	if not position.is_finite() or not velocity.is_finite():
		return -1
	_positions.append(position)
	_velocities.append(velocity.limit_length(float(_settings["max_speed"])))
	_next.append(-1)
	_pending.append(Vector2.ZERO)
	return _positions.size() - 1

## Removes an index by moving the last agent into its slot; indices are not stable IDs.
func remove_agent(index: int) -> bool:
	if index < 0 or index >= get_agent_count():
		return false
	var last: int = get_agent_count() - 1
	_positions[index] = _positions[last]
	_velocities[index] = _velocities[last]
	_positions.resize(last)
	_velocities.resize(last)
	_next.resize(last)
	_pending.resize(last)
	return true

## Uniform-area disk placement, useful for thousands of agents. Returns first index or -1.
func spawn_disk(count: int, center: Vector2, radius: float) -> int:
	if count < 0 or not center.is_finite() or not is_finite(radius) or radius < 0.0:
		return -1
	var first: int = get_agent_count()
	for i in count:
		var angle: float = _rng.randf_range(0.0, TAU)
		var distance: float = sqrt(_rng.randf()) * radius
		add_agent(center + Vector2.from_angle(angle) * distance)
	return first

## Selects shared flow. A zero direction brakes toward rest. Disables goal arrival.
func set_direction(direction: Vector2) -> bool:
	if not direction.is_finite():
		return false
	_direction = direction.normalized()
	_arriving = false
	return true

## Selects shared seek/arrival; desired speed tapers to zero inside arrival_radius.
func set_goal(position: Vector2) -> bool:
	if not position.is_finite():
		return false
	_goal = position
	_arriving = true
	return true

## Dense agent count; snapshots below are detached from internal storage.
func get_agent_count() -> int:
	return _positions.size()

func get_positions() -> PackedVector2Array:
	return _positions.duplicate()

func get_velocities() -> PackedVector2Array:
	return _velocities.duplicate()

## Advances a simultaneous snapshot update. Accepts finite dt in [0, 0.25] seconds.
## Acceleration and speed are capped. Overlaps separate using deterministic index ties.
func step(delta: float) -> bool:
	if not is_finite(delta) or delta < 0.0 or delta > 0.25:
		return false
	if delta == 0.0:
		return true
	var radius: float = _settings["neighbor_radius"]
	var speed: float = _settings["max_speed"]
	var separation_radius: float = _settings["separation_radius"]
	var limit: int = _settings["candidate_limit"]
	_cells.clear()
	for i in get_agent_count():
		var cell := Vector2i((_positions[i] / radius).floor())
		_next[i] = int(_cells.get(cell, -1))
		_cells[cell] = i
	for i in get_agent_count():
		var position: Vector2 = _positions[i]
		var velocity: Vector2 = _velocities[i]
		var desired: Vector2 = _direction * speed
		if _arriving:
			var offset: Vector2 = _goal - position
			desired = offset.normalized() * speed * minf(1.0, offset.length() / float(_settings["arrival_radius"]))
		var acceleration: Vector2 = (desired - velocity) * float(_settings["flow_weight"])
		var separation := Vector2.ZERO
		var velocity_sum := Vector2.ZERO
		var position_sum := Vector2.ZERO
		var neighbors: int = 0
		var visited: int = 0
		var cell := Vector2i((position / radius).floor())
		for y in range(-1, 2):
			for x in range(-1, 2):
				var other: int = int(_cells.get(cell + Vector2i(x, y), -1))
				while other != -1 and visited < limit:
					var current: int = other
					other = _next[current]
					if current == i:
						continue
					visited += 1
					var away: Vector2 = position - _positions[current]
					var distance_squared: float = away.length_squared()
					if distance_squared > radius * radius:
						continue
					neighbors += 1
					velocity_sum += _velocities[current]
					position_sum += _positions[current]
					if distance_squared < separation_radius * separation_radius:
						if distance_squared < 0.000001:
							away = Vector2.RIGHT if i < current else Vector2.LEFT
							separation += away
						else:
							var distance: float = sqrt(distance_squared)
							separation += away / distance * (1.0 - distance / separation_radius)
		if neighbors > 0:
			acceleration += (velocity_sum / float(neighbors) - velocity) * float(_settings["alignment_weight"])
			var toward_center: Vector2 = position_sum / float(neighbors) - position
			acceleration += toward_center.normalized() * speed * float(_settings["cohesion_weight"])
		acceleration += separation.limit_length(1.0) * speed * float(_settings["separation_weight"])
		_pending[i] = (velocity + acceleration.limit_length(float(_settings["max_acceleration"])) * delta).limit_length(speed)
	for i in get_agent_count():
		_velocities[i] = _pending[i]
		_positions[i] += _velocities[i] * delta
	return true

## Complete detached Dictionary checkpoint. RNG integers use strings for JSON-safe precision.
func save_state() -> Dictionary:
	return {"version": 1, "settings": get_settings(), "positions": get_positions(),
		"velocities": get_velocities(), "direction": _direction, "goal": _goal,
		"arriving": _arriving, "rng_seed": str(_rng.seed), "rng_state": str(_rng.state)}

## Atomically restores save_state output, including RNG continuation; rejects malformed data.
## This Dictionary uses Godot vector/packed types (store_var), not a JSON wire format.
func load_state(data: Dictionary) -> bool:
	if data.get("version") != 1 or not data.get("settings") is Dictionary:
		return false
	if not data.get("positions") is PackedVector2Array or not data.get("velocities") is PackedVector2Array:
		return false
	if not data.get("direction") is Vector2 or not data.get("goal") is Vector2 or not data.get("arriving") is bool:
		return false
	var positions: PackedVector2Array = data["positions"]
	var velocities: PackedVector2Array = data["velocities"]
	var direction: Vector2 = data["direction"]
	var goal: Vector2 = data["goal"]
	if positions.size() != velocities.size() or not direction.is_finite() or not goal.is_finite():
		return false
	for i in positions.size():
		if not positions[i].is_finite() or not velocities[i].is_finite():
			return false
	for key in ["rng_seed", "rng_state"]:
		if not data.get(key) is String or not str(data[key]).is_valid_int():
			return false
	var settings: Dictionary = data["settings"]
	if settings.size() != DEFAULTS.size():
		return false
	if not configure(settings):
		return false
	_positions = positions.duplicate()
	_velocities = velocities.duplicate()
	_next.resize(positions.size())
	_pending.resize(positions.size())
	_cells.clear()
	_direction = direction
	_goal = goal
	_arriving = data["arriving"]
	_rng.seed = int(data["rng_seed"])
	_rng.state = int(data["rng_state"])
	return true
