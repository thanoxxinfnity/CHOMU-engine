extends RefCounted
class_name ChomuEventQuestGraph
## Deterministic quest DAG. No SceneTree, rendering, clocks, or random choices required.
## Definitions: {id: String, prerequisites: Array[String] = [], mode: "all"|"any",
## event: String = "", target: int = 1, data: Dictionary = {}}.
## Empty event means manual completion; roots activate on start(). IDs are unique.
## Authored order determines activation/completion order. Definitions are copied.
## Mutations from signal handlers are rejected; query/save calls are safe.

signal node_activated(node_id: String)
signal node_completed(node_id: String)
signal node_failed(node_id: String)
signal graph_completed()

const LOCKED := "locked"
const ACTIVE := "active"
const COMPLETED := "completed"
const FAILED := "failed"
const PROFILE_ZONE := "Event/quest graph/Core implementation"

## Last validation error; invalid configure/load operations preserve the current graph.
var last_error: String = ""
var _definitions: Array = []
var _nodes: Dictionary = {}
var _states: Dictionary = {}
var _started: bool = false
var _busy: bool = false

## Replace the graph atomically and reset progress. Rejects dangling edges and cycles.
func configure(definitions: Array) -> bool:
	if _busy:
		return false
	var parsed: Dictionary = _parse(definitions)
	if parsed.has("error"):
		last_error = parsed["error"]
		return false
	_definitions = parsed["definitions"]
	_nodes = parsed["nodes"]
	_states = {}
	for definition: Dictionary in _definitions:
		var node_id: String = definition["id"]
		_states[node_id] = {"status": LOCKED, "count": 0}
	_started = false
	last_error = ""
	return true

## Activate roots once. Returns false if empty, already started, or dispatching signals.
func start() -> bool:
	if _busy or _started or _nodes.is_empty():
		return false
	_busy = true
	_started = true
	var notifications: Array = []
	_activate(notifications)
	_emit(notifications)
	return true

## Add a positive amount to matching active objectives. Newly unlocked nodes do not
## consume this event. Returns completed IDs in authored order; unknown events are no-ops.
func dispatch(event_id: String, amount: int = 1) -> Array[String]:
	var completed: Array[String] = []
	if _busy or not _started or event_id.is_empty() or amount <= 0:
		return completed
	_busy = true
	var notifications: Array = []
	for definition: Dictionary in _definitions:
		var node_id: String = definition["id"]
		var state: Dictionary = _states[node_id]
		if state["status"] != ACTIVE or definition["event"] != event_id:
			continue
		var remaining: int = definition["target"] - state["count"]
		state["count"] += mini(amount, remaining)
		if state["count"] == definition["target"]:
			state["status"] = COMPLETED
			completed.append(node_id)
			notifications.append([COMPLETED, node_id])
	_finish(notifications)
	return completed

## Complete an active manual objective. Event objectives must progress via dispatch().
func complete_node(node_id: String) -> bool:
	if _busy or not _nodes.has(node_id):
		return false
	if _states[node_id]["status"] != ACTIVE or _nodes[node_id]["event"] != "":
		return false
	_busy = true
	_states[node_id]["status"] = COMPLETED
	_finish([[COMPLETED, node_id]])
	return true

## Permanently fail an active objective. Dependents requiring it remain locked.
## An "any" dependent can still activate through another completed prerequisite.
func fail_node(node_id: String) -> bool:
	if _busy or not _states.has(node_id) or _states[node_id]["status"] != ACTIVE:
		return false
	_busy = true
	_states[node_id]["status"] = FAILED
	_finish([[FAILED, node_id]])
	return true

## Return a detached {status, count} snapshot, or {} for an unknown ID.
func get_node_state(node_id: String) -> Dictionary:
	return _states.get(node_id, {}).duplicate(true)

## Return copied normalized definitions, including caller metadata in data.
func get_definitions() -> Array:
	return _definitions.duplicate(true)

## True only when a started graph has every objective completed.
func is_completed() -> bool:
	if not _started:
		return false
	for state: Dictionary in _states.values():
		if state["status"] != COMPLETED:
			return false
	return true

## Self-contained, versioned snapshot suitable for JSON.stringify/parse_string.
func save_state() -> Dictionary:
	return {"version": 1, "definitions": get_definitions(), "started": _started,
		"states": _states.duplicate(true)}

## Atomically restore a snapshot, including definitions. Emits no gameplay signals.
## Accepts JSON numeric values, rejects inconsistent progress and malformed graphs.
func load_state(snapshot: Dictionary) -> bool:
	if _busy:
		return false
	if snapshot.get("version") != 1 or not snapshot.get("definitions") is Array or not snapshot.get("states") is Dictionary or not snapshot.get("started") is bool:
		last_error = "Invalid snapshot envelope"
		return false
	var parsed: Dictionary = _parse(snapshot["definitions"])
	if parsed.has("error"):
		last_error = parsed["error"]
		return false
	var nodes: Dictionary = parsed["nodes"]
	var states: Dictionary = snapshot["states"].duplicate(true)
	var started: bool = snapshot["started"]
	if states.size() != nodes.size() or (started and nodes.is_empty()):
		last_error = "Snapshot node set mismatch"
		return false
	for node_id: String in nodes:
		if not states.get(node_id) is Dictionary:
			last_error = "Missing node state"
			return false
		var state: Dictionary = states[node_id]
		var status: String = str(state.get("status", ""))
		var count_value = state.get("count")
		var target: int = nodes[node_id]["target"]
		if status not in [LOCKED, ACTIVE, COMPLETED, FAILED] or not _integer(count_value) or count_value < 0 or count_value > target:
			last_error = "Invalid node progress"
			return false
		state["count"] = int(count_value)
		if (status == LOCKED and count_value != 0) or (nodes[node_id]["event"] == "" and count_value != 0) or (nodes[node_id]["event"] != "" and ((status == COMPLETED) != (count_value == target))):
			last_error = "Inconsistent objective count"
			return false
	# Validate prerequisite statuses only after every state has been checked.
	for node_id: String in nodes:
		var eligible: bool = _eligible(nodes[node_id], states)
		var status: String = states[node_id]["status"]
		if (not started and status != LOCKED) or (started and ((status == LOCKED) == eligible)):
			last_error = "Inconsistent prerequisite state"
			return false
	_definitions = parsed["definitions"]
	_nodes = nodes
	_states = states
	_started = started
	last_error = ""
	return true

func _finish(notifications: Array) -> void:
	_activate(notifications)
	if is_completed():
		notifications.append(["done", ""])
	_emit(notifications)

func _activate(notifications: Array) -> void:
	for definition: Dictionary in _definitions:
		var node_id: String = definition["id"]
		if _states[node_id]["status"] == LOCKED and _eligible(_nodes[node_id], _states):
			_states[node_id]["status"] = ACTIVE
			notifications.append([ACTIVE, node_id])

func _emit(notifications: Array) -> void:
	for notification: Array in notifications:
		match notification[0]:
			ACTIVE: node_activated.emit(notification[1])
			COMPLETED: node_completed.emit(notification[1])
			FAILED: node_failed.emit(notification[1])
			"done": graph_completed.emit()
	_busy = false

func _eligible(definition: Dictionary, states: Dictionary) -> bool:
	var dependencies: Array = definition["prerequisites"]
	if dependencies.is_empty():
		return true
	var complete_count: int = 0
	for dependency: String in dependencies:
		if states[dependency]["status"] == COMPLETED:
			complete_count += 1
	return complete_count > 0 if definition["mode"] == "any" else complete_count == dependencies.size()

func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floor(float(value))

func _parse(definitions: Array) -> Dictionary:
	var normalized: Array = []
	var nodes: Dictionary = {}
	for entry: Variant in definitions:
		if not entry is Dictionary or not entry.get("id") is String or entry["id"].is_empty():
			return {"error": "Each node needs a nonempty String id"}
		var node_id: String = entry["id"]
		var dependencies = entry.get("prerequisites", [])
		var event_id = entry.get("event", "")
		var target_value = entry.get("target", 1)
		var mode_value = entry.get("mode", "all")
		if nodes.has(node_id) or not dependencies is Array or not event_id is String or not _integer(target_value) or target_value < 1 or target_value > 2147483647 or mode_value not in ["all", "any"] or not entry.get("data", {}) is Dictionary:
			return {"error": "Invalid or duplicate node: " + node_id}
		var seen: Dictionary = {}
		for dependency: Variant in dependencies:
			if not dependency is String or seen.has(dependency):
				return {"error": "Invalid or duplicate prerequisite: " + node_id}
			seen[dependency] = true
		var definition: Dictionary = {"id": node_id, "prerequisites": dependencies.duplicate(),
			"event": event_id, "target": int(target_value), "mode": mode_value,
			"data": entry.get("data", {}).duplicate(true)}
		nodes[node_id] = definition
		normalized.append(definition)
	var visited: Dictionary = {}
	for definition: Dictionary in normalized:
		for dependency: String in definition["prerequisites"]:
			if not nodes.has(dependency):
				return {"error": "Unknown prerequisite: " + dependency}
	for iteration: int in nodes.size():
		for node_id: String in nodes:
			var ready: bool = true
			for dependency: String in nodes[node_id]["prerequisites"]:
				if not visited.has(dependency):
					ready = false
			if ready:
				visited[node_id] = true
	if visited.size() != nodes.size():
		return {"error": "Prerequisite graph contains a cycle"}
	return {"definitions": normalized, "nodes": nodes}
