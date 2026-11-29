extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/checkpoint_save_state.gd")

func run(t: Node) -> void:
	var source := Impl.new()
	var replica := Impl.new()
	var player: Dictionary = {"position": Vector3(1, 2, 3), "health": 100, "inventory": ["key"]}
	source.set_component("player", player)
	source.set_component("ai", {"target": "player", "seed": 42})
	source.set_component("audio", {"music": "explore", "offset": 3.5})
	player["health"] = 0
	var fetched: Dictionary = source.get_component("player")
	fetched["inventory"].append("fake")
	t.check("S-03 isolated component data", source.get_component("player")["health"] == 100 and source.get_component("player")["inventory"].size() == 1)
	var full: Dictionary = source.capture(true)
	var binary: PackedByteArray = source.encode_snapshot(full)
	var decoded: Dictionary = replica.decode_snapshot(binary)
	var archive: PackedByteArray = binary.slice(48).decompress(binary.decode_u32(8), FileAccess.COMPRESSION_ZSTD)
	var cereal_layout: bool = archive.decode_u32(0) == 1 and archive.decode_s64(4) == 1 and archive.decode_s64(12) == -1 and archive[20] == 1 and archive.decode_u64(21) == 3
	t.check("S-03 binary Zstandard full checkpoint", not binary.is_empty() and cereal_layout and decoded == full and replica.apply_snapshot(decoded) and replica.get_component("player")["position"] == Vector3(1, 2, 3))
	source.set_component("player", {"health": 75})
	source.remove_component("audio")
	source.set_component("temporary", 1)
	source.remove_component("temporary")
	source.set_component("ai", {"seed": 42, "target": "player"})
	var delta: Dictionary = source.capture()
	var delta_bytes: PackedByteArray = source.encode_snapshot(delta)
	t.check("S-03 delta changes and tombstones", delta["components"].keys() == ["player"] and delta["removed"] == ["audio"] and replica.apply_snapshot(replica.decode_snapshot(delta_bytes)) and replica.get_component("audio") == null and replica.get_component("player")["health"] == 75)
	var before: Dictionary = replica.save_state()
	var skipped: Dictionary = delta.duplicate(true)
	skipped["base_revision"] = 99
	skipped["revision"] = 100
	t.check("S-03 rejects replay and missing baseline atomically", not replica.apply_snapshot(delta) and not replica.apply_snapshot(skipped) and replica.save_state() == before)
	var restored := Impl.new()
	t.check("S-03 Dictionary restore and continued deltas", restored.load_state(source.save_state()) and restored.save_state() == source.save_state() and restored.apply_snapshot(source.capture()))
	var old := Impl.new()
	old.set_component("player", {"hp": 12})
	var old_binary: PackedByteArray = old.encode_snapshot(old.capture(true))
	var upgraded := Impl.new(3)
	upgraded.register_migration(1, func(data: Dictionary) -> Dictionary:
		data["player"]["health"] = data["player"]["hp"]
		data["player"].erase("hp")
		return data)
	upgraded.register_migration(2, func(data: Dictionary) -> Dictionary:
		data["audio"] = {"volume": 0.5}
		return data)
	t.check("S-03 sequential schema migrations", upgraded.load_state(upgraded.decode_snapshot(old_binary)) and upgraded.get_component("player") == {"health": 12} and upgraded.get_component("audio")["volume"] == 0.5 and upgraded.save_state()["schema_version"] == 3)
	var no_migration := Impl.new(3)
	var failed_migration := Impl.new(2)
	failed_migration.register_migration(1, func(_data: Dictionary): return null)
	t.check("S-03 migration failure and future schema are atomic", not no_migration.load_state(old.save_state()) and not failed_migration.load_state(old.save_state()) and not old.load_state(upgraded.save_state()) and no_migration.get_component("player") == null)
	var reordered: Dictionary = full.duplicate(true)
	reordered["components"]["ai"] = {"seed": 42, "target": "player"}
	t.check("S-03 deterministic binary for equivalent dictionaries", source.encode_snapshot(reordered) == binary)
	var corrupt: PackedByteArray = binary.duplicate()
	corrupt[16] = corrupt[16] ^ 1
	var corrupt_payload: PackedByteArray = binary.duplicate()
	corrupt_payload[corrupt_payload.size() - 1] ^= 1
	var wrong_format: PackedByteArray = binary.duplicate()
	wrong_format.encode_u32(4, 2)
	var oversized: PackedByteArray = binary.duplicate()
	oversized.encode_u32(8, source.max_bytes + 1)
	var bounded := Impl.new()
	bounded.max_bytes = 16
	t.check("S-03 rejects corruption truncation format and RAM limits", source.decode_snapshot(corrupt).is_empty() and source.decode_snapshot(corrupt_payload).is_empty() and source.decode_snapshot(binary.slice(0, binary.size() - 1)).is_empty() and source.decode_snapshot(wrong_format).is_empty() and source.decode_snapshot(oversized).is_empty() and bounded.encode_snapshot(full).is_empty())
	var invalid: Dictionary = full.duplicate(true)
	invalid["components"] = {"bad": source}
	var local := Impl.new()
	local.load_state(full)
	local.set_component("local", true)
	t.check("S-03 rejects objects and protects unsaved local edits", not source.set_component("bad", source) and source.encode_snapshot(invalid).is_empty() and not local.apply_snapshot(delta))
