extends RefCounted
class_name ChomuProvenance
## Local provenance sidecars and a fail-closed shipping check.

const REQUIRED_FIELDS: Array[String] = [
	"generator", "model_hash", "prompt", "seed", "input_hashes", "license",
	"asset_sha256", "timestamp",
]

var allowed_licenses: Array[String] = [
	"CC0-1.0", "CC-BY-4.0", "MIT", "Apache-2.0", "proprietary-owned",
]

## Returns a FileAccess error on failure. Missing metadata remains missing so
## ship_gate can reject incomplete records. Reserved audit fields are computed.
func record(asset_path: String, info: Dictionary) -> Error:
	var manifest: Dictionary = info.duplicate(true)
	manifest["asset_sha256"] = FileAccess.get_sha256(asset_path) if FileAccess.file_exists(asset_path) else ""
	manifest["timestamp"] = Time.get_datetime_string_from_system(true) + "Z"
	var file := FileAccess.open(asset_path + ".provenance.json", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(manifest, "\t"))
	var result: Error = file.get_error()
	file.close()
	return result

## Missing, unreadable or malformed sidecars return an empty dictionary.
func read(asset_path: String) -> Dictionary:
	var file := FileAccess.open(asset_path + ".provenance.json", FileAccess.READ)
	if file == null:
		return {}
	var contents: String = file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(contents)
	if parsed is Dictionary:
		return parsed
	return {}

func ship_gate(asset_paths: Array) -> Dictionary:
	var blocked: Array = []
	for asset in asset_paths:
		var asset_path: String = str(asset)
		var reason: String = _block_reason(asset_path)
		if not reason.is_empty():
			blocked.append({"path": asset_path, "reason": reason})
	return {"ok": blocked.is_empty(), "blocked": blocked}

func _block_reason(asset_path: String) -> String:
	if not FileAccess.file_exists(asset_path + ".provenance.json"):
		return "Missing manifest"
	var manifest: Dictionary = read(asset_path)
	if manifest.is_empty():
		return "Invalid or empty manifest"
	for field in REQUIRED_FIELDS:
		if not manifest.has(field) or manifest[field] == null:
			return "Missing field: " + field
	for field in ["generator", "model_hash", "prompt", "license", "asset_sha256", "timestamp"]:
		if not manifest[field] is String:
			return "Invalid field: " + field
	if not manifest["input_hashes"] is Array:
		return "Invalid field: input_hashes"
	if not (manifest["seed"] is int or manifest["seed"] is float):
		return "Invalid field: seed"
	var license_id: String = manifest["license"]
	if license_id.is_empty() or not allowed_licenses.has(license_id):
		return "Unknown or empty license: " + license_id
	if FileAccess.file_exists(asset_path):
		var current_hash: String = FileAccess.get_sha256(asset_path)
		if current_hash.is_empty() or current_hash != manifest["asset_sha256"]:
			return "Asset hash mismatch"
	elif not str(manifest["asset_sha256"]).is_empty():
		return "Asset hash mismatch: asset missing"
	return ""
