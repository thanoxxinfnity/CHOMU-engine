extends RefCounted
class_name ChomuEventListenerDelegateSystem
## S-90: Synchronous, deterministic event bus with serializable delegate subscriptions.
## Bind a named Callable taking one Dictionary, then add listeners for custom events.
## Higher priorities run first; equal priorities retain registration order. Payloads
## are shared by reference, as with native signals; treat them as read-only in handlers.
## Registry changes during firing commit in request order after the outermost fire.
## Runtime Callables are never serialized. Rebind their keys before or after loading.
## Layout: event -> ordered listener records, ID -> record, key -> runtime Callable.
## No Nodes, per-frame processing, rendering, random ordering, or platform SIMD needed.
## Use on one thread. The recursion limit bounds stack usage on mobile devices.

const STATE_VERSION: int = 1
const MAX_DISPATCH_DEPTH: int = 32

var _events: Dictionary = {}
var _by_id: Dictionary = {}
var _delegates: Dictionary = {}
var _next_id: int = 1
var _dispatch_depth: int = 0
var _pending: Array[Dictionary] = []
var _claimed_once: Dictionary = {}

## Registers or replaces a named delegate. Invalid keys/Callables return false.
## Binding changes during dispatch follow the same deferred rule as listeners.
func register_delegate(delegate_key: StringName, callback: Callable) -> bool:
	if delegate_key == &"" or not callback.is_valid():
		return false
	_submit({"op": "bind", "key": delegate_key, "callback": callback})
	return true

## Removes a runtime binding, retaining subscriptions for later rebinding.
func unregister_delegate(delegate_key: StringName) -> void:
	_submit({"op": "unbind", "key": delegate_key})

## Returns a positive subscription token, or zero for an empty event/delegate key.
## Duplicate subscriptions are allowed. Unbound delegates are skipped when fired.
func add_listener(event_key: StringName, delegate_key: StringName, priority: int = 0, once: bool = false) -> int:
	if event_key == &"" or delegate_key == &"" or _next_id == 9223372036854775807:
		return 0
	var token: int = _next_id
	_next_id += 1
	_submit({"op": "add", "record": {"id": token, "event": event_key, "delegate": delegate_key, "priority": priority, "once": once}})
	return token

## Removes exactly one subscription; unknown tokens are harmless.
func remove_listener(token: int) -> void:
	_submit({"op": "remove", "id": token})

## Clears one event, or all subscriptions when event_key is empty. Keeps bindings.
func clear_listeners(event_key: StringName = &"") -> void:
	_submit({"op": "clear", "event": event_key})

## Counts committed subscriptions (including unbound delegates). Deferred changes
## become visible after the outermost dispatch returns.
func listener_count(event_key: StringName = &"") -> int:
	if event_key == &"":
		return _by_id.size()
	var records: Array = _events.get(event_key, [])
	return records.size()

## Immediately dispatches payload; returns callbacks delivered by this invocation.
## Nested dispatch is supported up to MAX_DISPATCH_DEPTH; deeper calls return zero.
## One-shot subscriptions are claimed before invoking user code, so recursive fires
## cannot invoke them twice. Dead Object Callables are skipped without engine errors.
func fire_event(event_key: StringName, payload: Dictionary = {}) -> int:
	if _dispatch_depth >= MAX_DISPATCH_DEPTH:
		return 0
	_dispatch_depth += 1
	var delivered: int = 0
	var records: Array = _events.get(event_key, [])
	for value in records:
		var record: Dictionary = value
		var token: int = record["id"]
		if _claimed_once.has(token):
			continue
		var callback: Callable = _delegates.get(record["delegate"], Callable())
		if not callback.is_valid():
			continue
		if record["once"]:
			_claimed_once[token] = true
			_pending.append({"op": "remove", "id": token})
		callback.call(payload)
		delivered += 1
	_dispatch_depth -= 1
	if _dispatch_depth == 0:
		for command in _pending:
			_apply(command)
		_pending.clear()
		_claimed_once.clear()
	return delivered

## Returns versioned, JSON-compatible state with no Object/Callable references.
## Returns {} during dispatch: snapshots are only supported at a stable boundary.
func save_state() -> Dictionary:
	if _dispatch_depth != 0:
		return {}
	var listeners: Array = []
	var tokens: Array = _by_id.keys()
	tokens.sort()
	for token in tokens:
		var record: Dictionary = _by_id[token]
		listeners.append({"id": record["id"], "event": str(record["event"]), "delegate": str(record["delegate"]), "priority": record["priority"], "once": record["once"]})
	return {"version": STATE_VERSION, "next_id": _next_id, "listeners": listeners}

## Atomically restores subscriptions, retaining runtime bindings. Invalid state or
## loading during dispatch returns false and leaves the bus unchanged. Accepts
## integral JSON numbers as well as ints, allowing JSON stringify/parse round trips.
func load_state(state: Dictionary) -> bool:
	if _dispatch_depth != 0 or not _is_integer(state.get("version")) or int(state["version"]) != STATE_VERSION:
		return false
	if not _is_integer(state.get("next_id")) or not state.get("listeners") is Array:
		return false
	var next_token: int = int(state["next_id"])
	if next_token <= 0:
		return false
	var restored: Array[Dictionary] = []
	var seen: Dictionary = {}
	for value in state["listeners"]:
		if not value is Dictionary:
			return false
		var record: Dictionary = value
		if not _is_integer(record.get("id")) or not _is_integer(record.get("priority")):
			return false
		if not record.get("event") is String or not record.get("delegate") is String or not record.get("once") is bool:
			return false
		var token: int = int(record["id"])
		if token <= 0 or token >= next_token or seen.has(token) or record["event"].is_empty() or record["delegate"].is_empty():
			return false
		seen[token] = true
		restored.append({"id": token, "event": StringName(record["event"]), "delegate": StringName(record["delegate"]), "priority": int(record["priority"]), "once": record["once"]})
	_events.clear()
	_by_id.clear()
	_next_id = next_token
	for record in restored:
		_insert_record(record)
	return true

func _is_integer(value: Variant) -> bool:
	if value is int:
		return true
	# Floats above the exact JSON integer range cannot safely represent tokens.
	return value is float and is_finite(value) and absf(value) <= 9007199254740991.0 and value == floor(value)

func _submit(command: Dictionary) -> void:
	if _dispatch_depth > 0:
		_pending.append(command)
	else:
		_apply(command)

func _insert_record(record: Dictionary) -> void:
	var event_key: StringName = record["event"]
	if not _events.has(event_key):
		_events[event_key] = []
	var records: Array = _events[event_key]
	var offset: int = 0
	while offset < records.size():
		var existing: Dictionary = records[offset]
		if record["priority"] > existing["priority"] or (record["priority"] == existing["priority"] and record["id"] < existing["id"]):
			break
		offset += 1
	records.insert(offset, record)
	_by_id[record["id"]] = record

func _remove_record(token: int) -> void:
	if not _by_id.has(token):
		return
	var record: Dictionary = _by_id[token]
	var records: Array = _events[record["event"]]
	for offset in records.size():
		if records[offset]["id"] == token:
			records.remove_at(offset)
			break
	if records.is_empty():
		_events.erase(record["event"])
	_by_id.erase(token)

func _apply(command: Dictionary) -> void:
	match command["op"]:
		"bind":
			_delegates[command["key"]] = command["callback"]
		"unbind":
			_delegates.erase(command["key"])
		"add":
			_insert_record(command["record"])
		"remove":
			_remove_record(command["id"])
		"clear":
			var event_key: StringName = command["event"]
			if event_key == &"":
				_events.clear()
				_by_id.clear()
			else:
				var records: Array = _events.get(event_key, [])
				for record in records:
					_by_id.erase(record["id"])
				_events.erase(event_key)
