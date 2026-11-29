extends RefCounted

const Impl := preload("res://addons/chomu_systems/tools/generator_bus.gd")

class FakeGenerator:

	signal resume
	var received: Array = []

	func generate(prompt: String, conditioning: Dictionary, params: Dictionary) -> Dictionary:
		received = [prompt, conditioning, params]
		await resume
		return {"ok": true, "bytes": "generated asset".to_utf8_buffer(), "ext": "txt", "meta": {}}

class FailingGenerator:

	func generate(_prompt: String, _conditioning: Dictionary, _params: Dictionary) -> Dictionary:
		return {"ok": false, "error": "fake failure"}

func run(t: Node) -> void:
	var bus := Impl.new()
	bus.cas_dir = "user://chomu_f19_%d" % Time.get_ticks_usec()
	t.add_child(bus)
	var finished: Dictionary = {}
	var failed: Dictionary = {}
	bus.job_finished.connect(func(job_id: String, cas_path: String): finished[job_id] = cas_path)
	bus.job_failed.connect(func(job_id: String, reason: String): failed[job_id] = reason)
	var fake := FakeGenerator.new()
	bus.register_generator("fake", fake)
	bus.register_generator("failing", FailingGenerator.new())
	var job_id: String = bus.generate("fake", "draw", {"seed": 3}, {"quality": 2})
	t.check("F-19 immediate queued job", job_id == "job_1" and bus.job_status(job_id).get("state") == "queued" and finished.is_empty(), "Execution is deferred")
	await t.physics_frames(2)
	t.check("F-19 coroutine running", bus.job_status(job_id).get("state") == "running" and finished.is_empty() and fake.received == ["draw", {"seed": 3}, {"quality": 2}], "Plugin receives inputs and may suspend")
	fake.resume.emit()
	await t.physics_frames(2)
	var status: Dictionary = bus.job_status(job_id)
	var cas_path: String = status.get("cas_path", "")
	t.check("F-19 job finished", status.get("state") == "done" and finished.get(job_id, "missing") == cas_path and status.get("error") == "", "Completion signal matches status")
	var bytes: PackedByteArray = "generated asset".to_utf8_buffer()
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	var digest: String = context.finish().hex_encode()
	t.check("F-19 CAS content and hash", FileAccess.file_exists(cas_path) and cas_path.get_file() == digest + ".txt" and FileAccess.get_file_as_bytes(cas_path) == bytes, "Asset is stored under its SHA-256")
	t.check("F-19 CAS deduplication", bus.cas_put(bytes, "txt") == cas_path and DirAccess.get_files_at(bus.cas_dir).size() == 1, "Identical bytes reuse the file")
	t.check("F-19 CAS lookup", bus.cas_has(digest) and not bus.cas_has("0".repeat(64)), "Lookup distinguishes existing and missing hashes")
	status["state"] = "corrupted"
	t.check("F-19 status isolation", bus.job_status(job_id).get("state") == "done" and bus.job_status("absent").is_empty(), "Status snapshots cannot mutate jobs")
	var unknown_id: String = bus.generate("missing", "")
	var failure_id: String = bus.generate("failing", "")
	t.check("F-19 unique deferred jobs", unknown_id == "job_2" and failure_id == "job_3" and failed.is_empty(), "Failures are also deferred")
	await t.physics_frames(2)
	var unknown: Dictionary = bus.job_status(unknown_id)
	t.check("F-19 unknown kind fails", unknown.get("state") == "failed" and str(unknown.get("error", "")).contains("missing") and failed.get(unknown_id) == unknown.get("error") and unknown.get("cas_path") == "", "Unknown kind emits a useful reason")
	var failure: Dictionary = bus.job_status(failure_id)
	t.check("F-19 generator failure", failure.get("state") == "failed" and failure.get("error") == "fake failure" and failed.get(failure_id) == "fake failure" and failure.get("cas_path") == "", "Synchronous plugin failure is propagated")
	for entry in DirAccess.get_files_at(bus.cas_dir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bus.cas_dir.path_join(entry)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bus.cas_dir))
	bus.free()
