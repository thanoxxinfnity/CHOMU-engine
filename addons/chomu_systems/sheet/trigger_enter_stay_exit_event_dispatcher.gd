extends Node
class_name ChomuTriggerEnterStayExitEventDispatcher
## Snapshot based trigger dispatcher. Bind an Area3D for automatic physics polling,
## or call step() with stable string IDs from your own collision/query system.
## Memory is O(overlapping actors); each actor occupies one dictionary entry.
## Events are deterministic: sorted exits first, then sorted enter/stay events.
## A new actor enters at elapsed=0; each subsequent occupied tick adds delta.
## Configure the area's collision_mask, monitoring and shape using Godot's API.

## Fired once when an ID first appears in the overlap snapshot.
signal entered(actor_id: StringName)
## Fired on subsequent occupied ticks (never on the enter tick).
signal stayed(actor_id: StringName, elapsed: float, delta: float)
## Fired once when an ID disappears; elapsed is its last occupied duration.
signal exited(actor_id: StringName, elapsed: float)

## Optional group filter used only by Area3D sampling. Empty accepts all bodies.
@export var body_group: StringName = &""
## Body metadata containing a stable string ID. Otherwise the node path is used.
@export var id_metadata: StringName = &"trigger_id"

var _zone: WeakRef
var _occupants: Dictionary = {} # StringName -> elapsed seconds (float).
var _tick: int = 0
var _dispatching: bool = false

## Bind or unbind an area. Sampling runs automatically on physics ticks.
## Rebinding preserves occupants; the next snapshot reconciles old and new IDs.
func bind_area(area: Area3D) -> void:
	_zone = weakref(area) if is_instance_valid(area) else null
	set_physics_process(_zone != null)

func _ready() -> void:
	set_physics_process(_zone != null)

func _physics_process(delta: float) -> void:
	sample_area(delta)

## Sample bodies from the bound area's physics overlap cache. A freed/unbound
## area is an empty snapshot, so remaining occupants receive exits.
func sample_area(delta: float) -> bool:
	var ids: Array = []
	var area: Area3D = _zone.get_ref() as Area3D if _zone != null else null
	if is_instance_valid(area):
		for body: Node3D in area.get_overlapping_bodies():
			if body_group != &"" and not body.is_in_group(body_group):
				continue
			var value: Variant = body.get_meta(id_metadata, str(body.get_path()))
			if value is String or value is StringName:
				ids.append(value)
	else:
		set_physics_process(false)
	return step(ids, delta)

## Advance one snapshot. Duplicate IDs collapse to one actor. IDs must be
## nonempty Strings/StringNames; delta must be finite and nonnegative.
## Invalid or reentrant calls return false without changing state. State is
## committed before callbacks; handlers may query/save but cannot mutate it.
func step(overlapping_ids: Array, delta: float) -> bool:
	if _dispatching or not is_finite(delta) or delta < 0.0:
		return false
	var next: Dictionary = {}
	for value: Variant in overlapping_ids:
		if not (value is String or value is StringName) or str(value).is_empty():
			return false
		next[StringName(value)] = 0.0
	var ordered: Array = next.keys()
	ordered.sort_custom(func(a: StringName, b: StringName) -> bool: return str(a) < str(b))
	var previous: Dictionary = _occupants
	for actor_id: StringName in ordered:
		if previous.has(actor_id):
			var elapsed: float = float(previous[actor_id]) + delta
			if not is_finite(elapsed):
				return false
			next[actor_id] = elapsed
	var removed: Array = []
	for actor_id: StringName in previous:
		if not next.has(actor_id):
			removed.append(actor_id)
	removed.sort_custom(func(a: StringName, b: StringName) -> bool: return str(a) < str(b))
	_occupants = next
	_tick += 1
	_dispatching = true
	for actor_id: StringName in removed:
		exited.emit(actor_id, float(previous[actor_id]))
	for actor_id: StringName in ordered:
		if previous.has(actor_id):
			stayed.emit(actor_id, float(next[actor_id]), delta)
		else:
			entered.emit(actor_id)
	_dispatching = false
	return true

## Sorted copy of current IDs. Callers cannot mutate the internal state.
func get_occupants() -> Array:
	var ids: Array = _occupants.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return str(a) < str(b))
	return ids

## Versioned, JSON-compatible state. Area references and filters are configuration
## and are not serialized. Use stable metadata IDs to restore across scenes.
func save_state() -> Dictionary:
	var records: Array = []
	for actor_id: StringName in get_occupants():
		records.append({"id": str(actor_id), "elapsed": float(_occupants[actor_id])})
	return {"version": 1, "tick": _tick, "occupants": records}

## Atomically restore without signals. Reject malformed state and duplicate IDs.
## Restored occupants produce stays/exits on the next snapshot, not new enters.
func load_state(state: Dictionary) -> bool:
	if _dispatching or state.get("version") != 1:
		return false
	var tick_value: Variant = state.get("tick")
	if not (tick_value is int or tick_value is float):
		return false
	if not is_finite(float(tick_value)) or float(tick_value) < 0.0 or float(tick_value) != floor(float(tick_value)) or float(tick_value) >= 9223372036854775807.0:
		return false
	var records: Variant = state.get("occupants")
	if not records is Array:
		return false
	var restored: Dictionary = {}
	for record: Variant in records:
		if not record is Dictionary:
			return false
		var actor_id: Variant = record.get("id")
		var elapsed: Variant = record.get("elapsed")
		if not (actor_id is String or actor_id is StringName) or str(actor_id).is_empty():
			return false
		if not (elapsed is float or elapsed is int):
			return false
		if not is_finite(float(elapsed)) or float(elapsed) < 0.0 or restored.has(StringName(actor_id)):
			return false
		restored[StringName(actor_id)] = float(elapsed)
	_occupants = restored
	_tick = int(tick_value)
	return true
