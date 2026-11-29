extends RefCounted
class_name ChomuInventorySystem
## Fixed-capacity, deterministic inventory. Item definitions are GUID -> maximum stack
## size; definition assets stay outside this component. Empty slots use GUID "" and 0.
## Mutations visit slots in ascending order and emit once after committing their state.

## Changed indices include removed indices when capacity shrinks. Read state in callbacks.
signal changed(slot_indices: PackedInt32Array)

const MAX_SLOTS: int = 4096
const MAX_STACK: int = 2147483647
const SNAPSHOT_VERSION: int = 1

var _guids := PackedStringArray()
var _quantities := PackedInt32Array()
var _limits: Dictionary = {}

func _init() -> void:
	_guids.resize(16)
	_quantities.resize(16)

## Replace definitions and capacity, clearing all items. Invalid input leaves state intact.
## GUIDs must be nonempty strings and stack limits whole numbers in [1, MAX_STACK].
func configure(slot_count: int, stack_limits: Dictionary) -> bool:
	if slot_count < 0 or slot_count > MAX_SLOTS or not _valid_limits(stack_limits):
		return false
	var affected: int = maxi(slot_count, _guids.size())
	_limits = _copy_limits(stack_limits)
	_guids = PackedStringArray()
	_quantities = PackedInt32Array()
	_guids.resize(slot_count)
	_quantities.resize(slot_count)
	_emit_all(affected)
	return true

## Number of allocated slots (including empty slots).
func capacity() -> int:
	return _guids.size()

## Return a detached {guid: String, quantity: int}; invalid indices return {}.
func get_slot(slot_index: int) -> Dictionary:
	if not _valid_slot(slot_index):
		return {}
	return {"guid": _guids[slot_index], "quantity": _quantities[slot_index]}

## Total units of this definition across every slot.
func count_item(item_guid: String) -> int:
	var total: int = 0
	if item_guid.is_empty():
		return total
	for i in _guids.size():
		if _guids[i] == item_guid:
			total += _quantities[i]
	return total

## Insert up to quantity units, filling existing stacks before empty slots.
## Returns units accepted; unknown GUIDs, nonpositive quantities and overflow are harmless.
func add_item(item_guid: String, quantity: int = 1) -> int:
	if quantity <= 0 or not _limits.has(item_guid):
		return 0
	var remaining: int = quantity
	var limit: int = int(_limits[item_guid])
	var affected := PackedInt32Array()
	for pass_index in 2:
		for i in _guids.size():
			var eligible: bool = _guids[i] == item_guid if pass_index == 0 else _guids[i].is_empty()
			if not eligible:
				continue
			var amount: int = mini(remaining, limit - _quantities[i])
			if amount <= 0:
				continue
			_guids[i] = item_guid
			_quantities[i] += amount
			remaining -= amount
			affected.append(i)
			if remaining == 0:
				break
		if remaining == 0:
			break
	_emit_changes(affected)
	return quantity - remaining

## Remove up to quantity units in slot order; returns units actually removed.
func remove_item(item_guid: String, quantity: int = 1) -> int:
	if quantity <= 0 or item_guid.is_empty():
		return 0
	var remaining: int = quantity
	var affected := PackedInt32Array()
	for i in _guids.size():
		if _guids[i] != item_guid:
			continue
		var amount: int = mini(remaining, _quantities[i])
		_quantities[i] -= amount
		remaining -= amount
		if _quantities[i] == 0:
			_guids[i] = ""
		affected.append(i)
		if remaining == 0:
			break
	_emit_changes(affected)
	return quantity - remaining

## Move/merge up to quantity units (-1 means all). Different items swap only when
## moving the entire source stack. Returns source units moved, or 0 for a rejected move.
func move_item(from_slot: int, to_slot: int, quantity: int = -1) -> int:
	if not _valid_slot(from_slot) or not _valid_slot(to_slot) or from_slot == to_slot:
		return 0
	if quantity == 0 or quantity < -1 or _quantities[from_slot] == 0:
		return 0
	var source_guid: String = _guids[from_slot]
	var requested: int = _quantities[from_slot] if quantity == -1 else mini(quantity, _quantities[from_slot])
	if not _guids[to_slot].is_empty() and _guids[to_slot] != source_guid:
		if requested != _quantities[from_slot]:
			return 0
		_guids[from_slot] = _guids[to_slot]
		_quantities[from_slot] = _quantities[to_slot]
		_guids[to_slot] = source_guid
		_quantities[to_slot] = requested
	else:
		requested = mini(requested, int(_limits[source_guid]) - _quantities[to_slot])
		if requested == 0:
			return 0
		_guids[to_slot] = source_guid
		_quantities[to_slot] += requested
		_quantities[from_slot] -= requested
		if _quantities[from_slot] == 0:
			_guids[from_slot] = ""
	var affected := PackedInt32Array([mini(from_slot, to_slot), maxi(from_slot, to_slot)])
	_emit_changes(affected)
	return requested

## Clear contents while retaining capacity and definitions. Empty inventories emit nothing.
func clear() -> void:
	var affected := PackedInt32Array()
	for i in _guids.size():
		if _quantities[i] > 0:
			_guids[i] = ""
			_quantities[i] = 0
			affected.append(i)
	_emit_changes(affected)

## Detached, JSON-compatible save data: version, stack_limits, slots (GUID array),
## quantities (parallel integer array). Definitions are included for standalone restore.
func save_state() -> Dictionary:
	return {
		"version": SNAPSHOT_VERSION,
		"stack_limits": _limits.duplicate(true),
		"slots": Array(_guids),
		"quantities": Array(_quantities),
	}

## Atomically restore a snapshot, including capacity and definitions. Reject malformed,
## unknown-version, unknown-item, or overfull data without changing state or emitting.
## Accept integral JSON numbers as well as native integers.
func load_state(snapshot: Dictionary) -> bool:
	if not _whole_number(snapshot.get("version"), SNAPSHOT_VERSION, SNAPSHOT_VERSION):
		return false
	var limits_value: Variant = snapshot.get("stack_limits")
	var slots_value: Variant = snapshot.get("slots")
	var quantities_value: Variant = snapshot.get("quantities")
	if not limits_value is Dictionary or not slots_value is Array or not quantities_value is Array:
		return false
	var limits: Dictionary = limits_value
	var slots: Array = slots_value
	var quantities: Array = quantities_value
	if not _valid_limits(limits) or slots.size() > MAX_SLOTS or slots.size() != quantities.size():
		return false
	var next_guids := PackedStringArray()
	var next_quantities := PackedInt32Array()
	for i in slots.size():
		if not slots[i] is String or not _whole_number(quantities[i], 0, MAX_STACK):
			return false
		var guid: String = slots[i]
		var amount: int = int(quantities[i])
		if guid.is_empty():
			if amount != 0:
				return false
		elif not limits.has(guid) or amount == 0 or amount > int(limits[guid]):
			return false
		next_guids.append(guid)
		next_quantities.append(amount)
	var affected: int = maxi(_guids.size(), next_guids.size())
	_guids = next_guids
	_quantities = next_quantities
	_limits = _copy_limits(limits)
	_emit_all(affected)
	return true

func _valid_slot(slot_index: int) -> bool:
	return slot_index >= 0 and slot_index < _guids.size()

func _copy_limits(limits: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key: Variant in limits:
		result[key] = int(limits[key])
	return result

func _valid_limits(limits: Dictionary) -> bool:
	for key: Variant in limits:
		if not key is String:
			return false
		var guid: String = key
		if guid.is_empty() or not _whole_number(limits[key], 1, MAX_STACK):
			return false
	return true

func _whole_number(value: Variant, minimum: int, maximum: int) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	return is_finite(float(value)) and value >= minimum and value <= maximum and floor(float(value)) == float(value)

func _emit_all(slot_count: int) -> void:
	var affected := PackedInt32Array()
	for i in slot_count:
		affected.append(i)
	_emit_changes(affected)

func _emit_changes(affected: PackedInt32Array) -> void:
	if not affected.is_empty():
		affected.sort()
		changed.emit(affected)
