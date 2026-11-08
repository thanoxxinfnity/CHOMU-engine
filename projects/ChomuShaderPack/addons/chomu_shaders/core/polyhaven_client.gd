@tool
class_name ChomuPolyHavenClient
extends Node
## Small async client for the free Poly Haven API (https://api.polyhaven.com, no API key).
## Rules followed: unique User-Agent on every request, /assets + /categories + /files cached 24 h,
## thumbnails and downloaded files are never re-downloaded once cached, max 4 parallel requests.
## All assets on Poly Haven are CC0. Usage (inside a coroutine):
##     var list: Dictionary = await client.get_assets("hdris", "night")
##     var result: Dictionary = await client.download_asset("hdris", "moonlit_golf", "2k", "user://polyhaven_cache/")

signal progress(text: String)
signal progress_value(done: int, total: int)

const API := "https://api.polyhaven.com"
const USER_AGENT := "CHoMU-Engine-AssetBrowser/1.0"
const CACHE_TTL_SEC := 24 * 3600
const MAX_PARALLEL := 4
const MAX_RETRIES := 3          # retry transient failures (network, 429, 5xx) with backoff
const BACKOFF_BASE_SEC := 1.0   # 1s, 2s, 4s (+ jitter)
const TYPE_DIR := {"hdris": "hdris", "textures": "textures", "models": "models"}

## Where API json + thumbnails are cached (always user:// so res:// stays clean).
var cache_dir := "user://polyhaven_cache/"
var _active := 0

func _init() -> void:
	name = "ChomuPolyHavenClient"

# ------------------------------------------------------------------ API calls (cached 24 h)

func get_assets(type: String, category := "") -> Dictionary:
	var url := "%s/assets?t=%s" % [API, type]
	if category != "" and category != "all":
		url += "&c=" + category.uri_encode()
	var data = await _get_json_cached(url, "assets_%s_%s.json" % [type, category.validate_filename()])
	return data if data is Dictionary else {}

func get_categories(type: String) -> Dictionary:
	var data = await _get_json_cached("%s/categories/%s" % [API, type], "categories_%s.json" % type)
	return data if data is Dictionary else {}

func get_files(id: String) -> Dictionary:
	var data = await _get_json_cached("%s/files/%s" % [API, id.uri_encode()], "files_%s.json" % id.validate_filename())
	return data if data is Dictionary else {}

func get_info(id: String) -> Dictionary:
	var data = await _get_json_cached("%s/info/%s" % [API, id.uri_encode()], "info_%s.json" % id.validate_filename())
	return data if data is Dictionary else {}

## Thumbnail as a Texture2D (cached on disk forever). Returns null on failure.
func get_thumbnail(id: String, thumb_url: String) -> Texture2D:
	var path := cache_dir + "thumbs/" + id.validate_filename() + ".webp"
	if not FileAccess.file_exists(path):
		var url := thumb_url
		if url == "":
			url = "https://cdn.polyhaven.com/asset_img/thumbs/%s.png?width=256&height=256&format=webp" % id
		var r := await request(url, path)
		if not r.ok:
			return null
	var img := Image.new()
	var buf := FileAccess.get_file_as_bytes(path)
	if img.load_webp_from_buffer(buf) != OK and img.load_png_from_buffer(buf) != OK and img.load_jpg_from_buffer(buf) != OK:
		return null
	return ImageTexture.create_from_image(img)

# ------------------------------------------------------------------ downloads

## Downloads one asset at a resolution ("1k", "2k", "4k"...) into dest_root/<type>/<id>/.
## Files that already exist are skipped. Returns:
##   {ok, type, id, dir, files: [...], main: path, maps: {albedo, normal, roughness, ao, displacement}}
func download_asset(type: String, id: String, res: String, dest_root: String) -> Dictionary:
	var out := {"ok": false, "type": type, "id": id, "dir": "", "files": [], "main": "", "maps": {}, "error": ""}
	var files := await get_files(id)
	if files.is_empty():
		out.error = "Could not read file list for " + id
		return out
	var dir := dest_root.path_join(TYPE_DIR.get(type, type)).path_join(id) + "/"
	DirAccess.make_dir_recursive_absolute(_abs(dir))
	out.dir = dir
	var jobs := [] # [url, local_path, map_key]
	match type:
		"hdris":
			var h: Dictionary = files.get("hdri", {})
			var r := _pick_res(h, res)
			if r == "" or not h[r].has("hdr"):
				out.error = "No HDR file for " + id
				return out
			var u: String = h[r]["hdr"]["url"]
			jobs.append([u, dir + u.get_file(), "hdri"])
		"textures":
			var keymap := {"Diffuse": "albedo", "nor_gl": "normal", "Rough": "roughness", "AO": "ao"}
			for k in keymap:
				if not files.has(k):
					continue
				var r := _pick_res(files[k], res)
				if r == "":
					continue
				var f: Dictionary = files[k][r]
				var e: Dictionary = f.get("jpg", f.get("png", {}))
				if e.is_empty():
					continue
				jobs.append([e["url"], dir + str(e["url"]).get_file(), keymap[k]])
		"models":
			var g: Dictionary = files.get("gltf", {})
			var r := _pick_res(g, res)
			if r == "":
				out.error = "No glTF for " + id
				return out
			var main: Dictionary = g[r]["gltf"]
			jobs.append([main["url"], dir + str(main["url"]).get_file(), "model"])
			var inc: Dictionary = main.get("include", {})
			for rel in inc:
				jobs.append([inc[rel]["url"], dir + str(rel), ""])
	var done := 0
	for j in jobs:
		done += 1
		progress.emit("Downloading %s (%d/%d)..." % [id, done, jobs.size()])
		progress_value.emit(done - 1, jobs.size())
		if FileAccess.file_exists(j[1]):
			pass # cached: never download twice
		else:
			DirAccess.make_dir_recursive_absolute(_abs(str(j[1]).get_base_dir()))
			var rr := await request(j[0], j[1])
			if not rr.ok:
				out.error = "Download failed (%s): %s" % [rr.code, j[0]]
				return out
		out.files.append(j[1])
		if j[2] == "hdri" or j[2] == "model":
			out.main = j[1]
		elif j[2] != "":
			out.maps[j[2]] = j[1]
	var info := await get_info(id)
	out["name"] = info.get("name", id)
	out["authors"] = info.get("authors", {})
	_write_credit(dir, id, info, type)
	out.ok = true
	progress_value.emit(jobs.size(), jobs.size())
	progress.emit("Ready: " + str(out["name"]))
	return out

# ------------------------------------------------------------------ low level

## GET a url with retry + exponential backoff (network errors, 408/429/5xx). Files go straight
## to the Poly Haven CDN from the client - no server of our own is needed.
func request(url: String, save_path := "") -> Dictionary:
	var result := {}
	for attempt in MAX_RETRIES + 1:
		result = await _request_once(url, save_path)
		if result.ok:
			return result
		var code := int(result.code)
		var transient := code == 0 or code == 408 or code == 429 or code >= 500
		if not transient or attempt == MAX_RETRIES:
			break
		var wait := BACKOFF_BASE_SEC * pow(2.0, attempt) + randf() * 0.5
		await get_tree().create_timer(wait, true, false, true).timeout
	return result

## Single GET. If save_path is set the body is streamed to that file. Returns {ok, code, body}.
func _request_once(url: String, save_path := "") -> Dictionary:
	while _active >= MAX_PARALLEL:
		await get_tree().process_frame
	_active += 1
	var http := HTTPRequest.new()
	http.timeout = 120.0
	http.body_size_limit = -1
	if save_path != "":
		DirAccess.make_dir_recursive_absolute(_abs(save_path.get_base_dir()))
		http.download_file = save_path + ".part"
	add_child(http)
	var err := http.request(url, PackedStringArray(["User-Agent: " + USER_AGENT]))
	var result := {"ok": false, "code": 0, "body": PackedByteArray()}
	if err == OK:
		var r: Array = await http.request_completed
		result.code = r[1]
		result.body = r[3]
		result.ok = r[0] == HTTPRequest.RESULT_SUCCESS and int(r[1]) >= 200 and int(r[1]) < 300
	http.queue_free()
	_active -= 1
	if save_path != "":
		if result.ok:
			if FileAccess.file_exists(save_path):
				DirAccess.remove_absolute(_abs(save_path))
			DirAccess.rename_absolute(_abs(save_path + ".part"), _abs(save_path))
		elif FileAccess.file_exists(save_path + ".part"):
			DirAccess.remove_absolute(_abs(save_path + ".part"))
	return result

func _get_json_cached(url: String, cache_name: String):
	var path := cache_dir + "api/" + cache_name
	if FileAccess.file_exists(path):
		var age := Time.get_unix_time_from_system() - FileAccess.get_modified_time(path)
		if age < CACHE_TTL_SEC:
			var cached = JSON.parse_string(FileAccess.get_file_as_string(path))
			if cached != null:
				return cached
	var r := await request(url)
	if not r.ok:
		# offline: fall back to a stale cache if we have one
		if FileAccess.file_exists(path):
			return JSON.parse_string(FileAccess.get_file_as_string(path))
		return null
	var text: String = (r.body as PackedByteArray).get_string_from_utf8()
	var parsed = JSON.parse_string(text)
	if parsed != null:
		DirAccess.make_dir_recursive_absolute(_abs(path.get_base_dir()))
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string(text)
			f.close()
	return parsed

func _pick_res(d: Dictionary, want: String) -> String:
	if d.has(want):
		return want
	for r in ["1k", "2k", "4k", "8k"]:
		if d.has(r):
			return r
	return "" if d.is_empty() else str(d.keys()[0])

func _write_credit(dir: String, id: String, info: Dictionary, type: String) -> void:
	var f := FileAccess.open(dir + "CREDIT.txt", FileAccess.WRITE)
	if f == null:
		return
	var authors: Dictionary = info.get("authors", {})
	f.store_string("%s (%s)\nAuthor(s): %s\nhttps://polyhaven.com/a/%s\nLicense: CC0 (public domain) - Poly Haven\n" % [
		info.get("name", id), type, ", ".join(PackedStringArray(authors.keys())), id])
	f.close()

static func _abs(p: String) -> String:
	return ProjectSettings.globalize_path(p) if p.begins_with("res://") or p.begins_with("user://") else p
