extends RefCounted
const Impl := preload("res://addons/chomu_systems/tools/provenance.gd")

func _write(path: String, contents: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(contents)
	var result: Error = file.get_error()
	file.close()
	return result

func _blocked_with(result: Dictionary, path: String, fragment: String) -> bool:
	var blocked: Array = result.get("blocked", [])
	if result.get("ok", true) or blocked.size() != 1:
		return false
	var entry: Dictionary = blocked[0]
	return entry.get("path", "") == path and fragment in str(entry.get("reason", "")).to_lower()

func run(t: Node) -> void:
	var provenance := Impl.new()
	var prefix: String = "user://chomu_f20_%d" % Time.get_ticks_usec()
	var asset_path: String = prefix + ".txt"
	var absent_path: String = prefix + "_absent.txt"
	var info: Dictionary = {
		"generator": "local-test", "model_hash": "model-sha256",
		"prompt": "A test asset", "seed": 42,
		"input_hashes": ["input-sha256"], "license": "MIT",
	}
	var write_result: Error = _write(asset_path, "original asset")
	var record_result: Error = provenance.record(asset_path, info)
	var manifest: Dictionary = provenance.read(asset_path)
	t.check("F-20 manifest round trip", write_result == OK and record_result == OK and manifest.get("generator") == info["generator"] and manifest.get("model_hash") == info["model_hash"] and manifest.get("prompt") == info["prompt"] and manifest.get("seed") == 42 and manifest.get("input_hashes") == info["input_hashes"] and manifest.get("license") == "MIT", "All supplied metadata survives JSON serialization")
	t.check("F-20 audit fields", manifest.get("asset_sha256") == FileAccess.get_sha256(asset_path) and str(manifest.get("asset_sha256", "")).length() == 64 and not str(manifest.get("timestamp", "")).is_empty() and not info.has("timestamp"), "Asset SHA-256 and timestamp are added without mutating info")
	var valid: Dictionary = provenance.ship_gate([asset_path])
	t.check("F-20 valid asset passes", valid.get("ok", false) and valid.get("blocked") == [], "Complete MIT provenance passes")
	info["license"] = "unknown-license"
	provenance.record(asset_path, info)
	t.check("F-20 unknown license blocked", _blocked_with(provenance.ship_gate([asset_path]), asset_path, "license"), "Unrecognized license fails closed")
	info["license"] = ""
	provenance.record(asset_path, info)
	t.check("F-20 empty license blocked", _blocked_with(provenance.ship_gate([asset_path]), asset_path, "license"), "Empty license fails closed")
	t.check("F-20 missing manifest blocked", provenance.read(absent_path).is_empty() and _blocked_with(provenance.ship_gate([absent_path]), absent_path, "missing manifest"), "No sidecar is rejected")
	info["license"] = "MIT"
	provenance.record(asset_path, info)
	manifest = provenance.read(asset_path)
	var all_missing_blocked: bool = true
	for field in Impl.REQUIRED_FIELDS:
		var incomplete: Dictionary = manifest.duplicate(true)
		incomplete.erase(field)
		_write(asset_path + ".provenance.json", JSON.stringify(incomplete))
		all_missing_blocked = all_missing_blocked and _blocked_with(provenance.ship_gate([asset_path]), asset_path, "missing field")
	t.check("F-20 missing fields blocked", all_missing_blocked, "Each required metadata and audit field is checked")
	provenance.record(asset_path, info)
	_write(asset_path, "modified asset")
	t.check("F-20 changed asset blocked", _blocked_with(provenance.ship_gate([asset_path]), asset_path, "hash mismatch"), "Changing bytes after recording invalidates the hash")
	_write(asset_path + ".provenance.json", "[]")
	t.check("F-20 invalid manifest blocked", provenance.read(asset_path).is_empty() and _blocked_with(provenance.ship_gate([asset_path]), asset_path, "invalid"), "Non-object JSON cannot bypass the gate")
	info["license"] = "custom-owned"
	provenance.record(asset_path, info)
	provenance.allowed_licenses.append("custom-owned")
	var custom: Dictionary = provenance.ship_gate([asset_path])
	var batch: Dictionary = provenance.ship_gate([asset_path, absent_path])
	t.check("F-20 configurable policy and batch", custom.get("ok", false) and _blocked_with(batch, absent_path, "missing manifest"), "Custom allowlist passes only the approved asset in a mixed batch")
	for path in [asset_path, asset_path + ".provenance.json", absent_path, absent_path + ".provenance.json"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
