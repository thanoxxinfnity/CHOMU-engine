extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/asset_thumbnail_generator.gd")


func run(t: Node) -> void:
	var texture_generator = Impl.new()
	texture_generator.configure({"thumbnail_size": 16, "max_cache_bytes": 4096, "seed": 42})
	var source: PackedByteArray = PackedByteArray([255, 0, 0, 255, 0, 255, 0, 255])
	t.check("S-58 accepts valid texture request", texture_generator.request_texture_preview("tiny", 2, 1, source), "RGBA8 payload queued")
	t.check("S-58 rejects duplicate queued asset", not texture_generator.request_texture_preview("tiny", 2, 1, source), "one job per asset id")
	var texture_done: bool = await _wait_for(texture_generator, t, "tiny")
	var preview: Dictionary = texture_generator.get_thumbnail("tiny")
	var out_pixels: PackedByteArray = preview.get("rgba", PackedByteArray())
	var top_left: int = (4 * 16) * 4
	t.check("S-58 texture resize preserves centered pixels", texture_done and preview.get("width", 0) == 16 and out_pixels.size() == 1024 and out_pixels[top_left] == 255 and out_pixels[top_left + 8 * 4] == 0 and out_pixels[top_left + 8 * 4 + 1] == 255 and out_pixels[(3 * 16) * 4 + 3] == 0, "aspect fit and transparent padding")
	t.check("S-58 rejects malformed RGBA byte count", not texture_generator.request_texture_preview("bad", 2, 1, PackedByteArray([1, 2, 3])), "invalid data never enters worker")

	var observed: Array[String] = []
	texture_generator.thumbnail_ready.connect(func(asset_id: String, _thumbnail: Dictionary) -> void: observed.append(asset_id))
	var second_source: PackedByteArray = PackedByteArray([5, 6, 7, 255])
	t.check("S-58 accepts second texture", texture_generator.request_texture_preview("second", 1, 1, second_source), "single-pixel texture queued")
	await _wait_for(texture_generator, t, "second")
	t.check("S-58 completion signal runs on polling", observed.has("second"), "main-thread process_completed emits ready")
	texture_generator.shutdown()

	var mesh_one = Impl.new()
	var mesh_two = Impl.new()
	mesh_one.configure({"thumbnail_size": 24, "seed": 381})
	mesh_two.configure({"thumbnail_size": 24, "seed": 381})
	var triangle: PackedVector3Array = PackedVector3Array([
		Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(0, 1, 0)
	])
	var accepted_one: bool = mesh_one.request_mesh_preview("triangle", triangle)
	var accepted_two: bool = mesh_two.request_mesh_preview("triangle", triangle)
	var mesh_done_one: bool = await _wait_for(mesh_one, t, "triangle")
	var mesh_done_two: bool = await _wait_for(mesh_two, t, "triangle")
	var mesh_preview: Dictionary = mesh_one.get_thumbnail("triangle")
	var mesh_copy: Dictionary = mesh_two.get_thumbnail("triangle")
	var mesh_bytes: PackedByteArray = mesh_preview.get("rgba", PackedByteArray())
	var mesh_pixels_drawn: bool = false
	for pixel_index in range(0, mesh_bytes.size(), 4):
		if mesh_bytes[pixel_index] != 18 or mesh_bytes[pixel_index + 1] != 20 or mesh_bytes[pixel_index + 2] != 28:
			mesh_pixels_drawn = true
			break
	t.check("S-58 mesh CPU preview is seeded and deterministic", accepted_one and accepted_two and mesh_done_one and mesh_done_two and mesh_pixels_drawn and mesh_bytes == mesh_copy.get("rgba", PackedByteArray()), "same seed and triangle produce identical pixels")
	t.check("S-58 rejects incomplete triangle list", not mesh_one.request_mesh_preview("partial", PackedVector3Array([Vector3.ZERO, Vector3.ONE])), "triangle input must be grouped in threes")
	mesh_one.shutdown()
	mesh_two.shutdown()

	var cache_generator = Impl.new()
	cache_generator.configure({"thumbnail_size": 16, "max_cache_bytes": 1024})
	cache_generator.request_texture_preview("old", 1, 1, second_source)
	await _wait_for(cache_generator, t, "old")
	cache_generator.request_texture_preview("new", 1, 1, second_source)
	await _wait_for(cache_generator, t, "new")
	var saved_state: Dictionary = cache_generator.save_state()
	var restored = Impl.new()
	var load_ok: bool = restored.load_state(saved_state)
	var restored_image: Dictionary = restored.get_thumbnail("new")
	t.check("S-58 byte-bounded LRU cache evicts oldest preview", not cache_generator.has_thumbnail("old") and cache_generator.has_thumbnail("new"), "cache stays within configured 1024-byte budget")
	t.check("S-58 Dictionary state restores cached preview", load_ok and restored_image.get("rgba", PackedByteArray()) == cache_generator.get_thumbnail("new").get("rgba", PackedByteArray()), "state round-trip preserves preview bytes")
	cache_generator.shutdown()
	restored.shutdown()

	var queued_generator = Impl.new()
	queued_generator.configure({"thumbnail_size": 16})
	var queued_ok: bool = queued_generator.request_texture_preview("queued", 1, 1, second_source)
	var queued_state: Dictionary = queued_generator.save_state()
	queued_generator.shutdown()
	var resumed_generator = Impl.new()
	var resumed_ok: bool = resumed_generator.load_state(queued_state)
	var resumed_done: bool = await _wait_for(resumed_generator, t, "queued")
	t.check("S-58 Dictionary state resumes queued preview work", queued_ok and resumed_ok and resumed_done, "restored pending or completed result is made available")
	resumed_generator.shutdown()


func _wait_for(generator, t: Node, asset_id: String) -> bool:
	for frame_index in range(240):
		generator.process_completed()
		if generator.has_thumbnail(asset_id):
			return true
		await t.get_tree().process_frame
	return false
