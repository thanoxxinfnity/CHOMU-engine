extends Node
class_name ChomuGeneratorBus
## Executes external generator plugins and stores their output by content hash.

signal job_finished(job_id: String, cas_path: String)
signal job_failed(job_id: String, reason: String)

@export var cas_dir: String = "user://chomu_cas"

var _generators: Dictionary = {}
var _jobs: Dictionary = {}
var _next_job: int = 0

func register_generator(kind: String, gen: Object) -> void:
	_generators[kind] = gen

func generate(kind: String, prompt: String, conditioning: Dictionary = {}, params: Dictionary = {}) -> String:
	_next_job += 1
	var job_id: String = "job_%d" % _next_job
	_jobs[job_id] = {"state": "queued", "cas_path": "", "error": ""}
	_run_job.call_deferred(job_id, kind, prompt, conditioning.duplicate(true), params.duplicate(true))
	return job_id

func job_status(job_id: String) -> Dictionary:
	return _jobs.get(job_id, {}).duplicate(true)

func cas_put(bytes: PackedByteArray, ext: String) -> String:
	var suffix: String = ext.trim_prefix(".").to_lower()
	if suffix.is_empty():
		suffix = "bin"
	for index in suffix.length():
		var code: int = suffix.unicode_at(index)
		if not ((code >= 97 and code <= 122) or (code >= 48 and code <= 57) or code == 95 or code == 45):
			return ""
	var context := HashingContext.new()
	if context.start(HashingContext.HASH_SHA256) != OK or context.update(bytes) != OK:
		return ""
	var digest: String = context.finish().hex_encode()
	if DirAccess.make_dir_recursive_absolute(cas_dir) != OK:
		return ""
	var cas_path: String = cas_dir.path_join(digest + "." + suffix)
	if FileAccess.file_exists(cas_path):
		return cas_path
	var file := FileAccess.open(cas_path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_buffer(bytes)
	file.flush()
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(cas_path)
		return ""
	return cas_path

func cas_has(digest: String) -> bool:
	if digest.length() != 64 or not digest.is_valid_hex_number():
		return false
	var directory := DirAccess.open(cas_dir)
	if directory == null:
		return false
	for entry in directory.get_files():
		if entry.begins_with(digest.to_lower() + "."):
			return true
	return false

func _run_job(job_id: String, kind: String, prompt: String, conditioning: Dictionary, params: Dictionary) -> void:
	_jobs[job_id]["state"] = "running"
	var gen: Object = _generators.get(kind)
	if not is_instance_valid(gen) or not gen.has_method("generate"):
		_fail(job_id, "Unknown or invalid generator kind: " + kind)
		return
	var result: Variant = await gen.call("generate", prompt, conditioning, params)
	if not result is Dictionary:
		_fail(job_id, "Generator returned an invalid result")
		return
	if not result.get("ok", false):
		_fail(job_id, str(result.get("error", result.get("reason", "Generator failed"))))
		return
	if not result.get("bytes") is PackedByteArray or not result.get("ext") is String:
		_fail(job_id, "Generator result requires bytes and ext")
		return
	var cas_path: String = cas_put(result["bytes"], result["ext"])
	if cas_path.is_empty():
		_fail(job_id, "Could not store generator result in CAS")
		return
	_jobs[job_id] = {"state": "done", "cas_path": cas_path, "error": ""}
	job_finished.emit(job_id, cas_path)

func _fail(job_id: String, reason: String) -> void:
	_jobs[job_id] = {"state": "failed", "cas_path": "", "error": reason}
	job_failed.emit(job_id, reason)
