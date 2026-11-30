extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/component_storage_system.gd")

func run(t: Node) -> void:
	var store = Impl.new()
	var first: int = store.create_entity()
	var middle: int = store.create_entity()
	var last: int = store.create_entity()
	t.check("S-70 entity allocation", first == 1 and middle == 2 and last == 3
		and store.entity_count() == 3 and not store.has_entity(0), "monotonic live IDs")

	var source: Dictionary = {"position": Vector3(1, 2, 3), "nested": {"hp": 10},
		"weights": PackedFloat32Array([0.25, 0.75])}
	var added: bool = store.add_component(first, "Transform", source)
	source["nested"]["hp"] = 0
	var copy: Dictionary = store.get_component(first, "Transform")
	copy["nested"]["hp"] = 1
	copy["weights"][0] = 9.0
	var original: Dictionary = store.get_component(first, "Transform")
	t.check("S-70 payload ownership", added and original["nested"]["hp"] == 10
		and original["position"] == Vector3(1, 2, 3) and original["weights"][0] == 0.25,
		"nested containers and packed arrays copied on write and read")

	var duplicate_rejected: bool = not store.add_component(first, "Transform", {})
	var replaced: bool = store.set_component(first, "Transform", {"x": 7})
	store.set_component(first, "Mesh", {"asset": "res://mesh.tres"})
	store.set_component(middle, "Transform", {"x": 8})
	store.set_component(last, "Transform", {"x": 9})
	store.set_component(last, "Script", {})
	t.check("S-70 component API", duplicate_rejected and replaced
		and store.get_component(first, "Transform") == {"x": 7}
		and store.get_component_types(first) == ["Mesh", "Transform"]
		and store.component_count("Transform") == 3 and store.has_component(last, "Script"),
		"upsert, add-only, empty payloads, type enumeration")

	t.check("S-70 deterministic queries", store.query_all(["Transform"]) == [first, middle, last]
		and store.query_all(["Mesh", "Transform"]) == [first]
		and store.query_any(["Script", "Mesh", "Mesh"]) == [first, last]
		and store.query_all([], ["Mesh"]) == [middle, last]
		and store.query_any(["Transform"], ["Script"]) == [first, middle]
		and store.query_all(["Unknown"]).is_empty() and store.query_any([]).is_empty()
		and store.query_all([123]).is_empty(), "AND, OR, exclusions, empty and invalid inputs")

	var removed_middle: bool = store.remove_component(middle, "Transform")
	var moved_data_ok: bool = store.get_component(last, "Transform") == {"x": 9}
	store.set_component(last, "Transform", {"x": 11})
	var destroyed_first: bool = store.destroy_entity(first)
	t.check("S-70 swap removal and destruction", removed_middle and moved_data_ok
		and destroyed_first and not store.has_entity(first) and store.entity_count() == 2
		and store.get_component_types(first).is_empty() and store.component_count("Mesh") == 0
		and store.component_count("Transform") == 1
		and store.get_component(last, "Transform") == {"x": 11}
		and not store.destroy_entity(first) and not store.remove_component(middle, "Transform"),
		"moved sparse indices repaired, all destroyed components removed")

	var before_invalid: Dictionary = store.save_state()
	var unsafe: RefCounted = RefCounted.new()
	t.check("S-70 invalid writes are inert", not store.set_component(first, "Transform", {})
		and not store.set_component(last, "", {})
		and not store.set_component(last, "Script", {"nested": [unsafe]})
		and not store.set_component(last, "Script", {"callback": Callable(self, "run")})
		and store.get_component(999, "Transform").is_empty()
		and store.save_state() == before_invalid, "unknown IDs and runtime references rejected")

	store.set_component(last, "Transform", {"transform": Transform3D(Basis.IDENTITY, Vector3(4, 5, 6)),
		"samples": PackedFloat32Array([1.5, 2.5])})
	var snapshot: Dictionary = store.save_state()
	var restored = Impl.new()
	var loaded: bool = restored.load_state(snapshot)
	var expected_next: int = snapshot["next_entity_id"]
	var round_trip_equal: bool = restored.save_state() == snapshot
	snapshot["components"][0]["data"]["changed"] = true
	var exported: Dictionary = restored.save_state()
	t.check("S-70 state round trip", loaded and round_trip_equal
		and restored.get_entities() == [middle, last] and restored.has_component(last, "Script")
		and restored.get_component(last, "Transform")["transform"].origin == Vector3(4, 5, 6)
		and not exported["components"][0]["data"].has("changed")
		and restored.create_entity() == expected_next, "live empty entities, Variant data, cursor and snapshot isolation")

	var valid: Dictionary = store.save_state()
	var bad_states: Array = []
	var bad: Dictionary = valid.duplicate(true)
	bad["entities"].append(last)
	bad_states.append(bad)
	bad = valid.duplicate(true)
	bad["components"].append(bad["components"][0].duplicate(true))
	bad_states.append(bad)
	bad = valid.duplicate(true)
	bad["components"][0]["entity"] = 999
	bad_states.append(bad)
	bad = valid.duplicate(true)
	bad["next_entity_id"] = last
	bad_states.append(bad)
	bad = valid.duplicate(true)
	bad["version"] = 99
	bad_states.append(bad)
	bad = valid.duplicate(true)
	bad["components"][0]["data"] = {"object": unsafe}
	bad_states.append(bad)
	bad = valid.duplicate(true)
	bad["entities"] = [2.0, 3]
	bad_states.append(bad)
	var atomic: bool = true
	for invalid_state in bad_states:
		if store.load_state(invalid_state) or store.save_state() != valid:
			atomic = false
	t.check("S-70 atomic load validation", atomic, "duplicates, dangling IDs, cursor, version, types and unsafe data")

	var bulk = Impl.new()
	for index in 128:
		var entity_id: int = bulk.create_entity()
		bulk.set_component(entity_id, "Value", {"value": index})
	for entity_id in range(2, 129, 2):
		bulk.destroy_entity(entity_id)
	var dense_ok: bool = bulk.component_count("Value") == 64
	for entity_id in bulk.query_all(["Value"]):
		if entity_id % 2 != 1 or bulk.get_component(entity_id, "Value")["value"] != entity_id - 1:
			dense_ok = false
	for entity_id in bulk.get_entities():
		bulk.destroy_entity(entity_id)
	t.check("S-70 repeated dense compaction", dense_ok and bulk.entity_count() == 0
		and bulk.component_count("Value") == 0 and bulk.query_all([]).is_empty(),
		"128 entities, moved data verified, final pool released")

	var next_before_clear: int = store.save_state()["next_entity_id"]
	store.clear()
	var empty_state: Dictionary = store.save_state()
	var empty_copy = Impl.new()
	t.check("S-70 clear and empty restore", store.entity_count() == 0
		and store.query_all([]).is_empty() and empty_copy.load_state(empty_state)
		and empty_copy.save_state() == empty_state and store.create_entity() == next_before_clear
		and not store.has_entity(last), "clear retains allocation cursor and releases components")
