extends RefCounted
class_name ChomuCommandBuffers
## Deferred ECS structural edits, applied in enqueue order as one atomic batch.
## World layout: {"next_entity_id": int >= 1, "entities": {positive_id: {String: value}}}.
## Components are owned snapshots of data (no Objects, Callables, Signals or RIDs).
## Negative handles returned by create_entity() are local to this buffer and resolve
## only in the entity argument, never inside component values. No RNG is needed.
## Each playback is the profiling boundary "Command buffers/Core implementation";
## elapsed_usec in its result can be forwarded to the host's Tracy integration.

signal played_back(applied: int, elapsed_usec: int)

const PROFILE_ZONE: String = "Command buffers/Core implementation"
const MAX_ID: int = 0x7FFFFFFFFFFFFFFF
var _commands: Array = []
var _next_temporary: int = -1

## Construct an empty world; identifiers are monotonic and never reused.
static func make_world() -> Dictionary:
	return {"next_entity_id": 1, "entities": {}}

## Queue creation and return a negative handle, or 0 for invalid component data.
func create_entity(components: Dictionary = {}) -> int:
	if not _components_valid(components) or _next_temporary == -MAX_ID:
		return 0
	var handle: int = _next_temporary
	_next_temporary -= 1
	_commands.append({"op": "create", "entity": handle, "components": components.duplicate(true)})
	return handle

## Queue an upsert. Entity existence is checked during playback, in command order.
func set_component(entity: int, component: String, value: Variant) -> bool:
	if entity == 0 or component.is_empty() or not _data_valid(value):
		return false
	_commands.append({"op": "set", "entity": entity, "component": component, "value": _copy(value)})
	return true

## Queue removal; a missing component is a no-op, but a missing entity is an error.
func remove_component(entity: int, component: String) -> bool:
	if entity == 0 or component.is_empty():
		return false
	_commands.append({"op": "remove", "entity": entity, "component": component})
	return true

## Queue destruction. Later commands addressing this entity fail the whole batch.
func destroy_entity(entity: int) -> bool:
	if entity == 0:
		return false
	_commands.append({"op": "destroy", "entity": entity})
	return true

## Number of queued operations, including operations that may fail during playback.
func pending_count() -> int:
	return _commands.size()

## Discard pending commands. Temporary handle numbers are never reused.
func clear() -> void:
	_commands.clear()

## Owned, versioned snapshot including the next temporary handle.
func save_state() -> Dictionary:
	return {"version": 1, "next_temporary": _next_temporary, "commands": _commands.duplicate(true)}

## Replace state atomically. Returns false for malformed or unsupported snapshots.
func load_state(state: Dictionary) -> bool:
	if not _data_valid(state) or state.get("version") != 1:
		return false
	var next_handle: Variant = state.get("next_temporary")
	var records: Variant = state.get("commands")
	if not next_handle is int or next_handle >= 0 or next_handle < -MAX_ID or not records is Array:
		return false
	var declared: Dictionary = {}
	for record in records:
		if not record is Dictionary or not _record_valid(record):
			return false
		var handle: int = record["entity"]
		if record["op"] == "create":
			if handle >= 0 or handle <= next_handle or declared.has(handle):
				return false
			declared[handle] = true
		elif handle < 0 and not declared.has(handle):
			return false
	_commands = records.duplicate(true)
	_next_temporary = next_handle
	return true

## Atomically play into world, clearing commands only on success. Returns
## {ok, error, applied, created: {temporary: real}, elapsed_usec, zone}.
## Failure retains the batch for inspection/discard and leaves world untouched.
## World ownership transfers on success: reacquire nested dictionaries afterwards.
func playback(world: Dictionary) -> Dictionary:
	var started: int = Time.get_ticks_usec()
	if not _world_valid(world):
		return _result(false, "Invalid world layout", 0, {}, started)
	var working: Dictionary = world.duplicate(true)
	var entities: Dictionary = working["entities"]
	var created: Dictionary = {}
	for index in _commands.size():
		var record: Dictionary = _commands[index]
		var entity: int = record["entity"]
		var operation: String = record["op"]
		if operation == "create":
			var real_id: int = working["next_entity_id"]
			if real_id == MAX_ID:
				return _result(false, "Entity IDs exhausted", 0, {}, started)
			working["next_entity_id"] = real_id + 1
			created[entity] = real_id
			entities[real_id] = record["components"].duplicate(true)
			continue
		if entity < 0:
			entity = created.get(entity, 0)
		if not entities.has(entity):
			return _result(false, "Command %d references a missing entity" % index, 0, {}, started)
		match operation:
			"set":
				entities[entity][record["component"]] = _copy(record["value"])
			"remove":
				entities[entity].erase(record["component"])
			"destroy":
				entities.erase(entity)
	var applied: int = _commands.size()
	world.clear()
	world.merge(working)
	_commands.clear()
	var result: Dictionary = _result(true, "", applied, created, started)
	played_back.emit(applied, result["elapsed_usec"])
	return result

func _result(ok: bool, error: String, applied: int, created: Dictionary, started: int) -> Dictionary:
	return {"ok": ok, "error": error, "applied": applied, "created": created,
		"elapsed_usec": Time.get_ticks_usec() - started, "zone": PROFILE_ZONE}

func _world_valid(world: Dictionary) -> bool:
	var next_id: Variant = world.get("next_entity_id")
	var entities: Variant = world.get("entities")
	if not next_id is int or next_id < 1 or not entities is Dictionary:
		return false
	for entity in entities:
		if not entity is int or entity < 1 or entity >= next_id:
			return false
		if not entities[entity] is Dictionary or not _components_valid(entities[entity]):
			return false
	return _data_valid(world)

func _record_valid(record: Dictionary) -> bool:
	var entity: Variant = record.get("entity")
	if not entity is int or entity == 0:
		return false
	match record.get("op"):
		"create":
			return record.get("components") is Dictionary and _components_valid(record["components"])
		"set":
			return record.get("component") is String and not record["component"].is_empty() and record.has("value")
		"remove":
			return record.get("component") is String and not record["component"].is_empty()
		"destroy":
			return true
	return false

func _components_valid(components: Dictionary) -> bool:
	for component in components:
		if not component is String or component.is_empty():
			return false
	return _data_valid(components)

# Limit nesting to reject cyclic containers without recursive overflow.
func _data_valid(value: Variant, depth: int = 0) -> bool:
	if depth > 32:
		return false
	if typeof(value) in [TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID]:
		return false
	if value is Dictionary:
		for key in value:
			if not _data_valid(key, depth + 1) or not _data_valid(value[key], depth + 1):
				return false
	elif value is Array:
		for element in value:
			if not _data_valid(element, depth + 1):
				return false
	return true

func _copy(value: Variant) -> Variant:
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	# Packed arrays have value semantics (copy on write).
	return value
