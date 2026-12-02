extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/handle_based_resource_indirection_pointe.gd")

func run(t: Node) -> void:
	var table = Impl.new(3)
	var first: Resource = Resource.new()
	var second: Resource = Resource.new()
	var third: Resource = Resource.new()
	var first_handle: int = table.insert(first)
	var second_handle: int = table.insert(second)
	var duplicate_handle: int = table.insert(first)
	t.check("S-98 registration and bounded allocation", first_handle == 4294967297 and second_handle == 4294967298 and duplicate_handle != first_handle and table.resolve(duplicate_handle) == first and table.get_count() == 3 and table.insert(third) == 0 and table.insert(null) == 0, "Generation/index encoding, independent registrations, hard capacity and null rejection")

	var malformed_ok: bool = true
	for handle in [0, -1, 1, 4294967296, 4294967300, 8589934593, 9223372036854775807]:
		malformed_ok = malformed_ok and not table.contains(handle) and table.resolve(handle) == null and not table.remove(handle) and not table.replace(handle, third)
	t.check("S-98 malformed handles are safe", malformed_ok and table.get_count() == 3, "Zero, negative, zero index, out of bounds and wrong generation do not mutate")

	var replaced: bool = table.replace(first_handle, third)
	var null_rejected: bool = not table.replace(first_handle, null)
	t.check("S-98 indirection preserves handle identity", replaced and null_rejected and table.resolve(first_handle) == third and table.resolve(duplicate_handle) == first and table.get_count() == 3, "Only the selected registration redirects")

	var removed: bool = table.remove(second_handle)
	var double_remove_rejected: bool = not table.remove(second_handle)
	var reused_handle: int = table.insert(second)
	t.check("S-98 stale handle cannot alias reused slot", removed and double_remove_rejected and reused_handle == 8589934594 and table.resolve(second_handle) == null and table.resolve(reused_handle) == second and table.get_slot_count() == 3, "Reuses storage and increments generation exactly once")

	table.remove(first_handle)
	table.remove(duplicate_handle)
	var snapshot: Dictionary = table.save_state()
	var restored = Impl.new(1)
	var loaded: bool = restored.load_state(snapshot)
	var expected_next: int = table.insert(third)
	var restored_next: int = restored.insert(third)
	var expected_after: int = table.insert(first)
	var restored_after: int = restored.insert(first)
	t.check("S-98 state round trip preserves allocation order", loaded and restored.get_capacity() == 3 and restored.get_count() == 3 and restored_next == expected_next and restored_after == expected_after and restored.resolve(reused_handle) == second and restored.get_handles() == table.get_handles(), "Resource identities, generations and LIFO order survive restore")

	var snapshot_isolated: bool = snapshot["resources"][2] == null
	snapshot["resources"][1] = third
	snapshot["generations"][1] = 17
	snapshot["free_slots"][0] = 1
	t.check("S-98 snapshot containers are detached", snapshot_isolated and table.resolve(reused_handle) == second and restored.resolve(reused_handle) == second and restored.contains(restored_after), "Snapshot and live metadata do not share mutable containers")

	var valid_state: Dictionary = restored.save_state()
	var invalid_states: Array[Dictionary] = []
	var bad: Dictionary = valid_state.duplicate(true)
	bad["version"] = 2
	invalid_states.append(bad)
	bad = valid_state.duplicate(true)
	bad["capacity"] = 0
	invalid_states.append(bad)
	bad = valid_state.duplicate(true)
	bad["generations"] = PackedInt32Array([1])
	invalid_states.append(bad)
	bad = valid_state.duplicate(true)
	bad["generations"][0] = 0
	invalid_states.append(bad)
	bad = valid_state.duplicate(true)
	bad["free_slots"] = PackedInt32Array([0])
	invalid_states.append(bad)
	bad = valid_state.duplicate(true)
	bad["free_slots"] = PackedInt32Array([99])
	invalid_states.append(bad)
	bad = valid_state.duplicate(true)
	bad["resources"] = ["not a resource", null, null]
	invalid_states.append(bad)
	bad = {"version": 1, "capacity": 3, "resources": [null, null], "generations": PackedInt32Array([1, 1]), "free_slots": PackedInt32Array([0, 0])}
	invalid_states.append(bad)
	bad = {"version": 1, "capacity": 3, "resources": [null], "generations": PackedInt32Array([1]), "free_slots": PackedInt32Array()}
	invalid_states.append(bad)
	invalid_states.append({})
	var rejected_all: bool = true
	for invalid_state in invalid_states:
		rejected_all = rejected_all and not restored.load_state(invalid_state)
	t.check("S-98 invalid state is rejected atomically", rejected_all and restored.save_state() == valid_state and restored.resolve(reused_handle) == second, "Rejects schema, type, capacity, generation, free-list and occupancy corruption")

	var before_clear: PackedInt64Array = restored.get_handles()
	restored.clear()
	restored.clear()
	var all_stale: bool = true
	for handle in before_clear:
		all_stale = all_stale and not restored.contains(handle)
	var after_clear: int = restored.insert(first)
	t.check("S-98 clear releases registrations without ABA", all_stale and restored.get_count() == 1 and restored.get_slot_count() == 3 and restored.resolve(after_clear) == first and not before_clear.has(after_clear), "Repeated clear is harmless and slot history is retained")

	var exhausted = Impl.new(1)
	var near_limit: Dictionary = {"version": 1, "capacity": 1, "resources": [first], "generations": PackedInt32Array([2147483646]), "free_slots": PackedInt32Array()}
	var near_loaded: bool = exhausted.load_state(near_limit)
	var near_handle: int = (2147483646 << 32) | 1
	var near_removed: bool = exhausted.remove(near_handle)
	var last_handle: int = exhausted.insert(second)
	var last_live: bool = exhausted.contains(last_handle) and last_handle == ((2147483647 << 32) | 1)
	var last_removed: bool = exhausted.remove(last_handle)
	var retired_copy = Impl.new()
	var retirement_loaded: bool = retired_copy.load_state(exhausted.save_state())
	t.check("S-98 generation exhaustion retires instead of wrapping", near_loaded and near_removed and last_live and last_removed and exhausted.insert(first) == 0 and exhausted.get_count() == 0 and retirement_loaded and retired_copy.insert(first) == 0 and not retired_copy.contains(near_handle), "Final generation remains usable once; retirement survives serialization")

	var ownership_case: Dictionary = _make_ownership_case()
	var owner: Object = ownership_case["owner"]
	var weak: WeakRef = ownership_case["weak"]
	var tracked_handle: int = ownership_case["handle"]
	var held_alive: bool = weak.get_ref() != null
	owner.call("remove", tracked_handle)
	var released_after_remove: bool = weak.get_ref() == null
	t.check("S-98 resource ownership follows registration lifetime", held_alive and released_after_remove, "Strong reference retained=" + str(held_alive) + ", released after removal=" + str(released_after_remove))

func _make_ownership_case() -> Dictionary:
	var owner = Impl.new()
	var tracked: Resource = Resource.new()
	var weak: WeakRef = weakref(tracked)
	var handle: int = owner.insert(tracked)
	return {"owner": owner, "weak": weak, "handle": handle}
