extends RefCounted
class_name ChomuComponentStorageSystem
## Headless, data-only entity/component store. No Nodes or rendering are required.
## Layout: live entity IDs plus one sparse set per type: packed dense IDs,
## parallel Dictionary payloads, and an entity -> dense index lookup. Removal
## swaps the last entry into the hole (O(1)); public queries sort IDs ascending.
## IDs increase monotonically and are not reused by destroy_entity() or clear().
## Payloads are copied at the API boundary; Objects, RIDs, Callables and Signals
## are rejected, including nested values. Use resource paths/asset IDs instead.
## Packed numeric arrays are suitable for compact bulk data and Godot's native
## optimized operations; this pure GDScript store has no custom NEON intrinsics.
## Use on one thread, or synchronize externally. No randomness is used.

const STATE_VERSION: int = 1
const MAX_ENTITY_ID: int = 9223372036854775807
const MAX_DATA_DEPTH: int = 32

var _next_entity_id: int = 1
var _entities: Dictionary = {}
var _pools: Dictionary = {}

## Allocates a live entity with no components; 0 means ID space exhausted.
func create_entity() -> int:
	if _next_entity_id >= MAX_ENTITY_ID:
		return 0
	var entity_id: int = _next_entity_id
	_next_entity_id += 1
	_entities[entity_id] = true
	return entity_id

## Removes an entity and all its components. Returns false for an unknown ID.
func destroy_entity(entity_id: int) -> bool:
	if not has_entity(entity_id):
		return false
	for component_type in _pools.keys():
		remove_component(entity_id, component_type)
	_entities.erase(entity_id)
	return true

## Tests whether an ID is live, including entities without components.
func has_entity(entity_id: int) -> bool:
	return _entities.has(entity_id)

## Returns the number of live entities.
func entity_count() -> int:
	return _entities.size()

## Returns an independent, ascending array of live integer IDs.
func get_entities() -> Array:
	var result: Array = _entities.keys()
	result.sort()
	return result

## Adds or replaces a Dictionary payload. Type names must be nonempty Strings.
## Returns false without changes for unknown entities or unsupported payloads.
func set_component(entity_id: int, component_type: String, data: Dictionary) -> bool:
	if not has_entity(entity_id) or component_type.is_empty() or not _is_data(data):
		return false
	if not _pools.has(component_type):
		_pools[component_type] = {"entities": PackedInt64Array(), "data": [], "indices": {}}
	var pool: Dictionary = _pools[component_type]
	var indices: Dictionary = pool["indices"]
	var payloads: Array = pool["data"]
	if indices.has(entity_id):
		payloads[indices[entity_id]] = data.duplicate(true)
	else:
		var dense_ids: PackedInt64Array = pool["entities"]
		indices[entity_id] = dense_ids.size()
		dense_ids.append(entity_id)
		pool["entities"] = dense_ids
		payloads.append(data.duplicate(true))
	return true

## Adds only when absent. Unlike set_component(), never replaces existing data.
func add_component(entity_id: int, component_type: String, data: Dictionary) -> bool:
	if has_component(entity_id, component_type):
		return false
	return set_component(entity_id, component_type, data)

## Returns a deep copy, or an empty Dictionary when absent. Use has_component()
## to distinguish an absent component from a component with an empty payload.
func get_component(entity_id: int, component_type: String) -> Dictionary:
	if not has_component(entity_id, component_type):
		return {}
	var pool: Dictionary = _pools[component_type]
	var indices: Dictionary = pool["indices"]
	var payloads: Array = pool["data"]
	var data: Dictionary = payloads[indices[entity_id]]
	return data.duplicate(true)

## Tests membership in a component type's sparse set.
func has_component(entity_id: int, component_type: String) -> bool:
	if not _pools.has(component_type):
		return false
	var pool: Dictionary = _pools[component_type]
	var indices: Dictionary = pool["indices"]
	return indices.has(entity_id)

## Removes one component by swap removal and repairs the moved entity's index.
func remove_component(entity_id: int, component_type: String) -> bool:
	if not has_component(entity_id, component_type):
		return false
	var pool: Dictionary = _pools[component_type]
	var indices: Dictionary = pool["indices"]
	var dense_ids: PackedInt64Array = pool["entities"]
	var payloads: Array = pool["data"]
	var removed_index: int = indices[entity_id]
	var last_index: int = dense_ids.size() - 1
	if removed_index != last_index:
		var moved_id: int = dense_ids[last_index]
		dense_ids[removed_index] = moved_id
		payloads[removed_index] = payloads[last_index]
		indices[moved_id] = removed_index
	dense_ids.resize(last_index)
	pool["entities"] = dense_ids
	payloads.pop_back()
	indices.erase(entity_id)
	if dense_ids.is_empty():
		_pools.erase(component_type)
	return true

## Returns sorted String type names attached to a live entity (empty if absent).
func get_component_types(entity_id: int) -> Array:
	var result: Array = []
	for component_type in _pools:
		if has_component(entity_id, component_type):
			result.append(component_type)
	result.sort()
	return result

## Returns the number of instances of a type, or zero for unknown types.
func component_count(component_type: String) -> int:
	if not _pools.has(component_type):
		return 0
	var pool: Dictionary = _pools[component_type]
	var dense_ids: PackedInt64Array = pool["entities"]
	return dense_ids.size()

## AND query, optionally excluding any listed types. Empty required means all
## live entities. Invalid type entries return []; duplicate entries are harmless.
func query_all(required: Array, excluded: Array = []) -> Array:
	if not _valid_types(required) or not _valid_types(excluded):
		return []
	var candidates: Array = []
	var smallest_count: int = MAX_ENTITY_ID
	for component_type in required:
		if not _pools.has(component_type):
			return []
		var pool: Dictionary = _pools[component_type]
		var dense_ids: PackedInt64Array = pool["entities"]
		if dense_ids.size() < smallest_count:
			smallest_count = dense_ids.size()
			candidates = Array(dense_ids)
	if required.is_empty():
		candidates = _entities.keys()
	var result: Array = []
	for entity_id in candidates:
		if _matches_all(entity_id, required) and not _matches_any(entity_id, excluded):
			result.append(entity_id)
	result.sort()
	return result

## OR query with unique sorted results. Empty input matches nothing; unknown
## types contribute no entities. Excluded types always take precedence.
func query_any(requested: Array, excluded: Array = []) -> Array:
	if not _valid_types(requested) or not _valid_types(excluded):
		return []
	var found: Dictionary = {}
	for component_type in requested:
		if not _pools.has(component_type):
			continue
		var pool: Dictionary = _pools[component_type]
		var dense_ids: PackedInt64Array = pool["entities"]
		for entity_id in dense_ids:
			if not _matches_any(entity_id, excluded):
				found[entity_id] = true
	var result: Array = found.keys()
	result.sort()
	return result

## Drops all entities and pools, retaining the monotonic allocation cursor.
func clear() -> void:
	_entities.clear()
	_pools.clear()

## Returns an independent versioned snapshot, canonicalized by type then ID.
## Godot Variant values (e.g. Transform3D and packed arrays) are preserved;
## this is a Dictionary snapshot, not a JSON conversion.
func save_state() -> Dictionary:
	var components: Array = []
	var types: Array = _pools.keys()
	types.sort()
	for component_type in types:
		var pool: Dictionary = _pools[component_type]
		var dense_ids: PackedInt64Array = pool["entities"]
		var sorted_ids: Array = Array(dense_ids)
		sorted_ids.sort()
		for entity_id in sorted_ids:
			components.append({"entity": entity_id, "type": component_type,
				"data": get_component(entity_id, component_type)})
	return {"version": STATE_VERSION, "next_entity_id": _next_entity_id,
		"entities": get_entities(), "components": components}

## Atomically restores a snapshot, including the allocation cursor. Rejects
## unsupported versions, duplicate IDs/components, dangling references, unsafe
## payloads or an invalid cursor; failure leaves this store unchanged.
func load_state(state: Dictionary) -> bool:
	if typeof(state.get("version")) != TYPE_INT or state["version"] != STATE_VERSION:
		return false
	if typeof(state.get("next_entity_id")) != TYPE_INT:
		return false
	if not state.get("entities") is Array or not state.get("components") is Array:
		return false
	var next_id: int = state["next_entity_id"]
	if next_id < 1 or next_id > MAX_ENTITY_ID:
		return false
	var restored_entities: Dictionary = {}
	for entity_id in state["entities"]:
		if typeof(entity_id) != TYPE_INT:
			return false
		if entity_id < 1 or entity_id >= next_id or restored_entities.has(entity_id):
			return false
		restored_entities[entity_id] = true
	var restored_pools: Dictionary = {}
	for entry in state["components"]:
		if not entry is Dictionary:
			return false
		if typeof(entry.get("entity")) != TYPE_INT or typeof(entry.get("type")) != TYPE_STRING:
			return false
		var entity_id: int = entry["entity"]
		var component_type: String = entry["type"]
		if not restored_entities.has(entity_id) or component_type.is_empty():
			return false
		if not entry.get("data") is Dictionary or not _is_data(entry["data"]):
			return false
		if not restored_pools.has(component_type):
			restored_pools[component_type] = {"entities": PackedInt64Array(), "data": [], "indices": {}}
		var pool: Dictionary = restored_pools[component_type]
		var indices: Dictionary = pool["indices"]
		if indices.has(entity_id):
			return false
		var dense_ids: PackedInt64Array = pool["entities"]
		var payloads: Array = pool["data"]
		indices[entity_id] = dense_ids.size()
		dense_ids.append(entity_id)
		pool["entities"] = dense_ids
		var data: Dictionary = entry["data"]
		payloads.append(data.duplicate(true))
	_entities = restored_entities
	_pools = restored_pools
	_next_entity_id = next_id
	return true

func _valid_types(types: Array) -> bool:
	for component_type in types:
		if typeof(component_type) != TYPE_STRING or component_type.is_empty():
			return false
	return true

func _matches_all(entity_id: int, types: Array) -> bool:
	for component_type in types:
		if not has_component(entity_id, component_type):
			return false
	return true

func _matches_any(entity_id: int, types: Array) -> bool:
	for component_type in types:
		if has_component(entity_id, component_type):
			return true
	return false

func _is_data(value: Variant, depth: int = 0) -> bool:
	if depth > MAX_DATA_DEPTH:
		return false
	match typeof(value):
		TYPE_OBJECT, TYPE_RID, TYPE_CALLABLE, TYPE_SIGNAL:
			return false
		TYPE_DICTIONARY:
			for key in value:
				if not _is_data(key, depth + 1) or not _is_data(value[key], depth + 1):
					return false
		TYPE_ARRAY:
			for item in value:
				if not _is_data(item, depth + 1):
					return false
	return true
