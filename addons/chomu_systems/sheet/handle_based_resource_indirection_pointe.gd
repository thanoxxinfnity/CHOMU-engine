extends RefCounted
class_name ChomuHandleBasedResourceIndirectionPointe
## Resource slot map with table-local, positive 64-bit integer handles (0 is invalid).
## Layout: bits 0..31 = slot index + 1; bits 32..62 = nonzero generation.
## Slots hold strong Resource references. Packed metadata and a LIFO free list give
## O(1) insert/resolve/replace/remove, without per-slot objects or rendering APIs.
## Memory grows on demand to capacity; no native/SIMD extension is required.
## Single-threaded: callers must synchronize access from multiple threads.
## Handles belong to one table. Loading an older snapshot deliberately restores
## its handle identities: quiesce consumers before loading to avoid rollback ABA.

const INVALID_HANDLE: int = 0
const MAX_GENERATION: int = 0x7FFFFFFF
const MAX_CAPACITY: int = 1048576
const INDEX_MASK: int = 0xFFFFFFFF
const STATE_VERSION: int = 1

var _capacity: int = 4096
var _resources: Array[Resource] = []
var _generations: PackedInt32Array = PackedInt32Array()
var _free_slots: PackedInt32Array = PackedInt32Array()
var _count: int = 0

## Set the hard slot limit, clamped to [1, MAX_CAPACITY]; allocates no slots.
func _init(max_slots: int = 4096) -> void:
	_capacity = clampi(max_slots, 1, MAX_CAPACITY)

## Register a non-null Resource. Duplicate resources may have independent handles.
## Returns 0 on null input or exhausted capacity (including retired slots).
func insert(resource: Resource) -> int:
	if resource == null:
		return INVALID_HANDLE
	var slot: int
	if not _free_slots.is_empty():
		slot = _free_slots[_free_slots.size() - 1]
		_free_slots.resize(_free_slots.size() - 1)
	else:
		if _resources.size() >= _capacity:
			return INVALID_HANDLE
		slot = _resources.size()
		_resources.append(null)
		_generations.append(1)
	_resources[slot] = resource
	_count += 1
	return _make_handle(slot)

## True only for a live handle in this table; rejects stale/malformed integers.
func contains(handle: int) -> bool:
	return _find_slot(handle) >= 0

## Resolve a handle to its Resource, or null if invalid. Keeps resources alive.
func resolve(handle: int) -> Resource:
	var slot: int = _find_slot(handle)
	return _resources[slot] if slot >= 0 else null

## Redirect a live handle without changing its identity; rejects null resources.
func replace(handle: int, resource: Resource) -> bool:
	var slot: int = _find_slot(handle)
	if slot < 0 or resource == null:
		return false
	_resources[slot] = resource
	return true

## Release the table's strong reference and invalidate the handle immediately.
## Generation exhaustion retires the slot permanently instead of wrapping (ABA).
func remove(handle: int) -> bool:
	var slot: int = _find_slot(handle)
	if slot < 0:
		return false
	_resources[slot] = null
	_count -= 1
	if _generations[slot] < MAX_GENERATION:
		_generations[slot] += 1
		_free_slots.append(slot)
	return true

## Release every live resource; preserves generations so old handles stay stale.
## Existing free-list order is retained; newly freed slots are added in slot order.
func clear() -> void:
	for slot in _resources.size():
		if _resources[slot] != null:
			remove(_make_handle(slot))

## Number of live registrations, including duplicate Resource registrations.
func get_count() -> int:
	return _count

## Number of allocated slots, including free and permanently retired slots.
func get_slot_count() -> int:
	return _resources.size()

## Hard slot budget; retired slots consume this budget.
func get_capacity() -> int:
	return _capacity

## Snapshot live handles in ascending slot order, independent of free-list order.
func get_handles() -> PackedInt64Array:
	var handles: PackedInt64Array = PackedInt64Array()
	for slot in _resources.size():
		if _resources[slot] != null:
			handles.append(_make_handle(slot))
	return handles

## Versioned Dictionary snapshot, preserving generations, capacity and reuse order.
## Containers are copied, but Resource identities are shared (not deep-cloned).
## This is a native Variant snapshot, not JSON; persist Resources separately when
## needed, or use a trusted Godot Resource-aware persistence layer.
func save_state() -> Dictionary:
	return {
		"version": STATE_VERSION,
		"capacity": _capacity,
		"resources": _resources.duplicate(),
		"generations": _generations.duplicate(),
		"free_slots": _free_slots.duplicate(),
	}

## Atomically restore a validated snapshot; false leaves the current table intact.
## Empty non-free slots must be retired at MAX_GENERATION. Resources may be null
## only in empty slots. Restoring a snapshot intentionally restores its handles.
func load_state(state: Dictionary) -> bool:
	if typeof(state.get("version")) != TYPE_INT or state["version"] != STATE_VERSION:
		return false
	if typeof(state.get("capacity")) != TYPE_INT:
		return false
	var capacity_value: int = state["capacity"]
	if capacity_value < 1 or capacity_value > MAX_CAPACITY:
		return false
	if typeof(state.get("resources")) != TYPE_ARRAY:
		return false
	if typeof(state.get("generations")) != TYPE_PACKED_INT32_ARRAY:
		return false
	if typeof(state.get("free_slots")) != TYPE_PACKED_INT32_ARRAY:
		return false
	var resources: Array = state["resources"]
	var generations: PackedInt32Array = state["generations"]
	var free_slots: PackedInt32Array = state["free_slots"]
	var slot_count: int = resources.size()
	if slot_count > capacity_value or generations.size() != slot_count or free_slots.size() > slot_count:
		return false
	var free_flags: PackedByteArray = PackedByteArray()
	free_flags.resize(slot_count)
	for slot in free_slots:
		if slot < 0 or slot >= slot_count:
			return false
		if free_flags[slot] != 0 or resources[slot] != null:
			return false
		free_flags[slot] = 1
	var restored_count: int = 0
	for slot in slot_count:
		if generations[slot] < 1 or generations[slot] > MAX_GENERATION:
			return false
		if resources[slot] == null:
			if free_flags[slot] == 0 and generations[slot] != MAX_GENERATION:
				return false
		elif resources[slot] is Resource:
			restored_count += 1
		else:
			return false
	var restored_resources: Array[Resource] = []
	restored_resources.assign(resources)
	_resources = restored_resources
	_generations = generations.duplicate()
	_free_slots = free_slots.duplicate()
	_capacity = capacity_value
	_count = restored_count
	return true

func _make_handle(slot: int) -> int:
	return (int(_generations[slot]) << 32) | (slot + 1)

func _find_slot(handle: int) -> int:
	if handle <= 0:
		return -1
	var slot: int = (handle & INDEX_MASK) - 1
	if slot < 0 or slot >= _resources.size():
		return -1
	if _resources[slot] == null or (handle >> 32) != _generations[slot]:
		return -1
	return slot
