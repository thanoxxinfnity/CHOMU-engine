extends RefCounted
class_name ChomuAssetThumbnailGenerator

## Raised by process_completed() on the calling thread with a thumbnail Dictionary.
signal thumbnail_ready(asset_id: String, thumbnail: Dictionary)
## Raised by process_completed() when a queued request cannot be rendered.
signal job_failed(asset_id: String, reason: String)

const STATE_VERSION: int = 1
const MAX_SOURCE_PIXELS: int = 4194304
const MAX_MESH_VERTICES: int = 60000
const MAX_THUMBNAIL_SIZE: int = 256

## Side length of the square output canvas. Defaults to a small mobile-friendly preview.
var thumbnail_size: int = 96
## Maximum number of queued jobs, excluding the job currently being rendered.
var max_pending: int = 8
## Maximum RAM retained by the thumbnail cache.
var max_cache_bytes: int = 1048576
## Seed used to produce stable model-preview colors.
var seed: int = 1

var _mutex: Mutex = Mutex.new()
var _thread: Thread = Thread.new()
var _started: bool = false
var _stop_requested: bool = false
var _active_task: Dictionary = {}
var _pending: Array[Dictionary] = []
var _completed: Array[Dictionary] = []
var _known: Dictionary = {}
var _cache: Dictionary = {}
var _cache_order: Array[String] = []
var _cache_bytes: int = 0


## Applies low-RAM limits. Accepted options: thumbnail_size, max_pending,
## max_cache_bytes and seed. Returns false when any supplied limit is invalid.
func configure(options: Dictionary) -> bool:
	var new_size: int = int(options.get("thumbnail_size", thumbnail_size))
	var new_pending: int = int(options.get("max_pending", max_pending))
	var new_cache: int = int(options.get("max_cache_bytes", max_cache_bytes))
	var new_seed: int = int(options.get("seed", seed))
	if new_size < 8 or new_size > MAX_THUMBNAIL_SIZE:
		return false
	if new_pending < 1 or new_pending > 64:
		return false
	if new_cache < 1 or new_cache > 67108864:
		return false
	_mutex.lock()
	thumbnail_size = new_size
	max_pending = new_pending
	max_cache_bytes = new_cache
	seed = new_seed
	_trim_cache_locked()
	_mutex.unlock()
	return true


## Queues a packed RGBA8 texture for deterministic nearest-neighbor resizing.
## The byte array must contain width * height * 4 bytes. Returns false if invalid,
## already queued/cached, or the pending-job limit has been reached.
func request_texture_preview(asset_id: String, width: int, height: int, rgba: PackedByteArray) -> bool:
	if asset_id.is_empty() or width < 1 or height < 1:
		return false
	if width > MAX_SOURCE_PIXELS / height or width * height > MAX_SOURCE_PIXELS:
		return false
	if rgba.size() != width * height * 4:
		return false
	var task: Dictionary = {"id": asset_id, "kind": "texture", "width": width, "height": height, "rgba": rgba.duplicate()}
	return _enqueue(task)


## Queues triangle-list vertex positions for a lightweight CPU orthographic preview.
## Vertices are consumed in groups of three; no renderer or GPU resource is used.
func request_mesh_preview(asset_id: String, vertices: PackedVector3Array) -> bool:
	if asset_id.is_empty() or vertices.size() < 3 or vertices.size() > MAX_MESH_VERTICES or vertices.size() % 3 != 0:
		return false
	var task: Dictionary = {"id": asset_id, "kind": "mesh", "vertices": vertices.duplicate()}
	return _enqueue(task)


## Starts the worker if needed and accepts a task while queue capacity remains.
func _enqueue(task: Dictionary) -> bool:
	var asset_id: String = str(task["id"])
	_mutex.lock()
	if _known.has(asset_id) or _cache.has(asset_id) or _pending.size() >= max_pending:
		_mutex.unlock()
		return false
	_mutex.unlock()
	if not _ensure_worker():
		return false
	_mutex.lock()
	if _known.has(asset_id) or _cache.has(asset_id) or _pending.size() >= max_pending:
		_mutex.unlock()
		return false
	_known[asset_id] = true
	_pending.append(task)
	_mutex.unlock()
	return true


func _ensure_worker() -> bool:
	if _started:
		return true
	_mutex.lock()
	_stop_requested = false
	_mutex.unlock()
	var err: Error = _thread.start(Callable(self, "_worker_loop"), Thread.PRIORITY_LOW)
	if err != OK:
		return false
	_started = true
	return true


func _worker_loop() -> void:
	while true:
		var task: Dictionary = {}
		var side: int = thumbnail_size
		var local_seed: int = seed
		_mutex.lock()
		if _stop_requested:
			_mutex.unlock()
			break
		if not _pending.is_empty() and _completed.size() < max_pending:
			task = _pending.pop_front()
			_active_task = task
			side = thumbnail_size
			local_seed = seed
		_mutex.unlock()
		if task.is_empty():
			OS.delay_msec(2)
			continue
		var result: Dictionary = _render_task(task, side, local_seed)
		_mutex.lock()
		_completed.append(result)
		_active_task = {}
		_mutex.unlock()


func _render_task(task: Dictionary, side: int, local_seed: int) -> Dictionary:
	if str(task.get("kind", "")) == "texture":
		return _render_texture(task, side)
	if str(task.get("kind", "")) == "mesh":
		return _render_mesh(task, side, local_seed)
	return {"id": str(task.get("id", "")), "error": "Unsupported preview kind."}


func _render_texture(task: Dictionary, side: int) -> Dictionary:
	var src_width: int = int(task["width"])
	var src_height: int = int(task["height"])
	var source: PackedByteArray = task["rgba"]
	var scale: float = minf(float(side) / float(src_width), float(side) / float(src_height))
	var out_width: int = maxi(1, int(round(float(src_width) * scale)))
	var out_height: int = maxi(1, int(round(float(src_height) * scale)))
	var offset_x: int = int((side - out_width) / 2)
	var offset_y: int = int((side - out_height) / 2)
	var pixels: PackedByteArray = PackedByteArray()
	pixels.resize(side * side * 4)
	pixels.fill(0)
	for y in range(out_height):
		var source_y: int = mini(src_height - 1, int(float(y) * float(src_height) / float(out_height)))
		for x in range(out_width):
			var source_x: int = mini(src_width - 1, int(float(x) * float(src_width) / float(out_width)))
			var source_index: int = (source_y * src_width + source_x) * 4
			var target_index: int = ((offset_y + y) * side + offset_x + x) * 4
			pixels[target_index] = source[source_index]
			pixels[target_index + 1] = source[source_index + 1]
			pixels[target_index + 2] = source[source_index + 2]
			pixels[target_index + 3] = source[source_index + 3]
	return {"id": str(task["id"]), "kind": "texture", "width": side, "height": side, "rgba": pixels}


func _render_mesh(task: Dictionary, side: int, local_seed: int) -> Dictionary:
	var vertices: PackedVector3Array = task["vertices"]
	var min_x: float = vertices[0].x
	var max_x: float = vertices[0].x
	var min_y: float = vertices[0].y
	var max_y: float = vertices[0].y
	var min_z: float = vertices[0].z
	var max_z: float = vertices[0].z
	for vertex in vertices:
		min_x = minf(min_x, vertex.x)
		max_x = maxf(max_x, vertex.x)
		min_y = minf(min_y, vertex.y)
		max_y = maxf(max_y, vertex.y)
		min_z = minf(min_z, vertex.z)
		max_z = maxf(max_z, vertex.z)
	var span: float = maxf(max_x - min_x, max_y - min_y)
	span = maxf(span, 0.0001)
	var drawing_side: float = float(maxi(1, side - 8))
	var scale: float = drawing_side / span
	var center_x: float = (min_x + max_x) * 0.5
	var center_y: float = (min_y + max_y) * 0.5
	var projected: PackedVector2Array = PackedVector2Array()
	var depths: PackedFloat32Array = PackedFloat32Array()
	for vertex in vertices:
		projected.append(Vector2(float(side) * 0.5 + (vertex.x - center_x) * scale, float(side) * 0.5 - (vertex.y - center_y) * scale))
		depths.append(0.5 if is_equal_approx(max_z, min_z) else (vertex.z - min_z) / (max_z - min_z))
	var pixels: PackedByteArray = PackedByteArray()
	pixels.resize(side * side * 4)
	for pixel_index in range(side * side):
		var color_index: int = pixel_index * 4
		pixels[color_index] = 18
		pixels[color_index + 1] = 20
		pixels[color_index + 2] = 28
		pixels[color_index + 3] = 255
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = local_seed ^ str(task["id"]).hash()
	for vertex_index in range(0, vertices.size(), 3):
		var a: Vector2 = projected[vertex_index]
		var b: Vector2 = projected[vertex_index + 1]
		var c: Vector2 = projected[vertex_index + 2]
		var denominator: float = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
		if absf(denominator) < 0.00001:
			continue
		var left: int = clampi(int(floor(minf(a.x, minf(b.x, c.x)))), 0, side - 1)
		var right: int = clampi(int(ceil(maxf(a.x, maxf(b.x, c.x)))), 0, side - 1)
		var top: int = clampi(int(floor(minf(a.y, minf(b.y, c.y)))), 0, side - 1)
		var bottom: int = clampi(int(ceil(maxf(a.y, maxf(b.y, c.y)))), 0, side - 1)
		var red: int = rng.randi_range(100, 220)
		var green: int = rng.randi_range(100, 220)
		var blue: int = rng.randi_range(100, 220)
		for y in range(top, bottom + 1):
			for x in range(left, right + 1):
				var px: float = float(x) + 0.5
				var py: float = float(y) + 0.5
				var weight_a: float = ((b.y - c.y) * (px - c.x) + (c.x - b.x) * (py - c.y)) / denominator
				var weight_b: float = ((c.y - a.y) * (px - c.x) + (a.x - c.x) * (py - c.y)) / denominator
				var weight_c: float = 1.0 - weight_a - weight_b
				if weight_a < 0.0 or weight_b < 0.0 or weight_c < 0.0:
					continue
				var z: float = weight_a * depths[vertex_index] + weight_b * depths[vertex_index + 1] + weight_c * depths[vertex_index + 2]
				var shade: float = 0.65 + z * 0.35
				var output_index: int = (y * side + x) * 4
				pixels[output_index] = int(float(red) * shade)
				pixels[output_index + 1] = int(float(green) * shade)
				pixels[output_index + 2] = int(float(blue) * shade)
	return {"id": str(task["id"]), "kind": "mesh", "width": side, "height": side, "rgba": pixels}


## Moves up to max_items completed results into cache and emits their signals.
## Call periodically from the main thread; worker callbacks never touch the SceneTree.
func process_completed(max_items: int = 8) -> int:
	var ready: Array[Dictionary] = []
	_mutex.lock()
	var take_count: int = mini(max_items, _completed.size())
	for index in range(maxi(0, take_count)):
		ready.append(_completed.pop_front())
	_mutex.unlock()
	for result in ready:
		var asset_id: String = str(result.get("id", ""))
		if result.has("error"):
			_mutex.lock()
			_known.erase(asset_id)
			_mutex.unlock()
			job_failed.emit(asset_id, str(result["error"]))
		else:
			_mutex.lock()
			_known.erase(asset_id)
			_cache_insert_locked(asset_id, result)
			_mutex.unlock()
			thumbnail_ready.emit(asset_id, result.duplicate(true))
	return ready.size()


## Returns whether the cache currently contains asset_id.
func has_thumbnail(asset_id: String) -> bool:
	_mutex.lock()
	var exists: bool = _cache.has(asset_id)
	_mutex.unlock()
	return exists


## Returns a duplicate of the cached result, or an empty Dictionary on a miss.
## Result layout: {id, kind, width, height, rgba: PackedByteArray}.
func get_thumbnail(asset_id: String) -> Dictionary:
	_mutex.lock()
	if not _cache.has(asset_id):
		_mutex.unlock()
		return {}
	var result: Dictionary = _cache[asset_id].duplicate(true)
	_cache_order.erase(asset_id)
	_cache_order.append(asset_id)
	_mutex.unlock()
	return result


func _cache_insert_locked(asset_id: String, result: Dictionary) -> void:
	var pixels: PackedByteArray = result.get("rgba", PackedByteArray())
	if pixels.size() > max_cache_bytes:
		return
	if _cache.has(asset_id):
		var old_result: Dictionary = _cache[asset_id]
		var old_pixels: PackedByteArray = old_result.get("rgba", PackedByteArray())
		_cache_bytes -= old_pixels.size()
	_cache[asset_id] = result.duplicate(true)
	_cache_order.erase(asset_id)
	_cache_order.append(asset_id)
	_cache_bytes += pixels.size()
	_trim_cache_locked()


func _trim_cache_locked() -> void:
	while _cache_bytes > max_cache_bytes and not _cache_order.is_empty():
		var evicted_id: String = _cache_order.pop_front()
		if not _cache.has(evicted_id):
			continue
		var evicted: Dictionary = _cache[evicted_id]
		var evicted_pixels: PackedByteArray = evicted.get("rgba", PackedByteArray())
		_cache_bytes -= evicted_pixels.size()
		_cache.erase(evicted_id)


## Stops and joins the worker. Queued tasks remain available for a later restart.
func shutdown() -> void:
	if not _started:
		return
	_mutex.lock()
	_stop_requested = true
	_mutex.unlock()
	_thread.wait_to_finish()
	_started = false
	_mutex.lock()
	_stop_requested = false
	_mutex.unlock()


## Captures configuration, cached previews, queued/in-flight work and completed
## results in a JSON-friendly Dictionary (packed arrays remain packed arrays).
func save_state() -> Dictionary:
	_mutex.lock()
	var pending_copy: Array[Dictionary] = []
	if not _active_task.is_empty():
		pending_copy.append(_active_task.duplicate(true))
	for task in _pending:
		pending_copy.append(task.duplicate(true))
	var completed_copy: Array[Dictionary] = []
	for result in _completed:
		completed_copy.append(result.duplicate(true))
	var thumbnails: Array[Dictionary] = []
	for asset_id in _cache_order:
		if _cache.has(asset_id):
			thumbnails.append(_cache[asset_id].duplicate(true))
	var state: Dictionary = {
		"version": STATE_VERSION,
		"thumbnail_size": thumbnail_size,
		"max_pending": max_pending,
		"max_cache_bytes": max_cache_bytes,
		"seed": seed,
		"pending": pending_copy,
		"completed": completed_copy,
		"thumbnails": thumbnails
	}
	_mutex.unlock()
	return state


## Restores a save_state() Dictionary before starting this instance's worker.
## Returns false for unsupported versions or malformed bounded data.
func load_state(state: Dictionary) -> bool:
	if _started or int(state.get("version", -1)) != STATE_VERSION:
		return false
	var options: Dictionary = {
		"thumbnail_size": int(state.get("thumbnail_size", -1)),
		"max_pending": int(state.get("max_pending", -1)),
		"max_cache_bytes": int(state.get("max_cache_bytes", -1)),
		"seed": int(state.get("seed", 1))
	}
	if not configure(options):
		return false
	var pending_value: Variant = state.get("pending", [])
	var completed_value: Variant = state.get("completed", [])
	var thumbnails_value: Variant = state.get("thumbnails", [])
	if typeof(pending_value) != TYPE_ARRAY or typeof(completed_value) != TYPE_ARRAY or typeof(thumbnails_value) != TYPE_ARRAY:
		return false
	if pending_value.size() > max_pending + 1 or completed_value.size() > max_pending:
		return false
	var restored_pending: Array[Dictionary] = []
	var restored_completed: Array[Dictionary] = []
	var restored_cache: Dictionary = {}
	var restored_order: Array[String] = []
	var restored_known: Dictionary = {}
	var restored_bytes: int = 0
	for item in pending_value:
		if typeof(item) != TYPE_DICTIONARY or not _valid_task(item):
			return false
		var pending_id: String = str(item["id"])
		if restored_known.has(pending_id):
			return false
		restored_pending.append(item.duplicate(true))
		restored_known[pending_id] = true
	for item in completed_value:
		if typeof(item) != TYPE_DICTIONARY or not _valid_result(item):
			return false
		var completed_id: String = str(item["id"])
		if restored_known.has(completed_id):
			return false
		restored_completed.append(item.duplicate(true))
		restored_known[completed_id] = true
	for item in thumbnails_value:
		if typeof(item) != TYPE_DICTIONARY or not _valid_result(item):
			return false
		var thumbnail_id: String = str(item["id"])
		if restored_cache.has(thumbnail_id) or restored_known.has(thumbnail_id):
			return false
		var item_bytes: int = item["rgba"].size()
		if item_bytes <= max_cache_bytes:
			restored_cache[thumbnail_id] = item.duplicate(true)
			restored_order.append(thumbnail_id)
			restored_bytes += item_bytes
	while restored_bytes > max_cache_bytes and not restored_order.is_empty():
		var drop_id: String = restored_order.pop_front()
		var drop_result: Dictionary = restored_cache[drop_id]
		restored_bytes -= drop_result["rgba"].size()
		restored_cache.erase(drop_id)
	_mutex.lock()
	_pending = restored_pending
	_completed = restored_completed
	_known = restored_known
	_cache = restored_cache
	_cache_order = restored_order
	_cache_bytes = restored_bytes
	_mutex.unlock()
	if not _pending.is_empty() and not _ensure_worker():
		return false
	return true


func _valid_task(task: Dictionary) -> bool:
	if str(task.get("id", "")).is_empty():
		return false
	var kind: String = str(task.get("kind", ""))
	if kind == "texture":
		var width: int = int(task.get("width", 0))
		var height: int = int(task.get("height", 0))
		if width < 1 or height < 1 or width > MAX_SOURCE_PIXELS / height or width * height > MAX_SOURCE_PIXELS:
			return false
		var pixels: Variant = task.get("rgba", PackedByteArray())
		return typeof(pixels) == TYPE_PACKED_BYTE_ARRAY and pixels.size() == width * height * 4
	if kind == "mesh":
		var vertices: Variant = task.get("vertices", PackedVector3Array())
		return typeof(vertices) == TYPE_PACKED_VECTOR3_ARRAY and vertices.size() >= 3 and vertices.size() <= MAX_MESH_VERTICES and vertices.size() % 3 == 0
	return false


func _valid_result(result: Dictionary) -> bool:
	var width: int = int(result.get("width", 0))
	var height: int = int(result.get("height", 0))
	var pixels: Variant = result.get("rgba", PackedByteArray())
	return not str(result.get("id", "")).is_empty() and width >= 1 and width <= MAX_THUMBNAIL_SIZE and height >= 1 and height <= MAX_THUMBNAIL_SIZE and typeof(pixels) == TYPE_PACKED_BYTE_ARRAY and pixels.size() == width * height * 4 and str(result.get("kind", "")) in ["texture", "mesh"]
