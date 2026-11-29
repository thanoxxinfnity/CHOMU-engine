extends RefCounted
class_name ChomuEventBusMessagingSystem
## Headless, single-threaded topic bus. Connect modules using payload Dictionaries.
## Topics are exact, nonempty StringNames. Delivery is highest priority first,
## then subscription order. Duplicate subscriptions are independent tokens.
## Payloads contain only null, bool, int, finite float, String, Array and
## String-keyed Dictionary data (at most 32 nested containers). Every listener
## receives its own deep copy. Objects, Resources and cyclic data are rejected.
## No clocks or randomness are used: ordering depends solely on API calls.
## Runtime layout: token -> listener record, topic -> ordered tokens, and a
## bounded queue of {topic, payload, sequence}. Callbacks are never serialized.

const MAX_CAPACITY: int = 65536
const MAX_DEPTH: int = 32
const MAX_SEQUENCE: int = 9223372036854775807

var _listeners: Dictionary = {}
var _topics: Dictionary = {}
var _next_token: int = 1
var _capacity: int = 256
var _queue: Array = []
var _head: int = 0
var _next_sequence: int = 1
var _dispatch_depth: int = 0
var _flushing: bool = false

## Construct a bus with a bounded pending-message capacity (clamped to 1..65536).
func _init(queue_capacity: int = 256) -> void:
	_capacity = clampi(queue_capacity, 1, MAX_CAPACITY)

## Subscribe callback(payload: Dictionary); return a positive removal token,
## or 0 for an empty topic/invalid callback. Once-listeners are removed BEFORE
## invocation, so recursive publish cannot invoke them twice.
func subscribe(topic: StringName, callback: Callable, priority: int = 0, once: bool = false) -> int:
	if topic == &"" or not callback.is_valid() or _next_token == MAX_SEQUENCE:
		return 0
	var token: int = _next_token
	_next_token += 1
	_listeners[token] = {"topic": topic, "callback": callback, "priority": priority, "once": once}
	var tokens: Array = _topics.get(topic, [])
	var insertion: int = tokens.size()
	for index in tokens.size():
		var other: Dictionary = _listeners[tokens[index]]
		if priority > int(other["priority"]):
			insertion = index
			break
	tokens.insert(insertion, token)
	_topics[topic] = tokens
	return token

## Remove a subscription. Returns false for an already removed/unknown token.
func unsubscribe(token: int) -> bool:
	if not _listeners.has(token):
		return false
	var topic: StringName = _listeners[token]["topic"]
	var tokens: Array = _topics[topic]
	tokens.erase(token)
	if tokens.is_empty():
		_topics.erase(topic)
	_listeners.erase(token)
	return true

## Remove all runtime listeners without changing queued messages or token IDs.
func clear_subscriptions() -> void:
	_listeners.clear()
	_topics.clear()

## Deliver now; return callbacks invoked, or -1 for invalid data/topic or the
## recursion limit (32). Added listeners wait until the next publish; listeners
## removed before their turn are skipped. Freed callback targets are pruned.
func publish(topic: StringName, payload: Dictionary = {}) -> int:
	if topic == &"" or _dispatch_depth >= MAX_DEPTH or not _valid_data(payload):
		return -1
	var owned_payload: Dictionary = payload.duplicate(true)
	var snapshot: Array = _topics.get(topic, []).duplicate()
	var delivered: int = 0
	_dispatch_depth += 1
	for token_value in snapshot:
		var token: int = token_value
		if not _listeners.has(token):
			continue
		var record: Dictionary = _listeners[token]
		var callback: Callable = record["callback"]
		if not callback.is_valid():
			unsubscribe(token)
			continue
		if bool(record["once"]):
			unsubscribe(token)
		callback.call(owned_payload.duplicate(true))
		delivered += 1
	_dispatch_depth -= 1
	return delivered

## Append a deep-copied deferred message. Return false when full or invalid;
## overflow rejects the new message and never silently drops an older message.
func post(topic: StringName, payload: Dictionary = {}) -> bool:
	if topic == &"" or pending_count() >= _capacity or not _valid_data(payload):
		return false
	if _next_sequence == MAX_SEQUENCE:
		return false
	_queue.append({"topic": String(topic), "payload": payload.duplicate(true), "sequence": _next_sequence})
	_next_sequence += 1
	return true

## Dispatch at most max_messages pending at entry, in FIFO order. Messages
## posted by callbacks wait for another flush. Return messages consumed (even
## those with no listeners). Reentrant flush and flush inside publish return 0.
func flush(max_messages: int = 64) -> int:
	if _flushing or _dispatch_depth > 0 or max_messages <= 0 or pending_count() == 0:
		return 0
	var cutoff: int = _next_sequence - 1
	var consumed: int = 0
	_flushing = true
	while consumed < max_messages and pending_count() > 0:
		var event: Dictionary = _queue[_head]
		if int(event["sequence"]) > cutoff:
			break
		_queue[_head] = null
		_head += 1
		consumed += 1
		publish(StringName(event["topic"]), event["payload"])
	_flushing = false
	_queue = _queue.slice(_head)
	_head = 0
	return consumed

## Number of undelivered queued messages; capacity bounds payload storage.
func pending_count() -> int:
	return _queue.size() - _head

## Discard queued messages, including during a callback. Does not reset IDs.
func clear_pending() -> void:
	_queue.clear()
	_head = 0

## Return a detached versioned state Dictionary. Save it using store_var or
## equivalent Variant storage. Only pending messages/configuration are saved.
func save_state() -> Dictionary:
	return {"version": 1, "capacity": _capacity, "next_sequence": _next_sequence, "pending": _queue.slice(_head).duplicate(true)}

## Atomically restore queue/configuration; keep existing runtime subscriptions.
## Reject malformed/unsupported states and calls made during dispatch/flush.
func load_state(state: Dictionary) -> bool:
	if _dispatch_depth > 0 or _flushing:
		return false
	if not _integer_field(state, "version") or state["version"] != 1:
		return false
	if not _integer_field(state, "capacity") or not _integer_field(state, "next_sequence"):
		return false
	var capacity: int = state["capacity"]
	var next_sequence: int = state["next_sequence"]
	if capacity < 1 or capacity > MAX_CAPACITY or next_sequence < 1:
		return false
	if not state.get("pending") is Array:
		return false
	var pending: Array = state["pending"]
	if pending.size() > capacity:
		return false
	var previous_sequence: int = 0
	for value in pending:
		if not value is Dictionary:
			return false
		var event: Dictionary = value
		if not event.get("topic") is String or String(event["topic"]).is_empty():
			return false
		if not event.get("payload") is Dictionary or not _valid_data(event["payload"]):
			return false
		if not _integer_field(event, "sequence"):
			return false
		var sequence: int = event["sequence"]
		if sequence <= previous_sequence or sequence >= next_sequence:
			return false
		previous_sequence = sequence
	# Copy only the documented schema, excluding unknown user-owned values.
	var restored: Array = []
	for value in pending:
		var event: Dictionary = value
		restored.append({"topic": event["topic"], "payload": event["payload"].duplicate(true), "sequence": event["sequence"]})
	_capacity = capacity
	_next_sequence = next_sequence
	_queue = restored
	_head = 0
	return true

func _integer_field(data: Dictionary, key: String) -> bool:
	return data.has(key) and typeof(data[key]) == TYPE_INT

func _valid_data(value: Variant, depth: int = 0) -> bool:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return true
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			if depth >= MAX_DEPTH:
				return false
			for element in value:
				if not _valid_data(element, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			if depth >= MAX_DEPTH:
				return false
			for key in value:
				if typeof(key) != TYPE_STRING or not _valid_data(value[key], depth + 1):
					return false
			return true
	return false
