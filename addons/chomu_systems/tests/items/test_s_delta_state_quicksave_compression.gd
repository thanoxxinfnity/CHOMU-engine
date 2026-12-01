extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/delta_state_quicksave_compression.gd")

func run(t: Node) -> void:
	var codec := Impl.new()
	var baseline: Dictionary = {"player": {"hp": 100, "position": Vector3(1, 2, 3), "old": true, "inventory": ["key"]}, "obsolete": {"enabled": true}}
	var installed: bool = codec.set_baseline(baseline)
	baseline["player"]["hp"] = 999
	var unchanged: Dictionary = codec.create_delta(codec.save_state()["baseline"])
	t.check("S-79 detached baseline and empty delta", installed and unchanged["set"].is_empty() and unchanged["erase"].is_empty() and unchanged["drop"].is_empty(), "Input mutation cannot alter baseline")
	var current: Dictionary = {"player": {"hp": 75, "position": Vector3(1, 2, 3), "inventory": ["key", "potion"], "nullable": null}, "new_empty": {}}
	var patch: Dictionary = codec.create_delta(current)
	t.check("S-79 sparse fields and explicit tombstones", patch["set"]["player"].size() == 3 and not patch["set"]["player"].has("position") and patch["erase"]["player"] == ["old"] and patch["drop"] == ["obsolete"] and patch["set"].has("new_empty"), "Nested field replacement, null, empty component and removals")
	var applied: Dictionary = codec.apply_delta(patch)
	var repeated: Dictionary = codec.apply_delta(patch)
	t.check("S-79 exact reconstruction without advancing baseline", applied["ok"] and applied["state"] == current and repeated["state"] == current and codec.save_state()["baseline"]["player"]["hp"] == 100, "Applying a delta is repeatable")
	var packet: PackedByteArray = codec.encode_delta(patch)
	var decoded: Dictionary = codec.decode_delta(packet)
	var reordered: Dictionary = {"new_empty": {}, "player": {"nullable": null, "inventory": ["key", "potion"], "position": Vector3(1, 2, 3), "hp": 75}}
	var reordered_patch: Dictionary = codec.create_delta(reordered)
	t.check("S-79 deterministic compressed packet round trip", not packet.is_empty() and codec.apply_delta(decoded)["state"] == current and packet == codec.encode_delta(reordered_patch), "Key insertion order has no effect")
	var clone := Impl.new()
	var saved: Dictionary = codec.save_state()
	var loaded: bool = clone.load_state(saved)
	saved["baseline"]["player"]["hp"] = -1
	var restored: Dictionary = clone.apply_delta(decoded)
	var packed_codec := Impl.new()
	var source_bytes := PackedByteArray([1, 2, 3])
	packed_codec.set_baseline({"c": {"bytes": source_bytes}})
	source_bytes[0] = 9
	var packed_saved: Dictionary = packed_codec.save_state()
	packed_saved["baseline"]["c"]["bytes"][1] = 9
	var packed_applied: Dictionary = packed_codec.apply_delta(packed_codec.create_delta({"c": {"bytes": PackedByteArray([1, 2, 3])}}))
	packed_applied["state"]["c"]["bytes"][2] = 9
	var packed_detached: bool = packed_codec.save_state()["baseline"]["c"]["bytes"] == PackedByteArray([1, 2, 3])
	t.check("S-79 persisted baseline is detached and portable", loaded and restored["ok"] and restored["state"] == current and packed_detached, "Dictionary and packed-array ownership survives input, output and save mutation")
	var wrong := Impl.new()
	wrong.set_baseline({"player": {"hp": 1}})
	var incompatible: Dictionary = wrong.apply_delta(patch)
	var tampered: Dictionary = patch.duplicate(true)
	tampered["set"]["player"]["hp"] = 3
	var rejected: Dictionary = codec.apply_delta(tampered)
	var overlap: Dictionary = patch.duplicate(true)
	overlap["erase"]["player"].append("hp")
	var overlapping: Dictionary = codec.apply_delta(overlap)
	t.check("S-79 rejects wrong baseline target and overlaps", not incompatible["ok"] and not rejected["ok"] and not overlapping["ok"] and codec.apply_delta(patch)["ok"], "Rejections leave baseline intact")
	var corrupt: PackedByteArray = packet.duplicate()
	corrupt[corrupt.size() - 1] ^= 1
	var bad_checksum: bool = codec.decode_delta(corrupt).is_empty()
	var oversized: PackedByteArray = packet.duplicate()
	oversized.encode_u32(4, Impl.MAX_BYTES + 1)
	var bad_length: bool = codec.decode_delta(oversized).is_empty()
	t.check("S-79 bounded packet validation", bad_checksum and bad_length and codec.decode_delta(PackedByteArray([1, 2])).is_empty(), "Reject corruption and invalid lengths before decompression")
	var bad_object: bool = not codec.set_baseline({"bad": {"object": RefCounted.new()}})
	var bad_keys: bool = not codec.set_baseline({"bad": {1: "value"}})
	var bad_restore: bool = not codec.load_state({"version": 99, "baseline": {}})
	t.check("S-79 unsupported values fail transactionally", bad_object and bad_keys and bad_restore and codec.apply_delta(patch)["ok"], "No Objects or non-string keys in serialized state")
	var numeric := Impl.new()
	numeric.set_baseline({"c": {"number": 1}})
	var float_patch: Dictionary = numeric.create_delta({"c": {"number": 1.0}})
	var numeric_result: Dictionary = numeric.apply_delta(float_patch)
	t.check("S-79 preserves numeric Variant types", float_patch["set"]["c"].has("number") and typeof(numeric_result["state"]["c"]["number"]) == TYPE_FLOAT, "Integer-to-float changes are not lost")
	var bulk: Dictionary = {}
	for index in 600:
		bulk["component_%04d" % index] = {"health": 100, "position": Vector3(index, 0, 0), "label": "unchanged game component"}
	var compact := Impl.new()
	compact.set_baseline(bulk)
	bulk["component_0001"]["health"] = 99
	var sparse: Dictionary = compact.create_delta(bulk)
	var small_packet: PackedByteArray = compact.encode_delta(sparse)
	t.check("S-79 sparse saves stay small at scale", sparse["set"].size() == 1 and small_packet.size() * 20 < var_to_bytes(bulk).size() and compact.apply_delta(compact.decode_delta(small_packet))["state"] == bulk, "%d-byte packet for %d-byte state" % [small_packet.size(), var_to_bytes(bulk).size()])
