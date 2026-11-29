extends Node
class_name ChomuObjectPoolingFactoryManager
## Fixed-capacity, prewarmed Node acquisition for bullets, enemies and FX.
## Register pools once, then acquire/release existing children without reparenting.
## Each definition is {"capacity": int, "scene": PackedScene} OR
## {"capacity": int, "factory": Callable}; the factory takes no arguments.
## Slots use a LIFO free-index stack, packed occupancy bytes and cached process modes.
## No random selection, background work, rendering or native/NEON extension is needed.
## Optional Node hooks: pool_activate(context: Dictionary), pool_deactivate(),
## pool_save_state() -> Dictionary and pool_load_state(state: Dictionary).
## Hooks own gameplay resets (including transforms, timers and physics/collision).
## Idle nodes are hidden and PROCESS_MODE_DISABLED; active nodes are shown and
## regain their original process mode. Disabling processing does NOT disable physics
## collision: collision objects must disable/enable their shapes in the hooks.
## The manager owns all slots. Do not free/reparent them or the manager from hooks.
## Mutating calls during a hook or signal return failure, preventing reentrant edits.

## Emitted after activation, while reentrant mutations are blocked.
signal object_acquired(pool_id: StringName, object: Node)
## Emitted after deactivation, while reentrant mutations are blocked.
signal object_released(pool_id: StringName, object: Node)
## Emitted when every slot in the requested pool is in use.
signal pool_exhausted(pool_id: StringName)

const SNAPSHOT_VERSION: int = 1

# Internal fixed storage: direct member writes avoid packed-array copy-on-write
# temporaries; a stack pointer avoids resizing the free list in the hot path.
class PoolStorage:
	var nodes: Array[Node] = []
	var modes := PackedInt32Array()
	var _active := PackedByteArray()
	var _free_indices := PackedInt32Array()
	var free_count: int = 0

	func _init(capacity: int) -> void:
		_active.resize(capacity)
		_active.fill(0)
		_free_indices.resize(capacity)
		for index in capacity:
			_free_indices[index] = capacity - 1 - index
		free_count = capacity

	func take_index() -> int:
		free_count -= 1
		var index: int = _free_indices[free_count]
		_active[index] = 1
		return index

	func return_index(index: int) -> void:
		_active[index] = 0
		_free_indices[free_count] = index
		free_count += 1

	func peek_index() -> int:
		return _free_indices[free_count - 1]

	func is_active(index: int) -> bool:
		return _active[index] != 0

	func save_free_indices() -> Array[int]:
		var indices: Array[int] = []
		for index in free_count:
			indices.append(_free_indices[index])
		return indices

	func restore(slots: Array, indices: Array) -> void:
		free_count = indices.size()
		for index in free_count:
			_free_indices[index] = indices[index]
		for index in nodes.size():
			_active[index] = 1 if slots[index]["active"] else 0

# pool_id -> PoolStorage. Instance ID -> [pool_id: StringName, slot_index: int].
var _pools: Dictionary = {}
var _owners: Dictionary = {}
var _busy: bool = false

## Preinstantiate exactly capacity nodes. Invalid definitions fail without a pool.
## Nodes stay parented here for their entire lifetime; no runtime growth occurs.
func register_pool(pool_id: StringName, definition: Dictionary) -> bool:
	if _busy or pool_id == &"" or _pools.has(pool_id):
		return false
	var capacity_value: Variant = definition.get("capacity", 0)
	if typeof(capacity_value) != TYPE_INT or capacity_value <= 0:
		return false
	var has_scene: bool = definition.has("scene")
	var has_factory: bool = definition.has("factory")
	if has_scene == has_factory:
		return false
	var scene: PackedScene = null
	var factory: Callable = Callable()
	if has_scene:
		if not definition["scene"] is PackedScene:
			return false
		scene = definition["scene"]
		if not scene.can_instantiate():
			return false
	else:
		if typeof(definition["factory"]) != TYPE_CALLABLE:
			return false
		factory = definition["factory"]
		if not factory.is_valid():
			return false
	_busy = true
	var capacity: int = capacity_value
	var pool := PoolStorage.new(capacity)
	var nodes: Array[Node] = pool.nodes
	for index in capacity:
		var candidate: Variant = scene.instantiate() if has_scene else factory.call()
		if not is_instance_valid(candidate) or not candidate is Node:
			_discard_nodes(nodes)
			_busy = false
			return false
		var object: Node = candidate
		# Never take ownership of an existing tree/another owner's object.
		if object == self or object.get_parent() != null or object.is_inside_tree() or object.is_queued_for_deletion() or object.is_ancestor_of(self):
			_discard_nodes(nodes)
			_busy = false
			return false
		nodes.append(object)
		pool.modes.append(object.process_mode)
		object.process_mode = Node.PROCESS_MODE_DISABLED
		_set_visible(object, false)
		add_child(object)
		if object.has_method("pool_deactivate"):
			object.call("pool_deactivate")
		if not is_instance_valid(object) or object.is_queued_for_deletion():
			_discard_nodes(nodes)
			_busy = false
			return false
		object.process_mode = Node.PROCESS_MODE_DISABLED
		_set_visible(object, false)
	_pools[pool_id] = pool
	for index in capacity:
		_owners[nodes[index].get_instance_id()] = [pool_id, index]
	_busy = false
	return true

## Returns a prebuilt slot, or null for an unknown/exhausted pool. Context is passed
## directly to pool_activate; reuse a Dictionary to avoid caller-side allocations.
func acquire(pool_id: StringName, context: Dictionary = {}) -> Node:
	if _busy or not _pools.has(pool_id):
		return null
	var pool: PoolStorage = _pools[pool_id]
	_busy = true
	if pool.free_count == 0:
		pool_exhausted.emit(pool_id)
		_busy = false
		return null
	var index: int = pool.peek_index()
	var nodes: Array[Node] = pool.nodes
	var object: Node = nodes[index]
	if not is_instance_valid(object) or object.is_queued_for_deletion():
		_busy = false
		return null
	pool.take_index()
	object.process_mode = pool.modes[index]
	_set_visible(object, true)
	if object.has_method("pool_activate"):
		object.call("pool_activate", context)
	object_acquired.emit(pool_id, object)
	_busy = false
	return object

## Returns a checked-out node to its original pool. Foreign/double releases fail.
func release(object: Node) -> bool:
	if _busy or not is_instance_valid(object) or object.is_queued_for_deletion():
		return false
	var instance_id: int = object.get_instance_id()
	if not _owners.has(instance_id):
		return false
	var owner_data: Array = _owners[instance_id]
	var pool_id: StringName = owner_data[0]
	var index: int = owner_data[1]
	var pool: PoolStorage = _pools[pool_id]
	if not pool.is_active(index):
		return false
	_busy = true
	_release_slot(pool_id, pool, index)
	_busy = false
	return true

## Releases all active slots in index order. Empty pool_id means every pool.
func release_all(pool_id: StringName = &"") -> int:
	if _busy or (pool_id != &"" and not _pools.has(pool_id)):
		return 0
	_busy = true
	var released: int = 0
	var ids: Array = _sorted_ids() if pool_id == &"" else [pool_id]
	for id_value in ids:
		var id: StringName = id_value
		var pool: PoolStorage = _pools[id]
		var nodes: Array[Node] = pool.nodes
		for index in nodes.size():
			if pool.is_active(index):
				_release_slot(id, pool, index)
				released += 1
	_busy = false
	return released

## Frees a pool. Active pools require force=true, which first runs release hooks.
func unregister_pool(pool_id: StringName, force: bool = false) -> bool:
	if _busy or not _pools.has(pool_id):
		return false
	var pool: PoolStorage = _pools[pool_id]
	var nodes: Array[Node] = pool.nodes
	if not force and pool.free_count != nodes.size():
		return false
	_busy = true
	for index in nodes.size():
		if pool.is_active(index):
			_release_slot(pool_id, pool, index)
		if is_instance_valid(nodes[index]):
			_owners.erase(nodes[index].get_instance_id())
	_discard_nodes(nodes)
	_pools.erase(pool_id)
	_busy = false
	return true

## Counts for diagnostics; an unknown pool returns an empty Dictionary.
func get_pool_stats(pool_id: StringName) -> Dictionary:
	if not _pools.has(pool_id):
		return {}
	var pool: PoolStorage = _pools[pool_id]
	var nodes: Array[Node] = pool.nodes
	return {"capacity": nodes.size(), "available": pool.free_count, "in_use": nodes.size() - pool.free_count}

## Deep snapshot of occupancy, exact free-stack order and each node's hook state.
## Definitions/Nodes/Callables are not serialized. Register matching pools before
## loading into another manager. Hook state must be self-contained Dictionary data;
## implementing save requires load too. No hooks means stateless pooled objects.
func save_state() -> Dictionary:
	if _busy:
		return {}
	_busy = true
	var saved_pools: Dictionary = {}
	for id_value in _sorted_ids():
		var id: StringName = id_value
		var pool: PoolStorage = _pools[id]
		var nodes: Array[Node] = pool.nodes
		var slots: Array = []
		for index in nodes.size():
			var object: Node = nodes[index]
			if not is_instance_valid(object) or object.is_queued_for_deletion():
				_busy = false
				return {}
			var payload: Dictionary = {}
			if object.has_method("pool_save_state"):
				if not object.has_method("pool_load_state"):
					_busy = false
					return {}
				var result: Variant = object.call("pool_save_state")
				if not result is Dictionary:
					_busy = false
					return {}
				payload = result.duplicate(true)
			slots.append({"active": pool.is_active(index), "state": payload})
		saved_pools[String(id)] = {"capacity": nodes.size(), "free_indices": pool.save_free_indices(), "slots": slots}
	_busy = false
	return {"version": SNAPSHOT_VERSION, "pools": saved_pools}

## Validates the entire snapshot before modifying any slot; false leaves it intact.
## Restore deactivates all slots, applies occupancy, then loads all node payloads.
## Active slots receive pool_activate({}) before pool_load_state. No acquisition or
## release signals fire on restore. Hooks must honor their contract and not fail.
func load_state(snapshot: Dictionary) -> bool:
	if _busy or not _valid_snapshot(snapshot):
		return false
	_busy = true
	var saved_pools: Dictionary = snapshot["pools"]
	for id_value in _sorted_ids():
		var id: StringName = id_value
		var pool: PoolStorage = _pools[id]
		var saved: Dictionary = saved_pools[String(id)]
		var slots: Array = saved["slots"]
		var nodes: Array[Node] = pool.nodes
		pool.restore(slots, saved["free_indices"])
		for index in nodes.size():
			var object: Node = nodes[index]
			if object.has_method("pool_deactivate"):
				object.call("pool_deactivate")
			var slot: Dictionary = slots[index]
			var is_active: bool = slot["active"]
			object.process_mode = pool.modes[index] if is_active else Node.PROCESS_MODE_DISABLED
			_set_visible(object, is_active)
			if is_active and object.has_method("pool_activate"):
				object.call("pool_activate", {})
			if object.has_method("pool_load_state"):
				var payload: Dictionary = slot["state"]
				object.call("pool_load_state", payload.duplicate(true))
	_busy = false
	return true

func _valid_snapshot(snapshot: Dictionary) -> bool:
	if typeof(snapshot.get("version")) != TYPE_INT or snapshot["version"] != SNAPSHOT_VERSION or not snapshot.get("pools") is Dictionary:
		return false
	var saved_pools: Dictionary = snapshot["pools"]
	if saved_pools.size() != _pools.size():
		return false
	for id_value in _pools:
		var id: StringName = id_value
		if not saved_pools.get(String(id)) is Dictionary:
			return false
		var saved: Dictionary = saved_pools[String(id)]
		var pool: PoolStorage = _pools[id]
		var nodes: Array[Node] = pool.nodes
		if typeof(saved.get("capacity")) != TYPE_INT or saved["capacity"] != nodes.size():
			return false
		if not saved.get("slots") is Array or not saved.get("free_indices") is Array:
			return false
		var slots: Array = saved["slots"]
		var free_indices: Array = saved["free_indices"]
		if slots.size() != nodes.size():
			return false
		var seen := PackedByteArray()
		seen.resize(nodes.size())
		seen.fill(0)
		for index_value in free_indices:
			if typeof(index_value) != TYPE_INT:
				return false
			var index: int = index_value
			if index < 0 or index >= nodes.size() or seen[index] != 0:
				return false
			seen[index] = 1
		for index in nodes.size():
			if not is_instance_valid(nodes[index]) or nodes[index].is_queued_for_deletion() or not slots[index] is Dictionary:
				return false
			var slot: Dictionary = slots[index]
			if typeof(slot.get("active")) != TYPE_BOOL or not slot.get("state") is Dictionary:
				return false
			if bool(slot["active"]) == (seen[index] != 0):
				return false
			var payload: Dictionary = slot["state"]
			if not payload.is_empty() and not nodes[index].has_method("pool_load_state"):
				return false
	return true

func _release_slot(pool_id: StringName, pool: PoolStorage, index: int) -> void:
	var nodes: Array[Node] = pool.nodes
	var object: Node = nodes[index]
	if is_instance_valid(object):
		if object.has_method("pool_deactivate"):
			object.call("pool_deactivate")
		object.process_mode = Node.PROCESS_MODE_DISABLED
		_set_visible(object, false)
	pool.return_index(index)
	object_released.emit(pool_id, object if is_instance_valid(object) else null)

func _set_visible(object: Node, enabled: bool) -> void:
	if object is CanvasItem:
		(object as CanvasItem).visible = enabled
	elif object is Node3D:
		(object as Node3D).visible = enabled

func _discard_nodes(nodes: Array[Node]) -> void:
	for object in nodes:
		if is_instance_valid(object):
			object.free()

func _sorted_ids() -> Array:
	var ids: Array = _pools.keys()
	ids.sort()
	return ids
