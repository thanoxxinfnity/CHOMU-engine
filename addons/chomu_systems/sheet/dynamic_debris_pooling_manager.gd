extends Node3D
class_name ChomuDynamicDebrisPoolingManager
## Fixed-capacity pool of scene-authored RigidBody3D fragments. Configure once,
## preferably before gameplay. Acquire/release/expiry create no Nodes or containers.
## Packed slot arrays keep bookkeeping compact; Godot's native physics owns motion
## (including platform SIMD/NEON optimizations). No rendering/readback is required.
## Keep this manager at an identity, stationary transform. Fragment scenes should
## contain their collision shapes and use shared mesh/shape resources for low RAM.
## Handles are generation * capacity + slot; -1 means exhausted/invalid request.
## Bodies belong to this manager: callers must not free or reparent them.

var _bodies: Array[RigidBody3D] = []
var _free := PackedInt32Array()
var _active := PackedInt32Array()
var _positions := PackedInt32Array()
var _generations := PackedInt64Array()
var _remaining := PackedFloat64Array()
var _layers := PackedInt64Array()
var _masks := PackedInt64Array()
var _free_count: int = 0
var _active_count: int = 0
var _rng := RandomNumberGenerator.new()

## Prewarms capacity instances. The scene root must be RigidBody3D. Returns false
## for invalid input or a second configuration. Destruction of this manager frees
## all owned fragments. Set automatic=false to drive lifetimes with advance().
func configure(fragment_scene: PackedScene, capacity: int, random_seed: int = 12345, automatic: bool = true) -> bool:
	if not _bodies.is_empty() or fragment_scene == null or capacity <= 0 or capacity > 65536:
		return false
	var first: Node = fragment_scene.instantiate()
	if not first is RigidBody3D:
		first.free()
		return false
	_free.resize(capacity)
	_active.resize(capacity)
	_positions.resize(capacity)
	_generations.resize(capacity)
	_remaining.resize(capacity)
	_layers.resize(capacity)
	_masks.resize(capacity)
	_positions.fill(-1)
	for slot in capacity:
		var body: RigidBody3D = first as RigidBody3D if slot == 0 else fragment_scene.instantiate() as RigidBody3D
		_bodies.append(body)
		_layers[slot] = body.collision_layer
		_masks[slot] = body.collision_mask
		_deactivate_body(body)
		add_child(body)
		_free[slot] = capacity - slot - 1
	_free_count = capacity
	_rng.seed = random_seed
	set_physics_process(automatic)
	return true

## Obtains a fragment in world space with velocities in units/second and
## radians/second. A finite positive lifetime is required. Exhaustion leaves state
## unchanged. Poll get_body(handle) only while the lease is valid.
func acquire(pose: Transform3D, linear_velocity: Vector3 = Vector3.ZERO, angular_velocity: Vector3 = Vector3.ZERO, lifetime: float = 5.0) -> int:
	if _free_count == 0 or not pose.is_finite() or not linear_velocity.is_finite() or not angular_velocity.is_finite() or not is_finite(lifetime) or lifetime <= 0.0:
		return -1
	_free_count -= 1
	var slot: int = _free[_free_count]
	_generations[slot] += 1
	_positions[slot] = _active_count
	_active[_active_count] = slot
	_active_count += 1
	_remaining[slot] = lifetime
	_activate_body(slot, pose, linear_velocity, angular_velocity)
	return _generations[slot] * _bodies.size() + slot

## Seeded isotropic ejection, independent of global random state. Failed requests
## consume no random numbers. Speeds must satisfy 0 <= minimum <= maximum.
func acquire_scattered(pose: Transform3D, minimum_speed: float, maximum_speed: float, lifetime: float = 5.0, angular_speed: float = 1.0) -> int:
	if _free_count == 0 or not pose.is_finite() or not is_finite(minimum_speed) or not is_finite(maximum_speed) or minimum_speed < 0.0 or maximum_speed < minimum_speed or not is_finite(angular_speed) or angular_speed < 0.0 or not is_finite(lifetime) or lifetime <= 0.0:
		return -1
	var velocity: Vector3 = _random_direction() * _rng.randf_range(minimum_speed, maximum_speed)
	var spin: Vector3 = _random_direction() * angular_speed
	return acquire(pose, velocity, spin, lifetime)

## Returns null for expired/released/stale handles. Do not retain a body reference
## across release: the same instance will serve a later lease.
func get_body(handle: int) -> RigidBody3D:
	var slot: int = _slot_for_handle(handle)
	return null if slot < 0 else _bodies[slot]

## O(1) return using a free stack and swap removal from the active slot array.
## Clears motion, disables collisions, freezes, and hides the returned fragment.
func release(handle: int) -> bool:
	var slot: int = _slot_for_handle(handle)
	if slot < 0:
		return false
	_active_count -= 1
	var position: int = _positions[slot]
	var moved_slot: int = _active[_active_count]
	_active[position] = moved_slot
	_positions[moved_slot] = position
	_positions[slot] = -1
	_remaining[slot] = 0.0
	_free[_free_count] = slot
	_free_count += 1
	_deactivate_body(_bodies[slot])
	return true

## Advances expiry only; the physics server integrates the bodies. Invalid deltas
## are ignored. Disable automatic processing when driving this manually.
func advance(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	var position: int = 0
	while position < _active_count:
		var slot: int = _active[position]
		_remaining[slot] -= delta
		if _remaining[slot] <= 0.0:
			release(_generations[slot] * _bodies.size() + slot)
		else:
			position += 1

## Returns all leases; generations remain monotonic so old handles stay invalid.
func clear() -> void:
	while _active_count > 0:
		var slot: int = _active[_active_count - 1]
		release(_generations[slot] * _bodies.size() + slot)

## Number of currently leased fragments; capacity never grows at runtime.
func get_active_count() -> int:
	return _active_count

## Dictionary snapshot for Godot Variant storage (e.g. FileAccess.store_var).
## Saves leases, free order, transforms, velocities, sleep and RNG state. Restore
## into an identically configured scene/capacity. Physics contact caches are not
## saved: subsequent physics trajectories are not guaranteed bit-identical.
func save_state() -> Dictionary:
	var slots: Array = []
	for slot in _bodies.size():
		var body: RigidBody3D = _bodies[slot]
		slots.append({"generation": _generations[slot], "remaining": _remaining[slot], "pose": body.global_transform, "linear": body.linear_velocity, "angular": body.angular_velocity, "sleeping": body.sleeping})
	return {"version": 1, "slots": slots, "active": _active.slice(0, _active_count), "free": _free.slice(0, _free_count), "rng_seed": _rng.seed, "rng_state": _rng.state}

## Atomically validates then restores a snapshot. Restores handle identities as
## well: discard handles from the abandoned timeline before loading a save.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != 1 or not state.get("slots") is Array or not state.get("active") is PackedInt32Array or not state.get("free") is PackedInt32Array or not state.get("rng_seed") is int or not state.get("rng_state") is int:
		return false
	var slots: Array = state["slots"]
	var active_slots: PackedInt32Array = state["active"]
	var free_slots: PackedInt32Array = state["free"]
	var capacity: int = _bodies.size()
	if capacity == 0 or slots.size() != capacity or active_slots.size() + free_slots.size() != capacity:
		return false
	var seen := PackedByteArray()
	seen.resize(capacity)
	for group in [active_slots, free_slots]:
		for slot in group:
			if slot < 0 or slot >= capacity or seen[slot] != 0:
				return false
			seen[slot] = 1
	for slot in capacity:
		if not slots[slot] is Dictionary:
			return false
		var data: Dictionary = slots[slot]
		if not data.get("generation") is int or not data.get("remaining") is float or not data.get("pose") is Transform3D or not data.get("linear") is Vector3 or not data.get("angular") is Vector3 or not data.get("sleeping") is bool:
			return false
		var generation: int = data["generation"]
		var remaining: float = data["remaining"]
		var pose: Transform3D = data["pose"]
		var linear: Vector3 = data["linear"]
		var angular: Vector3 = data["angular"]
		if generation < 0 or generation >= 0x7FFFFFFFFFFFFFFF / capacity - 1 or not is_finite(remaining) or not pose.is_finite() or not linear.is_finite() or not angular.is_finite():
			return false
		if active_slots.has(slot):
			if remaining <= 0.0 or generation == 0:
				return false
		elif remaining != 0.0:
			return false
	clear()
	_positions.fill(-1)
	_active_count = active_slots.size()
	_free_count = free_slots.size()
	for position in _active_count:
		_active[position] = active_slots[position]
		_positions[active_slots[position]] = position
	for position in _free_count:
		_free[position] = free_slots[position]
	for slot in capacity:
		var data: Dictionary = slots[slot]
		_generations[slot] = data["generation"]
		_remaining[slot] = data["remaining"]
		var body: RigidBody3D = _bodies[slot]
		if _positions[slot] >= 0:
			_activate_body(slot, data["pose"], data["linear"], data["angular"])
			body.sleeping = data["sleeping"]
		else:
			body.global_transform = data["pose"]
	_rng.seed = state["rng_seed"]
	_rng.state = state["rng_state"]
	return true

func _physics_process(delta: float) -> void:
	advance(delta)

func _slot_for_handle(handle: int) -> int:
	var capacity: int = _bodies.size()
	if handle < 0 or capacity == 0:
		return -1
	var slot: int = handle % capacity
	if _positions[slot] < 0 or _generations[slot] != int(handle / capacity):
		return -1
	return slot

func _random_direction() -> Vector3:
	var vertical: float = _rng.randf_range(-1.0, 1.0)
	var angle: float = _rng.randf_range(0.0, TAU)
	var radius: float = sqrt(maxf(0.0, 1.0 - vertical * vertical))
	return Vector3(radius * cos(angle), vertical, radius * sin(angle))

func _activate_body(slot: int, pose: Transform3D, linear: Vector3, angular: Vector3) -> void:
	var body: RigidBody3D = _bodies[slot]
	body.global_transform = pose
	body.collision_layer = _layers[slot]
	body.collision_mask = _masks[slot]
	body.process_mode = Node.PROCESS_MODE_INHERIT
	body.show()
	body.freeze = false
	body.sleeping = false
	body.linear_velocity = linear
	body.angular_velocity = angular
	body.reset_physics_interpolation()

func _deactivate_body(body: RigidBody3D) -> void:
	body.freeze = true
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.sleeping = true
	body.collision_layer = 0
	body.collision_mask = 0
	body.process_mode = Node.PROCESS_MODE_DISABLED
	body.hide()
