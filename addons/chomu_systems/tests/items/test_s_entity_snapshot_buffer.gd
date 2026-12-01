extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/entity_snapshot_buffer.gd")

func run(t: Node) -> void:
	var buffer = Impl.new()
	var schema: PackedStringArray = PackedStringArray(["x", "y", "z", "health", "speed"])
	var configured: bool = buffer.configure(schema, 3, 3, 2) == OK
	schema[0] = "changed"
	var input_values: PackedFloat32Array = PackedFloat32Array([0, 2, 4, 100, 6])
	configured = buffer.capture(0, {9: input_values, -2: PackedFloat32Array([1, 1, 1, 1, 1])}) and configured
	input_values[0] = 999
	var first: Dictionary = buffer.get_snapshot(0)
	var first_entities: Dictionary = first["entities"]
	var copied: bool = first_entities[9][0] == 0 and first_entities.keys() == [-2, 9]
	first_entities[9][0] = 123
	first_entities.erase(-2)
	t.check("S-89 fixed layout and independent ownership", configured and copied and buffer.get_config()["channels"][0] == "x" and buffer.get_snapshot(0)["entities"][9][0] == 0 and buffer.get_snapshot(0)["entities"].has(-2), "Sorted integer IDs; schema, inputs and queries cannot mutate retained frames")

	var invalid_ok: bool = not buffer.capture(1, {}) and not buffer.capture(0, {}) and not buffer.capture(4, {})
	invalid_ok = not buffer.capture(2, {"9": input_values}) and invalid_ok
	invalid_ok = not buffer.capture(2, {9: PackedFloat32Array([1])}) and invalid_ok
	invalid_ok = not buffer.capture(2, {9: PackedFloat32Array([NAN, 0, 0, 0, 0])}) and invalid_ok
	invalid_ok = not buffer.capture(2, {9: PackedFloat32Array([INF, 0, 0, 0, 0])}) and invalid_ok
	invalid_ok = not buffer.capture(2, {1: input_values, 2: input_values, 3: input_values, 4: input_values}) and invalid_ok
	invalid_ok = buffer.configure(PackedStringArray(["x", "x"])) == ERR_INVALID_PARAMETER and invalid_ok
	invalid_ok = buffer.configure(PackedStringArray(["x"]), 65536, 4096) == ERR_OUT_OF_MEMORY and invalid_ok
	t.check("S-89 invalid captures and configuration are atomic", invalid_ok and buffer.get_ticks() == PackedInt64Array([0]), "Reject gaps, duplicates, off-grid ticks, invalid IDs, nonfinite values, overflow and oversized storage")

	buffer.capture(2, {9: PackedFloat32Array([10, 12, 14, 80, 16]), 5: PackedFloat32Array([5, 5, 5, 5, 5])})
	var middle: Dictionary = buffer.sample(1)
	var midpoint: PackedFloat32Array = middle["entities"][9]
	var interpolation_ok: bool = midpoint == PackedFloat32Array([5, 7, 9, 90, 11])
	interpolation_ok = middle["entities"].has(-2) and not middle["entities"].has(5) and interpolation_ok
	interpolation_ok = buffer.sample(2)["entities"].has(5) and not buffer.sample(2)["entities"].has(-2) and interpolation_ok
	interpolation_ok = buffer.sample(-100)["tick"] == 0 and buffer.sample(100)["tick"] == 2 and buffer.sample(NAN).is_empty() and buffer.sample(INF).is_empty() and interpolation_ok
	t.check("S-89 replay interpolation and entity lifecycle", interpolation_ok and middle["tick"] == 1.0, "Four-wide native vector interpolation plus scalar tail; membership changes at the newer tick; clamped endpoints")

	buffer.capture(4, {})
	buffer.capture(6, {9: PackedFloat32Array([30, 0, 0, 0, 0])})
	buffer.capture(8, {9: PackedFloat32Array([40, 0, 0, 0, 0])})
	var wrap_ok: bool = buffer.get_ticks() == PackedInt64Array([4, 6, 8]) and buffer.get_snapshot_count() == 3
	wrap_ok = buffer.get_snapshot(0).is_empty() and buffer.get_snapshot(5).is_empty() and buffer.get_snapshot(4)["entities"].is_empty() and wrap_ok
	wrap_ok = buffer.sample(7)["entities"][9][0] == 35 and buffer.sample(5)["entities"].is_empty() and wrap_ok
	t.check("S-89 circular eviction and empty worlds", wrap_ok and buffer.get_config()["storage_bytes"] == 288, "Bounded storage, chronological queries after wrap, no stale entities leaking out of slots")

	var missing_rewind: bool = buffer.rewind_to(7).is_empty() and buffer.get_snapshot_count() == 3
	var restored: Dictionary = buffer.rewind_to(6)
	var branch_ok: bool = restored["entities"][9][0] == 30 and buffer.get_ticks() == PackedInt64Array([4, 6])
	branch_ok = buffer.get_snapshot(8).is_empty() and buffer.capture(8, {9: PackedFloat32Array([90, 0, 0, 0, 0])}) and branch_ok
	t.check("S-89 rewind branches recording timeline", missing_rewind and branch_ok and buffer.get_snapshot(8)["entities"][9][0] == 90, "Exact rewind discards future frames and permits replacement on the same tick grid")

	var saved: Dictionary = buffer.save_state()
	var loaded = Impl.new()
	var persistence_ok: bool = loaded.load_state(bytes_to_var(var_to_bytes(saved))) == OK
	persistence_ok = loaded.save_state() == saved and loaded.sample(7) == buffer.sample(7) and persistence_ok
	var saved_frames: Array = saved["frames"]
	saved_frames[1]["values"][0] = -500
	persistence_ok = buffer.get_snapshot(6)["entities"][9][0] == 30 and loaded.get_snapshot(6)["entities"][9][0] == 30 and persistence_ok
	persistence_ok = loaded.capture(10, {}) and loaded.get_ticks() == PackedInt64Array([6, 8, 10]) and persistence_ok
	t.check("S-89 packed Dictionary persistence and continuation", persistence_ok, "Binary Variant round-trip preserves schema, interpolation, chronological frames and recording cadence")

	var before: Dictionary = loaded.save_state()
	var corrupt: Dictionary = before.duplicate(true)
	corrupt["frames"][0]["values"] = PackedFloat32Array([0])
	var rejected: bool = loaded.load_state(corrupt) == ERR_INVALID_DATA and loaded.save_state() == before
	corrupt = before.duplicate(true)
	corrupt["frames"][1]["tick"] = 12
	rejected = loaded.load_state(corrupt) == ERR_INVALID_DATA and loaded.save_state() == before and rejected
	corrupt = before.duplicate(true)
	corrupt["version"] = 999
	rejected = loaded.load_state(corrupt) == ERR_INVALID_DATA and loaded.save_state() == before and rejected
	corrupt = before.duplicate(true)
	corrupt["frames"][0]["ids"] = PackedInt64Array([9, 9])
	corrupt["frames"][0]["values"] = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	rejected = loaded.load_state(corrupt) == ERR_INVALID_DATA and loaded.save_state() == before and rejected
	t.check("S-89 malformed persistence never partially replaces history", rejected, "Validate version, frame widths, cadence and unique sorted IDs before committing")

	var single = Impl.new()
	single.configure(PackedStringArray(["value"]), 1, 1, 1)
	var edge_ok: bool = single.sample(0).is_empty() and single.get_snapshot(0).is_empty()
	single.capture(9223372036854775806, {1: PackedFloat32Array([1])})
	edge_ok = single.capture(9223372036854775807, {1: PackedFloat32Array([2])}) and edge_ok
	edge_ok = single.get_snapshot(9223372036854775806).is_empty() and single.get_snapshot(9223372036854775807)["entities"][1][0] == 2 and edge_ok
	single.clear()
	edge_ok = single.get_snapshot_count() == 0 and single.capture(0, {}) and single.get_snapshot(0)["entities"].is_empty() and edge_ok
	t.check("S-89 one slot, exact int64 ticks and reset", edge_ok, "Capacity-one overwrites and clear reuse storage; integer queries preserve large ticks")

	var a = Impl.new()
	var b = Impl.new()
	a.configure(PackedStringArray(["value"]), 7, 8, 3)
	b.configure(PackedStringArray(["value"]), 7, 8, 3)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 89
	var deterministic: bool = true
	for index in 100:
		var ascending: Dictionary = {}
		var descending: Dictionary = {}
		for entity_id in 8:
			ascending[entity_id] = PackedFloat32Array([rng.randf_range(-100, 100)])
		for entity_id in range(7, -1, -1):
			descending[entity_id] = ascending[entity_id]
		deterministic = a.capture(index * 3, ascending) and b.capture(index * 3, descending) and deterministic
		deterministic = a.save_state() == b.save_state() and deterministic
	t.check("S-89 deterministic packed history under repeated wrapping", deterministic and a.get_ticks() == PackedInt64Array([279, 282, 285, 288, 291, 294, 297]), "100 seeded worlds yield identical state regardless of Dictionary insertion order")
